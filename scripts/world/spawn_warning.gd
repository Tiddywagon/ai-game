class_name SpawnWarning
extends Node3D
## A glowing marker on the floor where an enemy is about to appear (DESIGN.md §5.2: a Combat room's spawn
## warning, plan E22b): a disc, a ring and a rising column of light in the warning colour (combat_rooms.json
## markers), growing and pulsing faster for `seconds`, with a light; RoomFight frees it as the enemy
## appears. Unshaded, so it reads in any light; the ring and the column show through walls (as an
## enemy's silhouette does), so a marker behind the wall nearest the camera is still seen.

## Metres the column of light rises to.
const BEAM_HEIGHT := 1.8

var seconds := 0.8
var radius := 0.55
var color := Color(1.0, 0.32, 0.18)

var _age := 0.0
var _disc: MeshInstance3D
var _ring: MeshInstance3D
var _beam: MeshInstance3D
var _light: OmniLight3D
var _disc_material: StandardMaterial3D
var _ring_material: StandardMaterial3D
var _beam_material: StandardMaterial3D


func _ready() -> void:
	add_to_group("spawn_warnings")
	_disc_material = _glow(Color(color, 0.35))
	_ring_material = _glow(Color(color, 0.95), true)
	_beam_material = _glow(Color(color, 0.25), true)
	_disc = MeshInstance3D.new()
	_disc.name = "Disc"
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.02
	disc.radial_segments = 24
	_disc.mesh = disc
	_disc.material_override = _disc_material
	_disc.position.y = 0.04
	add_child(_disc)
	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	var ring := TorusMesh.new()
	ring.inner_radius = radius * 0.82
	ring.outer_radius = radius
	ring.rings = 24
	ring.ring_segments = 6
	_ring.mesh = ring
	_ring.material_override = _ring_material
	_ring.position.y = 0.06
	_ring.scale = Vector3(1.0, 0.25, 1.0)
	add_child(_ring)
	_beam = MeshInstance3D.new()
	_beam.name = "Beam"
	var beam := CylinderMesh.new()
	beam.top_radius = radius * 0.7
	beam.bottom_radius = radius * 0.7
	beam.height = 1.0
	beam.cap_top = false
	beam.cap_bottom = false
	beam.radial_segments = 16
	_beam.mesh = beam
	_beam.material_override = _beam_material
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_beam)
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.light_energy = 0.0
	_light.omni_range = radius * 4.0
	_light.position.y = 0.5
	add_child(_light)
	_update()


func _process(delta: float) -> void:
	_age += delta
	_update()


## How far through its warning it is, 0 to 1.
func progress() -> float:
	return clampf(_age / maxf(seconds, 0.01), 0.0, 1.0)


func _update() -> void:
	var share := progress()
	var pulse := 0.5 + 0.5 * sin(_age * lerpf(10.0, 28.0, share))
	var grow := lerpf(0.35, 1.0, minf(share * 1.6, 1.0))
	_disc.scale = Vector3(grow, 1.0, grow)
	_ring.scale = Vector3(grow * (1.0 + 0.15 * pulse), 0.25, grow * (1.0 + 0.15 * pulse))
	_disc_material.albedo_color.a = lerpf(0.2, 0.55, share) * (0.7 + 0.3 * pulse)
	_ring_material.albedo_color.a = 0.6 + 0.4 * pulse
	var rise := lerpf(0.3, BEAM_HEIGHT, minf(share * 1.4, 1.0))
	_beam.scale = Vector3(grow, rise, grow)
	_beam.position.y = rise / 2.0
	_beam_material.albedo_color.a = lerpf(0.12, 0.3, share) * (0.7 + 0.3 * pulse)
	_light.light_energy = lerpf(0.4, 1.8, share) * (0.6 + 0.4 * pulse)


## An unshaded see-through material of `tint`; `on_top`: drawn over walls in front of it.
static func _glow(tint: Color, on_top := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = tint
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = on_top
	return material
