class_name FloorChallenge
extends Node
## A Challenge room's fight (DESIGN.md §5.3; numbers in floor_loot.json "challenge"). Optional: stepping on
## its red plate (FloorRoom.plate_stepped) seals the room (every door shut and held: "Sealed: the
## challenge is on") and sends `waves` waves at you, one after another, each coming in at the room's Enemy
## markers once the last is dead and `gap` seconds have passed. Harder than the floor: the first wave on
## floor 1 is size[0] enemies, size[1] more per floor below, more_per_wave more each wave; guard_share of a
## wave (more per floor) are boss guards rather than Scavs, everyone with health × health; who they are
## comes from a "challenge" wave file for the floor and theme (WaveTable, one picked per wave). Beat the last
## wave and the doors open and the reward chest unseals (rolled then with the room's rules: at least Rare,
## Epic and Legendary ×1.5 on top of the floor's, 4-6 items: FloorLoot). Its enemies are seeded by the
## run, the floor, the room and the wave. Die in it and it's over like any death.

signal wave_started(number: int, bots: Array)
signal beaten

const HOLD_REASON := "Sealed: the challenge is on"
const ANNOUNCE_COLOR := Color(1.0, 0.45, 0.3)

var level: FloorLevel
var room: FloorRoom
var wave := 0
var active := false
var done := false
## Every enemy the challenge has sent.
var spawned: Array[Bot] = []
## The wave file (WaveTable) each wave so far came from, in order.
var wave_ids: Array[String] = []

var _held: Array[Door] = []
var _gap := -1.0


static func config() -> Dictionary:
	return PmcAi.dict(FloorLoot.data().get("challenge"))


static func wave_count() -> int:
	return maxi(int(config().get("waves", 3)), 1)


## Enemies in wave `number` (1 for the first) on `floor_number`.
static func wave_size(number: int, floor_number: int) -> int:
	var size: Array = PmcAi.pair(config().get("size"), [3, 0.25])
	return int(float(size[0]) + float(size[1]) * (floor_number - 1)) + int(config().get("more_per_wave", 1)) * (number - 1)


## How many of a `size` wave on `floor_number` are boss guards.
static func guards_in(size: int, floor_number: int) -> int:
	var share: Array = PmcAi.pair(config().get("guard_share"), [0.4, 0.04])
	return mini(roundi(size * clampf(float(share[0]) + float(share[1]) * (floor_number - 1), 0.0, 1.0)), size)


func _ready() -> void:
	room.plate_stepped.connect(start)


## The plate: the room seals and the first wave comes.
func start() -> void:
	if active or done:
		return
	active = true
	_held.clear()
	for door in room.doors:
		if not door.locked:
			door.hold(HOLD_REASON)
			_held.append(door)
	_announce("CHALLENGE", "The room is sealed: %d waves are coming" % wave_count())
	_spawn_wave()


func alive() -> Array[Bot]:
	var result: Array[Bot] = []
	for bot in spawned:
		if is_instance_valid(bot) and not bot.is_dead:
			result.append(bot)
	return result


func _physics_process(delta: float) -> void:
	if not active or not alive().is_empty():
		return
	if wave >= wave_count():
		_finish()
		return
	if _gap < 0.0:
		_gap = PmcAi.number(config(), "gap", 3.0)
	_gap -= delta
	if _gap <= 0.0:
		_gap = -1.0
		_spawn_wave()


## The next wave, at the room's Enemy markers.
func _spawn_wave() -> Array[Bot]:
	wave += 1
	var floor_number := level.plan.floor_number
	var size := wave_size(wave, floor_number)
	var guards := guards_in(size, floor_number)
	var health := PmcAi.number(config(), "health", 1.0)
	var bots: Array[Bot] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = level.plan.seed_of(["challenge_wave", room.id(), wave])
	wave_ids.append(WaveTable.pick(rng, floor_number, level.plan.theme, "challenge"))
	var labels: Array[String] = []
	for part in WaveTable.roster(wave_ids.back(), size - guards, guards):
		var label := WaveTable.label_of(part.kind, bool(part.guard))
		if label in labels:
			label += str(labels.size())
		labels.append(label)
		var profile: BotProfile = WaveTable.profile_of(part.kind).duplicate()
		profile.health_multiplier *= health
		var zone := ScavZone.new()
		zone.name = "Challenge%d_%d_%s" % [room.id(), wave, label]
		zone.zone_name = "Challenge wave %d" % wave
		zone.profile = profile
		zone.count = int(part.count)
		zone.spawn_seed = level.plan.seed_of(["challenge", room.id(), wave, label])
		for point: Vector3 in room.enemy_points:
			var marker := Marker3D.new()
			marker.position = point
			zone.add_child(marker)
		room.get_parent().add_child(zone)
		bots.append_array(zone.spawned)
	spawned.append_array(bots)
	if wave > 1:
		_announce("WAVE %d OF %d" % [wave, wave_count()], "%d enemies" % bots.size())
	wave_started.emit(wave, bots)
	return bots


## The last wave is dead: the doors open and the reward chest unseals.
func _finish() -> void:
	active = false
	done = true
	for door in _held:
		door.release()
	_held.clear()
	if room.chest:
		room.chest.unseal()
	_announce("CHALLENGE BEATEN", "The reward chest is open")
	beaten.emit()


func _announce(title: String, detail: String) -> void:
	var hud := level.get_node_or_null("HUD")
	if hud and hud.has_method("announce"):
		hud.announce(title, detail, ANNOUNCE_COLOR)
