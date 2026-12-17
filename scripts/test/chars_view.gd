# Characters viewer: photographs Pudding and Sir Osric from fixed viewpoints and at fixed
# moments of every animation, so the two can be compared before and after a change.
#
#   godot --path . --windowed --resolution 1600x900 res://test/chars_view.tscn -- --ephemeral --windowed --shot=D:/path/prefix
#
# Options (after --):
#   --shot=<prefix>  save <prefix>_<name>.png for every picture
#   --level          stand in the real level (its light, sky and ground) instead of the studio
#   --only=a,b,c     only the scenarios whose name starts with one of these
#   --fps            time a few seconds of the pair galloping on the spot (uncapped) and print it
#   --stats          print triangles, surfaces and build times of the two characters
extends Node3D

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const HorseM = preload("res://scripts/actors/horse.gd")
const KnightM = preload("res://scripts/actors/knight.gd")
const HumanoidM = preload("res://scripts/actors/humanoid.gd")

const DT := 1.0 / 60.0


class FlatTerrain:
	func height(_x: float, _z: float) -> float:
		return 0.0


var shot_prefix := ""
var in_level := false
var only: Array = []
var want_fps := false
var want_stats := false
var cam: Camera3D
var gfx = null
var level = null
var terrain = FlatTerrain.new()
var particles = null
var time := 0.0
## Where the pair stands, and which way it faces.
var origin := Vector3.ZERO
var yaw := 0.0

var horse
var knight
var reins
var drive
var world: Dictionary
var speed := 0.0


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
		elif a == "--level":
			in_level = true
		elif a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
		elif a == "--fps":
			want_fps = true
		elif a == "--stats":
			want_stats = true
	seed(20261217)
	if in_level:
		_level_scene()
	else:
		_studio_scene()
	_run.call_deferred()


# ------------------------------------------------------------------ the two sets

func _studio_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = B.col(0x9fc9ea)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = B.col(0xcfe6ff)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = B.col(0xfff1d6)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	sun.look_at_from_position(Vector3(-0.48, 0.78, -0.4) * 30.0, Vector3.ZERO)
	var fill := DirectionalLight3D.new()
	fill.light_color = B.col(0xbcd4ff)
	fill.light_energy = 0.3
	fill.light_specular = 0.0
	add_child(fill)
	fill.look_at_from_position(Vector3(0.6, 0.4, 0.7), Vector3.ZERO)
	cam = Camera3D.new()
	add_child(cam)
	cam.make_current()
	var g := B.GeoBuilder.new(7)
	g.box(60, 0.2, 60, 0x9aa37c, 0, -0.1, 0)
	# A 1 m stick 3.2 m ahead of the horse (+Z), for facing and scale.
	g.box(0.1, 1.0, 0.1, 0xc8553d, 0, 0.5, 3.2)
	add_child(g.mesh())


func _level_scene() -> void:
	var GfxM = load("res://scripts/gfx/renderer.gd")
	var TerrainM = load("res://scripts/world/terrain.gd")
	var LevelM = load("res://scripts/world/level1.gd")
	var ParticlesM = load("res://scripts/gfx/particles.gd")
	gfx = GfxM.Gfx.new(self)
	terrain = TerrainM.Terrain.new()
	particles = ParticlesM.Particles.new()
	add_child(particles.mesh)
	level = LevelM.Level.new(terrain, particles)
	add_child(level.group)
	cam = gfx.camera
	var s = level.start
	yaw = s.yaw
	origin = Vector3(s.x, terrain.height(s.x, s.z), s.z)


# ------------------------------------------------------------------ the pair

func _new_pair() -> void:
	if horse != null:
		_drop_pair()
	var t0 := Time.get_ticks_usec()
	horse = HorseM.Horse.new()
	var t1 := Time.get_ticks_usec()
	knight = KnightM.Knight.new()
	var t2 := Time.get_ticks_usec()
	reins = KnightM.Reins.new()
	if want_stats:
		print("BUILD horse %.1f ms, knight %.1f ms" % [(t1 - t0) / 1000.0, (t2 - t1) / 1000.0])
	add_child(horse.root)
	add_child(reins.line)
	horse.root.position = origin
	horse.root.rotation.y = yaw
	knight.seat_on(horse)
	drive = HorseM.HorseDrive.new()
	drive.grounded = true
	speed = 0.0
	world = {"scene": self, "terrain": terrain, "horse": horse, "horse_speed": func(): return speed}


func _drop_pair() -> void:
	if knight.root.get_parent() != null:
		knight.root.get_parent().remove_child(knight.root)
	knight.root.free()
	remove_child(horse.root)
	horse.root.free()
	remove_child(reins.line)
	reins.line.free()
	horse = null


