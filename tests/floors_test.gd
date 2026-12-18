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
## the floor stats; ENTER RAID's run on a floor with no raid clock (the HUD shows the floor and theme);
## extraction (the 7-second countdown and ring, reset by leaving or a hit, Run Through kept, then the
## sound, the fade, the summary with the floors, everything saved), conditional extracts (pay, an item,
## the power) and hidden ones, the post-boss extract; descending (the prompt, the save at the next
## floor's entry, everything carried with its marks, the run's tallies and health, the Lab Zero keycard
## taken below floor 10 and refused without it); the soft pressure (the warning, growing waves in cleared
## rooms out of sight, the HUD mark, reset on a new floor); Killed (LEAVE RAID too) with the secure
## container and insurance; ABANDON.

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
	_landmarks()
	await _built()
	await _budget()
	await _fog_and_conditions()
	_run_state()
	await _extraction()
	await _descent()
	await _pressure_and_death()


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
		["a theme without a boss", func(d: Dictionary) -> void: d.themes.moon = d.themes.foundry.duplicate(true); d.tiers[1].theme = "moon"],
		["a climate that's neither", func(d: Dictionary) -> void: d.themes.pinewood.climate = "Damp"],
		["a drain of 0", func(d: Dictionary) -> void: d.themes.bayside.hydration_drain = 0.0],
		["rooms [12, 8]", func(d: Dictionary) -> void: d.rooms.first = [12, 8]],
		["a tiny cell", func(d: Dictionary) -> void: d.grid.cell = 4.0],
		["an unknown shape", func(d: Dictionary) -> void: d.shapes["4x4"] = 1],
		["no Supply room", func(d: Dictionary) -> void: d.mix.supply.count = 0],
		["a chance of 2", func(d: Dictionary) -> void: d.mix.trader.chance = 2.0],  # E21c: loot rooms left the mix (data/config/loot_rooms.json)
		["a Treasure chance back in the mix", func(d: Dictionary) -> void: d.mix.treasure = {"chance": 0.75, "from": 1}],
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
	check(config.SHAPES.keys().all(func(shape: String) -> bool: return shapes.has(shape)), "every footprint has a template (1x1 to 3x3, halls, L, T and U): %s" % [shapes.keys()])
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


