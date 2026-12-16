extends "res://tests/test_base.gd"
## Rooms, corridors, the camera in a room, the maps and the teleporters (DESIGN.md §5.2, §13.9, §15, §17.1;
## plan E22a). Over many seeds every room shape turns up and every layout keeps every rule with corridors
## between some rooms; the templates cover the new footprints, multi-level rooms keep their limits (and a
## broken copy is caught); on a built floor you walk up a ramp onto a deck and rounds meet across the two
## levels; the camera stays in your room (as numbers: walls, a small room centred, the lean, the corridor's
## pan) and follows freely elsewhere; entering a room shows its neighbours on the maps; the full map zooms
## and pans; Tab tapped opens the inventory and held shows the map; teleporters are placed, activate and
## carry you, or say why not; a floor builds within its budget; the HUD's corners stay tidy.

const SCENE := "res://maps/floor.tscn"
const YARD := "res://maps/test_level.tscn"
const BOT_SCENE := "res://scenes/actors/bot.tscn"
const AMMO := "ammo_762x39_ps"
const NEW_SHAPES := ["3x1", "1x3", "3x2", "2x3", "3x3", "T", "U"]

var config: GDScript
var library: GDScript
var generator: GDScript
var camera_config: GDScript
var bot_script: GDScript


func run() -> void:
	fresh_profile(0)
	config = load("res://scripts/floors/floor_config.gd")
	library = load("res://scripts/floors/room_library.gd")
	generator = load("res://scripts/floors/floor_generator.gd")
	camera_config = load("res://scripts/camera/camera_config.gd")
	bot_script = load("res://scripts/actors/bot.gd")
	_data()
	_templates()
	_layouts()
	_teleporter_plans()
	await _budget()
	await _levels_and_camera()
	await _free_follow()
	await _maps_and_teleporters()


# --- Data -----------------------------------------------------------------------------------------------

func _data() -> void:
	section("floors.json and camera.json")
	check(config.problems().is_empty(), "floors.json is sound: %s" % [config.problems()])
	check(camera_config.problems().is_empty(), "camera.json is sound: %s" % [camera_config.problems()])
	var shapes: Dictionary = config.data().shapes
	check(NEW_SHAPES.all(func(shape: String) -> bool: return float(shapes.get(shape, 0.0)) > 0.0) and shapes.size() == config.SHAPES.size(),
		"every footprint has a weight, the new ones too: %s" % [shapes])
	var breaks := [
		["corridors", "apart", 1.5], ["corridors", "length", [0, 2]], ["corridors", "length", [2, 5]], ["corridors", "bend", -0.1],
		["levels", "max_height", 1.2], ["levels", "max_slope", 50.0],
		["teleporters", "chance", 1.4], ["teleporters", "never", ["boss", "secret"]], ["teleporters", "always", []], ["teleporters", "fade_seconds", 0.0],
		["map", "zoom", [2.0, 1.0]], ["map", "open_zoom", 9.0], ["map", "zoom_step", 1.0], ["map", "tab_hold", 1.0], ["map", "minimap_size", 60.0]]
	var missed: Array[String] = []
	for entry: Array in breaks:
		var broken: Dictionary = config.data().duplicate(true)
		broken[entry[0]][entry[1]] = entry[2]
		if config.problems_of(broken).is_empty():
			missed.append("%s.%s = %s" % entry)
	check(missed.is_empty(), "broken corridors, levels, teleporters and map entries are caught (missed: %s)" % [missed])
	var camera_breaks := [["lean_share", 0.8], ["lean_cap", 9.0], ["past_walls", 0.1], ["keep_on_screen", 0.95]]
	missed.clear()
	for entry: Array in camera_breaks:
		var broken: Dictionary = camera_config.data().duplicate(true)
		broken.rooms[entry[0]] = entry[1]
		if camera_config.problems_of(broken).is_empty():
			missed.append("rooms.%s = %s" % entry)
	check(missed.is_empty(), "broken camera.json rooms entries are caught (missed: %s)" % [missed])


# --- Templates ------------------------------------------------------------------------------------------

func _templates() -> void:
	section("Room templates")
	check(library.problems().is_empty(), "every template is sound and every theme has what a floor calls for: %s" % [library.problems().slice(0, 4)])
	var common: Array = library.all().filter(func(entry: Dictionary) -> bool: return entry.theme == "common")
	var serving := func(type: String, shape: String) -> int:
		return common.filter(func(entry: Dictionary) -> bool: return type in entry.types and entry.shape == shape).size()
	var lacking: Array[String] = []
	for shape: String in NEW_SHAPES:
		if serving.call("combat", shape) < 1:
			lacking.append("combat " + shape)
	for pair: Array in [["loot", "3x1"], ["loot", "1x3"], ["boss", "3x3"], ["challenge", "3x2"]]:
		if serving.call(pair[0], pair[1]) < 1:
			lacking.append("%s %s" % pair)
	var arenas: int = serving.call("combat", "1x1")
	check(lacking.is_empty(), "the gray-box set has a template for each new footprint and type that can use it (lacking %s)" % [lacking])
	check(arenas >= 3, "small 1x1 arenas among the Combat rooms (%d)" % arenas)
	var multi: Array = library.all().filter(func(entry: Dictionary) -> bool: return int(entry.platforms) > 0)
	check(multi.size() >= 5 and multi.any(func(entry: Dictionary) -> bool: return entry.theme != "common"),
		"%d multi-level templates (raised platforms with ramps), some in the themes: %s" % [multi.size(), multi.map(func(entry: Dictionary) -> String: return entry.name)])
	var themed: Array = library.all().filter(func(entry: Dictionary) -> bool: return entry.theme != "common" and entry.shape in NEW_SHAPES)
	check(themed.size() >= 3, "themes have their own rooms in the new footprints too (%s)" % [themed.map(func(entry: Dictionary) -> String: return "%s/%s" % [entry.theme, entry.name])])
	# Broken copies.
	var stage := "res://rooms/common/combat_raised_stage.tscn"
	var cases := {
		"a deck too high": func(room: Node) -> void:
			var deck: Node = room.find_children("*", "RaisedPlatform", true, false)[0]
			deck.size = Vector3(deck.size.x, 1.2, deck.size.z),
		"a ramp too steep": func(room: Node) -> void:
			for ramp: Node in room.find_children("*", "PlatformRamp", true, false):
				ramp.size = Vector3(ramp.size.x, ramp.size.y, 0.4),
		"a deck with no ramp": func(room: Node) -> void:
			for ramp: Node in room.find_children("*", "PlatformRamp", true, false):
				ramp.get_parent().remove_child(ramp)
				ramp.free(),
		"a deck in a doorway": func(room: Node) -> void:
			var deck: Node = room.find_children("*", "RaisedPlatform", true, false)[0]
			var way: Rect2 = room._doorway_rects()[0]
			deck.position = Vector3(way.get_center().x, 0.0, way.get_center().y),
		"flippable cover on a deck": func(room: Node) -> void:
			var deck: Node = room.find_children("*", "RaisedPlatform", true, false)[0]
			var marker := Marker3D.new()
			marker.name = "FlipTable9"
			room.add_child(marker)
			marker.position = Vector3(deck.position.x, 0.0, deck.position.z),
	}
	var words := {"a deck too high": "m high", "a ramp too steep": "climbs", "a deck with no ramp": "has no ramp",
		"a deck in a doorway": "doorway's way in", "flippable cover on a deck": "is on platform"}
	var clean: Node = load(stage).instantiate()
	check(clean.problems().is_empty(), "the raised stage as made is sound: %s" % [clean.problems()])
	clean.free()
	for what: String in cases:
		var room: Node = load(stage).instantiate()
		(cases[what] as Callable).call(room)
		var problems: Array = room.problems()
		room.free()
		check(problems.any(func(problem: String) -> bool: return words[what] in problem), "%s is caught: %s" % [what, problems])
	var citadel: Node = load("res://rooms/common/boss_citadel.tscn").instantiate()
	check(citadel.problems().is_empty(), "the 3x3 boss citadel is sound: %s" % [citadel.problems()])
	(citadel.markers("Stairs")[0] as Node3D).position = Vector3(12.0, 0.0, 12.0)
	var stairs_problems: Array = citadel.problems()
	citadel.free()
	check(stairs_problems.any(func(problem: String) -> bool: return "the stairs" in problem), "stairs on a cell's centre (the way across) are caught: %s" % [stairs_problems])


