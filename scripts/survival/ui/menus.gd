# The survival game's menus: the title (Continue / New game / How to play / Settings /
# Quit), naming your squire, pause, "You fell", and the survival How to Play.
# Everything else (the Settings screen with its key rebinding, the confirm box, the
# panel, buttons, keyboard and gamepad navigation, the opening animation) is the horse
# game's own Menus (scripts/ui/menus.gd), inherited untouched.
#
# Use as:  const SMenusM = preload("res://scripts/survival/ui/menus.gd")
#          var menus = SMenusM.SurvivalMenus.new({"continue_game": f, "new_game": f, ...})
#
# The old Menus picks what to draw by screen name, so the new screens borrow its names:
#   "title"    the survival title          "pause"   the survival pause
#   "help"     survival How to Play        "settings" the old screen, survival rows
#   "ledger"   choosing the squire's name  "failed"  You fell (death)
#   "credits"  survival credits
# Handlers (Callables, no arguments): continue_game, new_game (read chosen_name),
# resume, respawn, to_title, save_now; and, when given, create (opens the character
# creator in place of the naming screen) and edit_look (the pause menu's "Change your look").
extends RefCounted

const MenusM = preload("res://scripts/ui/menus.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const SaveM = preload("res://scripts/survival/save.gd")

## Names offered by "Another name". All of them fit on a saddle tag.
const NAMES := ["Wren", "Ash", "Rowan", "Tamsin", "Hob", "Bram", "Elsie", "Pip", "Corin", "Maud", "Tobin", "Nell", "Jory", "Fen"]

## The rows of the Settings tabs for this game: the horse game's, without the horse
## game's own (difficulty, bucking), with the camera mode in.
const SV_TABS := [
	{
		"id": "game", "label": "Gameplay", "rows": [
			{"key": "camera_mode", "label": "Camera", "type": "choice", "desc": "Action: the mouse always turns the view; left click attacks, right blocks, hold Alt for a pointer. Classic: drag with the mouse buttons to look, as in the horse game.",
				"choices": [{"v": "action", "label": "Action"}, {"v": "classic", "label": "Classic"}]},
			{"key": "hints", "label": "Hints", "type": "toggle", "desc": "Show what to do next, and the key prompts over things you can use."},
			{"key": "gallop_toggle", "label": "Run / gallop", "type": "choice", "desc": "Hold the key to run (or gallop when riding), or press once to switch it on and off.",
				"choices": [{"v": false, "label": "Hold"}, {"v": true, "label": "Toggle"}]},
			{"key": "cam_sensitivity", "label": "Camera speed", "type": "slider", "min": 0.2, "max": 2.0, "step": 0.1, "fmt": "x1", "desc": "How fast the camera turns when you look around."},
			{"key": "invert_y", "label": "Invert camera up/down", "type": "toggle", "desc": "Push up to look down, like a flight stick."},
			{"key": "cam_follow", "label": "Camera follows when riding", "type": "toggle", "desc": "The view swings round behind Pudding while you ride and are not turning it yourself."},
			{"key": "cam_shake", "label": "Camera shake", "type": "toggle", "desc": "A small jolt when you are hit or something heavy lands."},
		],
	},
	MenusM.TABS[1],
	MenusM.TABS[2],
	MenusM.TABS[3],
]


## A text box that the old Menus can treat like one of its buttons (it reads id, row,
## data and active from everything in its list).
class NameEdit extends LineEdit:
	var id := "name"
	var row := "name"
	var data := {}
	var active := false


class SurvivalMenus extends MenusM.Menus:
	const SM = preload("res://scripts/survival/ui/menus.gd")
	const SaveF = preload("res://scripts/survival/save.gd")

	## The name typed (or picked) on the naming screen; MainGame reads it in new_game.
	var chosen_name := "Wren"
	## Filled by MainGame before show_pause(): {day, clock, next, errand, where}.
	var pause_info := {}
	## Filled by MainGame before show_failed(): {cause, has_bed, sack}.
	var death_info := {}
	var _name_edit: NameEdit
	var _name_i := 0

	func _init(handlers: Dictionary) -> void:
		super(handlers)

	func show_naming() -> void:
		if _on.has("create"):
			Audio.ui_click()
			_call("create")
			return
		_stack = ["title", "ledger"]
		_render()

	# ------------------------------------------------------------------ title

	func _render_title() -> void:
		var left := clampf(_size.x * 0.06, 18.0, 110.0)
		var frame := _margin(int(left) + 24, 24, 24, 24)
		frame.set_anchors_preset(Control.PRESET_FULL_RECT)
		_holder.add_child(frame)
		var wrap := _vbox(0)
		wrap.custom_minimum_size.x = 490
		wrap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		frame.add_child(wrap)
		wrap.add_child(K.text("A squire, a horse, and a great deal of firewood", 18, Color(K.PARCH, 0.85), {"font": "italic", "lh": 1.3}))
		wrap.add_child(_gap(4))
		var glow := {"shadow": Color("3a2413"), "shadow_off": Vector2(0, 3), "glows": K.soft_shadow(1.0, 2.0, Vector2(0, 8))}
		var the := glow.duplicate()
		# Plain capitals (the display face's E reads as a euro sign).
		the.merge({"font": "bold", "lh": 0.95, "font_override": K.spaced("bold", 42 * 0.22)})
		wrap.add_child(K.text("THE", 42, K.GOLD, the))
		wrap.add_child(_gap(4))
		var big := glow.duplicate()
		big.merge({"font": "display_bold", "lh": 0.95})
		wrap.add_child(K.text("Knight’s", 100, K.PARCH, big))
		wrap.add_child(K.text("Horse", 100, K.GOLD_BRIGHT, big))
		wrap.add_child(_gap(14))
		wrap.add_child(K.text("Sir Osric has retired to a meadow.\nSomebody has to keep him alive.", 21, K.PARCH, {"font": "italic", "lh": 1.3}))
		wrap.add_child(_gap(26))
		var list := _vbox(9)
		wrap.add_child(list)
		if SaveF.exists():
			_button(list, "continue", "Continue", func():
				Audio.ui_click()
				_call("continue_game"), {"primary": true, "def": true, "sub": SaveF.summary()})
			_button(list, "new", "New Game", func():
				_ask("Start a new life?", "Your homestead, your chests and everything in them will be gone. Sir Osric will not notice.", "Start again", func(): show_naming()))
		else:
			_button(list, "new", "New Game", func():
				Audio.ui_click()
				show_naming(), {"primary": true, "def": true})
		_button(list, "help", "How to Play", func(): _push("help"))
		_button(list, "settings", "Settings", func(): _push("settings"))
		_button(list, "credits", "Credits", func(): _push("credits"))
		if Desktop.is_app:
			_button(list, "exit", "Quit Game", func():
				_ask("Leave the game?", "Your homestead is saved. Pudding will wait.", "Quit", func(): Desktop.quit()))
		var foot_text := "[kbd]↑[/kbd][kbd]↓[/kbd] choose   [kbd]Enter[/kbd] select  ·  mouse and gamepad work too"
		if Controls.device == "pad":
			foot_text = "[kbd]D-pad[/kbd] choose   [kbd]A[/kbd] select  ·  mouse and keyboard work too"
		var foot := K.text(foot_text, 14, Color(K.PARCH, 0.75), {"lh": 1.3})
		_holder.add_child(foot)
		foot.position = Vector2(left, _size.y - 22.0 - foot.get_combined_minimum_size().y)

	# ------------------------------------------------------------------ naming the squire

	func _render_ledger() -> void:
		var pn := _panel("Who are you?", "narrow")
		_note(pn.body, "Sir Osric calls you “squire”. Your mother called you something else.")
		var edit := SM.NameEdit.new()
		edit.text = chosen_name
		edit.max_length = 16
		edit.placeholder_text = "Wren"
		edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		edit.custom_minimum_size = Vector2(320, 58)
		edit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		edit.add_theme_font_override("font", K.font("display_bold"))
		edit.add_theme_font_size_override("font_size", 30)
		edit.add_theme_color_override("font_color", K.INK)
		edit.add_theme_color_override("font_placeholder_color", Color(K.INK_SOFT, 0.5))
		edit.add_theme_color_override("caret_color", K.BURGUNDY)
		edit.add_theme_color_override("selection_color", Color(K.GOLD, 0.45))
		var box := K.flat(Color(1, 1, 1, 0.5), 10, 2, K.EDGE)
		box.content_margin_left = 14
		box.content_margin_right = 14
		edit.add_theme_stylebox_override("normal", box)
		var ring := K.flat(Color(1, 1, 1, 0.62), 10, 3, Color.BLACK if K.contrast() else K.GOLD)
		ring.content_margin_left = 14
		ring.content_margin_right = 14
		edit.add_theme_stylebox_override("focus", ring)
		edit.text_changed.connect(func(t: String): chosen_name = t.strip_edges())
		edit.text_submitted.connect(func(_t: String): _begin())
		_items.append(edit)
		_name_edit = edit
		pn.body.add_child(edit)
		pn.body.add_child(_gap(10))
		pn.body.add_child(_para("They / them. Sir Osric will get it wrong anyway.", 15, Color.BLACK if K.contrast() else K.INK_SOFT, {"font": "italic", "lh": 1.3, "align": 1}))
		var row := _btn_row(_foot(pn), 14)
		_button(row, "another", "Another name", _another_name, {"row": "go", "kind": "row"})
		_button(row, "begin", "Begin", func(): _begin(), {"primary": true, "def": true, "row": "go", "kind": "row"})
		_default_id = "begin"

	func _another_name() -> void:
		_name_i = (_name_i + 1) % SM.NAMES.size()
		chosen_name = SM.NAMES[_name_i]
		Audio.ui_tick()
		if _name_edit != null and is_instance_valid(_name_edit):
			_name_edit.text = chosen_name

	func _begin() -> void:
		var n := chosen_name.strip_edges()
		if n == "":
			n = "Wren"
		# Keep it printable: subtitles show it in square brackets' company.
		n = n.replace("[", "").replace("]", "")
		chosen_name = n.substr(0, 16)
		Audio.ui_click()
		_call("new_game")

	# ------------------------------------------------------------------ pause

	func _render_pause() -> void:
		var pn := _panel("Paused", "narrow")
		var quips := [
			"Sir Osric is holding very still. He thinks it is tactical.",
			"Pudding is eating something. It is probably fine.",
			"The wolves have agreed to wait. Do not test this.",
		]
		_note(pn.body, quips[int(Time.get_ticks_msec() / 1000) % quips.size()])
		var info: Dictionary = pause_info
		if not info.is_empty():
			var now := _card("Day %d  ·  %s" % [int(info.get("day", 1)), str(info.get("clock", ""))])
			if str(info.get("where", "")) != "":
				now[1].add_child(_para("[b]Where:[/b] %s" % K.escape_bb(str(info.where)), 16.5, K.ink(), {"lh": 1.35}))
				now[1].add_child(_gap(4))
			if str(info.get("next", "")) != "":
				now[1].add_child(_para("[b]Next:[/b] %s" % K.escape_bb(str(info.next)), 16.5, K.ink(), {"lh": 1.35}))
				now[1].add_child(_gap(4))
			if str(info.get("errand", "")) != "":
				now[1].add_child(_para("[b]Sir Osric wants:[/b] [i]%s[/i]" % K.escape_bb(str(info.errand)), 16.5, K.ink(), {"lh": 1.35}))
			pn.body.add_child(now[0])
			pn.body.add_child(_gap(14))
		var list := _vbox(9)
		pn.body.add_child(list)
		_button(list, "resume", "Resume", func():
			Audio.ui_click()
			_call("resume"), {"primary": true, "def": true})
		if _on.has("edit_look"):
			_button(list, "look", "Change Your Look", func():
				Audio.ui_click()
				_call("edit_look"), {"sub": "Same squire, new face"})
		_button(list, "help", "How to Play", func(): _push("help"))
		_button(list, "settings", "Settings", func(): _push("settings"))
		_button(list, "quit", "Save and Quit to Title", func():
			Audio.ui_click()
			_call("to_title"))
		if Desktop.is_app:
			_button(list, "exit", "Save and Quit Game", func():
				_ask("Leave the game?", "Everything is saved where it stands. Pudding will wait.", "Quit", func():
					_call("save_now")
					Desktop.quit()))

	# ------------------------------------------------------------------ you fell

	func _render_failed() -> void:
		var info: Dictionary = death_info
		var pn := _panel("You fell", "narrow fail")
		_lead(pn.body, K.escape_bb(str(info.get("cause", "Something in the wild was quicker."))))
		var where := "your bed" if info.get("has_bed", false) else "the meadow"
		var lines := "You will wake at %s with empty hands." % where
		if info.get("sack", false):
			lines += " Your pack lies where you fell, marked on the map. Go and fetch it before something else does."
		lines += " Pudding has found the way home."
		_note(pn.body, lines)
		var list := _vbox(9)
		pn.body.add_child(list)
		_button(list, "respawn", "Wake up", func():
			Audio.ui_click()
			_call("respawn"), {"primary": true, "def": true, "sub": "At " + where})
		_button(list, "quit", "Quit to Title", func():
			Audio.ui_click()
			_call("to_title"))

	# ------------------------------------------------------------------ settings

	## The old Settings screen with this game's rows. (The old one reads its TABS from
	## its own file; the only change here is where the rows come from.)
	func _render_settings() -> void:
		var pn := _panel("Settings", "wide settings")
		var body: VBoxContainer = pn.body
		var foot: VBoxContainer = _foot(pn)
		_default_id = "tab-" + _tab
		var col: VBoxContainer = _scroll.get_parent()
		var tabs_wrap := _margin(0, 20, 0, 8)
		col.add_child(tabs_wrap)
		col.move_child(tabs_wrap, _scroll.get_index())
		var tabs := _hbox(6)
		tabs.alignment = BoxContainer.ALIGNMENT_CENTER
		tabs_wrap.add_child(tabs)
		var all_tabs: Array = []
		for t in SM.SV_TABS:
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
			var tab: Dictionary = SM.SV_TABS[0]
			for t in SM.SV_TABS:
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
				_ask("Reset all settings?", "Everything returns to how it was when you first played. Your homestead is kept.", "Reset", func():
					Settings.reset_all()
					_render()), {"row": "foot", "kind": "row"})

	# ------------------------------------------------------------------ how to play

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
		add_p.call(c1[1], "You are Sir Osric’s [b]squire[/b]. [b]Pudding[/b] the horse carries you and your loads. Sir Osric has retired and supervises.")
		add_p.call(c1[1], "Ride out, gather, bring it home, craft better tools, build a homestead that lasts the night. Then do it again, further out.")
		add_p.call(c1[1], "Tired of your face? [b]Change Your Look[/b] in the pause menu. Sir Osric will not notice. Pudding will.")
		var c2 := _card("Staying alive")
		add_li.call(c2[1], "[b]Hunger[/b] and [b]thirst[/b] fall all the time. Eat (cooked food is better), drink at a river or a well. Fed and watered, you heal.")
		add_li.call(c2[1], "[b]Night[/b] is dark and the wolves come out. Sleep in a bed to skip it; it also saves and sets where you wake.")
		add_li.call(c2[1], "From about the third day, some nights bring [b]raiders[/b]. Smoke on the road is the warning.")
		var c3 := _card("Carrying")
		add_li.call(c3[1], "Your [b]pack[/b] is small and heavy loads slow you down. Pudding’s [b]saddlebags[/b] hold far more: open them when you are close to the horse or riding.")
		add_li.call(c3[1], "[b]Chests[/b] at home keep things safe. Building and crafting take from the pack, the bags (if near) and the home chests.")
		add_li.call(c3[1], "If you fall, your pack stays where you fell as a sack.")
		for c in [c1, c2, c3]:
			c[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c[0].custom_minimum_size.x = 100
			grid.add_child(c[0])
		body.add_child(_gap(12))
		var fight := _card("Fighting")
		body.add_child(fight[0])
		var fg := _hbox(12)
		fight[1].add_child(fg)
		var f1 := VBoxContainer.new()
		var f2 := VBoxContainer.new()
		for v in [f1, f2]:
			v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			fg.add_child(v)
		add_li.call(f1, "Everyone has a [b]posture[/b] bar. Blows fill it; it drains when left alone. Full, it [b]breaks[/b], and they are wide open.")
		add_li.call(f1, "Press %s [b]just as a blow lands[/b] to [b]deflect[/b] it: no harm to you, and their posture takes it instead. Mashing the key makes the timing harder, not easier." % kb.call("block"))
		add_li.call(f1, "Holding the guard stops the blow but fills [i]your[/i] posture. Full, your guard breaks and you reel. Holding it also lets your posture settle faster.")
		add_li.call(f1, "Most things hit in [b]strings[/b] of two to four. Deflect each blow in time, like a drum; the last one of a string throws them badly off balance, and a string you turn [i]all[/i] of nearly breaks them. Watch for the beat that comes late.")
		add_li.call(f2, "A red mark on a broken enemy means a [b]deathblow[/b]: press %s. Creep up behind something that has not seen you and you can do the same. The bear needs two." % kb.call("attack"))
		add_li.call(f2, "Nothing sees you all at once: a [b]?[/b] fills over its head as it catches on, quicker the closer you are and the more noise you make. Full, it turns to a red [b]![/b]. Walk (%s) and keep behind things to get close." % kb.call("walk"))
		add_li.call(f2, "A [b]red warning[/b] over a head means no guard will stop what comes next. A [b]thrust[/b] or a charge: dodge [i]into[/i] it to stamp it down. A [b]sweep[/b]: jump it. A grab: get out of the way.")
		add_li.call(f2, "Locked on (%s), %s is a quick step the way you push. Hurt enemies steady slower: wear them down, then break them." % [kb.call("lock_on"), kb.call("dodge")])
		add_li.call(f2, "Felled in a fight? [b]Once a day[/b] you can get back up (%s) with half your health. Whatever did it thinks you are done for and wanders off: a fine moment to creep up behind it." % kb.call("attack"))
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
			k.custom_minimum_size.x = 92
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
			line.call("%s %s %s %s" % [kb.call("forward"), kb.call("left"), kb.call("back"), kb.call("right")], "Move")
			line.call("[kbd]Mouse[/kbd]", "Look around")
		line.call(kb.call("attack"), "Attack / chop / mine / eat")
		line.call(kb.call("block"), "Guard (tap in time to deflect)")
		line.call(kb.call("dodge"), "Dodge (a step when locked on)")
		line.call(kb.call("jump"), "Jump")
		line.call(kb.call("gallop"), "Run / gallop")
		line.call(kb.call("interact"), "Pick up, use, talk (hold: repair)")
		line.call(kb.call("mount"), "Mount / get down")
		line.call(kb.call("whistle"), "Whistle for Pudding")
		line.call(kb.call("inventory"), "Pack and saddlebags")
		line.call(kb.call("craft"), "Crafting")
		line.call(kb.call("build"), "Build")
		line.call(kb.call("map"), "Map")
		line.call("%s–%s" % [kb.call("hot_1"), kb.call("hot_8")], "Hotbar")
		line.call(kb.call("lock_on"), "Lock on")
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
			"[b]The Knight’s Horse[/b]\nThe Long Retirement of Sir Osric",
			"World, characters, animation and sound are all made in code:\nno purchased models, no recorded audio.",
			"Built with [b]Godot Engine[/b] (MIT licence). Buildings modelled with [b]Sculta[/b].\nType: [b]Almendra[/b] and [b]Alegreya[/b] (SIL Open Font Licence).",
		]:
			body.add_child(_para(s, 18, ink, {"lh": 1.5, "align": 1}))
			body.add_child(_gap(18))
		body.add_child(_para("No squires were harmed. Several were mildly inconvenienced.", 18, Color.BLACK if K.contrast() else K.INK_SOFT, {"font": "italic", "lh": 1.5, "align": 1}))
		var row := _btn_row(_foot(pn))
		_button(row, "back", "Back", func(): _back(), {"def": true, "kind": "row"})
