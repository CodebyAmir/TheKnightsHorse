# The home: what can be built, where it stands, how much of it is left after a raid.
# Use as:  const BuildM = preload("res://scripts/survival/building.gd")
#          var base = BuildM.Base.new(world)
#          base.place("campfire", x, z, yaw)          # a Structure (Dictionary)
#          base.ghost_begin("palisade") ... base.ghost_update(...) ... base.ghost_end()
#
# A Building (the table below) is a Dictionary:
#   name, desc   what the build menu says
#   cost         {item: n}
#   r            footprint radius (walls: half their thickness), metres
#   len          (walls) length along the wall
#   hp           how much punishment it takes
#   station      (optional) the crafting station it is
#   needs        buildings that must stand first (any level)
#   up           (optional) {to, cost, needs}: the upgrade E-holding gives (stable: levels)
#   wall         true for palisades, walls and gates (snap end to end, rotate in 45s)
#   light        true: glows at night
#   store        (chests) slots inside
#   h            collider height (low things can be jumped by the horse)
#
# A Structure (one standing building) is a Dictionary:
#   id, kind, x, z, yaw, hp, hp_max, level, node (Node3D), cols (collider ids),
#   store (inventory Container, chests only), open (gates)
extends RefCounted

const Items = preload("res://scripts/survival/items.gd")
const InvM = preload("res://scripts/survival/inventory.gd")
const B = preload("res://scripts/gfx/build.gd")
const Models = preload("res://scripts/gfx/models.gd")

