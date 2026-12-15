# The river's dressing, and everything that makes it feel alive: rocks with foam round
# them and wakes behind them, the rapids, the ford's stepping stones, lily pads, cattails,
# drifting leaves, dragonflies, a fish that jumps now and then, and the rings, wakes and
# splashes a horse makes in it. (The water's surface itself is shaders/water.gdshader, and
# its current is TerrainM.river_flow.)
#
# Use as:  const RiverM = preload("res://scripts/world/river.gd")
#          var river = RiverM.River.new(terrain, particles);  scene.add_child(river.group)
#
# What the game calls:
#
#   river.update(dt, time)
#       Every frame (Level.update already does it; calling it twice with the same `time`
#       does nothing the second time). `time` is the game's clock in seconds: the same one
#       the water is given, so everything stops together when the game is paused.
#
#   river.wade(x, z, speed, depth, yaw)
#       Every frame the horse is in the water. x, z: where it is (metres); speed: how fast
#       it is moving over the ground (m/s, the sign does not matter); depth: how deep the
#       water is there (metres: Terrain.water_depth, or the player's `water`); yaw: which
#       way it faces (radians, 0 = +Z, as everywhere in the game).
#       Standing still it sends out slow rings; moving, it pushes a bow wave, trails a
#       V-shaped wake and leaves churned foam behind; all of it is bigger once the water is
#       deep enough to swim in (about 1.1 m and more), and it throws spray above about 2 m/s.
#       Lily pads nearby are nudged aside.
#
#   river.splash(x, z, strength = 1.0)
#       Something going in: a horse landing from a jump (about 1), a hoof (0.3), a knight in
#       full plate (1.5). Rings, a patch of foam, and a crown of drops.
#
#   river.drip(x, y, z, amount = 1.0)
#       Every frame for a few seconds after the horse has left the water: x, y, z is the
#       middle of its body, `amount` runs from 1 (just out, streaming) down to 0 (dry).
#
#   river.ripple(x, z, size = 1.5, strength = 1.0)
#       One ring, `size` metres across when it fades (a hoof going in, a thrown apple).
#
#   river.rocks
#       The rocks that stand in mid-stream, as {x, z, r} (r = radius at the waterline), in
#       case the game wants them. Nothing here has a collider: everything can be walked or
#       swum through.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const WaterM = preload("res://scripts/gfx/water.gd")

const WL: float = TerrainM.WATER_LEVEL
const FORD_X: float = TerrainM.FORD_X

## Rocks standing in mid-stream: [x, metres sideways from the river's middle, radius at the
## waterline, height above the water]. None near the bridge (|x| < 6) or the ford (x 39..53).
const ROCKS := [
	# The rapids.
	[14.0, -2.6, 0.95, 0.55], [16.2, 3.2, 0.75, 0.40], [18.4, -0.2, 1.10, 0.70], [20.6, 4.9, 0.80, 0.45], [21.4, -4.6, 0.90, 0.50],
	[23.8, 1.9, 1.00, 0.60], [25.6, -2.4, 0.70, 0.35], [27.4, 4.2, 0.65, 0.35], [29.2, -0.4, 0.90, 0.50], [30.6, -5.0, 0.60, 0.30],
	# Here and there along the rest.
	[-128.0, 1.5, 0.9, 0.5], [-104.0, -2.5, 1.1, 0.6], [-88.0, 3.0, 0.7, 0.4], [-66.0, -1.0, 1.0, 0.6], [-63.6, 0.8, 0.6, 0.3],
	[-49.0, 3.8, 0.8, 0.45], [-38.5, -5.2, 1.0, 0.7], [8.8, 4.7, 0.6, 0.35], [63.0, -2.2, 1.0, 0.55], [66.0, 0.4, 0.6, 0.3],
	[79.0, 3.4, 0.8, 0.45], [96.0, -1.2, 1.1, 0.65], [118.0, 2.6, 0.8, 0.4], [140.0, -2.0, 0.9, 0.5],
]

## The bridge's trestle legs, as scripts/world/props.gd stands them (x either side of the
## deck, z measured from the middle of the bridge): each gets a small wake.
const BRIDGE_POST_X := 1.75
const BRIDGE_POST_Z := [-7.0, -3.2, 3.2, 7.0]

const STONE := 0x9a988b
const STONE_LIGHT := 0xb9b4a5
const STONE_WARM := 0xa79f8c
const MOSS := 0x64883f

# Kinds of foam the fx shader draws (shaders/water_fx.gdshader).
const RING := 0.0
const PATCH := 1.0
const STREAK := 2.0
const WAKE := 3.0
const BOW := 4.0

const MAX_FX := 200
const FX_STRIDE := 20  # 12 numbers of position and shape, 4 of colour, 4 for the shader
const FX_Y := WL + 0.035
const HIDE := 0.0001


