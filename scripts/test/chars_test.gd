# Characters test: particles, the shared humanoid and its poses, chickens, the scarecrow,
# villagers, bandits, and Sir Osric with his reins.
#
#   headless (logic only):
#     godot --headless --path . --quit-after 600 res://test/chars_test.tscn -- --ephemeral
#   windowed (logic, then screenshots <prefix>_<name>.png):
#     godot --path . --windowed --resolution 1280x720 --quit-after 900 res://test/chars_test.tscn -- --ephemeral --windowed --shot=D:/path/chars.png
#   add --no-horse to use the stand-in horse instead of scripts/actors/horse.gd
extends Node3D

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const ParticlesM = preload("res://scripts/gfx/particles.gd")
const HumanoidM = preload("res://scripts/actors/humanoid.gd")
const NpcM = preload("res://scripts/actors/npc.gd")
const KnightM = preload("res://scripts/actors/knight.gd")

const DT := 1.0 / 60.0


## Stand-in for world/terrain.gd: flat ground at height 0.
class FlatTerrain:
	func height(_x: float, _z: float) -> float:
		return 0.0


## Stand-in for actors/horse.gd (only what the knight and the reins touch).
class FakeHorse:
	var root: Node3D = B.pivot()
	var rider_mount: Node3D
	var bit_l: Node3D
	var bit_r: Node3D

	func _init() -> void:
		root.add_child(B.box(0.6, 0.7, 1.8, B.mat(0xd9a55b), 0, 1.3, 0))
		rider_mount = B.pivot(0, 1.76, -0.07, root)
		bit_l = B.pivot(0.12, 1.75, 1.45, root)
		bit_r = B.pivot(-0.12, 1.75, 1.45, root)

	func update(_dt: float, _d) -> void:
		pass


var HorseM = null
var shot_prefix := ""
var checks := 0
var fails := 0
var cam: Camera3D
var shots: Array = []
var flat := FlatTerrain.new()
var show_ps
var colour_refs: Array = []


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  ok    ", what)
	else:
		fails += 1
		print("  TEST FAIL  ", what)


func _finite(n: Node) -> bool:
	if n is Node3D and not (n as Node3D).transform.is_finite():
		return false
	for c in n.get_children():
		if not _finite(c):
			return false
	return true


func _ready() -> void:
	var no_horse := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7).trim_suffix(".png")
		if a == "--no-horse":
			no_horse = true
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	if not no_horse and ResourceLoader.exists("res://scripts/actors/horse.gd"):
		HorseM = load("res://scripts/actors/horse.gd")
	print("horse module: ", "scripts/actors/horse.gd" if HorseM != null else "stand-in FakeHorse")

	_scene_setup()

	var t0 := Time.get_ticks_msec()
	var logic := Node3D.new()
	logic.name = "Logic"
	# (At the origin, as the game's scene is; it is freed before the first screenshot.)
	add_child(logic)
	_test_particles(logic)
	_test_humanoid(logic)
	_test_villagers(logic)
	_test_chickens(logic)
	_test_scarecrow(logic)
	_test_bandit(logic, false)
	_test_bandit(logic, true)
	_test_knight(logic)
	_test_real_terrain()
	logic.queue_free()
	print("logic tests took ms: ", Time.get_ticks_msec() - t0)

	t0 = Time.get_ticks_msec()
	_build_show()
	print("show built in ms: ", Time.get_ticks_msec() - t0)
	print("CHARS TEST: %d checks, %d failed" % [checks, fails])
	_run_shots()


# ------------------------------------------------------------------ logic tests

func _test_particles(at: Node3D) -> void:
	print("-- particles")
	var ps = ParticlesM.Particles.new()
	at.add_child(ps.mesh)
	check(ps.mesh is MultiMeshInstance3D and ps.mesh.multimesh.instance_count == ParticlesM.MAX, "pool of %d instances" % ParticlesM.MAX)
	ps.update(DT)  # nothing alive: must be a no-op
	ps.dust(0, 0, 0)
	ps.dust(0, 0, 0, 5, 0xff0000)
	ps.grass_bits(0, 0, 0)
	ps.grass_bits(0, 0, 0, 4)
	ps.splash(0, 0, 0)
	ps.splash(0, 0, 0, 40)
	ps.straw(0, 1, 0)
	ps.feathers(0, 1, 0)
	ps.feathers(0, 1, 0, 3)
	ps.leaves(0, 3, 0)
	ps.leaves(0, 3, 0, 5)
	ps.sparkle(0, 1, 0)
	ps.sparkle(0, 1, 0, 5, [0xffffff])
	ps.impact(0, 1, 0)
	ps.impact(0, 1, 0, [0xff0000, 0x00ff00])
	ps.splinters(0, 1, 0)
	ps.splinters(0, 1, 0, 6)
	ps.crumbs(0, 1, 0)
	ps.crumbs(0, 1, 0, 0x00ff00)
	ps.emit(1, 2, 3, {"count": 20, "colors": [0x123456]})
	ps.emit(1, 2, 3, {"count": 20, "colors": [0x123456, 0xffffff], "speed": [2, 4], "spread": 0.3, "dir": [1, 0, 0],
		"size": [0.1, 0.2], "life": [0.2, 0.4], "gravity": 3, "drag": 1, "radius": 0.5, "flat": true, "glow": true})
	var live := 0
	for i in ParticlesM.MAX:
		if ps._life[i] > 0.0:
			live += 1
	print("  live after bursts: ", live)
	check(live > 250, "bursts made particles")
	var max_seen := 0
	for i in 200:
		ps.update(DT)
		max_seen = maxi(max_seen, ps._alive)
	check(max_seen > 250 and ps._alive == 0, "all particles die within 200 frames (peak %d, left %d)" % [max_seen, ps._alive])
	var bad := 0
	var big := 0
	for i in ParticlesM.MAX:
		var o := i * 16
		for j in 16:
			if is_nan(ps._buf[o + j]) or is_inf(ps._buf[o + j]):
				bad += 1
		if absf(ps._buf[o]) > 0.001 or absf(ps._buf[o + 5]) > 0.001 or absf(ps._buf[o + 10]) > 0.001:
			big += 1
	check(bad == 0, "instance buffer is finite")
	check(big == 0, "dead particles are shrunk away")
	# More than the pool can hold: wraps around.
	ps.emit(0, 0, 0, {"count": 2000, "colors": [0xffffff, 0xff8800], "life": [2.0, 3.0]})
	var t0 := Time.get_ticks_usec()
	for i in 60:
		ps.update(DT)
	var per := (Time.get_ticks_usec() - t0) / 60.0 / 1000.0
	print("  update with all %d alive: %.3f ms per frame" % [ps._alive, per])
	check(ps._alive == ParticlesM.MAX, "pool wraps around when over-filled")
	# One particle by hand: gravity and drag.
	var p2 = ParticlesM.Particles.new()
	p2.emit(0, 10, 0, {"count": 1, "colors": [0xffffff], "speed": [0, 0], "life": [5, 5], "gravity": 6, "drag": 0})
	for i in 60:
		p2.update(DT)
	# Semi-implicit Euler fall for 1 s at g=6: y = 10 - 6 * dt^2 * (60*61/2)
	var want_y := 10.0 - 6.0 * DT * DT * (60.0 * 61.0 / 2.0)
	check(absf(p2._pos[1] - want_y) < 0.001, "falls as the original does (y %.4f, want %.4f)" % [p2._pos[1], want_y])
	p2.mesh.free()


