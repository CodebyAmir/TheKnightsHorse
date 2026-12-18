# In-game interface: Sir Osric's armour and glory, Pudding's stamina, the quest,
# subtitles, hints, and the rein-tug indicator.
# Use as:  const HudM = preload("res://scripts/ui/hud.gd");  var hud = HudM.Hud.new();  add_child(hud)
#
# Records arrive as Dictionaries:
#   TugInfo    {angle, strength, label, danger, time01, resisting}
#   PromptInfo {key, text, progress (optional)}
#   MarkerInfo {x, y, behind, kind, label, dist}
#              x / y in viewport pixels of the stretched canvas
#              kind: a diamond is what Sir Osric wants ("danger" red, "want" / "safe" gold);
#              a green arrow is what the horse should do ("do", "goal")
# Text that was HTML is markup: [b] [i] [kbd]W[/kbd] and \n (see Kit.Rich).
extends RefCounted

const Kit = preload("res://scripts/ui/kit.gd")


## Makes player-facing text safe to put inside markup (the original's escapeHtml).
static func escape_bb(s: String) -> String:
	return Kit.escape_bb(s)


## What the dialogue system talks to: one subtitle line at a time, typed out.
class SubtitleView:
	var _hud

	func _init(hud) -> void:
		_hud = hud

	func show_line(who: String, name: String, text: String) -> void:
		_hud._sub_show(who, name, text)

	func reveal(n: int) -> void:
		_hud._sub_reveal(n)

	func hide_line() -> void:
		_hud._sub_hide()


## Sir Osric's armour: a row of little shields.
class Pips extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var cur := 0
	var max_ := 0
	var shake := 0.0  # seconds left of the "ouch" shake
	## Pot lids: spare protection, drawn as round pips after the shields.
	var extra := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(0, 22)

	func set_pips(cur_: int, max__: int, extra_ := 0) -> void:
		cur = cur_
		max_ = max__
		extra = extra_
		var n := max_ + extra
		custom_minimum_size = Vector2(n * 19 + maxi(n - 1, 0) * 4, 22)
		queue_redraw()

	func _draw() -> void:
		var dx := 0.0
		if shake > 0.0:
			# The original's keyframes: -5, 5, -3, 2 px at 20/40/60/80 %.
			var t := 1.0 - shake / 0.45
			var keys := [0.0, -5.0, 5.0, -3.0, 2.0, 0.0]
			var f := clampf(t, 0.0, 1.0) * 5.0
			var i := mini(int(f), 4)
			dx = lerpf(keys[i], keys[i + 1], f - i)
		var hc := K.contrast()
		for i in max_:
			var rect := Rect2(dx + i * 23.0, 0, 19, 22)
			if i < cur:
				K.draw_shield(self, rect, Color("2a2f3a") if hc else Color("aeb4c2"), Color.BLACK if hc else Color("5d6472"), false)
			else:
				K.draw_shield(self, rect, K.CLEAR, Color.BLACK if hc else Color(Color("a8946c"), 0.8), true)
		for i in extra:
			# A pot lid: round, with a knob.
			var c := Vector2(dx + (max_ + i) * 23.0 + 9.5, 11.0)
			draw_circle(c, 9.0, Color.BLACK if hc else Color("6b5a3a"), true, -1.0, true)
			draw_circle(c, 7.2, Color("2a2f3a") if hc else Color("c9a24a"), true, -1.0, true)
			draw_circle(c, 2.4, Color.BLACK if hc else Color("6b5a3a"), true, -1.0, true)


## The rein gauge: an arc, and a knob that swings to show which way he is hauling.
class TugGauge extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var deg := 0.0
	var pull := 0.5
	var danger := false
	var resisting := false
	var pulse := 0.0  # 0..1 phase of the knob's throb

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(250, 62)

	func _draw() -> void:
		var pivot := Vector2(125, 62)
		var rim := PackedVector2Array()
		for i in 41:
			var a := PI * i / 40.0
			rim.append(pivot + Vector2(-cos(a) * 123.0, -sin(a) * 60.0))
		# Soft drop shadow, then the dark bowl, then the arc itself.
		var sh := PackedVector2Array()
		for p in rim:
			sh.append(p + Vector2(0, 3))
		draw_polyline(sh, Color(0, 0, 0, 0.28), 6.0, true)
		var pts := PackedVector2Array([pivot])
		var cols := PackedColorArray([Color(K.DARK, 0.7)])
		for p in rim:
			pts.append(p)
			cols.append(Color(K.DARK, 0.25))
		draw_polygon(pts, cols)
		draw_polyline(rim, Color("a6e07a") if resisting else Color(K.PARCH, 0.92), 4.0, true)
		draw_style_box(K.flat(K.PARCH, 2), Rect2(123, -9, 4, 16))
		# The knob rides 104 px out from the pivot, like the original's needle.
		var a := deg_to_rad(deg)
		var c := pivot + Vector2(sin(a), -cos(a)) * 104.0
		var s := 1.0 + 0.18 * (0.5 - 0.5 * cos(pulse * TAU))
		var col := K.DANGER if danger else K.GOLD
		draw_circle(c, (15.0 + pull * 9.0) * s, Color(col, 0.4 if danger else 0.35), true, -1.0, true)
		draw_circle(c, 15.0 * s, K.INK, true, -1.0, true)
		draw_circle(c, 12.0 * s, col, true, -1.0, true)


## The action prompt: a dark pill that fills with red while a key is held.
class PromptBox extends PanelContainer:
	const K = preload("res://scripts/ui/kit.gd")
	var progress := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_progress(v: float) -> void:
		v = clampf(v, 0.0, 1.0)
		if v != progress:
			progress = v
			queue_redraw()

	func _draw() -> void:
		if progress <= 0.0:
			return
		var r := size.y * 0.5
		var pill := K.rrect_points(Rect2(Vector2.ZERO, size), r, r, r, r, 10)
		var x := size.x * progress
		if x < 1.5:
			return  # too thin a sliver to fill
		var red := Color(200 / 255.0, 65 / 255.0, 47 / 255.0, 0.75)
		if x > size.x - 0.5:
			draw_colored_polygon(pill, red)
			return
		var cut := PackedVector2Array([Vector2(0, 0), Vector2(x, 0), Vector2(x, size.y), Vector2(0, size.y)])
		for poly in Geometry2D.intersect_polygons(pill, cut):
			if poly.size() >= 3 and not Geometry2D.triangulate_polygon(poly).is_empty():
				draw_colored_polygon(poly, red)


