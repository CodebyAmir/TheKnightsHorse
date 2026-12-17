# Menus: title, pause, settings, how to play, failure and the end-of-chapter chronicle.
# Everything works with mouse, keyboard (arrows or WASD / Enter / Esc) and gamepad.
# Use as:  const MenusM = preload("res://scripts/ui/menus.gd")
#          var menus = MenusM.Menus.new({"new_game": ..., "continue_game": ..., "resume": ...,
#                                        "retry": ..., "restart": ..., "to_title": ...})
#          add_child(menus)
#
# ResultsData is a Dictionary: {stars, glory, armor, armor_max, time,
#   deeds: [{official, actual}], apples, bucks, kicks}
extends RefCounted

const Kit = preload("res://scripts/ui/kit.gd")

# fmt: "pct" 80%, "x1" 1.0x, "deg" 62°
const TABS := [
	{
		"id": "game", "label": "Gameplay", "rows": [
			{"key": "difficulty", "label": "Difficulty", "type": "choice", "desc": "Gentle: Sir Osric pulls less and has more armour. Stubborn: he pulls hard and breaks easily.",
				"choices": [{"v": "gentle", "label": "Gentle"}, {"v": "standard", "label": "Standard"}, {"v": "stubborn", "label": "Stubborn"}]},
			{"key": "hints", "label": "Hints", "type": "toggle", "desc": "Show how-to tips and mark safer targets when Sir Osric gets an idea."},
			{"key": "gallop_toggle", "label": "Gallop", "type": "choice", "desc": "Hold the gallop key, or press once to switch galloping on and off.",
				"choices": [{"v": false, "label": "Hold"}, {"v": true, "label": "Toggle"}]},
			{"key": "hold_to_buck", "label": "Buck", "type": "choice", "desc": "Hold to buck (safer: no accidents) or buck the moment the key is pressed.",
				"choices": [{"v": true, "label": "Hold"}, {"v": false, "label": "Press"}]},
			{"key": "cam_sensitivity", "label": "Camera speed", "type": "slider", "min": 0.2, "max": 2.0, "step": 0.1, "fmt": "x1", "desc": "How fast the camera turns when you look around."},
			{"key": "invert_y", "label": "Invert camera up/down", "type": "toggle", "desc": "Push up to look down, like a flight stick."},
			{"key": "cam_follow", "label": "Camera follows the horse", "type": "toggle", "desc": "The view swings round behind the horse while it is moving and you are not dragging the mouse."},
			{"key": "cam_shake", "label": "Camera shake", "type": "toggle", "desc": "A small jolt on landings and collisions."},
		],
	},
	{
		"id": "video", "label": "Video", "rows": [
			{"key": "fullscreen", "label": "Fullscreen", "type": "toggle", "desc": "Fill the whole screen. F11 switches at any time."},
			{"key": "quality", "label": "Quality", "type": "choice", "desc": "Low removes shadows and most grass for slower computers. High looks best.",
				"choices": [{"v": "low", "label": "Low"}, {"v": "medium", "label": "Medium"}, {"v": "high", "label": "High"}]},
			{"key": "shadows", "label": "Shadows", "type": "toggle", "desc": "Sun shadows. Turning them off helps a lot on older graphics cards."},
			{"key": "res_scale", "label": "Resolution", "type": "slider", "min": 0.5, "max": 1.0, "step": 0.05, "fmt": "pct", "desc": "Render at a lower resolution for more speed."},
			{"key": "fov", "label": "Field of view", "type": "slider", "min": 50.0, "max": 85.0, "step": 1.0, "fmt": "deg", "desc": "A wider view shows more of the road; a narrower one feels closer."},
			{"key": "show_fps", "label": "Show frame rate", "type": "toggle", "desc": "A small counter in the corner."},
		],
	},
	{
		"id": "audio", "label": "Audio", "rows": [
			{"key": "master", "label": "Master volume", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.05, "fmt": "pct", "desc": "Everything."},
			{"key": "music", "label": "Music", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.05, "fmt": "pct", "desc": "The quiet music underneath."},
			{"key": "sfx", "label": "Sound effects", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.05, "fmt": "pct", "desc": "Hooves, armour, chickens, the river."},
			{"key": "voice", "label": "Voices", "type": "slider", "min": 0.0, "max": 1.0, "step": 0.05, "fmt": "pct", "desc": "Sir Osric’s blustering. Pudding thinks silently."},
		],
	},
	{
		"id": "access", "label": "Accessibility", "rows": [
			{"key": "subtitle_size", "label": "Subtitle size", "type": "choice", "desc": "All speech is subtitled. Pick the size that reads comfortably.",
				"choices": [{"v": "small", "label": "Small"}, {"v": "medium", "label": "Medium"}, {"v": "large", "label": "Large"}]},
			{"key": "subtitle_bg", "label": "Subtitle background", "type": "toggle", "desc": "A parchment panel behind subtitles so they stay readable over bright scenery."},
			{"key": "high_contrast", "label": "High-contrast interface", "type": "toggle", "desc": "Darker panels, brighter text and thicker outlines on the interface."},
			{"key": "reduce_motion", "label": "Reduce motion", "type": "toggle", "desc": "Turns off camera shake and the speed zoom, and calms interface animation."},
		],
	},
]


static func fmt_time(sec: float) -> String:
	return "%d:%02d" % [int(floor(sec / 60.0)), int(floor(fmod(sec, 60.0)))]


static func fmt_value(fmt: String, v: float) -> String:
	match fmt:
		"pct": return "%d%%" % int(round(v * 100.0))
		"x1": return "%.1fx" % v
		"deg": return "%d°" % int(round(v))
	return str(v)


## The dot in front of a list item.
class Bullet extends Control:
	var color := Color.BLACK

	func _init(px: float, line_h: float, color_: Color) -> void:
		color = color_
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(ceil(px * 1.15), ceil(px * line_h))
		size_flags_vertical = Control.SIZE_SHRINK_BEGIN

	func _draw() -> void:
		draw_circle(Vector2(custom_minimum_size.x * 0.42, custom_minimum_size.y * 0.52), 2.7, color, true, -1.0, true)


