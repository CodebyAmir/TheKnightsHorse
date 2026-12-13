# World test: builds the terrain and Chapter One, checks them against numbers dumped from
# the TypeScript original, runs the level's per-frame update, and (with a window) takes
# screenshots from a list of viewpoints.
#
#   headless:  godot --headless --path . --quit-after 2000 res://test/world_test.tscn -- --ephemeral
#   windowed:  godot --path . --windowed --resolution 1280x720 res://test/world_test.tscn -- --ephemeral --windowed --shot=D:/path/prefix
#
# Options (after --):
#   --ref=<file>     reference JSON written by the original (default: res://test/world_ref.json, skipped if missing)
#   --shot=<prefix>  save <prefix>_<view>.png for every viewpoint (needs a window)
#   --views=a,b,c    only these viewpoints
#   --quality=low|medium|high
extends Node3D

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const CollidersM = preload("res://scripts/world/colliders.gd")
const P = preload("res://scripts/world/props.gd")
const LevelM = preload("res://scripts/world/level1.gd")
const ParticlesM = preload("res://scripts/gfx/particles.gd")
const GfxM = preload("res://scripts/gfx/renderer.gd")

# Reference numbers recorded from the original prototype of the game.
const DEFAULT_REF := "res://test/world_ref.json"

var shot_prefix := ""
var ref_path := DEFAULT_REF
var only_views: Array = []
var checks := 0
var failed := 0
var terrain
var level
var particles
var gfx
var headless := false


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failed += 1
		print("  FAIL: ", what)


func near(a: float, b: float, tol: float, what: String) -> void:
	ok(absf(a - b) <= tol, "%s: got %.9f want %.9f" % [what, a, b])


func near_arr(a: Array, b: Array, tol: float, what: String) -> void:
	var good := a.size() == b.size()
	if good:
		for i in a.size():
			if absf(float(a[i]) - float(b[i])) > tol:
				good = false
	ok(good, "%s: got %s want %s" % [what, a, b])


func v3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	headless = DisplayServer.get_name() == "headless"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
		elif a.begins_with("--ref="):
			ref_path = a.substr(6)
		elif a.begins_with("--views="):
			only_views = Array(a.substr(8).split(","))
		elif a.begins_with("--quality="):
			Settings.values.quality = a.substr(10)

	var ref = null
	if FileAccess.file_exists(ref_path):
		ref = JSON.parse_string(FileAccess.get_file_as_string(ref_path))
	print("reference numbers: ", "loaded" if ref != null else "NOT FOUND (parity checks skipped)")

	if not headless:
		gfx = GfxM.Gfx.new(self)

	# ------------------------------------------------------------ build
	var t0 := Time.get_ticks_msec()
	terrain = TerrainM.Terrain.new()
	var t1 := Time.get_ticks_msec()
	particles = ParticlesM.Particles.new()
	add_child(particles.mesh)
	level = LevelM.Level.new(terrain, particles)
	var t2 := Time.get_ticks_msec()
	add_child(level.group)
	print("BUILD terrain %d ms, level %d ms, total %d ms" % [t1 - t0, t2 - t1, t2 - t0])
	print("colliders %d, interactables %d, checkpoints %d, children of level.group %d" % [level.colliders.items.size(), level.interactables.size(), level.checkpoints.size(), level.group.get_child_count()])

	_check_static()
	if ref != null:
		_check_terrain(ref)
		_check_level(ref)
	_run.call_deferred(ref)


# ---------------------------------------------------------------- checks that need no reference

