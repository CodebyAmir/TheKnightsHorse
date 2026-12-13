# Scenery pieces. Each function stamps a prop into a GeoBuilder at the current
# origin, facing +Z, so the level can place them with gb.at(x, y, z, yaw, ...).
# Use as:  const P = preload("res://scripts/world/props.gd")
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")

const C := {
	"wood": 0x8a6238, "wood_dark": 0x6a4a2a, "wood_light": 0xa97c4a, "plank": 0x9b7447,
	"stone": 0xa9a59a, "stone_dark": 0x86837a, "stone_light": 0xc4c0b3, "plaster": 0xeadfc6, "plaster_warm": 0xe6cfa6,
	"thatch": 0xc9a850, "tile": 0xb5553c, "tile_dark": 0x8f4333, "slate": 0x5f6b78,
	"leaf": 0x5f9a3c, "leaf_dark": 0x4a8233, "leaf_light": 0x86b84a, "pine": 0x3f7a4a, "pine_dark": 0x2f6640,
	"trunk": 0x7a5632, "hay": 0xe0c060, "cloth": 0x8c2f39, "gold": 0xe2b84a, "iron": 0x5a5d66,
	"canvas": 0xe8dcc0, "red": 0xc8412f, "blue": 0x4a6fa8, "flame": 0xffa62b,
}

const SIGN_FONT := "res://fonts/almendra-latin-700-normal.woff"

static var _sign_textures := {}


# ---------------------------------------------------------------- vegetation (built once, instanced many times)
# Note: wherever the original draws several random numbers inside one call, they are
# drawn into variables first here, in the same order, so the shapes come out the same.

static func tree_round(seed_: int) -> ArrayMesh:
	var rng := M.rng(seed_)
	var gb := B.GeoBuilder.new(seed_)
	var h := rng.rr(2.2, 3.2)
	gb.cyl(0.16, 0.26, h, C.trunk, 0, h / 2.0, 0, 6)
	gb.cyl(0.07, 0.11, 1.1, C.trunk, 0.35, h * 0.8, 0, 5, 0, 0, -0.9)
	var cols := [C.leaf, C.leaf_dark, C.leaf_light]
	var n := 4 + int(floor(rng.f() * 3.0))
	for i in n:
		var a := rng.f() * PI * 2.0
		var r := rng.rr(1.1, 1.75)
		var off := 0.0 if i == 0 else rng.rr(0.6, 1.3)
		var y := h + rng.rr(0.3, 1.6)
		var sy := rng.rr(0.8, 1.0)
		var ry := rng.f() * 3.0
		gb.blob(r, cols[i % 3], cos(a) * off, y, sin(a) * off, 1, 1.0, sy, 1.0, ry)
	return gb.build()


static func tree_pine(seed_: int) -> ArrayMesh:
	var rng := M.rng(seed_)
	var gb := B.GeoBuilder.new(seed_)
	var h := rng.rr(6.0, 9.0)
	gb.cyl(0.12, 0.24, h * 0.5, C.trunk, 0, h * 0.25, 0, 6)
	var tiers := 4
	for i in tiers:
		var t := float(i) / (tiers - 1)
		var r := (1.0 - t * 0.68) * rng.rr(1.7, 2.1)
		var x := rng.rr(-0.08, 0.08)
		var z := rng.rr(-0.08, 0.08)
		var ry := rng.f() * 3.0
		gb.cone(r, h * 0.36, C.pine if i % 2 else C.pine_dark, x, h * (0.32 + t * 0.56), z, 7, 0.0, ry)
	return gb.build()


static func bush(seed_: int) -> ArrayMesh:
	var rng := M.rng(seed_)
	var gb := B.GeoBuilder.new(seed_)
	var n := 3 + int(floor(rng.f() * 2.0))
	for i in n:
		var r := rng.rr(0.45, 0.8)
		var x := rng.rr(-0.5, 0.5)
		var y := rng.rr(0.3, 0.55)
		var z := rng.rr(-0.5, 0.5)
		var ry := rng.f() * 3.0
		gb.blob(r, C.leaf_dark if i % 2 else C.leaf, x, y, z, 0, 1.0, 0.8, 1.0, ry)
	if rng.f() < 0.5:
		for i in 5:
			var x := rng.rr(-0.6, 0.6)
			var y := rng.rr(0.5, 0.9)
			var z := rng.rr(-0.6, 0.6)
			gb.blob(0.07, 0xc8412f, x, y, z)
	return gb.build()


