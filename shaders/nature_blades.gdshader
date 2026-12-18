// Grass, reeds, fronds, big leaves and petals: thin, seen from both sides (see nature.gdshaderinc).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

#define BLADES
#include "res://shaders/nature.gdshaderinc"
