// The open world's water: rivers, streams, the lake and the marsh pools (shared by
// nature_water.gdshader and nature_water_low.gdshader). Adapted from the old game's
// water_core.gdshaderinc: the surface's height now comes from the mesh (rivers run
// downhill), still water drifts slowly instead of flowing, the sky's colours and the sun
// change through the day, and the glitter fades with the light.
//
// The mesh (scripts/survival/world/water.gd) carries, for every corner:
//   UV    x = distance along the river, stretched so that patterns moving at one steady
//             rate in this number move at the water's real speed on the ground;
//         y = metres sideways from the river's centre line (towards +Z)
//   UV2   x = speed of the water in mid-stream here (m/s), y = half the water's width (m)
//   COLOR r = rapids (white water), g = calm (pools, the lake), b = the ford,
//         a = how much water there is (ribbon ends fade into the water they meet)
// `time` is set every frame by the world (it stops when the game is paused).

uniform float time = 0.0;
// How fast the patterns move compared with a river: 1 for rivers, low for still water.
uniform float flow_scale = 1.0;
// How much sun there is to glitter (0 at night).
uniform float sun_light = 1.0;
// 0 = low, 1 = medium, 2 = high (set from the Quality setting by scripts/gfx/water.gd).
uniform int quality = 2;
// 1 = normal, less with the "reduce motion" setting (calms the swell and the sparkle).
uniform float motion = 1.0;
uniform int debug_view = 0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
#ifndef WATER_LOW
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
#endif
uniform vec3 sun_dir = vec3(-0.4801, 0.7802, -0.4001);
uniform vec3 sky_top : source_color = vec3(0.247, 0.525, 0.839);
uniform vec3 sky_horizon : source_color = vec3(0.839, 0.922, 0.961);
// Colour of the water itself: ankle-deep, waist-deep, over your head.
uniform vec3 col_shallow : source_color = vec3(0.30, 0.80, 0.74);
uniform vec3 col_mid : source_color = vec3(0.10, 0.60, 0.70);
uniform vec3 col_deep : source_color = vec3(0.04, 0.34, 0.52);
uniform vec3 col_foam : source_color = vec3(0.97, 0.99, 1.0);

// Patterns travel at this many UV.x units a second in mid-stream (see Terrain.FLOW_REF).
const float FLOW_REF = 2.0;
const float LANES = 4.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// A slow swell, a few centimetres at most: wading depth is measured from the still surface.
	float swell = sin(wpos.x * 0.55 - time * 1.6) * 0.02 + sin(wpos.z * 0.9 - time * 1.1 + wpos.x * 0.2) * 0.016;
	VERTEX.y += swell * motion;
	wpos.y += swell * motion;
}

// How fast the water moves across the river: 1 in mid-stream, a quarter at the banks.
float lane_speed(float lane) {
	float q = clamp((lane + 0.5) / LANES, 0.0, 1.0);
	return 0.25 + 0.75 * (1.0 - q * q);
}

// The noise, carried downstream. The river is cut into lanes that each move at their own
// speed, and neighbouring lanes are blended, so the middle outruns the edges without the
// pattern ever tearing or having to start again.
vec4 flow_noise(vec2 at, vec2 scale, float q, float rate) {
	float l = q * LANES - 0.5;
	float i0 = max(floor(l), 0.0);
	float i1 = min(i0 + 1.0, LANES - 1.0);
	float f = smoothstep(0.0, 1.0, clamp(l - i0, 0.0, 1.0));
	float s0 = time * flow_scale * FLOW_REF * rate * lane_speed(i0);
	float s1 = time * flow_scale * FLOW_REF * rate * lane_speed(i1);
	vec2 uv0 = vec2(at.x * scale.x - fract(s0 * scale.x) + i0 * 0.37, at.y * scale.y + i0 * 0.21);
	vec2 uv1 = vec2(at.x * scale.x - fract(s1 * scale.x) + i1 * 0.37, at.y * scale.y + i1 * 0.21);
	// (The lanes are offset from each other, so the texture's own idea of how fast the
	// pattern changes across the screen is wrong at a lane's edge: tell it the truth.)
	vec2 gx = dFdx(at * scale);
	vec2 gy = dFdy(at * scale);
	return mix(textureGrad(noise_tex, uv0, gx, gy), textureGrad(noise_tex, uv1, gx, gy), f);
}

vec3 sky_color(vec3 d) {
	float h = clamp(d.y, 0.0, 1.0);
	vec3 c = mix(sky_horizon, sky_top, pow(h, 0.55));
	float s = max(dot(d, normalize(sun_dir)), 0.0);
	return c + vec3(1.0, 0.85, 0.6) * pow(s, 24.0) * 0.35;
}