# --- Layouts --------------------------------------------------------------------------------------------

func _layouts() -> void:
	section("Shapes and corridors over 480 floors")
	var span: Array = config.corridors().length
	var rules: Array[String] = []
	var shapes := {}
	var corridors := 0
	var lengths := {}
	var bends := 0
	var bad_corridors: Array[String] = []
	var counts_ok := true
	var boss_corridors := 0
	var sockets_ok := true
	var slowest := 0
	for floor_number in range(1, 13):
		var range_of: Vector2i = config.room_range(floor_number)
		for run_seed in range(1, 41):
			var plan: RefCounted = generator.plan(run_seed, floor_number)
			slowest = maxi(slowest, plan.plan_usec)
			for problem: String in generator.rule_problems(plan):
				rules.append("seed %d floor %d: %s" % [run_seed, floor_number, problem])
			counts_ok = counts_ok and plan.rooms.size() >= range_of.x and plan.rooms.size() <= range_of.y
			for room: Dictionary in plan.rooms:
				shapes[room.shape] = int(shapes.get(room.shape, 0)) + 1
				var entry: Dictionary = library.entry_of(room.template)
				var edges: PackedStringArray = generator.door_edges(plan, room.id)
				if entry.is_empty() or not Array(edges).all(func(edge: String) -> bool: return edge in entry.sockets):
					sockets_ok = false
			for door: Dictionary in plan.corridors():
				corridors += 1
				var path: Array = door.path
				lengths[path.size()] = int(lengths.get(path.size(), 0)) + 1
				var label := "seed %d floor %d corridor %d-%d" % [run_seed, floor_number, door.rooms[0], door.rooms[1]]
				if plan.boss in door.rooms:
					boss_corridors += 1
				if path.size() < int(span[0]) or path.size() > int(span[1]):
					bad_corridors.append(label + " is %d cells" % path.size())
				if door.kind != "door":
					bad_corridors.append(label + " is a %s door" % door.kind)
				var chain: Array = [plan.door_cell(door, door.rooms[0])] + path + [plan.door_cell(door, door.rooms[1])]
				var turns := 0
				for i in chain.size() - 1:
					var step: Vector2i = chain[i + 1] - chain[i]
					if absi(step.x) + absi(step.y) != 1:
						bad_corridors.append(label + " jumps at %s" % chain[i])
					if i > 0 and step != chain[i] - chain[i - 1]:
						turns += 1
				for at: Vector2i in path:
					if plan.room_at(at) >= 0:
						bad_corridors.append(label + " runs through room %d" % plan.room_at(at))
				if turns > 1:
					bad_corridors.append(label + " turns %d times" % turns)
				bends += 1 if turns > 0 else 0
				if path.size() > 0 and not "#" in plan.to_text():
					bad_corridors.append(label + " isn't drawn in to_text()")
	check(rules.is_empty(), "every layout keeps every §5.2 rule (all reachable, the Boss room strictly farthest with one door, no extraction room by it, Locked rooms on their floors, the loot rooms): %s" % [rules.slice(0, 4)])
	check(counts_ok, "room counts stay in each floor's range (corridors aren't rooms)")
	check(config.SHAPES.keys().all(func(shape: String) -> bool: return int(shapes.get(shape, 0)) > 0), "every footprint turns up: %s" % [shapes])
	check(sockets_ok, "every room's template has a socket on each edge it has a door on")
	check(corridors > 400 and lengths.size() == int(span[1]) - int(span[0]) + 1, "%d corridors, of every length in floors.json [%d, %d]: %s" % [corridors, span[0], span[1], lengths])
	check(bad_corridors.is_empty(), "every corridor runs cell to cell from one room's edge to the other's, through no room, a plain door, at most one bend: %s" % [bad_corridors.slice(0, 4)])
	check(bends > corridors / 5 and bends < corridors, "some corridors bend (%d of %d)" % [bends, corridors])
	check(boss_corridors > 0, "the Boss room sometimes lies down a corridor (%d)" % boss_corridors)
	check(slowest < 300000, "the slowest layout took %.1f ms (under 0.3 s)" % (slowest / 1000.0))
	var plan: RefCounted = generator.plan(7, 6)
	check(plan.to_text() == generator.plan(7, 6).to_text(), "the same seed gives the same floor, corridors and all")
	var text: String = plan.to_text()
	if not plan.corridors().is_empty():
		var door: Dictionary = plan.corridors()[0]
		check("(corridor)" in text and "Corridor %d-%d through" % [door.rooms[0], door.rooms[1]] in text and " # " in text,
			"to_text() lists the corridors and draws them in the grid")
	var locked_secret := 0
	for run_seed in range(1, 41):
		var deep: RefCounted = generator.plan(run_seed, 9)
		for door: Dictionary in deep.doors:
			if door.kind in ["locked", "secret"]:
				locked_secret += 1
				if not (door.path as Array).is_empty():
					bad_corridors.append("seed %d: a %s door down a corridor" % [run_seed, door.kind])
	check(locked_secret > 0 and bad_corridors.is_empty(), "Locked and Secret rooms stay dead ends right against their room (%d checked)" % locked_secret)


