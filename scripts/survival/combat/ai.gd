# What the creatures think: idle, wander, notice, chase, circle, attack, flee, return,
# raid. One state machine for every kind; the numbers in creatures.gd STATS make a wolf
# a wolf and a bear a bear.
# Use as:  const AI = preload("res://scripts/survival/combat/ai.gd")
#          AI.update(creature, combat, dt)    (combat.gd calls it every frame)
#
# The rules that keep it fair:
#   * Only a few may attack at once (combat.max_attackers, usually one): the others circle
#     and wait their turn for an attack token. A pack never piles in all together.
#   * Every attack has a tell of fixed length (STATS attacks[].tele): the same move always
#     gives the same warning, so it can be learned. Big ones (the bear's slam) also flash.
#   * After an attack comes a recovery: the opening to hit back.
#   * Wolves give up and run when badly hurt, and come back if the pack is still fighting.
#   * Nothing notices the squire all at once: c.aware fills (see _aware_rate) while it can
#     see or hear them, and drains when it cannot. Past 0.3 it stops and stares; at 1 it has
#     seen them ("!", the pack is told). Until then it can be crept up on from behind.
#
# An Attack (STATS kind.attacks[]):
#   id, tele (wind-up seconds), strike (active seconds), recover, dmg, reach (metres past
#   the body), arc (degrees), lunge (metres moved during the strike), kind ("bite" |
#   "blunt" | "claw" | "blade" | "crush": crush cannot be blocked), power (knockback),
#   cd (cooldown), min/max (distance it is used at), speed (the boar's charge),
#   armour (cannot be staggered out of it), then (the next blow of a string: a name, or a few
#   weighed, {"": 0.4, "slash3": 0.6}, where "" ends it), tele_chain (the tell when it comes
#   mid-string), weapon, perilous ("thrust" | "sweep" | "grab": no guard stops it; a red
#   warning shows).
#
# Strings: a blow can run straight into the next, two to four in a row, each from the other
# side. Deflect every one in rhythm and the last throws the attacker badly off balance.
#
# Posture: every creature has a bar that fills as it takes blows and has its own blows
# deflected. It drains again by itself (slower the more hurt it is, faster behind a guard).
# Full, it breaks: the creature reels and is wide open for a deathblow (combat.gd) until it
# gathers itself.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")

## Seconds between looks around.
const THINK := 0.22
## How far from home (their anchor) each kind will follow before giving up.
const LEASH := {"wolf": 75.0, "boar": 40.0, "deer": 60.0, "bear": 45.0, "brigand": 60.0}
## Preferred distance while waiting for a turn to attack.
const RING := {"wolf": 5.0, "boar": 6.5, "deer": 8.0, "bear": 4.2, "brigand": 3.4}

const BARK_SEE := [
	"Oi! That one's got a horse.", "Nice horse. Be a shame if it were ours.", "Look lively, lads. Customer.",
	"Is that a squire? They never have any money.", "Wallet, boots, horse. In that order.",
]
const BARK_HIT := ["Ow. Rude.", "That was my good arm.", "Right. Now it's personal.", "Not the face!"]
const BARK_DIE := ["Tell my mum... actually, don't.", "I regret... most things.", "Worth it. Wasn't worth it."]


