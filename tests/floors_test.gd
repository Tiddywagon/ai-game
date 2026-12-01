extends "res://tests/test_base.gd"
## Generated floors (DESIGN.md §5.3; plan E19a): floors.json and its checks, the room templates found by
## scanning their folders (a new file is picked up), the layout as data (the same seed and floor give the
## same floor, other seeds differ; room counts by floor; Boss the farthest; no Extraction room next to
## it; every room reachable; Locked Key Rooms only on their floors; 1-3 extracts with one always-open a
## few rooms from Start; themes by depth; the depth scaling table), then built levels: the navigation
## mesh reaching every room through its doors, the combat lock, the secret wall, the locked door with its
## key, the sealed stairs and the post-boss extract, extract zones by kind, seeded containers and
## spawns, the minimap and the floor map, the debug regenerate and the generation time budget.
## The run flow (plan E19b): the run on the profile (seed, side, floor, deepest, floors cleared, kills,
## bosses, the floor-entry gear) saved before floor 1 is built and at every floor entry, the save upgrade,
## the floor stats.

const CONFIG := "res://scripts/floors/floor_config.gd"
const LIBRARY := "res://scripts/floors/room_library.gd"
const GENERATOR := "res://scripts/floors/floor_generator.gd"
const SEEDS := [1, 7, 42, 99, 1234, 31337, 2024, 555]

var config: GDScript
var library: GDScript
var generator: GDScript


func run() -> void:
	config = load(CONFIG)
	library = load(LIBRARY)
	generator = load(GENERATOR)
	fresh_profile(0)
	_data()
	_templates()
	_layouts()
	await _built()
	await _budget()
	_run_state()


func _data() -> void:
	section("floors.json")
	check(config.problems().is_empty(), "floors.json has no problems: %s" % [config.problems()])
	check(config.bottom() == 12, "twelve floors, 12 the bottom")
	var themes := []
	for floor_number in range(1, 13):
		themes.append(config.theme_of(floor_number))
	check(themes == ["customs", "customs", "foundry", "foundry", "pinewood", "pinewood", "bayside", "bayside",
		"megamall", "megamall", "lab_zero", "lab_zero"], "themes by depth: Customs 1-2, Foundry 3-4, Pinewood 5-6, Bayside 7-8, Megamall 9-10, Lab Zero 11-12")
	check(config.room_range(1) == Vector2i(8, 12) and config.room_range(12) == Vector2i(18, 22), "8-12 rooms on floor 1, 18-22 on floor 12")
	var growing := true
	for floor_number in range(2, 13):
		growing = growing and config.room_range(floor_number).x >= config.room_range(floor_number - 1).x
	check(growing, "the room count grows evenly with depth")
	var locked := []
	for floor_number in range(1, 13):
		if config.locked_on(floor_number):
			locked.append(floor_number)
	check(locked == [4, 6, 7, 8, 9, 10, 11, 12], "Locked Key Rooms on floors 4, 6, 7-8, 9-10 and 11-12 only")
	check(str(config.tier_of(11).get("entry_item", "")) == "lab_keycard", "going down into Lab Zero needs the Lab Zero keycard")
	var harder := true
	for floor_number in range(2, 13):
		var row: Dictionary = config.scaling(floor_number)
		var above: Dictionary = config.scaling(floor_number - 1)
		harder = harder and float(row.boss_health) >= float(above.boss_health) and int(row.ai_pmcs) >= int(above.ai_pmcs) \
			and int(row.enemies[1]) >= int(above.enemies[1]) and int(row.boss_guards[1]) >= int(above.boss_guards[1])
	check(harder, "depth scaling: enemies, AI PMCs, boss health and guards never fall going deeper")
	check(float(config.scaling(12).boss_health) > float(config.scaling(1).boss_health) and int(config.scaling(12).ai_pmcs) > int(config.scaling(1).ai_pmcs),
		"floor 12 is much harder than floor 1")
	# Broken copies: every check catches its mistake.
	var good: Dictionary = config.data().duplicate(true)
	var broken := [
		["bottom", func(d: Dictionary) -> void: d.bottom = 0],
		["a gap in the tiers", func(d: Dictionary) -> void: d.tiers[1].floors = [4, 4]],
		["an unknown theme", func(d: Dictionary) -> void: d.tiers[0].theme = "moon"],
		["an exit that's neither", func(d: Dictionary) -> void: d.tiers[0].exit = "ladder"],
		["an unknown key", func(d: Dictionary) -> void: d.tiers[1].key = "no_such_key"],
		["a missing boss", func(d: Dictionary) -> void: d.tiers[1].boss_map = "nowhere"],
		["rooms [12, 8]", func(d: Dictionary) -> void: d.rooms.first = [12, 8]],
		["a tiny cell", func(d: Dictionary) -> void: d.grid.cell = 4.0],
		["an unknown shape", func(d: Dictionary) -> void: d.shapes["3x3"] = 1],
		["no Supply room", func(d: Dictionary) -> void: d.mix.supply.count = 0],
		["a chance of 2", func(d: Dictionary) -> void: d.mix.treasure.chance = 2.0],
		["locked rooms on floor 13", func(d: Dictionary) -> void: d.mix.locked.floors = [13]],
		["three extra extracts", func(d: Dictionary) -> void: d.extraction.extra_chances = [0.5, 0.5, 0.5]],
		["an unknown condition", func(d: Dictionary) -> void: d.extraction.conditions = {"dance": 1}],
		["an unknown extract item", func(d: Dictionary) -> void: d.extraction.items = ["no_such_item"]],
		["a scaling row missing", func(d: Dictionary) -> void: d.scaling.remove_at(5)],
		["a floor easier than the one above", func(d: Dictionary) -> void: d.scaling[8].ai_pmcs = 0],
		["a theme colour missing", func(d: Dictionary) -> void: d.themes.foundry.erase("wall")],
		["a prop without a size", func(d: Dictionary) -> void: d.themes.customs.props[0].erase("size")],
	]
	for entry: Array in broken:
		var copy := good.duplicate(true)
		entry[1].call(copy)
		check(not config.problems_of(copy).is_empty(), "a broken copy is caught: %s" % entry[0])


