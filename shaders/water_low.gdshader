// The river on low quality: the same colours, foam and current, but see-through by plain
// blending: nothing under the surface is bent and nothing is mirrored but the sky, so no
// copy of the screen has to be made.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#define WATER_LOW
#include "res://shaders/water_core.gdshaderinc"
