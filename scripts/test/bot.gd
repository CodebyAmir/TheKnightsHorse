# A bot that plays the chapter through the same input actions a player uses,
# logging what the game does, so the whole flow can be checked without a human.
#
#   godot --path . -- --windowed --ephemeral --bot=full [--shots=D:/some/dir] [--speed=2]
# Scenarios: full, river, windmill, misc, bridge, idle
extends Node

const TerrainM = preload("res://scripts/world/terrain.gd")

var g
var scenario := "full"
var out_dir := ""
var held := {}
var _last := {}
var _said := ""
var _frames := 0
var _errors := 0
var _loud := -200.0
var _loud_sum := 0.0
var _loud_n := 0


func _init(game, name: String) -> void:
	g = game
	scenario = name
	process_priority = 1000
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			out_dir = a.substr(8)
		elif a.begins_with("--speed="):
			Engine.time_scale = maxf(0.1, float(a.substr(8)))
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)
	if DisplayServer.get_name() != "headless" and scenario != "boot":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	# The test window never has focus; do not let that pause the game.
	g.set("auto_pause", false)
	_run()


func _run() -> void:
	await sleep(1.5)
	print("BOT start: ", scenario, "  renderer=", RenderingServer.get_video_adapter_name(), "  audio=", AudioServer.get_driver_name())
	await shot("00-title")
	match scenario:
		"full": await full()
		"river": await river()
		"windmill": await windmill()
		"misc": await misc()
		"bridge": await bridge()
		"idle": await idle()
		"boot": await boot()
		"mouse": await mouse()
		"strike": await strike()
		_: print("BOT unknown scenario ", scenario)
	release()
	print("BOT audio: loudest peak %.1f dB, average peak level %.1f dB over the run" % [_loud, linear_to_db(maxf(_loud_sum / maxi(_loud_n, 1), 0.000001))])
	print("BOT DONE")
	get_tree().quit()


# ------------------------------------------------------------------ watching the game

func _process(_dt: float) -> void:
	_frames += 1
	# How loud is the game right now? (peak of the final mix this frame)
	var pk := maxf(AudioServer.get_bus_peak_volume_left_db(0, 0), AudioServer.get_bus_peak_volume_right_db(0, 0))
	_loud = maxf(_loud, pk)
	_loud_sum += db_to_linear(pk)
	_loud_n += 1
	if g == null or g.get("player") == null:
		return
	var cur := {
		"mode": g.mode,
		"glory": int(round(g.glory)),
		"armor": g.armor,
		"urge": g.urge.id if g.urge != null else "",
		"cp": g.checkpoint,
		"knight": g.knight.state,
	}
	for k in cur:
		if _last.has(k) and _last[k] != cur[k]:
			print("    %s: %s -> %s" % [k, _last[k], cur[k]])
	_last = cur
	var cur_line = g.dialogue.get("_current")
	var text := ""
	if cur_line != null:
		text = "%s: %s" % [cur_line.line.who, cur_line.line.text]
	if text != "" and text != _said:
		print("    say: ", text.substr(0, 110))
	_said = text


func state() -> Dictionary:
	var p = g.player
	return {
		"mode": g.mode, "x": p.x, "y": p.y, "z": p.z, "yaw": p.yaw, "speed": p.speed, "cam": g.cam.yaw,
		"stam": p.stamina, "grounded": p.grounded, "glory": g.glory, "armor": g.armor,
		"urge": g.urge.id if g.urge != null else "", "cp": g.checkpoint,
		"mounted": g.knight.mounted(), "kstate": g.knight.state, "water": p.water, "exhausted": p.exhausted,
	}


func flush(label: String) -> Dictionary:
	var s := state()
	print("--- %s: mode=%s pos=(%.1f, %.1f) glory=%d armour=%s stam=%d cp=%s urge=%s knight=%s" % [label, s.mode, s.x, s.z, int(round(s.glory)), s.armor, int(round(s.stam)), s.cp, s.urge, s.kstate])
	return s


func shot(name: String) -> void:
	if out_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("saved ", name, "" if err == OK else " ERROR %d" % err)


func sleep(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, false).timeout