func _templates() -> void:
	section("Room templates (scenes in rooms/<theme>/ and rooms/common/)")
	library.rescan()
	var all: Array = library.all()
	check(all.size() >= 30, "%d templates found by scanning the folders" % all.size())
	check(library.problems().is_empty(), "every template is sound and every theme has the rooms a floor needs: %s" % [library.problems()])
	var shapes := {}
	var types := {}
	for entry: Dictionary in all:
		shapes[entry.shape] = true
		for type: String in entry.types:
			types[type] = int(types.get(type, 0)) + 1
	check(shapes.size() == 5, "footprints 1x1, 2x1, 1x2, 2x2 and L: %s" % [shapes.keys()])
	var every := true
	for type: String in config.ROOM_TYPES:
		every = every and int(types.get(type, 0)) >= 1
	check(every, "a template for every room type: %s" % [types])
	check(int(types.get("combat", 0)) >= 8 and int(types.get("loot", 0)) >= 6, "several Combat and Loot templates")
	for theme in ["customs", "foundry", "pinewood", "bayside", "megamall", "lab_zero"]:
		check(all.filter(func(entry: Dictionary) -> bool: return entry.theme == theme).size() >= 2, "%s has rooms of its own" % theme)
	# A new template is a new file: copy one into a folder of its own and scan again.
	var folder := "user://rooms_probe/foundry"
	DirAccess.make_dir_recursive_absolute(folder)
	var source := FileAccess.get_file_as_string("res://rooms/common/combat_pillars.tscn").replace("display_name = \"Pillar room\"", "display_name = \"Probe room\"")
	var file := FileAccess.open(folder.path_join("probe_room.tscn"), FileAccess.WRITE)
	file.store_string(source)
	file.close()
	library.roots = PackedStringArray(["res://rooms", "user://rooms_probe"])
	library.rescan()
	var probe: Array = library.for_theme("foundry").filter(func(entry: Dictionary) -> bool: return entry.display_name == "Probe room")
	check(probe.size() == 1 and probe[0].theme == "foundry", "a template file added to a theme's folder is picked up with no code")
	check(library.for_theme("customs").all(func(entry: Dictionary) -> bool: return entry.display_name != "Probe room"), "and only for that theme")
	library.roots = PackedStringArray(["res://rooms"])
	library.rescan()
	DirAccess.remove_absolute(folder.path_join("probe_room.tscn"))
	# A broken template is caught.
	var room: Node3D = load("res://rooms/common/combat_pillars.tscn").instantiate()
	room.types = PackedStringArray(["dance"])
	room.sockets = PackedStringArray(["0,0,Q"])
	var marker := Marker3D.new()
	marker.name = "Container_no_such_box"
	marker.position = Vector3(30, 0, 0)
	room.add_child(marker)
	var found: Array = room.problems()
	check(found.any(func(p: String) -> bool: return "dance" in p), "an unknown room type is caught")
	check(found.any(func(p: String) -> bool: return "socket" in p), "a socket off the footprint is caught")
	check(found.any(func(p: String) -> bool: return "outside the footprint" in p), "a marker outside the footprint is caught")
	check(found.any(func(p: String) -> bool: return "names no container" in p), "a container marker naming no container is caught")
	room.free()
	var boss: Node3D = load("res://rooms/common/boss_arena.tscn").instantiate()
	boss.get_node("Stairs").free()
	check(boss.problems().any(func(p: String) -> bool: return "Stairs" in p), "a Boss room without its stairs marker is caught")
	boss.free()