static func rock(seed_: int) -> ArrayMesh:
	var rng := M.rng(seed_)
	var gb := B.GeoBuilder.new(seed_)
	var col: int = C.stone if rng.f() < 0.5 else C.stone_dark
	var sx := rng.rr(0.8, 1.3)
	var sy := rng.rr(0.5, 0.9)
	var sz := rng.rr(0.8, 1.2)
	var ry := rng.f() * 3.0
	gb.blob(1.0, col, 0, 0.35, 0, 0, sx, sy, sz, ry)
	if rng.f() < 0.6:
		var x := rng.rr(0.5, 0.9)
		var z := rng.rr(-0.5, 0.5)
		var ry2 := rng.f() * 3.0
		gb.blob(0.5, C.stone_light, x, 0.2, z, 0, 1.0, 0.7, 1.0, ry2)
	return gb.build()


static func grass_tuft() -> ArrayMesh:
	var v := PackedVector3Array()
	var col := PackedColorArray()
	var blades := 7
	var base := B.col(0x76ab4c)
	var tip := B.col(0xb4d96c)
	for i in blades:
		var a := (float(i) / blades) * PI * 2.0 + i * 1.3
		var r := 0.07 + (i % 3) * 0.06
		var cx := cos(a) * r
		var cz := sin(a) * r
		var w := 0.028
		var h := 0.16 + (i % 3) * 0.07
		var px := cos(a + 1.57) * w
		var pz := sin(a + 1.57) * w
		v.append_array([Vector3(cx - px, 0, cz - pz), Vector3(cx + px, 0, cz + pz), Vector3(cx + cos(a) * 0.06, h, cz + sin(a) * 0.06)])
		col.append_array([base, base, tip])
	return B.tris_to_mesh(v, col)


static func flower(petal: int) -> ArrayMesh:
	var gb := B.GeoBuilder.new(3)
	gb.jitter = 0.0
	gb.cyl(0.01, 0.012, 0.26, 0x6a9c40, 0, 0.13, 0, 4)
	gb.box(0.09, 0.012, 0.035, 0x6a9c40, 0.04, 0.1, 0, 0, 0, 0.5)
	for i in 5:
		var a := (float(i) / 5.0) * PI * 2.0
		gb.blob(0.05, petal, cos(a) * 0.055, 0.28, sin(a) * 0.055, 0, 1.0, 0.45, 1.0)
	gb.blob(0.035, 0xf2c530, 0, 0.295, 0, 0, 1.0, 0.7, 1.0)
	return gb.build()


static func reed() -> ArrayMesh:
	var gb := B.GeoBuilder.new(4)
	for i in 4:
		var a := i * 1.7
		var x := cos(a) * 0.09
		var z := sin(a) * 0.09
		var h := 1.0 + (i % 3) * 0.3
		gb.box(0.025, h, 0.025, 0x6f9c4a, x, h / 2.0, z, 0.06 * cos(a), 0, 0.06 * sin(a))
		if i % 2 == 0:
			gb.box(0.05, 0.2, 0.05, 0x6b4a2a, x, h, z)
	return gb.build()


static func wheat_stalk() -> ArrayMesh:
	var gb := B.GeoBuilder.new(5)
	gb.box(0.03, 0.75, 0.03, 0xd6b24a, 0, 0.375, 0)
	gb.box(0.07, 0.24, 0.07, 0xe9cc62, 0, 0.84, 0)
	return gb.build()


# ---------------------------------------------------------------- buildings and furniture