func _test_humanoid(at: Node3D) -> void:
	print("-- humanoid")
	var bp = HumanoidM.blank_pose()
	check(is_equal_approx(bp.a_lout, 0.12) and is_equal_approx(bp.a_relb, 0.15) and is_equal_approx(bp.l_rout, 0.04) and bp.wrist == 0.0 and bp.y == 0.0, "blank_pose defaults")
	bp.lean = 3.0
	bp.a_lout = 9.0
	bp.l_rknee = 2.0
	check(HumanoidM.reset_pose(bp) == bp and bp.lean == 0.0 and is_equal_approx(bp.a_lout, 0.12) and bp.l_rknee == 0.0, "reset_pose")
	check(is_equal_approx(HumanoidM.HIP_Y, 0.92), "HIP_Y")
	var h = HumanoidM.Humanoid.new({"skin": 0xe8b996, "top": 0x7a8f5a, "bottom": 0x5b4a3a, "shoes": 0x3a2a1c, "hair": 0x3a2a1c, "belly": 1.2})
	at.add_child(h.root)
	HumanoidM.pose_strike(h.target)
	h.apply(DT)
	check(is_equal_approx(h.pose.lean, M.damp(0.0, 0.6, 12.0, DT)) and is_equal_approx(h.pose.a_lout, M.damp(0.12, 0.12, 12.0, DT)), "apply() eases like damp()")
	check(is_equal_approx(h.torso.rotation.x, h.pose.lean) and is_equal_approx(h.tilt.position.y, HumanoidM.HIP_Y + h.pose.y), "apply() writes the joints")
	h.snap_pose()
	check(is_equal_approx(h.pose.lean, 0.6) and is_equal_approx(h.pose.wrist, 0.9) and is_equal_approx(h.wrist_r.rotation.x, 0.9), "snap_pose()")

	# Joint directions (the same signs as the original).
	HumanoidM.reset_pose(h.target)
	h.target.a_lout = 0.0
	h.target.a_rout = 0.0
	h.target.a_lelb = 0.0
	h.target.a_relb = 0.0
	h.target.a_rfwd = PI / 2.0
	h.snap_pose()
	var d: Vector3 = h.hand_r.global_position - h.shoulder_r.global_position
	check(d.z > 0.59 and absf(d.y) < 0.01, "arm 'fwd' raises the arm forward (+Z): %s" % d)
	HumanoidM.reset_pose(h.target)
	h.target.a_lout = 1.0
	h.target.a_lelb = 0.0
	h.target.a_rout = 1.0
	h.target.a_relb = 0.0
	h.snap_pose()
	var dl: Vector3 = h.hand_l.global_position - h.shoulder_l.global_position
	var dr: Vector3 = h.hand_r.global_position - h.shoulder_r.global_position
	check(dl.x > 0.4 and dr.x < -0.4, "arm 'out' lifts both arms away from the body (L %+.2f, R %+.2f)" % [dl.x, dr.x])
	HumanoidM.reset_pose(h.target)
	h.target.l_lout = 0.0
	h.target.l_lknee = 1.0
	h.target.l_rfwd = 1.0
	h.snap_pose()
	var kf: Vector3 = h.foot_l.global_position - h.knee_l.global_position
	var lf: Vector3 = h.knee_r.global_position - h.leg_r.global_position
	check(kf.z < -0.3, "a bent knee sends the foot backward (%+.2f)" % kf.z)
	check(lf.z > 0.3, "leg 'fwd' swings the thigh forward (%+.2f)" % lf.z)
	HumanoidM.reset_pose(h.target)
	h.target.a_relb = 1.2
	h.target.a_rout = 0.0
	h.snap_pose()
	var fe: Vector3 = h.hand_r.global_position - h.elbow_r.global_position
	check(fe.z > 0.2, "a bent elbow brings the forearm forward (%+.2f)" % fe.z)
	check(h.shoulder_l.position.x > 0 and h.leg_l.position.x > 0 and h.shoulder_r.position.x < 0, "left side is +X")

	var poses := {
		"pose_stand": func(p, t): HumanoidM.pose_stand(p, t, 1.3),
		"pose_stand (no seed)": func(p, t): HumanoidM.pose_stand(p, t),
		"pose_walk": func(p, t): HumanoidM.pose_walk(p, t * 1.9, 0.3),
		"pose_walk (run)": func(p, t): HumanoidM.pose_walk(p, t * 2.8, 1.0),
		"pose_cheer": func(p, t): HumanoidM.pose_cheer(p, t, 2.0),
		"pose_wave": func(p, t): HumanoidM.pose_wave(p, t, 0.5),
		"pose_shake_fist": func(p, t): HumanoidM.pose_shake_fist(p, t),
		"pose_dazed": func(p, t): HumanoidM.pose_dazed(p, t),
		"pose_flail": func(p, t): HumanoidM.pose_flail(p, t),
		"pose_lie": func(p, t): HumanoidM.pose_lie(p, t),
		"pose_guard": func(p, t): HumanoidM.pose_guard(p, t, 4.0),
		"pose_windup": func(p, t): HumanoidM.pose_windup(p, t),
		"pose_strike": func(p, _t): HumanoidM.pose_strike(p),
		"pose_cower": func(p, t): HumanoidM.pose_cower(p, t),
		"pose_sit_talk": func(p, t): HumanoidM.pose_sit_talk(p, t, 1.0),
	}
	var t := 0.0
	var all_ok := true
	for nm in poses:
		var ret = null
		for i in 90:
			t += DT
			ret = poses[nm].call(h.target, t)
			h.apply(DT)
		if not _finite(h.root):
			all_ok = false
			print("  TEST FAIL  not finite after ", nm)
	check(all_ok, "all %d poses run for 90 frames each, joints finite" % poses.size())
	check(HumanoidM.pose_lie(h.target, 1.0) == h.target and is_equal_approx(h.target.pitch, -1.5) and is_equal_approx(h.target.y, -0.74), "pose functions return the pose they filled")
	HumanoidM.pose_walk(h.target, 0.25, 1.0)
	check(is_equal_approx(h.target.l_lfwd, 0.9) and is_equal_approx(h.target.a_relb, 1.3) and is_equal_approx(h.target.lean, 0.28), "pose_walk numbers")
	# Bare (the knight's base): joints only, no meshes.
	var bare = HumanoidM.Humanoid.new({"skin": 1, "top": 2, "bottom": 3, "shoes": 4, "bare": true})
	var meshes: int = bare.root.find_children("*", "MeshInstance3D", true, false).size()
	check(meshes == 0 and h.root.find_children("*", "MeshInstance3D", true, false).size() == 19, "bare look has no meshes, dressed look has 19")
	bare.root.free()


func _rng_calls(seed_: int, used) -> int:
	# How many numbers were drawn from `used` since it was made with seed_.
	var probe := M.rng(seed_)
	for n in 64:
		if probe.a == used.a:
			return n
		probe.f()
	return -1