func _check_static() -> void:
	print("-- fixed facts")
	near(TerrainM.river_z(0.0), 303.3658839392316, 1e-9, "river_z(0)")
	near(level.bridge_z, 303.3658839392316, 1e-9, "bridge_z")
	ok(TerrainM.WATER_LEVEL == 0.85 and TerrainM.FORD_X == 46.0, "WATER_LEVEL / FORD_X")
	ok(TerrainM.WINDMILL.x == 40.0 and TerrainM.WINDMILL.z == 150.0, "WINDMILL")
	ok(TerrainM.VILLAGE.x == 10.0 and TerrainM.VILLAGE.z == 505.0, "VILLAGE")
	ok(TerrainM.BOUNDS.min_x == -180.0 and TerrainM.BOUNDS.max_z == 580.0, "BOUNDS")
	ok(LevelM.GAP_HALF == 1.75, "GAP_HALF")
	ok(level.gate.collider.tag == "gate" and level.gate.collider.z == 22.0 and level.gate.collider.bz == 22.0, "gate collider at z=22")
	ok(level.finish.x == 10.0 and level.finish.z == 501.0 and level.finish.r == 6.0, "finish (10, 501)")
	ok(level.start.x == 0.0 and level.start.z == 2.0, "start")
	ok(terrain.surface(0, 2) == "dirt", "surface at the start is dirt, got " + terrain.surface(0, 2))
	ok(terrain.surface(0, 303) == "water", "surface under the bridge is water")
	ok(terrain.surface(10, 505) == "stone", "surface in the village is stone")
	ok(terrain.surface(60, 60) == "grass", "surface off the road is grass")
	ok(terrain.water_depth(0, 303) > 2.0, "deep under the bridge")
	ok(terrain.water_depth(46, TerrainM.river_z(46)) < 0.7, "shallow at the ford: %.3f" % terrain.water_depth(46, TerrainM.river_z(46)))
	ok(level.surface_at(0, level.bridge_z - 5.0, 2.1) == "wood", "wood on the bridge")
	ok(not level.on_bridge(0, level.bridge_z, 2.1), "no deck in the gap")
	ok(level.chickens.size() == 9 and level.bandits.size() == 3 and level.villagers.size() == 12, "npc counts")
	ok(level.scarecrow != null and level.farmer != null, "scarecrow and farmer")
	ok(level.windmill_blades.get_parent() == level.group, "windmill blades in the group")
	# Colliders
	var cw := CollidersM.CollisionWorld.new()
	var c1: Dictionary = cw.circle(0, 0, 1.0)
	var c2: Dictionary = cw.seg(-2, 3, 2, 3, 0.2, 1.0, "low")
	var pos := {"x": 0.5, "z": 0.0}
	var hit = cw.resolve(pos, 0.5)
	ok(hit != null and hit.collider == c1 and absf(pos.x - 1.5) < 1e-9 and hit.nx == 1.0, "circle push-out")
	pos = {"x": 0.0, "z": 2.9}
	hit = cw.resolve(pos, 0.5)
	ok(hit != null and hit.collider.tag == "low" and absf(pos.z - 2.3) < 1e-9 and hit.nz == -1.0, "segment push-out")
	pos = {"x": 0.0, "z": 2.9}
	ok(cw.resolve(pos, 0.5, 1.5) == null and pos.z == 2.9, "jumping over a low segment")
	c2.enabled = false
	ok(not cw.blocked(0.0, 3.0, 0.3), "disabled collider does not block")
	ok(cw.blocked(0.9, 0.0, 0.3) and not cw.blocked(5, 5, 0.3), "blocked()")
	# Sign
	var s := P.make_sign(["TEST", "two lines"], 1.5, 0.62)
	var labels := 0
	for ch in s.get_children():
		if ch is Label3D:
			labels += 1
	ok(labels == 2 and s.get_child_count() == 4, "make_sign: backing, face and one label per line")
	s.free()


