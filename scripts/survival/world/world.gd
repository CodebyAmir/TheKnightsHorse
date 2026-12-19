# The open world of the survival game, put together: the land and its regions (land.gd),
# the ground (terrain.gd), the rivers, lake and marsh pools (water.gd), day and night
# (sky.gd), what grows where (nodes.gd) and how it looks (nature.gd), and the solid
# things people bump into (colliders.gd). Everything the other parts of the game ask of
# the world goes through here.
#
# Use as:  const WorldM = preload("res://scripts/survival/world/world.gd")
#          var world = WorldM.World.new(seed);  parent.add_child(world.root)
#          world.update(dt, focus, camera)      # every frame
#
# Coordinates: metres, y up, the land runs from -1024 to +1024 on x and z, home at (0, 0).
extends RefCounted

const LandM = preload("res://scripts/survival/world/land.gd")
const TerrainM = preload("res://scripts/survival/world/terrain.gd")
const WaterViewM = preload("res://scripts/survival/world/water.gd")
const SkyM = preload("res://scripts/survival/world/sky.gd")
const CollM = preload("res://scripts/survival/world/colliders.gd")
const NodesM = preload("res://scripts/survival/world/nodes.gd")
const NatureM = preload("res://scripts/survival/world/nature.gd")
const GrassM = preload("res://scripts/survival/world/grass.gd")