func _test_villagers(at: Node3D) -> void:
	print("-- villagers")
	var rng := M.rng(21)
	var v = NpcM.Villager.new(1, 0, 2, 0.5, rng)
	var calls := _rng_calls(21, rng)
	check(calls == 8 or calls == 9, "plain villager draws 8 random numbers (+1 if hatted): %d" % calls)
	rng = M.rng(22)
	var v2 = NpcM.Villager.new(3, 0, 2, 0.0, rng, {"apron": true, "hat": true, "scale": 1.1, "top": 0x123456})
	check(_rng_calls(22, rng) == 6, "villager with top/scale/hat given draws 6: %d" % _rng_calls(22, rng))
	check(is_equal_approx(v2.root.scale.x, 1.1) and is_equal_approx(v2.h.snap, 9.0), "opts.scale and snap")
	at.add_child(v.root)
	at.add_child(v2.root)
	for mood in ["idle", "cheer", "wave", "fist", "sit", "idle"]:
		v.mood = mood
		v2.mood = mood
		for i in 90:
			v.update(DT)
			v2.update(DT)
		check(_finite(v.root) and _finite(v2.root), "mood '%s'" % mood)
		if mood == "sit":
			check(v.h.pose.y < -0.45 and v.h.pose.l_lknee > 1.3, "sitting: hips down, knees bent")
		if mood == "cheer":
			check(v.h.pose.a_lfwd > 2.3 and v.h.pose.a_rfwd > 2.3, "cheering: both arms up")
	v.watch = {"x": 1.0 - 10.0, "z": 2.0}
	for i in 200:
		v.update(DT)
	check(absf(M.angle_diff(v.yaw, -PI / 2.0)) < 0.05 and is_equal_approx(v.root.rotation.y, v.yaw), "watch turns him to face the point (yaw %.2f)" % v.yaw)


func _test_chickens(at: Node3D) -> void:
	print("-- chickens")
	var ps = ParticlesM.Particles.new()
	at.add_child(ps.mesh)
	var w := {"terrain": flat, "particles": ps, "horse_x": 100.0, "horse_z": 100.0, "horse_speed": 0.0}
	var rng := M.rng(11)
	var sounds := {"squawk": 0, "cluck": 0}
	var birds := []
	for i in 6:
		var c = NpcM.Chicken.new(i * 0.8, 0.0, rng)
		c.on_sound = func(kind, _x, _z): sounds[kind] += 1
		at.add_child(c.root)
		birds.append(c)
	check(_rng_calls(11, rng) == 24, "a chicken draws 4 random numbers: %d for 6" % _rng_calls(11, rng))
	var seen := {}
	for i in 1200:
		for c in birds:
			c.update(DT, w)
			seen[c.state] = true
	check(seen.has("peck") and seen.has("walk") and not seen.has("flee"), "left alone they peck and walk: %s" % [seen.keys()])
	check(sounds.cluck == 0 and sounds.squawk == 0, "no sound when the horse is far away")
	# The horse charges at each of them in turn.
	w.horse_speed = 8.0
	var scattered := 0
	var scare := []
	for c in birds:
		w.horse_x = c.x + 2.0
		w.horse_z = c.z
		scare.append(Vector2(w.horse_x, w.horse_z))
		c.update(DT, w)
		if c.just_scattered:
			scattered += 1
	w.horse_x = 500.0
	check(scattered == 6 and sounds.squawk == 6, "all six scatter and squawk (%d, %d)" % [scattered, sounds.squawk])
	check(ps._alive > 0, "feathers fly")
	var all_flee := true
	var wings := 0.0
	var hopped := 0.0
	for i in 30:
		for c in birds:
			c.update(DT, w)
			all_flee = all_flee and c.state == "flee" and not c.just_scattered
			wings = maxf(wings, c.wing_l.rotation.z)
			hopped = maxf(hopped, c.hop)
		ps.update(DT)
	check(all_flee, "fleeing, and just_scattered lasts one frame")
	check(wings > 1.5 and hopped > 0.2, "wings flap (%.2f) and they hop (%.2f)" % [wings, hopped])
	var away := 0
	for i in birds.size():
		if M.dist2(birds[i].x, birds[i].z, scare[i].x, scare[i].y) > 4.0:
			away += 1
	check(away == 6, "they run away from the horse")
	# Slow walk past: fewer feathers, no 'scattered'.
	var c2 = NpcM.Chicken.new(50, 0, rng)
	at.add_child(c2.root)
	w.horse_x = 51.0
	w.horse_z = 0.0
	w.horse_speed = 1.0
	c2.update(DT, w)
	check(c2.state == "flee" and not c2.just_scattered, "a slow horse still shoos a chicken, without scattering it")
	# Horse nearby but still: clucking, and back to pecking.
	w.horse_x = 20.0
	w.horse_z = 10.0
	w.horse_speed = 0.0
	seen.clear()
	for i in 900:
		for c in birds:
			c.update(DT, w)
			seen[c.state] = true
	check(sounds.cluck > 3, "they cluck when the horse is within earshot (%d)" % sounds.cluck)
	check(seen.has("peck") and seen.has("walk"), "and calm down again")
	var ok := true
	for c in birds:
		ok = ok and _finite(c.root)
	check(ok, "chicken joints finite")


func _test_scarecrow(at: Node3D) -> void:
	print("-- scarecrow")
	var ps = ParticlesM.Particles.new()
	at.add_child(ps.mesh)
	var sc = NpcM.Scarecrow.new(5, 0.5, 7, 0.3)
	at.add_child(sc.root)
	check(is_equal_approx(sc.x, 5.0) and is_equal_approx(sc.z, 7.0) and sc.root.position == Vector3(5, 0.5, 7), "placed")
	var calm := 0.0
	for i in 240:
		sc.update(DT)
		calm = maxf(calm, absf(sc.top.rotation.z))
	sc.nudge()
	var shaken := 0.0
	for i in 60:
		sc.update(DT)
		shaken = maxf(shaken, absf(sc.top.rotation.z))
	check(calm < 0.04 and shaken > 0.08, "sways gently (%.3f), wobbles when nudged (%.3f)" % [calm, shaken])
	var hat = sc.destroy(ps)
	check(hat == sc.hat and sc.burst and not sc.top.visible and ps._alive > 0, "destroy() bursts into straw and hands over the hat")
	check(sc.destroy(ps) == null, "destroy() twice gives null")
	# The game flings the hat: it takes it out of the scarecrow.
	hat.reparent(at, true)
	hat.position += Vector3(3, 0, 0)
	hat.visible = false
	sc.update(DT)
	sc.restore()
	check(not sc.burst and sc.top.visible and hat.get_parent() == sc.top and hat.visible and hat.position.is_equal_approx(Vector3(0, 1.13, 0))
		and is_equal_approx(hat.rotation.z, 0.15), "restore() puts everything back")
	sc.restore()
	check(_finite(sc.root), "scarecrow finite")


