# Sculpting kit for the characters: smooth bodies blended from simple volumes, turned
# into one skinned, painted mesh.
# Use as:  const S = preload("res://scripts/gfx/sculpt.gd")
#
# This is only run by tools/build_chars.gd (and, as a slow fallback, at start-up if a
# baked character is missing). The game itself loads the baked meshes.
#
# How a character is made:
#   1. A Sculpt holds volumes (balls, ellipsoids, round cones, rounded boxes). Each one
#      names the bone(s) it follows and a paint tag. Neighbours melt into each other
#      (a smooth union with a blend radius), others carve dents (eye sockets, nostrils).
#   2. Sculpt.mesh(cell) walks a grid of `cell` metres over the surface (surface nets),
#      slides every corner exactly onto the surface and takes the surface direction as
#      its normal, so the result is smooth however coarse the grid.
#   3. Sculpt.dress(surf, painter) gives every corner its bone weights (from the volumes
#      near it), its ambient shadow, and whatever the painter says: colour, shine, kind.
#   4. shell() lays a second skin over part of a surface (a blanket, a plate of armour),
#      ribbon() runs a strap along it, and lathe()/ball()/torus() add turned parts.
#   5. A Builder gathers the pieces into one ArrayMesh for shaders/char.gdshader.
#
# Conventions: Y up, the character faces +Z, metres, everything in its rest pose.
# Triangles are kept outward-wound ((b - a) x (c - a) points out) until Builder.build().
extends RefCounted

const BALL := 0
const ELL := 1
const CONE := 2
const BOX := 3

## Material kinds, read by the shader (UV2.y).
const K_COAT := 0.0
const K_HAIR := 1.0
const K_LEATHER := 2.0
const K_CLOTH := 3.0
const K_METAL := 4.0
const K_HORN := 5.0
const K_SKIN := 6.0
const K_EYE := 7.0


## 0xRRGGBB -> Color
static func hex(c: int) -> Color:
	return Color(((c >> 16) & 255) / 255.0, ((c >> 8) & 255) / 255.0, (c & 255) / 255.0, 1.0)


static func mixc(a: Color, b: Color, t: float) -> Color:
	return a.lerp(b, clampf(t, 0.0, 1.0))


static func ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# ------------------------------------------------------------------ noise (for painting)

static func _h3(i: int, j: int, k: int) -> float:
	var n := (i * 73856093) ^ (j * 19349663) ^ (k * 83492791)
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xffff) / 65535.0


## Smooth value noise, 0..1.
static func noise3(p: Vector3) -> float:
	var i := int(floor(p.x))
	var j := int(floor(p.y))
	var k := int(floor(p.z))
	var f := p - Vector3(i, j, k)
	f = f * f * (Vector3(3, 3, 3) - 2.0 * f)
	var a := lerpf(lerpf(_h3(i, j, k), _h3(i + 1, j, k), f.x), lerpf(_h3(i, j + 1, k), _h3(i + 1, j + 1, k), f.x), f.y)
	var b := lerpf(lerpf(_h3(i, j, k + 1), _h3(i + 1, j, k + 1), f.x), lerpf(_h3(i, j + 1, k + 1), _h3(i + 1, j + 1, k + 1), f.x), f.y)
	return lerpf(a, b, f.z)


static func fbm3(p: Vector3, oct: int = 3) -> float:
	var s := 0.0
	var amp := 0.5
	var tot := 0.0
	for o in oct:
		s += noise3(p) * amp
		tot += amp
		p = p * 2.03 + Vector3(11.3, 5.7, 3.1)
		amp *= 0.5
	return s / tot


# ------------------------------------------------------------------ volumes

class Prim:
	var type := 0
	var add := true
	var k := 0.04
	var use_xf := false
	var inv := Transform3D.IDENTITY
	var sc := 1.0
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var ra := 0.1
	var rb := 0.1
	var rad := Vector3.ONE
	var rnd := 0.0
	var ba := Vector3.ZERO
	var l2 := 1.0
	var rr := 0.0
	var a2 := 1.0
	var il2 := 1.0
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO
	# Skin: one bone, or several spread along the line ga -> gb at `stops` (0..1).
	var bones := PackedInt32Array()
	var stops := PackedFloat32Array()
	var ga := Vector3.ZERO
	var gb := Vector3.UP
	var tau := 0.04
	var tag := 0
	## How much this volume counts when bones are shared out (0 = takes no part).
	var skin := 1.0


## What a painter fills in for one corner of the mesh.
class Paint:
	var col := Color.WHITE
	var spec := 0.0
	var metal := 0.0
	var flutter := 0.0
	var kind := 0.0
	## Multiplies the ambient shadow worked out from the shape (1 = leave it).
	var ao := 1.0


## A piece of mesh with everything the character shader wants.
class Surf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var idx := PackedInt32Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var bones := PackedInt32Array()
	var wts := PackedFloat32Array()
	## Per corner: the list of volumes near it (shared arrays), used by dress().
	var cand: Array = []

	func tri_count() -> int:
		return idx.size() / 3

	## Give every corner the same look and one bone.
	func fill(c: Color, spec: float, metal: float, kind: float, bone: int, ao := 1.0, flutter := 0.0) -> Surf:
		var m := v.size()
		col.resize(m)
		uv.resize(m)
		uv2.resize(m)
		bones.resize(m * 4)
		wts.resize(m * 4)
		for i in m:
			col[i] = Color(c.r, c.g, c.b, ao)
			uv[i] = Vector2(spec, metal)
			uv2[i] = Vector2(flutter, kind)
			bones[i * 4] = bone
			bones[i * 4 + 1] = 0
			bones[i * 4 + 2] = 0
			bones[i * 4 + 3] = 0
			wts[i * 4] = 1.0
			wts[i * 4 + 1] = 0.0
			wts[i * 4 + 2] = 0.0
			wts[i * 4 + 3] = 0.0
		return self

	## Move, turn and scale the whole piece.
	func xform(t: Transform3D) -> Surf:
		var nb := t.basis.inverse().transposed()
		var flip := t.basis.determinant() < 0.0
		for i in v.size():
			v[i] = t * v[i]
			n[i] = (nb * n[i]).normalized()
		if flip:
			var i := 0
			while i < idx.size():
				var tmp := idx[i + 1]
				idx[i + 1] = idx[i + 2]
				idx[i + 2] = tmp
				i += 3
		return self

	## A mirror image across x = 0 (bones go through `bone_map`, an int -> int Dictionary).
	func mirrored(bone_map: Dictionary = {}) -> Surf:
		var s := Surf.new()
		s.v = v.duplicate()
		s.n = n.duplicate()
		s.idx = idx.duplicate()
		s.col = col.duplicate()
		s.uv = uv.duplicate()
		s.uv2 = uv2.duplicate()
		s.bones = bones.duplicate()
		s.wts = wts.duplicate()
		for i in s.v.size():
			s.v[i].x = -s.v[i].x
			s.n[i].x = -s.n[i].x
		var i := 0
		while i < s.idx.size():
			var tmp := s.idx[i + 1]
			s.idx[i + 1] = s.idx[i + 2]
			s.idx[i + 2] = tmp
			i += 3
		for j in s.bones.size():
			s.bones[j] = bone_map.get(s.bones[j], s.bones[j])
		return s

	## Recolour with a function of (position, normal, old colour) -> Color.
	func repaint(fn: Callable) -> Surf:
		for i in v.size():
			col[i] = fn.call(v[i], n[i], col[i])
		return self


