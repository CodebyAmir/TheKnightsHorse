# The creatures of the wilds, sculpted in code: wolf, boar, deer, bear and the brigand.
# Use as:  const CreatureModels = preload("res://scripts/actors/creature_models.gd")
#
# Every creature is one smooth skinned mesh made with the kit in scripts/gfx/sculpt.gd, in
# the same painted style as Pudding and Sir Osric, and baked once by
# tools/build_creatures.gd into res://models/chars/<kind>.res (the game only loads those).
#
# The four-legged ones share one skeleton (QUAD_BONES); each kind gives the rest places of
# its joints (REST) and its own shapes and paint. scripts/survival/combat/creatures.gd
# builds its pivots from the same REST table, so the mesh and the joints always agree.
# The brigand is a person on the joints of scripts/actors/humanoid.gd (BIPED_BONES, the
# knight's skeleton); his weapons are rigid pieces hung on the wrist and the left hand.
#
# Space: Y up, facing +Z, metres, feet on y = 0, the creature's left is +X.
extends RefCounted

const S = preload("res://scripts/gfx/sculpt.gd")

const DIR := "res://models/chars/"
const KINDS := ["wolf", "boar", "deer", "bear", "brigand"]
## Rigid pieces (not skinned), each in the space of the joint it hangs on.
const PIECES := ["brigand_sword", "brigand_club", "brigand_buckler"]

## The shared skeleton of the four-legged: [name, parent].
const QUAD_BONES := [
	["body", ""], ["chest", "body"], ["neck", "chest"], ["head", "neck"], ["jaw", "head"], ["ear_l", "head"], ["ear_r", "head"],
	["fl_hip", "chest"], ["fl_knee", "fl_hip"], ["fl_ank", "fl_knee"],
	["fr_hip", "chest"], ["fr_knee", "fr_hip"], ["fr_ank", "fr_knee"],
	["hl_hip", "body"], ["hl_knee", "hl_hip"], ["hl_ank", "hl_knee"],
	["hr_hip", "body"], ["hr_knee", "hr_hip"], ["hr_ank", "hr_knee"],
	["tail0", "body"], ["tail1", "tail0"], ["tail2", "tail1"],
]

## The brigand's skeleton: the joints of a Humanoid (the knight's list).
const BIPED_BONES := [
	["hips", ""], ["torso", "hips"], ["head", "torso"],
	["shoulder_l", "torso"], ["elbow_l", "shoulder_l"], ["hand_l", "elbow_l"],
	["shoulder_r", "torso"], ["elbow_r", "shoulder_r"], ["hand_r", "elbow_r"], ["wrist_r", "hand_r"],
	["leg_l", "hips"], ["knee_l", "leg_l"], ["leg_r", "hips"], ["knee_r", "leg_r"],
]

## Where the joints of each four-legged kind rest (left side; the right is the mirror image).
## Legs: [hip, knee, ankle, toe]; tail: four points, the last is the tip.
const REST := {
	"wolf": {
		"body": Vector3(0, 0.68, -0.30), "chest": Vector3(0, 0.68, 0.16),
		"neck": Vector3(0, 0.76, 0.36), "head": Vector3(0, 0.93, 0.56), "jaw": Vector3(0, 0.893, 0.625),
		"ear": Vector3(0.062, 1.025, 0.585),
		"fl": [Vector3(0.12, 0.60, 0.26), Vector3(0.12, 0.37, 0.20), Vector3(0.12, 0.10, 0.24), Vector3(0.12, 0.0, 0.32)],
		"hl": [Vector3(0.11, 0.65, -0.38), Vector3(0.125, 0.42, -0.27), Vector3(0.115, 0.16, -0.45), Vector3(0.115, 0.0, -0.37)],
		"tail": [Vector3(0, 0.73, -0.52), Vector3(0, 0.62, -0.67), Vector3(0, 0.49, -0.78), Vector3(0, 0.34, -0.84)],
	},
	"boar": {
		"body": Vector3(0, 0.60, -0.30), "chest": Vector3(0, 0.62, 0.14),
		"neck": Vector3(0, 0.68, 0.34), "head": Vector3(0, 0.68, 0.48), "jaw": Vector3(0, 0.575, 0.57),
		"ear": Vector3(0.10, 0.80, 0.49),
		"fl": [Vector3(0.14, 0.46, 0.25), Vector3(0.145, 0.27, 0.24), Vector3(0.145, 0.085, 0.26), Vector3(0.145, 0.0, 0.30)],
		"hl": [Vector3(0.13, 0.50, -0.46), Vector3(0.145, 0.32, -0.38), Vector3(0.14, 0.11, -0.50), Vector3(0.14, 0.0, -0.46)],
		"tail": [Vector3(0, 0.70, -0.70), Vector3(0, 0.62, -0.75), Vector3(0, 0.53, -0.78), Vector3(0, 0.45, -0.79)],
	},
	"deer": {
		"body": Vector3(0, 0.90, -0.32), "chest": Vector3(0, 0.92, 0.14),
		"neck": Vector3(0, 1.00, 0.30), "head": Vector3(0, 1.46, 0.50), "jaw": Vector3(0, 1.435, 0.57),
		"ear": Vector3(0.062, 1.535, 0.50),
		"fl": [Vector3(0.115, 0.83, 0.23), Vector3(0.12, 0.50, 0.19), Vector3(0.12, 0.13, 0.22), Vector3(0.12, 0.0, 0.26)],
		"hl": [Vector3(0.11, 0.88, -0.48), Vector3(0.125, 0.63, -0.36), Vector3(0.115, 0.34, -0.58), Vector3(0.115, 0.0, -0.53)],
		"tail": [Vector3(0, 1.00, -0.65), Vector3(0, 0.94, -0.71), Vector3(0, 0.87, -0.73), Vector3(0, 0.81, -0.74)],
	},
	"bear": {
		"body": Vector3(0, 1.00, -0.50), "chest": Vector3(0, 1.04, 0.20),
		"neck": Vector3(0, 1.12, 0.54), "head": Vector3(0, 1.14, 0.80), "jaw": Vector3(0, 1.04, 0.90),
		"ear": Vector3(0.14, 1.31, 0.79),
		"fl": [Vector3(0.25, 0.88, 0.36), Vector3(0.26, 0.50, 0.32), Vector3(0.26, 0.13, 0.38), Vector3(0.26, 0.0, 0.52)],
		"hl": [Vector3(0.23, 0.92, -0.70), Vector3(0.25, 0.56, -0.56), Vector3(0.24, 0.15, -0.78), Vector3(0.24, 0.0, -0.58)],
		"tail": [Vector3(0, 1.14, -1.04), Vector3(0, 1.09, -1.10), Vector3(0, 1.03, -1.12), Vector3(0, 0.98, -1.13)],
	},
}

## Mesh cells (body, legs, head) and the height below which the finer leg pass takes over.
const CELLS := {
	"wolf": [0.022, 0.0135, 0.011, 0.40],
	"boar": [0.026, 0.016, 0.014, 0.34],
	"deer": [0.024, 0.0125, 0.012, 0.62],
	"bear": [0.036, 0.022, 0.019, 0.62],
}

# Paint tags.
const T_COAT := 0
const T_HAIR := 1
const T_NOSE := 2
const T_HOOF := 3
const T_MOUTH := 4
const T_SOCKET := 5
const T_EAR_IN := 6
const T_PALE := 7

# Tags of the brigand.
const T_JERKIN := 0
const T_SKIN := 1
const T_HOOD := 2
const T_MASK := 3
const T_PANTS := 4
const T_BOOT := 5
const T_SOLE := 6
const T_SLEEVE := 7

## Set by tools/build_creatures.gd so that making an actor does not load anything.
static var no_mesh := false
static var _cache := {}


static func bi(name: String) -> int:
	for i in QUAD_BONES.size():
		if QUAD_BONES[i][0] == name:
			return i
	push_error("no bone " + name)
	return 0


static func bb(name: String) -> int:
	for i in BIPED_BONES.size():
		if BIPED_BONES[i][0] == name:
			return i
	push_error("no bone " + name)
	return 0


static func path_of(piece: String) -> String:
	return DIR + piece + ".res"


## Left bones -> right bones, for mirroring.
static func _lr() -> Dictionary:
	var lr := {}
	for pre in ["_hip", "_knee", "_ank"]:
		lr[bi("fl" + pre)] = bi("fr" + pre)
		lr[bi("hl" + pre)] = bi("hr" + pre)
	lr[bi("ear_l")] = bi("ear_r")
	return lr


## The baked mesh of a kind or piece, or (slowly) a freshly sculpted one if it is missing.
static func mesh_for(kind: String) -> ArrayMesh:
	if no_mesh:
		return null
	if _cache.has(kind):
		return _cache[kind]
	var m = null
	if ResourceLoader.exists(path_of(kind)):
		m = load(path_of(kind))
	if not (m is ArrayMesh):
		push_warning("%s model is not baked: sculpting it now (run tools/build_creatures.gd)" % kind)
		if kind in PIECES:
			m = build_piece(kind)
		else:
			m = build(kind, 0.7)
	_cache[kind] = m
	return m


static func build(kind: String, quality := 1.0) -> ArrayMesh:
	if kind == "brigand":
		return _build_brigand(quality)
	return _build_quad(kind, quality)