## The three stars of the results screen; earned ones pop in one after another.
class Stars extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var count := 0
	var t := 0.0

	func _init(count_: int) -> void:
		count = count_
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(3 * 56 + 2 * 10, 62)
		process_mode = Node.PROCESS_MODE_ALWAYS
		if K.calm():
			t = 10.0

	func _process(dt: float) -> void:
		if t < 2.0:
			t += dt
			queue_redraw()

	static func _pop(x: float) -> float:
		# Overshoots a little and settles (the original's bouncy curve).
		x = clampf(x, 0.0, 1.0)
		var c := 2.2
		return 1.0 + (c + 1.0) * pow(x - 1.0, 3.0) + c * pow(x - 1.0, 2.0)

	func _draw() -> void:
		for i in 3:
			var c := Vector2(28.0 + i * 66.0, 32.0)
			if i >= count:
				K.draw_star(self, c + Vector2(0, 2), 26.0, K.EDGE)
				K.draw_star(self, c, 26.0, K.TRACK)
				continue
			var k := (t - (0.25 + i * 0.3)) / 0.55
			if k <= 0.0:
				continue
			var s := _pop(k)
			var turn := deg_to_rad(-40.0) * (1.0 - clampf(k, 0.0, 1.0))
			var a := clampf(k * 2.0, 0.0, 1.0)
			# A soft golden glow behind each earned star.
			if s > 0.05:
				# A fan of triangles, bright in the middle and clear at the rim.
				var halo := PackedVector2Array([c])
				var halo_cols := PackedColorArray([Color(K.GOLD_BRIGHT, 0.55 * a)])
				var fan := PackedInt32Array()
				for g in 24:
					halo.append(c + Vector2(cos(g / 24.0 * TAU), sin(g / 24.0 * TAU)) * 44.0 * s)
					halo_cols.append(Color(K.GOLD_BRIGHT, 0.0))
					fan.append_array([0, 1 + g, 1 + (g + 1) % 24])
				RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), fan, halo, halo_cols)
			K.draw_star(self, c + Vector2(0, 3), 26.0 * s, Color(Color("9a6f12"), a), false, turn)
			K.draw_star(self, c, 26.0 * s, Color(K.GOLD, a), false, turn)


## One key of a binding: a key cap you can focus and press to change it.
class Slot extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	signal pressed
	signal cleared
	var id := ""
	var row := "binds"
	var data := {}
	var label := ""
	var _down := false

	func _init(label_: String) -> void:
		label = label_
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = K.keycap_size(label if label != "" else "W", 17.0) + Vector2(8, 8)
		focus_entered.connect(_on_focus)
		focus_exited.connect(queue_redraw)
		mouse_entered.connect(_on_hover)

	func _on_hover() -> void:
		if not has_focus():
			grab_focus()

	func _on_focus() -> void:
		Audio.ui_move()
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			if event.pressed:
				_down = true
			elif _down:
				_down = false
				if Rect2(Vector2.ZERO, size).has_point(event.position):
					pressed.emit()
		elif event.is_action_pressed("ui_accept"):
			accept_event()
			pressed.emit()
		elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE):
			accept_event()
			cleared.emit()

	func _draw() -> void:
		var cap := K.keycap_size(label if label != "" else "W", 17.0)
		var at := ((size - cap) * 0.5).round()
		if has_focus():
			var ring := K.flat(K.CLEAR, 9, 3, Color.BLACK if K.contrast() else K.GOLD_BRIGHT)
			ring.draw_center = false
			draw_style_box(ring, Rect2(at, cap).grow(3.5))
			if not K.contrast():
				var edge := K.flat(K.CLEAR, 6, 1, K.BURGUNDY)
				edge.draw_center = false
				draw_style_box(edge, Rect2(at, cap).grow(0.5))
		if label != "":
			K.draw_keycap(self, at, label, 17.0)
		else:
			# An empty second slot: room for another key.
			draw_style_box(K.flat(Color(1, 1, 1, 0.3), 6, 1, Color(K.EDGE, 0.5)), Rect2(at, cap))
			var c := at + cap * 0.5
			draw_line(c - Vector2(4, 0), c + Vector2(4, 0), Color(K.EDGE, 0.8), 1.5, true)
			draw_line(c - Vector2(0, 4), c + Vector2(0, 4), Color(K.EDGE, 0.8), 1.5, true)