func _check_terrain(ref: Dictionary) -> void:
	print("-- terrain against the original")
	ok(terrain.path.size() == int(ref.path_count), "path sample count %d want %d" % [terrain.path.size(), int(ref.path_count)])
	near(terrain.path_length, ref.path_length, 1e-9, "path_length")
	ok(terrain.nx == int(ref.nx) and terrain.nz == int(ref.nz), "grid size")
	for e in ref.river_z:
		near(TerrainM.river_z(e[0]), e[1], 1e-9, "river_z(%s)" % e[0])
		print("  river_z(%s) = %.9f (original %.9f)" % [e[0], TerrainM.river_z(e[0]), e[1]])
	# The reference holds every stride-th grid point, and the totals of the whole grids.
	var stride := int(ref.stride)
	var worst := [0.0, 0.0, 0.0]
	for i in ref.heights.size():
		worst[0] = maxf(worst[0], absf(ref.heights[i] - terrain._heights[i * stride]))
		worst[1] = maxf(worst[1], absf(ref.path_d[i] - terrain._path_d[i * stride]))
		worst[2] = maxf(worst[2], absf(ref.path_s[i] - terrain._path_s_grid[i * stride]))
	print("  grid (%d of %d points): worst difference heights %.9f, road distance %.9f, road progress %.9f" % [ref.heights.size(), terrain._heights.size(), worst[0], worst[1], worst[2]])
	ok(worst[0] < 1e-6 and worst[1] < 1e-6 and worst[2] < 1e-6, "grids equal the original's")
	var sums := [0.0, 0.0, 0.0]
	for i in terrain._heights.size():
		sums[0] += terrain._heights[i]
		sums[1] += terrain._path_d[i]
		sums[2] += terrain._path_s_grid[i]
	print("  grid totals: heights %.6f, road distance %.6f, road progress %.6f (original %.6f, %.6f, %.6f)" % [sums[0], sums[1], sums[2], ref.heights_sum, ref.path_d_sum, ref.path_s_sum])
	near_arr(sums, [ref.heights_sum, ref.path_d_sum, ref.path_s_sum], 1e-4, "totals of the whole grids")
	for p in ref.points:
		var x: float = p.x
		var z: float = p.z
		var tag := "(%s, %s)" % [x, z]
		near(terrain.height(x, z), p.h, 1e-6, "height" + tag)
		near(terrain.road_distance(x, z), p.rd, 1e-6, "road_distance" + tag)
		near(terrain.road_progress(x, z), p.rp, 1e-6, "road_progress" + tag)
		near(terrain.water_depth(x, z), p.wd, 1e-6, "water_depth" + tag)
		ok(terrain.surface(x, z) == p.surf, "surface%s got %s want %s" % [tag, terrain.surface(x, z), p.surf])
		var sl: Dictionary = terrain.slope(x, z, 0.7)
		near(sl.pitch, p.slope.pitch, 1e-6, "slope pitch" + tag)
		near(sl.roll, p.slope.roll, 1e-6, "slope roll" + tag)
		print("  %s height %.6f (original %.6f)  surface %s" % [tag, terrain.height(x, z), p.h, terrain.surface(x, z)])
	for r in ref.road_at:
		var got: Dictionary = terrain.road_at(r.s)
		near_arr([got.x, got.z, got.dx, got.dz, got.s], [r.x, r.z, r.dx, r.dz, r.s], 1e-9, "road_at(%s)" % r.s)
	var elev := []
	for s in [0.0, 100.0, 300.0, 420.0]:
		elev.append(terrain.road_elevation(s))
	near_arr(elev, ref.road_elev, 1e-9, "road_elevation")

	# Mesh data can only be read back with a real renderer.
	var arrays: Array = terrain.mesh.mesh.surface_get_arrays(0) if not headless else []
	if arrays.size() > 0 and arrays[Mesh.ARRAY_VERTEX].size() > 0:
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		ok(verts.size() == (terrain.nx - 1) * (terrain.nz - 1) * 6, "terrain mesh vertex count")
		var worst_c := 0.0
		var worst_h := 0.0
		var down := 0
		var rc: Array = ref.terrain_col
		var rh: Array = ref.heights
		for i in verts.size():
			var v := verts[i]
			var gi := int(round((v.z + 80.0) / 2.0)) * int(terrain.nx) + int(round((v.x + 180.0) / 2.0))
			if gi % stride != 0:
				continue
			gi = int(gi / float(stride))
			var c := cols[i]
			var rr: float = rc[gi * 3]
			var rg: float = rc[gi * 3 + 1]
			var rb: float = rc[gi * 3 + 2]
			var rhh: float = rh[gi]
			worst_c = maxf(worst_c, maxf(absf(c.r - rr), maxf(absf(c.g - rg), absf(c.b - rb))))
			worst_h = maxf(worst_h, absf(v.y - rhh))
			if normals[i].y <= 0.0:
				down += 1
		print("  terrain mesh: %d vertices, worst colour difference %.6f (sRGB 0..1, at every %dth grid point), worst height difference %.9f, normals pointing down %d" % [verts.size(), worst_c, stride, worst_h, down])
		ok(worst_c < 0.004, "terrain colours equal the original's")
		ok(worst_h < 1e-5 and down == 0, "terrain mesh heights and normals")
		ok(terrain.water.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() == int(ref.water_verts), "water vertex count")
	else:
		print("  (no renderer: terrain mesh colours not read back)")