static func build_piece(piece: String) -> ArrayMesh:
	match piece:
		"brigand_sword":
			return _sword()
		"brigand_club":
			return _club()
		"brigand_buckler":
			return _buckler()
	return null


# ------------------------------------------------------------------ shared parts

## One left leg from the joints of REST (hip, knee, ankle, toe).
## r: [top of the limb, at the knee, above the ankle, the foot]; foot: "paw" | "hoof" | "bear".
static func _leg(sc: S.Sculpt, j: Array, pre: String, r: Array, foot: String) -> void:
	var hip: Vector3 = j[0]
	var knee: Vector3 = j[1]
	var ank: Vector3 = j[2]
	var toe: Vector3 = j[3]
	var r0: float = r[0]
	var r1: float = r[1]
	var r2: float = r[2]
	var r3: float = r[3]
	sc.tag(T_COAT).bone(bi(pre + "_hip")).blend(r0 * 0.7).soft(r0 * 0.45)
	sc.cone(hip + Vector3(0, r0 * 0.4, 0), knee, r0, r1)
	sc.bone(bi(pre + "_knee")).blend(r1 * 0.55).soft(r1 * 0.5)
	sc.ball(knee, r1 * 0.98)
	sc.cone(knee, ank + Vector3(0, r2 * 0.4, 0), r1 * 0.86, r2)
	sc.bone(bi(pre + "_ank")).blend(r2 * 0.5).soft(r2 * 0.45)
	sc.ball(ank, r2 * 1.06)
	var fwd := Vector3(0, 0, signf(toe.z - ank.z + 0.0001))
	match foot:
		"paw":
			sc.cone(ank, Vector3(toe.x, r3 * 0.55, toe.z - fwd.z * r3 * 0.6), r2 * 0.95, r3 * 0.75)
			sc.ell(Vector3(toe.x, r3 * 0.5, toe.z - fwd.z * r3 * 0.35), Vector3(r3 * 0.85, r3 * 0.55, r3 * 1.05))
			sc.blend(r3 * 0.25)
			for k in 4:
				var a := (k - 1.5) * 0.42
				sc.ball(Vector3(toe.x + sin(a) * r3 * 0.62, r3 * 0.36, toe.z + fwd.z * (cos(a) * r3 * 0.55 - r3 * 0.05)), r3 * 0.33)
		"bear":
			sc.cone(ank, Vector3(toe.x, r3 * 0.6, toe.z - fwd.z * r3 * 0.8), r2 * 1.0, r3 * 0.85)
			sc.ell(Vector3(toe.x, r3 * 0.5, toe.z - fwd.z * r3 * 0.55), Vector3(r3 * 0.95, r3 * 0.55, r3 * 1.25))
			sc.blend(r3 * 0.2)
			for k in 5:
				var a := (k - 2.0) * 0.36
				sc.ball(Vector3(toe.x + sin(a) * r3 * 0.75, r3 * 0.38, toe.z + fwd.z * (cos(a) * r3 * 0.6)), r3 * 0.3)
			sc.tag(T_HOOF).blend(r3 * 0.1)
			for k in 5:
				var a := (k - 2.0) * 0.36
				var base := Vector3(toe.x + sin(a) * r3 * 0.8, r3 * 0.34, toe.z + fwd.z * (cos(a) * r3 * 0.75))
				sc.cone(base, base + Vector3(sin(a) * 0.02, -r3 * 0.28, fwd.z * r3 * 0.45), r3 * 0.13, r3 * 0.03)
		"hoof":
			sc.cone(ank, Vector3(toe.x, r3 * 1.5, (ank.z + toe.z) * 0.5), r2, r3 * 0.85)
			sc.tag(T_HOOF).blend(r3 * 0.25)
			sc.cone(Vector3(toe.x, r3 * 1.45, (ank.z * 0.4 + toe.z * 0.6)), Vector3(toe.x, 0.0, toe.z), r3 * 0.78, r3)
			# The cleft between the two toes.
			sc.skin(0.0).blend(0.006)
			sc.box(Vector3(toe.x, r3 * 0.4, toe.z + fwd.z * r3), Vector3(0.006, r3 * 0.6, r3 * 0.7), 0.003)
			sc.carve()
			sc.skin(1.0)
	# A flat sole.
	sc.tag(T_HOOF if foot == "hoof" else T_COAT).blend(0.01).skin(0.0)
	sc.box(Vector3(toe.x, -0.1, toe.z), Vector3(0.3, 0.1, 0.35), 0.0)
	sc.carve()
	sc.skin(1.0).tag(T_COAT)


## An eye: a dark ball with the iris facing `out_dir`, and a glint.
static func _eye(out: S.Builder, c: Vector3, r: float, out_dir: Vector3, iris: Color, bone: int) -> void:
	var od := out_dir.normalized()
	var ball := S.sphere(r, 12, 8)
	ball.fill(S.hex(0x1a120c), 1.0, 0.0, S.K_EYE, bone)
	ball.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		var d := p.normalized().dot(od)
		var c2 := S.mixc(S.hex(0x140d0a), iris, S.ss(0.25, 0.6, d))
		c2 = S.mixc(c2, S.hex(0x0a0706), S.ss(0.84, 0.93, d))
		return Color(c2.r, c2.g, c2.b, old.a))
	ball.xform(Transform3D(Basis.IDENTITY, c))
	out.add(ball)
	var glint := S.sphere(r * 0.24, 6, 4)
	glint.fill(Color(1, 1, 1), 0.0, 0.0, S.K_EYE, bone)
	glint.xform(Transform3D(Basis.IDENTITY, c + (od + Vector3(0, 0.7, 0.35)).normalized() * r * 0.88))
	out.add(glint)


## A tapering horn, tusk or antler tine along a path.
static func _horn(out: S.Builder, path: Array, r0: float, r1: float, c0: Color, c1: Color, bone: int) -> void:
	var pts := PackedVector3Array()
	# A smooth curve through the points.
	var n := path.size()
	for i in n - 1:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i + 1]
		var pa: Vector3 = path[maxi(i - 1, 0)]
		var pb: Vector3 = path[mini(i + 2, n - 1)]
		for k in 4:
			var t := k / 4.0
			pts.append(_catmull(pa, a, b, pb, t))
	pts.append(path[n - 1])
	var tb := S.tube(pts, r0, 7, r1)
	tb.fill(c0, 0.45, 0.0, S.K_HORN, bone)
	var tot := pts.size()
	for i in tb.v.size():
		var ring := i / 8
		var t := float(ring) / maxf(tot - 1, 1)
		var c := S.mixc(c0, c1, S.ss(0.2, 1.0, t))
		tb.col[i] = Color(c.r, c.g, c.b, 1.0)
	# A rounded cap at the tip.
	out.add(tb)
	var cap := S.sphere(maxf(r1, 0.003), 6, 4)
	cap.fill(c1, 0.45, 0.0, S.K_HORN, bone)
	cap.xform(Transform3D(Basis.IDENTITY, path[n - 1]))
	out.add(cap)


static func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


# ------------------------------------------------------------------ the four-legged: putting one together

static func _build_quad(kind: String, quality: float) -> ArrayMesh:
	var t0 := Time.get_ticks_msec()
	var R: Dictionary = REST[kind]
	var sc: S.Sculpt
	match kind:
		"wolf": sc = _wolf()
		"boar": sc = _boar()
		"deer": sc = _deer()
		"bear": sc = _bear()
	var cells: Array = CELLS[kind]
	var painter := func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
		match kind:
			"wolf": _paint_wolf(p, n, tagw, ao, o)
			"boar": _paint_boar(p, n, tagw, ao, o)
			"deer": _paint_deer(p, n, tagw, ao, o)
			"bear": _paint_bear(p, n, tagw, ao, o)
	# Three overlapping passes over the same shape: the body, finer legs, a finer head.
	var head: Vector3 = R.head
	var neck: Vector3 = R.neck
	var ax := (head - neck).normalized()
	var hp := head - ax * 0.05
	var head_side := func(p: Vector3) -> float:
		return (p - hp).dot(ax)
	var leg_cut: float = cells[3]
	var out := S.Builder.new()
	var body := sc.mesh(cells[0] / quality, [], func(p: Vector3) -> bool:
		return p.y > leg_cut and head_side.call(p) < 0.0)
	sc.dress(body, painter)
	var legs := sc.mesh(cells[1] / quality, [AABB(Vector3(-1.0, -0.1, -1.6), Vector3(2.0, leg_cut + 0.2, 3.2))], func(p: Vector3) -> bool:
		return p.y < leg_cut + 0.012 and head_side.call(p) < 0.0)
	sc.dress(legs, painter)
	var hb := AABB(head - Vector3(0.5, 0.45, 0.35), Vector3(1.0, 0.9, 1.0))
	var hd := sc.mesh(cells[2] / quality, [hb], func(p: Vector3) -> bool:
		return head_side.call(p) > -0.02)
	sc.dress(hd, painter)
	out.add(body).add(legs).add(hd)
	_quad_extras(kind, out, sc)
	print("  %s: %d triangles, %d corners, %d ms (%d holes)" % [kind, out.tri_count(), out.v.size(), Time.get_ticks_msec() - t0, sc.holes])
	return out.build()


