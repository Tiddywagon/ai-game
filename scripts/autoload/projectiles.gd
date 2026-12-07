extends Node3D
## Autoload "Projectiles": every gunshot is a visible projectile (DESIGN.md §13.4). The player's and every
## AI's guns fire through fire() (Weapon.pull_trigger()); there is no hitscan left for guns. Rounds are
## pooled data, not nodes: each physics tick moves every live round by its speed and sweeps a ray from
## where it was to where it is against walls, cover and actor hitboxes (WORLD and HITBOX layers, so
## cover added at runtime counts at once). Walls and cover stop it (wood lets rounds with enough
## penetration through, weaker); armor and the body part come from where it lands on the hitbox
## (Actor.take_hit(), ArmorRules); damage falls off over its range (Ballistics.damage_kept()); a rolling
## actor in i-frames (Actor.is_dodging()) lets it pass. It lives until it has flown its range (range ÷
## speed). Drawn in batches (two MultiMeshes): a glowing core with a soft halo and a fading trail,
## coloured by who fired (ProjectileTable.color()), so incoming fire is always readable. Walls never hide
## them: they draw over everything, a little fainter where something stands in front (camera.json
## projectiles behind; DESIGN.md §13.6).
## At fire time the shot is heard (NoiseSystem) and everyone near its line is told they're under fire
## (Actor.on_bullet_near(): AI react to the shot as before).
## Speeds, sizes, patterns, colours and the live budget are in data/config/projectiles.json.

## A round stopped or ran out of range (tests listen; nothing in the game needs it).
signal round_ended(round: RefCounted)

## A var, not a const, so values changed while the game runs are read as they are (CombatFx.config).
var config: CombatConfig = preload("res://data/config/combat.tres")
## Most surfaces (wood, near misses, rolling actors) one round can pass in one tick before it's spent.
const MAX_SURFACES := 6

