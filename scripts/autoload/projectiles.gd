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
##
## Effect modules (DESIGN.md §6.9, §13.4.3; plan E21a): a special weapon's round carries its combined
## modules (EffectModules, set by arm()), and everything they do runs here on the same pooled data: it
## bounces off walls, pierces bodies, homes in on enemies, splits, chains lightning, flies out and back
## (boomerang), orbits its shooter, explodes, sticks in walls, pulls enemies and swallows or reflects
## enemy rounds, ricochets on a kill, knocks back, leaves burning trails and poison puddles (hazards) and
## flare light, puts statuses on what it hits (StatusEffects) and fires the shooter's on-hit and on-kill
## triggers (Actor.on_effect_trigger()). Beams (beam(): a continuous ray, ticked at the gun's fire rate)
## and hazards are their own light structures, drawn in batches too (two more MultiMeshes). The trigger
## "slow time" (slow_time()) slows enemy rounds here (and enemies' movement: Actor). The budget holds with
## all of it: 400 live rounds, under 3 ms a tick (tests/combat_test.gd and tests/special_weapons_test.gd
## measure it, the second with bouncing, homing, splitting, orbiting rounds and beams in the mix).
## Relics and synergies (DESIGN.md §6.10; plan E21b) add their modules to any gun's rounds the same way,
## and a few of their own: through cover (ghost), ricochets through walls (phase), a shock that arcs on
## (chain_plus), a status that spreads (spread), frozen kills that shatter (shatter), free bounces for a
## while and more damage per bounce (bounce_window, bounce_damage).

## A round stopped or ran out of range (tests listen; nothing in the game needs it).
signal round_ended(round: RefCounted)
## An effect round exploded at `at` (tests listen).
signal exploded(at: Vector3, radius: float)
## A frozen enemy shattered at `at` (EffectModules "shatter").
signal shattered(at: Vector3, radius: float)