class Sculpt:
	const Self_ = preload("res://scripts/gfx/sculpt.gd")
	var prims: Array = []
	var _bones := PackedInt32Array([0])
	var _stops := PackedFloat32Array()
	var _ga := Vector3.ZERO
	var _gb := Vector3.UP
	var _tag := 0
	var _k := 0.04
	var _tau := 0.04
	var _skin := 1.0
	## Volumes are placed in this frame (identity = the character's own space).
	var _frame := Transform3D.IDENTITY
	var bin := 0.128
	var bins := {}
	var holes := 0
	const OFF := 4096

	# ---- settings for the volumes that follow

	func bone(b: int) -> Sculpt:
		_bones = PackedInt32Array([b])
		_stops = PackedFloat32Array()
		return self

	## Several bones spread from point `ga` to point `gb`: bones[i] is in full charge at stops[i].
	func bone_chain(bones_: Array, stops_: Array, ga: Vector3, gb: Vector3) -> Sculpt:
		_bones = PackedInt32Array(bones_)
		_stops = PackedFloat32Array(stops_)
		_ga = ga
		_gb = gb
		return self

	func tag(t: int) -> Sculpt:
		_tag = t
		return self

	func blend(k: float) -> Sculpt:
		_k = k
		return self

	func soft(tau: float) -> Sculpt:
		_tau = tau
		return self

	func skin(s: float) -> Sculpt:
		_skin = s
		return self

	## Place the volumes that follow in the space of a joint (or back in the character's with no argument).
	func frame(t := Transform3D.IDENTITY) -> Sculpt:
		_frame = t
		return self

	# ---- volumes

	func _push(p: Prim, llo: Vector3, lhi: Vector3) -> Prim:
		p.k = _k
		p.tau = _tau
		p.tag = _tag
		p.skin = _skin
		p.bones = _bones
		p.stops = _stops
		p.ga = _ga
		p.gb = _gb
		if p.use_xf:
			var fwd := p.inv.affine_inverse()
			var lo := Vector3(INF, INF, INF)
			var hi := -lo
			for c in 8:
				var q := fwd * Vector3(lhi.x if c & 1 else llo.x, lhi.y if c & 2 else llo.y, lhi.z if c & 4 else llo.z)
				lo = lo.min(q)
				hi = hi.max(q)
			p.lo = lo
			p.hi = hi
		else:
			p.lo = llo
			p.hi = lhi
		prims.append(p)
		return p

	func ball(c: Vector3, r: float) -> Prim:
		var p := Prim.new()
		p.type = Self_.BALL
		c = _frame * c
		p.a = c
		p.ra = r
		return _push(p, c - Vector3(r, r, r), c + Vector3(r, r, r))

	## Ellipsoid; `rot` is XYZ Euler angles.
	func ell(c: Vector3, radii: Vector3, rot := Vector3.ZERO) -> Prim:
		var p := Prim.new()
		p.type = Self_.ELL
		p.use_xf = true
		p.inv = (_frame * Transform3D(Basis.from_euler(rot, EULER_ORDER_XYZ), c)).affine_inverse()
		p.rad = radii
		return _push(p, -radii, radii)

	## Round cone from a (radius ra) to b (radius rb). `squash` flattens it (world axes, about its middle).
	func cone(a: Vector3, b: Vector3, ra: float, rb: float, squash := Vector3.ONE) -> Prim:
		var p := Prim.new()
		p.type = Self_.CONE
		if squash != Vector3.ONE:
			p.use_xf = true
			var o := (a + b) * 0.5
			var local := Transform3D(Basis.from_scale(squash), o)
			p.sc = minf(squash.x, minf(squash.y, squash.z))
			a = local.affine_inverse() * a
			b = local.affine_inverse() * b
			p.inv = (_frame * local).affine_inverse()
		else:
			a = _frame * a
			b = _frame * b
		p.a = a
		p.b = b
		p.ra = ra
		p.rb = rb
		p.ba = b - a
		p.l2 = maxf(p.ba.length_squared(), 1e-9)
		p.rr = ra - rb
		p.a2 = p.l2 - p.rr * p.rr
		p.il2 = 1.0 / p.l2
		var m := maxf(ra, rb)
		return _push(p, a.min(b) - Vector3(m, m, m), a.max(b) + Vector3(m, m, m))

	## Box with rounded edges; `half` is half its size, `rnd` the rounding, `rot` XYZ Euler angles.
	func box(c: Vector3, half: Vector3, rnd := 0.02, rot := Vector3.ZERO) -> Prim:
		var p := Prim.new()
		p.type = Self_.BOX
		p.use_xf = true
		p.inv = (_frame * Transform3D(Basis.from_euler(rot, EULER_ORDER_XYZ), c)).affine_inverse()
		p.rad = (half - Vector3(rnd, rnd, rnd)).max(Vector3(0.001, 0.001, 0.001))
		p.rnd = rnd
		return _push(p, -half, half)

	## Turn the last volume into a dent.
	func carve() -> Sculpt:
		prims[prims.size() - 1].add = false
		return self

	## Copy every volume from index `from` on, mirrored across x = 0.
	func mirror(from: int, bone_map: Dictionary = {}) -> Sculpt:
		var mx := Transform3D(Basis.from_scale(Vector3(-1, 1, 1)), Vector3.ZERO)
		var n := prims.size()
		for i in range(from, n):
			var s: Prim = prims[i]
			var p := Prim.new()
			p.type = s.type
			p.add = s.add
			p.k = s.k
			p.use_xf = s.use_xf
			p.inv = s.inv * mx if s.use_xf else s.inv
			p.sc = s.sc
			p.a = s.a
			p.b = s.b
			if not s.use_xf:
				p.a.x = -p.a.x
				p.b.x = -p.b.x
			p.ra = s.ra
			p.rb = s.rb
			p.rad = s.rad
			p.rnd = s.rnd
			p.ba = p.b - p.a
			p.l2 = s.l2
			p.rr = s.rr
			p.a2 = s.a2
			p.il2 = s.il2
			p.lo = Vector3(-s.hi.x, s.lo.y, s.lo.z)
			p.hi = Vector3(-s.lo.x, s.hi.y, s.hi.z)
			var bn := PackedInt32Array()
			for bb in s.bones:
				bn.append(bone_map.get(bb, bb))
			p.bones = bn
			p.stops = s.stops
			p.ga = Vector3(-s.ga.x, s.ga.y, s.ga.z)
			p.gb = Vector3(-s.gb.x, s.gb.y, s.gb.z)
			p.tau = s.tau
			p.tag = s.tag
			p.skin = s.skin
			prims.append(p)
		return self

	# ---- the field

	func _dist(pr: Prim, p: Vector3) -> float:
		var q := p
		if pr.use_xf:
			q = pr.inv * p
		var t := pr.type
		if t == 2:
			var pa := q - pr.a
			var y := pa.dot(pr.ba)
			var z := y - pr.l2
			var x2 := (pa * pr.l2 - pr.ba * y).length_squared()
			var y2 := y * y * pr.l2
			var z2 := z * z * pr.l2
			var kk := signf(pr.rr) * pr.rr * pr.rr * x2
			if signf(z) * pr.a2 * z2 > kk:
				return (sqrt(x2 + z2) * pr.il2 - pr.rb) * pr.sc
			if signf(y) * pr.a2 * y2 < kk:
				return (sqrt(x2 + y2) * pr.il2 - pr.ra) * pr.sc
			return ((sqrt(x2 * pr.a2 * pr.il2) + y * pr.rr) * pr.il2 - pr.ra) * pr.sc
		if t == 1:
			var k0 := (q / pr.rad).length()
			var k1 := (q / (pr.rad * pr.rad)).length()
			if k1 < 1e-6:
				return -minf(pr.rad.x, minf(pr.rad.y, pr.rad.z))
			return k0 * (k0 - 1.0) / k1
		if t == 0:
			return (q - pr.a).length() - pr.ra
		var d := q.abs() - pr.rad
		return d.max(Vector3.ZERO).length() + minf(maxf(d.x, maxf(d.y, d.z)), 0.0) - pr.rnd

	func eval(p: Vector3, cand: PackedInt32Array) -> float:
		var d := 1e9
		for ci in cand:
			var pr: Prim = prims[ci]
			var di := _dist(pr, p)
			var k := pr.k
			if pr.add:
				var h := k - absf(d - di)
				d = minf(d, di)
				if h > 0.0:
					d -= h * h * 0.25 / k
			else:
				di = -di
				var h := k - absf(d - di)
				d = maxf(d, di)
				if h > 0.0:
					d += h * h * 0.25 / k
		return d

	func _key(i: int, j: int, k: int) -> int:
		return (i + OFF) | ((j + OFF) << 20) | ((k + OFF) << 40)

	## Sort the volumes into boxes of `size` metres so that eval() only looks at the near ones.
	func rebin(size: float) -> void:
		if is_equal_approx(size, bin) and not bins.is_empty():
			return
		bin = size
		bins = {}
		for pi in prims.size():
			var pr: Prim = prims[pi]
			var m := pr.k + bin * 0.02
			var lo := ((pr.lo - Vector3(m, m, m)) / bin).floor()
			var hi := ((pr.hi + Vector3(m, m, m)) / bin).floor()
			for i in range(int(lo.x), int(hi.x) + 1):
				for j in range(int(lo.y), int(hi.y) + 1):
					for k in range(int(lo.z), int(hi.z) + 1):
						var key := _key(i, j, k)
						if not bins.has(key):
							bins[key] = PackedInt32Array()
						var arr: PackedInt32Array = bins[key]
						arr.append(pi)
						bins[key] = arr

	const _NONE := []

	func cands_at(p: Vector3) -> PackedInt32Array:
		if bins.is_empty():
			rebin(bin)
		var q := (p / bin).floor()
		var key := _key(int(q.x), int(q.y), int(q.z))
		if bins.has(key):
			return bins[key]
		return PackedInt32Array()

	## The field anywhere (negative inside).
	func value(p: Vector3) -> float:
		return eval(p, cands_at(p))

	## Outward direction of the surface near p.
	func grad(p: Vector3, e := 0.004) -> Vector3:
		var c := cands_at(p)
		var g := Vector3(1, -1, -1) * eval(p + Vector3(e, -e, -e), c) + Vector3(-1, -1, 1) * eval(p + Vector3(-e, -e, e), c) \
			+ Vector3(-1, 1, -1) * eval(p + Vector3(-e, e, -e), c) + Vector3(1, 1, 1) * eval(p + Vector3(e, e, e), c)
		if g.length_squared() < 1e-12:
			return Vector3.UP
		return g.normalized()

	## Slide a point onto the surface (it should start within a few centimetres of it).
	func snap(p: Vector3, iters := 4) -> Vector3:
		for it in iters:
			var d := value(p)
			if absf(d) < 0.0003:
				break
			p -= grad(p) * clampf(d, -0.05, 0.05)
		return p

	# ---- meshing

	## Surface nets with cells of `cell` metres. `regions` (Array of AABB) limits where it looks,
	## `keep` (Callable(Vector3) -> bool) decides triangle by triangle, by its middle.
	func mesh(cell: float, regions: Array = [], keep := Callable(), fac := 4) -> Surf:
		rebin(cell * fac)
		var s := Surf.new()
		var verts := PackedVector3Array()
		var vcand: Array = []
		var cell_vid := {}
		var node_val := {}
		var edges := PackedInt32Array()  # i, j, k, axis | flip << 2
		var n1 := fac + 1
		var loc := PackedFloat32Array()
		loc.resize(n1 * n1 * n1)
		var keys := bins.keys()
		keys.sort()
		var reach := bin * 0.8661 * 1.7
		for key: int in keys:
			var bi := (key & 0xfffff) - OFF
			var bj := ((key >> 20) & 0xfffff) - OFF
			var bk := ((key >> 40) & 0xfffff) - OFF
			var bmin := Vector3(bi, bj, bk) * bin
			if not regions.is_empty():
				var box := AABB(bmin, Vector3(bin, bin, bin))
				var hit := false
				for r: AABB in regions:
					if r.intersects(box):
						hit = true
						break
				if not hit:
					continue
			var cand: PackedInt32Array = bins[key]
			var dc := eval(bmin + Vector3(bin, bin, bin) * 0.5, cand)
			if absf(dc) > reach:
				continue
			var i0 := bi * fac
			var j0 := bj * fac
			var k0 := bk * fac
			var any_in := false
			var any_out := false
			for a in n1:
				for b in n1:
					for c in n1:
						var nk := _key(i0 + a, j0 + b, k0 + c)
						var val: float
						if node_val.has(nk):
							val = node_val[nk]
						else:
							val = eval(Vector3(i0 + a, j0 + b, k0 + c) * cell, cand)
							node_val[nk] = val
						loc[(a * n1 + b) * n1 + c] = val
						if val < 0.0:
							any_in = true
						else:
							any_out = true
			if not (any_in and any_out):
				continue
			for a in fac:
				for b in fac:
					for c in fac:
						var o := (a * n1 + b) * n1 + c
						var v000 := loc[o]
						var v001 := loc[o + 1]
						var v010 := loc[o + n1]
						var v011 := loc[o + n1 + 1]
						var v100 := loc[o + n1 * n1]
						var v101 := loc[o + n1 * n1 + 1]
						var v110 := loc[o + n1 * n1 + n1]
						var v111 := loc[o + n1 * n1 + n1 + 1]
						var ins := int(v000 < 0.0) + int(v001 < 0.0) + int(v010 < 0.0) + int(v011 < 0.0) + int(v100 < 0.0) + int(v101 < 0.0) + int(v110 < 0.0) + int(v111 < 0.0)
						if ins == 0 or ins == 8:
							continue
						# The corner of the mesh in this cell: the middle of where the surface crosses its edges.
						var sum := Vector3.ZERO
						var cnt := 0
						# x edges (index a)
						if (v000 < 0.0) != (v100 < 0.0):
							sum += Vector3(v000 / (v000 - v100), 0, 0)
							cnt += 1
						if (v001 < 0.0) != (v101 < 0.0):
							sum += Vector3(v001 / (v001 - v101), 0, 1)
							cnt += 1
						if (v010 < 0.0) != (v110 < 0.0):
							sum += Vector3(v010 / (v010 - v110), 1, 0)
							cnt += 1
						if (v011 < 0.0) != (v111 < 0.0):
							sum += Vector3(v011 / (v011 - v111), 1, 1)
							cnt += 1
						# y edges (index b)
						if (v000 < 0.0) != (v010 < 0.0):
							sum += Vector3(0, v000 / (v000 - v010), 0)
							cnt += 1
						if (v001 < 0.0) != (v011 < 0.0):
							sum += Vector3(0, v001 / (v001 - v011), 1)
							cnt += 1
						if (v100 < 0.0) != (v110 < 0.0):
							sum += Vector3(1, v100 / (v100 - v110), 0)
							cnt += 1
						if (v101 < 0.0) != (v111 < 0.0):
							sum += Vector3(1, v101 / (v101 - v111), 1)
							cnt += 1
						# z edges (index c)
						if (v000 < 0.0) != (v001 < 0.0):
							sum += Vector3(0, 0, v000 / (v000 - v001))
							cnt += 1
						if (v010 < 0.0) != (v011 < 0.0):
							sum += Vector3(0, 1, v010 / (v010 - v011))
							cnt += 1
						if (v100 < 0.0) != (v101 < 0.0):
							sum += Vector3(1, 0, v100 / (v100 - v101))
							cnt += 1
						if (v110 < 0.0) != (v111 < 0.0):
							sum += Vector3(1, 1, v110 / (v110 - v111))
							cnt += 1
						var ci := i0 + a
						var cj := j0 + b
						var ck := k0 + c
						cell_vid[_key(ci, cj, ck)] = verts.size()
						verts.append((Vector3(ci, cj, ck) + sum / float(cnt)) * cell)
						vcand.append(cand)
						if (v000 < 0.0) != (v100 < 0.0):
							edges.append_array([ci, cj, ck, 0 if v000 < 0.0 else 4])
						if (v000 < 0.0) != (v010 < 0.0):
							edges.append_array([ci, cj, ck, 1 if v000 < 0.0 else 5])
						if (v000 < 0.0) != (v001 < 0.0):
							edges.append_array([ci, cj, ck, 2 if v000 < 0.0 else 6])

		# Slide every corner onto the surface; its normal is the direction the field grows in.
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		var e := cell * 0.3
		var k1 := Vector3(1, -1, -1)
		var k2 := Vector3(-1, -1, 1)
		var k3 := Vector3(-1, 1, -1)
		var k4 := Vector3(1, 1, 1)
		for vi in verts.size():
			var p := verts[vi]
			var cand: PackedInt32Array = vcand[vi]
			var g := Vector3.UP
			for it in 2:
				var f1 := eval(p + k1 * e, cand)
				var f2 := eval(p + k2 * e, cand)
				var f3 := eval(p + k3 * e, cand)
				var f4 := eval(p + k4 * e, cand)
				g = (k1 * f1 + k2 * f2 + k3 * f3 + k4 * f4) / (4.0 * e)
				var gl := g.length_squared()
				if gl < 1e-8:
					break
				var f := eval(p, cand) if it == 1 else (f1 + f2 + f3 + f4) * 0.25
				var step := g * (f / gl)
				var sl := step.length()
				if sl > cell * 0.7:
					step *= cell * 0.7 / sl
				p -= step
				e = cell * 0.12
			e = cell * 0.3
			verts[vi] = p
			normals[vi] = g.normalized() if g.length_squared() > 1e-10 else Vector3.UP

		# Two triangles for every grid edge the surface crosses.
		var idx := PackedInt32Array()
		var n_e := edges.size() / 4
		for ei in n_e:
			var ci := edges[ei * 4]
			var cj := edges[ei * 4 + 1]
			var ck := edges[ei * 4 + 2]
			var ax := edges[ei * 4 + 3] & 3
			var flip := (edges[ei * 4 + 3] & 4) != 0
			var ka: int
			var kb: int
			var kc: int
			var kd: int
			if ax == 0:
				ka = _key(ci, cj - 1, ck - 1)
				kb = _key(ci, cj, ck - 1)
				kc = _key(ci, cj, ck)
				kd = _key(ci, cj - 1, ck)
			elif ax == 1:
				ka = _key(ci - 1, cj, ck - 1)
				kb = _key(ci - 1, cj, ck)
				kc = _key(ci, cj, ck)
				kd = _key(ci, cj, ck - 1)
			else:
				ka = _key(ci - 1, cj - 1, ck)
				kb = _key(ci, cj - 1, ck)
				kc = _key(ci, cj, ck)
				kd = _key(ci - 1, cj, ck)
			if not (cell_vid.has(ka) and cell_vid.has(kb) and cell_vid.has(kc) and cell_vid.has(kd)):
				holes += 1
				continue
			var va: int = cell_vid[ka]
			var vb: int = cell_vid[kb]
			var vc: int = cell_vid[kc]
			var vd: int = cell_vid[kd]
			if not keep.is_null():
				if not keep.call((verts[va] + verts[vb] + verts[vc] + verts[vd]) * 0.25):
					continue
			if flip:
				var tmp := vb
				vb = vd
				vd = tmp
			# Split along the shorter diagonal.
			if verts[va].distance_squared_to(verts[vc]) <= verts[vb].distance_squared_to(verts[vd]):
				idx.append_array([va, vb, vc, va, vc, vd])
			else:
				idx.append_array([va, vb, vd, vb, vc, vd])

		# Make sure every triangle is wound outward (by the normals), and drop unused corners.
		var used := PackedInt32Array()
		used.resize(verts.size())
		used.fill(-1)
		var out_idx := PackedInt32Array()
		var t := 0
		while t < idx.size():
			var a := idx[t]
			var b := idx[t + 1]
			var c := idx[t + 2]
			var gn := (verts[b] - verts[a]).cross(verts[c] - verts[a])
			if gn.length_squared() > 1e-14:
				if gn.dot(normals[a] + normals[b] + normals[c]) < 0.0:
					var tmp := b
					b = c
					c = tmp
				for q in [a, b, c]:
					if used[q] < 0:
						used[q] = s.v.size()
						s.v.append(verts[q])
						s.n.append(normals[q])
						s.cand.append(vcand[q])
					out_idx.append(used[q])
			t += 3
		s.idx = out_idx
		return s

	# ---- skin, shadow and paint

	## Bone weights at a point of the surface: [bones (4), weights (4)], and the share of every tag.
	func weights_at(p: Vector3, cand: PackedInt32Array, tagw: PackedFloat32Array, out_b: PackedInt32Array, out_w: PackedFloat32Array) -> void:
		var n := cand.size()
		var dmin := 1e9
		var ds := PackedFloat32Array()
		ds.resize(n)
		for i in n:
			var pr: Prim = prims[cand[i]]
			var d := _dist(pr, p)
			if pr.add:
				ds[i] = d
				if d < dmin:
					dmin = d
			else:
				# A dent counts where the surface is its wall.
				ds[i] = absf(d) + 1000.0
		var bw := {}
		tagw.fill(0.0)
		for i in n:
			var pr: Prim = prims[cand[i]]
			var w := exp(-(ds[i] - dmin) / pr.tau) if pr.add else exp(-(ds[i] - 1000.0) / 0.006) * 4.0
			if w < 0.002:
				continue
			if pr.tag < tagw.size():
				tagw[pr.tag] = maxf(tagw[pr.tag], w)
			w *= pr.skin
			if w <= 0.0 or not pr.add:
				continue
			var nb := pr.bones.size()
			if nb == 1:
				var b0 := pr.bones[0]
				bw[b0] = maxf(bw.get(b0, 0.0), w)
			else:
				var ab := pr.gb - pr.ga
				var tt := clampf((p - pr.ga).dot(ab) / ab.length_squared(), 0.0, 1.0)
				var seg := nb - 2
				for q in nb - 1:
					if tt <= pr.stops[q + 1]:
						seg = q
						break
				var u := clampf((tt - pr.stops[seg]) / maxf(pr.stops[seg + 1] - pr.stops[seg], 1e-6), 0.0, 1.0)
				u = u * u * (3.0 - 2.0 * u)
				var b0 := pr.bones[seg]
				var b1 := pr.bones[seg + 1]
				bw[b0] = maxf(bw.get(b0, 0.0), w * (1.0 - u))
				bw[b1] = maxf(bw.get(b1, 0.0), w * u)
		var tsum := 0.0
		for i in tagw.size():
			tsum += tagw[i]
		if tsum > 0.0:
			for i in tagw.size():
				tagw[i] /= tsum
		# The four strongest bones.
		for q in 4:
			var best := -1
			var bv := 0.0
			for b: int in bw:
				if bw[b] > bv:
					bv = bw[b]
					best = b
			out_b[q] = maxi(best, 0)
			out_w[q] = bv if best >= 0 else 0.0
			if best >= 0:
				bw.erase(best)
		var tot := out_w[0] + out_w[1] + out_w[2] + out_w[3]
		if tot <= 0.0:
			out_w[0] = 1.0
			tot = 1.0
		for q in 4:
			out_w[q] /= tot

	## How shut-in a point of the surface is, 0 (deep in a crease) to 1 (open).
	func ao_at(p: Vector3, n: Vector3, others: Array = []) -> float:
		var occ := 0.0
		for h: float in [0.03, 0.08, 0.16]:
			var q := p + n * h
			var d := value(q)
			for o in others:
				d = minf(d, o.value(q))
			occ += clampf(1.0 - d / h, 0.0, 1.0)
		return 1.0 - occ / 3.0

	## Fill in bones, shadow and paint for a surface made by mesh().
	## painter: Callable(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, out: Paint)
	func dress(s: Surf, painter: Callable, n_tags := 8, occluders: Array = [], ao_strength := 1.0) -> Surf:
		var m := s.v.size()
		s.col.resize(m)
		s.uv.resize(m)
		s.uv2.resize(m)
		s.bones.resize(m * 4)
		s.wts.resize(m * 4)
		var tagw := PackedFloat32Array()
		tagw.resize(n_tags)
		var ob := PackedInt32Array([0, 0, 0, 0])
		var ow := PackedFloat32Array([0, 0, 0, 0])
		var pt := Paint.new()
		for i in m:
			var p := s.v[i]
			var cand: PackedInt32Array = s.cand[i] if i < s.cand.size() else cands_at(p)
			weights_at(p, cand, tagw, ob, ow)
			for q in 4:
				s.bones[i * 4 + q] = ob[q]
				s.wts[i * 4 + q] = ow[q]
			var ao := lerpf(1.0, ao_at(p, s.n[i], occluders), ao_strength)
			pt.col = Color.WHITE
			pt.spec = 0.0
			pt.metal = 0.0
			pt.flutter = 0.0
			pt.kind = 0.0
			pt.ao = 1.0
			painter.call(p, s.n[i], tagw, ao, pt)
			s.col[i] = Color(pt.col.r, pt.col.g, pt.col.b, clampf(ao * pt.ao, 0.0, 1.0))
			s.uv[i] = Vector2(pt.spec, pt.metal)
			s.uv2[i] = Vector2(pt.flutter, pt.kind)
		return s

	## Bones for a surface that was not made by mesh() (a strap, a shell) but lies on this body.
	func bind(s: Surf) -> Surf:
		var m := s.v.size()
		s.bones.resize(m * 4)
		s.wts.resize(m * 4)
		var tagw := PackedFloat32Array()
		tagw.resize(8)
		var ob := PackedInt32Array([0, 0, 0, 0])
		var ow := PackedFloat32Array([0, 0, 0, 0])
		for i in m:
			var p := s.v[i]
			var q := snap(p, 2)
			weights_at(q, cands_at(q), tagw, ob, ow)
			for j in 4:
				s.bones[i * 4 + j] = ob[j]
				s.wts[i * 4 + j] = ow[j]
		return s


