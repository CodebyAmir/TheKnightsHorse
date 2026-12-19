# The squire's body (and the brigands', and the things they hold), sculpted in code.
# Use as:  const HeroModel = preload("res://scripts/actors/hero_model.gd")
#
# Wren is Sir Osric's squire: a padded gambeson that has seen weather, a rust-coloured
# hood worn down round the shoulders, a belt of pouches, a satchel, good boots and a
# face that has heard every one of Sir Osric's speeches. The same body, dressed and
# painted another way, makes the brigands of the hills (see LOOKS and build()).
#
# Everything here is in the character's own space: Y up, facing +Z, metres, feet on
# y = 0, in the rest pose (standing straight, arms hanging, palms in). The joints are
# described once, in JOINTS; scripts/survival/hero/body.gd makes its pivots from them.
#
# tools/build_chars.gd runs build_all() once and saves the meshes in res://models/chars/
# (hero_<look>.res for bodies, hero_tool_<id>.res for held things); the game loads those.
extends RefCounted

const S = preload("res://scripts/gfx/sculpt.gd")

const DIR := "res://models/chars/"

## The joints: [name, parent ("" = the character's root), offset from the parent at rest].
const JOINTS := [
	["hips", "", Vector3(0, 0.94, 0)],
	["spine", "hips", Vector3(0, 0.08, 0)],
	["chest", "spine", Vector3(0, 0.20, 0)],
	["neck", "chest", Vector3(0, 0.26, -0.01)],
	["head", "neck", Vector3(0, 0.10, 0.01)],
	["clav_l", "chest", Vector3(0.035, 0.21, -0.005)],
	["shoulder_l", "clav_l", Vector3(0.155, -0.015, 0.0)],
	["elbow_l", "shoulder_l", Vector3(0, -0.275, 0)],
	["hand_l", "elbow_l", Vector3(0, -0.25, 0)],
	["fingers_l", "hand_l", Vector3(0, -0.075, 0)],
	["clav_r", "chest", Vector3(-0.035, 0.21, -0.005)],
	["shoulder_r", "clav_r", Vector3(-0.155, -0.015, 0.0)],
	["elbow_r", "shoulder_r", Vector3(0, -0.275, 0)],
	["hand_r", "elbow_r", Vector3(0, -0.25, 0)],
	["fingers_r", "hand_r", Vector3(0, -0.075, 0)],
	["thigh_l", "hips", Vector3(0.10, -0.05, 0)],
	["knee_l", "thigh_l", Vector3(0, -0.42, 0)],
	["ankle_l", "knee_l", Vector3(0, -0.40, 0)],
	["thigh_r", "hips", Vector3(-0.10, -0.05, 0)],
	["knee_r", "thigh_r", Vector3(0, -0.42, 0)],
	["ankle_r", "knee_r", Vector3(0, -0.40, 0)],
]

## Bones of the skin, in the order the mesh refers to them (the same as JOINTS).
static var BONES: Array = _bones()

## Where things held in the fist sit, in the space of the hand joint. The haft of a held
## thing runs along the grip's +Z; its working end (blade, head, point) is out at +Z
## and its edge faces the grip's +Y.
const GRIP_L := Vector3(-0.022, -0.098, 0.004)
const GRIP_R := Vector3(0.022, -0.098, 0.004)

# Paint tags of the body.
const T_COAT := 0
const T_SKIN := 1
const T_HAIR := 2
const T_SOLE := 3
const T_PANTS := 4
const T_BOOT := 5
const T_BROW := 6
const T_CUFF := 7

## How a body is dressed. Colours are 0xRRGGBB. (COMBAT: copy one and change it.)
##   armour    "gambeson" (quilted jacket) | "jerkin" (studded leather)
##   headgear  "cowl" (hood down round the shoulders) | "hood" (hood up) | "cap" | "bare"
##   satchel, scarf (a cloth over nose and mouth), beard, freckles, badge (the turnip)
const SQUIRE := {
	"armour": "gambeson", "headgear": "cowl", "satchel": true, "scarf": false, "beard": false, "freckles": true, "badge": true,
	"coat": 0x3c7685, "coat_dark": 0x24505c, "hood": 0xc4622d, "hood_dark": 0x8a3d1a,
	"pants": 0x5b4636, "boot": 0x6e4527, "boot_dark": 0x3f2718, "leather": 0x7c4b29, "leather_dark": 0x4d2e19,
	"satchel_col": 0xa06c3d, "glove": 0x8a5a33, "skin": 0xe5b590, "skin_rosy": 0xdb8f78, "hair": 0x7a3f20, "hair_dark": 0x4a230f,
	"eye": 0x4f7a3a, "scarf_col": 0x6a6a5a,
}
const BRIGAND_A := {
	"armour": "jerkin", "headgear": "hood", "satchel": false, "scarf": true, "beard": false, "freckles": false, "badge": false,
	"coat": 0x5e4a36, "coat_dark": 0x3a2c20, "hood": 0x3f4a3a, "hood_dark": 0x252d22,
	"pants": 0x3e3a34, "boot": 0x4a3020, "boot_dark": 0x2a1a10, "leather": 0x5a3a22, "leather_dark": 0x34200f,
	"satchel_col": 0x7a5530, "glove": 0x3e2a1a, "skin": 0xc98f6a, "skin_rosy": 0xb8705a, "hair": 0x2a1d15, "hair_dark": 0x140c08,
	"eye": 0x5a3b22, "scarf_col": 0x7a2a22,
}
const BRIGAND_B := {
	"armour": "gambeson", "headgear": "cap", "satchel": false, "scarf": false, "beard": true, "freckles": false, "badge": false,
	"coat": 0x8a3a2e, "coat_dark": 0x5a2018, "hood": 0x4d4436, "hood_dark": 0x2e281f,
	"pants": 0x4a4236, "boot": 0x5a3a22, "boot_dark": 0x301e10, "leather": 0x6a4426, "leather_dark": 0x3e2614,
	"satchel_col": 0x7a5530, "glove": 0x5a3a22, "skin": 0xd9a27c, "skin_rosy": 0xc77d66, "hair": 0x5a4a3a, "hair_dark": 0x2e241a,
	"eye": 0x3a4a5a, "scarf_col": 0x6a6a5a,
}
const LOOKS := {"squire": SQUIRE, "brigand_a": BRIGAND_A, "brigand_b": BRIGAND_B}

## The player's own squire, made in the character creator (scripts/survival/hero/looks.gd):
## the squire's clothes, a finer head of its own (hero_custom_head.res) that bends by the
## MORPHS below, and hair and beards as separate pieces (HAIRS, BEARDS). The face is painted
## by shaders/hero.gdshader (eyes, brows, lips, freckles, paint, scars), not baked in.
const CUSTOM := {
	"custom": true, "armour": "gambeson", "headgear": "cowl", "satchel": true, "scarf": false, "beard": false, "freckles": false, "badge": true,
	"coat": 0x3c7685, "coat_dark": 0x24505c, "hood": 0xc4622d, "hood_dark": 0x8a3d1a,
	"pants": 0x5b4636, "boot": 0x6e4527, "boot_dark": 0x3f2718, "leather": 0x7c4b29, "leather_dark": 0x4d2e19,
	"satchel_col": 0xa06c3d, "glove": 0x8a5a33, "skin": 0xe5b590, "skin_rosy": 0xdb8f78, "hair": 0x9a8f80, "hair_dark": 0x4f463c,
	"eye": 0x4f7a3a, "scarf_col": 0x6a6a5a,
}
## The colours the custom pieces are baked in; the shader swaps them for the chosen ones.
const SKIN_BASE := 0xe5b590
const HAIR_BASE := 0x9a8f80
const HAIR_BASE_DARK := 0x4f463c
## Hair and beard pieces (no mesh for "bald" and "none").
const HAIRS := ["tousled", "cropped", "long", "braid", "bun", "crest", "curly", "bald"]
const BEARDS := ["none", "short", "full", "moustache", "goatee"]
## What goes round the creator's squire's neck, as pieces too (no mesh for "none"):
## the dagged cowl, a plain-edged one, or the hood up (which hides the hair).
const GEARS := ["cowl", "mantle", "hood", "none"]
## The face's shape keys: each moves part of the head (see morph_at). Weights -1 to 1.
const MORPHS := ["head_w", "head_h", "head_d", "face_len", "jaw_w", "chin", "chin_w", "cheekbones", "cheeks",
	"brow_ridge", "forehead", "eye_size", "eye_gap", "eye_height", "eye_tilt", "eye_depth",
	"nose_len", "nose_w", "nose_height", "nose_bridge", "nose_tip", "mouth_w", "lips", "mouth_height", "ears", "ear_point"]
## Where the eyes sit (the shader paints the irises round these).
const EYE_AT := Vector3(0.04, 1.671, 0.085)
const EYE_R := 0.0158

## Things that can be held, with the point that does the work (in grip space, for hit
## tests), which hand, and how it is carried when put away ("back" or "hip").
const ITEMS := {
	"axe_stone": {"tip": Vector3(0, 0.10, 0.50), "hand": "main", "stow": "back", "kind": "axe"},
	"axe_iron": {"tip": Vector3(0, 0.12, 0.56), "hand": "main", "stow": "back", "kind": "axe"},
	"pick_stone": {"tip": Vector3(0, 0.20, 0.50), "hand": "main", "stow": "back", "kind": "pick"},
	"pick_iron": {"tip": Vector3(0, 0.24, 0.55), "hand": "main", "stow": "back", "kind": "pick"},
	"sword": {"tip": Vector3(0, 0, 0.86), "hand": "main", "stow": "hip", "kind": "blade"},
	"spear": {"tip": Vector3(0, 0, 1.30), "hand": "main", "stow": "back", "kind": "spear"},
	"club": {"tip": Vector3(0, 0, 0.62), "hand": "main", "stow": "hip", "kind": "club"},
	"knife": {"tip": Vector3(0, 0, 0.27), "hand": "main", "stow": "hip", "kind": "blade"},
	"hammer": {"tip": Vector3(0, 0.07, 0.40), "hand": "main", "stow": "hip", "kind": "hammer"},
	"torch": {"tip": Vector3(0, 0, 0.52), "hand": "off", "stow": "hip", "kind": "torch"},
	"shield": {"tip": Vector3(0.06, 0, 0.0), "hand": "off", "stow": "back", "kind": "shield"},
}

static var no_mesh := false


static func _bones() -> Array:
	var out: Array = []
	for j: Array in JOINTS:
		out.append([j[0], j[1]])
	return out


static func bi(name: String) -> int:
	for i in JOINTS.size():
		if JOINTS[i][0] == name:
			return i
	push_error("no bone " + name)
	return 0


## Where a joint sits in the rest pose, in the character's space.
static func joint_pos(name: String) -> Vector3:
	var p := Vector3.ZERO
	var cur := name
	while cur != "":
		var j: Array = JOINTS[bi(cur)]
		p += j[2]
		cur = j[1]
	return p


