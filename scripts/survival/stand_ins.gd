# STAND-IN until WORLD, HERO and COMBAT land: the smallest versions of their modules that
# keep the survival systems runnable and testable. MainGame uses the real ones as soon as
# their files load (see MainGame._load_area); nothing here is meant to ship.
#   World   rolling meadow, a pond, rings of trees / rocks / bushes, a plain sky with time
#   Hero    a walking person (the old humanoid) and Pudding (the old horse) to ride
#   Cam     a third-person camera that orbits with the mouse
#   Combat  swings reach resource nodes (ev.on_node_hit); no creatures yet
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const CollidersM = preload("res://scripts/world/colliders.gd")
const HumanoidM = preload("res://scripts/actors/humanoid.gd")
const HorseM = preload("res://scripts/actors/horse.gd")
const HM2 = preload("res://scripts/actors/horse.gd")


# ====================================================================== world
# STAND-IN until WORLD lands
class World:
	const M2 = preload("res://scripts/core/mathx.gd")
	const BB = preload("res://scripts/gfx/build.gd")
	const S = preload("res://scripts/survival/stand_ins.gd")

	var root := Node3D.new()
	var structures_root := Node3D.new()
	var colliders
	var terrain
	var interactables: Array = []
	var home := {"x": 0.0, "z": 0.0, "radius": 34.0}
	var DAY_SECONDS := 1200.0
	var time_of_day := 9.0
	var day := 1
	var on_node_regrow: Callable
	var _nodes := {}
	var _node_mesh := {}
	var _sun := DirectionalLight3D.new()
	var _env := Environment.new()
	var _pond := Vector2(26, -30)

	func _init(seed_: int) -> void:
		root.name = "StandInWorld"
		colliders = S.Colliders.new()
		terrain = self
		structures_root.name = "Structures"
		root.add_child(structures_root)
		_env.background_mode = Environment.BG_COLOR
		_env.background_color = Color(0.62, 0.78, 0.92)
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_env.ambient_light_color = Color(0.7, 0.72, 0.65)
		_env.ambient_light_energy = 0.6
		_env.tonemap_mode = Environment.TONE_MAPPER_ACES
		_env.fog_enabled = true
		_env.fog_light_color = Color(0.75, 0.84, 0.92)
		_env.fog_density = 0.004
		var we := WorldEnvironment.new()
		we.environment = _env
		root.add_child(we)
		_sun.shadow_enabled = true
		_sun.light_energy = 1.1
		root.add_child(_sun)
		_ground_mesh()
		_scatter(seed_)

	func _ground_mesh() -> void:
		var pm := PlaneMesh.new()
		pm.size = Vector2(400, 400)
		pm.subdivide_width = 100
		pm.subdivide_depth = 100
		var st := SurfaceTool.new()
		st.create_from(pm, 0)
		var arr := st.commit_to_arrays()
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var cols := PackedColorArray()
		for i in verts.size():
			var v := verts[i]
			v.y = height(v.x, v.z)
			verts[i] = v
			var r := region_at(v.x, v.z)
			var c := Color(0.42, 0.6, 0.28)
			match r.id:
				"forest": c = Color(0.32, 0.5, 0.22)
				"hills": c = Color(0.55, 0.55, 0.42)
				"marsh": c = Color(0.36, 0.45, 0.3)
			if water_depth(v.x, v.z) > 0.0:
				c = Color(0.45, 0.42, 0.3)
			cols.append(c)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_COLOR] = cols
		arr[Mesh.ARRAY_NORMAL] = null
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var st2 := SurfaceTool.new()
		st2.create_from(am, 0)
		st2.generate_normals()
		var mi := MeshInstance3D.new()
		mi.mesh = st2.commit()
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 1.0
		mi.material_override = m
		root.add_child(mi)
		var water := MeshInstance3D.new()
		var wp := PlaneMesh.new()
		wp.size = Vector2(36, 36)
		water.mesh = wp
		var wm := StandardMaterial3D.new()
		wm.albedo_color = Color(0.25, 0.5, 0.65, 0.8)
		wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		water.material_override = wm
		water.position = Vector3(_pond.x, -0.6, _pond.y)
		root.add_child(water)

	func height(x: float, z: float) -> float:
		var h := (M2.fbm(x * 0.012 + 3.1, z * 0.012 - 1.7, 3) - 0.5) * 6.0
		var d := Vector2(x, z).length()
		h *= M2.clamp01((d - 15.0) / 40.0)  # the home meadow is flat
		var pd := Vector2(x, z).distance_to(_pond)
		if pd < 16.0:
			h = lerpf(-1.6, h, M2.sstep(9.0, 16.0, pd))
		return h

	func ground_at(x: float, z: float, _y_hint := 0.0) -> float:
		return height(x, z)

	func normal(x: float, z: float) -> Vector3:
		var e := 0.5
		return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()

	func water_level(x: float, z: float) -> float:
		return -0.6 if Vector2(x, z).distance_to(_pond) < 16.0 else -INF

	func water_depth(x: float, z: float) -> float:
		var wl := water_level(x, z)
		return maxf(0.0, wl - height(x, z)) if wl > -INF else 0.0

	func surface_at(x: float, z: float, _y := 0.0) -> String:
		if water_depth(x, z) > 0.05:
			return "water"
		return "grass" if region_at(x, z).id != "hills" else "stone"

	func on_bridge(_x: float, _z: float, _y: float) -> bool:
		return false

	func region_at(x: float, z: float) -> Dictionary:
		var d := Vector2(x, z).length()
		if d < 45.0:
			return {"id": "home", "name": "Home Meadow", "danger": 0.0}
		if d < 110.0:
			return {"id": "forest", "name": "The Old Forest", "danger": 0.3}
		if x > 0.0:
			return {"id": "hills", "name": "Greystone Hills", "danger": 0.55}
		return {"id": "marsh", "name": "Mire of Sorrows", "danger": 0.6}

	func can_build(x: float, z: float, r: float) -> bool:
		if water_depth(x, z) > 0.0:
			return false
		for id in _nodes:
			var n: Dictionary = _nodes[id]
			if n.state == "full" and Vector2(n.x - x, n.z - z).length() < r + n.r:
				return false
		return true

	func _scatter(seed_: int) -> void:
		var rng := M2.rng(seed_)
		var id := 1
		var plan := [
			["tree_oak", 26, 30.0, 95.0], ["tree_birch", 14, 25.0, 90.0], ["tree_pine", 14, 50.0, 140.0],
			["bush_berry", 14, 8.0, 70.0], ["plant_fiber", 22, 6.0, 60.0], ["sticks", 18, 6.0, 70.0],
			["herb", 8, 15.0, 80.0], ["mushroom", 8, 40.0, 110.0], ["rock_stone", 14, 14.0, 110.0],
			["rock_flint", 8, 14.0, 90.0], ["rock_iron", 6, 70.0, 150.0], ["rock_coal", 5, 70.0, 150.0],
			["clay", 6, 20.0, 40.0], ["tree_dead", 5, 80.0, 150.0], ["tree_giant", 3, 120.0, 170.0], ["fruit_tree", 3, 120.0, 170.0],
		]
		for p in plan:
			var tries := 0
			var n := 0
			while n < int(p[1]) and tries < 400:
				tries += 1
				var a := rng.f() * TAU
				var d := lerpf(float(p[2]), float(p[3]), rng.f())
				var x := cos(a) * d
				var z := sin(a) * d
				if water_depth(x, z) > 0.0 and p[0] != "clay":
					continue
				if p[0] == "clay":
					x = _pond.x + cos(a) * 15.0
					z = _pond.y + sin(a) * 15.0
				var kind: String = p[0]
				var r := 0.5
				if kind.begins_with("tree"):
					r = 0.6 if kind != "tree_giant" else 1.6
				elif kind.begins_with("rock"):
					r = 0.9
				var node := {"id": id, "kind": kind, "x": x, "y": height(x, z), "z": z, "r": r, "region": region_at(x, z).id, "state": "full", "hp": 1}
				_nodes[id] = node
				_draw_node(node)
				if kind.begins_with("tree") or kind.begins_with("rock"):
					node.col = colliders.add_circle(x, z, r * 0.7, 99.0, "node")
				id += 1
				n += 1

	func _draw_node(n: Dictionary) -> void:
		var holder := Node3D.new()
		holder.position = Vector3(n.x, n.y, n.z)
		var kind: String = n.kind
		var trunk := BB.mat(0x6a4a2a)
		if kind.begins_with("tree") or kind == "fruit_tree":
			var big := 2.2 if kind == "tree_giant" else 1.0
			var t := BB.cyl(0.22 * big, 0.3 * big, 3.0 * big, trunk, 0, 1.5 * big, 0, 7)
			t.name = "trunk"
			holder.add_child(t)
			var leaf := 0x3f7a2e if kind != "tree_pine" else 0x2f5a2a
			if kind == "tree_birch":
				leaf = 0x6a9a3a
			if kind == "tree_dead":
				leaf = 0x5a4a3a
			var crown := BB.ball(1.6 * big, BB.mat(leaf), 0, 3.6 * big, 0, 8, 6) if kind != "tree_pine" else BB.cone(1.4, 4.0, BB.mat(leaf), 0, 4.0, 0, 8)
			crown.name = "crown"
			holder.add_child(crown)
			if kind == "fruit_tree":
				var fr := BB.ball(0.25, BB.mat(0xf0a030), 0.8, 3.2, 0.6)
				fr.name = "fruit"
				holder.add_child(fr)
		elif kind.begins_with("rock"):
			var c := {"rock_stone": 0x9a968c, "rock_flint": 0x4f5663, "rock_iron": 0x9a6a52, "rock_coal": 0x2e2d30}
			holder.add_child(BB.ball(0.9, BB.mat(c[kind]), 0, 0.4, 0, 7, 5))
		else:
			var c2 := {"bush_berry": 0x3f6a2e, "plant_fiber": 0x8fb05a, "herb": 0x5f9a3c, "mushroom": 0xc8a070, "sticks": 0xa07a48, "clay": 0xb0704a}
			holder.add_child(BB.ball(0.45 if kind == "bush_berry" else 0.25, BB.mat(c2.get(kind, 0x888888)), 0, 0.3, 0, 7, 5))
			if kind == "bush_berry":
				var b := BB.ball(0.12, BB.mat(0x8c2f5a), 0.25, 0.5, 0.2)
				b.name = "fruit"
				holder.add_child(b)
		root.add_child(holder)
		_node_mesh[n.id] = holder

	func nodes_near(x: float, z: float, r: float) -> Array:
		var out: Array = []
		for id in _nodes:
			var n: Dictionary = _nodes[id]
			if absf(n.x - x) < r + n.r and absf(n.z - z) < r + n.r and Vector2(n.x - x, n.z - z).length() < r + n.r:
				out.append(n)
		return out

	func node(id) -> Dictionary:
		return _nodes.get(id, {})

	func set_node_state(id, state: String) -> void:
		var n: Dictionary = _nodes.get(id, {})
		if n.is_empty():
			return
		n.state = state
		var h: Node3D = _node_mesh[id]
		h.visible = state != "gone"
		var crown = h.get_node_or_null("crown")
		if crown != null:
			crown.visible = state == "full"
		var trunk = h.get_node_or_null("trunk")
		if trunk != null:
			trunk.scale = Vector3(1, 1, 1) if state == "full" else Vector3(1, 0.15, 1)
		var fruit = h.get_node_or_null("fruit")
		if fruit != null:
			fruit.visible = state == "full"
		if n.has("col"):
			colliders.set_enabled(n.col, state == "full")

	func random_point(_region_id: String, near: Vector3, min_d: float, max_d: float) -> Vector3:
		var a := randf() * TAU
		var d := randf_range(min_d, max_d)
		var x := near.x + cos(a) * d
		var z := near.z + sin(a) * d
		return Vector3(x, height(x, z), z)

	func set_time(hours: float) -> void:
		time_of_day = fposmod(hours, 24.0)

	func is_night() -> bool:
		return time_of_day < 5.5 or time_of_day > 20.5

	func light_level() -> float:
		return M2.clamp01(sin((time_of_day - 6.0) / 14.0 * PI) * 1.3)

	func update(dt: float, _focus: Vector3, _cam) -> void:
		var before := time_of_day
		time_of_day += dt * 24.0 / DAY_SECONDS
		if time_of_day >= 24.0:
			time_of_day -= 24.0
		if before < 6.0 and time_of_day >= 6.0:
			day += 1
		var l := light_level()
		_sun.light_energy = 0.15 + 1.0 * l
		_sun.rotation = Vector3(-0.3 - 0.9 * l, (time_of_day / 24.0) * TAU, 0)
		_env.background_color = Color(0.05, 0.07, 0.14).lerp(Color(0.62, 0.78, 0.92), l)
		_env.ambient_light_energy = 0.15 + 0.45 * l
		_env.fog_light_color = _env.background_color

	func map_image() -> Image:
		var img := Image.create(256, 256, false, Image.FORMAT_RGB8)
		for py in 256:
			for px in 256:
				# First row is the +Z (north) edge, first column the +X edge (see MapView).
				var x := (0.5 - px / 256.0) * 400.0
				var z := (0.5 - py / 256.0) * 400.0
				var c := Color(0.55, 0.68, 0.4)
				match region_at(x, z).id:
					"forest": c = Color(0.38, 0.55, 0.3)
					"hills": c = Color(0.62, 0.6, 0.48)
					"marsh": c = Color(0.42, 0.5, 0.38)
				if water_depth(x, z) > 0.0:
					c = Color(0.35, 0.55, 0.7)
				img.set_pixel(px, py, c)
		return img

	## (map_image covers this square, centred on the origin)
	var map_size := 400.0