func _test_bandit(at: Node3D, big: bool) -> void:
	print("-- bandit", " (Big Mabel)" if big else "")
	var ps = ParticlesM.Particles.new()
	var w := {"terrain": flat, "particles": ps, "horse_x": 0.0, "horse_z": 40.0, "horse_speed": 0.0}
	var rng := M.rng(31)
	var b = NpcM.Bandit.new(0, 0, 0, big, {"x": 0.0, "z": 3.0}, rng)
	at.add_child(b.root)
	check(_rng_calls(31, rng) == (1 if big else 3), "random draws: %d" % _rng_calls(31, rng))
	check(b.hp == (2 if big else 1) and is_equal_approx(b.radius, 0.75 if big else 0.5) and b.big == big, "hp and radius")
	if big:
		check(is_equal_approx(b.root.scale.x, 1.38), "Big Mabel is 1.38 times the size")
	var trace := ["idle"]
	# (Counted in a Dictionary because lambdas copy plain locals.)
	var counts := {"struck": 0, "landed": 0}
	var step := func(frames: int, until: String = "") -> bool:
		for i in frames:
			if until != "" and b.state == until:
				return true
			b.update(DT, w)
			if b.struck:
				counts.struck += 1
			if b.landed:
				counts.landed += 1
			if b.state != trace[-1]:
				trace.append(b.state)
		return until == "" or b.state == until

	step.call(30)
	check(b.state == "idle" and b.threat() and b.solid() and not b.alarm.visible, "idles until alerted")
	b.stun()
	step.call(20)
	b.set_state("idle")
	trace.clear()
	trace.append("idle")
	b.alert()
	check(b.state == "block", "alert() -> block")
	step.call(150)
	check(M.dist2(b.x, b.z, 0.0, 3.0) < 0.45 and b.state == "block", "walks to his post (%.2f, %.2f)" % [b.x, b.z])
	check(absf(M.angle_diff(b.yaw, 0.0)) < 0.1, "and faces the horse")
	# The horse comes close.
	w.horse_z = b.z + 2.2
	check(step.call(60, "windup"), "horse in reach -> windup")
	check(b.alarm.visible, "the '!' shows during the wind-up")
	check(step.call(120, "strike") and counts.struck == 1 and not b.alarm.visible, "-> strike, 'struck' set for exactly one frame (%d)" % counts.struck)
	check(step.call(60, "recover"), "-> recover")
	check(is_equal_approx(b.h.snap, 12.0), "snap back to 12 after the strike")
	check(step.call(90, "block") and b.cooldown > 0.5, "-> block with a cooldown")
	b.stun()
	check(b.state == "stunned", "stun() -> stunned")
	step.call(60)
	check(b.state == "stunned" and b.h.pose.nod > 0.3, "cowering")
	check(step.call(120, "block"), "-> block again")
	check(step.call(120, "windup"), "-> winds up again")
	# Kick him mid wind-up.
	var finished: bool = b.kick(0.0, -1.0, 1.0)
	check(finished == (not big) and b.state == "flying" and not b.alarm.visible and not b.solid(), "kick() -> flying (finished: %s)" % finished)
	check(b.kick(0.0, -1.0) == false, "cannot be kicked while flying")
	var z0: float = b.z
	step.call(15)
	check(b.y > 0.3 and b.root.position.y > 0.3 and absf(b.h.pose.pitch) > 0.5, "airborne and tumbling (y %.2f)" % b.y)
	check(step.call(200, "down") and counts.landed == 1 and b.y == 0.0 and b.z < z0 - 1.5, "-> down, 'landed' set for one frame, thrown %.1f m" % (z0 - b.z))
	if big:
		check(b.threat(), "Big Mabel down but not finished is still a threat")
		check(step.call(200, "block") and b.hp == 1, "she gets up again")
		step.call(40)
		check(absf(b.h.pose.pitch) < 0.1, "upright again")
		w.horse_x = b.x
		w.horse_z = b.z + 2.0
		check(step.call(200, "windup"), "and winds up again")
		check(b.kick(1.0, 0.0, 1.0) == true, "the second kick finishes her")
		check(step.call(200, "down"), "-> down")
	check(not b.threat(), "finished: no longer a threat")
	check(step.call(120, "flee") and not b.solid(), "-> flee")
	var fx: float = b.x
	var fz: float = b.z
	step.call(60)
	check(M.dist2(b.x, b.z, fx, fz) > 6.5 and b.h.pose.a_lfwd > 2.0, "runs off with his hands in the air")
	var away: float = M.dist2(b.x, b.z, w.horse_x, w.horse_z)
	check(away > M.dist2(fx, fz, w.horse_x, w.horse_z), "away from the horse")
	check(step.call(400, "gone") and not b.root.visible, "-> gone (hidden)")
	step.call(30)
	print("  states: ", " > ".join(trace))
	var want := ["idle", "block", "windup", "strike", "recover", "block", "stunned", "block", "windup", "flying", "down"]
	if big:
		want.append_array(["block", "windup", "flying", "down"])
	want.append_array(["flee", "gone"])
	check(trace == want, "state sequence as expected")
	check(_finite(b.root), "bandit joints finite")
	b.reset()
	check(b.state == "idle" and b.root.visible and b.hp == (2 if big else 1) and b.x == 0.0 and b.z == 0.0 and b.y == 0.0 and b.threat(), "reset()")
	step.call(10)
	b.windup_time = 0.3
	b.alert()
	w.horse_x = 0.0
	w.horse_z = 2.0
	step.call(10, "windup")
	var f0 := 0
	while b.state == "windup" and f0 < 200:
		b.update(DT, w)
		f0 += 1
	check(f0 >= 17 and f0 <= 20, "windup_time is respected (%d frames for 0.3 s)" % f0)
	ps.mesh.free()


func _make_horse():
	if HorseM != null:
		return HorseM.Horse.new()
	return FakeHorse.new()


func _make_drive():
	if HorseM != null:
		var d = HorseM.HorseDrive.new()
		d.grounded = true
		return d
	return null


## One rider set: horse, knight, reins, and the `world` record the knight wants.
func _make_rider(at: Node3D, x: float, z: float, yaw: float = 0.0) -> Dictionary:
	var horse = _make_horse()
	horse.root.position = Vector3(x, 0, z)
	horse.root.rotation.y = yaw
	at.add_child(horse.root)
	var knight = KnightM.Knight.new()
	knight.seat_on(horse)
	var reins = KnightM.Reins.new()
	at.add_child(reins.line)
	# (The speed the world reports lives in its own little box, so that the Callable does not
	# hold on to `r` itself: that would be a reference cycle and nothing would ever be freed.)
	var box := {"v": 0.0}
	var r := {"horse": horse, "knight": knight, "reins": reins, "drive": _make_drive(), "speed": 0.0, "box": box, "world": null}
	r.world = {"scene": at, "terrain": flat, "horse": horse, "horse_speed": func(): return box.v}
	return r


func _step_rider(r: Dictionary, frames: int, until: String = "") -> bool:
	for i in frames:
		if until != "" and r.knight.state == until:
			return true
		r.box.v = r.speed
		if r.drive != null:
			r.drive.speed = r.speed
			r.horse.update(DT, r.drive)
		var sp: float = absf(r.speed)
		r.knight.update(DT, r.world, sp, M.clamp01((sp - 8.0) / 4.0))
		r.reins.update(r.horse, r.knight)
	return until == "" or r.knight.state == until


