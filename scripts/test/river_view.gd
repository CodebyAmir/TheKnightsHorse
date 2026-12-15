# River viewer: builds the real terrain and level, then photographs the river from a fixed
# list of viewpoints (some with the horse standing, wading or swimming in it), so the water
# can be compared before and after a change. It does not use the player, camera or game scripts.
#
#   godot --path . --windowed --resolution 1600x900 --position 3000,100 res://test/river_view.tscn -- --ephemeral --windowed --shot=D:/TheKnightsHorse/shots/river/after
#
# Options (after --):
#   --shot=<prefix>   save <prefix>_<view>.png for every viewpoint
#   --views=a,b,c     only these viewpoints
#   --quality=low|medium|high
#   --reduce          with the "reduce motion" setting on
#   --pair            also save <prefix>_<view>_b.png half a second later (to judge motion)
#   --fps             time a few seconds from the busiest viewpoints (vsync off) and print milliseconds per frame
#   --nolevel         terrain and river only (no props, no people)
#   --cam=x,y,z,tx,ty,tz   one extra viewpoint called "custom"
extends Node3D

const TerrainM = preload("res://scripts/world/terrain.gd")
const ParticlesM = preload("res://scripts/gfx/particles.gd")
const GfxM = preload("res://scripts/gfx/renderer.gd")

const WL: float = TerrainM.WATER_LEVEL
const DT := 1.0 / 60.0

var shot_prefix := ""
var only_views: Array = []
var want_pair := false
var want_fps := false
var no_level := false
var custom_cam: Array = []
var wdebug := 0
var started := false
var terrain
var level = null
var river = null
var particles
var gfx
var horse = null
var horse_drive = null
var time := 0.0
# The pretend horse: where it is and what it is doing.
var hx := 0.0
var hz := 0.0
var hyaw := 0.0
var hspeed := 0.0
var horse_on := false
var was_wet := 0.0


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
		elif a.begins_with("--views="):
			only_views = Array(a.substr(8).split(","))
		elif a.begins_with("--quality="):
			Settings.values.quality = a.substr(10)
		elif a.begins_with("--wdebug="):
			wdebug = int(a.substr(9))
		elif a == "--reduce":
			Settings.values.reduce_motion = true
		elif a == "--pair":
			want_pair = true
		elif a == "--fps":
			want_fps = true
		elif a == "--nolevel":
			no_level = true
		elif a.begins_with("--cam="):
			for s in a.substr(6).split(","):
				custom_cam.append(float(s))
	gfx = GfxM.Gfx.new(self)
	var t0 := Time.get_ticks_msec()
	terrain = TerrainM.Terrain.new()
	var t1 := Time.get_ticks_msec()
	particles = ParticlesM.Particles.new()
	add_child(particles.mesh)
	var level_script = null if no_level else load("res://scripts/world/level1.gd")
	if level_script != null:
		level = level_script.Level.new(terrain, particles)
		add_child(level.group)
		river = level.get("river")
	else:
		add_child(terrain.mesh)
		add_child(terrain.water)
	if river == null and ResourceLoader.exists("res://scripts/world/river.gd"):
		var river_script = load("res://scripts/world/river.gd")
		if river_script != null:
			river = river_script.River.new(terrain, particles)
			add_child(river.group)
	print("BUILD terrain %d ms, level+river %d ms, level %s, river %s" % [t1 - t0, Time.get_ticks_msec() - t1, level != null, river != null])
	# The current, mid-stream and near a bank, at a few places along the river.
	for x: float in [-26.0, -10.0, 0.0, 8.0, 22.0, 34.0, 46.0, 60.0, 100.0]:
		var mid := TerrainM.river_flow(x, TerrainM.river_z(x))
		var side := TerrainM.river_flow(x, TerrainM.river_z(x) + 5.5)
		var out := TerrainM.river_flow(x, TerrainM.river_z(x) + 12.0)
		print("  FLOW x %6.1f  mid (%.2f, %.2f) = %.2f m/s   5.5 m off (%.2f, %.2f) = %.2f   12 m off %.2f   depth mid %.2f" % [
			x, mid.x, mid.y, mid.length(), side.x, side.y, side.length(), out.length(), terrain.water_depth(x, TerrainM.river_z(x))])
	if wdebug != 0:
		terrain._water_mat.set_shader_parameter("debug_view", wdebug)
	print("adapter: ", RenderingServer.get_video_adapter_name(), "  quality: ", Settings.values.quality)
	var horse_script = load("res://scripts/actors/horse.gd")
	if horse_script != null:
		horse = horse_script.Horse.new()
		horse_drive = horse_script.HorseDrive.new()
		horse.root.visible = false
		add_child(horse.root)
	_run.call_deferred()


