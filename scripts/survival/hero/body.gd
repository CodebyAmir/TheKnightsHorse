# A person, animated in code: the squire, and anyone else built on the same body
# (brigands: see scripts/actors/hero_model.gd LOOKS).
# Use as:  const BodyM = preload("res://scripts/survival/hero/body.gd")
#
#   var body := BodyM.Body.new("squire")          # or BodyM.Body.new("", my_baked_mesh)
#   scene.add_child(body.root)                     # feet at the root, facing +Z
#   body.on_event = func(action, phase): ...       # "hit" at the moment of contact, "end"
#   body.set_item("main", "axe_iron")             # what is in the hands (see HeroModel.ITEMS)
#   body.play("chop")                              # an action; returns its length in seconds
#   body.update(dt, drive)                         # every frame, with a Drive
#
# How it moves: every frame a target pose is worked out in layers, then the joints ease
# toward it (so everything blends on its own):
#   1. the base: standing, walking, running, sprinting, strafing, turning on the spot,
#      jumping and falling, wading and swimming, or sat in the saddle going with the horse;
#   2. what is in the hands changes how the arms carry it;
#   3. an action (ACTIONS below): key poses with timing, each key saying how it is
#      reached ("in" speeds up into it, which is how a blow lands; "out" slows into it,
#      which is how a wind-up settles). A key names only the joints it moves; the rest
#      come from the base, so an axe can swing while the legs keep walking.
#   4. springs on top: landing squash, flinches, breathing.
# A pose is a PackedFloat32Array of N_CH channels (the enum below). Arm and leg channels
# mean the same on both sides (out = away from the body), so a pose mirrors by swapping.
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const RigM = preload("res://scripts/gfx/rig.gd")
const HeroModel = preload("res://scripts/actors/hero_model.gd")
const HorseM = preload("res://scripts/actors/horse.gd")

enum {
	Y, X, Z, PITCH, ROLL, YAW,
	SP_LEAN, SP_TWIST, SP_SIDE, CH_LEAN, CH_TWIST, CH_SIDE, NOD, TURN, TILT,
	LC_UP, LC_FWD, L_FWD, L_OUT, L_YAW, L_ELB, L_WR, L_ROT, L_WRS, L_GRIP,
	RC_UP, RC_FWD, R_FWD, R_OUT, R_YAW, R_ELB, R_WR, R_ROT, R_WRS, R_GRIP,
	LL_FWD, LL_OUT, LL_TW, LL_KNEE, LL_ANK,
	RL_FWD, RL_OUT, RL_TW, RL_KNEE, RL_ANK,
	N_CH,
}
## Channel names, as action keys write them.
const NAMES := [
	"y", "x", "z", "pitch", "roll", "yaw",
	"sp_lean", "sp_twist", "sp_side", "ch_lean", "ch_twist", "ch_side", "nod", "turn", "tilt",
	"lc_up", "lc_fwd", "l_fwd", "l_out", "l_yaw", "l_elb", "l_wr", "l_rot", "l_wrs", "l_grip",
	"rc_up", "rc_fwd", "r_fwd", "r_out", "r_yaw", "r_elb", "r_wr", "r_rot", "r_wrs", "r_grip",
	"ll_fwd", "ll_out", "ll_tw", "ll_knee", "ll_ank",
	"rl_fwd", "rl_out", "rl_tw", "rl_knee", "rl_ank",
]
## Channels whose sign flips in a mirror image (the rest swap left for right).
const FLIP := [X, ROLL, YAW, SP_TWIST, SP_SIDE, CH_TWIST, CH_SIDE, TURN, TILT]

const HIP_Y := 0.94
const WALK_SPEED := 1.6
const RUN_SPEED := 4.4
const SPRINT_SPEED := 6.9

