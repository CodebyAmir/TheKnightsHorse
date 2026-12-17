# Things beside the road between the chapter's big moments: three lines of hurdles, an
# orchard and a river walk, a pail on a post, a beehive, a goose, and three travellers.
# This file only builds and places them (and owns the two animals); what they are for is
# in scripts/game/roadside.gd.
# Use as:  const RoadPropsM = preload("res://scripts/world/roadside_props.gd")
#          var props = RoadPropsM.Props.new(level)      (after the level is built)
#
# Everything hangs under one node (`root`, added to level.group after the level's own
# children) and every collider is appended after the level's own, so nothing the level
# built changes its place or its number.
#
# Positions are given as (z along the road, metres to the side of it): positive is to the
# east (+x when riding towards the village).
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const P = preload("res://scripts/world/props.gd")
const Models = preload("res://scripts/gfx/models.gd")
const NpcM = preload("res://scripts/actors/npc.gd")

const C = P.C

## The three lines of hurdles: where along the road, which side, and what each is made of.
## 17 m apart: at a gallop a jump carries 11.8 m, which leaves a stride or two between them.
const LINES := [
	{"name": "The Stubble Hurdles", "z": [176.0, 193.0, 210.0], "off": -6.5, "kinds": ["bales", "log", "hedge"]},
	{"name": "The Meadow Hurdles", "z": [224.0, 241.0, 258.0], "off": 6.5, "kinds": ["log", "wall", "hedge"]},
	{"name": "The Puddle Hurdles", "z": [414.0, 431.0, 448.0], "off": -6.5, "kinds": ["bales", "hedge", "wall"]},
]
## Top of each kind of hurdle above the ground (the horse's jump peaks at 1.6 m).
const HURDLE_H := {"bales": 0.56, "log": 0.82, "hedge": 0.92, "wall": 0.84}
const HURDLE_HALF := 1.65


# ------------------------------------------------------------------ a lamb

## Dumpling. Walks away from horses, which is the whole trick.
class Lamb:
	var root: Node3D = B.pivot()
	var body: Node3D
	var head: Node3D
	var legs: Array = []
	var x := 0.0
	var z := 0.0
	var yaw := 0.0
	var start: Dictionary
	var phase := randf() * 6.0
	var speed := 0.0
	var graze_t := 0.0

	func _init(x_: float, z_: float) -> void:
		start = {"x": x_, "z": z_}
		var wool := B.mat(0xf2ede0)
		var dark := B.mat(0x3a3230)
		body = B.pivot(0, 0.42, 0, root)
		var fleece := B.ball(0.27, wool, 0, 0, 0, 7, 5)
		fleece.scale = Vector3(0.95, 0.9, 1.35)
		var tail := B.ball(0.08, wool, 0, 0.05, -0.36, 5, 4)
		B.add(body, [fleece, tail])
		head = B.pivot(0, 0.14, 0.32, body)
		var face := B.ball(0.12, dark, 0, 0.04, 0.08, 6, 5)
		face.scale = Vector3(0.85, 0.9, 1.2)
		B.add(head, [face, B.ball(0.1, wool, 0, 0.12, 0.0, 5, 4), B.box(0.1, 0.03, 0.06, dark, 0.13, 0.08, 0.02), B.box(0.1, 0.03, 0.06, dark, -0.13, 0.08, 0.02)])
		for e: Array in [[0.13, 0.2], [-0.13, 0.2], [0.13, -0.22], [-0.13, -0.22]]:
			var leg := B.pivot(e[0], 0.3, e[1], root)
			leg.add_child(B.limb(0.04, 0.03, 0.3, dark, 5))
			legs.append(leg)
		reset()

	func reset() -> void:
		x = start.x
		z = start.z
		yaw = 1.0
		speed = 0.0

	## `mode`: "stray" (moves away from the horse), "home" (trots to the child and stays).
	func update(dt: float, terrain, colliders, hx: float, hz: float, cx: float, cz: float, mode: String) -> void:
		phase += dt
		var want := 0.0
		var dx := x - hx
		var dz := z - hz
		var d := M.hypot(dx, dz)
		var to_child := M.hypot(cx - x, cz - z)
		if mode == "home":
			if to_child > 1.3:
				yaw = M.damp_angle(yaw, atan2(cx - x, cz - z), 6.0, dt)
				want = 2.6
		elif d < 5.5 and to_child < 60.0:
			# Away from the horse, quicker the closer it is.
			yaw = M.damp_angle(yaw, atan2(dx, dz), 5.0, dt)
			want = lerpf(4.6, 1.6, M.clamp01((d - 2.0) / 3.5))
		elif to_child < 7.0 and d > 3.0:
			# Close enough to see the child: goes the rest of the way by herself.
			yaw = M.damp_angle(yaw, atan2(cx - x, cz - z), 4.0, dt)
			want = 1.8
		speed = M.damp(speed, want, 8.0, dt)
		if speed > 0.05:
			var nx := x + sin(yaw) * speed * dt
			var nz := z + cos(yaw) * speed * dt
			if not colliders.blocked(nx, nz, 0.35) and terrain.height(nx, nz) > 1.2:
				x = nx
				z = nz
			else:
				yaw += 2.5 * dt
		graze_t = M.damp(graze_t, 1.0 if speed < 0.1 and mode != "home" else 0.0, 3.0, dt)
		var hop := absf(sin(phase * 9.0)) * 0.07 * M.clamp01(speed / 2.0)
		root.position = Vector3(x, terrain.height(x, z) + hop, z)
		root.rotation.y = yaw
		var swing := sin(phase * 11.0) * 0.6 * M.clamp01(speed / 2.0)
		for i in legs.size():
			legs[i].rotation.x = swing if i == 0 or i == 3 else -swing
		head.rotation.x = graze_t * 0.9 + sin(phase * 3.0) * 0.08 * graze_t
		body.rotation.x = graze_t * 0.12


