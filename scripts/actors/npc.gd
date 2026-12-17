# Everyone else: chickens, the scarecrow, bandits and villagers.
# Use as:  const NpcM = preload("res://scripts/actors/npc.gd")
#
# NpcWorld (the `w` given to update): anything with
#   terrain (has height(x, z)), particles (gfx/particles.gd Particles),
#   horse_x, horse_z, horse_speed
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const HumanoidM = preload("res://scripts/actors/humanoid.gd")


# ------------------------------------------------------------------ chicken

class Chicken:
	var root: Node3D = B.pivot()
	var body: Node3D
	var head_p: Node3D
	var wing_l: Node3D
	var wing_r: Node3D
	var leg_l: MeshInstance3D
	var leg_r: MeshInstance3D
	var x: float
	var z: float
	var yaw: float
	var home_x: float
	var home_z: float
	var state := "peck"  # 'peck' | 'walk' | 'flee'
	var t: float
	var state_t := 0.0
	var phase := randf() * 10.0
	var hop := 0.0
	var vy := 0.0
	var cluck_t := randf() * 5.0
	## Set for one frame when the horse sends this bird flying.
	var just_scattered := false
	## Callable(kind: 'squawk' | 'cluck', x, z) or null.
	var on_sound = null
	## Herded (scripts/game/herding.gd decides where it goes): it does not bolt from the
	## horse or drift home by itself, and walks at `walk_speed`.
	var tame := false
	var walk_speed := 0.9

	func _init(x_: float, z_: float, rng) -> void:
		x = x_
		home_x = x_
		z = z_
		home_z = z_
		yaw = rng.f() * PI * 2.0
		t = rng.f() * 3.0
		var brown: bool = rng.f() < 0.3
		var feather := B.mat(0xb5763f if brown else 0xf7f2e8)
		var orange := B.mat(0xe89a2c)
		var red := B.mat(0xd23a2e)
		body = B.pivot(0, 0.24, 0, root)
		var torso := B.ball(0.15, feather, 0, 0, 0, 7, 5)
		torso.scale = Vector3(0.9, 0.95, 1.25)
		var tail := B.box(0.14, 0.17, 0.05, feather, 0, 0.1, -0.17)
		tail.rotation.x = -0.6
		B.add(body, [torso, tail])
		head_p = B.pivot(0, 0.1, 0.14, body)
		var beak := B.cone(0.03, 0.07, orange, 0, 0.1, 0.11, 4)
		beak.rotation.x = PI / 2.0
		B.add(head_p, [B.ball(0.075, feather, 0, 0.1, 0.03, 6, 5), beak, B.box(0.025, 0.06, 0.09, red, 0, 0.18, 0.03),
			B.box(0.025, 0.04, 0.03, red, 0, 0.05, 0.085), B.ball(0.013, B.mat(0x1a1410), 0.05, 0.115, 0.07, 4, 3),
			B.ball(0.013, B.mat(0x1a1410), -0.05, 0.115, 0.07, 4, 3)])
		wing_l = B.pivot(0.13, 0.05, 0, body)
		wing_r = B.pivot(-0.13, 0.05, 0, body)
		wing_l.add_child(B.box(0.03, 0.13, 0.2, feather, 0.01, -0.05, -0.01))
		wing_r.add_child(B.box(0.03, 0.13, 0.2, feather, -0.01, -0.05, -0.01))
		leg_l = B.cyl(0.012, 0.012, 0.13, orange, 0.05, 0.065, 0, 4)
		leg_r = B.cyl(0.012, 0.012, 0.13, orange, -0.05, 0.065, 0, 4)
		B.add(root, [leg_l, leg_r])
		root.scale = Vector3.ONE * M.rr(rng, 0.95, 1.2)

	func update(dt: float, w) -> void:
		just_scattered = false
		t -= dt
		state_t += dt
		phase += dt
		var dx: float = x - w.horse_x
		var dz: float = z - w.horse_z
		var dist := M.hypot(dx, dz)

		if not tame and state != "flee" and dist < 3.2 + absf(w.horse_speed) * 0.35:
			state = "flee"
			state_t = 0.0
			t = 1.6 + randf() * 1.2
			yaw = atan2(dx, dz) + (randf() - 0.5) * 1.2
			vy = 3.0 + randf() * 2.0
			just_scattered = absf(w.horse_speed) > 3.0
			if on_sound != null:
				on_sound.call("squawk", x, z)
			w.particles.feathers(x, w.terrain.height(x, z) + 0.3, z, 7 if just_scattered else 3)

		var speed := 0.0
		if state == "flee":
			speed = 6.2
			if t <= 0.0:
				state = "walk"
				t = 1.5
		elif state == "walk":
			speed = walk_speed
			# Drift back toward the yard.
			var hx := home_x - x
			var hz := home_z - z
			if not tame and M.hypot(hx, hz) > 7.0:
				yaw = M.damp_angle(yaw, atan2(hx, hz), 2.0, dt)
			if t <= 0.0:
				state = "peck"
				t = 1.0 + randf() * 3.0
		elif t <= 0.0:
			state = "walk"
			t = 1.0 + randf() * 2.5
			yaw += (randf() - 0.5) * 2.4

		x += sin(yaw) * speed * dt
		z += cos(yaw) * speed * dt
		# Hop.
		vy -= 18.0 * dt
		hop = maxf(0.0, hop + vy * dt)
		if hop == 0.0:
			vy = (2.5 + randf() * 1.5) if state == "flee" else 0.0

		var ground: float = w.terrain.height(x, z)
		root.position = Vector3(x, ground + hop, z)
		root.rotation.y = yaw

		var flee := 1.0 if state == "flee" else 0.0
		var flap := sin(phase * 38.0) * flee
		wing_l.rotation.z = 0.1 + (0.9 + flap * 0.8) * flee
		wing_r.rotation.z = -0.1 - (0.9 + flap * 0.8) * flee
		var step := sin(phase * (11.0 if state == "walk" else 22.0))
		leg_l.rotation.x = step * 0.7 if speed > 0.0 else 0.0
		leg_r.rotation.x = -step * 0.7 if speed > 0.0 else 0.0
		# Head: bobs when walking, stabs at the ground when pecking.
		var peck := pow(maxf(0.0, sin(phase * 6.0)), 6.0) if state == "peck" else 0.0
		body.rotation.x = peck * 0.9 - flee * 0.25
		head_p.position.z = 0.14 + (maxf(0.0, step) * 0.04 if state == "walk" else 0.0)
		head_p.rotation.x = peck * 0.4

		cluck_t -= dt
		if cluck_t <= 0.0 and dist < 22.0:
			cluck_t = 3.0 + randf() * 7.0
			if on_sound != null:
				on_sound.call("cluck", x, z)


