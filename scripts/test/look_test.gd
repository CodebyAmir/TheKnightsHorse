# Look test: the real terrain under the real renderer, to tune lighting against the original.
extends Node3D

const GfxM = preload("res://scripts/gfx/renderer.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")

var gfx
var terrain
var frames := 0
var shot_path := ""
var cam_pos := Vector3(0, 4.6, -6.5)
var cam_at := Vector3(0, 2.0, 12)


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
		elif a.begins_with("--cam="):
			var v := a.substr(6).split(",")
			cam_pos = Vector3(float(v[0]), float(v[1]), float(v[2]))
			cam_at = Vector3(float(v[3]), float(v[4]), float(v[5]))
	gfx = GfxM.Gfx.new(self)
	var t0 := Time.get_ticks_msec()
	terrain = TerrainM.Terrain.new()
	print("terrain ms ", Time.get_ticks_msec() - t0)
	add_child(terrain.mesh)
	add_child(terrain.water)
	if ResourceLoader.exists("res://scripts/actors/horse.gd"):
		var HorseM = load("res://scripts/actors/horse.gd")
		var horse = HorseM.Horse.new()
		add_child(horse.root)
		horse.root.position = Vector3(0, terrain.height(0, 2), 2)
	cam_pos.y += terrain.height(cam_pos.x, cam_pos.z)
	gfx.camera.look_at_from_position(cam_pos, cam_at)


func _process(dt: float) -> void:
	frames += 1
	gfx.update(dt, frames / 60.0, Vector3.ZERO)
	terrain.update(frames / 60.0)
	if frames == 30:
		print("fps ", Engine.get_frames_per_second())
		if shot_path != "":
			await RenderingServer.frame_post_draw
			print("shot err=", get_viewport().get_texture().get_image().save_png(shot_path))
		get_tree().quit()
