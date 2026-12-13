// Vertex-coloured foliage that sways in the wind; higher vertices move more.
// Each object (or MultiMesh instance) gets its own phase from where it stands.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float strength = 0.12;
uniform float height_scale = 0.25;
uniform float wind = 1.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = max(0.0, VERTEX.y) * height_scale;
	float ph = origin.x * 0.21 + origin.z * 0.17 + VERTEX.y * 0.3;
	float gust = sin(TIME * 1.3 + ph) + 0.45 * sin(TIME * 2.9 + ph * 1.7);
	VERTEX.x += gust * h * strength * wind;
	VERTEX.z += cos(TIME * 1.1 + ph * 1.3) * h * strength * 0.6 * wind;
	// Vertex colours are stored as sRGB.
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
}
