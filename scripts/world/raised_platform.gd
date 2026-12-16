@tool
class_name RaisedPlatform
extends StaticBody3D
## A raised level in a multi-level room (DESIGN.md §5.2): a solid deck `size.y` high (at most floors.json
## levels "max_height", 0.6 m), walked onto up a PlatformRamp. Its origin is the middle of its footprint at
## floor level. It is low on purpose: rounds fired level from the floor below fly over its edge and hit
## whoever stands on it about the legs, a round fired level from the deck meets someone below about the
## head (aimed shots go to the chest either way, Section 13.4); it hides nobody standing, the cutaway never
## cuts it and it is no cover (not a CoverBox, so the AI never crouches behind it), but the navigation mesh
## is baked over its top and down its ramps, so the AI walks up. Its top is a shade lighter than the floor
## with a trim round its edge in the theme's accent, so the levels read from the camera.

## Width (x), height (y) and depth (z) in metres.
@export var size := Vector3(6.0, 0.5, 4.0):
	set(value):
		size = value
		_rebuild()
## The deck's colour (alpha 0: a plain concrete grey); a generated floor gives it the theme's floor colour.
@export var tint := Color(0, 0, 0, 0):
	set(value):
		tint = value
		_rebuild()
## The trim round its top edge (alpha 0: a pale amber).
@export var edge_color := Color(0, 0, 0, 0):
	set(value):
		edge_color = value
		_rebuild()

const DEFAULT_TINT := Color(0.62, 0.6, 0.56)
const DEFAULT_EDGE := Color(0.9, 0.7, 0.3)
## The trim's width and height over the deck, in metres.
const TRIM := 0.12

var _built: Array[Node] = []


func _ready() -> void:
	_rebuild()


## Its footprint on the ground (x, z), in the parent's space.
func footprint() -> Rect2:
	var corners := [Vector3(-size.x, 0, -size.z) / 2.0, Vector3(size.x, 0, -size.z) / 2.0, Vector3(size.x, 0, size.z) / 2.0, Vector3(-size.x, 0, size.z) / 2.0]
	var rect := Rect2()
	for i in corners.size():
		var at: Vector3 = transform * (corners[i] as Vector3)
		rect = Rect2(Vector2(at.x, at.z), Vector2.ZERO) if i == 0 else rect.expand(Vector2(at.x, at.z))
	return rect


## Its deck's height above the floor it stands on.
func top() -> float:
	return size.y


func _rebuild() -> void:
	if not is_inside_tree():
		return  # Built in _ready().
	for node in _built:
		node.queue_free()
	_built.clear()
	var deck_color := DEFAULT_TINT if tint.a <= 0.0 else Color(tint, 1.0)
	var trim_color := DEFAULT_EDGE if edge_color.a <= 0.0 else Color(edge_color, 1.0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = Vector3.UP * size.y / 2.0
	_add(shape)
	var deck := MeshInstance3D.new()
	var deck_mesh := BoxMesh.new()
	deck_mesh.size = size
	deck.mesh = deck_mesh
	deck.position = Vector3.UP * size.y / 2.0
	deck.material_override = PlatformRamp.material(deck_color, true)
	_add(deck)
	# The trim: four thin strips along the top edges.
	for side in 4:
		var strip := MeshInstance3D.new()
		var strip_mesh := BoxMesh.new()
		var along_x := side < 2
		strip_mesh.size = Vector3(size.x, TRIM / 4.0, TRIM) if along_x else Vector3(TRIM, TRIM / 4.0, size.z)
		strip.mesh = strip_mesh
		var sign := -1.0 if side % 2 == 0 else 1.0
		strip.position = Vector3(0.0, size.y + TRIM / 8.0, sign * (size.z - TRIM) / 2.0) if along_x \
			else Vector3(sign * (size.x - TRIM) / 2.0, size.y + TRIM / 8.0, 0.0)
		strip.material_override = PlatformRamp.material(trim_color, false)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add(strip)


func _add(node: Node) -> void:
	add_child(node, false, INTERNAL_MODE_FRONT)
	_built.append(node)
