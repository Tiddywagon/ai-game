class_name BreakableProp
extends Node3D
## A generated floor's destructible prop (DESIGN.md §5.2 "Props and hazards"; plan E22c), its kind from
## data/props/ (RoomProps): an exploding barrel, a crate of junk, or whatever a new file describes.
## Solid: a StaticBody3D on the world layer (you, the AI and thrown things bump into it; the builder bakes
## a tall blocker for it out of the navigation mesh, so the AI walk round it), and a hit column on the
## hitbox layer HIT_HEIGHT tall, so a level round at gun height strikes a knee-high barrel (Projectiles:
## wood lets the round on through weaker, by the wood rules; metal stops it). Rounds, blasts (any
## explosion: blast()) and melee (strike_near()) take its health; at none it goes:
## - "explode": first its fuse (the barrel flashes and hisses and its blast's reach shows as a ring on the
##   floor for "fuse" seconds, "chain_fuse" when another blast set it off), then the blast: everyone within
##   "radius" not behind something solid is hurt, the player too, "damage" at the middle down to "edge" of
##   it at the rim, the kill credited to whoever set it off; it sets off the props in its reach (a chain of
##   barrels), opens cracked walls, shakes and flashes like any blast (SpecialFx) and is heard.
## - "breaks": it splinters into debris and drops its items, rolled from its loot table and seeded by the
##   floor, the room and the prop (loot_seed), where it stood.

## A prop went off, or broke (its drops on the floor).
signal exploded(at: Vector3)
signal broke(drops: Array)

## Meta on its hit column and body pointing back at it (Projectiles).
const META := &"breakable_prop"
const GROUP := &"breakable_props"
## The hit column's height (a level round flies at about 1.3 m).
const HIT_HEIGHT := 1.9
## Metres a melee swing reaches past the actor's reach to strike one.
const MELEE_SLACK := 0.4
## The scorch a blast leaves on the floor.
const SCORCH_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
void fragment() {
	float d = length(UV * 2.0 - 1.0);
	ALBEDO = vec3(0.05, 0.04, 0.03);
	ALPHA = smoothstep(1.0, 0.25, d) * 0.8;
}
"""
const RING_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, cull_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.3, 0.1, 1.0);
uniform float pulse = 0.0;
void fragment() {
	float d = length(UV * 2.0 - 1.0);
	float ring = smoothstep(1.0, 0.94, d) * smoothstep(0.86, 0.94, d);
	float fill = smoothstep(1.0, 0.2, d) * 0.18;
	ALBEDO = tint.rgb;
	ALPHA = (ring * 0.9 + fill) * (0.45 + 0.55 * pulse) * tint.a;
}
"""

## Its kind (a data/props file's name) and that file's entry.
@export var kind := "barrel"
## Seeds its drops (FloorBuilder: the floor, the room and the prop).
@export var loot_seed := 1
var entry := {}
var health := 1.0
## Gone: blown up or broken.
var is_gone := false
## Seconds until it blows (-1: not lit).
var fuse_left := -1.0
## Who set it off (the blast's credit), null if no one.
var lit_by: Actor
## What it dropped when it broke.
var drops: Array[LootPickup] = []

var _body: StaticBody3D
var _column: Area3D
var _look: Node3D
var _material: StandardMaterial3D
var _ring: MeshInstance3D
var _ring_material: ShaderMaterial
var _hiss: AudioStreamPlayer3D
var _time := 0.0