func _test_knight(at: Node3D) -> void:
	print("-- knight")
	var r := _make_rider(at, 0, 0)
	var k = r.knight
	var horse = r.horse
	var events := {"land": 0, "stand_up": 0, "mounted": 0, "bump": 0, "bump_max": 0.0}
	k.on_land = func(): events.land += 1
	k.on_stand_up = func(): events.stand_up += 1
	k.on_mounted = func(): events.mounted += 1
	k.on_seat_bump = func(p):
		events.bump += 1
		events.bump_max = maxf(events.bump_max, p)
	check(k.mounted() and k.state == "riding" and k.root.get_parent() == horse.rider_mount and k.root == k.h.root, "seat_on(): in the saddle")
	check(is_equal_approx(k.h.pose.y, -HumanoidM.HIP_Y + 0.13) and is_equal_approx(k.h.pose.l_lknee, 1.25), "riding pose snapped")
	var hip_w: Vector3 = k.h.hips.global_position
	var mount_w: Vector3 = horse.rider_mount.global_position
	check(absf(hip_w.y - mount_w.y - 0.13) < 0.01 and absf(hip_w.x - mount_w.x) < 0.01, "hips sit 0.13 above the saddle point")
	_step_rider(r, 30)
	check(r.reins.line.visible, "reins shown while mounted")
	var hand: Vector3 = k.rein_hand()
	check(hand.is_equal_approx(k.h.hand_l.global_position) and k.head_world().is_equal_approx(k.h.head.global_position)
		and k.head_world(Vector3.ZERO).is_equal_approx(k.h.head.global_position), "rein_hand() / head_world() give world positions")
	var surf: int = r.reins.line.mesh.get_surface_count()
	check(surf == 1, "reins mesh has one surface of lines")
	if surf == 1:
		var aabb: AABB = r.reins.line.mesh.get_aabb()
		var bit: Vector3 = horse.bit_l.global_position
		check(aabb.grow(0.05).has_point(hand) and aabb.grow(0.2).has_point(bit), "reins run from the bit to the hand")

	for mode in ["idle", "scan", "point", "cheer", "swing", "scold", "flinch", "pat", "sulk"]:
		k.set_mode(mode)
		check(k.mode == mode and (k.mode_t == 0.0 or mode == "idle"), "set_mode('%s')" % mode)
		k.aim = 1.4 if mode == "point" else 0.0
		k.talking = 1.0 if mode in ["scold", "cheer"] else 0.0
		r.speed = 0.0
		_step_rider(r, 50)
		r.speed = 4.0
		_step_rider(r, 50)
		r.speed = 11.5
		_step_rider(r, 70)
		check(k.mounted() and _finite(k.root), "  rides in mode '%s' at a stand, a trot and a gallop" % mode)
		match mode:
			"point":
				check(k.h.pose.twist > 0.8 and k.h.pose.wrist > 1.3, "  pointing: twisted toward the aim, sword levelled")
			"cheer":
				check(k.h.pose.a_rfwd > 2.4 and k.h.pose.a_lfwd > 2.0, "  cheering: arms up")
			"sulk":
				check(k.h.pose.nod > 0.2, "  sulking: head down")
	k.set_mode("idle")
	k.set_mode("idle")
	k.talking = 0.0
	print("  seat bumps while riding (on_seat_bump calls): %d (strongest %.2f)" % [events.bump, events.bump_max])
	r.speed = 0.0
	_step_rider(r, 120)
	var cape_rest: float = k.cape[1].rotation.x
	var plume_rest: float = k.plume[3].rotation.x
	r.speed = 11.5
	_step_rider(r, 60)
	var cape_go := 0.0
	var plume_go := 0.0
	for i in 60:
		_step_rider(r, 1)
		cape_go += k.cape[1].rotation.x / 60.0
		plume_go += k.plume[3].rotation.x / 60.0
	check(k.h.pose.lean > 0.2, "leans into the gallop (%.2f)" % k.h.pose.lean)
	check(cape_go > cape_rest + 0.2, "cape streams behind at a gallop (%.2f at rest, %.2f galloping)" % [cape_rest, cape_go])
	check(plume_go < plume_rest - 0.1, "plume bends back (%.2f at rest, %.2f galloping)" % [plume_rest, plume_go])

	# Armour comes off piece by piece.
	var lost_total := 0
	var lost_log := []
	for cur in [5, 4, 3, 2, 1, 0]:
		var lost: Array = k.set_armor(cur, 5)
		lost_total += lost.size()
		lost_log.append(lost.size())
	check(lost_log == [0, 1, 1, 2, 1, 1], "set_armor(5..0, 5) drops pieces %s" % [lost_log])
	check(not k.helm.visible and not k.pieces[0].visible and not k.pieces[4].visible, "at 0 everything is off, helm included")
	check(k.set_armor(5, 5).size() == 0 and k.helm.visible and k.pieces[0].visible, "set_armor(5, 5) puts it all back")
	check(k.set_armor(3, 3).size() == 0 and k.set_armor(2, 3).size() == 2 and k.set_armor(1, 3).size() == 3 and k.set_armor(1, 1).size() == 0, "other maximums")
	k.set_armor(5, 5)

	# Thrown, dazed, walking back, mounting.
	r.speed = 0.0
	_step_rider(r, 60)
	var before: Vector3 = k.root.global_position
	k.throw_off(r.world, 3.0, 7.2, 1.0)
	check(k.state == "thrown" and not k.mounted() and k.root.get_parent() == at, "throw_off(): handed to the scene")
	check(k.root.global_position.distance_to(before + Vector3(0, -HumanoidM.HIP_Y + 0.13, 0)) < 0.05, "no pop: root moved down by the riding hip offset only")
	k.throw_off(r.world, 9.0, 9.0, 9.0)  # ignored: not riding
	_step_rider(r, 1)
	check(not r.reins.line.visible, "reins hidden while he is off")
	var frames := {"thrown": 0, "dazed": 0, "returning": 0, "mounting": 0}
	var apex := 0.0
	var guard_n := 0
	var stars_ok := true
	while not k.mounted() and guard_n < 2000:
		frames[k.state] += 1
		_step_rider(r, 1)
		guard_n += 1
		apex = maxf(apex, k.root.position.y)
		stars_ok = stars_ok and k.stars.visible == (k.state == "dazed")
	check(stars_ok, "stars circle his head exactly while he is dazed")
	print("  frames per state: ", frames, "  apex %.2f" % apex)
	check(k.mounted() and k.root.get_parent() == horse.rider_mount and k.root.position == Vector3.ZERO, "back in the saddle")
	check(events.land == 1 and events.stand_up == 1 and events.mounted == 1, "on_land / on_stand_up / on_mounted each called once")
	check(frames.thrown > 40 and absf(frames.dazed - 2.3 * 60) <= 2 and frames.returning > 5 and absf(frames.mounting - 0.55 * 60) <= 2, "timings: dazed 2.3 s, mounting 0.55 s")
	check(not k.stars.visible, "stars gone")
	_step_rider(r, 30)
	check(r.reins.line.visible and _finite(k.root), "reins back")

	# Again, with the horse whinnying (hurry) and the horse moving at first.
	k.throw_off(r.world, -6.0, 6.8, -2.0)
	k.hurry = 7.0
	r.speed = 5.0
	var fr2 := {"thrown": 0, "dazed": 0, "returning": 0, "mounting": 0}
	guard_n = 0
	while not k.mounted() and guard_n < 2000:
		fr2[k.state] += 1
		if k.state == "returning" and fr2.returning > 150:
			r.speed = 0.0  # the horse finally stands still
		_step_rider(r, 1)
		guard_n += 1
	print("  hurried: frames per state: ", fr2)
	check(k.mounted() and absf(fr2.dazed - 60) <= 2, "hurry shortens the daze to 1 s")
	check(fr2.returning > 150, "he will not mount while the horse is moving")
	check(events.mounted == 2, "mounted again")
	# seat_on() from anywhere (checkpoint).
	k.throw_off(r.world, 2.0, 5.0, 0.0)
	_step_rider(r, 20)
	k.seat_on(horse)
	check(k.mounted() and k.root.get_parent() == horse.rider_mount and absf(k.h.pose.pitch) < 0.001, "seat_on() mid-air puts him straight back")
	_step_rider(r, 20)
	check(_finite(k.root) and _finite(horse.root), "knight and horse finite at the end")


