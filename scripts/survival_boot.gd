# Entry point of the survival game: the root of res://survival.tscn. It creates the
# MainGame (scripts/survival/main_game.gd) and adds it to the tree.
# Run:  godot --path . res://survival.tscn
#
# Test tooling: `-- --ephemeral --check=<name>` adds the scripted check
# (scripts/test/survival_check.gd, a Node) after the game. Loaded at runtime, so the game
# itself never depends on the test script. (--ephemeral keeps the player's settings and
# save untouched: the check saves to user://survival_test_save.json.)
extends Node3D

const MainGameM = preload("res://scripts/survival/main_game.gd")

const CHECK_SCRIPT := "res://scripts/test/survival_check.gd"

var game


func _ready() -> void:
	game = MainGameM.MainGame.new()
	add_child(game)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--check=") and ResourceLoader.exists(CHECK_SCRIPT):
			var script = load(CHECK_SCRIPT)
			if script == null or not script.can_instantiate():
				push_error("survival_boot: %s did not load, no check" % CHECK_SCRIPT)
				break
			add_child(script.new(game, a.substr(8)))
			break