static func path_of(look_id: String) -> String:
	return DIR + "hero_" + look_id + ".res"


static func tool_path(id: String) -> String:
	return DIR + "hero_tool_" + id + ".res"


## The baked body for a look id ("squire", "brigand_a", ...), or (slowly) a freshly
## sculpted one if it is missing.
static func mesh_for(look_id: String) -> ArrayMesh:
	if no_mesh:
		return null
	if ResourceLoader.exists(path_of(look_id)):
		return load(path_of(look_id))
	push_warning("hero look %s is not baked: sculpting it now (run tools/build_chars.gd)" % look_id)
	return build(LOOKS.get(look_id, SQUIRE))


## The baked mesh of a held thing, or a freshly made one.
static func tool_mesh(id: String) -> ArrayMesh:
	if no_mesh or not ITEMS.has(id):
		return null
	if ResourceLoader.exists(tool_path(id)):
		return load(tool_path(id))
	return build_tool(id)


## [[path, ArrayMesh], ...]: every look and every held thing, for tools/build_chars.gd.
static func build_all(quality := 1.0) -> Array:
	var out: Array = []
	for id: String in LOOKS:
		var t0 := Time.get_ticks_msec()
		var m := build(LOOKS[id], quality)
		print("  %s: %d triangles, %d ms" % [id, _tris(m), Time.get_ticks_msec() - t0])
		out.append([path_of(id), m])
	out.append_array(build_custom(quality))
	for id: String in ITEMS:
		var m := build_tool(id)
		print("  tool %s: %d triangles" % [id, _tris(m)])
		out.append([tool_path(id), m])
	return out


