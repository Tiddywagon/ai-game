extends "res://tests/test_base.gd"
## The camera with no fog of war (DESIGN.md §13.6; plan E20). On a built floor of every theme and on the
## fixed maps, the player, an enemy and a live round stand just north of walls of every kind (room walls,
## corridor walls, doors, tall cover, a room's corner, a Secret room's cracked wall, tall props and
## landmarks), with the camera as it follows and pulled out through a scope: the camera sees each, or
## what stands in the way is cut away round the player (the
## cutaway's rule, Cutaway.cut_at(), on every mesh the camera's line to the body crosses), or its
## silhouette shows through (ActorSilhouette), or it draws over walls (rounds). The fog pass is gone and
## an enemy behind you and out of the old view is drawn. camera.json is sound, and the camera's work a
## frame fits its budget.

const FLOOR := "res://maps/floor.tscn"
const BOT_SCENE := "res://scenes/actors/bot.tscn"
const MAPS := [["test_yard", "res://maps/test_level.tscn"], ["factory", "res://maps/factory.tscn"]]
## A floor of each theme (floors.json tiers): floor number and seed.
const FLOORS := [[1, 3], [3, 5], [5, 7], [7, 4], [9, 6], [11, 2]]
## Heights on the body's axis checked (m above the feet).
const BODY := [0.3, 0.8, 1.3, 1.75]
## How far north of an occluder's north face the actor stands (the body's radius and a little).
const GAP := 0.4

var cutaway: GDScript
var camera_config: GDScript
var silhouette_script: GDScript
var tall_from := 1.35
## Per kind of occluder: cases checked.
var kinds := {}
var player_fails: Array[String] = []
var enemy_fails: Array[String] = []
var round_fails: Array[String] = []
var _meshes: Array = []


func run() -> void:
	fresh_profile(0)
	cutaway = load("res://scripts/camera/cutaway.gd")
	camera_config = load("res://scripts/camera/camera_config.gd")
	silhouette_script = load("res://scripts/camera/actor_silhouette.gd")
	tall_from = camera_config.number("cutaway", "tall_from", 1.35)
	_config()
	section("Nothing that matters is hidden: every theme's floor and the fixed maps")
	for entry: Array in FLOORS:
		await _floor(int(entry[0]), int(entry[1]))
	for entry: Array in MAPS:
		await _map(str(entry[0]), str(entry[1]))
	check(player_fails.is_empty(), "the player is never hidden by a tall occluder: whatever stands between the camera and the body is cut away round it (%s)" % [player_fails.slice(0, 4)])
	check(enemy_fails.is_empty(), "an enemy hidden by a wall shows its silhouette in its colour (%s)" % [enemy_fails.slice(0, 4)])
	check(round_fails.is_empty(), "a live round behind a wall draws over it (%s)" % [round_fails.slice(0, 4)])
	var needed := ["room wall", "corridor wall", "door", "tall cover", "corner", "cracked wall", "tree line", "landmark"]
	check(needed.all(func(kind: String) -> bool: return int(kinds.get(kind, 0)) > 0), "every kind of occluder was tried: %s" % [kinds])
	await _no_fog()
	await _no_build_up()
	await _budget()


func _config() -> void:
	section("camera.json")
	check(camera_config.problems().is_empty(), "camera.json is sound: %s" % [camera_config.problems()])
	var broken: Dictionary = camera_config.data().duplicate(true)
	broken.cutaway.radius = 0.8
	broken.cutaway.stub_height = 1.0
	broken.cutaway.depth_ramp = 0.6
	broken.projectiles.behind = 0.0
	var found: Array = camera_config.problems_of(broken)
	check(found.size() >= 4, "a broken copy is caught (a cutaway too small for the body, a stub that hides the feet, a depth ramp past the body, hidden rounds): %s" % [found])
	var player_color: Color = camera_config.silhouette_color("player")
	var hostile: Color = camera_config.silhouette_color("hostile")
	check(player_color != hostile and camera_config.silhouette_color("boss") != camera_config.silhouette_color("neutral"), "silhouettes have a colour for the player, hostiles, bosses and neutrals")


# --- Levels ---------------------------------------------------------------------------------------

