# Pudding: the squire's horse.
# Ridden, it goes where the keys say (the old game's horse controller, scripts/game/player.gd,
# minus Sir Osric's opinions). Left alone, it grazes, wanders a few steps, swishes its tail
# and keeps half an eye on you. Whistled for, it trots (or gallops, from far off) round
# whatever is in the way and stops beside you, left side on, ready to be got on. Hurt
# badly, it throws you and bolts for home.
# Use as:  const MountM = preload("res://scripts/survival/hero/mount.gd")
#          var mount := MountM.Mount.new(world, ev)    (the Hero makes one)
#
# The horse actor (scripts/actors/horse.gd) does all the animation; this only decides where
# it goes. Kicks and hops are asked for from outside (COMBAT, or the test view):
#   mount.kick()  -> seconds   back hooves (or the front ones, rearing: kick(true)).
#                              ev.on_hero_event.call("kick", "hit") when the hooves land,
#                              ("kick", "end") when done; kick_point() is where they land.
#   mount.hop(dir_x, dir_z)   the dodge: a quick sideways hop, safe from blows for a moment.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const HorseM = preload("res://scripts/actors/horse.gd")

const SPEED := {"walk": 2.4, "trot": 6.6, "gallop": 13.6, "back": 1.7}
const RADIUS := 0.85
const GRAVITY := 17.0
const JUMP_V := 7.4
const DODGE_SPEED := 10.5
const DODGE_TIME := 0.34
const DODGE_SAFE := 0.5
const DODGE_COOLDOWN := 0.75
const DODGE_COST := 12.0
## Deeper than this, the horse swims.
const SWIM_DEPTH := 1.25
## How far off a whistle carries. Further than this, Pudding does not hear it.
const CALL_RANGE := 400.0
## Where it stops when called: this far out to your right, so its left side faces you.
const CALL_STAND := 1.5