## Landmarks (plan E19d): each theme's landmarks in pois.json, the templates built as landmarks, the rooms
## a floor names (seeded, never L-shaped, of a type the landmark can name, how many by floor), the ones
## your quests want named first, and a seeded simulation of how often each turns up (the table DESIGN.md
## §5.3 prints).
func _landmarks() -> void:
	section("Landmarks: named rooms on the floors")
	var poi: GDScript = load("res://scripts/data/poi_table.gd")
	check(poi.problems().is_empty(), "pois.json's landmarks and points of interest are sound: %s" % [poi.problems()])
	var themes := ["customs", "foundry", "pinewood", "bayside", "megamall", "lab_zero"]
	for theme: String in themes:
		var entries: Array = poi.for_place(theme)
		check(entries.size() >= 6 and entries.any(func(entry: Dictionary) -> bool: return entry.get("hidden", false)),
			"%s has %d landmarks, a hidden one among them" % [theme, entries.size()])
	var good: Dictionary = poi.themes().duplicate(true)
	var broken := [
		["a hidden landmark", "Secret", func(t: Dictionary) -> void: t.customs[0].hidden = true],
		["a Locked landmark on Customs", "no Locked", func(t: Dictionary) -> void: t.customs[0].rooms = ["locked"]],
		["an unknown room type", "rooms must", func(t: Dictionary) -> void: t.foundry[0].rooms = ["boss"]],
		["a theme with two landmarks", "landmarks (at least", func(t: Dictionary) -> void: t.pinewood = t.pinewood.slice(0, 2)],
		["an id used twice", "another landmark", func(t: Dictionary) -> void: t.bayside[1].id = t.bayside[0].id],
	]
	for entry: Array in broken:
		var copy := good.duplicate(true)
		(entry[2] as Callable).call(copy)
		var found: Array = poi._landmark_problems(copy)
		check(found.any(func(problem: String) -> bool: return entry[1] in problem), "a broken copy is caught: %s (%s)" % [entry[0], found])
	var own: Array = library.all().filter(func(entry: Dictionary) -> bool: return not (entry.landmarks as Array).is_empty())
	check(own.size() >= 10 and own.all(func(entry: Dictionary) -> bool: return entry.theme != "common" and config.is_rect(entry.shape)),
		"%d theme templates are built as landmarks (none L, T or U-shaped)" % own.size())
	var corner: Node3D = load("res://rooms/common/combat_corner.tscn").instantiate()
	corner.landmarks = PackedStringArray(["main_hall"])
	check(corner.problems().any(func(p: String) -> bool: return "landmark" in p), "an L-shaped landmark template is caught")
	corner.free()
	var a: RefCounted = generator.plan(31337, 5)
	var b: RefCounted = generator.plan(31337, 5)
	check(a.landmarks() == b.landmarks() and not a.landmarks().is_empty(), "the same seed and floor name the same rooms: %s" % [a.landmarks()])
	var sound := true
	var counts_ok := true
	var templates_ok := true
	for run_seed in SEEDS:
		for floor_number in range(1, 13):
			var plan: RefCounted = generator.plan(run_seed, floor_number)
			var named: Dictionary = plan.landmarks()
			var eligible := 0
			for room: Dictionary in plan.rooms:
				var id := str(room.landmark)
				var entry: Dictionary = poi.find(plan.theme, id) if id != "" else {}
				if id != "" and (entry.is_empty() or not config.is_rect(room.shape) or not room.type in poi.landmark_rooms(entry)):
					sound = false
				if config.is_rect(room.shape) and room.type in ["loot", "combat"]:
					eligible += 1
				var built_as: Array = library.entry_of(str(room.template)).get("landmarks", [])
				if id == "" and config.is_rect(room.shape) and built_as.any(func(own_id: String) -> bool:
						return not named.has(own_id) and room.type in poi.landmark_rooms(poi.find(plan.theme, own_id))):
					templates_ok = false
			var plain: int = poi.for_place(plan.theme).filter(func(entry: Dictionary) -> bool:
				return poi.landmark_rooms(entry).any(func(type: String) -> bool: return type in ["loot", "combat"])).size()
			if named.size() < mini(config.landmark_count(floor_number), mini(eligible, plain)):
				counts_ok = false
	check(sound, "every named room is one of its theme's landmarks, of a type it can name, never L, T or U-shaped")
	check(counts_ok, "each floor names at least its count of rooms (4 on floor 1 to 7 on floor 12) when it has the rooms and the landmarks")
	check(templates_ok, "a room built as a landmark is named after it (unless that landmark is named elsewhere)")
	# The quests' places first: wanted landmarks are named on every floor of the theme that has a room for them.
	var wanted: Array = generator.plan(7, 1, "pmc", ["dorms", "signal_hut", "west_squat", "main_hall"]).landmarks().keys()
	var next: Array = generator.plan(7, 2, "pmc", ["dorms", "signal_hut", "west_squat", "main_hall"]).landmarks().keys()
	check(not "main_hall" in wanted and ["dorms", "signal_hut", "west_squat"].all(func(id: String) -> bool: return id in wanted or id in next),
		"three wanted Customs landmarks are all named on floors 1 and 2 (a Foundry one isn't): %s / %s" % [wanted, next])
	var rows := ["| Theme | Landmarks | Named rooms a floor | Least-seen landmark (not wanted) | Wanted, named: plain / Secret / Locked |", "|---|---|---|---|---|"]
	for theme: String in themes:
		var floors: Array = config.theme_floors(theme)
		var plans := []
		for run_seed in range(1, 41):
			for floor_number in range(int(floors[0]), int(floors[1]) + 1):
				plans.append([run_seed, floor_number])
		var seen := {}
		var named_total := 0
		for pair: Array in plans:
			var named: Dictionary = generator.plan(pair[0], pair[1]).landmarks()
			named_total += named.size()
			for id: String in named:
				seen[id] = int(seen.get(id, 0)) + 1
		var least := 1.0
		for entry: Dictionary in poi.for_place(theme):
			least = minf(least, float(seen.get(str(entry.id), 0)) / plans.size())
		var placed := {"plain": [0, 0], "secret": [0, 0], "locked": [0, 0]}
		for entry: Dictionary in poi.for_place(theme):
			var kind := "secret" if "secret" in poi.landmark_rooms(entry) else "locked" if "locked" in poi.landmark_rooms(entry) else "plain"
			for pair: Array in plans.slice(0, 20):
				var plan: RefCounted = generator.plan(pair[0], pair[1], "pmc", [entry.id])
				var room_for: bool = plan.rooms.any(func(room: Dictionary) -> bool: return room.type in poi.landmark_rooms(entry) and config.is_rect(room.shape))
				if room_for:
					placed[kind][1] += 1
					if plan.landmarks().has(str(entry.id)):
						placed[kind][0] += 1
		var share := func(kind: String) -> String:
			return "—" if int(placed[kind][1]) == 0 else "%d%%" % roundi(100.0 * placed[kind][0] / placed[kind][1])
		rows.append("| %s | %d | %.1f | %d%% | %s / %s / %s |" % [config.theme_name(theme), poi.for_place(theme).size(), float(named_total) / plans.size(),
			roundi(least * 100.0), share.call("plain"), share.call("secret"), share.call("locked")])
		check(placed.plain[0] == placed.plain[1] and placed.secret[0] == placed.secret[1] and placed.locked[0] == placed.locked[1],
			"%s: a wanted landmark is named on every floor with a room it can name (%s)" % [theme, placed])
		check(least >= 0.05, "%s: every landmark turns up on at least 5%% of its floors unwanted (least %d%%)" % [theme, roundi(least * 100.0)])
	var table := "\n".join(rows)
	print(table)
	var out := FileAccess.open("user://landmark_table.md", FileAccess.WRITE)
	out.store_string(table + "\n")
	out.close()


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
## The first run seed from `from` whose floor `floor_number` has a room of each of `types` (a fixed seed's
## layout moves whenever the generator's tables do).
func _seed_having(from: int, floor_number: int, types: Array) -> int:
	for run_seed in range(from, from + 300):
		var plan: RefCounted = generator.plan(run_seed, floor_number)
		if types.all(func(type: String) -> bool: return plan.rooms.any(func(room: Dictionary) -> bool: return room.type == type)):
			return run_seed
	return from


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
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point(map, arrival).distance_to(arrival) < 1.0 \
				and NavigationServer3D.map_get_closest_point_owner(map, arrival) == level.get_node("Navigation").get_rid():  # This floor's mesh, not the last one's.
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
	var made := await _build_level(_seed_having(42, 4, ["locked", "secret"]), 4)
	var level: Node3D = made.level
	var plan: RefCounted = level.plan
	print(plan.to_text())
	check(level.rooms.size() == plan.rooms.size(), "a FloorRoom for each of the %d rooms" % plan.rooms.size())
	var doors := level.get_node("Doors").get_children()
	var walls := level.find_children("SecretWall*", "StaticBody3D", true, false)
	var plain: int = plan.doors.filter(func(door: Dictionary) -> bool: return door.kind != "secret").size()
	var corridors: int = plan.corridors().size()
	check(doors.size() == plain + corridors and walls.size() == plan.doors.size() - plain,
		"a door for each connection, two for a corridor (%d) and a cracked wall for each Secret room (%d)" % [doors.size(), walls.size()])
	check(level.get_node("Raid").map == null and gs.raid.map == "" and gs.raid.theme == plan.theme and level.get_node("Raid").place() == plan.theme,
		"the raid runs on the tier's theme, no map (%s)" % plan.theme)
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
		var shows := door.get_children().any(func(child: Node) -> bool: return child is Label and "NEEDS" in child.text)
		check(shows, "a label over the doorway names the key")
	# The combat lock.
	var combat: Array = level.rooms.filter(func(room: Node) -> bool: return room.type() == "combat" and not room.enemies_alive().is_empty())
	if check(not combat.is_empty(), "a Combat room with enemies"):
		var room: Node = combat[0]
		var held_doors: Array = room.doors.filter(func(door: Node) -> bool: return not door.locked)
		player.global_position = plan.cell_centre(room.room.origin) + Vector3(0, 0.1, 0)
		var points: Array = room.enemy_points
		for i in room.enemies_alive().size():  # At its Enemy markers: clear ground in the room.
			room.enemies_alive()[i].global_position = points[i % points.size()] + Vector3(0, 0.1, 0)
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
				kinds_ok = kinds_ok and zone.needs_power and level.find_children("*", "PowerSwitch", true, false).size() == 1
			_:
				kinds_ok = kinds_ok and zone.kind == "always"
		kinds_ok = kinds_ok and zone.found == level.rooms[room.id].seen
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
	# With no fog of war (E20), a room whose extract or stairs is on screen is seen too: you can see them.
	var seen_first: Array = rooms.filter(func(room: Node) -> bool: return room.seen and room != start)
	check(start.seen and start.visited and seen_first.all(func(room: Node) -> bool: return not room.extracts.is_empty() or room.floor_exit != null),
		"at the start only the Start room is seen, and any room whose way out is on screen (%d)" % seen_first.size())
	var next_ids: Array = first.level.plan.neighbours(first.level.plan.start).filter(func(id: int) -> bool:
		return not rooms[id].seen and rooms[id].extracts.is_empty() and rooms[id].floor_exit == null)  # No way out to see on screen.
	var next_id: int = next_ids[0]
	var link: Dictionary = first.level.builder.links.filter(func(l: Dictionary) -> bool: return first.level.plan.start in l.rooms and next_id in l.rooms)[0]
	var end: int = link.rooms.find(next_id)
	var door_at: Vector3 = link.ends[end]
	var back: Vector3 = ((link.path[1] if end == 0 else link.path[link.path.size() - 2]) - door_at).normalized()
	player.global_position = door_at + back * 2.0  # By its closed door, on this side (down a corridor, at the far end).
	await wait(0.4)
	check(not rooms[next_id].seen, "a closed door hides the next room")
	if link.nodes[end].has_method("set_open"):
		link.nodes[end].set_open(true)
	await wait(0.4)
	check(rooms[next_id].seen and not rooms[next_id].visited, "through an open doorway you see into it (on the maps, not yet visited)")
	var map: Node = first.level.minimap
	check(map.seen_rooms().size() == rooms.filter(func(room: Node) -> bool: return room.seen).size() and map.seen_rooms().has(rooms[next_id]), "the minimap draws the rooms you've seen")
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
		if room.type() == "combat":
			far_ok = far_ok and not spawned
		elif distance <= 1:
			near_ok = near_ok and spawned
		else:
			far_ok = far_ok and not spawned
	check(near_ok and far_ok, "a room's enemies spawn only once you're in it or next door (a Combat room's only once you step in): the loot rooms round Start have theirs, the rest none yet")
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


