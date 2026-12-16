class_name FloorGenerator
extends RefCounted
## Lays out a floor (DESIGN.md §5.3) as data, a FloorPlan: everything comes from (seed, floor, side) through
## seeded RandomNumberGenerators, so the same three always give the same floor. FloorBuilder builds it.
## The layout: Start is a 1x1 room at grid cell (0, 0); the rest of the body grows from it one room at a
## time (a footprint picked by floors.json shapes, put against a free edge of a random room already
## placed, through a door, or by floors.json corridors "apart" a cell or two away down a corridor:
## _attach()); then extra doors between some neighbouring rooms (grid.loops); then the Boss room against
## (or down a corridor from) a room at the greatest distance from Start (so the Boss room is the farthest,
## by doors), with one door; then the Locked Key Rooms and Secret rooms as 1x1 dead ends (a locked door,
## or a cracked wall, never down a corridor) off rooms nearer Start than the Boss room's neighbour, never
## against the Boss room.
## Then the room types: one always-open Extraction room a few rooms from Start (extraction.always_distance),
## the extra extracts rolled for the floor (conditional: pay, an item or a power switch in another room;
## hidden: inside a Secret room), the Supply room, the floor's loot rooms (Treasure rooms: LootRooms
## counts, never next to Start; each one's chest tier and twist from its own stream), Wandering Trader /
## Challenge rooms by their chances, then Loot (mix.loot_share) and Combat for the rest. No Extraction room touches the Boss room
## or has a door to it. Each room takes a template from its theme's pool (RoomLibrary) that serves its
## type, has its footprint and a socket on every edge it has a door on. A layout that breaks a rule is
## thrown away and laid out again from the next sub-seed (FloorPlan.attempts).
## Then the landmarks (DESIGN.md §5.3): some rooms are named after the theme's landmarks (pois.json
## themes), the ones `wanted` (your quests' places) first: _place_landmarks().
## Then the teleporters (DESIGN.md §5.2): _place_teleporters(); then each Combat room's trial (timed, no
## reloading, ambush: _place_trials()) and its enemy wave (data/waves, WaveTable: _place_waves()).
## Its own streams: the layout, the room types and templates ("layout"), the enemies and AI PMC starts
## ("spawns"), the landmarks ("landmarks"), the teleporters ("teleporters"), the trials ("trials") and the
## waves ("waves"); a container's loot is seeded by the builder from (seed, floor, room, marker).

const ATTEMPTS := 24
## The room types AI PMCs can start in (_place_enemies()): not Start, never Combat (they'd stand in its
## fight without holding its doors: DESIGN.md §5.5), not the dead ends or the Boss room.
const PMC_START_TYPES := ["loot", "supply", "extraction", "trader", "treasure", "challenge"]


## The floor `floor_number` of the run seeded `run_seed`, as `side` ("pmc" or "scav"). `wanted`: landmark
## ids your quests need (GameState.run "landmarks": QuestLog.wanted_landmarks()), named first.
static func plan(run_seed: int, floor_number: int, side := "pmc", wanted: Array = []) -> FloorPlan:
	var started := Time.get_ticks_usec()
	var result: FloorPlan = null
	for attempt in ATTEMPTS:
		result = _attempt(run_seed, floor_number, side, attempt, true)
		if result:
			break
	if result == null:
		push_error("FloorGenerator: no layout kept every rule for seed %d floor %d" % [run_seed, floor_number])
		result = _attempt(run_seed, floor_number, side, ATTEMPTS, false)
	_place_landmarks(result, wanted)
	_place_teleporters(result)
	_place_trials(result)
	_place_waves(result)
	result.plan_usec = Time.get_ticks_usec() - started
	return result


