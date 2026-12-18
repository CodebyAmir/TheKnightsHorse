# The plants and stones of the open world, sculpted: every tree, bush, rock and plant the
# squire can gather from, the scenery (ferns, flowers, reeds, big leaves, boulders), the
# stumps left behind, and the grass tuft. The look follows the characters (smooth
# rounded shapes, colour painted into the corners, soft baked shadow), so the world and
# the people in it belong together.
#
# Run tools/build_nature.gd after changing anything here: the game loads the baked
# meshes from res://models/env/<name>.res (and only builds one itself, slowly, if its
# file is missing).
#
# A model is an ArrayMesh with up to two surfaces:
#   "solid"   closed shapes (trunks, crowns, rocks), drawn one-sided
#   "blades"  thin things (grass, reeds, fern fronds, leaves, petals), drawn two-sided
# Each corner carries:
#   COLOR.rgb  painted colour (sRGB)    COLOR.a  baked ambient shadow (1 = open)
#   UV.x       how far the wind moves it (0 at the root .. 1 at the tips)
#   UV.y       kind, read by shaders/nature.gdshaderinc:
#              0 bark, 1 leaves, 2 rock, 3 moss, 4 fruit and berries, 5 glow,
#              6 blades, 7 cut wood, 8 petals, 9 wet (clay)
# The model's origin is the foot of it, on the ground; y up; metres.
extends RefCounted

const S = preload("res://scripts/gfx/sculpt.gd")

const DIR := "res://models/env/"

const K_BARK := 0.0
const K_LEAF := 1.0
const K_ROCK := 2.0
const K_MOSS := 3.0
const K_FRUIT := 4.0
const K_GLOW := 5.0
const K_BLADE := 6.0
const K_WOOD := 7.0
const K_PETAL := 8.0
const K_WET := 9.0

## Every model by name: the resource kinds with their variants (nodes.gd VARIANTS), the
## picked-bare and stump versions, and the grass tuft.
static func names() -> Array:
	var out: Array = []
	for k: String in VARIANT_COUNT:
		for v in int(VARIANT_COUNT[k]):
			out.append("%s_%d" % [k, v])
	for k in ["bush_berry_bare_0", "bush_berry_bare_1", "fruit_tree_bare_0", "fruit_tree_bare_1",
			"stump_oak", "stump_birch", "stump_pine", "stump_dead", "stump_giant", "stump_fruit", "grass_tuft"]:
		out.append(k)
	return out

const VARIANT_COUNT := {
	"tree_oak": 3, "tree_birch": 3, "tree_pine": 3, "tree_dead": 2, "tree_giant": 2, "fruit_tree": 2,
	"bush_berry": 2, "plant_fiber": 2, "herb": 2, "mushroom": 2, "sticks": 2,
	"rock_stone": 3, "rock_flint": 2, "rock_iron": 2, "rock_coal": 2, "clay": 1,
	"deco_fern": 2, "deco_flowers": 3, "deco_reeds": 2, "deco_leafplant": 2, "deco_bush": 2, "deco_boulder": 3,
}

## Which stump each tree leaves.
const STUMP_OF := {
	"tree_oak": "stump_oak", "tree_birch": "stump_birch", "tree_pine": "stump_pine", "tree_dead": "stump_dead",
	"tree_giant": "stump_giant", "fruit_tree": "stump_fruit",
}


static func path_of(name: String) -> String:
	return DIR + name + ".res"


## The baked mesh, or (slowly) a freshly built one when the file is missing.
static func mesh(name: String) -> Mesh:
	var p := path_of(name)
	if ResourceLoader.exists(p):
		var m = load(p)
		if m is Mesh:
			return m
	push_warning("nature model %s is not baked; building it now (run tools/build_nature.gd)" % name)
	return build(name, 0.6)


static func build(name: String, quality := 1.0) -> ArrayMesh:
	var m := Model.new()
	var q := quality
	var base := name
	var v := 0
	var cut := name.rfind("_")
	if cut > 0 and name.substr(cut + 1).is_valid_int():
		base = name.substr(0, cut)
		v = int(name.substr(cut + 1))
	match base:
		"tree_oak": _oak(m, v, q, false)
		"tree_birch": _birch(m, v, q)
		"tree_pine": _pine(m, v, q)
		"tree_dead": _dead(m, v, q)
		"tree_giant": _giant(m, v, q)
		"fruit_tree": _fruit_tree(m, v, q, true)
		"fruit_tree_bare": _fruit_tree(m, v, q, false)
		"bush_berry": _bush(m, v, q, true, false)
		"bush_berry_bare": _bush(m, v, q, false, false)
		"deco_bush": _bush(m, v, q, false, true)
		"plant_fiber": _fiber(m, v)
		"herb": _herb(m, v)
		"mushroom": _mushroom(m, v, q)
		"sticks": _sticks(m, v, q)
		"rock_stone": _rock(m, "stone", v, q, 1.0)
		"rock_flint": _rock(m, "flint", v, q, 0.8)
		"rock_iron": _rock(m, "iron", v, q, 1.05)
		"rock_coal": _rock(m, "coal", v, q, 1.0)
		"deco_boulder": _rock(m, "boulder", v, q, 2.0)
		"clay": _clay(m, q)
		"deco_fern": _fern(m, v)
		"deco_flowers": _flowers(m, v)
		"deco_reeds": _reeds(m, v, q)
		"deco_leafplant": _leafplant(m, v)
		"grass_tuft": _grass(m)
		"stump_oak", "stump_birch", "stump_pine", "stump_dead", "stump_giant", "stump_fruit":
			_stump(m, base.substr(6), q)
		_:
			push_error("nature_models: no model called " + name)
	return m.build()


# ====================================================================== putting it together

## Corners for one surface, in Godot's winding.
class Acc:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()

	## A sculpt surface (outward-wound, painted by dress() or fill()).
	func add_surf(s) -> void:
		var base := v.size()
		v.append_array(s.v)
		n.append_array(s.n)
		c.append_array(s.col)
		for i in s.v.size():
			uv.append(Vector2(s.uv[i].x, s.uv2[i].y))
		var t := 0
		while t < s.idx.size():
			idx.append(base + s.idx[t])
			idx.append(base + s.idx[t + 2])
			idx.append(base + s.idx[t + 1])
			t += 3

	func corner(p: Vector3, nrm: Vector3, col: Color, sway: float, kind: float) -> int:
		v.append(p)
		n.append(nrm)
		c.append(col)
		uv.append(Vector2(sway, kind))
		return v.size() - 1

	func tri(a: int, b: int, c_: int) -> void:
		idx.append_array([a, b, c_])

	func arrays() -> Array:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_INDEX] = idx
		return arr


class Model:
	var solid := Acc.new()
	var blades := Acc.new()

	func build() -> ArrayMesh:
		var mesh := ArrayMesh.new()
		if not solid.idx.is_empty():
			# Coarser copies of the solid shapes for far away (the engine picks by size on
			# screen). Not of the blades: loose cards hardly simplify, and far away they
			# are left out altogether (NatureView.model_far()).
			var im := ImporterMesh.new()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, solid.arrays(), [], {}, null, "solid")
			if solid.idx.size() > 600:
				im.generate_lods(25.0, 60.0, [])
			mesh = im.get_mesh()
		if not blades.idx.is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, blades.arrays())
			mesh.surface_set_name(mesh.get_surface_count() - 1, "blades")
		return mesh

	func tris() -> int:
		return (solid.idx.size() + blades.idx.size()) / 3


