# Horse test.
#   1. Parity: replays the scripted scenarios in res://test/horse_ref.json and compares joint
#      positions with what the ORIGINAL TypeScript horse produced for the same input
#      (the file is written by a small Node driver that runs src/actors/horse.ts).
#   2. Soak: every gait, a jump arc and every action for a few hundred frames each, with
#      the random idle behaviour running, checking nothing blows up.
#   3. With --shot=<path prefix> (windowed run): screenshots of the horse from several
#      angles and in several poses, saved as <prefix>_<name>.png.
extends Node3D

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const HorseM = preload("res://scripts/actors/horse.gd")

const DT := 1.0 / 60.0
const ACTIONS := ["kick", "buck", "whinny", "shake", "hit", "nod", "refuse", "paw", "snort"]

var shot_prefix := ""
var failures := 0
var step_count := 0
var step_power := 0.0
var cam: Camera3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)

	_parity()
	_soak()
	if shot_prefix != "":
		await _shots()
	print("HORSE TEST %s (failures: %d)" % ["PASSED" if failures == 0 else "FAILED", failures])
	get_tree().quit()


func _fail(msg: String) -> void:
	failures += 1
	print("FAIL: ", msg)


func _on_step(_leg: int, power: float) -> void:
	step_count += 1
	step_power += power


func _new_horse(pos := Vector3.ZERO, yaw := 0.0):
	var h = HorseM.Horse.new()
	add_child(h.root)
	h.root.position = pos
	h.root.rotation.y = yaw
	step_count = 0
	step_power = 0.0
	h.on_step = _on_step
	return h


func _drop(h) -> void:
	remove_child(h.root)
	h.root.free()


func _drive():
	var d = HorseM.HorseDrive.new()
	d.grounded = true
	return d


# ------------------------------------------------------------------ parity with the original

func _pt(a: Array, n: Node3D, v := Vector3.ZERO) -> void:
	var p := n.to_global(v)
	a.append_array([p.x, p.y, p.z])


func _dump(h) -> Array:
	var a := []
	for i in 4:
		_pt(a, h.legs[i].hoof)
	_pt(a, h.mouth)
	_pt(a, h.bit_l)
	_pt(a, h.bit_r)
	_pt(a, h.rider_mount)
	_pt(a, h.rider_mount, Vector3(0, 1, 0))
	_pt(a, h.tail[3], Vector3(0, -0.29, 0.03))
	_pt(a, h.ear_l, Vector3(0, 0.19, 0))
	_pt(a, h.ear_r, Vector3(0, 0.19, 0))
	_pt(a, h.stirrups[0], Vector3(0, -0.56, 0))
	_pt(a, h.mane[0], Vector3(0, -0.03, 0.08))
	_pt(a, h.mane[4], Vector3(0.04, -0.07, 0))
	_pt(a, h.jaw, Vector3(0, 0.38, 0.02))
	_pt(a, h.lid_l)
	_pt(a, h.legs[1].knee)
	_pt(a, h.legs[2].fet)
	a.append_array([h.nostril_l.scale.x, h.barrel.scale.x, h.barrel.scale.y, h.phase, step_count, step_power])
	return a


func _parity() -> void:
	var path := "res://test/horse_ref.json"
	if not FileAccess.file_exists(path):
		_fail("missing " + path)
		return
	var ref = JSON.parse_string(FileAccess.get_file_as_string(path))
	var worst_all := 0.0
	var dumps_total := 0
	for sc in ref:
		var h = _new_horse(Vector3(3, 0.5, -2), 0.7)
		var d = _drive()
		var got := []
		var frame := 0
		for st in sc.steps:
			var dr: Dictionary = st.get("drive", {})
			for k in dr:
				var v = dr[k]
				d.set(k, Vector3(v[0], v[1], v[2]) if typeof(v) == TYPE_ARRAY else v)
			if st.has("play"):
				h.play(st.play)
			if st.has("glance"):
				var g: Array = st.glance
				h.glance_at(Vector3(g[0], g[1], g[2]), g[3])
			for i in int(st.n):
				h.update(DT, d)
				if st.has("vy_rate"):
					d.vy += st.vy_rate * DT
				if frame % 10 == 9:
					got.append(_dump(h))
				frame += 1
		got.append(_dump(h))
		var want: Array = sc.dumps
		var worst := 0.0
		var worst_at := ""
		if got.size() != want.size():
			_fail("%s: %d dumps, want %d" % [sc.name, got.size(), want.size()])
		else:
			for i in got.size():
				for j in got[i].size():
					var e := absf(float(got[i][j]) - float(want[i][j]))
					if e > worst:
						worst = e
						worst_at = "dump %d value %d (got %.5f want %.5f)" % [i, j, got[i][j], want[i][j]]
			dumps_total += got.size()
		print("parity %-16s max diff %.6f  %s" % [sc.name, worst, worst_at])
		if worst > 0.002:
			_fail("%s differs from the original by %.5f at %s" % [sc.name, worst, worst_at])
		worst_all = maxf(worst_all, worst)
		_drop(h)
	print("parity: %d scenarios, %d dumps of 63 numbers, worst difference %.6f" % [ref.size(), dumps_total, worst_all])