func _teleporter_plans() -> void:
	section("Where teleporters go")
	var table: Dictionary = config.teleporters()
	var eligible := 0
	var placed := 0
	var start_ok := true
	var never_ok := true
	for floor_number in range(1, 13):
		for run_seed in range(1, 41):
			var plan: RefCounted = generator.plan(run_seed, floor_number)
			for room: Dictionary in plan.rooms:
				if room.type in table.always:
					start_ok = start_ok and room.teleporter
				elif room.type in table.never:
					never_ok = never_ok and not room.teleporter
				else:
					eligible += 1
					placed += 1 if room.teleporter else 0
	var share := float(placed) / maxf(eligible, 1.0)
	check(absf(share - float(table.chance)) < 0.05, "about %d%% of rooms have one (%.1f%% of %d)" % [roundi(float(table.chance) * 100.0), share * 100.0, eligible])
	check(start_ok, "the Start room always has one")
	check(never_ok, "never the Boss, Secret or Locked rooms")
	var before: String = generator.plan(11, 5).to_text()
	var chance: float = table.chance
	config.data().teleporters.chance = 0.9
	var more: RefCounted = generator.plan(11, 5)
	config.data().teleporters.chance = chance
	check(more.to_text().replace("  teleporter", "") == before.replace("  teleporter", "")
		and more.rooms.filter(func(room: Dictionary) -> bool: return room.teleporter).size() > before.count("  teleporter"),
		"their roll has its own stream: more of them changes nothing else on the floor")


# --- The budget -----------------------------------------------------------------------------------------

func _budget() -> void:
	section("Building a floor")
	for floor_number: int in [1, 6, 12]:
		var made := await _build_level(42, floor_number)
		var level: Node3D = made.level
		var total: int = level.generate_usec + level.setup_usec
		check(total < 1500000, "floor %d: laid out and built (%.0f ms) and set up with the navigation bake (%.0f ms) in under 1.5 s"
			% [floor_number, level.generate_usec / 1000.0, level.setup_usec / 1000.0])
		await _free_level(level)


# --- Multi-level rooms and the camera -------------------------------------------------------------------

## A floor with a multi-level 3x3 Combat room, a 1x1 room and a corridor.
func _levels_and_camera() -> void:
	section("A multi-level room")
	var run_seed := _seed_where(6, func(plan: RefCounted) -> bool:
		return not plan.corridors().is_empty() and plan.rooms.any(func(room: Dictionary) -> bool:
			return room.shape == "3x3" and room.type == "combat" and int(library.entry_of(room.template).get("platforms", 0)) > 0))
	var made := await _build_level(run_seed, 6)
	var level: Node3D = made.level
	var plan: RefCounted = level.plan
	var player: Node3D = level.get_node("Player")
	var big_id: int = plan.rooms.filter(func(room: Dictionary) -> bool:
		return room.shape == "3x3" and room.type == "combat" and int(library.entry_of(room.template).get("platforms", 0)) > 0)[0].id
	var big: Node3D = level.rooms[big_id]
	print("  seed %d floor 6, room %d (%s)" % [run_seed, big_id, plan.rooms[big_id].template_name])
	for bot in big.enemies_alive():
		bot.die()
	var template: Node = level.find_child("Template%d" % big_id, true, false)
	var decks: Array = template.find_children("*", "RaisedPlatform", true, false) if template else []
	var ramps: Array = template.find_children("*", "PlatformRamp", true, false) if template else []
	if check(not decks.is_empty() and not ramps.is_empty(), "the room has %d raised platforms and %d ramps" % [decks.size(), ramps.size()]):
		var ramp: Node3D = ramps[0]
		var parent: Node3D = ramp.get_parent()
		var high: Vector3 = parent.global_transform * ramp.high_end()
		var low: Vector3 = parent.global_transform * ramp.low_end()
		var up_dir := Vector3(high.x - low.x, 0.0, high.z - low.z).normalized()
		var top: float = high.y
		var on_deck := high + up_dir * 0.9
		var below := low - up_dir * 1.6
		check(top - big.global_position.y <= float(config.levels().max_height) + 0.01, "its deck stands %.2f m high (at most %.2f)" % [top - big.global_position.y, config.levels().max_height])
		check(_path(level, below, on_deck), "the navigation mesh climbs the ramp onto the deck: the AI walks up it")
		# Walking up the ramp: a body pushed along it ends on the deck.
		var body := CharacterBody3D.new()
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.4
		capsule.height = 1.75
		shape.shape = capsule
		shape.position.y = 0.875
		body.add_child(shape)
		level.add_child(body)
		body.global_position = below + Vector3.UP * 0.05
		for i in 240:
			var flat := Vector3(on_deck.x - body.global_position.x, 0.0, on_deck.z - body.global_position.z)
			body.velocity = Vector3(flat.normalized().x * 3.0, body.velocity.y - 9.8 / 60.0, flat.normalized().z * 3.0) if flat.length() > 0.2 else Vector3(0, body.velocity.y - 9.8 / 60.0, 0)
			body.move_and_slide()
			await physics_frame
		var reached := Vector2(body.global_position.x - on_deck.x, body.global_position.z - on_deck.z).length()
		check(reached < 0.5 and absf(body.global_position.y - top) < 0.1, "a body walking up the ramp ends on the deck (%.2f m off, at %.2f m; the deck at %.2f m)" % [reached, body.global_position.y, top])
		body.queue_free()
		# Rounds across the two levels (Player._update_aim: an actor under the reticle is aimed at its chest).
		var projectiles: Node = root.get_node("Projectiles")
		var high_bot := _bot(level, on_deck + Vector3.UP * 0.1)
		var side := up_dir.cross(Vector3.UP)
		var low_bot := _bot(level, below + side * 2.5 + Vector3.UP * 0.1)
		await wait(0.5)
		check(absf(high_bot.global_position.y - top) < 0.1, "an enemy stands on the deck (%.2f m)" % high_bot.global_position.y)
		var hits := {"high": 0, "low": 0}
		high_bot.hurt.connect(func(_damage: float) -> void: hits.high += 1)
		low_bot.hurt.connect(func(_damage: float) -> void: hits.low += 1)
		var gun := 1.8 * 0.72
		var from_floor := below - up_dir * 1.5 + Vector3.UP * gun
		projectiles.fire(player, from_floor, Vector3(high_bot.global_position.x - from_floor.x, 0.0, high_bot.global_position.z - from_floor.z).normalized(), db.get_item(AMMO), from_floor)
		await wait(0.4)
		check(hits.high > 0, "a level round fired from the floor at gun height meets an enemy on the deck (about %.1f m above its feet)" % (from_floor.y - top))
		hits.low = 0
		var from_deck := on_deck + up_dir * 0.6 + Vector3.UP * gun
		projectiles.fire(player, from_deck, (low_bot.chest_point() - from_deck).normalized(), db.get_item(AMMO), from_deck)
		await wait(0.4)
		check(hits.low > 0, "a round aimed from the deck at the chest of an enemy below hits it")
		high_bot.queue_free()
		low_bot.queue_free()
	await _camera(level, big)
	await _on_screen(level, big)
	await _free_level(level)


