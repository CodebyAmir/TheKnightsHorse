# Headless logic test for lines.gd and dialogue.gd.
#
# Part 1 replays test/logic_scenario.json (lines of mixed priorities, skips, clears) at a
# fixed 1/60 s step against a fake subtitle view and compares every view call, "then"
# callback, speech blip and state sample with test/logic_expected.txt, which was recorded
# by running the SAME scenario through the original dialogue.ts under node.
# Part 2 checks the random picker (say_one) and the line tables.
#
# Run:  godot --headless --path . --quit-after 600 res://test/logic_test.tscn -- --ephemeral
extends Node

const LinesM = preload("res://scripts/game/lines.gd")
const DialogueM = preload("res://scripts/game/dialogue.gd")

var out: PackedStringArray = []
var frame := 0
var fails := 0


## What the HUD normally provides as `hud.view`.
class FakeView:
	var t
	func show_line(who, name, text) -> void:
		t.out.append("f%d show %s|%s|%s" % [t.frame, who, name, text])
	func reveal(n) -> void:
		t.out.append("f%d reveal %d" % [t.frame, n])
	func hide_line() -> void:
		t.out.append("f%d hide" % t.frame)


## Stands in for the Audio autoload for the length of this test, to hear the blips.
const FAKE_AUDIO := """
extends Node
var log: PackedStringArray = []
func thought() -> void:
	log.append("thought")
func blip(who, seed_) -> void:
	log.append("blip %s %d" % [who, seed_])
"""


func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print(("ok    " if ok else "FAIL  ") + what)


func _then(tag: String):
	if tag == "":
		return null
	return func(): out.append("f%d then %s" % [frame, tag])


func _ready() -> void:
	# --load=res://a.gd,res://b.gd : only compile those scripts (a parse check that, unlike
	# "--check-only --script", knows the autoloads).
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--load="):
			for path in a.substr(7).split(","):
				var res = load(path)
				print(("ok    " if res != null else "FAIL  ") + "load " + path)
				if res == null:
					fails += 1
			get_tree().quit(0 if fails == 0 else 1)
			return

	var fake := GDScript.new()
	fake.source_code = FAKE_AUDIO
	fake.reload()
	Audio.set_script(fake)

	_replay()
	_say_one()
	_tables()
	print("LOGIC TEST: %s (%d failed)" % ["PASS" if fails == 0 else "FAIL", fails])
	get_tree().quit(0 if fails == 0 else 1)


func _replay() -> void:
	var scenario: Array = JSON.parse_string(FileAccess.get_file_as_string("res://test/logic_scenario.json"))
	var expected := FileAccess.get_file_as_string("res://test/logic_expected.txt").strip_edges().split("\n")
	var L: Dictionary = LinesM.LINES
	var d := DialogueM.Dialogue.new()
	var view := FakeView.new()
	view.t = self
	d.view = view
	var si := 0
	frame = 0
	while frame < 4900:
		while si < scenario.size() and int(scenario[si][0]) == frame:
			var s: Array = scenario[si]
			si += 1
			var op: String = s[1]
			var key: String = s[2] if s.size() > 2 else ""
			out.append("f%d op %s %s" % [frame, op, key])
			match op:
				"say": d.say(L[key], int(s[3]), _then(s[4]))
				"say_empty": d.say([], 1)
				"say_one": d.say_one(L[key], int(s[3]))
				"say_idx": d.say(L[key][int(s[3])], int(s[4]), _then(s[5]))
				"say_line": d.say(L[key][int(s[3])], int(s[4]))
				"say_one_idx": d.say_one([L[key][int(s[3])]], int(s[4]))
				"skip": d.skip()
				"clear": d.clear()
		d.update(1.0 / 60.0)
		for a in Audio.log:
			out.append("f%d %s" % [frame, a])
		Audio.log = PackedStringArray()
		if frame % 50 == 0:
			var sp = d.speaker()
			out.append("f%d state %s %s %.6f" % [frame, "null" if sp == null else sp, "true" if d.busy() else "false", d.quiet])
		frame += 1

	var same := out.size() == expected.size()
	var first := -1
	for i in mini(out.size(), expected.size()):
		if out[i] != expected[i]:
			same = false
			first = i
			break
	check(same, "replay matches dialogue.ts trace (%d lines, expected %d)" % [out.size(), expected.size()])
	if first >= 0:
		print("   first difference at line %d:\n   got  %s\n   want %s" % [first, out[first], expected[first]])
	var blips := 0
	for l in out:
		if " blip " in l:
			blips += 1
	check(blips > 100, "speech blips were heard (%d)" % blips)


