# What grows where: every tree, rock, bush and plant of the open world (the resource
# nodes the squire gathers from) and the scenery that is only there to be looked at
# (ferns, flowers, reeds, big leaves, boulders). Nothing here draws anything:
# nature.gd draws what this places.
#
# Use as:  const NodesM = preload("res://scripts/survival/world/nodes.gd")
#          var nodes = NodesM.Nodes.new(land, seed)
#          nodes.chunk(ci, cj)          # the Chunk at those indices, placed on first ask
#          nodes.node(id)               # {} when there is no such node
#
# The land is cut into CHUNK x CHUNK metre squares, 32 x 32 of them. A chunk is placed
# the first time anybody asks about it (drawing it, a swing landing in it, a save that
# names one of its nodes) and is then kept. Placing is the same every time for the same
# seed, so a node's id names its chunk and its place in it, and a save only has to keep
# the nodes that were changed.
#
# A node is a Dictionary:
#   id      int, (chunk key) * 4096 + index + 1
#   kind    tree_oak | tree_birch | tree_pine | tree_dead | tree_giant | fruit_tree |
#           bush_berry | plant_fiber | herb | mushroom | sticks | rock_stone | rock_flint |
#           rock_iron | rock_coal | clay
#   x, y, z where it stands (y is the ground under it)
#   r       how far out from x, z it is solid (the trunk, the rock): reach is counted from here
#   region  the region id it grew in
#   state   "full" | "felled" | "stump" | "gone"
#   hp      1 (the gatherer keeps the real count)
#   yaw, s  turned and scaled this much when drawn;  v  which of the kind's models
#   col     its collider id, or -1
#
# A deco is an Array: [kind, x, y, z, yaw, scale, variant]. Kinds: deco_fern,
# deco_flowers, deco_reeds, deco_leafplant, deco_bush, deco_boulder (the boulder is solid).
extends RefCounted

const LandM = preload("res://scripts/survival/world/land.gd")

const CHUNK := 64.0
const PER_SIDE := 32
const HALF := 1024.0
## One roll for a node and one for a deco per CELL x CELL square.
const CELL := 4.0

## How many models each kind has (nature_models.gd makes them).
const VARIANTS := {
	"tree_oak": 3, "tree_birch": 3, "tree_pine": 3, "tree_dead": 2, "tree_giant": 2, "fruit_tree": 2,
	"bush_berry": 2, "plant_fiber": 2, "herb": 2, "mushroom": 2, "sticks": 2,
	"rock_stone": 3, "rock_flint": 2, "rock_iron": 2, "rock_coal": 2, "clay": 1,
	"deco_fern": 2, "deco_flowers": 3, "deco_reeds": 2, "deco_leafplant": 2, "deco_bush": 2, "deco_boulder": 3,
}

## Solid radius (at scale 1), the height of the collider (lower than 1.2 can be jumped),
## and the room each wants round it from other solid things.
const BODY := {
	"tree_oak": [0.42, 99.0, 2.6], "tree_birch": [0.26, 99.0, 2.0], "tree_pine": [0.36, 99.0, 2.4],
	"tree_dead": [0.3, 99.0, 2.0], "tree_giant": [1.7, 99.0, 9.0], "fruit_tree": [0.3, 99.0, 2.6],
	"bush_berry": [0.55, 0.0, 1.4], "plant_fiber": [0.35, 0.0, 0.8], "herb": [0.25, 0.0, 0.6],
	"mushroom": [0.2, 0.0, 0.5], "sticks": [0.4, 0.0, 0.6], "clay": [0.7, 0.0, 1.2],
	"rock_stone": [0.85, 1.1, 1.8], "rock_flint": [0.6, 0.8, 1.4], "rock_iron": [0.9, 1.2, 1.9], "rock_coal": [0.85, 1.1, 1.8],
	"deco_boulder": [1.6, 99.0, 3.0],
}

