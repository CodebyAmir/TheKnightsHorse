// The grass round the player: one clump of blades in every square of a grid that slides
// along with the camera (scripts/survival/world/grass.gd). The clumps are placed here, not
// in the script, from the land's own maps (scripts/survival/world/land.gd):
//   * where a clump stands, how it is turned and how big it is come from its square of
//     the world, so the same grass is always in the same place;
//   * it grows only on grass: not on paths, mud, sand, rock, steep banks or in water,
//     and thinly on the forest floor;
//   * its colour is the ground's own colour under it (the same sums as
//     shaders/terrain_ground.gdshader), so the meadow and its grass are one;
//   * it bends in the wind, leans away from whoever walks through it, sinks into the
//     ground far away instead of popping, and keeps out of the floors of buildings.
// The clump mesh is made in grass.gd: blades standing 0..1 high, UV.x = 0 at the root and
// 1 at the tip.
shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_burley;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D ground_map : filter_linear, repeat_disable;
uniform sampler2D tint_map : filter_linear, repeat_disable;
uniform sampler2D water_map : filter_nearest, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

// Where the camera is, and the middle of the grid (a little ahead of the camera).
uniform vec3 view_pos = vec3(0.0);
uniform vec2 centre = vec2(0.0);
uniform int grid = 100;
uniform float cell = 0.65;
uniform float radius = 32.0;
uniform float tall = 1.0;

uniform float wind = 1.0;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform vec3 sky_col : source_color = vec3(0.62, 0.78, 0.98);
uniform vec3 bounce_col : source_color = vec3(0.30, 0.33, 0.20);
uniform float bounce = 0.1;
uniform float daylight = 1.0;

// Footprints of buildings: (ax, az, bx, bz) of a line (a point when a == b) and its
// half width in clear_r.
uniform int clear_n = 0;
uniform vec4 clears[32];
uniform float clear_r[32];
// People and beasts in the grass: (x, y, z, radius).
uniform vec4 push[4];

const float N = 1025.0;
const float HALF = 1024.0;
const float CELL = 2.0;

varying vec3 v_col;
varying float v_t;

vec2 map_uv(vec2 p) {
	return ((p + HALF) / CELL + 0.5) / N;
}

