# Sir Osric the Unhesitating: brave, loud, and wrong about most things.
# Use as:  const KnightM = preload("res://scripts/actors/knight.gd")
#
# KnightWorld (the `world` given to update / throw_off): anything with
#   scene (Node3D), terrain (has height(x, z)), horse (actors/horse.gd Horse),
#   horse_speed (Callable returning the horse's speed)
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const HumanoidM = preload("res://scripts/actors/humanoid.gd")

const STEEL := 0xb7bcc8
const STEEL_DARK := 0x8a909e
const BURGUNDY := 0x8c2f39
const GOLD := 0xe2b84a
const PLUME := 0xd8402f
const LEATHER := 0x5b3a22

# RideMode: 'idle' | 'scan' | 'point' | 'cheer' | 'swing' | 'scold' | 'flinch' | 'pat' | 'sulk'
# KnightState: 'riding' | 'thrown' | 'dazed' | 'returning' | 'mounting'


## World position of a node, also when it is not (yet) inside the scene tree.
static func _world_pos(n: Node3D) -> Vector3:
	if n.is_inside_tree():
		return n.global_position
	var xf := n.transform
	var p = n.get_parent()
	while p is Node3D:
		xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf.origin


## An eight-sided gem (three.js OctahedronGeometry, detail 0).
static func _octa_tris(r: float) -> PackedVector3Array:
	var px := Vector3(r, 0, 0)
	var nx := Vector3(-r, 0, 0)
	var py := Vector3(0, r, 0)
	var ny := Vector3(0, -r, 0)
	var pz := Vector3(0, 0, r)
	var nz := Vector3(0, 0, -r)
	return B._orient(PackedVector3Array([
		px, py, pz, pz, py, nx, nx, py, nz, nz, py, px,
		px, pz, ny, pz, nx, ny, nx, nz, ny, nz, px, ny]))