func _floor(floor_number: int, run_seed: int) -> void:
	gs.raid = {"seed": run_seed, "floor": floor_number, "floor_side": "pmc"}
	var level: Node3D = load(FLOOR).instantiate()
	root.add_child(level)
	await frames(2)
	var theme := str(level.plan.theme)
	_calm(level)
	_collect(level)
	var outer := RegEx.create_from_string("^Wall\\d+_")
	var walls := level.find_children("Wall*", "CoverBox", true, false).filter(func(wall: Node) -> bool: return outer.search(str(wall.name)) != null)
	var cut_walls := walls.filter(func(wall: Node) -> bool: return _is_cutaway(_mesh_of(wall)))
	check(not walls.is_empty() and cut_walls.size() == walls.size(), "%s: every room wall draws with the cutaway (%d) %s" % [theme, walls.size(), walls.filter(func(wall: Node) -> bool: return not _is_cutaway(_mesh_of(wall))).map(func(wall: Node) -> String: return "%s %s %s" % [wall.get_path(), wall.size, wall.global_position]).slice(0, 3)])
	var low: Array = level.find_children("*", "CoverBox", true, false).filter(func(box: Node) -> bool: return box.global_position.y + box.size.y / 2.0 <= 1.3)
	check(low.all(func(box: Node) -> bool: return not _is_cutaway(_mesh_of(box))), "%s: low cover is never cut (%d boxes)" % [theme, low.size()])
	for case in _floor_cases(level):
		await _try(level, theme, case)
	await _free(level)


func _map(map_id: String, path: String) -> void:
	gs.raid = {"map": map_id, "seed": 4}
	var level: Node3D = load(path).instantiate()
	root.add_child(level)
	await frames(2)
	_calm(level)
	_collect(level)
	var cases: Array = []
	var boxes := level.find_children("*", "CoverBox", true, false).filter(_is_tall_east_west)
	for box: Node in boxes.slice(0, 14):
		cases.append({"kind": "room wall" if box.size.y >= 2.5 else "tall cover", "box": box})
	for mesh: MeshInstance3D in _landmarks(level).slice(0, 6):
		cases.append({"kind": "landmark", "mesh": mesh})
	for case in cases:
		await _try(level, map_id, case)
	await _free(level)


## The cutaway's copies go with the floor whose materials they copy: the same floor built again and
## again keeps no more of them, and leaves no more objects behind (the cache once held every floor's
## materials and their copies, about 90 objects and 0.3 MB a floor, for good).
func _no_build_up() -> void:
	section("Nothing builds up floor after floor")
	var kept: Array[int] = []
	var objects: Array[int] = []
	for i in 3:
		gs.raid = {"seed": 3, "floor": 1, "floor_side": "pmc"}
		var level: Node3D = load(FLOOR).instantiate()
		root.add_child(level)
		await frames(2)
		_calm(level)
		await _free(level)
		kept.append(cutaway.kept())
		objects.append(int(Performance.get_monitor(Performance.OBJECT_COUNT)))
	print("    cutaway copies kept %s, objects %s" % [kept, objects])
	check(kept[2] == kept[1], "the same floor built again keeps no more cutaway copies (%s after each build)" % [kept])
	check(objects[2] - objects[1] < 30, "and leaves no more objects behind: %d more after the third build than the second (%s)" % [objects[2] - objects[1], objects])


## The reference for the frame budget: the least a frame's look at an actor costs.
func _reference_look(silhouette: Node, camera: Camera3D) -> void:
	var actor: Node3D = silhouette.actor
	if actor == null or not is_instance_valid(actor):
		return
	var _alive: bool = not actor.is_dead
	var _far: float = actor.global_position.distance_squared_to(camera.global_position)
	var _player: bool = actor.is_in_group(&"player")


func _free(level: Node) -> void:
	root.get_node("Projectiles").clear()
	level.queue_free()
	await frames(3)


func _calm(level: Node) -> void:
	for bot in level.get_tree().get_nodes_in_group("bots"):
		bot.ai_enabled = false


