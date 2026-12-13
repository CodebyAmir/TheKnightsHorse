# Renderer test: sky, sun, fog, clouds over a few shapes.
extends Node3D

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const GfxM = preload("res://scripts/gfx/renderer.gd")

var gfx
var frames := 0
var shot_path := ""


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
	gfx = GfxM.Gfx.new(self)
	var g := B.GeoBuilder.new(7)
	g.box(900, 0.2, 900, 0x7fa650, 0, -0.1, 300)
	g.box(1.2, 1.2, 1.2, 0xc8553d, -4.5, 0.6, 6, 0, 0.5)
	g.cyl(0.4, 0.6, 1.6, 0x8a6a4a, -2.6, 0.8, 6)
	g.cone(0.7, 1.6, 0x3f7d3a, -0.9, 0.8, 6)
	g.blob(0.75, 0x9a9a92, 0.9, 0.7, 6, 0)
	g.ball(0.7, 0xd9b84a, 2.7, 0.7, 6)
	g.at(5, 0, 9, 0.4, func():
		g.box(3, 1.6, 2.4, 0xe8dcc0, 0, 0.8, 0)
		g.roof(3.4, 1.3, 2.8, 0xa04a3a, 0, 1.6, 0))
	var rr := M.rng(3)
	for i in 600:
		g.cone(1.2, 5.0, 0x3f7d3a, rr.rr(-150, 150), 2.5, rr.rr(20, 500), 6)
	add_child(g.mesh())
	add_child(B.capsule(0.3, 0.8, B.mat(0xb9c0c9, {"metal": 0.8, "rough": 0.35}), 0, 1.2, 4))
	gfx.camera.look_at_from_position(Vector3(0, 3.0, -4), Vector3(0, 2.2, 10))


func _process(dt: float) -> void:
	frames += 1
	gfx.update(dt, frames / 60.0, Vector3.ZERO)
	if frames == 30:
		print("fps ", Engine.get_frames_per_second())
		if shot_path != "":
			await RenderingServer.frame_post_draw
			print("shot err=", get_viewport().get_texture().get_image().save_png(shot_path))
		get_tree().quit()
