# Sir Osric's body and armour, sculpted in code.
# Use as:  const KnightModel = preload("res://scripts/actors/knight_model.gd")
#
# build_all(knight) returns the meshes for a Knight (scripts/actors/knight.gd) standing in
# his rest pose: the skinned body (man, mail, plate, surcoat, sword) and the pieces that
# can be knocked off him, each in the space of its own joint (helm, plume, cape, shield,
# two pauldrons). tools/build_chars.gd saves them in res://models/chars/; the game loads those.
extends RefCounted

const S = preload("res://scripts/gfx/sculpt.gd")
const RigM = preload("res://scripts/gfx/rig.gd")

const DIR := "res://models/chars/"
const PIECES := ["body", "helm", "plume", "cape", "shield", "pauldron_l", "pauldron_r"]

## Bones of the body, in the order the mesh refers to them. [name, parent]
const BONES := [
	["hips", ""], ["torso", "hips"], ["head", "torso"],
	["shoulder_l", "torso"], ["elbow_l", "shoulder_l"], ["hand_l", "elbow_l"],
	["shoulder_r", "torso"], ["elbow_r", "shoulder_r"], ["hand_r", "elbow_r"], ["wrist_r", "hand_r"],
	["leg_l", "hips"], ["knee_l", "leg_l"], ["leg_r", "hips"], ["knee_r", "leg_r"],
]

const STEEL := 0xa9b0bf
const STEEL_LIGHT := 0xd6dce8
const STEEL_DARK := 0x5f677a
const MAIL := 0x5a5c63
const GOLD := 0xe6bc4c
const GOLD_DEEP := 0xb98a2c
const BURGUNDY := 0xa3303c
const BURGUNDY_DEEP := 0x6e1c2a
const PLUME := 0xd8402f
const PLUME_DEEP := 0x9c1f1c
const LEATHER := 0x6b4426
const LEATHER_DARK := 0x4a2c18
const SKIN := 0xe8b996
const SKIN_ROSY := 0xd98f78
const GINGER := 0xc9722f
const GINGER_DEEP := 0x9a4f1c
const LEAF := 0x6f9a4a

const T_MAIL := 0
const T_SKIN := 1
const T_HAIR := 2
const T_SOLE := 3

static var no_mesh := false


static func bi(name: String) -> int:
	for i in BONES.size():
		if BONES[i][0] == name:
			return i
	push_error("no bone " + name)
	return 0


static func path_of(piece: String) -> String:
	return DIR + "knight_" + piece + ".res"


## The baked meshes by piece name, or (slowly) freshly sculpted ones if any is missing.
static func meshes_for(knight) -> Dictionary:
	var out := {}
	if no_mesh:
		return out
	var all := true
	for p: String in PIECES:
		if ResourceLoader.exists(path_of(p)):
			out[p] = load(path_of(p))
		else:
			all = false
	if all:
		return out
	push_warning("knight model is not baked: sculpting it now (run tools/build_chars.gd)")
	out = {}
	for item: Array in build_all(knight):
		out[item[0]] = item[1]
	return out


## [[piece name, ArrayMesh], ...]
static func build_all(k, quality := 1.0) -> Array:
	var t0 := Time.get_ticks_msec()
	var out: Array = []
	out.append(["body", _body(k, quality)])
	print("  body done (%d ms)" % (Time.get_ticks_msec() - t0))
	out.append(["helm", _helm()])
	out.append(["plume", _plume(k, quality)])
	out.append(["cape", _cape(k)])
	out.append(["shield", _shield()])
	var pl := _pauldron()
	var bl := S.Builder.new()
	bl.add(pl)
	out.append(["pauldron_l", bl.build(false)])
	var br := S.Builder.new()
	br.add(pl.mirrored())
	out.append(["pauldron_r", br.build(false)])
	var total := 0
	for item: Array in out:
		var n: int = item[1].surface_get_array_index_len(0) / 3
		total += n
		print("  %s: %d triangles" % [item[0], n])
	print("  knight: %d triangles, %d ms" % [total, Time.get_ticks_msec() - t0])
	return out


static func _steel(p: Vector3, n: Vector3, o: S.Paint, lo: float, hi: float, dark := 0.0) -> void:
	# Polished above, duller below, a little cloud of wear.
	var c := S.mixc(S.hex(STEEL), S.hex(STEEL_LIGHT), S.ss(0.0, 0.9, n.y) * 0.6)
	c = S.mixc(c, S.hex(STEEL_DARK), S.ss(hi, lo, p.y) * 0.35 + (S.fbm3(p * 11.0) - 0.5) * 0.45 + dark)
	o.col = c
	o.kind = S.K_METAL
	o.spec = 0.75
	o.metal = 1.0


static func _gold(p: Vector3, o: S.Paint) -> void:
	o.col = S.mixc(S.hex(GOLD), S.hex(GOLD_DEEP), (S.fbm3(p * 17.0) - 0.5) * 0.9)
	o.kind = S.K_METAL
	o.spec = 0.7
	o.metal = 1.0


static func _rivets(out: S.Builder, pts: Array, r: float, bone: int, c: Color) -> void:
	for p: Vector3 in pts:
		var b := S.sphere(r, 5, 3)
		b.fill(c, 0.9, 1.0, S.K_METAL, bone)
		b.xform(Transform3D(Basis.IDENTITY, p))
		out.add(b)


# ------------------------------------------------------------------ the body

