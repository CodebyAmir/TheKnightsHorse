# Audio level check: plays the music and every kind of sound and reports how loud
# the final mix is (peak of the Master bus, after the limiter, in dBFS).
extends Node

var t := 0.0
var step := -1
var peak := 0.0
var n := 0
var plan := []
var cap: AudioEffectCapture
var sq := 0.0


func _ready() -> void:
	# Record everything that leaves the Master bus (after the limiter).
	cap = AudioEffectCapture.new()
	cap.buffer_length = 1.0
	AudioServer.add_bus_effect(0, cap)
	print("driver: ", AudioServer.get_driver_name(), "  device: ", AudioServer.get_output_device(), "  rate: ", AudioServer.get_mix_rate(), "  latency ms: ", snappedf(AudioServer.get_output_latency() * 1000.0, 0.1))
	print("buses: ", range(AudioServer.bus_count).map(func(i): return "%s %.1fdB" % [AudioServer.get_bus_name(i), AudioServer.get_bus_volume_db(i)]))
	plan = [
		["music calm only", 6.0, func(): pass],
		["music tense", 4.0, func(): Audio.set_mood("tense")],
		["music triumph", 4.0, func(): Audio.set_mood("triumph")],
		["silence", 1.5, func(): Audio.set_mood("silent")],
		["hoof grass", 0.5, func(): Audio.hoof("grass", 1.0, 0.15)],
		["hoof dirt gallop", 0.5, func(): Audio.hoof("dirt", 1.4, -0.15)],
		["hoof wood", 0.5, func(): Audio.hoof("wood")],
		["hoof stone", 0.5, func(): Audio.hoof("stone")],
		["hoof water", 0.5, func(): Audio.hoof("water")],
		["whinny", 1.4, func(): Audio.whinny()],
		["snort", 0.5, func(): Audio.snort()],
		["munch", 0.9, func(): Audio.munch()],
		["slurp", 0.8, func(): Audio.slurp()],
		["clank", 0.6, func(): Audio.clank(1.0)],
		["jingle", 0.4, func(): Audio.jingle(1.0)],
		["thud", 0.5, func(): Audio.thud(1.0)],
		["whoosh", 0.6, func(): Audio.whoosh(1.0)],
		["crack", 0.5, func(): Audio.crack()],
		["rustle", 0.6, func(): Audio.rustle()],
		["splash", 0.7, func(): Audio.splash(1.0)],
		["squawk", 0.6, func(): Audio.squawk(0.5)],
		["cluck", 0.4, func(): Audio.cluck(-0.5)],
		["creak", 0.8, func(): Audio.creak()],
		["glory up", 0.9, func(): Audio.glory_up()],
		["glory down", 1.0, func(): Audio.glory_down()],
		["hurt", 0.6, func(): Audio.hurt()],
		["checkpoint", 1.0, func(): Audio.checkpoint()],
		["fanfare", 2.3, func(): Audio.fanfare()],
		["fail jingle", 1.7, func(): Audio.fail_jingle()],
		["ui move", 0.3, func(): Audio.ui_move()],
		["ui click", 0.5, func(): Audio.ui_click()],
		["ui back", 0.5, func(): Audio.ui_back()],
		["ui tick", 0.3, func(): Audio.ui_tick()],
		["blip knight", 0.3, func(): Audio.blip("knight", 3.0)],
		["blip bandit", 0.3, func(): Audio.blip("bandit", 5.0)],
		["blip npc", 0.3, func(): Audio.blip("npc", 7.0)],
		["thought", 0.3, func(): Audio.thought()],
		["ambience at rest", 3.0, func(): Audio.start_ambience()],
		["ambience gallop", 3.0, func(): Audio.set_wind(1.0)],
		["ambience in river", 3.0, func(): Audio.set_river(1.0); Audio.set_wind(0.0)],
		["everything at once", 3.0, func():
			Audio.set_mood("tense"); Audio.set_wind(1.0)
			for i in 6:
				Audio.hoof("dirt", 1.4); Audio.clank(1.5); Audio.thud(1.0); Audio.crack()],
	]


func _process(dt: float) -> void:
	var frames := cap.get_buffer(cap.get_frames_available())
	if step >= 0:
		for f in frames:
			var a := maxf(absf(f.x), absf(f.y))
			if a > peak:
				peak = a
			sq += (f.x * f.x + f.y * f.y) * 0.5
		n += frames.size()
	t -= dt
	if t <= 0.0:
		if step >= 0:
			print("%-20s peak %6.1f dB   rms %6.1f dB   (%d samples)" % [plan[step][0], linear_to_db(maxf(peak, 0.000001)), linear_to_db(maxf(sqrt(sq / maxi(n, 1)), 0.000001)), n])
		step += 1
		if step >= plan.size():
			get_tree().quit()
			return
		peak = 0.0
		sq = 0.0
		n = 0
		t = plan[step][1]
		plan[step][2].call()