## Eyes, tusks, antlers.
static func _quad_extras(kind: String, out: S.Builder, sc: S.Sculpt) -> void:
	var b_head := bi("head")
	match kind:
		"wolf":
			for s in [1.0, -1.0]:
				_eye(out, Vector3(s * 0.053, 0.978, 0.714), 0.0165, Vector3(s * 0.72, 0.15, 0.68), S.hex(0xe8a632), b_head)
		"boar":
			for s in [1.0, -1.0]:
				_eye(out, Vector3(s * 0.1, 0.735, 0.615), 0.014, Vector3(s * 0.8, 0.15, 0.55), S.hex(0x6a3a1a), b_head)
				_horn(out, [Vector3(s * 0.05, 0.54, 0.76), Vector3(s * 0.085, 0.565, 0.80), Vector3(s * 0.11, 0.625, 0.795), Vector3(s * 0.112, 0.675, 0.765)],
					0.019, 0.004, S.hex(0xd8ccb0), S.hex(0xf4ecd8), bi("jaw"))
		"deer":
			for s in [1.0, -1.0]:
				_eye(out, Vector3(s * 0.058, 1.505, 0.585), 0.021, Vector3(s * 0.85, 0.1, 0.45), S.hex(0x5a3018), b_head)
				var bone_c := S.hex(0xc9b28a)
				var tip_c := S.hex(0xf2e8d2)
				var beam := [Vector3(s * 0.035, 1.56, 0.515), Vector3(s * 0.085, 1.68, 0.47), Vector3(s * 0.15, 1.8, 0.47), Vector3(s * 0.175, 1.92, 0.54)]
				_horn(out, beam, 0.02, 0.006, bone_c, tip_c, b_head)
				_horn(out, [Vector3(s * 0.05, 1.6, 0.505), Vector3(s * 0.065, 1.65, 0.57), Vector3(s * 0.07, 1.68, 0.62)], 0.012, 0.004, bone_c, tip_c, b_head)
				_horn(out, [Vector3(s * 0.088, 1.685, 0.47), Vector3(s * 0.115, 1.76, 0.54), Vector3(s * 0.125, 1.81, 0.59)], 0.013, 0.004, bone_c, tip_c, b_head)
				_horn(out, [Vector3(s * 0.145, 1.79, 0.47), Vector3(s * 0.20, 1.85, 0.43), Vector3(s * 0.235, 1.9, 0.41)], 0.012, 0.004, bone_c, tip_c, b_head)
		"bear":
			for s in [1.0, -1.0]:
				_eye(out, Vector3(s * 0.088, 1.205, 1.005), 0.018, Vector3(s * 0.6, 0.1, 0.8), S.hex(0x3a2210), b_head)


# ------------------------------------------------------------------ wolf

static func _wolf() -> S.Sculpt:
	var R: Dictionary = REST.wolf
	var sc := S.Sculpt.new()
	# ---- trunk: a deep chest, a tucked-up waist, lean quarters
	sc.tag(T_COAT).blend(0.10).soft(0.07)
	sc.bone_chain([bi("body"), bi("chest")], [0.0, 1.0], R.body, R.chest)
	sc.ell(Vector3(0, 0.632, 0.19), Vector3(0.162, 0.21, 0.215))          # chest
	sc.ell(Vector3(0, 0.71, -0.08), Vector3(0.122, 0.125, 0.20))          # waist
	sc.ell(Vector3(0, 0.69, -0.33), Vector3(0.132, 0.14, 0.165))          # quarters
	sc.ell(Vector3(0, 0.78, 0.12), Vector3(0.11, 0.075, 0.20))            # back over the shoulders
	var m0 := sc.prims.size()
	sc.bone(bi("fl_hip")).blend(0.07).soft(0.06)
	sc.ell(Vector3(0.10, 0.60, 0.245), Vector3(0.062, 0.135, 0.092), Vector3(0.25, 0, 0))   # shoulder
	sc.bone(bi("hl_hip")).blend(0.08)
	sc.ell(Vector3(0.088, 0.585, -0.345), Vector3(0.07, 0.15, 0.118), Vector3(0.22, 0, 0))  # thigh
	_leg(sc, R.fl, "fl", [0.062, 0.044, 0.033, 0.056], "paw")
	_leg(sc, R.hl, "hl", [0.068, 0.045, 0.033, 0.056], "paw")
	sc.mirror(m0, _lr())
	# ---- neck
	sc.tag(T_COAT).blend(0.08).soft(0.08)
	sc.bone_chain([bi("chest"), bi("neck"), bi("head")], [0.0, 0.45, 1.0], Vector3(0, 0.72, 0.28), Vector3(0, 0.96, 0.60))
	sc.cone(Vector3(0, 0.73, 0.30), Vector3(0, 0.915, 0.57), 0.12, 0.08, Vector3(0.85, 1, 1))
	# ---- the ruff: thick fur over the neck and chest, in soft pointed tufts
	sc.tag(T_HAIR).blend(0.085).soft(0.07)
	sc.ell(Vector3(0, 0.80, 0.39), Vector3(0.165, 0.165, 0.145), Vector3(-0.5, 0, 0))
	var m1 := sc.prims.size()
	sc.cone(Vector3(0.10, 0.74, 0.44), Vector3(0.14, 0.58, 0.40), 0.06, 0.014)
	sc.cone(Vector3(0.07, 0.92, 0.43), Vector3(0.09, 0.91, 0.27), 0.05, 0.012)
	sc.mirror(m1)
	sc.cone(Vector3(0, 0.69, 0.47), Vector3(0, 0.50, 0.40), 0.072, 0.016)   # throat
	sc.cone(Vector3(0, 0.60, 0.40), Vector3(0, 0.44, 0.30), 0.06, 0.012)    # chest tuft
	sc.cone(Vector3(0, 0.945, 0.46), Vector3(0, 0.90, 0.24), 0.05, 0.01)    # hackles
	# ---- head (bone head): skull, a long muzzle, a black nose
	sc.bone(bi("head")).tag(T_COAT).blend(0.04).soft(0.03)
	sc.ell(Vector3(0, 0.965, 0.605), Vector3(0.096, 0.09, 0.10))           # skull
	sc.cone(Vector3(0, 0.94, 0.68), Vector3(0, 0.906, 0.88), 0.064, 0.036, Vector3(0.95, 0.85, 1))  # muzzle
	sc.ell(Vector3(0, 0.99, 0.675), Vector3(0.08, 0.042, 0.05))            # brow
	var m2 := sc.prims.size()
	sc.ell(Vector3(0.064, 0.925, 0.64), Vector3(0.05, 0.05, 0.056))        # cheek
	sc.tag(T_HAIR).blend(0.035)
	sc.cone(Vector3(0.075, 0.915, 0.61), Vector3(0.14, 0.86, 0.56), 0.04, 0.01)    # cheek tuft
	sc.mirror(m2)
	sc.tag(T_NOSE).blend(0.016)
	sc.ell(Vector3(0, 0.914, 0.888), Vector3(0.028, 0.022, 0.023))
	# The lower jaw.
	sc.bone(bi("jaw")).tag(T_COAT).blend(0.03)
	sc.cone(Vector3(0, 0.88, 0.65), Vector3(0, 0.875, 0.845), 0.046, 0.026, Vector3(1, 0.72, 1))
	# Dents: mouth line, eye sockets, nostrils.
	sc.bone(bi("head")).tag(T_MOUTH).blend(0.01).skin(0.0)
	sc.ell(Vector3(0, 0.892, 0.79), Vector3(0.054, 0.005, 0.105), Vector3(-0.08, 0, 0))
	sc.carve()
	var m3 := sc.prims.size()
	sc.tag(T_SOCKET).blend(0.012)
	sc.ball(Vector3(0.054, 0.978, 0.712), 0.021)
	sc.carve()
	sc.tag(T_NOSE).blend(0.006)
	sc.ball(Vector3(0.013, 0.914, 0.911), 0.0075)
	sc.carve()
	sc.mirror(m3)
	sc.skin(1.0)
	# ---- ears (bone ear_l / ear_r)
	for s in [1.0, -1.0]:
		var e := Vector3(R.ear.x * s, R.ear.y, R.ear.z)
		sc.bone(bi("ear_l") if s > 0.0 else bi("ear_r")).tag(T_COAT).blend(0.025).soft(0.02)
		sc.cone(e + Vector3(0, -0.02, 0), e + Vector3(s * 0.035, 0.16, -0.02), 0.052, 0.007, Vector3(1, 1, 0.42))
		sc.tag(T_EAR_IN).blend(0.01).skin(0.0)
		sc.cone(e + Vector3(s * 0.002, 0.01, 0.019), e + Vector3(s * 0.03, 0.135, 0.0), 0.032, 0.004, Vector3(1, 1, 0.38))
		sc.carve()
		sc.skin(1.0)
	# ---- tail: a full brush
	var tp: Array = R.tail
	sc.tag(T_HAIR).blend(0.045).soft(0.05)
	var radii := [0.045, 0.078, 0.082, 0.016]
	for i in 3:
		sc.bone(bi("tail%d" % i))
		sc.cone(tp[i], tp[i + 1], radii[i], radii[i + 1], Vector3(0.9, 1, 0.9))
	return sc