## HouseOpts `o` is a Dictionary: {w, d, h, roof, wall, seed} and optionally chimney (bool), timber (bool).
static func house(gb, o: Dictionary) -> void:
	var rng := M.rng(o.seed)
	var w: float = o.w
	var d: float = o.d
	var h: float = o.h
	gb.box(w + 0.3, 0.4, d + 0.3, C.stone_dark, 0, 0.2, 0)  # footing
	gb.box(w, h, d, o.wall, 0, h / 2.0 + 0.3, 0)
	if o.get("timber", true) != false:
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				gb.box(0.18, h, 0.18, C.wood_dark, (sx * w) / 2.0, h / 2.0 + 0.3, (sz * d) / 2.0)
		gb.box(w + 0.1, 0.16, 0.1, C.wood_dark, 0, h + 0.25, d / 2.0)
		gb.box(w + 0.1, 0.16, 0.1, C.wood_dark, 0, h * 0.5 + 0.3, d / 2.0)
		gb.box(0.1, 0.16, d + 0.1, C.wood_dark, w / 2.0, h * 0.5 + 0.3, 0)
		gb.box(0.1, 0.16, d + 0.1, C.wood_dark, -w / 2.0, h * 0.5 + 0.3, 0)
		# A diagonal brace, because every timber house has one.
		gb.box(0.1, h * 0.62, 0.08, C.wood_dark, w * 0.3, h * 0.78 + 0.25, d / 2.0 + 0.01, 0, 0, 0.7)
	var roof_h := maxf(1.5, w * 0.42)
	gb.roof(w + 0.9, roof_h, d + 0.8, o.roof, 0, h + 0.3, 0)
	gb.box(0.2, 0.14, d + 0.9, C.wood_dark, 0, h + 0.3 + roof_h, 0)
	# Door with a step and a lintel.
	var dx := rng.rr(-w * 0.2, w * 0.2)
	gb.box(0.95, 1.75, 0.12, C.wood, dx, 1.17, d / 2.0 + 0.02)
	gb.box(1.15, 0.14, 0.16, C.wood_dark, dx, 2.1, d / 2.0 + 0.03)
	gb.box(0.06, 0.06, 0.08, C.gold, dx + 0.3, 1.15, d / 2.0 + 0.1)
	gb.box(1.3, 0.16, 0.5, C.stone, dx, 0.38, d / 2.0 + 0.3)
	# Windows with shutters and a flower box.
	var win_x := -w * 0.3 if dx > 0.0 else w * 0.3
	_house_window(gb, o, win_x, h * 0.55 + 0.3, d / 2.0 + 0.02, 0.0)
	_house_window(gb, o, w / 2.0 + 0.02, h * 0.55 + 0.3, rng.rr(-d * 0.2, d * 0.2), PI / 2.0)
	_house_window(gb, o, -w / 2.0 - 0.02, h * 0.55 + 0.3, rng.rr(-d * 0.2, d * 0.2), -PI / 2.0)
	if o.get("chimney", true) != false:
		var cx := w * 0.28
		gb.box(0.6, roof_h + 1.1, 0.6, C.stone, cx, h + 0.3 + roof_h * 0.45, -d * 0.2)
		gb.box(0.74, 0.14, 0.74, C.stone_dark, cx, h + 0.85 + roof_h, -d * 0.2)


static func _house_window(gb, o: Dictionary, x: float, y: float, z: float, ry: float) -> void:
	var shutter := 0x5a7a4a if o.roof == C.thatch else 0x4a6a5a
	var window := func():
		gb.box(0.72, 0.72, 0.08, 0x33485c, 0, 0, 0)
		gb.box(0.8, 0.08, 0.12, C.wood_dark, 0, 0.4, 0.01)
		gb.box(0.8, 0.08, 0.12, C.wood_dark, 0, -0.4, 0.01)
		gb.box(0.05, 0.72, 0.1, C.wood_dark, 0, 0, 0.02)
		gb.box(0.28, 0.76, 0.05, shutter, -0.52, 0, 0.03)
		gb.box(0.28, 0.76, 0.05, shutter, 0.52, 0, 0.03)
		gb.box(0.8, 0.14, 0.2, C.wood, 0, -0.52, 0.12)
		for i in 4:
			gb.blob(0.08, [0xe2557a, 0xf2d04a, 0xffffff, 0xd9482f][i], -0.27 + i * 0.18, -0.4, 0.14)
	gb.at(x, y, z, ry, window)