# ------------------------------------------------------------------ scarecrow

class Scarecrow:
	var root: Node3D = B.pivot()
	var top: Node3D
	var hat: Node3D
	var t := randf() * 10.0
	var hit := 0.0
	var burst := false
	var x: float
	var z: float

	func _init(x_: float, y_: float, z_: float, yaw: float) -> void:
		x = x_
		z = z_
		root.position = Vector3(x_, y_, z_)
		root.rotation.y = yaw
		var wood := B.mat(0x7a5632)
		var sack := B.mat(0xd8be8a)
		var coat := B.mat(0x4f6b8a)
		var patch := B.mat(0xb5553c)
		var straw := B.mat(0xe6c65c)
		root.add_child(B.cyl(0.06, 0.07, 1.0, wood, 0, 0.5, 0, 6))
		top = B.pivot(0, 1.0, 0, root)
		top.add_child(B.cyl(0.05, 0.06, 0.9, wood, 0, 0.45, 0, 6))
		var bar := B.cyl(0.04, 0.04, 1.7, wood, 0, 0.62, 0, 6)
		bar.rotation.z = PI / 2.0
		top.add_child(bar)
		top.add_child(B.box(0.62, 0.7, 0.2, coat, 0, 0.36, 0))
		B.add(top, [B.box(0.18, 0.18, 0.02, patch, 0.14, 0.26, 0.105), B.box(0.13, 0.11, 0.02, B.mat(0xd9b24a), -0.16, 0.44, 0.105)])
		for side in [1.0, -1.0]:
			top.add_child(B.box(0.5, 0.2, 0.19, coat, side * 0.56, 0.62, 0))
			for i in 4:
				var tuft := B.box(0.03, 0.2, 0.03, straw, side * (0.86 + i * 0.012), 0.6 + (i - 1.5) * 0.04, (i - 1.5) * 0.04)
				tuft.rotation.z = side * (1.2 + i * 0.15)
				top.add_child(tuft)
		for i in 6:
			var tuft := B.box(0.03, 0.2, 0.03, straw, (i - 2.5) * 0.09, -0.05, 0.06)
			tuft.rotation.z = (i - 2.5) * 0.15
			top.add_child(tuft)
		# Sack head with a stitched, slightly worried face.
		var head := B.ball(0.21, sack, 0, 0.95, 0, 7, 6)
		head.scale = Vector3(1, 1.1, 1)
		top.add_child(head)
		var ink := B.mat(0x2b211a)
		for side in [1.0, -1.0]:
			var a := B.box(0.09, 0.022, 0.02, ink, side * 0.085, 0.99, 0.2)
			a.rotation.z = 0.78
			var b := B.box(0.09, 0.022, 0.02, ink, side * 0.085, 0.99, 0.2)
			b.rotation.z = -0.78
			B.add(top, [a, b])
		for i in 5:
			var stitch := B.box(0.05, 0.02, 0.02, ink, (i - 2) * 0.045, 0.875 + (i % 2) * 0.025, 0.2)
			stitch.rotation.z = 0.6 if i % 2 == 1 else -0.6
			top.add_child(stitch)
		var nose := B.cone(0.035, 0.12, B.mat(0xe07b2c), 0, 0.94, 0.25, 5)
		nose.rotation.x = PI / 2.0
		top.add_child(nose)
		hat = B.pivot(0, 1.13, 0, top)
		B.add(hat, [B.cyl(0.34, 0.36, 0.03, straw, 0, 0, 0, 9), B.cone(0.2, 0.26, straw, 0, 0.14, 0, 8), B.cyl(0.2, 0.2, 0.04, patch, 0, 0.04, 0, 8)])
		hat.rotation.z = 0.15

	## Bump it without destroying it.
	func nudge() -> void:
		hit = 1.0

	## Explode into straw. Returns the hat so the game can fling it (null if already burst).
	func destroy(particles):
		if burst:
			return null
		burst = true
		top.visible = false
		particles.straw(x, root.position.y + 1.4, z)
		return hat

	func restore() -> void:
		burst = false
		top.visible = true
		if hat.get_parent() != top:
			if hat.get_parent() != null:
				hat.get_parent().remove_child(hat)
			top.add_child(hat)
			hat.position = Vector3(0, 1.13, 0)
			hat.rotation = Vector3(0, 0, 0.15)
			hat.visible = true

	func update(dt: float) -> void:
		t += dt
		hit = maxf(0.0, hit - dt * 1.5)
		top.rotation.z = sin(t * 1.1) * 0.035 + sin(t * 17.0) * 0.12 * hit
		top.rotation.x = sin(t * 0.8 + 1.0) * 0.02