func _bot(level: Node3D, at: Vector3) -> Node3D:
	var bot: Node3D = load(BOT_SCENE).instantiate()
	bot.profile = load("res://data/bots/scav.tres")
	bot.ai_enabled = false
	level.add_child(bot)
	bot.global_position = at
	return bot


func _camera(level: Node3D, big: Node3D) -> void:
	section("The camera in a room (camera.json rooms)")
	var camera: Camera3D = level.get_node("Camera3D")
	var player: Node3D = level.get_node("Player")
	var plan: RefCounted = level.plan
	var past: float = camera_config.number("rooms", "past_walls", 1.5)
	var keep_share: float = camera_config.number("rooms", "keep_on_screen", 0.6)
	check(camera.view_bounds.is_valid(), "on a floor the camera is kept to the room (view_bounds)")
	var view: Rect2 = camera.ground_view(1.0)
	var north := -view.position.y
	var south := view.end.y
	check(north > south and south > 0.0, "the ground in view runs %.1f m north and %.1f m south (the far side longer), %.1f m across" % [north, south, view.size.x])
	check(absf(camera.screen_share(north, 1.0) - 1.0) < 0.01 and absf(camera.screen_share(-south, 1.0) + 1.0) < 0.01, "the view's edges are the screen's")
	# A big room: the view stops past_walls beyond its walls.
	var box: Rect2 = big.bounds()
	var centre := Vector3(box.get_center().x, 0.0, box.get_center().y)
	var far_north: Vector3 = level.room_view(big, centre + Vector3(0, 0, -40), camera)
	var far_south: Vector3 = level.room_view(big, centre + Vector3(0, 0, 40), camera)
	var far_east: Vector3 = level.room_view(big, centre + Vector3(40, 0, 0), camera)
	check(absf(far_north.z - north - (box.position.y - past)) < 0.01, "pushed north, the view's top edge stops %.1f m past the north wall" % past)
	check(absf(far_south.z + south - (box.end.y + past)) < 0.01, "pushed south, its bottom edge stops %.1f m past the south wall" % past)
	check(absf(far_east.x + view.end.x - (box.end.x + past)) < 0.01, "pushed east, its right edge stops %.1f m past the east wall" % past)
	var inside: Vector3 = level.room_view(big, centre + Vector3(1.0, 0, 0.5), camera)
	check(inside.is_equal_approx(centre + Vector3(1.0, 0, 0.5)), "inside the room, away from the walls, it follows as it is")
	# A small room: centred on screen, the far wall as high above the middle as the near one below.
	var small_id: int = plan.rooms.filter(func(room: Dictionary) -> bool: return room.shape == "1x1")[0].id
	var small: Node3D = level.rooms[small_id]
	var small_box: Rect2 = small.bounds().grow(past)
	var at_small: Vector3 = level.room_view(small, Vector3(small_box.get_center().x + 3.0, 0, small_box.get_center().y + 2.0), camera)
	var top_share: float = camera.screen_share(at_small.z - small_box.position.y, 1.0)
	var bottom_share: float = camera.screen_share(at_small.z - small_box.end.y, 1.0)
	check(is_equal_approx(at_small.x, small_box.get_center().x) and absf(top_share + bottom_share) < 0.01,
		"a 1x1 room is centred on screen (across; its walls %.2f and %.2f of the half height from the middle)" % [top_share, bottom_share])
	# You stay on screen near a wall: keep_on_screen.
	var by_wall := Vector3(box.get_center().x, 0.0, box.position.y + 0.5)
	var kept: Vector3 = level.clamp_view(by_wall, by_wall, camera)
	var share: float = camera.screen_share(by_wall.z * -1.0 + kept.z, 1.0)
	check(share <= keep_share + 0.01 and kept.z - north < box.position.y, "by the north wall you stay within %.0f%% of the way to the screen's top (%.2f) and the wall shows" % [keep_share * 100.0, share])
	# The lean toward the aim.
	var lean_share: float = camera_config.number("rooms", "lean_share", 0.25)
	var lean_cap: float = camera_config.number("rooms", "lean_cap", 3.0)
	player.set_physics_process(false)
	player.optic_blend = 0.0
	player.has_aim = true
	player.aim_point = player.global_position + Vector3(4.0, 0.0, 0.0)
	player._update_camera_view()
	var lean: Vector3 = camera.lean_offset
	check(lean.is_equal_approx(Vector3(4.0 * lean_share, 0.0, 0.0)), "the camera leans %.0f%% of the way toward the aim (%s)" % [lean_share * 100.0, lean])
	player.aim_point = player.global_position + Vector3(0.0, 0.0, -40.0)
	player._update_camera_view()
	check(is_equal_approx(camera.lean_offset.length(), lean_cap), "never more than %.1f m (%.2f)" % [lean_cap, camera.lean_offset.length()])
	player.has_aim = false
	player._update_camera_view()
	check(camera.lean_offset == Vector3.ZERO, "no aim, no lean")
	# A scope's lead goes on after the clamp.
	var at: Vector3 = player.global_position
	camera.lean_offset = Vector3.ZERO
	camera.focus_offset = Vector3(6.0, 0.0, 0.0)
	camera.snap()
	var led: Vector3 = level.clamp_view(at, at, camera, camera.zoom) + camera.focus_offset
	var expected: Vector3 = camera.keep_in_view(at, led, camera.zoom, level.keep_area()) + Vector3.UP * camera.focus_height + camera.global_basis.z * camera.distance * camera.zoom
	check(camera.global_position.distance_to(expected) < 0.05, "a scope's lead is added after the room's clamp, then you're kept on screen (%.2f m off)" % camera.global_position.distance_to(expected))
	camera.focus_offset = Vector3.ZERO
	player.set_physics_process(true)
	# Down a corridor: a pan from one room's view to the other's, never a jump.
	var corridor: Dictionary = level.builder.links.filter(func(link: Dictionary) -> bool: return (link.path as Array).size() > 2 or (link.path[0] as Vector3).distance_to(link.path[-1]) > 4.0)[0]
	var a: Node3D = level.rooms[int(corridor.rooms[0])]
	var b: Node3D = level.rooms[int(corridor.rooms[1])]
	var points: Array = corridor.path
	var start: Vector3 = points[0]
	var finish: Vector3 = points[-1]
	var into_a := (start - (points[1] as Vector3)).normalized()
	var into_b := (finish - (points[-2] as Vector3)).normalized()
	var walk: Array[Vector3] = [start + into_a * 1.5]
	walk.append_array(points)
	walk.append(finish + into_b * 1.5)
	var steps: Array[Vector3] = []
	for i in walk.size() - 1:
		var length := walk[i].distance_to(walk[i + 1])
		for j in int(ceil(length / 0.25)):
			steps.append(walk[i].lerp(walk[i + 1], j * 0.25 / length))
	steps.append(walk[-1])
	var biggest := 0.0
	var views: Array[Vector3] = []
	for point in steps:
		views.append(level.clamp_view(point, point, camera))
	for i in views.size() - 1:
		biggest = maxf(biggest, Vector2(views[i + 1].x - views[i].x, views[i + 1].z - views[i].z).length())
	var mid: Vector3 = corridor.at
	check(level.room_at(mid) == null and not level.walkway_at(mid).is_empty(), "the corridor's middle is in no room but on the walkway")
	check(is_equal_approx(float(level.walkway_at(start).t), 0.0) and is_equal_approx(float(level.walkway_at(finish).t), 1.0), "the walkway runs from room %d's doorway (0) to room %d's (1)" % [a.id(), b.id()])
	check(biggest < 1.0, "walking the corridor in 0.25 m steps from room %d to room %d the view pans: it never moves more than %.2f m a step" % [a.id(), b.id(), biggest])
	check(views[0].distance_to(level.clamp_view(steps[0], steps[0], camera)) < 0.001 and level.room_at(steps[0]) == a and level.room_at(steps[-1]) == b,
		"it starts in room %d's view and ends in room %d's" % [a.id(), b.id()])


