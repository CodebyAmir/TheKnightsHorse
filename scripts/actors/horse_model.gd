# Pudding's body: the shape, paint and skin of the horse, sculpted in code.
# Use as:  const HorseModel = preload("res://scripts/actors/horse_model.gd")
#
# build(horse) returns the finished mesh for the joints of a Horse (scripts/actors/horse.gd)
# in their rest pose. It takes a few seconds, so tools/build_chars.gd runs it once and
# saves the result as res://models/chars/horse.res, which is what the game loads.
#
# Everything here is in the horse's own space: Y up, facing +Z, hooves on y = 0.
extends RefCounted

const S = preload("res://scripts/gfx/sculpt.gd")
const RigM = preload("res://scripts/gfx/rig.gd")

const BAKED := "res://models/chars/horse.res"

## Bones, in the order the mesh refers to them. [name, parent]
const BONES := [
	["body", ""], ["barrel", "body"], ["neck", "body"], ["neck2", "neck"], ["head", "neck2"], ["jaw", "head"],
	["ear_l", "head"], ["ear_r", "head"], ["lid_l", "head"], ["lid_r", "head"], ["nostril_l", "head"], ["nostril_r", "head"],
	["fl_hip", "body"], ["fl_knee", "fl_hip"], ["fl_fet", "fl_knee"],
	["fr_hip", "body"], ["fr_knee", "fr_hip"], ["fr_fet", "fr_knee"],
	["hl_hip", "body"], ["hl_knee", "hl_hip"], ["hl_fet", "hl_knee"],
	["hr_hip", "body"], ["hr_knee", "hr_hip"], ["hr_fet", "hr_knee"],
	["tail0", "body"], ["tail1", "tail0"], ["tail2", "tail1"], ["tail3", "tail2"],
	["mane0", "head"], ["mane1", "neck2"], ["mane2", "neck2"], ["mane3", "neck2"],
	["mane4", "neck"], ["mane5", "neck"], ["mane6", "neck"], ["mane7", "neck"],
	["stirrup_l", "body"], ["stirrup_r", "body"],
]

# Colours (sRGB).
const COAT := 0xd9a55b
const COAT_DEEP := 0xb97f3c
const COAT_LIGHT := 0xf0cd8e
const CREAM := 0xf6ecd4
const CREAM_SHADE := 0xd9c49a
const POINTS := 0x6e4a2a
const HOOF := 0x4a3b30
const HOOF_PALE := 0xa08a6c
const MUZZLE := 0xb58a7c
const MUZZLE_DARK := 0x5a4038
const INNER_EAR := 0xc99a86
const DARK := 0x241a16
const LEATHER := 0x7a4a28
const LEATHER_DARK := 0x4f2f1a
const CLOTH := 0x97303b
const CLOTH_DEEP := 0x6f1f2c
const GOLD := 0xe6bc4c
const STEEL := 0xc0c4cc
const BEDROLL := 0x6f8a5a

# Paint tags of the body.
const T_COAT := 0
const T_HOOF := 1
const T_MUZZLE := 2
const T_EAR_IN := 3
const T_MOUTH := 4
const T_SOCKET := 5

## Where the eyes sit, in the space of the skull pivot.
const EYE := Vector3(0.089, 0.14, -0.032)
const EYE_R := 0.038


static func bi(name: String) -> int:
	for i in BONES.size():
		if BONES[i][0] == name:
			return i
	push_error("no bone " + name)
	return 0


## Set by tools/build_chars.gd so that making a Horse does not sculpt (or load) anything.
static var no_mesh := false


## The baked mesh, or (slowly) a freshly sculpted one if it is missing.
static func mesh_for(horse) -> ArrayMesh:
	if no_mesh:
		return null
	if ResourceLoader.exists(BAKED):
		var m = load(BAKED)
		if m is ArrayMesh:
			return m
	push_warning("horse model is not baked: sculpting it now (run tools/build_chars.gd)")
	return build(horse)


static func _rest(n: Node3D, root: Node3D) -> Transform3D:
	return RigM.Rig.relative(n, root)


static func build(h, quality := 1.0) -> ArrayMesh:
	var t0 := Time.get_ticks_msec()
	var root: Node3D = h.root
	var body_sc := _body(h)
	var skull: Transform3D = _rest(h.jaw.get_parent(), root)
	var skull_inv := skull.affine_inverse()
	var head_p: Vector3 = _rest(h.head, root).origin
	var out := S.Builder.new()
	var painter := func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
		_paint_body(p, n, tagw, ao, o, skull_inv)

	# Three overlapping passes over the same shape: the body, finer legs, a finer head still.
	var head_plane := func(p: Vector3) -> float:
		return 0.35 * (p.y - head_p.y) + 0.94 * (p.z - head_p.z)
	var c_body := 0.046 / quality
	var c_legs := 0.029 / quality
	var c_head := 0.021 / quality
	var body := body_sc.mesh(c_body, [], func(p: Vector3) -> bool:
		return p.y > 0.77 and head_plane.call(p) < -0.055)
	body_sc.dress(body, painter)
	print("  body: %d triangles (%d ms, %d holes)" % [body.tri_count(), Time.get_ticks_msec() - t0, body_sc.holes])
	var legs := body_sc.mesh(c_legs, [AABB(Vector3(-0.5, -0.1, -1.1), Vector3(1.0, 0.95, 2.0))], func(p: Vector3) -> bool:
		return p.y < 0.80)
	body_sc.dress(legs, painter)
	print("  legs: %d triangles (%d ms, %d holes)" % [legs.tri_count(), Time.get_ticks_msec() - t0, body_sc.holes])
	var head := body_sc.mesh(c_head, [AABB(Vector3(-0.3, 1.55, 1.0), Vector3(0.6, 1.0, 0.95))], func(p: Vector3) -> bool:
		return head_plane.call(p) > -0.085)
	body_sc.dress(head, painter)
	print("  head: %d triangles (%d ms, %d holes)" % [head.tri_count(), Time.get_ticks_msec() - t0, body_sc.holes])
	out.add(body).add(legs).add(head)

	_eyes(out, skull)

	var hair_sc := _hair(h)
	var hair := hair_sc.mesh(0.038 / quality)
	hair_sc.dress(hair, func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
		_paint_hair(p, n, tagw, ao, o), 8, [body_sc], 0.8)
	print("  hair: %d triangles (%d ms, %d holes)" % [hair.tri_count(), Time.get_ticks_msec() - t0, hair_sc.holes])
	out.add(hair)

	body_sc.rebin(0.12)
	var before_tack := out.tri_count()
	_tack(out, h, body_sc, body)
	print("  tack: %d triangles (%d ms)" % [out.tri_count() - before_tack, Time.get_ticks_msec() - t0])
	print("  horse: %d triangles, %d corners, %d ms" % [out.tri_count(), out.v.size(), Time.get_ticks_msec() - t0])
	return out.build()


