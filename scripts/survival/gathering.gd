# Taking things from the land: what each tree, rock and bush gives, how it runs out and
# grows back, and the things lying on the ground waiting to be picked up.
# Use as:  const GatherM = preload("res://scripts/survival/gathering.gd")
#          var gather = GatherM.Gatherer.new(world, give)   # give: Callable(id, n, at: Vector3)
#          gather.hit(node_id, "axe", 1)       # a swing landed (COMBAT, via ev.on_node_hit)
#          gather.by_hand(node_id)            # E on a bush (SYSTEMS)
#          gather.update(dt)                  # regrowth
#
# A Yield (YIELDS below) is a Dictionary:
#   tool     what it wants swung at it ("axe" | "pick"), or "" for hand-only plants
#   power    the least tool power that works (giant trees want iron)
#   hp       how many points of damage before it is used up (stone tools do 1 a hit, iron 2)
#   hit      [[item, n per point of damage, chance]]: what each point gives
#   last     [[item, n, chance]]: the bonus when it goes over / runs out
#   hand     [[item, min, max, chance]]: what picking it by hand gives (all at once)
#   pry      (rocks) what prying loose by hand gives, a few times per rock
#   after    state once used up: "felled" (trees: a trunk on the ground, then a stump),
#            "stump" (picked bare), "gone" (removed)
#   regrow   seconds until it is back
extends RefCounted

const Items = preload("res://scripts/survival/items.gd")
const B = preload("res://scripts/gfx/build.gd")

const YIELDS := {
	"tree_oak": {"tool": "axe", "power": 1, "hp": 6, "hit": [["wood", 2, 1.0], ["sticks", 1, 0.25]], "last": [["wood", 4, 1.0], ["sticks", 2, 1.0]],
		"after": "felled", "regrow": 600.0},
	"tree_birch": {"tool": "axe", "power": 1, "hp": 5, "hit": [["wood", 2, 1.0], ["sticks", 1, 0.4]], "last": [["wood", 3, 1.0], ["sticks", 3, 1.0]],
		"after": "felled", "regrow": 540.0},
	"tree_pine": {"tool": "axe", "power": 1, "hp": 6, "hit": [["wood", 2, 1.0], ["resin", 1, 0.35]], "last": [["wood", 4, 1.0], ["resin", 1, 1.0]],
		"after": "felled", "regrow": 600.0},
	"tree_dead": {"tool": "axe", "power": 1, "hp": 3, "hit": [["wood", 1, 1.0], ["sticks", 1, 0.8]], "last": [["sticks", 3, 1.0]],
		"after": "felled", "regrow": 480.0},
	"tree_giant": {"tool": "axe", "power": 2, "hp": 14, "hit": [["hardwood", 1, 1.0], ["wood", 1, 0.5], ["resin", 1, 0.3]], "last": [["hardwood", 4, 1.0], ["resin", 2, 1.0]],
		"after": "felled", "regrow": 1200.0},
	"fruit_tree": {"tool": "", "hand": [["fruit", 2, 3, 1.0], ["sticks", 1, 1, 0.3]], "after": "stump", "regrow": 420.0},
	"bush_berry": {"tool": "", "hand": [["berries", 3, 5, 1.0], ["fiber", 1, 1, 0.4]], "after": "stump", "regrow": 300.0},
	"plant_fiber": {"tool": "", "hand": [["fiber", 3, 5, 1.0]], "after": "gone", "regrow": 240.0},
	"herb": {"tool": "", "hand": [["herbs", 1, 2, 1.0]], "after": "gone", "regrow": 300.0},
	"mushroom": {"tool": "", "hand": [["mushroom", 1, 3, 1.0]], "after": "gone", "regrow": 360.0},
	"sticks": {"tool": "", "hand": [["sticks", 2, 4, 1.0]], "after": "gone", "regrow": 200.0},
	"clay": {"tool": "pick", "power": 1, "hp": 3, "hit": [["clay", 2, 1.0]], "last": [["clay", 1, 1.0]], "hand": [["clay", 2, 3, 1.0]], "after": "gone", "regrow": 300.0},
	"rock_stone": {"tool": "pick", "power": 1, "hp": 8, "hit": [["stone", 2, 1.0], ["flint", 1, 0.12]], "last": [["stone", 3, 1.0]],
		"pry": ["stone", 1], "after": "gone", "regrow": 480.0},
	"rock_flint": {"tool": "pick", "power": 1, "hp": 6, "hit": [["flint", 2, 1.0], ["stone", 1, 0.5]], "last": [["flint", 2, 1.0]],
		"pry": ["flint", 1], "after": "gone", "regrow": 480.0},
	"rock_iron": {"tool": "pick", "power": 1, "hp": 8, "hit": [["iron_ore", 1, 1.0], ["stone", 1, 0.5]], "last": [["iron_ore", 2, 1.0]],
		"after": "gone", "regrow": 720.0},
	"rock_coal": {"tool": "pick", "power": 1, "hp": 6, "hit": [["coal", 2, 1.0], ["stone", 1, 0.3]], "last": [["coal", 2, 1.0]],
		"after": "gone", "regrow": 600.0},
}

