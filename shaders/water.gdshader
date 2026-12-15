// The river: clear in the shallows, deep blue-green in the channel, with foam where it
// meets things, streaks that ride the current, a mirror of the far bank and sun-sparkle.
// (Medium and high quality. The work is all in water_core.gdshaderinc.)
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/water_core.gdshaderinc"
