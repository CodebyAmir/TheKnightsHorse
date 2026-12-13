# Test double for the Controls autoload: same reading API, but the test sets what is
# held / pressed directly, so a scripted input sequence is exact to the frame.
# Used only by player_parity_test.gd, which swaps it in with Controls.set_script().
extends Node

var device := "kb"
var gameplay := true
var move_x := 0.0
var move_y := 0.0
var look_dx := 0.0
var look_dy := 0.0
var zoom_delta := 0.0
var held := {}
var just := {}


func down(action: String) -> bool:
	return held.has(action)


func pressed(action: String) -> bool:
	return just.has(action)


func any_pressed() -> bool:
	return not just.is_empty()


func label(action: String) -> String:
	return action


func move_label() -> String:
	return "WASD"


func key_label(code: String) -> String:
	return code