# ------------------------------------------------------------------ the actions
# dur: seconds at speed 1.  hit: fraction(s) of the way through where the blow lands (or
# the thing is taken, eaten, hammered...). keys: [t, {channel: value}, ease] with ease
# "lin" | "in" | "out" | "io" | "snap" | "hold": how the pose arrives at that key.
# An empty {} means "the base pose" for every channel the action uses.
# move: [[t, metres forward so far], ...] the step the body takes (root motion).
# lock: what the player can still do meanwhile: "all" (nothing), "slow" (steer, creep),
# "none" (anything). loop: holds its last key until replaced. safe: [from, to] invulnerable.
# snap: how quickly the joints chase the keys (higher is crisper).
const ACTIONS := {
	# ---- fighting on foot: a light combo of three, a heavy blow, the guard, the roll
	"attack_1": {"dur": 0.58, "hit": 0.4, "lock": "slow", "snap": 26.0, "move": [[0.25, 0.0], [0.42, 0.32], [1.0, 0.38]], "keys": [
		[0.0, {}],
		[0.26, {"r_fwd": 1.75, "r_out": 1.15, "r_elb": 1.45, "r_wr": -0.2, "r_rot": 0.3, "r_grip": 1.0, "ch_twist": -0.55, "sp_twist": -0.2, "ch_lean": 0.0,
			"l_fwd": 0.55, "l_out": 0.45, "l_elb": 0.9, "y": -0.04, "ll_fwd": 0.15, "rl_fwd": -0.1, "ll_knee": 0.2, "rl_knee": 0.25, "turn": -0.25}, "out"],
		[0.42, {"r_fwd": 1.35, "r_out": -0.35, "r_elb": 0.2, "r_wr": 0.1, "r_rot": -0.3, "r_grip": 1.0, "ch_twist": 0.45, "sp_twist": 0.18, "ch_lean": 0.18,
			"l_fwd": 0.2, "l_out": 0.6, "l_elb": 0.6, "y": -0.08, "ll_fwd": 0.45, "rl_fwd": -0.3, "ll_knee": 0.35, "rl_knee": 0.2, "turn": 0.15}, "in"],
		[0.62, {"r_fwd": 0.9, "r_out": -0.75, "r_elb": 0.35, "r_wr": 0.35, "r_rot": -0.4, "r_grip": 1.0, "ch_twist": 0.62, "sp_twist": 0.22, "ch_lean": 0.22,
			"l_fwd": 0.1, "l_out": 0.55, "l_elb": 0.5, "y": -0.07, "ll_fwd": 0.4, "rl_fwd": -0.28, "ll_knee": 0.32, "rl_knee": 0.18, "turn": 0.2}, "out"],
		[1.0, {}, "io"]]},
	"attack_2": {"dur": 0.58, "hit": 0.42, "lock": "slow", "snap": 26.0, "move": [[0.25, 0.0], [0.44, 0.3], [1.0, 0.36]], "keys": [
		[0.0, {}],
		[0.28, {"r_fwd": 1.55, "r_out": -0.55, "r_elb": 1.6, "r_wr": -0.3, "r_rot": -0.5, "r_grip": 1.0, "ch_twist": 0.6, "sp_twist": 0.2,
			"l_fwd": 0.3, "l_out": 0.5, "l_elb": 0.8, "y": -0.05, "rl_fwd": 0.2, "ll_fwd": -0.1, "rl_knee": 0.25, "ll_knee": 0.2, "turn": 0.25}, "out"],
		[0.44, {"r_fwd": 1.3, "r_out": 1.05, "r_elb": 0.2, "r_wr": 0.1, "r_rot": 0.45, "r_grip": 1.0, "ch_twist": -0.5, "sp_twist": -0.18, "ch_lean": 0.15,
			"l_fwd": 0.4, "l_out": 0.4, "l_elb": 0.9, "y": -0.08, "rl_fwd": 0.45, "ll_fwd": -0.3, "rl_knee": 0.35, "ll_knee": 0.2, "turn": -0.2}, "in"],
		[0.64, {"r_fwd": 0.95, "r_out": 1.35, "r_elb": 0.3, "r_wr": 0.3, "r_rot": 0.5, "r_grip": 1.0, "ch_twist": -0.65, "sp_twist": -0.22, "ch_lean": 0.18,
			"l_fwd": 0.45, "l_out": 0.35, "l_elb": 1.0, "y": -0.07, "rl_fwd": 0.42, "ll_fwd": -0.28, "rl_knee": 0.32, "ll_knee": 0.18, "turn": -0.2}, "out"],
		[1.0, {}, "io"]]},
	"attack_3": {"dur": 0.82, "hit": 0.52, "lock": "slow", "snap": 24.0, "move": [[0.3, 0.0], [0.54, 0.55], [1.0, 0.65]], "keys": [
		[0.0, {}],
		[0.36, {"r_fwd": 3.05, "r_out": 0.25, "r_elb": 1.2, "r_wr": -0.5, "r_grip": 1.0, "l_fwd": 2.4, "l_out": 0.2, "l_elb": 1.0,
			"sp_lean": -0.18, "ch_lean": -0.15, "nod": -0.25, "y": 0.015, "ll_fwd": 0.1, "rl_fwd": -0.25, "ll_ank": 0.25, "rl_ank": 0.3}, "out"],
		[0.44, {"r_fwd": 3.15, "r_out": 0.2, "r_elb": 1.35, "r_wr": -0.6, "r_grip": 1.0, "l_fwd": 2.5, "l_out": 0.25, "l_elb": 1.1,
			"sp_lean": -0.22, "ch_lean": -0.18, "nod": -0.28, "y": 0.02, "ll_fwd": 0.1, "rl_fwd": -0.25, "ll_ank": 0.3, "rl_ank": 0.35}, "lin"],
		[0.54, {"r_fwd": 0.75, "r_out": 0.05, "r_elb": 0.1, "r_wr": 0.25, "r_grip": 1.0, "l_fwd": 0.6, "l_out": 0.3, "l_elb": 0.4,
			"sp_lean": 0.35, "ch_lean": 0.3, "nod": 0.2, "y": -0.16, "ll_fwd": 0.7, "rl_fwd": -0.45, "ll_knee": 0.7, "rl_knee": 0.35, "ll_ank": -0.1, "rl_ank": 0.2}, "in"],
		[0.72, {"r_fwd": 0.6, "r_out": 0.1, "r_elb": 0.15, "r_wr": 0.35, "r_grip": 1.0, "l_fwd": 0.4, "l_out": 0.35, "l_elb": 0.4,
			"sp_lean": 0.32, "ch_lean": 0.25, "nod": 0.15, "y": -0.15, "ll_fwd": 0.68, "rl_fwd": -0.42, "ll_knee": 0.68, "rl_knee": 0.33, "ll_ank": -0.1, "rl_ank": 0.2}, "out"],
		[1.0, {}, "io"]]},
	# The heavy blow: a long, readable wind-up, a short hold that trembles, then everything.
	"heavy": {"dur": 1.15, "hit": 0.64, "lock": "all", "snap": 22.0, "move": [[0.5, -0.1], [0.66, 0.6], [1.0, 0.7]], "keys": [
		[0.0, {}],
		[0.4, {"r_fwd": 2.2, "r_out": 1.35, "r_elb": 1.5, "r_wr": -0.5, "r_rot": 0.4, "r_grip": 1.0, "l_fwd": 1.3, "l_out": 0.1, "l_elb": 1.2,
			"ch_twist": -0.85, "sp_twist": -0.35, "sp_lean": -0.05, "ch_side": 0.12, "y": -0.13, "ll_fwd": 0.35, "rl_fwd": -0.35, "ll_knee": 0.5, "rl_knee": 0.55, "turn": -0.15}, "out"],
		[0.56, {"r_fwd": 2.35, "r_out": 1.45, "r_elb": 1.6, "r_wr": -0.6, "r_rot": 0.45, "r_grip": 1.0, "l_fwd": 1.35, "l_out": 0.1, "l_elb": 1.25,
			"ch_twist": -0.95, "sp_twist": -0.4, "sp_lean": -0.08, "ch_side": 0.14, "y": -0.15, "ll_fwd": 0.38, "rl_fwd": -0.38, "ll_knee": 0.55, "rl_knee": 0.6, "turn": -0.15}, "lin"],
		[0.64, {"r_fwd": 1.3, "r_out": -0.6, "r_elb": 0.15, "r_wr": 0.2, "r_rot": -0.45, "r_grip": 1.0, "l_fwd": 0.3, "l_out": 0.7, "l_elb": 0.5,
			"ch_twist": 0.75, "sp_twist": 0.3, "sp_lean": 0.28, "ch_lean": 0.15, "y": -0.17, "ll_fwd": 0.7, "rl_fwd": -0.5, "ll_knee": 0.55, "rl_knee": 0.25, "turn": 0.2}, "in"],
		[0.8, {"r_fwd": 0.8, "r_out": -0.95, "r_elb": 0.3, "r_wr": 0.4, "r_rot": -0.5, "r_grip": 1.0, "l_fwd": 0.2, "l_out": 0.75, "l_elb": 0.45,
			"ch_twist": 0.9, "sp_twist": 0.35, "sp_lean": 0.3, "ch_lean": 0.18, "y": -0.16, "ll_fwd": 0.68, "rl_fwd": -0.48, "ll_knee": 0.55, "rl_knee": 0.25, "turn": 0.25}, "out"],
		[1.0, {}, "io"]]},
	# For a charged heavy: hold the wind-up as long as the button is held, then release.
	"heavy_windup": {"dur": 0.45, "lock": "all", "loop": true, "snap": 16.0, "keys": [
		[0.0, {}],
		[1.0, {"r_fwd": 2.3, "r_out": 1.4, "r_elb": 1.55, "r_wr": -0.55, "r_rot": 0.42, "r_grip": 1.0, "l_fwd": 1.3, "l_out": 0.1, "l_elb": 1.2,
			"ch_twist": -0.9, "sp_twist": -0.38, "sp_lean": -0.06, "ch_side": 0.13, "y": -0.14, "ll_fwd": 0.36, "rl_fwd": -0.36, "ll_knee": 0.52, "rl_knee": 0.58, "turn": -0.15}, "out"]]},
	"heavy_release": {"dur": 0.6, "hit": 0.2, "lock": "all", "snap": 26.0, "move": [[0.0, 0.0], [0.25, 0.6], [1.0, 0.7]], "keys": [
		[0.0, {"r_fwd": 2.3, "r_out": 1.4, "r_elb": 1.55, "r_wr": -0.55, "r_rot": 0.42, "r_grip": 1.0, "l_fwd": 1.3, "l_out": 0.1, "l_elb": 1.2,
			"ch_twist": -0.9, "sp_twist": -0.38, "sp_lean": -0.06, "ch_side": 0.13, "y": -0.14, "ll_fwd": 0.36, "rl_fwd": -0.36, "ll_knee": 0.52, "rl_knee": 0.58, "turn": -0.15}],
		[0.2, {"r_fwd": 1.3, "r_out": -0.6, "r_elb": 0.15, "r_wr": 0.2, "r_rot": -0.45, "r_grip": 1.0, "l_fwd": 0.3, "l_out": 0.7, "l_elb": 0.5,
			"ch_twist": 0.75, "sp_twist": 0.3, "sp_lean": 0.28, "ch_lean": 0.15, "y": -0.17, "ll_fwd": 0.7, "rl_fwd": -0.5, "ll_knee": 0.55, "rl_knee": 0.25, "turn": 0.2}, "in"],
		[0.5, {"r_fwd": 0.8, "r_out": -0.95, "r_elb": 0.3, "r_wr": 0.4, "r_rot": -0.5, "r_grip": 1.0, "l_fwd": 0.2, "l_out": 0.75, "l_elb": 0.45,
			"ch_twist": 0.9, "sp_twist": 0.35, "sp_lean": 0.3, "ch_lean": 0.18, "y": -0.16, "ll_fwd": 0.68, "rl_fwd": -0.48, "ll_knee": 0.55, "rl_knee": 0.25, "turn": 0.25}, "out"],
		[1.0, {}, "io"]]},
	"block_start": {"dur": 0.16, "lock": "none", "snap": 30.0, "keys": [[0.0, {}], [1.0, {"@guard": 1.0}, "out"]]},
	"block_hold": {"dur": 0.3, "lock": "none", "loop": true, "snap": 24.0, "keys": [[0.0, {"@guard": 1.0}], [1.0, {"@guard": 1.0}]]},
	"block_end": {"dur": 0.22, "lock": "none", "snap": 18.0, "keys": [[0.0, {"@guard": 1.0}], [1.0, {}, "io"]]},
	# The dodge roll: down, over the shoulder, and up again. Nothing lands in the middle of it.
	"roll": {"dur": 0.66, "lock": "all", "safe": [0.06, 0.46], "snap": 40.0, "keys": [
		[0.0, {}],
		[0.12, {"y": -0.32, "pitch": 0.55, "sp_lean": 0.45, "ch_lean": 0.35, "nod": 0.5, "l_fwd": 1.2, "r_fwd": 1.1, "l_elb": 1.6, "r_elb": 1.6, "l_out": 0.4, "r_out": 0.4,
			"ll_fwd": 1.1, "rl_fwd": 0.5, "ll_knee": 1.8, "rl_knee": 1.5, "ll_ank": -0.3, "rl_ank": 0.3}, "out"],
		[0.3, {"y": -0.5, "pitch": 2.6, "sp_lean": 0.6, "ch_lean": 0.5, "nod": 0.7, "l_fwd": 1.6, "r_fwd": 1.5, "l_elb": 2.0, "r_elb": 2.0, "l_out": 0.3, "r_out": 0.3,
			"ll_fwd": 1.9, "rl_fwd": 1.8, "ll_knee": 2.4, "rl_knee": 2.4, "ll_ank": 0.3, "rl_ank": 0.3}, "lin"],
		[0.48, {"y": -0.48, "pitch": 4.8, "sp_lean": 0.55, "ch_lean": 0.45, "nod": 0.6, "l_fwd": 1.4, "r_fwd": 1.4, "l_elb": 1.9, "r_elb": 1.9, "l_out": 0.35, "r_out": 0.35,
			"ll_fwd": 1.9, "rl_fwd": 1.7, "ll_knee": 2.4, "rl_knee": 2.3, "ll_ank": 0.3, "rl_ank": 0.3}, "lin"],
		[0.66, {"y": -0.26, "pitch": 6.283, "sp_lean": 0.3, "ch_lean": 0.2, "nod": 0.15, "l_fwd": 0.6, "r_fwd": 0.6, "l_elb": 1.0, "r_elb": 1.0, "l_out": 0.5, "r_out": 0.5,
			"ll_fwd": 1.1, "rl_fwd": 0.2, "ll_knee": 1.6, "rl_knee": 0.9, "ll_ank": -0.2, "rl_ank": 0.4}, "out"],
		[1.0, {"pitch": 6.283}, "io"]]},
	# ---- the posture fight: quick steps instead of a roll when squared up to someone, the
	# snap of a deflect, the deathblow, and the stamp on a thrust (the counter).
	# A step to the body's left (mirror it for the right). The way it goes is the controller's
	# business; the body only dips, shifts its weight and keeps its guard.
	"step_side": {"dur": 0.42, "lock": "all", "safe": [0.0, 0.6], "snap": 34.0, "keys": [
		[0.0, {}],
		[0.18, {"y": -0.12, "x": 0.06, "roll": -0.12, "sp_side": 0.1, "ch_side": 0.08, "tilt": -0.1, "@guard": 0.7,
			"ll_out": 0.42, "ll_knee": 0.55, "ll_fwd": 0.25, "rl_out": -0.05, "rl_knee": 0.5, "rl_fwd": -0.1, "ll_ank": 0.1, "rl_ank": 0.2}, "out"],
		[0.55, {"y": -0.1, "x": -0.02, "roll": 0.08, "sp_side": -0.06, "ch_side": -0.05, "@guard": 0.7,
			"ll_out": 0.12, "ll_knee": 0.45, "ll_fwd": 0.2, "rl_out": 0.25, "rl_knee": 0.4, "rl_fwd": 0.05}, "io"],
		[1.0, {}, "io"]]},
	"step_back": {"dur": 0.44, "lock": "all", "safe": [0.0, 0.6], "snap": 34.0, "keys": [
		[0.0, {}],
		[0.2, {"y": -0.14, "z": -0.05, "sp_lean": 0.22, "ch_lean": 0.12, "nod": -0.2, "@guard": 0.7,
			"ll_fwd": 0.55, "ll_knee": 0.7, "rl_fwd": -0.45, "rl_knee": 0.55, "ll_ank": -0.15, "rl_ank": 0.45}, "out"],
		[0.6, {"y": -0.1, "sp_lean": 0.12, "ch_lean": 0.06, "@guard": 0.7, "ll_fwd": 0.3, "ll_knee": 0.4, "rl_fwd": -0.1, "rl_knee": 0.45}, "io"],
		[1.0, {}, "io"]]},
	"step_fwd": {"dur": 0.42, "lock": "all", "safe": [0.0, 0.6], "snap": 34.0, "keys": [
		[0.0, {}],
		[0.2, {"y": -0.14, "z": 0.04, "sp_lean": 0.35, "ch_lean": 0.2, "nod": -0.25, "@guard": 0.6,
			"ll_fwd": 0.85, "ll_knee": 0.75, "rl_fwd": -0.55, "rl_knee": 0.35, "ll_ank": -0.2, "rl_ank": 0.5}, "out"],
		[0.6, {"y": -0.1, "sp_lean": 0.18, "ch_lean": 0.1, "@guard": 0.6, "ll_fwd": 0.4, "ll_knee": 0.4, "rl_fwd": -0.2, "rl_knee": 0.35}, "io"],
		[1.0, {}, "io"]]},
	# The guard snaps out to meet the blade: a sharp turn of the shoulders, then back.
	"deflect": {"dur": 0.3, "lock": "none", "snap": 44.0, "keys": [
		[0.0, {"@guard": 1.0}],
		[0.25, {"@guard": 1.0, "ch_twist": 0.32, "sp_twist": 0.1, "ch_lean": 0.14, "nod": 0.2, "y": -0.09, "lc_up": 0.12, "rc_up": 0.12}, "snap"],
		[1.0, {"@guard": 1.0}, "io"]]},
	# Finishing a broken enemy: a step in, the free hand on their shoulder, one straight thrust,
	# a moment's hold, and out. Nothing lands on you while you do it.
	"deathblow": {"dur": 1.25, "hit": 0.38, "lock": "all", "safe": [0.0, 1.0], "snap": 26.0,
		"move": [[0.18, 0.15], [0.38, 0.6], [0.66, 0.62], [1.0, 0.25]], "keys": [
		[0.0, {}],
		[0.22, {"r_fwd": -0.45, "r_out": 0.22, "r_elb": 2.0, "r_wr": 1.45, "r_rot": 0.0, "r_grip": 1.0, "ch_twist": -0.55, "sp_twist": -0.22,
			"l_fwd": 1.15, "l_out": 0.2, "l_elb": 0.45, "l_grip": 0.6, "y": -0.1, "sp_lean": 0.12, "nod": 0.1,
			"ll_fwd": 0.45, "ll_knee": 0.5, "rl_fwd": -0.35, "rl_knee": 0.35}, "out"],
		[0.36, {"r_fwd": 1.42, "r_out": -0.12, "r_elb": 0.12, "r_wr": 1.5, "r_grip": 1.0, "ch_twist": 0.45, "sp_twist": 0.2, "ch_lean": 0.2, "sp_lean": 0.25,
			"l_fwd": 0.95, "l_out": 0.35, "l_elb": 1.25, "l_grip": 1.0, "y": -0.15, "nod": 0.05,
			"ll_fwd": 0.78, "ll_knee": 0.78, "rl_fwd": -0.55, "rl_knee": 0.25, "ll_ank": -0.2, "rl_ank": 0.3}, "in"],
		[0.62, {"r_fwd": 1.36, "r_out": -0.1, "r_elb": 0.18, "r_wr": 1.45, "r_grip": 1.0, "ch_twist": 0.52, "sp_twist": 0.22, "ch_lean": 0.24, "sp_lean": 0.28,
			"l_fwd": 0.9, "l_out": 0.35, "l_elb": 1.3, "l_grip": 1.0, "y": -0.17, "nod": 0.12,
			"ll_fwd": 0.8, "ll_knee": 0.82, "rl_fwd": -0.55, "rl_knee": 0.28, "ll_ank": -0.2, "rl_ank": 0.3}, "lin"],
		[0.8, {"r_fwd": 0.35, "r_out": 0.65, "r_elb": 1.1, "r_wr": 0.6, "r_grip": 1.0, "ch_twist": -0.2, "sp_lean": 0.05,
			"l_fwd": 0.35, "l_out": 0.3, "l_elb": 0.6, "y": -0.08, "ll_fwd": 0.3, "ll_knee": 0.35, "rl_fwd": -0.1, "rl_knee": 0.3}, "io"],
		[1.0, {}, "io"]]},
	# Stepping into a thrust and stamping it flat: knee up, then down hard on the blade or the snout.
	"mikiri": {"dur": 0.8, "hit": 0.42, "lock": "all", "safe": [0.0, 0.8], "snap": 30.0,
		"move": [[0.15, 0.1], [0.42, 0.6], [1.0, 0.65]], "keys": [
		[0.0, {}],
		[0.26, {"y": 0.04, "rl_fwd": 1.45, "rl_knee": 1.7, "rl_ank": -0.2, "ll_fwd": -0.1, "ll_knee": 0.15, "sp_lean": -0.1, "ch_lean": -0.05,
			"l_fwd": 0.8, "l_out": 0.75, "l_elb": 0.5, "r_fwd": 0.6, "r_out": 0.8, "r_elb": 0.7, "nod": 0.25}, "out"],
		[0.42, {"y": -0.16, "rl_fwd": 0.45, "rl_knee": 0.35, "rl_ank": 0.1, "ll_fwd": -0.35, "ll_knee": 0.55, "sp_lean": 0.3, "ch_lean": 0.18,
			"l_fwd": 0.4, "l_out": 0.9, "l_elb": 0.4, "r_fwd": 0.9, "r_out": 0.5, "r_elb": 1.0, "nod": 0.45}, "in"],
		[0.6, {"y": -0.15, "rl_fwd": 0.45, "rl_knee": 0.4, "ll_fwd": -0.3, "ll_knee": 0.5, "sp_lean": 0.28, "ch_lean": 0.16,
			"l_fwd": 0.45, "l_out": 0.85, "l_elb": 0.45, "r_fwd": 0.85, "r_out": 0.5, "r_elb": 1.05, "nod": 0.4}, "out"],
		[1.0, {}, "io"]]},
	# A brigand's stab: blade drawn back to the hip, then everything behind one straight line.
	"thrust": {"dur": 1.0, "hit": 0.56, "lock": "all", "snap": 26.0, "move": [[0.42, -0.05], [0.58, 0.65], [1.0, 0.72]], "keys": [
		[0.0, {}],
		[0.4, {"r_fwd": -0.45, "r_out": 0.2, "r_elb": 2.0, "r_wr": 1.45, "r_grip": 1.0, "ch_twist": -0.6, "sp_twist": -0.25, "sp_lean": -0.05,
			"l_fwd": 0.9, "l_out": 0.25, "l_elb": 0.7, "y": -0.12, "ll_fwd": 0.5, "ll_knee": 0.55, "rl_fwd": -0.4, "rl_knee": 0.4}, "out"],
		[0.5, {"r_fwd": -0.5, "r_out": 0.22, "r_elb": 2.05, "r_wr": 1.45, "r_grip": 1.0, "ch_twist": -0.65, "sp_twist": -0.28, "sp_lean": -0.06,
			"l_fwd": 0.95, "l_out": 0.25, "l_elb": 0.7, "y": -0.13, "ll_fwd": 0.52, "ll_knee": 0.58, "rl_fwd": -0.42, "rl_knee": 0.42}, "lin"],
		[0.58, {"r_fwd": 1.45, "r_out": -0.1, "r_elb": 0.08, "r_wr": 1.52, "r_grip": 1.0, "ch_twist": 0.45, "sp_twist": 0.2, "sp_lean": 0.3, "ch_lean": 0.2,
			"l_fwd": 0.2, "l_out": 0.5, "l_elb": 0.5, "y": -0.18, "ll_fwd": 0.85, "ll_knee": 0.8, "rl_fwd": -0.6, "rl_knee": 0.22, "ll_ank": -0.2, "rl_ank": 0.35}, "in"],
		[0.8, {"r_fwd": 1.35, "r_out": -0.05, "r_elb": 0.15, "r_wr": 1.45, "r_grip": 1.0, "ch_twist": 0.4, "sp_twist": 0.18, "sp_lean": 0.25, "ch_lean": 0.18,
			"l_fwd": 0.2, "l_out": 0.5, "l_elb": 0.5, "y": -0.16, "ll_fwd": 0.8, "ll_knee": 0.75, "rl_fwd": -0.55, "rl_knee": 0.25}, "out"],
		[1.0, {}, "io"]]},
	# A low sweep at the shins: down on bent knees, the club wound round to the right, then across.
	"sweep": {"dur": 1.0, "hit": 0.55, "lock": "all", "snap": 24.0, "move": [[0.45, 0.0], [0.6, 0.35], [1.0, 0.4]], "keys": [
		[0.0, {}],
		[0.42, {"r_fwd": 0.55, "r_out": 1.45, "r_elb": 0.55, "r_wr": 0.9, "r_rot": 0.5, "r_grip": 1.0, "ch_twist": -0.95, "sp_twist": -0.4, "sp_lean": 0.25, "ch_lean": 0.2,
			"l_fwd": 0.6, "l_out": 0.55, "l_elb": 0.6, "y": -0.26, "ll_fwd": 0.7, "ll_knee": 1.0, "rl_fwd": -0.15, "rl_knee": 0.9, "ll_ank": -0.3, "rl_ank": 0.2}, "out"],
		[0.55, {"r_fwd": 0.7, "r_out": -0.75, "r_elb": 0.2, "r_wr": 0.95, "r_rot": -0.4, "r_grip": 1.0, "ch_twist": 0.7, "sp_twist": 0.3, "sp_lean": 0.35, "ch_lean": 0.25,
			"l_fwd": 0.3, "l_out": 0.8, "l_elb": 0.4, "y": -0.3, "ll_fwd": 0.75, "ll_knee": 1.05, "rl_fwd": -0.2, "rl_knee": 0.95, "ll_ank": -0.3, "rl_ank": 0.2}, "in"],
		[0.72, {"r_fwd": 0.6, "r_out": -1.05, "r_elb": 0.3, "r_wr": 0.9, "r_rot": -0.45, "r_grip": 1.0, "ch_twist": 0.85, "sp_twist": 0.32, "sp_lean": 0.3, "ch_lean": 0.22,
			"l_fwd": 0.3, "l_out": 0.8, "l_elb": 0.45, "y": -0.28, "ll_fwd": 0.72, "ll_knee": 1.0, "rl_fwd": -0.2, "rl_knee": 0.9}, "out"],
		[1.0, {}, "io"]]},
	# Posture broken: reeling, then down on one knee, head hanging, wide open. Held until replaced.
	"broken": {"dur": 1.0, "lock": "all", "loop": true, "snap": 16.0, "move": [[0.0, 0.0], [0.3, -0.45], [1.0, -0.5]], "keys": [
		[0.0, {}],
		[0.15, {"ch_lean": -0.5, "sp_lean": -0.3, "nod": -0.5, "l_fwd": 1.3, "l_out": 1.0, "r_fwd": 1.1, "r_out": 1.1, "l_elb": 0.4, "r_elb": 0.4,
			"y": -0.05, "ll_fwd": 0.4, "rl_fwd": -0.5}, "snap"],
		[0.5, {"y": -0.4, "ll_fwd": 1.35, "ll_knee": 1.55, "ll_ank": 0.2, "rl_fwd": -0.25, "rl_knee": 2.1, "rl_ank": 0.7, "sp_lean": 0.35, "ch_lean": 0.3, "nod": 0.55,
			"r_fwd": 0.25, "r_out": 0.25, "r_elb": 0.35, "l_fwd": 0.55, "l_out": 0.2, "l_elb": 1.0, "l_grip": 0.3}, "io"],
		[1.0, {"y": -0.42, "ll_fwd": 1.38, "ll_knee": 1.6, "ll_ank": 0.2, "rl_fwd": -0.22, "rl_knee": 2.15, "rl_ank": 0.72, "sp_lean": 0.38, "ch_lean": 0.32, "nod": 0.6,
			"r_fwd": 0.22, "r_out": 0.25, "r_elb": 0.35, "l_fwd": 0.6, "l_out": 0.2, "l_elb": 1.05, "l_grip": 0.3}, "out"]]},
	# ---- taking hits
	"hit_light": {"dur": 0.38, "lock": "none", "snap": 34.0, "keys": [
		[0.0, {}],
		[0.16, {"ch_lean": -0.3, "sp_lean": -0.1, "nod": -0.35, "ch_twist": 0.18, "l_fwd": 0.6, "l_out": 0.35, "l_elb": 1.0, "r_out": 0.4, "y": -0.04, "lc_up": 0.15, "rc_up": 0.15}, "snap"],
		[1.0, {}, "io"]]},
	"hit_heavy": {"dur": 0.68, "lock": "all", "snap": 30.0, "move": [[0.0, 0.0], [0.3, -0.55], [1.0, -0.65]], "keys": [
		[0.0, {}],
		[0.18, {"ch_lean": -0.45, "sp_lean": -0.25, "nod": -0.5, "ch_twist": 0.3, "l_fwd": 0.9, "l_out": 0.7, "l_elb": 0.6, "r_fwd": 0.7, "r_out": 0.8, "r_elb": 0.5,
			"y": -0.06, "ll_fwd": 0.3, "rl_fwd": -0.4, "rl_knee": 0.4, "lc_up": 0.2, "rc_up": 0.2}, "snap"],
		[0.45, {"ch_lean": 0.15, "sp_lean": 0.1, "nod": 0.2, "y": -0.12, "ll_fwd": 0.2, "rl_fwd": -0.3, "ll_knee": 0.45, "rl_knee": 0.6, "l_fwd": 0.4, "r_fwd": 0.3, "l_out": 0.5, "r_out": 0.5}, "out"],
		[1.0, {}, "io"]]},
	"stagger": {"dur": 1.15, "lock": "all", "snap": 20.0, "move": [[0.0, 0.0], [0.5, -1.1], [1.0, -1.25]], "keys": [
		[0.0, {}],
		[0.14, {"ch_lean": -0.5, "sp_lean": -0.3, "nod": -0.55, "l_fwd": 1.4, "l_out": 1.0, "r_fwd": 1.2, "r_out": 1.1, "l_elb": 0.4, "r_elb": 0.4, "y": -0.05, "ll_fwd": 0.4, "rl_fwd": -0.5}, "snap"],
		[0.34, {"ch_lean": -0.35, "sp_lean": -0.2, "nod": -0.3, "l_fwd": 1.8, "l_out": 1.2, "r_fwd": 0.6, "r_out": 1.3, "y": -0.1, "ll_fwd": -0.4, "rl_fwd": 0.3, "rl_knee": 0.5, "ll_knee": 0.2, "ch_side": 0.2}, "io"],
		[0.55, {"ch_lean": -0.2, "nod": -0.1, "l_fwd": 0.7, "l_out": 1.0, "r_fwd": 1.6, "r_out": 1.0, "y": -0.16, "ll_fwd": 0.5, "rl_fwd": -0.35, "ll_knee": 0.6, "rl_knee": 0.4, "ch_side": -0.25}, "io"],
		[0.78, {"ch_lean": 0.3, "sp_lean": 0.2, "nod": 0.3, "l_fwd": 0.3, "r_fwd": 0.3, "l_out": 0.6, "r_out": 0.6, "y": -0.2, "ll_knee": 0.7, "rl_knee": 0.7, "ll_fwd": 0.4, "rl_fwd": 0.2}, "io"],
		[1.0, {}, "io"]]},
	"death": {"dur": 1.7, "hit": 0.78, "lock": "all", "loop": true, "snap": 14.0, "keys": [
		[0.0, {}],
		[0.16, {"ch_lean": -0.4, "nod": -0.5, "l_fwd": 1.0, "r_fwd": 0.8, "l_out": 0.8, "r_out": 0.8, "y": -0.05}, "snap"],
		[0.45, {"y": -0.5, "ch_lean": 0.45, "sp_lean": 0.2, "nod": 0.55, "ll_fwd": 1.5, "rl_fwd": 0.2, "ll_knee": 2.3, "rl_knee": 2.5, "ll_ank": -0.6, "rl_ank": 0.9,
			"l_fwd": 0.2, "r_fwd": 0.25, "l_out": 0.2, "r_out": 0.25, "l_elb": 0.4, "r_elb": 0.5, "pitch": 0.15}, "io"],
		[0.78, {"y": -0.7, "pitch": 1.35, "roll": 0.2, "ch_lean": 0.1, "nod": -0.4, "turn": 0.6, "ll_fwd": 0.3, "rl_fwd": 0.6, "ll_knee": 0.5, "rl_knee": 0.9, "ll_ank": 0.5, "rl_ank": 0.6,
			"l_fwd": 2.8, "r_fwd": 2.2, "l_out": 0.5, "r_out": 0.9, "l_elb": 0.3, "r_elb": 0.8, "l_grip": 0.2, "r_grip": 0.2}, "in"],
		[1.0, {"y": -0.79, "pitch": 1.5, "roll": 0.22, "ch_lean": 0.05, "nod": -0.45, "turn": 0.7, "ll_fwd": 0.25, "rl_fwd": 0.65, "ll_knee": 0.45, "rl_knee": 1.0, "ll_ank": 0.55, "rl_ank": 0.65,
			"l_fwd": 2.9, "r_fwd": 2.0, "l_out": 0.55, "r_out": 1.0, "l_elb": 0.25, "r_elb": 0.9, "l_grip": 0.1, "r_grip": 0.1}, "out"]]},
	# ---- work
	"chop": {"dur": 0.86, "hit": 0.58, "lock": "all", "snap": 24.0, "keys": [
		[0.0, {}],
		[0.42, {"r_fwd": 1.55, "r_out": 1.45, "r_elb": 1.35, "r_wr": -0.35, "r_rot": 0.2, "r_wrs": 0.0, "r_grip": 1.0, "@both": 1.0,
			"ch_twist": -0.85, "sp_twist": -0.35, "y": -0.07, "ll_fwd": 0.3, "rl_fwd": -0.3, "ll_knee": 0.3, "rl_knee": 0.38, "turn": -0.25, "ch_side": 0.08}, "out"],
		[0.58, {"r_fwd": 1.35, "r_out": -0.15, "r_elb": 0.25, "r_wr": 0.0, "r_rot": -0.25, "r_wrs": 0.0, "r_grip": 1.0, "@both": 1.0,
			"ch_twist": 0.35, "sp_twist": 0.15, "ch_lean": 0.12, "y": -0.11, "ll_fwd": 0.35, "rl_fwd": -0.32, "ll_knee": 0.38, "rl_knee": 0.3, "turn": 0.1}, "in"],
		[0.66, {"r_fwd": 1.3, "r_out": -0.05, "r_elb": 0.3, "r_wr": 0.0, "r_rot": -0.2, "r_grip": 1.0, "@both": 1.0,
			"ch_twist": 0.25, "sp_twist": 0.1, "ch_lean": 0.1, "y": -0.11, "ll_fwd": 0.35, "rl_fwd": -0.32, "ll_knee": 0.38, "rl_knee": 0.3, "turn": 0.05}, "out"],
		[1.0, {}, "io"]]},
	"mine": {"dur": 0.9, "hit": 0.6, "lock": "all", "snap": 24.0, "keys": [
		[0.0, {}],
		[0.44, {"r_fwd": 3.0, "r_out": 0.3, "r_elb": 1.5, "r_wr": -0.55, "r_grip": 1.0, "@both": 1.0, "sp_lean": -0.18, "ch_lean": -0.12, "nod": -0.2,
			"y": -0.04, "ll_fwd": 0.25, "rl_fwd": -0.25, "ll_knee": 0.2, "rl_knee": 0.25}, "out"],
		[0.6, {"r_fwd": 0.95, "r_out": 0.1, "r_elb": 0.1, "r_wr": 0.5, "r_grip": 1.0, "@both": 1.0, "sp_lean": 0.4, "ch_lean": 0.3, "nod": 0.35,
			"y": -0.2, "ll_fwd": 0.45, "rl_fwd": -0.25, "ll_knee": 0.6, "rl_knee": 0.45}, "in"],
		[0.7, {"r_fwd": 1.0, "r_out": 0.1, "r_elb": 0.15, "r_wr": 0.45, "r_grip": 1.0, "@both": 1.0, "sp_lean": 0.36, "ch_lean": 0.28, "nod": 0.3,
			"y": -0.19, "ll_fwd": 0.45, "rl_fwd": -0.25, "ll_knee": 0.58, "rl_knee": 0.44}, "out"],
		[1.0, {}, "io"]]},
	"gather": {"dur": 1.0, "hit": 0.55, "lock": "all", "snap": 16.0, "keys": [
		[0.0, {}],
		[0.3, {"sp_lean": 0.45, "ch_lean": 0.3, "nod": 0.45, "y": -0.3, "ll_fwd": 0.9, "rl_fwd": 0.2, "ll_knee": 1.3, "rl_knee": 1.0, "ll_ank": -0.4, "rl_ank": 0.4,
			"r_fwd": 1.0, "r_out": 0.0, "r_elb": 0.5, "r_grip": 0.2, "l_fwd": 0.9, "l_out": 0.1, "l_elb": 0.6, "l_grip": 0.2}, "out"],
		[0.5, {"sp_lean": 0.5, "ch_lean": 0.35, "nod": 0.5, "y": -0.32, "ll_fwd": 0.9, "rl_fwd": 0.2, "ll_knee": 1.35, "rl_knee": 1.05, "ll_ank": -0.4, "rl_ank": 0.4,
			"r_fwd": 1.15, "r_out": -0.05, "r_elb": 0.35, "r_grip": 1.0, "l_fwd": 1.05, "l_out": 0.05, "l_elb": 0.45, "l_grip": 0.3}, "io"],
		[0.62, {"sp_lean": 0.4, "ch_lean": 0.25, "nod": 0.4, "y": -0.3, "ll_fwd": 0.9, "rl_fwd": 0.2, "ll_knee": 1.3, "rl_knee": 1.0, "ll_ank": -0.4, "rl_ank": 0.4,
			"r_fwd": 0.8, "r_out": 0.1, "r_elb": 1.1, "r_grip": 1.0, "l_fwd": 0.9, "l_out": 0.1, "l_elb": 0.6, "l_grip": 0.6}, "snap"],
		[1.0, {}, "io"]]},
	"pick_up": {"dur": 0.85, "hit": 0.45, "lock": "all", "snap": 18.0, "keys": [
		[0.0, {}],
		[0.4, {"sp_lean": 0.55, "ch_lean": 0.35, "nod": 0.4, "y": -0.34, "ll_fwd": 1.0, "rl_fwd": 0.35, "ll_knee": 1.5, "rl_knee": 1.25, "ll_ank": -0.45, "rl_ank": 0.35,
			"r_fwd": 1.05, "r_out": 0.15, "r_elb": 0.2, "r_grip": 0.0, "l_fwd": 0.2, "l_out": 0.3, "l_elb": 0.8}, "out"],
		[0.5, {"sp_lean": 0.52, "ch_lean": 0.32, "nod": 0.35, "y": -0.33, "ll_fwd": 1.0, "rl_fwd": 0.35, "ll_knee": 1.5, "rl_knee": 1.25, "ll_ank": -0.45, "rl_ank": 0.35,
			"r_fwd": 1.0, "r_out": 0.15, "r_elb": 0.3, "r_grip": 1.0, "l_fwd": 0.2, "l_out": 0.3, "l_elb": 0.8}, "snap"],
		[1.0, {}, "io"]]},
	"eat": {"dur": 1.5, "hit": 0.62, "lock": "none", "snap": 14.0, "keys": [
		[0.0, {}],
		[0.2, {"r_fwd": 1.35, "r_out": -0.25, "r_elb": 2.35, "r_wr": 0.3, "r_grip": 0.8, "nod": 0.1}, "out"],
		[0.35, {"r_fwd": 1.4, "r_out": -0.3, "r_elb": 2.45, "r_wr": 0.35, "r_grip": 0.8, "nod": 0.18}, "io"],
		[0.5, {"r_fwd": 1.2, "r_out": -0.2, "r_elb": 2.2, "r_wr": 0.2, "r_grip": 0.8, "nod": 0.0}, "io"],
		[0.62, {"r_fwd": 1.4, "r_out": -0.3, "r_elb": 2.45, "r_wr": 0.35, "r_grip": 0.8, "nod": 0.2}, "io"],
		[0.8, {"r_fwd": 0.6, "r_out": 0.0, "r_elb": 1.6, "r_grip": 0.6, "nod": -0.05, "tilt": 0.08}, "io"],
		[1.0, {}, "io"]]},
	"drink": {"dur": 1.4, "hit": 0.6, "lock": "none", "snap": 14.0, "keys": [
		[0.0, {}],
		[0.25, {"r_fwd": 1.7, "r_out": -0.2, "r_elb": 2.1, "r_wr": -0.2, "r_grip": 1.0, "nod": -0.1}, "out"],
		[0.45, {"r_fwd": 2.2, "r_out": -0.25, "r_elb": 2.0, "r_wr": -0.5, "r_grip": 1.0, "nod": -0.55, "ch_lean": -0.15}, "io"],
		[0.75, {"r_fwd": 2.25, "r_out": -0.25, "r_elb": 1.95, "r_wr": -0.55, "r_grip": 1.0, "nod": -0.6, "ch_lean": -0.18}, "lin"],
		[0.88, {"r_fwd": 0.8, "r_out": 0.0, "r_elb": 1.2, "r_grip": 0.8, "nod": 0.1, "ch_lean": 0.05}, "io"],
		[1.0, {}, "io"]]},
	# Building: three good knocks with the hammer.
	"build": {"dur": 1.35, "hit": [0.3, 0.56, 0.82], "lock": "all", "snap": 26.0, "keys": [
		[0.0, {}],
		[0.18, {"r_fwd": 2.2, "r_out": 0.3, "r_elb": 1.7, "r_wr": -0.5, "r_grip": 1.0, "sp_lean": 0.2, "ch_lean": 0.1, "y": -0.12, "ll_fwd": 0.4, "ll_knee": 0.5, "rl_knee": 0.35, "l_fwd": 1.1, "l_elb": 0.8, "l_out": 0.1}, "out"],
		[0.3, {"r_fwd": 1.0, "r_out": 0.15, "r_elb": 0.7, "r_wr": 0.5, "r_grip": 1.0, "sp_lean": 0.3, "ch_lean": 0.18, "y": -0.14, "ll_fwd": 0.4, "ll_knee": 0.52, "rl_knee": 0.37, "l_fwd": 1.1, "l_elb": 0.8, "l_out": 0.1}, "in"],
		[0.44, {"r_fwd": 2.1, "r_out": 0.3, "r_elb": 1.7, "r_wr": -0.5, "r_grip": 1.0, "sp_lean": 0.2, "ch_lean": 0.1, "y": -0.12, "ll_fwd": 0.4, "ll_knee": 0.5, "rl_knee": 0.35, "l_fwd": 1.1, "l_elb": 0.8, "l_out": 0.1}, "out"],
		[0.56, {"r_fwd": 1.0, "r_out": 0.15, "r_elb": 0.7, "r_wr": 0.5, "r_grip": 1.0, "sp_lean": 0.3, "ch_lean": 0.18, "y": -0.14, "ll_fwd": 0.4, "ll_knee": 0.52, "rl_knee": 0.37, "l_fwd": 1.1, "l_elb": 0.8, "l_out": 0.1}, "in"],
		[0.7, {"r_fwd": 2.3, "r_out": 0.3, "r_elb": 1.8, "r_wr": -0.6, "r_grip": 1.0, "sp_lean": 0.15, "ch_lean": 0.08, "y": -0.12, "ll_fwd": 0.4, "ll_knee": 0.5, "rl_knee": 0.35, "l_fwd": 1.1, "l_elb": 0.8, "l_out": 0.1}, "out"],
		[0.82, {"r_fwd": 0.95, "r_out": 0.15, "r_elb": 0.65, "r_wr": 0.55, "r_grip": 1.0, "sp_lean": 0.32, "ch_lean": 0.2, "y": -0.15, "ll_fwd": 0.4, "ll_knee": 0.53, "rl_knee": 0.38, "l_fwd": 1.1, "l_elb": 0.8, "l_out": 0.1}, "in"],
		[1.0, {}, "io"]]},
	"interact": {"dur": 0.65, "hit": 0.42, "lock": "all", "snap": 18.0, "keys": [
		[0.0, {}],
		[0.42, {"r_fwd": 1.45, "r_out": 0.05, "r_elb": 0.35, "r_wr": -0.2, "r_grip": 0.3, "ch_lean": 0.12, "ch_twist": 0.1, "ll_fwd": 0.25, "ll_knee": 0.2}, "out"],
		[0.55, {"r_fwd": 1.4, "r_out": 0.05, "r_elb": 0.4, "r_wr": -0.1, "r_grip": 0.8, "ch_lean": 0.1, "ch_twist": 0.1, "ll_fwd": 0.25, "ll_knee": 0.2}, "io"],
		[1.0, {}, "io"]]},
	# Reaching over the shoulder (or to the hip) for whatever is put away there.
	"draw": {"dur": 0.5, "hit": 0.36, "lock": "none", "snap": 22.0, "keys": [
		[0.0, {}],
		[0.36, {"@reach": 1.0, "r_grip": 1.0}, "out"],
		[1.0, {}, "io"]]},
	"sheathe": {"dur": 0.55, "hit": 0.5, "lock": "none", "snap": 22.0, "keys": [
		[0.0, {}],
		[0.5, {"@reach": 1.0, "r_grip": 1.0}, "io"],
		[1.0, {}, "io"]]},
	# Two fingers in the mouth: Pudding, here.
	"whistle": {"dur": 0.95, "hit": 0.35, "lock": "none", "snap": 18.0, "keys": [
		[0.0, {}],
		[0.25, {"l_fwd": 1.25, "l_out": 0.3, "l_elb": 2.4, "l_wr": 0.4, "l_grip": 0.5, "nod": -0.12, "ch_lean": -0.06}, "out"],
		[0.7, {"l_fwd": 1.3, "l_out": 0.32, "l_elb": 2.45, "l_wr": 0.4, "l_grip": 0.5, "nod": -0.18, "ch_lean": -0.08}, "lin"],
		[1.0, {}, "io"]]},
	"land_hard": {"dur": 0.55, "lock": "all", "snap": 30.0, "keys": [
		[0.0, {"y": -0.36, "ll_knee": 1.5, "rl_knee": 1.4, "ll_fwd": 0.8, "rl_fwd": 0.7, "ll_ank": -0.6, "rl_ank": -0.6, "sp_lean": 0.5, "ch_lean": 0.3, "l_fwd": 0.5, "r_fwd": 0.5, "l_out": 0.6, "r_out": 0.6}],
		[0.3, {"y": -0.3, "ll_knee": 1.3, "rl_knee": 1.2, "ll_fwd": 0.7, "rl_fwd": 0.6, "ll_ank": -0.5, "rl_ank": -0.5, "sp_lean": 0.45, "ch_lean": 0.25, "l_fwd": 0.4, "r_fwd": 0.4, "l_out": 0.5, "r_out": 0.5}, "out"],
		[1.0, {}, "io"]]},
	# ---- from the saddle
	"mounted_swing_l": {"dur": 0.6, "hit": 0.42, "lock": "none", "snap": 26.0, "keys": [
		[0.0, {}],
		[0.28, {"r_fwd": 2.6, "r_out": 0.6, "r_elb": 1.4, "r_wr": -0.4, "r_grip": 1.0, "ch_twist": -0.3, "sp_twist": -0.1, "ch_side": -0.1, "turn": 0.3}, "out"],
		[0.42, {"r_fwd": 1.0, "r_out": -1.0, "r_elb": 0.2, "r_wr": 0.3, "r_rot": -0.3, "r_grip": 1.0, "ch_twist": 0.85, "sp_twist": 0.3, "ch_side": -0.25, "ch_lean": 0.25, "turn": 0.5}, "in"],
		[0.62, {"r_fwd": 0.6, "r_out": -1.1, "r_elb": 0.3, "r_wr": 0.45, "r_rot": -0.35, "r_grip": 1.0, "ch_twist": 0.95, "sp_twist": 0.32, "ch_side": -0.22, "ch_lean": 0.28, "turn": 0.5}, "out"],
		[1.0, {}, "io"]]},
	"mounted_swing_r": {"dur": 0.6, "hit": 0.42, "lock": "none", "snap": 26.0, "keys": [
		[0.0, {}],
		[0.28, {"r_fwd": 2.7, "r_out": -0.2, "r_elb": 1.5, "r_wr": -0.4, "r_grip": 1.0, "ch_twist": 0.35, "sp_twist": 0.12, "turn": -0.2}, "out"],
		[0.42, {"r_fwd": 0.9, "r_out": 1.3, "r_elb": 0.2, "r_wr": 0.35, "r_rot": 0.3, "r_grip": 1.0, "ch_twist": -0.75, "sp_twist": -0.28, "ch_side": 0.3, "ch_lean": 0.2, "turn": -0.5}, "in"],
		[0.62, {"r_fwd": 0.55, "r_out": 1.45, "r_elb": 0.3, "r_wr": 0.5, "r_rot": 0.35, "r_grip": 1.0, "ch_twist": -0.85, "sp_twist": -0.3, "ch_side": 0.3, "ch_lean": 0.22, "turn": -0.5}, "out"],
		[1.0, {}, "io"]]},
	# Up from the horse's left side: hands to the saddle, foot in the stirrup, spring, leg over.
	# (The rider's path through the air is worked out by whoever plays it: see path_mount().)
	"mount": {"dur": 1.05, "lock": "all", "snap": 18.0, "keys": [
		[0.0, {}],
		[0.2, {"l_fwd": 2.0, "l_out": -0.3, "l_elb": 0.9, "l_grip": 1.0, "r_fwd": 1.9, "r_out": 0.1, "r_elb": 1.0, "r_grip": 1.0, "ch_twist": -0.35, "turn": -0.4,
			"ll_fwd": 1.4, "ll_out": 0.35, "ll_knee": 1.9, "ll_ank": -0.2, "rl_knee": 0.3, "y": -0.05, "sp_lean": 0.15}, "io"],
		[0.45, {"l_fwd": 1.6, "l_out": -0.4, "l_elb": 0.5, "l_grip": 1.0, "r_fwd": 1.5, "r_out": -0.2, "r_elb": 0.5, "r_grip": 1.0, "ch_twist": -0.5, "turn": -0.3,
			"ll_fwd": 0.9, "ll_out": 0.3, "ll_knee": 1.0, "rl_fwd": -0.9, "rl_out": 0.9, "rl_knee": 0.6, "sp_lean": 0.45, "ch_lean": 0.2}, "in"],
		[0.72, {"l_fwd": 0.9, "l_out": 0.0, "l_elb": 1.0, "l_grip": 1.0, "r_fwd": 0.8, "r_out": 0.2, "r_elb": 1.0, "r_grip": 1.0, "ch_twist": -0.1, "turn": 0.0,
			"ll_fwd": 1.0, "ll_out": 0.5, "ll_knee": 1.3, "rl_fwd": 0.5, "rl_out": 0.95, "rl_knee": 1.0, "sp_lean": 0.25}, "io"],
		[1.0, {"@ride": 1.0}, "io"]]},
	"dismount": {"dur": 0.95, "lock": "all", "snap": 18.0, "keys": [
		[0.0, {"@ride": 1.0}],
		[0.3, {"l_fwd": 0.9, "l_out": 0.0, "l_elb": 1.0, "l_grip": 1.0, "r_fwd": 1.0, "r_out": 0.0, "r_elb": 0.8, "r_grip": 1.0, "sp_lean": 0.45, "ch_lean": 0.2,
			"ll_fwd": 0.9, "ll_out": 0.45, "ll_knee": 1.2, "rl_fwd": -0.8, "rl_out": 1.0, "rl_knee": 0.7}, "io"],
		[0.6, {"l_fwd": 1.5, "l_out": -0.3, "l_elb": 0.6, "l_grip": 1.0, "r_fwd": 1.3, "r_out": -0.2, "r_elb": 0.6, "r_grip": 1.0, "ch_twist": -0.4, "turn": -0.3,
			"ll_fwd": 0.3, "ll_out": 0.2, "ll_knee": 0.6, "rl_fwd": -0.1, "rl_out": 0.2, "rl_knee": 0.4, "sp_lean": 0.3}, "io"],
		[0.8, {"y": -0.16, "ll_fwd": 0.6, "rl_fwd": 0.5, "ll_knee": 1.1, "rl_knee": 1.0, "ll_ank": -0.4, "rl_ank": -0.4, "sp_lean": 0.25, "l_fwd": 0.5, "r_fwd": 0.4, "l_out": 0.4, "r_out": 0.4}, "in"],
		[1.0, {}, "io"]]},
}

