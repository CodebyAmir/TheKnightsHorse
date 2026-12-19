# The survival game: the loop that ties the world, the squire and Pudding, the fighting,
# and everything the player manages (pack, saddlebags, chests, crafting, building, food
# and water, sleep, death, raids, Sir Osric, the HUD and the screens, saving).
#
# Started by survival.tscn -> scripts/survival_boot.gd, which adds one MainGame.
# Use as:  const MainGameM = preload("res://scripts/survival/main_game.gd")
#          add_child(MainGameM.MainGame.new())
#
# Modes:
#   title   the title menu over a slow turn round the homestead (the saved one, if any)
#   play    the game; the inventory / crafting / build / map screens open on top of it
#           while the world keeps going (as in Rust), and pause stops everything
#   dead    the squire has fallen: a moment, then the "You fell" menu
#   sleep   the screen is dark while the night passes
#
# The other areas' modules are loaded by path when they exist and parse, so this file
# never stops working while they are being written:
#   WORLD   scripts/survival/world/world.gd    World.new(seed)
#   HERO    scripts/survival/hero/hero.gd      Hero.new(world, ev), cam.gd Cam.new(camera, world)
#   COMBAT  scripts/survival/combat/combat.gd  Combat.new(world, hero, cam, ev)
# and otherwise stand in from scripts/survival/stand_ins.gd (every use marked STAND-IN).
#
# The event hub `ev` (a Dictionary of Callables) is made here and handed to every module:
#   on_hero_event(name, phase)  on_node_hit(node_id, tool_kind, power)  on_loot(kind, pos)
#   on_structure_hit(id, amount)  structures() -> Array  on_hero_died()  on_mount_down()
#   toast(text, kind)  say(who, text)
# and, for COMBAT and HERO:
#   held() -> Dictionary        what is in the hand (Items.held_info): tool, power, damage,
#                               reach, light, and usable = true when a left click should
#                               NOT swing (food in the hand, build mode, a screen open)
#   armor() -> float            share of incoming harm the worn armour takes (0..0.75)
#   horse_armor() -> float      the same for Pudding (barding)
extends RefCounted

const Items = preload("res://scripts/survival/items.gd")
const InvM = preload("res://scripts/survival/inventory.gd")
const CraftM = preload("res://scripts/survival/crafting.gd")
const BuildM = preload("res://scripts/survival/building.gd")
const GatherM = preload("res://scripts/survival/gathering.gd")
const NeedsM = preload("res://scripts/survival/needs.gd")
const SaveM = preload("res://scripts/survival/save.gd")
const LinesHome = preload("res://scripts/survival/lines_home.gd")
const HomeNpcM = preload("res://scripts/survival/home_npc.gd")
const StandIns = preload("res://scripts/survival/stand_ins.gd")
const HudM = preload("res://scripts/survival/ui/hud.gd")
const ScreensM = preload("res://scripts/survival/ui/screens.gd")
const SMenusM = preload("res://scripts/survival/ui/menus.gd")
const CreatorM = preload("res://scripts/survival/ui/creator.gd")
const Looks = preload("res://scripts/survival/hero/looks.gd")
const DialogueM = preload("res://scripts/game/dialogue.gd")
const Kit = preload("res://scripts/ui/kit.gd")

const PATH_WORLD := "res://scripts/survival/world/world.gd"
const PATH_HERO := "res://scripts/survival/hero/hero.gd"
const PATH_CAM := "res://scripts/survival/hero/cam.gd"
const PATH_COMBAT := "res://scripts/survival/combat/combat.gd"

## How far E reaches, on foot (metres from the squire to the edge of a thing).
const REACH := 2.2
## Saddlebags open within this distance of Pudding (or when riding).
const BAGS_REACH := 4.0
## Saddlebag slots by level (the saddler makes them bigger).
const BAG_SLOTS := {1: 16, 2: 24, 3: 32}
const PACK_SLOTS := 24
## Seconds between autosaves while playing.
const AUTOSAVE := 180.0
## Hold E this long to repair or upgrade.
const HOLD := 0.9
## The first day raiders may come.
const RAID_FROM_DAY := 3


## Loads an inner class from a script another worker is still writing. Returns null if
## the file is missing or does not parse yet.
static func load_class(path: String, cls: String):
	if not ResourceLoader.exists(path):
		return null
	var scr = load(path)
	if scr == null or not (scr is Script) or not scr.can_instantiate():
		return null
	return scr.get_script_constant_map().get(cls, null)


