# The land: rolling hills, a dirt road that runs "mostly downhill", and a river.
# Use as:  const TerrainM = preload("res://scripts/world/terrain.gd")
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const WaterM = preload("res://scripts/gfx/water.gd")

const BOUNDS := {"min_x": -180.0, "max_x": 180.0, "min_z": -80.0, "max_z": 580.0}
const CELL := 2.0
# The same numbers as BOUNDS, for the hot loops (a Dictionary read is slow).
const MIN_X := -180.0
const MAX_X := 180.0
const MIN_Z := -80.0
const MAX_Z := 580.0

## The road, as hand-placed points (x, z). The level runs along +Z.
const ROAD := [
	[0.0, -30.0], [0.0, -8.0], [0.0, 20.0], [2.0, 45.0], [-4.0, 75.0], [4.0, 105.0], [14.0, 135.0], [12.0, 165.0], [4.0, 195.0],
	[-2.0, 225.0], [0.0, 260.0], [0.0, 300.0], [0.0, 335.0], [-8.0, 365.0], [-4.0, 395.0], [6.0, 425.0], [10.0, 455.0], [10.0, 490.0], [10.0, 525.0], [10.0, 560.0],
]

const WATER_LEVEL := 0.85
const RIVER_BANK_Y := 1.5
## The ford: a shallow, safe crossing downstream of the bridge.
const FORD_X := 46.0
const WINDMILL := {"x": 40.0, "z": 150.0}
const VILLAGE := {"x": 10.0, "z": 505.0}
const WINDMILL_X := 40.0
const WINDMILL_Z := 150.0
const VILLAGE_X := 10.0
const VILLAGE_Z := 505.0

## Flat clearings for buildings: [x, z, radius].
const FLATS := [
	[0.0, 4.0, 30.0], [-24.0, 78.0, 22.0], [-24.0, 158.0, 20.0], [-2.0, 388.0, 18.0], [10.0, 505.0, 44.0], [4.0, 215.0, 12.0],
]


static func river_z(x: float) -> float:
	return 300.0 + 9.0 * sin(x * 0.035) + 4.0 * sin(x * 0.011 + 1.0)


# ---------------------------------------------------------------- the river's current
# The water runs towards +X: past the calm pool (x = -26), under the bridge (x = 0),
# down a stretch of rapids (x = 13..31) and out over the ford (x = 46).
# The water shader draws exactly this (see Terrain._build_water).

## Where the white water is: [first x, last x].
const RAPIDS := [13.0, 31.0]
## The middle of the calm pool.
const POOL_X := -26.0
## Speed of an ordinary stretch in mid-stream, in metres per second.
const FLOW_REF := 2.0


## How much this stretch is rapids (0..1).
static func river_rapids(x: float) -> float:
	return M.sstep(RAPIDS[0] - 4.0, RAPIDS[0] + 2.0, x) * (1.0 - M.sstep(RAPIDS[1] - 2.0, RAPIDS[1] + 5.0, x))


## How much this stretch is the calm pool (0..1).
static func river_calm(x: float) -> float:
	return exp(-((x - POOL_X) / 13.0) * ((x - POOL_X) / 13.0))


## How much this stretch is the ford (0..1): the same bump the riverbed is raised by.
static func river_ford(x: float) -> float:
	return exp(-((x - FORD_X) / 7.0) * ((x - FORD_X) / 7.0))


## Speed of the water in mid-stream at this x, in metres per second:
## 2 on an ordinary stretch, about 0.55 in the pool, 3.3 in the rapids, 0.9 over the ford.
static func river_speed(x: float) -> float:
	var u := lerpf(FLOW_REF, 0.55, river_calm(x))
	u = lerpf(u, 3.3, river_rapids(x))
	return lerpf(u, 0.9, river_ford(x))


## Half the width of the water at this x: how far from river_z(x) the bank cuts the surface
## (about 7.7 m; 6.3 m at the ford). Worked out from the shape the channel is carved to.
static func river_half_width(x: float) -> float:
	var amp := lerpf(3.0, 1.2, river_ford(x))
	var s := clampf(1.0 - (RIVER_BANK_Y - WATER_LEVEL) / amp, 0.0, 1.0)
	# Undo the smoothstep that shapes the bank.
	var t := 0.5 - sin(asin(1.0 - 2.0 * s) / 3.0)
	return 3.5 + 6.0 * t


