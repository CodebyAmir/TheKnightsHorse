# How the player's squire looks: the character creator's choices, kept as one plain
# Dictionary (saved with the game), and how to put them on a body.
# Use as:  const Looks = preload("res://scripts/survival/hero/looks.gd")
#
#   var look := Looks.defaults()          # or Looks.preset(i), Looks.random(rng)
#   look.nose_len = 0.4                   # shape keys run -1..1 (0 = as sculpted)
#   Looks.apply(body, look)               # a Body made with BodyM.Body.new("custom")
#
# Shape keys are the head's blend shapes (HeroModel.MORPHS). Colours are picked from the
# palettes below by index. The face paint (brows, lips, freckles, war paint, scars) is
# drawn by shaders/hero.gdshader from these numbers.
extends RefCounted

const HeroModel = preload("res://scripts/actors/hero_model.gd")

## Skin tones, fair to deep.
const SKIN := [0xf6d7c3, 0xf0c8ad, 0xe8b996, 0xe5b590, 0xd9a07a, 0xc98f6a, 0xb57a55, 0xa0684a, 0x925d42, 0x86563c, 0x7a4d36, 0x6e4530]
const HAIR := [0x16110d, 0x2a1d15, 0x4a2e1c, 0x6b4428, 0x7a3f20, 0xa0522d, 0xc46a32, 0xd8995a, 0xe3c088, 0xcdbb94, 0xe8e0cf,
	0x8b8680, 0xd6d3cc, 0x2c3e66, 0x2f5a3c, 0x6e2234]
const EYES := [0x3b2414, 0x5a3b22, 0x7a5a2e, 0xa77a2a, 0x4f7a3a, 0x6f8a62, 0x3e6e9e, 0x8fb4d6, 0x7c8590, 0x6a4f8c, 0xd0a030, 0xa8322a]
const LIPS := [0xc9827a, 0xb9665d, 0xa84d48, 0x8c3a3a, 0xc07080, 0x8a4a62, 0x6e4a3a, 0x9a6a5a]
const PAINTS := [0x2a4a8c, 0x1e5fa8, 0xb8862e, 0xa82a22, 0x1a1414, 0xe8e2d6, 0x3f7a3a, 0x6a2a6a]
const SHADOWS := [0x6e4a5e, 0x8a5a3a, 0x3c4a6e, 0x4a5e3c, 0x2a2224, 0x9a6a4a]
## Dyes for the jacket, the cowl and the trousers (all from one cloth palette), and the leather.
const CLOTH := [0x3c7685, 0x2f5d8a, 0x2c3e66, 0x4f7a4a, 0x34502f, 0x6a7034, 0xc4622d, 0x8c2f39, 0xa8322a, 0xc8962e,
	0x5e3f6e, 0x5b4636, 0x7a6a55, 0x3a3634, 0xd9cfb8, 0x6e7378]
const LEATHERS := [0x7c4b29, 0x5a3a22, 0x3a2618, 0xa06c3d, 0x2a2420, 0x6a2a22, 0x8a7a62, 0x4a3a2a]

## Names shown for the choices.
const HAIR_NAMES := {"tousled": "Tousled", "cropped": "Cropped", "long": "Long", "braid": "Braid", "bun": "Top knot",
	"crest": "Crest", "curly": "Curls", "bald": "Bare"}
const BEARD_NAMES := {"none": "None", "short": "Short", "full": "Full", "moustache": "Moustache", "goatee": "Goatee"}
const BROW_NAMES := ["Soft", "Arched", "Stern", "Straight"]
const PAINT_NAMES := ["None", "Mask", "Cheek stripes", "Chin line", "Half face", "Brow dots", "Tear line"]
const SCAR_NAMES := ["None", "Brow", "Cheek", "Lip", "Nose", "Jaw"]
const GEAR_NAMES := {"cowl": "Dagged cowl", "mantle": "Plain cowl", "hood": "Hood up", "none": "Bare neck"}

## Every shape key starts at 0; these are the rest.
const BASE := {
	"skin": 3, "hair_col": 4, "eye_col": 4, "brow_col": -1, "lip_col": 0, "paint_col": 0, "shadow_col": 0,
	"hair": "tousled", "beard": "none", "brow_shape": 0, "brow_thick": 0.5, "brow_lift": 0.0,
	"iris_size": 1.0, "pupil": 0.4, "freckles": 0.45, "blush": 0.25, "lip_tint": 0.25, "liner": 0.0, "shadow": 0.0,
	"paint": 0, "scar": 0, "stubble": 0.0, "age": 0.0, "height": 0.0,
	"gear": "cowl", "coat_col": 0, "hood_col": 6, "pants_col": 11, "leather_col": 0,
}

