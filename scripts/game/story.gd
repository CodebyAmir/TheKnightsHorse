# What happens along the road: Sir Osric's urges, the things he mistakes for
# monsters, and the quiet work of keeping him alive while he takes the credit.
# Use as:  const StoryM = preload("res://scripts/game/story.gd")   StoryM.Story.new(game)
extends RefCounted

const LinesM = preload("res://scripts/game/lines.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const M = preload("res://scripts/core/mathx.gd")

const LINES = LinesM.LINES
const WINDMILL = TerrainM.WINDMILL
const FORD_X = TerrainM.FORD_X

# Step: "wait" | "active" | "done"


class Story:
	var _g  # the Game

	# Tutorial.
	var moved := 0.0
	var start_x := 0.0
	var start_z := 0.0
	var hint_t := 0.0
	var gate_step := "wait"
	var told_gallop := false
	var told_eat := false
	var told_tug := false
	var told_whinny := false
	var told_buck := false
	var told_look := false

	var chickens := "wait"
	var scattered := 0
	var windmill := "wait"
	var windmill_hint_t := 0.0
	var river := "wait"
	var saw_gap := false
	var wet_boots := false
	var used_bridge := false
	var used_ford := false
	## How close Sir Osric is to going under, 0..1 (he fills up while the horse swims).
	var sink := 0.0
	## Seconds swum with him aboard on this crossing, and whether he went in.
	var swam := 0.0
	var sink_said := 0
	var told_swim := false
	var bandits := "wait"
	var bandit_hint_t := 0.0
	var bandit_down := 0
	var told_stun := false
	var finale_started := false
	var idle_t := 20.0
	var glory_talk_t := 40.0
	var village_cheer := false

	func _init(g) -> void:
		_g = g

	func _done(checkpoint: int, i: int) -> String:
		return "done" if checkpoint >= i else "wait"

	func _urge_is(id: String) -> bool:
		return _g.urge != null and _g.urge.id == id

	## Skip everything that happens before a checkpoint.
	func reset(checkpoint: int) -> void:
		moved = 0.0
		start_x = _g.player.x
		start_z = _g.player.z
		hint_t = 0.0
		gate_step = "done" if checkpoint >= 1 else "wait"
		told_gallop = checkpoint >= 1
		told_eat = checkpoint >= 1
		told_look = checkpoint >= 1
		told_tug = checkpoint >= 2
		told_buck = checkpoint >= 2
		chickens = _done(checkpoint, 1)
		scattered = 0
		windmill = _done(checkpoint, 2)
		windmill_hint_t = 0.0
		river = _done(checkpoint, 3)
		used_bridge = false
		used_ford = false
		sink = 0.0
		swam = 0.0
		sink_said = 0
		bandits = _done(checkpoint, 4)
		bandit_hint_t = 0.0
		bandit_down = 0
		finale_started = false
		village_cheer = false
		idle_t = 18.0
		if checkpoint >= 4:
			for b in _g.level.bandits:
				b.state = "gone"
				b.root.visible = false
			_g.level.break_barricade()
		if checkpoint >= 1:
			_g.level.open_gate(-1)

	# ------------------------------------------------------------------ per-frame

	func update(dt: float) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		var hints: bool = Settings.values.hints
		hint_t += dt

		tutorial(dt, hints)
		checkpoints()
		chicken_encounter(dt)
		windmill_encounter(dt, hints)
		river_encounter(dt)
		bandit_encounter(dt, hints)

		# --- Lower Puddle
		if p.z > 462 and not village_cheer:
			village_cheer = true
			for v in lv.villagers:
				v.mood = "wave" if randf() < 0.5 else "cheer"
				v.watch = p
			g.set_objective("Present Sir Osric to the village")
		if not finale_started and g.knight.mounted() and M.hypot(p.x - lv.finish.x, p.z - lv.finish.z) < lv.finish.r:
			finale_started = true
			g.finale()

		# --- small talk when the road is quiet
		if g.urge == null and g.dialogue.quiet > 6 and g.knight.mounted():
			idle_t -= dt
			if idle_t <= 0:
				idle_t = 24 + randf() * 16
				g.dialogue.say_one(LINES.idle, 0)
			glory_talk_t -= dt
			if glory_talk_t <= 0:
				glory_talk_t = 55 + randf() * 30
				if g.glory < 25:
					g.dialogue.say_one(LINES.low_glory, 0)
				elif g.glory > 80:
					g.dialogue.say_one(LINES.high_glory, 0)

	func tutorial(dt: float, hints: bool) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		moved = maxf(moved, M.hypot(p.x - start_x, p.z - start_z))

		if hints:
			if gate_step == "wait" and moved < 4:
				g.hud.hint("move", "[b]L-stick[/b] to move. You are the horse. He is just sitting there." if Controls.device == "pad" else "[b]%s[/b] to walk on, [b]%s[/b] and [b]%s[/b] to turn. You are the horse. He is just sitting there." % [Controls.label("forward"), Controls.label("left"), Controls.label("right")])
			elif not told_look and gate_step == "wait" and moved < 12:
				g.hud.hint("look", "[b]R-stick[/b] to look around." if Controls.device == "pad" else "Drag with the [b]left mouse button[/b] to look around, or with the [b]right[/b] one to steer. Scroll to zoom.")
			elif gate_step == "active":
				g.hud.hint("gate", "The gate is shut. [b]%s[/b] to kick it open, or [b]%s[/b] to jump the fence." % [Controls.label("kick"), Controls.label("jump")])
			else:
				g.hud.hint("move", null)
		if moved >= 12:
			told_look = true

		# The paddock gate: kick it or jump the fence.
		if gate_step == "wait" and p.z > 12 and absf(p.x) < 10:
			gate_step = "active"
			g.dialogue.say(LINES.gate_seen, 1)
		if gate_step == "active":
			if lv.gate.open:
				gate_step = "done"
				g.hud.hint("gate", null)
			elif p.z > 23.6 or absf(p.x) > 16 or p.z < -19:
				gate_step = "done"
				g.hud.hint("gate", null)
				g.deed("fence")
				g.add_glory(5, "Leapt the fence")
				g.dialogue.say(LINES.fence_jumped, 1)
		if gate_step == "done" and not told_gallop and p.z > 30:
			told_gallop = true
			if hints:
				g.hud.hint("gallop", "Hold [b]%s[/b] to gallop. It burns stamina: the horseshoe bar. Apples bring it back." % Controls.label("gallop"), 9)
		if not told_eat and gate_step != "active":
			var it = p.nearest_interactable()
			if it != null and hints:
				told_eat = true
				g.hud.hint("eat", "[b]%s[/b] to eat. Sir Osric disapproves. Eat anyway." % Controls.label("interact"), 7)
		if g.urge != null and not told_tug and hints:
			told_tug = true
			g.hud.hint("tug", "Sir Osric is [b]pulling the reins[/b] toward trouble. Steer against him, or find him something safer to charge.", 11)
		if g.urge != null and told_tug and not told_buck and hints and g.urge.age > 12:
			told_buck = true
			g.hud.hint("buck", "If he will not listen: hold [b]%s[/b] to buck him off. He will sulk, and it costs glory." % Controls.label("buck"), 9)
		if not g.knight.mounted() and not told_whinny and hints and g.knight.state == "dazed":
			told_whinny = true
			g.hud.hint("whinny", "He has fallen off. [b]%s[/b] to whinny and hurry him along. Stand still so he can climb back on." % Controls.label("whinny"), 9)

	func checkpoints() -> void:
		var g = _g
		var p = g.player
		var list: Array = g.level.checkpoints
		for i in list.size():
			var c = list[i]
			if c.reached or not g.knight.mounted():
				continue
			if M.hypot(p.x - c.x, p.z - c.z) < 9:
				g.reach_checkpoint(i + 1)

	# ------------------------------------------------------------------ chickens

	func _chickens_timeout() -> void:
		_g.add_glory(-6, "Spared the cockatrices")
		_g.dialogue.say(LINES.chickens_skip, 1)
		chickens = "done"

	func chicken_encounter(dt: float) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		if chickens == "wait" and p.z > 50 and g.knight.mounted():
			chickens = "active"
			scattered = 0
			g.dialogue.say(LINES.chickens_urge, 2)
			g.start_urge({
				"id": "chickens", "label": "the \"cockatrices\"", "danger": false, "pull": 0.85, "time": 26.0,
				"target": {"x": lv.farm.x, "z": lv.farm.z},
				"on_timeout": _chickens_timeout,
			})
		var cx := 0.0
		var cz := 0.0
		for c in lv.chickens:
			cx += c.x
			cz += c.z
			if c.just_scattered and chickens == "active":
				scattered += 1
		if chickens == "active" and _urge_is("chickens"):
			g.urge.target.x = cx / lv.chickens.size()
			g.urge.target.z = cz / lv.chickens.size()
			if scattered >= 3:
				chickens = "done"
				g.end_urge()
				g.deed("chickens")
				g.add_glory(10, "Routed the cockatrices")
				g.celebrate()
				lv.farmer.mood = "fist"
				lv.farmer.watch = p
				g.dialogue.say(LINES.chickens_win + LINES.chickens_farmer, 1)
			elif p.z > 104:
				g.end_urge(true)

	# ------------------------------------------------------------------ windmill and scarecrow

	func _windmill_timeout() -> void:
		_g.add_glory(-8, "Let the giant live")
		_g.dialogue.say(LINES.windmill_skip, 1)
		windmill = "done"

	func windmill_encounter(dt: float, hints: bool) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		if windmill == "wait" and p.z > 121 and g.knight.mounted() and g.urge == null:
			windmill = "active"
			windmill_hint_t = 6.0
			g.dialogue.say(LINES.windmill_urge, 2)
			g.start_urge({
				"id": "windmill", "label": "the \"giant\"", "danger": true, "pull": 1.1, "time": 34.0,
				"target": {"x": WINDMILL.x - 4.5, "z": WINDMILL.z},
				"safe": {"x": lv.scarecrow_pos.x, "z": lv.scarecrow_pos.z, "label": "A safer giant"},
				"on_timeout": _windmill_timeout,
			})
		if windmill == "active" and _urge_is("windmill"):
			windmill_hint_t -= dt
			if windmill_hint_t <= 0 and windmill_hint_t > -100:
				windmill_hint_t = -1000.0
				if hints:
					g.dialogue.say(LINES.windmill_hint, 1)
			if p.z > 200:
				g.end_urge(true)

		# The sails are dangerous whether or not he is asking for it.
		var bx: float = p.x - (WINDMILL.x - 3.5)
		var bz: float = p.z - WINDMILL.z
		if g.knight.mounted() and absf(bx) < 1.5 and absf(bz) < 5.4 and lv.blade_low() and g.can_be_hurt():
			if _urge_is("windmill"):
				g.end_urge()
			windmill = "done"
			var first: bool = not ("windmill" in g.deeds)
			g.deed("windmill")
			g.hurt_knight("windmill", WINDMILL.x, WINDMILL.z)
			if first:
				g.add_glory(3, "Fought the giant (lost)")
			g.dialogue.say(LINES.windmill_hit, 1)

		# The scarecrow: run it down.
		var sc = lv.scarecrow
		if not sc.burst and M.hypot(p.x - sc.x, p.z - sc.z) < 1.7:
			if absf(p.speed) > 4:
				burst_scarecrow()
			else:
				sc.nudge()

	func burst_scarecrow() -> void:
		var g = _g
		var hat = g.level.scarecrow.destroy(g.particles)
		if hat == null:
			return
		g.fling(hat, sin(g.player.yaw) * 4, 8, cos(g.player.yaw) * 4)
		Audio.rustle()
		Audio.thud(0.6)
		g.cam.shake(0.35)
		if _urge_is("windmill"):
			windmill = "done"
			g.end_urge()
			g.deed("scarecrow")
			g.add_glory(12, "Slew a (lesser) giant")
			g.celebrate()
			g.dialogue.say(LINES.scarecrow_win, 1)
		elif g.knight.mounted():
			g.deed("scarecrow")
			g.add_glory(5, "Slew a (lesser) giant")
			g.celebrate()

	# ------------------------------------------------------------------ river

	func river_encounter(dt: float) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		var rz: float = TerrainM.river_z(p.x)
		if river == "wait" and p.z > 264 and g.knight.mounted() and g.urge == null:
			river = "active"
			used_bridge = false
			used_ford = false
			g.dialogue.say(LINES.river_urge, 2)
			g.start_urge({
				"id": "river", "label": "a heroic swim", "danger": true, "pull": 1.15, "time": 999.0,
				"target": {"x": lv.deep_pool.x, "z": lv.deep_pool.z},
				"safe": {"x": 0.0, "z": lv.bridge_z - 12, "label": "The bridge"},
			})
			g.set_objective("Get Sir Osric across the river. Dry.")
		if not saw_gap and absf(p.x) < 4 and p.z > lv.bridge_z - 16 and p.z < lv.bridge_z:
			saw_gap = true
			g.dialogue.say(LINES.bridge_gap, 1)
		if lv.on_bridge(p.x, p.z, p.y):
			used_bridge = true
		if p.water > 0.2 and p.water < 1.0 and absf(p.x - FORD_X) < 12:
			used_ford = true
		if p.water > 0.3 and g.knight.mounted() and not wet_boots:
			wet_boots = true
			g.dialogue.say(LINES.shallows, 1)

		# Deep water with a man in full plate on your back: he fills up. Swim for the
		# bank before he goes under. (Faster in the white water.)
		if p.swimming and g.knight.mounted() and g.can_be_hurt():
			var fill: float = 5.2 * Settings.difficulty_tuning().sink_time
			sink += dt / fill * (1.0 + 0.5 * TerrainM.river_rapids(p.x))
			swam += dt
			if not told_swim:
				told_swim = true
				g.dialogue.say(LINES.swim_start, 1)
				if Settings.values.hints:
					g.hud.hint("swim", "Sir Osric is [b]taking on water[/b]. Swim for the bank before the bar fills: hold [b]%s[/b] to swim harder. The current runs to the ford." % Controls.label("gallop"), 8)
			if sink > 0.4 and sink_said == 0:
				sink_said = 1
				g.dialogue.say(LINES.sink_1, 1)
			elif sink > 0.75 and sink_said == 1:
				sink_said = 2
				g.dialogue.say(LINES.sink_2, 1)
			if sink >= 1.0:
				sink = 0.0
				swam = 0.0
				sink_said = 0
				g.deed("dunk")
				g.dunk(-1 if p.z < rz else 1)
		else:
			sink = maxf(0.0, sink - dt / 1.8)
			if sink <= 0.0:
				sink_said = 0

		if river == "active" and p.z > rz + 13 and g.knight.mounted():
			river = "done"
			if _urge_is("river"):
				g.end_urge()
			if swam > 1.2:
				# He wanted a heroic swim, and for once he got one.
				g.deed("swim")
				g.add_glory(14, "Swam the river in full plate")
				g.celebrate()
				g.dialogue.say(LINES.swim_win, 1)
			elif used_bridge and not used_ford:
				g.deed("bridge")
				g.add_glory(10, "Flew across the chasm")
				g.celebrate()
				g.dialogue.say(LINES.bridge_win, 1)
			else:
				g.deed("ford")
				g.add_glory(6, "Forded the river")
				g.dialogue.say(LINES.ford_win, 1)
			g.set_objective("Ride on to Lower Puddle")

	# ------------------------------------------------------------------ bandits

	func bandit_encounter(dt: float, hints: bool) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		var big = lv.bandits[2]
		if bandits == "wait" and p.z > 373 and g.knight.mounted():
			bandits = "active"
			bandit_hint_t = 9.0
			bandit_down = 0
			for b in lv.bandits:
				b.alert()
			Audio.set_mood("tense")
			g.dialogue.say(LINES.bandits_meet, 2)
			g.start_urge({
				"id": "bandits", "label": "the brigands, head-on", "danger": true, "pull": 1.0, "time": 999.0,
				"target": {"x": big.x, "z": big.z},
			})
			g.set_objective("Deal with the brigands (he will take the credit)")
		if bandits != "active":
			return

		if _urge_is("bandits"):
			var t = big
			for b in lv.bandits:
				if b.threat():
					t = b
					break
			g.urge.target.x = t.x
			g.urge.target.z = t.z
		bandit_hint_t -= dt
		if bandit_hint_t <= 0 and bandit_hint_t > -100:
			bandit_hint_t = -1000.0
			if hints:
				g.dialogue.say(LINES.bandits_hint, 1)
				g.hud.hint("kick", "[b]%s[/b] to kick a brigand: front hooves or back, whichever end is nearer. Watch for the red [b]![/b] and get out of the way." % Controls.label("kick"), 10)

		var alive := 0
		for b in lv.bandits:
			if b.threat():
				alive += 1
			if b.landed:
				Audio.thud(0.8)
				g.particles.dust(b.x, lv.terrain.height(b.x, b.z), b.z, 8)
			# Club coming down: is the horse in front of it?
			if b.struck:
				Audio.whoosh(1.2)
				var dx: float = p.x - b.x
				var dz: float = p.z - b.z
				var d := M.hypot(dx, dz)
				var facing := absf(M.angle_diff(b.yaw, atan2(dx, dz)))
				if d < b.radius + 2.5 and facing < 0.95 and g.knight.mounted() and g.can_be_hurt():
					g.hurt_knight("bandit", b.x, b.z)
					g.dialogue.say(LINES.bandit_struck, 1)
				else:
					g.particles.dust(b.x + sin(b.yaw) * 1.4, lv.terrain.height(b.x, b.z), b.z + cos(b.yaw) * 1.4, 6)
					Audio.thud(0.5)
			# Bodies get in the way; a galloping horse bowls the small ones over.
			if b.solid():
				var dx: float = p.x - b.x
				var dz: float = p.z - b.z
				var d := M.hypot(dx, dz)
				if d == 0.0:
					d = 0.01
				var min_d: float = b.radius + 0.85
				if d < min_d:
					if not b.big and p.speed > 9.5:
						bandit_kicked(b, sin(p.yaw), cos(p.yaw), 1.1)
						p.speed *= 0.6
					else:
						p.x = b.x + (dx / d) * min_d
						p.z = b.z + (dz / d) * min_d
						if p.speed > 5:
							p.speed *= 0.5

		if alive == 0:
			bandits = "done"
			if _urge_is("bandits"):
				g.end_urge()
			Audio.set_mood("calm")
			g.deed("bandits")
			g.add_glory(8, "Vanquished the brigands")
			g.celebrate()
			g.dialogue.say(LINES.bandits_win, 1)
			g.set_objective("Ride on to Lower Puddle" if lv.barricade.broken else "Kick down the barricade")
		elif p.z > 406:
			# Slipped past without a fight.
			bandits = "done"
			if _urge_is("bandits"):
				g.end_urge()
			Audio.set_mood("calm")
			g.deed("sneak")
			g.add_glory(-8, "Went around")
			g.dialogue.say(LINES.bandits_sneak, 1)
			g.set_objective("Ride on to Lower Puddle")

	func bandit_kicked(b, dx: float, dz: float, power: float = 1.0) -> void:
		var g = _g
		var finished: bool = b.kick(dx, dz, power)
		Audio.thud(1)
		Audio.clank(0.4)
		g.cam.shake(0.45)
		g.particles.impact(b.x, g.level.terrain.height(b.x, b.z) + 1.2, b.z)
		if finished:
			g.add_glory(5, "Felled Big Mabel" if b.big else "Felled a brigand")
			g.knight.set_mode("swing")
			g.dialogue.say(LINES.bandit_kicked[bandit_down % LINES.bandit_kicked.size()], 1)
			bandit_down += 1
		else:
			g.dialogue.say(LINES.mabel_staggered, 1)

	# ------------------------------------------------------------------ player actions

	## Which end of the horse is nearer something worth kicking: +1 front, -1 back.
	## With nothing in reach it is the back hooves, as a horse would.
	func kick_side() -> int:
		var g = _g
		var p = g.player
		var lv = g.level
		var spots: Array = []
		for b in lv.bandits:
			if b.solid():
				spots.append(Vector2(b.x, b.z))
		if not lv.gate.open:
			spots.append(Vector2(clampf(p.x, -3.0, 3.0), 22.0))
		var bar = lv.barricade
		if not bar.broken:
			spots.append(Vector2(clampf(p.x, bar.x - 4.4, bar.x + 4.4), bar.z))
		var sc = lv.scarecrow
		if not sc.burst:
			spots.append(Vector2(sc.x, sc.z))
		var best := 5.5
		var side := -1
		var fwd := Vector2(sin(p.yaw), cos(p.yaw))
		for s: Vector2 in spots:
			var to := s - Vector2(p.x, p.z)
			var d := to.length()
			if d < best:
				best = d
				side = 1 if to.dot(fwd) >= 0.0 else -1
		return side

	## Hooves went out (in front or behind); what did they hit?
	func on_kick(x: float, z: float, dx: float, dz: float) -> bool:
		var g = _g
		var lv = g.level
		var hit := false
		for b in lv.bandits:
			if b.solid() and M.hypot(b.x - x, b.z - z) < b.radius + 1.5:
				bandit_kicked(b, dx, dz)
				hit = true
		# Paddock gate.
		if not lv.gate.open and absf(z - 22) < 2.2 and absf(x) < 3.2:
			lv.open_gate(-1 if dz > 0 else 1)
			Audio.crack()
			g.cam.shake(0.3)
			g.particles.splinters(0, lv.terrain.height(0, 22) + 0.8, 22, 8)
			g.deed("gate")
			g.add_glory(5, "Opened the enchanted gate")
			g.dialogue.say(LINES.gate_kicked, 1)
			hit = true
		# Barricade.
		var bar = lv.barricade
		if not bar.broken and absf(z - bar.z) < 2.3 and absf(x - bar.x) < 4.6:
			lv.break_barricade()
			Audio.crack()
			g.cam.shake(0.5)
			g.deed("barricade")
			g.add_glory(4, "Tore down the fortress")
			g.dialogue.say(LINES.barricade, 1)
			if bandits == "done":
				g.set_objective("Ride on to Lower Puddle")
			hit = true
		var sc = lv.scarecrow
		if not sc.burst and M.hypot(sc.x - x, sc.z - z) < 1.8:
			burst_scarecrow()
			hit = true
		for c in lv.chickens:
			if M.hypot(c.x - x, c.z - z) < 1.6:
				g.particles.feathers(c.x, lv.terrain.height(c.x, c.z) + 0.4, c.z, 8)
		if not hit:
			g.particles.dust(x, lv.terrain.height(x, z) + 0.6, z, 3)
		return hit

	## A whinny startles brigands. Returns true if it did something.
	func on_whinny() -> bool:
		var g = _g
		var p = g.player
		var any := false
		for b in g.level.bandits:
			if b.solid() and M.hypot(b.x - p.x, b.z - p.z) < 9:
				b.stun()
				any = true
		if any and not told_stun:
			told_stun = true
			g.dialogue.say(LINES.bandits_stunned, 1)
		return any
