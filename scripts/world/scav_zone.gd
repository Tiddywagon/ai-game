class_name ScavZone
extends Node3D
## Where AI Scavs spawn and roam (DESIGN.md §4, §5): at raid start `count` Scavs appear on random
## points of the zone (its Marker3D children) and wander between them (Bot.wander_points). Scavs placed
## in the scene can belong to a zone too (Bot.zone: they wander its points; set `count` to 0 if they're
## all it needs). A gunshot one of its Scavs hears brings the others nearby (Bot.same_zone()). Scav waves
## during the raid can spawn at its points too (RaidController.spawn_wave()). A player Scav's spawn points sit
## in these zones too (SpawnPoint, side Scav). Shown on the map item as a Scav area. Place zones before
## the RaidController in the scene, so its spawn choice knows where the Scavs are. A generated floor's
## rooms have zones of their own (DESIGN.md §5.3), seeded by `spawn_seed` and `dormant` (nobody there)
## until wake(): you came into the room or one next to it (FloorLevel), or for a Combat room, its fight's
## markers are done (RoomFight: starts() says where they'll stand, so the markers glow there first).

const BOT_SCENE := preload("res://scenes/actors/bot.tscn")

@export var zone_name := "Scav zone"
@export_range(0, 12) var count := 2
@export var profile: BotProfile = preload("res://data/bots/scav.tres")
## Seeds where its Scavs start when not 0 (a floor's room: from the run's seed, the floor and the room).
@export var spawn_seed := 0
## Spawns nobody until wake().
@export var dormant := false

## The Scavs spawned this raid.
var spawned: Array[Bot] = []
## A point no Scav starts within `avoid_radius` of (you, as a Combat room's doors slam: RoomFight); a
## start that near moves to one of the zone's points beyond it (starts()). Vector3.INF: none.
var avoid := Vector3.INF
var avoid_radius := 0.0
## Which of those points the first moved start takes (RoomFight: the markers already up, so the room's
## zones take turns rather than all using the farthest).
var avoid_turn := 0
## Points other zones' starts already use (RoomFight, for a room's zones together): starts() takes a free
## point while there is one.
var taken: Array[Vector3] = []
## The points starts() last chose, one a Scav (before the little offset).
var chosen: Array[Vector3] = []


func _enter_tree() -> void:
	add_to_group("scav_zones")


func _ready() -> void:
	if not dormant:
		_spawn()


## Spawns a dormant zone's Scavs (where its seed says, as at raid start).
func wake() -> void:
	if dormant:
		dormant = false
		_spawn()


func _spawn() -> void:
	var points := patrol_points()
	var places := starts()
	for i in places.size():
		var bot: Bot = BOT_SCENE.instantiate()
		bot.name = "%s_Scav%d" % [name, i + 1]
		bot.profile = profile
		bot.zone = self
		bot.wander_points = points
		bot.position = places[i]
		add_child(bot)
		spawned.append(bot)


## Where its `count` Scavs start (world, seeded: the same every call until `avoid` changes): a random point
## of the zone each (the next free one along if it's already used, by this zone or in `taken`, while any
## is free), a little off it; one within avoid_radius of `avoid` goes instead to one of the points beyond
## it, farthest first and in turn from avoid_turn, the next one nobody has yet while any is free (so
## several moved don't stack on one spot; on the point itself if a little off would still be too near;
## the farthest point if none is beyond it).
func starts() -> Array[Vector3]:
	var points := patrol_points()
	var result: Array[Vector3] = []
	if points.is_empty() or count <= 0:
		return result
	var rng := RandomNumberGenerator.new()
	if spawn_seed != 0:
		rng.seed = spawn_seed
	elif GameState.raid.has("seed"):
		rng.seed = int(GameState.raid.seed) + hash(name)
	else:
		rng.randomize()
	var away: Array[Vector3] = []
	if avoid != Vector3.INF:
		for point in points:
			away.append(point)
		away.sort_custom(func(a: Vector3, b: Vector3) -> bool: return _flat(a - avoid) > _flat(b - avoid))
		var beyond := away.filter(func(point: Vector3) -> bool: return _flat(point - avoid) >= avoid_radius)
		if not beyond.is_empty():
			away.assign(beyond)
		else:
			away.resize(1)
	var moved := 0
	chosen.clear()
	for i in count:
		var index := rng.randi_range(0, points.size() - 1)
		for step in points.size():  # The next free point along, if there is one.
			var at := points[(index + step) % points.size()]
			if not at in chosen and not at in taken:
				index = (index + step) % points.size()
				break
		var start: Vector3 = points[index]
		var jitter := Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
		if avoid != Vector3.INF and _flat(start + jitter - avoid) < avoid_radius:
			var turn := avoid_turn + moved
			start = away[turn % away.size()]
			for step in away.size():  # The next far one nobody has yet, if there is one.
				var far := away[(turn + step) % away.size()]
				if not far in chosen and not far in taken:
					start = far
					break
			moved += 1
			if _flat(start + jitter - avoid) < avoid_radius:
				jitter = Vector3.ZERO
		chosen.append(start)
		result.append(start + jitter)
	return result


static func _flat(offset: Vector3) -> float:
	return Vector2(offset.x, offset.z).length()


## Where Scavs spawn and walk to: the zone's Marker3D children, in world space.
func patrol_points() -> PackedVector3Array:
	var result := PackedVector3Array()
	for child in get_children():
		if child is Marker3D:
			result.append(child.global_position)
	return result
