// A tall occluder's look with the camera's cutaway (DESIGN.md §13.6; Cutaway makes it from the object's
// StandardMaterial3D: colour, the grid texture by world triplanar, roughness, metallic, emission).
// The cutaway: a see-through circle round the player in every wall, tall cover, tall prop and door.
// A fragment is cut where three things hold: its camera ray passes within the circle's radius of the
// player's focus point (measured on the plane through that point facing the camera, so the circle keeps
// its size round the body through a scope's pull-out), it stands on the camera's side of the player
// (flat distance toward the camera past depth start, fully past start + ramp: nothing beside or behind
// the player is cut) and it's above the player's feet by more than the stub height (a wall's base stays
// on the floor as a line). The outer soft edge dissolves with a fixed screen dither, so nothing pops.
// Only from the camera that sets the globals (TopDownCamera): a shadow pass draws the whole wall.
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_texture = false;
uniform bool triplanar = false;
uniform vec3 uv1_scale = vec3(1.0);
uniform vec3 uv1_offset = vec3(0.0);
uniform float uv1_blend_sharpness = 1.0;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 0.0;

// Set every frame by TopDownCamera (Cutaway.update()).
// xyz: the player's focus point (feet + focus height); w: 1 while there's a cutaway.
global uniform vec4 cutaway_focus;
// The camera that cuts: any other viewpoint (a shadow pass) sees the whole wall.
global uniform vec3 cutaway_camera;
// radius, soft edge, stub height (above the feet), focus height (above the feet), in metres.
global uniform vec4 cutaway_shape;
// depth start and ramp: metres toward the camera, flat.
global uniform vec2 cutaway_depth;

varying vec3 power_normal;
varying vec3 triplanar_pos;

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 normal_world = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	power_normal = pow(abs(normal_world), vec3(uv1_blend_sharpness));
	power_normal /= dot(power_normal, vec3(1.0));
	triplanar_pos = (world * uv1_scale + uv1_offset) * vec3(1.0, -1.0, 1.0);
	UV = UV * uv1_scale.xy + uv1_offset.xy;
}

vec4 triplanar_texture(sampler2D tex, vec3 weights, vec3 at) {
	vec4 sampled = vec4(0.0);
	sampled += texture(tex, at.xy) * weights.z;
	sampled += texture(tex, at.xz) * weights.y;
	sampled += texture(tex, at.zy * vec2(-1.0, 1.0)) * weights.x;
	return sampled;
}

void fragment() {
	if (cutaway_focus.w > 0.5 && distance(CAMERA_POSITION_WORLD, cutaway_camera) < 0.5) {
		vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 focus_view = (VIEW_MATRIX * vec4(cutaway_focus.xyz, 1.0)).xyz;
		vec2 on_plane = VERTEX.xy * (focus_view.z / min(VERTEX.z, -0.001)) - focus_view.xy;
		float radial = 1.0 - smoothstep(cutaway_shape.x - cutaway_shape.y, cutaway_shape.x, length(on_plane));
		vec2 forward = -INV_VIEW_MATRIX[2].xz;
		forward = length(forward) > 0.01 ? normalize(forward) : vec2(0.0, -1.0);
		float toward = dot(world.xz - cutaway_focus.xz, -forward);
		float nearer = smoothstep(cutaway_depth.x, cutaway_depth.x + cutaway_depth.y, toward);
		float stub = cutaway_focus.y - cutaway_shape.w + cutaway_shape.z;
		float above = smoothstep(stub, stub + 0.05, world.y);
		float cut = radial * nearer * above;
		// Interleaved gradient noise: a fixed screen pattern for the soft edge.
		float noise = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (cut > noise) {
			discard;
		}
	}
	vec4 base = albedo;
	if (use_texture) {
		base *= triplanar ? triplanar_texture(texture_albedo, power_normal, triplanar_pos) : texture(texture_albedo, UV);
	}
	ALBEDO = base.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = specular;
	EMISSION = emission * emission_energy;
}