# ------------------------------------------------------------------ pressing things

func keys(want: Dictionary) -> void:
	for k in held.keys():
		if not want.has(k):
			Input.action_release("kh_" + k)
			held.erase(k)
	for k in want:
		if not held.has(k):
			Input.action_press("kh_" + k)
			held[k] = true


func release() -> void:
	keys({})


func press(action: String) -> void:
	Input.action_press("kh_" + action)
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("kh_" + action)


static func wrap_pi(a: float) -> float:
	return atan2(sin(a), cos(a))


## Steer toward a point the way a player does on the keyboard: the keys say where to
## go as seen from the camera, in the eight directions a keyboard has.
func steer_keys(s: Dictionary, tx: float, tz: float, gallop: bool) -> Dictionary:
	var aim := atan2(tx - s.x, tz - s.z)
	# Positive = to the left of the view (yaw grows anticlockwise seen from above).
	var oct := int(round(wrap_pi(aim - s.cam) / (PI / 4.0)))
	var want := {}
	if absi(oct) <= 1:
		want["forward"] = true
	elif absi(oct) >= 3:
		want["back"] = true
	if oct != 0:
		# Dead behind is "back" plus a side: "back" alone would just stop the horse.
		want["left" if oct > 0 and oct < 4 else "right"] = true
	if gallop and absf(wrap_pi(aim - s.yaw)) < 0.6 and not s.exhausted and s.stam > 12:
		want["gallop"] = true
	return want


func moving_keys() -> bool:
	return held.has("forward") or held.has("left") or held.has("right")


## opts: gallop, tol, timeout, until (Callable(state) -> bool), on_tick (Callable(state))
func go_to(tx: float, tz: float, opts: Dictionary = {}) -> Dictionary:
	var gallop: bool = opts.get("gallop", false)
	var tol: float = opts.get("tol", 2.0)
	var timeout: float = opts.get("timeout", 40.0)
	var until = opts.get("until")
	var on_tick = opts.get("on_tick")
	var t := 0.0
	var stuck := 0
	while true:
		var s := state()
		if s.mode != "play":
			release()
			return s
		if Vector2(tx - s.x, tz - s.z).length() < tol or (until != null and until.call(s)):
			return s
		if t > timeout:
			print("    (go_to %.0f,%.0f timed out at %.1f,%.1f)" % [tx, tz, s.x, s.z])
			return s
		if on_tick != null:
			await on_tick.call(s)
		# Pressed against something low? Jump it.
		stuck = stuck + 1 if (s.speed < 2.2 and moving_keys() and absf(wrap_pi(atan2(tx - s.x, tz - s.z) - s.yaw)) < 0.5) else 0
		if stuck > 25 and s.grounded:
			stuck = 0
			var push := steer_keys(s, tx, tz, false)
			push["gallop"] = true
			keys(push)
			await sleep(0.25)
			await press("jump")
			await sleep(0.5)
			t += 0.75
		keys(steer_keys(s, tx, tz, gallop))
		await sleep(0.05)
		t += 0.05
	return state()


func road_points() -> Array:
	var out := []
	var path: Array = g.terrain.path
	for i in range(0, path.size(), 4):
		out.append(path[i])
	return out


func follow_road(to_z: float, opts: Dictionary = {}) -> Dictionary:
	var pts := road_points()
	var last_z := -1e9
	var fails := 0
	var until = opts.get("until")
	while true:
		var s := state()
		if s.mode != "play" or s.z >= to_z or (until != null and until.call(s)):
			return s
		fails = fails + 1 if s.z < last_z + 1.0 else 0
		last_z = s.z
		if fails > 3:
			print("    (follow_road gave up at %.1f,%.1f)" % [s.x, s.z])
			return s
		var next = pts[pts.size() - 1]
		for p in pts:
			if p.z > s.z + 5.0:
				next = p
				break
		var o := opts.duplicate()
		o["tol"] = 3.0
		o["timeout"] = 12.0
		o["until"] = func(q): return q.z >= to_z or (until != null and until.call(q))
		var r := await go_to(next.x, next.z, o)
		if r.mode != "play":
			return r
	return state()


