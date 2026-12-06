shader_type spatial;
render_mode depth_prepass_alpha, cull_back;

// Continuous organic snow surface driven by SnowGridSystem's dynamic RGBA8 map.
// R = raw normalized cell snow depth [0..1]
// G = 3x3 smoothed snow depth (seamless neighbor fusion)
// B = 5x5 wide-smoothed snow depth (pillowy drift elevation)
// A = fireplace heat exposure [0..1]
// Compatible with Godot 4 GL Compatibility (OpenGL 3.3 / WebGL2).

uniform sampler2D snow_map : filter_linear, repeat_disable;
uniform vec2 grid_texel_size = vec2(0.01515, 0.01852);
uniform vec4 arena_bounds = vec4(-16.5, -13.5, 33.0, 27.0); // xy = min_xz, zw = size_xz

uniform float max_thickness : hint_range(0.05, 0.35) = 0.18;
uniform float slope_normal_strength : hint_range(0.2, 5.0) = 3.2;
uniform float drift_normal_strength : hint_range(0.0, 1.5) = 0.88;
uniform float micro_normal_strength : hint_range(0.0, 0.5) = 0.28;

// Natural winter snow albedos (soft winter white #E8EEF4 with sculpted cool-grey hollows)
uniform vec3 snow_crest_color : source_color = vec3(0.86, 0.89, 0.925);
uniform vec3 snow_shadow_tint : source_color = vec3(0.58, 0.64, 0.73);
uniform vec3 snow_edge_tint : source_color = vec3(0.75, 0.80, 0.86);
uniform float ice_glaze : hint_range(0.0, 1.0) = 0.0;

varying vec2 v_world_xz;
varying float v_height;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
	float v = 0.0;
	float amp = 0.54;
	v += amp * value_noise(p);
	p = p * 2.04 + vec2(17.3, 9.1);
	amp *= 0.48;
	v += amp * value_noise(p);
	p = p * 2.11 + vec2(5.7, 23.4);
	amp *= 0.44;
	v += amp * value_noise(p);
	return v;
}

float eval_drift_wave(vec2 world_xz) {
	// Gentle wind-sculpted snowdrift ripples aligned obliquely from the broken window
	vec2 wind_p = vec2(
		world_xz.x * 0.52 + world_xz.y * 0.28,
		-world_xz.x * 0.24 + world_xz.y * 0.62
	);
	return fbm2(wind_p);
}

float eval_snow_height(vec2 uv, vec2 world_xz) {
	vec4 s = texture(snow_map, uv);
	float smooth_cov = mix(s.g, s.b, 0.52);
	float drift_noise = eval_drift_wave(world_xz);
	float h_shape = smoothstep(0.04, 0.80, smooth_cov);
	float shoulder = smoothstep(0.06, 0.28, s.g) * 0.042;
	return shoulder + pow(h_shape, 0.72) * max_thickness * (0.72 + 0.44 * drift_noise);
}

void vertex() {
	vec2 world_xz = arena_bounds.xy + UV * arena_bounds.zw;
	v_world_xz = world_xz;
	float h = eval_snow_height(UV, world_xz);
	v_height = h;
	VERTEX.y += 0.005 + h;
}