## Colliders with the ids the contract asks for, on top of the old CollisionWorld.
class Colliders:
	const CM = preload("res://scripts/world/colliders.gd")
	var cw = CM.CollisionWorld.new()
	var _by_id := {}
	var _next := 1

	func add_circle(x: float, z: float, r: float, h: float = 99.0, tag: String = "") -> int:
		var c: Dictionary = cw.circle(x, z, r, h, tag)
		_by_id[_next] = c
		_next += 1
		return _next - 1

	func add_seg(ax: float, az: float, bx: float, bz: float, r: float = 0.2, h: float = 99.0, tag: String = "") -> int:
		var c: Dictionary = cw.seg(ax, az, bx, bz, r, h, tag)
		_by_id[_next] = c
		_next += 1
		return _next - 1

	func remove(id: int) -> void:
		if _by_id.has(id):
			_by_id[id].enabled = false
			_by_id.erase(id)

	func set_enabled(id: int, on: bool) -> void:
		if _by_id.has(id):
			_by_id[id].enabled = on

	func resolve(pos: Dictionary, r: float, above: float = 0.0):
		return cw.resolve(pos, r, above)

	func sight(ax: float, az: float, bx: float, bz: float, pad: float = 0.3) -> float:
		return cw.sight(ax, az, bx, bz, pad)

	func blocked(x: float, z: float, r: float) -> bool:
		return cw.blocked(x, z, r)

	func low_under(x: float, z: float, r: float) -> int:
		return cw.low_under(x, z, r)


