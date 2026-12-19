// The player's squire: the painted look of shaders/char.gdshader, plus the face, which is
// painted here from the character creator's choices instead of being baked in.
// The mesh data is as char.gdshader describes it (COLOR, UV shine/metal, UV2 flutter/kind,
// CUSTOM0 the rest position). The custom pieces are baked in SKIN_BASE and HAIR_BASE
// colours (scripts/actors/hero_model.gd); skin_col and hair_col swap them for the chosen
// ones. Everything on the face is drawn in the head's rest space (metres; eyes at
// x = +-0.04, y = 1.671, z = 0.085), so it stays put however the face is shaped.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform float wind = 1.0;
uniform float detail = 1.0;
uniform float rim = 0.5;
uniform float bounce = 0.16;
uniform vec3 sky_col : source_color = vec3(0.62, 0.78, 0.98);
uniform vec3 ground_col : source_color = vec3(0.30, 0.33, 0.20);
// The world's sky light (linear) and how much day there is: world.gd sets them every frame,
// project.godot declares them. Without these every character kept a noon-blue rim and bounce
// all night, and armour glowed in the dark. in_world 0 keeps sky_col (the creator's tent).
global uniform vec3 world_sky;
global uniform float world_day;
uniform float in_world = 1.0;

// The creator's colours are plain sRGB numbers (no source_color: Godot would make them
// linear on the way in, and to_linear below would do it again, squaring every difference).
uniform vec3 skin_base = vec3(0.898, 0.71, 0.565);
uniform vec3 skin_col = vec3(0.898, 0.71, 0.565);
uniform vec3 hair_base = vec3(0.604, 0.561, 0.502);
uniform vec3 hair_col = vec3(0.478, 0.247, 0.125);
uniform vec3 iris_col = vec3(0.31, 0.48, 0.23);
uniform float iris_size = 1.0;
uniform float pupil = 0.4;
uniform vec3 brow_col = vec3(0.36, 0.18, 0.08);
uniform float brow_shape = 0.0;   // 0 soft, 1 arched, 2 stern, 3 straight
uniform float brow_thick = 0.5;
uniform float brow_lift = 0.0;    // -1..1
uniform float freckles = 0.0;
uniform float blush = 0.25;
uniform float lip_tint = 0.3;
uniform vec3 lip_col = vec3(0.72, 0.36, 0.32);
uniform float liner = 0.0;
uniform float shadow = 0.0;
uniform vec3 shadow_col = vec3(0.45, 0.3, 0.38);
// Dyes for the clothes: each garment is found by its baked colour (hue) and height and
// swapped for the chosen one. *_base are the colours the pieces were baked in.
uniform vec3 coat_base = vec3(0.235, 0.463, 0.522);
uniform vec3 coat_col = vec3(0.235, 0.463, 0.522);
uniform vec3 hood_base = vec3(0.769, 0.384, 0.176);
uniform vec3 hood_col = vec3(0.769, 0.384, 0.176);
uniform vec3 pants_base = vec3(0.357, 0.275, 0.212);
uniform vec3 pants_col = vec3(0.357, 0.275, 0.212);
uniform vec3 leather_base = vec3(0.486, 0.294, 0.161);
uniform vec3 leather_col = vec3(0.486, 0.294, 0.161);
uniform float paint = 0.0;        // 0 none, 1 mask, 2 cheek stripes, 3 chin line, 4 half, 5 brow dots, 6 tear
uniform vec3 paint_col = vec3(0.16, 0.3, 0.6);
uniform float scar = 0.0;         // 0 none, 1 brow, 2 cheek, 3 lip, 4 nose, 5 jaw
uniform float stubble = 0.0;
uniform float age = 0.0;          // 0..1: lines round the eyes and mouth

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

