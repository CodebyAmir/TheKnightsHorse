# What happens along the road: Sir Osric's urges, the things he mistakes for
# monsters, and the quiet work of keeping him alive while he takes the credit.
# Use as:  const StoryM = preload("res://scripts/game/story.gd")   StoryM.Story.new(game)
#
# Every event has the same three things for the player:
#   the quest in his words   g.set_objective(...) when the event starts and ends
#   the job in plain words   task(), asked for every frame, changing with the phase
#   markers                  the urge's target (what he wants) and markers() (what to do)
extends RefCounted

const LinesM = preload("res://scripts/game/lines.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const SetpiecesM = preload("res://scripts/world/setpieces.gd")
const HerdingM = preload("res://scripts/game/herding.gd")
const FightM = preload("res://scripts/game/fight.gd")
const M = preload("res://scripts/core/mathx.gd")

const LINES = LinesM.LINES
const WINDMILL = TerrainM.WINDMILL
const FORD_X = TerrainM.FORD_X
const LANE_X = SetpiecesM.LANE_X
const SWEEP = SetpiecesM.SWEEP
const HENS = HerdingM.LOOSE

const QUEST_ROAD := "Carry Sir Osric to Lower Puddle"
const QUEST_ON := "Ride on to Lower Puddle"

# Step: "wait" | "active" | "done"


class Story:
	var _g  # the Game
	var herd: HerdingM.Herd
	var fight: FightM.Fight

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
	var windmill := "wait"
	var windmill_hint_t := 0.0
	var bell_cd := 0.0
	var _cue := ""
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
	var told_stun := false
	## The barricade: kicks it has taken, and whether it was jumped.
	var bar_kicks := 0
	var bar_jumped := false
	var finale_started := false
	var idle_t := 20.0
	var glory_talk_t := 40.0
	var village_cheer := false

	func _init(g) -> void:
		_g = g
		herd = HerdingM.Herd.new(g)
		herd.on_penned = _hen_penned
		fight = FightM.Fight.new(g)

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
		herd.reset(checkpoint >= 1)
		windmill = _done(checkpoint, 2)
		windmill_hint_t = 0.0
		bell_cd = 0.0
		river = _done(checkpoint, 3)
		used_bridge = false
		used_ford = false
		sink = 0.0
		swam = 0.0
		sink_said = 0
		bandits = _done(checkpoint, 4)
		bandit_hint_t = 0.0
		bar_kicks = 0
		bar_jumped = false
		finale_started = false
		village_cheer = false
		idle_t = 18.0
		fight.reset()
		_g.sets.reset()
		if checkpoint >= 4:
			for b in _g.level.bandits:
				b.state = "gone"
				b.root.visible = false
			_g.level.break_barricade()
		if checkpoint >= 1:
			_g.level.open_gate(-1)

	# ------------------------------------------------------------------ what to do, in plain words

	static func _key(action: String) -> String:
		return Controls.label(action)

	## One plain instruction for right now. Never empty while the game is being played.
	func task() -> String:
		var g = _g
		var p = g.player
		var lv = g.level
		if not g.knight.mounted():
			var st: String = g.knight.state
			if st == "returning" or st == "mounting":
				return "Stand still while he climbs back on."
			return "He has come off. Whinny (%s) to hurry him, then stand still." % _key("whinny")
		if gate_step == "active":
			return "Kick the gate open (%s), or jump the fence beside it (%s)." % [_key("kick"), _key("jump")]
		if chickens == "active":
			var n := herd.penned
			if n == 0 and herd.scares == 0:
				return "Walk (hold %s) round behind the hens and push them into the pen: 0/%d. Faster than a walk and they scatter." % [_key("walk"), HENS]
			return "Walk the hens into the pen: %d/%d. Hold %s to walk. Trotting scatters them." % [n, HENS, _key("walk")]
		if windmill == "active":
			var near_lane: bool = absf(p.x - LANE_X) < 7.0 and absf(p.z - WINDMILL.z) < 11.0
			if near_lane:
				if g.sets.sweep_in() < 0.4:
					return "Wait. A sail is coming down: the strip is red."
				return "Green strip: gallop under the sails, past the bell."
			return "Line up at the red flags by the mill and run under the sails when the strip is green. Or run down the scarecrow in the wheat: safer, less Glory."
		if river == "active":
			if p.swimming:
				return "Swim for the bank before he fills up. Hold %s to swim harder." % _key("gallop")
			var rz: float = TerrainM.river_z(p.x)
			if absf(p.x) < 5.0 and p.z > lv.bridge_z - 18.0 and p.z < lv.bridge_z:
				return "Gallop at the gap (%s) and jump it (%s)." % [_key("gallop"), _key("jump")]
			if absf(p.x - FORD_X) < 14.0 and absf(p.z - rz) < 22.0:
				return "Wade straight across. Here it never gets deep."
			return "Cross without sinking him: jump the gap in the bridge, or wade the ford downstream. He wants the deep pool. Do not."
		if bandits == "active":
			var left := fight.alive()
			if fight.threat() != null:
				return "Dodge now (%s): the red ! is about to swing." % _key("dodge")
			if fight.open_b != null and fight.is_open(fight.open_b):
				return "That one missed. Kick now (%s)." % _key("kick")
			if left == 1 and lv.bandits[2].threat():
				return "Big Mabel blocks kicks from the front. Dodge her swing (%s) or whinny (%s), then kick (%s)." % [_key("dodge"), _key("whinny"), _key("kick")]
			return "Brigands left: %d/3. Dodge (%s) when a red ! swings, then kick (%s) the one who missed." % [left, _key("dodge"), _key("kick")]
		if barricade_pending():
			if bar_kicks > 0:
				return "Kick the barricade again (%s): %d/%d. Or back off and jump it at a gallop." % [_key("kick"), bar_kicks, SetpiecesM.BARRICADE_KICKS]
			return "Gallop at the barricade and jump (%s) at the white stones. Or kick it apart (%s). Ramming it hurts." % [_key("jump"), _key("kick")]
		if village_cheer:
			return "Walk him into the square, up to the well."
		if g.extra_task != "":
			return g.extra_task
		if p.z > 432.0:
			return "Follow the road in through the village gate."
		return "Follow the road. Shrines along it save your place."

	## The barricade is the job in hand: the brigands are beaten and it still stands.
	func barricade_pending() -> bool:
		return bandits == "done" and ("bandits" in _g.deeds) and not bar_jumped and not _g.level.barricade.broken and _g.player.z < _g.level.barricade.z + 2.0

	## Things in the world the task talks about: at most two, each {x, z, label} (+ lift).
	func markers() -> Array:
		var g = _g
		var p = g.player
		var lv = g.level
		if not g.knight.mounted():
			return []
		if gate_step == "active":
			return [{"x": 0.0, "z": 22.0, "label": "Kick or jump", "lift": 2.0}]
		if chickens == "active":
			return [{"x": herd.gate.x, "z": herd.gate.y, "label": "The pen", "lift": 2.2}]
		if windmill == "active":
			var out: Array = []
			var south: bool = p.z < WINDMILL.z
			var in_lane: bool = absf(p.x - LANE_X) < 2.5 and absf(p.z - WINDMILL.z) < absf(SetpiecesM.RUNUP_Z - WINDMILL.z) + 1.5
			if not in_lane:
				out.append({"x": LANE_X, "z": SetpiecesM.RUNUP_Z if south else 2.0 * WINDMILL.z - SetpiecesM.RUNUP_Z, "label": "Start the run here", "lift": 2.2})
			out.append({"x": lv.scarecrow_pos.x, "z": lv.scarecrow_pos.z, "label": "A safer giant", "lift": 3.0})
			return out
		if river == "active":
			if p.swimming:
				return []
			return [{"x": 0.0, "z": lv.bridge_z - 12.0, "label": "The bridge: jump the gap", "lift": 3.0},
				{"x": FORD_X, "z": TerrainM.river_z(FORD_X) - 9.0, "label": "The ford: wade", "lift": 2.6}]
		if bandits == "active":
			var b = fight.open_b
			if b != null and fight.is_open(b):
				return [{"x": b.x, "z": b.z, "label": "Kick now", "lift": 3.4 if b.big else 2.7}]
			return []
		if barricade_pending():
			var bar = lv.barricade
			return [{"x": bar.x, "z": bar.z - SetpiecesM.TAKEOFF, "label": "Jump here, at a gallop", "lift": 1.6}]
		if village_cheer:
			return [{"x": lv.finish.x, "z": lv.finish.z, "label": "The square", "lift": 3.0}]
		return []

	## A prompt for the middle of the screen when a split second matters, or null.
	func prompt():
		if bandits != "active" or not _g.knight.mounted():
			return null
		if fight.threat() != null:
			return {"key": _key("dodge"), "text": "Dodge"}
		if fight.open_b != null and fight.is_open(fight.open_b):
			var b = fight.open_b
			if M.hypot(b.x - _g.player.x, b.z - _g.player.z) < b.radius + 4.0:
				return {"key": _key("kick"), "text": "Kick now"}
		return null

	# ------------------------------------------------------------------ per-frame

	func update(dt: float) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		var hints: bool = Settings.values.hints
		hint_t += dt

		tutorial(dt, hints)
		checkpoints()
		chicken_encounter(dt, hints)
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
				g.hud.hint("move", "[b]L-stick[/b] to move. You are the horse. He is just sitting there." if Controls.device == "pad" else "[b]%s[/b] to walk on, [b]%s[/b] and [b]%s[/b] to head left and right. You are the horse. He is just sitting there." % [Controls.label("forward"), Controls.label("left"), Controls.label("right")])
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
			g.set_objective("Break the sorcerer’s seal upon the gate")
			g.dialogue.say(LINES.gate_seen, 1)
		if gate_step == "active":
			if lv.gate.open:
				gate_step = "done"
				g.hud.hint("gate", null)
				g.set_objective(QUEST_ROAD)
			elif p.z > 23.6 or absf(p.x) > 16 or p.z < -19:
				gate_step = "done"
				g.hud.hint("gate", null)
				g.set_objective(QUEST_ROAD)
				g.deed("fence")
				g.add_glory(3, "Leapt the paddock fence")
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
			g.hud.hint("tug", "Sir Osric is [b]pulling the reins[/b] toward the red diamond. Steer against him. The green arrows mark what you should do instead.", 11)
		if g.urge != null and told_tug and not told_buck and hints and g.urge.age > 20 and g.urge.id != "bandits":
			told_buck = true
			g.hud.hint("buck", "If he will not listen: hold [b]%s[/b] to buck him off. He will sulk, and it costs Glory." % Controls.label("buck"), 9)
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

	func _hen_penned(h: Dictionary) -> void:
		var g = _g
		Audio.cluck()
		var c = h.c
		g.particles.sparkle(c.x, g.terrain.height(c.x, c.z) + 0.5, c.z, 8)
		if herd.penned < HENS:
			g.hud.pop("Hen %d of %d is in" % [herd.penned, HENS], "info")
			if g.knight.mounted():
				g.dialogue.say_one(LINES.hen_in, 0)

	func _chickens_timeout() -> void:
		_chickens_resolve(true)

	## The event is over without a full pen: what does it count as?
	func _chickens_resolve(sulked: bool = false) -> void:
		var g = _g
		if chickens != "active":
			return
		chickens = "done"
		g.set_objective(QUEST_ROAD)
		var n := herd.penned
		if n > 0:
			g.deed("hens_some")
			g.add_glory(n + 1, "Captured %d of %d cockatrices" % [n, HENS])
			g.dialogue.say(LINES.chickens_some, 1)
		elif herd.scares >= 3:
			_chickens_rout()
		else:
			if not sulked:
				g.stats.refused += 1
				g.set_knight_mood("sulk", 4.5)
				g.player.horse.play("refuse")
			g.add_glory(-5, "Left the cockatrices alone")
			g.dialogue.say(LINES.chickens_skip, 1)

	func _chickens_rout() -> void:
		var g = _g
		chickens = "done"
		g.set_objective(QUEST_ROAD)
		g.deed("chickens")
		g.add_glory(5, "Routed the cockatrices")
		g.celebrate()
		g.level.farmer.mood = "fist"
		g.level.farmer.watch = g.player
		g.dialogue.say(LINES.chickens_win + LINES.chickens_farmer, 1)

	func chicken_encounter(dt: float, hints: bool) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		herd.update(dt, chickens == "active")
		if chickens == "wait" and p.z > 50 and g.knight.mounted():
			chickens = "active"
			herd.scares = 0
			herd.charges = 0
			g.dialogue.say(LINES.chickens_urge, 2)
			g.start_urge({
				"id": "chickens", "label": "to smite a \"cockatrice\"", "danger": false, "pull": 0.8, "time": 80.0,
				"target": {"x": lv.farm.x, "z": lv.farm.z},
				"on_timeout": _chickens_timeout,
			})
			g.set_objective("Smite the cockatrices of Hobb’s Farm")
			if hints:
				g.hud.hint("herd", "A hen walks away from a [b]walking[/b] horse and bolts from a fast one. Hold [b]%s[/b] to walk, get behind them, and push them to the pen." % Controls.label("walk"), 10)
		if chickens != "active":
			return
		if not _urge_is("chickens"):
			# The idea has gone out of his head (he was bucked off, or worse).
			if g.urge == null:
				_chickens_resolve(true)
			return
		var h = herd.nearest_loose()
		if h != null:
			g.urge.target.x = h.c.x
			g.urge.target.z = h.c.z
		if herd.loose_left() == 0:
			chickens = "done"
			g.end_urge()
			g.set_objective(QUEST_ROAD)
			g.deed("hens")
			g.add_glory(12, "Captured the cockatrices alive")
			g.celebrate()
			lv.farmer.mood = "cheer"
			lv.farmer.watch = p
			g.give_lid()
			g.dialogue.say(LINES.chickens_penned, 1)
		elif herd.charges >= 4:
			g.end_urge()
			_chickens_rout()
		elif p.z > 106 or p.z < 38 or absf(p.x + 4.0) > 46:
			g.end_urge()
			_chickens_resolve()

	# ------------------------------------------------------------------ windmill and scarecrow

	func _windmill_timeout() -> void:
		_g.add_glory(-6, "Let the giant live")
		_g.dialogue.say(LINES.windmill_skip, 1)
		_g.set_objective(QUEST_ROAD)
		windmill = "done"

	func windmill_encounter(dt: float, hints: bool) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		var sets = g.sets
		# The sails turn slower or faster with the difficulty.
		lv.windmill_rate = 0.75 / Settings.difficulty_tuning().enemy_windup
		bell_cd -= dt
		if windmill == "wait" and p.z > 121 and g.knight.mounted() and g.urge == null:
			windmill = "active"
			windmill_hint_t = 6.0
			g.dialogue.say(LINES.windmill_urge + LINES.windmill_heart, 2)
			g.start_urge({
				"id": "windmill", "label": "the \"giant’s\" heart", "danger": true, "pull": 1.1, "time": 50.0,
				"target": {"x": LANE_X, "z": WINDMILL.z},
				"safe": {"x": lv.scarecrow_pos.x, "z": lv.scarecrow_pos.z, "label": "A safer giant"},
				"on_timeout": _windmill_timeout,
			})
			g.set_objective("Strike the four-armed giant through the heart")
		if windmill == "active":
			if _urge_is("windmill"):
				windmill_hint_t -= dt
				if windmill_hint_t <= 0 and windmill_hint_t > -100:
					windmill_hint_t = -1000.0
					if hints:
						g.dialogue.say(LINES.windmill_hint, 1)
				if p.z > 200:
					g.end_urge(true)
			elif g.urge == null:
				windmill = "done"
				g.set_objective(QUEST_ROAD)

		# Close to the mill the sails are heard: a creak as one comes down, the rush as it passes.
		var near: bool = absf(p.x - LANE_X) < 26.0 and absf(p.z - WINDMILL.z) < 26.0
		if near and sets.cue_state != _cue:
			if sets.cue_state == "amber":
				Audio.creak()
			elif sets.cue_state == "red":
				Audio.whoosh(0.8)
		_cue = sets.cue_state

		# The sails are dangerous whether or not he is asking for it.
		var in_sweep: bool = p.x > SWEEP.x0 and p.x < WINDMILL.x - 1.5 and absf(p.z - WINDMILL.z) < SWEEP.half
		if in_sweep and g.knight.mounted() and lv.blade_low() and g.can_be_hurt():
			if _urge_is("windmill"):
				g.end_urge()
			windmill = "done"
			g.set_objective(QUEST_ROAD)
			var first: bool = not ("windmill" in g.deeds)
			g.deed("windmill")
			g.hurt_knight("windmill", WINDMILL.x, WINDMILL.z, "A windmill sail")
			if first:
				g.add_glory(2, "Fought the giant (lost)")
			g.dialogue.say(LINES.windmill_hit, 1)
		elif g.knight.mounted() and bell_cd <= 0.0 and M.hypot(p.x - LANE_X, p.z - WINDMILL.z) < 1.2:
			# Under the bell with the sails clear: he hits it. He could hardly miss.
			bell_cd = 2.5
			sets.ring_bell()
			Audio.clank(1.0)
			Audio.jingle(1.2)
			g.set_knight_mood("swing", 0.9)
			var by: float = lv.terrain.height(SetpiecesM.BELL.x, WINDMILL.z) + 2.8
			g.particles.sparkle(SetpiecesM.BELL.x, by, WINDMILL.z, 16)
			if windmill == "active" and _urge_is("windmill"):
				windmill = "done"
				g.end_urge()
				g.set_objective(QUEST_ROAD)
				g.deed("bell")
				g.add_glory(12, "Struck the giant’s heart")
				g.dialogue.say(LINES.bell_win, 1)
			elif not ("bell" in g.deeds):
				g.dialogue.say_one(LINES.bell_again, 0)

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
			g.set_objective(QUEST_ROAD)
			g.deed("scarecrow")
			g.add_glory(7, "Slew a (lesser) giant")
			g.celebrate()
			g.dialogue.say(LINES.scarecrow_win, 1)
		elif g.knight.mounted():
			g.deed("scarecrow")
			g.add_glory(3, "Slew a (lesser) giant")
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
			g.set_objective("Swim the torrent in full plate, like a hero")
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
				g.add_glory(12, "Swam the river in full plate")
				g.celebrate()
				g.dialogue.say(LINES.swim_win, 1)
			elif used_bridge and not used_ford:
				g.deed("bridge")
				g.add_glory(10, "Flew across the chasm")
				g.celebrate()
				g.dialogue.say(LINES.bridge_win, 1)
			else:
				g.deed("ford")
				g.add_glory(5, "Forded the river")
				g.dialogue.say(LINES.ford_win, 1)
			g.set_objective(QUEST_ON)

	# ------------------------------------------------------------------ bandits

	func bandit_encounter(dt: float, hints: bool) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		var big = lv.bandits[2]
		if bandits == "wait" and p.z > 373 and g.knight.mounted():
			bandits = "active"
			bandit_hint_t = 7.0
			fight.reset()
			for b in lv.bandits:
				b.alert()
			Audio.set_mood("tense")
			g.dialogue.say(LINES.bandits_meet, 2)
			g.start_urge({
				"id": "bandits", "label": "the brigands, head-on", "danger": true, "pull": 0.9, "time": 999.0,
				"target": {"x": big.x, "z": big.z},
			})
			g.set_objective("Vanquish the brigands in single combat")
		if bandits != "active":
			return

		if _urge_is("bandits"):
			# He hauls toward whichever is nearest and still standing.
			var t = big
			var best_d := INF
			for b in lv.bandits:
				if b.threat():
					var d := M.hypot(b.x - p.x, b.z - p.z)
					if d < best_d:
						best_d = d
						t = b
			g.urge.target.x = t.x
			g.urge.target.z = t.z
		bandit_hint_t -= dt
		if bandit_hint_t <= 0 and bandit_hint_t > -100:
			bandit_hint_t = -1000.0
			if hints:
				g.dialogue.say(LINES.bandits_hint, 1)
				g.hud.hint("fight", "They swing one at a time. When the red [b]![/b] goes up, [b]%s[/b] to hop clear. The one who missed is off balance: [b]%s[/b] to kick him then." % [Controls.label("dodge"), Controls.label("kick")], 11)

		fight.update(dt)

		if fight.alive() == 0:
			bandits = "done"
			if _urge_is("bandits"):
				g.end_urge()
			g.sets.show_stars(null)
			Audio.set_mood("calm")
			g.deed("bandits")
			g.add_glory(5, "Vanquished the brigands")
			if fight.hits_taken == 0:
				g.deed("clean")
				g.add_glory(4, "Not a scratch on him")
			g.celebrate()
			g.dialogue.say(LINES.bandits_clean if fight.hits_taken == 0 else LINES.bandits_win, 1)
			g.set_objective(QUEST_ON if lv.barricade.broken or bar_jumped else "Storm the brigands’ fortress")
		elif p.z > 406:
			# Slipped past without a fight.
			bandits = "done"
			if _urge_is("bandits"):
				g.end_urge()
			g.sets.show_stars(null)
			Audio.set_mood("calm")
			g.deed("sneak")
			g.add_glory(-6, "Went around the brigands")
			g.dialogue.say(LINES.bandits_sneak, 1)
			g.set_objective(QUEST_ON)

	func _barricade_settled() -> void:
		if bandits == "done":
			_g.set_objective(QUEST_ON)

	## Landed clean on the far side of something: was it the barricade? (True if it was.)
	func on_leap(ids: Array) -> bool:
		var g = _g
		var bar = g.level.barricade
		if bar.broken or bar_jumped:
			return false
		var idx: int = g.level.colliders.items.find(bar.collider)
		if not (idx in ids):
			return false
		bar_jumped = true
		g.deed("barricade_jump")
		g.add_glory(8, "Cleared the fortress in one bound")
		g.celebrate()
		g.dialogue.say(LINES.barricade_jump, 1)
		_barricade_settled()
		return true

	## Ran into something hard. Into the barricade at a gallop, the stakes win.
	func on_bump(c, speed: float) -> void:
		var g = _g
		if c.tag != "barricade" or speed < 9.0 or not g.can_be_hurt():
			return
		var bar = g.level.barricade
		g.deed("barricade_ram")
		g.hurt_knight("barricade", g.player.x, bar.z, "Rammed the barricade")
		g.particles.splinters(g.player.x, g.level.terrain.height(g.player.x, bar.z) + 1.0, bar.z, 10)
		Audio.crack()
		g.dialogue.say(LINES.barricade_ram, 1)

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
				fight.strike(b, dx, dz)
				hit = true
		# Paddock gate.
		if not lv.gate.open and absf(z - 22) < 2.2 and absf(x) < 3.2:
			lv.open_gate(-1 if dz > 0 else 1)
			Audio.crack()
			g.cam.shake(0.3)
			g.particles.splinters(0, lv.terrain.height(0, 22) + 0.8, 22, 8)
			g.deed("gate")
			g.add_glory(3, "Opened the enchanted gate")
			g.dialogue.say(LINES.gate_kicked, 1)
			hit = true
		# Barricade: it takes a few.
		var bar = lv.barricade
		if not bar.broken and absf(z - bar.z) < 2.3 and absf(x - bar.x) < 4.6:
			bar_kicks += 1
			Audio.crack()
			if bar_kicks < SetpiecesM.BARRICADE_KICKS:
				g.sets.set_barricade_stage(bar_kicks)
				g.cam.shake(0.3)
				g.particles.splinters(clampf(x, bar.x - 3.0, bar.x + 3.0), lv.terrain.height(bar.x, bar.z) + 1.0, bar.z, 12)
				g.hud.pop("Barricade: %d of %d" % [bar_kicks, SetpiecesM.BARRICADE_KICKS], "info")
				g.dialogue.say_one(LINES.barricade_crack, 0)
			else:
				lv.break_barricade()
				g.cam.shake(0.5)
				g.deed("barricade")
				g.add_glory(4, "Tore down the fortress")
				g.dialogue.say(LINES.barricade, 1)
				_barricade_settled()
			hit = true
		var sc = lv.scarecrow
		if not sc.burst and M.hypot(sc.x - x, sc.z - z) < 1.8:
			burst_scarecrow()
			hit = true
		if herd.on_kick(x, z, dx, dz):
			hit = true
		if not hit:
			g.particles.dust(x, lv.terrain.height(x, z) + 0.6, z, 3)
		return hit

	## A whinny startles brigands and hens. Returns true if it did something.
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
		if herd.on_whinny():
			any = true
		return any
