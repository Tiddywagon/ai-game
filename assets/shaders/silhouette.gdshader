// An actor's silhouette where something hides it (DESIGN.md §13.6; ActorSilhouette): drawn on a copy of
// its body just larger than it, after the scene and over everything, it rebuilds what the camera sees at
// each pixel from the depth buffer and shows only where that is nearer the camera than the body by more
// than `margin` (a wall, tall cover, a prop, another actor): a flat fill in its colour with a brighter
// rim. What lies within `self_radius` of the body's axis, or in the gun's reach ahead of it, is its own
// gear, not something hiding it.
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;
uniform float fill = 0.3;
uniform float rim = 0.75;
uniform float margin = 0.06;
uniform float self_radius = 0.6;
// The gun, in the body's space (its centre half way up): x, y, z of the box's centre and its half size.
uniform vec3 gun_centre = vec3(0.14, 0.4, -0.55);
uniform vec3 gun_half = vec3(0.14, 0.14, 0.55);
instance uniform vec4 silhouette_color : source_color = vec4(1.0, 0.24, 0.46, 1.0);

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 seen = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 seen_view = seen.xyz / seen.w;
	// Not hidden: what the camera sees here is the body itself (or behind it).
	if (seen_view.z <= VERTEX.z + margin) {
		discard;
	}
	vec3 local = (inverse(MODEL_MATRIX) * (INV_VIEW_MATRIX * vec4(seen_view, 1.0))).xyz;
	bool own = length(local.xz) < self_radius && local.y > -1.2 && local.y < 1.2;
	own = own || all(lessThan(abs(local - gun_centre), gun_half));
	if (own) {
		discard;
	}
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = silhouette_color.rgb * (1.0 + edge * 0.6);
	ALPHA = mix(fill, rim, edge * edge);
}
