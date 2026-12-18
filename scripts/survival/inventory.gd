# Bags and boxes: the squire's pack, Pudding's saddlebags, the chests at home.
# Use as:  const InvM = preload("res://scripts/survival/inventory.gd")
#          var pack = InvM.Store.new("pack", 24)
#          pack.add("wood", 5)   # returns how many did NOT fit
#
# A slot is null (empty) or {"id": String, "n": int}.
# The pack's first HOTBAR slots are the hotbar (keys 1..8).
extends RefCounted

const Items = preload("res://scripts/survival/items.gd")

const HOTBAR := 8


class Store:
	const I = preload("res://scripts/survival/items.gd")
	## "pack" | "bags" | "chest" (what the screens call it and how they colour it).
	var kind := "pack"
	var title := "Pack"
	var slots: Array = []
	## Bumped on every change, so screens and the HUD know when to redraw.
	var version := 0

	func _init(kind_ := "pack", n_slots := 24, title_ := "") -> void:
		kind = kind_
		title = title_ if title_ != "" else kind_.capitalize()
		resize(n_slots)

	func size() -> int:
		return slots.size()

	## Grow or shrink (a bigger saddlebag). Anything in slots that disappear is returned
	## as [[id, n], ...] so it can be dropped on the ground instead of vanishing.
	func resize(n: int) -> Array:
		var spill: Array = []
		while slots.size() > n:
			var s = slots.pop_back()
			if s != null:
				spill.append([s.id, s.n])
		while slots.size() < n:
			slots.append(null)
		version += 1
		return spill

	func get_slot(i: int):
		return slots[i] if i >= 0 and i < slots.size() else null

	func set_slot(i: int, s) -> void:
		if i < 0 or i >= slots.size():
			return
		slots[i] = null if (s == null or int(s.n) <= 0) else {"id": str(s.id), "n": int(s.n)}
		version += 1

	func count(id: String) -> int:
		var n := 0
		for s in slots:
			if s != null and s.id == id:
				n += int(s.n)
		return n

	func is_empty() -> bool:
		for s in slots:
			if s != null:
				return false
		return true

	## How many of `id` could still go in.
	func room_for(id: String) -> int:
		var stack := I.stack_of(id)
		var n := 0
		for s in slots:
			if s == null:
				n += stack
			elif s.id == id:
				n += maxi(0, stack - int(s.n))
		return n

	## Puts `n` of `id` in: topping up stacks first, then empty slots (from `first`).
	## Returns how many did not fit.
	func add(id: String, n: int, first := 0) -> int:
		if n <= 0:
			return 0
		var stack := I.stack_of(id)
		var left := n
		for i in slots.size():
			var s = slots[i]
			if s != null and s.id == id and int(s.n) < stack:
				var put := mini(left, stack - int(s.n))
				s.n = int(s.n) + put
				left -= put
				if left <= 0:
					break
		if left > 0:
			for k in slots.size():
				var i := (k + first) % slots.size()
				if slots[i] == null:
					var put := mini(left, stack)
					slots[i] = {"id": id, "n": put}
					left -= put
					if left <= 0:
						break
		if left != n:
			version += 1
		return left

	## Takes up to `n` of `id` out (from the back, so the hotbar keeps its tools).
	## Returns how many were taken.
	func remove(id: String, n: int) -> int:
		var left := n
		for i in range(slots.size() - 1, -1, -1):
			var s = slots[i]
			if s != null and s.id == id:
				var take := mini(left, int(s.n))
				s.n = int(s.n) - take
				left -= take
				if int(s.n) <= 0:
					slots[i] = null
				if left <= 0:
					break
		if left != n:
			version += 1
		return n - left

	## Takes `n` out of one slot. Returns how many came out.
	func take_from(i: int, n: int) -> int:
		var s = get_slot(i)
		if s == null:
			return 0
		var take := mini(n, int(s.n))
		s.n = int(s.n) - take
		if int(s.n) <= 0:
			slots[i] = null
		version += 1
		return take

	func weight() -> float:
		var w := 0.0
		for s in slots:
			if s != null:
				w += I.weight_of(s.id) * int(s.n)
		return w

	func used() -> int:
		var n := 0
		for s in slots:
			if s != null:
				n += 1
		return n

	## Everything in it, merged: {id: n}.
	func totals() -> Dictionary:
		var out := {}
		for s in slots:
			if s != null:
				out[s.id] = int(out.get(s.id, 0)) + int(s.n)
		return out

	func clear() -> void:
		for i in slots.size():
			slots[i] = null
		version += 1

	func to_save() -> Array:
		var out: Array = []
		for s in slots:
			out.append(null if s == null else [s.id, int(s.n)])
		return out

	func from_save(data) -> void:
		clear()
		if not (data is Array):
			return
		for i in mini(data.size(), slots.size()):
			var d = data[i]
			if d is Array and d.size() >= 2 and I.exists(str(d[0])) and int(d[1]) > 0:
				slots[i] = {"id": str(d[0]), "n": int(d[1])}
		version += 1


## Moves (or swaps, or merges) the stack in a[i] onto b[j]. `n` < 0 moves it all.
static func move(a: Store, i: int, b: Store, j: int, n := -1) -> void:
	var s = a.get_slot(i)
	if s == null or (a == b and i == j):
		return
	var amount: int = int(s.n) if n < 0 else mini(n, int(s.n))
	var t = b.get_slot(j)
	if t == null:
		b.set_slot(j, {"id": s.id, "n": amount})
		a.take_from(i, amount)
	elif t.id == s.id:
		var room := Items.stack_of(s.id) - int(t.n)
		var put := mini(room, amount)
		if put <= 0:
			return
		t.n = int(t.n) + put
		b.version += 1
		a.take_from(i, put)
	elif amount == int(s.n):
		# Different things: swap the two slots.
		var keep = {"id": t.id, "n": t.n}
		b.set_slot(j, {"id": s.id, "n": s.n})
		a.set_slot(i, keep)


## Sends the whole stack in a[i] into container b wherever it fits. Returns how many moved.
static func quick_move(a: Store, i: int, b: Store) -> int:
	var s = a.get_slot(i)
	if s == null:
		return 0
	var id: String = s.id
	var n: int = int(s.n)
	var left: int = b.add(id, n)
	if left < n:
		a.take_from(i, n - left)
	return n - left


## Several containers read as one: costs come from the pack, then the saddlebags, then the
## chests at home (whichever are within reach when it is asked).
class Stores:
	var list: Array = []

	func _init(containers: Array) -> void:
		list = containers

	func count(id: String) -> int:
		var n := 0
		for c in list:
			n += c.count(id)
		return n

	## {id: n} all met?
	func has_all(cost: Dictionary) -> bool:
		for id in cost:
			if count(id) < int(cost[id]):
				return false
		return true

	## What is still missing: {id: n short}.
	func missing(cost: Dictionary) -> Dictionary:
		var out := {}
		for id in cost:
			var short := int(cost[id]) - count(id)
			if short > 0:
				out[id] = short
		return out

	## Takes the whole cost, or nothing. Returns true if it was paid.
	func pay(cost: Dictionary) -> bool:
		if not has_all(cost):
			return false
		for id in cost:
			var left := int(cost[id])
			for c in list:
				if left <= 0:
					break
				left -= c.remove(id, left)
		return true


## "3 Wood, 2 Stone" (in the order given).
static func cost_text(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for id in cost:
		parts.append("%d %s" % [int(cost[id]), Items.name_of(id)])
	return ", ".join(parts)
