# Pudding: a stout palomino with opinions.
# A tree of joints (pivots) animated entirely in code, so every motion (gaits, jumps,
# kicks, ear flicks, the unimpressed half-blink) can react to what is happening in the
# game. The joints carry no shapes: one smooth skinned mesh (sculpted in
# actors/horse_model.gd, baked by tools/build_chars.gd) follows them through a skeleton.
# Use as:  const HorseM = preload("res://scripts/actors/horse.gd")
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const RigM = preload("res://scripts/gfx/rig.gd")
const HorseModel = preload("res://scripts/actors/horse_model.gd")

const BODY_Y := 1.26

const COAT := 0xd9a55b
const COAT_DARK := 0xc48f48
const CREAM := 0xf4ead2
const HOOF := 0x4a3b30
const MUZZLE := 0xb98f80
const LEATHER := 0x6b4226
const LEATHER_DARK := 0x4f2f1a
const CLOTH := 0x8c2f39
const GOLD := 0xe2b84a

## HorseAction: 'kick' | 'strike' | 'buck' | 'whinny' | 'shake' | 'hit' | 'nod' | 'refuse' | 'paw' | 'snort'
## ('kick' fires the back hooves; 'strike' rears and brings the front ones down.)
const ACTION_DUR := {
	"kick": 0.62, "strike": 0.74, "buck": 0.8, "whinny": 1.25, "shake": 1.0, "hit": 0.5, "nod": 0.6, "refuse": 0.9, "paw": 1.3, "snort": 0.5,
}

const GAITS := {
	"walk": {"duty": 0.62, "a": 0.3, "b": 0.75, "stride": 1.75, "off": [0.25, 0.75, 0.0, 0.5]},
	"trot": {"duty": 0.46, "a": 0.42, "b": 1.15, "stride": 2.7, "off": [0.0, 0.5, 0.5, 0.0]},
	"gallop": {"duty": 0.32, "a": 0.72, "b": 1.35, "stride": 5.6, "off": [0.48, 0.62, 0.0, 0.14]},
}


static var _skin_mat: ShaderMaterial


## The painted material every character's skin is drawn with (shaders/char.gdshader).
static func skin_material() -> ShaderMaterial:
	if _skin_mat == null:
		_skin_mat = ShaderMaterial.new()
		_skin_mat.shader = load("res://shaders/char.gdshader")
	return _skin_mat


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


class Leg:
	var hip: Node3D
	var knee: Node3D
	var fet: Node3D
	var hoof: Node3D
	var hind := false
	var side := 1.0
	var swing := 0.0
	var flex := 0.0
	var fet_flex := 0.0
	var stance := true


## What the game tells the horse every frame.
class HorseDrive:
	var speed := 0.0
	var turn := 0.0
	var accel := 0.0
	var grounded := false
	var vy := 0.0
	var slope_pitch := 0.0
	var slope_roll := 0.0
	## 0..1 how tired (breathing gets heavier).
	var tired := 0.0
	## 0..1 how annoyed (ears go back, eyes go flat).
	var annoyed := 0.0
	## 0..1 alert (head up, ears pricked).
	var alert := 0.0
	var rearing := false
	var eating := false
	## World point (Vector3) the head should look toward, if any.
	var look_at = null
	## Water depth at the horse.
	var water := 0.0