## Rounds draw over walls (no depth test): where the depth buffer shows something nearer the camera than
## the round, at `behind` of their strength (camera.json projectiles behind; DESIGN.md §13.6).
const BEHIND_CODE := """
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float behind = 0.7;
float shown(vec2 screen_uv, vec3 vertex, mat4 inv_projection) {
	float depth = texture(depth_texture, screen_uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, depth);
#endif
	vec4 seen = inv_projection * vec4(ndc, 1.0);
	return seen.z / seen.w > vertex.z + 0.05 ? behind : 1.0;
}
"""
const CORE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, shadows_disabled, cull_back;
#BEHIND
void fragment() {
	ALBEDO = mix(COLOR.rgb, vec3(1.0), 0.55) * 1.6;
	ALPHA = shown(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
}
"""
const HALO_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, cull_back;
#BEHIND
void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = COLOR.rgb * 1.4;
	ALPHA = 0.95 * facing * facing * shown(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
}
"""
const TRAIL_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, cull_disabled;
#BEHIND
void fragment() {
	float along = 1.0 - UV.y;
	float edge = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = COLOR.rgb * 1.4;
	ALPHA = along * sqrt(along) * edge * shown(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
}
"""


## One round in flight.
class Round:
	extends RefCounted
	var shooter: Actor
	var position := Vector3.ZERO
	var direction := Vector3.FORWARD
	var speed := 30.0
	var origin := Vector3.ZERO
	var travelled := 0.0
	var reach := 100.0
	var damage := 0.0
	var penetration := 0.0
	var energy := 1.0
	var ammo: ItemData
	var gun: WeaponData
	var trick := false
	var exclude: Array[RID] = []
	var passed_through := 0
	var size := 0.08
	var color := Color.WHITE
	var trail_color := Color.WHITE
	var trail := 1.4
	## What it hit (null while flying or for a wall) and where it ended.
	var hit: Actor
	var outcome := {}
	var ended := false


## Rounds fired so far, and the most alive at once (the combat suite reads them).
var fired := 0
var peak_live := 0
## Microseconds the last physics tick's update took.
var last_update_usec := 0
var _live: Array[Round] = []
var _query := PhysicsRayQueryParameters3D.new()
var _scene: Node
var _draw := true
var _bodies: MultiMeshInstance3D
var _trails: MultiMeshInstance3D


func _ready() -> void:
	_query.collision_mask = Actor.WORLD_MASK | Actor.HITBOX_MASK
	_query.collide_with_areas = true
	_draw = DisplayServer.get_name() != "headless"
	_bodies = _make_layer("Rounds", _round_mesh())
	_trails = _make_layer("Trails", _trail_mesh())


## Fires one round from `shooter` at `origin` (the body's centre line at gun height) along `direction`.
## `muzzle` is where it shows leaving the gun. The gun (`gun`, the stats it's fired with) and the round
## (`ammo`) set its speed and size (ProjectileTable), its range and energy (WeaponStats.shot_speed()),
## its damage (the round's × `damage_multiplier`, a 360 trick shot's bonus, × CombatConfig.
## bullet_damage_scale, × pellet_damage_scale for a shot shell's pellets) and penetration. `sound`: the
## shot is heard (a shot shell's first pellet only). `trick`: a 360 trick shot (its hits count as one).
## `speed_scale` and `size_scale` multiply the speed and size (a line pattern's later rounds, an enemy
## pattern's: EnemyGunner). Returns the round.
func fire(shooter: Actor, origin: Vector3, direction: Vector3, ammo: ItemData, muzzle: Vector3, gun: WeaponData = null,
		damage_multiplier := 1.0, sound := true, trick := false, speed_scale := 1.0, size_scale := 1.0) -> Round:
	var config := shooter.config
	var velocity := WeaponStats.shot_speed(gun, ammo)
	var by_player := shooter.is_in_group("player")
	var shot := Round.new()
	shot.shooter = shooter
	shot.origin = origin
	shot.position = origin
	shot.direction = direction.normalized()
	shot.speed = ProjectileTable.speed(gun, ammo, by_player) * speed_scale
	shot.energy = minf(velocity / config.reference_velocity, 1.0)
	shot.reach = Ballistics.MAX_RANGE * clampf(velocity / config.reference_velocity, config.min_range_factor, 1.0)
	shot.damage = CombatBalance.round_damage(ammo, damage_multiplier, config)
	shot.penetration = float(ammo.stats.get("penetration", 20))
	shot.ammo = ammo
	shot.gun = gun
	shot.trick = trick
	shot.exclude = [shooter.get_rid(), shooter.hitbox_rid()]
	shot.size = ProjectileTable.size(gun, ammo) * size_scale
	var player := get_tree().get_first_node_in_group("player") as Actor
	var kind := "player" if by_player else ("hostile" if player and shooter.is_hostile(player) else "neutral")
	shot.color = ProjectileTable.color(kind)
	shot.trail_color = shot.color
	shot.trail = ProjectileTable.trail("length", 2.2)
	var tracer := str(ammo.stats.get("tracer", ""))
	if Ballistics.TRACER_COLORS.has(tracer):
		shot.trail_color = Ballistics.TRACER_COLORS[tracer]
		shot.trail = ProjectileTable.trail("tracer_length", 3.6)
	if get_tree().current_scene != _scene:
		clear()
		_scene = get_tree().current_scene
	_live.append(shot)
	if _live.size() > ProjectileTable.budget():
		_end(_live.pop_front())  # Over the budget: the oldest goes.
	fired += 1
	peak_live = maxi(peak_live, _live.size())
	# Heard, and felt along its line: everyone it will pass near knows they're under fire now.
	var path_end := _predicted_end(shooter, origin, shot.direction, shot.reach)
	Ballistics.warn_nearby(shooter, origin, path_end, config.tracer_warn_distance if tracer != "" else Ballistics.NEAR_MISS_DISTANCE, shot)
	if sound:
		var loudness := (gun.noise_multiplier if gun else 1.0) * float(ammo.stats.get("noise", 1.0))
		NoiseSystem.emit_noise(origin, config.gunshot_noise * loudness, shooter, &"gunshot")
	return shot


## Rounds in flight now.
func live_count() -> int:
	return _live.size()


## The rounds in flight (read only: E17b's AI reads them to dodge).
func live() -> Array[Round]:
	return _live


## Drops every round (a new scene, tests).
func clear() -> void:
	_live.clear()
	_bodies.multimesh.visible_instance_count = 0
	_trails.multimesh.visible_instance_count = 0


func _physics_process(delta: float) -> void:
	if _live.is_empty():
		return
	var started := Time.get_ticks_usec()
	if get_tree().current_scene != _scene:
		clear()
		return
	var space := get_world_3d().direct_space_state
	var kept: Array[Round] = []
	for shot in _live:
		if _advance(shot, space, delta):
			kept.append(shot)
		else:
			_end(shot)
	_live = kept
	last_update_usec = Time.get_ticks_usec() - started


func _process(_delta: float) -> void:
	if not _draw:
		return
	var count := mini(_live.size(), _bodies.multimesh.instance_count)
	var lead := Engine.get_physics_interpolation_fraction() * get_physics_process_delta_time()
	var bodies := _bodies.multimesh
	var trails := _trails.multimesh
	for i in count:
		var shot := _live[i]
		var flown := minf(shot.travelled + shot.speed * lead, shot.reach)
		var at := shot.origin + shot.direction * flown
		bodies.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * shot.size), at))
		bodies.set_instance_color(i, shot.color)
		var length := minf(shot.trail, flown)
		var side := shot.direction.cross(Vector3.UP)
		side = side.normalized() if not side.is_zero_approx() else Vector3.RIGHT
		var up := side.cross(shot.direction).normalized()
		var width := shot.size * 2.0 * ProjectileTable.trail("width", 0.9)
		trails.set_instance_transform(i, Transform3D(Basis(side * width, up, -shot.direction * length), at))
		trails.set_instance_color(i, shot.trail_color)
	bodies.visible_instance_count = count
	trails.visible_instance_count = count


## Moves `shot` one tick; false once it has stopped (a wall, cover, a body) or flown its range.
func _advance(shot: Round, space: PhysicsDirectSpaceState3D, delta: float) -> bool:
	if not is_instance_valid(shot.shooter):
		return false
	var step := minf(shot.speed * delta, shot.reach - shot.travelled)
	var from := shot.position
	var to := from + shot.direction * step
	for i in MAX_SURFACES:
		_query.from = from
		_query.to = to
		_query.exclude = shot.exclude
		var hit := space.intersect_ray(_query)
		if hit.is_empty():
			break
		var collider: Object = hit.collider
		if collider is Area3D:
			var target := (collider as Node).get_parent() as Actor
			if target == null or target.is_dead or target.body_part_at(hit.position, shot.origin) < 0:
				shot.exclude.append(hit.rid)  # Not a body, a corpse, or beside the head: flies on.
				from = hit.position
				continue
			if target.is_dodging():
				shot.exclude.append(hit.rid)  # Rolled through it.
				target.on_projectile_dodged(shot.shooter)
				from = hit.position
				continue
			shot.position = hit.position
			shot.travelled = shot.origin.distance_to(hit.position)
			_hit_actor(shot, target, hit)
			return false
		var material := Ballistics.material_of(collider)
		if collider.has_meta(FlipCover.META):
			(collider.get_meta(FlipCover.META) as FlipCover).struck()  # One of its hits.
		if collider.has_meta(SecretWall.META):
			(collider.get_meta(SecretWall.META) as SecretWall).take_damage(shot.damage)  # A floor's cracked wall.
		ImpactEffects.spawn(get_tree(), hit.position, hit.normal, ImpactEffects.kind_for(material))
		if material == CoverBox.CoverMaterial.WOOD and shot.penetration >= config.wood_min_penetration:
			shot.exclude.append(hit.rid)
			shot.damage *= minf(config.wood_damage_kept * shot.energy, 1.0)
			shot.penetration -= config.wood_penetration_loss
			shot.passed_through += 1
			from = hit.position
			continue
		shot.position = hit.position
		shot.travelled = shot.origin.distance_to(hit.position)
		return false
	shot.travelled += step
	shot.position = to
	return shot.travelled < shot.reach - 0.0001


## `shot` lands on `target` at `hit`: armor and the body part decide what it does (Actor.take_hit());
## an AI's round hitting another AI does EnemyPatterns.ai_vs_ai_damage() more;
## the shooter hears of it (on_hit_landed(), with the gun's trick-shot flag set as it was when the round
## left), the target flashes white, and the player's kills and headshots hit-stop.
func _hit_actor(shot: Round, target: Actor, hit: Dictionary) -> void:
	var shooter := shot.shooter
	var arriving := shot.damage * Ballistics.damage_kept(config, shot.origin.distance_to(hit.position), shot.reach)
	if shooter is Bot and target is Bot:
		arriving *= EnemyPatterns.ai_vs_ai_damage()  # AI against AI: their fights end sooner.
	var gun := shooter.weapon
	var was_trick := gun.firing_trick_shot
	gun.firing_trick_shot = shot.trick
	var outcome := target.take_hit(arriving, shooter, hit.position, ArmorRules.shot(shot.ammo, shot.penetration))
	if not outcome.is_empty():
		shooter.on_hit_landed(target, float(outcome.damage), hit.position, outcome)
	gun.firing_trick_shot = was_trick
	shot.hit = target
	shot.outcome = outcome
	var stopped: bool = not outcome.get("penetrated", true)
	ImpactEffects.spawn(get_tree(), hit.position, hit.normal, ImpactEffects.Kind.METAL if stopped else ImpactEffects.Kind.FLESH)
	target.flash_white(config.player_flash_strength if target.is_in_group("player") else config.flash_strength)
	if shooter.is_in_group("player") and not outcome.is_empty():
		if target.is_dead:
			CombatFx.hit_stop(config.hit_stop_kill)
		elif int(outcome.get("part", -1)) == BodyHealth.Part.HEAD:
			CombatFx.hit_stop(config.hit_stop_headshot)


func _end(shot: Round) -> void:
	shot.ended = true
	round_ended.emit(shot)


## Where a round fired from `origin` along `direction` would stop at the first wall within `reach` (for
## the under-fire warnings and the incoming glow, worked out once when it's fired).
func _predicted_end(shooter: Actor, origin: Vector3, direction: Vector3, reach: float) -> Vector3:
	var end := origin + direction * reach
	var query := PhysicsRayQueryParameters3D.create(origin, end, Actor.WORLD_MASK, [shooter.get_rid()])
	var hit := shooter.get_world_3d().direct_space_state.intersect_ray(query)
	return end if hit.is_empty() else hit.position


func _make_layer(layer_name: String, mesh: Mesh) -> MultiMeshInstance3D:
	var layer := MultiMeshInstance3D.new()
	layer.name = layer_name
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	layer.extra_cull_margin = 16384.0  # The instances are everywhere: never cull the batch.
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = ProjectileTable.budget() + 16
	multimesh.visible_instance_count = 0
	layer.multimesh = multimesh
	add_child(layer)
	return layer


## A round: a unit sphere (the bright core) inside a bigger one (the additive halo), two surfaces.
static func _round_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for part in [[1.0, CORE_SHADER], [2.2, HALO_SHADER]]:
		var sphere := SphereMesh.new()
		sphere.radius = part[0]
		sphere.height = part[0] * 2.0
		sphere.radial_segments = 10
		sphere.rings = 5
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sphere.get_mesh_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _over_walls(part[1]))
	return mesh


## A trail: a flat ribbon one unit wide (x) and long (z, from the round back), UV.y 0 at the round.
static func _trail_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(-0.5, 0, 1), Vector3(0.5, 0, 1)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 2, 1, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _over_walls(TRAIL_SHADER))
	return mesh


## A material from `code` that draws over walls (BEHIND_CODE), after the scene's other see-through
## things (CombatFx.OVER_WALLS).
static func _over_walls(code: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = code.replace("#BEHIND", BEHIND_CODE)
	material.set_shader_parameter("behind", CameraConfig.number("projectiles", "behind", 0.7))
	material.render_priority = CombatFx.OVER_WALLS
	return material
