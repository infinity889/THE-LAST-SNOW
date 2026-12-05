shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

// Lightweight Fresnel stylized glass shader for Godot 4 GL Compatibility / WebGL 2.
// Keeps the center transparent so interior details (e.g. miniature village) remain
// clearly visible, while adding crisp grazing Fresnel highlights and specular sheen.

uniform vec3 tint_color : source_color = vec3(0.76, 0.88, 0.95);
uniform vec3 rim_color : source_color = vec3(0.553, 0.831, 0.910);
uniform float base_alpha : hint_range(0.0, 0.6) = 0.065;
uniform float fresnel_alpha : hint_range(0.0, 1.0) = 0.44;
uniform float fresnel_power : hint_range(1.0, 6.0) = 2.6;
uniform float rim_emission : hint_range(0.0, 1.5) = 0.24;
uniform float glass_roughness : hint_range(0.02, 0.4) = 0.06;
uniform float glass_specular : hint_range(0.0, 1.0) = 0.88;

void fragment() {
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(clamp(1.0 - ndotv, 0.0, 1.0), fresnel_power);

	ALBEDO = mix(tint_color, rim_color, fresnel * 0.6);
	ROUGHNESS = glass_roughness;
	METALLIC = 0.04;
	SPECULAR = glass_specular;
	EMISSION = rim_color * (fresnel * rim_emission);
	ALPHA = clamp(base_alpha + fresnel * fresnel_alpha, 0.0, 0.68);
}
