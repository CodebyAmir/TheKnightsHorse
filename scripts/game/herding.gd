# The hens at Hobb's farm, and the business of getting them back into their pen.
# A hen moves away from the horse: at a walk it steps off calmly, so it can be pushed
# where you want it; trot or gallop up to it and it bolts somewhere unhelpful.
# Use as:  const HerdingM = preload("res://scripts/game/herding.gd")   HerdingM.Herd.new(game)
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const SetpiecesM = preload("res://scripts/world/setpieces.gd")

const PEN = SetpiecesM.PEN
## How many hens are out when the horse arrives (the rest are already in the pen).
const LOOSE := 6
## Faster than this and a hen takes fright instead of stepping aside (a walk is 2.4, a trot 6.6).
const CALM_SPEED := 3.6
## How close the horse has to be before a hen moves off, at a walk.
const PRESSURE := 5.5
## Where the loose hens start, and where the others stand in the pen.
const SPOTS := [[-1.0, 66.0], [1.6, 69.0], [-4.2, 71.5], [-6.0, 79.0], [-2.0, 83.5], [2.2, 77.0]]
const HOME := [[-19.2, 79.2], [-17.6, 82.4], [-20.2, 81.6]]


class Herd:
	var _g
	## One record for each hen: {c, loose, penned, panic, px, pz, sx, sz}
	var hens: Array = []
	var penned := 0
	## Times a hen was frightened into bolting, and how many of those were at a gallop.
	var scares := 0
	var charges := 0
	## The pen gate, seen from outside: hens are steered here.
	var gate := Vector2(PEN.x1 + 0.7, (PEN.gate_z0 + PEN.gate_z1) * 0.5)
	## Called with the hen's record when one goes in.
	var on_penned = null

	func _init(g) -> void:
		_g = g
		var list: Array = g.level.chickens
		for i in list.size():
			hens.append({"c": list[i], "loose": i < LOOSE, "penned": false, "panic": 0.0, "px": 0.0, "pz": 0.0, "sx": 0.0, "sz": 0.0})

	## Put the hens where the chapter starts (`done`: the event is behind us, all are home).
	func reset(done: bool) -> void:
		penned = 0
		scares = 0
		charges = 0
		var k := 0
		for i in hens.size():
			var h: Dictionary = hens[i]
			var c = h.c
			var home: bool = done or not h.loose
			h.penned = home
			h.panic = 0.0
			_pick_spot(h, i)
			if home:
				c.x = h.sx
				c.z = h.sz
			else:
				c.x = SPOTS[k % SPOTS.size()][0]
				c.z = SPOTS[k % SPOTS.size()][1]
				k += 1
			if done and h.loose:
				penned += 1
			h.px = c.x
			h.pz = c.z
			c.home_x = c.x
			c.home_z = c.z
			c.tame = true
			c.walk_speed = 0.9
			c.state = "peck"
			c.t = 1.0 + randf() * 2.0
			c.hop = 0.0

	func _pick_spot(h: Dictionary, i: int) -> void:
		if i >= LOOSE:
			var s: Array = HOME[(i - LOOSE) % HOME.size()]
			h.sx = s[0]
			h.sz = s[1]
		else:
			h.sx = lerpf(PEN.x0 + 1.2, PEN.x1 - 1.0, fposmod(i * 0.37 + 0.2, 1.0))
			h.sz = lerpf(PEN.z0 + 2.6, PEN.z1 - 0.9, fposmod(i * 0.61 + 0.1, 1.0))

	func loose_left() -> int:
		return LOOSE - penned

	## The nearest hen still out (its record), or null.
	func nearest_loose():
		var p = _g.player
		var best = null
		var best_d := INF
		for h: Dictionary in hens:
			if h.penned:
				continue
			var d := M.hypot(h.c.x - p.x, h.c.z - p.z)
			if d < best_d:
				best_d = d
				best = h
		return best

	static func _in_pen(x: float, z: float, margin: float = 0.0) -> bool:
		return x > PEN.x0 + margin and x < PEN.x1 - margin and z > PEN.z0 + margin and z < PEN.z1 - margin

	func _bolt(h: Dictionary, dir: float, charged: bool) -> void:
		var c = h.c
		h.panic = 1.3 + randf() * 0.9
		c.state = "flee"
		c.state_t = 0.0
		c.t = h.panic
		c.yaw = dir + (randf() - 0.5) * 1.3
		c.vy = 3.0 + randf() * 2.0
		scares += 1
		if charged:
			charges += 1
		if c.on_sound != null:
			c.on_sound.call("squawk", c.x, c.z)
		_g.particles.feathers(c.x, _g.terrain.height(c.x, c.z) + 0.3, c.z, 7 if charged else 4)

	## A whinny sends every hen nearby flying. Returns true if any were near.
	func on_whinny() -> bool:
		var p = _g.player
		var any := false
		for h: Dictionary in hens:
			if h.penned or h.panic > 0.0:
				continue
			var dx: float = h.c.x - p.x
			var dz: float = h.c.z - p.z
			if M.hypot(dx, dz) < 9.0:
				_bolt(h, atan2(dx, dz), false)
				any = true
		return any

	## Hooves near a hen: it leaves, in the direction of the kick.
	func on_kick(x: float, z: float, dx: float, dz: float) -> bool:
		var any := false
		for h: Dictionary in hens:
			if h.penned:
				continue
			if M.hypot(h.c.x - x, h.c.z - z) < 2.2:
				_bolt(h, atan2(dx, dz), false)
				any = true
		return any

	## `active`: the event is on, so hens can be penned. Afterwards they still step aside.
	func update(dt: float, active: bool) -> void:
		var p = _g.player
		if absf(p.z - 78.0) > 70.0:
			return
		var speed: float = absf(p.speed)
		var calm: bool = speed <= CALM_SPEED
		for h: Dictionary in hens:
			var c = h.c
			_confine(h, active)
			if h.penned:
				# Home: potter about near its own spot.
				var sx: float = h.sx - c.x
				var sz: float = h.sz - c.z
				if M.hypot(sx, sz) > 1.1:
					c.state = "walk"
					c.t = 0.3
					c.walk_speed = 1.3
					c.yaw = M.damp_angle(c.yaw, atan2(sx, sz), 6.0, dt)
				else:
					c.walk_speed = 0.5
				continue
			if h.panic > 0.0:
				h.panic -= dt
				if h.panic <= 0.0:
					# Run out of fright: stop, and face back toward the farm.
					c.yaw = atan2(-3.0 - c.x, 78.0 - c.z) + (randf() - 0.5)
				continue
			var dx: float = c.x - p.x
			var dz: float = c.z - p.z
			var dist := M.hypot(dx, dz)
			if not calm and dist < 3.4 + speed * 0.3:
				_bolt(h, atan2(dx, dz), speed > 9.0)
				continue
			# Close to the open gate with nothing chasing it, a hen goes in by itself.
			var gx: float = gate.x - c.x
			var gz: float = gate.y - c.z
			var to_gate := M.hypot(gx, gz)
			if active and to_gate < 1.7:
				c.state = "walk"
				c.t = 0.3
				c.walk_speed = 2.0
				c.yaw = M.damp_angle(c.yaw, atan2(h.sx - c.x, h.sz - c.z), 9.0, dt)
				continue
			if dist < PRESSURE:
				# Step away from the horse, leaning toward the way home if that is not back past it.
				var ax := dx / maxf(dist, 0.01)
				var az := dz / maxf(dist, 0.01)
				if active:
					var tx := gx
					var tz := gz
					if c.x > -9.6:
						# Still out by the road: first the gap in the farmyard fence.
						tx = -10.8 - c.x
						tz = clampf(c.z, 74.0, 82.0) - c.z
					var tl := maxf(M.hypot(tx, tz), 0.01)
					tx /= tl
					tz /= tl
					if ax * tx + az * tz > -0.25:
						var lean := 0.55 if to_gate < 6.0 else 0.35
						ax = lerpf(ax, tx, lean)
						az = lerpf(az, tz, lean)
				c.state = "walk"
				c.t = 0.3
				c.walk_speed = lerpf(2.7, 1.5, M.clamp01((dist - 1.5) / (PRESSURE - 1.5)))
				c.yaw = M.damp_angle(c.yaw, atan2(ax, az), 7.0, dt)
			else:
				c.walk_speed = 0.9

	## Keep a hen where hens can go: out of the walls, inside the farm, and in the pen once in.
	func _confine(h: Dictionary, active: bool) -> void:
		var c = h.c
		if h.penned:
			c.x = clampf(c.x, PEN.x0 + 0.5, PEN.x1 - 0.5)
			c.z = clampf(c.z, PEN.z0 + 0.5, PEN.z1 - 0.5)
			h.px = c.x
			h.pz = c.z
			return
		var px: float = h.px
		var pz: float = h.pz
		# The farmyard fence along x = -10 has one gap, opposite the pen.
		if (px > -10.0) != (c.x > -10.0) and (c.z < 72.5 or c.z > 83.5):
			c.x = -9.8 if px > -10.0 else -10.2
		# The ground they keep to: the road by the farm, and the yard.
		if c.x < -10.0:
			c.x = maxf(c.x, -22.2)
			c.z = clampf(c.z, 70.5, 87.5)
		else:
			c.x = minf(c.x, 11.0)
			c.z = clampf(c.z, 58.0, 98.0)
		# The pen: in by the gate only.
		if _in_pen(c.x, c.z):
			var by_gate: bool = px >= PEN.x1 - 0.05 and c.z > PEN.gate_z0 + 0.1 and c.z < PEN.gate_z1 - 0.1
			if _in_pen(px, pz) or by_gate:
				if _in_pen(c.x, c.z, 0.35) and active:
					h.penned = true
					h.panic = 0.0
					penned += 1
					c.state = "walk"
					c.t = 0.5
					if on_penned != null:
						on_penned.call(h)
			elif not _in_pen(px, c.z):
				c.x = px
			elif not _in_pen(c.x, pz):
				c.z = pz
			else:
				c.x = px
				c.z = pz
		h.px = c.x
		h.pz = c.z
