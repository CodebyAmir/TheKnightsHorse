# A simple jointed person, shared by the knight, bandits and villagers.
# Animation works by describing a target pose every frame; the joints ease
# toward it, so every change of activity blends smoothly on its own.
# Use as:  const HumanoidM = preload("res://scripts/actors/humanoid.gd")
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")

const HIP_Y := 0.92


class Pose:
	## Hips height offset from standing, and a forward shift.
	var y := 0.0
	var z := 0.0
	## Whole-body tip (lying down, tumbling).
	var pitch := 0.0
	var roll := 0.0
	## Torso: lean forward, twist left, tilt sideways.
	var lean := 0.0
	var twist := 0.0
	var side := 0.0
	var nod := 0.0
	var turn := 0.0
	var tilt := 0.0
	## Arms: raise forward, lift outward, bend elbow, twist.
	var a_lfwd := 0.0
	var a_lout := 0.12
	var a_lelb := 0.15
	var a_lyaw := 0.0
	var a_rfwd := 0.0
	var a_rout := 0.12
	var a_relb := 0.15
	var a_ryaw := 0.0
	## Right wrist: 0 = weapon upright from the fist, 1.57 = in line with the arm.
	var wrist := 0.0
	var l_lfwd := 0.0
	var l_lout := 0.04
	var l_lknee := 0.0
	var l_rfwd := 0.0
	var l_rout := 0.04
	var l_rknee := 0.0


static func blank_pose() -> Pose:
	return Pose.new()


static func reset_pose(p: Pose) -> Pose:
	p.y = 0.0
	p.z = 0.0
	p.pitch = 0.0
	p.roll = 0.0
	p.lean = 0.0
	p.twist = 0.0
	p.side = 0.0
	p.nod = 0.0
	p.turn = 0.0
	p.tilt = 0.0
	p.a_lfwd = 0.0
	p.a_lout = 0.12
	p.a_lelb = 0.15
	p.a_lyaw = 0.0
	p.a_rfwd = 0.0
	p.a_rout = 0.12
	p.a_relb = 0.15
	p.a_ryaw = 0.0
	p.wrist = 0.0
	p.l_lfwd = 0.0
	p.l_lout = 0.04
	p.l_lknee = 0.0
	p.l_rfwd = 0.0
	p.l_rout = 0.04
	p.l_rknee = 0.0
	return p


