// Foam that lies on the water: ripple rings, wakes, churned patches, bow waves.
// Drawn as flat one-metre squares by scripts/world/river.gd (one MultiMesh), each
// stretched, turned and told what to be:
//   INSTANCE_CUSTOM.x  kind: 0 ring, 1 foam patch, 2 streak (one piece of a wake's arm),
//                            3 the V-shaped wake behind a rock or post, 4 bow wave / pillow
//   INSTANCE_CUSTOM.y  age, 0 (new) .. 1 (gone); for kinds 3 and 4: how fast the water runs (m/s)
//   INSTANCE_CUSTOM.z  a random number, so no two look alike
//   INSTANCE_CUSTOM.w  the square's length in metres
//   COLOR.a            strength
// The square's own X axis points downstream (wakes) or the way the horse is going (bow wave).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_disabled;

uniform float time = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 col_foam : source_color = vec3(0.97, 0.99, 1.0);

varying float kind;
varying float age;
varying float seed;
varying float size;
varying float strength;

void vertex() {
	kind = INSTANCE_CUSTOM.x;
	age = INSTANCE_CUSTOM.y;
	seed = INSTANCE_CUSTOM.z;
	size = max(INSTANCE_CUSTOM.w, 0.05);
	strength = COLOR.a;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = 0.0;
	if (kind < 0.5) {
		// A ring spreading out: one crisp line and a fainter one inside it, both breaking
		// into arcs as they die.
		float d = length(p);
		float ang = atan(p.y, p.x);
		vec4 n = texture(noise_tex, vec2(ang * 0.32 + seed * 7.0, seed * 3.0 + age * 0.3));
		float w = 0.085 / size;
		float r1 = 0.84 + (n.r - 0.5) * 0.08;
		float fade = pow(1.0 - age, 1.4);
		float gaps = smoothstep(age * 0.85 - 0.18, age * 0.85 + 0.02, n.g + 0.15);
		a = (1.0 - smoothstep(w * 0.45, w, abs(d - r1))) * gaps;
		a = max(a, (1.0 - smoothstep(w * 0.3, w * 0.75, abs(d - r1 * 0.58))) * 0.55 * smoothstep(age * 1.1 - 0.1, age * 1.1 + 0.1, n.b + 0.2));
		a *= fade * smoothstep(0.0, 0.06, age);
	} else if (kind < 1.5) {
		// Churned-up foam: a ragged patch that thins into lace and melts away.
		float d = length(p);
		vec2 m = p * size * 0.5;
		vec4 n = texture(noise_tex, m * 0.19 + vec2(seed * 5.0, seed * 9.0));
		vec4 n2 = texture(noise_tex, m * 0.47 + vec2(seed * 3.0, -seed * 4.0));
		float v = (1.0 - d) + (n.r - 0.5) * 0.9;
		float th = 0.24 + age * 0.5;
		a = smoothstep(0.0, 0.07, (v - th) * 1.6 - n2.g * (0.4 + 0.9 * age)) * 0.9;
		a *= smoothstep(1.0, 0.75, age) * smoothstep(0.0, 0.04, age);
	} else if (kind < 2.5) {
		// One piece of a wake's arm: a soft-ended line along X, ragged on the outside.
		vec4 n = texture(noise_tex, vec2(p.x * size * 0.11 + seed * 11.0, p.y * 0.21 + seed * 5.0));
		float across = abs(p.y + (n.r - 0.5) * 0.7);
		float body = 1.0 - smoothstep(0.05, 0.26 - age * 0.1, across);
		float ends = 1.0 - smoothstep(0.55, 1.0, abs(p.x));
		a = body * ends * smoothstep(age * 0.9 - 0.25, age * 0.9 + 0.05, n.g + 0.25) * pow(1.0 - age, 1.2);
	} else if (kind < 3.5) {
		// The wake behind something standing in the current: two arms opening downstream,
		// with churned water between them just behind the obstacle.
		float u = UV.x;
		float v = p.y;
		float spread = 0.10 + 0.78 * pow(u, 0.75);
		float scroll = time * age;  // (for this kind, `age` holds the water's speed)
		vec4 n = texture(noise_tex, vec2((u * size - scroll) * 0.13 + seed * 3.0, v * 0.35 + seed * 7.0));
		vec4 n2 = texture(noise_tex, vec2((u * size - scroll * 0.8) * 0.31 + seed * 5.0, v * 0.9 + seed));
		float th = 0.035 + 0.05 * u;
		float arm = 1.0 - smoothstep(th * 0.5, th, abs(abs(v) - spread) + (n2.r - 0.5) * 0.06);
		arm *= smoothstep(0.38, 0.52, n.r + 0.12 - u * 0.2);
		float lee = smoothstep(0.0, 0.06, (n.r * 0.6 + n2.r * 0.4 - 0.36 - u * 0.75) * 2.0 - n2.g * 0.5) * (1.0 - smoothstep(spread * 0.5, spread * 0.95, abs(v)));
		a = max(arm, lee * 0.9) * pow(1.0 - u, 1.1) * smoothstep(0.0, 0.05, u);
	} else {
		// A bow wave (or the pillow of water piled against the upstream side of a rock):
		// a crescent, open at the back.
		vec2 c = p - vec2(-0.35, 0.0);
		float d = length(c);
		float ang = atan(c.y, c.x);
		vec4 n = texture(noise_tex, vec2(ang * 0.4 + seed * 3.0, time * 0.25 * max(age, 0.6) + seed * 9.0));
		float r = 1.15 + (n.r - 0.5) * 0.14;
		float w = 0.07 / size + 0.035;
		a = (1.0 - smoothstep(w * 0.4, w, abs(d - r))) * (1.0 - smoothstep(0.5, 1.15, abs(ang)));
		a = max(a, (1.0 - smoothstep(w * 0.3, w * 0.8, abs(d - r * 0.86))) * (1.0 - smoothstep(0.3, 0.8, abs(ang))) * 0.6 * smoothstep(0.35, 0.5, n.g + 0.2));
	}
	a *= strength;
	if (a < 0.004) {
		discard;
	}
	ALBEDO = col_foam;
	ROUGHNESS = 1.0;
	ALPHA = clamp(a, 0.0, 1.0);
}
