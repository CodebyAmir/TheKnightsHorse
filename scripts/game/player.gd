# You: the horse. Movement, stamina and the things a horse can do about a knight.
# Use as:  const PlayerM = preload("res://scripts/game/player.gd")
#
# PlayerEvents (the `ev` given to Player.new) is a Dictionary of Callables:
#   on_jump()                         on_land(hard)
#   on_kick(x, z, dir_x, dir_z)       on_whinny()
#   on_buck()                         on_bump(collider, speed)
#   on_eat(interactable)              on_eat_start(interactable)
#   on_stray()                        on_exhausted()
#   on_water(kind, strength)   (optional) kind: "enter" | "leave" | "swim"; strength 0..1
#   on_leap(ids)        (optional) landed after sailing clean over these obstacles (collider indexes)
#   aim_kick() -> int   (optional) +1 if the nearest thing worth kicking is in front, -1 if behind
#   on_dodge(dir_x, dir_z)   (optional) the horse hopped out of the way, in this world direction
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const HorseM = preload("res://scripts/actors/horse.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")

const SPEED := {"walk": 2.4, "trot": 6.6, "gallop": 13.6, "back": 1.7}
const RADIUS := 0.85
const GRAVITY := 17.0
const JUMP_V := 7.4
## The dodge: a quick hop of about 2.6 m. Nothing can hurt Sir Osric for DODGE_SAFE seconds.
const DODGE_SPEED := 10.5
const DODGE_TIME := 0.34
const DODGE_SAFE := 0.5
const DODGE_COOLDOWN := 0.75
const DODGE_COST := 12.0


