extends Node3D
## Autoload "CombatFx": the punchy feedback of twin-stick combat (DESIGN.md §13.2, §13.4), all pooled so
## a firefight adds no nodes: the dodge roll's afterimage trail and synthesized whoosh, shell casings
## that bounce and fade (one MultiMesh), the white flash on an actor that's hit (Actor.flash_white()
## asks for its overlay mesh here), screen shake and hit-stop. Every effect has an on/off in
## data/config/combat.tres ("Feedback"); Settings > Accessibility turns screen shake and hit-stop off.
## The flash, the tells and the afterimages draw over walls, so a wall never hides them (OVER_WALLS).
## Hit-stop slows the game (Engine.time_scale) for a number of frames (its seconds at 60 frames a
## second), counted frame by frame rather than in scaled or real time, so it always ends, the same in
## tests as in play; it is undone if the scene changes.

## A var, not a const: GDScript folds a const resource's properties when it compiles, and the toggles
## must be read as they are now.
var config: CombatConfig = preload("res://data/config/combat.tres")
## Afterimages alive at once (a roll leaves about 12), and whoosh players.
const GHOSTS := 48
const WHOOSH_PLAYERS := 4
## The whoosh: a burst of noise swept from bright to dull, synthesized once.
const WHOOSH_SECONDS := 0.32
const WHOOSH_RATE := 22050
## Casings: size (m), how hard they're thrown out (m/s) and how much bounce they keep.
const CASING_SIZE := Vector3(0.025, 0.025, 0.06)
const CASING_SHELL_SIZE := Vector3(0.05, 0.05, 0.09)
const CASING_BOUNCE := 0.35
const CASING_COLOR := Color(0.95, 0.72, 0.3)
const SHELL_COLOR := Color(0.85, 0.18, 0.15)

## The render priority of what draws over walls with no depth test (rounds, the hit flash, the boss
## tells, roll afterimages; DESIGN.md §13.6): after the scene's other see-through things (silhouettes,
## a dark room's shading, signs), so nothing dims or covers them.
const OVER_WALLS := 1