## What breaks a rule in `plan` (empty if nothing): every room reachable from Start, the Boss room the
## farthest, one Boss room with one door, 1-3 extraction rooms with one always-open among them, none
## touching the Boss room, one reachable without going through it, Locked rooms only on their floors, the
## floor's count of loot rooms (plan.loot_rooms), none of them next to the Start room.
static func rule_problems(plan: FloorPlan) -> Array[String]:
	var found: Array[String] = []
	var reach := plan.distances()
	if reach.size() != plan.rooms.size():
		found.append("%d rooms can't be reached from Start" % (plan.rooms.size() - reach.size()))
	if plan.of_type("boss").size() != 1 or plan.boss < 0:
		found.append("not exactly one Boss room")
		return found
	var boss_distance := int(reach.get(plan.boss, -1))
	for room in plan.rooms:
		if room.id != plan.boss and int(reach.get(room.id, 0)) >= boss_distance:
			found.append("room %d is as far from Start as the Boss room" % room.id)
	if plan.boss_room().doors.size() != 1:
		found.append("the Boss room has %d doors" % plan.boss_room().doors.size())
	var extraction := plan.extraction_rooms()
	if extraction.size() < 1 or extraction.size() > 3:
		found.append("%d extraction rooms" % extraction.size())
	if extraction.filter(func(room: Dictionary) -> bool: return room.extract == "always").size() != 1:
		found.append("not exactly one always-open extract")
	var near := plan.touching(plan.boss) + plan.neighbours(plan.boss)
	for room in extraction:
		if room.id in near:
			found.append("extraction room %d is next to the Boss room" % room.id)
	var around := plan.distances(plan.start, plan.boss)
	if not extraction.any(func(room: Dictionary) -> bool: return around.has(room.id)):
		found.append("no extraction room is reachable without the Boss room")
	if not plan.of_type("locked").is_empty() and not FloorConfig.locked_on(plan.floor_number):
		found.append("a Locked Key Room on floor %d" % plan.floor_number)
	var loot_rooms := plan.of_type("treasure")
	if loot_rooms.size() != plan.loot_rooms:
		found.append("%d loot rooms, not the floor's %d" % [loot_rooms.size(), plan.loot_rooms])
	var near_start := plan.touching(plan.start) + plan.neighbours(plan.start)
	for room in loot_rooms:
		if room.id in near_start:
			found.append("loot room %d is next to the Start room" % room.id)
	return found


