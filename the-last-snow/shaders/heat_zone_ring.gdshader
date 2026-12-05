shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

// Soft, warm, readable fireplace heat-danger zone indicator on the parquet floor.
// Keeps a subtle ember glow and gently pulses with fireplace heat intensity.

uniform float heat_level : hint_range(0.0, 1.0) = 0.0;
uniform vec3 inner_color : source_color = vec3(1.0, 0.44, 0.12);
uniform vec3 rim_color : source_color = vec3(1.0, 0.62, 0.20);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float angle = atan(p.y, p.x);
	float pulse = 0.88 + 0.12 * sin(TIME * 3.1 + angle * 2.0);
	float shimmer = 0.5 + 0.5 * sin(angle * 8.0 - TIME * 1.6);

	// Soft warm floor tint inside the danger zone + refined glowing perimeter rim
	float inner_glow = (1.0 - smoothstep(0.15, 0.96, r)) * (0.14 + 0.12 * heat_level);
	float outer_ring = exp(-pow((r - 0.91) / 0.045, 2.0)) * (0.42 + 0.28 * heat_level) * (0.82 + 0.18 * shimmer);
	float inner_ring = exp(-pow((r - 0.72) / 0.035, 2.0)) * (0.12 + 0.10 * heat_level);

	float alpha = clamp((inner_glow + outer_ring + inner_ring) * pulse, 0.0, 0.72);
	vec3 col = mix(inner_color, rim_color, smoothstep(0.55, 0.93, r));

	ALBEDO = col * (1.05 + 0.35 * heat_level);
	ALPHA = alpha;
}
