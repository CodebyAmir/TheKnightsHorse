# Third-person camera in the manner of World of Warcraft: it orbits the horse at
# the end of a rigid arm, exactly where the mouse put it.
#
#   left drag      look around; the horse carries on
#   right drag     look around and the horse turns to face that way (see player.gd)
#   wheel          zoom in and out
#   riding on      the view swings round behind the horse (Settings: cam_follow)
#
# The movement keys are read against this camera (forward = away from it), so the
# view never turns just because the horse did; it only follows, gently.
#
# Hills, water, walls and big rocks push the camera in toward the horse rather
# than letting it sink into them. Also: a little shake on impacts, and scripted
# shots for the title screen and story moments.
# Use as:  const CameraM = preload("res://scripts/game/camera.gd")
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")

const PITCH_MIN := -0.5
const PITCH_MAX := 1.45
const PITCH_REST := 0.3
const DIST_MIN := 2.6
const DIST_MAX := 24.0
const DIST_REST := 8.5
## Height above the hooves of the point the camera circles (the rider's chest).
const PIVOT_UP := 2.15
## Radians of turn per pixel of mouse travel at sensitivity 1.
const SENS := 0.0042
## Each wheel notch changes the distance by this factor.
const ZOOM_STEP := 1.14
## How keenly the view swings round behind a horse that is riding straight away from it.
const FOLLOW := 2.4


