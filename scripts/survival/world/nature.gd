# Draws what nodes.gd places: the trees, rocks, bushes and plants, and the scenery round
# them, chunk by chunk round the camera, one MultiMesh per model per chunk. Also shows
# what happens to a node: a felled tree falls (away from whoever felled it) and lies a
# while, then only its stump is left; a picked bush stands bare; a quarried rock is gone;
# and they all come back.
#
# Use as:  const NatureM = preload("res://scripts/survival/world/nature.gd")
#          var nature = NatureM.NatureView.new(nodes);  parent.add_child(nature.root)
#          nature.update(dt, camera_position)          # every frame
#          nature.changed(node, old_state, from)       # after a node's state was set
extends RefCounted

const NM = preload("res://scripts/gfx/nature_models.gd")
const NodesM = preload("res://scripts/survival/world/nodes.gd")

## Things are drawn in tiles of CPT x CPT chunks (TILE metres): small tiles cull and
## pick their level of detail better, big ones need fewer draw calls.
const CPT := 1
const TILE := 64.0 * CPT
const TILES := 32 / CPT
## Trees cast shadows only from tiles this close (the sun's shadows reach about 130 m).
const SHADOW_R := 150.0
## Small things are drawn only in tiles whose middle is this close.
const SMALL_R := 110.0
## Tiles further than this lose their leaf cards, needles and blades: a few pixels each by
## then, and millions of triangles all together. The solid crowns keep the shape.
const FAR_R := 150.0
const SMALL := ["plant_fiber", "herb", "mushroom", "sticks", "clay", "deco_flowers", "deco_fern", "deco_reeds", "bush_berry", "deco_bush"]
## Trees fall this far (radians) and lie there.
const LIE := 1.5
## How long a felled tree takes to sink away when only the stump is to be left.
const SINK_SECONDS := 1.6


class Drawn:
	var key := 0
	var holder: Node3D
	var mmis := {}          # model name -> MultiMeshInstance3D
	var small: Array = []   # the MMIs of small things (shown only up close)
	var shade := true       # its trees cast shadows (only close tiles do)
	var far := false        # drawn without leaf cards and blades (see FAR_R)


