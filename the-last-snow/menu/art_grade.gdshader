shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 p = UV;
	float left = 0.86 * (1.0 - smoothstep(0.06, 0.60, p.x));
	float top = 0.33 * (1.0 - smoothstep(0.0, 0.23, p.y));
	float bottom = 0.78 * smoothstep(0.69, 1.0, p.y);
	float edge = 0.28 * smoothstep(0.48, 0.72, distance(p, vec2(0.61, 0.47)));
	float alpha = 1.0 - (1.0 - left) * (1.0 - top) * (1.0 - bottom) * (1.0 - edge);
	COLOR = vec4(0.027, 0.040, 0.056, alpha);
}