class FollowCam:
	## Direction the camera faces. The right mouse button steers the horse to it.
	var yaw := 0.0
	var pitch := PITCH_REST
	## Arm length: what the wheel asked for, the eased value, and what fits.
	var want_dist := DIST_REST
	var dist := DIST_REST
	var reach := DIST_REST
	var trauma := 0.0
	var time := 0.0
	var pos := Vector3.ZERO
	var target := Vector3.ZERO
	var fov_kick := 0.0
	# The scripted shot being held, if any.
	var shot := false
	var shot_pos := Vector3.ZERO
	var shot_look := Vector3.ZERO
	var shot_snap := false
	var blend := 1.0

	var cam: Camera3D
	var terrain
	## The level's obstacles (CollisionWorld), so walls stop the camera. Optional.
	var colliders = null

	var _look_idle := 9.0

	func _init(cam_: Camera3D, terrain_) -> void:
		cam = cam_
		terrain = terrain_

	## Add a jolt (0..1).
	func shake(amount: float) -> void:
		trauma = minf(1.0, trauma + amount)

	## Hold a fixed shot (two Vector3s). Pass null to return to following.
	func set_shot(pos_, look = null, snap := false) -> void:
		if pos_ == null or look == null:
			shot = false
			blend = 0.0
			return
		shot = true
		shot_pos = pos_
		shot_look = look
		shot_snap = snap

	## Drop the camera straight behind the horse (after teleports). Zoom and tilt
	## stay as the player left them.
	func snap_behind(x: float, y: float, z: float, yaw_: float) -> void:
		yaw = yaw_
		_look_idle = 9.0
		target = Vector3(x, y + PIVOT_UP, z)
		dist = want_dist
		reach = _clear(_arm(), dist)
		pos = target + _arm() * reach
		cam.position = pos
		_aim(target)
		blend = 1.0

	## Mouse, stick and wheel. Call before the horse moves, so that steering with
	## the right button uses this frame's view.
	func input(playing: bool) -> void:
		if not playing:
			return
		var v: Dictionary = Settings.values
		if Controls.looking:
			var sens: float = v.cam_sensitivity * SENS
			yaw = wrapf(yaw - Controls.look_dx * sens, -PI, PI)
			pitch = clampf(pitch + Controls.look_dy * sens * (-1.0 if v.invert_y else 1.0), PITCH_MIN, PITCH_MAX)
		if Controls.looking or Controls.lmb or Controls.rmb:
			_look_idle = 0.0
		if Controls.zoom_delta != 0.0:
			want_dist = clampf(want_dist * pow(ZOOM_STEP, Controls.zoom_delta), DIST_MIN, DIST_MAX)

	## Unit vector from the pivot out to the camera.
	func _arm() -> Vector3:
		var cp := cos(pitch)
		return Vector3(-sin(yaw) * cp, sin(pitch), -cos(yaw) * cp)

	## How far along `arm` the camera can go (up to `want`) before it would be in
	## the ground, under water or through a wall.
	func _clear(arm: Vector3, want: float) -> float:
		var free := want
		# The ground and the river: walk out along the arm until something is in the way.
		var steps := 14
		var last := 0.0
		for i in range(1, steps + 1):
			var d := want * float(i) / steps
			if _buried(target + arm * d):
				# Close in on the exact spot.
				var lo := last
				var hi := d
				for _k in 5:
					var mid := (lo + hi) * 0.5
					if _buried(target + arm * mid):
						hi = mid
					else:
						lo = mid
				free = lo
				break
			last = d
		# Walls, towers and boulders.
		if colliders != null and free > 0.5:
			var flat := Vector2(arm.x, arm.z)
			var t: float = colliders.sight(target.x, target.z, target.x + arm.x * free, target.z + arm.z * free, 0.35)
			if t < 1.0 and flat.length_squared() > 0.0001:
				free = maxf(0.0, free * t - 0.25)
		return clampf(free, 1.1, want)

	func _buried(p: Vector3) -> bool:
		var floor_y: float = maxf(terrain.height(p.x, p.z), TerrainM.WATER_LEVEL) + 0.4
		return p.y < floor_y

	## camera.lookAt(p), tolerant of nothing sensible to look at.
	func _aim(p: Vector3) -> void:
		var inside := cam.is_inside_tree()
		var dir := p - (cam.global_position if inside else cam.position)
		if dir.length_squared() < 0.00000001 or dir.normalized().cross(Vector3.UP).length_squared() < 0.00000001:
			return  # (Godot would complain); keep the last aim
		if inside:
			cam.look_at(p)
		else:
			cam.basis = Basis.looking_at(dir, Vector3.UP)

	func update(dt: float, x: float, y: float, z: float, horse_yaw: float, speed: float, playing: bool) -> void:
		time += dt
		var v: Dictionary = Settings.values

		# Riding on with the mouse at rest, the view swings round behind the horse:
		# briskly when the horse is heading away from the camera, lazily when it cuts
		# across the view, and barely at all when it comes straight at the camera. That
		# is what lets "left" mean a steady curve to the left instead of a spin.
		_look_idle += dt
		if playing and v.cam_follow and _look_idle > 0.5 and speed > 1.2 and not Controls.steering():
			var across := M.angle_diff(yaw, horse_yaw)
			var keen := maxf(0.15, 0.5 + 0.5 * cos(across))
			yaw = M.damp_angle(yaw, horse_yaw, FOLLOW * keen, dt)

		# The pivot sits on the rider; only height is eased, to take the steps out of rough ground.
		target.x = x
		target.z = z
		target.y = M.damp(target.y, y + PIVOT_UP, 16, dt)

		dist = M.damp(dist, want_dist, 10, dt)
		var arm := _arm()
		var free := _clear(arm, dist)
		# In at once when something is in the way, back out gently when it clears.
		reach = free if free < reach else minf(free, M.damp(reach, free, 6, dt))
		pos = target + arm * reach

		# Blend between the scripted shot and the follow camera.
		var look := target
		blend = M.damp(blend, 0.0 if shot else 1.0, 60.0 if shot and shot_snap else 2.2, dt)
		if shot:
			if shot_snap or blend < 0.002:
				cam.position = shot_pos
				look = shot_look
			else:
				cam.position = shot_pos.lerp(pos, blend)
				look = shot_look.lerp(target, blend)
		elif blend < 0.998:
			cam.position = cam.position.lerp(pos, M.clamp01(dt * 3.0 + blend * 0.05))
		else:
			cam.position = pos

		# Shake: quick, small, and optional.
		trauma = maxf(0.0, trauma - dt * 1.6)
		if v.cam_shake and not v.reduce_motion and trauma > 0.0:
			var s := trauma * trauma
			var t := time * 28.0
			cam.position.x += (M.noise2(t, 1.3) - 0.5) * s * 0.7
			cam.position.y += (M.noise2(t, 7.7) - 0.5) * s * 0.7
			look.x += (M.noise2(t, 13.1) - 0.5) * s * 0.5
			look.y += (M.noise2(t, 21.9) - 0.5) * s * 0.5
		_aim(look)

		# A slightly wider view at a gallop sells the speed.
		var kick := 0.0 if v.reduce_motion else M.clamp01((absf(speed) - 8.0) / 5.5) * 5.0
		fov_kick = M.damp(fov_kick, kick if playing else 0.0, 3, dt)
		var fov: float = v.fov + fov_kick
		if absf(cam.fov - fov) > 0.01:
			cam.fov = fov
