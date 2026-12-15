# Simple top-down collision: circles (trees, rocks, people) and thick line
# segments (fences, walls, rails). Anything with a low `h` can be jumped over.
# Use as:  const CollidersM = preload("res://scripts/world/colliders.gd")
#
# A Collider is a Dictionary:
#   kind     "circle" | "seg"
#   x, z     circle centre, or segment start
#   bx, bz   segment end (unused for circles)
#   r        radius / half thickness
#   h        top of the obstacle above the ground. Jump higher than this to clear it.
#   enabled  bool
#   tag      String
#
# A Hit is a Dictionary:
#   collider  the Collider that was hit
#   nx, nz    push-out direction (unit)
extends RefCounted


class CollisionWorld:
	var items: Array = []
	# Bounding boxes of the items (already grown by their radius), kept in step with
	# `items`. They only exist so the queries below can skip far-away things quickly:
	# always add colliders through circle() / seg(), and do not move one afterwards.
	var _min_x := PackedFloat64Array()
	var _max_x := PackedFloat64Array()
	var _min_z := PackedFloat64Array()
	var _max_z := PackedFloat64Array()

	func circle(x: float, z: float, r: float, h: float = 99.0, tag: String = "") -> Dictionary:
		var c := {"kind": "circle", "x": x, "z": z, "bx": 0.0, "bz": 0.0, "r": r, "h": h, "enabled": true, "tag": tag}
		items.append(c)
		_bounds(x, z, x, z, r)
		return c

	func seg(ax: float, az: float, bx: float, bz: float, r: float = 0.2, h: float = 99.0, tag: String = "") -> Dictionary:
		var c := {"kind": "seg", "x": ax, "z": az, "bx": bx, "bz": bz, "r": r, "h": h, "enabled": true, "tag": tag}
		items.append(c)
		_bounds(ax, az, bx, bz, r)
		return c

	func _bounds(ax: float, az: float, bx: float, bz: float, r: float) -> void:
		var e := r + 1e-6
		_min_x.append(minf(ax, bx) - e)
		_max_x.append(maxf(ax, bx) + e)
		_min_z.append(minf(az, bz) - e)
		_max_z.append(maxf(az, bz) + e)

	## Push a circle of radius `r` out of everything it overlaps.
	## `pos` is a Dictionary {x, z} and is moved in place.
	## `above` is how high the body's feet are above the ground right now.
	## Returns a Hit Dictionary, or null.
	func resolve(pos: Dictionary, r: float, above: float = 0.0):
		var hit = null
		var px: float = pos.x
		var pz: float = pos.z
		var n := items.size()
		for pass_ in 2:
			for i in n:
				if px + r < _min_x[i] or px - r > _max_x[i] or pz + r < _min_z[i] or pz - r > _max_z[i]:
					continue
				var c: Dictionary = items[i]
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
				hit = {"collider": c, "nx": nx, "nz": nz}
		pos.x = px
		pos.z = pz
		return hit

	## Index (into `items`) of a low, jumpable obstacle under this circle, or -1.
	## Used to notice a horse sailing over a fence.
	func low_under(x: float, z: float, r: float) -> int:
		for i in items.size():
			if x + r < _min_x[i] or x - r > _max_x[i] or z + r < _min_z[i] or z - r > _max_z[i]:
				continue
			var c: Dictionary = items[i]
			if not c.enabled or c.h >= 50.0:
				continue
			var cx: float = c.x
			var cz: float = c.z
			if c.kind == "seg":
				var ex: float = c.bx - cx
				var ez: float = c.bz - cz
				var len2 := ex * ex + ez * ez
				if len2 == 0.0:
					len2 = 1.0
				var t := clampf(((x - cx) * ex + (z - cz) * ez) / len2, 0.0, 1.0)
				cx += ex * t
				cz += ez * t
			var ddx := x - cx
			var ddz := z - cz
			var rr: float = r + c.r
			if ddx * ddx + ddz * ddz < rr * rr:
				return i
		return -1

	## How far can you see from (ax, az) toward (bx, bz) before something tall and
	## solid is in the way? Returns 0..1 along the line (1 = clear all the way).
	## Only walls, towers and boulders count: fences, bridge rails and thin trunks
	## do not block a view. Used by the camera.
	func sight(ax: float, az: float, bx: float, bz: float, pad: float = 0.3) -> float:
		var best := 1.0
		var dx := bx - ax
		var dz := bz - az
		var lo_x := minf(ax, bx) - pad
		var hi_x := maxf(ax, bx) + pad
		var lo_z := minf(az, bz) - pad
		var hi_z := maxf(az, bz) + pad
		for i in items.size():
			if hi_x < _min_x[i] or lo_x > _max_x[i] or hi_z < _min_z[i] or lo_z > _max_z[i]:
				continue
			var c: Dictionary = items[i]
			if not c.enabled or c.h < 50.0 or c.tag == "rail" or c.tag == "barricade":
				continue
			if c.kind == "seg":
				# Where the line of sight crosses the wall's centre line.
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
				# First point of the line inside the circle (ignored if we start inside it).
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

	## Is this spot free for something of radius r?
	func blocked(x: float, z: float, r: float) -> bool:
		for i in items.size():
			if x + r < _min_x[i] or x - r > _max_x[i] or z + r < _min_z[i] or z - r > _max_z[i]:
				continue
			var c: Dictionary = items[i]
			if not c.enabled:
				continue
			var cx: float = c.x
			var cz: float = c.z
			if c.kind == "seg":
				var ex: float = c.bx - cx
				var ez: float = c.bz - cz
				var len2 := ex * ex + ez * ez
				if len2 == 0.0:
					len2 = 1.0
				var t := ((x - cx) * ex + (z - cz) * ez) / len2
				t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
				cx = cx + ex * t
				cz = cz + ez * t
			var ddx := x - cx
			var ddz := z - cz
			var rr: float = r + c.r
			if sqrt(ddx * ddx + ddz * ddz) < rr:
				return true
		return false
