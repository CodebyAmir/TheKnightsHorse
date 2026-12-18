# The four working screens, on one parchment panel with tabs: Inventory (pack, armour,
# saddlebags or a chest), Crafting (recipes by station and the queue), Build (what can
# stand at home, what it costs, what it needs first) and the Map.
# The world keeps running behind them, as in Rust: a wolf will not wait while you sort socks.
# Use as:  const ScreensM = preload("res://scripts/survival/ui/screens.gd")
#          var screens = ScreensM.Screens.new(game);  add_child(screens)
#          screens.open_tab("inventory")            # "craft" | "build" | "map"
#          screens.open_tab("inventory", {"chest": structure})
#          screens.open_tab("craft", {"station": "forge"})
#
# Mouse: click picks a stack up and clicks again put it down (or swap, or merge);
#        shift-click sends it across; right-click uses, eats or wears it.
# Keys and gamepad: arrows / stick move, Enter / A is the click, X (pad) or U uses,
#        Y (pad) or Shift+Enter sends across, Del drops. Tab, C, B, M or the bumpers
#        change tabs; Esc / B (pad) closes.
#
# Everything it shows or does goes through the game (MainGame): g.pack, g.bags_reachable(),
# g.equip, g.stores_for(station), g.station_near(station), g.inv_use(...), g.craft(...),
# g.begin_build(kind), g.world, g.hero ... (see MainGame, "for the screens").
extends RefCounted

const Kit = preload("res://scripts/ui/kit.gd")
const Icons = preload("res://scripts/survival/ui/icons.gd")
const Items = preload("res://scripts/survival/items.gd")
const InvM = preload("res://scripts/survival/inventory.gd")
const CraftM = preload("res://scripts/survival/crafting.gd")
const BuildM = preload("res://scripts/survival/building.gd")

const TABS := [["inventory", "Inventory"], ["craft", "Crafting"], ["build", "Build"], ["map", "Map"]]


## One inventory slot you can click, focus and use.
class SlotBtn extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	const IC = preload("res://scripts/survival/ui/icons.gd")
	signal clicked(button: int, shift: bool)
	var sid := ""
	var id := ""
	var n := 0
	var held := false
	var label := ""  # small text in the corner (hotbar number, slot name)
	var ghost := ""  # an outline picture when empty (equipment slots)
	var dim := false

	func _init(px := 60.0) -> void:
		custom_minimum_size = Vector2(px, px)
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_entered.connect(func():
			Audio.ui_move()
			queue_redraw())
		focus_exited.connect(queue_redraw)
		mouse_entered.connect(func():
			if not has_focus():
				grab_focus())

	func set_item(id_: String, n_: int) -> void:
		id = id_
		n = n_
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
				accept_event()
				clicked.emit(event.button_index, event.shift_pressed)
		elif event.is_action_pressed("ui_accept"):
			accept_event()
			clicked.emit(MOUSE_BUTTON_LEFT, Input.is_key_pressed(KEY_SHIFT))
		elif event is InputEventJoypadButton and event.pressed:
			if event.button_index == JOY_BUTTON_X:
				accept_event()
				clicked.emit(MOUSE_BUTTON_RIGHT, false)
			elif event.button_index == JOY_BUTTON_Y:
				accept_event()
				clicked.emit(MOUSE_BUTTON_LEFT, true)
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_U:
			accept_event()
			clicked.emit(MOUSE_BUTTON_RIGHT, false)

	func _draw() -> void:
		var hc := K.contrast()
		var f := has_focus()
		var rect := Rect2(Vector2.ZERO, size)
		var g := K.grad_box(Color(1, 1, 1, 0.55) if not dim else Color(1, 1, 1, 0.25), Color(0.93, 0.87, 0.73, 0.55), 9, 2,
			(Color.BLACK if hc else K.BURGUNDY) if f else Color(K.PARCH_EDGE, 0.8))
		if f:
			g.ring = 3
			g.ring_color = K.GOLD_BRIGHT
		draw_style_box(g, rect)
		if held:
			var b := K.flat(Color(K.GOLD, 0.25), 9, 3, K.GOLD)
			draw_style_box(b, rect.grow(-1))
		if id != "":
			IC.draw_item(self, id, rect.grow(-9))
			if held:
				draw_rect(rect.grow(-3), Color(1, 1, 1, 0.35))
			if n > 1:
				var font := K.font("bold")
				var s := str(n)
				var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
				K.draw_text(self, Vector2(size.x - w - 5, size.y - 5), s, font, 15, Color(1, 1, 1, 0.9), 3)
				K.draw_text(self, Vector2(size.x - w - 5, size.y - 5), s, font, 15, K.INK)
		elif ghost != "":
			IC.draw_icon(self, ghost, rect.grow(-14), Color(K.PARCH_EDGE, 0.35), Color(K.PARCH_EDGE, 0.35))
		if label != "":
			var lf := K.font("bold")
			K.draw_text(self, Vector2(5, 14), label, lf, 12, Color(1, 1, 1, 0.7), 3)
			K.draw_text(self, Vector2(5, 14), label, lf, 12, K.BURGUNDY if not hc else Color.BLACK)


