# Sir Osric at home: retired, on foot, and in charge of nothing he admits to.
# He potters about the homestead, sits by the fire, admires whatever was just built (and
# takes the credit), greets the squire home, hands out errands, and is no use at all in
# a raid (he hides behind the stable and shouts advice).
# Use as:  const HomeNpcM = preload("res://scripts/survival/home_npc.gd")
#          var osric = HomeNpcM.HomeNpc.new(game)    # game: MainGame (see "for Sir Osric")
#          osric.update(dt)   osric.prompt()   osric.interact()   osric.on_built(kind) ...
#
# His body is the horse game's knight (scripts/actors/knight.gd) out of the saddle: the
# knight's own update() is given a state it does not know ("home"), so it only applies
# the pose set here and swings the cape and plume.
#
# What he needs from the game (MainGame):
#   g.world, g.hero, g.base, g.dialogue_say(key, priority), g.say_lines(lines, priority),
#   g.give(id, n, at) -> int, g.take_for_errand(cost) -> bool, g.stores_for("build"),
#   g.squire_name, g.raid_active(), g.toast(text, kind)
extends RefCounted

const KnightM = preload("res://scripts/actors/knight.gd")
const HumanoidM = preload("res://scripts/actors/humanoid.gd")
const M = preload("res://scripts/core/mathx.gd")
const LinesHome = preload("res://scripts/survival/lines_home.gd")
const BuildM = preload("res://scripts/survival/building.gd")
const Items = preload("res://scripts/survival/items.gd")
const InvM = preload("res://scripts/survival/inventory.gd")

## How close the squire must be to talk to him.
const TALK_REACH := 3.0
## Seconds between his unprompted remarks while the squire is about.
const CHAT_EVERY := Vector2(55.0, 110.0)