const BUILDINGS := {
	"campfire": {"name": "Campfire", "cost": {"wood": 6, "stone": 4}, "r": 0.9, "hp": 80, "station": "campfire", "light": true, "h": 0.4,
		"desc": "Cooking, warmth, and somewhere for Sir Osric to tell stories."},
	"bedroll": {"name": "Bedroll", "cost": {"fiber": 12, "sticks": 4}, "r": 1.0, "hp": 40, "h": 0.2,
		"desc": "Sleep through the night and wake up here if things go badly.",
		"up": {"to": "bed", "cost": {"wood": 12, "cloth": 4, "hide": 2}, "needs": ["workbench"]}},
	"bed": {"name": "Bed", "cost": {"wood": 12, "cloth": 4, "hide": 2}, "r": 1.1, "hp": 120, "needs": ["workbench"], "h": 0.7, "hidden": true,
		"desc": "A proper bed. You wake with more health and less back."},
	"chest": {"name": "Storage chest", "cost": {"wood": 12, "sticks": 4}, "r": 0.7, "hp": 100, "store": 24, "h": 0.8,
		"desc": "Twenty-four slots that do not walk off. Costs come out of it at home."},
	"workbench": {"name": "Workbench", "cost": {"wood": 15, "stone": 6, "fiber": 4}, "r": 1.2, "hp": 140, "station": "workbench", "h": 1.0,
		"desc": "Spears, shields, armour of hide, cloth, rope work. Unlocks most of the camp."},
	"drying_rack": {"name": "Drying rack", "cost": {"sticks": 10, "rope": 2}, "r": 1.0, "hp": 60, "station": "drying_rack", "needs": ["workbench"], "h": 1.6,
		"desc": "Hides into leather, fibre into hay, meat into jerky. Slowly."},
	"stable": {"name": "Stable", "cost": {"wood": 30, "stone": 8, "rope": 2}, "r": 3.4, "hp": 300, "h": 3.0,
		"desc": "Pudding rests here: wind comes back fast, and there is a little more of it.",
		"up": {"to": "stable", "levels": {2: {"cost": {"wood": 25, "hay": 4, "iron": 4}, "needs": ["forge"]}, 3: {"cost": {"wood": 30, "leather": 6, "iron": 6}, "needs": ["saddler"]}}}},
	"palisade": {"name": "Palisade", "cost": {"wood": 6, "sticks": 4}, "r": 0.3, "len": 4.0, "hp": 150, "wall": true, "h": 2.6,
		"desc": "Four metres of sharpened logs. Raiders have to chop through.",
		"up": {"to": "stone_wall", "cost": {"stone": 10, "clay": 2}, "needs": ["forge"]}},
	"stone_wall": {"name": "Stone wall", "cost": {"stone": 10, "clay": 2}, "r": 0.4, "len": 4.0, "hp": 420, "wall": true, "h": 2.8, "hidden": true,
		"desc": "Stone and clay. Brigands bring axes; axes lose."},
	"gate": {"name": "Gate", "cost": {"wood": 10, "rope": 2}, "r": 0.3, "len": 4.0, "hp": 200, "wall": true, "gate": true, "needs": ["workbench"], "h": 2.6,
		"desc": "A palisade that opens. Press E to open and shut it.",
		"up": {"to": "stone_gate", "cost": {"stone": 14, "iron": 2}, "needs": ["forge"]}},
	"stone_gate": {"name": "Stone gate", "cost": {"stone": 14, "iron": 2}, "r": 0.4, "len": 4.0, "hp": 480, "wall": true, "gate": true, "h": 2.8, "hidden": true,
		"desc": "Stone posts and an iron-strapped door."},
	"well": {"name": "Well", "cost": {"stone": 25, "wood": 8, "rope": 2}, "r": 1.4, "hp": 260, "needs": ["workbench"], "h": 1.2,
		"desc": "Water at home: drink, and fill your waterskin."},
	"forge": {"name": "Forge", "cost": {"stone": 25, "clay": 8, "wood": 10}, "r": 1.4, "hp": 260, "station": "forge", "needs": ["workbench"], "light": true, "h": 1.6,
		"desc": "Ore into iron, iron into axes, swords and horseshoes."},
	"saddler": {"name": "Saddler's bench", "cost": {"wood": 15, "leather": 4, "iron": 2}, "r": 1.2, "hp": 140, "station": "saddler", "needs": ["forge", "stable"], "h": 1.1,
		"desc": "Bigger saddlebags, horseshoes and barding for Pudding."},
	"watchtower": {"name": "Watchtower", "cost": {"wood": 30, "rope": 4, "stone": 10}, "r": 1.6, "hp": 240, "needs": ["workbench"], "h": 6.0,
		"desc": "Raids are spotted an hour earlier, and the map shows camps further off."},
	"lantern": {"name": "Lantern post", "cost": {"sticks": 4, "resin": 1, "stone": 2}, "r": 0.35, "hp": 50, "light": true, "h": 2.4,
		"desc": "Light by the paths at night. Wolves keep their distance."},
	"throne": {"name": "Throne", "cost": {"wood": 16, "cloth": 3, "hide": 2}, "r": 0.9, "hp": 90, "needs": ["workbench"], "h": 1.6,
		"desc": "For Sir Osric. Decorative. Load-bearing, for his ego."},
	"house": {"name": "Small house", "cost": {"wood": 60, "stone": 40, "clay": 10, "iron": 4}, "r": 3.6, "hp": 600, "needs": ["forge"], "h": 5.0,
		"desc": "Four walls and a roof. Sir Osric will call it the manor."},
}

## The order of the build menu.
const ORDER := ["campfire", "bedroll", "chest", "workbench", "stable", "palisade", "gate", "drying_rack", "well", "forge",
	"saddler", "lantern", "watchtower", "throne", "house"]

## What the camp should get next, in order, for the "Next:" line on the HUD.
const GOALS := [
	["build", "campfire"], ["craft", "axe_stone"], ["build", "bedroll"], ["build", "workbench"], ["build", "chest"],
	["craft", "pick_stone"], ["build", "stable"], ["build", "palisade"], ["build", "drying_rack"], ["build", "forge"],
	["craft", "iron"], ["craft", "axe_iron"], ["build", "well"], ["up", "bedroll"], ["build", "saddler"], ["craft", "bags_2"],
	["up", "stable"], ["build", "watchtower"], ["up", "palisade"], ["build", "house"],
]

## The existing village models that stand in until a bld_* model has been made.
const FALLBACK_MODEL := {
	"campfire": "campfire", "chest": "crate", "well": "well", "stable": "stable", "lantern": "lantern_post",
	"throne": "log_seat", "house": "house_a", "watchtower": "gate_tower",
}


static func info(kind: String) -> Dictionary:
	return BUILDINGS.get(kind, {})


static func name_of(kind: String) -> String:
	return str(BUILDINGS.get(kind, {}).get("name", kind.capitalize()))


