// The open world's sky through a whole day: a painted gradient that warms at dawn and
// dusk, the sun with its glow, the moon with its halo, stars that come out at night, and
// soft clouds lit from the side the light comes from.
// Everything that changes is a uniform set by scripts/survival/world/sky.gd (no TIME
// here, so the sky is only redrawn into the light probes when something has changed).
shader_type sky;
render_mode use_half_res_pass;

uniform vec3 zenith : source_color = vec3(0.25, 0.53, 0.84);
uniform vec3 horizon : source_color = vec3(0.84, 0.92, 0.96);
// The glow round the sun at sunrise and sunset, painted along the horizon.
uniform vec3 dusk : source_color = vec3(1.0, 0.6, 0.35);
uniform float dusk_amount = 0.0;
uniform vec3 sun_dir = vec3(0.0, 0.87, -0.5);
uniform vec3 sun_col : source_color = vec3(1.0, 0.95, 0.85);
uniform vec3 moon_dir = vec3(0.0, -0.87, 0.5);
uniform float night = 0.0;          // 0 day .. 1 deep night
uniform float cloud_cover = 0.45;   // 0 clear .. 1 overcast
uniform vec2 cloud_shift = vec2(0.0);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 cloud_shade : source_color = vec3(0.62, 0.68, 0.80);
uniform float twinkle = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(horizon, zenith, pow(up, 0.5));
	// Below the horizon: the haze colour, a touch darker.
	col = mix(col, horizon * 0.9, smoothstep(0.0, -0.12, d.y));

	vec3 sd = normalize(sun_dir);
	float s = max(dot(d, sd), 0.0);
	// Dawn and dusk: a warm band along the horizon, strongest towards the sun.
	float side = pow(max(dot(normalize(vec3(d.x, 0.0, d.z)), normalize(vec3(sd.x, 0.0, sd.z))), 0.0), 2.0);
	float band = exp(-abs(d.y) * 7.0) * (0.35 + 0.65 * side);
	col = mix(col, dusk, band * dusk_amount);
	// The sun: a wide warm glow, a tighter one, and the disc.
	col += sun_col * (pow(s, 6.0) * 0.18 + pow(s, 48.0) * 0.45) * (1.0 - night);
	vec3 md = normalize(moon_dir);
	float m = max(dot(d, md), 0.0);
	col += vec3(0.55, 0.65, 0.9) * pow(m, 30.0) * 0.25 * night;

	if (!AT_CUBEMAP_PASS) {
		col = mix(col, vec3(1.0, 0.98, 0.9) * 2.4, smoothstep(0.99955, 0.99975, s) * (1.0 - night * 0.9));
		// Moon: a pale disc with darker seas.
		float disc = smoothstep(0.99935, 0.9996, m);
		if (disc > 0.0) {
			vec3 tang = normalize(cross(md, vec3(0.0, 1.0, 0.0)));
			vec3 bit = cross(tang, md);
			vec2 mp = vec2(dot(d - md, tang), dot(d - md, bit)) * 900.0;
			float seas = texture(noise_tex, mp * 0.08 + 0.3).r;
			vec3 moon = vec3(0.95, 0.95, 0.88) * (0.78 + 0.3 * smoothstep(0.35, 0.7, seas));
			col = mix(col, moon * 1.6, disc * clamp(night * 1.3, 0.25, 1.0));
		}
		// Stars, thicker overhead, gone by day and near the horizon's haze.
		if (night > 0.01) {
			vec3 sp = d * 260.0;
			vec3 cell = floor(sp);
			float h = hash(cell);
			if (h > 0.985) {
				vec3 c = cell + 0.5 + (vec3(hash(cell + 1.7), hash(cell + 3.1), hash(cell + 5.3)) - 0.5) * 0.6;
				float dist = length(sp - c);
				float star = smoothstep(0.32, 0.0, dist) * (0.4 + 0.6 * hash(cell + 9.1));
				star *= 0.65 + 0.35 * sin(twinkle * (2.0 + h * 40.0) + h * 300.0);
				vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.9, 0.75), hash(cell + 2.2));
				col += tint * star * 1.6 * night * smoothstep(0.05, 0.35, d.y);
			}
		}
	}

	// Clouds: a layer of soft painted puffs on a high flat ceiling.
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.12) * 0.32 + cloud_shift;
		float n1 = texture(noise_tex, uv * 0.35).r;
		float n2 = texture(noise_tex, uv * 0.9 + 0.37).r;
		float n3 = texture(noise_tex, uv * 2.3 + 0.71).r;
		float dens = n1 * 0.6 + n2 * 0.3 + n3 * 0.1;
		float th = mix(0.72, 0.32, cloud_cover);
		float cl = smoothstep(th, th + 0.14, dens);
		// Lit from the side the light is on, shaded underneath, a bright rim against the sun.
		vec3 ld = night > 0.5 ? md : sd;
		float toward = max(dot(normalize(vec3(d.x, 0.0, d.z)), normalize(vec3(ld.x, 0.0, ld.z))), 0.0);
		float body = smoothstep(th, th + 0.35, dens);
		vec3 cc = mix(cloud_lit, cloud_shade, body * 0.7);
		cc += cloud_lit * pow(toward, 4.0) * (1.0 - body) * 0.35;
		cc = mix(cc, dusk * 1.1, band * dusk_amount * 0.6);
		cl *= smoothstep(0.0, 0.12, d.y);
		col = mix(col, cc, cl * 0.92);
	}
	COLOR = col;
}