func _tick(n := 1) -> void:
	for i in n:
		time += DT
		drive.speed = speed
		horse.update(DT, drive)
		knight.update(DT, world, absf(speed), M.clamp01((absf(speed) - 8.0) / 4.0))
		reins.update(horse, knight)


## A point given in the horse's own space (x = its left, z = ahead of it), in the world.
func _at(p: Vector3) -> Vector3:
	return origin + Basis(Vector3.UP, yaw) * p


const VIEWS := {
	"side": [Vector3(8.2, 1.7, 0.25), Vector3(0, 1.5, 0.25), 32.0],
	"side_r": [Vector3(-8.2, 1.7, 0.25), Vector3(0, 1.5, 0.25), 32.0],
	"front": [Vector3(0.0, 1.9, 8.8), Vector3(0, 1.5, 0), 32.0],
	"back": [Vector3(0.0, 2.2, -8.8), Vector3(0, 1.5, 0), 32.0],
	"threeq": [Vector3(5.4, 2.8, 6.4), Vector3(0, 1.5, 0.2), 32.0],
	"threeq_back": [Vector3(-4.8, 3.0, -6.6), Vector3(0, 1.5, 0.1), 32.0],
	"head": [Vector3(1.7, 2.15, 3.1), Vector3(0, 1.95, 1.4), 30.0],
	"head_front": [Vector3(-0.5, 1.9, 3.6), Vector3(0, 1.95, 1.4), 30.0],
	"knight": [Vector3(1.9, 2.9, 2.3), Vector3(0, 2.45, 0.0), 30.0],
	"knight_back": [Vector3(-1.6, 3.1, -2.6), Vector3(0, 2.35, 0.0), 30.0],
	"legs": [Vector3(4.0, 0.9, 1.6), Vector3(0, 0.6, 0.0), 30.0],
	"wide": [Vector3(9.5, 2.0, 0.6), Vector3(0, 1.6, 0.4), 36.0],
	"low": [Vector3(-4.2, 1.5, 7.5), Vector3(0.3, 2.1, 0), 40.0],
	"foot": [Vector3(4.6, 1.5, 2.2), Vector3(0, 0.95, 0.0), 30.0],
}


func _snap(name_: String, view: String, focus := Vector3.ZERO) -> void:
	if view == "game":
		# The game's own camera at rest: 8.5 m behind and above, fov 62.
		var target := _at(focus) + Vector3(0, 2.15, 0)
		var arm := Vector3(-sin(yaw) * cos(0.3), sin(0.3), -cos(yaw) * cos(0.3))
		cam.fov = 62.0
		cam.look_at_from_position(target + arm * 8.5, target)
	elif view == "game_far":
		var target := _at(focus) + Vector3(0, 2.15, 0)
		var arm := Vector3(-sin(yaw + 0.5) * cos(0.45), sin(0.45), -cos(yaw + 0.5) * cos(0.45))
		cam.fov = 62.0
		cam.look_at_from_position(target + arm * 18.0, target)
	else:
		var v: Array = VIEWS[view]
		cam.fov = v[2]
		cam.look_at_from_position(_at(v[0] + focus), _at(v[1] + focus))
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if shot_prefix != "":
		var img := get_viewport().get_texture().get_image()
		var path := "%s_%s.png" % [shot_prefix, name_]
		print("shot %s err=%d" % [path, img.save_png(path)])


func _want(name_: String) -> bool:
	if only.is_empty():
		return true
	for o: String in only:
		if name_.begins_with(o):
			return true
	return false


# ------------------------------------------------------------------ the pictures

