// A dark room's look (DESIGN.md §13.6): drawn on the back faces of the DarkZone's box after the scene, it
// rebuilds each pixel's world position from the depth buffer and darkens what lies inside the box by
// `shading`, except in the player's flashlight beam and on the actors in it (a dark room never blacks out
// anyone). Blended black, so it darkens the same whatever the tonemapping.
shader_type spatial;
render_mode blend_mix, unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_front, shadows_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform vec3 zone_min = vec3(-4.0, 0.0, -4.0);
uniform vec3 zone_max = vec3(4.0, 3.0, 4.0);
uniform float shading = 0.6;
// The player's flashlight: where it is (w: 1 while it's on), where it points (w: the cosine of its half
// angle) and how far it reaches.
uniform vec4 flashlight = vec4(0.0);
uniform vec4 flashlight_dir = vec4(0.0, 0.0, -1.0, 1.0);
uniform float flashlight_range = 20.0;
// Actors in or by the room: x and z of their feet, the height of their feet, their radius.
uniform int actor_count = 0;
uniform vec4 actors[16];

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 world = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 point = world.xyz / world.w;
	float dark = 0.0;
	if (all(greaterThanEqual(point, zone_min)) && all(lessThanEqual(point, zone_max))) {
		dark = shading;
		vec3 to = point - flashlight.xyz;
		float reach = length(to);
		if (flashlight.w > 0.5 && reach < flashlight_range) {
			float facing = dot(to / max(reach, 0.001), flashlight_dir.xyz);
			float lit = smoothstep(flashlight_dir.w, mix(flashlight_dir.w, 1.0, 0.3), facing);
			lit *= 1.0 - smoothstep(flashlight_range * 0.75, flashlight_range, reach);
			dark *= 1.0 - lit;
		}
		for (int i = 0; i < actor_count; i++) {
			vec4 actor = actors[i];
			if (distance(point.xz, actor.xy) < actor.w && point.y > actor.z - 0.1 && point.y < actor.z + 2.2) {
				dark = 0.0;
			}
		}
	}
	ALBEDO = vec3(0.0);
	ALPHA = dark;
}
