# Headless walk through the game's flow, driven through Game's own methods (no input):
# title -> new game -> intro -> play -> gate, urges, checkpoint, scarecrow, a blow,
# a buck, a dunk, pause, failure, retry, finale, results, back to the title.
# It checks glory / armour / deeds / modes against the numbers in game.ts and story.ts.
#
# Run (fixed time step, so it does not depend on how fast the machine is):
#   godot --headless --fixed-fps 60 --path . --quit-after 60000 res://test/game_flow_test.tscn -- --ephemeral
extends Node3D

const GameM = preload("res://scripts/game/game.gd")
const M = preload("res://scripts/core/mathx.gd")

var game
var fails := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print(("ok    " if ok else "FAIL  ") + what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait until cond.call() is true (at most `seconds` of game time). Returns whether it happened.
func until(cond: Callable, seconds: float) -> bool:
	for i in int(seconds * 60.0):
		if cond.call():
			return true
		await get_tree().process_frame
	return cond.call()


func remounted(seconds: float = 40.0) -> bool:
	# He walks back by himself; a whinny hurries him. The horse just stands.
	game.whinnied()
	return await until(func(): return game.knight.mounted(), seconds)


func _ready() -> void:
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	Settings.values.difficulty = "standard"
	Settings.values.hints = true
	game = GameM.Game.new()
	add_child(game)
	await run()
	print("GAME FLOW TEST: %s (%d failed)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(0 if fails == 0 else 1)


func run() -> void:
	var g = game
	await frames(30)
	check(g.mode == "title" and g.menus.is_open() and g.menus.current() == "title", "boots to the title screen (mode %s)" % g.mode)
	check(g.glory == 30 and g.armor == 5 and g.armor_max == 5, "starts with glory 30, armour 5/5")
	check(not Controls.gameplay, "no gameplay input on the title screen")

	# --- new game: fade, intro shot, opening lines, then play
	g.new_game()
	check(await until(func(): return g.mode == "intro", 3.0), "new game reaches the intro")
	check(g.player.frozen and not g.menus.is_open(), "horse is frozen during the intro, menu closed")
	await until(func(): return g.dialogue.busy() and not g.transition, 3.0)
	check(g.dialogue.speaker() == "knight" or g.dialogue.busy(), "intro lines are being spoken")
	await frames(60)
	g.skip_intro()
	check(g.mode == "play" and not g.player.frozen and Controls.gameplay and not g.dialogue.busy(), "skipping the intro starts play")
	check(g.objective == "Carry Sir Osric to Lower Puddle", "objective set")
	await frames(30)

	# --- the paddock gate
	var hit: bool = g.story.on_kick(0.0, 22.0, 0.0, -1.0)
	check(hit and g.level.gate.open and g.glory == 33 and "gate" in g.deeds, "kicking the gate opens it: glory %d" % g.glory)
	await frames(10)

	# --- chickens: the urge starts, pulls, and is refused by riding on
	g.player.place(0.0, 52.0, 0.0)
	await frames(5)
	check(g.urge != null and g.urge.id == "chickens" and g.urge.total == 80.0 and not g.urge.danger, "chicken urge started")
	await frames(30)
	check(g.player.tug.active and absf(g.player.tug.strength - 0.8) < 1e-6, "he hauls on the reins (strength %.2f)" % g.player.tug.strength)
	check(g.player.look_at != null and g.knight.mode == "point", "horse looks at the target, knight points")
	g.debug_teleport(106.0)
	await frames(3)
	check(g.urge == null and g.glory == 28 and g.stats.refused == 1 and g.story.chickens == "done", "riding past refuses it: glory %d, refused %d" % [g.glory, g.stats.refused])
	check(not g.player.tug.active, "reins released")

	# --- first shrine
	var c0 = g.level.checkpoints[0]
	g.player.place(c0.x, c0.z, c0.yaw)
	await frames(3)
	check(g.checkpoint == 1 and c0.reached and Settings.progress.checkpoint == 1, "checkpoint 1 reached and saved")

	# --- windmill urge; the scarecrow is the safer giant
	g.debug_teleport(124.0)
	await frames(3)
	check(g.urge != null and g.urge.id == "windmill" and g.urge.get("safe") != null and g.urge.danger, "windmill urge started (with a safe target)")
	await frames(20)
	var sc = g.level.scarecrow
	g.player.place(sc.x, sc.z - 1.0, 0.0)
	g.player.speed = 6.0
	var before: int = g.glory
	await frames(3)
	check(sc.burst and g.urge == null and g.glory == before + 7 and "scarecrow" in g.deeds, "scarecrow run down: glory %d -> %d" % [before, g.glory])
	check(g.debris.size() == 1 and not g.debris[0].temp, "its hat goes flying")
	check(g.knight.mode == "cheer", "he celebrates")
	await frames(60)

	# --- a blow: one piece of armour, thrown from the saddle, climbs back on
	g.invuln = 0.0
	before = g.glory
	g.hurt_knight("bandit", g.player.x + 1.0, g.player.z)
	check(g.armor == 4 and g.stats.hits == 1 and not g.knight.mounted() and g.invuln == 3.0, "a blow costs one armour and unseats him (armour %d)" % g.armor)
	check(g.debris.size() >= 2, "lost armour goes flying (%d loose things)" % g.debris.size())
	check(not g.can_be_hurt(), "cannot be hurt again at once")
	await frames(20)
	check(await remounted(), "he walks back and mounts (state %s)" % g.knight.state)
	check(g.invuln > 0.0 and g.glory == before, "a moment of grace after mounting; no glory lost for a blow")

	# --- bucking him off
	before = g.glory
	g.bucked()
	check(not g.knight.mounted() and g.glory == before - 8 and g.stats.bucks == 1 and "bucked" in g.deeds, "bucking: glory %d -> %d" % [before, g.glory])
	check(g.armor == 4, "bucking costs no armour")
	await frames(20)
	check(await remounted(), "he mounts again after the buck")
	await frames(120)

	# --- the river
	g.invuln = 0.0
	before = g.glory
	g.debug_teleport(292.0)
	await frames(3)
	g.dunk(-1)
	check(g.transition and g.player.frozen, "dunk freezes the horse while the screen fades")
	check(await until(func(): return not g.transition, 5.0), "dunk finishes")
	check(g.armor == 3 and g.glory == before + 2 and g.knight.mounted() and not g.player.frozen, "dunk: armour %d, glory %d -> %d" % [g.armor, before, g.glory])
	before = g.glory
	g.invuln = 0.0
	g.dunk(-1)
	await until(func(): return not g.transition, 5.0)
	check(g.armor == 2 and g.glory == before, "second dunk: armour %d and no consolation glory" % g.armor)

	# --- pause
	g.pause()
	check(g.mode == "pause" and g.menus.current() == "pause" and not Controls.gameplay, "pause opens the pause menu")
	var t0: float = g.time
	await frames(30)
	check(g.time == t0, "nothing moves while paused")
	g.resume()
	check(g.mode == "play" and not g.menus.is_open() and Controls.gameplay, "resume")

	# --- failure and retry
	g.armor = 1
	g.invuln = 0.0
	g.glory = 12
	g.hurt_knight("windmill", g.player.x + 1.0, g.player.z)
	check(g.armor == 0 and g.fail_t > 0.0, "last armour gone")
	g.dialogue.say(GameM.LINES.idle[0], 1)
	check(await until(func(): return g.mode == "failed", 4.0), "failure after a pause")
	check(g.menus.current() == "failed" and not g.dialogue.busy(), "fail menu shown, dialogue cleared")
	g.retry()
	check(await until(func(): return g.mode == "play" and not g.transition, 4.0), "retry returns to play")
	check(g.armor == g.armor_max and g.glory == 30 and g.checkpoint == 1 and g.knight.mounted(), "retry: full armour, glory at least 30 (%d), from shrine 1" % g.glory)
	check(M.hypot(g.player.x - c0.x, g.player.z - c0.z) < 0.01, "back at the shrine")

	# --- chickens, properly this time: gallop through the flock
	g.debug_start(0)
	await frames(3)
	g.player.place(0.0, 52.0, 0.0)
	await frames(3)
	check(g.urge != null and g.urge.id == "chickens", "chicken urge again after a restart")
	var fx := 0.0
	var fz := 0.0
	for c in g.level.chickens:
		fx += c.x
		fz += c.z
	fx /= g.level.chickens.size()
	fz /= g.level.chickens.size()
	before = g.glory
	var won := false
	for i in 600:
		# Keep charging whatever is left of the flock's middle.
		var near = g.level.chickens[0]
		for c in g.level.chickens:
			if M.hypot(c.x - g.player.x, c.z - g.player.z) > 4.0:
				near = c
				break
		g.player.place(near.x, near.z, 0.0)
		g.player.speed = 10.0
		await get_tree().process_frame
		if g.story.chickens == "done":
			won = true
			break
	check(won and g.glory == before + 5 and "chickens" in g.deeds and g.urge == null, "routing the chickens: glory %d -> %d" % [before, g.glory])
	check(g.level.farmer.mood == "fist" and g.level.farmer.watch == g.player, "the farmer shakes her fist")

	# --- the windmill's sails
	g.debug_start(1)
	await frames(3)
	var wm = GameM.TerrainM.WINDMILL
	await until(func(): return g.level.blade_low(), 10.0)
	g.invuln = 0.0
	before = g.glory
	g.player.place(wm.x - 3.5, wm.z, 0.0)
	await frames(2)
	check(g.armor == g.armor_max - 1 and not g.knight.mounted() and "windmill" in g.deeds and g.glory == before + 2, "a sail knocks him off: armour %d, glory %d -> %d" % [g.armor, before, g.glory])
	check(g.story.windmill == "done" and g.urge == null, "that settles the windmill")

	# --- the bridge
	g.debug_start(2)
	await frames(3)
	g.debug_teleport(266.0)
	await frames(3)
	check(g.urge != null and g.urge.id == "river" and g.urge.total == 999.0 and g.objective == "Swim the torrent in full plate, like a hero", "river urge started (no time limit)")
	await frames(30)
	var bz: float = g.level.bridge_z
	g.player.place(0.0, bz - 5.0, 0.0)
	await frames(2)
	check(g.story.used_bridge, "on the bridge deck")
	before = g.glory
	g.player.place(0.0, GameM.TerrainM.river_z(0.0) + 14.0, 0.0)
	await frames(2)
	check(g.story.river == "done" and g.glory == before + 10 and "bridge" in g.deeds and g.urge == null, "crossing by the bridge: glory %d -> %d" % [before, g.glory])
	check(g.objective == "Ride on to Lower Puddle", "objective after the river")

	# --- the brigands
	g.debug_start(3)
	await frames(3)
	g.debug_teleport(375.0)
	g.invuln = 999.0
	await frames(3)
	check(g.urge != null and g.urge.id == "bandits" and g.story.bandits == "active", "brigands: urge started")
	check(g.level.bandits[0].state != "idle", "brigands alerted (%s)" % g.level.bandits[0].state)
	await frames(30)
	before = g.glory
	var big = g.level.bandits[2]
	# An ordinary kick staggers a small brigand; the second one fells him.
	for b in g.level.bandits:
		if not b.big:
			g._on_kick(b.x, b.z, 0.0, 1.0)
	check(g.glory == before and g.stats.kicks == 2 and g.story.fight.felled == 0, "a first kick only staggers them: glory %d -> %d" % [before, g.glory])
	for b in g.level.bandits:
		if not b.big:
			g._on_kick(b.x, b.z, 0.0, 1.0)
	check(g.glory == before + 4 and g.story.fight.felled == 2 and g.knight.mode == "swing", "two small brigands felled: glory %d -> %d" % [before, g.glory])
	# Big Mabel blocks from the front; stunned (a whinny), she takes three.
	g.player.place(big.x + sin(big.yaw) * 2.0, big.z + cos(big.yaw) * 2.0, 0.0)
	var blocked_before: int = g.story.fight.blocked
	g.story.fight.strike(big, 0.0, 1.0)
	check(g.story.fight.blocked == blocked_before + 1 and big.hp == 3, "Big Mabel blocks a kick from the front (hp %d)" % big.hp)
	for i in 3:
		g.invuln = 999.0
		await until(func(): return big.solid(), 20.0)
		big.stun()
		g.story.fight.strike(big, 0.0, 1.0)
	g.invuln = 999.0
	await frames(3)
	var bar = g.level.barricade
	check(g.glory == before + 4 + 3 + 5 + 4 and "bandits" in g.deeds and "clean" in g.deeds and g.story.bandits == "done" and g.urge == null, "all three down, not a scratch: glory %d -> %d" % [before, g.glory])
	check(g.objective == "Storm the brigands’ fortress" and not bar.broken, "objective: the barricade")
	for i in GameM.SetpiecesM.BARRICADE_KICKS - g.story.bar_kicks:
		check(not bar.broken, "barricade still standing after %d kicks" % g.story.bar_kicks)
		g._on_kick(bar.x, bar.z, 0.0, 1.0)
	check(bar.broken and g.glory == before + 16 + 4 and "barricade" in g.deeds and g.objective == "Ride on to Lower Puddle", "barricade down: glory %d -> %d" % [before, g.glory])
	await frames(30)

	# --- bandits: checkpoint 4 start skips them; then the finale
	g.debug_start(4)
	await frames(5)
	check(g.mode == "play" and g.checkpoint == 4 and g.level.barricade.broken and g.level.gate.open, "debug_start(4): past the brigands")
	check(g.objective == "Ride on to Lower Puddle", "objective for the last stretch")
	g.glory = 80
	var f = g.level.finish
	g.player.place(f.x, f.z - 3.0, 0.0)
	await frames(3)
	check(g.mode == "finale" and g.player.auto_target != null and not Controls.gameplay, "arriving starts the finale")
	check(Settings.progress.has_save == false, "the save is cleared at the finale")
	var done: bool = false
	for i in 60 * 60:
		if g.mode == "results":
			done = true
			break
		g.dialogue.skip()
		await get_tree().process_frame
	check(done and g.menus.current() == "results", "finale lines end in the results screen")
	check(Settings.progress.completed and Settings.progress.best_stars == 3 and Settings.progress.best_glory == 80, "results saved: %d stars, glory %d" % [Settings.progress.best_stars, Settings.progress.best_glory])

	# --- stars
	g.glory = 80
	g.armor = g.armor_max - 2
	g.show_results()
	check(Settings.progress.best_stars == 3, "best stars are kept")
	g.to_title()
	check(await until(func(): return g.mode == "title" and not g.transition, 4.0), "back to the title")
	check(g.menus.current() == "title" and g.glory == 30 and g.checkpoint == 0, "title state reset")
	await frames(60)