## Chance per CELL square of each kind, by region: home, forest, marsh, hills, deepwood.
const NODE_TABLE := {
	"tree_oak":    [0.012, 0.13, 0.0, 0.0, 0.05],
	"tree_birch":  [0.008, 0.09, 0.03, 0.0, 0.0],
	"tree_pine":   [0.0, 0.11, 0.0, 0.06, 0.0],
	"tree_dead":   [0.0, 0.004, 0.06, 0.012, 0.0],
	"tree_giant":  [0.0, 0.0, 0.0, 0.0, 0.045],
	"fruit_tree":  [0.0, 0.0, 0.0, 0.0, 0.018],
	"bush_berry":  [0.012, 0.02, 0.006, 0.004, 0.012],
	"plant_fiber": [0.03, 0.018, 0.05, 0.01, 0.02],
	"herb":        [0.006, 0.01, 0.016, 0.01, 0.02],
	"mushroom":    [0.0, 0.014, 0.02, 0.0, 0.04],
	"sticks":      [0.012, 0.024, 0.008, 0.006, 0.03],
	"clay":        [0.0, 0.0, 0.025, 0.0, 0.0],
	"rock_stone":  [0.008, 0.014, 0.004, 0.06, 0.01],
	"rock_flint":  [0.003, 0.006, 0.0, 0.02, 0.0],
	"rock_iron":   [0.0, 0.0, 0.0, 0.03, 0.0],
	"rock_coal":   [0.0, 0.0, 0.0, 0.024, 0.006],
}
const DECO_TABLE := {
	"deco_flowers":   [0.09, 0.02, 0.01, 0.03, 0.0],
	"deco_fern":      [0.0, 0.10, 0.02, 0.0, 0.12],
	"deco_bush":      [0.01, 0.05, 0.0, 0.01, 0.03],
	"deco_reeds":     [0.0, 0.0, 0.22, 0.0, 0.0],
	"deco_leafplant": [0.0, 0.0, 0.0, 0.0, 0.12],
	"deco_boulder":   [0.0, 0.004, 0.0, 0.03, 0.006],
}
const TREES := ["tree_oak", "tree_birch", "tree_pine", "tree_dead", "tree_giant", "fruit_tree"]

## Size range by kind (a few big ones, mostly middling).
const SCALE := {
	"tree_oak": [0.8, 1.25], "tree_birch": [0.8, 1.2], "tree_pine": [0.75, 1.3], "tree_dead": [0.8, 1.15],
	"tree_giant": [0.85, 1.15], "fruit_tree": [0.85, 1.1], "rock_stone": [0.7, 1.3], "rock_flint": [0.75, 1.15],
	"rock_iron": [0.8, 1.2], "rock_coal": [0.8, 1.2], "deco_boulder": [0.8, 1.6], "deco_fern": [0.7, 1.3],
	"deco_leafplant": [0.8, 1.5], "deco_reeds": [0.8, 1.3],
}

## The homestead stays clear out to here (bar a few starter nodes placed by hand).
const CLEAR_R := 30.0
## Things waiting near home on the first morning: enough for a campfire, a club and a
## start on the walls without riding anywhere. [kind, x, z]
const STARTERS := [
	["tree_oak", 44.0, -14.0], ["tree_oak", 51.0, 6.0], ["tree_birch", 40.0, -31.0], ["tree_oak", -38.0, -40.0],
	["tree_birch", -47.0, -27.0], ["tree_pine", 34.0, 44.0], ["tree_oak", -50.0, 36.0],
	["rock_stone", 28.0, -36.0], ["rock_stone", -33.0, 30.0], ["rock_stone", 38.0, 26.0], ["rock_flint", -40.0, -8.0],
	["bush_berry", 24.0, -22.0], ["bush_berry", -26.0, 18.0], ["plant_fiber", 18.0, 22.0], ["plant_fiber", -22.0, -16.0],
	["plant_fiber", 30.0, 10.0], ["sticks", 20.0, -8.0], ["sticks", -14.0, 26.0], ["sticks", 34.0, -22.0],
]


class Chunk:
	var ci := 0
	var cj := 0
	var key := 0
	var nodes: Array = []      # of node Dictionaries, index = id - base - 1
	var deco: Array = []       # of [kind, x, y, z, yaw, scale, variant]
	var deco_cols := PackedInt32Array()


