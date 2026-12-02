class_name RaidEvents
extends Node
## Raid events (DESIGN.md §5.2): 1-3 times a raid (PoiConfig.event_count, at random times within
## event_window of the raid) new loot turns up at a point of interest, loudly:
## - an airdrop: a plane passes over, a red flare goes up where the crate will land, and the crate comes
##   down on a parachute (airdrop_fall_seconds), searchable once it's landed;
## - a supply truck: it pulls in with its horn going and leaves its cargo crate behind it;
## - a weapon cache: one of the sealed caches standing at the map's cache spots unlocks with a klaxon
##   and a green flare.
## Each is announced on the HUD with where it is and heard across the map (a sound marker when you can't
## see it), and AI within PoiConfig.event_noise_radius may drop what it's doing and head there
## (Bot.rush_to(), Bot.rush_chance()). Event crates roll from data/loot_tables/event_*.tres: the best
## Epic and Legendary odds there are. A POI hosts events at its EventSpot markers; the marker's name says which kind
## (EventSpot_airdrop, EventSpot_truck, EventSpot_cache; no suffix: airdrop or truck). A POI with a fresh
## event is hot: it draws Scav waves, AI PMCs without a raid plan and Chads planning their route
## (PointOfInterest.heat()). Every RaidLevel has one.
## A Scav run joins the raid under way (RaidController.start_offset): the events due before then already
## happened (_settle_past()): their crates stand where they came down or were left, searchable, with a
## share of what's in them already taken (ScavRuns.loot_taken() for the time since), the POI as hot as
## the time since makes it, and nothing announced or heard.
## On a generated floor (DESIGN.md §5.3) the floor's own events come instead, from floor 3 down
## (FloorLoot.events(), seeded by the run and the floor): an airdrop falling into a room, and a weapon
## cache standing sealed in a room from the start that opens mid-floor, each at its time on the floor,
## announced and heard as above, their crates rolled with the floor's rules (its depth, the room, the
## theme) from their own seeds.

## An event went off: {"kind", "poi", "poi_name", "at", "time", "box" (its crate), "ready" (searchable),
## "past" (it went off before you joined), "rolled" (how many items its crate came with, past events)
## and "taken" (how many of them were gone by the time you joined)}.
signal event_started(event: Dictionary)

const KINDS := ["airdrop", "truck", "cache"]
const TITLES := {"airdrop": "AIRDROP", "truck": "SUPPLY TRUCK", "cache": "WEAPON CACHE"}
const AIRDROP := preload("res://data/loot_tables/containers/airdrop_crate.tres")
const CARGO := preload("res://data/loot_tables/containers/supply_cargo.tres")
const CACHE := preload("res://data/loot_tables/containers/weapon_cache.tres")
const PLANE := preload("res://assets/audio/sfx/plane.wav")
const HORN := preload("res://assets/audio/sfx/truck_horn.wav")
const KLAXON := preload("res://assets/audio/sfx/klaxon.wav")
const FLARE := preload("res://scripts/world/signal_flare.gd")
const TRUCK := preload("res://scenes/props/car.tscn")
const AIRDROP_FLARE := Color(1.0, 0.25, 0.15)
const CACHE_FLARE := Color(0.35, 1.0, 0.4)
## Metres above its spot an airdrop crate starts falling from, and metres a truck drives in.
const DROP_HEIGHT := 30.0
const TRUCK_RUN := 22.0
const ANNOUNCE_COLOR := Color(1.0, 0.75, 0.3)

var config: PoiConfig = preload("res://data/config/poi.tres")
## Raid seconds the remaining events go off at, soonest first.
var schedule: Array[float] = []
## Events so far this raid (see event_started).
var events: Array[Dictionary] = []
## The sealed weapon caches standing at the map's cache spots.
var caches: Array[LootBox] = []
## On a floor: its events still to come (FloorLoot.events()), soonest first.
var floor_events: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()

var _raid: RaidController


func _ready() -> void:
	add_to_group("raid_events")
	if GameState.raid.has("seed"):
		rng.seed = int(GameState.raid.seed) + 7919
	else:
		rng.randomize()
	_setup.call_deferred()


