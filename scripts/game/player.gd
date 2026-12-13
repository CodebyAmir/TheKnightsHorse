# You: the horse. Movement, stamina and the things a horse can do about a knight.
# Use as:  const PlayerM = preload("res://scripts/game/player.gd")
#
# PlayerEvents (the `ev` given to Player.new) is a Dictionary of Callables:
#   on_jump()                         on_land(hard)
#   on_kick(x, z, dir_x, dir_z)       on_whinny()
#   on_buck()                         on_bump(collider, speed)
#   on_eat(interactable)              on_eat_start(interactable)
#   on_stray()                        on_exhausted()
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const HorseM = preload("res://scripts/actors/horse.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")

const SPEED := {"walk": 2.4, "trot": 6.6, "gallop": 13.6, "back": 1.7}
const RADIUS := 0.85
const GRAVITY := 17.0
const JUMP_V := 7.4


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
	var gallop_time := 0.0
	## How strongly the player is steering against the reins (for the HUD).
	var resisting := 0.0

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

	## 0..1 progress of holding the buck button.
	func buck_charge() -> float:
		return M.clamp01(buck_hold / 0.5)

	func place(x_: float, z_: float, yaw_: float) -> void:
		x = x_
		z = z_
		yaw = yaw_
		speed = 0.0
		vy = 0.0
		grounded = true
		y = level.ground_at(x, z, 99)
		kick_t = -1.0
		buck_t = -1.0
		eating = null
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
		stray_cd -= dt
		bump_cd -= dt

		var speed_walk: float = SPEED.walk
		var speed_trot: float = SPEED.trot
		var speed_gallop: float = SPEED.gallop
		var speed_back: float = SPEED.back

		# ------------------------------------------------ what the player is asking for
		var mx: float = Controls.move_x
		var my: float = Controls.move_y
		var want_yaw := yaw
		var throttle := 0.0
		var braking := false
		var locked := frozen or busy()

		if auto_target != null:
			var dx: float = auto_target.x - x
			var dz: float = auto_target.z - z
			var d := M.hypot(dx, dz)
			want_yaw = atan2(dx, dz)
			throttle = auto_target.speed / speed_trot if d > 1.2 else 0.0
			mx = 0.0
			my = 0.0
		elif not locked:
			var mag := minf(1.0, M.hypot(mx, my))
			if my < -0.35 and absf(mx) < 0.5:
				braking = true  # straight back = dig in, then back up
			elif mag > 0.12:
				var cfx := sin(cam_yaw)
				var cfz := cos(cam_yaw)
				var dx := cfx * my + -cfz * mx
				var dz := cfz * my + cfx * mx
				want_yaw = atan2(dx, dz)
				throttle = mag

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
		var top := speed_gallop if want_gallop and throttle > 0.3 else (speed_walk if want_walk else speed_trot)
		if auto_target != null:
			top = speed_trot
		if water > 0.35:
			top = minf(top, lerpf(5.0, 2.3, M.clamp01((water - 0.35) / 0.9)))
		var target := top * throttle
		var diff := M.angle_diff(yaw, want_yaw)
		if absf(diff) > 1.3:
			target *= 0.45  # slow down for sharp turns
		if braking:
			target = 0.0 if speed > 0.6 else -speed_back
		if locked:
			target = 0.0

		var rate := (12.0 if speed < 0.0 else 7.5) if target > speed else (15.0 if braking or locked else 8.0)
		if grounded:
			if speed < target:
				speed = minf(target, speed + rate * dt)
			else:
				speed = maxf(target, speed - rate * dt)

		# ------------------------------------------------ steering
		var max_turn := lerpf(3.3, 1.45, M.clamp01(absf(speed) / speed_gallop))
		var turn := 0.0
		if throttle > 0.0 and not locked:
			turn = clampf(diff * 6.0, -max_turn, max_turn)
		if not grounded:
			turn *= 0.35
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
		if sprinting:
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
			if Controls.pressed("jump") and stamina >= 5.0:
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
				horse.play("kick")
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
			if not kick_hit and kick_t >= 0.19:
				kick_hit = true
				var bx := -sin(yaw)
				var bz := -cos(yaw)
				ev.on_kick.call(x + bx * 1.9, z + bz * 1.9, bx, bz)
			if kick_t > 0.5:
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
			if y <= floor_y and vy <= 0.0:
				y = floor_y
				var hard := M.clamp01(-vy / 9.0)
				vy = 0.0
				grounded = true
				ev.on_land.call(hard)

		accel = M.damp(accel, (speed - prev_speed) / maxf(dt, 1e-3), 10, dt)
		sync(dt)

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
		d.speed = speed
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