# ------------------------------------------------------------------ the body

static func _body(h) -> S.Sculpt:
	var root: Node3D = h.root
	var sc := S.Sculpt.new()
	var b_body := bi("body")
	var b_barrel := bi("barrel")
	var lr := {}
	for pair in [["fl_hip", "fr_hip"], ["fl_knee", "fr_knee"], ["fl_fet", "fr_fet"], ["hl_hip", "hr_hip"], ["hl_knee", "hr_knee"], ["hl_fet", "hr_fet"],
			["ear_l", "ear_r"], ["lid_l", "lid_r"], ["nostril_l", "nostril_r"]]:
		lr[bi(pair[0])] = bi(pair[1])

	# ---- trunk
	sc.tag(T_COAT).blend(0.11).soft(0.07)
	sc.bone(b_barrel)
	sc.ell(Vector3(0, 1.275, 0.08), Vector3(0.37, 0.395, 0.58))           # ribcage
	sc.ell(Vector3(0, 1.13, -0.14), Vector3(0.325, 0.25, 0.48))           # belly
	sc.bone(b_body)
	sc.ell(Vector3(0, 1.35, 0.56), Vector3(0.31, 0.39, 0.33))             # chest
	sc.cone(Vector3(0, 1.49, 0.30), Vector3(0, 1.47, -0.50), 0.165, 0.185) # back and loin
	sc.ell(Vector3(0, 1.675, 0.40), Vector3(0.08, 0.115, 0.25), Vector3(-0.14, 0, 0))  # withers
	sc.ell(Vector3(0, 1.345, -0.60), Vector3(0.37, 0.37, 0.385))          # hindquarters
	sc.ell(Vector3(0, 1.50, -0.60), Vector3(0.21, 0.205, 0.33), Vector3(0.20, 0, 0))   # croup
	var m0 := sc.prims.size()
	sc.blend(0.13)
	sc.ell(Vector3(0.095, 1.23, 0.775), Vector3(0.125, 0.17, 0.12))        # breast muscle
	sc.blend(0.10)
	sc.ell(Vector3(0.265, 1.37, 0.585), Vector3(0.10, 0.30, 0.185), Vector3(0.32, 0, 0))  # shoulder
	sc.blend(0.08)
	sc.ell(Vector3(0.185, 1.27, -0.80), Vector3(0.20, 0.31, 0.20), Vector3(0.12, 0, 0))  # buttock
	sc.blend(0.12)
	sc.ball(Vector3(0.25, 1.50, -0.47), 0.105)                             # point of the hip

	# ---- front leg (left; mirrored below)
	var f_hip: Vector3 = _rest(h.legs[0].hip, root).origin
	var f_knee: Vector3 = _rest(h.legs[0].knee, root).origin
	var f_fet: Vector3 = _rest(h.legs[0].fet, root).origin
	sc.bone(bi("fl_hip")).blend(0.07).soft(0.075)
	sc.cone(f_hip + Vector3(0.0, 0.05, 0.0), f_knee + Vector3(0, 0.07, 0.0), 0.135, 0.076, Vector3(0.88, 1, 1.12))  # forearm
	sc.ell(f_hip + Vector3(0.015, -0.13, 0.045), Vector3(0.09, 0.21, 0.115), Vector3(0.1, 0, 0))                    # its muscle
	sc.ball(f_hip + Vector3(-0.01, -0.02, -0.12), 0.082)                                                            # elbow
	sc.bone(bi("fl_knee")).blend(0.035).soft(0.035)
	sc.ell(f_knee + Vector3(0, 0.0, 0.008), Vector3(0.072, 0.085, 0.076))                                           # knee
	sc.cone(f_knee + Vector3(0, -0.03, 0.004), f_fet + Vector3(0, 0.085, 0.0), 0.056, 0.052)                        # cannon
	sc.cone(f_knee + Vector3(0, -0.06, -0.04), f_fet + Vector3(0, 0.08, -0.04), 0.032, 0.032)                       # tendon
	_foot(sc, f_fet, bi("fl_fet"))

	# ---- hind leg
	var r_hip: Vector3 = _rest(h.legs[2].hip, root).origin
	var r_hock: Vector3 = _rest(h.legs[2].knee, root).origin
	var r_fet: Vector3 = _rest(h.legs[2].fet, root).origin
	sc.bone(bi("hl_hip")).tag(T_COAT).blend(0.09).soft(0.085)
	sc.ell(r_hip + Vector3(-0.015, -0.06, 0.0), Vector3(0.155, 0.32, 0.25), Vector3(0.22, 0, 0))                    # thigh
	sc.ball(r_hip + Vector3(0.0, -0.22, 0.20), 0.105)                                                               # stifle
	sc.blend(0.06)
	sc.cone(r_hip + Vector3(0, -0.22, 0.02), r_hock + Vector3(0, 0.06, 0.02), 0.13, 0.076, Vector3(0.84, 1, 1.1))   # gaskin
	sc.cone(r_hock + Vector3(0, 0.09, -0.07), r_hock + Vector3(0, 0.30, -0.01), 0.038, 0.055)                       # hamstring
	sc.bone(bi("hl_knee")).blend(0.035).soft(0.035)
	sc.ell(r_hock + Vector3(0, 0.0, 0.004), Vector3(0.07, 0.09, 0.084))                                             # hock
	sc.ball(r_hock + Vector3(0, 0.075, -0.07), 0.045)                                                               # its point
	sc.cone(r_hock + Vector3(0, -0.04, 0.0), r_fet + Vector3(0, 0.085, 0.0), 0.059, 0.053)                          # cannon
	sc.cone(r_hock + Vector3(0, -0.05, -0.042), r_fet + Vector3(0, 0.08, -0.042), 0.033, 0.032)                     # tendon
	_foot(sc, r_fet, bi("hl_fet"))
	sc.mirror(m0, lr)

	# ---- neck: crest above, windpipe below, flat-sided
	var neck: Vector3 = _rest(h.neck, root).origin
	var neck2: Vector3 = _rest(h.neck2, root).origin
	var head: Vector3 = _rest(h.head, root).origin
	var axis := (head - neck).normalized()
	var perp := Vector3(0, axis.z, -axis.y)  # up and back, square to the neck
	sc.tag(T_COAT).blend(0.10).soft(0.10)
	sc.bone_chain([b_body, bi("neck"), bi("neck2"), bi("head")], [0.0, 0.30, 0.66, 1.0], neck - axis * 0.34, head + axis * 0.02)
	sc.cone(neck - axis * 0.12 + perp * 0.02, neck2 + perp * 0.02, 0.26, 0.175, Vector3(0.62, 1, 1))
	sc.cone(neck2 + perp * 0.02, head - axis * 0.04 - perp * 0.01, 0.175, 0.125, Vector3(0.64, 1, 1))
	sc.blend(0.07)
	sc.cone(neck - axis * 0.10 + perp * 0.19, neck2 + perp * 0.165, 0.07, 0.065)                                     # crest
	sc.cone(neck2 + perp * 0.165, head - axis * 0.05 + perp * 0.085, 0.065, 0.05)
	sc.cone(neck + axis * 0.02 - perp * 0.17, head - axis * 0.14 - perp * 0.085, 0.08, 0.055)                        # windpipe

	# ---- head, in the space of the skull (x across, y down the face, z towards the throat)
	var skull: Transform3D = _rest(h.jaw.get_parent(), root)
	sc.frame(skull)
	sc.bone(bi("head")).blend(0.05).soft(0.03)
	sc.ell(Vector3(0, 0.085, 0.0), Vector3(0.108, 0.125, 0.118))                                                     # cranium
	sc.cone(Vector3(0, 0.10, -0.03), Vector3(0, 0.50, -0.02), 0.098, 0.06, Vector3(1, 1, 0.92))                      # face
	sc.cone(Vector3(0, 0.02, -0.075), Vector3(0, 0.30, -0.085), 0.07, 0.045)                                         # forehead ridge
	var mh := sc.prims.size()
	sc.ell(Vector3(0.058, 0.175, 0.075), Vector3(0.058, 0.125, 0.115))                                               # cheek
	sc.blend(0.03)
	sc.ell(Vector3(0.078, 0.098, -0.07), Vector3(0.034, 0.05, 0.03))                                                 # brow
	sc.ball(Vector3(0.082, 0.20, -0.012), 0.03)                                                                      # cheekbone
	sc.mirror(mh, lr)
	sc.blend(0.045)
	sc.tag(T_MUZZLE)
	sc.ell(Vector3(0, 0.56, -0.012), Vector3(0.076, 0.085, 0.064))                                                   # muzzle
	sc.ball(Vector3(0, 0.622, -0.004), 0.054)                                                                        # upper lip
	mh = sc.prims.size()
	sc.blend(0.025)
	sc.bone(bi("nostril_l"))
	sc.ell(Vector3(0.05, 0.595, -0.046), Vector3(0.032, 0.044, 0.032))                                               # nostril wing
	sc.mirror(mh, lr)
	# The lower jaw.
	sc.bone(bi("jaw")).tag(T_COAT).blend(0.04)
	sc.cone(Vector3(0, 0.22, 0.11), Vector3(0, 0.53, 0.064), 0.06, 0.042, Vector3(1.05, 1, 0.8))
	mh = sc.prims.size()
	sc.ell(Vector3(0.055, 0.225, 0.125), Vector3(0.034, 0.105, 0.075))                                               # jaw bone
	sc.mirror(mh, lr)
	sc.tag(T_MUZZLE)
	sc.ell(Vector3(0, 0.575, 0.056), Vector3(0.054, 0.058, 0.038))                                                   # chin and lower lip
	# Dents: the mouth, the nostrils, the eye sockets.
	sc.tag(T_MOUTH).blend(0.014).skin(0.0)
	sc.ell(Vector3(0, 0.60, 0.024), Vector3(0.14, 0.13, 0.0085), Vector3(-0.10, 0, 0))
	sc.carve()
	mh = sc.prims.size()
	sc.blend(0.012)
	sc.ell(Vector3(0.058, 0.612, -0.064), Vector3(0.012, 0.026, 0.016), Vector3(0, 0, 0.5))
	sc.carve()
	sc.tag(T_SOCKET).blend(0.01)
	sc.ball(EYE, EYE_R + 0.0065)
	sc.carve()
	sc.mirror(mh, lr)
	sc.frame()
	sc.skin(1.0)

	# ---- ears, in the space of each ear pivot (y up the ear, z forward)
	for side in [1.0, -1.0]:
		var ear: Node3D = h.ear_l if side > 0.0 else h.ear_r
		sc.frame(_rest(ear, root))
		sc.bone(bi("ear_l") if side > 0.0 else bi("ear_r")).tag(T_COAT).blend(0.03).soft(0.02)
		sc.cone(Vector3(0, -0.01, 0.0), Vector3(0, 0.085, 0.0), 0.036, 0.046, Vector3(1, 1, 0.62))
		sc.cone(Vector3(0, 0.085, 0.0), Vector3(0, 0.205, -0.004), 0.046, 0.009, Vector3(1, 1, 0.62))
		sc.tag(T_EAR_IN).blend(0.012).skin(0.0)
		sc.cone(Vector3(side * 0.006, 0.05, 0.034), Vector3(side * 0.004, 0.165, 0.022), 0.03, 0.006)
		sc.carve()
		sc.skin(1.0)
	sc.frame()
	return sc