# ------------------------------------------------------------------ second skins and straps

## A second skin over the part of `src` where inside(p) < 0, lifted `thick` metres off it,
## with a rim all round. The new skin keeps the bones of what it lies on.
## paint: Callable(p, n, edge: float (inside(p), 0 at the rim), out: Paint)
## `bone` >= 0 makes the whole skin follow that one bone instead (a rigid plate).
## `rim` false leaves the wall round the edge out (thin trim lying on another skin).
static func shell(src: Surf, inside: Callable, thick: float, paint: Callable, sink := 0.004, bone := -1, rim := true) -> Surf:
	var out := Surf.new()
	var m := src.v.size()
	var sv := PackedFloat32Array()
	sv.resize(m)
	for i in m:
		sv[i] = inside.call(src.v[i])
	var vmap := {}   # source corner or cut edge -> new corner
	var edge_of := {}  # new corner -> true if it lies on the rim
	var pt := Paint.new()
	var rim_edges: Array = []
	var add_v := func(p: Vector3, n: Vector3, sval: float, b: Array, w: Array) -> int:
		var id := out.v.size()
		out.v.append(p + n * thick)
		out.n.append(n)
		pt.col = Color.WHITE
		pt.spec = 0.0
		pt.metal = 0.0
		pt.flutter = 0.0
		pt.kind = 0.0
		pt.ao = 1.0
		paint.call(p, n, sval, pt)
		out.col.append(Color(pt.col.r, pt.col.g, pt.col.b, pt.ao))
		out.uv.append(Vector2(pt.spec, pt.metal))
		out.uv2.append(Vector2(pt.flutter, pt.kind))
		for q in 4:
			out.bones.append(b[q])
			out.wts.append(w[q])
		return id
	var get_v := func(i: int) -> int:
		if vmap.has(i):
			return vmap[i]
		var b := [src.bones[i * 4], src.bones[i * 4 + 1], src.bones[i * 4 + 2], src.bones[i * 4 + 3]]
		var w := [src.wts[i * 4], src.wts[i * 4 + 1], src.wts[i * 4 + 2], src.wts[i * 4 + 3]]
		var id: int = add_v.call(src.v[i], src.n[i], sv[i], b, w)
		vmap[i] = id
		return id
	var get_cut := func(i: int, j: int) -> int:
		# i is inside, j is outside.
		var key := -(mini(i, j) * 2000003 + maxi(i, j)) - 1
		if vmap.has(key):
			return vmap[key]
		var t := sv[i] / (sv[i] - sv[j])
		var p := src.v[i].lerp(src.v[j], t)
		var n := src.n[i].lerp(src.n[j], t).normalized()
		# Bones: a blend of both ends, keeping the four strongest.
		var acc := {}
		for q in 4:
			var bi := src.bones[i * 4 + q]
			acc[bi] = acc.get(bi, 0.0) + src.wts[i * 4 + q] * (1.0 - t)
			var bj := src.bones[j * 4 + q]
			acc[bj] = acc.get(bj, 0.0) + src.wts[j * 4 + q] * t
		var b := [0, 0, 0, 0]
		var w := [0.0, 0.0, 0.0, 0.0]
		for q in 4:
			var best := -1
			var bv := 0.0
			for bb: int in acc:
				if acc[bb] > bv:
					bv = acc[bb]
					best = bb
			if best >= 0:
				b[q] = best
				w[q] = bv
				acc.erase(best)
		var tot: float = w[0] + w[1] + w[2] + w[3]
		for q in 4:
			w[q] /= maxf(tot, 1e-6)
		var id: int = add_v.call(p, n, 0.0, b, w)
		vmap[key] = id
		edge_of[id] = true
		return id
	var t := 0
	while t < src.idx.size():
		var tri := [src.idx[t], src.idx[t + 1], src.idx[t + 2]]
		t += 3
		var n_in := int(sv[tri[0]] < 0.0) + int(sv[tri[1]] < 0.0) + int(sv[tri[2]] < 0.0)
		if n_in == 0:
			continue
		if n_in == 3:
			out.idx.append_array([get_v.call(tri[0]), get_v.call(tri[1]), get_v.call(tri[2])])
			continue
		# Rotate so that the odd one out comes first.
		var r := 0
		for q in 3:
			var inside_q: bool = sv[tri[q]] < 0.0
			if (n_in == 1 and inside_q) or (n_in == 2 and not inside_q):
				r = q
		var a: int = tri[r]
		var b: int = tri[(r + 1) % 3]
		var c: int = tri[(r + 2) % 3]
		if n_in == 1:
			var va: int = get_v.call(a)
			var vab: int = get_cut.call(a, b)
			var vac: int = get_cut.call(a, c)
			out.idx.append_array([va, vab, vac])
			rim_edges.append([vab, vac])
		else:
			var vb: int = get_v.call(b)
			var vc: int = get_v.call(c)
			var vba: int = get_cut.call(b, a)
			var vca: int = get_cut.call(c, a)
			out.idx.append_array([vba, vb, vc, vba, vc, vca])
			rim_edges.append([vca, vba])
	# The rim: a wall from the lifted edge down to just under the surface below.
	var low := {}
	if not rim:
		rim_edges = []
	for e: Array in rim_edges:
		var pa := out.v[e[0]]
		var pb := out.v[e[1]]
		for q in 2:
			var id: int = e[q]
			if not low.has(id):
				var nid := out.v.size()
				out.v.append(out.v[id] - out.n[id] * (thick + sink))
				out.n.append(out.n[id])
				var cc := out.col[id]
				out.col.append(Color(cc.r * 0.6, cc.g * 0.6, cc.b * 0.6, cc.a * 0.6))
				out.uv.append(out.uv[id])
				out.uv2.append(out.uv2[id])
				for k in 4:
					out.bones.append(out.bones[id * 4 + k])
					out.wts.append(out.wts[id * 4 + k])
				low[id] = nid
		# Outward: away from the skin, across the edge.
		var side := (pb - pa).cross(out.n[e[0]] + out.n[e[1]])
		if side.length_squared() > 1e-12:
			side = side.normalized()
			for q in 2:
				var lid: int = low[e[q]]
				out.n[lid] = out.n[lid] + side * 2.0
				out.n[e[q]] = out.n[e[q]] + side * 0.6
		out.idx.append_array([e[0], low[e[0]], low[e[1]], e[0], low[e[1]], e[1]])
	for i in out.n.size():
		out.n[i] = out.n[i].normalized()
	if bone >= 0:
		for i in out.v.size():
			out.bones[i * 4] = bone
			out.wts[i * 4] = 1.0
			for q in range(1, 4):
				out.bones[i * 4 + q] = 0
				out.wts[i * 4 + q] = 0.0
	return out