## Turn our back on something and let fly.
func kick_at(tx: float, tz: float, reach: float = 2.2) -> void:
	for tries in 6:
		var s := state()
		if s.mode != "play":
			return
		var d := Vector2(s.x - tx, s.z - tz).length()
		if d > reach + 0.9:
			s = await go_to(tx, tz, {"tol": reach + 0.6, "timeout": 6.0})
			d = Vector2(s.x - tx, s.z - tz).length()
		# Walk away from it until we face away and are in range.
		var ax: float = s.x + (s.x - tx) / maxf(d, 0.001) * 6.0
		var az: float = s.z + (s.z - tz) / maxf(d, 0.001) * 6.0
		var t := 0.0
		while true:
			s = state()
			var away := atan2(s.x - tx, s.z - tz)
			var dd := Vector2(s.x - tx, s.z - tz).length()
			if absf(wrap_pi(s.yaw - away)) < 0.35 and dd > reach * 0.55:
				break
			if dd > reach + 1.4:
				break  # drifted off; come back round
			if t > 5.0:
				break
			keys(steer_keys(s, ax, az, false))
			await sleep(0.04)
			t += 0.04
		release()
		await press("kick")
		await sleep(0.7)
		s = state()
		if Vector2(s.x - tx, s.z - tz).length() < reach + 1.2:
			return


func start(checkpoint: int = 0, z = null) -> void:
	g.debug_start(checkpoint)
	if z != null:
		g.debug_teleport(z)
	await sleep(2.6)


func fps() -> void:
	var f0 := _frames
	var t0 := Time.get_ticks_msec()
	await sleep(2.0)
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	print("    fps ~%.0f  tris=%d  calls=%d  video mem=%.0f MB" % [(_frames - f0) / secs,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0])


# ------------------------------------------------------------------ scenarios

## Just start up the way a player would, report the window, and leave.
func boot() -> void:
	await sleep(1.0)
	print("    window mode=%d size=%s screen=%s viewport=%s" % [DisplayServer.window_get_mode(), DisplayServer.window_get_size(), DisplayServer.screen_get_size(), get_viewport().get_visible_rect().size])
	print("    menu=%s  settings.fullscreen=%s  music playing=%s" % [g.menus.current(), Settings.values.fullscreen, AudioServer.get_bus_peak_volume_left_db(AudioServer.get_bus_index("Music"), 0) > -60.0])
	await shot("01-boot")
	# Switch to a window and back, the way F11 / the Fullscreen setting does.
	Desktop.set_fullscreen(false)
	await sleep(0.8)
	print("    after switching off: window mode=%d size=%s viewport=%s setting=%s" % [DisplayServer.window_get_mode(), DisplayServer.window_get_size(), get_viewport().get_visible_rect().size, Settings.values.fullscreen])
	await shot("02-windowed")
	Desktop.set_fullscreen(true)
	await sleep(0.8)
	print("    after switching on: window mode=%d size=%s viewport=%s setting=%s" % [DisplayServer.window_get_mode(), DisplayServer.window_get_size(), get_viewport().get_visible_rect().size, Settings.values.fullscreen])
	await shot("03-fullscreen-again")


func idle() -> void:
	await start(0)
	await fps()
	await shot("02-start")
	await flush("start")
	keys({"forward": true})
	await sleep(3.0)
	await shot("03-walking")
	await flush("walked")