// Where the thing seen at this point of the screen is, in view space.
vec3 scene_at(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 p = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return p.xyz / p.w;
}

void fragment() {
	float phi = UV.x;
	float lat = UV.y;
	float mid_speed = UV2.x;
	float q = clamp(abs(lat) / max(UV2.y, 0.1), 0.0, 1.0);
	float rapids = COLOR.r;
	float calm = COLOR.g;
	float ford = COLOR.b;
	// 0 = still, 1 = an ordinary stretch in mid-stream, more in the rapids.
	float pace = mid_speed * (0.25 + 0.75 * (1.0 - q * q)) / FLOW_REF;
	float dist = length(VERTEX);
	vec3 view_w = normalize(CAMERA_POSITION_WORLD - wpos);

	// ---------------------------------------------------------------- ripples
	vec4 big = flow_noise(vec2(phi, lat), vec2(0.07, 0.15), q, 1.0);
	vec4 fine = flow_noise(vec2(phi + 31.0, lat + 7.0), vec2(0.19, 0.33), q, 1.12);
	// A little wind ripple that does not follow the current.
	vec4 wind = texture(noise_tex, wpos.xz * 0.31 + vec2(time * 0.021, -time * 0.034) * motion);
	vec2 slope = (big.ba - 0.5) * 0.8 + (fine.ba - 0.5) * 0.55 + (wind.ba - 0.5) * 0.3;
	slope *= 0.35 + 0.4 * pace + 0.7 * rapids;
	// Ripples fade with distance, or far water turns to glitter.
	slope *= 1.0 / (1.0 + dist * 0.015);
	vec3 n_w = normalize(vec3(-slope.x, 1.0, -slope.y));

	// ---------------------------------------------------------------- what is under the water
	vec2 suv = SCREEN_UV;
	vec3 here = scene_at(suv, INV_PROJECTION_MATRIX);
	float thick0 = length(here) - dist;
	vec3 here_w = (INV_VIEW_MATRIX * vec4(here, 1.0)).xyz;
	float depth0 = max(wpos.y - here_w.y, 0.0);
	// With anti-aliasing, the rim of something standing in front of the water can report a
	// depth nearer than the water: there, pretend the water is open and deep.
	bool in_front = thick0 < -0.06;
	if (in_front) {
		depth0 = 2.0;
		thick0 = 2.0;
	}

#ifndef WATER_LOW
	// Bend the view through the surface: more where the water is deeper, less far away.
	vec2 bend = slope * 0.055 * smoothstep(0.0, 0.5, thick0) / (1.0 + dist * 0.06);
	vec2 ruv = clamp(suv + bend, vec2(0.001), vec2(0.999));
	vec3 under = scene_at(ruv, INV_PROJECTION_MATRIX);
	if (length(under) < dist + 0.02) {
		// That would drag something from in front of the water into it.
		ruv = suv;
		under = here;
	}
	vec3 under_w = (INV_VIEW_MATRIX * vec4(under, 1.0)).xyz;
	float depth = in_front ? 2.0 : max(wpos.y - under_w.y, 0.0);
	float thick = in_front ? 2.0 : max(length(under) - dist, 0.0);
	vec3 bed = texture(screen_tex, ruv).rgb;
#else
	float depth = depth0;
	float thick = max(thick0, 0.0);
	vec3 under_w = here_w;
#endif

	// How much water the eye looks through: mostly how deep it is, a little how slanted the look.
	float d_eff = depth * 0.8 + min(thick, 5.0) * 0.2;
	float murk = 1.0 - exp(-d_eff * 0.95);
	vec3 body = mix(col_shallow, col_mid, smoothstep(0.1, 1.1, d_eff));
	body = mix(body, col_deep, smoothstep(0.9, 3.2, d_eff));

	// ---------------------------------------------------------------- foam
	// 1. Where the water meets anything (banks, stones, posts, legs): a crisp white line,
	//    and a second, broken one a little way out that breathes in and out.
	vec4 shore_n = texture(noise_tex, wpos.xz * 0.23 + vec2(-time * 0.05, time * 0.016));
	float rim_w = 0.035 + 0.055 * shore_n.r;
	float rim = 1.0 - smoothstep(rim_w * 0.5, rim_w, depth0);
	float band_at = 0.17 + 0.05 * sin(time * 0.7 * motion + phi * 0.3 + shore_n.r * 5.0);
	float band = (1.0 - smoothstep(0.0, 0.02, abs(depth0 - band_at) - 0.012)) * smoothstep(0.45, 0.56, shore_n.r + (shore_n.g - 0.5) * 0.3);
	float foam = max(rim, band * 0.7);

	// 2. Streaks that ride the current: thin, tapering, more of them where it runs fast.
	//    (They wander a little from side to side, so they are not ruled lines.)
	float wander = (big.r - 0.5) * 0.5 + (fine.r - 0.5) * 0.12;
	vec4 streak_n = flow_noise(vec2(phi + 11.0, lat + wander), vec2(0.062, 1.45), q, 1.0);
	vec4 streak_m = flow_noise(vec2(phi + 53.0, lat + 3.0), vec2(0.011, 0.12), q, 1.0);
	float streak_v = streak_n.r * 0.72 + streak_m.r * 0.28;
	float streak_th = mix(0.82, 0.78, clamp(pace, 0.0, 1.0)) - rapids * 0.05;
	float streak = smoothstep(streak_th, streak_th + 0.04, streak_v - fine.g * 0.035);
	streak *= smoothstep(0.05, 0.3, pace) * (0.42 + 0.4 * rapids);
	// 3. White water: a lace of foam that closes up into solid white where it is roughest.
	//    Big holes and small holes together, or close to the eye it is a net of fat ropes.
	vec4 lace = flow_noise(vec2(phi + 77.0, lat + 1.7 + wander * 0.5), vec2(0.47, 0.83), q, 1.06);
	float boil = big.r * 0.42 + streak_m.r * 0.38 + fine.r * 0.2;
	float boil_th = mix(0.86, 0.53, rapids);
	float churn_v = (boil - boil_th) * 2.4 - fine.g * 0.4 - lace.g * 0.34 + 0.1;
	float churn = smoothstep(0.0, 0.05, churn_v) * smoothstep(0.0, 0.3, rapids);
	// (Thin foam at the edge of a patch lets a little of the water's colour through.)
	float foam_thin = (1.0 - smoothstep(0.03, 0.3, churn_v)) * churn;
	// 4. Shallow, quick water over stones breaks into flecks.
	float riffle = smoothstep(0.8, 0.35, depth0) * smoothstep(0.06, 0.2, depth0) * smoothstep(0.15, 0.4, pace)
		* smoothstep(0.0, 0.04, (fine.r * 0.65 + big.r * 0.35 - 0.63) * 2.0 - fine.g * 0.5) * 0.6;
	foam_thin *= step(max(foam, max(streak, riffle)), churn - 0.01);
	foam = max(foam, max(streak, max(churn, riffle)));
	vec3 foam_col = mix(col_foam, col_foam * vec3(0.74, 0.9, 0.97), foam_thin * 0.75);
	// Foam is not drawn on things standing in front of the water.
	if (in_front) {
		foam = 0.0;
	}

	// ---------------------------------------------------------------- mirror and glints
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 n_soft = normalize(mix(up, n_w, 0.3));
	float facing = clamp(dot(view_w, n_soft), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	fres = min(fres, 0.62);
	vec3 refl_w = reflect(-view_w, n_soft);
	refl_w.y = abs(refl_w.y);
	vec3 mirror = sky_color(refl_w);
#ifndef WATER_LOW
	if (quality >= 1) {
		// March the mirrored ray across the screen, to find the far bank, the trees, the bridge.
		// (The ray is that of flat water; the ripples only wobble the picture it brings back.)
		vec3 dir_v = normalize((VIEW_MATRIX * vec4(reflect(-view_w, up), 0.0)).xyz);
		int steps = quality >= 2 ? 20 : 11;
		float len = quality >= 2 ? 0.5 : 1.0;
		float grow = quality >= 2 ? 1.25 : 1.42;
		vec3 p = VERTEX + dir_v * 0.1;
		vec3 before = p;
		vec2 hit_uv = vec2(0.0);
		float hit = 0.0;
		for (int i = 0; i < steps; i++) {
			before = p;
			p += dir_v * len;
			vec4 clip = PROJECTION_MATRIX * vec4(p, 1.0);
			if (clip.w <= 0.0) {
				break;
			}
			vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
			if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
				break;
			}
			vec3 s = scene_at(uv, INV_PROJECTION_MATRIX);
			float behind = s.z - p.z;  // > 0: the ray has gone behind what is drawn there
			if (behind > 0.0) {
				if (behind < len * 1.5 + 2.0) {
					// Look again half-way back, for a cleaner edge.
					vec3 half_p = (before + p) * 0.5;
					vec4 half_clip = PROJECTION_MATRIX * vec4(half_p, 1.0);
					vec2 half_uv = half_clip.xy / half_clip.w * 0.5 + 0.5;
					vec3 hs = scene_at(half_uv, INV_PROJECTION_MATRIX);
					hit_uv = (hs.z - half_p.z > 0.0) ? half_uv : uv;
					hit = 1.0;
				}
				break;
			}
			len *= grow;
		}
		if (hit > 0.5) {
			vec2 edge = smoothstep(vec2(0.0), vec2(0.07), hit_uv) * smoothstep(vec2(0.0), vec2(0.07), 1.0 - hit_uv);
			vec2 wobble = slope * 0.05 / (1.0 + dist * 0.03);
			vec3 seen = texture(screen_tex, clamp(hit_uv + wobble, vec2(0.001), vec2(0.999))).rgb;
			mirror = mix(mirror, seen, edge.x * edge.y * 0.9);
		}
	}
#endif

	// Sparkle: tiny four-pointed glints that wink on and off, thickest towards the sun.
	vec3 sun = normalize(sun_dir);
	float toward_sun = pow(max(dot(reflect(-view_w, up), sun), 0.0), 3.0);
	vec2 sp = vec2(phi - time * flow_scale * FLOW_REF * 0.45 * motion, lat) / 0.42;
	vec2 sp_id = floor(sp);
	float h1 = fract(sin(dot(sp_id, vec2(127.1, 311.7))) * 43758.5453);
	float h2 = fract(sin(dot(sp_id, vec2(269.5, 183.3))) * 43758.5453);
	vec2 sp_d = abs(fract(sp) - 0.5 - (vec2(h1, h2) - 0.5) * 0.55);
	float wink = smoothstep(0.35, 1.0, sin(time * (1.6 + 2.2 * h2) + h1 * 40.0));
	float chosen = step(1.0 - (0.09 + 0.5 * toward_sun) * (0.5 + 0.5 * pace), fract(h1 * 7.31 + h2 * 3.17));
	float sp_r = (0.18 + 0.1 * toward_sun) * wink;
	// A glint keeps a size of at least about a pixel, or it would flicker in the distance.
	float px = fwidth(sp.x) + fwidth(sp.y);
	float star = (1.0 - smoothstep(sp_r * 0.6, sp_r + px * 0.5, sp_d.x + sp_d.y + 14.0 * sp_d.x * sp_d.y));
	float sparkle = star * wink * chosen * (0.45 + 0.55 * toward_sun) * (1.0 - foam) / (1.0 + dist * dist * 0.0012) * sun_light;

	// ---------------------------------------------------------------- put together
	float edge_fade = in_front ? 1.0 : smoothstep(0.0, 0.035, depth0);
#ifndef WATER_LOW
	if (quality >= 1) {
		// Sunlight gathered into a dancing net on the riverbed, in the shallows.
		vec2 cuv = under_w.xz + sun.xz / sun.y * depth;
		float c1 = texture(noise_tex, cuv * 0.21 + vec2(time * 0.035, time * 0.012)).g;
		float c2 = texture(noise_tex, cuv * 0.29 + vec2(-time * 0.02, time * 0.03) + 0.37).g;
		float net = pow(1.0 - min(c1, c2 + 0.08), 6.0);
		float caustic = net * smoothstep(0.03, 0.25, depth) * exp(-depth * 0.9);
		bed *= 1.0 + caustic * 1.5;
	}
	vec3 absorb = exp(-d_eff * vec3(1.5, 0.45, 0.38));
	vec3 through = bed * absorb * (1.0 - murk);
	ALBEDO = mix(body * murk * (1.0 - fres), foam_col, foam);
	EMISSION = (through * (1.0 - fres) + mirror * fres) * (1.0 - foam) + vec3(1.0, 0.98, 0.92) * sparkle * 2.2;
	ALPHA = edge_fade * COLOR.a;
#else
	ALBEDO = mix(body * (1.0 - fres), foam_col, foam);
	EMISSION = mirror * fres * (1.0 - foam) + vec3(1.0, 0.98, 0.92) * sparkle * 2.2;
	ALPHA = edge_fade * clamp(max(0.42 + 0.58 * murk, max(foam, fres)), 0.0, 1.0) * COLOR.a;
#endif
	if (debug_view == 1) { ALBEDO = vec3(0.0); EMISSION = vec3(foam); }
	if (debug_view == 2) { ALBEDO = vec3(0.0); EMISSION = mirror * fres; }
	if (debug_view == 3) { ALBEDO = vec3(0.0); EMISSION = vec3(depth0 * 0.4, thick0 * 0.1, fres); }
	if (debug_view == 4) { ALBEDO = body * murk; EMISSION = vec3(0.0); }
	if (debug_view == 5) { ALBEDO = vec3(0.0); EMISSION = vec3(sparkle); }
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(n_w, vec3(0.0, 1.0, 0.0), foam * 0.7), 0.0)).xyz);
	// (No shine from the lights: on rippled water it turns into wriggling worms. The sun's
	// glitter is the sparkle above.)
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