# Look (the Dictionary given to Humanoid.new):
#   skin, top, bottom, shoes: 0xRRGGBB   (required)
#   hair: 0xRRGGBB                       (optional)
#   bare: bool                           Bare joints only: the caller adds armour on top.
#   belly: float                         1 = normal, >1 = stout
class Humanoid:
	var root: Node3D = B.pivot()
	var tilt: Node3D
	var hips: Node3D
	var torso: Node3D
	var head: Node3D
	var shoulder_l: Node3D
	var shoulder_r: Node3D
	var elbow_l: Node3D
	var elbow_r: Node3D
	var hand_l: Node3D
	var hand_r: Node3D
	## Weapons go here so the wrist can angle them.
	var wrist_r: Node3D
	var leg_l: Node3D
	var leg_r: Node3D
	var knee_l: Node3D
	var knee_r: Node3D
	var foot_l: Node3D
	var foot_r: Node3D

	var pose := Pose.new()
	var target := Pose.new()
	## How quickly joints chase the target pose.
	var snap := 12.0

	func _init(look: Dictionary) -> void:
		var skin := B.mat(look.skin)
		var top := B.mat(look.top)
		var bottom := B.mat(look.bottom)
		var shoes := B.mat(look.shoes)
		var stout: float = look.get("belly", 1.0)

		tilt = B.pivot(0, HIP_Y, 0, root)
		hips = B.pivot(0, 0, 0, tilt)
		torso = B.pivot(0, 0.04, 0, hips)
		head = B.pivot(0, 0.56, 0, torso)
		shoulder_l = B.pivot(0.25, 0.45, 0, torso)
		shoulder_r = B.pivot(-0.25, 0.45, 0, torso)
		elbow_l = B.pivot(0, -0.3, 0, shoulder_l)
		elbow_r = B.pivot(0, -0.3, 0, shoulder_r)
		hand_l = B.pivot(0, -0.3, 0, elbow_l)
		hand_r = B.pivot(0, -0.3, 0, elbow_r)
		wrist_r = B.pivot(0, 0, 0, hand_r)
		leg_l = B.pivot(0.115, 0, 0, hips)
		leg_r = B.pivot(-0.115, 0, 0, hips)
		knee_l = B.pivot(0, -0.46, 0, leg_l)
		knee_r = B.pivot(0, -0.46, 0, leg_r)
		foot_l = B.pivot(0, -0.46, 0, knee_l)
		foot_r = B.pivot(0, -0.46, 0, knee_r)

		if not look.get("bare", false):
			# Tunic: a tapered body, a little rounder for the well-fed.
			var chest := B.cyl(0.2, 0.19 * stout, 0.56, top, 0, 0.25, 0, 8)
			chest.scale.z = 0.72 * stout
			torso.add_child(chest)
			hips.add_child(B.box(0.36, 0.2, 0.24, bottom, 0, -0.02, 0))
			var head_ball := B.ball(0.155, skin, 0, 0.13, 0, 8, 6)
			head.add_child(head_ball)
			head.add_child(B.box(0.05, 0.05, 0.05, skin, 0, 0.11, 0.155))  # nose
			var eye := B.mat(0x2a211c)
			B.add(head, [B.ball(0.02, eye, 0.055, 0.16, 0.138, 4, 3), B.ball(0.02, eye, -0.055, 0.16, 0.138, 4, 3)])
			if look.get("hair", null) != null:
				var hair := B.ball(0.165, B.mat(look.hair), 0, 0.16, -0.025, 8, 6)
				hair.scale = Vector3(1, 0.85, 1)
				head.add_child(hair)
			for arm in [[shoulder_l, elbow_l, hand_l], [shoulder_r, elbow_r, hand_r]]:
				arm[0].add_child(B.limb(0.07, 0.06, 0.3, top))
				arm[1].add_child(B.limb(0.058, 0.05, 0.3, skin))
				arm[2].add_child(B.ball(0.058, skin, 0, -0.02, 0, 5, 4))
			for lg in [[leg_l, knee_l], [leg_r, knee_r]]:
				lg[0].add_child(B.limb(0.095, 0.075, 0.46, bottom))
				lg[1].add_child(B.limb(0.072, 0.06, 0.42, bottom))
				lg[1].add_child(B.box(0.11, 0.09, 0.23, shoes, 0, -0.43, 0.05))

	## Ease toward the target pose and write it into the joints.
	func apply(dt: float) -> void:
		var p := pose
		var t := target
		# Same as damp(p.k, t.k, snap, dt) for every key of the pose.
		var k := 1.0 - exp(-snap * dt)
		p.y += (t.y - p.y) * k
		p.z += (t.z - p.z) * k
		p.pitch += (t.pitch - p.pitch) * k
		p.roll += (t.roll - p.roll) * k
		p.lean += (t.lean - p.lean) * k
		p.twist += (t.twist - p.twist) * k
		p.side += (t.side - p.side) * k
		p.nod += (t.nod - p.nod) * k
		p.turn += (t.turn - p.turn) * k
		p.tilt += (t.tilt - p.tilt) * k
		p.a_lfwd += (t.a_lfwd - p.a_lfwd) * k
		p.a_lout += (t.a_lout - p.a_lout) * k
		p.a_lelb += (t.a_lelb - p.a_lelb) * k
		p.a_lyaw += (t.a_lyaw - p.a_lyaw) * k
		p.a_rfwd += (t.a_rfwd - p.a_rfwd) * k
		p.a_rout += (t.a_rout - p.a_rout) * k
		p.a_relb += (t.a_relb - p.a_relb) * k
		p.a_ryaw += (t.a_ryaw - p.a_ryaw) * k
		p.wrist += (t.wrist - p.wrist) * k
		p.l_lfwd += (t.l_lfwd - p.l_lfwd) * k
		p.l_lout += (t.l_lout - p.l_lout) * k
		p.l_lknee += (t.l_lknee - p.l_lknee) * k
		p.l_rfwd += (t.l_rfwd - p.l_rfwd) * k
		p.l_rout += (t.l_rout - p.l_rout) * k
		p.l_rknee += (t.l_rknee - p.l_rknee) * k
		tilt.position = Vector3(0, HIP_Y + p.y, p.z)
		tilt.rotation = Vector3(p.pitch, 0, p.roll)
		torso.rotation = Vector3(p.lean, p.twist, p.side)
		head.rotation = Vector3(p.nod, p.turn, p.tilt)
		shoulder_l.rotation = Vector3(-p.a_lfwd, p.a_lyaw, p.a_lout)
		shoulder_r.rotation = Vector3(-p.a_rfwd, p.a_ryaw, -p.a_rout)
		elbow_l.rotation.x = -p.a_lelb
		elbow_r.rotation.x = -p.a_relb
		wrist_r.rotation.x = p.wrist
		leg_l.rotation = Vector3(-p.l_lfwd, 0, p.l_lout)
		leg_r.rotation = Vector3(-p.l_rfwd, 0, -p.l_rout)
		knee_l.rotation.x = p.l_lknee
		knee_r.rotation.x = p.l_rknee

	## Jump straight to the target pose (after teleports, cuts).
	func snap_pose() -> void:
		var p := pose
		var t := target
		p.y = t.y
		p.z = t.z
		p.pitch = t.pitch
		p.roll = t.roll
		p.lean = t.lean
		p.twist = t.twist
		p.side = t.side
		p.nod = t.nod
		p.turn = t.turn
		p.tilt = t.tilt
		p.a_lfwd = t.a_lfwd
		p.a_lout = t.a_lout
		p.a_lelb = t.a_lelb
		p.a_lyaw = t.a_lyaw
		p.a_rfwd = t.a_rfwd
		p.a_rout = t.a_rout
		p.a_relb = t.a_relb
		p.a_ryaw = t.a_ryaw
		p.wrist = t.wrist
		p.l_lfwd = t.l_lfwd
		p.l_lout = t.l_lout
		p.l_lknee = t.l_lknee
		p.l_rfwd = t.l_rfwd
		p.l_rout = t.l_rout
		p.l_rknee = t.l_rknee
		apply(0.0)