static func _rng(name: String, v: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(name + str(v) + "nature")
	return r


static func _rdir(rng: RandomNumberGenerator, up_bias := 0.0) -> Vector3:
	var d := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0) + up_bias, rng.randf_range(-1.0, 1.0))
	return d.normalized() if d.length() > 0.01 else Vector3.UP


static func hx(c: int) -> Color:
	return S.hex(c)


## Mesh a sculpt, paint it, and (for foliage) push its skin in and out a little so the
## crown reads as clumps of leaves instead of a smooth ball.
static func _sculpted(sc, cell: float, painter: Callable, occl: Array = [], keep := Callable(), bump := 0.0, bump_freq := 1.5) -> Object:
	var s = sc.mesh(cell, [], keep)
	sc.dress(s, painter, 8, occl, 1.0)
	if bump > 0.0:
		for i in s.v.size():
			var p: Vector3 = s.v[i]
			var f := S.fbm3(p * bump_freq + Vector3(7.1, 3.3, 1.7), 3) - 0.5
			s.v[i] = p + s.n[i] * f * 2.0 * bump
		_normals(s)
	return s


## Smooth normals from the triangles (after the skin has been pushed about).
static func _normals(s) -> void:
	var nn := PackedVector3Array()
	nn.resize(s.v.size())
	var t := 0
	while t < s.idx.size():
		var a: int = s.idx[t]
		var b: int = s.idx[t + 1]
		var c: int = s.idx[t + 2]
		var fn: Vector3 = (s.v[b] - s.v[a]).cross(s.v[c] - s.v[a])
		nn[a] += fn
		nn[b] += fn
		nn[c] += fn
		t += 3
	for i in nn.size():
		s.n[i] = nn[i].normalized() if nn[i].length_squared() > 1e-12 else Vector3.UP
	return


## Leaves standing out of a crown: little fans of leaf cards, so the edge of the crown
## reads as leaves against the sky instead of a smooth ball. Each card takes the crown's
## colour and light where it grows (it is lit as part of the crown).
## `droop` tips them down; `narrow` < 1 for needles; `where` (optional, Callable(p, n) ->
## bool) says where they may grow.
static func _fringe(m: Model, crown, rng: RandomNumberGenerator, count: int, size: float, droop := 0.25, narrow := 1.0, where := Callable(), per := 3) -> void:
	var nv: int = crown.v.size()
	if nv == 0:
		return
	var made := 0
	var tries := 0
	while made < count and tries < count * 4:
		tries += 1
		var vi := rng.randi() % nv
		var p: Vector3 = crown.v[vi]
		var n: Vector3 = crown.n[vi]
		var col: Color = crown.col[vi]
		if col.a < 0.55:
			continue
		if not where.is_null() and not where.call(p, n):
			continue
		made += 1
		var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
		var t1 := n.cross(ref).normalized()
		var t2 := n.cross(t1).normalized()
		var sway: float = crown.uv[vi].x
		for k in per:
			var a := rng.randf() * TAU
			var tan := t1 * cos(a) + t2 * sin(a)
			var dir := (n * 0.75 + tan * 0.65 + Vector3(0, -droop, 0)).normalized()
			var ln := size * rng.randf_range(0.75, 1.25)
			var w := ln * 0.42 * narrow
			var side := dir.cross(n)
			side = side.normalized() if side.length() > 0.01 else t1
			var base := p - n * 0.08 * size + tan * 0.04 * size
			var shade := rng.randf_range(0.88, 1.12)
			var c1 := Color(col.r * shade, col.g * shade, col.b * shade, col.a)
			var c0 := Color(col.r * 0.8, col.g * 0.8, col.b * 0.8, col.a * 0.8)
			var c2 := Color(minf(col.r * shade * 1.12, 1.0), minf(col.g * shade * 1.12, 1.0), col.b * shade, minf(col.a * 1.1, 1.0))
			var b0 := m.blades.corner(base, n, c0, sway, K_LEAF)
			var b1 := m.blades.corner(base + dir * ln * 0.45 - side * w * 0.5, n, c1, sway, K_LEAF)
			var b2 := m.blades.corner(base + dir * ln, n, c2, sway, K_LEAF)
			var b3 := m.blades.corner(base + dir * ln * 0.45 + side * w * 0.5, n, c1, sway, K_LEAF)
			m.blades.tri(b0, b1, b2)
			m.blades.tri(b0, b2, b3)


