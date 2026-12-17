# The game itself: owns the world, runs the loop, and keeps score of glory and dents.
# Use as:  const GameM = preload("res://scripts/game/game.gd")   add_child(GameM.Game.new())
extends RefCounted

const GfxM = preload("res://scripts/gfx/renderer.gd")
const ParticlesM = preload("res://scripts/gfx/particles.gd")
const TerrainM = preload("res://scripts/world/terrain.gd")
const LevelM = preload("res://scripts/world/level1.gd")
const PlayerM = preload("res://scripts/game/player.gd")
const KnightM = preload("res://scripts/actors/knight.gd")
const CameraM = preload("res://scripts/game/camera.gd")
const DialogueM = preload("res://scripts/game/dialogue.gd")
const StoryM = preload("res://scripts/game/story.gd")
const SetpiecesM = preload("res://scripts/world/setpieces.gd")
const RoadsideM = preload("res://scripts/game/roadside.gd")
const LinesM = preload("res://scripts/game/lines.gd")
const HudM = preload("res://scripts/ui/hud.gd")
const MenusM = preload("res://scripts/ui/menus.gd")
const M = preload("res://scripts/core/mathx.gd")

const LINES = LinesM.LINES
const DEEDS = LinesM.DEEDS
const VILLAGE = TerrainM.VILLAGE
const WATER_LEVEL = TerrainM.WATER_LEVEL
const SPEED = PlayerM.SPEED

# Mode: "title" | "intro" | "play" | "pause" | "finale" | "results" | "failed"
#
# UrgeOpts (Dictionary): {
#   id: String,
#   label: String,            shown as: Sir Osric wants <label>.
#   danger: bool, pull: float, time: float,
#   target: {x, z},
#   safe: {x, z, label}       (optional)
#   on_timeout: Callable      (optional)
# }
# Urge = UrgeOpts + {age: float, total: float}

const FAIL_TEXT := {
	"windmill": "Sir Osric has been defeated by a windmill.",
	"bandit": "Sir Osric has been clubbed into a thoughtful silence.",
	"river": "Sir Osric has discovered that armour is not a boat.",
	"barricade": "Sir Osric has been defeated by a pile of sticks.",
}

## He sets out with a modest reputation. A clean run ends in the nineties.
const START_GLORY := 30
## Glory to be had from jumping fences and rocks for the fun of it, in one chapter.
const LEAP_GLORY_MAX := 6


## A loose object tumbling through the air (armour, a scarecrow's hat).
class Debris:
	var obj: Node3D
	var vel: Vector3
	var spin: Vector3
	var life := 7.0
	var temp := false
	var rest := false


## Pudding thinks at the camera: the subtitle view the Dialogue talks to.
class GameView:
	var g

	func _init(game) -> void:
		g = game

	func show_line(who, name, text) -> void:
		g.hud.view.show_line(who, name, text)
		if who == "horse":
			g.player.horse.glance_at(g.gfx.camera.global_position, 1.8)

	func reveal(n) -> void:
		g.hud.view.reveal(n)

	func hide_line() -> void:
		g.hud.view.hide_line()