## A marker floating over something in the world (or pinned to the screen edge when
## that thing is off screen or behind the camera).
class Marker extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var kind := "goal"
	var label := ""
	var dist := ""
	var off := false
	var bob := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var lift := -4.2 * (0.5 - 0.5 * cos(bob * TAU))
		if kind == "do" or kind == "goal":
			# What the horse should do: a green arrow pointing down at it.
			var arrow := PackedVector2Array([Vector2(-6, -16), Vector2(6, -16), Vector2(6, -1), Vector2(15, -1), Vector2(0, 16), Vector2(-15, -1), Vector2(-6, -1)])
			draw_set_transform(Vector2(0, lift + 2.0), 0.0)
			draw_colored_polygon(arrow, Color(0, 0, 0, 0.3))
			draw_set_transform(Vector2(0, lift), 0.0)
			draw_colored_polygon(arrow, Color("3f9a3a") if not K.contrast() else Color("1f6a1f"))
			var ring := arrow.duplicate()
			ring.append(arrow[0])
			draw_polyline(ring, Color.WHITE, 2.5, true)
		else:
			# What Sir Osric wants: a diamond. Red when it will hurt, gold when it will not.
			var fill := K.GOLD
			var edge := K.INK
			if kind == "danger":
				fill = K.DANGER
				edge = Color.WHITE
			draw_set_transform(Vector2(0, lift + 2.0), PI * 0.25)
			draw_style_box(K.flat(Color(0, 0, 0, 0.3), 7), Rect2(-14, -14, 28, 28))
			draw_set_transform(Vector2(0, lift), PI * 0.25)
			var s := K.flat(fill, 6, 3, edge)
			s.corner_radius_bottom_right = 2
			draw_style_box(s, Rect2(-13, -13, 26, 26))
			if kind == "danger":
				draw_set_transform(Vector2(0, lift), 0.0)
				K.draw_text(self, Vector2(-K.measure("!", K.font("bold"), 18) * 0.5, 6.0), "!", K.font("bold"), 18, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0)
		_line(label, K.font("bold"), 15, -46.0, 1.0)
		_line(dist, K.font("medium"), 13, 22.0, 0.95)

	func _line(s: String, f: Font, px: int, top: float, alpha: float) -> void:
		if s == "":
			return
		var w := K.measure(s, f, px)
		var at := Vector2(round(-w * 0.5), top + (px * 1.36 - (f.get_ascent(px) + f.get_descent(px))) * 0.5 + f.get_ascent(px))
		# A dark plate behind the words, so they read against sky, plaster and grass alike.
		var pad := Vector2(8, 2)
		# A marker pinned to the edge of the screen keeps its words on screen too.
		var area := get_parent_area_size()
		if area.x > 0.0:
			var margin := 6.0
			at.x = clampf(at.x, margin + pad.x - position.x, area.x - margin - pad.x - w - position.x)
		var line_h := f.get_ascent(px) + f.get_descent(px)
		draw_style_box(K.flat(Color(0.11, 0.07, 0.04, 0.62), 9), Rect2(at.x - pad.x, at.y - f.get_ascent(px) - pad.y, w + pad.x * 2.0, line_h + pad.y * 2.0))
		K.draw_text(self, at + Vector2(0, 1), s, f, px, Color(0, 0, 0, 0.5 * alpha), 1)
		K.draw_text(self, at, s, f, px, Color(1, 1, 1, alpha))


