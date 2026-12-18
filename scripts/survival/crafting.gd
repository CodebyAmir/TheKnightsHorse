# Making things: recipes by station, and the queue that works through them.
# Use as:  const CraftM = preload("res://scripts/survival/crafting.gd")
#          var crafter = CraftM.Crafter.new()
#          crafter.enqueue("axe_stone", stores)   # pays the cost now, makes it over time
#          for done in crafter.update(dt): ...     # finished recipes, in order
#
# A Recipe is a Dictionary:
#   out      item id made (or "" for an upgrade, see apply)
#   n        how many
#   station  "hand" | "workbench" | "campfire" | "drying_rack" | "forge" | "saddler"
#   cost     {item id: count}
#   time     seconds
#   apply    (optional) an upgrade instead of an item: "bags" | "shoes" | "barding"
#   level    (with apply) what it raises the upgrade to
#   name     (with apply) what the list calls it
#   desc     (optional) one line under the name
#
# Queued crafting carries on wherever the squire goes; only starting a recipe needs the
# station close by.
extends RefCounted

const Items = preload("res://scripts/survival/items.gd")

const STATIONS := ["hand", "workbench", "campfire", "drying_rack", "forge", "saddler"]
const STATION_NAMES := {
	"hand": "By hand", "workbench": "Workbench", "campfire": "Campfire", "drying_rack": "Drying rack",
	"forge": "Forge", "saddler": "Saddler's bench",
}
## What the crafting screen says when a station is not within reach.
const STATION_NEEDS := {
	"workbench": "Stand by a workbench to start these.",
	"campfire": "Cook at a campfire.",
	"drying_rack": "Hang these on a drying rack.",
	"forge": "A forge does these.",
	"saddler": "Horse gear is made at a saddler's bench.",
}

const MAX_QUEUE := 8

const RECIPES := {
	# ------------------------------------------------------------------ by hand
	"axe_stone": {"out": "axe_stone", "n": 1, "station": "hand", "cost": {"sticks": 3, "flint": 2, "fiber": 4}, "time": 4.0},
	"pick_stone": {"out": "pick_stone", "n": 1, "station": "hand", "cost": {"sticks": 3, "stone": 3, "fiber": 4}, "time": 4.0},
	"club": {"out": "club", "n": 1, "station": "hand", "cost": {"wood": 4, "fiber": 2}, "time": 3.0},
	"torch": {"out": "torch", "n": 1, "station": "hand", "cost": {"sticks": 2, "fiber": 3}, "time": 2.0},
	"rope": {"out": "rope", "n": 1, "station": "hand", "cost": {"fiber": 6}, "time": 3.0},
	"bandage": {"out": "bandage", "n": 1, "station": "hand", "cost": {"fiber": 4, "herbs": 1}, "time": 2.5},
	"waterskin": {"out": "waterskin_empty", "n": 1, "station": "hand", "cost": {"hide": 1, "fiber": 3}, "time": 3.0},
	# ------------------------------------------------------------------ workbench
	"spear": {"out": "spear", "n": 1, "station": "workbench", "cost": {"sticks": 4, "flint": 3, "rope": 1}, "time": 5.0},
	"cloth": {"out": "cloth", "n": 1, "station": "workbench", "cost": {"fiber": 8}, "time": 4.0},
	"torch_good": {"out": "torch", "n": 2, "station": "workbench", "cost": {"sticks": 2, "resin": 1, "cloth": 1}, "time": 3.0,
		"desc": "Two proper torches: resin and cloth burn longer."},
	"shield_wood": {"out": "shield_wood", "n": 1, "station": "workbench", "cost": {"wood": 8, "rope": 1, "hide": 1}, "time": 6.0},
	"fishing_line": {"out": "fishing_line", "n": 1, "station": "workbench", "cost": {"sticks": 2, "rope": 1, "bone": 1}, "time": 3.0},
	"hide_cap": {"out": "hide_cap", "n": 1, "station": "workbench", "cost": {"hide": 2, "rope": 1}, "time": 5.0},
	"hide_vest": {"out": "hide_vest", "n": 1, "station": "workbench", "cost": {"hide": 4, "rope": 2}, "time": 8.0},
	"hide_boots": {"out": "hide_boots", "n": 1, "station": "workbench", "cost": {"hide": 2, "rope": 1}, "time": 5.0},
	"bandage_wb": {"out": "bandage", "n": 3, "station": "workbench", "cost": {"cloth": 1, "herbs": 2}, "time": 4.0,
		"desc": "Three at once, with proper cloth."},
	# ------------------------------------------------------------------ campfire
	"meat_cooked": {"out": "meat_cooked", "n": 1, "station": "campfire", "cost": {"meat_raw": 1}, "time": 6.0},
	"fish_cooked": {"out": "fish_cooked", "n": 1, "station": "campfire", "cost": {"fish_raw": 1}, "time": 5.0},
	"mushroom_roast": {"out": "mushroom_roast", "n": 1, "station": "campfire", "cost": {"mushroom": 2}, "time": 4.0},
	"stew": {"out": "stew", "n": 1, "station": "campfire", "cost": {"meat_raw": 1, "mushroom": 1, "herbs": 1}, "time": 10.0},
	"oat_mash": {"out": "oat_mash", "n": 1, "station": "campfire", "cost": {"hay": 1, "berries": 4}, "time": 6.0},
	"charcoal": {"out": "coal", "n": 1, "station": "campfire", "cost": {"wood": 3}, "time": 8.0,
		"desc": "Burn wood slowly and you get coal. Slowly."},
	# ------------------------------------------------------------------ drying rack
	"leather": {"out": "leather", "n": 1, "station": "drying_rack", "cost": {"hide": 2}, "time": 20.0},
	"hay": {"out": "hay", "n": 1, "station": "drying_rack", "cost": {"fiber": 6}, "time": 15.0},
	"jerky": {"out": "jerky", "n": 2, "station": "drying_rack", "cost": {"meat_raw": 2}, "time": 25.0},
	# ------------------------------------------------------------------ forge
	"iron": {"out": "iron", "n": 1, "station": "forge", "cost": {"iron_ore": 2, "coal": 1}, "time": 8.0},
	"axe_iron": {"out": "axe_iron", "n": 1, "station": "forge", "cost": {"iron": 3, "wood": 2, "leather": 1}, "time": 10.0},
	"pick_iron": {"out": "pick_iron", "n": 1, "station": "forge", "cost": {"iron": 3, "wood": 2, "leather": 1}, "time": 10.0},
	"sword": {"out": "sword", "n": 1, "station": "forge", "cost": {"iron": 4, "leather": 2, "wood": 1}, "time": 14.0},
	"iron_helm": {"out": "iron_helm", "n": 1, "station": "forge", "cost": {"iron": 3, "leather": 1}, "time": 10.0},
	"iron_mail": {"out": "iron_mail", "n": 1, "station": "forge", "cost": {"iron": 6, "leather": 2}, "time": 16.0},
	"iron_greaves": {"out": "iron_greaves", "n": 1, "station": "forge", "cost": {"iron": 3, "leather": 1}, "time": 10.0},
	# ------------------------------------------------------------------ saddler (Pudding's gear)
	"bags_2": {"out": "", "n": 0, "station": "saddler", "cost": {"leather": 6, "rope": 2}, "time": 12.0,
		"apply": "bags", "level": 2, "name": "Bigger saddlebags", "desc": "Eight more slots on Pudding."},
	"bags_3": {"out": "", "n": 0, "station": "saddler", "cost": {"leather": 10, "iron": 2, "rope": 2}, "time": 16.0,
		"apply": "bags", "level": 3, "name": "Panniers", "desc": "Eight more again. Pudding will sigh. Ignore the sighing."},
	"shoes": {"out": "", "n": 0, "station": "saddler", "cost": {"iron": 4}, "time": 10.0,
		"apply": "shoes", "level": 1, "name": "Horseshoes", "desc": "More wind on long rides, and sure feet on stone."},
	"barding": {"out": "", "n": 0, "station": "saddler", "cost": {"leather": 8, "iron": 6}, "time": 18.0,
		"apply": "barding", "level": 1, "name": "Barding", "desc": "Padded armour for Pudding: a third less harm."},
}


