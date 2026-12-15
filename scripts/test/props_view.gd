# Props viewer: builds the real level and photographs every prop from a fixed spot,
# so the scenery can be compared before and after a change.
#
#   godot --path . --windowed --resolution 1600x900 res://test/props_view.tscn -- --ephemeral --windowed --shot=D:/path/prefix
#
# Options (after --):
#   --shot=<prefix>  save <prefix>_<view>.png for every viewpoint
#   --views=a,b,c    only these viewpoints
#   --fps            also time a few seconds from three busy viewpoints (uncapped)
extends Node3D

const B = preload("res://scripts/gfx/build.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const LevelM = preload("res://scripts/world/level1.gd")
const ParticlesM = preload("res://scripts/gfx/particles.gd")
const GfxM = preload("res://scripts/gfx/renderer.gd")

var shot_prefix := ""
var only_views: Array = []
var want_fps := false
var terrain
var level
var particles
var gfx
var time := 0.0


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
		elif a.begins_with("--views="):
			only_views = Array(a.substr(8).split(","))
		elif a == "--fps":
			want_fps = true
	gfx = GfxM.Gfx.new(self)
	var t0 := Time.get_ticks_msec()
	terrain = TerrainM.Terrain.new()
	var t1 := Time.get_ticks_msec()
	particles = ParticlesM.Particles.new()
	add_child(particles.mesh)
	level = LevelM.Level.new(terrain, particles)
	add_child(level.group)
	print("BUILD terrain %d ms, level %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
	print("colliders %d, children of level.group %d" % [level.colliders.items.size(), level.group.get_child_count()])
	var tris := 0
	var model_tris := 0
	var model_meshes := 0
	for k in level.group.get_children():
		if k is MeshInstance3D and k.mesh != null and k.mesh.get_surface_count() > 0 and k != terrain.mesh and k != terrain.water:
			tris += k.mesh.surface_get_array_len(0) / 3
			for kk in k.get_children():
				if kk is MeshInstance3D and kk.mesh != null and kk.mesh.get_surface_count() > 0:
					model_tris += kk.mesh.surface_get_array_len(0) / 3
					model_meshes += 1
					var bb: AABB = kk.mesh.get_aabb()
					print("  %s: %d triangles, z %.0f to %.0f" % [kk.name, kk.mesh.surface_get_array_len(0) / 3, bb.position.z, bb.end.z])
	print("triangles in plain meshes of the level (baked scenery, lamps, flames...): %d" % tris)
	print("triangles in the %d meshes of models under the baked scenery: %d" % [model_meshes, model_tris])
	_run.call_deferred()


func _h(x: float, z: float) -> float:
	return terrain.height(x, z)


## [name, camera x, camera height above its ground, camera z, target x, target height above its ground, target z]
func _views() -> Array:
	var bz: float = level.bridge_z
	return [
		["stable", -4.2, 3.0, 5.5, -10.0, 1.9, -5.0],
		["stable_side", -15.5, 2.2, 4.5, -10.0, 1.8, -5.0],
		["yard_trough", 5.0, 1.7, 9.5, 7.5, 0.5, 6.0],
		["yard_bales", 6.0, 1.9, 0.5, 10.2, 0.6, -2.2],
		["yard_barrels", -1.0, 1.6, -6.0, -3.1, 0.5, -9.3],
		["yard_block", -3.0, 1.5, 0.0, -4.6, 0.3, -2.4],
		["lantern", 1.5, 2.2, 17.5, 3.4, 1.8, 20.5],
		["gate", 2.6, 1.8, 17.5, 0.0, 0.8, 22.0],
		["gate_close", -0.8, 1.4, 19.6, -1.6, 0.7, 22.0],
		["signpost", 2.4, 1.9, 36.2, 3.6, 1.6, 33.0],
		["farmhouse", -14.0, 3.2, 76.0, -26.0, 2.2, 82.0],
		["farmhouse_side", -19.5, 2.4, 93.5, -26.0, 2.2, 82.0],
		["shed", -13.0, 1.9, 72.0, -17.0, 1.0, 68.0],
		["farm_cart", -9.0, 2.0, 86.0, -12.5, 0.9, 89.0],
		["farm_bales", -11.2, 1.5, 71.0, -13.8, 0.3, 73.4],
		["washing", -16.0, 2.0, 91.5, -19.0, 1.3, 88.0],
		["shrine", 6.6, 2.0, 114.5, 8.5, 1.7, 110.0],
		["windmill", 22.0, 4.0, 139.0, 39.0, 5.0, 150.0],
		["windmill_front", 24.0, 2.2, 150.0, 40.0, 5.0, 150.0],
		["windmill_door", 32.0, 2.0, 146.5, 37.5, 1.8, 150.0],
		["windmill_up", 35.0, 1.2, 143.0, 38.5, 7.0, 150.0],
		["windmill_back", 52.0, 5.0, 160.0, 40.0, 4.5, 150.0],
		["stump", -6.5, 1.3, 234.0, -9.0, 0.3, 236.0],
		["meadow_bale", 7.0, 1.6, 216.5, 9.5, 0.6, 219.0],
		["bridge_side", -10.0, 3.2, bz - 9.0, 0.0, 1.2, bz - 1.0],
		["bridge_far", -16.0, 5.0, bz - 3.0, 0.0, 1.2, bz],
		["bridge_deck", 0.3, 3.9, bz - 9.5, 0.0, 1.6, bz],
		["bridge_gap", 1.2, 3.6, bz - 4.6, -0.3, 1.2, bz - 0.6],
		["bridge_under", 6.5, 0.5, bz - 7.5, 0.0, 0.6, bz + 2.0],
		["bridge_end", 3.4, 2.4, bz - 15.5, 0.0, 1.6, bz - 8.0],
		["rowboat", -8.2, 2.2, bz - 11.0, -11.0, 0.2, bz - 7.6],
		["camp", 0.5, 3.0, 381.0, 8.0, 0.8, 388.0],
		["campfire", 3.2, 1.3, 383.6, 5.5, 0.3, 386.0],
		["tent", 7.5, 1.8, 378.5, 11.5, 1.0, 381.0],
		["tent2", 8.2, 1.8, 387.6, 12.0, 1.0, 390.5],
		["loot", 6.6, 1.5, 391.0, 8.6, 0.4, 393.4],
		["barricade", -3.0, 2.0, 392.5, -4.2, 0.9, 398.0],
		["shrine_last", 11.4, 2.0, 428.0, 13.5, 1.7, 432.0],
		["villagegate", 10.0, 3.4, 452.0, 10.0, 4.6, 470.0],
		["tower", 9.0, 1.8, 462.5, 15.5, 6.0, 470.0],
		["wall", -3.0, 2.5, 460.0, -14.0, 4.0, 470.0],
		["gate_inside", 10.0, 2.6, 481.0, 10.0, 5.0, 470.0],
		["house_a", 0.5, 2.6, 487.5, -9.0, 2.4, 487.0],
		["house_b", 0.0, 2.8, 500.0, -11.0, 2.8, 503.0],
		["house_c", 1.5, 2.6, 512.5, -8.0, 2.2, 520.0],
		["house_d", 19.0, 2.6, 486.5, 29.0, 2.4, 487.0],
		["house_e", 20.0, 2.8, 505.5, 31.0, 2.8, 503.0],
		["house_f", 18.5, 2.6, 512.5, 28.0, 2.2, 520.0],
		["inn", 9.0, 2.8, 517.0, 10.0, 3.2, 530.0],
		["inn_side", 20.0, 3.0, 521.0, 10.0, 3.6, 530.0],
		["well", 12.6, 2.2, 508.0, 10.0, 1.4, 512.0],
		["stall_red", 5.0, 2.0, 495.5, 1.0, 1.3, 498.0],
		["stall_blue", 15.6, 2.0, 494.6, 20.0, 1.3, 497.0],
		["village_trough", 18.0, 1.6, 509.5, 21.0, 0.5, 512.0],
		["village_cart", 19.0, 2.0, 480.5, 23.0, 0.9, 483.0],
		["village_barrels", 1.2, 1.5, 479.0, -1.5, 0.5, 481.6],
		["street", 10.0, 4.5, 476.0, 10.0, 2.0, 505.0],
		["street_back", 10.0, 6.0, 525.0, 10.0, 2.0, 495.0],
		["village_high", -20.0, 22.0, 470.0, 10.0, 2.0, 505.0],
	]


func _step(look: Vector3) -> void:
	await get_tree().process_frame
	time += 1.0 / 60.0
	level.update(1.0 / 60.0, time)
	particles.update(1.0 / 60.0)
	gfx.update(1.0 / 60.0, time, look)


## Show or hide the meshes made of models (the regions under the baked scenery, the sails).
func _show_models(on: bool) -> void:
	for k in level.group.get_children():
		if k is MeshInstance3D and k != terrain.mesh and k != terrain.water:
			for kk in k.get_children():
				if kk is MeshInstance3D and String(kk.name).begins_with("Models"):
					kk.visible = on
	for kk in level.windmill_blades.get_children():
		kk.visible = on


func _run() -> void:
	var cam: Camera3D = gfx.camera
	for v: Array in _views():
		if not only_views.is_empty() and not (v[0] in only_views):
			continue
		var from := Vector3(v[1], _h(v[1], v[3]) + v[2], v[3])
		var to := Vector3(v[4], _h(v[4], v[6]) + v[5], v[6])
		if String(v[0]).begins_with("bridge") or v[0] == "rowboat":
			from.y = v[2]
			to.y = v[5]
		cam.look_at_from_position(from, to)
		for k in 6:
			await _step(to)
		await RenderingServer.frame_post_draw
		var line := "view %s: draw calls %d, primitives %d" % [v[0],
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)]
		# What the models cost here: the same frame with their meshes hidden.
		_show_models(false)
		for k in 3:
			await _step(to)
		await RenderingServer.frame_post_draw
		line += " (without the models: %d, %d)" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)]
		_show_models(true)
		for k in 3:
			await _step(to)
		await RenderingServer.frame_post_draw
		if shot_prefix != "":
			var img := get_viewport().get_texture().get_image()
			line += "  saved err=%d" % img.save_png("%s_%s.png" % [shot_prefix, v[0]])
		print(line)

	if want_fps:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		for v: Array in [["start", 0.0, 3.4, -5.5, 0.0, 1.0, 12.0], ["windmill", 22.0, 4.0, 139.0, 39.0, 5.0, 150.0], ["street", 10.0, 4.5, 476.0, 10.0, 2.0, 505.0]]:
			var from := Vector3(v[1], _h(v[1], v[3]) + v[2], v[3])
			var to := Vector3(v[4], _h(v[4], v[6]) + v[5], v[6])
			cam.look_at_from_position(from, to)
			# Twice: as it is, and with the models hidden, to see what they cost.
			for shown: bool in [true, false, true, false]:
				_show_models(shown)
				for k in 60:
					await _step(to)
				var t0 := Time.get_ticks_usec()
				var n := 400
				for k in n:
					await _step(to)
				var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
				print("fps at %s%s: %.1f (%.2f ms per frame), draw calls %d, primitives %d" % [v[0], "" if shown else " without the models", 1000.0 / ms, ms,
					Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
			_show_models(true)
	print("PROPS VIEW done")
	get_tree().quit()
