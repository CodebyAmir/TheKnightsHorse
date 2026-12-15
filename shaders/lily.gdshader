// Things that float on the river (lily pads, their flowers, drifting leaves): they bob and
// rock a little, each in its own time, and are nudged aside by whatever wades past.
// Vertex colours give the colour; a MultiMesh's instance colour tints it.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, world_vertex_coords;

uniform float time = 0.0;
// 1 = normal, less with the "reduce motion" setting.
uniform float motion = 1.0;
// Whoever is wading: x, z, how far the push reaches (m), how hard (0..1).
uniform vec4 pusher = vec4(0.0, 0.0, 1.0, 0.0);

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 arm = VERTEX - origin;
	float ph = origin.x * 1.31 + origin.z * 0.73;
	float bob = sin(time * 1.4 + ph) * 0.012 + sin(time * 2.3 + ph * 1.7) * 0.006;
	float rock = arm.x * sin(time * 1.1 + ph * 0.6) * 0.035 + arm.z * cos(time * 0.9 + ph) * 0.035;
	vec2 away = origin.xz - pusher.xy;
	float d = length(away);
	float k = pusher.w * (1.0 - smoothstep(pusher.z * 0.35, pusher.z, d));
	VERTEX.xz += (away / max(d, 0.001)) * k * 0.5;
	VERTEX.y += (bob + rock) * motion + k * (sin(time * 9.0 + ph) * 0.02 - 0.015) + arm.x * k * 0.12 * sin(time * 6.0 + ph);
	// Vertex colours are stored as sRGB.
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.55;
	SPECULAR = 0.35;
}