const FLASH_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, shadows_disabled, cull_back;
instance uniform float flash = 0.0;
void fragment() {
	ALBEDO = vec3(1.0);
	ALPHA = clamp(flash, 0.0, 1.0);
}
"""
## An enemy's warning glow before it shoots (Bot.show_tell()): an additive rim-lit overlay.
const GLOW_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, cull_back;
instance uniform float glow = 0.0;
instance uniform vec4 glow_color : source_color = vec4(1.0, 0.4, 0.1, 1.0);
void fragment() {
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = glow_color.rgb * (0.7 + rim * 1.6);
	ALPHA = clamp(glow, 0.0, 1.0) * (0.45 + rim * 0.55);
}
"""
const WINDUP_PLAYERS := 3
const WINDUP_RATE := 22050
const GHOST_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, cull_back;
instance uniform vec4 tint = vec4(0.6, 0.8, 1.0, 0.4);
void fragment() {
	float rim = 1.0 - abs(dot(NORMAL, VIEW));
	ALBEDO = tint.rgb;
	ALPHA = tint.a * (0.3 + 0.7 * rim);
}
"""

## Hit-stops so far, frames spent in them, and screen shake asked for (amounts added up): the combat
## suite reads them.
var hit_stops := 0
var stopped_frames := 0
## The time scale the last hit-stop set.
var last_time_scale := 1.0
var shake_total := 0.0
var casings_thrown := 0

var _flash_material: ShaderMaterial
var _glow_material: ShaderMaterial
## Wind-up tones played (the boss tells; the combat suite reads it).
var windups := 0
var _windup_players: Array[AudioStreamPlayer3D] = []
var _windup_next := 0
var _windup_streams := {}
var _ghost_material: ShaderMaterial
var _ghost_mesh: CapsuleMesh
var _ghosts: Array[MeshInstance3D] = []
var _ghost_age: PackedFloat32Array = PackedFloat32Array()
var _ghost_next := 0
var _whoosh: AudioStreamWAV
var _whoosh_players: Array[AudioStreamPlayer3D] = []
var _whoosh_next := 0
var _casings: MultiMeshInstance3D
## Live casings: position, velocity, spin axis and angle, age, floor height, shell (bigger, red).
var _casing_data: Array[Dictionary] = []
## Hit-stop: frames left (0: none) and since the last one ended; the scene it started in.
var _stop_left := 0
var _since_stop := 1000
var _stop_scene: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_flash_material = ShaderMaterial.new()
	_flash_material.shader = Shader.new()
	_flash_material.shader.code = FLASH_SHADER
	_flash_material.render_priority = OVER_WALLS
	_glow_material = ShaderMaterial.new()
	_glow_material.shader = Shader.new()
	_glow_material.shader.code = GLOW_SHADER
	_glow_material.render_priority = OVER_WALLS
	for i in WINDUP_PLAYERS:
		var tone := AudioStreamPlayer3D.new()
		tone.unit_size = 10.0
		tone.max_distance = 60.0
		add_child(tone)
		_windup_players.append(tone)
	_ghost_material = ShaderMaterial.new()
	_ghost_material.shader = Shader.new()
	_ghost_material.shader.code = GHOST_SHADER
	_ghost_material.render_priority = OVER_WALLS
	_ghost_mesh = CapsuleMesh.new()
	_ghost_mesh.radius = 0.33
	_ghost_mesh.height = 1.1
	_ghost_mesh.radial_segments = 12
	_ghost_mesh.rings = 3
	_ghost_age.resize(GHOSTS)
	for i in GHOSTS:
		var ghost := MeshInstance3D.new()
		ghost.mesh = _ghost_mesh
		ghost.material_override = _ghost_material
		ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ghost.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		ghost.top_level = true
		ghost.visible = false
		add_child(ghost)
		_ghosts.append(ghost)
		_ghost_age[i] = -1.0
	_whoosh = make_whoosh()
	for i in WHOOSH_PLAYERS:
		var player := AudioStreamPlayer3D.new()
		player.stream = _whoosh
		player.unit_size = 6.0
		player.max_distance = 40.0
		add_child(player)
		_whoosh_players.append(player)
	_casings = MultiMeshInstance3D.new()
	_casings.name = "Casings"
	_casings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_casings.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var casing_material := StandardMaterial3D.new()
	casing_material.vertex_color_use_as_albedo = true
	casing_material.metallic = 0.6
	casing_material.roughness = 0.35
	box.material = casing_material
	multimesh.mesh = box
	multimesh.instance_count = maxi(config.casing_max, 1)
	multimesh.visible_instance_count = 0
	_casings.multimesh = multimesh
	add_child(_casings)


func _process(delta: float) -> void:
	_update_hit_stop()
	_update_ghosts(delta)
	_update_casings(delta)


# --- Screen shake and hit-stop --------------------------------------------------------------------

## Shakes the camera by `amount` (0-1, scaled by Settings: TopDownCamera.add_shake()).
func shake(amount: float) -> void:
	if not config.shake_enabled or amount <= 0.0:
		return
	shake_total += amount
	var camera := get_viewport().get_camera_3d()
	if camera and camera.has_method("add_shake"):
		camera.add_shake(amount)


## A big hit: the game slows to CombatConfig.hit_stop_time_scale for `seconds` (unscaled), unless hit-stop
## is off (config or Settings), one ended less than hit_stop_cooldown ago, or something else has the
## time scale changed. Returns true if it started.
func hit_stop(seconds: float) -> bool:
	if not hit_stop_allowed() or seconds <= 0.0 or _stop_left > 0 or _since_stop < _frames(config.hit_stop_cooldown):
		return false
	if not is_equal_approx(Engine.time_scale, 1.0):
		return false
	hit_stops += 1
	_stop_left = maxi(_frames(seconds), 1)
	_stop_scene = get_tree().current_scene
	Engine.time_scale = config.hit_stop_time_scale
	last_time_scale = Engine.time_scale
	return true


## True if hit-stop can happen: on in the config and not turned off in Settings.
func hit_stop_allowed() -> bool:
	return config.hit_stop_enabled and not bool(Settings.get_value("accessibility", "hit_stop_off"))


## True while a hit-stop has the game slowed.
func is_stopped() -> bool:
	return _stop_left > 0


## Ends a hit-stop now (scene changes, tests).
func end_hit_stop() -> void:
	if _stop_left > 0:
		_stop_left = 0
		_since_stop = 0
		Engine.time_scale = 1.0


## `seconds` as frames at 60 a second.
static func _frames(seconds: float) -> int:
	return roundi(seconds * 60.0)


func _update_hit_stop() -> void:
	if _stop_left <= 0:
		_since_stop += 1
		return
	stopped_frames += 1
	if _stop_left == 1 or get_tree().current_scene != _stop_scene:
		end_hit_stop()
	else:
		_stop_left -= 1


# --- The roll: afterimages and the whoosh --------------------------------------------------------

## Leaves a fading ghost of `actor`'s body where it is now (a dodge roll's trail).
func afterimage(actor: Node3D, color := Color(0.6, 0.85, 1.0)) -> void:
	var ghost := _ghosts[_ghost_next]
	_ghost_age[_ghost_next] = 0.0
	_ghost_next = (_ghost_next + 1) % GHOSTS
	ghost.global_transform = Transform3D(actor.global_basis, actor.global_position + Vector3.UP * 0.55)
	ghost.set_instance_shader_parameter("tint", Color(color, config.roll_afterimage_alpha))
	ghost.visible = true


## Ghosts showing now.
func afterimages_showing() -> int:
	var count := 0
	for ghost in _ghosts:
		if ghost.visible:
			count += 1
	return count


func _update_ghosts(delta: float) -> void:
	var life := maxf(config.roll_afterimage_time, 0.01)
	for i in GHOSTS:
		if _ghost_age[i] < 0.0:
			continue
		_ghost_age[i] += delta
		var ghost := _ghosts[i]
		if _ghost_age[i] >= life:
			_ghost_age[i] = -1.0
			ghost.visible = false
			continue
		var tint: Color = ghost.get_instance_shader_parameter("tint")
		tint.a = config.roll_afterimage_alpha * (1.0 - _ghost_age[i] / life)
		ghost.set_instance_shader_parameter("tint", tint)


## Plays the roll's whoosh at `at`.
func whoosh(at: Vector3) -> void:
	var player := _whoosh_players[_whoosh_next]
	_whoosh_next = (_whoosh_next + 1) % WHOOSH_PLAYERS
	player.global_position = at
	player.volume_db = config.roll_whoosh_db
	player.pitch_scale = randf_range(0.92, 1.08)
	player.play()


## The whoosh, synthesized: white noise through a low-pass whose cutoff sweeps down, under an envelope
## that swells and fades. 16-bit mono.
static func make_whoosh() -> AudioStreamWAV:
	var count := int(WHOOSH_SECONDS * WHOOSH_RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1717
	var low := 0.0
	var lower := 0.0
	for i in count:
		var t := float(i) / count
		var cutoff := lerpf(0.35, 0.04, t)  # One-pole filter coefficient: bright to dull.
		low += (rng.randf_range(-1.0, 1.0) - low) * cutoff
		lower += (low - lower) * cutoff
		var envelope := sin(PI * pow(t, 0.6)) * (1.0 - t * 0.3)
		var sample := clampi(int(lower * envelope * 1.7 * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, sample)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = WHOOSH_RATE
	stream.stereo = false
	stream.data = data
	return stream


# --- Enemy tells ----------------------------------------------------------------------------------

## A boss's wind-up tone at `at`, `seconds` long (EnemyGunner): rising to the moment it fires.
func windup(at: Vector3, seconds: float) -> void:
	windups += 1
	var key := snappedf(clampf(seconds, 0.2, 2.0), 0.05)
	if not _windup_streams.has(key):
		_windup_streams[key] = make_windup(key)
	var tone := _windup_players[_windup_next]
	_windup_next = (_windup_next + 1) % WINDUP_PLAYERS
	tone.stream = _windup_streams[key]
	tone.global_position = at
	tone.volume_db = float(EnemyPatterns.tells().get("sound_db", -3.0))
	tone.pitch_scale = float(EnemyPatterns.tells().get("sound_pitch", 1.0))
	tone.play()


## The wind-up, synthesized: a low hum whose pitch climbs an octave and a half over `seconds`, with a
## thin layer of filtered noise swelling under it and a sharp click at the end (when it fires). 16-bit
## mono.
static func make_windup(seconds: float) -> AudioStreamWAV:
	var count := int(seconds * WINDUP_RATE)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var phase := 0.0
	var noise := 0.0
	for i in count:
		var t := float(i) / count
		var pitch := 110.0 * pow(2.0, 1.5 * t * t)
		phase += TAU * pitch / WINDUP_RATE
		noise += (rng.randf_range(-1.0, 1.0) - noise) * 0.08
		var tone := sin(phase) * 0.6 + sin(phase * 2.0) * 0.25 + sin(phase * 3.01) * 0.1
		var envelope := minf(t * 6.0, 1.0) * (0.35 + 0.65 * t)
		var click := (1.0 - (t - 0.96) / 0.04) * rng.randf_range(-1.0, 1.0) if t > 0.96 else 0.0
		var sample := clampi(int((tone * envelope + noise * t * 0.8 + click * 0.7) * 0.7 * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, sample)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = WINDUP_RATE
	stream.stereo = false
	stream.data = data
	return stream


## A glowing overlay copy of `body`'s main mesh (as make_flash_mesh()), hidden, for an enemy's tell.
func make_glow_mesh(body: Node3D) -> MeshInstance3D:
	var overlay := make_flash_mesh(body)
	if overlay == null:
		return null
	overlay.name = "TellGlow"
	var tells := EnemyPatterns.tells()
	overlay.transform = overlay.transform.scaled_local(Vector3.ONE * float(tells.get("halo_scale", 1.15)))  # A halo round the body.
	overlay.material_override = _glow_material
	var radius := float(tells.get("ring_radius", 0.0))
	if radius > 0.0:
		# A ring on the ground round the enemy in the same glow (DESIGN.md §4.5): what reads at the default
		# camera zoom, where the halo is only a little wider than the body. Under the halo, so it shows and
		# fades with it (Bot.show_tell() sets both).
		var ring := MeshInstance3D.new()
		ring.name = "TellRing"
		var torus := TorusMesh.new()
		torus.outer_radius = radius
		torus.inner_radius = maxf(radius - float(tells.get("ring_width", 0.2)), 0.05)
		torus.rings = 32
		torus.ring_segments = 6
		ring.mesh = torus
		ring.material_override = _glow_material
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.transform = overlay.transform.affine_inverse() * Transform3D(Basis().scaled(Vector3(1.0, 0.15, 1.0)), Vector3(0.0, 0.06, 0.0))
		overlay.add_child(ring)
	return overlay


# --- White flash ---------------------------------------------------------------------------------

## A white overlay copy of `body`'s main mesh (its "Capsule", else its first mesh), hidden, for
## Actor.flash_white(); null if the body has no mesh.
func make_flash_mesh(body: Node3D) -> MeshInstance3D:
	var source := body.get_node_or_null("Capsule") as MeshInstance3D
	if source == null:
		for child in body.get_children():
			if child is MeshInstance3D:
				source = child
				break
	if source == null or source.mesh == null:
		return null
	var overlay := MeshInstance3D.new()
	overlay.name = "HitFlash"
	overlay.mesh = source.mesh
	overlay.transform = source.transform.scaled_local(Vector3.ONE * 1.06)
	overlay.material_override = _flash_material
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.visible = false
	body.add_child(overlay)
	return overlay


# --- Shell casings --------------------------------------------------------------------------------

## Throws a casing out of a gun at `at`, to the right of `aim` (a shot shell's is bigger and red).
func casing(at: Vector3, aim: Vector3, floor_y: float, shell := false) -> void:
	if not config.casings_enabled or config.casing_max <= 0:
		return
	casings_thrown += 1
	if _casing_data.size() >= config.casing_max:
		_casing_data.pop_front()
	var right := aim.cross(Vector3.UP).normalized()
	if right.is_zero_approx():
		right = Vector3.RIGHT
	var velocity := right * randf_range(1.6, 2.6) + Vector3.UP * randf_range(1.8, 2.8) - aim * randf_range(0.2, 0.6)
	_casing_data.append({"position": at, "velocity": velocity, "axis": Vector3(randf(), randf(), randf()).normalized(),
		"angle": randf() * TAU, "spin": randf_range(10.0, 22.0), "age": 0.0, "floor": floor_y + 0.015, "shell": shell})


## Casings on screen now.
func casings_live() -> int:
	return _casing_data.size()


func _update_casings(delta: float) -> void:
	var multimesh := _casings.multimesh
	var kept: Array[Dictionary] = []
	for entry in _casing_data:
		entry.age += delta
		if entry.age >= config.casing_time:
			continue
		var velocity: Vector3 = entry.velocity
		velocity.y -= 9.8 * delta
		var at: Vector3 = entry.position + velocity * delta
		if at.y < entry.floor:
			at.y = entry.floor
			velocity = Vector3(velocity.x * 0.6, -velocity.y * CASING_BOUNCE, velocity.z * 0.6)
			entry.spin *= 0.6
		entry.velocity = velocity
		entry.position = at
		entry.angle += entry.spin * delta
		kept.append(entry)
	_casing_data = kept
	var count := mini(kept.size(), multimesh.instance_count)
	for i in count:
		var entry := kept[i]
		var fade := clampf((config.casing_time - entry.age) / 0.3, 0.0, 1.0)
		var size: Vector3 = (CASING_SHELL_SIZE if entry.shell else CASING_SIZE) * fade
		var basis := Basis(entry.axis, entry.angle) * Basis.from_scale(size)
		multimesh.set_instance_transform(i, Transform3D(basis, entry.position))
		multimesh.set_instance_color(i, SHELL_COLOR if entry.shell else CASING_COLOR)
	multimesh.visible_instance_count = count