## The direction the river runs at this x, as a unit vector (x, z).
static func river_dir(x: float) -> Vector2:
	return Vector2(1.0, 9.0 * 0.035 * cos(x * 0.035) + 4.0 * 0.011 * cos(x * 0.011 + 1.0)).normalized()


## Velocity of the water at a point, in metres per second, as (x, z). Zero outside the
## water. Fastest in mid-stream, a quarter of that at the banks.
static func river_flow(x: float, z: float) -> Vector2:
	var w := river_half_width(x)
	var q := absf(z - river_z(x)) / w
	if q >= 1.0 or x < MIN_X or x > MAX_X:
		return Vector2.ZERO
	return river_dir(x) * (river_speed(x) * (0.25 + 0.75 * (1.0 - q * q)))


static func _catmull(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (2.0 * p1 + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


class Terrain:
	const Self_ = preload("res://scripts/world/terrain.gd")

	var nx: int = int(round((MAX_X - MIN_X) / CELL)) + 1
	var nz: int = int(round((MAX_Z - MIN_Z) / CELL)) + 1
	# Grids are 32-bit floats, exactly like the original's Float32Arrays.
	var _heights := PackedFloat32Array()
	var _path_d := PackedFloat32Array()
	var _path_s_grid := PackedFloat32Array()
	## Road samples: Dictionaries {x, z, dx, dz, s}.
	var path: Array = []
	var path_length := 0.0
	var mesh: MeshInstance3D
	var water: MeshInstance3D
	var _water_mat: ShaderMaterial
	# The road samples again as plain number arrays, for speed.
	var _px := PackedFloat64Array()
	var _pz := PackedFloat64Array()
	var _ps := PackedFloat64Array()
	# FLATS as one flat list of numbers (x, z, radius, x, z, radius...).
	var _flats := PackedFloat64Array()

	func _init() -> void:
		# Sample the road densely so "how far am I from the road" is cheap to answer.
		var s := 0.0
		for i in range(1, ROAD.size() - 2):
			var p0: Array = ROAD[i - 1]
			var p1: Array = ROAD[i]
			var p2: Array = ROAD[i + 1]
			var p3: Array = ROAD[i + 2]
			var seg_len := M.hypot(p2[0] - p1[0], p2[1] - p1[1])
			var steps := maxi(2, int(round(seg_len / 1.5)))
			for k in steps:
				var t := float(k) / steps
				var x := Self_._catmull(p0[0], p1[0], p2[0], p3[0], t)
				var z := Self_._catmull(p0[1], p1[1], p2[1], p3[1], t)
				if not path.is_empty():
					var prev: Dictionary = path[path.size() - 1]
					s += M.hypot(x - prev.x, z - prev.z)
				path.append({"x": x, "z": z, "dx": 0.0, "dz": 1.0, "s": s})
		var np := path.size()
		for i in np:
			var a: Dictionary = path[maxi(0, i - 1)]
			var b: Dictionary = path[mini(np - 1, i + 1)]
			var l := M.hypot(b.x - a.x, b.z - a.z)
			if l == 0.0:
				l = 1.0
			path[i].dx = (b.x - a.x) / l
			path[i].dz = (b.z - a.z) / l
		path_length = s
		_px.resize(np)
		_pz.resize(np)
		_ps.resize(np)
		for i in np:
			_px[i] = path[i].x
			_pz[i] = path[i].z
			_ps[i] = path[i].s

		for f: Array in FLATS:
			_flats.append_array(f)

		var n := nx * nz
		_heights.resize(n)
		_path_d.resize(n)
		_path_s_grid.resize(n)
		# Nearest road sample for every grid point. The original simply tries every
		# sample for every point, which is far too slow in GDScript, so the engine's
		# AStar2D does the search (it only knows 32-bit floats) and the answer is
		# then checked with exact numbers: whenever the runner-up is nearly as close,
		# that point falls back to the plain loop. The result is the same as the
		# original's, sample for sample.
		var finder := AStar2D.new()
		finder.reserve_space(np)
		for i in np:
			finder.add_point(i, Vector2(_px[i], _pz[i]))
		for iz in nz:
			var z := MIN_Z + iz * CELL
			for ix in nx:
				var x := MIN_X + ix * CELL
				var q := Vector2(x, z)
				var j := finder.get_closest_point(q)
				finder.set_point_disabled(j, true)
				var k := finder.get_closest_point(q)
				finder.set_point_disabled(j, false)
				var best := (_px[j] - x) * (_px[j] - x) + (_pz[j] - z) * (_pz[j] - z)
				var bi := j
				var d_k := (_px[k] - x) * (_px[k] - x) + (_pz[k] - z) * (_pz[k] - z)
				if sqrt(d_k) - sqrt(best) < 0.002:
					bi = _nearest_path(x, z)
					best = (_px[bi] - x) * (_px[bi] - x) + (_pz[bi] - z) * (_pz[bi] - z)
				var dist := sqrt(best)
				var i := iz * nx + ix
				_path_d[i] = dist
				_path_s_grid[i] = _ps[bi]
				_heights[i] = _raw_height(x, z, dist, _ps[bi])
		mesh = _build_mesh()
		water = _build_water()

	## Brute-force nearest road sample (its index). Only used while building.
	func _nearest_path(x: float, z: float) -> int:
		var best := INF
		var bi := 0
		for i in _px.size():
			var d := (_px[i] - x) * (_px[i] - x) + (_pz[i] - z) * (_pz[i] - z)
			if d < best:
				best = d
				bi = i
		return bi

	# M.noise2 and M.fbm again, written out in one piece each: the same numbers,
	# but several times faster, and building the land calls them half a million times.
	func _noise2(x: float, y: float) -> float:
		var ix := int(floor(x))
		var iy := int(floor(y))
		var fx := x - ix
		var fy := y - iy
		var ux := fx * fx * (3.0 - 2.0 * fx)
		var uy := fy * fy * (3.0 - 2.0 * fy)
		var b0 := ix * 374761393 + iy * 668265263
		var h := b0 & 0xFFFFFFFF
		h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
		var a := float(h ^ (h >> 16)) / 4294967296.0
		h = (b0 + 374761393) & 0xFFFFFFFF
		h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
		var b := float(h ^ (h >> 16)) / 4294967296.0
		h = (b0 + 668265263) & 0xFFFFFFFF
		h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
		var c := float(h ^ (h >> 16)) / 4294967296.0
		h = (b0 + 1043026656) & 0xFFFFFFFF
		h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
		var d := float(h ^ (h >> 16)) / 4294967296.0
		return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)

	func _fbm(x: float, y: float, octaves: int) -> float:
		var amp := 0.5
		var sum := 0.0
		var norm := 0.0
		for o in octaves:
			var ix := int(floor(x))
			var iy := int(floor(y))
			var fx := x - ix
			var fy := y - iy
			var ux := fx * fx * (3.0 - 2.0 * fx)
			var uy := fy * fy * (3.0 - 2.0 * fy)
			var b0 := ix * 374761393 + iy * 668265263
			var h := b0 & 0xFFFFFFFF
			h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
			var a := float(h ^ (h >> 16)) / 4294967296.0
			h = (b0 + 374761393) & 0xFFFFFFFF
			h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
			var b := float(h ^ (h >> 16)) / 4294967296.0
			h = (b0 + 668265263) & 0xFFFFFFFF
			h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
			var c := float(h ^ (h >> 16)) / 4294967296.0
			h = (b0 + 1043026656) & 0xFFFFFFFF
			h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
			var d := float(h ^ (h >> 16)) / 4294967296.0
			sum += (lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy) * 2.0 - 1.0) * amp
			norm += amp
			amp *= 0.5
			x = x * 2.03 + 17.1
			y = y * 2.03 - 9.7
		return sum / norm

	## Road height along its length: starts high, sinks to the river, climbs a little to the village.
	func road_elevation(s: float) -> float:
		return 8.0 - 6.5 * M.sstep(20.0, 290.0, s) + 2.6 * M.sstep(345.0, 500.0, s)

	func _raw_height(x: float, z: float, d: float, s: float) -> float:
		# (Smoothsteps are written out here: t = clamp01((v - a) / (b - a)), then t*t*(3 - 2t).)
		var t := clampf((s - 20.0) / (290.0 - 20.0), 0.0, 1.0)
		var base := 8.0 - 6.5 * (t * t * (3.0 - 2.0 * t))
		t = clampf((s - 345.0) / (500.0 - 345.0), 0.0, 1.0)
		base += 2.6 * (t * t * (3.0 - 2.0 * t))
		var hills := _fbm(x * 0.011, z * 0.011, 4) * 0.5 + 0.5
		t = clampf((d - 7.0) / (75.0 - 7.0), 0.0, 1.0)
		var h := base + (t * t * (3.0 - 2.0 * t)) * (hills * 21.0 - 3.0)
		t = clampf((d - 1.5) / (6.0 - 1.5), 0.0, 1.0)
		h += _fbm(x * 0.06 + 40.0, z * 0.06, 2) * 0.4 * (t * t * (3.0 - 2.0 * t))
		h += maxf(0.0, d - 95.0) * 0.36

		var fi := 0
		while fi < _flats.size():
			var fr := _flats[fi + 2]
			var ddx := x - _flats[fi]
			var ddz := z - _flats[fi + 1]
			var fd := sqrt(ddx * ddx + ddz * ddz)
			if fd < fr:
				h = lerpf(base, h, M.sstep(fr * 0.6, fr, fd))
			fi += 3

		# The windmill's hill.
		var wd := sqrt((x - WINDMILL_X) * (x - WINDMILL_X) + (z - WINDMILL_Z) * (z - WINDMILL_Z))
		t = clampf((wd - 5.0) / (23.0 - 5.0), 0.0, 1.0)
		h += 5.2 * (1.0 - t * t * (3.0 - 2.0 * t))

		# The river: level the banks, then carve the channel.
		var rd := absf(z - (300.0 + 9.0 * sin(x * 0.035) + 4.0 * sin(x * 0.011 + 1.0)))
		if rd < 36.0:
			var bank := RIVER_BANK_Y + _fbm(x * 0.08, z * 0.08, 2) * 0.18
			h = lerpf(bank, h, M.sstep(13.0, 36.0, rd))
			var ford := exp(-(((x - FORD_X) / 7.0) * ((x - FORD_X) / 7.0)))
			var amp := lerpf(3.0, 1.2, ford)
			h -= amp * (1.0 - M.sstep(3.5, 9.5, rd))
		return h

	func _idx(ix: int, iz: int) -> int:
		return clampi(iz, 0, nz - 1) * nx + clampi(ix, 0, nx - 1)

	func _sample(grid: PackedFloat32Array, x: float, z: float) -> float:
		var gx := (x - MIN_X) / CELL
		var gz := (z - MIN_Z) / CELL
		var ix := int(floor(gx))
		var iz := int(floor(gz))
		var fx := gx - ix
		var fz := gz - iz
		var x0 := clampi(ix, 0, nx - 1)
		var x1 := clampi(ix + 1, 0, nx - 1)
		var r0 := clampi(iz, 0, nz - 1) * nx
		var r1 := clampi(iz + 1, 0, nz - 1) * nx
		var a := grid[r0 + x0]
		var b := grid[r0 + x1]
		var c := grid[r1 + x0]
		var d := grid[r1 + x1]
		return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)

	## Ground height at any point.
	func height(x: float, z: float) -> float:
		# Same as _sample(_heights, x, z), written out because everything calls this all the time.
		var gx := (x - MIN_X) / CELL
		var gz := (z - MIN_Z) / CELL
		var ix := int(floor(gx))
		var iz := int(floor(gz))
		var fx := gx - ix
		var x0 := clampi(ix, 0, nx - 1)
		var x1 := clampi(ix + 1, 0, nx - 1)
		var r0 := clampi(iz, 0, nz - 1) * nx
		var r1 := clampi(iz + 1, 0, nz - 1) * nx
		return lerpf(lerpf(_heights[r0 + x0], _heights[r0 + x1], fx), lerpf(_heights[r1 + x0], _heights[r1 + x1], fx), gz - iz)

	## Distance from the road.
	func road_distance(x: float, z: float) -> float:
		return _sample(_path_d, x, z)

	## How far along the road the nearest point is (metres from the start).
	func road_progress(x: float, z: float) -> float:
		return _sample(_path_s_grid, x, z)

	## Position and direction of the road at a given distance along it: {x, z, dx, dz, s}.
	func road_at(s: float) -> Dictionary:
		var lo := 0
		var hi := _ps.size() - 1
		while hi - lo > 1:
			var mid := (lo + hi) >> 1
			if _ps[mid] < s:
				lo = mid
			else:
				hi = mid
		var a: Dictionary = path[lo]
		var b: Dictionary = path[hi]
		var t := clampf((s - a.s) / maxf(1e-4, b.s - a.s), 0.0, 1.0)
		return {"x": lerpf(a.x, b.x, t), "z": lerpf(a.z, b.z, t), "dx": lerpf(a.dx, b.dx, t), "dz": lerpf(a.dz, b.dz, t), "s": s}

	## Forward slope along a heading (positive = uphill), and sideways tilt: {pitch, roll}.
	func slope(x: float, z: float, yaw: float) -> Dictionary:
		var fx := sin(yaw)
		var fz := cos(yaw)
		var e := 0.9
		var pitch := (height(x + fx * e, z + fz * e) - height(x - fx * e, z - fz * e)) / (2.0 * e)
		var roll := (height(x + fz * e, z - fx * e) - height(x - fz * e, z + fx * e)) / (2.0 * e)
		return {"pitch": pitch, "roll": roll}

	func water_depth(x: float, z: float) -> float:
		return maxf(0.0, WATER_LEVEL - height(x, z))

	## What the ground is made of here: "water" | "stone" | "dirt" | "grass".
	func surface(x: float, z: float) -> String:
		if height(x, z) < WATER_LEVEL - 0.04:
			return "water"
		if M.hypot(x - VILLAGE_X, z - VILLAGE_Z) < 26.0:
			return "stone"
		if road_distance(x, z) < 2.6:
			return "dirt"
		return "grass"

	func _build_mesh() -> MeshInstance3D:
		var n := nx * nz
		var pos := PackedVector3Array()
		var col := PackedColorArray()
		pos.resize(n)
		col.resize(n)
		# The original mixes its colours in linear light, so do the same and turn
		# the result back into sRGB for the vertex colours at the end.
		var grass_a := B.col(0x86b854).srgb_to_linear()
		var grass_b := B.col(0x6ba345).srgb_to_linear()
		var grass_dry := B.col(0xa8bd5c).srgb_to_linear()
		var dirt := B.col(0xc9a573).srgb_to_linear()
		var dirt_dark := B.col(0xb08d5d).srgb_to_linear()
		var sand := B.col(0xdcc894).srgb_to_linear()
		var bed := B.col(0x8f8460).srgb_to_linear()
		var rock := B.col(0x9c9a8c).srgb_to_linear()
		var stone := B.col(0xbdb5a4).srgb_to_linear()
		var far := B.col(0x6f9d5c).srgb_to_linear()

		for iz in nz:
			var z := MIN_Z + iz * CELL
			var row := iz * nx
			var row_up := mini(iz + 1, nz - 1) * nx
			var row_dn := maxi(iz - 1, 0) * nx
			for ix in nx:
				var i := row + ix
				var x := MIN_X + ix * CELL
				var h := _heights[i]
				pos[i] = Vector3(x, h, z)

				var n1 := _noise2(x * 0.09, z * 0.09)
				var n2 := _noise2(x * 0.02 + 9.0, z * 0.02 + 3.0)
				var c := grass_a.lerp(grass_b, n1)
				c = c.lerp(grass_dry, M.sstep(0.62, 0.9, n2) * 0.7)
				var d := _path_d[i]
				c = c.lerp(far, M.sstep(60.0, 130.0, d) * 0.6)

				# Rocky where it is steep.
				var hx := _heights[row + mini(ix + 1, nx - 1)] - _heights[row + maxi(ix - 1, 0)]
				var hz := _heights[row_up + ix] - _heights[row_dn + ix]
				var steep := sqrt(hx * hx + hz * hz) / (2.0 * CELL)
				c = c.lerp(rock, M.sstep(0.55, 0.95, steep))

				# The road.
				var edge := 1.7 + n1 * 0.9
				var on_road := 1.0 - M.sstep(edge, edge + 1.6, d)
				if on_road > 0.0:
					c = c.lerp(dirt_dark if n1 > 0.55 else dirt, on_road)

				# Village square is cobbled.
				var vd := M.hypot(x - VILLAGE_X, z - VILLAGE_Z)
				if vd < 30.0:
					c = c.lerp(stone, (1.0 - M.sstep(20.0, 28.0, vd)) * (0.75 + n1 * 0.25))

				# Sand on the banks, darker bed under the water.
				c = c.lerp(sand, 1.0 - M.sstep(WATER_LEVEL + 0.1, WATER_LEVEL + 0.75, h))
				c = c.lerp(bed, 1.0 - M.sstep(WATER_LEVEL - 1.0, WATER_LEVEL - 0.2, h))

				col[i] = c.linear_to_srgb()

		# Flat-shaded: every triangle gets its own three corners and its own normal
		# (the colours still blend from corner to corner, as in the original).
		var total := (nx - 1) * (nz - 1) * 6
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var cols := PackedColorArray()
		verts.resize(total)
		normals.resize(total)
		cols.resize(total)
		var k := 0
		for iz in nz - 1:
			for ix in nx - 1:
				var a := iz * nx + ix
				var b := a + 1
				var cc := a + nx
				var dd := cc + 1
				var pa := pos[a]
				var pb := pos[b]
				var pc := pos[cc]
				var pd := pos[dd]
				var n1: Vector3
				var n2: Vector3
				# Alternate the diagonal so the facets do not all lean the same way.
				# (Corners are written clockwise seen from above: Godot's front face.)
				if (ix + iz) % 2 == 0:
					n1 = (pc - pa).cross(pb - pa).normalized()
					n2 = (pc - pb).cross(pd - pb).normalized()
					verts[k] = pa
					verts[k + 1] = pb
					verts[k + 2] = pc
					verts[k + 3] = pb
					verts[k + 4] = pd
					verts[k + 5] = pc
					cols[k] = col[a]
					cols[k + 1] = col[b]
					cols[k + 2] = col[cc]
					cols[k + 3] = col[b]
					cols[k + 4] = col[dd]
					cols[k + 5] = col[cc]
				else:
					n1 = (pc - pa).cross(pd - pa).normalized()
					n2 = (pd - pa).cross(pb - pa).normalized()
					verts[k] = pa
					verts[k + 1] = pd
					verts[k + 2] = pc
					verts[k + 3] = pa
					verts[k + 4] = pb
					verts[k + 5] = pd
					cols[k] = col[a]
					cols[k + 1] = col[dd]
					cols[k + 2] = col[cc]
					cols[k + 3] = col[a]
					cols[k + 4] = col[b]
					cols[k + 5] = col[dd]
				normals[k] = n1
				normals[k + 1] = n1
				normals[k + 2] = n1
				normals[k + 3] = n2
				normals[k + 4] = n2
				normals[k + 5] = n2
				k += 6
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = cols
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.rotation_order = EULER_ORDER_XYZ
		mi.mesh = am
		# The scenery material, but fully rough like the original's ground.
		var m: StandardMaterial3D = B.scenery_mat().duplicate()
		m.roughness = 1.0
		mi.material_override = m
		# The ground only receives shadows.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mi

	func _build_water() -> MeshInstance3D:
		var along := 120
		var across := 5
		var half := 15.0
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var uv2s := PackedVector2Array()
		var cols := PackedColorArray()
		var index := PackedInt32Array()
		# What the shader needs to know about the current (see shaders/water_core.gdshaderinc):
		# `phi` counts metres along the river, stretched where the water is slow and squeezed
		# where it is fast, so a pattern sliding steadily along phi moves at river_speed(x).
		var phi := 0.0
		var step := (MAX_X - MIN_X) / along
		for i in along + 1:
			var x := lerpf(MIN_X, MAX_X, float(i) / along)
			if i > 0:
				# (Finer steps than the mesh, so quick changes of speed are not skipped over.)
				for k in 6:
					var xm := x - step + (k + 0.5) * step / 6.0
					var d := Self_.river_dir(xm)
					phi += (step / 6.0) / d.x * FLOW_REF / Self_.river_speed(xm)
			var speed := Self_.river_speed(x)
			var width := Self_.river_half_width(x)
			var mask := Color(Self_.river_rapids(x), Self_.river_calm(x), Self_.river_ford(x), 1.0)
			for j in across + 1:
				var off := lerpf(-half, half, float(j) / across)
				verts.append(Vector3(x, WATER_LEVEL, Self_.river_z(x) + off))
				normals.append(Vector3.UP)
				uvs.append(Vector2(phi, off))
				uv2s.append(Vector2(speed, width))
				cols.append(mask)
		for i in along:
			for j in across:
				var a := i * (across + 1) + j
				var b := a + 1
				var c := a + across + 1
				var d := c + 1
				# (a, b, c) and (b, d, c) in the original; clockwise for Godot.
				index.append_array([a, c, b, b, c, d])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = index
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		# Colour, foam, current, mirror: all the shader's work (shaders/water.gdshader).
		_water_mat = WaterM.surface_material(WATER_LEVEL)
		var mi := MeshInstance3D.new()
		mi.rotation_order = EULER_ORDER_XYZ
		mi.mesh = am
		mi.material_override = _water_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 0.5
		return mi

	## Moves the water (the shader does the rest).
	func update(time: float) -> void:
		_water_mat.set_shader_parameter("time", time)
