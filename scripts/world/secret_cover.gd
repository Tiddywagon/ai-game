class_name SecretCover
extends Node3D
## The dark lid over a generated floor's Secret room (DESIGN.md §5.3, §13.6). With no fog of war the camera
## sees into every room from above, so a Secret room stays covered until its cracked wall breaks: a flat
## slab in a dark shade of the theme's wall colour over the room's inside, at camera.json secret_cover
## height (below every theme's wall top, over everything in the room), and a panel of the same in the
## room's own doorway when the cracked wall stands at the far end of its corridor. Unshaded, casting no
## shadow and never cut away by the camera (Cutaway), it hides the room's loot, its landmark's painted
## name and its hidden exit (whose ring and sign aren't drawn while covered: ExtractZone.covered). When
## the wall breaks (SecretWall.broken) it fades out over fade_seconds and is gone. covers() says what's
## under one (sound markers, finding exits on screen).

const GROUP := &"secret_covers"

## The room under it, and the wall that opens it.
var room: FloorRoom
var wall: SecretWall
## The room's inside as flat (x, z) rectangles, one per cell, to the inner faces of its walls.
var rects: Array[Rect2] = []
## Metres above the floor.
var height := 2.5
## The theme's wall colour (the lid is a dark shade of it).
var wall_color := Color.GRAY
## The room's doorway to the corridor when the cracked wall isn't in it: its middle and size (zero
## size: none).
var doorway := Vector3.ZERO
var doorway_size := Vector3.ZERO
## True until the wall breaks.
var is_covering := true

var _material: StandardMaterial3D


func _ready() -> void:
	add_to_group(GROUP)
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = wall_color * CameraConfig.number("secret_cover", "shade", 0.22)
	_material.albedo_color.a = 1.0
	_material.disable_receive_shadows = true
	for rect in rects:
		_piece(Vector3(rect.get_center().x, height, rect.get_center().y), Vector3(rect.size.x, 0.06, rect.size.y))
	if doorway_size != Vector3.ZERO:
		_piece(doorway, doorway_size)
	if wall:
		wall.broken.connect(uncover)
	for zone in room.extracts if room else []:
		zone.covered = true


## True if `point` is under a Secret room's cover that's still on.
static func covers(point: Vector3) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	for node in tree.get_nodes_in_group(GROUP):
		var cover := node as SecretCover
		if cover and cover.is_covering and point.y < cover.height and cover.rects.any(func(rect: Rect2) -> bool: return rect.has_point(Vector2(point.x, point.z))):
			return true
	return false


## The wall broke: its exits show again, and the lid fades out and goes.
func uncover() -> void:
	if not is_covering:
		return
	is_covering = false
	for zone in room.extracts if room else []:
		zone.covered = false
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var tween := create_tween()
	tween.tween_property(_material, "albedo_color:a", 0.0, maxf(CameraConfig.number("secret_cover", "fade_seconds", 0.6), 0.01))
	tween.tween_callback(queue_free)


func _piece(at: Vector3, size: Vector3) -> void:
	var piece := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	piece.mesh = box
	piece.position = at
	piece.material_override = _material
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(piece)