static func _tris(m: ArrayMesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		n += m.surface_get_array_index_len(s) / 3
	return n


static func _c(look: Dictionary, key: String) -> Color:
	return S.hex(int(look.get(key, SQUIRE[key])))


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


## A piece that rides on one bone only.
static func _on_bone(s: S.Surf, bone: int) -> S.Surf:
	for i in s.v.size():
		s.bones[i * 4] = bone
		s.wts[i * 4] = 1.0
		for q in range(1, 4):
			s.bones[i * 4 + q] = 0
			s.wts[i * 4 + q] = 0.0
	return s


# ------------------------------------------------------------------ the body

## Trunk, legs and head: one smooth volume.
static func _body_sculpt(look: Dictionary) -> S.Sculpt:
	var sc := S.Sculpt.new()
	var lr := {bi("thigh_l"): bi("thigh_r"), bi("knee_l"): bi("knee_r"), bi("ankle_l"): bi("ankle_r")}
	var jerkin: bool = look.armour == "jerkin"
	# ---- trunk: young and lean, the padding does the rest
	sc.tag(T_COAT).blend(0.05).soft(0.05)
	sc.bone(bi("chest"))
	sc.ell(Vector3(0, 1.31, 0.005), Vector3(0.166, 0.15, 0.122))                 # chest
	sc.cone(Vector3(-0.15, 1.415, -0.012), Vector3(0.15, 1.415, -0.012), 0.066, 0.066)  # shoulders
	sc.bone_chain([bi("spine"), bi("chest")], [0.0, 1.0], Vector3(0, 1.02, 0), Vector3(0, 1.26, 0))
	sc.ell(Vector3(0, 1.13, 0.012), Vector3(0.146, 0.13, 0.112))                 # waist
	sc.bone(bi("hips"))
	sc.ell(Vector3(0, 0.955, 0.0), Vector3(0.156, 0.105, 0.116))                 # hips
	# The collar of the jacket, padded and buttoned high.
	sc.bone_chain([bi("chest"), bi("neck")], [0.0, 1.0], Vector3(0, 1.43, 0), Vector3(0, 1.52, 0))
	sc.blend(0.03)
	sc.cone(Vector3(0, 1.43, -0.012), Vector3(0, 1.495, -0.008), 0.084 if not jerkin else 0.076, 0.072)
	# ---- legs: breeches, then boots
	var m0 := sc.prims.size()
	sc.tag(T_PANTS).blend(0.035).soft(0.045)
	sc.bone(bi("thigh_l"))
	sc.cone(Vector3(0.10, 0.90, 0.0), Vector3(0.10, 0.52, 0.004), 0.084, 0.062)  # thigh
	sc.bone(bi("knee_l")).soft(0.035)
	sc.ell(Vector3(0.10, 0.47, 0.012), Vector3(0.062, 0.066, 0.066))             # knee
	sc.cone(Vector3(0.10, 0.45, 0.0), Vector3(0.10, 0.16, 0.0), 0.06, 0.048)     # shin
	sc.ell(Vector3(0.10, 0.36, -0.022), Vector3(0.056, 0.085, 0.058))            # calf
	sc.tag(T_BOOT).blend(0.012)
	sc.cone(Vector3(0.10, 0.30, -0.006), Vector3(0.10, 0.11, 0.0), 0.069, 0.064)  # boot shaft
	sc.tag(T_CUFF).blend(0.01)
	sc.ell(Vector3(0.10, 0.31, -0.006), Vector3(0.079, 0.032, 0.079))            # folded cuff
	sc.tag(T_BOOT).blend(0.025)
	sc.bone(bi("ankle_l")).soft(0.03)
	sc.ball(Vector3(0.10, 0.085, -0.004), 0.064)                                  # ankle
	sc.cone(Vector3(0.10, 0.062, -0.01), Vector3(0.10, 0.052, 0.155), 0.062, 0.054, Vector3(1.12, 1, 1))  # foot
	sc.ball(Vector3(0.10, 0.058, -0.04), 0.058)                                   # heel
	sc.tag(T_SOLE).blend(0.008).skin(0.0)
	sc.box(Vector3(0.10, -0.1, 0.06), Vector3(0.2, 0.1, 0.3), 0.0)
	sc.carve()
	sc.skin(1.0)
	sc.mirror(m0, lr)
	# ---- neck
	sc.tag(T_SKIN).blend(0.03).soft(0.035)
	sc.bone_chain([bi("chest"), bi("neck"), bi("head")], [0.0, 0.45, 1.0], Vector3(0, 1.45, 0), Vector3(0, 1.61, 0))
	sc.cone(Vector3(0, 1.44, -0.014), Vector3(0, 1.60, -0.002), 0.056, 0.05)
	if look.get("custom", false):
		_face_sculpt(sc)
		return sc
	# ---- head: a face that has heard every one of his speeches
	sc.bone(bi("head")).tag(T_SKIN).blend(0.03).soft(0.03)
	sc.ell(Vector3(0, 1.686, -0.008), Vector3(0.106, 0.116, 0.116))              # skull
	sc.ell(Vector3(0, 1.626, 0.026), Vector3(0.084, 0.072, 0.086))               # face and jaw
	sc.ball(Vector3(0, 1.574, 0.066), 0.029)                                     # chin
	sc.ell(Vector3(0.05, 1.628, 0.068), Vector3(0.036, 0.031, 0.03))
	sc.ell(Vector3(-0.05, 1.628, 0.068), Vector3(0.036, 0.031, 0.03))            # cheeks
	sc.blend(0.016)
	sc.cone(Vector3(0, 1.67, 0.101), Vector3(0, 1.638, 0.121), 0.013, 0.018)     # a button nose
	sc.ell(Vector3(0.104, 1.664, -0.004), Vector3(0.018, 0.03, 0.021))
	sc.ell(Vector3(-0.104, 1.664, -0.004), Vector3(0.018, 0.03, 0.021))          # ears
	sc.blend(0.016)
	sc.ell(Vector3(0.04, 1.672, 0.1), Vector3(0.025, 0.017, 0.011))
	sc.carve()
	sc.ell(Vector3(-0.04, 1.672, 0.1), Vector3(0.025, 0.017, 0.011))
	sc.carve()                                                                    # eye sockets
	sc.blend(0.01)
	sc.ell(Vector3(0, 1.596, 0.1), Vector3(0.017, 0.006, 0.008))                 # lower lip
	sc.tag(T_BROW).blend(0.01)
	for side in [1.0, -1.0]:
		sc.cone(Vector3(side * 0.02, 1.703, 0.103), Vector3(side * 0.066, 1.708, 0.086), 0.0085, 0.0065)
	if look.beard:
		sc.tag(T_HAIR).blend(0.02)
		sc.ell(Vector3(0, 1.588, 0.05), Vector3(0.088, 0.05, 0.068))
		sc.cone(Vector3(0, 1.575, 0.075), Vector3(0, 1.535, 0.085), 0.034, 0.014)
		for side in [1.0, -1.0]:
			sc.cone(Vector3(side * 0.012, 1.608, 0.107), Vector3(side * 0.05, 1.598, 0.096), 0.012, 0.009)  # moustache
	if look.headgear == "cowl" or look.headgear == "bare":
		# Hair: short and untidy, a fringe it cuts itself with a knife, one tuft that will not lie down.
		sc.tag(T_HAIR).blend(0.02).soft(0.03)
		sc.ell(Vector3(0, 1.725, -0.03), Vector3(0.116, 0.1, 0.122))             # crown
		sc.ell(Vector3(0, 1.648, -0.064), Vector3(0.104, 0.088, 0.07))           # back, to the nape
		for side in [1.0, -1.0]:
			sc.cone(Vector3(side * 0.092, 1.71, 0.035), Vector3(side * 0.098, 1.615, 0.04), 0.03, 0.017)  # side locks
		sc.blend(0.014)
		for f: Array in [[-0.055, -0.07, 0.034], [-0.012, -0.02, 0.036], [0.035, 0.03, 0.032], [0.07, 0.085, 0.024]]:
			sc.cone(Vector3(f[0], 1.79, 0.02), Vector3(f[1], 1.722, 0.104), f[2], 0.012)  # fringe
		sc.cone(Vector3(0.018, 1.795, -0.03), Vector3(0.05, 1.842, -0.07), 0.026, 0.006)  # the tuft
		sc.cone(Vector3(-0.04, 1.69, -0.13), Vector3(-0.05, 1.63, -0.15), 0.03, 0.008)    # a lock at the back
	return sc


## The creator's head: finer than the brigands', with cheekbones, a jaw line, a proper nose
## and lips, and room under the brows for open eyes. Bald (hair is a piece of its own).
static func _face_sculpt(sc: S.Sculpt) -> void:
	sc.bone(bi("head")).tag(T_SKIN).blend(0.03).soft(0.03)
	sc.ell(Vector3(0, 1.69, -0.012), Vector3(0.102, 0.114, 0.118))             # cranium
	sc.ell(Vector3(0, 1.646, 0.03), Vector3(0.08, 0.084, 0.084))               # face
	sc.blend(0.026)
	for side in [1.0, -1.0]:
		sc.cone(Vector3(side * 0.07, 1.63, -0.012), Vector3(side * 0.028, 1.566, 0.066), 0.024, 0.017)  # jaw line
		sc.ell(Vector3(side * 0.053, 1.653, 0.066), Vector3(0.027, 0.019, 0.022))  # cheekbones
		sc.ell(Vector3(side * 0.044, 1.614, 0.058), Vector3(0.029, 0.029, 0.028))  # cheeks
	sc.ball(Vector3(0, 1.566, 0.077), 0.0245)                                  # chin (forward: a profile, not a muzzle)
	sc.blend(0.02)
	sc.ell(Vector3(0, 1.699, 0.087), Vector3(0.07, 0.013, 0.026))              # brow ridge
	# The nose: bridge, tip and the wings either side.
	sc.blend(0.012)
	sc.cone(Vector3(0, 1.684, 0.1), Vector3(0, 1.642, 0.119), 0.0085, 0.0105)
	sc.ball(Vector3(0, 1.639, 0.118), 0.0125)
	for side in [1.0, -1.0]:
		sc.ball(Vector3(side * 0.0125, 1.636, 0.107), 0.009)
	sc.blend(0.003)
	for side in [1.0, -1.0]:
		sc.ell(Vector3(side * 0.0068, 1.628, 0.113), Vector3(0.0038, 0.0028, 0.004))
		sc.carve()                                                                # nostrils
	# Lips: a fuller lower one, a bow above, the line between, and the groove under the nose.
	sc.blend(0.016)
	sc.ell(Vector3(0, 1.6, 0.086), Vector3(0.03, 0.024, 0.016))                # the mouth's mound, so the lips sit in the face
	sc.blend(0.008)
	sc.ell(Vector3(0, 1.6035, 0.1), Vector3(0.0208, 0.006, 0.0076))
	sc.ell(Vector3(0, 1.5915, 0.0975), Vector3(0.0178, 0.0066, 0.008))
	sc.blend(0.003)
	sc.ell(Vector3(0, 1.598, 0.11), Vector3(0.0195, 0.0013, 0.012))
	sc.carve()
	sc.blend(0.006)
	sc.ell(Vector3(0, 1.616, 0.1115), Vector3(0.0032, 0.008, 0.0028))
	sc.carve()
	# Sockets for the eyes.
	sc.blend(0.014)
	for side in [1.0, -1.0]:
		sc.ell(Vector3(side * 0.04, 1.672, 0.1), Vector3(0.024, 0.0175, 0.0125))
		sc.carve()
	# Ears: the rim, and the bowl inside it.
	sc.blend(0.012)
	for side in [1.0, -1.0]:
		sc.ell(Vector3(side * 0.1, 1.664, -0.006), Vector3(0.014, 0.03, 0.021), Vector3(0, side * 0.25, 0))
	sc.blend(0.006)
	for side in [1.0, -1.0]:
		sc.ell(Vector3(side * 0.109, 1.662, -0.002), Vector3(0.006, 0.019, 0.012), Vector3(0, side * 0.25, 0))
		sc.carve()


## Hair, as a piece on the head bone. Painted in a neutral brown that the shader recolours.
static func _hair(out: S.Builder, style: String, quality: float) -> void:
	if style == "bald" or style == "":
		return
	var sc := S.Sculpt.new()
	sc.bone(bi("head")).tag(T_HAIR).blend(0.02).soft(0.03)
	var hairline := true
	match style:
		"tousled":
			# Short and untidy, a fringe cut with a knife, one tuft that will not lie down.
			sc.ell(Vector3(0, 1.725, -0.03), Vector3(0.114, 0.1, 0.122))
			sc.ell(Vector3(0, 1.648, -0.066), Vector3(0.104, 0.088, 0.07))
			for side in [1.0, -1.0]:
				sc.cone(Vector3(side * 0.094, 1.71, 0.03), Vector3(side * 0.099, 1.63, 0.032), 0.026, 0.014)
			sc.blend(0.014)
			for f: Array in [[-0.055, -0.07, 0.03], [-0.012, -0.02, 0.032], [0.035, 0.03, 0.03], [0.07, 0.085, 0.022]]:
				sc.cone(Vector3(f[0], 1.79, 0.02), Vector3(f[1], 1.728, 0.1), f[2], 0.011)
			sc.cone(Vector3(0.018, 1.795, -0.03), Vector3(0.05, 1.842, -0.07), 0.026, 0.006)
			sc.cone(Vector3(-0.04, 1.69, -0.13), Vector3(-0.05, 1.63, -0.15), 0.03, 0.008)
			hairline = false
		"cropped":
			sc.ell(Vector3(0, 1.705, -0.018), Vector3(0.108, 0.106, 0.125))
			sc.ell(Vector3(0, 1.645, -0.06), Vector3(0.105, 0.075, 0.074))
			for side in [1.0, -1.0]:
				sc.cone(Vector3(side * 0.097, 1.69, 0.035), Vector3(side * 0.099, 1.64, 0.035), 0.012, 0.009)
		"long":
			sc.ell(Vector3(0, 1.72, -0.025), Vector3(0.115, 0.104, 0.126))
			sc.ell(Vector3(0, 1.6, -0.085), Vector3(0.112, 0.15, 0.07))
			for side in [1.0, -1.0]:
				sc.cone(Vector3(side * 0.1, 1.73, 0.01), Vector3(side * 0.118, 1.5, -0.02), 0.036, 0.028)
				sc.cone(Vector3(side * 0.06, 1.8, 0.06), Vector3(side * 0.108, 1.69, 0.085), 0.024, 0.016)
			sc.cone(Vector3(0, 1.55, -0.1), Vector3(0, 1.44, -0.115), 0.08, 0.05, Vector3(1.3, 1, 0.6))
			sc.blend(0.004)
			sc.ell(Vector3(0, 1.82, 0.02), Vector3(0.004, 0.012, 0.09))
			sc.carve()
		"braid":
			sc.ell(Vector3(0, 1.718, -0.032), Vector3(0.11, 0.1, 0.122))
			sc.ell(Vector3(0, 1.655, -0.075), Vector3(0.102, 0.08, 0.066))
			sc.blend(0.008)
			var path := [Vector3(0, 1.66, -0.135), Vector3(0, 1.6, -0.175), Vector3(0, 1.53, -0.2), Vector3(0, 1.46, -0.212), Vector3(0, 1.4, -0.215)]
			var k := 0
			for i in path.size() - 1:
				for j in 3:
					var t := (j + 0.5) / 3.0
					var c: Vector3 = (path[i] as Vector3).lerp(path[i + 1], t)
					var r := lerpf(0.027, 0.016, float(k) / 12.0)
					sc.ell(c + Vector3(0.007 if k % 2 == 0 else -0.007, 0, 0), Vector3(r * 1.05, r * 0.95, r))
					k += 1
			sc.tag(T_CUFF).blend(0.004)
			sc.ell(Vector3(0, 1.415, -0.215), Vector3(0.017, 0.008, 0.017))
		"bun":
			sc.ell(Vector3(0, 1.718, -0.03), Vector3(0.11, 0.1, 0.122))
			sc.ell(Vector3(0, 1.655, -0.07), Vector3(0.102, 0.08, 0.068))
			sc.blend(0.012)
			sc.ball(Vector3(0, 1.8, -0.095), 0.044)
			sc.ell(Vector3(0, 1.79, -0.09), Vector3(0.05, 0.016, 0.05), Vector3(-0.6, 0, 0))
		"crest":
			# Shaved close at the sides, a proud crest from brow to nape.
			sc.ell(Vector3(0, 1.7, -0.02), Vector3(0.104, 0.108, 0.122))
			sc.blend(0.02)
			sc.cone(Vector3(0, 1.79, 0.07), Vector3(0, 1.835, -0.03), 0.026, 0.03, Vector3(0.55, 1, 1))
			sc.cone(Vector3(0, 1.835, -0.03), Vector3(0, 1.75, -0.13), 0.03, 0.022, Vector3(0.55, 1, 1))
			sc.cone(Vector3(0, 1.75, -0.13), Vector3(0, 1.66, -0.14), 0.022, 0.014, Vector3(0.6, 1, 1))
		"curly":
			sc.ell(Vector3(0, 1.716, -0.028), Vector3(0.112, 0.102, 0.124))
			sc.blend(0.012)
			var rng := RandomNumberGenerator.new()
			rng.seed = 51
			for i in 46:
				var a := rng.randf() * TAU
				var up := rng.randf_range(-0.15, 1.0)
				var dir := Vector3(sin(a) * sqrt(1.0 - up * up), up, cos(a) * sqrt(1.0 - up * up))
				if dir.z > 0.35 and dir.y < 0.55:
					continue
				var c := Vector3(0, 1.69, -0.02) + dir * Vector3(0.118, 0.122, 0.134)
				sc.ball(c, rng.randf_range(0.024, 0.034))
	if hairline:
		# Keep the face clear: the forehead, temples and ears.
		sc.blend(0.02)
		sc.ell(Vector3(0, 1.66, 0.14), Vector3(0.082, 0.085, 0.085))
		sc.carve()
		if style != "long":
			for side in [1.0, -1.0]:
				sc.ell(Vector3(side * 0.112, 1.655, 0.0), Vector3(0.03, 0.034, 0.028))
				sc.carve()
	var hs := sc.mesh(0.0085 / quality, [AABB(Vector3(-0.22, 1.36, -0.3), Vector3(0.44, 0.56, 0.52))])
	var base := S.hex(HAIR_BASE)
	var dark := S.hex(HAIR_BASE_DARK)
	sc.dress(hs, func(p: Vector3, _n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(base, dark, S.ss(0.3, 0.72, S.noise3(p * Vector3(70, 22, 70))) * 0.75 + S.ss(1.62, 1.45, p.y) * 0.15)
		o.kind = S.K_HAIR
		o.spec = 0.22
		if tagw[T_CUFF] > 0.5:
			o.col = S.hex(0x6a4024)
			o.kind = S.K_LEATHER
		o.flutter = S.ss(1.62, 1.45, p.y) * 0.35)
	out.add(hs)


## A beard, as a piece on the head bone (same neutral brown as the hair).
static func _beard(out: S.Builder, style: String, quality: float) -> void:
	if style == "none" or style == "":
		return
	var sc := S.Sculpt.new()
	sc.bone(bi("head")).tag(T_HAIR).blend(0.018).soft(0.02)
	var moustache := true
	match style:
		"short":
			sc.ell(Vector3(0, 1.585, 0.05), Vector3(0.082, 0.046, 0.066))
			sc.ball(Vector3(0, 1.562, 0.074), 0.026)
		"full":
			sc.ell(Vector3(0, 1.578, 0.05), Vector3(0.09, 0.058, 0.074))
			sc.cone(Vector3(0, 1.56, 0.075), Vector3(0, 1.49, 0.09), 0.04, 0.016)
			for side in [1.0, -1.0]:
				sc.cone(Vector3(side * 0.075, 1.64, 0.02), Vector3(side * 0.07, 1.6, 0.04), 0.016, 0.02)
		"moustache":
			pass
		"goatee":
			sc.ball(Vector3(0, 1.565, 0.074), 0.024)
			sc.cone(Vector3(0, 1.56, 0.08), Vector3(0, 1.535, 0.088), 0.018, 0.008)
			moustache = false
			sc.cone(Vector3(0.0, 1.592, 0.103), Vector3(0.0, 1.578, 0.098), 0.005, 0.006)
	if moustache:
		sc.blend(0.01)
		for side in [1.0, -1.0]:
			sc.cone(Vector3(side * 0.006, 1.612, 0.112), Vector3(side * 0.03, 1.598, 0.098), 0.0085, 0.006)
	if style == "goatee":
		for side in [1.0, -1.0]:
			sc.cone(Vector3(side * 0.006, 1.612, 0.112), Vector3(side * 0.026, 1.6, 0.1), 0.006, 0.004)
	# Room for the mouth.
	sc.blend(0.006)
	sc.ell(Vector3(0, 1.598, 0.118), Vector3(0.02, 0.0075, 0.03))
	sc.carve()
	if style != "moustache":
		sc.blend(0.015)
		sc.ell(Vector3(0, 1.67, 0.08), Vector3(0.1, 0.045, 0.07))
		sc.carve()
	var bs := sc.mesh(0.0065 / quality, [AABB(Vector3(-0.15, 1.45, -0.06), Vector3(0.3, 0.24, 0.22))])
	var base := S.hex(HAIR_BASE)
	var dark := S.hex(HAIR_BASE_DARK)
	sc.dress(bs, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(base, dark, S.ss(0.3, 0.72, S.noise3(p * Vector3(90, 30, 90))) * 0.7)
		o.kind = S.K_HAIR
		o.spec = 0.16)
	out.add(bs)


# ------------------------------------------------------------------ the face's shape keys

static func _ball(p: Vector3, c: Vector3, r: float) -> float:
	var q := (p - c).length_squared() / (r * r)
	if q >= 1.0:
		return 0.0
	return (1.0 - q) * (1.0 - q)


static func _ellw(p: Vector3, c: Vector3, rad: Vector3) -> float:
	var q := ((p - c) / rad).length_squared()
	if q >= 1.0:
		return 0.0
	return (1.0 - q) * (1.0 - q)


## 1 within r_in of c, easing to exactly 0 at r_out.
static func _plateau(p: Vector3, c: Vector3, r_in: float, r_out: float) -> float:
	var d := p.distance_to(c)
	if d >= r_out:
		return 0.0
	return smoothstep(r_out, r_in, d)


## How far MORPHS[i] at full weight moves the head's rest point p.
static func morph_at(i: int, p: Vector3) -> Vector3:
	var s := 1.0 if p.x >= 0.0 else -1.0
	var ax := absf(p.x)
	var eye := Vector3(s * EYE_AT.x, EYE_AT.y, EYE_AT.z)
	match i:
		0:  # head_w
			return Vector3(p.x * 0.09 * smoothstep(1.53, 1.62, p.y), 0, 0)
		1:  # head_h
			return Vector3(0, (p.y - 1.64) * 0.18 * smoothstep(1.64, 1.72, p.y), 0)
		2:  # head_d
			return Vector3(0, 0, minf(0.0, p.z + 0.01) * 0.14 * smoothstep(1.56, 1.64, p.y))
		3:  # face_len
			return Vector3(0, -0.016 * smoothstep(1.66, 1.6, p.y) * smoothstep(1.505, 1.56, p.y) * smoothstep(-0.04, 0.04, p.z), 0)
		4:  # jaw_w
			return Vector3(p.x * 0.2 * smoothstep(1.66, 1.6, p.y) * smoothstep(1.505, 1.55, p.y) * smoothstep(-0.07, 0.0, p.z), 0, 0)
		5:  # chin
			var w := _ball(p, Vector3(0, 1.566, 0.072), 0.042)
			return Vector3(0, -0.004 * w, 0.012 * w)
		6:  # chin_w
			return Vector3(p.x * 0.45 * _ball(p, Vector3(0, 1.568, 0.068), 0.045), 0, 0)
		7:  # cheekbones
			return Vector3(s * 0.6, 0.15, 0.5).normalized() * 0.007 * _ball(p, Vector3(s * 0.054, 1.652, 0.068), 0.03)
		8:  # cheeks
			return Vector3(s * 0.7, -0.1, 0.45).normalized() * 0.008 * _ball(p, Vector3(s * 0.046, 1.612, 0.062), 0.034)
		9:  # brow_ridge
			var w := _ellw(p, Vector3(0, 1.699, 0.095), Vector3(0.085, 0.02, 0.045))
			return Vector3(0, 0.0015 * w, 0.006 * w)
		10:  # forehead
			return Vector3(0, 0, 0.014 * smoothstep(1.7, 1.79, p.y) * smoothstep(0.0, 0.09, p.z))
		11:  # eye_size
			return (p - eye) * 0.2 * _plateau(p, eye, 0.019, 0.036)
		12:  # eye_gap
			return Vector3(s * 0.006 * _plateau(p, eye, 0.02, 0.038), 0, 0)
		13:  # eye_height
			return Vector3(0, 0.006 * _plateau(p, eye, 0.02, 0.038), 0)
		14:  # eye_tilt: the outer corners up
			var q := p - eye
			var a := s * 0.18
			var r := Vector3(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a), q.z)
			return (r - q) * _plateau(p, eye, 0.02, 0.036)
		15:  # eye_depth
			return Vector3(0, 0, -0.005 * _plateau(p, eye, 0.018, 0.034))
		16:  # nose_len
			return Vector3(0, 0, 0.012 * _ellw(p, Vector3(0, 1.65, 0.112), Vector3(0.024, 0.04, 0.03)))
		17:  # nose_w
			return Vector3(p.x * 0.4 * _ellw(p, Vector3(0, 1.64, 0.11), Vector3(0.028, 0.03, 0.03)), 0, 0)
		18:  # nose_height
			return Vector3(0, 0.008 * _ellw(p, Vector3(0, 1.638, 0.115), Vector3(0.026, 0.022, 0.026)), 0)
		19:  # nose_bridge
			return Vector3(0, 0, 0.006 * _ellw(p, Vector3(0, 1.672, 0.102), Vector3(0.014, 0.022, 0.02)))
		20:  # nose_tip: turned up
			return Vector3(0, 0.006, -0.002) * _ball(p, Vector3(0, 1.638, 0.122), 0.016)
		21:  # mouth_w
			return Vector3(p.x * 0.3 * _ellw(p, Vector3(0, 1.598, 0.1), Vector3(0.036, 0.016, 0.03)), 0, 0)
		22:  # lips
			var w := _ellw(p, Vector3(0, 1.598, 0.103), Vector3(0.026, 0.013, 0.02))
			return Vector3(0, (p.y - 1.598) * 0.35 * w, 0.004 * w)
		23:  # mouth_height
			return Vector3(0, 0.006 * _ellw(p, Vector3(0, 1.598, 0.1), Vector3(0.04, 0.02, 0.035)), 0)
		24:  # ears
			var c := Vector3(s * 0.1, 1.664, -0.006)
			return (p - c) * 0.35 * _plateau(p, c, 0.03, 0.045) * smoothstep(0.075, 0.088, ax)
		25:  # ear_point: tips up, out and back
			var w := _ball(p, Vector3(s * 0.112, 1.69, -0.016), 0.02) * smoothstep(0.08, 0.09, ax)
			return Vector3(s * 0.35, 1.0, -0.45).normalized() * 0.02 * w
	return Vector3.ZERO


static func custom_path(part: String) -> String:
	return DIR + "hero_custom_" + part + ".res"


## Whether the creator's pieces have been baked (tools/build_chars.gd).
static func custom_baked() -> bool:
	return ResourceLoader.exists(custom_path("body")) and ResourceLoader.exists(custom_path("head"))


static var _part_cache := {}

## A baked custom piece ("body", "head", "hair_long", "beard_full"...), or null if there is none.
static func custom_part(part: String) -> Mesh:
	if no_mesh:
		return null
	if _part_cache.has(part):
		return _part_cache[part]
	var m: Mesh = null
	if ResourceLoader.exists(custom_path(part)):
		m = load(custom_path(part))
	_part_cache[part] = m
	return m


## [[path, ArrayMesh], ...]: the creator's body, head (with its shape keys), hair and beards.
static func build_custom(quality := 1.0) -> Array:
	var out: Array = []
	var hb := S.Builder.new()
	var body := build(CUSTOM, quality, hb)
	out.append([custom_path("body"), body])
	var t0 := Time.get_ticks_msec()
	out.append([custom_path("head"), hb.build_morphed(MORPHS, morph_at)])
	print("  custom head: %d triangles, shape keys %d ms" % [hb.tri_count(), Time.get_ticks_msec() - t0])
	for id: String in HAIRS:
		var b := S.Builder.new()
		_hair(b, id, quality)
		if b.v.size() > 0:
			out.append([custom_path("hair_" + id), b.build_morphed(MORPHS, morph_at)])
			print("  hair %s: %d triangles" % [id, b.tri_count()])
	for id: String in BEARDS:
		var b := S.Builder.new()
		_beard(b, id, quality)
		if b.v.size() > 0:
			out.append([custom_path("beard_" + id), b.build_morphed(MORPHS, morph_at)])
			print("  beard %s: %d triangles" % [id, b.tri_count()])
	for id: String in GEARS:
		if id == "none":
			continue
		var b := S.Builder.new()
		var gl := CUSTOM.duplicate()
		gl.headgear = "hood" if id == "hood" else "cowl"
		gl["plain"] = id == "mantle"
		# Finer than the brigands' (it is seen up close in the creator); the hood, round the
		# head and further from the eye, a little less so.
		_headgear(b, gl, quality * (1.5 if id == "hood" else 2.0))
		out.append([custom_path("gear_" + id), b.build_morphed(MORPHS, morph_at)])
		print("  gear %s: %d triangles" % [id, b.tri_count()])
	return out


## The left arm: padded sleeve, leather bracer. (The right is its mirror image.)
static func _arm_sculpt(look: Dictionary) -> S.Sculpt:
	var sc := S.Sculpt.new()
	sc.tag(0).blend(0.03).soft(0.04)
	sc.bone(bi("shoulder_l"))
	sc.ball(Vector3(0.19, 1.405, -0.008), 0.066)                                 # shoulder
	sc.cone(Vector3(0.19, 1.39, -0.008), Vector3(0.19, 1.17, -0.008), 0.064, 0.054)  # upper arm
	sc.bone(bi("elbow_l")).soft(0.035)
	sc.ell(Vector3(0.19, 1.14, -0.014), Vector3(0.053, 0.056, 0.056))            # elbow
	sc.cone(Vector3(0.19, 1.12, -0.006), Vector3(0.19, 0.95, -0.004), 0.05, 0.04)  # forearm
	sc.tag(1).blend(0.008)
	sc.cone(Vector3(0.19, 1.075, -0.006), Vector3(0.19, 0.935, -0.004), 0.057, 0.047)  # bracer
	return sc


## The left hand, in a work glove: palm, a thumb, and the four fingers as one (they curl
## round a haft on the fingers joint).
static func _hand_sculpt() -> S.Sculpt:
	var sc := S.Sculpt.new()
	sc.tag(0).blend(0.018).soft(0.02)
	sc.bone(bi("hand_l"))
	sc.cone(Vector3(0.19, 0.935, -0.004), Vector3(0.19, 0.89, -0.004), 0.041, 0.037)  # wrist
	sc.ell(Vector3(0.19, 0.926, -0.004), Vector3(0.049, 0.02, 0.049))            # glove cuff
	sc.box(Vector3(0.188, 0.856, -0.002), Vector3(0.02, 0.041, 0.039), 0.018)     # palm
	sc.cone(Vector3(0.178, 0.88, 0.028), Vector3(0.17, 0.835, 0.056), 0.018, 0.014)  # thumb
	sc.bone(bi("fingers_l")).blend(0.014)
	sc.box(Vector3(0.186, 0.787, -0.002), Vector3(0.018, 0.04, 0.037), 0.016)     # fingers
	return sc


static func _quilt(p: Vector3, across: float, along: float) -> float:
	# 1 in the stitched grooves of a quilted jacket, 0 on the padding between.
	var u := absf(fposmod(across, 1.0) - 0.5) * 2.0
	var v := absf(fposmod(along, 1.0) - 0.5) * 2.0
	return maxf(S.ss(0.78, 0.97, u), S.ss(0.88, 0.99, v) * 0.6)


## head_out: if given (the creator's squire), the head, eyes and lids go there instead.
static func build(look: Dictionary, quality := 1.0, head_out: S.Builder = null) -> ArrayMesh:
	var out := S.Builder.new()
	var custom: bool = look.get("custom", false)
	var hb: S.Builder = head_out if head_out != null else out
	var coat := _c(look, "coat")
	var coat_dark := _c(look, "coat_dark")
	var jerkin: bool = look.armour == "jerkin"
	var leather := _c(look, "leather")
	var leather_dark := _c(look, "leather_dark")
	var body_sc := _body_sculpt(look)
	var paint_body := func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		# The jacket: quilted in long channels, darker low down and in the folds.
		var ang := atan2(p.x, p.z) / TAU
		var c: Color
		if jerkin:
			c = S.mixc(coat, coat_dark, (S.fbm3(p * 11.0) - 0.5) * 0.9 + S.ss(1.2, 0.85, p.y) * 0.3)
			c = S.mixc(c, coat_dark, _quilt(p, ang * 14.0, p.y * 9.0) * 0.5)
			o.kind = S.K_LEATHER
			o.spec = 0.3
		else:
			var q := _quilt(p, ang * 26.0, p.y * 14.0 + 0.5)
			c = S.mixc(coat, coat_dark, S.ss(1.25, 0.85, p.y) * 0.35 + (S.fbm3(p * 9.0) - 0.5) * 0.5 + q * 0.55)
			o.ao = 1.0 - q * 0.25
			o.kind = S.K_CLOTH
			o.spec = 0.05
		var pants := tagw[T_PANTS]
		if pants > 0.3:
			var pc := S.mixc(_c(look, "pants"), _c(look, "pants").darkened(0.35), (S.fbm3(p * 13.0) - 0.5) * 0.7 + S.ss(0.75, 0.45, p.y) * 0.2)
			c = S.mixc(c, pc, S.ss(0.3, 0.6, pants))
			o.kind = S.K_CLOTH
		var boot := tagw[T_BOOT] + tagw[T_CUFF] + tagw[T_SOLE]
		if boot > 0.3:
			var bc := S.mixc(_c(look, "boot"), _c(look, "boot_dark"), S.ss(0.25, 0.05, p.y) * 0.5 + (S.fbm3(p * 18.0) - 0.5) * 0.7)
			if tagw[T_CUFF] > tagw[T_BOOT]:
				bc = _c(look, "boot").lightened(0.08)
			c = S.mixc(c, bc, S.ss(0.3, 0.6, boot))
			o.kind = S.K_LEATHER
			o.spec = 0.35
		if tagw[T_SOLE] > 0.4 or p.y < 0.016:
			c = S.hex(0x2a1d14)
		var skin := tagw[T_SKIN]
		var hair := tagw[T_HAIR] + tagw[T_BROW]
		if skin + hair > 0.25:
			# Warm skin, rosy where it catches the wind, freckles across the nose.
			var sc_ := S.mixc(_c(look, "skin"), _c(look, "skin_rosy"),
				S.ss(0.05, 0.0, absf(p.y - 1.632)) * S.ss(0.02, 0.09, absf(p.x)) * S.ss(0.04, 0.09, p.z) * 0.55 + S.ss(0.115, 0.13, p.z) * 0.35)
			if look.freckles and p.z > 0.07 and absf(p.y - 1.645) < 0.03:
				var fr := S.noise3(p * 140.0)
				sc_ = S.mixc(sc_, S.hex(0xa8603e), S.ss(0.72, 0.8, fr) * S.ss(0.03, 0.0, absf(p.y - 1.645)) * 0.6)
			# The mouth: a small, patient smile. (The creator's face has its lips painted by the shader.)
			if not custom and p.z > 0.07 and absf(p.x) < 0.03:
				var smile := 1.598 + p.x * p.x * 9.0
				sc_ = S.mixc(sc_, S.hex(0x8e4438), S.ss(0.006, 0.002, absf(p.y - smile)) * S.ss(0.03, 0.018, absf(p.x)))
			var hc := S.mixc(_c(look, "hair"), _c(look, "hair_dark"), S.ss(0.3, 0.72, S.noise3(p * Vector3(70, 22, 70))) * 0.75)
			var hw := hair / maxf(skin + hair, 0.001)
			# (Sharp for the creator's squire: a half-jacket, half-skin rim would keep the jacket's
			# colour whatever the dye.)
			var edge := S.ss(0.25, 0.3, skin + hair) if custom else S.ss(0.25, 0.6, skin + hair)
			c = S.mixc(S.mixc(c, sc_, edge), hc, S.ss(0.42, 0.62, hw))
			o.kind = S.K_HAIR if hw > 0.5 else S.K_SKIN
			o.spec = 0.18 if hw > 0.5 else 0.12
			o.ao = 1.0
		o.col = c

	var body := body_sc.mesh(0.024 / quality, [], func(p: Vector3) -> bool:
		return p.y < 1.5)
	body_sc.dress(body, paint_body)
	var head := body_sc.mesh((0.0062 if custom else 0.0115) / quality, [AABB(Vector3(-0.2, 1.44, -0.22), Vector3(0.4, 0.46, 0.42))], func(p: Vector3) -> bool:
		return p.y > 1.48)
	body_sc.dress(head, paint_body)
	out.add(body)
	hb.add(head)
	print("    body %d, head %d" % [body.tri_count(), head.tri_count()])

	# ---- arms and hands (left, then the right as its mirror image)
	var arm_sc := _arm_sculpt(look)
	var arm := arm_sc.mesh(0.02 / quality)
	arm_sc.dress(arm, func(p: Vector3, _n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		if tagw[1] > 0.5:
			o.col = S.mixc(leather, leather_dark, (S.fbm3(p * 20.0) - 0.5) * 0.9 + S.ss(0.06, 0.0, absf(fposmod(p.y * 22.0, 1.0) - 0.5)) * 0.25)
			o.kind = S.K_LEATHER
			o.spec = 0.35
		elif jerkin:
			o.col = S.mixc(coat, coat_dark, (S.fbm3(p * 11.0) - 0.5) * 0.9)
			o.kind = S.K_LEATHER
			o.spec = 0.3
		else:
			var q := _quilt(p, 0.0, p.y * 16.0)
			o.col = S.mixc(coat, coat_dark, (S.fbm3(p * 9.0) - 0.5) * 0.5 + q * 0.5 + 0.08)
			o.ao = 1.0 - q * 0.25
			o.kind = S.K_CLOTH
			o.spec = 0.05)
	var hand_sc := _hand_sculpt()
	var hand := hand_sc.mesh(0.0085 / quality)
	var glove := _c(look, "glove")
	hand_sc.dress(hand, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(glove, glove.darkened(0.4), (S.fbm3(p * 30.0) - 0.5) * 0.8 + S.ss(0.93, 0.91, p.y) * -0.3)
		# Seams between the fingers.
		if p.y < 0.82:
			o.col = S.mixc(o.col, glove.darkened(0.45), S.ss(0.004, 0.0, absf(absf(p.z + 0.002) - 0.018)) * 0.6 + S.ss(0.003, 0.0, absf(p.z + 0.002)) * 0.5)
		o.kind = S.K_LEATHER
		o.spec = 0.3)
	var limb := S.Builder.new()
	limb.add(arm)
	limb.add(hand)
	var limb_s := _as_surf(limb)
	out.add(limb_s)
	out.add(limb_s.mirrored({bi("clav_l"): bi("clav_r"), bi("shoulder_l"): bi("shoulder_r"), bi("elbow_l"): bi("elbow_r"),
		bi("hand_l"): bi("hand_r"), bi("fingers_l"): bi("fingers_r")}))
	print("    + arms %d" % out.tri_count())

	# ---- the skirt of the jacket: flared, open at the sides, swinging with the legs
	_skirt(out, look, quality)
	# ---- hood, cowl and mantle, cap, scarf (the creator's squire wears them as pieces)
	if not custom:
		_headgear(out, look, quality)
	# ---- belt, pouches, satchel, the turnip
	_kit(out, look, body_sc, quality)
	print("    + clothes and kit %d" % out.tri_count())
	# ---- eyes: big enough to read at a distance, under lids that have seen it all before
	# (the creator's are more awake, have a lower lid too, and get their irises from the shader)
	var skin := _c(look, "skin")
	for side in [1.0, -1.0]:
		var at := Vector3(side * 0.04, 1.671, 0.085)
		var eye := S.sphere(EYE_R, 20, 14) if custom else S.sphere(0.0158, 14, 10)
		eye.fill(Color(0.96, 0.95, 0.92), 0.6, 0.0, S.K_EYE, bi("head"))
		var iris := _c(look, "eye")
		if not custom:
			eye.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
				var d := p.normalized().z
				var c := S.mixc(Color(0.95, 0.94, 0.9), iris, S.ss(0.72, 0.77, d))
				c = S.mixc(c, iris.darkened(0.45), S.ss(0.8, 0.86, d) * 0.5)
				c = S.mixc(c, S.hex(0x120c08), S.ss(0.92, 0.95, d))
				return Color(c.r, c.g, c.b, old.a))
		eye.xform(Transform3D(Basis(Vector3.UP, side * 0.1), at))
		hb.add(eye)
		# The upper lid, with a dark line of lashes along its edge.
		var lid := S.sphere(0.0172, 16 if custom else 12, 10 if custom else 8)
		lid.fill(skin, 0.1, 0.0, S.K_SKIN, bi("head"))
		lid.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
			var c := S.mixc(skin.darkened(0.08), S.hex(0x2a1a12), S.ss(-0.004, -0.009, p.y))
			return Color(c.r, c.g, c.b, old.a))
		var lift := 0.0122 if custom else 0.0085
		lid.xform(Transform3D(Basis(Vector3.UP, side * 0.1) * Basis(Vector3(1, 0, 0), 0.32) * Basis.from_scale(Vector3(1.05, 0.62, 1.0)), at + Vector3(0, lift, 0.0)))
		hb.add(lid)
		if custom:
			var low := S.sphere(0.0168, 16, 10)
			low.fill(skin, 0.1, 0.0, S.K_SKIN, bi("head"))
			low.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
				var c := S.mixc(skin.darkened(0.03), skin.darkened(0.16), S.ss(0.004, 0.008, p.y) * 0.5)
				return Color(c.r, c.g, c.b, old.a))
			low.xform(Transform3D(Basis(Vector3.UP, side * 0.1) * Basis(Vector3(1, 0, 0), -0.3) * Basis.from_scale(Vector3(1.02, 0.4, 0.95)), at + Vector3(0, -0.0138, -0.0012)))
			hb.add(low)
	return out.build()