## The upgrade a structure can take next: {to, cost, needs, level} or {} if none.
static func next_up(kind: String, level: int) -> Dictionary:
	var b: Dictionary = BUILDINGS.get(kind, {})
	if not b.has("up"):
		return {}
	var up: Dictionary = b.up
	if up.has("levels"):
		var lv: Dictionary = up.levels
		if not lv.has(level + 1):
			return {}
		var step: Dictionary = lv[level + 1]
		return {"to": kind, "cost": step.cost, "needs": step.get("needs", []), "level": level + 1}
	return {"to": up.to, "cost": up.cost, "needs": up.get("needs", []), "level": 1}


## Material for the placement preview: see-through green (fits) or red (does not).
static var _ghost_ok: StandardMaterial3D
static var _ghost_bad: StandardMaterial3D


static func ghost_mat(ok: bool) -> StandardMaterial3D:
	if _ghost_ok == null:
		for i in 2:
			var m := StandardMaterial3D.new()
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(0.35, 0.95, 0.45, 0.42) if i == 0 else Color(1.0, 0.3, 0.25, 0.42)
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.no_depth_test = false
			if i == 0:
				_ghost_ok = m
			else:
				_ghost_bad = m
	return _ghost_ok if ok else _ghost_bad


## The model of a building at a level, as one node (facing +Z, standing on y = 0).
## Uses models/bld_<kind>.glb when it has been built, an older village model, or else a
## few shapes made here.
static func make_visual(kind: String, level := 1) -> Node3D:
	var root := Node3D.new()
	root.name = kind
	var model := "bld_" + kind
	if level > 1 and Models.has("bld_%s_%d" % [kind, level]):
		model = "bld_%s_%d" % [kind, level]
	if Models.has(model):
		root.add_child(Models.node(model, hash(kind) & 0xffff))
	elif FALLBACK_MODEL.has(kind) and Models.has(FALLBACK_MODEL[kind]):
		var n := Models.node(FALLBACK_MODEL[kind], hash(kind) & 0xffff)
		if kind == "watchtower":
			n.scale = Vector3(0.75, 0.75, 0.75)
		root.add_child(n)
	else:
		_shapes(kind, root)
	# The stable grows a feed trough and a hay store as it goes up.
	if kind == "stable":
		if level >= 2 and Models.has("trough"):
			var t := Models.node("trough", 7)
			t.position = Vector3(-4.6, 0, 1.0)
			t.rotation.y = PI * 0.5
			root.add_child(t)
		if level >= 3 and Models.has("hay_bale_square"):
			for i in 2:
				var h := Models.node("hay_bale_square", 9 + i)
				h.position = Vector3(4.4, 0.0 + i * 0.55, -1.0 + i * 0.2)
				root.add_child(h)
	# Fires, forges and lanterns glow. MainGame turns the light up as night falls and
	# makes it flicker (it finds it by name). No shadows: cheap, and there may be several.
	if BUILDINGS.get(kind, {}).get("light", false):
		var l := OmniLight3D.new()
		l.name = "glow"
		l.light_color = Color(1.0, 0.68, 0.35) if kind != "lantern" else Color(1.0, 0.8, 0.5)
		l.omni_range = 9.0 if kind != "lantern" else 7.0
		l.omni_attenuation = 1.4
		l.light_energy = 0.0
		l.shadow_enabled = false
		l.position = Vector3(0, {"campfire": 0.7, "forge": 1.3, "lantern": 2.2}.get(kind, 1.0), 0)
		l.set_meta("energy", 2.2 if kind == "campfire" else (1.8 if kind == "forge" else 1.3))
		root.add_child(l)
	return root


