// Storybook sky: a soft gradient, a warm glow around the sun and a small sun disc.
shader_type sky;

uniform vec3 top : source_color = vec3(0.25, 0.53, 0.84);
uniform vec3 horizon : source_color = vec3(0.84, 0.92, 0.96);
uniform vec3 sun_dir = vec3(-0.48, 0.78, -0.4);

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(horizon, top, pow(h, 0.55));
	float s = max(dot(d, normalize(sun_dir)), 0.0);
	col += vec3(1.0, 0.85, 0.6) * pow(s, 24.0) * 0.35; // warm glow
	if (!AT_CUBEMAP_PASS) {
		col += vec3(1.0, 0.97, 0.88) * smoothstep(0.9992, 0.9996, s); // sun disc
	}
	col = mix(col, horizon * 0.96, smoothstep(0.0, -0.08, d.y));
	COLOR = col;
}