static func _skirt(out: S.Builder, look: Dictionary, quality: float) -> void:
	var coat := _c(look, "coat")
	var coat_dark := _c(look, "coat_dark")
	var jerkin: bool = look.armour == "jerkin"
	var sc := S.Sculpt.new()
	sc.tag(0).blend(0.05).soft(0.06)
	for side in [1.0, -1.0]:
		var thigh := bi("thigh_l") if side > 0.0 else bi("thigh_r")
		# Narrow at the top, tucked inside the waist; it flares out below the belt.
		var a := Vector3(side * 0.03, 1.08, 0.0)
		var b := Vector3(side * 0.105, 0.70, 0.0)
		sc.bone_chain([bi("hips"), thigh], [0.0, 1.7], a, b)
		sc.cone(a, b, 0.11, 0.13, Vector3(1.0, 1.0, 0.92))
	# A flat hem.
	sc.tag(1).blend(0.006).skin(0.0)
	sc.box(Vector3(0, 0.6, 0), Vector3(0.4, 0.09 if jerkin else 0.07, 0.4), 0.0)
	sc.carve()
	# Slits at the sides, so the legs can get on with it.
	for side in [1.0, -1.0]:
		sc.box(Vector3(side * 0.2, 0.66, 0.0), Vector3(0.05, 0.1, 0.012), 0.008)
		sc.carve()
	var s := sc.mesh(0.022 / quality)
	sc.dress(s, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		var ang := atan2(p.x, p.z) / TAU
		if jerkin:
			o.col = S.mixc(coat, coat_dark, (S.fbm3(p * 11.0) - 0.5) * 0.9 + _quilt(p, ang * 14.0, 0.0) * 0.5 + 0.1)
			o.kind = S.K_LEATHER
			o.spec = 0.3
		else:
			var q := _quilt(p, ang * 26.0, p.y * 14.0 + 0.5)
			o.col = S.mixc(coat, coat_dark, (S.fbm3(p * 9.0) - 0.5) * 0.5 + q * 0.55 + S.ss(0.85, 0.7, p.y) * 0.2)
			o.ao = 1.0 - q * 0.25
			o.kind = S.K_CLOTH
			o.spec = 0.05
		# The hem: a darker band.
		o.col = S.mixc(o.col, coat_dark.darkened(0.2), S.ss(0.71 if not jerkin else 0.73, 0.69 if not jerkin else 0.71, p.y) * 0.7)
		o.flutter = S.ss(0.85, 0.68, p.y) * 0.5)
	out.add(s)