func _layouts() -> void:
	section("Layouts as data")
	var a: RefCounted = generator.plan(42, 3)
	var b: RefCounted = generator.plan(42, 3)
	check(a.to_text() == b.to_text(), "the same seed and floor give the same floor")
	var differ := 0
	for run_seed in SEEDS:
		if generator.plan(run_seed, 3).to_text() != a.to_text():
			differ += 1
	check(differ == SEEDS.size() - 1, "other seeds give other floors (%d of %d differ)" % [differ, SEEDS.size() - 1])
	check(generator.plan(42, 4).to_text() != a.to_text(), "the next floor of the same run differs")
	print(a.to_text())
	var counts_ok := true
	var rules_ok := true
	var locked_ok := true
	var extracts_ok := true
	var always_ok := true
	var boss_ok := true
	var themes_ok := true
	var supply_ok := true
	var secret_ok := true
	var counts := {}
	var seen_types := {}
	var extra_kinds := {}
	var conditions := {}
	var slowest := 0
	for floor_number in range(1, 13):
		for run_seed in SEEDS:
			var plan: RefCounted = generator.plan(run_seed, floor_number)
			slowest = maxi(slowest, plan.plan_usec)
			var span: Vector2i = config.room_range(floor_number)
			counts_ok = counts_ok and plan.rooms.size() >= span.x and plan.rooms.size() <= span.y
			counts[floor_number] = counts.get(floor_number, []) + [plan.rooms.size()]
			var problems: Array = generator.rule_problems(plan)
			if not problems.is_empty():
				rules_ok = false
				print("    seed %d floor %d: %s" % [run_seed, floor_number, problems])
			locked_ok = locked_ok and (plan.of_type("locked").is_empty() or floor_number in [4, 6, 7, 8, 9, 10, 11, 12])
			var exits: Array = plan.extraction_rooms()
			extracts_ok = extracts_ok and exits.size() >= 1 and exits.size() <= 3
			var always: Array = exits.filter(func(room: Dictionary) -> bool: return room.extract == "always")
			always_ok = always_ok and always.size() == 1 and int(always[0].distance) >= 1
			var boss_distance := int(plan.boss_room().distance)
			boss_ok = boss_ok and plan.rooms.all(func(room: Dictionary) -> bool: return room.id == plan.boss or int(room.distance) < boss_distance)
			themes_ok = themes_ok and plan.theme == config.theme_of(floor_number)
			supply_ok = supply_ok and plan.of_type("supply").size() == 1 and plan.of_type("start").size() == 1
			for room: Dictionary in plan.rooms:
				seen_types[room.type] = true
				if room.extract == "hidden":
					secret_ok = secret_ok and room.type == "secret"
				if room.extract in ["conditional", "hidden"]:
					extra_kinds[room.extract] = true
				if room.extract == "conditional":
					conditions[room.condition.kind] = true
			for door: Dictionary in plan.doors:
				var kinds: Array = [plan.rooms[door.rooms[0]].type, plan.rooms[door.rooms[1]].type]
				if "secret" in kinds:
					secret_ok = secret_ok and door.kind == "secret"
				if "locked" in kinds:
					secret_ok = secret_ok and door.kind == "locked" and door.key == str(plan.tier.key)
	check(counts_ok, "room counts within each floor's range: %s" % [counts])
	check(rules_ok, "every layout keeps every rule (all reachable, Boss farthest with one door, no extraction room next to it, one reachable without it)")
	check(boss_ok, "the Boss room is always the farthest room from Start")
	check(locked_ok, "Locked Key Rooms only on floors 4, 6 and 7-12")
	check(extracts_ok, "1-3 extraction rooms on every floor")
	check(always_ok, "exactly one always-open extract on every floor")
	check(extra_kinds.has("conditional") and extra_kinds.has("hidden"), "extra extracts roll conditional and hidden: %s" % [extra_kinds.keys()])
	check(conditions.size() == 3, "conditional extracts: pay, an item and the power: %s" % [conditions.keys()])
	check(secret_ok, "hidden extracts sit in Secret rooms; Secret rooms open through a cracked wall, Locked rooms through a door needing the tier's key")
	check(themes_ok, "each floor takes its tier's theme")
	check(supply_ok, "one Start and one Supply room on every floor")
	check(seen_types.size() == config.ROOM_TYPES.size(), "every room type turns up: %s" % [seen_types.keys()])
	check(slowest < 300000, "laying out a floor takes under 0.3 s (slowest %.1f ms)" % (slowest / 1000.0))
	# DESIGN.md §5.3's depth scaling table is the config's.
	var design := FileAccess.get_file_as_string("res://DESIGN.md")
	var table_ok := true
	for floor_number in range(1, 13):
		var row: Dictionary = config.scaling(floor_number)
		var span: Vector2i = config.room_range(floor_number)
		var line := "| %d | %d–%d | %d–%d | %d–%d | %d%% | %d | %d | ×%s | %d–%d |" % [floor_number, span.x, span.y, row.enemies[0], row.enemies[1],
			row.loot_enemies[0], row.loot_enemies[1], roundi(float(row.guard_share) * 100.0), row.ai_pmcs, row.pmc_difficulty,
			str(float(row.boss_health)).trim_suffix(".0"), row.boss_guards[0], row.boss_guards[1]]
		if not line in design:
			table_ok = false
			print("    DESIGN.md lacks: " + line)
	check(table_ok, "DESIGN.md's depth scaling table matches floors.json")
	var distances := []
	for run_seed in SEEDS:
		var plan: RefCounted = generator.plan(run_seed, 6)
		for room: Dictionary in plan.extraction_rooms():
			if room.extract == "always":
				distances.append(int(room.distance))
	check(distances.filter(func(d: int) -> bool: return d >= 2 and d <= 4).size() >= distances.size() - 1, "the always-open extract is usually 2-4 rooms from Start: %s" % [distances])


