# COMBAT's test arena: a flat field to fight the creatures on, by hand or by script.
#
#   godot --path . res://test/arena_view.tscn                          play by hand
#   godot --path . --windowed --resolution 1600x900 res://test/arena_view.tscn -- --shot=D:/path/prefix --script=models
#
# Options (after --):
#   --shot=<prefix>    save <prefix>_<name>.png for every picture of a scripted run
#   --script=<name>    run a scripted scene and quit: models, poses, fight
#   --spawn=wolf,boar  creatures to start a hand-played arena with (default: a wolf pack)
#   --night            start at night
extends Node3D

const B = preload("res://scripts/gfx/build.gd")
const M = preload("res://scripts/core/mathx.gd")
const CreaturesM = preload("res://scripts/survival/combat/creatures.gd")

const DT := 1.0 / 60.0

var shot_prefix := ""
var script_name := ""
var cam: Camera3D
var gfx = null
var time := 0.0
var shown: Array = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
		elif a.begins_with("--script="):
			script_name = a.substr(9)
	seed(20261218)
	_scene()
	if script_name != "":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
		_run.call_deferred()


func _scene() -> void:
	var GfxM = load("res://scripts/gfx/renderer.gd")
	gfx = GfxM.Gfx.new(self)
	cam = gfx.camera
	var g := B.GeoBuilder.new(7)
	g.box(400, 0.2, 400, 0x8fa36a, 0, -0.1, 0)
	var ground := g.mesh()
	add_child(ground)


func _snap(name_: String, from: Vector3, at: Vector3, fov := 34.0) -> void:
	cam.fov = fov
	cam.look_at_from_position(from, at)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if shot_prefix != "":
		var img := get_viewport().get_texture().get_image()
		var path := "%s_%s.png" % [shot_prefix, name_]
		print("shot %s err=%d" % [path, img.save_png(path)])


func _clear() -> void:
	for c in shown:
		c.root.queue_free()
	shown = []


func _show(kind: String, at: Vector3, yaw: float, weapon := "") -> CreaturesM.Creature:
	var c := CreaturesM.Creature.new(kind, Color.WHITE, weapon)
	add_child(c.root)
	c.root.position = at
	c.root.rotation.y = yaw
	c.x = at.x
	c.z = at.z
	c.yaw = yaw
	shown.append(c)
	return c


func _tick(n: int) -> void:
	for i in n:
		time += DT
		for c in shown:
			c.body.update(DT, c.drive)


func _run() -> void:
	for i in 4:
		await get_tree().process_frame
	match script_name:
		"models":
			await _models()
		"poses":
			await _poses()
	get_tree().quit()


## Every creature side by side, from the side and three-quarter front.
func _models() -> void:
	var kinds := ["wolf", "boar", "deer", "bear", "brigand"]
	var xs := [-4.6, -2.2, 0.2, 3.0, 5.6]
	for i in kinds.size():
		_show(kinds[i], Vector3(xs[i], 0, 0), PI * 0.5 if kinds[i] != "brigand" else 0.0, "sword")
	_tick(30)
	await _snap("lineup", Vector3(0.5, 2.4, 11.0), Vector3(0.5, 0.8, 0), 44.0)
	for i in kinds.size():
		var p := Vector3(xs[i], 0, 0)
		var hgt: float = shown[i].height
		await _snap(kinds[i] + "_side", p + Vector3(0, hgt * 0.6, 3.2 + hgt * 1.4), p + Vector3(0, hgt * 0.5, 0), 34.0)
		await _snap(kinds[i] + "_threeq", p + Vector3(2.0 + hgt, hgt * 1.1, 1.6 + hgt), p + Vector3(0, hgt * 0.5, 0), 34.0)
	_clear()


## The acts of each creature, frozen part-way through.
func _poses() -> void:
	var sets := [
		["wolf", [["windup", 0.6], ["strike", 0.5], ["howl", 0.8], ["stagger", 0.5], ["dead", 1.0]]],
		["boar", [["windup", 0.3], ["strike", 0.5], ["charge", 0.5], ["dead", 1.0]]],
		["bear", [["windup", 0.7], ["strike", 0.4], ["rear", 0.8], ["slam", 0.6]]],
		["deer", [["graze", 0.8], ["bound", 0.5], ["dead", 1.0]]],
		["brigand", [["windup", 0.8], ["strike", 0.5], ["block", 0.8], ["stagger", 0.5], ["sit", 0.5], ["dead", 1.0]]],
	]
	for s: Array in sets:
		var kind: String = s[0]
		for a: Array in s[1]:
			var c := _show(kind, Vector3.ZERO, PI * 0.5, "sword")
			var act: String = a[0]
			if act == "bound":
				c.drive.speed = 10.0
				c.drive.style = "bound"
			elif act == "charge":
				c.drive.speed = 9.0
				c.drive.style = "charge"
			else:
				c.drive.act = act
				c.drive.fight = true
			c.drive.act_u = a[1]
			_tick(50)
			var hgt: float = c.height
			await _snap("%s_%s" % [kind, act], Vector3(0.6, hgt * 0.7, 3.4 + hgt * 1.4), Vector3(0, hgt * 0.5, 0), 36.0)
			_clear()
			await get_tree().process_frame