## Fetlock, pastern and hoof below the joint `f`.
static func _foot(sc: S.Sculpt, f: Vector3, bone: int) -> void:
	var tip_y := -f.y  # the ground, from the joint
	sc.bone(bone).tag(T_COAT).blend(0.03).soft(0.03)
	sc.ell(f + Vector3(0, 0.045, -0.004), Vector3(0.062, 0.066, 0.07))                       # fetlock
	sc.ball(f + Vector3(0, 0.02, -0.058), 0.036)                                             # the tuft behind it
	sc.cone(f + Vector3(0, 0.01, 0.002), f + Vector3(0, tip_y + 0.10, 0.03), 0.055, 0.06)    # pastern
	sc.tag(T_HOOF).blend(0.012)
	sc.cone(f + Vector3(0, tip_y + 0.095, 0.03), f + Vector3(0, tip_y + 0.005, 0.05), 0.068, 0.092, Vector3(0.95, 1, 1.1))
	# A flat sole.
	sc.skin(0.0)
	sc.box(Vector3(f.x, -0.1, f.z + 0.03), Vector3(0.25, 0.1, 0.25), 0.0)
	sc.carve()
	sc.skin(1.0)


static func _paint_body(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint, skull_inv: Transform3D) -> void:
	var coat := S.hex(COAT)
	var noise := S.fbm3(p * 5.0)
	# Sun-bleached above, shaded and paler below.
	var c := S.mixc(coat, S.hex(COAT_LIGHT), S.ss(1.25, 0.9, p.y) * 0.55 * S.ss(0.2, -0.7, n.y))
	c = S.mixc(c, S.hex(COAT_DEEP), S.ss(0.2, 0.95, n.y) * 0.35)
	c = S.mixc(c, S.hex(COAT_DEEP), (noise - 0.5) * 0.7)
	# Dapples over the quarters and the barrel.
	var dap := S.noise3(p * Vector3(13.0, 13.0, 13.0) + Vector3(3.1, 7.7, 1.3))
	var dap_w := S.ss(0.62, 0.8, dap) * S.ss(1.0, 1.25, p.y) * S.ss(0.75, 0.35, p.z) * 0.22
	c = S.mixc(c, S.hex(COAT_LIGHT), dap_w)
	# The dun's dark stripe along the spine.
	var top := S.ss(0.055, 0.02, absf(p.x)) * S.ss(0.75, 0.95, n.y) * S.ss(0.55, 0.35, p.z) * S.ss(-1.05, -0.9, p.z)
	c = S.mixc(c, S.hex(POINTS), top * 0.55)

	# Legs: three cream socks and one dark leg, for character.
	var leg := S.ss(0.80, 0.62, p.y)
	if leg > 0.0:
		var sock_leg := not (p.x < 0.0 and p.z > 0.0)
		var edge := 0.60 + (S.noise3(p * 23.0) - 0.5) * 0.10 + (0.05 if p.z < 0.0 else 0.0)
		var low := S.ss(edge + 0.05, edge - 0.03, p.y)
		if sock_leg:
			var cream := S.mixc(S.hex(CREAM), S.hex(CREAM_SHADE), S.ss(0.35, 0.05, p.y) * 0.6 + (noise - 0.5) * 0.5)
			c = S.mixc(c, cream, low)
		else:
			c = S.mixc(c, S.hex(POINTS), S.ss(0.72, 0.3, p.y) * 0.85)
	# Knees and hocks a touch darker.
	c = S.mixc(c, S.hex(COAT_DEEP), S.ss(0.10, 0.03, absf(p.y - 0.63)) * 0.25 * (1.0 - leg * 0.0))

	# Head (in the skull's space).
	var s := skull_inv * p
	var on_head := S.ss(-0.08, 0.02, s.y) * S.ss(1.0, 1.15, p.z)
	if on_head > 0.0:
		# The blaze: a cream stripe down the face, widening over the nose.
		var half := 0.012 + 0.022 * S.ss(0.06, 0.15, s.y) - 0.014 * S.ss(0.2, 0.40, s.y) + 0.016 * S.ss(0.44, 0.56, s.y) + (S.noise3(p * 40.0) - 0.5) * 0.010
		var blaze := S.ss(half + 0.007, half - 0.005, absf(s.x)) * S.ss(0.05, 0.10, s.y) * S.ss(0.0, -0.05, s.z) * on_head
		c = S.mixc(c, S.hex(CREAM), blaze * 0.95)
		# Darker round the eyes.
		var eye := Vector3(EYE.x * signf(s.x), EYE.y, EYE.z)
		c = S.mixc(c, S.hex(POINTS), S.ss(0.085, 0.045, (s - eye).length()) * 0.5)
	# Muzzle: soft grey-pink skin, darker at the lips and nostrils.
	var mz := tagw[T_MUZZLE]
	if mz > 0.0:
		var mcol := S.mixc(S.hex(MUZZLE), S.hex(MUZZLE_DARK), S.ss(0.56, 0.66, s.y) * 0.45 + (noise - 0.5) * 0.4)
		c = S.mixc(c, mcol, S.ss(0.25, 0.75, mz) * S.ss(0.47, 0.54, s.y))
	var hole := tagw[T_MOUTH] + tagw[T_SOCKET]
	c = S.mixc(c, S.hex(DARK), S.ss(0.3, 0.8, tagw[T_MOUTH]) * 0.9 + S.ss(0.35, 0.8, tagw[T_SOCKET]) * 0.75)
	c = S.mixc(c, S.hex(INNER_EAR), S.ss(0.2, 0.7, tagw[T_EAR_IN]))
	o.kind = S.K_COAT
	o.spec = 0.10
	# Hooves: dark horn (pale on the white legs), a band at the coronet.
	var hf := tagw[T_HOOF]
	if hf > 0.02:
		var pale := not (p.x < 0.0 and p.z > 0.0)
		var horn := S.mixc(S.hex(HOOF), S.hex(HOOF_PALE), (0.45 if pale else 0.0) + (S.noise3(p * Vector3(60, 8, 60)) - 0.5) * 0.35)
		horn = S.mixc(horn, S.hex(DARK), S.ss(0.035, 0.0, p.y) * 0.5)
		var w := S.ss(0.3, 0.7, hf)
		c = S.mixc(c, horn, w)
		if w > 0.5:
			o.kind = S.K_HORN
			o.spec = 0.45
	o.col = c
	if hole > 0.4:
		o.spec = 0.0