# ------------------------------------------------------------------ people

const SKIN := [0xe8b996, 0xd9a47e, 0xc68e6a, 0xf0c8a6, 0xa9745a]
const TOPS := [0x7a8f5a, 0xa85a4a, 0x5a7aa8, 0xc9a24a, 0x8a6aa8, 0x4f8a80, 0xb5713f]
const BOTTOMS := [0x5b4a3a, 0x4a4f5b, 0x6b5a3a, 0x3f4a3a]
const HAIR := [0x3a2a1c, 0x6b4a2a, 0xc9a24a, 0x8a8a8a, 0x2a2a2a, 0xa5532a]


# VillagerMood: 'idle' | 'cheer' | 'wave' | 'fist' | 'sit'
class Villager:
	var h: HumanoidM.Humanoid
	var root: Node3D
	var mood := "idle"
	var seed_: float
	var t := 0.0
	## Turn to watch this point (the horse) if set: {x, z} or null.
	var watch = null
	var yaw: float

	## opts: optional keys apron (bool), hat (bool), scale (float), top (0xRRGGBB)
	func _init(x: float, y: float, z: float, yaw_: float, rng, opts: Dictionary = {}) -> void:
		# (The order of the random draws is the original's: skin, top, bottom, hair, belly.)
		var skin = M.pick(SKIN, rng)
		var top = opts.get("top", null)
		if top == null:
			top = M.pick(TOPS, rng)
		var bottom = M.pick(BOTTOMS, rng)
		var hair = M.pick(HAIR, rng)
		var look := {
			"skin": skin, "top": top, "bottom": bottom, "shoes": 0x3a2a1c, "hair": hair,
			"belly": M.rr(rng, 0.95, 1.3),
		}
		h = HumanoidM.Humanoid.new(look)
		root = h.root
		root.position = Vector3(x, y, z)
		yaw = yaw_
		root.rotation.y = yaw_
		var sc = opts.get("scale", null)
		if sc == null:
			sc = M.rr(rng, 0.92, 1.06)
		root.scale = Vector3.ONE * sc
		seed_ = rng.f() * 10.0
		if opts.get("apron", false):
			h.torso.add_child(B.box(0.3, 0.5, 0.03, B.mat(0xf2ead8), 0, 0.08, 0.16))
		var hat = opts.get("hat", null)
		if hat == null:
			hat = rng.f() < 0.5
		if hat:
			var straw := B.mat(M.pick([0xe6c65c, 0x8a5a3a, 0x5a7a4a], rng))
			B.add(h.head, [B.cyl(0.25, 0.26, 0.025, straw, 0, 0.25, 0, 9), B.cyl(0.13, 0.16, 0.12, straw, 0, 0.31, 0, 8)])
		h.snap = 9.0

	func update(dt: float) -> void:
		t += dt
		var p := h.target
		if watch != null:
			var want := atan2(watch.x - root.position.x, watch.z - root.position.z)
			yaw = M.damp_angle(yaw, want, 3.0, dt)
			root.rotation.y = yaw
		match mood:
			"cheer":
				HumanoidM.pose_cheer(p, t, seed_)
			"wave":
				HumanoidM.pose_wave(p, t, seed_)
			"fist":
				HumanoidM.pose_shake_fist(p, t)
			"sit":
				HumanoidM.pose_sit_talk(p, t, seed_)
			_:
				HumanoidM.pose_stand(p, t, seed_)
		h.apply(dt)