## The flippable cover a floor gets (plan E19d): each FlipTable / FlipCrate spot of its rooms' templates
## with the theme's chance and kinds (flip_cover.json themes), as FloorBuilder rolls it: {"table", "crate"}.
func _flip_cover(plan: RefCounted) -> Dictionary:
	var flip: GDScript = load("res://scripts/world/flip_cover.gd")
	var result := {"table": 0, "crate": 0, "spots": 0}
	for room: Dictionary in plan.rooms:
		for marker_name: String in library.entry_of(str(room.template)).get("marker_names", []):
			var kind: String = load("res://scripts/floors/room_template.gd").marker_kind(marker_name)
			if kind != "FlipTable" and kind != "FlipCrate":
				continue
			result.spots += 1
			var got: String = flip.floor_kind(plan.theme, "table" if kind == "FlipTable" else "crate", plan.seed_of(["flip", room.id, marker_name]))
			if got != "":
				result[got] += 1
	return result


## A Secret room's lid until its wall breaks (E20: there's no fog of war, so the camera would see into it
## from above; plan E19d's hidden exit sign showed through the fog), what's drawn in rooms not seen yet,
## the run's time of day and weather, and the flippable cover by theme.
func _fog_and_conditions() -> void:
	section("Secret rooms covered until opened, everything else drawn; the run's time and weather; flippable cover by theme")
	var run_seed := _seed_with("hidden", 4)
	var made := await _build_level(run_seed, 4, false)
	var level: Node = made.level
	var hidden: Node = _zone_of(level, "hidden")
	var secret: Node = null
	for room: Node in level.rooms:
		if room.extracts.has(hidden):
			secret = room
	var drawn := func(zone: Node) -> bool:
		return zone.get_children().any(func(child: Node) -> bool: return child is VisualInstance3D and child.visible)
	var cover: Node = secret.secret_cover if secret else null
	var cover_script: GDScript = load("res://scripts/world/secret_cover.gd")
	check(cover != null and cover.is_covering and cover.get_child_count() >= 1 and hidden.covered and not hidden.found
		and not hidden.is_marked() and not drawn.call(hidden),
		"a Secret room is under a dark lid until its wall breaks: its hidden exit is unfound and draws no ring and no sign (\"HIDDEN EXIT / OPEN\" can't stand up through it)")
	check(cover_script.covers(hidden.global_position + Vector3.UP) and not cover_script.covers(hidden.global_position + Vector3.UP * 3.0)
		and not cover_script.covers(level.builder.arrival.global_position + Vector3.UP), "covers() knows what's under the lid (sound markers, finding exits)")
	var others: Array = level.rooms.filter(func(room: Node) -> bool: return not room.seen and not room.extracts.is_empty() and room != secret)
	check(not others.is_empty() and others.all(func(room: Node) -> bool: return room.extracts.all(func(zone: Node) -> bool: return not zone.visible or drawn.call(zone)))
		and level.builder.floor_exit._sign.visible, "with no fog of war, the other extracts' rings and signs and the sealed stairs' sign are drawn before their rooms are seen")
	var landmarks: Array = level.rooms.filter(func(room: Node) -> bool: return room.poi != null)
	check(landmarks.all(func(room: Node) -> bool: return room.poi_label.visible), "and so is a landmark's painted name (a Secret room's is under its lid)")
	var player: Node3D = level.get_node("Player")
	for link: Dictionary in level.builder.links:
		if link.node == secret.secret_wall:
			player.global_position = link.at  # In the corridor to the cracked wall, outside both rooms.
	await wait(0.6)
	check(not secret.seen and not hidden.found, "with the hidden exit on screen but under the lid, it isn't found")
	secret.secret_wall.break_open()
	await frames(2)
	check(not cover.is_covering and not hidden.covered and drawn.call(hidden) and hidden.is_marked() and not cover_script.covers(hidden.global_position + Vector3.UP),
		"once its wall breaks, the hidden exit's ring and sign show")
	await wait(1.0)
	check(not is_instance_valid(cover) and secret.seen and hidden.found, "the lid has faded away, and with the exit on screen the room is seen and its exit found")
	var conditions: Dictionary = config.conditions(run_seed, str(level.plan.theme))
	var environment: Node = level.get_node("RaidEnvironment")
	var vision: Node = root.get_node("VisionSystem")
	check(environment.time_of_day == conditions.time and environment.weather == conditions.weather and vision.time_of_day == conditions.time
		and vision.weather == conditions.weather, "the floor's time of day and weather are the run's (FloorConfig.conditions(seed))")
	var hud_line: String = level.get_node("HUD").find_child("RaidInfo", true, false).text
	check(vision.time_name(conditions.time).to_upper() in hud_line and vision.weather_name(conditions.weather).to_upper() in hud_line, "and the HUD says so: %s" % hud_line.replace("\n", " / "))
	await _free_level(level)
	var seen := {}
	var times := {}
	for each in range(1, 61):
		var rolled: Dictionary = config.conditions(each)
		seen["%d/%d" % [rolled.time, rolled.weather]] = true
		times[rolled.time] = int(times.get(rolled.time, 0)) + 1
		if config.conditions(each) != rolled:
			seen["unstable"] = true
	check(seen.size() >= 6 and times.size() == 3 and not seen.has("unstable"), "time and weather vary from run to run (%d of 9 pairs over 60 seeds) and a seed always rolls the same: RESUME keeps them" % seen.size())
	# No rain under a roof: an indoor theme's floors turn the run's rain into clear (floors.json conditions "indoor").
	var indoor: Array[String] = []
	var outdoor: Array[String] = []
	for theme: String in ["customs", "foundry", "pinewood", "bayside", "megamall", "lab_zero"]:
		(indoor if config.is_indoor(theme) else outdoor).append(theme)
	check(indoor == ["foundry", "megamall", "lab_zero"], "the Foundry, the Megamall and Lab Zero are indoors; the Customs Yard, Pinewood and Bayside outside: %s indoors" % [indoor])
	var rainy := 0
	var wrong: Array[String] = []
	for each in range(1, 61):
		var rolled: Dictionary = config.conditions(each)
		if rolled.weather == 2:
			rainy += 1
		for theme in indoor + outdoor:
			var there: Dictionary = config.conditions(each, theme)
			var expected: int = (0 if rolled.weather == 2 else rolled.weather) if theme in indoor else rolled.weather
			if there.time != rolled.time or there.weather != expected:
				wrong.append("seed %d %s: %s, the run's %s" % [each, theme, there, rolled])
	check(rainy > 0 and wrong.is_empty(), "a rainy run (%d of 60 seeds) is clear on indoor floors and rainy outside; fog and the time of day are the same on every floor: %s" % [rainy, wrong.slice(0, 3)])
	var no_roof: Dictionary = config.data().duplicate(true)
	no_roof.themes.megamall.indoor = "yes"
	var to_snow: Dictionary = config.data().duplicate(true)
	to_snow.conditions.indoor = {"rain": "snow"}
	check(not config.problems_of(no_roof).is_empty() and not config.problems_of(to_snow).is_empty(),
		"a broken copy is caught (indoor not true or false; rain turned into a weather there isn't): %s" % [config.problems_of(no_roof) + config.problems_of(to_snow)])
	# Flippable cover by theme: a seeded simulation over each theme's floors.
	var rows := ["| Theme | Chance a spot gets one | Kinds | Flip spots a floor | Covers a floor (tables / crates) |", "|---|---|---|---|---|"]
	var flip_data: Dictionary = load("res://scripts/world/flip_cover.gd").data()
	var per_floor := {}
	for theme: String in ["customs", "foundry", "pinewood", "bayside", "megamall", "lab_zero"]:
		var floors: Array = config.theme_floors(theme)
		var total := {"table": 0, "crate": 0, "spots": 0}
		var count := 0
		for each in range(1, 31):
			for floor_number in range(int(floors[0]), int(floors[1]) + 1):
				var got := _flip_cover(generator.plan(each, floor_number))
				for key: String in total:
					total[key] += int(got[key])
				count += 1
		var entry: Dictionary = flip_data.themes[theme]
		per_floor[theme] = float(total.table + total.crate) / count
		rows.append("| %s | %d%% | %s | %.1f | %.1f (%.1f / %.1f) |" % [config.theme_name(theme), roundi(float(entry.chance) * 100.0),
			", ".join(entry.kinds.keys().map(func(kind: String) -> String: return "%s %s" % [kind, String.num(float(entry.kinds[kind]), 0)])),
			float(total.spots) / count, per_floor[theme], float(total.table) / count, float(total.crate) / count])
		if theme == "pinewood":
			check(total.table == 0 and total.crate > 0, "Pinewood's cover is crates only (log stacks and ammo crates)")
	print("\n".join(rows))
	check(per_floor.values().all(func(each: float) -> bool: return each >= 1.0), "every theme averages at least one flippable cover a floor: %s" % [per_floor])
	check(per_floor.megamall > per_floor.pinewood and per_floor.bayside > per_floor.pinewood, "the Megamall's food courts and Bayside's terraces have more than the Pinewood")
	var out := FileAccess.open("user://flip_table.md", FileAccess.WRITE)
	out.store_string("\n".join(rows) + "\n")
	out.close()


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
	check(int(saved.version) == sm.SAVE_VERSION and sm.SAVE_VERSION >= 25, "the save is version 25 or later (26: E21a special weapons)")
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