const SCENE := "res://maps/floor.tscn"


## A floor built into a level (headless): {"level", "usec"} (the whole build, with the navigation bake).
func _build_level(run_seed: int, floor_number: int, wake_all := true) -> Dictionary:
	gs.raid = {"seed": run_seed, "floor": floor_number, "floor_side": "pmc"}
	var started := Time.get_ticks_usec()
	var level: Node3D = load(SCENE).instantiate()
	root.add_child(level)
	var usec := Time.get_ticks_usec() - started
	if wake_all:  # Every room's enemies, as if you'd been next to each.
		for room in level.rooms:
			room.wake()
	var placed := _bots(level)  # Where they start, before any frame moves them.
	for bot in level.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false
	var map := level.get_world_3d().navigation_map
	var arrival: Vector3 = level.plan.cell_centre(level.plan.rooms[1].origin)  # Not the origin: an empty map answers that.
	for i in 120:  # Until the navigation map has the baked floor in it.
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point(map, arrival).distance_to(arrival) < 1.0:
			break
	return {"level": level, "usec": usec, "bots": placed}


func _free_level(level: Node) -> void:
	level.queue_free()
	await process_frame
	await process_frame


## What every container on the level holds: {name: [item ids]} (the loot as rolled at the start).
func _contents(level: Node) -> Dictionary:
	var result := {}
	for box in level.find_children("Box_*", "Node3D", true, false):
		if box.grid:
			result[str(box.name)] = box.grid.all_items().map(func(it: RefCounted) -> String: return it.data.id)
	return result


func _bots(level: Node) -> Array:
	return level.get_tree().get_nodes_in_group("bots").map(func(bot: Node3D) -> String: return "%s %.2f %.2f" % [bot.name, bot.global_position.x, bot.global_position.z])


## True if the navigation mesh has a path from `from` to `to` that ends there.
func _path(level: Node3D, from: Vector3, to: Vector3) -> bool:
	var map := level.get_world_3d().navigation_map
	var start := NavigationServer3D.map_get_closest_point(map, from)
	var end := NavigationServer3D.map_get_closest_point(map, to)
	if start.distance_to(from) > 0.8 or end.distance_to(to) > 0.8:
		return false
	var path := NavigationServer3D.map_get_path(map, start, end, true)
	return not path.is_empty() and path[path.size() - 1].distance_to(end) < 0.3


