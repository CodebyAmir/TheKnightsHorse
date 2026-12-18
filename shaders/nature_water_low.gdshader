// The open world's water on low quality: see-through by plain blending, nothing bent or
// mirrored but the sky, so no copy of the screen is made.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#define WATER_LOW
#include "res://shaders/nature_water.gdshaderinc"