## If something failed while the scene was being built, do not sit there for ever.
func _process(_dt: float) -> void:
	if not started and Time.get_ticks_msec() > 40000:
		print("RIVER VIEW gave up: the scene did not start")
		get_tree().quit(1)


func _h(x: float, z: float) -> float:
	return terrain.height(x, z)


func _rz(x: float) -> float:
	return TerrainM.river_z(x)


## One simulated sixtieth of a second (no picture is waited for).
func _sim() -> void:
	time += DT
	if horse_on:
		hx += sin(hyaw) * hspeed * DT
		hz += cos(hyaw) * hspeed * DT
		var depth := maxf(0.0, WL - _h(hx, hz))
		var swim := depth > 1.25
		var y := (WL - 1.2) if swim else _h(hx, hz)
		if horse != null:
			horse.root.position = Vector3(hx, y, hz)
			horse.root.rotation.y = hyaw
			horse_drive.speed = hspeed
			horse_drive.grounded = true
			horse_drive.water = depth
			horse.update(DT, horse_drive)
		if river != null:
			if depth > 0.05:
				river.wade(hx, hz, hspeed, depth, hyaw)
				was_wet = 3.0
			elif was_wet > 0.0:
				was_wet -= DT
				river.drip(hx, y + 1.2, hz, was_wet / 3.0)
	if level != null:
		level.update(DT, time)
	else:
		terrain.update(time)
	if river != null:
		river.update(DT, time)
	particles.update(DT)
	gfx.update(DT, time, Vector3.ZERO)


func _put_horse(x: float, z: float, yaw: float, speed: float) -> void:
	horse_on = true
	hx = x
	hz = z
	hyaw = yaw
	hspeed = speed
	if horse != null:
		horse.root.visible = true


func _no_horse() -> void:
	horse_on = false
	if horse != null:
		horse.root.visible = false


## [name, camera (x, y, z), target (x, y, z), setup (Callable or null), seconds to simulate first]
## Heights are absolute. Looking along +Z, +X is on the LEFT; the river runs along X.
func _views() -> Array:
	var bz := _rz(0.0)
	var fz := _rz(46.0)
	var v := [
		["approach", Vector3(0.9, _h(0.9, 281) + 3.2, 281), Vector3(0, 1.4, bz - 2), null, 2.0],
		["bridge_down", Vector3(0.6, 4.3, bz - 5.0), Vector3(15, WL, bz + 4), null, 2.0],
		["bridge_up", Vector3(-0.6, 4.3, bz - 5.0), Vector3(-16, WL, bz - 4), null, 2.0],
		["ford", Vector3(37.5, _h(37.5, fz - 13) + 2.6, fz - 13), Vector3(47, WL, fz), null, 2.0],
		["ford_close", Vector3(43.0, WL + 1.5, fz - 7.5), Vector3(46.5, WL - 0.1, fz - 1.0), null, 2.0],
		["waterline", Vector3(31, WL + 0.35, _rz(31) - 4.5), Vector3(8, WL + 0.2, _rz(8) + 1.0), null, 2.0],
		["pool", Vector3(-17, _h(-17, _rz(-17) - 11) + 3.0, _rz(-17) - 11), Vector3(-28, WL, _rz(-28) + 1.0), null, 2.0],
		["pool_close", Vector3(-22, WL + 1.3, _rz(-22) - 6.5), Vector3(-27, WL, _rz(-27) - 1.0), null, 2.0],
		["rapids", Vector3(11, _h(11, _rz(11) - 11) + 3.0, _rz(11) - 11), Vector3(23, WL, _rz(23)), null, 2.0],
		["rapids_close", Vector3(17, WL + 1.4, _rz(17) - 7.0), Vector3(23, WL, _rz(23) + 0.5), null, 2.0],
		["shore", Vector3(-6.5, WL + 1.5, bz - 10.5), Vector3(-9, WL, bz - 6.5), null, 2.0],
		["sunward", Vector3(22, WL + 2.4, _rz(22) + 10.5), Vector3(4, WL, _rz(4) - 2), null, 2.0],
		["far_high", Vector3(64, 40, 250), Vector3(8, 0, 306), null, 2.0],
		["far_along", Vector3(-95, _h(-95, _rz(-95) - 13) + 5.0, _rz(-95) - 13), Vector3(-10, WL, _rz(-10)), null, 2.0],
		["top", Vector3(22, 30, _rz(22)), Vector3(22, WL, _rz(22) + 0.01), null, 2.0],
		["top_ford", Vector3(46, 22, fz), Vector3(46, WL, fz + 0.01), null, 2.0],
		["horse_stand", Vector3(42.5, WL + 1.9, fz - 6.0), Vector3(46, WL + 0.5, fz - 1.0), func(): _put_horse(46.3, fz - 1.0, 0.5, 0.0), 3.0],
		["horse_wade", Vector3(41.0, WL + 2.3, fz - 0.5), Vector3(46, WL + 0.4, fz + 2.5), func(): _put_horse(45.5, fz - 6.5, 0.12, 3.0), 2.6],
		["horse_wade_behind", Vector3(45.2, WL + 2.6, fz - 4.5), Vector3(46.2, WL + 0.6, fz + 2.5), func(): _put_horse(45.5, fz - 6.5, 0.12, 3.0), 2.6],
		["horse_wade_top", Vector3(46, 11, fz), Vector3(46, WL, fz + 0.01), func(): _put_horse(45.5, fz - 6.5, 0.12, 3.0), 2.4],
		["horse_swim", Vector3(-8.5, WL + 2.6, bz - 6.5), Vector3(-13.5, WL + 0.2, bz - 0.5), func(): _put_horse(-21.0, _rz(-21.0) + 1.5, 1.3, 2.2), 3.2],
		["horse_swim_top", Vector3(-14, 13, bz), Vector3(-14, WL, bz + 0.01), func(): _put_horse(-21.0, _rz(-21.0) + 1.5, 1.3, 2.2), 3.2],
		["horse_exit", Vector3(49.5, WL + 2.2, fz + 13.5), Vector3(46.8, WL + 0.6, fz + 8.0), func(): _put_horse(46.0, fz + 1.0, 0.1, 3.0), 2.9],
		["splash", Vector3(-22, WL + 2.2, _rz(-26) - 8.5), Vector3(-26, WL + 0.5, _rz(-26)), func():
			_no_horse()
			if river != null:
				river.splash(-26.0, _rz(-26.0), 1.0)
			else:
				particles.splash(-26.0, WL, _rz(-26.0), 40), 0.5],
	]
	if custom_cam.size() == 6:
		v.append(["custom", Vector3(custom_cam[0], custom_cam[1], custom_cam[2]), Vector3(custom_cam[3], custom_cam[4], custom_cam[5]), null, 2.0])
	return v


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	print("  shot %s %s err=%d  draw calls %d, primitives %d" % [path, img.get_size(), img.save_png(path),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])