static func update(c, cb, dt: float) -> void:
	c.state_t += dt
	c.act_t += dt
	c.cooldown -= dt
	c.think_t -= dt
	c.block_t -= dt
	c.bark_t -= dt
	c.since_hurt += dt
	c.trample_cd -= dt
	if c.blocking and c.block_t <= 0.0:
		c.blocking = false
		if c.act == "block":
			c.act = ""
	c.perilous_t = maxf(0.0, c.perilous_t - dt)
	c.alarm_t = maxf(0.0, c.alarm_t - dt)
	# Posture drains once it has been left alone for a moment; a hurt creature steadies slower.
	c.posture_t += dt
	if not c.broken and c.posture_t > (0.8 if c.blocking else 1.4):
		var steady: float = 0.3 + 0.7 * clampf(c.vitals.health / maxf(float(c.vitals.health_max), 1.0), 0.0, 1.0)
		c.posture = maxf(0.0, c.posture - c.posture_max * 0.13 * steady * (2.0 if c.blocking else 1.0) * dt)
	if c.posture_t > 1.6:
		c.guard_n = 0
	if not c.alive():
		c.dead_t += dt
		_drive(c, cb, dt, 0.0, 0.0)
		return
	# Reactions run out by themselves. Broken and not finished off: back on its feet, shaken.
	if (c.act == "hit" or c.act == "stagger") and c.act_t >= c.act_dur:
		c.act = ""
		if c.broken:
			c.broken = false
			c.posture = c.posture_max * 0.4
			c.posture_t = 0.0
			c.drive.move = ""
		if c.state == "attack":
			_end_attack(c, cb)
	if c.think_t <= 0.0:
		c.think_t = THINK + randf() * 0.05
		_perceive(c, cb)
	var busy: bool = c.act == "hit" or c.act == "stagger"
	var want_speed := 0.0
	var want_yaw: float = c.yaw
	var face = null
	# Caught on halfway: it stops what it is doing and stares the squire's way.
	var staring: bool = c.aware > 0.3 and c.state in ["idle", "wander", "camp"] and cb.hero_alive()
	if staring:
		face = cb.hero_pos()
	if not busy:
		match c.state:
			"idle":
				if staring:
					c.act = ""
				else:
					_idle(c, cb)
			"wander":
				if not staring:
					var r := _go_to(c, c.goal, c.stats.walk, 1.0)
					want_speed = r.x
					want_yaw = r.y
					if r.z < 1.2 or c.state_t > 25.0:
						_go(c, "idle")
			"camp":
				c.act = "sit" if c.kind == "brigand" else ""
			"notice":
				face = cb.target_pos(c)
				if c.state_t > (0.45 if c.kind != "brigand" else 0.7):
					_after_notice(c, cb)
			"warn":
				face = cb.target_pos(c)
				var d: float = cb.target_dist(c)
				c.act = "roar" if c.kind == "bear" else ""
				if c.kind == "boar" and fmod(c.state_t, 2.6) < 1.1:
					c.act = "windup"
					c.act_t = fmod(c.state_t, 2.6)
					c.act_dur = 1.1
				if d < (7.0 if c.kind == "boar" else 9.0) or c.aggro:
					c.act = ""
					_go(c, "chase")
				elif d > 18.0:
					c.act = ""
					_go(c, "idle")
			"wary":
				var tp: Vector3 = cb.target_pos(c)
				var d: float = cb.target_dist(c)
				face = tp
				if d < 6.0 or c.aggro:
					_go(c, "chase")
				elif d > 32.0:
					_go(c, "idle")
				else:
					# Keep a polite, watchful distance.
					var away := Vector2(c.x - tp.x, c.z - tp.z).normalized()
					var goal := Vector3(tp.x, 0, tp.z) + Vector3(away.x, 0, away.y).rotated(Vector3.UP, c.circle_dir * 0.5) * 12.0
					var r := _go_to(c, goal, c.stats.walk * 1.2, 1.0)
					want_speed = r.x if r.z > 1.0 else 0.0
					want_yaw = r.y
			"chase":
				var tp: Vector3 = cb.target_pos(c)
				var d: float = cb.target_dist(c)
				var r := _go_to(c, tp, c.stats.run * (0.85 if c.raid else 1.0), 1.0)
				want_speed = r.x
				want_yaw = r.y
				face = tp
				if d < RING[c.kind] + 1.5:
					_go(c, "fight")
				elif _leashed(c, cb):
					_go(c, "return")
			"fight":
				var res := _fight(c, cb, dt)
				want_speed = res.x
				want_yaw = res.y
				face = cb.target_pos(c)
			"attack":
				var res := _attack(c, cb, dt)
				want_speed = res.x
				want_yaw = res.y
				if c.attack.get("id", "") != "charge":
					face = cb.target_pos(c)
			"flee":
				var tp: Vector3 = cb.target_pos(c) if c.target != null else Vector3(c.x, 0, c.z) - Vector3(sin(c.yaw), 0, cos(c.yaw)) * 10.0
				var away := Vector2(c.x - tp.x, c.z - tp.z)
				if away.length() < 0.1:
					away = Vector2(randf() - 0.5, randf() - 0.5)
				away = away.normalized()
				var goal := Vector3(c.x + away.x * 20.0, 0, c.z + away.y * 20.0)
				var r := _go_to(c, goal, c.stats.run, 1.0)
				want_speed = r.x
				want_yaw = r.y
				var far: float = cb.target_dist(c)
				if c.kind == "wolf" and c.state_t > 5.0 and c.vitals.health > float(c.vitals.health_max) * 0.2 and cb.pack_fighting(c):
					_go(c, "chase")
				elif c.state_t > 14.0 or far > 55.0:
					c.aggro = false
					_go(c, "return" if not c.raid else "gone")
			"return":
				var r := _go_to(c, c.anchor, c.stats.trot, 1.0)
				want_speed = r.x
				want_yaw = r.y
				# Licks its wounds on the way home (not while the squire it felled lies there: it
				# keeps what it took, should they get back up).
				if not cb.downed():
					c.vitals.health = minf(float(c.vitals.health_max), c.vitals.health + float(c.vitals.health_max) * 0.08 * dt)
				if r.z < 2.0:
					c.aggro = false
					c.aware = 0.0
					_go(c, "camp" if c.camp != null else "idle")
			"raid":
				var r := _raid(c, cb, dt)
				want_speed = r.x
				want_yaw = r.y
			"siege":
				var r := _siege(c, cb, dt)
				want_speed = r.x
				want_yaw = r.y
			"gone":
				var away := Vector2(c.x - cb.home_x(), c.z - cb.home_z()).normalized()
				var r := _go_to(c, Vector3(c.x + away.x * 30.0, 0, c.z + away.y * 30.0), c.stats.trot, 1.0)
				want_speed = r.x
				want_yaw = r.y
	if face != null and c.state != "attack" and c.state != "camp":
		var fv: Vector3 = face
		var dist := Vector2(fv.x - c.x, fv.z - c.z).length()
		# Standing or circling slowly: turn to face the target.
		if want_speed < c.stats.walk * 1.6 or c.state == "fight" and dist < 3.0:
			if c.state != "fight" or want_speed < 0.3:
				want_yaw = atan2(fv.x - c.x, fv.z - c.z)
	c.drive.look = (face + Vector3(0, 1.0, 0)) if face != null else null
	_drive(c, cb, dt, want_speed if not busy else 0.0, want_yaw)