## Starts a descent of `side` on floor `floor_number` (0: the floor it rolls) the way READY does (FloorRun.begin()) and loads the
## floor as the current scene; every bot's AI off. Returns the level.
func _start_run(side: String, run_seed: int, floor_number := 0, loadout: RefCounted = null) -> Node:
	var run_script: GDScript = load("res://scripts/floors/floor_run.gd")
	run_script.begin(side, loadout if loadout else (gs.pmc_loadout() if side == "pmc" else gs.scav_loadout()), run_seed)
	if floor_number > 0 and floor_number != int(gs.run.floor):
		gs.run.floor = floor_number
		gs.run.deepest = floor_number
		gs.raid.floor = floor_number
	return await _load_floor()


func _load_floor() -> Node:
	change_scene_to_file("res://maps/floor.tscn")
	for i in 240:
		await physics_frame
		var level: Node = current_scene
		if level and level.get("plan") != null and level.is_node_ready():
			var map := (level as Node3D).get_world_3d().navigation_map
			if NavigationServer3D.map_get_iteration_id(map) > 0:
				break
	await physics_frame
	_calm()
	return current_scene


## Every bot's AI off (nobody shoots while the test walks about).
func _calm() -> void:
	for bot in root.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false


func _end_scene() -> void:
	paused = false
	if current_scene:
		current_scene.queue_free()
	await process_frame
	await process_frame