# ------------------------------------------------------------------ a goose

## The Dragon of the duck pond.
class Goose:
	var root: Node3D = B.pivot()
	var neck: Node3D
	var wing_l: Node3D
	var wing_r: Node3D
	var leg_l: MeshInstance3D
	var leg_r: MeshInstance3D
	var x := 0.0
	var z := 0.0
	var yaw := 0.0
	var home: Dictionary
	var phase := randf() * 6.0
	var angry := 0.0
	var honk_t := 0.0
	## Set for one frame when it honks (for the sound).
	var honked := false

	func _init(x_: float, z_: float) -> void:
		home = {"x": x_, "z": z_}
		var white := B.mat(0xf4f1ea)
		var orange := B.mat(0xe8862c)
		var body := B.pivot(0, 0.4, 0, root)
		var torso := B.ball(0.24, white, 0, 0, 0, 7, 5)
		torso.scale = Vector3(0.85, 0.8, 1.45)
		var tail := B.box(0.16, 0.06, 0.16, white, 0, 0.08, -0.34)
		tail.rotation.x = -0.5
		B.add(body, [torso, tail])
		neck = B.pivot(0, 0.1, 0.26, body)
		var tube := B.cyl(0.045, 0.065, 0.44, white, 0, 0.22, 0, 6)
		var beak := B.cone(0.035, 0.13, orange, 0, 0.47, 0.11, 4)
		beak.rotation.x = PI / 2.0
		B.add(neck, [tube, B.ball(0.075, white, 0, 0.47, 0.01, 6, 5), beak,
			B.ball(0.014, B.mat(0x1a1410), 0.05, 0.5, 0.05, 4, 3), B.ball(0.014, B.mat(0x1a1410), -0.05, 0.5, 0.05, 4, 3)])
		wing_l = B.pivot(0.2, 0.06, 0.02, body)
		wing_r = B.pivot(-0.2, 0.06, 0.02, body)
		wing_l.add_child(B.box(0.04, 0.2, 0.46, white, 0.01, -0.06, -0.04))
		wing_r.add_child(B.box(0.04, 0.2, 0.46, white, -0.01, -0.06, -0.04))
		leg_l = B.cyl(0.018, 0.018, 0.24, orange, 0.08, 0.12, 0, 4)
		leg_r = B.cyl(0.018, 0.018, 0.24, orange, -0.08, 0.12, 0, 4)
		B.add(root, [leg_l, leg_r])
		root.scale = Vector3.ONE * 1.25
		reset()

	func reset() -> void:
		x = home.x
		z = home.z
		yaw = -2.2
		angry = 0.0

	## `charge`: go for the horse (otherwise potter about by the pond).
	func update(dt: float, terrain, hx: float, hz: float, charge: bool) -> void:
		honked = false
		phase += dt
		angry = M.damp(angry, 1.0 if charge else 0.0, 6.0, dt)
		var speed := 0.0
		if charge:
			var dx := hx - x
			var dz := hz - z
			yaw = M.damp_angle(yaw, atan2(dx, dz), 7.0, dt)
			if M.hypot(dx, dz) > 1.9:
				speed = 5.4
			honk_t -= dt
			if honk_t <= 0.0:
				honk_t = 0.55 + randf() * 0.4
				honked = true
		else:
			var dx: float = home.x - x
			var dz: float = home.z - z
			if M.hypot(dx, dz) > 1.0:
				yaw = M.damp_angle(yaw, atan2(dx, dz), 3.0, dt)
				speed = 1.5
		x += sin(yaw) * speed * dt
		z += cos(yaw) * speed * dt
		root.position = Vector3(x, terrain.height(x, z), z)
		root.rotation.y = yaw
		var step := sin(phase * (16.0 if charge else 7.0)) * (1.0 if speed > 0.1 else 0.0)
		leg_l.rotation.x = step * 0.6
		leg_r.rotation.x = -step * 0.6
		root.rotation.z = step * 0.08
		# Neck down and out like a spear, wings up, when it means it.
		neck.rotation.x = lerpf(sin(phase * 1.3) * 0.12, 1.15, angry)
		var flap := sin(phase * 24.0) * 0.5 * angry
		wing_l.rotation.z = -(1.1 + flap) * angry
		wing_r.rotation.z = (1.1 + flap) * angry