## The part of `src` that no second skin hides: drops every triangle whose corners all lie
## at least `margin` inside one of the `covers` (Callables like shell()'s `inside`).
static func uncovered(src: Surf, covers: Array, margin := 0.012) -> Surf:
	var m := src.v.size()
	var hidden := PackedByteArray()
	hidden.resize(m)
	for i in m:
		for c: Callable in covers:
			if c.call(src.v[i]) < -margin:
				hidden[i] = 1
				break
	var out := Surf.new()
	var remap := PackedInt32Array()
	remap.resize(m)
	remap.fill(-1)
	var t := 0
	while t < src.idx.size():
		var a := src.idx[t]
		var b := src.idx[t + 1]
		var c := src.idx[t + 2]
		t += 3
		if hidden[a] == 1 and hidden[b] == 1 and hidden[c] == 1:
			continue
		for q in [a, b, c]:
			if remap[q] < 0:
				remap[q] = out.v.size()
				out.v.append(src.v[q])
				out.n.append(src.n[q])
				out.col.append(src.col[q])
				out.uv.append(src.uv[q])
				out.uv2.append(src.uv2[q])
				for j in 4:
					out.bones.append(src.bones[q * 4 + j])
					out.wts.append(src.wts[q * 4 + j])
			out.idx.append(remap[q])
	return out