func _built() -> void:
	section("A built floor")
	var made := await _build_level(42, 4)
	var level: Node3D = made.level
	var plan: RefCounted = level.plan
	print(plan.to_text())
	check(level.rooms.size() == plan.rooms.size(), "a FloorRoom for each of the %d rooms" % plan.rooms.size())
	var doors := level.get_node("Doors").get_children()
	var walls := level.find_children("SecretWall*", "StaticBody3D", true, false)
	var plain: int = plan.doors.filter(func(door: Dictionary) -> bool: return door.kind != "secret").size()
	check(doors.size() == plain and walls.size() == plan.doors.size() - plain, "a door for each connection (%d) and a cracked wall for each Secret room (%d)" % [doors.size(), walls.size()])
	check(level.get_node("Raid").map_id == str(plan.tier.map) and gs.raid.map == str(plan.tier.map), "the raid runs as the tier's map (%s)" % plan.tier.map)
	var arrival: Node3D = level.find_child("Arrival", true, false)
	var player: Node3D = level.get_node("Player")
	check(arrival != null and level.rooms[plan.start].contains(arrival.global_position), "the arrival point is in the Start room")
	check(player.global_position.distance_to(arrival.global_position) < 0.5, "you arrive there")
	var row: Dictionary = plan.scaling
	check(int(gs.raid.pmcs) == int(row.ai_pmcs) and level.get_node("Raid").pmc_difficulty() == int(row.pmc_difficulty),
		"the floor's AI PMCs (%d) and their gear difficulty (%d) come from the scaling table" % [row.ai_pmcs, row.pmc_difficulty])
	# The navigation mesh: through every doorway, and up to locked doors and cracked walls from both sides.
	var through := true
	for link: Dictionary in level.builder.links:
		var door: Dictionary = plan.doors[plan.doors.map(func(d: Dictionary) -> Vector2i: return Vector2i(d.rooms[0], d.rooms[1])).find(Vector2i(link.rooms[0], link.rooms[1]))]
		var a_centre: Vector3 = plan.cell_centre(door.cells[0])
		var b_centre: Vector3 = plan.cell_centre(door.cells[1])
		var dir: Vector3 = (b_centre - a_centre).normalized()
		var ok := false
		if link.kind == "door":
			ok = _path(level, a_centre, b_centre)
		else:
			ok = _path(level, a_centre, a_centre + dir * 4.0) and _path(level, b_centre, link.at) and not _path(level, a_centre, b_centre)
		if not ok:
			print("    no way through link %s (%s)" % [link.rooms, link.kind])
		through = through and ok
	check(through, "the navigation mesh joins every pair of rooms through their doorway; locked doors and cracked walls are shut to the AI, reachable from both sides")
	var reach := true
	var start_centre: Vector3 = plan.cell_centre(plan.rooms[plan.start].origin)
	var open_reach: Dictionary = {}
	for room: Dictionary in plan.rooms:
		if room.type in ["locked", "secret"]:
			continue
		for at: Vector2i in room.cells:
			var ok := _path(level, start_centre, plan.cell_centre(at))
			reach = reach and ok
			if not ok:
				print("    room %d cell %s unreachable" % [room.id, at])
	check(reach, "every cell of every room but the Locked and Secret ones is reachable from Start on the navigation mesh")
	# Locked door.
	var locked: Array = doors.filter(func(door: Node) -> bool: return door.locked)
	if check(not locked.is_empty(), "floor 4 has a Locked Key Room"):
		var door: Node = locked[0]
		check(door.key_id == str(plan.tier.key) and door.show_key, "its door needs the tier's key (%s) and shows it" % door.key_id)
		door._viewer = level.get_node("Player")
		check("Locked: needs the" in door.interact_text(), "walking up to it says which key: \"%s\"" % door.interact_text())
		var label: Node = door.find_child("*", false, false)
		var shows := door.get_children().any(func(child: Node) -> bool: return child is Label3D and "NEEDS" in child.text)
		check(shows, "a label over the doorway names the key")
	# The combat lock.
	var combat: Array = level.rooms.filter(func(room: Node) -> bool: return room.type() == "combat" and not room.enemies_alive().is_empty())
	if check(not combat.is_empty(), "a Combat room with enemies"):
		var room: Node = combat[0]
		var held_doors: Array = room.doors.filter(func(door: Node) -> bool: return not door.locked)
		player.global_position = plan.cell_centre(room.room.origin) + Vector3(0, 0.1, 0)
		for bot in room.enemies_alive():
			bot.global_position = plan.cell_centre(room.room.origin) + Vector3(2.5, 0.1, 2.5)
		await wait(0.5)
		check(room.is_locked and held_doors.all(func(door: Node) -> bool: return door.held_reason != "" and not door.is_open), "walking into it locks its doors")
		door_interact_check(held_doors[0], player)
		for bot in room.enemies_alive():
			bot.die()
		await wait(0.5)
		check(not room.is_locked and room.cleared and held_doors.all(func(door: Node) -> bool: return door.held_reason == "" and door.is_open), "every enemy dead: the doors swing open and the room is cleared")
	# The secret wall.
	if check(not walls.is_empty(), "this floor has a Secret room behind a cracked wall"):
		var wall: Node = walls[0]
		check(wall.get_children().filter(func(child: Node) -> bool: return child is MeshInstance3D).size() >= 10, "the wall shows cracks")
		var origin: Vector3 = wall.global_position + Vector3(0, 0.0, 0)
		var into: Vector3 = Vector3.ZERO
		for link: Dictionary in level.builder.links:
			if link.node == wall:
				into = Vector3(link.at.x - wall.global_position.x, 0.0, link.at.z - wall.global_position.z).normalized()
		var from: Vector3 = wall.global_position - into * 3.0
		from.y = 1.2
		var projectiles: Node = root.get_node("Projectiles")
		projectiles.fire(player, from, into, db.get_item("ammo_762x39_ps"), from)
		await wait(0.3)
		check(wall.damage_taken > 0.0 and not wall.is_broken, "a round that strikes it damages it (%.0f of %.0f)" % [wall.damage_taken, wall.health])
		var load_script: GDScript = load("res://scripts/world/secret_wall.gd")
		load_script.blast(level.get_tree(), wall.global_position + into * -1.5, 7.0, 140.0)
		check(wall.damage_taken > 100.0, "a grenade blast beside it damages it")
		wall.take_damage(wall.health)
		await physics_frame
		check(wall.is_broken and wall.collision_layer == 0, "enough damage breaks it: nothing stops you going through")
	# The sealed stairs and the post-boss extract.
	var exit: Node = level.builder.floor_exit
	var boss_spawn: Node = level.builder.boss_spawn
	check(exit != null and exit.has_stairs and level.rooms[plan.boss].contains(exit.global_position), "the stairs stand in the Boss room")
	check(boss_spawn.boss != null and boss_spawn.guards.size() == int(plan.boss_room().guards), "the boss is always there, with the floor's %d guards" % plan.boss_room().guards)
	var base_health: float = load("res://data/bots/boss.tres").health_multiplier
	check(is_equal_approx(boss_spawn.boss.profile.health_multiplier, base_health * float(row.boss_health)), "its health scaled by depth (x%s)" % row.boss_health)
	var boss_extract: Node = exit.extract
	check(not exit.is_open and boss_extract.dormant and not boss_extract.available, "sealed, and the post-boss extract not there, while the boss lives")
	exit.found = true
	check(exit.compass_mark().get("kind", "") == "stairs", "once found the stairs are on the compass")
	boss_spawn.boss.die()
	await wait(0.4)
	check(not exit.is_open, "the guards still guard it after the boss falls")
	for guard in boss_spawn.guards:
		guard.die()
	await wait(0.4)
	check(exit.is_open and boss_extract.available and not boss_extract.dormant, "boss and guards dead: the stairs open and the extract beside them wakes")
	check(exit.global_position.distance_to(boss_extract.global_position) < 8.0, "the extract is next to the stairs")
	var asked := []
	exit.descend_requested.connect(func(who: Node) -> void: asked.append(who))
	exit.interact(player)
	check(asked.size() == 1, "F at the open stairs asks to go down (the run flow takes it from there)")
	# Extract zones by kind.
	var kinds_ok := true
	for room: Dictionary in plan.rooms:
		if room.extract in ["", "boss"]:
			continue
		var zones: Array = level.rooms[room.id].extracts
		var zone: Node = zones[0] if not zones.is_empty() else null
		if zone == null:
			kinds_ok = false
			continue
		match str(room.condition.get("kind", "")):
			"pay":
				kinds_ok = kinds_ok and zone.kind == "conditional" and zone.price == int(room.condition.price)
			"item":
				kinds_ok = kinds_ok and zone.required_item == str(room.condition.item) and zone.consumes_item
			"power":
				kinds_ok = kinds_ok and zone.needs_power and level.find_children("PowerSwitch*", "Node3D", true, false).size() == 1
			_:
				kinds_ok = kinds_ok and zone.kind == "always"
		kinds_ok = kinds_ok and not zone.found
	check(kinds_ok, "every extraction room has its extract zone, by kind, unfound until its room is seen")
	# Seen rooms, the minimap and the floor map.
	var minimap: Node = level.minimap
	check(minimap != null and minimap.is_inside_tree() and minimap.follow, "the minimap sits in the HUD")
	await _free_level(level)