# ------------------------------------------------------------------ soak

func _check_finite(n: Node, where: String) -> bool:
	if n is Node3D:
		var t: Transform3D = n.global_transform
		if not (t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()):
			_fail("non-finite transform on %s during %s" % [n.get_path(), where])
			return false
		if absf(t.basis.determinant()) < 0.0000001:
			_fail("zero scale on %s during %s" % [n.get_path(), where])
			return false
	for c in n.get_children():
		if not _check_finite(c, where):
			return false
	return true


## Run `frames` updates; returns [lowest hoof y, highest hoof y, lowest body y, highest body y].
func _run(h, d, frames: int, where: String) -> Array:
	var lo := INF
	var hi := -INF
	var blo := INF
	var bhi := -INF
	for f in frames:
		h.update(DT, d)
		for i in 4:
			var y: float = h.hoof_world(i).y
			lo = minf(lo, y)
			hi = maxf(hi, y)
		blo = minf(blo, h.body.position.y)
		bhi = maxf(bhi, h.body.position.y)
	_check_finite(h.root, where)
	return [lo, hi, blo, bhi]


func _soak() -> void:
	# Standing still, straight after construction: the feet are on the ground.
	var h = _new_horse()
	var d = _drive()
	h.update(DT, d)
	for i in 4:
		var p: Vector3 = h.hoof_world(i)
		print("standing hoof %d: (%.3f, %.3f, %.3f)" % [i, p.x, p.y, p.z])
		if absf(p.y) > 0.03:
			_fail("hoof %d is not on the ground when standing (y=%.3f)" % [i, p.y])
	var mw: Vector3 = h.mouth_world()
	print("mouth (%.3f, %.3f, %.3f)  rider_mount %s  bit_l %s  bit_r %s" % [mw.x, mw.y, mw.z, h.rider_mount.global_position, h.bit_l.global_position, h.bit_r.global_position])
	if mw.z < 1.2 or mw.y < 1.4:
		_fail("mouth is not out in front of the horse (+Z)")
	if h.busy() or h.current_action() != null:
		_fail("fresh horse should not be busy")

	# Long idle: resting leg, ear flicks, blinks and tail swishes all get their turn.
	var r := _run(h, d, 1800, "idle")
	print("idle 30 s: hoof y %.3f..%.3f  body y %.3f..%.3f  steps %d" % [r[0], r[1], r[2], r[3], step_count])
	if step_count != 0:
		_fail("footsteps while standing still")

	for g in [["walk", 2.4], ["trot", 6.6], ["gallop", 13.6], ["back", -1.7]]:
		d.speed = g[1]
		step_count = 0
		r = _run(h, d, 400, g[0])
		print("%-7s 400 frames: hoof y %.3f..%.3f  body y %.3f..%.3f  steps %d  weights walk %.2f trot %.2f gallop %.2f" % [g[0], r[0], r[1], r[2], r[3], step_count, h.w_walk, h.w_trot, h.w_gallop])
		if step_count < 8:
			_fail("no footsteps reported in " + g[0])
		if r[0] < -0.12:
			_fail("a hoof goes well below the ground in %s (%.3f)" % [g[0], r[0]])

	# A jump arc out of a gallop, three times.
	d.speed = 13.6
	for n in 3:
		step_count = 0
		d.grounded = false
		d.vy = 7.4
		var peak_tuck := 0.0
		while d.vy > -7.4:
			h.update(DT, d)
			d.vy -= 17.0 * DT
			peak_tuck = maxf(peak_tuck, h.legs[0].flex)
		d.grounded = true
		d.vy = 0.0
		h.update(DT, d)
		print("jump %d: front legs tucked to %.2f rad, landing reported %d hoof steps, land spring v=%.2f" % [n, peak_tuck, step_count, h.land.v])
		if step_count < 4 or peak_tuck < 1.0:
			_fail("jump arc did not tuck/land properly")
		_run(h, d, 60, "after jump")
	_check_finite(h.root, "jump")

	# Every action, standing and moving, a few hundred frames each.
	for speed in [0.0, 6.6]:
		d.speed = speed
		for a in ACTIONS:
			h.play(a)
			if h.current_action() != a:
				_fail("current_action() should be " + a)
			if h.busy() != (a == "kick" or a == "buck"):
				_fail("busy() wrong during " + a)
			r = _run(h, d, 300, a)
			if h.current_action() != null:
				_fail(a + " never finished")
			print("action %-7s at speed %.1f: hoof y %.3f..%.3f  body y %.3f..%.3f" % [a, speed, r[0], r[1], r[2], r[3]])

	# Rearing, grazing, looking at things, moods, slopes, turning.
	d.speed = 0.0
	d.rearing = true
	r = _run(h, d, 300, "rearing")
	print("rearing: hoof y %.3f..%.3f  body y up to %.3f" % [r[0], r[1], r[3]])
	d.rearing = false
	d.eating = true
	_run(h, d, 300, "eating")
	print("grazing: mouth y %.3f (should be near the ground)" % h.mouth_world().y)
	if h.mouth_world().y > 0.6:
		_fail("mouth does not reach the grass while eating")
	d.eating = false
	d.look_at = Vector3(5, 3, 2)
	_run(h, d, 300, "look_at")
	d.look_at = null
	h.glance_at(Vector3(-6, 1, -3))
	_run(h, d, 300, "glance")
	d.annoyed = 1.0
	d.alert = 1.0
	d.tired = 1.0
	d.turn = 2.5
	d.speed = 9.0
	d.slope_pitch = 0.5
	d.slope_roll = -0.4
	d.accel = 9.0
	_run(h, d, 300, "moods")
	_drop(h)

	# A horse that is not in the scene tree must still animate (title screen builds it early).
	var loose = HorseM.Horse.new()
	var ld = _drive()
	ld.look_at = Vector3(3, 2, 3)
	ld.speed = 3.0
	for f in 120:
		loose.update(DT, ld)
	var lp: Vector3 = loose.hoof_world(0)
	print("out-of-tree horse: hoof 0 at (%.3f, %.3f, %.3f), mouth %s" % [lp.x, lp.y, lp.z, loose.mouth_world()])
	loose.root.free()