## A focusable row or card: recipes, buildings, queue entries, buttons.
class Card extends PanelContainer:
	const K = preload("res://scripts/ui/kit.gd")
	signal activated(alt: bool)
	var sid := ""
	var enabled := true
	var accent := false

	func _init() -> void:
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_entered.connect(func():
			Audio.ui_move()
			restyle())
		focus_exited.connect(restyle)
		mouse_entered.connect(func():
			if not has_focus():
				grab_focus())
		restyle()

	func restyle() -> void:
		var f := has_focus()
		var hc := K.contrast()
		var g := K.GradBox.new()
		g.radius = 10
		g.border = 2
		var a := 0.62 if f else (0.34 if enabled else 0.16)
		g.top = Color(1, 1, 1, a)
		g.bottom = g.top
		if accent and not f:
			g.top = Color(K.GOLD_BRIGHT, 0.28)
			g.bottom = g.top
		g.border_color = (Color.BLACK if hc else K.BURGUNDY) if f else (Color(K.GOLD, 0.9) if accent else Color(0, 0, 0, 0))
		if f:
			g.ring = 3
			g.ring_color = Color(226 / 255.0, 184 / 255.0, 74 / 255.0, 0.75)
		g.pad(12, 8, 12, 9)
		add_theme_stylebox_override("panel", g)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and (event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT):
			accept_event()
			activated.emit(event.button_index == MOUSE_BUTTON_RIGHT or event.shift_pressed)
		elif event.is_action_pressed("ui_accept"):
			accept_event()
			activated.emit(Input.is_key_pressed(KEY_SHIFT))
		elif event is InputEventJoypadButton and event.pressed and (event.button_index == JOY_BUTTON_X or event.button_index == JOY_BUTTON_Y):
			accept_event()
			activated.emit(true)


## The map: the painted overview with markers on top.
## North (+Z) is at the top and +X on the left: the world seen from above as the squire
## sees it facing north. world.map_image() is expected the same way round (its first row
## is the +Z edge, its first column the +X edge).
class MapView extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var tex: Texture2D
	var world_size := 2048.0
	var centre := Vector2.ZERO
	var markers: Array = []  # {x, z, kind, label, yaw}

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func to_map(x: float, z: float) -> Vector2:
		var k := size / world_size
		return size * 0.5 - (Vector2(x, z) - centre) * k

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		if tex != null:
			draw_texture_rect(tex, rect, false)
		else:
			draw_rect(rect, Color("c9b78c"))
		var edge := K.flat(K.CLEAR, 6, 3, K.PARCH_EDGE)
		edge.draw_center = false
		draw_style_box(edge, rect)
		var fb := K.font("bold")
		for m in markers:
			var p := to_map(float(m.x), float(m.z))
			if not rect.grow(-4).has_point(p):
				p = p.clamp(Vector2(6, 6), size - Vector2(6, 6))
			match str(m.kind):
				"hero":
					var a: float = float(m.get("yaw", 0.0))
					var fwd := -Vector2(sin(a), cos(a))  # (the map is turned: +X left, +Z up)
					var side := Vector2(fwd.y, -fwd.x)
					var tri := PackedVector2Array([p + fwd * 11, p - fwd * 7 + side * 7, p - fwd * 3, p - fwd * 7 - side * 7])
					draw_colored_polygon(tri, K.BURGUNDY)
					var loop := tri.duplicate()
					loop.append(tri[0])
					draw_polyline(loop, K.CREAM, 2.0, true)
				"home":
					draw_colored_polygon(PackedVector2Array([p + Vector2(-9, 1), p + Vector2(0, -9), p + Vector2(9, 1), p + Vector2(9, 9), p + Vector2(-9, 9)]), K.GOLD)
					draw_rect(Rect2(p + Vector2(-2, 3), Vector2(4, 6)), K.INK)
				"horse":
					draw_circle(p, 9, Color(K.DARK, 0.7), true, -1.0, true)
					K.draw_horseshoe(self, Rect2(p - Vector2(7, 7), Vector2(14, 14)), Color("8fc46a"))
				"sack":
					draw_circle(p, 7, Color("c89a5a"), true, -1.0, true)
					draw_circle(p, 7, K.INK, false, 2.0, true)
				"camp":
					draw_colored_polygon(PackedVector2Array([p + Vector2(0, -8), p + Vector2(8, 7), p + Vector2(-8, 7)]), K.DANGER)
				"structure":
					draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), Color(K.INK, 0.7))
				_:
					draw_circle(p, 5, Color("6ab4e0"), true, -1.0, true)
			var label := str(m.get("label", ""))
			if label != "":
				var w := fb.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
				K.draw_text(self, p + Vector2(-w * 0.5, -14), label, fb, 14, Color(1, 1, 1, 0.85), 3)
				K.draw_text(self, p + Vector2(-w * 0.5, -14), label, fb, 14, K.INK)