func full() -> void:
	var lv = g.level
	var cps: Array = lv.checkpoints
	var bridge_z: float = lv.bridge_z
	await start(0)
	await fps()
	await shot("02-start")

	# 1. The paddock gate: kick it open.
	await go_to(0, 18.5, {"tol": 1.2})
	await flush("at the gate")
	await kick_at(0, 22, 2.0)
	await sleep(0.6)
	await shot("10-gate-kicked")
	await flush("gate kicked")

	# 2. Chickens: charge the flock.
	await go_to(0, 46, {"gallop": true, "tol": 3.0})
	await go_to(0, 53, {"tol": 2.0})
	await sleep(1.5)
	await shot("11-chicken-urge")
	await flush("chicken urge")
	for i in 6:
		var cx := 0.0
		var cz := 0.0
		for c in lv.chickens:
			cx += c.x
			cz += c.z
		cx /= lv.chickens.size()
		cz /= lv.chickens.size()
		var s := await go_to(cx, cz, {"gallop": true, "tol": 2.0, "timeout": 8.0, "until": func(q): return q.urge != "chickens"})
		if s.urge != "chickens":
			break
	release()
	await sleep(0.9)
	await shot("12-chickens-routed")
	await flush("chickens")

	# 3. First shrine.
	await go_to(cps[0].x, cps[0].z, {"tol": 4.0, "timeout": 30.0})
	await sleep(0.7)
	await shot("13-shrine")
	await flush("shrine 1")

	# 4. Windmill urge: take him to the scarecrow instead.
	await follow_road(124)
	release()
	await sleep(1.8)
	await shot("14-windmill-urge")
	await flush("windmill urge")
	await go_to(lv.scarecrow_pos.x, lv.scarecrow_pos.z, {"gallop": true, "tol": 1.0, "timeout": 30.0, "until": func(q): return q.urge != "windmill"})
	release()
	await sleep(1.2)
	await shot("15-scarecrow")
	await flush("scarecrow")

	# 5. Back to the road, second shrine, on to the river.
	await go_to(cps[1].x, cps[1].z, {"gallop": true, "tol": 4.0, "timeout": 40.0})
	await flush("shrine 2")
	await follow_road(268, {"gallop": true})
	release()
	await sleep(1.5)
	await shot("16-river-urge")
	await flush("river urge")

	# 6. The bridge: gallop and jump the gap.
	await go_to(0, bridge_z - 14, {"tol": 1.5, "timeout": 30.0})
	await shot("17-bridge")
	var jumped := [false]
	await go_to(0, bridge_z + 12, {"gallop": true, "tol": 2.0, "timeout": 12.0, "on_tick": func(s):
		if not jumped[0] and s.z > bridge_z - 1.75 - 2.4:
			jumped[0] = true
			await press("jump")})
	await shot("18-after-bridge")
	await flush("bridge")
	await go_to(cps[2].x, cps[2].z, {"tol": 4.0, "timeout": 30.0})
	await flush("shrine 3")

	# 7. Brigands: stun with a whinny, then kick each one.
	await follow_road(375)
	release()
	await sleep(2.5)
	await shot("19-bandits")
	await flush("bandits meet")
	for round_ in 18:  # small brigands take two kicks, Big Mabel three
		var s := state()
		if s.mode != "play":
			break
		var any_threat := false
		var live := []
		for b in lv.bandits:
			if b.threat():
				any_threat = true
				if b.solid():
					live.append(b)
		if not any_threat:
			break
		if live.is_empty():
			await sleep(0.5)
			continue
		live.sort_custom(func(a, b): return Vector2(a.x - s.x, a.z - s.z).length() < Vector2(b.x - s.x, b.z - s.z).length())
		var t = live[0]
		var tx: float = t.x
		var tz: float = t.z
		await go_to(tx, tz, {"tol": 4.5, "timeout": 10.0})
		release()
		await press("whinny")  # whinny: stuns nearby brigands
		await sleep(0.35)
		await kick_at(tx, tz, 2.0)
		if round_ == 0:
			await shot("20-bandit-kicked")
		await flush("bandit round %d" % round_)
	await sleep(1.5)
	await shot("21-bandits-done")
	await flush("bandits done")

	# 8. Barricade, last shrine, village.
	var s2 := state()
	if s2.mode == "play":
		await go_to(lv.barricade.x, lv.barricade.z - 3.2, {"tol": 1.2, "timeout": 20.0})
		for i in 4:  # it takes three kicks now
			if lv.barricade.broken:
				break
			await kick_at(lv.barricade.x, lv.barricade.z, 2.0)
			await sleep(0.6)
		await sleep(0.8)
		await shot("22-barricade")
		await flush("barricade")
		await go_to(cps[3].x, cps[3].z, {"gallop": true, "tol": 4.0, "timeout": 40.0})
		await flush("shrine 4")
		await follow_road(466, {"gallop": true})
		await shot("23-village-gate")
		await go_to(lv.finish.x, lv.finish.z, {"tol": 3.0, "timeout": 40.0})
		release()
		await flush("finish")
		await sleep(4.0)
		await shot("24-finale")
		for i in 40:
			if state().mode == "results":
				break
			await sleep(1.0)
		await sleep(2.5)
		await shot("25-results")
		await flush("results")


