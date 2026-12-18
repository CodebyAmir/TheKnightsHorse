# The survival game's one save slot, as JSON in user://.
# Use as:  const SaveM = preload("res://scripts/survival/save.gd")
#          SaveM.write(data)   var data = SaveM.read()   SaveM.exists()
#
# MainGame builds the Dictionary (MainGame.snapshot / MainGame.restore); this file only
# reads and writes it, and keeps a copy of the previous save in case the new one is cut
# short. Test runs (--ephemeral) use a file of their own and never touch the player's.
extends RefCounted

const VERSION := 1
const FILE := "user://survival_save.json"
const FILE_TEST := "user://survival_test_save.json"


static func path() -> String:
	return FILE_TEST if Settings.ephemeral else FILE


static func exists() -> bool:
	return FileAccess.file_exists(path())


static func write(data: Dictionary) -> bool:
	data["version"] = VERSION
	data["saved_at"] = Time.get_datetime_string_from_system()
	var p := path()
	var tmp := p + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("survival save: cannot write %s" % tmp)
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	# Swap the new file in only once it is complete.
	if FileAccess.file_exists(p):
		DirAccess.rename_absolute(p, p + ".bak")
	DirAccess.rename_absolute(tmp, p)
	return true


static func read():
	for p in [path(), path() + ".bak"]:
		if not FileAccess.file_exists(p):
			continue
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(p))
		if parsed is Dictionary and int(parsed.get("version", 0)) >= 1:
			return parsed
	return null


static func erase() -> void:
	for p in [path(), path() + ".bak"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


## What the title screen says about the save: "Wren · Day 4" (or "").
static func summary() -> String:
	var d = read()
	if d == null:
		return ""
	return "%s · Day %d" % [str(d.get("name", "Wren")), int(d.get("day", 1))]