func _aim(cam: Camera3D, from: Vector3, to: Vector3) -> void:
	var up := Vector3.UP
	if absf(from.x - to.x) + absf(from.z - to.z) < 0.1:
		up = Vector3(0, 0, 1)  # straight down: +Z at the top of the picture, +X on the left
	cam.look_at_from_position(from, to, up)


func _run() -> void:
	var cam: Camera3D = gfx.camera
	started = true
	# Let the world settle (shaders compile, grass appears) before anything is judged.
	for k in 20:
		await get_tree().process_frame
		_sim()
	if shot_prefix != "":
		for v: Array in _views():
			if not only_views.is_empty() and not (v[0] in only_views):
				continue
			_no_horse()
			was_wet = 0.0
			if v[3] != null:
				(v[3] as Callable).call()
			_aim(cam, v[1], v[2])
			for k in int(float(v[4]) * 60.0):
				_sim()
			for k in 5:
				await get_tree().process_frame
				_sim()
			await _save("%s_%s.png" % [shot_prefix, v[0]])
			if want_pair:
				for k in 26:
					_sim()
				for k in 4:
					await get_tree().process_frame
					_sim()
				await _save("%s_%s_b.png" % [shot_prefix, v[0]])
	if want_fps:
		await _measure(cam)
	print("RIVER VIEW done")
	get_tree().quit()


func _measure(cam: Camera3D) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var all := _views()
	for name in ["approach", "bridge_down", "waterline", "rapids", "far_high", "horse_wade", "horse_swim"]:
		for v: Array in all:
			if v[0] != name:
				continue
			_no_horse()
			if v[3] != null:
				(v[3] as Callable).call()
			_aim(cam, v[1], v[2])
			for k in 60:
				await get_tree().process_frame
				_sim()
			var n := 400
			var gpu := 0.0
			var cpu := 0.0
			var t0 := Time.get_ticks_usec()
			for k in n:
				await get_tree().process_frame
				_sim()
				if horse_on and k % 150 == 149:
					(v[3] as Callable).call()  # walk the same stretch again
				gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
				cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
			print("  FPS %-12s %.3f ms/frame (%.0f fps)   gpu %.3f ms   render cpu %.3f ms   window %s" % [name, ms, 1000.0 / ms, gpu / n, cpu / n, get_viewport().get_visible_rect().size])