static func recipe(id: String) -> Dictionary:
	return RECIPES.get(id, {})


## What the list calls a recipe ("Stone axe", "2 Torches", "Bigger saddlebags").
static func title(id: String) -> String:
	var r: Dictionary = RECIPES.get(id, {})
	if r.is_empty():
		return id
	if r.has("name"):
		return r.name
	var n := int(r.n)
	return Items.name_of(r.out) if n <= 1 else "%d %s" % [n, Items.name_of(r.out)]


## Recipe ids for one station, in the table's order.
static func for_station(station: String) -> Array:
	var out: Array = []
	for id in RECIPES:
		if RECIPES[id].station == station:
			out.append(id)
	return out


class Crafter:
	const C = preload("res://scripts/survival/crafting.gd")
	## [{id, t, total}]: the first one is being made.
	var queue: Array = []
	var version := 0

	func busy() -> bool:
		return not queue.is_empty()

	## Pays the cost out of `stores` and queues it. Returns "" or why it could not.
	func enqueue(id: String, stores) -> String:
		var r := C.recipe(id)
		if r.is_empty():
			return "No such recipe."
		if queue.size() >= C.MAX_QUEUE:
			return "The queue is full."
		if not stores.pay(r.cost):
			return "Not enough materials."
		queue.append({"id": id, "t": 0.0, "total": float(r.time)})
		version += 1
		return ""

	## Takes the last of a queue back. Returns its cost so it can be refunded.
	func cancel(index: int) -> Dictionary:
		if index < 0 or index >= queue.size():
			return {}
		var q: Dictionary = queue[index]
		queue.remove_at(index)
		version += 1
		return C.recipe(q.id).get("cost", {})

	## Works on the front of the queue. Returns the recipe ids that finished this frame.
	func update(dt: float) -> Array:
		var done: Array = []
		var left := dt
		while not queue.is_empty() and left > 0.0:
			var q: Dictionary = queue[0]
			var need: float = q.total - q.t
			if left >= need:
				left -= need
				done.append(q.id)
				queue.remove_at(0)
				version += 1
			else:
				q.t += left
				left = 0.0
		return done

	## 0..1 along the front item.
	func progress() -> float:
		if queue.is_empty():
			return 0.0
		return clampf(queue[0].t / maxf(0.01, queue[0].total), 0.0, 1.0)

	func to_save() -> Array:
		var out: Array = []
		for q in queue:
			out.append([q.id, q.t])
		return out

	func from_save(data) -> void:
		queue = []
		if data is Array:
			for d in data:
				if d is Array and d.size() >= 2 and C.RECIPES.has(str(d[0])):
					queue.append({"id": str(d[0]), "t": float(d[1]), "total": float(C.RECIPES[str(d[0])].time)})
		version += 1