func _ready() -> void:
	add_to_group(GROUP)
	set_process(false)  # Only while its fuse burns.
	entry = RoomProps.prop(kind)
	health = PmcAi.number(entry, "health", 30.0)
	var size := RoomProps.size_of(kind)
	var barrel := str(entry.get("look", "crate")) == "barrel"
	_body = StaticBody3D.new()
	_body.name = "Body"
	_body.collision_layer = Actor.WORLD_MASK
	_body.collision_mask = 0
	_body.set_meta("cover_material", cover_material())
	_body.set_meta(META, self)
	_body.add_child(_shape(size, barrel, size.y))
	add_child(_body)
	_column = Area3D.new()
	_column.name = "HitColumn"
	_column.collision_layer = Actor.HITBOX_MASK
	_column.collision_mask = 0
	_column.monitoring = false
	_column.set_meta(META, self)
	_column.add_child(_shape(size, barrel, HIT_HEIGHT))
	add_child(_column)
	_look = Node3D.new()
	_look.name = "Look"
	add_child(_look)
	_material = StandardMaterial3D.new()
	_material.albedo_color = RoomProps.color_of(entry, "color", Color(0.5, 0.4, 0.3))
	_material.roughness = 0.6 if barrel else 0.9
	_material.metallic = 0.3 if barrel else 0.0
	var accent := StandardMaterial3D.new()
	accent.albedo_color = RoomProps.color_of(entry, "accent", Color(0.9, 0.8, 0.2))
	accent.roughness = 0.7
	if barrel:
		var drum := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = size.x / 2.0
		cylinder.bottom_radius = size.x / 2.0
		cylinder.height = size.y
		cylinder.radial_segments = 14
		drum.mesh = cylinder
		drum.material_override = _material
		drum.position.y = size.y / 2.0
		_look.add_child(drum)
		for band_y: float in [0.22, 0.78]:  # Hazard bands, and a lid you see from above.
			var band := MeshInstance3D.new()
			var ring := CylinderMesh.new()
			ring.top_radius = size.x / 2.0 + 0.015
			ring.bottom_radius = size.x / 2.0 + 0.015
			ring.height = 0.09
			ring.radial_segments = 14
			band.mesh = ring
			band.material_override = accent
			band.position.y = size.y * band_y
			_look.add_child(band)
		var lid := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = size.x * 0.22
		disc.bottom_radius = size.x * 0.22
		disc.height = 0.02
		lid.mesh = disc
		lid.material_override = accent
		lid.position = Vector3(size.x * 0.12, size.y + 0.01, 0.0)
		_look.add_child(lid)
	else:
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		box.mesh = mesh
		box.material_override = _material
		box.position.y = size.y / 2.0
		_look.add_child(box)
		for slat_x: float in [-0.32, 0.32]:  # Dark slats across the top and sides.
			var slat := MeshInstance3D.new()
			var slat_mesh := BoxMesh.new()
			slat_mesh.size = Vector3(0.08, size.y + 0.02, size.z + 0.02)
			slat.mesh = slat_mesh
			slat.material_override = accent
			slat.position = Vector3(size.x * slat_x, size.y / 2.0, 0.0)
			_look.add_child(slat)


## Its material (wood lets rounds on through weaker).
func cover_material() -> CoverBox.CoverMaterial:
	return RoomProps.MATERIALS.get(str(entry.get("material", "wood")), CoverBox.CoverMaterial.WOOD)


## Its body's and hit column's RIDs (a round that struck it won't strike it again).
func rids() -> Array[RID]:
	var result: Array[RID] = []
	for node: CollisionObject3D in [_body, _column]:
		if is_instance_valid(node):
			result.append(node.get_rid())
	return result


## True if it blows up (an "explode" kind).
func explodes() -> bool:
	return entry.has("explode")


## Its blast's reach (0 if it doesn't explode).
func blast_radius() -> float:
	return PmcAi.number(PmcAi.dict(entry.get("explode")), "radius", 0.0)


## True while its fuse burns.
func is_lit() -> bool:
	return fuse_left >= 0.0


## Takes `amount` of damage from `by` (null: no one); `from_blast`: another blast did it (a barrel then
## lights its shorter chain fuse). At none it goes: lit, or broken.
func take_damage(amount: float, by: Actor = null, from_blast := false) -> void:
	if is_gone or amount <= 0.0:
		return
	health -= amount
	if health > 0.0:
		_flash_hit()
		return
	if explodes():
		light(by, from_blast)
	else:
		break_apart()


## Lights its fuse (a barrel): "fuse" seconds, "chain_fuse" set off by a blast; `by` gets the blast's credit.
## Already lit, a chain only shortens it.
func light(by: Actor = null, from_blast := false) -> void:
	if is_gone or not explodes():
		return
	var blast := PmcAi.dict(entry.get("explode"))
	var fuse := PmcAi.number(blast, "chain_fuse" if from_blast else "fuse", 0.5)
	if is_lit():
		fuse_left = minf(fuse_left, fuse)
		return
	fuse_left = fuse
	if by:
		lit_by = by
	_show_ring()
	var hiss: Variant = blast.get("fuse_sound")
	if hiss is Array:
		_hiss = AudioStreamPlayer3D.new()
		_hiss.stream = ChestLook.sound(hiss)
		_hiss.bus = &"Effects"
		_hiss.unit_size = 8.0
		_hiss.max_distance = 40.0
		add_child(_hiss)
		_hiss.play()
	set_process(true)


