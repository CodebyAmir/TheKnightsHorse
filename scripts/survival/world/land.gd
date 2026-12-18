# The land of the survival game: the shape of the ground, its regions, the rivers, the
# lake and the marsh, the dirt paths, and what the ground is made of. Every question the
# other modules ask about a point of the ground ("how high", "how wet", "which region")
# is answered here. Nothing in this file draws anything: scripts/survival/world/terrain.gd
# draws the ground from the maps made here, water.gd the water.
#
# Use as:  const LandM = preload("res://scripts/survival/world/land.gd")
#          var land = LandM.Land.new()      # about a second the first time, then cached
#
# The map is fixed (hand-placed regions, rivers and paths on fixed noise), so a player
# learns the way home; the game's seed only changes what grows where (nodes.gd).
#
#   x, z in metres, the world runs from -1024 to +1024 on both axes, HOME is at (0, 0).
#   Looking down with +Z at the top, +X is on the LEFT (the camera's view facing yaw 0).
#
#   Home Meadow      around (0, 0)          the homestead (flat, r 70 m), a stream to the east,
#                                           the Old Oak on its knoll at (-45, 110)
#   The Greenwood    the ring around it      oak, birch and pine
#   Mirefen Marsh    around (-470, -500)    pools, reeds, dead trees, clay, mist
#   Brokenback Hills around (470, 480)      terraced cliffs, boulders, ore, the ruined tower
#                                           at (560, 640), the waterfall on the river
#   The Deep Wood    around (-560, 560)     giant trees, vines, huge leaves, glowing fungi
#                    and (600, -560)
#   The river runs from the hills (north-east), round the north and west of home, into
#   the lake at (-250, -250) and out again into the marsh.
#
# The maps (one sample every CELL = 2 m, N x N samples; sample i sits at x = -1024 + 2 i):
#   heights      float, metres
#   water        float, height of the water's surface, NO_WATER where there is none
#   ground       4 bytes: dirt (paths, bare earth), mud (marsh), sand (banks, gravel), rock
#   tint         4 bytes: the grass colour of the region (sRGB), forest-floor litter
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")

const HALF := 1024.0
const CELL := 2.0
const N := 1025
const NO_WATER := -1000.0
## Bump when the land's shape changes, so the cache is made again.
const VERSION := 9
const CACHE := "user://land_v%d.bin"

const HOME := Vector2(0.0, 0.0)
## Radius of the flat homestead site (where the player may build).
const HOME_R := 70.0
const HOME_Y := 14.0
const MARSH_C := Vector2(-470.0, -500.0)
const HILLS_C := Vector2(470.0, 480.0)
const DEEP_A := Vector2(-560.0, 560.0)
const DEEP_B := Vector2(600.0, -560.0)
const LAKE_C := Vector2(-250.0, -250.0)
const LAKE_R := 82.0
const MARSH_LEVEL := 0.8
## Landmarks (see landmarks.gd).
const OLD_OAK := Vector2(-45.0, 110.0)
const TOWER := Vector2(560.0, 640.0)
const MOTHER_TREE := Vector2(-585.0, 600.0)
const STONES := Vector2(-560.0, -560.0)
const CHAPEL := Vector2(330.0, 760.0)
## Players are kept inside this square by a ring of colliders (and the mountains).
const EDGE := 985.0

const REGION_IDS := ["home", "forest", "marsh", "hills", "deepwood"]
const REGION_NAMES := ["Home Meadow", "The Greenwood", "Mirefen Marsh", "Brokenback Hills", "The Deep Wood"]
## How dangerous each region is at its gentlest (danger grows a little with distance).
const REGION_DANGER := [0.05, 0.3, 0.55, 0.6, 0.85]
const R_HOME := 0
const R_FOREST := 1
const R_MARSH := 2
const R_HILLS := 3
const R_DEEP := 4

## Rivers and streams: control points [x, z, height of the water] from the source
## downstream. The land is cut to suit them (a valley round each, then the channel).
## `w` is half the width of the water, `depth` how deep the channel is in mid-stream,
## `speed` m/s, `valley` how steeply the valley's sides rise (metres per metre).
## `into`: the water it ends in ("lake", "marsh", or the index of the river it joins;
## a stream's last stretch is levelled to meet it).
const RIVERS := [
	{"name": "river", "w": 7.5, "depth": 1.9, "speed": 1.7, "valley": 0.22, "into": "lake", "pts": [
		[430.0, 800.0, 70.0], [380.0, 720.0, 68.0], [330.0, 660.0, 66.0], [306.0, 628.0, 64.5], [296.0, 606.0, 48.0],
		[270.0, 560.0, 45.5], [240.0, 490.0, 40.0], [205.0, 410.0, 22.0], [170.0, 340.0, 16.0], [120.0, 285.0, 12.0],
		[45.0, 240.0, 10.0], [-35.0, 212.0, 9.5], [-105.0, 165.0, 9.0], [-165.0, 105.0, 8.6], [-210.0, 25.0, 8.2],
		[-232.0, -55.0, 7.8], [-243.0, -135.0, 7.4], [-247.0, -190.0, 7.0]]},
	{"name": "outflow", "w": 6.0, "depth": 1.5, "speed": 1.5, "valley": 0.25, "into": "marsh", "pts": [
		[-292.0, -300.0, 7.0], [-318.0, -340.0, 6.0], [-348.0, -378.0, 4.6], [-382.0, -414.0, 3.0], [-418.0, -446.0, 1.8],
		[-446.0, -470.0, 1.0], [-470.0, -492.0, 0.8]]},
	{"name": "home stream", "w": 2.6, "depth": 0.75, "speed": 1.1, "valley": 0.3, "into": 0, "pts": [
		[650.0, -470.0, 22.0], [560.0, -430.0, 20.5], [470.0, -380.0, 19.0], [380.0, -310.0, 17.5], [300.0, -235.0, 16.0],
		[228.0, -160.0, 14.8], [168.0, -95.0, 13.8], [112.0, -32.0, 12.9], [92.0, 30.0, 12.4], [84.0, 95.0, 11.6],
		[72.0, 160.0, 10.9], [62.0, 210.0, 10.4], [56.0, 246.0, 10.0]]},
	{"name": "wood stream", "w": 2.4, "depth": 0.7, "speed": 1.0, "valley": 0.3, "into": 0, "pts": [
		[-640.0, 470.0, 30.0], [-560.0, 440.0, 27.0], [-470.0, 395.0, 24.0], [-385.0, 325.0, 20.0], [-305.0, 255.0, 15.0],
		[-235.0, 190.0, 11.5], [-185.0, 142.0, 9.6], [-150.0, 128.0, 8.8]]},
	{"name": "hill stream", "w": 2.4, "depth": 0.7, "speed": 1.2, "valley": 0.3, "into": 0, "pts": [
		[760.0, 600.0, 62.0], [680.0, 560.0, 58.0], [600.0, 515.0, 54.0], [520.0, 470.0, 50.0], [430.0, 440.0, 44.0],
		[330.0, 425.0, 34.0], [250.0, 425.0, 26.0], [207.0, 416.0, 22.0]]},
]
const LAKE_LEVEL := 7.0