# ------------------------------------------------------------------ looking and listening

static func _perceive(c, cb) -> void:
	if not cb.hero_alive():
		if c.state in ["chase", "fight", "attack", "notice", "warn", "wary"]:
			c.aggro = false
			if c.state == "attack":
				_end_attack(c, cb)
			_go(c, "return" if not c.raid else "raid")
		return
	if c.state in ["idle", "wander", "camp", "return"] or (c.state == "raid" and c.target == null):
		var hp: Vector3 = cb.hero_pos()
		var dx: float = hp.x - c.x
		var dz: float = hp.z - c.z
		var d := sqrt(dx * dx + dz * dz)
		var sight: float = c.stats.sight * (1.0 if not cb.night() or c.kind == "wolf" else 0.65)
		if c.state == "camp":
			sight *= 0.8
		var ang := absf(M.angle_diff(c.yaw, atan2(dx, dz))) * 2.0
		var seen: bool = d < sight and ang < deg_to_rad(c.stats.fov)
		if c.state == "raid":
			# Raiders are not creeping about: anything they see or hear, they go for.
			if seen or d < 3.5 or (cb.hero_loud() > 0.5 and d < 14.0) or (cb.hero_loud() > 1.5 and d < 26.0):
				c.target = "hero"
				_go(c, "chase")
			return
		if c.state == "return" and not (d < 8.0):
			# Giving up on the way home: the "?" over its head drains away.
			c.aware = maxf(0.0, c.aware - 0.3 * (THINK + 0.025))
			return
		# It catches on over a moment rather than all at once: a "?" fills over its head.
		c.aware = clampf(c.aware + _aware_rate(c, cb, d, sight, seen) * (THINK + 0.025), 0.0, 1.0)
		if c.aware >= 1.0:
			_spotted(c, cb)
	# Wolves keep clear of a torch at night unless already hurt.
	c.torch_fear = 1.0 if (c.kind == "wolf" and cb.hero_torch() and cb.night() and c.vitals.health > float(c.vitals.health_max) * 0.5) else 0.0