## A seed whose floor `floor_number` has an extract of `kind` ("pay", "item", "power" or "hidden").
func _seed_with(kind: String, floor_number := 2) -> int:
	for run_seed in range(1, 400):
		var plan: RefCounted = generator.plan(run_seed, floor_number, "pmc")
		for room: Dictionary in plan.extraction_rooms():
			if (kind == "hidden" and room.extract == "hidden") or (room.extract == "conditional" and str(room.condition.get("kind", "")) == kind):
				return run_seed
	return -1


func _zone_of(level: Node, kind: String) -> Node:
	for room: Dictionary in level.plan.extraction_rooms():
		if (kind == "always" and room.extract == "always") or (kind == "hidden" and room.extract == "hidden") \
				or (room.extract == "conditional" and str(room.condition.get("kind", "")) == kind):
			return level.rooms[room.id].extracts[0]
	return null


## Stands the player in `zone` for `seconds` (physics frames at 60 fps).
func _stand(player: Node3D, zone: Node3D, seconds: float) -> void:
	player.global_position = zone.global_position
	await wait(seconds)


func _extraction() -> void:
	section("ENTER RAID's floor: no raid clock; extraction")
	fresh_profile(0)
	gs.scav_ready_at = 0.0
	var level: Node = await _start_run("pmc", 31, 1)
	var controller: Node = level.get_node("Raid")
	var player: Node3D = level.get_node("Player")
	var hud: Node = level.get_node("HUD")
	check(level.get_script() == load("res://scripts/floors/floor_level.gd") and level.plan.floor_number == 1 and controller.floor_number == 1 and level.is_run(),
		"READY builds floor 1 of the run's seed and the raid runs on it")
	var left: float = controller.time_left
	await wait(1.0)
	var info: String = hud.find_child("RaidInfo", true, false).text
	check(is_equal_approx(controller.time_left, left) and controller.elapsed > 0.9, "no raid clock: nothing counts down on a floor")
	check(info.begins_with("FLOOR 1  ·  CUSTOMS YARD\n") and not "LEFT" in info and not "TEST YARD" in info,
		"the HUD shows the floor and its theme (their own line) in place of the map and the clock: %s" % info.replace("\n", " / "))
	# A landmark room: its point of interest and painted name; walking in explores it (the theme's, ever).
	var named: Dictionary = level.plan.landmarks()
	var landmark_room: Node = null
	for id: String in named:
		var each: Node = level.rooms[int(named[id])]
		if each.type() in ["loot", "combat"]:
			landmark_room = each
	check(landmark_room != null and landmark_room.poi != null and landmark_room.poi.map_id == "customs" and landmark_room.poi.entry().get("name", "") != ""
		and level.find_child("Landmark%dName" % landmark_room.id(), true, false) != null,
		"a landmark room has its Customs Yard point of interest and its name painted on the floor (%s)" % [named])
	if landmark_room:
		var xp_before: int = int(controller.xp_parts.exploration)
		player.global_position = level.plan.room_centre(landmark_room.id()) + Vector3(0.5, 0, 0.5)
		await wait(0.6)
		_calm()
		check(landmark_room.poi.poi_id in gs.explored.get("customs", []) and int(controller.xp_parts.exploration) > xp_before
			and controller.current_poi == landmark_room.poi, "walking in explores it on the Customs Yard (+%d XP)" % (int(controller.xp_parts.exploration) - xp_before))
		check(str(hud._poi_title.text) == landmark_room.poi.poi_name().to_upper(), "and the HUD names it: %s" % hud._poi_title.text)
		player.global_position = level.plan.room_centre(level.plan.start)
		await wait(0.3)
	var always: Node3D = _zone_of(level, "always")
	check(is_equal_approx(controller.extract_seconds(), 7.0) and is_equal_approx(controller.extract_seconds(), float(config.extraction().countdown)), "the extract countdown is floors.json's, 7 seconds")
	await _stand(player, always, 3.0)
	var progress: float = controller.extract_progress()
	check(controller.extract_zone == always and progress > 0.35 and progress < 0.5 and hud.find_child("ExtractRing", true, false).visible,
		"standing in the always-open extract counts down with the progress ring (%.0f%% after 3 s)" % (progress * 100.0))
	player.hurt.emit(5.0)
	await physics_frame
	check(controller.extract_progress() < 0.02, "taking damage starts it over")
	player.global_position = always.global_position + Vector3(4.0, 0, 0)
	await wait(0.3)
	check(controller.extract_zone == null and controller.extract_remaining() < 0.0 and not hud.find_child("ExtractRing", true, false).visible, "walking out stops it")
	await _stand(player, always, 6.5)
	check(controller.outcome == null, "back in, it starts again from 7 s: not out after 6.5 s")
	var loot: RefCounted = item("bandage")
	player.inventory.pockets.add(loot)
	player.inventory.changed.emit()
	await wait(0.8)
	var outcome: RefCounted = controller.outcome
	check(outcome != null and outcome.status == outcome.Status.RUN_THROUGH, "out after 7 s; a quick extract with little experience is still a Run Through")
	check(gs.run.is_empty() and not JSON.parse_string(FileAccess.get_file_as_string("user://savegame.json")).profile.run.has("seed"), "the run is over and saved so")
	await _end_scene()
	# A real extract: experience enough, loot becomes found in raid, the summary with the floors.
	level = await _start_run("pmc", 31, 1)
	controller = level.get_node("Raid")
	player = level.get_node("Player")
	controller.xp = 600
	loot = item("bandage")
	player.inventory.pockets.add(loot)
	player.inventory.changed.emit()
	await physics_frame
	check(loot.fir_pending, "loot picked up on the floor is pending found in raid")
	await _stand(player, _zone_of(level, "always"), 7.3)
	outcome = controller.outcome
	check(outcome != null and outcome.status == outcome.Status.SURVIVED and loot.fir and gs.inventory == player.inventory,
		"extracting: SURVIVED, the loot found in raid, everything you carry is your gear now")
	check(outcome.floors.get("floor") == 1 and int(outcome.floors.cleared) == 0 and int(outcome.floors.deepest) == 1 and int(gs.stats.deepest_pmc) == 1,
		"the outcome has the run's floors; the deepest PMC floor is a stat")
	var fade: Node = level.get_node_or_null("ExtractFade")
	check(fade != null and fade.get_node_or_null("ExtractSound") != null and paused, "then the extraction sound and the fade (the raid paused)")
	await wait(2.0)
	var summary: Node = level.find_child("Stats", true, false)
	var labels: Array = summary.get_children().map(func(label: Node) -> String: return label.text) if summary else []
	check(summary != null and "Floor" in labels and "Floors cleared" in labels and "Deepest floor" in labels and "Bosses" in labels and "Kills" in labels
		and "Loot" in labels and "Experience" in labels and labels[labels.find("Floor") + 1] == "Floor 1 · Customs Yard",
		"then the raid summary: the floor, floors cleared, deepest floor, bosses, kills, loot value and experience")
	await _end_scene()
	# Conditional and hidden extracts.
	var pay_seed := _seed_with("pay")
	level = await _start_run("pmc", pay_seed, 2)
	controller = level.get_node("Raid")
	player = level.get_node("Player")
	var zone: Node3D = _zone_of(level, "pay")
	var price: int = zone.price
	await _stand(player, zone, 0.3)
	check(price == int(config.extraction().price[0]) + int(config.extraction().price[1]) and zone.block_reason(player).begins_with("Pay")
		and controller.extract_remaining() < 0.0, "a paid extract (RUB %d on floor 2) doesn't count down before you pay" % price)
	var roubles: int = gs.roubles
	zone.interact(player)
	await wait(0.5)
	check(gs.roubles == roubles - price and zone.block_reason(player) == "" and controller.extract_remaining() > 0.0, "F pays it, and the countdown starts")
	await _end_scene()
	gs.run = {}
	var item_seed := _seed_with("item")
	level = await _start_run("pmc", item_seed, 2)
	player = level.get_node("Player")
	zone = _zone_of(level, "item")
	var needed: String = zone.required_item
	check(zone.block_reason(player).begins_with("Needs"), "an item extract needs its item (%s)" % needed)
	if player.inventory.equipment.backpack == null:
		player.inventory.equip("backpack", item("raid_pack"))
	check(player.inventory.add(item(needed)), "(it fits in your bags)")
	await _stand(player, zone, 7.4)
	check(level.get_node("Raid").outcome != null and player.inventory.all_items().all(func(it: RefCounted) -> bool: return it.data.id != needed),
		"with it you get out, and it's handed over")
	await _end_scene()
	gs.run = {}
	var power_seed := _seed_with("power")
	level = await _start_run("pmc", power_seed, 2)
	controller = level.get_node("Raid")
	player = level.get_node("Player")
	zone = _zone_of(level, "power")
	var switches: Array = level.find_children("*", "PowerSwitch", true, false)  # Not a template's PowerSwitch marker.
	var switch: Node = switches[0] if not switches.is_empty() else null
	check(zone.block_reason(player).begins_with("No power") and switch != null and not level.rooms.filter(func(r: Node) -> bool: return r.extracts.has(zone))[0].contains(switch.global_position),
		"a power extract needs the floor's power, switched on in another room")
	controller.switch_power_on()
	await wait(controller.config.power_delay + 0.5)
	check(zone.block_reason(player) == "", "the switch turns the power on and the extract works")
	await _end_scene()
	gs.run = {}
	var hidden_seed := _seed_with("hidden")
	level = await _start_run("pmc", hidden_seed, 2)
	player = level.get_node("Player")
	zone = _zone_of(level, "hidden")
	var secret: Node = level.rooms.filter(func(r: Node) -> bool: return r.extracts.has(zone))[0]
	check(secret.type() == "secret" and zone.block_reason(player) == "" and not zone.found, "a hidden extract waits open in a Secret room, unfound")
	await _stand(player, zone, 7.4)
	check(level.get_node("Raid").outcome != null and zone.found, "and takes you out like any other")
	await _end_scene()
	gs.run = {}