static func _man() -> S.Sculpt:
	var sc := S.Sculpt.new()
	var lr := {bi("leg_l"): bi("leg_r"), bi("knee_l"): bi("knee_r")}
	# ---- trunk (a portly man: the breastplate is beaten out to fit)
	sc.tag(T_MAIL).blend(0.05).soft(0.05)
	sc.bone(bi("torso"))
	sc.ell(Vector3(0, 1.30, 0.012), Vector3(0.232, 0.20, 0.178))                 # chest
	sc.ell(Vector3(0, 1.115, 0.04), Vector3(0.222, 0.17, 0.195))                 # belly
	sc.cone(Vector3(-0.17, 1.425, -0.005), Vector3(0.17, 1.425, -0.005), 0.085, 0.085)  # shoulders
	sc.bone_chain([bi("torso"), bi("head")], [0.0, 1.0], Vector3(0, 1.47, 0), Vector3(0, 1.56, 0))
	sc.cone(Vector3(0, 1.44, -0.005), Vector3(0, 1.57, 0.0), 0.095, 0.07)        # neck
	sc.bone(bi("hips"))
	sc.ell(Vector3(0, 0.925, 0.0), Vector3(0.215, 0.13, 0.168))                  # hips
	# ---- legs
	var m0 := sc.prims.size()
	sc.blend(0.03).soft(0.045)
	sc.bone(bi("leg_l"))
	sc.cone(Vector3(0.118, 0.87, 0.0), Vector3(0.115, 0.52, 0.0), 0.108, 0.09)   # thigh
	sc.bone(bi("knee_l")).soft(0.035)
	sc.ell(Vector3(0.115, 0.46, 0.016), Vector3(0.09, 0.085, 0.095))             # knee
	sc.cone(Vector3(0.115, 0.42, 0.0), Vector3(0.115, 0.12, 0.0), 0.09, 0.078)   # shin
	sc.ball(Vector3(0.115, 0.085, 0.0), 0.076)                                   # ankle
	sc.cone(Vector3(0.115, 0.062, 0.01), Vector3(0.115, 0.052, 0.165), 0.064, 0.056, Vector3(1.1, 1, 1))  # foot
	sc.tag(T_SOLE).blend(0.01).skin(0.0)
	sc.box(Vector3(0.115, -0.1, 0.08), Vector3(0.2, 0.1, 0.3), 0.0)
	sc.carve()
	sc.skin(1.0).tag(T_MAIL)
	sc.mirror(m0, lr)
	# ---- head: a face he is proud of
	sc.bone(bi("head")).tag(T_SKIN).blend(0.03).soft(0.03)
	sc.ell(Vector3(0, 1.662, 0.0), Vector3(0.118, 0.132, 0.128))                 # skull
	sc.ell(Vector3(0, 1.60, 0.032), Vector3(0.098, 0.085, 0.098))                # jaw
	sc.ball(Vector3(0, 1.553, 0.088), 0.04)                                      # chin
	sc.blend(0.018)
	sc.cone(Vector3(0, 1.665, 0.118), Vector3(0, 1.628, 0.15), 0.018, 0.029)     # a nose of some standing
	sc.ball(Vector3(0.122, 1.645, 0.0), 0.03)
	sc.ball(Vector3(-0.122, 1.645, 0.0), 0.03)                                   # ears
	sc.ell(Vector3(0.062, 1.625, 0.085), Vector3(0.04, 0.035, 0.035))
	sc.ell(Vector3(-0.062, 1.625, 0.085), Vector3(0.04, 0.035, 0.035))           # cheeks
	sc.tag(T_HAIR).blend(0.02)
	sc.ell(Vector3(0, 1.705, -0.022), Vector3(0.127, 0.112, 0.134))              # hair
	for side in [1.0, -1.0]:
		# The moustache: out, down, and up again at the ends.
		sc.cone(Vector3(side * 0.012, 1.603, 0.132), Vector3(side * 0.085, 1.588, 0.112), 0.03, 0.026)
		sc.cone(Vector3(side * 0.085, 1.588, 0.112), Vector3(side * 0.132, 1.612, 0.078), 0.026, 0.016)
		sc.cone(Vector3(side * 0.132, 1.612, 0.078), Vector3(side * 0.145, 1.648, 0.062), 0.016, 0.007)
		sc.cone(Vector3(side * 0.028, 1.708, 0.112), Vector3(side * 0.088, 1.712, 0.09), 0.014, 0.011)  # eyebrow
	return sc


static func _arm() -> S.Sculpt:
	var sc := S.Sculpt.new()
	sc.tag(T_MAIL).blend(0.03).soft(0.04)
	sc.bone(bi("shoulder_l"))
	sc.ball(Vector3(0.25, 1.41, 0.0), 0.088)
	sc.cone(Vector3(0.25, 1.40, 0.0), Vector3(0.25, 1.15, 0.0), 0.084, 0.074)    # upper arm
	sc.bone(bi("elbow_l")).soft(0.035)
	sc.ell(Vector3(0.25, 1.11, -0.006), Vector3(0.078, 0.08, 0.082))             # elbow
	sc.cone(Vector3(0.25, 1.08, 0.0), Vector3(0.25, 0.90, 0.0), 0.074, 0.068)    # forearm
	sc.blend(0.015)
	sc.cone(Vector3(0.25, 0.995, 0.0), Vector3(0.25, 0.865, 0.0), 0.095, 0.072)  # the gauntlet's cuff
	sc.bone(bi("hand_l")).blend(0.02).soft(0.02)
	sc.ell(Vector3(0.25, 0.782, 0.004), Vector3(0.064, 0.074, 0.072))            # fist
	sc.ball(Vector3(0.25, 0.80, 0.062), 0.03)                                    # thumb
	return sc


static func _band(y: float, y0: float, y1: float) -> float:
	return maxf(y0 - y, y - y1)


## Rounded rectangle in (ax = |x|, y): negative inside.
static func _rrect(ax: float, y: float, cy: float, hw: float, hh: float, r: float) -> float:
	var dx := ax - (hw - r)
	var dy := absf(y - cy) - (hh - r)
	return Vector2(maxf(dx, 0.0), maxf(dy, 0.0)).length() + minf(maxf(dx, dy), 0.0) - r


## A gold bead round a limb of `body` at the height of `c`, riding on one bone.
static func _ring(body: S.Sculpt, c: Vector3, rx: float, rz: float, bone: int, lift: float, width := 0.022) -> S.Surf:
	var path := PackedVector3Array()
	for i in 12:
		var a := i / 12.0 * TAU
		path.append(c + Vector3(sin(a) * rx, 0, cos(a) * rz))
	var r := S.ribbon(body, path, width, 0.008, S.hex(GOLD), 0.7, 1.0, S.K_METAL, 0.04, lift, true, S.hex(GOLD_DEEP))
	for i in r.v.size():
		r.bones[i * 4] = bone
		r.wts[i * 4] = 1.0
		for q in range(1, 4):
			r.bones[i * 4 + q] = 0
			r.wts[i * 4 + q] = 0.0
	return r


static func _as_surf(b: S.Builder) -> S.Surf:
	var s := S.Surf.new()
	s.v = b.v
	s.n = b.n
	s.idx = b.idx
	s.col = b.col
	s.uv = b.uv
	s.uv2 = b.uv2
	s.bones = b.bones
	s.wts = b.wts
	return s