class NatureView:
	const G = preload("res://scripts/survival/world/nature.gd")

	var root := Node3D.new()
	var nodes
	var mat_solid := ShaderMaterial.new()
	var mat_blades := ShaderMaterial.new()
	var draw_r := 420.0
	## Chunks placed and drawn per frame at most (the rest wait their turn).
	var per_frame := 2
	var _meshes := {}
	## model name -> the same without its blades (null: nothing left to draw)
	var _far := {}
	var _drawn := {}
	## node id -> [MultiMesh, index, Transform3D] for nodes drawn in a MultiMesh
	var _slot := {}
	## node id -> Node3D drawn on its own (a stump, a bare bush, a tree lying felled)
	var _extra := {}
	## node id -> {pivot, angle, speed, axis, landed, sink}
	var _fall := {}
	var _cam := Vector3(INF, 0, INF)
	var _time := 0.0
	# Developer aid: with --nature-only=<prefix> only those models are drawn.
	var _only := ""
	## Chunks this close are all put up at once on the first frame (no bare meadow at the start).
	var _warm := 200.0

	func _init(nodes_) -> void:
		nodes = nodes_
		root.name = "Nature"
		mat_solid.shader = load("res://shaders/nature.gdshader")
		mat_blades.shader = load("res://shaders/nature_blades.gdshader")
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--nature-only="):
				_only = a.substr(14)
		apply_quality()

	func apply_quality() -> void:
		var q: String = Settings.values.quality
		draw_r = 460.0 if q == "high" else (340.0 if q == "medium" else 240.0)
		var d := 1.0 if q == "high" else (0.8 if q == "medium" else 0.5)
		for m in [mat_solid, mat_blades]:
			m.set_shader_parameter("detail", d)
		for k in _drawn:
			_shadows(_drawn[k])

	## The model, with the nature materials on its surfaces.
	func model(name: String) -> Mesh:
		var m = _meshes.get(name)
		if m == null:
			m = NM.mesh(name)
			for s in m.get_surface_count():
				var sn := ""
				if m is ArrayMesh:
					sn = (m as ArrayMesh).surface_get_name(s)
				m.surface_set_material(s, mat_blades if sn == "blades" else mat_solid)
			_meshes[name] = m
		return m

	## The model as seen from far away: only its solid surface, with that surface's coarser
	## copies (taken over as they are). Null when the model is all blades.
	func model_far(name: String) -> Mesh:
		if _far.has(name):
			return _far[name]
		var m: Mesh = model(name)
		var far: Mesh = m
		if m is ArrayMesh:
			var am := m as ArrayMesh
			var blades := false
			var solid := false
			for s in am.get_surface_count():
				if am.surface_get_name(s) == "blades":
					blades = true
				else:
					solid = true
			if blades:
				far = null
				if solid:
					var keep: Array = []
					for sd: Dictionary in am.get("_surfaces"):
						if str(sd.get("name", "")) != "blades":
							keep.append(sd)
					var fm := ArrayMesh.new()
					fm.set("_surfaces", keep)
					for s in fm.get_surface_count():
						fm.surface_set_material(s, mat_solid)
					far = fm
		_far[name] = far
		return far

	## Puts a tile's near or far look on.
	func _set_far(dr: Drawn, far: bool) -> void:
		dr.far = far
		for name: String in dr.mmis:
			var mmi: MultiMeshInstance3D = dr.mmis[name]
			var m: Mesh = model_far(name) if far else model(name)
			if m != null:
				mmi.multimesh.mesh = m
			if not (mmi in dr.small):
				mmi.visible = m != null

	## What a node looks like in the state it is in ("" = nothing).
	static func look_of(n: Dictionary) -> String:
		var kind: String = n.kind
		var full := "%s_%d" % [kind, int(n.v)]
		match str(n.state):
			"full":
				return full
			"stump", "felled":
				if NM.STUMP_OF.has(kind):
					return NM.STUMP_OF[kind]
				if kind == "bush_berry":
					return "bush_berry_bare_%d" % int(n.v)
				return ""
		return ""

	# ------------------------------------------------------------------ every frame

	func update(dt: float, cam: Vector3) -> void:
		_time += dt
		_cam = cam
		var tx := clampi(int(floor((cam.x + 1024.0) / G.TILE)), 0, G.TILES - 1)
		var tz := clampi(int(floor((cam.z + 1024.0) / G.TILE)), 0, G.TILES - 1)
		var reach := int(ceil(draw_r / G.TILE)) + 1
		# Put up the nearest missing tiles first. Their chunks are placed one a frame
		# (all at once on the first frame, close round the camera).
		var want: Array = []
		for ti in range(maxi(0, tx - reach), mini(G.TILES - 1, tx + reach) + 1):
			for tj in range(maxi(0, tz - reach), mini(G.TILES - 1, tz + reach) + 1):
				var d := _dist(ti, tj, cam)
				if d < draw_r and not _drawn.has(ti * G.TILES + tj):
					want.append([d, ti, tj])
		want.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var place := 1
		var drawn := 0
		for w: Array in want:
			var warm: bool = float(w[0]) < _warm
			var ready := true
			for k in G.CPT * G.CPT:
				var ci: int = int(w[1]) * G.CPT + k % G.CPT
				var cj: int = int(w[2]) * G.CPT + k / G.CPT
				if not nodes.chunks.has(NodesM.Nodes.key_of(ci, cj)):
					if warm or place > 0:
						nodes.chunk(ci, cj)
						place -= 1
					else:
						ready = false
			if ready and (warm or drawn < per_frame):
				_draw_tile(int(w[1]), int(w[2]))
				drawn += 1
			if not warm and place <= 0 and drawn >= per_frame:
				break
		_warm = 0.0
		# Take down far ones, show and hide the small things.
		for k: int in _drawn.keys():
			var dr: Drawn = _drawn[k]
			var d := _dist(k / G.TILES, k % G.TILES, cam)
			if d > draw_r + G.TILE:
				_undraw(dr)
				continue
			var show_small := d < SMALL_R
			for sm: MultiMeshInstance3D in dr.small:
				sm.visible = show_small
			var shade := d < G.SHADOW_R
			if shade != dr.shade:
				dr.shade = shade
				_shadows(dr)
			if dr.far and d < G.FAR_R - 8.0:
				_set_far(dr, false)
			elif not dr.far and d > G.FAR_R + 8.0:
				_set_far(dr, true)
		_animate(dt)

	## How far the middle of a tile is from the camera.
	static func _dist(ti: int, tj: int, cam: Vector3) -> float:
		var cx := -1024.0 + (ti + 0.5) * G.TILE
		var cz := -1024.0 + (tj + 0.5) * G.TILE
		return Vector2(cx - cam.x, cz - cam.z).length()

	static func _tile_of(id: int) -> int:
		var k := int((id - 1) / 4096)
		return ((k / 32) / G.CPT) * G.TILES + ((k % 32) / G.CPT)

	# ------------------------------------------------------------------ tiles

	## A tile is CPT x CPT chunks drawn together: one MultiMesh per model per tile.
	func _draw_tile(ti: int, tj: int) -> void:
		var dr := Drawn.new()
		dr.key = ti * G.TILES + tj
		dr.holder = Node3D.new()
		dr.holder.name = "Tile_%d_%d" % [ti, tj]
		var cx := -1024.0 + (ti + 0.5) * G.TILE
		var cz := -1024.0 + (tj + 0.5) * G.TILE
		dr.holder.position = Vector3(cx, 0, cz)
		root.add_child(dr.holder)
		_drawn[dr.key] = dr
		# Group by model: [transform, custom, node id or -1].
		var groups := {}
		for k in G.CPT * G.CPT:
			var c = nodes.chunk(ti * G.CPT + k % G.CPT, tj * G.CPT + k / G.CPT)
			for n: Dictionary in c.nodes:
				if str(n.state) != "full":
					_make_extra(n)
					continue
				var name := "%s_%d" % [n.kind, int(n.v)]
				if not groups.has(name):
					groups[name] = []
				groups[name].append([_xf(n.x - cx, n.y, n.z - cz, n.yaw, n.s), _custom(n.id, str(n.kind)), int(n.id)])
			for d: Array in c.deco:
				var name := "%s_%d" % [d[0], int(d[6])]
				if not groups.has(name):
					groups[name] = []
				groups[name].append([_xf(float(d[1]) - cx, float(d[2]), float(d[3]) - cz, float(d[4]), float(d[5])), _custom(hash([d[1], d[3]]), str(d[0])), -1])
		for name: String in groups:
			if _only != "" and not name.begins_with(_only):
				continue
			var list: Array = groups[name]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = model(name)
			mm.instance_count = list.size()
			for i in list.size():
				var e: Array = list[i]
				mm.set_instance_transform(i, e[0])
				mm.set_instance_custom_data(i, e[1])
				if int(e[2]) > 0:
					_slot[int(e[2])] = [mm, i, e[0]]
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.name = name
			var base := name.substr(0, name.rfind("_"))
			if base in G.SMALL:
				dr.small.append(mmi)
				mmi.visible = _dist(ti, tj, _cam) < G.SMALL_R
			dr.mmis[name] = mmi
			dr.holder.add_child(mmi)
		dr.shade = _dist(ti, tj, _cam) < G.SHADOW_R
		_shadows(dr)
		if _dist(ti, tj, _cam) > G.FAR_R:
			_set_far(dr, true)

	func _shadows(dr: Drawn) -> void:
		var on: bool = Settings.values.get("shadows", true) and Settings.values.quality != "low" and dr.shade
		for name: String in dr.mmis:
			var mmi: MultiMeshInstance3D = dr.mmis[name]
			var small: bool = mmi in dr.small
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on and not small else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	func _undraw(dr: Drawn) -> void:
		var ti := dr.key / G.TILES
		var tj := dr.key % G.TILES
		for k in G.CPT * G.CPT:
			var c = nodes.chunk(ti * G.CPT + k % G.CPT, tj * G.CPT + k / G.CPT)
			for n: Dictionary in c.nodes:
				_slot.erase(int(n.id))
				_drop_extra(int(n.id))
		dr.holder.queue_free()
		_drawn.erase(dr.key)

	static func _xf(x: float, y: float, z: float, yaw: float, s: float) -> Transform3D:
		return Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), Vector3(x, y - 0.04, z))

	## A tint for one plant (no two quite alike) and its wind phase.
	static func _custom(seed_: int, kind: String) -> Color:
		var h := hash(seed_)
		var a := float(h & 255) / 255.0
		var b := float((h >> 8) & 255) / 255.0
		var c := float((h >> 16) & 255) / 255.0
		var spread := 0.1 if kind.begins_with("tree") or kind.begins_with("bush") or kind == "fruit_tree" else 0.06
		var warm := (a - 0.5) * spread
		return Color(1.0 + warm + (b - 0.5) * 0.04, 1.0 + (b - 0.5) * spread * 0.5, 1.0 - warm * 0.8, 0.02 + c * 0.97)

	# ------------------------------------------------------------------ changes

	## A node's state was set to n.state (it was `old`). `from`: where the one who did it
	## stands (a tree falls away from them).
	func changed(n: Dictionary, old: String, from: Vector3) -> void:
		var id := int(n.id)
		if not _drawn.has(_tile_of(id)):
			return
		var state := str(n.state)
		# The MultiMesh copy shows only while full.
		if _slot.has(id):
			var s: Array = _slot[id]
			var mm: MultiMesh = s[0]
			if state == "full":
				mm.set_instance_transform(s[1], s[2])
			else:
				mm.set_instance_transform(s[1], Transform3D(Basis.from_scale(Vector3(0.001, 0.001, 0.001)), Vector3(0, -500, 0)))
		if state == "felled" and old == "full" and str(n.kind) in NodesM.TREES:
			_drop_extra(id)
			_make_extra(n)
			_start_fall(n, from)
			return
		if state == "stump" and _fall.has(id):
			# The trunk sinks away; the stump stays.
			_fall[id].sink = 0.001
			return
		_drop_extra(id)
		if state != "full" or not _slot.has(id):
			_make_extra(n)

	func _make_extra(n: Dictionary) -> void:
		var look := look_of(n)
		if look == "":
			return
		var mi := MeshInstance3D.new()
		mi.mesh = model(look)
		mi.transform = _xf(n.x, n.y, n.z, n.yaw, n.s)
		root.add_child(mi)
		_extra[int(n.id)] = mi

	func _drop_extra(id: int) -> void:
		var e = _extra.get(id)
		if e != null:
			(e as Node3D).queue_free()
			_extra.erase(id)
		var f = _fall.get(id)
		if f != null:
			(f.pivot as Node3D).queue_free()
			_fall.erase(id)

	func _start_fall(n: Dictionary, from: Vector3) -> void:
		var away := Vector3(n.x - from.x, 0, n.z - from.z)
		if away.length() < 0.1:
			away = Vector3(sin(float(n.yaw)), 0, cos(float(n.yaw)))
		away = away.normalized().rotated(Vector3.UP, randf_range(-0.35, 0.35))
		var pivot := Node3D.new()
		pivot.position = Vector3(n.x, float(n.y) + 0.35 * float(n.s), n.z)
		root.add_child(pivot)
		var tree := MeshInstance3D.new()
		tree.mesh = model("%s_%d" % [n.kind, int(n.v)])
		tree.transform = Transform3D(Basis(Vector3.UP, float(n.yaw)).scaled(Vector3(n.s, n.s, n.s)), Vector3(0, -0.35 * float(n.s), 0))
		pivot.add_child(tree)
		# Tipping over: a turn about the line at right angles to the way it falls.
		var axis := Vector3.UP.cross(away).normalized()
		_fall[int(n.id)] = {"pivot": pivot, "angle": 0.02, "speed": 0.05, "axis": axis, "landed": false, "sink": 0.0, "big": float(n.s) * (3.0 if n.kind == "tree_giant" else 1.0)}
		Audio.crack()
		Audio.creak()

	func _animate(dt: float) -> void:
		for id: int in _fall.keys():
			var f: Dictionary = _fall[id]
			var pivot: Node3D = f.pivot
			if float(f.sink) > 0.0:
				f.sink = float(f.sink) + dt / G.SINK_SECONDS
				var s := clampf(1.0 - float(f.sink), 0.0, 1.0)
				pivot.scale = Vector3(1, 1, 1) * lerpf(0.6, 1.0, s)
				pivot.position.y -= dt * 0.8
				if f.sink >= 1.0:
					pivot.queue_free()
					_fall.erase(id)
				continue
			if not f.landed:
				# Slow to start, then faster and faster, like the real thing.
				f.speed = float(f.speed) + (0.25 + 2.6 * sin(float(f.angle))) * dt / sqrt(maxf(float(f.big), 0.5))
				f.angle = float(f.angle) + float(f.speed) * dt
				if f.angle >= G.LIE:
					f.angle = G.LIE
					if float(f.speed) > 0.4:
						# One bounce off the ground.
						f.speed = -float(f.speed) * 0.18
						Audio.thud(clampf(float(f.big), 0.8, 2.5))
						Audio.rustle()
					else:
						f.landed = true
						f.speed = 0.0
			pivot.basis = Basis(f.axis, float(f.angle))