## Faces to start from. Each sets only what differs from BASE.
const PRESETS := [
	{"name": "Wren", "blurb": "Hired. Probably.", "look": {}},
	{"name": "Rowan", "blurb": "Sharp eyes, sharper tongue.", "look": {"gear": "mantle", "coat_col": 7, "hood_col": 13, "pants_col": 13, "leather_col": 4, "skin": 6, "hair_col": 1, "eye_col": 1, "hair": "braid", "brow_shape": 1, "brow_thick": 0.6, "freckles": 0.0,
		"lip_tint": 0.5, "lip_col": 2, "liner": 0.6, "jaw_w": -0.4, "chin_w": -0.4, "cheekbones": 0.6, "eye_size": 0.3, "eye_tilt": 0.4,
		"nose_w": -0.2, "nose_len": -0.2, "lips": 0.4, "head_w": -0.2}},
	{"name": "Hob", "blurb": "Gentle as a haystack.", "look": {"coat_col": 12, "hood_col": 4, "pants_col": 11, "leather_col": 1, "skin": 4, "hair_col": 3, "eye_col": 0, "hair": "cropped", "beard": "full", "brow_shape": 3, "brow_thick": 0.9,
		"freckles": 0.0, "blush": 0.1, "jaw_w": 0.7, "chin": 0.3, "chin_w": 0.5, "nose_w": 0.5, "nose_len": 0.3, "brow_ridge": 0.7,
		"eye_size": -0.3, "head_w": 0.3, "cheeks": 0.4, "stubble": 0.4, "age": 0.4, "height": 0.6}},
	{"name": "Tamsin", "blurb": "Freckles in bulk.", "look": {"gear": "mantle", "coat_col": 3, "hood_col": 9, "pants_col": 12, "leather_col": 3, "skin": 1, "hair_col": 7, "eye_col": 6, "hair": "long", "brow_shape": 0, "brow_thick": 0.35, "freckles": 0.9,
		"blush": 0.45, "lip_tint": 0.4, "lip_col": 4, "jaw_w": -0.5, "chin_w": -0.3, "eye_size": 0.5, "nose_tip": 0.6, "nose_w": -0.3,
		"nose_len": -0.4, "cheeks": 0.3, "head_w": -0.1, "height": -0.4}},
	{"name": "Bram", "blurb": "Undefeated by goats.", "look": {"gear": "none", "coat_col": 8, "hood_col": 14, "pants_col": 13, "leather_col": 2, "skin": 9, "hair_col": 0, "eye_col": 2, "hair": "curly", "beard": "short", "brow_shape": 2, "brow_thick": 0.7,
		"freckles": 0.0, "jaw_w": 0.4, "nose_w": 0.6, "lips": 0.6, "cheekbones": 0.3, "eye_gap": 0.2, "stubble": 0.3, "height": 0.3}},
	{"name": "Elsie", "blurb": "Hears everything.", "look": {"gear": "mantle", "coat_col": 10, "hood_col": 14, "pants_col": 15, "leather_col": 6, "skin": 0, "hair_col": 10, "eye_col": 7, "hair": "bun", "brow_shape": 1, "brow_thick": 0.3, "freckles": 0.2,
		"blush": 0.35, "liner": 0.8, "shadow": 0.4, "shadow_col": 0, "lip_tint": 0.6, "lip_col": 5, "eye_size": 0.4, "eye_tilt": 0.6,
		"ear_point": 1.0, "ears": 0.2, "jaw_w": -0.6, "chin": 0.2, "chin_w": -0.5, "nose_len": -0.3, "face_len": 0.2}},
	{"name": "Corin", "blurb": "Paint first, plan later.", "look": {"coat_col": 13, "hood_col": 8, "pants_col": 13, "leather_col": 4, "skin": 5, "hair_col": 13, "eye_col": 10, "hair": "crest", "brow_shape": 2, "brow_thick": 0.6, "freckles": 0.0,
		"paint": 1, "paint_col": 0, "scar": 1, "jaw_w": 0.2, "cheekbones": 0.8, "eye_depth": 0.5, "brow_ridge": 0.5, "nose_bridge": 0.6,
		"nose_len": 0.4, "lips": -0.2, "face_len": 0.3}},
	{"name": "Fen", "blurb": "Older than the horse.", "look": {"gear": "hood", "coat_col": 5, "hood_col": 11, "pants_col": 12, "leather_col": 7, "skin": 7, "hair_col": 11, "eye_col": 8, "hair": "tousled", "beard": "moustache", "brow_shape": 3, "brow_thick": 0.8,
		"freckles": 0.0, "age": 0.8, "scar": 5, "jaw_w": 0.3, "cheeks": -0.3, "eye_size": -0.2, "nose_len": 0.6, "nose_bridge": 0.8,
		"ears": 0.4, "head_h": 0.3, "stubble": 0.6}},
]