class Horse:
	const Self_ = preload("res://scripts/actors/horse.gd")

	var root: Node3D = B.pivot()
	var body: Node3D
	## The knight sits here.
	var rider_mount: Node3D
	var bit_l: Node3D = B.pivot()
	var bit_r: Node3D = B.pivot()
	## Tip of the muzzle, for eating effects.
	var mouth: Node3D = B.pivot()

	## The joints. They carry no shapes of their own: the skin (one mesh) follows them.
	var barrel: Node3D
	var neck: Node3D
	var neck2: Node3D
	var head: Node3D
	var skull: Node3D
	var jaw: Node3D
	var ear_l: Node3D
	var ear_r: Node3D
	var lid_l: Node3D
	var lid_r: Node3D
	var nostril_l: Node3D
	var nostril_r: Node3D
	## The skeleton and skinned mesh that follow the joints.
	var rig: RigM.Rig
	var _lid_bones: Array = []
	var _nostril_bones: Array = []
	var legs: Array[Leg] = []
	var tail: Array[Node3D] = []
	var mane: Array[Node3D] = []
	var stirrups: Array[Node3D] = []

	# Animation state.
	var phase := 0.0
	var time := 0.0
	var move := 0.0
	var w_walk := 1.0
	var w_trot := 0.0
	var w_gallop := 0.0
	var air_w := 0.0
	var rear_w := 0.0
	var swim_w := 0.0
	var eat_w := 0.0
	var land := M.Spring.new(170, 13)
	var pitch := 0.0
	var roll := 0.0
	var look_yaw := 0.0
	var look_pitch := 0.0
	var ear_back := 0.0
	var lid := 0.0
	var blink_t := 2.0
	var blink := 0.0
	var flick_t := 3.0
	var flick_ear := 0
	var flick := 0.0
	var rest_leg := -1
	var rest_t := 6.0
	var rest_w := 0.0
	var swish_t := 4.0
	var swish := 0.0
	var tail_side := M.Spring.new(40, 6)
	var tail_lift := M.Spring.new(60, 9)
	var mane_spring := M.Spring.new(55, 7)
	var stirrup_spring := M.Spring.new(45, 5)
	var head_bob := M.Spring.new(90, 11)
	var was_grounded := true
	var action = null  # HorseAction string, or null
	var action_t := 0.0
	var glance = null  # Vector3 or null
	var glance_t := 0.0

	## Called when a hoof lands: leg index (0 FL, 1 FR, 2 HL, 3 HR) and how hard.
	## A Callable (leg: int, power: float), or null.
	var on_step = null

	# Result of _gait_leg() (the original returns one shared record).
	var _o_swing := 0.0
	var _o_flex := 0.0
	var _o_fet := 0.0
	var _o_stance := false

	func _init() -> void:
		body = B.pivot(0, BODY_Y, 0, root)

		# ---- torso: the ribs are a joint of their own, so that breathing can swell them
		barrel = B.pivot(0, 0, 0, body)
		barrel.scale = Vector3(0.96, 1, 1)

		# ---- neck and head (all joints rest at zero rotation)
		neck = B.pivot(0, 0.2, 0.66, body)
		neck2 = B.pivot(0, 0.36, 0.3, neck)
		head = B.pivot(0, 0.32, 0.24, neck2)
		# Skull points forward and down ~40 degrees; modelled along +Y of this group.
		skull = B.pivot(0, 0.02, 0, head)
		skull.rotation.x = 2.27
		# Lower jaw opens for chewing and whinnying.
		jaw = B.pivot(0, 0.2, 0.11, skull)
		nostril_l = B.pivot(0.07, 0.61, -0.09, skull)
		nostril_r = B.pivot(-0.07, 0.61, -0.09, skull)
		# Lids that can go flat with disapproval (their height says how far they are shut).
		lid_l = B.pivot(0.142, 0.13, -0.1, skull)
		lid_r = B.pivot(-0.142, 0.13, -0.1, skull)
		bit_l.position = Vector3(0.12, 0.5, 0.06)
		bit_r.position = Vector3(-0.12, 0.5, 0.06)
		mouth.position = Vector3(0, 0.64, 0.02)
		B.add(skull, [bit_l, bit_r, mouth])

		# Ears live on the head pivot so "forward" and "pinned back" are simple rotations.
		ear_l = B.pivot(0.085, 0.1, -0.04, head)
		ear_l.rotation = Vector3(0.3, 0.25, 0.22)
		ear_r = B.pivot(-0.085, 0.1, -0.04, head)
		ear_r.rotation = Vector3(0.3, -0.25, -0.22)

		# Forelock and mane: locks that flop to one side.
		var fore := B.pivot(0, 0.1, 0.02, head)
		fore.rotation.x = 0.35
		mane.append(fore)
		var mane_spots := [
			[neck2, 0.3, 0.1], [neck2, 0.18, 0.0], [neck2, 0.06, -0.09],
			[neck, 0.3, 0.12], [neck, 0.18, 0.0], [neck, 0.06, -0.12], [neck, -0.05, -0.22],
		]
		for spot in mane_spots:
			var p := B.pivot(0, spot[1], spot[2], spot[0])
			p.rotation.z = -0.5
			mane.append(p)

		# ---- legs
		_mk_leg(1.0, false)
		_mk_leg(-1.0, false)
		_mk_leg(1.0, true)
		_mk_leg(-1.0, true)

		# ---- tail: a chain of joints driven by springs
		var parent := B.pivot(0, 0.24, -0.96, body)
		tail.append(parent)
		for step in [[-0.1, -0.13], [-0.27, -0.07], [-0.3, 0.0]]:
			parent = B.pivot(0, step[0], step[1], parent)
			tail.append(parent)

		# ---- tack
		for side in [1.0, -1.0]:
			stirrups.append(B.pivot(side * 0.44, 0.34, 0.02, body))
		rider_mount = B.pivot(0, 0.5, -0.07, body)

		# ---- the skin: one mesh on a skeleton that copies these joints (see gfx/rig.gd)
		rig = RigM.Rig.new(root)
		var joints := {
			"body": body, "barrel": barrel, "neck": neck, "neck2": neck2, "head": head, "jaw": jaw, "ear_l": ear_l, "ear_r": ear_r,
			"stirrup_l": stirrups[0], "stirrup_r": stirrups[1],
		}
		var leg_names := ["fl", "fr", "hl", "hr"]
		for i in 4:
			joints[leg_names[i] + "_hip"] = legs[i].hip
			joints[leg_names[i] + "_knee"] = legs[i].knee
			joints[leg_names[i] + "_fet"] = legs[i].fet
		for i in tail.size():
			joints["tail%d" % i] = tail[i]
		for i in mane.size():
			joints["mane%d" % i] = mane[i]
		var head_to_skull := skull.transform
		for bn: Array in HorseModel.BONES:
			var bname: String = bn[0]
			if joints.has(bname):
				rig.bone(bname, joints[bname], bn[1])
			elif bname.begins_with("lid"):
				rig.extra(bname, bn[1], HorseModel.lid_rest(head_to_skull, 1.0 if bname == "lid_l" else -1.0))
			else:
				var side := 1.0 if bname.ends_with("_l") else -1.0
				rig.extra(bname, bn[1], Transform3D(head_to_skull.basis, head_to_skull * Vector3(0.05 * side, 0.6, -0.05)))
		_lid_bones = [rig.index["lid_l"], rig.index["lid_r"]]
		_nostril_bones = [rig.index["nostril_l"], rig.index["nostril_r"]]
		rig.attach(HorseModel.mesh_for(self), Self_.skin_material())

	func _mk_leg(side: float, hind: bool) -> void:
		var hip := B.pivot(side * (0.25 if hind else 0.24), -0.08 if hind else -0.12, -0.58 if hind else 0.55, body)
		var knee: Node3D
		var fet: Node3D
		if not hind:
			knee = B.pivot(0, -0.52, 0, hip)
			fet = B.pivot(0, -0.48, 0, knee)
		else:
			knee = B.pivot(0, -0.538, -0.155, hip)
			fet = B.pivot(0, -0.488, 0.109, knee)
		var tip := B.pivot(0, -0.14, 0, fet)
		var leg := Leg.new()
		leg.hip = hip
		leg.knee = knee
		leg.fet = fet
		leg.hoof = tip
		leg.hind = hind
		leg.side = side
		legs.append(leg)

	# ------------------------------------------------------------------ controls

	func play(a: String) -> void:
		action = a
		action_t = 0.0

	func busy() -> bool:
		return action == "kick" or action == "strike" or action == "buck"

	func current_action():
		return action

	## Give something a look for a moment (the camera, mostly, with contempt).
	func glance_at(p: Vector3, seconds := 1.6) -> void:
		glance = p
		glance_t = seconds

	## World position of a hoof tip. (The original filled an output vector; here it is returned.)
	func hoof_world(leg: int, _out = null) -> Vector3:
		return Self_._world_pos(legs[leg].hoof)

	func mouth_world(_out = null) -> Vector3:
		return Self_._world_pos(mouth)

	# ------------------------------------------------------------------ animation

	func _gait_leg(ph: float, duty: float, a: float, b: float) -> void:
		var p := ph - floorf(ph)
		if p < duty:
			var u := p / duty
			_o_swing = lerpf(a * 0.9, -a, u)
			_o_flex = 0.04
			_o_fet = 0.18 * sin(u * PI)
			_o_stance = true
		else:
			var u := (p - duty) / (1.0 - duty)
			var e := u * u * (3.0 - 2.0 * u)
			var k := sin(u * PI)
			_o_swing = lerpf(-a, a * 0.9, e)
			_o_flex = b * k
			_o_fet = 0.7 * k * (1.0 - u)
			_o_stance = false

	func update(dt: float, d) -> void:
		time += dt
		var t := time
		var d_speed: float = d.speed
		var d_turn: float = d.turn
		var d_accel: float = d.accel
		var d_grounded: bool = d.grounded
		var d_vy: float = d.vy
		var d_tired: float = d.tired
		var d_annoyed: float = d.annoyed
		var d_alert: float = d.alert
		var d_rearing: bool = d.rearing
		var d_eating: bool = d.eating
		var speed := absf(d_speed)
		var shuffle := maxf(speed, absf(d_turn) * 0.75)
		var dir := -1.0 if d_speed < -0.05 else 1.0

		# Which gait, and how much of each.
		var w_gallop_t := M.sstep(8.2, 10.8, speed)
		var w_walk_t := 1.0 - M.sstep(2.8, 4.6, speed)
		w_gallop = M.damp(w_gallop, w_gallop_t, 9, dt)
		w_walk = M.damp(w_walk, w_walk_t, 9, dt)
		w_trot = M.clamp01(1.0 - w_gallop - w_walk)
		move = M.damp(move, M.sstep(0.08, 0.7, shuffle) if d_grounded else 0.0, 10, dt)
		air_w = M.damp(air_w, 0.0 if d_grounded else 1.0, 16 if d_grounded else 22, dt)
		rear_w = M.damp(rear_w, 1.0 if d_rearing else 0.0, 7, dt)
		eat_w = M.damp(eat_w, 1.0 if d_eating else 0.0, 5, dt)
		# Out of its depth: the horse swims, legs paddling, head held high.
		swim_w = M.damp(swim_w, M.sstep(0.95, 1.3, d.water) if d_grounded else 0.0, 5, dt)

		var g_walk: Dictionary = GAITS.walk
		var g_trot: Dictionary = GAITS.trot
		var g_gallop: Dictionary = GAITS.gallop
		var stride: float = w_walk * g_walk.stride + w_trot * g_trot.stride + w_gallop * g_gallop.stride
		if d_grounded:
			phase += (shuffle / stride) * dt * dir

		# Landing squash.
		if d_grounded and not was_grounded:
			land.kick(-2.6)
			if on_step != null:
				for i in 4:
					on_step.call(i, 1.3)
		was_grounded = d_grounded
		land.update(0, dt)

		# Action timeline.
		var act = action
		var at := 0.0
		if act != null:
			action_t += dt
			at = action_t / ACTION_DUR[act]
			if at >= 1.0:
				action = null
				act = null
				at = 0.0
		var kick_w := M.windowed(at, 0, 0.12, 0.72, 1) if act == "kick" else 0.0
		var kick_wind := M.windowed(at, 0, 0.14, 0.2, 0.3) if act == "kick" else 0.0
		var kick_strike := M.windowed(at, 0.2, 0.34, 0.5, 0.78) if act == "kick" else 0.0
		# Strike: up on the hind legs, then both front hooves come down hard.
		var strike_w := M.windowed(at, 0, 0.2, 0.6, 1) if act == "strike" else 0.0
		var strike_hit := M.windowed(at, 0.34, 0.46, 0.6, 0.8) if act == "strike" else 0.0
		var rear_amt := maxf(rear_w, strike_w * 0.62)
		var buck_w := absf(sin(at * PI * 2.0)) * M.windowed(at, 0, 0.1, 0.8, 1) if act == "buck" else 0.0
		var whinny_w := M.windowed(at, 0, 0.15, 0.75, 1) if act == "whinny" else 0.0
		var shake_w := M.windowed(at, 0, 0.15, 0.7, 1) if act == "shake" else 0.0
		var hit_w := 1.0 - at if act == "hit" else 0.0
		var nod_w := M.bump(at) if act == "nod" else 0.0
		var refuse_w := M.windowed(at, 0, 0.15, 0.75, 1) if act == "refuse" else 0.0
		var paw_w := M.windowed(at, 0, 0.15, 0.8, 1) if act == "paw" else 0.0
		var snort_w := M.bump(at) if act == "snort" else 0.0

		# Idle: every so often, rest a hind leg on its toe.
		var idle := 1.0 - move
		rest_t -= dt
		if rest_t <= 0.0:
			rest_leg = 2 + mini(1, int(floor(randf() * 2.0))) if rest_leg < 0 else -1
			rest_t = 5.0 + randf() * 7.0 if rest_leg < 0 else 4.0 + randf() * 5.0
		var resting := idle > 0.9 and rest_leg >= 0 and act == null and not d_eating and not d_rearing
		rest_w = M.damp(rest_w, 1.0 if resting else 0.0, 3.5, dt)

		# ---- legs
		var bob := 0.0
		var gait_pitch := 0.0
		var ph := phase
		for i in 4:
			var leg := legs[i]
			var swing := 0.0
			var flex := 0.0
			var fet := 0.0
			var stance := true
			var dominant := w_walk
			# Blend the three gaits.
			_gait_leg(ph + g_walk.off[i], g_walk.duty, g_walk.a, g_walk.b)
			swing += _o_swing * w_walk
			flex += _o_flex * w_walk
			fet += _o_fet * w_walk
			stance = _o_stance
			if w_trot > 0.001:
				_gait_leg(ph + g_trot.off[i], g_trot.duty, g_trot.a, g_trot.b)
				swing += _o_swing * w_trot
				flex += _o_flex * w_trot
				fet += _o_fet * w_trot
				if w_trot > dominant:
					dominant = w_trot
					stance = _o_stance
			if w_gallop > 0.001:
				_gait_leg(ph + g_gallop.off[i], g_gallop.duty, g_gallop.a * (0.9 if leg.hind else 1.05), g_gallop.b)
				swing += _o_swing * w_gallop
				flex += _o_flex * w_gallop
				fet += _o_fet * w_gallop
				if w_gallop > dominant:
					dominant = w_gallop
					stance = _o_stance
			swing *= move
			flex *= move
			fet *= move

			# Footfall: tell the game so it can play a clop and kick up dust.
			if move > 0.4 and d_grounded and stance and not leg.stance and swim_w < 0.5:
				if on_step != null:
					on_step.call(i, 0.45 + w_trot * 0.3 + w_gallop * 0.55)
			leg.stance = stance

			# Resting leg.
			if i == rest_leg:
				flex = lerpf(flex, 0.55, rest_w)
				fet = lerpf(fet, 0.75, rest_w)
				swing = lerpf(swing, 0.1, rest_w)

			# Airborne: tuck going up, reach going down.
			if air_w > 0.01:
				var up := clampf(d_vy / 5.0, -1, 1)
				var a_swing: float
				var a_flex: float
				if not leg.hind:
					a_swing = lerpf(0.5, 0.95, up) if up > 0.0 else lerpf(0.5, 0.75, -up)
					a_flex = lerpf(1.2, 1.7, up) if up > 0.0 else lerpf(1.2, 0.25, -up)
				else:
					a_swing = lerpf(-0.1, -0.75, up) if up > 0.0 else lerpf(-0.1, 0.45, -up)
					a_flex = lerpf(0.9, 0.25, up) if up > 0.0 else lerpf(0.9, 1.25, -up)
				swing = lerpf(swing, a_swing, air_w)
				flex = lerpf(flex, a_flex, air_w)
				fet = lerpf(fet, 0.5, air_w)

			# Kick: brace the front, fire the back.
			if kick_w > 0.0:
				if leg.hind:
					swing = lerpf(swing, 0.55 * kick_wind - 1.3 * kick_strike, kick_w)
					flex = lerpf(flex, 1.1 * kick_wind + 0.05, kick_w)
				else:
					swing = lerpf(swing, 0.28, kick_w)
					flex = lerpf(flex, 0.03, kick_w)
			if buck_w > 0.0 and leg.hind:
				swing = lerpf(swing, -0.95, buck_w)
				flex = lerpf(flex, 0.2, buck_w)

			# Swimming: a steady dog-paddle under the surface.
			if swim_w > 0.01:
				var pad := t * 5.2 + i * PI * 0.5
				swing = lerpf(swing, sin(pad) * 0.5 + (0.15 if not leg.hind else -0.1), swim_w)
				flex = lerpf(flex, 0.75 + cos(pad) * 0.45, swim_w)
				fet = lerpf(fet, 0.3, swim_w)

			# Rearing: back legs stay planted, front legs paw the air.
			if rear_amt > 0.01:
				if leg.hind:
					swing = lerpf(swing, -0.78, rear_amt)
					flex = lerpf(flex, 0.35, rear_amt)
				elif strike_w > 0.0:
					# Gathered up, then thrown straight out in front.
					swing = lerpf(swing, lerpf(0.9, 1.45, strike_hit), strike_w)
					flex = lerpf(flex, lerpf(1.45, 0.12, strike_hit), strike_w)
				else:
					var paw := sin(t * 9.0 + i * PI)
					swing = lerpf(swing, 0.85 + paw * 0.3, rear_amt)
					flex = lerpf(flex, 1.25 + paw * 0.4, rear_amt)

			# Grazing stance: one front foot forward, one back.
			if eat_w > 0.01 and not leg.hind:
				swing = lerpf(swing, 0.3 if i == 0 else -0.16, eat_w)
			# Impatient pawing.
			if paw_w > 0.0 and i == 1:
				var p := maxf(0.0, sin(at * TAU * 3.0))
				swing = lerpf(swing, 0.5 - p * 0.35, paw_w)
				flex = lerpf(flex, 0.9 * (1.0 - p) + 0.2, paw_w)

			leg.swing = swing
			leg.flex = flex
			leg.fet_flex = fet
			leg.hip.rotation.x = -swing
			leg.knee.rotation.x = -flex * 0.85 if leg.hind else flex
			leg.fet.rotation.x = fet + flex * 0.35 if leg.hind else fet - flex * 0.1

		# Body bounce per gait.
		bob += sin(ph * TAU * 2.0) * 0.014 * w_walk
		bob += sin(ph * TAU * 2.0 + 0.6) * 0.05 * w_trot
		bob += sin(ph * TAU - 0.5) * 0.11 * w_gallop
		bob *= move
		gait_pitch = sin(ph * TAU + 0.9) * 0.085 * w_gallop * move

		# ---- body
		var slope: float = -atan(d.slope_pitch) * 0.9
		var lean := clampf(-d_accel * 0.012, -0.12, 0.12)
		var target_pitch := slope + lean + gait_pitch
		target_pitch += -0.3 * clampf(d_vy / 5.0, -1, 1) * air_w
		target_pitch += 0.36 * kick_w + 0.5 * buck_w - 0.92 * rear_amt + 0.13 * eat_w
		target_pitch += 0.3 * strike_hit - 0.1 * swim_w
		pitch = M.damp(pitch, target_pitch, 14, dt)
		var target_roll: float = clampf(-d_turn * 0.07 * M.clamp01(speed / 6.0), -0.2, 0.2) + atan(d.slope_roll) * 0.6 \
			+ (0.04 if rest_leg == 2 else (-0.04 if rest_leg == 3 else 0.0)) * rest_w \
			+ sin(t * 38.0) * 0.085 * shake_w + (sin(hit_w * 20.0) * 0.1 * hit_w if hit_w > 0.0 else 0.0)
		roll = M.damp(roll, target_roll, 10, dt)

		var breath_rate := lerpf(1.6, 4.6, d_tired)
		var breath := sin(t * breath_rate)
		barrel.scale = Vector3(0.96 + breath * lerpf(0.012, 0.03, d_tired), 1.0 + breath * lerpf(0.008, 0.02, d_tired), 1)

		body.position.y = BODY_Y + bob + land.x * 0.09 \
			+ 0.42 * rear_amt + 0.2 * buck_w + 0.05 * kick_strike - 0.05 * eat_w - 0.02 * rest_w \
			+ sin(t * 2.3) * 0.05 * swim_w
		body.position.z = -0.25 * rear_amt + 0.2 * strike_hit
		body.rotation.x = pitch
		body.rotation.z = roll

		# ---- neck and head
		var want = glance if glance_t > 0.0 else d.look_at
		glance_t -= dt
		var yaw_t := 0.0
		var pitch_t := 0.0
		if want != null:
			var rp := Self_._world_pos(root)
			var dx: float = want.x - rp.x
			var dz: float = want.z - rp.z
			var dy: float = want.y - (rp.y + 2.0)
			var flat := M.hypot(dx, dz)
			if flat > 0.3:
				yaw_t = clampf(M.angle_diff(root.rotation.y, atan2(dx, dz)), -1.5, 1.5)
				pitch_t = clampf(-atan2(dy, flat), -0.5, 0.6)
		else:
			# Idle curiosity: slow, small looks around.
			yaw_t = sin(t * 0.37) * 0.22 * idle + sin(t * 0.83 + 1.0) * 0.08 * idle
		yaw_t += -d_turn * 0.1 * M.clamp01(speed / 3.0)  # look into the turn
		yaw_t += sin(at * TAU * 2.2) * 0.42 * refuse_w + sin(t * 40.0) * 0.05 * whinny_w + sin(t * 36.0) * 0.22 * shake_w
		look_yaw = M.damp(look_yaw, yaw_t, 6, dt)
		look_pitch = M.damp(look_pitch, pitch_t, 6, dt)

		# The head nods with each stride and stretches out at a gallop.
		var nod := (sin(ph * TAU * 2.0 + 1.2) * 0.07 * w_walk + sin(ph * TAU * 2.0 + 2.0) * 0.03 * w_trot \
			+ sin(ph * TAU + 2.2) * 0.13 * w_gallop) * move
		head_bob.update(nod, dt)
		var neck_x := 0.06 + head_bob.x + 0.34 * w_gallop * move - 0.16 * d_alert + look_pitch * 0.5
		neck_x += -0.32 * kick_w * 0.0 + 0.55 * buck_w - 0.5 * whinny_w - 0.25 * rear_amt - 0.38 * swim_w + 0.3 * nod_w + 0.14 * snort_w - 0.2 * hit_w
		neck_x -= pitch * 0.55  # keep the head level when the body tips
		var neck2_x := 0.02 + look_pitch * 0.3 + 0.18 * w_gallop * move
		var head_x := -0.05 - 0.22 * w_gallop * move + look_pitch * 0.3 - 0.5 * whinny_w + 0.25 * nod_w - 0.12 * d_alert + 0.2 * snort_w
		# Grazing.
		var chew := sin(t * 11.0) if eat_w > 0.5 else 0.0
		neck_x = lerpf(neck_x, 1.3 - pitch, eat_w)
		neck2_x = lerpf(neck2_x, 0.72, eat_w)
		head_x = lerpf(head_x, -0.95 + chew * 0.03, eat_w)

		neck.rotation = Vector3(neck_x, look_yaw * 0.45, 0)
		neck2.rotation = Vector3(neck2_x, look_yaw * 0.3, 0)
		head.rotation = Vector3(head_x, look_yaw * 0.4, sin(t * 34.0) * 0.12 * shake_w)
		jaw.rotation.x = 0.02 + maxf(0.0, chew) * 0.16 * eat_w + 0.42 * whinny_w + 0.08 * snort_w

		# ---- ears: forward when curious, pinned when annoyed, plus little flicks
		ear_back = M.damp(ear_back, M.clamp01(d_annoyed + hit_w + refuse_w * 0.8 + kick_w * 0.7 + strike_w * 0.7), 8, dt)
		flick_t -= dt
		if flick_t <= 0.0:
			flick_t = 1.5 + randf() * 4.0
			flick_ear = 0 if randf() < 0.5 else 1
			flick = 1.0
		flick = maxf(0.0, flick - dt * 5.0)
		var ear_x := lerpf(0.3 + 0.2 * d_alert, -1.15, ear_back)
		var fl := sin(flick * PI)
		ear_l.rotation = Vector3(ear_x - (fl * 0.5 if flick_ear == 0 else 0.0), 0.25 + (fl * 0.6 if flick_ear == 0 else 0.0), 0.22 + ear_back * 0.3)
		ear_r.rotation = Vector3(ear_x - (fl * 0.5 if flick_ear == 1 else 0.0), -0.25 - (fl * 0.6 if flick_ear == 1 else 0.0), -0.22 - ear_back * 0.3)

		# ---- eyes: blinks, and the flat-lidded look of a horse who has seen this before
		blink_t -= dt
		if blink_t <= 0.0:
			blink_t = 2.2 + randf() * 4.0
			blink = 1.0
		blink = maxf(0.0, blink - dt * 7.0)
		lid = M.damp(lid, M.clamp01(d_annoyed * 0.55 + eat_w * 0.3), 5, dt)
		var lid_amt := maxf(lid, sin(blink * PI))
		# Lids sit above the eye and slide down over it.
		var lid_y := lerpf(0.045, 0.118, lid_amt)
		lid_l.position.y = lid_y
		lid_r.position.y = lid_y
		var flare := 1.0 + 0.5 * snort_w + 0.4 * whinny_w + breath * 0.25 * d_tired
		nostril_l.scale = Vector3.ONE * flare
		nostril_r.scale = Vector3.ONE * flare

		# ---- tail and mane (secondary motion)
		swish_t -= dt
		if swish_t <= 0.0:
			swish_t = 3.0 + randf() * 6.0
			swish = 1.0
		swish = maxf(0.0, swish - dt * 0.9)
		var swishing := sin(t * 9.0) * 0.55 * sin(swish * PI) * idle
		var side := tail_side.update(d_turn * 0.22 + swishing + sin(t * 1.3) * 0.06 + sin(t * 30.0) * 0.4 * shake_w, dt)
		var lift := tail_lift.update(
			0.02 + 0.5 * w_gallop * move + 0.2 * w_trot * move + 0.9 * kick_w + 0.9 * buck_w + 0.5 * whinny_w + 0.4 * strike_w + 0.45 * swim_w
			+ bob * 2.0 + clampf(-d_vy * 0.08, -0.3, 0.5) * air_w, dt)
		for i in tail.size():
			var f := 1.0 if i == 0 else 0.55
			tail[i].rotation.x = lift * f + (sin(t * 2.1 - i * 0.7) * 0.05 if i > 0 else 0.0)
			tail[i].rotation.z = side * (0.4 + i * 0.3)
		var flop := mane_spring.update(clampf(speed * 0.045, 0, 0.6) + bob * 3.0 + absf(sin(t * 30.0)) * 0.5 * shake_w, dt)
		for i in mane.size():
			var m := mane[i]
			if i == 0:
				m.rotation.x = 0.35 - flop * 0.9
			else:
				m.rotation.z = -0.5 + sin(t * 1.7 + i) * 0.04 + flop * 0.25
				m.rotation.x = -flop * 0.9
		var st := stirrup_spring.update(clampf(d_accel * 0.04, -0.5, 0.5) + bob * 2.0, dt)
		for s in stirrups:
			s.rotation.x = st

		# ---- hand the pose to the skin
		for i in 2:
			var lid_rest: Transform3D = rig.rest(_lid_bones[i])
			rig.set_pose(_lid_bones[i], Transform3D(lid_rest.basis * Basis(Vector3(0, 0, 1), -1.1 * lid_amt), lid_rest.origin))
			var nos_rest: Transform3D = rig.rest(_nostril_bones[i])
			rig.set_pose(_nostril_bones[i], Transform3D(nos_rest.basis.scaled(Vector3.ONE * (1.0 + (flare - 1.0) * 0.55)), nos_rest.origin))
		rig.sync()