static func _paint_wolf(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
	var noise := S.fbm3(p * 7.0)
	var grey := S.hex(0x8f8882)
	var dark := S.hex(0x423d3b)
	var cream := S.hex(0xeadfca)
	var warm := S.hex(0xa68b6c)
	var c := grey
	# A dark saddle along the back, the top of the neck and the tail.
	var top := S.ss(0.15, 0.75, n.y) * S.ss(0.56, 0.74, p.y)
	c = S.mixc(c, warm, S.ss(0.35, 0.95, absf(n.x)) * S.ss(0.78, 0.55, p.y) * 0.45)
	c = S.mixc(c, dark, top * 0.8)
	# Pale underneath: the belly, the inside of the legs, the throat, the cheeks.
	var under := S.ss(-0.05, -0.55, n.y) * S.ss(0.78, 0.6, p.y)
	under = maxf(under, S.ss(0.075, 0.03, absf(p.x)) * S.ss(0.66, 0.5, p.y) * S.ss(-0.4, 0.25, p.z))
	under = maxf(under, S.ss(0.2, 0.7, n.z) * S.ss(0.82, 0.7, p.y) * S.ss(0.36, 0.44, p.z))   # throat and chest
	under = maxf(under, S.ss(0.92, 0.88, p.y) * S.ss(0.62, 0.7, p.z) * S.ss(0.0, -0.5, n.y))     # under the muzzle
	c = S.mixc(c, cream, clampf(under, 0.0, 1.0) * 0.9)
	# Paler legs below the elbow, the muzzle and around the eyes.
	c = S.mixc(c, S.hex(0xc9c3b8), S.ss(0.36, 0.2, p.y) * 0.6)
	c = S.mixc(c, S.hex(0xdad2c4), S.ss(0.70, 0.80, p.z) * S.ss(0.84, 0.96, p.y) * 0.55)
	# A dark tip to the tail and dark backs to the ears.
	c = S.mixc(c, dark, S.ss(-0.74, -0.82, p.z) * S.ss(0.58, 0.45, p.y))
	c = S.mixc(c, S.hex(0x38332f), S.ss(1.04, 1.12, p.y) * 0.8)
	c = S.mixc(c, dark, (noise - 0.5) * 0.5)
	o.kind = S.K_COAT
	o.spec = 0.08
	var hair := tagw[T_HAIR]
	if hair > 0.5:
		o.kind = S.K_HAIR
		o.spec = 0.12
	c = S.mixc(c, S.hex(0xb59a92), S.ss(0.2, 0.7, tagw[T_EAR_IN]))
	var nose := tagw[T_NOSE]
	if nose > 0.3:
		c = S.mixc(c, S.hex(0x1c1a1b), S.ss(0.3, 0.6, nose))
		o.spec = 0.55
		o.kind = S.K_SKIN
	c = S.mixc(c, S.hex(0x1b1515), S.ss(0.3, 0.8, tagw[T_MOUTH]) * 0.9 + S.ss(0.35, 0.8, tagw[T_SOCKET]) * 0.7)
	o.col = c


# ------------------------------------------------------------------ boar

static func _boar() -> S.Sculpt:
	var R: Dictionary = REST.boar
	var sc := S.Sculpt.new()
	# ---- trunk: all shoulders, tapering away behind
	sc.tag(T_COAT).blend(0.12).soft(0.08)
	sc.bone_chain([bi("body"), bi("chest")], [0.0, 1.0], R.body, R.chest)
	sc.ell(Vector3(0, 0.60, -0.12), Vector3(0.24, 0.245, 0.42))           # barrel
	sc.ell(Vector3(0, 0.64, 0.17), Vector3(0.24, 0.27, 0.25))             # front
	sc.ell(Vector3(0, 0.79, 0.10), Vector3(0.165, 0.12, 0.25))            # shoulder hump
	sc.ell(Vector3(0, 0.62, -0.45), Vector3(0.20, 0.215, 0.19))           # rump
	var m0 := sc.prims.size()
	sc.bone(bi("fl_hip")).blend(0.08)
	sc.ell(Vector3(0.13, 0.50, 0.25), Vector3(0.08, 0.15, 0.11), Vector3(0.2, 0, 0))     # shoulder
	sc.bone(bi("hl_hip")).blend(0.09)
	sc.ell(Vector3(0.12, 0.49, -0.45), Vector3(0.085, 0.16, 0.13), Vector3(0.15, 0, 0))  # ham
	_leg(sc, R.fl, "fl", [0.072, 0.05, 0.036, 0.038], "hoof")
	_leg(sc, R.hl, "hl", [0.075, 0.048, 0.035, 0.038], "hoof")
	sc.mirror(m0, _lr())
	# ---- neck: barely one
	sc.tag(T_COAT).blend(0.10).soft(0.08)
	sc.bone_chain([bi("chest"), bi("neck"), bi("head")], [0.0, 0.5, 1.0], Vector3(0, 0.66, 0.24), Vector3(0, 0.68, 0.56))
	sc.cone(Vector3(0, 0.66, 0.26), Vector3(0, 0.67, 0.50), 0.22, 0.165, Vector3(0.95, 1, 1))
	# ---- the head: a wedge built for shoving
	sc.bone(bi("head")).tag(T_COAT).blend(0.05).soft(0.035)
	sc.ell(Vector3(0, 0.69, 0.52), Vector3(0.145, 0.155, 0.15))             # skull
	sc.cone(Vector3(0, 0.64, 0.58), Vector3(0, 0.56, 0.855), 0.112, 0.064, Vector3(1.05, 0.92, 1))   # snout
	sc.cone(Vector3(0, 0.79, 0.50), Vector3(0, 0.655, 0.78), 0.065, 0.04)   # forehead ridge
	var m1 := sc.prims.size()
	sc.ell(Vector3(0.09, 0.64, 0.56), Vector3(0.07, 0.075, 0.08))           # cheek
	sc.ell(Vector3(0.10, 0.75, 0.60), Vector3(0.04, 0.025, 0.04))           # brow
	sc.mirror(m1)
	sc.tag(T_NOSE).blend(0.02)
	sc.ell(Vector3(0, 0.555, 0.872), Vector3(0.07, 0.06, 0.03))             # the disc
	# The jaw.
	sc.bone(bi("jaw")).tag(T_COAT).blend(0.04)
	sc.cone(Vector3(0, 0.56, 0.56), Vector3(0, 0.52, 0.79), 0.08, 0.046, Vector3(1, 0.85, 1))
	sc.bone(bi("head")).tag(T_MOUTH).blend(0.01).skin(0.0)
	sc.ell(Vector3(0, 0.545, 0.74), Vector3(0.065, 0.006, 0.12), Vector3(-0.15, 0, 0))
	sc.carve()
	var m2 := sc.prims.size()
	sc.tag(T_SOCKET).blend(0.01)
	sc.ball(Vector3(0.1, 0.735, 0.615), 0.019)
	sc.carve()
	sc.tag(T_NOSE).blend(0.008)
	sc.ell(Vector3(0.026, 0.555, 0.902), Vector3(0.013, 0.017, 0.012))
	sc.carve()
	sc.mirror(m2)
	sc.skin(1.0)
	# ---- ears: pointed, flopping out sideways
	for s in [1.0, -1.0]:
		var e := Vector3(R.ear.x * s, R.ear.y, R.ear.z)
		sc.bone(bi("ear_l") if s > 0.0 else bi("ear_r")).tag(T_COAT).blend(0.025).soft(0.02)
		sc.cone(e, e + Vector3(s * 0.08, 0.08, -0.06), 0.048, 0.008, Vector3(1, 0.5, 1))
		sc.tag(T_EAR_IN).blend(0.01).skin(0.0)
		sc.cone(e + Vector3(0, 0.02, 0.01), e + Vector3(s * 0.07, 0.085, -0.045), 0.028, 0.005, Vector3(1, 0.4, 1))
		sc.carve()
		sc.skin(1.0)
	# ---- bristles: a crest from the head down the spine
	sc.tag(T_HAIR).blend(0.04).soft(0.05)
	for i in 11:
		var t := i / 10.0
		var z := lerpf(0.47, -0.36, t)
		var y := 0.80 + 0.08 * sin(clampf((z + 0.1) / 0.6, 0.0, 1.0) * PI) - 0.06 * S.ss(-0.1, -0.4, z) + (0.05 if z > 0.4 else 0.0)
		var bone := bi("head") if z > 0.44 else (bi("neck") if z > 0.3 else (bi("chest") if z > -0.05 else bi("body")))
		sc.bone(bone)
		var tall := 0.11 - 0.05 * t
		sc.cone(Vector3(0, y - 0.03, z), Vector3(0, y + tall, z - 0.09), 0.05 - t * 0.012, 0.008)
	# ---- tail: thin, with a tassel
	var tp: Array = R.tail
	sc.tag(T_COAT).blend(0.03).soft(0.03)
	for i in 3:
		sc.bone(bi("tail%d" % i))
		sc.cone(tp[i], tp[i + 1], 0.02, 0.016)
	sc.tag(T_HAIR)
	sc.ell(tp[3] + Vector3(0, 0.01, 0), Vector3(0.028, 0.05, 0.028))
	return sc


static func _paint_boar(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
	var noise := S.fbm3(p * 8.0)
	var base := S.hex(0x7a5236)
	var dark := S.hex(0x3c2a1f)
	var light := S.hex(0xa98762)
	var c := base
	c = S.mixc(c, dark, S.ss(0.1, 0.8, n.y) * S.ss(0.6, 0.82, p.y) * 0.75)
	c = S.mixc(c, light, S.ss(-0.1, -0.6, n.y) * S.ss(0.6, 0.35, p.y) * 0.6)
	# Darker legs, a grizzled snout.
	c = S.mixc(c, dark, S.ss(0.34, 0.12, p.y) * 0.75)
	c = S.mixc(c, S.hex(0x8f7a66), S.ss(0.62, 0.74, p.z) * S.ss(0.0, 0.6, noise) * 0.5)
	c = S.mixc(c, dark, (noise - 0.5) * 0.7)
	o.kind = S.K_COAT
	o.spec = 0.08
	if tagw[T_HAIR] > 0.5:
		c = S.mixc(S.hex(0x2e2119), S.hex(0x6a4a33), S.ss(0.75, 0.95, p.y) * 0.5 + (noise - 0.5))
		o.kind = S.K_HAIR
		o.spec = 0.15
	c = S.mixc(c, S.hex(0xb7928a), S.ss(0.2, 0.7, tagw[T_EAR_IN]))
	var nose := tagw[T_NOSE]
	if nose > 0.3:
		c = S.mixc(c, S.mixc(S.hex(0xb48478), S.hex(0x4a2e2a), S.ss(0.5, 0.95, nose)), S.ss(0.3, 0.6, nose))
		o.kind = S.K_SKIN
		o.spec = 0.4
	var hf := tagw[T_HOOF]
	if hf > 0.3:
		c = S.mixc(c, S.hex(0x2a221e), S.ss(0.3, 0.7, hf))
		o.kind = S.K_HORN
		o.spec = 0.4
	c = S.mixc(c, S.hex(0x1b1212), S.ss(0.3, 0.8, tagw[T_MOUTH]) * 0.85 + S.ss(0.35, 0.8, tagw[T_SOCKET]) * 0.7)
	o.col = c


# ------------------------------------------------------------------ deer

static func _deer() -> S.Sculpt:
	var R: Dictionary = REST.deer
	var sc := S.Sculpt.new()
	sc.tag(T_COAT).blend(0.10).soft(0.07)
	sc.bone_chain([bi("body"), bi("chest")], [0.0, 1.0], R.body, R.chest)
	sc.ell(Vector3(0, 0.9, 0.14), Vector3(0.148, 0.2, 0.21))             # chest
	sc.ell(Vector3(0, 0.9, -0.13), Vector3(0.152, 0.18, 0.28))            # barrel
	sc.ell(Vector3(0, 0.935, -0.47), Vector3(0.135, 0.165, 0.165))        # rump
	sc.ell(Vector3(0, 1.03, 0.12), Vector3(0.07, 0.06, 0.16))             # withers
	var m0 := sc.prims.size()
	sc.bone(bi("fl_hip")).blend(0.07)
	sc.ell(Vector3(0.10, 0.84, 0.22), Vector3(0.055, 0.14, 0.09), Vector3(0.2, 0, 0))    # shoulder
	sc.bone(bi("hl_hip")).blend(0.08)
	sc.ell(Vector3(0.09, 0.8, -0.46), Vector3(0.065, 0.17, 0.115), Vector3(0.18, 0, 0)) # haunch
	_leg(sc, R.fl, "fl", [0.056, 0.036, 0.025, 0.028], "hoof")
	_leg(sc, R.hl, "hl", [0.062, 0.037, 0.025, 0.028], "hoof")
	sc.mirror(m0, _lr())
	# ---- a long neck
	sc.tag(T_COAT).blend(0.08).soft(0.10)
	sc.bone_chain([bi("chest"), bi("neck"), bi("head")], [0.0, 0.55, 1.0], Vector3(0, 0.98, 0.22), Vector3(0, 1.48, 0.53))
	sc.cone(Vector3(0, 0.98, 0.24), Vector3(0, 1.43, 0.51), 0.105, 0.058, Vector3(0.78, 1, 1))
	sc.ell(Vector3(0, 1.1, 0.34), Vector3(0.07, 0.12, 0.09), Vector3(-0.6, 0, 0))       # throat
	# ---- head
	sc.bone(bi("head")).tag(T_COAT).blend(0.035).soft(0.03)
	sc.ell(Vector3(0, 1.488, 0.535), Vector3(0.068, 0.066, 0.08))           # skull
	sc.cone(Vector3(0, 1.475, 0.58), Vector3(0, 1.425, 0.745), 0.052, 0.03, Vector3(1, 0.9, 1))   # muzzle
	var m1 := sc.prims.size()
	sc.ell(Vector3(0.042, 1.465, 0.57), Vector3(0.035, 0.04, 0.05))
	sc.mirror(m1)
	sc.tag(T_NOSE).blend(0.012)
	sc.ell(Vector3(0, 1.425, 0.755), Vector3(0.026, 0.02, 0.018))
	sc.bone(bi("jaw")).tag(T_COAT).blend(0.025)
	sc.cone(Vector3(0, 1.435, 0.58), Vector3(0, 1.407, 0.72), 0.032, 0.02, Vector3(1, 0.75, 1))
	sc.bone(bi("head")).tag(T_MOUTH).blend(0.008).skin(0.0)
	sc.ell(Vector3(0, 1.412, 0.69), Vector3(0.033, 0.004, 0.06), Vector3(-0.2, 0, 0))
	sc.carve()
	var m2 := sc.prims.size()
	sc.tag(T_SOCKET).blend(0.01)
	sc.ball(Vector3(0.058, 1.505, 0.585), 0.025)
	sc.carve()
	sc.mirror(m2)
	sc.skin(1.0)
	# ---- big leaf ears
	for s in [1.0, -1.0]:
		var e := Vector3(R.ear.x * s, R.ear.y, R.ear.z)
		sc.bone(bi("ear_l") if s > 0.0 else bi("ear_r")).tag(T_COAT).blend(0.02).soft(0.02)
		sc.cone(e, e + Vector3(s * 0.08, 0.035, -0.02), 0.03, 0.04, Vector3(1, 1, 0.45))
		sc.cone(e + Vector3(s * 0.08, 0.035, -0.02), e + Vector3(s * 0.15, 0.055, -0.035), 0.04, 0.012, Vector3(1, 1, 0.45))
		sc.tag(T_EAR_IN).blend(0.01).skin(0.0)
		sc.cone(e + Vector3(s * 0.02, 0.006, 0.012), e + Vector3(s * 0.13, 0.05, -0.012), 0.024, 0.006, Vector3(1, 1, 0.35))
		sc.carve()
		sc.skin(1.0)
	# ---- a short tail, held down
	var tp: Array = R.tail
	sc.tag(T_PALE).blend(0.03).soft(0.03)
	for i in 3:
		sc.bone(bi("tail%d" % i))
		sc.cone(tp[i], tp[i + 1], [0.04, 0.045, 0.036][i], [0.045, 0.036, 0.012][i], Vector3(1.2, 1, 0.75))
	return sc


static func _paint_deer(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
	var noise := S.fbm3(p * 7.0)
	var base := S.hex(0xb6784a)
	var back := S.hex(0x8c5634)
	var cream := S.hex(0xf0e4cc)
	var c := base
	c = S.mixc(c, back, S.ss(0.2, 0.85, n.y) * S.ss(0.85, 1.02, p.y) * 0.7)
	# Pale belly and inner legs, a white throat patch, a white rump.
	var under := S.ss(-0.1, -0.6, n.y) * S.ss(0.95, 0.75, p.y)
	under = maxf(under, S.ss(0.07, 0.03, absf(p.x)) * S.ss(0.82, 0.65, p.y))
	under = maxf(under, S.ss(0.3, 0.8, n.z) * S.ss(1.12, 1.20, p.y) * S.ss(1.32, 1.26, p.y) * 0.9)   # throat patch
	under = maxf(under, S.ss(-0.55, -0.64, p.z) * S.ss(0.75, 0.85, p.y) * S.ss(0.0, -0.5, n.z) * 0.95)  # rump
	under = maxf(under, S.ss(1.46, 1.42, p.y) * S.ss(0.62, 0.70, p.z) * S.ss(0.2, -0.5, n.y) * 0.8)    # chin
	c = S.mixc(c, cream, clampf(under, 0.0, 1.0))
	# Grey-brown lower legs, a darker face stripe.
	c = S.mixc(c, S.hex(0x7a5a44), S.ss(0.45, 0.22, p.y) * 0.6)
	c = S.mixc(c, S.hex(0x6e4a32), S.ss(0.03, 0.0, absf(p.x)) * S.ss(1.46, 1.52, p.y) * S.ss(0.55, 0.62, p.z) * 0.5)
	c = S.mixc(c, S.hex(0xf4ecdc), S.ss(0.016, 0.03, absf(p.x - 0.0)) * S.ss(0.04, 0.02, (p - Vector3(0, 1.62, 0.6)).length()) * 0.0)
	c = S.mixc(c, back, (noise - 0.5) * 0.5)
	o.kind = S.K_COAT
	o.spec = 0.08
	if tagw[T_PALE] > 0.4:
		# The tail: brown above, white beneath (the flag it raises when it runs).
		c = S.mixc(S.hex(0x8c5634), cream, S.ss(0.1, -0.4, n.y))
	c = S.mixc(c, S.hex(0xe8d8c8), S.ss(0.2, 0.7, tagw[T_EAR_IN]))
	var nose := tagw[T_NOSE]
	if nose > 0.3:
		c = S.mixc(c, S.hex(0x231c1a), S.ss(0.3, 0.6, nose))
		o.kind = S.K_SKIN
		o.spec = 0.5
	var hf := tagw[T_HOOF]
	if hf > 0.3:
		c = S.mixc(c, S.hex(0x2c2420), S.ss(0.3, 0.7, hf))
		o.kind = S.K_HORN
		o.spec = 0.4
	c = S.mixc(c, S.hex(0x1b1212), S.ss(0.3, 0.8, tagw[T_MOUTH]) * 0.8 + S.ss(0.35, 0.8, tagw[T_SOCKET]) * 0.7)
	o.col = c


# ------------------------------------------------------------------ bear

static func _bear() -> S.Sculpt:
	var R: Dictionary = REST.bear
	var sc := S.Sculpt.new()
	sc.tag(T_COAT).blend(0.16).soft(0.12)
	sc.bone_chain([bi("body"), bi("chest")], [0.0, 1.0], R.body, R.chest)
	sc.ell(Vector3(0, 1.0, 0.18), Vector3(0.35, 0.40, 0.42))              # chest
	sc.ell(Vector3(0, 0.95, -0.25), Vector3(0.355, 0.37, 0.40))           # belly
	sc.ell(Vector3(0, 1.0, -0.66), Vector3(0.32, 0.35, 0.34))             # rump
	sc.ell(Vector3(0, 1.34, 0.14), Vector3(0.24, 0.16, 0.30))             # hump
	var m0 := sc.prims.size()
	sc.bone(bi("fl_hip")).blend(0.12)
	sc.ell(Vector3(0.22, 0.86, 0.34), Vector3(0.12, 0.24, 0.17), Vector3(0.12, 0, 0))    # shoulder
	sc.bone(bi("hl_hip")).blend(0.13)
	sc.ell(Vector3(0.21, 0.82, -0.68), Vector3(0.13, 0.26, 0.2), Vector3(0.12, 0, 0))    # thigh
	_leg(sc, R.fl, "fl", [0.15, 0.115, 0.095, 0.11], "bear")
	_leg(sc, R.hl, "hl", [0.16, 0.11, 0.09, 0.11], "bear")
	sc.mirror(m0, _lr())
	# ---- neck: a mass of fur
	sc.tag(T_COAT).blend(0.12).soft(0.12)
	sc.bone_chain([bi("chest"), bi("neck"), bi("head")], [0.0, 0.5, 1.0], Vector3(0, 1.10, 0.40), Vector3(0, 1.15, 0.86))
	sc.cone(Vector3(0, 1.10, 0.44), Vector3(0, 1.13, 0.78), 0.28, 0.20, Vector3(0.92, 1, 1))
	sc.tag(T_HAIR).blend(0.08)
	var mr := sc.prims.size()
	sc.cone(Vector3(0.16, 1.04, 0.66), Vector3(0.25, 0.92, 0.58), 0.10, 0.02)
	sc.cone(Vector3(0.18, 1.20, 0.62), Vector3(0.29, 1.12, 0.50), 0.09, 0.02)
	sc.mirror(mr)
	# ---- head
	sc.bone(bi("head")).tag(T_COAT).blend(0.06).soft(0.05)
	sc.ell(Vector3(0, 1.16, 0.88), Vector3(0.18, 0.165, 0.16))             # skull
	sc.ell(Vector3(0, 1.22, 0.98), Vector3(0.14, 0.065, 0.08))             # brow
	sc.cone(Vector3(0, 1.10, 0.97), Vector3(0, 1.055, 1.185), 0.105, 0.068, Vector3(1, 0.88, 1))  # muzzle
	var m1 := sc.prims.size()
	sc.ell(Vector3(0.11, 1.09, 0.92), Vector3(0.09, 0.09, 0.09))           # cheek
	sc.tag(T_HAIR).blend(0.04)
	sc.cone(Vector3(0.14, 1.08, 0.88), Vector3(0.22, 1.0, 0.84), 0.06, 0.012)
	sc.mirror(m1)
	sc.tag(T_NOSE).blend(0.02)
	sc.ell(Vector3(0, 1.075, 1.21), Vector3(0.045, 0.033, 0.03))
	sc.bone(bi("jaw")).tag(T_COAT).blend(0.04)
	sc.cone(Vector3(0, 1.02, 0.92), Vector3(0, 0.995, 1.13), 0.075, 0.045, Vector3(1, 0.75, 1))
	sc.bone(bi("head")).tag(T_MOUTH).blend(0.012).skin(0.0)
	sc.ell(Vector3(0, 1.025, 1.08), Vector3(0.07, 0.007, 0.13), Vector3(-0.12, 0, 0))
	sc.carve()
	var m2 := sc.prims.size()
	sc.tag(T_SOCKET).blend(0.012)
	sc.ball(Vector3(0.088, 1.205, 1.0), 0.024)
	sc.carve()
	sc.tag(T_NOSE).blend(0.008)
	sc.ball(Vector3(0.018, 1.07, 1.235), 0.01)
	sc.carve()
	sc.mirror(m2)
	sc.skin(1.0)
	# ---- round ears
	for s in [1.0, -1.0]:
		var e := Vector3(R.ear.x * s, R.ear.y, R.ear.z)
		sc.bone(bi("ear_l") if s > 0.0 else bi("ear_r")).tag(T_COAT).blend(0.03).soft(0.02)
		sc.ell(e + Vector3(0, 0.02, 0), Vector3(0.058, 0.056, 0.03))
		sc.tag(T_EAR_IN).blend(0.012).skin(0.0)
		sc.ell(e + Vector3(0, 0.022, 0.03), Vector3(0.036, 0.034, 0.016))
		sc.carve()
		sc.skin(1.0)
	var tp: Array = R.tail
	sc.tag(T_HAIR).blend(0.05).soft(0.04)
	sc.bone(bi("tail0"))
	sc.cone(tp[0], tp[2], 0.07, 0.04)
	return sc


static func _paint_bear(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
	var noise := S.fbm3(p * 5.0)
	var base := S.hex(0x6e4a30)
	var dark := S.hex(0x3e2a1e)
	var light := S.hex(0x9c7450)
	var c := base
	# Sun-bleached tips over the hump and back, dark legs and belly.
	c = S.mixc(c, light, S.ss(0.3, 0.9, n.y) * S.ss(1.1, 1.4, p.y) * 0.55)
	c = S.mixc(c, dark, S.ss(0.0, -0.6, n.y) * 0.5)
	c = S.mixc(c, dark, S.ss(0.6, 0.25, p.y) * 0.8)
	# A pale muzzle.
	c = S.mixc(c, S.hex(0xb89670), S.ss(1.0, 1.08, p.z) * S.ss(1.2, 1.1, p.y) * 0.85)
	c = S.mixc(c, dark, (noise - 0.5) * 0.6)
	o.kind = S.K_COAT
	o.spec = 0.07
	if tagw[T_HAIR] > 0.5:
		o.kind = S.K_HAIR
		o.spec = 0.1
	c = S.mixc(c, S.hex(0x8a6a58), S.ss(0.2, 0.7, tagw[T_EAR_IN]))
	var nose := tagw[T_NOSE]
	if nose > 0.3:
		c = S.mixc(c, S.hex(0x1e1918), S.ss(0.3, 0.6, nose))
		o.kind = S.K_SKIN
		o.spec = 0.55
	var hf := tagw[T_HOOF]
	if hf > 0.3:
		c = S.mixc(c, S.mixc(S.hex(0x3a332c), S.hex(0xd8ccb4), S.ss(0.06, 0.0, p.y)), S.ss(0.3, 0.7, hf))
		o.kind = S.K_HORN
		o.spec = 0.5
	c = S.mixc(c, S.hex(0x1b1212), S.ss(0.3, 0.8, tagw[T_MOUTH]) * 0.85 + S.ss(0.35, 0.8, tagw[T_SOCKET]) * 0.7)
	o.col = c


# ------------------------------------------------------------------ the brigand

static func _brigand_sc() -> S.Sculpt:
	var sc := S.Sculpt.new()
	var lr := {bb("leg_l"): bb("leg_r"), bb("knee_l"): bb("knee_r")}
	# ---- trunk: a lean man in a leather jerkin
	sc.tag(T_JERKIN).blend(0.05).soft(0.05)
	sc.bone(bb("torso"))
	sc.ell(Vector3(0, 1.30, 0.0), Vector3(0.205, 0.19, 0.14))              # chest
	sc.ell(Vector3(0, 1.11, 0.012), Vector3(0.18, 0.15, 0.13))             # waist
	sc.cone(Vector3(-0.165, 1.42, -0.01), Vector3(0.165, 1.42, -0.01), 0.075, 0.075)  # shoulders
	sc.bone(bb("hips"))
	sc.ell(Vector3(0, 0.965, 0.0), Vector3(0.20, 0.10, 0.145))             # the jerkin's skirt
	sc.tag(T_PANTS)
	sc.ell(Vector3(0, 0.92, 0.0), Vector3(0.175, 0.12, 0.13))              # hips
	# ---- hood and mantle round the shoulders
	sc.tag(T_HOOD).blend(0.04)
	sc.bone(bb("torso"))
	sc.ell(Vector3(0, 1.415, -0.015), Vector3(0.235, 0.075, 0.165))        # mantle
	sc.ell(Vector3(0, 1.36, -0.02), Vector3(0.20, 0.10, 0.155))
	# ---- neck
	sc.tag(T_SKIN).blend(0.03)
	sc.bone_chain([bb("torso"), bb("head")], [0.0, 1.0], Vector3(0, 1.47, 0), Vector3(0, 1.56, 0))
	sc.cone(Vector3(0, 1.44, 0.0), Vector3(0, 1.57, 0.01), 0.06, 0.052)
	# ---- legs
	var m0 := sc.prims.size()
	sc.tag(T_PANTS).blend(0.03).soft(0.045)
	sc.bone(bb("leg_l"))
	sc.cone(Vector3(0.11, 0.88, 0.0), Vector3(0.11, 0.52, 0.0), 0.088, 0.066)  # thigh
	sc.bone(bb("knee_l")).soft(0.035)
	sc.ell(Vector3(0.11, 0.46, 0.012), Vector3(0.068, 0.07, 0.072))           # knee
	sc.cone(Vector3(0.11, 0.42, 0.0), Vector3(0.11, 0.16, 0.0), 0.066, 0.052) # shin (wrapped)
	sc.tag(T_BOOT)
	sc.cone(Vector3(0.11, 0.20, -0.005), Vector3(0.11, 0.08, 0.0), 0.062, 0.064)   # boot top
	sc.cone(Vector3(0.11, 0.065, 0.0), Vector3(0.11, 0.055, 0.16), 0.064, 0.055, Vector3(1.1, 1, 1))  # foot
	sc.tag(T_SOLE).blend(0.01).skin(0.0)
	sc.box(Vector3(0.11, -0.1, 0.08), Vector3(0.2, 0.1, 0.3), 0.0)
	sc.carve()
	sc.skin(1.0)
	sc.mirror(m0, lr)
	# ---- head: a weathered face with a nose that has been broken more than once
	sc.bone(bb("head")).tag(T_SKIN).blend(0.03).soft(0.03)
	sc.ell(Vector3(0, 1.67, 0.0), Vector3(0.102, 0.118, 0.112))            # skull
	sc.ell(Vector3(0, 1.605, 0.03), Vector3(0.085, 0.07, 0.085))           # jaw
	sc.ball(Vector3(0, 1.562, 0.072), 0.034)                               # chin
	sc.blend(0.018)
	sc.cone(Vector3(0, 1.672, 0.105), Vector3(0.008, 1.632, 0.142), 0.019, 0.027)   # nose
	sc.ball(Vector3(0.112, 1.655, 0.0), 0.026)
	sc.ball(Vector3(-0.112, 1.655, 0.0), 0.026)                            # ears
	sc.ell(Vector3(0, 1.705, 0.085), Vector3(0.085, 0.022, 0.03))          # brow
	# The hood: a cowl round the skull with a point at the back.
	sc.tag(T_HOOD).blend(0.03)
	sc.ell(Vector3(0, 1.69, -0.035), Vector3(0.135, 0.15, 0.135))
	sc.cone(Vector3(0, 1.74, -0.10), Vector3(0, 1.70, -0.24), 0.07, 0.016)
	sc.ell(Vector3(0, 1.55, -0.03), Vector3(0.12, 0.08, 0.12))             # where it meets the mantle
	# The scarf over the mouth (a brigand's privacy).
	sc.tag(T_MASK).blend(0.02)
	sc.ell(Vector3(0, 1.585, 0.035), Vector3(0.1, 0.06, 0.095))
	# Eye dents.
	sc.tag(T_SKIN).blend(0.008).skin(0.0)
	sc.ball(Vector3(0.042, 1.672, 0.107), 0.02)
	sc.carve()
	sc.ball(Vector3(-0.042, 1.672, 0.107), 0.02)
	sc.carve()
	sc.skin(1.0)
	return sc


static func _brigand_arm() -> S.Sculpt:
	var sc := S.Sculpt.new()
	sc.tag(T_SLEEVE).blend(0.03).soft(0.04)
	sc.bone(bb("shoulder_l"))
	sc.ball(Vector3(0.25, 1.41, 0.0), 0.075)
	sc.cone(Vector3(0.25, 1.40, 0.0), Vector3(0.25, 1.15, 0.0), 0.07, 0.058)
	sc.bone(bb("elbow_l")).soft(0.035)
	sc.ell(Vector3(0.25, 1.11, -0.006), Vector3(0.058, 0.06, 0.06))
	sc.tag(T_SKIN)
	sc.cone(Vector3(0.25, 1.08, 0.0), Vector3(0.25, 0.90, 0.0), 0.054, 0.044)
	sc.tag(T_BOOT).blend(0.015)
	sc.cone(Vector3(0.25, 0.97, 0.0), Vector3(0.25, 0.87, 0.0), 0.062, 0.05)   # a leather bracer
	sc.bone(bb("hand_l")).tag(T_SKIN).blend(0.02).soft(0.02)
	sc.ell(Vector3(0.25, 0.785, 0.004), Vector3(0.05, 0.062, 0.058))
	sc.ball(Vector3(0.25, 0.80, 0.052), 0.024)
	return sc


static func _paint_brigand(p: Vector3, n: Vector3, tagw: PackedFloat32Array, o: S.Paint) -> void:
	var noise := S.fbm3(p * 12.0)
	var best := 0
	var bw := -1.0
	for i in 8:
		if tagw[i] > bw:
			bw = tagw[i]
			best = i
	var c := Color.WHITE
	o.spec = 0.1
	match best:
		T_JERKIN:
			c = S.mixc(S.hex(0x7a5232), S.hex(0x4f3420), S.ss(1.0, 1.45, p.y) * 0.3 + (noise - 0.5) * 0.7)
			# Stitched panels: darker seams down the front.
			c = S.mixc(c, S.hex(0x3e2818), S.ss(0.012, 0.004, absf(absf(p.x) - 0.08)) * S.ss(0.0, 0.1, p.z) * 0.6)
			o.kind = S.K_LEATHER
			o.spec = 0.25
		T_SKIN:
			c = S.mixc(S.hex(0xd8a07c), S.hex(0xb97a5a), S.ss(1.6, 1.55, p.y) * 0.4 + (noise - 0.5) * 0.3)
			# Stubble and a ruddy nose.
			c = S.mixc(c, S.hex(0xc06a54), S.ss(0.03, 0.0, (p - Vector3(0, 1.64, 0.14)).length()) * 0.6)
			o.kind = S.K_SKIN
			o.spec = 0.15
		T_HOOD:
			c = S.mixc(S.hex(0x4f6a3a), S.hex(0x33462a), S.ss(1.75, 1.35, p.y) * 0.5 + (noise - 0.5) * 0.6)
			o.kind = S.K_CLOTH
			o.spec = 0.04
		T_MASK:
			c = S.mixc(S.hex(0x8c2f2a), S.hex(0x5e1f1c), (noise - 0.5) * 0.8 + 0.2)
			o.kind = S.K_CLOTH
			o.spec = 0.04
		T_PANTS:
			c = S.mixc(S.hex(0x6a6656), S.hex(0x4a473c), (noise - 0.5) * 0.8 + 0.3)
			# A patch on the left knee, and wrapped shins.
			c = S.mixc(c, S.hex(0x8a7448), S.ss(0.06, 0.045, (p - Vector3(0.11, 0.47, 0.07)).length()))
			var wrap := S.ss(0.42, 0.38, p.y) * (0.5 + 0.5 * sin(p.y * 95.0 + p.z * 30.0))
			c = S.mixc(c, S.hex(0xb7a986), wrap * 0.7)
			o.kind = S.K_CLOTH
			o.spec = 0.04
		T_BOOT, T_SOLE:
			c = S.mixc(S.hex(0x4a3020), S.hex(0x2e1e14), (noise - 0.5) * 0.7 + S.ss(0.05, 0.0, p.y) * 0.6)
			o.kind = S.K_LEATHER
			o.spec = 0.3
		T_SLEEVE:
			c = S.mixc(S.hex(0x8a7a5a), S.hex(0x6a5c40), (noise - 0.5) * 0.8)
			o.kind = S.K_CLOTH
			o.spec = 0.05
	o.col = c


static func _build_brigand(quality: float) -> ArrayMesh:
	var t0 := Time.get_ticks_msec()
	var out := S.Builder.new()
	var sc := _brigand_sc()
	var painter := func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		_paint_brigand(p, n, tagw, o)
	var man := sc.mesh(0.034 / quality, [], func(p: Vector3) -> bool:
		return p.y < 1.50)
	sc.dress(man, painter)
	var head := sc.mesh(0.019 / quality, [AABB(Vector3(-0.32, 1.40, -0.35), Vector3(0.64, 0.6, 0.7))], func(p: Vector3) -> bool:
		return p.y > 1.48)
	sc.dress(head, painter)
	out.add(man).add(head)
	var arm_sc := _brigand_arm()
	var arm := arm_sc.mesh(0.026 / quality)
	arm_sc.dress(arm, painter)
	out.add(arm)
	out.add(arm.mirrored({bb("shoulder_l"): bb("shoulder_r"), bb("elbow_l"): bb("elbow_r"), bb("hand_l"): bb("hand_r")}))
	# Belt with a buckle and a pouch.
	sc.rebin(0.128)
	var belt := PackedVector3Array()
	for i in 14:
		var a := i / 14.0 * TAU
		belt.append(Vector3(sin(a) * 0.2, 1.02, cos(a) * 0.15 + 0.012))
	out.add(S.ribbon(sc, belt, 0.05, 0.012, S.hex(0x2e1e14), 0.3, 0.0, S.K_LEATHER, 0.035, 0.008, true))
	var front: Vector3 = sc.snap(Vector3(0, 1.02, 0.2), 8)
	var buckle := S.block(Vector3(0.032, 0.03, 0.01), 0.007)
	buckle.fill(S.hex(0x8a8f96), 0.6, 1.0, S.K_METAL, bb("hips"))
	buckle.xform(Transform3D(Basis.IDENTITY, front + Vector3(0, 0, 0.022)))
	out.add(buckle)
	# A cross strap over the chest.
	var strap := PackedVector3Array()
	for i in 9:
		var t := i / 8.0
		strap.append(Vector3(lerpf(0.16, -0.17, t), lerpf(1.43, 1.04, t), 0.16))
	out.add(S.ribbon(sc, strap, 0.04, 0.01, S.hex(0x3a2618), 0.3, 0.0, S.K_LEATHER, 0.035, 0.004))
	var pouch := S.Sculpt.new()
	pouch.bone(bb("hips")).tag(0).blend(0.02)
	pouch.box(Vector3(0.19, 0.95, 0.09), Vector3(0.05, 0.06, 0.045), 0.026, Vector3(0, 0.9, 0))
	var pouch_s := pouch.mesh(0.017 / quality)
	pouch.dress(pouch_s, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(S.hex(0x6a4426), S.hex(0x4a2c18), (S.fbm3(p * 20.0) - 0.5) * 0.9)
		o.kind = S.K_LEATHER
		o.spec = 0.3)
	out.add(pouch_s)
	# Eyes: small, shifty.
	for side in [1.0, -1.0]:
		var eye := S.sphere(0.016, 8, 6)
		eye.fill(Color(0.95, 0.93, 0.88), 0.6, 0.0, S.K_EYE, bb("head"))
		eye.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
			var d := p.normalized().z
			var c := S.mixc(Color(0.95, 0.93, 0.88), S.hex(0x4a3020), S.ss(0.62, 0.72, d))
			c = S.mixc(c, S.hex(0x101010), S.ss(0.86, 0.92, d))
			return Color(c.r, c.g, c.b, old.a))
		eye.xform(Transform3D(Basis.IDENTITY, Vector3(side * 0.042, 1.674, 0.098)))
		out.add(eye)
	print("  brigand: %d triangles, %d corners, %d ms" % [out.tri_count(), out.v.size(), Time.get_ticks_msec() - t0])
	return out.build()


# ------------------------------------------------------------------ the brigand's things (rigid, in their joint's space)

## A notched old sword: in the space of the wrist joint, grip at the fist, blade along +Z.
static func _sword() -> ArrayMesh:
	var out := S.Builder.new()
	var g := Vector3(0, -0.03, 0)
	var bl := S.blade(0.09, 0.86, 0.027, 0.008, 0.13)
	bl.fill(S.hex(0xb8bcc2), 0.8, 1.0, S.K_METAL, 0)
	bl.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		var rust := S.ss(0.55, 0.8, S.noise3(p * Vector3(40, 40, 9)))
		var c := S.mixc(S.hex(0xc6cad2), S.hex(0x8a6a4a), rust * 0.6)
		c = S.mixc(c, S.hex(0x7a8290), S.ss(0.01, 0.026, absf(p.x)) * 0.4)
		return Color(c.r, c.g, c.b, old.a))
	bl.xform(Transform3D(Basis.IDENTITY, g))
	out.add(bl)
	var guard := S.block(Vector3(0.09, 0.018, 0.018), 0.008)
	guard.fill(S.hex(0x5c5f66), 0.6, 1.0, S.K_METAL, 0)
	guard.xform(Transform3D(Basis.IDENTITY, g + Vector3(0, 0, 0.08)))
	out.add(guard)
	var grip := S.lathe([[0.0, -0.075], [0.02, -0.075], [0.022, 0.0], [0.02, 0.075], [0.0, 0.075]], 8)
	grip.fill(S.hex(0x3a2618), 0.25, 0.0, S.K_LEATHER, 0)
	grip.xform(Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0), g))
	out.add(grip)
	var pommel := S.sphere(0.03, 8, 6)
	pommel.fill(S.hex(0x5c5f66), 0.6, 1.0, S.K_METAL, 0)
	pommel.xform(Transform3D(Basis.IDENTITY, g + Vector3(0, 0, -0.095)))
	out.add(pommel)
	return out.build(false)


