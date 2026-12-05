shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

// Crisp crystal Fresnel stylized glass shader for Godot 4 GL Compatibility / WebGL 2.
// Uses single-sided back-face culling + sharp grazing Fresnel so domes and broken shards
// read as delicate, transparent crystal glass rather than thick milky blue plastic.

uniform vec3 tint_color : source_color = vec3(0.88, 0.94, 0.98);
uniform vec3 rim_color : source_color = vec3(0.620, 0.851, 0.937);
uniform float base_alpha : hint_range(0.0, 0.4) = 0.032;
uniform float fresnel_alpha : hint_range(0.0, 0.8) = 0.28;
uniform float fresnel_power : hint_range(1.5, 6.0) = 3.8;
uniform float rim_emission : hint_range(0.0, 1.0) = 0.16;
uniform float glass_roughness : hint_range(0.02, 0.3) = 0.04;
uniform float glass_specular : hint_range(0.0, 1.0) = 0.95;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndotv = clamp(abs(dot(n, v)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, fresnel_power);
	// Crisp narrow rim glint along the silhouette edge
	float sharp_edge = pow(1.0 - ndotv, fresnel_power * 1.65);

	ALBEDO = mix(tint_color, rim_color, fresnel * 0.42);
	ROUGHNESS = glass_roughness;
	METALLIC = 0.02;
	SPECULAR = glass_specular;
	EMISSION = mix(rim_color, vec3(0.92, 0.97, 1.0), 0.35) * (fresnel * rim_emission + sharp_edge * 0.12);
	ALPHA = clamp(base_alpha + fresnel * fresnel_alpha + sharp_edge * 0.14, 0.0, 0.46);
}