class Menus extends CanvasLayer:
	const K = preload("res://scripts/ui/kit.gd")
	const Self_ = preload("res://scripts/ui/menus.gd")

	var _on: Dictionary
	var _root: Control
	var _backdrop: Control
	var _holder: Control
	var _size := Vector2(1600, 900)
	var _stack: Array[String] = []
	var _tab := "game"
	var _fail_text := ""
	var _results = null
	var _confirm = null  # {title, body, yes, on_yes}
	var _rebinding = null  # [action id, slot] while waiting for a key
	var _focus_memory := {}
	var _items: Array = []  # everything focusable on the screen, in reading order
	var _default_id := ""
	var _paints: Array[Callable] = []
	var _desc: Kit.Rich
	var _panel_node: PanelContainer
	var _scroll: ScrollContainer
	var _scroll_inner: Control
	var _shown := ""  # which screen the opening animation last played for
	var _shown_contrast := false
	var _backdrop_kind := ""
	var _tween: Tween
	var _pending := false
	## What the pause screen shows about the run: {quest, task, glory, log}.
	var _pause_info := {}

	func _init(handlers: Dictionary) -> void:
		_on = handlers
		layer = 20
		process_mode = Node.PROCESS_MODE_ALWAYS
		_root = Control.new()
		_root.theme = K.theme()
		_root.visible = false
		_root.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(_root)

	func _ready() -> void:
		get_viewport().size_changed.connect(_fit)
		_fit()
		Controls.on_device_change(_on_device)
		Settings.on_change(_on_settings)
		if _pending:
			_pending = false
			_render()

	func _fit() -> void:
		_size = K.fit_root(_root, get_viewport())
		if is_open():
			_remember()
			_render()

	func _on_device(_d: String) -> void:
		var s = current()
		if _rebinding == null and (s == "help" or s == "settings" or s == "title"):
			_remember()
			_render()

	func _on_settings() -> void:
		if not is_open():
			return
		if K.contrast() != _shown_contrast:
			_remember()
			_render()
		else:
			for p in _paints:
				p.call()

	func _call(key: String) -> void:
		if _on.has(key):
			_on[key].call()

	## Which screen is on top: "title" | "pause" | "settings" | "help" | "credits" |
	## "failed" | "results" | "confirm", or null when no menu is open.
	func current():
		return _stack[-1] if _stack.size() > 0 else null

	func is_open() -> bool:
		return _stack.size() > 0

	# ------------------------------------------------------------------ opening and closing

	func show_title() -> void:
		_stack = ["title"]
		_render()

	## `info` (optional): {quest, task, glory, log} — the quest, the job in hand and the Glory so far.
	func show_pause(info := {}) -> void:
		_pause_info = info
		_stack = ["pause"]
		_render()

	func show_failed(text: String) -> void:
		_fail_text = text
		_stack = ["failed"]
		_render()

	func show_results(data: Dictionary) -> void:
		_results = data
		_stack = ["results"]
		_render()

	func close() -> void:
		_stack = []
		_rebinding = null
		Controls.cancel_capture()
		_root.visible = false
		_shown = ""
		if _holder != null:
			_holder.queue_free()
			_holder = null
		_items = []
		_paints = []

	func _push(s: String) -> void:
		_remember()
		_stack.append(s)
		Audio.ui_click()
		_render()

	func _back() -> void:
		if _rebinding != null:
			return
		if _stack.size() > 1:
			_stack.pop_back()
			Audio.ui_back()
			_render()
		elif current() == "pause":
			Audio.ui_back()
			_call("resume")

	func _ask(title: String, body: String, yes: String, on_yes: Callable) -> void:
		_confirm = {"title": title, "body": body, "yes": yes, "on_yes": on_yes}
		_push("confirm")

	func _remember() -> void:
		var cur = current()
		if cur == null or not is_inside_tree():
			return
		var f := get_viewport().gui_get_focus_owner()
		if f != null and f in _items:
			_focus_memory[cur] = f.id

	# ------------------------------------------------------------------ rendering

	func _render() -> void:
		var s = current()
		if s == null:
			return
		if not is_inside_tree():
			_pending = true
			return
		_root.visible = true
		if _holder != null:
			_holder.visible = false
			_holder.queue_free()
		_items = []
		_paints = []
		_default_id = ""
		_desc = null
		_panel_node = null
		_scroll = null
		_shown_contrast = K.contrast()

		# Behind the menu: the title keeps the view and darkens the left; the rest blur and dim.
		var want := "title" if s == "title" else "blur"
		if want != _backdrop_kind:
			if _backdrop != null:
				_backdrop.queue_free()
			_backdrop_kind = want
			if want == "title":
				_backdrop = K.gradient_rect([[0.0, Color(20 / 255.0, 13 / 255.0, 7 / 255.0, 0.82)], [0.34, Color(20 / 255.0, 13 / 255.0, 7 / 255.0, 0.55)], [0.62, Color(20 / 255.0, 13 / 255.0, 7 / 255.0, 0.0)]])
			else:
				_backdrop = K.blur_backdrop()
				_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_root.add_child(_backdrop)
			_root.move_child(_backdrop, 0)

		_holder = Control.new()
		_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(_holder)
		match s:
			"title": _render_title()
			"pause": _render_pause()
			"settings": _render_settings()
			"help": _render_help()
			"credits": _render_credits()
			"failed": _render_failed()
			"results": _render_results()
			"confirm": _render_confirm()
			"ledger": _render_ledger()
		_wire()
		_fit_panel()

		# Put keyboard focus somewhere sensible.
		var target: Control = null
		var want_id: String = _focus_memory.get(s, "")
		for it in _items:
			if want_id != "" and it.id == want_id:
				target = it
				break
		if target == null:
			for it in _items:
				if it.id == _default_id:
					target = it
					break
		if target == null and _items.size() > 0:
			target = _items[0]
		if target != null:
			target.grab_focus()

		# A short rise, only when the screen changes (never under Reduce motion).
		if _tween != null:
			_tween.kill()
			_tween = null
		if s != _shown and not K.calm():
			var secs := 0.7 if s == "title" else 0.28
			_holder.modulate.a = 0.0
			_holder.position.y = 14.0
			_tween = create_tween()
			_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_tween.set_parallel(true)
			_tween.tween_property(_holder, "modulate:a", 1.0, secs).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			_tween.tween_property(_holder, "position:y", 0.0, secs).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_shown = s

	func _button(parent: Node, id: String, label: String, on_click: Callable, opts := {}) -> Kit.Btn:
		var b := K.Btn.new(label, opts)
		b.id = id
		b.row = opts.get("row", id)
		if opts.get("def", false):
			_default_id = id
		b.pressed.connect(on_click)
		_items.append(b)
		parent.add_child(b)
		return b

	static func _gap(h: float) -> Control:
		var c := Control.new()
		c.custom_minimum_size = Vector2(0, h)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return c

	static func _vbox(sep: int) -> VBoxContainer:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", sep)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return v

	static func _hbox(sep: int) -> HBoxContainer:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", sep)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return h

	static func _margin(l: int, t: int, r: int, b: int) -> MarginContainer:
		var m := MarginContainer.new()
		m.add_theme_constant_override("margin_left", l)
		m.add_theme_constant_override("margin_top", t)
		m.add_theme_constant_override("margin_right", r)
		m.add_theme_constant_override("margin_bottom", b)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return m

	## Wrapped text that fills the width of whatever holds it.
	static func _para(s: String, px: float, col: Color, o := {}) -> Kit.Rich:
		var opts := o.duplicate()
		opts["wrap"] = 0.0
		return Kit.text(s, px, col, opts)

	func _render_title() -> void:
		var p: Dictionary = Settings.progress
		var left := clampf(_size.x * 0.06, 18.0, 110.0)
		var frame := _margin(int(left) + 24, 24, 24, 24)
		frame.set_anchors_preset(Control.PRESET_FULL_RECT)
		_holder.add_child(frame)
		var wrap := _vbox(0)
		wrap.custom_minimum_size.x = 470
		wrap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		frame.add_child(wrap)
		wrap.add_child(K.text("A tale of valour, mostly someone else’s", 18, Color(K.PARCH, 0.85), {"font": "italic", "lh": 1.3}))
		wrap.add_child(_gap(4))
		var glow := {"shadow": Color("3a2413"), "shadow_off": Vector2(0, 3), "glows": K.soft_shadow(1.0, 2.0, Vector2(0, 8))}
		var the := glow.duplicate()
		the.merge({"font": "display_bold", "lh": 0.95, "font_override": K.spaced("display_bold", 42 * 0.22)})
		wrap.add_child(K.text("THE", 42, K.GOLD, the))
		wrap.add_child(_gap(4))
		var big := glow.duplicate()
		big.merge({"font": "display_bold", "lh": 0.95})
		wrap.add_child(K.text("Knight’s", 100, K.PARCH, big))
		wrap.add_child(K.text("Horse", 100, K.GOLD_BRIGHT, big))
		wrap.add_child(_gap(14))
		wrap.add_child(K.text("You are the horse. He is the hero. Allegedly.", 21, K.PARCH, {"font": "italic", "lh": 1.3}))
		wrap.add_child(_gap(26))
		var list := _vbox(9)
		wrap.add_child(list)
		if p.has_save and p.checkpoint > 0:
			_button(list, "continue", "Continue", func():
				Audio.ui_click()
				_call("continue_game"), {"primary": true, "def": true, "sub": "From shrine %d of 4" % int(p.checkpoint)})
			_button(list, "new", "New Game", func():
				_ask("Start again?", "Your saved shrine will be replaced. Pudding will not hold it against you.", "Start again", func(): _call("new_game")))
		else:
			_button(list, "new", "New Game", func():
				Audio.ui_click()
				_call("new_game"), {"primary": true, "def": true})
		_button(list, "help", "How to Play", func(): _push("help"))
		_button(list, "settings", "Settings", func(): _push("settings"))
		_button(list, "credits", "Credits", func(): _push("credits"))
		if Desktop.is_app:
			_button(list, "exit", "Quit Game", func():
				_ask("Leave the game?", "Pudding will wait in the stable. Your last shrine is saved.", "Quit", func(): Desktop.quit()))
		if p.completed:
			wrap.add_child(_gap(20))
			var stars := "★".repeat(int(p.best_stars)) + "☆".repeat(3 - int(p.best_stars))
			wrap.add_child(K.text("Best: %s  ·  Glory %d  ·  %s" % [stars, int(p.best_glory), Self_.fmt_time(p.best_time)], 16, K.GOLD_BRIGHT, {"lh": 1.3}))
		var foot_text := "[kbd]↑[/kbd][kbd]↓[/kbd] choose   [kbd]Enter[/kbd] select  ·  mouse and gamepad work too"
		if Controls.device == "pad":
			foot_text = "[kbd]D-pad[/kbd] choose   [kbd]A[/kbd] select  ·  mouse and keyboard work too"
		var foot := K.text(foot_text, 14, Color(K.PARCH, 0.75), {"lh": 1.3})
		_holder.add_child(foot)
		foot.position = Vector2(left, _size.y - 22.0 - foot.get_combined_minimum_size().y)

	## A parchment panel in the middle of the screen. Returns {body, foot}: `body`
	## scrolls if the window is too short for it, `foot` (the buttons) always stays in view.
	func _panel(title: String, cls := "") -> Dictionary:
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_holder.add_child(center)
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.add_theme_stylebox_override("panel", K.panel_box().pad(21, 27, 21, 15))
		panel.custom_minimum_size.x = 880 if cls.contains("wide") else (450 if cls.contains("narrow") else 560)
		center.add_child(panel)
		var col := _vbox(0)
		panel.add_child(col)
		var head := K.text(K.escape_bb(title), 38, (Color.BLACK if K.contrast() else (K.DANGER if cls.contains("fail") else K.BURGUNDY)), {"font": "display_bold", "lh": 1.05, "align": 1})
		head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(head)
		col.add_child(_gap(10))
		var rule := ColorRect.new()
		rule.color = K.GOLD
		rule.custom_minimum_size = Vector2(120, 3)
		rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(rule)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		scroll.mouse_filter = Control.MOUSE_FILTER_PASS
		col.add_child(scroll)
		# Room inside the scroll area for focus rings, shadows and the slide of focused buttons.
		var inner := _margin(12, 6, 12, 14)
		inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(inner)
		var body := _vbox(0)
		inner.add_child(body)
		var foot_wrap := _margin(12, 0, 12, 14)
		foot_wrap.visible = false  # shown by _foot() when a screen has buttons below the body
		col.add_child(foot_wrap)
		var foot := _vbox(0)
		foot_wrap.add_child(foot)
		_panel_node = panel
		_scroll = scroll
		_scroll_inner = inner
		return {"panel": panel, "body": body, "foot": foot}

	## Keeps the panel inside 92 % of the screen height: the body scrolls if it must.
	func _fit_panel() -> void:
		if _panel_node == null or _scroll == null or not is_instance_valid(_scroll):
			return
		var need := _scroll_inner.get_combined_minimum_size().y
		var other := _panel_node.get_combined_minimum_size().y - _scroll.custom_minimum_size.y
		var room := maxf(120.0, _size.y * 0.92 - other)
		var h := minf(need, room)
		if absf(_scroll.custom_minimum_size.y - h) > 0.5:
			_scroll.custom_minimum_size.y = h
		# Only clip when there is something to scroll: shadows and rings may spill otherwise.
		_scroll.clip_contents = need > room + 0.5

	func _process(_dt: float) -> void:
		if is_open():
			_fit_panel()

	## The part of a panel below the scrolling body (always in view).
	static func _foot(pn: Dictionary) -> VBoxContainer:
		pn.foot.get_parent().visible = true
		return pn.foot

	func _btn_row(parent: Node, top := 6) -> HBoxContainer:
		parent.add_child(_gap(top))
		var row := _hbox(12)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		parent.add_child(row)
		return row

	func _note(parent: Node, s: String) -> void:
		parent.add_child(_gap(10))
		parent.add_child(_para(s, 18, (Color.BLACK if K.contrast() else K.INK_SOFT), {"font": "italic", "lh": 1.3, "align": 1}))
		parent.add_child(_gap(18))

	func _lead(parent: Node, s: String) -> void:
		parent.add_child(_gap(12))
		parent.add_child(_para(s, 22, K.ink(), {"font": "medium", "lh": 1.3, "align": 1}))
		parent.add_child(_gap(4))

	func _render_pause() -> void:
		var pn := _panel("Paused", "narrow")
		_note(pn.body, "Sir Osric is holding very still. He thinks it is tactical.")
		var info: Dictionary = _pause_info
		if str(info.get("quest", "")) != "" or str(info.get("task", "")) != "":
			var now := _card("Where things stand")
			if str(info.get("quest", "")) != "":
				now[1].add_child(_para("[b]His quest:[/b] [i]%s[/i]" % K.escape_bb(str(info.quest)), 16.5, K.ink(), {"lh": 1.35}))
				now[1].add_child(_gap(5))
			if str(info.get("task", "")) != "":
				now[1].add_child(_para("[b]Your job:[/b] %s" % K.escape_bb(str(info.task)), 16.5, K.ink(), {"lh": 1.35}))
			pn.body.add_child(now[0])
			pn.body.add_child(_gap(14))
		var list := _vbox(9)
		pn.body.add_child(list)
		_button(list, "resume", "Resume", func():
			Audio.ui_click()
			_call("resume"), {"primary": true, "def": true})
		_button(list, "retry", "Back to last shrine", func():
			_ask("Return to the last shrine?", "You will lose progress made since then.", "Go back", func(): _call("retry")))
		_button(list, "help", "How to Play", func(): _push("help"))
		if info.has("log"):
			_button(list, "ledger", "What happened", func(): _push("ledger"), {"sub": "Glory so far: %d, and why" % int(info.get("glory", 0))})
		_button(list, "settings", "Settings", func(): _push("settings"))
		_button(list, "quit", "Quit to Title", func():
			_ask("Quit to the title screen?", "Your last shrine is saved. You can continue from it later.", "Quit", func(): _call("to_title")))
		if Desktop.is_app:
			_button(list, "exit", "Quit Game", func():
				_ask("Leave the game?", "Your last shrine is saved. You can continue from it later.", "Quit", func(): Desktop.quit()))

	## Every change of Glory so far, with its reason.
	func _render_ledger() -> void:
		var pn := _panel("What happened", "")
		var info: Dictionary = _pause_info
		pn.body.add_child(_gap(12))
		var log: Array = info.get("log", [])
		if log.is_empty():
			_note(pn.body, "Nothing yet. He set out with %d Glory and has kept every bit of it." % int(info.get("glory", 0)))
		else:
			pn.body.add_child(_ledger(log, 1))
		var row := _btn_row(_foot(pn))
		_button(row, "back", "Back", func(): _back(), {"def": true, "row": "end", "kind": "row"})

	## The Glory ledger: one line for each change, "+12  All the hens penned  57".
	func _ledger(log: Array, columns: int) -> Control:
		var hc := K.contrast()
		var grid := GridContainer.new()
		grid.columns = columns
		grid.add_theme_constant_override("h_separation", 28)
		grid.add_theme_constant_override("v_separation", 3)
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for e: Dictionary in log:
			var d := int(e.get("delta", 0))
			var row := _hbox(10)
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var col := Color.BLACK if hc else (Color("3d7a34") if d > 0 else (K.DANGER if d < 0 else K.INK_SOFT))
			var amount := K.text("%s%d" % ["+" if d > 0 else "", d], 16.5, col, {"font": "bold", "lh": 1.35, "align": 2})
			amount.custom_minimum_size.x = 38
			row.add_child(amount)
			var why := K.text(K.escape_bb(str(e.get("reason", ""))), 16.5, K.ink(), {"lh": 1.35})
			why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(why)
			var total := K.text(str(int(e.get("total", 0))), 15, Color.BLACK if hc else K.INK_SOFT, {"lh": 1.35, "align": 2})
			total.custom_minimum_size.x = 30
			row.add_child(total)
			grid.add_child(row)
		return grid

	func _render_confirm() -> void:
		var c: Dictionary = _confirm
		var pn := _panel(c.title, "narrow")
		_note(pn.body, c.body)
		var row := _btn_row(_foot(pn))
		_button(row, "no", "Cancel", func(): _back(), {"def": true, "row": "confirm", "kind": "row"})
		_button(row, "yes", c.yes, func():
			Audio.ui_click()
			_stack.pop_back()
			c.on_yes.call(), {"primary": true, "row": "confirm", "kind": "row"})

	func _render_failed() -> void:
		var pn := _panel("Bested", "narrow fail")
		_lead(pn.body, K.escape_bb(_fail_text))
		_note(pn.body, "He would like it noted that he was winning.")
		var list := _vbox(9)
		pn.body.add_child(list)
		_button(list, "retry", "Try again", func():
			Audio.ui_click()
			_call("retry"), {"primary": true, "def": true, "sub": "From the last shrine"})
		_button(list, "restart", "Restart chapter", func():
			_ask("Restart the chapter?", "Back to the stable, with all of the road ahead of you.", "Restart", func(): _call("restart")))
		_button(list, "settings", "Settings", func(): _push("settings"), {"sub": "Difficulty can be changed at any time"})
		_button(list, "quit", "Quit to Title", func():
			Audio.ui_click()
			_call("to_title"))

	func _render_results() -> void:
		var r: Dictionary = _results
		var hc := K.contrast()
		var pn := _panel("Chapter Complete", "wide results")
		var body: VBoxContainer = pn.body
		body.add_child(_gap(8))
		var stars := Self_.Stars.new(int(r.stars))
		stars.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		body.add_child(stars)
		var verdict := "A legend. He says so himself." if r.stars == 3 else ("A respectable amount of glory." if r.stars == 2 else "He arrived. That counts.")
		body.add_child(_gap(2))
		body.add_child(_para(verdict, 22, K.ink(), {"font": "medium", "lh": 1.3, "align": 1}))
		body.add_child(_gap(14))
		var stats := _hbox(10)
		body.add_child(stats)
		var stat := func(label: String, value: String) -> void:
			var box := PanelContainer.new()
			box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var sb := K.flat(Color(1, 1, 1, 0.4), 10)
			sb.content_margin_left = 6
			sb.content_margin_right = 6
			sb.content_margin_top = 9
			sb.content_margin_bottom = 10
			box.add_theme_stylebox_override("panel", sb)
			var v := _vbox(0)
			box.add_child(v)
			var val := K.text(value, 27, Color.BLACK if hc else K.BURGUNDY, {"font": "display_bold", "lh": 1.1})
			val.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			v.add_child(val)
			var lab := K.text(label, 14, Color.BLACK if hc else K.INK_SOFT, {"lh": 1.3})
			lab.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			v.add_child(lab)
			stats.add_child(box)
		stat.call("Glory", str(int(r.glory)))
		stat.call("Armour left", "%d / %d" % [int(r.armor), int(r.armor_max)])
		stat.call("Time", Self_.fmt_time(r.time))
		stat.call("Apples eaten", str(int(r.apples)))
		body.add_child(_gap(16))
		var cols := _hbox(12)
		body.add_child(cols)
		var official: Array = []
		var actual: Array = []
		if r.deeds.is_empty():
			official.append("Rode a horse. Heroically.")
			actual.append("We walked down a road.")
		for d in r.deeds:
			official.append(K.escape_bb(d.official))
			actual.append(K.escape_bb(d.actual))
		cols.add_child(_chronicle("The Official Chronicle", "as told by Sir Osric", official, true))
		cols.add_child(_chronicle("What Pudding Saw", "as it happened", actual, false))
		var log: Array = r.get("log", [])
		if not log.is_empty():
			body.add_child(_gap(12))
			var led := _card("What happened to his Glory")
			led[1].add_child(_para("He set out with %d and arrived with %d. Three stars want 75 and no more than one piece of armour lost; two want 45." % [int(r.get("start_glory", 30)), int(r.glory)], 15, Color.BLACK if hc else K.INK_SOFT, {"font": "italic", "lh": 1.3}))
			led[1].add_child(_gap(6))
			led[1].add_child(_ledger(log, 2))
			body.add_child(led[0])
		var row := _btn_row(_foot(pn))
		_button(row, "again", "Play again", func():
			Audio.ui_click()
			_call("restart"), {"primary": true, "def": true, "row": "end", "kind": "row"})
		_button(row, "title", "Title screen", func():
			Audio.ui_click()
			_call("to_title"), {"row": "end", "kind": "row"})

	func _chronicle(title: String, by: String, lines: Array, official: bool) -> Control:
		var box := PanelContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sb := K.flat(K.BURGUNDY, 12) if official else K.flat(Color(232 / 255.0, 240 / 255.0, 222 / 255.0, 0.9), 12, 1, Color("86a273"))
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		sb.content_margin_top = 12
		sb.content_margin_bottom = 12
		box.add_theme_stylebox_override("panel", sb)
		var col: Color = K.CREAM if official else K.INK
		var v := _vbox(0)
		box.add_child(v)
		v.add_child(K.text(title, 21, K.GOLD_BRIGHT if official else K.GREEN, {"font": "display_bold", "lh": 1.25}))
		v.add_child(K.text(by, 14, Color(col, 0.75), {"font": "italic", "lh": 1.3}))
		v.add_child(_gap(8))
		for l in lines:
			v.add_child(_li(l, 16.5, col, "body" if official else "italic", 1.35))
			v.add_child(_gap(5))
		return box

	## A list item: a dot and wrapped text.
	func _li(s: String, px: float, col: Color, font := "body", lh := 1.4) -> Control:
		var row := _hbox(0)
		row.add_child(Self_.Bullet.new(px, lh, col))
		var t := _para(s, px, col, {"font": font, "lh": lh})
		row.add_child(t)
		return row

	func _card(title: String) -> Array:
		var box := PanelContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := K.flat(Color(1, 1, 1, 0.38), 12, 1, Color(143 / 255.0, 119 / 255.0, 72 / 255.0, 0.5))
		sb.content_margin_left = 17
		sb.content_margin_right = 17
		sb.content_margin_top = 13
		sb.content_margin_bottom = 15
		box.add_theme_stylebox_override("panel", sb)
		var v := _vbox(0)
		box.add_child(v)
		v.add_child(K.text(title, 21, Color.BLACK if K.contrast() else K.BURGUNDY, {"font": "display_bold", "lh": 1.25}))
		v.add_child(_gap(6))
		return [box, v]

	func _render_help() -> void:
		var pn := _panel("How to Play", "wide help")
		var body: VBoxContainer = pn.body
		var ink := K.ink()
		var kb := func(a: String) -> String:
			return "[kbd]%s[/kbd]" % K.escape_bb(Controls.label(a))
		body.add_child(_gap(14))
		var grid := _hbox(12)
		body.add_child(grid)
		var add_p := func(v: Node, s: String) -> void:
			v.add_child(_para(s, 16.5, ink, {"lh": 1.4}))
			v.add_child(_gap(7))
		var add_li := func(v: Node, s: String) -> void:
			v.add_child(_li(s, 16.5, ink))
			v.add_child(_gap(4))

		var c1 := _card("The idea")
		add_p.call(c1[1], "You are [b]Pudding[/b], the horse. [b]Sir Osric[/b] rides on your back and charges at anything that looks like a monster.")
		add_p.call(c1[1], "Get him to the village alive, and let him think it was all his doing.")
		var c2 := _card("When he gets an idea")
		add_p.call(c2[1], "He [b]pulls the reins[/b] toward trouble. The gauge at the bottom shows which way. A [b]diamond[/b] marks what he wants (red hurts, gold is harmless); a [b]green arrow[/b] marks what you should do.")
		add_li.call(c2[1], "[b]Steer against him[/b] to keep your own line.")
		add_li.call(c2[1], "[b]Find something safer[/b] for him to charge. He cannot tell the difference, and it earns Glory.")
		add_li.call(c2[1], "[b]Hold %s[/b] to buck him off if all else fails. It costs Glory." % kb.call("buck"))
		var c3 := _card("What to watch")
		add_li.call(c3[1], "[b]Armour[/b] (shields): each knock costs one. Lose them all and the chapter restarts from the last shrine.")
		add_li.call(c3[1], "[b]Glory[/b] (gold bar): how heroic he feels. More Glory, more stars. Low Glory makes him pull harder.")
		add_li.call(c3[1], "[b]Stamina[/b] (horseshoe bar): galloping, jumping, kicking and dodging use it. Apples, hay and water restore it.")
		add_li.call(c3[1], "[b]The quest panel[/b] (top right): his quest in his words, and under it your job in plain ones.")
		for c in [c1, c2, c3]:
			c[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c[0].size_flags_stretch_ratio = 1.0
			c[0].custom_minimum_size.x = 100
			grid.add_child(c[0])

		body.add_child(_gap(12))
		var controls := _card("Controls")
		body.add_child(controls[0])
		var table := GridContainer.new()
		table.columns = 3
		table.add_theme_constant_override("h_separation", 18)
		table.add_theme_constant_override("v_separation", 6)
		table.mouse_filter = Control.MOUSE_FILTER_IGNORE
		controls[1].add_child(table)
		var line := func(keys: String, what: String) -> void:
			var row := _hbox(8)
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var k := K.text(keys, 16.5, ink, {"lh": 1.4})
			k.custom_minimum_size.x = 76
			k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(k)
			var w := K.text(what, 16.5, ink, {"lh": 1.4})
			w.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(w)
			table.add_child(row)
		if Controls.device == "pad":
			line.call("[kbd]L-stick[/kbd]", "Move")
			line.call("[kbd]R-stick[/kbd]", "Look around")
		else:
			line.call("%s %s" % [kb.call("forward"), kb.call("back")], "Walk on / slow, back up")
			line.call("%s %s" % [kb.call("left"), kb.call("right")], "Head left / right")
			line.call("[kbd]Left drag[/kbd]", "Look around")
			line.call("[kbd]Right drag[/kbd]", "Steer with the mouse")
			line.call("[kbd]Left+Right[/kbd]", "Walk on")
			line.call("[kbd]Wheel[/kbd]", "Zoom")
		line.call(kb.call("autorun"), "Keep going")
		line.call(kb.call("gallop"), "Gallop")
		line.call(kb.call("walk"), "Walk quietly")
		line.call(kb.call("jump"), "Jump")
		line.call(kb.call("kick"), "Kick")
		line.call(kb.call("dodge"), "Dodge (hop aside)")
		line.call(kb.call("interact"), "Eat / drink")
		line.call(kb.call("whinny"), "Whinny")
		line.call(kb.call("buck"), "Buck him off (hold)")
		line.call(kb.call("pause"), "Pause")

		var row := _btn_row(_foot(pn))
		_button(row, "back", "Back", func(): _back(), {"def": true, "row": "end", "kind": "row"})
		_button(row, "rebind", "Change controls", func():
			_tab = "controls"
			_stack.pop_back()
			_push("settings"), {"row": "end", "kind": "row"})

	func _render_credits() -> void:
		var pn := _panel("Credits", "narrow")
		var body: VBoxContainer = pn.body
		var ink := K.ink()
		body.add_child(_gap(8))
		for s in [
			"[b]The Knight’s Horse[/b]\nChapter One: A Road, Mostly Downhill",
			"Design, world, characters, animation and sound are all made in code:\nno purchased models, no recorded audio.",
			"Built with [b]Godot Engine[/b] (MIT licence). Buildings modelled with [b]Sculta[/b].\nType: [b]Almendra[/b] and [b]Alegreya[/b] (SIL Open Font Licence).",
		]:
			body.add_child(_para(s, 18, ink, {"lh": 1.5, "align": 1}))
			body.add_child(_gap(18))
		body.add_child(_para("No chickens were harmed. They were, however, startled.", 18, Color.BLACK if K.contrast() else K.INK_SOFT, {"font": "italic", "lh": 1.5, "align": 1}))
		var row := _btn_row(_foot(pn))
		_button(row, "back", "Back", func(): _back(), {"def": true, "kind": "row"})

	func _render_settings() -> void:
		var pn := _panel("Settings", "wide settings")
		var body: VBoxContainer = pn.body
		var foot: VBoxContainer = _foot(pn)
		_default_id = "tab-" + _tab
		# Tabs sit above the scrolling list, so they are always within reach.
		var col: VBoxContainer = _scroll.get_parent()
		var tabs_wrap := _margin(0, 20, 0, 8)
		col.add_child(tabs_wrap)
		col.move_child(tabs_wrap, _scroll.get_index())
		var tabs := _hbox(6)
		tabs.alignment = BoxContainer.ALIGNMENT_CENTER
		tabs_wrap.add_child(tabs)
		var all_tabs: Array = []
		for t in Self_.TABS:
			all_tabs.append({"id": t.id, "label": t.label})
		all_tabs.append({"id": "controls", "label": "Controls"})
		for t in all_tabs:
			var tab_id: String = t.id
			_button(tabs, "tab-" + tab_id, t.label, func():
				_tab = tab_id
				_focus_memory["settings"] = "tab-" + tab_id
				Audio.ui_click()
				_render(), {"row": "tabs", "kind": "tab", "active": tab_id == _tab})

		body.add_theme_constant_override("separation", 6)
		body.custom_minimum_size.y = 328
		var desc_box := PanelContainer.new()
		desc_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := K.flat(Color(140 / 255.0, 47 / 255.0, 57 / 255.0, 0.1), 10)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 9
		sb.content_margin_bottom = 9
		desc_box.add_theme_stylebox_override("panel", sb)
		desc_box.custom_minimum_size.y = 51
		_desc = _para("", 17, Color.BLACK if K.contrast() else K.INK_SOFT, {"font": "italic", "lh": 1.3})
		_desc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		desc_box.add_child(_desc)

		if _tab == "controls":
			_render_controls(body)
		else:
			var tab: Dictionary = Self_.TABS[0]
			for t in Self_.TABS:
				if t.id == _tab:
					tab = t
			for row in tab.rows:
				_render_row(body, row)

		foot.add_child(desc_box)
		var btns := _btn_row(foot, 20)
		_button(btns, "back", "Done", func(): _back(), {"primary": true, "row": "foot", "kind": "row"})
		_button(btns, "reset", "Reset controls" if _tab == "controls" else "Reset all settings", func():
			if _tab == "controls":
				Settings.reset_bindings()
				Audio.ui_click()
				_remember()
				_render()
			else:
				_ask("Reset all settings?", "Everything returns to how it was when you first played. Your progress is kept.", "Reset", func():
					Settings.reset_all()
					_render()), {"row": "foot", "kind": "row"})

	func _render_row(body: Node, row: Dictionary) -> void:
		var key: String = row.key
		var desc: String = row.desc
		var widget: Control
		var kind: String = row.type
		if kind == "toggle":
			widget = K.Switch.new()
		elif kind == "choice":
			var labels: Array = []
			for c in row.choices:
				labels.append(c.label)
			widget = K.Segments.new(labels)
		else:
			widget = K.SliderBar.new()
		var r := K.Row.new(row.label, widget)
		r.id = "row-" + key
		r.row = "row-" + key
		_items.append(r)
		body.add_child(r)
		r.focus_entered.connect(func(): _set_desc(desc))

		var paint := func(animate := true) -> void:
			var v = Settings.values[key]
			if kind == "toggle":
				widget.set_on(bool(v), animate)
			elif kind == "choice":
				for i in row.choices.size():
					if row.choices[i].v == v:
						widget.set_index(i)
			else:
				widget.set_t((float(v) - row.min) / (row.max - row.min), Self_.fmt_value(row.fmt, float(v)))
		var set_ := func(value) -> void:
			Settings.set_value(key, value)
			Audio.ui_tick()

		if kind == "toggle":
			r.adjust = func(d: int) -> void:
				if d == 0 or (d > 0) != bool(Settings.values[key]):
					set_.call(not bool(Settings.values[key]))
		elif kind == "choice":
			var n: int = row.choices.size()
			var index := func() -> int:
				for i in n:
					if row.choices[i].v == Settings.values[key]:
						return i
				return -1
			r.adjust = func(d: int) -> void:
				var i: int = index.call()
				var next: int = (i + 1) % n if d == 0 else clampi(i + d, 0, n - 1)
				if next != i:
					set_.call(row.choices[next].v)
			r.pick = func(i: int) -> void:
				if i != index.call():
					set_.call(row.choices[i].v)
		else:
			var lo: float = row.min
			var hi: float = row.max
			var step: float = row.step
			r.adjust = func(d: int) -> void:
				if d == 0:
					return
				var val := float(Settings.values[key])
				var next: float = round(clampf(val + d * step, lo, hi) * 1000.0) / 1000.0
				if next != val:
					set_.call(next)
			r.pick = func(t: float) -> void:
				var val := float(Settings.values[key])
				var next: float = round(clampf(lo + round(t * (hi - lo) / step) * step, lo, hi) * 1000.0) / 1000.0
				if next != val:
					set_.call(next)
		paint.call(false)
		_paints.append(paint)

	func _set_desc(s: String) -> void:
		if _desc != null and is_instance_valid(_desc):
			_desc.set_text(s)

	func _render_controls(body: Node) -> void:
		var hc := K.contrast()
		_set_desc("Choose an action, then press the key you want for it. Esc cancels.")
		var note := _para("Mouse: [b]left drag[/b] look · [b]right drag[/b] steer · [b]both buttons[/b] walk on · [b]wheel[/b] zoom\nGamepad: [b]L-stick[/b] move · [b]R-stick[/b] look · [b]A[/b] jump · [b]X[/b] kick · [b]Y[/b] eat · [b]B[/b] whinny · [b]RT[/b] gallop · [b]LT[/b] walk · [b]LB[/b] buck · [b]RB[/b] dodge",
			15, Color.BLACK if hc else K.INK_SOFT, {"lh": 1.3, "align": 1})
		body.add_child(note)
		body.add_child(_gap(2))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(grid)
		var n := 0
		for a in Settings.ACTIONS:
			var action: String = a.id
			var codes: Array = Settings.values.bindings.get(action, [])
			var waiting: bool = _rebinding != null and _rebinding[0] == action
			var hint: String = a.hint if a.hint != "" else "Choose, then press the key you want. Esc cancels."
			var cell := PanelContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.mouse_filter = Control.MOUSE_FILTER_STOP
			cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			grid.add_child(cell)
			var line := _hbox(2)
			cell.add_child(line)
			var name_ := K.text(a.label, 17, K.CREAM if waiting else K.ink(), {"font": "medium", "lh": 1.3})
			name_.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			name_.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.add_child(name_)
			var slots: Array = []
			for slot in 2:
				var code: String = str(codes[slot]) if slot < codes.size() else ""
				var is_waiting: bool = waiting and _rebinding[1] == slot
				var s := Self_.Slot.new("" if (is_waiting or code == "") else Controls.key_label(code))
				if is_waiting:
					var wait_text := K.text("Press a key…", 17, K.CREAM, {"font": "medium_italic", "lh": 1.3})
					wait_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					line.add_child(wait_text)
				s.id = "bind-%s-%d" % [action, slot]
				s.data = {"r": n / 2, "c": (n % 2) * 2 + slot}
				s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				s.pressed.connect(func(): _start_rebind(action, slot))
				s.cleared.connect(func(): _clear_bind(action, slot))
				s.focus_entered.connect(func():
					_set_desc(hint)
					_style_cell(cell, true, waiting))
				s.focus_exited.connect(func(): _style_cell(cell, false, waiting))
				if is_waiting:
					s.custom_minimum_size.x = 8
					s.modulate.a = 0.0
				_items.append(s)
				slots.append(s)
				line.add_child(s)
			_style_cell(cell, false, waiting)
			# Clicking the name is the same as choosing the first key.
			cell.gui_input.connect(func(event: InputEvent):
				if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
					slots[0].grab_focus()
					_start_rebind(action, 0))
			n += 1

	func _style_cell(cell: PanelContainer, focused: bool, waiting: bool) -> void:
		if not is_instance_valid(cell):
			return
		var hc := K.contrast()
		var bg := Color(1, 1, 1, 0.35)
		var edge := Color.BLACK if hc else K.PARCH_EDGE
		if waiting:
			bg = K.BURGUNDY
			edge = K.GOLD
		elif focused:
			bg = Color(1, 1, 1, 0.75)
			edge = Color.BLACK if hc else K.BURGUNDY
		var sb := K.flat(bg, 11, 2, edge)
		sb.content_margin_left = 14
		sb.content_margin_right = 6
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		cell.add_theme_stylebox_override("panel", sb)

	func _start_rebind(action: String, slot: int) -> void:
		if _rebinding != null:
			return
		_rebinding = [action, slot]
		_focus_memory["settings"] = "bind-%s-%d" % [action, slot]
		_render()
		Controls.capture_next(func(code):
			_rebinding = null
			if code != null:
				var b: Dictionary = Settings.values.bindings.duplicate(true)
				# A key can only do one thing: take it away from whatever had it.
				for other in Settings.ACTIONS:
					var kept: Array = []
					for c in b.get(other.id, []):
						if c != code:
							kept.append(c)
					b[other.id] = kept
				var list: Array = b[action]
				if slot < list.size():
					list[slot] = code
				else:
					list.append(code)
				Settings.set_value("bindings", b)
				Audio.ui_click()
			else:
				Audio.ui_back()
			_render())

	## Delete or Backspace on a key empties that slot (but never an action's last key).
	func _clear_bind(action: String, slot: int) -> void:
		var b: Dictionary = Settings.values.bindings.duplicate(true)
		var list: Array = b.get(action, [])
		if slot >= list.size() or list.size() <= 1:
			Audio.ui_back()
			return
		list.remove_at(slot)
		_focus_memory["settings"] = "bind-%s-%d" % [action, mini(slot, list.size() - 1)]
		Settings.set_value("bindings", b)
		Audio.ui_tick()
		_render()

	# ------------------------------------------------------------------ keyboard and gamepad

	## Tells Godot's focus system where the arrow keys lead from each item: left and
	## right move within a row of buttons, up and down jump to the next row (landing on
	## the selected tab, or the first button of a row, rather than its far end).
	func _wire() -> void:
		var n := _items.size()
		var grid := {}
		var grid_rows := 0
		for it in _items:
			if it.row == "binds":
				grid[Vector2i(it.data.c, it.data.r)] = it
				grid_rows = maxi(grid_rows, it.data.r + 1)
		for i in n:
			var it: Control = _items[i]
			var left: Control = it
			var right: Control = it
			if i > 0 and _items[i - 1].row == it.row:
				left = _items[i - 1]
			if i < n - 1 and _items[i + 1].row == it.row:
				right = _items[i + 1]
			var up := _row_target(i, -1, grid, grid_rows)
			var down := _row_target(i, 1, grid, grid_rows)
			if it.row == "binds":
				var c: int = it.data.c
				var r: int = it.data.r
				left = grid.get(Vector2i(c - 1, r), it)
				right = grid.get(Vector2i(c + 1, r), it)
				up = grid.get(Vector2i(c, r - 1), up)
				down = grid.get(Vector2i(c, r + 1), down)
			it.focus_neighbor_left = it.get_path_to(left)
			it.focus_neighbor_right = it.get_path_to(right)
			it.focus_neighbor_top = it.get_path_to(up)
			it.focus_neighbor_bottom = it.get_path_to(down)

	func _row_target(i: int, step: int, grid: Dictionary, grid_rows: int) -> Control:
		var n := _items.size()
		var row: String = _items[i].row
		var j := i + step
		while j >= 0 and j < n and _items[j].row == row:
			j += step
		if j < 0 or j >= n:
			return _items[i]
		var target_row: String = _items[j].row
		if target_row == "binds":
			return grid.get(Vector2i(0, 0 if step > 0 else grid_rows - 1), _items[j])
		var first: Control = null
		for it in _items:
			if it.row == target_row:
				if first == null:
					first = it
				if it is Kit.Btn and it.active:
					return it
		return first

	func _unhandled_input(event: InputEvent) -> void:
		if not is_open() or _rebinding != null:
			return
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_back()
			return
		# If nothing has the focus (it can be lost when the window is clicked away from),
		# any direction key picks the menu up again.
		for a in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_accept"]:
			if event.is_action_pressed(a):
				var f := get_viewport().gui_get_focus_owner()
				if (f == null or not (f in _items)) and _items.size() > 0:
					get_viewport().set_input_as_handled()
					_items[0].grab_focus()
				return
