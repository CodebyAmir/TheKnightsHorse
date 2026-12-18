# Keyboard, mouse and gamepad, folded into one set of game actions (autoload "Controls").
#
# Game actions are InputMap actions named "kh_<action>" (kh_forward, kh_jump, ...),
# built from Settings.values.bindings plus the fixed gamepad layout, so tests can drive
# the game with Input.action_press("kh_forward").
#
# It updates itself at the start of every frame (process_priority -100): there is no
# update() / end_frame() for anyone to call.
#
# The mouse works the way it does in World of Warcraft:
#   hold LEFT and drag    look around (the horse keeps going where it was going)
#   hold RIGHT and drag   steer: the horse turns to face where the camera looks
#   hold BOTH             walk on
#   wheel                 zoom
# The pointer hides while dragging and comes back where it was.
#
# The survival game calls set_profile("survival"): its own key table and gamepad layout
# (see Settings), and with Settings camera_mode "action" (its default) the mouse works
# as in most action games instead: the pointer is hidden and the mouse always turns the
# view, and the buttons are ordinary bindable keys ("MouseLeft" attack, "MouseRight"
# block, "MouseMiddle" lock on). Menus (gameplay false), holding Alt, or free_cursor
# bring the pointer back. camera_mode "classic" keeps the drags above; a click that
# does not become a drag then counts as a press of whatever the button is bound to.
extends Node

const SettingsScript = preload("res://scripts/core/settings.gd")

# Gamepad layout (fixed, as in the original): A jump, B whinny, X kick, Y eat,
# LB buck, RB dodge, LT walk, RT gallop, Start pause.
const PAD_BUTTON := {
	"jump": JOY_BUTTON_A, "whinny": JOY_BUTTON_B, "kick": JOY_BUTTON_X, "interact": JOY_BUTTON_Y,
	"buck": JOY_BUTTON_LEFT_SHOULDER, "pause": JOY_BUTTON_START, "autorun": JOY_BUTTON_LEFT_STICK,
	"dodge": JOY_BUTTON_RIGHT_SHOULDER,
}
## The triggers are axes in Godot; they count as pressed past 0.45, like the original.
const PAD_TRIGGER := {"walk": JOY_AXIS_TRIGGER_LEFT, "gallop": JOY_AXIS_TRIGGER_RIGHT}
const PAD_LABEL := {
	"jump": "A", "whinny": "B", "kick": "X", "interact": "Y", "buck": "LB", "walk": "LT", "gallop": "RT", "pause": "Start",
	"autorun": "L3", "dodge": "RB",
	"forward": "L-stick", "back": "L-stick", "left": "L-stick", "right": "L-stick",
}
## The left and right buttons belong to the camera; only the middle one can be bound.
const MOUSE_CODES := {"MouseMiddle": MOUSE_BUTTON_MIDDLE}