static func _body(_k, quality: float) -> ArrayMesh:
	var out := S.Builder.new()
	var man_sc := _man()
	var paint_man := func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		# Mail and padding: dark, with the links catching a little light.
		var c := S.mixc(S.hex(MAIL), S.hex(0x3b3d45), (S.fbm3(p * 14.0) - 0.5) * 0.8)
		o.kind = S.K_METAL
		o.spec = 0.25
		o.metal = 0.3
		var skin := tagw[T_SKIN]
		var hair := tagw[T_HAIR]
		if skin + hair > 0.05:
			var sc_ := S.mixc(S.hex(SKIN), S.hex(SKIN_ROSY), S.ss(0.05, 0.0, absf(p.y - 1.625)) * S.ss(0.05, 0.12, p.z) * 0.6
				+ S.ss(0.125, 0.16, p.z) * 0.5)
			var hc := S.mixc(S.hex(GINGER), S.hex(GINGER_DEEP), S.ss(0.3, 0.7, S.noise3(p * Vector3(60, 25, 60))) * 0.7)
			c = S.mixc(S.mixc(c, sc_, S.ss(0.05, 0.5, skin + hair)), hc, S.ss(0.42, 0.62, hair / maxf(skin + hair, 0.001)))
			var is_hair := hair > skin
			o.kind = S.K_HAIR if is_hair else S.K_SKIN
			o.spec = 0.15
			o.metal = 0.0
		if tagw[T_SOLE] > 0.4:
			c = S.hex(0x2a211a)
		o.col = c

	var man := man_sc.mesh(0.037 / quality, [], func(p: Vector3) -> bool:
		return p.y < 1.49)
	man_sc.dress(man, paint_man)
	var head := man_sc.mesh(0.021 / quality, [AABB(Vector3(-0.3, 1.40, -0.3), Vector3(0.6, 0.6, 0.6))], func(p: Vector3) -> bool:
		return p.y > 1.465)
	man_sc.dress(head, paint_man)
	var arm_sc := _arm()
	var arm := arm_sc.mesh(0.030 / quality)
	arm_sc.dress(arm, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(S.hex(MAIL), S.hex(0x3b3d45), (S.fbm3(p * 14.0) - 0.5) * 0.8)
		o.kind = S.K_METAL
		o.spec = 0.25
		o.metal = 0.3)

	print("  man %d, head %d, arm %d" % [man.tri_count(), head.tri_count(), arm.tri_count()])
	# ---- plate: rigid second skins over the man, each on one bone, edged in gold
	var covers: Array = []
	var arm_covers: Array = []
	# [surface, inside, thickness, bone, low y, high y (for the shading), trim width, list to note the cover in]
	var plates: Array = []
	var b_torso := bi("torso")
	plates.append([man, func(p: Vector3) -> float: return _band(p.y, 0.985, 1.475), 0.017, b_torso, 0.99, 1.47, 0.022, covers])          # cuirass
	plates.append([man, func(p: Vector3) -> float: return _band(p.y, 0.835, 0.995), 0.022, bi("hips"), 0.84, 0.99, 0.02, covers])        # fauld
	for side in [1.0, -1.0]:
		var leg := bi("leg_l") if side > 0.0 else bi("leg_r")
		var knee := bi("knee_l") if side > 0.0 else bi("knee_r")
		var sx: float = side
		plates.append([man, func(p: Vector3) -> float: return maxf(_band(p.y, 0.535, 0.83), -p.x * sx + 0.004), 0.014, leg, 0.53, 0.83, 0.018, covers])   # cuisse
		plates.append([man, func(p: Vector3) -> float: return maxf(_band(p.y, 0.385, 0.545), -p.x * sx + 0.004), 0.022, knee, 0.38, 0.55, 0.016, covers])  # poleyn
		plates.append([man, func(p: Vector3) -> float: return maxf(_band(p.y, 0.105, 0.40), -p.x * sx + 0.004), 0.013, knee, 0.10, 0.40, 0.018, covers])   # greave
		plates.append([man, func(p: Vector3) -> float: return maxf(_band(p.y, -0.05, 0.115), -p.x * sx + 0.004), 0.012, knee, 0.0, 0.12, 0.0, covers])     # sabaton
	plates.append([arm, func(p: Vector3) -> float: return _band(p.y, 1.165, 1.335), 0.013, bi("shoulder_l"), 1.16, 1.34, 0.016, arm_covers])   # rerebrace
	plates.append([arm, func(p: Vector3) -> float: return _band(p.y, 1.055, 1.175), 0.021, bi("elbow_l"), 1.05, 1.18, 0.014, arm_covers])      # couter
	plates.append([arm, func(p: Vector3) -> float: return _band(p.y, 0.855, 1.065), 0.012, bi("elbow_l"), 0.85, 1.07, 0.016, arm_covers])      # vambrace and cuff
	plates.append([arm, func(p: Vector3) -> float: return maxf(_band(p.y, 0.70, 0.865), -(p.z + 0.01)), 0.011, bi("hand_l"), 0.70, 0.87, 0.0, arm_covers])  # back of the gauntlet

	var arm_parts := S.Builder.new()
	for pl: Array in plates:
		var inside: Callable = pl[1]
		var lo: float = pl[4]
		var hi: float = pl[5]
		var steel := S.shell(pl[0], inside, pl[2], func(p: Vector3, n: Vector3, edge: float, o: S.Paint) -> void:
			_steel(p, n, o, lo, hi)
			o.ao = 0.7 + 0.3 * S.ss(0.0, -0.03, edge), 0.004, pl[3])
		var target: S.Builder = arm_parts if pl[0] == arm else out
		target.add(steel)
		(pl[7] as Array).append(inside)
	# Gold beading round the edges of the plates.
	man_sc.rebin(0.128)
	arm_sc.rebin(0.128)
	out.add(_ring(man_sc, Vector3(0, 1.495, 0.0), 0.10, 0.10, b_torso, 0.012, 0.03))
	for side in [1.0, -1.0]:
		var leg := bi("leg_l") if side > 0.0 else bi("leg_r")
		var knee := bi("knee_l") if side > 0.0 else bi("knee_r")
		out.add(_ring(man_sc, Vector3(side * 0.115, 0.552, 0.0), 0.095, 0.095, leg, 0.015))
		out.add(_ring(man_sc, Vector3(side * 0.115, 0.385, 0.0), 0.092, 0.092, knee, 0.014))
		out.add(_ring(man_sc, Vector3(side * 0.115, 0.125, 0.0), 0.082, 0.082, knee, 0.014))
	arm_parts.add(_ring(arm_sc, Vector3(0.25, 1.18, 0.0), 0.08, 0.08, bi("shoulder_l"), 0.014))
	arm_parts.add(_ring(arm_sc, Vector3(0.25, 0.872, 0.0), 0.078, 0.078, bi("elbow_l"), 0.013))
	print("  plates %d + arm plates %d" % [out.tri_count(), arm_parts.tri_count()])
	# The man himself shows only where no plate hides him.
	out.add(S.uncovered(man, covers, 0.014))
	print("  + bare man %d" % out.tri_count())
	out.add(head)
	arm_parts.add(S.uncovered(arm, arm_covers, 0.014))
	# Leather palms and fingers under the gauntlets.
	var arm_all := _as_surf(arm_parts)
	for i in arm_all.v.size():
		if arm_all.v[i].y < 0.862 and arm_all.uv[i].y < 0.9:
			var lc := S.mixc(S.hex(LEATHER), S.hex(LEATHER_DARK), (S.fbm3(arm_all.v[i] * 30.0) - 0.5) * 0.9)
			arm_all.col[i] = Color(lc.r, lc.g, lc.b, arm_all.col[i].a)
			arm_all.uv[i] = Vector2(0.25, 0.0)
			arm_all.uv2[i] = Vector2(0.0, S.K_LEATHER)
	out.add(arm_all)
	out.add(arm_all.mirrored({bi("shoulder_l"): bi("shoulder_r"), bi("elbow_l"): bi("elbow_r"), bi("hand_l"): bi("hand_r")}))

	print("  + head and arms %d" % out.tri_count())
	# Knee and elbow wings, and rivets.
	var gold := S.hex(GOLD)
	for side in [1.0, -1.0]:
		var knee := bi("knee_l") if side > 0.0 else bi("knee_r")
		var fan := S.lathe([[0.0, -0.012], [0.05, -0.012], [0.062, 0.0], [0.05, 0.014, 1], [0.03, 0.02], [0.0, 0.026]], 10)
		fan.fill(S.hex(STEEL), 0.75, 1.0, S.K_METAL, knee)
		fan.xform(Transform3D(Basis(Vector3(0, 0, 1), -side * PI / 2.0), Vector3(side * (0.115 + 0.108), 0.465, 0.01)))
		out.add(fan)
		_rivets(out, [Vector3(side * 0.115, 0.50, 0.128), Vector3(side * 0.115, 0.425, 0.125), Vector3(side * 0.243, 0.465, 0.012)], 0.011, knee, gold)
		var elbow := bi("elbow_l") if side > 0.0 else bi("elbow_r")
		var wing := S.lathe([[0.0, -0.012], [0.046, -0.012], [0.056, 0.0], [0.046, 0.012, 1], [0.028, 0.018], [0.0, 0.022]], 10)
		wing.fill(S.hex(STEEL), 0.75, 1.0, S.K_METAL, elbow)
		wing.xform(Transform3D(Basis(Vector3(0, 0, 1), -side * PI / 2.0), Vector3(side * (0.25 + 0.10), 1.11, -0.005)))
		out.add(wing)
		_rivets(out, [Vector3(side * 0.37, 1.11, -0.005)], 0.011, elbow, gold)
		# Toe caps.
		var toe := S.sphere(0.05, 8, 5)
		toe.fill(gold, 0.7, 1.0, S.K_METAL, knee)
		toe.xform(Transform3D(Basis.from_scale(Vector3(1.25, 0.9, 1.3)), Vector3(side * 0.115, 0.05, 0.19)))
		out.add(toe)

	print("  + wings %d" % out.tri_count())
	# ---- surcoat: burgundy cloth over the breastplate, front and back, with the family turnip
	var coat_in := func(p: Vector3) -> float:
		return _rrect(absf(p.x), p.y, 1.155, 0.165, 0.295, 0.05)
	var coat := S.shell(man, coat_in, 0.031, func(p: Vector3, _n: Vector3, edge: float, o: S.Paint) -> void:
		var c := S.mixc(S.hex(BURGUNDY), S.hex(BURGUNDY_DEEP), S.ss(1.3, 0.85, p.y) * 0.6 + (S.fbm3(p * 10.0) - 0.5) * 0.5)
		o.col = c
		o.kind = S.K_CLOTH
		o.spec = 0.05
		o.ao = 0.78 + 0.22 * S.ss(0.0, -0.05, edge))
	out.add(coat)
	for face in [1.0, -1.0]:
		# A gold border: round the outline of the panel, front and back.
		var border := PackedVector3Array()
		var corners := [Vector2(-0.152, 0.875), Vector2(0.152, 0.875), Vector2(0.152, 1.43), Vector2(-0.152, 1.43)]
		for ci in 4:
			var a2: Vector2 = corners[ci]
			var b2: Vector2 = corners[(ci + 1) % 4]
			for j in 5:
				var q := a2.lerp(b2, j / 5.0)
				border.append(Vector3(q.x, q.y, face * (0.20 if q.y < 1.25 else 0.17) + (0.02 if q.y < 1.25 else 0.0)))
		out.add(S.ribbon(man_sc, border, 0.024, 0.007, S.hex(GOLD), 0.7, 1.0, S.K_METAL, 0.07, 0.031, true, S.hex(GOLD_DEEP)))
	# The crest: a golden turnip. It is a noble vegetable.
	man_sc.rebin(0.128)
	var chest: Vector3 = man_sc.snap(Vector3(0, 1.26, 0.21), 8) + Vector3(0, 0, 0.03)
	var turnip := S.lathe([[0.0, -0.085], [0.018, -0.06], [0.05, -0.02], [0.058, 0.02], [0.045, 0.05], [0.015, 0.062], [0.0, 0.064]], 10)
	turnip.fill(gold, 0.8, 1.0, S.K_METAL, b_torso)
	turnip.xform(Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 0.34)), chest))
	out.add(turnip)
	for a in [-0.5, 0.0, 0.5]:
		var leaf := S.sphere(0.02, 6, 4)
		leaf.fill(S.hex(LEAF), 0.2, 0.0, S.K_CLOTH, b_torso)
		leaf.xform(Transform3D(Basis(Vector3(0, 0, 1), -a) * Basis.from_scale(Vector3(0.7, 2.2, 0.4)), chest + Vector3(sin(a) * 0.05, 0.085 + cos(a) * 0.02, 0.0)))
		out.add(leaf)

	print("  + surcoat %d" % out.tri_count())
	# ---- belt, buckle, pouch and an empty scabbard
	var belt := PackedVector3Array()
	for i in 14:
		var a := i / 14.0 * TAU
		belt.append(Vector3(sin(a) * 0.228, 0.985, cos(a) * 0.19 + 0.02))
	out.add(S.ribbon(man_sc, belt, 0.06, 0.012, S.hex(LEATHER), 0.3, 0.0, S.K_LEATHER, 0.035, 0.033, true))
	var front: Vector3 = man_sc.snap(Vector3(0, 0.985, 0.22), 8)
	var buckle := S.block(Vector3(0.042, 0.042, 0.012), 0.008)
	buckle.fill(gold, 0.8, 1.0, S.K_METAL, bi("hips"))
	buckle.xform(Transform3D(Basis.IDENTITY, front + Vector3(0, 0, 0.05)))
	out.add(buckle)
	var pouch := S.Sculpt.new()
	pouch.bone(bi("hips")).tag(0).blend(0.02)
	pouch.box(Vector3(-0.2, 0.90, 0.105), Vector3(0.05, 0.065, 0.05), 0.028, Vector3(0, -0.9, 0))
	pouch.tag(1).blend(0.01)
	pouch.box(Vector3(-0.205, 0.935, 0.108), Vector3(0.054, 0.035, 0.054), 0.024, Vector3(0, -0.9, 0))
	var pouch_s := pouch.mesh(0.017 / quality)
	pouch.dress(pouch_s, func(p: Vector3, _n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(S.mixc(S.hex(LEATHER), S.hex(LEATHER_DARK), tagw[1] * 0.8), S.hex(0x8a5a34), (S.fbm3(p * 20.0) - 0.5) * 0.7)
		o.kind = S.K_LEATHER
		o.spec = 0.3)
	out.add(pouch_s)
	var scab := S.lathe([[0.0, -0.62], [0.018, -0.60], [0.026, -0.52, 1], [0.03, -0.5], [0.034, -0.04], [0.04, -0.03, 1], [0.04, 0.02], [0.0, 0.02]], 8)
	scab.fill(S.hex(LEATHER_DARK), 0.3, 0.0, S.K_LEATHER, bi("hips"))
	scab.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		var c := gold if (p.y < -0.5 or p.y > -0.045) else S.mixc(S.hex(LEATHER_DARK), S.hex(LEATHER), S.fbm3(p * 20.0))
		return Color(c.r, c.g, c.b, old.a))
	for i in scab.v.size():
		if scab.v[i].y < -0.5 or scab.v[i].y > -0.045:
			scab.uv[i] = Vector2(0.7, 1.0)
			scab.uv2[i] = Vector2(0.0, S.K_METAL)
	scab.xform(Transform3D(Basis(Vector3(0, 0, 1), 0.3) * Basis(Vector3(1, 0, 0), 0.75) * Basis.from_scale(Vector3(0.6, 1.0, 1.25)), Vector3(0.25, 0.97, -0.03)))
	out.add(scab)

	print("  + belt, pouch, scabbard %d" % out.tri_count())
	# ---- sword, in his right fist: longer than is sensible
	var hand := Vector3(-0.25, 0.78, 0.0)  # the wrist joint
	var b_wrist := bi("wrist_r")
	var bl := S.blade(0.105, 1.10, 0.031, 0.009, 0.14)
	bl.fill(S.hex(0xe6eaf2), 1.0, 1.0, S.K_METAL, b_wrist)
	bl.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		var c := S.mixc(S.hex(0xe6eaf2), S.hex(0x9aa3b4), S.ss(0.012, 0.03, absf(p.x)) * 0.35)
		return Color(c.r, c.g, c.b, old.a))
	bl.xform(Transform3D(Basis.IDENTITY, hand))
	out.add(bl)
	var guard := S.block(Vector3(0.125, 0.02, 0.022), 0.01)
	guard.fill(gold, 0.8, 1.0, S.K_METAL, b_wrist)
	guard.xform(Transform3D(Basis.IDENTITY, hand + Vector3(0, 0, 0.092)))
	out.add(guard)
	for sx in [-0.128, 0.128]:
		var knob := S.sphere(0.027, 8, 5)
		knob.fill(gold, 0.8, 1.0, S.K_METAL, b_wrist)
		knob.xform(Transform3D(Basis.IDENTITY, hand + Vector3(sx, 0, 0.092)))
		out.add(knob)
	var grip := S.lathe([[0.0, -0.085], [0.022, -0.085], [0.026, -0.04], [0.022, 0.0], [0.026, 0.04], [0.022, 0.085], [0.0, 0.085]], 8)
	grip.fill(S.hex(LEATHER_DARK), 0.25, 0.0, S.K_LEATHER, b_wrist)
	grip.xform(Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0), hand))
	out.add(grip)
	var pommel := S.sphere(0.038, 10, 6)
	pommel.fill(gold, 0.8, 1.0, S.K_METAL, b_wrist)
	pommel.xform(Transform3D(Basis.from_scale(Vector3(1, 1, 0.85)), hand + Vector3(0, 0, -0.108)))
	out.add(pommel)

	# ---- eyes
	for side in [1.0, -1.0]:
		var eye := S.sphere(0.019, 8, 6)
		eye.fill(Color(0.96, 0.95, 0.92), 0.6, 0.0, S.K_EYE, bi("head"))
		eye.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
			var d := p.normalized().z
			var c := S.mixc(Color(0.96, 0.95, 0.92), S.hex(0x2a4a6a), S.ss(0.72, 0.8, d))
			c = S.mixc(c, S.hex(0x101010), S.ss(0.9, 0.94, d))
			return Color(c.r, c.g, c.b, old.a))
		eye.xform(Transform3D(Basis.IDENTITY, Vector3(side * 0.046, 1.672, 0.108)))
		out.add(eye)
	return out.build()