# ------------------------------------------------------------------ eyes

static func _eyes(out: S.Builder, skull: Transform3D) -> void:
	for side in [1.0, -1.0]:
		var c := skull * Vector3(EYE.x * side, EYE.y, EYE.z)
		# Eye space: x out of the head, y towards the brow, z down the face.
		var ex := (skull.basis * Vector3(side, 0, 0)).normalized()
		var ey := (skull.basis * Vector3(0, -0.25, -1)).normalized()
		ey = (ey - ex * ey.dot(ex)).normalized()
		var ez := ex.cross(ey)
		var eb := Basis(ex, ey, ez)
		var ball := S.sphere(EYE_R, 14, 10)
		ball.fill(S.hex(0x2a1a12), 1.0, 0.0, S.K_EYE, bi("head"))
		# A warm iris facing outward, dark pupil bar, darker rim.
		ball.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
			var d := p.normalized()
			var out_w := d.dot(Vector3(1, 0, 0))
			var c2 := S.mixc(S.hex(0x1a100c), S.hex(0x6b4020), S.ss(0.35, 0.8, out_w))
			c2 = S.mixc(c2, S.hex(0x0c0807), S.ss(0.93, 0.97, out_w) * S.ss(0.5, 0.2, absf(d.y) * 2.2))
			return Color(c2.r, c2.g, c2.b, old.a))
		ball.xform(Transform3D(eb, c))
		out.add(ball)
		# The glint that makes it alive.
		var glint := S.sphere(0.0075, 6, 4)
		glint.fill(Color(1, 1, 1), 0.0, 0.0, S.K_EYE, bi("head"))
		glint.xform(Transform3D(Basis.IDENTITY, c + (ex * 0.78 + ey * 0.42 - ez * 0.3).normalized() * (EYE_R - 0.0035)))
		out.add(glint)
		# Upper lid: a cap of skin over the top of the eye, on a bone of its own (it turns about z).
		var lid := S.Surf.new()
		var r := EYE_R + 0.004
		var na := 9
		var nb := 5
		for i in na + 1:
			var az := lerpf(-1.25, 1.25, float(i) / na)       # along the face
			for j in nb + 1:
				var el := lerpf(0.42, 1.75, float(j) / nb)   # from just above the pupil to behind the brow
				var d := Vector3(cos(el) * cos(az), sin(el) * cos(az), sin(az))
				lid.v.append(d * r)
				lid.n.append(d)
		for i in na:
			for j in nb:
				var a := i * (nb + 1) + j
				var b := a + nb + 1
				lid.idx.append_array([a, b, b + 1, a, b + 1, a + 1])
		S._fix_winding(lid)
		lid.fill(S.hex(0x8a5f38), 0.1, 0.0, S.K_COAT, bi("lid_l") if side > 0.0 else bi("lid_r"), 0.85)
		lid.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
			var el := atan2(p.y, p.x)
			var c2 := S.mixc(S.hex(0x3a2418), S.hex(0x8a5f36), S.ss(0.42, 0.8, el))
			return Color(c2.r, c2.g, c2.b, old.a))
		lid.xform(Transform3D(eb, c))
		out.add(lid)


