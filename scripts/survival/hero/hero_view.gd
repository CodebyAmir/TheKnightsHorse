extends Node3D

const B = preload("res://scripts/gfx/build.gd")
const HeroModel = preload("res://scripts/actors/hero_model.gd")
const HorseM = preload("res://scripts/actors/horse.gd")

var cam: Camera3D
var shot_prefix := ""

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_prefix = a.substr(7)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = B.col(0x9fc9ea)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = B.col(0xcfe6ff)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = B.col(0xfff1d6)
	sun.shadow_enabled = true
	add_child(sun)
	sun.look_at_from_position(Vector3(-0.48, 0.78, -0.4) * 30.0, Vector3.ZERO)
	var fill := DirectionalLight3D.new()
	fill.light_color = B.col(0xbcd4ff)
	fill.light_energy = 0.3
	add_child(fill)
	fill.look_at_from_position(Vector3(0.6, 0.4, 0.7), Vector3.ZERO)
	cam = Camera3D.new()
	add_child(cam)
	cam.make_current()
	var g := B.GeoBuilder.new(7)
	g.box(60, 0.2, 60, 0x9aa37c, 0, -0.1, 0)
	add_child(g.mesh())
	var mat := HorseM.skin_material()
	var i := 0
	for id in ["squire", "brigand_a", "brigand_b"]:
		var mi := MeshInstance3D.new()
		mi.mesh = HeroModel.mesh_for(id)
		mi.material_override = mat
		mi.position = Vector3(i * 1.0 - 1.0, 0, 0)
		add_child(mi)
		i += 1
	var j := 0
	for id in HeroModel.ITEMS:
		var mi := MeshInstance3D.new()
		mi.mesh = HeroModel.tool_mesh(id)
		mi.material_override = mat
		mi.position = Vector3(j * 0.35 - 1.8, 0.05, 1.2)
		mi.rotation = Vector3(-PI / 2.0, 0, 0)
		add_child(mi)
		j += 1
	_run.call_deferred()

func _snap(name_: String, pos: Vector3, look: Vector3, fov := 30.0) -> void:
	cam.fov = fov
	cam.look_at_from_position(pos, look)
	for k in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s_%s.png" % [shot_prefix, name_]
	print("shot %s err=%d" % [path, img.save_png(path)])

func _run() -> void:
	for k in 4:
		await get_tree().process_frame
	await _snap("rest_front", Vector3(0, 1.2, 5.5), Vector3(0, 0.95, 0))
	await _snap("rest_face", Vector3(-1.0, 1.68, 1.3), Vector3(-1.0, 1.62, 0), 22.0)
	await _snap("rest_threeq", Vector3(2.5, 1.8, 3.5), Vector3(0, 0.9, 0))
	await _snap("rest_back", Vector3(-1.5, 1.6, -4.5), Vector3(0, 0.95, 0))
	await _snap("tools", Vector3(-0.0, 2.0, 2.6), Vector3(0, 0, 1.2), 40.0)
	get_tree().quit()
