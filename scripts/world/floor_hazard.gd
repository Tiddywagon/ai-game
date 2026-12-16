class_name FloorHazard
extends Node3D
## A patch of a generated floor that hurts whoever stands in it (DESIGN.md §5.2 "Props and hazards"; plan
## E22c), its kind from data/hazards/ (RoomProps): a spike trap, fire, a toxic puddle, an electrified floor,
## or whatever a new file describes. It hurts everyone alike, the player and the AI (no side, no shooter
## to spare): while it's on, an actor standing in its footprint ("shape" disc or square, "size" across) is
## hit at once and then every "every" seconds: "damage" (legs first) and its status ("status", "stacks":
## StatusEffects, the same burn, poison, shock or bleed the special weapons put on, named after the hazard
## for the death screen). With a "cycle" it goes off, warns ("tell": the spikes poke up and click, the
## grid hums and sparks) and comes on in turn, each hazard of a room starting at its own seeded point of
## the cycle; without one it's always on. Drawn like E21a's ground hazards (a soft disc of its colour on
## the floor, unshaded, readable from the camera and through the cutaway) with its look over it (spikes,
## flames, a puddle's ripple, a grid's arcs), brighter while on. The AI walk round it: the builder bakes it
## out of the navigation mesh (a NavigationObstacle3D, FloorBuilder), and a Combat room's spawn spots are
## never in one (RoomFight).

## It hit someone (tests and the HUD's numbers).
signal hit_actor(actor: Actor)