// Recolour a baked colour b (linear) that was painted round ref (sRGB) to col (sRGB):
// brightness and shading from b, the hue from col, and `keep` of how b leaned away
// from ref (rosy cheeks, sun-faded folds). A plain per-channel ratio would multiply a
// teal's tiny red by nine on the way to red, and the jacket would glow.
vec3 recolor(vec3 b, vec3 ref_srgb, vec3 col_srgb, float keep) {
	vec3 ref = max(to_linear(ref_srgb), vec3(1e-4));
	vec3 col = to_linear(col_srgb);
	vec3 lw = vec3(0.2126, 0.7152, 0.0722);
	float lb = max(dot(b, lw), 1e-5);
	float lr = max(dot(ref, lw), 1e-4);
	vec3 lean = clamp((b / lb) / (ref / lr), vec3(0.5), vec3(2.0));
	return col * (lb / lr) * mix(vec3(1.0), lean, keep);
}
float hue_of(vec3 c) {
	float mx = max(c.r, max(c.g, c.b));
	float mn = min(c.r, min(c.g, c.b));
	float d = mx - mn + 1e-5;
	float h = mx == c.r ? (c.g - c.b) / d : (mx == c.g ? 2.0 + (c.b - c.r) / d : 4.0 + (c.r - c.g) / d);
	return fract(h / 6.0);
}
float sat_of(vec3 c) {
	float mx = max(c.r, max(c.g, c.b));
	return (mx - min(c.r, min(c.g, c.b))) / (mx + 1e-5);
}
float hue_gap(float a, float b) {
	float d = abs(a - b);
	return min(d, 1.0 - d);
}
// Distance from p to the segment a-b (2D).
float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// A soft line of half-width w along a-b: 1 on it, 0 away from it.
float line(vec2 p, vec2 a, vec2 b, float w) {
	return smoothstep(w, w * 0.45, seg(p, a, b));
}

// ---- the eye, painted round its own axis
vec3 paint_eye(vec3 p, vec3 base, out float glint) {
	float side = p.x >= 0.0 ? 1.0 : -1.0;
	vec3 c = vec3(side * 0.04, 1.671, 0.085);
	vec3 f = vec3(sin(side * 0.1), 0.0, cos(side * 0.1));
	vec3 d = normalize(p - c);
	float cs = dot(d, f);
	// Where on the iris disc (0 middle, 1 rim), and round it.
	float rad = sqrt(max(0.0, 1.0 - cs * cs)) / (0.64 * iris_size);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), f));
	vec2 q = vec2(dot(d, right), d.y);
	float ang = atan(q.y, q.x);
	// The white: warm, pinker in the corners, shaded under the lid.
	vec3 white = vec3(0.93, 0.9, 0.86) * mix(1.0, 0.82, smoothstep(0.35, -0.2, cs));
	white = mix(white, vec3(0.92, 0.72, 0.68), smoothstep(0.55, -0.1, cs) * 0.35);
	white *= mix(1.0, 0.62, smoothstep(0.1, 0.5, d.y));
	vec3 ic = to_linear(iris_col);
	// Fibres running out from the pupil, a lighter ring round it, a dark ring at the edge.
	float fib = vnoise(vec3(ang * 9.0, rad * 6.0, side * 3.0)) * 0.6 + vnoise(vec3(ang * 23.0, rad * 2.0, side * 5.0)) * 0.4;
	vec3 iris = ic * (0.7 + 0.6 * fib);
	iris = mix(iris, ic * 1.55 + vec3(0.05, 0.04, 0.0), smoothstep(0.62, 0.3, rad) * 0.45);
	iris = mix(iris, ic * 0.25, smoothstep(0.72, 1.0, rad));
	iris *= mix(1.0, 0.55, smoothstep(0.0, 0.55, d.y));
	vec3 col = mix(white, iris, smoothstep(1.03, 0.96, rad) * step(0.0, cs));
	float pr = pupil * 0.55 + 0.12;
	col = mix(col, vec3(0.012, 0.01, 0.01), smoothstep(pr + 0.04, pr, rad) * step(0.0, cs));
	// A window of light, up and to the side, that stays in the eye whatever the sun does.
	vec2 g = q - vec2(-0.22 * side, 0.26);
	glint = smoothstep(0.1, 0.06, length(g)) * step(0.0, cs);
	return col;
}