## Rest transform of a lid bone in the head's space: at the eye, x out, y to the brow, z down the face.
static func lid_rest(head_to_skull: Transform3D, side: float) -> Transform3D:
	var c := head_to_skull * Vector3(EYE.x * side, EYE.y, EYE.z)
	var ex := (head_to_skull.basis * Vector3(side, 0, 0)).normalized()
	var ey := (head_to_skull.basis * Vector3(0, -0.25, -1)).normalized()
	ey = (ey - ex * ey.dot(ex)).normalized()
	return Transform3D(Basis(ex, ey, ex.cross(ey)), c)


# ------------------------------------------------------------------ mane and tail

static func _hair(h) -> S.Sculpt:
	var root: Node3D = h.root
	var sc := S.Sculpt.new()
	sc.tag(0).blend(0.05).soft(0.05)
	# Mane: locks hanging from the crest down the horse's right side (-x).
	var prev := Vector3.ZERO
	for i in range(1, h.mane.size()):
		var t := _rest(h.mane[i], root)
		var p := t.origin
		var along := Vector3(0, 0.75, 0.66)
		var crest := p + Vector3(0, 0.055, -0.065)
		var len_ := 0.37 + 0.04 * sin(i * 2.1) + (0.05 if i > 3 else 0.0)
		var mid := crest + Vector3(-0.115, -len_ * 0.42, -0.02)
		var tip := crest + Vector3(-0.13 - 0.02 * cos(i * 1.7), -len_, -0.03 + 0.03 * sin(i * 1.3))
		sc.bone(bi("mane%d" % i))
		sc.cone(crest + along * 0.05, crest - along * 0.05, 0.05, 0.05)
		sc.cone(crest, mid, 0.06, 0.056, Vector3(0.5, 1, 1.55))
		sc.cone(mid, tip, 0.056, 0.018, Vector3(0.5, 1, 1.3))
		# A second, shorter lock between this one and the last.
		if i > 1:
			var c2 := (crest + prev) * 0.5
			sc.cone(c2, c2 + Vector3(-0.125, -len_ * 0.72, 0.0), 0.056, 0.02, Vector3(0.5, 1, 1.5))
		prev = crest
	# Forelock: from the poll, falling between the ears onto the forehead.
	var fore := _rest(h.mane[0], root)
	var skull: Transform3D = _rest(h.jaw.get_parent(), root)
	sc.bone(bi("mane0"))
	var poll := skull * Vector3(0, -0.02, -0.105)
	sc.cone(poll + Vector3(0, 0.02, -0.04), skull * Vector3(-0.012, 0.07, -0.125), 0.05, 0.05, Vector3(1.1, 1, 1))
	sc.cone(skull * Vector3(-0.012, 0.07, -0.125), skull * Vector3(-0.03, 0.235, -0.118), 0.05, 0.016, Vector3(1.0, 1, 0.9))
	sc.cone(skull * Vector3(0.02, 0.05, -0.122), skull * Vector3(0.045, 0.175, -0.108), 0.04, 0.014)
	# Tail: thick from the dock, fullest two thirds down, ending in a point.
	var tp: Array = []
	for i in h.tail.size():
		tp.append(_rest(h.tail[i], root).origin)
	tp.append(tp[3] + Vector3(0, -0.34, 0.03))
	var radii := [0.07, 0.092, 0.128, 0.125, 0.03]
	sc.blend(0.05).soft(0.06)
	for i in 4:
		sc.bone(bi("tail%d" % i))
		sc.cone(tp[i], tp[i + 1], radii[i], radii[i + 1], Vector3(0.92, 1, 0.92))
		if i >= 1:
			# Loose strands for a broken outline.
			var a: Vector3 = tp[i]
			var b: Vector3 = tp[i + 1]
			sc.cone(a.lerp(b, 0.2) + Vector3(0.07, 0, -0.03), a.lerp(b, 1.0) + Vector3(0.085, -0.03, -0.02), 0.055, 0.03)
			sc.cone(a.lerp(b, 0.4) + Vector3(-0.07, 0, -0.02), a.lerp(b, 1.15) + Vector3(-0.07, 0.0, 0.02), 0.05, 0.026)
	return sc