static func _attempt(run_seed: int, floor_number: int, side: String, attempt: int, strict: bool) -> FloorPlan:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, floor_number, "layout", attempt])
	var plan := FloorPlan.new()
	plan.run_seed = run_seed
	plan.floor_number = floor_number
	plan.side = side
	plan.tier = FloorConfig.tier_of(floor_number)
	plan.theme = str(plan.tier.get("theme", ""))
	plan.scaling = FloorConfig.scaling(floor_number)
	plan.cell = FloorConfig.cell_size()
	plan.attempts = attempt + 1
	var pool := RoomLibrary.for_theme(plan.theme)
	var mix := FloorConfig.mix()
	var exits := FloorConfig.extraction()
	var span := FloorConfig.room_range(floor_number)
	var total := rng.randi_range(span.x, span.y)
	# What the floor gets: Locked Key Rooms on their floors, the extra extracts, a Secret room.
	var locked := 0
	if FloorConfig.locked_on(floor_number) and str(plan.tier.get("key", "")) != "":
		var count := PmcAi.pair(PmcAi.dict(mix.get("locked")).get("count"), [1, 1])
		locked = rng.randi_range(int(count[0]), int(count[1]))
	var extras: Array[String] = []
	for chance: Variant in exits.get("extra_chances", []):
		var kind := _weighted(rng, PmcAi.dict(exits.get("extra_kinds")))
		if rng.randf() < float(chance):
			extras.append(kind)
	var hidden := extras.count("hidden")
	var secret := maxi(hidden, 1 if _rolls(rng, mix, "secret", floor_number) else 0)
	var body := maxi(total - 1 - locked - secret, 6)
	# The body, grown from Start.
	plan.start = plan.add_room(_room("start", "1x1", Vector2i.ZERO))
	var shapes := PmcAi.dict(FloorConfig.data().get("shapes"))
	var apart := PmcAi.number(FloorConfig.corridors(), "apart", 0.0)
	for i in body - 1:
		var shape := _weighted(rng, shapes)
		var placed := _attach(plan, rng, shape, "", range(plan.rooms.size()), [], "door", "", rng.randf() < apart)
		if placed < 0:
			placed = _attach(plan, rng, shape, "", range(plan.rooms.size()), [])
		if placed < 0:
			_attach(plan, rng, "1x1", "", range(plan.rooms.size()), [])
	var body_ids: Array[int] = []
	body_ids.assign(range(plan.rooms.size()))
	var loops := PmcAi.number(FloorConfig.grid(), "loops", 0.25)
	for a in body_ids:
		for b in body_ids:
			if b <= a or not b in plan.touching(a) or b in plan.neighbours(a):
				continue
			if rng.randf() < loops:
				var pairs := _shared_edges(plan, a, b)
				var pair: Array = pairs[rng.randi_range(0, pairs.size() - 1)]
				plan.add_door(a, b, pair[0], pair[1])
	var reach := plan.distances()
	var farthest := 0
	for id in body_ids:
		farthest = maxi(farthest, int(reach[id]))
	# The Boss room, off a room at the greatest distance.
	var far: Array[int] = []
	far.assign(body_ids.filter(func(id: int) -> bool: return int(reach[id]) == farthest))
	var boss_shapes := {}
	for entry in pool:
		if "boss" in entry.types:
			boss_shapes[entry.shape] = float(boss_shapes.get(entry.shape, 0.0)) + float(entry.weight)
	while plan.boss < 0 and not boss_shapes.is_empty():
		var shape := _weighted(rng, boss_shapes)
		boss_shapes.erase(shape)
		plan.boss = _attach(plan, rng, shape, "boss", far, [], "door", "", rng.randf() < apart)
		if plan.boss < 0:
			plan.boss = _attach(plan, rng, shape, "boss", far, [])
	if plan.boss < 0:
		if strict:
			return null
		plan.boss = _attach(plan, rng, "1x1", "boss", body_ids, [])
	# Locked and Secret rooms: dead ends nearer Start than the Boss room's neighbour.
	var leaf_parents: Array[int] = []
	leaf_parents.assign(body_ids.filter(func(id: int) -> bool: return int(reach[id]) <= farthest - 1))
	for i in locked + secret:
		var type := "locked" if i < locked else "secret"
		var door := "locked" if type == "locked" else "secret"
		var id := _attach(plan, rng, "1x1", type, leaf_parents, [plan.boss], door, str(plan.tier.get("key", "")) if type == "locked" else "")
		if id < 0:
			if strict:
				return null
			continue
		if type == "secret" and i - locked < hidden:
			plan.rooms[id].extract = "hidden"
	reach = plan.distances()
	for room in plan.rooms:
		room.distance = int(reach.get(room.id, -1))
	if not _assign_types(plan, rng, pool, body_ids, extras, floor_number) and strict:
		return null
	_pick_templates(plan, rng, pool)
	_roll_chests(plan)
	_place_enemies(plan)
	if strict and not rule_problems(plan).is_empty():
		return null
	return plan


static func _room(type: String, shape: String, origin: Vector2i) -> Dictionary:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in FloorConfig.SHAPES[shape]:
		cells.append(cell + origin)
	return {"type": type, "shape": shape, "origin": origin, "cells": cells, "template": "", "template_name": "",
		"distance": 0, "enemies": 0, "guards": 0, "extract": "", "condition": {}, "power_switch": false, "pmc_spawn": false,
		"landmark": "", "chest_tier": "", "twist": "", "teleporter": false, "wave": "", "trial": "", "ambush_wave": ""}