func _say_one() -> void:
	# Everything in a pool comes up sooner or later.
	var d := DialogueM.Dialogue.new()
	var seen := {}
	for i in 200:
		d.say_one(LinesM.LINES.idle, 1)
		seen[d._queue[0].line.text] = true
		d.clear()
	check(seen.size() == LinesM.LINES.idle.size(), "say_one reaches the whole pool (%d of %d)" % [seen.size(), LinesM.LINES.idle.size()])
	# Lines heard recently are avoided: a pool is heard in full before anything comes round again.
	var all_fresh := true
	for round in 50:
		var d1 := DialogueM.Dialogue.new()
		var first3 := {}
		for i in 3:
			d1.say_one(LinesM.LINES.bump, 1)
			first3[d1._queue[0].line.text] = true
			d1.clear()
		if first3.size() != 3:
			all_fresh = false
	check(all_fresh, "3 picks from a 3-entry pool are always all different")
	# With 14 remembered, a 14-entry pool is heard in full before anything comes round again.
	var d2 := DialogueM.Dialogue.new()
	var first14 := {}
	for i in 14:
		d2.say_one(LinesM.LINES.idle, 1)
		first14[d2._queue[0].line.text] = true
		d2.clear()
	check(first14.size() == 14, "14 picks from a 14-entry pool are all different (%d)" % first14.size())
	# Small talk is dropped while anything is being said, and is not remembered as heard.
	var d3 := DialogueM.Dialogue.new()
	d3.say(LinesM.LINES.gate_seen, 1)
	d3.say_one(LinesM.LINES.hay_h, 0)
	check(d3._queue.size() == 2 and d3._recent.is_empty(), "priority 0 say_one is dropped while busy")
	# A whole exchange is queued in order, the callback rides on its last line.
	var d4 := DialogueM.Dialogue.new()
	var called := [0]
	d4.say(LinesM.LINES.intro, 2, func(): called[0] += 1)
	check(d4._queue.size() == 4 and d4._queue[0].then == null and d4._queue[3].then != null, "then is attached to the last line only")
	for i in 60 * 40:
		d4.update(1.0 / 60.0)
	check(called[0] == 1 and not d4.busy() and d4.speaker() == null and d4.quiet > 5.0, "then ran once; quiet counts up afterwards (%.2f s)" % d4.quiet)


func _tables() -> void:
	var L: Dictionary = LinesM.LINES
	var n := 0
	var bad := 0
	for key in L:
		for entry in L[key]:
			var list: Array = entry if entry is Array else [entry]
			for line in list:
				n += 1
				if not (line.who in ["knight", "horse", "npc", "bandit"]) or line.text == "":
					bad += 1
				if (line.who in ["npc", "bandit"]) != line.has("name"):
					bad += 1
	check(L.size() == 52 and n == 118 and bad == 0, "LINES: %d pools, %d lines, %d malformed (want 52, 118, 0)" % [L.size(), n, bad])
	check(LinesM.DEEDS.size() == 12 and LinesM.DEEDS.bucked.actual == "Was thrown off for his own good", "DEEDS: %d entries" % LinesM.DEEDS.size())
	check(LinesM.NAMES.knight == "Sir Osric" and LinesM.NAMES.horse == "Pudding", "NAMES")
	check(L.bandits_meet[3].text == "BRIGANDS! Stand aside, Stormbreaker. This is man’s work!", "curly apostrophes survive")
