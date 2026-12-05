shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

// Soft, warm, readable fireplace heat-danger zone indicator on the parquet floor.
// Keeps a subtle ember glow and gently pulses with fireplace heat intensity.

uniform float heat_level : hint_range(0.0, 1.0) = 0.0;
uniform vec3 inner_color : source_color = vec3(1.0, 0.71, 0.44);
uniform vec3 rim_color : source_color = vec3(1.0, 0.76, 0.54);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float angle = atan(p.y, p.x);
	float pulse = 0.92 + 0.08 * sin(TIME * 2.4 + angle * 2.0);
	float shimmer = 0.5 + 0.5 * sin(angle * 8.0 - TIME * 1.3);

	// Very restrained warm floor veil (no harsh orange puddle) + crisp subtle gameplay perimeter ring
	float inner_glow = (1.0 - smoothstep(0.24, 0.96, r)) * (0.02 + 0.065 * heat_level);
	float outer_ring = exp(-pow((r - 0.93) / 0.032, 2.0)) * (0.24 + 0.24 * heat_level) * (0.86 + 0.14 * shimmer);
	float inner_ring = exp(-pow((r - 0.79) / 0.024, 2.0)) * (0.04 + 0.06 * heat_level);

	float alpha = clamp((inner_glow + outer_ring + inner_ring) * pulse, 0.0, 0.46);
	vec3 col = mix(inner_color, rim_color, smoothstep(0.55, 0.93, r));

	ALBEDO = col * (0.95 + 0.22 * heat_level);
	ALPHA = alpha;
}