## How fast it is catching on to the squire, per second (below 0: forgetting).
## Seen: quick close up, slow far off; slower still if they walk, quicker if they run or
## ride. Heard: a sprint or a gallop carries, and a careless step right behind it.
static func _aware_rate(c, cb, d: float, sight: float, seen: bool) -> float:
	var loud: float = cb.hero_loud()
	var quiet: bool = cb.hero_quiet()
	var rate := 0.0
	if seen:
		var near := 1.0 - clampf(d / maxf(sight, 1.0), 0.0, 1.0)
		rate = 6.0 if d < 3.0 else lerpf(0.3, 2.4, near * near)
		rate *= 0.55 if quiet else 1.0 + 0.4 * loud
		if cb.hero.mounted:
			rate *= 1.4  # a horse is hard to miss
	var heard := 0.0
	if (loud > 1.5 and d < 26.0) or (loud > 0.5 and d < 14.0):
		heard = 1.2
	elif not quiet and d < 3.5:
		heard = 1.5
	elif d < 1.5:
		heard = 0.45
	rate = maxf(rate, heard)
	if rate <= 0.0:
		return -0.3
	if c.kind == "deer":
		rate *= 1.5  # all ears
	if c.state == "camp":
		rate *= 0.7  # dozing by the fire
	elif c.state == "return":
		rate *= 2.0  # still on edge
	return rate


## Seen. The "!" goes up, the pack hears of it, and a brigand may say something.
static func _spotted(c, cb) -> void:
	c.aware = 1.0
	c.alarm_t = 1.4
	c.target = "hero"
	_go(c, "notice")
	cb.pack_alert(c)
	cb.spotted(c)
	if c.kind == "brigand" and c.bark_t <= 0.0 and randf() < 0.5:
		c.bark_t = 12.0
		cb.bark(c, BARK_SEE[randi() % BARK_SEE.size()])


static func _after_notice(c, cb) -> void:
	match c.kind:
		"deer":
			_go(c, "flee")
			c.drive.style = "bound"
		"boar":
			_go(c, "chase" if c.aggro or cb.danger() > 0.6 or cb.night() else "warn")
		"bear":
			_go(c, "chase" if c.aggro or cb.target_dist(c) < 14.0 else "warn")
		"wolf":
			var bold: bool = c.aggro or c.raid or cb.night() or cb.danger() > 0.45
			_go(c, "chase" if bold else "wary")
		_:
			_go(c, "chase")


## Hurt: wake up and fight back (or run, if it is a deer).
static func provoked(c, cb) -> void:
	if c.aware < 1.0:
		c.alarm_t = 1.0
	c.aware = 1.0
	c.aggro = true
	c.target = "hero" if c.target == null or c.target is Dictionary and not c.raid else c.target
	if c.raid and c.target is Dictionary:
		c.target = "hero"
	if c.kind == "deer":
		if c.state != "flee":
			_go(c, "flee")
			c.drive.style = "bound"
		return
	if c.state in ["idle", "wander", "camp", "warn", "wary", "notice", "return", "raid", "siege"]:
		_go(c, "chase")
	cb.pack_alert(c)


