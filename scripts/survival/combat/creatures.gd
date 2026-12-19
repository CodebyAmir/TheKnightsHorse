# The creatures of the wilds and their bodies: what they are (STATS), how their joints
# move (Quad for the four-legged, Biped for the brigands), and the Creature record the
# combat code and the AI share.
# Use as:  const CreaturesM = preload("res://scripts/survival/combat/creatures.gd")
#
# Like Pudding, a creature is a tree of pivots animated in code; one skinned mesh
# (scripts/actors/creature_models.gd, baked by tools/build_creatures.gd) follows them
# through a skeleton (scripts/gfx/rig.gd). Every frame the AI fills a Drive (how fast,
# which way, which act and how far through it) and the body poses itself from that.
#
# Acts (Drive.act) and what they look like:
#   ""         walking, trotting, running as the speed says
#   windup     the tell before an attack: a wolf crouches and snarls, a boar paws the
#              ground, a bear lifts a paw, a brigand draws his blade back
#   strike     the attack itself (bite-lunge, gore, swipe, slash)
#   rear/slam  the bear's big one: up on its hind legs, then down with everything
#   recover    after an attack: open to a counter
#   hit, stagger, dead, howl, graze, roar, block (brigand), sit (brigand), taunt (brigand)
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const RigM = preload("res://scripts/gfx/rig.gd")
const HumanoidM = preload("res://scripts/actors/humanoid.gd")
const Models = preload("res://scripts/actors/creature_models.gd")

## What each kind is. Speeds in m/s, times in seconds, damage in health points.
## posture: how much it can take on its guard and in blows before it breaks open for a
## deathblow; lives: deathblows it takes to finish (the bear needs two).
## attacks: the moves it knows (see Attack fields in ai.gd). "perilous" marks the ones that
## cannot be blocked or deflected, with a red warning over the head: "thrust" (step into it
## to stamp it down), "sweep" (jump it), "grab" (get out of the way).
## Strings: "then" names the next blow, or weighs a few ({"": 0.4, "slash3": 0.6}; "" ends
## it there). Moves with max 0 only ever come as part of a string. tele_chain is the tell
## when a move comes mid-string (quicker than from a standing start).
const STATS := {
	"wolf": {
		"name": "Grey wolf", "hp": 55.0, "poise": 18.0, "posture": 45.0, "lives": 1, "radius": 0.42, "height": 1.05, "size": "small", "mass": 1.0,
		"walk": 1.6, "trot": 4.2, "run": 8.4, "turn": 8.0, "accel": 16.0, "faction": "wild",
		"sight": 24.0, "fov": 150.0, "stagger": 0.9, "loot": "wolf",
		"attacks": [
			{"id": "bite", "tele": 0.45, "strike": 0.26, "recover": 0.75, "dmg": 9.0, "reach": 0.9, "arc": 80.0, "lunge": 3.0,
				"kind": "bite", "power": 0.5, "cd": 1.6, "min": 0.0, "max": 4.2, "then": {"": 0.55, "snap": 0.45}},
			# A second, quicker snap at whatever the first bite missed.
			{"id": "snap", "tele": 0.3, "strike": 0.22, "recover": 0.8, "dmg": 7.0, "reach": 0.9, "arc": 80.0, "lunge": 1.4,
				"kind": "bite", "power": 0.4, "cd": 1.8, "min": 0.0, "max": 0.0},
		],
	},
	"boar": {
		"name": "Wild boar", "hp": 100.0, "poise": 40.0, "posture": 80.0, "lives": 1, "radius": 0.55, "height": 1.0, "size": "medium", "mass": 1.6,
		"walk": 1.3, "trot": 3.6, "run": 7.2, "turn": 5.0, "accel": 12.0, "faction": "wild",
		"sight": 16.0, "fov": 120.0, "stagger": 1.2, "loot": "boar",
		"attacks": [
			{"id": "charge", "tele": 0.9, "strike": 1.6, "recover": 1.1, "dmg": 18.0, "reach": 0.7, "arc": 70.0, "lunge": 0.0,
				"kind": "blunt", "power": 1.4, "cd": 3.5, "min": 3.5, "max": 15.0, "speed": 10.5, "armour": true, "perilous": "thrust"},
			{"id": "gore", "tele": 0.4, "strike": 0.25, "recover": 0.6, "dmg": 10.0, "reach": 1.0, "arc": 90.0, "lunge": 0.7,
				"kind": "blunt", "power": 0.7, "cd": 1.6, "min": 0.0, "max": 2.4, "then": {"": 0.6, "gore2": 0.4}},
			# The tusks come back up the other way.
			{"id": "gore2", "tele": 0.32, "strike": 0.25, "recover": 0.8, "dmg": 9.0, "reach": 1.0, "arc": 90.0, "lunge": 0.9,
				"kind": "blunt", "power": 0.8, "cd": 1.8, "min": 0.0, "max": 0.0},
		],
	},
	"deer": {
		"name": "Red deer", "hp": 35.0, "poise": 5.0, "posture": 25.0, "lives": 1, "radius": 0.45, "height": 1.7, "size": "small", "mass": 1.0,
		"walk": 1.3, "trot": 4.0, "run": 11.5, "turn": 6.0, "accel": 14.0, "faction": "wild",
		"sight": 30.0, "fov": 300.0, "stagger": 0.8, "loot": "deer",
		"attacks": [],
	},
	"bear": {
		"name": "Brown bear", "hp": 230.0, "poise": 110.0, "posture": 190.0, "lives": 2, "radius": 0.9, "height": 1.7, "size": "large", "mass": 4.0,
		"walk": 1.5, "trot": 3.6, "run": 7.6, "turn": 3.6, "accel": 8.0, "faction": "wild",
		"sight": 18.0, "fov": 140.0, "stagger": 1.4, "loot": "bear",
		"attacks": [
			{"id": "swipe", "tele": 0.6, "strike": 0.3, "recover": 0.8, "dmg": 22.0, "reach": 1.5, "arc": 120.0, "lunge": 0.6,
				"kind": "claw", "power": 1.0, "cd": 2.0, "min": 0.0, "max": 2.9, "then": {"": 0.35, "swipe2": 0.65}},
			# The other paw; and now and then the big low sweep to finish (jump it).
			{"id": "swipe2", "tele": 0.42, "strike": 0.3, "recover": 0.9, "dmg": 20.0, "reach": 1.5, "arc": 120.0, "lunge": 0.5,
				"kind": "claw", "power": 1.0, "cd": 2.2, "min": 0.0, "max": 0.0, "then": {"": 0.6, "sweep": 0.4}},
			{"id": "slam", "tele": 1.1, "strike": 0.25, "recover": 1.4, "dmg": 38.0, "reach": 2.4, "arc": 170.0, "lunge": 0.5,
				"kind": "crush", "power": 1.8, "cd": 6.0, "min": 0.0, "max": 3.4, "armour": true, "weight": 0.45, "perilous": "grab"},
			{"id": "sweep", "tele": 0.75, "strike": 0.3, "recover": 1.1, "dmg": 20.0, "reach": 2.0, "arc": 170.0, "lunge": 0.3,
				"kind": "claw", "power": 1.0, "cd": 4.5, "min": 0.0, "max": 2.6, "weight": 0.5, "perilous": "sweep"},
		],
	},
	"brigand": {
		"name": "Brigand", "hp": 85.0, "poise": 30.0, "posture": 70.0, "lives": 1, "radius": 0.4, "height": 1.85, "size": "medium", "mass": 1.2,
		"walk": 1.4, "trot": 3.2, "run": 5.7, "turn": 7.0, "accel": 14.0, "faction": "brigand",
		"sight": 22.0, "fov": 150.0, "stagger": 1.1, "loot": "brigand",
		"attacks": [
			{"id": "slash", "tele": 0.5, "strike": 0.22, "recover": 0.45, "dmg": 11.0, "reach": 1.45, "arc": 110.0, "lunge": 0.8,
				"kind": "blade", "power": 0.6, "cd": 1.8, "min": 0.0, "max": 2.6, "then": "slash2", "weapon": "sword"},
			{"id": "slash2", "tele": 0.3, "strike": 0.22, "recover": 0.6, "dmg": 11.0, "reach": 1.45, "arc": 110.0, "lunge": 0.6,
				"kind": "blade", "power": 0.7, "cd": 1.8, "min": 0.0, "max": 0.0, "weapon": "sword",
				"then": {"": 0.35, "slash3": 0.4, "thrust": 0.25}},
			# The third cut waits a beat longer than the second: it catches the guard that
			# was raised on the old rhythm.
			{"id": "slash3", "tele": 0.46, "strike": 0.26, "recover": 0.95, "dmg": 15.0, "reach": 1.5, "arc": 110.0, "lunge": 0.9,
				"kind": "blade", "power": 0.9, "cd": 2.2, "min": 0.0, "max": 0.0, "weapon": "sword"},
			# The club: a quick bash to open, then the big one, the low sweep, or nothing.
			{"id": "bash", "tele": 0.45, "strike": 0.22, "recover": 0.5, "dmg": 12.0, "reach": 1.5, "arc": 100.0, "lunge": 0.6,
				"kind": "blunt", "power": 0.7, "cd": 2.0, "min": 0.0, "max": 2.5, "weapon": "club",
				"then": {"": 0.3, "overhead": 0.45, "sweep": 0.25}},
			{"id": "overhead", "tele": 0.8, "tele_chain": 0.55, "strike": 0.25, "recover": 0.8, "dmg": 20.0, "reach": 1.6, "arc": 70.0, "lunge": 0.6,
				"kind": "blunt", "power": 1.2, "cd": 2.2, "min": 0.0, "max": 2.7, "weapon": "club", "weight": 0.7},
			{"id": "thrust", "tele": 0.65, "tele_chain": 0.58, "strike": 0.24, "recover": 0.9, "dmg": 16.0, "reach": 2.1, "arc": 40.0, "lunge": 1.6,
				"kind": "blade", "power": 0.8, "cd": 3.0, "min": 1.0, "max": 3.4, "weapon": "sword", "weight": 0.55, "perilous": "thrust"},
			{"id": "sweep", "tele": 0.7, "tele_chain": 0.62, "strike": 0.28, "recover": 0.9, "dmg": 15.0, "reach": 1.8, "arc": 170.0, "lunge": 0.4,
				"kind": "blunt", "power": 0.9, "cd": 3.2, "min": 0.0, "max": 2.4, "weapon": "club", "weight": 0.55, "perilous": "sweep"},
		],
	},
}

