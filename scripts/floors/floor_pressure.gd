class_name FloorPressure
extends Node
## The soft pressure on a descent's floor (DESIGN.md §4.2; floors.json "pressure"), in place of a raid
## clock: after warn_seconds on the floor a warning (the HUD says the floor knows you're here, and its mark
## turns amber); from wave_seconds a wave every wave_interval seconds into a room you've visited and that
## has no enemy left in it (cleared), at least min_distance metres from you, every enemy standing out of
## your sight: wave_size[0] enemies, wave_size[1] more each wave (at most max_size), a guard_share of them
## boss guards rather than Scavs, while fewer than max_alive of the pressure's enemies are alive (a wave
## that has no room or no place waits retry_seconds). A new floor starts it over (FloorLevel makes one a
## floor). Seeded by the run, the floor and the side.

signal warned
signal wave_came(room: FloorRoom, bots: Array[Bot])

const SCAV_PROFILE := preload("res://data/bots/scav.tres")
const GUARD_PROFILE := preload("res://data/bots/guard.tres")
## Places a wave's enemies may stand round each cell's centre of their room (metres out).
const SPREAD := 2.6

var level: FloorLevel
## Seconds on this floor, waves so far, the warning given, the pressure's enemies.
var seconds := 0.0
var waves := 0
var is_warned := false
var spawned: Array[Bot] = []

var _rng := RandomNumberGenerator.new()
var _retry := 0.0


static func config() -> Dictionary:
	return PmcAi.dict(FloorConfig.data().get("pressure"))


func _ready() -> void:
	_rng.seed = hash([level.plan.run_seed, level.plan.floor_number, level.plan.side, "pressure"])


func _physics_process(delta: float) -> void:
	var player := level.player_node()
	var raid := level.get_node_or_null("Raid") as RaidController
	if player == null or player.is_dead or raid == null or raid.is_over():
		return
	seconds += delta
	if not is_warned and seconds >= PmcAi.number(config(), "warn_seconds", 480.0):
		is_warned = true
		warned.emit()
	if seconds >= next_wave_at() and seconds >= _retry and spawn_wave().is_empty():
		_retry = seconds + PmcAi.number(config(), "retry_seconds", 5.0)


## Floor seconds the next wave is due at.
func next_wave_at() -> float:
	return PmcAi.number(config(), "wave_seconds", 540.0) + waves * PmcAi.number(config(), "wave_interval", 60.0)


## How many enemies wave `number` (1 the first) brings.
static func wave_size(number: int) -> int:
	var size := PmcAi.pair(config().get("wave_size"), [2, 1])
	return mini(int(size[0]) + int(size[1]) * maxi(number - 1, 0), int(config().get("max_size", 6)))


## The pressure's enemies still alive.
func alive() -> Array[Bot]:
	var result: Array[Bot] = []
	for bot in spawned:
		if is_instance_valid(bot) and not bot.is_dead:
			result.append(bot)
	return result


## The HUD's mark: "" (calm), "warning" (warned, no wave yet) or "waves".
func state() -> String:
	if waves > 0:
		return "waves"
	return "warning" if is_warned else ""


## The next wave, now: into a cleared room out of your sight (wave_room()). Returns its enemies ([] when
## there's no room for one, or max_alive of the pressure's are still up).
func spawn_wave() -> Array[Bot]:
	var bots: Array[Bot] = []
	var size := mini(wave_size(waves + 1), int(config().get("max_alive", 12)) - alive().size())
	if size <= 0:
		return bots
	var pick := wave_room()
	if pick.is_empty():
		return bots
	waves += 1
	var room: FloorRoom = pick.room
	var guards := roundi(size * PmcAi.number(config(), "guard_share", 0.25))
	for part: Array in [["Scavs", SCAV_PROFILE, size - guards], ["Guards", GUARD_PROFILE, guards]]:
		if int(part[2]) <= 0:
			continue
		var zone := ScavZone.new()
		zone.name = "Pressure%d_%s" % [waves, part[0]]
		zone.zone_name = "Pressure wave %d" % waves
		zone.profile = part[1]
		zone.count = int(part[2])
		zone.spawn_seed = maxi(hash([level.plan.run_seed, level.plan.floor_number, "pressure", waves, part[0]]) & 0x7FFFFFFF, 1)
		for point: Vector3 in pick.points:
			var marker := Marker3D.new()
			marker.position = point
			zone.add_child(marker)
		room.get_parent().add_child(zone)
		room.zones.append(zone)
		bots.append_array(zone.spawned)
	spawned.append_array(bots)
	wave_came.emit(room, bots)
	return bots


## Where the next wave comes: {"room": a FloorRoom you've visited with no enemy left in it, not the one
## you're in, its centre at least min_distance from you, "points": its places out of your sight}, picked
## at random among them; {} if there's none.
func wave_room() -> Dictionary:
	var player := level.player_node()
	if player == null:
		return {}
	var space := player.get_world_3d().direct_space_state
	var from := player.global_position
	var choices: Array[Dictionary] = []
	for room in level.rooms:
		if not room.visited or room.contains(from) or not room.enemies_alive().is_empty():
			continue
		var centre := level.plan.room_centre(room.id())
		if Vector2(centre.x - from.x, centre.z - from.z).length() < PmcAi.number(config(), "min_distance", 15.0):
			continue
		var points: Array[Vector3] = []
		for cell: Vector2i in room.room.cells:
			var middle := level.plan.cell_centre(cell)
			for offset: Vector3 in [Vector3.ZERO, Vector3(SPREAD, 0, 0), Vector3(-SPREAD, 0, 0), Vector3(0, 0, SPREAD), Vector3(0, 0, -SPREAD)]:
				var at: Vector3 = middle + offset
				if not VisionSystem.line_clear(space, from, at, false):
					points.append(at)
		if not points.is_empty():
			choices.append({"room": room, "points": points})
	return choices[_rng.randi_range(0, choices.size() - 1)] if not choices.is_empty() else {}
