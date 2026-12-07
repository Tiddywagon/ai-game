class_name SecretWall
extends CoverBox
## The cracked stretch of wall that hides a generated floor's Secret room (DESIGN.md §5.3): a wall like
## the ones round it, with dark cracks across both faces as the only hint. Damage breaks it: rounds that
## strike it (Projectiles), a melee swing at it (Actor.melee_strike() with nobody to hit) and grenade
## blasts (ThrownGrenade) take off its `health`; at 0 it crumbles to rubble that stops nobody and the
## way through is open. Baked into the navigation mesh while whole, so the AI never walks into the
## Secret room.

## Meta on it pointing at itself, for Projectiles.
const META := &"secret_wall"
const CRACK_COLOR := Color(0.08, 0.07, 0.06)
## Metres past a melee weapon's reach a swing still lands on the wall, and the swing's half arc.
const MELEE_SLACK := 0.8
const MELEE_ARC := 70.0

signal broken

## Damage it takes to break (floors.json grid.secret_wall_health).
@export var health := 250.0

var damage_taken := 0.0
var is_broken := false


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	set_meta(META, self)
	add_to_group("secret_walls")
	_add_cracks()


## Takes `amount` damage; breaks at its health.
func take_damage(amount: float) -> void:
	if is_broken or amount <= 0.0:
		return
	damage_taken += amount
	if damage_taken >= health:
		break_open()


## Crumbles: no longer solid, no cover, no sight blocked; rubble on the floor.
func break_open() -> void:
	if is_broken:
		return
	is_broken = true
	collision_layer = 0
	collision_mask = 0
	_shape.set_deferred("disabled", true)
	CoverSystem.unregister(self)
	for child in get_children(true):
		if child is MeshInstance3D:
			child.visible = false
	var rubble := Node3D.new()
	rubble.name = "%s_Rubble" % name
	get_parent().add_child(rubble)
	rubble.global_transform = global_transform
	var long_x := size.x >= size.z
	for i in 5:  # A fixed scatter of broken blocks along the gap.
		var along := (float(i) / 4.0 - 0.5) * (size.x if long_x else size.z) * 0.8
		var piece := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.35 + 0.08 * (i % 3), 0.18 + 0.05 * (i % 2), 0.3)
		piece.mesh = box
		piece.material_override = _material_for(cover_material, tint)
		piece.position = Vector3(along if long_x else 0.25 * ((i % 2) * 2 - 1), -size.y / 2.0 + box.size.y / 2.0, 0.25 * ((i % 2) * 2 - 1) if long_x else along)
		piece.rotation.y = 0.4 * i
		rubble.add_child(piece)
	ImpactEffects.spawn(get_tree(), global_position, Vector3.UP, ImpactEffects.Kind.CONCRETE)
	NoiseSystem.emit_noise(global_position, 16.0, null, &"explosion")
	broken.emit()


## A melee swing by `actor` that hit nobody lands on a whole secret wall in front of it within reach.
## True if it did.
static func strike_near(actor: Actor, damage: float) -> bool:
	var facing := actor.vision_facing()
	for node in actor.get_tree().get_nodes_in_group("secret_walls"):
		var wall := node as SecretWall
		if wall == null or wall.is_broken:
			continue
		var to := Vector2(wall.global_position.x - actor.global_position.x, wall.global_position.z - actor.global_position.z)
		if to.length() > actor.melee_reach() + MELEE_SLACK + maxf(wall.size.x, wall.size.z) / 2.0:
			continue
		if to.length() > 0.05 and absf(rad_to_deg(facing.angle_to(to))) > MELEE_ARC:
			continue
		wall.take_damage(damage)
		return true
	return false


## A blast of `damage` at `at` with `radius`: whole secret walls within it take damage, falling off with
## distance.
static func blast(tree: SceneTree, at: Vector3, radius: float, damage: float) -> void:
	for node in tree.get_nodes_in_group("secret_walls"):
		var wall := node as SecretWall
		if wall == null or wall.is_broken:
			continue
		var distance := maxf(wall.global_position.distance_to(at) - maxf(wall.size.x, wall.size.z) / 2.0, 0.0)
		if distance < radius:
			wall.take_damage(damage * (1.0 - distance / radius))


## Dark cracks across both faces: a fixed fan of thin strips, so every secret wall looks the same.
func _add_cracks() -> void:
	var long_x := size.x >= size.z
	var material := StandardMaterial3D.new()
	material.albedo_color = CRACK_COLOR
	material.roughness = 1.0
	var strips := [[0.0, 0.2, 1.1, 0.5], [-0.25, 0.55, 0.8, -0.7], [0.3, -0.1, 0.7, 1.1], [-0.1, -0.45, 0.9, -0.2], [0.35, 0.65, 0.5, 0.3]]
	for face in [-1.0, 1.0]:
		for strip: Array in strips:
			var crack := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(float(strip[2]), 0.05, 0.02)
			crack.mesh = box
			crack.material_override = Cutaway.material_for(material)  # Cut with the wall round the player.
			var depth := (size.z if long_x else size.x) / 2.0 + 0.012
			var across := float(strip[0]) * (size.x if long_x else size.z) * 0.5
			var up := float(strip[1]) * size.y * 0.35
			if long_x:
				crack.position = Vector3(across, up, depth * face)
				crack.rotation = Vector3(0, 0, float(strip[3]))
			else:
				crack.position = Vector3(depth * face, up, across)
				crack.rotation = Vector3(float(strip[3]), PI / 2.0, 0)
			add_child(crack)
