class_name FlipCover
extends Node3D
## A table or crate that can be flipped into cover (DESIGN.md §13.3.1). Upright it stands in the way
## like any prop (wood: rounds strike it). Interact within reach flips it at once: a table's top stands
## up along its far edge, a crate topples onto its side across it, the far edge being the side facing
## away from whoever flipped it (the nearest of its four sides). The flipped board is a wood CoverBox,
## so CoverSystem makes cover spots along it (roll-into-cover and the AI use it) and rounds are
## stopped by it, or pass through weaker by the wood rules (Projectiles). Every round that strikes it,
## upright or flipped, counts one of its hits (data/config/flip_cover.json), the board darkening as they
## run out; after the last it breaks:
## splinters, a few planks of debris on the floor (nothing that stops anyone), its cover spots go and
## whoever was in cover there is out. An AI PMC with no cover in a fight may flip one (Bot).
## Placed by data at raid start (spawn_for_map(), RaidLevel), after the navigation mesh is baked: the
## AI walk around them as they do around anything else in their way.

const PATH := "res://data/config/flip_cover.json"
## Meta on its bodies (the upright prop and the board) pointing back at it, for Projectiles.
const META := &"flip_cover"
const KINDS: Array[String] = ["table", "crate"]

## Flipped, broken, and hits taken; the counters the combat suite reads.
signal flipped_over(by: Actor)
signal broke

@export var kind := "table"

var is_flipped := false
var is_broken := false
var hits_taken := 0
## Who flipped it (null until flipped).
var flipped_by: Actor
## The board it became (null until flipped, and after it broke).
var board: CoverBox

var _upright: StaticBody3D
## The board's own copy of the wood material, darkened as it takes hits.
var _board_material: StandardMaterial3D
var _debris: Array[MeshInstance3D] = []

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## The kind `id`'s entry ({} if none).
static func kind_entry(id: String) -> Dictionary:
	return PmcAi.dict(PmcAi.dict(data().get("kinds")).get(id))


## Places the map `map_id`'s flippable cover (flip_cover.json maps) under `parent`, standing on the
## floor below each spot. A spot that overlaps a wall is skipped (with a warning). Returns them.
static func spawn_for_map(parent: Node3D, map_id: String) -> Array[FlipCover]:
	var spots: Variant = PmcAi.dict(data().get("maps")).get(map_id, [])
	return spawn_spots(parent, spots if spots is Array else [], map_id)


## Places flippable cover at `spots` ({"kind", "at": [x, z], "yaw"}: flip_cover.json's placements, or a
## generated floor's FlipTable / FlipCrate markers) under `parent`, as spawn_for_map() does; `label` names
## them in warnings.
static func spawn_spots(parent: Node3D, spots: Array, label: String) -> Array[FlipCover]:
	var placed: Array[FlipCover] = []
	var space := parent.get_world_3d().direct_space_state
	for spot: Variant in spots:
		var entry := PmcAi.dict(spot)
		var at: Array = entry.get("at", [0.0, 0.0])
		var cover := FlipCover.new()
		cover.kind = str(entry.get("kind", "table"))
		var size := cover.upright_size()
		var position := Vector3(float(at[0]), 0.0, float(at[1]))
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(position + Vector3.UP * 3.0, position + Vector3.DOWN * 3.0, Actor.WORLD_MASK))
		if not down.is_empty():
			position.y = down.position.y
		var basis := Basis(Vector3.UP, deg_to_rad(float(entry.get("yaw", 0.0))))
		var probe := PhysicsShapeQueryParameters3D.new()
		var box := BoxShape3D.new()
		box.size = size - Vector3(0.05, 0.1, 0.05)
		probe.shape = box
		probe.transform = Transform3D(basis, position + Vector3.UP * (size.y / 2.0 + 0.05))
		probe.collision_mask = Actor.WORLD_MASK
		if not space.intersect_shape(probe, 1).is_empty():
			push_warning("FlipCover: %s's %s at %s overlaps a wall; skipped" % [label, cover.kind, at])
			cover.free()
			continue
		cover.transform = Transform3D(basis, position)
		parent.add_child(cover)
		placed.append(cover)
	return placed


