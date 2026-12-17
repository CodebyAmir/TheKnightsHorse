# Things the events of Chapter One are played with: the hen pen at the farm, the bell at
# the windmill door (and the strip of ground that says when the sails are clear), the
# take-off line and the stages of damage of the brigands' barricade, and the stars that
# circle over a brigand who has just missed.
# They are added to the level after everything it builds itself, by the game.
# Use as:  const SetpiecesM = preload("res://scripts/world/setpieces.gd")
#          var sets = SetpiecesM.Setpieces.new(level)
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const P = preload("res://scripts/world/props.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")

const C = P.C
const WINDMILL = TerrainM.WINDMILL

## The hen pen in the farmyard. Its gate is the gap in the east side.
const PEN := {"x0": -21.5, "x1": -15.5, "z0": 77.0, "z1": 84.0, "gate_z0": 80.0, "gate_z1": 83.0}
## Where the bell hangs, and the middle of the lane under the sails that passes it.
const BELL := {"x": 35.0, "z": 150.0}
const LANE_X := 35.2
## The part of the lane the sails sweep: x from the sail plane, z from the mill door.
const SWEEP := {"x0": 34.2, "x1": 36.4, "half": 2.6}
## Where to line up for the run (south of the door) and where it ends.
const RUNUP_Z := 143.5
## Paces before the barricade where a galloping horse should leave the ground.
const TAKEOFF := 5.4
## Kicks it takes to bring the barricade down.
const BARRICADE_KICKS := 3
const SAIL_REACH := 5.7