## The survival game's gamepad. A button may serve two actions: LB blocks on foot and
## kicks in the saddle (whoever reads them knows which applies).
const SV_PAD_BUTTON := {
	"jump": [JOY_BUTTON_A], "dodge": [JOY_BUTTON_B], "interact": [JOY_BUTTON_X], "mount": [JOY_BUTTON_Y],
	"attack": [JOY_BUTTON_RIGHT_SHOULDER], "block": [JOY_BUTTON_LEFT_SHOULDER], "kick": [JOY_BUTTON_LEFT_SHOULDER],
	"lock_on": [JOY_BUTTON_RIGHT_STICK], "autorun": [JOY_BUTTON_LEFT_STICK],
	"inventory": [JOY_BUTTON_BACK], "pause": [JOY_BUTTON_START],
	"map": [JOY_BUTTON_DPAD_UP], "whistle": [JOY_BUTTON_DPAD_DOWN], "build": [JOY_BUTTON_DPAD_LEFT], "craft": [JOY_BUTTON_DPAD_RIGHT],
}
const SV_PAD_TRIGGER := {"gallop": JOY_AXIS_TRIGGER_RIGHT, "hot_next": JOY_AXIS_TRIGGER_LEFT}
const SV_PAD_LABEL := {
	"jump": "A", "dodge": "B", "interact": "X", "mount": "Y", "attack": "RB", "block": "LB", "kick": "LB",
	"lock_on": "R3", "autorun": "L3", "inventory": "Back", "pause": "Start", "gallop": "RT", "hot_next": "LT",
	"map": "D-pad up", "whistle": "D-pad down", "build": "D-pad left", "craft": "D-pad right",
	"forward": "L-stick", "back": "L-stick", "left": "L-stick", "right": "L-stick", "walk": "L-stick",
}
## Mouse buttons the survival game can bind like keys.
const SV_MOUSE := {"MouseLeft": MOUSE_BUTTON_LEFT, "MouseRight": MOUSE_BUTTON_RIGHT, "MouseMiddle": MOUSE_BUTTON_MIDDLE}
## A press shorter than this that does not drag is a click (classic camera mode).
const CLICK_MS := 350
## Pixels the mouse must travel with a button held before it counts as a drag.
const DRAG_START := 3.0
const KEY_LABELS := {
	"Space": "Space", "Shift": "Shift", "Ctrl": "Ctrl", "Alt": "Alt", "Meta": "Win",
	"Up": "↑", "Down": "↓", "Left": "←", "Right": "→",
	"Escape": "Esc", "Enter": "Enter", "Tab": "Tab", "Backspace": "Backspace",
	"MouseLeft": "Left click", "MouseMiddle": "Middle click", "MouseRight": "Right click",
	"QuoteLeft": "`", "Minus": "-", "Equal": "=", "Comma": ",", "Period": ".", "Slash": "/",
	"Semicolon": ";", "Apostrophe": "'", "BracketLeft": "[", "BracketRight": "]", "BackSlash": "\\",
	"CapsLock": "Caps", "PageUp": "PgUp", "PageDown": "PgDn", "Insert": "Ins", "Delete": "Del",
}
## Stick dead zone of the original.
const STICK_DEAD := 0.18

## "kb" or "pad": whichever the player touched last.
var device := "kb"
## True while the game (not a menu) should receive gameplay input.
## When false, game actions read as idle (menus are open).
var gameplay := false
var move_x := 0.0  # -1 left .. 1 right (keys and stick together)
var move_y := 0.0  # -1 back .. 1 forward
## The same, split by where it came from: keys turn the horse, the stick points it.
var key_x := 0.0
var key_y := 0.0
var stick_x := 0.0
var stick_y := 0.0
## Camera look this frame (mouse drag, or right stick), in screen pixels.
var look_dx := 0.0
var look_dy := 0.0
## Mouse buttons held on the game view (not on a menu).
var lmb := false
var rmb := false
## True on the frame the right stick or a mouse drag moved the camera.
var looking := false
## Mouse wheel zoom this frame (+ = zoom out).
var zoom_delta := 0.0
## "horse" (the horse game, the default) or "survival". Change with set_profile().
var profile := "horse"
## Survival game: set true to show the pointer while the game keeps running.
var free_cursor := false

var _ids: Array[String] = []
var _names := {}  # action id -> StringName "kh_<id>"
var _pressed := {}  # went down this frame
var _prev := {}  # held at the last look
var _queued := {}  # press events seen since the last frame
var _any := false
var _any_queued := false
var _acc_dx := 0.0
var _acc_dy := 0.0
var _acc_zoom := 0.0
var _mmb := false
var _drag_px := 0.0
var _captured := false
var _cursor_home := Vector2.ZERO
var _capture = null  # Callable while waiting for a key to bind
var _device_listeners: Array[Callable] = []
var _menu_dir := ""
var _menu_t := 0.0
var _pad := -1
var _pad_axes := [0.0, 0.0, 0.0, 0.0]
# Survival game: mouse buttons bound like keys (button -> [action ids]), the ones held
# down as actions right now, when each went down, and whether the pointer is grabbed.
var _mouse_binds := {}
var _mb_down := {}
var _mb_at := {}
var _grabbed := false
var _focused := true


func _init() -> void:
	process_priority = -100
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Every action either game has: an InputMap action each.
	for a in SettingsScript.HORSE_ACTIONS + SettingsScript.SURVIVAL_ACTIONS:
		var id: String = a.id
		if _names.has(id):
			continue
		_ids.append(id)
		_names[id] = StringName("kh_" + id)
		_pressed[id] = false
		_prev[id] = false
		_queued[id] = false


## Switch to the keys, gamepad layout and mouse of "horse" (the horse game) or
## "survival" (the survival game). The survival game calls this once at start.
func set_profile(p: String) -> void:
	if p == profile:
		return
	profile = p
	_end_drag()
	_release_grab()
	Settings.use_profile(p)  # (emits changed, which rebuilds the input map)
	_rebuild()


