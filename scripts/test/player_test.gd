# Player + follow camera test.
# Builds the level the way game.gd does (Terrain, Particles, Level), creates a Player and
# a FollowCam, and drives them through the real Controls autoload with
# Input.action_press("kh_forward") etc., one player.update per frame at a fixed 1/60 s.
#
#   --fake          use a small stand-in level (bumpy ground, a gate, an apple) instead of
#                   the real one, to test the player on its own
#   --shot=<prefix> (windowed run) save <prefix>_start.png / _gate.png / _jump.png / _gallop.png
extends Node3D

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const PlayerM = preload("res://scripts/game/player.gd")
const CameraM = preload("res://scripts/game/camera.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const CollidersM = preload("res://scripts/world/colliders.gd")

const DT := 1.0 / 60.0

signal stepped

var fake := false
var shot_prefix := ""
var failures := 0
var level
var terrain
var player
var cam
var camera: Camera3D
var events := {}
var last_kick := []
var ground_err := 0.0
var rig_err := 0.0
var frames := 0


class FakeTerrain:
	func height(_x: float, z: float) -> float:
		return 1.6 + 0.45 * sin(z * 0.21)

	func road_distance(x: float, _z: float) -> float:
		return absf(x)

	func road_progress(_x: float, z: float) -> float:
		return z

	func road_at(s: float) -> Dictionary:
		return {"x": 0.0, "z": s, "dx": 0.0, "dz": 1.0, "s": s}

	func slope(x: float, z: float, yaw: float) -> Dictionary:
		var fx := sin(yaw)
		var fz := cos(yaw)
		var e := 0.9
		return {
			"pitch": (height(x + fx * e, z + fz * e) - height(x - fx * e, z - fz * e)) / (2.0 * e),
			"roll": (height(x + fz * e, z - fx * e) - height(x - fz * e, z + fx * e)) / (2.0 * e),
		}


class FakeLevel:
	var group := Node3D.new()
	var terrain
	var colliders
	var interactables := []
	var start := {"x": 0.0, "z": 2.0, "yaw": 0.0}
	var gate := {}

	func _init(terrain_, colliders_) -> void:
		terrain = terrain_
		colliders = colliders_
		gate = {"collider": colliders.seg(-2.4, 22.0, 2.4, 22.0, 0.14, 1.15, "gate"), "open": false}
		colliders.seg(-40.0, 22.0, -2.4, 22.0, 0.14, 1.15)
		colliders.seg(2.4, 22.0, 40.0, 22.0, 0.14, 1.15)
		interactables.append({"kind": "apple", "x": 3.0, "y": 0.0, "z": 12.0, "r": 2.2, "obj": null, "used": false, "label": "apple"})

	func ground_at(x: float, z: float, _y: float) -> float:
		return terrain.height(x, z)

	func on_bridge(_x: float, _z: float, _y: float) -> bool:
		return false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--fake":
			fake = true
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	_build()
	_run()


func _process(_dt: float) -> void:
	stepped.emit()


func _fail(msg: String) -> void:
	failures += 1
	print("FAIL: ", msg)


func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  ok: ", msg)
	else:
		_fail(msg)


func _count(name_: String) -> void:
	events[name_] = events.get(name_, 0) + 1


func _n(name_: String) -> int:
	return events.get(name_, 0)


func _build() -> void:
	var t0 := Time.get_ticks_msec()
	if fake:
		terrain = FakeTerrain.new()
		level = FakeLevel.new(terrain, CollidersM.CollisionWorld.new())
	else:
		# As game.gd: terrain, particles, level; level.group goes into the scene.
		var level_m = load("res://scripts/world/level1.gd")
		var particles_m = load("res://scripts/gfx/particles.gd")
		terrain = TerrainM.Terrain.new()
		var particles = particles_m.Particles.new()
		level = level_m.Level.new(terrain, particles)
		add_child(particles.mesh)
	add_child(level.group)
	print("level built in %d ms (%s)" % [Time.get_ticks_msec() - t0, "fake" if fake else "real level1"])

	player = PlayerM.Player.new(level, {
		"on_jump": func(): _count("jump"),
		"on_land": func(hard): _count("land"); events["land_hard"] = hard,
		"on_kick": func(x, z, dx, dz): _count("kick"); last_kick = [x, z, dx, dz],
		"on_whinny": func(): _count("whinny"),
		"on_buck": func(): _count("buck"),
		"on_bump": func(c, speed): _count("bump"); events["bump_tag"] = c.tag; events["bump_speed"] = speed,
		"on_eat_start": func(_it): _count("eat_start"),
		"on_eat": func(_it): _count("eat"),
		"on_stray": func(): _count("stray"),
		"on_exhausted": func(): _count("exhausted"),
	})
	add_child(player.horse.root)

	camera = Camera3D.new()
	camera.fov = Settings.values.fov
	camera.far = 900.0
	add_child(camera)
	cam = CameraM.FollowCam.new(camera, terrain)

	if shot_prefix != "":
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
		sun.directional_shadow_max_distance = 120.0
		add_child(sun)
		sun.look_at_from_position(Vector3(-0.48, 0.78, -0.4) * 30.0, Vector3.ZERO)
		if fake:
			var g := B.GeoBuilder.new(3)
			for i in 80:
				var z := -10.0 + i
				g.box(30, 0.2, 1.0, 0x7fa650 if i % 2 == 0 else 0x8fb660, 0, terrain.height(0, z) - 0.1, z)
			g.box(4.8, 1.15, 0.28, 0x8a6a4a, 0, terrain.height(0, 22) + 0.575, 22)
			add_child(g.mesh())


func _hold(action: String, on: bool) -> void:
	if on:
		Input.action_press("kh_" + action)
	else:
		Input.action_release("kh_" + action)


## One frame of the game loop, in game.gd's order: player, then camera.
func _step(n := 1) -> void:
	for i in n:
		await stepped
		player.update(DT, cam.yaw)
		cam.update(DT, player.x, player.y, player.z, player.yaw, player.speed, true)
		frames += 1
		if player.grounded and player.water < 1.25:
			ground_err = maxf(ground_err, absf(player.y - level.ground_at(player.x, player.z, player.y)))
		rig_err = maxf(rig_err, (player.horse.root.position - Vector3(player.x, player.y, player.z)).length())
		rig_err = maxf(rig_err, absf(player.horse.root.rotation.y - player.yaw))


## Press an action for one frame (the Controls autoload reports it on the next frame).
func _tap(action: String) -> void:
	_hold(action, true)
	await _step(1)
	_hold(action, false)


func _snap(name_: String) -> void:
	if shot_prefix == "":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s_%s.png" % [shot_prefix, name_]
	print("shot ", path, " ", img.get_size(), " err=", img.save_png(path))


func _cam_forward() -> Vector3:
	return -camera.global_transform.basis.z


func _run() -> void:
	Controls.gameplay = true
	var s = level.start
	var gate_c = level.gate.collider
	var gate_z: float = gate_c.z
	var stop_z: float = gate_z - (PlayerM.RADIUS + gate_c.r)
	print("start (%.2f, %.2f) yaw %.2f; gate collider at z=%.2f, r=%.2f, h=%.2f -> the horse should stop at z=%.3f" % [s.x, s.z, s.yaw, gate_z, gate_c.r, gate_c.h, stop_z])

	# ---- 1. placed at the start, camera dropped in behind
	player.place(s.x, s.z, s.yaw)
	cam.snap_behind(player.x, player.y, player.z, player.yaw)
	print("placed at (%.3f, %.3f, %.3f); ground there %.3f; camera at %s looking %s, fov %.1f" % [player.x, player.y, player.z, level.ground_at(s.x, s.z, 99), camera.position, _cam_forward(), camera.fov])
	_check(absf(player.y - level.ground_at(s.x, s.z, 99)) < 0.0001, "placed on the ground")
	_check(camera.position.z < player.z - 5.0 and camera.position.y > player.y + 2.0 and _cam_forward().z > 0.9, "camera starts behind and above the horse, looking along +Z")
	await _step(30)
	_check(absf(player.speed) < 0.001 and absf(player.z - s.z) < 0.001, "stands still with no input")
	await _snap("start")

	# ---- 2. forward along +Z until the closed gate
	_hold("forward", true)
	var z_prev: float = player.z
	var backwards := 0.0
	var top_speed := 0.0
	var max_x := 0.0
	var y_lo := INF
	var y_hi := -INF
	var reached := -1
	for f in 420:
		await _step()
		backwards = maxf(backwards, z_prev - player.z)
		z_prev = player.z
		top_speed = maxf(top_speed, player.speed)
		max_x = maxf(max_x, absf(player.x - s.x))
		y_lo = minf(y_lo, player.y)
		y_hi = maxf(y_hi, player.y)
		if reached < 0 and player.z > stop_z - 0.02:
			reached = f
		if f == 90:
			print("after 1.5 s: z %.2f speed %.2f y %.3f; camera %s yaw %.3f forward %s; move_y %.1f" % [player.z, player.speed, player.y, camera.position, cam.yaw, _cam_forward(), Controls.move_y])
			_check(camera.position.z < player.z - 4.0 and _cam_forward().z > 0.9, "camera follows behind while moving")
	print("7 s of forward: z %.3f (wanted stop %.3f), reached the gate after %.2f s, top speed %.2f, sideways drift %.3f, y range %.3f..%.3f, speed now %.2f, events %s" % [player.z, stop_z, reached * DT, top_speed, max_x, y_lo, y_hi, player.speed, events])
	_check(top_speed > 6.5 and top_speed < 6.7, "reaches trot speed (6.6) and no more")
	_check(reached > 0, "gets to the gate")
	_check(absf(player.z - stop_z) < 0.03, "stops at the closed gate")
	_check(backwards < 0.35, "moves along +Z without going backwards (largest step back %.3f, the bump off the gate)" % backwards)
	_check(max_x < 0.5, "keeps to a straight line")
	_check(ground_err < 0.0001, "follows the ground height (largest error %.6f)" % ground_err)
	_check(player.grounded and level.gate.open == false, "gate is still closed, horse on the ground")
	await _snap("gate")

	# ---- 3. dig in and back up
	_hold("forward", false)
	_hold("back", true)
	await _step(90)
	print("backing up: speed %.2f z %.3f" % [player.speed, player.z])
	_check(absf(player.speed + 1.7) < 0.01 and player.z < stop_z - 1.0, "backs up at 1.7 m/s")
	_hold("back", false)
	await _step(40)
	_check(absf(player.speed) < 0.001, "stops when the key is released")

	# ---- 4. a jump on the spot
	var stamina0: float = player.stamina
	var z0: float = player.z
	await _tap("jump")
	var peak := 0.0
	var air := 0
	var tucked := 0.0
	for f in 120:
		await _step()
		if not player.grounded:
			air += 1
			peak = maxf(peak, player.y - level.ground_at(player.x, player.z, player.y))
			tucked = maxf(tucked, player.horse.legs[0].flex)
	print("standing jump: peak %.3f m (ideal %.3f), %.2f s in the air, front legs tucked %.2f, events %s, stamina %.1f -> %.1f, z moved %.3f" % [peak, 7.4 * 7.4 / 34.0, air * DT, tucked, events, stamina0, player.stamina, player.z - z0])
	_check(_n("jump") == 1 and _n("land") == 1, "jump and landing are reported once each")
	_check(peak > 1.5 and peak < 1.62, "jump height is right")
	_check(player.grounded and absf(player.vy) < 0.0001, "lands again")
	_check(tucked > 1.0, "the horse rig tucks its legs in the air")

	# ---- 5. jump the gate from a trot
	player.place(s.x, gate_z - 9.0, 0.0)
	cam.snap_behind(player.x, player.y, player.z, player.yaw)
	_hold("forward", true)
	var jumped := false
	var over_h := 0.0
	for f in 300:
		if not jumped and player.z >= gate_z - 3.1:
			jumped = true
			_hold("jump", true)
		await _step()
		if jumped:
			_hold("jump", false)
		if absf(player.z - gate_z) < 0.5:
			over_h = maxf(over_h, player.y - level.ground_at(player.x, player.z, player.y))
		if jumped and not player.grounded and player.vy < 0.5 and player.vy > 0.0:
			await _snap("jump")
		if player.z > gate_z + 6.0:
			break
	print("gate jump: z %.2f, height over the gate %.2f (gate is %.2f), events %s" % [player.z, over_h, gate_c.h, events])
	_check(player.z > gate_z + 2.0, "clears the closed gate with a jump")
	_check(_n("jump") == 2, "second jump reported")
	_hold("forward", false)
	await _step(60)

	# ---- 6. kick
	var kx: float = player.x - sin(player.yaw) * 1.9
	var kz: float = player.z - cos(player.yaw) * 1.9
	await _tap("kick")
	await _step(1)
	_check(player.horse.current_action() == "kick" and player.horse.busy() and player.busy(), "kick starts (horse plays 'kick', player is busy)")
	await _step(45)
	print("kick event: %s (expected point %.2f, %.2f)" % [last_kick, kx, kz])
	_check(_n("kick") == 1 and last_kick.size() == 4 and absf(last_kick[0] - kx) < 0.01 and absf(last_kick[1] - kz) < 0.01, "kick lands 1.9 m behind the horse")
	_check(not player.busy(), "kick is over after half a second")

	# ---- 7. whinny, and buck (hold)
	await _tap("whinny")
	await _step(2)
	_check(_n("whinny") == 1 and player.horse.current_action() == "whinny", "whinny")
	await _step(90)
	_hold("buck", true)
	await _step(10)
	_check(player.buck_charge() > 0.1 and _n("buck") == 0, "buck charges while held (%.2f)" % player.buck_charge())
	await _step(40)
	_hold("buck", false)
	await _step(30)
	_check(_n("buck") == 1, "buck after holding half a second")
	await _step(60)

	# ---- 8. gallop: faster, costs stamina, widens the view
	var st0: float = player.stamina
	var fov0 := camera.fov
	_hold("forward", true)
	_hold("gallop", true)
	await _step(240)
	print("gallop 4 s: speed %.2f, stamina %.1f -> %.1f, fov %.1f -> %.1f, galloping %s, gallop_time %.2f, z %.1f" % [player.speed, st0, player.stamina, fov0, camera.fov, player.galloping(), player.gallop_time, player.z])
	_check(player.speed > 13.0 and player.galloping(), "gallops at about 13.6 m/s")
	_check(player.stamina < st0 - 15.0, "galloping uses stamina")
	_check(camera.fov > fov0 + 3.0, "the view widens a little at a gallop")
	_check(ground_err < 0.0001, "still follows the ground (largest error %.6f)" % ground_err)
	await _snap("gallop")
	_hold("gallop", false)
	_hold("forward", false)
	await _step(120)

	# ---- 9. eating
	if level.interactables.size() > 0:
		var it = level.interactables[0]
		player.place(it.x, it.z - 1.2, 0.0)
		player.stamina = 20.0
		await _step(2)
		await _tap("interact")
		await _step(2)
		_check(player.is_eating() and _n("eat_start") == 1, "starts eating the %s" % it.kind)
		await _step(200)
		print("ate: stamina %.1f, used %s, events %s" % [player.stamina, it.used, events])
		_check(_n("eat") == 1 and not player.is_eating() and player.stamina > 50.0, "eating finishes and restores stamina")

	# ---- 10. scripted camera shot, return, and shake
	var sp := Vector3(player.x + 4.0, player.y + 3.0, player.z - 2.0)
	cam.set_shot(sp, Vector3(player.x, player.y + 1.5, player.z), true)
	await _step(2)
	_check(camera.position.distance_to(sp) < 0.001, "snap shot puts the camera exactly there")
	cam.set_shot(null)
	await _step(240)
	_check(camera.position.distance_to(cam.pos) < 0.05, "camera returns to following after the shot")
	var before := camera.position
	cam.shake(0.8)
	await _step(1)
	print("shake moved the camera by %.3f m" % camera.position.distance_to(before))
	_check(camera.position.distance_to(before) > 0.001 and cam.trauma > 0.0, "shake jolts the camera")

	for a in ["forward", "back", "jump", "kick", "gallop", "buck", "whinny", "interact"]:
		_hold(a, false)
	print("frames: %d, rig error %.6f, events %s" % [frames, rig_err, events])
	_check(rig_err < 0.0001, "horse model sits exactly where the player is")
	print("PLAYER TEST %s (failures: %d)" % ["PASSED" if failures == 0 else "FAILED", failures])
	get_tree().quit()