## Puts a `shape` room of `type` against a free edge of one of `parents`, with a door of `kind` (`key`)
## between them, none of its cells touching a room in `avoid`; `apart`: a cell or more away instead, down a
## corridor from that edge (_corridor()). Returns its id, or -1 if it fits nowhere.
static func _attach(plan: FloorPlan, rng: RandomNumberGenerator, shape: String, type: String, parents: Array,
		avoid: Array, kind := "door", key := "", apart := false) -> int:
	var options := []
	for parent: int in parents:
		for at: Vector2i in plan.rooms[parent].cells:
			for step: Vector2i in RoomTemplate.SIDES.values():
				if plan.is_free(at + step):
					options.append([parent, at, step])
	_shuffle(options, rng)
	var footprint: Array = FloorConfig.SHAPES[shape].duplicate()
	for option: Array in options:
		var path: Array[Vector2i] = []
		var entry: Vector2i = option[1] + option[2]
		if apart:
			path = _corridor(plan, rng, option[1], option[2])
			if path.is_empty():
				continue
			entry = path.pop_back()
		_shuffle(footprint, rng)
		for anchor: Vector2i in footprint:
			var origin: Vector2i = entry - anchor
			var room := _room(type, shape, origin)
			if room.cells.any(func(cell: Vector2i) -> bool: return not plan.is_free(cell) or cell in path):
				continue
			if apart and room.cells.any(func(cell: Vector2i) -> bool:  # Down a corridor: not against the room it leaves.
					return RoomTemplate.SIDES.values().any(func(step: Vector2i) -> bool: return plan.room_at(cell + step) == int(option[0]))):
				continue
			if room.cells.any(func(cell: Vector2i) -> bool:
					return RoomTemplate.SIDES.values().any(func(step: Vector2i) -> bool: return plan.room_at(cell + step) in avoid)):
				continue
			var id := plan.add_room(room)
			plan.add_door(option[0], id, option[1], entry, kind, key, path)
			return id
	return -1


## A corridor's way out of cell `at` through its `step` edge (floors.json corridors: "length" cells long,
## a "bend" chance of one turn): its free cells in order, then the cell the room beyond starts on (the last
## entry). Empty if a cell on the way is taken.
static func _corridor(plan: FloorPlan, rng: RandomNumberGenerator, at: Vector2i, step: Vector2i) -> Array[Vector2i]:
	var table := FloorConfig.corridors()
	var span := PmcAi.pair(table.get("length"), [1, 2])
	var length := rng.randi_range(int(span[0]), int(span[1]))
	var turn := step
	var bend_at := length + 1  # The step that turns (1..length); past the end: straight.
	if rng.randf() < PmcAi.number(table, "bend", 0.0):
		turn = Vector2i(step.y, step.x) * (1 if rng.randf() < 0.5 else -1)
		bend_at = rng.randi_range(1, length)
	var result: Array[Vector2i] = []
	var cell := at + step
	for i in length + 1:
		if i > 0:
			cell += step if i < bend_at else turn
		if i < length and not plan.is_free(cell):
			return []
		result.append(cell)
	return result


## The cell pairs (one in `a`, one in `b`) where the two rooms touch.
static func _shared_edges(plan: FloorPlan, a: int, b: int) -> Array:
	var pairs := []
	for at: Vector2i in plan.rooms[a].cells:
		for step: Vector2i in RoomTemplate.SIDES.values():
			if plan.room_at(at + step) == b:
				pairs.append([at, at + step])
	return pairs


## The edges of room `id` that have a door, in its template's terms ("x,y,side" from its origin).
static func door_edges(plan: FloorPlan, id: int) -> PackedStringArray:
	var edges := PackedStringArray()
	var room := plan.rooms[id]
	for door_id: int in room.doors:
		var door := plan.doors[door_id]
		var mine := plan.door_cell(door, id)
		for side: String in RoomTemplate.SIDES:
			if RoomTemplate.SIDES[side] == plan.door_step(door, id):
				var local: Vector2i = mine - room.origin
				edges.append("%d,%d,%s" % [local.x, local.y, side])
	return edges


static func _can_serve(plan: FloorPlan, pool: Array[Dictionary], id: int, type: String) -> bool:
	return not RoomLibrary.fitting(pool, type, plan.rooms[id].shape, door_edges(plan, id)).is_empty()