static func _headgear(out: S.Builder, look: Dictionary, quality: float) -> void:
	var hood := _c(look, "hood")
	var hood_dark := _c(look, "hood_dark")
	var paint_hood := func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
		o.col = S.mixc(hood, hood_dark, (S.fbm3(p * 10.0) - 0.5) * 0.7 + S.ss(1.5, 1.3, p.y) * 0.25)
		# A stitched hem along the edge of the mantle.
		o.kind = S.K_CLOTH
		o.spec = 0.04
		o.flutter = S.ss(-0.1, -0.2, p.z) * 0.35
	var gear: String = look.headgear
	if gear == "cowl" or gear == "hood":
		# The mantle over the shoulders, and the hood's roll round the neck.
		var sc := S.Sculpt.new()
		sc.tag(0).blend(0.035).soft(0.04)
		sc.bone(bi("chest"))
		sc.ell(Vector3(0, 1.43, -0.012), Vector3(0.232, 0.058, 0.158))
		if look.get("plain", false):
			# A plain edge, turned under: a soft roll all the way round.
			sc.blend(0.03)
			sc.ell(Vector3(0, 1.4, -0.012), Vector3(0.238, 0.03, 0.163))
		else:
			# Dagged edge: points all the way round.
			sc.blend(0.02)
			var n_sc := 16
			for i in n_sc:
				var a := (i + 0.5) / n_sc * TAU
				var r := Vector2(sin(a) * 0.2, cos(a) * 0.134)
				var r2 := Vector2(sin(a) * 0.236, cos(a) * 0.162)
				sc.cone(Vector3(r.x, 1.43, r.y - 0.012), Vector3(r2.x, 1.375, r2.y - 0.012), 0.034, 0.012)
		sc.blend(0.035)
		sc.bone_chain([bi("chest"), bi("neck")], [0.0, 1.0], Vector3(0, 1.44, 0), Vector3(0, 1.56, 0))
		for i in 10:
			var a0 := i / 10.0 * TAU
			var a1 := (i + 1) / 10.0 * TAU
			sc.cone(Vector3(sin(a0) * 0.092, 1.495, cos(a0) * 0.082 - 0.015), Vector3(sin(a1) * 0.092, 1.495, cos(a1) * 0.082 - 0.015), 0.04, 0.04)
		if gear == "cowl":
			# The hood itself, folded down on the back, and its long point.
			sc.bone(bi("chest"))
			sc.ell(Vector3(0, 1.47, -0.128), Vector3(0.105, 0.085, 0.055))
			sc.cone(Vector3(0, 1.43, -0.16), Vector3(0.01, 1.22, -0.178), 0.04, 0.012)
		var s := sc.mesh(0.018 / quality)
		sc.dress(s, paint_hood)
		out.add(s)
	if gear == "hood":
		var sc := S.Sculpt.new()
		sc.tag(0).blend(0.04).soft(0.04)
		sc.bone(bi("head"))
		sc.ell(Vector3(0, 1.692, -0.028), Vector3(0.136, 0.15, 0.148))
		sc.cone(Vector3(0, 1.76, -0.1), Vector3(0, 1.71, -0.25), 0.07, 0.014)
		sc.bone_chain([bi("neck"), bi("head")], [0.0, 1.0], Vector3(0, 1.5, 0), Vector3(0, 1.62, 0))
		sc.ell(Vector3(0, 1.56, -0.03), Vector3(0.12, 0.08, 0.12))
		sc.bone(bi("head")).blend(0.03)
		sc.ell(Vector3(0, 1.64, 0.15), Vector3(0.082, 0.105, 0.1))
		sc.carve()
		var s := sc.mesh(0.014 / quality)
		sc.dress(s, func(p: Vector3, n: Vector3, tagw: PackedFloat32Array, ao: float, o: S.Paint) -> void:
			paint_hood.call(p, n, tagw, ao, o)
			# Deep shadow inside the opening.
			if p.z > 0.06 and n.z < 0.3:
				o.ao = 0.45)
		out.add(s)
	elif gear == "cap":
		var sc := S.Sculpt.new()
		sc.tag(0).blend(0.02).soft(0.03)
		sc.bone(bi("head"))
		sc.ell(Vector3(0, 1.75, -0.012), Vector3(0.122, 0.068, 0.128))
		sc.tag(1)
		sc.ell(Vector3(0, 1.722, -0.012), Vector3(0.128, 0.026, 0.134))
		sc.tag(0).blend(0.015)
		sc.cone(Vector3(0, 1.8, -0.02), Vector3(0.0, 1.83, -0.09), 0.03, 0.01)
		var s := sc.mesh(0.013 / quality)
		sc.dress(s, func(p: Vector3, _n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
			o.col = S.mixc(hood, hood_dark, (S.fbm3(p * 12.0) - 0.5) * 0.7 + tagw[1] * 0.4)
			o.kind = S.K_CLOTH
			o.spec = 0.04)
		out.add(s)
		# Hair shows under a cap.
		var hs := S.Sculpt.new()
		hs.tag(0).blend(0.02)
		hs.bone(bi("head"))
		hs.ell(Vector3(0, 1.66, -0.05), Vector3(0.112, 0.08, 0.09))
		var h := hs.mesh(0.014 / quality)
		var hc := _c(look, "hair")
		hs.dress(h, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
			o.col = S.mixc(hc, _c(look, "hair_dark"), S.noise3(p * Vector3(70, 22, 70)) * 0.6)
			o.kind = S.K_HAIR
			o.spec = 0.15)
		out.add(h)
	if look.scarf:
		var sc := S.Sculpt.new()
		sc.tag(0).blend(0.02).soft(0.03)
		sc.bone(bi("head"))
		sc.ell(Vector3(0, 1.605, 0.04), Vector3(0.1, 0.052, 0.1))
		sc.cone(Vector3(0, 1.6, 0.1), Vector3(0.0, 1.5, 0.13), 0.04, 0.02)
		var s := sc.mesh(0.012 / quality)
		var sc_col := _c(look, "scarf_col")
		sc.dress(s, func(p: Vector3, _n: Vector3, _tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
			o.col = S.mixc(sc_col, sc_col.darkened(0.4), (S.fbm3(p * 14.0) - 0.5) * 0.8)
			o.kind = S.K_CLOTH
			o.spec = 0.04
			o.flutter = S.ss(1.58, 1.5, p.y) * 0.6)
		out.add(s)


static func _kit(out: S.Builder, look: Dictionary, body_sc: S.Sculpt, quality: float) -> void:
	var leather := _c(look, "leather")
	var leather_dark := _c(look, "leather_dark")
	var brass := S.hex(0xc9a04a)
	var b_hips := bi("hips")
	var b_chest := bi("chest")
	body_sc.rebin(0.128)
	# Belt.
	var belt := PackedVector3Array()
	for i in 16:
		var a := i / 16.0 * TAU
		belt.append(Vector3(sin(a) * 0.17, 0.99, cos(a) * 0.13 + 0.008))
	var bs := S.ribbon(body_sc, belt, 0.048, 0.012, leather_dark, 0.3, 0.0, S.K_LEATHER, 0.03, 0.03, true)
	out.add(_on_bone(bs, b_hips))
	var front: Vector3 = body_sc.snap(Vector3(0, 0.99, 0.14), 8)
	var buckle := S.torus(0.026, 0.0065, 12, 5)
	buckle.fill(brass, 0.8, 1.0, S.K_METAL, b_hips)
	buckle.xform(Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0) * Basis.from_scale(Vector3(1.0, 1.0, 1.25)), front + Vector3(0, 0, 0.048)))
	out.add(buckle)
	# Pouches on the belt: one front left, one round the back.
	for pd: Array in [[Vector3(0.12, 0.945, 0.1), 0.6], [Vector3(0.05, 0.945, -0.15), 2.9]]:
		var at: Vector3 = pd[0]
		var rot: float = pd[1]
		var ps := S.Sculpt.new()
		ps.bone(b_hips).tag(0).blend(0.015)
		ps.box(at, Vector3(0.042, 0.05, 0.03), 0.024, Vector3(0, rot, 0))
		ps.tag(1).blend(0.008)
		ps.box(at + Vector3(0, 0.03, 0) + Basis(Vector3.UP, rot) * Vector3(0, 0, 0.006), Vector3(0.045, 0.022, 0.03), 0.018, Vector3(0, rot, 0))
		var pm := ps.mesh(0.011 / quality)
		ps.dress(pm, func(p: Vector3, _n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
			o.col = S.mixc(S.mixc(leather, leather_dark, tagw[1] * 0.7), leather.lightened(0.15), (S.fbm3(p * 24.0) - 0.5) * 0.8)
			o.kind = S.K_LEATHER
			o.spec = 0.3)
		out.add(pm)
	if look.satchel:
		# A satchel on the right hip on a strap from the left shoulder, with a coil of rope
		# tied to it, because you never know.
		var sat := _c(look, "satchel_col")
		var bag_at := Vector3(-0.235, 0.85, -0.03)
		var ss_ := S.Sculpt.new()
		ss_.bone(b_hips).tag(0).blend(0.02)
		ss_.box(bag_at, Vector3(0.045, 0.085, 0.1), 0.04, Vector3(0, 0, -0.08))
		ss_.tag(1).blend(0.01)
		ss_.box(bag_at + Vector3(-0.012, 0.045, 0), Vector3(0.05, 0.05, 0.104), 0.03, Vector3(0, 0, -0.08))
		var sm := ss_.mesh(0.013 / quality)
		ss_.dress(sm, func(p: Vector3, _n: Vector3, tagw: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
			o.col = S.mixc(S.mixc(sat, sat.darkened(0.3), tagw[1] * 0.5), sat.lightened(0.15), (S.fbm3(p * 20.0) - 0.5) * 0.9)
			o.kind = S.K_LEATHER
			o.spec = 0.3)
		out.add(sm)
		var buckle2 := S.block(Vector3(0.006, 0.016, 0.014), 0.004)
		buckle2.fill(brass, 0.8, 1.0, S.K_METAL, b_hips)
		buckle2.xform(Transform3D(Basis.IDENTITY, bag_at + Vector3(-0.072, 0.02, 0.0)))
		out.add(buckle2)
		var rope := S.torus(0.05, 0.013, 14, 6)
		rope.fill(S.hex(0xb59a6a), 0.1, 0.0, S.K_CLOTH, b_hips)
		rope.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
			var c := S.mixc(S.hex(0xb59a6a), S.hex(0x7a6440), S.ss(0.3, 0.7, absf(sin(atan2(p.x, p.z) * 18.0 + p.y * 60.0))))
			return Color(c.r, c.g, c.b, old.a))
		rope.xform(Transform3D(Basis(Vector3(0, 0, 1), PI / 2.0 - 0.08), bag_at + Vector3(-0.035, -0.02, -0.12)))
		out.add(rope)
		# The strap, across the chest and back.
		var strap := PackedVector3Array([
			Vector3(-0.19, 0.93, 0.03), Vector3(-0.13, 1.08, 0.12), Vector3(-0.03, 1.22, 0.14), Vector3(0.07, 1.33, 0.12),
			Vector3(0.14, 1.43, 0.04), Vector3(0.13, 1.44, -0.06), Vector3(0.06, 1.33, -0.13), Vector3(-0.06, 1.18, -0.13),
			Vector3(-0.16, 1.02, -0.1), Vector3(-0.2, 0.93, -0.07)])
		out.add(S.ribbon(body_sc, strap, 0.034, 0.008, leather_dark, 0.3, 0.0, S.K_LEATHER, 0.03, 0.03))
	if look.armour == "jerkin":
		# Studs on the leather.
		for i in 7:
			for j in 3:
				var a := (i - 3) * 0.26
				var p0 := Vector3(sin(a) * 0.17, 1.12 + j * 0.1, cos(a) * 0.13)
				var p: Vector3 = body_sc.snap(p0, 8)
				var st := S.sphere(0.009, 6, 4)
				st.fill(S.hex(0x9aa0a8), 0.8, 1.0, S.K_METAL, b_chest if p.y > 1.15 else bi("spine"))
				st.xform(Transform3D(Basis.IDENTITY, p + body_sc.grad(p) * 0.004))
				out.add(st)
	if look.badge:
		# Sir Osric's turnip, stitched on the breast. He insisted.
		var chest: Vector3 = body_sc.snap(Vector3(0.075, 1.3, 0.13), 8)
		var nrm: Vector3 = body_sc.grad(chest)
		var face := Basis.looking_at(-nrm, Vector3.UP)
		var turnip := S.lathe([[0.0, -0.03], [0.007, -0.022], [0.018, -0.006], [0.02, 0.006], [0.015, 0.016], [0.005, 0.021], [0.0, 0.022]], 10)
		turnip.fill(S.hex(0xe6bc4c), 0.3, 0.0, S.K_CLOTH, b_chest)
		turnip.xform(Transform3D(face * Basis.from_scale(Vector3(1.0, 1.0, 0.3)), chest + nrm * 0.004))
		out.add(turnip)
		for a in [-0.5, 0.0, 0.5]:
			var leaf := S.sphere(0.007, 6, 4)
			leaf.fill(S.hex(0x6f9a4a), 0.1, 0.0, S.K_CLOTH, b_chest)
			leaf.xform(Transform3D(face * Basis(Vector3(0, 0, 1), -a) * Basis.from_scale(Vector3(0.7, 2.2, 0.5)), chest + nrm * 0.004 + face * Vector3(sin(a) * 0.016, 0.03 + cos(a) * 0.006, 0.0)))
			out.add(leaf)


# ------------------------------------------------------------------ held things

static func _wood(p: Vector3, o_col: Color, light := 0x9a6a3e, dark := 0x5e3c20) -> Color:
	return S.mixc(S.hex(light), S.hex(dark), S.ss(0.3, 0.75, S.noise3(Vector3(p.x * 60.0, p.y * 60.0, p.z * 6.0))) * 0.7)


## A shaft along +Z from z0 to z1.
static func _haft(out: S.Builder, z0: float, z1: float, r0: float, r1: float, light := 0x9a6a3e, dark := 0x5e3c20) -> void:
	var h := S.lathe([[0.0, z0], [r0, z0 + 0.004], [r0, z0 + 0.02], [lerpf(r0, r1, 0.5), (z0 + z1) * 0.5], [r1, z1 - 0.01], [0.0, z1]], 8)
	h.fill(S.hex(light), 0.15, 0.0, S.K_LEATHER, 0)
	h.xform(Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0), Vector3.ZERO))
	h.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		var c := _wood(p, old, light, dark)
		return Color(c.r, c.g, c.b, old.a))
	out.add(h)


