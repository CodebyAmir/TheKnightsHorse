// Painted look for the plants and stones of the open world (scripts/gfx/nature_models.gd).
// The same light as the characters (shaders/char.gdshader): a soft two-step ramp, a rim
// of sky light on the edges, a little sky and ground bounce, so the world and the people
// in it are lit alike.
//   COLOR.rgb   painted colour (sRGB)        COLOR.a  baked ambient shadow (1 = open)
//   UV.x        how far the wind moves it    UV.y     kind: 0 bark, 1 leaves, 2 rock,
//               (0 at the root .. 1 tips)             3 moss, 4 fruit, 5 glow, 6 blades,
//                                                     7 cut wood, 8 petals, 9 wet
//   INSTANCE_CUSTOM  rgb: a tint for this one plant; a: its wind phase (0 = not set)
// Included by nature.gdshader (closed shapes) and nature_blades.gdshader (two-sided
// grass, reeds, fronds, leaves and petals; BLADES is defined there).

uniform float wind = 1.0;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float detail = 1.0;
uniform float rim = 0.45;
uniform float bounce = 0.14;
uniform vec3 sky_col : source_color = vec3(0.62, 0.78, 0.98);
uniform vec3 ground_col : source_color = vec3(0.30, 0.33, 0.20);
// 0 at night .. 1 by day: the sky's rim and bounce fade with it.
uniform float daylight = 1.0;
// Felled trees and stumps sinking away: 0 = all there.
uniform float sink = 0.0;

varying vec3 mpos;
varying vec3 world_n;
varying float v_kind;
varying float v_sway;
varying vec3 v_tint;