func _ready() -> void:
	add_to_group("flip_cover")
	add_to_group("interactables")
	var size := upright_size()
	_upright = StaticBody3D.new()
	_upright.name = "Upright"
	_upright.collision_layer = Actor.WORLD_MASK
	_upright.set_meta("cover_material", CoverBox.CoverMaterial.WOOD)
	_upright.set_meta(META, self)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position.y = size.y / 2.0
	_upright.add_child(shape)
	add_child(_upright)
	if kind == "table":
		var top := 0.06
		_part(_upright, Vector3(0.0, size.y - top / 2.0, 0.0), Vector3(size.x, top, size.z))
		for corner in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_part(_upright, Vector3(corner.x * (size.x / 2.0 - 0.08), (size.y - top) / 2.0, corner.y * (size.z / 2.0 - 0.08)), Vector3(0.07, size.y - top, 0.07))
	else:
		_part(_upright, Vector3(0.0, size.y / 2.0, 0.0), size)
		for y in [0.25, 0.75]:  # Darker slats round it.
			_part(_upright, Vector3(0.0, size.y * y, 0.0), Vector3(size.x + 0.02, 0.06, size.z + 0.02), 0.7)


func upright_size() -> Vector3:
	var size: Array = kind_entry(kind).get("upright", [1.6, 0.78, 0.9])
	return Vector3(float(size[0]), float(size[1]), float(size[2]))


## Hits it takes before it breaks.
func max_hits() -> int:
	return int(kind_entry(kind).get("hits", 12))


func hits_left() -> int:
	return maxi(max_hits() - hits_taken, 0)


func interact_reach() -> float:
	return float(data().get("reach", 1.8))


func interact_text() -> String:
	return "Flip the %s" % str(kind_entry(kind).get("name", kind))


func can_interact(_player: Player) -> bool:
	return can_flip()


func interact(player: Player) -> void:
	flip(player)


func can_flip() -> bool:
	return not is_flipped and not is_broken and is_inside_tree()


## Which of its four sides (CoverBox.get_face() numbering: 0 +X, 1 -X, 2 +Z, 3 -Z) faces most nearly
## away from `from`: the side it falls to.
func far_side(from: Vector3) -> int:
	var local := global_basis.inverse() * (global_position - from)
	var size := upright_size()
	# Compared by the share of each half-size, so a long table is pushed over its long side from the front.
	if absf(local.x) / (size.x / 2.0) >= absf(local.z) / (size.z / 2.0):
		return 0 if local.x >= 0.0 else 1
	return 2 if local.z >= 0.0 else 3


## Flips it away from `by` (or from `from` if given): the upright prop goes and the board stands along
## the far side. Heard by those near. False if it can't be flipped (already flipped or broken).
func flip(by: Actor, from := Vector3.INF) -> bool:
	if not can_flip():
		return false
	var origin := from if from != Vector3.INF else (by.global_position if by else global_position - global_basis.z)
	var side := far_side(origin)
	var size := upright_size()
	var flipped: Array = kind_entry(kind).get("flipped", [-1, 0.95, 0.12])
	var on_x := side < 2
	var side_length := size.z if on_x else size.x
	var length := side_length if float(flipped[0]) <= 0.0 else float(flipped[0])
	var height := float(flipped[1])
	var thickness := float(flipped[2])
	var normal := (Vector3.RIGHT if on_x else Vector3.BACK) * (1.0 if side % 2 == 0 else -1.0)
	var depth := size.x if on_x else size.z
	board = CoverBox.new()
	board.name = "Board"
	board.cover_material = CoverBox.CoverMaterial.WOOD
	board.size = Vector3(thickness, height, length) if on_x else Vector3(length, height, thickness)
	# A table's top stands inside its far edge; a crate lies across the far edge, half past it.
	var push := depth / 2.0 - (thickness / 2.0 if kind == "table" else 0.0)
	board.position = normal * push + Vector3.UP * height / 2.0
	board.set_meta(META, self)
	_upright.queue_free()
	_upright.collision_layer = 0
	_upright = null
	add_child(board)
	_board_material = CoverBox._material_for(CoverBox.CoverMaterial.WOOD).duplicate()
	for child in board.get_children(true):
		if child is MeshInstance3D:
			child.material_override = _board_material
	_show_wear()
	is_flipped = true
	flipped_by = by
	remove_from_group("interactables")
	var at := global_position + Vector3.UP * 0.3
	ImpactEffects.spawn(get_tree(), at, Vector3.UP, ImpactEffects.Kind.WOOD)
	NoiseSystem.emit_noise(global_position, float(data().get("noise", 14.0)), by, &"flip")
	flipped_over.emit(by)
	return true