class Screens extends CanvasLayer:
	const K = preload("res://scripts/ui/kit.gd")
	const S = preload("res://scripts/survival/ui/screens.gd")
	const IT = preload("res://scripts/survival/items.gd")
	const IV = preload("res://scripts/survival/inventory.gd")
	const CR = preload("res://scripts/survival/crafting.gd")
	const BL = preload("res://scripts/survival/building.gd")

	var g
	var tab := ""
	var station := "hand"
	var chest = null  # the Structure whose chest is open
	var _root: Control
	var _backdrop: Control
	var _holder: Control
	var _size := Vector2(1600, 900)
	var _held = null  # {c: Container, i: int} while a stack is being moved
	var _focus_sid := ""
	var _sig := ""
	var _detail_box: VBoxContainer
	var _queue_bars: Array = []
	var _map_tex: Texture2D
	var _first: Control

	func _init(game) -> void:
		g = game
		layer = 15
		process_mode = Node.PROCESS_MODE_ALWAYS
		_root = Control.new()
		_root.theme = K.theme()
		_root.visible = false
		_root.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(_root)
		_backdrop = K.blur_backdrop()
		_backdrop.material.set_shader_parameter("tint", Color(0.086, 0.055, 0.031, 0.45))
		_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(_backdrop)

	func _ready() -> void:
		get_viewport().size_changed.connect(_fit)
		_fit()

	func _fit() -> void:
		_size = K.fit_root(_root, get_viewport())
		if is_open():
			_render()

	func is_open() -> bool:
		return tab != ""

	func open_tab(t: String, opts := {}) -> void:
		if opts.has("chest"):
			chest = opts.chest
		elif t != tab:
			chest = null if t != "inventory" else chest
		if opts.has("station"):
			station = opts.station
		elif t == "craft" and tab != "craft":
			station = g.best_station()
		if tab == "":
			Audio.ui_click()
		tab = t
		_held = null
		_focus_sid = ""
		_root.visible = true
		_render()

	func close() -> void:
		if tab == "":
			return
		tab = ""
		chest = null
		_held = null
		_root.visible = false
		if _holder != null:
			_holder.queue_free()
			_holder = null
		Audio.ui_back()

	## What the screen shows depends on these; when any changes, it is drawn again.
	func _signature() -> String:
		var s := "%s|%s|%d|%d|%d" % [tab, station, g.pack.version, g.equip_version, g.crafter.version]
		var b = g.bags_reachable()
		s += "|%d" % (b.version if b != null else -1)
		if chest != null and chest.has("store"):
			s += "|c%d" % chest.store.version
		s += "|%d" % g.base.version
		if tab == "craft":
			for st in CR.STATIONS:
				s += "1" if g.station_near(st) else "0"
		return s

	func _process(_dt: float) -> void:
		if not is_open():
			return
		if chest != null and g.dist_to_structure(chest) > 5.0:
			chest = null
		var sig := _signature()
		if sig != _sig:
			_remember_focus()
			_render()
		for qb in _queue_bars:
			if is_instance_valid(qb[0]):
				qb[0].value = g.crafter.progress() if qb[1] == 0 else 0.0
				qb[0].queue_redraw()

	func _remember_focus() -> void:
		var f := get_viewport().gui_get_focus_owner()
		if f != null and f.get("sid") != null and str(f.sid) != "":
			_focus_sid = str(f.sid)

	# ------------------------------------------------------------------ building the page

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

	static func _gap(h: float) -> Control:
		var c := Control.new()
		c.custom_minimum_size = Vector2(h, h)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return c

	func _title(s: String, px := 22.0) -> Kit.Rich:
		return K.text(K.escape_bb(s), px, Color.BLACK if K.contrast() else K.BURGUNDY, {"font": "display_bold", "lh": 1.15})

	func _small(s: String, col := Color(0, 0, 0, 0), px := 15.0, font := "body") -> Kit.Rich:
		return K.text(s, px, (Color.BLACK if K.contrast() else K.INK_SOFT) if col.a == 0.0 else col, {"font": font, "lh": 1.3})

	func _para(s: String, px := 16.0, col := Color(0, 0, 0, 0), font := "body") -> Kit.Rich:
		return K.text(s, px, K.ink() if col.a == 0.0 else col, {"font": font, "lh": 1.32, "wrap": 0.0})

	func _render() -> void:
		_sig = _signature()
		_queue_bars = []
		_first = null
		if _holder != null:
			_holder.visible = false
			_holder.queue_free()
		_holder = Control.new()
		_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(_holder)
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_holder.add_child(center)
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.add_theme_stylebox_override("panel", K.panel_box().pad(22, 16, 22, 14))
		panel.custom_minimum_size = Vector2(minf(1240.0, _size.x - 40.0), minf(760.0, _size.y - 40.0))
		center.add_child(panel)
		var col := _vbox(10)
		panel.add_child(col)

		# tabs
		var tabs := _hbox(6)
		tabs.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_child(tabs)
		var keys := {"inventory": "inventory", "craft": "craft", "build": "build", "map": "map"}
		for t in S.TABS:
			var b := K.Btn.new(t[1], {"kind": "tab", "active": t[0] == tab})
			var tid: String = t[0]
			b.pressed.connect(func(): open_tab(tid))
			b.focus_mode = Control.FOCUS_NONE
			tabs.add_child(b)
			var cap := K.KeyCap.new(Controls.label(keys[t[0]]) if Controls.device != "pad" else "", 14)
			if Controls.device != "pad":
				cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				tabs.add_child(cap)
			tabs.add_child(_gap(8))

		var body := _vbox(0)
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(body)
		match tab:
			"inventory": _render_inventory(body)
			"craft": _render_craft(body)
			"build": _render_build(body)
			"map": _render_map(body)

		var foot_text := "[kbd]Esc[/kbd] close   [kbd]Tab[/kbd] [kbd]C[/kbd] [kbd]B[/kbd] [kbd]M[/kbd] switch"
		if Controls.device == "pad":
			foot_text = "[kbd]B[/kbd] close   [kbd]LB[/kbd] [kbd]RB[/kbd] switch tabs   [kbd]A[/kbd] choose   [kbd]X[/kbd] use   [kbd]Y[/kbd] send across"
		elif tab == "inventory":
			foot_text += "   ·   click: pick up / put down   shift-click: send across   right-click: use or wear   [kbd]Del[/kbd] drop"
		var foot := K.text(foot_text, 14, Color.BLACK if K.contrast() else K.INK_SOFT, {"lh": 1.3, "align": 1})
		foot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(foot)

		# focus
		var target: Control = null
		if _focus_sid != "":
			target = _find_sid(_holder, _focus_sid)
		if target == null:
			target = _first
		if target != null:
			target.grab_focus()

	func _find_sid(n: Node, sid: String) -> Control:
		if n is Control and n.get("sid") != null and str(n.sid) == sid:
			return n
		for c in n.get_children():
			var f := _find_sid(c, sid)
			if f != null:
				return f
		return null

	# ------------------------------------------------------------------ inventory

	func _slot(c, i: int, prefix: String, px := 60.0) -> S.SlotBtn:
		var b := S.SlotBtn.new(px)
		b.sid = "%s%d" % [prefix, i]
		var s = c.get_slot(i)
		b.set_item("" if s == null else s.id, 0 if s == null else int(s.n))
		b.held = _held != null and _held.c == c and _held.i == i
		b.clicked.connect(func(button: int, shift: bool): _slot_clicked(c, i, button, shift))
		b.focus_entered.connect(func(): _show_detail(c, i))
		if _first == null:
			_first = b
		return b

	func _grid(c, prefix: String, cols: int, from := 0, to := -1, hot := false) -> GridContainer:
		var gr := GridContainer.new()
		gr.columns = cols
		gr.add_theme_constant_override("h_separation", 6)
		gr.add_theme_constant_override("v_separation", 6)
		gr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var end: int = c.size() if to < 0 else to
		for i in range(from, end):
			var b := _slot(c, i, prefix)
			if hot:
				b.label = str(i + 1)
			gr.add_child(b)
		return gr

	func _weight_line(c, cap_kg: float, label: String) -> Control:
		var row := _hbox(10)
		var w: float = c.weight()
		var bar := K.Bar.new(180, 10)
		bar.value = clampf(w / maxf(1.0, cap_kg), 0.0, 1.0)
		if w > cap_kg:
			bar.set_colors(Color("d9735a"), Color("b8452f"))
		else:
			bar.set_colors(Color("8fc46a"), Color("5d9a45"))
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(bar)
		row.add_child(_small("%s %.1f / %d kg%s" % [label, w, int(cap_kg), "  ·  overloaded: slow, no sprint" if w > cap_kg else ""], Color(0, 0, 0, 0), 14.0))
		return row

	func _render_inventory(body: VBoxContainer) -> void:
		var cols := _hbox(26)
		cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(cols)
		var left := _vbox(8)
		cols.add_child(left)
		left.add_child(_title("Your pack"))
		left.add_child(_weight_line(g.pack, g.carry_easy(), "Carrying"))
		left.add_child(_small("Hotbar (keys 1 to 8)", Color(0, 0, 0, 0), 13.0, "italic"))
		left.add_child(_grid(g.pack, "p", 8, 0, 8, true))
		left.add_child(_gap(4))
		left.add_child(_grid(g.pack, "p", 8, 8, -1))
		left.add_child(_gap(8))
		left.add_child(_title("Worn", 19))
		var eq := _hbox(8)
		left.add_child(eq)
		var ghosts := {"head": "cap", "body": "vest", "legs": "boots", "off": "shield"}
		for slot in IT.SLOTS:
			var v := _vbox(2)
			var b := S.SlotBtn.new(60)
			b.sid = "eq_" + slot
			var cur: String = g.equip.get(slot, "")
			b.set_item(cur, 1 if cur != "" else 0)
			b.ghost = ghosts[slot]
			var sl: String = slot
			b.clicked.connect(func(_button: int, _shift: bool): g.unequip(sl))
			b.focus_entered.connect(func(): _show_equip_detail(sl))
			v.add_child(b)
			var lab := _small(IT.SLOT_NAMES[slot], Color(0, 0, 0, 0), 13.0)
			lab.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			v.add_child(lab)
			eq.add_child(v)
		var arm := _vbox(2)
		arm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		arm.add_child(_small("Armour", Color(0, 0, 0, 0), 14.0, "bold"))
		arm.add_child(K.text("%d%%" % int(round(g.armor_total() * 100.0)), 28, Color.BLACK if K.contrast() else K.BURGUNDY, {"font": "display_bold", "lh": 1.0}))
		arm.add_child(_small("less harm taken", Color(0, 0, 0, 0), 13.0, "italic"))
		eq.add_child(_gap(10))
		eq.add_child(arm)

		var right := _vbox(8)
		right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(right)
		var other = _other()
		if other != null:
			var is_chest: bool = other.kind == "chest"
			right.add_child(_title("Chest" if is_chest else "Pudding's saddlebags"))
			if is_chest:
				right.add_child(_small("%d of %d slots used. Costs at home come out of chests too." % [other.used(), other.size()], Color(0, 0, 0, 0), 14.0))
			else:
				right.add_child(_small("%d of %d slots used  ·  %.0f kg. Pudding does not mind. Much." % [other.used(), other.size(), other.weight()], Color(0, 0, 0, 0), 14.0))
			right.add_child(_grid(other, "o", 8))
		else:
			right.add_child(_title("Pudding's saddlebags"))
			right.add_child(_para("Pudding is too far away to reach the saddlebags. Call with [kbd]%s[/kbd], or walk over: within a few steps, or in the saddle, they open here." % K.escape_bb(Controls.label("whistle")), 16, Color(0, 0, 0, 0), "italic"))
		right.add_child(_gap(10))
		_detail_box = _vbox(4)
		var dp := PanelContainer.new()
		var sb := K.flat(Color(140 / 255.0, 47 / 255.0, 57 / 255.0, 0.08), 10)
		dp.add_theme_stylebox_override("panel", _pad(sb, 14, 10, 14, 10))
		dp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dp.custom_minimum_size = Vector2(0, 150)
		dp.add_child(_detail_box)
		right.add_child(dp)
		if _held != null:
			var s = _held.c.get_slot(_held.i)
			if s != null:
				_detail_box.add_child(_para("Moving [b]%s[/b]: choose a slot for it, or click it again to put it back." % K.escape_bb(IT.label(s.id, int(s.n)))))

	static func _pad(s: StyleBox, l: float, t: float, r: float, b: float) -> StyleBox:
		s.content_margin_left = l
		s.content_margin_top = t
		s.content_margin_right = r
		s.content_margin_bottom = b
		return s

	## The chest that is open, else the saddlebags if Pudding is near.
	func _other():
		if chest != null and chest.has("store"):
			return chest.store
		return g.bags_reachable()

	func _show_detail(c, i: int) -> void:
		if _detail_box == null or not is_instance_valid(_detail_box) or _held != null:
			return
		for ch in _detail_box.get_children():
			ch.queue_free()
		var s = c.get_slot(i)
		if s == null:
			_detail_box.add_child(_small("Empty slot.", Color(0, 0, 0, 0), 15.0, "italic"))
			return
		var it := IT.get_item(s.id)
		var row := _hbox(12)
		row.add_child(Icons.ItemIcon.new(s.id, Vector2(48, 48)))
		var v := _vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(K.text(K.escape_bb(IT.label(s.id, int(s.n))), 19, K.ink(), {"font": "bold", "lh": 1.2}))
		v.add_child(_para(K.escape_bb(str(it.desc)), 15, Color(0, 0, 0, 0), "italic"))
		var facts: Array[String] = []
		if it.has("damage") and it.kind in ["tool", "weapon"]:
			facts.append("Damage %d" % int(it.damage))
		if it.has("tool") and it.tool in ["axe", "pick"]:
			facts.append("%s %s" % ["Iron" if int(it.get("power", 1)) >= 2 else "Stone", "axe" if it.tool == "axe" else "pick"])
		if it.has("armor"):
			facts.append("Armour %d%%" % int(round(float(it.armor) * 100.0)))
		if it.has("food"):
			var f: Dictionary = it.food
			for k in ["hunger", "thirst", "health"]:
				if f.has(k) and float(f[k]) != 0.0:
					facts.append("%s%d %s" % ["+" if float(f[k]) > 0 else "", int(f[k]), {"hunger": "food", "thirst": "water", "health": "health"}[k]])
		if it.has("horse"):
			facts.append("Pudding likes it")
		facts.append("%.2f kg each" % float(it.w))
		v.add_child(_small(K.escape_bb("  ·  ".join(facts)), Color(0, 0, 0, 0), 14.0, "medium"))
		var how := ""
		if IT.usable(s.id):
			how = "Right-click (or select it on the hotbar and press %s) to %s." % [Controls.label("attack"), "drink" if s.id.begins_with("waterskin") else "eat"]
		elif it.kind == "armour":
			how = "Right-click to wear."
		elif it.kind in ["tool", "weapon"]:
			how = "Put it on the hotbar (top row) and press its number to hold it."
		if how != "":
			v.add_child(_small(K.escape_bb(how), Color(0, 0, 0, 0), 14.0, "italic"))
		row.add_child(v)
		_detail_box.add_child(row)

	func _show_equip_detail(slot: String) -> void:
		if _detail_box == null or not is_instance_valid(_detail_box) or _held != null:
			return
		for ch in _detail_box.get_children():
			ch.queue_free()
		var cur: String = g.equip.get(slot, "")
		if cur == "":
			_detail_box.add_child(_small("Nothing worn here. Right-click armour in your pack to put it on.", Color(0, 0, 0, 0), 15.0, "italic"))
			return
		var it := IT.get_item(cur)
		_detail_box.add_child(K.text(K.escape_bb(it.name), 19, K.ink(), {"font": "bold", "lh": 1.2}))
		_detail_box.add_child(_para(K.escape_bb(str(it.desc)), 15, Color(0, 0, 0, 0), "italic"))
		_detail_box.add_child(_small("Armour %d%%. Click to take it off." % int(round(float(it.get("armor", 0.0)) * 100.0)), Color(0, 0, 0, 0), 14.0))

	func _slot_clicked(c, i: int, button: int, shift: bool) -> void:
		var other = _other()
		if button == MOUSE_BUTTON_RIGHT:
			_held = null
			g.inv_use(c, i)
			return
		if shift:
			_held = null
			if other != null:
				var to = other if c == g.pack else g.pack
				if IV.quick_move(c, i, to) > 0:
					Audio.ui_tick()
				else:
					g.toast("No room there.", "info")
			elif c == g.pack:
				# No other bag open: between the hotbar and the rest of the pack.
				_swap_hotbar(i)
			return
		if _held == null:
			if c.get_slot(i) != null:
				_held = {"c": c, "i": i}
				Audio.ui_click()
				_focus_sid = ("p" if c == g.pack else "o") + str(i)
				_render()
			return
		var h = _held
		_held = null
		if not (h.c == c and h.i == i):
			IV.move(h.c, h.i, c, i)
			Audio.ui_tick()
			g.on_inventory_moved()
		_focus_sid = ("p" if c == g.pack else "o") + str(i)
		_render()

	func _swap_hotbar(i: int) -> void:
		var p = g.pack
		if i < IV.HOTBAR:
			for j in range(IV.HOTBAR, p.size()):
				if p.get_slot(j) == null:
					IV.move(p, i, p, j)
					return
		else:
			for j in IV.HOTBAR:
				if p.get_slot(j) == null:
					IV.move(p, i, p, j)
					return
			IV.move(p, i, p, g.selected)

	func drop_focused() -> void:
		var f := get_viewport().gui_get_focus_owner()
		if f == null or not (f is S.SlotBtn):
			return
		var sid: String = f.sid
		if sid.begins_with("p"):
			g.inv_drop(g.pack, int(sid.substr(1)))
		elif sid.begins_with("o") and _other() != null:
			g.inv_drop(_other(), int(sid.substr(1)))

	# ------------------------------------------------------------------ crafting

	func _render_craft(body: VBoxContainer) -> void:
		var cols := _hbox(18)
		cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(cols)
		# stations
		var left := _vbox(6)
		left.custom_minimum_size.x = 220
		cols.add_child(left)
		left.add_child(_title("Where"))
		for st in CR.STATIONS:
			var c := S.Card.new()
			c.sid = "st_" + st
			var near: bool = g.station_near(st)
			var built: bool = st == "hand" or g.base.has_kind(st)
			c.accent = st == station
			c.enabled = built
			var v := _vbox(0)
			c.add_child(v)
			v.add_child(K.text(CR.STATION_NAMES[st], 18, K.ink(), {"font": "bold", "lh": 1.2}))
			var note := "always" if st == "hand" else ("here" if near else ("at home" if built else "not built yet"))
			v.add_child(_small(note, Color("3d7a34") if near else Color(0, 0, 0, 0), 13.0, "italic"))
			var sst: String = st
			c.activated.connect(func(_alt: bool):
				station = sst
				_focus_sid = "st_" + sst
				Audio.ui_click()
				_render())
			left.add_child(c)
			if st == station and _first == null:
				_first = c
		# recipes
		var mid := _vbox(6)
		mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(mid)
		var near_here: bool = g.station_near(station)
		mid.add_child(_title(CR.STATION_NAMES[station]))
		if not near_here:
			mid.add_child(_small(K.escape_bb(CR.STATION_NEEDS.get(station, "")), K.DANGER, 15.0, "italic"))
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		mid.add_child(scroll)
		var list := _vbox(6)
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var inner := MarginContainer.new()
		for k in ["left", "right", "top", "bottom"]:
			inner.add_theme_constant_override("margin_" + k, 6)
		inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner.add_child(list)
		scroll.add_child(inner)
		var stores = g.stores_for(station)
		var ids: Array = CR.for_station(station)
		# What can be made right now first.
		ids.sort_custom(func(a, b): return int(stores.has_all(CR.recipe(a).cost)) > int(stores.has_all(CR.recipe(b).cost)))
		for rid in ids:
			var r := CR.recipe(rid)
			if r.has("apply") and g.upgrade_level(r.apply) >= int(r.level):
				continue
			if r.has("apply") and int(r.level) > g.upgrade_level(r.apply) + 1:
				continue
			list.add_child(_recipe_row(rid, r, stores, near_here))
		# queue
		var right := _vbox(6)
		right.custom_minimum_size.x = 270
		cols.add_child(right)
		right.add_child(_title("Making"))
		if g.crafter.queue.is_empty():
			right.add_child(_para("Nothing yet. Pick a recipe: it is paid for at once and made over the next few seconds, wherever you go.", 15, Color(0, 0, 0, 0), "italic"))
		for qi in g.crafter.queue.size():
			var q: Dictionary = g.crafter.queue[qi]
			var c := S.Card.new()
			c.sid = "q%d" % qi
			var row := _hbox(10)
			c.add_child(row)
			var r2 := CR.recipe(q.id)
			row.add_child(Icons.ItemIcon.new(r2.out if r2.out != "" else "leather", Vector2(32, 32)))
			var v := _vbox(3)
			v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			v.add_child(K.text(K.escape_bb(CR.title(q.id)), 16, K.ink(), {"font": "bold", "lh": 1.15}))
			var bar := K.Bar.new(140, 8)
			bar.set_colors(K.GOLD_BRIGHT, Color("d9a52e"))
			bar.value = g.crafter.progress() if qi == 0 else 0.0
			v.add_child(bar)
			_queue_bars.append([bar, qi])
			row.add_child(v)
			var qq: int = qi
			c.activated.connect(func(_alt: bool): g.craft_cancel(qq))
			right.add_child(c)
		if not g.crafter.queue.is_empty():
			right.add_child(_small("Click one to cancel it and get the materials back.", Color(0, 0, 0, 0), 13.0, "italic"))

	func _recipe_row(rid: String, r: Dictionary, stores, near_here: bool) -> Control:
		var c := S.Card.new()
		c.sid = "r_" + rid
		var can: bool = near_here and stores.has_all(r.cost)
		c.enabled = can
		var row := _hbox(12)
		c.add_child(row)
		row.add_child(Icons.ItemIcon.new(r.out if r.out != "" else "leather", Vector2(40, 40)))
		var v := _vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(v)
		var head := _hbox(8)
		v.add_child(head)
		head.add_child(K.text(K.escape_bb(CR.title(rid)), 18, K.ink(), {"font": "bold", "lh": 1.15}))
		head.add_child(_small("%ds" % int(r.time), Color(0, 0, 0, 0), 13.0, "italic"))
		var bits: Array[String] = []
		for id in r.cost:
			var have: int = stores.count(id)
			var need: int = int(r.cost[id])
			var col := "3d7a34" if have >= need else "b8452f"
			bits.append("[color=#%s]%s %d/%d[/color]" % [col, K.escape_bb(IT.name_of(id)), mini(have, need), need])
		v.add_child(K.text("  ·  ".join(bits), 15, K.ink(), {"lh": 1.25, "wrap": 0.0}))
		var desc := str(r.get("desc", ""))
		if desc == "" and r.out != "":
			desc = str(IT.get_item(r.out).desc)
		v.add_child(_small(K.escape_bb(desc), Color(0, 0, 0, 0), 13.5, "italic"))
		c.activated.connect(func(alt: bool):
			_focus_sid = "r_" + rid
			g.craft(rid, 5 if alt else 1, station))
		if _first == null:
			_first = c
		return c

	# ------------------------------------------------------------------ building

	func _render_build(body: VBoxContainer) -> void:
		var top := _hbox(10)
		body.add_child(top)
		top.add_child(_para("Choose something to build, then place it on your home ground: [b]%s[/b] place, [b]R[/b] or the wheel turns it, [b]%s[/b] or [b]Esc[/b] cancels. Costs come from your pack, Pudding's saddlebags when close, and the chests at home." % [K.escape_bb(Controls.label("attack")), K.escape_bb(Controls.label("block"))], 15, Color(0, 0, 0, 0), "italic"))
		body.add_child(_gap(6))
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(scroll)
		var inner := MarginContainer.new()
		for k in ["left", "right", "top", "bottom"]:
			inner.add_theme_constant_override("margin_" + k, 6)
		inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(inner)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner.add_child(grid)
		var stores = g.stores_for("build")
		var next_kind: String = g.next_goal_kind()
		for kind in BL.ORDER:
			var b := BL.info(kind)
			var c := S.Card.new()
			c.sid = "b_" + kind
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.custom_minimum_size = Vector2(360, 0)
			c.accent = kind == next_kind
			var miss: String = g.base.needs_text(b.get("needs", []))
			c.enabled = miss == "" and stores.has_all(b.cost)
			var v := _vbox(3)
			c.add_child(v)
			var head := _hbox(8)
			v.add_child(head)
			head.add_child(K.text(K.escape_bb(b.name), 19, K.ink(), {"font": "bold", "lh": 1.15}))
			var n: int = g.base.count(kind)
			if n > 0:
				head.add_child(_small("(%d built)" % n, Color(0, 0, 0, 0), 13.0, "italic"))
			if kind == next_kind:
				head.add_child(_small("next", Color("3d7a34"), 13.0, "bold_italic"))
			var bits: Array[String] = []
			for id in b.cost:
				var have: int = stores.count(id)
				var need: int = int(b.cost[id])
				bits.append("[color=#%s]%s %d/%d[/color]" % ["3d7a34" if have >= need else "b8452f", K.escape_bb(IT.name_of(id)), mini(have, need), need])
			v.add_child(K.text("  ·  ".join(bits), 14.5, K.ink(), {"lh": 1.25, "wrap": 330.0}))
			if miss != "":
				v.add_child(_small("Needs first: " + K.escape_bb(miss), K.DANGER, 13.5, "bold_italic"))
			v.add_child(K.text(K.escape_bb(str(b.desc)), 13.5, Color.BLACK if K.contrast() else K.INK_SOFT, {"font": "italic", "lh": 1.25, "wrap": 330.0}))
			var up := BL.next_up(kind, 1)
			if not up.is_empty() and up.to != kind:
				v.add_child(_small("Later: hold %s on it to make it a %s." % [K.escape_bb(Controls.label("interact")), K.escape_bb(BL.name_of(up.to).to_lower())], Color(0, 0, 0, 0), 13.0, "italic"))
			var bk: String = kind
			c.activated.connect(func(_alt: bool):
				if miss != "":
					g.toast("Build a %s first." % miss.to_lower(), "info")
					return
				close()
				g.begin_build(bk))
			grid.add_child(c)
			if _first == null or kind == next_kind:
				_first = c

	# ------------------------------------------------------------------ map

	func _render_map(body: VBoxContainer) -> void:
		var row := _hbox(20)
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(row)
		var side := minf(_size.y - 230.0, 620.0)
		var mv := S.MapView.new()
		mv.custom_minimum_size = Vector2(side, side)
		if _map_tex == null:
			var img = g.world.map_image() if g.world.has_method("map_image") else null
			if img is Image:
				_map_tex = ImageTexture.create_from_image(img)
		mv.tex = _map_tex
		var ws = g.world.get("map_size")
		mv.world_size = float(ws) if ws != null else 2048.0
		mv.markers = g.map_markers()
		row.add_child(mv)
		var legend := _vbox(8)
		legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(legend)
		legend.add_child(_title("The lands of Sir Osric"))
		legend.add_child(_para("All of it, if you ask him. Further from home: better timber, ore and fruit, and worse company.", 15, Color(0, 0, 0, 0), "italic"))
		var r: Dictionary = g.world.region_at(g.hero.x, g.hero.z) if g.world.has_method("region_at") else {}
		legend.add_child(_para("You are in [b]%s[/b]." % K.escape_bb(str(r.get("name", "the wilds")))))
		for e in [["home", "Home"], ["horse", "Pudding"], ["sack", "Your dropped pack"], ["camp", "Brigand camp"]]:
			var lr := _hbox(10)
			lr.add_child(S.LegendDot.new(e[0]))
			lr.add_child(_small(e[1], Color(0, 0, 0, 0), 15.0))
			legend.add_child(lr)
		legend.add_child(_gap(8))
		legend.add_child(_title("Regions", 18))
		for line in ["[b]Home Meadow[/b]: grass, berries, sticks. Safe-ish.", "[b]The Forest[/b]: timber, mushrooms, wolves after dark.",
				"[b]The Hills[/b]: stone, flint, iron and coal; boars and brigands.", "[b]The Marsh[/b]: clay and dead wood; brigand camps.",
				"[b]The Deep Wood[/b]: giant trees, sunfruit, bears. Bring an iron axe."]:
			legend.add_child(_para(line, 14.5))

	# ------------------------------------------------------------------ keys

	func _unhandled_input(event: InputEvent) -> void:
		if not is_open():
			return
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			if _held != null:
				_held = null
				_render()
			else:
				close()
				g.on_screens_closed()
			return
		if event is InputEventJoypadButton and event.pressed:
			var order := ["inventory", "craft", "build", "map"]
			var at := order.find(tab)
			if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
				get_viewport().set_input_as_handled()
				open_tab(order[(at + 3) % 4])
			elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				get_viewport().set_input_as_handled()
				open_tab(order[(at + 1) % 4])
			elif event.button_index == JOY_BUTTON_BACK:
				get_viewport().set_input_as_handled()
				close()
				g.on_screens_closed()
			return
		if not (event is InputEventKey) or not event.pressed or event.echo:
			return
		var code := OS.get_keycode_string(event.physical_keycode)
		if event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE:
			get_viewport().set_input_as_handled()
			drop_focused()
			return
		for pair in [["inventory", "inventory"], ["craft", "craft"], ["build", "build"], ["map", "map"]]:
			var codes: Array = Settings.values.bindings.get(pair[0], [])
			if code in codes:
				get_viewport().set_input_as_handled()
				if tab == pair[1]:
					close()
					g.on_screens_closed()
				else:
					open_tab(pair[1])
				return
		# Number keys on a pack slot: put that stack on the hotbar there.
		if tab == "inventory" and code.length() == 1 and code >= "1" and code <= "8":
			var f := get_viewport().gui_get_focus_owner()
			if f is S.SlotBtn and str(f.sid).begins_with("p"):
				get_viewport().set_input_as_handled()
				var i := int(str(f.sid).substr(1))
				var j := int(code) - 1
				if i != j:
					IV.move(g.pack, i, g.pack, j)
					Audio.ui_tick()


## A legend picture: one map marker on its own.
class LegendDot extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var kind := ""

	func _init(k: String) -> void:
		kind = k
		custom_minimum_size = Vector2(26, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var p := size * 0.5
		match kind:
			"home":
				draw_colored_polygon(PackedVector2Array([p + Vector2(-9, 1), p + Vector2(0, -9), p + Vector2(9, 1), p + Vector2(9, 9), p + Vector2(-9, 9)]), K.GOLD)
			"horse":
				draw_circle(p, 10, Color(K.DARK, 0.7), true, -1.0, true)
				K.draw_horseshoe(self, Rect2(p - Vector2(7, 7), Vector2(14, 14)), Color("8fc46a"))
			"sack":
				draw_circle(p, 7, Color("c89a5a"), true, -1.0, true)
				draw_circle(p, 7, K.INK, false, 2.0, true)
			"camp":
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -8), p + Vector2(8, 7), p + Vector2(-8, 7)]), K.DANGER)
