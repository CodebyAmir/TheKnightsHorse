# Item pictures, drawn in code: a log for wood, a fish for fish, an axe for an axe.
# Each is designed in a 32 x 32 box and scaled to whatever rectangle it is given, with
# a darker outline and a light glint so they read like painted inventory icons.
# Use as:  const Icons = preload("res://scripts/survival/ui/icons.gd")
#          Icons.draw_item(canvas_item, "wood", Rect2(...))
#          var c = Icons.ItemIcon.new("wood", Vector2(40, 40))
extends RefCounted

const Items = preload("res://scripts/survival/items.gd")


static func _c(hex: int) -> Color:
	return Color.hex((hex << 8) | 0xff)


static func _dark(c: Color, k := 0.55) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)


static func _light(c: Color, k := 0.35) -> Color:
	return c.lerp(Color.WHITE, k)


## Points of the 32 x 32 design space mapped into `r`.
static func _map(r: Rect2, pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(r.position + Vector2(p[0], p[1]) * r.size / 32.0)
	return out


static func _poly(ci: CanvasItem, r: Rect2, pts: Array, fill: Color, edge := true) -> void:
	var p := _map(r, pts)
	if Geometry2D.triangulate_polygon(p).is_empty():
		return
	ci.draw_colored_polygon(p, fill)
	if edge:
		var loop := p.duplicate()
		loop.append(p[0])
		ci.draw_polyline(loop, _dark(fill), maxf(1.0, r.size.x / 26.0), true)


static func _circle(ci: CanvasItem, r: Rect2, cx: float, cy: float, rad: float, fill: Color, edge := true) -> void:
	var k := r.size.x / 32.0
	var c := r.position + Vector2(cx, cy) * k
	ci.draw_circle(c, rad * k, fill, true, -1.0, true)
	if edge:
		ci.draw_circle(c, rad * k, _dark(fill), false, maxf(1.0, r.size.x / 26.0), true)


static func _line(ci: CanvasItem, r: Rect2, a: Array, b: Array, col: Color, w: float) -> void:
	var k := r.size.x / 32.0
	ci.draw_line(r.position + Vector2(a[0], a[1]) * k, r.position + Vector2(b[0], b[1]) * k, col, maxf(1.0, w * k), true)


static func _rbox(ci: CanvasItem, r: Rect2, x: float, y: float, w: float, h: float, rad: float, fill: Color, angle := 0.0) -> void:
	var k := r.size.x / 32.0
	var c := r.position + Vector2(x + w * 0.5, y + h * 0.5) * k
	ci.draw_set_transform(c, angle)
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.set_corner_radius_all(int(rad * k))
	s.border_color = _dark(fill)
	s.set_border_width_all(maxi(1, int(r.size.x / 26.0)))
	s.anti_aliasing = true
	ci.draw_style_box(s, Rect2(-Vector2(w, h) * k * 0.5, Vector2(w, h) * k))
	ci.draw_set_transform(Vector2.ZERO, 0.0)


## Draws the picture for an item id into `r`.
static func draw_item(ci: CanvasItem, id: String, r: Rect2) -> void:
	var it := Items.get_item(id)
	var col := _c(int(it.get("col", 0x888888)))
	var col2 := _c(int(it.get("col2", 0x8a6238)))
	draw_icon(ci, str(it.get("icon", "rock")), r, col, col2)


static func draw_icon(ci: CanvasItem, key: String, r: Rect2, col: Color, col2: Color) -> void:
	var wood := _c(0x8a6238)
	var steel := _c(0xc8ced8)
	match key:
		"log":
			for i in 2:
				var y := 9.0 + i * 9.0
				_rbox(ci, r, 4 + i * 2, y, 22, 9, 4, col, -0.12)
				_circle(ci, r, 25.5 + i * 2, y + 3.0, 4.2, col2)
				_circle(ci, r, 25.5 + i * 2, y + 3.0, 1.6, _dark(col2, 0.8), false)
		"sticks":
			for i in 4:
				_line(ci, r, [5 + i * 2, 26 - i * 3], [27 - i, 6 + i * 2], _dark(col, 0.7), 3.4)
				_line(ci, r, [5 + i * 2, 26 - i * 3], [27 - i, 6 + i * 2], col, 2.2)
			_line(ci, r, [16, 15], [20, 20], col, 1.6)
		"rock":
			_poly(ci, r, [[5, 22], [8, 12], [15, 7], [24, 9], [28, 18], [25, 26], [11, 27]], col)
			_poly(ci, r, [[10, 13], [15, 9], [21, 10], [16, 14]], _light(col, 0.4), false)
		"flint":
			_poly(ci, r, [[6, 24], [11, 8], [20, 5], [27, 14], [22, 27], [12, 28]], col)
			_poly(ci, r, [[12, 10], [19, 7], [16, 16]], _light(col, 0.45), false)
			_line(ci, r, [15, 18], [21, 24], _light(col, 0.25), 1.2)
		"fiber":
			for i in 5:
				var x := 9.0 + i * 3.5
				_line(ci, r, [16, 28], [x, 5 + absf(i - 2) * 3], _dark(col, 0.7), 2.4)
				_line(ci, r, [16, 28], [x, 5 + absf(i - 2) * 3], col, 1.5)
			_rbox(ci, r, 12, 18, 8, 3, 1, _c(0xbca06a))
		"resin":
			_poly(ci, r, [[16, 4], [23, 16], [24, 22], [20, 27], [12, 27], [8, 22], [9, 16]], col)
			_circle(ci, r, 13, 16, 2.5, _light(col, 0.6), false)
		"clay":
			_poly(ci, r, [[5, 24], [7, 15], [14, 11], [22, 11], [27, 16], [27, 24], [18, 27]], col)
			_line(ci, r, [9, 19], [24, 18], _dark(col, 0.8), 1.2)
			_circle(ci, r, 12, 15, 1.6, _light(col, 0.4), false)
		"ore":
			_poly(ci, r, [[5, 22], [8, 11], [16, 6], [25, 9], [28, 19], [24, 27], [10, 27]], col2)
			_poly(ci, r, [[10, 14], [15, 11], [17, 17], [12, 19]], col)
			_poly(ci, r, [[19, 18], [24, 16], [24, 22], [20, 23]], col)
			_circle(ci, r, 20, 11, 1.8, _c(0xd88a5a), false)
		"coal":
			_poly(ci, r, [[6, 22], [9, 12], [17, 8], [25, 11], [27, 21], [21, 27], [10, 26]], col)
			_poly(ci, r, [[12, 12], [17, 10], [15, 15]], _c(0x6a6a72), false)
			_poly(ci, r, [[20, 18], [24, 16], [23, 21]], _c(0x5a5a62), false)
		"hide":
			_poly(ci, r, [[8, 6], [14, 9], [18, 9], [24, 6], [26, 13], [23, 17], [26, 25], [20, 27], [16, 24], [12, 27], [6, 25], [9, 17], [6, 13]], col)
			_poly(ci, r, [[12, 12], [20, 12], [21, 20], [11, 20]], _light(col, 0.2), false)
		"bone":
			_line(ci, r, [9, 23], [23, 9], _dark(col, 0.6), 6.0)
			_line(ci, r, [9, 23], [23, 9], col, 4.4)
			for p in [[7, 21], [11, 25], [21, 7], [25, 11]]:
				_circle(ci, r, p[0], p[1], 3.2, col)
		"fang":
			_poly(ci, r, [[10, 6], [22, 6], [21, 12], [17, 27], [14, 27], [11, 12]], col)
			_line(ci, r, [14, 9], [15, 22], _dark(col, 0.85), 1.2)
		"ingot":
			_poly(ci, r, [[4, 22], [9, 13], [27, 13], [28, 22]], _dark(col, 0.85))
			_poly(ci, r, [[9, 13], [12, 8], [25, 8], [27, 13]], _light(col, 0.3))
			_poly(ci, r, [[6, 25], [9, 18], [24, 18], [27, 25]], col)
		"cloth":
			_poly(ci, r, [[5, 9], [27, 9], [27, 24], [5, 24]], col)
			_poly(ci, r, [[5, 9], [27, 9], [24, 13], [8, 13]], _light(col, 0.35), false)
			for i in 3:
				_line(ci, r, [8 + i * 7, 15], [8 + i * 7, 22], _dark(col, 0.8), 1.0)
		"rope":
			for i in 3:
				_circle(ci, r, 16, 16, 11.0 - i * 3.5, Color(0, 0, 0, 0), false)
				var k := r.size.x / 32.0
				ci.draw_arc(r.position + Vector2(16, 16) * k, (11.0 - i * 3.5) * k, 0, TAU, 24, _dark(col, 0.6), 3.4 * k, true)
				ci.draw_arc(r.position + Vector2(16, 16) * k, (11.0 - i * 3.5) * k, 0, TAU, 24, col, 2.2 * k, true)
			_line(ci, r, [24, 22], [29, 29], col, 2.2)
		"leather":
			_rbox(ci, r, 5, 8, 22, 17, 3, col)
			_line(ci, r, [8, 11], [24, 11], _light(col, 0.3), 1.0)
			_line(ci, r, [8, 22], [24, 22], _light(col, 0.3), 1.0)
			_rbox(ci, r, 13, 6, 6, 21, 1, _c(0xbca06a))
		"coins":
			for p in [[11, 21], [20, 22], [16, 13]]:
				_circle(ci, r, p[0], p[1], 6.5, col)
				_circle(ci, r, p[0], p[1], 3.6, _light(col, 0.35), false)
		"hay":
			for i in 7:
				var x := 7.0 + i * 3.0
				_line(ci, r, [x, 27], [x + (i - 3) * 1.2, 7], _dark(col, 0.75), 2.2)
				_line(ci, r, [x, 27], [x + (i - 3) * 1.2, 7], col, 1.4)
			_rbox(ci, r, 6, 16, 20, 4, 1, _c(0x8c2f39))
		"berries":
			_poly(ci, r, [[16, 4], [22, 7], [16, 10]], _c(0x4f7a4a))
			for p in [[11, 16], [19, 15], [15, 22], [22, 22], [9, 24]]:
				_circle(ci, r, p[0], p[1], 4.4, col)
				_circle(ci, r, p[0] - 1.2, p[1] - 1.4, 1.2, _light(col, 0.6), false)
		"mushroom":
			_rbox(ci, r, 13, 15, 6, 13, 2, _c(0xefe2c8))
			_poly(ci, r, [[4, 17], [6, 10], [12, 6], [20, 6], [26, 10], [28, 17]], col)
			for p in [[11, 11], [19, 10], [23, 14]]:
				_circle(ci, r, p[0], p[1], 1.4, _light(col, 0.55), false)
		"leaf":
			_poly(ci, r, [[6, 26], [8, 14], [16, 6], [26, 5], [25, 15], [18, 24]], col)
			_line(ci, r, [7, 25], [22, 9], _dark(col, 0.7), 1.3)
		"fruit":
			_circle(ci, r, 16, 18, 10.0, col)
			_circle(ci, r, 12, 14, 2.6, _light(col, 0.5), false)
			_line(ci, r, [16, 8], [18, 3], _c(0x5a3a22), 1.8)
			_poly(ci, r, [[18, 5], [25, 3], [21, 8]], _c(0x4f7a4a))
		"meat":
			_poly(ci, r, [[6, 18], [9, 9], [18, 6], [26, 10], [27, 19], [20, 26], [10, 26]], col)
			_poly(ci, r, [[10, 18], [12, 12], [18, 10], [22, 14], [20, 20], [13, 22]], _light(col, 0.25), false)
			_circle(ci, r, 25, 23, 3.2, _c(0xefe2c8))
		"fish":
			_poly(ci, r, [[4, 16], [10, 9], [20, 8], [25, 13], [30, 8], [29, 24], [25, 19], [20, 24], [10, 23]], col)
			_circle(ci, r, 9.5, 14, 1.6, _c(0x22180f), false)
			_line(ci, r, [15, 10], [15, 22], _dark(col, 0.8), 1.0)
		"bowl":
			_poly(ci, r, [[4, 14], [28, 14], [25, 23], [19, 27], [13, 27], [7, 23]], _c(0x8a6238))
			_poly(ci, r, [[5, 14], [27, 14], [24, 11], [8, 11]], col)
			for p in [[12, 12], [19, 12]]:
				_circle(ci, r, p[0], p[1], 1.8, _light(col, 0.4), false)
			_line(ci, r, [11, 9], [12, 5], Color(1, 1, 1, 0.6), 1.2)
			_line(ci, r, [18, 9], [19, 4], Color(1, 1, 1, 0.6), 1.2)
		"jerky":
			for i in 3:
				_rbox(ci, r, 6 + i * 2, 8 + i * 6, 20, 5, 2, _dark(col, 1.0 - i * 0.1), -0.25 + i * 0.15)
		"bread":
			_poly(ci, r, [[4, 22], [6, 13], [12, 8], [21, 8], [27, 13], [28, 22]], col)
			for i in 3:
				_line(ci, r, [10 + i * 5, 11], [13 + i * 5, 18], _light(col, 0.4), 1.4)
		"bandage":
			_rbox(ci, r, 6, 9, 20, 14, 6, col)
			_rbox(ci, r, 13, 6, 6, 20, 2, _c(0xc8412f))
		"skin", "skin_empty":
			var fat := 1.0 if key == "skin" else 0.6
			_poly(ci, r, [[13, 4], [19, 4], [19, 9], [16 + 10 * fat, 15], [16 + 10 * fat, 24], [16, 28], [16 - 10 * fat, 24], [16 - 10 * fat, 15], [13, 9]], col)
			_rbox(ci, r, 12, 3, 8, 3, 1, _c(0x5a3a22))
			if key == "skin":
				_circle(ci, r, 12, 17, 2.0, _light(col, 0.35), false)
		"line":
			_line(ci, r, [6, 27], [24, 5], wood, 2.4)
			_line(ci, r, [24, 5], [26, 20], col, 1.0)
			var k := r.size.x / 32.0
			ci.draw_arc(r.position + Vector2(24, 22) * k, 2.4 * k, 0, PI * 1.4, 10, _c(0xe8dcc0), 1.6 * k, true)
		"knife":
			_poly(ci, r, [[7, 25], [20, 8], [24, 7], [23, 11], [11, 27]], steel)
			_rbox(ci, r, 5, 22, 9, 4, 1.5, _c(0x5a3a22), -0.85)
		"axe":
			_line(ci, r, [9, 28], [21, 6], _dark(col2, 0.6), 3.8)
			_line(ci, r, [9, 28], [21, 6], col2, 2.6)
			_poly(ci, r, [[17, 6], [27, 4], [29, 13], [22, 14]], col)
			_line(ci, r, [27, 4], [29, 13], _light(col, 0.5), 1.2)
		"pick":
			_line(ci, r, [9, 28], [20, 8], _dark(col2, 0.6), 3.8)
			_line(ci, r, [9, 28], [20, 8], col2, 2.6)
			_poly(ci, r, [[5, 11], [12, 5], [20, 4], [28, 7], [29, 11], [21, 8], [12, 9]], col)
		"club":
			_poly(ci, r, [[8, 27], [5, 24], [17, 9], [21, 4], [28, 7], [27, 13], [12, 27]], col)
			for p in [[20, 9], [24, 11]]:
				_circle(ci, r, p[0], p[1], 1.3, _dark(col, 0.7), false)
		"spear":
			_line(ci, r, [5, 29], [23, 9], _dark(col, 0.6), 3.0)
			_line(ci, r, [5, 29], [23, 9], col, 2.0)
			_poly(ci, r, [[21, 9], [29, 3], [25, 12]], col2)
		"torch":
			_line(ci, r, [11, 29], [19, 12], _dark(col, 0.6), 3.6)
			_line(ci, r, [11, 29], [19, 12], col, 2.4)
			_poly(ci, r, [[16, 13], [17, 7], [21, 2], [22, 8], [25, 5], [24, 12], [20, 15]], col2)
			_poly(ci, r, [[18, 12], [20, 7], [22, 11]], _c(0xffe08a), false)
		"sword":
			_poly(ci, r, [[9, 21], [25, 5], [28, 4], [27, 7], [11, 23]], steel)
			_line(ci, r, [11, 19], [26, 5], Color(1, 1, 1, 0.6), 0.8)
			_line(ci, r, [6, 18], [14, 26], _c(0xe2b84a), 2.4)
			_line(ci, r, [5, 28], [10, 22], col2, 3.0)
			_circle(ci, r, 4.5, 28.5, 1.8, _c(0xe2b84a))
		"shield":
			_poly(ci, r, [[16, 3], [27, 7], [26, 18], [16, 29], [6, 18], [5, 7]], col)
			_poly(ci, r, [[16, 6], [24, 9], [23, 17], [16, 25], [9, 17], [8, 9]], col2, false)
			_circle(ci, r, 16, 14, 2.4, _c(0xc8ced8))
		"cap":
			_poly(ci, r, [[5, 22], [6, 14], [11, 8], [16, 6], [21, 8], [26, 14], [27, 22]], col)
			_rbox(ci, r, 4, 20, 24, 4, 2, _dark(col, 0.8))
		"vest":
			_poly(ci, r, [[9, 4], [13, 6], [19, 6], [23, 4], [28, 9], [25, 14], [24, 28], [8, 28], [7, 14], [4, 9]], col)
			_line(ci, r, [16, 7], [16, 27], _dark(col, 0.7), 1.2)
			_line(ci, r, [8, 21], [24, 21], _dark(col, 0.75), 1.6)
		"boots":
			_poly(ci, r, [[6, 5], [14, 5], [14, 20], [20, 22], [20, 27], [5, 27]], col)
			_poly(ci, r, [[17, 5], [25, 5], [25, 20], [30, 22], [30, 27], [17, 27]], _dark(col, 0.85))
		_:
			_circle(ci, r, 16, 16, 10, col)


## A control that shows one item's picture.
class ItemIcon extends Control:
	const IC = preload("res://scripts/survival/ui/icons.gd")
	var id := ""

	func _init(id_ := "", px := Vector2(36, 36)) -> void:
		id = id_
		custom_minimum_size = px
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_id(v: String) -> void:
		if v != id:
			id = v
			queue_redraw()

	func _draw() -> void:
		if id != "":
			IC.draw_item(self, id, Rect2(Vector2.ZERO, size))