## Gait of each four-legged kind: the speed where walking turns to trotting, where the
## run is full, and the stride (metres per cycle) of each gait.
const GAIT := {
	"wolf": {"walk": 1.9, "run": 6.0, "strides": [1.0, 1.7, 3.1]},
	"boar": {"walk": 1.6, "run": 5.5, "strides": [0.75, 1.35, 2.5]},
	"deer": {"walk": 1.7, "run": 7.0, "strides": [1.3, 2.2, 4.2]},
	"bear": {"walk": 1.8, "run": 5.6, "strides": [1.5, 2.3, 3.6]},
}

## How quickly each act's weight comes and goes (per second).
const ACT_RATE := {
	"windup": 9.0, "strike": 24.0, "recover": 7.0, "hit": 26.0, "stagger": 9.0, "dead": 6.0, "howl": 4.0,
	"graze": 3.5, "rear": 6.5, "slam": 20.0, "roar": 8.0, "charge": 6.0,
}
const ACTS := ["windup", "strike", "recover", "hit", "stagger", "dead", "howl", "graze", "rear", "slam", "roar", "charge"]


## What the AI tells a body every frame.
class Drive:
	var speed := 0.0
	var turn := 0.0
	var act := ""
	## 0..1 through the act, and how long the whole act lasts (seconds).
	var act_u := 0.0
	var act_dur := 1.0
	## Which side an attack comes from (+1 its left, -1 its right) or which way it falls.
	var side := 1.0
	## Which attack (for the brigand's different swings).
	var move := ""
	var alert := 0.0
	var look = null
	var slope_pitch := 0.0
	var slope_roll := 0.0
	var blocking := false
	## In a fight (a ready stance instead of strolling).
	var fight := false
	## "bound" for the deer's flight (all four feet together).
	var style := ""


class Leg:
	var hip: Node3D
	var knee: Node3D
	var ank: Node3D
	var toe: Node3D
	var hind := false
	var side := 1.0
	var stance := true


# ------------------------------------------------------------------ four legs