static func defaults() -> Dictionary:
	return normalized({})


## A preset by index, whole.
static func preset(i: int) -> Dictionary:
	var p: Dictionary = PRESETS[clampi(i, 0, PRESETS.size() - 1)]
	var d := normalized(p.look)
	d["preset"] = i
	return d


## Every key there, in range (missing or broken ones from BASE).
static func normalized(src) -> Dictionary:
	var d := BASE.duplicate()
	for m: String in HeroModel.MORPHS:
		d[m] = 0.0
	if src is Dictionary:
		for k in src:
			if d.has(k):
				var v = src[k]
				if typeof(d[k]) == TYPE_STRING:
					d[k] = str(v)
				elif typeof(d[k]) == TYPE_INT:
					d[k] = int(v)
				else:
					d[k] = float(v)
	for m: String in HeroModel.MORPHS:
		d[m] = clampf(float(d[m]), -1.0, 1.0)
	d.skin = clampi(int(d.skin), 0, SKIN.size() - 1)
	d.hair_col = clampi(int(d.hair_col), 0, HAIR.size() - 1)
	d.brow_col = clampi(int(d.brow_col), -1, HAIR.size() - 1)
	d.eye_col = clampi(int(d.eye_col), 0, EYES.size() - 1)
	d.lip_col = clampi(int(d.lip_col), 0, LIPS.size() - 1)
	d.paint_col = clampi(int(d.paint_col), 0, PAINTS.size() - 1)
	d.shadow_col = clampi(int(d.shadow_col), 0, SHADOWS.size() - 1)
	d.brow_shape = clampi(int(d.brow_shape), 0, BROW_NAMES.size() - 1)
	d.paint = clampi(int(d.paint), 0, PAINT_NAMES.size() - 1)
	d.scar = clampi(int(d.scar), 0, SCAR_NAMES.size() - 1)
	d.coat_col = clampi(int(d.coat_col), 0, CLOTH.size() - 1)
	d.hood_col = clampi(int(d.hood_col), 0, CLOTH.size() - 1)
	d.pants_col = clampi(int(d.pants_col), 0, CLOTH.size() - 1)
	d.leather_col = clampi(int(d.leather_col), 0, LEATHERS.size() - 1)
	if not (d.gear in HeroModel.GEARS):
		d.gear = "cowl"
	if not (d.hair in HeroModel.HAIRS):
		d.hair = "tousled"
	if not (d.beard in HeroModel.BEARDS):
		d.beard = "none"
	for k in ["brow_thick", "freckles", "blush", "lip_tint", "liner", "shadow", "stubble", "age", "pupil"]:
		d[k] = clampf(float(d[k]), 0.0, 1.0)
	d.iris_size = clampf(float(d.iris_size), 0.8, 1.2)
	d.brow_lift = clampf(float(d.brow_lift), -1.0, 1.0)
	d.height = clampf(float(d.height), -1.0, 1.0)
	return d


## Someone plausible, at random (shape keys kept modest, paint and scars now and then).
static func random(rng: RandomNumberGenerator) -> Dictionary:
	var d := normalized({})
	for m: String in HeroModel.MORPHS:
		d[m] = clampf(rng.randfn(0.0, 0.38), -1.0, 1.0)
	d.ear_point = 0.0 if rng.randf() < 0.8 else rng.randf_range(0.4, 1.0)
	d.skin = rng.randi() % SKIN.size()
	d.hair_col = rng.randi() % (HAIR.size() - 3) if rng.randf() < 0.9 else rng.randi() % HAIR.size()
	d.eye_col = rng.randi() % (EYES.size() - 2) if rng.randf() < 0.9 else rng.randi() % EYES.size()
	d.hair = HeroModel.HAIRS[rng.randi() % HeroModel.HAIRS.size()]
	d.beard = "none" if rng.randf() < 0.55 else HeroModel.BEARDS[1 + rng.randi() % (HeroModel.BEARDS.size() - 1)]
	d.brow_shape = rng.randi() % BROW_NAMES.size()
	d.brow_thick = rng.randf_range(0.2, 0.9)
	d.freckles = 0.0 if rng.randf() < 0.5 else rng.randf()
	d.blush = rng.randf_range(0.0, 0.5)
	d.lip_tint = rng.randf_range(0.0, 0.6)
	d.lip_col = rng.randi() % LIPS.size()
	d.liner = 0.0 if rng.randf() < 0.6 else rng.randf_range(0.3, 1.0)
	d.stubble = 0.0 if rng.randf() < 0.6 else rng.randf_range(0.2, 0.7)
	d.paint = 0 if rng.randf() < 0.75 else 1 + rng.randi() % (PAINT_NAMES.size() - 1)
	d.paint_col = rng.randi() % PAINTS.size()
	d.scar = 0 if rng.randf() < 0.75 else 1 + rng.randi() % (SCAR_NAMES.size() - 1)
	d.age = 0.0 if rng.randf() < 0.6 else rng.randf_range(0.2, 0.8)
	d.height = clampf(rng.randfn(0.0, 0.4), -1.0, 1.0)
	var g := rng.randf()
	d.gear = "cowl" if g < 0.4 else ("mantle" if g < 0.75 else ("none" if g < 0.9 else "hood"))
	d.coat_col = rng.randi() % CLOTH.size()
	d.hood_col = rng.randi() % CLOTH.size()
	d.pants_col = [11, 12, 13, 15, 2, 4][rng.randi() % 6]  # trousers: mostly sensible
	d.leather_col = rng.randi() % LEATHERS.size()
	return d


