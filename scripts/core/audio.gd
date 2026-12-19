# All sound and music (autoload "Audio").
#
# Every sound is synthesised by tools/bake_audio.gd into res://audio/*.wav (hooves,
# armour, whinnies, speech blips, ambience, and the ambient score as long loops).
# This script plays them: picks a variation, sets loudness and pitch, fades the music
# from one mood to the next and keeps the mixer buses in step with the volume settings.
extends Node

const DIR := "res://audio/"
const SFX_VOICES := 28
## The score. Each mood is a few long loops of different lengths played together, so
## they drift against one another and the music never comes round the same way twice.
## The number is how loud that loop plays, in dB.
const MUSIC := {
	"calm": {"music_calm_pad": -4.0, "music_calm_notes": -13.0, "music_calm_glow": -19.0},
	"tense": {"music_tense_drone": -5.0, "music_tense_veil": -9.0},
	"triumph": {"music_triumph_pad": -4.0, "music_triumph_bells": -12.0},
}
## Seconds for one mood to fade into another, for the music to fade to silence, and
## for the very first music to come up when the game starts.
## Samples before and after the loop in every music file: a copy of the loop's end in
## front and of its start behind, so that it runs round without a click (see MUSIC_PAD
## in tools/bake_audio.gd).
const MUSIC_PAD := 5120
const MUSIC_FADE := 3.0
const MUSIC_FADE_OUT := 2.0
const MUSIC_FADE_FIRST := 1.2

var _streams := {}
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0

## mood -> the players of its loops, and each player's own loudness in dB.
var _music := {}
var _music_db := {}
## mood -> how far that mood is faded in (0..1).
var _music_level := {}
var _music_fade := MUSIC_FADE
var _music_clock := 0.0
var _music_heard := false
var _mood := "silent"

var _wind: AudioStreamPlayer
var _river: AudioStreamPlayer
var _rapids: AudioStreamPlayer
var _wind_target := 0.0
var _river_target := 0.0
var _wind_gain := 0.0
var _river_gain := 0.0
var _rapids_target := 0.0
var _rapids_gain := 0.0
var _ambience_on := false
var _bird_timer := 3.0
var _time := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_buses()
	for i in SFX_VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
	for mood in MUSIC:
		_music[mood] = []
		_music_level[mood] = 0.0
		for name in MUSIC[mood]:
			var p := _loop_player(name, &"Music", MUSIC_PAD)
			_music[mood].append(p)
			_music_db[p] = float(MUSIC[mood][name])
	_music_clock = _now()
	_wind = _loop_player("wind_loop", &"Ambience")
	_river = _loop_player("river_loop", &"Ambience")
	_rapids = _loop_player("rapids_loop", &"Ambience")
	apply_volumes()
	Settings.on_change(apply_volumes)
	# Something to hear from the first second: the calm theme plays under the title screen.
	set_mood("calm")


func _exit_tree() -> void:
	# Let go of every stream so nothing is still playing when the engine shuts down.
	for p in get_children():
		if p is AudioStreamPlayer:
			p.stop()
			p.stream = null
	_streams.clear()


func _make_buses() -> void:
	# Master <- SFX <- (SFX_L, SFX_R), Voice, Music, Ambience. A limiter on Master keeps
	# a pile-up of loud sounds from clipping.
	for n in ["SFX", "SFX_L", "SFX_R", "Voice", "Music", "Ambience"]:
		if AudioServer.get_bus_index(n) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			AudioServer.set_bus_send(i, &"SFX" if n.begins_with("SFX_") else &"Master")
	for side in [["SFX_L", -0.5], ["SFX_R", 0.5]]:
		var i := AudioServer.get_bus_index(side[0])
		if AudioServer.get_bus_effect_count(i) == 0:
			var pan := AudioEffectPanner.new()
			pan.pan = side[1]
			AudioServer.add_bus_effect(i, pan)
	if AudioServer.get_bus_effect_count(0) == 0:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		lim.pre_gain_db = 0.0
		AudioServer.add_bus_effect(0, lim)


func _stream(name: String) -> AudioStream:
	if not _streams.has(name):
		_streams[name] = load(DIR + name + ".wav")
	return _streams[name]


## A silent player for a sound that runs round and round, from its end back to its
## start (leaving out `pad` samples at each end of the file).
func _loop_player(name: String, bus: StringName, pad := 0) -> AudioStreamPlayer:
	var s: AudioStreamWAV = _stream(name).duplicate()
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = pad
	s.loop_end = roundi(s.get_length() * s.mix_rate) - pad
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	return p


func _set_bus(bus: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_mute(i, linear <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.001)))