## A knobbly club with iron studs: grip at the fist, along +Z.
static func _club() -> ArrayMesh:
	var out := S.Builder.new()
	var sc := S.Sculpt.new()
	sc.bone(0).tag(0).blend(0.03)
	var g := Vector3(0, -0.03, 0)
	sc.cone(g + Vector3(0, 0, -0.10), g + Vector3(0, 0, 0.30), 0.028, 0.045)
	sc.cone(g + Vector3(0, 0, 0.30), g + Vector3(0, 0.0, 0.72), 0.045, 0.075)
	sc.ball(g + Vector3(0.0, 0.01, 0.70), 0.078)
	sc.ball(g + Vector3(0.03, 0.04, 0.55), 0.04)
	sc.ball(g + Vector3(-0.04, -0.02, 0.46), 0.035)
	var s := sc.mesh(0.014)
	sc.dress(s, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		var grain := S.noise3(Vector3(p.x * 60.0, p.y * 60.0, p.z * 6.0))
		o.col = S.mixc(S.hex(0x8a6238), S.hex(0x5a3c22), grain * 0.8)
		if p.z < 0.08:
			o.col = S.mixc(S.hex(0x5a3a22), S.hex(0x3a2414), grain)
		o.kind = S.K_LEATHER
		o.spec = 0.15)
	out.add(s)
	for i in 7:
		var a := i * 2.4
		var z := 0.52 + (i % 3) * 0.08
		var stud := S.sphere(0.014, 6, 4)
		stud.fill(S.hex(0x6e737c), 0.7, 1.0, S.K_METAL, 0)
		var r := 0.055 + (z - 0.5) * 0.08
		stud.xform(Transform3D(Basis.IDENTITY, g + Vector3(cos(a) * r, sin(a) * r, z)))
		out.add(stud)
	return out.build(false)