# BanditState: 'idle' | 'block' | 'windup' | 'strike' | 'recover' | 'stunned' | 'flying' | 'down' | 'flee' | 'gone'
class Bandit:
	var h: HumanoidM.Humanoid
	var root: Node3D
	var x: float
	var z: float
	var yaw: float
	var state := "idle"
	var hp: int
	var big: bool
	var radius: float
	var state_t := 0.0
	var t := randf() * 10.0
	var phase := 0.0
	var vel := Vector3.ZERO
	var y := 0.0
	var spin := 0.0
	var alarm: Node3D
	var cooldown := 0.0
	var home: Dictionary  # {x, z, yaw}
	## Where this bandit stands to bar the road: {x, z}.
	var post
	var windup_time := 0.9
	## How long he stays bent over his club after a swing (longer after a miss: scripts/game/fight.gd).
	var recover_time := 0.75
	## Set for one frame when the club comes down.
	var struck := false
	## Set for one frame when he lands after being kicked.
	var landed := false

	func _init(x_: float, z_: float, yaw_: float, big_: bool, post_, rng) -> void:
		big = big_
		hp = 2 if big else 1
		radius = 0.75 if big else 0.5
		x = x_
		z = z_
		yaw = yaw_
		home = {"x": x_, "z": z_, "yaw": yaw_}
		post = post_
		var skin = M.pick(SKIN, rng)
		var top = 0x5a4634 if big else M.pick([0x55633f, 0x6a5038, 0x4a5560], rng)
		var look := {
			"skin": skin, "top": top, "bottom": 0x3b3229, "shoes": 0x2a211a,
			"belly": 1.45 if big else 1.0,
		}
		h = HumanoidM.Humanoid.new(look)
		root = h.root
		root.scale = Vector3.ONE * (1.38 if big else M.rr(rng, 0.95, 1.05))
		# Hood, mask, and a club with ideas above its station.
		var hood := B.ball(0.185, B.mat(0x3d3024 if big else 0x3f4a33), 0, 0.15, -0.02, 8, 6)
		hood.scale = Vector3(1, 1.05, 1.05)
		var hood_tip := B.cone(0.09, 0.2, B.mat(0x3d3024 if big else 0x3f4a33), 0, 0.3, -0.12, 6)
		hood_tip.rotation.x = -0.9
		B.add(h.head, [hood, hood_tip, B.box(0.3, 0.07, 0.06, B.mat(0x1f1a16), 0, 0.165, 0.125)])
		if big:
			h.head.add_child(B.box(0.2, 0.09, 0.06, B.mat(0x2a1f18), 0, 0.045, 0.14))  # beard
		h.torso.add_child(B.box(0.44, 0.06, 0.3, B.mat(0x2a211a), 0, 0.06, 0))
		var club := B.pivot(0, -0.03, 0, h.wrist_r)
		var shaft := B.cyl(0.06, 0.03, 0.75, B.mat(0x7a5632), 0, 0, 0.36, 6)
		shaft.rotation.x = PI / 2.0
		club.add_child(shaft)
		for i in 4:
			var a := (float(i) / 4.0) * PI * 2.0
			club.add_child(B.cone(0.02, 0.05, B.mat(0x9a9aa2, {"metal": 0.6}), cos(a) * 0.065, sin(a) * 0.065, 0.62, 4))
		# "!" that appears before a swing, so the player can see it coming.
		alarm = B.pivot(0, 2.25, 0, root)
		var red := B.mat(0xff4433, {"emissive": 0xaa1100})
		B.add(alarm, [B.box(0.09, 0.3, 0.09, red, 0, 0.12, 0), B.box(0.09, 0.09, 0.09, red, 0, -0.1, 0)])
		alarm.visible = false
		h.snap = 12.0

	func threat() -> bool:
		# Knocked flying or flat on the ground but not finished (Big Mabel): she will be back.
		return hp > 0 and state != "gone" and state != "flee"

	func solid() -> bool:
		return state == "idle" or state == "block" or state == "windup" or state == "strike" \
			or state == "recover" or state == "stunned"

	func alert() -> void:
		if state == "idle":
			set_state("block")

	func stun() -> void:
		if solid():
			set_state("stunned")
			alarm.visible = false

	## Sent flying by a hoof. Returns true if that finished him.
	func kick(dir_x: float, dir_z: float, power: float = 1.0) -> bool:
		if not solid():
			return false
		hp -= 1
		vel = Vector3(dir_x * 7.5 * power, 6.5 + power, dir_z * 7.5 * power)
		if big and hp > 0:
			vel *= 0.6
		spin = (-1.0 if randf() < 0.5 else 1.0) * 9.0
		alarm.visible = false
		set_state("flying")
		return hp <= 0

	func reset() -> void:
		x = home.x
		z = home.z
		yaw = home.yaw
		hp = 2 if big else 1
		y = 0.0
		root.visible = true
		alarm.visible = false
		h.target.pitch = 0.0
		h.pose.pitch = 0.0
		set_state("idle")

	func set_state(s: String) -> void:
		state = s
		state_t = 0.0

	func update(dt: float, w) -> void:
		struck = false
		landed = false
		t += dt
		state_t += dt
		cooldown -= dt
		var p := h.target
		var hx: float = w.horse_x - x
		var hz: float = w.horse_z - z
		var h_dist := M.hypot(hx, hz)
		var to_horse := atan2(hx, hz)
		var ground: float = w.terrain.height(x, z)

		match state:
			"idle":
				HumanoidM.pose_stand(p, t, x)
				p.a_rfwd = 0.3
				p.a_relb = 1.0
				p.wrist = 0.2
			"block":
				# Move to the post, but step toward the horse once it is close.
				var tx: float = post.x
				var tz: float = post.z
				if h_dist < 9.0:
					tx = w.horse_x
					tz = w.horse_z
				var dx := tx - x
				var dz := tz - z
				var d := M.hypot(dx, dz)
				var stop := radius + 1.9 if h_dist < 9.0 else 0.4
				var moving := d > stop
				if moving:
					var sp := 2.3 if big else 3.1
					yaw = M.damp_angle(yaw, atan2(dx, dz), 7.0, dt)
					x += sin(yaw) * sp * dt
					z += cos(yaw) * sp * dt
					phase += dt * 1.9
					HumanoidM.pose_walk(p, phase, 0.3)
					p.a_rfwd = 0.9
					p.a_relb = 1.3
					p.wrist = -0.2
				else:
					yaw = M.damp_angle(yaw, to_horse, 6.0, dt)
					HumanoidM.pose_guard(p, t, x)
				if h_dist < radius + 2.9 and cooldown <= 0.0 and absf(M.angle_diff(yaw, to_horse)) < 0.9:
					set_state("windup")
					alarm.visible = true
			"windup":
				yaw = M.damp_angle(yaw, to_horse, 3.0, dt)
				HumanoidM.pose_windup(p, t)
				alarm.rotation.y = t * 6.0
				alarm.scale = Vector3.ONE * (1.0 + sin(t * 20.0) * 0.15)
				if state_t > windup_time:
					alarm.visible = false
					struck = true
					set_state("strike")
			"strike":
				HumanoidM.pose_strike(p)
				h.snap = 26.0
				if state_t > 0.28:
					h.snap = 12.0
					set_state("recover")
			"recover":
				HumanoidM.pose_strike(p)
				p.lean = 0.35
				if state_t > recover_time:
					cooldown = 0.9
					set_state("block")
			"stunned":
				HumanoidM.pose_cower(p, t)
				if state_t > 1.8:
					set_state("block")
			"flying":
				vel.y -= 18.0 * dt
				x += vel.x * dt
				z += vel.z * dt
				y += vel.y * dt
				HumanoidM.pose_flail(p, t)
				h.target.pitch = h.pose.pitch + spin * dt
				h.pose.pitch = h.target.pitch
				if y <= 0.0 and vel.y < 0.0:
					y = 0.0
					h.pose.pitch = -1.5
					landed = true
					set_state("down")
			"down":
				HumanoidM.pose_lie(p, t)
				if state_t > (1.5 if hp > 0 else 1.1):
					h.target.pitch = 0.0
					if hp > 0:
						cooldown = 0.6
						set_state("block")
					else:
						set_state("flee")
						# Run for the trees, away from the horse.
						yaw = atan2(-hx, -hz) + (randf() - 0.5) * 0.8
			"flee":
				x += sin(yaw) * 7.0 * dt
				z += cos(yaw) * 7.0 * dt
				phase += dt * 2.8
				HumanoidM.pose_walk(p, phase, 1.0)
				p.a_lfwd = 2.6
				p.a_rfwd = 2.6  # hands in the air
				if state_t > 5.0:
					set_state("gone")
					root.visible = false
			_:
				pass
		root.position = Vector3(x, ground + y, z)
		root.rotation.y = yaw
		h.apply(dt)