## True when the survival game's action camera is on: the mouse always turns the view.
func action_cam() -> bool:
	return profile == "survival" and str(Settings.values.get("camera_mode", "action")) == "action"


## True while the pointer is hidden and grabbed by the action camera.
func cursor_grabbed() -> bool:
	return _grabbed


func _ready() -> void:
	_rebuild()
	Settings.on_change(_rebuild)
	# Menus accept W/A/S/D as well as the arrow keys, whatever the game bindings are.
	for pair in [["ui_up", KEY_W], ["ui_down", KEY_S], ["ui_left", KEY_A], ["ui_right", KEY_D]]:
		if InputMap.has_action(pair[0]):
			var ev := InputEventKey.new()
			ev.physical_keycode = pair[1]
			if not InputMap.action_has_event(pair[0], ev):
				InputMap.action_add_event(pair[0], ev)


## Turns a binding code ("W", "Up", "MouseLeft") into the input event that matches it
## (null if the code means nothing).
func event_for(code: String) -> InputEvent:
	if MOUSE_CODES.has(code):
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_CODES[code]
		return mb
	var key := OS.find_keycode_from_string(code)
	if key == KEY_NONE:
		return null
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	return ev


## (Re)builds the kh_* actions from the player's bindings. Runs whenever settings change.
func _rebuild() -> void:
	var bindings: Dictionary = Settings.values.bindings
	var sv := profile == "survival"
	_mouse_binds = {}
	_mb_down = {}
	for id in _ids:
		var action: StringName = _names[id]
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			# A key held during a rebind would otherwise stay "down" for ever.
			if Input.is_action_pressed(action):
				Input.action_release(action)
		else:
			InputMap.add_action(action, 0.45)
		for code in bindings.get(id, []):
			var c := str(code)
			if sv and SV_MOUSE.has(c):
				# Mouse buttons are followed by hand (_input), so that a click on a menu
				# or with the pointer out never swings an axe.
				var b: int = SV_MOUSE[c]
				if not _mouse_binds.has(b):
					_mouse_binds[b] = []
				_mouse_binds[b].append(id)
				continue
			var ev := event_for(c)
			if ev != null:
				InputMap.action_add_event(action, ev)
		var buttons: Array = SV_PAD_BUTTON.get(id, []) if sv else ([PAD_BUTTON[id]] if PAD_BUTTON.has(id) else [])
		for btn in buttons:
			var jb := InputEventJoypadButton.new()
			jb.button_index = btn
			InputMap.action_add_event(action, jb)
		var triggers: Dictionary = SV_PAD_TRIGGER if sv else PAD_TRIGGER
		if triggers.has(id):
			var jm := InputEventJoypadMotion.new()
			jm.axis = triggers[id]
			jm.axis_value = 1.0
			InputMap.action_add_event(action, jm)
		_prev[id] = false
		_queued[id] = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_end_drag()
		_focused = false
		_release_grab()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_focused = true


## Action camera: hide and grab the pointer while the game has it, give it back otherwise.
func _update_grab() -> void:
	var want := action_cam() and gameplay and not free_cursor and _capture == null and _focused \
		and not Input.is_physical_key_pressed(KEY_ALT)
	if want == _grabbed:
		return
	if want:
		_grabbed = true
		_end_drag()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		_release_grab()


func _release_grab() -> void:
	_mb_down = {}
	if not _grabbed:
		return
	_grabbed = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var vp := get_viewport()
	if vp != null:
		vp.warp_mouse(vp.get_visible_rect().size * 0.5)


## The actions a mouse button is bound to went down (survival game).
func _mouse_press(b: int) -> void:
	_any_queued = true
	for id: String in _mouse_binds.get(b, []):
		if gameplay:
			_queued[id] = true


## True while a mouse button bound to `id` is held as an action.
func _mouse_holds(id: String) -> bool:
	for b in _mb_down:
		if _mb_down[b] and _mouse_binds.get(b, []).has(id):
			return true
	return false