## Waits for the scene the level changed to (a floor further down).
func _next_floor(from: Node) -> Node:
	for i in 300:
		await physics_frame
		var level: Node = current_scene
		if level and level != from and level.get("plan") != null and level.is_node_ready():
			var map := (level as Node3D).get_world_3d().navigation_map
			if NavigationServer3D.map_get_iteration_id(map) > 0:
				break
	await physics_frame
	_calm()
	return current_scene


func _descent() -> void:
	section("Descending")
	fresh_profile(0)
	var level: Node = await _start_run("pmc", 77, 1)
	var controller: Node = level.get_node("Raid")
	var player: Node3D = level.get_node("Player")
	var exit: Node3D = level.builder.floor_exit
	var loot: RefCounted = item("bandage")
	player.inventory.pockets.add(loot)
	player.inventory.changed.emit()
	await physics_frame
	var boss: Node3D = level.builder.boss_spawn.boss
	var hit: Dictionary = boss.take_blow(100000.0, player, "melee", "Test", boss.chest_point())
	player.on_hit_landed(boss, 100000.0, boss.chest_point(), hit)
	for guard in level.builder.boss_spawn.guards:
		guard.die()
	await wait(0.4)
	check(boss.is_dead and exit.is_open and controller.floor_cleared and controller.kill_list.any(func(k: Dictionary) -> bool: return k.get("role", "") == "boss"),
		"the boss and its guards dead: the way down opens and the floor counts as cleared")
	player.health.apply_damage(3, 20.0, {"kind": "test"})
	var arm: float = player.health.hp[3]
	var xp: int = controller.xp
	var seconds: float = controller.own_seconds()
	gs.hideout["security"] = 3  # Security's scouting (E19d): the next floor at the stairs, each floor on arrival.
	var hideout: GDScript = load("res://scripts/progression/hideout.gd")
	var next_report: Dictionary = hideout.scout_floor(77, 2, "pmc", gs.run.get("landmarks", []))
	var next_plan: RefCounted = generator.plan(77, 2, "pmc", gs.run.get("landmarks", []))
	check(next_report.boss == "Sergeant Major Hollis Krane, the Drillmaster" and int(next_report.doors) == int(next_plan.boss_room().distance)
		and int(next_report.guards) == int(next_plan.boss_room().guards) and int(next_report.pmcs) == next_plan.rooms.filter(func(r: Dictionary) -> bool: return r.pmc_spawn).size(),
		"Security scouts floor 2 exactly: its boss, how far in, its guards and AI PMCs (%s)" % hideout.scouting_line(next_report))
	gs.hideout["security"] = 1
	check(not hideout.scout_floor(77, 2).has("guards") and not hideout.scout_floor(77, 2).has("pmcs"), "level 1 says only the boss and how far in")
	gs.hideout["security"] = 3
	exit.interact(player)
	await frames(2)
	var prompt: ConfirmationDialog = level.get_node_or_null("DescendPrompt")
	check(prompt != null and ("Security: %s." % hideout.scouting_line(next_report)) in prompt.dialog_text, "the descend prompt carries the report: %s" % (prompt.dialog_text.replace("\n", " / ") if prompt else ""))
	check(prompt != null and prompt.visible and "Descend to Floor 2?\nLoot quality rises, but so does danger." in prompt.dialog_text and paused,
		"the open stairs ask first: \"Descend to Floor 2? Loot quality rises, but so does danger.\" (the raid paused)")
	check(prompt != null and prompt.get_ok_button().has_focus() and prompt.exclusive, "a modal prompt, the focus on DESCEND")
	prompt.get_cancel_button().pressed.emit()
	await frames(2)
	check(not paused and level.get_node_or_null("DescendPrompt") == null and controller.outcome == null and int(gs.run.floor) == 1, "STAY: the prompt closes and you stay")
	var carried: int = player.inventory.all_items().size()
	exit.interact(player)
	await frames(2)
	prompt = level.get_node("DescendPrompt")
	prompt.get_ok_button().pressed.emit()
	await process_frame
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://savegame.json"))
	var run: Dictionary = saved.profile.run
	check(int(run.floor) == 2 and int(run.deepest) == 2 and int(run.cleared) == 1 and int(run.bosses) == 1 and int(run.seed) == 77
		and run.gear == JSON.parse_string(JSON.stringify(player.inventory.to_dict())), "DESCEND saves the run at floor 2's entry: floor, deepest, cleared, bosses and the gear you carry")
	var fade: Node = level.get_node_or_null("DescendFade")
	check(fade != null and fade.get_node("Title").text == "FLOOR 2 · CUSTOMS YARD", "a short fade with the next floor's name")
	var below: Node = await _next_floor(level)
	controller = below.get_node("Raid")
	player = below.get_node("Player")
	check(below != level and below.plan.floor_number == 2 and below.plan.run_seed == 77 and controller.floor_number == 2, "then floor 2 of the same run")
	var kept: Array = player.inventory.all_items().filter(func(it: RefCounted) -> bool: return it == loot)
	check(player.inventory.all_items().size() == carried and kept.size() == 1 and loot.fir_pending, "everything you carried came down, the loot still pending found in raid")
	check(controller.xp == xp and controller.kill_list.size() == 1 and controller.own_seconds() >= seconds and is_equal_approx(player.health.hp[3], arm),
		"and the run's experience, kills, time and your wounds")
	check(below.pressure != null and below.pressure.seconds < 1.0 and below.pressure.state() == "", "the pressure starts over on the new floor")
	await frames(2)
	var report_hud: Node = below.get_node("HUD")
	check(str(report_hud._poi_title.text) == "SECURITY REPORT" and hideout.scouting_line(next_report) in str(report_hud._poi_detail.text),
		"arriving, Security reports the floor on the HUD: %s" % report_hud._poi_detail.text)
	var conditions: Dictionary = config.conditions(77, str(below.plan.theme))
	var environment: Node = below.get_node("RaidEnvironment")
	check(environment.time_of_day == conditions.time and environment.weather == conditions.weather, "the run's time of day and weather carry down: the same on floor 2")
	gs.hideout["security"] = 0
	controller.xp += 600
	var always: Node3D = _zone_of(below, "always")
	await _stand(player, always, 7.4)
	var outcome: RefCounted = controller.outcome
	check(outcome != null and outcome.status == outcome.Status.SURVIVED and loot.fir and int(outcome.floors.cleared) == 1 and int(outcome.floors.deepest) == 2
		and int(outcome.floors.bosses) == 1 and int(gs.stats.floors_cleared) == 1, "extracting from floor 2: the loot from floor 1 is found in raid, 1 floor cleared, deepest 2, 1 boss")
	await _end_scene()
	section("Into Lab Zero: the keycard")
	level = await _start_run("pmc", 5, 10)
	player = level.get_node("Player")
	exit = level.builder.floor_exit
	exit.open()
	check(exit.required_item == "lab_keycard", "the floor-10 elevator needs a Lab Zero access keycard")
	exit.interact(player)
	await frames(2)
	var message: String = level.get_node("HUD").get("_message").text
	check(level.get_node_or_null("DescendPrompt") == null and "Lab Zero access keycard" in message, "without one you can't go down, and it says why: %s" % message)
	player.inventory.pockets.add(item("lab_keycard"))
	exit.interact(player)
	await frames(2)
	prompt = level.get_node_or_null("DescendPrompt")
	check(prompt != null and "Lab Zero access keycard is taken" in prompt.dialog_text and "Below: Lab Zero." in prompt.dialog_text, "with one the prompt says it's taken")
	prompt.get_ok_button().pressed.emit()
	await process_frame
	check(player.inventory.all_items().all(func(it: RefCounted) -> bool: return it.data.id != "lab_keycard") and int(gs.run.floor) == 11, "going down takes the card")
	below = await _next_floor(level)
	check(below.plan.floor_number == 11 and below.plan.theme == "lab_zero", "floor 11: Lab Zero")
	await _end_scene()
	gs.run = {}


