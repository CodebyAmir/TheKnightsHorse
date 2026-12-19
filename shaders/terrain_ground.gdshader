// The ground of the open world, painted: grass in the colour of its region, forest-floor
// litter, dirt paths, marsh mud, sandy banks and rock on the steep faces (with strata and
// cracks, moss on its tops), hollows a shade darker and ridges catching the sun.
//
// The mesh is a set of flat square patches (scripts/survival/world/terrain.gd picks them
// round the camera, finer near it); this shader lifts every corner to the height map and
// slides the odd corners onto their even neighbours as a patch nears the edge of its
// range, so a patch meets its coarser neighbour without a crack (CDLOD).
//   MODEL_MATRIX       x scale = size of one cell of the patch, origin = its corner
//   INSTANCE_CUSTOM    x = level of detail, y = distance where the sliding starts, z = ends
// The maps (scripts/survival/world/land.gd) have one sample every 2 m from -1024 to +1024.
shader_type spatial;
render_mode world_vertex_coords, cull_back, diffuse_burley;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D ground_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D tint_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
// Where the camera is (for the sliding; the same in the shadow pass).
uniform vec3 view_pos = vec3(0.0);
// 1 = all the painted detail, less on low quality.
uniform float detail = 1.0;
uniform vec3 sky_col : source_color = vec3(0.62, 0.78, 0.98);
uniform vec3 bounce_col : source_color = vec3(0.30, 0.33, 0.20);
uniform float bounce = 0.1;
// 0 at night, 1 by day (world.gd sets it): the bounce light fades with the sun.
uniform float daylight = 1.0;

const float N = 1025.0;
const float HALF = 1024.0;
const float CELL = 2.0;

varying vec3 wpos;

vec2 map_uv(vec2 p) {
	return ((p + HALF) / CELL + 0.5) / N;
}