class Hud extends CanvasLayer:
	const K = preload("res://scripts/ui/kit.gd")
	const Self_ = preload("res://scripts/ui/hud.gd")

	## The subtitle view the dialogue system drives: show_line / reveal / hide_line.
	var view

	var _ui: Control  # everything, scaled to the interface zoom
	var _root: Control  # the plates and gauges that show_(false) hides
	var _marker_layer: Control
	var _size := Vector2(1600, 900)
	var _zoom := 1.0

	var _knight: PanelContainer
	var _knight_name: Kit.Rich
	var _pips: Pips
	var _glory_row: HBoxContainer
	var _glory_bar: Kit.Bar
	var _glory_num: Kit.Rich
	var _glory_fx := ""  # "up" | "down" while the meter reacts
	var _glory_t := 0.0
	var _quest: PanelContainer
	var _quest_tag: Kit.Rich
	var _quest_text: Kit.Rich
	var _quest_dist: Kit.Rich
	var _quest_pulse := 0.0
	var _task_tag: Kit.Rich
	var _task_text: Kit.Rich
	var _task_gap: Control
	var _last_task := ""
	## Short feedback in the middle of the screen: {node, age, kind}.
	var _pop_box: Control
	var _pops: Array = []
	## The three one-time callouts beside the gauges (armour, Glory, stamina).
	var _basics: Array = []
	var _basics_step := -1
	var _basics_t := 0.0
	var _horse: PanelContainer
	var _horse_name: Kit.Rich
	var _stamina_bar: Kit.Bar
	var _stamina_note: Kit.Rich
	var _winded := false
	var _stamina_low := false
	var _winded_t := 0.0
	var _toast_box: Control
	var _toasts: Array = []  # {node, age, kind}
	var _tug_gauge: TugGauge
	var _tug_label: PanelContainer
	var _tug_text: Kit.Rich
	var _tug_time: Kit.Bar
	var _tug_on := false
	var _tug_deg := 0.0
	var _tug_danger := false
	var _prompt: PromptBox
	var _prompt_row: HBoxContainer
	var _hint: PanelContainer
	var _hint_text: Kit.Rich
	var _hint_in := 0.0
	var _banner: VBoxContainer
	var _banner_t := -1.0
	var _chapter: VBoxContainer
	var _chapter_t := -1.0
	var _sub: PanelContainer
	var _sub_text: Kit.Rich
	var _sub_tag: PanelContainer
	var _sub_name: Kit.Rich
	var _sub_who := "knight"
	var _skip: Kit.Rich
	var _flash_hurt: TextureRect
	var _flash_glory: TextureRect
	var _flash_t := 0.0
	var _flash: TextureRect
	var _fps: Kit.Rich
	var _bar_top: ColorRect
	var _bar_bottom: ColorRect
	var _bars_on := false
	var _bars := 0.0  # 0..1 how far the letterbox is in
	var _fade_layer: CanvasLayer
	var _fade: ColorRect
	var _fade_tween: Tween
	var _markers := {}

	var _hint_id := ""
	var _hint_html := ""
	## Seconds left of a timed hint (0 = no timed hint on screen).
	var _hint_timer := 0.0
	var _full_text := ""
	var _last_stamina := -1
	var _last_dist := -1
	var _last_prompt := ""
	var _last_tug := ""
	var _last_objective := ""
	var _seen_hints := {}

	func _init() -> void:
		layer = 10
		process_mode = Node.PROCESS_MODE_ALWAYS
		_build()
		view = SubtitleView.new(self)
		apply_settings()

	func _ready() -> void:
		get_viewport().size_changed.connect(_fit)
		_fit()
		Controls.on_device_change(_on_device)

	# ------------------------------------------------------------------ building

	static func _quiet(c: Control) -> Control:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return c

	static func _full(c: Control) -> Control:
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return c

	func _build() -> void:
		_ui = _quiet(Control.new())
		_ui.theme = K.theme()
		add_child(_ui)

		_bar_top = ColorRect.new()
		_bar_top.color = K.NIGHT
		_ui.add_child(_quiet(_bar_top))
		_bar_bottom = ColorRect.new()
		_bar_bottom.color = K.NIGHT
		_ui.add_child(_quiet(_bar_bottom))

		_marker_layer = _full(Control.new())
		_marker_layer.visible = false
		_ui.add_child(_marker_layer)
		_root = _full(Control.new())
		_root.visible = false
		_ui.add_child(_root)

		# --- Sir Osric
		_knight = PanelContainer.new()
		_root.add_child(_quiet(_knight))
		var k_row := HBoxContainer.new()
		k_row.add_theme_constant_override("separation", 12)
		_knight.add_child(_quiet(k_row))
		var helm := K.Icon.new("helm", Vector2(46, 46), Color("d4d8e2"))
		helm.badge = K.BURGUNDY
		helm.badge_ring = K.GOLD
		helm.inset = 8
		helm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		k_row.add_child(helm)
		var k_body := VBoxContainer.new()
		k_body.add_theme_constant_override("separation", 7)
		k_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		k_row.add_child(_quiet(k_body))
		_knight_name = K.text("Sir Osric", 20, K.INK, {"font": "display_bold", "lh": 1.0})
		k_body.add_child(_knight_name)
		_pips = Pips.new()
		k_body.add_child(_pips)
		_glory_row = HBoxContainer.new()
		_glory_row.add_theme_constant_override("separation", 7)
		k_body.add_child(_quiet(_glory_row))
		var laurel := K.Icon.new("star", Vector2(18, 18), Color("c8992c"))
		laurel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_glory_row.add_child(laurel)
		_glory_bar = K.Bar.new(150, 13)
		_glory_bar.ticks = [0.45, 0.75]
		_glory_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_glory_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_glory_row.add_child(_glory_bar)
		_glory_num = K.text("50", 16, K.INK, {"font": "bold", "lh": 1.2, "align": 2})
		_glory_num.custom_minimum_size.x = 34
		_glory_row.add_child(_glory_num)

		_toast_box = _quiet(Control.new())
		_root.add_child(_toast_box)

		# --- quest
		_quest = PanelContainer.new()
		_root.add_child(_quiet(_quest))
		var q_body := VBoxContainer.new()
		q_body.add_theme_constant_override("separation", 2)
		_quest.add_child(_quiet(q_body))
		_quest_tag = K.text("HIS QUEST", 13, K.BURGUNDY, {"font": "display_bold", "lh": 1.25, "font_override": K.spaced("display_bold", 13 * 0.14)})
		q_body.add_child(_quest_tag)
		_quest_text = K.text("", 18, K.INK, {"font": "italic", "lh": 1.25, "wrap": 294.0})
		q_body.add_child(_quest_text)
		# The second layer: what that means for a horse, right now.
		_task_gap = Control.new()
		_task_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_task_gap.custom_minimum_size = Vector2(0, 5)
		_task_gap.visible = false
		q_body.add_child(_task_gap)
		_task_tag = K.text("YOUR JOB", 13, K.GREEN, {"font": "display_bold", "lh": 1.25, "font_override": K.spaced("display_bold", 13 * 0.14)})
		_task_tag.visible = false
		q_body.add_child(_task_tag)
		_task_text = K.text("", 17, K.INK, {"font": "medium", "lh": 1.28, "wrap": 294.0})
		_task_text.visible = false
		q_body.add_child(_task_text)
		_quest_dist = K.text("", 14, K.INK_SOFT, {"font": "italic", "lh": 1.3})
		q_body.add_child(_quest_dist)

		# --- Pudding
		_horse = PanelContainer.new()
		_root.add_child(_quiet(_horse))
		var h_row := HBoxContainer.new()
		h_row.add_theme_constant_override("separation", 12)
		_horse.add_child(_quiet(h_row))
		var shoe := K.Icon.new("horseshoe", Vector2(38, 38), K.PARCH)
		shoe.badge = K.GREEN
		shoe.badge_ring = K.GOLD
		shoe.inset = 8
		shoe.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h_row.add_child(shoe)
		var h_body := VBoxContainer.new()
		h_body.add_theme_constant_override("separation", 6)
		h_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h_body.alignment = BoxContainer.ALIGNMENT_CENTER
		h_row.add_child(_quiet(h_body))
		var h_top := HBoxContainer.new()
		h_top.add_theme_constant_override("separation", 10)
		h_body.add_child(_quiet(h_top))
		_horse_name = K.text("Pudding", 20, K.INK, {"font": "display_bold", "lh": 1.0})
		h_top.add_child(_horse_name)
		_stamina_note = K.text("", 14, K.DANGER, {"font": "bold_italic", "lh": 1.0})
		_stamina_note.size_flags_vertical = Control.SIZE_SHRINK_END
		h_top.add_child(_stamina_note)
		_stamina_bar = K.Bar.new(150, 13)
		_stamina_bar.value = 1.0
		_stamina_bar.set_colors(Color("8fc46a"), Color("5d9a45"))
		h_body.add_child(_stamina_bar)

		# --- rein tug
		_tug_gauge = TugGauge.new()
		_tug_gauge.visible = false
		_root.add_child(_tug_gauge)
		_tug_label = PanelContainer.new()
		_tug_label.visible = false
		_root.add_child(_quiet(_tug_label))
		_tug_text = K.text("", 17, K.PARCH, {"lh": 1.3, "bold_color": K.GOLD_BRIGHT})
		_tug_label.add_child(_tug_text)
		_tug_time = K.Bar.new(170, 5)
		_tug_time.visible = false
		_root.add_child(_tug_time)

		# --- prompt and hint
		_prompt = PromptBox.new()
		_prompt.visible = false
		_root.add_child(_prompt)
		_prompt_row = HBoxContainer.new()
		_prompt_row.add_theme_constant_override("separation", 10)
		_prompt.add_child(_quiet(_prompt_row))

		_hint = PanelContainer.new()
		_hint.visible = false
		_root.add_child(_quiet(_hint))
		var hint_row := HBoxContainer.new()
		hint_row.add_theme_constant_override("separation", 12)
		_hint.add_child(_quiet(hint_row))
		var hint_icon := K.Icon.new("horseshoe", Vector2(30, 30), K.INK)
		hint_icon.badge = K.GOLD
		hint_icon.inset = 6
		hint_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hint_row.add_child(hint_icon)
		_hint_text = K.text("", 18, K.PARCH, {"lh": 1.35, "bold_color": K.GOLD_BRIGHT, "wrap": 564.0})
		_hint_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hint_row.add_child(_hint_text)

		# --- feedback in the middle of the screen, and the one-time callouts
		_pop_box = _full(Control.new())
		_root.add_child(_pop_box)
		for line: String in [
			"↑ [b]The shields are his armour.[/b] Every blow knocks one off. Lose the last and you go back to the last shrine.",
			"↑ [b]The gold bar is his Glory.[/b] It rises when a deed goes well and falls when one goes badly. It decides your stars.",
			"↓ [b]The green bar is your wind.[/b] Galloping, jumping, kicking and dodging use it up. Easing off brings it back; apples faster.",
		]:
			var call := PanelContainer.new()
			call.visible = false
			call.add_child(K.text(line, 16, K.PARCH, {"lh": 1.3, "bold_color": K.GOLD_BRIGHT, "wrap": 250.0}))
			_root.add_child(_quiet(call))
			_basics.append(call)

		# --- story furniture (not hidden with the HUD)
		_banner = VBoxContainer.new()
		_banner.add_theme_constant_override("separation", 0)
		_banner.modulate.a = 0.0
		_ui.add_child(_quiet(_banner))
		_chapter = VBoxContainer.new()
		_chapter.add_theme_constant_override("separation", 0)
		_chapter.modulate.a = 0.0
		_ui.add_child(_quiet(_chapter))

		# --- subtitles
		_sub = PanelContainer.new()
		_sub.visible = false
		_ui.add_child(_quiet(_sub))
		_sub_text = K.text("", 22, K.INK, {"lh": 1.3, "align": 1, "wrap": 772.0})
		_sub.add_child(_sub_text)
		_sub_tag = PanelContainer.new()
		_sub_tag.visible = false
		_ui.add_child(_quiet(_sub_tag))
		_sub_name = K.text("", 15, K.PARCH, {"font": "display_bold", "lh": 1.3, "font_override": K.spaced("display_bold", 1)})
		_sub_tag.add_child(_sub_name)

		_skip = K.text("", 15, Color(K.PARCH, 0.85), {"lh": 1.3, "shadow": Color(0, 0, 0, 0.7), "shadow_off": Vector2(0, 1), "glows": [[3, Color(0, 0, 0, 0.2), Vector2(0, 1)]]})
		_skip.visible = false
		_ui.add_child(_skip)
		_set_skip_text()

		_flash_hurt = K.gradient_rect([[0.0, Color(200 / 255.0, 40 / 255.0, 25 / 255.0, 0)], [0.45, Color(200 / 255.0, 40 / 255.0, 25 / 255.0, 0)], [1.0, Color(200 / 255.0, 40 / 255.0, 25 / 255.0, 0.6)]], true)
		_flash_hurt.visible = false
		_ui.add_child(_flash_hurt)
		_flash_glory = K.gradient_rect([[0.0, Color(1, 217 / 255.0, 107 / 255.0, 0)], [0.55, Color(1, 217 / 255.0, 107 / 255.0, 0)], [1.0, Color(1, 217 / 255.0, 107 / 255.0, 0.45)]], true)
		_flash_glory.visible = false
		_ui.add_child(_flash_glory)

		_fps = K.text("", 12, Color(1, 1, 1, 0.85), {"font": "mono", "lh": 1.0, "shadow": Color(0, 0, 0, 0.8), "shadow_off": Vector2(0, 1)})
		_fps.visible = false
		_ui.add_child(_fps)

		# The fade sits above everything, menus included.
		_fade_layer = CanvasLayer.new()
		_fade_layer.layer = 30
		add_child(_fade_layer)
		_fade = ColorRect.new()
		_fade.color = K.NIGHT
		_fade.modulate.a = 0.0
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade_layer.add_child(_fade)

	func _fit() -> void:
		if not is_inside_tree():
			return
		_size = K.fit_root(_ui, get_viewport())
		_zoom = _ui.scale.x
		_sub_text.wrap_w = _sub_w() - 48.0
		_sub_text.refresh()
		_hint_text.wrap_w = minf(640.0, _size.x * 0.46) - 76.0
		_hint_text.refresh()
		_place()

	## Width of the subtitle box: the original's 820, narrowed where a small window
	## (large UI zoom) would otherwise push it under the horse plate in the corner.
	func _sub_w() -> float:
		return minf(820.0, _size.x - 2.0 * (18.0 + 268.0 + 16.0))

	func _on_device(_d: String) -> void:
		_set_skip_text()

	func _set_skip_text() -> void:
		if Controls.device == "pad":
			_skip.set_text("[kbd]A[/kbd] next   [kbd]Start[/kbd] skip")
		else:
			_skip.set_text("[kbd]Space[/kbd] next   [kbd]Esc[/kbd] skip")

	# ------------------------------------------------------------------ settings

	func apply_settings() -> void:
		var v: Dictionary = Settings.values
		var hc: bool = v.high_contrast
		var ink := K.ink()
		_knight.add_theme_stylebox_override("panel", K.plate_box().pad(14, 12, 18, 13))
		_quest.add_theme_stylebox_override("panel", K.plate_box().pad(18, 12, 18, 13))
		_style_horse_plate()
		for r in [_knight_name, _glory_num, _quest_text, _task_text, _horse_name]:
			r.color = ink
			r.refresh()
		_quest_tag.color = ink if hc else K.BURGUNDY
		_quest_tag.refresh()
		_task_tag.color = ink if hc else K.GREEN
		_task_tag.refresh()
		_pips.queue_redraw()
		_glory_bar.queue_redraw()
		_stamina_bar.queue_redraw()

		var dark := Color.BLACK if hc else Color(K.DARK, 0.88)
		var hint_box := K.flat(Color.BLACK if hc else Color(K.DARK, 0.9), 12, 2, Color.WHITE if hc else Color(K.GOLD, 0.7))
		hint_box.shadow_size = 12
		hint_box.shadow_color = Color(24 / 255.0, 14 / 255.0, 6 / 255.0, 0.26)
		hint_box.shadow_offset = Vector2(0, 6)
		_pad(hint_box, 14, 12, 20, 13)
		_hint.add_theme_stylebox_override("panel", hint_box)
		_hint_text.color = Color.WHITE if hc else K.PARCH
		_hint_text.refresh()
		var prompt_box := K.flat(dark, 999)
		prompt_box.shadow_size = 12
		prompt_box.shadow_color = Color(24 / 255.0, 14 / 255.0, 6 / 255.0, 0.26)
		prompt_box.shadow_offset = Vector2(0, 6)
		_pad(prompt_box, 10, 7, 16, 8)
		_prompt.add_theme_stylebox_override("panel", prompt_box)
		_tug_label.add_theme_stylebox_override("panel", _pad(K.flat(dark, 999), 14, 4, 14, 5))
		_tug_text.color = Color.WHITE if hc else K.PARCH
		_tug_text.refresh()
		_tug_time.set_colors(K.PARCH, K.PARCH)
		for t in _toasts:
			_style_toast(t.node, t.kind)
		for t in _pops:
			_style_pop(t.node, t.kind)
		for call: PanelContainer in _basics:
			var cb := K.flat(Color.BLACK if hc else Color(K.DARK, 0.92), 10, 2, Color.WHITE if hc else Color(K.GOLD, 0.8))
			_pad(cb, 12, 8, 12, 9)
			call.add_theme_stylebox_override("panel", cb)
			var cr: Kit.Rich = call.get_child(0)
			cr.color = Color.WHITE if hc else K.PARCH
			cr.refresh()
		_style_subtitle()
		_last_prompt = "\n"  # rebuilt with the new colours the next time it is set
		for id in _markers:
			_markers[id].queue_redraw()

	static func _pad(s: StyleBox, l: float, t: float, r: float, b: float) -> StyleBox:
		s.content_margin_left = l
		s.content_margin_top = t
		s.content_margin_right = r
		s.content_margin_bottom = b
		return s

	func _style_horse_plate() -> void:
		_horse.add_theme_stylebox_override("panel", K.plate_box().pad(14, 12, 18, 13))

	func _style_subtitle() -> void:
		var v: Dictionary = Settings.values
		var hc: bool = v.high_contrast
		var plain: bool = not v.subtitle_bg
		var horse := _sub_who == "horse"
		var px := 22.0
		if v.subtitle_size == "small":
			px = 18.0
		elif v.subtitle_size == "large":
			px = 29.0
		var col := K.INK
		var box: StyleBox
		if hc:
			box = K.flat(Color.BLACK, 14, 2, Color.WHITE)
			col = Color.WHITE
		elif plain:
			box = K.flat(K.CLEAR, 14, 2, K.CLEAR)
			col = Color("dff5c8") if horse else Color.WHITE
		else:
			var f := K.flat(Color(232 / 255.0, 240 / 255.0, 222 / 255.0, 0.96) if horse else Color(243 / 255.0, 230 / 255.0, 200 / 255.0, 0.96), 14, 2, Color("86a273") if horse else K.PARCH_EDGE)
			f.shadow_size = 14
			f.shadow_color = Color(24 / 255.0, 14 / 255.0, 6 / 255.0, 0.26)
			f.shadow_offset = Vector2(0, 6)
			box = f
		_pad(box, 24, 14, 24, 16)
		_sub.add_theme_stylebox_override("panel", box)
		_sub_text.size_px = px
		_sub_text.color = col
		_sub_text.base = "italic" if horse else ("medium" if _sub_who == "knight" else "body")
		if plain:
			# No panel: the letters carry their own dark edge so they read over anything.
			_sub_text.glows = [[11, Color(0, 0, 0, 0.1), Vector2.ZERO], [6, Color(0, 0, 0, 0.22), Vector2(0, 1)], [3, Color(0, 0, 0, 0.5), Vector2(0, 2)], [1, Color(0, 0, 0, 0.9), Vector2(0, 1)]]
		else:
			_sub_text.glows = []
		_sub_text.refresh()
		var tag := K.BURGUNDY
		match _sub_who:
			"horse": tag = K.GREEN
			"npc": tag = Color("7a5632")
			"bandit": tag = Color("33302c")
		_sub_tag.add_theme_stylebox_override("panel", _pad(K.flat(tag, 999), 12, 1, 12, 2))

	static func _style_toast(node: PanelContainer, kind: String) -> void:
		var hc := Kit.contrast()
		var edge := Kit.GOLD
		var col := Kit.PARCH
		match kind:
			"good":
				edge = Kit.GOLD_BRIGHT
				col = Color("ffe9a8")
			"bad":
				edge = Kit.DANGER
				col = Color("ffc9bd")
			"info":
				edge = Color("8fc46a")
		if hc:
			edge = Color.WHITE
			col = Color.WHITE
		var s := Kit.flat(Color.BLACK if hc else Color(43 / 255.0, 29 / 255.0, 18 / 255.0, 0.88), 8)
		s.border_width_left = 5
		s.border_color = edge
		_pad(s, 13 + 5, 5, 13, 6)
		node.add_theme_stylebox_override("panel", s)
		var r: Kit.Rich = node.get_child(0)
		r.color = col
		r.refresh()

	static func _style_pop(node: PanelContainer, kind: String) -> void:
		var hc := Kit.contrast()
		var edge := Color("8fc46a")
		var col := Kit.PARCH
		match kind:
			"good":
				edge = Kit.GOLD_BRIGHT
				col = Color("ffe9a8")
			"bad":
				edge = Kit.DANGER
				col = Color("ffc9bd")
		if hc:
			edge = Color.WHITE
			col = Color.WHITE
		var s := Kit.flat(Color.BLACK if hc else Color(43 / 255.0, 29 / 255.0, 18 / 255.0, 0.9), 999, 2, edge)
		_pad(s, 18, 5, 18, 6)
		node.add_theme_stylebox_override("panel", s)
		var r: Kit.Rich = node.get_child(0)
		r.color = col
		r.refresh()

	# ------------------------------------------------------------------ the public face

	## Shows or hides the play HUD (plates, gauges, markers). Story furniture stays.
	func show_(on: bool) -> void:
		_root.visible = on
		_marker_layer.visible = on

	## `extra`: pot lids in hand, drawn after the shields.
	func set_armor(cur: int, max_: int, hit := false, extra := 0) -> void:
		_pips.set_pips(cur, max_, extra)
		if hit:
			_pips.shake = 0.0 if K.calm() else 0.45

	func set_glory(value: float, delta: float) -> void:
		_glory_bar.glide(value / 100.0, 0.35)
		_glory_num.set_text(str(int(round(value))))
		if value < 25.0:
			_glory_bar.set_colors(Color("d98b5a"), Color("b8552f"))
		else:
			_glory_bar.set_colors(K.GOLD_BRIGHT, Color("d9a52e"))
		if delta != 0.0 and not K.calm():
			_glory_fx = "up" if delta > 0.0 else "down"
			_glory_t = 0.7

	func set_stamina(value: float, exhausted: bool) -> void:
		var v := int(round(value))
		if v == _last_stamina and _winded == exhausted:
			return
		_last_stamina = v
		_stamina_bar.glide(v / 100.0, 0.12, false)
		_winded = exhausted
		_stamina_low = v < 25 and not exhausted
		if exhausted:
			_stamina_bar.set_colors(Color("d9735a"), Color("b8452f"))
		elif _stamina_low:
			_stamina_bar.set_colors(Color("e3b04f"), Color("c98a2a"))
		else:
			_stamina_bar.set_colors(Color("8fc46a"), Color("5d9a45"))
		_stamina_note.set_text("Winded: no galloping" if exhausted else "")
		if not exhausted:
			_style_horse_plate()

	func set_objective(text: String) -> void:
		if _last_objective == text:
			return
		_last_objective = text
		_quest_text.set_text(K.escape_bb(text))
		_quest_pulse = 0.0 if K.calm() else 0.9

	## The plain instruction under the quest: what the horse should do right now.
	func set_task(text: String) -> void:
		if _last_task == text:
			return
		_last_task = text
		var on := text != ""
		_task_gap.visible = on
		_task_tag.visible = on
		_task_text.visible = on
		_task_text.set_text(K.escape_bb(text))

	## Short feedback where the player is looking: what just happened, and why.
	## kind: "good" | "bad" | "info"
	func pop(text: String, kind: String) -> void:
		var node := PanelContainer.new()
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.add_child(K.text(K.escape_bb(text), 21, K.PARCH, {"font": "bold", "lh": 1.3}))
		_style_pop(node, kind)
		node.modulate.a = 1.0 if K.calm() else 0.0
		_pop_box.add_child(node)
		_pops.append({"node": node, "age": 0.0, "kind": kind})
		while _pops.size() > 3:
			_pops.pop_front().node.queue_free()
		_place_pops()

	## The one-time explanation of the three gauges, one short callout after another.
	func show_basics() -> void:
		_basics_step = 0
		_basics_t = 0.0
		for i in _basics.size():
			_basics[i].visible = i == 0
		_place()

	func set_distance(metres: float) -> void:
		var m := int(round(metres / 5.0)) * 5
		if m == _last_dist:
			return
		_last_dist = m
		_quest_dist.set_text("%d m to Lower Puddle" % m if m > 0 else "You have arrived")

	func set_tug(t) -> void:
		if t == null:
			if _last_tug != "":
				_last_tug = ""
				_tug_on = false
				_tug_gauge.visible = false
				_tug_label.visible = false
				_tug_time.visible = false
			return
		if not _tug_on:
			_tug_on = true
			_tug_gauge.visible = true
			_tug_label.visible = true
			_tug_gauge.deg = clampf(-t.angle * 180.0 / PI, -78.0, 78.0)
		# Needle swings to show which way he is hauling the reins.
		var deg := clampf(-t.angle * 180.0 / PI, -78.0, 78.0)
		_tug_deg = deg
		_tug_gauge.pull = t.strength
		_tug_gauge.danger = t.danger
		_tug_gauge.resisting = t.resisting > 0.3
		var side := "straight ahead" if absf(deg) < 12.0 else ("to the left" if deg < 0.0 else "to the right")
		var key := "%s|%s|%s" % [t.label, side, t.danger]
		if key != _last_tug:
			_last_tug = key
			_tug_danger = t.danger
			_tug_text.bold_color = Color("ff9c8a") if t.danger else K.GOLD_BRIGHT
			var soft := Color(_tug_text.color, 0.75).to_html(true)
			_tug_text.text = ""
			_tug_text.set_text("Sir Osric wants [b]%s[/b] [color=#%s][i]%s[/i][/color]" % [K.escape_bb(t.label), soft, side])
		_tug_time.visible = t.time01 >= 0.0
		if t.time01 >= 0.0:
			_tug_time.value = clampf(t.time01, 0.0, 1.0)
			_tug_time.queue_redraw()
		_tug_gauge.queue_redraw()

	func set_prompt(p) -> void:
		var key: String = "%s|%s" % [p.key, p.text] if p != null else ""
		if key != _last_prompt:
			_last_prompt = key
			if p == null:
				_prompt.visible = false
			else:
				_prompt.visible = true
				for c in _prompt_row.get_children():
					_prompt_row.remove_child(c)
					c.queue_free()
				if p.key != "":
					# 0.95em of the prompt's 18 px, as the original sizes this key cap.
					var cap := K.KeyCap.new(str(p.key), 18.0 * 0.95 / 0.86)
					cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					_prompt_row.add_child(cap)
				var txt := K.text(K.escape_bb(p.text), 18, Color.WHITE if K.contrast() else K.PARCH, {"font": "medium", "lh": 1.3})
				txt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				_prompt_row.add_child(txt)
		if p != null:
			_prompt.set_progress(p.get("progress", 0.0))

	## kind: "good" | "bad" | "info"
	func toast(text: String, kind: String) -> void:
		var node := PanelContainer.new()
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.add_child(K.text(K.escape_bb(text), 16, K.PARCH, {"font": "bold", "lh": 1.3}))
		_style_toast(node, kind)
		node.modulate.a = 1.0 if K.calm() else 0.0
		_toast_box.add_child(node)
		_toasts.append({"node": node, "age": 0.0, "kind": kind})
		while _toasts.size() > 4:
			_toasts.pop_front().node.queue_free()
		_place_toasts()

	## Show a teaching hint. With `seconds` it shows once and fades by itself;
	## without, it stays until replaced or cleared with null.
	func hint(id: String, text, seconds: float = 0.0) -> void:
		if text == null:
			# Clears a standing hint; timed ones are left to finish.
			if _hint_id != "" and _hint_timer == 0.0:
				_hint_id = ""
				_hint.visible = false
			return
		if seconds > 0.0:
			if _seen_hints.has(id):
				return
			_seen_hints[id] = true
		elif _hint_timer != 0.0:
			return  # a timed hint is on screen; let it finish
		if _hint_id == id and _hint_html == text:
			return
		_hint_id = id
		_hint_html = text
		_hint_text.set_text(text)
		if not _hint.visible:
			_hint.visible = true
			_hint_in = 0.0 if K.calm() else 0.35
		_hint_timer = 0.0
		if seconds > 0.0:
			_hint_timer = seconds
		_place()

	## Take down a hint (timed or not) whose moment has passed.
	func drop_hint(id: String) -> void:
		if _hint_id != id:
			return
		_hint_timer = 0.0
		_hint_id = ""
		_hint.visible = false

	func clear_hints() -> void:
		_hint_timer = 0.0
		_hint_id = ""
		_hint.visible = false
		_seen_hints.clear()
		_basics_step = -1
		for call: PanelContainer in _basics:
			call.visible = false
		for t in _pops:
			t.node.queue_free()
		_pops.clear()

	func banner(title: String, sub: String) -> void:
		_card(_banner, [
			K.text(K.escape_bb(title), 38, K.GOLD_BRIGHT, {"font": "display_bold", "lh": 1.25, "font_override": K.spaced("display_bold", 38 * 0.03), "glows": K.soft_shadow(2.6, 1.3)}),
			K.text(K.escape_bb(sub), 20, Color.WHITE, {"font": "italic", "lh": 1.3, "glows": K.soft_shadow(2.8, 1.1)}),
		])
		_banner_t = 0.0

	func chapter(title: String, sub: String) -> void:
		var rule := ColorRect.new()
		rule.color = K.GOLD
		rule.custom_minimum_size = Vector2(190, 3)
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 16)
		var gap2 := Control.new()
		gap2.custom_minimum_size = Vector2(0, 6)
		_card(_chapter, [
			K.text(K.escape_bb(title).to_upper(), 22, K.GOLD_BRIGHT, {"font": "display", "lh": 1.3, "font_override": K.spaced("display", 22 * 0.3), "glows": K.soft_shadow(1.1, 1.0)}),
			gap2,
			K.text(K.escape_bb(sub), 72, Color.WHITE, {"font": "display_bold", "lh": 1.05, "glows": K.soft_shadow(1.15, 1.8)}),
			gap,
			rule,
		])
		_chapter_t = 0.0

	func _card(box: VBoxContainer, parts: Array) -> void:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
		for p in parts:
			p.mouse_filter = Control.MOUSE_FILTER_IGNORE
			p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			box.add_child(p)
		box.modulate.a = 0.0

	func letterbox(on: bool) -> void:
		_bars_on = on

	func skip_hint(on: bool) -> void:
		_skip.visible = on

	## Fades to black (or back). A coroutine: `await hud.fade(true)` returns when it is done.
	func fade(black: bool, seconds: float = 0.4) -> void:
		if _fade_tween != null:
			_fade_tween.kill()
			_fade_tween = null
		var to := 1.0 if black else 0.0
		_fade.mouse_filter = Control.MOUSE_FILTER_STOP if black else Control.MOUSE_FILTER_IGNORE
		if not is_inside_tree():
			_fade.modulate.a = to
			return
		if K.calm() or seconds <= 0.0:
			_fade.modulate.a = to
		else:
			_fade_tween = create_tween()
			_fade_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_fade_tween.tween_property(_fade, "modulate:a", to, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		await get_tree().create_timer(seconds + 0.03, true, false, true).timeout

	## kind: "hurt" | "glory"
	func flash(kind: String) -> void:
		_flash_hurt.visible = false
		_flash_glory.visible = false
		if K.calm():
			return
		_flash = _flash_hurt if kind == "hurt" else _flash_glory
		_flash.visible = true
		_flash.modulate.a = 1.0
		_flash_t = 0.7

	func marker(id: String, m) -> void:
		var e: Marker = _markers.get(id)
		if m == null:
			if e != null:
				e.visible = false
			return
		if e == null:
			e = Marker.new()
			_marker_layer.add_child(e)
			_markers[id] = e
		var w := _size.x
		var h := _size.y
		var pad := 70.0
		var x: float = m.x / _zoom
		var y: float = m.y / _zoom
		if m.behind:
			x = w - x
			y = h - 60.0
		var off: bool = m.behind or x < pad or x > w - pad or y < pad or y > h - 200.0
		x = maxf(pad, minf(w - pad, x))
		y = maxf(pad + 30.0, minf(h - 220.0, y))
		e.visible = true
		e.kind = m.kind
		e.off = off
		e.modulate.a = 0.8 if off else 1.0
		e.position = Vector2(round(x), round(y))
		e.label = m.label
		e.dist = "%d m" % int(round(m.dist))
		e.queue_redraw()

	func set_fps(n) -> void:
		if n == null:
			_fps.visible = false
			return
		_fps.visible = true
		_fps.set_text("%d fps" % int(n))

	# ------------------------------------------------------------------ subtitles

	func _sub_show(who: String, name: String, text: String) -> void:
		_full_text = text
		_sub_who = who
		_sub_name.set_text(K.escape_bb("%s thinks" % name if who == "horse" else name))
		_sub_text.visible_chars = 0
		_sub_text.text = ""
		_sub_text.set_text(K.escape_bb(text))
		_style_subtitle()
		_sub.visible = true
		_sub_tag.visible = name != ""
		_place()

	func _sub_reveal(n: int) -> void:
		_sub_text.set_visible_chars(n)

	func _sub_hide() -> void:
		_sub.visible = false
		_sub_tag.visible = false

	# ------------------------------------------------------------------ every frame

	static func _pin(c: Control, x: float, y: float, ax: float, ay: float, min_w := 0.0, fixed_w := 0.0) -> void:
		var m := c.get_combined_minimum_size()
		if fixed_w > 0.0:
			m.x = fixed_w
		m.x = maxf(m.x, min_w)
		var p := Vector2(round(x - m.x * ax), round(y - m.y * ay))
		if c.size != m:
			c.size = m
		if c.position != p:
			c.position = p

	## Newest at the bottom, a little above the horse; older ones stacked above it, drifting up.
	func _place_pops() -> void:
		var y := _size.y * 0.34
		for i in range(_pops.size() - 1, -1, -1):
			var t: Dictionary = _pops[i]
			var node: PanelContainer = t.node
			var m := node.get_combined_minimum_size()
			node.size = m
			var rise := 0.0 if K.calm() else -22.0 * clampf(float(t.age) / 2.2, 0.0, 1.0)
			node.position = Vector2(round(_size.x * 0.5 - m.x * 0.5), round(y - m.y + rise))
			y -= m.y + 6.0

	func _place_toasts() -> void:
		var y := 122.0
		if _basics_step == 0 or _basics_step == 1:
			y += _basics[_basics_step].get_combined_minimum_size().y + 8.0
		for t in _toasts:
			var node: PanelContainer = t.node
			var m := node.get_combined_minimum_size()
			node.size = m
			var dx := 0.0
			var age: float = t.age
			if not K.calm():
				if age < 0.3:
					dx = -16.0 * (1.0 - ease(age / 0.3, 0.4))
				elif age > 3.2:
					dx = -12.0 * clampf((age - 3.2) / 0.4, 0.0, 1.0)
			node.position = Vector2(18.0 + dx, y)
			y += m.y + 6.0

	func _place() -> void:
		var w := _size.x
		var h := _size.y
		var bar := roundf(h * 0.09 * _bars)
		_bar_top.position = Vector2.ZERO
		_bar_top.size = Vector2(w, bar)
		_bar_bottom.position = Vector2(0, h - bar)
		_bar_bottom.size = Vector2(w, bar)

		_pin(_knight, 18, 18, 0, 0, 268)
		_pin(_quest, w - 18, 18, 1, 0)
		_pin(_horse, 18, h - 18, 0, 1, 268)
		if _hint.visible:
			var slide := -10.0 * (_hint_in / 0.35) if _hint_in > 0.0 else 0.0
			_pin(_hint, w * 0.5, 20.0 + slide, 0.5, 0)
		# A subtitle of three or more lines (long lines in a small window) would reach
		# the gauge above it: the gauge and the prompt then move up out of its way.
		var lift := 0.0
		if _sub.visible:
			lift = maxf(0.0, 34.0 + _sub.get_combined_minimum_size().y + 15.0 + 8.0 - 150.0)
		if _prompt.visible:
			_pin(_prompt, w * 0.5, h - 236.0 - lift, 0.5, 1)
		if _tug_on:
			var label_h := _tug_label.get_combined_minimum_size().y
			var total := 62.0 + 8.0 + label_h + (11.0 if _tug_time.visible else 0.0)
			var top := h - 150.0 - lift - total
			_tug_gauge.position = Vector2(round(w * 0.5 - 125.0), round(top))
			_tug_gauge.size = Vector2(250, 62)
			_pin(_tug_label, w * 0.5, top + 70.0, 0.5, 0)
			_tug_time.position = Vector2(round(w * 0.5 - 85.0), round(top + 70.0 + label_h + 6.0))
			_tug_time.size = Vector2(170, 5)
		if _basics_step == 0 or _basics_step == 1:
			_pin(_basics[_basics_step], 18, 122, 0, 0)
		elif _basics_step == 2:
			_pin(_basics[2], 18, h - 18.0 - _horse.size.y - 10.0, 0, 1)
		_place_toasts()
		_place_pops()

		if _sub.visible:
			_pin(_sub, w * 0.5, h - 34.0, 0.5, 1, 0, _sub_w())
			if _sub_tag.visible:
				_pin(_sub_tag, _sub.position.x + 22.0, _sub.position.y - 15.0, 0, 0)
		if _skip.visible:
			_pin(_skip, w - 26.0, h - 26.0, 1, 1)
		if _fps.visible:
			_pin(_fps, w - 8.0, h - 6.0, 1, 1)
		if _banner_t >= 0.0:
			_pin(_banner, w * 0.5, h * 0.17 + _card_shift(_banner_t / 3.4), 0.5, 0)
		if _chapter_t >= 0.0:
			_pin(_chapter, w * 0.5, h * 0.30 + _card_shift(_chapter_t / 5.2), 0.5, 0)

	## The banner animation of the original: rise in over the first 12 %, hold to 78 %, drift out.
	static func _card_alpha(t: float) -> float:
		if t < 0.12:
			return smoothstep(0.0, 0.12, t)
		if t <= 0.78:
			return 1.0
		return 1.0 - smoothstep(0.78, 1.0, t)

	static func _card_shift(t: float) -> float:
		if Kit.calm():
			return 0.0
		if t < 0.12:
			return 8.0 * (1.0 - smoothstep(0.0, 0.12, t))
		if t <= 0.78:
			return 0.0
		return -6.0 * smoothstep(0.78, 1.0, t)

	func _process(dt: float) -> void:
		var calm := K.calm()

		# Letterbox bars slide in and out over 0.6 s.
		var bars_to := 1.0 if _bars_on else 0.0
		if _bars != bars_to:
			_bars = bars_to if calm else move_toward(_bars, bars_to, dt / 0.6)

		# Timed hint.
		if _hint_timer > 0.0:
			_hint_timer -= dt
			if _hint_timer <= 0.0:
				_hint_timer = 0.0
				_hint_id = ""
				_hint.visible = false
		if _hint_in > 0.0:
			_hint_in = maxf(0.0, _hint_in - dt)
			_hint.modulate.a = 1.0 - _hint_in / 0.35
		elif _hint.modulate.a != 1.0:
			_hint.modulate.a = 1.0

		# Toasts: slide in, linger, slide out.
		for i in range(_toasts.size() - 1, -1, -1):
			var t: Dictionary = _toasts[i]
			t.age += dt
			var node: PanelContainer = t.node
			if t.age >= 3.7:
				node.queue_free()
				_toasts.remove_at(i)
			elif calm:
				node.modulate.a = 1.0 if t.age < 3.2 else 0.0
			elif t.age < 0.3:
				node.modulate.a = t.age / 0.3
			elif t.age > 3.2:
				node.modulate.a = 1.0 - clampf((t.age - 3.2) / 0.4, 0.0, 1.0)
			else:
				node.modulate.a = 1.0

		# Pops: appear, drift up, fade.
		for i in range(_pops.size() - 1, -1, -1):
			var t: Dictionary = _pops[i]
			t.age += dt
			var node: PanelContainer = t.node
			if t.age >= 2.2:
				node.queue_free()
				_pops.remove_at(i)
			elif calm:
				node.modulate.a = 1.0
			elif t.age < 0.12:
				node.modulate.a = t.age / 0.12
			elif t.age > 1.7:
				node.modulate.a = 1.0 - clampf((t.age - 1.7) / 0.5, 0.0, 1.0)
			else:
				node.modulate.a = 1.0

		# The callouts beside the gauges take turns, while the HUD is up.
		if _basics_step >= 0 and _root.visible and not get_tree().paused:
			_basics_t += dt
			if _basics_t >= 7.5:
				_basics_t = 0.0
				_basics[_basics_step].visible = false
				_basics_step += 1
				if _basics_step >= _basics.size():
					_basics_step = -1
				else:
					_basics[_basics_step].visible = true

		# Cards.
		if _banner_t >= 0.0:
			_banner_t += dt
			_banner.modulate.a = _card_alpha(_banner_t / 3.4)
			if _banner_t >= 3.4:
				_banner_t = -1.0
				_banner.modulate.a = 0.0
		if _chapter_t >= 0.0:
			_chapter_t += dt
			_chapter.modulate.a = _card_alpha(_chapter_t / 5.2)
			if _chapter_t >= 5.2:
				_chapter_t = -1.0
				_chapter.modulate.a = 0.0

		# Flash fades out over 0.7 s.
		if _flash_t > 0.0:
			_flash_t = maxf(0.0, _flash_t - dt)
			var k := _flash_t / 0.7
			_flash.modulate.a = k * k
			if _flash_t == 0.0:
				_flash.visible = false

		# Armour shake, glory reaction, quest pulse.
		if _pips.shake > 0.0:
			_pips.shake = maxf(0.0, _pips.shake - dt)
			_pips.queue_redraw()
		if _glory_t > 0.0:
			_glory_t = maxf(0.0, _glory_t - dt)
			var p := 1.0 - _glory_t / 0.7
			_glory_row.pivot_offset = _glory_row.size * 0.5
			if _glory_fx == "up":
				var bump := sin(clampf(p / 0.6, 0.0, 1.0) * PI)
				_glory_row.scale = Vector2.ONE * (1.0 + 0.06 * bump)
				_glory_row.modulate = Color(1.0, 1.0, 1.0).lerp(Color(1.25, 1.2, 1.0), bump)
			else:
				_glory_row.scale = Vector2.ONE
				_glory_row.modulate = Color(1, 1, 1).lerp(Color(0.8, 0.72, 0.7), sin(p * PI))
				_glory_row.position.x = _glory_home_x() + (-4.0 * sin(clampf(p / 0.75, 0.0, 1.0) * TAU))
			if _glory_t == 0.0:
				_glory_row.scale = Vector2.ONE
				_glory_row.modulate = Color.WHITE
				_glory_row.position.x = _glory_home_x()
		if _quest_pulse > 0.0:
			_quest_pulse = maxf(0.0, _quest_pulse - dt)
			var q := sin(clampf((1.0 - _quest_pulse / 0.9) / 0.5, 0.0, 1.0) * PI)
			_quest.pivot_offset = _quest.size * 0.5
			_quest.scale = Vector2.ONE * (1.0 + 0.04 * q)
			var box: Kit.GradBox = K.plate_box().pad(18, 12, 18, 13)
			box.ring = 3
			box.ring_color = Color(K.GOLD, q)
			_quest.add_theme_stylebox_override("panel", box)
			if _quest_pulse == 0.0:
				_quest.scale = Vector2.ONE
				_quest.add_theme_stylebox_override("panel", K.plate_box().pad(18, 12, 18, 13))

		# Winded: the stamina plate throbs red.
		if _winded and not calm:
			_winded_t = fmod(_winded_t + dt / 0.9, 1.0)
			var wbox: Kit.GradBox = K.plate_box().pad(14, 12, 18, 13)
			wbox.ring = 3
			wbox.ring_color = Color(200 / 255.0, 65 / 255.0, 47 / 255.0, 0.55 * (0.5 - 0.5 * cos(_winded_t * TAU)))
			_horse.add_theme_stylebox_override("panel", wbox)

		# Tug gauge: the knob glides to its angle and throbs.
		if _tug_on:
			_tug_gauge.deg = _tug_deg if calm else lerpf(_tug_gauge.deg, _tug_deg, 1.0 - exp(-dt / 0.05))
			_tug_gauge.pulse = 0.0 if calm else fmod(_tug_gauge.pulse + dt / 0.7, 1.0)
			_tug_gauge.queue_redraw()

		# Markers bob.
		if _marker_layer.visible and not calm:
			for id in _markers:
				var mk: Marker = _markers[id]
				if mk.visible:
					mk.bob = fmod(mk.bob + dt / 1.2, 1.0)
					mk.queue_redraw()

		_place()

	func _glory_home_x() -> float:
		# The row's place inside its column (the column never moves it sideways).
		return 0.0