## The survival game's mouse in the action camera: returns true if it took the event.
func _action_mouse(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		if _grabbed:
			_acc_dx += event.screen_relative.x
			_acc_dy += event.screen_relative.y
		return true
	if not (event is InputEventMouseButton):
		return false
	var b: int = event.button_index
	if not event.pressed:
		_mb_down.erase(b)
		return _grabbed
	_set_device("kb")
	if not _grabbed:
		return false  # the pointer is out: the click belongs to whatever is under it
	get_viewport().set_input_as_handled()
	match b:
		MOUSE_BUTTON_WHEEL_DOWN: _acc_zoom += 1.0
		MOUSE_BUTTON_WHEEL_UP: _acc_zoom -= 1.0
		_:
			_mb_down[b] = true
			_mouse_press(b)
	return true


## True while the right button is steering the horse.
func steering() -> bool:
	return gameplay and rmb


func _held() -> bool:
	return lmb or rmb or _mmb


## Let go of the mouse: buttons up, pointer back where the drag began.
func _end_drag() -> void:
	lmb = false
	rmb = false
	_mmb = false
	_drag_px = 0.0
	if _captured:
		_captured = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().warp_mouse(_cursor_home)


func _input(event: InputEvent) -> void:
	if _capture != null:
		_capture_event(event)
		return
	if action_cam() and _action_mouse(event):
		return
	if event is InputEventMouseMotion:
		if _held():
			# Real screen pixels, whatever the window is scaled to.
			_acc_dx += event.screen_relative.x
			_acc_dy += event.screen_relative.y
			if not _captured:
				_drag_px += absf(event.screen_relative.x) + absf(event.screen_relative.y)
				if _drag_px > DRAG_START:
					# A real drag: hide the pointer and let the mouse travel for ever.
					_captured = true
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if event is InputEventKey:
		if event.pressed and not event.echo:
			_set_device("kb")
			_any_queued = true
	elif event is InputEventMouseButton:
		if event.pressed:
			_set_device("kb")
		else:
			# Classic mouse in the survival game: a click that never became a drag is a
			# press of whatever that button is bound to.
			var b: int = event.button_index
			if profile == "survival" and _drag_px <= DRAG_START and Time.get_ticks_msec() - int(_mb_at.get(b, 0)) < CLICK_MS \
					and ((b == MOUSE_BUTTON_LEFT and lmb) or (b == MOUSE_BUTTON_RIGHT and rmb) or (b == MOUSE_BUTTON_MIDDLE and _mmb)):
				_mouse_press(b)
			match event.button_index:
				MOUSE_BUTTON_LEFT: lmb = false
				MOUSE_BUTTON_RIGHT: rmb = false
				MOUSE_BUTTON_MIDDLE: _mmb = false
			if not _held():
				_end_drag()
	elif event is InputEventJoypadButton:
		if event.pressed:
			_set_device("pad")
			_any_queued = true
	if event.is_echo():
		return
	for id in _ids:
		if event.is_action_pressed(_names[id]):
			# A press that arrives while a menu is open belongs to the menu: it must not
			# also make the horse jump on the frame the menu closes.
			if gameplay or id == "pause":
				_queued[id] = true
			_prev[id] = true


## Mouse presses that no menu took: the game view got them.
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	var b: int = event.button_index
	if action_cam() and b != MOUSE_BUTTON_WHEEL_DOWN and b != MOUSE_BUTTON_WHEEL_UP:
		return  # (only the wheel, with the pointer out; the rest is _action_mouse())
	if b == MOUSE_BUTTON_LEFT or b == MOUSE_BUTTON_RIGHT or b == MOUSE_BUTTON_MIDDLE:
		if b != MOUSE_BUTTON_RIGHT:
			_any_queued = true
		if not gameplay:
			return
		if not _held():
			_drag_px = 0.0
			_cursor_home = get_viewport().get_mouse_position()
		_mb_at[b] = Time.get_ticks_msec()
		match b:
			MOUSE_BUTTON_LEFT: lmb = true
			MOUSE_BUTTON_RIGHT: rmb = true
			MOUSE_BUTTON_MIDDLE: _mmb = true
		return
	match b:
		MOUSE_BUTTON_WHEEL_DOWN:
			_acc_zoom += 1.0
		MOUSE_BUTTON_WHEEL_UP:
			_acc_zoom -= 1.0


func _capture_event(event: InputEvent) -> void:
	var code = ""
	if event is InputEventKey:
		# Nothing else (menu navigation, pause) should also react to this key press.
		get_viewport().set_input_as_handled()
		if not event.pressed or event.echo:
			return
		var key: int = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if key == KEY_ESCAPE:
			code = null
		else:
			code = OS.get_keycode_string(key)
			if code == "":
				return
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			code = "MouseMiddle"
		elif profile == "survival" and event.button_index == MOUSE_BUTTON_LEFT:
			code = "MouseLeft"
		elif profile == "survival" and event.button_index == MOUSE_BUTTON_RIGHT:
			code = "MouseRight"
		else:
			return  # left and right buttons are the camera, the wheel zooms
		get_viewport().set_input_as_handled()
		if not event.pressed:
			return
	elif event is InputEventJoypadButton:
		# A gamepad cannot type a key, but it can back out (B or Start).
		get_viewport().set_input_as_handled()
		if not event.pressed or (event.button_index != JOY_BUTTON_B and event.button_index != JOY_BUTTON_START):
			return
		code = null
	elif event is InputEventJoypadMotion or event is InputEventAction:
		get_viewport().set_input_as_handled()  # no wandering off through the menu meanwhile
		return
	else:
		return
	_finish_capture(code)


func _set_device(d: String) -> void:
	if device != d:
		device = d
		for l in _device_listeners.duplicate():
			if l.is_valid():
				l.call(d)
			else:
				_device_listeners.erase(l)


## fn.call(device) whenever the player switches between keyboard and gamepad.
func on_device_change(fn: Callable) -> void:
	_device_listeners.append(fn)


## Next key or mouse press becomes the answer: fn.call(code), or fn.call(null) if
## cancelled with Esc.
func capture_next(fn: Callable) -> void:
	_capture = fn


func cancel_capture() -> void:
	_capture = null


func _finish_capture(code) -> void:
	var cb = _capture
	_capture = null
	for id in _ids:
		_queued[id] = false
		_prev[id] = Input.is_action_pressed(_names[id])
	_any_queued = false
	if cb != null and cb.is_valid():
		cb.call(code)


func _find_pad() -> int:
	var pads := Input.get_connected_joypads()
	for p in pads:
		if Input.is_joy_known(p):
			return p
	return pads[0] if pads.size() > 0 else -1


static func _dz(v: float) -> float:
	return 0.0 if absf(v) < STICK_DEAD else (v - signf(v) * STICK_DEAD) / (1.0 - STICK_DEAD)


func _process(dt: float) -> void:
	_pad = _find_pad()
	var pad := _pad
	if pad >= 0:
		_pad_axes[0] = _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X))
		_pad_axes[1] = _dz(Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
		_pad_axes[2] = _dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X))
		_pad_axes[3] = _dz(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if absf(_pad_axes[0]) + absf(_pad_axes[1]) > 0.5:
			_set_device("pad")
	else:
		_pad_axes[0] = 0.0
		_pad_axes[1] = 0.0
		_pad_axes[2] = 0.0
		_pad_axes[3] = 0.0

	# Which actions went down since the last frame.
	_any = _any_queued
	_any_queued = false
	for id in _ids:
		var now := Input.is_action_pressed(_names[id]) or (not _mb_down.is_empty() and _mouse_holds(id))
		var hit: bool = _queued[id] or (now and not _prev[id])
		_pressed[id] = hit
		_prev[id] = now
		_queued[id] = false
		if hit:
			_any = true
			if device != "pad" and pad >= 0 and _pad_holds(pad, id):
				_set_device("pad")  # triggers are axes: no button event announces them

	# A menu opened in the middle of a drag: give the pointer back.
	if not gameplay and (_held() or _captured):
		_end_drag()
	if profile == "survival":
		_update_grab()

	# Look and zoom gathered since the last frame.
	look_dx = _acc_dx
	look_dy = _acc_dy
	zoom_delta = _acc_zoom
	_acc_dx = 0.0
	_acc_dy = 0.0
	_acc_zoom = 0.0

	# Movement: keys (turn and go) and stick (point where you want to go).
	var kx := 0.0
	var ky := 0.0
	if Input.is_action_pressed(_names["right"]): kx += 1.0
	if Input.is_action_pressed(_names["left"]): kx -= 1.0
	if Input.is_action_pressed(_names["forward"]): ky += 1.0
	if Input.is_action_pressed(_names["back"]): ky -= 1.0
	var sx := 0.0
	var sy := 0.0
	if pad >= 0:
		sx += _pad_axes[0]
		sy -= _pad_axes[1]
		# (In the survival game the d-pad is four buttons of its own: map, whistle, build, craft.)
		if profile != "survival":
			if Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_RIGHT): sx += 1.0
			if Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_LEFT): sx -= 1.0
			if Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_UP): sy += 1.0
			if Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_DOWN): sy -= 1.0
		# Right stick looks around.
		look_dx += _pad_axes[2] * 900.0 * dt
		look_dy += _pad_axes[3] * 600.0 * dt
	key_x = clampf(kx, -1.0, 1.0) if gameplay else 0.0
	key_y = clampf(ky, -1.0, 1.0) if gameplay else 0.0
	stick_x = clampf(sx, -1.0, 1.0) if gameplay else 0.0
	stick_y = clampf(sy, -1.0, 1.0) if gameplay else 0.0
	move_x = clampf(kx + sx, -1.0, 1.0) if gameplay else 0.0
	move_y = clampf(ky + sy, -1.0, 1.0) if gameplay else 0.0
	looking = gameplay and (look_dx != 0.0 or look_dy != 0.0)

	# Gamepad drives menus too. Godot's focus system makes the first step by itself;
	# holding the stick or the d-pad then repeats at the original's pace.
	if pad >= 0 and not gameplay and _capture == null:
		_pad_menu(pad, dt)
	else:
		_menu_dir = ""