# ====================================================================== hero and mount
# STAND-IN until HERO lands
class Mount:
	const HM = preload("res://scripts/actors/horse.gd")
	var horse = HM.Horse.new()
	var x := 4.0
	var y := 0.0
	var z := 3.0
	var yaw := 0.0
	var speed := 0.0
	var vitals := {"health": 100.0, "health_max": 100.0, "stamina": 100.0, "stamina_max": 100.0}
	var bags_capacity := 16
	var target = null  # Vector3 when called

	func place(px: float, pz: float, pyaw: float) -> void:
		x = px
		z = pz
		yaw = pyaw


class Hero:
	const HUM = preload("res://scripts/actors/humanoid.gd")
	const M3 = preload("res://scripts/core/mathx.gd")
	const S = preload("res://scripts/survival/stand_ins.gd")

	var world
	var ev: Dictionary
	var h = HUM.Humanoid.new({"skin": 0xe8b996, "top": 0x6a7a4a, "bottom": 0x5a4632, "shoes": 0x3a2a1a, "hair": 0x5a3a22})
	var root: Node3D
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var yaw := 0.0
	var speed := 0.0
	var grounded := true
	var vitals := {"health": 100.0, "health_max": 100.0, "stamina": 100.0, "stamina_max": 100.0}
	var mounted := false
	var mount: Mount
	var speed_mult := 1.0
	var _action := ""
	var _action_t := 0.0
	var _action_len := 0.0
	var _hit_sent := false
	var _phase := 0.0
	var _held := "none"
	var _dead := false

	func _init(world_, ev_: Dictionary) -> void:
		world = world_
		ev = ev_
		root = Node3D.new()
		root.name = "StandInHero"
		root.add_child(h.root)
		mount = S.Mount.new()
		root.add_child(mount.horse.root)

	func busy() -> bool:
		return _action != ""

	func play_action(name: String, sp := 1.0) -> float:
		_action = name
		_action_t = 0.0
		_action_len = {"gather": 0.9, "pick_up": 0.6, "eat": 1.2, "drink": 1.2, "build": 1.0, "chop": 0.7, "mine": 0.75, "attack_1": 0.55, "interact": 0.5}.get(name, 0.6) / sp
		_hit_sent = false
		return _action_len

	func equip(visual: String) -> void:
		_held = visual

	func tool_tip_world() -> Vector3:
		return Vector3(x + sin(yaw) * 1.2, y + 1.2, z + cos(yaw) * 1.2)

	func invulnerable() -> bool:
		return false

	func take_hit(_from: Vector3, _power: float) -> void:
		pass

	func die() -> void:
		_dead = true

	func revive(at: Vector3) -> void:
		_dead = false
		place(at.x, at.z, yaw)

	func place(px: float, pz: float, pyaw: float) -> void:
		x = px
		z = pz
		yaw = pyaw
		y = world.height(x, z)

	func call_mount() -> void:
		mount.target = Vector3(x, 0, z)

	func try_mount() -> void:
		if Vector2(mount.x - x, mount.z - z).length() < 3.0:
			mounted = true

	func dismount() -> void:
		mounted = false
		x = mount.x + cos(mount.yaw) * 1.4
		z = mount.z - sin(mount.yaw) * 1.4

	func update(dt: float, cam_yaw: float) -> void:
		if Controls.pressed("mount"):
			if mounted:
				dismount()
			else:
				try_mount()
		if Controls.pressed("whistle"):
			call_mount()
		var mx: float = Controls.move_x
		var my: float = Controls.move_y
		var want := Vector2(mx, my)
		var run: bool = Controls.down("gallop")
		if _dead:
			want = Vector2.ZERO
		if _action != "":
			_action_t += dt
			if not _hit_sent and _action_t > _action_len * 0.55:
				_hit_sent = true
				ev.on_hero_event.call(_action, "hit")
			if _action_t >= _action_len:
				var a := _action
				_action = ""
				ev.on_hero_event.call(a, "end")
		var top := (12.0 if run else 6.0) if mounted else (5.5 if run else 3.2)
		top *= speed_mult if not mounted else 1.0
		if want.length() > 0.1 and (_action == "" or mounted):
			var dir := atan2(want.x, want.y) + cam_yaw
			yaw = M3.damp_angle(yaw, dir, 10.0, dt)
			speed = M3.damp(speed, top * minf(1.0, want.length()), 6.0, dt)
		else:
			speed = M3.damp(speed, 0.0, 8.0, dt)
		var nx := x + sin(yaw) * speed * dt
		var nz := z + cos(yaw) * speed * dt
		var pos := {"x": nx, "z": nz}
		world.colliders.resolve(pos, 0.9 if mounted else 0.35)
		x = pos.x
		z = pos.z
		y = world.height(x, z)
		if run and speed > 4.0:
			vitals.stamina = maxf(0.0, vitals.stamina - dt * 8.0)
		else:
			vitals.stamina = minf(vitals.stamina_max, vitals.stamina + dt * 12.0)
		# the horse
		var m := mount
		if mounted:
			m.x = x
			m.z = z
			m.yaw = yaw
			m.speed = speed
		elif m.target != null:
			var d := Vector2(m.target.x - m.x, m.target.z - m.z)
			if d.length() > 2.5:
				m.yaw = M3.damp_angle(m.yaw, atan2(d.x, d.y), 6.0, dt)
				m.speed = M3.damp(m.speed, 6.0, 3.0, dt)
				m.x += sin(m.yaw) * m.speed * dt
				m.z += cos(m.yaw) * m.speed * dt
			else:
				m.target = null
		else:
			m.speed = M3.damp(m.speed, 0.0, 4.0, dt)
		m.y = world.height(m.x, m.z)
		m.horse.root.position = Vector3(m.x, m.y, m.z)
		m.horse.root.rotation.y = m.yaw
		var drive := S.HM2.HorseDrive.new()
		drive.speed = m.speed
		drive.grounded = true
		m.horse.update(dt, drive)
		# the squire
		root.get_child(0).visible = true
		h.root.position = Vector3(x, y + (1.0 if mounted else 0.0), z)
		h.root.rotation.y = yaw
		var p = h.target
		if _dead:
			HUM.pose_lie(p, 0.0)
		elif mounted:
			HUM.reset_pose(p)
			p.l_lfwd = 1.3
			p.l_rfwd = 1.3
			p.l_lknee = 1.4
			p.l_rknee = 1.4
		elif _action != "":
			HUM.reset_pose(p)
			var k := _action_t / maxf(0.01, _action_len)
			p.lean = 0.5 * sin(k * PI)
			p.a_rfwd = 2.6 - 3.2 * k
			p.a_lfwd = 0.5
		elif speed > 0.3:
			_phase += dt * speed * 0.55
			HUM.pose_walk(p, _phase, clampf((speed - 3.0) / 2.5, 0.0, 1.0))
		else:
			HUM.pose_stand(p, Time.get_ticks_msec() / 1000.0)
		h.apply(dt)


