# Where the creatures come from and where they go: wildlife out of sight around the
# squire (by region danger and time of day), brigand camps in the hills and the marsh,
# and raids on the homestead.
# Use as:  const SpawnM = preload("res://scripts/survival/combat/spawn.gd")
#          var spawner = SpawnM.Spawner.new(combat)      (combat.gd makes it)
#
# Wildlife: every SPAWN_EVERY seconds the spawner counts what lives within KEEP metres of
# the squire and, if there are fewer than the region and the hour call for, brings a
# group in 50-85 m away, somewhere the camera is not looking. Far-off creatures that are
# not hunting anyone are quietly taken away.
# Camps: placed once at start (world.random_point), built when the squire first comes
# within 160 m. Their brigands sit round the fire until they notice someone; a cleared
# camp's crate can be opened (interact, or a blow) for ev.on_loot("camp_chest", pos),
# and the camp fills up again after RESPAWN_DAYS days.
# Raids: start_raid(strength) sends brigands (or, by night, wolves) out of the dark at the
# homestead; they go for what is built and anyone who stands in the way, and slink off at
# dawn.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")

const SPAWN_EVERY := 1.5
const KEEP := 120.0
const DESPAWN := 130.0
## [kind, weight, fewest, most] per region. Night: wolves x2.5, deer x0.3.
const TABLE := {
	"home": [["deer", 1.0, 1, 2]],
	"forest": [["wolf", 0.9, 2, 3], ["boar", 1.0, 1, 1], ["deer", 1.4, 1, 3]],
	"marsh": [["boar", 1.0, 1, 2], ["wolf", 0.8, 2, 3], ["deer", 0.8, 1, 2]],
	"hills": [["boar", 0.8, 1, 1], ["wolf", 1.0, 2, 4], ["deer", 1.0, 1, 3]],
	"deepwood": [["wolf", 1.2, 3, 5], ["bear", 0.7, 1, 1], ["boar", 0.8, 1, 2], ["deer", 0.4, 1, 2]],
}
## Most creatures alive at once, by graphics quality.
const CAP := {"low": 10, "medium": 14, "high": 18}
const CAMP_BUILD := 160.0
const CAMP_WAKE := 110.0
const CAMP_SLEEP := 200.0
const RESPAWN_DAYS := 2
## Coats: a little variety so a pack is not five copies of one wolf.
const TINTS := {
	"wolf": [Color(1, 1, 1), Color(0.82, 0.8, 0.78), Color(0.95, 0.9, 0.84), Color(0.7, 0.69, 0.7)],
	"boar": [Color(1, 1, 1), Color(0.88, 0.84, 0.8)],
	"deer": [Color(1, 1, 1), Color(0.93, 0.88, 0.84)],
	"bear": [Color(1, 1, 1), Color(0.8, 0.76, 0.72)],
}
const RAID_LINES := [
	"Raiders! Someone has opinions about our turnips.",
	"Torches on the hill. That is never a party we were invited to.",
	"Howling. Lots of it. Coming this way.",
]