## Play one baked sound. `gain` is linear loudness (1 = as baked), `pan` -1..1.
func _play(name: String, gain := 1.0, pitch := 1.0, bus := "SFX", pan := 0.0) -> void:
	if gain <= 0.001:
		return
	var p := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % SFX_VOICES
	p.stream = _stream(name)
	p.volume_db = linear_to_db(gain)
	p.pitch_scale = pitch
	if bus == "SFX" and absf(pan) > 0.08:
		p.bus = &"SFX_L" if pan < 0.0 else &"SFX_R"
	else:
		p.bus = bus
	p.play()


func _vary(spread := 0.04) -> float:
	return 1.0 + randf_range(-spread, spread)


# ------------------------------------------------------------------ settings

## Browsers needed a click before sound could start; a PC game does not.
func unlock() -> void:
	pass


func apply_volumes() -> void:
	var v: Dictionary = Settings.values
	_set_bus("Master", v.master)
	_set_bus("SFX", v.sfx)
	_set_bus("Voice", v.voice)
	_set_bus("Music", v.music * 1.3)
	_set_bus("Ambience", v.sfx)


## Mute everything (for when the window is hidden).
func set_paused(paused: bool) -> void:
	AudioServer.set_bus_mute(0, paused or Settings.values.master <= 0.001)


# ------------------------------------------------------------------ horse

## surface: grass | dirt | wood | water | stone
func hoof(surface: String, power := 1.0, pan := 0.0) -> void:
	if not surface in ["grass", "dirt", "wood", "water", "stone"]:
		surface = "grass"
	_play("hoof_%s_%d" % [surface, randi() % 4], clampf(power, 0.25, 1.4), _vary(0.03), "SFX", pan)


func whinny() -> void:
	_play("whinny", 1.0, _vary(0.03))


func snort() -> void:
	_play("snort", 1.0, _vary())


func munch() -> void:
	_play("munch_%d" % (randi() % 2), 1.0, _vary())


func slurp() -> void:
	_play("slurp", 1.0, _vary())


# ------------------------------------------------------------------ impacts and world

func clank(power := 1.0) -> void:
	_play("clank_%d" % (randi() % 4), clampf(power, 0.15, 1.5), _vary(0.05))


## Steel turned aside by steel (a deflect). Pitch climbs with each one in a row.
func deflect(pitch := 1.0, gain := 1.0) -> void:
	_play("deflect_%d" % (randi() % 3), gain, pitch * _vary(0.03))


## Something has seen the squire (its "!" goes up).
func spotted() -> void:
	_play("spotted", 0.75, _vary(0.02))


## The red warning: something is coming that no guard will stop.
func perilous() -> void:
	_play("perilous", 0.9, 1.0)


func deathblow() -> void:
	_play("deathblow", 1.1, _vary(0.03))


func posture_break() -> void:
	_play("posture_break", 1.0, _vary(0.04))


## Soft armour rattle on every trot bounce.
func jingle(power := 1.0) -> void:
	_play("jingle_%d" % (randi() % 4), clampf(power, 0.0, 2.0), _vary(0.06))


func thud(power := 1.0) -> void:
	_play("thud", clampf(power, 0.0, 1.2), _vary())


func whoosh(power := 1.0) -> void:
	_play("whoosh", clampf(power, 0.0, 1.6), _vary())


func crack() -> void:
	_play("crack", 1.0, _vary())


func rustle() -> void:
	_play("rustle", 1.0, _vary(0.06))


## Small splashes are one quick slap; from about 0.9 up it is a whole horse going in.
func splash(power := 1.0) -> void:
	if power >= 0.9:
		_play("plunge_%d" % (randi() % 3), clampf(power * 0.85, 0.0, 1.3), _vary(0.05))
	else:
		_play("splash", clampf(power, 0.0, 1.4), _vary())


## One swimming stroke, or a leg pushed through deep water.
func slosh(power := 1.0, pan := 0.0) -> void:
	_play("slosh_%d" % (randi() % 4), clampf(power, 0.0, 1.5), _vary(0.07), "SFX", pan)


## A drop of water falling off a wet horse.
func drip(pan := 0.0) -> void:
	_play("drip_%d" % (randi() % 4), randf_range(0.6, 1.0), _vary(0.1), "SFX", pan)


## A fish landing; `gain` falls off with distance.
func plop(gain := 1.0) -> void:
	_play("plop", clampf(gain, 0.0, 1.0), _vary(0.08))


func squawk(pan := 0.0) -> void:
	_play("squawk_%d" % (randi() % 4), 1.0, _vary(0.06), "SFX", pan)


func cluck(pan := 0.0) -> void:
	_play("cluck_%d" % (randi() % 4), 1.0, _vary(0.08), "SFX", pan)


func creak() -> void:
	_play("creak", 1.0, _vary(0.05))


# ------------------------------------------------------------------ feedback and interface

func glory_up() -> void:
	_play("glory_up")


func glory_down() -> void:
	_play("glory_down")


func hurt() -> void:
	_play("hurt")


