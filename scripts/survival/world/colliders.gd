# Top-down collision for the open world: circles (trees, rocks, people, posts) and thick
# line segments (logs, walls, fences), each with a height, kept in a spatial hash so
# thousands of them cost nothing until something comes near. Colliders can be added and
# removed at any time (a tree is felled, a wall is built).
#
# The same questions as the old game's CollisionWorld (scripts/world/colliders.gd), so
# the horse and camera code work with either:
#   resolve(pos {x, z}, r, above) -> Hit or null    push a circle out of everything
#   low_under(x, z, r) -> id or -1                  a jumpable thing under a body
#   sight(ax, az, bx, bz, pad) -> 0..1              how far the view is clear
#   blocked(x, z, r) -> bool                        is this spot taken?
#   items[id]                                       the Collider (a Dictionary, below)
#
# Use as:  const CollM = preload("res://scripts/survival/world/colliders.gd")
#          var col = CollM.Colliders.new()
#          var id = col.add_circle(x, z, 0.4, 99.0, "tree")     ...    col.remove(id)
#
# A Collider is a Dictionary:
#   id       int
#   kind     "circle" | "seg"
#   x, z     circle centre, or segment start
#   bx, bz   segment end (unused for circles)
#   r        radius / half thickness
#   h        top of the obstacle above the ground. Jump higher than this to clear it.
#            50 and more counts as "tall" (blocks the camera's view if it is thick).
#   enabled  bool (switch a collider off and on without removing it)
#   tag      String ("tree", "rock", "log", "stump", "wall", "edge", ...)
#   node     resource node id it belongs to, or -1
#
# A Hit is a Dictionary:  collider, nx, nz (push-out direction, unit), id
extends RefCounted


