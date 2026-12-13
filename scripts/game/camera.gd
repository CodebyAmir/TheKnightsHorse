# Third-person camera that trails the horse, with gentle lag, a little shake
# on impacts, and scripted shots for the title screen and story moments.
# Use as:  const CameraM = preload("res://scripts/game/camera.gd")
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")


class FollowCam:
	## Direction the camera faces (used to make movement camera-relative).
	var yaw := 0.0
	var pitch := 0.24
	var user_yaw := 0.0
	var idle_look := 9.0
	var dist := 7.4
	var zoom := 1.0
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

	## Drop the camera straight behind the horse (after teleports).
	func snap_behind(x: float, y: float, z: float, yaw_: float) -> void:
		yaw = yaw_
		user_yaw = 0.0
		target = Vector3(x, y + 2.0, z)
		pos = _place()
		cam.position = pos
		_aim(target)
		blend = 1.0

	## Where the follow camera wants to be.
	func _place() -> Vector3:
		var d := dist * zoom
		var cp := cos(pitch)
		var out := Vector3(
			target.x - sin(yaw) * cp * d,
			target.y + sin(pitch) * d + 0.5,
			target.z - cos(yaw) * cp * d)
		var floor_y: float = terrain.height(out.x, out.z) + 0.7
		if out.y < floor_y:
			out.y = floor_y
		return out

	## camera.lookAt(p) of the original.
	func _aim(p: Vector3) -> void:
		var inside := cam.is_inside_tree()
		var dir := p - (cam.global_position if inside else cam.position)
		if dir.length_squared() < 0.00000001 or dir.normalized().cross(Vector3.UP).length_squared() < 0.00000001:
			return  # nothing sensible to look at (Godot would complain); keep the last aim
		if inside:
			cam.look_at(p)
		else:
			cam.basis = Basis.looking_at(dir, Vector3.UP)

	func update(dt: float, x: float, y: float, z: float, horse_yaw: float, speed: float, playing: bool) -> void:
		time += dt
		var v: Dictionary = Settings.values
		var sens: float = v.cam_sensitivity * 0.0042

		if playing:
			if Controls.look_dx != 0.0 or Controls.look_dy != 0.0:
				user_yaw -= Controls.look_dx * sens
				pitch = clampf(pitch + Controls.look_dy * sens * (-1.0 if v.invert_y else 1.0), -0.12, 1.0)
				idle_look = 0.0
			if Controls.zoom_delta != 0.0:
				zoom = clampf(zoom + Controls.zoom_delta * 0.08, 0.65, 1.6)
		idle_look += dt
		# After a moment without touching the camera, drift back behind the horse.
		if idle_look > 1.6 and absf(speed) > 1.0:
			user_yaw = M.damp(user_yaw, 0.0, 1.6, dt)
			pitch = M.damp(pitch, 0.24, 0.8, dt)
		user_yaw = clampf(user_yaw, -PI, PI)

		var follow := 2.6 if absf(speed) > 0.4 else 0.7
		yaw = M.damp_angle(yaw, horse_yaw + user_yaw, 14.0 if idle_look < 0.3 else follow, dt)
		# Aim a little ahead of the horse so the road ahead is visible.
		var ahead := clampf(speed * 0.22, -0.5, 2.6)
		var look := Vector3(x + sin(horse_yaw) * ahead, y + 2.0, z + cos(horse_yaw) * ahead)
		target.x = M.damp(target.x, look.x, 9, dt)
		target.y = M.damp(target.y, look.y, 5, dt)
		target.z = M.damp(target.z, look.z, 9, dt)
		dist = M.damp(dist, 7.4 + clampf(absf(speed), 0.0, 14.0) * 0.13, 3, dt)

		pos = _place()

		# Blend between the scripted shot and the follow camera.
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
			look = target
		else:
			cam.position = pos
			look = target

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

		# A wider view at a gallop sells the speed.
		var kick := 0.0 if v.reduce_motion else M.clamp01((absf(speed) - 8.0) / 5.5) * 9.0
		fov_kick = M.damp(fov_kick, kick if playing else 0.0, 3, dt)
		var fov: float = v.fov + fov_kick
		if absf(cam.fov - fov) > 0.01:
			cam.fov = fov
