// The open world's water on medium and high quality (all the work is in
// nature_water.gdshaderinc).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/nature_water.gdshaderinc"
