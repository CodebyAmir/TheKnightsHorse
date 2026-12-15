# Rebuilds every model in res://models/*.glb from its source in res://models_src/*.sculta
# by running the Sculta modelling tool (https://www.npmjs.com/package/sculta-3d, v0.4.7).
#
# Run after changing a model (then re-import so Godot picks the files up):
#   godot --headless --path . --script res://tools/build_models.gd
#   godot --headless --path . --import
#
# Sculta is found through the environment variable SCULTA (the path of its sculta.mjs),
# or at D:/Sculta/node_modules/sculta-3d/bin/sculta.mjs. It is run with `node`.
#
# Options (after --):
#   --only=a,b        build only these models
#   --preview=<dir>   also write <dir>/<name>.png (four views) and <dir>/<name>_iso.png
#   --list            only list the sources
#
# Sources:
#   * one file per model: models_src/well.sculta -> models/well.glb
#   * files whose name starts with "_" are not built: they are shared pieces. A line
#       #use _house.sculta
#     in a source is replaced by that file, so several models (houses of different
#     sizes, say) can share one description and differ only in the numbers set above it.
#   * models are written Z-up in metres with the front towards -Y; in the game that is
#     Y-up with the front towards +Z, standing on y = 0.
extends SceneTree

const SRC_DIR := "res://models_src/"
const OUT_DIR := "res://models/"
const DEFAULT_SCULTA := "D:/Sculta/node_modules/sculta-3d/bin/sculta.mjs"


func _init() -> void:
	var only: Array = []
	var preview := ""
	var list_only := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
		elif a.begins_with("--preview="):
			preview = a.substr(10)
		elif a == "--list":
			list_only = true

	var sculta := OS.get_environment("SCULTA")
	if sculta == "":
		sculta = DEFAULT_SCULTA
	if not list_only and not FileAccess.file_exists(sculta):
		printerr("Sculta not found at %s (set the SCULTA environment variable to the path of sculta.mjs)" % sculta)
		quit(1)
		return

	var names: Array = []
	for f in DirAccess.get_files_at(SRC_DIR):
		if f.ends_with(".sculta") and not f.begins_with("_"):
			names.append(f.get_basename())
	names.sort()
	if list_only:
		for n in names:
			print(n)
		quit()
		return

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var tmp_dir := OS.get_cache_dir().path_join("knights_horse_models")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	if preview != "":
		DirAccess.make_dir_recursive_absolute(preview)

	var t0 := Time.get_ticks_msec()
	var built := 0
	var failed := 0
	var total_tris := 0
	for n: String in names:
		if not only.is_empty() and not (n in only):
			continue
		var text := _expand(SRC_DIR + n + ".sculta", 0)
		var tmp := tmp_dir.path_join(n + ".sculta")
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		f.store_string(text)
		f.close()
		var glb := ProjectSettings.globalize_path(OUT_DIR + n + ".glb")
		var args := [sculta, "eval", "--strict", "--scene", "--json", "--out", glb]
		if preview != "":
			args.append_array(["--render", preview.path_join(n + ".png"), "--size", "900"])
		args.append(tmp)
		var out: Array = []
		var code := OS.execute("node", args, out, true)
		var said := "\n".join(out)
		var tris := 0
		var parts := 0
		var json_at := said.find("{")
		var obs = JSON.parse_string(said.substr(json_at)) if json_at >= 0 else null
		if obs is Dictionary and obs.has("parts"):
			for p: Dictionary in obs.parts.values():
				tris += int(p.get("tris", 0))
				parts += 1
		if code != 0 or not (obs is Dictionary) or not obs.get("ok", false):
			failed += 1
			print("FAILED %s (exit code %d)" % [n, code])
			print(said.substr(0, 3000) if not (obs is Dictionary) else str(obs.get("error", obs.get("errors", said.substr(0, 3000)))))
			continue
		if preview != "":
			OS.execute("node", [sculta, "render", "--scene", "--view", "iso", "--size", "900", "--out", preview.path_join(n + "_iso.png"), tmp], out, true)
		built += 1
		total_tris += tris
		print("%-22s %6d triangles in %2d pieces" % [n, tris, parts])
	print("built %d models (%d triangles), %d failed, in %.1f s" % [built, total_tris, failed, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if failed > 0 else 0)


## The text of a source with its "#use file" lines replaced by those files.
func _expand(path: String, depth: int) -> String:
	var text := FileAccess.get_file_as_string(path)
	if depth > 4:
		return text
	var lines := text.split("\n")
	for i in lines.size():
		var line := lines[i].strip_edges()
		if line.begins_with("#use "):
			lines[i] = _expand(SRC_DIR + line.substr(5).strip_edges(), depth + 1)
	return "\n".join(lines)
