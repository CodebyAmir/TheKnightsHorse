// The river: a see-through, flat-shaded sheet with gentle ripples.
// `time` is set by the terrain every frame (so the water stops when the game is paused).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float time = 0.0;
uniform float water_level = 0.85;
uniform vec4 albedo : source_color = vec4(0.306, 0.655, 0.812, 0.8);
uniform float roughness : hint_range(0.0, 1.0) = 0.18;
uniform float metallic : hint_range(0.0, 1.0) = 0.05;

void vertex() {
	// The mesh sits at the world origin, so these are world coordinates.
	VERTEX.y = water_level + sin(VERTEX.x * 0.55 + time * 1.6) * 0.035 + sin(VERTEX.z * 0.9 - time * 1.1 + VERTEX.x * 0.2) * 0.03;
}

void fragment() {
	// One normal per facet, pointing at the viewer's side.
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VERTEX) > 0.0) {
		n = -n;
	}
	NORMAL = n;
	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
	ROUGHNESS = roughness;
	METALLIC = metallic;
}
