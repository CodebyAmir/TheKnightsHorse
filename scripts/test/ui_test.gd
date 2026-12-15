# Interface test: the HUD, every menu screen, and input.
#
# Logic (no window):
#   godot --headless --path . res://test/ui_test.tscn -- --ephemeral
# Pictures (one PNG per screen into a folder):
#   godot --path . --windowed --resolution 1600x900 --position 3000,200 res://test/ui_test.tscn \
#       -- --ephemeral --windowed --shots=D:/TheKnightsHorse/shots/ui
#   add  --only=title,settings-video  to take just those;  --tag=small  to suffix the file names.
extends Node3D

const HudM = preload("res://scripts/ui/hud.gd")
const MenusM = preload("res://scripts/ui/menus.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const B = preload("res://scripts/gfx/build.gd")

var hud
var menus
var shots_dir := ""
var only: Array = []
var tag := ""
var calls: Array = []
var fails := 0
var checks := 0


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.substr(8)
		elif a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
		elif a.begins_with("--tag="):
			tag = "-" + a.substr(6)
	_scene()
	hud = HudM.Hud.new()
	add_child(hud)
	var handlers := {}
	for k in ["new_game", "continue_game", "resume", "retry", "restart", "to_title"]:
		var key: String = k
		handlers[key] = func(): calls.append(key)
	menus = MenusM.Menus.new(handlers)
	add_child(menus)
	await _frames(3)
	print("canvas ", get_viewport().get_visible_rect().size, "  window ", get_window().size, "  zoom ", Kit.ui_zoom(get_viewport()))
	if shots_dir == "":
		await _logic()
		print("RESULT: %d checks, %d failed" % [checks, fails])
	else:
		DirAccess.make_dir_recursive_absolute(shots_dir)
		await _shots()
	get_tree().quit()


# A plain little world so there is something to blur and to read text against.
func _scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = B.col(0xa9c9e6)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = B.col(0xcfe6ff)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.5
	add_child(sun)
	sun.look_at_from_position(Vector3(-0.48, 0.78, -0.4) * 30.0, Vector3.ZERO)
	var cam := Camera3D.new()
	cam.fov = 62
	add_child(cam)
	cam.look_at_from_position(Vector3(0, 3.4, -10), Vector3(0, 1.2, 0))
	var g := B.GeoBuilder.new(5)
	g.box(120, 0.2, 120, 0x7fb24f, 0, -0.1, 0)
	g.box(3, 1.6, 2.4, 0xe8dcc0, -5, 0.8, 4)
	g.roof(3.4, 1.3, 2.8, 0xa04a3a, -5, 1.6, 4)
	for i in 14:
		g.cyl(0.14, 0.18, 1.2, 0x6b4a2e, -9.0 + i * 2.6 + sin(i * 2.1), 0.6, 9 + sin(i * 1.3) * 5.0)
		g.blob(1.0, 0x3f8f3a, -9.0 + i * 2.6 + sin(i * 2.1), 2.0, 9 + sin(i * 1.3) * 5.0, i)
	g.box(1.0, 1.5, 2.2, 0xc8a05a, 0, 1.0, 0)
	g.box(0.7, 1.0, 0.7, 0x8c2f39, 0, 2.2, -0.2)
	g.box(0.4, 0.4, 0.4, 0x8a8f99, 0, 2.9, -0.2)
	add_child(g.mesh())


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s%s.png" % [shots_dir, name, tag]
	print("shot ", path, " ", img.get_size(), " err=", img.save_png(path))


func _want(name: String) -> bool:
	return only.is_empty() or name in only


# ------------------------------------------------------------------ pictures

func _hud_play() -> void:
	var vis := get_viewport().get_visible_rect().size
	hud.show_(true)
	hud.letterbox(false)
	hud.set_armor(3, 5, false)
	hud.set_glory(45, 0)
	hud.set_stamina(62, false)
	hud.set_objective("Carry Sir Osric to Lower Puddle")
	hud.set_distance(382)
	hud.set_tug({"angle": -0.55, "strength": 0.8, "label": "the \"giant\"", "danger": true, "time01": 0.7, "resisting": 0.0})
	hud.set_prompt({"key": "E", "text": "Have a drink", "progress": 0.45})
	hud.toast("+5 Glory · Routed a brood of cockatrices", "good")
	hud.toast("-8 Glory · Bucked him off", "bad")
	hud.toast("Stamina restored · apple", "info")
	hud.clear_hints()
	hud.hint("gallop", "Hold [b]Shift[/b] to gallop. It burns stamina: the horseshoe bar. Apples bring it back.", 9)
	hud.marker("urge", {"x": vis.x * 0.44, "y": vis.y * 0.2, "behind": false, "kind": "danger", "label": "He wants this", "dist": 33.4})
	hud.marker("safe", {"x": vis.x + 300.0, "y": vis.y * 0.45, "behind": false, "kind": "safe", "label": "A safer giant", "dist": 48.0})
	hud.marker("goal", {"x": vis.x * 0.75, "y": 500.0, "behind": true, "kind": "goal", "label": "Lower Puddle", "dist": 380.0})
	var line := "A GIANT! Four arms and no manners! Stand fast, noble steed, for today we add a giant to the chronicle, and possibly a second one if time allows. CHARGE!"
	hud.view.show_line("knight", "Sir Osric", line)
	hud.view.reveal(118)
	hud.set_fps(60)


func _hud_reset() -> void:
	hud.show_(false)
	hud.set_tug(null)
	hud.set_prompt(null)
	hud.clear_hints()
	hud.view.hide_line()
	hud.letterbox(false)
	hud.skip_hint(false)
	hud.set_fps(null)
	for id in ["urge", "safe", "goal"]:
		hud.marker(id, null)


func _shots() -> void:
	Settings.progress = Settings.DEFAULT_PROGRESS.duplicate(true)
	Controls.gameplay = false

	if _want("hud-play"):
		_hud_play()
		await _wait(0.9)
		await _shot("hud-play")
	if _want("hud-alt"):
		_hud_play()
		hud.set_armor(1, 5, true)
		hud.set_glory(18, -8)
		hud.set_stamina(4, true)
		hud.set_objective("Get Sir Osric back in the saddle before the brigands notice that he has fallen off again")
		hud.set_distance(0)
		hud.set_tug({"angle": 0.9, "strength": 0.3, "label": "the windmill", "danger": false, "time01": -1.0, "resisting": 0.6})
		hud.set_prompt({"key": "", "text": "Stand still so he can climb on"})
		hud.clear_hints()
		hud.hint("move", "[b]%s[/b] to move, or [kbd]↑[/kbd] [kbd]←[/kbd] [kbd]↓[/kbd] [kbd]→[/kbd]. Press [kbd]Space[/kbd] to jump the [lb]fence[rb]. You are the horse." % Controls.move_label())
		Settings.set_value("subtitle_size", "large")
		Settings.set_value("subtitle_bg", false)
		hud.apply_settings()
		hud.view.show_line("horse", "Pudding", "He has fallen off again. I shall stand here and look surprised.")
		hud.view.reveal(999)
		hud.banner("Checkpoint", "The Shrine of Saint Wobble")
		hud.flash("hurt")
		await _wait(0.5)
		await _shot("hud-alt")
		Settings.set_value("subtitle_size", "medium")
		Settings.set_value("subtitle_bg", true)
		hud.apply_settings()
		await _wait(3.2)
	if _want("hud-contrast"):
		_hud_play()
		Settings.set_value("high_contrast", true)
		Settings.set_value("subtitle_size", "small")
		hud.apply_settings()
		hud.set_prompt({"key": "B", "text": "Bucking him off…", "progress": 0.7})
		hud.view.show_line("npc", "Miller", "Oi! That is my windmill, that is. It has never hurt nobody.")
		hud.view.reveal(999)
		hud.toast("+5 Glory · Slew a giant (lesser)", "good")
		await _wait(0.6)
		await _shot("hud-contrast")
		Settings.set_value("high_contrast", false)
		Settings.set_value("subtitle_size", "medium")
		hud.apply_settings()
		await _wait(3.4)
	if _want("hud-story"):
		_hud_reset()
		hud.letterbox(true)
		hud.chapter("Chapter One", "A Road, Mostly Downhill")
		hud.skip_hint(true)
		hud.view.show_line("horse", "Pudding", "My name is Pudding. It is painted on the stable door, so it must be true.")
		hud.view.reveal(34)
		await _wait(1.3)
		await _shot("hud-story")
		await _wait(4.2)
	_hud_reset()
	await _frames(2)

	if _want("title"):
		menus.show_title()
		await _wait(1.0)
		await _shot("title")
	if _want("title-save"):
		Settings.progress.merge({"has_save": true, "checkpoint": 2, "completed": true, "best_stars": 2, "best_glory": 81, "best_time": 247.0}, true)
		menus.close()
		menus.show_title()
		await _wait(1.0)
		await _shot("title-save")
		Settings.progress = Settings.DEFAULT_PROGRESS.duplicate(true)
	if _want("help"):
		menus.show_title()
		menus._push("help")
		await _wait(0.6)
		await _shot("help")
	for tab in ["game", "video", "audio", "access", "controls"]:
		if _want("settings-" + tab):
			menus.show_title()
			menus._tab = tab
			menus._push("settings")
			await _frames(3)
			# Put the focus on a row so the description shows.
			if tab != "controls":
				menus._items[6].grab_focus()
			await _wait(0.6)
			await _shot("settings-" + tab)
	if _want("rebind"):
		menus.show_title()
		menus._tab = "controls"
		menus._push("settings")
		await _frames(3)
		menus._start_rebind("kick", 1)
		await _wait(0.6)
		await _shot("rebind")
		Controls.cancel_capture()
		menus._rebinding = null
	if _want("settings-contrast"):
		Settings.set_value("high_contrast", true)
		menus.show_title()
		menus._tab = "access"
		menus._push("settings")
		await _frames(3)
		menus._items[7].grab_focus()
		await _wait(0.6)
		await _shot("settings-contrast")
		Settings.set_value("high_contrast", false)
	if _want("credits"):
		menus.show_title()
		menus._push("credits")
		await _wait(0.6)
		await _shot("credits")
	if _want("pause"):
		_hud_play()
		menus.show_pause()
		await _wait(0.6)
		await _shot("pause")
	if _want("confirm"):
		_hud_play()
		menus.show_pause()
		menus._ask("Return to the last shrine?", "You will lose progress made since then.", "Go back", func(): pass)
		await _wait(0.6)
		await _shot("confirm")
	_hud_reset()
	if _want("failed"):
		menus.show_failed("Sir Osric has been defeated by a windmill.")
		await _wait(0.6)
		await _shot("failed")
	if _want("results"):
		hud.letterbox(true)
		menus.show_results({
			"stars": 3, "glory": 94, "armor": 4, "armor_max": 5, "time": 97.0, "apples": 0, "bucks": 1, "kicks": 6,
			"deeds": [
				{"official": "Broke an enchanted gate with a single stern look", "actual": "Pudding kicked a latch"},
				{"official": "Routed a brood of cockatrices", "actual": "Jogged through some chickens"},
				{"official": "Slew a giant (lesser)", "actual": "Knocked over a scarecrow"},
				{"official": "Flew across a bottomless chasm", "actual": "Pudding jumped a hole in a bridge"},
				{"official": "Defeated three brigands in single combat", "actual": "Pudding kicked them"},
				{"official": "Tore down the brigands’ fortress", "actual": "Pudding kicked some sticks"},
			],
		})
		await _wait(2.2)
		await _shot("results")
	if _want("results-plain"):
		menus.show_results({"stars": 1, "glory": 22, "armor": 1, "armor_max": 5, "time": 612.0, "apples": 7, "bucks": 4, "kicks": 0, "deeds": []})
		await _wait(1.6)
		await _shot("results-plain")
	if _want("help-pad"):
		hud.letterbox(false)
		Controls._set_device("pad")
		menus.show_title()
		menus._push("help")
		await _wait(0.6)
		await _shot("help-pad")
		Controls._set_device("kb")
	menus.close()


# ------------------------------------------------------------------ logic

func _check(name: String, ok: bool, extra = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s %s" % ["ok  " if ok else "FAIL", name, str(extra)])


func _act(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(2)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(1)


func _key(key: Key, down := true) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.keycode = key
	ev.pressed = down
	Input.parse_input_event(ev)


func _focus_id() -> String:
	var f := get_viewport().gui_get_focus_owner()
	return str(f.id) if f != null and "id" in f else "<none>"


func _has_key(action: String, key: Key) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventKey and e.physical_keycode == key:
			return true
	return false


func _logic() -> void:
	# --- Controls: the InputMap built from the bindings
	_check("kh_forward has W and Up", _has_key("kh_forward", KEY_W) and _has_key("kh_forward", KEY_UP))
	_check("kh_gallop has Shift", _has_key("kh_gallop", KEY_SHIFT))
	_check("kh_pause has Escape and P", _has_key("kh_pause", KEY_ESCAPE) and _has_key("kh_pause", KEY_P))
	var has_mouse := false
	var has_pad := false
	for e in InputMap.action_get_events("kh_kick"):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			has_mouse = true
		if e is InputEventJoypadButton and e.button_index == JOY_BUTTON_X:
			has_pad = true
	# The left button is the camera now, so it must not also kick.
	_check("kh_kick has pad X and no mouse button", has_pad and not has_mouse)
	_check("ui_up accepts W", _has_key("ui_up", KEY_W))
	_check("labels", Controls.label("jump") == "Space" and Controls.move_label() == "W A S D" and Controls.key_label("Up") == "↑" and Controls.key_label("MouseLeft") == "Left click" and Controls.label("pause") == "Esc",
		[Controls.label("jump"), Controls.move_label(), Controls.label("pause")])

	# --- pressed / down through Input.action_press
	Controls.gameplay = true
	await _frames(1)
	Input.action_press("kh_jump")
	_check("down right away", Controls.down("jump"))
	await _frames(1)
	_check("pressed for one frame", Controls.pressed("jump") and Controls.down("jump") and Controls.any_pressed())
	await _frames(1)
	_check("then not pressed, still down", not Controls.pressed("jump") and Controls.down("jump"))
	Input.action_release("kh_jump")
	await _frames(1)
	_check("released", not Controls.down("jump") and not Controls.pressed("jump"))
	Input.action_press("kh_right")
	Input.action_press("kh_forward")
	await _frames(1)
	_check("move vector", Controls.move_x == 1.0 and Controls.move_y == 1.0, [Controls.move_x, Controls.move_y])
	Controls.gameplay = false
	await _frames(1)
	_check("menus open: actions idle", not Controls.down("forward") and Controls.move_x == 0.0 and Controls.move_y == 0.0)
	Input.action_release("kh_right")
	Input.action_release("kh_forward")
	Input.action_press("kh_jump")
	Input.action_press("kh_pause")
	await _frames(1)
	_check("menus open: only pause reads", Controls.pressed("pause") and not Controls.pressed("jump") and not Controls.down("jump"))
	Input.action_release("kh_jump")
	Input.action_release("kh_pause")
	await _frames(2)

	# --- real key and mouse events
	Controls.gameplay = true
	_key(KEY_SPACE)
	await _frames(2)
	_check("Space key presses jump", Controls.pressed("jump") or Controls.down("jump"), [Controls.pressed("jump"), Controls.down("jump")])
	_key(KEY_SPACE, false)
	await _frames(2)
	_check("Space released", not Controls.down("jump"))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_RIGHT
	mb.pressed = true
	mb.position = Vector2(800, 450)
	Input.parse_input_event(mb)
	await _frames(2)
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(812, 455)
	mm.relative = Vector2(12, 5)
	mm.screen_relative = Vector2(12, 5)
	Input.parse_input_event(mm)
	await _frames(1)
	var saw_look: bool = Controls.look_dx == 12.0 and Controls.look_dy == 5.0
	if not saw_look:
		await _frames(1)
		saw_look = Controls.look_dx == 12.0 and Controls.look_dy == 5.0
	_check("right-drag looks", saw_look, [Controls.look_dx, Controls.look_dy])
	await _frames(2)
	_check("look resets", Controls.look_dx == 0.0)
	var mu := InputEventMouseButton.new()
	mu.button_index = MOUSE_BUTTON_RIGHT
	mu.pressed = false
	mu.position = Vector2(812, 455)
	Input.parse_input_event(mu)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = Vector2(800, 450)
	Input.parse_input_event(wheel)
	await _frames(1)
	var saw_zoom: bool = Controls.zoom_delta == 1.0
	if not saw_zoom:
		await _frames(1)
		saw_zoom = Controls.zoom_delta == 1.0
	_check("wheel zooms out", saw_zoom, Controls.zoom_delta)
	Controls.gameplay = false
	await _frames(2)

	# --- title: focus moves and activates
	menus.show_title()
	await _frames(3)
	_check("title open", menus.is_open() and menus.current() == "title")
	_check("title focus on New Game", _focus_id() == "new", _focus_id())
	await _act("ui_down")
	_check("down -> How to Play", _focus_id() == "help", _focus_id())
	await _act("ui_down")
	_check("down -> Settings", _focus_id() == "settings", _focus_id())
	await _act("ui_up")
	_check("up -> How to Play", _focus_id() == "help", _focus_id())
	await _act("ui_accept")
	_check("accept opens help", menus.current() == "help", menus.current())
	_check("help focus on Back", _focus_id() == "back", _focus_id())
	await _act("ui_right")
	_check("right -> Change controls", _focus_id() == "rebind", _focus_id())
	await _act("ui_cancel")
	_check("cancel returns to title", menus.current() == "title", menus.current())
	_check("focus remembered", _focus_id() == "help", _focus_id())
	await _act("ui_up")
	await _act("ui_accept")
	_check("New Game calls the handler", calls == ["new_game"], calls)
	calls.clear()

	# --- settings through the keyboard
	await _act("ui_down")
	await _act("ui_down")
	await _act("ui_accept")
	_check("settings open", menus.current() == "settings", menus.current())
	_check("focus on first tab", _focus_id() == "tab-game", _focus_id())
	await _act("ui_down")
	_check("down -> Difficulty row", _focus_id() == "row-difficulty", _focus_id())
	await _act("ui_right")
	_check("right -> stubborn", Settings.values.difficulty == "stubborn", Settings.values.difficulty)
	await _act("ui_left")
	await _act("ui_left")
	_check("left twice -> gentle", Settings.values.difficulty == "gentle", Settings.values.difficulty)
	await _act("ui_accept")
	_check("accept cycles -> standard", Settings.values.difficulty == "standard", Settings.values.difficulty)
	await _act("ui_down")
	_check("down -> Hints row", _focus_id() == "row-hints", _focus_id())
	await _act("ui_accept")
	_check("accept flips hints off", Settings.values.hints == false)
	await _act("ui_right")
	_check("right turns hints on", Settings.values.hints == true)
	await _act("ui_down")
	await _act("ui_down")
	await _act("ui_down")
	_check("down x3 -> Camera speed", _focus_id() == "row-cam_sensitivity", _focus_id())
	await _act("ui_right")
	_check("slider right -> 1.1", is_equal_approx(Settings.values.cam_sensitivity, 1.1), Settings.values.cam_sensitivity)
	await _act("ui_left")
	await _act("ui_left")
	_check("slider left x2 -> 0.9", is_equal_approx(Settings.values.cam_sensitivity, 0.9), Settings.values.cam_sensitivity)
	for i in 5:
		await _act("ui_up")
	_check("up to the tabs lands on the selected one", _focus_id() == "tab-game", _focus_id())
	await _act("ui_right")
	await _act("ui_accept")
	_check("Video tab chosen", menus._tab == "video" and _focus_id() == "tab-video", [menus._tab, _focus_id()])
	await _act("ui_down")
	_check("down -> Fullscreen row", _focus_id() == "row-fullscreen", _focus_id())
	var before: bool = Settings.values.fullscreen
	await _act("ui_accept")
	_check("fullscreen setting flips", Settings.values.fullscreen != before)
	for i in 6:
		await _act("ui_down")
	_check("down past the rows -> Done", _focus_id() == "back", _focus_id())
	await _act("ui_right")
	_check("right -> Reset", _focus_id() == "reset", _focus_id())
	await _act("ui_accept")
	_check("reset asks first", menus.current() == "confirm" and _focus_id() == "no", [menus.current(), _focus_id()])
	await _act("ui_right")
	await _act("ui_accept")
	_check("reset done", menus.current() == "settings" and Settings.values.cam_sensitivity == 1.0 and Settings.values.fullscreen == true, [menus.current(), Settings.values.cam_sensitivity])

	# --- mouse: click a segment, drag nothing, click a tab
	await _frames(2)
	var tab_c: Control = null
	for it in menus._items:
		if it.id == "tab-controls":
			tab_c = it
	# Mouse events arrive in window pixels; the canvas is stretched over the window.
	var at: Vector2 = get_viewport().get_final_transform() * (tab_c.get_global_transform() * (tab_c.size * 0.5))
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.position = at
		click.global_position = at
		Input.parse_input_event(click)
		await _frames(2)
	_check("mouse click opens the Controls tab", menus._tab == "controls", menus._tab)

	# --- rebinding
	await _act("ui_down")
	_check("down -> first key of Move forward", _focus_id() == "bind-forward-0", _focus_id())
	await _act("ui_accept")
	_check("waiting for a key", menus._rebinding != null and Controls._capture != null)
	_key(KEY_K)
	await _frames(2)
	_key(KEY_K, false)
	await _frames(2)
	_check("K bound to forward (slot 1), Up kept", Settings.values.bindings.forward == ["K", "Up"], Settings.values.bindings.forward)
	_check("InputMap follows", _has_key("kh_forward", KEY_K) and _has_key("kh_forward", KEY_UP) and not _has_key("kh_forward", KEY_W))
	_check("still in settings, focus kept", menus.current() == "settings" and _focus_id() == "bind-forward-0", [menus.current(), _focus_id()])
	await _act("ui_right")
	_check("right -> second key", _focus_id() == "bind-forward-1", _focus_id())
	await _act("ui_accept")
	_key(KEY_ESCAPE)
	await _frames(2)
	_key(KEY_ESCAPE, false)
	await _frames(2)
	_check("Esc cancels the rebind and nothing else", menus.current() == "settings" and menus._rebinding == null and Settings.values.bindings.forward == ["K", "Up"], [menus.current(), Settings.values.bindings.forward])
	await _act("ui_accept")
	_key(KEY_S)
	await _frames(2)
	_key(KEY_S, false)
	await _frames(2)
	_check("S taken from 'back' for forward's second key", Settings.values.bindings.forward == ["K", "S"] and Settings.values.bindings.back == ["Down"], [Settings.values.bindings.forward, Settings.values.bindings.back])
	await _act("ui_right")
	_check("right -> next column", _focus_id() == "bind-back-0", _focus_id())
	await _act("ui_down")
	_check("down keeps the column", _focus_id() == "bind-right-0", _focus_id())
	for i in 6:
		await _act("ui_down")
	_check("down past the grid -> Done", _focus_id() == "back", _focus_id())
	await _act("ui_up")
	_check("up -> last row of the grid", _focus_id() == "bind-pause-0", _focus_id())
	await _act("ui_down")
	await _act("ui_right")
	await _act("ui_accept")
	_check("Reset controls", Settings.values.bindings.forward == ["W", "Up"] and _has_key("kh_forward", KEY_W), Settings.values.bindings.forward)
	await _act("ui_cancel")
	_check("cancel leaves settings", menus.current() == "title", menus.current())

	# --- pause, confirm, failed, results
	menus.show_pause()
	await _frames(3)
	_check("pause focus on Resume", _focus_id() == "resume", _focus_id())
	await _act("ui_down")
	await _act("ui_accept")
	_check("Back to last shrine asks", menus.current() == "confirm", menus.current())
	await _act("ui_right")
	await _act("ui_accept")
	_check("confirm calls retry", calls == ["retry"], calls)
	calls.clear()
	menus.show_pause()
	await _frames(3)
	await _act("ui_cancel")
	_check("Esc on pause resumes", calls == ["resume"], calls)
	calls.clear()
	menus.show_failed("Sir Osric has been defeated by a windmill.")
	await _frames(3)
	_check("failed screen", menus.current() == "failed" and _focus_id() == "retry", [menus.current(), _focus_id()])
	await _act("ui_accept")
	_check("Try again calls retry", calls == ["retry"], calls)
	calls.clear()
	menus.show_results({"stars": 2, "glory": 70, "armor": 3, "armor_max": 5, "time": 300.0, "apples": 2, "bucks": 0, "kicks": 1,
		"deeds": [{"official": "Slew a giant [lesser]", "actual": "Knocked over a scarecrow"}]})
	await _frames(3)
	_check("results screen", menus.current() == "results" and _focus_id() == "again", [menus.current(), _focus_id()])
	await _act("ui_right")
	await _act("ui_accept")
	_check("Title screen calls to_title", calls == ["to_title"], calls)
	menus.close()
	await _frames(2)
	_check("closed", not menus.is_open() and menus.current() == null)

	# --- HUD
	_check("escape_bb", HudM.escape_bb("a [b] c") == "a [lb]b] c", HudM.escape_bb("a [b] c"))
	_hud_play()
	await _frames(3)
	_check("hint shown", hud._hint.visible and hud._hint_id == "gallop")
	hud.hint("gate", "The gate is shut.")
	_check("standing hint waits for a timed one", hud._hint_id == "gallop")
	hud.hint("gallop", "again", 9)
	_check("timed hints show once", hud._hint_html != "again")
	hud.drop_hint("gallop")
	_check("drop_hint", not hud._hint.visible)
	hud.hint("gate", "The gate is shut.")
	_check("standing hint", hud._hint.visible and hud._hint_id == "gate")
	hud.hint("gate", null)
	_check("cleared with null", not hud._hint.visible)
	hud.hint("quick", "Short one", 0.2)
	await _wait(0.4)
	_check("timed hint goes by itself", not hud._hint.visible)
	_check("subtitle typed", hud._sub.visible and hud._sub_text.visible_chars == 118)
	hud.view.hide_line()
	_check("subtitle hidden", not hud._sub.visible)
	_check("toasts capped", hud._toasts.size() == 3)
	for i in 4:
		hud.toast("Toast %d" % i, "info")
	_check("at most four toasts", hud._toasts.size() == 4)
	var t0 := Time.get_ticks_msec()
	await hud.fade(true, 0.3)
	var took := Time.get_ticks_msec() - t0
	_check("fade waits for its time", took >= 280 and hud._fade.modulate.a > 0.99, took)
	await hud.fade(false, 0.1)
	_check("fade back", hud._fade.modulate.a < 0.01)
	hud.set_tug(null)
	hud.set_prompt(null)
	hud.marker("urge", null)
	hud.set_fps(null)
	hud.flash("glory")
	hud.banner("Checkpoint", "A shrine")
	hud.chapter("Chapter One", "A Road, Mostly Downhill")
	hud.letterbox(true)
	hud.skip_hint(true)
	hud.set_armor(2, 5, true)
	hud.set_glory(10, -5)
	hud.set_stamina(3, true)
	await _frames(20)
	hud.show_(false)
	_check("hud hidden", not hud._root.visible)