## A round wooden buckler with an iron boss: in the space of the left hand, facing -Y
## (down the forearm), so it faces the enemy when the arm is held out.
static func _buckler() -> ArrayMesh:
	var out := S.Builder.new()
	var c := Vector3(0, -0.11, 0.0)
	var disc := S.lathe([[0.0, -0.02], [0.20, -0.02], [0.215, -0.005, 1], [0.215, 0.01], [0.2, 0.025, 1], [0.12, 0.035], [0.0, 0.04]], 20)
	disc.fill(S.hex(0x8a6238), 0.2, 0.0, S.K_LEATHER, 0)
	disc.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		var r := Vector2(p.x, p.z).length()
		var plank := absf(fmod(p.x * 9.0 + 10.0, 1.0) - 0.5)
		var cc := S.mixc(S.hex(0x9a6e40), S.hex(0x6a4626), S.ss(0.42, 0.5, plank) * 0.6 + S.noise3(p * 30.0) * 0.4)
		cc = S.mixc(cc, S.hex(0x8c2f2a), S.ss(0.17, 0.165, r) * S.ss(0.13, 0.135, r) * 0.8)
		return Color(cc.r, cc.g, cc.b, old.a))
	disc.xform(Transform3D(Basis(Vector3(1, 0, 0), PI), c))
	out.add(disc)
	var rim := S.torus(0.212, 0.012, 24, 6)
	rim.fill(S.hex(0x5c5f66), 0.6, 1.0, S.K_METAL, 0)
	rim.xform(Transform3D(Basis.IDENTITY, c))
	out.add(rim)
	var boss := S.lathe([[0.0, 0.0], [0.07, 0.0], [0.065, 0.02, 1], [0.04, 0.05], [0.0, 0.058]], 12)
	boss.fill(S.hex(0x8a8f96), 0.8, 1.0, S.K_METAL, 0)
	boss.xform(Transform3D(Basis(Vector3(1, 0, 0), PI), c + Vector3(0, -0.035, 0)))
	out.add(boss)
	return out.build(false)
