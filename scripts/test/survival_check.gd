# Scripted looks at the survival game, for the developer (the player tests the game by
# playing it). Added by scripts/survival_boot.gd when the game is run with
#   godot --path . res://survival.tscn -- --ephemeral --check=<name> --shots=<folder>/
# Checks:
#   look    a new game, then a picture from each region (and one at night at home)
#   spot    pictures all round one place: --at=x,z (and --hour=h)
#   creator the character creator: a few presets and tabs, then Begin and the squire at home
#   strings enemy attack strings against a perfect guard, one creature at a time (prints)
#   stealth how fast a wolf catches on, and a brigand finished from behind (prints)
#   ride    get on Pudding and ride straight: how far her head turns from straight ahead
#   down    felled by a brigand, back up on the second wind, then felled again for good
extends Node

var game
var check := ""
var shots := ""


func _init(game_, check_: String) -> void:
	game = game_
	check = check_
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.substr(8)


func _ready() -> void:
	match check:
		"look":
			_look()
		"spot":
			_spot()
		"fps":
			_fps()
		"fight":
			_fight()
		"strings":
			_strings()
		"stealth":
			_stealth()
		"ride":
			_ride()
		"down":
			_down()
		"creator":
			_creator()
		"title":
			await _wait(3.0)
			await _shot("title")
			get_tree().quit()
		_:
			push_error("survival_check: no check called " + check)
			get_tree().quit(1)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(label: String) -> void:
	if shots == "":
		return
	var img := get_viewport().get_texture().get_image()
	img.save_png(shots + "look_" + label + ".png")
	print("check: picture ", label)


func _look() -> void:
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(4.0)
	await _shot("home")
	# [x, z, yaw, hour, label]
	var spots := [
		[150.0, 40.0, 1.2, 10.0, "forest"],
		[-175.0, -170.0, -2.4, 15.0, "lake"],
		[-390.0, -430.0, -2.3, 11.0, "marsh"],
		[400.0, 420.0, 0.8, 9.5, "hills"],
		[-500.0, 500.0, -0.8, 13.0, "deepwood"],
		[0.0, 10.0, PI, 22.5, "night"],
	]
	for s: Array in spots:
		game._place_hero(float(s[0]), float(s[1]), float(s[2]))
		game.world.set_time(float(s[3]))
		await _wait(3.0)
		await _shot(str(s[4]))
	print("check: done")
	get_tree().quit()


func _spot() -> void:
	var at := Vector2(150, 40)
	var hour := 10.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--at="):
			var p := a.substr(5).split(",")
			at = Vector2(float(p[0]), float(p[1]))
		elif a.begins_with("--hour="):
			hour = float(a.substr(7))
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(1.0)
	for i in 4:
		game._place_hero(at.x, at.y, i * PI * 0.5 + 1.2)
		game.world.set_time(hour)
		await _wait(2.5)
		await _shot("spot_%d" % i)
	get_tree().quit()


