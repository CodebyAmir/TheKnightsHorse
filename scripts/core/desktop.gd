# Window handling for the PC build (autoload "Desktop"): fullscreen, quitting.
# Keeps the Fullscreen setting and the actual window in step, both ways.
extends Node

## True when running as the installed game (always, in this build).
var is_app := true

## What the window was last told to be (null = not told yet).
var _applied = null
## Tests and screenshots pass --windowed, and headless runs have no window:
## then the window mode is never touched.
var _locked := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_locked = DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().has("--windowed")
	if _locked:
		return
	_apply(bool(Settings.values.fullscreen))
	Settings.on_change(_on_settings)


func quit() -> void:
	get_tree().quit()


func set_fullscreen(on: bool) -> void:
	if bool(Settings.values.fullscreen) != on:
		Settings.set_value("fullscreen", on)  # the change listener moves the window
	else:
		_apply(on)


func _on_settings() -> void:
	_apply(bool(Settings.values.fullscreen))


func _apply(on: bool) -> void:
	if _locked or _applied == on:
		return
	var was = _applied
	_applied = on
	if on:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	# Come back (or start) at a size that fits this screen, in the middle of it.
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var win := DisplayServer.window_get_size()
	var fits := win.x <= area.size.x and win.y <= area.size.y - 40
	if was == true or not fits:
		var want := Vector2(1600, 900)
		var k := minf(1.0, minf(area.size.x * 0.86 / want.x, area.size.y * 0.86 / want.y))
		win = Vector2i(want * k)
		DisplayServer.window_set_size(win)
		DisplayServer.window_set_position(area.position + (area.size - win) / 2)


## F11 or Alt+Enter switch at any time, and the setting follows.
func _input(event: InputEvent) -> void:
	if _locked or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: int = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	if key == KEY_F11 or ((key == KEY_ENTER or key == KEY_KP_ENTER) and event.alt_pressed):
		get_viewport().set_input_as_handled()
		var mode := DisplayServer.window_get_mode()
		set_fullscreen(mode == DisplayServer.WINDOW_MODE_WINDOWED or mode == DisplayServer.WINDOW_MODE_MAXIMIZED
			or mode == DisplayServer.WINDOW_MODE_MINIMIZED)
