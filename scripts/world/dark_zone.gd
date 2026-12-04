@tool
class_name DarkZone
extends Node3D
## A dark room or other unlit area (DESIGN.md §13.6): inside it, vision is as short as at night unless
## a flashlight lights the way, and it looks darker on screen: its own shading pass (a box drawn after
## the scene, assets/shaders/dark_room.gdshader) darkens what's inside by vision.tres dark_room_shading,
## except in the player's flashlight beam and on the actors in it, so nobody is ever blacked out. A box
## of `size` centred on this node; keep it unrotated (the shading treats it as axis-aligned).

const SHADER := preload("res://assets/shaders/dark_room.gdshader")
## The most actors the shading leaves lit at once (the shader's array), and the metres round the box
## within which they count.
const MAX_ACTORS := 16
const ACTOR_MARGIN := 1.0
## Radius left lit round a standing actor and a body on the ground.
const ACTOR_RADIUS := 0.55
const BODY_RADIUS := 1.1

@export var size := Vector3(8.0, 3.0, 8.0)
## Light level inside (0 = pitch dark, 1 = daylight). Below 0: use dark_room_light from vision.tres.
@export_range(-1.0, 1.0, 0.05) var light := -1.0

var _material: ShaderMaterial


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	VisionSystem.register_dark_zone(self)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("shading", VisionSystem.config.dark_room_shading)
	var shade := MeshInstance3D.new()
	shade.name = "Shade"
	var box := BoxMesh.new()
	box.size = size + Vector3.ONE * 0.2
	shade.mesh = box
	shade.material_override = _material
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shade)


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		VisionSystem.unregister_dark_zone(self)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _material == null:
		return
	_material.set_shader_parameter("zone_min", global_position - size / 2.0)
	_material.set_shader_parameter("zone_max", global_position + size / 2.0)
	var flashlight := Vector4.ZERO
	var beam := Vector4(0, 0, -1, 1)
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var lamp := player.get_node_or_null("Flashlight") as SpotLight3D if player else null
	if lamp and lamp.is_visible_in_tree():
		var at := lamp.global_position
		var facing := -lamp.global_basis.z.normalized()
		flashlight = Vector4(at.x, at.y, at.z, 1.0)
		beam = Vector4(facing.x, facing.y, facing.z, cos(deg_to_rad(lamp.spot_angle)))
		_material.set_shader_parameter("flashlight_range", lamp.spot_range)
	_material.set_shader_parameter("flashlight", flashlight)
	_material.set_shader_parameter("flashlight_dir", beam)
	var near := flat_rect().grow(ACTOR_MARGIN)
	var actors: Array[Vector4] = []
	for node in get_tree().get_nodes_in_group("actors"):
		var actor := node as Actor
		if actor == null or actors.size() >= MAX_ACTORS:
			continue
		var at := actor.global_position
		if near.has_point(Vector2(at.x, at.z)):
			actors.append(Vector4(at.x, at.z, at.y, BODY_RADIUS if actor.is_dead else ACTOR_RADIUS))
	_material.set_shader_parameter("actor_count", actors.size())
	actors.resize(MAX_ACTORS)
	_material.set_shader_parameter("actors", actors)


func contains(point: Vector3) -> bool:
	var local := point - global_position
	return absf(local.x) <= size.x / 2.0 and absf(local.y) <= size.y / 2.0 and absf(local.z) <= size.z / 2.0


func light_level() -> float:
	return light if light >= 0.0 else VisionSystem.config.dark_room_light


## Flat rectangle covered (x, z).
func flat_rect() -> Rect2:
	return Rect2(global_position.x - size.x / 2.0, global_position.z - size.z / 2.0, size.x, size.z)