## A floor's cases: south room walls (the room is north of them), the south walls of corridors that run
## east to west, doors in north to south passages, tall cover, a room's south-east corner, the cracked
## wall and the tree line on an outdoor theme.
func _floor_cases(level: Node) -> Array:
	var cases: Array = []
	var walls := level.find_children("Wall*", "CoverBox", true, false)
	for wall: Node in walls.filter(func(each: Node) -> bool: return "_S_" in str(each.name)).slice(0, 4):
		cases.append({"kind": "tree line" if bool(level.builder._look.get("outdoor", false)) else "room wall", "box": wall})
	for wall: Node in level.find_children("CorridorWall*_1", "CoverBox", true, false).filter(func(each: Node) -> bool: return each.size.x > each.size.z).slice(0, 2):
		cases.append({"kind": "corridor wall", "box": wall})
	for door: Node in level.get_tree().get_nodes_in_group("doors"):
		if absf(door.global_basis.x.x) > 0.9 and cases.filter(func(each: Dictionary) -> bool: return each.kind == "door").size() < 2:
			cases.append({"kind": "door", "door": door})
	var tall := level.find_children("*", "CoverBox", true, false).filter(_is_tall_cover)
	for box: Node in tall.slice(0, 3):
		cases.append({"kind": "tall cover", "box": box})
	for room: Node in level.rooms.slice(0, 2):
		cases.append({"kind": "corner", "room": room})
	for wall: Node in level.get_tree().get_nodes_in_group("secret_walls"):
		if wall.size.x > wall.size.z:
			cases.append({"kind": "cracked wall", "box": wall})
	return cases


func _is_tall_cover(box: Node) -> bool:
	var name := str(box.name)
	return not name.begins_with("Wall") and not name.begins_with("Corridor") and not box.is_in_group("secret_walls") \
		and box.global_position.y + box.size.y / 2.0 > tall_from and box.size.x >= 0.8


func _is_tall_east_west(box: Node) -> bool:
	return box.is_visible_in_tree() and box.global_position.y + box.size.y / 2.0 > tall_from and box.size.x >= 1.0 and box.size.x >= box.size.z


func _reads_screen(mesh: MeshInstance3D) -> bool:
	return mesh.material_override is ShaderMaterial and "screen_texture" in (mesh.material_override as ShaderMaterial).shader.code


## Tall meshes on a fixed map that aren't cover (the factory's smokestack, crane, water tank).
func _landmarks(level: Node) -> Array:
	var node := level.get_node_or_null("Landmarks")
	if node == null:
		return []
	return node.find_children("*", "MeshInstance3D", true, false).filter(func(mesh: MeshInstance3D) -> bool: return cutaway.is_tall(mesh))


# --- One case ---------------------------------------------------------------------------------------

## Where an actor stands just north of the case's occluder, clear of anything solid (null if nowhere).
func _spot(level: Node, case: Dictionary) -> Variant:
	var tries: Array[Vector3] = []
	if case.has("box"):
		var box: Node3D = case.box
		var north: float = box.global_position.z - box.size.z / 2.0 - GAP
		for along in [0.0, -1.0, 1.0, -2.0, 2.0, -3.0, 3.0]:
			if absf(along) < box.size.x / 2.0:
				tries.append(Vector3(box.global_position.x + along, 0, north))
	elif case.has("door"):
		var door: Node3D = case.door
		tries.append(door.global_position + Vector3(0, 0, -0.1 - GAP))
	elif case.has("room"):
		var room: Node = case.room
		var centre: Vector3 = level.plan.cell_centre(room.room.cells[0])
		var inner: float = room.half_inside
		var cells: Array = room.room.cells
		if not cells.has(Vector2i(room.room.cells[0]) + Vector2i(1, 0)) and not cells.has(Vector2i(room.room.cells[0]) + Vector2i(0, 1)):
			tries.append(centre + Vector3(inner - GAP, 0, inner - GAP))
	elif case.has("mesh"):
		var box: AABB = (case.mesh as MeshInstance3D).global_transform * (case.mesh as MeshInstance3D).get_aabb()
		for along in [0.0, -1.5, 1.5, -3.0, 3.0]:
			tries.append(Vector3(box.get_center().x + along, 0, box.position.z - GAP))
	for at in tries:
		if _clear(level, at):
			return at
	return null


