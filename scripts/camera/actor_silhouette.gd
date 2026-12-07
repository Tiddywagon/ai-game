class_name ActorSilhouette
extends MeshInstance3D
## An actor's silhouette through whatever hides it from the camera (DESIGN.md §13.6): a copy of its body
## capsule just larger than it (camera.json silhouettes scale) drawn after the scene with
## assets/shaders/silhouette.gdshader, which shows it only where something stands between the camera and
## the body (a wall, tall cover, a prop, a door, another actor): a flat fill with a brighter rim in the
## actor's colour by how it stands to the player: hostile, boss (a hostile boss), neutral (anyone not
## hostile: squad mates, Scavs to a player Scav), and the player's own. Every actor has one (Actor);
## it's hidden once the actor is dead, and its colour is checked a few times a second (an attack can turn
## a neutral Scav hostile).

const SHADER := preload("res://assets/shaders/silhouette.gdshader")
## Seconds between colour checks.
const REFRESH := 0.3

static var _material: ShaderMaterial
static var _object_material: ShaderMaterial

var actor: Actor
var kind := ""

var _refresh := 0.0


## Adds a silhouette to `actor`'s body (null if it has no body capsule).
static func attach(owner_actor: Actor) -> ActorSilhouette:
	var body := owner_actor.get_node_or_null("Body") as Node3D
	var capsule := body.get_node_or_null("Capsule") as MeshInstance3D if body else null
	if capsule == null or capsule.mesh == null:
		return null
	var silhouette := ActorSilhouette.new()
	silhouette.name = "Silhouette"
	silhouette.actor = owner_actor
	silhouette.mesh = capsule.mesh
	silhouette.transform = capsule.transform.scaled_local(Vector3.ONE * CameraConfig.number("silhouettes", "scale", 1.03))
	silhouette.material_override = material()
	silhouette.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	silhouette.set_meta(Cutaway.SKIP, true)
	body.add_child(silhouette)
	owner_actor.died.connect(silhouette._update)
	return silhouette


## A silhouette on a small thing that isn't an actor (a thrown grenade), in the colour of `kind`: a copy
## of `mesh` a little larger, with nothing round it counted as its own.
static func attach_object(source: MeshInstance3D, of_kind: String) -> MeshInstance3D:
	if _object_material == null:
		_object_material = material().duplicate() as ShaderMaterial
		_object_material.set_shader_parameter("self_radius", 0.0)
		_object_material.set_shader_parameter("gun_half", Vector3.ZERO)
	var overlay := MeshInstance3D.new()
	overlay.name = "Silhouette"
	overlay.mesh = source.mesh
	overlay.transform = source.transform.scaled_local(Vector3.ONE * 1.15)
	overlay.material_override = _object_material
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.set_meta(Cutaway.SKIP, true)
	source.get_parent().add_child(overlay)
	overlay.set_instance_shader_parameter(&"silhouette_color", CameraConfig.silhouette_color(of_kind))
	return overlay


## The one material every silhouette shares (the colour is per instance), from camera.json.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("fill", CameraConfig.number("silhouettes", "fill", 0.3))
		_material.set_shader_parameter("rim", CameraConfig.number("silhouettes", "rim", 0.75))
		_material.set_shader_parameter("margin", CameraConfig.number("silhouettes", "margin", 0.06))
		_material.set_shader_parameter("self_radius", CameraConfig.number("silhouettes", "self_radius", 0.6))
	return _material


## How `actor` stands to the player: "player", "hostile", "boss" or "neutral".
static func kind_of(of: Actor) -> String:
	if of.is_in_group("player"):
		return "player"
	var player := of.get_tree().get_first_node_in_group("player") as Actor if of.is_inside_tree() else null
	if player != null and not of.is_hostile(player) and not player.is_hostile(of):
		return "neutral"
	return "boss" if of is Bot and (of as Bot).is_boss() else "hostile"


func _ready() -> void:
	_update.call_deferred()  # Once the actor is ready (its side and squad).


func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = REFRESH
		_update()


func _update() -> void:
	if actor == null or not is_instance_valid(actor):
		return
	visible = not actor.is_dead
	var now := kind_of(actor)
	if now != kind:
		kind = now
		set_instance_shader_parameter(&"silhouette_color", CameraConfig.silhouette_color(kind))
