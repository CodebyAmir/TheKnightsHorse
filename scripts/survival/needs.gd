# Hunger, thirst, and what they do to health; Pudding's appetite; the weight on your back.
# Use as:  const NeedsM = preload("res://scripts/survival/needs.gd")
#          var needs = NeedsM.Needs.new()
#          needs.update(dt, hero, ctx)     # ctx: see update()
#          needs.eat("meat_cooked", hero)  # -> text for a toast
#
# Everything here is 0..100 where 100 is good (fed, watered). The squire's values are
# also mirrored into hero.vitals as "hunger" / "thirst" so other modules can read them.
extends RefCounted

const Items = preload("res://scripts/survival/items.gd")

## Seconds for a full belly to empty, and a full waterskin's worth of thirst to come back.
const HUNGER_SECONDS := 2400.0
const THIRST_SECONDS := 1700.0
const HORSE_HUNGER_SECONDS := 3000.0
## Health back per second when fed and watered (twice that while "well fed").
const REGEN := 0.22
const STARVE := 0.6
const PARCHED := 0.9
## Kilograms the squire carries without noticing; past CARRY_HEAVY they crawl.
const CARRY_EASY := 30.0
const CARRY_HEAVY := 55.0


class Needs:
	const N = preload("res://scripts/survival/needs.gd")
	const I = preload("res://scripts/survival/items.gd")

	var hunger := 100.0
	var thirst := 100.0
	## Seconds of "well fed" left (from cooked food).
	var fed_t := 0.0
	## Health still to come from a bandage or herbs, and how fast.
	var heal_left := 0.0
	var horse_hunger := 100.0
	## 0 easy .. 1 crawling: how loaded the pack is.
	var load := 0.0
	var _warned := {}
	## Callable(text, kind) for warnings.
	var toast: Callable
	var _base_stamina_max := -1.0
	var _base_horse_stamina_max := -1.0

	func reset() -> void:
		hunger = 100.0
		thirst = 100.0
		fed_t = 0.0
		heal_left = 0.0
		horse_hunger = 100.0
		_warned = {}

	## ctx: {exertion: 0..2 (sprinting, fighting, swimming), pack_kg, grazing: bool,
	##       horse_moving: 0..1, stable_level (0 when Pudding is not in the stable),
	##       shoes: int, barding: int}
	func update(dt: float, hero, ctx: Dictionary) -> void:
		var v: Dictionary = hero.vitals
		var ex: float = 1.0 + 0.6 * clampf(float(ctx.get("exertion", 0.0)), 0.0, 2.0)
		hunger = maxf(0.0, hunger - dt * 100.0 / N.HUNGER_SECONDS * ex)
		thirst = maxf(0.0, thirst - dt * 100.0 / N.THIRST_SECONDS * ex)
		fed_t = maxf(0.0, fed_t - dt)

		# Health: back slowly when fed and watered, away when starving or parched.
		var hp: float = float(v.get("health", 100.0))
		var hp_max: float = float(v.get("health_max", 100.0))
		var alive := hp > 0.0
		if alive:
			if hunger > 40.0 and thirst > 40.0:
				hp += dt * N.REGEN * (2.5 if fed_t > 0.0 else 1.0)
			if heal_left > 0.0:
				var h := minf(heal_left, dt * 6.0)
				heal_left -= h
				hp += h
			if hunger <= 0.0:
				hp -= dt * N.STARVE
			if thirst <= 0.0:
				hp -= dt * N.PARCHED
			v.health = clampf(hp, 0.0, hp_max)
		v.hunger = hunger
		v.thirst = thirst

		# Stamina runs short on an empty stomach.
		if v.has("stamina_max"):
			if _base_stamina_max < 0.0:
				_base_stamina_max = float(v.stamina_max)
			var k := 0.7 if (hunger < 15.0 or thirst < 15.0) else 1.0
			v.stamina_max = _base_stamina_max * k
			v.stamina = minf(float(v.get("stamina", 0.0)), v.stamina_max)

		# The weight on your back.
		var kg: float = float(ctx.get("pack_kg", 0.0))
		load = clampf((kg - N.CARRY_EASY) / (N.CARRY_HEAVY - N.CARRY_EASY), 0.0, 1.0) if kg > N.CARRY_EASY else 0.0
		var mult := 1.0 if kg <= N.CARRY_EASY else lerpf(0.72, 0.45, load)
		if "speed_mult" in hero:
			hero.speed_mult = mult
		v.carry = kg
		v.overloaded = kg > N.CARRY_EASY

		_update_horse(dt, hero, ctx)
		_warnings()

	func _update_horse(dt: float, hero, ctx: Dictionary) -> void:
		var m = hero.get("mount")
		if m == null:
			return
		var moving: float = clampf(float(ctx.get("horse_moving", 0.0)), 0.0, 2.0)
		horse_hunger = maxf(0.0, horse_hunger - dt * 100.0 / N.HORSE_HUNGER_SECONDS * (1.0 + moving))
		if ctx.get("grazing", false):
			horse_hunger = minf(100.0, horse_hunger + dt * 0.45)
		var stable: int = int(ctx.get("stable_level", 0))
		if stable >= 2:
			horse_hunger = minf(100.0, horse_hunger + dt * 0.35)  # the feed trough
		var hv = m.get("vitals")
		if not (hv is Dictionary):
			return
		hv.hunger = horse_hunger
		if hv.has("stamina_max"):
			if _base_horse_stamina_max < 0.0:
				_base_horse_stamina_max = float(hv.stamina_max)
			var k := 1.0 + 0.1 * int(ctx.get("home_stable", 0)) + (0.15 if int(ctx.get("shoes", 0)) > 0 else 0.0)
			if horse_hunger < 25.0:
				k *= 0.6
			hv.stamina_max = _base_horse_stamina_max * k
			if stable >= 1:
				hv.stamina = minf(hv.stamina_max, float(hv.get("stamina", 0.0)) + dt * 12.0)
			hv.stamina = minf(float(hv.get("stamina", 0.0)), hv.stamina_max)
		hv.armor = 0.33 if int(ctx.get("barding", 0)) > 0 else 0.0
		# A stabled horse mends.
		if stable >= 1 and hv.has("health"):
			hv.health = minf(float(hv.get("health_max", 100.0)), float(hv.health) + dt * 1.5)

	func _warnings() -> void:
		_warn("hungry", hunger < 25.0, "You are getting hungry.", hunger > 35.0)
		_warn("starving", hunger <= 0.0, "Starving: you are losing health. Eat something.", hunger > 5.0)
		_warn("thirsty", thirst < 25.0, "You are thirsty. Drink at a river, or from your waterskin.", thirst > 35.0)
		_warn("parched", thirst <= 0.0, "Parched: you are losing health. Find water.", thirst > 5.0)
		_warn("horse_hungry", horse_hunger < 20.0, "Pudding is hungry and tires quickly. Leave Pudding to graze, or feed hay.", horse_hunger > 35.0)

	func _warn(id: String, on: bool, text: String, off: bool) -> void:
		if on and not _warned.get(id, false):
			_warned[id] = true
			if toast.is_valid():
				toast.call(text, "bad")
		elif off:
			_warned[id] = false

	## Eats or drinks an item. Returns a line for the toast ("" if it did nothing).
	func eat(id: String, hero) -> String:
		var it := I.get_item(id)
		var f: Dictionary = it.get("food", {})
		if f.is_empty():
			return ""
		hunger = clampf(hunger + float(f.get("hunger", 0.0)), 0.0, 100.0)
		thirst = clampf(thirst + float(f.get("thirst", 0.0)), 0.0, 100.0)
		var h: float = float(f.get("health", 0.0))
		var v: Dictionary = hero.vitals
		if h > 0.0:
			heal_left += h
		elif h < 0.0:
			v.health = maxf(1.0, float(v.get("health", 100.0)) + h)
		if f.has("regen"):
			fed_t = maxf(fed_t, float(f.regen))
		var bits: Array[String] = []
		if f.has("hunger") and float(f.hunger) > 0.0:
			bits.append("+%d food" % int(f.hunger))
		if f.has("thirst") and float(f.thirst) > 0.0:
			bits.append("+%d water" % int(f.thirst))
		if h > 0.0:
			bits.append("+%d health" % int(h))
		if h < 0.0:
			bits.append("%d health" % int(h))
		if f.has("regen"):
			bits.append("well fed")
		return "%s · %s" % [it.name, ", ".join(bits)]

	## A drink of water from a river, pond or well.
	func drink(amount := 30.0) -> void:
		thirst = minf(100.0, thirst + amount)

	## Feeds Pudding. Returns a line for the toast ("" if he will not eat it).
	func feed_horse(id: String, hero) -> String:
		var it := I.get_item(id)
		var f: Dictionary = it.get("horse", {})
		if f.is_empty():
			return ""
		horse_hunger = minf(100.0, horse_hunger + float(f.get("hunger", 0.0)))
		var m = hero.get("mount")
		if m != null and m.get("vitals") is Dictionary:
			var hv: Dictionary = m.vitals
			hv.stamina = minf(float(hv.get("stamina_max", 100.0)), float(hv.get("stamina", 0.0)) + float(f.get("stamina", 0.0)))
		return "Pudding ate the %s" % it.name.to_lower()

	func to_save() -> Dictionary:
		return {"hunger": hunger, "thirst": thirst, "fed_t": fed_t, "heal_left": heal_left, "horse_hunger": horse_hunger}

	func from_save(d) -> void:
		if not (d is Dictionary):
			return
		hunger = float(d.get("hunger", 100.0))
		thirst = float(d.get("thirst", 100.0))
		fed_t = float(d.get("fed_t", 0.0))
		heal_left = float(d.get("heal_left", 0.0))
		horse_hunger = float(d.get("horse_hunger", 100.0))