## Open-fronted stable with a hay loft.
static func stable(gb) -> void:
	var w := 7.5
	var d := 5.0
	var h := 2.9
	gb.box(w, h, 0.2, C.plank, 0, h / 2.0, -d / 2.0)
	gb.box(0.2, h, d, C.plank, -w / 2.0, h / 2.0, 0)
	gb.box(0.2, h, d, C.plank, w / 2.0, h / 2.0, 0)
	gb.box(0.16, h, d * 0.9, C.wood_dark, 0, h / 2.0, -0.2)  # stall divider
	for x in [-w / 2.0, 0.0, w / 2.0]:
		gb.box(0.26, h + 0.1, 0.26, C.wood_dark, x, h / 2.0, d / 2.0)
	gb.box(w + 0.3, 0.24, 0.24, C.wood_dark, 0, h, d / 2.0)
	gb.roof(w + 1.2, 2.2, d + 1.3, C.thatch, 0, h, 0)
	gb.box(w - 0.4, 0.1, d - 0.4, C.wood_light, 0, h - 0.05, 0)
	# Hay in the loft and in the stalls.
	gb.blob(1.0, C.hay, -1.9, h + 0.45, -0.6, 0, 1.5, 0.7, 1.2)
	gb.blob(0.9, C.hay, 1.7, 0.35, -1.5, 0, 1.4, 0.6, 1.2)
	gb.blob(0.8, C.hay, -1.8, 0.3, -1.4, 0, 1.4, 0.6, 1.2)
	# Half doors on the stalls.
	gb.box(1.5, 1.1, 0.1, C.wood, -2.55, 0.6, d / 2.0 - 0.02)
	gb.box(1.5, 0.1, 0.12, C.wood_dark, -2.55, 1.15, d / 2.0 - 0.02)
	# Tack on the wall: a spare bridle and a bucket.
	gb.cyl(0.2, 0.16, 0.3, C.iron, 3.0, 0.15, 1.6, 8)
	gb.box(0.05, 0.6, 0.3, C.wood_dark, w / 2.0 - 0.14, 1.6, 0.6)


static func trough(gb) -> void:
	gb.box(2.2, 0.5, 0.12, C.wood, 0, 0.42, 0.38)
	gb.box(2.2, 0.5, 0.12, C.wood, 0, 0.42, -0.38)
	gb.box(0.12, 0.5, 0.88, C.wood, 1.1, 0.42, 0)
	gb.box(0.12, 0.5, 0.88, C.wood, -1.1, 0.42, 0)
	gb.box(2.1, 0.08, 0.7, 0x4ea7cf, 0, 0.56, 0)
	for x in [-0.9, 0.9]:
		gb.box(0.16, 0.36, 0.9, C.wood_dark, x, 0.1, 0)


static func hay_bale(gb, round_: bool = true) -> void:
	if round_:
		gb.cyl(0.62, 0.62, 1.0, C.hay, 0, 0.62, 0, 10, 0, 0, PI / 2.0)
		gb.cyl(0.64, 0.64, 0.06, 0xb89a45, 0.25, 0.62, 0, 10, 0, 0, PI / 2.0)
		gb.cyl(0.64, 0.64, 0.06, 0xb89a45, -0.25, 0.62, 0, 10, 0, 0, PI / 2.0)
	else:
		gb.box(1.1, 0.5, 0.6, C.hay, 0, 0.25, 0)
		gb.box(1.12, 0.52, 0.05, 0xb89a45, 0, 0.25, 0.15)
		gb.box(1.12, 0.52, 0.05, 0xb89a45, 0, 0.25, -0.15)


static func barrel(gb) -> void:
	gb.cyl(0.3, 0.3, 0.8, C.wood, 0, 0.4, 0, 9)
	gb.cyl(0.34, 0.34, 0.3, C.wood_light, 0, 0.4, 0, 9)
	gb.cyl(0.32, 0.32, 0.05, C.iron, 0, 0.14, 0, 9)
	gb.cyl(0.32, 0.32, 0.05, C.iron, 0, 0.66, 0, 9)


static func crate(gb, s: float = 0.7) -> void:
	gb.box(s, s, s, C.wood_light, 0, s / 2.0, 0)
	gb.box(s + 0.04, 0.08, s + 0.04, C.wood_dark, 0, s - 0.04, 0)
	gb.box(s + 0.04, 0.08, s + 0.04, C.wood_dark, 0, 0.04, 0)
	gb.box(0.08, s, 0.02, C.wood_dark, 0, s / 2.0, s / 2.0 + 0.01, 0, 0, 0.78)