## A round struck it (Projectiles): one hit; the last one breaks it.
func struck() -> void:
	if is_broken:
		return
	hits_taken += 1
	if hits_taken >= max_hits():
		break_apart()
	else:
		_show_wear()


## The board darkens toward charred as its hits run out, so you can see how much it has left.
func _show_wear() -> void:
	if _board_material:
		_board_material.albedo_color = CoverBox.COLORS[CoverBox.CoverMaterial.WOOD].lerp(Color(0.2, 0.13, 0.08), float(hits_taken) / max_hits())


## Breaks it: splinters, debris on the floor, its cover spots go and anyone in cover at it is out.
func break_apart() -> void:
	if is_broken:
		return
	is_broken = true
	remove_from_group("interactables")
	if board:
		for node in get_tree().get_nodes_in_group("actors"):
			var actor := node as Actor
			if actor.cover and actor.cover.box == board:
				actor.exit_cover()
		board.collision_layer = 0
		board.queue_free()
		board = null
	if _upright:
		_upright.collision_layer = 0
		_upright.queue_free()
		_upright = null
	for i in 3:
		ImpactEffects.spawn(get_tree(), global_position + Vector3(randf_range(-0.5, 0.5), 0.5, randf_range(-0.4, 0.4)), Vector3.UP, ImpactEffects.Kind.WOOD)
	var color := _color() * 0.75
	for i in int(data().get("debris", 5)):
		var plank := _part(self, Vector3(randf_range(-0.7, 0.7), 0.025, randf_range(-0.5, 0.5)), Vector3(randf_range(0.3, 0.7), 0.04, randf_range(0.08, 0.16)), 0.75)
		plank.rotation.y = randf() * TAU
		_debris.append(plank)
	NoiseSystem.emit_noise(global_position, float(data().get("noise", 14.0)), null, &"flip")
	broke.emit()


## Pieces of debris lying on the floor (after it broke).
func debris_count() -> int:
	return _debris.size()


## Where an actor stands to flip it so that it falls toward `threat`: just off the side facing away
## from the threat.
func flip_stand_point(threat: Vector3) -> Vector3:
	var side := far_side(threat)  # Standing there, it falls the other way: toward the threat.
	var size := upright_size()
	var normal := (global_basis.x if side < 2 else global_basis.z) * (1.0 if side % 2 == 0 else -1.0)
	var depth := size.x if side < 2 else size.z
	return global_position + normal.normalized() * (depth / 2.0 + 0.6)


func _color() -> Color:
	var rgb: Array = kind_entry(kind).get("color", [0.55, 0.38, 0.22])
	return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))


func _part(parent: Node3D, at: Vector3, size: Vector3, shade := 1.0) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = _color() * shade
	material.roughness = 0.9
	mesh.material_override = material
	mesh.position = at
	parent.add_child(mesh)
	return mesh


# --- Checks ----------------------------------------------------------------------------------------

## The kind of flippable cover a generated floor's FlipTable / FlipCrate spot of `theme` gets
## (flip_cover.json themes: its chance, then a kind by weight; the marker's own `marker_kind` with no
## theme entry), "" for none, rolled from `spot_seed`. `owed`: the room is owed one (room_minimum()), so
## the chance always comes up.
static func floor_kind(theme: String, marker_kind: String, spot_seed: int, owed := false) -> String:
	var entry := PmcAi.dict(PmcAi.dict(data().get("themes")).get(theme))
	if entry.is_empty():
		return marker_kind
	var rng := RandomNumberGenerator.new()
	rng.seed = spot_seed
	if rng.randf() >= PmcAi.number(entry, "chance", 1.0) and not owed:
		return ""
	var kinds := PmcAi.dict(entry.get("kinds"))
	var total := 0.0
	for id: String in kinds:
		total += maxf(float(kinds[id]), 0.0)
	var roll := rng.randf() * total
	for id: String in kinds:
		roll -= maxf(float(kinds[id]), 0.0)
		if roll < 0.0:
			return id
	return marker_kind


