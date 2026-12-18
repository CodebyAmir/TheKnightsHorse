# Player settings and saved progress (autoload "Settings").
# Stored as JSON in user:// so the game remembers how you like it between sessions.
extends Node

signal changed

# Two games share these settings: the horse game (main.tscn, scripts/game) and the
# survival game (survival.tscn, scripts/survival). Each has its own list of actions and
# its own key table; use_profile() (called through Controls.set_profile()) picks the one
# that is running. Everything else (sound, video, camera feel) is shared.

## The horse game's actions, as its Controls tab lists them.
const HORSE_ACTIONS := [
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

## The survival game's actions: you are Sir Osric's squire, Pudding is your mount.
## (buck is the horse game's alone and is left out.)
const SURVIVAL_ACTIONS := [
	{"id": "forward", "label": "Move forward", "hint": "Away from the camera."},
	{"id": "back", "label": "Move back", "hint": "Towards the camera. On horseback: rein in, then back up."},
	{"id": "left", "label": "Move left", "hint": "To the left of the view."},
	{"id": "right", "label": "Move right", "hint": "To the right of the view."},
	{"id": "attack", "label": "Attack / use tool", "hint": "Swing whatever is in your hand. Hold for a heavy blow."},
	{"id": "block", "label": "Block", "hint": "Hold to guard. Better with a shield than with an axe, but an axe is better than your face."},
	{"id": "dodge", "label": "Dodge roll", "hint": "A roll the way you are moving. Nothing can hit you mid-roll. On horseback, a quick hop. Uses stamina."},
	{"id": "jump", "label": "Jump", "hint": "Logs, ditches, small dignities."},
	{"id": "gallop", "label": "Sprint / gallop", "hint": "Hold to run flat out on foot, or to gallop. Uses stamina."},
	{"id": "walk", "label": "Walk", "hint": "Slow and quiet."},
	{"id": "autorun", "label": "Keep going (toggle)", "hint": "Runs or rides on by itself until you stop it."},
	{"id": "interact", "label": "Use / pick up / talk", "hint": "Gather by hand, pick things up, open, talk."},
	{"id": "lock_on", "label": "Lock on", "hint": "Keep the camera and your blows on one enemy. Again to let go."},
	{"id": "mount", "label": "Mount / dismount", "hint": "Climb on Pudding, or off. She has to be close."},
	{"id": "whistle", "label": "Call your horse", "hint": "Pudding comes trotting. Eventually."},
	{"id": "kick", "label": "Horse kick", "hint": "In the saddle: Pudding kicks whatever is nearest, front or back."},
	{"id": "whinny", "label": "Whinny", "hint": "In the saddle: Pudding says something rude to the wildlife."},
	{"id": "sheathe", "label": "Put away / draw", "hint": "Hands free, or back to work."},
	{"id": "inventory", "label": "Inventory", "hint": "Your pack, and Pudding's saddlebags when she is near."},
	{"id": "craft", "label": "Crafting", "hint": ""},
	{"id": "build", "label": "Build", "hint": ""},
	{"id": "map", "label": "Map", "hint": ""},
	{"id": "hot_1", "label": "Hotbar 1", "hint": ""},
	{"id": "hot_2", "label": "Hotbar 2", "hint": ""},
	{"id": "hot_3", "label": "Hotbar 3", "hint": ""},
	{"id": "hot_4", "label": "Hotbar 4", "hint": ""},
	{"id": "hot_5", "label": "Hotbar 5", "hint": ""},
	{"id": "hot_6", "label": "Hotbar 6", "hint": ""},
	{"id": "hot_7", "label": "Hotbar 7", "hint": ""},
	{"id": "hot_8", "label": "Hotbar 8", "hint": ""},
	{"id": "hot_next", "label": "Next hotbar slot", "hint": "Left trigger on a gamepad."},
	{"id": "hot_prev", "label": "Previous hotbar slot", "hint": ""},
	{"id": "pause", "label": "Pause", "hint": ""},
]

## What the Controls tab lists: the actions of the game that is running (see use_profile()).
var ACTIONS: Array = HORSE_ACTIONS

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

## The survival game's keys. In its "action" camera mode the mouse always turns the
## view, so the left and right buttons are free to attack and block ("MouseLeft",
## "MouseRight"); hold Alt for a pointer.
const DEFAULT_SV_BINDINGS := {
	"forward": ["W", "Up"],
	"back": ["S", "Down"],
	"left": ["A", "Left"],
	"right": ["D", "Right"],
	"attack": ["MouseLeft"],
	"block": ["MouseRight"],
	"dodge": ["Ctrl", "V"],
	"jump": ["Space"],
	"gallop": ["Shift"],
	"walk": ["Z"],
	"autorun": ["NumLock", "R"],
	"interact": ["E"],
	"lock_on": ["MouseMiddle", "T"],
	"mount": ["F"],
	"whistle": ["H"],
	"kick": ["G"],
	"whinny": ["Q"],
	"sheathe": ["X"],
	"inventory": ["Tab", "I"],
	"craft": ["C"],
	"build": ["B"],
	"map": ["M"],
	"hot_1": ["1"],
	"hot_2": ["2"],
	"hot_3": ["3"],
	"hot_4": ["4"],
	"hot_5": ["5"],
	"hot_6": ["6"],
	"hot_7": ["7"],
	"hot_8": ["8"],
	"hot_next": [],
	"hot_prev": [],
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
	# Survival game: "action" (the mouse always turns the view; left click attacks, right
	# blocks) or "classic" (drag with the buttons to look and steer, as in the horse game).
	"camera_mode": "action",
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
	# Controls (on disk "bindings" is always the horse game's table)
	"bindings": DEFAULT_BINDINGS,
	"bindings_survival": DEFAULT_SV_BINDINGS,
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
## Whose keys values.bindings holds right now: "horse" (the default) or "survival".
var profile := "horse"
## The horse game's key table, parked here while the survival game's is in use.
var _horse_bindings := {}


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
	_fill_keys(values.bindings, HORSE_ACTIONS, DEFAULT_BINDINGS)
	_fill_keys(values.bindings_survival, SURVIVAL_ACTIONS, DEFAULT_SV_BINDINGS)


static func _fill_keys(table: Dictionary, actions: Array, defaults: Dictionary) -> void:
	for a in actions:
		if typeof(table.get(a.id)) != TYPE_ARRAY:
			table[a.id] = defaults[a.id].duplicate()


## Switch values.bindings and ACTIONS to the keys of the game that is running:
## "horse" or "survival". (Controls.set_profile() calls this and rebuilds the input.)
func use_profile(p: String) -> void:
	if p == profile:
		return
	if p == "survival":
		_horse_bindings = values.bindings
		values.bindings = values.bindings_survival
		ACTIONS = SURVIVAL_ACTIONS
	else:
		values.bindings_survival = values.bindings
		values.bindings = _horse_bindings
		ACTIONS = HORSE_ACTIONS
	profile = p
	changed.emit()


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
	if key == "bindings" and profile == "survival":
		values.bindings_survival = value
	save()
	changed.emit()


## Call `fn` (no arguments) whenever any setting changes.
func on_change(fn: Callable) -> void:
	changed.connect(fn)


func reset_all() -> void:
	values = DEFAULT_SETTINGS.duplicate(true)
	if profile == "survival":
		_horse_bindings = values.bindings
		values.bindings = values.bindings_survival
	save()
	changed.emit()


## Back to the default keys of the game that is running.
func reset_bindings() -> void:
	set_value("bindings", (DEFAULT_SV_BINDINGS if profile == "survival" else DEFAULT_BINDINGS).duplicate(true))


func _write(path: String, data: Dictionary) -> void:
	if ephemeral:
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))


func save() -> void:
	if profile != "survival":
		_write(FILE_SETTINGS, values)
		return
	# On disk "bindings" stays the horse game's table, whichever game is running.
	var data := values.duplicate()
	data.bindings = _horse_bindings
	data.bindings_survival = values.bindings
	_write(FILE_SETTINGS, data)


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