class Quad:
	var kind := "wolf"
	var R: Dictionary
	var root: Node3D = B.pivot()
	var body: Node3D
	var chest: Node3D
	var neck: Node3D
	var head: Node3D
	var jaw: Node3D
	var ear_l: Node3D
	var ear_r: Node3D
	var legs: Array[Leg] = []
	var tail: Array[Node3D] = []
	var rig: RigM.Rig
	var body_y := 0.6
	var leg_len := 0.6
	## Half the body's width: how low it lies on its side.
	var half_w := 0.15

	var phase := 0.0
	var time := 0.0
	var move := 0.0
	var w_walk := 1.0
	var w_trot := 0.0
	var w_run := 0.0
	var w_bound := 0.0
	var w := {}
	var pitch := 0.0
	var roll := 0.0
	var look_yaw := 0.0
	var look_pitch := 0.0
	var ear_back := 0.0
	var tail_lift := M.Spring.new(50, 7)
	var tail_side := M.Spring.new(40, 6)
	var head_bob := M.Spring.new(90, 11)
	var flick_t := 2.0
	var flick := 0.0
	var seed_ := 0.0
	## Called when a foot lands: Callable(leg index, power), or null.
	var on_step = null

	var _o_swing := 0.0
	var _o_flex := 0.0
	var _o_fet := 0.0
	var _o_stance := false

	func _init(kind_: String, tint := Color.WHITE) -> void:
		kind = kind_
		R = Models.REST[kind]
		seed_ = randf() * 10.0
		for a in ACTS:
			w[a] = 0.0
		var b: Vector3 = R.body
		var c: Vector3 = R.chest
		body_y = b.y
		body = B.pivot(b.x, b.y, b.z, root)
		chest = B.pivot(c.x - b.x, c.y - b.y, c.z - b.z, body)
		var nk: Vector3 = R.neck
		var hd: Vector3 = R.head
		var jw: Vector3 = R.jaw
		var er: Vector3 = R.ear
		neck = B.pivot(nk.x - c.x, nk.y - c.y, nk.z - c.z, chest)
		head = B.pivot(hd.x - nk.x, hd.y - nk.y, hd.z - nk.z, neck)
		jaw = B.pivot(jw.x - hd.x, jw.y - hd.y, jw.z - hd.z, head)
		ear_l = B.pivot(er.x - hd.x, er.y - hd.y, er.z - hd.z, head)
		ear_r = B.pivot(-er.x - hd.x, er.y - hd.y, er.z - hd.z, head)
		for spec in [["fl", chest, c, false, 1.0], ["fr", chest, c, false, -1.0], ["hl", body, b, true, 1.0], ["hr", body, b, true, -1.0]]:
			var j: Array = R[("fl" if not spec[3] else "hl")]
			var s: float = spec[4]
			var base: Vector3 = spec[2]
			var pts: Array = []
			for p: Vector3 in j:
				pts.append(Vector3(p.x * s, p.y, p.z))
			var leg := Leg.new()
			leg.hind = spec[3]
			leg.side = s
			var p0: Vector3 = pts[0]
			var p1: Vector3 = pts[1]
			var p2: Vector3 = pts[2]
			var p3: Vector3 = pts[3]
			leg.hip = B.pivot(p0.x - base.x, p0.y - base.y, p0.z - base.z, spec[1])
			leg.knee = B.pivot(p1.x - p0.x, p1.y - p0.y, p1.z - p0.z, leg.hip)
			leg.ank = B.pivot(p2.x - p1.x, p2.y - p1.y, p2.z - p1.z, leg.knee)
			leg.toe = B.pivot(p3.x - p2.x, p3.y - p2.y, p3.z - p2.z, leg.ank)
			legs.append(leg)
		leg_len = (R.fl[0] as Vector3).y
		var tp: Array = R.tail
		var parent := body
		var prev := b
		for i in 3:
			var q: Vector3 = tp[i]
			parent = B.pivot(q.x - prev.x, q.y - prev.y, q.z - prev.z, parent)
			tail.append(parent)
			prev = q
		half_w = {"wolf": 0.16, "boar": 0.26, "deer": 0.15, "bear": 0.4}[kind]
		# ---- the skin
		rig = RigM.Rig.new(root)
		var joints := {"body": body, "chest": chest, "neck": neck, "head": head, "jaw": jaw, "ear_l": ear_l, "ear_r": ear_r,
			"tail0": tail[0], "tail1": tail[1], "tail2": tail[2]}
		var names := ["fl", "fr", "hl", "hr"]
		for i in 4:
			joints[names[i] + "_hip"] = legs[i].hip
			joints[names[i] + "_knee"] = legs[i].knee
			joints[names[i] + "_ank"] = legs[i].ank
		for bn: Array in Models.QUAD_BONES:
			rig.bone(bn[0], joints[bn[0]], bn[1])
		rig.attach(Models.mesh_for(kind), CreaturesStatic.material(tint))

	func skin() -> MeshInstance3D:
		return rig.mesh

	func head_world() -> Vector3:
		return CreaturesStatic.world_pos(head)

	func mouth_world() -> Vector3:
		return CreaturesStatic.world_pos(jaw)

	## World position of a foot (0 FL, 1 FR, 2 HL, 3 HR).
	func foot_world(i: int) -> Vector3:
		return CreaturesStatic.world_pos(legs[i].toe)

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

	func update(dt: float, d: Drive) -> void:
		time += dt
		var t := time
		var sp := absf(d.speed)
		var g: Dictionary = GAIT[kind]
		var walk_v: float = g.walk
		var run_v: float = g.run
		w_run = M.damp(w_run, M.sstep(lerpf(walk_v, run_v, 0.45), run_v, sp), 8, dt)
		w_walk = M.damp(w_walk, 1.0 - M.sstep(walk_v * 0.75, walk_v * 1.35, sp), 8, dt)
		w_trot = M.clamp01(1.0 - w_run - w_walk)
		w_bound = M.damp(w_bound, 1.0 if d.style == "bound" else 0.0, 6, dt)
		var shuffle := maxf(sp, absf(d.turn) * 0.35)
		move = M.damp(move, M.sstep(0.05, 0.45, shuffle), 10, dt)
		var strides: Array = g.strides
		var stride: float = w_walk * strides[0] + w_trot * strides[1] + w_run * strides[2]
		phase += shuffle / maxf(stride, 0.3) * dt * (-1.0 if d.speed < -0.05 else 1.0)
		for a: String in ACTS:
			var target := 1.0 if d.act == a else 0.0
			if a == "charge":
				target = 1.0 if d.style == "charge" else 0.0
			w[a] = M.damp(w[a], target, ACT_RATE[a], dt)
		var u: float = d.act_u
		var side: float = d.side
		var wind: float = w.windup
		var strike: float = w.strike
		var rec: float = w.recover
		var hitw: float = w.hit
		var stag: float = w.stagger
		var dead: float = w.dead
		var howl: float = w.howl
		var graze: float = w.graze
		var rear: float = w.rear
		var slam: float = w.slam
		var roar: float = w.roar
		var charge: float = w.charge
		var alive_w := 1.0 - dead

		# ---- legs
		var ph := phase
		var bob := 0.0
		var gpitch := 0.0
		var crouch := 0.0
		for i in 4:
			var leg := legs[i]
			var swing := 0.0
			var flex := 0.0
			var fet := 0.0
			var stance := true
			var dom := w_walk
			_gait_leg(ph + [0.25, 0.75, 0.0, 0.5][i], 0.62, 0.32, 0.75)
			swing += _o_swing * w_walk
			flex += _o_flex * w_walk
			fet += _o_fet * w_walk
			stance = _o_stance
			if w_trot > 0.001:
				_gait_leg(ph + [0.0, 0.5, 0.5, 0.0][i], 0.46, 0.42, 1.1)
				swing += _o_swing * w_trot
				flex += _o_flex * w_trot
				fet += _o_fet * w_trot
				if w_trot > dom:
					dom = w_trot
					stance = _o_stance
			if w_run > 0.001:
				# A rotary gallop, or the deer's bound with the feet in pairs.
				var off: float = lerpf([0.48, 0.62, 0.0, 0.14][i], [0.5, 0.56, 0.0, 0.04][i], w_bound)
				_gait_leg(ph + off, 0.32, 0.7 * (0.9 if leg.hind else 1.05) + w_bound * 0.15, 1.3)
				swing += _o_swing * w_run
				flex += _o_flex * w_run
				fet += _o_fet * w_run
				if w_run > dom:
					stance = _o_stance
			swing *= move
			flex *= move
			fet *= move
			if move > 0.4 and stance and not leg.stance and dead < 0.5 and on_step != null:
				on_step.call(i, 0.4 + w_trot * 0.3 + w_run * 0.5)
			leg.stance = stance
			var abd := 0.0

			# Windup: a wolf crouches, a boar paws the ground, a bear lifts a paw.
			if wind > 0.001:
				match kind:
					"wolf":
						swing = lerpf(swing, 0.18 if not leg.hind else -0.15, wind)
						flex = lerpf(flex, 0.55 if not leg.hind else 0.75, wind)
					"boar":
						if i == (1 if side > 0.0 else 0):
							var pw := maxf(0.0, sin(u * TAU * 2.0))
							swing = lerpf(swing, 0.45 - pw * 0.7, wind)
							flex = lerpf(flex, 0.95 * (1.0 - pw) + 0.2, wind)
						else:
							swing = lerpf(swing, 0.05 if not leg.hind else -0.18, wind)
							flex = lerpf(flex, 0.25, wind)
					"bear":
						if i == (0 if side > 0.0 else 1):
							swing = lerpf(swing, 1.25, wind)
							flex = lerpf(flex, 1.2, wind)
							abd = side * 0.35 * wind
						else:
							flex = lerpf(flex, 0.15, wind)
					"deer":
						pass
			# Strike: the lunge, the gore, the swipe.
			if strike > 0.001:
				match kind:
					"wolf":
						swing = lerpf(swing, 0.95 if not leg.hind else -0.75, strike)
						flex = lerpf(flex, 0.25 if not leg.hind else 0.1, strike)
					"boar":
						swing = lerpf(swing, 0.2 if not leg.hind else -0.4, strike)
						flex = lerpf(flex, 0.15, strike)
					"bear":
						if i == (0 if side > 0.0 else 1):
							swing = lerpf(swing, lerpf(1.3, 0.45, u), strike)
							flex = lerpf(flex, lerpf(1.0, 0.2, u), strike)
							abd = side * lerpf(0.5, -0.5, M.ease_out(u)) * strike
						else:
							flex = lerpf(flex, 0.2, strike)
			# The bear's rear and slam.
			if rear > 0.001:
				if leg.hind:
					flex = lerpf(flex, 0.3, rear)
				else:
					var paw := sin(t * 7.0 + i * PI) * 0.15
					swing = lerpf(swing, 1.15 + paw, rear)
					flex = lerpf(flex, 1.1 - paw, rear)
					abd = leg.side * 0.35 * rear
			if slam > 0.001 and not leg.hind:
				swing = lerpf(swing, 0.55, slam)
				flex = lerpf(flex, 0.05, slam)
			if rec > 0.001:
				flex = lerpf(flex, 0.2, rec * 0.5)
			# Howl: sit back on the haunches.
			if howl > 0.001:
				if leg.hind:
					swing = lerpf(swing, 1.15, howl)
					flex = lerpf(flex, 1.7, howl)
				else:
					swing = lerpf(swing, -0.45, howl)
					flex = lerpf(flex, 0.05, howl)
			if graze > 0.001 and not leg.hind:
				swing = lerpf(swing, 0.2 if i == 0 else -0.1, graze)
			# Stagger: legs splay and wobble.
			if stag > 0.001:
				var wob := sin(t * 11.0 + i * 1.7)
				swing = lerpf(swing, wob * 0.25, stag)
				flex = lerpf(flex, 0.35 + wob * 0.2, stag)
				abd += leg.side * 0.22 * stag
			# Dead: limp.
			if dead > 0.001:
				swing = lerpf(swing, (0.35 if not leg.hind else -0.3) + sin(seed_ + i) * 0.15, dead)
				flex = lerpf(flex, 0.35 + 0.15 * cos(seed_ * 2.0 + i), dead)
				fet = lerpf(fet, 0.2, dead)
			leg.hip.rotation = Vector3(-swing, 0, abd)
			leg.knee.rotation.x = -flex * 0.85 if leg.hind else flex
			leg.ank.rotation.x = fet + flex * 0.35 if leg.hind else fet - flex * 0.1

		# Body bounce per gait.
		bob += sin(ph * TAU * 2.0) * 0.012 * w_walk
		bob += sin(ph * TAU * 2.0 + 0.6) * 0.035 * w_trot
		bob += sin(ph * TAU - 0.5) * 0.06 * w_run * (1.0 + w_bound * 1.2)
		bob *= move * alive_w
		gpitch = sin(ph * TAU + 0.9) * (0.08 + 0.1 * w_bound) * w_run * move

		# ---- body
		var tp := -atan(d.slope_pitch) * 0.8 + gpitch
		var lift := 0.0
		var fwd := 0.0
		match kind:
			"wolf":
				tp += 0.14 * wind - 0.12 * strike - 0.5 * howl
				lift += -0.12 * wind + 0.06 * strike - 0.17 * howl
				fwd += 0.18 * strike
			"boar":
				tp += 0.1 * wind + 0.08 * charge
				lift += -0.03 * wind
				fwd += 0.12 * strike
			"bear":
				tp += -0.95 * rear + lerpf(-0.95, 0.22, M.ease_in(u)) * slam + 0.04 * wind
				lift += 0.16 * rear + 0.08 * slam * (1.0 - u)
				fwd += 0.12 * strike + 0.25 * slam
			"deer":
				tp += 0.0
		tp += 0.12 * graze - 0.06 * hitw - 0.04 * roar
		pitch = M.damp(pitch, tp * alive_w, 14, dt)
		var tr := clampf(-d.turn * 0.06 * M.clamp01(sp / 5.0), -0.18, 0.18) + atan(d.slope_roll) * 0.5
		tr += sin(t * 20.0) * 0.08 * hitw + sin(t * 8.0) * 0.1 * stag
		if kind == "bear":
			tr += -side * 0.08 * wind
		roll = M.damp(roll, tr, 10, dt)
		var breathe := sin(t * (2.2 + 2.5 * (wind + rec + stag)))
		chest.scale = Vector3(1.0 + breathe * 0.015, 1.0 + breathe * 0.01, 1.0)
		body.position.y = lerpf(body_y + bob + lift, half_w, dead)
		body.position.z = (R.body as Vector3).z + fwd
		body.rotation = Vector3(pitch * alive_w, 0, lerpf(roll, side * PI * 0.5, dead))
		# Keep planted legs planted when the body tips.
		for leg in legs:
			if leg.hind:
				leg.hip.rotation.x -= pitch * (0.85 if rear + howl + slam > 0.05 else 0.6) * alive_w
			else:
				leg.hip.rotation.x -= pitch * 0.6 * alive_w * (1.0 - rear) * (1.0 - howl)

		# ---- neck and head
		var yaw_t := 0.0
		var pitch_t := 0.0
		if d.look != null and dead < 0.5:
			var rp := CreaturesStatic.world_pos(root)
			var lv: Vector3 = d.look
			var dx := lv.x - rp.x
			var dz := lv.z - rp.z
			var flat := M.hypot(dx, dz)
			if flat > 0.3:
				yaw_t = clampf(M.angle_diff(root.rotation.y, atan2(dx, dz)), -1.2, 1.2)
				pitch_t = clampf(-atan2(lv.y - (rp.y + body_y + 0.3), flat), -0.4, 0.5)
		else:
			yaw_t = sin(t * 0.4 + seed_) * 0.25 * (1.0 - move) * alive_w
		yaw_t += -d.turn * 0.08
		if kind == "bear":
			yaw_t += side * 0.35 * (wind + strike)
		look_yaw = M.damp(look_yaw, yaw_t, 6, dt)
		look_pitch = M.damp(look_pitch, pitch_t, 6, dt)
		var nod := (sin(ph * TAU * 2.0 + 1.2) * 0.05 * w_walk + sin(ph * TAU + 2.2) * 0.1 * w_run) * move
		head_bob.update(nod, dt)
		var neck_x := head_bob.x + look_pitch * 0.5 - pitch * 0.5 - 0.12 * d.alert
		var head_x := look_pitch * 0.4 - 0.08 * d.alert
		var jaw_x := 0.02
		var head_z := 0.0
		match kind:
			"wolf":
				neck_x += 0.35 * wind - 0.2 * strike - 0.9 * howl + 0.15 * w_run * move
				head_x += -0.25 * wind + 0.1 * strike - 0.35 * howl - 0.1 * w_run * move
				jaw_x += 0.12 * wind + 0.6 * strike * (1.0 - M.sstep(0.6, 1.0, u)) + (0.35 + sin(t * 6.0) * 0.12) * howl
			"boar":
				neck_x += 0.3 * wind + 0.35 * charge - 0.55 * M.bump(u) * strike
				head_x += 0.15 * wind + 0.2 * charge - 0.35 * M.bump(u) * strike
				jaw_x += 0.1 * wind
			"bear":
				neck_x += -0.4 * rear + 0.3 * slam + 0.1 * wind
				head_x += -0.25 * rear
				jaw_x += 0.5 * rear + 0.2 * wind + 0.25 * strike
			"deer":
				neck_x += -0.15 * d.alert
		neck_x += 1.1 * graze * (1.4 if kind == "deer" else 1.0) - 0.3 * roar - 0.25 * hitw
		head_x += 0.35 * graze - 0.35 * roar
		jaw_x += 0.7 * roar + maxf(0.0, sin(t * 10.0)) * 0.12 * graze
		head_z = sin(t * 15.0) * 0.25 * stag
		# Dead: the head drops.
		neck_x = lerpf(neck_x, 0.3, dead)
		head_x = lerpf(head_x, 0.2, dead)
		jaw_x = lerpf(jaw_x, 0.15, dead)
		neck.rotation = Vector3(neck_x, look_yaw * 0.5, 0)
		head.rotation = Vector3(head_x, look_yaw * 0.5, head_z)
		jaw.rotation.x = jaw_x

		# ---- ears: back when angry or hurt, forward when curious, a flick now and then
		ear_back = M.damp(ear_back, M.clamp01(wind + strike + hitw + stag * 0.8 + charge + rear * 0.5 + (0.6 if d.fight else 0.0)), 8, dt)
		flick_t -= dt
		if flick_t <= 0.0:
			flick_t = 1.5 + randf() * 4.0
			flick = 1.0
		flick = maxf(0.0, flick - dt * 5.0)
		var fl := sin(flick * PI) * 0.4
		var ear_x := lerpf(0.1 + 0.2 * d.alert, -0.9, ear_back)
		ear_l.rotation = Vector3(ear_x - fl, 0, ear_back * 0.35)
		ear_r.rotation = Vector3(ear_x, 0, -ear_back * 0.35)

		# ---- tail
		var lift_t := 0.0
		var wag := sin(t * 1.3 + seed_) * 0.08
		match kind:
			"wolf":
				lift_t = 0.15 + 0.45 * (wind + strike) + 0.25 * w_run * move - 0.4 * stag - 0.5 * howl
			"deer":
				lift_t = 1.6 * w_bound + 0.6 * d.alert
				wag += sin(t * 9.0) * 0.3 * d.alert * (1.0 - w_bound)
			"boar":
				lift_t = 0.3 + 0.8 * charge
				wag += sin(t * 7.0) * 0.4
			"bear":
				lift_t = 0.1
		lift_t = lerpf(lift_t, -0.3, dead)
		var tl := tail_lift.update(lift_t, dt)
		var ts := tail_side.update(wag - d.turn * 0.15, dt)
		for i in tail.size():
			tail[i].rotation.x = tl * (1.0 if i == 0 else 0.4) + sin(t * 2.0 - i * 0.7) * 0.04
			tail[i].rotation.y = ts * (0.5 + i * 0.3)
		rig.sync()