static func _paint_hair(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
	var streak := S.noise3(Vector3(p.x * 26.0, p.y * 2.0, p.z * 26.0))
	var c := S.mixc(S.hex(CREAM), S.hex(CREAM_SHADE), S.ss(0.35, 0.75, streak) * 0.75)
	c = S.mixc(c, S.hex(0xfffaf0), S.ss(0.3, 0.1, streak) * 0.6)
	# The tail darkens a little towards the tip, as tails do.
	if p.z < -0.8:
		c = S.mixc(c, S.hex(0xc9b083), S.ss(1.2, 0.5, p.y) * 0.55)
		o.flutter = S.ss(1.2, 0.6, p.y) * 0.9
	else:
		o.flutter = S.ss(0.0, 0.25, -p.x - 0.05) * 0.8
	o.col = c
	o.kind = S.K_HAIR
	o.spec = 0.18
	o.ao = lerpf(1.0, ao, 0.5) / maxf(ao, 0.01)


# ------------------------------------------------------------------ tack

## Signed distance to a rounded rectangle (negative inside).
static func _rbox2(x: float, y: float, cx: float, cy: float, hx: float, hy: float, r: float) -> float:
	var qx := absf(x - cx) - (hx - r)
	var qy := absf(y - cy) - (hy - r)
	return Vector2(maxf(qx, 0.0), maxf(qy, 0.0)).length() + minf(maxf(qx, qy), 0.0) - r


static func _studs(out: S.Builder, pts: Array, r: float, bone: int, c: Color) -> void:
	for p: Vector3 in pts:
		var b := S.sphere(r, 5, 3)
		b.fill(c, 0.9, 1.0, S.K_METAL, bone)
		b.xform(Transform3D(Basis.IDENTITY, p))
		out.add(b)


static func _tack(out: S.Builder, h, body_sc: S.Sculpt, body: S.Surf) -> void:
	var root: Node3D = h.root
	var b_body := bi("body")
	var leather := S.hex(LEATHER)
	var leather_dark := S.hex(LEATHER_DARK)
	var gold := S.hex(GOLD)

	# ---- saddle blanket: a second skin over the back, burgundy with a gold border
	var blanket_in := func(p: Vector3) -> float:
		return _rbox2(p.z, p.y, -0.07, 1.52, 0.45, 0.33, 0.09)
	out.add(S.shell(body, blanket_in, 0.02, func(p: Vector3, n: Vector3, edge: float, o: S.Paint) -> void:
		var c := S.mixc(S.hex(CLOTH), S.hex(CLOTH_DEEP), S.ss(1.55, 1.2, p.y) * 0.7 + (S.fbm3(p * 9.0) - 0.5) * 0.5)
		# A row of gold diamonds inside the border.
		var u := absf(fmod(absf(p.z + 0.07) * 9.0, 1.0) - 0.5) + absf(edge + 0.085) * 9.0
		c = S.mixc(c, S.hex(GOLD), S.ss(0.34, 0.22, u) * S.ss(1.6, 1.5, p.y) * 0.85)
		o.col = c
		o.kind = S.K_CLOTH
		o.spec = 0.05
		o.ao = 0.75 + 0.25 * S.ss(-0.02, -0.12, edge)))
	out.add(S.shell(body, func(p: Vector3) -> float:
		return absf(blanket_in.call(p) + 0.021) - 0.021, 0.026, func(_p: Vector3, _n: Vector3, _edge: float, o: S.Paint) -> void:
		o.col = gold
		o.kind = S.K_METAL
		o.spec = 0.55
		o.metal = 1.0, 0.004, -1, false))
	# ---- saddle flaps: leather over the blanket
	var flap_in := func(p: Vector3) -> float:
		return _rbox2(p.z, p.y, -0.05, 1.56, 0.27, 0.28, 0.12)
	out.add(S.shell(body, flap_in, 0.036, func(p: Vector3, _n: Vector3, edge: float, o: S.Paint) -> void:
		var c := S.mixc(leather, leather_dark, S.ss(-0.05, 0.0, edge) * 0.8 + (S.fbm3(p * 14.0) - 0.5) * 0.5)
		o.col = S.mixc(c, S.hex(0xa0683a), S.ss(-0.10, -0.2, edge) * 0.35)
		o.kind = S.K_LEATHER
		o.spec = 0.3))

	# ---- the saddle itself
	var sd := S.Sculpt.new()
	sd.bone(b_body).tag(0).blend(0.05)
	sd.ell(Vector3(0, 1.692, -0.08), Vector3(0.20, 0.062, 0.285))                         # seat
	sd.ell(Vector3(0, 1.66, -0.08), Vector3(0.245, 0.07, 0.25))                           # its skirts
	sd.blend(0.04)
	sd.ell(Vector3(0, 1.755, 0.205), Vector3(0.115, 0.085, 0.055), Vector3(0.35, 0, 0))   # pommel
	sd.ball(Vector3(0, 1.84, 0.235), 0.034)                                               # horn
	sd.tag(1)
	sd.ell(Vector3(0, 1.765, -0.355), Vector3(0.20, 0.105, 0.05), Vector3(-0.38, 0, 0))   # cantle
	var saddle := sd.mesh(0.03, [], func(p: Vector3) -> bool:
		return body_sc.value(p) > -0.01)
	sd.dress(saddle, func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		var wear := S.fbm3(p * 12.0)
		var c := S.mixc(leather, leather_dark, tagw[1] * 0.75 + (wear - 0.5) * 0.6)
		# The seat is polished pale by years of knight.
		c = S.mixc(c, S.hex(0xa66d3c), S.ss(0.6, 0.95, n.y) * S.ss(0.2, 0.05, absf(p.z + 0.08)) * 0.55)
		o.col = c
		o.kind = S.K_LEATHER
		o.spec = 0.38, 8, [body_sc])
	out.add(saddle)
	var studs: Array = []
	for i in 7:
		var a := lerpf(-1.05, 1.05, i / 6.0)
		studs.append(Vector3(sin(a) * 0.185, 1.755 + cos(a) * 0.085 + 0.012, -0.385 - cos(a) * 0.032))
	for i in 3:
		var a := lerpf(-0.8, 0.8, i / 2.0)
		studs.append(Vector3(sin(a) * 0.10, 1.76 + cos(a) * 0.055, 0.262 - (1.0 - cos(a)) * 0.03))
	_studs(out, studs, 0.011, b_body, gold)

	# ---- girth and breast collar: straps that follow the body
	var girth := PackedVector3Array()
	for i in 13:
		var a := lerpf(-2.05, 2.05, i / 12.0)
		girth.append(Vector3(sin(a) * 0.55, 1.27 - cos(a) * 0.55, 0.10))
	out.add(S.ribbon(body_sc, girth, 0.075, 0.012, leather_dark, 0.3, 0.0, S.K_LEATHER))
	var collar := PackedVector3Array()
	for i in 15:
		var a := lerpf(-1.0, 1.0, i / 14.0)
		# From under the saddle flap on one side, round the breast, to the other.
		var z := 0.20 + cos(a * PI * 0.5) * 0.80
		collar.append(Vector3(sin(a * PI * 0.5) * 0.45, 1.50 - cos(a * PI * 0.5) * 0.15, z))
	out.add(S.ribbon(body_sc, collar, 0.06, 0.012, leather, 0.3, 0.0, S.K_LEATHER))
	var chest: Vector3 = body_sc.snap(Vector3(0, 1.35, 1.0), 8)
	var medal := S.lathe([[0.0, -0.004], [0.05, -0.004], [0.058, 0.004], [0.05, 0.012, 1], [0.034, 0.014], [0.0, 0.022]], 10)
	medal.fill(gold, 0.8, 1.0, S.K_METAL, b_body)
	medal.xform(Transform3D(Basis(Vector3.RIGHT, PI / 2.0 - 0.15), chest + Vector3(0, 0, 0.008)))
	out.add(medal)
	for side in [1.0, -1.0]:
		var bk := S.block(Vector3(0.012, 0.03, 0.045), 0.006)
		bk.fill(gold, 0.8, 1.0, S.K_METAL, bi("barrel"))
		bk.xform(Transform3D(Basis.IDENTITY, body_sc.snap(Vector3(side * 0.42, 1.05, 0.10), 8) + Vector3(side * 0.012, 0, 0)))
		out.add(bk)

	# ---- bridle (laid out in the skull's space: x across, y down the face, z towards the throat)
	var skull: Transform3D = _rest(h.jaw.get_parent(), root)
	var sk := func(pts: Array) -> PackedVector3Array:
		var o := PackedVector3Array()
		for q: Vector3 in pts:
			o.append(skull * q)
		return o
	var loop := func(y: float, rx: float, rz: float, cz: float, tilt: float) -> PackedVector3Array:
		var o := PackedVector3Array()
		for i in 12:
			var a := i / 12.0 * TAU
			o.append(skull * Vector3(sin(a) * rx, y + cos(a) * tilt, cz - cos(a) * rz))
		return o
	out.add(S.ribbon(body_sc, loop.call(0.455, 0.12, 0.12, 0.02, -0.02), 0.03, 0.009, leather, 0.3, 0.0, S.K_LEATHER, 0.025, 0.0, true))  # noseband
	out.add(S.ribbon(body_sc, sk.call([Vector3(0.105, 0.035, -0.03), Vector3(0.07, 0.045, -0.10), Vector3(0, 0.05, -0.13),
		Vector3(-0.07, 0.045, -0.10), Vector3(-0.105, 0.035, -0.03)]), 0.028, 0.009, leather, 0.3, 0.0, S.K_LEATHER, 0.025))             # browband
	out.add(S.ribbon(body_sc, sk.call([Vector3(0.105, 0.04, 0.0), Vector3(0.09, -0.06, 0.02), Vector3(0, -0.10, 0.02),
		Vector3(-0.09, -0.06, 0.02), Vector3(-0.105, 0.04, 0.0)]), 0.03, 0.009, leather, 0.3, 0.0, S.K_LEATHER, 0.025))                   # crownpiece, behind the ears
	out.add(S.ribbon(body_sc, sk.call([Vector3(0.10, 0.03, 0.03), Vector3(0.09, 0.12, 0.17), Vector3(0, 0.15, 0.23),
		Vector3(-0.09, 0.12, 0.17), Vector3(-0.10, 0.03, 0.03)]), 0.022, 0.008, leather_dark, 0.3, 0.0, S.K_LEATHER, 0.025))              # throat-latch
	for side in [1.0, -1.0]:
		out.add(S.ribbon(body_sc, sk.call([Vector3(side * 0.105, 0.03, -0.005), Vector3(side * 0.11, 0.22, 0.02), Vector3(side * 0.10, 0.44, 0.035),
			Vector3(side * 0.085, 0.50, 0.05)]), 0.026, 0.009, leather, 0.3, 0.0, S.K_LEATHER, 0.03))                                      # cheek strap
		var bit := skull * Vector3(side * 0.085, 0.515, 0.055)
		bit = body_sc.snap(bit, 8)
		var ring := S.torus(0.034, 0.0075, 12, 6)
		ring.fill(gold, 0.85, 1.0, S.K_METAL, bi("head"))
		ring.xform(Transform3D(skull.basis * Basis(Vector3(0, 0, 1), PI / 2.0), bit + skull.basis * Vector3(side * 0.012, 0.012, 0.0)))
		out.add(ring)
		_studs(out, [body_sc.snap(skull * Vector3(side * 0.108, 0.04, -0.02), 8) + skull.basis * Vector3(side * 0.012, 0, 0),
			body_sc.snap(skull * Vector3(side * 0.10, 0.45, 0.03), 8) + skull.basis * Vector3(side * 0.012, 0, 0)], 0.012, bi("head"), gold)

	# ---- stirrups: a leather and an iron, each on a joint of its own so they swing
	for side in [1.0, -1.0]:
		var top: Vector3 = _rest(h.stirrups[0 if side > 0.0 else 1], root).origin
		var bone := bi("stirrup_l") if side > 0.0 else bi("stirrup_r")
		var strap := S.block(Vector3(0.006, 0.14, 0.022), 0.004)
		strap.fill(leather_dark, 0.3, 0.0, S.K_LEATHER, bone)
		strap.xform(Transform3D(Basis.IDENTITY, top + Vector3(side * 0.012, -0.14, 0)))
		out.add(strap)
		var iron := S.torus(0.07, 0.011, 12, 5)
		iron.fill(S.hex(STEEL), 0.8, 1.0, S.K_METAL, bone)
		iron.xform(Transform3D(Basis(Vector3(0, 0, 1), PI / 2.0) * Basis.from_scale(Vector3(1.0, 1.0, 0.8)), top + Vector3(side * 0.012, -0.345, 0)))
		out.add(iron)
		var tread := S.block(Vector3(0.012, 0.008, 0.058), 0.004)
		tread.fill(S.hex(STEEL), 0.7, 1.0, S.K_METAL, bone)
		tread.xform(Transform3D(Basis.IDENTITY, top + Vector3(side * 0.012, -0.408, 0)))
		out.add(tread)

	# ---- bedroll and saddlebag: he packed for glory, mostly snacks
	var roll_prof: Array = []
	for i in 7:
		var a := i / 6.0 * PI * 0.5
		roll_prof.append([sin(a) * 0.105, -0.29 - (1.0 - sin(a)) * 0.0 - cos(a) * 0.02 + 0.02])
	for i in 7:
		var a := (1.0 - i / 6.0) * PI * 0.5
		roll_prof.append([sin(a) * 0.105, 0.29 + cos(a) * 0.02 - 0.02])
	var roll := S.lathe(roll_prof, 12)
	roll.fill(S.hex(BEDROLL), 0.04, 0.0, S.K_CLOTH, b_body)
	roll.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		# Rolled layers show as rings on the ends, and it is tied in two places.
		var r := Vector2(p.x, p.z).length()
		var c := S.mixc(S.hex(BEDROLL), S.hex(0x4f6a40), S.ss(0.25, 0.29, absf(p.y)) * (0.5 + 0.5 * sin(r * 190.0)) * 0.8)
		return Color(c.r, c.g, c.b, old.a))
	roll.xform(Transform3D(Basis(Vector3(0, 0, 1), PI / 2.0), Vector3(0, 1.765, -0.565)))
	out.add(roll)
	for sx in [-0.16, 0.16]:
		var tie := S.torus(0.109, 0.011, 12, 5)
		tie.fill(leather_dark, 0.3, 0.0, S.K_LEATHER, b_body)
		tie.xform(Transform3D(Basis(Vector3(0, 0, 1), PI / 2.0), Vector3(sx, 1.765, -0.565)))
		out.add(tie)
	var bag := S.Sculpt.new()
	bag.bone(b_body).tag(0).blend(0.02)
	var bag_c: Vector3 = body_sc.snap(Vector3(0.42, 1.44, -0.54), 8) + Vector3(0.045, 0, 0)
	bag.box(bag_c, Vector3(0.065, 0.13, 0.16), 0.04, Vector3(0, 0, -0.22))
	bag.tag(1).blend(0.012)
	bag.box(bag_c + Vector3(0.022, 0.075, 0), Vector3(0.062, 0.075, 0.172), 0.035, Vector3(0, 0, -0.22))
	var bag_s := bag.mesh(0.028, [], func(p: Vector3) -> bool:
		return body_sc.value(p) > -0.01)
	bag.dress(bag_s, func(p: Vector3, _n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(S.mixc(leather, leather_dark, tagw[1] * 0.8), S.hex(0x9a643a), (S.fbm3(p * 16.0) - 0.5) * 0.7)
		o.kind = S.K_LEATHER
		o.spec = 0.3, 8, [body_sc])
	out.add(bag_s)
	var buckle := S.block(Vector3(0.008, 0.022, 0.022), 0.005)
	buckle.fill(gold, 0.8, 1.0, S.K_METAL, b_body)
	buckle.xform(Transform3D(Basis(Vector3(0, 0, 1), -0.22), bag_c + Vector3(0.088, 0.02, 0)))
	out.add(buckle)