func _process(delta: float) -> void:
	if not is_lit() or is_gone:
		set_process(false)
		return
	_time += delta
	fuse_left -= delta
	var fast := 6.0 + 18.0 * (1.0 - clampf(fuse_left / maxf(PmcAi.number(PmcAi.dict(entry.get("explode")), "fuse", 0.8), 0.05), 0.0, 1.0))
	var on := sin(_time * fast * TAU / 2.0) > 0.0  # The fuse flash, faster as it burns down.
	_material.emission_enabled = true
	_material.emission = Color(1.0, 0.85, 0.35) if on else Color(0.35, 0.05, 0.0)
	_material.emission_energy_multiplier = 2.4 if on else 0.6
	if _ring_material:
		_ring_material.set_shader_parameter("pulse", 1.0 if on else 0.3)
	if fuse_left <= 0.0:
		explode()


## Blows up now (the fuse done): the blast, the chain, the flash; it's gone.
func explode() -> void:
	if is_gone:
		return
	is_gone = true
	fuse_left = -1.0
	var blast := PmcAi.dict(entry.get("explode"))
	var radius := PmcAi.number(blast, "radius", 3.0)
	var damage := PmcAi.number(blast, "damage", 100.0)
	var edge := PmcAi.number(blast, "edge", 0.3)
	var at := global_position + Vector3.UP * RoomProps.size_of(kind).y * 0.5
	var by := lit_by if is_instance_valid(lit_by) else null
	_remove_solid()
	SecretWall.blast(get_tree(), at, radius, damage)
	var space := get_world_3d().direct_space_state
	var name_text := str(entry.get("name", "Barrel"))
	for node in get_tree().get_nodes_in_group("actors"):
		var actor := node as Actor
		if actor == null or actor.is_dead:
			continue
		var chest := actor.chest_point()
		var distance := chest.distance_to(at)
		if distance > radius:
			continue
		var query := PhysicsRayQueryParameters3D.create(at, chest, Actor.WORLD_MASK)
		if not space.intersect_ray(query).is_empty():
			continue  # Behind something solid.
		var hurt := damage * lerpf(1.0, edge, distance / radius)
		actor.take_blow(hurt, by, "explosion", name_text, chest)
		if by and by != actor:
			by.on_hit_landed(actor, hurt, chest)
		actor.on_bullet_near(by)
	blast_props(get_tree(), at, radius, damage, by, self)
	SpecialFx.blast(get_tree(), at, radius, RoomProps.color_of(entry, "accent", Color(1.0, 0.6, 0.2)))
	ChestLook.play(get_parent() as Node3D, ChestLook.sound(blast.get("sound", [])))
	NoiseSystem.emit_noise(at, PmcAi.number(blast, "noise", 40.0), by, &"explosion")
	exploded.emit(at)
	_scorch()
	queue_free()


## Breaks now (a crate): splinters, debris and its items on the floor; it's gone.
func break_apart() -> void:
	if is_gone:
		return
	is_gone = true
	var breaks := PmcAi.dict(entry.get("breaks"))
	_remove_solid()
	var rng := RandomNumberGenerator.new()
	rng.seed = loot_seed
	var table := load(str(breaks.get("loot_table", ""))) as LootTable if ResourceLoader.exists(str(breaks.get("loot_table", ""))) else null
	var rolled: Array[ItemInstance] = table.roll_items(rng) if table else []
	var parent := get_parent() as Node3D
	for i in rolled.size():
		var pickup := LootPickup.new()
		pickup.name = "%sDrop%d" % [name, i]
		pickup.item = rolled[i]
		var angle := TAU * (float(i) / maxf(rolled.size(), 1.0)) + 0.6
		pickup.position = position + Vector3(cos(angle), 0.0, sin(angle)) * 0.35 * (1.0 if rolled.size() > 1 else 0.0)
		parent.add_child(pickup)
		drops.append(pickup)
	var size := RoomProps.size_of(kind)
	for i in int(PmcAi.number(breaks, "debris", 5.0)):  # Splintered boards lying where it stood.
		var plank := MeshInstance3D.new()
		var plank_mesh := BoxMesh.new()
		plank_mesh.size = Vector3(size.x * rng.randf_range(0.35, 0.7), 0.04, 0.1)
		plank.mesh = plank_mesh
		plank.material_override = _material
		plank.position = position + Vector3(rng.randf_range(-0.6, 0.6), 0.03, rng.randf_range(-0.6, 0.6))
		plank.rotation.y = rng.randf_range(0.0, PI)
		plank.name = "%sDebris%d" % [name, i]
		parent.add_child(plank)
	ChestLook.play(parent, ChestLook.sound(breaks.get("sound", [])))
	ImpactEffects.spawn(get_tree(), global_position + Vector3.UP * size.y * 0.6, Vector3.UP, ImpactEffects.Kind.WOOD)
	NoiseSystem.emit_noise(global_position, PmcAi.number(breaks, "noise", 14.0), null, &"break")
	broke.emit(drops)
	queue_free()


