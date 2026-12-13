# Helpers for building everything out of simple low-poly shapes.
# Use as:  const B = preload("res://scripts/gfx/build.gd")
#
# Two styles are used:
#   * actors (horse, knight, villagers): separate meshes on pivots, so they can be animated
#   * scenery: thousands of shapes baked into a few big vertex-coloured meshes (GeoBuilder)
#
# Conventions (the game was first written for three.js, and these keep the maths identical):
#   * Y is up, actors face +Z, colours are written as 0xRRGGBB ints.
#   * Every node made here uses EULER_ORDER_XYZ, so `node.rotation.x = a` composes exactly
#     as it did before. Make joints with pivot(), never a bare Node3D.new().
#   * Shapes are flat-shaded: every triangle has its own normal.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")

static var _mat_cache := {}
static var _mesh_cache := {}
static var _tri_cache := {}
static var _scenery_mat: StandardMaterial3D
static var _sway_mats := {}


# ------------------------------------------------------------------ colours and materials

## 0xRRGGBB -> Color
static func col(hex: int, alpha: float = 1.0) -> Color:
	return Color(((hex >> 16) & 255) / 255.0, ((hex >> 8) & 255) / 255.0, (hex & 255) / 255.0, alpha)


## Tint a colour lighter/darker by a factor (1 = unchanged). Works in linear light, returns 0xRRGGBB.
static func shade(hex: int, f: float) -> int:
	var c := col(hex).srgb_to_linear()
	c = Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1)).linear_to_srgb()
	return (int(round(c.r * 255.0)) << 16) | (int(round(c.g * 255.0)) << 8) | int(round(c.b * 255.0))


## Shared material per colour. opts: rough, metal, emissive (0xRRGGBB), double (bool), unshaded (bool)
static func mat(hex: int, opts: Dictionary = {}) -> StandardMaterial3D:
	var rough: float = opts.get("rough", 0.85)
	var metal: float = opts.get("metal", 0.0)
	var emissive: int = opts.get("emissive", 0)
	var double: bool = opts.get("double", false)
	var unshaded: bool = opts.get("unshaded", false)
	var key := "%d|%s|%s|%d|%s|%s" % [hex, rough, metal, emissive, double, unshaded]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col(hex)
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.4
	if emissive != 0:
		m.emission_enabled = true
		m.emission = col(emissive)
	if double:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_cache[key] = m
	return m


## One material for all baked scenery: colour comes from the vertices.
static func scenery_mat() -> StandardMaterial3D:
	if _scenery_mat == null:
		_scenery_mat = StandardMaterial3D.new()
		_scenery_mat.vertex_color_use_as_albedo = true
		_scenery_mat.vertex_color_is_srgb = true
		_scenery_mat.roughness = 0.9
		_scenery_mat.metallic_specular = 0.3
	return _scenery_mat