## Gives the body rooms (not Start) their types. False if there was nowhere for the always-open extract.
static func _assign_types(plan: FloorPlan, rng: RandomNumberGenerator, pool: Array[Dictionary], body_ids: Array[int],
		extras: Array[String], floor_number: int) -> bool:
	var exits := FloorConfig.extraction()
	var mix := FloorConfig.mix()
	var near := plan.touching(plan.boss) + plan.neighbours(plan.boss)
	var free: Array[int] = []
	free.assign(body_ids.filter(func(id: int) -> bool: return id != plan.start and plan.rooms[id].type == ""))
	var span := PmcAi.pair(exits.get("always_distance"), [2, 4])
	var exit_ok := func(id: int) -> bool: return not id in near and _can_serve(plan, pool, id, "extraction")
	var options := free.filter(func(id: int) -> bool:
		return exit_ok.call(id) and plan.rooms[id].distance >= int(span[0]) and plan.rooms[id].distance <= int(span[1]))
	if options.is_empty():  # A small floor: the nearest to the range.
		options = free.filter(exit_ok)
		var best := 1 << 30
		for id: int in options:
			best = mini(best, absi(plan.rooms[id].distance - int(span[0])))
		options = options.filter(func(id: int) -> bool: return absi(plan.rooms[id].distance - int(span[0])) == best)
	if options.is_empty():
		return false
	var always: int = options[rng.randi_range(0, options.size() - 1)]
	_set_type(plan, free, always, "extraction")
	plan.rooms[always].extract = "always"
	for kind in extras:
		if kind != "conditional":
			continue
		options = free.filter(exit_ok)
		if options.is_empty():
			continue
		var id: int = options[rng.randi_range(0, options.size() - 1)]
		_set_type(plan, free, id, "extraction")
		plan.rooms[id].extract = "conditional"
		plan.rooms[id].condition = _condition(rng, exits, floor_number)
		if plan.rooms[id].condition.kind == "power":
			var switch_rooms := body_ids.filter(func(other: int) -> bool: return other != id and plan.rooms[other].extract == "")
			plan.rooms[switch_rooms[rng.randi_range(0, switch_rooms.size() - 1)]].power_switch = true
	for i in int(PmcAi.dict(mix.get("supply")).get("count", 1)):
		_assign_one(plan, rng, pool, free, "supply")
	_assign_loot_rooms(plan, rng, pool, free)
	for type in ["trader", "challenge"]:
		if _rolls(rng, mix, type, floor_number):
			_assign_one(plan, rng, pool, free, type)
	_shuffle(free, rng)
	var loot := roundi(free.size() * PmcAi.number(mix, "loot_share", 0.3))
	for i in free.size():
		var id := free[i]
		plan.rooms[id].type = "loot" if i < loot and _can_serve(plan, pool, id, "loot") else "combat"
	return true


## The floor's loot rooms (Treasure rooms, DESIGN.md §5.6): LootRooms.count_range() of them (the count
## kept in plan.loot_rooms), each a room that can serve one and isn't next to the Start room (no door to it,
## no wall shared with it); their chest tier and twist come from each room's own stream (LootRooms.room_roll()).
static func _assign_loot_rooms(plan: FloorPlan, rng: RandomNumberGenerator, pool: Array[Dictionary], free: Array[int]) -> void:
	var span := LootRooms.count_range(plan.floor_number)
	plan.loot_rooms = rng.randi_range(span.x, span.y)
	var near := plan.touching(plan.start) + plan.neighbours(plan.start)
	for i in plan.loot_rooms:
		var options := free.filter(func(id: int) -> bool: return not id in near and _can_serve(plan, pool, id, "treasure"))
		if options.is_empty():
			return
		_set_type(plan, free, options[rng.randi_range(0, options.size() - 1)], "treasure")


## Each loot room's chest tier and twist (LootRooms.room_roll(): seeded by the room, never moving the layout).
static func _roll_chests(plan: FloorPlan) -> void:
	for room in plan.rooms:
		if room.type == "treasure":
			var rolled := LootRooms.room_roll(plan, int(room.id))
			room.chest_tier = rolled.tier
			room.twist = rolled.twist


static func _assign_one(plan: FloorPlan, rng: RandomNumberGenerator, pool: Array[Dictionary], free: Array[int], type: String) -> void:
	var options := free.filter(func(id: int) -> bool: return _can_serve(plan, pool, id, type))
	if not options.is_empty():
		_set_type(plan, free, options[rng.randi_range(0, options.size() - 1)], type)


static func _set_type(plan: FloorPlan, free: Array[int], id: int, type: String) -> void:
	plan.rooms[id].type = type
	free.erase(id)


## A conditional extract's condition: pay (roubles by floor), an item to hand over, or the power on.
static func _condition(rng: RandomNumberGenerator, exits: Dictionary, floor_number: int) -> Dictionary:
	var kind := _weighted(rng, PmcAi.dict(exits.get("conditions")))
	var price := PmcAi.pair(exits.get("price"), [6000, 2500])
	var items: Array = exits.get("items", [])
	var item: String = str(items[rng.randi_range(0, items.size() - 1)]) if not items.is_empty() else ""
	match kind:
		"pay":
			return {"kind": "pay", "price": int(price[0]) + int(price[1]) * (floor_number - 1)}
		"item":
			return {"kind": "item", "item": item}
	return {"kind": "power"}