# ------------------------------------------------------------------ helm (in the space of its joint)

static func _helm() -> ArrayMesh:
	var out := S.Builder.new()
	var steel := S.hex(STEEL)
	var gold := S.hex(GOLD)
	var dark := S.hex(0x15120f)
	# A great helm: a barrel that widens a little to the brow and closes in a low dome.
	var prof := [[0.0, -0.205], [0.176, -0.205], [0.188, -0.195, 1], [0.19, -0.10], [0.196, 0.0], [0.2, 0.034, 1], [0.2, 0.042], [0.2, 0.066], [0.2, 0.074, 1], [0.198, 0.15],
		[0.186, 0.215], [0.15, 0.262], [0.09, 0.285], [0.0, 0.292]]
	var shell_ := S.lathe(prof, 32)
	shell_.fill(steel, 0.8, 1.0, S.K_METAL, 0)
	shell_.repaint(func(p: Vector3, n: Vector3, old: Color) -> Color:
		var c := S.mixc(S.hex(STEEL), S.hex(STEEL_LIGHT), S.ss(-0.1, 0.9, n.y) * 0.6)
		c = S.mixc(c, S.hex(STEEL_DARK), S.ss(0.0, -0.2, p.y) * 0.3 + (S.fbm3(p * 11.0) - 0.5) * 0.45)
		return Color(c.r, c.g, c.b, old.a))
	# The eye slit: cut in across the front, and the dark behind it.
	for i in shell_.v.size():
		var p := shell_.v[i]
		if p.y > 0.038 and p.y < 0.07 and absf(atan2(p.x, p.z)) < 1.12:
			shell_.v[i] = Vector3(p.x * 0.925, p.y, p.z * 0.925)
			shell_.col[i] = Color(0.08, 0.07, 0.06, 0.3)
			shell_.uv[i] = Vector2(0.0, 0.0)
			shell_.uv2[i] = Vector2(0.0, S.K_SKIN)
	out.add(shell_)
	# Gold: brim, brow band, the ridge down the face and a cross-bar under the slit.
	for band: Array in [[0.192, -0.2, 0.014], [0.203, 0.094, 0.011], [0.202, 0.016, 0.011]]:
		var ring := S.torus(band[0], band[2], 24, 6)
		ring.fill(gold, 0.75, 1.0, S.K_METAL, 0)
		ring.xform(Transform3D(Basis.from_scale(Vector3(1, 1.5, 1)), Vector3(0, band[1], 0)))
		out.add(ring)
	var ridge := S.block(Vector3(0.017, 0.155, 0.014), 0.008)
	ridge.fill(gold, 0.75, 1.0, S.K_METAL, 0)
	ridge.xform(Transform3D(Basis.IDENTITY, Vector3(0, -0.055, 0.196)))
	out.add(ridge)
	var ridge2 := S.block(Vector3(0.017, 0.075, 0.014), 0.008)
	ridge2.fill(gold, 0.75, 1.0, S.K_METAL, 0)
	ridge2.xform(Transform3D(Basis(Vector3(1, 0, 0), -0.26), Vector3(0, 0.17, 0.192)))
	out.add(ridge2)
	# Breathing holes, and rivets round the brim and brow.
	var holes: Array = []
	for side in [1.0, -1.0]:
		for i in 3:
			for j in 2:
				var a: float = side * (0.36 + i * 0.17)
				holes.append(Vector3(sin(a) * 0.192, -0.075 - j * 0.045 - i * 0.004, cos(a) * 0.192))
	for p: Vector3 in holes:
		var hsp := S.sphere(0.012, 5, 3)
		hsp.fill(dark, 0.0, 0.0, S.K_SKIN, 0, 0.4)
		hsp.xform(Transform3D(Basis.from_scale(Vector3(1, 1, 1)), p))
		out.add(hsp)
	var riv: Array = []
	for i in 12:
		var a := (i + 0.5) / 12.0 * TAU
		riv.append(Vector3(sin(a) * 0.196, -0.165, cos(a) * 0.196))
	_rivets(out, riv, 0.01, 0, gold)
	# The socket the plume stands in.
	var sock := S.lathe([[0.0, 0.0], [0.045, 0.0], [0.036, 0.03], [0.03, 0.07], [0.0, 0.07]], 8)
	sock.fill(gold, 0.75, 1.0, S.K_METAL, 0)
	sock.xform(Transform3D(Basis.IDENTITY, Vector3(0, 0.272, -0.02)))
	out.add(sock)
	return out.build(false)


