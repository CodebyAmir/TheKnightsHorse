# The survival game's third-person camera: the old game's WoW camera (scripts/game/camera.gd),
# grown up a little.
#
#   action mode (default)  the mouse always turns the view; the pointer is hidden (Controls
#                          grabs it; menus and Alt give it back)
#   classic mode           as the old game: left drag looks, right drag looks and turns you
#   wheel                  zoom
#   on foot                low and close, over the squire's shoulders
#   in the saddle          higher and further back; it eases between the two
#   moving with the mouse at rest, the view swings round behind you (Settings: cam_follow)
#   locked on (lock_target, set by COMBAT)   keeps you and the target both in the frame
#
# Hills, water, walls and big rocks push the camera in rather than letting it sink into
# them. Plus a little shake on impacts, and a wider view at a gallop.
# Use as:  const CamM = preload("res://scripts/survival/hero/cam.gd")
#          var cam = CamM.Cam.new(camera3d, world)
#          cam.input(playing)   (before hero.update)  ...  cam.update(dt, hero, playing)
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")

const PITCH_MIN := -0.6
const PITCH_MAX := 1.4
const PITCH_REST := 0.26
const DIST_MIN := 1.4
const DIST_MAX := 22.0
## Arm length at rest, on foot and mounted (the wheel scales both together).
const DIST_FOOT := 4.4
const DIST_RIDE := 7.6
## Height of the point the camera circles above the ground under the hero.
const PIVOT_FOOT := 1.55
const PIVOT_RIDE := 2.45
## Radians of turn per pixel of mouse travel at sensitivity 1.
const SENS := 0.0042
const ZOOM_STEP := 1.14
## How keenly the view swings round behind someone heading away from it.
const FOLLOW_FOOT := 1.1
const FOLLOW_RIDE := 2.4