## Leaves: dark underneath and inside, bright on top, warm and cool patches.
static func _leaf_paint(dark: Color, light: Color, y0: float, y1: float, warm := 0.22) -> Callable:
	return func(p: Vector3, n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var t := clampf((p.y - y0) / maxf(y1 - y0, 0.1), 0.0, 1.0)
		var lit := clampf(0.18 + 0.5 * t + 0.32 * n.y, 0.0, 1.0)
		var c := dark.lerp(light, lit)
		var patch := S.fbm3(p * 0.33 + Vector3(4.0, 0.0, 9.0), 2)
		c = c.lerp(Color(0.66, 0.70, 0.26), S.ss(0.55, 0.78, patch) * warm)
		c = c.lerp(Color(0.16, 0.34, 0.30), S.ss(0.55, 0.8, 1.0 - patch) * 0.18)
		c *= 0.9 + 0.2 * S.fbm3(p * 1.1, 2)
		o.col = Color(c.r, c.g, c.b)
		o.kind = K_LEAF
		o.spec = clampf(0.55 + 0.45 * t, 0.0, 1.0)


## Bark: two browns in long vertical strokes, darker at the foot, moss on the sunny side low down.
static func _bark_paint(a: Color, b: Color, height: float, moss := 0.0) -> Callable:
	return func(p: Vector3, n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var st := S.fbm3(Vector3(p.x * 3.5, p.y * 0.7, p.z * 3.5), 3)
		var c := a.lerp(b, st)
		c *= lerpf(0.78, 1.0, S.ss(-0.2, 1.2, p.y))
		o.kind = K_BARK
		if moss > 0.0:
			# Moss creeps up from the ground on the damp side (and over the roots), fading out.
			var damp := S.ss(-0.6, 0.6, -n.x * 0.6 + n.z * 0.8)
			var low := 1.0 - S.ss(0.2, 1.4 + moss * 0.8, p.y + S.fbm3(p * 1.2, 2) * 0.8)
			var m := low * (0.35 + 0.65 * damp) * S.ss(0.35, 0.6, S.fbm3(p * 2.2, 2)) * moss
			m = clampf(m, 0.0, 0.85)
			if m > 0.45:
				o.kind = K_MOSS
			c = c.lerp(Color(0.30, 0.40, 0.16), m)
		o.col = Color(c.r, c.g, c.b)
		var t := clampf(p.y / maxf(height, 0.1), 0.0, 1.0)
		o.spec = t * t * 0.6


# ====================================================================== trees

static func _oak(m: Model, v: int, q: float, _fruit: bool) -> void:
	var rng := _rng("oak", v)
	var h := rng.randf_range(3.6, 4.4)
	var lean := Vector3(rng.randf_range(-0.35, 0.35), 0.0, rng.randf_range(-0.35, 0.35))
	var tr := S.Sculpt.new().blend(0.28)
	for i in 5:
		var a := TAU * i / 5.0 + rng.randf_range(-0.3, 0.3)
		var reach := rng.randf_range(0.9, 1.3)
		tr.cone(Vector3(0, 0.55, 0), Vector3(cos(a) * reach, -0.25, sin(a) * reach), 0.3, 0.07)
	var top := Vector3(0, h, 0) + lean
	tr.cone(Vector3(0, -0.4, 0), Vector3(0, h * 0.5, 0) + lean * 0.35, 0.52, 0.4)
	tr.cone(Vector3(0, h * 0.5, 0) + lean * 0.35, top, 0.4, 0.31)
	var ends: Array = []
	var n_l := 3 + rng.randi() % 2
	var a0 := rng.randf() * TAU
	for i in n_l:
		var a := a0 + TAU * i / n_l + rng.randf_range(-0.35, 0.35)
		var out := rng.randf_range(1.8, 2.7)
		var e := top + Vector3(cos(a) * out, rng.randf_range(1.6, 2.6), sin(a) * out)
		var mid := top.lerp(e, 0.5) + Vector3(0, -0.25, 0)
		tr.cone(top - Vector3(0, 0.3, 0), mid, 0.27, 0.17)
		tr.cone(mid, e, 0.17, 0.08)
		ends.append(e)
	var lead := top + Vector3(rng.randf_range(-0.4, 0.4), 3.2, rng.randf_range(-0.4, 0.4))
	tr.cone(top, lead, 0.24, 0.1)
	ends.append(lead)
	var cr := S.Sculpt.new().blend(0.6)
	cr.ell(top + Vector3(0, 2.4, 0), Vector3(2.5, 1.9, 2.5))
	for e: Vector3 in ends:
		cr.ball(e + Vector3(0, 0.35, 0), rng.randf_range(1.35, 1.8))
		for k in 3:
			var d := _rdir(rng, 0.6)
			cr.ball(e + d * rng.randf_range(0.9, 1.4) + Vector3(0, 0.25, 0), rng.randf_range(0.75, 1.05))
	var y1 := lead.y + 1.9
	var dark := hx(0x2b4f1f)
	var light := hx(0x8ab24c)
	var crown := _sculpted(cr, 0.36 / q, _leaf_paint(dark, light, top.y, y1), [tr], Callable(), 0.26, 1.7)
	var bark := _sculpted(tr, 0.11 / q, _bark_paint(hx(0x5e4534), hx(0x3d2c21), y1, 1.0), [cr],
		func(p: Vector3) -> bool: return cr.value(p) > -0.04)
	m.solid.add_surf(bark)
	m.solid.add_surf(crown)
	_fringe(m, crown, rng, 190, 0.6)


static func _birch(m: Model, v: int, q: float) -> void:
	var rng := _rng("birch", v)
	var h := rng.randf_range(6.5, 7.6)
	var lean := Vector3(rng.randf_range(-0.5, 0.5), 0.0, rng.randf_range(-0.5, 0.5))
	var tr := S.Sculpt.new().blend(0.18)
	for i in 4:
		var a := TAU * i / 4.0 + rng.randf_range(-0.4, 0.4)
		tr.cone(Vector3(0, 0.3, 0), Vector3(cos(a) * 0.55, -0.2, sin(a) * 0.55), 0.17, 0.05)
	var mid := Vector3(0, h * 0.5, 0) + lean * 0.4 + Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
	var top := Vector3(0, h, 0) + lean
	tr.cone(Vector3(0, -0.4, 0), mid, 0.27, 0.2)
	tr.cone(mid, top, 0.2, 0.1)
	var cr := S.Sculpt.new().blend(0.55)
	var ends: Array = []
	for i in 5:
		var y := lerpf(h * 0.48, h * 0.95, i / 4.0)
		var a := rng.randf() * TAU
		var at := Vector3(0, y, 0) + lean * (y / h)
		var e := at + Vector3(cos(a) * rng.randf_range(0.9, 1.5), rng.randf_range(0.6, 1.1), sin(a) * rng.randf_range(0.9, 1.5))
		tr.cone(at, e, 0.08, 0.04)
		ends.append(e)
	cr.ell(top + Vector3(0, -0.6, 0), Vector3(1.6, 2.8, 1.6))
	for e: Vector3 in ends:
		cr.ball(e, rng.randf_range(0.9, 1.25))
		cr.ball(e + _rdir(rng, 0.4) * 0.8, rng.randf_range(0.55, 0.8))
	cr.ball(top + Vector3(0, 1.4, 0), 0.9)
	var paint_bark := func(p: Vector3, n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var c := hx(0xe9e4d6).lerp(hx(0xcfc8b8), S.fbm3(p * 3.0, 2))
		var band := S.fbm3(Vector3(p.x * 9.0, p.y * 2.6, p.z * 9.0), 2)
		if band > 0.6:
			c = c.lerp(hx(0x2c2824), S.ss(0.6, 0.66, band))
		c *= lerpf(0.7, 1.0, S.ss(-0.3, 0.9, p.y))
		if p.y < 0.6:
			c = c.lerp(hx(0x3a332c), S.ss(0.6, 0.0, p.y) * 0.8)
		o.col = Color(c.r, c.g, c.b)
		o.kind = K_BARK
		var t := clampf(p.y / (h + 2.0), 0.0, 1.0)
		o.spec = t * t * 0.7
	var crown := _sculpted(cr, 0.32 / q, _leaf_paint(hx(0x45762a), hx(0xb7cf5c), h * 0.4, h + 2.3, 0.35), [tr], Callable(), 0.17, 1.6)
	var bark := _sculpted(tr, 0.08 / q, paint_bark, [cr], func(p: Vector3) -> bool: return cr.value(p) > -0.03)
	m.solid.add_surf(bark)
	m.solid.add_surf(crown)
	_fringe(m, crown, rng, 150, 0.46, 0.3)


static func _pine(m: Model, v: int, q: float) -> void:
	var rng := _rng("pine", v)
	var h := rng.randf_range(10.5, 12.5)
	var tr := S.Sculpt.new().blend(0.2)
	for i in 5:
		var a := TAU * i / 5.0 + rng.randf_range(-0.3, 0.3)
		tr.cone(Vector3(0, 0.4, 0), Vector3(cos(a) * 0.75, -0.25, sin(a) * 0.75), 0.24, 0.05)
	tr.cone(Vector3(0, -0.4, 0), Vector3(0, h, 0), 0.4, 0.06)
	# Tiers of drooping skirts, each hanging over the one below so a dark line of shade
	# runs round the tree under every tier; branch ends poke out and droop at the rim.
	var cr := S.Sculpt.new().blend(0.07)
	var tiers := 6 + rng.randi() % 2
	var y0 := rng.randf_range(2.2, 2.8)
	for i in tiers:
		var t := float(i) / (tiers - 1)
		var yb := lerpf(y0, h - 2.2, t)
		var r := lerpf(2.6, 0.75, pow(t, 0.85)) * rng.randf_range(0.92, 1.08)
		var tall := lerpf(1.9, 1.25, t)
		cr.cone(Vector3(0, yb + 0.25, 0), Vector3(0, yb + tall, 0), r * 0.82, 0.16)
		var arms := 7 + rng.randi() % 3
		var a0 := rng.randf() * TAU
		for k in arms:
			var a := a0 + TAU * k / arms + rng.randf_range(-0.2, 0.2)
			var d := Vector3(cos(a), 0.0, sin(a))
			var root := Vector3(0, yb + tall * 0.6, 0) + d * r * 0.2
			var tip := Vector3(0, yb - 0.05, 0) + d * r * rng.randf_range(0.95, 1.12)
			cr.cone(root, tip, r * 0.3, 0.12, Vector3(1.0, 0.55, 1.0))
	cr.cone(Vector3(0, h - 2.4, 0), Vector3(0, h + 0.9, 0), 0.6, 0.04)
	var crown := _sculpted(cr, 0.26 / q, _leaf_paint(hx(0x173326), hx(0x4f7a46), y0, h + 0.8, 0.06), [tr], Callable(), 0.09, 2.8)
	var bark := _sculpted(tr, 0.1 / q, _bark_paint(hx(0x6a4a36), hx(0x3e2a20), h, 0.4), [cr], func(p: Vector3) -> bool: return cr.value(p) > -0.03)
	m.solid.add_surf(bark)
	m.solid.add_surf(crown)
	# Needles: narrow tufts along the rims and undersides, for a spiky outline.
	_fringe(m, crown, rng, 340, 0.62, 0.55, 0.32, func(_p: Vector3, n: Vector3) -> bool: return n.y < 0.55)


static func _dead(m: Model, v: int, q: float) -> void:
	var rng := _rng("dead", v)
	var tr := S.Sculpt.new().blend(0.16)
	for i in 4:
		var a := TAU * i / 4.0 + rng.randf_range(-0.4, 0.4)
		tr.cone(Vector3(0, 0.35, 0), Vector3(cos(a) * 0.8, -0.25, sin(a) * 0.8), 0.22, 0.05)
	var pts: Array = [Vector3(0, -0.4, 0)]
	var p := Vector3(0, -0.4, 0)
	for i in 4:
		p += Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(1.4, 1.9), rng.randf_range(-0.5, 0.5))
		pts.append(p)
	for i in pts.size() - 1:
		tr.cone(pts[i], pts[i + 1], lerpf(0.36, 0.09, i / 4.0), lerpf(0.36, 0.09, (i + 1) / 4.0))
	for i in 7:
		var at: Vector3 = pts[1 + rng.randi() % 3]
		var a := rng.randf() * TAU
		var e := at + Vector3(cos(a) * rng.randf_range(1.2, 2.2), rng.randf_range(0.4, 1.6), sin(a) * rng.randf_range(1.2, 2.2))
		tr.cone(at, e, 0.13, 0.035)
		if rng.randf() < 0.6:
			var f := e + Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(0.3, 0.9), rng.randf_range(-0.6, 0.6))
			tr.cone(e.lerp(at, 0.3), f, 0.05, 0.02)
	var top := (pts[pts.size() - 1] as Vector3).y
	var paint := func(pp: Vector3, n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var c := hx(0x786c5f).lerp(hx(0x4e443b), S.fbm3(Vector3(pp.x * 4.0, pp.y * 0.9, pp.z * 4.0), 3))
		var lichen := S.ss(0.6, 0.72, S.fbm3(pp * 2.5, 2)) * S.ss(-0.2, 0.6, n.y)
		c = c.lerp(hx(0x93a06a), lichen * 0.7)
		c *= lerpf(0.72, 1.0, S.ss(-0.3, 1.0, pp.y))
		o.col = Color(c.r, c.g, c.b)
		o.kind = K_BARK
		var t := clampf(pp.y / (top + 1.5), 0.0, 1.0)
		o.spec = t * t * 0.35
	m.solid.add_surf(_sculpted(tr, 0.09 / q, paint))


static func _giant(m: Model, v: int, q: float) -> void:
	var rng := _rng("giant", v)
	var tr := S.Sculpt.new().blend(0.6)
	for i in 6:
		var a := TAU * i / 6.0 + rng.randf_range(-0.25, 0.25)
		var d := Vector3(cos(a), 0, sin(a))
		var far := rng.randf_range(3.4, 4.6)
		# Buttress roots: tall, thin fins running out from the trunk.
		tr.cone(d * 0.6 + Vector3(0, 3.0, 0), d * far + Vector3(0, -0.4, 0), 0.75, 0.2, Vector3(1.0, 1.0, 1.0))
		tr.ell(d * 1.8 + Vector3(0, 0.9, 0), Vector3(0.45, 1.5, 1.6), Vector3(0, -a, 0))
	tr.cone(Vector3(0, -0.6, 0), Vector3(0, 10.0, 0), 1.75, 1.25)
	var bend := Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8))
	var top := Vector3(0, 17.0, 0) + bend
	tr.cone(Vector3(0, 10.0, 0), top, 1.25, 0.95)
	var cr := S.Sculpt.new().blend(1.1)
	var ends: Array = []
	var n_l := 5
	var a0 := rng.randf() * TAU
	for i in n_l:
		var a := a0 + TAU * i / n_l + rng.randf_range(-0.3, 0.3)
		var y := rng.randf_range(14.0, 17.0)
		var at := Vector3(0, y, 0) + bend * (y / 17.0)
		var e := at + Vector3(cos(a) * rng.randf_range(5.0, 7.0), rng.randf_range(3.5, 6.0), sin(a) * rng.randf_range(5.0, 7.0))
		var mid := at.lerp(e, 0.5) + Vector3(0, -0.6, 0)
		tr.cone(at, mid, 0.75, 0.5)
		tr.cone(mid, e, 0.5, 0.25)
		ends.append(e)
	var lead := top + Vector3(0, 7.0, 0)
	tr.cone(top, lead, 0.9, 0.4)
	ends.append(lead)
	cr.ell(top + Vector3(0, 6.0, 0), Vector3(6.0, 3.6, 6.0))
	for e: Vector3 in ends:
		cr.ball(e + Vector3(0, 0.8, 0), rng.randf_range(3.2, 4.2))
		for k in 3:
			cr.ball(e + _rdir(rng, 0.5) * rng.randf_range(2.2, 3.4) + Vector3(0, 0.6, 0), rng.randf_range(1.8, 2.5))
	var y1 := lead.y + 4.0
	var crown := _sculpted(cr, 0.7 / q, _leaf_paint(hx(0x1f4434), hx(0x5d9a50), 14.0, y1, 0.12), [tr], Callable(), 0.45, 0.55)
	var bark := _sculpted(tr, 0.26 / q, _bark_paint(hx(0x4d3b2d), hx(0x2f241c), y1, 1.6), [cr], func(p: Vector3) -> bool: return cr.value(p) > -0.08)
	m.solid.add_surf(bark)
	m.solid.add_surf(crown)
	_fringe(m, crown, rng, 300, 1.2, 0.2)
	# Vines hanging from the underside of the crown.
	for i in 9:
		var a := rng.randf() * TAU
		var r := rng.randf_range(3.5, 7.5)
		var start := Vector3(cos(a) * r, 0, sin(a) * r)
		start.y = 14.0
		start = cr.snap(start + Vector3(0, 2.0, 0), 6)
		var ln := rng.randf_range(4.0, 9.0)
		var path := PackedVector3Array()
		var sway := Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5))
		for k in 9:
			var t := k / 8.0
			path.append(start + Vector3(0, -ln * t, 0) + sway * sin(t * PI))
		var vine = S.tube(path, 0.07, 5, 0.035)
		vine.fill(hx(0x3b6a2a), 0.7, 0.0, K_LEAF, 0, 0.85)
		for k in vine.v.size():
			var t := clampf((start.y - vine.v[k].y) / ln, 0.0, 1.0)
			vine.uv[k] = Vector2(0.6 + 0.4 * t, 0.0)
			vine.col[k] = Color(lerpf(0.23, 0.33, t), lerpf(0.42, 0.52, t), lerpf(0.16, 0.2, t), 0.85)
		m.solid.add_surf(vine)