class World:
	const G = preload("res://scripts/survival/world/world.gd")

	var root := Node3D.new()
	var structures_root := Node3D.new()
	var land
	## Compat with code written for the old world: anything with .height(x, z).
	var terrain
	var ground_view
	var water_view
	var sky
	var colliders
	var nodes
	var nature
	var grass
	## Others who push the grass aside besides the one in focus (Pudding): Vector3s.
	var walkers: Array = []
	var interactables: Array = []
	## The buildable homestead: {x, z, radius}.
	var home := {"x": 0.0, "z": 0.0, "radius": 60.0}
	var DAY_SECONDS := 1200.0
	var time_of_day := 8.0
	var day := 1
	var on_node_regrow: Callable
	## The map screen's image covers this many metres square.
	var map_size := 2048.0
	var _focus := Vector3.ZERO
	var _time := 0.0
	var _wind := 1.0
	var _wind_aim := 1.0
	var _wind_t := 0.0
	## With --perf after -- on the command line: what the frame costs, every few seconds.
	var _perf := "--perf" in OS.get_cmdline_user_args()
	var _perf_t := 0.0

	func _init(seed_: int) -> void:
		root.name = "World"
		land = LandM.Land.new()
		terrain = land
		colliders = CollM.Colliders.new()
		_edges()
		sky = SkyM.DaySky.new()
		root.add_child(sky.root)
		ground_view = TerrainM.TerrainView.new(land)
		root.add_child(ground_view.root)
		water_view = WaterViewM.WaterView.new(land)
		root.add_child(water_view.root)
		nodes = NodesM.Nodes.new(land, seed_, colliders)
		nature = NatureM.NatureView.new(nodes)
		root.add_child(nature.root)
		grass = GrassM.GrassView.new(land, ground_view.material)
		root.add_child(grass.root)
		structures_root.name = "Structures"
		root.add_child(structures_root)
		if "--perf-bare" in OS.get_cmdline_user_args():
			nature.root.visible = false
			grass.root.visible = false
		if "--no-grass" in OS.get_cmdline_user_args():
			grass.root.visible = false
		Settings.changed.connect(_on_settings)

	## The world's rim: nobody walks off the edge of the map.
	func _edges() -> void:
		var e: float = LandM.EDGE
		colliders.add_seg(-e, -e, e, -e, 1.0, 99.0, "edge")
		colliders.add_seg(e, -e, e, e, 1.0, 99.0, "edge")
		colliders.add_seg(e, e, -e, e, 1.0, 99.0, "edge")
		colliders.add_seg(-e, e, -e, -e, 1.0, 99.0, "edge")

	func _on_settings(_a = null, _b = null) -> void:
		ground_view.apply_quality()
		nature.apply_quality()
		grass.apply_quality()
		if water_view.has_method("apply_quality"):
			water_view.apply_quality()
		if sky.has_method("apply_settings"):
			sky.apply_settings()

	# ------------------------------------------------------------------ every frame

	func update(dt: float, focus: Vector3, cam: Camera3D) -> void:
		_time += dt
		_focus = focus
		var before := time_of_day
		time_of_day += dt * 24.0 / DAY_SECONDS
		if time_of_day >= 24.0:
			time_of_day -= 24.0
		if before < 6.0 and time_of_day >= 6.0:
			day += 1
		var cp: Vector3 = cam.global_position if cam != null else focus
		var w: PackedFloat32Array = land.region_weights(cp.x, cp.z)
		sky.update(dt, time_of_day, cam, Vector2(w[2], w[4]))
		ground_view.update(cp)
		water_view.update(_time, sky)
		nature.update(dt, cp)
		var pushers: Array = [focus]
		pushers.append_array(walkers)
		grass.update(dt, cam, pushers, colliders)
		# Wind: it gets up and dies down by itself, stronger on the hills.
		_wind_t -= dt
		if _wind_t <= 0.0:
			_wind_t = randf_range(8.0, 25.0)
			_wind_aim = randf_range(0.5, 1.4) + w[3] * 0.4
		_wind = lerpf(_wind, _wind_aim, 1.0 - exp(-dt * 0.25))
		var day_amt: float = clampf(sky.level, 0.0, 1.0)
		if _perf:
			_perf_t += dt
			if _perf_t > 3.0:
				_perf_t = 0.0
				print("perf: %d fps  %.1fk tris  %d draws  %d chunks  cam %s" % [Engine.get_frames_per_second(),
					Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0,
					Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), nature._drawn.size(), cp.round()])
		var sky_c: Color = sky.zenith.lerp(sky.horizon, 0.35)
		for m: ShaderMaterial in [nature.mat_solid, nature.mat_blades]:
			m.set_shader_parameter("wind", _wind)
			m.set_shader_parameter("daylight", day_amt)
			m.set_shader_parameter("sky_col", sky_c)
		grass.material.set_shader_parameter("wind", _wind)
		grass.material.set_shader_parameter("daylight", day_amt)
		grass.material.set_shader_parameter("sky_col", sky_c)
		# The ground's own bounce light follows the sky too (it was a fixed noon blue,
		# and glowed at night).
		# The characters' shaders read these two (declared in project.godot).
		var sl := sky_c.srgb_to_linear()
		RenderingServer.global_shader_parameter_set("world_sky", Vector3(sl.r, sl.g, sl.b))
		RenderingServer.global_shader_parameter_set("world_day", day_amt)
		var gm := ground_view.material as ShaderMaterial
		if gm != null:
			gm.set_shader_parameter("daylight", day_amt)
			gm.set_shader_parameter("sky_col", sky_c)

	# ------------------------------------------------------------------ the ground

	func height(x: float, z: float) -> float:
		return land.height(x, z)

	func ground_at(x: float, z: float, _y_hint := 0.0) -> float:
		return land.height(x, z)

	func normal(x: float, z: float) -> Vector3:
		return land.normal(x, z)

	func water_level(x: float, z: float) -> float:
		return land.water_level(x, z)

	func water_depth(x: float, z: float) -> float:
		return land.water_depth(x, z)

	func water_flow(x: float, z: float) -> Vector2:
		return land.water_flow(x, z)

	func surface_at(x: float, z: float, _y := 0.0) -> String:
		return land.surface(x, z)

	func on_bridge(_x: float, _z: float, _y: float) -> bool:
		return false

	func region_at(x: float, z: float) -> Dictionary:
		var i: int = land.region_index(x, z)
		var d := sqrt(x * x + z * z)
		var danger: float = float(LandM.REGION_DANGER[i]) + clampf((d - 250.0) / 2000.0, 0.0, 0.15)
		return {"id": LandM.REGION_IDS[i], "name": LandM.REGION_NAMES[i], "danger": danger}

	func can_build(x: float, z: float, r: float) -> bool:
		var hx: float = home.x
		var hz: float = home.z
		if Vector2(x - hx, z - hz).length() + r > float(home.radius):
			return false
		if land.water_depth(x, z) > 0.0 or land.normal(x, z).y < 0.9:
			return false
		for n: Dictionary in nodes.near(x, z, r):
			if str(n.state) == "full" and (n.kind in NodesM.TREES or str(n.kind).begins_with("rock_")):
				return false
		return true

	# ------------------------------------------------------------------ resource nodes

	func nodes_near(x: float, z: float, r: float) -> Array:
		return nodes.near(x, z, r)

	func node(id) -> Dictionary:
		return nodes.node(id)

	func set_node_state(id, state: String) -> void:
		var n: Dictionary = nodes.node(id)
		if n.is_empty():
			return
		var old := str(n.state)
		if old == state:
			return
		n.state = state
		# Solid while it stands; a stump can be stepped over; nothing once it is gone.
		var cid := int(n.get("col", -1))
		if cid >= 0:
			var c = colliders.get_item(cid)
			if state == "full":
				colliders.set_enabled(cid, true)
				if c is Dictionary:
					c.h = 99.0 if n.kind in NodesM.TREES else float(NodesM.BODY[n.kind][1])
			elif state == "stump" or state == "felled":
				colliders.set_enabled(cid, n.kind in NodesM.TREES)
				if c is Dictionary:
					c.h = 0.6
			else:
				colliders.set_enabled(cid, false)
		nature.changed(n, old, _focus)
		if state == "full" and on_node_regrow.is_valid():
			on_node_regrow.call(id)

	# ------------------------------------------------------------------ spawning

	## A dry spot in that region ("" = any) between min_d and max_d from `near`, or INF.
	func random_point(region_id: String, near: Vector3, min_d: float, max_d: float) -> Vector3:
		for i in 24:
			var a := randf() * TAU
			var d := randf_range(min_d, max_d)
			var x := near.x + cos(a) * d
			var z := near.z + sin(a) * d
			if absf(x) > LandM.EDGE - 20.0 or absf(z) > LandM.EDGE - 20.0:
				continue
			if land.water_depth(x, z) > 0.0 or land.normal(x, z).y < 0.75:
				continue
			if region_id != "" and region_at(x, z).id != region_id:
				continue
			if colliders.blocked(x, z, 0.8):
				continue
			return Vector3(x, land.height(x, z), z)
		return Vector3(INF, INF, INF)

	# ------------------------------------------------------------------ time of day

	func set_time(hours: float) -> void:
		time_of_day = fposmod(hours, 24.0)

	func is_night() -> bool:
		return time_of_day < 5.5 or time_of_day > 20.5

	func light_level() -> float:
		return clampf(sky.level, 0.0, 1.0)

	# ------------------------------------------------------------------ the map

	## The painted overview for the map screen: first row the +Z edge, first column +X.
	func map_image() -> Image:
		var img: Image = land.map_image(512).duplicate()
		img.flip_x()
		img.flip_y()
		return img