func _setup() -> void:
	_raid = get_tree().get_first_node_in_group("raid_controller") as RaidController
	if _raid == null:
		return
	if _level() is FloorLevel:
		_setup_floor(_level() as FloorLevel)
		return
	for spot: Dictionary in spots():
		if spot.kind == "cache":
			var cache := _make_box(CACHE, spot.at)
			cache.name = "SealedCache_%s" % spot.poi.poi_id
			caches.append(cache)
	for i in rng.randi_range(config.event_count.x, config.event_count.y):
		schedule.append(_raid.raid_seconds() * rng.randf_range(config.event_window.x, config.event_window.y))
	schedule.sort()
	while not schedule.is_empty() and schedule[0] < _raid.start_offset:
		var time: float = schedule.pop_front()
		var choice := pick()
		if not choice.is_empty():
			start(choice.kind, choice.poi, choice.at, time)


func _physics_process(_delta: float) -> void:
	if _raid and not _raid.is_over() and not floor_events.is_empty() and _raid.elapsed >= float(floor_events[0].time):
		start_floor_event(floor_events.pop_front())
	if _raid == null or _raid.is_over() or schedule.is_empty() or _raid.elapsed < schedule[0]:
		return
	schedule.pop_front()
	var choice := pick()
	if not choice.is_empty():
		start(choice.kind, choice.poi, choice.at)


## A floor's events (FloorLoot.events()): the weapon cache stands sealed in its room from the start;
## each goes off at its time on the floor.
func _setup_floor(floor_level: FloorLevel) -> void:
	for event in FloorLoot.events(floor_level.plan):
		var room: FloorRoom = floor_level.rooms[int(event.room)]
		event["at"] = floor_level.plan.room_centre(int(event.room))
		event["rules"] = FloorLoot.rules(floor_level.plan.floor_number, floor_level.plan.theme, room.type())
		event["place"] = room.poi.poi_name() if room.poi else "the %s" % str(RoomLibrary.entry_of(str(room.room.template)).get("display_name", "room")).to_lower()
		if event.kind == "cache":
			var cache := _make_box(CACHE, event.at, int(event.seed), event.rules)
			cache.name = "FloorCache%d" % room.id()
			caches.append(cache)
			room.event_boxes.append(cache)
		floor_events.append(event)
	floor_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.time) < float(b.time))


## Sets off a floor event (FloorLoot.events()) now: the airdrop comes down into its room, the cache in its
## room opens. Announced and heard like a raid event. Returns the event.
func start_floor_event(floor_event: Dictionary) -> Dictionary:
	var event := {"kind": floor_event.kind, "poi": null, "poi_name": floor_event.place, "at": floor_event.at,
		"time": _raid.elapsed if _raid else 0.0, "box": null, "ready": false, "past": false, "rolled": 0, "taken": 0,
		"seed": floor_event.seed, "rules": floor_event.rules, "room": floor_event.room}
	events.append(event)
	match str(event.kind):
		"airdrop":
			_airdrop(event)
			var level := _level() as FloorLevel
			if level and event.box:
				level.rooms[int(event.room)].event_boxes.append(event.box)
		"cache":
			_cache(event)
	_announce(event)
	_call_ai(event)
	event_started.emit(event)
	return event


## Every place an event can happen: [{"poi", "kind" ("" for airdrop or truck), "at"}].
func spots() -> Array:
	var result := []
	for node in get_tree().get_nodes_in_group("pois"):
		var poi := node as PointOfInterest
		for child in poi.get_children():
			if child is Marker3D and child.name.begins_with("EventSpot"):
				var kind := str(child.name).trim_prefix("EventSpot").trim_prefix("_")
				result.append({"poi": poi, "kind": kind if kind in KINDS else "", "at": child.global_position})
	return result


## A place and kind for the next event: a random spot that hasn't had one, at a POI you can get into
## now (its requirement met), whose cache (for a cache spot) is still sealed. {} if there's none.
func pick() -> Dictionary:
	var used := events.map(func(event: Dictionary) -> Vector3: return event.at)
	var options := spots().filter(func(spot: Dictionary) -> bool:
		return not spot.at in used and spot.poi.requirement_met())
	if options.is_empty():
		return {}
	var choice: Dictionary = options[rng.randi_range(0, options.size() - 1)]
	var kind: String = choice.kind if choice.kind != "" else ["airdrop", "truck"][rng.randi_range(0, 1)]
	return {"poi": choice.poi, "kind": kind, "at": choice.at}