float hgt(vec2 p) {
	return textureLod(height_map, map_uv(p), 0.0).r;
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	float cell = length(MODEL_MATRIX[0].xyz);
	vec2 origin = MODEL_MATRIX[3].xz;
	vec2 g = floor((VERTEX.xz - origin) / cell + 0.5);
	vec2 wp = origin + g * cell;
	float d = distance(wp, view_pos.xz);
	float morph = clamp((d - INSTANCE_CUSTOM.y) / max(INSTANCE_CUSTOM.z - INSTANCE_CUSTOM.y, 0.001), 0.0, 1.0);
	g -= mod(g, 2.0) * morph;
	wp = origin + g * cell;
	VERTEX = vec3(wp.x, hgt(wp), wp.y);
	wpos = VERTEX;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 p = wpos.xz;
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float near = (1.0 - smoothstep(25.0, 80.0, dist)) * detail;
	float mid = (1.0 - smoothstep(60.0, 240.0, dist)) * detail;

	// ------------------------------------------------ shape: normal and hollows
	float e = dist < 120.0 ? 1.0 : 2.0;
	float hl = hgt(p - vec2(e, 0.0));
	float hr = hgt(p + vec2(e, 0.0));
	float hd = hgt(p - vec2(0.0, e));
	float hu = hgt(p + vec2(0.0, e));
	vec3 nw = normalize(vec3(hl - hr, 2.0 * e, hd - hu));
	float hc = (hl + hr + hd + hu) * 0.25;
	float ring = (hgt(p + vec2(5.0, 0.0)) + hgt(p - vec2(5.0, 0.0)) + hgt(p + vec2(0.0, 5.0)) + hgt(p - vec2(0.0, 5.0))) * 0.25;
	float cav = clamp((ring - hc) * 0.6, -1.0, 1.0);  // > 0 in a hollow, < 0 on a ridge

	vec4 tint = texture(tint_map, map_uv(p));
	vec4 gm = texture(ground_map, map_uv(p));

	// The paint: broad patches, brush-sized dabs, and fine grain up close.
	float n1 = texture(noise_tex, p * 0.011).r;
	float n2 = texture(noise_tex, p * 0.043 + 0.31).r;
	float n3 = texture(noise_tex, p * 0.19 + 0.57).r;
	float n4 = texture(noise_tex, p * 0.83 + 0.13).r;
	float n5 = texture(noise_tex, p * 2.7 + 0.71).r;

	// ------------------------------------------------ grass
	vec3 grass = to_linear(tint.rgb);
	// The painted grade (grass_field.gdshader does the same, so blades and ground match):
	// a touch less lemon, a touch deeper. The baked tints read lime under the sun.
	grass *= vec3(0.64, 0.79, 0.73);
	grass *= 0.84 + 0.3 * n1 + 0.16 * (n2 - 0.5);
	// Sun-bleached and lush patches.
	grass = mix(grass, grass * vec3(1.18, 1.08, 0.62), smoothstep(0.58, 0.82, n2) * 0.3);
	grass = mix(grass, grass * vec3(0.78, 0.95, 0.85), smoothstep(0.62, 0.85, 1.0 - n2) * 0.35);
	grass *= 1.0 + (n3 - 0.5) * 0.22 * mid + (n4 - 0.5) * 0.22 * near + (n5 - 0.5) * 0.14 * near;
	vec3 col = grass;

	// ------------------------------------------------ forest floor: litter, leaves, moss
	vec3 floor_c = vec3(0.105, 0.085, 0.045) * (0.8 + 0.4 * n3);
	floor_c = mix(floor_c, vec3(0.20, 0.11, 0.035), smoothstep(0.55, 0.75, n4) * near * 0.8);
	floor_c = mix(floor_c, grass * 0.55, smoothstep(0.5, 0.7, n2) * 0.5);
	float lit = smoothstep(0.3, 0.7, tint.a + (n3 - 0.5) * 0.45 + (n5 - 0.5) * 0.25 * near);
	col = mix(col, floor_c, lit * 0.8);

	// ------------------------------------------------ dirt
	vec3 dirt = vec3(0.30, 0.19, 0.095) * (0.82 + 0.36 * n3);
	float peb = texture(noise_tex, p * 0.75).g;
	dirt = mix(dirt, vec3(0.34, 0.26, 0.17), (1.0 - smoothstep(0.03, 0.12, peb)) * 0.6 * near);
	dirt = mix(dirt, dirt * 0.7, smoothstep(0.6, 0.85, n4) * near);
	float wd = smoothstep(0.38, 0.62, gm.r + (n3 - 0.5) * 0.4 + (n5 - 0.5) * 0.2 * near);
	col = mix(col, dirt, wd);

	// ------------------------------------------------ marsh mud (wet: it shines)
	vec3 mud = vec3(0.085, 0.066, 0.042) * (0.8 + 0.35 * n2);
	mud = mix(mud, vec3(0.13, 0.13, 0.06), smoothstep(0.55, 0.8, n3) * 0.6);
	float wm = smoothstep(0.38, 0.62, gm.g + (n2 - 0.5) * 0.35 + (n4 - 0.5) * 0.2 * near);
	col = mix(col, mud, wm);

	// ------------------------------------------------ sand and gravel
	vec3 sand = vec3(0.37, 0.305, 0.19) * (0.88 + 0.24 * n3);
	sand = mix(sand, vec3(0.30, 0.28, 0.25), (1.0 - smoothstep(0.04, 0.14, texture(noise_tex, p * 1.3).g)) * near * 0.7);
	float ws = smoothstep(0.38, 0.62, gm.b + (n4 - 0.5) * 0.35 * near + (n2 - 0.5) * 0.2);
	col = mix(col, sand, ws);

	// ------------------------------------------------ rock: steep faces and outcrops
	float steep = 1.0 - nw.y;
	float wr = max(gm.a, smoothstep(0.22, 0.36, steep + (n2 - 0.5) * 0.14));
	wr = smoothstep(0.4, 0.6, wr + (n3 - 0.5) * 0.3);
	// On a cliff the patterns run across the face, not down it.
	vec2 face = abs(nw.x) > abs(nw.z) ? vec2(wpos.z, wpos.y) : vec2(wpos.x, wpos.y);
	float strata = sin(wpos.y * 1.4 + n2 * 5.0 + texture(noise_tex, face * vec2(0.05, 0.2)).r * 3.0) * 0.5 + 0.5;
	vec3 rock = mix(vec3(0.19, 0.175, 0.155), vec3(0.34, 0.31, 0.27), strata * 0.55 + n3 * 0.45);
	float crack = texture(noise_tex, face * vec2(0.09, 0.05) + 0.2).g;
	rock *= mix(0.55, 1.0, smoothstep(0.02, 0.1, crack));
	rock *= 0.9 + 0.2 * texture(noise_tex, face * 0.6).r * near;
	// Moss and grass hold on to the flatter tops.
	rock = mix(rock, grass * 0.75, smoothstep(0.8, 0.93, nw.y + (n4 - 0.5) * 0.1) * 0.75);
	col = mix(col, rock, wr);

	// ------------------------------------------------ painted light and shade
	col *= 1.0 - clamp(cav, 0.0, 1.0) * 0.28;
	col = mix(col, col * vec3(1.15, 1.1, 0.92), clamp(-cav, 0.0, 1.0) * 0.45);

	// By moonlight colour drains out: greens and browns go to a cool blue-grey (the eye
	// does it, and so do painters). Without this the night was just a dim green day.
	{
		float k_night = (1.0 - daylight) * 0.62;
		col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * vec3(0.8, 0.92, 1.2), k_night);
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.35, wm * (1.0 - wr));
	SPECULAR = mix(0.12, 0.5, wm * (1.0 - wr));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	// A little sky and ground light of our own so the shaded side keeps its colour
	// (the same idea as the characters' shader).
	EMISSION = col * mix(bounce_col, sky_col, nw.y * 0.5 + 0.5) * bounce * mix(0.35, 1.0, daylight);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// A soft two-step ramp, like the characters: a broad falloff and a firmer edge.
	float lit = mix(smoothstep(-0.05, 0.9, ndl), smoothstep(0.0, 0.3, ndl), 0.35);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * lit / PI;
	if (SPECULAR_AMOUNT > 0.15) {
		vec3 h = normalize(LIGHT + VIEW);
		float s = pow(max(dot(NORMAL, h), 0.0), 40.0) * SPECULAR_AMOUNT * smoothstep(0.0, 0.2, ndl);
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * s * 0.25;
	}
}