## Dirt paths from home to each region: control points [x, z].
const PATHS := [
	# To the hills and the ruined tower.
	[[18.0, 28.0], [40.0, 90.0], [88.0, 170.0], [140.0, 255.0], [180.0, 330.0], [240.0, 385.0], [330.0, 445.0], [420.0, 505.0], [495.0, 565.0], [545.0, 622.0]],
	# To the lake and the marsh.
	[[-20.0, -25.0], [-62.0, -80.0], [-118.0, -140.0], [-152.0, -210.0], [-172.0, -300.0], [-236.0, -372.0], [-318.0, -405.0], [-395.0, -440.0], [-455.0, -480.0], [-520.0, -540.0]],
	# To the deep wood in the north-west (past the Old Oak).
	[[-24.0, 20.0], [-48.0, 75.0], [-95.0, 125.0], [-160.0, 170.0], [-245.0, 245.0], [-330.0, 345.0], [-420.0, 430.0], [-500.0, 510.0], [-560.0, 575.0]],
	# To the deep wood in the south-east.
	[[25.0, -20.0], [75.0, -62.0], [150.0, -115.0], [245.0, -205.0], [330.0, -300.0], [420.0, -390.0], [500.0, -470.0], [575.0, -540.0]],
	# Up the river past the waterfall to the chapel ruin in the north of the hills.
	[[240.0, 385.0], [275.0, 470.0], [310.0, 550.0], [335.0, 610.0], [350.0, 680.0], [335.0, 745.0]],
]

const PATH_HALF := 1.7