# STAND-IN until HERO lands
class Cam:
	var camera: Camera3D
	var world
	var yaw := PI
	var pitch := 0.35
	var dist := 6.5
	var lock_target = null
	var _shake := 0.0

	func _init(camera_: Camera3D, world_) -> void:
		camera = camera_
		world = world_

	func input(playing: bool) -> void:
		if not playing:
			return
		var s: float = float(Settings.values.get("cam_sensitivity", 1.0))
		yaw -= Controls.look_dx * 0.0035 * s
		pitch = clampf(pitch + Controls.look_dy * 0.0028 * s, -0.25, 1.2)
		dist = clampf(dist + Controls.zoom_delta * 0.6, 3.0, 14.0)

	func shake(amount: float) -> void:
		_shake = maxf(_shake, amount)

	func update(dt: float, hero, _playing: bool) -> void:
		_shake = maxf(0.0, _shake - dt * 2.0)
		var focus := Vector3(hero.x, hero.y + (2.4 if hero.mounted else 1.6), hero.z)
		var back := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) * dist
		var at := focus + back
		at.y = maxf(at.y, world.height(at.x, at.z) + 0.5)
		if _shake > 0.0:
			at += Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * _shake * 0.3
		camera.position = at
		camera.look_at(focus)


# ====================================================================== combat
# STAND-IN until COMBAT lands
class Combat:
	var root := Node3D.new()
	var world
	var hero
	var cam
	var ev: Dictionary
	var creatures: Array = []
	var paused := false
	var second_wind := false
	var _raid := 0.0
	var _swing := ""

	func _init(world_, hero_, cam_, ev_: Dictionary) -> void:
		world = world_
		hero = hero_
		cam = cam_
		ev = ev_
		root.name = "StandInCombat"

	## No hit-stop and no getting back up in the stand-in.
	func time_scale() -> float:
		return 1.0

	func downed() -> bool:
		return false

	func update(dt: float) -> void:
		if paused:
			return
		_raid = maxf(0.0, _raid - dt)
		if Controls.pressed("attack") and not hero.busy():
			var held: Dictionary = ev.held.call() if ev.has("held") else {}
			if held.get("usable", false):
				return
			var tool: String = held.get("tool", "none")
			_swing = "chop" if tool == "axe" else ("mine" if tool == "pick" else "attack_1")
			hero.play_action(_swing)

	## The stand-in hero says when a swing lands; MainGame passes that on here.
	func on_hero_event(name: String, phase: String) -> void:
		if phase != "hit" or not (name in ["chop", "mine", "attack_1"]):
			return
		var held: Dictionary = ev.held.call() if ev.has("held") else {}
		var tip: Vector3 = hero.tool_tip_world()
		var best = null
		var best_d := 2.2
		for n in world.nodes_near(tip.x, tip.z, 2.5):
			var d := Vector2(n.x - tip.x, n.z - tip.z).length() - float(n.r)
			if d < best_d and n.state == "full":
				best_d = d
				best = n
		if best != null:
			ev.on_node_hit.call(best.id, str(held.get("tool", "none")), int(held.get("power", 0)))

	func damage(_target, _amount: float, _from: Vector3, _kind := "blunt") -> void:
		pass

	func start_raid(strength: float) -> void:
		_raid = 60.0 + 30.0 * strength
		ev.toast.call("(Stand-in) A raid would be happening now.", "bad")

	func raid_active() -> bool:
		return _raid > 0.0
