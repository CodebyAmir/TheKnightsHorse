# You: Wren, Sir Osric's squire. On foot, in the water and in Pudding's saddle.
# Use as:  const HeroM = preload("res://scripts/survival/hero/hero.gd")
#
#   var hero = HeroM.Hero.new(world, ev)      # ev: the event hub (survival_contract.md)
#   scene.add_child(hero.root)                # holds the squire AND Pudding; stays at the origin
#   hero.place(x, z, yaw)                     # put them both somewhere (Pudding beside you)
#   hero.update(dt, cam.yaw)                  # every frame, after cam.input()
#
# Moving: the keys point where to go, measured from the camera (as in The Witcher): the
# squire turns to face the way they walk. Locked on to something (lock_target), holding a
# block, or steering with the right button in the classic camera, they face that way
# instead and step sideways and back. Shift sprints, Z (walk) strolls, Space jumps; all of
# it costs stamina, which comes back when resting. Deep water: they swim.
#
# Fighting and working are actions (body.gd ACTIONS) asked for with play_action(); COMBAT
# decides which and when. ev.on_hero_event.call(name, "hit") fires at the moment of
# contact, (name, "end") at the end. In the saddle, the on-foot blows turn into swings from
# the saddle by themselves, and work that needs the legs is refused (returns 0).
#
# The test view (test/hero_view.tscn) sets `standalone`, and then the hero reads the attack,
# block, dodge and kick keys itself, the way COMBAT will.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const BodyM = preload("res://scripts/survival/hero/body.gd")
const MountM = preload("res://scripts/survival/hero/mount.gd")
const HeroModel = preload("res://scripts/actors/hero_model.gd")

const RADIUS := 0.32
const GRAVITY := 20.0
const JUMP_V := 5.6
const WALK := BodyM.WALK_SPEED
const RUN := BodyM.RUN_SPEED
const SPRINT := BodyM.SPRINT_SPEED
const SWIM := 1.6
const SWIM_FAST := 2.6
## Deeper than this, the squire swims (they are about 1.7 m tall).
const SWIM_DEPTH := 1.2
## Jumping and dodging are free: the fight is about posture now, not breath.
const JUMP_COST := 0.0
const ROLL_COST := 0.0
const SPRINT_COST := 9.0
## The roll: about 3.2 m, quickest at the start.
const ROLL_SPEED := 6.4
## The quick step (locked on): about 2.2 m in the way the keys point, still facing the enemy.
const STEP_SPEED := 7.8
const STEPS := ["step_side", "step_back", "step_fwd"]
## Close enough to Pudding to get on.
const MOUNT_REACH := 3.2
## Hips above the saddle point (horse.rider_mount) when sat.
const SEAT := 0.115

## Actions that need the legs: not from the saddle.
const FOOT_ONLY := ["roll", "step", "step_side", "step_back", "step_fwd", "deathblow", "mikiri", "chop", "mine", "gather", "pick_up", "build", "land_hard"]
## Blows: the squire turns to face the target (or the camera) as they start.
const AIMED := ["attack_1", "attack_2", "attack_3", "heavy", "heavy_windup", "heavy_release", "chop", "mine", "build", "gather", "pick_up", "interact"]
## From the saddle, the on-foot blows become these.
const SADDLE_SWING := {"attack_1": "mounted_swing_r", "attack_2": "mounted_swing_l", "attack_3": "mounted_swing_r", "heavy": "mounted_swing_r",
	"heavy_windup": "mounted_swing_r", "heavy_release": "mounted_swing_r"}


