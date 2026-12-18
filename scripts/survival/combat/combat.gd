# The fighting: the squire's blows, guard, parry, roll and lock-on; Pudding's kicks and
# trampling; the creatures (their AI, spawning, camps and raids); and how every hit feels.
# Use as:  const CombatM = preload("res://scripts/survival/combat/combat.gd")
#          var combat = CombatM.Combat.new(world, hero, cam, ev)
#          scene.add_child(combat.root)
#          combat.update(dt)                       # every frame (reads the input itself)
#          ev.on_hero_event -> combat.on_hero_event(name, phase)   # pass the hero's events on
#
# The interface (survival_contract.md), and what was added to it:
#   combat.root, combat.creatures, combat.paused
#   combat.damage(target, amount, from, kind)      target: a creature, or the hero
#   combat.start_raid(strength), combat.raid_active()
#   combat.on_hero_event(name, phase)              "hit" resolves the swing, "end" closes it
#   combat.time_scale() -> float                   below 1 for a few hundredths of a second
#                                                  after a solid hit (hit-stop): multiply the
#                                                  dt given to the hero and the camera by it
#   combat.armor (0..1), combat.has_shield         SYSTEMS sets them from what is worn
#   combat.set_held(info)                          Items.held_info() of the thing in hand
#                                                  (else ev.held.call() is asked, else bare hands)
#   combat.spawn(kind, x, z, ...) -> creature      put one in the world by hand (tests, events)
#   combat.lock                                    the locked-on creature or null
# Events it calls: ev.on_node_hit(id, tool, power), ev.on_loot(kind, pos), ev.on_hero_died(),
# ev.on_mount_down(), ev.on_structure_hit(id, amount), ev.structures(), and if present
# ev.say(who, text), ev.toast(text, kind).
#
# How the squire fights (on foot):
#   attack tapped     light blows, a combo of three (the third is the strongest)
#   attack held       a heavy blow: slower, more stamina, breaks guards and poise
#   block held        guard: most of a blow is stopped and costs stamina instead; raise it
#                     just as a blow comes (PARRY seconds before) and the attacker staggers
#   dodge             a roll the way you are moving; nothing hits you mid-roll
#   lock_on           keep the camera and your blows on one enemy; flick the view to switch
# On horseback: attack swings left or right (whichever side the enemy is), harder the faster
# Pudding goes; kick lets Pudding kick front or back; galloping into small things tramples them.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const AI = preload("res://scripts/survival/combat/ai.gd")
const CreaturesM = preload("res://scripts/survival/combat/creatures.gd")
const FxM = preload("res://scripts/survival/combat/fx.gd")
const SpawnM = preload("res://scripts/survival/combat/spawn.gd")

## How each held thing swings, by its look (HERO's visual ids). dmg and reach are only used
## when SYSTEMS does not say (items.gd held_info has the real ones).
##   arc     degrees of the sweep in front     speed  animation speed (1 = HERO's timing)
##   stam    stamina for a light blow          knock  how far it shoves (m/s of push)
##   poise   poise damage per point of damage  kind   what it is (for sounds and effects)
const WEAPONS := {
	"none": {"dmg": 4.0, "reach": 1.3, "arc": 70.0, "speed": 1.25, "stam": 6.0, "knock": 1.2, "poise": 1.0, "kind": "blunt"},
	"knife": {"dmg": 9.0, "reach": 1.4, "arc": 70.0, "speed": 1.35, "stam": 6.0, "knock": 1.0, "poise": 0.8, "kind": "blade"},
	"club": {"dmg": 15.0, "reach": 1.7, "arc": 100.0, "speed": 0.95, "stam": 10.0, "knock": 3.0, "poise": 1.4, "kind": "blunt"},
	"sword": {"dmg": 30.0, "reach": 2.0, "arc": 120.0, "speed": 1.1, "stam": 9.0, "knock": 1.8, "poise": 1.0, "kind": "blade"},
	"spear": {"dmg": 19.0, "reach": 2.6, "arc": 40.0, "speed": 1.0, "stam": 9.0, "knock": 1.6, "poise": 0.9, "kind": "pierce"},
	"axe_stone": {"dmg": 12.0, "reach": 1.8, "arc": 90.0, "speed": 0.9, "stam": 10.0, "knock": 2.0, "poise": 1.1, "kind": "blade"},
	"axe_iron": {"dmg": 20.0, "reach": 1.9, "arc": 90.0, "speed": 0.95, "stam": 10.0, "knock": 2.2, "poise": 1.2, "kind": "blade"},
	"pick_stone": {"dmg": 10.0, "reach": 1.8, "arc": 70.0, "speed": 0.85, "stam": 11.0, "knock": 2.0, "poise": 1.2, "kind": "pierce"},
	"pick_iron": {"dmg": 16.0, "reach": 1.9, "arc": 70.0, "speed": 0.9, "stam": 11.0, "knock": 2.2, "poise": 1.3, "kind": "pierce"},
	"hammer": {"dmg": 12.0, "reach": 1.6, "arc": 80.0, "speed": 0.9, "stam": 10.0, "knock": 2.8, "poise": 1.4, "kind": "blunt"},
	"torch": {"dmg": 7.0, "reach": 1.6, "arc": 90.0, "speed": 1.1, "stam": 7.0, "knock": 1.2, "poise": 0.8, "kind": "blunt"},
}
## Damage of the three light blows, and of the heavy one, against the weapon's damage.
const COMBO_MULT := [1.0, 1.0, 1.35]
const HEAVY_MULT := 2.2
const HEAVY_STAM := 1.9
const HEAVY_POISE := 2.0
## Attack held longer than this (seconds) becomes a heavy blow; a shorter tap a light one.
const HOLD := 0.22
## Seconds after a blow in which the next tap carries the combo on.
const COMBO_GAP := 0.9
## A blow taken this soon (seconds) after raising the guard is parried.
const PARRY := 0.2
## What gets through a guard (and the stamina it costs per point of damage stopped).
const BLOCK_THROUGH := 0.2
const SHIELD_THROUGH := 0.08
const BLOCK_STAM := 1.3
const SHIELD_STAM := 0.8
const ROLL_STAM := 20.0
## Safe part of a roll (fraction) if the hero cannot say (hero.invulnerable()).
const ROLL_SAFE := [0.06, 0.46]
## Where in a swing the blow lands if the hero never sends its "hit" (fraction, plus a margin).
const HIT_FALLBACK := 0.62
const LOCK_RANGE := 25.0
const UNLOCK_RANGE := 32.0
## Galloping faster than this tramples; this share of blows taken in the saddle hits Pudding.
const TRAMPLE_SPEED := 7.5
const HORSE_SHARE := 0.65
## Pudding's kicks: [when the hoof lands (s), how far from her middle (m), damage].
const KICK_BACK := [0.19, 1.9, 26.0]
const KICK_FRONT := [0.33, 2.2, 20.0]