func _pad_holds(pad: int, id: String) -> bool:
	if profile == "survival":
		for btn in SV_PAD_BUTTON.get(id, []):
			if Input.is_joy_button_pressed(pad, btn):
				return true
		return SV_PAD_TRIGGER.has(id) and Input.get_joy_axis(pad, SV_PAD_TRIGGER[id]) > 0.45
	if PAD_BUTTON.has(id) and Input.is_joy_button_pressed(pad, PAD_BUTTON[id]):
		return true
	return PAD_TRIGGER.has(id) and Input.get_joy_axis(pad, PAD_TRIGGER[id]) > 0.45


func _pad_menu(pad: int, dt: float) -> void:
	var ax: float = _pad_axes[0]
	var ay: float = _pad_axes[1]
	var dir := ""
	if Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_UP) or ay < -0.6: dir = "ui_up"
	elif Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_DOWN) or ay > 0.6: dir = "ui_down"
	elif Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_LEFT) or ax < -0.6: dir = "ui_left"
	elif Input.is_joy_button_pressed(pad, JOY_BUTTON_DPAD_RIGHT) or ax > 0.6: dir = "ui_right"
	if dir == "":
		_menu_dir = ""
		return
	if _menu_dir != dir:
		_menu_dir = dir
		_menu_t = 0.38
		return
	_menu_t -= dt
	if _menu_t <= 0.0:
		_menu_t = 0.11
		for is_down in [true, false]:
			var ev := InputEventAction.new()
			ev.action = dir
			ev.pressed = is_down
			Input.parse_input_event(ev)