func _run() -> void:
	# Let the window settle.
	for i in 4:
		await get_tree().process_frame

	if _want("stand"):
		_new_pair()
		_tick(40)
		for v in ["side", "side_r", "front", "back", "threeq", "threeq_back", "head", "head_front", "knight", "knight_back", "legs", "game", "game_far", "low"]:
			await _snap("stand_" + v, v)

	# Gaits: [name, speed, frames to run before each picture]
	for g in [["walk", 2.4, [97, 110, 124]], ["trot", 6.6, [100, 109]], ["gallop", 13.6, [100, 106, 112, 118]]]:
		if not _want(g[0]):
			continue
		_new_pair()
		speed = g[1]
		var done := 0
		var k := 0
		for f: int in g[2]:
			_tick(f - done)
			done = f
			await _snap("%s_%d" % [g[0], k], "side")
			if k == 0:
				await _snap("%s_threeq" % g[0], "threeq")
				await _snap("%s_game" % g[0], "game")
			k += 1

	if _want("turn"):
		_new_pair()
		speed = 9.0
		drive.turn = 2.4
		_tick(90)
		await _snap("turn_back", "threeq_back")
		await _snap("turn_game", "game")

	if _want("jump"):
		_new_pair()
		speed = 10.0
		_tick(60)
		drive.grounded = false
		drive.vy = 7.4
		var k := 0
		var y0: float = horse.root.position.y
		for f in 60:
			_tick()
			drive.vy -= 17.0 * DT
			horse.root.position.y += drive.vy * DT
			if horse.root.position.y <= y0 and drive.vy < 0.0:
				break
			if f == 6 or f == 24 or f == 44:
				await _snap("jump_%d" % k, "side", Vector3(0, horse.root.position.y - y0, 0))
				k += 1
		horse.root.position.y = y0
		drive.grounded = true
		drive.vy = 0.0
		_tick(3)
		await _snap("jump_land", "side")

	# Actions: [name, frames after play() for each picture]
	for a in [["kick", [6, 14, 20]], ["strike", [12, 22, 30]], ["buck", [8, 14, 30]], ["whinny", [20, 40]], ["shake", [20, 28]],
			["hit", [6]], ["nod", [16]], ["refuse", [20]], ["paw", [30, 42]], ["snort", [14]]]:
		if not _want(a[0]):
			continue
		_new_pair()
		_tick(30)
		horse.play(a[0])
		var done := 0
		var k := 0
		for f: int in a[1]:
			_tick(f - done)
			done = f
			await _snap("%s_%d" % [a[0], k], "side", Vector3(0, 0.35 if a[0] == "strike" else 0.0, 0))
			if k == 1 and a[0] in ["strike", "kick", "whinny"]:
				await _snap("%s_threeq" % a[0], "threeq", Vector3(0, 0.35 if a[0] == "strike" else 0.0, 0))
			k += 1

	if _want("rear"):
		_new_pair()
		drive.rearing = true
		_tick(70)
		await _snap("rear_0", "side", Vector3(0, 0.5, 0))
		await _snap("rear_threeq", "threeq", Vector3(0, 0.5, 0))

	if _want("eat"):
		_new_pair()
		drive.eating = true
		_tick(90)
		await _snap("eat_0", "side")
		await _snap("eat_threeq", "threeq")
		_tick(17)
		await _snap("drink_0", "front")
		await _snap("drink_head", "legs", Vector3(0, 0, 1.2))

	if _want("swim"):
		_new_pair()
		drive.water = 1.6
		speed = 2.2
		_tick(80)
		await _snap("swim_0", "side")
		_tick(18)
		await _snap("swim_1", "threeq")

	if _want("glance"):
		_new_pair()
		_tick(20)
		horse.glance_at(_at(Vector3(-5, 2.5, -4)), 3.0)
		_tick(60)
		await _snap("glance_0", "threeq_back")
		drive.annoyed = 1.0
		_tick(60)
		await _snap("glance_annoyed", "head")
		drive.annoyed = 0.0
		drive.alert = 1.0
		drive.tired = 1.0
		_tick(60)
		await _snap("alert_tired", "head_front")

	# The knight's ways of riding.
	for m in ["idle", "scan", "point", "cheer", "swing", "scold", "flinch", "pat", "sulk"]:
		if not _want("ride_" + m) and not _want("ride"):
			continue
		_new_pair()
		knight.set_mode(m)
		knight.aim = 0.9 if m == "point" else 0.0
		knight.talking = 1.0 if m in ["scold", "cheer"] else 0.0
		_tick(75)
		await _snap("ride_%s" % m, "knight")
		if m in ["point", "cheer", "idle"]:
			await _snap("ride_%s_back" % m, "knight_back")
			await _snap("ride_%s_side" % m, "side")
	if _want("ride_gallop"):
		_new_pair()
		speed = 12.5
		knight.set_mode("point")
		_tick(131)
		await _snap("ride_gallop_side", "side")
		await _snap("ride_gallop_game", "game")
		await _snap("ride_gallop_back", "threeq_back")

	# Armour coming off.
	if _want("armor"):
		for n in [3, 1, 0]:
			_new_pair()
			knight.set_armor(n, 5)
			_tick(40)
			await _snap("armor_%d" % n, "knight")
			await _snap("armor_%d_back" % n, "knight_back")

	# Off the horse: thrown, dazed, walking back, mounting.
	if _want("foot"):
		_new_pair()
		_tick(20)
		knight.throw_off(world, 4.0, 7.2, 0.6)
		_tick(14)
		await _snap("foot_thrown_0", "wide")
		_tick(14)
		await _snap("foot_thrown_1", "wide")
		var guard_n := 0
		while knight.state != "dazed" and guard_n < 600:
			_tick()
			guard_n += 1
		_tick(50)
		var kp: Vector3 = knight.root.position
		var local := Basis(Vector3.UP, -yaw) * (kp - origin)
		await _snap("foot_dazed", "foot", Vector3(local.x, 0, local.z))
		await _snap("foot_dazed_wide", "wide")
		guard_n = 0
		while knight.state != "returning" and guard_n < 600:
			_tick()
			guard_n += 1
		_tick(12)
		kp = knight.root.position
		local = Basis(Vector3.UP, -yaw) * (kp - origin)
		await _snap("foot_walk_0", "foot", Vector3(local.x, 0, local.z))
		_tick(9)
		kp = knight.root.position
		local = Basis(Vector3.UP, -yaw) * (kp - origin)
		await _snap("foot_walk_1", "foot", Vector3(local.x, 0, local.z))
		guard_n = 0
		while knight.state != "mounting" and guard_n < 900:
			_tick()
			guard_n += 1
		_tick(16)
		await _snap("foot_mount", "wide")
		# Standing on his own feet, for a look at the whole man.
		_new_pair()
		knight.throw_off(world, 0.0, 0.0, 0.0)
		knight.state = "none"
		knight.root.position = _at(Vector3(2.2, 0, 1.0))
		knight.root.rotation.y = yaw + 0.5
		for i in 40:
			HumanoidM.pose_stand(knight.h.target, i * DT)
			knight.h.target.turn = 0.0
			knight.update(DT, world, 0.0, 0.0)
		await _snap("foot_stand_front", "foot", Vector3(2.2, 0, 1.0))
		knight.root.rotation.y = yaw + 2.6
		knight.update(DT, world, 0.0, 0.0)
		await _snap("foot_stand_back", "foot", Vector3(2.2, 0, 1.0))
		for i in 60:
			HumanoidM.pose_cheer(knight.h.target, i * DT)
			knight.update(DT, world, 0.0, 0.0)
		knight.root.rotation.y = yaw + 0.9
		await _snap("foot_cheer", "foot", Vector3(2.2, 0, 1.0))

	if want_stats:
		_new_pair()
		_tick(5)
		_stats()
	if want_fps:
		await _fps()
	print("CHARS VIEW done")
	get_tree().quit()