class Combat:
	var root := Node3D.new()
	var world
	var hero
	var cam
	var ev: Dictionary
	var creatures: Array = []
	var paused := false
	var fx
	var spawner
	## Locked-on creature, or null.
	var lock = null
	## How many may attack the squire at once (the rest circle and wait).
	var max_attackers := 1
	## Share of incoming damage the worn armour takes away, and a shield on the arm.
	var armor := 0.0
	var has_shield := false
	## Spawning on or off (the arena switches it off for set-piece fights).
	var spawning := true
	## Scripted input for tests: {attack, block, lock_on, dodge, kick, interact: bool, look_dx: float}.
	var script_input = null

	var _held = null
	var _next_id := 1
	var _swing := {}
	var _combo := 0
	var _combo_t := 9.0
	var _atk_t := -1.0
	var _heavy_started := false
	var _queued := false
	var _blocking := false
	var _block_t := 0.0
	var _block_anim := ""
	var _roll_t := -1.0
	var _roll_len := 0.66
	var _hitstop := 0.0
	var _died_sent := false
	var _mount_down_sent := false
	var _flick_t := 0.0
	var _kick := {}
	var _sprev := {}
	var _danger := 0.0
	var _danger_t := 0.0
	var _structs: Array = []
	var _structs_t := 0.0

	func _init(world_, hero_, cam_, ev_: Dictionary) -> void:
		world = world_
		hero = hero_
		cam = cam_
		ev = ev_
		root.name = "Combat"
		fx = FxM.Fx.new(root)
		spawner = SpawnM.Spawner.new(self)

	# ================================================================== the interface

	func update(dt: float) -> void:
		if paused:
			return
		_hitstop = maxf(0.0, _hitstop - dt)
		var sdt := dt * time_scale()
		_danger_t -= dt
		if _danger_t <= 0.0:
			_danger_t = 1.0
			_danger = float(world.region_at(hero.x, hero.z).get("danger", 0.0))
		max_attackers = 2 if (_danger > 0.6 or spawner.raid_on) else 1
		if hero_alive():
			_hero_input(dt)
		else:
			_blocking = false
			_swing = {}
			_set_lock(null)
		_update_swing(sdt)
		_update_kick(sdt)
		_update_lock(dt)
		_trample(sdt)
		for c in creatures:
			AI.update(c, self, sdt)
			c.body.update(sdt, c.drive)
		_separate()
		spawner.update(dt)
		_cleanup(dt)
		fx.update(dt, creatures, lock, hero)
		_check_vitals()

	## Below 1 for an instant after a solid hit: the world holds its breath.
	func time_scale() -> float:
		return 0.06 if _hitstop > 0.0 else 1.0

	func set_held(info: Dictionary) -> void:
		_held = info

	func damage(target, amount: float, from: Vector3, kind := "blunt") -> void:
		if target == null:
			return
		if target == hero or (target is String and target == "hero"):
			_hurt_hero(amount, from, 1.0, kind)
		elif target is RefCounted and target in creatures:
			_hurt_creature(target, amount, from, kind, 1.5, 1.0)

	func start_raid(strength: float) -> void:
		spawner.start_raid(strength)

	func raid_active() -> bool:
		return spawner.raid_on

	## The hero's animation events: "hit" lands the blow, "end" closes the swing.
	func on_hero_event(name: String, phase: String) -> void:
		if _swing.is_empty() or name != _swing.name:
			return
		if phase == "hit" and not _swing.hit_done:
			_resolve_swing()
		elif phase == "end" and _swing.t > 0.05:
			_swing = {}

	## Put a creature in the world. weapon: "sword" | "club" for brigands.
	func spawn(kind: String, x: float, z: float, yaw := INF, weapon := "", tint := Color.WHITE):
		var c = CreaturesM.Creature.new(kind, tint, weapon)
		c.id = _next_id
		_next_id += 1
		c.x = x
		c.z = z
		c.y = ground(x, z, 0.0)
		c.yaw = randf() * TAU if yaw == INF else yaw
		c.anchor = Vector3(x, 0, z)
		c.last_x = x
		c.last_z = z
		c.think_t = randf() * 0.2
		c.circle_dir = 1.0 if randf() < 0.5 else -1.0
		c.root.position = Vector3(c.x, c.y, c.z)
		c.root.rotation.y = c.yaw
		root.add_child(c.root)
		creatures.append(c)
		return c

	## Scale a fresh creature to its region (danger 0..1): up to +45% health and +30% damage.
	func strengthen(c, danger: float) -> void:
		c.might = 1.0 + 0.3 * danger
		var hp: float = c.stats.hp * (1.0 + 0.45 * danger)
		c.vitals = {"health": hp, "health_max": hp}
		c.ghost_hp = hp

	func remove(c) -> void:
		if lock == c:
			_set_lock(null)
		c.has_token = false
		if c.root != null and is_instance_valid(c.root):
			c.root.queue_free()
		creatures.erase(c)

	# ================================================================== what the AI asks

	func hero_alive() -> bool:
		return float(hero.vitals.health) > 0.0

	func hero_pos() -> Vector3:
		if hero.mounted and hero.mount != null:
			return Vector3(hero.mount.x, hero.mount.y, hero.mount.z)
		return Vector3(hero.x, hero.y, hero.z)

	func hero_radius() -> float:
		return 0.9 if hero.mounted else 0.35

	## 0 quiet, 1 running, 2 galloping (heard further).
	func hero_loud() -> float:
		var sp: float = absf(hero.mount.speed) if hero.mounted else absf(hero.speed)
		if hero.mounted:
			return 2.0 if sp > 9.0 else (1.0 if sp > 4.5 else 0.0)
		return 1.0 if sp > 5.5 else 0.0

	func hero_torch() -> bool:
		var h := held()
		return bool(h.get("light", false)) or h.visual == "torch"

	func night() -> bool:
		return world.is_night()

	func danger() -> float:
		return _danger

	func target_pos(c) -> Vector3:
		if c.target is Dictionary:
			return Vector3(c.target.x, 0.0, c.target.z)
		return hero_pos()

	func target_dist(c) -> float:
		var p := target_pos(c)
		var r := float(c.target.get("r", 1.0)) if c.target is Dictionary else hero_radius()
		return maxf(0.0, Vector2(p.x - c.x, p.z - c.z).length() - r)

	func take_token(c) -> bool:
		if c.has_token:
			return true
		var n := 0
		for o in creatures:
			if o.has_token and o.alive():
				n += 1
		if n < max_attackers:
			c.has_token = true
			return true
		return false

	func drop_token(c) -> void:
		c.has_token = false

	## One saw the squire: its pack (or camp) hears about it.
	func pack_alert(c) -> void:
		for o in creatures:
			if o == c or not o.alive() or o.raid != c.raid:
				continue
			var same: bool = (c.pack != null and o.pack == c.pack) or (c.camp != null and o.camp == c.camp)
			if not same:
				continue
			o.target = c.target
			if c.aggro:
				o.aggro = true
			if o.state in ["idle", "wander", "camp", "wary", "return"]:
				o.state = "notice"
				o.state_t = 0.0

	func pack_fighting(c) -> bool:
		if c.pack == null:
			return false
		for o in creatures:
			if o != c and o.alive() and o.pack == c.pack and o.state in ["fight", "attack", "chase"]:
				return true
		return false

	func bark(c, text: String) -> void:
		if ev.has("say"):
			ev.say.call(c.name(), text)

	## The tell: unblockable things glow red-orange through the whole wind-up.
	func telegraph(c, atk: Dictionary) -> void:
		if atk.kind == "crush" or atk.id == "charge":
			fx.flash(c, FxM.TELL_BAD, atk.tele + 0.12, 0.9, true)
		match c.kind:
			"boar":
				Audio.snort()
			"brigand":
				if atk.id == "overhead":
					Audio.whoosh(0.3)

	## The blow is coming: a gold glint on anything that can be parried (raise the guard now).
	func strike_start(c, atk: Dictionary) -> void:
		if atk.kind != "crush" and atk.id != "charge":
			fx.flash(c, FxM.TELL, 0.2, 0.8)
		Audio.whoosh(0.45 + float(atk.power) * 0.3)
		if atk.id == "slam":
			cam_shake_near(c.pos(), 0.35)

	## Each frame of a strike until it connects (or the strike ends).
	func creature_strike(c, atk: Dictionary) -> void:
		var t = c.target
		if t is Dictionary:
			var d: float = Vector2(t.x - c.x, t.z - c.z).length() - float(t.get("r", 1.0)) - c.radius
			if d <= float(atk.reach) + 0.3:
				c.hit_done = true
				var dmg: float = float(atk.dmg) * c.might
				if ev.has("on_structure_hit"):
					ev.on_structure_hit.call(t.id, dmg)
				fx.impact(Vector3(t.x, c.y + 0.8, t.z).lerp(c.pos(), 0.4), "wood", 1.0)
				Audio.thud(0.8)
			return
		if not hero_alive():
			return
		var hp := hero_pos()
		var dx: float = hp.x - c.x
		var dz: float = hp.z - c.z
		var d2: float = sqrt(dx * dx + dz * dz) - c.radius - hero_radius()
		var reach: float = atk.reach
		if d2 > reach:
			return
		var ang := absf(M.angle_diff(c.yaw, atan2(dx, dz)))
		if ang > deg_to_rad(float(atk.arc)) * 0.5 and d2 > 0.25:
			return
		c.hit_done = true
		_hit_hero_by(c, atk)

	func home_x() -> float:
		return float(world.home.x)

	func home_z() -> float:
		return float(world.home.z)

	func structures() -> Array:
		if _structs_t <= 0.0:
			_structs_t = 0.5
			_structs = ev.structures.call() if ev.has("structures") else []
		return _structs

	func nearest_structure(x: float, z: float, r: float):
		var best = null
		var bd := r
		for s: Dictionary in structures():
			if float(s.get("hp", 1.0)) <= 0.0:
				continue
			var d := Vector2(float(s.x) - x, float(s.z) - z).length() - float(s.get("r", 1.0))
			if d < bd:
				bd = d
				best = s
		return best

	func structure_exists(s: Dictionary) -> bool:
		for o: Dictionary in structures():
			if o.id == s.id:
				s.hp = o.get("hp", 1.0)
				return float(o.get("hp", 1.0)) > 0.0
		return false

	func too_wet(x: float, z: float) -> bool:
		return world.has_method("water_depth") and world.water_depth(x, z) > 0.8

	## Push a body out of the world's colliders (and the squire). Returns the hit or null.
	func collide(pos: Dictionary, r: float, c):
		var hit = world.colliders.resolve(pos, r)
		var hp := hero_pos()
		var hr := hero_radius()
		var dx: float = pos.x - hp.x
		var dz: float = pos.z - hp.z
		var d := sqrt(dx * dx + dz * dz)
		if d < r + hr and d > 0.001 and hero_alive():
			var k := (r + hr - d) / d
			pos.x += dx * k
			pos.z += dz * k
		return hit

	## A charging boar met a tree.
	func boar_bonk(c) -> void:
		if c.act == "stagger":
			return
		AI.interrupt(c, self)
		_stagger(c, 2.4)
		var h: Vector3 = c.pos() + Vector3(sin(c.yaw), 0.7, cos(c.yaw)) * 0.8
		fx.impact(h, "wood", 1.5)
		fx.word(h + Vector3(0, 0.6, 0), "Bonk!")
		Audio.thud(1.2)
		Audio.crack()
		cam_shake_near(c.pos(), 0.2)

	func ground(x: float, z: float, y_hint: float) -> float:
		return world.ground_at(x, z, y_hint) if world.has_method("ground_at") else world.height(x, z)

	func ground_normal(x: float, z: float) -> Vector3:
		return world.normal(x, z)

	func cam_shake_near(p: Vector3, amount: float) -> void:
		var d := hero_pos().distance_to(p)
		if d < 20.0:
			cam.shake(amount * clampf(1.0 - d / 20.0, 0.0, 1.0))

	# ================================================================== the squire

	## What is in hand, as a swing: the weapon table merged with SYSTEMS' item record.
	func held() -> Dictionary:
		var h = _held
		if h == null and ev.has("held"):
			h = ev.held.call()
		if h == null:
			h = {}
		var vis: String = str(h.get("visual", "none"))
		if vis == "none" and h.is_empty() and "equipped" in hero:
			vis = str(hero.equipped)
		var w: Dictionary = WEAPONS.get(vis, WEAPONS.none).duplicate()
		if h.has("damage"):
			w.dmg = float(h.damage)
			w.reach = maxf(float(h.get("reach", w.reach)), 1.2)
		w.visual = vis
		w.tool = str(h.get("tool", "none"))
		w.power = int(h.get("power", 0))
		w.usable = bool(h.get("usable", false))
		w.light = bool(h.get("light", false))
		return w

	func _down(id: String) -> bool:
		if script_input != null:
			return bool(script_input.get(id, false))
		if Controls._names.has(id):
			return Controls.down(id)
		return false

	func _pressed(id: String) -> bool:
		if script_input != null:
			return bool(script_input.get(id, false)) and not bool(_sprev.get(id, false))
		if Controls._names.has(id):
			return Controls.pressed(id)
		return false

	func _look_dx() -> float:
		if script_input != null:
			return float(script_input.get("look_dx", 0.0))
		return Controls.look_dx

	func _rolling() -> bool:
		return _roll_t >= 0.0 and _roll_t < _roll_len

	func _stamina() -> float:
		return float(hero.vitals.stamina)

	func _spend(n: float) -> void:
		hero.vitals.stamina = maxf(0.0, float(hero.vitals.stamina) - n)

	func _hero_input(dt: float) -> void:
		var w := held()
		var mounted: bool = hero.mounted
		_combo_t += dt
		if _roll_t >= 0.0:
			_roll_t += dt
			if _roll_t > _roll_len:
				_roll_t = -1.0
		if _pressed("lock_on"):
			_set_lock(null if lock != null else _best_target())
		# Guard (on foot). Raising it can cut a swing short before the blow.
		var want_block := _down("block") and not mounted and not _rolling()
		if want_block and not _blocking and (_swing.is_empty() or (not _swing.hit_done and _swing.t < 0.15) or _swing.hit_done):
			_blocking = true
			_block_t = 0.0
			_swing = {}
			_queued = false
			hero.play_action("block_start")
			_block_anim = "start"
		elif _blocking:
			_block_t += dt
			if not want_block:
				_blocking = false
				hero.play_action("block_end")
				_block_anim = ""
			elif _block_anim == "start" and _block_t > 0.16:
				hero.play_action("block_hold")
				_block_anim = "hold"
		# Roll.
		if _pressed("dodge") and not mounted and not _rolling() and _stamina() >= 8.0:
			var mx: float = Controls.move_x if script_input == null else float(script_input.get("move_x", 0.0))
			var my: float = Controls.move_y if script_input == null else float(script_input.get("move_y", 0.0))
			if absf(mx) + absf(my) > 0.2:
				hero.yaw = _cam_yaw() - atan2(mx, my)
			_blocking = false
			_swing = {}
			_queued = false
			_roll_len = maxf(hero.play_action("roll"), 0.3)
			_roll_t = 0.0
			_spend(ROLL_STAM)
			Audio.whoosh(0.4)
		# Swings. Food and drink in hand are SYSTEMS' business, not ours.
		if not w.usable and not _blocking and not _rolling():
			if mounted:
				if _pressed("attack") and _can_chain():
					_mounted_swing(w)
				_atk_t = -1.0
			elif _down("attack"):
				_atk_t = 0.0 if _atk_t < 0.0 else _atk_t + dt
				if _atk_t >= HOLD and not _heavy_started and _can_chain() and _stamina() > 1.0:
					_heavy_started = true
					_queued = false
					_heavy(w)
			elif _atk_t >= 0.0:
				if not _heavy_started:
					_queued = true
				_atk_t = -1.0
				_heavy_started = false
			if _queued and _can_chain():
				_queued = false
				if _stamina() > 1.0:
					_light(w)
		else:
			_atk_t = -1.0
			_heavy_started = false
		if mounted and _pressed("kick"):
			_start_kick()
		if script_input != null:
			_sprev = script_input.duplicate()

	## Free to start a blow: nothing playing, or the last blow has landed (the combo
	## cuts its follow-through short).
	func _can_chain() -> bool:
		if _swing.is_empty():
			return not hero.busy() or _blocking
		return _swing.hit_done and _swing.t > _swing.hit_t + 0.05

	func _cam_yaw() -> float:
		return float(cam.yaw) if "yaw" in cam else float(hero.yaw)

	## Turn toward the enemy at the start of a blow (locked target first, then whatever is
	## close and roughly in front). Returns the yaw the blow is aimed along.
	func _aim(reach: float) -> float:
		var hp := hero_pos()
		var best = null
		if lock != null and lock.alive() and Vector2(lock.x - hp.x, lock.z - hp.z).length() < reach + 4.0:
			best = lock
		else:
			var bs := 999.0
			for c in creatures:
				if not c.alive():
					continue
				var dx: float = c.x - hp.x
				var dz: float = c.z - hp.z
				var d: float = sqrt(dx * dx + dz * dz) - c.radius
				var ang := absf(M.angle_diff(hero.yaw, atan2(dx, dz)))
				if d > reach + 1.5 or ang > 1.1:
					continue
				var s: float = d + ang * 2.0
				if s < bs:
					bs = s
					best = c
		if best != null and not hero.mounted:
			hero.yaw = atan2(best.x - hp.x, best.z - hp.z)
		return float(hero.yaw)

	func _begin_swing(name: String, w: Dictionary, kind: String, speed: float, dmg: float, extra := {}) -> void:
		var yaw := _aim(float(w.reach))
		var dur: float = hero.play_action(name, speed)
		if dur <= 0.0:
			dur = 0.6 / speed
		_swing = {"name": name, "kind": kind, "t": 0.0, "dur": dur, "hit_t": dur * HIT_FALLBACK, "hit_done": false,
			"yaw": yaw, "dmg": dmg, "reach": float(w.reach), "arc": float(w.arc), "knock": float(w.knock),
			"poise": float(w.poise), "dkind": str(w.kind), "tool": str(w.tool), "power": int(w.power), "side": 0.0}
		_swing.merge(extra, true)
		_combo_t = 0.0
		Audio.whoosh(0.35 + 0.1 * float(w.knock))
		_warn_brigands()

	func _light(w: Dictionary) -> void:
		# With an axe or pick, a tree or rock close in front and no enemy near, it is work.
		if w.tool in ["axe", "pick"] and _node_ahead(float(w.reach) + 0.6) != null and not _enemy_near(7.0):
			_combo = 0
			_begin_swing("chop" if w.tool == "axe" else "mine", w, "tool", 1.0, float(w.dmg))
			_spend(float(w.stam) * 0.6)
			return
		_combo = (_combo % 3) + 1 if _combo_t < COMBO_GAP else 1
		_begin_swing("attack_%d" % _combo, w, "light", float(w.speed), float(w.dmg) * COMBO_MULT[_combo - 1])
		_spend(float(w.stam))

	func _heavy(w: Dictionary) -> void:
		_combo = 0
		_begin_swing("heavy", w, "heavy", float(w.speed) * 0.95, float(w.dmg) * HEAVY_MULT,
			{"knock": float(w.knock) * 1.8, "poise": float(w.poise) * HEAVY_POISE, "arc": float(w.arc) * 1.1})
		_spend(float(w.stam) * HEAVY_STAM)

	func _mounted_swing(w: Dictionary) -> void:
		var m = hero.mount
		var side := 1.0
		var t = lock if lock != null and lock.alive() else _nearest_enemy(Vector3(m.x, 0, m.z), 5.0)
		if t != null:
			# +1: the enemy is on Pudding's left.
			side = 1.0 if (cos(m.yaw) * (t.x - m.x) - sin(m.yaw) * (t.z - m.z)) > 0.0 else -1.0
		var sp := absf(float(m.speed))
		var name := "mounted_swing_l" if side > 0.0 else "mounted_swing_r"
		var dur: float = hero.play_action(name, float(w.speed))
		if dur <= 0.0:
			dur = 0.6
		_swing = {"name": name, "kind": "mounted", "t": 0.0, "dur": dur, "hit_t": dur * HIT_FALLBACK, "hit_done": false,
			"yaw": float(m.yaw) + side * PI * 0.5, "dmg": float(w.dmg) * (1.0 + 0.6 * clampf(sp / 12.0, 0.0, 1.0)),
			"reach": float(w.reach) + 0.8, "arc": 110.0, "knock": float(w.knock) * (1.0 + sp / 8.0), "poise": float(w.poise) * 1.3,
			"dkind": str(w.kind), "tool": "none", "power": 0, "side": side}
		_spend(float(w.stam) * 0.8)
		Audio.whoosh(0.6)

	func _update_swing(dt: float) -> void:
		if _swing.is_empty():
			return
		_swing.t += dt
		# The hero never said "hit" (a stand-in, or out of step): land it anyway.
		if not _swing.hit_done and _swing.t >= _swing.hit_t + 0.12:
			_resolve_swing()
		if _swing.t > _swing.dur + 0.25:
			_swing = {}

	## The blow lands: everything in its sweep is hit (a spear only the nearest); if it
	## met no creature, the nearest tree or rock in front takes it.
	func _resolve_swing() -> void:
		var w := _swing
		w.hit_done = true
		w.hit_t = w.t
		var o := hero_pos()
		var hits: Array = []
		if w.kind != "tool":
			for c in creatures:
				if not c.alive():
					continue
				var dx: float = c.x - o.x
				var dz: float = c.z - o.z
				var d: float = sqrt(dx * dx + dz * dz) - c.radius - (0.7 if w.kind == "mounted" else 0.0)
				if d > w.reach:
					continue
				var ang := absf(M.angle_diff(w.yaw, atan2(dx, dz)))
				if ang > deg_to_rad(w.arc) * 0.5 and d > 0.3:
					continue
				hits.append([d, c])
			hits.sort_custom(func(a, b): return a[0] < b[0])
			var most := 1 if w.dkind == "pierce" else 3
			if hits.size() > most:
				hits.resize(most)
		for e: Array in hits:
			_hit_creature(e[1], w)
		if not hits.is_empty():
			var heavy: bool = w.kind == "heavy"
			_hitstop = maxf(_hitstop, 0.09 if heavy else 0.05)
			cam.shake(0.22 if heavy else 0.1)
			return
		var n = _node_ahead(w.reach + 0.6, w.yaw)
		if n != null:
			if ev.has("on_node_hit"):
				ev.on_node_hit.call(n.id, w.tool, w.power)
			var kind: String = n.kind
			var at := Vector3(n.x, hero.y + 1.0, n.z).lerp(o + Vector3(0, 1.0, 0), clampf(float(n.r) / maxf(Vector2(n.x - o.x, n.z - o.z).length(), 0.1), 0.0, 1.0))
			if kind.begins_with("rock") or kind == "clay":
				fx.impact(at, "stone", 1.0)
				Audio.clank(0.5)
			else:
				fx.impact(at, "wood", 1.0)
				Audio.thud(0.8)
			_hitstop = maxf(_hitstop, 0.035)
			cam.shake(0.06)
			return
		_chest_hit(w)

	## The nearest resource node (not gone) in front within reach, or null.
	func _node_ahead(reach: float, yaw := INF):
		var o := hero_pos()
		var fy: float = hero.yaw if yaw == INF else yaw
		var best = null
		var bd := INF
		for n: Dictionary in world.nodes_near(o.x, o.z, reach + 2.0):
			if str(n.get("state", "full")) == "gone":
				continue
			var dx: float = n.x - o.x
			var dz: float = n.z - o.z
			var d := sqrt(dx * dx + dz * dz) - float(n.get("r", 0.5))
			if d > reach:
				continue
			if absf(M.angle_diff(fy, atan2(dx, dz))) > 1.0 and d > 0.4:
				continue
			if d < bd:
				bd = d
				best = n
		return best

	func _enemy_near(r: float) -> bool:
		return _nearest_enemy(hero_pos(), r) != null

	func _nearest_enemy(p: Vector3, r: float):
		var best = null
		var bd := r
		for c in creatures:
			if not c.alive() or c.kind == "deer":
				continue
			var d: float = Vector2(c.x - p.x, c.z - p.z).length() - c.radius
			if d < bd:
				bd = d
				best = c
		return best

	func _chest_hit(w: Dictionary) -> void:
		spawner.swing_at_chests(hero_pos(), w.yaw, w.reach)

	## A brigand with a buckler who sees a light blow coming may raise it.
	func _warn_brigands() -> void:
		var o := hero_pos()
		for c in creatures:
			if c.kind != "brigand" or not c.alive() or c.weapon() != "sword" or c.state != "fight" or c.act != "":
				continue
			var dx: float = o.x - c.x
			var dz: float = o.z - c.z
			if dx * dx + dz * dz > 9.0 or absf(M.angle_diff(c.yaw, atan2(dx, dz))) > 0.9:
				continue
			if randf() < 0.45:
				c.blocking = true
				c.block_t = 0.9
				c.act = "block"

	func _hit_creature(c, w: Dictionary) -> void:
		var o := hero_pos()
		var heavy: bool = w.kind == "heavy"
		# A raised buckler stops most of a light blow; a heavy one breaks through.
		if c.blocking and absf(M.angle_diff(c.yaw, atan2(o.x - c.x, o.z - c.z))) < 1.1:
			var at: Vector3 = c.pos() + Vector3(0, 1.2, 0) + (o - c.pos()).normalized() * 0.5
			fx.impact(at, "block", 1.0)
			Audio.clank(0.9)
			if heavy:
				c.blocking = false
				c.act = ""
				_hurt_creature(c, w.dmg * 0.5, o, w.dkind, w.knock, w.poise * 3.0)
				fx.word(at + Vector3(0, 0.5, 0), "Guard broken")
			else:
				c.poise -= w.dmg * w.poise * 0.6
				c.poise_t = 0.0
				c.block_t = maxf(c.block_t, 0.5)
				_hurt_creature(c, w.dmg * 0.12, o, "blocked", w.knock * 0.5, 0.0)
				if c.poise <= 0.0:
					c.blocking = false
					_stagger(c, c.stats.stagger)
					c.poise = c.stats.poise
			return
		_hurt_creature(c, w.dmg, o, w.dkind, w.knock, w.poise)

	## Damage a creature: flash, number, shove, poise, reaction, maybe death.
	func _hurt_creature(c, amount: float, from: Vector3, kind: String, knock: float, poise: float) -> void:
		if not c.alive():
			return
		if c.act == "stagger":
			amount *= 1.25
		c.vitals.health = maxf(0.0, c.vitals.health - amount)
		c.since_hurt = 0.0
		var dir := Vector3(c.x - from.x, 0.0, c.z - from.z)
		dir = dir.normalized() if dir.length() > 0.01 else Vector3(sin(c.yaw), 0, cos(c.yaw))
		var mid: Vector3 = c.pos() + Vector3(0, c.height * 0.6, 0) - dir * c.radius * 0.8
		fx.flash(c, FxM.HIT, 0.16)
		fx.impact(mid, "hit", clampf(amount / 15.0, 0.4, 2.0), dir)
		fx.number(c.pos() + Vector3(0, c.height + 0.2, 0), amount, Kit_cream() if kind != "blocked" else Color(0.75, 0.75, 0.7))
		c.push += Vector2(dir.x, dir.z) * knock * 2.0 / float(c.stats.mass)
		Audio.thud(clampf(0.4 + amount / 30.0, 0.3, 1.2))
		AI.provoked(c, self)
		if c.kind == "brigand" and c.bark_t <= 0.0 and randf() < 0.3:
			c.bark_t = 8.0
			bark(c, AI.BARK_HIT[randi() % AI.BARK_HIT.size()])
		if c.vitals.health <= 0.0:
			_kill(c, from)
			return
		# Poise: enough blows close together and it staggers (not mid-charge or mid-slam).
		var armoured: bool = c.state == "attack" and bool(c.attack.get("armour", false)) and c.act in ["windup", "rear", "strike", "slam"]
		c.poise -= amount * poise
		c.poise_t = 0.0
		if c.poise <= 0.0 and not armoured:
			c.poise = c.stats.poise
			_stagger(c, c.stats.stagger)
		elif not armoured and c.state != "attack" and c.act != "stagger" and not c.blocking:
			c.set_act("hit", 0.28)

	func _stagger(c, t: float) -> void:
		if c.state == "attack":
			AI.interrupt(c, self)
		c.blocking = false
		c.set_act("stagger", t)
		c.drive.side = 1.0 if randf() < 0.5 else -1.0

	func _kill(c, from: Vector3) -> void:
		c.vitals.health = 0.0
		c.drive.side = 1.0 if M.angle_diff(c.yaw, atan2(from.x - c.x, from.z - c.z)) > 0.0 else -1.0
		c.state = "dead"
		c.set_act("dead", 1.0)
		c.has_token = false
		c.blocking = false
		c.attack = {}
		c.dead_t = 0.0
		fx.dust(c.pos(), 8)
		Audio.thud(1.0)
		if c.kind == "brigand" and randf() < 0.6:
			bark(c, AI.BARK_DIE[randi() % AI.BARK_DIE.size()])
		if not c.looted:
			c.looted = true
			if ev.has("on_loot"):
				ev.on_loot.call(str(c.stats.loot), c.pos())
		spawner.on_death(c)
		if lock == c:
			_set_lock(_best_target(12.0))

	# ------------------------------------------------------------------ the squire is hit

	func _hit_hero_by(c, atk: Dictionary) -> void:
		var from: Vector3 = c.pos()
		var dmg: float = float(atk.dmg) * c.might
		if hero.invulnerable() or (_rolling() and _roll_t / _roll_len >= ROLL_SAFE[0] and _roll_t / _roll_len <= ROLL_SAFE[1]):
			return
		var hp := hero_pos()
		var facing := absf(M.angle_diff(hero.yaw, atan2(from.x - hp.x, from.z - hp.z))) < 1.15
		if _blocking and facing and atk.kind != "crush":
			var at := hp + Vector3(0, 1.2, 0) + (from - hp).normalized() * 0.45
			if _block_t <= PARRY:
				# Parried: the attacker reels, and the squire catches a breath.
				_stagger(c, 1.6 if c.kind != "bear" else 1.1)
				c.poise = c.stats.poise
				fx.impact(at, "parry", 2.0)
				fx.word(at + Vector3(0, 0.5, 0), "Parried!")
				Audio.clank(1.3)
				cam.shake(0.25)
				_hitstop = maxf(_hitstop, 0.12)
				hero.vitals.stamina = minf(float(hero.vitals.stamina_max), _stamina() + 8.0)
				return
			var cost: float = dmg * (SHIELD_STAM if has_shield else BLOCK_STAM)
			fx.impact(at, "block", 1.0)
			Audio.clank(0.8)
			cam.shake(0.12)
			if _stamina() < cost:
				# Out of breath: the guard gives way.
				_spend(cost)
				_blocking = false
				_block_anim = ""
				hero.play_action("stagger")
				fx.word(at + Vector3(0, 0.5, 0), "Guard broken")
				_hurt_hero(dmg * 0.6, from, float(atk.power), str(atk.kind), true)
				return
			_spend(cost)
			_hurt_hero(dmg * (SHIELD_THROUGH if has_shield else BLOCK_THROUGH), from, 0.0, str(atk.kind), true)
			return
		_hurt_hero(dmg, from, float(atk.power), str(atk.kind))
		if atk.id == "charge" or atk.id == "slam":
			# Big things hit big: the squire goes flying a little.
			cam.shake(0.45)

	func _hurt_hero(amount: float, from: Vector3, power: float, _kind := "blunt", blocked := false) -> void:
		if not hero_alive():
			return
		if not blocked:
			amount *= 1.0 - clampf(armor, 0.0, 0.8)
		if hero.mounted and hero.mount != null:
			var share := amount * HORSE_SHARE
			hero.mount.vitals.health = maxf(0.0, float(hero.mount.vitals.health) - share)
			amount -= share
		hero.vitals.health = maxf(0.0, float(hero.vitals.health) - amount)
		if blocked:
			return
		_swing = {}
		_queued = false
		_blocking = false
		hero.take_hit(from, power)
		fx.hurt = clampf(0.35 + amount / 30.0, 0.3, 0.9)
		cam.shake(0.18 + 0.12 * power)
		_hitstop = maxf(_hitstop, 0.05)
		Audio.hurt()

	func _check_vitals() -> void:
		if not hero_alive():
			if not _died_sent:
				_died_sent = true
				_set_lock(null)
				if ev.has("on_hero_died"):
					ev.on_hero_died.call()
		else:
			_died_sent = false
		if hero.mount != null:
			if float(hero.mount.vitals.health) <= 0.0:
				if not _mount_down_sent:
					_mount_down_sent = true
					if ev.has("on_mount_down"):
						ev.on_mount_down.call()
			else:
				_mount_down_sent = false

	# ------------------------------------------------------------------ lock-on

	func _set_lock(c) -> void:
		lock = c
		if "lock_target" in cam:
			cam.lock_target = c

	func _best_target(range_ := LOCK_RANGE, exclude = null):
		var hp := hero_pos()
		var fy := _cam_yaw()
		var best = null
		var bs := INF
		for c in creatures:
			if c == exclude or not c.alive():
				continue
			var dx: float = c.x - hp.x
			var dz: float = c.z - hp.z
			var d := sqrt(dx * dx + dz * dz)
			if d > range_:
				continue
			var ang := absf(M.angle_diff(fy, atan2(dx, dz)))
			if ang > 1.2 and d > 5.0:
				continue
			var s := d * 0.08 + ang * 1.5 + (0.6 if c.kind == "deer" else 0.0)
			if s < bs:
				bs = s
				best = c
		return best

	func _update_lock(dt: float) -> void:
		_flick_t -= dt
		if lock == null:
			return
		var hp := hero_pos()
		if not lock.alive() or Vector2(lock.x - hp.x, lock.z - hp.z).length() > UNLOCK_RANGE:
			_set_lock(_best_target(12.0, lock) if not lock.alive() else null)
			return
		# Flick the view sideways to move the lock to the next enemy that way.
		var dx := _look_dx()
		if absf(dx) > 40.0 and _flick_t <= 0.0:
			_flick_t = 0.35
			var fy := _cam_yaw()
			var s0 := -M.angle_diff(fy, atan2(lock.x - hp.x, lock.z - hp.z))
			var best = null
			var bd := INF
			for c in creatures:
				if c == lock or not c.alive():
					continue
				var d := Vector2(c.x - hp.x, c.z - hp.z).length()
				if d > LOCK_RANGE:
					continue
				var s := -M.angle_diff(fy, atan2(c.x - hp.x, c.z - hp.z))
				var gap := (s - s0) * signf(dx)
				if gap > 0.03 and gap < bd:
					bd = gap
					best = c
			if best != null:
				_set_lock(best)

	# ------------------------------------------------------------------ Pudding

	func _start_kick() -> void:
		var m = hero.mount
		if m == null or m.horse == null or m.horse.busy() or not _kick.is_empty():
			return
		var t = lock if lock != null and lock.alive() else _nearest_enemy(Vector3(m.x, 0, m.z), 5.5)
		var front := false
		if t != null:
			front = sin(m.yaw) * (t.x - m.x) + cos(m.yaw) * (t.z - m.z) > 0.0
		m.horse.play("strike" if front else "kick")
		var k: Array = KICK_FRONT if front else KICK_BACK
		_kick = {"t": 0.0, "at": k[0], "dist": k[1] * (1.0 if front else -1.0), "dmg": k[2], "done": false}
		if m.vitals.has("stamina"):
			m.vitals.stamina = maxf(0.0, float(m.vitals.stamina) - 6.0)
		Audio.snort()

	func _update_kick(dt: float) -> void:
		if _kick.is_empty():
			return
		_kick.t += dt
		if not _kick.done and _kick.t >= _kick.at:
			_kick.done = true
			var m = hero.mount
			var p := Vector3(m.x + sin(m.yaw) * _kick.dist, m.y, m.z + cos(m.yaw) * _kick.dist)
			var any := false
			for c in creatures:
				if c.alive() and Vector2(c.x - p.x, c.z - p.z).length() < 1.3 + c.radius:
					_hurt_creature(c, _kick.dmg, Vector3(m.x, m.y, m.z), "blunt", 5.0, 2.5)
					any = true
			if any:
				_hitstop = maxf(_hitstop, 0.1)
				cam.shake(0.3)
				Audio.thud(1.3)
			else:
				fx.dust(p, 3)
		if _kick.t > 0.8:
			_kick = {}

	## Galloping through things: small ones go flying, middling ones stagger, a bear
	## staggers too but Pudding feels it.
	func _trample(dt: float) -> void:
		if not hero.mounted or hero.mount == null:
			return
		var m = hero.mount
		var sp := absf(float(m.speed))
		if sp < TRAMPLE_SPEED:
			return
		var p := Vector3(m.x + sin(m.yaw) * 1.0, m.y, m.z + cos(m.yaw) * 1.0)
		for c in creatures:
			if not c.alive() or c.trample_cd > 0.0:
				continue
			if Vector2(c.x - p.x, c.z - p.z).length() > 0.9 + c.radius:
				continue
			c.trample_cd = 1.2
			var k := sp / 10.0
			match c.stats.size:
				"small":
					_hurt_creature(c, 16.0 * k, Vector3(m.x, m.y, m.z), "blunt", 6.0 * k, 0.0)
					if c.alive():
						_stagger(c, 1.3)
				"medium":
					_hurt_creature(c, 9.0 * k, Vector3(m.x, m.y, m.z), "blunt", 3.0 * k, 0.0)
					if c.alive():
						_stagger(c, 1.0)
				_:
					_hurt_creature(c, 6.0 * k, Vector3(m.x, m.y, m.z), "blunt", 1.0, 0.0)
					if c.alive():
						_stagger(c, 0.7)
					m.vitals.health = maxf(0.0, float(m.vitals.health) - 12.0)
					m.speed *= 0.4
					cam.shake(0.35)
			_hitstop = maxf(_hitstop, 0.06)
			cam.shake(0.15)

	# ------------------------------------------------------------------ housekeeping

	## Creatures do not stand inside one another.
	func _separate() -> void:
		var n := creatures.size()
		for i in n:
			var a = creatures[i]
			if not a.alive():
				continue
			for j in range(i + 1, n):
				var b = creatures[j]
				if not b.alive():
					continue
				var dx: float = b.x - a.x
				var dz: float = b.z - a.z
				var r: float = a.radius + b.radius
				var d2 := dx * dx + dz * dz
				if d2 >= r * r or d2 < 1e-6:
					continue
				var d := sqrt(d2)
				var push := (r - d) * 0.5 / d
				var wa: float = b.stats.mass / (a.stats.mass + b.stats.mass)
				a.x -= dx * push * wa * 2.0
				a.z -= dz * push * wa * 2.0
				b.x += dx * push * (1.0 - wa) * 2.0
				b.z += dz * push * (1.0 - wa) * 2.0

	## The fallen lie a while, then sink away.
	func _cleanup(dt: float) -> void:
		for i in range(creatures.size() - 1, -1, -1):
			var c = creatures[i]
			if c.alive():
				continue
			if c.dead_t > 8.0:
				c.root.position.y = c.y - (c.dead_t - 8.0) * 0.5
			if c.dead_t > 10.0:
				remove(c)

	static func Kit_cream() -> Color:
		return Color("fff3d8")