## Leather lashing: a few turns round the haft at z.
static func _lash(out: S.Builder, z: float, r: float, turns := 3, col := 0x6a4024) -> void:
	for i in turns:
		var t := S.torus(r + 0.006, 0.006, 10, 5)
		t.fill(S.hex(col), 0.25, 0.0, S.K_LEATHER, 0)
		t.xform(Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0 + (i - turns * 0.5) * 0.25), Vector3(0, 0, z + (i - (turns - 1) * 0.5) * 0.014)))
		out.add(t)


static func _stone_paint(s: S.Surf, base := 0x8c8a84, dark := 0x55534e) -> void:
	s.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
		var c := S.mixc(S.hex(base), S.hex(dark), S.fbm3(p * 40.0) * 0.9)
		return Color(c.r, c.g, c.b, old.a))


static func _iron(s: S.Surf, edge_axis := -1, edge_at := 0.0) -> void:
	s.repaint(func(p: Vector3, n: Vector3, old: Color) -> Color:
		var c := S.mixc(S.hex(0x8a909a), S.hex(0x4f545c), (S.fbm3(p * 30.0) - 0.3) * 0.9)
		if edge_axis >= 0 and p[edge_axis] > edge_at:
			c = S.mixc(c, S.hex(0xd6dbe2), 0.7)
		return Color(c.r, c.g, c.b, old.a))