## A flat blade along +Z from z0 to z1: diamond in section, tapering to a point over `tip`.
static func blade(z0: float, z1: float, half_w: float, half_t: float, tip: float) -> Surf:
	var s := Surf.new()
	var stations := [[z0, 1.0], [z1 - tip, 0.92], [z1 - tip * 0.35, 0.55], [z1, 0.02]]
	# Four flat faces, each with its own corners so the ridge stays crisp.
	for f in 4:
		var sx := 1.0 if (f == 0 or f == 3) else -1.0
		var sy := 1.0 if f < 2 else -1.0
		var nrm := Vector3(sx * half_t, sy * half_w, 0).normalized()
		var base := s.v.size()
		for st: Array in stations:
			s.v.append(Vector3(sx * half_w * st[1], 0, st[0]))
			s.v.append(Vector3(0, sy * half_t * st[1], st[0]))
			s.n.append(nrm)
			s.n.append(nrm)
		for i in stations.size() - 1:
			var a := base + i * 2
			s.idx.append_array([a, a + 1, a + 3, a, a + 3, a + 2])
	_fix_winding(s)
	return s


## A strap along `path` lying on `body` (a Sculpt): `width` across, `thick` proud of the skin.
## It follows the body's bones. `lift` raises the whole strap further off the skin.
static func ribbon(body, path: PackedVector3Array, width: float, thick: float, c: Color, spec: float, metal: float, kind: float,
		step := 0.055, lift := 0.0, closed := false, edge: Color = Color(0, 0, 0, 0)) -> Surf:
	# Resample evenly, sliding each point onto the body.
	var pts := PackedVector3Array()
	var n_seg := path.size() if closed else path.size() - 1
	for i in n_seg:
		var a := path[i]
		var b := path[(i + 1) % path.size()]
		var cnt := maxi(1, int(ceil(a.distance_to(b) / step)))
		for j in cnt:
			pts.append(body.snap(a.lerp(b, float(j) / cnt), 6))
	if not closed:
		pts.append(body.snap(path[path.size() - 1], 6))
	var s := Surf.new()
	var m := pts.size()
	var hw := width * 0.5
	var ec := edge if edge.a > 0.0 else Color(c.r * 0.72, c.g * 0.72, c.b * 0.72)
	# Cross-section: two feet on the skin, two shoulders, flat top (6 corners).
	for i in m:
		var prev := pts[(i - 1 + m) % m] if (closed or i > 0) else pts[i]
		var next := pts[(i + 1) % m] if (closed or i < m - 1) else pts[i]
		var tan := (next - prev).normalized()
		var up: Vector3 = body.grad(pts[i])
		up = (up - tan * up.dot(tan)).normalized()
		var side := tan.cross(up).normalized()
		var base := pts[i] + up * lift
		var prof := [[-hw, -0.004, -0.8, 0.2, 0.55], [-hw, thick * 0.6, -0.8, 0.6, 0.8], [-hw * 0.72, thick, -0.25, 1.0, 1.0],
			[hw * 0.72, thick, 0.25, 1.0, 1.0], [hw, thick * 0.6, 0.8, 0.6, 0.8], [hw, -0.004, 0.8, 0.2, 0.55]]
		for q: Array in prof:
			s.v.append(base + side * q[0] + up * q[1])
			s.n.append((side * q[2] + up * q[3]).normalized())
			var cc := c if absf(q[0]) < hw * 0.9 else ec
			s.col.append(Color(cc.r, cc.g, cc.b, q[4]))
			s.uv.append(Vector2(spec, metal))
			s.uv2.append(Vector2(0.0, kind))
	var rings := m if closed else m - 1
	for i in rings:
		var r0 := i * 6
		var r1 := ((i + 1) % m) * 6
		for q in 5:
			s.idx.append_array([r0 + q, r1 + q, r1 + q + 1, r0 + q, r1 + q + 1, r0 + q + 1])
	if not closed:
		# Blunt ends.
		for endi in [0, m - 1]:
			var r0: int = endi * 6
			for q in range(1, 5):
				if endi == 0:
					s.idx.append_array([r0, r0 + q + 1, r0 + q])
				else:
					s.idx.append_array([r0, r0 + q, r0 + q + 1])
	_fix_winding(s)
	# Bones from the body under the middle of the strap.
	s.bones.resize(s.v.size() * 4)
	s.wts.resize(s.v.size() * 4)
	var tagw := PackedFloat32Array()
	tagw.resize(8)
	var ob := PackedInt32Array([0, 0, 0, 0])
	var ow := PackedFloat32Array([0, 0, 0, 0])
	for i in m:
		body.weights_at(pts[i], body.cands_at(pts[i]), tagw, ob, ow)
		for q in 6:
			for j in 4:
				s.bones[(i * 6 + q) * 4 + j] = ob[j]
				s.wts[(i * 6 + q) * 4 + j] = ow[j]
	return s