void fragment() {
	vec4 s = texture(snow_map, UV);
	float raw_d = s.r;
	float smooth1 = s.g;
	float smooth2 = s.b;
	float heat = s.a;

	// Blend smoothed and raw snow depth so neighboring cells fuse into one continuous blanket
	// while carved snowball trails stay clean and readable without visible grid stair-steps.
	float coverage = mix(mix(smooth1, smooth2, 0.35), raw_d, 0.24);

	// Multi-scale organic boundary breakup (only active where snow is present)
	float n_drift = eval_drift_wave(v_world_xz);
	float n_mid = fbm2(v_world_xz * 1.45 + vec2(4.2, -3.1));
	float n_fine = value_noise(v_world_xz * 5.4);
	float n_grain = value_noise(v_world_xz * 17.0);

	float organic_offset = (n_mid - 0.5) * 0.28 + (n_fine - 0.5) * 0.13;
	float presence_gate = smoothstep(0.02, 0.26, coverage);
	float eff_cov = coverage + organic_offset * presence_gate;

	// Clean yet softly feathered irregular snow edge revealing herringbone parquet
	float alpha_mask = smoothstep(0.075, 0.215, eff_cov);
	if (alpha_mask < 0.01) {
		discard;
	}

	// Smooth continuous surface normals via finite differences on the heightfield
	vec2 dx_uv = vec2(grid_texel_size.x * 0.75, 0.0);
	vec2 dz_uv = vec2(0.0, grid_texel_size.y * 0.75);
	float world_step_x = grid_texel_size.x * 0.75 * arena_bounds.z;
	float world_step_z = grid_texel_size.y * 0.75 * arena_bounds.w;

	float h_px = eval_snow_height(clamp(UV + dx_uv, vec2(0.0), vec2(1.0)), v_world_xz + vec2(world_step_x, 0.0));
	float h_nx = eval_snow_height(clamp(UV - dx_uv, vec2(0.0), vec2(1.0)), v_world_xz - vec2(world_step_x, 0.0));
	float h_pz = eval_snow_height(clamp(UV + dz_uv, vec2(0.0), vec2(1.0)), v_world_xz + vec2(0.0, world_step_z));
	float h_nz = eval_snow_height(clamp(UV - dz_uv, vec2(0.0), vec2(1.0)), v_world_xz - vec2(0.0, world_step_z));

	float dh_dx = (h_px - h_nx) / max(0.05, 2.0 * world_step_x);
	float dh_dz = (h_pz - h_nz) / max(0.05, 2.0 * world_step_z);

	// Sculpted wind-drift normal undulation across the interior of wide snow blankets
	float d_eps = 0.28;
	float dw_x = (eval_drift_wave(v_world_xz + vec2(d_eps, 0.0)) - eval_drift_wave(v_world_xz - vec2(d_eps, 0.0))) / (2.0 * d_eps);
	float dw_z = (eval_drift_wave(v_world_xz + vec2(0.0, d_eps)) - eval_drift_wave(v_world_xz - vec2(0.0, d_eps))) / (2.0 * d_eps);

	// Subtle powdery grain micro-bump
	float micro_eps = 0.08;
	float m_c = value_noise(v_world_xz * 4.8);
	float m_x = value_noise((v_world_xz + vec2(micro_eps, 0.0)) * 4.8);
	float m_z = value_noise((v_world_xz + vec2(0.0, micro_eps)) * 4.8);
	float micro_dx = (m_x - m_c) * micro_normal_strength;
	float micro_dz = (m_z - m_c) * micro_normal_strength;

	vec3 n_world = normalize(vec3(
		-(dh_dx * slope_normal_strength + dw_x * drift_normal_strength + micro_dx),
		1.0,
		-(dh_dz * slope_normal_strength + dw_z * drift_normal_strength + micro_dz)
	));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	// Sculpted snow color gradation:
	// - Soft natural winter white on deep drift crests
	// - Neutral cool-grey in hollows, bevel slopes, and thinner snow
	float depth_t = smoothstep(0.10, 0.80, mix(smooth1, smooth2, 0.45));
	float slope_amt = clamp(length(vec2(dh_dx, dh_dz)) * 2.9, 0.0, 1.0);
	float hollow_amt = clamp(1.0 - n_drift, 0.0, 1.0);

	vec3 base_col = mix(snow_edge_tint, snow_crest_color, depth_t);
	base_col = mix(base_col, snow_shadow_tint, slope_amt * 0.46 + hollow_amt * 0.30);

	// Powdery micro-variation + delicate frost crystal variation so snow feels tactile up close
	base_col *= mix(0.94, 1.035, n_grain * 0.65 + n_fine * 0.35);

	// Subtle ambient grounding right where the snow shoulder meets the parquet floor
	float edge_ao = mix(0.78, 1.0, smoothstep(0.08, 0.40, eff_cov));
	base_col *= edge_ao;

	// Subtle dampened slush transition only where actively heated near the fireplace
	float melt_damp = clamp(heat * (1.0 - depth_t * 0.50), 0.0, 0.65);
	base_col = mix(base_col, vec3(0.66, 0.70, 0.75), melt_damp * 0.28);

	// Magical Ice Rink glaze (Blue Gift): freezes snow into shimmering glacier ice
	float glaze = clamp(ice_glaze, 0.0, 1.0);
	float ice_sheen = smoothstep(0.32, 0.85, n_fine * 0.55 + n_grain * 0.45);
	vec3 ice_col = mix(vec3(0.54, 0.82, 0.98), vec3(0.84, 0.96, 1.0), ice_sheen);
	base_col = mix(base_col, ice_col, glaze * 0.62);

	ALBEDO = base_col;
	METALLIC = glaze * 0.10;
	ROUGHNESS = mix(clamp(mix(0.96, 0.88, n_grain) - melt_damp * 0.22, 0.66, 0.97), 0.12, glaze);
	SPECULAR = mix(0.16 + melt_damp * 0.10, 0.86, glaze);
	EMISSION = vec3(0.11, 0.27, 0.42) * glaze * (0.45 + 0.55 * ice_sheen);
	ALPHA = alpha_mask;
}
