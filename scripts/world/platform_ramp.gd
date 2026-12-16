@tool
class_name PlatformRamp
extends StaticBody3D
## A ramp up onto a RaisedPlatform (DESIGN.md §5.2, multi-level rooms): `size.x` wide, rising `size.y` (the
## deck's height) over `size.z`, toward its local -Z; its origin is the middle of its footprint at floor
## level, so its high end meets the deck's edge at (0, size.y, -size.z / 2). You and the AI walk up it
## (floors.json levels "max_slope"; the navigation mesh is baked over it). Low, like the deck: no cover, never
## cut away.

## Width (x), rise (y) and run (z) in metres.
@export var size := Vector3(2.0, 0.5, 2.4):
	set(value):
		size = value
		_rebuild()
@export var tint := Color(0, 0, 0, 0):
	set(value):
		tint = value
		_rebuild()

static var _materials := {}

var _built: Array[Node] = []


func _ready() -> void:
	_rebuild()


## How steep it climbs, in degrees.
func slope_degrees() -> float:
	return rad_to_deg(atan2(size.y, maxf(size.z, 0.001)))


## Its high end's middle (where it meets the deck), in the parent's space.
func high_end() -> Vector3:
	return transform * Vector3(0.0, size.y, -size.z / 2.0)


## Its low end's middle (where it meets the floor), in the parent's space.
func low_end() -> Vector3:
	return transform * Vector3(0.0, 0.0, size.z / 2.0)


## Its footprint on the ground (x, z), in the parent's space.
func footprint() -> Rect2:
	var corners := [Vector3(-size.x, 0, -size.z) / 2.0, Vector3(size.x, 0, -size.z) / 2.0, Vector3(size.x, 0, size.z) / 2.0, Vector3(-size.x, 0, size.z) / 2.0]
	var rect := Rect2()
	for i in corners.size():
		var at: Vector3 = transform * (corners[i] as Vector3)
		rect = Rect2(Vector2(at.x, at.z), Vector2.ZERO) if i == 0 else rect.expand(Vector2(at.x, at.z))
	return rect


## The wedge's corners: the floor's two at the low end (+Z), and the floor's and the top's two at the high
## end (-Z).
func points() -> PackedVector3Array:
	var w := size.x / 2.0
	var l := size.z / 2.0
	return PackedVector3Array([Vector3(-w, 0, l), Vector3(w, 0, l), Vector3(-w, 0, -l), Vector3(w, 0, -l),
		Vector3(-w, size.y, -l), Vector3(w, size.y, -l)])


func _rebuild() -> void:
	if not is_inside_tree():
		return  # Built in _ready().
	for node in _built:
		node.queue_free()
	_built.clear()
	var p := points()
	var shape := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	hull.points = p
	shape.shape = hull
	_add(shape)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Faces wound clockwise seen from outside (Godot's front faces).
	for face: Array in [[0, 4, 5, 1], [2, 3, 5, 4], [0, 1, 3, 2], [0, 2, 4], [1, 5, 3]]:
		var corners: Array = face.map(func(i: int) -> Vector3: return p[i])
		tool.add_vertex(corners[0])
		tool.add_vertex(corners[1])
		tool.add_vertex(corners[2])
		if corners.size() == 4:
			tool.add_vertex(corners[0])
			tool.add_vertex(corners[2])
			tool.add_vertex(corners[3])
	tool.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = tool.commit()
	mesh.material_override = material(RaisedPlatform.DEFAULT_TINT.darkened(0.08) if tint.a <= 0.0 else Color(tint, 1.0), true)
	_add(mesh)


func _add(node: Node) -> void:
	add_child(node, false, INTERNAL_MODE_FRONT)
	_built.append(node)


## A plain material of `color` (with the floors' grid texture if `gridded`), shared.
static func material(color: Color, gridded: bool) -> StandardMaterial3D:
	var key := "%s:%s" % [color.to_html(), gridded]
	if not _materials.has(key):
		var made := StandardMaterial3D.new()
		made.albedo_color = color
		made.roughness = 0.9
		if gridded:
			made.albedo_texture = load("res://assets/textures/prototype_grid.png")
			made.uv1_triplanar = true
			made.uv1_world_triplanar = true
		_materials[key] = made
	return _materials[key]
