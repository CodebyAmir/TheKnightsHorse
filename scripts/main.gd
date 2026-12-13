# Entry point: the root of res://main.tscn. It just creates the Game and adds it to the tree.
# (Fonts are loaded by whoever draws text, input and sound unlock themselves, and the
# Desktop autoload looks after the window, so nothing else is left to boot.)
extends Node3D

const GameM = preload("res://scripts/game/game.gd")

const BOT_SCRIPT := "res://scripts/test/bot.gd"

var game


func _ready() -> void:
	game = GameM.Game.new()
	game.name = "Game"
	add_child(game)

	# Test tooling: `-- --bot=<name>` adds an automated player (a Node) after the game.
	# Loaded at runtime, so the game itself never depends on the test script.
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bot=") and ResourceLoader.exists(BOT_SCRIPT):
			var script = load(BOT_SCRIPT)
			if script == null or not script.can_instantiate():
				push_error("main: %s did not load, no bot" % BOT_SCRIPT)
				break
			var bot = script.new(game, a.substr(6))
			add_child(bot)
			break