class Knight:
	const Self_ = preload("res://scripts/actors/knight.gd")

	var h := HumanoidM.Humanoid.new({"skin": 0xe8b996, "top": STEEL, "bottom": STEEL, "shoes": STEEL, "bare": true})
	var root: Node3D
	var state := "riding"
	var mode := "idle"
	## Where he is pointing, relative to the horse's nose (+ = left).
	var aim := 0.0
	## 0..1 while a line of dialogue is being shouted.
	var talking := 0.0

	var helm: Node3D
	var plume: Array[Node3D] = []
	var cape: Array[Node3D] = []
	var stars: Node3D
	var star_meshes: Array[Node3D] = []
	var pieces: Array[Node3D] = []
	var seat := M.Spring.new(230, 9)
	var cape_spring := M.Spring.new(40, 6)
	var plume_spring := M.Spring.new(70, 6)
	var prev_mount_y := 0.0
	var prev_vel := 0.0
	var time := 0.0
	var mode_t := 0.0
	var state_t := 0.0
	var vel := Vector3.ZERO
	var spin := 0.0
	var yaw := 0.0
	var walk_phase := 0.0
	var mount_from := Vector3.ZERO
	var was_down := false

	# Events for the game to hang sound, dust and dialogue on (Callables or null).
	var on_land = null
	var on_stand_up = null
	var on_mounted = null
	## Callable(power: float)
	var on_seat_bump = null

	## Whinny: he hurries.
	var hurry := 0.0

	func _init() -> void:
		root = h.root
		var steel := B.mat(STEEL, {"metal": 0.75, "rough": 0.34})
		var steel_dark := B.mat(STEEL_DARK, {"metal": 0.7, "rough": 0.4})
		var cloth := B.mat(BURGUNDY)
		var gold := B.mat(GOLD, {"metal": 0.65, "rough": 0.35})
		var leather := B.mat(LEATHER)
		var skin := B.mat(0xe8b996)

		# ---- torso: breastplate, tabard with the family crest, belt and skirt plates
		var plate := B.cyl(0.25, 0.23, 0.5, steel, 0, 0.26, 0, 9)
		plate.scale.z = 0.82
		var belly := B.ball(0.235, steel, 0, 0.14, 0.03, 8, 6)
		belly.scale = Vector3(1, 0.9, 0.9)
		var gorget := B.cyl(0.13, 0.2, 0.1, steel_dark, 0, 0.53, 0, 8)
		var tabard := B.box(0.3, 0.56, 0.03, cloth, 0, 0.19, 0.215)
		var tabard_back := B.box(0.3, 0.5, 0.03, cloth, 0, 0.22, -0.2)
		# Crest: a golden turnip. It is a noble vegetable.
		var turnip := B.ball(0.06, gold, 0, 0.27, 0.235, 6, 5)
		turnip.scale = Vector3(1, 1.15, 0.3)
		var leaf := B.box(0.03, 0.08, 0.02, B.mat(0x6f9a4a), 0, 0.36, 0.235)
		var belt := B.cyl(0.245, 0.245, 0.06, leather, 0, 0.03, 0, 9)
		belt.scale.z = 0.84
		var buckle := B.box(0.07, 0.07, 0.03, gold, 0, 0.03, 0.21)
		B.add(h.torso, [plate, belly, gorget, tabard, tabard_back, turnip, leaf, belt, buckle])
		for i in 6:
			var a := (float(i) / 6.0) * PI * 2.0 + 0.52
			var tasset := B.box(0.17, 0.2, 0.04, steel_dark, sin(a) * 0.22, -0.06, cos(a) * 0.18)
			tasset.rotation.y = a
			h.hips.add_child(tasset)
		h.hips.add_child(B.box(0.34, 0.16, 0.24, steel_dark, 0, 0, 0))

		# ---- head: a face he is proud of, under a helm he cannot see out of
		h.head.add_child(B.ball(0.15, skin, 0, 0.13, 0, 8, 6))
		var tash := B.mat(0xc9722f)
		var tash_l := B.box(0.13, 0.045, 0.05, tash, 0.07, 0.07, 0.14)
		tash_l.rotation.z = -0.35
		var tash_r := B.box(0.13, 0.045, 0.05, tash, -0.07, 0.07, 0.14)
		tash_r.rotation.z = 0.35
		var eye_m := B.mat(0x2a211c)
		B.add(h.head, [tash_l, tash_r, B.box(0.05, 0.06, 0.05, skin, 0, 0.115, 0.15),
			B.ball(0.021, eye_m, 0.055, 0.165, 0.135, 4, 3), B.ball(0.021, eye_m, -0.055, 0.165, 0.135, 4, 3),
			B.box(0.07, 0.022, 0.03, tash, 0.058, 0.205, 0.135), B.box(0.07, 0.022, 0.03, tash, -0.058, 0.205, 0.135)])

		helm = B.pivot(0, 0.13, 0, h.head)
		var bucket := B.cyl(0.2, 0.19, 0.36, steel, 0, 0.02, 0, 10)
		var top := B.cyl(0.12, 0.2, 0.07, steel, 0, 0.235, 0, 10)
		var slit := B.box(0.27, 0.035, 0.05, B.mat(0x15120f), 0, 0.045, 0.165)
		var ridge := B.box(0.035, 0.36, 0.04, gold, 0, 0.02, 0.19)
		var brim := B.cyl(0.205, 0.205, 0.03, gold, 0, -0.15, 0, 10)
		B.add(helm, [bucket, top, slit, ridge, brim])
		for i in 3:
			helm.add_child(B.ball(0.012, B.mat(0x15120f), 0.07 + i * 0.035, -0.06, 0.185 - i * 0.012, 4, 3))
			helm.add_child(B.ball(0.012, B.mat(0x15120f), -0.07 - i * 0.035, -0.06, 0.185 - i * 0.012, 4, 3))
		# Plume: far too large, and it wobbles.
		var pp := B.pivot(0, 0.27, -0.02, helm)
		var plume_m := B.mat(PLUME)
		var plume_root := pp
		for i in 4:
			var seg := B.box(0.07 - i * 0.008, 0.16, 0.13 - i * 0.02, plume_m, 0, 0.08, -0.03)
			pp.add_child(seg)
			plume.append(pp)
			pp = B.pivot(0, 0.15, -0.04, pp)

		# ---- arms
		var pauldron_l := B.ball(0.14, steel, 0, 0.02, 0, 7, 5)
		pauldron_l.scale = Vector3(1.05, 0.85, 1.05)
		var pauldron_r := B.ball(0.14, steel, 0, 0.02, 0, 7, 5)
		pauldron_r.scale = Vector3(1.05, 0.85, 1.05)
		B.add(h.shoulder_l, [pauldron_l, B.box(0.2, 0.03, 0.2, gold, 0.02, -0.07, 0)])
		B.add(h.shoulder_r, [pauldron_r, B.box(0.2, 0.03, 0.2, gold, -0.02, -0.07, 0)])
		for arm in [[h.shoulder_l, h.elbow_l, h.hand_l], [h.shoulder_r, h.elbow_r, h.hand_r]]:
			arm[0].add_child(B.limb(0.075, 0.065, 0.3, steel_dark))
			arm[1].add_child(B.ball(0.078, steel, 0, 0, 0, 6, 4))
			arm[1].add_child(B.limb(0.066, 0.078, 0.3, steel))
			arm[2].add_child(B.ball(0.066, leather, 0, -0.02, 0, 6, 4))
		# Sword: longer than is sensible.
		var sword := B.pivot(0, -0.03, 0, h.wrist_r)
		var blade := B.box(0.055, 0.016, 0.92, B.mat(0xdfe4ee, {"metal": 0.85, "rough": 0.18}), 0, 0, 0.56)
		var tip := B.box(0.04, 0.016, 0.07, B.mat(0xdfe4ee, {"metal": 0.85, "rough": 0.18}), 0, 0, 1.05)
		var guard := B.box(0.24, 0.035, 0.045, gold, 0, 0, 0.09)
		var grip := B.cyl(0.022, 0.022, 0.17, leather, 0, 0, 0, 6)
		grip.rotation.x = PI / 2.0
		var pommel := B.ball(0.035, gold, 0, 0, -0.1, 6, 4)
		B.add(sword, [blade, tip, guard, grip, pommel])
		# Shield strapped to the left upper arm, where it can't hide his face.
		var shield := B.pivot(0.1, -0.2, 0.01, h.shoulder_l)
		B.add(shield, [B.box(0.035, 0.46, 0.36, cloth, 0, 0, 0), B.box(0.04, 0.05, 0.38, gold, 0, 0.215, 0), B.box(0.04, 0.4, 0.03, gold, 0, 0, 0.175),
			B.box(0.04, 0.4, 0.03, gold, 0, 0, -0.175), B.box(0.04, 0.05, 0.38, gold, 0, -0.215, 0)])
		var sh_turnip := B.ball(0.085, gold, 0.02, -0.01, 0, 6, 5)
		sh_turnip.scale = Vector3(0.3, 1.15, 1)
		B.add(shield, [sh_turnip, B.box(0.03, 0.09, 0.035, B.mat(0x6f9a4a), 0.02, 0.12, 0)])

		# ---- legs
		for lg in [[h.leg_l, h.knee_l], [h.leg_r, h.knee_r]]:
			lg[0].add_child(B.limb(0.105, 0.085, 0.46, steel_dark))
			lg[1].add_child(B.ball(0.095, steel, 0, 0, 0.02, 6, 4))
			lg[1].add_child(B.limb(0.08, 0.068, 0.42, steel))
			lg[1].add_child(B.box(0.12, 0.1, 0.27, steel_dark, 0, -0.43, 0.06))
			lg[1].add_child(B.box(0.1, 0.06, 0.08, gold, 0, -0.44, 0.2))

		# ---- cape: three panels on springs
		var cp := B.pivot(0, 0.5, -0.19, h.torso)
		var cape_root := cp
		for i in 3:
			var w := 0.46 + i * 0.07
			cp.add_child(B.box(w, 0.3, 0.025, cloth, 0, -0.15, 0))
			if i == 2:
				cp.add_child(B.box(w, 0.035, 0.03, gold, 0, -0.29, 0))
			cape.append(cp)
			cp = B.pivot(0, -0.3, 0, cp)

		# ---- stars that circle his head when he has been knocked silly
		stars = B.pivot(0, 0.52, 0, h.head)
		var star_m := B.mat(0xffd84a, {"emissive": 0xb07d00})
		for i in 4:
			var a := (float(i) / 4.0) * PI * 2.0
			var s := B.shape("octa|0.05", Self_._octa_tris(0.05), star_m, cos(a) * 0.3, 0, sin(a) * 0.3)
			s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # (the original's stars cast none)
			stars.add_child(s)
			star_meshes.append(s)
		stars.visible = false

		# Armour comes off in this order as he takes knocks.
		pieces = [shield, pauldron_l, pauldron_r, plume_root, cape_root]
		h.snap = 11.0

	## World position of the rein hand. (The original filled an output vector; this returns it.)
	func rein_hand(_out = null) -> Vector3:
		return Self_._world_pos(h.hand_l)

	func head_world(_out = null) -> Vector3:
		return Self_._world_pos(h.head)

	func set_mode(m: String) -> void:
		if mode != m:
			mode = m
			mode_t = 0.0

	## Show the right amount of armour. Returns pieces (Node3D) that just fell off so the
	## game can send them flying.
	func set_armor(current, max_) -> Array:
		var lost := []
		var n := pieces.size()
		var keep := 0 if max_ <= 1 else int(round(((maxf(1.0, current) - 1.0) / (float(max_) - 1.0)) * n))
		for i in n:
			var pc := pieces[i]
			var show_ := i >= n - keep
			if pc.visible and not show_:
				lost.append(pc)
			pc.visible = show_
		var helm_on: bool = current > 0
		if helm.visible and not helm_on:
			lost.append(helm)
		helm.visible = helm_on
		return lost

	# ------------------------------------------------------------------ off the horse

	## Launch him out of the saddle.
	func throw_off(world, vx: float, vy: float, vz: float) -> void:
		if state != "riding":
			return
		# Hand him over to the scene, staying exactly where he is in the world.
		if root.is_inside_tree() and world.scene.is_inside_tree():
			root.reparent(world.scene, true)
		else:
			var at := Self_._world_pos(root)
			if root.get_parent() != null:
				root.get_parent().remove_child(root)
			world.scene.add_child(root)
			root.position = at
		# The riding pose sits the hips low; lift the root so he does not pop.
		yaw = world.horse.root.rotation.y
		root.rotation = Vector3(0, yaw, 0)
		root.position.y += h.pose.y
		h.pose.y = 0.0
		vel = Vector3(vx, vy, vz)
		spin = (-1.0 if randf() < 0.5 else 1.0) * (5.0 + randf() * 3.0)
		state = "thrown"
		state_t = 0.0

	## Put him straight back in the saddle (checkpoints, level start).
	func seat_on(horse) -> void:
		if root.get_parent() != horse.rider_mount:
			if root.get_parent() != null:
				root.get_parent().remove_child(root)
			horse.rider_mount.add_child(root)
		root.position = Vector3.ZERO
		root.rotation = Vector3.ZERO
		state = "riding"
		stars.visible = false
		h.pose.pitch = 0.0
		seat.x = 0.0
		seat.v = 0.0
		pose_ride(h.target, 0.0, 0.0)
		h.snap_pose()

	func mounted() -> bool:
		return state == "riding"

	# ------------------------------------------------------------------ update

	func update(dt: float, world, speed: float, gallop: float) -> void:
		time += dt
		mode_t += dt
		state_t += dt
		var t := time
		var p := h.target
		hurry = maxf(0.0, hurry - dt)

		if state == "riding":
			# Bounce in the saddle: armour has inertia, the horse does not wait for it.
			var mount_y := Self_._world_pos(world.horse.rider_mount).y
			var v := (mount_y - prev_mount_y) / maxf(dt, 1e-3)
			var acc := clampf((v - prev_vel) / maxf(dt, 1e-3), -60.0, 60.0)
			prev_mount_y = mount_y
			prev_vel = v
			seat.v -= acc * dt * 0.5
			seat.update(0.0, dt)
			if seat.x < 0.0:
				if seat.v < -0.35 and not was_down and on_seat_bump != null:
					on_seat_bump.call(M.clamp01(-seat.v / 1.6))
				was_down = true
				seat.x = 0.0
				seat.v = maxf(0.0, seat.v)
			elif seat.x > 0.015:
				was_down = false
			seat.x = minf(seat.x, 0.2)
			pose_ride(p, t, gallop)
			h.snap = 11.0
		elif state == "thrown":
			vel.y -= 17.0 * dt
			root.position += vel * dt
			HumanoidM.pose_flail(p, t)
			h.pose.pitch = h.pose.pitch + spin * dt
			h.target.pitch = h.pose.pitch
			h.snap = 20.0
			var ground: float = world.terrain.height(root.position.x, root.position.z)
			if root.position.y <= ground and vel.y < 0.0:
				root.position.y = ground
				h.target.pitch = 0.0
				h.pose.pitch = 0.0
				state = "dazed"
				state_t = 0.0
				stars.visible = true
				if on_land != null:
					on_land.call()
		elif state == "dazed":
			ground_him(world)
			HumanoidM.pose_dazed(p, t)
			h.snap = 9.0
			stars.rotation.y = t * 4.0
			for s in star_meshes:
				s.rotation.y = -t * 6.0
			var wait := 1.0 if hurry > 0.0 else 2.3
			if state_t > wait:
				state = "returning"
				state_t = 0.0
				stars.visible = false
				if on_stand_up != null:
					on_stand_up.call()
		elif state == "returning":
			var hp := Self_._world_pos(world.horse.root)
			var dx := hp.x - root.position.x
			var dz := hp.z - root.position.z
			var dist := M.hypot(dx, dz)
			var run := 1.0 if dist > 4.0 else 0.35
			var sp := (7.2 if hurry > 0.0 else 5.2) * (1.0 if dist > 4.0 else 0.6)
			yaw = M.damp_angle(yaw, atan2(dx, dz), 8.0, dt)
			root.rotation.y = yaw
			if dist > 1.5:
				root.position.x += sin(yaw) * sp * dt
				root.position.z += cos(yaw) * sp * dt
				walk_phase += dt * (1.6 + run * 1.2)
			ground_him(world)
			HumanoidM.pose_walk(p, walk_phase, run)
			# He runs with the sword held high. Of course he does.
			p.a_rfwd = 2.6
			p.a_relb = 0.3
			p.wrist = 0.4
			h.snap = 14.0
			if dist < 2.3 and absf(world.horse_speed.call()) < 3.0:
				state = "mounting"
				state_t = 0.0
				mount_from = root.position
		elif state == "mounting":
			var k := M.clamp01(state_t / 0.55)
			var mp := Self_._world_pos(world.horse.rider_mount)
			# riding pose sits hips at mount + 0.13; root is HIP_Y below hips when standing
			mp.y -= HumanoidM.HIP_Y - 0.13
			var at := mount_from.lerp(mp, k)
			at.y += sin(k * PI) * 0.9
			root.position = at
			yaw = M.damp_angle(yaw, world.horse.root.rotation.y, 12.0, dt)
			root.rotation.y = yaw
			HumanoidM.reset_pose(p)
			p.l_lfwd = 0.9
			p.l_rfwd = 0.9
			p.l_lknee = 1.2
			p.l_rknee = 1.2
			p.l_lout = 0.5
			p.l_rout = 0.5
			p.a_lfwd = 1.4
			p.a_rfwd = 2.4
			if k >= 1.0:
				seat_on(world.horse)
				seat.kick(1.2)
				if on_mounted != null:
					on_mounted.call()
		h.apply(dt)

		# Cape and plume trail behind and flap with the bouncing.
		var airflow := 0.0
		if state == "riding":
			airflow = speed
		elif state == "thrown":
			airflow = 8.0
		elif state == "returning":
			airflow = 4.0
		var flap := cape_spring.update(clampf(airflow * 0.085, 0.0, 1.25) + sin(t * 9.0) * 0.04 * M.clamp01(airflow / 5.0) + seat.x * 3.0, dt)
		for i in cape.size():
			cape[i].rotation.x = (0.12 if i == 0 else 0.05) + flap * (0.55 if i == 0 else 0.3) + sin(t * 2.0 + i) * 0.03 - h.pose.lean * (0.7 if i == 0 else 0.0)
		var wob := plume_spring.update(clampf(airflow * 0.05, 0.0, 0.6) + seat.v * 0.25 + h.pose.nod * 0.6, dt)
		for i in plume.size():
			plume[i].rotation.x = -0.15 - wob * (0.25 + i * 0.12)
			plume[i].rotation.z = sin(t * 3.0 + i * 0.8) * 0.05

	func ground_him(world) -> void:
		root.position.y = world.terrain.height(root.position.x, root.position.z)

	## All the things he does while sat on Pudding.
	func pose_ride(p: HumanoidM.Pose, t: float, gallop: float) -> void:
		HumanoidM.reset_pose(p)
		var mt := mode_t
		p.y = -HumanoidM.HIP_Y + 0.13 + seat.x
		p.l_lfwd = 1.15
		p.l_rfwd = 1.15
		p.l_lout = 0.55
		p.l_rout = 0.55
		p.l_lknee = 1.25
		p.l_rknee = 1.25
		p.lean = 0.05 + gallop * 0.38 - seat.v * 0.05
		p.nod = -gallop * 0.25 + seat.v * 0.08
		# Left hand on the reins, sword resting on the right shoulder.
		p.a_lfwd = 0.6
		p.a_lelb = 1.1
		p.a_lout = 0.05
		p.a_rfwd = 0.5
		p.a_relb = 1.85
		p.a_rout = 0.2
		p.wrist = -0.25
		var talk := talking
		# He talks with his whole body.
		p.lean += sin(t * 9.0) * 0.03 * talk
		p.nod += sin(t * 11.0) * 0.07 * talk
		p.a_lfwd += sin(t * 7.0) * 0.1 * talk

		match mode:
			"scan":
				p.turn = sin(mt * 0.9) * 0.95
				p.twist = sin(mt * 0.9) * 0.3
				# hand shading the visor (kept low so the shield stays off his face)
				p.a_lfwd = 1.6
				p.a_lelb = 2.35
				p.a_lout = 0.3
				p.lean -= 0.08
			"point":
				var a := clampf(aim, -2.2, 2.2)
				p.twist = clampf(a, -0.85, 0.85)
				p.turn = clampf(a - p.twist, -0.9, 0.9)
				p.side = clampf(a, -1.0, 1.0) * 0.14
				p.lean += 0.2
				p.a_rfwd = 1.5 + sin(t * 13.0) * 0.05
				p.a_relb = 0.1
				p.a_rout = 0.15
				p.wrist = 1.5
				p.a_lfwd = 0.95
				p.a_lelb = 0.8
				p.a_lout = clampf(a, -1.0, 1.0) * 0.4
				# Heels drumming on Pudding's ribs.
				var spur := sin(t * 15.0)
				p.l_lknee = 1.25 + spur * 0.22
				p.l_rknee = 1.25 + spur * 0.22
				p.y += maxf(0.0, sin(t * 15.0)) * 0.03
			"cheer":
				p.lean -= 0.18
				p.nod = -0.32
				p.a_rfwd = 2.85 + sin(t * 8.0) * 0.2
				p.a_rout = 0.3 + cos(t * 8.0) * 0.25
				p.a_relb = 0.15
				p.wrist = 0.7
				p.a_lfwd = 2.5 + sin(t * 8.0 + 1.0) * 0.3
				p.a_lout = 0.5
				p.a_lelb = 0.6
				p.y += maxf(0.0, sin(t * 8.0)) * 0.05
			"swing":
				var s := sin(t * 9.0)
				p.twist = s * 0.55
				p.a_rfwd = 1.45 + cos(t * 9.0) * 0.9
				p.a_rout = 0.45 + s * 0.6
				p.a_relb = 0.25
				p.wrist = 1.1
				p.lean += 0.15
				# shield up
				p.a_lfwd = 1.0
				p.a_lelb = 1.3
				p.a_lout = 0.5
			"scold":
				p.lean += 0.36
				p.nod = 0.42
				p.a_lfwd = 1.25
				p.a_lelb = 0.85 + sin(t * 13.0) * 0.32
				p.a_lout = 0.1
			"flinch":
				p.lean += 0.5
				p.nod = 0.4
				p.a_lfwd = 2.3
				p.a_lelb = 1.7
				p.a_rfwd = 2.2
				p.a_relb = 1.7
				p.wrist = 0.2
			"pat":
				p.lean += 0.5
				p.nod = 0.3
				p.a_lfwd = 1.2
				p.a_lelb = 0.25 + maxf(0.0, sin(t * 9.0)) * 0.3
				p.a_lout = 0.0
			"sulk":
				p.lean += 0.32
				p.nod = 0.5
				p.a_lfwd = 0.2
				p.a_lelb = 0.4
				p.a_rfwd = 0.1
				p.a_relb = 0.3
				p.wrist = 1.2
				p.side = sin(t * 0.8) * 0.03
			_:
				# Idle: looks about for anything that might be an adventure.
				p.turn = sin(t * 0.55) * 0.5 + sin(t * 1.3) * 0.1
				p.twist = sin(t * 0.55) * 0.12


