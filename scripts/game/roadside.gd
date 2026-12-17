# What there is to do beside the road between the chapter's big moments. All of it is
# optional: a player who rides straight past loses nothing and is held up by nothing.
#
#   hurdles     three lines of three (flags: white on the left, red on the right). The game
#               already pays +1 Glory for each clean leap; a whole line cleared in one go
#               without a touch pays LINE_BONUS on top.
#   cut-throughs  Hobb's orchard (windfalls to eat) and the river walk (an angler's lunch).
#   detours     Sir Osric's small urges, through the game's own urge system: a pail he takes
#               for treasure, a beehive he takes for a golden helm (the trap), a goose he
#               takes for a dragon. Weak pull, short, and refusing costs nothing but a sulk.
#   travellers  Old Marge's hat is up a tree (jump under it), Tam's lamb has strayed (walk
#               it back: it moves away from the horse), Odo's cart is in a rut (kick it, twice).
#
# Use as:  const RoadsideM = preload("res://scripts/game/roadside.gd")
#          roadside = RoadsideM.Roadside.new(game)     after the level, the player and the story exist
#          roadside.update(dt)                         every frame of play, after story.update
#          roadside.reset(checkpoint)                  wherever story.reset(checkpoint) is called
#          roadside.chronicle(told)                    adds its deeds to the results screen's list
#
# It listens to the horse by wrapping four of the player's callbacks (on_leap, on_kick,
# aim_kick, on_bump): each still calls the game's own handler first.
# The props, people and animals are built by scripts/world/roadside_props.gd; the words are
# in scripts/game/lines_road.gd.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const RoadPropsM = preload("res://scripts/world/roadside_props.gd")
const RoadLinesM = preload("res://scripts/game/lines_road.gd")

const LINES = RoadLinesM.LINES
const DEEDS = RoadLinesM.DEEDS

# --- Glory (the whole table, for balancing)
const LINE_BONUS := 2  # each of the three lines of hurdles, on top of +1 a clean leap
const SHORTCUT_GLORY := 1  # the orchard, the river walk
const DETOUR_GLORY := 1  # the pail, the goose
const TRAP_GLORY := -2  # the beehive
const FAVOUR_GLORY := 2  # the hat, the lamb, the cart

## Where each checkpoint puts the horse (z): what lies behind it is over and done with.
const CHECKPOINT_Z := [0.0, 110.0, 214.0, 337.0, 432.0]
## No more than this many roadside deeds in the chronicle, so the list stays readable.
const MAX_DEEDS := 4
## The task line while Sir Osric wants one of his small detours.
const DETOUR_TASK := {
	"pail": "He wants the pail on the fence post. Take him to it, or ride on: he will only sulk.",
	"hive": "He wants the beehive. Those are bees. Ride on: he will only sulk.",
	"goose": "He wants the goose by the pond. Take him to it, or ride on: he will only sulk.",
}


## Something for a villager to watch that is not the player itself.
class Eye:
	var x := 0.0
	var z := 0.0