# ------------------------------------------------------------------ two legs (brigands, and the arena's stand-in squire)

class Biped:
	var h: HumanoidM.Humanoid
	var root: Node3D
	var rig: RigM.Rig
	var weapon := "sword"
	var weapon_mesh: MeshInstance3D
	var buckler_mesh: MeshInstance3D
	var phase := 0.0
	var time := 0.0
	var seed_ := 0.0
	var on_step = null
	var _was_l := false

	func _init(weapon_ := "sword", tint := Color.WHITE) -> void:
		weapon = weapon_
		seed_ = randf() * 10.0
		h = HumanoidM.Humanoid.new({"skin": 0xd8a07c, "top": 0x7a5232, "bottom": 0x6a6656, "shoes": 0x4a3020, "bare": true})
		root = h.root
		rig = RigM.Rig.new(root)
		for b: Array in Models.BIPED_BONES:
			rig.bone(b[0], h.get(b[0]), b[1])
		var mat := CreaturesStatic.material(tint)
		rig.attach(Models.mesh_for("brigand"), mat)
		set_weapon(weapon)

	func set_weapon(id: String) -> void:
		weapon = id
		if weapon_mesh != null:
			weapon_mesh.queue_free()
			weapon_mesh = null
		if buckler_mesh != null:
			buckler_mesh.queue_free()
			buckler_mesh = null
		var mat := CreaturesStatic.material(Color.WHITE)
		if id == "sword" or id == "club":
			weapon_mesh = MeshInstance3D.new()
			weapon_mesh.mesh = Models.mesh_for("brigand_" + id)
			weapon_mesh.material_override = mat
			h.wrist_r.add_child(weapon_mesh)
		if id == "sword":
			buckler_mesh = MeshInstance3D.new()
			buckler_mesh.mesh = Models.mesh_for("brigand_buckler")
			buckler_mesh.material_override = mat
			h.hand_l.add_child(buckler_mesh)

	func skin() -> MeshInstance3D:
		return rig.mesh

	func head_world() -> Vector3:
		return CreaturesStatic.world_pos(h.head) + Vector3(0, 0.12, 0)

	## Tip of whatever is in the right hand.
	func tip_world() -> Vector3:
		var xf := CreaturesStatic.world_xf(h.wrist_r)
		return xf * Vector3(0, -0.03, 0.8 if weapon != "none" else 0.05)

	func update(dt: float, d: Drive) -> void:
		time += dt
		var t := time
		var p := h.target
		var sp := absf(d.speed)
		var run := M.sstep(2.2, 5.0, sp)
		var u: float = d.act_u
		phase += sp / lerpf(1.3, 2.6, run) * dt
		var snap := 12.0
		var two_hand := weapon == "club"
		match d.act:
			"windup":
				if d.move == "overhead":
					HumanoidM.pose_windup(p, t)
				elif d.move == "slash2":
					_slash_back_ready(p)
				else:
					_slash_ready(p)
				snap = 10.0
			"strike":
				if d.move == "overhead":
					HumanoidM.pose_strike(p)
				elif d.move == "slash2":
					_slash_back(p)
				else:
					_slash(p)
				snap = 30.0
			"recover":
				_stance(p, t, two_hand)
				p.lean += 0.12
				p.a_rfwd *= 0.6
				snap = 6.0
			"block":
				_stance(p, t, two_hand)
				p.a_rfwd = 1.55
				p.a_relb = 1.35
				p.a_rout = 0.15
				p.a_ryaw = -0.4
				p.wrist = -1.3
				p.a_lfwd = 1.45
				p.a_lelb = 0.35
				p.a_lout = 0.05
				p.lean = 0.12
				p.y = -0.08
				snap = 20.0
			"hit":
				_stance(p, t, two_hand)
				p.lean = -0.3
				p.nod = -0.3
				p.a_lout = 0.5
				p.a_rout = 0.5
				p.y = -0.05
				snap = 26.0
			"stagger":
				_stance(p, t, two_hand)
				p.lean = -0.2 + sin(t * 7.0) * 0.12
				p.side = sin(t * 5.0) * 0.15
				p.tilt = sin(t * 9.0) * 0.25
				p.a_lout = 0.7 + sin(t * 8.0) * 0.3
				p.a_rout = 0.6
				p.a_rfwd = 0.2
				p.l_lfwd = 0.25 + sin(t * 6.0) * 0.15
				p.l_rfwd = -0.2
				snap = 9.0
			"dead":
				HumanoidM.pose_lie(p, 0.0)
				p.roll = d.side * 0.25
				p.turn = d.side * 0.6
				snap = 7.0
			"sit":
				HumanoidM.pose_sit_talk(p, t, seed_)
				snap = 5.0
			"taunt":
				HumanoidM.pose_shake_fist(p, t)
			"cheer":
				HumanoidM.pose_cheer(p, t, seed_)
			_:
				if sp > 0.25:
					HumanoidM.pose_walk(p, phase, run)
					_hold(p, two_hand, run)
				elif d.fight:
					_stance(p, t, two_hand)
				else:
					HumanoidM.pose_stand(p, t, seed_)
					_hold(p, two_hand, 0.0)
		if d.act != "dead" and d.look != null:
			var rp := CreaturesStatic.world_pos(root)
			var lv: Vector3 = d.look
			var yaw_t := clampf(M.angle_diff(root.rotation.y, atan2(lv.x - rp.x, lv.z - rp.z)), -1.0, 1.0)
			p.turn = yaw_t * 0.7
		h.snap = snap
		h.apply(dt)
		var l_down := h.foot_l.global_position.y < root.global_position.y + 0.05 if h.foot_l.is_inside_tree() else false
		if on_step != null and sp > 0.5 and l_down and not _was_l:
			on_step.call(0, 0.3 + run * 0.4)
		_was_l = l_down
		rig.sync()

	## The weapon carried while walking.
	func _hold(p: HumanoidM.Pose, two_hand: bool, run: float) -> void:
		if weapon == "none":
			return
		p.a_relb = maxf(p.a_relb, 0.9)
		p.wrist = -0.9
		if two_hand:
			p.a_rfwd = 0.5
			p.a_relb = 1.2
			p.wrist = -1.4

	## On guard: weapon up, knees bent, weight shifting.
	func _stance(p: HumanoidM.Pose, t: float, two_hand: bool) -> void:
		if two_hand:
			HumanoidM.pose_guard(p, t, seed_)
			return
		HumanoidM.reset_pose(p)
		var b := sin(t * 2.6 + seed_)
		p.y = -0.07 + b * 0.012
		p.lean = 0.16
		p.l_lfwd = 0.32
		p.l_rfwd = -0.25
		p.l_lknee = 0.3
		p.l_rknee = 0.32
		p.l_lout = 0.12
		p.l_rout = 0.14
		p.a_rfwd = 0.95 + b * 0.04
		p.a_relb = 1.0
		p.a_rout = 0.3
		p.wrist = -0.55
		p.a_lfwd = 0.85
		p.a_lelb = 0.9
		p.a_lout = 0.15
		p.twist = 0.15

	## Sword drawn back over the right shoulder.
	func _slash_ready(p: HumanoidM.Pose) -> void:
		HumanoidM.reset_pose(p)
		p.y = -0.06
		p.lean = 0.05
		p.twist = -0.55
		p.a_rfwd = 1.9
		p.a_rout = 1.15
		p.a_relb = 1.1
		p.wrist = -0.7
		p.a_lfwd = 0.9
		p.a_lelb = 0.8
		p.l_lfwd = 0.35
		p.l_rfwd = -0.3
		p.l_lknee = 0.25
		p.l_rknee = 0.35

	## ...and swept across.
	func _slash(p: HumanoidM.Pose) -> void:
		HumanoidM.reset_pose(p)
		p.y = -0.1
		p.lean = 0.3
		p.twist = 0.6
		p.a_rfwd = 1.35
		p.a_rout = -0.35
		p.a_relb = 0.15
		p.wrist = 0.3
		p.a_lfwd = 0.5
		p.a_lout = 0.5
		p.l_lfwd = 0.55
		p.l_rfwd = -0.45
		p.l_lknee = 0.45
		p.l_rknee = 0.2

	## The return stroke: drawn across the body...
	func _slash_back_ready(p: HumanoidM.Pose) -> void:
		HumanoidM.reset_pose(p)
		p.y = -0.08
		p.lean = 0.2
		p.twist = 0.65
		p.a_rfwd = 1.3
		p.a_rout = -0.45
		p.a_relb = 1.5
		p.wrist = -0.4
		p.a_lfwd = 0.6
		p.a_lout = 0.4
		p.l_lfwd = 0.4
		p.l_lknee = 0.35

	## ...and out to the right.
	func _slash_back(p: HumanoidM.Pose) -> void:
		HumanoidM.reset_pose(p)
		p.y = -0.1
		p.lean = 0.28
		p.twist = -0.6
		p.a_rfwd = 1.45
		p.a_rout = 1.1
		p.a_relb = 0.1
		p.wrist = 0.2
		p.a_lfwd = 0.7
		p.a_lelb = 0.6
		p.l_lfwd = 0.5
		p.l_rfwd = -0.4
		p.l_lknee = 0.45


