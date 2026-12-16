class_name Teleporter
extends Node3D
## A teleporter pad in a generated floor's room (DESIGN.md §5.2), made by FloorBuilder where the plan
## gives the room one (floors.json teleporters). A flat disc you walk over, dim until it's activated (its
## room cleared: FloorLevel), then ringed in a cyan glow with a light. Activated pads show on the minimap
## and the full map, and from the full map you travel to one (FloorLevel.travel_to()): a short fade, and
## you stand on it.

signal activated

const RADIUS := 1.1
const GLOW := Color("63d6e0")
const IDLE := Color(0.32, 0.36, 0.38)

## The room it's in (FloorPlan room id).
var room_id := -1
var active := false

var _ring: MeshInstance3D
var _light: OmniLight3D


func _ready() -> void:
	add_to_group("teleporters")
	var base := MeshInstance3D.new()
	base.name = "Pad"
	var disc := CylinderMesh.new()
	disc.top_radius = RADIUS
	disc.bottom_radius = RADIUS
	disc.height = 0.05
	base.mesh = disc
	base.position.y = 0.025
	base.material_override = _plain(Color(0.16, 0.18, 0.2))
	add_child(base)
	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = RADIUS - 0.16
	torus.outer_radius = RADIUS
	torus.rings = 32
	_ring.mesh = torus
	_ring.position.y = 0.06
	_ring.scale = Vector3(1.0, 0.35, 1.0)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	var core := MeshInstance3D.new()
	core.name = "Core"
	var dot := CylinderMesh.new()
	dot.top_radius = 0.32
	dot.bottom_radius = 0.32
	dot.height = 0.06
	core.mesh = dot
	core.position.y = 0.03
	add_child(core)
	_light = OmniLight3D.new()
	_light.name = "Glow"
	_light.light_color = GLOW
	_light.light_energy = 0.9
	_light.omni_range = 4.0
	_light.position.y = 0.6
	add_child(_light)
	_show()


## Turns it on (its room cleared). Once only.
func activate() -> void:
	if active:
		return
	active = true
	_show()
	activated.emit()


## Where you stand after travelling to it.
func arrival_point() -> Vector3:
	return global_position + Vector3.UP * 0.05


func _show() -> void:
	if _ring == null:
		return
	var color := GLOW if active else IDLE
	var glow := _plain(color)
	if active:
		glow.emission_enabled = true
		glow.emission = GLOW
		glow.emission_energy_multiplier = 1.6
	_ring.material_override = glow
	(get_node("Core") as MeshInstance3D).material_override = glow
	_light.visible = active


static func _plain(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	return material