func _test_real_terrain() -> void:
	# The real terrain, if it is there: only to check the one method the actors call.
	if not ResourceLoader.exists("res://scripts/world/terrain.gd") or OS.get_cmdline_user_args().has("--no-terrain"):
		print("-- terrain.gd not used")
		return
	var TerrainM = load("res://scripts/world/terrain.gd")
	if TerrainM == null:
		print("-- terrain.gd did not load")
		return
	print("-- real terrain")
	var terrain = TerrainM.Terrain.new()
	var ps = ParticlesM.Particles.new()
	var w := {"terrain": terrain, "particles": ps, "horse_x": 1.0, "horse_z": 1.0, "horse_speed": 9.0}
	var rng := M.rng(5)
	var c = NpcM.Chicken.new(2, 3, rng)
	var b = NpcM.Bandit.new(4, 6, 0, false, {"x": 4.0, "z": 8.0}, rng)
	b.alert()
	for i in 60:
		c.update(DT, w)
		b.update(DT, w)
	var hgt: float = terrain.height(c.x, c.z)
	check(is_equal_approx(c.root.position.y - c.hop, hgt) or absf(c.root.position.y - c.hop - hgt) < 0.01, "chicken stands on the real terrain (%.2f)" % hgt)
	check(absf(b.root.position.y - terrain.height(b.x, b.z)) < 0.2, "bandit stands on the real terrain")
	c.root.free()
	b.root.free()
	ps.mesh.free()
	# The terrain's own nodes were never put in the scene: free them so nothing is left over at exit.
	for prop in terrain.get_property_list():
		var v = terrain.get(prop.name)
		if v is Node and is_instance_valid(v) and v.get_parent() == null:
			v.free()


# ------------------------------------------------------------------ the show (for screenshots)

func _scene_setup() -> void:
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
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	sun.look_at_from_position(Vector3(-0.48, 0.78, -0.4) * 30.0, Vector3.ZERO)

	cam = Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.3, 5.5), Vector3(0, 0.9, 0))

	var g := B.GeoBuilder.new(7)
	g.box(460, 0.2, 60, 0x7fa650, 150, -0.1, 0)
	add_child(g.mesh())


func _shot(name_: String, from: Vector3, to: Vector3) -> void:
	shots.append([name_, from, to])