func _check_level(ref: Dictionary) -> void:
	print("-- level against the original")
	# Colliders: every one, in order.
	var items: Array = level.colliders.items
	ok(items.size() == ref.colliders.size(), "collider count %d want %d" % [items.size(), ref.colliders.size()])
	var bad := 0
	var worst := 0.0
	for i in mini(items.size(), ref.colliders.size()):
		var c: Dictionary = items[i]
		var r: Array = ref.colliders[i]
		var d := maxf(maxf(absf(c.x - r[1]), absf(c.z - r[2])), maxf(maxf(absf(c.bx - r[3]), absf(c.bz - r[4])), maxf(absf(c.r - r[5]), absf(c.h - r[6]))))
		worst = maxf(worst, d)
		if c.kind != r[0] or c.tag != r[7] or d > 1e-6:
			bad += 1
			if bad < 4:
				print("  collider %d differs: %s want %s" % [i, c, r])
	print("  colliders: %d compared, %d differ, worst number difference %.9f" % [items.size(), bad, worst])
	ok(bad == 0, "colliders equal the original's")

	ok(level.interactables.size() == ref.interactables.size(), "interactable count")
	for i in mini(level.interactables.size(), ref.interactables.size()):
		var it: Dictionary = level.interactables[i]
		var r: Array = ref.interactables[i]
		ok(it.kind == r[0] and it.label == r[5], "interactable %d kind/label" % i)
		near_arr([it.x, it.y, it.z, it.r], [r[1], r[2], r[3], r[4]], 1e-6, "interactable %d" % i)
	ok(level.checkpoints.size() == ref.checkpoints.size(), "checkpoint count")
	for i in mini(level.checkpoints.size(), ref.checkpoints.size()):
		var c: Dictionary = level.checkpoints[i]
		var r: Array = ref.checkpoints[i]
		ok(c.name == r[3], "checkpoint %d name" % i)
		near_arr([c.x, c.z, c.yaw], [r[0], r[1], r[2]], 1e-6, "checkpoint %d" % i)
		print("  checkpoint %d '%s' at (%.3f, %.3f) yaw %.4f" % [i, c.name, c.x, c.z, c.yaw])
	near(level.bridge_z, ref.bridge_z, 1e-9, "bridge_z")
	near_arr([level.deep_pool.x, level.deep_pool.z], [ref.deep_pool.x, ref.deep_pool.z], 1e-9, "deep_pool")
	for i in ref.chickens.size():
		near_arr(v3(level.chickens[i].root.position), ref.chickens[i], 1e-4, "chicken %d position" % i)
	for i in ref.villagers.size():
		var root: Node3D = level.villagers[i].root
		near_arr([root.position.x, root.position.y, root.position.z, root.rotation.y], ref.villagers[i], 1e-4, "villager %d position" % i)
	for i in ref.bandits.size():
		near_arr(v3(level.bandits[i].root.position), ref.bandits[i], 1e-4, "bandit %d position" % i)

	# Everything in the level's group, in the order it was added.
	var kids: Array = level.group.get_children()
	ok(kids.size() == ref.children.size(), "children of the group: %d want %d" % [kids.size(), ref.children.size()])
	var inst_total := 0
	var inst_checked := 0
	var geo_checked := 0
	var tint_checked := 0
	for i in mini(kids.size(), ref.children.size()):
		var k: Node3D = kids[i]
		var r: Dictionary = ref.children[i]
		var tag := "child %d (%s / %s)" % [i, k.get_class(), r.type]
		near_arr(v3(k.position), r.pos, 2e-4, tag + " position")
		near_arr(v3(k.rotation), r.rot, 1e-5, tag + " rotation")
		near_arr(v3(k.scale), r.scale, 1e-5, tag + " scale")
		if r.has("inst"):
			var bands := k.get_children()
			ok(bands.size() == r.inst.size(), tag + " band count %d want %d" % [bands.size(), r.inst.size()])
			for b in mini(bands.size(), r.inst.size()):
				var mi: MultiMeshInstance3D = bands[b]
				var mm := mi.multimesh
				var rb: Dictionary = r.inst[b]
				inst_total += mm.instance_count
				ok(mm.instance_count == int(rb.n), "%s band %d instances %d want %d" % [tag, b, mm.instance_count, int(rb.n)])
				ok((mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) == rb.cast, "%s band %d shadow casting" % [tag, b])
				var shown := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
				ok(shown == int(rb.count), "%s band %d visible %d want %d" % [tag, b, shown, int(rb.count)])
				if not headless and mm.instance_count == int(rb.n):
					var sum := [0.0, 0.0, 0.0, 0.0]
					for n in mm.instance_count:
						var xf := mm.get_instance_transform(n)
						var sc := xf.basis.get_scale()
						sum[0] += xf.origin.x
						sum[1] += xf.origin.y
						sum[2] += xf.origin.z
						sum[3] += sc.x + sc.y + sc.z
					near_arr(sum, rb.sum, 0.01 + 1e-4 * mm.instance_count, "%s band %d sum of positions and sizes" % [tag, b])
					# First instance, whole matrix (three.js stores it column by column).
					var f := mm.get_instance_transform(0)
					var e: Array = rb.first
					near_arr([f.basis.x.x, f.basis.x.y, f.basis.x.z, f.basis.y.x, f.basis.y.y, f.basis.y.z, f.basis.z.x, f.basis.z.y, f.basis.z.z, f.origin.x, f.origin.y, f.origin.z],
						[e[0], e[1], e[2], e[4], e[5], e[6], e[8], e[9], e[10], e[12], e[13], e[14]], 2e-4, "%s band %d first instance" % [tag, b])
					inst_checked += 1
		elif r.has("geo") and i >= 2 and not headless:
			var mesh_node: MeshInstance3D = k if k is MeshInstance3D else k.get_child(0)
			var arr := mesh_node.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var lo := verts[0]
			var hi := verts[0]
			for v in verts:
				lo = lo.min(v)
				hi = hi.max(v)
			# (The little lamp balls are turned a quarter round compared with three.js's sphere: allow for it.)
			var tol := 0.02 if int(r.geo.verts) == 35 else 2e-3
			near_arr(v3(lo), r.geo.bmin, tol, tag + " bounding box min")
			near_arr(v3(hi), r.geo.bmax, tol, tag + " bounding box max")
			# Colours of the shapes that reach furthest each way (-x, +x, -y, +y, -z, +z):
			# they only agree if every shape before them was added in the same order,
			# because each shape takes the next random tint.
			if r.geo.has("ext") and r.geo.ext.size() == 6 and arr[Mesh.ARRAY_COLOR] != null:
				var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
				var best := [-INF, -INF, -INF, -INF, -INF, -INF]
				var at := [0, 0, 0, 0, 0, 0]
				for n in verts.size():
					var v := verts[n]
					var keys := [-v.x, v.x, -v.y, v.y, -v.z, v.z]
					for a in 6:
						if keys[a] > best[a] + 1e-5:
							best[a] = keys[a]
							at[a] = n
				for a in 6:
					var c := cols[at[a]]
					near_arr([c.r, c.g, c.b], r.geo.ext[a], 0.012, "%s colour at extreme %d" % [tag, a])
				tint_checked += 1
			geo_checked += 1
			if verts.size() != int(r.geo.verts):
				print("  note: %s has %d vertices, the original %d" % [tag, verts.size(), int(r.geo.verts)])
	print("  group: %d children compared; %d instances in bands; %d bands and %d baked meshes compared in detail, %d of them with their tints%s" % [kids.size(), inst_total, inst_checked, geo_checked, tint_checked, " (needs a renderer)" if headless else ""])

	for q in ref.queries:
		var tag := "(%s, %s, %s)" % [q.x, q.z, q.y]
		ok(level.on_bridge(q.x, q.z, q.y) == q.on, "on_bridge" + tag)
		near(level.ground_at(q.x, q.z, q.y), q.ground, 1e-6, "ground_at" + tag)
		ok(level.surface_at(q.x, q.z, q.y) == q.surf, "surface_at" + tag)
	for q in ref.resolve:
		var pos := {"x": q.x, "z": q.z}
		var hit = level.colliders.resolve(pos, q.r, q.above)
		var tag := "resolve(%s, %s, above %s)" % [q.x, q.z, q.above]
		near_arr([pos.x, pos.z], [q.px, q.pz], 1e-6, tag)
		ok((hit == null) == (q.hit == null), tag + " hit/no hit")
		if hit != null and q.hit != null:
			near_arr([hit.nx, hit.nz], [q.hit[0], q.hit[1]], 1e-6, tag + " normal")
			ok(hit.collider.tag == q.hit[2] and hit.collider.kind == q.hit[3], tag + " collider")
		ok(level.colliders.blocked(q.x, q.z, q.r) == q.blocked, "blocked(%s, %s)" % [q.x, q.z])