float hgt(vec2 p) {
	return textureLod(height_map, map_uv(p), 0.0).r;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

float seg_dist(vec2 p, vec4 s) {
	vec2 a = s.xy;
	vec2 e = s.zw - a;
	float l2 = dot(e, e);
	float t = l2 > 1e-6 ? clamp(dot(p - a, e) / l2, 0.0, 1.0) : 0.0;
	return length(p - a - e * t);
}

void vertex() {
	float g = float(grid);
	float fi = float(INSTANCE_ID);
	vec2 idx = vec2(mod(fi, g), floor(fi / g));
	vec2 wc = floor(centre / cell) - floor(g * 0.5) + idx;
	vec2 p = (wc + hash22(wc)) * cell;
	float dist = length(p - view_pos.xz);
	float keep = 1.0 - smoothstep(radius * 0.6, radius, dist);

	vec2 uv = map_uv(p);
	vec4 tint = textureLod(tint_map, uv, 0.0);
	vec4 gm = textureLod(ground_map, uv, 0.0);
	float y = hgt(p);
	float hl = hgt(p - vec2(1.0, 0.0));
	float hr = hgt(p + vec2(1.0, 0.0));
	float hd = hgt(p - vec2(0.0, 1.0));
	float hu = hgt(p + vec2(0.0, 1.0));
	vec3 n = normalize(vec3(hl - hr, 2.0, hd - hu));
	float wl = textureLod(water_map, uv, 0.0).r;

	// How much grass grows here.
	float dens = 1.0 - smoothstep(0.3, 0.55, gm.r);
	dens *= 1.0 - smoothstep(0.3, 0.55, gm.g);
	dens *= 1.0 - smoothstep(0.3, 0.55, gm.b);
	dens *= 1.0 - smoothstep(0.25, 0.5, gm.a);
	dens *= smoothstep(0.8, 0.9, n.y);
	dens *= 1.0 - smoothstep(0.42, 0.72, tint.a);
	dens *= wl > y - 0.08 ? 0.0 : 1.0;
	float patch_n = textureLod(noise_tex, p * 0.031 + 0.17, 0.0).r;
	dens *= mix(0.45, 1.0, smoothstep(0.28, 0.55, patch_n));
	float r1 = hash12(wc + 17.3);
	float grow = smoothstep(r1 * 0.85, r1 * 0.85 + 0.15, dens);
	for (int i = 0; i < clear_n; i++) {
		grow *= smoothstep(clear_r[i], clear_r[i] + 0.5, seg_dist(p, clears[i]));
	}
	float size = grow * keep;

	// How tall: long grass in patches, short on the forest floor.
	float h = mix(0.24, 0.62, smoothstep(0.3, 0.72, patch_n)) * (0.75 + 0.5 * hash12(wc + 3.1));
	h *= 1.0 - tint.a * 0.55;
	h *= tall * size;
	float wide = mix(0.55, 1.0, size) * (0.85 + 0.3 * hash12(wc + 9.7));

	float a = hash12(wc + 5.9) * 6.2832;
	float ca = cos(a);
	float sa = sin(a);
	vec3 lv = VERTEX;
	lv.xz = vec2(ca * lv.x - sa * lv.z, sa * lv.x + ca * lv.z) * wide;
	lv.y *= h;
	// The blades spread as they grow; a short clump is a small one.
	lv.xz *= mix(0.6, 1.0, clamp(h / 0.5, 0.0, 1.0));
	float t = UV.x;

	// Wind: a slow wave of gusts over the land, and the clump's own sway.
	float ph = hash12(wc + 1.3) * 6.2832;
	float gust = sin(dot(p, wind_dir) * 0.045 - TIME * 0.85) * 0.5 + 0.5;
	float bend = (sin(TIME * 1.4 + ph) * 0.45 + sin(TIME * 3.3 + ph * 2.0) * 0.12 + gust * 0.85) * wind;
	vec2 off = wind_dir * bend * 0.16 * t * t * h;
	float flat_ = 0.0;
	// Leaning away from anyone walking through.
	for (int k = 0; k < 4; k++) {
		vec4 q = push[k];
		if (q.w > 0.0) {
			vec2 d = p - q.xz;
			float dd = length(d);
			float f = (1.0 - smoothstep(q.w * 0.35, q.w, dd)) * (1.0 - smoothstep(1.5, 2.5, abs(q.y - y)));
			off += (d / max(dd, 0.05)) * f * 0.45 * t * h;
			flat_ = max(flat_, f);
		}
	}
	lv.y *= 1.0 - flat_ * 0.55;
	lv.y -= length(off) * 0.4 * t;
	vec3 w = vec3(p.x, y - 0.03, p.y) + lv + vec3(off.x, 0.0, off.y);
	// Nothing to draw: fold the clump into a point under the ground.
	if (size < 0.03) {
		w = vec3(p.x, y - 1.0, p.y);
	}
	VERTEX = w;
	// Lit like the ground it grows from, so it melts into it.
	NORMAL = n;

	// The ground's own colour here (shaders/terrain_ground.gdshader).
	float n1 = textureLod(noise_tex, p * 0.011, 0.0).r;
	float n2 = textureLod(noise_tex, p * 0.043 + 0.31, 0.0).r;
	vec3 grass = to_linear(tint.rgb);
	grass *= vec3(0.64, 0.79, 0.73);
	grass *= 0.84 + 0.3 * n1 + 0.16 * (n2 - 0.5);
	grass = mix(grass, grass * vec3(1.18, 1.08, 0.62), smoothstep(0.58, 0.82, n2) * 0.3);
	grass = mix(grass, grass * vec3(0.78, 0.95, 0.85), smoothstep(0.62, 0.85, 1.0 - n2) * 0.35);
	grass = mix(grass, grass * 0.7, smoothstep(0.3, 0.7, tint.a) * 0.6);
	// A little of each clump's own.
	grass *= 0.9 + 0.2 * hash12(wc + 7.7);
	v_col = grass;
	v_t = t;
}

void fragment() {
	// Nothing right in front of the lens.
	float cd = length(VERTEX);
	float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	if (cd < 1.2 && smoothstep(0.4, 1.2, cd) <= dith) {
		discard;
	}
	// Both faces of a blade take the ground's light (Godot turns the back face's round).
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	float t = v_t;
	// Shaded at the root like the ground beneath; sunlit, a touch warmer, at the tips.
	vec3 col = mix(v_col * 0.76, v_col * vec3(1.03, 1.02, 0.9), smoothstep(0.0, 1.0, t));
	// By moonlight colour drains out: greens and browns go to a cool blue-grey (the eye
	// does it, and so do painters). Without this the night was just a dim green day.
	{
		float k_night = (1.0 - daylight) * 0.62;
		col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * vec3(0.8, 0.92, 1.2), k_night);
	}
	ALBEDO = col;
	AO = mix(0.6, 1.0, t);
	AO_LIGHT_AFFECT = 0.2;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	EMISSION = col * mix(bounce_col, sky_col, wn.y * 0.5 + 0.5) * bounce * mix(0.35, 1.0, daylight);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = mix(smoothstep(-0.05, 0.9, ndl), smoothstep(0.0, 0.3, ndl), 0.35);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * lit / PI;
	// The sun through the blades when looking towards it.
	float through = pow(clamp(dot(-LIGHT, VIEW), 0.0, 1.0), 4.0) * 0.08 * v_t;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * through / PI;
}