func _build_show() -> void:
	var rng := M.rng(4242)
	var ps = ParticlesM.Particles.new()
	add_child(ps.mesh)
	show_ps = ps

	# ---- station 0: villagers
	var moods := ["idle", "wave", "cheer", "fist", "sit"]
	var v_opts := [{}, {"apron": true, "hat": true}, {"hat": false, "top": 0xa85a4a}, {"scale": 1.0}, {"hat": true}]
	for i in 5:
		var v = NpcM.Villager.new(-3.0 + i * 1.5, 0, 0, 0, rng, v_opts[i])
		v.mood = moods[i]
		add_child(v.root)
		for f in 100:
			v.update(DT)
	_shot("01_villagers_front", Vector3(0, 1.25, 5.0), Vector3(0, 0.85, 0))
	_shot("02_villagers_back", Vector3(1.5, 1.6, -4.8), Vector3(0, 0.85, 0))

	# ---- station 1: bandits standing about
	var bx := 30.0
	var b_idle = _show_bandit(bx - 2.4, false, rng)
	_sim_bandit(b_idle, 40)
	var b_idle2 = _show_bandit(bx - 0.8, false, rng)
	_sim_bandit(b_idle2, 75)
	var mabel = _show_bandit(bx + 0.9, true, rng)
	_sim_bandit(mabel, 40)
	var b_guard = _show_bandit(bx + 2.7, false, rng)
	b_guard.alert()
	_sim_bandit(b_guard, 80)
	_shot("03_bandits_front", Vector3(bx, 1.4, 5.2), Vector3(bx, 1.0, 0))
	_shot("04_bandits_back", Vector3(bx - 1.5, 1.8, -5.0), Vector3(bx, 1.0, 0))
	_shot("05_bandits_side", Vector3(bx + 6.5, 1.3, 1.2), Vector3(bx, 1.0, 0))

	# ---- station 2: bandits attacking
	bx = 60.0
	var b_wind = _show_bandit(bx - 2.4, false, rng)
	_bandit_to(b_wind, "windup", 0.5)
	var b_strike = _show_bandit(bx - 0.8, false, rng)
	_bandit_to(b_strike, "strike", 0.2)
	var b_recover = _show_bandit(bx + 0.8, false, rng)
	_bandit_to(b_recover, "recover", 0.4)
	var m_wind = _show_bandit(bx + 2.6, true, rng)
	_bandit_to(m_wind, "windup", 0.6)
	for b in [b_wind, b_strike, b_recover, m_wind]:
		b.root.position.z = 0.0
	_shot("06_bandits_attack_front", Vector3(bx - 1.0, 1.5, 5.4), Vector3(bx, 1.1, 0))
	_shot("07_bandits_attack_side", Vector3(bx + 6.8, 1.4, 0.6), Vector3(bx, 1.1, 0.3))

	# ---- station 3: bandits losing
	bx = 90.0
	var b_stun = _show_bandit(bx - 2.6, false, rng)
	b_stun.alert()
	_sim_bandit(b_stun, 30)
	b_stun.stun()
	_sim_bandit(b_stun, 45)
	var b_fly = _show_bandit(bx - 1.0, false, rng)
	b_fly.alert()
	_sim_bandit(b_fly, 20)
	b_fly.kick(0.0, -0.2, 1.0)
	_sim_bandit(b_fly, 22)
	var b_down = _show_bandit(bx + 0.9, false, rng)
	b_down.alert()
	_sim_bandit(b_down, 20)
	b_down.kick(0.0, -0.2, 1.0)
	_bandit_to(b_down, "down", 0.5, false)
	var b_flee = _show_bandit(bx + 2.8, false, rng)
	b_flee.alert()
	_sim_bandit(b_flee, 20)
	b_flee.kick(0.0, -0.2, 1.0)
	_bandit_to(b_flee, "flee", 0.4, false)
	b_fly.root.position.z = 0.0
	b_down.root.position.z = 0.0
	b_flee.root.position.z = 0.0
	_shot("08_bandits_losing_front", Vector3(bx, 1.6, 5.6), Vector3(bx, 0.9, 0))
	_shot("09_bandits_losing_side", Vector3(bx + 6.5, 1.8, 1.5), Vector3(bx, 0.8, 0))

	# ---- station 4: chickens and the scarecrow
	var cx := 120.0
	var cw := {"terrain": flat, "particles": ps, "horse_x": cx, "horse_z": 300.0, "horse_speed": 0.0}
	var birds := []
	for i in 5:
		var c = NpcM.Chicken.new(cx + 300.0 + i * 20.0, 0.0, rng)
		add_child(c.root)
		birds.append(c)
	# 0: pecking, head down.  1: walking.  2: standing between pecks.  3, 4: fleeing.
	for c in birds:
		c.update(DT, cw)
	for f in 2000:
		if birds[0].state == "peck" and birds[0].body.rotation.x > 0.75:
			break
		birds[0].update(DT, cw)
	for f in 2000:
		if birds[1].state == "walk" and birds[1].state_t > 0.0 and absf(birds[1].leg_l.rotation.x) > 0.5:
			break
		birds[1].update(DT, cw)
	for f in 2000:
		if birds[2].state == "peck" and birds[2].body.rotation.x < 0.01:
			break
		birds[2].update(DT, cw)
	for j in [3, 4]:
		cw.horse_x = birds[j].x
		cw.horse_z = birds[j].z - 2.0
		cw.horse_speed = 9.0
		for f in (9 if j == 3 else 14):
			birds[j].update(DT, cw)
	var yaws := [0.5, -0.9, 0.0, 2.4, -0.4]
	for i in 5:
		birds[i].root.position.x = cx - 1.6 + i * 0.8
		birds[i].root.position.z = 1.5
		birds[i].root.rotation.y = yaws[i]
	var sc = NpcM.Scarecrow.new(cx + 3.5, 0, 0, -0.3)
	add_child(sc.root)
	for f in 30:
		sc.update(DT)
	_shot("10_chickens", Vector3(cx, 0.55, 4.1), Vector3(cx, 0.25, 1.5))
	_shot("11_chickens_above_back", Vector3(cx + 0.6, 1.3, -0.6), Vector3(cx, 0.2, 1.5))
	_shot("12_scarecrow_front", Vector3(cx + 2.6, 1.5, 4.2), Vector3(cx + 3.5, 1.2, 0))
	_shot("13_scarecrow_back", Vector3(cx + 4.6, 1.6, -3.8), Vector3(cx + 3.5, 1.2, 0))

	# ---- station 5: the knight on foot
	var kx := 150.0
	for i in 3:
		var k = KnightM.Knight.new()
		k.root.position = Vector3(kx - 4.6 + i * 1.5, 0, 0)
		add_child(k.root)
		HumanoidM.pose_stand(k.h.target, 0.4)
		k.h.snap_pose()
		k.set_armor([5, 3, 0][i], 5)
	var foot := _make_rider(self, kx + 11.0, 0.0)
	var k_dazed = foot.knight
	_step_rider(foot, 10)
	k_dazed.throw_off(foot.world, -4.0, 6.0, 0.5)
	_step_rider(foot, 400, "dazed")
	_step_rider(foot, 55)
	k_dazed.root.position = Vector3(kx + 1.5, k_dazed.root.position.y, 0)
	k_dazed.root.rotation.y = 0.0

	var k_thrown = KnightM.Knight.new()
	foot.knight = k_thrown
	k_thrown.seat_on(foot.horse)
	_step_rider(foot, 10)
	k_thrown.throw_off(foot.world, -4.0, 7.2, 0.0)
	_step_rider(foot, 26)
	k_thrown.root.position = Vector3(kx + 3.3, k_thrown.root.position.y - 1.3, 0)
	k_thrown.root.rotation.y = 0.0

	var k_run = KnightM.Knight.new()
	foot.knight = k_run
	k_run.seat_on(foot.horse)
	_step_rider(foot, 10)
	k_run.throw_off(foot.world, -9.0, 6.0, 0.0)
	_step_rider(foot, 600, "returning")
	_step_rider(foot, 31)
	k_run.root.position = Vector3(kx + 5.1, k_run.root.position.y, 0)
	k_run.root.rotation.y = 0.0

	var k_mount = KnightM.Knight.new()
	foot.knight = k_mount
	k_mount.seat_on(foot.horse)
	_step_rider(foot, 10)
	k_mount.throw_off(foot.world, -3.0, 6.0, 0.0)
	_step_rider(foot, 900, "mounting")
	_step_rider(foot, 16)
	print("  show: knight on foot states: ", k_dazed.state, " ", k_thrown.state, " ", k_run.state, " ", k_mount.state)
	_shot("14_knight_standing_front", Vector3(kx - 3.1, 1.3, 3.6), Vector3(kx - 3.1, 1.0, 0))
	_shot("15_knight_standing_back", Vector3(kx - 3.1, 1.3, -3.6), Vector3(kx - 3.1, 1.0, 0))
	_shot("16_knight_bare_side", Vector3(kx + 1.0, 1.05, 0.3), Vector3(kx - 1.6, 0.95, 0))
	_shot("17_knight_down_front", Vector3(kx + 3.3, 1.5, 4.6), Vector3(kx + 3.3, 1.0, 0))
	_shot("18_knight_down_back", Vector3(kx + 2.9, 1.9, -4.4), Vector3(kx + 3.3, 0.9, 0))
	_shot("19_knight_mounting", Vector3(kx + 7.6, 1.9, 3.4), Vector3(kx + 10.4, 1.5, 0))

	# ---- station 6: the knight on the horse
	var hx := 190.0
	var idle := _make_rider(self, hx, 0.0)
	_step_rider(idle, 120)
	_shot("20_rider_side", Vector3(hx + 5.0, 1.9, 0.3), Vector3(hx, 1.6, 0.3))
	_shot("21_rider_front", Vector3(hx - 0.6, 2.0, 5.2), Vector3(hx, 1.7, 0))
	_shot("22_rider_back", Vector3(hx + 0.8, 2.3, -4.6), Vector3(hx, 1.7, 0.2))
	_shot("23_rider_close", Vector3(hx + 1.9, 2.5, 1.6), Vector3(hx, 2.1, 0.1))
	_shot("24_rider_other_side", Vector3(hx - 3.6, 2.2, 1.2), Vector3(hx, 1.9, 0.2))
	var gal := _make_rider(self, hx + 12.0, 0.0)
	gal.speed = 11.5
	_step_rider(gal, 150)
	_shot("25_rider_gallop_side", Vector3(hx + 17.0, 1.9, 0.3), Vector3(hx + 12.0, 1.6, 0.3))

	# ---- station 7: everything he does in the saddle
	var mx := 230.0
	var modes := ["scan", "point", "cheer", "swing", "scold", "flinch", "pat", "sulk"]
	for i in 8:
		var r := _make_rider(self, mx + i * 3.2, 0.0)
		r.knight.set_mode(modes[i])
		r.knight.aim = 0.9
		r.knight.talking = 1.0 if modes[i] == "scold" else 0.0
		_step_rider(r, 96 if modes[i] != "swing" else 80)
	for j in 4:
		var c0 := mx + j * 6.4 + 1.6
		_shot("26_modes_%s_%s_front" % [modes[j * 2], modes[j * 2 + 1]], Vector3(c0 + 0.5, 2.3, 4.6), Vector3(c0, 1.9, 0))
	_shot("27_modes_scan_point_side", Vector3(mx - 3.5, 2.3, 1.6), Vector3(mx + 1.6, 1.8, 0.2))
	_shot("28_modes_all_back", Vector3(mx + 11.0, 4.0, -9.0), Vector3(mx + 11.0, 1.6, 0))

	# ---- station 8: particles
	var px := 300.0
	# Colour check first (slots 0..3): big unspinning particles next to the same shape
	# with an ordinary B.mat material of the same colour.
	var hexes := [0xd23a2e, 0x7fb04f, 0xcdb38a, 0x5a7aa8]
	for i in 4:
		var at := Vector3(px - 3.6 + i * 2.4, 3.3, -1.0)
		var slot: int = ps._cursor
		ps.emit(at.x, at.y, at.z, {"count": 1, "colors": [hexes[i]], "speed": [0, 0], "size": [0.5, 0.5], "life": [1.2, 1.2], "gravity": 0, "drag": 0})
		ps._spin[slot] = 0.0
		var ref := B.shape("ico|1|0", B.ico_tris(1.0, 0), B.mat(hexes[i], {"rough": 1.0}), at.x + 1.1, at.y, at.z)
		ref.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ref)
		colour_refs.append([at, ref, slot])
	ps.emit(px + 6.0, 3.3, -1.0, {"count": 1, "colors": [0xffd866], "speed": [0, 0], "size": [0.5, 0.5], "life": [1.2, 1.2], "gravity": 0, "drag": 0, "glow": true})
	ps.emit(px + 7.2, 3.3, -1.0, {"count": 1, "colors": [0xffd866], "speed": [0, 0], "size": [0.5, 0.5], "life": [1.2, 1.2], "gravity": 0, "drag": 0})
	ps.straw(px - 4.0, 1.4, 0)
	ps.feathers(px - 2.4, 0.8, 0, 14)
	ps.sparkle(px - 0.8, 1.2, 0, 24)
	ps.dust(px + 0.6, 0.0, 0, 24)
	ps.leaves(px + 2.2, 2.0, 0, 16)
	ps.splash(px + 3.8, 0.1, 0, 30)
	ps.impact(px + 5.2, 1.2, 0)
	ps.splinters(px + 6.6, 0.5, 0)
	ps.grass_bits(px + 7.8, 0.0, 0, 16)
	ps.crumbs(px + 8.6, 0.9, 0)
	for f in 9:
		ps.update(DT)
	for i in 4:
		var s: float = ps._buf[colour_refs[i][2] * 16]
		colour_refs[i][1].scale = Vector3.ONE * s
	_shot("29_particles", Vector3(px + 2.2, 1.9, 9.5), Vector3(px + 2.2, 1.7, 0))
	_shot("30_particles_close", Vector3(px - 2.0, 1.2, 3.2), Vector3(px - 2.4, 1.1, 0))