## True if a standing body fits at `at` (nothing solid there).
func _clear(level: Node, at: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.7
	query.shape = capsule
	query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.95)
	query.collision_mask = 1
	return level.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _try(level: Node, place: String, case: Dictionary) -> void:
	var at: Variant = _spot(level, case)
	if at == null:
		return
	var label := "%s %s at %s" % [place, case.kind, _round(at)]
	kinds[case.kind] = int(kinds.get(case.kind, 0)) + 1
	var player: Node3D = level.get_node("Player")
	var camera: Camera3D = level.get_viewport().get_camera_3d()
	# The player: whatever tall stands between the camera and the body is cut away round it.
	player.global_position = at
	player.reset_physics_interpolation()
	_snap(camera, at)
	for height: float in BODY:
		var verdict := _seen(camera, at, at + Vector3.UP * height, player, true)
		if verdict != "":
			player_fails.append("%s: %s" % [label, verdict])
			break
	# The same through a scope: pulled out 1.6x and led 5 m toward the aim point, so the player is off
	# the screen's middle (the cutaway is measured at the player, not the screen).
	_snap(camera, at, 1.6, Vector3(3.0, 0, -5.0))
	for height: float in BODY:
		var verdict := _seen(camera, at, at + Vector3.UP * height, player, true)
		if verdict != "":
			player_fails.append("%s through a scope: %s" % [label, verdict])
			break
	_snap(camera, at)
	# An enemy there, with the player off to the side (out of the cutaway's reach).
	var away: Vector3 = at + Vector3(-7.0, 0, 2.5)
	player.global_position = away
	player.reset_physics_interpolation()
	_snap(camera, away)
	var bot: Node3D = load(BOT_SCENE).instantiate()
	bot.profile = load("res://data/bots/scav.tres")
	bot.ai_enabled = false
	level.add_child(bot)
	bot.global_position = at
	await frames(2)
	var hidden := false
	for height: float in BODY:
		hidden = hidden or _seen(camera, away, at + Vector3.UP * height, bot, false) != ""
	var silhouette: Node = bot.silhouette
	if hidden and (silhouette == null or not silhouette.is_visible_in_tree() or silhouette.kind != "hostile"
			or (silhouette.material_override as ShaderMaterial).shader != load("res://assets/shaders/silhouette.gdshader")
			or not "depth_test_disabled" in (silhouette.material_override as ShaderMaterial).shader.code):
		enemy_fails.append(label)
	if not bot.is_visible_in_tree() or not (bot.get_node("Body/Capsule") as Node3D).is_visible_in_tree():
		enemy_fails.append("%s: not drawn" % label)
	bot.free()
	# A live round flying east just north of the occluder, at chest height.
	var projectiles: Node = root.get_node("Projectiles")
	var origin: Vector3 = at + Vector3(-1.0, 1.3, 0)
	var shot: RefCounted = projectiles.fire(player, origin, Vector3.RIGHT, db.get_item("ammo_545_ps"), origin, null, 0.0, false)
	var behind := _seen(camera, away, shot.position, null, false) != ""
	if projectiles.live_count() < 1 or (behind and not _rounds_over_walls(projectiles)):
		round_fails.append(label)
	projectiles.clear()


## Puts `camera` where it settles following feet at `at` (TopDownCamera's goal, no smoothing), pulled
## out `zoom` times and led by `lead` (a scope).
func _snap(camera: Camera3D, at: Vector3, zoom := 1.0, lead := Vector3.ZERO) -> void:
	camera.global_position = at + Vector3.UP * camera.focus_height + lead + camera.global_basis.z * camera.distance * zoom


## "" if `point` is seen from `camera` (with the cutaway round feet at `focus` when `cut`), else what
## hides it. Every opaque mesh whose box the line crosses counts, except `own`'s.
func _seen(camera: Camera3D, focus: Vector3, point: Vector3, own: Node, cut: bool) -> String:
	var from := camera.global_position
	for entry: Dictionary in _meshes:
		var mesh: MeshInstance3D = entry.mesh
		if own and own.is_ancestor_of(mesh):
			continue
		if not (entry.box as AABB).intersects_segment(from, point) or not mesh.is_visible_in_tree():
			continue
		# Exactly, in the mesh's own space (a box's own box is the box; a rotated one's world box isn't).
		var to_local: Transform3D = mesh.global_transform.affine_inverse()
		var local_box := mesh.get_aabb()
		var hit_local: Variant = local_box.intersects_segment(to_local * from, to_local * point)
		if hit_local == null:
			continue
		var hit: Vector3 = mesh.global_transform * (hit_local as Vector3)
		var back_local: Variant = local_box.intersects_segment(to_local * point, to_local * from)
		var back: Vector3 = mesh.global_transform * (back_local as Vector3) if back_local != null else point
		# A box's surface is where the line enters it; anything rounder is somewhere inside its box.
		var mid: Vector3 = hit if mesh.mesh is BoxMesh else (hit + back) / 2.0
		var box: AABB = entry.box
		if cut and entry.cutaway and cutaway.cut_at(camera, focus, hit) >= 0.98 and cutaway.cut_at(camera, focus, mid) >= 0.98:
			continue
		if cut and not entry.tall:
			continue  # Low cover: the silhouette shows the legs it hides.
		return "%s%s hides %s (entry %s cut %.2f, mid %s cut %.2f, box %s)" % [mesh.get_parent().get_path() if mesh.get_parent().has_method("bottom_height") else mesh.get_path(), " (no cutaway)" if not entry.cutaway else "", _round(point),
			_round(hit), cutaway.cut_at(camera, focus, hit), _round(mid), cutaway.cut_at(camera, focus, mid), box]
	return ""