func _count(n: Node, acc: Dictionary) -> void:
	if n is MeshInstance3D and n.mesh != null and n.visible:
		acc.meshes += 1
		for s in n.mesh.get_surface_count():
			acc.surfaces += 1
			var arr: Array = n.mesh.surface_get_arrays(s)
			if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null and (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
				acc.tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			elif arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] != null:
				acc.tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	for c in n.get_children():
		_count(c, acc)


func _stats() -> void:
	var a := {"meshes": 0, "surfaces": 0, "tris": 0}
	_count(horse.root, a)
	var kn := {"meshes": 0, "surfaces": 0, "tris": 0}
	_count(knight.root, kn)
	# The knight sits under the horse's root, so the horse's count includes him.
	print("STATS horse: %d meshes, %d surfaces, %d triangles" % [a.meshes - kn.meshes, a.surfaces - kn.surfaces, a.tris - kn.tris])
	print("STATS knight: %d meshes, %d surfaces, %d triangles" % [kn.meshes, kn.surfaces, kn.tris])
	print("STATS together: %d meshes, %d surfaces (draw calls per pass), %d triangles" % [a.meshes, a.surfaces, a.tris])
	# Build time, averaged.
	var t0 := Time.get_ticks_usec()
	var hs := []
	for i in 5:
		hs.append(HorseM.Horse.new())
	var t1 := Time.get_ticks_usec()
	var ks := []
	for i in 5:
		ks.append(KnightM.Knight.new())
	var t2 := Time.get_ticks_usec()
	print("STATS build (average of 5, after the first): horse %.1f ms, knight %.1f ms" % [(t1 - t0) / 5000.0, (t2 - t1) / 5000.0])
	for h in hs:
		h.root.free()
	for k in ks:
		k.root.free()


func _fps() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_new_pair()
	speed = 12.5
	for shown: bool in [true, false, true, false]:
		horse.root.visible = shown
		reins.line.visible = shown
		var target := _at(Vector3.ZERO) + Vector3(0, 2.15, 0)
		var arm := Vector3(-sin(yaw) * cos(0.3), sin(0.3), -cos(yaw) * cos(0.3))
		cam.fov = 62.0
		cam.look_at_from_position(target + arm * 8.5, target)
		for k in 60:
			await get_tree().process_frame
			_tick()
		var t0 := Time.get_ticks_usec()
		var upd := 0
		var n := 600
		for k in n:
			await get_tree().process_frame
			var u0 := Time.get_ticks_usec()
			_tick()
			upd += Time.get_ticks_usec() - u0
			if not shown:
				reins.line.visible = false
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
		print("FPS %s: %.1f (%.3f ms per frame; animating the pair takes %.3f ms of it), draw calls %d, primitives %d" % [
			"with the pair" if shown else "without the pair", 1000.0 / ms, ms, upd / 1000.0 / n,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	horse.root.visible = true
