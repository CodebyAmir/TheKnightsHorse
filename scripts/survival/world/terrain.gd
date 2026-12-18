# Draws the ground of the open world. The whole land is a height map on the GPU
# (land.gd makes it); what is drawn is a few hundred flat square patches round the camera,
# small and fine near it, big and coarse far away, all from one MultiMesh, and
# shaders/terrain_ground.gdshader lifts them to the height map and paints them.
# Nothing is built per chunk on the CPU: moving only re-picks the patches (a quadtree walk,
# about a tenth of a millisecond, when the camera has moved a couple of metres).
#
# How patches are picked (CDLOD, "Continuous Distance-Dependent Level of Detail"):
#   level 0 patches are 32 m across with a cell every 2 m; each level up doubles both.
#   Level L is used out to RANGE0 * 2^L metres from the camera; a patch that reaches the
#   edge of its range slides its odd corners onto the even ones (in the shader), so by the
#   edge it has exactly the shape of the coarser patch next to it: no cracks, no popping.
#
# Use as:  const TerrainM = preload("res://scripts/survival/world/terrain.gd")
#          var terrain = TerrainM.TerrainView.new(land);  parent.add_child(terrain.root)
#          terrain.update(camera_position)            # every frame
extends RefCounted

const WaterM = preload("res://scripts/gfx/water.gd")

## Cells along one side of a patch.
const P := 16
## Size of the biggest patch (covers the world and a margin round it for the horizon).
const ROOT := 4096.0
const ROOT_LEVEL := 7
## Patches in the MultiMeshes (more than are ever needed).
const CAP := 640


class TerrainView:
	var root := Node3D.new()
	var material := ShaderMaterial.new()
	var _full := MultiMeshInstance3D.new()
	var _half := MultiMeshInstance3D.new()
	var _ranges := PackedFloat32Array()
	var _pick_full := PackedFloat32Array()
	var _pick_half := PackedFloat32Array()
	var _n_full := 0
	var _n_half := 0
	var _picked_at := Vector3(INF, 0.0, INF)
	## Distance out to which level 0 is used (the rest double from there).
	var range0 := 80.0
	## How many patches are drawn right now.
	var patches := 0

	func _init(land) -> void:
		root.name = "Terrain"
		material.shader = load("res://shaders/terrain_ground.gdshader")
		material.set_shader_parameter("height_map", ImageTexture.create_from_image(land.height_image()))
		material.set_shader_parameter("ground_map", ImageTexture.create_from_image(land.ground_image()))
		material.set_shader_parameter("tint_map", ImageTexture.create_from_image(land.tint_image()))
		material.set_shader_parameter("noise_tex", WaterM.noise_texture())
		for pair in [[_full, P], [_half, P / 2]]:
			var mmi: MultiMeshInstance3D = pair[0]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = _grid(pair[1])
			mm.instance_count = CAP
			mm.visible_instance_count = 0
			mmi.multimesh = mm
			mmi.material_override = material
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			# The patches are placed in the shader's world space: never cull the lot.
			mmi.custom_aabb = AABB(Vector3(-2100, -50, -2100), Vector3(4200, 400, 4200))
			root.add_child(mmi)
		apply_quality()

	## A flat grid of n x n cells, one unit each, corner at the origin.
	static func _grid(n: int) -> ArrayMesh:
		var verts := PackedVector3Array()
		var index := PackedInt32Array()
		for j in n + 1:
			for i in n + 1:
				verts.append(Vector3(i, 0, j))
		for j in n:
			for i in n:
				var a := j * (n + 1) + i
				var b := a + 1
				var c := a + n + 1
				var d := c + 1
				# Alternate the diagonal so the facets do not all lean one way.
				if (i + j) % 2 == 0:
					index.append_array([a, b, c, b, d, c])
				else:
					index.append_array([a, d, c, a, b, d])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_INDEX] = index
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		am.custom_aabb = AABB(Vector3(0, -50, 0), Vector3(n, 400, n))
		return am

	func apply_quality() -> void:
		var q: String = Settings.values.quality
		range0 = 80.0 if q == "high" else (62.0 if q == "medium" else 46.0)
		material.set_shader_parameter("detail", 1.0 if q == "high" else (0.8 if q == "medium" else 0.45))
		_ranges.resize(ROOT_LEVEL + 1)
		for l in ROOT_LEVEL + 1:
			_ranges[l] = range0 * pow(2.0, l)
		_picked_at = Vector3(INF, 0.0, INF)

	## Every frame: where the camera is.
	func update(cam: Vector3) -> void:
		material.set_shader_parameter("view_pos", cam)
		var dx := cam.x - _picked_at.x
		var dz := cam.z - _picked_at.z
		if dx * dx + dz * dz < 4.0:
			return
		_picked_at = cam
		_n_full = 0
		_n_half = 0
		_pick_full.clear()
		_pick_half.clear()
		_node(-ROOT * 0.5, -ROOT * 0.5, ROOT, ROOT_LEVEL, cam.x, cam.z)
		var mf := _full.multimesh
		var mh := _half.multimesh
		mf.buffer = _fill(_pick_full)
		mh.buffer = _fill(_pick_half)
		mf.visible_instance_count = _n_full
		mh.visible_instance_count = _n_half
		patches = _n_full + _n_half

	static func _dist(x0: float, z0: float, size: float, cx: float, cz: float) -> float:
		var dx := maxf(maxf(x0 - cx, cx - (x0 + size)), 0.0)
		var dz := maxf(maxf(z0 - cz, cz - (z0 + size)), 0.0)
		return sqrt(dx * dx + dz * dz)

	## Picks the patches of one quadtree node. False if the node is too far away for its
	## level (its parent then covers its area).
	func _node(x0: float, z0: float, size: float, level: int, cx: float, cz: float) -> bool:
		var d := _dist(x0, z0, size, cx, cz)
		if level < ROOT_LEVEL and d > _ranges[level]:
			return false
		if level == 0 or d > _ranges[level - 1]:
			_emit(true, x0, z0, size / P, level)
			return true
		var h := size * 0.5
		for k in 4:
			var sx := x0 + h * (k & 1)
			var sz := z0 + h * (k >> 1)
			if not _node(sx, sz, h, level - 1, cx, cz):
				_emit(false, sx, sz, size / P, level)
		return true

	func _emit(full: bool, x0: float, z0: float, cell: float, level: int) -> void:
		if full:
			if _n_full < CAP:
				_pick_full.append_array([x0, z0, cell, level])
				_n_full += 1
		elif _n_half < CAP:
			_pick_half.append_array([x0, z0, cell, level])
			_n_half += 1

	## The picked patches into a MultiMesh buffer: per patch the basis rows and origin
	## (x scale = cell, y = 1, z scale = cell), then level and the sliding range.
	func _fill(pick: PackedFloat32Array) -> PackedFloat32Array:
		var buf := PackedFloat32Array()
		buf.resize(CAP * 16)
		buf.fill(0.0)
		var n := pick.size() / 4
		for i in n:
			var x0 := pick[i * 4]
			var z0 := pick[i * 4 + 1]
			var cell := pick[i * 4 + 2]
			var level := int(pick[i * 4 + 3])
			var r: float = _ranges[level]
			var o := i * 16
			buf[o] = cell
			buf[o + 3] = x0
			buf[o + 5] = 1.0
			buf[o + 10] = cell
			buf[o + 11] = z0
			buf[o + 12] = level
			buf[o + 13] = r * 0.68
			buf[o + 14] = r * 0.94 - 1.0
		return buf