static func _fruit_tree(m: Model, v: int, q: float, fruit: bool) -> void:
	var rng := _rng("fruit", v)
	var h := rng.randf_range(2.4, 2.9)
	var tr := S.Sculpt.new().blend(0.22)
	for i in 4:
		var a := TAU * i / 4.0 + rng.randf_range(-0.3, 0.3)
		tr.cone(Vector3(0, 0.35, 0), Vector3(cos(a) * 0.7, -0.2, sin(a) * 0.7), 0.2, 0.05)
	var lean := Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5))
	var top := Vector3(0, h, 0) + lean
	tr.cone(Vector3(0, -0.4, 0), top, 0.3, 0.22)
	var ends: Array = []
	for i in 3:
		var a := TAU * i / 3.0 + rng.randf_range(-0.4, 0.4)
		var e := top + Vector3(cos(a) * 1.4, rng.randf_range(1.0, 1.6), sin(a) * 1.4)
		tr.cone(top, e, 0.16, 0.07)
		ends.append(e)
	var cr := S.Sculpt.new().blend(0.55)
	cr.ell(top + Vector3(0, 1.7, 0), Vector3(2.1, 1.5, 2.1))
	for e: Vector3 in ends:
		cr.ball(e + Vector3(0, 0.2, 0), rng.randf_range(1.1, 1.4))
	var crown := _sculpted(cr, 0.3 / q, _leaf_paint(hx(0x355f27), hx(0x9fc75a), top.y, top.y + 3.4, 0.3), [tr], Callable(), 0.16, 1.5)
	var bark := _sculpted(tr, 0.09 / q, _bark_paint(hx(0x6b4a36), hx(0x45302a), top.y + 3.4, 0.5), [cr], func(p: Vector3) -> bool: return cr.value(p) > -0.03)
	m.solid.add_surf(bark)
	m.solid.add_surf(crown)
	_fringe(m, crown, rng, 130, 0.46)
	if fruit:
		# Sunfruit: gold going orange, hanging from the outside of the crown.
		for i in 12:
			var d := _rdir(rng, -0.1)
			d.y = clampf(d.y, -0.6, 0.5)
			var p: Vector3 = cr.snap(top + Vector3(0, 1.5, 0) + d.normalized() * 3.0, 6)
			var r := rng.randf_range(0.12, 0.16)
			var ball = S.sphere(r, 10, 7)
			var c := hx(0xf2b232).lerp(hx(0xe0662a), rng.randf())
			ball.fill(c, 0.8, 0.0, K_FRUIT, 0, 1.0)
			ball.xform(Transform3D(Basis.from_scale(Vector3(1, 1.12, 1)), p + Vector3(0, -r * 0.7, 0)))
			m.solid.add_surf(ball)


