# The shared look of the interface: a storybook. Parchment panels, ink text,
# burgundy and gold accents. Colours, fonts, boxes and the small widgets that the
# HUD and the menus are both built from (everything is made in code).
# Use as:  const Kit = preload("res://scripts/ui/kit.gd")
#
# The font files are Latin subsets, so stars, ticks, arrows and key caps are drawn
# here as shapes instead of being left to whatever fallback font the PC has.
extends RefCounted

const INK := Color("2b1d12")
const INK_SOFT := Color("5a4632")
const PARCH := Color("f3e6c8")
const PARCH_2 := Color("e7d5ab")
const PARCH_EDGE := Color("b89a62")
const BURGUNDY := Color("8c2f39")
const BURGUNDY_DARK := Color("6a202a")
const GOLD := Color("e2b84a")
const GOLD_BRIGHT := Color("ffd96b")
const GREEN := Color("4f7a4a")
const DANGER := Color("c8412f")
const CREAM := Color("fff3d8")
const EDGE := Color("8f7748")
const TRACK := Color("c9b78c")
const NIGHT := Color("0f0a06")
## The dark brown of hints, prompts and toasts (give it an alpha).
const DARK := Color("22180f")
const CLEAR := Color(0, 0, 0, 0)

## Characters the fonts do not have: drawn as shapes.
const SPECIAL := "↑↓←→★☆✓"

static var _fonts: Dictionary = {}
static var _soft := {}
static var _starts_cache := {}
static var _theme: Theme
static var _blur_shader: Shader


# ------------------------------------------------------------------ settings shortcuts

static func contrast() -> bool:
	return bool(Settings.values.high_contrast)


## True when interface animation should be calmed (the Reduce motion option).
static func calm() -> bool:
	return bool(Settings.values.reduce_motion)


# ------------------------------------------------------------------ fonts

## display / display_bold (Almendra), body / medium / bold and their italics (Alegreya), mono.
static func font(key: String) -> Font:
	if _fonts.has(key):
		return _fonts[key]
	var f: Font
	match key:
		"display": f = load("res://fonts/almendra-latin-400-normal.woff")
		"display_bold": f = load("res://fonts/almendra-latin-700-normal.woff")
		"medium": f = load("res://fonts/alegreya-latin-500-normal.woff")
		"bold": f = load("res://fonts/alegreya-latin-700-normal.woff")
		"italic": f = load("res://fonts/alegreya-latin-400-italic.woff")
		"medium_italic": f = load("res://fonts/alegreya-latin-500-italic.woff")
		"bold_italic":
			# There is no bold italic file: slant the bold one.
			var v := FontVariation.new()
			v.base_font = font("bold")
			v.variation_transform = Transform2D(Vector2(1, 0.2), Vector2(0, 1), Vector2.ZERO)
			var vs := FontVariation.new()
			vs.base_font = soft_font(font("bold"))
			vs.variation_transform = v.variation_transform
			_soft[v] = vs
			f = v
		"mono":
			var s := SystemFont.new()
			s.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "DejaVu Sans Mono", "monospace"])
			s.font_weight = 600
			f = s
		_: f = load("res://fonts/alegreya-latin-400-normal.woff")
	if f is FontFile:
		# The interface is drawn at many scales (window size, UI zoom), and ordinary
		# glyph bitmaps, hinted and snapped to pixels, space their letters unevenly
		# once the canvas is scaled ("Cameraspeed", "m ark"). Distance-field glyphs
		# are placed exactly at any scale. Private copies leave the project's shared
		# font resources untouched.
		var own := (f as FontFile).duplicate() as FontFile
		own.multichannel_signed_distance_field = true
		own.msdf_size = 48
		own.msdf_pixel_range = 8
		# Soft shadows and glows are wide outlines, which a distance field cannot
		# reach: those are drawn with a plain bitmap twin of the same face.
		var soft := (f as FontFile).duplicate() as FontFile
		soft.hinting = TextServer.HINTING_NONE
		soft.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		_soft[own] = soft
		f = own
	_fonts[key] = f
	return f


## The bitmap twin of a font, for outlines (see font()).
static func soft_font(f: Font) -> Font:
	return _soft.get(f, f)


## The same font with extra space between letters (CSS letter-spacing, in pixels).
static func spaced(key: String, px: float) -> Font:
	var id := "%s+%d" % [key, int(round(px))]
	if _fonts.has(id):
		return _fonts[id]
	var v := FontVariation.new()
	v.base_font = font(key)
	v.spacing_glyph = int(round(px))
	var vs := FontVariation.new()
	vs.base_font = soft_font(font(key))
	vs.spacing_glyph = v.spacing_glyph
	_soft[v] = vs
	_fonts[id] = v
	return v


## Which font a run of text uses, given the base font and [b] / [i].
static func styled(base: String, bold: bool, italic: bool) -> String:
	if base == "mono":
		return base
	if base.begins_with("display"):
		return "display_bold" if (bold or base == "display_bold") else "display"
	var it := italic or base.ends_with("italic")
	var w := "bold" if (bold or base.begins_with("bold")) else ("medium" if base.begins_with("medium") else "body")
	if not it:
		return w
	return "italic" if w == "body" else w + "_italic"


# ------------------------------------------------------------------ boxes

