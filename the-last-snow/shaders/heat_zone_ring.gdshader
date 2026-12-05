shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

// Soft, warm, readable fireplace heat-danger zone indicator on the parquet floor.
// Keeps a subtle ember glow and gently pulses with fireplace heat intensity.

uniform float heat_level : hint_range(0.0, 1.0) = 0.0;
uniform vec3 inner_color : source_color = vec3(1.0, 0.757, 0.541);
uniform vec3 rim_color : source_color = vec3(1.0, 0.79, 0.58);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float angle = atan(p.y, p.x);
	float pulse = 0.94 + 0.06 * sin(TIME * 2.2 + angle * 2.0);
	float shimmer = 0.5 + 0.5 * sin(angle * 8.0 - TIME * 1.2);

	// Restrained warm floor veil + delicate readable gameplay perimeter ring (exact radius preserved)
	float inner_glow = (1.0 - smoothstep(0.28, 0.96, r)) * (0.015 + 0.055 * heat_level);
	float outer_ring = exp(-pow((r - 0.935) / 0.026, 2.0)) * (0.19 + 0.23 * heat_level) * (0.86 + 0.14 * shimmer);
	float inner_ring = exp(-pow((r - 0.80) / 0.020, 2.0)) * (0.03 + 0.05 * heat_level);

	float alpha = clamp((inner_glow + outer_ring + inner_ring) * pulse, 0.0, 0.42);
	vec3 col = mix(inner_color, rim_color, smoothstep(0.55, 0.93, r));

	ALBEDO = col * (0.92 + 0.22 * heat_level);
	ALPHA = alpha;
}