class Mount:
	var horse = HorseM.Horse.new()
	var drive = HorseM.HorseDrive.new()
	var world
	var ev: Dictionary
	var name := "Pudding"

	var x := 0.0
	var y := 0.0
	var z := 0.0
	var yaw := 0.0
	var speed := 0.0
	var vy := 0.0
	var grounded := true
	## Same shape as the hero's. COMBAT takes health; SYSTEMS adds hunger.
	var vitals := {"health": 100.0, "health_max": 100.0, "stamina": 100.0, "stamina_max": 100.0}
	## Saddlebag slots (SYSTEMS owns what is in them).
	var bags_capacity := 24
	## "free" (left to itself), "held" (stands for mounting), "ridden", "called", "bolt"
	var state := "free"
	var exhausted := false
	var water := 0.0
	var swimming := false
	## Walk/trot/gallop wishes from outside while ridden (or null: read the keys).
	var autorun := false
	var gallop_on := false
	var strafe := 0.0
	var turn_rate := 0.0
	var accel := 0.0
	## Set while something has taken the reins away (menus, death): stands still.
	var frozen := false

	var kick_t := -1.0
	var kick_front := false
	var _kick_hit := false
	var dodge_t := 0.0
	var dodge_x := 0.0
	var dodge_z := 0.0
	var dodge_safe := 0.0
	var dodge_cd := 0.0

	# Left to itself.
	var _spot := Vector2.ZERO
	var _idle_t := 2.0
	var _wander = null  # Vector2 or null
	var _graze_t := 0.0
	var _call_t := 0.0
	var _goal := Vector2.ZERO
	var _goal_yaw := 0.0
	var _stuck_t := 0.0
	var _last := Vector2.ZERO
	var _rest_t := 0.0
	var _hurt_t := 99.0
	var _last_health := 100.0
	var _bump_cd := 0.0
	var _pos := {"x": 0.0, "z": 0.0}
	## Called when the horse goes down (health 0): the Hero throws the rider off.
	var on_down = null

	func _init(world_, ev_: Dictionary) -> void:
		world = world_
		ev = ev_
		drive.grounded = true
		horse.root.name = "Pudding"
		horse.on_step = _hoof

	func place(x_: float, z_: float, yaw_: float) -> void:
		x = x_
		z = z_
		yaw = yaw_
		speed = 0.0
		vy = 0.0
		grounded = true
		y = world.ground_at(x, z, 99.0)
		_spot = Vector2(x, z)
		_wander = null
		kick_t = -1.0
		dodge_t = 0.0
		if state != "ridden":
			state = "free"
		_sync(0.0)

	func pos() -> Vector3:
		return Vector3(x, y, z)

	## Out of the fight: health gone, or running home.
	func downed() -> bool:
		return vitals.health <= 0.0 or state == "bolt"

	func ridden() -> bool:
		return state == "ridden"

	## The horse's left (+1) or right (-1) side, as a direction on the ground.
	func side_dir(side := 1.0) -> Vector2:
		return Vector2(cos(yaw), -sin(yaw)) * side

	## Mid-hop: blows miss.
	func dodging() -> bool:
		return dodge_safe > 0.0

	func busy() -> bool:
		return kick_t >= 0.0

	# ------------------------------------------------------------------ orders

	## A whistle from (hx, hz): come and stand beside it. Returns false if it cannot come.
	func call_to(hx: float, hz: float, hyaw: float) -> bool:
		if state == "ridden" or downed():
			return false
		var d := M.hypot(hx - x, hz - z)
		if d > CALL_RANGE:
			return false
		state = "called"
		_call_t = 0.0
		_stuck_t = 0.0
		_wander = null
		_graze_t = 0.0
		_set_goal(hx, hz, hyaw)
		if d > 7.0:
			horse.play("whinny")  # (it heard you)
		return true

	## Stop and stand for the rider.
	func hold() -> void:
		if state != "ridden":
			state = "held"

	## Back to its own devices, here.
	func release() -> void:
		state = "free"
		_spot = Vector2(x, z)
		_idle_t = 1.5 + randf() * 2.0
		_wander = null

	func take_rider() -> void:
		state = "ridden"
		_wander = null
		_graze_t = 0.0
		autorun = false
		gallop_on = false

	## Kick out with the back hooves (or, front=true, rear and strike). Returns seconds.
	func kick(front := false) -> float:
		if kick_t >= 0.0 or downed():
			return 0.0
		kick_t = 0.0
		_kick_hit = false
		kick_front = front
		vitals.stamina = maxf(0.0, vitals.stamina - 8.0)
		_rest_t = 0.0
		horse.play("strike" if front else "kick")
		return 0.64 if front else 0.5

	## Where the hooves of the kick in progress land (world, at knee height).
	func kick_point() -> Vector3:
		var end := 1.0 if kick_front else -1.0
		var out := 2.2 if kick_front else 1.9
		return Vector3(x + sin(yaw) * end * out, y + 0.9, z + cos(yaw) * end * out)

	## A quick hop out of the way, in this world direction.
	func hop(dir_x: float, dir_z: float) -> bool:
		if dodge_cd > 0.0 or not grounded or water > 0.9 or vitals.stamina < DODGE_COST * 0.5:
			return false
		var l := M.hypot(dir_x, dir_z)
		if l < 0.01:
			dir_x = -sin(yaw)
			dir_z = -cos(yaw)
			l = 1.0
		dodge_x = dir_x / l
		dodge_z = dir_z / l
		dodge_t = DODGE_TIME
		dodge_safe = DODGE_SAFE
		dodge_cd = DODGE_COOLDOWN
		vitals.stamina = maxf(0.0, vitals.stamina - DODGE_COST)
		_rest_t = 0.0
		vy = 3.1
		grounded = false
		speed *= 0.5
		return true

	## Health gone: run for home. (The Hero throws the rider first.)
	func bolt() -> void:
		state = "bolt"
		horse.play("hit")
		_wander = null
		_graze_t = 0.0
		if ev.has("on_mount_down"):
			ev.on_mount_down.call()

	# ------------------------------------------------------------------ every frame

	## rider: the Hero (for steering, where it is, where the camera looks), or null.
	func update(dt: float, cam_yaw: float, rider = null) -> void:
		dodge_cd -= dt
		dodge_safe = maxf(0.0, dodge_safe - dt)
		_bump_cd -= dt
		_hurt_t += dt
		if vitals.health < _last_health - 0.01:
			_hurt_t = 0.0
		_last_health = vitals.health
		if vitals.health <= 0.0 and state != "bolt":
			if on_down != null:
				on_down.call()
			bolt()
		# Sound in wind and limb: health creeps back once nothing has hurt it for a while.
		if _hurt_t > 20.0 and vitals.health > 0.0:
			vitals.health = minf(vitals.health_max, vitals.health + 0.25 * dt)

		var want := {"yaw": yaw, "throttle": 0.0, "top": SPEED.trot, "chase": 0, "side": 0.0, "brake": false}
		# Where the head looks. Grazing and coming to a whistle choose their own; ridden, she
		# looks where she is going. (She used to keep staring at the spot where the rider
		# stood to get on, turning her head further and further round as they rode past it.)
		drive.look_at = null
		match state:
			"ridden":
				drive.look_at = Vector3(x + sin(yaw) * 12.0, y + 2.0, z + cos(yaw) * 12.0)
				if not frozen:
					_reins(dt, cam_yaw, want)
			"called":
				_come(dt, rider, want)
			"bolt":
				_run_home(dt, want)
			"held":
				pass
			_:
				_graze(dt, rider, want)
		if kick_t >= 0.0:
			want.throttle = 0.0
		_move(dt, want)

	## The keys, read against the camera (as in the old game's player.gd).
	func _reins(dt: float, cam_yaw: float, want: Dictionary) -> void:
		var kx: float = Controls.key_x
		var ky: float = Controls.key_y
		var sx: float = Controls.stick_x
		var sy: float = Controls.stick_y
		var cfx := sin(cam_yaw)
		var cfz := cos(cam_yaw)
		var both: bool = Controls.lmb and Controls.rmb
		if Controls.pressed("autorun"):
			autorun = not autorun
		var mag := minf(1.0, M.hypot(sx, sy))
		if mag > 0.12:
			autorun = false
			if sy < -0.35 and absf(sx) < 0.5:
				want.brake = true
			else:
				want.yaw = atan2(cfx * sy - cfz * sx, cfz * sy + cfx * sx)
				want.throttle = mag
				want.chase = 1
		else:
			if ky != 0.0 or both:
				autorun = false
			if Controls.steering():
				# Classic camera, right button held: face where the camera looks, A/D sidestep.
				if ky < 0.0:
					want.brake = true
				elif ky > 0.0 or both or autorun:
					want.throttle = 1.0
				want.yaw = cam_yaw
				want.chase = 2
				want.side = kx
			elif ky < 0.0 and kx == 0.0:
				want.brake = true  # straight back = dig in, then back up
			elif kx != 0.0 or ky > 0.0:
				want.yaw = atan2(cfx * ky - cfz * kx, cfz * ky + cfx * kx)
				want.throttle = 1.0
				want.chase = 1
			elif autorun:
				want.throttle = 1.0
		var want_gallop := false
		if Settings.values.get("gallop_toggle", false):
			if Controls.pressed("gallop"):
				gallop_on = not gallop_on
			if want.throttle < 0.1:
				gallop_on = false
			want_gallop = gallop_on
		else:
			want_gallop = Controls.down("gallop")
		if exhausted:
			want_gallop = false
		want.top = SPEED.gallop if want_gallop and want.throttle > 0.3 else (SPEED.walk if Controls.down("walk") else SPEED.trot)
		# Jump (the rider's jump key).
		if Controls.pressed("jump") and grounded and kick_t < 0.0 and vitals.stamina >= 5.0 and water < 0.9:
			vy = JUMP_V
			if want.throttle > 0.3 and not want.brake:
				speed = maxf(speed, 5.6)
			grounded = false
			vitals.stamina -= 6.0
			_rest_t = 0.0

	## Left alone: graze, take a few steps, look at whoever is about.
	func _graze(dt: float, rider, want: Dictionary) -> void:
		_idle_t -= dt
		_graze_t = maxf(0.0, _graze_t - dt)
		if _wander != null:
			var w: Vector2 = _wander
			var d := w - Vector2(x, z)
			if d.length() < 0.7:
				_wander = null
				_idle_t = 2.0 + randf() * 4.0
			else:
				want.yaw = _steer(atan2(d.x, d.y), 4.0)
				want.throttle = 1.0
				want.top = SPEED.walk * 0.85
				want.chase = 1
		elif _idle_t <= 0.0:
			if randf() < 0.55:
				_graze_t = 6.0 + randf() * 9.0
				_idle_t = _graze_t + 1.0 + randf() * 2.0
			else:
				# A few steps somewhere near where it was left (never into the water).
				for _i in 6:
					var a := randf() * TAU
					var r := 1.5 + randf() * 4.0
					var p := _spot + Vector2(sin(a), cos(a)) * r
					if world.water_depth(p.x, p.y) < 0.2 and not world.colliders.blocked(p.x, p.y, RADIUS):
						_wander = p
						break
				_idle_t = 3.0
		# Somebody near: stop chewing now and then to look at them.
		drive.look_at = null
		if rider != null:
			var dh := M.hypot(rider.x - x, rider.z - z)
			if dh < 7.0 and _graze_t < 1.0:
				drive.look_at = Vector3(rider.x, rider.y + 1.5, rider.z)

	## Whistled for: go to the spot beside the hero, round what is in the way.
	func _come(dt: float, rider, want: Dictionary) -> void:
		_call_t += dt
		if rider == null or _call_t > 60.0:
			release()
			return
		# The hero may have moved since: keep the goal up to date.
		var dh := M.hypot(rider.x - x, rider.z - z)
		if Vector2(rider.x, rider.z).distance_to(_goal) > CALL_STAND + 1.0 or dh > 10.0:
			_set_goal(rider.x, rider.z, rider.yaw)
		var d := _goal - Vector2(x, z)
		var dist := d.length()
		if dist < 0.5 or (dh < 2.4 and speed < 1.5):
			# Arrived: turn side-on and stand.
			want.yaw = _goal_yaw
			if absf(M.angle_diff(yaw, _goal_yaw)) < 0.25 or dist > 1.2:
				release()
				drive.look_at = Vector3(rider.x, rider.y + 1.5, rider.z)
			else:
				want.chase = 2
			return
		var gyaw := atan2(d.x, d.y)
		want.yaw = _steer(gyaw, clampf(dist, 3.0, 9.0))
		want.chase = 1
		want.throttle = 1.0
		# Gallop from far off, trot in, walk the last few steps.
		want.top = SPEED.gallop if dist > 24.0 and not exhausted else (SPEED.trot if dist > 6.0 else lerpf(1.2, SPEED.walk, M.clamp01(dist / 4.0)))
		# Not getting anywhere: back off and try round the other way.
		_stuck_t = _stuck_t + dt if Vector2(x, z).distance_to(_last) < 0.6 * dt else maxf(0.0, _stuck_t - dt)
		_last = Vector2(x, z)
		if _stuck_t > 1.2:
			want.yaw = yaw + PI * 0.6 * (1.0 if randf() < 0.5 else -1.0)
			_stuck_t = 0.0

	func _set_goal(hx: float, hz: float, hyaw: float) -> void:
		# Stand to the hero's right, facing the way they face, so the near side is the left.
		var ahead := Vector2(x - hx, z - hz)
		var yaw_g := hyaw
		if ahead.length() > 0.5:
			# Come in along the way it is already heading, not spin round at the last moment.
			yaw_g = atan2(-ahead.x, -ahead.y)
		var right := Vector2(-cos(yaw_g), sin(yaw_g))
		_goal = Vector2(hx, hz) + right * CALL_STAND
		_goal_yaw = yaw_g

	## Hurt: gallop home and stand there.
	func _run_home(dt: float, want: Dictionary) -> void:
		var home: Dictionary = world.home
		var d := Vector2(float(home.x) - x, float(home.z) - z)
		if d.length() < maxf(4.0, float(home.get("radius", 20.0)) * 0.35):
			if speed < 0.5:
				state = "free"
				_spot = Vector2(x, z)
				# A horse that ran home is a horse that will want to be fussed over first.
				if vitals.health <= 0.0:
					vitals.health = 1.0
			return
		want.yaw = _steer(atan2(d.x, d.y), 8.0)
		want.chase = 1
		want.throttle = 1.0
		want.top = SPEED.gallop if not exhausted else SPEED.trot

	## The way to go: the straight line if it is clear, else the nearest clear way round.
	func _steer(goal: float, look: float) -> float:
		for k in [0, 1, -1, 2, -2, 3, -3, 4, -4, 6, -6]:
			var a: float = goal + k * 0.36
			if _clear(a, look):
				return a
		return goal

	func _clear(a: float, look: float) -> bool:
		var fx := sin(a)
		var fz := cos(a)
		for d: float in [1.4, look * 0.55, look]:
			var px := x + fx * d
			var pz := z + fz * d
			if world.colliders.blocked(px, pz, RADIUS * 0.8):
				return false
			if world.water_depth(px, pz) > 1.0 and water < 0.8:
				return false
		return true

	# ------------------------------------------------------------------ moving

	func _move(dt: float, want: Dictionary) -> void:
		var prev_speed := speed
		var ground: float = world.ground_at(x, z, y)
		var wl: float = world.water_level(x, z)
		water = maxf(0.0, wl - ground) if wl > -1e9 else 0.0
		if not grounded and y > wl + 0.3:
			water = 0.0
		swimming = water > SWIM_DEPTH and grounded
		var top: float = want.top
		if swimming:
			top = 4.1 if top > SPEED.trot else 3.0
		elif water > 0.35:
			top = minf(top, lerpf(5.0, 2.6, M.clamp01((water - 0.35) / 0.9)))
		var target: float = top * want.throttle
		var diff := M.angle_diff(yaw, want.yaw)
		if want.chase == 1:
			# Asked to go somewhere it is not facing: at a walk it comes round almost on the
			# spot; at speed it only checks its stride.
			var sharp := M.clamp01((absf(diff) - 0.5) / 1.1)
			target *= lerpf(1.0, lerpf(0.2, 0.45, M.clamp01(absf(speed) / 7.0)), sharp)
		elif absf(diff) > 1.3:
			target *= 0.45
		if want.brake:
			target = 0.0 if speed > 0.6 else -SPEED.back
		var rate := (12.0 if speed < 0.0 else 7.5) if target > speed else (15.0 if want.brake else 8.0)
		if water > 0.3:
			rate *= lerpf(1.0, 0.45, M.clamp01((water - 0.3) / 0.95)) if target > speed else 1.25
		if grounded:
			speed = minf(target, speed + rate * dt) if speed < target else maxf(target, speed - rate * dt)

		var pace := M.clamp01(absf(speed) / SPEED.gallop)
		var max_turn := lerpf(3.3, 1.45, pace)
		var turn := 0.0
		if want.chase == 2:
			var quick := lerpf(7.5, 3.0, pace)
			turn = clampf(diff * 12.0, -quick, quick)
		elif want.chase == 1 and want.throttle > 0.0:
			turn = clampf(diff * 6.0, -max_turn, max_turn)
		if not grounded:
			turn *= 0.35
		elif swimming:
			turn *= 0.6
		if kick_t >= 0.0:
			turn = 0.0
		yaw = wrapf(yaw + turn * dt, -PI, PI)
		turn_rate = M.damp(turn_rate, turn, 12, dt)

		# Stamina: galloping and swimming cost it; standing about gives it back.
		var st_max: float = vitals.stamina_max
		if swimming:
			vitals.stamina -= (8.5 if speed > 3.3 else 2.2) * dt
			_rest_t = 0.0
		elif speed > SPEED.trot + 1.5 and grounded:
			vitals.stamina -= 8.2 * dt
			_rest_t = 0.0
		else:
			_rest_t += dt
			if _rest_t > 0.9:
				vitals.stamina += (19.0 if absf(speed) < 3.0 else 12.0) * dt
		vitals.stamina = clampf(vitals.stamina, 0.0, st_max)
		if vitals.stamina <= 0.0:
			exhausted = true
			gallop_on = false
		elif exhausted and vitals.stamina >= st_max * 0.3:
			exhausted = false

		if kick_t >= 0.0:
			kick_t += dt
			if not _kick_hit and kick_t >= (0.33 if kick_front else 0.19):
				_kick_hit = true
				if ev.has("on_hero_event"):
					ev.on_hero_event.call("kick", "hit")
			if kick_t > (0.64 if kick_front else 0.5):
				kick_t = -1.0
				if ev.has("on_hero_event"):
					ev.on_hero_event.call("kick", "end")

		var fx := sin(yaw)
		var fz := cos(yaw)
		x += fx * speed * dt
		z += fz * speed * dt
		var side_goal: float = want.side * lerpf(2.6, 1.2, pace) if grounded else 0.0
		strafe = M.damp(strafe, side_goal, 9, dt)
		if absf(strafe) > 0.01:
			x += -fz * strafe * dt
			z += fx * strafe * dt
		if dodge_t > 0.0:
			var k := DODGE_SPEED * (0.45 + 0.75 * dodge_t / DODGE_TIME)
			x += dodge_x * k * dt
			z += dodge_z * k * dt
			dodge_t = maxf(0.0, dodge_t - dt)

		_pos.x = x
		_pos.z = z
		var hit = world.colliders.resolve(_pos, RADIUS, maxf(0.0, y - ground))
		if hit != null:
			var into: float = -(fx * float(hit.nx) + fz * float(hit.nz)) * speed
			x = _pos.x
			z = _pos.z
			var hopping: bool = not grounded and float(hit.collider.h) < 50.0
			if into > 1.5 and not hopping:
				speed *= 0.3 if into > 6.0 else 0.75
			if into > 6.5 and _bump_cd <= 0.0 and not hopping:
				_bump_cd = 1.2
				horse.play("hit")
				Audio.thud(0.8)

		# Up and down: ground, water, jumps.
		var g2: float = world.ground_at(x, z, y)
		var wl2: float = world.water_level(x, z)
		var float_y := wl2 - 1.2 if wl2 > -1e9 else -INF
		var floor_y := maxf(g2, float_y if wl2 - g2 > SWIM_DEPTH else -INF)
		if grounded:
			if y - floor_y > 0.7:
				grounded = false
				vy = 0.0
			elif swimming:
				y = M.damp(y, floor_y, 6, dt)
			else:
				y = floor_y
		else:
			vy -= GRAVITY * dt
			y += vy * dt
			if y <= floor_y and vy <= 0.0:
				var hard := M.clamp01(-vy / 9.0)
				y = floor_y
				vy = 0.0
				grounded = true
				if hard > 0.4:
					Audio.thud(hard)
		accel = M.damp(accel, (speed - prev_speed) / maxf(dt, 1e-3), 10, dt)
		_sync(dt)

	func _sync(dt: float) -> void:
		var h = horse
		h.root.position = Vector3(x, y, z)
		h.root.rotation.y = yaw
		if dt <= 0.0:
			return
		var d = drive
		var sl_pitch := 0.0
		var sl_roll := 0.0
		if grounded and water < 1.2:
			# The slope under the horse, along and across it (rise per metre, as the old
			# terrain's slope() gave it: + uphill ahead, + higher on the left).
			var fx := sin(yaw)
			var fz := cos(yaw)
			var e := 0.9
			sl_pitch = (world.height(x + fx * e, z + fz * e) - world.height(x - fx * e, z - fz * e)) / (2.0 * e)
			sl_roll = (world.height(x + fz * e, z - fx * e) - world.height(x - fz * e, z + fx * e)) / (2.0 * e)
		d.speed = speed if absf(speed) >= absf(strafe) else absf(strafe)
		d.turn = turn_rate
		d.accel = accel
		d.grounded = grounded
		d.vy = vy
		d.slope_pitch = clampf(sl_pitch, -0.5, 0.5)
		d.slope_roll = clampf(sl_roll, -0.4, 0.4)
		d.tired = 1.0 if exhausted else M.clamp01(1.0 - vitals.stamina / maxf(1.0, vitals.stamina_max * 0.45))
		d.annoyed = 1.0 if state == "bolt" else 0.0
		d.alert = 1.0 if state == "bolt" or _hurt_t < 4.0 else 0.0
		d.rearing = false
		d.eating = _graze_t > 0.0 and state == "free" and speed < 0.3
		d.water = water
		h.update(dt, d)

	func _hoof(_i: int, power: float) -> void:
		# Quieter the further it is from the camera's man (the hero is never far from the camera).
		Audio.hoof(world.surface_at(x, z, y), power * 0.8)