float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y);
	float b = mix(mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y);
	return mix(a, b, f.z);
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	mpos = VERTEX;
	v_kind = UV.y;
	v_sway = UV.x;
	bool has_c = INSTANCE_CUSTOM.a > 0.0;
	v_tint = has_c ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	vec3 origin = MODEL_MATRIX[3].xyz;
	float ph = has_c ? INSTANCE_CUSTOM.a * 6.2832 : (origin.x * 0.13 + origin.z * 0.17);
	float kind = floor(v_kind + 0.5);
	float s = UV.x;
	// The whole plant leans with the wind; gusts roll across the land as a slow wave.
	float gust = sin(dot(origin.xz, wind_dir) * 0.045 - TIME * 0.85) * 0.5 + 0.5;
	float bend = (sin(TIME * 0.75 + ph) * 0.55 + sin(TIME * 1.85 + ph * 1.7) * 0.22 + gust * 0.7) * s * s;
	float reach = 0.025 + 0.016 * max(VERTEX.y, 0.0);
	#ifdef BLADES
	reach = 0.06 + 0.06 * max(VERTEX.y, 0.0);
	#endif
	// Wind in the plant's own space (it is only turned and evenly scaled).
	mat3 m = mat3(MODEL_MATRIX[0].xyz, MODEL_MATRIX[1].xyz, MODEL_MATRIX[2].xyz);
	float sc2 = max(dot(m[0], m[0]), 1e-4);
	vec3 wl = (transpose(m) * vec3(wind_dir.x, 0.0, wind_dir.y)) / sc2;
	VERTEX += wl * bend * reach * wind;
	VERTEX.y -= length(wl.xz) * bend * bend * reach * 0.3 * wind * s;
	// Leaves and blades flutter on top of that.
	if (kind == 1.0 || kind == 6.0 || kind == 8.0) {
		float f = sin(TIME * 5.5 + dot(mpos, vec3(3.1, 2.3, 2.7)) + ph) + 0.5 * sin(TIME * 9.0 + dot(mpos, vec3(5.0, 3.0, 4.0)));
		VERTEX += NORMAL * f * (kind == 1.0 ? 0.03 : 0.012) * s * wind;
	}
	VERTEX.y -= sink;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float kind = floor(v_kind + 0.5);
	// Whatever is right in front of the lens melts away (leaves sooner than wood), so the
	// camera never looks through a wall of giant flat leaves or the inside of a trunk.
	float cam_d = length(VERTEX);
	float leafy_k = (kind == 1.0 || kind == 6.0 || kind == 8.0) ? 1.0 : 0.0;
	float keep = smoothstep(mix(0.35, 1.4, leafy_k), mix(1.1, 4.2, leafy_k), cam_d);
	float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	if (keep < 0.999 && keep <= dith) {
		discard;
	}
	vec3 base = to_linear(COLOR.rgb) * v_tint;
	float ao = COLOR.a;
	vec3 p = mpos;
	float px = length(fwidth(p));
	float d = detail;

	if (kind == 0.0) {
		// Bark: long strokes and the cracks between them.
		float st = vnoise(vec3(p.x * 10.0, p.y * 1.4, p.z * 10.0));
		float cr = vnoise(vec3(p.x * 26.0, p.y * 3.0, p.z * 26.0));
		float ff = clamp(1.0 - px * 40.0, 0.0, 1.0);
		base *= 1.0 + d * ((st - 0.5) * 0.36 + (smoothstep(0.62, 0.75, cr) * -0.3) * ff);
	} else if (kind == 1.0) {
		// Leaves: clumps of light and shade, and the glint of single leaves up close.
		float l1 = vnoise(p * 2.2);
		float l2 = vnoise(p * 7.0);
		float l3 = vnoise(p * 19.0);
		float ff = clamp(1.0 - px * 25.0, 0.0, 1.0);
		base *= 0.86 + d * (0.22 * l1 + (l2 - 0.5) * 0.28 + (l3 - 0.5) * 0.22 * ff);
		base += base * smoothstep(0.72, 0.9, l3) * 0.35 * ff * d;
	} else if (kind == 2.0) {
		// Rock: grain, speckle and the odd crack.
		float g1 = vnoise(p * 5.0);
		float g2 = vnoise(p * 23.0);
		float c = vnoise(p * 1.7 + 7.0);
		float ff = clamp(1.0 - px * 60.0, 0.0, 1.0);
		base *= 1.0 + d * ((g1 - 0.5) * 0.24 + (g2 - 0.5) * 0.18 * ff + (c - 0.5) * 0.16);
	} else if (kind == 3.0) {
		// Moss: soft and fuzzy.
		float f1 = vnoise(p * 30.0);
		float ff = clamp(1.0 - px * 80.0, 0.0, 1.0);
		base *= 1.0 + d * ((vnoise(p * 6.0) - 0.5) * 0.25 + (f1 - 0.5) * 0.3 * ff);
	} else if (kind == 4.0) {
		base *= 1.0 + d * (vnoise(p * 14.0) - 0.5) * 0.12;

	} else if (kind == 5.0) {

	} else if (kind == 6.0) {
		// Blades: thin veins along their length.
		float v = vnoise(vec3(p.x * 40.0, p.y * 4.0, p.z * 40.0));
		base *= 1.0 + d * (v - 0.5) * 0.16;
	} else if (kind == 7.0) {
		// Cut wood: the year rings round the heart.
		float r = length(p.xz);
		float wob = vnoise(p * 9.0) * 0.6;
		float ring = sin((r + wob * 0.05) * 95.0);
		base *= 0.9 + 0.1 * ring * clamp(1.0 - px * 60.0, 0.0, 1.0) - smoothstep(0.08, 0.0, r) * 0.15;
	} else if (kind == 9.0) {
		base *= 1.0 + d * (vnoise(p * 12.0) - 0.5) * 0.2;

	}
	vec3 n = normalize(NORMAL);
	#ifdef BLADES
	if (kind == 1.0) {
		// Leaf cards on a crown keep the crown's own light on both of their faces.
		n = FRONT_FACING ? n : -n;
	} else {
		// Other thin things are lit as if they faced the sky, whichever side is seen.
		vec3 up_v = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		n = normalize(mix(n, up_v, 0.6));
	}
	NORMAL = n;
	#endif
	float nv = clamp(dot(n, VIEW), 0.0, 1.0);
	vec3 wn = normalize(world_n);
	// By moonlight colour drains out: greens and browns go to a cool blue-grey (the eye
	// does it, and so do painters). Without this the night was just a dim green day.
	{
		float k_night = (1.0 - daylight) * 0.62;
		base = mix(base, vec3(dot(base, vec3(0.3, 0.59, 0.11))) * vec3(0.8, 0.92, 1.2), k_night);
	}
	ALBEDO = base * mix(0.58, 1.0, ao);
	AO = mix(0.5, 1.0, ao);
	AO_LIGHT_AFFECT = 0.3;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	float fres = pow(1.0 - nv, 3.0);
	float up = smoothstep(-0.45, 0.5, wn.y);
	vec3 glow = base * sky_col * fres * up * rim * mix(0.4, 1.0, ao) * daylight;
	glow += ALBEDO * mix(ground_col, sky_col, wn.y * 0.5 + 0.5) * bounce * mix(0.35, 1.0, daylight);
	if (kind == 5.0) {
		glow += base * 1.6 * (1.0 - daylight * 0.7);
	}
	EMISSION = glow;
}

void light() {
	float kind = floor(v_kind + 0.5);
	float ndl = dot(NORMAL, LIGHT);
	float lit = mix(smoothstep(0.0, 0.95, ndl), smoothstep(0.0, 0.28, ndl), 0.42);
	float leafy = (kind == 1.0 || kind == 6.0 || kind == 8.0) ? 1.0 : 0.0;
	// Foliage takes light round its edges, and lets the sun through from behind.
	lit = mix(lit, smoothstep(-0.4, 0.9, ndl), leafy * 0.6);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * lit / PI;
	if (leafy > 0.0) {
		float through = pow(clamp(dot(-LIGHT, VIEW), 0.0, 1.0), 4.0) * 0.45 + 0.08;
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * through * clamp(0.3 - ndl, 0.0, 1.0) * 0.55 / PI;
	}
	float shine = kind == 4.0 ? 0.55 : (kind == 9.0 ? 0.7 : 0.0);
	if (shine > 0.0) {
		vec3 h = normalize(LIGHT + VIEW);
		float nh = max(dot(NORMAL, h), 0.0);
		float s = pow(nh, mix(14.0, 80.0, shine)) * shine * 0.9 * smoothstep(0.0, 0.2, ndl);
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * s;
	}
}