## Sets off a `kind` event at `poi`, at `at`. Returns the event. With `past_time` (raid seconds before you
## joined) it went off then: _settle_past().
func start(kind: String, poi: PointOfInterest, at: Vector3, past_time := -1.0) -> Dictionary:
	var event := {"kind": kind, "poi": poi, "poi_name": poi.poi_name(), "at": at, "time": _raid.elapsed if _raid else 0.0,
		"box": null, "ready": false, "past": past_time >= 0.0, "rolled": 0, "taken": 0}
	if past_time >= 0.0:
		event.time = past_time
	events.append(event)
	poi.event_at = event.time
	poi.event_until = event.time + config.event_heat_seconds
	poi.event_name = TITLES.get(kind, kind)
	if event.past:
		_settle_past(event)
		return event
	match kind:
		"airdrop":
			_airdrop(event)
		"truck":
			_truck(event)
		"cache":
			_cache(event)
	_announce(event)
	_call_ai(event)
	event_started.emit(event)
	return event


## An event that went off before you joined: its crate is already where it ends up (an airdrop's landed,
## a truck parked with its cargo crate, a cache unsealed), searchable, with ScavRuns.loot_taken() of its
## items gone for the time since (seeded in a seeded raid). No sound, flare, announcement or AI call.
func _settle_past(event: Dictionary) -> void:
	var box: LootBox = null
	match str(event.kind):
		"airdrop":
			box = _make_box(AIRDROP, event.at)
			box.name = "AirdropCrate"
		"truck":
			var truck := TRUCK.instantiate() as Node3D
			truck.name = "SupplyTruck"
			_level().add_child(truck)
			truck.global_position = event.at
			Bot.walk_through(truck)
			box = _make_box(CARGO, event.at + Vector3(-3.0, 0, 0))
			box.name = "TruckCargo"
		"cache":
			for each in caches:
				if is_instance_valid(each) and each.sealed and each.global_position.distance_to(event.at) < 0.5:
					box = each
			if box == null:
				box = _make_box(CACHE, event.at)
				caches.append(box)
	if box == null:
		return
	box.unseal()
	event.box = box
	event.ready = true
	var roll := RandomNumberGenerator.new()
	roll.seed = hash([int(GameState.raid.seed), "event_taken", events.size()]) if GameState.raid.has("seed") else randi()
	var passed := (_raid.start_offset if _raid else 0.0) - float(event.time)
	event.rolled = box.grid.items.size() if box.grid else 0
	event.taken = ScavRuns.pick_over(box.grid, ScavRuns.loot_taken(passed, _raid.raid_seconds() if _raid else 900.0), roll)


## The HUD line for `event`: "A plane is dropping supplies over the Main hall".
static func describe(event: Dictionary) -> String:
	match str(event.kind):
		"airdrop":
			return "A plane is dropping supplies over %s" % event.poi_name
		"truck":
			return "A supply truck is pulling in at %s" % event.poi_name
		"cache":
			return "A weapon cache just unlocked in %s" % event.poi_name
	return str(event.poi_name)