## How long a felled trunk lies before it is a stump.
const FELLED_SECONDS := 25.0
## How many loose stones one rock gives by hand.
const PRY_MAX := 3
## Things left on the ground vanish after this long (not the squire's own pack).
const PICKUP_LIFE := 900.0

## Words for the prompt: "E  Pick berries".
const HAND_VERB := {
	"bush_berry": "Pick berries", "plant_fiber": "Pull fibre", "herb": "Gather herbs", "mushroom": "Pick mushrooms",
	"sticks": "Gather sticks", "clay": "Dig clay", "fruit_tree": "Pick sunfruit", "rock_stone": "Pry loose a stone",
	"rock_flint": "Pry loose some flint",
}
const NODE_NAMES := {
	"tree_oak": "Oak", "tree_birch": "Birch", "tree_pine": "Pine", "tree_dead": "Dead tree", "tree_giant": "Giant tree",
	"fruit_tree": "Sunfruit tree", "bush_berry": "Berry bush", "plant_fiber": "Fibre plant", "herb": "Herbs",
	"mushroom": "Mushrooms", "sticks": "Fallen sticks", "clay": "Clay bank", "rock_stone": "Boulder",
	"rock_flint": "Flint rock", "rock_iron": "Iron vein", "rock_coal": "Coal seam",
}


static func yield_of(kind: String) -> Dictionary:
	return YIELDS.get(kind, {})


## Can it be gathered by hand (E)?
static func hand_ok(kind: String) -> bool:
	var y := yield_of(kind)
	return y.has("hand") or y.has("pry")


static func tool_name(tool: String) -> String:
	match tool:
		"axe": return "an axe"
		"pick": return "a pick"
	return "a tool"


## A thing lying on the ground: an item, or the squire's dropped pack.
class Pickup:
	var id := ""
	var n := 0
	var pos := Vector3.ZERO
	var node: Node3D
	var age := 0.0
	## The dropped pack: [[id, n], ...] (null for a plain pickup).
	var sack = null
	var bob := 0.0