# ------------------------------------------------------------------ the record the combat code and the AI share

# ------------------------------------------------------------------ brigands on the squire's body

## A brigand built on HERO's body (scripts/survival/hero/body.gd, dressed as the looks
## "brigand_a" / "brigand_b" of scripts/actors/hero_model.gd): the same kind of person as
## the squire, gone wrong. Acts become the body's actions, slowed through the wind-up so
## every tell lasts exactly as long as STATS says, then sped into the blow so it lands in
## the first half of the strike. (Biped above stands in if that file does not load.)
class HeroBiped:
	const ACT_OF := {"slash": "attack_1", "slash2": "attack_2", "slash3": "attack_3", "bash": "attack_1",
		"overhead": "heavy", "thrust": "thrust", "sweep": "sweep"}
	## Fraction of the action left between the end of the tell and the blow landing.
	const LEAD := 0.1
	var S  # the body script
	var body
	var bd
	var root: Node3D
	var weapon := "sword"
	var on_step = null
	var _act := ""
	var _move := ""
	var _hit_u := 0.5

	func _init(script_, weapon_ := "sword") -> void:
		S = script_
		var look := "brigand_a" if (weapon_ == "sword") == (randf() < 0.75) else "brigand_b"
		body = S.Body.new(look)
		bd = S.Drive.new()
		root = body.root
		set_weapon(weapon_)

	func set_weapon(id: String) -> void:
		weapon = id
		body.set_item("main", id if id != "" else "none")
		body.set_item("off", "shield" if id == "sword" else "none")

	func skin() -> MeshInstance3D:
		return body.rig.mesh

	func head_world() -> Vector3:
		return body.head_world()

	func tip_world() -> Vector3:
		return body.tip_world()

	func _begin(d: Drive) -> void:
		match d.act:
			"windup":
				var name: String = ACT_OF.get(d.move, "attack_1")
				var def: Dictionary = S.ACTIONS[name]
				var h = def.get("hit", 0.5)
				_hit_u = float(h[0] if h is Array else h)
				var u := maxf(_hit_u - LEAD, 0.05)
				body.play(name, u * float(def.dur) / maxf(d.act_dur, 0.05))
			"strike":
				var name2: String = ACT_OF.get(d.move, "attack_1")
				if body.action != name2:
					body.play(name2, 1.4)
				var left := maxf(_hit_u - body.progress(), 0.02)
				body.action_speed = clampf(left * float(S.ACTIONS[name2].dur) / maxf(d.act_dur * 0.45, 0.04), 0.6, 6.0)
			"recover":
				if body.action != "":
					body.action_speed = 1.0
			"block":
				body.play("block_start")
			"hit":
				body.play("hit_light")
			"stagger":
				if d.move == "broken":
					body.play("broken")
				else:
					body.play("stagger", float(S.ACTIONS.stagger.dur) / maxf(d.act_dur, 0.2))
			"dead":
				body.play("death")
			_:
				if body.action == "block_hold" or body.action == "block_start":
					body.play("block_end")
				elif _act == "windup" and body.action != "":
					# Interrupted before the blow: drop it.
					body.stop_action()

	func update(dt: float, d: Drive) -> void:
		if d.act != _act or (d.act == "windup" and d.move != _move):
			_begin(d)
		_act = d.act
		_move = d.move
		if d.act == "block" and body.action == "":
			body.play("block_hold")
		bd.fwd = d.speed
		bd.turn = d.turn
		bd.ready = 1.0 if d.fight else 0.0
		bd.look_at = d.look if d.act != "dead" else null
		bd.slope = d.slope_pitch
		body.update(dt, bd)


