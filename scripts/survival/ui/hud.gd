# The survival game's play interface: the squire's health, stamina, food and water; Pudding;
# the hotbar; what E will do; a compass with the clock; what to do next; toasts,
# subtitles, the region you ride into, the build-mode hint, and the screen fades.
# Same storybook look as the horse game's HUD (scripts/ui/hud.gd, scripts/ui/kit.gd).
# Use as:  const HudM = preload("res://scripts/survival/ui/hud.gd")
#          var hud = HudM.Hud.new();  add_child(hud)
#
# Records arrive as Dictionaries:
#   Vitals  {health, health_max, stamina, stamina_max, hunger, thirst}
#   Horse   {health01, stamina01, hunger01, bags, note}             (null hides the plate)
#   Prompt  {key, text, sub (optional), progress (optional 0..1)}  (null hides it)
#   Marker  {yaw, kind: "home" | "horse" | "sack" | "camp" | "goal", label, dist}  (compass)
extends RefCounted

const Kit = preload("res://scripts/ui/kit.gd")
const Icons = preload("res://scripts/survival/ui/icons.gd")
const Items = preload("res://scripts/survival/items.gd")


## What the dialogue system talks to (scripts/game/dialogue.gd).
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


## One meter with a little picture and a number: health, stamina, food, water.
class Meter extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var kind := "health"
	var value := 1.0
	var shown := 1.0
	var low := false
	var pulse := 0.0
	const COLS := {
		"health": [Color("e0604a"), Color("b8352a")],
		"stamina": [Color("98cc68"), Color("4f8a3c")],
		"food": [Color("e8b35a"), Color("c07a2a")],
		"water": [Color("70b8e4"), Color("2f6aa8")],
		"horse": [Color("d9a55b"), Color("b07a38")],
	}

	func _init(kind_: String, w := 196.0) -> void:
		kind = kind_
		custom_minimum_size = Vector2(w, 20)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_value(v: float) -> void:
		v = clampf(v, 0.0, 1.0)
		if absf(v - value) > 0.001:
			value = v
			queue_redraw()

	func tick(dt: float) -> void:
		var before := shown
		shown = move_toward(shown, value, dt * 1.5)
		low = value < 0.22
		if low:
			pulse += dt
		if shown != before or low:
			queue_redraw()

	func _draw() -> void:
		var hc := K.contrast()
		var ix := 22.0
		_glyph(Vector2(9, size.y * 0.5))
		var rect := Rect2(ix, 3, size.x - ix, size.y - 6)
		var r := rect.size.y * 0.5
		# A dark trough: on the old tan one an empty bar looked like part of the panel.
		draw_style_box(K.flat(Color.WHITE if hc else Color("3b2c1d", 0.78), r), rect)
		var c: Array = COLS.get(kind, COLS.health)
		var top: Color = c[0]
		var bot: Color = c[1]
		if low:
			var k := 0.5 + 0.5 * sin(pulse * 7.0)
			top = top.lerp(Color("ff8c6a"), k * 0.6)
		var w := (rect.size.x - 2.0) * shown
		if w > 0.5:
			var fr := Rect2(rect.position + Vector2(1, 1), Vector2(w, rect.size.y - 2.0))
			var rr := [r - 1, r - 1 if shown > 0.98 else 0.0, r - 1 if shown > 0.98 else 0.0, r - 1]
			K.grad_rrect(get_canvas_item(), fr, rr, top, bot)
			# A glint along the top, like a glazed bead.
			if not hc and fr.size.x > 6.0:
				var gl := Rect2(fr.position + Vector2(3, 1), Vector2(fr.size.x - 6.0, maxf(fr.size.y * 0.32, 1.0)))
				draw_style_box(K.flat(Color(1, 1, 1, 0.22), gl.size.y * 0.5), gl)
		var edge := K.flat(K.CLEAR, r, 2 if hc else 1, Color.BLACK if hc else K.EDGE)
		edge.draw_center = false
		draw_style_box(edge, rect)

	func _glyph(c: Vector2) -> void:
		var col: Color = COLS.get(kind, COLS.health)[1]
		match kind:
			"health":
				# a heart
				draw_circle(c + Vector2(-3, -2), 4.0, col, true, -1.0, true)
				draw_circle(c + Vector2(3, -2), 4.0, col, true, -1.0, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-7, -1), c + Vector2(7, -1), c + Vector2(0, 7)]), col)
			"stamina":
				draw_colored_polygon(PackedVector2Array([c + Vector2(2, -8), c + Vector2(-5, 1), c + Vector2(0, 1), c + Vector2(-2, 8), c + Vector2(5, -1), c + Vector2(0, -1)]), col)
			"food":
				draw_circle(c + Vector2(0, 1), 6.0, col, true, -1.0, true)
				draw_line(c + Vector2(0, -5), c + Vector2(2, -8), Color("5a3a22"), 1.6, true)
			"water":
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -8), c + Vector2(5, 1), c + Vector2(3, 6), c + Vector2(-3, 6), c + Vector2(-5, 1)]), col)
				draw_circle(c + Vector2(0, 2), 5.0, col, true, -1.0, true)
			"horse":
				K.draw_horseshoe(self, Rect2(c - Vector2(8, 8), Vector2(16, 16)), col)