static func flat(bg: Color, radius := 0.0, border := 0, border_color := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(int(round(radius)))
	s.set_border_width_all(border)
	s.border_color = border_color
	s.anti_aliasing = true
	s.corner_detail = 8
	return s


## Outline of a rectangle with rounded corners (clockwise from the top left).
static func rrect_points(rect: Rect2, r_tl: float, r_tr: float, r_br: float, r_bl: float, seg := 6) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var p := rect.position
	var e := rect.end
	var corners := [
		[Vector2(p.x + r_tl, p.y + r_tl), r_tl, PI],
		[Vector2(e.x - r_tr, p.y + r_tr), r_tr, PI * 1.5],
		[Vector2(e.x - r_br, e.y - r_br), r_br, 0.0],
		[Vector2(p.x + r_bl, e.y - r_bl), r_bl, PI * 0.5],
	]
	for c in corners:
		var r: float = c[1]
		if r <= 0.01:
			pts.append(c[0])
			continue
		for i in seg + 1:
			var a: float = c[2] + PI * 0.5 * i / seg
			var q: Vector2 = c[0] + Vector2(cos(a), sin(a)) * r
			# Where two corners meet (a pill) the same point would come twice.
			if pts.is_empty() or pts[-1].distance_squared_to(q) > 0.0001:
				pts.append(q)
	if pts.size() > 3 and pts[0].distance_squared_to(pts[-1]) <= 0.0001:
		pts.remove_at(pts.size() - 1)
	return pts


## A rounded rectangle filled with a top-to-bottom gradient (per-corner radii in `radii`:
## top left, top right, bottom right, bottom left).
static func grad_rrect(ci: RID, rect: Rect2, radii: Array, top: Color, bottom: Color) -> void:
	if rect.size.x <= 0.5 or rect.size.y <= 0.5:
		return
	var lim := minf(rect.size.x, rect.size.y) * 0.5
	var pts := rrect_points(rect, minf(radii[0], lim), minf(radii[1], lim), minf(radii[2], lim), minf(radii[3], lim))
	if pts.size() < 3:
		return
	var cols := PackedColorArray()
	cols.resize(pts.size())
	for i in pts.size():
		cols[i] = top.lerp(bottom, clampf((pts[i].y - rect.position.y) / rect.size.y, 0.0, 1.0))
	RenderingServer.canvas_item_add_polygon(ci, pts, cols)


## A box with a vertical gradient, a border, and the optional extras the design uses:
## a hard "ledge" under buttons, a soft shadow, a light inner line, focus rings.
class GradBox extends StyleBox:
	const K = preload("res://scripts/ui/kit.gd")
	var top := Color.WHITE
	var bottom := Color.WHITE
	var radius := 12.0
	var border := 2
	var border_bottom := -1  # a thicker bottom edge (key caps)
	var border_color := Color.BLACK
	var inner := Color(1, 1, 1, 0)  # 1px line just inside the border
	var ledge := 0.0
	var ledge_color := Color.BLACK
	var shadow := 0
	var shadow_color := Color(0, 0, 0, 0.25)
	var shadow_y := 0.0
	var ring := 0  # focus ring outside the border
	var ring_color := Color.WHITE
	var ring2 := 0  # a second ring outside the first (high contrast)
	var ring2_color := Color.WHITE

	func pad(l: float, t: float, r: float, b: float) -> GradBox:
		content_margin_left = l
		content_margin_top = t
		content_margin_right = r
		content_margin_bottom = b
		return self

	func _draw(ci: RID, rect: Rect2) -> void:
		var r := minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
		if shadow > 0:
			# (Centre on: StyleBoxFlat then also fills the middle of the shadow, so no
			# gap shows between the box and its offset shadow.)
			var s := K.flat(Color(0, 0, 0, 0), r)
			s.shadow_size = shadow
			s.shadow_color = shadow_color
			s.shadow_offset = Vector2(0, shadow_y + ledge)
			s.draw(ci, rect)
		if ring > 0:
			# Under the ledge, like the original's stacked box-shadows.
			var g := K.flat(Color(0, 0, 0, 0), r + ring, ring, ring_color)
			g.draw_center = false
			g.draw(ci, rect.grow(ring))
			if ring2 > 0:
				var g2 := K.flat(Color(0, 0, 0, 0), r + ring + ring2, ring2, ring2_color)
				g2.draw_center = false
				g2.draw(ci, rect.grow(ring + ring2))
		if ledge > 0.0:
			K.flat(ledge_color, r).draw(ci, Rect2(rect.position + Vector2(0, ledge), rect.size))
		if top == bottom:
			if top.a > 0.0:
				K.flat(top, r).draw(ci, rect)
		else:
			var inset := maxf(border - 1.0, 0.0)
			if border <= 0:
				K.flat(top.lerp(bottom, 0.5), r).draw(ci, rect)
				inset = 1.0
			var rr := maxf(r - inset, 0.0)
			K.grad_rrect(ci, rect.grow(-inset), [rr, rr, rr, rr], top, bottom)
		if border > 0:
			var b := K.flat(Color(0, 0, 0, 0), r, border, border_color)
			b.draw_center = false
			if border_bottom >= 0:
				b.border_width_bottom = border_bottom
			b.draw(ci, rect)
			if inner.a > 0.0:
				var n := K.flat(Color(0, 0, 0, 0), maxf(r - border, 0.0), 1, inner)
				n.draw_center = false
				n.draw(ci, rect.grow(-border))


static func grad_box(top: Color, bottom: Color, radius: float, border: int, border_color: Color) -> GradBox:
	var g := GradBox.new()
	g.top = top
	g.bottom = bottom
	g.radius = radius
	g.border = border
	g.border_color = border_color
	return g


## The parchment plate of the HUD (armour, quest, stamina).
static func plate_box() -> GradBox:
	var g: GradBox
	if contrast():
		g = grad_box(Color("fffaf0"), Color("fffaf0"), 12, 2, Color.BLACK)
	else:
		g = grad_box(Color(246 / 255.0, 234 / 255.0, 206 / 255.0, 0.96), Color(231 / 255.0, 213 / 255.0, 171 / 255.0, 0.96), 12, 2, PARCH_EDGE)
		g.inner = Color(1, 1, 1, 0.45)
	g.shadow = 14
	g.shadow_color = Color(24 / 255.0, 14 / 255.0, 6 / 255.0, 0.26)
	g.shadow_y = 6
	return g


## The big parchment panel of the menus.
static func panel_box() -> GradBox:
	var g: GradBox
	if contrast():
		g = grad_box(Color("fffaf0"), Color("fffaf0"), 18, 3, Color.BLACK)
	else:
		g = grad_box(PARCH, PARCH_2, 18, 3, PARCH_EDGE)
		g.inner = Color(1, 1, 1, 0.4)
	g.shadow = 34
	g.shadow_color = Color(0, 0, 0, 0.3)
	g.shadow_y = 18
	return g


## Main text colour on parchment (black in high contrast).
static func ink() -> Color:
	return Color.BLACK if contrast() else INK


# ------------------------------------------------------------------ shapes the fonts lack

static func glyph_w(fs: float) -> float:
	return fs * 0.82


## From this size up text is drawn with the bitmap twin: large letters space well at
## any scale, and their soft shadows then line up exactly.
const BIG_PX := 30.0


## The font a run of this size is really drawn with (see font() and BIG_PX).
static func face(f: Font, fs: float) -> Font:
	return soft_font(f) if fs >= BIG_PX else f


## Where each letter of a run starts, measured with the font the text is drawn in, so
## an outline drawn letter by letter with the bitmap twin sits exactly behind it.
static func _starts(f: Font, fs: int, run: String) -> PackedFloat32Array:
	var key := "%d|%d|%s" % [f.get_instance_id(), fs, run]
	if _starts_cache.has(key):
		return _starts_cache[key]
	if _starts_cache.size() > 1500:
		_starts_cache.clear()
	var out := PackedFloat32Array()
	out.resize(run.length())
	for i in run.length():
		# Up to and including this letter, less the letter itself: letter-spacing is
		# added between letters only, so a bare prefix would come up one gap short.
		out[i] = 0.0 if i == 0 else (f.get_string_size(run.substr(0, i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			- f.get_string_size(run[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	_starts_cache[key] = out
	return out


## Width of a string that may hold arrows, stars and ticks.
static func measure(s: String, f0: Font, fs: float) -> float:
	var f := face(f0, fs)
	var plain := true
	for i in s.length():
		if SPECIAL.contains(s[i]):
			plain = false
			break
	if plain:
		return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x
	var w := 0.0
	var run := ""
	for i in s.length():
		var ch := s[i]
		if SPECIAL.contains(ch):
			if run != "":
				w += f.get_string_size(run, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x
				run = ""
			w += glyph_w(fs)
		else:
			run += ch
	if run != "":
		w += f.get_string_size(run, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x
	return w


## Draws a string at a baseline position; arrows, stars and ticks become shapes.
## outline > 0 draws only an outline of that size (for shadows and glows).
static func draw_text(ci: CanvasItem, pos: Vector2, s: String, f0: Font, fs: float, col: Color, outline := 0) -> void:
	var f := face(f0, fs)
	var sf := soft_font(f0)
	var x := pos.x
	var run := ""
	for i in s.length() + 1:
		var ch := s[i] if i < s.length() else ""
		var special := ch != "" and SPECIAL.contains(ch)
		if (special or ch == "") and run != "":
			if outline > 0:
				if sf == f:
					ci.draw_string_outline(sf, Vector2(x, pos.y), run, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs), outline, col)
				else:
					var at := _starts(f, int(fs), run)
					for k in run.length():
						if run[k] != " ":
							ci.draw_string_outline(sf, Vector2(x + at[k], pos.y), run[k], HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs), outline, col)
			else:
				ci.draw_string(f, Vector2(x, pos.y), run, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs), col)
			x += f.get_string_size(run, HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs)).x
			run = ""
		if special:
			var c := Vector2(x + glyph_w(fs) * 0.5, pos.y - fs * 0.3)
			draw_glyph(ci, ch, c, fs, col, outline)
			x += glyph_w(fs)
		elif ch != "":
			run += ch


static func draw_glyph(ci: CanvasItem, ch: String, c: Vector2, fs: float, col: Color, outline := 0) -> void:
	var w := maxf(1.4, fs * 0.11) + outline
	match ch:
		"↑": draw_arrow(ci, c, Vector2(0, -1), fs * 0.62, col, w)
		"↓": draw_arrow(ci, c, Vector2(0, 1), fs * 0.62, col, w)
		"←": draw_arrow(ci, c, Vector2(-1, 0), fs * 0.62, col, w)
		"→": draw_arrow(ci, c, Vector2(1, 0), fs * 0.62, col, w)
		"★": draw_star(ci, c, fs * 0.42, col)
		"☆": draw_star(ci, c, fs * 0.42, col, true)
		"✓":
			var k := fs * 0.3
			ci.draw_polyline(PackedVector2Array([c + Vector2(-k, 0), c + Vector2(-k * 0.3, k * 0.7), c + Vector2(k, -k * 0.8)]), col, w * 1.3, true)


static func draw_arrow(ci: CanvasItem, c: Vector2, dir: Vector2, length: float, col: Color, width: float) -> void:
	var tip := c + dir * length * 0.5
	var tail := c - dir * length * 0.5
	var side := Vector2(-dir.y, dir.x)
	var h := length * 0.36
	ci.draw_line(tail, tip, col, width, true)
	ci.draw_polyline(PackedVector2Array([tip - dir * h + side * h, tip, tip - dir * h - side * h]), col, width, true)


static func star_points(c: Vector2, r: float, turn := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + turn + TAU * i / 10.0
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.4))
	return pts


static func draw_star(ci: CanvasItem, c: Vector2, r: float, col: Color, hollow := false, turn := 0.0) -> void:
	if r < 0.75:
		return
	var pts := star_points(c, r, turn)
	if not hollow:
		ci.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	ci.draw_polyline(pts, col, maxf(1.0, r * 0.12) if hollow else 1.0, true)


static func _fill(ci: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	ci.draw_colored_polygon(pts, col)
	var loop := pts.duplicate()
	loop.append(pts[0])
	ci.draw_polyline(loop, col, 1.0, true)


static func _cubic(pts: PackedVector2Array, a: Vector2, c1: Vector2, c2: Vector2, b: Vector2, n := 8) -> void:
	for i in range(1, n + 1):
		pts.append(a.bezier_interpolate(c1, c2, b, float(i) / n))


static func _arc(pts: PackedVector2Array, c: Vector2, r: float, a0: float, a1: float, n := 12) -> void:
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		pts.append(c + Vector2(cos(a), sin(a)) * r)


## The shield of an armour pip, in a 24x28 box scaled to `rect`.
static func shield_points(rect: Rect2) -> PackedVector2Array:
	var raw := PackedVector2Array([Vector2(12, 1.5), Vector2(22, 5), Vector2(22, 14)])
	_cubic(raw, Vector2(22, 14), Vector2(22, 20.2), Vector2(17.8, 24.3), Vector2(12, 26.5))
	_cubic(raw, Vector2(12, 26.5), Vector2(6.2, 24.3), Vector2(2, 20.2), Vector2(2, 14))
	raw.append(Vector2(2, 5))
	var out := PackedVector2Array()
	for p in raw:
		out.append(rect.position + Vector2(p.x / 24.0 * rect.size.x, p.y / 28.0 * rect.size.y))
	return out


static func draw_shield(ci: CanvasItem, rect: Rect2, fill: Color, stroke: Color, lost: bool) -> void:
	var pts := shield_points(rect)
	var loop := pts.duplicate()
	loop.append(pts[0])
	if not lost:
		ci.draw_colored_polygon(pts, fill)
		ci.draw_polyline(loop, stroke, 1.4, true)
		return
	# An empty pip: a dashed outline.
	var dash := 3.0
	var on := true
	var left := dash
	for i in loop.size() - 1:
		var a := loop[i]
		var b := loop[i + 1]
		var d := a.distance_to(b)
		var t := 0.0
		while t < d:
			var step := minf(left, d - t)
			if on:
				ci.draw_line(a.lerp(b, t / d), a.lerp(b, (t + step) / d), stroke, 1.4, true)
			t += step
			left -= step
			if left <= 0.001:
				on = not on
				left = dash


## A horseshoe, in a 24x24 box scaled to `rect`.
static func draw_horseshoe(ci: CanvasItem, rect: Rect2, col: Color) -> void:
	var raw := PackedVector2Array([Vector2(5, 21)])
	_arc(raw, Vector2(12, 12), 7, PI, TAU, 14)
	raw.append(Vector2(19, 21))
	raw.append(Vector2(15, 21))
	_arc(raw, Vector2(12, 12), 3, TAU, PI, 10)
	raw.append(Vector2(9, 21))
	var k := rect.size / 24.0
	var outer := PackedVector2Array()
	for p in raw:
		outer.append(rect.position + p * k)
	var tris := Geometry2D.triangulate_polygon(outer)
	if tris.is_empty():
		return
	for i in range(0, tris.size(), 3):
		ci.draw_colored_polygon(PackedVector2Array([outer[tris[i]], outer[tris[i + 1]], outer[tris[i + 2]]]), col)
	var loop := outer.duplicate()
	loop.append(outer[0])
	ci.draw_polyline(loop, col, 1.0, true)


## Sir Osric's helm, in a 32x32 box scaled to `rect`.
static func draw_helm(ci: CanvasItem, rect: Rect2, col: Color) -> void:
	var k := rect.size / 32.0
	var o := rect.position
	var dome := PackedVector2Array([o + Vector2(7, 30) * k])
	var arc := PackedVector2Array()
	_arc(arc, Vector2(16, 13), 9, PI, TAU, 14)
	for p in arc:
		dome.append(o + p * k)
	dome.append(o + Vector2(25, 30) * k)
	_fill(ci, dome, col)
	ci.draw_rect(Rect2(o + Vector2(9, 15) * k, Vector2(14, 3) * k), INK)
	var plume_raw := PackedVector2Array([Vector2(16, 4)])
	_cubic(plume_raw, Vector2(16, 4), Vector2(19, 0), Vector2(23, 1), Vector2(24, 4))
	_cubic(plume_raw, Vector2(24, 4), Vector2(21, 3), Vector2(19, 4), Vector2(16, 6))
	var plume := PackedVector2Array()
	for p in plume_raw:
		plume.append(o + p * k)
	_fill(ci, plume, Color("d8402f"))


## A small picture drawn in code: helm, horseshoe, star, shield.
class Icon extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var kind := "star"
	var color := Color.WHITE
	var stroke := Color.BLACK
	var lost := false
	## Fill of a round badge behind the picture (alpha 0 = none), its ring, and how
	## big the picture is inside it.
	var badge := Color(0, 0, 0, 0)
	var badge_ring := Color(0, 0, 0, 0)
	var inset := 0.0

	func _init(kind_ := "star", px := Vector2(18, 18), color_ := Color.WHITE) -> void:
		kind = kind_
		color = color_
		custom_minimum_size = px
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		if badge.a > 0.0:
			var r := minf(size.x, size.y) * 0.5
			draw_circle(size * 0.5, r, badge, true, -1.0, true)
			if badge_ring.a > 0.0:
				draw_circle(size * 0.5, r - 1.0, badge_ring, false, 2.0, true)
			rect = rect.grow(-inset)
		match kind:
			"star": K.draw_star(self, rect.get_center() + Vector2(0, rect.size.y * 0.04), rect.size.x * 0.5, color)
			"horseshoe": K.draw_horseshoe(self, rect, color)
			"helm": K.draw_helm(self, rect, color)
			"shield": K.draw_shield(self, rect, color, stroke, lost)


# ------------------------------------------------------------------ key caps

static func keycap_size(label: String, ctx: float) -> Vector2:
	var fs := ctx * 0.86
	var tw := measure(label, font("bold"), fs)
	return Vector2(ceil(maxf(fs * 1.7, tw + fs * 0.9) + 2.0), ceil(fs * 1.45 + 4.0))


## How far below the top of a key cap its text baseline sits.
static func keycap_baseline(ctx: float) -> float:
	var fs := ctx * 0.86
	var f := font("bold")
	var asc := f.get_ascent(int(fs))
	var desc := f.get_descent(int(fs))
	return 1.0 + fs * 0.08 + (fs * 1.25 - (asc + desc)) * 0.5 + asc


## Draws a key cap with its top left corner at `pos`. `ctx` is the size of the text
## around it (the cap's own letters are a little smaller, as in the original).
static func draw_keycap(ci: CanvasItem, pos: Vector2, label: String, ctx: float, alpha := 1.0) -> void:
	var sz := keycap_size(label, ctx)
	var fs := ctx * 0.86
	var rect := Rect2(pos.round(), sz)
	var rid := ci.get_canvas_item()
	var a := Color(1, 1, 1, alpha)
	grad_rrect(rid, rect.grow(-0.5), [5.5, 5.5, 5.5, 5.5], Color("fffaf0") * a, Color("e9dcc0") * a)
	var b := flat(CLEAR, 6, 1, EDGE * a)
	b.draw_center = false
	b.border_width_bottom = 3
	ci.draw_style_box(b, rect)
	var f := font("bold")
	var tw := measure(label, f, fs)
	draw_text(ci, Vector2(rect.position.x + (sz.x - tw) * 0.5, rect.position.y + keycap_baseline(ctx)), label, f, fs, INK * a)


## A key cap as a control of its own (for tables and lists).
class KeyCap extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var label := ""
	var ctx := 17.0
	## An empty slot: a dashed outline instead of a key.
	var empty := false

	func _init(label_ := "", ctx_ := 17.0) -> void:
		label = label_
		ctx = ctx_
		empty = label_ == ""
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = K.keycap_size("W" if empty else label, ctx)

	func _draw() -> void:
		if not empty:
			K.draw_keycap(self, Vector2.ZERO, label, ctx)
			return
		var b := K.flat(Color(1, 1, 1, 0.25), 6, 1, Color(K.EDGE, 0.55))
		draw_style_box(b, Rect2(Vector2.ZERO, size))
		draw_line(Vector2(size.x * 0.32, size.y * 0.5), Vector2(size.x * 0.68, size.y * 0.5), Color(K.EDGE, 0.7), 1.5, true)


# ------------------------------------------------------------------ text

## Wrapped text with a little markup, drawn by hand so that line height, key caps
## and the typewriter behave exactly as the design wants:
##   [b]..[/b]  [i]..[/i]  [kbd]W[/kbd]  [color=#rrggbb]..[/color]  [lb] [rb]  and \n.
## wrap_w > 0: wraps at that width and reports the size it really needs (shrink to fit).
## wrap_w = 0: wraps at the width its container gives it.
class Rich extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var text := ""
	var size_px := 17.0
	var color := Color.BLACK
	var base := "body"
	## Used for plain runs instead of the base font (letter-spaced headings).
	var font_override: Font = null
	## Colour of [b] runs (null: the same as the rest).
	var bold_color = null
	var align := 0  # 0 left, 1 centre, 2 right
	var wrap_w := 100000.0
	var line_h := 1.3
	## Typewriter: how many characters of the plain text show (-1 = all).
	var visible_chars := -1
	## A hard copy of the text behind it (CSS text-shadow without blur).
	var shadow_color := Color(0, 0, 0, 0)
	var shadow_off := Vector2(0, 1)
	## Soft edges behind the text: [[outline size, Color, offset], ...] drawn in order
	## (see Kit.soft_shadow).
	var glows: Array = []
	var _atoms: Array = []
	var _lines: Array = []
	var _min := Vector2.ZERO
	var _laid_w := -1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_text(s: String) -> void:
		if s == text and not _atoms.is_empty():
			return
		text = s
		refresh()

	## Call after changing anything that affects layout.
	func refresh() -> void:
		_parse()
		_layout()
		update_minimum_size()
		queue_redraw()

	func set_visible_chars(n: int) -> void:
		if n != visible_chars:
			visible_chars = n
			queue_redraw()

	func _get_minimum_size() -> Vector2:
		return _min

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and wrap_w <= 0.0 and absf(size.x - _laid_w) > 0.5:
			var before := _min
			_layout()
			if _min != before:
				update_minimum_size()
			queue_redraw()

	func _font_for(bold: bool, italic: bool) -> Font:
		if font_override != null and not bold and not italic:
			return font_override
		return K.font(K.styled(base, bold, italic))

	func _parse() -> void:
		_atoms = []
		var bold := false
		var italic := false
		var cols: Array = []
		var buf := ""
		var buf_start := 0
		var plain := 0  # index into the text as the player reads it
		var atom = null
		var space := false
		var i := 0
		var n := text.length()
		while i <= n:
			var ch := text[i] if i < n else ""
			var tag := ""
			var kbd := ""
			var literal := ""
			if ch == "[":
				var close := text.find("]", i)
				if close > i:
					var t := text.substr(i, close - i + 1)
					if t in ["[b]", "[/b]", "[i]", "[/i]", "[/color]"] or t.begins_with("[color="):
						tag = t
					elif t == "[lb]":
						literal = "["
						tag = t
					elif t == "[rb]":
						literal = "]"
						tag = t
					elif t == "[kbd]":
						var end := text.find("[/kbd]", close)
						if end > close:
							kbd = text.substr(close + 1, end - close - 1).replace("[lb]", "[").replace("[rb]", "]")
							tag = text.substr(i, end + 6 - i)
			if literal != "":
				if buf == "":
					buf_start = plain
				buf += literal
				plain += 1
				i += tag.length()
				continue
			var breaks := ch == "" or ch == " " or ch == "\n" or tag != ""
			if breaks and buf != "":
				if atom == null:
					atom = {"pieces": [], "w": 0.0, "br": false, "space": space, "kbd": false}
					_atoms.append(atom)
				var f := _font_for(bold, italic)
				var c: Color = cols[-1] if cols.size() > 0 else ((bold_color as Color) if (bold and bold_color != null) else color)
				var w := K.measure(buf, f, size_px)
				atom.pieces.append({"k": "w", "s": buf, "f": f, "c": c, "w": w, "i": buf_start})
				atom.w += w
				buf = ""
			if ch == "":
				break
			if kbd != "":
				if atom == null:
					atom = {"pieces": [], "w": 0.0, "br": false, "space": space, "kbd": false}
					_atoms.append(atom)
				var kw := K.keycap_size(kbd, size_px).x
				atom.pieces.append({"k": "kbd", "s": kbd, "w": kw, "i": plain})
				atom.w += kw
				atom.kbd = true
				plain += kbd.length()
				i += tag.length()
				continue
			if tag != "":
				match tag:
					"[b]": bold = true
					"[/b]": bold = false
					"[i]": italic = true
					"[/i]": italic = false
					"[/color]":
						if cols.size() > 0:
							cols.pop_back()
					_: cols.append(Color.from_string(tag.substr(7, tag.length() - 8), color))
				i += tag.length()
				continue
			if ch == " ":
				atom = null
				space = true
				plain += 1
			elif ch == "\n":
				atom = null
				space = false
				_atoms.append({"pieces": [], "w": 0.0, "br": true, "space": false, "kbd": false})
				plain += 1
			else:
				if buf == "":
					buf_start = plain
				buf += ch
				plain += 1
			i += 1

	func _layout() -> void:
		# Before a container has given it a width, assume one long line.
		var max_w := wrap_w if wrap_w > 0.0 else (size.x if size.x > 1.0 else 100000.0)
		_laid_w = size.x
		var f := _font_for(false, false)
		var fs := int(size_px)
		# Measured between two letters, so letter-spaced fonts get their wider gaps.
		# ...but never less than the bare space: a browser does not kern across a word
		# gap, and with kerning the display face closes up ("NewGame").
		var space_w := maxf(K.measure("n n", f, fs) - K.measure("nn", f, fs), K.measure(" ", f, fs))
		var asc := f.get_ascent(fs)
		var desc := f.get_descent(fs)
		var cap_h := K.keycap_size("W", size_px).y
		_lines = []
		var cur := {"items": [], "w": 0.0, "kbd": false}
		var rows: Array = [cur]
		for atom in _atoms:
			if atom.br:
				cur = {"items": [], "w": 0.0, "kbd": false}
				rows.append(cur)
				continue
			var sp: float = space_w if (cur.items.size() > 0 and atom.space) else 0.0
			if cur.items.size() > 0 and cur.w + sp + atom.w > max_w + 0.5:
				cur = {"items": [], "w": 0.0, "kbd": false}
				rows.append(cur)
				sp = 0.0
			cur.items.append([atom, cur.w + sp])
			cur.w += sp + atom.w
			if atom.kbd:
				cur.kbd = true
		var y := 0.0
		var widest := 0.0
		for row in rows:
			var h := size_px * line_h
			if row.kbd:
				h = maxf(h, cap_h + 2.0)
			row["y"] = y
			row["h"] = h
			row["base"] = y + (h - (asc + desc)) * 0.5 + asc
			y += h
			widest = maxf(widest, row.w)
			_lines.append(row)
		_min = Vector2(ceil(widest) if wrap_w > 0.0 else 0.0, ceil(y))

	func _draw() -> void:
		var passes := []
		for g in glows.size():
			passes.append(-1 - g)
		if shadow_color.a > 0.0:
			passes.append(1)
		passes.append(2)
		for pass_ in passes:
			for row in _lines:
				var ox := 0.0
				if align == 1:
					ox = (size.x - row.w) * 0.5
				elif align == 2:
					ox = size.x - row.w
				ox = round(ox)
				for item in row.items:
					var x: float = ox + item[1]
					for p in item[0].pieces:
						if visible_chars >= 0 and p.i >= visible_chars:
							x += p.w
							continue
						if p.k == "kbd":
							if pass_ == 2:
								K.draw_keycap(self, Vector2(x, row.base - K.keycap_baseline(size_px)), p.s, size_px)
						else:
							var s: String = p.s
							if visible_chars >= 0 and p.i + s.length() > visible_chars:
								s = s.substr(0, visible_chars - p.i)
							var at := Vector2(x, row.base)
							if pass_ < 0:
								var g: Array = glows[-1 - pass_]
								K.draw_text(self, at + g[2], s, p.f, size_px, g[1], g[0])
							elif pass_ == 1:
								K.draw_text(self, at + shadow_off, s, p.f, size_px, shadow_color)
							else:
								K.draw_text(self, at, s, p.f, size_px, p.c)
						x += p.w


## Builds a Rich text. Options: font, align, wrap (0 = fill the container's width),
## lh, bold_color, shadow, shadow_off, glows, font_override.
static func text(s: String, px: float, col: Color, o := {}) -> Rich:
	var r := Rich.new()
	r.size_px = px
	r.color = col
	r.base = o.get("font", "body")
	r.align = o.get("align", 0)
	r.wrap_w = o.get("wrap", 100000.0)
	r.line_h = o.get("lh", 1.3)
	r.bold_color = o.get("bold_color", null)
	r.font_override = o.get("font_override", null)
	r.shadow_color = o.get("shadow", Color(0, 0, 0, 0))
	r.shadow_off = o.get("shadow_off", Vector2(0, 1))
	r.glows = o.get("glows", [])
	if r.wrap_w <= 0.0:
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.set_text(s)
	return r


## A soft dark edge for light text over the world: stacked faint outlines stand in for
## the blur of a CSS text-shadow. `strength` scales the darkness, `size` the reach.
static func soft_shadow(strength := 1.0, size := 1.0, offset := Vector2(0, 2)) -> Array:
	return [
		[int(ceil(9.0 * size)), Color(0, 0, 0, 0.07 * strength), offset],
		[int(ceil(5.0 * size)), Color(0, 0, 0, 0.14 * strength), offset],
		[int(ceil(2.0 * size)), Color(0, 0, 0, 0.3 * strength), offset * 0.5],
	]


## Makes player-facing text safe to put inside markup.
static func escape_bb(s: String) -> String:
	return s.replace("[", "[lb]")


# ------------------------------------------------------------------ bars

## A meter: track, gradient fill that glides to its value, optional tick marks.
class Bar extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var value := 0.5  # what is drawn, 0..1
	var top := Color.WHITE
	var bottom := Color.WHITE
	var ticks: Array = []
	var _tween: Tween

	func _init(min_w := 150.0, h := 13.0) -> void:
		custom_minimum_size = Vector2(min_w, h)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_colors(top_: Color, bottom_: Color) -> void:
		if top_ != top or bottom_ != bottom:
			top = top_
			bottom = bottom_
			queue_redraw()

	## Moves the fill to `v` (0..1) over `seconds`.
	func glide(v: float, seconds: float, ease_out := true) -> void:
		v = clampf(v, 0.0, 1.0)
		if _tween != null:
			_tween.kill()
		if seconds <= 0.0 or K.calm() or not is_inside_tree():
			_set_value(v)
			return
		_tween = create_tween()
		_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tween.set_trans(Tween.TRANS_CUBIC if ease_out else Tween.TRANS_LINEAR).set_ease(Tween.EASE_OUT)
		_tween.tween_method(_set_value, value, v, seconds)

	func _set_value(v: float) -> void:
		value = v
		queue_redraw()

	func _draw() -> void:
		var hc := K.contrast()
		var rect := Rect2(Vector2.ZERO, size)
		var r := size.y * 0.5
		draw_style_box(K.flat(Color.WHITE if hc else K.TRACK, r), rect)
		var b := 2.0 if hc else 1.0
		var w := (size.x - b * 2.0) * value
		if w > 0.5:
			var rr := r - b
			var right := rr if value > 0.985 else 0.0
			K.grad_rrect(get_canvas_item(), Rect2(b, b, w, size.y - b * 2.0), [rr, right, right, rr], top, bottom)
		for t in ticks:
			draw_rect(Rect2(round(size.x * float(t)), 0, 2, size.y), Color(43 / 255.0, 29 / 255.0, 18 / 255.0, 0.45))
		var edge := K.flat(K.CLEAR, r, int(b), Color.BLACK if hc else K.EDGE)
		edge.draw_center = false
		draw_style_box(edge, rect)


# ------------------------------------------------------------------ buttons

## A menu button. Hovering or focusing it is the same thing (as in the original);
## it slides a little and gains a gold ring so the focus is never in doubt.
##   kind: "list" (full width, left aligned), "row" (side by side, centred),
##         "tab" (pill), "bind" (a key-binding cell: fill `content` yourself).
class Btn extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	signal pressed
	var id := ""
	var row := ""
	var kind := "list"
	var primary := false
	var active := false
	## Navigation data the menus use (grid position and such).
	var data := {}
	var face: PanelContainer
	var content: BoxContainer
	var title: Rich
	var small: Rich
	var _down := false
	var _tween: Tween

	func _init(label := "", o := {}) -> void:
		kind = o.get("kind", "list")
		primary = o.get("primary", false)
		active = o.get("active", false)
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		face = PanelContainer.new()
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(face)
		if kind == "bind":
			content = HBoxContainer.new()
			content.add_theme_constant_override("separation", 10)
		else:
			content = VBoxContainer.new()
			content.add_theme_constant_override("separation", 1)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face.add_child(content)
		var centred := kind == "row" or kind == "tab"
		if label != "":
			var px := 18.0 if kind == "tab" else 23.0
			title = K.text(label, px, K.INK, {"font": "display_bold", "lh": 1.1})
			title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if centred else Control.SIZE_SHRINK_BEGIN
			content.add_child(title)
		if o.get("sub", "") != "":
			small = K.text(o.sub, 15, K.INK_SOFT, {"font": "italic", "lh": 1.2})
			small.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if centred else Control.SIZE_SHRINK_BEGIN
			content.add_child(small)
		if kind == "row":
			custom_minimum_size.x = 190
		focus_entered.connect(_on_focus)
		focus_exited.connect(restyle)
		mouse_entered.connect(_on_hover)
		mouse_exited.connect(_on_leave)
		face.minimum_size_changed.connect(update_minimum_size)
		restyle()

	func _get_minimum_size() -> Vector2:
		return face.get_combined_minimum_size() if face != null else Vector2.ZERO

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and face != null:
			face.size = size

	func _on_hover() -> void:
		if not has_focus():
			grab_focus()

	func _on_leave() -> void:
		if _down:
			_down = false
			restyle()

	func _on_focus() -> void:
		Audio.ui_move()
		restyle()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_down = true
				restyle()
			elif _down:
				_down = false
				restyle()
				if Rect2(Vector2.ZERO, size).has_point(event.position):
					accept_event()
					pressed.emit()
			accept_event()
		elif event.is_action_pressed("ui_accept"):
			accept_event()
			pressed.emit()

	## Rebuilds the look for the current state (focus, pressed, selected, contrast).
	func restyle() -> void:
		var f := has_focus()
		var hc := K.contrast()
		var g := K.GradBox.new()
		var fg := K.INK
		var sub := K.INK_SOFT
		match kind:
			"tab":
				g.radius = 999
				g.border_color = K.GOLD if active else K.PARCH_EDGE
				g.top = K.BURGUNDY if active else Color(1, 1, 1, 0.35)
				g.pad(18, 9, 18, 10)
				if active:
					fg = K.CREAM
			"bind":
				g.radius = 11
				g.border_color = K.PARCH_EDGE
				g.top = K.BURGUNDY if active else Color(1, 1, 1, 0.35)
				g.pad(12, 6, 10, 7)
			_:
				g.radius = 11
				g.ledge = 3
				g.shadow = 8
				g.shadow_y = 5
				g.pad(22, 13, 22, 14)
				if primary:
					g.top = Color("a93b46")
					g.bottom = K.BURGUNDY
					g.border_color = K.GOLD
					g.ledge_color = K.BURGUNDY_DARK
					g.shadow_color = Color(0, 0, 0, 0.2)
					fg = K.CREAM
					sub = Color("f3d9b0")
				else:
					g.top = Color("f6ead0")
					g.bottom = Color("e3cfa1")
					g.border_color = K.PARCH_EDGE
					g.ledge_color = Color("9c8150")
					g.shadow_color = Color(0, 0, 0, 0.17)
				if f:
					g.shadow = 10
					g.shadow_y = 7
					g.shadow_color = Color(0, 0, 0, 0.22)
		if g.bottom == Color.WHITE:
			g.bottom = g.top
		if hc:
			g.border_color = Color.BLACK
			if kind == "list" or kind == "row":
				g.top = Color("5a141c") if primary else Color("fffaf0")
				g.bottom = g.top
				fg = Color.WHITE if primary else Color.BLACK
				sub = Color.WHITE if primary else Color.BLACK
			elif not active:
				fg = Color.BLACK
		if f:
			g.ring = 4 if (kind == "list" or kind == "row") else 3
			g.ring_color = K.GOLD_BRIGHT
			if hc:
				g.ring = 4
				g.ring_color = Color.BLACK
				g.ring2 = 3
				g.ring2_color = K.GOLD_BRIGHT
		face.add_theme_stylebox_override("panel", g)
		if title != null and title.color != fg:
			title.color = fg
			title.refresh()
		if small != null and small.color != sub:
			small.color = sub
			small.refresh()
		# The little slide that says "this one".
		var to := Vector2.ZERO
		if kind == "list" and f:
			to = Vector2(8, 2 if _down else 0)
		elif kind == "row" and f:
			to = Vector2(0, 0 if _down else -2)
		if _tween != null:
			_tween.kill()
		if K.calm() or not is_inside_tree():
			face.position = to
		elif face.position != to:
			_tween = create_tween()
			_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_tween.tween_property(face, "position", to, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


# ------------------------------------------------------------------ settings widgets

## An on/off switch (drawn; the row it sits in handles the input).
class Switch extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var on := false
	var _t := 0.0
	var _tween: Tween

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(50 + 9 + 34, 26)

	func set_on(v: bool, animate := true) -> void:
		on = v
		var to := 1.0 if v else 0.0
		if _tween != null:
			_tween.kill()
		if not animate or K.calm() or not is_inside_tree():
			_t = to
			queue_redraw()
			return
		_tween = create_tween()
		_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tween.tween_method(_set_t, _t, to, 0.15)

	func _set_t(v: float) -> void:
		_t = v
		queue_redraw()

	func _draw() -> void:
		var y := (size.y - 26.0) * 0.5
		var bg := Color("b7a47a").lerp(K.GREEN, _t)
		var edge := K.EDGE.lerp(Color("3a5c36"), _t)
		if K.contrast():
			edge = Color.BLACK
		draw_style_box(K.flat(bg, 13, 2, edge), Rect2(0, y, 50, 26))
		var c := Vector2(13.0 + 24.0 * _t, y + 13.0)
		draw_circle(c + Vector2(0, 1), 9.5, Color(0, 0, 0, 0.22), true, -1.0, true)
		draw_circle(c, 9.0, Color("fff8e6"), true, -1.0, true)
		var f := K.font("bold")
		var asc := f.get_ascent(17)
		var desc := f.get_descent(17)
		draw_string(f, Vector2(59, y + (26.0 - (asc + desc)) * 0.5 + asc), "On" if on else "Off", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, K.ink())


## A row of joined choices, one of them picked.
class Segments extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var labels: Array = []
	var index := 0
	var _edges: Array = []  # x where each segment starts, plus the end

	func _init(labels_: Array) -> void:
		labels = labels_
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var x := 2.0
		_edges = [x]
		for l in labels:
			var w := maxf(K.font("body").get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x,
				K.font("bold").get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
			x += ceil(w) + 30.0
			_edges.append(x)
		custom_minimum_size = Vector2(x + 2.0, 37)

	func set_index(i: int) -> void:
		index = i
		queue_redraw()

	## Which choice is under a point (in this control's space), or -1.
	func pick(p: Vector2) -> int:
		if p.y < 0 or p.y > size.y:
			return -1
		for i in labels.size():
			if p.x >= _edges[i] and p.x < _edges[i + 1]:
				return i
		return -1

	func _draw() -> void:
		var rect := Rect2(0, (size.y - 37.0) * 0.5, _edges[-1] + 2.0, 37)
		var edge := Color.BLACK if K.contrast() else K.EDGE
		draw_style_box(K.flat(Color(1, 1, 1, 0.4), 9), rect)
		var n := labels.size()
		for i in n:
			var x0: float = _edges[i]
			var x1: float = _edges[i + 1]
			var picked := i == index
			if picked:
				var l := 7.0 if i == 0 else 0.0
				var r := 7.0 if i == n - 1 else 0.0
				K.grad_rrect(get_canvas_item(), Rect2(x0 - (1.0 if i == 0 else 0.0), rect.position.y + 1.0, x1 - x0 + (1.0 if i == 0 else 0.0) + (1.0 if i == n - 1 else 0.0), rect.size.y - 2.0), [l, r, r, l], K.BURGUNDY, K.BURGUNDY)
			if i > 0:
				draw_rect(Rect2(x0 - 0.5, rect.position.y + 2.0, 1, rect.size.y - 4.0), edge)
			var f := K.font("bold" if picked else "body")
			var w := f.get_string_size(labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			var asc := f.get_ascent(17)
			var desc := f.get_descent(17)
			draw_string(f, Vector2(round(x0 + (x1 - x0 - w) * 0.5), rect.position.y + (rect.size.y - (asc + desc)) * 0.5 + asc - 0.5), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, K.CREAM if picked else K.ink())
		var b := K.flat(K.CLEAR, 9, 2, edge)
		b.draw_center = false
		draw_style_box(b, rect)


## A slider with its value written beside it.
class SliderBar extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	const TRACK_W := 210.0
	var t := 0.5  # 0..1 along the track
	var value_text := ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(TRACK_W + 12 + 58, 26)

	func set_t(v: float, txt: String) -> void:
		t = clampf(v, 0.0, 1.0)
		value_text = txt
		queue_redraw()

	## Where along the track (0..1) a point is, or -1 if it is not on the track at all.
	func pick(p: Vector2, dragging := false) -> float:
		if not dragging and (p.x < -12 or p.x > TRACK_W + 12 or p.y < -8 or p.y > size.y + 8):
			return -1.0
		return clampf(p.x / TRACK_W, 0.0, 1.0)

	func _draw() -> void:
		var cy := size.y * 0.5
		var edge := Color.BLACK if K.contrast() else K.EDGE
		draw_style_box(K.flat(K.TRACK, 5), Rect2(0, cy - 5, TRACK_W, 10))
		var x := 11.0 + (TRACK_W - 22.0) * t
		K.grad_rrect(get_canvas_item(), Rect2(1, cy - 4, x, 8), [4, 0, 0, 4], K.BURGUNDY, K.BURGUNDY)
		var b := K.flat(K.CLEAR, 5, 1, edge)
		b.draw_center = false
		draw_style_box(b, Rect2(0, cy - 5, TRACK_W, 10))
		draw_circle(Vector2(x, cy), 11.0, K.INK, true, -1.0, true)
		draw_circle(Vector2(x, cy), 8.0, K.GOLD, true, -1.0, true)
		var f := K.font("bold")
		var w := f.get_string_size(value_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var asc := f.get_ascent(17)
		var desc := f.get_descent(17)
		draw_string(f, Vector2(size.x - w, cy - (asc + desc) * 0.5 + asc), value_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, K.ink())


## One line of the settings list: a label and a control. The row holds the focus;
## left/right change the value, Enter flips or cycles it, and the mouse works on the
## control itself.
class Row extends PanelContainer:
	const K = preload("res://scripts/ui/kit.gd")
	## Called with -1 / +1 (left / right) or 0 (Enter).
	var adjust := Callable()
	## Called with 0..1 when the slider is dragged, or the index of a clicked choice.
	var pick := Callable()
	var id := ""
	var row := ""
	var data := {}
	var widget: Control
	var label: Rich
	var _drag := false

	func _init(text_: String, widget_: Control) -> void:
		widget = widget_
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var box := HBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 18)
		add_child(box)
		label = K.text(text_, 19, K.ink(), {"font": "medium", "lh": 1.25})
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(label)
		widget.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(widget)
		focus_entered.connect(_on_focus)
		focus_exited.connect(restyle)
		mouse_entered.connect(_on_hover)
		restyle()

	func _on_hover() -> void:
		if not has_focus():
			grab_focus()

	func _on_focus() -> void:
		Audio.ui_move()
		restyle()

	func restyle() -> void:
		var f := has_focus()
		var hc := K.contrast()
		var g := K.GradBox.new()
		g.radius = 10
		g.border = 2
		g.top = Color(1, 1, 1, 0.7 if f else 0.32)
		g.bottom = g.top
		g.border_color = (Color.BLACK if hc else K.BURGUNDY) if f else Color(0, 0, 0, 0)
		if f:
			g.ring = 3
			g.ring_color = Color(226 / 255.0, 184 / 255.0, 74 / 255.0, 0.7)
			if hc:
				g.ring = 4
				g.ring_color = Color.BLACK
				g.ring2 = 3
				g.ring2_color = K.GOLD_BRIGHT
		g.pad(16, 11, 16, 11)
		add_theme_stylebox_override("panel", g)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			if not event.pressed:
				_drag = false
				return
			var p: Vector2 = event.position - widget.position - widget.get_parent().position
			if widget is K.SliderBar:
				var v: float = widget.pick(p)
				if v >= 0.0:
					_drag = true
					pick.call(v)
			elif widget is K.Segments:
				var i: int = widget.pick(p)
				if i >= 0:
					pick.call(i)
			else:
				adjust.call(0)
		elif event is InputEventMouseMotion and _drag:
			accept_event()
			pick.call(widget.pick(event.position - widget.position - widget.get_parent().position, true))
		elif event.is_action_pressed("ui_left", true):
			accept_event()
			adjust.call(-1)
		elif event.is_action_pressed("ui_right", true):
			accept_event()
			adjust.call(1)
		elif event.is_action_pressed("ui_accept"):
			accept_event()
			adjust.call(0)


# ------------------------------------------------------------------ backdrops

## Full-screen blur-and-dim of whatever is behind the menus.
static func blur_backdrop() -> ColorRect:
	if _blur_shader == null:
		_blur_shader = Shader.new()
		_blur_shader.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.086, 0.055, 0.031, 0.62);
uniform float spread = 2.6;
void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE * spread;
	vec3 c = textureLod(screen_tex, SCREEN_UV, 1.0).rgb * 0.16;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(1.0, 0.0), 1.0).rgb * 0.12;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(-1.0, 0.0), 1.0).rgb * 0.12;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(0.0, 1.0), 1.0).rgb * 0.12;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(0.0, -1.0), 1.0).rgb * 0.12;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(1.6, 1.6), 1.5).rgb * 0.09;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(-1.6, 1.6), 1.5).rgb * 0.09;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(1.6, -1.6), 1.5).rgb * 0.09;
	c += textureLod(screen_tex, SCREEN_UV + px * vec2(-1.6, -1.6), 1.5).rgb * 0.09;
	COLOR = vec4(mix(c, tint.rgb, tint.a), 1.0);
}
"""
	var r := ColorRect.new()
	var m := ShaderMaterial.new()
	m.shader = _blur_shader
	r.material = m
	r.color = Color(22 / 255.0, 14 / 255.0, 8 / 255.0, 0.62)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	return r


## A stretched gradient picture. `stops` is [[offset, Color], ...]; radial = from the
## centre out to the corners, otherwise left to right.
static func gradient_rect(stops: Array, radial := false) -> TextureRect:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for s in stops:
		offs.append(s[0])
		cols.append(s[1])
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256 if radial else 4
	if radial:
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5 + 0.5 * sqrt(2.0), 0.5)
	var r := TextureRect.new()
	r.texture = t
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	return r


# ------------------------------------------------------------------ theme and scale

## Default font and the scroll bar look, for everything under a menu or the HUD.
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font("body")
	t.default_font_size = 17
	var track := flat(Color(43 / 255.0, 29 / 255.0, 18 / 255.0, 0.1), 4)
	track.content_margin_left = 4
	track.content_margin_right = 4
	t.set_stylebox("scroll", "VScrollBar", track)
	t.set_stylebox("scroll_focus", "VScrollBar", track)
	t.set_stylebox("grabber", "VScrollBar", flat(PARCH_EDGE, 4))
	t.set_stylebox("grabber_highlight", "VScrollBar", flat(BURGUNDY, 4))
	t.set_stylebox("grabber_pressed", "VScrollBar", flat(BURGUNDY_DARK, 4))
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox("focus", "ScrollContainer", StyleBoxEmpty.new())
	_theme = t
	return t


## The interface is laid out for a canvas 900 units tall. In a small window that would
## make text tiny, so there everything is drawn a little larger (up to 1.2x), the way
## the original kept its text size when the window shrank.
static func ui_zoom(vp: Viewport) -> float:
	var vis := vp.get_visible_rect().size
	var win := Vector2(vp.get_window().size) if vp.get_window() != null else vis
	if vis.y <= 0.0 or win.y <= 0.0:
		return 1.0
	return clampf(0.8 / (win.y / vis.y), 1.0, 1.2)


## Makes `root` cover the whole canvas at the interface zoom. Returns its size.
static func fit_root(root: Control, vp: Viewport) -> Vector2:
	var z := ui_zoom(vp)
	var vis := vp.get_visible_rect().size
	root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.position = Vector2.ZERO
	root.scale = Vector2(z, z)
	root.size = vis / z
	return root.size