class Cam:
	var cam: Camera3D
	var world
	var yaw := 0.0
	var pitch := PITCH_REST
	## Zoom: 1 = rest. Multiplies the on-foot and mounted arm lengths.
	var zoom := 1.0
	var dist := DIST_FOOT
	var reach := DIST_FOOT
	var pivot_up := PIVOT_FOOT
	var trauma := 0.0
	var time := 0.0
	var pos := Vector3.ZERO
	var target := Vector3.ZERO
	var fov_kick := 0.0
	## null, or something with x, y, z to keep in view (COMBAT sets it).
	var lock_target = null
	var _lock_w := 0.0
	var _punch := 0.0
	var _look_idle := 9.0
	var _ride := 0.0

	func _init(cam_: Camera3D, world_) -> void:
		cam = cam_
		world = world_

	## A jolt (0..1).
	func shake(amount: float) -> void:
		trauma = minf(1.0, trauma + amount)

	## A quick push in (0..1) that springs straight back out: the clang of a deflect.
	func punch(amount: float) -> void:
		_punch = maxf(_punch, clampf(amount, 0.0, 1.0))

	## Straight behind the hero (after teleports, respawns).
	func snap_behind(hero) -> void:
		yaw = hero.yaw
		_look_idle = 9.0
		_ride = 1.0 if hero.mounted else 0.0
		pivot_up = lerpf(PIVOT_FOOT, PIVOT_RIDE, _ride)
		target = Vector3(hero.x, _ground(hero) + pivot_up, hero.z)
		dist = _want_dist()
		reach = _clear(_arm(), dist)
		pos = target + _arm() * reach
		cam.position = pos
		_aim(target)

	## Mouse, stick and wheel. Call before hero.update so that steering uses this frame's view.
	func input(playing: bool) -> void:
		if not playing:
			return
		var v: Dictionary = Settings.values
		if Controls.looking:
			var sens: float = float(v.cam_sensitivity) * SENS
			# Locked on, the mouse only nudges: the lock pulls the view back.
			yaw = wrapf(yaw - Controls.look_dx * sens, -PI, PI)
			pitch = clampf(pitch + Controls.look_dy * sens * (-1.0 if v.invert_y else 1.0), PITCH_MIN, PITCH_MAX)
			_look_idle = 0.0
		if Controls.lmb or Controls.rmb:
			_look_idle = 0.0
		if Controls.zoom_delta != 0.0:
			zoom = clampf(zoom * pow(ZOOM_STEP, Controls.zoom_delta), DIST_MIN / DIST_FOOT, DIST_MAX / DIST_RIDE)

	func _want_dist() -> float:
		return clampf(lerpf(DIST_FOOT, DIST_RIDE, _ride) * zoom, DIST_MIN, DIST_MAX)

	## Unit vector from the pivot out to the camera.
	func _arm() -> Vector3:
		var cp := cos(pitch)
		return Vector3(-sin(yaw) * cp, sin(pitch), -cos(yaw) * cp)

	func _ground(hero) -> float:
		# Mounted, the horse's hooves; on foot, the squire's feet (swimming: the water).
		if hero.mounted:
			return float(hero.mount.y)
		return float(hero.y)

	## How far along `arm` the camera can go (up to `want`) before it is in the ground,
	## under water or through a wall.
	func _clear(arm: Vector3, want: float) -> float:
		var free := want
		var steps := 12
		var last := 0.0
		for i in range(1, steps + 1):
			var d := want * float(i) / steps
			if _buried(target + arm * d):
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
		var col = world.colliders
		if col != null and free > 0.5:
			var flat := Vector2(arm.x, arm.z)
			if flat.length_squared() > 0.0001:
				var t: float = col.sight(target.x, target.z, target.x + arm.x * free, target.z + arm.z * free, 0.3)
				if t < 1.0:
					free = maxf(0.0, free * t - 0.25)
		return clampf(free, 0.9, want)

	func _buried(p: Vector3) -> bool:
		var g: float = world.height(p.x, p.z)
		var wl: float = world.water_level(p.x, p.z)
		return p.y < maxf(g, wl) + 0.35

	func _aim(p: Vector3) -> void:
		var inside := cam.is_inside_tree()
		var dir := p - (cam.global_position if inside else cam.position)
		if dir.length_squared() < 1e-8 or dir.normalized().cross(Vector3.UP).length_squared() < 1e-8:
			return
		if inside:
			cam.look_at(p)
		else:
			cam.basis = Basis.looking_at(dir, Vector3.UP)

	func update(dt: float, hero, playing: bool) -> void:
		time += dt
		var v: Dictionary = Settings.values
		_ride = M.damp(_ride, 1.0 if hero.mounted else 0.0, 3.0, dt)
		pivot_up = lerpf(PIVOT_FOOT, PIVOT_RIDE, _ride)
		var hx: float = hero.x
		var hz: float = hero.z
		var hy := _ground(hero)
		if hero.get("swimming") and not hero.mounted:
			hy += 0.35  # (the squire floats low: keep the view above the water)
		var speed: float = hero.speed

		# Locked on: turn so that the target is ahead, a little to the side of the hero.
		_lock_w = M.damp(_lock_w, 1.0 if lock_target != null else 0.0, 5.0, dt)
		if lock_target != null and playing:
			var tx: float = lock_target.x
			var tz: float = lock_target.z
			var want := atan2(tx - hx, tz - hz)
			yaw = M.damp_angle(yaw, want, 5.0 if _look_idle > 0.25 else 1.5, dt)
			var d := M.hypot(tx - hx, tz - hz)
			# Close: look down at it a little more; far: flatter.
			var want_pitch := lerpf(0.42, 0.2, M.clamp01((d - 2.0) / 10.0))
			pitch = M.damp(pitch, want_pitch, 2.0, dt)
		else:
			# Moving with the mouse at rest, the view swings round behind: briskly when
			# heading away from the camera, lazily across it, barely when coming at it.
			_look_idle += dt
			var idle_need := 0.5 if hero.mounted else 1.2
			if playing and v.get("cam_follow", true) and _look_idle > idle_need and speed > 1.2 and not Controls.steering():
				var heading: float = hero.yaw
				var across := M.angle_diff(yaw, heading)
				var keen := maxf(0.12, 0.5 + 0.5 * cos(across))
				yaw = M.damp_angle(yaw, heading, lerpf(FOLLOW_FOOT, FOLLOW_RIDE, _ride) * keen, dt)

		# The pivot sits on the hero; only height is eased, to take the steps out of rough ground.
		var piv := Vector3(hx, hy + pivot_up, hz)
		if lock_target != null:
			# Frame both: the pivot slides a little toward the target.
			var tp := Vector3(float(lock_target.x), float(lock_target.y) + 1.0, float(lock_target.z))
			var mid := piv.lerp(tp, 0.3)
			mid.y = lerpf(piv.y, tp.y, 0.15)
			piv = piv.lerp(mid, _lock_w)
		target.x = piv.x
		target.z = piv.z
		target.y = M.damp(target.y, piv.y, 14, dt) if absf(target.y - piv.y) < 3.0 else piv.y

		dist = M.damp(dist, _want_dist(), 6, dt)
		var arm := _arm()
		var free := _clear(arm, dist)
		reach = free if free < reach else minf(free, M.damp(reach, free, 5, dt))
		pos = target + arm * reach
		cam.position = pos

		var look := target
		trauma = maxf(0.0, trauma - dt * 1.6)
		if v.get("cam_shake", true) and not v.get("reduce_motion", false) and trauma > 0.0:
			var s := trauma * trauma
			var t := time * 28.0
			cam.position.x += (M.noise2(t, 1.3) - 0.5) * s * 0.6
			cam.position.y += (M.noise2(t, 7.7) - 0.5) * s * 0.6
			look.x += (M.noise2(t, 13.1) - 0.5) * s * 0.4
			look.y += (M.noise2(t, 21.9) - 0.5) * s * 0.4
		_aim(look)

		# A slightly wider view at a gallop or a sprint sells the speed.
		var kick := 0.0
		if not v.get("reduce_motion", false):
			kick = M.clamp01((speed - 8.0) / 5.5) * 5.0 if hero.mounted else M.clamp01((speed - 5.0) / 2.0) * 2.5
		fov_kick = M.damp(fov_kick, kick if playing else 0.0, 3, dt)
		_punch = maxf(0.0, _punch - dt * 6.0)
		var fov: float = float(v.get("fov", 70.0)) + fov_kick
		if not v.get("reduce_motion", false) and _punch > 0.0:
			fov -= _punch * _punch * 4.0
		if absf(cam.fov - fov) > 0.01:
			cam.fov = fov