# ------------------------------------------------------------------ screenshots

func _setup_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = B.col(0x9fc9ea)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = B.col(0xcfe6ff)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_color = B.col(0xfff1d6)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	add_child(sun)
	sun.look_at_from_position(Vector3(-0.48, 0.78, -0.4) * 30.0, Vector3.ZERO)

	cam = Camera3D.new()
	cam.fov = 32
	add_child(cam)

	var g := B.GeoBuilder.new(7)
	g.box(40, 0.2, 40, 0xcdb27a, 0, -0.1, 0)
	# A post 2 m ahead of the horse (+Z) and a 1 m stick, for facing and scale.
	g.box(0.1, 1.0, 0.1, 0xc8553d, 0, 0.5, 3.2)
	add_child(g.mesh())


func _snap(name_: String, from: Vector3, to: Vector3) -> void:
	cam.look_at_from_position(from, to)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s_%s.png" % [shot_prefix, name_]
	print("shot ", path, " ", img.get_size(), " err=", img.save_png(path))


func _shots() -> void:
	_setup_scene()
	var side := Vector3(7.5, 1.5, 0.25)
	var mid := Vector3(0, 1.25, 0.25)

	# Standing, from every side.
	var h = _new_horse()
	var d = _drive()
	for f in 30:
		h.update(DT, d)
	await _snap("side", side, mid)
	await _snap("side_right", Vector3(-7.5, 1.5, 0.25), mid)
	await _snap("front", Vector3(0.0, 1.6, 7.6), Vector3(0, 1.3, 0))
	await _snap("back", Vector3(0.0, 1.9, -7.6), Vector3(0, 1.2, 0))
	await _snap("threeq", Vector3(4.6, 2.6, 5.4), mid)
	await _snap("threeq_back", Vector3(-4.4, 2.8, -5.6), mid)
	await _snap("head", Vector3(1.9, 2.1, 2.9), Vector3(0, 1.95, 1.25))
	await _snap("top", Vector3(0.01, 9.0, 0.2), Vector3(0, 1.0, 0.2))
	_drop(h)

	# Mid-stride.
	for g in [["walk", 2.4, 97], ["trot", 6.6, 100], ["trot2", 6.6, 109], ["gallop", 13.6, 100], ["gallop2", 13.6, 112]]:
		h = _new_horse()
		d = _drive()
		d.speed = g[1]
		for f in int(g[2]):
			h.update(DT, d)
		await _snap(g[0], side, mid)
		_drop(h)

	# Mid-kick (the strike), mid-buck, mid-whinny.
	for a in [["kick", 17], ["buck", 12], ["whinny", 35]]:
		h = _new_horse()
		d = _drive()
		for f in 20:
			h.update(DT, d)
		h.play(a[0])
		for f in int(a[1]):
			h.update(DT, d)
		await _snap(a[0], side, mid)
		_drop(h)

	# Top of a jump, rearing, grazing.
	h = _new_horse()
	d = _drive()
	d.speed = 10.0
	for f in 60:
		h.update(DT, d)
	d.grounded = false
	d.vy = 7.4
	for f in 14:
		h.update(DT, d)
		d.vy -= 17.0 * DT
		h.root.position.y += d.vy * DT
	await _snap("jump", side, mid + Vector3(0, 0.8, 0))
	_drop(h)

	h = _new_horse()
	d = _drive()
	d.rearing = true
	for f in 70:
		h.update(DT, d)
	await _snap("rear", side, mid + Vector3(0, 0.5, 0))
	_drop(h)

	h = _new_horse()
	d = _drive()
	d.eating = true
	for f in 90:
		h.update(DT, d)
	await _snap("eat", side, mid)
	_drop(h)