const GROUP := &"floor_hazards"
enum Phase { OFF, TELL, ON }
## Seconds between checks of who stands in it.
const CHECK_EVERY := 0.1
## How far into it (metres past its edge, toward the middle) an actor's feet must be: a toe on the rim
## doesn't count.
const EDGE_SLACK := 0.1
## A spike's height when up (metres).
const SPIKE_HEIGHT := 0.45
const FLOOR_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, cull_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.5, 0.1, 1.0);
uniform float strength = 1.0;
uniform float square = 0.0;
uniform int look = 0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = mix(length(p), max(abs(p.x), abs(p.y)), square);
	float edge = smoothstep(1.0, 0.86, d);
	float ring = edge * (0.35 + 0.65 * smoothstep(0.55, 0.95, d));
	float pattern = 0.0;
	if (look == 0) {
		vec2 cell = fract(UV * 4.0) - 0.5;
		pattern = smoothstep(0.2, 0.12, length(cell)) * 0.8;
	} else if (look == 1) {
		float flicker = hash(floor(UV * 9.0) + floor(TIME * 9.0));
		pattern = (0.35 + 0.65 * flicker) * smoothstep(1.0, 0.1, d);
	} else if (look == 2) {
		pattern = (0.5 + 0.5 * sin(d * 18.0 - TIME * 2.4)) * 0.45 * smoothstep(1.0, 0.2, d);
	} else {
		vec2 lines = abs(fract(UV * 6.0) - 0.5);
		float grid = smoothstep(0.06, 0.0, min(lines.x, lines.y));
		float arc = step(0.86, hash(floor(UV * 6.0) + floor(TIME * 14.0)));
		pattern = grid * (0.5 + 0.5 * arc);
	}
	ALBEDO = tint.rgb * (0.7 + 0.6 * pattern);
	ALPHA = clamp((ring * 0.55 + edge * 0.25 + pattern * edge * 0.6) * strength, 0.0, 1.0) * tint.a;
}
"""

## Its kind (a data/hazards file's name).
@export var kind := "fire"
## Seconds into its cycle it starts at (the builder's seeded roll).
@export var offset := 0.0
var entry := {}
var phase := Phase.ON
## Hits it dealt so far.
var hits := 0
## How far its spikes are up, 0-1 (a spike trap: down, poking up as the tell, up while on).
var spike_rise := 0.0
## Microseconds its physics took this run, and the ticks it ran (the budget's numbers).
static var spent_usec := 0
static var ticks := 0

var _clock := 0.0
var _check := 0.0
## Actor instance id -> seconds until it can hit them again.
var _cooldown := {}
var _floor: MeshInstance3D
var _floor_material: ShaderMaterial
var _spikes: MultiMeshInstance3D
var _flames: Array[Node3D] = []
var _flame_material: StandardMaterial3D
var _loop: AudioStreamPlayer3D
var _loop_wait := 0.0


func _ready() -> void:
	add_to_group(GROUP)
	entry = RoomProps.hazard(kind)
	_clock = offset
	phase = _phase_at(_clock)
	_build_look()
	_show_phase()


## Its footprint's half width (its radius, or half its side).
func half() -> float:
	return RoomProps.hazard_half(kind)


## True if `point` (on the floor) is in its footprint, `margin` grown (negative: shrunk).
func covers(point: Vector3, margin := 0.0) -> bool:
	var offset_flat := Vector2(point.x - global_position.x, point.z - global_position.z)
	if absf(point.y - global_position.y) > 0.8:
		return false
	var reach := half() + margin
	if str(entry.get("shape", "disc")) == "square":
		return absf(offset_flat.x) <= reach and absf(offset_flat.y) <= reach
	return offset_flat.length() <= reach


## True while it hurts.
func is_on() -> bool:
	return phase == Phase.ON


## The cycle ({off, tell, on} seconds), {} if it's always on.
func cycle() -> Dictionary:
	return PmcAi.dict(entry.get("cycle"))


## Its status (the hit's), "" for none.
func status() -> String:
	return str(PmcAi.dict(entry.get("hit")).get("status", ""))


func _physics_process(delta: float) -> void:
	var started := Time.get_ticks_usec()
	_clock += delta
	var now := _phase_at(_clock)
	if now != phase:
		phase = now
		_show_phase()
	for id: int in _cooldown.keys():
		_cooldown[id] = float(_cooldown[id]) - delta
	_check -= delta
	if phase == Phase.ON and _check <= 0.0:
		_check = CHECK_EVERY
		_hit_who_stands_in_it()
	_animate(delta)
	spent_usec += Time.get_ticks_usec() - started
	ticks += 1


func _hit_who_stands_in_it() -> void:
	var hit := PmcAi.dict(entry.get("hit"))
	for node in get_tree().get_nodes_in_group("actors"):
		var actor := node as Actor
		if actor == null or actor.is_dead or not covers(actor.global_position, -EDGE_SLACK):
			continue
		var id := actor.get_instance_id()
		if float(_cooldown.get(id, 0.0)) > 0.0:
			continue
		_cooldown[id] = PmcAi.number(hit, "every", 0.5)
		hits += 1
		var label := str(entry.get("name", kind.capitalize()))
		var damage := PmcAi.number(hit, "damage", 0.0)
		if damage > 0.0:
			actor.take_blow(damage, null, "hazard", label, actor.global_position + Vector3.UP * 0.3)
		var kind_of := str(hit.get("status", ""))
		if kind_of != "" and not actor.is_dead:
			actor.statuses.apply(kind_of, int(PmcAi.number(hit, "stacks", 1.0)), null, label)
		hit_actor.emit(actor)


func _phase_at(clock: float) -> Phase:
	var cycle_entry := cycle()
	if cycle_entry.is_empty():
		return Phase.ON
	var off := PmcAi.number(cycle_entry, "off", 2.0)
	var tell := PmcAi.number(cycle_entry, "tell", 0.6)
	var on := PmcAi.number(cycle_entry, "on", 1.0)
	var at := fmod(clock, off + tell + on)
	return Phase.OFF if at < off else Phase.TELL if at < off + tell else Phase.ON


## The phase's look and sound as it starts.
func _show_phase() -> void:
	var sounds := PmcAi.dict(entry.get("sounds"))
	match phase:
		Phase.OFF:
			_floor_material.set_shader_parameter("strength", 0.35)
		Phase.TELL:
			_floor_material.set_shader_parameter("strength", 0.65)
			_play(sounds.get("tell"))
		Phase.ON:
			_floor_material.set_shader_parameter("strength", 1.0)
			_play(sounds.get("on"))
			_loop_wait = 0.0


func _animate(delta: float) -> void:
	if _spikes:  # Down, poking up (the tell), up.
		var height := 0.03
		if phase == Phase.TELL:
			height = 0.1 + 0.04 * sin(_clock * 40.0)
		elif phase == Phase.ON:
			height = 1.0
		spike_rise = height
		var multimesh := _spikes.multimesh
		for i in multimesh.instance_count:
			var at := multimesh.get_instance_transform(i).origin
			at.y = SPIKE_HEIGHT * height / 2.0  # Grows up out of the floor.
			multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(1.0, height, 1.0)), at))
	if not _flames.is_empty():
		for i in _flames.size():
			var flicker := 0.75 + 0.35 * sin(_clock * (9.0 + i * 2.3) + i)
			_flames[i].scale = Vector3(1.0, flicker, 1.0)
	var loop: Variant = PmcAi.dict(entry.get("sounds")).get("loop")
	if loop is Array and phase == Phase.ON:
		_loop_wait -= delta
		if _loop_wait <= 0.0:
			_loop_wait = 1.3
			_play(loop)


func _play(parts: Variant) -> void:
	if parts is Array and not (parts as Array).is_empty() and is_inside_tree():
		ChestLook.play(self, ChestLook.sound(parts))


func _build_look() -> void:
	var color := RoomProps.hazard_color(kind)
	var size := half() * 2.0
	var look := str(entry.get("look", "fire"))
	_floor = MeshInstance3D.new()
	_floor.name = "Floor"
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	_floor.mesh = plane
	_floor_material = ShaderMaterial.new()
	_floor_material.shader = Shader.new()
	_floor_material.shader.code = FLOOR_SHADER
	_floor_material.set_shader_parameter("tint", color)
	_floor_material.set_shader_parameter("square", 1.0 if str(entry.get("shape", "disc")) == "square" else 0.0)
	_floor_material.set_shader_parameter("look", RoomProps.HAZARD_LOOKS.find(look))
	_floor.material_override = _floor_material
	_floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor.position.y = 0.03
	add_child(_floor)
	match look:
		"spikes":  # A dark steel plate (it reads on any floor), its holes lit in its colour, steel spikes.
			var plate := MeshInstance3D.new()
			plate.name = "Plate"
			var slab := BoxMesh.new()
			slab.size = Vector3(size * 0.96, 0.03, size * 0.96)
			plate.mesh = slab
			var dark := StandardMaterial3D.new()
			dark.albedo_color = Color(0.16, 0.15, 0.15)
			dark.metallic = 0.5
			dark.roughness = 0.6
			plate.material_override = dark
			plate.position.y = 0.015
			add_child(plate)
			_floor.position.y = 0.04
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.09
			cone.height = SPIKE_HEIGHT
			cone.radial_segments = 6
			var metal := StandardMaterial3D.new()
			metal.albedo_color = Color(0.82, 0.82, 0.85)
			metal.metallic = 0.7
			metal.roughness = 0.3
			cone.material = metal
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.mesh = cone
			multimesh.instance_count = 16
			for i in 16:
				var at := Vector3((i % 4 - 1.5) / 4.0 * size, 0.0, (i / 4 - 1.5) / 4.0 * size)
				multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
			_spikes = MultiMeshInstance3D.new()
			_spikes.name = "Spikes"
			_spikes.multimesh = multimesh
			add_child(_spikes)
		"fire":
			_flame_material = StandardMaterial3D.new()
			_flame_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_flame_material.albedo_color = Color(color.lightened(0.25), 0.8)
			_flame_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_flame_material.cull_mode = BaseMaterial3D.CULL_DISABLED
			for i in 5:
				var flame := MeshInstance3D.new()
				var tongue := CylinderMesh.new()
				tongue.top_radius = 0.0
				tongue.bottom_radius = 0.16 + 0.05 * (i % 2)
				tongue.height = 0.55 + 0.15 * (i % 3)
				tongue.radial_segments = 6
				flame.mesh = tongue
				flame.material_override = _flame_material
				flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var angle := TAU * i / 5.0
				flame.position = Vector3(cos(angle), 0.0, sin(angle)) * size * (0.18 + 0.1 * (i % 2)) + Vector3.UP * 0.02
				var holder := Node3D.new()
				holder.position = flame.position
				flame.position = Vector3.UP * tongue.height / 2.0
				holder.add_child(flame)
				add_child(holder)
				_flames.append(holder)
			var glow := OmniLight3D.new()
			glow.light_color = color
			glow.light_energy = 0.8
			glow.omni_range = size * 1.2
			glow.position.y = 0.6
			glow.shadow_enabled = false
			add_child(glow)