## Flip any triangle that faces against its corners' normals.
static func _fix_winding(s: Surf) -> void:
	var t := 0
	while t < s.idx.size():
		var a := s.idx[t]
		var b := s.idx[t + 1]
		var c := s.idx[t + 2]
		var gn := (s.v[b] - s.v[a]).cross(s.v[c] - s.v[a])
		if gn.dot(s.n[a] + s.n[b] + s.n[c]) < 0.0:
			s.idx[t + 1] = c
			s.idx[t + 2] = b
		t += 3


# ------------------------------------------------------------------ turned and round parts

## Revolve a profile of [radius, y] points (bottom to top) around the Y axis, smooth-shaded.
## A profile point may carry a third number: 1 makes a hard crease there.
static func lathe(profile: Array, seg: int) -> Surf:
	var s := Surf.new()
	# Split the profile at creases so each run has its own normals.
	var runs: Array = []
	var cur: Array = []
	for i in profile.size():
		cur.append(profile[i])
		if profile[i].size() > 2 and profile[i][2] == 1 and i > 0 and i < profile.size() - 1:
			runs.append(cur)
			cur = [profile[i]]
	runs.append(cur)
	for run: Array in runs:
		var base := s.v.size()
		var m := run.size()
		for i in m:
			var r: float = run[i][0]
			var y: float = run[i][1]
			var p0: Array = run[maxi(i - 1, 0)]
			var p1: Array = run[mini(i + 1, m - 1)]
			var dr: float = p1[0] - p0[0]
			var dy: float = p1[1] - p0[1]
			# The outward normal of the profile, turned 90 degrees from its direction.
			var nr := dy
			var ny := -dr
			var nl := sqrt(nr * nr + ny * ny)
			if nl < 1e-9:
				nr = 1.0
				ny = 0.0
				nl = 1.0
			for j in seg + 1:
				var a := float(j) / seg * TAU
				s.v.append(Vector3(sin(a) * r, y, cos(a) * r))
				s.n.append(Vector3(sin(a) * nr / nl, ny / nl, cos(a) * nr / nl))
		for i in m - 1:
			for j in seg:
				var a := base + i * (seg + 1) + j
				var b := a + 1
				var c := a + seg + 1
				var d := c + 1
				if run[i][0] > 1e-6:
					s.idx.append_array([a, b, d] if run[i + 1][0] > 1e-6 else [a, b, c])
				if run[i + 1][0] > 1e-6:
					s.idx.append_array([a, d, c])
	_fix_winding(s)
	return s