func _show_bandit(x: float, big: bool, rng):
	var b = NpcM.Bandit.new(x, 0.0, 0.0, big, {"x": x, "z": 0.0}, rng)
	add_child(b.root)
	b.set_meta("w", {"terrain": flat, "particles": show_ps, "horse_x": x, "horse_z": 30.0, "horse_speed": 0.0})
	return b


func _sim_bandit(b, frames: int) -> void:
	var w = b.get_meta("w")
	for i in frames:
		b.update(DT, w)


## Bring a show bandit to a state (the horse steps in front of him if needed) and hold it there.
func _bandit_to(b, state: String, extra: float, approach := true) -> void:
	var w = b.get_meta("w")
	if approach:
		b.alert()
		_sim_bandit(b, 20)
		w.horse_z = b.z + b.radius + 1.6
	for i in 900:
		if b.state == state:
			break
		b.update(DT, w)
	if b.state != state:
		print("  TEST FAIL  show bandit never reached ", state, " (is ", b.state, ")")
		fails += 1
	_sim_bandit(b, int(round(extra * 60.0)))


# ------------------------------------------------------------------ screenshots

func _run_shots() -> void:
	if shot_prefix == "":
		for i in 3:
			await get_tree().process_frame
		_quit()
		return
	print("renderer: ", RenderingServer.get_video_adapter_name(), "  window: ", DisplayServer.window_get_size())
	var first := true
	for s in shots:
		cam.look_at_from_position(s[1], s[2])
		for i in (12 if first else 2):
			await get_tree().process_frame
		first = false
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path: String = "%s_%s.png" % [shot_prefix, s[0]]
		var err := img.save_png(path)
		print("shot ", path, " ", img.get_size(), " err=", err)
		if s[0] == "29_particles":
			_colour_check(img)
	print("fps: ", Engine.get_frames_per_second())
	_quit()


## Particle instance colours against ordinary materials of the same 0xRRGGBB.
func _colour_check(img: Image) -> void:
	print("-- particle colours (particle vs B.mat reference, same shape, same light)")
	var worst := 0.0
	var hits := 0
	# unproject_position() answers in the stretched 2D space of the project, not in pixels.
	var px_per_unit := Vector2(img.get_size()) / get_viewport().get_visible_rect().size
	var sky := img.get_pixel(4, 4)
	for pair in colour_refs:
		var at: Vector3 = pair[0]
		var ref: Node3D = pair[1]
		var s: float = ref.scale.x
		# Two points on the faces turned away from the sun, two on the sunlit facet at the top left.
		for off in [Vector3(0.3, 0.12, 0), Vector3(-0.3, -0.2, 0), Vector3(-0.2, 0.6, 0), Vector3(-0.3, 0.55, 0)]:
			var a := cam.unproject_position(at + off * s) * px_per_unit
			var b := cam.unproject_position(ref.position + off * s) * px_per_unit
			var ca := img.get_pixel(int(a.x), int(a.y))
			var cb := img.get_pixel(int(b.x), int(b.y))
			var d := maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b)))
			worst = maxf(worst, d)
			if not ca.is_equal_approx(sky) and not cb.is_equal_approx(sky):
				hits += 1
			print("  particle #%s  reference #%s  diff %.3f" % [ca.to_html(false), cb.to_html(false), d])
	check(hits == colour_refs.size() * 4, "colour samples landed on the shapes, not the sky (%d of %d)" % [hits, colour_refs.size() * 4])
	check(worst < 0.03, "particle colours match ordinary materials (worst channel difference %.3f)" % worst)
	print("CHARS TEST (after colour check): %d checks, %d failed" % [checks, fails])


func _quit() -> void:
	get_tree().quit(1 if fails > 0 else 0)