static func _leashed(c, cb) -> bool:
	if c.raid:
		return false
	return Vector2(c.x - c.anchor.x, c.z - c.anchor.z).length() > LEASH[c.kind]


static func _idle(c, cb) -> void:
	c.act = ""
	if c.kind == "deer" or c.kind == "boar":
		c.act = "graze" if fmod(c.state_t + c.id * 1.7, 9.0) < 5.0 else ""
	if c.state_t > 4.0 + fmod(c.id * 2.3, 5.0):
		var a := randf() * TAU
		var r := 4.0 + randf() * 10.0
		c.goal = c.anchor + Vector3(sin(a) * r, 0, cos(a) * r)
		c.act = ""
		_go(c, "wander")


# ------------------------------------------------------------------ fighting

## Circle and wait for a turn; take it when it comes. Returns (speed, yaw, -).
static func _fight(c, cb, dt: float) -> Vector3:
	var tp: Vector3 = cb.target_pos(c)
	var d: float = cb.target_dist(c)
	c.act = "block" if c.blocking else ""
	if d > RING[c.kind] + 5.0:
		_go(c, "chase")
		return Vector3(0, c.yaw, 0)
	if _leashed(c, cb):
		_go(c, "return")
		return Vector3(0, c.yaw, 0)
	# Wolves that are badly hurt give up for a while.
	if c.kind == "wolf" and c.vitals.health < float(c.vitals.health_max) * 0.3 and not c.raid:
		_go(c, "flee")
		return Vector3(0, c.yaw, 0)
	var keep: float = RING[c.kind] + c.torch_fear * 2.5
	if c.cooldown <= 0.0 and not c.blocking and c.torch_fear < 0.5:
		var atk := _choose_attack(c, d)
		if not atk.is_empty() and cb.take_token(c):
			if d <= float(atk.max) + 0.2:
				_start_attack(c, cb, atk)
				return Vector3(0, atan2(tp.x - c.x, tp.z - c.z), 0)
			# Close in until it is in range.
			var r := _go_to(c, tp, c.stats.run * 0.8, 1.0)
			return Vector3(r.x, r.y, 0)
	# Circle at a distance, now and then changing direction; wolves dart in and out.
	if randf() < dt * 0.25:
		c.circle_dir = -c.circle_dir
	var away := Vector2(c.x - tp.x, c.z - tp.z)
	if away.length() < 0.01:
		away = Vector2(1, 0)
	away = away.normalized()
	var ang: float = atan2(away.x, away.y) + c.circle_dir * 0.55
	var ring := keep + (sin(c.state_t * 1.3 + c.id) * 1.2 if c.kind == "wolf" else 0.0)
	var goal := Vector3(tp.x + sin(ang) * ring, 0, tp.z + cos(ang) * ring)
	var spd: float = c.stats.walk * 1.3 if c.kind != "wolf" else c.stats.trot * 0.7
	var r := _go_to(c, goal, spd, 0.8)
	if r.z < 0.4:
		return Vector3(0, atan2(tp.x - c.x, tp.z - c.z), 0)
	return Vector3(r.x, r.y, 0)


static func _choose_attack(c, d: float) -> Dictionary:
	var list: Array = c.stats.attacks
	var best: Dictionary = {}
	var total := 0.0
	var pool: Array = []
	for a: Dictionary in list:
		if a.max <= 0.0:
			continue
		if a.has("weapon") and a.weapon != c.weapon():
			continue
		if d < a.min or d > a.max + 3.0:
			continue
		var w: float = a.get("weight", 1.0)
		# Prefer what fits the distance right now.
		if d <= a.max:
			w *= 2.0
		pool.append([a, w])
		total += w
	if pool.is_empty():
		return best
	var pick := randf() * total
	for e: Array in pool:
		pick -= e[1]
		if pick <= 0.0:
			return e[0]
	return pool[pool.size() - 1][0]


