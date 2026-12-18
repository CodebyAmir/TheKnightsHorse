# The grass round the player. One MultiMesh of grass clumps whose places are worked out on
# the graphics card (shaders/grass_field.gdshader): this script only makes the clump, hands
# the shader the land's maps, and every frame tells it where the camera is, who is walking
# through the grass, and which buildings it must keep out of.
#
# Use as:  const GrassM = preload("res://scripts/survival/world/grass.gd")
#          var grass = GrassM.GrassView.new(land, terrain_material);  parent.add_child(grass.root)
#          grass.update(camera, [player_position, horse_position], colliders)   (every frame)

extends RefCounted

const LandM = preload("res://scripts/survival/world/land.gd")
const BLADES := 7
const MAX_CLEARS := 32


class GrassView:
	var root := Node3D.new()
	var material := ShaderMaterial.new()
	var mmi := MultiMeshInstance3D.new()
	var radius := 32.0
	var grid := 100
	var _clear_at := Vector2(INF, INF)
	var _clear_t := 0.0

	func _init(land, terrain_mat: ShaderMaterial) -> void:
		root.name = "Grass"
		material.shader = load("res://shaders/grass_field.gdshader")
		for k in ["height_map", "ground_map", "tint_map", "noise_tex"]:
			material.set_shader_parameter(k, terrain_mat.get_shader_parameter(k))
		# Water levels, to keep the grass out of rivers and the lake.
		var wimg := Image.create_from_data(LandM.N, LandM.N, false, Image.FORMAT_RF, land.water.to_byte_array())
		material.set_shader_parameter("water_map", ImageTexture.create_from_image(wimg))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = clump()
		mmi.multimesh = mm
		mmi.material_override = material
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The clumps are placed by the shader: never cull the lot.
		mmi.custom_aabb = AABB(Vector3(-2100, -100, -2100), Vector3(4200, 600, 4200))
		root.add_child(mmi)
		apply_quality()

	func apply_quality() -> void:
		var q: String = Settings.values.quality
		# Grid squares across, and how far the grass reaches.
		if q == "high":
			grid = 110
			radius = 34.0
		elif q == "medium":
			grid = 80
			radius = 26.0
		else:
			grid = 52
			radius = 17.0
		var mm := mmi.multimesh
		mm.instance_count = grid * grid
		# Every clump starts where the mesh is; the shader moves it.
		var buf := PackedFloat32Array()
		buf.resize(grid * grid * 12)
		buf.fill(0.0)
		for i in grid * grid:
			buf[i * 12] = 1.0
			buf[i * 12 + 5] = 1.0
			buf[i * 12 + 10] = 1.0
		mm.buffer = buf
		material.set_shader_parameter("grid", grid)
		material.set_shader_parameter("cell", radius * 2.0 / float(grid))
		material.set_shader_parameter("radius", radius)

	## Every frame. `walkers` are the places of those who push the grass aside (up to 4).
	func update(dt: float, cam: Camera3D, walkers: Array, colliders) -> void:
		if cam == null:
			return
		var cp := cam.global_position
		var fwd := -cam.global_transform.basis.z
		var flat := Vector2(fwd.x, fwd.z)
		if flat.length() > 0.01:
			flat = flat.normalized()
		var c := Vector2(cp.x, cp.z) + flat * radius * 0.4
		material.set_shader_parameter("view_pos", cp)
		material.set_shader_parameter("centre", c)
		var push := PackedVector4Array()
		for i in 4:
			if i < walkers.size():
				var w: Vector3 = walkers[i]
				push.append(Vector4(w.x, w.y, w.z, 1.1 if i == 0 else 1.8))
			else:
				push.append(Vector4(0, 0, 0, 0))
		material.set_shader_parameter("push", push)
		_clear_t -= dt
		if colliders != null and (_clear_t <= 0.0 or _clear_at.distance_to(c) > 8.0):
			_clear_t = 1.0
			_clear_at = c
			_clears(colliders, c)

	## Buildings near by: the grass keeps out of their floors.
	func _clears(colliders, c: Vector2) -> void:
		var segs := PackedVector4Array()
		var rs := PackedFloat32Array()
		for id in colliders.ids_near(c.x, c.y, radius * 1.5):
			var it: Dictionary = colliders.items[id]
			if not (it.tag == "structure" or it.tag == "gate"):
				continue
			segs.append(Vector4(it.x, it.z, it.bx, it.bz))
			rs.append(float(it.r) / 0.85 + 0.1)
			if segs.size() >= MAX_CLEARS:
				break
		var n := segs.size()
		while segs.size() < MAX_CLEARS:
			segs.append(Vector4.ZERO)
			rs.append(0.0)
		material.set_shader_parameter("clears", segs)
		material.set_shader_parameter("clear_r", rs)
		material.set_shader_parameter("clear_n", n)

	## One clump: blades round a middle, leaning out, curving over as they rise.
	## Unit height; UV.x runs 0 at the root to 1 at the tip.
	static func clump() -> ArrayMesh:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var v := PackedVector3Array()
		var nrm := PackedVector3Array()
		var uv := PackedVector2Array()
		var idx := PackedInt32Array()
		var rows := [0.0, 0.38, 0.72, 1.0]
		var widths := [1.0, 0.82, 0.48, 0.0]
		for b in BLADES:
			var ang := float(b) / BLADES * TAU + rng.randf_range(-0.35, 0.35)
			var out := Vector3(cos(ang), 0.0, sin(ang))
			var side := Vector3(-out.z, 0.0, out.x)
			var r0 := rng.randf_range(0.02, 0.13)
			var hb := rng.randf_range(0.65, 1.0)
			var lean := rng.randf_range(0.12, 0.34)
			var w := rng.randf_range(0.035, 0.055)
			# Turn the blade a little off square so the clump is not a neat star.
			side = side.rotated(Vector3.UP, rng.randf_range(-0.5, 0.5))
			var start := v.size()
			for ri in rows.size():
				var t: float = rows[ri]
				var c := out * (r0 + lean * pow(t, 1.6)) + Vector3(0.0, hb * t * (1.0 - 0.18 * t * t), 0.0)
				var face := side.cross(Vector3(out.x * lean, hb, out.z * lean).normalized()).normalized()
				if widths[ri] > 0.0:
					var hw: float = w * widths[ri]
					v.append(c - side * hw)
					v.append(c + side * hw)
					nrm.append(face)
					nrm.append(face)
					uv.append(Vector2(t * hb, 0.0))
					uv.append(Vector2(t * hb, 0.0))
				else:
					v.append(c)
					nrm.append(face)
					uv.append(Vector2(t * hb, 0.0))
			# Two quads and the tip.
			for q in 2:
				var a := start + q * 2
				idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])
			idx.append_array([start + 4, start + 6, start + 5])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh
