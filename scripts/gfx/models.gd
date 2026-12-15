# Hand-made models (res://models/*.glb, built from res://models_src/*.sculta by
# tools/build_models.gd) turned into the same kind of flat-shaded, vertex-coloured
# geometry the rest of the scenery is made of.
# Use as:  const Models = preload("res://scripts/gfx/models.gd")
#
#   Models.stamp(gb, "well")                         bake into a GeoBuilder at its current origin
#   Models.stamp(gb, "house_inn", {"roof": C.tile})  ...repainting the material called "roof"
#   Models.node("windmill_sails")                    a mesh node of its own (for things that move)
#
# Nothing of the imported file is drawn directly: only its triangles and its materials'
# colours are read. Every separate piece of a model (a plank, a stone, a beam) becomes
# one "part" and takes its own slight random tint from the GeoBuilder, exactly like the
# boxes and cylinders in props.gd, and all of it is drawn with B.scenery_mat().
#
# A model faces +Z and stands on y = 0, like every prop in props.gd.
#
# Part (Dictionary):
#   tris   PackedVector3Array, outward-wound triangles (the convention of build.gd)
#   color  int 0xRRGGBB, from the model's material
#   mat    String, the material's name
#   node   String, the name of the piece in the model file
#   origin Vector3, the piece's own pivot (for kits of pieces, see piece())
#   cast   bool, whether it is worth a shadow (see FINE)
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")

const DIR := "res://models/"
## In a big model (a house, a wall, the windmill) the parts smaller than FINE metres
## corner to corner, such as nails, hinges, glazing bars and flowers, cast no shadow: in
## the shadow maps every triangle is drawn again, up to four times. A model smaller
## than SMALL metres corner to corner casts all its shadows.
const FINE := 1.25
const SMALL := 6.0

static var _cache := {}
static var _missing := {}


## Is there a model of this name?
static func has(name: String) -> bool:
	return not parts(name).is_empty()


## Every part of a model (cached: never modify the arrays).
static func parts(name: String) -> Array:
	if _cache.has(name):
		return _cache[name]
	var out: Array = []
	var path := DIR + name + ".glb"
	if ResourceLoader.exists(path):
		var scene: PackedScene = load(path)
		if scene != null:
			var root := scene.instantiate()
			_collect(root, Transform3D.IDENTITY, out)
			root.free()
	if out.is_empty() and not _missing.has(name):
		_missing[name] = true
		push_warning("model '%s' is missing or empty: run tools/build_models.gd and re-import" % name)
	_shadows(out)
	_cache[name] = out
	return out


static func _shadows(list: Array) -> void:
	var whole := AABB()
	var boxes: Array[AABB] = []
	for p: Dictionary in list:
		var tris: PackedVector3Array = p.tris
		var bb := AABB(tris[0], Vector3.ZERO)
		for v in tris:
			bb = bb.expand(v)
		boxes.append(bb)
		whole = bb if boxes.size() == 1 else whole.merge(bb)
	var small := whole.size.length() < SMALL
	for i in list.size():
		list[i]["cast"] = small or boxes[i].size.length() >= FINE


## Parts whose piece name starts with `prefix` (or, with `keep` false, all the others).
static func pick(name: String, prefix: String, keep: bool = true) -> Array:
	var out: Array = []
	for p: Dictionary in parts(name):
		if String(p.node).begins_with(prefix) == keep:
			out.append(p)
	return out


## --- Regions ------------------------------------------------------------------------
## A level bakes all its scenery into one GeoBuilder, so one mesh that is always in view
## and in every shadow map. The models carry most of the triangles, so between
## begin_regions(gb) and end_regions(parent) everything stamped into `gb` goes instead
## into a mesh of its own patch of the level (REGION metres square), which the engine
## can cull, from the view and from each shadow map. end_regions() hangs those meshes
## under `parent`. Each patch has two: the parts that cast shadows, and the fine
## ones that do not (see FINE).
const REGION := 30.0
static var _host = null
static var _sinks: Dictionary = {}


static func begin_regions(gb) -> void:
	_host = gb
	_sinks = {}


static func end_regions(parent: Node3D) -> int:
	var n := 0
	var keys := _sinks.keys()
	keys.sort()
	for k: Vector3i in keys:
		if _sinks[k].count > 0:
			var mi: MeshInstance3D = _sinks[k].mesh()
			mi.name = "Models%s_%d_%d" % ["" if k.z == 1 else "Fine", k.x, k.y]
			if k.z == 0:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mi)
			n += 1
	_host = null
	_sinks = {}
	return n


static func _sink(gb, cast: bool):
	if _host == null or gb != _host:
		return gb
	var o: Vector3 = gb.cur.origin
	var key := Vector3i(int(floor(o.x / REGION)), int(floor(o.z / REGION)), 1 if cast else 0)
	if not _sinks.has(key):
		_sinks[key] = B.GeoBuilder.new(1000 + key.x * 62 + key.y * 2 + key.z)
	var s = _sinks[key]
	s.cur = gb.cur
	return s