func _airdrop(event: Dictionary) -> void:
	_sound(PLANE, event.at)
	_flare(event.at, AIRDROP_FLARE)
	var crate := _make_box(AIRDROP, event.at + Vector3.UP * DROP_HEIGHT, int(event.get("seed", 0)), event.get("rules", {}))
	crate.name = "AirdropCrate"
	event.box = crate
	var chute := MeshInstance3D.new()
	chute.name = "Parachute"
	var dome := SphereMesh.new()
	dome.radius = 1.8
	dome.height = 1.6
	dome.is_hemisphere = true
	chute.mesh = dome
	chute.position = Vector3(0, 3.2, 0)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.85, 0.85, 0.8)
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	chute.material_override = cloth
	crate.add_child(chute)
	var tween := crate.create_tween()
	tween.tween_property(crate, "global_position", event.at, config.airdrop_fall_seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(func() -> void:
		chute.queue_free()
		crate.unseal()
		event.ready = true
		NoiseSystem.emit_noise(event.at, 30.0, null, &"airdrop"))


func _truck(event: Dictionary) -> void:
	var truck := TRUCK.instantiate() as Node3D
	truck.name = "SupplyTruck"
	_level().add_child(truck)
	truck.global_position = event.at + Vector3(-TRUCK_RUN, 0, 0)
	_set_solid(truck, false)  # Drives through nothing on the way in.
	var horn := AudioStreamPlayer3D.new()
	horn.stream = HORN
	horn.bus = &"Effects"
	horn.max_distance = config.event_noise_radius
	horn.unit_size = 20.0
	truck.add_child(horn)
	horn.play()
	var tween := truck.create_tween()
	tween.tween_property(truck, "global_position", event.at, config.truck_arrive_seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(func() -> void:
		_set_solid(truck, true)
		Bot.walk_through(truck)  # Solid for you, not for the AI (it isn't on its navmesh).
		var cargo := _make_box(CARGO, event.at + Vector3(-3.0, 0, 0))
		cargo.name = "TruckCargo"
		cargo.unseal()
		event.box = cargo
		event.ready = true)


func _cache(event: Dictionary) -> void:
	var cache: LootBox = null
	for each in caches:
		if is_instance_valid(each) and each.sealed and each.global_position.distance_to(event.at) < 0.5:
			cache = each
	if cache == null:
		cache = _make_box(CACHE, event.at, int(event.get("seed", 0)), event.get("rules", {}))
		caches.append(cache)
	_sound(KLAXON, event.at, cache)
	_flare(event.at, CACHE_FLARE)
	cache.unseal()
	event.box = cache
	event.ready = true


## Announces it on the HUD and makes it heard: a sound marker for the player, AI within earshot.
func _announce(event: Dictionary) -> void:
	var hud := _level().get_node_or_null("HUD")
	if hud and hud.has_method("announce"):
		hud.announce(TITLES.get(event.kind, "EVENT"), describe(event), ANNOUNCE_COLOR)
	NoiseSystem.emit_noise(event.at, config.event_noise_radius, null, &"event")


## AI within earshot that isn't fighting may head for it: a Scav with PoiConfig.rush_chance_scav, an AI
## PMC by its squad's personality (Bot.rush_chance(): a Looter or Chad likely, a Rat only close and
## quiet, a Quester never). A boss and its guards stay on their haunt; a squad goes if its leader does
## (its followers go with it).
func _call_ai(event: Dictionary) -> void:
	for node in get_tree().get_nodes_in_group("bots"):
		var bot := node as Bot
		if bot == null or bot.is_dead or not bot.ai_enabled or bot.state == Bot.State.COMBAT or bot.is_boss() or bot.is_guard() \
				or bot.is_follower():
			continue
		if bot.global_position.distance_to(event.at) > config.event_noise_radius:
			continue
		var chance := config.rush_chance_scav if bot.side == Actor.Side.SCAV else bot.rush_chance(event.at)
		if rng.randf() < chance:
			bot.rush_to(event.at)


## A sealed event crate of `container` at `at` (rolled when unsealed; on a floor from `loot_seed` with the
## floor's `rules`). The AI walks through it (Bot.walk_through()).
func _make_box(container: LootContainer, at: Vector3, loot_seed := 0, rules := {}) -> LootBox:
	var box := LootBox.new()
	box.container = container
	box.sealed = true
	box.ignore_poi = true
	box.loot_seed = loot_seed
	box.loot_rules = rules
	_level().add_child(box)
	box.global_position = at
	Bot.walk_through(box)  # It isn't on the navmesh baked at raid start: the AI walks through it.
	return box


func _flare(at: Vector3, color: Color) -> void:
	var flare: Node3D = FLARE.new()
	flare.color = color
	_level().add_child(flare)
	flare.global_position = at + Vector3.UP * 0.5


func _sound(stream: AudioStream, at: Vector3, parent: Node = null) -> void:
	var sound := AudioStreamPlayer3D.new()
	sound.stream = stream
	sound.bus = &"Effects"
	sound.max_distance = config.event_noise_radius * 1.5
	sound.unit_size = 25.0
	(parent if parent else _level()).add_child(sound)
	sound.global_position = at + Vector3.UP * (12.0 if parent == null else 0.5)
	sound.play()
	if parent == null:
		sound.finished.connect(sound.queue_free)


## Turns the collision of a prop's bodies on or off.
static func _set_solid(prop: Node, solid: bool) -> void:
	for node in prop.find_children("*", "CollisionObject3D", true, false):
		var body := node as CollisionObject3D
		if solid:
			body.collision_layer = body.get_meta("events_layer", body.collision_layer)
		else:
			body.set_meta("events_layer", body.collision_layer)
			body.collision_layer = 0


func _level() -> Node:
	return get_parent() if get_parent() else get_tree().current_scene