## The mesh of a held thing, in grip space (see GRIP_L / ITEMS).
static func build_tool(id: String) -> ArrayMesh:
	var out := S.Builder.new()
	match id:
		"axe_stone", "pick_stone":
			_haft(out, -0.12, 0.54, 0.019, 0.016)
			_lash(out, 0.46, 0.017, 4)
			var head := S.Sculpt.new()
			head.bone(0).blend(0.01)
			if id == "axe_stone":
				# A knapped flint, wedged in a split haft and bound.
				head.box(Vector3(0, 0.07, 0.47), Vector3(0.02, 0.085, 0.058), 0.018, Vector3(0.12, 0, 0))
				head.box(Vector3(0, 0.145, 0.47), Vector3(0.007, 0.025, 0.075), 0.006, Vector3(0.12, 0, 0))
			else:
				head.cone(Vector3(0, 0.0, 0.46), Vector3(0, 0.21, 0.43), 0.03, 0.007, Vector3(0.75, 1, 1))
				head.cone(Vector3(0, 0.0, 0.46), Vector3(0, -0.13, 0.44), 0.027, 0.009, Vector3(0.75, 1, 1))
			var hs := head.mesh(0.007)
			head.dress(hs, func(p: Vector3, _n: Vector3, _t: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
				o.col = S.mixc(S.hex(0x8e8c86), S.hex(0x4e4c48), S.fbm3(p * 45.0) * 0.9)
				o.kind = S.K_HORN
				o.spec = 0.35)
			out.add(hs)
		"axe_iron":
			_haft(out, -0.12, 0.6, 0.02, 0.018)
			var head := S.Sculpt.new()
			head.bone(0).blend(0.012)
			head.box(Vector3(0, -0.005, 0.54), Vector3(0.024, 0.034, 0.04), 0.013)           # the eye
			head.cone(Vector3(0, 0.02, 0.54), Vector3(0, 0.12, 0.54), 0.022, 0.009, Vector3(0.5, 1, 1.8))  # cheek
			head.box(Vector3(0, 0.135, 0.54), Vector3(0.007, 0.024, 0.095), 0.006)           # the bit
			head.cone(Vector3(0, -0.03, 0.54), Vector3(0, -0.065, 0.54), 0.02, 0.014)        # poll
			var hs := head.mesh(0.006)
			head.dress(hs, func(p: Vector3, _n: Vector3, _t: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
				o.col = S.mixc(S.hex(0x8a909a), S.hex(0x4a4f58), (S.fbm3(p * 30.0) - 0.3) * 0.9)
				if p.y > 0.11:
					o.col = S.mixc(o.col, S.hex(0xdfe4ea), 0.75)
				o.kind = S.K_METAL
				o.metal = 1.0
				o.spec = 0.6)
			out.add(hs)
		"pick_iron":
			_haft(out, -0.12, 0.6, 0.02, 0.018)
			var head := S.Sculpt.new()
			head.bone(0).blend(0.012)
			head.box(Vector3(0, 0.0, 0.55), Vector3(0.022, 0.03, 0.03), 0.012)
			head.cone(Vector3(0, 0.02, 0.55), Vector3(0, 0.24, 0.51), 0.02, 0.004, Vector3(0.8, 1, 1))
			head.cone(Vector3(0, -0.02, 0.55), Vector3(0, -0.2, 0.51), 0.02, 0.006, Vector3(0.8, 1, 1))
			var hs := head.mesh(0.006)
			head.dress(hs, func(p: Vector3, _n: Vector3, _t: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
				o.col = S.mixc(S.hex(0x8a909a), S.hex(0x4a4f58), (S.fbm3(p * 30.0) - 0.3) * 0.9)
				o.kind = S.K_METAL
				o.metal = 1.0
				o.spec = 0.55)
			out.add(hs)
		"sword":
			# A plain arming sword: Sir Osric's old one, which he says he lent you.
			var bl := S.blade(0.1, 0.88, 0.026, 0.007, 0.12)
			bl.fill(S.hex(0xd8dde6), 0.9, 1.0, S.K_METAL, 0)
			bl.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
				var c := S.mixc(S.hex(0xe2e6ee), S.hex(0x8e96a4), S.ss(0.01, 0.024, absf(p.x)) * 0.4 + S.ss(0.004, 0.0, absf(p.x)) * 0.3)
				return Color(c.r, c.g, c.b, old.a))
			out.add(bl)
			var guard := S.block(Vector3(0.085, 0.016, 0.016), 0.008)
			guard.fill(S.hex(0x6e737c), 0.7, 1.0, S.K_METAL, 0)
			guard.xform(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.088)))
			out.add(guard)
			var grip := S.lathe([[0.0, -0.075], [0.019, -0.075], [0.022, -0.035], [0.019, 0.0], [0.022, 0.04], [0.019, 0.075], [0.0, 0.075]], 8)
			grip.fill(S.hex(0x4d2e19), 0.25, 0.0, S.K_LEATHER, 0)
			grip.xform(Transform3D(Basis(Vector3(1, 0, 0), PI / 2.0), Vector3(0, 0, 0.005)))
			out.add(grip)
			var pommel := S.sphere(0.028, 10, 6)
			pommel.fill(S.hex(0x6e737c), 0.7, 1.0, S.K_METAL, 0)
			pommel.xform(Transform3D(Basis.from_scale(Vector3(1, 1, 0.8)), Vector3(0, 0, -0.088)))
			out.add(pommel)
		"knife":
			var bl := S.blade(0.06, 0.28, 0.019, 0.005, 0.08)
			bl.fill(S.hex(0xc8ccd4), 0.85, 1.0, S.K_METAL, 0)
			out.add(bl)
			_haft(out, -0.06, 0.065, 0.017, 0.016, 0x6a4a30, 0x3e2a1a)
			var bol := S.block(Vector3(0.024, 0.014, 0.008), 0.005)
			bol.fill(S.hex(0x9a7a3a), 0.7, 1.0, S.K_METAL, 0)
			bol.xform(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.062)))
			out.add(bol)
		"spear":
			_haft(out, -0.7, 1.12, 0.019, 0.017)
			var head := S.Sculpt.new()
			head.bone(0).blend(0.01)
			head.cone(Vector3(0, 0, 1.1), Vector3(0, 0, 1.17), 0.021, 0.017)            # socket
			head.ell(Vector3(0, 0, 1.24), Vector3(0.034, 0.008, 0.09))                 # leaf blade
			head.cone(Vector3(0, 0, 1.25), Vector3(0, 0, 1.34), 0.012, 0.002, Vector3(1, 0.5, 1))
			var hs := head.mesh(0.006)
			head.dress(hs, func(p: Vector3, _n: Vector3, _t: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
				o.col = S.mixc(S.hex(0x9aa0aa), S.hex(0x50555e), (S.fbm3(p * 30.0) - 0.4) * 0.8)
				if absf(p.x) > 0.02:
					o.col = S.mixc(o.col, S.hex(0xdfe4ea), 0.6)
				o.kind = S.K_METAL
				o.metal = 1.0
				o.spec = 0.6)
			out.add(hs)
			_lash(out, 1.09, 0.018, 3)
		"club":
			var sc := S.Sculpt.new()
			sc.bone(0).blend(0.03).soft(0.03)
			sc.cone(Vector3(0, 0, -0.1), Vector3(0, 0, 0.55), 0.022, 0.058)
			sc.blend(0.02)
			for k: Array in [[Vector3(0.045, 0.01, 0.42), 0.022], [Vector3(-0.03, 0.04, 0.5), 0.024], [Vector3(0.01, -0.05, 0.55), 0.02], [Vector3(-0.04, -0.02, 0.36), 0.018], [Vector3(0.02, 0.05, 0.3), 0.016]]:
				sc.ball(k[0], k[1])
			var cs := sc.mesh(0.014)
			sc.dress(cs, func(p: Vector3, _n: Vector3, _t: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
				o.col = S.mixc(S.hex(0x8a5e36), S.hex(0x4e3018), S.ss(0.3, 0.75, S.noise3(Vector3(p.x * 50.0, p.y * 50.0, p.z * 8.0))) * 0.8)
				if p.z < 0.05:
					o.col = S.mixc(S.hex(0x5a3a22), S.hex(0x3a2414), S.fbm3(p * 30.0))
				o.kind = S.K_LEATHER
				o.spec = 0.15)
			out.add(cs)
		"hammer":
			_haft(out, -0.1, 0.42, 0.017, 0.015)
			var hd := S.block(Vector3(0.032, 0.085, 0.034), 0.009)
			hd.fill(S.hex(0x7a808a), 0.6, 1.0, S.K_METAL, 0)
			_iron(hd)
			hd.xform(Transform3D(Basis.IDENTITY, Vector3(0, 0.0, 0.4)))
			out.add(hd)
			var face := S.lathe([[0.0, 0.0], [0.03, 0.0], [0.03, 0.012], [0.0, 0.016]], 10)
			face.fill(S.hex(0x9aa0aa), 0.7, 1.0, S.K_METAL, 0)
			face.xform(Transform3D(Basis.IDENTITY, Vector3(0, 0.08, 0.4)))
			out.add(face)
		"torch":
			_haft(out, -0.14, 0.44, 0.02, 0.024, 0x7a5a3a, 0x4a3220)
			var rag := S.Sculpt.new()
			rag.bone(0).blend(0.02)
			rag.cone(Vector3(0, 0, 0.38), Vector3(0, 0, 0.5), 0.042, 0.036)
			rag.ball(Vector3(0.01, 0.0, 0.44), 0.045)
			var rs := rag.mesh(0.008)
			rag.dress(rs, func(p: Vector3, _n: Vector3, _t: PackedFloat32Array, _ao: float, o: S.Paint) -> void:
				o.col = S.mixc(S.hex(0x6a5a44), S.hex(0x1e1712), S.ss(0.42, 0.5, p.z) * 0.9 + (S.fbm3(p * 40.0) - 0.5) * 0.6)
				o.kind = S.K_CLOTH
				o.spec = 0.05)
			out.add(rs)
		"shield":
			# A round shield of boards, rimmed in rawhide, with an iron boss. Worn on the
			# forearm: its face looks out along +X (the grip's), boss outward.
			var face := S.lathe([[0.0, -0.012], [0.29, -0.012], [0.3, 0.0, 1], [0.29, 0.016], [0.0, 0.03]], 24)
			face.fill(S.hex(0x9a6a3e), 0.15, 0.0, S.K_LEATHER, 0)
			face.repaint(func(p: Vector3, _n: Vector3, old: Color) -> Color:
				var board := absf(fposmod(p.x * 9.0, 1.0) - 0.5)
				var c := S.mixc(S.hex(0x9a6a3e), S.hex(0x6a4424), S.ss(0.42, 0.5, board) * 0.7 + S.fbm3(p * 25.0) * 0.4)
				# A painted turnip, of course.
				var r := Vector2(p.x, p.z).length()
				if p.y > 0.0 and r > 0.1 and r < 0.22:
					c = S.mixc(c, S.hex(0x9c2a34), 0.65)
				return Color(c.r, c.g, c.b, old.a))
			out.add(face)
			var rim := S.torus(0.297, 0.017, 32, 6)
			rim.fill(S.hex(0xc9a774), 0.2, 0.0, S.K_LEATHER, 0)
			out.add(rim)
			var boss := S.lathe([[0.075, 0.0], [0.07, 0.02], [0.05, 0.05], [0.02, 0.066], [0.0, 0.068]], 12)
			boss.fill(S.hex(0x7a808a), 0.7, 1.0, S.K_METAL, 0)
			_iron(boss)
			boss.xform(Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 0)))
			out.add(boss)
			var b := _moved(out, Transform3D(Basis(Vector3(0, 0, 1), -PI / 2.0), Vector3(0.05, 0, 0)))
			return b.build(false)
	return out.build(false)


## The same pieces, moved.
static func _moved(b: S.Builder, t: Transform3D) -> S.Builder:
	var s := _as_surf(b)
	s.xform(t)
	var out := S.Builder.new()
	out.add(s)
	return out