## Frame rate all round one place (--at=x,z): four directions, each held a few seconds
## with no pictures taken, so nothing but the game itself is measured.
func _fps() -> void:
	var at := Vector2(150, 40)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--at="):
			var p := a.substr(5).split(",")
			at = Vector2(float(p[0]), float(p[1]))
		elif a.begins_with("--set="):
			# --set=key:value, e.g. --set=shadows:false or --set=quality:medium
			var kv := a.substr(6).split(":")
			var v: Variant = kv[1]
			if kv[1] == "true" or kv[1] == "false":
				v = kv[1] == "true"
			Settings.set_value(kv[0], v)
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(1.0)
	for i in 4:
		game._place_hero(at.x, at.y, i * PI * 0.5 + 1.2)
		game.world.set_time(10.0)
		await _wait(2.0)
		var f0 := Engine.get_frames_drawn()
		var t0 := Time.get_ticks_usec()
		await _wait(4.0)
		var fps := (Engine.get_frames_drawn() - f0) / ((Time.get_ticks_usec() - t0) / 1e6)
		print("check fps: dir %d  %.0f fps  %.0fk tris  %d draws" % [i, fps,
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	get_tree().quit()


## Creatures in the real world: one of each put round Wren in the Greenwood. First they
## are left to act on their own (who comes, who runs), then Wren locks on and swings.
## Prints what each is doing and where its feet are against the ground; pictures with
## --shots=<folder>/.
func _fight() -> void:
	var at := Vector2(150, 40)
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(1.0)
	var cb = game.combat
	cb.spawning = false
	for c in cb.creatures.duplicate():
		cb.remove(c)
	game._place_hero(at.x, at.y, 0.0)
	game.world.set_time(10.0)
	await _wait(1.5)
	var hp: Vector3 = cb.hero_pos()
	var put := [["wolf", 0.0, 8.0], ["wolf", 0.5, 9.0], ["boar", -1.2, 10.0], ["deer", 1.6, 12.0], ["bear", 3.0, 16.0]]
	for e: Array in put:
		var a: float = e[1]
		var c = cb.spawn(str(e[0]), hp.x + sin(a) * float(e[2]), hp.z + cos(a) * float(e[2]))
		cb.strengthen(c, 0.3)
	_report("spawned")
	cb.script_input = {}
	await _wait(5.0)
	_report("after 5 s on their own")
	await _shot("fight_0")
	# Wren fights: lock on, then light blows.
	cb.script_input = {"lock_on": true}
	await _wait(0.1)
	cb.script_input = {}
	for i in 24:
		cb.script_input = {"attack": true}
		await _wait(0.08)
		cb.script_input = {}
		await _wait(0.3)
		if i == 8:
			await _shot("fight_1")
	_report("after Wren's blows")
	await _shot("fight_2")
	get_tree().quit()


## Attack strings and deflects: a sword brigand, a club brigand, a wolf and a bear come at
## Wren one at a time, and Wren raises the guard just before every blow lands (a perfect
## player). Prints the longest string each managed and how many blows were turned aside.
func _strings() -> void:
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(1.0)
	var cb = game.combat
	cb.spawning = false
	for c in cb.creatures.duplicate():
		cb.remove(c)
	game._place_hero(150.0, 40.0, 0.0)
	game.world.set_time(10.0)
	await _wait(1.0)
	var hp: Vector3 = cb.hero_pos()
	# One at a time: four at once and the guard never comes down between their blows, so
	# nothing is ever a fresh raise (a block, not a deflect) and the check says nothing.
	var put := [["brigand", 0.0, 4.0, "sword"], ["brigand", 1.5, 5.0, "club"], ["wolf", -1.5, 6.0, ""], ["bear", 3.0, 7.0, ""]]
	var best := {}
	for e: Array in put:
		var a: float = e[1]
		var c = cb.spawn(str(e[0]), hp.x + sin(a) * float(e[2]), hp.z + cos(a) * float(e[2]), INF, str(e[3]))
		# Already in a fight: since creatures have to notice you first, a still squire could
		# stand unnoticed beside one for the whole check.
		preload("res://scripts/survival/combat/ai.gd").provoked(c, cb)
		best[c] = [0, 0, 0, 0, "", ""]  # longest string, deflects in this string, all deflects, most in one, posture, broken
		var t := 0.0
		while t < 16.0 and cb.creatures.has(c):
			var guard := false
			if c.combo_deflects > best[c][1]:
				best[c][2] += 1
			best[c][1] = c.combo_deflects
			best[c][3] = maxi(best[c][3], c.combo_deflects)
			if c.state == "attack" and not c.attack.is_empty():
				# Raise it as the blow is about to reach (as a player would watch the blade).
				var gap: float = Vector2(c.x - game.hero.x, c.z - game.hero.z).length() - c.radius - cb.hero_radius()
				var near: bool = gap <= float(c.attack.reach) + 0.35
				var late: bool = c.act == "windup" and c.act_dur - c.act_t < 0.08 and near
				if (late or (c.act == "strike" and not c.hit_done and near)) and not c.attack.has("perilous"):
					guard = true
					game.hero.yaw = atan2(c.x - game.hero.x, c.z - game.hero.z)
				best[c][0] = maxi(best[c][0], c.combo_i + 1)
			cb.script_input = {"block": guard}
			game.hero.vitals.health = float(game.hero.vitals.get("health_max", 100.0))
			await get_tree().process_frame
			t += get_process_delta_time()
		cb.script_input = {}
		best[c][4] = "%.0f/%.0f" % [float(c.posture), float(c.posture_max)]
		best[c][5] = str(c.broken)
		print("check strings: %-7s %-5s  longest string %d  deflected %d (most in one string %d)  posture %s  broken %s" % [c.kind,
			c.weapon(), best[c][0], best[c][2], best[c][3], best[c][4], best[c][5]])
		if cb.creatures.has(c):
			cb.remove(c)
		await _wait(0.5)
	get_tree().quit()


## Awareness: a wolf 14 m off looking straight at Wren, who stands still (how long until it
## stares, and until the "!"); then a brigand 2 m away with its back turned (still unaware,
## and a deathblow on offer?). With --shots=, a picture of each moment.
func _stealth() -> void:
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(1.0)
	var cb = game.combat
	cb.spawning = false
	for c in cb.creatures.duplicate():
		cb.remove(c)
	game._place_hero(150.0, 40.0, 0.0)
	game.world.set_time(10.0)
	await _wait(1.0)
	var hp: Vector3 = cb.hero_pos()
	var wolf = cb.spawn("wolf", hp.x, hp.z + 14.0, PI)
	var t := 0.0
	var stare := -1.0
	var shot := false
	while t < 8.0 and wolf.alarm_t <= 0.0:
		if stare < 0.0 and wolf.aware > 0.3:
			stare = t
		if not shot and wolf.aware > 0.6:
			shot = true
			await _shot("stealth_filling")
		await get_tree().process_frame
		t += get_process_delta_time()
	await _shot("stealth_spotted")
	print("check stealth: wolf 14 m ahead, Wren standing still: stares after %.1f s, spotted after %.1f s (state %s)" % [stare, t, wolf.state])
	cb.remove(wolf)
	game._place_hero(150.0, 40.0, 0.0)
	await _wait(0.5)
	hp = cb.hero_pos()
	var b = cb.spawn("brigand", hp.x, hp.z + 2.0, 0.0, "sword")
	game.hero.yaw = 0.0
	await _wait(1.5)
	print("check stealth: brigand 2 m off, back turned, after 1.5 s: aware %.2f, state %s, deathblow on offer %s" % [b.aware, b.state, str(cb.deathblow_c == b)])
	get_tree().quit()


## Pudding's head while ridden: Wren stands beside her a moment (she looks at Wren), gets
## on, and rides straight ahead. The head should face the way she goes, not keep turning
## back to where Wren stood.
func _ride() -> void:
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(1.0)
	var hero = game.hero
	var m = hero.mount
	game._place_hero(150.0, 40.0, 0.0)
	game._place_horse(151.3, 40.0, 0.0)
	game.world.set_time(10.0)
	await _wait(2.5)
	print("check ride: standing beside her, head turned %.2f rad" % m.horse.look_yaw)
	# She may have wandered a step or two while grazing: back beside Wren (her head keeps
	# whatever it was looking at, which is the point of the check).
	m.x = hero.x + 1.3
	m.z = hero.z
	if not hero.try_mount():
		print("check ride: could not get on")
		get_tree().quit()
		return
	await _wait(2.5)
	m.autorun = true
	var most := 0.0
	var t := 0.0
	while t < 5.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		if t > 1.0:
			most = maxf(most, absf(float(m.horse.look_yaw)))
	m.autorun = false
	print("check ride: mounted %s, rode %.0f m, head turned at most %.2f rad while riding straight" % [str(hero.mounted),
		Vector2(m.x - 151.3, m.z - 40.0).length(), most])
	get_tree().quit()


## The second wind: a brigand fells Wren (who is down to a sliver of health and does not
## guard). Does the brigand lose interest, does attack get Wren back up with half their
## health, is the brigand's back turned, and is a second fall the same day the real thing?
func _down() -> void:
	const AIs = preload("res://scripts/survival/combat/ai.gd")
	await _wait(1.0)
	game.menus.chosen_name = "Wren"
	game._new_game()
	await _wait(1.0)
	var cb = game.combat
	cb.spawning = false
	for c in cb.creatures.duplicate():
		cb.remove(c)
	game._place_hero(150.0, 40.0, 0.0)
	game.world.set_time(10.0)
	await _wait(1.0)
	var hp: Vector3 = cb.hero_pos()
	var b = cb.spawn("brigand", hp.x, hp.z + 2.5, PI, "sword")
	cb.script_input = {}
	game.hero.vitals.health = 4.0
	var t := 0.0
	while t < 20.0 and not cb.downed() and game.mode == "play":
		await get_tree().process_frame
		t += get_process_delta_time()
	print("check down: felled after %.1f s: downed %s, mode %s" % [t, str(cb.downed()), game.mode])
	await _wait(1.6)
	await _shot("down_offer")
	print("check down: lying there 1.6 s: brigand %s, %.1f m off, aggro %s" % [b.state,
		Vector2(b.x - game.hero.x, b.z - game.hero.z).length(), str(b.aggro)])
	cb.script_input = {"attack": true}
	await get_tree().process_frame
	await get_tree().process_frame
	cb.script_input = {}
	var v: Dictionary = game.hero.vitals
	print("check down: got up: health %.0f/%.0f, second wind left %s, mode %s, brigand %s aware %.2f" % [float(v.health),
		float(v.health_max), str(cb.second_wind), game.mode, b.state, b.aware])
	await _wait(1.5)
	await _shot("down_up")
	# The same day again: provoke it, stand there with a sliver of health.
	game.hero.vitals.health = 4.0
	AIs.provoked(b, cb)
	t = 0.0
	while t < 20.0 and game.mode == "play" and not cb.downed():
		await get_tree().process_frame
		t += get_process_delta_time()
	print("check down: felled again after %.1f s: downed %s, mode %s (should be dead)" % [t, str(cb.downed()), game.mode])
	cb.script_input = null
	get_tree().quit()


func _report(label: String) -> void:
	var cb = game.combat
	var hp: Vector3 = cb.hero_pos()
	print("check fight: %s  (Wren health %.0f/%.0f, stamina %.0f, lock %s)" % [label, float(game.hero.vitals.health),
		float(game.hero.vitals.get("health_max", 100.0)), float(game.hero.vitals.stamina), str(cb.lock.kind) if cb.lock != null else "-"])
	for c in cb.creatures:
		var gy: float = game.world.height(c.x, c.z)
		print("    %-5s %-6s hp %5.1f/%5.1f  state %-8s  %5.1f m away  feet %+.2f m off the ground" % [c.kind,
			"alive" if c.alive() else "dead", float(c.vitals.health), float(c.vitals.health_max), str(c.state),
			Vector2(c.x - hp.x, c.z - hp.z).length(), float(c.y) - gy])


func _creator() -> void:
	await _wait(1.5)
	game.menus.show_naming()
	await _wait(3.5)
	await _shot("creator_start")
	var c = game.creator
	# [preset, tab, label]
	for step in [[1, "eyes", "eyes"], [5, "hair", "hair"], [1, "outfit", "rowan_outfit"], [7, "outfit", "fen_outfit"], [4, "outfit", "bram_outfit"], [2, "start", "hob"]]:
		c._pick_preset(int(step[0]))
		c._set_tab(str(step[1]))
		await _wait(1.6)
		await _shot("creator_" + str(step[2]))
	c._finish()
	await _wait(4.0)
	await _shot("creator_world")
	get_tree().quit()