## You stay on screen clear of the HUD (DESIGN.md §13.6, §13.9; E22c): walked into each corner of a big
## room at 16:9, 16:10 and 21:9 and HUD scale 75-150%, and there with a scope pulled out (zoom 1.7) leading
## the view each diagonal way (the most a lead goes: Player MAX_LEAD_SCREEN_SHARE), the player's feet,
## sides and head project inside keep_on_screen and off every fixed panel (Hud.panel_rects()).
func _on_screen(level: Node3D, big: Node3D) -> void:
	section("On screen, clear of the HUD (camera.json rooms keep_on_screen)")
	var camera: Camera3D = level.get_node("Camera3D")
	var player: Node3D = level.get_node("Player")
	var hud: Node = level.get_node("HUD")
	var settings := root.get_node("Settings")
	var keep: float = camera_config.number("rooms", "keep_on_screen", 0.6)
	var size_before := root.size
	var scale_before: float = settings.get_value("interface", "hud_scale")
	var box: Rect2 = big.bounds()
	var centre := Vector3(box.get_center().x, 0.0, box.get_center().y)
	var corners: Array[Vector3] = []
	for corner: Vector2 in [box.position, Vector2(box.end.x, box.position.y), Vector2(box.position.x, box.end.y), box.end]:
		corners.append(Vector3(corner.x + signf(box.get_center().x - corner.x) * 0.5, 0.0, corner.y + signf(box.get_center().y - corner.y) * 0.5))
	player.set_physics_process(false)
	camera.lean_offset = Vector3.ZERO
	for window: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1680, 1050), Vector2i(2560, 1080)]:
		root.size = window
		for hud_scale: float in [0.75, 1.0, 1.5]:
			settings.values.interface.hud_scale = hud_scale
			settings.applied.emit()
			await frames(3)
			var key := "%dx%d at %d%%" % [window.x, window.y, roundi(hud_scale * 100.0)]
			var misses: Array[String] = []
			camera.zoom = 1.0
			camera.focus_offset = Vector3.ZERO
			for corner in corners:  # Walked there at a run (6 m/s), every frame checked.
				_stand(player, centre)
				await physics_frame
				camera.snap()
				var steps := ceili(centre.distance_to(corner) / 0.2)
				for i in steps + 10:  # 0.2 m every two frames; checked once the camera has seen the body settled.
					_stand(player, centre.lerp(corner, minf(1.0, float(i + 1) / steps)))
					await physics_frame
					await process_frame
					await process_frame
					var miss := _off_area(camera, player, hud, keep)
					if miss != "":
						misses.append("walking to %s: %s" % [_flat_text(corner), miss])
						break
			camera.zoom = 1.7
			var half: Vector2 = camera.ground_half_extents(1.7) * 0.55
			for corner in corners:  # A scope's lead, each diagonal way.
				_stand(player, corner)
				await physics_frame
				for lead: Vector3 in [Vector3(half.x, 0, half.y), Vector3(-half.x, 0, half.y), Vector3(half.x, 0, -half.y), Vector3(-half.x, 0, -half.y)]:
					camera.focus_offset = lead
					camera.snap()
					await process_frame
					var miss := _off_area(camera, player, hud, keep)
					if miss != "":
						misses.append("scoped at %s leading %s: %s" % [_flat_text(corner), _flat_text(lead), miss])
			check(misses.is_empty(), "%s: in each corner of the room, walking there and scoped, you show inside %.0f%% of the screen and off the HUD's panels%s"
				% [key, keep * 100.0, "" if misses.is_empty() else ": " + "; ".join(misses.slice(0, 3))])
	camera.zoom = 1.0
	camera.focus_offset = Vector3.ZERO
	root.size = size_before
	settings.values.interface.hud_scale = scale_before
	settings.applied.emit()
	player.set_physics_process(true)
	await frames(2)


## Puts the player at `at` for the camera (its physics off: the spot may be in cover).
func _stand(player: Node3D, at: Vector3) -> void:
	player.global_position = at
	player.reset_physics_interpolation()


## Where the player's body shows off the kept area (inside `keep` of the screen and off the HUD's
## panels), or "".
func _off_area(camera: Camera3D, player: Node3D, hud: Node, keep: float) -> String:
	var screen: Vector2 = root.get_visible_rect().size
	var inner := Rect2(screen * (0.5 - keep / 2.0), screen * keep).grow(2.0)
	var feet: Vector3 = player.get_global_transform_interpolated().origin  # Where it's drawn.
	for point: Vector3 in [feet + Vector3(-0.4, 0, 0), feet + Vector3(0.4, 0, 0), feet + Vector3(0, 0, 0.4), feet + Vector3.UP * 1.8 + Vector3(0, 0, -0.4)]:
		var on_screen: Vector2 = camera.unproject_position(point)
		if not inner.has_point(on_screen):
			return "%s outside the middle %.0f%% (%s)" % [_flat_text(point), keep * 100.0, on_screen.round()]
		for panel: Rect2 in hud.panel_rects():
			if panel.has_point(on_screen):
				return "%s under a panel %s (%s)" % [_flat_text(point), panel, on_screen.round()]
	return ""