class Creature:
	var id := 0
	var kind := "wolf"
	var faction := "wild"
	var stats: Dictionary
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var yaw := 0.0
	## Forward speed (m/s) and turning rate (rad/s) this frame.
	var speed := 0.0
	var turn := 0.0
	## Shove from hits and trampling, bleeding off (m/s).
	var push := Vector2.ZERO
	var radius := 0.4
	var height := 1.0
	var vitals := {"health": 50.0, "health_max": 50.0}
	var poise := 20.0
	var poise_t := 0.0
	## Posture: fills with blows taken and deflected; full, it breaks (broken) and a deathblow
	## finishes it (or takes one of its lives).
	var posture := 0.0
	var posture_max := 60.0
	var posture_t := 9.0
	var broken := false
	var lives := 1
	## Blows taken on its guard in a row (a brigand deflects the third and hits back).
	var guard_n := 0
	## Seconds left of the red warning over its head (a perilous attack is coming).
	var perilous_t := 0.0
	var root: Node3D
	## Quad or Biped.
	var body
	var drive := Drive.new()
	# ---- what it is doing (ai.gd)
	var state := "idle"
	var state_t := 0.0
	var act := ""
	var act_t := 0.0
	var act_dur := 1.0
	var attack: Dictionary = {}
	var hit_done := false
	## The string it is in: the blow it has decided comes next ("" = this one is the last),
	## how many blows in it has gone, and how many of them the squire has deflected.
	var combo_next := ""
	var combo_i := 0
	var combo_deflects := 0
	var cooldown := 0.0
	var anchor := Vector3.ZERO
	var goal := Vector3.ZERO
	var target = null
	var pack = null
	var has_token := false
	var aggro := false
	var alert := 0.0
	## How far it has caught on to the squire (0..1); full, it has seen them. And seconds
	## left of the red "!" over its head from the moment it did.
	var aware := 0.0
	var alarm_t := 0.0
	var think_t := 0.0
	var circle_dir := 1.0
	var blocking := false
	var block_t := 0.0
	var raid := false
	var camp = null
	var torch_fear := 0.0
	var bark_t := 0.0
	var stuck_t := 0.0
	var last_x := 0.0
	var last_z := 0.0
	# ---- what the combat code keeps
	var since_hurt := 99.0
	var ghost_hp := 0.0
	var flash := 0.0
	var flash_col := Color.WHITE
	var flash_k := 1.0
	var flash_len := 0.15
	var flash_ramp := false
	## Region strength: damage and health scale with it (1 at home, more in the deep woods).
	var might := 1.0
	var overlay: ShaderMaterial
	var dead_t := 0.0
	var looted := false
	var trample_cd := 0.0
	var tint := Color.WHITE

	func _init(kind_: String, tint_ := Color.WHITE, weapon := "") -> void:
		kind = kind_
		tint = tint_
		stats = STATS[kind]
		faction = stats.faction
		radius = stats.radius
		height = stats.height
		vitals = {"health": stats.hp, "health_max": stats.hp}
		ghost_hp = stats.hp
		poise = stats.poise
		posture_max = float(stats.get("posture", 60.0))
		lives = int(stats.get("lives", 1))
		if kind == "brigand":
			var w := weapon if weapon != "" else "sword"
			var bs = CreaturesStatic.body_script()
			body = HeroBiped.new(bs, w) if bs != null else Biped.new(w, tint)
		else:
			body = Quad.new(kind, tint)
		root = body.root

	func alive() -> bool:
		return vitals.health > 0.0

	func name() -> String:
		return stats.name

	func pos() -> Vector3:
		return Vector3(x, y, z)

	func weapon() -> String:
		return body.weapon if kind == "brigand" else ""

	## Facing as a unit vector on the ground.
	func fwd() -> Vector2:
		return Vector2(sin(yaw), cos(yaw))

	func set_act(a: String, dur: float) -> void:
		act = a
		act_t = 0.0
		act_dur = maxf(dur, 0.01)

	func act_u() -> float:
		return clampf(act_t / act_dur, 0.0, 1.0)


## Small helpers the inner classes reach through a name of their own.
class CreaturesStatic:
	static func world_pos(n: Node3D) -> Vector3:
		if n.is_inside_tree():
			return n.global_position
		return world_xf(n).origin

	static func world_xf(n: Node3D) -> Transform3D:
		if n.is_inside_tree():
			return n.global_transform
		var xf := n.transform
		var p = n.get_parent()
		while p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		return xf

	static var _mats := {}
	static var _body = null
	static var _body_tried := false

	## HERO's body script (for brigands), or null if it is not there or does not load.
	static func body_script():
		if not _body_tried:
			_body_tried = true
			if ResourceLoader.exists("res://scripts/survival/hero/body.gd"):
				var s = load("res://scripts/survival/hero/body.gd")
				if s is GDScript and (s as GDScript).can_instantiate():
					_body = s
		return _body

	## The painted character material, tinted (cached per tint so like creatures share it).
	static func material(tint: Color) -> ShaderMaterial:
		var key := tint.to_html()
		if _mats.has(key):
			return _mats[key]
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/char.gdshader")
		m.set_shader_parameter("tint", tint)
		_mats[key] = m
		return m
