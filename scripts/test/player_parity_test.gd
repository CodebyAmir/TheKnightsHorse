# Parity test for player.gd + camera.gd against the ORIGINAL TypeScript.
# res://test/player_ref.json holds a scripted input sequence and the state the original
# player.ts / camera.ts produced for it (written by a Node driver that runs them on the
# real terrain with a small stand-in level: a gate, a tree, an apple, a trough).
# This replays the same sequence here and compares every number.
extends Node3D

const PlayerM = preload("res://scripts/game/player.gd")
const CameraM = preload("res://scripts/game/camera.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const CollidersM = preload("res://scripts/world/colliders.gd")

const DT := 1.0 / 60.0
const NAMES := ["x", "y", "z", "yaw", "speed", "vy", "grounded", "stamina", "exhausted", "water", "accel", "turn_rate", "resisting",
	"gallop_time", "buck_charge", "busy", "is_eating", "cam.x", "cam.y", "cam.z", "cam.dir.x", "cam.dir.y", "cam.dir.z", "cam.fov", "cam.yaw",
	"root.x", "root.y", "root.z", "root.rot.y", "body.rot.x", "body.rot.z", "phase",
	"ev.jump", "ev.land", "ev.kick", "ev.whinny", "ev.buck", "ev.bump", "ev.eat", "ev.eat_start", "ev.stray", "ev.exhausted"]

var ev := {}


class FakeLevel:
	var terrain
	var colliders
	var interactables := []
	var gate

	func ground_at(x: float, z: float, _y: float) -> float:
		return terrain.height(x, z)

	func on_bridge(_x: float, _z: float, _y: float) -> bool:
		return false


func _count(k: String) -> void:
	ev[k] = ev.get(k, 0) + 1


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	var ref = JSON.parse_string(FileAccess.get_file_as_string("res://test/player_ref.json"))
	# Exact, frame-synchronous input: replace the Controls autoload's script for this run.
	Controls.set_script(load("res://scripts/test/fake_controls.gd"))

	var terrain = TerrainM.Terrain.new()
	var level := FakeLevel.new()
	level.terrain = terrain
	level.colliders = CollidersM.CollisionWorld.new()
	level.gate = level.colliders.seg(-2.4, 22, 2.4, 22, 0.14, 1.15, "gate")
	level.colliders.seg(-40, 22, -2.4, 22, 0.14, 1.15)
	level.colliders.seg(2.4, 22, 40, 22, 0.14, 1.15)
	level.colliders.circle(1.2, 62, 0.8)
	level.interactables = [
		{"kind": "apple", "x": 1.5, "y": 0.0, "z": 12.0, "r": 2.2, "obj": null, "used": false, "label": "apple"},
		{"kind": "water", "x": -3.0, "y": 0.0, "z": 30.0, "r": 2.5, "obj": null, "used": false, "label": "water"},
	]
	var player = PlayerM.Player.new(level, {
		"on_jump": func(): _count("jump"), "on_land": func(_h): _count("land"), "on_kick": func(_x, _z, _dx, _dz): _count("kick"),
		"on_whinny": func(): _count("whinny"), "on_buck": func(): _count("buck"), "on_bump": func(_c, _s): _count("bump"),
		"on_eat": func(_it): _count("eat"), "on_eat_start": func(_it): _count("eat_start"),
		"on_stray": func(): _count("stray"), "on_exhausted": func(): _count("exhausted"),
	})
	add_child(player.horse.root)
	# No random hind-leg resting (the reference run switches it off too), so the lean matches.
	player.horse.rest_t = 1e9
	var camera := Camera3D.new()
	camera.fov = 62.0
	add_child(camera)
	var cam = CameraM.FollowCam.new(camera, terrain)

	var want: Array = ref.dumps
	var got_n := 0
	var worst := []
	worst.resize(NAMES.size())
	worst.fill(0.0)
	var first_bad := ""
	var playing := true
	var frame := 0
	for st in ref.steps:
		if st.has("place"):
			player.place(st.place[0], st.place[1], st.place[2])
			cam.snap_behind(player.x, player.y, player.z, player.yaw)
		if st.has("set_stamina"):
			player.stamina = st.set_stamina
		if st.has("move_x"):
			Controls.move_x = st.move_x
		if st.has("move_y"):
			Controls.move_y = st.move_y
		if st.has("down"):
			Controls.held.clear()
			for a in st.down:
				Controls.held[a] = true
		if st.has("tug"):
			player.tug.active = st.tug[0]
			player.tug.yaw = st.tug[1]
			player.tug.strength = st.tug[2]
		if st.has("auto"):
			player.auto_target = {"x": player.x + st.auto[0], "z": player.z + st.auto[1] + 20.0, "speed": st.auto[2]} if st.auto != null else null
		if st.has("frozen"):
			player.frozen = st.frozen
		if st.has("playing"):
			playing = st.playing
		if st.has("shot"):
			if typeof(st.shot) == TYPE_STRING:
				cam.set_shot(null)
			else:
				var s: Array = st.shot
				cam.set_shot(Vector3(player.x + s[0], player.y + s[1], player.z + s[2]), Vector3(player.x + s[3], player.y + s[4], player.z + s[5]), s[6])
		if st.has("shake"):
			cam.shake(st.shake)
		var n := int(st.n)
		for i in n:
			Controls.just.clear()
			if i == 0 and st.has("press"):
				for a in st.press:
					Controls.just[a] = true
			Controls.look_dx = st.look[0] if st.has("look") else 0.0
			Controls.look_dy = st.look[1] if st.has("look") else 0.0
			Controls.zoom_delta = st.zoom if i == 0 and st.has("zoom") else 0.0
			player.update(DT, cam.yaw)
			cam.update(DT, player.x, player.y, player.z, player.yaw, player.speed, playing)
			if frame % 4 == 3 or i == n - 1:
				var dir := -camera.global_transform.basis.z
				var h = player.horse
				var a := [
					player.x, player.y, player.z, player.yaw, player.speed, player.vy, 1 if player.grounded else 0, player.stamina, 1 if player.exhausted else 0,
					player.water, player.accel, player.turn_rate, player.resisting, player.gallop_time, player.buck_charge(), 1 if player.busy() else 0, 1 if player.is_eating() else 0,
					camera.position.x, camera.position.y, camera.position.z, dir.x, dir.y, dir.z, camera.fov, cam.yaw,
					h.root.position.x, h.root.position.y, h.root.position.z, h.root.rotation.y, h.body.rotation.x, h.body.rotation.z, h.phase,
					ev.get("jump", 0), ev.get("land", 0), ev.get("kick", 0), ev.get("whinny", 0), ev.get("buck", 0), ev.get("bump", 0), ev.get("eat", 0), ev.get("eat_start", 0), ev.get("stray", 0), ev.get("exhausted", 0),
				]
				if got_n < want.size():
					var w: Array = want[got_n]
					for j in a.size():
						var e := absf(float(a[j]) - float(w[j]))
						worst[j] = maxf(worst[j], e)
						if e > 0.002 and first_bad == "":
							first_bad = "frame %d (dump %d): %s got %.6f want %.6f" % [frame, got_n, NAMES[j], a[j], w[j]]
				got_n += 1
			frame += 1

	print("frames %d, dumps %d (reference has %d), final (%.3f, %.3f, %.3f), events %s" % [frame, got_n, want.size(), player.x, player.y, player.z, ev])
	var overall := 0.0
	var line := ""
	for j in NAMES.size():
		overall = maxf(overall, worst[j])
		line += "%s %.6f  " % [NAMES[j], worst[j]]
	print("largest difference per value: ", line)
	var ok := got_n == want.size() and overall <= 0.002
	if first_bad != "":
		print("first difference: ", first_bad)
	print("PLAYER PARITY %s (worst difference %.6f)" % ["PASSED" if ok else "FAILED", overall])
	# The terrain's own meshes were never put in the scene: free them by hand.
	for key in ["mesh", "water"]:
		var node = terrain.get(key)
		if node is Node and not node.is_inside_tree():
			node.free()
	get_tree().quit()