class Roadside:
	var _g  # the Game
	var props: RoadPropsM.Props
	var _eye := Eye.new()
	var _orig := {}

	## Rewards already paid on this run (a restart from a shrine does not pay them twice).
	var paid := {}
	var done_deeds: Array = []
	## Lines waiting for a quiet moment: {lines, priority, ttl, near (or null)}.
	var _later: Array = []

	# Hurdles.
	var _hurdle_of := {}  # collider index -> [line, obstacle]
	var line_next: Array = []
	var line_done: Array = []
	var line_grumbled: Array = []
	var told_lines := false

	# Cut-throughs.
	var orchard_seen := false
	var bank_seen := false

	# Detours: {id, state ("wait" | "active" | "done"), fired, win0, win1, cut, x, z, reach, label, danger, pull, time}
	var detours: Array = []
	var pail_t := -1.0
	var bees_t := 0.0
	var goose_t := 0.0

	# Travellers: "wait" | "asked" | "busy" | "done"
	var hat := "wait"
	var hat_t := 0.0
	var lamb := "wait"
	var cart := "wait"
	var cart_kicks := 0
	var cart_out := 0.0
	var cart_rock := 0.0
	var _t := 0.0
	## The plain instruction for what is in hand here ("" for nothing), and the one last handed
	## to the game's task line (game.extra_task), so that only our own text is ever cleared.
	var _want := ""
	var _shown := ""

	func _init(g) -> void:
		_g = g
		props = RoadPropsM.Props.new(g.level)
		for li in props.lines.size():
			var obs: Array = props.lines[li].obstacles
			for oi in obs.size():
				_hurdle_of[obs[oi].id] = [li, oi]
			line_next.append(0)
			line_done.append(false)
			line_grumbled.append(false)
		detours = [
			{"id": "pail", "state": "wait", "fired": false, "win0": 90.0, "win1": 100.0, "cut": 117.0, "x": props.pail.x, "z": props.pail.z, "reach": 2.7,
				"label": "the \"treasure\"", "danger": false, "pull": 0.4, "time": 16.0},
			{"id": "hive", "state": "wait", "fired": false, "win0": 338.0, "win1": 349.0, "cut": 367.0, "x": props.hive.x, "z": props.hive.z, "reach": 2.9,
				"label": "the \"golden helm\"", "danger": true, "pull": 0.4, "time": 14.0},
			{"id": "goose", "state": "wait", "fired": false, "win0": 430.0, "win1": 442.0, "cut": 461.0, "x": props.goose.home.x, "z": props.goose.home.z, "reach": 6.0,
				"label": "the \"dragon\"", "danger": false, "pull": 0.4, "time": 16.0},
		]
		# Listen to the horse. The game's own handlers still run, and run first.
		var ev: Dictionary = g.player.ev
		for k in ["on_leap", "on_kick", "aim_kick", "on_bump"]:
			_orig[k] = ev.get(k)
		ev["on_leap"] = _on_leap
		ev["on_kick"] = _on_kick
		ev["aim_kick"] = _aim_kick
		ev["on_bump"] = _on_bump

	# ------------------------------------------------------------------ restart

	## Skip everything that lies before a checkpoint; put back everything after it.
	func reset(checkpoint: int) -> void:
		var g = _g
		var from: float = CHECKPOINT_Z[clampi(checkpoint, 0, CHECKPOINT_Z.size() - 1)] - 3.0
		if g.play_time <= 0.0 and g.deeds.is_empty():
			paid = {}
			done_deeds = []
		_later = []
		_show_task("")
		g.hud.marker("road", null)
		for li in props.lines.size():
			line_next[li] = 0
			line_done[li] = props.lines[li].obstacles[0].z < from
			line_grumbled[li] = false
		told_lines = checkpoint >= 2
		orchard_seen = props.orchard.z - 12.0 < from  # (its near end)
		bank_seen = props.bank.z < from
		for d: Dictionary in detours:
			d.state = "done" if d.win1 < from else "wait"
			d.fired = d.state == "done"
		pail_t = -1.0
		bees_t = 0.0
		goose_t = 0.0
		var pail: Dictionary = props.pail
		pail.node.position = pail.rest
		pail.node.rotation = Vector3(PI, 0, 0)
		props.goose.reset()
		props.hide_rewards()
		for v in props.people:
			v.mood = "idle"
			v.watch = null

		hat = "done" if props.hat.tree.z < from else "wait"
		hat_t = 0.0
		var hn: Node3D = props.hat.node
		hn.visible = hat != "done"
		hn.position = props.hat.hang
		hn.rotation = Vector3(0.5, 0, 0.3)
		if props.hat.worn != null:
			props.hat.worn.visible = hat == "done"

		lamb = "done" if props.lamb.z < from else "wait"
		var lm = props.lamb.lamb
		lm.reset()
		if lamb == "done":
			lm.x = props.lamb.x + 0.9
			lm.z = props.lamb.z - 0.8

		cart = "done" if props.cart.z < from else "wait"
		cart_kicks = 0
		cart_rock = 0.0
		cart_out = 1.0 if cart == "done" else 0.0
		props.cart.stuck.enabled = cart != "done"
		props.cart.free.enabled = cart == "done"
		props.pose_cart(cart_out, 0.0)

	## The chronicle's lines for what was done beside the road (appended to `told`).
	func chronicle(told: Array) -> void:
		for i in mini(done_deeds.size(), MAX_DEEDS):
			told.append(DEEDS[done_deeds[i]])

	# ------------------------------------------------------------------ small helpers

	func _dist(x: float, z: float) -> float:
		return M.hypot(_g.player.x - x, _g.player.z - z)

	## Glory (once a run for each key) and a line in the chronicle.
	func _pay(key: String, amount: int, reason: String, deed: String = "") -> void:
		if paid.has(key):
			return
		paid[key] = true
		_g.add_glory(amount, reason)
		if deed != "":
			_g.deed(deed)
			if not (deed in done_deeds):
				done_deeds.append(deed)

	## Say it now if nobody is talking, otherwise as soon as they stop (for `ttl` seconds).
	func _say(lines, priority: int = 1, ttl: float = 8.0, near = null) -> void:
		if not _g.dialogue.busy():
			_g.dialogue.say(lines, priority)
		else:
			_later.append({"lines": lines, "priority": priority, "ttl": ttl, "near": near})

	func _hint(id: String, text: String, seconds: float) -> void:
		# Never over a hint the main road is showing.
		if Settings.values.hints and str(_g.hud.get("_hint_id")) == "":
			_g.hud.hint(id, text, seconds)

	## Is one of the chapter's own events in full swing?
	func _main_busy() -> bool:
		var st = _g.story
		for k in ["chickens", "windmill", "river", "bandits"]:
			if str(st.get(k)) == "active":
				return true
		return false

	## A good moment to start something new: mounted, nobody talking, no urge, no fight.
	func _free() -> bool:
		var g = _g
		return g.urge == null and g.knight.mounted() and not g.dialogue.busy() and not _main_busy() and g.fail_t < 0

	## Hand the game's task line our instruction, or take it back.
	func _show_task(text: String) -> void:
		if text == _shown:
			return
		if text != "" or str(_g.get("extra_task")) == _shown:
			_g.set("extra_task", text)
		_shown = text

	func _mark(x: float, y: float, z: float, label: String) -> void:
		_g.hud.marker("road", _g.project(x, y, z, "goal", label, _dist(x, z)))

	# ------------------------------------------------------------------ every frame

	func update(dt: float) -> void:
		var g = _g
		var p = g.player
		_t += dt
		_eye.x = p.x
		_eye.z = p.z

		# Lines that were waiting for a pause.
		if not _later.is_empty():
			var q: Dictionary = _later[0]
			q.ttl -= dt
			if q.ttl <= 0.0 or (q.near != null and _dist(q.near.x, q.near.z) > q.near.r):
				_later.pop_front()
			elif not g.dialogue.busy():
				_later.pop_front()
				g.dialogue.say(q.lines, q.priority)

		_want = ""
		_update_lines()
		_update_shortcuts()
		_update_detours(dt)
		var marked := _update_hat(dt)
		marked = _update_lamb(dt) or marked
		marked = _update_cart(dt) or marked
		if not marked:
			g.hud.marker("road", null)
		_show_task(_want)

		# People are only drawn and animated near the horse, like the village's.
		for v in props.people:
			v.root.visible = absf(v.root.position.z - p.z) < 130.0
			if v.root.visible:
				v.update(dt)

	# ------------------------------------------------------------------ hurdles

	func _on_leap(ids: Array) -> void:
		if _orig.on_leap != null:
			_orig.on_leap.call(ids)
		var g = _g
		if g.mode != "play" or not g.knight.mounted():
			return
		for id in ids:
			if not _hurdle_of.has(id):
				continue
			var li: int = _hurdle_of[id][0]
			var oi: int = _hurdle_of[id][1]
			if line_done[li]:
				continue
			if oi == line_next[li]:
				line_next[li] += 1
			else:
				line_next[li] = 1 if oi == 0 else 0
			if line_next[li] >= props.lines[li].obstacles.size():
				line_done[li] = true
				_pay("line%d" % li, LINE_BONUS, "A clear round", "road_line")
				g.celebrate()
				_say(LINES.line_clear[li % LINES.line_clear.size()], 1)

	func _on_bump(c, speed: float) -> void:
		if _orig.on_bump != null:
			_orig.on_bump.call(c, speed)
		if c.tag != "hurdle":
			return
		for id in _hurdle_of:
			if is_same(_g.level.colliders.items[id], c):
				_break_line(_hurdle_of[id][0])

	func _break_line(li: int) -> void:
		if line_done[li] or line_next[li] == 0:
			return
		line_next[li] = 0
		if not line_grumbled[li]:
			line_grumbled[li] = true
			_g.dialogue.say_one(LINES.line_broken, 0)

	func _update_lines() -> void:
		var p = _g.player
		for li in props.lines.size():
			if line_done[li]:
				continue
			var line: Dictionary = props.lines[li]
			var obs: Array = line.obstacles
			if not told_lines and _dist(obs[0].x, obs[0].z) < 24.0 and p.z < obs[0].z and _g.urge == null:
				told_lines = true
				_hint("road_lines", "Flags mean [b]hurdles[/b]: white on your left, red on your right. Clear all three in one go, without a touch, for extra Glory.", 8)
			if line_next[li] == 0:
				continue
			_want = "Hurdles: %d/%d. Jump the next one (%s) without touching it." % [line_next[li], obs.size(), Controls.label("jump")]
			# Ridden past the next one, or wandered off: the round is over.
			var o: Dictionary = obs[line_next[li]]
			var along: float = (p.x - o.x) * line.dx + (p.z - o.z) * line.dz
			var aside: float = absf((p.x - o.x) * line.dz - (p.z - o.z) * line.dx)
			if (along > 3.5 and p.grounded) or aside > 14.0 or along < -30.0:
				_break_line(li)

	# ------------------------------------------------------------------ cut-throughs

	func _update_shortcuts() -> void:
		var g = _g
		if not g.knight.mounted():
			return
		var o: Dictionary = props.orchard
		if not orchard_seen and _dist(o.x, o.z) < o.r:
			orchard_seen = true
			_pay("orchard", SHORTCUT_GLORY, "Requisitioned an orchard", "road_orchard")
			_say(LINES.orchard, 1, 6.0)
		var b: Dictionary = props.bank
		if not bank_seen and _dist(b.x, b.z) < b.r:
			bank_seen = true
			_pay("bank", SHORTCUT_GLORY, "Surveyed the river", "road_bank")
			_say(LINES.bank, 1, 6.0)

	# ------------------------------------------------------------------ Sir Osric's small detours

	func _urge_id(d: Dictionary) -> String:
		return "road_" + str(d.id)

	func _update_detours(dt: float) -> void:
		var g = _g
		var p = g.player
		for d: Dictionary in detours:
			if d.fired:
				continue
			var mine: bool = g.urge != null and g.urge.id == _urge_id(d)
			if d.state == "wait":
				# Only on the road, heading on, with nothing else going.
				if p.z > d.win0 and p.z < d.win1 and _free() and g.terrain.road_distance(p.x, p.z) < 7.0 and _later.is_empty():
					d.state = "active"
					g.dialogue.say(LINES[d.id + "_urge"], 1)
					g.start_urge({
						"id": _urge_id(d), "label": d.label, "danger": d.danger, "pull": d.pull, "time": d.time,
						"target": {"x": d.x, "z": d.z},
						"on_timeout": _detour_refused.bind(d),
					})
			elif d.state == "active":
				if mine:
					_want = DETOUR_TASK[d.id]
				if not mine:
					# Bucked off, or one of the chapter's own urges took over: let it go.
					d.state = "done"
				elif p.z > d.cut:
					# Ridden on past it. He drops the idea before the next thing starts.
					g.end_urge()
					d.state = "done"
					g.set_knight_mood("sulk", 3.0)
					g.dialogue.say_one([LINES[d.id + "_skip"]], 0)
			# Getting there is what sets it off, whether or not he asked.
			if not d.fired and g.knight.mounted() and _dist(d.x, d.z) < d.reach:
				if g.urge != null and g.urge.id == _urge_id(d):
					g.end_urge()
				d.state = "done"
				d.fired = true
				_arrive(d)

		# The pail comes off its post.
		if pail_t >= 0.0:
			pail_t += dt
			var k := M.clamp01(pail_t / 0.7)
			var pail: Dictionary = props.pail
			var node: Node3D = pail.node
			var rest: Vector3 = pail.rest
			node.position = rest.lerp(Vector3(rest.x + 0.55, pail.ground + 0.17, rest.z + 0.35), k * k)
			node.rotation.x = PI + k * 1.9
			if pail_t > 0.7:
				pail_t = -1.0
				Audio.clank(0.5)

		# Bees keep up with a horse for longer than you would think.
		if bees_t > 0.0:
			bees_t -= dt
			var v: Vector3 = g.knight.head_world()
			g.particles.emit(v.x, v.y + 0.1, v.z, {"count": 1 if Settings.values.reduce_motion else 3, "colors": [0xf2c530, 0x2a211a, 0xf2c530],
				"speed": [1.5, 4.0], "spread": 3.0, "dir": [0, 0.2, 0], "size": [0.03, 0.05], "life": [0.25, 0.6], "gravity": 0.0, "drag": 3.0, "radius": 0.5})

		# The goose sees the horse off, then goes back to its pond.
		var goose = props.goose
		if absf(goose.z - p.z) < 130.0:
			goose_t = maxf(0.0, goose_t - dt)
			if goose_t > 0.0 and _dist(goose.home.x, goose.home.z) > 16.0:
				goose_t = 0.0
			goose.update(dt, g.terrain, p.x, p.z, goose_t > 0.0)
			if goose.honked:
				Audio.squawk()
				if randf() < 0.4:
					g.particles.feathers(goose.x, g.terrain.height(goose.x, goose.z) + 0.5, goose.z, 3)

	func _detour_refused(d: Dictionary) -> void:
		d.state = "done"
		_g.dialogue.say(LINES[d.id + "_skip"], 1)

	func _arrive(d: Dictionary) -> void:
		var g = _g
		match d.id:
			"pail":
				pail_t = 0.0
				Audio.clank(0.9)
				g.particles.dust(d.x, props.pail.ground + 1.2, d.z, 12, 0xffffff)
				g.celebrate()
				_pay("detour_pail", DETOUR_GLORY, "Recovered a holy chalice", "road_pail")
				g.dialogue.say(LINES.pail_win, 1)
			"hive":
				bees_t = 5.0
				Audio.rustle()
				g.set_knight_mood("flinch", 2.6)
				g.player.horse.play("snort")
				_pay("detour_hive", TRAP_GLORY, "Tried on a beehive", "road_hive")
				g.dialogue.say(LINES.hive_stung, 1)
			"goose":
				goose_t = 6.0
				g.set_knight_mood("flinch", 2.0)
				_pay("detour_goose", DETOUR_GLORY, "Faced a dragon", "road_goose")
				g.dialogue.say(LINES.goose_win, 1)

	# ------------------------------------------------------------------ Old Marge's hat

	## Each traveller's update returns true if it put up the marker this frame.
	func _update_hat(dt: float) -> bool:
		var g = _g
		var p = g.player
		var h: Dictionary = props.hat
		var lady = h.lady
		var hang: Vector3 = h.hang
		if hat == "busy":
			# The hat comes down, and she has it on before he has finished the sentence.
			hat_t += dt
			var k := M.clamp01(hat_t / 0.9)
			var node: Node3D = h.node
			var feet := Vector3(lady.root.position.x + 0.2, lady.root.position.y + 1.5, lady.root.position.z + 0.2)
			node.position = hang.lerp(feet, k) + Vector3(0, sin(k * PI) * 0.9, 0)
			node.rotation.x = 0.5 + k * 7.0
			if hat_t >= 0.9:
				hat = "done"
				node.visible = false
				if h.worn != null:
					h.worn.visible = true
				props.give(h.apple)
				lady.mood = "wave"
			return false
		if hat == "done" or absf(hang.z - p.z) > 60.0:
			return false
		if hat == "wait" and _dist(lady.root.position.x, lady.root.position.z) < 17.0 and p.z < hang.z + 4.0 and _free():
			hat = "asked"
			lady.mood = "wave"
			lady.watch = _eye
			g.dialogue.say(LINES.hat_hail, 1)
			_hint("road_hat", "[b]%s[/b] to jump as you pass under the hat. His helmet will do the rest." % Controls.label("jump"), 8)
		# In the air under the branch, with a helmet on top: that is all it takes.
		if g.knight.mounted() and not p.grounded and p.y - h.ground > 0.75 and _dist(hang.x, hang.z) < 1.6:
			hat = "busy"
			hat_t = 0.0
			lady.watch = _eye
			Audio.rustle()
			Audio.clank(0.4)
			g.particles.leaves(hang.x, hang.y, hang.z, 10)
			g.celebrate()
			_pay("hat", FAVOUR_GLORY, "Rescued a hat", "road_hat")
			g.dialogue.say(LINES.hat_done, 1)
			return false
		if hat == "asked" and _dist(hang.x, hang.z) < 32.0:
			_mark(hang.x, hang.y + 0.7, hang.z, "Jump under the hat")
			_want = "Jump (%s) as you pass under the hat in the tree. Or ride on: it costs nothing." % Controls.label("jump")
			return true
		return false

	# ------------------------------------------------------------------ Tam's lamb

	func _update_lamb(dt: float) -> bool:
		var g = _g
		var p = g.player
		var l: Dictionary = props.lamb
		var lm = l.lamb
		var child = l.child
		var cx: float = l.x
		var cz: float = l.z
		if absf(cz - p.z) > 130.0:
			return false
		lm.update(dt, g.terrain, g.level.colliders, p.x, p.z, cx, cz, "home" if lamb == "done" else "stray")
		if lamb == "done":
			return false
		if lamb == "wait" and _dist(cx, cz) < 17.0 and p.z < cz + 4.0 and _free():
			lamb = "asked"
			child.mood = "wave"
			child.watch = _eye
			g.dialogue.say(LINES.lamb_hail, 1)
			_hint("road_lamb", "The lamb walks [b]away from the horse[/b]. Get round behind her and walk her to the boy.", 9)
		if M.hypot(lm.x - cx, lm.z - cz) < 2.8:
			lamb = "done"
			child.mood = "cheer"
			child.watch = _eye
			props.give(l.apple)
			if g.knight.mounted():
				g.celebrate()
			_pay("lamb", FAVOUR_GLORY, "Returned a lost lamb", "road_lamb")
			g.dialogue.say(LINES.lamb_done, 1)
			return false
		if lamb == "asked" and _dist(cx, cz) < 50.0:
			_mark(lm.x, g.terrain.height(lm.x, lm.z) + 1.5, lm.z, "Walk her back to Tam")
			_want = "The lamb moves away from the horse. Get round behind her and walk her to the boy. Or ride on."
			return true
		return false

	# ------------------------------------------------------------------ Odo's cart

	func _cart_rear() -> Vector2:
		var c: Dictionary = props.cart
		return Vector2(c.x - c.dx * 1.4, c.z - c.dz * 1.4)

	func _aim_kick() -> int:
		var c: Dictionary = props.cart
		if cart != "done" and cart != "busy" and _dist(c.x, c.z) < 5.5:
			var p = _g.player
			return 1 if (c.x - p.x) * sin(p.yaw) + (c.z - p.z) * cos(p.yaw) >= 0.0 else -1
		return _orig.aim_kick.call() if _orig.aim_kick != null else -1

	func _on_kick(x: float, z: float, dx: float, dz: float) -> void:
		if _orig.on_kick != null:
			_orig.on_kick.call(x, z, dx, dz)
		var g = _g
		var c: Dictionary = props.cart
		if cart == "done" or cart == "busy" or g.mode != "play" or M.hypot(x - c.x, z - c.z) > 2.7:
			return
		cart_kicks += 1
		cart_rock = 1.0
		Audio.thud(1.0)
		Audio.creak()
		g.cam.shake(0.3)
		g.particles.dust(x, g.terrain.height(x, z) + 0.5, z, 8)
		if cart_kicks == 1:
			if cart == "wait":
				cart = "asked"
			c.pedlar.watch = _eye
			g.dialogue.say(LINES.cart_rocked, 1)
		else:
			cart = "busy"
			c.stuck.enabled = false
			c.pedlar.mood = "cheer"
			c.pedlar.watch = _eye
			props.give(c.hay)
			if g.knight.mounted():
				g.celebrate()
			_pay("cart", FAVOUR_GLORY, "Unstuck a pedlar", "road_cart")
			g.dialogue.say(LINES.cart_done, 1)

	func _update_cart(dt: float) -> bool:
		var g = _g
		var p = g.player
		var c: Dictionary = props.cart
		if absf(c.z - p.z) > 130.0:
			return false
		if cart_rock > 0.0 or cart == "busy":
			cart_rock = maxf(0.0, cart_rock - dt * 1.6)
			if cart == "busy":
				cart_out = minf(1.0, cart_out + dt / 1.3)
				if cart_out >= 1.0:
					cart = "done"
					# It has stopped where the horse may be standing: only solid again once clear.
					c.free.enabled = _dist(c.x + c.dx * 1.7, c.z + c.dz * 1.7) > 2.6
			props.pose_cart(M.ease_out(cart_out), sin(_t * 19.0) * 0.07 * cart_rock)
		elif cart == "done" and not c.free.enabled and _dist(c.x + c.dx * 1.7, c.z + c.dz * 1.7) > 2.6:
			c.free.enabled = true
		if cart == "done" or cart == "busy":
			return false
		if cart == "wait" and _dist(c.x, c.z) < 17.0 and p.z < c.z + 4.0 and _free():
			cart = "asked"
			c.pedlar.mood = "wave"
			c.pedlar.watch = _eye
			g.dialogue.say(LINES.cart_hail, 1)
			_hint("road_cart", "[b]%s[/b] to kick the back of the cart. Once will not do it." % Controls.label("kick"), 8)
		if cart == "asked" and _dist(c.x, c.z) < 32.0:
			var r := _cart_rear()
			_mark(r.x, g.terrain.height(r.x, r.y) + 2.3, r.y, "Kick the cart")
			_want = "Kick the back of the cart (%s): %d/2. Or ride on: it costs nothing." % [Controls.label("kick"), cart_kicks]
			return true
		return false