class Nodes:
	const G = preload("res://scripts/survival/world/nodes.gd")

	var land
	var seed_ := 1
	var colliders
	var chunks := {}
	var _dense := FastNoiseLite.new()
	var _kinds_node: Array = []
	var _kinds_deco: Array = []
	# Per kind: its five region chances and whether woodland thickness scales it.
	var _rows_node: Array = []
	var _rows_deco: Array = []
	# The region of the square being placed (set by _place).
	var _region := 0

	func _init(land_, seed__: int, colliders_ = null) -> void:
		land = land_
		seed_ = seed__
		colliders = colliders_
		_dense.seed = seed_ * 7 + 3
		_dense.frequency = 1.0 / 90.0
		_dense.fractal_octaves = 3
		_kinds_node = G.NODE_TABLE.keys()
		_kinds_deco = G.DECO_TABLE.keys()
		for k: String in _kinds_node:
			var row: Array = G.NODE_TABLE[k].duplicate()
			row.append(k in G.TREES)
			_rows_node.append(row)
		for k: String in _kinds_deco:
			var row: Array = G.DECO_TABLE[k].duplicate()
			row.append(k in ["deco_fern", "deco_bush"])
			_rows_deco.append(row)

	static func key_of(ci: int, cj: int) -> int:
		return ci * 32 + cj

	static func chunk_at(x: float, z: float) -> Vector2i:
		return Vector2i(clampi(int(floor((x + 1024.0) / 64.0)), 0, 31), clampi(int(floor((z + 1024.0) / 64.0)), 0, 31))

	func chunk(ci: int, cj: int) -> Chunk:
		var k := key_of(ci, cj)
		var c = chunks.get(k)
		if c == null:
			c = _place(ci, cj)
			chunks[k] = c
		return c

	func node(id) -> Dictionary:
		if not (id is int) or id <= 0:
			return {}
		var k: int = (id - 1) / 4096
		var i: int = (id - 1) % 4096
		if k < 0 or k >= 1024:
			return {}
		var c := chunk(k / 32, k % 32)
		if i >= c.nodes.size():
			return {}
		return c.nodes[i]

	func near(x: float, z: float, r: float) -> Array:
		var out: Array = []
		var a := chunk_at(x - r - 4.0, z - r - 4.0)
		var b := chunk_at(x + r + 4.0, z + r + 4.0)
		for ci in range(a.x, b.x + 1):
			for cj in range(a.y, b.y + 1):
				for n: Dictionary in chunk(ci, cj).nodes:
					var dx: float = n.x - x
					var dz: float = n.z - z
					var rr: float = r + n.r
					if absf(dx) < rr and absf(dz) < rr and dx * dx + dz * dz < rr * rr:
						out.append(n)
		return out

	# ------------------------------------------------------------------ placing

	func _place(ci: int, cj: int) -> Chunk:
		var c := Chunk.new()
		c.ci = ci
		c.cj = cj
		c.key = key_of(ci, cj)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([seed_, c.key, "nature"])
		var x0 := -1024.0 + ci * 64.0
		var z0 := -1024.0 + cj * 64.0
		var solid: Array = []   # [x, z, room] of what is placed already, for spacing
		# The hand-placed starters first, so nothing random lands on top of them.
		for s: Array in G.STARTERS:
			var sx: float = s[1]
			var sz: float = s[2]
			if sx >= x0 and sx < x0 + 64.0 and sz >= z0 and sz < z0 + 64.0:
				_region = land.region_index(sx, sz)
				_add(c, s[0], sx, sz, rng, solid)
		var n_cells := int(64.0 / G.CELL)
		# The regions change slowly: their blend (and so the chance of each kind) is
		# worked out once per BLOCK x BLOCK cells.
		var block := 4
		var chances := {}
		for bj in n_cells / block:
			for bi in n_cells / block:
				var bx := x0 + (bi + 0.5) * block * G.CELL
				var bz := z0 + (bj + 0.5) * block * G.CELL
				var w: PackedFloat32Array = land.region_weights(bx, bz)
				var best := 0
				for r in range(1, 5):
					if w[r] > w[best]:
						best = r
				chances[bi * 16 + bj] = [_chances(_rows_node, w), _chances(_rows_deco, w), best]
		for j in n_cells:
			for i in n_cells:
				var x := x0 + (i + rng.randf()) * G.CELL
				var z := z0 + (j + rng.randf()) * G.CELL
				var roll_node := rng.randf()
				var roll_deco := rng.randf()
				var pick_node := rng.randf()
				var pick_deco := rng.randf()
				if absf(x) > LandM.EDGE - 12.0 or absf(z) > LandM.EDGE - 12.0:
					continue
				var home_d := sqrt(x * x + z * z)
				# What would grow here, first (cheap); whether it can (water, path,
				# slope: dearer) only for the squares where something would.
				var ch: Array = chances[(i / block) * 16 + (j / block)]
				var dense := clampf(0.35 + (_dense.get_noise_2d(x, z) + 0.5) * 1.1, 0.15, 1.6)
				var kd := _pick(ch[1], _kinds_deco, roll_deco, pick_deco, dense)
				var kn := "" if home_d < CLEAR_R else _pick(ch[0], _kinds_node, roll_node, pick_node, dense)
				_region = int(ch[2])
				if kd == "" and kn == "":
					continue
				var depth: float = land.water_depth(x, z)
				var path_d: float = land.path_distance(x, z)
				# Scenery first (reeds may stand in the shallows).
				if kd != "" and home_d > CLEAR_R * 0.6 and path_d > 1.6:
					var ok := depth <= 0.0 or (kd == "deco_reeds" and depth < 0.45)
					if kd == "deco_boulder":
						ok = ok and home_d > CLEAR_R + 20.0 and _room(solid, x, z, G.BODY[kd][2])
					if ok:
						_add_deco(c, kd, x, z, rng, solid)
				if kn == "" or depth > 0.0 or path_d < 2.4:
					continue
				if not kn.begins_with("rock_") and land.normal(x, z).y < 0.8:
					continue
				if not _room(solid, x, z, G.BODY[kn][2]):
					continue
				_add(c, kn, x, z, rng, solid)
		# Solid scenery stops people too.
		if colliders != null:
			for d: Array in c.deco:
				if d[0] == "deco_boulder":
					var b: Array = G.BODY.deco_boulder
					c.deco_cols.append(colliders.add_circle(d[1], d[3], b[0] * float(d[5]), b[1], "rock"))
		return c

	## The chance of each kind where the regions blend as `w`: a PackedFloat32Array with,
	## per kind, [chance, 1 if `dense` (woodland thickness) scales it], then the sums of
	## the plain and the scaled chances.
	func _chances(rows: Array, w: PackedFloat32Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		var plain := 0.0
		var scaled := 0.0
		for row: Array in rows:
			var p := 0.0
			for r in 5:
				p += w[r] * float(row[r])
			var sc: bool = row[5]
			out.append(p)
			out.append(1.0 if sc else 0.0)
			if sc:
				scaled += p
			else:
				plain += p
		out.append(plain)
		out.append(scaled)
		return out

	## Pick a kind for one square (or ""), thinning or thickening the woodland by `dense`.
	func _pick(ch: PackedFloat32Array, kinds: Array, roll: float, pick: float, dense: float) -> String:
		var n := kinds.size()
		var total: float = ch[n * 2] + ch[n * 2 + 1] * dense
		if roll >= total:
			return ""
		var at := pick * total
		for k in n:
			at -= ch[k * 2] * (dense if ch[k * 2 + 1] > 0.5 else 1.0)
			if at <= 0.0:
				return kinds[k]
		return kinds[n - 1]

	static func _room(solid: Array, x: float, z: float, room: float) -> bool:
		for s: Array in solid:
			var dx: float = s[0] - x
			var dz: float = s[1] - z
			var need: float = maxf(room, s[2])
			if dx * dx + dz * dz < need * need:
				return false
		return true

	func _add(c: Chunk, kind: String, x: float, z: float, rng: RandomNumberGenerator, solid: Array) -> void:
		var sr: Array = G.SCALE.get(kind, [0.85, 1.15])
		var s := lerpf(sr[0], sr[1], pow(rng.randf(), 1.6))
		var body: Array = G.BODY[kind]
		var n := {
			"id": c.key * 4096 + c.nodes.size() + 1,
			"kind": kind,
			"x": x, "y": land.height(x, z), "z": z,
			"r": float(body[0]) * s,
			"region": LandM.REGION_IDS[_region],
			"state": "full", "hp": 1,
			"yaw": rng.randf() * TAU, "s": s,
			"v": rng.randi() % int(G.VARIANTS.get(kind, 1)),
			"col": -1,
		}
		if colliders != null and float(body[1]) > 0.0:
			n.col = colliders.add_circle(x, z, n.r, float(body[1]), "tree" if kind in G.TREES else "rock", n.id)
		c.nodes.append(n)
		solid.append([x, z, float(body[2]) * s])

	func _add_deco(c: Chunk, kind: String, x: float, z: float, rng: RandomNumberGenerator, solid: Array) -> void:
		var sr: Array = G.SCALE.get(kind, [0.8, 1.2])
		var s := lerpf(sr[0], sr[1], rng.randf())
		c.deco.append([kind, x, land.height(x, z), z, rng.randf() * TAU, s, rng.randi() % int(G.VARIANTS.get(kind, 1))])
		if kind == "deco_boulder":
			solid.append([x, z, float(G.BODY.deco_boulder[2]) * s])