## Vertex-coloured material whose vertices sway in the wind; higher vertices move more.
## Works for normal meshes and MultiMeshes (each instance sways with its own phase).
static func sway_mat(strength: float = 0.12, height_scale: float = 0.25, double: bool = false) -> ShaderMaterial:
	var key := "%s|%s|%s" % [strength, height_scale, double]
	if _sway_mats.has(key):
		return _sway_mats[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/sway_double.gdshader" if double else "res://shaders/sway.gdshader")
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("height_scale", height_scale)
	m.set_shader_parameter("wind", 1.0)
	_sway_mats[key] = m
	return m


static func sway_scenery() -> ShaderMaterial:
	return sway_mat(0.1, 0.22)


static func sway_grass() -> ShaderMaterial:
	return sway_mat(0.5, 1.0)


## Calm the wind (reduce-motion setting): 1 = normal.
static func set_wind(amount: float) -> void:
	for m in _sway_mats.values():
		m.set_shader_parameter("wind", amount)


# ------------------------------------------------------------------ raw shapes
# Each returns a PackedVector3Array of triangles (3 vertices each) wound so that
# (b - a) x (c - a) points outwards. Results are cached: never modify them in place.

static func _cached(key: String, make: Callable) -> PackedVector3Array:
	if not _tri_cache.has(key):
		_tri_cache[key] = make.call()
	return _tri_cache[key]


## Flip any triangle whose normal points towards `center`.
static func _orient(t: PackedVector3Array, center: Vector3 = Vector3.ZERO) -> PackedVector3Array:
	var i := 0
	var n := t.size()
	while i < n:
		var a := t[i]
		var b := t[i + 1]
		var c := t[i + 2]
		if (b - a).cross(c - a).dot((a + b + c) / 3.0 - center) < 0.0:
			t[i + 1] = c
			t[i + 2] = b
		i += 3
	return t


static func box_tris(w: float, h: float, d: float) -> PackedVector3Array:
	return _cached("box|%s|%s|%s" % [w, h, d], func():
		var x := w / 2.0
		var y := h / 2.0
		var z := d / 2.0
		var p := [Vector3(-x, -y, -z), Vector3(x, -y, -z), Vector3(x, y, -z), Vector3(-x, y, -z),
			Vector3(-x, -y, z), Vector3(x, -y, z), Vector3(x, y, z), Vector3(-x, y, z)]
		var t := PackedVector3Array()
		for q in [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]:
			t.append_array([p[q[0]], p[q[1]], p[q[2]], p[q[0]], p[q[2]], p[q[3]]])
		return _orient(t))


## Revolve a profile of [radius, y] points (bottom to top) around the Y axis.
## `turn` rotates where the first facet starts.
static func lathe_tris(profile: Array, seg: int, turn: float = 0.0) -> PackedVector3Array:
	var t := PackedVector3Array()
	var mid_y: float = (profile[0][1] + profile[profile.size() - 1][1]) / 2.0
	for k in profile.size() - 1:
		var r0: float = profile[k][0]
		var y0: float = profile[k][1]
		var r1: float = profile[k + 1][0]
		var y1: float = profile[k + 1][1]
		if r0 <= 0.00001 and r1 <= 0.00001:
			continue
		for i in seg:
			var a0 := float(i) / seg * TAU + turn
			var a1 := float(i + 1) / seg * TAU + turn
			var s0 := sin(a0)
			var c0 := cos(a0)
			var s1 := sin(a1)
			var c1 := cos(a1)
			var p00 := Vector3(r0 * s0, y0, r0 * c0)
			var p01 := Vector3(r0 * s1, y0, r0 * c1)
			var p10 := Vector3(r1 * s0, y1, r1 * c0)
			var p11 := Vector3(r1 * s1, y1, r1 * c1)
			if r0 > 0.00001:
				t.append_array([p00, p01, p11] if r1 > 0.00001 else [p00, p01, p10])
			if r1 > 0.00001:
				t.append_array([p00, p11, p10])
	return _orient(t, Vector3(0, mid_y, 0))


## Cylinder or cone along Y, centred, with end caps (like three.js CylinderGeometry).
static func cyl_tris(r_top: float, r_bot: float, h: float, seg: int = 8) -> PackedVector3Array:
	return _cached("cyl|%s|%s|%s|%d" % [r_top, r_bot, h, seg], func():
		return lathe_tris([[0.0, -h / 2.0], [r_bot, -h / 2.0], [r_top, h / 2.0], [0.0, h / 2.0]], seg))


## Sphere with poles on Y: w segments around, h segments pole to pole.
static func sphere_tris(r: float, w: int = 8, h: int = 6) -> PackedVector3Array:
	return _cached("sph|%s|%d|%d" % [r, w, h], func():
		var prof := []
		for i in h + 1:
			var a := -PI / 2.0 + PI * float(i) / h
			prof.append([0.0 if (i == 0 or i == h) else r * cos(a), r * sin(a)])
		# Quarter turn so the facets sit where three.js put them (its spheres start at -X).
		return lathe_tris(prof, w, -PI / 2.0))


## Capsule along Y: a cylinder of `length` with half-sphere ends (total height length + 2r).
static func capsule_tris(r: float, length: float, cap_seg: int = 3, seg: int = 8) -> PackedVector3Array:
	return _cached("cap|%s|%s|%d|%d" % [r, length, cap_seg, seg], func():
		var prof := []
		for i in cap_seg + 1:
			var a := -PI / 2.0 + (PI / 2.0) * float(i) / cap_seg
			prof.append([0.0 if i == 0 else r * cos(a), -length / 2.0 + r * sin(a)])
		for i in cap_seg + 1:
			var a := (PI / 2.0) * float(i) / cap_seg
			prof.append([0.0 if i == cap_seg else r * cos(a), length / 2.0 + r * sin(a)])
		return lathe_tris(prof, seg))


## Icosahedron, each face split into (detail + 1)^2 triangles and pushed out to radius r.
static func ico_tris(r: float, detail: int = 0) -> PackedVector3Array:
	return _cached("ico|%s|%d" % [r, detail], func():
		var g := (1.0 + sqrt(5.0)) / 2.0
		var v := [Vector3(-1, g, 0), Vector3(1, g, 0), Vector3(-1, -g, 0), Vector3(1, -g, 0),
			Vector3(0, -1, g), Vector3(0, 1, g), Vector3(0, -1, -g), Vector3(0, 1, -g),
			Vector3(g, 0, -1), Vector3(g, 0, 1), Vector3(-g, 0, -1), Vector3(-g, 0, 1)]
		var idx := [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
			3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
		var t := PackedVector3Array()
		var n := detail + 1
		var f := 0
		while f < idx.size():
			var a: Vector3 = v[idx[f]]
			var b: Vector3 = v[idx[f + 1]]
			var c: Vector3 = v[idx[f + 2]]
			# Grid of points across the face.
			var rows := []
			for i in n + 1:
				var row := []
				var aj := a.lerp(c, float(i) / n)
				var bj := b.lerp(c, float(i) / n)
				var cnt := n - i
				for j in cnt + 1:
					row.append((aj if cnt == 0 else aj.lerp(bj, float(j) / cnt)).normalized() * r)
				rows.append(row)
			for i in n:
				for j in n - i:
					t.append_array([rows[i][j], rows[i][j + 1], rows[i + 1][j]])
					if j < n - i - 1:
						t.append_array([rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]])
			f += 3
		return _orient(t))


## Pitched roof: a triangular prism sitting on y=0, ridge running along local Z.
static func roof_tris(w: float, h: float, d: float) -> PackedVector3Array:
	return _cached("roof|%s|%s|%s" % [w, h, d], func():
		var hw := w / 2.0
		var hd := d / 2.0
		var a := Vector3(-hw, 0, hd)
		var b := Vector3(hw, 0, hd)
		var c := Vector3(0, h, hd)
		var a2 := Vector3(-hw, 0, -hd)
		var b2 := Vector3(hw, 0, -hd)
		var c2 := Vector3(0, h, -hd)
		var t := PackedVector3Array([a, c, c2, a, c2, a2, b, c2, c, b, b2, c2, a, b, c, b2, a2, c2, a2, b2, b, a2, b, a])
		return _orient(t, Vector3(0, h / 3.0, 0)))


## Turn outward-wound triangles into a flat-shaded mesh (optionally vertex-coloured).
static func tris_to_mesh(tris: PackedVector3Array, colors: PackedColorArray = PackedColorArray()) -> ArrayMesh:
	var n := tris.size()
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(n)
	normals.resize(n)
	var has_col := colors.size() == n
	var cols := PackedColorArray()
	if has_col:
		cols.resize(n)
	var i := 0
	while i < n:
		var a := tris[i]
		var b := tris[i + 1]
		var c := tris[i + 2]
		var nm := (b - a).cross(c - a).normalized()
		# Godot's front faces wind the other way round, so swap two corners.
		verts[i] = a
		verts[i + 1] = c
		verts[i + 2] = b
		normals[i] = nm
		normals[i + 1] = nm
		normals[i + 2] = nm
		if has_col:
			cols[i] = colors[i]
			cols[i + 1] = colors[i + 2]
			cols[i + 2] = colors[i + 1]
		i += 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	if has_col:
		arrays[Mesh.ARRAY_COLOR] = cols
	var mesh := ArrayMesh.new()
	if n > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _shape_mesh(key: String, tris: PackedVector3Array) -> ArrayMesh:
	if not _mesh_cache.has(key):
		_mesh_cache[key] = tris_to_mesh(tris)
	return _mesh_cache[key]


# ------------------------------------------------------------------ nodes for animated actors

static func _node(mesh: Mesh, m: Material, x: float, y: float, z: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.rotation_order = EULER_ORDER_XYZ
	mi.mesh = mesh
	mi.material_override = m
	mi.position = Vector3(x, y, z)
	return mi


## Wrap any outward-wound triangle list as a node (cached by key).
static func shape(key: String, tris: PackedVector3Array, m: Material, x := 0.0, y := 0.0, z := 0.0) -> MeshInstance3D:
	return _node(_shape_mesh(key, tris), m, x, y, z)


static func box(w: float, h: float, d: float, m: Material, x := 0.0, y := 0.0, z := 0.0) -> MeshInstance3D:
	return _node(_shape_mesh("box|%s|%s|%s" % [w, h, d], box_tris(w, h, d)), m, x, y, z)


static func cyl(r_top: float, r_bot: float, h: float, m: Material, x := 0.0, y := 0.0, z := 0.0, seg := 8) -> MeshInstance3D:
	return _node(_shape_mesh("cyl|%s|%s|%s|%d" % [r_top, r_bot, h, seg], cyl_tris(r_top, r_bot, h, seg)), m, x, y, z)


static func ball(r: float, m: Material, x := 0.0, y := 0.0, z := 0.0, w := 8, h := 6) -> MeshInstance3D:
	return _node(_shape_mesh("sph|%s|%d|%d" % [r, w, h], sphere_tris(r, w, h)), m, x, y, z)


static func cone(r: float, h: float, m: Material, x := 0.0, y := 0.0, z := 0.0, seg := 8) -> MeshInstance3D:
	return cyl(0.0, r, h, m, x, y, z, seg)


static func capsule(r: float, length: float, m: Material, x := 0.0, y := 0.0, z := 0.0, seg := 8) -> MeshInstance3D:
	return _node(_shape_mesh("cap|%s|%s|3|%d" % [r, length, seg], capsule_tris(r, length, 3, seg)), m, x, y, z)


## Shift a triangle list (returns a new array).
static func moved(tris: PackedVector3Array, offset: Vector3) -> PackedVector3Array:
	return Transform3D(Basis.IDENTITY, offset) * tris


## A limb segment hanging down from its pivot: top at y=0, bottom at y=-len.
static func limb(r_top: float, r_bot: float, length: float, m: Material, seg := 7) -> MeshInstance3D:
	var key := "limb|%s|%s|%s|%d" % [r_top, r_bot, length, seg]
	if not _mesh_cache.has(key):
		_mesh_cache[key] = tris_to_mesh(moved(cyl_tris(r_top, r_bot, length, seg), Vector3(0, -length / 2.0, 0)))
	return _node(_mesh_cache[key], m, 0, 0, 0)


## An empty joint. Always use this for joints so rotations compose in XYZ order.
static func pivot(x := 0.0, y := 0.0, z := 0.0, parent: Node = null) -> Node3D:
	var g := Node3D.new()
	g.rotation_order = EULER_ORDER_XYZ
	g.position = Vector3(x, y, z)
	if parent:
		parent.add_child(g)
	return g


## parent.add(a, b, c) from the original: add several children at once.
static func add(parent: Node, children: Array) -> void:
	for c in children:
		parent.add_child(c)


# ------------------------------------------------------------------ baked scenery

## Bakes many coloured primitives into a single mesh. A transform stack lets
## props be written in their own local space and stamped anywhere.
class GeoBuilder:
	const B_ = preload("res://scripts/gfx/build.gd")
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var cur := Transform3D.IDENTITY
	var stack: Array[Transform3D] = []
	var rng: M.Rng
	## How much each shape's colour randomly drifts, for a hand-painted look.
	var jitter := 0.05
	var count := 0

	func _init(seed_: int = 1) -> void:
		rng = M.Rng.new(seed_)

	static func _xf(x: float, y: float, z: float, rx: float, ry: float, rz: float, sx: float, sy: float, sz: float) -> Transform3D:
		var b := Basis.from_euler(Vector3(rx, ry, rz), EULER_ORDER_YXZ) * Basis.from_scale(Vector3(sx, sy, sz))
		return Transform3D(b, Vector3(x, y, z))

	## Run `fn` with the origin moved/rotated/scaled.
	func at(x: float, y: float, z: float, ry: float, fn: Callable, scale := 1.0, rx := 0.0, rz := 0.0) -> void:
		stack.push_back(cur)
		cur = cur * _xf(x, y, z, rx, ry, rz, scale, scale, scale)
		fn.call()
		cur = stack.pop_back()

	## Add outward-wound triangles with a colour and a local transform.
	func add(tris: PackedVector3Array, color: int, x := 0.0, y := 0.0, z := 0.0, rx := 0.0, ry := 0.0, rz := 0.0, sx := 1.0, sy := 1.0, sz := 1.0) -> GeoBuilder:
		var xf := cur * _xf(x, y, z, rx, ry, rz, sx, sy, sz)
		var out: PackedVector3Array = xf * tris
		if xf.basis.determinant() < 0.0:
			# A mirrored shape winds backwards: swap two corners of every triangle.
			var i := 0
			while i < out.size():
				var tmp := out[i + 1]
				out[i + 1] = out[i + 2]
				out[i + 2] = tmp
				i += 3
		var j := 1.0 + (rng.f() - 0.5) * 2.0 * jitter
		var c := B_.col(color).srgb_to_linear()
		c = Color(clampf(c.r * j, 0, 1), clampf(c.g * j, 0, 1), clampf(c.b * j, 0, 1)).linear_to_srgb()
		var cc := PackedColorArray()
		cc.resize(out.size())
		cc.fill(c)
		verts.append_array(out)
		cols.append_array(cc)
		count += 1
		return self

	func box(w: float, h: float, d: float, color: int, x := 0.0, y := 0.0, z := 0.0, rx := 0.0, ry := 0.0, rz := 0.0) -> GeoBuilder:
		return add(B_.box_tris(w, h, d), color, x, y, z, rx, ry, rz)

	func cyl(r_top: float, r_bot: float, h: float, color: int, x := 0.0, y := 0.0, z := 0.0, seg := 8, rx := 0.0, ry := 0.0, rz := 0.0) -> GeoBuilder:
		return add(B_.cyl_tris(r_top, r_bot, h, seg), color, x, y, z, rx, ry, rz)

	func cone(r: float, h: float, color: int, x := 0.0, y := 0.0, z := 0.0, seg := 8, rx := 0.0, ry := 0.0, rz := 0.0) -> GeoBuilder:
		return add(B_.cyl_tris(0.0, r, h, seg), color, x, y, z, rx, ry, rz)

	## Lumpy blob (icosahedron), optionally squashed.
	func blob(r: float, color: int, x := 0.0, y := 0.0, z := 0.0, detail := 0, sx := 1.0, sy := 1.0, sz := 1.0, ry := 0.0) -> GeoBuilder:
		return add(B_.ico_tris(r, detail), color, x, y, z, 0.0, ry, 0.0, sx, sy, sz)

	func ball(r: float, color: int, x := 0.0, y := 0.0, z := 0.0, w := 7, h := 5, sx := 1.0, sy := 1.0, sz := 1.0) -> GeoBuilder:
		return add(B_.sphere_tris(r, w, h), color, x, y, z, 0.0, 0.0, 0.0, sx, sy, sz)

	## Pitched roof: a triangular prism, ridge running along local Z.
	func roof(w: float, h: float, d: float, color: int, x := 0.0, y := 0.0, z := 0.0, ry := 0.0) -> GeoBuilder:
		return add(B_.roof_tris(w, h, d), color, x, y, z, 0.0, ry, 0.0)

	func build() -> ArrayMesh:
		var m := B_.tris_to_mesh(verts, cols)
		verts = PackedVector3Array()
		cols = PackedColorArray()
		count = 0
		return m

	## Build straight into a shadow-casting mesh node.
	func mesh(material: Material = null) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.rotation_order = EULER_ORDER_XYZ
		mi.mesh = build()
		mi.material_override = material if material else B_.scenery_mat()
		return mi