## Plain shapes for the buildings that have no model file yet.
static func _shapes(kind: String, root: Node3D) -> void:
	var wood := B.mat(0x8a6238)
	var wood_d := B.mat(0x5e4024)
	var stone := B.mat(0xa9a59a)
	var cloth := B.mat(0x8c2f39)
	match kind:
		"bedroll", "bed":
			if kind == "bed":
				root.add_child(B.box(1.1, 0.35, 2.1, wood, 0, 0.2, 0))
				root.add_child(B.box(1.0, 0.18, 1.95, B.mat(0xe8dcc0), 0, 0.45, 0))
				root.add_child(B.box(1.1, 0.8, 0.12, wood_d, 0, 0.4, -1.05))
			else:
				root.add_child(B.box(0.9, 0.12, 1.9, B.mat(0x9a6a42), 0, 0.06, 0))
			root.add_child(B.box(0.7, 0.14, 0.35, B.mat(0xd8c8a0), 0, 0.2 if kind == "bedroll" else 0.6, -0.72))
			root.add_child(B.box(0.92, 0.06, 1.2, cloth, 0, 0.15 if kind == "bedroll" else 0.56, 0.3))
		"workbench":
			root.add_child(B.box(2.0, 0.14, 0.9, wood, 0, 0.92, 0))
			for sx in [-0.85, 0.85]:
				for sz in [-0.35, 0.35]:
					root.add_child(B.box(0.12, 0.9, 0.12, wood_d, sx, 0.45, sz))
			root.add_child(B.box(0.45, 0.25, 0.3, stone, -0.55, 1.12, 0.1))
			root.add_child(B.box(0.08, 0.5, 0.08, wood_d, 0.6, 1.2, -0.2))
		"drying_rack":
			for sx in [-0.9, 0.9]:
				root.add_child(B.box(0.1, 1.7, 0.1, wood_d, sx, 0.85, 0))
			root.add_child(B.box(2.0, 0.08, 0.08, wood, 0, 1.6, 0))
			root.add_child(B.box(0.7, 0.9, 0.04, B.mat(0x9a6a42), -0.4, 1.12, 0))
			root.add_child(B.box(0.5, 0.7, 0.04, B.mat(0x8fb05a), 0.45, 1.22, 0))
		"forge":
			root.add_child(B.box(1.8, 0.9, 1.4, stone, 0, 0.45, 0))
			root.add_child(B.box(0.9, 0.2, 0.7, B.mat(0x3a2a22), 0, 0.95, 0))
			root.add_child(B.cyl(0.25, 0.4, 1.8, stone, -0.5, 1.8, -0.4))
			root.add_child(B.box(0.6, 0.35, 0.4, B.mat(0x5a5d66), 1.1, 0.55, 0.3))
		"saddler":
			root.add_child(B.box(1.8, 0.12, 0.8, wood, 0, 0.85, 0))
			for sx in [-0.75, 0.75]:
				root.add_child(B.box(0.12, 0.85, 0.7, wood_d, sx, 0.42, 0))
			root.add_child(B.box(0.7, 0.35, 0.5, B.mat(0x7a4a28), 0, 1.08, 0))
		"palisade", "gate":
			var n := 10
			for i in n:
				var x := -2.0 + 4.0 * (i + 0.5) / n
				if kind == "gate" and absf(x) < 1.2:
					continue
				var h := 2.4 + 0.25 * sin(i * 2.7)
				root.add_child(B.cyl(0.19, 0.2, h, wood, x, h * 0.5, 0, 6))
				root.add_child(B.cone(0.19, 0.4, wood_d, x, h + 0.2, 0, 6))
			root.add_child(B.box(4.0, 0.12, 0.1, wood_d, 0, 1.6, -0.22))
			if kind == "gate":
				var door := Node3D.new()
				door.name = "door"
				door.position = Vector3(-1.2, 0, 0)
				for i in 6:
					door.add_child(B.box(0.38, 2.2, 0.14, wood, 0.2 + i * 0.4, 1.1, 0))
				door.add_child(B.box(2.4, 0.14, 0.1, wood_d, 1.2, 1.5, 0.1))
				root.add_child(door)
		"stone_wall", "stone_gate":
			for i in 4:
				var x := -1.5 + i
				if kind == "stone_gate" and absf(x) < 1.0:
					continue
				root.add_child(B.box(0.98, 2.6, 0.7, stone if i % 2 == 0 else B.mat(0x96928a), x, 1.3, 0))
			root.add_child(B.box(4.0, 0.2, 0.8, B.mat(0x86827a), 0, 2.7, 0))
			if kind == "stone_gate":
				var door := Node3D.new()
				door.name = "door"
				door.position = Vector3(-1.0, 0, 0)
				door.add_child(B.box(2.0, 2.3, 0.16, wood, 1.0, 1.15, 0))
				door.add_child(B.box(2.0, 0.12, 0.2, B.mat(0x5a5d66), 1.0, 1.7, 0))
				door.add_child(B.box(2.0, 0.12, 0.2, B.mat(0x5a5d66), 1.0, 0.6, 0))
				root.add_child(door)
		"throne":
			root.add_child(B.box(1.0, 0.5, 0.9, wood, 0, 0.25, 0))
			root.add_child(B.box(1.0, 1.4, 0.15, wood_d, 0, 1.2, -0.38))
			root.add_child(B.box(0.9, 0.12, 0.8, cloth, 0, 0.56, 0.02))
			root.add_child(B.box(0.12, 0.4, 0.8, wood, -0.48, 0.7, 0))
			root.add_child(B.box(0.12, 0.4, 0.8, wood, 0.48, 0.7, 0))
		_:
			root.add_child(B.box(1.0, 1.0, 1.0, wood, 0, 0.5, 0))