# ---------------------------------------------------------------- shared poses
# Each of these writes into a target pose. `t` is seconds, `phase` is a stride counter.

static func pose_stand(p: Pose, t: float, seed_: float = 0.0) -> Pose:
	reset_pose(p)
	var b := sin(t * 1.7 + seed_)
	p.y = b * 0.006
	p.lean = 0.03 + b * 0.012
	p.a_lfwd = b * 0.03
	p.a_rfwd = -b * 0.03
	p.turn = sin(t * 0.5 + seed_ * 3.0) * 0.25
	return p


static func pose_walk(p: Pose, phase: float, run: float) -> Pose:
	reset_pose(p)
	var s := sin(phase * PI * 2.0)
	var c := cos(phase * PI * 2.0)
	var amp := 0.45 + run * 0.45
	p.l_lfwd = s * amp
	p.l_rfwd = -s * amp
	p.l_lknee = maxf(0.0, -c) * (0.7 + run * 0.9)
	p.l_rknee = maxf(0.0, c) * (0.7 + run * 0.9)
	p.a_lfwd = -s * (0.4 + run * 0.6)
	p.a_rfwd = s * (0.4 + run * 0.6)
	p.a_lelb = 0.3 + run * 1.0
	p.a_relb = 0.3 + run * 1.0
	p.lean = 0.06 + run * 0.22
	p.y = absf(c) * 0.03 * (1.0 + run) - 0.02
	p.twist = s * 0.12
	return p


static func pose_cheer(p: Pose, t: float, seed_: float = 0.0) -> Pose:
	reset_pose(p)
	var b := sin(t * 7.0 + seed_)
	p.y = maxf(0.0, b) * 0.09
	p.a_lfwd = 2.7 + b * 0.25
	p.a_rfwd = 2.7 - b * 0.25
	p.a_lout = 0.45
	p.a_rout = 0.45
	p.a_lelb = 0.2
	p.a_relb = 0.2
	p.nod = -0.25
	p.l_lknee = maxf(0.0, -b) * 0.3
	p.l_rknee = maxf(0.0, -b) * 0.3
	return p


static func pose_wave(p: Pose, t: float, seed_: float = 0.0) -> Pose:
	pose_stand(p, t, seed_)
	p.a_rfwd = 2.5
	p.a_rout = 0.5 + sin(t * 8.0 + seed_) * 0.35
	p.a_relb = 0.5
	p.tilt = 0.12
	return p


static func pose_shake_fist(p: Pose, t: float) -> Pose:
	pose_stand(p, t)
	p.a_rfwd = 2.0 + sin(t * 13.0) * 0.3
	p.a_relb = 1.3
	p.a_rout = 0.3
	p.lean = 0.2
	p.turn = 0.0
	p.a_lfwd = -0.2
	p.a_lout = 0.5
	p.a_lelb = 1.4  # hand on hip
	return p


## Sat on the ground, seeing stars.
static func pose_dazed(p: Pose, t: float) -> Pose:
	reset_pose(p)
	p.y = -0.66
	p.l_lfwd = 1.45
	p.l_rfwd = 1.45
	p.l_lout = 0.32
	p.l_rout = 0.32
	p.l_lknee = 0.12
	p.l_rknee = 0.12
	p.lean = -0.12 + sin(t * 2.3) * 0.08
	p.side = sin(t * 1.9) * 0.1
	p.nod = 0.2 + sin(t * 3.1) * 0.12
	p.tilt = sin(t * 2.6) * 0.25
	p.a_lfwd = -0.3
	p.a_rfwd = -0.3
	p.a_lout = 0.5
	p.a_rout = 0.5
	p.a_lelb = 0.2
	p.a_relb = 0.2
	return p