func checkpoint() -> void:
	_play("checkpoint")


func fanfare() -> void:
	_play("fanfare")


func fail_jingle() -> void:
	_play("fail_jingle")


func ui_move() -> void:
	_play("ui_move")


func ui_click() -> void:
	_play("ui_click")


func ui_back() -> void:
	_play("ui_back")


func ui_tick() -> void:
	_play("ui_tick")


## One syllable of gibberish speech. `seed_` keeps a line sounding consistent.
## who: knight | npc | bandit
func blip(who: String, seed_: float) -> void:
	var vary := fposmod(seed_ * 9301.0 + 49297.0, 233280.0) / 233280.0
	if who != "knight" and who != "bandit":
		who = "npc"
	_play("blip_%s_%d" % [who, clampi(int(vary * 8.0), 0, 7)], 1.0, 1.0, "Voice")


## Soft pop for the horse's own thoughts: no voice, just a tiny bubble.
func thought() -> void:
	_play("thought", 1.0, 1.0, "Voice")


# ------------------------------------------------------------------ ambience

func start_ambience() -> void:
	if _ambience_on:
		return
	_ambience_on = true
	_wind.play()
	_river.play(0.7)
	_rapids.play(1.9)
	_wind_target = 0.0
	_river_target = 0.0
	_rapids_target = 0.0


## nearness: 0 = far from the river, 1 = standing in it.
## rapids: 0 = an ordinary stretch, 1 = beside the white water, which roars over the babble.
func set_river(nearness: float, rapids := 0.0) -> void:
	nearness = clampf(nearness, 0.0, 1.0)
	rapids = clampf(rapids, 0.0, 1.0)
	_river_target = nearness * (1.0 - 0.45 * rapids)
	_rapids_target = nearness * rapids


## Wind gets louder the faster you gallop.
func set_wind(speed01: float) -> void:
	_wind_target = clampf(speed01, 0.0, 1.0)


## Call every frame while the world is running: now and then a bird sings.
func tick_ambience(dt: float) -> void:
	if not _ambience_on:
		return
	_bird_timer -= dt
	if _bird_timer <= 0.0:
		_bird_timer = 2.5 + randf() * 6.0
		var pan := randf() * 1.6 - 0.8
		var p := _voices[_next_voice]
		_play("bird_%d" % (randi() % 6), 1.0, randf_range(0.85, 1.25))
		p.bus = &"SFX_L" if pan < 0.0 else &"SFX_R"


# ------------------------------------------------------------------ music

## mood: calm | tense | triumph | silent. The new mood fades in over a few seconds
## while the old one fades out under it, so there is never a gap or a jolt.
func set_mood(mood: String) -> void:
	if _mood == mood:
		return
	_mood = mood
	if mood == "silent":
		_music_fade = MUSIC_FADE_OUT
	elif _music_heard:
		_music_fade = MUSIC_FADE
	else:
		_music_fade = MUSIC_FADE_FIRST
		_music_heard = true


func _now() -> float:
	return Time.get_ticks_usec() / 1000000.0


## Move every mood's loudness a step towards where it should be.
func _fade_music() -> void:
	# Timed by the clock on the wall, so a paused or slowed game fades the same.
	var now := _now()
	var step := clampf(now - _music_clock, 0.0, 0.1) / _music_fade
	_music_clock = now
	for mood in _music:
		var want := 1.0 if mood == _mood else 0.0
		var level: float = _music_level[mood]
		if level == want:
			continue
		var was_silent := level <= 0.0
		level = move_toward(level, want, step)
		_music_level[mood] = level
		# Equal-power curves: two moods crossing are together as loud as one alone.
		var fade_db := linear_to_db(maxf(sin(level * PI * 0.5), 0.0001))
		for p: AudioStreamPlayer in _music[mood]:
			p.volume_db = fade_db + float(_music_db[p])
			if level <= 0.0:
				# Hold its place: the mood carries on from here when it comes back.
				p.stream_paused = true
			elif was_silent:
				if p.stream_paused:
					p.stream_paused = false
				else:
					p.play()


func _process(dt: float) -> void:
	_time += dt
	_fade_music()
	if _ambience_on:
		var k := 1.0 - exp(-dt / 0.35)
		# The wind breathes slowly on its own.
		var wind := (0.21 + 0.3 * _wind_target) * (1.0 + 0.35 * sin(TAU * 0.13 * _time))
		_wind_gain += (wind - _wind_gain) * k
		_river_gain += (_river_target * 0.6 - _river_gain) * k
		_wind.volume_db = linear_to_db(maxf(_wind_gain, 0.0001))
		_rapids_gain += (_rapids_target * 0.7 - _rapids_gain) * k
		_river.volume_db = linear_to_db(maxf(_river_gain, 0.0001))
		_rapids.volume_db = linear_to_db(maxf(_rapids_gain, 0.0001))