func _flat_text(at: Vector3) -> String:
	return "(%.1f, %.1f)" % [at.x, at.z]


## The practice yard (a fixed map): the camera follows freely, no lean.
func _free_follow() -> void:
	section("A fixed map")
	gs.raid = {"map": "test_yard"}
	var level: Node3D = load(YARD).instantiate()
	root.add_child(level)
	await frames(3)
	var camera: Node = level.get_viewport().get_camera_3d()
	check(camera != null and not camera.view_bounds.is_valid() and camera.lean_offset == Vector3.ZERO, "on the practice yard the camera follows freely: no room bounds, no lean")
	await _free_level(level)


# --- Maps and teleporters -------------------------------------------------------------------------------

func _maps_and_teleporters() -> void:
	section("The maps as you go in")
	var run_seed := _seed_where(4, func(plan: RefCounted) -> bool:
		return _calm_pad_room(plan) >= 0 and _fight_pad_room(plan) >= 0 and not plan.of_type("secret").is_empty() and not plan.of_type("challenge").is_empty())
	var made := await _build_level(run_seed, 4)
	var level: Node3D = made.level
	var plan: RefCounted = level.plan
	var player: Node3D = level.get_node("Player")
	print("  seed %d floor 4" % run_seed)
	await wait(0.5)
	var start: Node3D = level.rooms[plan.start]
	check(start.visited and level.room_at(player.global_position) == start, "you start in the Start room: it's the room you're in")
	var next_id := _next_room(plan)
	check(plan.neighbours(plan.start).all(func(id: int) -> bool: return level.rooms[id].known or (plan.rooms[id].type == "secret" and not level.rooms[id].seen)),
		"the rooms with a door to the Start room are known on the maps")
	var far: Array = level.rooms.filter(func(room: Node) -> bool: return int(plan.rooms[room.id()].distance) >= 3)
	check(far.all(func(room: Node) -> bool: return not room.known and not room.seen) and far.all(func(room: Node) -> bool: return not room in level.minimap.shown_rooms()),
		"rooms further off are not (and not on the minimap)")
	await _put(level, plan.room_centre(next_id))
	var next: Node3D = level.rooms[next_id]
	check(next.visited and level.room_at(player.global_position) == next, "walking into room %d: it's the room you're in" % next_id)
	var beyond: Array = plan.neighbours(next_id).map(func(id: int) -> Node: return level.rooms[id])
	check(beyond.all(func(room: Node) -> bool: return room.known or (room.type() == "secret" and not room.seen)), "its neighbours are known now")
	var unseen: Array = beyond.filter(func(room: Node) -> bool: return room.known and not room.seen)
	var outlined := func(room: Node) -> bool:
		return room in level.minimap.shown_rooms() and not room in level.minimap.seen_rooms() and room.extracts.all(func(zone: Node) -> bool: return not zone.found)
	check(not unseen.is_empty() and unseen.all(outlined), "a known room shows as its outline and icon, not what's in it: its extracts aren't found (%s)"
		% [unseen.map(func(room: Node) -> int: return room.id())])
	# A Secret room stays off the maps next door until it's found.
	var secret: Node3D = level.rooms[plan.of_type("secret")[0].id]
	var by_secret: int = plan.neighbours(secret.id())[0]
	level._on_room_entered(level.rooms[by_secret])
	check(not secret.known, "a Secret room isn't known from the room next to it")
	secret.reveal()
	check(secret.known and secret in level.minimap.shown_rooms(), "once found it's on the maps")
	await _map(level)
	await _tab(level)
	await _teleporters(level)
	await _hud(level)
	await _free_level(level)


func _map(level: Node3D) -> void:
	section("The full map")
	level.toggle_map()
	await frames(3)
	var overlay: Node = level.get_node_or_null("MapOverlay")
	if not check(overlay != null and overlay.map.size.x > 100.0, "M opens the full map"):
		return
	var map: Control = overlay.map
	var limits: Vector2 = overlay.zoom_limits()
	var rect: Rect2 = map._floor_rect()
	check(is_equal_approx(map.zoom, overlay.open_zoom()) and map.centre.distance_to(rect.get_center()) < 0.01,
		"it opens at %.1f times the whole floor, which fits, centred" % map.zoom)
	var middle: Vector2 = map.size / 2.0
	var ground: Vector2 = map.to_ground(middle)
	map.zoom_by(2.0, limits)
	check(is_equal_approx(map.zoom, 2.0) and map.to_ground(middle).distance_to(ground) < 0.01, "zooming in keeps the ground in the middle where it was")
	map.zoom = limits.y / 1.25  # In enough that the floor overflows the view both ways: nothing holds it in.
	map.centre = rect.get_center()
	var pivot: Vector2 = middle + Vector2(60.0, -40.0)
	var under: Vector2 = map.to_ground(pivot)
	map.zoom_by(1.25, limits, pivot)
	var overflows: bool = rect.size.x * map._scale() > map.size.x and rect.size.y * map._scale() > map.size.y
	check(overflows and map.to_ground(pivot).distance_to(under) < 0.01, "the wheel zooms about the mouse: the ground under it stays (%.3f m)" % map.to_ground(pivot).distance_to(under))
	map.zoom_by(1000.0, limits)
	var most: float = map.zoom
	map.zoom_by(0.0001, limits)
	check(is_equal_approx(most, limits.y) and is_equal_approx(map.zoom, limits.x), "zoom stays within floors.json map zoom %s" % [limits])
	map.zoom = 3.0
	map.centre = rect.get_center()
	var before: Vector2 = map.centre
	map.pan_by(Vector2(30.0, -20.0))
	check(map.centre.distance_to(before - Vector2(30.0, -20.0) / map._scale()) < 0.001, "dragging pans: the floor moves with the mouse")
	map.pan_by(Vector2(-100000.0, 0.0))
	check(absf(map.to_canvas(Vector2(rect.end.x, 0.0)).x - map.size.x) < 0.5, "it pans no further than the floor's edge")
	map.recentre()
	var you: Vector2 = map.to_canvas(Vector2(level.get_node("Player").global_position.x, level.get_node("Player").global_position.z))
	check(Rect2(Vector2.ZERO, map.size).has_point(you), "recentring brings you back into view")
	# By input.
	map.zoom = 1.0
	map.recentre()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = map.get_global_rect().get_center()
	overlay._unhandled_input(wheel)
	check(is_equal_approx(map.zoom, overlay._step()), "the wheel zooms in a step (%.2f)" % map.zoom)
	var plus := InputEventKey.new()
	plus.keycode = KEY_EQUAL
	plus.pressed = true
	overlay._unhandled_input(plus)
	check(is_equal_approx(map.zoom, overlay._step() * overlay._step()), "so does +")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_M
	key.pressed = true
	root.push_input(key)
	await frames(2)
	check(level.get_node_or_null("MapOverlay") == null, "M again closes it")
	var up := key.duplicate()
	up.pressed = false
	root.push_input(up)
	await frames(1)