## Every MeshInstance3D under a node (for painting the ghost).
static func meshes_under(n: Node, out: Array) -> Array:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		meshes_under(c, out)
	return out


class Base:
	const BM = preload("res://scripts/survival/building.gd")
	const IM = preload("res://scripts/survival/inventory.gd")

	var world
	var list: Array = []
	var _next_id := 1
	## Bumped when something is built, upgraded, damaged or destroyed.
	var version := 0

	# placement preview
	var ghost_kind := ""
	var ghost: Node3D
	var ghost_x := 0.0
	var ghost_z := 0.0
	var ghost_yaw := 0.0
	var ghost_ok := false
	var ghost_why := ""
	var _ghost_painted := -1

	func _init(world_) -> void:
		world = world_

	func clear() -> void:
		for s in list.duplicate():
			_remove_visual(s)
		list = []
		_next_id = 1
		version += 1

	func by_id(id: int):
		for s in list:
			if int(s.id) == id:
				return s
		return null

	## How many of a kind stand (any level).
	func count(kind: String) -> int:
		var n := 0
		for s in list:
			if s.kind == kind or (kind == "bedroll" and s.kind == "bed") or (kind == "palisade" and s.kind == "stone_wall") or (kind == "gate" and s.kind == "stone_gate"):
				n += 1
		return n

	func has_kind(kind: String) -> bool:
		return count(kind) > 0

	## The highest level of a kind (0 if none stands).
	func level_of(kind: String) -> int:
		var best := 0
		for s in list:
			if s.kind == kind:
				best = maxi(best, int(s.level))
		return best

	## Missing prerequisites for a building, as names ("" if none).
	func needs_text(needs: Array) -> String:
		var miss: Array[String] = []
		for n in needs:
			if not has_kind(n):
				miss.append(BM.name_of(n))
		return ", ".join(miss)

	## The nearest structure of one of these kinds within `reach`, or null.
	func nearest(x: float, z: float, reach: float, kinds: Array = []):
		var best = null
		var best_d := reach
		for s in list:
			if not kinds.is_empty() and not (s.kind in kinds):
				continue
			var d := _dist_to(s, x, z)
			if d < best_d:
				best_d = d
				best = s
		return best

	## Distance from a point to the edge of a structure's footprint.
	func _dist_to(s: Dictionary, x: float, z: float) -> float:
		var b := BM.info(s.kind)
		if b.get("wall", false):
			var half: float = float(b.len) * 0.5
			var ax: float = s.x - cos(s.yaw) * half
			var az: float = s.z + sin(s.yaw) * half
			var bx: float = s.x + cos(s.yaw) * half
			var bz: float = s.z - sin(s.yaw) * half
			var p := Geometry2D.get_closest_point_to_segment(Vector2(x, z), Vector2(ax, az), Vector2(bx, bz))
			return maxf(0.0, p.distance_to(Vector2(x, z)) - float(b.r))
		return maxf(0.0, Vector2(s.x - x, s.z - z).length() - float(b.r))

	## Ends of a wall in the world (local X runs along it).
	static func wall_ends(kind: String, x: float, z: float, yaw: float) -> Array:
		var half: float = float(BM.info(kind).get("len", 4.0)) * 0.5
		return [Vector2(x - cos(yaw) * half, z + sin(yaw) * half), Vector2(x + cos(yaw) * half, z - sin(yaw) * half)]

	# ------------------------------------------------------------------ standing up and knocking down

	## Puts a finished building in the world. Returns the Structure.
	func place(kind: String, x: float, z: float, yaw: float, level := 1, hp := -1.0, id := -1) -> Dictionary:
		var b := BM.info(kind)
		var s := {
			"id": id if id > 0 else _next_id, "kind": kind, "x": x, "z": z, "yaw": yaw,
			"hp_max": float(b.get("hp", 100)) * (1.0 + 0.35 * (level - 1)), "level": level, "cols": [], "open": false,
		}
		s.hp = s.hp_max if hp < 0.0 else minf(hp, s.hp_max)
		_next_id = maxi(_next_id, int(s.id) + 1)
		if b.has("store"):
			s.store = IM.Store.new("chest", int(b.store), "Chest")
		_make_visual(s)
		list.append(s)
		version += 1
		return s

	func _make_visual(s: Dictionary) -> void:
		var node: Node3D = BM.make_visual(s.kind, int(s.level))
		node.position = Vector3(s.x, _ground(s.x, s.z), s.z)
		node.rotation.y = s.yaw
		node.set_meta("structure_id", s.id)
		var parent = world.get("structures_root")
		if parent == null:
			parent = world.root
		parent.add_child(node)
		s.node = node
		_add_colliders(s)
		_pose_gate(s)

	func _remove_visual(s: Dictionary) -> void:
		_drop_colliders(s)
		var n = s.get("node")
		if n != null and is_instance_valid(n):
			n.queue_free()
		s.node = null

	func _ground(x: float, z: float) -> float:
		return world.height(x, z)

	func _add_colliders(s: Dictionary) -> void:
		var b := BM.info(s.kind)
		var cols = world.get("colliders")
		if cols == null:
			return
		var h: float = float(b.get("h", 2.0))
		if b.get("wall", false):
			var ends := wall_ends(s.kind, s.x, s.z, s.yaw)
			if b.get("gate", false):
				# Two short posts either side of the opening; the door itself only when shut.
				var mid: Vector2 = (ends[0] + ends[1]) * 0.5
				var a0: Vector2 = ends[0]
				var a1: Vector2 = ends[0].lerp(mid, 0.4)
				var b0: Vector2 = ends[1].lerp(mid, 0.4)
				var b1: Vector2 = ends[1]
				s.cols.append(cols.add_seg(a0.x, a0.y, a1.x, a1.y, float(b.r), h, "structure"))
				s.cols.append(cols.add_seg(b0.x, b0.y, b1.x, b1.y, float(b.r), h, "structure"))
				if not s.open:
					s.cols.append(cols.add_seg(a1.x, a1.y, b0.x, b0.y, float(b.r), h, "gate"))
			else:
				s.cols.append(cols.add_seg(ends[0].x, ends[0].y, ends[1].x, ends[1].y, float(b.r), h, "structure"))
		elif s.kind == "stable":
			# Back and side walls; the front stands open for Pudding.
			var c := cos(s.yaw)
			var sn := sin(s.yaw)
			var pts := [[-3.75, 2.5], [-3.75, -2.5], [3.75, -2.5], [3.75, 2.5]]
			var w: Array = []
			for p in pts:
				w.append(Vector2(s.x + p[0] * c + p[1] * sn, s.z - p[0] * sn + p[1] * c))
			for i in 3:
				s.cols.append(cols.add_seg(w[i].x, w[i].y, w[i + 1].x, w[i + 1].y, 0.15, h, "structure"))
		elif s.kind in ["bedroll", "bed"]:
			pass  # walked over, not around
		else:
			s.cols.append(cols.add_circle(s.x, s.z, float(b.r) * 0.85, h, "structure"))

	func _drop_colliders(s: Dictionary) -> void:
		var cols = world.get("colliders")
		if cols != null:
			for id in s.cols:
				cols.remove(id)
		s.cols = []

	func _pose_gate(s: Dictionary) -> void:
		var n = s.get("node")
		if n == null:
			return
		var door = n.find_child("door", true, false)
		if door != null:
			door.rotation.y = -1.45 if s.open else 0.0

	## Gates: open or shut. Returns the new state.
	func toggle_gate(s: Dictionary) -> bool:
		s.open = not s.open
		_drop_colliders(s)
		_add_colliders(s)
		_pose_gate(s)
		version += 1
		return s.open

	## Raises a structure to its next stage (a palisade becomes a stone wall, a stable
	## gains a level). The caller has already paid.
	func upgrade(s: Dictionary) -> void:
		var up := BM.next_up(s.kind, int(s.level))
		if up.is_empty():
			return
		_remove_visual(s)
		if up.to != s.kind:
			s.kind = up.to
			s.level = 1
		else:
			s.level = int(up.level)
		var b := BM.info(s.kind)
		s.hp_max = float(b.get("hp", 100)) * (1.0 + 0.35 * (int(s.level) - 1))
		s.hp = s.hp_max
		_make_visual(s)
		version += 1

	## Takes `amount` off. Returns true if that knocked it down (the caller removes it).
	func damage(s: Dictionary, amount: float) -> bool:
		s.hp = maxf(0.0, float(s.hp) - amount)
		version += 1
		var n = s.get("node")
		if n != null and is_instance_valid(n):
			# A small shudder, so a hit reads from a distance.
			var tw: Tween = n.create_tween()
			var base_pos: Vector3 = n.position
			tw.tween_property(n, "position", base_pos + Vector3(randf_range(-0.06, 0.06), 0, randf_range(-0.06, 0.06)), 0.05)
			tw.tween_property(n, "position", base_pos, 0.08)
		return s.hp <= 0.0

	func remove(s: Dictionary) -> void:
		_remove_visual(s)
		list.erase(s)
		version += 1

	## Cost of mending a structure: a share of its build cost, by how much is missing.
	func repair_cost(s: Dictionary) -> Dictionary:
		var b := BM.info(s.kind)
		var lost: float = 1.0 - float(s.hp) / maxf(1.0, float(s.hp_max))
		var out := {}
		if lost <= 0.01:
			return out
		for id in b.cost:
			out[id] = maxi(1, int(ceil(int(b.cost[id]) * lost * 0.5)))
		return out

	func repair(s: Dictionary) -> void:
		s.hp = s.hp_max
		version += 1

	# ------------------------------------------------------------------ placing (the preview)

	func ghost_begin(kind: String) -> void:
		ghost_end()
		ghost_kind = kind
		ghost = BM.make_visual(kind, 1)
		for m in BM.meshes_under(ghost, []):
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var parent = world.get("structures_root")
		if parent == null:
			parent = world.root
		parent.add_child(ghost)
		_ghost_painted = -1
		if BM.info(kind).get("wall", false):
			ghost_yaw = snappedf(ghost_yaw, PI * 0.25)

	func ghost_end() -> void:
		if ghost != null and is_instance_valid(ghost):
			ghost.queue_free()
		ghost = null
		ghost_kind = ""

	func ghost_rotate(steps: int) -> void:
		var wall: bool = BM.info(ghost_kind).get("wall", false)
		ghost_yaw = wrapf(ghost_yaw + steps * (PI * 0.25 if wall else PI / 8.0), -PI, PI)

	## Moves the preview to the spot the player aims at and decides whether it fits.
	## `afford` / `needs_ok` come from the caller (it knows the stores).
	func ghost_update(aim_x: float, aim_z: float, afford: bool, needs_why: String) -> void:
		if ghost == null:
			return
		var b := BM.info(ghost_kind)
		var wall: bool = b.get("wall", false)
		var x := snappedf(aim_x, 0.5)
		var z := snappedf(aim_z, 0.5)
		var yaw := ghost_yaw
		if wall:
			# Walls join end to end: if an end of another wall is close, start from it.
			var snapped := _snap_wall(aim_x, aim_z, yaw)
			if not snapped.is_empty():
				x = snapped.x
				z = snapped.z
				yaw = snapped.yaw
		ghost_x = x
		ghost_z = z
		var why := ""
		if needs_why != "":
			why = needs_why
		elif not _inside_home(x, z, float(b.get("len", 0.0)) * 0.5 + float(b.r)):
			why = "Only on your home ground"
		elif not _world_allows(x, z, float(b.r) if not wall else 0.4):
			why = "Not here: too steep, wet, or something is in the way"
		elif _overlaps(ghost_kind, x, z, yaw):
			why = "Something is already standing there"
		elif not afford:
			why = "Not enough materials"
		ghost_ok = why == ""
		ghost_why = why
		ghost.position = Vector3(x, _ground(x, z), z)
		ghost.rotation.y = yaw
		var paint := 1 if ghost_ok else 0
		if paint != _ghost_painted:
			_ghost_painted = paint
			for m in BM.meshes_under(ghost, []):
				m.material_override = BM.ghost_mat(ghost_ok)

	func _snap_wall(x: float, z: float, yaw: float) -> Dictionary:
		var best := {}
		var best_d := 1.4
		var half: float = float(BM.info(ghost_kind).get("len", 4.0)) * 0.5
		for s in list:
			if not BM.info(s.kind).get("wall", false):
				continue
			for e in wall_ends(s.kind, s.x, s.z, s.yaw):
				# Our near end goes on their end; we keep our own heading.
				for side in [-1.0, 1.0]:
					var cx: float = e.x + cos(yaw) * half * side
					var cz: float = e.y - sin(yaw) * half * side
					var d := Vector2(cx - x, cz - z).length()
					if d < best_d:
						best_d = d
						best = {"x": cx, "z": cz, "yaw": yaw}
		return best

	func _inside_home(x: float, z: float, r: float) -> bool:
		var h = world.get("home")
		if not (h is Dictionary):
			return true
		return Vector2(x - float(h.x), z - float(h.z)).length() + r <= float(h.radius)

	func _world_allows(x: float, z: float, r: float) -> bool:
		if world.has_method("can_build"):
			return world.can_build(x, z, r)
		return true

	func _overlaps(kind: String, x: float, z: float, yaw: float) -> bool:
		var b := BM.info(kind)
		var wall: bool = b.get("wall", false)
		for s in list:
			var sb := BM.info(s.kind)
			var swall: bool = sb.get("wall", false)
			if wall and swall:
				# Walls may meet at their ends, not cross or lie on top of each other.
				var mid_d := Vector2(s.x - x, s.z - z).length()
				if mid_d < 1.0:
					return true
				var e := wall_ends(kind, x, z, yaw)
				var f := wall_ends(s.kind, s.x, s.z, s.yaw)
				var hit = Geometry2D.segment_intersects_segment(e[0].lerp(e[1], 0.1), e[1].lerp(e[0], 0.1), f[0].lerp(f[1], 0.1), f[1].lerp(f[0], 0.1))
				if hit != null:
					return true
				continue
			if wall:
				var e := wall_ends(kind, x, z, yaw)
				var p := Geometry2D.get_closest_point_to_segment(Vector2(s.x, s.z), e[0], e[1])
				if p.distance_to(Vector2(s.x, s.z)) < float(sb.r) + float(b.r):
					return true
			elif swall:
				if _dist_to(s, x, z) < float(b.r):
					return true
			elif Vector2(s.x - x, s.z - z).length() < float(sb.r) + float(b.r) - 0.1:
				return true
		return false

	# ------------------------------------------------------------------ for COMBAT and the save

	## [{id, x, z, r, hp, kind}] for raiders to aim at.
	func public_list() -> Array:
		var out: Array = []
		for s in list:
			out.append({"id": s.id, "x": s.x, "z": s.z, "r": float(BM.info(s.kind).get("r", 1.0)) + float(BM.info(s.kind).get("len", 0.0)) * 0.5,
				"hp": s.hp, "hp_max": s.hp_max, "kind": s.kind, "wall": bool(BM.info(s.kind).get("wall", false))})
		return out

	func to_save() -> Array:
		var out: Array = []
		for s in list:
			var d := {"id": s.id, "kind": s.kind, "x": s.x, "z": s.z, "yaw": s.yaw, "hp": s.hp, "level": s.level, "open": s.open}
			if s.has("store"):
				d.store = s.store.to_save()
			out.append(d)
		return out

	func from_save(data) -> void:
		clear()
		if not (data is Array):
			return
		for d in data:
			if not (d is Dictionary) or not BM.BUILDINGS.has(str(d.get("kind", ""))):
				continue
			var s := place(str(d.kind), float(d.x), float(d.z), float(d.yaw), int(d.get("level", 1)), float(d.get("hp", -1.0)), int(d.get("id", -1)))
			if bool(d.get("open", false)) and BM.info(s.kind).get("gate", false):
				toggle_gate(s)
			if s.has("store") and d.has("store"):
				s.store.from_save(d.store)