# ------------------------------------------------------------------ plume (bones p0..p3, in the space of its root joint)

static func _plume(k, quality: float) -> ArrayMesh:
	var root: Node3D = k.plume[0]
	var pts: Array = [Vector3.ZERO]
	for i in range(1, k.plume.size()):
		pts.append(RigM.Rig.relative(k.plume[i], root).origin)
	var last: Vector3 = pts[pts.size() - 1]
	pts.append(last + (last - pts[pts.size() - 2]) * 1.15)
	var sc := S.Sculpt.new()
	sc.tag(0).blend(0.035).soft(0.05)
	# A fat feathered crest: thickest in the middle, combed back, ragged along its edge.
	var radii := [0.05, 0.085, 0.10, 0.085, 0.03]
	for i in 4:
		sc.bone(i)
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		sc.cone(a, b, radii[i], radii[i + 1], Vector3(0.9, 1, 1))
		# Barbs trailing off the back.
		var back := Vector3(0, -0.02, -0.105)
		sc.cone(a.lerp(b, 0.35) + back * 0.3, a.lerp(b, 0.15) + back * (1.0 + 0.25 * i), radii[i] * 0.75, 0.02, Vector3(0.8, 1, 1))
		sc.cone(a.lerp(b, 0.85) + back * 0.3, a.lerp(b, 0.6) + back * (1.15 + 0.25 * i), radii[i + 1] * 0.8 + 0.012, 0.018, Vector3(0.8, 1, 1))
	var s := sc.mesh(0.028 / quality)
	sc.dress(s, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		var streak := S.noise3(Vector3(p.x * 40.0, p.y * 9.0 - p.z * 20.0, p.z * 14.0))
		var c := S.mixc(S.hex(PLUME), S.hex(PLUME_DEEP), S.ss(0.25, 0.0, p.y) * 0.6 + S.ss(0.4, 0.75, streak) * 0.55)
		c = S.mixc(c, S.hex(0xf0684a), S.ss(0.3, 0.1, streak) * 0.5)
		o.col = c
		o.kind = S.K_HAIR
		o.spec = 0.12
		o.flutter = S.ss(0.05, 0.3, p.y) * 0.7 + S.ss(-0.05, -0.2, p.z) * 0.6, 8, [], 0.7)
	var out := S.Builder.new()
	out.add(s)
	return out.build()