class Player:
	var horse = HorseM.Horse.new()
	var x := 0.0
	var z := 0.0
	var y := 0.0
	var yaw := 0.0
	var speed := 0.0
	var vy := 0.0
	var grounded := true
	var stamina := 100.0
	var exhausted := false
	## Cutscenes and menus: the horse stands still.
	var frozen := false
	## While set, a script is steering (finale walk-in): a Dictionary {x, z, speed}, or null.
	var auto_target = null

	## Sir Osric hauling on the reins: world direction and strength (rad/s).
	var tug := {"active": false, "yaw": 0.0, "strength": 0.0}
	## Rear up on purpose (title screen, fanfares).
	var rearing := false
	## Head down, grazing (title screen).
	var graze := false
	var alert := 0.0
	var annoyed := 0.0
	## World point (Vector3) for the head to look at, or null.
	var look_at = null

	var turn_rate := 0.0
	var accel := 0.0
	var gallop_on := false
	var rest_t := 0.0
	var kick_t := -1.0
	var kick_hit := false
	## This kick is a strike with the front hooves (otherwise the back ones).
	var kick_front := false
	var buck_t := -1.0
	var buck_hold := 0.0
	var buck_done := false
	var whinny_cd := 0.0
	var eating = null  # the Interactable being eaten, or null
	var eat_t := 0.0
	var eat_dur := 0.0
	var eat_done := false
	var stray_cd := 0.0
	var bump_cd := 0.0
	var air_time := 0.0
	## Depth of water at the horse right now.
	var water := 0.0
	## Out of its depth: floating, paddling, carried by the current.
	var swimming := false
	## The push of the river on the horse right now (x, z in m/s).
	var current := Vector2.ZERO
	## Seconds since the horse was last properly in the water (for dripping and shaking dry).
	var dry_t := 99.0
	## Obstacles passed over during the jump in progress (collider index -> true).
	var _cleared := {}
	var _in_water := false
	var _swam := false
	var gallop_time := 0.0
	## How strongly the player is steering against the reins (for the HUD).
	var resisting := 0.0

	## Sideways speed while sidestepping (right mouse button + left/right), m/s to the right.
	var strafe := 0.0
	## Walking on by itself (the "keep going" key).
	var autorun := false
	## Dodge: seconds left of the hop, its world direction, seconds of safety left, and the wait before the next.
	var dodge_t := 0.0
	var dodge_x := 0.0
	var dodge_z := 0.0
	var dodge_safe := 0.0
	var dodge_cd := 0.0

	var drive = HorseM.HorseDrive.new()

	var level
	var ev

	# Scratch record handed to the collision world every frame.
	var _pos := {"x": 0.0, "z": 0.0}

	func _init(level_, ev_) -> void:
		level = level_
		ev = ev_
		drive.grounded = true

	func busy() -> bool:
		return kick_t >= 0.0 or buck_t >= 0.0 or eating != null

	func is_eating() -> bool:
		return eating != null

	func galloping() -> bool:
		return speed > 9.0

	## Mid-hop: blows miss.
	func dodging() -> bool:
		return dodge_safe > 0.0

	## 0..1 progress of holding the buck button.
	func buck_charge() -> float:
		return M.clamp01(buck_hold / 0.5)

	func place(x_: float, z_: float, yaw_: float) -> void:
		x = x_
		z = z_
		yaw = yaw_
		speed = 0.0
		strafe = 0.0
		autorun = false
		vy = 0.0
		grounded = true
		y = level.ground_at(x, z, 99)
		kick_t = -1.0
		buck_t = -1.0
		dodge_t = 0.0
		dodge_safe = 0.0
		dodge_cd = 0.0
		eating = null
		swimming = false
		current = Vector2.ZERO
		_in_water = false
		_swam = false
		dry_t = 99.0
		tug.active = false
		rearing = false
		sync()

	## The nearest thing worth eating, if it is close and roughly ahead.
	func nearest_interactable():
		var best = null
		var best_d := INF
		for it in level.interactables:
			if it.used:
				continue
			var dx: float = it.x - x
			var dz: float = it.z - z
			var d := M.hypot(dx, dz)
			if d > it.r or d >= best_d:
				continue
			best = it
			best_d = d
		return best

	func update(dt: float, cam_yaw: float) -> void:
		var lv = level
		var t = lv.terrain
		var prev_speed := speed
		whinny_cd -= dt
		dodge_cd -= dt
		dodge_safe = maxf(0.0, dodge_safe - dt)
		stray_cd -= dt
		bump_cd -= dt

		var speed_walk: float = SPEED.walk
		var speed_trot: float = SPEED.trot
		var speed_gallop: float = SPEED.gallop
		var speed_back: float = SPEED.back

		# ------------------------------------------------ what the player is asking for
		# Keys and stick point where to go, measured from where the camera looks: forward
		# is away from it, left and right are its left and right (as in Red Dead or The
		# Witcher). Straight back digs in and then backs up. Holding the right mouse button
		# steers instead: the horse turns to face where the camera looks and left/right
		# sidestep; both mouse buttons walk on.
		var kx: float = Controls.key_x
		var ky: float = Controls.key_y
		var sx: float = Controls.stick_x
		var sy: float = Controls.stick_y
		var want_yaw := yaw
		var throttle := 0.0
		var braking := false
		var chase := 0  # 0 = carry straight on, 1 = swing round to want_yaw (keys, stick, script), 2 = mouse steering
		var side := 0.0
		var locked := frozen or busy()
		if frozen:
			autorun = false

		if auto_target != null:
			var dx: float = auto_target.x - x
			var dz: float = auto_target.z - z
			var d := M.hypot(dx, dz)
			want_yaw = atan2(dx, dz)
			throttle = auto_target.speed / speed_trot if d > 1.2 else 0.0
			chase = 1
			autorun = false
		elif not locked:
			var both: bool = Controls.lmb and Controls.rmb
			if Controls.pressed("autorun"):
				autorun = not autorun
			var mag := minf(1.0, M.hypot(sx, sy))
			if mag > 0.12:
				autorun = false
				if sy < -0.35 and absf(sx) < 0.5:
					braking = true  # straight back = dig in, then back up
				else:
					var cfx := sin(cam_yaw)
					var cfz := cos(cam_yaw)
					want_yaw = atan2(cfx * sy + -cfz * sx, cfz * sy + cfx * sx)
					throttle = mag
					chase = 1
			else:
				if ky != 0.0 or both:
					autorun = false
				if Controls.steering():
					if ky < 0.0:
						braking = true
					elif ky > 0.0 or both or autorun:
						throttle = 1.0
					want_yaw = cam_yaw
					chase = 2
					side = kx
				elif ky < 0.0 and kx == 0.0:
					braking = true  # straight back = dig in, then back up
				elif kx != 0.0 or ky > 0.0:
					var cfx := sin(cam_yaw)
					var cfz := cos(cam_yaw)
					want_yaw = atan2(cfx * ky + -cfz * kx, cfz * ky + cfx * kx)
					throttle = 1.0
					chase = 1
				elif autorun:
					throttle = 1.0

		# Gallop: hold, or toggle if the player prefers.
		var want_gallop := false
		if not locked and auto_target == null:
			if Settings.values.gallop_toggle:
				if Controls.pressed("gallop"):
					gallop_on = not gallop_on
				if throttle < 0.1:
					gallop_on = false
				want_gallop = gallop_on
			else:
				want_gallop = Controls.down("gallop")
		var want_walk: bool = not locked and Controls.down("walk")
		if exhausted:
			want_gallop = false

		# ------------------------------------------------ speed
		water = maxf(0.0, TerrainM.WATER_LEVEL - t.height(x, z))
		var on_deck: bool = lv.on_bridge(x, z, y)
		if on_deck:
			water = 0.0
		if not grounded and y > TerrainM.WATER_LEVEL + 0.3:
			water = 0.0  # sailing over it does not count as wading
		var was_swimming := swimming
		swimming = water > 1.25 and grounded
		# In and out of the water.
		if water > 0.3:
			if not _in_water:
				_in_water = true
				_water_event("enter", M.clamp01(absf(speed) / 9.0 + (0.5 if not grounded else 0.0)))
			dry_t = 0.0
		else:
			dry_t += dt
			if _in_water and water < 0.12:
				_in_water = false
				_water_event("leave", 1.0 if _swam else 0.4)
				_swam = false
		if swimming and not was_swimming:
			_swam = true
			_water_event("swim", 1.0)
		var top := speed_gallop if want_gallop and throttle > 0.3 else (speed_walk if want_walk else speed_trot)
		if auto_target != null:
			top = speed_trot
		if swimming:
			# A horse swims about as fast as it walks; harder if it is asked to.
			top = 4.1 if want_gallop and throttle > 0.3 else 3.0
		elif water > 0.35:
			top = minf(top, lerpf(5.0, 2.6, M.clamp01((water - 0.35) / 0.9)))
		var target := top * throttle
		var diff := M.angle_diff(yaw, want_yaw)
		if chase == 1 and auto_target == null:
			# Asked to go somewhere it is not facing, a horse at a walk comes round almost
			# on the spot and then sets off; at speed it only checks its stride.
			var sharp := M.clamp01((absf(diff) - 0.5) / 1.1)
			target *= lerpf(1.0, lerpf(0.2, 0.45, M.clamp01(absf(speed) / 7.0)), sharp)
		elif absf(diff) > 1.3:
			target *= 0.45  # slow down for sharp turns
		if braking:
			target = 0.0 if speed > 0.6 else -speed_back
		if locked:
			target = 0.0

		var rate := (12.0 if speed < 0.0 else 7.5) if target > speed else (15.0 if braking or locked else 8.0)
		# Water drags: slow to get going, quick to stop.
		if water > 0.3:
			rate *= lerpf(1.0, 0.45, M.clamp01((water - 0.3) / 0.95)) if target > speed else 1.25
		if grounded:
			if speed < target:
				speed = minf(target, speed + rate * dt)
			else:
				speed = maxf(target, speed - rate * dt)

		# ------------------------------------------------ steering
		var pace := M.clamp01(absf(speed) / speed_gallop)
		var max_turn := lerpf(3.3, 1.45, pace)
		var turn := 0.0
		if not locked:
			if chase == 2:
				# The mouse leads and the horse comes round smartly, even standing still.
				var quick := lerpf(7.5, 3.0, pace)
				turn = clampf(diff * 12.0, -quick, quick)
			elif chase == 1:
				if throttle > 0.0:
					turn = clampf(diff * 6.0, -max_turn, max_turn)
		if not grounded:
			turn *= 0.35
		elif swimming:
			turn *= 0.6
		# Sir Osric hauls on the reins. Steer against him to keep your line.
		resisting = 0.0
		if tug.active and not locked and grounded:
			var pull: float = clampf(M.angle_diff(yaw, tug.yaw) * 1.6, -1.0, 1.0) * tug.strength
			var moving := M.clamp01(absf(speed) / 2.5)
			if signf(turn) != signf(pull) and absf(turn) > 0.2:
				resisting = M.clamp01(absf(turn) / max_turn)
			turn += pull * (0.35 + 0.65 * moving)
		yaw += turn * dt
		turn_rate = M.damp(turn_rate, turn, 12, dt)

		# ------------------------------------------------ stamina
		var sprinting := speed > speed_trot + 1.5 and grounded
		if swimming:
			# Swimming is work, and swimming hard is a lot of it.
			stamina -= (8.5 if speed > 3.3 else 2.2) * dt
			rest_t = 0.0
			gallop_time = 0.0
		elif sprinting:
			stamina -= 8.2 * dt
			rest_t = 0.0
			gallop_time += dt
		else:
			rest_t += dt
			gallop_time = 0.0
			if rest_t > 0.9:
				stamina += (19.0 if absf(speed) < 3.0 else 12.0) * dt
		stamina = clampf(stamina, 0.0, 100.0)
		if stamina <= 0.0 and not exhausted:
			exhausted = true
			gallop_on = false
			ev.on_exhausted.call()
		if exhausted and stamina >= 30.0:
			exhausted = false

		# ------------------------------------------------ actions
		if not locked and grounded and auto_target == null:
			if Controls.pressed("jump") and stamina >= 5.0 and water < 0.9:
				vy = JUMP_V
				# A horse springs forward when it jumps, so a fence can be cleared from a standstill.
				if throttle > 0.3 and not braking:
					speed = maxf(speed, 5.6)
				grounded = false
				stamina -= 6.0
				rest_t = 0.0
				air_time = 0.0
				ev.on_jump.call()
			elif Controls.pressed("kick") and stamina >= 6.0:
				kick_t = 0.0
				kick_hit = false
				stamina -= 8.0
				rest_t = 0.0
				# Whichever end is nearer the problem.
				kick_front = ev.has("aim_kick") and ev.aim_kick.call() > 0
				horse.play("strike" if kick_front else "kick")
			elif Controls.pressed("dodge") and dodge_cd <= 0.0 and stamina >= DODGE_COST * 0.5 and water < 0.9:
				# A hop the way the player is steering (as seen from the camera), or straight
				# back if no direction is held.
				var hx := kx if absf(kx) + absf(ky) > 0.0 else sx
				var hy := ky if absf(kx) + absf(ky) > 0.0 else sy
				if M.hypot(hx, hy) > 0.3:
					var cfx := sin(cam_yaw)
					var cfz := cos(cam_yaw)
					var l := M.hypot(hx, hy)
					dodge_x = (cfx * hy - cfz * hx) / l
					dodge_z = (cfz * hy + cfx * hx) / l
				else:
					dodge_x = -sin(yaw)
					dodge_z = -cos(yaw)
				dodge_t = DODGE_TIME
				dodge_safe = DODGE_SAFE
				dodge_cd = DODGE_COOLDOWN
				stamina = maxf(0.0, stamina - DODGE_COST)
				rest_t = 0.0
				# A hop, not a slide: all four feet leave the ground for a moment.
				vy = 3.1
				grounded = false
				air_time = 0.0
				speed *= 0.5
				if ev.has("on_dodge"):
					ev.on_dodge.call(dodge_x, dodge_z)
			elif Controls.pressed("interact"):
				var it = nearest_interactable()
				if it != null:
					eating = it
					eat_t = 0.0
					eat_done = false
					eat_dur = 1.7 if it.kind == "apple" else (2.4 if it.kind == "hay" else 2.2)
					ev.on_eat_start.call(it)
			elif Controls.pressed("whinny") and whinny_cd <= 0.0:
				whinny_cd = 2.2
				horse.play("whinny")
				ev.on_whinny.call()
			# Buck: hold, so it never happens by accident.
			if Controls.down("buck"):
				buck_hold += dt
				if buck_hold >= (0.5 if Settings.values.hold_to_buck else 0.02):
					buck_hold = 0.0
					buck_t = 0.0
					buck_done = false
					horse.play("buck")
			else:
				buck_hold = maxf(0.0, buck_hold - dt * 2.0)
		elif not Controls.down("buck"):
			buck_hold = 0.0

		if kick_t >= 0.0:
			kick_t += dt
			if not kick_hit and kick_t >= (0.33 if kick_front else 0.19):
				kick_hit = true
				var end := 1.0 if kick_front else -1.0
				var bx := sin(yaw) * end
				var bz := cos(yaw) * end
				var out := 2.2 if kick_front else 1.9
				ev.on_kick.call(x + bx * out, z + bz * out, bx, bz)
			if kick_t > (0.64 if kick_front else 0.5):
				kick_t = -1.0
		if buck_t >= 0.0:
			buck_t += dt
			if not buck_done and buck_t >= 0.22:
				buck_done = true
				ev.on_buck.call()
			if buck_t > 0.7:
				buck_t = -1.0
		if eating != null:
			eat_t += dt
			# Turn to face the food.
			var it = eating
			var face := atan2(it.x - x, it.z - z)
			if M.hypot(it.x - x, it.z - z) > 0.9:
				yaw += clampf(M.angle_diff(yaw, face) * 5.0, -3.0, 3.0) * dt
			if not eat_done and eat_t > eat_dur * 0.5:
				eat_done = true
				if it.kind != "water":
					it.used = true
					if it.obj != null:
						it.obj.visible = false
				var gain := 45.0 if it.kind == "apple" else (100.0 if it.kind == "hay" else 35.0)
				stamina = minf(100.0, stamina + gain)
				if stamina >= 30.0:
					exhausted = false
				ev.on_eat.call(it)
			if eat_t > eat_dur:
				eating = null

		# ------------------------------------------------ move
		var fx := sin(yaw)
		var fz := cos(yaw)
		x += fx * speed * dt
		z += fz * speed * dt
		# Sidestep: a careful walk straight sideways, slower the faster the horse is going.
		var side_goal := side * lerpf(2.6, 1.2, pace) if grounded and not locked else 0.0
		strafe = M.damp(strafe, side_goal, 9, dt)
		if absf(strafe) > 0.01:
			x += -fz * strafe * dt
			z += fx * strafe * dt
		if dodge_t > 0.0:
			# Fast off the mark, easing out as the hooves come down.
			var k := DODGE_SPEED * (0.45 + 0.75 * dodge_t / DODGE_TIME)
			x += dodge_x * k * dt
			z += dodge_z * k * dt
			dodge_t = maxf(0.0, dodge_t - dt)

		# The river pushes: a nudge at the knees, the full current once afloat.
		current = Vector2.ZERO
		if water > 0.3 and grounded:
			current = TerrainM.river_flow(x, z) * M.clamp01((water - 0.3) / 0.95)
			x += current.x * dt
			z += current.y * dt

		var ground: float = lv.ground_at(x, z, y)
		_pos.x = x
		_pos.z = z
		var hit = lv.colliders.resolve(_pos, RADIUS, maxf(0.0, y - ground))
		if hit != null:
			# How hard did we run into it?
			var into: float = -(fx * hit.nx + fz * hit.nz) * speed
			x = _pos.x
			z = _pos.z
			# Mid-jump against something jumpable (a fence, a low rock): keep the momentum,
			# so a jump begun right up against it still carries over once the hooves clear.
			var hopping: bool = not grounded and hit.collider.h < 50
			if into > 1.5 and not hopping:
				speed *= 0.3 if into > 6.0 else 0.75
			if into > 6.5 and bump_cd <= 0.0 and not hopping:
				bump_cd = 1.2
				horse.play("hit")
				ev.on_bump.call(hit.collider, into)

		# Stay in the world, and near the road.
		x = clampf(x, TerrainM.BOUNDS.min_x + 8.0, TerrainM.BOUNDS.max_x - 8.0)
		z = clampf(z, TerrainM.BOUNDS.min_z + 8.0, TerrainM.BOUNDS.max_z - 8.0)
		var rd: float = t.road_distance(x, z)
		if rd > 82.0:
			var s: float = t.road_progress(x, z)
			var road = t.road_at(s)
			var dx: float = road.x - x
			var dz: float = road.z - z
			var d := M.hypot(dx, dz)
			if d == 0.0:
				d = 1.0
			var push := (rd - 82.0) * 2.5 * dt
			x += (dx / d) * push
			z += (dz / d) * push
			if stray_cd <= 0.0:
				stray_cd = 14.0
				ev.on_stray.call()

		# ------------------------------------------------ vertical
		var g2: float = lv.ground_at(x, z, y)
		# Deep water: the horse swims, body low in the water.
		var float_y: float = TerrainM.WATER_LEVEL - 1.2
		var floor_y := maxf(g2, float_y if water > 1.25 and not on_deck else -INF)
		if grounded:
			if y - floor_y > 0.7:
				grounded = false  # walked off an edge
				vy = 0.0
				air_time = 0.0
			else:
				y = floor_y
		else:
			air_time += dt
			vy -= GRAVITY * dt
			y += vy * dt
			# Sailing over something? Remember it for the landing.
			var under: int = lv.colliders.low_under(x, z, RADIUS * 0.5)
			if under >= 0 and y - g2 > lv.colliders.items[under].h:
				_cleared[under] = true
			if y <= floor_y and vy <= 0.0:
				y = floor_y
				var hard := M.clamp01(-vy / 9.0)
				vy = 0.0
				grounded = true
				ev.on_land.call(hard)
				if not _cleared.is_empty():
					# Only a clean one counts: landed beyond it, not on top of it.
					if lv.colliders.low_under(x, z, RADIUS * 0.5) < 0 and ev.has("on_leap"):
						ev.on_leap.call(_cleared.keys())
					_cleared = {}

		accel = M.damp(accel, (speed - prev_speed) / maxf(dt, 1e-3), 10, dt)
		sync(dt)

	func _water_event(kind: String, strength: float) -> void:
		if ev.has("on_water"):
			ev.on_water.call(kind, strength)

	## Push the animation rig to match.
	func sync(dt := 0.0) -> void:
		var h = horse
		h.root.position = Vector3(x, y, z)
		h.root.rotation.y = yaw
		if dt <= 0.0:
			return
		var sl_pitch := 0.0
		var sl_roll := 0.0
		if grounded and water < 1.2 and not level.on_bridge(x, z, y):
			var sl = level.terrain.slope(x, z, yaw)
			sl_pitch = sl.pitch
			sl_roll = sl.roll
		var d = drive
		# A sidestep is walked, not slid: the legs keep time with it.
		d.speed = speed if absf(speed) >= absf(strafe) else absf(strafe)
		d.turn = turn_rate
		d.accel = accel
		d.grounded = grounded
		d.vy = vy
		d.slope_pitch = clampf(sl_pitch, -0.5, 0.5)
		d.slope_roll = clampf(sl_roll, -0.4, 0.4)
		d.tired = 1.0 if exhausted else M.clamp01(1.0 - stamina / 45.0)
		d.annoyed = annoyed
		d.alert = alert
		d.rearing = rearing
		d.eating = eating != null or graze
		d.look_at = null if eating != null else look_at
		d.water = water
		h.update(dt, d)