class River:
	const Self_ = preload("res://scripts/world/river.gd")

	var group: Node3D = B.pivot()
	## The rocks that stand in mid-stream: {x, z, r}.
	var rocks: Array = []

	var terrain: TerrainM.Terrain
	var particles
	var _time := 0.0
	var _last_time := -1.0
	var _dt := 1.0 / 60.0
	var _rng := M.rng(4242)

	# Foam that comes and goes: rings, wakes, patches. One MultiMesh, written every frame.
	var _fx_mm: MultiMesh
	var _fx_buf := PackedFloat32Array()
	var _fx_x := PackedFloat32Array()
	var _fx_z := PackedFloat32Array()
	var _fx_vx := PackedFloat32Array()
	var _fx_vz := PackedFloat32Array()
	var _fx_dx := PackedFloat32Array()
	var _fx_dz := PackedFloat32Array()
	var _fx_len0 := PackedFloat32Array()
	var _fx_len1 := PackedFloat32Array()
	var _fx_wid0 := PackedFloat32Array()
	var _fx_wid1 := PackedFloat32Array()
	var _fx_age := PackedFloat32Array()
	var _fx_life := PackedFloat32Array()
	var _fx_kind := PackedFloat32Array()
	var _fx_seed := PackedFloat32Array()
	var _fx_alpha := PackedFloat32Array()
	var _fx_cursor := 1  # (slot 0 is the bow wave)
	var _fx_live := 0
	var _fx_dirty := true
	var _fx_mat: ShaderMaterial
	var _float_mat: ShaderMaterial
	var _mist: MultiMeshInstance3D
	var _mist_mm: MultiMesh
	var _mist_buf := PackedFloat32Array()
	var _mist_age := PackedFloat32Array()
	var _mist_at: Array[Vector3] = []
	var _mist_spots: Array[Vector3] = []

	# The wading horse.
	var _wade_x := 0.0
	var _wade_z := 0.0
	var _wade_fresh := 0.0  # seconds since wade() was last called
	var _trail := 0.0
	var _stand_t := 0.0
	var _hoof_t := 0.0
	var _bow := 0.0
	var _bow_want := 0.0
	var _bow_x := 0.0
	var _bow_z := 0.0
	var _bow_dx := 0.0
	var _bow_dz := 1.0
	var _bow_size := 1.5
	var _push := Vector4(0.0, 0.0, 1.6, 0.0)
	var _drip_carry := 0.0
	var _spray_carry := 0.0

	# Small lives.
	var _leaves_mm: MultiMesh
	var _leaves: Array = []  # {x, z, spin, a, s, col}
	var _flies: Array = []  # {obj, wl, wr, home: Vector3, to: Vector3, t, ph}
	var _fish: Node3D
	var _fish_t := 3.0
	## Where the listener (the horse) is, so a fish landing nearby can be heard. Set by the game.
	var ear := Vector3.INF
	var _fish_jump := -1.0
	var _fish_from := Vector3.ZERO
	var _fish_dir := Vector2(1, 0)
	var _rise_t := 2.0

	func _init(terrain_: TerrainM.Terrain, particles_ = null) -> void:
		terrain = terrain_
		particles = particles_
		_fx_mat = WaterM.fx_material()
		_float_mat = ShaderMaterial.new()
		_float_mat.shader = load("res://shaders/lily.gdshader")
		_build_stones()
		_build_wakes()
		_build_fx()
		_build_lilies()
		_build_cattails()
		_build_leaves()
		_build_flies()
		_build_fish()
		_build_mist()
		_apply_settings()
		Settings.on_change(_apply_settings)

	# ------------------------------------------------------------------ helpers

	func _rz(x: float) -> float:
		return TerrainM.river_z(x)

	func _depth(x: float, z: float) -> float:
		return WL - terrain.height(x, z)

	static func _tone(hex: int, f: float) -> Color:
		var c := B.col(hex).srgb_to_linear()
		return Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1)).linear_to_srgb()

	func _apply_settings() -> void:
		var v: Dictionary = Settings.values
		var calm := 0.4 if v.reduce_motion else 1.0
		_float_mat.set_shader_parameter("motion", calm)
		if _mist != null:
			_mist.visible = v.quality != "low"

	# ------------------------------------------------------------------ rocks and stones

	## A lumpy boulder: an ellipsoid (a wide, b high) centred at (x, yc, z). Faces near the
	## waterline are dark and wet; the top of a big one is mossy.
	func _add_rock(verts: PackedVector3Array, cols: PackedColorArray, rng: M.Rng, x: float, yc: float, z: float, a: float, b: float, detail: int, hex: int, mossy: bool) -> void:
		var src: PackedVector3Array = B.ico_tris(1.0, detail)
		var lump := {}
		var turn := Basis(Vector3.UP, rng.f() * TAU) * Basis(Vector3(1, 0, 0), rng.rr(-0.12, 0.12))
		var squash := Vector3(a * rng.rr(0.88, 1.15), b, a * rng.rr(0.88, 1.15))
		var p := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		var i := 0
		while i < src.size():
			for k in 3:
				var d: Vector3 = src[i + k]
				var key := Vector3i(roundi(d.x * 500.0), roundi(d.y * 500.0), roundi(d.z * 500.0))
				if not lump.has(key):
					lump[key] = rng.rr(0.84, 1.14)
				var bump: float = lump[key]
				p[k] = turn * (d * bump * squash) + Vector3(x, yc, z)
			var mid: Vector3 = (p[0] + p[1] + p[2]) / 3.0
			var nrm: Vector3 = (p[1] - p[0]).cross(p[2] - p[0]).normalized()
			var c := _tone(hex, rng.rr(0.9, 1.08))
			if mossy and nrm.y > 0.8 and mid.y > WL + 0.2:
				c = _tone(Self_.MOSS, rng.rr(0.85, 1.1))
			elif mid.y < WL + 0.07:
				c = _tone(hex, rng.rr(0.5, 0.58))
			for k in 3:
				verts.append(p[k])
				cols.append(c)
			i += 3

	## A stepping stone: a flat-topped slab with a worn, slightly domed top and bevelled edge.
	func _add_slab(verts: PackedVector3Array, cols: PackedColorArray, rng: M.Rng, x: float, top: float, z: float, r: float, hex: int) -> void:
		var n := 7 + int(rng.f() * 3.0)
		var turn := rng.f() * TAU
		var tilt := Basis(Vector3(1, 0, 0), rng.rr(-0.05, 0.05)) * Basis(Vector3(0, 0, 1), rng.rr(-0.05, 0.05))
		var rim: Array[Vector3] = []
		var edge: Array[Vector3] = []
		var foot: Array[Vector3] = []
		for i in n:
			var a := turn + TAU * i / n + rng.rr(-0.12, 0.12)
			var rr := r * rng.rr(0.84, 1.1)
			var dir := Vector3(cos(a), 0, sin(a))
			rim.append(dir * rr * 0.8 + Vector3(0, -0.015, 0))
			edge.append(dir * rr + Vector3(0, -0.085, 0))
			foot.append(dir * rr * 1.12 + Vector3(0, -1.1, 0))
		var tris := PackedVector3Array()
		var faces := PackedInt32Array()  # 0 top, 1 bevel, 2 side
		var crown := Vector3(rng.rr(-0.1, 0.1) * r, 0.02, rng.rr(-0.1, 0.1) * r)
		for i in n:
			var j := (i + 1) % n
			tris.append_array([crown, rim[i], rim[j]])
			faces.append(0)
			tris.append_array([rim[i], edge[i], edge[j], rim[i], edge[j], rim[j]])
			faces.append_array([1, 1])
			tris.append_array([edge[i], foot[i], foot[j], edge[i], foot[j], edge[j]])
			faces.append_array([2, 2])
		tris = B._orient(tris, Vector3(0, -0.5, 0))
		var origin := Vector3(x, top, z)
		var f := 0
		var i := 0
		while i < tris.size():
			var kind := faces[f]
			var c := _tone(hex, rng.rr(0.97, 1.06) if kind == 0 else (rng.rr(0.84, 0.92) if kind == 1 else rng.rr(0.5, 0.58)))
			for k in 3:
				verts.append(origin + tilt * tris[i + k])
				cols.append(c)
			f += 1
			i += 3

	func _build_stones() -> void:
		var rng := M.rng(733)
		var verts := PackedVector3Array()
		var cols := PackedColorArray()
		# Boulders in mid-stream, sitting on the riverbed and breaking the surface.
		for e: Array in Self_.ROCKS:
			var x: float = e[0]
			var z: float = _rz(x) + e[1]
			var r: float = e[2]
			var top: float = e[3]
			var bed := terrain.height(x, z)
			var b := maxf((WL + top - bed + 0.25) / 2.0, top + 0.2)
			var sink := (b - top) / b
			var a := r / sqrt(maxf(1.0 - sink * sink, 0.08))
			_add_rock(verts, cols, rng, x, WL + top - b, z, a, b, 1, Self_.STONE if rng.f() < 0.6 else Self_.STONE_WARM, top > 0.42)
			rocks.append({"x": x, "z": z, "r": r})
		# Smaller stones strewn along the shallows and over the ford: some break the
		# surface, most lie on the bed where the clear water shows them.
		for i in 420:
			var x := rng.rr(-150.0, 150.0)
			var side := -1.0 if rng.f() < 0.5 else 1.0
			var at_ford := absf(x - Self_.FORD_X) < 9.0
			var off := rng.rr(0.0, 6.0) if at_ford else rng.rr(4.6, 7.9)
			var z := _rz(x) + side * off
			var d := _depth(x, z)
			var r := rng.rr(0.14, 0.42)
			var bob := rng.f()
			if d < -0.05 or d > 1.5 or absf(x) < 4.0:
				continue
			# (The line of stepping stones stays clear.)
			if at_ford and absf(x - Self_.FORD_X) < 2.6:
				continue
			_add_rock(verts, cols, rng, x, WL - d + r * rng.rr(0.05, 0.4), z, r * rng.rr(1.0, 1.5), r, 0,
				[Self_.STONE, Self_.STONE_LIGHT, Self_.STONE_WARM][int(bob * 2.99)], false)
		# The ford's stepping stones: where they always were, but worth looking at.
		var fz := _rz(Self_.FORD_X)
		for i in 9:
			var z := fz - 7.0 + i * 1.75
			var x: float = Self_.FORD_X + sin(i * 1.7) * 1.2
			var top := WL + rng.rr(0.09, 0.15)
			_add_slab(verts, cols, rng, x, top, z, rng.rr(0.6, 0.78), Self_.STONE_LIGHT if i % 2 else Self_.STONE_WARM)
			# A little companion beside some of them.
			if i % 3 != 1:
				var a := rng.f() * TAU
				_add_slab(verts, cols, rng, x + cos(a) * 0.95, WL + rng.rr(0.03, 0.08), z + sin(a) * 0.6, rng.rr(0.24, 0.36), Self_.STONE)
		var node := MeshInstance3D.new()
		node.rotation_order = EULER_ORDER_XYZ
		node.mesh = B.tris_to_mesh(verts, cols)
		node.material_override = B.scenery_mat()
		group.add_child(node)

	# ------------------------------------------------------------------ foam that stays put

	func _fx_quad() -> PlaneMesh:
		var quad := PlaneMesh.new()
		quad.size = Vector2(1, 1)
		return quad

	## Write one square of foam into a MultiMesh buffer. (dx, dz) is where its X axis points.
	static func _put(buf: PackedFloat32Array, i: int, x: float, y: float, z: float, dx: float, dz: float, length: float, width: float,
			alpha: float, kind: float, age: float, seed_: float) -> void:
		var o := i * Self_.FX_STRIDE
		buf[o] = dx * length
		buf[o + 1] = 0.0
		buf[o + 2] = -dz * width
		buf[o + 3] = x
		buf[o + 4] = 0.0
		buf[o + 5] = 1.0
		buf[o + 6] = 0.0
		buf[o + 7] = y
		buf[o + 8] = dz * length
		buf[o + 9] = 0.0
		buf[o + 10] = dx * width
		buf[o + 11] = z
		buf[o + 12] = 1.0
		buf[o + 13] = 1.0
		buf[o + 14] = 1.0
		buf[o + 15] = alpha
		buf[o + 16] = kind
		buf[o + 17] = age
		buf[o + 18] = seed_
		buf[o + 19] = length

	## Wakes behind the rocks, the bridge's legs and the stepping stones, and the pillow of
	## water piled up against the upstream side of each rock. They never move: the shader
	## runs the foam along them.
	func _build_wakes() -> void:
		var rng := M.rng(91)
		var list: Array = []  # [x, z, dx, dz, length, width, alpha, kind, speed]
		for e: Array in Self_.ROCKS:
			var x: float = e[0]
			var z: float = _rz(x) + e[1]
			var r: float = e[2]
			var flow := TerrainM.river_flow(x, z)
			var speed := flow.length()
			if speed < 0.05:
				continue
			var dir := flow / speed
			var length := r * (3.2 + speed * 1.7)
			var strength := clampf(0.35 + speed * 0.28, 0.0, 1.0)
			list.append([x + dir.x * (r * 0.55 + length * 0.5), z + dir.y * (r * 0.55 + length * 0.5), dir.x, dir.y, length, r * (2.6 + speed * 0.5), strength, Self_.WAKE, speed])
			list.append([x - dir.x * r * 0.55, z - dir.y * r * 0.55, -dir.x, -dir.y, r * 2.3, r * 2.9, clampf(0.25 + speed * 0.25, 0.0, 0.95), Self_.BOW, speed])
			if e[0] >= TerrainM.RAPIDS[0] and e[0] <= TerrainM.RAPIDS[1]:
				_mist_spots.append(Vector3(x + dir.x * r, WL + 0.3, z + dir.y * r))
		var bz := _rz(0.0)
		for side: float in [-1.0, 1.0]:
			for dz: float in Self_.BRIDGE_POST_Z:
				var x: float = side * Self_.BRIDGE_POST_X
				var z: float = bz + dz
				var flow := TerrainM.river_flow(x, z)
				var speed := flow.length()
				if speed < 0.3 or _depth(x, z) < 0.15:
					continue
				var dir := flow / speed
				list.append([x + dir.x * 1.25, z + dir.y * 1.25, dir.x, dir.y, 2.3, 0.95, 0.75, Self_.WAKE, speed])
		var fz := _rz(Self_.FORD_X)
		for i in 9:
			var z := fz - 7.0 + i * 1.75
			var x: float = Self_.FORD_X + sin(i * 1.7) * 1.2
			var flow := TerrainM.river_flow(x, z)
			var speed := flow.length()
			if speed < 0.2 or _depth(x, z) < 0.12:
				continue
			var dir := flow / speed
			list.append([x + dir.x * 1.5, z + dir.y * 1.5, dir.x, dir.y, 2.1, 1.5, 0.6, Self_.WAKE, speed * 1.4])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = _fx_quad()
		mm.instance_count = list.size()
		var buf := PackedFloat32Array()
		buf.resize(list.size() * Self_.FX_STRIDE)
		for i in list.size():
			var e: Array = list[i]
			_put(buf, i, e[0], Self_.FX_Y - 0.01, e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8], rng.f())
		mm.buffer = buf
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = _fx_mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(node)

	# ------------------------------------------------------------------ foam that comes and goes

	func _build_fx() -> void:
		var n: int = Self_.MAX_FX
		_fx_x.resize(n)
		_fx_z.resize(n)
		_fx_vx.resize(n)
		_fx_vz.resize(n)
		_fx_dx.resize(n)
		_fx_dz.resize(n)
		_fx_len0.resize(n)
		_fx_len1.resize(n)
		_fx_wid0.resize(n)
		_fx_wid1.resize(n)
		_fx_age.resize(n)
		_fx_life.resize(n)
		_fx_life.fill(0.0)
		_fx_kind.resize(n)
		_fx_seed.resize(n)
		_fx_alpha.resize(n)
		_fx_mm = MultiMesh.new()
		_fx_mm.transform_format = MultiMesh.TRANSFORM_3D
		_fx_mm.use_colors = true
		_fx_mm.use_custom_data = true
		_fx_mm.mesh = _fx_quad()
		_fx_mm.instance_count = n
		_fx_mm.custom_aabb = AABB(Vector3(TerrainM.MIN_X, WL - 1.0, 250.0), Vector3(TerrainM.MAX_X - TerrainM.MIN_X, 2.0, 100.0))
		_fx_buf.resize(n * Self_.FX_STRIDE)
		_fx_buf.fill(0.0)
		for i in n:
			_put(_fx_buf, i, 0.0, -50.0, 0.0, 1.0, 0.0, Self_.HIDE, Self_.HIDE, 0.0, 0.0, 1.0, 0.0)
		_fx_mm.buffer = _fx_buf
		var node := MultiMeshInstance3D.new()
		node.multimesh = _fx_mm
		node.material_override = _fx_mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.custom_aabb = _fx_mm.custom_aabb
		group.add_child(node)

	## Start one piece of foam. It lives `life` seconds (after waiting `delay`), growing from
	## (len0 x wid0) to (len1 x wid1) metres, sliding at (vx, vz) plus the river's own current.
	func _foam(kind: float, x: float, z: float, dx: float, dz: float, len0: float, len1: float, wid0: float, wid1: float,
			life: float, alpha: float, vx: float = 0.0, vz: float = 0.0, delay: float = 0.0) -> void:
		var i := _fx_cursor
		_fx_cursor += 1
		if _fx_cursor >= Self_.MAX_FX:
			_fx_cursor = 1
		var flow := TerrainM.river_flow(x, z)
		_fx_x[i] = x
		_fx_z[i] = z
		_fx_vx[i] = vx + flow.x
		_fx_vz[i] = vz + flow.y
		_fx_dx[i] = dx
		_fx_dz[i] = dz
		_fx_len0[i] = len0
		_fx_len1[i] = len1
		_fx_wid0[i] = wid0
		_fx_wid1[i] = wid1
		_fx_age[i] = -delay
		_fx_life[i] = maxf(life, 0.05)
		_fx_kind[i] = kind
		_fx_seed[i] = randf()
		_fx_alpha[i] = alpha
		_fx_live = Self_.MAX_FX

	func _update_fx(dt: float) -> void:
		# The bow wave has a slot of its own and simply follows the horse.
		_bow = move_toward(_bow, _bow_want if _wade_fresh < 0.12 else 0.0, dt * (5.0 if _wade_fresh < 0.12 else 3.0))
		if _bow > 0.01:
			_put(_fx_buf, 0, _bow_x, Self_.FX_Y + 0.005, _bow_z, _bow_dx, _bow_dz, _bow_size, _bow_size * 1.25, _bow, Self_.BOW, 1.5, 0.37)
		else:
			_put(_fx_buf, 0, 0.0, -50.0, 0.0, 1.0, 0.0, Self_.HIDE, Self_.HIDE, 0.0, 0.0, 1.0, 0.0)
		var busy := _fx_live > 0 or _bow > 0.01
		if not busy and not _fx_dirty:
			return
		# (One more upload after the last of it has gone, so nothing is left showing.)
		_fx_dirty = busy
		var any := 0
		for i in range(1, Self_.MAX_FX):
			var life := _fx_life[i]
			if life <= 0.0:
				continue
			var age := _fx_age[i] + dt
			_fx_age[i] = age
			if age >= life:
				_fx_life[i] = 0.0
				_put(_fx_buf, i, 0.0, -50.0, 0.0, 1.0, 0.0, Self_.HIDE, Self_.HIDE, 0.0, 0.0, 1.0, 0.0)
				continue
			any += 1
			if age < 0.0:
				continue
			var x := _fx_x[i] + _fx_vx[i] * dt
			var z := _fx_z[i] + _fx_vz[i] * dt
			_fx_x[i] = x
			_fx_z[i] = z
			var t := age / life
			# Spread quickly at first, then ever more slowly.
			var g := 1.0 - (1.0 - t) * (1.0 - t)
			_put(_fx_buf, i, x, Self_.FX_Y, z, _fx_dx[i], _fx_dz[i], lerpf(_fx_len0[i], _fx_len1[i], g), lerpf(_fx_wid0[i], _fx_wid1[i], g),
				_fx_alpha[i], _fx_kind[i], t, _fx_seed[i])
		_fx_live = any
		_fx_mm.buffer = _fx_buf

	# ------------------------------------------------------------------ what the game calls

	func ripple(x: float, z: float, size: float = 1.5, strength: float = 1.0) -> void:
		_foam(Self_.RING, x, z, 1.0, 0.0, size * 0.18, size, size * 0.18, size, 0.9 + size * 0.45, clampf(strength, 0.0, 1.0))

	func wade(x: float, z: float, speed: float, depth: float, yaw: float) -> void:
		if depth <= 0.03:
			return
		var fx := sin(yaw)
		var fz := cos(yaw)
		var sp := absf(speed)
		if speed < -0.05:
			fx = -fx
			fz = -fz
		var swim := M.sstep(0.9, 1.3, depth)
		var size := lerpf(0.7, 1.0, M.sstep(0.08, 0.5, depth)) * (1.0 + 0.45 * swim)
		var moved := 0.0
		if _wade_fresh < 0.25:
			moved = minf(M.hypot(x - _wade_x, z - _wade_z), 1.5)
		_wade_x = x
		_wade_z = z
		_wade_fresh = 0.0
		_push = Vector4(x, z, 1.5 + 0.5 * swim, 1.0)
		var dt := _dt
		if sp < 0.5:
			# Standing: slow rings from the body, quick small ones from a shifting hoof.
			_bow_want = 0.0
			_stand_t -= dt
			if _stand_t <= 0.0:
				_stand_t = randf_range(0.55, 0.85)
				ripple(x + randf_range(-0.15, 0.15), z + randf_range(-0.15, 0.15), 2.6 * size, 0.75)
			_hoof_t -= dt
			if _hoof_t <= 0.0:
				_hoof_t = randf_range(0.5, 1.3)
				var along := 0.62 if randf() < 0.5 else -0.62
				var across := 0.24 if randf() < 0.5 else -0.24
				ripple(x + fx * along + fz * across, z + fz * along - fx * across, 0.9, 0.7)
			return
		# Moving: a bow wave at the chest...
		var pace := clampf(sp / 3.2, 0.0, 1.0)
		_bow_want = (0.35 + 0.6 * pace) * lerpf(0.7, 1.0, swim)
		_bow_size = (1.15 + 0.55 * pace) * size
		_bow_x = x + fx * 0.72 * size
		_bow_z = z + fz * 0.72 * size
		_bow_dx = fx
		_bow_dz = fz
		# ...two arms of wake peeling off behind it, and churned foam in between.
		_trail += moved
		var gap := 0.3
		var out := 0.5 + 0.2 * swim  # how fast the arms move apart, m/s
		var open := asin(clampf(out / maxf(sp, 0.6), 0.2, 0.75))
		while _trail >= gap:
			_trail -= gap
			for side: float in [-1.0, 1.0]:
				var px := x + fx * 0.5 * size + side * fz * 0.3 * size
				var pz := z + fz * 0.5 * size - side * fx * 0.3 * size
				var ax := -fx * cos(open) + side * fz * sin(open)
				var az := -fz * cos(open) - side * fx * sin(open)
				_foam(Self_.STREAK, px, pz, ax, az, 0.7 + 0.2 * sp, 1.2 + 0.35 * sp, 0.3 * size, 0.62 * size,
					(1.5 + 0.5 * pace + 0.7 * swim) * randf_range(0.85, 1.15), (0.5 + 0.4 * pace) * lerpf(0.75, 1.0, swim), side * fz * out, -side * fx * out)
			if randf() < 0.75:
				var a := randf() * TAU
				_foam(Self_.PATCH, x - fx * 0.7 * size + randf_range(-0.25, 0.25), z - fz * 0.7 * size + randf_range(-0.25, 0.25), cos(a), sin(a),
					0.6 * size, 1.5 * size, 0.6 * size, 1.5 * size, randf_range(1.5, 2.4) + swim, 0.55 + 0.35 * pace)
		_hoof_t -= dt
		if _hoof_t <= 0.0 and swim < 0.5:
			_hoof_t = 0.5 / maxf(sp, 1.0) + 0.08
			var along := 0.6 if randf() < 0.5 else -0.6
			var across := 0.24 if randf() < 0.5 else -0.24
			ripple(x + fx * along + fz * across, z + fz * along - fx * across, 0.8 + 0.2 * sp, 0.6)
		# Spray off the chest once it is really moving.
		if particles != null and sp > 2.0:
			_spray_carry += (sp - 1.6) * 9.0 * size * dt
			while _spray_carry >= 1.0:
				_spray_carry -= 1.0
				var side := 1.0 if randf() < 0.5 else -1.0
				particles.spray(x + fx * 0.8 * size + side * fz * 0.25, WL + 0.08, z + fz * 0.8 * size - side * fx * 0.25, 1,
					fx * 0.6 + side * fz * 0.7, fz * 0.6 - side * fx * 0.7, 0.45 + 0.12 * sp)

	func splash(x: float, z: float, strength: float = 1.0) -> void:
		var s := clampf(strength, 0.15, 2.0)
		var k := sqrt(s)
		_foam(Self_.RING, x, z, 1.0, 0.0, 0.6 * k, 3.4 * k, 0.6 * k, 3.4 * k, 1.5 + 0.4 * k, 1.0)
		_foam(Self_.RING, x, z, 1.0, 0.0, 0.5 * k, 4.6 * k, 0.5 * k, 4.6 * k, 2.0 + 0.5 * k, 0.85, 0.0, 0.0, 0.16)
		_foam(Self_.RING, x, z, 1.0, 0.0, 0.5 * k, 5.8 * k, 0.5 * k, 5.8 * k, 2.5 + 0.6 * k, 0.6, 0.0, 0.0, 0.38)
		var a := randf() * TAU
		_foam(Self_.PATCH, x, z, cos(a), sin(a), 1.1 * k, 2.7 * k, 1.1 * k, 2.7 * k, 2.4 + 0.8 * k, 0.95)
		if s > 0.6:
			for i in 3:
				var b := randf() * TAU
				_foam(Self_.PATCH, x + cos(b) * 0.9 * k, z + sin(b) * 0.9 * k, cos(b), sin(b), 0.5 * k, 1.3 * k, 0.5 * k, 1.3 * k, randf_range(1.6, 2.6), 0.8, cos(b) * 0.5, sin(b) * 0.5, 0.1)
		if particles != null:
			particles.plunge(x, WL + 0.05, z, s)
		_push = Vector4(x, z, 2.0 + k, 1.0)

	func drip(x: float, y: float, z: float, amount: float = 1.0) -> void:
		if particles == null or amount <= 0.0:
			return
		_drip_carry += clampf(amount, 0.0, 1.0) * 70.0 * _dt
		var n := int(_drip_carry)
		if n > 0:
			_drip_carry -= n
			particles.drips(x, y - 0.25, z, mini(n, 6), 0.55)

	# ------------------------------------------------------------------ lily pads

	func _build_lilies() -> void:
		var rng := M.rng(57)
		# A pad: a flat ten-sided leaf with a wedge cut out, paler in the middle.
		var pad_v := PackedVector3Array()
		var pad_c := PackedColorArray()
		var rim_c := B.col(0x3f8a47)
		var mid_c := B.col(0x79bd5b)
		for i in 10:
			if i == 0:
				continue  # the notch
			var a0 := TAU * i / 10.0
			var a1 := TAU * (i + 1) / 10.0
			var p0 := Vector3(cos(a0), 0, sin(a0))
			var p1 := Vector3(cos(a1), 0, sin(a1))
			# (Up-facing: (b - a) x (c - a) must point up.)
			pad_v.append_array([Vector3(0, 0.012, 0), p1, p0])
			pad_c.append_array([mid_c, rim_c, rim_c])
		var pad := B.tris_to_mesh(pad_v, pad_c)
		# A flower: a ring of petals round a yellow heart.
		var gb := B.GeoBuilder.new(5)
		gb.jitter = 0.03
		for i in 7:
			var a := TAU * i / 7.0
			gb.cone(0.07, 0.2, 0xffffff, cos(a) * 0.075, 0.07, sin(a) * 0.075, 4, 0.75 * sin(a), 0, -0.75 * cos(a))
		for i in 5:
			var a := TAU * i / 5.0 + 0.3
			gb.cone(0.055, 0.19, 0xffffff, cos(a) * 0.03, 0.1, sin(a) * 0.03, 4, 0.3 * sin(a), 0, -0.3 * cos(a))
		gb.blob(0.045, 0xf2c744, 0, 0.1, 0)
		var flower := gb.build()

		var pads: Array = []  # [x, z, radius]
		var try_pad := func(x: float, z: float, r: float) -> bool:
			if _depth(x, z) < 0.12:
				return false
			for p: Array in pads:
				if M.hypot(p[0] - x, p[1] - z) < (p[2] + r) * 0.93:
					return false
			for rock: Dictionary in rocks:
				if M.hypot(rock.x - x, rock.z - z) < rock.r + r + 0.3:
					return false
			pads.append([x, z, r])
			return true
		# Rafts of them in the calm pool: thick along its edges, a few right out in the middle.
		for i in 420:
			if pads.size() >= 64:
				break
			var x := TerrainM.POOL_X + rng.rr(-17.0, 15.0)
			var w := TerrainM.river_half_width(x)
			var side := -1.0 if rng.f() < 0.5 else 1.0
			var off := w - 0.5 - absf(rng.rr(-1.0, 1.0) * rng.rr(0.0, 1.0)) * 6.2
			if TerrainM.river_calm(x) < rng.rr(0.25, 0.6):
				continue
			try_pad.call(x, _rz(x) + side * off, rng.rr(0.22, 0.42))
		# And small rafts in slack water against the banks, all along the river.
		for i in 60:
			var x := rng.rr(-150.0, 150.0)
			var side := -1.0 if rng.f() < 0.5 else 1.0
			if absf(x) < 7.0 or absf(x - Self_.FORD_X) < 10.0 or TerrainM.river_rapids(x) > 0.05:
				continue
			var w := TerrainM.river_half_width(x)
			for k in 2 + int(rng.f() * 4.0):
				try_pad.call(x + rng.rr(-1.6, 1.6), _rz(x) + side * (w - rng.rr(0.5, 1.9)), rng.rr(0.2, 0.36))
		var pad_mm := MultiMesh.new()
		pad_mm.transform_format = MultiMesh.TRANSFORM_3D
		pad_mm.use_colors = true
		pad_mm.mesh = pad
		pad_mm.instance_count = pads.size()
		var blooms: Array = []
		for i in pads.size():
			var p: Array = pads[i]
			var r: float = p[2]
			pad_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.f() * TAU) * Basis.from_scale(Vector3(r, 1, r)), Vector3(p[0], WL + 0.02, p[1])))
			var shade := rng.rr(0.8, 1.12)
			pad_mm.set_instance_color(i, Color(shade * rng.rr(0.92, 1.05), shade, shade * rng.rr(0.85, 1.0)))
			if r > 0.3 and rng.f() < 0.3:
				blooms.append([p[0], p[1], rng.rr(0.85, 1.25), rng.f() < 0.45])
		var flower_mm := MultiMesh.new()
		flower_mm.transform_format = MultiMesh.TRANSFORM_3D
		flower_mm.use_colors = true
		flower_mm.mesh = flower
		flower_mm.instance_count = blooms.size()
		for i in blooms.size():
			var b: Array = blooms[i]
			var s: float = b[2]
			flower_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.f() * TAU) * Basis.from_scale(Vector3(s, s, s)), Vector3(b[0], WL + 0.03, b[1])))
			flower_mm.set_instance_color(i, Color(1.0, 0.72, 0.84) if b[3] else Color(1, 1, 1))
		for mm: MultiMesh in [pad_mm, flower_mm]:
			var node := MultiMeshInstance3D.new()
			node.multimesh = mm
			node.material_override = _float_mat
			group.add_child(node)

	# ------------------------------------------------------------------ cattails

	func _build_cattails() -> void:
		var rng := M.rng(311)
		var meshes: Array = []
		for v in 3:
			var gb := B.GeoBuilder.new(40 + v)
			gb.jitter = 0.07
			# Long blades arching out of the clump...
			for i in 9 + v * 2:
				var a := rng.f() * TAU
				var r := rng.rr(0.03, 0.2)
				var h := rng.rr(0.7, 1.35)
				var lean := rng.rr(0.1, 0.42)
				gb.at(cos(a) * r, 0, sin(a) * r, -a, func():
					# (Two straight pieces: the lower one leaning a little, the upper one more.)
					var kx := -sin(lean * 0.5) * h * 0.55
					var ky := cos(lean * 0.5) * h * 0.55
					gb.box(0.055, h * 0.56, 0.012, 0x5d9440 if i % 2 else 0x79ab4c, kx * 0.5, ky * 0.5, 0, 0, 0, lean * 0.5)
					gb.box(0.04, h * 0.5, 0.012, 0x6ea447 if i % 2 else 0x8aba58, kx - sin(lean * 1.5) * h * 0.24, ky + cos(lean * 1.5) * h * 0.24, 0, 0, 0, lean * 1.5))
			# ...and stiff stalks carrying the brown heads.
			for i in 3 + v:
				var a := rng.f() * TAU
				var r := rng.rr(0.0, 0.13)
				var h := rng.rr(1.15, 1.75)
				var x := cos(a) * r
				var z := sin(a) * r
				var lx := rng.rr(-0.07, 0.07)
				var lz := rng.rr(-0.07, 0.07)
				gb.box(0.03, h, 0.03, 0x6b9a45, x - lz * h * 0.5, h / 2.0, z + lx * h * 0.5, lx, 0, lz)
				gb.cyl(0.042, 0.042, 0.26, 0x6a4526, x - lz * (h - 0.05), h - 0.05, z + lx * (h - 0.05), 6, lx, 0, lz)
				gb.box(0.014, 0.16, 0.014, 0x8a9a52, x - lz * (h + 0.14), h + 0.14, z + lx * (h + 0.14), lx, 0, lz)
			meshes.append(gb.build())
		var lists := [[], [], []]
		# Walk both banks; stands of cattails grow where the ground is right at the water's level.
		var x := -152.0
		while x < 152.0:
			x += rng.rr(0.5, 1.3)
			if absf(x) < 7.5 or absf(x - Self_.FORD_X) < 8.0:
				continue
			for side: float in [-1.0, 1.0]:
				var thick := M.noise2(x * 0.07 + side * 13.0, side * 5.0 + 3.0) + 0.3 * TerrainM.river_calm(x) - 0.2 * TerrainM.river_rapids(x)
				if thick < 0.56 or rng.f() < 0.3:
					continue
				# Find the water's edge on this side.
				var edge := TerrainM.river_half_width(x)
				var off := 4.0
				while off < 11.0:
					if terrain.height(x, _rz(x) + side * off) > WL:
						edge = off
						break
					off += 0.2
				var at := edge + rng.rr(-0.9, 0.35)
				var z := _rz(x) + side * at
				var y := terrain.height(x, z)
				if y < WL - 0.45 or y > WL + 0.3:
					continue
				var s := rng.rr(0.85, 1.35)
				var basis := Basis(Vector3.UP, rng.f() * TAU) * Basis.from_scale(Vector3(s, s * rng.rr(0.9, 1.15), s))
				lists[int(rng.f() * 2.99)].append(Transform3D(basis, Vector3(x, y - 0.05, z)))
		var mat := B.sway_mat(0.11, 1.0)
		for v in 3:
			var list: Array = lists[v]
			if list.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[v]
			mm.instance_count = list.size()
			for i in list.size():
				mm.set_instance_transform(i, list[i])
			var node := MultiMeshInstance3D.new()
			node.multimesh = mm
			node.material_override = mat
			group.add_child(node)

	# ------------------------------------------------------------------ leaves on the current

	func _build_leaves() -> void:
		var rng := M.rng(19)
		var v := PackedVector3Array([
			Vector3(0.11, 0, 0), Vector3(0, 0, 0.055), Vector3(-0.1, 0, 0),
			Vector3(0.11, 0, 0), Vector3(-0.1, 0, 0), Vector3(0, 0, -0.055),
		])
		var white := Color(1, 1, 1)
		var mesh := B.tris_to_mesh(B._orient(v, Vector3(0, -1, 0)), PackedColorArray([white, white, white, white, white, white]))
		_leaves_mm = MultiMesh.new()
		_leaves_mm.transform_format = MultiMesh.TRANSFORM_3D
		_leaves_mm.use_colors = true
		_leaves_mm.mesh = mesh
		_leaves_mm.instance_count = 18
		var cols := [0xe0b23c, 0xd9862b, 0x9ebf4e, 0xc9652a, 0xe8cf5a]
		for i in 18:
			var x := rng.rr(-75.0, 85.0)
			var c: Color = B.col(cols[i % cols.size()])
			_leaves.append({"x": x, "z": _rz(x) + rng.rr(-5.5, 5.5), "spin": rng.rr(-0.5, 0.5), "a": rng.f() * TAU, "s": rng.rr(0.8, 1.4)})
			_leaves_mm.set_instance_color(i, c)
		var node := MultiMeshInstance3D.new()
		node.multimesh = _leaves_mm
		node.material_override = _float_mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(node)

	func _update_leaves(dt: float) -> void:
		for i in _leaves.size():
			var l: Dictionary = _leaves[i]
			var x: float = l.x
			var z: float = l.z
			var flow := TerrainM.river_flow(x, z)
			if flow == Vector2.ZERO or x > 85.0:
				# Aground, or gone round the bend: another one comes down from upstream.
				x = -75.0 + randf_range(-4.0, 0.0)
				z = _rz(x) + randf_range(-5.5, 5.5)
			else:
				x += flow.x * dt
				# (A leaf drifts slowly back towards the quick water, so it does not strand at once.)
				z += flow.y * dt + (_rz(x) - z) * 0.01 * dt
			l.x = x
			l.z = z
			l.a += l.spin * dt * (0.4 + flow.length() * 0.5)
			var s: float = l.s
			_leaves_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, l.a) * Basis.from_scale(Vector3(s, s, s)), Vector3(x, WL + 0.022, z)))

	# ------------------------------------------------------------------ dragonflies

	func _build_flies() -> void:
		var rng := M.rng(88)
		var wing_l := PackedVector3Array([Vector3(0, 0, 0.035), Vector3(0, 0, -0.035), Vector3(0.17, 0, 0)])
		var wing_r := PackedVector3Array([Vector3(0, 0, 0.035), Vector3(0, 0, -0.035), Vector3(-0.17, 0, 0)])
		var wing_m := B.mat(0xe8f6ff, {"double": true, "emissive": 0x5a6a72})
		var homes := [[-31.0, -4.5], [-22.0, 5.0], [-27.0, 0.5], [-14.0, -5.5], [57.0, 5.2], [-52.0, -5.6]]
		var body_cols := [0x2fb6c9, 0x3f7fe0, 0xd8483a, 0x39b56a, 0x2fb6c9, 0xd8483a]
		for i in homes.size():
			var hx: float = homes[i][0]
			var home := Vector3(hx, WL + 0.55, _rz(hx) + homes[i][1])
			var obj := B.pivot()
			var body_m := B.mat(body_cols[i], {"emissive": B.shade(body_cols[i], 0.35)})
			var wl := B.shape("river|fly_l", wing_l, wing_m)
			var wr := B.shape("river|fly_r", wing_r, wing_m)
			var parts := [B.box(0.028, 0.028, 0.2, body_m, 0, 0, -0.04), B.box(0.05, 0.045, 0.06, body_m, 0, 0.005, 0.08), wl, wr]
			for part: MeshInstance3D in parts:
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wl.position = Vector3(0.012, 0.02, 0.04)
			wr.position = Vector3(-0.012, 0.02, 0.04)
			B.add(obj, parts)
			obj.position = home
			group.add_child(obj)
			_flies.append({"obj": obj, "wl": wl, "wr": wr, "home": home, "to": home, "t": rng.rr(0.0, 1.5), "ph": rng.f() * 10.0})

	func _update_flies(dt: float, time: float) -> void:
		for f: Dictionary in _flies:
			var obj: Node3D = f.obj
			f.t -= dt
			if f.t <= 0.0:
				# Hang a moment, then dart somewhere else nearby.
				f.t = randf_range(0.5, 2.2)
				var home: Vector3 = f.home
				f.to = home + Vector3(randf_range(-3.5, 3.5), randf_range(-0.25, 0.5), randf_range(-2.2, 2.2))
			var to: Vector3 = f.to
			var step := to - obj.position
			var d := step.length()
			if d > 0.05:
				obj.position += step * minf(1.0, dt * 6.5)
				obj.rotation.y = lerp_angle(obj.rotation.y, atan2(step.x, step.z), minf(1.0, dt * 12.0))
			obj.position.y += sin(time * 5.0 + f.ph) * 0.004
			var flap := sin(time * 75.0 + f.ph) * 0.5
			var wl: Node3D = f.wl
			var wr: Node3D = f.wr
			wl.rotation.z = flap + 0.1
			wr.rotation.z = -flap - 0.1

	# ------------------------------------------------------------------ the fish

	func _build_fish() -> void:
		var gb := B.GeoBuilder.new(3)
		gb.jitter = 0.03
		gb.blob(0.1, 0xc9d2cf, 0, 0, 0, 0, 0.55, 0.9, 2.0)
		gb.blob(0.085, 0xe9a64a, 0, -0.015, 0.02, 0, 0.5, 0.75, 1.6)
		gb.cone(0.085, 0.13, 0xb8c4c2, 0, 0, -0.24, 3, -PI / 2.0, 0, 0)
		gb.box(0.012, 0.07, 0.1, 0xb8c4c2, 0, 0.09, 0.0, 0.4)
		_fish = gb.mesh()
		_fish.rotation_order = EULER_ORDER_YXZ
		_fish.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fish.visible = false
		group.add_child(_fish)

	## A spot in open water somewhere in front of the camera (or near the pool, if there is no camera).
	func _somewhere(calm_only: bool) -> Vector3:
		var cx: float = TerrainM.POOL_X
		if group.is_inside_tree():
			var cam := group.get_viewport().get_camera_3d()
			if cam != null:
				var look := cam.global_position - cam.global_transform.basis.z * 14.0
				if absf(look.z - _rz(look.x)) < 60.0:
					cx = look.x
		for k in 12:
			var x := clampf(cx + randf_range(-22.0, 22.0), -150.0, 150.0)
			var z := _rz(x) + randf_range(-4.5, 4.5)
			if _depth(x, z) < 0.7 or absf(x) < 3.0:
				continue
			if calm_only and TerrainM.river_speed(x) > 2.4:
				continue
			return Vector3(x, WL, z)
		return Vector3.INF

	func _update_fish(dt: float) -> void:
		# A fish touching the surface from below: just a ring.
		_rise_t -= dt
		if _rise_t <= 0.0:
			_rise_t = randf_range(1.6, 4.5)
			var p := _somewhere(false)
			if p != Vector3.INF:
				ripple(p.x, p.z, randf_range(0.7, 1.3), 0.55)
		# And now and then one jumps clean out.
		if _fish_jump < 0.0:
			_fish_t -= dt
			if _fish_t <= 0.0:
				_fish_t = randf_range(5.0, 11.0)
				var p := _somewhere(true)
				if p != Vector3.INF:
					_fish_from = p
					var a := randf() * TAU
					_fish_dir = Vector2(cos(a), sin(a))
					_fish_jump = 0.0
					_fish.visible = true
					ripple(p.x, p.z, 1.3, 0.9)
					if particles != null:
						particles.spray(p.x, WL + 0.05, p.z, 5, _fish_dir.x * 0.4, _fish_dir.y * 0.4, 0.55)
			return
		_fish_jump += dt / 0.62
		var t := _fish_jump
		if t >= 1.0:
			_fish_jump = -1.0
			_fish.visible = false
			var x := _fish_from.x + _fish_dir.x * 0.9
			var z := _fish_from.z + _fish_dir.y * 0.9
			ripple(x, z, 1.6, 1.0)
			_foam(Self_.PATCH, x, z, 1.0, 0.0, 0.3, 0.7, 0.3, 0.7, 1.0, 0.8)
			if ear != Vector3.INF:
				Audio.plop(1.0 - Vector2(x - ear.x, z - ear.z).length() / 28.0)
			if particles != null:
				particles.spray(x, WL + 0.05, z, 7, _fish_dir.x * 0.3, _fish_dir.y * 0.3, 0.6)
			return
		_fish.position = Vector3(_fish_from.x + _fish_dir.x * 0.9 * t, WL - 0.08 + sin(t * PI) * 0.55, _fish_from.z + _fish_dir.y * 0.9 * t)
		# Nose up on the way out, nose down on the way in.
		_fish.rotation = Vector3(-cos(t * PI) * 1.1, atan2(_fish_dir.x, _fish_dir.y), 0)

	# ------------------------------------------------------------------ the rapids' spray

	func _build_mist() -> void:
		var n := 14
		var quad := QuadMesh.new()
		quad.size = Vector2(1, 1)
		_mist_mm = MultiMesh.new()
		_mist_mm.transform_format = MultiMesh.TRANSFORM_3D
		_mist_mm.use_colors = true
		_mist_mm.use_custom_data = true
		_mist_mm.mesh = quad
		_mist_mm.instance_count = n
		_mist_buf.resize(n * Self_.FX_STRIDE)
		_mist_buf.fill(0.0)
		_mist_age.resize(n)
		for i in n:
			_mist_age[i] = float(i) / n
			_mist_at.append(Vector3(0, -50, 0))
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/mist.gdshader")
		mat.set_shader_parameter("noise_tex", WaterM.noise_texture())
		mat.render_priority = 3
		_mist = MultiMeshInstance3D.new()
		_mist.multimesh = _mist_mm
		_mist.material_override = mat
		_mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var x0: float = TerrainM.RAPIDS[0]
		var x1: float = TerrainM.RAPIDS[1]
		_mist.custom_aabb = AABB(Vector3(x0 - 6.0, WL - 1.0, _rz(x0) - 14.0), Vector3(x1 - x0 + 12.0, 6.0, 34.0))
		group.add_child(_mist)

	func _update_mist(dt: float) -> void:
		if _mist_spots.is_empty() or not _mist.visible:
			return
		for i in _mist_age.size():
			var age := _mist_age[i] + dt / 4.2
			if age >= 1.0:
				age -= 1.0
				var spot: Vector3 = _mist_spots[randi() % _mist_spots.size()]
				_mist_at[i] = spot + Vector3(randf_range(-0.7, 0.9), randf_range(-0.1, 0.2), randf_range(-0.7, 0.7))
			_mist_age[i] = age
			var p: Vector3 = _mist_at[i]
			var flow := TerrainM.river_flow(p.x, p.z)
			p += Vector3(flow.x * 0.35, 0.22, flow.y * 0.35) * dt
			_mist_at[i] = p
			var s := 1.3 + age * 2.4
			var o := i * Self_.FX_STRIDE
			_mist_buf[o] = s
			_mist_buf[o + 3] = p.x
			_mist_buf[o + 5] = s
			_mist_buf[o + 7] = p.y
			_mist_buf[o + 10] = s
			_mist_buf[o + 11] = p.z
			_mist_buf[o + 12] = 1.0
			_mist_buf[o + 13] = 1.0
			_mist_buf[o + 14] = 1.0
			_mist_buf[o + 15] = 0.2
			_mist_buf[o + 16] = age
			_mist_buf[o + 17] = float(i) * 0.137
		_mist_mm.buffer = _mist_buf
		# White water spits where it hits the rocks.
		if particles != null and randf() < dt * 16.0:
			var spot: Vector3 = _mist_spots[randi() % _mist_spots.size()]
			var flow := TerrainM.river_flow(spot.x, spot.z).normalized()
			particles.spray(spot.x - flow.x * randf_range(0.6, 2.2), WL + 0.05, spot.z - flow.y * randf_range(0.6, 2.2) + randf_range(-0.5, 0.5), 2, flow.x * 0.5, flow.y * 0.5, 0.55)

	# ------------------------------------------------------------------ every frame

	func update(dt: float, time: float) -> void:
		if time == _last_time:
			return
		_last_time = time
		_time = time
		_dt = clampf(dt, 0.0, 0.1)
		_wade_fresh += _dt
		_fx_mat.set_shader_parameter("time", time)
		_float_mat.set_shader_parameter("time", time)
		# The push on the lily pads eases off once whoever it was has gone.
		_push.w = maxf(0.0, _push.w - _dt * 1.6)
		_float_mat.set_shader_parameter("pusher", _push)
		_update_fx(_dt)
		_update_leaves(_dt)
		_update_flies(_dt, time)
		_update_fish(_dt)
		_update_mist(_dt)