class HomeNpc:
	const N = preload("res://scripts/survival/home_npc.gd")

	var g
	var knight
	var root: Node3D
	var x := 3.0
	var z := 2.0
	var yaw := 0.0
	## What he is doing: idle | walk | sit | admire | cower | talk | sleep
	var act := "idle"
	var act_t := 0.0
	var _goal = null  # Vector2 he is walking to
	var _then := "idle"  # what he does when he gets there
	var _look_at = null  # Vector2 he faces while standing
	var _phase := 0.0
	var _chat_t := 40.0
	var _idle_t := 6.0
	var _time := 0.0
	## The errand he has handed out (an ERRANDS entry's id), or "".
	var errand := ""
	## Errands already done (ids), in order.
	var done: Array = []
	var _asked_day := 0
	var _seat = null  # Structure he sits at (fire or throne)
	var _away_t := 0.0  # how long the squire has been away from home
	var _was_home := true
	var _raid_line_t := 0.0

	func _init(game) -> void:
		g = game
		knight = N.KnightM.Knight.new()
		knight.state = "home"
		root = knight.root
		root.name = "SirOsric"

	func place(px: float, pz: float, pyaw := 0.0) -> void:
		x = px
		z = pz
		yaw = pyaw
		_goal = null
		act = "idle"
		_ground()

	func _ground() -> void:
		var y: float = g.world.height(x, z)
		root.position = Vector3(x, y, z)
		root.rotation.y = yaw

	func dist_to_hero() -> float:
		return Vector2(g.hero.x - x, g.hero.z - z).length()

	# ------------------------------------------------------------------ talking

	## The prompt over his head when the squire is near, or null.
	func prompt():
		if dist_to_hero() > N.TALK_REACH or g.hero.mounted:
			return null
		var e := _errand()
		if not e.is_empty() and e.has("want") and g.stores_for("build").has_all(e.want):
			return {"text": "Give Sir Osric %s" % N.InvM.cost_text(e.want), "sub": "He asked for it. He will act surprised."}
		return {"text": "Talk to Sir Osric", "sub": ""}

	func interact() -> void:
		_face_hero()
		act = "talk"
		act_t = 0.0
		if g.raid_active():
			g.dialogue_say("raid_during", 1)
			return
		var e := _errand()
		if not e.is_empty():
			if _errand_met(e):
				_finish_errand(e)
			else:
				g.dialogue_say("errand_waiting", 1)
				g.toast("Sir Osric wants: %s" % e.text, "info")
			return
		var next := _pick_errand()
		if not next.is_empty():
			errand = next.id
			_asked_day = int(g.world.day)
			g.say_lines(next.ask, 1)
			g.toast("New errand: %s" % next.text, "good")
			Audio.ui_click()
			return
		g.dialogue_say("talk", 1)

	func _errand() -> Dictionary:
		if errand == "":
			return {}
		for e in N.LinesHome.ERRANDS:
			if e.id == errand:
				return e
		return {}

	func _errand_met(e: Dictionary) -> bool:
		if e.has("build"):
			return g.base.has_kind(str(e.build))
		if e.has("want"):
			return g.stores_for("build").has_all(e.want)
		return true

	func _finish_errand(e: Dictionary) -> void:
		if e.has("want") and not g.take_for_errand(e.want):
			g.dialogue_say("errand_waiting", 1)
			return
		done.append(e.id)
		errand = ""
		var at := Vector3(x, g.world.height(x, z) + 1.0, z)
		var got: Array[String] = []
		for r in e.get("reward", []):
			g.give(str(r[0]), int(r[1]), at)
			got.append(N.Items.label(str(r[0]), int(r[1])))
		g.dialogue_say("errand_done", 1)
		if not got.is_empty():
			g.toast("Sir Osric gives you %s" % ", ".join(got), "good")
		if done.size() % 4 == 0:
			Audio.fanfare()
		else:
			Audio.checkpoint()
		act = "admire"
		act_t = 0.0

	## The next errand he would think of today: not done, not too early, and (for
	## build errands) not built already.
	func _pick_errand() -> Dictionary:
		var day := int(g.world.day)
		for e in N.LinesHome.ERRANDS:
			if e.id in done or int(e.get("min_day", 1)) > day:
				continue
			if e.has("build") and g.base.has_kind(str(e.build)):
				done.append(e.id)  # built before he thought of it: his idea all the same
				continue
			return e
		return {}

	## For the HUD: "Sir Osric wants: 6 mushrooms (2 / 6)".
	func errand_text() -> String:
		var e := _errand()
		if e.is_empty():
			return ""
		if e.has("want"):
			var st = g.stores_for("build")
			var bits: Array[String] = []
			for id in e.want:
				bits.append("%d / %d" % [mini(st.count(id), int(e.want[id])), int(e.want[id])])
			return "%s  (%s)" % [e.text, ", ".join(bits)]
		return str(e.text)

	# ------------------------------------------------------------------ what he notices

	func on_built(s: Dictionary) -> void:
		var key := "built_" + str(s.kind)
		g.dialogue_say(key if N.LinesHome.LINES.has(key) else "built_other", 1)
		_walk_to(Vector2(float(s.x), float(s.z)), 2.2 + float(N.BuildM.info(s.kind).get("r", 1.0)), "admire")

	func on_upgraded(s: Dictionary) -> void:
		var key := "up_" + str(s.kind)
		if s.kind == "bed":
			key = "built_bed"
		elif s.kind in ["stone_wall", "stone_gate"]:
			key = "up_palisade"
		g.dialogue_say(key if N.LinesHome.LINES.has(key) else "built_other", 1)
		_walk_to(Vector2(float(s.x), float(s.z)), 2.5 + float(N.BuildM.info(s.kind).get("r", 1.0)), "admire")

	func on_repaired() -> void:
		g.dialogue_say("repaired", 0)

	func on_lost(kind: String) -> void:
		g.dialogue_say("structure_lost", 1, {"thing": N.BuildM.name_of(kind).to_lower()})

	func on_raid_warn() -> void:
		g.dialogue_say("raid_warn", 2)

	func on_raid_start() -> void:
		g.dialogue_say("raid_start", 2)
		_hide()

	func on_raid_won() -> void:
		g.dialogue_say("raid_won", 2)
		act = "admire"
		act_t = 0.0
		_goal = null

	func on_morning() -> void:
		g.dialogue_say("morning", 1)

	func on_no_sleep_raid() -> void:
		g.dialogue_say("no_sleep_raid", 1)

	## The squire came back home. died: they woke at the bed after a fall.
	func on_squire_home(died: bool) -> void:
		if died:
			g.dialogue_say("welcome_died", 1)
		elif g.world.is_night():
			g.dialogue_say("welcome_night", 1)
		else:
			g.dialogue_say("welcome", 0)

	## Something worth a remark was carried home ({item: n}).
	func on_brought(totals: Dictionary) -> void:
		var key := "bring_generic"
		var best := 0
		for id in totals:
			var n := int(totals[id])
			var k := ""
			if id in ["wood", "hardwood"]:
				k = "bring_wood"
			elif id in ["stone", "flint"]:
				k = "bring_stone"
			elif id in ["iron_ore", "coal", "iron"]:
				k = "bring_ore"
			elif id in ["meat_raw", "meat_cooked", "fish_raw"]:
				k = "bring_meat"
			elif id in ["fang", "fruit", "resin"]:
				k = "bring_rare"
			if k != "" and n > best:
				best = n
				key = k
		g.dialogue_say(key, 0)

	# ------------------------------------------------------------------ moving about

	func _walk_to(at: Vector2, stop: float, then: String) -> void:
		var d := at - Vector2(x, z)
		if d.length() <= stop:
			_look_at = at
			act = then
			act_t = 0.0
			return
		_goal = at - d.normalized() * stop
		_look_at = at
		_then = then
		act = "walk"
		act_t = 0.0

	func _face_hero() -> void:
		_goal = null
		_look_at = Vector2(g.hero.x, g.hero.z)

	## Behind the stable if there is one; behind the fire if not; under the bed if he can.
	func _hide() -> void:
		var home: Dictionary = g.world.home
		var spot := Vector2(float(home.x) - 4.0, float(home.z) - 6.0)
		var st = null
		for s in g.base.list:
			if s.kind == "house":
				st = s
				break
			if s.kind == "stable" and st == null:
				st = s
		if st != null:
			var back := Vector2(-sin(float(st.yaw)), -cos(float(st.yaw))) * (float(N.BuildM.info(st.kind).r) + 1.4)
			spot = Vector2(float(st.x), float(st.z)) + back
		_walk_to(spot, 0.3, "cower")

	func _wander() -> void:
		var home: Dictionary = g.world.home
		var night: bool = g.world.is_night()
		# Seats: the throne first (it is his), then the campfire.
		_seat = null
		for s in g.base.list:
			if s.kind == "throne":
				_seat = s
				break
			if s.kind == "campfire" and _seat == null:
				_seat = s
		if _seat != null and (night or randf() < 0.45):
			var sx := float(_seat.x)
			var sz := float(_seat.z)
			if _seat.kind == "throne":
				_walk_to(Vector2(sx, sz), 0.15, "sit")
			else:
				var a := randf_range(-PI, PI)
				var at := Vector2(sx + sin(a) * 1.7, sz + cos(a) * 1.7)
				_walk_to(at, 0.1, "sit")
				_look_at = Vector2(sx, sz)
			return
		if night and g.base.has_kind("bedroll") and randf() < 0.5:
			var bed = g.base.nearest(float(home.x), float(home.z), 9999.0, ["bedroll", "bed"])
			if bed != null:
				_walk_to(Vector2(float(bed.x), float(bed.z)), 0.2, "sleep")
				return
		# Inspect something. Loudly.
		if not g.base.list.is_empty() and randf() < 0.5:
			var s = g.base.list[randi() % g.base.list.size()]
			_walk_to(Vector2(float(s.x), float(s.z)), 1.8 + float(N.BuildM.info(s.kind).get("r", 1.0)), "admire")
			return
		var r := float(home.get("radius", 30.0)) * 0.35
		var p := Vector2(float(home.x) + randf_range(-r, r), float(home.z) + randf_range(-r, r))
		_walk_to(p, 0.2, "idle")

	# ------------------------------------------------------------------ every frame

	func update(dt: float) -> void:
		_time += dt
		act_t += dt
		var p = knight.h.target
		var raid: bool = g.raid_active()
		var home: Dictionary = g.world.home
		var d_hero := dist_to_hero()

		# The squire coming and going.
		var hero_home: bool = Vector2(g.hero.x - float(home.x), g.hero.z - float(home.z)).length() < float(home.get("radius", 30.0)) + 6.0
		if hero_home and not _was_home and _away_t > 90.0 and not raid:
			on_squire_home(false)
		_away_t = 0.0 if hero_home else _away_t + dt
		_was_home = hero_home

		if raid and act != "cower" and act != "walk":
			_hide()
		elif not raid and act == "cower":
			act = "idle"
			act_t = 0.0

		# Step aside when the squire walks into him (or rides).
		if d_hero < (1.6 if g.hero.mounted else 0.9) and act != "walk":
			var away := Vector2(x - g.hero.x, z - g.hero.z)
			if away.length() < 0.01:
				away = Vector2(1, 0)
			away = away.normalized()
			x += away.x * dt * 2.5
			z += away.y * dt * 2.5
			if act == "sit" or act == "sleep":
				act = "idle"
				act_t = 0.0

		match act:
			"walk":
				if _goal == null:
					act = "idle"
				else:
					var dv: Vector2 = _goal - Vector2(x, z)
					var dist := dv.length()
					var run := 0.6 if raid else 0.0
					var sp := 3.8 if raid else 1.35
					yaw = N.M.damp_angle(yaw, atan2(dv.x, dv.y), 6.0, dt)
					if dist < 0.15 or act_t > 40.0:
						_goal = null
						act = _then
						act_t = 0.0
					else:
						var step := minf(dist, sp * dt)
						x += sin(yaw) * step
						z += cos(yaw) * step
						_phase += dt * (1.3 + run * 1.4)
					N.HumanoidM.pose_walk(p, _phase, run)
					if raid:
						p.a_rfwd = 2.4  # one arm up, as if that helps
			"sit":
				N.HumanoidM.pose_sit_talk(p, _time, 1.3)
				if act_t > 50.0 and not g.world.is_night():
					act = "idle"
					act_t = 0.0
			"sleep":
				N.HumanoidM.pose_lie(p, _time)
				if not g.world.is_night():
					act = "idle"
					act_t = 0.0
			"admire":
				if act_t < 2.6:
					N.HumanoidM.pose_cheer(p, _time, 0.7)
				else:
					N.HumanoidM.pose_stand(p, _time, 0.7)
					p.a_rfwd = 1.5  # pointing at it, for posterity
					p.a_relb = 0.1
				if act_t > 5.0:
					act = "idle"
					act_t = 0.0
			"cower":
				N.HumanoidM.pose_cower(p, _time)
				_raid_line_t -= dt
				if _raid_line_t <= 0.0 and d_hero < 25.0:
					_raid_line_t = randf_range(14.0, 24.0)
					g.dialogue_say("raid_during", 0)
			"talk":
				N.HumanoidM.pose_wave(p, _time, 0.2) if act_t < 1.2 else N.HumanoidM.pose_stand(p, _time, 0.2)
				if act_t > 4.0:
					act = "idle"
					act_t = 0.0
			_:
				N.HumanoidM.pose_stand(p, _time, 0.4)
				_idle_t -= dt
				if _idle_t <= 0.0 and not raid:
					_idle_t = randf_range(7.0, 16.0)
					_wander()

		# Turn to whatever he is looking at (the squire, when they are close and not busy).
		if act != "walk":
			var look = _look_at
			if d_hero < 5.0 and act in ["idle", "talk"]:
				look = Vector2(g.hero.x, g.hero.z)
			if look != null:
				var dv2: Vector2 = look - Vector2(x, z)
				if dv2.length() > 0.2:
					yaw = N.M.damp_angle(yaw, atan2(dv2.x, dv2.y), 3.0, dt)

		# Remarks while the squire is about.
		_chat_t -= dt
		if _chat_t <= 0.0:
			_chat_t = randf_range(N.CHAT_EVERY.x, N.CHAT_EVERY.y)
			if d_hero < 22.0 and not raid:
				var hungry: bool = g.needs.hunger < 30.0
				if hungry and randf() < 0.5:
					g.dialogue_say("hungry", 0)
				elif g.pack_weight01() > 0.95 and randf() < 0.5:
					g.dialogue_say("squire_overloaded", 0)
				else:
					g.dialogue_say("idle_night" if g.world.is_night() else "idle", 0)

		_ground()
		if act == "sit" and _seat != null and _seat.kind == "throne":
			root.position.y += 0.18
		knight.update(dt, null, 0.0, 0.0)

	# ------------------------------------------------------------------ saving

	func to_save() -> Dictionary:
		return {"x": x, "z": z, "yaw": yaw, "errand": errand, "done": done.duplicate(), "asked": _asked_day}

	func from_save(d) -> void:
		if not (d is Dictionary):
			return
		place(float(d.get("x", x)), float(d.get("z", z)), float(d.get("yaw", 0.0)))
		errand = str(d.get("errand", ""))
		done = []
		for id in d.get("done", []):
			done.append(str(id))
		_asked_day = int(d.get("asked", 0))