# ------------------------------------------------------------------ cape (bones c0..c2, in the space of its root joint)

static func _cape(_k) -> ArrayMesh:
	var s := S.Surf.new()
	var cols := 11
	var rows := 13
	var length := 0.9
	var burgundy := S.hex(BURGUNDY)
	var deep := S.hex(BURGUNDY_DEEP)
	var gold := S.hex(GOLD)
	# Two skins a finger apart: the outside, and a darker lining.
	for face in 2:
		var base := s.v.size()
		for r in rows:
			var v := float(r) / (rows - 1)
			var y := -v * length
			var half := lerpf(0.235, 0.33, pow(v, 0.8))
			for c in cols:
				var u := float(c) / (cols - 1) * 2.0 - 1.0
				# Folds deepen towards the hem.
				var fold := sin(u * 7.5) * 0.028 * v + sin(u * 3.0 + 1.0) * 0.02 * v
				# Gathered round the neck at the top, so it wraps the shoulders a little.
				var wrap := (1.0 - v) * (1.0 - v) * u * u * 0.09
				var z := fold + wrap - 0.006 * face
				s.v.append(Vector3(u * half, y, z))
				var hem := S.ss(0.93, 0.955, v)
				var cc := burgundy.lerp(deep, 0.25 + 0.35 * v + (S.fbm3(Vector3(u * 2.0, v * 3.0, 0.0)) - 0.5) * 0.4) if face == 0 else deep.lerp(Color(0.2, 0.06, 0.08), 0.4)
				if face == 0:
					cc = cc.lerp(gold, hem)
					cc = cc.lerp(gold, S.ss(0.93, 0.96, absf(u)) * 0.9)
				var shade := 0.72 + 0.28 * (0.5 + 0.5 * sin(u * 7.5 + 1.5)) if face == 0 else 0.6
				s.col.append(Color(cc.r, cc.g, cc.b, shade))
				var is_gold := face == 0 and (hem > 0.5 or absf(u) > 0.95)
				s.uv.append(Vector2(0.6, 1.0) if is_gold else Vector2(0.04, 0.0))
				s.uv2.append(Vector2(v * v * 0.9, S.K_METAL if is_gold else S.K_CLOTH))
				# Bones: c0 above the first joint, blending down the chain.
				var w0 := 1.0 - S.ss(0.18, 0.48, v)
				var w2 := S.ss(0.52, 0.82, v)
				var w1 := 1.0 - w0 - w2
				s.bones.append_array([0, 1, 2, 0])
				s.wts.append_array([w0, w1, w2, 0.0])
		for r in rows - 1:
			for c in cols - 1:
				var a := base + r * cols + c
				var b := a + 1
				var d := a + cols
				var e := d + 1
				if face == 0:
					s.idx.append_array([a, d, e, a, e, b])
				else:
					s.idx.append_array([a, e, d, a, b, e])
	# Normals from the sheet itself.
	s.n.resize(s.v.size())
	var t := 0
	while t < s.idx.size():
		var a := s.idx[t]
		var b := s.idx[t + 1]
		var c := s.idx[t + 2]
		var gn := (s.v[b] - s.v[a]).cross(s.v[c] - s.v[a])
		s.n[a] += gn
		s.n[b] += gn
		s.n[c] += gn
		t += 3
	for i in s.n.size():
		s.n[i] = s.n[i].normalized()
	# The outside faces backwards (-z) when he stands.
	if s.n[cols / 2].z > 0.0:
		t = 0
		while t < s.idx.size():
			var tmp := s.idx[t + 1]
			s.idx[t + 1] = s.idx[t + 2]
			s.idx[t + 2] = tmp
			t += 3
		for i in s.n.size():
			s.n[i] = -s.n[i]
	var out := S.Builder.new()
	out.add(s)
	# Clasps on the shoulders.
	for sx in [-0.2, 0.2]:
		var clasp := S.lathe([[0.0, -0.006], [0.034, -0.006], [0.04, 0.004], [0.03, 0.014, 1], [0.0, 0.022]], 10)
		clasp.fill(gold, 0.8, 1.0, S.K_METAL, 0)
		clasp.xform(Transform3D(Basis(Vector3(1, 0, 0), -PI / 2.0), Vector3(sx, -0.03, -0.012)))
		out.add(clasp)
	return out.build()


