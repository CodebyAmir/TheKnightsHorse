# Chapter One: "A Road, Mostly Downhill".
# From Pudding's stable to the village of Lower Puddle, by way of a farm, a
# windmill, a river and some people who would like Sir Osric's purse.
# Use as:  const LevelM = preload("res://scripts/world/level1.gd")
#          var level = LevelM.Level.new(terrain, particles);  scene.add_child(level.group)
#
# Interactable (Dictionary):
#   kind   "apple" | "hay" | "water"
#   x, y, z, r
#   obj    Node3D or null
#   used   bool
#   label  String
#
# Checkpoint (Dictionary):
#   x, z, yaw
#   name     String
#   flag     Node3D or null
#   lamp     MeshInstance3D or null
#   reached  bool
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const CollidersM = preload("res://scripts/world/colliders.gd")
const P = preload("res://scripts/world/props.gd")
const NpcM = preload("res://scripts/actors/npc.gd")

const C = P.C
const BOUNDS = TerrainM.BOUNDS
const FORD_X: float = TerrainM.FORD_X
const VILLAGE = TerrainM.VILLAGE
const WATER_LEVEL: float = TerrainM.WATER_LEVEL
const WINDMILL = TerrainM.WINDMILL

const BRIDGE_HALF := 11.5
const BRIDGE_W := 1.85
const GAP_HALF := 1.75
const DECK_Y := 2.02