## Bushes. The berry bush and its picked-bare twin come out of the same numbers.
static func _bush(m: Model, v: int, q: float, berries: bool, deco: bool) -> void:
	var rng := _rng("bush" + ("deco" if deco else ""), v)
	var size := 1.35 if deco else 1.0
	var sc := S.Sculpt.new().blend(0.3)
	sc.ell(Vector3(0, 0.42, 0) * size, Vector3(0.62, 0.48, 0.62) * size)
	var n := 6 + rng.randi() % 3
	for i in n:
		var a := TAU * i / n + rng.randf_range(-0.3, 0.3)
		var r := rng.randf_range(0.32, 0.5) * size
		var at := Vector3(cos(a) * 0.42, rng.randf_range(0.3, 0.75), sin(a) * 0.42) * size
		sc.ball(at, r)
	sc.ball(Vector3(0, 0.85, 0) * size, 0.38 * size)
	var dark := hx(0x284f22) if not deco else hx(0x2d4f26)
	var light := hx(0x74a442) if not deco else hx(0x8aa84a)
	var leafy = _sculpted(sc, 0.13 / q, _leaf_paint(dark, light, 0.0, 1.2 * size, 0.25), [], Callable(), 0.07, 4.0)
	m.solid.add_surf(leafy)
	_fringe(m, leafy, rng, 70 if not deco else 110, 0.22 * size)
	if berries:
		var berry_c := hx(0x9a2a52) if v == 0 else hx(0x3c3f8f)
		for cl in 7:
			var d := _rdir(rng, 0.5)
			var p: Vector3 = sc.snap(Vector3(0, 0.5, 0) + d * 1.2, 6)
			for k in 3:
				var bp := p + _rdir(rng) * 0.06
				var b = S.sphere(0.05, 8, 5)
				b.fill(berry_c.lerp(Color(1, 1, 1), rng.randf() * 0.12), 0.7, 0.0, K_FRUIT, 0, 1.0)
				b.xform(Transform3D(Basis.IDENTITY, bp))
				m.solid.add_surf(b)