func door_interact_check(door: Node, player: Node) -> void:
	var said := []
	player.action_blocked.connect(func(text: String) -> void: said.append(text))
	door.interact(player)
	check(not door.is_open and said.size() == 1 and "clear the room" in said[0], "a held door won't open: \"%s\"" % [said])


func _budget() -> void:
	section("Seeds, the maps and the time budget")
	var first := await _build_level(7, 2)
	var contents: Dictionary = _contents(first.level)
	var bots: Array = first.bots
	var rooms: Array = first.level.rooms
	var start: Node = rooms[first.level.plan.start]
	var player: Node3D = first.level.get_node("Player")
	await wait(0.3)
	check(start.seen and start.visited and rooms.filter(func(room: Node) -> bool: return room.seen).size() == 1, "at the start only the Start room is seen")
	var next_id: int = first.level.plan.neighbours(first.level.plan.start)[0]
	var link: Dictionary = first.level.builder.links.filter(func(l: Dictionary) -> bool: return first.level.plan.start in l.rooms and next_id in l.rooms)[0]
	player.global_position = link.at + (first.level.plan.cell_centre(first.level.plan.rooms[first.level.plan.start].origin) - link.at).normalized() * 2.0
	await wait(0.4)
	check(not rooms[next_id].seen, "a closed door hides the next room")
	if link.node.has_method("set_open"):
		link.node.set_open(true)
	await wait(0.4)
	check(rooms[next_id].seen and not rooms[next_id].visited, "through an open doorway you see into it (on the maps, not yet visited)")
	var map: Node = first.level.minimap
	check(map.seen_rooms().size() == 2, "the minimap draws the rooms you've seen")
	first.level.toggle_map()
	var overlay: Node = first.level.get_node_or_null("MapOverlay")
	check(overlay != null and overlay.map != null and not overlay.map.follow, "the Map button opens the full-floor map, no map item needed")
	first.level.toggle_map()
	await process_frame
	check(first.level.get_node_or_null("MapOverlay") == null, "and closes it")
	await _free_level(first.level)
	var again := await _build_level(7, 2)
	check(_contents(again.level) == contents and not contents.is_empty(), "the same seed and floor fill every container the same (%d containers)" % contents.size())
	check(again.bots == bots and not bots.is_empty(), "and put the same enemies in the same places (%d)" % bots.size())
	await _free_level(again.level)
	var other := await _build_level(8, 2, false)
	check(_contents(other.level) != contents, "another seed rolls other loot")
	await wait(0.4)
	var other_plan: RefCounted = other.level.plan
	var near_ok := true
	var far_ok := true
	for room: Node in other.level.rooms:
		var spawned: bool = room.zones.any(func(zone: Node) -> bool: return not zone.spawned.is_empty())
		var distance := int(room.room.distance)
		if room.zones.is_empty():
			continue
		if distance <= 1:
			near_ok = near_ok and spawned
		else:
			far_ok = far_ok and not spawned
	check(near_ok and far_ok, "a room's enemies spawn only once you're in it or next door: the rooms round Start have theirs, the rest none yet")
	await _free_level(other.level)
	var slowest := 0
	for floor_number in [1, 6, 12]:
		var made := await _build_level(2024, floor_number)
		var level: Node = made.level
		slowest = maxi(slowest, int(made.usec))
		print("    floor %d: %d rooms, built in %.0f ms (layout %.1f ms), bake and set-up %.0f ms, %.0f ms in all" % [floor_number,
			level.plan.rooms.size(), level.generate_usec / 1000.0, level.plan.plan_usec / 1000.0, level.setup_usec / 1000.0, made.usec / 1000.0])
		if floor_number == 12:
			check(not level.builder.floor_exit.has_stairs and level.builder.floor_exit.extract != null, "floor 12 is the bottom: its boss room has only the extract")
		await _free_level(level)
	check(slowest < 1500000, "a floor is generated, built and baked in under 1.5 s (slowest %.0f ms)" % (slowest / 1000.0))
	var asked: Dictionary = load("res://scripts/floors/floor_level.gd").cmdline_request(PackedStringArray(["--floor=5", "--seed=9"]))
	check(asked == {"floor": 5, "seed": 9, "side": "pmc"}, "the command line asks for a debug floor: --floor=5 --seed=9")
	check("Floor 5 (Pinewood), seed 9" in generator.plan(9, 5).to_text(), "and its room layout prints as text")
	gs.raid = {}