static func sphere(r: float, seg := 12, rings := 8) -> Surf:
	var prof: Array = []
	for i in rings + 1:
		var a := -PI / 2.0 + PI * float(i) / rings
		prof.append([maxf(0.0, r * cos(a)) if (i > 0 and i < rings) else 0.0, r * sin(a)])
	var s := lathe(prof, seg)
	for i in s.v.size():
		s.n[i] = s.v[i].normalized()
	return s


## Ring around the Y axis.
static func torus(radius: float, tube: float, seg := 16, sides := 8) -> Surf:
	var s := Surf.new()
	for i in seg + 1:
		var a := float(i) / seg * TAU
		var c := Vector3(sin(a), 0, cos(a))
		for j in sides + 1:
			var b := float(j) / sides * TAU
			var nrm := c * cos(b) + Vector3.UP * sin(b)
			s.v.append(c * radius + nrm * tube)
			s.n.append(nrm)
	for i in seg:
		for j in sides:
			var a := i * (sides + 1) + j
			var b := a + sides + 1
			s.idx.append_array([a, b, b + 1, a, b + 1, a + 1])
	_fix_winding(s)
	return s


## A box with soft edges (normals blend across the bevels).
static func block(half: Vector3, bevel := 0.01) -> Surf:
	var s := Surf.new()
	var hb := half - Vector3(bevel, bevel, bevel)
	for face in 6:
		var ax := face / 2
		var sg := 1.0 if face % 2 == 0 else -1.0
		var u := (ax + 1) % 3
		var w := (ax + 2) % 3
		var base := s.v.size()
		for cu in [-1.0, 1.0]:
			for cw in [-1.0, 1.0]:
				var p := Vector3.ZERO
				p[ax] = sg * half[ax]
				p[u] = cu * hb[u]
				p[w] = cw * hb[w]
				var nn := Vector3.ZERO
				nn[ax] = sg
				nn[u] = cu * 0.35
				nn[w] = cw * 0.35
				s.v.append(p)
				s.n.append(nn.normalized())
		s.idx.append_array([base, base + 1, base + 3, base, base + 3, base + 2])
	# Bevel strips and corners: join the faces through shared positions.
	var key_of := {}
	for i in s.v.size():
		key_of[i] = (s.v[i] * 10000.0).round()
	for ax in 3:
		var u := (ax + 1) % 3
		var w := (ax + 2) % 3
		for su in [-1.0, 1.0]:
			for sw in [-1.0, 1.0]:
				# The edge along `ax` between the faces u = su and w = sw.
				var quad: Array = []
				for sa in [-1.0, 1.0]:
					var p := Vector3.ZERO
					p[ax] = sa * hb[ax]
					p[u] = su * half[u]
					p[w] = sw * hb[w]
					var q := Vector3.ZERO
					q[ax] = sa * hb[ax]
					q[u] = su * hb[u]
					q[w] = sw * half[w]
					quad.append(p)
					quad.append(q)
				var base := s.v.size()
				for p: Vector3 in quad:
					s.v.append(p)
					var nn := Vector3.ZERO
					nn[u] = su
					nn[w] = sw
					s.n.append(nn.normalized())
				s.idx.append_array([base, base + 1, base + 3, base, base + 3, base + 2])
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var base := s.v.size()
				var nn := Vector3(sx, sy, sz).normalized()
				s.v.append(Vector3(sx * half.x, sy * hb.y, sz * hb.z))
				s.v.append(Vector3(sx * hb.x, sy * half.y, sz * hb.z))
				s.v.append(Vector3(sx * hb.x, sy * hb.y, sz * half.z))
				for q in 3:
					s.n.append(nn)
				s.idx.append_array([base, base + 1, base + 2])
	_fix_winding(s)
	return s


