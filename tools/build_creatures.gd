# Sculpts the creatures of the wilds and saves their meshes in res://models/chars/*.res
# (wolf, boar, deer, bear, brigand, and the brigand's sword, club and buckler).
# The shapes are described in code (scripts/actors/creature_models.gd, with the sculpting
# kit in scripts/gfx/sculpt.gd); working them out takes some seconds, so it is done here
# once and the game only loads the results.
#
# Run after changing creature_models.gd:
#   godot --headless --path . --script res://tools/build_creatures.gd
#
# Options (after --):
#   --only=wolf,bear      build only these
#   --quality=0.6         coarser (below 1) or finer meshes; for quick looks while modelling
extends SceneTree

const Models = preload("res://scripts/actors/creature_models.gd")


func _init() -> void:
	var only: Array = []
	var quality := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
		elif a.begins_with("--quality="):
			quality = float(a.substr(10))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Models.DIR))
	var failed := 0
	for kind: String in Models.KINDS:
		if not only.is_empty() and not kind in only:
			continue
		print(kind + ":")
		failed += _save(Models.build(kind, quality), Models.path_of(kind))
	for piece: String in Models.PIECES:
		if not only.is_empty() and not piece in only and not "brigand" in only:
			continue
		failed += _save(Models.build_piece(piece), Models.path_of(piece))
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