static func _fnl(seed_: int, freq: float, oct: int, ftype: int = FastNoiseLite.FRACTAL_FBM, ntype: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_
	n.noise_type = ntype
	n.frequency = freq
	n.fractal_type = ftype
	n.fractal_octaves = oct
	n.fractal_lacunarity = 2.0
	n.fractal_gain = 0.5
	return n


static func _ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _catmull(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (2.0 * p1 + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


static func _smin(a: float, b: float, k: float) -> float:
	var h := maxf(k - absf(a - b), 0.0) / k
	return minf(a, b) - h * h * k * 0.25


## A line on the map (a river or a path), resampled into short straight pieces, with a
## bucket index so "which piece is nearest to this point" is quick. (Everything a query
## needs lives in this object's own arrays: many threads ask at once while the land is
## being built, and reaching into another object's arrays would make them queue.)
class Lines:
	const BUCKET := 32.0
	const NB := 64
	# One entry per sample point (pieces run from point i to i + 1 of the same line).
	var px := PackedFloat32Array()
	var pz := PackedFloat32Array()
	var ps := PackedFloat32Array()  # metres along its own line
	var line := PackedInt32Array()  # which line it belongs to
	var last := PackedByteArray()  # 1 on the last point of a line (no piece starts there)
	## Height per point (the water's for rivers, the graded track's for paths).
	var level := PackedFloat32Array()
	# Rivers only: the floor of the valley round the river (water + a bank), how far the
	# flat floor reaches, and how steeply the sides rise.
	var v_base := PackedFloat32Array()
	var v_flat := PackedFloat32Array()
	var v_k := PackedFloat32Array()
	var b_start := PackedInt32Array()
	var b_items := PackedInt32Array()
	var reach := 40.0

	## Catmull-Rom through the control points, a point every `step` metres. Control points
	## are [x, z] or [x, z, level] (the level then runs straight from one to the next).
	func add_line(pts: Array, step: float, index: int) -> void:
		var n := pts.size()
		var s := 0.0
		var first := px.size()
		var has_level: bool = (pts[0] as Array).size() > 2
		for i in n - 1:
			var p0: Array = pts[maxi(i - 1, 0)]
			var p1: Array = pts[i]
			var p2: Array = pts[i + 1]
			var p3: Array = pts[mini(i + 2, n - 1)]
			var seg := Vector2(p2[0] - p1[0], p2[1] - p1[1]).length()
			var k := maxi(2, int(ceil(seg / step)))
			for j in k:
				var t := float(j) / k
				var x := _cm(p0[0], p1[0], p2[0], p3[0], t)
				var z := _cm(p0[1], p1[1], p2[1], p3[1], t)
				if px.size() > first:
					s += Vector2(x - px[px.size() - 1], z - pz[pz.size() - 1]).length()
				px.append(x)
				pz.append(z)
				ps.append(s)
				line.append(index)
				last.append(0)
				level.append(lerpf(p1[2], p2[2], t) if has_level else 0.0)
		var lp: Array = pts[n - 1]
		s += Vector2(lp[0] - px[px.size() - 1], lp[1] - pz[pz.size() - 1]).length()
		px.append(lp[0])
		pz.append(lp[1])
		ps.append(s)
		line.append(index)
		last.append(1)
		level.append(lp[2] if has_level else 0.0)

	static func _cm(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
		var t2 := t * t
		var t3 := t2 * t
		return 0.5 * (2.0 * p1 + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

	func _bucket_range(i: int) -> Rect2i:
		var lo_x := clampi(int(floor((minf(px[i], px[i + 1]) - reach + 1024.0) / BUCKET)), 0, NB - 1)
		var hi_x := clampi(int(floor((maxf(px[i], px[i + 1]) + reach + 1024.0) / BUCKET)), 0, NB - 1)
		var lo_z := clampi(int(floor((minf(pz[i], pz[i + 1]) - reach + 1024.0) / BUCKET)), 0, NB - 1)
		var hi_z := clampi(int(floor((maxf(pz[i], pz[i + 1]) + reach + 1024.0) / BUCKET)), 0, NB - 1)
		return Rect2i(lo_x, lo_z, hi_x - lo_x + 1, hi_z - lo_z + 1)

	## Put every piece into the buckets it can reach (`reach` metres round it).
	func index(reach_: float) -> void:
		reach = reach_
		var counts := PackedInt32Array()
		counts.resize(NB * NB + 1)
		counts.fill(0)
		for i in px.size() - 1:
			if last[i] == 1:
				continue
			var r := _bucket_range(i)
			for bz in range(r.position.y, r.end.y):
				for bx in range(r.position.x, r.end.x):
					counts[bz * NB + bx] += 1
		b_start.resize(NB * NB + 1)
		var acc := 0
		for b in NB * NB:
			b_start[b] = acc
			acc += counts[b]
		b_start[NB * NB] = acc
		b_items.resize(acc)
		var cur := b_start.duplicate()
		for i in px.size() - 1:
			if last[i] == 1:
				continue
			var r := _bucket_range(i)
			for bz in range(r.position.y, r.end.y):
				for bx in range(r.position.x, r.end.x):
					var b := bz * NB + bx
					b_items[cur[b]] = i
					cur[b] += 1

	## Nearest piece to (x, z) within reach: Vector3(distance, piece index, 0..1 along it),
	## or distance INF.
	func nearest(x: float, z: float) -> Vector3:
		var bx := int(floor((x + 1024.0) / BUCKET))
		var bz := int(floor((z + 1024.0) / BUCKET))
		if bx < 0 or bz < 0 or bx >= NB or bz >= NB:
			return Vector3(INF, -1.0, 0.0)
		var b := bz * NB + bx
		var best := INF
		var bi := -1
		var bt := 0.0
		for k in range(b_start[b], b_start[b + 1]):
			var i := b_items[k]
			var ax := px[i]
			var az := pz[i]
			var ex := px[i + 1] - ax
			var ez := pz[i + 1] - az
			var l2 := ex * ex + ez * ez
			var t := 0.0
			if l2 > 1e-6:
				t = clampf(((x - ax) * ex + (z - az) * ez) / l2, 0.0, 1.0)
			var dx := x - (ax + ex * t)
			var dz := z - (az + ez * t)
			var d2 := dx * dx + dz * dz
			if d2 < best:
				best = d2
				bi = i
				bt = t
		if bi < 0:
			return Vector3(INF, -1.0, 0.0)
		return Vector3(sqrt(best), bi, bt)

	## The lowest valley floor any river cuts at (x, z) (INF if none reaches): each river
	## lies in a trough, flat across its floor, its sides rising v_k metres per metre.
	func valley(x: float, z: float) -> float:
		var bx := int(floor((x + 1024.0) / BUCKET))
		var bz := int(floor((z + 1024.0) / BUCKET))
		if bx < 0 or bz < 0 or bx >= NB or bz >= NB:
			return INF
		var b := bz * NB + bx
		var best := INF
		for k in range(b_start[b], b_start[b + 1]):
			var i := b_items[k]
			var ax := px[i]
			var az := pz[i]
			var ex := px[i + 1] - ax
			var ez := pz[i + 1] - az
			var l2 := ex * ex + ez * ez
			var t := 0.0
			if l2 > 1e-6:
				t = clampf(((x - ax) * ex + (z - az) * ez) / l2, 0.0, 1.0)
			var dx := x - (ax + ex * t)
			var dz := z - (az + ez * t)
			var d := sqrt(dx * dx + dz * dz)
			var v := lerpf(v_base[i], v_base[i + 1], t) + maxf(0.0, d - lerpf(v_flat[i], v_flat[i + 1], t)) * v_k[i]
			if v < best:
				best = v
		return best


## Rows of the maps made by one worker thread.
class Band:
	var z0 := 0
	var z1 := 0
	var h := PackedFloat32Array()
	var water := PackedFloat32Array()
	var ground := PackedByteArray()
	var tint := PackedByteArray()


class Land:
	const Self_ = preload("res://scripts/survival/world/land.gd")

	var heights := PackedFloat32Array()
	var water := PackedFloat32Array()
	var ground := PackedByteArray()
	var tint := PackedByteArray()
	# The same maps as images, for the shaders (made on first use).
	var _height_img: Image
	var _ground_img: Image
	var _tint_img: Image
	var _map_img: Image

	var rivers := Lines.new()
	var paths := Lines.new()
	# Per river point: water level, half width, channel depth, speed, how much of a ford,
	# how much rapids. (Copies kept here so the builders read their own arrays.)
	var r_level := PackedFloat32Array()
	var r_w := PackedFloat32Array()
	var r_depth := PackedFloat32Array()
	var r_speed := PackedFloat32Array()
	var r_ford := PackedFloat32Array()
	var r_rapids := PackedFloat32Array()
	var p_level := PackedFloat32Array()
	var lake_level := LAKE_LEVEL
	var tower_y := 60.0
	var chapel_y := 40.0
	# False while the landmark heights are being measured (so they do not measure themselves).
	var _marks := false
	## The steepest drop of the river (the waterfall): {x, z, top, bottom, dx, dz, w}.
	var waterfall := {}
	## How long the build took, in milliseconds (0 when it came from the cache).
	var build_ms := 0

	var n_warp := Self_._fnl(11, 1.0 / 520.0, 2)
	var n_macro := Self_._fnl(23, 1.0 / 650.0, 3)
	var n_detail := Self_._fnl(37, 1.0 / 130.0, 4)
	var n_fine := Self_._fnl(41, 1.0 / 26.0, 2)
	var n_ridge := Self_._fnl(53, 1.0 / 330.0, 4, FastNoiseLite.FRACTAL_RIDGED)
	var n_patch := Self_._fnl(67, 1.0 / 70.0, 3)
	var n_patch2 := Self_._fnl(71, 1.0 / 34.0, 2)
	var n_shore := Self_._fnl(83, 1.0 / 60.0, 2)

	func _init(only_lines := false) -> void:
		var t0 := Time.get_ticks_msec()
		_lines()
		if only_lines:
			return
		if not _load_cache():
			_build()
			_save_cache()
			build_ms = Time.get_ticks_msec() - t0
		_find_waterfall()

	# ================================================================== regions

	## How much a point belongs to the home meadow, marsh, hills and deep wood:
	## Vector4(home, marsh, hills, deep). The Greenwood has the rest (forest_of()). The
	## borders wander (domain warp), so they do not look drawn with a compass.
	func _rw(x: float, z: float) -> Vector4:
		var wx := x + n_warp.get_noise_2d(x, z) * 110.0
		var wz := z + n_warp.get_noise_2d(x + 731.0, z - 377.0) * 110.0
		var home := 1.0 - Self_._ss(150.0, 235.0, sqrt(wx * wx + wz * wz))
		var dx := wx - MARSH_C.x
		var dz := wz - MARSH_C.y
		var marsh := 1.0 - Self_._ss(240.0, 370.0, sqrt(dx * dx + dz * dz))
		dx = wx - HILLS_C.x
		dz = wz - HILLS_C.y
		var hills := 1.0 - Self_._ss(270.0, 400.0, sqrt(dx * dx + dz * dz))
		dx = wx - DEEP_A.x
		dz = wz - DEEP_A.y
		var deep := 1.0 - Self_._ss(250.0, 380.0, sqrt(dx * dx + dz * dz))
		dx = wx - DEEP_B.x
		dz = wz - DEEP_B.y
		deep = maxf(deep, 1.0 - Self_._ss(230.0, 360.0, sqrt(dx * dx + dz * dz)))
		var rest := 1.0 - home
		marsh *= rest
		hills *= rest
		deep *= rest
		var sum := home + marsh + hills + deep
		if sum > 1.0:
			return Vector4(home, marsh, hills, deep) / sum
		return Vector4(home, marsh, hills, deep)

	static func forest_of(w: Vector4) -> float:
		return maxf(0.0, 1.0 - w.x - w.y - w.z - w.w)

	## How much a point belongs to each region: [home, forest, marsh, hills, deepwood],
	## adding up to 1.
	func region_weights(x: float, z: float) -> PackedFloat32Array:
		var w := _rw(x, z)
		return PackedFloat32Array([w.x, maxf(0.0, 1.0 - w.x - w.y - w.z - w.w), w.y, w.z, w.w])

	## Index into REGION_IDS of the region this point is in.
	func region_index(x: float, z: float) -> int:
		var w := region_weights(x, z)
		var best := 0
		for i in range(1, 5):
			if w[i] > w[best]:
				best = i
		return best

	# ================================================================== the shape of the land

	## The land before the lake, the paths and the river channels are cut into it (but
	## with the valleys the rivers run in).
	func natural(x: float, z: float) -> float:
		return _natural(x, z, _rw(x, z))

	func _natural(x: float, z: float, w: Vector4) -> float:
		var macro := n_macro.get_noise_2d(x, z)
		var det := n_detail.get_noise_2d(x, z)
		var fine := n_fine.get_noise_2d(x, z)
		var forest := maxf(0.0, 1.0 - w.x - w.y - w.z - w.w)
		var h := 0.0
		# Home meadow: a gentle bowl of low rises.
		h += w.x * (HOME_Y + macro * 4.0 + det * 3.0)
		# Greenwood: rolling.
		h += forest * (17.0 + macro * 10.0 + det * 7.0 + fine * 0.5)
		# Marsh: low and flat, hummocks and hollows round the water table.
		if w.y > 0.001:
			var hum := n_patch.get_noise_2d(x, z)
			h += w.y * (MARSH_LEVEL + 0.25 + det * 0.55 + fine * 0.35 + maxf(0.0, hum) * 1.3)
		# Hills: ridges cut into terraces, so there are cliffs to climb round.
		if w.z > 0.001:
			var r := clampf(n_ridge.get_noise_2d(x, z) * 0.5 + 0.5, 0.0, 1.0)
			var raw := 30.0 + r * r * 95.0 + det * 12.0 + macro * 8.0
			var step := 12.0
			var tt := raw / step
			var f := tt - floorf(tt)
			var terr := (floorf(tt) + Self_._ss(0.55, 0.9, f)) * step
			h += w.z * lerpf(raw, terr, 0.9 * Self_._ss(0.2, 0.6, w.z))
		# Deep wood: big slow swells.
		h += w.w * (25.0 + macro * 12.0 + det * 11.0 + fine * 0.8)
		# Mountains round the edge of the world.
		var e := maxf(absf(x), absf(z))
		if e > 800.0:
			e += n_warp.get_noise_2d(x * 3.0, z * 3.0) * 40.0
			if e > 860.0:
				var ridge := clampf(n_ridge.get_noise_2d(x * 2.0, z * 2.0) * 0.5 + 0.5, 0.0, 1.0)
				h += Self_._ss(860.0, 1010.0, e) * (60.0 + ridge * 90.0)
		# The valleys the rivers run in.
		var v := rivers.valley(x, z)
		if v < h + 8.0:
			h = Self_._smin(h, v, 8.0)
		# The homestead site is flat.
		var dh := sqrt(x * x + z * z)
		if dh < 160.0:
			h = lerpf(HOME_Y + det * 0.35, h, Self_._ss(HOME_R + 6.0, 160.0, dh))
		# The Old Oak's knoll.
		var dx := x - OLD_OAK.x
		var dz := z - OLD_OAK.y
		var d := sqrt(dx * dx + dz * dz)
		if d < 34.0:
			h += 3.2 * (1.0 - Self_._ss(5.0, 34.0, d))
		if not _marks:
			return h
		# A flat top for the ruined tower.
		dx = x - TOWER.x
		dz = z - TOWER.y
		d = sqrt(dx * dx + dz * dz)
		if d < 40.0:
			h = lerpf(tower_y, h, Self_._ss(14.0, 40.0, d))
		# A dry hummock for the standing stones.
		dx = x - STONES.x
		dz = z - STONES.y
		d = sqrt(dx * dx + dz * dz)
		if d < 40.0:
			h = lerpf(MARSH_LEVEL + 1.6, h, Self_._ss(16.0, 40.0, d))
		# A level floor for the chapel ruin.
		dx = x - CHAPEL.x
		dz = z - CHAPEL.y
		d = sqrt(dx * dx + dz * dz)
		if d < 36.0:
			h = lerpf(chapel_y, h, Self_._ss(16.0, 36.0, d))
		return h

	## How far out of the lake a point is: under 1 in it (the shore wanders).
	func _lake_q(x: float, z: float) -> float:
		var dx := x - LAKE_C.x
		var dz := z - LAKE_C.y
		var d2 := dx * dx + dz * dz
		if d2 > 40000.0:
			return 9.0
		var r := LAKE_R * (1.0 + 0.2 * n_shore.get_noise_2d(x, z))
		return sqrt(d2) / r

	## The land with the lake dug and the paths levelled (but no river channels yet).
	func _graded(x: float, z: float, w: Vector4) -> float:
		var h := _natural(x, z, w)
		var q := _lake_q(x, z)
		if q < 1.7:
			var shore := lake_level + 0.5
			h = lerpf(shore, h, Self_._ss(1.05, 1.7, q))
			h = minf(h, lake_level + 0.5 - 4.6 * (1.0 - Self_._ss(0.2, 1.0, q)))
		var pn := paths.nearest(x, z)
		if pn.x < 10.0:
			var i := int(pn.y)
			var g := lerpf(p_level[i], p_level[i + 1], pn.z)
			h = lerpf(g, h, Self_._ss(PATH_HALF + 0.6, 10.0, pn.x))
		return h

	# ================================================================== rivers and paths

	func _lines() -> void:
		for i in RIVERS.size():
			rivers.add_line(RIVERS[i].pts, 8.0, i)
		for i in PATHS.size():
			paths.add_line(PATHS[i], 2.0, i)
		paths.index(12.0)
		var n := rivers.px.size()
		r_w.resize(n)
		r_depth.resize(n)
		r_speed.resize(n)
		r_ford.resize(n)
		r_rapids.resize(n)
		rivers.v_base.resize(n)
		rivers.v_flat.resize(n)
		rivers.v_k.resize(n)
		for ri in RIVERS.size():
			var spec: Dictionary = RIVERS[ri]
			var lo := rivers.line.find(ri)
			var hi := rivers.line.rfind(ri)
			var into = spec.into
			if into is int:
				# Streams meet the river they run into level with it.
				var ex := rivers.px[hi]
				var ez := rivers.pz[hi]
				var best := INF
				var meet := 0.0
				for j in n:
					if rivers.line[j] != into:
						continue
					var d := Vector2(rivers.px[j] - ex, rivers.pz[j] - ez).length()
					if d < best:
						best = d
						meet = rivers.level[j]
				var drop := rivers.level[hi] - meet
				for i in range(lo, hi + 1):
					rivers.level[i] -= drop * Self_._ss(rivers.ps[hi] - 120.0, rivers.ps[hi], rivers.ps[i])
			elif into is String and into == "lake":
				rivers.level[hi] = lake_level
			for i in range(lo + 1, hi + 1):
				rivers.level[i] = minf(rivers.level[i], rivers.level[i - 1])
			for i in range(lo, hi + 1):
				var t := rivers.ps[i] / maxf(rivers.ps[hi], 1.0)
				# Springs start narrow; everything widens a little downstream.
				r_w[i] = spec.w * lerpf(0.55, 1.08, M.sstep(0.0, 0.3, t))
				r_depth[i] = spec.depth
				r_speed[i] = spec.speed
				rivers.v_base[i] = rivers.level[i] + 0.9
				rivers.v_flat[i] = r_w[i] + 6.0
				rivers.v_k[i] = spec.valley
				# Fords: shallow where a path crosses.
				r_ford[i] = 1.0 - Self_._ss(4.0, 18.0, paths.nearest(rivers.px[i], rivers.pz[i]).x)
			for i in range(lo, hi + 1):
				var a := maxi(lo, i - 1)
				var b := mini(hi, i + 2)
				var fall := rivers.level[a] - rivers.level[b]
				var run := maxf(rivers.ps[b] - rivers.ps[a], 1.0)
				r_rapids[i] = Self_._ss(0.012, 0.06, fall / run)
		r_level = rivers.level.duplicate()
		rivers.index(110.0)
		_landmarks()
		# Heights along the paths: the land, smoothed along the way (a graded track).
		var raw := PackedFloat32Array()
		raw.resize(paths.px.size())
		for i in paths.px.size():
			raw[i] = natural(paths.px[i], paths.pz[i])
			var q := _lake_q(paths.px[i], paths.pz[i])
			if q < 1.7:
				raw[i] = lerpf(lake_level + 0.5, raw[i], Self_._ss(1.05, 1.7, q))
		paths.level.resize(raw.size())
		for i in raw.size():
			var sum := 0.0
			var cnt := 0.0
			for k in range(-8, 9):
				var j := i + k
				if j < 0 or j >= raw.size() or paths.line[j] != paths.line[i]:
					continue
				sum += raw[j]
				cnt += 1.0
			paths.level[i] = sum / cnt
		p_level = paths.level.duplicate()

	func _landmarks() -> void:
		var best := -INF
		for k in 12:
			var a := TAU * k / 12.0
			best = maxf(best, natural(TOWER.x + sin(a) * 10.0, TOWER.y + cos(a) * 10.0))
		tower_y = maxf(natural(TOWER.x, TOWER.y), best) + 1.0
		chapel_y = natural(CHAPEL.x, CHAPEL.y)
		_marks = true

	func _find_waterfall() -> void:
		var best := 0.0
		for i in rivers.px.size() - 2:
			if rivers.line[i] != 0 or rivers.line[i + 2] != 0:
				continue
			var drop := r_level[i] - r_level[i + 2]
			if drop > best:
				best = drop
				var dx := rivers.px[i + 2] - rivers.px[i]
				var dz := rivers.pz[i + 2] - rivers.pz[i]
				var l := maxf(sqrt(dx * dx + dz * dz), 0.01)
				waterfall = {"x": (rivers.px[i] + rivers.px[i + 2]) * 0.5, "z": (rivers.pz[i] + rivers.pz[i + 2]) * 0.5,
					"top": r_level[i], "bottom": r_level[i + 2], "dx": dx / l, "dz": dz / l, "w": r_w[i], "i": i}

	# ================================================================== building the maps

	func _build() -> void:
		var bands: Array = []
		var rows_per := 16
		var z := 0
		while z < N:
			var b := Band.new()
			b.z0 = z
			b.z1 = mini(N, z + rows_per)
			bands.append(b)
			z = b.z1
		var task := WorkerThreadPool.add_group_task(_build_band.bind(bands), bands.size(), -1, true, "land")
		WorkerThreadPool.wait_for_group_task_completion(task)
		heights.resize(N * N)
		water.resize(N * N)
		ground.resize(N * N * 4)
		tint.resize(N * N * 4)
		for b: Band in bands:
			var o := b.z0 * N
			var o4 := o * 4
			for i in b.h.size():
				heights[o + i] = b.h[i]
				water[o + i] = b.water[i]
			for i in b.ground.size():
				ground[o4 + i] = b.ground[i]
				tint[o4 + i] = b.tint[i]

	func _build_band(index: int, bands: Array) -> void:
		var b: Band = bands[index]
		var rows := b.z1 - b.z0
		var bh := PackedFloat32Array()
		var bw := PackedFloat32Array()
		var bg := PackedByteArray()
		var bt := PackedByteArray()
		bh.resize(rows * N)
		bw.resize(rows * N)
		bg.resize(rows * N * 4)
		bt.resize(rows * N * 4)
		# Grass colours of the regions (linear light): two shades each that come and go.
		var g_home := Color(0.56, 0.75, 0.29).srgb_to_linear()
		var g_home2 := Color(0.72, 0.77, 0.33).srgb_to_linear()
		var g_forest := Color(0.37, 0.60, 0.24).srgb_to_linear()
		var g_forest2 := Color(0.45, 0.62, 0.22).srgb_to_linear()
		var g_marsh := Color(0.55, 0.58, 0.28).srgb_to_linear()
		var g_marsh2 := Color(0.47, 0.47, 0.25).srgb_to_linear()
		var g_hills := Color(0.63, 0.66, 0.33).srgb_to_linear()
		var g_hills2 := Color(0.74, 0.65, 0.36).srgb_to_linear()
		var g_deep := Color(0.25, 0.47, 0.27).srgb_to_linear()
		var g_deep2 := Color(0.23, 0.43, 0.31).srgb_to_linear()
		var g_wet := Color(0.30, 0.55, 0.20).srgb_to_linear()
		for iz in rows:
			var gz := b.z0 + iz
			var z := -HALF + gz * CELL
			for ix in N:
				var x := -HALF + ix * CELL
				var w := _rw(x, z)
				var forest := maxf(0.0, 1.0 - w.x - w.y - w.z - w.w)
				var h := _graded(x, z, w)
				var wl := NO_WATER
				var dirt := 0.0
				var mud := 0.0
				var sand := 0.0
				var rock := 0.0
				var pn := paths.nearest(x, z)
				var p1 := n_patch.get_noise_2d(x, z)
				var p2 := n_patch2.get_noise_2d(x, z)
				# Rivers: lower the land round them to their banks, then dig the channel.
				var rn := rivers.nearest(x, z)
				if rn.x < 50.0:
					var i := int(rn.y)
					var t := rn.z
					var lvl := lerpf(r_level[i], r_level[i + 1], t)
					var hw := lerpf(r_w[i], r_w[i + 1], t)
					var depth := lerpf(r_depth[i], r_depth[i + 1], t)
					var ford := lerpf(r_ford[i], r_ford[i + 1], t)
					depth = lerpf(depth, 0.42, ford)
					var d := rn.x
					var bank := lvl + 0.55 + 0.12 * p2
					h = minf(h, lerpf(bank, h, Self_._ss(hw + 2.0, hw + 12.0 + 10.0 * (1.0 - ford), d)))
					var bed := lvl - depth * (1.0 - Self_._ss(hw * 0.35, hw * 1.12, d)) + 0.5 * Self_._ss(hw * 0.7, hw * 1.25, d)
					h = minf(h, bed + 0.05 * p1)
					if d < hw + 4.0:
						wl = lvl
					# Sand and pebbles on the banks, wet earth a little further up.
					sand = maxf(sand, (1.0 - Self_._ss(lvl + 0.25, lvl + 1.0 + 0.4 * p2, h)) * (1.0 - Self_._ss(hw + 3.0, hw + 9.0, d)))
					mud = maxf(mud, 0.35 * (1.0 - Self_._ss(hw + 1.0, hw + 6.0 + 3.0 * p1, d)))
				# The lake.
				var q := _lake_q(x, z)
				if q < 1.35:
					wl = lake_level
					sand = maxf(sand, 1.0 - Self_._ss(lake_level + 0.3, lake_level + 1.4 + 0.5 * p2, h))
				# The marsh's water table.
				if w.y > 0.12 and wl == NO_WATER:
					wl = MARSH_LEVEL
					mud = maxf(mud, (1.0 - Self_._ss(MARSH_LEVEL + 0.05, MARSH_LEVEL + 0.9 + 0.4 * p1, h)) * Self_._ss(0.12, 0.4, w.y))
				if wl > NO_WATER and h > wl + 2.5:
					wl = NO_WATER
				# Paths.
				dirt = maxf(dirt, 1.0 - Self_._ss(PATH_HALF - 0.3, PATH_HALF + 1.3, pn.x + p2 * 0.8))
				# Bare earth and gravel here and there.
				dirt = maxf(dirt, Self_._ss(0.45, 0.7, p1) * (forest * 0.35 + w.z * 0.4 + w.w * 0.25))
				mud = maxf(mud, w.y * Self_._ss(0.1, 0.55, p1) * 0.75)
				sand = maxf(sand, w.z * Self_._ss(0.35, 0.65, p2) * 0.55)
				rock = maxf(rock, w.z * Self_._ss(0.25, 0.55, -p1 + p2 * 0.4) * 0.8)
				var edge := maxf(absf(x), absf(z))
				if edge > 850.0:
					rock = maxf(rock, Self_._ss(900.0, 960.0, edge + p1 * 30.0))
				# The homestead site: no bare patches, just grass.
				var dh := sqrt(x * x + z * z)
				if dh < HOME_R + 20.0:
					var site := 1.0 - Self_._ss(HOME_R - 10.0, HOME_R + 20.0, dh)
					dirt *= 1.0 - site * (1.0 - Self_._ss(PATH_HALF, PATH_HALF + 1.0, pn.x))
				# The grass colour of the region.
				var mixv := Self_._ss(-0.35, 0.45, p1)
				var c := g_home.lerp(g_home2, mixv) * w.x
				c += g_forest.lerp(g_forest2, mixv) * forest
				c += g_marsh.lerp(g_marsh2, mixv) * w.y
				c += g_hills.lerp(g_hills2, mixv) * w.z
				c += g_deep.lerp(g_deep2, mixv) * w.w
				# Lusher by the water.
				if wl > NO_WATER:
					c = c.lerp(g_wet, 0.25 * (1.0 - Self_._ss(wl + 0.5, wl + 3.0, h)))
				var litter := clampf((forest * 0.55 + w.w * 0.8 + w.z * 0.12) * (0.65 + 0.5 * p2), 0.0, 1.0)
				litter *= 1.0 - dirt * 0.6
				c = c.linear_to_srgb()
				var o := iz * N + ix
				bh[o] = h
				bw[o] = wl
				var o4 := o * 4
				bg[o4] = int(clampf(dirt, 0.0, 1.0) * 255.0)
				bg[o4 + 1] = int(clampf(mud, 0.0, 1.0) * 255.0)
				bg[o4 + 2] = int(clampf(sand, 0.0, 1.0) * 255.0)
				bg[o4 + 3] = int(clampf(rock, 0.0, 1.0) * 255.0)
				bt[o4] = int(clampf(c.r, 0.0, 1.0) * 255.0)
				bt[o4 + 1] = int(clampf(c.g, 0.0, 1.0) * 255.0)
				bt[o4 + 2] = int(clampf(c.b, 0.0, 1.0) * 255.0)
				bt[o4 + 3] = int(litter * 255.0)
		b.h = bh
		b.water = bw
		b.ground = bg
		b.tint = bt

	# ================================================================== cache

	func _load_cache() -> bool:
		var path := CACHE % VERSION
		if not FileAccess.file_exists(path):
			return false
		var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			return false
		if f.get_32() != N:
			return false
		var hb := f.get_buffer(N * N * 4)
		var wb := f.get_buffer(N * N * 4)
		ground = f.get_buffer(N * N * 4)
		tint = f.get_buffer(N * N * 4)
		f.close()
		if hb.size() != N * N * 4 or tint.size() != N * N * 4:
			return false
		heights = hb.to_float32_array()
		water = wb.to_float32_array()
		return true

	func _save_cache() -> void:
		var f := FileAccess.open_compressed(CACHE % VERSION, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			return
		f.store_32(N)
		f.store_buffer(heights.to_byte_array())
		f.store_buffer(water.to_byte_array())
		f.store_buffer(ground)
		f.store_buffer(tint)
		f.close()
		# Older versions of the land are no use any more.
		for v in VERSION:
			if FileAccess.file_exists(CACHE % v):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(CACHE % v))

	# ================================================================== questions

	## Height of the ground (metres).
	func height(x: float, z: float) -> float:
		var gx := (x + HALF) / CELL
		var gz := (z + HALF) / CELL
		var ix := int(floor(gx))
		var iz := int(floor(gz))
		var fx := gx - ix
		var fz := gz - iz
		var x0 := clampi(ix, 0, N - 1)
		var x1 := clampi(ix + 1, 0, N - 1)
		var r0 := clampi(iz, 0, N - 1) * N
		var r1 := clampi(iz + 1, 0, N - 1) * N
		return lerpf(lerpf(heights[r0 + x0], heights[r0 + x1], fx), lerpf(heights[r1 + x0], heights[r1 + x1], fx), fz)

	func normal(x: float, z: float) -> Vector3:
		var e := 1.0
		return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()

	## Forward slope along a heading (positive = uphill), and sideways tilt: {pitch, roll}.
	## (The same as the old game's Terrain.slope.)
	func slope(x: float, z: float, yaw: float) -> Dictionary:
		var fx := sin(yaw)
		var fz := cos(yaw)
		var e := 0.9
		var pitch := (height(x + fx * e, z + fz * e) - height(x - fx * e, z - fz * e)) / (2.0 * e)
		var roll := (height(x + fz * e, z - fx * e) - height(x - fz * e, z + fx * e)) / (2.0 * e)
		return {"pitch": pitch, "roll": roll}

	func _texel(x: float, z: float) -> int:
		var ix := clampi(int(round((x + HALF) / CELL)), 0, N - 1)
		var iz := clampi(int(round((z + HALF) / CELL)), 0, N - 1)
		return iz * N + ix

	## Height of the water's surface here, or -INF on dry land.
	func water_level(x: float, z: float) -> float:
		var wl := water[_texel(x, z)]
		if wl <= NO_WATER + 1.0:
			return -INF
		if height(x, z) >= wl:
			return -INF
		return wl

	func water_depth(x: float, z: float) -> float:
		var wl := water[_texel(x, z)]
		if wl <= NO_WATER + 1.0:
			return 0.0
		return maxf(0.0, wl - height(x, z))

	## Which way and how fast the water runs here (m/s, as x, z). Zero in still water.
	func water_flow(x: float, z: float) -> Vector2:
		var rn := rivers.nearest(x, z)
		if rn.x > 14.0:
			return Vector2.ZERO
		var i := int(rn.y)
		var hw := lerpf(r_w[i], r_w[i + 1], rn.z)
		var q := rn.x / hw
		if q >= 1.0 or water_depth(x, z) <= 0.0:
			return Vector2.ZERO
		var dir := Vector2(rivers.px[i + 1] - rivers.px[i], rivers.pz[i + 1] - rivers.pz[i]).normalized()
		var sp := lerpf(r_speed[i], r_speed[i + 1], rn.z) * (1.0 + r_rapids[i] * 0.9) * lerpf(1.0, 0.5, r_ford[i])
		return dir * sp * (0.25 + 0.75 * (1.0 - q * q))

	## The ground's make-up here: Color(dirt, mud, sand, rock), each 0..1.
	func ground_at(x: float, z: float) -> Color:
		var o := _texel(x, z) * 4
		return Color(ground[o] / 255.0, ground[o + 1] / 255.0, ground[o + 2] / 255.0, ground[o + 3] / 255.0)

	## Forest-floor litter here, 0..1.
	func litter_at(x: float, z: float) -> float:
		return tint[_texel(x, z) * 4 + 3] / 255.0

	## Distance to the nearest path (INF beyond 12 m).
	func path_distance(x: float, z: float) -> float:
		return paths.nearest(x, z).x

	## Distance to the middle of the nearest river or stream (INF beyond about 110 m),
	## and its half width: Vector2(distance, half width).
	func river_near(x: float, z: float) -> Vector2:
		var rn := rivers.nearest(x, z)
		if rn.y < 0.0:
			return Vector2(INF, 0.0)
		return Vector2(rn.x, lerpf(r_w[int(rn.y)], r_w[int(rn.y) + 1], rn.z))

	## grass | dirt | mud | sand | stone | leaves | water
	func surface(x: float, z: float) -> String:
		if water_depth(x, z) > 0.06:
			return "water"
		var g := ground_at(x, z)
		var n := normal(x, z)
		if g.a > 0.55 or n.y < 0.72:
			return "stone"
		if g.g > 0.5:
			return "mud"
		if g.b > 0.5:
			return "sand"
		if g.r > 0.5:
			return "dirt"
		if litter_at(x, z) > 0.62:
			return "leaves"
		return "grass"

	# ================================================================== images for the GPU

	func height_image() -> Image:
		if _height_img == null:
			_height_img = Image.create_from_data(N, N, false, Image.FORMAT_RF, heights.to_byte_array())
		return _height_img

	func ground_image() -> Image:
		if _ground_img == null:
			_ground_img = Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, ground)
			_ground_img.generate_mipmaps()
		return _ground_img

	func tint_image() -> Image:
		if _tint_img == null:
			_tint_img = Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, tint)
			_tint_img.generate_mipmaps()
		return _tint_img

	## A painted overview of the whole land, `size` pixels square. Pixel (0, 0) is the
	## corner at x = -1024, z = -1024; +X runs right and +Z down (the map screen's way:
	## pixel = (world + 1024) / 2048 * size). See World.map_uv().
	func map_image(size: int = 512) -> Image:
		if _map_img != null and _map_img.get_width() == size:
			return _map_img
		var img := Image.create(size, size, false, Image.FORMAT_RGB8)
		var paper := Color(0.93, 0.87, 0.72)
		var ink := Color(0.33, 0.25, 0.16)
		# Lit from the top left of the picture.
		var sun := Vector3(-0.6, 0.65, -0.45).normalized()
		var step := 2048.0 / size
		var tstep := maxi(1, int(round(step / CELL)))
		for py in size:
			var z := -HALF + (py + 0.5) * step
			var iz := clampi(int(round((z + HALF) / CELL)), tstep, N - 1 - tstep)
			for px in size:
				var x := -HALF + (px + 0.5) * step
				var ix := clampi(int(round((x + HALF) / CELL)), tstep, N - 1 - tstep)
				var t := iz * N + ix
				var h := heights[t]
				var o := t * 4
				var c := Color(tint[o] / 255.0, tint[o + 1] / 255.0, tint[o + 2] / 255.0)
				c = c.lerp(c * 0.62, tint[o + 3] / 255.0 * 0.8)
				c = c.lerp(Color(0.66, 0.5, 0.33), ground[o] / 255.0 * 0.9)
				c = c.lerp(Color(0.38, 0.34, 0.22), ground[o + 1] / 255.0 * 0.7)
				c = c.lerp(Color(0.86, 0.79, 0.6), ground[o + 2] / 255.0 * 0.7)
				var n := Vector3(heights[t + tstep] - heights[t - tstep], 2.0 * tstep * CELL, heights[t + tstep * N] - heights[t - tstep * N]).normalized()
				n.x = -n.x
				n.z = -n.z
				c = c.lerp(Color(0.6, 0.58, 0.54), maxf(ground[o + 3] / 255.0, M.sstep(0.85, 0.65, n.y)) * 0.8)
				c = c * clampf(0.55 + 0.6 * n.dot(sun), 0.35, 1.2)
				# A faint contour every 10 m.
				if fposmod(h, 10.0) < 0.6 and n.y > 0.6:
					c = c.lerp(ink, 0.12)
				var wl := water[t]
				if wl > NO_WATER + 1.0 and h < wl:
					c = Color(0.48, 0.72, 0.8).lerp(Color(0.2, 0.42, 0.62), clampf((wl - h) / 3.0, 0.0, 1.0))
				img.set_pixel(px, py, c.lerp(paper, 0.18))
		_map_img = img
		return img
