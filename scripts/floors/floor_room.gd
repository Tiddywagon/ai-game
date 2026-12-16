class_name FloorRoom
extends Node3D
## One room of a built floor (DESIGN.md §5.3), made by FloorBuilder: what the plan says about it (`room`:
## type, cells, extract...), the doors and the cracked wall on its edges, its enemies (ScavZones, and the
## boss's squad in the Boss room), its extracts and the stairs, and its marker spots for what E19c puts in
## special rooms (`spots`: "Trader", "Chest", "Plate", "Supply").
## It knows when you've seen it (seen: you stood in it, looked in through an open doorway, or had one of
## its extracts or its stairs on screen: FloorLevel) and visited it, for the minimap and the floor map;
## seeing it finds its extracts and the stairs. Before that it can be known (DESIGN.md §13.9): a room with a
## door to one you've walked into shows on the maps as its outline and its icon, not what's in it
## (FloorLevel; a Secret room only once it's found).
## A Combat room's fight is its RoomFight (`fight`, DESIGN.md §5.2, plan E22b): walking in (LOCK_MARGIN in
## from its walls) slams every door of it shut and holds it (lock(), Door.hold()), its enemies appear after
## their spawn markers, and once none of its enemies is left in it the doors swing open and it's cleared
## (unlock(): cleared_room). Standing on a Challenge room's plate sends plate_stepped once (the challenge
## itself is E19c's).
## A Combat room's enemies spawn as you walk in (RoomFight); any other room's when you first come into it
## or a room with a door to it (wake(), FloorLevel), so a floor loads fast and only the rooms round you
## are running.

signal entered
signal locked
signal cleared_room
signal plate_stepped

## Metres inside the walls you must be for a Combat room to lock (not while in the doorway).
const LOCK_MARGIN := 1.0
const HOLD_REASON := "Locked: clear the room first"
const CHECK := 0.2
## Metres from the plate's middle that count as standing on it.
const PLATE_REACH := 1.0

## The plan's room entry (FloorPlan).
var room := {}
var cell_size := 12.0
## Metres from a cell's centre to the inside face of its outer walls.
var half_inside := 4.8
var doors: Array[Door] = []
var secret_wall: SecretWall
## A Secret room's lid until its wall breaks (SecretCover).
var secret_cover: SecretCover
var zones: Array[ScavZone] = []
var boss_spawn: BossSpawn
var extracts: Array[ExtractZone] = []
var floor_exit: FloorExit
## Marker positions for special rooms: {kind: Array[Vector3]}.
var spots := {}
## Its containers (LootBox), and a loot room's valuables chest or the Challenge room's reward chest; its
## loose loot spots (LootPickup); a floor event's crate in it (FloorEvents).
var boxes: Array[LootBox] = []
var chest: LootBox
## A loot room's center chest (two open pedestals in a pick-one-of-two room: DESIGN.md §5.6).
var center_chests: Array[CenterChest] = []
var pickups: Array[LootPickup] = []
var event_boxes: Array[LootBox] = []
## Where its enemies stand (its Enemy markers, or its middle): a Challenge room's waves come here.
var enemy_points: Array[Vector3] = []
## A trader room's Wandering Trader.
var trader_stand: WanderingTraderStand
## A Challenge room's fight (FloorChallenge).
var challenge: FloorChallenge
## A Combat room's fight (RoomFight): the slam, the spawn markers, its waves, its trial and its reward.
var fight: RoomFight
## Its teleporter pad (DESIGN.md §5.2), or null.
var teleporter: Teleporter
## Its destructible props and hazards (DESIGN.md §5.2; FloorBuilder._props()).
var props: Array[BreakableProp] = []
var hazards: Array[FloorHazard] = []
## The landmark it's named after (DESIGN.md §5.3), its PointOfInterest, and its name painted on the
## floor (under the lid in a Secret room); null for none.
var poi: PointOfInterest
var poi_label: Node3D
var known := false
var seen := false
var visited := false
var cleared := false
var is_locked := false
var plate_used := false
## The player whose position it watches (FloorLevel sets it).
var player: Player

var _held: Array[Door] = []
var _check := 0.0


func _ready() -> void:
	add_to_group("floor_rooms")


func id() -> int:
	return int(room.get("id", -1))


func type() -> String:
	return str(room.get("type", ""))