# ---------------------------------------------------------------- frames, changes, screenshots

func _run(ref) -> void:
	print("-- 300 frames of level.update")
	var time := 0.0
	var t0 := Time.get_ticks_usec()
	var gate_opened := false
	for i in 300:
		time += 1.0 / 60.0
		if i == 30:
			gate_opened = level.open_gate(1)
		level.update(1.0 / 60.0, time)
	print("  level.update: %.3f ms per frame" % ((Time.get_ticks_usec() - t0) / 300.0 / 1000.0))
	ok(gate_opened and level.gate.open and not level.gate.collider.enabled, "gate opened")
	ok(not level.open_gate(1), "gate does not open twice")
	if ref != null:
		var a: Dictionary = ref.after
		near(level.windmill_angle, a.windmill_angle, 1e-9, "windmill_angle")
		ok(level.blade_low() == a.blade_low, "blade_low")
		near(level.gate.swing, a.gate_swing, 1e-9, "gate swing")
		near(level.gate.vel, a.gate_vel, 1e-9, "gate vel")
		near_arr(v3(level.checkpoints[0].flag.position), a.flag0, 1e-3, "pennant 0 position")
		near_arr(v3(level._butterflies[0].obj.position), a.bfly0, 1e-3, "butterfly 0 position")
		near_arr(v3(level._butterflies[15].obj.position), a.bfly15, 1e-3, "butterfly 15 position")
		near_arr(v3(level._birds[0].obj.position), a.bird0, 1e-3, "bird 0 position")
		near_arr(v3(level._birds[8].obj.position), a.bird8, 1e-3, "bird 8 position")
		print("  after 300 frames: windmill angle %.6f, gate swing %.6f (original %.6f, %.6f)" % [level.windmill_angle, level.gate.swing, a.windmill_angle, a.gate_swing])
	near(level.gate.pivot.rotation.y, level.gate.swing, 1e-6, "gate pivot follows the swing")
	near(level.windmill_blades.rotation.z, -level.windmill_angle, 1e-6, "blades follow the angle")

	# Sweep the blades once round: low exactly 4 times.
	var lows := 0
	var saved: float = level.windmill_angle
	level.windmill_angle = 0.0
	var was: bool = level.blade_low()
	for i in 1000:
		level.windmill_angle = TAU * i / 1000.0
		var now: bool = level.blade_low()
		if now and not was:
			lows += 1
		was = now
	level.windmill_angle = saved
	ok(lows == 4, "a sail comes low 4 times a turn, got %d" % lows)

	# Collision cost: a horse-sized circle in the yard, in the forest, in the village, by the field.
	var spots := [[0.0, 10.0], [3.0, 380.0], [10.0, 495.0], [-20.0, 150.0]]
	t0 = Time.get_ticks_usec()
	for i in 400:
		var sp: Array = spots[i % 4]
		var pos := {"x": sp[0] + (i % 7) * 0.3, "z": sp[1] + (i % 5) * 0.4}
		level.colliders.resolve(pos, 0.55, 0.0)
	print("  colliders.resolve: %.1f microseconds per call (%d colliders)" % [(Time.get_ticks_usec() - t0) / 400.0, level.colliders.items.size()])
	t0 = Time.get_ticks_usec()
	var sum := 0.0
	for i in 20000:
		sum += terrain.height(i * 0.01, i * 0.02)
	print("  terrain.height: %.2f microseconds per call" % ((Time.get_ticks_usec() - t0) / 20000.0))

	print("-- changes during play")
	var r1: bool = level.reach_checkpoint(1)
	var r2: bool = level.reach_checkpoint(1)
	var r3: bool = level.reach_checkpoint(9)
	ok(r1 and not r2 and not r3, "reach_checkpoint: once, not twice, not out of range")
	var lamp_mat: StandardMaterial3D = level.checkpoints[1].lamp.material_override
	ok(lamp_mat.emission.is_equal_approx(B.col(0xffb84a)), "lamp lights up")
	ok(not level.checkpoints[0].lamp.material_override.emission.is_equal_approx(B.col(0xffb84a)), "other lamps stay dark")
	for i in 120:
		time += 1.0 / 60.0
		level.update(1.0 / 60.0, time)
	var f1: Node3D = level.checkpoints[1].flag
	near(f1.position.y - terrain.height(f1.position.x, f1.position.z), 3.2, 0.05, "pennant 1 ran up the pole")
	var b1: bool = level.break_barricade()
	var b2: bool = level.break_barricade()
	ok(b1 and not b2 and level.barricade.broken and not level.barricade.collider.enabled and not level.barricade.group.visible, "break_barricade")
	var pos2 := {"x": -4.2, "z": 397.6}
	ok(level.colliders.resolve(pos2, 0.55) == null, "the broken barricade lets you through")
	level.interactables[0].used = true
	level.reset(2)
	ok(level.gate.open and not level.barricade.broken and level.barricade.collider.enabled and level.barricade.group.visible and level.checkpoints[1].reached, "reset(2) keeps the gate and the shrines")
	ok(not level.interactables[0].used, "reset puts the food back")
	level.reset(0)
	ok(not level.gate.open and level.gate.collider.enabled and not level.checkpoints[1].reached and level.gate.swing == 0.0, "reset(0) shuts the gate and darkens the shrines")
	ok(lamp_mat.emission.is_equal_approx(B.col(0x000000)), "lamp dark again")

	# Quality setting: fewer grass tufts, no fire light on low.
	var grass_all := 0
	for m in level._grass.get_children():
		grass_all += m.multimesh.instance_count
	var before: String = Settings.values.quality
	for q in ["low", "medium", "high"]:
		Settings.set_value("quality", q)
		var shown := 0
		for m in level._grass.get_children():
			shown += m.multimesh.visible_instance_count
		print("  quality %s: %d of %d grass tufts, fire light %s" % [q, shown, grass_all, "on" if level._fire_light.visible else "off"])
		ok(level._fire_light.visible == (q != "low"), "fire light on " + q)
		if q == "high":
			ok(shown == grass_all, "all the grass on high")
		else:
			ok(shown < grass_all * (0.51 if q == "medium" else 0.16), "less grass on " + q)
	Settings.set_value("quality", before)

	if shot_prefix != "" and not headless:
		await _screenshots(time)

	print("WORLD TEST: %d checks, %d failed" % [checks, failed])
	get_tree().quit()