class MainGame extends Node3D:
	const G = preload("res://scripts/survival/main_game.gd")

	# ---- the other areas
	var world
	var hero
	var cam
	var combat
	var camera: Camera3D
	## Which modules are the real ones (false: a stand-in).
	var real := {"world": false, "hero": false, "cam": false, "combat": false}
	var ev := {}

	# ---- what the player manages
	var pack
	var bags
	## Worn armour: slot -> item id.
	var equip := {}
	var equip_version := 0
	## The hotbar slot in use (0..7).
	var selected := 0
	var sheathed := false
	## Pudding's gear: bags 1..3, shoes 0..1, barding 0..1.
	var upgrades := {"bags": 1, "shoes": 0, "barding": 0}
	var base
	var gatherer
	var crafter
	var needs
	var osric
	var dialogue
	var made := {}  # recipe ids made at least once (for the "Next:" line)
	var respawn_id := -1  # the bed the squire wakes at
	var squire_name := "Wren"
	## How the squire looks (the creator's choices; scripts/survival/hero/looks.gd).
	var looks := {}
	var seed_ := 0
	var stats := {"deaths": 0, "raids": 0, "days": 1}

	# ---- interface
	var hud
	var screens
	var menus
	var creator

	# ---- state
	var mode := "boot"
	var _started := false
	var _autosave_t := 0.0
	var _target = null  # what E would do now
	var _hold_t := 0.0
	var _hold_armed := false
	var _pending_gather = null  # [node id, seconds waited]
	var _pending_use = null  # {id, i, t}
	var _building := ""
	var _region_id := ""
	var _region_wait := ""
	var _region_t := 0.0
	var _torch: OmniLight3D
	var _title_t := 0.0
	var _horse_home_t := -1.0
	var _held_key := "~"
	var _closed_frame := -1
	var _death_t := -1.0
	var _death_cause := ""
	var _glow_t := 0.0
	var _slow_t := 0.0
	var _fps_t := 0.0
	var _haul := {}
	var _was_home := true
	var _raid := {"key": -1, "tonight": false, "warned": false, "started": false, "seen": false, "done": false, "t": 0.0}
	var _last_hours := 0.0
	var _day_turn := 6.0  # the hour at which world.day goes up (learnt by watching)
	var _last_day := 1
	var _river := 0.0

	func _ready() -> void:
		name = "MainGame"
		Controls.set_profile("survival")
		Controls.gameplay = false
		_build()
		_boot_title()

	# ================================================================== building the game

	func _build() -> void:
		camera = Camera3D.new()
		camera.name = "Camera"
		camera.fov = float(Settings.values.get("fov", 62.0))
		camera.far = 1600.0
		camera.near = 0.08
		add_child(camera)
		camera.current = true

		ev = {
			"on_hero_event": _on_hero_event,
			"on_node_hit": _on_node_hit,
			"on_loot": _on_loot,
			"on_structure_hit": _on_structure_hit,
			"structures": func() -> Array: return base.public_list() if base != null else [],
			"on_hero_died": _on_hero_died,
			"on_mount_down": _on_mount_down,
			"toast": toast,
			"say": func(who: String, text: String) -> void: say_lines([{"who": who, "text": text}], 1),
			"held": held,
			"armor": armor_total,
			"horse_armor": func() -> float: return 0.33 if int(upgrades.barding) > 0 else 0.0,
		}

		# The seed: the saved world's, or a new one.
		var saved = SaveM.read()
		seed_ = int(saved.get("seed", 0)) if saved is Dictionary else 0
		if seed_ == 0:
			seed_ = randi() % 1000000 + 1

		var WorldC = G.load_class(G.PATH_WORLD, "World")
		if WorldC != null:
			world = WorldC.new(seed_)
			real.world = true
		else:
			world = G.StandIns.World.new(seed_)  # STAND-IN until WORLD lands
		add_child(world.root)

		var HeroC = G.load_class(G.PATH_HERO, "Hero")
		if HeroC != null:
			hero = HeroC.new(world, ev)
			real.hero = true
		else:
			hero = G.StandIns.Hero.new(world, ev)  # STAND-IN until HERO lands
		add_child(hero.root)
		var m = hero.get("mount")
		if m != null and m.get("root") is Node3D and m.root.get_parent() == null:
			add_child(m.root)

		var CamC = G.load_class(G.PATH_CAM, "Cam") if real.hero else null
		if CamC != null:
			cam = CamC.new(camera, world)
			real.cam = true
		else:
			cam = G.StandIns.Cam.new(camera, world)  # STAND-IN until HERO lands

		var CombatC = G.load_class(G.PATH_COMBAT, "Combat") if real.hero else null
		if CombatC != null:
			combat = CombatC.new(world, hero, cam, ev)
			real.combat = true
		else:
			combat = G.StandIns.Combat.new(world, hero, cam, ev)  # STAND-IN until COMBAT lands
		if combat.get("root") is Node3D:
			add_child(combat.root)

		# What the player manages.
		pack = G.InvM.Store.new("pack", G.PACK_SLOTS, "Pack")
		bags = G.InvM.Store.new("bags", G.BAG_SLOTS[1], "Saddlebags")
		base = G.BuildM.Base.new(world)
		gatherer = G.GatherM.Gatherer.new(world, give, toast)
		crafter = G.CraftM.Crafter.new()
		needs = G.NeedsM.Needs.new()
		needs.toast = toast
		if "on_node_regrow" in world:
			world.on_node_regrow = gatherer.on_regrow

		osric = G.HomeNpcM.HomeNpc.new(self)
		add_child(osric.root)

		_torch = OmniLight3D.new()
		_torch.name = "TorchLight"
		_torch.light_color = Color(1.0, 0.7, 0.4)
		_torch.omni_range = 11.0
		_torch.shadow_enabled = false
		_torch.visible = false
		add_child(_torch)

		# The interface.
		hud = G.HudM.Hud.new()
		add_child(hud)
		hud.show_(false)
		dialogue = G.DialogueM.Dialogue.new()
		dialogue.view = hud.view
		screens = G.ScreensM.Screens.new(self)
		add_child(screens)
		menus = G.SMenusM.SurvivalMenus.new({
			"continue_game": _continue_game,
			"new_game": _new_game,
			"resume": _resume,
			"respawn": func() -> void: _respawn(false),
			"to_title": _to_title,
			"save_now": save_now,
			"create": _open_creator,
			"edit_look": _edit_look,
		})
		add_child(menus)
		creator = G.CreatorM.Creator.new()
		add_child(creator)

		looks = G.Looks.defaults()
		if saved is Dictionary and not saved.is_empty():
			_apply_save(saved)
		else:
			_fresh_start()
		_wear_looks()
		Audio.start_ambience()
		Audio.set_mood("calm")

	func _home() -> Vector3:
		var h: Dictionary = world.home
		return Vector3(float(h.x), 0.0, float(h.z))

	## Everything back to the first morning (the world stays: the same land, regrown).
	func _fresh_start() -> void:
		var h := _home()
		pack.clear()
		bags.clear()
		bags.resize(G.BAG_SLOTS[1])
		equip = {}
		equip_version += 1
		upgrades = {"bags": 1, "shoes": 0, "barding": 0}
		base.clear()
		gatherer.clear()
		crafter.queue = []
		crafter.version += 1
		needs.reset()
		made = {}
		respawn_id = -1
		selected = 0
		sheathed = false
		stats = {"deaths": 0, "raids": 0, "days": 1}
		_raid = {"key": -1, "tonight": false, "warned": false, "started": false, "seen": false, "done": false, "t": 0.0}
		osric.errand = ""
		osric.done = []
		osric.place(h.x + 3.0, h.z + 2.5, PI)
		for e in G.Items.START_KIT:
			pack.add(str(e[0]), int(e[1]))
		_place_hero(h.x, h.z + 4.0, PI)
		_place_horse(h.x - 3.5, h.z + 5.0, PI * 0.8)
		_full_vitals()
		world.set_time(8.0)
		world.day = 1
		_last_day = 1
		_held_key = "~"
		_refresh_held()

	func _full_vitals() -> void:
		var v: Dictionary = hero.vitals
		v.health = float(v.get("health_max", 100.0))
		v.stamina = float(v.get("stamina_max", 100.0))
		var m = hero.get("mount")
		if m != null and m.get("vitals") is Dictionary:
			m.vitals.health = float(m.vitals.get("health_max", 100.0))
			m.vitals.stamina = float(m.vitals.get("stamina_max", 100.0))

	func _place_hero(x: float, z: float, yaw: float) -> void:
		if hero.mounted and hero.has_method("dismount"):
			hero.dismount()
		if hero.has_method("place"):
			hero.place(x, z, yaw)
		else:
			hero.x = x
			hero.z = z
			hero.yaw = yaw
			hero.y = world.height(x, z)
		if cam.get("yaw") != null:
			cam.yaw = yaw

	func _place_horse(x: float, z: float, yaw: float) -> void:
		var m = hero.get("mount")
		if m == null:
			return
		if m.has_method("place"):
			m.place(x, z, yaw)
		else:
			m.x = x
			m.z = z
			m.yaw = yaw
			m.y = world.height(x, z)
		if m.get("target") != null:
			m.target = null

	# ================================================================== modes

	func _boot_title() -> void:
		mode = "title"
		_title_t = 0.0
		Controls.gameplay = false
		hud.show_(false)
		menus.show_title()

	func _continue_game() -> void:
		if not _started:
			# The save could not be read when the game started: begin a new life instead.
			menus.show_naming()
			return
		_enter_play()

	func _new_game() -> void:
		squire_name = menus.chosen_name
		_fresh_start()
		_started = true
		hud.set_squire(squire_name)
		_enter_play()
		osric.errand = "fire_story"
		get_tree().create_timer(1.2).timeout.connect(func():
			if mode == "play":
				dialogue_say("intro", 2))
		save_now()

	## The creator in place of the old naming screen: Begin starts the new life.
	func _open_creator() -> void:
		menus.close()
		creator.open(G.Looks.defaults() if not _started else looks, menus.chosen_name, false,
			func(l: Dictionary, n: String) -> void:
				looks = l
				menus.chosen_name = n
				_wear_looks()
				_new_game(),
			func() -> void: menus.show_title())

	## From the pause menu: a new face, same life.
	func _edit_look() -> void:
		menus.close()
		creator.open(looks, squire_name, true,
			func(l: Dictionary, n: String) -> void:
				looks = l
				squire_name = n
				menus.chosen_name = n
				hud.set_squire(n)
				_wear_looks()
				save_now()
				_pause(),
			func() -> void: _pause())

	## Put `looks` on the squire in the world (does nothing to an old-style body).
	func _wear_looks() -> void:
		var b = hero.get("body")
		if b != null:
			G.Looks.apply(b, looks)

	func _enter_play() -> void:
		mode = "play"
		menus.close()
		get_tree().paused = false
		Audio.set_paused(false)
		hud.show_(true)
		hud.set_squire(squire_name)
		Controls.gameplay = true
		if cam.get("yaw") != null:
			cam.yaw = hero.yaw
		var r := _region()
		_region_id = str(r.get("id", ""))
		hud.banner("Day %d" % int(world.day), str(r.get("name", "")))
		_autosave_t = 0.0
		Audio.set_mood("calm")

	func _to_title() -> void:
		if mode == "dead":
			_respawn(true)
		end_build()
		screens.close()
		save_now()
		get_tree().paused = false
		Audio.set_paused(false)
		dialogue.clear()
		_boot_title()

	func _pause() -> void:
		if mode != "play" or menus.is_open() or creator.is_open():
			return
		end_build()
		screens.close()
		menus.pause_info = {
			"day": int(world.day), "clock": _clock_text(), "where": str(_region().get("name", "")),
			"next": _strip_bb(_goal_text()), "errand": osric.errand_text(),
		}
		menus.show_pause()
		Controls.gameplay = false
		get_tree().paused = true
		Audio.set_paused(false)

	func _resume() -> void:
		menus.close()
		get_tree().paused = false
		if mode == "play":
			Controls.gameplay = not screens.is_open()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT and mode == "play" and not Settings.ephemeral:
			_pause()
		elif what == NOTIFICATION_WM_CLOSE_REQUEST:
			save_now()

	# ================================================================== every frame

	func _process(dt: float) -> void:
		dt = minf(dt, 0.1)
		match mode:
			"title":
				_title_frame(dt)
			"play", "dead", "sleep":
				_play_frame(dt)

	func _title_frame(dt: float) -> void:
		_title_t += dt
		var h := _home()
		var keep: float = world.time_of_day
		world.update(dt, h, camera)
		world.set_time(keep)  # the clock waits on the title
		var a := _title_t * 0.035 + 0.6
		var at := h + Vector3(sin(a) * 26.0, 0.0, cos(a) * 26.0)
		at.y = world.height(at.x, at.z) + 9.0
		camera.position = at
		camera.look_at(h + Vector3(0, world.height(h.x, h.z) + 1.5, 0))
		hero.update(dt, 0.0)
		osric.update(dt)
		base_glow(dt)

	func _play_frame(dt: float) -> void:
		var playing: bool = mode == "play" and not screens.is_open() and not menus.is_open()
		Controls.gameplay = playing
		if mode == "play" and Controls.pressed("pause"):
			if _building != "":
				end_build()
			elif not screens.is_open() and _closed_frame != Engine.get_process_frames():
				_pause()
				return
		if playing:
			_play_input(dt)

		cam.input(playing)
		# Hit-stop holds the squire as well as what they hit (the camera keeps running, so the
		# shake plays over the frozen moment).
		var stop: float = combat.time_scale()
		hero.update(dt * stop, float(cam.get("yaw")) if cam.get("yaw") != null else 0.0)
		combat.update(dt)
		cam.update(dt, hero, playing)
		var mnt = hero.get("mount")
		if mnt != null and not hero.mounted:
			world.set("walkers", [Vector3(float(mnt.x), world.height(float(mnt.x), float(mnt.z)), float(mnt.z))])
		else:
			world.set("walkers", [])
		world.update(dt, Vector3(hero.x, hero.y, hero.z), camera)
		_watch_day()

		gatherer.update(dt)
		for rid in crafter.update(dt):
			_crafted(rid)
		_update_needs(dt)
		if _building != "":
			_build_frame()
		osric.update(dt)
		dialogue.update(dt)
		_update_raids(dt)
		_update_pending(dt)
		_update_horse_home(dt)
		_update_torch()
		base_glow(dt)

		if mode == "play":
			_target = _find_target() if playing and _building == "" and not combat.downed() else null
			_update_hold(dt, playing)
			_check_death()
			_autosave_t += dt
			if _autosave_t >= G.AUTOSAVE:
				_autosave_t = 0.0
				save_now()
		elif mode == "dead":
			_death_t += dt
			if _death_t > 2.3 and not menus.is_open():
				menus.death_info = {"cause": _death_cause, "has_bed": _respawn_bed() != null, "sack": not gatherer.sacks().is_empty()}
				menus.show_failed("")
		_update_hud(dt)

	# ================================================================== input

	func _play_input(_dt: float) -> void:
		if _building != "":
			return  # build mode reads its own keys (_build_frame)
		if combat.downed():
			return  # lying felled: the only choice is getting up (COMBAT reads that)
		for i in G.InvM.HOTBAR:
			if Controls.pressed("hot_%d" % (i + 1)):
				select_slot(i)
		if Controls.pressed("hot_next"):
			select_slot((selected + 1) % G.InvM.HOTBAR)
		if Controls.pressed("hot_prev"):
			select_slot((selected + G.InvM.HOTBAR - 1) % G.InvM.HOTBAR)
		if Controls.pressed("sheathe"):
			sheathed = not sheathed
			_held_key = "~"
			_refresh_held()
			Audio.whoosh(0.4)
		if Controls.pressed("inventory"):
			_open_screen("inventory")
			return
		if Controls.pressed("craft"):
			_open_screen("craft", {"station": best_station()})
			return
		if Controls.pressed("build"):
			_open_screen("build")
			return
		if Controls.pressed("map"):
			_open_screen("map")
			return
		# Food, drink or a bandage in the hand: a left click uses it.
		if Controls.pressed("attack") and _pending_use == null and not hero.busy():
			var id := held_id()
			if id != "" and G.Items.usable(id):
				_start_use(id)

	func _open_screen(t: String, opts := {}) -> void:
		Controls.gameplay = false
		screens.open_tab(t, opts)

	## Screens calls this when it closes itself.
	func on_screens_closed() -> void:
		_closed_frame = Engine.get_process_frames()
		if mode == "play" and not menus.is_open():
			Controls.gameplay = true
		_held_key = "~"
		_refresh_held()

	func select_slot(i: int) -> void:
		if i == selected and not sheathed:
			return
		selected = clampi(i, 0, G.InvM.HOTBAR - 1)
		sheathed = false
		Audio.ui_tick()
		_refresh_held()

	## The item in the hand ("" for none).
	func held_id() -> String:
		if sheathed:
			return ""
		var s = pack.get_slot(selected)
		return "" if s == null else str(s.id)

	func held() -> Dictionary:
		var info := G.Items.held_info(held_id())
		if _building != "" or screens.is_open() or mode != "play":
			info["usable"] = true
		return info

	## Tells the hero what to hold when the hand or the worn shield changes.
	func _refresh_held() -> void:
		var id := held_id()
		var off: String = equip.get("off", "")
		var key := id + "|" + off
		if key == _held_key:
			return
		_held_key = key
		if hero.has_method("equip"):
			hero.equip(G.Items.visual_of(id))
			if off != "":
				hero.equip("shield")
		_apply_armor()

	func armor_total() -> float:
		var a := 0.0
		for slot in equip:
			a += float(G.Items.get_item(str(equip[slot])).get("armor", 0.0))
		return minf(a, 0.75)

	func _apply_armor() -> void:
		hero.vitals["armor"] = armor_total()

	# ================================================================== E: what is in reach

	## The thing E would act on now, or null:
	## {kind: pickup|osric|structure|horse|node|water, text, sub, hold (text or ""), ...}
	func _find_target():
		var at := Vector3(hero.x, hero.y, hero.z)
		var fwd := Vector3(sin(hero.yaw), 0, cos(hero.yaw))
		var mounted: bool = hero.mounted
		# Things on the ground.
		var p = gatherer.nearest_pickup(at + fwd * 0.6, 2.6 if mounted else 2.0)
		if p != null:
			var t := "Pick up your pack" if p.sack != null else "Pick up %s" % G.Items.label(p.id, p.n)
			return {"kind": "pickup", "p": p, "text": t, "sub": ""}
		# Sir Osric.
		var o = osric.prompt()
		if o != null:
			return {"kind": "osric", "text": o.text, "sub": o.sub}
		# Buildings.
		var s = base.nearest(hero.x + fwd.x * 0.8, hero.z + fwd.z * 0.8, 3.0 if mounted else G.REACH)
		if s != null:
			var st := _structure_target(s)
			if not st.is_empty():
				return st
		if mounted:
			return null
		# Pudding.
		var m = hero.get("mount")
		if m != null and Vector2(m.x - hero.x, m.z - hero.z).length() < 3.2:
			var food := _horse_food_in_reach()
			if food != "":
				return {"kind": "horse", "feed": food, "text": "Feed Pudding: %s" % G.Items.name_of(food), "sub": "Saddlebags: open your pack (%s)" % Controls.label("inventory")}
			return {"kind": "horse", "feed": "", "text": "Open the saddlebags", "sub": "%s to ride" % Controls.label("mount")}
		# Plants and loose stones.
		var best = null
		var best_d := G.REACH + 0.4
		for n in world.nodes_near(at.x + fwd.x * 0.9, at.z + fwd.z * 0.9, 3.0):
			var kind := str(n.kind)
			if not G.GatherM.hand_ok(kind) or gatherer.state_of(n.id) != "full":
				continue
			var d := Vector2(float(n.x) - at.x, float(n.z) - at.z).length() - float(n.get("r", 0.4))
			if d < best_d:
				best_d = d
				best = n
		if best != null:
			var verb: String = G.GatherM.HAND_VERB.get(str(best.kind), "Gather")
			var sub := ""
			if str(best.kind).begins_with("rock_"):
				sub = "A pick gets far more"
			return {"kind": "node", "id": best.id, "text": verb, "sub": sub}
		# Water.
		if _water_near():
			var sub2 := "Fills your waterskins too" if pack.count("waterskin_empty") > 0 else ""
			return {"kind": "water", "text": "Drink", "sub": sub2}
		return null

	func _structure_target(s: Dictionary) -> Dictionary:
		var kind: String = s.kind
		var b := G.BuildM.info(kind)
		var t := {"kind": "structure", "s": s, "text": "", "sub": "", "hold": ""}
		match kind:
			"chest":
				t.text = "Open the chest"
			"bedroll", "bed":
				t.text = "Sleep" if _sleepy() else "Rest here"
				t.sub = "Sleep through the night; you will wake here" if _sleepy() else "Set this as where you wake (sleep after dusk)"
			"gate", "stone_gate":
				t.text = "Shut the gate" if s.open else "Open the gate"
			"well":
				t.text = "Drink from the well"
				if pack.count("waterskin_empty") > 0:
					t.sub = "Fills your waterskins too"
			"stable":
				t.text = "Stable Pudding"
				t.sub = "Pudding rests and eats here"
			_:
				if b.has("station"):
					t.text = "Craft at the %s" % G.BuildM.name_of(kind).to_lower()
				else:
					t.text = G.BuildM.name_of(kind)
		# Holding E: repair first, then the next upgrade.
		var rc: Dictionary = base.repair_cost(s)
		if not rc.is_empty():
			t.hold = "repair"
			t.sub = "Hold %s: repair (%s)" % [Controls.label("interact"), G.InvM.cost_text(rc)]
		else:
			var up := G.BuildM.next_up(kind, int(s.level))
			if not up.is_empty():
				var miss: String = base.needs_text(up.needs)
				var what := G.BuildM.name_of(up.to) if up.to != kind else "level %d" % int(up.level)
				t.hold = "upgrade" if miss == "" else ""
				if miss == "":
					t.sub = "Hold %s: upgrade to %s (%s)" % [Controls.label("interact"), what, G.InvM.cost_text(up.cost)]
				elif t.sub == "":
					t.sub = "Upgrade to %s needs a %s first" % [what, miss.to_lower()]
		if t.text == "" and t.hold == "":
			return {}
		if t.text == "":
			t.text = G.BuildM.name_of(kind)
		return t

	func _horse_food_in_reach() -> String:
		var id := held_id()
		if id != "" and G.Items.get_item(id).has("horse"):
			return id
		for f in ["oat_mash", "hay"]:
			if pack.count(f) > 0:
				return f
		return ""

	func _water_near() -> bool:
		var fwd := Vector2(sin(hero.yaw), cos(hero.yaw))
		for k in [0.0, 1.2, 2.2]:
			var x: float = hero.x + fwd.x * k
			var z: float = hero.z + fwd.y * k
			if world.water_depth(x, z) > 0.05:
				return true
		return false

	## Tap E: the main use. Hold E (on a building): repair or upgrade.
	func _update_hold(dt: float, playing: bool) -> void:
		if not playing or _target == null:
			_hold_t = 0.0
			_hold_armed = false
			return
		var has_hold: bool = str(_target.get("hold", "")) != ""
		if Controls.pressed("interact"):
			if has_hold:
				_hold_armed = true
				_hold_t = 0.0
			else:
				_use_target(_target)
				return
		if _hold_armed:
			if Controls.down("interact"):
				_hold_t += dt
				if _hold_t >= G.HOLD:
					_hold_armed = false
					_hold_t = 0.0
					_hold_target(_target)
			else:
				if _hold_t < 0.35:
					_use_target(_target)
				_hold_armed = false
				_hold_t = 0.0

	func _use_target(t: Dictionary) -> void:
		match str(t.kind):
			"pickup":
				_take_pickup(t.p)
			"osric":
				osric.interact()
			"horse":
				if str(t.get("feed", "")) != "":
					_feed_horse(str(t.feed))
				else:
					_open_screen("inventory")
			"node":
				if _pending_gather == null:
					_pending_gather = [t.id, 0.0]
					var d: float = hero.play_action("gather") if hero.has_method("play_action") else 0.0
					if d <= 0.0:
						_finish_gather()
			"water":
				_drink_water()
			"structure":
				_use_structure(t.s)

	func _use_structure(s: Dictionary) -> void:
		var kind: String = s.kind
		var b := G.BuildM.info(kind)
		match kind:
			"chest":
				_open_screen("inventory", {"chest": s})
			"bedroll", "bed":
				_try_sleep(s)
			"gate", "stone_gate":
				var open: bool = base.toggle_gate(s)
				Audio.creak()
				toast("Gate open." if open else "Gate shut.", "info")
			"well":
				_drink_water()
			"stable":
				var m = hero.get("mount")
				if m != null:
					if hero.mounted:
						hero.dismount()
					_place_horse(float(s.x) - sin(float(s.yaw)) * 0.5, float(s.z) - cos(float(s.yaw)) * 0.5, float(s.yaw))
					Audio.snort()
					toast("Pudding is in the stable.", "info")
			_:
				if b.has("station"):
					_open_screen("craft", {"station": str(b.station)})

	func _hold_target(t: Dictionary) -> void:
		var s: Dictionary = t.s
		var stores = stores_for("build")
		if t.hold == "repair":
			var cost: Dictionary = base.repair_cost(s)
			if not stores.pay(cost):
				toast("Not enough to mend it: %s" % G.InvM.cost_text(stores.missing(cost)), "bad")
				Audio.ui_back()
				return
			base.repair(s)
			Audio.thud(0.8)
			hud.pop("Repaired: %s" % G.BuildM.name_of(s.kind), "good")
			osric.on_repaired()
			_play("build")
		elif t.hold == "upgrade":
			var up := G.BuildM.next_up(s.kind, int(s.level))
			if up.is_empty():
				return
			if not stores.pay(up.cost):
				toast("To upgrade: %s more" % G.InvM.cost_text(stores.missing(up.cost)), "bad")
				Audio.ui_back()
				return
			base.upgrade(s)
			Audio.thud(1.0)
			Audio.glory_up()
			hud.pop("%s%s" % [G.BuildM.name_of(s.kind), "" if int(s.level) <= 1 else " (level %d)" % int(s.level)], "good")
			osric.on_upgraded(s)
			_play("build")
			save_now()

	func _play(action: String) -> float:
		if hero.has_method("play_action") and not hero.busy():
			return hero.play_action(action)
		return 0.0

	# ================================================================== gathering and items

	## Gives items to the squire: the pack, then the saddlebags if they are in reach,
	## then the ground. Returns how many reached the pack or bags.
	func give(id: String, n: int, at: Vector3) -> int:
		if n <= 0:
			return 0
		var left: int = pack.add(id, n)
		var b = bags_reachable()
		if left > 0 and b != null:
			left = b.add(id, left)
		var got := n - left
		if left > 0:
			gatherer.drop(id, left, at)
			toast("No room: %s left on the ground." % G.Items.label(id, left), "bad")
		if got > 0:
			hud.pop("+%d %s" % [got, G.Items.name_of(id)], "good")
			if not _at_home():
				_haul[id] = int(_haul.get(id, 0)) + got
		if id == held_id() or pack.get_slot(selected) != null:
			_refresh_held()
		return got

	func _on_node_hit(node_id, tool_kind: String, power: int) -> void:
		var n: Dictionary = world.node(node_id)
		var got: Dictionary = gatherer.hit(node_id, tool_kind, power)
		var kind := str(n.get("kind", ""))
		if kind.begins_with("tree"):
			Audio.thud(0.7)
			if gatherer.state_of(node_id) == "felled":
				Audio.crack()
				Audio.creak()
		elif kind.begins_with("rock") or kind == "clay":
			Audio.clank(0.6)
		else:
			Audio.rustle()
		if not got.is_empty() and cam.has_method("shake"):
			cam.shake(0.08)

	func _finish_gather() -> void:
		if _pending_gather == null:
			return
		var id = _pending_gather[0]
		_pending_gather = null
		var n: Dictionary = world.node(id)
		var got: Dictionary = gatherer.by_hand(id)
		if not got.is_empty():
			var kind := str(n.get("kind", ""))
			if kind.begins_with("rock"):
				Audio.clank(0.4)
			else:
				Audio.rustle()

	func _take_pickup(p) -> void:
		if p.sack != null:
			var rest: Array = []
			for e in p.sack:
				var left: int = pack.add(str(e[0]), int(e[1]))
				var b = bags_reachable()
				if left > 0 and b != null:
					left = b.add(str(e[0]), left)
				if left > 0:
					rest.append([e[0], left])
			if rest.is_empty():
				gatherer.remove_pickup(p)
				toast("You have your pack back.", "good")
			else:
				p.sack = rest
				toast("Some of it does not fit. The rest is still in the sack.", "info")
			Audio.jingle(0.6)
		else:
			var left2: int = pack.add(p.id, p.n)
			var b2 = bags_reachable()
			if left2 > 0 and b2 != null:
				left2 = b2.add(p.id, left2)
			var got := int(p.n) - left2
			if got > 0:
				hud.pop("+%d %s" % [got, G.Items.name_of(p.id)], "good")
				if not _at_home():
					_haul[p.id] = int(_haul.get(p.id, 0)) + got
			if left2 <= 0:
				gatherer.remove_pickup(p)
			else:
				p.n = left2
				toast("Your pack is full.", "bad")
			Audio.plop(0.7)
		_play("pick_up")
		_refresh_held()

	func _on_loot(kind: String, pos: Vector3) -> void:
		var list: Array = G.Items.LOOT.get(kind, [])
		for e in list:
			if randf() <= float(e[3]):
				gatherer.drop(str(e[0]), randi_range(int(e[1]), int(e[2])), pos)

	# ---- using things

	func _start_use(id: String) -> void:
		_pending_use = {"id": id, "i": selected, "t": 0.0}
		var it := G.Items.get_item(id)
		var f: Dictionary = it.get("food", {})
		var drink := float(f.get("thirst", 0.0)) > float(f.get("hunger", 0.0))
		var d := _play("drink" if drink else "eat")
		if d <= 0.0:
			_finish_use()

	func _finish_use() -> void:
		if _pending_use == null:
			return
		var u: Dictionary = _pending_use
		_pending_use = null
		var s = pack.get_slot(int(u.i))
		if s == null or str(s.id) != str(u.id):
			return
		_consume(pack, int(u.i))

	## Eats, drinks or applies one of the stack in slot i of container c.
	func _consume(c, i: int) -> void:
		var s = c.get_slot(i)
		if s == null:
			return
		var id := str(s.id)
		var it := G.Items.get_item(id)
		var line: String = needs.eat(id, hero)
		if line == "":
			return
		c.take_from(i, 1)
		if it.has("becomes"):
			var b := str(it.becomes)
			if c.get_slot(i) == null:
				c.set_slot(i, {"id": b, "n": 1})
			else:
				give(b, 1, Vector3(hero.x, hero.y + 1.0, hero.z))
		var f: Dictionary = it.get("food", {})
		if float(f.get("thirst", 0.0)) > float(f.get("hunger", 0.0)):
			Audio.slurp()
		else:
			Audio.munch()
		hud.pop(line, "good")
		_refresh_held()

	func _feed_horse(id: String) -> void:
		var i := -1
		for j in pack.size():
			var s = pack.get_slot(j)
			if s != null and str(s.id) == id:
				i = j
				break
		if i < 0:
			return
		var line: String = needs.feed_horse(id, hero)
		if line == "":
			return
		pack.take_from(i, 1)
		Audio.munch()
		Audio.snort()
		hud.pop(line, "good")
		_refresh_held()

	func _drink_water() -> void:
		needs.drink(35.0)
		var filled := 0
		for j in pack.size():
			var s = pack.get_slot(j)
			if s != null and str(s.id) == "waterskin_empty":
				filled += int(s.n)
				pack.set_slot(j, {"id": "waterskin_full", "n": int(s.n)})
		Audio.slurp()
		Audio.splash(0.3)
		_play("drink")
		hud.pop("+35 water" + (" · waterskin filled" if filled > 0 else ""), "good")

	# ================================================================== for the screens

	func bags_reachable():
		var m = hero.get("mount")
		if m == null or _horse_home_t > 0.0:
			return null
		if hero.mounted or Vector2(m.x - hero.x, m.z - hero.z).length() <= G.BAGS_REACH:
			return bags
		return null

	func carry_easy() -> float:
		return G.NeedsM.CARRY_EASY

	func pack_weight01() -> float:
		return pack.weight() / G.NeedsM.CARRY_EASY

	func unequip(slot: String) -> void:
		var id: String = equip.get(slot, "")
		if id == "":
			return
		var left: int = pack.add(id, 1)
		if left > 0:
			var b = bags_reachable()
			if b != null:
				left = b.add(id, 1)
		if left > 0:
			toast("No room in your pack to take that off.", "bad")
			return
		equip.erase(slot)
		equip_version += 1
		Audio.clank(0.3)
		_held_key = "~"
		_refresh_held()

	## Right-click (or the pad's use button) on a slot: wear it, eat it, feed it to
	## Pudding, or put a tool on the hotbar.
	func inv_use(c, i: int) -> void:
		var s = c.get_slot(i)
		if s == null:
			return
		var id := str(s.id)
		var it := G.Items.get_item(id)
		if it.kind == "armour":
			var slot := str(it.get("slot", "body"))
			var old: String = equip.get(slot, "")
			c.take_from(i, 1)
			equip[slot] = id
			equip_version += 1
			if old != "":
				if c.get_slot(i) == null:
					c.set_slot(i, {"id": old, "n": 1})
				else:
					give(old, 1, Vector3(hero.x, hero.y + 1.0, hero.z))
			Audio.clank(0.5)
			_held_key = "~"
			_refresh_held()
			return
		if G.Items.usable(id):
			_consume(c, i)
			return
		if it.has("horse"):
			var m = hero.get("mount")
			if m != null and (hero.mounted or Vector2(m.x - hero.x, m.z - hero.z).length() < 4.0):
				var line: String = needs.feed_horse(id, hero)
				if line != "":
					c.take_from(i, 1)
					Audio.munch()
					hud.pop(line, "good")
			else:
				toast("Pudding is too far away to feed.", "info")
			return
		if it.kind in ["tool", "weapon"]:
			if c == pack and i < G.InvM.HOTBAR:
				select_slot(i)
				return
			for j in G.InvM.HOTBAR:
				if pack.get_slot(j) == null:
					G.InvM.move(c, i, pack, j)
					select_slot(j)
					return
			G.InvM.move(c, i, pack, selected)
			_held_key = "~"
			_refresh_held()

	func inv_drop(c, i: int) -> void:
		var s = c.get_slot(i)
		if s == null:
			return
		var id := str(s.id)
		var n: int = c.take_from(i, int(s.n))
		var fwd := Vector3(sin(hero.yaw), 0, cos(hero.yaw))
		gatherer.drop(id, n, Vector3(hero.x, hero.y, hero.z) + fwd * 1.0)
		Audio.plop(0.6)
		_refresh_held()

	func on_inventory_moved() -> void:
		_held_key = "~"
		_refresh_held()

	## Where costs are paid from: the pack, the saddlebags (in reach) and, at home, the
	## chests. In that order.
	func stores_for(_station: String):
		var list: Array = [pack]
		var b = bags_reachable()
		if b != null:
			list.append(b)
		if _at_home():
			for s in base.list:
				if s.has("store"):
					list.append(s.store)
		return G.InvM.Stores.new(list)

	## Pays a cost from the stores (Sir Osric's errands).
	func take_for_errand(cost: Dictionary) -> bool:
		return stores_for("build").pay(cost)

	func station_near(station: String) -> bool:
		if station == "hand":
			return true
		for s in base.list:
			if str(G.BuildM.info(s.kind).get("station", "")) == station and base._dist_to(s, hero.x, hero.z) <= 4.0:
				return true
		return false

	func best_station() -> String:
		var best := "hand"
		var best_d := 4.0
		for s in base.list:
			var st := str(G.BuildM.info(s.kind).get("station", ""))
			if st == "":
				continue
			var d: float = base._dist_to(s, hero.x, hero.z)
			if d < best_d:
				best_d = d
				best = st
		return best

	func upgrade_level(apply: String) -> int:
		return int(upgrades.get(apply, 0))

	func craft(rid: String, n: int, station: String) -> void:
		var r := G.CraftM.recipe(rid)
		if r.is_empty():
			return
		if not station_near(str(r.station)):
			toast("That is made at the %s." % G.CraftM.STATION_NAMES.get(r.station, r.station).to_lower(), "info")
			Audio.ui_back()
			return
		if r.has("apply"):
			n = 1
			if upgrade_level(r.apply) >= int(r.level):
				toast("Pudding already has that.", "info")
				return
			for q in crafter.queue:
				if q.id == rid:
					toast("Already being made.", "info")
					return
		var made_n := 0
		var why := ""
		for k in n:
			why = crafter.enqueue(rid, stores_for(str(r.station)))
			if why != "":
				break
			made_n += 1
		if made_n == 0:
			toast(why, "bad")
			Audio.ui_back()
		else:
			Audio.ui_click()
			_refresh_held()

	func craft_cancel(i: int) -> void:
		var cost: Dictionary = crafter.cancel(i)
		var at := Vector3(hero.x, hero.y + 1.0, hero.z)
		for id in cost:
			var left: int = pack.add(id, int(cost[id]))
			if left > 0:
				var b = bags_reachable()
				if b != null:
					left = b.add(id, left)
			if left > 0:
				gatherer.drop(id, left, at)
		Audio.ui_back()

	func _crafted(rid: String) -> void:
		var r := G.CraftM.recipe(rid)
		made[rid] = true
		if r.has("apply"):
			upgrades[r.apply] = maxi(int(upgrades.get(r.apply, 0)), int(r.level))
			_apply_upgrades()
			toast("%s: done. Pudding looks smug." % str(r.name), "good")
			Audio.fanfare()
			return
		var got := give(str(r.out), int(r.n), Vector3(hero.x, hero.y + 1.0, hero.z))
		if got > 0:
			Audio.jingle(0.5)

	func _apply_upgrades() -> void:
		var n: int = G.BAG_SLOTS.get(int(upgrades.bags), 16)
		if bags.size() != n:
			for e in bags.resize(n):
				gatherer.drop(str(e[0]), int(e[1]), Vector3(hero.x, hero.y, hero.z))
		var m = hero.get("mount")
		if m != null and "bags_capacity" in m:
			m.bags_capacity = n
		if m != null and m.get("vitals") is Dictionary:
			m.vitals["armor"] = 0.33 if int(upgrades.barding) > 0 else 0.0

	func begin_build(kind: String) -> void:
		var b := G.BuildM.info(kind)
		var miss: String = base.needs_text(b.get("needs", []))
		if miss != "":
			toast("Build a %s first." % miss.to_lower(), "info")
			return
		end_build()
		_building = kind
		base.ghost_begin(kind)
		Controls.gameplay = true
		hud.crosshair(true)

	func end_build() -> void:
		if _building == "":
			return
		_building = ""
		base.ghost_end()
		hud.build_hint(null)
		hud.crosshair(false)

	## Where the squire is aiming: the ground under the middle of the view, no further
	## than 9 m (and no nearer than 1.5 m), or straight ahead.
	func _aim_point() -> Vector2:
		var from := camera.global_position
		var dir := -camera.global_transform.basis.z
		var hit = null
		var t := 0.0
		while t < 30.0:
			var p := from + dir * t
			if p.y <= world.height(p.x, p.z):
				hit = Vector2(p.x, p.z)
				break
			t += 0.35
		var h := Vector2(hero.x, hero.z)
		if hit == null:
			hit = h + Vector2(sin(hero.yaw), cos(hero.yaw)) * 4.0
		var off: Vector2 = hit - h
		var r := float(G.BuildM.info(_building).get("r", 1.0)) + 1.2
		if off.length() > 9.0:
			off = off.normalized() * 9.0
		elif off.length() < r:
			var fwd := Vector2(sin(hero.yaw), cos(hero.yaw))
			off = (off.normalized() if off.length() > 0.1 else fwd) * r
		return h + off

	func _build_frame() -> void:
		var b := G.BuildM.info(_building)
		if mode != "play" or screens.is_open() or menus.is_open():
			return
		var stores = stores_for("build")
		var afford: bool = stores.has_all(b.cost)
		var miss: String = base.needs_text(b.get("needs", []))
		var aim := _aim_point()
		base.ghost_update(aim.x, aim.y, afford, ("Needs a %s first" % miss.to_lower()) if miss != "" else "")
		var k := func(a: String) -> String: return "[kbd]%s[/kbd]" % Kit.escape_bb(Controls.label(a))
		var have: Array[String] = []
		for id in b.cost:
			have.append("%s %d/%d" % [G.Items.name_of(id), mini(stores.count(id), int(b.cost[id])), int(b.cost[id])])
		var text := "[b]%s[/b]   %s\n%s build   %s %s turn   %s cancel" % [Kit.escape_bb(str(b.name)), Kit.escape_bb(", ".join(have)),
			k.call("attack"), k.call("whinny"), k.call("interact"), k.call("block")]
		hud.build_hint(text, base.ghost_why)
		if Controls.pressed("interact"):
			base.ghost_rotate(1)
			Audio.ui_tick()
		if Controls.pressed("whinny"):
			base.ghost_rotate(-1)
			Audio.ui_tick()
		if Controls.pressed("block") or Controls.pressed("build"):
			end_build()
			Audio.ui_back()
			return
		if Controls.pressed("attack"):
			_place_building()

	func _place_building() -> void:
		var kind := _building
		var b := G.BuildM.info(kind)
		if not base.ghost_ok:
			toast(base.ghost_why, "info")
			Audio.ui_back()
			return
		if not stores_for("build").pay(b.cost):
			return
		var s: Dictionary = base.place(kind, base.ghost_x, base.ghost_z, base.ghost_yaw)
		Audio.thud(1.0)
		Audio.creak()
		_play("build")
		hud.pop("Built: %s" % G.BuildM.name_of(kind), "good")
		if kind in ["bedroll", "bed"] and _respawn_bed() == null:
			respawn_id = int(s.id)
		osric.on_built(s)
		# Walls go up in runs: stay in build mode while there is enough for another.
		if not (b.get("wall", false) and stores_for("build").has_all(b.cost)):
			end_build()
		save_now()

	## The build menu marks the building the "Next:" line asks for.
	func next_goal_kind() -> String:
		var g := _next_goal()
		return str(g.get("id", "")) if str(g.get("t", "")) == "build" else ""

	func dist_to_structure(s) -> float:
		if s == null or not (s in base.list):
			return 9999.0
		return base._dist_to(s, hero.x, hero.z)

	func map_markers() -> Array:
		var out: Array = []
		var h := _home()
		for s in base.list:
			out.append({"x": s.x, "z": s.z, "kind": "structure", "label": ""})
		out.append({"x": h.x, "z": h.z, "kind": "home", "label": "Home"})
		var cs = combat.get("camps")
		if cs is Array:
			for c in cs:
				if c is Dictionary and c.has("x"):
					out.append({"x": c.x, "z": c.z, "kind": "camp", "label": ""})
		for p in gatherer.sacks():
			out.append({"x": p.pos.x, "z": p.pos.z, "kind": "sack", "label": "Your pack"})
		var m = hero.get("mount")
		if m != null and not hero.mounted:
			out.append({"x": m.x, "z": m.z, "kind": "horse", "label": "Pudding"})
		out.append({"x": hero.x, "z": hero.z, "kind": "hero", "label": "", "yaw": hero.yaw})
		return out

	func toast(text: String, kind := "info") -> void:
		if hud != null and text != "":
			hud.toast(text, kind)

	# ================================================================== talking

	## Sir Osric (and company) say something from lines_home.gd. fill: {placeholder: text}.
	func dialogue_say(key: String, priority := 1, fill := {}) -> void:
		var pool: Array = G.LinesHome.LINES.get(key, [])
		if pool.is_empty():
			return
		var conv: Array = []
		for ex in pool:
			conv.append(_fill_lines(ex, fill))
		dialogue.say_one(conv, priority)

	func say_lines(lines: Array, priority := 1) -> void:
		dialogue.say(_fill_lines(lines, {}), priority)

	func _fill_lines(ex, fill: Dictionary) -> Array:
		var out: Array = []
		for l in (ex if ex is Array else [ex]):
			var text := str(l.text).replace("{name}", squire_name)
			for k in fill:
				text = text.replace("{%s}" % k, str(fill[k]))
			var d := {"who": str(l.who), "text": text}
			if l.who == "squire":
				d["name"] = squire_name
			out.append(d)
		return out

	func raid_active() -> bool:
		return combat.has_method("raid_active") and combat.raid_active()

	# ================================================================== needs, sleep, death

	func _at_home() -> bool:
		var h: Dictionary = world.home
		return Vector2(hero.x - float(h.x), hero.z - float(h.z)).length() < float(h.get("radius", 30.0)) + 6.0

	func _stable_here():
		var m = hero.get("mount")
		if m == null:
			return null
		for s in base.list:
			if s.kind == "stable" and Vector2(m.x - float(s.x), m.z - float(s.z)).length() < 3.6:
				return s
		return null

	func _update_needs(dt: float) -> void:
		if mode != "play":
			return
		var m = hero.get("mount")
		var running: bool = Controls.down("gallop") and float(hero.speed) > 4.0 and not hero.mounted
		var horse_moving := 0.0
		var grazing := false
		if m != null:
			horse_moving = clampf(absf(float(m.speed)) / 8.0, 0.0, 2.0) if hero.mounted else 0.0
			if not hero.mounted and absf(float(m.speed)) < 0.5:
				grazing = world.surface_at(m.x, m.z, m.y) == "grass"
		var st = _stable_here()
		needs.update(dt, hero, {
			"exertion": 1.0 if running else (0.6 if hero.busy() else 0.0),
			"pack_kg": pack.weight(),
			"grazing": grazing,
			"horse_moving": horse_moving,
			"stable_level": int(st.level) if st != null else 0,
			"home_stable": base.level_of("stable"),
			"shoes": int(upgrades.shoes),
			"barding": int(upgrades.barding),
		})

	func _sleepy() -> bool:
		var h: float = world.time_of_day
		return h >= 19.0 or h < 5.0

	func _respawn_bed():
		var s = base.by_id(respawn_id) if respawn_id > 0 else null
		if s != null and s.kind in ["bedroll", "bed"]:
			return s
		for b in base.list:
			if b.kind in ["bedroll", "bed"]:
				return b
		return null

	func _try_sleep(s: Dictionary) -> void:
		respawn_id = int(s.id)
		if raid_active() or (_raid.tonight and not _raid.done and (_raid.warned or world.time_of_day >= 17.0)):
			osric.on_no_sleep_raid()
			toast("Not with raiders on the road. You will wake here, though.", "bad")
			return
		if not _sleepy():
			toast("You will wake here now. You are not tired yet: sleep comes after dusk.", "info")
			Audio.ui_click()
			return
		_sleep(s)

	func _sleep(s: Dictionary) -> void:
		mode = "sleep"
		end_build()
		screens.close()
		Controls.gameplay = false
		dialogue.clear()
		await hud.fade(true, 0.9)
		var before: float = world.time_of_day
		var wake := 6.5
		var crossed := _crosses(before, wake, _day_turn)
		world.set_time(wake)
		if crossed:
			world.day = int(world.day) + 1
		_last_day = int(world.day)
		_last_hours = wake
		stats.days = maxi(int(stats.days), int(world.day))
		var v: Dictionary = hero.vitals
		var hp_max := float(v.get("health_max", 100.0))
		var good: bool = s.kind == "bed"
		v.health = hp_max if good else minf(hp_max, float(v.health) + hp_max * 0.4)
		v.stamina = float(v.get("stamina_max", 100.0))
		needs.hunger = maxf(5.0, needs.hunger - (10.0 if good else 14.0))
		needs.thirst = maxf(5.0, needs.thirst - (14.0 if good else 18.0))
		var m = hero.get("mount")
		if m != null and m.get("vitals") is Dictionary:
			m.vitals.stamina = float(m.vitals.get("stamina_max", 100.0))
		save_now()
		await get_tree().create_timer(0.6).timeout
		mode = "play"
		Controls.gameplay = true
		hud.fade(false, 1.2)
		hud.banner("Day %d" % int(world.day), "Morning. Sir Osric is already talking." if good else "Morning. Your back has opinions.")
		osric.on_morning()
		Audio.checkpoint()

	## Does the clock, going forward from a to b, pass the hour h?
	static func _crosses(a: float, b: float, h: float) -> bool:
		var span := fposmod(b - a, 24.0)
		var to_h := fposmod(h - a, 24.0)
		return to_h > 0.0 and to_h <= span

	## Learns when the world counts a new day (WORLD might at dawn or at midnight).
	func _watch_day() -> void:
		var d := int(world.day)
		var hrs: float = world.time_of_day
		if d != _last_day:
			if d == _last_day + 1:
				_day_turn = round(hrs)
			_last_day = d
			# A new day, a new second wind.
			if "second_wind" in combat:
				combat.second_wind = true
			stats.days = maxi(int(stats.days), d)
		_last_hours = hrs

	func _check_death() -> void:
		var v: Dictionary = hero.vitals
		# Felled in a fight with the second wind left: COMBAT is offering the chance to get up.
		if combat.downed():
			return
		if float(v.get("health", 1.0)) <= 0.0 and mode == "play":
			if hero.has_method("die"):
				hero.die()
			_on_hero_died()

	func _on_hero_died() -> void:
		if mode != "play":
			return
		mode = "dead"
		_death_t = 0.0
		stats.deaths = int(stats.deaths) + 1
		# Down they go (a death in a fight used to leave them standing there).
		if hero.has_method("die"):
			hero.die()
		if needs.hunger <= 0.0:
			_death_cause = "You starved. Sir Osric had been meaning to mention the bread."
		elif needs.thirst <= 0.0:
			_death_cause = "Thirst got you. There was a river right there."
		elif world.is_night():
			_death_cause = "The dark was full of teeth."
		else:
			_death_cause = "Something in the wild was quicker."
		end_build()
		screens.close()
		Controls.gameplay = false
		_pending_gather = null
		_pending_use = null
		# The pack stays where they fell; what is worn stays on.
		var contents: Array = []
		for i in pack.size():
			var s = pack.get_slot(i)
			if s != null:
				contents.append([s.id, s.n])
		if not contents.is_empty():
			gatherer.drop_sack(contents, Vector3(hero.x, hero.y, hero.z))
		pack.clear()
		_held_key = "~"
		_refresh_held()
		if hero.mounted and hero.has_method("dismount"):
			hero.dismount()
		Audio.fail_jingle()
		Audio.set_mood("silent")

	func _respawn(quiet: bool) -> void:
		menus.close()
		var bed = _respawn_bed()
		var h := _home()
		var at := Vector3(h.x, 0.0, h.z + 4.0)
		if bed != null:
			at = Vector3(float(bed.x) + 1.4, 0.0, float(bed.z))
		at.y = world.height(at.x, at.z)
		if hero.has_method("revive"):
			hero.revive(at)
		_place_hero(at.x, at.z, hero.yaw)
		var v: Dictionary = hero.vitals
		v.health = float(v.get("health_max", 100.0)) * 0.6
		v.stamina = float(v.get("stamina_max", 100.0))
		needs.hunger = maxf(needs.hunger, 45.0)
		needs.thirst = maxf(needs.thirst, 45.0)
		_horse_to_home()
		if "second_wind" in combat:
			combat.second_wind = true
		if quiet:
			return
		mode = "play"
		Controls.gameplay = true
		hud.fade(true, 0.0)
		hud.fade(false, 1.4)
		hud.banner("Day %d" % int(world.day), "You wake at home, empty-handed.")
		osric.on_squire_home(true)
		Audio.set_mood("calm")
		save_now()

	func _on_mount_down() -> void:
		if hero.mounted and hero.has_method("dismount"):
			hero.dismount()
		toast("Pudding has had enough and bolted for home!", "bad")
		Audio.whinny()
		_horse_home_t = 20.0

	func _update_horse_home(dt: float) -> void:
		if _horse_home_t < 0.0:
			return
		_horse_home_t -= dt
		if _horse_home_t <= 0.0:
			_horse_home_t = -1.0
			_horse_to_home()
			var m = hero.get("mount")
			if m != null and m.get("vitals") is Dictionary:
				m.vitals.health = maxf(float(m.vitals.health), float(m.vitals.get("health_max", 100.0)) * 0.35)
			toast("Pudding is home. Whistle (%s) when you need the horse." % Controls.label("whistle"), "info")

	func _horse_to_home() -> void:
		var h := _home()
		var st = null
		for s in base.list:
			if s.kind == "stable":
				st = s
				break
		if st != null:
			_place_horse(float(st.x), float(st.z), float(st.yaw))
		else:
			_place_horse(h.x - 3.5, h.z + 5.0, PI * 0.8)

	# ================================================================== raids

	## Raids are planned at noon for the night ahead (noon, so it does not matter
	## whether the world turns the day at midnight or at dawn).
	func _update_raids(dt: float) -> void:
		if mode != "play" and mode != "dead":
			return
		var hrs: float = world.time_of_day
		var key := int(world.day) * 2 + (1 if hrs >= 12.0 else 0)
		if hrs >= 12.0 and _raid.key != key:
			var day := int(world.day)
			var tonight := false
			if day >= G.RAID_FROM_DAY:
				var chance := minf(0.75, 0.35 + 0.05 * (day - G.RAID_FROM_DAY - 1))
				tonight = day == G.RAID_FROM_DAY or float(hash(seed_ * 31 + day) % 1000) / 1000.0 < chance
			_raid = {"key": key, "tonight": tonight, "warned": false, "started": false, "seen": false, "done": false, "t": 0.0, "day": day}
		if not _raid.tonight or _raid.done:
			return
		var warn_at := 17.0 if base.has_kind("watchtower") else 18.0
		var evening: bool = hrs >= warn_at or hrs < 4.0
		if not _raid.warned and evening and hrs >= 12.0:
			_raid.warned = true
			toast("Smoke on the hill road... Raiders will come tonight.", "bad")
			hud.banner("Smoke on the hill road", "Raiders tonight. Get home and get ready.")
			osric.on_raid_warn()
			Audio.set_mood("tense")
		if _raid.warned and not _raid.started and (hrs >= 21.0 or hrs < 4.0):
			_raid.started = true
			_raid.t = 0.0
			var strength: float = 1.0 + 0.15 * (int(_raid.get("day", world.day)) - G.RAID_FROM_DAY) + 0.02 * base.list.size()
			if combat.has_method("start_raid"):
				combat.start_raid(strength)
			hud.banner("Raid!", "Defend the homestead")
			osric.on_raid_start()
			Audio.set_mood("tense")
		if _raid.started:
			_raid.t += dt
			var active := raid_active()
			if active:
				_raid.seen = true
			if (_raid.seen or _raid.t > 8.0) and not active:
				_raid.done = true
				stats.raids = int(stats.raids) + 1
				if mode == "play":
					hud.banner("The raiders are gone", "The homestead stands. Mostly.")
					osric.on_raid_won()
					Audio.fanfare()
					Audio.set_mood("triumph")
					get_tree().create_timer(12.0).timeout.connect(func(): Audio.set_mood("calm"))
				save_now()
		# Not started by dawn (the squire slept through it somehow): it is off.
		if _raid.warned and not _raid.started and hrs >= 4.0 and hrs < 12.0:
			_raid.done = true

	func _on_structure_hit(id, amount: float) -> void:
		var s = base.by_id(int(id))
		if s == null:
			return
		var kind: String = s.kind
		if base.damage(s, float(amount)):
			if s.has("store"):
				var contents: Array = []
				for i in s.store.size():
					var e = s.store.get_slot(i)
					if e != null:
						contents.append([e.id, e.n])
				if not contents.is_empty():
					gatherer.drop_sack(contents, Vector3(float(s.x), world.height(float(s.x), float(s.z)), float(s.z)))
			base.remove(s)
			if int(s.id) == respawn_id:
				respawn_id = -1
			Audio.crack()
			Audio.thud(1.2)
			toast("The %s has fallen!" % G.BuildM.name_of(kind).to_lower(), "bad")
			osric.on_lost(kind)

	# ================================================================== little things each frame

	func _update_pending(dt: float) -> void:
		if _pending_gather != null:
			_pending_gather[1] = float(_pending_gather[1]) + dt
			if float(_pending_gather[1]) > 2.0:
				_finish_gather()
		if _pending_use != null:
			_pending_use.t = float(_pending_use.t) + dt
			if float(_pending_use.t) > 2.5:
				_finish_use()

	func _on_hero_event(action: String, phase: String) -> void:
		if combat != null and combat.has_method("on_hero_event"):
			combat.on_hero_event(action, phase)
		if action == "gather" and _pending_gather != null:
			_finish_gather()
		elif (action == "eat" or action == "drink") and _pending_use != null:
			_finish_use()

	func _update_torch() -> void:
		var it := G.Items.get_item(held_id()) if held_id() != "" else {}
		var on: bool = bool(it.get("light", false)) and mode != "dead"
		_torch.visible = on
		if on:
			var p: Vector3 = hero.tool_tip_world() if hero.has_method("tool_tip_world") else Vector3(hero.x, hero.y + 1.8, hero.z)
			_torch.position = p + Vector3(0, 0.3, 0)
			var night := 1.0 - float(world.light_level())
			_torch.light_energy = (0.4 + 1.6 * night) * (0.92 + 0.08 * sin(Time.get_ticks_msec() * 0.023))

	## Fires and lanterns: brighter as the light goes, and a flicker.
	func base_glow(dt: float) -> void:
		_glow_t += dt
		if _glow_t < 0.05:
			return
		_glow_t = 0.0
		var dark := clampf(1.0 - float(world.light_level()) * 1.2, 0.15, 1.0)
		var t := Time.get_ticks_msec() * 0.001
		for s in base.list:
			var n = s.get("node")
			if n == null or not is_instance_valid(n):
				continue
			var l = n.get_node_or_null("glow")
			if l != null:
				var e: float = float(l.get_meta("energy", 1.5))
				l.light_energy = e * dark * (0.85 + 0.1 * sin(t * 9.0 + float(s.id)) + 0.05 * sin(t * 23.0))

	func _region() -> Dictionary:
		if world.has_method("region_at"):
			return world.region_at(hero.x, hero.z)
		return {}

	func _clock_text() -> String:
		var h: float = world.time_of_day
		return "%d:%02d" % [int(h) % 24, int(fmod(h, 1.0) * 60.0)]

	static func _strip_bb(s: String) -> String:
		var re := RegEx.new()
		re.compile("\\[[^\\]]*\\]")
		return re.sub(s, "", true)

	# ================================================================== the "Next:" line

	func _next_goal() -> Dictionary:
		for g in G.BuildM.GOALS:
			var t: String = g[0]
			var id: String = g[1]
			match t:
				"build":
					if not base.has_kind(id):
						return {"t": t, "id": id}
				"craft":
					var r := G.CraftM.recipe(id)
					if made.has(id) or (r.get("out", "") != "" and stores_for("build").count(str(r.out)) > 0) or (r.has("apply") and upgrade_level(r.apply) >= int(r.level)):
						continue
					return {"t": t, "id": id}
				"up":
					var done := false
					for s in base.list:
						if (id == "bedroll" and s.kind == "bed") or (id == "palisade" and s.kind == "stone_wall") or (id == "stable" and s.kind == "stable" and int(s.level) >= 2):
							done = true
					if not done:
						return {"t": t, "id": id}
		return {}

	func _have_text(cost: Dictionary) -> String:
		var st = stores_for("build")
		var bits: Array[String] = []
		for id in cost:
			var have: int = mini(st.count(id), int(cost[id]))
			var s := "%s %d/%d" % [G.Items.name_of(id).to_lower(), have, int(cost[id])]
			bits.append(s if have < int(cost[id]) else "[color=#8fc46a]%s[/color]" % s)
		return ", ".join(bits)

	func _goal_text() -> String:
		var g := _next_goal()
		if g.is_empty():
			return "[b]Next:[/b] whatever you like. Sir Osric has run out of ideas, briefly."
		var id: String = g.id
		match str(g.t):
			"build":
				var b := G.BuildM.info(id)
				var miss: String = base.needs_text(b.get("needs", []))
				if miss != "":
					return "[b]Next:[/b] a %s (it needs a %s first)" % [G.BuildM.name_of(id).to_lower(), miss.to_lower()]
				return "[b]Next:[/b] build a %s  %s\n%s" % [G.BuildM.name_of(id).to_lower(), "[kbd]%s[/kbd]" % Kit.escape_bb(Controls.label("build")), _have_text(b.cost)]
			"craft":
				var r := G.CraftM.recipe(id)
				var where: String = "by hand" if r.station == "hand" else "at the " + str(G.CraftM.STATION_NAMES.get(r.station, r.station)).to_lower()
				return "[b]Next:[/b] make %s %s  ·  %s" % [G.CraftM.title(id).to_lower(), where, _have_text(r.cost)]
			"up":
				var lvl := 1
				for s in base.list:
					if s.kind == id:
						lvl = int(s.level)
				var up := G.BuildM.next_up(id, lvl)
				if up.is_empty():
					return ""
				var miss2: String = base.needs_text(up.needs)
				var to := G.BuildM.name_of(up.to) if up.to != id else "%s level %d" % [G.BuildM.name_of(id), int(up.level)]
				if miss2 != "":
					return "[b]Next:[/b] %s (needs a %s first)" % [to.to_lower(), miss2.to_lower()]
				return "[b]Next:[/b] upgrade to %s (hold [kbd]%s[/kbd] at it)  ·  %s" % [to.to_lower(), Kit.escape_bb(Controls.label("interact")), _have_text(up.cost)]
		return ""

	# ================================================================== the HUD

	func _update_hud(dt: float) -> void:
		hud.tick(dt)
		if mode == "title":
			return
		var v: Dictionary = hero.vitals
		var note := ""
		if float(v.get("carry", 0.0)) > G.NeedsM.CARRY_HEAVY:
			note = "Overloaded: barely moving"
		elif v.get("overloaded", false):
			note = "Heavy load: %d / %d kg" % [int(v.carry), int(G.NeedsM.CARRY_EASY)]
		elif needs.hunger <= 0.0:
			note = "Starving"
		elif needs.thirst <= 0.0:
			note = "Parched"
		elif needs.fed_t > 0.0:
			note = "Well fed"
		hud.set_vitals(v, note)
		var m = hero.get("mount")
		if m != null and m.get("vitals") is Dictionary:
			var hv: Dictionary = m.vitals
			var hn := ""
			var d := Vector2(m.x - hero.x, m.z - hero.z).length()
			if _horse_home_t > 0.0:
				hn = "Bolted for home"
			elif hero.mounted:
				hn = "Riding"
			elif _stable_here() != null:
				hn = "In the stable"
			elif d > 25.0:
				hn = "%d m away" % int(d)
			elif needs.horse_hunger < 20.0:
				hn = "Hungry"
			hud.set_horse({
				"health01": float(hv.get("health", 100.0)) / maxf(1.0, float(hv.get("health_max", 100.0))),
				"stamina01": float(hv.get("stamina", 100.0)) / maxf(1.0, float(hv.get("stamina_max", 100.0))),
				"hunger01": needs.horse_hunger / 100.0, "note": hn,
			})
		hud.set_hotbar(pack, -1 if sheathed else selected)
		# What E does.
		if _target != null:
			var p := {"key": Controls.label("interact"), "text": str(_target.text), "sub": str(_target.get("sub", ""))}
			if _hold_armed:
				p["progress"] = clampf(_hold_t / G.HOLD, 0.0, 1.0)
			hud.set_prompt(p)
		else:
			hud.set_prompt(null)
		# Compass: home, Pudding, the dropped pack.
		var marks: Array = []
		var h := _home()
		var dh := Vector2(h.x - hero.x, h.z - hero.z)
		if dh.length() > 12.0:
			marks.append({"yaw": atan2(dh.x, dh.y), "kind": "home", "dist": dh.length()})
		if m != null and not hero.mounted:
			var dm := Vector2(m.x - hero.x, m.z - hero.z)
			if dm.length() > 6.0:
				marks.append({"yaw": atan2(dm.x, dm.y), "kind": "horse", "dist": dm.length()})
		for p2 in gatherer.sacks():
			var ds := Vector2(p2.pos.x - hero.x, p2.pos.z - hero.z)
			marks.append({"yaw": atan2(ds.x, ds.y), "kind": "sack", "dist": ds.length()})
		var cy = cam.get("yaw")
		hud.set_compass(float(cy) if cy != null else float(hero.yaw), marks)
		hud.set_clock(int(world.day), float(world.time_of_day), bool(world.is_night()))
		# Crafting in progress.
		if crafter.queue.is_empty():
			hud.set_craft("", 0.0, 0)
		else:
			var r := G.CraftM.recipe(str(crafter.queue[0].id))
			hud.set_craft(str(r.out) if str(r.out) != "" else "leather", crafter.progress(), crafter.queue.size())
		hud.crosshair(_building != "" or (Controls.action_cam() and Controls.cursor_grabbed() and mode == "play"))
		# Slower things, four times a second.
		_slow_t += dt
		if _slow_t >= 0.25:
			_slow_t = 0.0
			_slow_hud()
		_fps_t += dt
		if _fps_t >= 0.5:
			_fps_t = 0.0
			hud.set_fps(Engine.get_frames_per_second() if Settings.values.get("show_fps", false) else null)

	func _slow_hud() -> void:
		var raid := ""
		if raid_active():
			raid = "Raid! Defend the homestead"
		elif _raid.tonight and _raid.warned and not _raid.done:
			raid = "Raiders tonight"
		hud.set_goals(_goal_text(), osric.errand_text(), raid)
		# Entering a region.
		var r := _region()
		var id := str(r.get("id", ""))
		if id != _region_id:
			if id != _region_wait:
				_region_wait = id
				_region_t = 0.0
			else:
				_region_t += 0.25
				if _region_t >= 1.5:
					_region_id = id
					var danger := float(r.get("danger", 0.0))
					var sub := "Home ground" if id == "home" else ("Quiet, mostly" if danger < 0.3 else ("Wolves about" if danger < 0.6 else "Keep your wits about you"))
					hud.banner(str(r.get("name", id.capitalize())), sub)
		else:
			_region_wait = id
		# Home again with a load: Sir Osric notices.
		var home_now := _at_home()
		if home_now and not _was_home:
			var total := 0
			for k in _haul:
				total += int(_haul[k])
			if total >= 12:
				osric.on_brought(_haul)
			_haul = {}
		_was_home = home_now
		# Sound: the wind when galloping, the river when near.
		var m = hero.get("mount")
		var sp: float = absf(float(m.speed)) if (m != null and hero.mounted) else absf(float(hero.speed))
		Audio.set_wind(clampf((sp - 4.0) / 10.0, 0.0, 1.0))
		var near := 0.0
		for k in 8:
			var a := k * TAU / 8.0
			for rr in [4.0, 12.0]:
				if world.water_depth(hero.x + sin(a) * rr, hero.z + cos(a) * rr) > 0.2:
					near = maxf(near, 1.0 if rr < 5.0 else 0.5)
		_river = lerpf(_river, near, 0.4)
		Audio.set_river(_river)
		Audio.tick_ambience(0.25)
		if raid_active():
			Audio.set_mood("tense")

	# ================================================================== saving

	func save_now() -> void:
		if not _started:
			return
		var m = hero.get("mount")
		var data := {
			"version": G.SaveM.VERSION,
			"name": squire_name,
			"looks": looks.duplicate(),
			"seed": seed_,
			"day": int(world.day),
			"time": float(world.time_of_day),
			"hero": {"x": hero.x, "z": hero.z, "yaw": hero.yaw, "health": float(hero.vitals.get("health", 100.0)),
				"stamina": float(hero.vitals.get("stamina", 100.0)), "mounted": bool(hero.mounted)},
			"horse": {} if m == null else {"x": m.x, "z": m.z, "yaw": m.yaw,
				"health": float(m.vitals.get("health", 100.0)) if m.get("vitals") is Dictionary else 100.0},
			"pack": pack.to_save(),
			"bags": bags.to_save(),
			"equip": equip.duplicate(),
			"selected": selected,
			"upgrades": upgrades.duplicate(),
			"needs": needs.to_save(),
			"base": base.to_save(),
			"gather": gatherer.to_save(),
			"crafter": crafter.to_save(),
			"osric": osric.to_save(),
			"made": made.keys(),
			"respawn": respawn_id,
			"raid": _raid.duplicate(),
			"stats": stats.duplicate(),
		}
		G.SaveM.write(data)

	func _apply_save(d: Dictionary) -> void:
		_fresh_start()
		squire_name = str(d.get("name", "Wren"))
		menus.chosen_name = squire_name
		looks = G.Looks.normalized(d.get("looks", {}))
		world.day = int(d.get("day", 1))
		world.set_time(float(d.get("time", 8.0)))
		_last_day = int(world.day)
		_last_hours = float(world.time_of_day)
		base.from_save(d.get("base", []))
		gatherer.from_save(d.get("gather", {}))
		pack.from_save(d.get("pack", []))
		var up = d.get("upgrades", {})
		if up is Dictionary:
			for k in up:
				upgrades[k] = int(up[k])
		_apply_upgrades()
		bags.from_save(d.get("bags", []))
		equip = {}
		var eq = d.get("equip", {})
		if eq is Dictionary:
			for k in eq:
				if G.Items.exists(str(eq[k])):
					equip[str(k)] = str(eq[k])
		equip_version += 1
		selected = clampi(int(d.get("selected", 0)), 0, G.InvM.HOTBAR - 1)
		needs.from_save(d.get("needs", {}))
		crafter.from_save(d.get("crafter", []))
		osric.from_save(d.get("osric", {}))
		made = {}
		for id in d.get("made", []):
			made[str(id)] = true
		respawn_id = int(d.get("respawn", -1))
		var rd = d.get("raid", {})
		if rd is Dictionary and rd.has("key"):
			for k in rd:
				_raid[k] = rd[k]
			_raid.key = int(_raid.key)
		var sd = d.get("stats", {})
		if sd is Dictionary:
			for k in sd:
				stats[k] = sd[k]
		var hd = d.get("hero", {})
		if hd is Dictionary and hd.has("x"):
			_place_hero(float(hd.x), float(hd.z), float(hd.get("yaw", 0.0)))
			hero.vitals.health = maxf(10.0, float(hd.get("health", 100.0)))
			hero.vitals.stamina = float(hd.get("stamina", 100.0))
		var hr = d.get("horse", {})
		if hr is Dictionary and hr.has("x"):
			_place_horse(float(hr.x), float(hr.z), float(hr.get("yaw", 0.0)))
			var m = hero.get("mount")
			if m != null and m.get("vitals") is Dictionary:
				m.vitals.health = maxf(20.0, float(hr.get("health", 100.0)))
		_held_key = "~"
		_refresh_held()
		_started = true