static func col(list: Array, i: int) -> Color:
	return Color.hex((int(list[clampi(i, 0, list.size() - 1)]) << 8) | 0xff)


## Put a look on a body made with Body.new("custom"). Does nothing to any other body.
static func apply(body, look: Dictionary) -> void:
	if body == null or body.material == null:
		return
	var d := normalized(look)
	for m: String in HeroModel.MORPHS:
		body.set_morph(m, float(d[m]))
	# The hood up hides the hair (all of it: it is a good hood).
	var want_hair := "" if d.hair == "bald" or d.gear == "hood" else "hair_" + str(d.hair)
	if str(body.get_meta("hair", "-")) != want_hair:
		body.set_meta("hair", want_hair)
		body.set_part("hair", HeroModel.custom_part(want_hair) if want_hair != "" else null)
	var want_gear := "" if d.gear == "none" else "gear_" + str(d.gear)
	if str(body.get_meta("gear", "-")) != want_gear:
		body.set_meta("gear", want_gear)
		body.set_part("gear", HeroModel.custom_part(want_gear) if want_gear != "" else null)
	var want_beard := "beard_" + str(d.beard)
	if str(body.get_meta("beard", "-")) != want_beard:
		body.set_meta("beard", want_beard)
		body.set_part("beard", HeroModel.custom_part(want_beard) if d.beard != "none" else null)
	var m: ShaderMaterial = body.material
	m.set_shader_parameter("skin_base", Color.hex((HeroModel.SKIN_BASE << 8) | 0xff))
	m.set_shader_parameter("hair_base", Color.hex((HeroModel.HAIR_BASE << 8) | 0xff))
	m.set_shader_parameter("skin_col", col(SKIN, d.skin))
	var hc := col(HAIR, d.hair_col)
	m.set_shader_parameter("hair_col", hc)
	m.set_shader_parameter("brow_col", (hc.darkened(0.25) if d.brow_col < 0 else col(HAIR, d.brow_col).darkened(0.2)))
	m.set_shader_parameter("iris_col", col(EYES, d.eye_col))
	m.set_shader_parameter("lip_col", col(LIPS, d.lip_col))
	m.set_shader_parameter("paint_col", col(PAINTS, d.paint_col))
	m.set_shader_parameter("shadow_col", col(SHADOWS, d.shadow_col))
	m.set_shader_parameter("coat_base", Color.hex((int(HeroModel.CUSTOM.coat) << 8) | 0xff))
	m.set_shader_parameter("hood_base", Color.hex((int(HeroModel.CUSTOM.hood) << 8) | 0xff))
	m.set_shader_parameter("pants_base", Color.hex((int(HeroModel.CUSTOM.pants) << 8) | 0xff))
	m.set_shader_parameter("leather_base", Color.hex((int(HeroModel.CUSTOM.leather) << 8) | 0xff))
	m.set_shader_parameter("coat_col", col(CLOTH, d.coat_col))
	m.set_shader_parameter("hood_col", col(CLOTH, d.hood_col))
	m.set_shader_parameter("pants_col", col(CLOTH, d.pants_col))
	m.set_shader_parameter("leather_col", col(LEATHERS, d.leather_col))
	for k in ["brow_thick", "brow_lift", "freckles", "blush", "lip_tint", "liner", "shadow", "stubble", "age", "pupil", "iris_size"]:
		m.set_shader_parameter(k, float(d[k]))
	m.set_shader_parameter("brow_shape", float(d.brow_shape))
	m.set_shader_parameter("paint", float(d.paint))
	m.set_shader_parameter("scar", float(d.scar))
	var h := 1.0 + float(d.height) * 0.05
	body.root.scale = Vector3(h, h, h)