class Setpieces:
	var group: Node3D = B.pivot()
	var level
	var bell: Node3D
	var bell_swing := 0.0
	var bell_vel := 0.0
	var cue: MeshInstance3D
	var cue_mat: StandardMaterial3D
	var cue_state := ""
	var shadow: MeshInstance3D
	var shadow_mat: StandardMaterial3D
	var stars: Node3D
	var _stages: Array = []
	var _stage := 0
	var _creak_side := 0

	func _init(level_) -> void:
		level = level_
		var t = level.terrain
		var gb := B.GeoBuilder.new(97)
		_build_pen(gb, t)
		_build_mill(gb, t)
		_build_barricade(gb, t)
		group.add_child(gb.mesh())
		_build_stars()
		level.group.add_child(group)

	# ------------------------------------------------------------------ the farm

	func _build_pen(gb, t) -> void:
		var x0: float = PEN.x0
		var x1: float = PEN.x1
		var z0: float = PEN.z0
		var z1: float = PEN.z1
		var g0: float = PEN.gate_z0
		var g1: float = PEN.gate_z1
		# Rails all round, with the gap for the gate, and a wing to steer hens in.
		level._fence(gb, [[x1, g0], [x1, z0], [x0, z0], [x0, z1], [x1, z1], [x1, g1]], 0.9)
		level._fence(gb, [[x1, g1], [x1 + 2.4, g1 + 1.5]], 0.9)
		# The gate itself, standing open against the wing.
		var gy: float = t.height(x1, g1)
		gb.at(x1 + 0.1, gy, g1 - 0.05, 2.15, func():
			var len_ := 2.7
			gb.box(len_, 0.1, 0.07, C.wood, len_ / 2.0, 0.85, 0)
			gb.box(len_, 0.1, 0.07, C.wood, len_ / 2.0, 0.5, 0)
			gb.box(len_, 0.1, 0.07, C.wood, len_ / 2.0, 0.18, 0)
			gb.box(0.09, 0.8, 0.07, C.wood, len_, 0.5, 0)
			gb.box(len_ + 0.1, 0.08, 0.06, C.wood_light, len_ / 2.0, 0.5, 0.02, 0, 0, atan2(0.66, len_)))
		# Straw underfoot, a coop in the corner and a water dish: a place a hen would choose.
		for i in 9:
			var sx := lerpf(x0 + 0.9, x1 - 0.9, gb.rng.f())
			var sz := lerpf(z0 + 0.9, z1 - 0.9, gb.rng.f())
			gb.cyl(0.9, 1.0, 0.05, C.hay, sx, t.height(sx, sz) + 0.02, sz, 7)
		var cx := x0 + 1.3
		var cz := z0 + 1.2
		gb.at(cx, t.height(cx, cz), cz, 0.0, func():
			gb.box(1.5, 0.9, 1.2, C.plank, 0, 0.6, 0)
			gb.roof(1.8, 0.55, 1.5, C.thatch, 0, 1.05, 0)
			gb.box(0.4, 0.45, 0.05, 0x2b211a, 0.3, 0.4, 0.61)
			gb.box(0.5, 0.06, 0.9, C.wood_light, 0.3, 0.09, 1.0, 0.35)
			for lx: float in [-0.6, 0.6]:
				for lz: float in [-0.45, 0.45]:
					gb.box(0.09, 0.3, 0.09, C.wood_dark, lx, 0.15, lz))
		level.colliders.circle(cx, cz, 0.85)
		gb.cyl(0.32, 0.26, 0.12, C.iron, x0 + 1.0, t.height(x0 + 1.0, z1 - 1.0) + 0.06, z1 - 1.0, 8)
		var board := P.make_sign(["HENS", "walk, don’t run"], 1.25, 0.5, {"bg": "#c9a468"})
		board.position = Vector3(x1 + 0.12, t.height(x1, g0) + 1.25, g0 - 0.75)
		board.rotation.y = PI / 2.0
		group.add_child(board)

	# ------------------------------------------------------------------ the windmill

	func _build_mill(gb, t) -> void:
		var wz: float = WINDMILL.z
		var bx: float = BELL.x
		var by: float = t.height(LANE_X, wz)
		# A post west of the lane with an arm reaching over it; the bell hangs from the end.
		var px := bx - 1.7
		gb.cyl(0.09, 0.12, 3.7, C.wood_dark, px, t.height(px, wz) + 1.8, wz, 6)
		gb.box(2.0, 0.11, 0.11, C.wood_dark, px + 0.9, by + 3.45, wz)
		gb.box(1.0, 0.08, 0.08, C.wood, px + 0.42, by + 3.05, wz, 0, 0, 0.75)
		bell = B.pivot(bx, by + 3.38, wz, group)
		var brass := B.mat(0xd9a93a, {"metal": 0.7, "rough": 0.35})
		B.add(bell, [B.cyl(0.015, 0.015, 0.3, B.mat(0x3a3028), 0, -0.15, 0, 4), B.cyl(0.1, 0.27, 0.36, brass, 0, -0.46, 0, 10),
			B.cyl(0.27, 0.3, 0.05, brass, 0, -0.66, 0, 10), B.ball(0.07, B.mat(0x4a3a20, {"metal": 0.5}), 0, -0.7, 0, 6, 4)])
		# A painted heart on a board under the arm, so there is no doubt what he means.
		var heart := P.make_sign(["RING FOR", "FLOUR"], 0.95, 0.5, {"bg": "#8c2f39", "fg": "#f3dfa8", "border": "#e2b84a"})
		heart.position = Vector3(px + 0.12, t.height(px, wz) + 1.7, wz)
		heart.rotation.y = -PI / 2.0
		group.add_child(heart)

		# Flags at both ends of the lane: where the run starts and where it is over.
		for end: float in [-1.0, 1.0]:
			var fz := wz + end * (wz - RUNUP_Z)
			for side: float in [-1.0, 1.0]:
				var fx := LANE_X + side * 1.5
				var fy: float = t.height(fx, fz)
				gb.cyl(0.035, 0.045, 1.5, C.wood_light, fx, fy + 0.75, fz, 5)
				gb.box(0.03, 0.26, 0.44, C.red if end < 0.0 else 0xf2ead8, fx, fy + 1.34, fz + 0.24)

		# The strip of ground the sails sweep. It changes colour: see update().
		cue_mat = _flat_mat(Color(0.3, 0.8, 0.35, 0.5))
		cue = _patch(t, SWEEP.x0, SWEEP.x1, wz - SWEEP.half, wz + SWEEP.half, 3, 6, 0.07, cue_mat)
		group.add_child(cue)
		# And the shadow of the sail that is coming down.
		shadow_mat = _flat_mat(Color(0.05, 0.04, 0.03, 0.0))
		shadow = _patch(null, -1.5, 1.5, -0.55, 0.55, 1, 1, 0.0, shadow_mat)
		group.add_child(shadow)

	static func _flat_mat(c: Color) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = c
		return m

	## A flat sheet of triangles; laid over the ground if a terrain is given.
	static func _patch(t, x0: float, x1: float, z0: float, z1: float, nx: int, nz: int, lift: float, m: Material) -> MeshInstance3D:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in nx:
			for k in nz:
				var xa := lerpf(x0, x1, float(i) / nx)
				var xb := lerpf(x0, x1, float(i + 1) / nx)
				var za := lerpf(z0, z1, float(k) / nz)
				var zb := lerpf(z0, z1, float(k + 1) / nz)
				var quad := [Vector3(xa, 0, za), Vector3(xb, 0, za), Vector3(xb, 0, zb), Vector3(xa, 0, zb)]
				if t != null:
					for q in 4:
						quad[q].y = t.height(quad[q].x, quad[q].z) + lift
				for q: int in [0, 2, 1, 0, 3, 2]:
					st.set_normal(Vector3.UP)
					st.add_vertex(quad[q])
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return mi

	## Is the swept part of the lane dangerous right now? (A sail is passing the bottom.)
	func sweep_live() -> bool:
		return level.blade_low()

	## Seconds until the next sail comes down into the lane (0 while one is there).
	func sweep_in() -> float:
		var best := 99.0
		for i in 4:
			var a := fmod(level.windmill_angle + (float(i) / 4.0) * TAU, TAU)
			if absf(a - PI) < 0.42:
				return 0.0
			var to := fposmod(PI - 0.42 - a, TAU)
			best = minf(best, to)
		return best / maxf(level.windmill_rate, 0.01)

	func ring_bell() -> void:
		bell_vel = 7.5

	# ------------------------------------------------------------------ the barricade

	func _build_barricade(gb, t) -> void:
		var bar: Dictionary = level.barricade
		# Low enough for a galloping horse to clear, if it takes off in the right place.
		bar.collider.h = 1.3
		# The take-off line: pale stones across the road, a flag at each end.
		var tz: float = bar.z - TAKEOFF
		for i in 9:
			var sx: float = bar.x - 2.6 + i * 0.65
			gb.blob(0.13 + gb.rng.f() * 0.05, 0xe8e2d0, sx, t.height(sx, tz) + 0.04, tz + (gb.rng.f() - 0.5) * 0.2, 0, 1.2, 0.5, 1.0)
		for side: float in [-1.0, 1.0]:
			var fx: float = bar.x + side * 3.2
			var fy: float = t.height(fx, tz)
			gb.cyl(0.035, 0.045, 1.5, C.wood_light, fx, fy + 0.75, tz, 5)
			gb.box(0.44, 0.26, 0.03, 0xf2ead8, fx - side * 0.24, fy + 1.34, tz)
		# What is left of it after one kick, and after two.
		_stages = [bar.group.get_child(0)]
		for stage in [1, 2]:
			var g := B.GeoBuilder.new(61 + stage)
			var standing: Array = [-3.2, 3.2] if stage == 1 else [3.2]
			for x: float in standing:
				g.box(0.16, 2.0, 0.16, C.wood_dark, x, 0.85, 0.05, 0.55)
				g.box(0.16, 2.0, 0.16, C.wood_dark, x, 0.85, -0.05, -0.55)
			var fallen: Array = [0.0] if stage == 1 else [0.0, -3.2]
			for x: float in fallen:
				g.box(0.16, 2.0, 0.16, C.wood_dark, x + 0.3, 0.1, 0.9, PI / 2.0, 0.5)
				g.box(0.16, 2.0, 0.16, C.wood_dark, x - 0.2, 0.12, 1.1, PI / 2.0, -0.8)
			if stage == 1:
				g.cyl(0.14, 0.14, 7.6, C.trunk, 0, 1.0, 0, 6, 0, 0, PI / 2.0 + 0.06)
				g.cyl(0.12, 0.12, 7.4, C.trunk, 0, 0.6, 0.3, 6, 0, 0, PI / 2.0)
			else:
				g.cyl(0.14, 0.14, 7.6, C.trunk, 0.2, 0.62, 0.15, 6, 0, 0.1, PI / 2.0 + 0.16)
				g.cyl(0.12, 0.12, 7.4, C.trunk, -0.3, 0.14, 0.9, 6, 0, -0.22, PI / 2.0)
			for i in (5 if stage == 1 else 3):
				g.cone(0.07, 0.5, C.wood_light, -2.4 + i * 1.6, 1.0 if stage == 1 else 0.6, 0.3, 5, 1.2 + stage * 0.3)
			var mi: MeshInstance3D = g.mesh()
			mi.visible = false
			bar.group.add_child(mi)
			_stages.append(mi)

	## Show the barricade with this many kicks in it (0 = whole).
	func set_barricade_stage(n: int) -> void:
		_stage = clampi(n, 0, _stages.size() - 1)
		for i in _stages.size():
			_stages[i].visible = i == _stage

	# ------------------------------------------------------------------ the stars

	func _build_stars() -> void:
		stars = B.pivot(0, 0, 0, group)
		var gold := B.mat(0xffd84a, {"emissive": 0xa87a00})
		for i in 3:
			var a := float(i) / 3.0 * TAU
			var s := B.pivot(cos(a) * 0.5, 0, sin(a) * 0.5, stars)
			var p1 := B.cone(0.1, 0.2, gold, 0, 0.08, 0, 4)
			var p2 := B.cone(0.1, 0.2, gold, 0, -0.08, 0, 4)
			p2.rotation.x = PI
			B.add(s, [p1, p2])
		stars.visible = false

	## Put the circling stars over a head (or hide them with null).
	func show_stars(at) -> void:
		if at == null:
			stars.visible = false
			return
		stars.visible = true
		stars.position = at

	# ------------------------------------------------------------------ every frame

	func reset() -> void:
		set_barricade_stage(0)
		bell_swing = 0.0
		bell_vel = 0.0
		stars.visible = false

	## `near_mill`: the horse is close enough to see and hear the sails.
	func update(dt: float, time: float, near_mill: bool) -> void:
		if stars.visible:
			stars.rotation.y = time * 5.0
		if bell_vel != 0.0 or bell_swing != 0.0:
			bell_vel += -bell_swing * 60.0 * dt - bell_vel * 1.6 * dt
			bell_swing += bell_vel * dt
			if absf(bell_swing) < 0.002 and absf(bell_vel) < 0.02:
				bell_swing = 0.0
				bell_vel = 0.0
			bell.rotation.x = bell_swing
		cue.visible = near_mill
		shadow.visible = near_mill
		if not near_mill:
			return
		# Red while a sail is in the lane, amber just before, green when it is clear.
		var wait := sweep_in()
		var state := "red" if wait <= 0.0 else ("amber" if wait < 0.4 else "green")
		if state != cue_state:
			cue_state = state
			match state:
				"red": cue_mat.albedo_color = Color(0.92, 0.16, 0.1, 0.62)
				"amber": cue_mat.albedo_color = Color(1.0, 0.72, 0.15, 0.6)
				_: cue_mat.albedo_color = Color(0.3, 0.82, 0.35, 0.5)
		# The lowest sail throws its shadow across the lane where its tip is.
		var low := 9.0
		var dz := 0.0
		for i in 4:
			var a := fmod(level.windmill_angle + (float(i) / 4.0) * TAU, TAU)
			if absf(a - PI) < absf(low):
				low = a - PI
				dz = sin(a) * SAIL_REACH
		var k := M.clamp01(1.0 - absf(low) / 0.95)
		shadow_mat.albedo_color.a = 0.5 * k
		var sz: float = WINDMILL.z + dz
		shadow.position = Vector3(LANE_X + 0.1, level.terrain.height(LANE_X, sz) + 0.1, sz)