## One hotbar slot: its number, the item, how many.
class HotSlot extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	const IC = preload("res://scripts/survival/ui/icons.gd")
	var index := 0
	var id := ""
	var n := 0
	var selected := false
	var key := "1"

	func _init(i: int) -> void:
		index = i
		key = str(i + 1)
		custom_minimum_size = Vector2(58, 58)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_item(id_: String, n_: int, sel: bool) -> void:
		if id_ != id or n_ != n or sel != selected:
			id = id_
			n = n_
			selected = sel
			queue_redraw()

	func _draw() -> void:
		var hc := K.contrast()
		var rect := Rect2(Vector2.ZERO, size)
		var g := K.grad_box(Color(246 / 255.0, 234 / 255.0, 206 / 255.0, 0.9), Color(226 / 255.0, 206 / 255.0, 160 / 255.0, 0.9), 10, 2, K.GOLD if selected else K.PARCH_EDGE)
		if hc:
			g = K.grad_box(Color("fffaf0"), Color("fffaf0"), 10, 3 if selected else 2, Color.BLACK)
		if selected:
			g.ring = 3
			g.ring_color = K.GOLD_BRIGHT
		g.shadow = 8
		g.shadow_color = Color(0, 0, 0, 0.25)
		g.shadow_y = 3
		draw_style_box(g, rect)
		if id != "":
			IC.draw_item(self, id, rect.grow(-8))
			if n > 1:
				var f := K.font("bold")
				var s := str(n)
				var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
				K.draw_text(self, Vector2(size.x - w - 6, size.y - 6), s, f, 15, Color(1, 1, 1, 0.9), 3)
				K.draw_text(self, Vector2(size.x - w - 6, size.y - 6), s, f, 15, K.INK)
		var kf := K.font("bold")
		K.draw_text(self, Vector2(5, 15), key, kf, 13, Color(1, 1, 1, 0.8), 3)
		K.draw_text(self, Vector2(5, 15), key, kf, 13, K.BURGUNDY if not hc else Color.BLACK)


## The action prompt: a dark pill that fills while a key is held (as in the horse game).
class PromptBox extends PanelContainer:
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
		var x := size.x * progress
		var r := size.y * 0.5
		var s := StyleBoxFlat.new()
		s.bg_color = Color(226 / 255.0, 184 / 255.0, 74 / 255.0, 0.55)
		s.set_corner_radius_all(int(r))
		s.anti_aliasing = true
		draw_style_box(s, Rect2(0, 0, maxf(x, r * 2.0), size.y))


## The compass strip: where north is, where home and Pudding are.
class Compass extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var yaw := 0.0
	var markers: Array = []
	const SPAN := PI * 0.75  # half of what the strip shows

	func _init() -> void:
		custom_minimum_size = Vector2(560, 40)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	## Turning toward +X from +Z is a turn to the LEFT on screen (Y up, right-handed), so
	## a larger yaw is drawn further left.
	func _x_for(a: float) -> float:
		var d := wrapf(a - yaw, -PI, PI)
		return size.x * 0.5 - d / SPAN * size.x * 0.5

	func _draw() -> void:
		var hc := K.contrast()
		var rect := Rect2(Vector2(0, 6), Vector2(size.x, 26))
		# A warm leather strap: the old see-through dark went slate grey against the sky.
		var bg := K.grad_box(Color("4a3420", 0.9), Color("22170d", 0.92), 13, 1, Color(K.GOLD, 0.65))
		bg.inner = Color(1, 0.9, 0.6, 0.08)
		bg.shadow = 6
		bg.shadow_color = Color(0.09, 0.05, 0.02, 0.3)
		bg.shadow_y = 2
		if hc:
			bg = K.grad_box(Color.BLACK, Color.BLACK, 13, 1, Color(K.GOLD, 0.5))
		draw_style_box(bg, rect)
		# Plain capitals: the display face's E is an old uncial one that reads as a euro sign.
		var f := K.font("bold")
		var fb := K.font("bold")
		# North is +Z (yaw 0, the way the squire faces at the start; the top of the map).
		# Facing north, +X is on the left, so +X is west and -X is east.
		var points := [["N", 0.0], ["NW", PI * 0.25], ["W", PI * 0.5], ["SW", PI * 0.75], ["S", PI], ["SE", -PI * 0.75], ["E", -PI * 0.5], ["NE", -PI * 0.25]]
		for p in points:
			var x := _x_for(p[1])
			if x < 14 or x > size.x - 14:
				continue
			var big: bool = str(p[0]).length() == 1
			var px := 17 if big else 12
			var font := f if big else fb
			var w := font.get_string_size(p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
			var col := K.GOLD_BRIGHT if p[0] == "N" else Color(K.PARCH, 0.9 if big else 0.6)
			draw_string(font, Vector2(x - w * 0.5, rect.position.y + 19), p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
		for i in 24:
			var a := i * TAU / 24.0
			var x := _x_for(a)
			if x > 8 and x < size.x - 8 and i % 3 != 0:
				draw_line(Vector2(x, rect.position.y + 3), Vector2(x, rect.position.y + 7), Color(K.PARCH, 0.35), 1.0)
		for m in markers:
			var x := clampf(_x_for(float(m.yaw)), 10.0, size.x - 10.0)
			var y := rect.position.y + rect.size.y + 6
			_marker(Vector2(x, y), str(m.kind))
			var d := int(m.get("dist", 0.0))
			if d > 8:
				var s := "%dm" % d
				var w := fb.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				K.draw_text(self, Vector2(x - w * 0.5, y + 19), s, fb, 11, Color(0, 0, 0, 0.6), 3)
				K.draw_text(self, Vector2(x - w * 0.5, y + 19), s, fb, 11, K.PARCH)
		# the centre notch
		draw_colored_polygon(PackedVector2Array([Vector2(size.x * 0.5 - 5, rect.position.y - 4), Vector2(size.x * 0.5 + 5, rect.position.y - 4), Vector2(size.x * 0.5, rect.position.y + 2)]), K.GOLD)

	func _marker(c: Vector2, kind: String) -> void:
		var col := K.GOLD
		match kind:
			"home":
				col = Color("e2b84a")
				draw_colored_polygon(PackedVector2Array([c + Vector2(-6, 0), c + Vector2(0, -6), c + Vector2(6, 0), c + Vector2(6, 6), c + Vector2(-6, 6)]), col)
				draw_rect(Rect2(c + Vector2(-1.5, 2), Vector2(3, 4)), K.DARK)
			"horse":
				K.draw_horseshoe(self, Rect2(c - Vector2(7, 6), Vector2(14, 14)), Color("8fc46a"))
			"sack":
				draw_circle(c + Vector2(0, 2), 5.5, Color("c89a5a"), true, -1.0, true)
				draw_rect(Rect2(c + Vector2(-2, -6), Vector2(4, 4)), Color("8c2f39"))
			"camp":
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(6, 6), c + Vector2(-6, 6)]), K.DANGER)
			_:
				draw_circle(c, 5.0, Color("6ab4e0"), true, -1.0, true)