## Each room's template, from those of its type and footprint with a socket on each of its doors.
static func _pick_templates(plan: FloorPlan, rng: RandomNumberGenerator, pool: Array[Dictionary]) -> void:
	for room in plan.rooms:
		var options := RoomLibrary.fitting(pool, room.type, room.shape, door_edges(plan, room.id))
		if options.is_empty():
			options = pool.filter(func(entry: Dictionary) -> bool: return room.type in entry.types and entry.shape == room.shape)
		if options.is_empty():
			push_warning("FloorGenerator: no %s %s template for %s" % [room.shape, room.type, plan.theme])
			continue
		var weights := {}
		for i in options.size():
			weights[str(i)] = float(options[i].weight)
		var entry: Dictionary = options[int(_weighted(rng, weights))]
		room.template = entry.path
		room.template_name = "%s/%s" % [entry.theme, entry.name]


## The enemies (a Combat room's, a Loot room's few, the boss's guards; some are guards by guard_share)
## and the rooms AI PMCs can start in (PMC_START_TYPES two or more doors from Start: never a Combat room,
## whose fight they'd stand in without holding its doors), from the spawns stream.
static func _place_enemies(plan: FloorPlan) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.run_seed, plan.floor_number, "spawns"])
	var row := plan.scaling
	for room in plan.rooms:
		var span := PmcAi.pair(row.get({"combat": "enemies", "loot": "loot_enemies"}.get(room.type, "")), [0, 0])
		var count := rng.randi_range(int(span[0]), int(span[1]))
		for i in count:
			if rng.randf() < PmcAi.number(row, "guard_share"):
				room.guards += 1
			else:
				room.enemies += 1
	if plan.boss >= 0:
		var guards := PmcAi.pair(row.get("boss_guards"), [2, 3])
		plan.rooms[plan.boss].guards = rng.randi_range(int(guards[0]), int(guards[1]))
	var starts := plan.rooms.filter(func(room: Dictionary) -> bool: return room.type in PMC_START_TYPES and int(room.distance) >= 2)
	_shuffle(starts, rng)
	for i in mini(int(row.get("ai_pmcs", 0)), starts.size()):
		starts[i].pmc_spawn = true


## Names rooms after the theme's landmarks (DESIGN.md §5.3), from the "landmarks" stream: first each of
## `wanted` that is this theme's (the list turned by the floor, so the next floor starts on another), in
## a room of a type it can name; then each room whose template is built as landmarks
## (RoomTemplate.landmarks) is one of those not yet named; then landmarks at random until the floor has
## FloorConfig.landmark_count(). A landmark names one room a floor, and never an L, T or U-shaped room
## (its PointOfInterest is a box: FloorConfig.is_rect()).
static func _place_landmarks(plan: FloorPlan, wanted: Array) -> void:
	if not PoiTable.is_theme(plan.theme):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.run_seed, plan.floor_number, "landmarks"])
	var placed := {}
	var mine := wanted.filter(func(id: Variant) -> bool: return not PoiTable.find(plan.theme, str(id)).is_empty())
	if not mine.is_empty():
		var turn := plan.floor_number % mine.size()
		mine = mine.slice(turn) + mine.slice(0, turn)
	for id: Variant in mine:
		_name_room(plan, rng, PoiTable.find(plan.theme, str(id)), placed)
	for room in plan.rooms:
		if room.landmark != "" or not FloorConfig.is_rect(str(room.shape)):
			continue
		var own: Array = RoomLibrary.entry_of(str(room.template)).get("landmarks", [])
		var options := own.filter(func(id: String) -> bool:
			var entry := PoiTable.find(plan.theme, id)
			return not placed.has(id) and not entry.is_empty() and room.type in PoiTable.landmark_rooms(entry))
		if not options.is_empty():
			var id: String = options[rng.randi_range(0, options.size() - 1)]
			room.landmark = id
			placed[id] = true
	var rest: Array = PoiTable.for_place(plan.theme).filter(func(entry: Dictionary) -> bool: return not placed.has(str(entry.id)))
	_shuffle(rest, rng)
	for entry: Dictionary in rest:
		if placed.size() >= FloorConfig.landmark_count(plan.floor_number):
			break
		_name_room(plan, rng, entry, placed)