## The reins: two sagging lines from the bit to his hand.
class Reins:
	const Self_ = preload("res://scripts/actors/knight.gd")
	const N := 8

	## The node the game adds to the scene. Its points are world positions, so it ignores
	## whatever transform its parent has.
	var line: MeshInstance3D
	var _im := ImmediateMesh.new()
	var _mat: StandardMaterial3D

	func _init() -> void:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.albedo_color = B.col(0x3d2715)
		line = MeshInstance3D.new()
		line.mesh = _im
		line.top_level = true
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Never culled.
		line.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))

	func update(horse, knight) -> void:
		var on: bool = knight.mounted()
		line.visible = on
		if not on:
			return
		var hand: Vector3 = knight.rein_hand()
		_im.clear_surfaces()
		_im.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
		_strand(Self_._world_pos(horse.bit_l), hand)
		_strand(Self_._world_pos(horse.bit_r), hand)
		_im.surface_end()

	func _strand(bit: Vector3, hand: Vector3) -> void:
		var dist := bit.distance_to(hand)
		var sag := clampf(1.25 - dist, 0.04, 0.3)
		var prev := bit
		for i in range(1, N + 1):
			var u := float(i) / N
			var pt := bit.lerp(hand, u)
			pt.y -= sin(u * PI) * sag
			_im.surface_add_vertex(prev)
			_im.surface_add_vertex(pt)
			prev = pt