## The descent's run on the profile (FloorRun, GameState.run) and its save.
func _run_state() -> void:
	section("The run on the profile (seed, floors, the floor-entry gear) and its save")
	var run_script: GDScript = load("res://scripts/floors/floor_run.gd")
	var scav_floors := {}
	var pmc_ok := true
	var same := true
	for run_seed in range(1, 200):
		pmc_ok = pmc_ok and run_script.start_floor("pmc", run_seed) == 1
		var first: int = run_script.start_floor("scav", run_seed)
		scav_floors[first] = true
		same = same and first == run_script.start_floor("scav", run_seed)
	var floors := scav_floors.keys()
	floors.sort()
	check(pmc_ok, "a PMC run starts on floor 1")
	check(floors == [1, 2, 3, 4] and same, "a Scav run starts on a floor 1-4 seeded by the run (the same seed, the same floor): %s" % str(floors))
	fresh_profile(0)
	var loadout: RefCounted = gs.pmc_loadout()
	var raid: Dictionary = run_script.begin("pmc", loadout, 4242)
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://savegame.json"))
	var on_disk: Dictionary = saved.profile.get("run", {})
	check(int(saved.version) == sm.SAVE_VERSION and sm.SAVE_VERSION == 24, "the save is version 24")
	check(int(on_disk.get("seed", 0)) == 4242 and int(on_disk.get("floor", 0)) == 1 and str(on_disk.get("side", "")) == "pmc"
		and on_disk.get("gear") == JSON.parse_string(JSON.stringify(loadout.to_dict())),
		"READY saves the run's seed, side, first floor and gear before the floor is built")
	check(raid.seed == 4242 and raid.floor == 1 and raid.side == "pmc" and raid.loadout == loadout and gs.raid == raid, "and the raid is that floor of that seed")
	# Loot carried down keeps its in-raid marks through the floor-entry save.
	var found: RefCounted = item("bandage")
	found.fir_pending = true
	var mine: RefCounted = item("bandage")
	mine.brought_in = true
	loadout.pockets.add(found)
	loadout.pockets.add(mine)
	var carry := {"kill_list": [{"name": "Krane", "side": "scav", "role": "boss"}, {"name": "Scav", "side": "scav"}], "xp": 1100, "seconds": 300.0}
	run_script.enter_floor(2, loadout, carry)
	saved = JSON.parse_string(FileAccess.get_file_as_string("user://savegame.json"))
	on_disk = saved.profile.run
	check(int(on_disk.floor) == 2 and int(on_disk.deepest) == 2 and int(on_disk.cleared) == 1 and int(on_disk.kills) == 2 and int(on_disk.bosses) == 1
		and int(on_disk.carry.xp) == 1100, "going down saves the floor, the deepest floor, floors cleared, kills, bosses and the run's tallies")
	gs.from_dict(saved)
	var back: RefCounted = run_script.gear()
	var pending: Array = back.all_items().filter(func(it: RefCounted) -> bool: return it.fir_pending)
	var brought: Array = back.all_items().filter(func(it: RefCounted) -> bool: return it.brought_in)
	check(gs.run.seed == 4242 and gs.run.floor == 2 and typeof(gs.run.floor) == TYPE_INT, "the run loads back from the save")
	check(pending.size() == 1 and brought.size() == 1 and back.all_items().size() == loadout.all_items().size(),
		"the floor-entry gear loads with its items and their marks (loot from above still becomes found in raid)")
	var resumed: Dictionary = run_script.raid()
	check(resumed.floor == 2 and resumed.seed == 4242 and int(resumed.carry.xp) == 1100 and resumed.loadout.all_items().size() == loadout.all_items().size(),
		"RESUME's raid is the same floor with the floor-entry gear and tallies")
	# An older save: no run, the floor stats at 0.
	var old: Dictionary = gs.to_dict()
	old.version = 23
	old.profile.erase("run")
	for key in ["deepest_pmc", "deepest_scav", "floors_cleared"]:
		old.profile.stats.erase(key)
	gs.from_dict(old)
	check(gs.run.is_empty() and int(gs.stats.get("deepest_pmc", -1)) == 0 and int(gs.stats.get("floors_cleared", -1)) == 0, "a version 23 save loads with no run and the floor stats at 0")
	var stats: GDScript = load("res://scripts/progression/stats.gd")
	stats.record_raid({"side": "pmc", "outcome": "survived", "floors": {"deepest": 5, "cleared": 3}}, {})
	stats.record_raid({"side": "pmc", "outcome": "killed", "floors": {"deepest": 3, "cleared": 2}}, {})
	stats.record_raid({"side": "scav", "outcome": "survived", "floors": {"deepest": 4, "cleared": 1}}, {})
	check(int(gs.stats.deepest_pmc) == 5 and int(gs.stats.deepest_scav) == 4 and int(gs.stats.floors_cleared) == 6,
		"the stats keep the deepest floor by side and add up floors cleared")
	var rows: Array = stats.rows().filter(func(row: Array) -> bool: return row[0] == "FLOORS")
	check(rows.size() == 3 and "PMC 5" in rows[0][2] and "Scav 4" in rows[0][2] and "6" in rows[1][2], "the CHARACTER screen's stats show them under FLOORS")
	gs.run = {}
	gs.raid = {}