func _tab(level: Node3D) -> void:
	section("Tab: tap for the inventory, hold for the map")
	var inventory: Node = level.get_node("InventoryLayer")
	var hold: float = config.map_config().tab_hold
	var tab := InputEventKey.new()
	tab.physical_keycode = KEY_TAB
	tab.pressed = true
	var release := tab.duplicate()
	release.pressed = false
	root.push_input(tab)
	await wait(hold * 0.4)
	check(not inventory.is_open() and level.get_node_or_null("MapOverlay") == null, "pressing Tab opens nothing yet")
	root.push_input(release)
	await frames(2)
	check(inventory.is_open() and level.get_node_or_null("MapOverlay") == null, "a tap opens the inventory when it's let go")
	inventory.close()
	await frames(2)
	root.push_input(tab)
	await wait(hold + 0.2)
	var overlay: Node = level.get_node_or_null("MapOverlay")
	check(overlay != null and overlay.held and not inventory.is_open(), "held past %.2f s it shows the full map" % hold)
	root.push_input(release)
	await frames(2)
	check(level.get_node_or_null("MapOverlay") == null and not inventory.is_open(), "let go, the map goes (and no inventory)")


func _teleporters(level: Node3D) -> void:
	section("Teleporters")
	var plan: RefCounted = level.plan
	var player: Node3D = level.get_node("Player")
	var pads: Array = level.teleporters
	var planned: Array = plan.rooms.filter(func(room: Dictionary) -> bool: return room.teleporter)
	check(pads.size() == planned.size() and pads.all(func(pad: Node) -> bool: return plan.rooms[pad.room_id].teleporter), "a pad in each of the %d rooms the plan gives one" % planned.size())
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	var blocked: Array[int] = []
	for pad: Node3D in pads:
		var room: Node3D = level.rooms[pad.room_id]
		var probe := PhysicsShapeQueryParameters3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.45
		probe.shape = sphere
		probe.transform = Transform3D(Basis.IDENTITY, pad.arrival_point() + Vector3.UP * 0.9)
		probe.collision_mask = 1
		var solid := space.intersect_shape(probe, 8).filter(func(hit: Dictionary) -> bool: return hit.collider is StaticBody3D)
		if not room.contains(pad.global_position, 0.5) or not solid.is_empty() or not _path(level, plan.room_centre(plan.start), pad.arrival_point()):
			blocked.append(pad.room_id)
	check(blocked.is_empty(), "every pad stands in its room on clear floor you can walk to (not: %s)" % [blocked])
	var start_pad: Node3D = level.rooms[plan.start].teleporter
	check(start_pad != null and start_pad.active, "the Start room's pad is active from the start")
	var calm_id := _calm_pad_room(plan)
	var fight_id := _fight_pad_room(plan)
	var calm_pad: Node3D = level.rooms[calm_id].teleporter
	var fight_pad: Node3D = level.rooms[fight_id].teleporter
	var fight: Node3D = level.rooms[fight_id]
	check(not calm_pad.active and not fight_pad.active, "pads elsewhere wait to be activated")
	check(level.travel_block(calm_pad).begins_with("That teleporter isn't active"), "travel to one not active is refused: %s" % level.travel_block(calm_pad))
	await _put(level, plan.room_centre(calm_id))
	check(calm_pad.active, "the pad of a room with no fight (%s) activates as you come in" % plan.rooms[calm_id].type)
	check(level.travel_block(calm_pad) == "You're already in that room", "you can't travel to the room you're in")
	check(level.travel_block(start_pad) == "", "with no enemy alive for you, you can travel (though rooms you've never been in have theirs)")
	# Someone hunting you.
	var other: Array = level.get_tree().get_nodes_in_group("bots").filter(func(bot: Node) -> bool: return not bot.is_dead and not level.rooms[calm_id].contains(bot.global_position))
	var hunter: Node = other[0]
	hunter.ai_enabled = true
	hunter.target = player
	hunter.state = bot_script.State.COMBAT
	check(level.travel_block(start_pad) == "Something is hunting you", "not while an enemy is hunting you")
	hunter.ai_enabled = false
	hunter.target = null
	hunter.state = bot_script.State.IDLE
	var hostile_spot: Vector3 = hunter.global_position
	hunter.global_position = plan.room_centre(calm_id) + Vector3(2.0, 0.1, 2.0)
	check(level.travel_block(start_pad) == "Enemies in this room: clear it first", "not while an enemy stands in your room")
	hunter.global_position = hostile_spot
	var challenge_room: Node = level.rooms[plan.of_type("challenge")[0].id]
	challenge_room.challenge.active = true
	check(level.travel_block(start_pad) == "The challenge is on", "not while a challenge's wave is on")
	challenge_room.challenge.active = false
	# The Combat room's pad: once its enemies are dead.
	await _put(level, plan.room_centre(fight_id))
	check(not fight_pad.active and not fight.enemies_alive().is_empty(), "a Combat room's pad stays dark while its enemies live")
	check(level.travel_block(start_pad) == "Enemies in this room: clear it first", "and you can't travel out of it: %s" % level.travel_block(start_pad))
	for bot in fight.enemies_alive():
		bot.die()
	await wait(0.5)
	check(fight.cleared and fight_pad.active, "its enemies dead, the room is cleared and its pad activates")
	# From the map: pick, then travel.
	level.toggle_map()
	await frames(3)
	var overlay: Node = level.get_node("MapOverlay")
	var map: Control = overlay.map
	var active: Array = pads.filter(func(pad: Node) -> bool: return pad.active)
	check(map.shown_teleporters().size() == active.size() and [start_pad, calm_pad, fight_pad].all(func(pad: Node) -> bool: return pad in map.shown_teleporters()),
		"the map shows the %d active pads, and only them" % active.size())
	overlay.click(map.to_canvas(Vector2(calm_pad.global_position.x, calm_pad.global_position.z)))
	check(map.picked == calm_pad, "clicking a pad's ring picks it")
	var hostile: Node3D = _bot(level, plan.room_centre(fight_id) + Vector3(1.5, 0.1, -1.5))
	await frames(2)
	overlay.travel()
	check(overlay.refusal == "Enemies in this room: clear it first" and is_instance_valid(overlay) and not overlay.is_queued_for_deletion()
		and (overlay.get_node("Status") as Label).text.begins_with("CAN'T TRAVEL"), "refused, the map says why: %s" % overlay.refusal)
	hostile.die()
	await frames(2)
	overlay.click(map.to_canvas(Vector2(calm_pad.global_position.x, calm_pad.global_position.z)))
	check(overlay.is_queued_for_deletion() and level.get_node_or_null("TravelFade") != null, "clicking it again travels: the map closes and the screen fades")
	await wait(float(config.teleporters().fade_seconds) * 2.0 + 0.3)
	var off: float = Vector2(player.global_position.x - calm_pad.global_position.x, player.global_position.z - calm_pad.global_position.z).length()
	check(off < 1.2 and level.room_at(player.global_position) == level.rooms[calm_id] and level.get_node_or_null("TravelFade") == null,
		"you arrive on the pad (%.2f m from its middle) and the fade is gone" % off)
	var camera: Camera3D = level.get_node("Camera3D")
	var under: Vector3 = camera.global_position - camera.global_basis.z * camera.get("distance") * camera.get("zoom")
	check(level.rooms[calm_id].contains(Vector3(under.x, 0.0, under.z)), "the camera is there with you, not panning across the floor")