## Blast damage to the props within `radius` of `at` (any explosion: a grenade, a round's blast, a
## barrel): `damage` falling off to nothing at the rim, from `by`; a barrel set off this way lights its
## chain fuse. `except`: the one that went off.
static func blast_props(tree: SceneTree, at: Vector3, radius: float, damage: float, by: Actor = null, except: BreakableProp = null) -> void:
	for node in tree.get_nodes_in_group(GROUP):
		var prop := node as BreakableProp
		if prop == null or prop == except or prop.is_gone:
			continue
		var distance := (prop.global_position + Vector3.UP * 0.5).distance_to(at)
		if distance < radius:
			prop.take_damage(maxf(damage * (1.0 - distance / radius), 1.0), by, true)


## A melee swing by `actor` strikes the nearest prop in front within reach (no actor in reach): true if
## one was.
static func strike_near(actor: Actor, damage: float) -> bool:
	var facing := actor.vision_facing()
	var best: BreakableProp = null
	var best_distance := INF
	for node in actor.get_tree().get_nodes_in_group(GROUP):
		var prop := node as BreakableProp
		if prop == null or prop.is_gone:
			continue
		var to := Vector2(prop.global_position.x - actor.global_position.x, prop.global_position.z - actor.global_position.z)
		var reach := actor.melee_reach() + MELEE_SLACK + RoomProps.size_of(prop.kind).x / 2.0
		if to.length() > reach or to.length() >= best_distance:
			continue
		if to.length() > 0.05 and absf(rad_to_deg(facing.angle_to(to))) > SecretWall.MELEE_ARC:
			continue
		best = prop
		best_distance = to.length()
	if best == null:
		return false
	best.take_damage(damage, actor)
	return true


## The props of `tree` (the live ones).
static func live(tree: SceneTree) -> Array[BreakableProp]:
	var result: Array[BreakableProp] = []
	for node in tree.get_nodes_in_group(GROUP):
		if node is BreakableProp and not (node as BreakableProp).is_gone:
			result.append(node)
	return result


func _shape(size: Vector3, round_shape: bool, height: float) -> CollisionShape3D:
	var shape := CollisionShape3D.new()
	if round_shape:
		var cylinder := CylinderShape3D.new()
		cylinder.radius = size.x / 2.0
		cylinder.height = height
		shape.shape = cylinder
	else:
		var box := BoxShape3D.new()
		box.size = Vector3(size.x, height, size.z)
		shape.shape = box
	shape.position.y = height / 2.0
	return shape


## Its body and hit column go (nothing more to strike or bump).
func _remove_solid() -> void:
	remove_from_group(GROUP)
	for node: Node in [_body, _column]:
		if is_instance_valid(node):
			node.queue_free()


## A short flash where a hit lands.
func _flash_hit() -> void:
	if is_lit():
		return
	_material.emission_enabled = true
	_material.emission = Color(1.0, 0.9, 0.7)
	_material.emission_energy_multiplier = 0.8
	var tween := create_tween()
	tween.tween_property(_material, "emission_energy_multiplier", 0.0, 0.12)


## Its blast's reach on the floor while the fuse burns: a pulsing ring (over walls' feet, under you).
func _show_ring() -> void:
	var radius := blast_radius()
	if radius <= 0.0 or _ring:
		return
	_ring = MeshInstance3D.new()
	_ring.name = "BlastRing"
	var plane := PlaneMesh.new()
	plane.size = Vector2(radius * 2.0, radius * 2.0)
	_ring.mesh = plane
	_ring_material = ShaderMaterial.new()
	_ring_material.shader = Shader.new()
	_ring_material.shader.code = RING_SHADER
	_ring_material.set_shader_parameter("tint", Color(1.0, 0.35, 0.1, 1.0))
	_ring.material_override = _ring_material
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.04
	add_child(_ring)


## A scorch mark where it blew.
func _scorch() -> void:
	var parent := get_parent() as Node3D
	if parent == null:
		return
	var mark := MeshInstance3D.new()
	mark.name = "%sScorch" % name
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.6, 1.6)
	mark.mesh = plane
	var material := ShaderMaterial.new()  # A soft round burn, darkest in the middle.
	material.shader = Shader.new()
	material.shader.code = SCORCH_SHADER
	mark.material_override = material
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.position = position + Vector3.UP * 0.015
	parent.add_child(mark)