## A tube of `r` metres along a path (free-standing, not on a body).
static func tube(path: PackedVector3Array, r: float, sides := 6, r_end := -1.0) -> Surf:
	var s := Surf.new()
	var m := path.size()
	var up := Vector3.UP
	for i in m:
		var tan := (path[mini(i + 1, m - 1)] - path[maxi(i - 1, 0)]).normalized()
		if absf(tan.dot(up)) > 0.95:
			up = Vector3.RIGHT
		var side := tan.cross(up).normalized()
		up = side.cross(tan).normalized()
		var rr := r if r_end < 0.0 else lerpf(r, r_end, float(i) / maxf(m - 1, 1))
		for j in sides + 1:
			var a := float(j) / sides * TAU
			var nrm := side * cos(a) + up * sin(a)
			s.v.append(path[i] + nrm * rr)
			s.n.append(nrm)
	for i in m - 1:
		for j in sides:
			var a := i * (sides + 1) + j
			var b := a + sides + 1
			s.idx.append_array([a, b, b + 1, a, b + 1, a + 1])
	_fix_winding(s)
	return s


# ------------------------------------------------------------------ putting it together

class Builder:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var bones := PackedInt32Array()
	var wts := PackedFloat32Array()
	var idx := PackedInt32Array()

	func add(s: Surf) -> Builder:
		var base := v.size()
		v.append_array(s.v)
		n.append_array(s.n)
		col.append_array(s.col)
		uv.append_array(s.uv)
		uv2.append_array(s.uv2)
		bones.append_array(s.bones)
		wts.append_array(s.wts)
		for i in s.idx:
			idx.append(base + i)
		assert(col.size() == v.size() and uv.size() == v.size() and uv2.size() == v.size() and bones.size() == v.size() * 4 and wts.size() == v.size() * 4,
			"a surface was added before it was painted and bound")
		return self

	func tri_count() -> int:
		return idx.size() / 3

	## Set the palette slot of every corner from index `from` on (see shaders/char.gdshader):
	## 0 = the painted colour as it is, 1..5 = the painted colour times that instance colour.
	func set_slot(from: int, slot_: int) -> void:
		slot.resize(v.size())
		for i in range(from, v.size()):
			slot[i] = slot_

	var slot := PackedByteArray()

	## The finished mesh. Rest positions ride along in CUSTOM0 for the shader's painted detail.
	## `skinned` false leaves the bones out (a rigid piece that hangs on a joint by itself).
	func build(skinned := true) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		var fmt := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(skinned), [], {}, fmt)
		return mesh

	## The finished mesh with blend shapes, one per name: `field` is a Callable(i: int, p: Vector3)
	## -> Vector3, how far the i-th shape at full weight moves the rest point p (exactly zero
	## where it does not reach). Normals turn with the field (its Jacobian, by small steps).
	## The shapes are stored whole ("normalized" mode), so weights from -1 to 1 all work.
	func build_morphed(names: Array, field: Callable, skinned := true) -> ArrayMesh:
		var arrays := _arrays(skinned)
		var shapes: Array = []
		var kept: Array = []  # names of the shapes that move something in this piece
		var h := 0.0012
		var nv := v.size()
		for mi in names.size():
			var pv := PackedVector3Array(v)
			var nn := PackedVector3Array(n)
			var moved := false
			for i in nv:
				var p := v[i]
				var d: Vector3 = field.call(mi, p)
				if d.length_squared() < 1e-14:
					continue
				moved = true
				var gx: Vector3 = (field.call(mi, p + Vector3(h, 0, 0)) - d) / h
				var gy: Vector3 = (field.call(mi, p + Vector3(0, h, 0)) - d) / h
				var gz: Vector3 = (field.call(mi, p + Vector3(0, 0, h)) - d) / h
				var j := Basis(Vector3(1, 0, 0) + gx, Vector3(0, 1, 0) + gy, Vector3(0, 0, 1) + gz)
				pv[i] = p + d
				if absf(j.determinant()) > 1e-5:
					nn[i] = (j.inverse().transposed() * n[i]).normalized()
			# A shape that moves nothing here (the face's keys on a cowl round the shoulders)
			# would only be a full copy of the piece: leave it out. Whoever sets it by name
			# finds no such shape and moves on.
			if not moved:
				continue
			var sa := []
			sa.resize(Mesh.ARRAY_MAX)
			sa[Mesh.ARRAY_VERTEX] = pv
			sa[Mesh.ARRAY_NORMAL] = nn
			shapes.append(sa)
			kept.append(names[mi])
		var mesh := ArrayMesh.new()
		mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
		for nm in kept:
			mesh.add_blend_shape(StringName(nm))
		var fmt := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes, {}, fmt)
		return mesh

	func _arrays(skinned: bool) -> Array:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = col
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		var c0 := PackedFloat32Array()
		c0.resize(v.size() * 4)
		for i in v.size():
			c0[i * 4] = v[i].x
			c0[i * 4 + 1] = v[i].y
			c0[i * 4 + 2] = v[i].z
			c0[i * 4 + 3] = float(slot[i]) if i < slot.size() else 0.0
		arrays[Mesh.ARRAY_CUSTOM0] = c0
		if skinned:
			arrays[Mesh.ARRAY_BONES] = bones
			arrays[Mesh.ARRAY_WEIGHTS] = wts
		# Godot's front faces wind the other way round.
		var gi := PackedInt32Array()
		gi.resize(idx.size())
		var t := 0
		while t < idx.size():
			gi[t] = idx[t]
			gi[t + 1] = idx[t + 2]
			gi[t + 2] = idx[t + 1]
			t += 3
		arrays[Mesh.ARRAY_INDEX] = gi
		return arrays
