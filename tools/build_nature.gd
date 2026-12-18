# Sculpts the plants and stones of the open world and saves them in res://models/env/
# (trees, stumps, bushes, plants, rocks, scenery and the grass tuft). The shapes are
# described in scripts/gfx/nature_models.gd; working them out takes a while, so it is
# done here once and the game only loads the results.
#
# Run after changing nature_models.gd:
#   godot --headless --path . --script res://tools/build_nature.gd
#
# Options (after --):
#   --only=tree_oak,rock      build only the models whose names start with these
#   --quality=0.6             coarser (below 1) or finer meshes; for quick looks
extends SceneTree

const NM = preload("res://scripts/gfx/nature_models.gd")


func _init() -> void:
	var only: Array = []
	var quality := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
		elif a.begins_with("--quality="):
			quality = float(a.substr(10))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(NM.DIR))
	var failed := 0
	var total := 0
	var t_all := Time.get_ticks_msec()
	for name: String in NM.names():
		if not only.is_empty():
			var hit := false
			for o: String in only:
				if name.begins_with(o):
					hit = true
			if not hit:
				continue
		var t0 := Time.get_ticks_msec()
		var mesh := NM.build(name, quality)
		var tris := 0
		for s in mesh.get_surface_count():
			tris += mesh.surface_get_array_index_len(s) / 3
		total += tris
		var err := ResourceSaver.save(mesh, NM.path_of(name), ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			failed += 1
			printerr("  %s: could not save (%s)" % [name, error_string(err)])
		else:
			print("  %-20s %6d triangles  %5d ms" % [name, tris, Time.get_ticks_msec() - t0])
	print("nature: %d triangles in all, %d s" % [total, (Time.get_ticks_msec() - t_all) / 1000])
	quit(1 if failed > 0 else 0)