## How many flippable covers a generated floor's room of `type` has at least (flip_cover.json rooms:
## "at_least", 0 for the types in "except").
static func room_minimum(type: String) -> int:
	var rooms := PmcAi.dict(data().get("rooms"))
	return 0 if type in rooms.get("except", []) else int(PmcAi.number(rooms, "at_least", 0.0))


## What's wrong with flip_cover.json (empty when it's fine).
static func problems() -> Array[String]:
	return problems_of(data())


static func problems_of(table: Dictionary) -> Array[String]:
	var found: Array[String] = []
	var kinds := PmcAi.dict(table.get("kinds"))
	for id in KINDS:
		var entry := PmcAi.dict(kinds.get(id))
		var upright: Variant = entry.get("upright")
		var flipped: Variant = entry.get("flipped")
		if not upright is Array or (upright as Array).size() != 3 or (upright as Array).any(func(v: Variant) -> bool: return float(v) <= 0.0):
			found.append("flip_cover.json: %s needs an upright size [x, y, z] above 0" % id)
		if not flipped is Array or (flipped as Array).size() != 3 or float(flipped[1]) <= 0.0 or float(flipped[2]) <= 0.0:
			found.append("flip_cover.json: %s needs a flipped [length, height, thickness]" % id)
		elif float(flipped[1]) > CoverSystem.GUN_HEIGHT - 0.2:
			found.append("flip_cover.json: %s's flipped height must be low cover (under %.1f m)" % [id, CoverSystem.GUN_HEIGHT - 0.2])
		if int(entry.get("hits", 0)) <= 0:
			found.append("flip_cover.json: %s needs hits above 0" % id)
	if float(table.get("reach", 0.0)) <= 0.0:
		found.append("flip_cover.json: reach must be above 0")
	var maps := PmcAi.dict(table.get("maps"))
	for map_id: String in maps:
		var spots: Variant = maps[map_id]
		if not spots is Array:
			found.append("flip_cover.json: %s's placements must be a list" % map_id)
			continue
		for spot: Variant in spots:
			var entry := PmcAi.dict(spot)
			if not str(entry.get("kind", "")) in KINDS or not entry.get("at") is Array or (entry.at as Array).size() != 2:
				found.append("flip_cover.json: %s has a placement without a kind (%s) and at [x, z]" % [map_id, KINDS])
	for info: MapInfo in MapInfo.load_all():
		if info.scene_path != "" and (not maps.get(info.id) is Array or (maps[info.id] as Array).is_empty()):
			found.append("flip_cover.json: %s (a playable map) has no flippable cover" % info.id)
	var rooms := PmcAi.dict(table.get("rooms"))
	if int(PmcAi.number(rooms, "at_least", -1.0)) < 0 or not rooms.get("except") is Array \
			or (rooms.except as Array).any(func(type: Variant) -> bool: return not str(type) in FloorConfig.ROOM_TYPES):
		found.append("flip_cover.json: rooms needs at_least (0 or more) and except (room types)")
	var themes := PmcAi.dict(table.get("themes"))
	for theme in FloorConfig.theme_ids():
		var entry := PmcAi.dict(themes.get(theme))
		var weights := PmcAi.dict(entry.get("kinds"))
		var chance := PmcAi.number(entry, "chance", -1.0)
		if chance <= 0.0 or chance > 1.0 or weights.is_empty() or weights.keys().any(func(id: Variant) -> bool: return not str(id) in KINDS or float(weights[id]) < 0.0):
			found.append("flip_cover.json: theme %s needs a chance (above 0, at most 1) and kinds weighing table and crate" % theme)
	return found
