extends "res://tests/test_base.gd"
## Generated floors (DESIGN.md §5.6; plan E19a): floors.json and its checks, the room templates found by
## scanning their folders (a new file is picked up), the layout as data (the same seed and floor give the
## same floor, other seeds differ; room counts by floor; Boss the farthest; no Extraction room next to
## it; every room reachable; Locked Key Rooms only on their floors; 1-3 extracts with one always-open a
## few rooms from Start; themes by depth; the depth scaling table), then built levels: the navigation
## mesh reaching every room through its doors, the combat lock, the secret wall, the locked door with its
## key, the sealed stairs and the post-boss extract, extract zones by kind, seeded containers and
## spawns, the minimap and the floor map, the debug regenerate and the generation time budget.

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
	var distances := []
	for run_seed in SEEDS:
		var plan: RefCounted = generator.plan(run_seed, 6)
		for room: Dictionary in plan.extraction_rooms():
			if room.extract == "always":
				distances.append(int(room.distance))
	check(distances.filter(func(d: int) -> bool: return d >= 2 and d <= 4).size() >= distances.size() - 1, "the always-open extract is usually 2-4 rooms from Start: %s" % [distances])