## Held right now.
func down(action: String) -> bool:
	if not gameplay and action != "pause":
		return false
	return Input.is_action_pressed(_names[action]) or (not _mb_down.is_empty() and _mouse_holds(action))


## Went down this frame.
func pressed(action: String) -> bool:
	if not gameplay and action != "pause":
		return false
	return _pressed[action]


## Any key or button pressed this frame (for "press any key").
func any_pressed() -> bool:
	return _any


## Text for an on-screen prompt, matching the device in the player's hands
## ("W", "Space", "A").
func label(action: String) -> String:
	if device == "pad":
		return (SV_PAD_LABEL if profile == "survival" else PAD_LABEL).get(action, "?")
	var codes: Array = Settings.values.bindings.get(action, [])
	return key_label(str(codes[0])) if codes.size() > 0 else "unbound"


## Name of the movement control on the current device ("W A S D", "L-stick").
func move_label() -> String:
	if device == "pad":
		return "L-stick"
	var b: Dictionary = Settings.values.bindings
	var parts: Array[String] = []
	for id in ["forward", "left", "back", "right"]:
		var codes: Array = b.get(id, [])
		parts.append(key_label(str(codes[0])) if codes.size() > 0 else "?")
	return " ".join(parts)


## Readable name of a binding code ("Up" -> "↑", "MouseLeft" -> "Left click").
func key_label(code: String) -> String:
	if KEY_LABELS.has(code):
		return KEY_LABELS[code]
	if code.begins_with("Kp "):
		return "Num " + code.substr(3)
	return code
