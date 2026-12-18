extends Node3D
# A look at the nature models: every tree, rock and plant lined up on a lawn under the
# survival sky. Pictures with --shot=<folder>/ (otherwise it just shows them).
# Run: godot --path . res://test/nature_view.tscn -- --shot=<folder>/
var frame := 0
var cam: Camera3D
var sky
var shots: Array = []
var out := ""
func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			out = a.substr(7)
	var NM = load("res://scripts/gfx/nature_models.gd")
	var SkyM = load("res://scripts/survival/world/sky.gd")
	sky = SkyM.DaySky.new()
	add_child(sky.root)
	var mat_s := ShaderMaterial.new()
	mat_s.shader = load("res://shaders/nature.gdshader")
	var mat_b := ShaderMaterial.new()
	mat_b.shader = load("res://shaders/nature_blades.gdshader")
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.5, 0.22)
	gm.roughness = 1.0
	ground.material_override = gm
	add_child(ground)
	var rows := [
		["tree_oak_0", "tree_oak_1", "tree_birch_0", "tree_birch_1", "tree_pine_0", "tree_pine_1", "tree_dead_0", "fruit_tree_0"],
		["bush_berry_0", "bush_berry_bare_0", "deco_bush_0", "rock_stone_0", "rock_flint_0", "rock_iron_0", "rock_coal_0", "deco_boulder_0", "clay_0"],
		["plant_fiber_0", "herb_0", "herb_1", "mushroom_0", "mushroom_1", "sticks_0", "deco_fern_0", "deco_flowers_0", "deco_flowers_2", "deco_reeds_0", "deco_leafplant_0", "grass_tuft", "stump_oak", "stump_birch"],
	]
	var spacing := [9.0, 3.2, 1.5]
	var zs := [14.0, 4.0, -1.0]
	for r in rows.size():
		var list: Array = rows[r]
		for i in list.size():
			var m: Mesh = NM.mesh(list[i])
			for s in m.get_surface_count():
				m.surface_set_material(s, mat_b if (m as ArrayMesh).surface_get_name(s) == "blades" else mat_s)
			var mi := MeshInstance3D.new()
			mi.mesh = m
			mi.position = Vector3((i - (list.size() - 1) * 0.5) * spacing[r], 0, zs[r])
			add_child(mi)
	var giant := MeshInstance3D.new()
	var gmesh: Mesh = NM.mesh("tree_giant_0")
	for s in gmesh.get_surface_count():
		gmesh.surface_set_material(s, mat_s)
	giant.mesh = gmesh
	giant.position = Vector3(-48, 0, 40)
	add_child(giant)
	cam = Camera3D.new()
	cam.fov = 55
	cam.far = 1000
	add_child(cam)
	shots = [
		[Vector3(0, 9, -22), Vector3(0, 4, 8), "trees"],
		[Vector3(2, 2.2, -5), Vector3(2, 0.4, 3), "small"],
		[Vector3(-14, 6, -18), Vector3(-40, 12, 40), "giant"],
	]
func _process(_d: float) -> void:
	frame += 1
	sky.update(0.016, 10.5, cam, Vector2.ZERO)
	var si := frame / 40
	if si >= shots.size():
		if out != "":
			get_tree().quit()
		return
	var s: Array = shots[si]
	cam.position = s[0]
	cam.look_at(s[1])
	if frame % 40 == 39 and out != "":
		get_viewport().get_texture().get_image().save_png(out + "nat_" + s[2] + ".png")