class Spawner:
	var cb
	var camps: Array = []
	var raid_on := false
	var raid_t := 0.0
	var _t := 0.0
	var _pack := 1
	var _placed := false
	var _raid_night := false

	func _init(combat) -> void:
		cb = combat

	func update(dt: float) -> void:
		if not _placed:
			_placed = true
			_place_camps()
		_t -= dt
		_update_camps(dt)
		if raid_on:
			_update_raid(dt)
		if _t > 0.0:
			return
		_t = SPAWN_EVERY
		_despawn()
		if cb.spawning and cb.hero_alive():
			_spawn_wild()

	# ------------------------------------------------------------------ wildlife

	func _cap() -> int:
		return int(CAP.get(str(Settings.values.get("quality", "high")), 14))

	func _region_table(reg: Dictionary) -> Array:
		var id := str(reg.get("id", ""))
		if TABLE.has(id):
			return TABLE[id]
		var d := float(reg.get("danger", 0.3))
		if d < 0.15:
			return TABLE.home
		if d < 0.45:
			return TABLE.forest
		if d < 0.7:
			return TABLE.hills
		return TABLE.deepwood

	func _spawn_wild() -> void:
		var hp: Vector3 = cb.hero_pos()
		var reg: Dictionary = cb.world.region_at(hp.x, hp.z)
		var danger := float(reg.get("danger", 0.0))
		var night: bool = cb.night()
		var near := 0
		for c in cb.creatures:
			if c.alive() and c.camp == null and not c.raid and Vector2(c.x - hp.x, c.z - hp.z).length() < KEEP:
				near += 1
		var want := int(round(2.0 + danger * 6.0 + (2.0 if night else 0.0)))
		if str(reg.get("id", "")) == "home":
			want = 2
		if near >= want or cb.creatures.size() >= _cap():
			return
		# Pick a kind.
		var table := _region_table(reg)
		var total := 0.0
		for e: Array in table:
			total += _weight(e, night)
		var pick := randf() * total
		var choice: Array = table[0]
		for e: Array in table:
			pick -= _weight(e, night)
			if pick <= 0.0:
				choice = e
				break
		var kind: String = choice[0]
		var n := randi_range(int(choice[2]), int(choice[3]))
		n = mini(n, _cap() - cb.creatures.size())
		if n <= 0:
			return
		var at := _out_of_view(str(reg.get("id", "")), hp, 50.0, 85.0)
		if not is_finite(at.x):
			return
		var pack = _pack if n > 1 else null
		_pack += 1
		for i in n:
			var a := randf() * TAU
			var r := 0.0 if i == 0 else randf_range(1.5, 3.5)
			var x := at.x + sin(a) * r
			var z := at.z + cos(a) * r
			var tints: Array = TINTS.get(kind, [Color.WHITE])
			var c = cb.spawn(kind, x, z, INF, "", tints[randi() % tints.size()])
			c.pack = pack
			cb.strengthen(c, danger)

	func _weight(e: Array, night: bool) -> float:
		var w: float = e[1]
		if night and e[0] == "wolf":
			w *= 2.5
		elif night and e[0] == "deer":
			w *= 0.3
		return w

	## A point d metres off that the camera is not looking at, on dry land, not at home.
	func _out_of_view(region: String, hp: Vector3, d0: float, d1: float) -> Vector3:
		var w = cb.world
		var fy: float = cb._cam_yaw()
		var home: Dictionary = w.home
		for _i in 6:
			var p: Vector3 = w.random_point(region, hp, d0, d1)
			if not is_finite(p.x):
				# The region may be small: anywhere near will do.
				var a := randf() * TAU
				var d := randf_range(d0, d1)
				p = Vector3(hp.x + sin(a) * d, 0.0, hp.z + cos(a) * d)
			if absf(M.angle_diff(fy, atan2(p.x - hp.x, p.z - hp.z))) < 1.1:
				continue
			if w.has_method("water_depth") and w.water_depth(p.x, p.z) > 0.2:
				continue
			if region != "home" and Vector2(p.x - float(home.x), p.z - float(home.z)).length() < float(home.radius) + 20.0:
				continue
			if w.colliders.blocked(p.x, p.z, 0.8):
				continue
			return p
		return Vector3(INF, 0, INF)

	func _despawn() -> void:
		var hp: Vector3 = cb.hero_pos()
		for i in range(cb.creatures.size() - 1, -1, -1):
			var c = cb.creatures[i]
			if c.camp != null or not c.alive():
				continue
			var d := Vector2(c.x - hp.x, c.z - hp.z).length()
			if c.raid:
				if c.state == "gone" and d > 60.0:
					cb.remove(c)
				continue
			if d > DESPAWN and not c.aggro:
				cb.remove(c)

	func on_death(c) -> void:
		if c.camp != null:
			for camp: Dictionary in camps:
				if camp.id == c.camp:
					camp.alive = maxi(0, int(camp.alive) - 1)
					if camp.alive == 0:
						camp.cleared_day = int(cb.world.day)
						if cb.ev.has("toast"):
							cb.ev.toast.call("The camp is quiet. Their crate is not going to open itself.", "good")

	# ------------------------------------------------------------------ camps

	func _place_camps() -> void:
		var w = cb.world
		var home := Vector3(float(w.home.x), 0.0, float(w.home.z))
		var id := 1
		for region: String in ["hills", "hills", "marsh"]:
			var p: Vector3 = w.random_point(region, home, 250.0, 800.0)
			if not is_finite(p.x):
				continue
			var ok := true
			for o: Dictionary in camps:
				if Vector2(o.x - p.x, o.z - p.z).length() < 120.0:
					ok = false
			if not ok:
				continue
			camps.append({"id": id, "x": p.x, "z": p.z, "region": region, "built": false, "node": null,
				"cols": [], "crate": null, "open": false, "alive": randi_range(2, 4), "present": false,
				"cleared_day": -99, "seats": []})
			id += 1

	## Put a camp in the world now (tests). Returns it.
	func add_camp(x: float, z: float, brigands := 3) -> Dictionary:
		var camp := {"id": 100 + camps.size(), "x": x, "z": z, "region": "", "built": false, "node": null,
			"cols": [], "crate": null, "open": false, "alive": brigands, "present": false, "cleared_day": -99, "seats": []}
		camps.append(camp)
		return camp

	func _update_camps(dt: float) -> void:
		var hp: Vector3 = cb.hero_pos()
		for camp: Dictionary in camps:
			var d := Vector2(camp.x - hp.x, camp.z - hp.z).length()
			if not camp.built and d < CAMP_BUILD:
				_build_camp(camp)
			if not camp.built:
				continue
			if camp.light != null:
				camp.light.light_energy = 2.2 + sin(Time.get_ticks_msec() * 0.011 + camp.x) * 0.25 + sin(Time.get_ticks_msec() * 0.027) * 0.15
			# Fill up again after a couple of days.
			if camp.alive == 0 and int(cb.world.day) >= int(camp.cleared_day) + RESPAWN_DAYS and d > CAMP_SLEEP:
				camp.alive = randi_range(2, 4)
				camp.open = false
				_crate_look(camp)
			if not camp.present and camp.alive > 0 and d < CAMP_WAKE and cb.spawning:
				_people(camp)
			elif camp.present and d > CAMP_SLEEP:
				var busy := false
				for c in cb.creatures:
					if c.camp == camp.id and c.alive() and c.aggro:
						busy = true
				if not busy:
					for i in range(cb.creatures.size() - 1, -1, -1):
						var c = cb.creatures[i]
						if c.camp == camp.id:
							cb.remove(c)
					camp.present = false
		# The crate: interact close by.
		if cb._pressed("interact"):
			for camp: Dictionary in camps:
				if camp.built and not camp.open and camp.crate != null:
					var cp: Vector3 = camp.crate.position
					if Vector2(cp.x - hp.x, cp.z - hp.z).length() < 2.3:
						_open(camp)

	func _build_camp(camp: Dictionary) -> void:
		camp.built = true
		var w = cb.world
		var node := Node3D.new()
		node.name = "BrigandCamp%d" % camp.id
		var y: float = cb.ground(camp.x, camp.z, 0.0)
		node.position = Vector3(camp.x, y, camp.z)
		node.rotation.y = randf() * TAU
		cb.root.add_child(node)
		camp.node = node
		var fire := _prop("res://models/campfire.glb", node, Vector3.ZERO, 0.0)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.62, 0.3)
		light.omni_range = 9.0
		light.light_energy = 2.2
		light.position = Vector3(0, 0.8, 0)
		node.add_child(light)
		camp.light = light
		camp.cols.append(w.colliders.add_circle(camp.x, camp.z, 0.7, 0.5, "camp"))
		# Two tents and a seat or two round the fire.
		for i in 2:
			var a := PI * 0.75 + i * PI * 0.6
			var tp := Vector3(sin(a) * 5.0, 0, cos(a) * 5.0)
			_prop("res://models/tent.glb", node, tp, a + PI)
			var g: Vector3 = node.to_global(tp) if node.is_inside_tree() else node.transform * tp
			camp.cols.append(w.colliders.add_circle(g.x, g.z, 1.4, 99.0, "tent"))
		for i in 2:
			var a2 := i * PI + 0.4
			_prop("res://models/log_seat.glb", node, Vector3(sin(a2) * 2.4, 0, cos(a2) * 2.4), a2 + PI * 0.5)
		var crate := _prop("res://models/crate.glb", node, Vector3(sin(PI * 1.45) * 4.0, 0, cos(PI * 1.45) * 4.0), 0.3)
		camp.crate = crate
		var cg: Vector3 = crate.global_position if crate.is_inside_tree() else node.transform * crate.position
		camp.crate_pos = cg
		camp.cols.append(w.colliders.add_circle(cg.x, cg.z, 0.55, 0.9, "crate"))
		# Where they stand about: round the fire, facing in.
		var seats: Array = []
		for i in 4:
			var a3 := i * TAU / 4.0 + 0.8
			var sp := node.transform * Vector3(sin(a3) * 2.2, 0, cos(a3) * 2.2)
			seats.append(sp)
		camp.seats = seats
		_crate_look(camp)
		if fire == null:
			push_warning("combat: campfire model missing")

	func _prop(path: String, parent: Node3D, at: Vector3, yaw: float) -> Node3D:
		if not ResourceLoader.exists(path):
			return null
		var ps = load(path)
		if not (ps is PackedScene):
			return null
		var n: Node3D = ps.instantiate()
		n.position = at
		n.rotation.y = yaw
		parent.add_child(n)
		return n

	func _people(camp: Dictionary) -> void:
		camp.present = true
		for i in int(camp.alive):
			var sp: Vector3 = camp.seats[i % camp.seats.size()]
			var face := atan2(camp.x - sp.x, camp.z - sp.z)
			var c = cb.spawn("brigand", sp.x, sp.z, face, "sword" if randf() < 0.6 else "club")
			c.camp = camp.id
			c.state = "camp"
			c.anchor = sp
			cb.strengthen(c, 0.5)

	func _crate_look(camp: Dictionary) -> void:
		var crate: Node3D = camp.crate
		if crate == null:
			return
		crate.rotation.z = 0.0 if not camp.open else 0.0
		crate.scale = Vector3.ONE if not camp.open else Vector3(1.0, 0.82, 1.0)

	func _open(camp: Dictionary) -> void:
		if camp.open:
			return
		if camp.alive > 0:
			for c in cb.creatures:
				if c.camp == camp.id and c.alive():
					if cb.ev.has("toast"):
						cb.ev.toast.call("Not while its owners are watching.", "bad")
					return
		camp.open = true
		_crate_look(camp)
		var p: Vector3 = camp.crate_pos
		cb.fx.parts.sparkle(p.x, p.y + 0.8, p.z, 20)
		cb.fx.impact(p + Vector3(0, 0.7, 0), "wood", 1.0)
		Audio.creak()
		if cb.ev.has("on_loot"):
			cb.ev.on_loot.call("camp_chest", p + Vector3(0, 0.6, 0))

	## A blow that met nothing else: a crate in front is broken open.
	func swing_at_chests(o: Vector3, yaw: float, reach: float) -> void:
		for camp: Dictionary in camps:
			if not camp.built or camp.open or camp.crate == null:
				continue
			var p: Vector3 = camp.crate_pos
			var d := Vector2(p.x - o.x, p.z - o.z).length() - 0.5
			if d < reach + 0.3 and absf(M.angle_diff(yaw, atan2(p.x - o.x, p.z - o.z))) < 1.0:
				_open(camp)

	# ------------------------------------------------------------------ raids

	func start_raid(strength: float) -> void:
		var w = cb.world
		var night: bool = w.is_night()
		var kind := "wolf" if (night and randf() < 0.5) else "brigand"
		var n := clampi(2 + int(strength * 4.0), 2, 7)
		var a := randf() * TAU
		var d := float(w.home.radius) + randf_range(45.0, 70.0)
		var cx := float(w.home.x) + sin(a) * d
		var cz := float(w.home.z) + cos(a) * d
		var pack := _pack
		_pack += 1
		for i in n:
			var b := randf() * TAU
			var r := randf_range(0.0, 4.0)
			var c = cb.spawn(kind, cx + sin(b) * r, cz + cos(b) * r, a + PI, "sword" if randf() < 0.5 else "club")
			c.raid = true
			c.pack = pack
			c.state = "raid"
			c.anchor = Vector3(float(w.home.x), 0, float(w.home.z))
			cb.strengthen(c, clampf(strength, 0.0, 1.0) * 0.6)
		raid_on = true
		raid_t = 0.0
		_raid_night = night
		# The cue: Pudding knows first. (A horn for brigands and a howl for wolves are wanted.)
		Audio.whinny()
		if cb.ev.has("toast"):
			cb.ev.toast.call(RAID_LINES[2] if kind == "wolf" else RAID_LINES[randi() % 2], "bad")
		if cb.ev.has("say"):
			cb.ev.say.call("Sir Osric", "To arms! Well. To arm. Singular. Yours." if kind == "brigand" else "Wolves! Mind the turnips!")

	func _update_raid(dt: float) -> void:
		raid_t += dt
		var left := 0
		var dawn: bool = _raid_night and not cb.night()
		for c in cb.creatures:
			if c.raid and c.alive():
				left += 1
				if (dawn or raid_t > 300.0) and c.state != "gone":
					c.state = "gone"
					c.state_t = 0.0
					c.aggro = false
		if left == 0:
			raid_on = false
			if cb.ev.has("toast") and raid_t > 1.0:
				cb.ev.toast.call("The raid is over. The turnips survive.", "good")