func _pressure_and_death() -> void:
	section("The soft pressure")
	fresh_profile(0)
	var level: Node = await _start_run("pmc", 31, 3)
	var player: Node3D = level.get_node("Player")
	var pressure: Node = level.pressure
	var mark: Label = level.get_node("HUD").find_child("PressureMark", true, false)
	var sizes: Array = range(1, 7).map(func(n: int) -> int: return pressure.wave_size(n))
	check(sizes == [2, 3, 4, 5, 6, 6], "waves grow: 2 enemies, 1 more each wave, at most 6: %s" % str(sizes))
	check(pressure.state() == "" and not mark.visible, "calm at first: no mark on the HUD")
	pressure.seconds = 479.5
	await wait(0.8)
	check(pressure.is_warned and pressure.waves == 0 and mark.visible and mark.text == "PRESSURE" and "THE FLOOR KNOWS" in level.get_node("HUD").announcement(),
		"after 8 minutes the warning, and an amber PRESSURE mark")
	for room in level.rooms:
		room.visited = true  # Been everywhere: every room with no enemy left counts as cleared.
	pressure.seconds = 539.5
	await wait(0.8)
	_calm()
	var space := player.get_world_3d().direct_space_state
	var vision: Node = root.get_node("VisionSystem")
	var first: Array = pressure.spawned.duplicate()
	var hidden: bool = first.all(func(bot: Node3D) -> bool: return not vision.line_clear(space, player.global_position, bot.global_position, false))
	var away: bool = first.all(func(bot: Node3D) -> bool: return Vector2(bot.global_position.x - player.global_position.x, bot.global_position.z - player.global_position.z).length() > 8.0)
	check(pressure.waves == 1 and first.size() == 2 and hidden and away, "from 9 minutes a wave of 2 in a cleared room, out of your sight")
	pressure.seconds = pressure.next_wave_at() - 0.2
	await wait(0.6)
	_calm()
	check(pressure.waves == 2 and pressure.spawned.size() == 5 and mark.text == "PRESSURE  ·  WAVE 2", "a minute later a wave of 3: the mark turns to PRESSURE · WAVE 2")
	check(mark.get_theme_color("font_color") != level.get_node("HUD").find_child("RaidInfo", true, false).get_theme_color("font_color"), "in its own colour")
	section("Killed on a floor")
	var controller: Node = level.get_node("Raid")
	var armor: RefCounted = player.inventory.equipment.armor
	var secure: RefCounted = player.inventory.equipment.secure
	armor.insured = true
	armor.insurer = "bulat"
	var stashed: RefCounted = item("bandage")
	secure.contents.add(stashed)
	player.die()
	await wait(0.2)
	var outcome: RefCounted = controller.outcome
	var back: Array = outcome.insurance_returned + outcome.insurance_taken
	check(outcome != null and outcome.status == outcome.Status.KILLED and gs.inventory.equipment.secure == secure and gs.inventory.equipment.armor == null
		and stashed in secure.contents.all_items(), "dying loses everything but the secure container and what's in it")
	check(back.size() == 1 and back[0].data.id == armor.data.id and int(gs.stats.raids.pmc.killed) == 1 and int(gs.stats.deepest_pmc) == 3 and gs.run.is_empty(),
		"insured gear is claimed (returned or taken), the run ends, the deepest floor counts")
	await _end_scene()
	level = await _start_run("pmc", 31, 1)
	outcome = level.get_node("Raid").end_raid(outcome.Status.MIA)
	check(outcome.status == outcome.Status.KILLED, "LEAVE RAID on a floor counts as Killed: there is no MIA")
	await _end_scene()
	section("A Scav run")
	gs.scav_ready_at = 0.0
	var run_script: GDScript = load("res://scripts/floors/floor_run.gd")
	level = await _start_run("scav", 1234)
	check(level.plan.floor_number == run_script.start_floor("scav", 1234) and level.plan.floor_number <= 4 and level.get_node("Raid").side() == "scav"
		and level.get_node("Player").side == load("res://scripts/actors/actor.gd").Side.SCAV, "a Scav run starts on its seeded floor (%d) as a Scav" % level.plan.floor_number)
	await _end_scene()
	gs.run = {}
	section("ABANDON after a crash")
	fresh_profile(0)
	var loadout: RefCounted = gs.pmc_loadout()
	loadout.equipment.armor.insured = true
	loadout.equipment.armor.insurer = "bulat"
	run_script.begin("pmc", loadout, 99)
	gs.run.carry = {"xp": 400, "kill_list": [{"name": "Scav", "side": "scav"}], "seconds": 200.0}
	var level_before: int = gs.xp
	outcome = run_script.abandon()
	back = outcome.insurance_returned + outcome.insurance_taken
	check(outcome.status == outcome.Status.KILLED and bool(outcome.floors.abandoned) and gs.run.is_empty() and gs.inventory.equipment.armor == null
		and gs.inventory.equipment.secure != null and back.size() == 1, "ABANDON settles the run as Killed with the floor-entry gear: the secure container kept, the insured armor claimed")
	check(gs.xp == level_before + 400 and int(gs.stats.raids.pmc.killed) == 1, "the run's experience and the death count, as for any death")
	gs.raid = {}