static func _start_attack(c, cb, atk: Dictionary) -> void:
	c.attack = atk
	c.hit_done = false
	c.blocking = false
	_begin_string(c, atk)
	_go(c, "attack")
	var tell := "rear" if atk.id == "slam" else "windup"
	c.set_act(tell, atk.tele)
	c.drive.side = 1.0 if randf() < 0.5 else -1.0
	c.drive.move = atk.id
	cb.telegraph(c, atk)


static func _attack(c, cb, dt: float) -> Vector3:
	var atk: Dictionary = c.attack
	var tp: Vector3 = cb.target_pos(c)
	var to_yaw := atan2(tp.x - c.x, tp.z - c.z)
	match c.act:
		"windup", "rear":
			if c.act_t >= c.act_dur:
				c.set_act("slam" if atk.id == "slam" else "strike", atk.strike)
				c.hit_done = false
				if atk.id == "charge":
					# Lock the line of the charge now: it will not turn after this.
					c.goal = Vector3(sin(to_yaw), 0, cos(to_yaw))
					c.yaw = to_yaw
				cb.strike_start(c, atk)
			# Track the target slowly while winding up (fair: dodging sideways late works).
			return Vector3(0, M.damp_angle(c.yaw, to_yaw, 4.0, dt) if atk.id != "charge" or c.act_t < atk.tele * 0.7 else c.yaw, 0)
		"strike", "slam":
			var spd := 0.0
			var yaw: float = c.yaw
			if atk.id == "charge":
				spd = atk.speed
				yaw = atan2(c.goal.x, c.goal.z)
			elif atk.lunge > 0.0:
				spd = atk.lunge / maxf(atk.strike, 0.05) * (1.0 - c.act_u() * 0.5)
				if Vector2(tp.x - c.x, tp.z - c.z).length() < c.radius + 0.9:
					spd = 0.0
			if not c.hit_done:
				cb.creature_strike(c, atk)
			if c.act_t >= c.act_dur or (atk.id == "charge" and c.hit_done and c.act_t > 0.25):
				var nxt := _attack_by_id(c, c.combo_next) if c.combo_next != "" and c.alive() else {}
				# Only carry the string on while the squire is still within a step of it.
				if not nxt.is_empty() and cb.target_dist(c) <= float(nxt.reach) + float(nxt.lunge) + 2.0:
					c.attack = nxt
					c.hit_done = false
					c.combo_i += 1
					c.combo_next = _pick_then(c, nxt)
					c.set_act("windup", float(nxt.get("tele_chain", nxt.tele)))
					c.drive.move = nxt.id
					# The other hand, the other paw: each blow comes from the other side.
					c.drive.side = -c.drive.side
					cb.telegraph(c, nxt)
					return Vector3(0, yaw, 0)
				c.combo_next = ""
				c.set_act("recover", atk.recover)
			return Vector3(spd, yaw, 0)
		"recover":
			if c.act_t >= c.act_dur:
				_end_attack(c, cb)
			return Vector3(0, c.yaw, 0)
	_end_attack(c, cb)
	return Vector3(0, c.yaw, 0)


static func _attack_by_id(c, id: String) -> Dictionary:
	for a: Dictionary in c.stats.attacks:
		if a.id == id:
			return a
	return {}


## A new string starts with this blow: nothing deflected yet, and the next blow decided now
## (so a deflect can tell whether it turned the last one).
static func _begin_string(c, atk: Dictionary) -> void:
	c.combo_i = 0
	c.combo_deflects = 0
	c.combo_next = _pick_then(c, atk)


## The blow that follows this one: "then" is a name, or a few weighed ({"": 0.4, "x": 0.6});
## "" (or one it cannot do with what it holds) ends the string.
static func _pick_then(c, atk: Dictionary) -> String:
	var then = atk.get("then", "")
	var id := ""
	if then is String:
		id = then
	elif then is Dictionary and not then.is_empty():
		var total := 0.0
		for k in then:
			total += float(then[k])
		var pick := randf() * total
		for k in then:
			pick -= float(then[k])
			if pick <= 0.0:
				id = str(k)
				break
	if id == "":
		return ""
	var nxt := _attack_by_id(c, id)
	if nxt.is_empty() or (nxt.has("weapon") and nxt.weapon != c.weapon()):
		return ""
	return id