class Hero:
	var world
	var ev: Dictionary
	var root := Node3D.new()
	var body
	var mount
	var drive = BodyM.Drive.new()

	var x := 0.0
	var y := 0.0
	var z := 0.0
	var yaw := 0.0
	## Ground speed, m/s.
	var speed := 0.0
	var vy := 0.0
	var grounded := true
	## Velocity over the ground (x, z).
	var vel := Vector2.ZERO
	var vitals := {"health": 100.0, "health_max": 100.0, "stamina": 100.0, "stamina_max": 100.0}
	var mounted := false
	## SYSTEMS slows the squire down (hungry, overloaded): multiplies the speeds on foot.
	var speed_mult := 1.0
	## Something to face and circle (COMBAT sets it with cam.lock_target): an object with x, z.
	var lock_target = null
	## 0..1 weapon up and ready (COMBAT: in a fight). Locked on counts as ready.
	var ready := 0.0
	## Read the attack / block / dodge / kick keys here (the test view). COMBAT does it in the game.
	var standalone := false
	## Steer by script instead of the keys: Vector2 (x right, y forward, from the camera), or null.
	var input_move = null
	var input_sprint := false
	## Menus, cutscenes: stand still, ignore the keys.
	var frozen := false
	var dead := false
	var swimming := false
	var water := 0.0
	var exhausted := false
	var autorun := false

	var _cam_yaw := 0.0
	var _rest_t := 0.0
	var _turn := 0.0
	var _alias := {}  # body action -> the name it was asked for
	var _face = null  # yaw to come round to while an action starts
	var _roll := Vector2.ZERO
	var _rolling := false
	var _knock := Vector2.ZERO
	var _hot := "none"
	var _shield := false
	var _stow_pending := ""
	var _air_t := 0.0
	var _in_water := false
	var _pos := {"x": 0.0, "z": 0.0}
	# Getting on and off: "" | "approach" | "mount" | "dismount"
	var _ride_anim := ""
	var _ride_t := 0.0
	var _ride_dur := 1.0
	var _side := 1.0
	var _from := Vector3.ZERO
	var _from_yaw := 0.0
	var _hips0 := 0.0
	var _combo := 0
	var _combo_t := 0.0
	var _queued := ""
	var _blocking := false
	var _heavy_hold := 0.0
	var _dismount_wait := false

	func _init(world_, ev_: Dictionary, look := "custom") -> void:
		world = world_
		ev = ev_
		root.name = "Hero"
		body = BodyM.Body.new(look)
		body.root.name = "Squire"
		body.on_event = _on_body_event
		root.add_child(body.root)
		mount = MountM.Mount.new(world, ev)
		mount.on_down = _thrown
		root.add_child(mount.horse.root)
		place(0.0, 0.0, 0.0)

	# ------------------------------------------------------------------ the interface

	## Put the squire here, on foot, and Pudding beside them (unless told otherwise).
	func place(x_: float, z_: float, yaw_: float, with_horse := true) -> void:
		if mounted:
			_unseat()
		x = x_
		z = z_
		yaw = yaw_
		vel = Vector2.ZERO
		speed = 0.0
		vy = 0.0
		grounded = true
		_ride_anim = ""
		y = world.ground_at(x, z, 99.0)
		if with_horse:
			var right := Vector2(-cos(yaw), sin(yaw))
			mount.place(x + right.x * 1.6, z + right.y * 1.6, yaw)
		_sync_body()
		body.snap_pose()

	func busy() -> bool:
		return dead or _ride_anim != "" or body.busy()

	## Play an action (body.gd ACTIONS; the contract's names and a few more: heavy_windup,
	## heavy_release, whistle, land_hard). Returns its length in seconds, 0 if refused.
	func play_action(name: String, speed_ := 1.0) -> float:
		if dead and name != "death":
			return 0.0
		match name:
			"mount":
				return _ride_dur if try_mount() else 0.0
			"dismount":
				return _ride_dur if dismount() else 0.0
			"death":
				die()
				return BodyM.ACTIONS.death.dur
		if _ride_anim != "":
			return 0.0
		var act := name
		if mounted:
			if name in FOOT_ONLY:
				return 0.0
			act = SADDLE_SWING.get(name, name)
		var mirror := false
		if name == "step":
			if swimming or not grounded:
				return 0.0
			var st := _start_step()
			act = st[0]
			mirror = st[1]
		if not BodyM.ACTIONS.has(act):
			push_warning("hero: no action " + name)
			return 0.0
		if swimming and name != "hit_light" and name != "hit_heavy":
			return 0.0
		_alias[act] = name
		if name == "roll":
			_start_roll()
		if name in AIMED and not mounted:
			_face = _aim_yaw()
		if name == "draw":
			_stow_pending = "draw"
		elif name == "sheathe":
			_stow_pending = "sheathe"
		var dur: float = body.play(act, speed_, mirror, "upper" if mounted else "full")
		return dur

	## What is in the hands (HeroModel.ITEMS): the main hand, or for "torch" the left hand
	## and for "shield" the left forearm. "none" empties the main hand and puts the torch away.
	func equip(visual_id: String) -> void:
		if visual_id == "shield":
			_shield = true
		elif visual_id == "none" or HeroModel.ITEMS.has(visual_id):
			_hot = visual_id
		else:
			push_warning("hero: nothing to hold called " + visual_id)
			_hot = "none"
		if body.stowed and _hot != "none":
			body.set_stowed(false)
		_dress()

	## The off hand directly: "shield", "torch" or "none".
	func equip_off(visual_id: String) -> void:
		_shield = visual_id == "shield"
		if visual_id == "torch":
			_hot = "torch"
		elif _hot == "torch":
			_hot = "none"
		_dress()

	func _dress() -> void:
		var main := _hot if _hot != "torch" else "none"
		var off := "torch" if _hot == "torch" else ("shield" if _shield else "none")
		if body.item_main != main:
			body.set_item("main", main)
		if body.item_off != off:
			body.set_item("off", off)

	## What is in the main hand ("none" if nothing, or if it is put away).
	func held() -> String:
		return "none" if body.stowed else body.item_main

	## The working end of what is held, in the world: for hit tests.
	func tool_tip_world() -> Vector3:
		if not root.is_inside_tree():
			_sync_body()
		return body.tip_world()

	func invulnerable() -> bool:
		return dead or body.safe() or (mounted and mount.dodging()) or _ride_anim == "mount"

	## A blow from `from` (world) of `power` 0..1: flinch, stagger or knocked about. COMBAT
	## has already taken the health; this is only how it looks and the shove.
	func take_hit(from: Vector3, power: float) -> void:
		if dead or invulnerable():
			return
		var away := Vector2(x - from.x, z - from.z)
		if away.length() < 0.01:
			away = Vector2(-sin(yaw), -cos(yaw))
		away = away.normalized()
		if mounted:
			body.jolt(clampf(power, 0.2, 1.0))
			if power > 0.5:
				mount.horse.play("hit")
			return
		var guarding: bool = body.action.begins_with("block")
		if guarding:
			# Taken on the guard: a shove, the arms give a little.
			body.jolt(power * 0.5)
			_knock += away * (1.2 + power * 2.0)
			return
		# Face the blow, mostly, so the reaction reads.
		var face := atan2(-away.x, -away.y)
		if power >= 0.75:
			yaw = M.damp_angle(yaw, face, 1.0, 0.6)
			play_action("stagger")
			_knock += away * (2.5 + power * 2.5)
		elif power >= 0.35:
			yaw = M.damp_angle(yaw, face, 1.0, 0.4)
			play_action("hit_heavy")
			_knock += away * (1.5 + power * 2.5)
		elif body.busy():
			body.jolt(power)
			_knock += away * power * 2.0
		else:
			play_action("hit_light")
			_knock += away * (0.6 + power * 2.0)

	func die() -> void:
		if dead:
			return
		if mounted or _ride_anim != "":
			_unseat()
			mount.release()
		dead = true
		vitals.health = 0.0
		_ride_anim = ""
		_alias["death"] = "death"
		body.play("death")

	func revive(at: Vector3) -> void:
		dead = false
		body.stop_action()
		vitals.health = vitals.health_max
		vitals.stamina = vitals.stamina_max
		exhausted = false
		place(at.x, at.z, yaw, false)
		if at.y > -1e9 and absf(at.y - y) < 3.0:
			y = maxf(y, at.y)
		_sync_body()

	## Whistle for Pudding. Returns true if the horse heard and is coming.
	func call_mount() -> bool:
		if mounted or dead:
			return false
		if not body.busy() and not swimming and _ride_anim == "":
			_alias["whistle"] = "whistle"
			body.play("whistle")
		return mount.call_to(x, z, yaw)

	## Get on, if Pudding is close: walk round to the near side, foot in the stirrup, up.
	func try_mount() -> bool:
		if mounted or dead or _ride_anim != "" or swimming or not grounded or mount.downed():
			return false
		if M.hypot(mount.x - x, mount.z - z) > MOUNT_REACH:
			return false
		if body.busy():
			return false
		mount.hold()
		# Whichever side of the horse we are on.
		var rel := Vector2(x - mount.x, z - mount.z)
		_side = 1.0 if rel.dot(mount.side_dir(1.0)) >= 0.0 else -1.0
		body.stop_action()
		_ride_anim = "approach"
		_ride_t = 0.0
		_ride_dur = 1.05 + 0.4
		return true

	## Get off, on the left if there is room there, else the right.
	func dismount() -> bool:
		if not mounted or _ride_anim != "" or _dismount_wait:
			return false
		_side = 1.0
		var l: Vector2 = mount.side_dir(1.0)
		if world.colliders.blocked(mount.x + l.x * 1.0, mount.z + l.y * 1.0, RADIUS) or world.water_depth(mount.x + l.x, mount.z + l.y) > 0.9:
			_side = -1.0
		mount.hold()
		if absf(mount.speed) > 2.0:
			# Pull up first; off once the horse has (nearly) stopped.
			_dismount_wait = true
			return true
		_ride_anim = "dismount"
		_ride_t = 0.0
		_hips0 = 0.0
		_alias["dismount"] = "dismount"
		_ride_dur = body.play("dismount", 1.0, _side < 0.0)
		mount.hold()
		return true

	# ------------------------------------------------------------------ every frame

	func update(dt: float, cam_yaw: float) -> void:
		_cam_yaw = cam_yaw
		_combo_t -= dt
		if not dead and not frozen and _ride_anim == "":
			_keys(dt)
		if _dismount_wait and mounted and _ride_anim == "" and absf(mount.speed) < 1.0:
			_dismount_wait = false
			dismount()
		if _ride_anim != "":
			_update_ride_anim(dt)
		elif mounted:
			mount.update(dt, cam_yaw, self)
			x = mount.x
			z = mount.z
			yaw = mount.yaw
			speed = absf(mount.speed)
			grounded = mount.grounded
			var seat: Vector3 = BodyM.Body._xf(mount.horse.rider_mount).origin
			y = seat.y - BodyM.HIP_Y
			_regen(dt, false)
			_feed_drive_ridden()
			body.update(dt, drive)
		else:
			_on_foot(dt)
			mount.update(dt, cam_yaw, self)

	## The keys that are the hero's own (COMBAT reads attack, block, dodge, kick, lock_on).
	func _keys(_dt: float) -> void:
		if Controls.pressed("mount"):
			if mounted:
				dismount()
			elif not try_mount():
				call_mount()  # too far: whistle instead
		if Controls.pressed("whistle"):
			call_mount()
		if Controls.pressed("whinny"):
			mount.horse.play("whinny")
			Audio.whinny()
		if Controls.pressed("sheathe") and _hot != "none" and _hot != "torch" and _ride_anim == "":
			play_action("draw" if body.stowed else "sheathe")
		if standalone:
			_fight_keys(_dt)

	## What COMBAT will do with attack / block / dodge / kick, in its simplest form: for
	## trying the moves out in the test view.
	func _fight_keys(dt: float) -> void:
		if mounted:
			if Controls.pressed("attack"):
				_combo = (_combo + 1) % 2
				play_action("attack_1" if _combo == 0 else "attack_2")
			if Controls.pressed("kick"):
				mount.kick(false)
			if Controls.pressed("dodge"):
				var d := _input_world()
				mount.hop(d.x, d.y)
			return
		var blocking: bool = Controls.down("block")
		if blocking and not _blocking and body.lock() == "none":
			play_action("block_start")
			_blocking = true
		elif _blocking and not blocking:
			play_action("block_end")
			_blocking = false
		elif _blocking and body.action == "":
			play_action("block_hold")
		if Controls.pressed("dodge") and grounded and not body.busy() and vitals.stamina >= ROLL_COST * 0.5:
			_blocking = false
			play_action("roll")
			return
		# Attack: a tap swings (a combo of three, or the work the tool is for); held, a heavy blow.
		if Controls.down("attack") and not _blocking:
			_heavy_hold += dt
			if _heavy_hold > 0.32 and body.action == "" and held() in ["axe_iron", "axe_stone", "sword", "club", "spear", "hammer", "pick_iron", "pick_stone"]:
				play_action("heavy_windup")
		elif _heavy_hold > 0.0:
			if body.action == "heavy_windup":
				play_action("heavy_release")
			elif _heavy_hold <= 0.32:
				_queued = "swing"
			_heavy_hold = 0.0
		if _queued == "swing" and (body.action == "" or body.landed()):
			_queued = ""
			var item: String = held()
			if item.begins_with("axe"):
				play_action("chop")
			elif item.begins_with("pick"):
				play_action("mine")
			elif item == "hammer":
				play_action("build")
			else:
				_combo = (_combo % 3) + 1 if _combo_t > 0.0 else 1
				_combo_t = 1.1
				play_action("attack_%d" % _combo)

	# ------------------------------------------------------------------ on foot

	## Where the keys (or the script) point, as a world direction (x, z) of length 0..1.
	func _input_world() -> Vector2:
		var mx := 0.0
		var my := 0.0
		if input_move != null:
			mx = (input_move as Vector2).x
			my = (input_move as Vector2).y
		elif not frozen:
			mx = Controls.move_x
			my = Controls.move_y
		var cfx := sin(_cam_yaw)
		var cfz := cos(_cam_yaw)
		var v := Vector2(cfx * my - cfz * mx, cfz * my + cfx * mx)
		return v.limit_length(1.0)

	## Which way a blow should go: the target, else where the keys point, else (action
	## camera) where the camera looks, else straight ahead.
	func _aim_yaw() -> float:
		if lock_target != null:
			return atan2(float(lock_target.x) - x, float(lock_target.z) - z)
		var d := _input_world()
		if d.length() > 0.3:
			return atan2(d.x, d.y)
		if Controls.action_cam():
			return _cam_yaw
		return yaw

	func _start_roll() -> void:
		var d := _input_world()
		if d.length() < 0.3:
			d = Vector2(sin(yaw), cos(yaw))
		_roll = d.normalized()
		yaw = atan2(_roll.x, _roll.y)  # rolls go the way they face
		_rolling = true
		_blocking = false
		vitals.stamina = maxf(0.0, vitals.stamina - ROLL_COST)
		_rest_t = 0.0
		Audio.whoosh(0.5)

	## A quick step the way the keys point (back if they point nowhere), squared up to the
	## enemy. Returns [body action, mirrored].
	func _start_step() -> Array:
		var d := _input_world()
		var fwd := Vector2(sin(yaw), cos(yaw))
		if lock_target != null:
			var to := Vector2(float(lock_target.x) - x, float(lock_target.z) - z)
			if to.length() > 0.1:
				fwd = to.normalized()
				yaw = atan2(fwd.x, fwd.y)
		if d.length() < 0.3:
			d = -fwd
		d = d.normalized()
		_roll = d
		_rolling = true
		_blocking = false
		_rest_t = 0.0
		Audio.whoosh(0.32)
		var along := d.dot(fwd)
		var side := d.dot(Vector2(fwd.y, -fwd.x))
		if along > 0.6:
			return ["step_fwd", false]
		if along < -0.6 and absf(side) < 0.6:
			return ["step_back", false]
		return ["step_side", side < 0.0]

	func _on_foot(dt: float) -> void:
		var lock: String = body.lock()
		var mv := _input_world() if not dead else Vector2.ZERO
		var mag := mv.length()
		if Controls.pressed("autorun") and input_move == null:
			autorun = not autorun
		if mag > 0.1 or dead:
			autorun = false
		if autorun:
			mv = Vector2(sin(_cam_yaw), cos(_cam_yaw))
			mag = 1.0
		if lock == "all" or dead or frozen:
			mv = Vector2.ZERO
			mag = 0.0
		var dir := mv / mag if mag > 0.01 else Vector2.ZERO

		# How fast.
		var stick: bool = input_move == null and M.hypot(Controls.stick_x, Controls.stick_y) > 0.12
		var top := RUN
		if Controls.down("walk") or (stick and mag < 0.55):
			top = WALK
		var sprint: bool = (Controls.down("gallop") or input_sprint) and not exhausted and mag > 0.5 and not swimming
		var guard: bool = body.action.begins_with("block") or _blocking
		var strafing: bool = lock_target != null or guard or Controls.steering()
		if sprint and not guard and lock != "slow":
			top = SPRINT
			if lock_target != null:
				strafing = false  # sprinting breaks off and runs
		top *= speed_mult
		water = _depth()
		if swimming:
			top = SWIM_FAST if sprint else SWIM
		elif water > 0.25:
			top *= lerpf(1.0, 0.45, M.clamp01((water - 0.25) / 0.85))
		if guard:
			top = minf(top, WALK * 1.1)
		if lock == "slow":
			top = minf(top, 1.0)
		# Uphill is slower; too steep and you slide back.
		var slope := _slope_along(dir if mag > 0.01 else Vector2(sin(yaw), cos(yaw)))
		if slope > 0.2 and not swimming:
			top *= lerpf(1.0, 0.55, M.clamp01((slope - 0.2) / 0.6))

		# Which way to face.
		var face_goal := yaw
		var turn_k := 0.0
		if _rolling and body.action in STEPS and lock_target != null:
			face_goal = atan2(float(lock_target.x) - x, float(lock_target.z) - z)
			turn_k = 12.0
		elif _rolling:
			turn_k = 0.0
		elif _face != null and body.action != "" and body.progress() < 0.45:
			face_goal = _face
			turn_k = 16.0
		elif strafing and lock != "all":
			face_goal = atan2(float(lock_target.x) - x, float(lock_target.z) - z) if lock_target != null else _cam_yaw
			turn_k = 10.0
		elif mag > 0.05 and lock != "all":
			face_goal = atan2(dir.x, dir.y)
			# Quick on the spot, wider at a sprint.
			turn_k = lerpf(14.0, 7.0, M.clamp01(speed / SPRINT))
			if swimming:
				turn_k = 4.0
			if lock == "slow":
				turn_k = 3.0
		var before := yaw
		if turn_k > 0.0:
			yaw = M.damp_angle(yaw, face_goal, turn_k, dt)
		yaw = wrapf(yaw, -PI, PI)
		_turn = M.damp(_turn, M.angle_diff(before, yaw) / maxf(dt, 1e-4), 14, dt)
		if body.action == "" or body.progress() >= 0.45:
			_face = null

		# Velocity: facing the way you go, speed builds as you come round; strafing, it
		# goes straight where the keys point.
		var fwd := Vector2(sin(yaw), cos(yaw))
		var want := Vector2.ZERO
		if mag > 0.01:
			if strafing:
				want = dir * top * mag
				# Backing off is slower than going forward.
				if dir.dot(fwd) < -0.3:
					want *= 0.7
			else:
				var align := M.clamp01(fwd.dot(dir) * 1.25)
				want = fwd * top * mag * maxf(align, 0.12 if speed < 1.0 else 0.0)
		var acc := 22.0 if want.length() > vel.length() else 28.0
		if not grounded:
			acc = 3.5
		elif swimming:
			acc = 4.0
		elif water > 0.3:
			acc *= 0.5
		if _rolling:
			var u: float = body.progress()
			if not (body.action == "roll" or body.action in STEPS) or u < 0.0:
				_rolling = false
			elif body.action == "roll":
				vel = _roll * ROLL_SPEED * (1.0 - M.sstep(0.5, 1.0, u))
			else:
				vel = _roll * STEP_SPEED * (1.0 - M.sstep(0.3, 0.85, u))
		if not _rolling:
			vel = vel.move_toward(want, acc * dt)
			if not strafing and grounded and not swimming and mag > 0.01:
				# Keep the run pointed where the body points (no moonwalking round corners).
				vel = fwd * maxf(0.0, vel.dot(fwd))
		# An action's own step (a lunge, a stagger back).
		var step: float = body.motion
		_knock = _knock.move_toward(Vector2.ZERO, 9.0 * dt)
		var dx := vel.x * dt + fwd.x * step + _knock.x * dt
		var dz := vel.y * dt + fwd.y * step + _knock.y * dt
		x += dx
		z += dz
		speed = vel.length()

		# Collide.
		var ground: float = world.ground_at(x, z, y)
		_pos.x = x
		_pos.z = z
		var hit = world.colliders.resolve(_pos, RADIUS, maxf(0.0, y - ground))
		if hit != null:
			x = _pos.x
			z = _pos.z
			var n := Vector2(float(hit.nx), float(hit.nz))
			var into := vel.dot(n)
			if into < 0.0:
				vel -= n * into
			if into < -5.0 and not _rolling:
				body.jolt(0.4)
				Audio.thud(0.4)

		_vertical(dt)
		_stamina(dt, sprint and speed > RUN + 0.3)
		_water_sounds()
		_sync_body()
		_feed_drive(dt, slope)
		body.update(dt, drive)

	func _depth() -> float:
		var g: float = world.ground_at(x, z, y)
		var wl: float = world.water_level(x, z)
		if wl < -1e9:
			return 0.0
		return maxf(0.0, wl - g)

	## Rise per metre along a direction.
	func _slope_along(d: Vector2) -> float:
		if d.length() < 0.01:
			return 0.0
		var e := 0.45
		return (world.height(x + d.x * e, z + d.y * e) - world.height(x - d.x * e, z - d.y * e)) / (2.0 * e)

	func _vertical(dt: float) -> void:
		var ground: float = world.ground_at(x, z, y)
		var wl: float = world.water_level(x, z)
		var deep: float = (wl - ground) if wl > -1e9 else 0.0
		# In and out of swimming, with a little give so it does not flicker at the edge.
		if swimming:
			swimming = deep > SWIM_DEPTH - 0.15
		else:
			swimming = deep > SWIM_DEPTH and y < wl - 0.6
		var floor_y := ground
		if swimming:
			floor_y = wl - 1.28
		if grounded or swimming:
			if not swimming and y - floor_y > 0.45 and vy <= 0.0:
				grounded = false  # walked off an edge
				vy = 0.0
				_air_t = 0.0
			elif swimming:
				grounded = true
				vy = 0.0
				y = M.damp(y, floor_y + sin(body.time * 2.2) * 0.03, 5, dt)
			else:
				y = M.damp(y, floor_y, 30, dt) if absf(y - floor_y) < 0.3 else floor_y
				if Controls.pressed("jump") and not frozen and not dead and body.lock() == "none" and vitals.stamina >= JUMP_COST and input_move == null:
					jump()
		else:
			_air_t += dt
			vy -= GRAVITY * dt
			y += vy * dt
			if y <= floor_y and vy <= 0.0:
				var hard := -vy
				y = floor_y
				grounded = true
				drive.vy = vy
				vy = 0.0
				if hard > 11.0:
					play_action("land_hard")
					Audio.thud(M.clamp01(hard / 16.0))
				elif hard > 6.0:
					Audio.thud(0.25)

	## Up! (Also for scripts.)
	func jump() -> void:
		if not grounded or swimming:
			return
		vy = JUMP_V
		grounded = false
		_air_t = 0.0
		vitals.stamina = maxf(0.0, vitals.stamina - JUMP_COST)
		_rest_t = 0.0

	func _stamina(dt: float, sprinting: bool) -> void:
		if sprinting:
			vitals.stamina -= SPRINT_COST * dt
			_rest_t = 0.0
		elif swimming:
			vitals.stamina -= (6.0 if speed > SWIM + 0.3 else 1.0) * dt
			_rest_t = 0.0
		_regen(dt, swimming or sprinting)

	func _regen(dt: float, working: bool) -> void:
		var st_max: float = vitals.stamina_max
		if not working:
			_rest_t += dt
			if _rest_t > 0.8 and body.lock() == "none":
				vitals.stamina += (20.0 if speed < 1.0 else 13.0) * dt
		vitals.stamina = clampf(vitals.stamina, 0.0, st_max)
		if vitals.stamina <= 0.0:
			exhausted = true
		elif exhausted and vitals.stamina >= st_max * 0.25:
			exhausted = false

	func _water_sounds() -> void:
		if water > 0.3 and not _in_water:
			_in_water = true
			Audio.splash(M.clamp01(speed / 6.0 + (0.6 if _air_t > 0.3 else 0.2)))
		elif water < 0.12 and _in_water:
			_in_water = false

	func _sync_body() -> void:
		var r: Node3D = body.root
		if r.get_parent() != root:
			return
		r.position = Vector3(x, y, z)
		r.rotation = Vector3(0.0, yaw, 0.0)

	func _feed_drive(dt: float, slope: float) -> void:
		var d = drive
		var fwd := Vector2(sin(yaw), cos(yaw))
		var left := Vector2(cos(yaw), -sin(yaw))
		d.fwd = vel.dot(fwd)
		d.side = vel.dot(left)
		d.turn = _turn
		d.grounded = grounded
		if not grounded:
			d.vy = vy
		d.water = water
		d.swim = swimming
		d.tired = 1.0 if exhausted else M.clamp01(1.0 - vitals.stamina / maxf(1.0, vitals.stamina_max * 0.4))
		d.ready = maxf(ready, 0.7 if lock_target != null else 0.0)
		d.slope = slope
		d.horse = null
		d.look_at = null
		if lock_target != null:
			d.look_at = Vector3(float(lock_target.x), y + 1.5, float(lock_target.z))

	func _feed_drive_ridden() -> void:
		var d = drive
		d.fwd = 0.0
		d.side = 0.0
		d.turn = 0.0
		d.grounded = true
		d.vy = 0.0
		d.water = 0.0
		d.swim = false
		d.horse = mount.horse
		d.gallop = M.clamp01((absf(mount.speed) - 9.0) / 4.0)
		d.tired = M.clamp01(1.0 - vitals.stamina / maxf(1.0, vitals.stamina_max * 0.4))

	# ------------------------------------------------------------------ getting on and off

	func _update_ride_anim(dt: float) -> void:
		_ride_t += dt
		var h = mount.horse
		match _ride_anim:
			"approach":
				# Walk round to the stirrup, then turn to face the horse.
				mount.update(dt, _cam_yaw, self)
				var l: Vector2 = mount.side_dir(_side)
				var spot := Vector2(mount.x, mount.z) + l * 0.78 - Vector2(sin(mount.yaw), cos(mount.yaw)) * 0.05
				var to := spot - Vector2(x, z)
				var face := atan2(-l.x, -l.y)
				var dist := to.length()
				if dist > 0.08 and _ride_t < 1.6:
					var sp := minf(RUN * 0.8, dist * 6.0)
					var step := to / dist * minf(dist, sp * dt)
					x += step.x
					z += step.y
					yaw = M.damp_angle(yaw, atan2(to.x, to.y) if dist > 0.4 else face, 12.0, dt)
					vel = to / dist * sp
				else:
					x = spot.x
					z = spot.y
					yaw = M.damp_angle(yaw, face, 18.0, dt)
					vel = Vector2.ZERO
					if absf(M.angle_diff(yaw, face)) < 0.12 or _ride_t > 2.0:
						yaw = face
						_ride_anim = "mount"
						_ride_t = 0.0
						_from = Vector3(x, y, z)
						_from_yaw = yaw
						_alias["mount"] = "mount"
						_ride_dur = body.play("mount", 1.0, _side < 0.0)
						Audio.creak()
				y = world.ground_at(x, z, y)
				_sync_body()
				_feed_drive(dt, 0.0)
				body.update(dt, drive)
			"mount":
				mount.update(dt, _cam_yaw, self)
				var u := clampf(_ride_t / _ride_dur, 0.0, 1.0)
				# The base pose turns into the riding pose for the last part.
				_feed_drive(dt, 0.0)
				drive.fwd = 0.0
				drive.side = 0.0
				drive.turn = 0.0
				if u > 0.7:
					_feed_drive_ridden()
				body.update(dt, drive)
				var seat: Vector3 = BodyM.Body._xf(h.rider_mount).origin
				# Hips: up beside the saddle, over the top, and down into it.
				var hips_from := _from.y + BodyM.HIP_Y
				var hips_to := seat.y + SEAT
				var rise := M.sstep(0.22, 0.62, u)
				var hips := lerpf(hips_from, hips_to, rise) + M.bump(M.clamp01((u - 0.35) / 0.55)) * 0.22
				var xz := Vector2(_from.x, _from.z).lerp(Vector2(seat.x, seat.z), M.sstep(0.3, 0.8, u))
				var ry := lerp_angle(_from_yaw, mount.yaw, M.sstep(0.42, 0.85, u))
				x = xz.x
				z = xz.y
				yaw = ry
				y = hips - BodyM.HIP_Y - body.pose[BodyM.Y]
				_sync_body()
				if u >= 1.0:
					_seat()
			"dismount":
				mount.update(dt, _cam_yaw, self)
				var u := clampf(_ride_t / _ride_dur, 0.0, 1.0)
				if _hips0 == 0.0:
					# Leave the saddle: back into the world, where the saddle is now.
					var xf: Transform3D = BodyM.Body._xf(body.root)
					body.root.get_parent().remove_child(body.root)
					root.add_child(body.root)
					_from = xf.origin
					_from_yaw = mount.yaw
					_hips0 = 1.0
				_feed_drive_ridden()
				if u > 0.32:
					_feed_drive(dt, 0.0)
					drive.fwd = 0.0
					drive.side = 0.0
				body.update(dt, drive)
				var seat: Vector3 = BodyM.Body._xf(h.rider_mount).origin
				var l: Vector2 = mount.side_dir(_side)
				var spot := Vector2(mount.x, mount.z) + l * 0.95
				var ground: float = world.ground_at(spot.x, spot.y, seat.y)
				var hips_from := seat.y + SEAT
				var hips_to := ground + BodyM.HIP_Y
				var fall := M.sstep(0.3, 0.78, u)
				var hips := lerpf(hips_from, hips_to, fall) + M.bump(M.clamp01(u / 0.5)) * 0.18
				var xz := Vector2(seat.x, seat.z).lerp(spot, M.sstep(0.2, 0.7, u))
				x = xz.x
				z = xz.y
				yaw = lerp_angle(mount.yaw, mount.yaw + _side * 0.5, M.sstep(0.3, 0.9, u))
				y = hips - BodyM.HIP_Y - body.pose[BodyM.Y]
				_sync_body()
				if u >= 1.0:
					_ride_anim = ""
					mounted = false
					y = ground
					grounded = true
					vel = Vector2.ZERO
					mount.release()
					_sync_body()

	func _seat() -> void:
		_ride_anim = ""
		mounted = true
		mount.take_rider()
		var r: Node3D = body.root
		r.get_parent().remove_child(r)
		mount.horse.rider_mount.add_child(r)
		r.position = Vector3.ZERO
		r.rotation = Vector3.ZERO
		_blocking = false
		Audio.creak()

	## Off the horse at once (thrown, killed): land beside it.
	func _unseat() -> void:
		var r: Node3D = body.root
		if r.get_parent() != root:
			r.get_parent().remove_child(r)
			root.add_child(r)
		mounted = false
		_ride_anim = ""
		var l: Vector2 = mount.side_dir(1.0)
		x = mount.x + l.x * 1.2
		z = mount.z + l.y * 1.2
		y = world.ground_at(x, z, mount.y + 1.0)
		yaw = mount.yaw
		vel = Vector2.ZERO
		grounded = true
		mount.release()
		_sync_body()

	## Pudding went down: the rider hits the ground.
	func _thrown() -> void:
		if mounted or _ride_anim != "":
			_unseat()
			if not dead:
				play_action("hit_heavy")
				_knock += mount.side_dir(1.0) * 3.0

	func _on_body_event(act: String, phase: String) -> void:
		var name: String = _alias.get(act, act)
		if phase == "hit":
			if act == "draw" and _stow_pending == "draw":
				body.set_stowed(false)
				_stow_pending = ""
			elif act == "sheathe" and _stow_pending == "sheathe":
				body.set_stowed(true)
				_stow_pending = ""
		if phase == "end":
			if act == "roll" or act in STEPS:
				_rolling = false
		if ev.has("on_hero_event"):
			ev.on_hero_event.call(name, phase)