func _h(x: float, z: float) -> float:
	return terrain.height(x, z)


func _screenshots(time: float) -> void:
	var bz: float = level.bridge_z
	# name, camera position, what it looks at
	var views := [
		["start", Vector3(0, _h(0, 2) + 3.4, -5.5), Vector3(0, _h(0, 12) + 1.0, 12)],
		["stable", Vector3(-8.6, _h(-8.6, 3.2) + 2.3, 3.2), Vector3(-10.99, _h(-10, -5) + 2.0, -1.59)],
		["gate", Vector3(1.6, _h(0, 14) + 2.6, 14.5), Vector3(0, _h(0, 22) + 0.9, 23)],
		["sign", Vector3(3.6 - 0.75, _h(3.6, 33) + 1.9, 33 + 2.6), Vector3(3.6, _h(3.6, 33) + 1.85, 33)],
		["farm", Vector3(5, _h(5, 64) + 4.5, 64), Vector3(-10, _h(-10, 79) + 0.8, 79)],
		["windmill", Vector3(12, _h(12, 126) + 3.6, 124), Vector3(36, _h(40, 150) + 4.0, 147)],
		["wheat", Vector3(-4, _h(-4, 150) + 4.0, 150), Vector3(-24, _h(-24, 158) + 1.2, 159)],
		["bridge", Vector3(-6.5, _h(-6.5, 283) + 4.6, 282), Vector3(0.5, 1.8, bz - 2.0)],
		["river", Vector3(30, _h(30, 284) + 6.0, 284), Vector3(46, 1.0, 301)],
		["bandits", Vector3(-5.5, _h(-5.5, 371) + 3.6, 371), Vector3(-1.5, _h(-1.5, 390) + 1.0, 390)],
		["campfire", Vector3(1.5, _h(1.5, 381) + 2.2, 381), Vector3(5.5, _h(5.5, 386) + 0.4, 386)],
		["barricade", Vector3(-4, _h(-4, 388) + 2.6, 387.5), Vector3(-4.2, _h(-4.2, 398) + 1.0, 398)],
		["villagegate", Vector3(10, _h(10, 449) + 3.4, 449), Vector3(10, _h(10, 470) + 4.6, 470)],
		["finish", Vector3(10, _h(10, 484) + 4.2, 483), Vector3(10, _h(10, 505) + 1.6, 508)],
		["inn", Vector3(8, _h(8, 512) + 2.6, 514), Vector3(10, _h(10, 530) + 3.0, 527)],
		["villageback", Vector3(17, _h(17, 521) + 2.4, 521), Vector3(9, _h(9, 495) + 2.6, 495)],
	]
	var cam: Camera3D = gfx.camera
	for v in views:
		if not only_views.is_empty() and not (v[0] in only_views):
			continue
		cam.look_at_from_position(v[1], v[2])
		for k in 6:
			await get_tree().process_frame
			time += 1.0 / 60.0
			level.update(1.0 / 60.0, time)
			particles.update(1.0 / 60.0)
			gfx.update(1.0 / 60.0, time, v[2])
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path := "%s_%s.png" % [shot_prefix, v[0]]
		print("  shot %s %s err=%d  draw calls %d, primitives %d" % [path, img.get_size(), img.save_png(path),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