# ------------------------------------------------------------------ shield (faces +x of its joint)

static func _shield() -> ArrayMesh:
	var out := S.Builder.new()
	var gold := S.hex(GOLD)
	# A heater: flat top, sides curving to a point. Outline in (z across, y up).
	var outline := func(a: float) -> Vector2:
		# a runs 0..1 round the edge, starting at the top middle, going towards +z.
		var top := 0.24
		var hw := 0.19
		if a < 0.14:
			return Vector2(a / 0.14 * hw, top)
		if a > 0.86:
			return Vector2(-(1.0 - a) / 0.14 * hw, top)
		var t := (a - 0.14) / 0.72 * 2.0 - 1.0  # -1 at the right corner, +1 at the left
		var side := -signf(t) if t != 0.0 else 0.0
		var u := absf(t)  # 1 at a top corner, 0 at the point
		return Vector2(side * hw * sin(pow(u, 0.62) * PI / 2.0), lerpf(-0.30, top, pow(u, 1.25)))
	var n_edge := 40
	var rings := [[0.0, 0.03], [0.45, 0.027], [0.80, 0.019], [0.80, 0.019], [0.90, 0.024], [1.0, 0.014], [1.0, -0.012]]
	var s := S.Surf.new()
	var burg := S.hex(BURGUNDY)
	for ri in rings.size():
		var f: float = rings[ri][0]
		var bulge: float = rings[ri][1]
		for e in n_edge + 1:
			var o2: Vector2 = outline.call(float(e % n_edge) / n_edge)
			var z := o2.x * f
			var y := (o2.y + 0.03) * f - 0.03
			# The face curves round the arm.
			var x := bulge - z * z * 0.38
			s.v.append(Vector3(x, y, z))
			s.n.append(Vector3(1, 0, 0))
			var is_rim := ri >= 3
			var cc := gold if is_rim else burg.lerp(S.hex(BURGUNDY_DEEP), 0.15 + 0.5 * f * f + (S.fbm3(Vector3(z * 9.0, y * 9.0, 1.0)) - 0.5) * 0.4)
			if ri == 6:
				cc = S.hex(LEATHER_DARK)
			s.col.append(Color(cc.r, cc.g, cc.b, 0.75 if (ri == 2 or ri == 3) else 1.0))
			s.uv.append(Vector2(0.7, 1.0) if (is_rim and ri < 6) else Vector2(0.15, 0.0))
			s.uv2.append(Vector2(0.0, S.K_METAL if (is_rim and ri < 6) else S.K_LEATHER))
	for ri in rings.size() - 1:
		for e in n_edge:
			var a := ri * (n_edge + 1) + e
			var b := a + 1
			var c := a + n_edge + 1
			var d := c + 1
			s.idx.append_array([a, c, d, a, d, b])
	# Back: a fan.
	var back_c := s.v.size()
	s.v.append(Vector3(-0.012, -0.03, 0))
	s.n.append(Vector3(-1, 0, 0))
	s.col.append(Color(0.29, 0.17, 0.09, 0.8))
	s.uv.append(Vector2(0.15, 0.0))
	s.uv2.append(Vector2(0.0, S.K_LEATHER))
	var last := (rings.size() - 1) * (n_edge + 1)
	for e in n_edge:
		s.idx.append_array([back_c, last + e + 1, last + e])
	# Smooth normals from the faces.
	for i in s.n.size():
		s.n[i] = Vector3.ZERO
	var t := 0
	while t < s.idx.size():
		var a := s.idx[t]
		var b := s.idx[t + 1]
		var c := s.idx[t + 2]
		var gn := (s.v[b] - s.v[a]).cross(s.v[c] - s.v[a])
		s.n[a] += gn
		s.n[b] += gn
		s.n[c] += gn
		t += 3
	for i in s.n.size():
		s.n[i] = s.n[i].normalized() if s.n[i].length_squared() > 1e-12 else Vector3(1, 0, 0)
	# The grid is wound one way throughout: turn it all round if that way is inward.
	if s.n[n_edge + 1 + 3].x < 0.0:
		t = 0
		while t < s.idx.size():
			var tmp := s.idx[t + 1]
			s.idx[t + 1] = s.idx[t + 2]
			s.idx[t + 2] = tmp
			t += 3
		for i in s.n.size():
			s.n[i] = -s.n[i]
	s.bones.resize(s.v.size() * 4)
	s.wts.resize(s.v.size() * 4)
	out.add(s)
	# The device: the turnip again, larger.
	var turnip := S.lathe([[0.0, -0.13], [0.025, -0.095], [0.075, -0.035], [0.088, 0.025], [0.07, 0.07], [0.025, 0.09], [0.0, 0.094]], 12)
	turnip.fill(gold, 0.8, 1.0, S.K_METAL, 0)
	turnip.xform(Transform3D(Basis.from_scale(Vector3(0.3, 1.0, 1.0)), Vector3(0.03, -0.035, 0.0)))
	out.add(turnip)
	for a in [-0.55, 0.0, 0.55]:
		var leaf := S.sphere(0.026, 6, 4)
		leaf.fill(S.hex(LEAF), 0.2, 0.0, S.K_CLOTH, 0)
		leaf.xform(Transform3D(Basis(Vector3(1, 0, 0), a) * Basis.from_scale(Vector3(0.4, 2.3, 0.75)), Vector3(0.032, 0.09 + cos(a) * 0.03, sin(a) * 0.07)))
		out.add(leaf)
	var riv: Array = []
	for e in 10:
		var o2: Vector2 = outline.call((e + 0.5) / 10.0)
		riv.append(Vector3(0.026 - o2.x * o2.x * 0.81 * 0.38, (o2.y + 0.03) * 0.9 - 0.03, o2.x * 0.9))
	_rivets(out, riv, 0.011, 0, S.hex(STEEL_LIGHT))
	return out.build(false)