class Game extends Node3D:
	var gfx
	var terrain
	var particles
	var level
	var player
	var knight
	var reins
	var cam
	var dialogue
	var hud
	var menus
	var story
	## The pen, the bell, the barricade's stages (scripts/world/setpieces.gd).
	var sets
	var roadside  # things to do beside the road (scripts/game/roadside.gd)

	var mode := "title"
	var armor := 5
	var armor_max := 5
	var glory: int = START_GLORY
	var urge = null
	var checkpoint := 0
	var deeds: Array = []
	## Every change of Glory, in order: {delta, reason, total}. Shown on the pause and results screens.
	var glory_log: Array = []
	## A pot lid from Farmer Hobb: takes the next blow instead of a piece of armour.
	var spare := 0
	var leap_glory := 0
	## A plain instruction from somewhere other than the chapter's events (shown when they have none).
	var extra_task := ""
	var _task := ""
	var stats := {"apples": 0, "bucks": 0, "hits": 0, "refused": 0, "kicks": 0, "leaps": 0}

	var time := 0.0
	var play_time := 0.0
	var invuln := 0.0
	var debris: Array = []
	var mood_t := 0.0
	var fail_t := -1.0
	var fail_cause := ""
	var buck_fall := false
	var dunked := false
	## Obstacles already jumped for glory (collider index -> true).
	var leapt := {}
	var called_back := false
	var objective := ""
	var world: Dictionary  # KnightWorld
	var npc_world: Dictionary  # NpcWorld
	var title_t := 0.0
	var intro_t := 0.0
	var finale_t := -1.0
	var transition := false
	var fps_t := 0.0
	var step_count := 0
	var gallop_talk := 0.0
	var swim_t := 0.0
	var swim_side := 1.0
	var drip_t := 0.0
	var no_pause_until := 0

	func _ready() -> void:
		particles = ParticlesM.Particles.new()
		knight = KnightM.Knight.new()
		reins = KnightM.Reins.new()
		dialogue = DialogueM.Dialogue.new()
		hud = HudM.Hud.new()
		add_child(hud)

		gfx = GfxM.Gfx.new(self)
		terrain = TerrainM.Terrain.new()
		level = LevelM.Level.new(terrain, particles)
		gfx.scene.add_child(level.group)
		gfx.scene.add_child(particles.mesh)
		gfx.scene.add_child(reins.line)

		player = PlayerM.Player.new(level, {
			"on_jump": _on_jump,
			"on_land": _on_land,
			"on_kick": _on_kick,
			"aim_kick": _aim_kick,
			"on_water": _on_water,
			"on_leap": _on_leap,
			"on_dodge": _on_dodge,
			"on_whinny": whinnied,
			"on_buck": bucked,
			"on_bump": bumped,
			"on_eat_start": _on_eat_start,
			"on_eat": ate,
			"on_stray": _on_stray,
			"on_exhausted": _on_exhausted,
		})
		gfx.scene.add_child(player.horse.root)
		knight.seat_on(player.horse)
		world = {"scene": gfx.scene, "terrain": terrain, "horse": player.horse, "horse_speed": _horse_speed}
		npc_world = {"terrain": terrain, "particles": particles, "horse_x": 0.0, "horse_z": 0.0, "horse_speed": 0.0}
		cam = CameraM.FollowCam.new(gfx.camera, terrain)
		cam.colliders = level.colliders
		sets = SetpiecesM.Setpieces.new(level)
		story = StoryM.Story.new(self)
		roadside = RoadsideM.Roadside.new(self)

		player.horse.on_step = hoof_step
		knight.on_seat_bump = _on_seat_bump
		knight.on_land = _on_knight_land
		knight.on_mounted = _on_knight_mounted
		for c in level.chickens:
			c.on_sound = _on_chicken_sound

		# Pudding thinks at the camera.
		dialogue.view = GameView.new(self)

		menus = MenusM.Menus.new({
			"new_game": new_game,
			"continue_game": continue_game,
			"resume": resume,
			"retry": retry,
			"restart": new_game,
			"to_title": to_title,
		})
		add_child(menus)

		Settings.on_change(_on_settings_changed)

		enter_title()

	## Losing the window pauses the game, as a browser tab losing focus did.
	## Pause when the window loses focus. Test tools switch this off.
	var auto_pause := true

	func _notification(what: int) -> void:
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			if mode == "play" and auto_pause:
				pause()

	## Villagers watch the player, who knows the level, which knows the villagers. GDScript
	## counts references, so undo that loop on the way out or none of them is ever released.
	func _exit_tree() -> void:
		if level == null:
			return
		for v in level.villagers:
			v.watch = null
		level.farmer.watch = null

	func _on_settings_changed() -> void:
		hud.apply_settings()

	func _horse_speed() -> float:
		return player.speed

	# ---------------------------------------------------------------- callbacks from horse, rider and chickens

	func _on_jump() -> void:
		Audio.whoosh(0.7)
		if knight.mounted() and randf() < 0.35:
			dialogue.say_one(LINES.jump, 0)

	func _on_land(hard: float) -> void:
		Audio.thud(0.35 + hard * 0.6)
		cam.shake(0.12 + hard * 0.3)
		land_fx()

	func _on_kick(x: float, z: float, dx: float, dz: float) -> void:
		Audio.whoosh(1)
		stats.kicks += 1
		story.on_kick(x, z, dx, dz)

	func _on_dodge(_dx: float, _dz: float) -> void:
		Audio.whoosh(0.8)
		particles.dust(player.x, player.y, player.z, 5)

	## A clean jump over a fence, a rock, a hay bale: a little glory, once for each.
	func _on_leap(ids: Array) -> void:
		if mode != "play" or not knight.mounted():
			return
		if story.on_leap(ids):
			return
		var fresh := 0
		for id in ids:
			if not leapt.has(id):
				leapt[id] = true
				fresh += 1
		if fresh > 0:
			stats.leaps += 1
			if leap_glory < LEAP_GLORY_MAX:
				leap_glory += 1
				add_glory(1, "A clean leap")

	## In and out of the river.
	func _on_water(kind: String, strength: float) -> void:
		var p = player
		if mode == "title":
			return
		if kind == "enter":
			Audio.splash(0.5 + strength * 0.7)
			particles.splash(p.x, WATER_LEVEL, p.z, int(8 + strength * 26))
			river_fx("splash", p.x, p.z, 0.4 + strength * 0.8)
			if strength > 0.6:
				cam.shake(0.18)
		elif kind == "swim":
			Audio.splash(0.6)
			river_fx("splash", p.x, p.z, 0.7)
		elif kind == "leave":
			# Out on the bank: a shake to get the water off, if it was a proper swim.
			if strength > 0.9 and not p.busy():
				p.horse.play("shake")
				Audio.splash(0.35)

	## Water effects live with the river (scripts/world/river.gd), when the level has one.
	func river_fx(what: String, x: float, z: float, amount: float) -> void:
		var r = level.get("river")
		if r == null:
			return
		if what == "splash" and r.has_method("splash"):
			r.splash(x, z, amount)

	func _aim_kick() -> int:
		return story.kick_side()

	func _on_eat_start(_it) -> void:
		pass

	func _on_stray() -> void:
		if knight.mounted():
			dialogue.say(LINES.stray, 1)

	func _on_exhausted() -> void:
		dialogue.say_one(LINES.tired, 1)

	func _on_seat_bump(p: float) -> void:
		Audio.jingle(0.5 + p)

	func _on_knight_land() -> void:
		Audio.thud(1)
		Audio.clank(1)
		cam.shake(0.4)
		var r: Vector3 = knight.root.position
		particles.dust(r.x, r.y, r.z, 10)
		if buck_fall and mode != "failed":
			dialogue.say(LINES.buck_landed, 1)

	func _on_knight_mounted() -> void:
		Audio.clank(0.6)
		invuln = 1.5
		called_back = false
		# Nothing more to say once the "Bested" screen is up.
		if mode == "failed":
			buck_fall = false
			return
		if buck_fall:
			dialogue.say(LINES.buck_remount, 1)
			set_knight_mood("scold", 3.5)
		else:
			dialogue.say_one(LINES.remount, 1)
		buck_fall = false

	func _on_chicken_sound(kind: String, x: float, z: float) -> void:
		var d := M.hypot(x - player.x, z - player.z)
		if d > 30 or mode == "pause":
			return
		if kind == "squawk":
			Audio.squawk()
		elif d < 16:
			Audio.cluck()

	# ====================================================================== flow

	func reset_run() -> void:
		var tune: Dictionary = Settings.difficulty_tuning()
		armor_max = tune.armor
		armor = armor_max
		glory = START_GLORY
		deeds = []
		glory_log = []
		spare = 0
		leap_glory = 0
		dunked = false
		leapt = {}
		stats = {"apples": 0, "bucks": 0, "hits": 0, "refused": 0, "kicks": 0, "leaps": 0}
		play_time = 0.0

	func clear_transient() -> void:
		urge = null
		fail_t = -1.0
		finale_t = -1.0
		invuln = 0.0
		mood_t = 0.0
		buck_fall = false
		player.auto_target = null
		player.tug.active = false
		player.rearing = false
		player.graze = false
		player.frozen = false
		player.stamina = 100
		player.exhausted = false
		for d in debris:
			if d.temp:
				_remove_debris(d)
			else:
				d.obj.visible = false
		debris = []
		dialogue.clear()
		hud.clear_hints()
		hud.set_tug(null)
		hud.set_prompt(null)
		hud.marker("urge", null)
		hud.marker("safe", null)
		hud.marker("do2", null)
		knight.seat_on(player.horse)
		knight.set_armor(armor, armor_max)
		knight.set_mode("idle")

	func enter_title() -> void:
		mode = "title"
		Controls.gameplay = false
		reset_run()
		level.reset(0)
		checkpoint = 0
		clear_transient()
		player.place(5, 10, 2.3)
		story.reset(0)
		roadside.reset(0)
		hud.show_(false)
		hud.letterbox(false)
		cam.snap_behind(player.x, player.y, player.z, player.yaw)
		Audio.set_mood("calm")
		Audio.start_ambience()
		menus.show_title()

	func to_title() -> void:
		if transition:
			return
		transition = true
		menus.close()
		await hud.fade(true)
		enter_title()
		await hud.fade(false)
		transition = false

	func new_game() -> void:
		if transition:
			return
		transition = true
		menus.close()
		await hud.fade(true)
		reset_run()
		checkpoint = 0
		level.reset(0)
		clear_transient()
		var s = level.start
		player.place(s.x, s.z, s.yaw)
		story.reset(0)
		roadside.reset(0)
		Settings.save_progress({"has_save": true, "checkpoint": 0})
		# Opening shot: low, in front of the horse, looking back at the pair.
		mode = "intro"
		intro_t = 0.0
		player.frozen = true
		hud.show_(false)
		hud.letterbox(true)
		var y: float = player.y
		cam.set_shot(Vector3(-4.2, y + 1.5, 9.5), Vector3(0.3, y + 2.1, 2), true)
		set_knight_mood("point", 4)
		knight.aim = 0.0
		Audio.set_mood("calm")
		await hud.fade(false)
		hud.chapter("Chapter One", "A Road, Mostly Downhill")
		hud.skip_hint(true)
		dialogue.say(LINES.intro, 2, begin_play)
		transition = false

	func begin_play() -> void:
		if mode != "intro":
			return
		mode = "play"
		player.frozen = false
		cam.set_shot(null)
		hud.letterbox(false)
		hud.skip_hint(false)
		hud.show_(true)
		set_objective("Carry Sir Osric to Lower Puddle")
		refresh_hud()
		Controls.gameplay = true
		if Settings.values.hints:
			hud.show_basics()

	func continue_game() -> void:
		if transition:
			return
		transition = true
		menus.close()
		await hud.fade(true)
		reset_run()
		checkpoint = clampi(int(Settings.progress.checkpoint), 0, level.checkpoints.size())
		respawn()
		await hud.fade(false)
		transition = false

	func retry() -> void:
		if transition:
			return
		transition = true
		menus.close()
		await hud.fade(true)
		armor = armor_max
		glory = maxi(glory, 30)
		respawn()
		await hud.fade(false)
		transition = false

	## Put horse and rider at the current checkpoint with the world reset behind them.
	func respawn() -> void:
		level.reset(checkpoint)
		for i in checkpoint:
			level.reach_checkpoint(i)
		clear_transient()
		var c = level.checkpoints[checkpoint - 1] if checkpoint > 0 else level.start
		player.place(c.x, c.z, c.yaw)
		story.reset(checkpoint)
		roadside.reset(checkpoint)
		cam.set_shot(null)
		cam.snap_behind(player.x, player.y, player.z, player.yaw)
		mode = "play"
		hud.letterbox(false)
		hud.show_(true)
		set_objective("Ride on to Lower Puddle" if checkpoint >= 4 else "Carry Sir Osric to Lower Puddle")
		refresh_hud()
		Audio.set_mood("calm")
		Controls.gameplay = true

	func pause() -> void:
		if mode != "play" or transition:
			return
		mode = "pause"
		Controls.gameplay = false
		menus.show_pause({"quest": objective, "task": story.task(), "glory": glory, "log": glory_log})

	func resume() -> void:
		if mode != "pause":
			return
		menus.close()
		mode = "play"
		Controls.gameplay = true
		# The same Esc press that closed the menu must not open it again.
		no_pause_until = Time.get_ticks_msec() + 250

	func finale() -> void:
		if mode != "play":
			return
		mode = "finale"
		Controls.gameplay = false
		end_urge()
		hud.show_(false)
		hud.letterbox(true)
		hud.clear_hints()
		var y: float = terrain.height(VILLAGE.x, 507)
		player.auto_target = {"x": VILLAGE.x, "z": 507.5, "speed": 3.2}
		cam.set_shot(Vector3(VILLAGE.x + 5.5, y + 2.3, 516.5), Vector3(VILLAGE.x - 0.5, y + 2.2, 506))
		for v in level.villagers:
			v.mood = "cheer"
			v.watch = player
		Audio.set_mood("triumph")
		Audio.fanfare()
		set_knight_mood("cheer", 60)
		dialogue.clear()
		dialogue.say(LINES.finale, 2, _on_finale_said)
		Settings.save_progress({"has_save": false, "checkpoint": 0})

	func _on_finale_said() -> void:
		finale_t = 1.4

	func show_results() -> void:
		mode = "results"
		var lost_armor := armor_max - armor
		var stars := 3 if glory >= 75 and lost_armor <= 1 else (2 if glory >= 45 else 1)
		var seen := {}
		var told: Array = []
		for d in deeds:
			if seen.has(d):
				continue
			seen[d] = true
			if DEEDS.has(d):
				told.append(DEEDS[d])
		roadside.chronicle(told)
		var data := {
			"stars": stars, "glory": _round(glory), "armor": armor, "armor_max": armor_max, "time": play_time, "deeds": told,
			"apples": stats.apples, "bucks": stats.bucks, "kicks": stats.kicks, "log": glory_log, "start_glory": START_GLORY,
		}
		var p: Dictionary = Settings.progress
		Settings.save_progress({
			"completed": true,
			"best_stars": maxi(p.best_stars, stars),
			"best_glory": maxi(p.best_glory, data.glory),
			"best_time": minf(p.best_time, play_time) if p.best_time > 0 else play_time,
		})
		menus.show_results(data)

	# ====================================================================== glory, urges and dents

	func can_be_hurt() -> bool:
		return mode == "play" and knight.mounted() and invuln <= 0 and fail_t < 0 and not player.dodging()

	func set_objective(text: String) -> void:
		objective = text
		hud.set_objective(text)

	func deed(key: String) -> void:
		if not (key in deeds):
			deeds.append(key)

	## Math.round of the original: halves go up.
	func _round(x: float) -> int:
		return int(floor(x + 0.5))

	func add_glory(amount: float, reason: String) -> void:
		var tune: Dictionary = Settings.difficulty_tuning()
		var delta: int = _round(amount * tune.glory_loss) if amount < 0 else int(amount)
		glory = clampi(glory + delta, 0, 100)
		glory_log.append({"delta": delta, "reason": reason, "total": glory})
		hud.set_glory(glory, delta)
		var text := "%s%d Glory · %s" % ["+" if delta > 0 else "", delta, reason]
		hud.toast(text, "good" if delta >= 0 else "bad")
		hud.pop(text, "good" if delta >= 0 else "bad")
		if delta > 0:
			Audio.glory_up()
			var v: Vector3 = knight.head_world()
			particles.sparkle(v.x, v.y + 0.4, v.z)
		elif delta < 0:
			Audio.glory_down()

	## Sir Osric waves his sword about for a bit.
	func celebrate() -> void:
		set_knight_mood("cheer", 3.6)

	func set_knight_mood(ride_mode: String, seconds: float) -> void:
		knight.set_mode(ride_mode)
		mood_t = seconds

	func start_urge(o: Dictionary) -> void:
		var tune: Dictionary = Settings.difficulty_tuning()
		var total: float = o.time if o.time >= 900 else o.time * tune.urge_time
		urge = o.duplicate()
		urge.time = total
		urge.total = total
		urge.age = 0.0
		player.horse.play("snort")

	## `refused` = the player ran out the clock or rode on past.
	func end_urge(refused: bool = false) -> void:
		var u = urge
		if u == null:
			return
		urge = null
		player.tug.active = false
		hud.set_tug(null)
		hud.marker("urge", null)
		hud.marker("safe", null)
		hud.drop_hint("tug")
		hud.drop_hint("buck")
		if refused:
			stats.refused += 1
			set_knight_mood("sulk", 4.5)
			player.horse.play("refuse")
			var on_timeout = u.get("on_timeout")
			if on_timeout != null:
				on_timeout.call()
			else:
				dialogue.say_one(LINES.refuse, 1)

	## Farmer Hobb's pot lid: the next blow breaks it instead of a piece of armour.
	func give_lid() -> void:
		spare += 1
		hud.set_armor(armor, armor_max, false, spare)
		hud.pop("A pot lid · it will take the next blow for him", "info")

	## A blow that costs a piece of armour and throws him from the saddle.
	## `reason`: what hit him, in a few words, for the screen.
	func hurt_knight(cause: String, from_x: float, from_z: float, reason: String = "") -> void:
		if not can_be_hurt():
			return
		take_armor(cause, reason)
		var p = player
		var dx: float = p.x - from_x
		var dz: float = p.z - from_z
		var d := M.hypot(dx, dz)
		if d == 0.0:
			d = 1.0
		dx /= d
		dz /= d
		buck_fall = false
		knight.throw_off(world, dx * 5.5 + (randf() - 0.5) * 2, 7.2, dz * 5.5 + (randf() - 0.5) * 2)
		p.speed *= 0.3
		p.horse.play("hit")
		cam.shake(0.85)
		end_urge()

	func take_armor(cause: String, reason: String = "") -> void:
		stats.hits += 1
		invuln = 3.0
		Audio.hurt()
		hud.flash("hurt")
		if spare > 0:
			# The lid goes instead of the armour.
			spare -= 1
			Audio.clank(1.0)
			hud.set_armor(armor, armor_max, true, spare)
			hud.pop("The pot lid took it" + (" · " + reason if reason != "" else ""), "bad")
			var hv: Vector3 = knight.head_world()
			particles.impact(hv.x, hv.y, hv.z, [0xb0b4c0, 0xffffff, 0xd9a93a])
			dialogue.say(LINES.lid_lost, 1)
			return
		armor = maxi(0, armor - 1)
		hud.set_armor(armor, armor_max, true, spare)
		hud.pop("Armour lost" + (" · " + reason if reason != "" else ""), "bad")
		for piece in knight.set_armor(armor, armor_max):
			# A copy of the piece, left where it was in the world, goes flying.
			var clone: Node3D = piece.duplicate()
			clone.visible = true
			gfx.scene.add_child(clone)
			clone.global_position = piece.global_position
			clone.quaternion = gfx.scene.global_basis.get_rotation_quaternion().inverse() * piece.global_basis.get_rotation_quaternion()
			fling(clone, (randf() - 0.5) * 6, 5 + randf() * 3, (randf() - 0.5) * 6, true)
		var v: Vector3 = knight.head_world()
		particles.impact(v.x, v.y, v.z)
		if armor <= 0:
			fail_cause = cause
			fail_t = 2.6
			Audio.set_mood("silent")
		else:
			dialogue.say_one(LINES.armor_lost, 1)

	## Into the river in full plate. Fished out on the bank, minus some armour.
	func dunk(side: float) -> void:
		if not can_be_hurt() or transition:
			return
		transition = true
		var first_dunk := not dunked
		dunked = true
		var p = player
		p.frozen = true
		end_urge()
		Audio.splash(1.4)
		particles.splash(p.x, WATER_LEVEL, p.z, 40)
		river_fx("splash", p.x, p.z, 2.0)
		dialogue.say(LINES.river_dunk, 2)
		cam.shake(0.5)
		await hud.fade(true, 0.6)
		take_armor("river", "He went under")
		var x: float = 0.0 if absf(p.x) < 8 else clampf(p.x, -60, 70)
		var z: float = TerrainM.river_z(x) + side * 15
		p.place(x, z, 0.0 if side < 0 else PI)
		knight.seat_on(p.horse)
		cam.snap_behind(p.x, p.y, p.z, p.yaw)
		p.horse.play("shake")
		if armor > 0:
			if first_dunk:
				add_glory(2, "Battled the river (lost)")
			dialogue.say(LINES.river_after, 1)
		await hud.fade(false, 0.5)
		p.frozen = false
		transition = false

	## Send a loose object tumbling (armour, a scarecrow's hat).
	func fling(obj: Node3D, vx: float, vy: float, vz: float, temp: bool = false) -> void:
		if not temp:
			obj.reparent(gfx.scene, true)
		var d := Debris.new()
		d.obj = obj
		d.vel = Vector3(vx, vy, vz)
		d.life = 7.0
		d.temp = temp
		d.rest = false
		d.spin = Vector3((randf() - 0.5) * 12, (randf() - 0.5) * 12, (randf() - 0.5) * 12)
		debris.append(d)

	func reach_checkpoint(index: int) -> void:
		if index <= checkpoint:
			level.reach_checkpoint(index - 1)
			return
		checkpoint = index
		var c = level.checkpoints[index - 1]
		level.reach_checkpoint(index - 1)
		Settings.save_progress({"has_save": true, "checkpoint": index})
		Audio.checkpoint()
		hud.banner("Checkpoint", c.name)
		if c.lamp != null:
			particles.sparkle(c.lamp.position.x, c.lamp.position.y, c.lamp.position.z, 26)
		if index == 1:
			dialogue.say([M.pick(LINES.checkpoint_k)] + LINES.checkpoint_h, 1)
		elif randf() < 0.6:
			dialogue.say_one(LINES.checkpoint_k, 0)

	# ====================================================================== player events

	func whinnied() -> void:
		Audio.whinny()
		if not knight.mounted():
			knight.hurry = 7
			if not called_back:
				called_back = true
				dialogue.say(LINES.whinny_call, 1)
			return
		if story.on_whinny():
			return
		if randf() < 0.4:
			dialogue.say_one(LINES.whinny_idle, 0)

	func bucked() -> void:
		if not knight.mounted() or mode != "play":
			return
		var p = player
		stats.bucks += 1
		buck_fall = true
		var side := -1.0 if randf() < 0.5 else 1.0
		knight.throw_off(world, -sin(p.yaw) * 2.5 + cos(p.yaw) * side * 2.5, 6.8, -cos(p.yaw) * 2.5 - sin(p.yaw) * side * 2.5)
		Audio.whoosh(1)
		Audio.clank(0.7)
		deed("bucked")
		add_glory(-8, "Thrown from the saddle")
		dialogue.say(LINES.buck_thrown, 1)
		var u = urge
		if u != null:
			# The urge passes while he is picking himself up. No extra sulk on top.
			urge = null
			p.tug.active = false
			hud.set_tug(null)
			hud.marker("urge", null)
			hud.marker("safe", null)
			hud.marker("do2", null)
			if u.get("on_timeout") != null and u.time < 900:
				stats.refused += 1
		invuln = 2.0

	func bumped(c, speed: float) -> void:
		Audio.thud(0.8)
		cam.shake(0.3)
		story.on_bump(c, speed)
		if knight.mounted():
			Audio.clank(0.5)
			set_knight_mood("flinch", 1.1)
			if speed > 8 and randf() < 0.6:
				dialogue.say_one(LINES.bump, 0)
		var p = player
		if c.kind == "circle" and c.h > 50:
			particles.leaves(c.x, p.y + 3.2, c.z, 14)
		else:
			particles.dust(p.x + sin(p.yaw), p.y + 0.8, p.z + cos(p.yaw), 5)

	func ate(it) -> void:
		var v: Vector3 = player.horse.mouth_world()
		if it.kind == "water":
			Audio.slurp()
			particles.splash(v.x, v.y, v.z, 5)
			dialogue.say_one(LINES.drink_h, 0)
			return
		Audio.munch()
		particles.crumbs(v.x, v.y, v.z, 0xd6453c if it.kind == "apple" else 0xe0c060)
		if it.kind == "apple":
			stats.apples += 1
		hud.toast("Stamina restored · apple" if it.kind == "apple" else "Stamina full · hay", "info")
		if knight.mounted() and randf() < 0.45:
			dialogue.say_one(LINES.eat_k, 0)
		else:
			dialogue.say_one(LINES.hay_h if it.kind == "hay" else LINES.eat_h, 0)

	func hoof_step(leg: int, power: float) -> void:
		if mode == "pause":
			return
		var p = player
		var v: Vector3 = p.horse.hoof_world(leg)
		var surface: String = "water" if p.water > 0.12 and not level.on_bridge(p.x, p.z, p.y) else level.surface_at(v.x, v.z, p.y)
		var quiet := 0.5 if mode == "title" else 1.0
		Audio.hoof(surface, power * quiet, 0.15 if leg % 2 == 0 else -0.15)
		step_count += 1
		# Up to the knees and deeper, every other step drags a leg through the water.
		if surface == "water" and p.water > 0.45 and step_count % 2 == 0:
			Audio.slosh(quiet * (0.45 + 0.5 * minf(p.water, 1.0)), 0.2 if leg % 2 == 0 else -0.2)
		if surface == "water":
			if power > 0.5 or step_count % 2 == 0:
				particles.splash(v.x, maxf(v.y, WATER_LEVEL), v.z, 6 if power > 0.8 else 3)
				river_fx("splash", v.x, v.z, 0.3 if power <= 0.8 else 0.45)
		elif power > 0.7:
			if surface == "grass":
				particles.grass_bits(v.x, v.y, v.z, 2)
			elif surface != "wood":
				particles.dust(v.x, v.y, v.z, 3 if power > 0.95 else 2)

	func land_fx() -> void:
		var p = player
		if p.water > 0.3 and not level.on_bridge(p.x, p.z, p.y):
			Audio.splash(1)
			particles.splash(p.x, WATER_LEVEL, p.z, 26)
			river_fx("splash", p.x, p.z, 1.4)
		else:
			particles.dust(p.x, p.y, p.z, 8)

	# ====================================================================== the loop

	func _process(delta: float) -> void:
		var now := Time.get_ticks_msec()
		var dt := minf(0.05, maxf(0.0005, delta))

		if Controls.pressed("pause") and now > no_pause_until:
			if mode == "play":
				pause()
			elif mode == "intro" and intro_t > 0.6:
				skip_intro()
		if mode == "intro":
			intro_t += dt
			if intro_t > 0.9 and Controls.any_pressed() and not Controls.pressed("pause"):
				dialogue.skip()

		if mode != "pause":
			update(dt)

		if Settings.values.show_fps:
			fps_t += dt
			if fps_t > 0.5:
				hud.set_fps(int(Engine.get_frames_per_second()))
				fps_t = 0.0
		else:
			hud.set_fps(null)

	func skip_intro() -> void:
		dialogue.clear()
		begin_play()

	## Only people and animals near the horse are animated and drawn.
	func _near(z: float, reach: float = 130.0) -> bool:
		return absf(z - player.z) < reach

	func update(dt: float) -> void:
		time += dt
		var p = player
		var playing := mode == "play"
		if playing:
			play_time += dt
		invuln = maxf(0.0, invuln - dt)

		if mode == "title":
			update_title(dt)
		if playing and not transition:
			story.update(dt)
			roadside.update(dt)
		update_urge(dt, playing)

		# Horse and rider.
		var knight_talking: bool = dialogue.speaker() == "knight"
		p.annoyed = M.clamp01((0.55 if knight_talking else 0.0) + (0.25 if urge != null else 0.0) + (0.5 if p.buck_charge() > 0 else 0.0))
		p.alert = 0.7 if urge != null else 0.0
		cam.input(playing and not transition)
		p.update(dt, cam.yaw)
		knight.talking = 1.0 if dialogue.speaker() == "knight" else 0.0
		update_knight_mood(dt, playing)
		knight.update(dt, world, absf(p.speed), M.clamp01((absf(p.speed) - 8) / 4))
		reins.update(p.horse, knight)

		# Everyone else.
		var w := npc_world
		w.horse_x = p.x
		w.horse_z = p.z
		w.horse_speed = p.speed
		var lv = level
		for c in lv.chickens:
			c.root.visible = _near(c.z)
			if c.root.visible:
				c.update(dt, w)
		lv.scarecrow.update(dt)
		var windup: float = 0.9 * Settings.difficulty_tuning().enemy_windup
		for b in lv.bandits:
			b.windup_time = windup
			var shown: bool = _near(b.z) and b.state != "gone"
			b.root.visible = shown
			if shown:
				b.update(dt, w)
		for v in lv.villagers:
			v.root.visible = _near(v.root.position.z)
			if v.root.visible:
				v.update(dt)
		lv.farmer.root.visible = _near(lv.farmer.root.position.z)
		if lv.farmer.root.visible:
			lv.farmer.update(dt)
		lv.update(dt, time)
		sets.update(dt, time, absf(p.z - 150.0) < 70.0)
		particles.update(dt)
		update_debris(dt)
		dialogue.update(dt)

		# Failure and finale timers.
		if fail_t >= 0 and mode == "play":
			fail_t -= dt
			if fail_t <= 0:
				mode = "failed"
				Controls.gameplay = false
				Audio.fail_jingle()
				hud.show_(false)
				dialogue.clear()
				menus.show_failed(FAIL_TEXT.get(fail_cause, "Sir Osric has been bested."))
		if finale_t >= 0:
			finale_t -= dt
			if finale_t <= 0:
				finale_t = -1.0
				show_results()

		# The river answers the horse: rings when it stands, a bow wave and a wake when it
		# moves, and water streaming off it for a few seconds on the bank.
		var rv = level.get("river")
		if rv != null and mode != "title":
			if p.water > 0.03 and p.grounded:
				rv.wade(p.x, p.z, maxf(absf(p.speed), absf(p.strafe)), p.water, p.yaw)
			elif p.dry_t > 0.0 and p.dry_t < 3.0:
				rv.drip(p.x, p.y + 1.2, p.z, 1.0 - p.dry_t / 3.0)
				# Heard as well as seen: quick drops at first, then the odd one.
				drip_t -= dt
				if drip_t <= 0:
					drip_t = randf_range(0.07, 0.16) + p.dry_t * 0.12
					Audio.drip(randf_range(-0.3, 0.3))
			rv.ear = Vector3(p.x, p.y, p.z)

		# Swimming: no hoofbeats, so the strokes make the noise.
		if playing and p.swimming:
			swim_t -= dt * (1.4 if p.speed > 3.3 else 1.0)
			if swim_t <= 0:
				swim_t = 0.52
				swim_side = -swim_side
				Audio.slosh(0.7 + absf(p.speed) * 0.1, 0.25 * swim_side)
				particles.splash(p.x + sin(p.yaw) * 1.1 - cos(p.yaw) * 0.4 * swim_side, WATER_LEVEL, p.z + cos(p.yaw) * 1.1 + sin(p.yaw) * 0.4 * swim_side, 4)
		else:
			swim_t = 0.0

		# Long gallops get him excited.
		if playing and p.gallop_time > 5 and knight.mounted():
			gallop_talk -= dt
			if gallop_talk <= 0:
				gallop_talk = 35.0
				dialogue.say_one(LINES.gallop, 0)
		else:
			gallop_talk = maxf(0.0, gallop_talk - dt)

		cam.update(dt, p.x, p.y, p.z, p.yaw, p.speed, playing)
		gfx.update(dt, time, p.horse.root.position)
		Audio.tick_ambience(dt)
		Audio.set_wind(absf(p.speed) / SPEED.gallop)
		# Louder by the white water, quieter by the still pool.
		var near_river: float = 1 - absf(p.z - TerrainM.river_z(p.x)) / 45
		near_river *= 0.78 + 0.3 * TerrainM.river_rapids(p.x) - 0.26 * TerrainM.river_calm(p.x)
		# The roar carries a little way up and down the bank from the white water itself.
		var roar: float = maxf(TerrainM.river_rapids(p.x), 0.55 * maxf(TerrainM.river_rapids(p.x - 9.0), TerrainM.river_rapids(p.x + 9.0)))
		Audio.set_river(maxf(near_river, 0.85 if p.swimming else 0.0), roar)
		if playing:
			update_hud()

	func update_title(dt: float) -> void:
		# A slow orbit around the pair while Pudding has breakfast.
		title_t += dt
		var p = player
		var a := title_t * 0.11 + 0.6
		cam.set_shot(
			Vector3(p.x + sin(a) * 8.2, p.y + 2.4 + sin(title_t * 0.23) * 0.5, p.z + cos(a) * 8.2),
			Vector3(p.x, p.y + 1.75, p.z), true)
		p.graze = fmod(title_t, 16.0) > 7
		knight.set_mode("scan" if fmod(title_t, 21.0) < 9 else "idle")

	func update_urge(dt: float, playing: bool) -> void:
		var u = urge
		var p = player
		if u == null or not playing:
			p.tug.active = false
			p.look_at = null
			return
		u.age += dt
		if not knight.mounted():
			p.tug.active = false
			hud.set_tug(null)
			return
		if u.time < 900:
			u.time -= dt
			if u.time <= 0:
				end_urge(true)
				return
		var tune: Dictionary = Settings.difficulty_tuning()
		var dx: float = u.target.x - p.x
		var dz: float = u.target.z - p.z
		var dist := M.hypot(dx, dz)
		var yaw_to := atan2(dx, dz)
		var prove := 1.3 if glory < 25 else 1.0
		p.tug.active = dist > 3
		p.tug.yaw = yaw_to
		p.tug.strength = u.pull * tune.pull * prove
		knight.aim = M.angle_diff(p.yaw, yaw_to)
		p.look_at = Vector3(u.target.x, terrain.height(u.target.x, u.target.z) + 1.5, u.target.z)
		hud.set_tug({
			"angle": knight.aim, "strength": M.clamp01(p.tug.strength / 1.5), "label": u.label, "danger": u.danger,
			"time01": M.clamp01(u.time / u.total) if u.total < 900 else -1.0, "resisting": p.resisting,
		})

	func update_knight_mood(dt: float, playing: bool) -> void:
		if mode == "title" or not knight.mounted():
			return
		if mood_t > 0:
			mood_t -= dt
			return
		if not playing:
			return
		var ride_mode := "idle"
		if urge != null:
			ride_mode = "point"
		elif glory < 18:
			ride_mode = "sulk"
		elif fmod(time, 23.0) < 6:
			ride_mode = "scan"
		if urge != null and urge.id == "bandits":
			for b in level.bandits:
				if b.threat() and M.hypot(b.x - player.x, b.z - player.z) < 5.5:
					ride_mode = "swing"
					break
		knight.set_mode(ride_mode)

	func _remove_debris(d: Debris) -> void:
		if d.obj.get_parent() != null:
			d.obj.get_parent().remove_child(d.obj)
		d.obj.queue_free()

	func update_debris(dt: float) -> void:
		for i in range(debris.size() - 1, -1, -1):
			var d: Debris = debris[i]
			var o := d.obj
			d.life -= dt
			if not d.rest:
				d.vel.y -= 17 * dt
				o.position += d.vel * dt
				o.rotation += d.spin * dt
				var ground: float = terrain.height(o.position.x, o.position.z) + 0.1
				if o.position.y < ground and d.vel.y < 0:
					o.position.y = ground
					if absf(d.vel.y) > 2.5:
						d.vel.y *= -0.35
						d.vel.x *= 0.6
						d.vel.z *= 0.6
						d.spin *= 0.5
						if M.hypot(o.position.x - player.x, o.position.z - player.z) < 25:
							Audio.clank(0.25)
					else:
						d.rest = true
			if d.life < 0.6:
				o.scale *= maxf(0.01, 1 - dt * 5)
			if d.life <= 0:
				if d.temp:
					_remove_debris(d)
				else:
					o.visible = false
				debris.remove_at(i)

	# ====================================================================== HUD

	func refresh_hud() -> void:
		hud.set_armor(armor, armor_max, false, spare)
		hud.set_glory(glory, 0)
		hud.set_stamina(player.stamina, player.exhausted)
		hud.set_objective(objective)

	## A world point as a HUD marker: screen position in the viewport's pixel space.
	func project(x: float, y: float, z: float, kind: String, label: String, dist: float) -> Dictionary:
		var point := Vector3(x, y, z)
		var camera: Camera3D = gfx.camera
		var s := camera.unproject_position(point)
		return {"x": s.x, "y": s.y, "behind": camera.is_position_behind(point), "kind": kind, "label": label, "dist": dist}

	func update_hud() -> void:
		var p = player
		hud.set_stamina(p.stamina, p.exhausted)

		# How far to go, measured along the road.
		var s: float = terrain.road_progress(p.x, p.z)
		var goal: float = terrain.road_progress(level.finish.x, level.finish.z)
		hud.set_distance(maxf(0.0, goal - s))

		# Context prompt.
		if not knight.mounted():
			var st: String = knight.state
			if st == "returning" or st == "mounting":
				hud.set_prompt({"key": "", "text": "Stand still so he can climb on"})
			else:
				hud.set_prompt({"key": Controls.label("whinny"), "text": "Whinny to hurry Sir Osric back"})
		elif story.sink > 0.02:
			hud.set_prompt({"key": "", "text": "Sir Osric is taking on water", "progress": M.clamp01(story.sink)})
		elif p.buck_charge() > 0.05:
			hud.set_prompt({"key": Controls.label("buck"), "text": "Bucking him off…", "progress": p.buck_charge()})
		else:
			var urgent = story.prompt()
			var it = null if p.is_eating() else p.nearest_interactable()
			if urgent != null:
				hud.set_prompt(urgent)
			elif it != null:
				hud.set_prompt({"key": Controls.label("interact"), "text": it.label})
			else:
				hud.set_prompt(null)

		# What to do, in plain words.
		var task: String = story.task()
		if task != _task:
			_task = task
			hud.set_task(task)

		# World markers. A diamond is what he wants (red if it will hurt, gold if it is
		# harmless); a green arrow is what the task line is talking about.
		var u = urge
		var todo: Array = story.markers() if Settings.values.hints else []
		var hide_want := false
		if u != null:
			for m: Dictionary in todo:
				if M.hypot(m.x - u.target.x, m.z - u.target.z) < 1.5:
					hide_want = true
		if u != null and knight.mounted() and not hide_want:
			var y: float = terrain.height(u.target.x, u.target.z) + (3.6 if u.id == "windmill" else (1.3 if u.id == "chickens" else 2.6))
			hud.marker("urge", project(u.target.x, y, u.target.z, "danger" if u.danger else "want",
				"He wants this" if u.danger else "He wants this (harmless)", M.hypot(u.target.x - p.x, u.target.z - p.z)))
		else:
			hud.marker("urge", null)
		for i in 2:
			var id: String = "safe" if i == 0 else "do2"
			if i < todo.size():
				var m: Dictionary = todo[i]
				hud.marker(id, project(m.x, terrain.height(m.x, m.z) + float(m.get("lift", 2.6)), m.z, "do", m.label, M.hypot(m.x - p.x, m.z - p.z)))
			else:
				hud.marker(id, null)

	# ====================================================================== for automated checks

	## Test hook: jump to a point on the road.
	func debug_teleport(z: float) -> void:
		var best = terrain.path[0]
		for s in terrain.path:
			if absf(s.z - z) < absf(best.z - z):
				best = s
		player.place(best.x, best.z, atan2(best.dx, best.dz))
		cam.snap_behind(player.x, player.y, player.z, player.yaw)

	## Test hook: fix the camera somewhere (null to release). pos / look: [x, y, z] or Vector3.
	func debug_shot(pos, look = [0, 0, 0]) -> void:
		if pos == null:
			cam.set_shot(null)
		else:
			cam.set_shot(Vector3(pos[0], pos[1], pos[2]), Vector3(look[0], look[1], look[2]), true)

	## Test hook: skip the title and intro.
	func debug_start(from_checkpoint: int = 0) -> void:
		menus.close()
		reset_run()
		checkpoint = from_checkpoint
		respawn()