func river() -> void:
	var lv = g.level
	var st = g.story
	var p = g.player
	var bz: float = lv.bridge_z
	# 1. Wade in at the pool and stop in the deep: he fills up, then goes under.
	await start(2, 262)
	await follow_road(268)
	await sleep(1.0)
	var armour0: int = g.armor
	await go_to(lv.deep_pool.x, lv.deep_pool.z, {"tol": 1.5, "timeout": 30.0, "until": func(q): return p.swimming})
	release()
	check("the horse swims in deep water", p.swimming and absf(p.y - (0.85 - 1.2)) < 0.05, "y %.2f water %.2f" % [p.y, p.water])
	var x0: float = p.x
	await sleep(2.0)
	check("the current carries it downstream (+x)", p.x - x0 > 0.4, "drifted %.2f m" % (p.x - x0))
	check("the sinking bar is filling", st.sink > 0.25 and st.sink < 0.8, "sink %.2f" % st.sink)
	await shot("30-swimming")
	await flush("swimming")
	var t := 0.0
	while t < 8.0 and g.armor == armour0:
		await sleep(0.25)
		t += 0.25
	check("staying in the deep ends in a dunking", g.armor == armour0 - 1, "after %.1f s more" % t)
	await sleep(6.0)
	await shot("31-after-dunk")
	await flush("after dunk")
	check("fished out on the near bank, back in the saddle", p.z < TerrainM.river_z(p.x) and g.knight.mounted() and not p.swimming)

	# 2. Swim it properly: straight across, as hard as the horse can go.
	var gx: float = p.x
	var s := await go_to(gx + 14.0, TerrainM.river_z(gx + 14.0) + 16.0, {"tol": 2.5, "timeout": 40.0, "gallop": true,
		"until": func(q): return q.urge != "river" and q.z > TerrainM.river_z(q.x) + 13.5})
	await sleep(1.0)
	await shot("32-swam-across")
	await flush("swam across")
	check("a hard swim gets him across undunked", g.armor == armour0 - 1 and ("swim" in g.deeds), "armour %d deeds %s" % [g.armor, str(g.deeds)])
	check("out of the water he stops filling", st.sink < 0.05)

	# 3. And the sensible way: the ford.
	await start(2, 262)
	await follow_road(268)
	armour0 = g.armor
	await go_to(46, bz - 20, {"tol": 3.0, "timeout": 40.0})
	await go_to(46, bz + 40, {"tol": 3.0, "timeout": 40.0, "until": func(q): return q.urge != "river" and q.z > bz + 20})
	await shot("33-ford")
	await flush("ford")
	check("the ford is safe", g.armor == armour0 and ("ford" in g.deeds) and st.sink < 0.01)
	print("RIVER TEST: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))


func windmill() -> void:
	# Do what he asks: charge the giant until it wins.
	await start(1, 119)
	await follow_road(124)
	await sleep(1.2)
	for i in 12:
		if state().mode != "play":
			break
		await go_to(40 - 3.5, 150 + (3 if i % 2 else -3), {"tol": 1.0, "timeout": 6.0})
		release()
		await sleep(1.5)
		if i == 1:
			await shot("40-windmill-hit")
		await flush("windmill pass %d" % i)
	await sleep(3.5)
	await shot("41-failed")
	await flush("after windmill")


func misc() -> void:
	# Eating, bucking, whinny to hurry him, pause menu.
	await start(0)
	var food := []
	for it in g.level.interactables:
		if not it.used:
			food.append(it)
	food.sort_custom(func(a, b): return Vector2(a.x, a.z - 2).length() < Vector2(b.x, b.z - 2).length())
	print("    nearest food: ", food[0].kind, " at ", food[0].x, ",", food[0].z)
	keys({"forward": true, "gallop": true})
	await sleep(0.9)
	release()
	await go_to(food[0].x, food[0].z, {"tol": maxf(0.8, food[0].r * 0.6), "timeout": 20.0})
	release()
	await sleep(0.5)
	await shot("50-eat-prompt")
	await press("interact")
	await sleep(1.2)
	await shot("51-eating")
	await sleep(2.5)
	await flush("ate")
	keys({"buck": true})
	await sleep(1.5)
	release()
	await shot("52-bucked")
	await flush("bucked")
	await sleep(2.5)
	await shot("53-knight-down")
	await press("whinny")
	for i in 20:
		if state().mounted:
			break
		await sleep(1.0)
	await shot("54-remounted")
	await flush("remounted")
	await press("pause")
	await sleep(0.7)
	await shot("55-pause")
	await flush("paused")


func bridge() -> void:
	var lv = g.level
	var bz: float = lv.bridge_z
	await start(2, 283)
	await sleep(0.5)
	await go_to(0, bz - 14, {"tol": 1.5, "timeout": 30.0})
	await flush("before bridge")
	var jumped := [false]
	await go_to(0, bz + 14, {"gallop": true, "tol": 2.0, "timeout": 12.0, "on_tick": func(s):
		if not jumped[0] and s.z > bz - 1.75 - 2.4:
			jumped[0] = true
			await press("jump")
			print("    JUMP pressed")})
	await shot("18-after-bridge")
	await flush("bridge")


# ------------------------------------------------------------------ the mouse and the camera

var _fails := 0


func check(name: String, ok: bool, detail: String = "") -> void:
	if not ok:
		_fails += 1
	print("    %s %s%s" % ["ok  " if ok else "FAIL", name, ("  (" + detail + ")") if detail != "" else ""])


func mouse_button(button: int, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = down
	ev.position = Vector2(800, 450)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame


func mouse_wheel(notches: int) -> void:
	for i in absi(notches):
		await mouse_button(MOUSE_BUTTON_WHEEL_UP if notches < 0 else MOUSE_BUTTON_WHEEL_DOWN, true)


func mouse_move(dx: float, dy: float, frames: int = 12) -> void:
	for i in frames:
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(dx / frames, dy / frames)
		ev.screen_relative = ev.relative
		ev.position = Vector2(800, 450)
		ev.global_position = ev.position
		Input.parse_input_event(ev)
		await get_tree().process_frame
	# Events are delivered on the following frame.
	await get_tree().process_frame
	await get_tree().process_frame


func off(a: float, b: float) -> float:
	return absf(wrap_pi(a - b))


## The camera, the mouse and the direction keys, driven with pretend mouse and key events.
func mouse() -> void:
	# A quiet stretch after the windmill: nothing there tugs at the reins.
	await start(2, 212)
	var p = g.player
	var c = g.cam
	await sleep(0.5)
	# (Sir Osric may already be hauling the horse's head round a little.)
	check("starts behind the horse", off(c.yaw, p.yaw) < 0.3, "off by %.2f" % off(c.yaw, p.yaw))

	# Left drag: the view turns, the horse does not.
	var yaw0: float = p.yaw
	var cam0: float = c.yaw
	var pitch0: float = c.pitch
	await mouse_button(MOUSE_BUTTON_LEFT, true)
	await mouse_move(300, 60)
	check("left drag hides the pointer", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	check("left drag turns the view", absf(wrap_pi(c.yaw - cam0) + 300 * 0.0042) < 0.05, "turned %.2f" % wrap_pi(c.yaw - cam0))
	check("left drag tilts the view", absf(c.pitch - pitch0 - 60 * 0.0042) < 0.03, "tilt %.2f" % (c.pitch - pitch0))
	check("left drag leaves the horse alone", off(p.yaw, yaw0) < 0.01)
	await shot("m1-left-drag")
	await mouse_button(MOUSE_BUTTON_LEFT, false)
	check("letting go shows the pointer", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	await sleep(1.0)
	check("standing still, the view stays where it was put", off(c.yaw, cam0 - 300 * 0.0042) < 0.05)

	# Ride on: the view comes round behind.
	keys({"forward": true})
	await sleep(2.2)
	check("riding on, the view swings back behind", off(c.yaw, p.yaw) < 0.12, "off by %.2f" % off(c.yaw, p.yaw))
	release()
	await sleep(0.8)

	# Direction keys are read against the view: "left" heads for the left of the
	# screen, and the view is not dragged round with the horse.
	yaw0 = p.yaw
	cam0 = c.yaw
	var from := Vector2(p.x, p.z)
	keys({"left": true})
	await sleep(0.6)
	var swung: float = wrap_pi(p.yaw - yaw0)
	check("left key turns the horse to the left of the view", swung > 0.9 and p.speed > 0.5, "turned %.2f, speed %.1f" % [swung, p.speed])
	check("the view only follows gently", off(c.yaw, cam0) < 0.6 * swung, "view turned %.2f" % off(c.yaw, cam0))
	await sleep(0.5)
	var went := Vector2(p.x, p.z) - from
	check("and the horse has gone left", went.dot(Vector2(cos(cam0), -sin(cam0))) > 1.0, "%.2f m left" % went.dot(Vector2(cos(cam0), -sin(cam0))))
	release()
	await sleep(0.6)
	# Forward again: the horse comes back to where the view looks.
	keys({"forward": true})
	await sleep(2.5)
	check("forward heads where the view looks", off(c.yaw, p.yaw) < 0.12, "off by %.2f" % off(c.yaw, p.yaw))
	release()
	await sleep(0.9)
	# Straight back: stop, then back up, without turning.
	yaw0 = p.yaw
	keys({"back": true})
	await sleep(1.4)
	# (Unless Sir Osric is hauling on the reins just then: that turns the horse whatever it does.)
	check("back alone backs up straight", p.speed < -0.8 and (off(p.yaw, yaw0) < 0.05 or p.tug.active), "speed %.1f, turned %.2f" % [p.speed, off(p.yaw, yaw0)])
	release()
	await sleep(0.7)
	# Back and a side: come right round.
	yaw0 = p.yaw
	keys({"back": true, "right": true})
	await sleep(0.7)
	check("back + right turns the horse round to the right", wrap_pi(p.yaw - yaw0) < -1.2 and p.speed > 0.5, "turned %.2f" % wrap_pi(p.yaw - yaw0))
	keys({"forward": true})
	await sleep(2.5)
	release()
	await sleep(0.9)

	# Right drag: the horse comes round to face the view.
	cam0 = c.yaw
	await mouse_button(MOUSE_BUTTON_RIGHT, true)
	await mouse_move(-250, 0)
	await sleep(0.6)
	check("right drag turns the view", absf(wrap_pi(c.yaw - cam0) - 250 * 0.0042) < 0.05, "turned %.2f" % wrap_pi(c.yaw - cam0))
	check("horse faces where the view looks", off(c.yaw, p.yaw) < 0.05)
	# Sidestep while steering.
	var before := Vector2(p.x, p.z)
	keys({"right": true})
	await sleep(0.9)
	var moved := Vector2(p.x, p.z) - before
	var right_dir := Vector2(-cos(p.yaw), sin(p.yaw))
	check("turn key sidesteps while steering", moved.dot(right_dir) > 1.0 and off(p.yaw, c.yaw) < 0.05, "moved %.2f m right" % moved.dot(right_dir))
	release()
	await sleep(0.4)
	# Both buttons: walk on.
	await mouse_button(MOUSE_BUTTON_LEFT, true)
	await sleep(1.2)
	check("both buttons walk on", p.speed > 3.0, "speed %.1f" % p.speed)
	await mouse_button(MOUSE_BUTTON_LEFT, false)
	await mouse_button(MOUSE_BUTTON_RIGHT, false)
	await sleep(1.0)
	check("and stop when let go", absf(p.speed) < 0.3, "speed %.1f" % p.speed)

	# Wheel.
	var d0: float = c.want_dist
	await mouse_wheel(-3)
	await sleep(0.6)
	check("wheel up zooms in", c.want_dist < d0 * 0.75 and absf(c.dist - c.want_dist) < 0.3, "%.1f -> %.1f" % [d0, c.want_dist])
	await shot("m2-zoomed-in")
	await mouse_wheel(9)
	await sleep(0.8)
	check("wheel down zooms out", c.want_dist > d0 * 1.5, "now %.1f" % c.want_dist)
	await shot("m3-zoomed-out")
	await mouse_wheel(40)
	await sleep(0.3)
	check("zoom stops at its limit", c.want_dist <= 24.01)
	await mouse_wheel(-12)
	await sleep(0.8)

	# Keep going.
	await press("autorun")
	await sleep(1.2)
	check("keep-going key walks on", p.speed > 3.0 and p.autorun)
	keys({"back": true})
	await sleep(0.3)
	check("pulling back cancels it", not p.autorun)
	await sleep(1.0)
	release()
	await sleep(0.5)

	# The camera never sinks into the ground.
	await mouse_button(MOUSE_BUTTON_LEFT, true)
	await mouse_move(0, -500)
	await mouse_button(MOUSE_BUTTON_LEFT, false)
	await sleep(0.5)
	var cp: Vector3 = g.gfx.camera.global_position
	check("looking up from below keeps the camera above ground", cp.y > g.terrain.height(cp.x, cp.z) + 0.3 and c.reach < c.dist - 0.5, "reach %.1f of %.1f" % [c.reach, c.dist])
	await shot("m4-low")
	await mouse_button(MOUSE_BUTTON_LEFT, true)
	await mouse_move(0, 700)
	await mouse_button(MOUSE_BUTTON_LEFT, false)
	await sleep(0.5)
	check("looking down from above", c.pitch > 1.4 and absf(c.reach - c.dist) < 0.2)
	await shot("m5-high")

	# A menu takes the mouse back.
	await mouse_button(MOUSE_BUTTON_RIGHT, true)
	await mouse_move(40, 0)
	g.pause()
	await sleep(0.3)
	check("pausing mid-drag frees the pointer", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and not Controls.rmb)
	await shot("m6-paused")
	g.resume()
	await sleep(0.3)
	print("MOUSE TEST: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))


## The kick chooses its own end: facing the gate it is the front hooves.
func strike() -> void:
	await start(0)
	var p = g.player
	await go_to(0.0, 19.6, {"tol": 0.5, "timeout": 20.0})
	release()
	await sleep(0.6)
	check("facing the gate", cos(p.yaw) > 0.8, "yaw %.2f" % p.yaw)
	g.debug_shot([p.x + 6.5, p.y + 1.8, p.z + 1.0], [p.x, p.y + 1.5, p.z + 1.0])
	await sleep(0.2)
	Input.action_press("kh_kick")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("kh_kick")
	await sleep(0.2)
	check("it is a front strike", p.kick_front and p.horse.action == "strike")
	await shot("s1-rear")
	await sleep(0.13)
	await shot("s2-strike")
	await sleep(0.6)
	check("the gate flew open", g.level.gate.open and ("gate" in g.deeds))
	await shot("s3-open")
	g.debug_shot(null)
	# With nothing about, a kick is still a kick.
	await go_to(0.0, 30.0, {"tol": 1.0, "timeout": 20.0})
	release()
	await sleep(0.5)
	await press("kick")
	await sleep(0.1)
	check("nothing near: back hooves", not p.kick_front and p.horse.action == "kick")
	# A clean jump over the paddock fence earns a little glory.
	g.debug_start(0)
	await sleep(2.6)
	var glory0: int = g.glory
	await go_to(9.0, 14.0, {"tol": 1.0, "timeout": 20.0})
	keys({"forward": true, "gallop": true})
	var t := 0.0
	while t < 4.0 and p.z < 21.0:
		await sleep(0.05)
		t += 0.05
	await press("jump")
	await sleep(1.6)
	release()
	await sleep(0.5)
	check("a clean leap over the fence is rewarded", g.stats.leaps >= 1 and g.glory > glory0, "leaps %d glory %d -> %d at z %.1f" % [g.stats.leaps, glory0, g.glory, p.z])
	print("STRIKE TEST: %s" % ("all passed" if _fails == 0 else "%d FAILED" % _fails))