static func cart(gb) -> void:
	gb.box(1.5, 0.12, 2.6, C.plank, 0, 0.85, 0)
	gb.box(0.1, 0.5, 2.6, C.wood, 0.75, 1.1, 0)
	gb.box(0.1, 0.5, 2.6, C.wood, -0.75, 1.1, 0)
	gb.box(1.5, 0.5, 0.1, C.wood, 0, 1.1, -1.3)
	for x in [0.9, -0.9]:
		gb.cyl(0.55, 0.55, 0.1, C.wood_dark, x, 0.55, -0.3, 10, 0, 0, PI / 2.0)
		gb.cyl(0.12, 0.12, 0.16, C.iron, x, 0.55, -0.3, 6, 0, 0, PI / 2.0)
	gb.box(0.1, 0.1, 1.9, C.wood, 0.5, 0.75, 2.1, 0.2)
	gb.box(0.1, 0.1, 1.9, C.wood, -0.5, 0.75, 2.1, 0.2)
	gb.box(0.18, 0.5, 0.18, C.wood_dark, 0, 0.3, 2.7)


static func well(gb) -> void:
	gb.cyl(1.1, 1.2, 0.9, C.stone, 0, 0.45, 0, 10)
	gb.cyl(0.9, 0.9, 0.1, 0x2c3a44, 0, 0.88, 0, 10)
	gb.cyl(1.2, 1.2, 0.12, C.stone_light, 0, 0.92, 0, 10)
	gb.cyl(0.9, 0.9, 0.14, 0x2c3a44, 0, 0.93, 0, 10)
	for x in [1.0, -1.0]:
		gb.box(0.16, 2.2, 0.16, C.wood_dark, x, 1.9, 0)
	gb.roof(2.8, 0.9, 1.8, C.tile, 0, 2.95, 0, PI / 2.0)
	gb.cyl(0.07, 0.07, 2.0, C.wood, 0, 2.5, 0, 6, 0, 0, PI / 2.0)
	gb.cyl(0.015, 0.015, 1.3, C.wood_light, 0, 1.85, 0, 4)
	gb.cyl(0.16, 0.13, 0.26, C.wood, 0, 1.2, 0, 7)


static func signpost(gb) -> void:
	gb.cyl(0.07, 0.09, 2.3, C.wood_dark, 0, 1.15, 0, 6)
	gb.cone(0.1, 0.15, C.wood_dark, 0, 2.37, 0, 6)


## Stone wayshrine: the checkpoints. The flag is added separately so it can rise.
static func shrine(gb) -> void:
	gb.cyl(0.75, 0.85, 0.3, C.stone_dark, 0, 0.15, 0, 8)
	gb.cyl(0.42, 0.5, 1.5, C.stone, 0, 1.05, 0, 8)
	gb.box(0.9, 0.16, 0.9, C.stone_light, 0, 1.86, 0)
	gb.box(0.55, 0.6, 0.55, C.stone, 0, 2.24, 0)
	gb.roof(0.95, 0.5, 0.95, C.slate, 0, 2.54, 0)
	gb.box(0.3, 0.36, 0.06, 0x2a2622, 0, 2.2, 0.26)
	gb.cyl(0.03, 0.03, 2.6, C.wood_dark, 0.6, 2.2, -0.3, 5)


static func tent(gb, color: int) -> void:
	gb.roof(3.2, 2.1, 3.6, color, 0, 0, 0)
	gb.box(0.08, 2.3, 0.08, C.wood_dark, 0, 1.15, 1.82)
	gb.box(0.08, 2.3, 0.08, C.wood_dark, 0, 1.15, -1.82)
	gb.box(0.9, 1.3, 0.04, 0x2a211a, 0, 0.65, 1.81)


static func market_stall(gb, awning: int) -> void:
	for x in [-1.2, 1.2]:
		for z in [-0.7, 0.7]:
			gb.box(0.1, 2.3, 0.1, C.wood_dark, x, 1.15, z)
	gb.box(2.6, 0.1, 1.5, C.plank, 0, 0.95, 0)
	gb.box(2.8, 0.06, 1.9, awning, 0, 2.38, 0.1, 0.22)
	for i in 5:
		gb.box(0.28, 0.07, 1.9, 0xf2ead8, -1.12 + i * 0.56, 2.4, 0.1, 0.22)
	# Wares.
	for i in 6:
		gb.blob(0.11, [0xc8412f, 0xe0902c, 0x7fb04f][i % 3], -0.9 + i * 0.36, 1.09, 0.2)
	gb.cyl(0.25, 0.2, 0.25, C.wood, 0.7, 1.12, -0.3, 8)
	gb.box(0.5, 0.3, 0.4, C.wood_light, -0.7, 1.15, -0.3)


