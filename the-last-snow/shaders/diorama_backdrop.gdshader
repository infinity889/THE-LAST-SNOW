shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, fog_disabled;

// Lightweight Victorian winter-night radial gradient backdrop for the miniature diorama.
// Uses SCREEN_UV so it renders cleanly behind an Orthographic GameplayCamera in GL Compatibility.

uniform vec3 center_color : source_color = vec3(0.078, 0.114, 0.180);
uniform vec3 mid_color : source_color = vec3(0.063, 0.094, 0.153);
uniform vec3 edge_color : source_color = vec3(0.036, 0.055, 0.098);
uniform vec3 warm_accent : source_color = vec3(0.14, 0.095, 0.065);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 centered = (uv - vec2(0.5, 0.52)) * vec2(1.6, 1.0);
	float dist = length(centered);

	// Smooth midnight-blue radial gradient with gentle depth around the diorama
	vec3 col = mix(center_color, mid_color, smoothstep(0.08, 0.65, dist));
	col = mix(col, edge_color, smoothstep(0.55, 1.18, dist));

	// Subtle cool winter-sky lift toward upper-right (moonlight side) & faint warm hint lower-right (hearth side)
	float upper_cool = clamp((1.0 - uv.y) * 0.65 + uv.x * 0.25, 0.0, 1.0);
	col += vec3(0.014, 0.026, 0.052) * upper_cool * (1.0 - smoothstep(0.75, 1.25, dist));

	float right_warm = exp(-length((uv - vec2(0.76, 0.44)) * vec2(2.2, 2.2)));
	col += warm_accent * right_warm * 0.22;

	// Very faint, tasteful distant winter stardust in the outer dark vignette only
	float outer_mask = smoothstep(0.38, 0.82, dist);
	vec2 star_grid = floor(uv * vec2(64.0, 36.0));
	vec2 star_f = fract(uv * vec2(64.0, 36.0)) - 0.5;
	float h = hash21(star_grid);
	if (h > 0.945) {
		float jitter_x = (hash21(star_grid + 7.1) - 0.5) * 0.5;
		float jitter_y = (hash21(star_grid + 13.7) - 0.5) * 0.5;
		float d_star = length(star_f - vec2(jitter_x, jitter_y));
		float twinkle = 0.65 + 0.35 * sin(TIME * (0.9 + fract(h * 19.0) * 1.4) + h * 40.0);
		float star = smoothstep(0.11, 0.015, d_star) * twinkle * outer_mask * 0.28;
		col += vec3(0.68, 0.80, 0.98) * star;
	}

	ALBEDO = col;
	ALPHA = 1.0;
}