## Every name the Hero interface plays (see survival_contract.md), all present above.
const CONTRACT_ACTIONS := ["attack_1", "attack_2", "attack_3", "heavy", "block_start", "block_hold", "block_end", "roll",
	"hit_light", "hit_heavy", "stagger", "death", "chop", "mine", "gather", "pick_up", "eat", "drink", "build", "interact",
	"draw", "sheathe", "mounted_swing_l", "mounted_swing_r", "mount", "dismount"]


## What the controller tells the body every frame.
class Drive:
	## Speed over the ground in m/s, split into along the facing (+ forward) and across it (+ to the left).
	var fwd := 0.0
	var side := 0.0
	## Turning, rad/s (+ = to the left).
	var turn := 0.0
	var grounded := true
	var vy := 0.0
	## Water depth at the feet, and whether afloat.
	var water := 0.0
	var swim := false
	## 0..1 out of breath.
	var tired := 0.0
	## 0..1 weapon up and ready (locked on, fighting).
	var ready := 0.0
	## Ground slope along the facing (rise per metre).
	var slope := 0.0
	## World point to look at, or null.
	var look_at = null
	## Sat on a horse: its actor (scripts/actors/horse.gd Horse), or null.
	var horse = null
	## Rising in the stirrups at a gallop (0..1), leaning into it.
	var gallop := 0.0