class Hud extends CanvasLayer:
	const K = preload("res://scripts/ui/kit.gd")
	const Self_ = preload("res://scripts/survival/ui/hud.gd")

	var view
	var _ui: Control
	var _root: Control
	var _size := Vector2(1600, 900)

	var _vit: PanelContainer
	var _vit_name: Kit.Rich
	var _meters := {}
	var _vit_note: Kit.Rich
	var _horse: PanelContainer
	var _horse_meters := {}
	var _horse_note: Kit.Rich
	var _hotbar: HBoxContainer
	var _slots: Array = []
	var _hot_name: Kit.Rich
	var _hot_box: PanelContainer
	var _hot_name_t := 0.0
	var _hot_version := -1
	var _hot_sel := -1
	var _prompt: PromptBox
	var _prompt_row: HBoxContainer
	var _prompt_sub: Kit.Rich
	var _last_prompt := ""
	var _compass: Compass
	var _clock: Kit.Rich
	var _clock_box: PanelContainer
	var _last_clock := ""
	var _goals: PanelContainer
	var _goal_next: Kit.Rich
	var _goal_errand: Kit.Rich
	var _goal_raid: Kit.Rich
	var _goal_key := ""
	var _toast_box: Control
	var _toasts: Array = []
	var _pop_box: Control
	var _pops: Array = []
	var _sub: PanelContainer
	var _sub_text: Kit.Rich
	var _sub_tag: PanelContainer
	var _sub_name: Kit.Rich
	var _sub_who := "knight"
	var _banner: VBoxContainer
	var _banner_t := -1.0
	var _cross: Control
	var _build: PanelContainer
	var _build_text: Kit.Rich
	var _build_why: Kit.Rich
	var _craft: PanelContainer
	var _craft_icon
	var _craft_bar: Kit.Bar
	var _craft_text: Kit.Rich
	var _flash: TextureRect
	var _flash_t := 0.0
	var _fade_layer: CanvasLayer
	var _fade: ColorRect
	var _fade_tween: Tween
	var _fps: Kit.Rich
	var _full_text := ""

	signal faded

	func _init() -> void:
		layer = 10
		process_mode = Node.PROCESS_MODE_ALWAYS
		_build_ui()
		view = Self_.SubtitleView.new(self)
		apply_settings()

	func _ready() -> void:
		get_viewport().size_changed.connect(_fit)
		Settings.on_change(apply_settings)
		_fit()

	static func _quiet(c: Control) -> Control:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return c

	static func _pad(s: StyleBox, l: float, t: float, r: float, b: float) -> StyleBox:
		s.content_margin_left = l
		s.content_margin_top = t
		s.content_margin_right = r
		s.content_margin_bottom = b
		return s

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

	## A soft dark pill behind a line of loose text (the clock, the item in hand), so it
	## reads over a white cloud as well as over a dark wood.
	func _pill() -> PanelContainer:
		var pc := PanelContainer.new()
		pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var hc := K.contrast()
		var s := K.flat(Color.BLACK if hc else Color(K.DARK, 0.5), 999)
		pc.add_theme_stylebox_override("panel", _pad(s, 14, 2, 14, 3))
		return pc

	func _dark_box(radius := 12.0, edge := Color(0, 0, 0, 0)) -> StyleBoxFlat:
		var hc := K.contrast()
		var s := K.flat(Color.BLACK if hc else Color(K.DARK, 0.86), radius, 2 if edge.a > 0.0 else 0, Color.WHITE if hc else edge)
		s.shadow_size = 10
		s.shadow_color = Color(24 / 255.0, 14 / 255.0, 6 / 255.0, 0.26)
		s.shadow_offset = Vector2(0, 5)
		return s

	func _build_ui() -> void:
		_ui = _quiet(Control.new())
		_ui.theme = K.theme()
		add_child(_ui)
		_root = _quiet(Control.new())
		_root.set_anchors_preset(Control.PRESET_FULL_RECT)
		_root.visible = false
		_ui.add_child(_root)

		# --- the squire
		_vit = PanelContainer.new()
		_root.add_child(_quiet(_vit))
		var vb := _vbox(4)
		_vit.add_child(vb)
		var top := _hbox(8)
		vb.add_child(top)
		_vit_name = K.text("Wren", 19, K.INK, {"font": "display_bold", "lh": 1.0})
		top.add_child(_vit_name)
		_vit_note = K.text("", 14, K.DANGER, {"font": "bold_italic", "lh": 1.0})
		_vit_note.size_flags_vertical = Control.SIZE_SHRINK_END
		top.add_child(_vit_note)
		for k in ["health", "stamina", "food", "water"]:
			var m := Self_.Meter.new(k)
			_meters[k] = m
			vb.add_child(m)

		# --- Pudding
		_horse = PanelContainer.new()
		_horse.visible = false
		_root.add_child(_quiet(_horse))
		var hb := _vbox(4)
		_horse.add_child(hb)
		var htop := _hbox(8)
		hb.add_child(htop)
		htop.add_child(K.text("Pudding", 17, K.INK, {"font": "display_bold", "lh": 1.0}))
		_horse_note = K.text("", 13, K.INK_SOFT, {"font": "italic", "lh": 1.0})
		_horse_note.size_flags_vertical = Control.SIZE_SHRINK_END
		htop.add_child(_horse_note)
		for k in ["health", "stamina", "food"]:
			var m := Self_.Meter.new(k, 168.0)
			_horse_meters[k] = m
			hb.add_child(m)

		# --- hotbar
		_hotbar = _hbox(8)
		_root.add_child(_hotbar)
		for i in 8:
			var s := Self_.HotSlot.new(i)
			_slots.append(s)
			_hotbar.add_child(s)
		_hot_name = K.text("", 17, K.PARCH, {"font": "bold", "lh": 1.2, "shadow": Color(0, 0, 0, 0.7), "glows": K.soft_shadow(1.0, 1.0)})
		_hot_box = _pill()
		_hot_box.modulate.a = 0.0
		_hot_box.add_child(_hot_name)
		_root.add_child(_hot_box)

		# --- prompt
		_prompt = Self_.PromptBox.new()
		_prompt.visible = false
		_root.add_child(_prompt)
		var pv := _vbox(2)
		_prompt.add_child(pv)
		_prompt_row = _hbox(10)
		pv.add_child(_prompt_row)
		_prompt_sub = K.text("", 14, Color(K.PARCH, 0.8), {"font": "italic", "lh": 1.2})
		_prompt_sub.visible = false
		pv.add_child(_prompt_sub)

		# --- compass and clock
		_compass = Self_.Compass.new()
		_root.add_child(_compass)
		_clock = K.text("", 16, K.PARCH, {"font": "bold", "lh": 1.2, "shadow": Color(0, 0, 0, 0.75), "glows": K.soft_shadow(1.0, 1.0)})
		_clock_box = _pill()
		_clock_box.add_child(_clock)
		_root.add_child(_clock_box)

		# --- what next
		_goals = PanelContainer.new()
		_root.add_child(_quiet(_goals))
		var gb := _vbox(3)
		_goals.add_child(gb)
		gb.add_child(K.text("NEXT", 13, K.GREEN, {"font": "bold", "lh": 1.2, "font_override": K.spaced("bold", 13 * 0.14)}))
		_goal_next = K.text("", 16.5, K.INK, {"font": "medium", "lh": 1.28, "wrap": 300.0})
		gb.add_child(_goal_next)
		_goal_errand = K.text("", 16, K.INK, {"lh": 1.28, "wrap": 300.0, "bold_color": K.BURGUNDY})
		gb.add_child(_goal_errand)
		_goal_raid = K.text("", 16, K.DANGER, {"font": "bold", "lh": 1.28, "wrap": 300.0})
		gb.add_child(_goal_raid)

		# --- crafting in progress
		_craft = PanelContainer.new()
		_craft.visible = false
		_root.add_child(_quiet(_craft))
		var cr := _hbox(10)
		_craft.add_child(cr)
		_craft_icon = Icons.ItemIcon.new("", Vector2(34, 34))
		cr.add_child(_craft_icon)
		var cv := _vbox(4)
		cr.add_child(cv)
		_craft_text = K.text("", 14, K.PARCH, {"font": "bold", "lh": 1.1})
		cv.add_child(_craft_text)
		_craft_bar = K.Bar.new(150, 8)
		_craft_bar.set_colors(K.GOLD_BRIGHT, Color("d9a52e"))
		cv.add_child(_craft_bar)

		_toast_box = _quiet(Control.new())
		_root.add_child(_toast_box)
		_pop_box = _quiet(Control.new())
		_root.add_child(_pop_box)

		# --- build mode
		_build = PanelContainer.new()
		_build.visible = false
		_root.add_child(_quiet(_build))
		var bv := _vbox(4)
		_build.add_child(bv)
		_build_text = K.text("", 17, K.PARCH, {"lh": 1.35, "bold_color": K.GOLD_BRIGHT})
		bv.add_child(_build_text)
		_build_why = K.text("", 15, Color("ffb09a"), {"font": "italic", "lh": 1.2})
		bv.add_child(_build_why)

		# --- crosshair (action camera)
		_cross = Self_.Cross.new()
		_cross.visible = false
		_root.add_child(_cross)

		# --- region banner
		_banner = _vbox(0)
		_banner.modulate.a = 0.0
		_ui.add_child(_banner)

		# --- subtitles
		_sub = PanelContainer.new()
		_sub.visible = false
		_ui.add_child(_quiet(_sub))
		_sub_text = K.text("", 21, K.INK, {"lh": 1.3, "align": 1, "wrap": 760.0})
		_sub.add_child(_sub_text)
		_sub_tag = PanelContainer.new()
		_sub_tag.visible = false
		_ui.add_child(_quiet(_sub_tag))
		_sub_name = K.text("", 15, K.PARCH, {"font": "bold", "lh": 1.3, "font_override": K.spaced("bold", 1)})
		_sub_tag.add_child(_sub_name)

		_flash = K.gradient_rect([[0.0, Color(200 / 255.0, 40 / 255.0, 25 / 255.0, 0)], [0.45, Color(200 / 255.0, 40 / 255.0, 25 / 255.0, 0)], [1.0, Color(200 / 255.0, 40 / 255.0, 25 / 255.0, 0.6)]], true)
		_flash.visible = false
		_ui.add_child(_flash)

		_fps = K.text("", 12, Color(1, 1, 1, 0.85), {"font": "mono", "lh": 1.0, "shadow": Color(0, 0, 0, 0.8)})
		_fps.visible = false
		_ui.add_child(_fps)

		_fade_layer = CanvasLayer.new()
		_fade_layer.layer = 30
		add_child(_fade_layer)
		_fade = ColorRect.new()
		_fade.color = K.NIGHT
		_fade.modulate.a = 0.0
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade_layer.add_child(_fade)

	func apply_settings() -> void:
		var hc := K.contrast()
		for p in [_vit, _horse, _goals]:
			p.add_theme_stylebox_override("panel", K.plate_box().pad(14, 10, 16, 12))
		_prompt.add_theme_stylebox_override("panel", _pad(_dark_box(999), 10, 7, 18, 8))
		_craft.add_theme_stylebox_override("panel", _pad(_dark_box(12, Color(K.GOLD, 0.6)), 10, 7, 14, 8))
		_build.add_theme_stylebox_override("panel", _pad(_dark_box(12, Color(K.GOLD, 0.7)), 16, 10, 18, 11))
		for r in [_vit_name, _goal_next, _goal_errand]:
			r.color = K.ink()
			r.refresh()
		for t in _toasts:
			_style_toast(t.node, t.kind)
		_style_subtitle()
		_last_prompt = "\n"
		for s in _slots:
			s.queue_redraw()

	func _fit() -> void:
		if not is_inside_tree():
			return
		_size = K.fit_root(_ui, get_viewport())
		_root.size = _size
		_place()

	## Puts every piece in its corner (the canvas is _size, already zoomed).
	func _place() -> void:
		var m := 18.0
		var vs := _vit.get_combined_minimum_size()
		_vit.size = vs
		_vit.position = Vector2(m, _size.y - m - vs.y)
		var hs := _horse.get_combined_minimum_size()
		_horse.size = hs
		_horse.position = Vector2(m, _vit.position.y - 10 - hs.y)
		var hb := _hotbar.get_combined_minimum_size()
		_hotbar.size = hb
		_hotbar.position = Vector2(round((_size.x - hb.x) * 0.5), _size.y - m - hb.y)
		var hn := _hot_box.get_combined_minimum_size()
		_hot_box.size = hn
		_hot_box.position = Vector2(round((_size.x - hn.x) * 0.5), _hotbar.position.y - hn.y - 4)
		var ps := _prompt.get_combined_minimum_size()
		_prompt.size = ps
		_prompt.position = Vector2(round((_size.x - ps.x) * 0.5), _hotbar.position.y - ps.y - 34)
		_compass.size = _compass.custom_minimum_size
		_compass.position = Vector2(round((_size.x - _compass.size.x) * 0.5), 12)
		var cs := _clock_box.get_combined_minimum_size()
		_clock_box.size = cs
		_clock_box.position = Vector2(round((_size.x - cs.x) * 0.5), _compass.position.y + 58)
		var gs := _goals.get_combined_minimum_size()
		_goals.size = Vector2(maxf(gs.x, 300), gs.y)
		_goals.position = Vector2(_size.x - m - _goals.size.x, m)
		var crs := _craft.get_combined_minimum_size()
		_craft.size = crs
		_craft.position = Vector2(_size.x - m - crs.x, _size.y - m - crs.y)
		var bs := _build.get_combined_minimum_size()
		_build.size = bs
		_build.position = Vector2(round((_size.x - bs.x) * 0.5), _hotbar.position.y - bs.y - 96)
		_cross.size = Vector2(20, 20)
		_cross.position = _size * 0.5 - Vector2(10, 10)
		var bn := _banner.get_combined_minimum_size()
		_banner.size = bn
		_banner.position = Vector2(round((_size.x - bn.x) * 0.5), _size.y * 0.2)
		_flash.size = _size
		_flash.position = Vector2.ZERO
		_fps.position = Vector2(6, 4)
		_place_sub()
		_place_toasts()
		_place_pops()

	func _place_sub() -> void:
		var w := minf(800.0, _size.x - 2.0 * (18.0 + 250.0))
		_sub_text.wrap_w = w - 48.0
		_sub_text.refresh()
		var s := _sub.get_combined_minimum_size()
		_sub.size = s
		_sub.position = Vector2(round((_size.x - s.x) * 0.5), _prompt.position.y - s.y - 22)
		var t := _sub_tag.get_combined_minimum_size()
		_sub_tag.size = t
		_sub_tag.position = Vector2(round((_size.x - t.x) * 0.5), _sub.position.y - t.y * 0.5)

	func _place_toasts() -> void:
		var y := _goals.position.y + _goals.size.y + 14
		for t in _toasts:
			var n: Control = t.node
			var s := n.get_combined_minimum_size()
			n.size = s
			n.position = Vector2(_size.x - 18 - s.x, y)
			y += s.y + 6

	func _place_pops() -> void:
		var y := _size.y * 0.62
		for i in range(_pops.size() - 1, -1, -1):
			var n: Control = _pops[i].node
			var s := n.get_combined_minimum_size()
			n.size = s
			n.position = Vector2(round((_size.x - s.x) * 0.5), y - _pops[i].age * 26.0)
			y -= s.y + 4

	# ------------------------------------------------------------------ the public face

	func show_(on: bool) -> void:
		_root.visible = on

	## The squire's name over the health panel.
	func set_squire(n: String) -> void:
		_vit_name.set_text(K.escape_bb(n))

	func set_vitals(v: Dictionary, note := "") -> void:
		_meters.health.set_value(float(v.get("health", 100.0)) / maxf(1.0, float(v.get("health_max", 100.0))))
		_meters.stamina.set_value(float(v.get("stamina", 100.0)) / maxf(1.0, float(v.get("stamina_max", 100.0))))
		_meters.food.set_value(float(v.get("hunger", 100.0)) / 100.0)
		_meters.water.set_value(float(v.get("thirst", 100.0)) / 100.0)
		if note != _vit_note.text:
			_vit_note.set_text(K.escape_bb(note))

	func set_horse(h) -> void:
		if h == null:
			if _horse.visible:
				_horse.visible = false
			return
		if not _horse.visible:
			_horse.visible = true
			_place()
		_horse_meters.health.set_value(float(h.get("health01", 1.0)))
		_horse_meters.stamina.set_value(float(h.get("stamina01", 1.0)))
		_horse_meters.food.set_value(float(h.get("hunger01", 1.0)))
		var note := str(h.get("note", ""))
		if note != _horse_note.text:
			_horse_note.set_text(K.escape_bb(note))

	## pack: the squire's Container (first 8 slots are the hotbar).
	func set_hotbar(pack, selected: int) -> void:
		if pack.version == _hot_version and selected == _hot_sel:
			return
		var changed_sel := selected != _hot_sel
		_hot_version = pack.version
		_hot_sel = selected
		for i in 8:
			var s = pack.get_slot(i)
			_slots[i].set_item("" if s == null else s.id, 0 if s == null else int(s.n), i == selected)
			_slots[i].key = Controls.label("hot_%d" % (i + 1)) if Controls.device != "pad" else str(i + 1)
		if changed_sel:
			var cur = pack.get_slot(selected)
			_hot_name.set_text(K.escape_bb(Items.name_of(cur.id) if cur != null else "Bare hands"))
			_hot_name_t = 1.6
			_place()

	func set_prompt(p) -> void:
		var key: String = "" if p == null else "%s|%s|%s" % [p.get("key", ""), p.get("text", ""), p.get("sub", "")]
		if key != _last_prompt:
			_last_prompt = key
			if p == null:
				_prompt.visible = false
			else:
				_prompt.visible = true
				for c in _prompt_row.get_children():
					_prompt_row.remove_child(c)
					c.queue_free()
				if str(p.get("key", "")) != "":
					var cap := K.KeyCap.new(str(p.key), 18.0 * 0.95 / 0.86)
					cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					_prompt_row.add_child(cap)
				var txt := K.text(K.escape_bb(str(p.text)), 18, Color.WHITE if K.contrast() else K.PARCH, {"font": "medium", "lh": 1.3})
				txt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				_prompt_row.add_child(txt)
				var sub := str(p.get("sub", ""))
				_prompt_sub.visible = sub != ""
				_prompt_sub.set_text(sub)
				_place()
		if p != null:
			_prompt.set_progress(float(p.get("progress", 0.0)))

	func set_compass(yaw: float, markers: Array) -> void:
		_compass.yaw = yaw
		_compass.markers = markers
		_compass.queue_redraw()

	func set_clock(day: int, hours: float, night: bool) -> void:
		var hh := int(hours) % 24
		var mm := int(fmod(hours, 1.0) * 60.0) / 10 * 10
		var s := "Day %d  ·  %d:%02d  ·  %s" % [day, hh, mm, "Night" if night else ("Dusk" if hours >= 18.5 and hours < 21.0 else ("Dawn" if hours < 7.5 else "Day"))]
		if s != _last_clock:
			_last_clock = s
			_clock.set_text(s)
			_place()

	## next: "Build a forge: 25 stone, 8 clay, 10 wood"; errand: "Sir Osric wants ..."; raid: "Raiders tonight".
	func set_goals(next: String, errand: String, raid: String) -> void:
		var key := next + "|" + errand + "|" + raid
		if key == _goal_key:
			return
		_goal_key = key
		_goal_next.set_text(next)
		_goal_errand.visible = errand != ""
		_goal_errand.set_text(errand)
		_goal_raid.visible = raid != ""
		_goal_raid.set_text(raid)
		_place()

	func set_craft(id: String, progress: float, queued: int) -> void:
		var on := id != ""
		if on != _craft.visible:
			_craft.visible = on
			_place()
		if not on:
			return
		_craft_icon.set_id(id)
		var s := "Making: %s%s" % [Items.name_of(id), "  (+%d)" % (queued - 1) if queued > 1 else ""]
		if s != _full_text:
			_full_text = s
			_craft_text.set_text(K.escape_bb(s))
			_place()
		_craft_bar.value = progress
		_craft_bar.queue_redraw()

	func build_hint(text, why := "") -> void:
		if text == null:
			_build.visible = false
			return
		_build.visible = true
		if _build_text.text != text:
			_build_text.set_text(text)
		_build_why.visible = why != ""
		if _build_why.text != why:
			_build_why.set_text(K.escape_bb(why))
		_place()

	func crosshair(on: bool) -> void:
		_cross.visible = on

	## kind: "good" | "bad" | "info"
	func toast(text: String, kind := "info") -> void:
		var node := PanelContainer.new()
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.add_child(K.text(K.escape_bb(text), 16, K.PARCH, {"font": "bold", "lh": 1.3, "wrap": 360.0}))
		_style_toast(node, kind)
		node.modulate.a = 1.0 if K.calm() else 0.0
		_toast_box.add_child(node)
		_toasts.append({"node": node, "age": 0.0, "kind": kind})
		while _toasts.size() > 5:
			_toasts.pop_front().node.queue_free()
		_place_toasts()

	## Short feedback in the middle: "+3 Wood".
	func pop(text: String, kind := "good") -> void:
		var node := PanelContainer.new()
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		node.add_child(K.text(K.escape_bb(text), 19, K.PARCH, {"font": "bold", "lh": 1.25}))
		var edge := K.GOLD_BRIGHT if kind == "good" else (K.DANGER if kind == "bad" else Color("8fc46a"))
		var s := K.flat(Color.BLACK if K.contrast() else Color(43 / 255.0, 29 / 255.0, 18 / 255.0, 0.82), 999, 2, edge)
		node.add_theme_stylebox_override("panel", _pad(s, 16, 4, 16, 5))
		var r: Kit.Rich = node.get_child(0)
		r.color = Color("ffe9a8") if kind == "good" else (Color("ffc9bd") if kind == "bad" else K.PARCH)
		r.refresh()
		_pop_box.add_child(node)
		_pops.append({"node": node, "age": 0.0})
		while _pops.size() > 4:
			_pops.pop_front().node.queue_free()
		_place_pops()

	## A big title in the upper middle (entering a region, a new day).
	func banner(title: String, sub := "") -> void:
		for c in _banner.get_children():
			c.queue_free()
		var glow := {"shadow": Color("3a2413"), "shadow_off": Vector2(0, 2), "glows": K.soft_shadow(1.0, 1.6, Vector2(0, 4)), "align": 1}
		var big := glow.duplicate()
		big.merge({"font": "display_bold", "lh": 1.05})
		var t := K.text(K.escape_bb(title), 46, K.PARCH, big)
		t.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_banner.add_child(t)
		if sub != "":
			var small := glow.duplicate()
			small.merge({"font": "italic", "lh": 1.3})
			var s := K.text(K.escape_bb(sub), 19, K.GOLD_BRIGHT, small)
			s.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_banner.add_child(s)
		_banner_t = 0.0
		_place()

	func flash_hurt() -> void:
		_flash_t = 0.5
		_flash.visible = true

	func set_fps(v) -> void:
		_fps.visible = v != null
		if v != null:
			_fps.set_text("%d fps" % int(v))

	## Fades the screen to black (true) or back. Await the returned signal to wait for it.
	func fade(dark: bool, seconds := 0.45) -> Signal:
		if _fade_tween != null:
			_fade_tween.kill()
		var to := 1.0 if dark else 0.0
		if seconds <= 0.0 or not is_inside_tree():
			_fade.modulate.a = to
			call_deferred("emit_signal", "faded")
			return faded
		_fade_tween = create_tween()
		_fade_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_fade_tween.tween_property(_fade, "modulate:a", to, seconds)
		_fade_tween.finished.connect(func(): faded.emit())
		return faded

	func tick(dt: float) -> void:
		for m in _meters.values():
			m.tick(dt)
		for m in _horse_meters.values():
			m.tick(dt)
		if _hot_name_t > 0.0:
			_hot_name_t -= dt
			_hot_box.modulate.a = clampf(_hot_name_t / 0.4, 0.0, 1.0)
		for i in range(_toasts.size() - 1, -1, -1):
			var t: Dictionary = _toasts[i]
			t.age += dt
			var n: Control = t.node
			n.modulate.a = minf(1.0, t.age / 0.2) * clampf((6.0 - t.age) / 0.6, 0.0, 1.0)
			if t.age > 6.0:
				n.queue_free()
				_toasts.remove_at(i)
				_place_toasts()
		for i in range(_pops.size() - 1, -1, -1):
			var p: Dictionary = _pops[i]
			p.age += dt
			p.node.modulate.a = clampf((2.0 - p.age) / 0.5, 0.0, 1.0)
			if p.age > 2.0:
				p.node.queue_free()
				_pops.remove_at(i)
		if not _pops.is_empty():
			_place_pops()
		if _banner_t >= 0.0:
			_banner_t += dt
			_banner.modulate.a = clampf(_banner_t / 0.6, 0.0, 1.0) * clampf((4.2 - _banner_t) / 0.8, 0.0, 1.0)
			if _banner_t > 4.2:
				_banner_t = -1.0
		if _flash_t > 0.0:
			_flash_t -= dt
			_flash.modulate.a = clampf(_flash_t / 0.5, 0.0, 1.0)
			if _flash_t <= 0.0:
				_flash.visible = false

	# ------------------------------------------------------------------ styling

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
		_pad(s, 18, 5, 13, 6)
		node.add_theme_stylebox_override("panel", s)
		var r: Kit.Rich = node.get_child(0)
		r.color = col
		r.refresh()

	func _style_subtitle() -> void:
		var v: Dictionary = Settings.values
		var hc: bool = v.high_contrast
		var plain: bool = not v.subtitle_bg
		var px := 21.0
		if v.subtitle_size == "small":
			px = 18.0
		elif v.subtitle_size == "large":
			px = 28.0
		var horse := _sub_who == "horse"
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
		_sub_text.glows = [[6, Color(0, 0, 0, 0.22), Vector2(0, 1)], [3, Color(0, 0, 0, 0.5), Vector2(0, 2)]] if plain else []
		_sub_text.refresh()
		var tag := K.BURGUNDY
		match _sub_who:
			"horse": tag = K.GREEN
			"squire": tag = Color("3a5a7a")
			"npc": tag = Color("7a5632")
			"bandit": tag = Color("33302c")
		_sub_tag.add_theme_stylebox_override("panel", _pad(K.flat(tag, 999), 12, 1, 12, 2))

	# ------------------------------------------------------------------ subtitles

	func _sub_show(who: String, name: String, text: String) -> void:
		_sub_who = who
		_style_subtitle()
		_full_sub = text
		_sub_text.set_text(K.escape_bb(text))
		_sub_text.set_visible_chars(0)
		_sub_name.set_text(K.escape_bb(name.to_upper()))
		_sub_tag.visible = name != ""
		_sub.visible = true
		_place_sub()

	var _full_sub := ""

	func _sub_reveal(n: int) -> void:
		_sub_text.set_visible_chars(n if n < _full_sub.length() else -1)

	func _sub_hide() -> void:
		_sub.visible = false
		_sub_tag.visible = false


## A small aiming dot in the middle of the screen for the action camera.
class Cross extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 3.2, Color(0, 0, 0, 0.45), true, -1.0, true)
		draw_circle(c, 2.0, Color(1, 0.96, 0.85, 0.9), true, -1.0, true)