void vertex() {
	rest_pos = CUSTOM0.xyz;
	v_kind = UV2.y;
	v_shine = UV.x;
	v_metal = UV.y;
	float f = UV2.x;
	if (f > 0.0) {
		float ph = TIME * 5.0 + rest_pos.y * 9.0 + rest_pos.z * 6.0 + rest_pos.x * 4.0;
		VERTEX += NORMAL * (sin(ph) * 0.011 + sin(ph * 2.3 + 1.0) * 0.005) * f * wind;
	}
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = to_linear(COLOR.rgb);
	float ao = COLOR.a;
	vec3 p = rest_pos;
	float px = length(fwidth(p));
	float kind = floor(v_kind + 0.5);
	float broad = vnoise(p * 7.0) * 0.6 + vnoise(p * 19.0) * 0.4;
	float d = detail;
	float glint = 0.0;
	float ax = abs(p.x);
	if (kind < 0.5) {
		float fine = vnoise(vec3(p.x * 55.0, p.y * 140.0, p.z * 55.0));
		float ff = clamp(1.0 - px * 90.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.16 + (fine - 0.5) * 0.10 * ff);
	} else if (kind < 1.5) {
		// Hair: the chosen colour, long strands, and a sheen band across the crown.
		base = recolor(base, hair_base, hair_col, 0.3);
		float st = vnoise(vec3(p.x * 85.0, p.y * 5.0, p.z * 85.0));
		float st2 = vnoise(vec3(p.x * 30.0, p.y * 2.5, p.z * 30.0));
		float ff = clamp(1.0 - px * 60.0, 0.0, 1.0);
		base *= 1.0 + d * ((st - 0.5) * 0.34 * ff + (st2 - 0.5) * 0.26);
	} else if (kind < 2.5) {
		// Leather (belt, boots, gloves, satchel, straps): all of it takes the leather dye.
		base = recolor(base, leather_base, leather_col, 0.3);
		float g = vnoise(p * 160.0);
		float ff = clamp(1.0 - px * 110.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.30 + (g - 0.5) * 0.14 * ff);
	} else if (kind < 3.5) {
		// Cloth: the jacket by its blue-green, the cowl (high) and the trousers (low) by their
		// warm brown-orange. The turnip, rope and leaf are other hues and keep their own.
		vec3 lb = base;
		float hue = hue_of(COLOR.rgb);
		float sat_ok = smoothstep(0.1, 0.2, sat_of(COLOR.rgb));
		float w_coat = smoothstep(0.07, 0.04, hue_gap(hue, hue_of(coat_base))) * sat_ok;
		float warm = smoothstep(0.045, 0.03, hue_gap(hue, 0.062)) * sat_ok;
		float w_hood = warm * smoothstep(1.12, 1.2, p.y);
		float w_pants = warm * smoothstep(1.12, 1.04, p.y);
		base = mix(base, recolor(lb, coat_base, coat_col, 0.2), w_coat);
		base = mix(base, recolor(lb, hood_base, hood_col, 0.2), w_hood);
		base = mix(base, recolor(lb, pants_base, pants_col, 0.2), w_pants);
		float w = sin(p.y * 520.0) * sin((p.x + p.z) * 520.0);
		float ff = clamp(1.0 - px * 330.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.22 + w * 0.06 * ff);
	} else if (kind < 4.5) {
		float sc = vnoise(vec3(p.x * 40.0, p.y * 190.0, p.z * 40.0));
		float ff = clamp(1.0 - px * 120.0, 0.0, 1.0);
		base *= 1.0 + d * ((broad - 0.5) * 0.20 + (sc - 0.5) * 0.10 * ff);
	} else if (kind < 5.5) {
		float ring = vnoise(vec3(p.x * 6.0, p.y * 130.0, p.z * 6.0));
		base *= 1.0 + d * (ring - 0.5) * 0.22 * clamp(1.0 - px * 80.0, 0.0, 1.0);
	} else if (kind < 6.5) {
		// Skin: the chosen tone, then the face.
		base = recolor(base, skin_base, skin_col, 0.5);
		base *= 1.0 + d * (broad - 0.5) * 0.08;
		if (p.y > 1.52 && p.z > -0.02) {
			vec2 f2 = vec2(ax, p.y);
			// Stubble: jaw, chin, upper lip and sideburns.
			float jaw = smoothstep(1.632, 1.612, p.y) * smoothstep(-0.03, 0.02, p.z) * (1.0 - smoothstep(0.03, 0.02, ax) * smoothstep(1.585, 1.594, p.y) * smoothstep(1.612, 1.604, p.y));
			float burns = smoothstep(0.074, 0.084, ax) * smoothstep(1.7, 1.68, p.y) * smoothstep(1.61, 1.63, p.y) * smoothstep(0.03, 0.0, p.z);
			float st = max(jaw, burns) * stubble * (0.55 + 0.45 * vnoise(p * 900.0));
			base = mix(base, to_linear(hair_col) * 0.55, st * 0.6);
			// Freckles over the nose and cheeks.
			float fr_region = smoothstep(0.03, 0.0, abs(p.y - 1.648)) * smoothstep(0.08, 0.06, ax) * step(0.07, p.z);
			float fr = smoothstep(0.7, 0.8, vnoise(p * 165.0)) * fr_region * freckles;
			base = mix(base, base * vec3(0.7, 0.48, 0.36), fr * 0.7);
			// Blush on the cheeks.
			float bl = smoothstep(0.028, 0.0, length(vec2(ax - 0.052, p.y - 1.633))) * step(0.04, p.z);
			base = mix(base, base * vec3(1.06, 0.7, 0.68), bl * blush);
			// Lids: shadow above, liner along the lashes with a little wing.
			float lid = smoothstep(1.0, 0.35, length(vec2((ax - 0.041) / 0.027, (p.y - 1.681) / 0.015))) * step(0.075, p.z);
			base = mix(base, to_linear(shadow_col) * (0.5 + 0.5 * length(base)), lid * shadow * 0.75);
			float er = length(vec2(ax - 0.04, (p.y - 1.671) * 1.15));
			float ln = smoothstep(0.0215, 0.0185, er) * smoothstep(0.0145, 0.0165, er) * smoothstep(1.668, 1.673, p.y) * step(0.085, p.z);
			ln = max(ln, line(f2, vec2(0.056, 1.6725), vec2(0.066, 1.678), 0.0013));
			base = mix(base, vec3(0.012, 0.008, 0.008), ln * liner);
			// Lips.
			float lm = smoothstep(0.022, 0.015, ax) * smoothstep(0.012, 0.006, abs(p.y - 1.598)) * step(0.092, p.z);
			base = mix(base, to_linear(lip_col) * (0.8 + 0.4 * length(base)), lm * (0.3 + 0.6 * lip_tint));
			float slit = smoothstep(0.0024, 0.0, abs(p.y - 1.598 + ax * ax * 1.5)) * smoothstep(0.021, 0.014, ax) * step(0.095, p.z);
			base *= 1.0 - 0.55 * slit;
			// Age: lines at the corners of the eyes and from the nose to the mouth.
			float crow = 0.0;
			for (int k = 0; k < 3; k++) {
				float a = -0.35 + float(k) * 0.35;
				crow = max(crow, line(f2, vec2(0.061, 1.671 + a * 0.004), vec2(0.072, 1.671 + a * 0.012), 0.0006));
			}
			float naso = line(f2, vec2(0.016, 1.632), vec2(0.026, 1.6), 0.0009);
			base *= 1.0 - (crow + naso * 0.8) * age * 0.35;
			// Brows.
			float t = clamp((ax - 0.014) / 0.062, 0.0, 1.0);
			float by = 1.698 + brow_lift * 0.004;
			if (brow_shape < 0.5) {
				by += 0.006 * sin(t * 2.7) - 0.002 * t;
			} else if (brow_shape < 1.5) {
				by += 0.011 * sin(t * 2.85) - 0.004 * t;
			} else if (brow_shape < 2.5) {
				by += 0.009 * min(t / 0.62, 1.0) - 0.016 * max(0.0, t - 0.62) / 0.38 - 0.003 * (1.0 - t);
			} else {
				by += 0.002 * t;
			}
			float th = mix(0.0044, 0.0024, t) * (0.6 + brow_thick * 0.9) * (brow_shape > 2.5 ? 1.15 : 1.0);
			float bm = smoothstep(th, th * 0.55, abs(p.y - by)) * smoothstep(0.011, 0.017, ax) * smoothstep(0.086, 0.074, ax) * step(0.055, p.z);
			bm *= 0.7 + 0.3 * vnoise(vec3(ax * 900.0, p.y * 240.0, 0.0));
			// War paint.
			float pm = 0.0;
			float ragged = vnoise(p * 260.0) * 0.004;
			if (paint > 0.5 && paint < 1.5) {
				pm = smoothstep(0.0145 + ragged, 0.012, abs(p.y - 1.673 - ax * 0.04)) * smoothstep(0.092, 0.08, ax) * step(0.04, p.z);
			} else if (paint < 2.5 && paint > 1.5) {
				for (int k = 0; k < 3; k++) {
					float x0 = 0.034 + float(k) * 0.0135;
					pm = max(pm, line(f2, vec2(x0, 1.655), vec2(x0 + 0.004, 1.612), 0.0028 + ragged * 0.3));
				}
				pm *= step(0.04, p.z);
			} else if (paint < 3.5 && paint > 2.5) {
				pm = line(vec2(p.x, p.y), vec2(0.0, 1.589), vec2(0.0, 1.54), 0.0055 + ragged * 0.4) * step(0.05, p.z);
			} else if (paint < 4.5 && paint > 3.5) {
				pm = smoothstep(-0.004, 0.002 + ragged, p.x) * smoothstep(1.575, 1.585, p.y) * smoothstep(1.725, 1.712, p.y) * step(0.0, p.z);
			} else if (paint < 5.5 && paint > 4.5) {
				for (int k = 0; k < 3; k++) {
					pm = max(pm, smoothstep(0.0042, 0.003, length(vec2(ax - 0.022 - float(k) * 0.02, p.y - 1.716 - float(k) * 0.002))));
				}
				pm *= step(0.05, p.z);
			} else if (paint > 5.5) {
				pm = line(vec2(p.x, p.y), vec2(0.042, 1.66), vec2(0.044, 1.618), 0.0022) * step(0.05, p.z);
			}
			base = mix(base, to_linear(paint_col), pm * 0.9);
			// Scars: a pale raised line, darker at its edges. (Brows do not grow over them.)
			float sm = 0.0;
			if (scar > 0.5 && scar < 1.5) {
				sm = seg(vec2(p.x, p.y), vec2(0.028, 1.722), vec2(0.056, 1.645)) * step(0.05, p.z);
				sm += step(p.z, 0.05);
			} else if (scar < 2.5 && scar > 1.5) {
				sm = seg(vec2(p.x, p.y), vec2(-0.068, 1.652), vec2(-0.036, 1.616)) * step(0.03, p.z);
				sm += step(p.z, 0.03);
			} else if (scar < 3.5 && scar > 2.5) {
				sm = seg(vec2(p.x, p.y), vec2(0.011, 1.621), vec2(0.007, 1.588)) * step(0.08, p.z);
				sm += step(p.z, 0.08);
			} else if (scar < 4.5 && scar > 3.5) {
				sm = seg(vec2(p.x, p.y), vec2(-0.017, 1.665), vec2(0.016, 1.676)) * step(0.08, p.z);
				sm += step(p.z, 0.08);
			} else if (scar > 4.5) {
				sm = seg(vec2(p.x, p.y), vec2(0.064, 1.605), vec2(0.032, 1.565)) * step(0.0, p.z);
				sm += step(p.z, 0.0);
			} else {
				sm = 1.0;
			}
			float core = smoothstep(0.0012, 0.0004, sm);
			float edge = smoothstep(0.0026, 0.0012, sm) - core;
			bm *= 1.0 - smoothstep(0.003, 0.001, sm);
			base = mix(base, to_linear(brow_col), bm * 0.92);
			base = mix(base, base * vec3(0.78, 0.6, 0.58), edge * 0.6);
			base = mix(base, base * vec3(1.12, 0.95, 0.93) + vec3(0.03, 0.02, 0.02), core);
		}
	} else if (kind < 7.5) {
		base = paint_eye(p, base, glint);
	}
	vec3 n = normalize(NORMAL);
	float nv = clamp(dot(n, VIEW), 0.0, 1.0);
	vec3 wn = normalize(world_n);
	// (By night the sky is all but black: a faint moonlit blue stays on the edges, so the
	// squire is still a person and not a hole in the dark.)
	vec3 sky_c = mix(sky_col, max(world_sky, vec3(0.1, 0.14, 0.3)), in_world);
	float day_k = mix(1.0, mix(0.42, 1.0, world_day), in_world);
	float metal = v_metal;
	ALBEDO = base * mix(0.62, 1.0, ao) * (1.0 - metal * 0.45);
	AO = mix(0.55, 1.0, ao);
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	float fres = pow(1.0 - nv, 3.0);
	float up = smoothstep(-0.45, 0.5, wn.y);
	vec3 glow = base * sky_c * fres * up * rim * mix(0.5, 1.0, ao);
	if (metal > 0.01) {
		vec3 wv = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		vec3 r = reflect(-wv, wn);
		float h = r.y;
		vec3 sky = mix(sky_c, vec3(dot(sky_c, vec3(0.333))), 0.5);
		vec3 env = mix(ground_col, sky * 1.15, smoothstep(-0.25, 0.3, h));
		env += vec3(1.0, 0.97, 0.9) * 0.55 * exp(-pow((h - 0.12) * 5.0, 2.0));
		float face = mix(0.62, 1.0, pow(1.0 - nv, 1.5));
		glow += base * env * metal * (0.36 + 0.44 * v_shine) * face * mix(0.45, 1.0, ao);
	}
	glow += ALBEDO * mix(ground_col, sky_c, wn.y * 0.5 + 0.5) * bounce;
	glow *= day_k;
	glow += vec3(1.0, 0.98, 0.95) * glint * 0.9;
	EMISSION = glow;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = mix(smoothstep(0.0, 0.95, ndl), smoothstep(0.0, 0.28, ndl), 0.42);
	vec3 diff = LIGHT_COLOR * ATTENUATION * lit / PI;
	float k = floor(v_kind + 0.5);
	if (k > 5.5 && k < 6.5) {
		// Skin: light that goes in a little and comes out warm at the edge of the shadow.
		float band = smoothstep(-0.3, 0.12, ndl) * (1.0 - smoothstep(0.12, 0.6, ndl));
		diff += LIGHT_COLOR * ATTENUATION * vec3(0.24, 0.07, 0.04) * band / PI;
	}
	DIFFUSE_LIGHT += diff;
	if (v_shine > 0.01) {
		vec3 h = normalize(LIGHT + VIEW);
		float nh = max(dot(NORMAL, h), 0.0);
		float power = mix(10.0, 120.0, v_shine);
		if (k > 6.5) {
			power = 260.0;
		}
		float s = pow(nh, power) * v_shine * (0.35 + 1.4 * v_shine) * smoothstep(0.0, 0.2, ndl);
		if (k > 0.5 && k < 1.5) {
			s *= 0.35;  // hair: a soft sheen, not a helmet
		}
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * SPECULAR_AMOUNT * s * mix(vec3(1.0), ALBEDO * 2.5 + 0.2, v_metal);
	}
}