# ------------------------------------------------------------------ pauldron (left; in the space of the shoulder joint)

static func _pauldron() -> S.Surf:
	var all := S.Builder.new()
	var gold := S.hex(GOLD)
	# A big dome over the shoulder with two lames below it and a gold edge to each.
	var parts := [[0.185, 0.045, 0.045, 0.0, 1.0], [0.168, 0.05, -0.035, 0.22, 0.62], [0.150, 0.052, -0.10, 0.36, 0.56]]
	for pi_ in parts.size():
		var part: Array = parts[pi_]
		var r: float = part[0]
		var prof: Array = []
		var top_a: float = 0.0 if pi_ == 0 else 0.5
		for i in 8:
			var a := lerpf(-0.12, PI / 2.0 - top_a, i / 7.0)
			prof.append([cos(a) * r, sin(a) * r * part[4]])
		var dome := S.lathe(prof, 16)
		dome.fill(S.hex(STEEL), 0.8, 1.0, S.K_METAL, 0)
		dome.repaint(func(p: Vector3, n: Vector3, old: Color) -> Color:
			var c := S.mixc(S.hex(STEEL), S.hex(STEEL_LIGHT), S.ss(0.0, 0.9, n.y) * 0.65)
			c = S.mixc(c, S.hex(STEEL_DARK), (S.fbm3(p * 11.0 + Vector3(pi_ * 3.0, 0, 0)) - 0.5) * 0.45 + S.ss(0.02, -0.03, p.y) * 0.25)
			return Color(c.r, c.g, c.b, old.a))
		var xf := Transform3D(Basis(Vector3(0, 0, 1), -part[3] - 0.28) * Basis.from_scale(Vector3(1.0, 1.0, 1.08)), Vector3(part[1], part[2], 0.0))
		dome.xform(xf)
		all.add(dome)
		var rim := S.torus(cos(-0.12) * r, 0.012, 16, 4)
		rim.fill(gold, 0.75, 1.0, S.K_METAL, 0)
		rim.xform(xf * Transform3D(Basis.IDENTITY, Vector3(0, sin(-0.12) * r * part[4], 0)))
		all.add(rim)
	# A boss on top, because of course.
	var boss := S.lathe([[0.0, 0.0], [0.04, 0.0], [0.034, 0.014], [0.016, 0.03], [0.0, 0.05]], 8)
	boss.fill(gold, 0.8, 1.0, S.K_METAL, 0)
	boss.xform(Transform3D(Basis(Vector3(0, 0, 1), -0.28), Vector3(0.045 + sin(0.28) * 0.18, 0.045 + cos(0.28) * 0.18, 0.0)))
	all.add(boss)
	return _as_surf(all)