class Level:
	var group: Node3D = B.pivot()
	var colliders := CollidersM.CollisionWorld.new()
	var interactables: Array = []
	var checkpoints: Array = []
	var chickens: Array = []
	var scarecrow: NpcM.Scarecrow
	var bandits: Array = []
	var villagers: Array = []
	var farmer: NpcM.Villager

	var start := {"x": 0.0, "z": 2.0, "yaw": 0.0}
	var bridge_z: float = TerrainM.river_z(0.0)
	var finish := {"x": VILLAGE.x, "z": VILLAGE.z - 4.0, "r": 6.0}
	var farm := {"x": -2.0, "z": 78.0}
	var scarecrow_pos := {"x": -24.0, "z": 158.0}
	var deep_pool := {"x": -26.0, "z": TerrainM.river_z(-26.0)}
	var camp := {"x": -4.0, "z": 390.0}

	# Things that move or change.
	var windmill_blades: Node3D = B.pivot()
	var windmill_angle := 0.0
	## {pivot: Node3D, collider: Collider, open: bool, swing: float, vel: float}
	var gate: Dictionary
	## {group: Node3D, collider: Collider, broken: bool, x: float, z: float}
	var barricade: Dictionary
	var _flames: Array = []
	var _fire_light: OmniLight3D
	# {obj, wl, wr, cx, cz, ph, r}
	var _butterflies: Array = []
	# {obj, wl, wr, cx, cz, ph, r, h}
	var _birds: Array = []
	var _grass: Node3D = null
	# Circles nothing may grow in: x, z, radius, x, z, radius...
	var _keep_out := PackedFloat64Array()

	var terrain: TerrainM.Terrain
	var particles

	func _init(terrain_, particles_) -> void:
		terrain = terrain_
		particles = particles_
		var t := terrain
		var gb := B.GeoBuilder.new(11)
		var rng := M.rng(2024)
		B.add(group, [t.mesh, t.water])

		# ============================================================ 1. stable yard
		_keep(0, 4, 20)
		gb.at(-10, t.height(-10, -5), -5, 0.5, func(): P.stable(gb))
		_box_collider(-10, -5.6, 7.6, 3.6, 0.5)
		var name_sign := P.make_sign(["PUDDING"], 1.3, 0.42, {"bg": "#c9a468"})
		name_sign.position = Vector3(-10 + sin(0.5) * 2.52 - cos(0.5) * 2.5, t.height(-10, -5) + 2.2, -5 + cos(0.5) * 2.52 + sin(0.5) * 2.5)
		name_sign.rotation.y = 0.5
		group.add_child(name_sign)

		gb.at(7.5, t.height(7.5, 6), 6, 1.2, func(): P.trough(gb))
		colliders.seg(7.5 - cos(1.2) * 1.0, 6 + sin(1.2) * 1.0, 7.5 + cos(1.2) * 1.0, 6 - sin(1.2) * 1.0, 0.55, 0.7)
		_add_water(7.5, 6)
		for e: Array in [[9.5, -3.0, 0.3], [11.0, -1.2, 1.4], [10.2, -2.2, 0.8]]:
			var x: float = e[0]
			var z: float = e[1]
			gb.at(x, t.height(x, z), z, e[2], func(): P.hay_bale(gb, true))
			colliders.circle(x, z, 0.75, 1.2)
		_add_hay(8.2, -3.6)
		for e: Array in [[-3.5, -9.0], [-2.6, -9.6]]:
			var x: float = e[0]
			var z: float = e[1]
			gb.at(x, t.height(x, z), z, x, func(): P.barrel(gb))
			colliders.circle(x, z, 0.4, 0.9)
		gb.at(3.4, t.height(3.4, 20.5), 20.5, -1.4, func(): P.lantern_post(gb))
		colliders.circle(3.4, 20.5, 0.15)
		# Mounting block: he needs it. He would never admit it.
		gb.at(-4.6, t.height(-4.6, -2.4), -2.4, 0.5, func():
			gb.box(0.9, 0.3, 0.6, C.wood_light, 0, 0.15, 0)
			gb.box(0.9, 0.6, 0.3, C.wood_light, 0, 0.3, -0.15))
		# The apple tree.
		_keep(-8, 13, 3)
		var apple_tree := _mesh_node(P.tree_round(901), B.sway_scenery())
		apple_tree.position = Vector3(-8, t.height(-8, 13), 13)
		apple_tree.scale = Vector3.ONE * 1.25
		group.add_child(apple_tree)
		colliders.circle(-8, 13, 0.5)
		for i in 9:
			var a := rng.f() * TAU
			var r1 := rng.rr(0.8, 2.0)
			var up := rng.rr(4.0, 5.6)
			var r2 := rng.rr(0.8, 2.0)
			gb.blob(0.1, 0xd6453c, -8 + cos(a) * r1, t.height(-8, 13) + up, 13 + sin(a) * r2)
		_add_apple(-6.2, 11.6)
		_add_apple(-5.4, 13.8)
		_add_apple(-7.2, 10.6)

		# Paddock fence with a gate across the road.
		var fz := 22.0
		var GW := 2.4  # half the gate's width: generous, so nobody wedges a horse in it
		_fence(gb, [[-14.0, fz], [-GW, fz]], 1.05)
		_fence(gb, [[GW, fz], [14.0, fz], [15.0, 8.0], [14.5, -6.0], [12.0, -15.0], [-2.0, -17.0], [-15.0, -15.0], [-17.0, -2.0], [-16.0, 10.0], [-14.0, fz]], 1.05)
		var gate_pivot := B.pivot(-GW, t.height(-GW, fz), fz, group)
		if true:
			var g := B.GeoBuilder.new(31)
			var len_ := GW * 2.0 - 0.1
			g.box(0.14, 1.25, 0.14, C.wood_dark, 0, 0.62, 0)
			g.box(len_, 0.12, 0.08, C.wood, len_ / 2.0, 1.0, 0)
			g.box(len_, 0.12, 0.08, C.wood, len_ / 2.0, 0.62, 0)
			g.box(len_, 0.12, 0.08, C.wood, len_ / 2.0, 0.26, 0)
			g.box(0.1, 0.9, 0.08, C.wood, len_, 0.62, 0)
			g.box(len_ + 0.2, 0.1, 0.07, C.wood_light, len_ / 2.0, 0.62, 0.02, 0, 0, atan2(0.74, len_))
			g.box(0.16, 0.1, 0.12, C.iron, len_, 0.72, 0.06)
			gate_pivot.add_child(g.mesh())
		gate = {"pivot": gate_pivot, "collider": colliders.seg(-GW, fz, GW, fz, 0.14, 1.15, "gate"), "open": false, "swing": 0.0, "vel": 0.0}

		_sign(["LOWER PUDDLE", "that way"], 3.6, 33, -0.25, gb, 1.5)

		# ============================================================ 2. the farm
		_keep(-24, 80, 14)
		_place_house(gb, -26, 82, PI / 2.0, {"w": 7.0, "d": 6.0, "h": 3.1, "roof": C.thatch, "wall": C.plaster, "seed": 5})
		_place_house(gb, -17, 68, 0.3, {"w": 3.2, "d": 2.6, "h": 1.5, "roof": C.tile, "wall": C.plank, "seed": 7, "chimney": false, "timber": false})
		_fence(gb, [[-10.0, 66.0], [-10.0, 72.0]], 1.0)
		_fence(gb, [[-10.0, 84.0], [-10.0, 92.0], [-20.0, 94.0]], 1.0)
		gb.at(-12.5, t.height(-12.5, 89), 89, 2.2, func(): P.cart(gb))
		colliders.circle(-12.5, 89, 1.5)
		for e: Array in [[-13.0, 73.0, 0.2], [-14.6, 73.8, 1.1]]:
			var x: float = e[0]
			var z: float = e[1]
			gb.at(x, t.height(x, z), z, e[2], func(): P.hay_bale(gb, false))
			colliders.circle(x, z, 0.6, 0.6)
		_add_hay(-12.2, 74.6)
		# Washing line.
		var washing_line := func():
			gb.box(0.1, 2.1, 0.1, C.wood_dark, -2.2, 1.05, 0)
			gb.box(0.1, 2.1, 0.1, C.wood_dark, 2.2, 1.05, 0)
			gb.box(4.4, 0.02, 0.02, 0x3a3028, 0, 2.0, 0)
			var wash := [0xf2ead8, 0xc8412f, 0x4a6fa8, 0xf2ead8, 0xd9b24a]
			for i in wash.size():
				gb.box(0.55, 0.7 - (i % 2) * 0.2, 0.03, wash[i], -1.6 + i * 0.8, 1.62 + (i % 2) * 0.1, 0)
		gb.at(-19, t.height(-19, 88), 88, 0.4, washing_line)
		var hens := M.rng(8)
		for i in 9:
			var hx := hens.rr(-8, 4)
			var hz := hens.rr(70, 86)
			var c := NpcM.Chicken.new(hx, hz, hens)
			chickens.append(c)
			group.add_child(c.root)
		farmer = NpcM.Villager.new(-13.5, t.height(-13.5, 79), 79, PI / 2.0, M.rng(14), {"apron": true, "hat": false, "top": 0x7a8fb5})
		group.add_child(farmer.root)
		colliders.circle(-13.5, 79, 0.4)
		_add_apple(5.5, 96)

		# ============================================================ 3. windmill and scarecrow field
		_add_checkpoint(gb, 8.5, 110, 0.2, "The Crossroads Shrine")
		_keep(WINDMILL.x, WINDMILL.z, 12)
		var wy := t.height(WINDMILL.x, WINDMILL.z)
		gb.at(WINDMILL.x, wy, WINDMILL.z, -PI / 2.0, func():
			gb.cyl(2.3, 3.2, 7.4, C.plaster, 0, 3.7, 0, 9)
			gb.cyl(3.3, 3.4, 0.6, C.stone, 0, 0.3, 0, 9)
			gb.cyl(2.45, 2.45, 0.3, C.wood_dark, 0, 7.5, 0, 9)
			gb.cone(2.7, 2.4, C.tile_dark, 0, 8.8, 0, 9)
			gb.box(1.1, 2.0, 0.2, C.wood, 0, 1.3, 3.0)
			gb.box(1.3, 0.16, 0.24, C.wood_dark, 0, 2.38, 3.0)
			gb.box(0.6, 0.8, 0.2, 0x33485c, 0, 4.6, 2.62)
			gb.box(0.7, 0.1, 0.24, C.wood_dark, 0, 5.05, 2.62)
			gb.cyl(0.22, 0.22, 1.6, C.wood_dark, 0, 6.4, 2.6, 6, PI / 2.0)
			# Flour sacks by the door.
			gb.blob(0.4, C.canvas, 1.6, 0.3, 3.3, 0, 1.0, 0.8, 1.2)
			gb.blob(0.38, C.canvas, 2.1, 0.28, 2.9, 0, 1.2, 0.8, 1.0))
		colliders.circle(WINDMILL.x, WINDMILL.z, 3.3)
		windmill_blades.position = Vector3(WINDMILL.x - 3.5, wy + 6.4, WINDMILL.z)
		windmill_blades.rotation.y = -PI / 2.0
		if true:
			var g := B.GeoBuilder.new(41)
			g.cyl(0.4, 0.4, 0.5, C.wood_dark, 0, 0, 0, 7, PI / 2.0)
			for i in 4:
				var sail := func():
					g.box(0.16, 5.6, 0.12, C.wood_dark, 0, 2.9, 0)
					g.box(1.25, 4.3, 0.04, C.canvas, 0.72, 3.4, 0.02)
					for k in 5:
						g.box(1.3, 0.06, 0.08, C.wood, 0.72, 1.4 + k * 1.0, 0.03)
					g.box(0.06, 4.3, 0.08, C.wood, 1.35, 3.4, 0.03)
				g.at(0, 0, 0, 0, sail, 1.0, 0.0, (float(i) / 4.0) * TAU)
			windmill_blades.add_child(g.mesh())
		group.add_child(windmill_blades)

		# Wheat field with a scarecrow keeping watch.
		var sp_x: float = scarecrow_pos.x
		var sp_z: float = scarecrow_pos.z
		_keep(sp_x, sp_z, 12)
		scarecrow = NpcM.Scarecrow.new(sp_x, t.height(sp_x, sp_z), sp_z, 1.2)
		group.add_child(scarecrow.root)
		_fence(gb, [[-12.0, 147.0], [-12.0, 153.0]], 1.0)
		_fence(gb, [[-12.0, 163.0], [-12.0, 169.0], [-34.0, 170.0]], 1.0)
		_fence(gb, [[-34.0, 146.0], [-12.0, 147.0]], 1.0)
		if true:
			var stalks: Array = []
			var wr := M.rng(55)
			for i in 2600:
				var x := wr.rr(-33, -13)
				var z := wr.rr(148, 169)
				if M.hypot(x - sp_x, z - sp_z) < 1.6:
					continue
				# A trampled path in from the road, so the way to the scarecrow reads at a glance.
				if absf(z - 158.0) < 1.5 and x > sp_x:
					continue
				var ex := wr.rr(-0.12, 0.12)
				var ey := wr.f() * TAU
				var ez := wr.rr(-0.12, 0.12)
				var s := wr.rr(0.85, 1.25)
				stalks.append(Transform3D(Basis.from_euler(Vector3(ex, ey, ez), EULER_ORDER_XYZ) * Basis.from_scale(Vector3(s, s, s)), Vector3(x, t.height(x, z), z)))
			group.add_child(_instanced(P.wheat_stalk(), B.sway_grass(), stalks, false))
		_sign(["BEWARE", "of the crow"], -11.2, 158, PI / 2.0, gb, 1.2, 0.5)
		_add_apple(11, 180)
		_add_apple(12.4, 181.5)

		# ============================================================ 4. the long meadow
		_add_checkpoint(gb, 7.5, 214, -0.3, "The Meadow Shrine")
		gb.at(9.5, t.height(9.5, 219), 219, 0.9, func(): P.hay_bale(gb, true))
		colliders.circle(9.5, 219, 0.75, 1.2)
		_add_hay(8.2, 220.4)
		for e: Array in [[-9.0, 236.0], [9.0, 247.0], [-7.0, 252.0]]:
			var x: float = e[0]
			var z: float = e[1]
			gb.at(x, t.height(x, z), z, x, func(): P.stump(gb))
			colliders.circle(x, z, 0.5, 0.6)
		_sign(["BRIDGE", "mind the gap"], -3.6, 268, 0.2, gb, 1.4)

		# ============================================================ 5. the river
		var bz := bridge_z
		_keep(0, bz, 14)
		var pz := bz - BRIDGE_HALF
		while pz <= bz + BRIDGE_HALF:
			var dz := absf(pz - bz)
			if dz >= GAP_HALF:
				var edge := dz < GAP_HALF + 0.6
				var sag: float = (0.35 if pz < bz else -0.35) if edge else rng.rr(-0.03, 0.03)
				var plank_col: int = C.wood_light if rng.f() < 0.3 else C.plank
				var plank_x := rng.rr(-0.04, 0.04)
				var plank_ry := rng.rr(-0.03, 0.03)
				gb.box(BRIDGE_W * 2.0 + 0.2, 0.1, 0.46, plank_col, plank_x, _deck_height(pz) - 0.05 - (0.08 if edge else 0.0), pz, sag, plank_ry)
			pz += 0.52
		# A plank that did not quite fall, hanging over the gap.
		gb.box(1.4, 0.1, 0.46, C.wood_light, -1.1, DECK_Y - 0.5, bz - GAP_HALF - 0.1, 1.2, 0.1, 0.25)
		for side: float in [-1.0, 1.0]:
			for e: Array in [[bz - BRIDGE_HALF, bz - GAP_HALF - 0.2], [bz + GAP_HALF + 0.2, bz + BRIDGE_HALF]]:
				var z0: float = e[0]
				var z1: float = e[1]
				var zc := (z0 + z1) / 2.0
				var len_ := z1 - z0
				gb.box(0.26, 0.3, len_, C.wood_dark, side * BRIDGE_W, DECK_Y - 0.25, zc)
				gb.box(0.12, 0.12, len_, C.wood, side * (BRIDGE_W + 0.05), DECK_Y + 1.0, zc)
				gb.box(0.08, 0.08, len_, C.wood, side * (BRIDGE_W + 0.05), DECK_Y + 0.55, zc)
				var z := z0 + 0.3
				while z <= z1:
					gb.box(0.16, 1.2, 0.16, C.wood_dark, side * (BRIDGE_W + 0.05), DECK_Y + 0.5, z)
					z += 2.2
				colliders.seg(side * (BRIDGE_W + 0.15), z0, side * (BRIDGE_W + 0.15), z1, 0.18, 99, "rail")
			for dz: float in [-7.0, -3.2, 3.2, 7.0]:
				gb.cyl(0.22, 0.26, 4.6, C.wood_dark, side * (BRIDGE_W - 0.1), DECK_Y - 2.5, bz + dz, 6)
		# Riverbank dressing.
		gb.at(-11, WATER_LEVEL - 0.12, bz - 7.6, 1.9, func(): P.rowboat(gb))
		gb.cyl(0.1, 0.12, 1.2, C.wood_dark, -9.4, t.height(-9.4, bz - 9.6) + 0.5, bz - 9.6, 5)
		colliders.circle(-11, bz - 7.6, 1.2, 0.6)
		for i in 38:
			var x := rng.rr(-150, 150)
			var z := TerrainM.river_z(x) + rng.rr(-5.5, 5.5)
			if absf(x) < 4.0 or absf(x - FORD_X) < 7.0:
				continue
			gb.cyl(0.42, 0.42, 0.03, 0x4f9a52 if i % 3 else 0x66ad5c, x, WATER_LEVEL + 0.03, z, 7)
			if i % 4 == 0:
				gb.blob(0.1, 0xf6d7e6, x + 0.1, WATER_LEVEL + 0.1, z)
		# The ford: flat stones and a helpful sign.
		for i in 9:
			var z := TerrainM.river_z(FORD_X) - 7.0 + i * 1.75
			var x := FORD_X + sin(i * 1.7) * 1.2
			gb.blob(0.7, C.stone_light if i % 2 else C.stone, x, maxf(t.height(x, z), WATER_LEVEL) - 0.1, z, 0, 1.0, 0.3, 1.0, i)
		_sign(["FORD", "for the sensible"], 38, TerrainM.river_z(38) - 13.0, -0.6, gb, 1.5)
		_add_apple(47, TerrainM.river_z(47) + 13.0)
		_add_apple(44.5, TerrainM.river_z(44.5) + 14.5)

		# ============================================================ 6. the forest and the bandits
		_add_checkpoint(gb, 6.5, 337, -0.2, "The Riverside Shrine")
		_keep(camp.x + 6.0, camp.z - 2.0, 15)
		gb.at(5.5, t.height(5.5, 386), 386, 0, func(): P.campfire(gb))
		colliders.circle(5.5, 386, 0.8, 0.5)
		gb.at(4.2, t.height(4.2, 388.6), 388.6, 0.5, func(): P.log_seat(gb))
		gb.at(8.1, t.height(8.1, 385), 385, 1.9, func(): P.log_seat(gb))
		colliders.circle(4.2, 388.6, 0.9, 0.6)
		colliders.circle(8.1, 385, 0.9, 0.6)
		gb.at(11.5, t.height(11.5, 381), 381, -0.7, func(): P.tent(gb, 0x6b7a4f))
		gb.at(12, t.height(12, 390.5), 390.5, -1.9, func(): P.tent(gb, 0x8a6a4a))
		colliders.circle(11.5, 381, 2.1)
		colliders.circle(12, 390.5, 2.1)
		for e: Array in [[8.5, 393.0, 0], [9.4, 393.6, 1], [7.6, 394.0, 2]]:
			var x: float = e[0]
			var z: float = e[1]
			var k: int = e[2]
			var loot := func():
				if k == 1:
					P.barrel(gb)
				else:
					P.crate(gb, 0.7)
			gb.at(x, t.height(x, z), z, k, loot)
			colliders.circle(x, z, 0.5, 0.9)
		# Stolen goods: a sack of someone's turnips.
		gb.blob(0.45, C.canvas, 7.2, t.height(7.2, 391) + 0.3, 391, 0, 1.0, 0.8, 1.0)
		_sign(["TOLL", "all your coin"], -9.4, 380, 0.5, gb, 1.2, 0.5)
		# (The original's point light: colour 0xff9a3c, intensity 14, distance 14, decay 1.6.)
		_fire_light = OmniLight3D.new()
		_fire_light.rotation_order = EULER_ORDER_XYZ
		_fire_light.light_color = B.col(0xff9a3c)
		_fire_light.light_energy = 14.0 * FIRE_ENERGY
		_fire_light.omni_range = 14.0
		_fire_light.omni_attenuation = 1.6
		_fire_light.shadow_enabled = false
		_fire_light.position = Vector3(5.5, t.height(5.5, 386) + 0.9, 386)
		group.add_child(_fire_light)
		for i in 3:
			var f := B.cone(0.22 - i * 0.05, 0.7 - i * 0.12,
				B.mat(0xff7a1a if i == 0 else (0xffb22e if i == 1 else 0xfff0a0), {"emissive": 0xc43c00 if i == 0 else 0xd98a00}),
				5.5 + (i - 1) * 0.1, t.height(5.5, 386) + 0.5, 386 + (i - 1) * 0.07, 5)
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_flames.append(f)
			group.add_child(f)
		# Barricade across the road, with boulders so it cannot simply be walked around.
		var bx := -4.2
		var bzz := 398.0
		var barr := B.pivot()
		if true:
			var g := B.GeoBuilder.new(61)
			for x: float in [-3.2, 0.0, 3.2]:
				g.box(0.16, 2.0, 0.16, C.wood_dark, x, 0.85, 0.05, 0.55)
				g.box(0.16, 2.0, 0.16, C.wood_dark, x, 0.85, -0.05, -0.55)
			g.cyl(0.14, 0.14, 7.6, C.trunk, 0, 1.2, 0, 6, 0, 0, PI / 2.0)
			g.cyl(0.12, 0.12, 7.4, C.trunk, 0, 0.6, 0.3, 6, 0, 0, PI / 2.0)
			for i in 7:
				g.cone(0.07, 0.5, C.wood_light, -3 + i, 1.2, 0.3, 5, 1.2)
			barr.add_child(g.mesh())
		barr.position = Vector3(bx, t.height(bx, bzz), bzz)
		group.add_child(barr)
		barricade = {"group": barr, "collider": colliders.seg(bx - 3.8, bzz, bx + 3.8, bzz, 0.35, 99, "barricade"), "broken": false, "x": bx, "z": bzz}
		for e: Array in [[-9.5, 398.5, 1.9], [-12.5, 397.0, 2.2], [-15.5, 399.0, 2.0], [1.2, 398.6, 1.9], [4.2, 397.4, 2.3], [7.2, 398.8, 2.0], [-18.0, 396.0, 2.2], [10.0, 397.0, 2.2]]:
			var x: float = e[0]
			var z: float = e[1]
			var s: float = e[2]
			# (A seed with a fraction loses the fraction, as it did in the original.)
			var r := _mesh_node(P.rock(int(300.0 + x)), B.scenery_mat())
			r.position = Vector3(x, t.height(x, z) - 0.2, z)
			r.scale = Vector3.ONE * s
			r.rotation.y = x
			group.add_child(r)
			colliders.circle(x, z, s * 0.95)
			_keep(x, z, 2.5)
		var br := M.rng(77)
		bandits.append(NpcM.Bandit.new(3.4, 386.2, 1.3, false, {"x": -7.2, "z": 392.5}, br))
		bandits.append(NpcM.Bandit.new(6.6, 388.4, -2.2, false, {"x": -1.4, "z": 392.8}, br))
		bandits.append(NpcM.Bandit.new(-4.2, 395.2, PI, true, {"x": -4.3, "z": 394.5}, br))
		for b in bandits:
			group.add_child(b.root)
		_add_apple(-13, 372)

		# ============================================================ 7. Lower Puddle
		_add_checkpoint(gb, 13.5, 432, -0.4, "The Last Shrine")
		_keep(VILLAGE.x, VILLAGE.z, 46)
		var gz := 470.0
		for side: float in [-1.0, 1.0]:
			var x: float = VILLAGE.x + side * 6.0
			gb.at(x, t.height(x, gz), gz, 0, func(): P.gate_tower(gb, 8.5))
			colliders.circle(x, gz, 2.7)
			var len_ := 30.0
			var wx := x + side * (2.0 + len_ / 2.0)
			gb.at(wx, minf(t.height(wx - 10.0, gz), t.height(wx + 10.0, gz)) - 1.5, gz, 0, func(): P.wall_segment(gb, len_, 7.5))
			colliders.seg(x + side * 2.0, gz, x + side * (2.0 + len_), gz, 0.9)
		gb.box(8.2, 1.3, 1.5, C.stone, VILLAGE.x, t.height(VILLAGE.x, gz) + 7.0, gz)
		gb.box(8.6, 0.3, 1.9, C.stone_light, VILLAGE.x, t.height(VILLAGE.x, gz) + 7.8, gz)
		var welcome := P.make_sign(["LOWER PUDDLE", "heroes welcome · horses tolerated"], 6.4, 1.5, {"bg": "#8c2f39", "fg": "#f3dfa8", "border": "#e2b84a"})
		welcome.position = Vector3(VILLAGE.x, t.height(VILLAGE.x, gz) + 5.4, gz - 0.85)
		welcome.rotation.y = PI
		group.add_child(welcome)

		var houses := [
			[-9.0, 487.0, PI / 2.0, {"w": 7.0, "d": 6.0, "h": 3.4, "roof": C.tile, "wall": C.plaster, "seed": 21}],
			[-11.0, 503.0, PI / 2.0 + 0.15, {"w": 6.0, "d": 6.5, "h": 4.2, "roof": C.slate, "wall": C.plaster_warm, "seed": 22}],
			[-8.0, 520.0, 2.3, {"w": 6.5, "d": 5.5, "h": 3.2, "roof": C.thatch, "wall": C.plaster, "seed": 23}],
			[29.0, 487.0, -PI / 2.0, {"w": 6.5, "d": 6.0, "h": 3.6, "roof": C.thatch, "wall": C.plaster_warm, "seed": 24}],
			[31.0, 503.0, -PI / 2.0 - 0.1, {"w": 7.0, "d": 6.0, "h": 4.4, "roof": C.tile, "wall": C.plaster, "seed": 25}],
			[28.0, 520.0, -2.3, {"w": 6.0, "d": 5.5, "h": 3.3, "roof": C.slate, "wall": C.plaster, "seed": 26}],
			[10.0, 530.0, PI, {"w": 9.0, "d": 6.5, "h": 4.8, "roof": C.tile_dark, "wall": C.plaster_warm, "seed": 27}],
		]
		for e: Array in houses:
			_place_house(gb, e[0], e[1], e[2], e[3])
		var inn_sign := P.make_sign(["THE SOGGY BOOT"], 2.6, 0.6, {"bg": "#3f5a4a", "fg": "#f3dfa8", "border": "#e2b84a"})
		inn_sign.position = Vector3(10, t.height(10, 530) + 3.4, 530 - 3.4)
		inn_sign.rotation.y = PI
		group.add_child(inn_sign)

		gb.at(VILLAGE.x, t.height(VILLAGE.x, 512), 512, 0, func(): P.well(gb))
		colliders.circle(VILLAGE.x, 512, 1.4)
		gb.at(1, t.height(1, 498), 498, PI / 2.0 + 0.2, func(): P.market_stall(gb, C.red))
		gb.at(20, t.height(20, 497), 497, -PI / 2.0 - 0.2, func(): P.market_stall(gb, C.blue))
		colliders.circle(1, 498, 1.4)
		colliders.circle(20, 497, 1.4)
		_add_apple(2.4, 497.2, 1.12, "Eat an apple (it is a market, you are a horse)")
		gb.at(21, t.height(21, 512), 512, 0.4, func(): P.trough(gb))
		colliders.circle(21, 512, 1.2, 0.7)
		_add_water(21, 512)
		gb.at(23, t.height(23, 483), 483, 0.9, func(): P.cart(gb))
		colliders.circle(23, 483, 1.5)
		for e: Array in [[-2.0, 481.0], [-1.0, 482.1], [19.5, 516.0]]:
			var x: float = e[0]
			var z: float = e[1]
			gb.at(x, t.height(x, z), z, x, func(): P.barrel(gb))
			colliders.circle(x, z, 0.4, 0.9)
		# Bunting over the road, strung between poles.
		var flag_cols := [0xc8412f, 0xe2b84a, 0x4a6fa8, 0xf2ead8, 0x6f9a4a]
		for z: float in [478.0, 490.0, 500.0]:
			var y := t.height(VILLAGE.x, z)
			gb.cyl(0.07, 0.09, 4.6, C.wood_dark, VILLAGE.x - 5.2, y + 2.3, z, 5)
			gb.cyl(0.07, 0.09, 4.6, C.wood_dark, VILLAGE.x + 5.2, y + 2.3, z, 5)
			colliders.circle(VILLAGE.x - 5.2, z, 0.15)
			colliders.circle(VILLAGE.x + 5.2, z, 0.15)
			for i in 14:
				var u := (i + 0.5) / 14.0
				var x: float = VILLAGE.x - 5.2 + u * 10.4
				var sag_y := y + 4.5 - sin(u * PI) * 0.7
				gb.cone(0.2, 0.42, flag_cols[i % flag_cols.size()], x, sag_y - 0.2, z, 3, PI, 0.5)
		var vr := M.rng(31)
		for i in 12:
			var side := 1.0 if i % 2 else -1.0
			var z := 478.0 + (i >> 1) * 4.2 + vr.rr(-0.6, 0.6)
			var x: float = VILLAGE.x + side * vr.rr(3.6, 4.6)
			var v := NpcM.Villager.new(x, t.height(x, z), z, -PI / 2.0 if side > 0.0 else PI / 2.0, vr)
			v.mood = "idle"
			villagers.append(v)
			group.add_child(v.root)
			colliders.circle(x, z, 0.35)

		# ============================================================ nature everywhere
		group.add_child(gb.mesh())
		_scatter(rng)
		_wildlife(rng)
		_apply_quality()
		Settings.on_change(_apply_quality)

	# ------------------------------------------------------------------ building helpers

	## How bright the campfire's OmniLight3D is for one unit of the original light's intensity.
	## (The sun here shines at 1.0 where the original's was 3.1, so the fire is turned
	## down by about the same amount; checked by eye against the original's camp.)
	const FIRE_ENERGY := 0.3

	func _keep(x: float, z: float, r: float) -> void:
		_keep_out.append_array([x, z, r])

	static func _mesh_node(mesh_: Mesh, material: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.rotation_order = EULER_ORDER_XYZ
		mi.mesh = mesh_
		mi.material_override = material
		return mi

	## Many copies of one shape (`list` holds a Transform3D for each). They are grouped
	## into bands along the road so the renderer can skip whole bands that are behind
	## the camera or far away.
	func _instanced(geo: Mesh, material: Material, list: Array, cast: bool = true, band: float = 70.0) -> Node3D:
		var grp := B.pivot()
		var buckets := {}
		for xf: Transform3D in list:
			var key := int(floor(xf.origin.z / band))
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(xf)
		for b: Array in buckets.values():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = geo
			mm.instance_count = b.size()
			for i in b.size():
				mm.set_instance_transform(i, b[i])
			var mi := MultiMeshInstance3D.new()
			mi.rotation_order = EULER_ORDER_XYZ
			mi.multimesh = mm
			mi.material_override = material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			grp.add_child(mi)
		return grp

	func _box_collider(cx: float, cz: float, w: float, d: float, yaw: float, r: float = 0.3) -> void:
		var c := cos(yaw)
		var s := sin(yaw)
		var pts := [[-w / 2.0, -d / 2.0], [w / 2.0, -d / 2.0], [w / 2.0, d / 2.0], [-w / 2.0, d / 2.0]]
		var world := []
		for p: Array in pts:
			var x: float = p[0]
			var z: float = p[1]
			world.append([cx + x * c + z * s, cz - x * s + z * c])
		for i in 4:
			var a: Array = world[i]
			var b: Array = world[(i + 1) % 4]
			colliders.seg(a[0], a[1], b[0], b[1], r)

	## HouseOpts `o`: see props.gd house().
	func _place_house(gb, x: float, z: float, yaw: float, o: Dictionary) -> void:
		gb.at(x, terrain.height(x, z) - 0.15, z, yaw, func(): P.house(gb, o))
		_box_collider(x, z, o.w, o.d, yaw, 0.35)

	## A post-and-rail fence along a list of points [[x, z], ...]. Low enough to jump.
	func _fence(gb, pts: Array, h: float) -> void:
		var t := terrain
		for i in pts.size() - 1:
			var ax: float = pts[i][0]
			var az: float = pts[i][1]
			var bx: float = pts[i + 1][0]
			var bz: float = pts[i + 1][1]
			var len_ := M.hypot(bx - ax, bz - az)
			var n := maxi(1, int(round(len_ / 2.3)))
			for k in n + 1:
				var u := float(k) / n
				var x := lerpf(ax, bx, u)
				var z := lerpf(az, bz, u)
				gb.box(0.14, h + 0.25, 0.14, C.wood_dark, x, t.height(x, z) + (h + 0.25) / 2.0 - 0.1, z, 0, atan2(bx - ax, bz - az))
				if k < n:
					var u2 := float(k + 1) / n
					var x2 := lerpf(ax, bx, u2)
					var z2 := lerpf(az, bz, u2)
					var y1 := t.height(x, z)
					var y2 := t.height(x2, z2)
					var seg_len := sqrt((x2 - x) * (x2 - x) + (z2 - z) * (z2 - z) + (y2 - y1) * (y2 - y1))
					var yaw := atan2(x2 - x, z2 - z)
					var pitch := -atan2(y2 - y1, M.hypot(x2 - x, z2 - z))
					for ry: float in [h, h * 0.52]:
						gb.box(0.07, 0.11, seg_len, C.wood if k % 2 else C.wood_light, (x + x2) / 2.0, (y1 + y2) / 2.0 + ry, (z + z2) / 2.0, pitch, yaw)
			colliders.seg(ax, az, bx, bz, 0.14, h + 0.08, "fence")

	func _sign(lines: Array, x: float, z: float, yaw: float, gb, width: float = 1.5, height: float = 0.62) -> void:
		var y := terrain.height(x, z)
		gb.at(x, y, z, yaw, func(): P.signpost(gb))
		var s := P.make_sign(lines, width, height)
		s.position = Vector3(x + sin(yaw) * 0.1, y + 1.85, z + cos(yaw) * 0.1)
		s.rotation.y = yaw
		group.add_child(s)
		colliders.circle(x, z, 0.16)

	func _add_checkpoint(gb, x: float, z: float, yaw: float, name_: String) -> void:
		var y := terrain.height(x, z)
		_keep(x, z, 3)
		gb.at(x, y, z, yaw, func(): P.shrine(gb))
		colliders.circle(x, z, 0.9)
		# A pennant that runs up the pole when the shrine is reached.
		var flag := B.pivot(x + cos(yaw) * 0.6 - sin(yaw) * 0.3, y + 1.2, z - sin(yaw) * 0.6 - cos(yaw) * 0.3, group)
		flag.rotation.y = yaw
		var cloth := B.shape("level1|pennant", PackedVector3Array([Vector3(0, 0.35, 0), Vector3(0, -0.35, 0), Vector3(1.0, 0, 0)]),
			B.mat(0xe2b84a, {"double": true, "emissive": 0x4a3a08}))
		cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flag.add_child(cloth)
		# Each lamp has a material of its own, because it lights up when its shrine is reached.
		var lamp_mat := StandardMaterial3D.new()
		lamp_mat.albedo_color = B.col(0x55504a)
		lamp_mat.roughness = 1.0
		lamp_mat.emission_enabled = true
		lamp_mat.emission = B.col(0x000000)
		var lamp := B.ball(0.13, lamp_mat, 0, 0, 0, 6, 4)
		lamp.position = Vector3(x + sin(yaw) * 0.3, y + 2.2, z + cos(yaw) * 0.3)
		group.add_child(lamp)
		# The road at this point tells us which way to face after a restart.
		var s := terrain.road_progress(x, z)
		var road := terrain.road_at(s)
		checkpoints.append({"x": road.x, "z": road.z, "yaw": atan2(road.dx, road.dz), "name": name_, "flag": flag, "lamp": lamp, "reached": false})

	func _add_apple(x: float, z: float, lift: float = 0.1, label: String = "Eat the apple") -> void:
		var g := B.pivot()
		B.add(g, [B.ball(0.13, B.mat(0xd6453c, {"rough": 0.5}), 0, 0, 0, 7, 5), B.cyl(0.012, 0.012, 0.09, B.mat(0x5a3a1c), 0, 0.14, 0, 4),
			B.box(0.09, 0.02, 0.05, B.mat(0x6f9a4a), 0.05, 0.16, 0)])
		var y := terrain.height(x, z) + lift + 0.04
		g.position = Vector3(x, y, z)
		g.rotation.z = 0.3
		group.add_child(g)
		interactables.append({"kind": "apple", "x": x, "y": y, "z": z, "r": 2.1, "obj": g, "used": false, "label": label})

	func _add_hay(x: float, z: float) -> void:
		var g := B.pivot()
		var m := B.ball(0.5, B.mat(C.hay), 0, 0.18, 0, 7, 5)
		m.scale = Vector3(1.3, 0.5, 1.1)
		g.add_child(m)
		var y := terrain.height(x, z)
		g.position = Vector3(x, y, z)
		group.add_child(g)
		interactables.append({"kind": "hay", "x": x, "y": y + 0.2, "z": z, "r": 2.3, "obj": g, "used": false, "label": "Eat some hay"})

	func _add_water(x: float, z: float) -> void:
		interactables.append({"kind": "water", "x": x, "y": terrain.height(x, z) + 0.6, "z": z, "r": 2.6, "obj": null, "used": false, "label": "Have a drink"})

	# ------------------------------------------------------------------ plants, rocks, wildlife

	## Is this spot outside every keep-out circle? (`free` in the original.)
	func _is_free(x: float, z: float, margin: float = 0.0) -> bool:
		var i := 0
		var n := _keep_out.size()
		while i < n:
			var dx := x - _keep_out[i]
			var dz := z - _keep_out[i + 1]
			if sqrt(dx * dx + dz * dz) < _keep_out[i + 2] + margin:
				return false
			i += 3
		return true

	## Where one plant or rock stands: on the ground at (x, z), sunk a little, turned
	## any way round, tilted a little, and a little taller or shorter than its width.
	func _place(rng: M.Rng, x: float, z: float, s: float, sink: float = 0.0, tilt: float = 0.06) -> Transform3D:
		var ex := rng.rr(-tilt, tilt)
		var ey := rng.f() * TAU
		var ez := rng.rr(-tilt, tilt)
		var sy := s * rng.rr(0.9, 1.15)
		return Transform3D(Basis.from_euler(Vector3(ex, ey, ez), EULER_ORDER_XYZ) * Basis.from_scale(Vector3(s, sy, s)), Vector3(x, terrain.height(x, z) - sink, z))

	func _scatter(rng: M.Rng) -> void:
		var t := terrain
		var min_x: float = BOUNDS.min_x
		var max_x: float = BOUNDS.max_x
		var min_z: float = BOUNDS.min_z
		var max_z: float = BOUNDS.max_z
		var village_x: float = VILLAGE.x
		var village_z: float = VILLAGE.z

		# Trees: a proper forest around the bandit pass, copses elsewhere.
		var rounds := []
		var pines := []
		for i in 3:
			rounds.append(P.tree_round(100 + i))
		for i in 3:
			pines.append(P.tree_pine(200 + i))
		var round_list := [[], [], []]
		var pine_list := [[], [], []]
		for i in 3600:
			var x := rng.rr(min_x, max_x)
			var z := rng.rr(min_z, max_z)
			var d := t.road_distance(x, z)
			var forest := M.sstep(330.0, 348.0, z) * (1.0 - M.sstep(438.0, 452.0, z))
			if d < (5.2 if forest > 0.5 else 8.0):
				continue
			if t.height(x, z) < WATER_LEVEL + 0.7:
				continue
			if not _is_free(x, z, 1.5):
				continue
			var clump := 0.5 if M.noise2(x * 0.035 + 5.0, z * 0.035) > 0.52 else 0.07
			var far := M.sstep(70.0, 110.0, d) * 0.5
			if rng.f() > maxf(maxf(forest * 0.92, clump), far):
				continue
			var use_pine := rng.f() < (0.72 if forest > 0.5 else 0.22)
			var k := int(floor(rng.f() * 3.0))
			var s := rng.rr(0.8, 1.35)
			(pine_list if use_pine else round_list)[k].append(_place(rng, x, z, s, 0.15))
			if d < 70.0:
				colliders.circle(x, z, 0.42)
		for i in 3:
			group.add_child(_instanced(rounds[i], B.sway_scenery(), round_list[i]))
		for i in 3:
			group.add_child(_instanced(pines[i], B.sway_scenery(), pine_list[i]))

		# Bushes and rocks.
		var bushes := []
		for i in 2:
			bushes.append(P.bush(400 + i))
		var bush_list := [[], []]
		var rocks := []
		for i in 3:
			rocks.append(P.rock(500 + i))
		var rock_list := [[], [], []]
		for i in 900:
			var x := rng.rr(min_x, max_x)
			var z := rng.rr(min_z, max_z)
			var d := t.road_distance(x, z)
			if d < 4.5 or not _is_free(x, z, 1.0) or t.height(x, z) < WATER_LEVEL + 0.3:
				continue
			if rng.f() < 0.6:
				if rng.f() > 0.55:
					continue
				var k := int(floor(rng.f() * 2.0))
				var s := rng.rr(0.7, 1.3)
				bush_list[k].append(_place(rng, x, z, s, 0.05))
				if d < 60.0:
					colliders.circle(x, z, 0.5, 1.0)
			else:
				var s := rng.rr(0.35, 1.2)
				var k := int(floor(rng.f() * 3.0))
				rock_list[k].append(_place(rng, x, z, s, s * 0.15, 0.3))
				if d < 60.0 and s > 0.55:
					colliders.circle(x, z, s * 0.85, 99.0 if s > 0.9 else 0.8)
		for i in 2:
			group.add_child(_instanced(bushes[i], B.sway_scenery(), bush_list[i]))
		for i in 3:
			group.add_child(_instanced(rocks[i], B.scenery_mat(), rock_list[i]))

		# Grass tufts near where the player actually rides.
		var grass_list: Array = []
		for i in 40000:
			if grass_list.size() >= 16000:
				break
			var s := rng.f() * t.path_length
			var road := t.road_at(s)
			var road_x: float = road.x
			var road_z: float = road.z
			var road_dx: float = road.dx
			var road_dz: float = road.dz
			var side := -1.0 if rng.f() < 0.5 else 1.0
			var reach := rng.rr(2.6, 48.0)
			var off := side * reach * sqrt(rng.f())
			var x := road_x + road_dz * off + rng.rr(-2.0, 2.0)
			var z := road_z - road_dx * off + rng.rr(-2.0, 2.0)
			if t.road_distance(x, z) < 2.3 or t.height(x, z) < WATER_LEVEL + 0.25:
				continue
			if M.hypot(x - village_x, z - village_z) < 27.0:
				continue
			if M.noise2(x * 0.12, z * 0.12) < 0.3:
				continue
			var gs := rng.rr(0.9, 1.9)
			grass_list.append(_place(rng, x, z, gs, 0.02, 0.15))
		_grass = _instanced(P.grass_tuft(), B.sway_grass(), grass_list, false, 45.0)
		group.add_child(_grass)

		# Flowers in drifts.
		var palette := [0xffffff, 0xf2d04a, 0xe2557a, 0x9a7ad8, 0xf29a3a]
		var flower_list := []
		for c in palette:
			flower_list.append([])
		var flower_count := 0
		for i in 9000:
			if flower_count >= 1600:
				break
			var x := rng.rr(-70.0, 80.0)
			var z := rng.rr(-40.0, 560.0)
			var d := t.road_distance(x, z)
			if d < 2.6 or d > 50.0 or t.height(x, z) < WATER_LEVEL + 0.3:
				continue
			var n := M.noise2(x * 0.07 + 30.0, z * 0.07)
			if n < 0.62:
				continue
			if M.hypot(x - village_x, z - village_z) < 27.0:
				continue
			# Drifts of one colour, with the odd stray.
			var k: int
			if rng.f() < 0.2:
				k = int(floor(rng.f() * palette.size()))
			else:
				k = int(floor(M.noise2(x * 0.03, z * 0.03 + 9.0) * palette.size() * 0.999))
			var fs := rng.rr(0.9, 1.5)
			flower_list[k].append(_place(rng, x, z, fs, 0.0, 0.2))
			flower_count += 1
		for i in palette.size():
			group.add_child(_instanced(P.flower(palette[i]), B.sway_grass(), flower_list[i], false))

		# Reeds along the water's edge.
		var reed_list: Array = []
		for i in 3000:
			if reed_list.size() >= 320:
				break
			var x := rng.rr(-120.0, 120.0)
			var z := TerrainM.river_z(x) + rng.rr(-11.0, 11.0)
			var h := t.height(x, z)
			if h > WATER_LEVEL + 0.25 or h < WATER_LEVEL - 0.3:
				continue
			if absf(x) < 5.0 or absf(x - FORD_X) < 6.0:
				continue
			var rs := rng.rr(0.8, 1.3)
			reed_list.append(_place(rng, x, z, rs, 0.05, 0.1))
		group.add_child(_instanced(P.reed(), B.sway_grass(), reed_list, false))

	func _wildlife(rng: M.Rng) -> void:
		# The right-hand wings are the left-hand ones mirrored (the original flips them with a scale of -1).
		var wing_l := PackedVector3Array([Vector3(0, 0, 0.06), Vector3(0, 0, -0.06), Vector3(0.12, 0, 0)])
		var wing_r := PackedVector3Array([Vector3(0, 0, 0.06), Vector3(0, 0, -0.06), Vector3(-0.12, 0, 0)])
		var cols := [0xf2d04a, 0xffffff, 0xf29a3a, 0x9ac4f2]
		for i in 16:
			var s := rng.rr(10.0, terrain.path_length - 30.0)
			var road := terrain.road_at(s)
			var off := rng.rr(-14.0, 14.0)
			var m := B.mat(M.pick(cols, rng), {"double": true})
			var obj := B.pivot()
			var wl := B.shape("level1|butterfly_l", wing_l, m)
			var wr := B.shape("level1|butterfly_r", wing_r, m)
			wl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			B.add(obj, [wl, wr])
			group.add_child(obj)
			var ph := rng.f() * 10.0
			var r := rng.rr(1.5, 4.0)
			_butterflies.append({"obj": obj, "wl": wl, "wr": wr, "cx": road.x + road.dz * off, "cz": road.z - road.dx * off, "ph": ph, "r": r})
		var bird_l := PackedVector3Array([Vector3(0, 0, 0.25), Vector3(0, 0, -0.2), Vector3(1.1, 0, -0.1)])
		var bird_r := PackedVector3Array([Vector3(0, 0, 0.25), Vector3(0, 0, -0.2), Vector3(-1.1, 0, -0.1)])
		var bird_m := B.mat(0x2f3540, {"double": true})
		for i in 9:
			var obj := B.pivot()
			var wl := B.shape("level1|bird_l", bird_l, bird_m)
			var wr := B.shape("level1|bird_r", bird_r, bird_m)
			wl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			B.add(obj, [wl, wr, B.box(0.12, 0.1, 0.5, bird_m, 0, 0, 0.05)])
			group.add_child(obj)
			var flock := int(i / 3.0)
			_birds.append({"obj": obj, "wl": wl, "wr": wr, "cx": [20.0, -30.0, 40.0][flock], "cz": [120.0, 300.0, 470.0][flock],
				"ph": flock * 2.0 + (i % 3) * 0.25, "r": 45.0 + (i % 3) * 5.0, "h": 38.0 + flock * 8.0 + (i % 3) * 1.5})

	func _apply_quality() -> void:
		if _grass == null:
			return
		var q: String = Settings.values.quality
		var keep := 1.0 if q == "high" else (0.5 if q == "medium" else 0.15)
		for m: MultiMeshInstance3D in _grass.get_children():
			m.multimesh.visible_instance_count = int(floor(m.multimesh.instance_count * keep))
		_fire_light.visible = q != "low"

	# ------------------------------------------------------------------ ground queries

	func _deck_height(z: float) -> float:
		var dz := absf(z - bridge_z)
		var end := terrain.height(0.0, z)
		return lerpf(DECK_Y, maxf(end, WATER_LEVEL + 0.5), M.sstep(7.5, BRIDGE_HALF, dz))

	## Is there bridge deck under this point (and is the body high enough to be on it)?
	func on_bridge(x: float, z: float, y: float) -> bool:
		var dz := absf(z - bridge_z)
		if absf(x) > BRIDGE_W + 0.25 or dz > BRIDGE_HALF or dz < GAP_HALF:
			return false
		return y >= _deck_height(z) - 0.75

	## Height of whatever is underfoot: bridge planks or the land.
	func ground_at(x: float, z: float, y: float) -> float:
		var land := terrain.height(x, z)
		if on_bridge(x, z, y):
			return maxf(land, _deck_height(z))
		return land

	## "wood" on the bridge, otherwise whatever the land is made of.
	func surface_at(x: float, z: float, y: float) -> String:
		if on_bridge(x, z, y):
			return "wood"
		return terrain.surface(x, z)

	## True while a windmill sail is sweeping low enough to hit a rider.
	func blade_low() -> bool:
		for i in 4:
			# Blade i points along (sin, cos) of its angle; "down" is angle PI.
			var a := fmod(windmill_angle + (float(i) / 4.0) * TAU, TAU)
			if absf(a - PI) < 0.42:
				return true
		return false

	# ------------------------------------------------------------------ changes during play

	func open_gate(dir: float) -> bool:
		if gate.open:
			return false
		gate.open = true
		gate.collider.enabled = false
		gate.vel = 7.0 * dir
		return true

	func break_barricade() -> bool:
		if barricade.broken:
			return false
		barricade.broken = true
		barricade.collider.enabled = false
		barricade.group.visible = false
		var y: float = terrain.height(barricade.x, barricade.z) + 1.0
		for dx: float in [-3.0, -1.0, 1.0, 3.0]:
			particles.splinters(barricade.x + dx, y, barricade.z, 14)
		return true

	func reach_checkpoint(i: int) -> bool:
		if i < 0 or i >= checkpoints.size():
			return false
		var c: Dictionary = checkpoints[i]
		if c.reached:
			return false
		c.reached = true
		if c.lamp:
			var m: StandardMaterial3D = c.lamp.material_override
			m.emission = B.col(0xffb84a)
			m.albedo_color = B.col(0xffe2a0)
		return true

	## Put the world back the way it was for a restart from a checkpoint.
	func reset(from_checkpoint: int) -> void:
		for it: Dictionary in interactables:
			it.used = false
			if it.obj:
				it.obj.visible = true
		scarecrow.restore()
		for b in bandits:
			b.reset()
		barricade.broken = false
		barricade.collider.enabled = true
		barricade.group.visible = true
		if from_checkpoint <= 0:
			gate.open = false
			gate.collider.enabled = true
			gate.swing = 0.0
			gate.vel = 0.0
			for c: Dictionary in checkpoints:
				c.reached = false
				if c.lamp:
					var m: StandardMaterial3D = c.lamp.material_override
					m.emission = B.col(0x000000)
					m.albedo_color = B.col(0x55504a)
		for v in villagers:
			v.mood = "idle"
		farmer.mood = "idle"

	func update(dt: float, time: float) -> void:
		terrain.update(time)
		# Windmill turns steadily; it is not trying to hurt anyone.
		windmill_angle = fmod(windmill_angle + dt * 0.75, TAU)
		windmill_blades.rotation.z = -windmill_angle

		# Gate swings open on a spring and settles.
		var g := gate
		if g.open:
			var swing: float = g.swing
			var vel: float = g.vel
			vel += ((1.75 if swing > 0.0 else -1.75) - swing) * 9.0 * dt - vel * 2.2 * dt
			g.vel = vel
			g.swing = clampf(swing + vel * dt, -2.1, 2.1)
		else:
			g.swing = 0.0
		var gate_pivot: Node3D = g.pivot
		gate_pivot.rotation.y = g.swing

		# Pennants run up the pole at reached shrines.
		for c: Dictionary in checkpoints:
			var flag: Node3D = c.flag
			if flag == null:
				continue
			var want := 3.2 if c.reached else 1.2
			var base := terrain.height(flag.position.x, flag.position.z)
			flag.position.y += (base + want - flag.position.y) * minf(1.0, dt * 2.5)
			flag.rotation.y += sin(time * 2.3 + c.x) * 0.004
			flag.scale.x = 1.0 + sin(time * 5.0 + c.z) * 0.06

		# Campfire.
		for i in _flames.size():
			var f: MeshInstance3D = _flames[i]
			var k := 1.0 + sin(time * (9.0 + i * 3.1) + i) * 0.18 + sin(time * 23.0 + i * 2.0) * 0.08
			f.scale = Vector3(1.0, k, 1.0)
			f.rotation.y = time * (1.0 + i)
		_fire_light.light_energy = (13.0 + sin(time * 11.0) * 2.0 + sin(time * 27.0) * 1.2) * FIRE_ENERGY
		if randf() < dt * 5.0:
			particles.emit(5.5, _fire_light.position.y, 386.0, {
				"count": 1, "colors": [0xffb347, 0xff7a1a], "speed": [0.6, 1.6], "spread": 0.3, "dir": [0, 1, 0], "size": [0.03, 0.06], "life": [0.6, 1.3], "gravity": -1.5, "drag": 0.8, "glow": true,
			})

		for b: Dictionary in _butterflies:
			var ph: float = b.ph
			var r: float = b.r
			var a := time * 0.5 + ph
			var x: float = b.cx + cos(a) * r + sin(a * 2.3) * 0.8
			var z: float = b.cz + sin(a * 1.3) * r
			var obj: Node3D = b.obj
			obj.position = Vector3(x, terrain.height(x, z) + 0.7 + sin(time * 2.0 + ph) * 0.35, z)
			obj.rotation.y = -a * 1.3
			var flap := sin(time * 22.0 + ph) * 1.1
			var wl: Node3D = b.wl
			var wr: Node3D = b.wr
			wl.rotation.z = flap
			wr.rotation.z = -flap
		for b: Dictionary in _birds:
			var ph: float = b.ph
			var r: float = b.r
			var a := time * 0.16 + ph
			var obj: Node3D = b.obj
			obj.position = Vector3(b.cx + cos(a) * r, b.h + sin(a * 3.0) * 2.0, b.cz + sin(a) * r)
			obj.rotation.y = -a
			var flap := sin(time * 5.0 + ph * 7.0) * 0.6
			var wl: Node3D = b.wl
			var wr: Node3D = b.wr
			wl.rotation.z = flap
			wr.rotation.z = -flap