class Body:
	const Self_ = preload("res://scripts/survival/hero/body.gd")

	var root: Node3D = B.pivot()
	var joints := {}  # name -> pivot
	var rig: RigM.Rig
	var grip_l: Node3D
	var grip_r: Node3D
	## Where things are carried when put away.
	var slot_back: Node3D
	var slot_hip: Node3D
	var slot_hip_l: Node3D
	var forearm_l: Node3D  # the shield rides here

	## Called with (action, "hit") at the moment of contact and (action, "end") at the end.
	var on_event = null
	## Called with (foot: 0 left / 1 right, power 0..1) when a foot comes down.
	var on_step = null

	# The pose: what the joints show (eased), and what they are chasing this frame.
	var pose := PackedFloat32Array()
	var target := PackedFloat32Array()
	var base := PackedFloat32Array()
	var _act_pose := PackedFloat32Array()
	var snap := 14.0

	# Locomotion.
	var time := 0.0
	var phase := 0.0
	var _walk_w := 1.0
	var _run_w := 0.0
	var _sprint_w := 0.0
	var _move := 0.0
	var _air := 0.0
	var _swim := 0.0
	var _wade := 0.0
	var _ride := 0.0
	var _strafe := 0.0
	var _back := 0.0
	var _turn_step := 0.0
	var land := M.Spring.new(160, 12)
	var flinch := M.Spring.new(140, 10)
	var seat := M.Spring.new(220, 10)
	var _was_grounded := true
	var _prev_mount_y := 0.0
	var _prev_mount_v := 0.0
	var _shift_t := 4.0
	var _shift := 0.0
	var _shift_w := 0.0
	var _look_yaw := 0.0
	var _look_pitch := 0.0
	var _glance_t := 3.0
	var _glance := 0.0
	var _blink := 0.0
	var _foot_down := [true, true]

	# The action playing, if any.
	var action := ""
	var action_t := 0.0
	var action_speed := 1.0
	var action_mirror := false
	var _def: Dictionary = {}
	var _keys: Array = []  # [[t, PackedFloat32Array (NAN = base), ease], ...]
	var _used := PackedInt32Array()
	var _hits: Array = []
	var _hit_i := 0
	var _move_prev := 0.0
	## Metres the body stepped forward this frame (an action's root motion).
	var motion := 0.0
	## While set, the arms hold this "@" pose amount (guard, reach...), from the action keys.
	var _macro := {}

	# What is in the hands: id per hand, and whether the main one is put away.
	var item_main := "none"
	var item_off := "none"
	var stowed := false
	var _item_nodes := {}  # hand -> MeshInstance3D
	var _torch_light: OmniLight3D
	var _flame: MeshInstance3D

	static var _flame_mat: StandardMaterial3D

	## The creator's squire ("custom"): its own material (shaders/hero.gdshader, which paints
	## the face), and the pieces worn over the body: "head", "hair", "beard" (MeshInstance3Ds
	## on the same skeleton). morphs: the face's shape keys as set (name -> -1..1).
	var material: ShaderMaterial
	var parts := {}
	var morphs := {}

	func _init(look_id := "squire", mesh: Mesh = null) -> void:
		pose.resize(N_CH)
		target.resize(N_CH)
		base.resize(N_CH)
		_act_pose.resize(N_CH)
		for j: Array in HeroModel.JOINTS:
			var parent: Node3D = root if j[1] == "" else joints[j[1]]
			var off: Vector3 = j[2]
			joints[j[0]] = B.pivot(off.x, off.y, off.z, parent)
		grip_l = B.pivot(HeroModel.GRIP_L.x, HeroModel.GRIP_L.y, HeroModel.GRIP_L.z, joints.hand_l)
		grip_r = B.pivot(HeroModel.GRIP_R.x, HeroModel.GRIP_R.y, HeroModel.GRIP_R.z, joints.hand_r)
		forearm_l = B.pivot(0.0, -0.16, 0.0, joints.elbow_l)
		slot_back = B.pivot(0.0, 0.12, -0.17, joints.chest)
		slot_back.rotation = Vector3(-0.15, 0.0, 2.45)
		slot_hip = B.pivot(-0.19, -0.02, 0.02, joints.hips)
		slot_hip.rotation = Vector3(2.1, 0.0, 0.18)
		slot_hip_l = B.pivot(0.19, -0.02, 0.02, joints.hips)
		slot_hip_l.rotation = Vector3(2.1, 0.0, -0.18)
		rig = RigM.Rig.new(root)
		for b: Array in HeroModel.BONES:
			rig.bone(b[0], joints[b[0]], b[1])
		if look_id == "custom" and mesh == null and HeroModel.custom_baked():
			material = ShaderMaterial.new()
			material.shader = load("res://shaders/hero.gdshader")
			rig.attach(HeroModel.custom_part("body"), material)
			set_part("head", HeroModel.custom_part("head"))
		else:
			var m := mesh if mesh != null else HeroModel.mesh_for("squire" if look_id == "custom" else look_id)
			rig.attach(m, HorseM.skin_material())
		_stand_pose(target)
		pose = target.duplicate()
		_apply()

	# ------------------------------------------------------------------ the creator's pieces

	## Wear `m` as the piece `slot` ("head", "hair", "beard"); null takes it off.
	func set_part(slot: String, m: Mesh) -> void:
		if parts.has(slot):
			var old: Node3D = parts[slot]
			old.queue_free() if old.is_inside_tree() else old.free()
			parts.erase(slot)
		if m == null or rig.mesh == null:
			return
		var mi := MeshInstance3D.new()
		mi.name = slot.capitalize()
		mi.mesh = m
		mi.material_override = material if material != null else HorseM.skin_material()
		mi.skin = rig.mesh.skin
		rig.skel.add_child(mi)
		mi.skeleton = NodePath("..")
		mi.custom_aabb = m.get_aabb().grow(1.6)
		parts[slot] = mi
		for k: String in morphs:
			var i := mi.find_blend_shape_by_name(StringName(k))
			if i >= 0:
				mi.set_blend_shape_value(i, morphs[k])

	## Set one of the face's shape keys (HeroModel.MORPHS) on every piece that has it.
	func set_morph(key: String, w: float) -> void:
		morphs[key] = w
		for mi: MeshInstance3D in parts.values():
			var i := mi.find_blend_shape_by_name(StringName(key))
			if i >= 0:
				mi.set_blend_shape_value(i, w)

	# ------------------------------------------------------------------ held things

	## Put `id` in a hand ("main" or "off"); "none" empties it. Torch and shield go in the
	## off hand whichever hand is asked.
	func set_item(hand: String, id: String) -> void:
		if id != "none" and HeroModel.ITEMS.has(id) and HeroModel.ITEMS[id].hand == "off":
			hand = "off"
		if hand == "main":
			item_main = id
		else:
			item_off = id
		_build_item(hand)

	func _build_item(hand: String) -> void:
		if _item_nodes.has(hand):
			var old: Node3D = _item_nodes[hand]
			old.queue_free() if old.is_inside_tree() else old.free()
			_item_nodes.erase(hand)
		if hand == "off":
			_torch_light = null
			_flame = null
		var id := item_main if hand == "main" else item_off
		if id == "none" or not HeroModel.ITEMS.has(id):
			return
		var mi := MeshInstance3D.new()
		mi.mesh = HeroModel.tool_mesh(id)
		mi.material_override = HorseM.skin_material()
		_item_nodes[hand] = mi
		if id == "shield":
			forearm_l.add_child(mi)
		elif hand == "off":
			grip_l.add_child(mi)
		else:
			_place_main()
		if id == "torch":
			_add_flame(mi)

	## The main hand's thing goes in the fist, or on the back or hip when put away.
	func _place_main() -> void:
		if not _item_nodes.has("main"):
			return
		var mi: Node3D = _item_nodes.main
		var where: Node3D = grip_r
		if stowed:
			where = slot_back if HeroModel.ITEMS[item_main].stow == "back" else slot_hip
		if mi.get_parent() != where:
			if mi.get_parent() != null:
				mi.get_parent().remove_child(mi)
			where.add_child(mi)
		mi.position = Vector3.ZERO
		mi.rotation = Vector3.ZERO
		if stowed and where == slot_back:
			mi.position = Vector3(0, 0, -0.22)

	func set_stowed(s: bool) -> void:
		stowed = s
		_place_main()

	func _add_flame(parent: Node3D) -> void:
		if _flame_mat == null:
			_flame_mat = StandardMaterial3D.new()
			_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			_flame_mat.albedo_color = Color(1.0, 0.55, 0.18, 0.85)
			_flame_mat.vertex_color_use_as_albedo = true
			_flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var f := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.06
		sm.height = 0.2
		sm.radial_segments = 10
		sm.rings = 6
		f.mesh = sm
		f.material_override = _flame_mat
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.position = Vector3(0, 0, 0.56)
		f.rotation.x = PI / 2.0
		parent.add_child(f)
		var core := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radius = 0.032
		cm.height = 0.1
		core.mesh = cm
		var core_mat := _flame_mat.duplicate()
		core_mat.albedo_color = Color(1.0, 0.85, 0.45, 0.9)
		core.material_override = core_mat
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		core.position = Vector3(0, -0.02, 0)
		f.add_child(core)
		_flame = f
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.68, 0.38)
		l.light_energy = 1.6
		l.omni_range = 9.0
		l.omni_attenuation = 1.3
		var q: String = Settings.values.get("quality", "high")
		l.shadow_enabled = q == "high" and Settings.values.get("shadows", true)
		l.position = Vector3(0, 0, 0.62)
		parent.add_child(l)
		_torch_light = l

	## World position of the working end of what is in the main hand (or the fist).
	func tip_world() -> Vector3:
		var g := _xf(grip_r)
		if item_main == "none" or stowed or not HeroModel.ITEMS.has(item_main):
			return g.origin
		return g * (HeroModel.ITEMS[item_main].tip as Vector3)

	static func _xf(n: Node3D) -> Transform3D:
		if n.is_inside_tree():
			return n.global_transform
		var xf := n.transform
		var p = n.get_parent()
		while p is Node3D:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		return xf

	func hand_world(left := false) -> Vector3:
		return _xf(grip_l if left else grip_r).origin

	func head_world() -> Vector3:
		return _xf(joints.head).origin + Vector3(0, 0.1, 0)

	# ------------------------------------------------------------------ actions

	## Start an action (see ACTIONS). Returns its length in seconds ("loop" actions: the
	## time to settle into the held pose). mirror: the left-handed image (from the right side).
	## mask "upper": only the chest, head and arms move (in the saddle, the legs stay put).
	func play(name: String, speed := 1.0, mirror := false, mask := "full") -> float:
		if not ACTIONS.has(name):
			push_warning("body: no action " + name)
			return 0.0
		if action != "" and action != name and on_event != null:
			on_event.call(action, "end")  # cut short: whoever waits for it hears it end
		action = name
		action_t = 0.0
		action_speed = maxf(speed, 0.05)
		action_mirror = mirror
		_def = ACTIONS[name]
		_keys = []
		var used := {}
		for k: Array in _def.keys:
			var vals := PackedFloat32Array()
			vals.resize(N_CH)
			vals.fill(NAN)
			var src: Dictionary = k[1]
			for cname: String in src:
				if cname.begins_with("@"):
					continue
				var ci := NAMES.find(cname)
				if ci < 0:
					push_warning("body: %s has no channel %s" % [name, cname])
					continue
				if mirror:
					ci = _mirror_index(ci)
				if mask == "upper" and (ci < SP_LEAN or ci >= LL_FWD):
					continue
				vals[ci] = -float(src[cname]) if (mirror and ci in FLIP) else float(src[cname])
				used[ci] = true
			_keys.append([float(k[0]), vals, k[2] if k.size() > 2 else "io", src])
		_used = PackedInt32Array(used.keys())
		var h = _def.get("hit", [])
		_hits = h if h is Array else [h]
		_hit_i = 0
		_move_prev = 0.0
		return float(_def.dur) / action_speed

	func stop_action() -> void:
		if action != "" and on_event != null:
			on_event.call(action, "end")
		action = ""

	func busy() -> bool:
		return action != "" and _def.get("lock", "all") != "none"

	## What the player may still do: "all" (nothing), "slow" or "none".
	func lock() -> String:
		return "none" if action == "" else str(_def.get("lock", "all"))

	## 0..1 through the action playing (-1 with none).
	func progress() -> float:
		if action == "":
			return -1.0
		return clampf(action_t * action_speed / float(_def.dur), 0.0, 1.0)

	## True inside the action's safe window (the roll).
	func safe() -> bool:
		if action == "" or not _def.has("safe"):
			return false
		var u := progress()
		return u >= _def.safe[0] and u <= _def.safe[1]

	## True once every blow of the action has landed: a good moment to chain the next one.
	func landed() -> bool:
		return action != "" and _hit_i >= _hits.size()

	static func _mirror_index(ci: int) -> int:
		var n: String = NAMES[ci]
		if n.begins_with("l_") or n.begins_with("lc_") or n.begins_with("ll_"):
			return NAMES.find("r" + n.substr(1))
		if n.begins_with("r_") or n.begins_with("rc_") or n.begins_with("rl_"):
			return NAMES.find("l" + n.substr(1))
		return ci

	static func _ease(u: float, kind: String) -> float:
		match kind:
			"lin": return u
			"in": return u * u * u * 0.4 + u * u * 0.6
			"out": return 1.0 - (1.0 - u) * (1.0 - u)
			"snap": return 1.0 - pow(1.0 - u, 4.0)
			"hold": return 0.0 if u < 1.0 else 1.0
		return u * u * (3.0 - 2.0 * u)

	## Root motion of the action so far (metres forward) at progress u.
	func _moved(u: float) -> float:
		var mv: Array = _def.get("move", [])
		if mv.is_empty():
			return 0.0
		var prev := [0.0, 0.0]
		for k: Array in mv:
			if u <= k[0]:
				var span: float = maxf(k[0] - prev[0], 1e-5)
				var f := M.sstep(0.0, 1.0, (u - prev[0]) / span)
				return lerpf(prev[1], k[1], f)
			prev = k
		return float(prev[1])

	## Advance the action and write its pose over `p` (the base, already worked out).
	func _run_action(dt: float, p: PackedFloat32Array) -> void:
		motion = 0.0
		if action == "":
			_macro = {}
			return
		var dur: float = _def.dur
		action_t += dt * action_speed
		var u := action_t / dur
		var looping: bool = _def.get("loop", false)
		if u >= 1.0 and looping:
			u = 1.0
		# Root motion.
		var mv := _moved(minf(u, 1.0))
		motion = mv - _move_prev
		_move_prev = mv
		# Blows land.
		while _hit_i < _hits.size() and u >= float(_hits[_hit_i]):
			_hit_i += 1
			if on_event != null:
				on_event.call(action, "hit")
		if u >= 1.0 and not looping:
			var done := action
			action = ""
			_macro = {}
			if on_event != null:
				on_event.call(done, "end")
			return
		# Which two keys we are between.
		var k0: Array = _keys[0]
		var k1: Array = _keys[_keys.size() - 1]
		for i in range(1, _keys.size()):
			if u <= _keys[i][0]:
				k0 = _keys[i - 1]
				k1 = _keys[i]
				break
		var span: float = maxf(float(k1[0]) - float(k0[0]), 1e-5)
		var f := _ease(clampf((u - float(k0[0])) / span, 0.0, 1.0), k1[2])
		var a: PackedFloat32Array = k0[1]
		var b: PackedFloat32Array = k1[1]
		for ci in _used:
			var va: float = a[ci] if not is_nan(a[ci]) else p[ci]
			var vb: float = b[ci] if not is_nan(b[ci]) else p[ci]
			p[ci] = lerpf(va, vb, f)
		# Arm poses named by what they do ("@guard", "@reach", "@both", "@ride").
		_macro = {}
		for key: String in (k0[3] as Dictionary):
			if key.begins_with("@"):
				_macro[key] = float(k0[3][key]) * (1.0 - f)
		for key: String in (k1[3] as Dictionary):
			if key.begins_with("@"):
				_macro[key] = _macro.get(key, 0.0) + float(k1[3][key]) * f
		if _def.has("snap"):
			snap = float(_def.snap)

	# ------------------------------------------------------------------ poses

	static func _stand_pose(p: PackedFloat32Array) -> void:
		p.fill(0.0)
		p[L_OUT] = 0.13
		p[R_OUT] = 0.13
		p[L_ELB] = 0.18
		p[R_ELB] = 0.18
		p[L_GRIP] = 0.35
		p[R_GRIP] = 0.35
		p[LL_OUT] = 0.03
		p[RL_OUT] = 0.03
		p[L_ROT] = 0.1
		p[R_ROT] = 0.1

	## One leg through a stride. ph: 0 = this foot strikes the ground. Writes fwd, knee, ankle.
	static func _leg(ph: float, duty: float, reach: float, back: float, lift: float, load: float, drive: float, out: PackedFloat32Array, i0: int) -> void:
		var q := ph - floorf(ph)
		var fwd := 0.0
		var knee := 0.0
		var ank := 0.0
		if q < duty:
			# Stance: the foot stays put while the body passes over it.
			var u := q / duty
			fwd = lerpf(reach, -back, u)
			knee = load * sin(u * PI) * 0.8 + M.sstep(0.75, 1.0, u) * 0.35 * lift
			# Heel strike, foot flat, then up on the toes to push off.
			ank = -0.18 * (1.0 - M.sstep(0.0, 0.2, u)) + M.sstep(0.6, 1.0, u) * (0.3 + drive * 0.25)
		else:
			var u := (q - duty) / (1.0 - duty)
			var e := u * u * (3.0 - 2.0 * u)
			# Swing: the knee comes through high, then the leg reaches for the next step.
			fwd = lerpf(-back, reach, e) + sin(u * PI) * drive * 0.55
			knee = sin(minf(u * 1.25, 1.0) * PI) * lift + 0.1 * lift * (1.0 - u)
			ank = lerpf(0.4, -0.15, M.sstep(0.0, 0.5, u)) - 0.05
		out[i0] = fwd
		out[i0 + 3] = knee
		# Keep the sole level with the ground (the thigh and shin tip it), then add the roll.
		out[i0 + 4] = fwd - knee + ank

	func _locomotion(dt: float, d: Drive, p: PackedFloat32Array) -> void:
		var t := time
		var spd := M.hypot(d.fwd, d.side)
		# Which way the feet are going, measured from the facing: strafing and backing up
		# turn the hips (and the legs) while the chest keeps looking ahead.
		var dir := atan2(d.side, d.fwd) if spd > 0.15 else 0.0
		var backing := absf(dir) > 1.85
		_back = M.damp(_back, 1.0 if backing else 0.0, 10, dt)
		var hip_aim := dir
		if backing:
			hip_aim = M.angle_diff(PI, dir)
		hip_aim = clampf(hip_aim, -1.05, 1.05)
		_strafe = M.damp(_strafe, hip_aim if spd > 0.15 else 0.0, 9, dt)

		var walk_t := 1.0 - M.sstep(2.2, 3.4, spd)
		var sprint_t := M.sstep(5.2, 6.5, spd)
		_walk_w = M.damp(_walk_w, walk_t, 8, dt)
		_sprint_w = M.damp(_sprint_w, sprint_t, 8, dt)
		_run_w = M.clamp01(1.0 - _walk_w - _sprint_w)
		var moving := M.sstep(0.08, 0.6, spd)
		# Turning on the spot: little steps.
		var turning := M.sstep(0.5, 1.4, absf(d.turn)) * (1.0 - moving)
		_turn_step = M.damp(_turn_step, turning, 8, dt)
		_move = M.damp(_move, maxf(moving, _turn_step * 0.5), 9, dt)
		var stride := _walk_w * 1.36 + _run_w * 2.35 + _sprint_w * 3.3
		var adv := spd / stride
		if _turn_step > 0.05:
			adv = maxf(adv, absf(d.turn) * 0.26 * _turn_step)
		phase += adv * dt * (-1.0 if backing else 1.0)
		var ph := phase

		_stand_pose(p)
		var tmp := PackedFloat32Array()
		tmp.resize(N_CH)
		# Blend the three gaits, leg by leg.
		for side in 2:
			var i0 := LL_FWD if side == 0 else RL_FWD
			var off := 0.0 if side == 0 else 0.5
			var fwd := 0.0
			var knee := 0.0
			var ank := 0.0
			for g in 3:
				var w: float = [_walk_w, _run_w, _sprint_w][g]
				if w < 0.001:
					continue
				match g:
					0: _leg(ph + off, 0.6, 0.36, 0.3, 0.95, 0.18, 0.0, tmp, i0)
					1: _leg(ph + off, 0.38, 0.52, 0.5, 1.75, 0.38, 0.45, tmp, i0)
					2: _leg(ph + off, 0.32, 0.62, 0.6, 2.05, 0.42, 0.8, tmp, i0)
				fwd += tmp[i0] * w
				knee += tmp[i0 + 3] * w
				ank += tmp[i0 + 4] * w
			var amp := _move
			if _turn_step > _move * 0.6:
				amp = maxf(amp, 0.35 * _turn_step)
			p[i0] = fwd * amp
			p[i0 + 3] = knee * amp
			p[i0 + 4] = ank * amp
			# Footfalls, for sound and dust.
			var q := fmod(ph + off, 1.0)
			if q < 0.0:
				q += 1.0
			var down := q < 0.3
			if down and not _foot_down[side] and _move > 0.3 and d.grounded and on_step != null:
				on_step.call(side, M.clamp01(spd / SPRINT_SPEED) * 0.8 + 0.2)
			_foot_down[side] = down
		var c := cos(ph * TAU)
		var s2 := cos(ph * TAU * 2.0)
		var amp := _move
		# The hips bob (lowest as a foot takes the weight when walking, lowest mid-stride when
		# running), turn with the stride and drop on the side of the swinging leg.
		p[Y] = (-0.022 * s2 * _walk_w + (-0.05 * cos((ph - 0.12) * TAU * 2.0) - 0.04) * _run_w + (-0.06 * cos((ph - 0.1) * TAU * 2.0) - 0.07) * _sprint_w) * amp
		p[YAW] = -0.14 * c * amp * (0.7 + 0.3 * _run_w)
		p[ROLL] = 0.05 * sin(ph * TAU) * amp * _walk_w
		# The chest turns against the hips, and the arms swing against the legs.
		p[CH_TWIST] = 0.12 * c * amp + 0.08 * c * amp * _sprint_w
		var lean := 0.04 * _walk_w + 0.17 * _run_w + 0.3 * _sprint_w
		p[SP_LEAN] = lean * amp * 0.55 + d.tired * 0.06
		p[CH_LEAN] = lean * amp * 0.45 + d.tired * 0.08
		var swing := (0.32 * _walk_w + 0.62 * _run_w + 0.9 * _sprint_w) * amp
		p[L_FWD] = -swing * c + 0.05 * amp
		p[R_FWD] = swing * c + 0.05 * amp
		var bend := 0.25 * _walk_w + 1.35 * _run_w + 1.55 * _sprint_w
		p[L_ELB] = lerpf(0.18, bend + maxf(0.0, -c) * 0.3 * (_run_w + _sprint_w), amp)
		p[R_ELB] = lerpf(0.18, bend + maxf(0.0, c) * 0.3 * (_run_w + _sprint_w), amp)
		p[L_OUT] = 0.13 + 0.06 * (_run_w + _sprint_w) * amp
		p[R_OUT] = 0.13 + 0.06 * (_run_w + _sprint_w) * amp
		p[L_GRIP] = lerpf(0.35, 0.75, (_run_w + _sprint_w) * amp)
		p[R_GRIP] = lerpf(0.35, 0.75, (_run_w + _sprint_w) * amp)
		# The head stays level while the body works.
		p[NOD] = -p[CH_LEAN] * 0.6 - p[SP_LEAN] * 0.5 + 0.02 * s2 * amp
		p[TURN] = -p[CH_TWIST] * 0.6
		# Strafing and backing up: hips toward the feet, chest back to the front.
		p[YAW] += _strafe
		p[SP_TWIST] = -_strafe * 0.45
		p[CH_TWIST] -= _strafe * 0.45
		p[TURN] -= _strafe * 0.1
		# Uphill: lean in; downhill: sit back.
		var sl := clampf(d.slope, -0.7, 0.7) * (1.0 - _back * 2.0)
		p[SP_LEAN] += sl * 0.3 * amp
		# Turning on the spot: the hips lead.
		p[YAW] += clampf(d.turn * 0.08, -0.25, 0.25) * _turn_step

		# ---- idle: breathing, weight from foot to foot, looking about
		var still := 1.0 - _move
		var breath := sin(t * lerpf(1.5, 3.6, d.tired))
		p[CH_LEAN] += breath * lerpf(0.012, 0.035, d.tired)
		p[LC_UP] += breath * lerpf(0.02, 0.05, d.tired)
		p[RC_UP] += breath * lerpf(0.02, 0.05, d.tired)
		_shift_t -= dt
		if _shift_t <= 0.0:
			_shift_t = 3.5 + randf() * 5.0
			_shift = -_shift if _shift != 0.0 else (1.0 if randf() < 0.5 else -1.0)
		_shift_w = M.damp(_shift_w, _shift * still, 1.6, dt)
		p[X] += _shift_w * 0.028
		p[ROLL] += _shift_w * 0.035
		p[SP_SIDE] += _shift_w * 0.03
		p[CH_SIDE] -= _shift_w * 0.04
		# The leg off the weight bends a little.
		var rest_l := maxf(0.0, -_shift_w)
		var rest_r := maxf(0.0, _shift_w)
		p[LL_KNEE] += rest_l * 0.16
		p[LL_FWD] += rest_l * 0.06
		p[LL_ANK] += rest_l * 0.1 - rest_l * 0.1
		p[RL_KNEE] += rest_r * 0.16
		p[RL_FWD] += rest_r * 0.06
		p[LL_OUT] += 0.04 * still
		p[RL_OUT] += 0.04 * still
		# The standing leg straight, the other bent: the hips settle on the straight one.
		p[Y] -= (rest_l + rest_r) * 0.012
		_glance_t -= dt
		if _glance_t <= 0.0:
			_glance_t = 2.5 + randf() * 5.0
			_glance = (randf() - 0.5) * 1.4
		p[TURN] += M.damp(0.0, _glance, 1.0, 1.0) * still * 0.0
		_look_yaw = M.damp(_look_yaw, _glance * still, 2.5, dt)
		p[TURN] += _look_yaw
		p[CH_TWIST] += _look_yaw * 0.15

	## Arms and hands for what is held, on top of the base.
	func _hold(p: PackedFloat32Array, d: Drive) -> void:
		var run_ := (_run_w + _sprint_w) * _move
		var main := item_main != "none" and not stowed
		if main:
			var kind: String = HeroModel.ITEMS[item_main].kind
			p[R_GRIP] = 1.0
			# Carried low, working end forward, and ready when there is trouble.
			var w := clampf(d.ready, 0.0, 1.0)
			p[R_WR] = lerpf(0.75, 0.35, run_)
			if kind == "spear":
				p[R_WR] = lerpf(0.25, 0.0, run_)
			p[R_ELB] += 0.25
			p[R_OUT] += 0.06
			if w > 0.0:
				p[R_FWD] = lerpf(p[R_FWD], 0.55, w)
				p[R_ELB] = lerpf(p[R_ELB], 1.25, w)
				p[R_OUT] = lerpf(p[R_OUT], 0.22, w)
				p[R_WR] = lerpf(p[R_WR], -0.25, w)
				p[R_ROT] = lerpf(p[R_ROT], -0.2, w)
				p[L_FWD] = lerpf(p[L_FWD], 0.45, w)
				p[L_ELB] = lerpf(p[L_ELB], 1.1, w)
				p[L_OUT] = lerpf(p[L_OUT], 0.25, w)
				p[Y] -= 0.05 * w * (1.0 - _move)
				p[LL_KNEE] += 0.18 * w * (1.0 - _move)
				p[RL_KNEE] += 0.18 * w * (1.0 - _move)
				p[LL_FWD] += 0.18 * w * (1.0 - _move)
				p[RL_FWD] -= 0.1 * w * (1.0 - _move)
				p[LL_ANK] += 0.0
		match item_off:
			"torch":
				# Held up and out, so the light falls ahead and not in the eyes.
				p[L_FWD] = lerpf(0.75, 0.9, run_)
				p[L_OUT] = 0.35
				p[L_ELB] = 1.25
				p[L_WR] = -0.55
				p[L_GRIP] = 1.0
			"shield":
				p[L_FWD] = lerpf(0.35, 0.5, run_)
				p[L_OUT] = 0.18
				p[L_ELB] = 1.35
				p[L_ROT] = 0.4
				p[L_GRIP] = 1.0

	## Arm poses that depend on what is held: the guard, the reach for a strap, two hands
	## on a haft. Blended in by the action's "@" keys.
	func _macros(p: PackedFloat32Array) -> void:
		var g: float = _macro.get("@guard", 0.0)
		if g > 0.0:
			var q := PackedFloat32Array(p)
			if item_off == "shield":
				# Shield up in front of the face, weapon cocked behind it.
				q[L_FWD] = 1.35
				q[L_OUT] = -0.15
				q[L_ELB] = 1.55
				q[L_ROT] = 0.9
				q[R_FWD] = 0.9
				q[R_OUT] = 0.5
				q[R_ELB] = 1.4
				q[R_WR] = -0.5
			else:
				# The haft held across, both hands.
				q[R_FWD] = 1.25
				q[R_OUT] = -0.2
				q[R_ELB] = 1.35
				q[R_WR] = 0.15
				q[R_ROT] = -1.1
				q[L_FWD] = 1.15
				q[L_OUT] = 0.0
				q[L_ELB] = 1.6
				q[L_GRIP] = 1.0
			q[CH_LEAN] = 0.12
			q[NOD] = 0.12
			q[Y] = p[Y] - 0.06
			q[LL_KNEE] = p[LL_KNEE] + 0.22
			q[RL_KNEE] = p[RL_KNEE] + 0.22
			q[LL_FWD] = p[LL_FWD] + 0.2
			q[RL_FWD] = p[RL_FWD] - 0.08
			_mix(p, q, g)
		var r: float = _macro.get("@reach", 0.0)
		if r > 0.0:
			var q := PackedFloat32Array(p)
			var back_: bool = item_main != "none" and HeroModel.ITEMS.has(item_main) and HeroModel.ITEMS[item_main].stow == "back"
			if back_:
				q[R_FWD] = 2.7
				q[R_OUT] = 0.2
				q[R_ELB] = 2.3
				q[R_WR] = -0.8
				q[RC_UP] = 0.2
				q[CH_TWIST] = -0.15
				q[NOD] = 0.1
			else:
				q[R_FWD] = 0.1
				q[R_OUT] = -0.25
				q[R_ELB] = 0.9
				q[R_WR] = 0.5
				q[CH_TWIST] = -0.25
				q[NOD] = 0.3
				q[TURN] = -0.3
			_mix(p, q, r)
		var bth: float = _macro.get("@both", 0.0)
		if bth > 0.0 and item_off == "none":
			# The free hand joins the other on the haft, just below it.
			var q := PackedFloat32Array(p)
			q[L_FWD] = p[R_FWD] - 0.1
			q[L_OUT] = -p[R_OUT] + 0.15
			q[L_ELB] = p[R_ELB] + 0.15
			q[L_WR] = p[R_WR]
			q[L_GRIP] = 1.0
			_mix(p, q, bth * 0.85)

	static func _mix(p: PackedFloat32Array, q: PackedFloat32Array, w: float) -> void:
		for i in N_CH:
			p[i] = lerpf(p[i], q[i], w)

	## Sat in the saddle, going with the horse.
	func _ride_pose(dt: float, d: Drive, p: PackedFloat32Array) -> void:
		_stand_pose(p)
		var h = d.horse
		var t := time
		# Bounce: the saddle comes up under you; you are a moment late.
		var mount_y := _xf(h.rider_mount).origin.y
		var v := (mount_y - _prev_mount_y) / maxf(dt, 1e-3)
		var acc := clampf((v - _prev_mount_v) / maxf(dt, 1e-3), -60.0, 60.0)
		_prev_mount_y = mount_y
		_prev_mount_v = v
		seat.v -= acc * dt * 0.35
		seat.update(0.0, dt)
		if seat.x < 0.0:
			seat.x = 0.0
			seat.v = maxf(0.0, seat.v)
		seat.x = minf(seat.x, 0.12)
		var trot: float = h.w_trot * h.move
		var gal: float = maxf(h.w_gallop * h.move, d.gallop)
		var walk: float = h.w_walk * h.move
		# Posting at the trot: up out of the saddle on every other beat.
		var post := maxf(0.0, sin(h.phase * TAU * 2.0)) * 0.055 * trot
		p[Y] = -HIP_Y + 0.115 + seat.x * 0.6 + post + gal * 0.07
		p[Z] = 0.02 + gal * 0.05
		p[PITCH] = gal * 0.12
		p[SP_LEAN] = 0.04 + trot * 0.08 + gal * 0.32 - seat.v * 0.03
		p[CH_LEAN] = 0.02 + trot * 0.04 + gal * 0.18
		p[NOD] = -p[SP_LEAN] * 0.6 - p[CH_LEAN] * 0.5 - p[PITCH] * 0.5
		# The walk rocks the hips side to side.
		p[ROLL] = sin(h.phase * TAU) * 0.05 * walk
		p[YAW] = sin(h.phase * TAU) * 0.04 * walk
		# Legs round the barrel, feet in the stirrups.
		for side in 2:
			var i0 := LL_FWD if side == 0 else RL_FWD
			p[i0] = 1.08 + gal * 0.2
			p[i0 + 1] = 0.5
			p[i0 + 3] = 1.25 + gal * 0.35 + post * 2.0
			p[i0 + 4] = p[i0] - p[i0 + 3] + 0.15 - p[PITCH]
		# Hands on the reins, low over the withers; the right one busy if it holds something.
		p[L_FWD] = 0.62 + gal * 0.25
		p[L_OUT] = -0.12
		p[L_ELB] = 1.15 - gal * 0.15
		p[L_GRIP] = 1.0
		p[L_WR] = 0.2
		p[R_FWD] = 0.62 + gal * 0.25
		p[R_OUT] = -0.12
		p[R_ELB] = 1.15 - gal * 0.15
		p[R_GRIP] = 1.0
		p[R_WR] = 0.2
		if item_main != "none" and not stowed:
			p[R_FWD] = 0.45
			p[R_OUT] = 0.3
			p[R_ELB] = 1.3
			p[R_WR] = -0.2
		# Looking about at a walk, eyes front at speed.
		_glance_t -= dt
		if _glance_t <= 0.0:
			_glance_t = 3.0 + randf() * 5.0
			_glance = (randf() - 0.5) * 1.2
		_look_yaw = M.damp(_look_yaw, _glance * (1.0 - gal), 2.0, dt)
		p[TURN] = _look_yaw
		p[CH_TWIST] = _look_yaw * 0.2 + sin(t * 0.7) * 0.02

	func _swim_pose(d: Drive, p: PackedFloat32Array) -> void:
		_stand_pose(p)
		var t := time
		var spd := M.hypot(d.fwd, d.side)
		var go := M.sstep(0.2, 1.2, spd)
		# Breaststroke when going somewhere; treading water when not.
		var k := t * lerpf(2.6, 3.4, go)
		var s := sin(k)
		var c := cos(k)
		p[PITCH] = lerpf(0.25, 1.2, go)
		p[NOD] = -p[PITCH] * 0.8
		p[Y] = 0.0
		p[L_FWD] = lerpf(1.2 + s * 0.25, 2.2 + c * 0.9, go)
		p[R_FWD] = p[L_FWD]
		p[L_OUT] = lerpf(0.8 + c * 0.35, 0.35 + maxf(0.0, s) * 1.1, go)
		p[R_OUT] = p[L_OUT]
		p[L_ELB] = lerpf(0.9, 0.4 + maxf(0.0, -s) * 1.2, go)
		p[R_ELB] = p[L_ELB]
		p[L_GRIP] = 0.1
		p[R_GRIP] = 0.1
		var kick := sin(k + 1.4)
		p[LL_FWD] = lerpf(0.2 + s * 0.35, 0.25 + kick * 0.25, go)
		p[RL_FWD] = lerpf(0.2 - s * 0.35, 0.25 + kick * 0.25, go)
		p[LL_OUT] = lerpf(0.1, 0.25 + maxf(0.0, kick) * 0.3, go)
		p[RL_OUT] = p[LL_OUT]
		p[LL_KNEE] = lerpf(0.5 + c * 0.4, 0.4 + maxf(0.0, -kick) * 1.3, go)
		p[RL_KNEE] = lerpf(0.5 - c * 0.4, 0.4 + maxf(0.0, -kick) * 1.3, go)
		p[LL_ANK] = 0.5
		p[RL_ANK] = 0.5

	func _air_pose(d: Drive, p: PackedFloat32Array) -> void:
		var up := clampf(d.vy / 5.0, -1.0, 1.0)
		var q := PackedFloat32Array(p)
		if up > 0.0:
			# Going up: knees tucked, one leading, arms up for balance.
			q[LL_FWD] = 0.9
			q[LL_KNEE] = 1.3
			q[RL_FWD] = 0.25
			q[RL_KNEE] = 1.0
			q[L_FWD] = 0.9
			q[R_FWD] = 0.6
			q[L_OUT] = 0.5
			q[R_OUT] = 0.55
			q[L_ELB] = 0.8
			q[R_ELB] = 0.7
			q[SP_LEAN] = 0.1
		else:
			# Coming down: legs reaching for the ground, arms out.
			var f := -up
			q[LL_FWD] = lerpf(0.7, 0.35, f)
			q[LL_KNEE] = lerpf(1.0, 0.35, f)
			q[RL_FWD] = lerpf(0.2, 0.15, f)
			q[RL_KNEE] = lerpf(0.9, 0.45, f)
			q[L_FWD] = 0.5 + f * 0.6
			q[R_FWD] = 0.4 + f * 0.6
			q[L_OUT] = 0.7 + f * 0.3
			q[R_OUT] = 0.75 + f * 0.3
			q[L_ELB] = 0.5
			q[R_ELB] = 0.5
			q[SP_LEAN] = 0.05 - f * 0.1
		q[LL_ANK] = q[LL_FWD] - q[LL_KNEE] + 0.35
		q[RL_ANK] = q[RL_FWD] - q[RL_KNEE] + 0.35
		_mix(p, q, _air)

	# ------------------------------------------------------------------ every frame

	func update(dt: float, d: Drive) -> void:
		time += dt
		var riding: bool = d.horse != null
		_ride = M.damp(_ride, 1.0 if riding else 0.0, 12, dt)
		_air = M.damp(_air, 0.0 if (d.grounded or riding or d.swim) else 1.0, 14 if d.grounded else 9, dt)
		_swim = M.damp(_swim, 1.0 if d.swim and not riding else 0.0, 5, dt)
		_wade = M.damp(_wade, M.sstep(0.3, 0.9, d.water) if not riding else 0.0, 4, dt)
		snap = 14.0

		if riding:
			_ride_pose(dt, d, base)
		elif _swim > 0.5:
			_swim_pose(d, base)
		else:
			_locomotion(dt, d, base)
			if _wade > 0.01:
				# Wading: arms lifted clear of the water, knees high, slower.
				base[L_OUT] += 0.35 * _wade
				base[R_OUT] += 0.35 * _wade
				base[L_ELB] += 0.4 * _wade
				base[R_ELB] += 0.4 * _wade
				base[LL_KNEE] *= 1.0 + 0.4 * _wade
				base[RL_KNEE] *= 1.0 + 0.4 * _wade
				base[SP_LEAN] += 0.08 * _wade
			if _air > 0.01:
				_air_pose(d, base)
			# Landing: the knees take it.
			if d.grounded and not _was_grounded and not riding:
				land.kick(clampf(d.vy, -14.0, 0.0) * 0.32)
		_was_grounded = d.grounded
		land.update(0.0, dt)
		flinch.update(0.0, dt)
		if not riding:
			_hold(base, d)
		base[Y] += minf(0.0, land.x) * 0.5
		base[LL_KNEE] -= minf(0.0, land.x) * 1.6
		base[RL_KNEE] -= minf(0.0, land.x) * 1.6
		base[LL_FWD] -= minf(0.0, land.x) * 0.8
		base[RL_FWD] -= minf(0.0, land.x) * 0.8
		base[LL_ANK] -= minf(0.0, land.x) * 0.8
		base[RL_ANK] -= minf(0.0, land.x) * 0.8
		base[SP_LEAN] -= minf(0.0, land.x) * 0.5
		base[CH_LEAN] += flinch.x * 0.4
		base[NOD] += flinch.x * 0.5

		# The action on top.
		for i in N_CH:
			target[i] = base[i]
		_run_action(dt, target)
		if not _macro.is_empty():
			if _macro.has("@ride") and d.horse != null:
				pass
			_macros(target)

		# Ease toward it. (Pitch can go round a whole turn in a roll: never take the short way.)
		var k := 1.0 - exp(-snap * dt)
		for i in N_CH:
			pose[i] += (target[i] - pose[i]) * k
		if action == "" and pose[PITCH] > PI:
			pose[PITCH] -= TAU
			target[PITCH] = minf(target[PITCH], pose[PITCH])
		_animate_flame(dt)
		_apply()

	## Jump straight to the target pose (after teleports).
	func snap_pose() -> void:
		for i in N_CH:
			pose[i] = target[i]
		_apply()

	## A jolt on top of whatever is going on (a blow that does not stagger).
	func jolt(amount: float) -> void:
		flinch.kick(-amount * 4.0)

	func _animate_flame(dt: float) -> void:
		if _flame == null:
			return
		var t := time
		var fl := 1.0 + sin(t * 23.0) * 0.08 + sin(t * 37.0 + 1.3) * 0.06 + (randf() - 0.5) * 0.08
		_flame.scale = Vector3(1.0 / sqrt(fl), fl, 1.0 / sqrt(fl))
		# The flame leans away from the way the torch is moving, and stands up whatever the hand does.
		var g := _xf(_flame.get_parent() as Node3D)
		if _flame.is_inside_tree():
			_flame.global_basis = Basis.IDENTITY.scaled(_flame.scale)
		else:
			_flame.basis = (g.basis.inverse() * Basis.IDENTITY).scaled(_flame.scale)
		if _torch_light != null:
			_torch_light.light_energy = 1.5 * fl

	## Write the eased pose into the joints and the skin.
	func _apply() -> void:
		var p := pose
		var j := joints
		(j.hips as Node3D).position = Vector3(p[X], HIP_Y + p[Y], p[Z])
		(j.hips as Node3D).rotation = Vector3(p[PITCH], p[YAW], p[ROLL])
		(j.spine as Node3D).rotation = Vector3(p[SP_LEAN], p[SP_TWIST], p[SP_SIDE])
		(j.chest as Node3D).rotation = Vector3(p[CH_LEAN], p[CH_TWIST], p[CH_SIDE])
		(j.neck as Node3D).rotation = Vector3(p[NOD] * 0.4, p[TURN] * 0.4, p[TILT] * 0.4)
		(j.head as Node3D).rotation = Vector3(p[NOD] * 0.6, p[TURN] * 0.6, p[TILT] * 0.6)
		(j.clav_l as Node3D).rotation = Vector3(0, -p[LC_FWD] * 0.5, p[LC_UP] * 0.6)
		(j.clav_r as Node3D).rotation = Vector3(0, p[RC_FWD] * 0.5, -p[RC_UP] * 0.6)
		(j.shoulder_l as Node3D).rotation = Vector3(-p[L_FWD], p[L_YAW], p[L_OUT])
		(j.shoulder_r as Node3D).rotation = Vector3(-p[R_FWD], -p[R_YAW], -p[R_OUT])
		(j.elbow_l as Node3D).rotation = Vector3(-p[L_ELB], 0, 0)
		(j.elbow_r as Node3D).rotation = Vector3(-p[R_ELB], 0, 0)
		(j.hand_l as Node3D).rotation = Vector3(p[L_WR], p[L_ROT], -p[L_WRS])
		(j.hand_r as Node3D).rotation = Vector3(p[R_WR], -p[R_ROT], p[R_WRS])
		(j.fingers_l as Node3D).rotation = Vector3(0, 0, -p[L_GRIP] * 1.55)
		(j.fingers_r as Node3D).rotation = Vector3(0, 0, p[R_GRIP] * 1.55)
		(j.thigh_l as Node3D).rotation = Vector3(-p[LL_FWD], p[LL_TW], p[LL_OUT])
		(j.thigh_r as Node3D).rotation = Vector3(-p[RL_FWD], -p[RL_TW], -p[RL_OUT])
		(j.knee_l as Node3D).rotation = Vector3(p[LL_KNEE], 0, 0)
		(j.knee_r as Node3D).rotation = Vector3(p[RL_KNEE], 0, 0)
		(j.ankle_l as Node3D).rotation = Vector3(p[LL_ANK], 0, 0)
		(j.ankle_r as Node3D).rotation = Vector3(p[RL_ANK], 0, 0)
		rig.sync()
