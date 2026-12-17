# The fight with the brigands, kept fair: they swing one at a time, every swing has the
# same wind-up under a red "!", and a brigand who has just missed is off balance for a
# moment ("open"), which is when a kick counts double.
# Use as:  const FightM = preload("res://scripts/game/fight.gd")   FightM.Fight.new(game)
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const LinesM = preload("res://scripts/game/lines.gd")

const LINES = LinesM.LINES
## Seconds between the end of one brigand's swing and the start of the next one's wind-up.
const TURN_GAP := 0.7
## Seconds a brigand who missed stays bent over his club (times the difficulty's wind-up factor).
const OPEN_TIME := 1.7
const HP_SMALL := 2
const HP_BIG := 3


class Fight:
	var _g
	## The brigand whose swing is in progress (wind-up, blow, recovery), or null.
	var holder = null
	var last_holder = null
	var gap_t := 0.0
	## The brigand who is open after a miss, or null.
	var open_b = null
	var hits_taken := 0
	var felled := 0
	var perfect := 0
	var dodged := 0
	var blocked := 0
	var said_dodge := false
	var said_block := false
	var said_stagger := false

	func _init(g) -> void:
		_g = g

	func reset() -> void:
		holder = null
		last_holder = null
		open_b = null
		gap_t = 0.0
		hits_taken = 0
		felled = 0
		perfect = 0
		dodged = 0
		blocked = 0
		said_dodge = false
		said_block = false
		said_stagger = false
		for b in _g.level.bandits:
			b.hp = HP_BIG if b.big else HP_SMALL
			b.recover_time = 0.75
			b.cooldown = 0.0

	func is_open(b) -> bool:
		return b == open_b and b.state == "recover"

	## The brigand winding up for a blow that would land on the horse where it stands, or null.
	func threat():
		var b = holder
		if b == null or b.state != "windup":
			return null
		var p = _g.player
		return b if M.hypot(p.x - b.x, p.z - b.z) < b.radius + 3.2 else null

	func alive() -> int:
		var n := 0
		for b in _g.level.bandits:
			if b.threat():
				n += 1
		return n

	func update(dt: float) -> void:
		var g = _g
		var p = g.player
		var lv = g.level
		var mounted: bool = g.knight.mounted()

		# --- whose turn is it
		if holder != null and not (holder.state == "windup" or holder.state == "strike" or holder.state == "recover"):
			last_holder = holder
			holder = null
			gap_t = TURN_GAP
		if open_b != null and open_b.state != "recover":
			open_b.recover_time = 0.75
			open_b = null
		gap_t -= dt
		var pick = null
		if holder == null:
			for b in lv.bandits:
				if b.state == "windup" or b.state == "strike" or b.state == "recover":
					holder = b
					break
		if holder == null and gap_t <= 0.0 and mounted:
			# The nearest one in reach goes next; not the same one twice if another is ready.
			var best_d := INF
			for b in lv.bandits:
				if b.state != "block":
					continue
				var d := M.hypot(p.x - b.x, p.z - b.z)
				if d > b.radius + 3.4:
					continue
				if b == last_holder:
					d += 2.0
				if d < best_d:
					best_d = d
					pick = b
		for b in lv.bandits:
			if b != pick and b != holder:
				b.cooldown = maxf(b.cooldown, 0.3)

		# --- blows and bodies
		for b in lv.bandits:
			if b.landed:
				Audio.thud(0.8)
				g.particles.dust(b.x, lv.terrain.height(b.x, b.z), b.z, 8)
			if b.state == "windup" and b.state_t == 0.0:
				Audio.whoosh(0.45)
			if b.struck:
				Audio.whoosh(1.2)
				var dx: float = p.x - b.x
				var dz: float = p.z - b.z
				var d := M.hypot(dx, dz)
				var facing := absf(M.angle_diff(b.yaw, atan2(dx, dz)))
				var in_reach: bool = d < b.radius + 2.5 and facing < 0.95
				if in_reach and g.can_be_hurt():
					hits_taken += 1
					b.recover_time = 0.75
					g.hurt_knight("bandit", b.x, b.z, "A brigand’s club")
					g.dialogue.say(LINES.bandit_struck, 1)
				else:
					g.particles.dust(b.x + sin(b.yaw) * 1.4, lv.terrain.height(b.x, b.z), b.z + cos(b.yaw) * 1.4, 6)
					Audio.thud(0.5)
					if mounted:
						# Missed: the club is in the dirt and so, nearly, is he.
						open_b = b
						b.recover_time = OPEN_TIME * Settings.difficulty_tuning().enemy_windup
						if in_reach and p.dodging():
							dodged += 1
							g.hud.pop("Dodged", "info")
							if not said_dodge:
								said_dodge = true
								g.dialogue.say(LINES.dodge_first, 1)
			# Bodies get in the way; a galloping horse bowls the small ones over.
			if b.solid():
				var dx: float = p.x - b.x
				var dz: float = p.z - b.z
				var d := M.hypot(dx, dz)
				if d == 0.0:
					d = 0.01
				var min_d: float = b.radius + 0.85
				if d < min_d and p.dodge_t <= 0.0:
					if not b.big and p.speed > 9.5:
						strike(b, sin(p.yaw), cos(p.yaw), 1.1, true)
						p.speed *= 0.6
					else:
						p.x = b.x + (dx / d) * min_d
						p.z = b.z + (dz / d) * min_d
						if p.speed > 5:
							p.speed *= 0.5

		# Stars over the one who is open.
		var sets = g.sets
		if open_b != null and is_open(open_b):
			sets.show_stars(Vector3(open_b.x, lv.terrain.height(open_b.x, open_b.z) + (2.75 if open_b.big else 2.05), open_b.z))
		else:
			sets.show_stars(null)

	## A hoof (or the whole horse, `bowled`) meets a brigand.
	func strike(b, dx: float, dz: float, power: float = 1.0, bowled: bool = false) -> void:
		var g = _g
		var p = g.player
		var open: bool = is_open(b)
		var stunned: bool = b.state == "stunned"
		var hy: float = g.level.terrain.height(b.x, b.z) + 1.2
		if b.big and not open and not stunned:
			# She takes a hoof on the club, unless it comes from behind her.
			var to_horse := atan2(p.x - b.x, p.z - b.z)
			if absf(M.angle_diff(b.yaw, to_horse)) < 1.35:
				blocked += 1
				Audio.clank(0.9)
				Audio.thud(0.5)
				g.cam.shake(0.25)
				g.particles.impact(b.x + sin(b.yaw) * 0.6, hy, b.z + cos(b.yaw) * 0.6, [0xb0b4c0, 0xffffff, 0x8a6238])
				g.hud.pop("Blocked", "info")
				if not said_block:
					said_block = true
					g.dialogue.say(LINES.mabel_block, 1)
				return
		Audio.thud(1)
		Audio.clank(0.4)
		g.cam.shake(0.45)
		g.particles.impact(b.x, hy, b.z)
		var dmg := 1
		if open and not bowled:
			dmg = b.hp if not b.big else 2
		if b.hp - dmg > 0:
			b.hp -= dmg
			if b.big or bowled:
				# Off her feet for a moment (kick() takes one more, so give it back first).
				b.hp += 1
				b.kick(dx, dz, power)
				if b.big:
					g.dialogue.say(LINES.mabel_staggered, 1)
				else:
					g.dialogue.say_one(LINES.bandit_bowled, 1)
			else:
				b.stun()
				b.x += dx * 0.9
				b.z += dz * 0.9
				if not said_stagger:
					said_stagger = true
					g.dialogue.say(LINES.bandit_staggered, 1)
			return
		# That finishes him.
		b.hp = 1
		b.kick(dx, dz, power * (1.25 if open else 1.0))
		if b == open_b:
			open_b = null
		var who := "Big Mabel" if b.big else "a brigand"
		if open and not bowled:
			perfect += 1
			g.add_glory(5 if b.big else 4, "A perfect kick felled %s" % who)
			g.dialogue.say_one(LINES.bandit_perfect, 1)
		else:
			g.add_glory(3 if b.big else 2, "Felled %s" % who)
			g.dialogue.say(LINES.bandit_kicked[felled % LINES.bandit_kicked.size()], 1)
		g.knight.set_mode("swing")
		felled += 1