## Flying through the air with no plan.
static func pose_flail(p: Pose, t: float) -> Pose:
	reset_pose(p)
	p.a_lfwd = 1.6 + sin(t * 17.0) * 1.1
	p.a_rfwd = 1.6 + sin(t * 15.0 + 2.0) * 1.1
	p.a_lout = 0.9
	p.a_rout = 0.9
	p.l_lfwd = sin(t * 14.0) * 0.8
	p.l_rfwd = sin(t * 14.0 + 3.0) * 0.8
	p.l_lknee = 0.6 + sin(t * 16.0) * 0.5
	p.l_rknee = 0.6 + sin(t * 13.0 + 1.0) * 0.5
	p.l_lout = 0.35
	p.l_rout = 0.35
	return p


## Flat on the back.
static func pose_lie(p: Pose, t: float) -> Pose:
	reset_pose(p)
	p.y = -0.74
	p.pitch = -1.5
	p.a_lout = 1.1
	p.a_rout = 1.1
	p.l_lout = 0.3
	p.l_rout = 0.3
	p.l_lknee = 0.25 + sin(t * 5.0) * 0.08
	return p


## Two-handed club held ready, weight shifting.
static func pose_guard(p: Pose, t: float, seed_: float = 0.0) -> Pose:
	reset_pose(p)
	var b := sin(t * 2.4 + seed_)
	p.y = -0.06 + b * 0.012
	p.lean = 0.18
	p.l_lfwd = 0.3
	p.l_rfwd = -0.25
	p.l_lknee = 0.25
	p.l_rknee = 0.3
	p.l_lout = 0.14
	p.l_rout = 0.14
	p.a_rfwd = 0.9 + b * 0.05
	p.a_relb = 1.3
	p.a_rout = 0.25
	p.a_lfwd = 0.7
	p.a_lelb = 1.2
	p.a_lout = 0.1
	p.wrist = -0.2
	return p


## Club raised high: the wind-up the player can see coming.
static func pose_windup(p: Pose, t: float) -> Pose:
	reset_pose(p)
	p.y = -0.03
	p.lean = -0.22
	p.a_rfwd = 3.0
	p.a_relb = 0.5
	p.a_rout = 0.15
	p.a_lfwd = 2.6
	p.a_lelb = 0.7
	p.l_lfwd = 0.3
	p.l_rfwd = -0.3
	p.l_lknee = 0.2
	p.l_rknee = 0.2
	p.nod = -0.2
	p.wrist = -0.5 + sin(t * 30.0) * 0.03
	return p


static func pose_strike(p: Pose) -> Pose:
	reset_pose(p)
	p.y = -0.14
	p.lean = 0.6
	p.a_rfwd = 0.75
	p.a_relb = 0.15
	p.a_rout = 0.1
	p.a_lfwd = 0.6
	p.a_lelb = 0.3
	p.l_lfwd = 0.6
	p.l_rfwd = -0.45
	p.l_lknee = 0.55
	p.l_rknee = 0.2
	p.wrist = 0.9
	return p


static func pose_cower(p: Pose, t: float) -> Pose:
	reset_pose(p)
	p.y = -0.2
	p.lean = 0.45
	p.a_lfwd = 2.4
	p.a_rfwd = 2.4
	p.a_lelb = 1.8
	p.a_relb = 1.8
	p.l_lknee = 0.6
	p.l_rknee = 0.6
	p.l_lfwd = 0.3
	p.l_rfwd = 0.3
	p.nod = 0.4
	p.side = sin(t * 22.0) * 0.03
	return p


static func pose_sit_talk(p: Pose, t: float, seed_: float = 0.0) -> Pose:
	reset_pose(p)
	p.y = -0.5
	p.l_lfwd = 1.5
	p.l_rfwd = 1.5
	p.l_lknee = 1.4
	p.l_rknee = 1.4
	p.lean = 0.25 + sin(t * 1.3 + seed_) * 0.04
	p.a_lfwd = 0.7
	p.a_rfwd = 0.7 + sin(t * 2.0 + seed_) * 0.15
	p.a_lelb = 0.9
	p.a_relb = 0.9
	p.turn = sin(t * 0.7 + seed_) * 0.4
	return p
