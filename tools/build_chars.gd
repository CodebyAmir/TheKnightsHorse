# Sculpts the characters and saves their skinned meshes in res://models/chars/*.res.
# The shapes are described in code (scripts/actors/*_model.gd, with the sculpting kit in
# scripts/gfx/sculpt.gd); working them out takes some seconds, so it is done here once
# and the game only loads the results.
#
# Run after changing a *_model.gd file:
#   godot --headless --path . --script res://tools/build_chars.gd
#
# Options (after --):
#   --only=horse,knight   build only these (hero: the squire, the brigands and their tools)
#   --quality=0.6         coarser (below 1) or finer meshes; for quick looks while modelling
extends SceneTree

const OUT_DIR := "res://models/chars/"


func _init() -> void:
	var only: Array = []
	var quality := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
		elif a.begins_with("--quality="):
			quality = float(a.substr(10))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var failed := 0
	if only.is_empty() or "horse" in only:
		var HorseM = load("res://scripts/actors/horse.gd")
		var HorseModel = load("res://scripts/actors/horse_model.gd")
		HorseModel.no_mesh = true
		var h = HorseM.Horse.new()
		HorseModel.no_mesh = false
		print("horse:")
		failed += _save(HorseModel.build(h, quality), HorseModel.BAKED)
		h.root.free()
	if (only.is_empty() or "knight" in only) and ResourceLoader.exists("res://scripts/actors/knight_model.gd"):
		var KnightM = load("res://scripts/actors/knight.gd")
		var KnightModel = load("res://scripts/actors/knight_model.gd")
		KnightModel.no_mesh = true
		var k = KnightM.Knight.new()
		KnightModel.no_mesh = false
		print("knight:")
		for item: Array in KnightModel.build_all(k, quality):
			failed += _save(item[1], KnightModel.path_of(item[0]))
		k.root.free()
	# The squire (and the brigands made from the same body), and the things they hold.
	if (only.is_empty() or "hero" in only) and ResourceLoader.exists("res://scripts/actors/hero_model.gd"):
		var HeroModel = load("res://scripts/actors/hero_model.gd")
		print("hero:")
		for item: Array in HeroModel.build_all(quality):
			failed += _save(item[1], item[0])
	quit(1 if failed > 0 else 0)


func _save(mesh: ArrayMesh, path: String) -> int:
	if mesh == null or mesh.get_surface_count() == 0:
		printerr("nothing to save for " + path)
		return 1
	var err := ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
	var n := 0
	for s in mesh.get_surface_count():
		n += mesh.surface_get_array_index_len(s) / 3
	print("  saved %s: %d triangles (err %d)" % [path, n, err])
	return 1 if err != OK else 0