static func gate_tower(gb, h: float = 8.0) -> void:
	gb.cyl(2.2, 2.5, h, C.stone, 0, h / 2.0, 0, 8)
	gb.cyl(2.6, 2.3, 0.8, C.stone_light, 0, h + 0.2, 0, 8)
	for i in 8:
		var a := (float(i) / 8.0) * PI * 2.0 + 0.39
		gb.box(0.9, 0.9, 0.6, C.stone_light, sin(a) * 2.35, h + 1.0, cos(a) * 2.35, 0, a)
	gb.cone(2.3, 2.6, C.tile, 0, h + 2.4, 0, 8)
	gb.cyl(0.04, 0.04, 1.6, C.wood_dark, 0, h + 4.3, 0, 4)
	gb.box(0.3, 1.0, 0.1, 0x241f1c, 0, h * 0.62, 2.28)
	gb.box(0.3, 1.0, 0.1, 0x241f1c, 0, h * 0.3, 2.42)


static func wall_segment(gb, len_: float, h: float = 5.0) -> void:
	gb.box(len_, h, 1.3, C.stone, 0, h / 2.0, 0)
	gb.box(len_, 0.3, 1.7, C.stone_light, 0, h + 0.1, 0)
	var n := int(floor(len_ / 1.6))
	for i in n:
		if i % 2 == 0:
			gb.box(0.8, 0.8, 0.5, C.stone_light, -len_ / 2.0 + 0.8 + i * 1.6, h + 0.6, 0.55)


static func campfire(gb) -> void:
	for i in 8:
		var a := (float(i) / 8.0) * PI * 2.0
		gb.blob(0.2, C.stone if i % 2 else C.stone_dark, cos(a) * 0.62, 0.1, sin(a) * 0.62, 0, 1.0, 0.7, 1.0, a)
	for i in 4:
		gb.cyl(0.07, 0.08, 0.9, 0x4a3524, 0, 0.2, 0, 5, 1.2, (float(i) / 4.0) * PI * 2.0, 0)
	gb.blob(0.16, 0x2a211c, 0, 0.06, 0, 0, 2.6, 0.3, 2.6)


static func log_seat(gb, len_: float = 2.2) -> void:
	gb.cyl(0.26, 0.28, len_, C.trunk, 0, 0.28, 0, 8, 0, 0, PI / 2.0)
	gb.cyl(0.2, 0.2, 0.02, 0xd9b98a, len_ / 2.0 + 0.005, 0.28, 0, 8, 0, 0, PI / 2.0)
	gb.cyl(0.2, 0.2, 0.02, 0xd9b98a, -len_ / 2.0 - 0.005, 0.28, 0, 8, 0, 0, PI / 2.0)


static func stump(gb) -> void:
	gb.cyl(0.4, 0.5, 0.5, C.trunk, 0, 0.25, 0, 8)
	gb.cyl(0.38, 0.38, 0.03, 0xd9b98a, 0, 0.51, 0, 8)


static func rowboat(gb) -> void:
	gb.box(1.0, 0.1, 2.6, C.wood, 0, 0.1, 0)
	gb.box(0.1, 0.45, 2.6, C.wood_light, 0.52, 0.3, 0, 0, 0, -0.2)
	gb.box(0.1, 0.45, 2.6, C.wood_light, -0.52, 0.3, 0, 0, 0, 0.2)
	gb.box(1.0, 0.45, 0.1, C.wood_light, 0, 0.3, -1.3)
	gb.cone(0.56, 0.9, C.wood_light, 0, 0.3, 1.7, 4, PI / 2.0, PI / 4.0)
	gb.box(0.95, 0.06, 0.3, C.wood_dark, 0, 0.36, -0.3)
	gb.box(0.06, 0.06, 2.0, C.wood_dark, 0.3, 0.42, 0.2, 0, 0.3)


static func lantern_post(gb) -> void:
	gb.cyl(0.06, 0.08, 2.6, C.wood_dark, 0, 1.3, 0, 6)
	gb.box(0.7, 0.07, 0.07, C.wood_dark, 0.3, 2.55, 0)
	gb.box(0.2, 0.28, 0.2, 0xffd27a, 0.6, 2.3, 0)
	gb.box(0.26, 0.05, 0.26, C.iron, 0.6, 2.46, 0)
	gb.box(0.26, 0.05, 0.26, C.iron, 0.6, 2.14, 0)