static func _mushroom(m: Model, v: int, q: float) -> void:
	var rng := _rng("mushroom", v)
	var sc := S.Sculpt.new().blend(0.03)
	var caps: Array = []
	var n := 3 if v == 0 else 5
	for i in n:
		var big := i == 0
		var a := rng.randf() * TAU
		var off := Vector3(cos(a), 0, sin(a)) * (0.0 if big else rng.randf_range(0.1, 0.22))
		var hgt := (0.26 if v == 0 else 0.16) * (1.0 if big else rng.randf_range(0.5, 0.8))
		var r := (0.17 if v == 0 else 0.1) * (1.0 if big else rng.randf_range(0.55, 0.8))
		var tilt := Vector3(rng.randf_range(-0.06, 0.06), 0, rng.randf_range(-0.06, 0.06))
		var top := off + Vector3(0, hgt, 0) + tilt
		sc.cone(off + Vector3(0, -0.03, 0), top, r * 0.32, r * 0.24)
		sc.ell(top + Vector3(0, r * 0.12, 0), Vector3(r, r * (0.55 if v == 0 else 0.45), r))
		caps.append([top, r])
	var paint := func(p: Vector3, nrm: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var on_cap := false
		for c: Array in caps:
			var t: Vector3 = c[0]
			if p.y > t.y - float(c[1]) * 0.05 and Vector2(p.x - t.x, p.z - t.z).length() < float(c[1]) * 1.05 and nrm.y > -0.3:
				on_cap = true
		var col := hx(0xe8dcc0)
		o.kind = K_ROCK
		if on_cap:
			if v == 0:
				col = hx(0xc9302a).lerp(hx(0xe0542e), S.fbm3(p * 9.0, 2))
				if S.fbm3(p * 26.0, 2) > 0.64:
					col = hx(0xf2ece0)
			else:
				col = hx(0xa87e58).lerp(hx(0x6e4e34), S.ss(0.0, 0.6, nrm.y) * 0.6)
			o.kind = K_FRUIT
		o.col = Color(col.r, col.g, col.b)
		o.spec = 0.1
	m.solid.add_surf(_sculpted(sc, 0.024 / q, paint))


static func _sticks(m: Model, v: int, q: float) -> void:
	var rng := _rng("sticks", v)
	var sc := S.Sculpt.new().blend(0.015)
	for i in 5 + v:
		var a := rng.randf() * TAU
		var l := rng.randf_range(0.55, 0.95)
		var c := Vector3(rng.randf_range(-0.18, 0.18), 0.035 + i * 0.022, rng.randf_range(-0.18, 0.18))
		var d := Vector3(cos(a), rng.randf_range(-0.05, 0.05), sin(a)) * l * 0.5
		var r := rng.randf_range(0.022, 0.034)
		sc.cone(c - d, c + d, r, r * 0.75)
		if rng.randf() < 0.5:
			var f := c + d * 0.4 + Vector3(-d.z, 0.02, d.x).normalized() * 0.18
			sc.cone(c + d * 0.15, f, r * 0.6, r * 0.4)
	var paint := func(p: Vector3, _n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var col := hx(0x7c5a3a).lerp(hx(0x5a3f28), S.fbm3(p * 14.0, 2))
		o.col = Color(col.r, col.g, col.b)
		o.kind = K_BARK
		o.spec = 0.0
	m.solid.add_surf(_sculpted(sc, 0.022 / q, paint))


## Rocks: rounded blocks pushed together, a flat-ish foot sunk into the ground, painted by kind.
static func _rock(m: Model, kind: String, v: int, q: float, size: float) -> void:
	var rng := _rng("rock" + kind, v)
	var sharp := kind == "flint"
	var sc := S.Sculpt.new().blend(0.14 * size if sharp else 0.3 * size)
	# A heavy main mass, shouldered by a few smaller ones, all leaning a little.
	var main := Vector3(rng.randf_range(0.7, 0.95), rng.randf_range(0.48, 0.66), rng.randf_range(0.6, 0.85)) * size
	var yaw := rng.randf() * TAU
	sc.box(Vector3(0, main.y * 0.5, 0), main, (0.16 if sharp else 0.38) * size, Vector3(rng.randf_range(-0.2, 0.2), yaw, rng.randf_range(-0.2, 0.2)))
	for i in 3 + rng.randi() % 3:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.32, 0.58) * size
		var at := Vector3(cos(a) * main.x * 0.75, rng.randf_range(0.05, 0.55) * size, sin(a) * main.z * 0.75)
		if sharp or rng.randf() < 0.6:
			sc.box(at, Vector3(r, r * rng.randf_range(0.55, 0.9), r * 0.85), r * (0.14 if sharp else 0.42), Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5)))
		else:
			sc.ell(at, Vector3(r, r * 0.7, r * 0.9), Vector3(0, rng.randf() * TAU, 0))
	# A few chips out of it, and a flat face or two (split rock).
	for i in 2:
		var d := _rdir(rng, 0.8)
		sc.ball(Vector3(0, main.y * 0.6, 0) + Vector3(d.x * main.x, d.y * main.y, d.z * main.z) * 1.05, 0.24 * size)
		sc.carve()
	var cut_a := rng.randf() * TAU
	sc.blend(0.05 * size)
	sc.box(Vector3(cos(cut_a) * main.x * 1.75, main.y * 0.7, sin(cut_a) * main.z * 1.75), Vector3(main.x, main.y * 2.0, main.z), 0.02, Vector3(rng.randf_range(-0.3, 0.3), -cut_a, 0))
	sc.carve()
	var paint := func(p: Vector3, n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var g := S.fbm3(p * (2.2 / size), 3)
		var g2 := S.fbm3(p * (6.0 / size) + Vector3(3, 7, 1), 2)
		var col: Color
		o.kind = K_ROCK
		match kind:
			"flint":
				col = hx(0x4a5262).lerp(hx(0x68727f), g)
				col = col.lerp(hx(0x333a48), S.ss(0.52, 0.72, g2) * 0.7)
			"iron":
				col = hx(0x77716a).lerp(hx(0x958f86), g)
				# Rust running down from the seams of ore.
				var vein := absf(S.fbm3(Vector3(p.x * 1.6, p.y * 3.0, p.z * 1.6) + Vector3(3, 1, 7), 3) - 0.5)
				col = col.lerp(hx(0x8e5634), S.ss(0.07, 0.02, vein) * 0.6)
				col = col.lerp(hx(0x9a6a48), S.ss(0.62, 0.78, g2) * 0.22)
			"coal":
				col = hx(0x4c494e).lerp(hx(0x625e62), g)
				var seam := S.ss(0.5, 0.62, S.fbm3(p * (3.2 / size) + Vector3(9, 0, 0), 2))
				col = col.lerp(hx(0x1b1a1e), seam * 0.9)
				if seam > 0.6:
					o.kind = K_WET
			_:
				col = hx(0x8b877f).lerp(hx(0xa6a196), g)
				col = col.lerp(hx(0x7a776f), S.ss(0.55, 0.75, g2) * 0.4)
		# Lighter where the rain washes it, darker at the foot, moss on the tops of the old ones.
		col *= lerpf(0.8, 1.08, S.ss(-0.4, 0.9, n.y))
		col *= lerpf(0.72, 1.0, S.ss(0.0, 0.35 * size, p.y))
		if kind == "stone" or kind == "boulder":
			var moss := S.ss(0.3, 0.8, n.y) * S.ss(0.46, 0.64, S.fbm3(p * (1.2 / size) + Vector3(2, 9, 4), 2))
			moss *= 0.95 if kind == "boulder" else 0.65
			if moss > 0.35:
				o.kind = K_MOSS
			col = col.lerp(hx(0x5a7634), moss)
		o.col = Color(col.r, col.g, col.b)
		o.spec = 0.0
	var s := _sculpted(sc, (0.085 if size < 1.5 else 0.15) / q, paint, [], func(p: Vector3) -> bool: return p.y > -0.25 * size, 0.045 * size, 1.6 / size)
	m.solid.add_surf(s)


static func _clay(m: Model, q: float) -> void:
	var sc := S.Sculpt.new().blend(0.25)
	sc.ell(Vector3(0, 0.0, 0), Vector3(0.85, 0.28, 0.7))
	sc.ell(Vector3(0.45, 0.02, 0.3), Vector3(0.45, 0.2, 0.4))
	sc.ell(Vector3(-0.4, 0.0, -0.25), Vector3(0.4, 0.17, 0.42))
	var paint := func(p: Vector3, n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var col := hx(0x9c5b3c).lerp(hx(0xb87452), S.fbm3(p * 5.0, 2))
		if absf(S.fbm3(p * 9.0, 2) - 0.5) < 0.025:
			col *= 0.7
		col *= lerpf(0.8, 1.0, S.ss(-0.2, 0.9, n.y))
		o.col = Color(col.r, col.g, col.b)
		o.kind = K_WET
		o.spec = 0.0
	m.solid.add_surf(_sculpted(sc, 0.075 / q, paint, [], func(p: Vector3) -> bool: return p.y > -0.08))


## What a felled tree leaves: the foot of its trunk, sawn flat (rings in the shader).
static func _stump(m: Model, tree: String, q: float) -> void:
	var r := 0.45
	var cut := 0.55
	var a: Color = hx(0x5e4534)
	var b: Color = hx(0x3d2c21)
	match tree:
		"birch":
			r = 0.27
			cut = 0.45
			a = hx(0xe2ddcf)
			b = hx(0xbab3a3)
		"pine":
			r = 0.4
			cut = 0.5
			a = hx(0x6a4a36)
			b = hx(0x3e2a20)
		"dead":
			r = 0.36
			cut = 0.6
			a = hx(0x786c5f)
			b = hx(0x4e443b)
		"giant":
			r = 1.75
			cut = 1.5
			a = hx(0x4d3b2d)
			b = hx(0x2f241c)
		"fruit":
			r = 0.3
			cut = 0.45
	var rng := _rng("stump" + tree, 0)
	var sc := S.Sculpt.new().blend(0.18 * maxf(1.0, r * 2.0))
	for i in (6 if tree == "giant" else 5):
		var an := TAU * i / 5.0 + rng.randf_range(-0.3, 0.3)
		var reach := r * rng.randf_range(2.2, 2.8)
		sc.cone(Vector3(0, r * 1.2, 0), Vector3(cos(an) * reach, -0.25, sin(an) * reach), r * 0.6, r * 0.14)
	sc.cone(Vector3(0, -0.4, 0), Vector3(0, cut + 1.0, 0), r * 1.12, r * 0.98)
	sc.blend(0.02)
	sc.box(Vector3(0, cut + 3.0, 0), Vector3(6, 3.0, 6), 0.01)
	sc.carve()
	var paint := func(p: Vector3, n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		if n.y > 0.85 and p.y > cut - 0.06:
			var c := hx(0xd2b07c)
			o.col = Color(c.r, c.g, c.b)
			o.kind = K_WOOD
			o.ao = 1.2
		else:
			var c := a.lerp(b, S.fbm3(Vector3(p.x * 4.0, p.y * 0.9, p.z * 4.0), 3))
			c *= lerpf(0.78, 1.0, S.ss(-0.2, cut, p.y))
			o.col = Color(c.r, c.g, c.b)
			o.kind = K_BARK
		o.spec = 0.0
	m.solid.add_surf(_sculpted(sc, maxf(0.06, r * 0.2) / q, paint))


# ====================================================================== thin things

## A blade along `pts` (root first), `w` wide at the root narrowing to `tip_w`; `fold`
## lifts the middle into a gentle V (a leaf's midrib).
static func _ribbon(acc: Acc, pts: PackedVector3Array, w: float, tip_w: float, c0: Color, c1: Color, sway0: float, sway1: float, kind: float, fold := 0.0, side_hint := Vector3.ZERO, ao0 := 0.55) -> void:
	var m := pts.size()
	var rows: Array = []
	for i in m:
		var t := float(i) / (m - 1)
		var tan := (pts[mini(i + 1, m - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side := side_hint if side_hint != Vector3.ZERO else tan.cross(Vector3.UP)
		if side.length() < 0.01:
			side = Vector3.RIGHT
		side = (side - tan * side.dot(tan)).normalized()
		var nrm := side.cross(tan).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		var ww := lerpf(w, tip_w, t) * (sin(minf(t * 3.0, 1.0) * PI * 0.5) if fold > 0.0 else 1.0)
		var col := c0.lerp(c1, t)
		col.a = lerpf(ao0, 1.0, minf(1.0, t * 1.6))
		var sway := lerpf(sway0, sway1, t)
		var up_n := (nrm * 0.45 + Vector3.UP * 0.55).normalized()
		var l := acc.corner(pts[i] - side * ww * 0.5, up_n, col, sway, kind)
		var r := acc.corner(pts[i] + side * ww * 0.5, up_n, col, sway, kind)
		var mid := -1
		if fold > 0.0:
			mid = acc.corner(pts[i] + nrm * ww * fold, up_n, col * Color(1.08, 1.1, 1.0, 1.0), sway, kind)
		rows.append([l, mid, r])
	for i in m - 1:
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		if fold > 0.0:
			acc.tri(a[0], b[0], b[1])
			acc.tri(a[0], b[1], a[1])
			acc.tri(a[1], b[1], b[2])
			acc.tri(a[1], b[2], a[2])
		else:
			acc.tri(a[0], b[0], b[2])
			acc.tri(a[0], b[2], a[2])


## A curved path from `root` going `out` and `up`, bending over under its own weight.
static func _arc(root: Vector3, dir: Vector3, length: float, rise: float, droop: float, n := 6) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in n:
		var t := float(i) / (n - 1)
		pts.append(root + dir * length * t + Vector3(0, rise * sin(t * PI * 0.5) - droop * t * t, 0))
	return pts


static func _grass(m: Model) -> void:
	var rng := _rng("grass", 0)
	for i in 9:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var root := d * rng.randf_range(0.0, 0.09)
		var ln := rng.randf_range(0.28, 0.55)
		var pts := _arc(root, d, ln * rng.randf_range(0.25, 0.5), ln, ln * rng.randf_range(0.15, 0.35), 4)
		# White here: the grass shader paints it the colour of the ground it grows on.
		_ribbon(m.blades, pts, 0.05, 0.0, Color(0.62, 0.62, 0.62), Color(1.0, 1.0, 1.0), 0.0, 1.0, K_BLADE, 0.0, Vector3.ZERO, 0.4)


static func _fiber(m: Model, v: int) -> void:
	var rng := _rng("fiber", v)
	var base := hx(0x5f7c30) if v == 0 else hx(0x6d8a36)
	var tip := hx(0xcdc673) if v == 0 else hx(0xb8c86a)
	for i in 22:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var ln := rng.randf_range(0.7, 1.15)
		var pts := _arc(d * rng.randf_range(0.0, 0.12), d, ln * rng.randf_range(0.2, 0.45), ln, ln * rng.randf_range(0.1, 0.4), 6)
		_ribbon(m.blades, pts, 0.045, 0.004, base, tip, 0.0, 1.0, K_BLADE)
	# A few seed heads.
	for i in 4:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var pts := _arc(d * 0.05, d, 0.2, 1.15, 0.05, 5)
		_ribbon(m.blades, pts, 0.012, 0.01, base, tip, 0.0, 1.0, K_BLADE)
		var top := pts[pts.size() - 1]
		var head := PackedVector3Array([top, top + Vector3(d.x * 0.03, 0.14, d.z * 0.03)])
		_ribbon(m.blades, head, 0.04, 0.012, hx(0xc8b070), hx(0xe0d090), 1.0, 1.0, K_BLADE, 0.0, Vector3(-d.z, 0, d.x))


static func _herb(m: Model, v: int) -> void:
	var rng := _rng("herb", v)
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf_range(-0.2, 0.2)
		var d := Vector3(cos(a), 0, sin(a))
		var pts := _arc(Vector3.ZERO, d, rng.randf_range(0.22, 0.3), 0.14, 0.08, 5)
		_ribbon(m.blades, pts, 0.11, 0.02, hx(0x2f6a2c), hx(0x6aaa48), 0.0, 0.8, K_BLADE, 0.25)
	var flower := hx(0x8a5ac8) if v == 0 else hx(0xf2efe2)
	for i in 3:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var pts := _arc(d * 0.03, d, 0.06, rng.randf_range(0.3, 0.42), 0.02, 4)
		_ribbon(m.blades, pts, 0.012, 0.008, hx(0x3f7a34), hx(0x5a8a40), 0.0, 1.0, K_BLADE)
		_bloom(m.blades, pts[pts.size() - 1], 0.05, flower, rng, 5)


## A little flower head: petals round a centre, facing up.
static func _bloom(acc: Acc, at: Vector3, r: float, col: Color, rng: RandomNumberGenerator, petals := 5) -> void:
	var c := acc.corner(at + Vector3(0, 0.01, 0), Vector3.UP, hx(0xf0c040), 1.0, K_PETAL)
	var a0 := rng.randf() * TAU
	for i in petals:
		var a := a0 + TAU * i / petals
		var b := a + TAU / petals * 0.5
		var p1 := at + Vector3(cos(a) * r, 0.012, sin(a) * r)
		var p2 := at + Vector3(cos(b) * r * 1.15, 0.02, sin(b) * r * 1.15)
		var p3 := at + Vector3(cos(a + TAU / petals) * r, 0.012, sin(a + TAU / petals) * r)
		var i1 := acc.corner(p1, Vector3.UP, col * 0.92, 1.0, K_PETAL)
		var i2 := acc.corner(p2, Vector3.UP, col, 1.0, K_PETAL)
		var i3 := acc.corner(p3, Vector3.UP, col * 0.92, 1.0, K_PETAL)
		acc.tri(c, i1, i2)
		acc.tri(c, i2, i3)


static func _flowers(m: Model, v: int) -> void:
	var rng := _rng("flowers", v)
	var col: Color = [hx(0xf2cf3a), hx(0xf4f0e6), hx(0xa070d8)][v % 3]
	for i in 8:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var root := d * rng.randf_range(0.0, 0.3)
		var pts := _arc(root, d, 0.05, rng.randf_range(0.22, 0.42), 0.02, 4)
		_ribbon(m.blades, pts, 0.014, 0.008, hx(0x3c7032), hx(0x5c9040), 0.0, 1.0, K_BLADE)
		_bloom(m.blades, pts[pts.size() - 1], rng.randf_range(0.04, 0.06), col.lerp(Color(1, 1, 1), rng.randf() * 0.15), rng, 5 + v % 2)
	for i in 6:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var pts := _arc(d * 0.05, d, 0.12, 0.08, 0.04, 4)
		_ribbon(m.blades, pts, 0.05, 0.01, hx(0x346a2c), hx(0x5a9442), 0.0, 0.6, K_BLADE, 0.2)


static func _fern(m: Model, v: int) -> void:
	var rng := _rng("fern", v)
	var c0 := hx(0x2c5a26) if v == 0 else hx(0x3a6a28)
	var c1 := hx(0x6aa040) if v == 0 else hx(0x8ab64c)
	var n := 8 + v * 2
	for i in n:
		var a := TAU * i / n + rng.randf_range(-0.2, 0.2)
		var d := Vector3(cos(a), 0, sin(a))
		var ln := rng.randf_range(0.7, 1.05)
		var pts := _arc(Vector3.ZERO, d, ln * 0.75, ln * 0.55, ln * 0.45, 8)
		_ribbon(m.blades, pts, 0.02, 0.006, c0, c1, 0.0, 1.0, K_BLADE)
		# Leaflets down both sides of the stem, longest in the middle.
		for k in range(1, pts.size() - 1):
			var t := float(k) / (pts.size() - 1)
			var tan := (pts[k + 1] - pts[k - 1]).normalized()
			var side := tan.cross(Vector3.UP).normalized()
			var ll := 0.2 * sin(t * PI) * ln + 0.02
			var col := c0.lerp(c1, t)
			for sgn: float in [-1.0, 1.0]:
				var base := pts[k]
				var tip := base + side * sgn * ll + tan * ll * 0.45 + Vector3(0, -ll * 0.25, 0)
				var nrm := (Vector3.UP * 0.7 + side.cross(tan) * 0.3).normalized()
				var i0 := m.blades.corner(base - tan * 0.04, nrm, Color(col.r, col.g, col.b, 0.75), t, K_BLADE)
				var i1 := m.blades.corner(base + tan * 0.05, nrm, Color(col.r, col.g, col.b, 0.85), t, K_BLADE)
				var i2 := m.blades.corner(tip, nrm, Color(col.r * 1.1, col.g * 1.1, col.b, 1.0), t + 0.1, K_BLADE)
				m.blades.tri(i0, i1, i2)


static func _reeds(m: Model, v: int, q: float) -> void:
	var rng := _rng("reeds", v)
	for i in 18:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var ln := rng.randf_range(1.1, 1.9)
		var pts := _arc(d * rng.randf_range(0.0, 0.25), d, ln * rng.randf_range(0.05, 0.22), ln, ln * 0.1, 6)
		_ribbon(m.blades, pts, 0.04, 0.004, hx(0x4f6a2e), hx(0xa8b060), 0.0, 1.0, K_BLADE)
	# Bulrushes: brown heads on straight stems.
	var sc := S.Sculpt.new().blend(0.01)
	for i in 3 + v:
		var at := Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
		var hgt := rng.randf_range(1.3, 1.8)
		var pts := PackedVector3Array([at, at + Vector3(0.03, hgt * 0.5, 0.0), at + Vector3(0.06, hgt, 0.02)])
		_ribbon(m.blades, pts, 0.016, 0.012, hx(0x5f7a34), hx(0x7a8a44), 0.0, 1.0, K_BLADE)
		var top := pts[2]
		sc.cone(top + Vector3(0, -0.28, 0), top + Vector3(0.005, -0.04, 0), 0.035, 0.03)
	var paint := func(p: Vector3, _n: Vector3, _tw: PackedFloat32Array, _ao: float, o) -> void:
		var c := hx(0x5a3a24).lerp(hx(0x7a4e2c), S.fbm3(p * 30.0, 2))
		o.col = Color(c.r, c.g, c.b)
		o.kind = K_BARK
		o.spec = 1.0
	m.solid.add_surf(_sculpted(sc, 0.02 / q, paint))


static func _leafplant(m: Model, v: int) -> void:
	var rng := _rng("leafplant", v)
	var n := 5 + v
	for i in n:
		var a := TAU * i / n + rng.randf_range(-0.25, 0.25)
		var d := Vector3(cos(a), 0, sin(a))
		var ln := rng.randf_range(1.0, 1.6)
		# The stalk, then the blade of the leaf from where the stalk ends.
		var stalk := _arc(Vector3.ZERO, d, ln * 0.25, ln * 0.55, 0.0, 4)
		_ribbon(m.blades, stalk, 0.05, 0.035, hx(0x3c6a2c), hx(0x4f8236), 0.0, 0.5, K_BLADE)
		var from := stalk[stalk.size() - 1]
		var blade := _arc(from, d, ln * 0.75, ln * 0.12, ln * 0.55, 8)
		_ribbon(m.blades, blade, ln * 0.55, 0.02, hx(0x2c6230), hx(0x6eaa48), 0.5, 1.0, K_BLADE, 0.12)