class Gatherer:
	const G = preload("res://scripts/survival/gathering.gd")
	const I = preload("res://scripts/survival/items.gd")
	const BB = preload("res://scripts/gfx/build.gd")

	var world
	## Callable(id: String, n: int, at: Vector3) -> int: gives items to the squire (what
	## does not fit drops to the ground). Returns how many reached the pack.
	var give: Callable
	## Callable(text: String, kind: String) for feedback.
	var toast: Callable
	## node id -> {hp, state, t, pried}: everything that is not as the world made it.
	var nodes := {}
	var pickups: Array = []
	var _carry := {}  # fractional yields carried between hits, per node and item
	var _told_t := 0.0
	var parent: Node3D

	func _init(world_, give_: Callable, toast_: Callable) -> void:
		world = world_
		give = give_
		toast = toast_

	func clear() -> void:
		for id in nodes:
			if nodes[id].state != "full":
				world.set_node_state(id, "full")
		nodes = {}
		for p in pickups:
			if p.node != null and is_instance_valid(p.node):
				p.node.queue_free()
		pickups = []
		_carry = {}

	func _rec(id) -> Dictionary:
		if not nodes.has(id):
			var n: Dictionary = world.node(id)
			var y := G.yield_of(str(n.get("kind", "")))
			nodes[id] = {"hp": float(y.get("hp", 1)), "state": str(n.get("state", "full")), "t": 0.0, "pried": 0}
		return nodes[id]

	func state_of(id) -> String:
		if nodes.has(id):
			return nodes[id].state
		return str(world.node(id).get("state", "full"))

	func _roll(list: Array, scale: float, key: String) -> Dictionary:
		# [[item, n, chance]] -> {item: n}, carrying fractions from hit to hit.
		var out := {}
		for e in list:
			if randf() > float(e[2]):
				continue
			var ck := key + str(e[0])
			var v: float = float(e[1]) * scale + float(_carry.get(ck, 0.0))
			var whole := int(floor(v))
			_carry[ck] = v - whole
			if whole > 0:
				out[e[0]] = int(out.get(e[0], 0)) + whole
		return out

	func _give_all(got: Dictionary, at: Vector3) -> void:
		for id in got:
			give.call(id, int(got[id]), at)

	## A tool swing reached a resource node. Returns what it gave ({} for nothing).
	func hit(node_id, tool_kind: String, power: int) -> Dictionary:
		var n: Dictionary = world.node(node_id)
		if n.is_empty():
			return {}
		var kind := str(n.kind)
		var y := G.yield_of(kind)
		var r := _rec(node_id)
		if r.state != "full":
			return {}
		var at := Vector3(float(n.x), float(n.get("y", world.height(n.x, n.z))) + 1.0, float(n.z))
		if y.get("tool", "") == "":
			# A plant struck by anything: as good as picking it.
			return by_hand(node_id)
		if tool_kind != y.tool:
			_tell("That wants %s." % G.tool_name(y.tool))
			return {}
		if power < int(y.get("power", 1)):
			_tell("Too tough for stone. It wants iron.")
			return {}
		var dmg := float(maxi(1, power))
		var bonus := 1.25 if power >= 2 else 1.0
		dmg = minf(dmg, r.hp)
		r.hp -= dmg
		var got := _roll(y.hit, dmg * bonus, str(node_id))
		if r.hp <= 0.0:
			var last := _roll(y.get("last", []), 1.0, str(node_id) + "L")
			for id in last:
				got[id] = int(got.get(id, 0)) + int(last[id])
			_deplete(node_id, y)
		_give_all(got, at)
		return got

	## E on a plant (or prying a stone off a rock). Returns what it gave.
	func by_hand(node_id) -> Dictionary:
		var n: Dictionary = world.node(node_id)
		if n.is_empty():
			return {}
		var y := G.yield_of(str(n.kind))
		var r := _rec(node_id)
		if r.state != "full":
			return {}
		var at := Vector3(float(n.x), float(n.get("y", world.height(n.x, n.z))) + 0.6, float(n.z))
		var got := {}
		if y.has("hand"):
			for e in y.hand:
				if randf() <= float(e[3]):
					got[e[0]] = int(got.get(e[0], 0)) + randi_range(int(e[1]), int(e[2]))
			_deplete(node_id, y)
		elif y.has("pry"):
			if int(r.pried) >= G.PRY_MAX:
				_tell("No more loose bits here. A pick would do it.")
				return {}
			r.pried = int(r.pried) + 1
			got[y.pry[0]] = int(y.pry[1])
		else:
			_tell("That wants %s." % G.tool_name(str(y.get("tool", ""))))
			return {}
		_give_all(got, at)
		return got

	func _deplete(node_id, y: Dictionary) -> void:
		var r := _rec(node_id)
		var after: String = y.get("after", "gone")
		r.state = after
		r.t = G.FELLED_SECONDS if after == "felled" else float(y.get("regrow", 300.0))
		world.set_node_state(node_id, after)

	func _tell(text: String) -> void:
		if _told_t <= 0.0:
			toast.call(text, "info")
			_told_t = 2.5

	## Called by the world when it brings a node back by itself (not used for our timers).
	func on_regrow(node_id) -> void:
		nodes.erase(node_id)

	func update(dt: float) -> void:
		_told_t = maxf(0.0, _told_t - dt)
		var back: Array = []
		for id in nodes:
			var r: Dictionary = nodes[id]
			if r.state == "full":
				continue
			r.t -= dt
			if r.t <= 0.0:
				if r.state == "felled":
					var y := G.yield_of(str(world.node(id).get("kind", "")))
					r.state = "stump"
					r.t = float(y.get("regrow", 600.0)) - G.FELLED_SECONDS
					world.set_node_state(id, "stump")
				else:
					back.append(id)
		for id in back:
			nodes.erase(id)
			world.set_node_state(id, "full")
		# Things on the ground bob, glint, and eventually go.
		for i in range(pickups.size() - 1, -1, -1):
			var p: Pickup = pickups[i]
			p.age += dt
			p.bob += dt
			if p.node != null and is_instance_valid(p.node):
				p.node.position.y = p.pos.y + 0.12 + sin(p.bob * 2.2) * 0.05
				p.node.rotation.y += dt * 0.8
			if p.sack == null and p.age > G.PICKUP_LIFE:
				remove_pickup(p)

	# ------------------------------------------------------------------ things on the ground

	func drop(id: String, n: int, at: Vector3) -> Pickup:
		# Merge with a pile of the same thing right there.
		for p in pickups:
			if p.sack == null and p.id == id and p.pos.distance_to(at) < 1.2 and p.n + n <= I.stack_of(id) * 3:
				p.n += n
				p.age = 0.0
				return p
		var p := G.Pickup.new()
		p.id = id
		p.n = n
		p.bob = randf() * 6.0
		var a := randf() * TAU
		var off := Vector3(cos(a), 0, sin(a)) * randf_range(0.2, 0.7)
		var x := at.x + off.x
		var z := at.z + off.z
		p.pos = Vector3(x, _ground(x, z, at.y), z)
		p.node = _pickup_mesh(id)
		_parent().add_child(p.node)
		p.node.position = p.pos
		pickups.append(p)
		return p

	## The squire's pack, left where they fell.
	func drop_sack(contents: Array, at: Vector3) -> Pickup:
		var p := G.Pickup.new()
		p.id = "sack"
		p.n = contents.size()
		p.sack = contents
		p.pos = Vector3(at.x, _ground(at.x, at.z, at.y), at.z)
		p.node = _sack_mesh()
		_parent().add_child(p.node)
		p.node.position = p.pos
		pickups.append(p)
		return p

	func remove_pickup(p: Pickup) -> void:
		if p.node != null and is_instance_valid(p.node):
			p.node.queue_free()
		pickups.erase(p)

	func nearest_pickup(at: Vector3, reach: float) -> Pickup:
		var best: Pickup = null
		var best_d := reach
		for p in pickups:
			var d := Vector2(p.pos.x - at.x, p.pos.z - at.z).length()
			if d < best_d and absf(p.pos.y - at.y) < 2.5:
				best_d = d
				best = p
		return best

	func sacks() -> Array:
		var out: Array = []
		for p in pickups:
			if p.sack != null:
				out.append(p)
		return out

	func _ground(x: float, z: float, y_hint: float) -> float:
		if world.has_method("ground_at"):
			return world.ground_at(x, z, y_hint + 1.0)
		return world.height(x, z)

	func _parent() -> Node3D:
		if parent != null:
			return parent
		var p = world.get("structures_root")
		return p if p != null else world.root

	## A little bundle in the item's colour: logs for wood, a stone for stone, a pouch for the rest.
	func _pickup_mesh(id: String) -> Node3D:
		var it := I.get_item(id)
		var root := Node3D.new()
		root.name = "pickup_" + id
		var m := BB.mat(int(it.col))
		match str(it.icon):
			"log", "sticks":
				for i in 3:
					var l := BB.cyl(0.07, 0.07, 0.5, m, (i - 1) * 0.15, 0.07 + (0.1 if i == 1 else 0.0), 0, 6)
					l.rotation.x = PI * 0.5
					root.add_child(l)
			"rock", "flint", "ore", "coal", "clay", "ingot":
				root.add_child(BB.ball(0.16, m, 0, 0.1, 0, 6, 4))
				root.add_child(BB.ball(0.11, m, 0.16, 0.07, 0.08, 6, 4))
			_:
				root.add_child(BB.ball(0.17, BB.mat(0x8a6a42), 0, 0.14, 0, 7, 5))
				root.add_child(BB.ball(0.09, m, 0, 0.3, 0, 6, 4))
		for c in root.get_children():
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return root

	func _sack_mesh() -> Node3D:
		var root := Node3D.new()
		root.name = "sack"
		root.add_child(BB.ball(0.34, BB.mat(0x9a7a4a), 0, 0.3, 0, 9, 7))
		root.add_child(BB.cyl(0.1, 0.16, 0.18, BB.mat(0x7a5a32), 0, 0.66, 0, 7))
		root.add_child(BB.box(0.5, 0.04, 0.06, BB.mat(0x8c2f39), 0, 0.56, 0.2))
		# A pale glow so it can be found at night.
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.85, 0.5)
		l.light_energy = 0.6
		l.omni_range = 3.0
		l.position.y = 0.9
		root.add_child(l)
		return root

	func to_save() -> Dictionary:
		var ns := {}
		for id in nodes:
			var r: Dictionary = nodes[id]
			if r.state != "full" or r.hp < float(G.yield_of(str(world.node(id).get("kind", ""))).get("hp", 1)) or int(r.pried) > 0:
				ns[str(id)] = [r.state, r.t, r.hp, r.pried]
		var ps: Array = []
		for p in pickups:
			ps.append({"id": p.id, "n": p.n, "x": p.pos.x, "y": p.pos.y, "z": p.pos.z, "age": p.age, "sack": p.sack})
		return {"nodes": ns, "pickups": ps}

	func from_save(data) -> void:
		clear()
		if not (data is Dictionary):
			return
		var ns = data.get("nodes", {})
		if ns is Dictionary:
			for k in ns:
				var v = ns[k]
				# Node ids are whatever the world uses; JSON turned them into strings.
				var id = int(k) if str(k).is_valid_int() else k
				if world.node(id).is_empty() or not (v is Array) or v.size() < 4:
					continue
				nodes[id] = {"state": str(v[0]), "t": float(v[1]), "hp": float(v[2]), "pried": int(v[3])}
				if str(v[0]) != "full":
					world.set_node_state(id, str(v[0]))
		var ps = data.get("pickups", [])
		if ps is Array:
			for d in ps:
				if not (d is Dictionary):
					continue
				var at := Vector3(float(d.x), float(d.y), float(d.z))
				if d.get("sack") != null:
					var p := drop_sack(d.sack, at)
					p.pos = at
					p.node.position = at
				elif I.exists(str(d.id)):
					var p := drop(str(d.id), int(d.n), at)
					p.age = float(d.get("age", 0.0))