## A var, not a const, so values changed while the game runs are read as they are (CombatFx.config).
var config: CombatConfig = preload("res://data/config/combat.tres")
## Most surfaces (wood, near misses, rolling actors) one round can pass in one tick before it's spent.
const MAX_SURFACES := 6
## Ticks between a homing round's looks for the nearest enemy (twice as many while it has one).
const HOME_RETARGET_TICKS := 6
## Where a returning boomerang is caught (metres from its shooter).
const CATCH_DISTANCE := 0.8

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
## A beam or a lightning arc: even along its length, a bright core fading to the edges.
const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, cull_disabled;
#BEHIND
void fragment() {
	float edge = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = mix(COLOR.rgb, vec3(1.0), edge * edge * 0.6) * 1.5;
	ALPHA = edge * sqrt(edge) * COLOR.a * shown(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
}
"""
## A hazard on the ground (a burning patch, a poison puddle): a soft disc in its status colour. Mixed,
## not added, so a burning trail's overlapping patches stay orange instead of adding up to white.
const HAZARD_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, cull_disabled;
void fragment() {
	float d = length(UV * 2.0 - 1.0);
	float ring = smoothstep(1.0, 0.82, d) * (0.3 + 0.7 * smoothstep(0.55, 0.95, d));
	ALBEDO = COLOR.rgb;
	ALPHA = ring * COLOR.a * 0.7;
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
	## Fired by the player.
	var by_player := false
	## Its effect modules (EffectModules.combine(); empty for an ordinary round) and their state: wall
	## bounces and bodies (-1: all) and ricochets left, the bodies it hit (so a piercing round hits each once
	## a leg), its homing target, where it splits, the boomerang's leg, its orbit, seconds stuck in a wall,
	## where it drops its next trail hazard, the floor's height under it and whether it just exploded.
	var fx := {}
	var bounces := 0
	var pierces := 0
	var ricochets := 0
	var struck: Array[Actor] = []
	var home_target: Actor
	var home_ticks := 0
	var split_at := -1.0
	var returning := false
	var orbit_angle := 0.0
	var orbit_left := 0.0
	var orbit_rehit := 0.0
	var stuck := 0.0
	var trail_next := INF
	var ground_y := 0.0
	var blasted := false
	## Hits it landed (a piercing round can land several).
	var hits := 0
	## The modules' numbers read once when it's armed (arm()), so a tick doesn't look them up: homing in
	## degrees a second (0: none), a boomerang's outward metres (0: none), the orbit's radius (0: none)
	## and speed in radians a second, and whether it pulls, and pulls or reflects enemy rounds.
	var home_rate := 0.0
	var boomerang_out := 0.0
	var orbit_radius := 0.0
	var orbit_speed := 0.0
	var pulls := false
	var grabs := false
	## Its homing looks for a target on its first tick, then every HOME_RETARGET_TICKS (twice that while it
	## has one), in a phase of its own (so a volley's rounds don't all look on the same tick).
	var home_phase := 0
	var home_phased := false
	## Relics' and synergies' (DESIGN.md §6.10): it passes through cover (ghost), a ricochet flies through
	## walls (phase; through_walls once it has), and its wall bounces so far (bounce_damage).
	var ghost := false
	var phase := false
	var through_walls := false
	var bounced := 0


## Rounds fired so far, and the most alive at once (the combat suite reads them).
var fired := 0
var peak_live := 0
## Microseconds the last physics tick's update took (rounds, beams and hazards).
var last_update_usec := 0
## Seconds of the trigger "slow time" left: enemy rounds fly (and enemies move) at its factor.
var slow_left := 0.0
var _live: Array[Round] = []
## Rounds made this tick (a split): they join the live ones after it.
var _spawned: Array[Round] = []
var _query := PhysicsRayQueryParameters3D.new()
var _scene: Node
var _draw := true
var _bodies: MultiMeshInstance3D
var _trails: MultiMeshInstance3D
var _beam_layer: MultiMeshInstance3D
var _hazard_layer: MultiMeshInstance3D
## Drawn beams and lightning arcs: {"from", "to", "color", "life", "width"}.
var _beams: Array[Dictionary] = []
## Hazards on the ground: {"at", "radius", "status", "left", "shooter", "tick", "color"}.
var _hazards: Array[Dictionary] = []
## Flare lights where flare rounds landed: [{"light": OmniLight3D, "left", "time", "energy"}].
var _lights: Array[Dictionary] = []
## The player's enemies this tick (homing, chains, ricochets look here), and the frame it was made.
var _enemies: Array[Actor] = []
## Their chest points this tick (homing reads them).
var _enemy_chests := PackedVector3Array()
var _enemies_frame := -1
## Chest points looked up this tick, by actor: 400 homing rounds on a handful of targets ask for the
## same few points every tick (Actor.chest_point() reads the body's transform and its hitbox each time).
var _chests_now := {}
## The body being hit was frozen before the hit (a round with "shatter": _hit_actor()).
var _was_frozen := false
## EffectModules numbers read once a tick: homing's range and cone (as a cosine), an orbit's re-hit time.
var _home_range := 16.0
## Impact bursts still to show this tick (ImpactEffects keeps POOL_SIZE of each kind: more in one tick
## would only restart the same ones).
var _impacts_left := 0
## Enemy rounds' speed × this tick (slow time), and whether a pulling or reflecting round flies.
var _slow_factor := 1.0
var _grabbing := false
## Homing rounds armed so far (each gets the next phase of HOME_RETARGET_TICKS).
var _armed := 0
var _home_cos := 0.0
var _orbit_rehit := 0.35
var _hazard_clock := 0.0


func _ready() -> void:
	_query.collision_mask = Actor.WORLD_MASK | Actor.HITBOX_MASK
	_query.collide_with_areas = true
	_draw = DisplayServer.get_name() != "headless"
	_bodies = _make_layer("Rounds", _round_mesh(), ProjectileTable.budget() + 16)
	_trails = _make_layer("Trails", _ribbon_mesh(TRAIL_SHADER), ProjectileTable.budget() + 16)
	_beam_layer = _make_layer("Beams", _ribbon_mesh(BEAM_SHADER), int(EffectModules.group("beam", "cap", 48.0)) + 16)
	_hazard_layer = _make_layer("Hazards", _hazard_mesh(), int(EffectModules.group("hazards", "cap", 64.0)) + 8)


## Fires one round from `shooter` at `origin` (the body's centre line at gun height) along `direction`.
## `muzzle` is where it shows leaving the gun. The gun (`gun`, the stats it's fired with) and the round
## (`ammo`) set its speed and size (ProjectileTable), its range and energy (WeaponStats.shot_speed()),
## its damage (the round's × `damage_multiplier`, a 360 trick shot's bonus, × the gun's damage scale:
## CombatBalance.round_damage()) and penetration. `sound`: the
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
	shot.by_player = by_player
	shot.origin = origin
	shot.position = origin
	shot.direction = direction.normalized()
	shot.speed = ProjectileTable.speed(gun, ammo, by_player) * speed_scale
	shot.energy = minf(velocity / config.reference_velocity, 1.0)
	shot.reach = Ballistics.MAX_RANGE * clampf(velocity / config.reference_velocity, config.min_range_factor, 1.0)
	shot.damage = CombatBalance.round_damage(ammo, damage_multiplier, config, gun)
	shot.penetration = float(ammo.stats.get("penetration", 20))
	shot.ammo = ammo
	shot.gun = gun
	shot.trick = trick
	shot.exclude = [shooter.get_rid(), shooter.hitbox_rid()]
	shot.size = ProjectileTable.size(gun, ammo) * size_scale
	shot.ground_y = shooter.global_position.y
	var player := get_tree().get_first_node_in_group("player") as Actor
	var kind := "player" if by_player else ("hostile" if player and shooter.is_hostile(player) else "neutral")
	shot.color = ProjectileTable.color(kind)
	shot.trail_color = shot.color
	shot.trail = ProjectileTable.trail("length", 2.2)
	var tracer := str(ammo.stats.get("tracer", ""))
	if Ballistics.TRACER_COLORS.has(tracer):
		shot.trail_color = Ballistics.TRACER_COLORS[tracer]
		shot.trail = ProjectileTable.trail("tracer_length", 3.6)
	_check_scene()
	_add(shot)
	fired += 1
	# Heard, and felt along its line: everyone it will pass near knows they're under fire now.
	var path_end := _predicted_end(shooter, origin, shot.direction, shot.reach)
	Ballistics.warn_nearby(shooter, origin, path_end, config.tracer_warn_distance if tracer != "" else Ballistics.NEAR_MISS_DISTANCE, shot)
	if sound:
		var loudness := (gun.noise_multiplier if gun else 1.0) * float(ammo.stats.get("noise", 1.0))
		NoiseSystem.emit_noise(origin, config.gunshot_noise * loudness, shooter, &"gunshot")
	return shot


## Gives `shot` the effect modules `fx` (EffectModules.combine()) and, if `color` isn't clear, its own
## bullet colour (a special weapon's): it bounces, pierces, homes, splits, orbits... as they say.
func arm(shot: Round, fx: Dictionary, color := Color.TRANSPARENT) -> void:
	if color.a > 0.0:
		shot.color = color
		shot.trail_color = color.lerp(Color.WHITE, 0.15)
	if fx.is_empty():
		return
	shot.fx = fx
	shot.bounces = int(fx.get("bounce", 0))
	shot.pierces = int(fx.get("pierce", 0))
	shot.ricochets = int(fx.get("ricochet", 0))
	shot.home_rate = float(fx.get("home", 0.0))
	if shot.home_rate > 0.0:
		_armed += 1
		shot.home_phase = 1 + _armed % HOME_RETARGET_TICKS
	shot.pulls = fx.has("pull")
	shot.grabs = shot.pulls or fx.has("reflect")
	shot.ghost = fx.has("ghost")
	shot.phase = fx.has("phase")
	if shot.grabs:
		_grabbing = true
	if shot.trick and bool(PmcAi.dict(fx.get("trick")).get("pierce", false)):
		shot.pierces = -1  # The Golden 360's trick shot goes through everything in its line.
	if fx.has("split"):
		shot.split_at = maxf(PmcAi.number(fx.split, "after", 5.0), 0.5)
	if fx.has("trail"):
		shot.trail_next = maxf(PmcAi.number(fx.trail, "every", 2.0), 0.3)
	if fx.has("boomerang"):
		shot.boomerang_out = maxf(PmcAi.number(fx.boomerang, "out", 10.0), 0.5)
		shot.reach = shot.boomerang_out * 2.5 + 10.0
	if fx.has("orbit"):
		shot.orbit_radius = maxf(PmcAi.number(fx.orbit, "radius", 1.6), 0.2)
		shot.orbit_speed = deg_to_rad(PmcAi.number(fx.orbit, "speed", 240.0))  # Degrees a second in the data.
		var to_round := shot.position - _orbit_centre(shot)
		shot.orbit_angle = atan2(to_round.z, to_round.x) if Vector2(to_round.x, to_round.z).length() > 0.01 else atan2(shot.direction.z, shot.direction.x)
		shot.orbit_left = PmcAi.number(fx.orbit, "time", 3.0)
		shot.reach = INF


## A beam's tick (EffectModules "beam"): from `origin` (the body's centre line) along `direction`, the
## first body within the beam's range takes one round's damage of `ammo` from `gun` (× `damage_multiplier`),
## with the modules `fx` as a round's hit would (statuses, triggers; pierce goes on through), and a beam
## that splits sends that many short beams on from the hit. Drawn from `muzzle` in `color` until the next
## tick. Returns the bodies it hit.
func beam(shooter: Actor, origin: Vector3, direction: Vector3, ammo: ItemData, muzzle: Vector3, gun: WeaponData, fx: Dictionary,
		color: Color, damage_multiplier := 1.0) -> Array[Actor]:
	_check_scene()
	var shot := Round.new()
	shot.shooter = shooter
	shot.by_player = shooter.is_in_group("player")
	shot.origin = origin
	shot.position = origin
	shot.direction = direction.normalized()
	shot.reach = PmcAi.number(PmcAi.dict(fx.get("beam")), "range", 15.0)
	shot.damage = CombatBalance.round_damage(ammo, damage_multiplier, shooter.config, gun)
	shot.penetration = float(ammo.stats.get("penetration", 20))
	shot.ammo = ammo
	shot.gun = gun
	shot.fx = fx
	shot.pierces = int(fx.get("pierce", 0))
	shot.exclude = [shooter.get_rid(), shooter.hitbox_rid()]
	shot.color = color
	fired += 1
	var hit_bodies: Array[Actor] = []
	var end := _ray(shot, origin, origin + shot.direction * shot.reach, hit_bodies)
	_add_beam(muzzle, end, color, EffectModules.group("beam", "width", 0.16))
	var splits := int(PmcAi.number(PmcAi.dict(fx.get("beam")), "split", 0.0))
	if splits > 0 and not hit_bodies.is_empty():
		var first: Actor = hit_bodies[0]
		var at := first.chest_point()
		var arc := EffectModules.group("beam", "split_angle", 24.0)
		var split_range := PmcAi.number(PmcAi.dict(fx.get("beam")), "split_range", 7.0)
		var child_fx: Dictionary = fx.duplicate()
		child_fx.erase("beam")
		child_fx.erase("pierce")
		for i in splits:
			var angle := lerpf(-arc, arc, float(i) / maxf(splits - 1, 1)) if splits > 1 else 0.0
			var child := Round.new()
			child.shooter = shooter
			child.by_player = shot.by_player
			child.origin = at
			child.position = at
			child.direction = shot.direction.rotated(Vector3.UP, deg_to_rad(angle))
			child.reach = split_range
			child.damage = shot.damage * EffectModules.number("split_damage", 0.6)
			child.penetration = shot.penetration
			child.ammo = ammo
			child.gun = gun
			child.fx = child_fx
			child.exclude = [shooter.get_rid(), shooter.hitbox_rid(), first.hitbox_rid()]
			child.color = color
			var split_hits: Array[Actor] = []
			var child_end := _ray(child, at, at + child.direction * split_range, split_hits)
			_add_beam(at, child_end, color.lerp(Color.WHITE, 0.2), EffectModules.group("beam", "width", 0.16) * 0.7)
			hit_bodies.append_array(split_hits)
	return hit_bodies


## The trigger "slow time" (DESIGN.md §13.5.1): for `seconds`, rounds not fired by the player fly at
## StatusEffects.slow_time_factor() of their speed, and enemies move at it (Actor).
func slow_time(seconds: float) -> void:
	slow_left = maxf(slow_left, seconds)


## True while "slow time" is on.
func is_slowed() -> bool:
	return slow_left > 0.0


## Rounds in flight now.
func live_count() -> int:
	return _live.size()


## The rounds in flight (read only: E17b's AI reads them to dodge).
func live() -> Array[Round]:
	return _live


## Hazards on the ground now (read only; tests).
func hazards() -> Array[Dictionary]:
	return _hazards


## Beams and arcs drawn now (read only; tests).
func beams() -> Array[Dictionary]:
	return _beams


## Flare lights burning now.
func lights_count() -> int:
	return _lights.size()


## Drops every round, beam, hazard and flare light (a new scene, tests).
func clear() -> void:
	_live.clear()
	_spawned.clear()
	_beams.clear()
	_hazards.clear()
	for entry in _lights:
		if is_instance_valid(entry.light):
			entry.light.queue_free()
	_lights.clear()
	slow_left = 0.0
	for layer in [_bodies, _trails, _beam_layer, _hazard_layer]:
		layer.multimesh.visible_instance_count = 0


func _physics_process(delta: float) -> void:
	if _live.is_empty() and _beams.is_empty() and _hazards.is_empty() and _lights.is_empty() and slow_left <= 0.0:
		return
	var started := Time.get_ticks_usec()
	if get_tree().current_scene != _scene:
		clear()
		return
	slow_left = maxf(slow_left - delta, 0.0)
	var space := get_world_3d().direct_space_state
	var kept: Array[Round] = []
	var hostile: Array[Round] = []
	_impacts_left = ImpactEffects.POOL_SIZE
	_chests_now.clear()
	_home_range = EffectModules.number("home_range", 16.0)
	_home_cos = cos(deg_to_rad(EffectModules.number("home_cone", 100.0)))
	_orbit_rehit = EffectModules.number("orbit_rehit", 0.35)
	_slow_factor = StatusEffects.slow_time_factor() if slow_left > 0.0 else 1.0
	var any_grab := _grabbing  # A pulling or reflecting round flies: the enemy rounds near it.
	_grabbing = false
	if any_grab:
		for shot in _live:
			if not shot.by_player:
				hostile.append(shot)
	for shot in _live:
		if shot.ended:
			continue  # Swallowed by a pull this tick.
		if any_grab and shot.grabs:
			_grab(shot, hostile, delta)
		if _advance(shot, space, delta):
			kept.append(shot)
			if shot.grabs:
				_grabbing = true
		else:
			_end(shot)
	_live = kept
	if not _spawned.is_empty():  # Split rounds: over the budget, the oldest go (at once, not one by one).
		_live.append_array(_spawned)
		_spawned.clear()
		var excess := _live.size() - ProjectileTable.budget()
		if excess > 0:
			for i in excess:
				_end(_live[i])
			_live = _live.slice(excess)
		peak_live = maxi(peak_live, _live.size())
	_update_beams(delta)
	_update_hazards(delta)
	_update_lights(delta)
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
		var ahead := 0.0 if shot.stuck > 0.0 or shot.fx.has("orbit") else minf(_speed_of(shot) * lead, maxf(shot.reach - shot.travelled, 0.0))
		var at := shot.position + shot.direction * ahead
		bodies.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * shot.size), at))
		bodies.set_instance_color(i, shot.color)
		var length := minf(shot.trail, shot.travelled + ahead) if shot.stuck <= 0.0 else minf(shot.trail, 0.25)
		var side := shot.direction.cross(Vector3.UP)
		side = side.normalized() if not side.is_zero_approx() else Vector3.RIGHT
		var up := side.cross(shot.direction).normalized()
		var width := shot.size * 2.0 * ProjectileTable.trail("width", 0.9)
		trails.set_instance_transform(i, Transform3D(Basis(side * width, up, -shot.direction * maxf(length, 0.01)), at))
		trails.set_instance_color(i, shot.trail_color)
	bodies.visible_instance_count = count
	trails.visible_instance_count = count
	var beams := _beam_layer.multimesh
	var beam_count := mini(_beams.size(), beams.instance_count)
	for i in beam_count:
		var segment := _beams[i]
		var to: Vector3 = segment.to
		var along: Vector3 = to - segment.from
		var length := maxf(along.length(), 0.01)
		var heading := along / length
		var side := heading.cross(Vector3.UP)
		side = side.normalized() if not side.is_zero_approx() else Vector3.RIGHT
		var up := side.cross(heading).normalized()
		beams.set_instance_transform(i, Transform3D(Basis(side * float(segment.width), up, -heading * length), to))
		var shade: Color = segment.color
		shade.a = clampf(float(segment.life) / maxf(float(segment.time), 0.01), 0.0, 1.0)
		beams.set_instance_color(i, shade)
	beams.visible_instance_count = beam_count
	var discs := _hazard_layer.multimesh
	var disc_count := mini(_hazards.size(), discs.instance_count)
	for i in disc_count:
		var hazard := _hazards[i]
		var radius: float = hazard.radius
		discs.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(radius, 1.0, radius)), hazard.at + Vector3.UP * 0.03))
		var shade: Color = hazard.color
		shade.a = clampf(float(hazard.left) / 0.6, 0.0, 1.0) * 0.85
		discs.set_instance_color(i, shade)
	discs.visible_instance_count = disc_count


# --- Moving a round -----------------------------------------------------------------------------------

## The speed `shot` flies at now: an enemy's slower while "slow time" is on.
func _speed_of(shot: Round) -> float:
	return shot.speed * (StatusEffects.slow_time_factor() if slow_left > 0.0 and not shot.by_player else 1.0)


## Moves `shot` one tick; false once it has stopped (a wall, cover, a body) or flown its range.
func _advance(shot: Round, space: PhysicsDirectSpaceState3D, delta: float) -> bool:
	if not is_instance_valid(shot.shooter):
		return false
	if shot.stuck > 0.0:
		shot.stuck -= delta
		return shot.stuck > 0.0
	if not shot.fx.is_empty():
		if shot.orbit_radius > 0.0:
			return _orbit(shot, space, delta)
		if shot.home_rate > 0.0 or shot.boomerang_out > 0.0:
			_steer(shot, delta)
		if shot.pulls:
			_pull_actors(shot, delta)
	var step := minf(shot.speed * (1.0 if shot.by_player else _slow_factor) * delta, shot.reach - shot.travelled)
	var start := shot.position
	var used := 0.0  # Metres of this tick's step already flown (up to a body it went on through).
	var from := start
	var to := from + shot.direction * step
	var through_walls := shot.returning or shot.through_walls  # A returning boomerang comes back through anything.
	for i in MAX_SURFACES:
		_query.from = from
		_query.to = to
		_query.exclude = shot.exclude
		if through_walls:
			_query.collision_mask = Actor.HITBOX_MASK
		var hit := space.intersect_ray(_query)
		if through_walls:
			_query.collision_mask = Actor.WORLD_MASK | Actor.HITBOX_MASK
		if hit.is_empty():
			break
		var collider: Object = hit.collider
		if collider.has_meta(BreakableProp.META):  # A floor's barrel or crate (its hit column or its body).
			var prop := collider.get_meta(BreakableProp.META) as BreakableProp
			var stops := _strike_prop(shot, prop, hit)
			if not stops:
				from = hit.position
				continue
			shot.travelled += start.distance_to(hit.position)
			shot.position = hit.position
			if not shot.fx.is_empty() and _off_wall(shot, hit):
				return true
			_finish(shot)
			return false
		if collider is Area3D:
			var target := (collider as Node).get_parent() as Actor
			if target == null or target.is_dead or target in shot.struck or target.body_part_at(hit.position, shot.position) < 0:
				shot.exclude.append(hit.rid)  # Not a body, a corpse, hit already or beside the head: flies on.
				from = hit.position
				continue
			if target.is_dodging():
				shot.exclude.append(hit.rid)  # Rolled through it.
				target.on_projectile_dodged(shot.shooter)
				from = hit.position
				continue
			var flown := start.distance_to(hit.position)
			shot.travelled += flown
			used += flown
			start = hit.position
			shot.position = hit.position
			_hit_actor(shot, target, hit)
			if not _flies_on(shot, target):
				_finish(shot)
				return false
			shot.exclude.append(hit.rid)
			shot.struck.append(target)
			from = hit.position
			to = from + shot.direction * maxf(step - used, 0.0)  # A ricochet goes on in its new direction.
			continue
		if shot.ghost and Ballistics.is_cover(collider):
			shot.exclude.append(hit.rid)  # Ghost Rounds: through cover, never walls.
			from = hit.position
			continue
		var material := Ballistics.material_of(collider)
		if collider.has_meta(FlipCover.META):
			(collider.get_meta(FlipCover.META) as FlipCover).struck()  # One of its hits.
		if collider.has_meta(SecretWall.META):
			(collider.get_meta(SecretWall.META) as SecretWall).take_damage(shot.damage)  # A floor's cracked wall.
		if collider.has_meta(CenterChest.META):
			(collider.get_meta(CenterChest.META) as CenterChest).take_shot(shot.damage, shot.shooter if is_instance_valid(shot.shooter) else null)  # A loot room's lock.
		_impact(hit.position, hit.normal, ImpactEffects.kind_for(material))
		if material == CoverBox.CoverMaterial.WOOD and shot.penetration >= config.wood_min_penetration:
			shot.exclude.append(hit.rid)
			shot.damage *= minf(config.wood_damage_kept * shot.energy, 1.0)
			shot.penetration -= config.wood_penetration_loss
			shot.passed_through += 1
			from = hit.position
			continue
		shot.travelled += start.distance_to(hit.position)
		shot.position = hit.position
		if not shot.fx.is_empty() and _off_wall(shot, hit):
			return true
		_finish(shot)
		return false
	shot.travelled += start.distance_to(to)
	shot.position = to
	if shot.fx.is_empty():
		return shot.travelled < shot.reach - 0.0001
	if shot.split_at >= 0.0 and shot.travelled >= shot.split_at:
		_split(shot)
		return false
	while shot.travelled >= shot.trail_next:
		var trail: Dictionary = shot.fx.trail
		_add_hazard(Vector3(shot.position.x, shot.ground_y, shot.position.z), trail, shot.shooter)
		shot.trail_next += maxf(PmcAi.number(trail, "every", 2.0), 0.3)
	if shot.returning and shot.position.distance_to(_orbit_centre(shot)) <= CATCH_DISTANCE:
		return false  # Caught.
	if shot.travelled >= shot.reach - 0.0001:
		_finish(shot)
		return false
	return true


## `shot` strikes `prop` (a floor's barrel or crate, BreakableProp) at `hit`: its damage to it, the
## impact, and true if the round stops there (metal); wood lets it on through weaker by the wood rules
## (and it won't strike the same prop twice).
func _strike_prop(shot: Round, prop: BreakableProp, hit: Dictionary) -> bool:
	if is_instance_valid(prop):
		shot.exclude.append_array(prop.rids())
		if not prop.is_gone:
			prop.take_damage(shot.damage, shot.shooter if is_instance_valid(shot.shooter) else null)
	var material := prop.cover_material() if is_instance_valid(prop) else CoverBox.CoverMaterial.WOOD
	_impact(hit.position, hit.normal, ImpactEffects.kind_for(material))
	if material == CoverBox.CoverMaterial.WOOD and shot.penetration >= config.wood_min_penetration:
		shot.damage *= minf(config.wood_damage_kept * shot.energy, 1.0)
		shot.penetration -= config.wood_penetration_loss
		shot.passed_through += 1
		return false
	return true


## True if `shot` keeps flying after hitting `target`: it pierces (one fewer body left, unless it pierces
## all), it's a boomerang, or it ricocheted off a kill toward the next enemy.
func _flies_on(shot: Round, target: Actor) -> bool:
	if shot.fx.is_empty():
		return false
	if target.is_dead and shot.ricochets > 0:
		var next := _nearest_enemy(shot.shooter, target.chest_point(), EffectModules.number("ricochet_range", 16.0), shot.struck + [target])
		if next:
			shot.ricochets -= 1
			shot.through_walls = shot.phase  # Phantom: a ricochet ignores walls.
			shot.direction = (next.chest_point() - target.chest_point()).normalized()
			shot.reach = shot.travelled + EffectModules.number("ricochet_range", 16.0) + 4.0
			return true
	if shot.pierces < 0 or shot.fx.has("boomerang"):
		return true
	if shot.pierces > 0:
		shot.pierces -= 1
		return true
	return false


## `shot` struck a wall at `hit`: it bounces (one fewer left), turns back (a boomerang), or sticks in it.
## False if none of those: it stops.
func _off_wall(shot: Round, hit: Dictionary) -> bool:
	# Pinball Wizard: its first bounce_window seconds of flight, bounces are free.
	var free := shot.fx.has("bounce_window") and shot.travelled / maxf(shot.speed, 0.1) < float(shot.fx.bounce_window)
	if shot.bounces > 0 or free:
		var normal: Vector3 = hit.normal
		normal.y = 0.0
		normal = normal.normalized() if not normal.is_zero_approx() else -shot.direction
		if not free:
			shot.bounces -= 1
		if shot.fx.has("bounce_damage"):  # +a share of its damage per bounce (added, not compounded).
			var share := float(shot.fx.bounce_damage)
			shot.damage *= (1.0 + (shot.bounced + 1) * share) / (1.0 + shot.bounced * share)
		shot.bounced += 1
		shot.direction = shot.direction.bounce(normal).normalized()
		shot.position = (hit.position as Vector3) + normal * 0.05
		shot.struck.clear()
		shot.exclude = [shot.shooter.get_rid(), shot.shooter.hitbox_rid()]
		return true
	if shot.fx.has("boomerang") and not shot.returning:
		_turn_back(shot)
		shot.position = (hit.position as Vector3) + shot.direction * 0.05
		return true
	if shot.fx.has("stick"):
		shot.stuck = maxf(float(shot.fx.stick), 0.1)
		shot.blasted = true  # Stuck: nothing more happens to it.
		return true
	return false


## Homing turns `shot` toward the nearest enemy ahead; a boomerang turns back at its distance and flies
## home to its shooter.
func _steer(shot: Round, delta: float) -> void:
	if shot.boomerang_out > 0.0:
		if not shot.returning and shot.travelled >= shot.boomerang_out:
			_turn_back(shot)
		if shot.returning:
			var home := _orbit_centre(shot) - shot.position
			if not home.is_zero_approx():
				shot.direction = home.normalized()
			return
	var rate := shot.home_rate
	if rate <= 0.0:
		return
	shot.home_ticks -= 1
	if shot.home_target != null and (not is_instance_valid(shot.home_target) or shot.home_target.is_dead):
		shot.home_target = null
		shot.home_ticks = 0
	if shot.home_ticks <= 0:  # Looks again every few ticks (none in range: it flies on straight till then).
		shot.home_target = _home_target(shot)
		# Locked on, it looks for a nearer one less often.
		var wait := HOME_RETARGET_TICKS * (2 if shot.home_target else 1)
		shot.home_ticks = wait if shot.home_phased else shot.home_phase
		shot.home_phased = true
	if shot.home_target == null:
		return
	var wanted := _chest_now(shot.home_target) - shot.position
	if wanted.is_zero_approx():
		return
	wanted = wanted.normalized()
	var angle := shot.direction.angle_to(wanted)
	if angle < 0.0001:
		return
	shot.direction = shot.direction.slerp(wanted, minf(deg_to_rad(rate) * delta / angle, 1.0)).normalized()


## `actor`'s chest point this tick, looked up once a tick (homing steers at it every tick).
func _chest_now(actor: Actor) -> Vector3:
	var known: Variant = _chests_now.get(actor)
	if known != null:
		return known
	var point := actor.chest_point()
	_chests_now[actor] = point
	return point


func _turn_back(shot: Round) -> void:
	shot.returning = true
	shot.struck.clear()
	shot.exclude = [shot.shooter.get_rid(), shot.shooter.hitbox_rid()]
	var home := _orbit_centre(shot) - shot.position
	shot.direction = home.normalized() if not home.is_zero_approx() else -shot.direction


## An impact burst at `at` (ImpactEffects), up to POOL_SIZE a tick (400 bouncing rounds can strike
## walls dozens of times a tick; the bursts past that would recycle ones already shown).
func _impact(at: Vector3, normal: Vector3, kind: ImpactEffects.Kind) -> void:
	if _impacts_left <= 0:
		return
	_impacts_left -= 1
	ImpactEffects.spawn(get_tree(), at, normal, kind)


## The nearest enemy of `shot`'s shooter ahead of it (within home_cone degrees) inside home_range.
func _home_target(shot: Round) -> Actor:
	var best: Actor = null
	var best_squared := _home_range * _home_range
	var cone := _home_cos
	var enemies := _enemies_of(shot.shooter)
	var chests := _enemy_chests if is_same(enemies, _enemies) else _chests_of(enemies)
	var at := shot.position
	var heading := shot.direction
	for i in enemies.size():
		var to := chests[i] - at
		var squared := to.length_squared()
		if squared >= best_squared or squared < 0.0001:
			continue
		if heading.dot(to) < cone * sqrt(squared) or enemies[i] in shot.struck:
			continue
		best = enemies[i]
		best_squared = squared
	return best


## An orbiting round circles its shooter at its radius and speed for its time, hitting any body its arc
## sweeps through (each again after orbit_rehit seconds); walls don't stop it.
func _orbit(shot: Round, space: PhysicsDirectSpaceState3D, delta: float) -> bool:
	shot.orbit_left -= delta
	if shot.orbit_left <= 0.0:
		_finish(shot)
		return false
	shot.orbit_rehit -= delta
	if shot.orbit_rehit <= 0.0:
		shot.orbit_rehit = _orbit_rehit
		shot.struck.clear()
		shot.exclude = [shot.shooter.get_rid(), shot.shooter.hitbox_rid()]
	var centre := _orbit_centre(shot)
	shot.orbit_angle += shot.orbit_speed * delta
	var to := centre + Vector3(cos(shot.orbit_angle), 0.0, sin(shot.orbit_angle)) * shot.orbit_radius
	var from := shot.position
	shot.direction = Vector3(-sin(shot.orbit_angle), 0.0, cos(shot.orbit_angle))
	_query.from = from
	_query.to = to
	_query.exclude = shot.exclude
	_query.collision_mask = Actor.HITBOX_MASK
	var hit := space.intersect_ray(_query)
	_query.collision_mask = Actor.WORLD_MASK | Actor.HITBOX_MASK
	if not hit.is_empty() and (hit.collider as Object).has_meta(BreakableProp.META):
		_strike_prop(shot, hit.collider.get_meta(BreakableProp.META) as BreakableProp, hit)  # An orbit cuts through.
	elif not hit.is_empty():
		var target := (hit.collider as Node).get_parent() as Actor
		if target and not target.is_dead and not target.is_dodging() and not target in shot.struck:
			_hit_actor(shot, target, hit)
			shot.struck.append(target)
		shot.exclude.append(hit.rid)
	shot.position = to
	shot.travelled += from.distance_to(to)
	return true


## Where an orbit or a returning boomerang centres: the shooter's body at gun height.
func _orbit_centre(shot: Round) -> Vector3:
	if not is_instance_valid(shot.shooter):
		return shot.position
	return shot.shooter.global_position + Vector3.UP * shot.shooter.gun_height()


## A split: `shot` becomes its split's count of rounds fanned over its angle, each with split_damage of
## its damage and every module but the split.
func _split(shot: Round) -> void:
	var split: Dictionary = shot.fx.split
	var count := maxi(int(PmcAi.number(split, "count", 2.0)), 2)
	var arc := PmcAi.number(split, "angle", 20.0)
	var child_fx: Dictionary = shot.fx.duplicate()
	child_fx.erase("split")
	for i in count:
		var child := Round.new()
		child.shooter = shot.shooter
		child.by_player = shot.by_player
		child.origin = shot.origin
		child.position = shot.position
		child.direction = shot.direction.rotated(Vector3.UP, deg_to_rad(lerpf(-arc / 2.0, arc / 2.0, float(i) / (count - 1))))
		child.speed = shot.speed
		child.energy = shot.energy
		child.reach = shot.reach
		child.travelled = shot.travelled
		child.damage = shot.damage * EffectModules.number("split_damage", 0.6)
		child.penetration = shot.penetration
		child.ammo = shot.ammo
		child.gun = shot.gun
		child.exclude = shot.exclude.duplicate()
		child.struck = shot.struck.duplicate()
		child.size = shot.size * 0.8
		child.color = shot.color
		child.trail_color = shot.trail_color
		child.trail = shot.trail * 0.7
		child.ground_y = shot.ground_y
		arm(child, child_fx)
		child.bounces = shot.bounces
		child.pierces = shot.pierces
		child.split_at = -1.0
		child.trail_next = shot.trail_next
		_spawned.append(child)


# --- Hits -----------------------------------------------------------------------------------------------

## `shot` lands on `target` at `hit`: armor and the body part decide what it does (Actor.take_hit());
## an AI's round hitting another AI does EnemyPatterns.ai_vs_ai_damage() more;
## the shooter hears of it (on_hit_landed(), with the gun's trick-shot flag set as it was when the round
## left), the target flashes white, and the player's kills and headshots hit-stop. A round with effect
## modules then does what they say (_hit_effects()).
func _hit_actor(shot: Round, target: Actor, hit: Dictionary) -> void:
	var shooter := shot.shooter
	var arriving := shot.damage * Ballistics.damage_kept(config, shot.travelled if not shot.fx.is_empty() else shot.origin.distance_to(hit.position), shot.reach)
	if shooter is Bot and target is Bot:
		arriving *= EnemyPatterns.ai_vs_ai_damage()  # AI against AI: their fights end sooner.
	var gun := shooter.weapon
	var was_trick := gun.firing_trick_shot
	_was_frozen = not shot.fx.is_empty() and shot.fx.has("shatter") and target.statuses.has("freeze")
	gun.firing_trick_shot = shot.trick
	var outcome := target.take_hit(arriving, shooter, hit.position, ArmorRules.shot(shot.ammo, shot.penetration))
	if not outcome.is_empty():
		shooter.on_hit_landed(target, float(outcome.damage), hit.position, outcome)
	gun.firing_trick_shot = was_trick
	shot.hit = target
	shot.outcome = outcome
	shot.hits += 1
	var stopped: bool = not outcome.get("penetrated", true)
	if not shot.fx.is_empty() and shot.fx.has("shatter") and _was_frozen and target.is_dead:
		_shatter(shot, target)
	_impact(hit.position, hit.normal, ImpactEffects.Kind.METAL if stopped else ImpactEffects.Kind.FLESH)
	target.flash_white(config.player_flash_strength if target.is_in_group("player") else config.flash_strength)
	if shooter.is_in_group("player") and not outcome.is_empty():
		if target.is_dead:
			CombatFx.hit_stop(config.hit_stop_kill)
		elif int(outcome.get("part", -1)) == BodyHealth.Part.HEAD:
			CombatFx.hit_stop(config.hit_stop_headshot)
	if not shot.fx.is_empty() and not outcome.is_empty():
		_hit_effects(shot, target, hit.position)


## What a round's modules do when it lands on `target` at `at`, in this order (DESIGN.md §13.4.3):
## statuses, knockback, the chain, a blast on contact, then the shooter's on-hit trigger and, if it
## died, the on-kill trigger.
func _hit_effects(shot: Round, target: Actor, at: Vector3) -> void:
	var fx := shot.fx
	var shooter := shot.shooter
	for kind: String in PmcAi.dict(fx.get("status")):
		if randf() < float(fx.status[kind]):
			target.statuses.apply(kind, 1, shooter)
			if kind == "shock" and fx.has("chain_plus") and not fx.has("chain"):
				_chain(shot, target, int(fx.chain_plus))  # Battery Pack: a shock arcs on.
	if fx.has("spread"):
		_spread(shot, target)
	if fx.has("knockback") and not target.is_dead:
		var push := shot.direction
		push.y = 0.0
		target.knock(push.normalized() * float(fx.knockback))
	if fx.has("chain"):
		_chain(shot, target)
	if fx.has("explode") and str(fx.explode.get("on", "hit")) in ["hit", "both"]:
		_explode(shot, at)
		shot.blasted = true
	if fx.has("on_hit"):
		shooter.on_effect_trigger("on_hit", fx.on_hit, target)
	if target.is_dead and fx.has("on_kill"):
		shooter.on_effect_trigger("on_kill", fx.on_kill, target)


## Chain lightning from `target`: it jumps to the nearest enemy of the shooter within the chain's range,
## then on from there, up to its count, each jump dealing chain_damage of the round's damage as a shock
## (and a shock status); drawn as a crackling arc.
func _chain(shot: Round, target: Actor, jumps := -1) -> void:
	var chain := PmcAi.dict(shot.fx.get("chain"))
	var count := jumps if jumps > 0 else int(PmcAi.number(chain, "count", 1.0))
	var reach := PmcAi.number(chain, "range", EffectModules.number("chain_range", 6.0))
	var damage := shot.damage * PmcAi.number(chain, "share", EffectModules.number("chain_damage", 0.6))
	var done: Array[Actor] = [target]
	var from := target.chest_point()
	for i in count:
		var next := _nearest_enemy(shot.shooter, from, reach, done)
		if next == null:
			break
		done.append(next)
		var to := next.chest_point()
		_add_arc(from, to, StatusEffects.color("shock"))
		var weapon_name: String = shot.shooter.weapon.display_name() if is_instance_valid(shot.shooter) else ""
		next.take_blow(damage, shot.shooter, "shock", weapon_name, to)
		if is_instance_valid(shot.shooter):
			shot.shooter.on_hit_landed(next, damage, to)
		next.statuses.apply("shock", 1, shot.shooter)
		next.flash_white(config.flash_strength)
		from = to


## Wildfire and kin (EffectModules "spread"): a status `target` has (after this hit's) spreads a stack to
## each of the shooter's enemies within its reach that hasn't got it.
func _spread(shot: Round, target: Actor) -> void:
	var spread: Dictionary = shot.fx.spread
	var at := _chest_now(target)
	for kind: String in spread:
		if not target.statuses.has(kind):
			continue
		var reach := float(spread[kind])
		for other in _enemies_of(shot.shooter):
			if other != target and not other.is_dead and not other.statuses.has(kind) and _chest_now(other).distance_to(at) <= reach:
				other.statuses.apply(kind, 1, shot.shooter)
				_add_arc(at, _chest_now(other), StatusEffects.color(kind))


## Absolute Zero and kin (EffectModules "shatter"): a frozen enemy `shot` killed bursts, its damage to the
## shooter's other enemies within its radius (no armor stops it), in ice shards.
func _shatter(shot: Round, target: Actor) -> void:
	var shatter: Dictionary = shot.fx.shatter
	var radius := PmcAi.number(shatter, "radius", 3.0)
	var damage := PmcAi.number(shatter, "damage", 20.0)
	var at := target.chest_point()
	for other: Actor in _enemies_of(shot.shooter).duplicate():
		if other == target or other.is_dead:
			continue
		var chest := other.chest_point()
		if chest.distance_to(at) > radius:
			continue
		other.take_blow(damage, shot.shooter, "explosion", "Shatter", chest)
		if is_instance_valid(shot.shooter):
			shot.shooter.on_hit_landed(other, damage, chest)
		other.flash_white(config.flash_strength)
	SpecialFx.blast(get_tree(), at, radius, StatusEffects.color("freeze"))
	shattered.emit(at, radius)


## A blast from `shot` at `at` (EffectModules "explode"): everyone within its radius in the open but its
## shooter (your own blasts never hurt you) takes its damage, falling off to explode_edge at the edge; no
## armor stops it (Actor.take_blow()), at the chest. Cracked walls take it too.
func _explode(shot: Round, at: Vector3) -> void:
	var blast: Dictionary = shot.fx.explode
	var radius := PmcAi.number(blast, "radius", 2.0)
	var damage := PmcAi.number(blast, "damage", 0.0)
	var edge := EffectModules.number("explode_edge", 0.35)
	SecretWall.blast(get_tree(), at, radius, damage)
	BreakableProp.blast_props(get_tree(), at, radius, damage, shot.shooter if is_instance_valid(shot.shooter) else null)
	var space := get_world_3d().direct_space_state
	var weapon_name: String = shot.shooter.weapon.display_name() if is_instance_valid(shot.shooter) else ""
	for node in get_tree().get_nodes_in_group("actors"):
		var actor := node as Actor
		if actor == null or actor.is_dead or actor == shot.shooter:
			continue
		var chest := actor.chest_point()
		var distance := chest.distance_to(at)
		if distance > radius:
			continue
		var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.2, chest, Actor.WORLD_MASK)
		if not space.intersect_ray(query).is_empty():
			continue  # Behind something solid.
		var hurt := damage * lerpf(1.0, edge, distance / radius)
		if hurt > 0.0:
			actor.take_blow(hurt, shot.shooter, "explosion", weapon_name, chest)
			if is_instance_valid(shot.shooter):
				shot.shooter.on_hit_landed(actor, hurt, chest)
		actor.on_bullet_near(shot.shooter)
	SpecialFx.blast(get_tree(), at, radius, shot.color)
	exploded.emit(at, radius)


## `shot` stopped (a wall, a body, its range, its orbit's time): a blast at the end, a puddle and a
## flare's light where it lands.
func _finish(shot: Round) -> void:
	if shot.fx.is_empty():
		return
	if shot.fx.has("explode") and str(shot.fx.explode.get("on", "hit")) in ["end", "both"] and not shot.blasted:
		_explode(shot, shot.position)
	shot.blasted = true
	if shot.fx.has("puddle"):
		_add_hazard(Vector3(shot.position.x, shot.ground_y, shot.position.z), shot.fx.puddle, shot.shooter)
	if shot.fx.has("light"):
		_add_light(shot.position, shot.fx.light, shot.color)


## A pulling orb drags the shooter's enemies within its radius toward it (Actor.knock()); a pulling or
## reflecting round also deals with enemy rounds near it (_grab()).
func _pull_actors(shot: Round, delta: float) -> void:
	var pull: Dictionary = shot.fx.pull
	var radius := PmcAi.number(pull, "radius", 5.0)
	for enemy in _enemies_of(shot.shooter):
		var to := shot.position - enemy.global_position
		to.y = 0.0
		var distance := to.length()
		if distance < radius and distance > 0.3:
			enemy.knock(to / distance * PmcAi.number(pull, "strength", 6.0) * (1.0 - distance / radius) * delta * 10.0)


## Enemy rounds near a pulling orb bend toward it and vanish into it (pull_bullets metres); those that
## touch a reflecting round turn around and become its shooter's (yours), in its colour.
func _grab(shot: Round, hostile: Array[Round], delta: float) -> void:
	var pull := PmcAi.dict(shot.fx.get("pull"))
	var radius := PmcAi.number(pull, "radius", 0.0) if bool(pull.get("bullets", false)) else 0.0
	var reflect := float(shot.fx.get("reflect", 0.0))
	var swallow := EffectModules.number("pull_bullets", 0.9)
	for other in hostile:
		if other.ended or other.by_player:
			continue
		var to := shot.position - other.position
		to.y = 0.0
		var distance := to.length()
		if reflect > 0.0 and distance <= reflect + other.size:
			other.direction = -other.direction
			other.shooter = shot.shooter
			other.by_player = true
			other.exclude = [shot.shooter.get_rid(), shot.shooter.hitbox_rid()]
			other.color = shot.color
			other.trail_color = shot.color
			other.reach = other.travelled + 30.0
			other.speed = maxf(other.speed, shot.speed * 0.8)
		elif radius > 0.0 and distance <= radius:
			if distance <= swallow:
				other.ended = true
				_end(other)
			else:
				other.direction = other.direction.slerp(to / distance, minf(4.0 * delta, 1.0)).normalized()


# --- Beams, hazards, lights ------------------------------------------------------------------------

## Sweeps `shot` (a beam's) from `from` to `to`: wood lets it on as a round, a body takes the hit
## (_hit_actor(); a piercing beam goes on through), anything else stops it. Fills `bodies` with the bodies
## it hit; returns where it stopped.
func _ray(shot: Round, from: Vector3, to: Vector3, bodies: Array[Actor]) -> Vector3:
	var space := get_world_3d().direct_space_state
	for i in MAX_SURFACES + 2:
		_query.from = from
		_query.to = to
		_query.exclude = shot.exclude
		var hit := space.intersect_ray(_query)
		if hit.is_empty():
			return to
		var collider: Object = hit.collider
		if collider.has_meta(BreakableProp.META):
			if not _strike_prop(shot, collider.get_meta(BreakableProp.META) as BreakableProp, hit):
				from = hit.position
				continue
			return hit.position
		if collider is Area3D:
			var target := (collider as Node).get_parent() as Actor
			shot.exclude.append(hit.rid)
			if target == null or target.is_dead or target.body_part_at(hit.position, shot.origin) < 0 or target.is_dodging():
				from = hit.position
				continue
			shot.travelled = shot.origin.distance_to(hit.position)
			_hit_actor(shot, target, hit)
			bodies.append(target)
			if shot.pierces == 0:
				return hit.position
			shot.pierces = maxi(shot.pierces - 1, -1) if shot.pierces > 0 else -1
			from = hit.position
			continue
		var material := Ballistics.material_of(collider)
		if material == CoverBox.CoverMaterial.WOOD and shot.penetration >= config.wood_min_penetration:
			shot.exclude.append(hit.rid)
			from = hit.position
			continue
		if collider.has_meta(SecretWall.META):
			(collider.get_meta(SecretWall.META) as SecretWall).take_damage(shot.damage)
		if collider.has_meta(CenterChest.META):
			(collider.get_meta(CenterChest.META) as CenterChest).take_shot(shot.damage, shot.shooter if is_instance_valid(shot.shooter) else null)
		return hit.position
	return to


func _add_beam(from: Vector3, to: Vector3, color: Color, width: float, life := -1.0) -> void:
	var time := life if life > 0.0 else EffectModules.group("beam", "life", 0.12)
	_beams.append({"from": from, "to": to, "color": color, "life": time, "time": time, "width": width})
	var limit := int(EffectModules.group("beam", "cap", 48.0))
	while _beams.size() > limit:
		_beams.pop_front()


## A lightning arc from `from` to `to`: three jagged segments that crackle for 0.15 s.
func _add_arc(from: Vector3, to: Vector3, color: Color) -> void:
	var points: Array[Vector3] = [from]
	var side := (to - from).cross(Vector3.UP)
	side = side.normalized() if not side.is_zero_approx() else Vector3.RIGHT
	for i in [1, 2]:
		points.append(from.lerp(to, i / 3.0) + side * randf_range(-0.35, 0.35) + Vector3.UP * randf_range(-0.15, 0.15))
	points.append(to)
	for i in points.size() - 1:
		_add_beam(points[i], points[i + 1], color, 0.09, 0.15)


func _update_beams(delta: float) -> void:
	if _beams.is_empty():
		return
	for segment in _beams:
		segment.life = float(segment.life) - delta
	_beams = _beams.filter(func(segment: Dictionary) -> bool: return float(segment.life) > 0.0)


## A hazard (EffectModules "trail" or "puddle") at `at`: every hazards.tick seconds anyone standing in
## its radius but its shooter (your own puddles and fires never hurt you) gets a stack of its status.
func _add_hazard(at: Vector3, entry: Dictionary, shooter: Actor) -> void:
	var status := str(entry.get("status", "burn"))
	_hazards.append({"at": at, "radius": PmcAi.number(entry, "radius", 1.0), "status": status, "left": PmcAi.number(entry, "time", 3.0),
		"shooter": shooter, "color": StatusEffects.color(status)})
	var limit := int(EffectModules.group("hazards", "cap", 64.0))
	while _hazards.size() > limit:
		_hazards.pop_front()


func _update_hazards(delta: float) -> void:
	if _hazards.is_empty():
		return
	_hazard_clock += delta
	var tick := EffectModules.group("hazards", "tick", 0.25)
	var rolls := _hazard_clock >= tick
	if rolls:
		_hazard_clock = fmod(_hazard_clock, tick)
	var actors: Array[Node] = []
	if rolls:
		actors = get_tree().get_nodes_in_group("actors")
	for hazard in _hazards:
		hazard.left = float(hazard.left) - delta
		if not rolls:
			continue
		var at: Vector3 = hazard.at
		var radius: float = hazard.radius
		var shooter: Variant = hazard.shooter
		for node in actors:
			var actor := node as Actor
			if actor == null or actor.is_dead or actor == shooter:
				continue
			var offset := actor.global_position - at
			if absf(offset.y) < 1.6 and Vector2(offset.x, offset.z).length() <= radius + Actor.BODY_RADIUS:
				actor.statuses.apply(str(hazard.status), 1, shooter if is_instance_valid(shooter) else null)
	_hazards = _hazards.filter(func(hazard: Dictionary) -> bool: return float(hazard.left) > 0.0)


## A flare's light (EffectModules "light") where a flare round lands: it lights a dark room for its
## time, fading over the last second. The oldest goes past hazards.lights at once.
func _add_light(at: Vector3, entry: Dictionary, color: Color) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var light := OmniLight3D.new()
	light.light_color = color.lerp(Color.WHITE, 0.25)
	light.omni_range = PmcAi.number(entry, "range", 8.0)
	light.light_energy = 3.0
	light.shadow_enabled = false
	light.top_level = true
	scene.add_child(light)
	light.global_position = at + Vector3.UP * 0.4
	var time := PmcAi.number(entry, "time", 6.0)
	_lights.append({"light": light, "left": time, "time": time, "energy": 3.0})
	while _lights.size() > int(EffectModules.group("hazards", "lights", 6.0)):
		var oldest: Dictionary = _lights.pop_front()
		if is_instance_valid(oldest.light):
			oldest.light.queue_free()


func _update_lights(delta: float) -> void:
	if _lights.is_empty():
		return
	for entry in _lights:
		entry.left = float(entry.left) - delta
		if is_instance_valid(entry.light):
			(entry.light as OmniLight3D).light_energy = float(entry.energy) * clampf(float(entry.left), 0.0, 1.0)
	for entry in _lights.filter(func(e: Dictionary) -> bool: return float(e.left) <= 0.0):
		if is_instance_valid(entry.light):
			entry.light.queue_free()
	_lights = _lights.filter(func(e: Dictionary) -> bool: return float(e.left) > 0.0)


# --- Who's an enemy ----------------------------------------------------------------------------------

## The living actors hostile to `shooter` (the player's: worked out once a tick).
func _enemies_of(shooter: Actor) -> Array[Actor]:
	if not is_instance_valid(shooter):
		return []
	var frame := Engine.get_physics_frames()
	if shooter.is_in_group("player") and frame == _enemies_frame:
		return _enemies
	var result: Array[Actor] = []
	for node in get_tree().get_nodes_in_group("actors"):
		var actor := node as Actor
		if actor and actor != shooter and not actor.is_dead and shooter.is_hostile(actor):
			result.append(actor)
	if shooter.is_in_group("player"):
		_enemies = result
		_enemy_chests = _chests_of(result)
		_enemies_frame = frame
	return result


func _chests_of(actors: Array[Actor]) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(actors.size())
	for i in actors.size():
		points[i] = actors[i].chest_point()
	return points


## The nearest enemy of `shooter` to `at` within `reach`, not one of `skip`.
func _nearest_enemy(shooter: Actor, at: Vector3, reach: float, skip: Array) -> Actor:
	var best: Actor = null
	var best_distance := reach
	for enemy in _enemies_of(shooter):
		if enemy in skip:
			continue
		var distance := enemy.chest_point().distance_to(at)
		if distance <= best_distance:
			best = enemy
			best_distance = distance
	return best


# --- Plumbing --------------------------------------------------------------------------------------

func _check_scene() -> void:
	if get_tree().current_scene != _scene:
		clear()
		_scene = get_tree().current_scene


func _add(shot: Round) -> void:
	_live.append(shot)
	if _live.size() > ProjectileTable.budget():
		_end(_live.pop_front())  # Over the budget: the oldest goes.
	peak_live = maxi(peak_live, _live.size())


func _end(shot: Round) -> void:
	shot.ended = true
	round_ended.emit(shot)


## Where a round fired from `origin` along `direction` would stop at the first wall within `reach` (for
## the under-fire warnings and the incoming glow, worked out once when it's fired).
func _predicted_end(shooter: Actor, origin: Vector3, direction: Vector3, reach: float) -> Vector3:
	var end := origin + direction * minf(reach, Ballistics.MAX_RANGE)
	var query := PhysicsRayQueryParameters3D.create(origin, end, Actor.WORLD_MASK, [shooter.get_rid()])
	var hit := shooter.get_world_3d().direct_space_state.intersect_ray(query)
	return end if hit.is_empty() else hit.position


func _make_layer(layer_name: String, mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var layer := MultiMeshInstance3D.new()
	layer.name = layer_name
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	layer.extra_cull_margin = 16384.0  # The instances are everywhere: never cull the batch.
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = count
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


## A trail or a beam: a flat ribbon one unit wide (x) and long (z, from the round back), UV.y 0 at the
## round, drawn with `code`.
static func _ribbon_mesh(code: String) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(-0.5, 0, 1), Vector3(0.5, 0, 1)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 2, 1, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _over_walls(code))
	return mesh


## A hazard: a flat square two units across (radius 1), lying on the ground.
static func _hazard_mesh() -> ArrayMesh:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plane.get_mesh_arrays())
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = HAZARD_SHADER
	mesh.surface_set_material(0, material)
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
