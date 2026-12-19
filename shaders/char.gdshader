// Painted look for the characters (Pudding, Sir Osric and the people of the road).
// One material draws a whole character:
//   COLOR.rgb  painted colour (sRGB)        COLOR.a   baked ambient shadow (1 = open)
//   UV.x       shine (0 matt .. 1 polished) UV.y      metal (0 or 1)
//   UV2.x      flutter (hair and cloth ends) UV2.y    kind: 0 coat, 1 hair, 2 leather,
//                                                     3 cloth, 4 metal, 5 horn, 6 skin, 7 eye
//   CUSTOM0    the corner's place in the rest pose, so the brushwork stays put as it bends
// Light is a soft two-step ramp instead of a plain falloff, with a warm rim against the
// sky, and metal reflects a painted sky rather than the scene.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform float wind = 1.0;
uniform float detail = 1.0;
uniform float rim = 0.5;
uniform float bounce = 0.16;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 sky_col : source_color = vec3(0.62, 0.78, 0.98);
uniform vec3 ground_col : source_color = vec3(0.30, 0.33, 0.20);
// The world's sky light (linear) and how much day there is: world.gd sets them every frame,
// project.godot declares them. Without these every character kept a noon-blue rim and bounce
// all night, and armour glowed in the dark. in_world 0 keeps sky_col (the creator's tent).
global uniform vec3 world_sky;
global uniform float world_day;
uniform float in_world = 1.0;

varying vec3 rest_pos;
varying vec3 world_n;
varying float v_kind;
varying float v_shine;
varying float v_metal;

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
	rest_pos = CUSTOM0.xyz;
	v_kind = UV2.y;
	v_shine = UV.x;
	v_metal = UV.y;
	float f = UV2.x;
	if (f > 0.0) {
		// Loose ends never hang quite still.
		float ph = TIME * 5.0 + rest_pos.y * 9.0 + rest_pos.z * 6.0 + rest_pos.x * 4.0;
		VERTEX += NORMAL * (sin(ph) * 0.011 + sin(ph * 2.3 + 1.0) * 0.005) * f * wind;
	}
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = to_linear(COLOR.rgb) * tint;
	float ao = COLOR.a;
	vec3 p = rest_pos;
	// How big one pixel is on the model: fine brushwork fades out before it can shimmer.
	float px = length(fwidth(p));
	float kind = floor(v_kind + 0.5);
	float broad = vnoise(p * 7.0) * 0.6 + vnoise(p * 19.0) * 0.4;
	float d = detail;
	if (kind < 0.5) {
		// Coat: soft brush mottling and the short lie of the hair.
		float fine = vnoise(vec3(p.x * 55.0, p.y * 140.0, p.z * 55.0));
		float ff = clamp(1.0 - px * 90.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.16 + (fine - 0.5) * 0.10 * ff);
	} else if (kind < 1.5) {
		// Hair: long strands running down.
		float st = vnoise(vec3(p.x * 85.0, p.y * 5.0, p.z * 85.0));
		float st2 = vnoise(vec3(p.x * 30.0, p.y * 2.5, p.z * 30.0));
		float ff = clamp(1.0 - px * 60.0, 0.0, 1.0);
		base *= 1.0 + d * ((st - 0.5) * 0.34 * ff + (st2 - 0.5) * 0.26);
	} else if (kind < 2.5) {
		// Leather: wear and grain.
		float g = vnoise(p * 160.0);
		float ff = clamp(1.0 - px * 110.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.30 + (g - 0.5) * 0.14 * ff);
	} else if (kind < 3.5) {
		// Cloth: a weave, and broad fading.
		float w = sin(p.y * 520.0) * sin((p.x + p.z) * 520.0);
		float ff = clamp(1.0 - px * 330.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.22 + w * 0.06 * ff);
	} else if (kind < 4.5) {
		// Metal: scuffs.
		float sc = vnoise(vec3(p.x * 40.0, p.y * 190.0, p.z * 40.0));
		float ff = clamp(1.0 - px * 120.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.20 + (sc - 0.5) * 0.10 * ff);
	} else if (kind < 5.5) {
		// Horn: growth rings.
		float ring = vnoise(vec3(p.x * 6.0, p.y * 130.0, p.z * 6.0));
		base *= 1.0 + d * (ring - 0.5) * 0.22 * clamp(1.0 - px * 80.0, 0.0, 1.0);
	} else if (kind < 6.5) {
		base *= 1.0 + d * (broad - 0.5) * 0.10;
	}
	vec3 n = normalize(NORMAL);
	float nv = clamp(dot(n, VIEW), 0.0, 1.0);
	vec3 wn = normalize(world_n);
	// (By night the sky is all but black: a faint moonlit blue stays on the edges, so the
	// squire is still a person and not a hole in the dark.)
	vec3 sky_c = mix(sky_col, max(world_sky, vec3(0.1, 0.14, 0.3)), in_world);
	float day_k = mix(1.0, mix(0.42, 1.0, world_day), in_world);
	float metal = v_metal;
	// The painted crease shadow goes into the colour as well as into the ambient light.
	ALBEDO = base * mix(0.62, 1.0, ao) * (1.0 - metal * 0.45);
	AO = mix(0.55, 1.0, ao);
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	// Rim: light from the sky catching the edges that face up or sideways.
	float fres = pow(1.0 - nv, 3.0);
	float up = smoothstep(-0.45, 0.5, wn.y);
	vec3 glow = base * sky_c * fres * up * rim * mix(0.5, 1.0, ao);
	// Metal: a painted sky and ground in the reflection.
	if (metal > 0.01) {
		vec3 wv = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		vec3 r = reflect(-wv, wn);
		float h = r.y;
		vec3 sky = mix(sky_c, vec3(dot(sky_c, vec3(0.333))), 0.5);
		vec3 env = mix(ground_col, sky * 1.15, smoothstep(-0.25, 0.3, h));
		env += vec3(1.0, 0.97, 0.9) * 0.55 * exp(-pow((h - 0.12) * 5.0, 2.0));
		// Looking straight at a plate you see less of the sky in it than along its edge.
		float face = mix(0.62, 1.0, pow(1.0 - nv, 1.5));
		glow += base * env * metal * (0.36 + 0.44 * v_shine) * face * mix(0.45, 1.0, ao);
	}
	// A little sky and ground light of our own keeps the shaded side from going flat.
	glow += ALBEDO * mix(ground_col, sky_c, wn.y * 0.5 + 0.5) * bounce;
	glow *= day_k;
	EMISSION = glow;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// Two soft steps on the lit side: a broad falloff and a firmer edge. (Nothing wraps past
	// the edge: the sun's shadow map would cut through it.)
	float lit = mix(smoothstep(0.0, 0.95, ndl), smoothstep(0.0, 0.28, ndl), 0.42);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * lit / PI;
	if (v_shine > 0.01) {
		vec3 h = normalize(LIGHT + VIEW);
		float nh = max(dot(NORMAL, h), 0.0);
		float power = mix(10.0, 120.0, v_shine);
		float s = pow(nh, power) * v_shine * (0.35 + 1.4 * v_shine) * smoothstep(0.0, 0.2, ndl);
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * SPECULAR_AMOUNT * s * mix(vec3(1.0), ALBEDO * 2.5 + 0.2, v_metal);
	}
}