## Names a free room that `entry` (a landmark) can name, picked with `rng`. False if there's none.
static func _name_room(plan: FloorPlan, rng: RandomNumberGenerator, entry: Dictionary, placed: Dictionary) -> bool:
	var id := str(entry.get("id", ""))
	if id == "" or placed.has(id):
		return false
	var types := PoiTable.landmark_rooms(entry)
	var options := plan.rooms.filter(func(room: Dictionary) -> bool: return room.landmark == "" and FloorConfig.is_rect(str(room.shape)) and room.type in types)
	if options.is_empty():
		return false
	options[rng.randi_range(0, options.size() - 1)].landmark = id
	placed[id] = true
	return true


## True if a floor gets a `type` room this time (mix: chance, from a first floor). Always rolls once.
## The teleporters (DESIGN.md §5.2; floors.json teleporters): a room of a type in "always" (Start) has one,
## one of a type in "never" (Boss, Secret, Locked) never does, any other by "chance" (about 1 in 4), rolled
## room by room on their own stream ("teleporters") so they move nothing else.
static func _place_teleporters(plan: FloorPlan) -> void:
	var table := FloorConfig.teleporters()
	var always: Array = table.get("always", [])
	var never: Array = table.get("never", [])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.run_seed, plan.floor_number, "teleporters"])
	for room in plan.rooms:
		var type := str(room.type)
		room.teleporter = type in always or (not type in never and rng.randf() < PmcAi.number(table, "chance", 0.0))


## The trials (DESIGN.md §5.2; combat_rooms.json trials): each Combat room with enemies may be a timed, a
## no-reloading or an ambush room (CombatRooms.roll_trial(): its floor's chance, then a kind by weight from
## its floor), room by room on their own stream ("trials"), so they move nothing else.
static func _place_trials(plan: FloorPlan) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.run_seed, plan.floor_number, "trials"])
	for room in plan.rooms:
		if room.type == "combat" and int(room.enemies) + int(room.guards) > 0:
			room.trial = CombatRooms.roll_trial(rng, plan.floor_number)


## The waves (DESIGN.md §5.5; data/waves): each Combat room with enemies takes a wave that fits its floor and
## theme (WaveTable.pick(), by weight), an ambush room a second one for its second wave, on their own
## stream ("waves"): who its enemies are, while the floor's row (_place_enemies()) says how many.
static func _place_waves(plan: FloorPlan) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plan.run_seed, plan.floor_number, "waves"])
	for room in plan.rooms:
		if room.type == "combat" and int(room.enemies) + int(room.guards) > 0:
			room.wave = WaveTable.pick(rng, plan.floor_number, plan.theme, "combat")
			var second := WaveTable.pick(rng, plan.floor_number, plan.theme, "ambush")
			room.ambush_wave = second if room.trial == "ambush" else ""


static func _rolls(rng: RandomNumberGenerator, mix: Dictionary, type: String, floor_number: int) -> bool:
	var entry := PmcAi.dict(mix.get(type))
	var roll := rng.randf()
	return floor_number >= int(entry.get("from", 1)) and roll < PmcAi.number(entry, "chance", 0.0)


## A key of `weights` ({key: weight}), picked by weight in key order.
static func _weighted(rng: RandomNumberGenerator, weights: Dictionary) -> String:
	var keys := weights.keys()
	keys.sort()
	var sum := 0.0
	for key: Variant in keys:
		sum += maxf(float(weights[key]), 0.0)
	var roll := rng.randf() * sum
	for key: Variant in keys:
		roll -= maxf(float(weights[key]), 0.0)
		if roll < 0.0:
			return str(key)
	return str(keys.back()) if not keys.is_empty() else ""


## Shuffles `items` in place with `rng` (never the global generator).
static func _shuffle(items: Array, rng: RandomNumberGenerator) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = items[i]
		items[i] = items[j]
		items[j] = swap
