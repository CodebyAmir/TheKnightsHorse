# The open world's water, drawn: a ribbon along every river and stream (its surface steps
# down with the river, its current painted by shaders/nature_water.gdshaderinc exactly as
# the old game's river was), and flat sheets over the lake and the marsh pools.
# Where water stands is land.gd's business; this only draws it.
#
# Use as:  const WaterViewM = preload("res://scripts/survival/world/water.gd")
#          var water = WaterViewM.WaterView.new(land);  parent.add_child(water.root)
#          water.update(time, sky)        # every frame
extends RefCounted

const WaterM = preload("res://scripts/gfx/water.gd")
const LandM = preload("res://scripts/survival/world/land.gd")

## Patterns move at this many UV.x units a second in mid-stream (the shader's FLOW_REF).
const FLOW_REF := 2.0
## Points per piece of ribbon (each piece is its own mesh, so the far ones can be culled).
const PIECE := 24
## Still water is laid in tiles of this many metres, grouped in blocks of BLOCK tiles.
const TILE := 32.0
const BLOCK := 4


class WaterView:
	var root := Node3D.new()
	var river_mat := ShaderMaterial.new()
	var still_mat := ShaderMaterial.new()
	var _land

	func _init(land) -> void:
		_land = land
		root.name = "Water"
		for m: ShaderMaterial in [river_mat, still_mat]:
			m.set_shader_parameter("noise_tex", WaterM.noise_texture())
			m.set_shader_parameter("time", 0.0)
		river_mat.set_shader_parameter("flow_scale", 1.0)
		still_mat.set_shader_parameter("flow_scale", 0.22)
		# A little murkier, greener water in the marsh and the lake.
		still_mat.set_shader_parameter("col_shallow", Color(0.34, 0.62, 0.5))
		still_mat.set_shader_parameter("col_mid", Color(0.13, 0.42, 0.42))
		still_mat.set_shader_parameter("col_deep", Color(0.05, 0.24, 0.33))
		apply_quality()
		_rivers()
		_still()

	func apply_quality() -> void:
		var v: Dictionary = Settings.values
		var q: String = v.quality
		var path := "res://shaders/nature_water_low.gdshader" if q == "low" else "res://shaders/nature_water.gdshader"
		for m: ShaderMaterial in [river_mat, still_mat]:
			if m.shader == null or m.shader.resource_path != path:
				m.shader = load(path)
			m.set_shader_parameter("quality", 2 if q == "high" else (1 if q == "medium" else 0))
			m.set_shader_parameter("motion", 0.4 if v.reduce_motion else 1.0)

	## Every frame: the clock, and the sky's colours and the sun for the reflections.
	func update(time: float, sky) -> void:
		for m: ShaderMaterial in [river_mat, still_mat]:
			m.set_shader_parameter("time", time)
			if sky != null:
				m.set_shader_parameter("sun_dir", sky.sun_dir if sky.sun_dir.y > -0.05 else sky.moon_dir)
				m.set_shader_parameter("sky_top", sky.zenith)
				m.set_shader_parameter("sky_horizon", sky.horizon)
				m.set_shader_parameter("sun_light", clampf(sky.sun_dir.y * 4.0, 0.0, 1.0) + 0.25 * clampf(sky.moon_dir.y * 4.0, 0.0, 1.0) * sky.night)

	# ------------------------------------------------------------------ rivers

	func _rivers() -> void:
		var rv = _land.rivers
		var n: int = rv.px.size()
		var lines := {}
		for i in n:
			var l: int = rv.line[i]
			if not lines.has(l):
				lines[l] = [i, i]
			lines[l][1] = i
		for l in lines:
			var lo: int = lines[l][0]
			var hi: int = lines[l][1]
			var spec: Dictionary = LandM.RIVERS[l]
			# Phi: metres along the river, stretched where it is slow and squeezed where it
			# is fast, so a pattern sliding steadily along phi moves at the water's speed.
			var phi := PackedFloat32Array()
			phi.resize(hi - lo + 1)
			var acc := 0.0
			for i in range(lo, hi + 1):
				if i > lo:
					var ds: float = rv.ps[i] - rv.ps[i - 1]
					acc += ds * FLOW_REF / _speed(i)
				phi[i - lo] = acc
			var start := lo
			while start < hi:
				var end := mini(start + PIECE, hi)
				root.add_child(_ribbon(start, end, lo, hi, phi, spec))
				start = end

	func _speed(i: int) -> float:
		return maxf(0.3, _land.r_speed[i] * (1.0 + _land.r_rapids[i] * 0.9) * lerpf(1.0, 0.5, _land.r_ford[i]))

	func _ribbon(a: int, b: int, lo: int, hi: int, phi: PackedFloat32Array, spec: Dictionary) -> MeshInstance3D:
		var rv = _land.rivers
		var across := 6
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var uv2s := PackedVector2Array()
		var cols := PackedColorArray()
		var index := PackedInt32Array()
		var total: float = rv.ps[hi]
		for i in range(a, b + 1):
			var j0 := maxi(i - 1, lo)
			var j1 := mini(i + 1, hi)
			var dir := Vector2(rv.px[j1] - rv.px[j0], rv.pz[j1] - rv.pz[j0]).normalized()
			var side := Vector2(dir.y, -dir.x)
			var hw: float = _land.r_w[i]
			var half := hw + 4.5
			var y: float = _land.r_level[i]
			var s: float = rv.ps[i]
			# The ends fade into whatever they meet: the lake, the marsh, a bigger river.
			var fade := 1.0
			if spec.into is int or (spec.into is String and spec.into in ["lake", "marsh"]):
				fade = 1.0 - LandM._ss(total - 22.0, total - 2.0, s)
			if spec.get("name", "") == "outflow":
				fade *= LandM._ss(2.0, 18.0, s)
			var mask := Color(_land.r_rapids[i], 1.0 - LandM._ss(0.3, 1.2, _speed(i)), _land.r_ford[i], fade)
			for k in across + 1:
				var off := lerpf(-half, half, float(k) / across)
				verts.append(Vector3(rv.px[i] + side.x * off, y, rv.pz[i] + side.y * off))
				normals.append(Vector3.UP)
				uvs.append(Vector2(phi[i - lo], off))
				uv2s.append(Vector2(_speed(i), hw))
				cols.append(mask)
		for i in b - a:
			for k in across:
				var p := i * (across + 1) + k
				var q := p + 1
				var r := p + across + 1
				var t := r + 1
				index.append_array([p, r, q, q, r, t])
		_fix_winding(verts, index)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = index
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = am
		mi.material_override = river_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 1.0
		return mi

	## Make every triangle face up (seen from above, Godot's front faces are clockwise).
	static func _fix_winding(verts: PackedVector3Array, index: PackedInt32Array) -> void:
		var i := 0
		while i < index.size():
			var pa := verts[index[i]]
			var pb := verts[index[i + 1]]
			var pc := verts[index[i + 2]]
			if (pb - pa).cross(pc - pa).y > 0.0:
				var t := index[i + 1]
				index[i + 1] = index[i + 2]
				index[i + 2] = t
			i += 3

	# ------------------------------------------------------------------ the lake and the marsh

	## Still water is a flat tile wherever a tile of the map has lake or marsh water with
	## ground below it. (Where the ground stands above the water, it simply hides it.)
	func _still() -> void:
		var n: int = LandM.N
		var per := int(TILE / LandM.CELL)
		var tiles := int(ceil(float(n) / per))
		var lake: float = _land.lake_level
		var blocks := {}
		for tz in tiles:
			for tx in tiles:
				var level := -INF
				var wet := false
				for iz in range(tz * per, mini((tz + 1) * per + 1, n)):
					for ix in range(tx * per, mini((tx + 1) * per + 1, n)):
						var t := iz * n + ix
						var wl: float = _land.water[t]
						if absf(wl - lake) < 0.001 or absf(wl - LandM.MARSH_LEVEL) < 0.001:
							level = wl
							if _land.heights[t] < wl:
								wet = true
								break
					if wet:
						break
				if not wet:
					continue
				var key := Vector2i(tx / BLOCK, tz / BLOCK)
				if not blocks.has(key):
					blocks[key] = []
				blocks[key].append([tx, tz, level])
		for key in blocks:
			var verts := PackedVector3Array()
			var uvs := PackedVector2Array()
			var uv2s := PackedVector2Array()
			var cols := PackedColorArray()
			var normals := PackedVector3Array()
			for t: Array in blocks[key]:
				var x0: float = -LandM.HALF + t[0] * TILE
				var z0: float = -LandM.HALF + t[1] * TILE
				var y: float = t[2]
				# Two triangles, clockwise seen from above.
				for c in [[0, 0], [1, 1], [1, 0], [0, 0], [0, 1], [1, 1]]:
					var x: float = x0 + c[0] * TILE
					var z: float = z0 + c[1] * TILE
					verts.append(Vector3(x, y, z))
					normals.append(Vector3.UP)
					# Still water: the pattern drifts slowly along x.
					uvs.append(Vector2(x, z))
					uv2s.append(Vector2(0.0, 1.0))
					cols.append(Color(0.0, 1.0, 0.0, 1.0))
			var idx := PackedInt32Array()
			for i in verts.size():
				idx.append(i)
			_fix_winding(verts, idx)
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_TEX_UV] = uvs
			arrays[Mesh.ARRAY_TEX_UV2] = uv2s
			arrays[Mesh.ARRAY_COLOR] = cols
			arrays[Mesh.ARRAY_INDEX] = idx
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var mi := MeshInstance3D.new()
			mi.mesh = am
			mi.material_override = still_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