static func _end_attack(c, cb) -> void:
	c.cooldown = float(c.attack.get("cd", 1.5)) * (0.75 + randf() * 0.5)
	c.act = ""
	c.attack = {}
	c.combo_next = ""
	cb.drop_token(c)
	if c.state == "attack":
		_go(c, "siege" if c.raid and c.target is Dictionary else "fight")


## Straight back at the squire after deflecting a blow: the opening move, with half the tell.
static func counter(c, cb) -> void:
	if not c.alive() or c.broken:
		return
	var first: Dictionary = {}
	for a: Dictionary in c.stats.attacks:
		if a.max <= 0.0 or a.has("perilous"):
			continue
		if a.has("weapon") and a.weapon != c.weapon():
			continue
		first = a
		break
	if first.is_empty():
		return
	c.has_token = true
	c.attack = first
	c.hit_done = false
	c.blocking = false
	_begin_string(c, first)
	_go(c, "attack")
	c.set_act("windup", float(first.tele) * 0.5)
	c.drive.side = 1.0 if randf() < 0.5 else -1.0
	c.drive.move = first.id
	cb.telegraph(c, first)


## Knocked out of an attack (a parry, a broken guard).
static func interrupt(c, cb) -> void:
	if c.state == "attack":
		c.attack = {}
		c.combo_next = ""
		cb.drop_token(c)
		c.cooldown = 1.2
		_go(c, "siege" if c.raid and c.target is Dictionary else "fight")


# ------------------------------------------------------------------ raids

## March on the home; go for whatever is built there, and for the squire if they come close.
static func _raid(c, cb, dt: float) -> Vector3:
	var home := Vector3(cb.home_x(), 0, cb.home_z())
	var s = cb.nearest_structure(c.x, c.z, 16.0)
	if s != null:
		c.target = s
		_go(c, "siege")
		return Vector3(0, c.yaw, 0)
	var r := _go_to(c, home, c.stats.trot if c.kind == "brigand" else c.stats.trot * 1.3, 1.0)
	if r.z < 4.0:
		# Nothing standing: wait about for someone to fight.
		return Vector3(0, c.yaw, 0)
	return Vector3(r.x, r.y, 0)


static func _siege(c, cb, dt: float) -> Vector3:
	var s = c.target
	if not (s is Dictionary) or float(s.get("hp", 1.0)) <= 0.0 or not cb.structure_exists(s):
		c.target = null
		_go(c, "raid")
		return Vector3(0, c.yaw, 0)
	var sp := Vector3(s.x, 0, s.z)
	var d: float = Vector2(c.x - sp.x, c.z - sp.z).length() - float(s.get("r", 1.0)) - c.radius
	if d > 0.9:
		var r := _go_to(c, sp, c.stats.trot, 0.5)
		return Vector3(r.x, r.y, 0)
	if c.cooldown <= 0.0:
		var atk := _choose_attack(c, 0.5)
		if not atk.is_empty():
			_start_attack(c, cb, atk)
	return Vector3(0, atan2(sp.x - c.x, sp.z - c.z), 0)


# ------------------------------------------------------------------ moving

static func _go(c, s: String) -> void:
	if c.state == s:
		return
	c.state = s
	c.state_t = 0.0
	if s != "flee":
		c.drive.style = ""


## Head for a point: returns (speed, yaw, distance left).
static func _go_to(c, p: Vector3, spd: float, slow_r: float) -> Vector3:
	var dx: float = p.x - c.x
	var dz: float = p.z - c.z
	var d := sqrt(dx * dx + dz * dz)
	var s := spd * clampf(d / maxf(slow_r * 2.0, 0.1), 0.0, 1.0)
	return Vector3(s, atan2(dx, dz) if d > 0.05 else c.yaw, d)