## The level's opaque meshes: {"mesh", "box" (world AABB), "cutaway", "tall"}.
func _collect(level: Node) -> void:
	_meshes.clear()
	for mesh: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false) + _internal_meshes(level):
		if _skip(mesh):
			continue
		var material := mesh.get_active_material(0) if mesh.mesh and mesh.mesh.get_surface_count() > 0 else mesh.material_override
		if material == null or (material is BaseMaterial3D and (material as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED):
			continue
		if material is ShaderMaterial and not _is_cutaway(mesh):
			continue  # Effects and overlays (a dark room's shading).
		_meshes.append({"mesh": mesh, "box": mesh.global_transform * mesh.get_aabb(), "cutaway": _is_cutaway(mesh), "tall": cutaway.is_tall(mesh)})


## CoverBoxes keep their mesh as an internal child.
func _internal_meshes(level: Node) -> Array:
	var result: Array = []
	for box in level.find_children("*", "CoverBox", true, false):
		var mesh := _mesh_of(box)
		if mesh:
			result.append(mesh)
	return result


func _skip(mesh: MeshInstance3D) -> bool:
	var node: Node = mesh
	while node:
		if node.is_in_group("actors") or node.get_meta(&"no_cutaway", false):
			return true
		node = node.get_parent()
	return false


func _mesh_of(box: Node) -> MeshInstance3D:
	for child in box.get_children(true):
		if child is MeshInstance3D:
			return child
	return null


func _is_cutaway(mesh: MeshInstance3D) -> bool:
	if mesh == null:
		return false
	var material := mesh.material_override if mesh.material_override else (mesh.get_active_material(0) if mesh.mesh and mesh.mesh.get_surface_count() > 0 else null)
	return material is ShaderMaterial and (material as ShaderMaterial).shader == cutaway.SHADER


func _rounds_over_walls(projectiles: Node) -> bool:
	for layer: MultiMeshInstance3D in [projectiles._bodies, projectiles._trails]:
		var mesh: Mesh = layer.multimesh.mesh
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as ShaderMaterial
			if material == null or not "depth_test_disabled" in material.shader.code or float(material.get_shader_parameter("behind")) <= 0.0:
				return false
	return true


func _round(at: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [at.x, at.y, at.z]


# --- No fog ------------------------------------------------------------------------------------------

func _no_fog() -> void:
	section("No fog of war")
	check(not ResourceLoader.exists("res://scripts/world/player_vision.gd") and not ResourceLoader.exists("res://assets/shaders/vision.gdshader"),
		"the fog of war's scripts and shader are gone")
	for path: String in [FLOOR, MAPS[0][1], MAPS[1][1]]:
		check(not FileAccess.get_file_as_string(path).contains("player_vision"), "%s has no fog pass" % path.get_file())
	gs.raid = {"seed": 3, "floor": 2, "floor_side": "pmc"}
	var level: Node3D = load(FLOOR).instantiate()
	root.add_child(level)
	await frames(2)
	var player: Node3D = level.get_node("Player")
	var overlays := level.find_children("*", "MeshInstance3D", true, false).filter(_reads_screen)
	check(overlays.is_empty(), "nothing in a raid darkens the screen")
	# An enemy behind the player, out of the old 110° view and beyond its 2 m awareness.
	var bot: Node3D = load(BOT_SCENE).instantiate()
	bot.profile = load("res://data/bots/scav.tres")
	bot.ai_enabled = false
	level.add_child(bot)
	var facing: Vector3 = -player.global_basis.z
	facing.y = 0.0
	bot.global_position = player.global_position - facing.normalized() * 8.0
	await frames(2)
	var config: Resource = root.get_node("VisionSystem").config
	var to: Vector3 = bot.global_position - player.global_position
	var outside: bool = absf(rad_to_deg(Vector2(facing.x, facing.z).angle_to(Vector2(to.x, to.z)))) > config.player_cone_degrees / 2.0 or to.length() > config.player_range
	check(outside and bot.is_visible_in_tree() and (bot.get_node("Body/Capsule") as Node3D).is_visible_in_tree() and bot.is_on_screen(),
		"an enemy behind you, out of the old view, is drawn (and counts as on screen)")
	var pickup_script: GDScript = load("res://scripts/world/loot_pickup.gd")
	var pickups := level.get_tree().get_nodes_in_group("interactables").filter(func(node: Node) -> bool: return node.get_script() == pickup_script)
	check(pickups.all(func(pickup: Node) -> bool: return pickup.visible), "loose loot is always drawn (%d)" % pickups.size())
	# With no fog to see further into, a vision range stim (Hawkeye: +25%) pulls the camera out instead.
	var camera: Node = level.get_viewport().get_camera_3d()
	var plain: float = camera.zoom
	player.health.add_effect("vision_range", 0.25, 60.0, 0.0, false, "hawkeye")
	await frames(2)
	var pulled: float = camera.zoom
	var expected: float = 1.0 + camera_config.number("stims", "vision_range_zoom", 0.6) * 0.25
	check(is_equal_approx(plain, 1.0) and absf(pulled - expected) < 0.01, "a vision range stim pulls the camera out (zoom %.2f -> %.2f)" % [plain, pulled])
	bot.free()
	await _free(level)


# --- Budget ------------------------------------------------------------------------------------------

## The camera's work a frame: the cutaway's globals and every actor's silhouette check (all at once, the
## worst case), within camera.json budget update_ratio times a reference timed alongside it, on a floor with
## its enemies awake; the quietest of the windows counts, as other timing checks do (a busy machine only ever
## adds time).
func _budget() -> void:
	section("Frame budget")
	gs.raid = {"seed": 5, "floor": 9, "floor_side": "pmc"}
	var level: Node3D = load(FLOOR).instantiate()
	root.add_child(level)
	await frames(2)
	for room in level.rooms:
		room.wake()
	await frames(2)
	_calm(level)
	var camera: Camera3D = level.get_viewport().get_camera_3d()
	var player: Node3D = level.get_node("Player")
	var silhouettes := level.find_children("Silhouette", "MeshInstance3D", true, false).filter(func(node: Node) -> bool: return node.get_script() == silhouette_script)
	# Timed against a reference timed alongside it (alternate windows), not a fixed number of
	# milliseconds: this machine's speed swings by up to 70% from run to run, so a ratio holds on any
	# machine. The reference is the least a frame's look at each actor costs: is it there and alive,
	# where is it from the camera, is it the player.
	var work: Array = []
	var reference: Array = []
	for window in BUDGET_WINDOWS * 2:
		var plain := window % 2 == 1
		var times: Array[int] = []
		for i in BUDGET_TICKS:
			var started := Time.get_ticks_usec()
			if plain:
				for silhouette: Node in silhouettes:
					_reference_look(silhouette, camera)
			else:
				cutaway.update(camera, player)
				for silhouette: Node in silhouettes:
					silhouette._update()
			times.append(Time.get_ticks_usec() - started)
		(reference if plain else work).append(times)
	var ratio: float = camera_config.number("budget", "update_ratio", 8.0)
	var on_average := quietest(work, average_ms) / maxf(quietest(reference, average_ms), 0.001)
	var typical := quietest(work, ninth_ms) / maxf(quietest(reference, ninth_ms), 0.001)
	check(silhouettes.size() >= 10 and on_average <= ratio and typical <= ratio,
		"the cutaway and %d silhouettes cost %.2fx the reference look at each actor on average, %.2fx in 9 frames of 10; at most %.1fx (%.3f ms against %.3f ms a frame, the quietest of %d windows each)"
		% [silhouettes.size(), on_average, typical, ratio, quietest(work, average_ms), quietest(reference, average_ms), BUDGET_WINDOWS])
	var started_prepare := Time.get_ticks_usec()
	cutaway.prepare(level)
	check((Time.get_ticks_usec() - started_prepare) / 1000.0 < 100.0, "fitting a built floor's tall meshes again takes %.1f ms" % ((Time.get_ticks_usec() - started_prepare) / 1000.0))
	await _free(level)