class Colliders:
	## Size of a hash cell, in metres. Things bigger than this are simply entered in
	## every cell they touch.
	const CELL := 8.0

	## id -> Collider
	var items := {}
	var _next := 1
	## cell key -> PackedInt32Array of ids
	var _cells := {}

	static func _key(cx: int, cz: int) -> int:
		return (cz + 32768) * 65536 + (cx + 32768)

	func add_circle(x: float, z: float, r: float, h: float = 99.0, tag: String = "", node: int = -1) -> int:
		var c := {"id": _next, "kind": "circle", "x": x, "z": z, "bx": x, "bz": z, "r": r, "h": h, "enabled": true, "tag": tag, "node": node}
		return _insert(c)

	func add_seg(ax: float, az: float, bx: float, bz: float, r: float = 0.2, h: float = 99.0, tag: String = "", node: int = -1) -> int:
		var c := {"id": _next, "kind": "seg", "x": ax, "z": az, "bx": bx, "bz": bz, "r": r, "h": h, "enabled": true, "tag": tag, "node": node}
		return _insert(c)

	## Old names (CollisionWorld): return the Collider instead of its id.
	func circle(x: float, z: float, r: float, h: float = 99.0, tag: String = "") -> Dictionary:
		return items[add_circle(x, z, r, h, tag)]

	func seg(ax: float, az: float, bx: float, bz: float, r: float = 0.2, h: float = 99.0, tag: String = "") -> Dictionary:
		return items[add_seg(ax, az, bx, bz, r, h, tag)]

	func _insert(c: Dictionary) -> int:
		var id: int = _next
		_next += 1
		items[id] = c
		_each_cell(c, func(key: int) -> void:
			var arr = _cells.get(key)
			if arr == null:
				arr = PackedInt32Array()
			arr.append(id)
			_cells[key] = arr)
		return id

	func remove(id: int) -> void:
		var c = items.get(id)
		if c == null:
			return
		_each_cell(c, func(key: int) -> void:
			var arr = _cells.get(key)
			if arr == null:
				return
			var i: int = arr.find(id)
			if i >= 0:
				arr.remove_at(i)
				if arr.is_empty():
					_cells.erase(key)
				else:
					_cells[key] = arr)
		items.erase(id)

	func set_enabled(id: int, on: bool) -> void:
		var c = items.get(id)
		if c != null:
			c.enabled = on

	func get_item(id: int):
		return items.get(id)

	func _each_cell(c: Dictionary, fn: Callable) -> void:
		var r: float = c.r
		var lo_x := int(floor((minf(c.x, c.bx) - r) / CELL))
		var hi_x := int(floor((maxf(c.x, c.bx) + r) / CELL))
		var lo_z := int(floor((minf(c.z, c.bz) - r) / CELL))
		var hi_z := int(floor((maxf(c.z, c.bz) + r) / CELL))
		for cz in range(lo_z, hi_z + 1):
			for cx in range(lo_x, hi_x + 1):
				fn.call(_key(cx, cz))

	## Ids of every collider whose cell overlaps the box round (x, z) +- r.
	## (Each id once; they are not checked for actual overlap.)
	func ids_near(x: float, z: float, r: float) -> PackedInt32Array:
		var out := PackedInt32Array()
		var lo_x := int(floor((x - r) / CELL))
		var hi_x := int(floor((x + r) / CELL))
		var lo_z := int(floor((z - r) / CELL))
		var hi_z := int(floor((z + r) / CELL))
		var single := lo_x == hi_x and lo_z == hi_z
		for cz in range(lo_z, hi_z + 1):
			for cx in range(lo_x, hi_x + 1):
				var arr = _cells.get(_key(cx, cz))
				if arr == null:
					continue
				if single:
					return arr
				for id: int in arr:
					if not out.has(id):
						out.append(id)
		return out

	## The colliders that really overlap a circle at (x, z) of radius r.
	func query(x: float, z: float, r: float) -> Array:
		var out: Array = []
		for id in ids_near(x, z, r):
			var c: Dictionary = items[id]
			if _dist(c, x, z) < r + c.r:
				out.append(c)
		return out

	## Distance from (x, z) to a collider's centre point or centre line.
	static func _dist(c: Dictionary, x: float, z: float) -> float:
		var cx: float = c.x
		var cz: float = c.z
		if c.kind == "seg":
			var ex: float = c.bx - cx
			var ez: float = c.bz - cz
			var len2 := ex * ex + ez * ez
			if len2 > 1e-9:
				var t := clampf(((x - cx) * ex + (z - cz) * ez) / len2, 0.0, 1.0)
				cx += ex * t
				cz += ez * t
		var dx := x - cx
		var dz := z - cz
		return sqrt(dx * dx + dz * dz)

	## Push a circle of radius `r` out of everything it overlaps.
	## `pos` is a Dictionary {x, z} and is moved in place.
	## `above` is how high the body's feet are above the ground right now.
	## Returns a Hit Dictionary, or null.
	func resolve(pos: Dictionary, r: float, above: float = 0.0):
		var hit = null
		var px: float = pos.x
		var pz: float = pos.z
		var ids := ids_near(px, pz, r + 2.0)
		for pass_ in 2:
			for id in ids:
				var c: Dictionary = items[id]
				if not c.enabled or above > c.h:
					continue
				var cx: float = c.x
				var cz: float = c.z
				if c.kind == "seg":
					var ex: float = c.bx - cx
					var ez: float = c.bz - cz
					var len2 := ex * ex + ez * ez
					if len2 == 0.0:
						len2 = 1.0
					var t := ((px - cx) * ex + (pz - cz) * ez) / len2
					t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
					cx = cx + ex * t
					cz = cz + ez * t
				var dx := px - cx
				var dz := pz - cz
				var min_: float = r + c.r
				var d2 := dx * dx + dz * dz
				if d2 >= min_ * min_:
					continue
				var d := sqrt(d2)
				var nx := 0.0
				var nz := 1.0
				if d > 1e-4:
					nx = dx / d
					nz = dz / d
				px = cx + nx * min_
				pz = cz + nz * min_
				hit = {"collider": c, "nx": nx, "nz": nz, "id": id}
		pos.x = px
		pos.z = pz
		return hit

	## Id of a low, jumpable obstacle under this circle, or -1.
	## (items[id].h is how high it is.) Used to notice a horse sailing over a log.
	func low_under(x: float, z: float, r: float) -> int:
		for id in ids_near(x, z, r + 2.0):
			var c: Dictionary = items[id]
			if not c.enabled or c.h >= 50.0:
				continue
			if _dist(c, x, z) < r + c.r:
				return id
		return -1

	## How far can you see from (ax, az) toward (bx, bz) before something tall and
	## solid is in the way? Returns 0..1 along the line (1 = clear all the way).
	## Only walls and big boulders count: fences, logs and trunks do not block a view.
	func sight(ax: float, az: float, bx: float, bz: float, pad: float = 0.3) -> float:
		var best := 1.0
		var dx := bx - ax
		var dz := bz - az
		var mx := (ax + bx) * 0.5
		var mz := (az + bz) * 0.5
		var reach := sqrt(dx * dx + dz * dz) * 0.5 + pad + 2.0
		if reach > 64.0:
			return 1.0
		for id in ids_near(mx, mz, reach):
			var c: Dictionary = items[id]
			if not c.enabled or c.h < 50.0 or c.tag == "rail" or c.tag == "barricade":
				continue
			if c.kind == "seg":
				var ex: float = c.bx - c.x
				var ez: float = c.bz - c.z
				var denom := dx * ez - dz * ex
				if absf(denom) < 1e-9:
					continue
				var px: float = c.x - ax
				var pz: float = c.z - az
				var t := (px * ez - pz * ex) / denom
				var u := (px * dz - pz * dx) / denom
				if t > 0.0 and t < best and u > -0.05 and u < 1.05:
					best = t
			elif c.r >= 1.1:
				var r: float = c.r + pad
				var fx: float = ax - c.x
				var fz: float = az - c.z
				var cc := fx * fx + fz * fz - r * r
				if cc <= 0.0:
					continue
				var a := dx * dx + dz * dz
				var b := 2.0 * (fx * dx + fz * dz)
				var disc := b * b - 4.0 * a * cc
				if a < 1e-9 or disc < 0.0:
					continue
				var t := (-b - sqrt(disc)) / (2.0 * a)
				if t > 0.0 and t < best:
					best = t
		return best

	## Is this spot free for something of radius r? (Switched-off colliders do not count;
	## nor do those whose tag is in `ignore`.)
	func blocked(x: float, z: float, r: float, ignore: Array = []) -> bool:
		for id in ids_near(x, z, r + 2.0):
			var c: Dictionary = items[id]
			if not c.enabled or (not ignore.is_empty() and ignore.has(c.tag)):
				continue
			if _dist(c, x, z) < r + c.r:
				return true
		return false