## Bake a model into a GeoBuilder at its current origin. `repaint` maps material names
## to 0xRRGGBB colours; `only` / `skip` choose pieces by the start of their name.
static func stamp(gb, name: String, repaint: Dictionary = {}, only: String = "", skip: String = "") -> void:
	for p: Dictionary in parts(name):
		if only != "" and not String(p.node).begins_with(only):
			continue
		if skip != "" and String(p.node).begins_with(skip):
			continue
		_sink(gb, p.cast).add(p.tris, repaint.get(p.mat, p.color))


## Stamp one piece of a kit (a model whose pieces each have a pivot of their own and
## are laid out by the game), with the piece's pivot at the GeoBuilder's origin.
static func piece(gb, name: String, node: String, repaint: Dictionary = {}) -> void:
	for p: Dictionary in parts(name):
		if p.node == node:
			var o: Vector3 = p.origin
			_sink(gb, p.cast).add(p.tris, repaint.get(p.mat, p.color), -o.x, -o.y, -o.z)


## A model as one mesh of its own.
static func mesh(name: String, seed_: int = 1, repaint: Dictionary = {}, only: String = "", skip: String = "") -> ArrayMesh:
	var gb := B.GeoBuilder.new(seed_)
	stamp(gb, name, repaint, only, skip)
	return gb.build()


## A model as a node of its own, for things that move.
static func node(name: String, seed_: int = 1, repaint: Dictionary = {}, only: String = "", skip: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.rotation_order = EULER_ORDER_XYZ
	mi.mesh = mesh(name, seed_, repaint, only, skip)
	mi.material_override = B.scenery_mat()
	return mi


## Number of triangles in a model.
static func triangle_count(name: String) -> int:
	var n := 0
	for p: Dictionary in parts(name):
		n += p.tris.size() / 3
	return n


# ------------------------------------------------------------------ reading the imported scene

static func _collect(n: Node, parent: Transform3D, out: Array) -> void:
	var xf := parent
	if n is Node3D:
		xf = parent * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var m: Mesh = (n as MeshInstance3D).mesh
		for s in m.get_surface_count():
			var arrays := m.surface_get_arrays(s)
			if arrays.size() <= Mesh.ARRAY_VERTEX or arrays[Mesh.ARRAY_VERTEX] == null:
				continue
			var verts: PackedVector3Array = xf * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var index := PackedInt32Array()
			if arrays[Mesh.ARRAY_INDEX] != null:
				index = arrays[Mesh.ARRAY_INDEX]
			var color := 0xb0b0b0
			var mat_name := ""
			var material := m.surface_get_material(s)
			if material is BaseMaterial3D:
				var c: Color = (material as BaseMaterial3D).albedo_color
				color = (int(round(clampf(c.r, 0, 1) * 255.0)) << 16) | (int(round(clampf(c.g, 0, 1) * 255.0)) << 8) | int(round(clampf(c.b, 0, 1) * 255.0))
				mat_name = material.resource_name
			for tris: PackedVector3Array in _pieces(verts, index, xf.basis.determinant() < 0.0):
				out.append({"tris": tris, "color": color, "mat": mat_name, "node": String(n.name), "origin": xf.origin})
	for ch in n.get_children():
		_collect(ch, xf, out)


## Split a surface into its separate pieces (triangles that share no corner position),
## each as a list of outward-wound triangles.
static func _pieces(verts: PackedVector3Array, index: PackedInt32Array, mirrored: bool) -> Array:
	var count := index.size() if not index.is_empty() else verts.size()
	# Weld corners that sit in the same place, then join the triangles that share one.
	var weld := {}
	var id := PackedInt32Array()
	id.resize(verts.size())
	var parent := PackedInt32Array()
	for i in verts.size():
		var key := (verts[i] * 2000.0).round()
		var w: int = weld.get(key, -1)
		if w < 0:
			w = parent.size()
			weld[key] = w
			parent.append(w)
		id[i] = w
	var i := 0
	while i + 2 < count:
		var a := _find(parent, id[index[i]] if not index.is_empty() else id[i])
		for k in [1, 2]:
			var b := _find(parent, id[index[i + k]] if not index.is_empty() else id[i + k])
			if a != b:
				parent[b] = a
		i += 3
	var groups := {}
	var out: Array = []
	i = 0
	while i + 2 < count:
		var i0 := index[i] if not index.is_empty() else i
		var i1 := index[i + 1] if not index.is_empty() else i + 1
		var i2 := index[i + 2] if not index.is_empty() else i + 2
		var root := _find(parent, id[i0])
		var g: int = groups.get(root, -1)
		if g < 0:
			g = out.size()
			groups[root] = g
			out.append(PackedVector3Array())
		var t: PackedVector3Array = out[g]
		# Godot's front faces wind clockwise; build.gd wants (b - a) x (c - a) pointing out.
		if mirrored:
			t.append_array([verts[i0], verts[i1], verts[i2]])
		else:
			t.append_array([verts[i0], verts[i2], verts[i1]])
		out[g] = t
		i += 3
	return out


static func _find(parent: PackedInt32Array, a: int) -> int:
	while parent[a] != a:
		parent[a] = parent[parent[a]]
		a = parent[a]
	return a