## The painted face of a sign board (no lettering): background, wood grain and a border,
## laid out exactly like the original's 256-pixel-high canvas.
static func _sign_face(cw: int, ch: int, bg: Color, border: Color) -> ImageTexture:
	var key := "%d|%d|%s|%s" % [cw, ch, bg.to_html(false), border.to_html(false)]
	if _sign_textures.has(key):
		return _sign_textures[key]
	var img := Image.create(cw, ch, false, Image.FORMAT_RGB8)
	img.fill(bg)
	# Wood grain: faint dark lines that wander a little.
	var grain := bg.lerp(Color.html("#3a2412"), 0.14)
	var steps := maxi(8, int(cw / 4.0))
	for i in 26:
		var y0 := (float(i) / 26.0) * ch + sin(i * 3.1) * 4.0
		var y1 := y0 + sin(float(i)) * 7.0
		var y2 := y0 - cos(float(i)) * 7.0
		var y3 := y0 + 2.0
		var last_x := 0
		for k in range(1, steps + 1):
			var t := float(k) / steps
			var u := 1.0 - t
			var x := int(round((3.0 * u * u * t * 0.3 + 3.0 * u * t * t * 0.7 + t * t * t) * cw))
			var tm := t - 0.5 / steps
			var um := 1.0 - tm
			var y := int(floor(um * um * um * y0 + 3.0 * um * um * tm * y1 + 3.0 * um * tm * tm * y2 + tm * tm * tm * y3))
			if x > last_x and y >= 0 and y < ch:
				img.fill_rect(Rect2i(last_x, y, x - last_x, 1), grain)
			last_x = x
	img.fill_rect(Rect2i(0, 0, cw, 12), border)
	img.fill_rect(Rect2i(0, ch - 12, cw, 12), border)
	img.fill_rect(Rect2i(0, 0, 12, ch), border)
	img.fill_rect(Rect2i(cw - 12, 0, 12, ch), border)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_sign_textures[key] = tex
	return tex


## A sign painted with real text. `lines` is an Array of Strings; opts: bg, fg, border
## ("#rrggbb" strings) and font (a res:// path to a font file).
## Returns a board (Node3D) whose lettered face looks along its +Z.
static func make_sign(lines: Array, width: float = 1.6, height: float = 0.7, opts: Dictionary = {}) -> Node3D:
	var px := 256
	var cw := int(round(px * (width / height)))
	var ch := px
	var board := B.pivot()
	var backing := B.box(width, height, 0.07, B.mat(0x7a5632, {"rough": 0.9}))
	var face_mat := StandardMaterial3D.new()
	face_mat.albedo_texture = _sign_face(cw, ch, Color.html(opts.get("bg", "#b08a55")), Color.html(opts.get("border", "#5a3a1c")))
	face_mat.roughness = 0.85
	face_mat.metallic_specular = 0.4
	face_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var quad := QuadMesh.new()
	quad.size = Vector2(width, height)
	var face := MeshInstance3D.new()
	face.rotation_order = EULER_ORDER_XYZ
	face.mesh = quad
	face.material_override = face_mat
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	face.position.z = 0.037
	B.add(board, [backing, face])

	# The lettering: one Label3D per line, sized and placed as the canvas text was.
	var font: Font = load(opts.get("font", SIGN_FONT))
	var fg := Color.html(opts.get("fg", "#2c1a0c"))
	var m_per_px := height / px
	var line_h := float(ch - 44) / lines.size()
	var ref_size := 96
	for i in lines.size():
		var line: String = lines[i]
		var size := minf(line_h * 0.82, 110.0)
		var max_w := cw - 60.0
		var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, ref_size).x * (size / ref_size)
		if w > max_w:
			size *= max_w / w
		var label := Label3D.new()
		label.rotation_order = EULER_ORDER_XYZ
		label.text = line
		label.font = font
		label.font_size = ref_size
		label.pixel_size = size * m_per_px / ref_size
		label.modulate = fg
		label.outline_size = 0
		label.shaded = true
		label.double_sided = false
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		label.position = Vector3(0, height / 2.0 - (22.0 + line_h * (i + 0.5)) * m_per_px, 0.041)
		board.add_child(label)
	return board