# ------------------------------------------------------------------ everything else

class Props:
	var root: Node3D = B.pivot()
	var level
	var terrain
	var _gbs := {}
	var _rng := M.rng(4711)

	## [{name, dx, dz, obstacles: [{x, z, id (index into level.colliders.items), kind}]}]
	var lines: Array = []
	## {x, z, r}: the middle of the orchard / the angler's spot on the bank.
	var orchard: Dictionary
	var bank: Dictionary
	## {x, z, node, rest (Vector3)}
	var pail: Dictionary
	## {x, z}
	var hive: Dictionary
	var goose: Goose
	## {lady, tree: {x, z}, node, hang (Vector3), worn (Node3D or null), apple}
	var hat: Dictionary
	## {child, lamb, apple}
	var lamb: Dictionary
	## {pedlar, node, x, z, yaw, dx, dz, stuck (collider), free (collider), hay}
	var cart: Dictionary
	## Reward food: hidden until it has been earned.
	var rewards: Array = []
	var people: Array = []

	func _init(level_) -> void:
		level = level_
		terrain = level_.terrain
		root.name = "Roadside"
		_build_lines()
		_build_orchard()
		_build_bank()
		_build_pail()
		_build_hive()
		_build_goose()
		_build_hat()
		_build_lamb()
		_build_cart()
		var keys := _gbs.keys()
		keys.sort()
		for k in keys:
			var mi: MeshInstance3D = _gbs[k].mesh()
			mi.name = "RoadsideBaked%d" % k
			root.add_child(mi)
		_gbs = {}
		level.group.add_child(root)

	# -------------------------------------------------------------- helpers

	## The baked mesh for this stretch of the road (one per 110 m, so the engine can cull them).
	func _gb(z: float):
		var k := int(floor(z / 110.0))
		if not _gbs.has(k):
			_gbs[k] = B.GeoBuilder.new(9100 + k)
		return _gbs[k]

	## The road nearest this z: {x, z, dx, dz}.
	func road(z: float) -> Dictionary:
		var best: Dictionary = terrain.path[0]
		for s: Dictionary in terrain.path:
			if absf(s.z - z) < absf(best.z - z):
				best = s
		return best

	## A point `off` metres to the side of the road at z (east is positive): {x, z, yaw}.
	func beside(z: float, off: float) -> Dictionary:
		var r := road(z)
		return {"x": r.x + r.dz * off, "z": r.z - r.dx * off, "yaw": atan2(r.dx, r.dz)}

	func _h(x: float, z: float) -> float:
		return terrain.height(x, z)

	func _person(x: float, z: float, yaw: float, opts: Dictionary) -> NpcM.Villager:
		var v := NpcM.Villager.new(x, _h(x, z), z, yaw, _rng, opts)
		v.mood = "idle"
		root.add_child(v.root)
		level.colliders.circle(x, z, 0.35)
		people.append(v)
		return v

	func _sign(lines_: Array, x: float, z: float, yaw: float, width: float = 1.5, height: float = 0.62) -> void:
		var y := _h(x, z)
		var gb = _gb(z)
		gb.at(x, y, z, yaw, func(): P.signpost(gb))
		var s := P.make_sign(lines_, width, height)
		s.position = Vector3(x + sin(yaw) * 0.1, y + 1.85, z + cos(yaw) * 0.1)
		s.rotation.y = yaw
		root.add_child(s)
		level.colliders.circle(x, z, 0.16)

	func _food(kind: String, x: float, z: float, label: String, reward: bool) -> Dictionary:
		var g := B.pivot()
		var y := _h(x, z)
		if kind == "apple":
			B.add(g, [B.ball(0.13, B.mat(0xd6453c, {"rough": 0.5}), 0, 0, 0, 7, 5), B.cyl(0.012, 0.012, 0.09, B.mat(0x5a3a1c), 0, 0.14, 0, 4),
				B.box(0.09, 0.02, 0.05, B.mat(0x6f9a4a), 0.05, 0.16, 0)])
			y += 0.14
			g.rotation.z = 0.3
		else:
			var m := B.ball(0.5, B.mat(C.hay), 0, 0.18, 0, 7, 5)
			m.scale = Vector3(1.3, 0.5, 1.1)
			g.add_child(m)
		g.position = Vector3(x, y, z)
		root.add_child(g)
		var it := {"kind": kind, "x": x, "y": y + (0.2 if kind == "hay" else 0.0), "z": z, "r": 2.1 if kind == "apple" else 2.3, "obj": g, "used": false, "label": label}
		level.interactables.append(it)
		if reward:
			rewards.append(it)
			it.used = true
			g.visible = false
		return it

	## Hide the reward food again (the level's own reset puts all food back).
	func hide_rewards() -> void:
		for it: Dictionary in rewards:
			it.used = true
			it.obj.visible = false

	func give(it: Dictionary) -> void:
		it.used = false
		it.obj.visible = true

	## Somewhere near (z, off) where a hurdle's whole width is clear of what the level put there.
	func _clear_spot(z: float, off: float) -> Dictionary:
		var side := signf(off)
		for dz: float in [0.0, 1.5, -1.5, 3.0, -3.0]:
			for extra: float in [0.0, 1.0, -0.8, 2.0]:
				var p := beside(z + dz, off + side * extra)
				var px := cos(p.yaw)
				var pz := -sin(p.yaw)
				var ok := true
				for k: float in [-1.7, 0.0, 1.7]:
					if level.colliders.blocked(p.x + px * k, p.z + pz * k, 1.1):
						ok = false
				if ok:
					return p
		return beside(z, off)

	# -------------------------------------------------------------- hurdles

	func _build_lines() -> void:
		for def: Dictionary in LINES:
			var obstacles: Array = []
			for i in def.z.size():
				var p := _clear_spot(def.z[i], def.off)
				var kind: String = def.kinds[i]
				var gb = _gb(p.z)
				gb.at(p.x, _h(p.x, p.z), p.z, p.yaw, func(): _hurdle(gb, kind))
				var px := cos(p.yaw) * HURDLE_HALF
				var pz := -sin(p.yaw) * HURDLE_HALF
				level.colliders.seg(p.x - px, p.z - pz, p.x + px, p.z + pz, 0.3, HURDLE_H[kind], "hurdle")
				obstacles.append({"x": p.x, "z": p.z, "id": level.colliders.items.size() - 1, "kind": kind})
			var a: Dictionary = obstacles[0]
			var b: Dictionary = obstacles[obstacles.size() - 1]
			var len_ := M.hypot(b.x - a.x, b.z - a.z)
			lines.append({"name": def.name, "dx": (b.x - a.x) / len_, "dz": (b.z - a.z) / len_, "obstacles": obstacles})

	## One hurdle at the builder's origin, lying across local X; the horse comes along +Z.
	## A white flag on its left and a red one on its right, as at any proper show.
	func _hurdle(gb, kind: String) -> void:
		match kind:
			"bales":
				for x: float in [-1.12, 0.0, 1.12]:
					gb.at(x, 0, 0, 0.0, func(): P.hay_bale(gb, false))
			"log":
				for x: float in [-1.25, 1.25]:
					gb.box(0.1, 1.0, 0.1, C.wood_dark, x, 0.42, 0.0, 0.55)
					gb.box(0.1, 1.0, 0.1, C.wood_dark, x, 0.42, 0.0, -0.55)
				gb.cyl(0.19, 0.21, 3.3, C.trunk, 0, 0.62, 0, 8, 0, 0, PI / 2.0)
				gb.cyl(0.13, 0.13, 0.03, 0xd9b98a, 1.66, 0.62, 0, 8, 0, 0, PI / 2.0)
				gb.cyl(0.13, 0.13, 0.03, 0xd9b98a, -1.66, 0.62, 0, 8, 0, 0, PI / 2.0)
				gb.cyl(0.11, 0.12, 3.0, C.wood, 0, 0.2, 0.12, 6, 0, 0, PI / 2.0)
			"hedge":
				gb.box(3.2, 0.62, 0.55, C.leaf_dark, 0, 0.33, 0)
				for i in 6:
					gb.blob(0.42, C.leaf if i % 2 else C.leaf_light, -1.35 + i * 0.54, 0.56, (i % 2) * 0.1 - 0.05, 0, 1.0, 0.8, 0.95, i * 1.3)
				for x: float in [-1.62, 1.62]:
					gb.box(0.12, 0.95, 0.12, C.wood_dark, x, 0.45, 0)
			"wall":
				for i in 6:
					gb.box(0.52, 0.36, 0.5, C.stone if i % 2 else C.stone_dark, -1.35 + i * 0.54, 0.18, 0, 0, (i % 3 - 1) * 0.06)
				for i in 5:
					gb.box(0.56, 0.3, 0.46, C.stone_light if i % 2 else C.stone, -1.08 + i * 0.54, 0.51, 0, 0, (i % 3 - 1) * -0.07)
				for i in 4:
					gb.blob(0.2, C.stone_dark if i % 2 else C.stone_light, -0.9 + i * 0.6, 0.72, 0, 0, 1.3, 0.55, 1.1, i * 0.9)
		# The flags.
		for side: float in [1.0, -1.0]:
			var x := side * 2.0
			gb.cyl(0.035, 0.05, 2.2, C.wood_light, x, 1.1, 0, 5)
			gb.box(0.5, 0.3, 0.03, 0xf2ead8 if side > 0.0 else C.red, x - side * 0.27, 2.0, 0)
			gb.blob(0.07, C.gold, x, 2.24, 0)

	# -------------------------------------------------------------- the orchard

	func _build_orchard() -> void:
		var a := Vector2(6.5, 95.0)
		var b := Vector2(17.0, 120.0)
		var dir := (b - a).normalized()
		var across := Vector2(dir.y, -dir.x)
		var mid := a.lerp(b, 0.5)
		orchard = {"x": mid.x, "z": mid.y, "r": 4.5}
		var tree := P.tree_round(902)
		var list: Array = []
		var gb = _gb(mid.y)
		for i in 5:
			for side: float in [-1.0, 1.0]:
				var p := a.lerp(b, i / 4.0) + across * side * (4.1 + 0.3 * sin(i * 2.1 + side))
				if level.colliders.blocked(p.x, p.y, 1.3):
					continue
				var s := 1.0 + 0.12 * sin(i * 1.7 + side * 2.0)
				var y := _h(p.x, p.y)
				list.append(Transform3D(Basis.from_euler(Vector3(0, i * 1.9 + side, 0)) * Basis.from_scale(Vector3(s, s, s)), Vector3(p.x, y - 0.12, p.y)))
				level.colliders.circle(p.x, p.y, 0.4)
				# Fruit in the leaves, and a windfall or two.
				for k in 5:
					var ang := k * 1.4 + i
					gb.blob(0.1, 0xd6453c, p.x + cos(ang) * 1.3 * s, y + 3.0 + (k % 3) * 0.55, p.y + sin(ang) * 1.3 * s)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = tree
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mi := MultiMeshInstance3D.new()
		mi.rotation_order = EULER_ORDER_XYZ
		mi.multimesh = mm
		mi.material_override = B.sway_scenery()
		mi.name = "OrchardTrees"
		root.add_child(mi)
		for e: Array in [[0.28, 0.9], [0.5, -1.0], [0.74, 0.7]]:
			var p: Vector2 = a.lerp(b, float(e[0])) + across * float(e[1])
			_food("apple", p.x, p.y, "Eat a windfall", false)
		# A ladder and a basket, so it reads as somebody's.
		var lp := a.lerp(b, 0.5) + across * 3.2
		gb.at(lp.x, _h(lp.x, lp.y), lp.y, 0.6, func():
			gb.box(0.06, 2.6, 0.06, C.wood_light, -0.22, 1.25, 0, -0.28)
			gb.box(0.06, 2.6, 0.06, C.wood_light, 0.22, 1.25, 0, -0.28)
			for i in 6:
				gb.box(0.5, 0.05, 0.05, C.wood, 0, 0.3 + i * 0.4, -0.08 - i * 0.115)
			gb.cyl(0.3, 0.24, 0.3, C.thatch, 0.8, 0.15, 0.5, 8)
			for i in 4:
				gb.blob(0.11, 0xd6453c, 0.7 + (i % 2) * 0.2, 0.34, 0.42 + (i >> 1) * 0.18))
		var sp := beside(92.5, 3.9)
		_sign(["HOBB'S ORCHARD", "no scrumping"], sp.x, sp.z, PI - 0.35, 1.7, 0.62)

	# -------------------------------------------------------------- the river walk

	func _build_bank() -> void:
		bank = {"x": -17.0, "z": 311.0, "r": 4.5}
		var gb = _gb(311.0)
		# Flat stones from the bridge end out to the angler's pitch and back to the road.
		var pts := [Vector2(-3.0, 314.0), Vector2(-9.0, 312.2), Vector2(-17.0, 312.6), Vector2(-15.0, 325.0), Vector2(-7.5, 336.0), Vector2(-5.0, 344.0)]
		for i in pts.size() - 1:
			var n := int(pts[i].distance_to(pts[i + 1]) / 2.4)
			for k in n:
				var p: Vector2 = pts[i].lerp(pts[i + 1], float(k) / n) + Vector2(sin(k * 2.3 + i) * 0.3, cos(k * 1.7) * 0.3)
				if terrain.height(p.x, p.y) > 1.1 and not level.colliders.blocked(p.x, p.y, 0.5):
					gb.cyl(0.36 + 0.08 * sin(k * 3.1), 0.42, 0.07, C.stone_light if k % 2 else C.stone, p.x, _h(p.x, p.y) + 0.02, p.y, 7, 0, k * 1.1)
		# The pitch: a stool, a rod on a forked stick, a creel, somebody's lunch.
		var bx: float = bank.x
		var bz: float = bank.z
		gb.at(bx, _h(bx, bz), bz, 0.3, func():
			gb.cyl(0.2, 0.2, 0.05, C.wood, 0.9, 0.42, 0.6, 8)
			for i in 3:
				gb.box(0.05, 0.44, 0.05, C.wood_dark, 0.9 + cos(i * 2.1) * 0.13, 0.2, 0.6 + sin(i * 2.1) * 0.13)
			gb.box(0.05, 0.7, 0.05, C.wood_dark, 0.2, 0.35, -1.6)
			gb.cyl(0.015, 0.025, 3.4, C.wood_light, 0.2, 1.15, -2.6, 5, 1.15)
			gb.cyl(0.24, 0.2, 0.3, C.thatch, -0.6, 0.15, 0.3, 8)
			gb.box(0.4, 0.04, 0.34, C.wood_light, -0.6, 0.32, 0.3, 0, 0, 0.15)
			gb.box(0.5, 0.02, 0.5, 0xc8412f, 0.1, 0.02, 1.2, 0, 0.4)
			gb.box(0.24, 0.02, 0.5, 0xf2ead8, 0.1, 0.025, 1.2, 0, 0.4))
		_food("apple", bx + 0.2, bz + 1.5, "Eat the angler's apple", false)
		_food("apple", bx - 0.5, bz + 1.1, "Eat the angler's other apple", false)
		_sign(["RIVER WALK", "anglers bite"], -3.6, 315.2, PI + 0.9, 1.5, 0.62)

	# -------------------------------------------------------------- pail, hive, goose

	func _build_pail() -> void:
		var p := beside(108.0, -13.0)
		var y := _h(p.x, p.z)
		var gb = _gb(p.z)
		gb.at(p.x, y, p.z, 0.25, func():
			# The end of a field fence, with the pail hung to dry on its last post.
			for i in 3:
				gb.box(0.14, 1.3, 0.14, C.wood_dark, -i * 2.2, 0.6, 0)
			for ry: float in [1.0, 0.55]:
				gb.box(4.4, 0.11, 0.07, C.wood, -2.2, ry, 0))
		level.colliders.circle(p.x, p.z, 0.18)
		var tin := B.mat(0xc3cad2, {"metal": 0.7, "rough": 0.35})
		var node := B.pivot()
		B.add(node, [B.cyl(0.2, 0.15, 0.3, tin, 0, 0.15, 0, 9), B.cyl(0.21, 0.21, 0.03, B.mat(0x8a9098, {"metal": 0.6, "rough": 0.4}), 0, 0.3, 0, 9),
			B.box(0.03, 0.2, 0.03, tin, 0.2, 0.36, 0), B.box(0.03, 0.2, 0.03, tin, -0.2, 0.36, 0), B.box(0.43, 0.03, 0.03, tin, 0, 0.46, 0)])
		var rest := Vector3(p.x, y + 1.24, p.z)
		node.position = rest
		node.rotation.x = PI  # upside down on the post
		root.add_child(node)
		pail = {"x": p.x, "z": p.z, "node": node, "rest": rest, "ground": y}

	func _build_hive() -> void:
		var p := beside(357.0, 11.0)
		if level.colliders.blocked(p.x, p.z, 1.4):
			p = beside(355.0, 9.5)
		var gb = _gb(p.z)
		gb.at(p.x, _h(p.x, p.z), p.z, p.yaw - 1.2, func():
			gb.box(1.3, 0.1, 0.6, C.wood, 0, 0.5, 0)
			gb.box(0.12, 0.5, 0.5, C.wood_dark, -0.5, 0.25, 0)
			gb.box(0.12, 0.5, 0.5, C.wood_dark, 0.5, 0.25, 0)
			# A straw skep: gold in the right light, and to the right sort of knight.
			var radii := [0.36, 0.35, 0.31, 0.25, 0.15]
			for i in radii.size():
				gb.cyl(radii[i] - 0.03, radii[i], 0.125, 0xe0b23c if i % 2 else 0xd29f2e, 0, 0.61 + i * 0.12, 0, 10)
			gb.blob(0.06, 0xe0b23c, 0, 1.2, 0)
			gb.box(0.14, 0.08, 0.04, 0x2a211a, 0, 0.62, 0.35))
		level.colliders.circle(p.x, p.z, 0.6)
		hive = {"x": p.x, "z": p.z}

	func _build_goose() -> void:
		var p := beside(452.0, 15.0)
		var y := _h(p.x, p.z)
		var gb = _gb(p.z)
		# A duck pond, more of a puddle: the village is named for it.
		gb.cyl(2.5, 2.6, 0.08, 0x4ea7cf, p.x, y + 0.03, p.z, 14)
		gb.cyl(1.5, 1.6, 0.02, 0x7fc4e2, p.x + 0.3, y + 0.085, p.z - 0.2, 10)
		for i in 9:
			var a := i * 0.7 + 0.2
			gb.blob(0.3 + 0.08 * sin(i * 2.0), C.stone if i % 2 else C.stone_dark, p.x + cos(a) * 2.7, y + 0.06, p.z + sin(a) * 2.7, 0, 1.2, 0.6, 1.0, i * 1.0)
		for i in 7:
			var a := 4.6 + i * 0.22
			gb.box(0.03, 0.9 + (i % 3) * 0.2, 0.03, 0x6f9c4a, p.x + cos(a) * 2.3, y + 0.45, p.z + sin(a) * 2.3, 0.05 * (i % 2))
		goose = Goose.new(p.x - 2.2, p.z - 2.6)
		root.add_child(goose.root)

	# -------------------------------------------------------------- travellers

	func _build_hat() -> void:
		var t := beside(327.0, 8.4)
		var y := _h(t.x, t.z)
		var tree := MeshInstance3D.new()
		tree.rotation_order = EULER_ORDER_XYZ
		tree.mesh = P.tree_round(903)
		tree.material_override = B.sway_scenery()
		tree.position = Vector3(t.x, y - 0.1, t.z)
		tree.scale = Vector3.ONE * 1.3
		tree.name = "HatTree"
		root.add_child(tree)
		level.colliders.circle(t.x, t.z, 0.45)
		# The branch reaches out over the verge, towards the road.
		var hx: float = t.x - 2.5
		var hz: float = t.z + 0.2
		var gb = _gb(t.z)
		gb.cyl(0.05, 0.09, 2.7, C.trunk, t.x - 1.3, y + 3.22, t.z + 0.1, 6, 0, 0, PI / 2.0 + 0.06)
		gb.cyl(0.03, 0.04, 0.5, C.trunk, hx, y + 3.38, hz, 5, 0, 0, 0.5)
		var straw := B.mat(0xe6c65c)
		var node := B.pivot()
		B.add(node, [B.cyl(0.3, 0.31, 0.03, straw, 0, 0, 0, 10), B.cyl(0.15, 0.18, 0.14, straw, 0, 0.08, 0, 9), B.cyl(0.185, 0.185, 0.045, B.mat(0x8c2f39), 0, 0.04, 0, 9)])
		var hang := Vector3(hx, y + 3.12, hz)
		node.position = hang
		node.rotation = Vector3(0.5, 0, 0.3)
		root.add_child(node)
		# She stands clear of the run-up: a horse needs the verge under the branch to itself.
		var lady := _person(t.x + 1.7, t.z - 2.8, -2.6, {"hat": false, "apron": true, "top": 0x6f6a8a, "scale": 0.9})
		# The same hat, back where it belongs (shown once it is).
		var worn = null
		var head = lady.h.get("head")
		if head is Node3D:
			worn = B.pivot(0, 0.25, 0, head)
			B.add(worn, [B.cyl(0.26, 0.27, 0.025, straw, 0, 0, 0, 10), B.cyl(0.13, 0.16, 0.12, straw, 0, 0.06, 0, 9), B.cyl(0.165, 0.165, 0.04, B.mat(0x8c2f39), 0, 0.03, 0, 9)])
			worn.visible = false
		var apple := _food("apple", t.x + 0.5, t.z - 3.6, "Eat Marge's apple", true)
		hat = {"lady": lady, "tree": {"x": t.x, "z": t.z}, "node": node, "hang": hang, "worn": worn, "apple": apple, "ground": _h(hx, hz)}

	func _build_lamb() -> void:
		var c := beside(243.0, -6.2)
		var child := _person(c.x, c.z, 1.9, {"hat": false, "top": 0x7a8f5a, "scale": 0.62})
		var l := beside(231.0, -23.0)
		var lam := Lamb.new(l.x, l.z)
		root.add_child(lam.root)
		# Thistles, for her to have wandered off to.
		var gb = _gb(l.z)
		for i in 7:
			var a := i * 0.9
			var tx: float = l.x + cos(a) * (1.2 + (i % 3) * 0.5)
			var tz: float = l.z + sin(a) * (1.2 + (i % 2) * 0.6)
			gb.box(0.04, 0.7, 0.04, 0x6a9c40, tx, _h(tx, tz) + 0.35, tz, 0.05 * (i % 3))
			gb.blob(0.09, 0x9a7ad8, tx, _h(tx, tz) + 0.74, tz)
		var apple := _food("apple", c.x + 0.9, c.z + 0.7, "Eat Tam's apple", true)
		lamb = {"child": child, "lamb": lam, "apple": apple, "x": c.x, "z": c.z}

	func _build_cart() -> void:
		var c := beside(411.0, 6.2)
		if level.colliders.blocked(c.x, c.z, 1.6):
			c = beside(413.0, 7.5)
		var dx := sin(c.yaw)
		var dz := cos(c.yaw)
		var node := Models.node("cart", 77)
		node.name = "PedlarCart"
		root.add_child(node)
		# The rut it sat down in.
		var gb = _gb(c.z)
		var wx: float = c.x - dz * 0.9
		var wz: float = c.z + dx * 0.9
		gb.cyl(0.75, 0.85, 0.05, 0x8f6f48, wx, _h(wx, wz) + 0.02, wz, 9)
		gb.blob(0.25, 0x8f6f48, wx + dx * 0.7, _h(wx, wz) + 0.02, wz + dz * 0.7, 0, 1.4, 0.4, 1.0)
		# His stock, set down while he thinks about it.
		gb.at(c.x + dz * 2.2 - dx * 0.4, _h(c.x + dz * 2.2, c.z - dx * 2.2), c.z - dx * 2.2 - dz * 0.4, 0.7, func(): P.crate(gb, 0.7))
		gb.at(c.x + dz * 2.5 + dx * 0.6, _h(c.x + dz * 2.5, c.z - dx * 2.5), c.z - dx * 2.5 + dz * 0.6, 0.2, func(): P.barrel(gb))
		var stuck: Dictionary = level.colliders.circle(c.x, c.z, 1.5)
		var free: Dictionary = level.colliders.circle(c.x + dx * 1.7, c.z + dz * 1.7, 1.5)
		free.enabled = false
		var px: float = c.x + dz * 1.9 + dx * 2.4
		var pz: float = c.z - dx * 1.9 + dz * 2.4
		var pedlar := _person(px, pz, c.yaw + PI - 0.6, {"hat": true, "top": 0xb5713f, "scale": 1.0})
		var hay := _food("hay", c.x - dx * 3.4 + dz * 1.6, c.z - dz * 3.4 - dx * 1.6, "Eat from the nosebag", true)
		cart = {"pedlar": pedlar, "node": node, "x": c.x, "z": c.z, "yaw": c.yaw, "dx": dx, "dz": dz, "stuck": stuck, "free": free, "hay": hay}
		pose_cart(0.0, 0.0)

	## Where the cart is: `out` 0 (in the rut) .. 1 (rolled clear), `rock` a wobble in radians.
	func pose_cart(out: float, rock: float) -> void:
		var x: float = cart.x + cart.dx * 1.7 * out
		var z: float = cart.z + cart.dz * 1.7 * out
		var sunk := 1.0 - M.sstep(0.0, 0.5, out)
		var node: Node3D = cart.node
		node.position = Vector3(x, _h(x, z) - 0.13 * sunk, z)
		node.rotation = Vector3(rock * 0.5, cart.yaw, 0.13 * sunk + rock)
