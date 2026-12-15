// Soft puffs of spray hanging over the rapids: squares that always face the camera.
//   INSTANCE_CUSTOM.x  age, 0 (new) .. 1 (gone)     INSTANCE_CUSTOM.y  a random number
//   COLOR.a            strength
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 tint : source_color = vec3(0.93, 0.97, 1.0);

varying float age;
varying float seed;
varying float strength;

void vertex() {
	age = INSTANCE_CUSTOM.x;
	seed = INSTANCE_CUSTOM.y;
	strength = COLOR.a;
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float n = texture(noise_tex, UV * 0.35 + vec2(seed * 7.0, seed * 3.0 - age * 0.15)).r;
	float a = smoothstep(1.0, 0.15, d + (n - 0.5) * 0.7);
	a *= smoothstep(0.0, 0.25, age) * (1.0 - smoothstep(0.45, 1.0, age));
	// Melt into whatever the puff touches instead of cutting a hard line across it.
	float scene = texture(depth_tex, SCREEN_UV).r;
	vec4 sv = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene, 1.0);
	float gap = -sv.z / sv.w + VERTEX.z;
	a *= smoothstep(0.0, 0.6, gap);
	ALBEDO = tint;
	ALPHA = a * strength;
}