## Turn, speed up or slow down, move, collide, stand on the ground, and pose the body.
static func _drive(c, cb, dt: float, want_speed: float, want_yaw: float) -> void:
	var st: Dictionary = c.stats
	if c.alive():
		var dy := M.angle_diff(c.yaw, want_yaw)
		var max_turn: float = st.turn * (0.25 if c.act in ["strike", "slam"] else 1.0) * dt
		var step := clampf(dy, -max_turn, max_turn)
		c.yaw += step
		c.turn = step / maxf(dt, 1e-4)
		# Slow down to turn sharp corners, as anything with legs does.
		var corner := clampf(1.0 - absf(dy) / 2.2, 0.25, 1.0)
		var target := want_speed * corner
		var acc: float = st.accel * dt
		if c.state == "attack" and c.act == "strike" and float(c.attack.get("lunge", 0.0)) > 0.0:
			# A lunge is a spring, not a run-up: it is at full speed at once (a strike is
			# over in a quarter of a second, far too short to get going the usual way).
			c.speed = target
		else:
			c.speed += clampf(target - c.speed, -acc * 1.5, acc)
	else:
		c.speed = M.damp(c.speed, 0.0, 6.0, dt)
		c.turn = 0.0
	var vx: float = sin(c.yaw) * c.speed + c.push.x
	var vz: float = cos(c.yaw) * c.speed + c.push.y
	c.push *= exp(-5.0 * dt)
	var nx: float = c.x + vx * dt
	var nz: float = c.z + vz * dt
	if cb.too_wet(nx, nz):
		nx = c.x
		nz = c.z
		c.speed *= 0.5
	var pos := {"x": nx, "z": nz}
	var hit = cb.collide(pos, c.radius, c)
	if hit != null and c.state == "attack" and c.attack.get("id", "") == "charge" and c.act == "strike" and c.act_t > 0.15:
		# A boar that charges a tree learns something about trees.
		cb.boar_bonk(c)
	c.x = pos.x
	c.z = pos.z
	c.y = cb.ground(c.x, c.z, c.y)
	# Stuck against something while trying to go somewhere: try another way round.
	if want_speed > 1.0 and c.alive():
		var moved := Vector2(c.x - c.last_x, c.z - c.last_z).length()
		if moved < want_speed * dt * 0.2:
			c.stuck_t += dt
			if c.stuck_t > 0.6:
				c.stuck_t = 0.0
				c.circle_dir = -c.circle_dir
				c.push += Vector2(cos(c.yaw), -sin(c.yaw)) * c.circle_dir * 3.0
		else:
			c.stuck_t = 0.0
	c.last_x = c.x
	c.last_z = c.z
	# Pose.
	var d = c.drive
	d.speed = c.speed if c.alive() else 0.0
	d.turn = c.turn
	d.act = c.act if c.alive() else "dead"
	d.act_u = c.act_u()
	d.act_dur = c.act_dur
	d.fight = c.state in ["fight", "attack", "chase", "siege"] or c.aggro
	d.alert = M.damp(d.alert, 1.0 if c.state in ["notice", "warn", "wary"] or c.aggro else 0.0, 4.0, dt)
	d.blocking = c.blocking
	var n: Vector3 = cb.ground_normal(c.x, c.z)
	var fx := sin(c.yaw)
	var fz := cos(c.yaw)
	d.slope_pitch = -(n.x * fx + n.z * fz) / maxf(n.y, 0.3)
	d.slope_roll = (n.x * fz - n.z * fx) / maxf(n.y, 0.3)
	if c.kind == "boar":
		d.style = "charge" if c.state == "attack" and c.attack.get("id", "") == "charge" and c.act == "strike" else ""
	c.root.position = Vector3(c.x, c.y, c.z)
	c.root.rotation.y = c.yaw