func _hud(level: Node3D) -> void:
	section("The HUD on a floor")
	var hud: Node = level.get_node("HUD")
	var settings := root.get_node("Settings")
	var before: float = settings.get_value("interface", "hud_scale")
	for hud_scale: float in [1.0, 1.5]:
		settings.values.interface.hud_scale = hud_scale
		settings.applied.emit()
		await frames(4)
		var parts: Dictionary = hud.layout_parts()
		var screen: Rect2 = root.get_visible_rect()
		var shown := {}
		for name: String in ["Minimap", "TopRight", "Compass", "BottomLeft", "BottomRight", "RelicBar"]:
			if parts.has(name) and (parts[name] as Control).is_visible_in_tree():
				var xform := (parts[name] as Control).get_global_transform()
				shown[name] = Rect2(xform.origin, (parts[name] as Control).size * xform.get_scale())
		var label := "HUD scale %d%%" % roundi(hud_scale * 100.0)
		if not check(shown.has("Minimap") and shown.has("TopRight"), "%s: the minimap and the floor's panel show" % label):
			continue
		var minimap: Rect2 = shown.Minimap
		var panel: Rect2 = shown.TopRight
		check(screen.end.x - minimap.end.x < 40.0 and minimap.position.y < 40.0, "%s: the minimap is in the top right corner %s" % [label, minimap])
		check(panel.position.x < 40.0 and panel.position.y < 40.0, "%s: the floor's panel is in the top left %s" % [label, panel])
		var clashes: Array[String] = []
		var outside: Array[String] = []
		var middle := Rect2(screen.position + screen.size / 3.0, screen.size / 3.0)
		var names: Array = shown.keys()
		for i in names.size():
			var rect: Rect2 = shown[names[i]]
			if not screen.grow(-4.0).encloses(rect) or rect.intersects(middle):
				outside.append(names[i])
			for j in range(i + 1, names.size()):
				if rect.intersects(shown[names[j]]):
					clashes.append("%s / %s" % [names[i], names[j]])
		check(outside.is_empty() and clashes.is_empty(), "%s: all inside the screen, off its middle third, none over another (%s %s)" % [label, outside, clashes])
	settings.values.interface.hud_scale = before
	settings.applied.emit()
	await frames(2)


# --- Helpers --------------------------------------------------------------------------------------------

## The room by the Start room the maps check walks into: one with no teleporter if there is one.
func _next_room(plan: RefCounted) -> int:
	var next: Array = plan.neighbours(plan.start).filter(func(id: int) -> bool: return plan.rooms[id].type != "secret")
	var plain: Array = next.filter(func(id: int) -> bool: return not plan.rooms[id].teleporter)
	return plain[0] if not plain.is_empty() else next[0]


## A room with a teleporter, no enemies and not the Start room (nor the one walked into first), or -1.
func _calm_pad_room(plan: RefCounted) -> int:
	for room: Dictionary in plan.rooms:
		if room.teleporter and not room.type in ["start", "combat"] and int(room.enemies) + int(room.guards) == 0 and room.id != _next_room(plan):
			return room.id
	return -1


## A Combat room with a teleporter and enemies (not the one walked into first), or -1.
func _fight_pad_room(plan: RefCounted) -> int:
	for room: Dictionary in plan.rooms:
		if room.teleporter and room.type == "combat" and int(room.enemies) > 0 and room.id != _next_room(plan):
			return room.id
	return -1

## The first run seed from 1 whose floor `floor_number` meets `wanted` (a fixed seed's layout moves whenever
## the generator's tables do).
func _seed_where(floor_number: int, wanted: Callable) -> int:
	for run_seed in range(1, 400):
		if wanted.call(generator.plan(run_seed, floor_number)):
			return run_seed
	check(false, "a seed with what the check needs on floor %d" % floor_number)
	return 1


## A floor built into a level: {"level", "usec"}, every room's enemies spawned and none thinking.
func _build_level(run_seed: int, floor_number: int) -> Dictionary:
	gs.raid = {"seed": run_seed, "floor": floor_number, "floor_side": "pmc"}
	var started := Time.get_ticks_usec()
	var level: Node3D = load(SCENE).instantiate()
	root.add_child(level)
	var usec := Time.get_ticks_usec() - started
	for room in level.rooms:
		room.wake()
	for bot in level.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false
	var map := level.get_world_3d().navigation_map
	var arrival: Vector3 = level.plan.cell_centre(level.plan.rooms[1].origin)
	for i in 600:  # Until the navigation map has the baked floor (its sync runs on a thread: slower on a busy machine).
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point(map, arrival).distance_to(arrival) < 1.0 \
				and NavigationServer3D.map_get_closest_point_owner(map, arrival) == level.get_node("Navigation").get_rid():  # This floor's mesh, not the last one's.
			break
	return {"level": level, "usec": usec}


func _free_level(level: Node) -> void:
	root.get_node("Projectiles").clear()
	level.queue_free()
	await process_frame
	await process_frame


## Puts the player at `at` (on the floor) and lets the rooms notice.
func _put(level: Node3D, at: Vector3) -> void:
	var player: Node3D = level.get_node("Player")
	player.global_position = at + Vector3.UP * 0.1
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	await wait(0.5)


## True if the navigation mesh has a path from `from` to `to` that ends there.
func _path(level: Node3D, from: Vector3, to: Vector3) -> bool:
	var map := level.get_world_3d().navigation_map
	var start := NavigationServer3D.map_get_closest_point(map, from)
	var end := NavigationServer3D.map_get_closest_point(map, to)
	if start.distance_to(from) > 0.8 or end.distance_to(to) > 0.8:
		return false
	var path := NavigationServer3D.map_get_path(map, start, end, true)
	return not path.is_empty() and path[path.size() - 1].distance_to(end) < 0.3