## True if `point` is inside the room (`margin` metres in from its outer walls).
func contains(point: Vector3, margin := 0.0) -> bool:
	for at: Vector2i in room.get("cells", []):
		var dx := point.x - at.x * cell_size
		var dz := point.z - at.y * cell_size
		var cells: Array = room.cells
		var east := cell_size / 2.0 if cells.has(at + Vector2i(1, 0)) else half_inside - margin
		var west := cell_size / 2.0 if cells.has(at + Vector2i(-1, 0)) else half_inside - margin
		var south := cell_size / 2.0 if cells.has(at + Vector2i(0, 1)) else half_inside - margin
		var north := cell_size / 2.0 if cells.has(at + Vector2i(0, -1)) else half_inside - margin
		if dx <= east and dx >= -west and dz <= south and dz >= -north:
			return true
	return false


## Its inside on the ground (x, z): the box round its cells, to their inner wall faces (an L, T or U's
## notch included).
## True if `point` stands in one of its hazards, `margin` grown.
func in_hazard(point: Vector3, margin := 0.0) -> bool:
	for hazard in hazards:
		if is_instance_valid(hazard) and hazard.covers(point, margin):
			return true
	return false


func bounds() -> Rect2:
	var result := Rect2()
	for at: Vector2i in room.get("cells", []):
		var cell := Rect2(Vector2(at.x, at.y) * cell_size - Vector2.ONE * half_inside, Vector2.ONE * half_inside * 2.0)
		result = cell if result.size == Vector2.ZERO else result.merge(cell)
	return result


## Its enemies still alive (in it only, if `inside`): its zones' Scavs and guards, and in the Boss room
## the boss and its guards.
func enemies_alive(inside := false) -> Array[Bot]:
	var result: Array[Bot] = []
	var all: Array[Bot] = []
	for zone in zones:
		all.append_array(zone.spawned)
	if boss_spawn:
		all.append_array(boss_spawn.guards)
		if boss_spawn.boss:
			all.append(boss_spawn.boss)
	for bot in all:
		if is_instance_valid(bot) and not bot.is_dead and (not inside or contains(bot.global_position)):
			result.append(bot)
	return result


## Spawns its dormant enemies (FloorLevel: you came into it or a room next to it).
func wake() -> void:
	for zone in zones:
		zone.wake()


## Marks it known: its outline and icon show on the maps (not what's in it).
func know() -> void:
	known = true


## Marks it seen: it shows on the maps, and its extracts and stairs are found.
func reveal() -> void:
	if seen:
		return
	seen = true
	known = true
	for zone in extracts:
		zone.found = true
	if floor_exit:
		floor_exit.found = true


func _physics_process(delta: float) -> void:
	_check -= delta
	if _check > 0.0 or player == null or player.is_dead:
		return
	_check = CHECK
	var at := player.global_position
	if not visited and contains(at):
		visited = true
		reveal()
		entered.emit()
	if type() == "combat" and fight:
		fight.check(at)
	elif type() == "combat" and not cleared:
		if not is_locked and contains(at, LOCK_MARGIN) and not enemies_alive(true).is_empty():
			lock()
		elif is_locked and enemies_alive(true).is_empty():
			unlock()
		elif not is_locked and visited and enemies_alive().is_empty():
			cleared = true
			cleared_room.emit()
	if type() == "challenge" and not plate_used and spots.has("Plate"):
		var plate: Vector3 = spots.Plate[0]
		if Vector2(at.x - plate.x, at.z - plate.z).length() <= PLATE_REACH:
			plate_used = true
			plate_stepped.emit()


## True while its fight is on (RoomFight: from the slam until the doors open), its enemies there or not yet.
func fighting() -> bool:
	return fight != null and fight.is_on()


## Shuts and holds every door of the room that isn't locked by a key, swinging shut in `seconds` (a
## Combat room's slam).
func lock(seconds := Door.SWING_TIME) -> void:
	is_locked = true
	_held.clear()
	for door in doors:
		if not door.locked:
			door.hold(HOLD_REASON, seconds)
			_held.append(door)
	locked.emit()


## Lets the held doors go (they swing open); the room is cleared.
func unlock() -> void:
	is_locked = false
	for door in _held:
		door.release()
	_held.clear()
	cleared = true
	cleared_room.emit()
