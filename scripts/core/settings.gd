# Player settings and saved progress (autoload "Settings").
# Stored as JSON in user:// so the game remembers how you like it between sessions.
extends Node

signal changed

const ACTIONS := [
	{"id": "forward", "label": "Go forward", "hint": "Away from the camera. Both mouse buttons do the same."},
	{"id": "back", "label": "Slow down / back up", "hint": "Dig your hooves in."},
	{"id": "left", "label": "Go left", "hint": "Heads to the left of the view. Sidesteps while the right mouse button steers."},
	{"id": "right", "label": "Go right", "hint": "Heads to the right of the view. Sidesteps while the right mouse button steers."},
	{"id": "autorun", "label": "Keep going (toggle)", "hint": "Walks on by itself until you stop it."},
	{"id": "gallop", "label": "Gallop", "hint": "Fast, but it uses stamina."},
	{"id": "walk", "label": "Walk quietly", "hint": "Slow and careful."},
	{"id": "jump", "label": "Jump", "hint": "Fences, gaps, small dignities."},
	{"id": "kick", "label": "Kick", "hint": "Front hooves or back, whichever end is nearer the problem."},
	{"id": "dodge", "label": "Dodge", "hint": "A quick hop the way you are steering, or backwards. Nothing can hit you mid-hop. Uses stamina."},
	{"id": "interact", "label": "Eat / nudge", "hint": "Apples, hay, water, anything edible."},
	{"id": "whinny", "label": "Whinny", "hint": "Call Sir Osric back, startle things."},
	{"id": "buck", "label": "Buck him off (hold)", "hint": "When he will not listen. He sulks."},
	{"id": "pause", "label": "Pause", "hint": ""},
]

# Binding codes: a physical key name as OS.get_keycode_string() gives it ("W", "Up",
# "Shift", "Space", "Escape"), or "MouseMiddle". (The left and right mouse buttons
# are the camera: left looks around, right steers.)
const DEFAULT_BINDINGS := {
	"forward": ["W", "Up"],
	"back": ["S", "Down"],
	"left": ["A", "Left"],
	"right": ["D", "Right"],
	"autorun": ["NumLock", "R"],
	"gallop": ["Shift"],
	"walk": ["C", "X"],
	"jump": ["Space"],
	"kick": ["F"],
	"dodge": ["Ctrl", "V"],
	"interact": ["E"],
	"whinny": ["Q"],
	"buck": ["B"],
	"pause": ["Escape", "P"],
}

const DEFAULT_SETTINGS := {
	# Gameplay
	"difficulty": "standard",  # gentle | standard | stubborn
	"hints": true,
	"gallop_toggle": false,
	"cam_sensitivity": 1.0,  # 0.2 .. 2
	"invert_y": false,
	"cam_shake": true,
	"cam_follow": true,  # swing back behind the horse when it moves
	# Video
	"fullscreen": true,
	"quality": "high",  # low | medium | high
	"shadows": true,
	"res_scale": 1.0,  # 0.5 .. 1
	"fov": 62.0,  # 50 .. 85
	"show_fps": false,
	# Audio (0..1)
	"master": 0.8,
	"music": 0.55,
	"sfx": 0.85,
	"voice": 0.7,
	# Accessibility
	"subtitle_size": "medium",  # small | medium | large
	"subtitle_bg": true,
	"high_contrast": false,
	"reduce_motion": false,
	"hold_to_buck": true,
	# Controls
	"bindings": DEFAULT_BINDINGS,
	# Bumped when the control scheme changes so old key lists are not kept.
	"controls_version": 2,
}

const CONTROLS_VERSION := 2

const DEFAULT_PROGRESS := {
	"has_save": false,
	"checkpoint": 0,
	"completed": false,
	"best_stars": 0,
	"best_glory": 0,
	"best_time": 0.0,
}

const FILE_SETTINGS := "user://settings.json"
const FILE_PROGRESS := "user://progress.json"

var values: Dictionary
var progress: Dictionary
## Set by test tools so a test run never reads or overwrites the player's real files.
var ephemeral := false


func _init() -> void:
	ephemeral = OS.get_cmdline_user_args().has("--ephemeral")
	var fresh := not FileAccess.file_exists(FILE_SETTINGS)
	values = _load(FILE_SETTINGS, DEFAULT_SETTINGS)
	progress = _load(FILE_PROGRESS, DEFAULT_PROGRESS)
	# A settings file from before the mouse became the camera: its key list would put
	# "kick" on the left button, which now looks around. Start the keys again.
	if not ephemeral and not fresh and not _saved_has(FILE_SETTINGS, "controls_version"):
		values.bindings = DEFAULT_BINDINGS.duplicate(true)
	values.controls_version = CONTROLS_VERSION
	# Make sure every action has a binding list even if the save is from an older build.
	for a in ACTIONS:
		if typeof(values.bindings.get(a.id)) != TYPE_ARRAY:
			values.bindings[a.id] = DEFAULT_BINDINGS[a.id].duplicate()


func _saved_has(path: String, key: String) -> bool:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return typeof(parsed) == TYPE_DICTIONARY and parsed.has(key) and int(parsed[key]) >= CONTROLS_VERSION


func _load(path: String, defaults: Dictionary) -> Dictionary:
	var out: Dictionary = defaults.duplicate(true)
	if ephemeral or not FileAccess.file_exists(path):
		return out
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return out  # corrupted file: fall back to defaults
	for k in defaults:
		if not parsed.has(k):
			continue
		var want := typeof(defaults[k])
		var got := typeof(parsed[k])
		# JSON only has floats, so ints come back as floats.
		if want == TYPE_INT and got == TYPE_FLOAT:
			out[k] = int(parsed[k])
		elif want == got:
			out[k] = parsed[k]
	return out


## Change one setting, save, and tell everyone who listens.
func set_value(key: String, value) -> void:
	values[key] = value
	save()
	changed.emit()


## Call `fn` (no arguments) whenever any setting changes.
func on_change(fn: Callable) -> void:
	changed.connect(fn)


func reset_all() -> void:
	values = DEFAULT_SETTINGS.duplicate(true)
	save()
	changed.emit()


func reset_bindings() -> void:
	set_value("bindings", DEFAULT_BINDINGS.duplicate(true))


func _write(path: String, data: Dictionary) -> void:
	if ephemeral:
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))


func save() -> void:
	_write(FILE_SETTINGS, values)


func save_progress(patch: Dictionary) -> void:
	progress.merge(patch, true)
	_write(FILE_PROGRESS, progress)


## Numbers that change with the difficulty choice.
func difficulty_tuning() -> Dictionary:
	match values.difficulty:
		"gentle":
			return {"pull": 0.6, "armor": 7, "glory_loss": 0.6, "urge_time": 1.4, "enemy_windup": 1.35, "sink_time": 1.35}
		"stubborn":
			return {"pull": 1.3, "armor": 4, "glory_loss": 1.3, "urge_time": 0.8, "enemy_windup": 0.8, "sink_time": 0.8}
	return {"pull": 1.0, "armor": 5, "glory_loss": 1.0, "urge_time": 1.0, "enemy_windup": 1.0, "sink_time": 1.0}
