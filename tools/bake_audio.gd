# Synthesises every sound in the game and writes it to res://audio/*.wav.
# Nothing is recorded: hooves, armour, whinnies, speech blips and ambience are built
# here from oscillators and filtered noise, and so is the score: slow ambient music,
# soft pads and a few long quiet notes, baked as long stereo loops (see "music" below).
#
# Run after changing a sound (then re-import so Godot picks the files up):
#   godot --headless --path . --script res://tools/bake_audio.gd
#   godot --headless --path . --import
# The music takes most of the time. Add `-- --skip-music` to leave it as it is while
# working on a sound, or `-- --only-music` to bake nothing else. test/music_test.tscn
# measures the result (levels, loop seams, spectrum, movement, mood changes).
extends SceneTree

const RATE := 44100
const OUT_DIR := "res://audio/"

## The music is dark and soft, with next to nothing above 4 kHz, so half the sample
## rate holds all of it and the files are half the size.
const MUSIC_RATE := 22050
## Samples in one cycle of a pad's wavetable.
const TAB := 2048
## Every music file holds its loop with this many samples in front of it (a copy of
## the loop's end) and as many after it (a copy of its start), and the game loops
## between the two (MUSIC_PAD in scripts/core/audio.gd). Without them every loop
## clicked each time round, as test/music_test.tscn showed: Godot plays a 22 kHz sound
## by smoothing between its samples, and at a loop point it reaches for the samples
## just outside the loop instead of the ones at its other end; and the first samples
## of a compressed (QOA) file come out slightly wrong, because the decoder has nothing
## behind them to go on. One QOA frame each side.
const MUSIC_PAD := 5120
## How many random numbers the old lute-and-drum score drew from `rng` (3 for each of
## its 114 plucked notes, 4410 for each of its 24 tambourine hits). The music has its
## own dice now; `rng` skips this many where the score used to be baked, so the water
## sounds that follow come out exactly as they always have.
const OLD_SCORE_DRAWS := 114 * 3 + 24 * 4410

var buf := PackedFloat32Array()
var rng := RandomNumberGenerator.new()
var report: Array[String] = []

## The music's own dice, left and right channel, and loop length in samples.
var mrng := RandomNumberGenerator.new()
var m_l := PackedFloat32Array()
var m_r := PackedFloat32Array()
var m_n := 0


func _init() -> void:
	rng.seed = 20261213
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var t0 := Time.get_ticks_msec()
	_bake_all()
	for line in report:
		print(line)
	print("baked %d sounds in %.1f s" % [report.size(), (Time.get_ticks_msec() - t0) / 1000.0])
	quit()


# ------------------------------------------------------------------ building blocks

func _begin() -> void:
	buf = PackedFloat32Array()


func _need(n: int) -> void:
	var old := buf.size()
	if n > old:
		buf.resize(n)
		for i in range(old, n):
			buf[i] = 0.0


## Biquad filter coefficients [b0, b1, b2, a1, a2] (already divided by a0).
## For lowpass/highpass `q` is resonance in dB, for bandpass it is the usual Q.
func _coefs(type: String, freq: float, q: float) -> PackedFloat64Array:
	var w0 := TAU * clampf(freq, 10.0, RATE * 0.49) / RATE
	var cs := cos(w0)
	var sn := sin(w0)
	var b0: float
	var b1: float
	var b2: float
	var alpha: float
	if type == "bandpass":
		alpha = sn / (2.0 * maxf(q, 0.0001))
		b0 = alpha
		b1 = 0.0
		b2 = -alpha
	else:
		alpha = sn / (2.0 * pow(10.0, q / 20.0))
		if type == "highpass":
			b0 = (1.0 + cs) / 2.0
			b1 = -(1.0 + cs)
			b2 = (1.0 + cs) / 2.0
		else:
			b0 = (1.0 - cs) / 2.0
			b1 = 1.0 - cs
			b2 = (1.0 - cs) / 2.0
	var a0 := 1.0 + alpha
	return PackedFloat64Array([b0 / a0, b1 / a0, b2 / a0, -2.0 * cs / a0, (1.0 - alpha) / a0])


## Attack-decay envelope: a quick linear rise to `peak`, then an exponential fall.
func _env(t: float, peak: float, attack: float, end: float) -> float:
	if t < attack:
		return 0.0001 + (peak - 0.0001) * t / attack
	if t < end:
		return peak * pow(0.0001 / peak, (t - attack) / (end - attack))
	return 0.0001


func _blep(t: float, dt: float) -> float:
	if t < dt:
		t /= dt
		return t + t - t * t - 1.0
	if t > 1.0 - dt:
		t = (t - 1.0) / dt
		return t * t + t + t + 1.0
	return 0.0


## One sample of an oscillator at phase p (0..1); dt = frequency / sample rate.
func _osc(type: String, p: float, dt: float) -> float:
	match type:
		"triangle":
			if p < 0.25:
				return 4.0 * p
			if p < 0.75:
				return 2.0 - 4.0 * p
			return 4.0 * p - 4.0
		"square":
			var v := 1.0 if p < 0.5 else -1.0
			v += _blep(p, dt)
			v -= _blep(fposmod(p + 0.5, 1.0), dt)
			return v
		"sawtooth":
			var q := fposmod(p + 0.5, 1.0)
			return 2.0 * q - 1.0 - _blep(q, dt)
	return sin(TAU * p)


## A burst of filtered noise.
## o: type (lowpass|highpass|bandpass), freq, freq_end, q, gain, attack, decay, delay
func noise(dur: float, o: Dictionary = {}) -> void:
	var type: String = o.get("type", "lowpass")
	var f0: float = o.get("freq", 800.0)
	var f1: float = o.get("freq_end", 0.0)
	var q: float = o.get("q", 0.8)
	var peak: float = o.get("gain", 0.3)
	var attack: float = o.get("attack", 0.004)
	var end: float = maxf(attack + 0.01, o.get("decay", dur))
	var start := int(float(o.get("delay", 0.0)) * RATE)
	var n := int((dur + 0.05) * RATE)
	_need(start + n)
	var c := _coefs(type, f0, q)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in n:
		var t := float(i) / RATE
		if f1 > 0.0 and i % 32 == 0:
			c = _coefs(type, f0 * pow(maxf(20.0, f1) / f0, minf(t / dur, 1.0)), q)
		var x := rng.randf() * 2.0 - 1.0
		var y := c[0] * x + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		buf[start + i] += y * _env(t, peak, attack, end)


## A pitched tone that can glide, wobble and be muffled.
## o: type (sine|square|sawtooth|triangle), f0, f1, dur, gain, attack, delay, vibrato, vib_rate, filter
func tone(o: Dictionary) -> void:
	var type: String = o.get("type", "sine")
	var f0: float = o.f0
	var f1: float = o.get("f1", 0.0)
	var dur: float = o.dur
	var peak: float = o.get("gain", 0.2)
	var attack: float = o.get("attack", 0.005)
	var vib: float = o.get("vibrato", 0.0)
	var vib_rate: float = o.get("vib_rate", 7.0)
	var filt: float = o.get("filter", 0.0)
	var start := int(float(o.get("delay", 0.0)) * RATE)
	var n := int((dur + 0.05) * RATE)
	_need(start + n)
	var c := _coefs("lowpass", filt if filt > 0.0 else 1000.0, 1.0)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := f0
		if f1 > 0.0:
			f = f0 * pow(maxf(20.0, f1) / f0, minf(t / dur, 1.0))
		if vib > 0.0:
			f += vib * sin(TAU * vib_rate * t)
		var dt := f / RATE
		phase += dt
		phase -= floor(phase)
		var x := _osc(type, phase, dt)
		if filt > 0.0:
			var y := c[0] * x + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
			x2 = x1
			x1 = x
			y2 = y1
			y1 = y
			x = y
		buf[start + i] += x * _env(t, peak, attack, dur)


## A plucked string (lute-ish): three partials through a filter that closes as it rings.
func pluck(freq: float, gain: float, delay: float, decay: float = 1.0) -> void:
	var start := int(delay * RATE)
	var n := int(0.6 * decay * RATE)
	_need(start + n)
	var f_a := freq * (1.0 + (rng.randf() - 0.5) * 0.003) / RATE
	var f_b := freq * 2.0 * (1.0 + (rng.randf() - 0.5) * 0.003) / RATE
	var f_c := freq * 3.01 * (1.0 + (rng.randf() - 0.5) * 0.003) / RATE
	var pa := 0.0
	var pb := 0.0
	var pc := 0.0
	var c := _coefs("lowpass", 3600.0, 1.0)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var close_t := 0.4 * decay
	var end := 0.55 * decay
	for i in n:
		var t := float(i) / RATE
		if i % 16 == 0:
			c = _coefs("lowpass", 3600.0 * pow(700.0 / 3600.0, minf(t / close_t, 1.0)), 1.0)
		pa += f_a
		pa -= floor(pa)
		pb += f_b
		pc += f_c
		var x := _osc("triangle", pa, f_a) + 0.35 * sin(TAU * pb) + 0.12 * sin(TAU * pc)
		var y := c[0] * x + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		buf[start + i] += y * _env(t, gain, 0.004, end)


func _peak() -> float:
	var m := 0.0
	for v in buf:
		m = maxf(m, absf(v))
	return m


func _scale(k: float) -> void:
	for i in buf.size():
		buf[i] *= k


## Trim silence off the end, fade the last few milliseconds, scale to `peak` (0..1,
## 0 = leave as is) and write res://audio/<name>.wav.
func _save(name: String, peak: float, trim := true) -> void:
	if trim:
		var last := buf.size() - 1
		var quiet := 0.002 * maxf(_peak(), 0.0001)
		while last > 0 and absf(buf[last]) < quiet:
			last -= 1
		buf.resize(mini(buf.size(), last + int(0.01 * RATE)))
		var fade := mini(int(0.006 * RATE), buf.size())
		for i in fade:
			buf[buf.size() - 1 - i] *= float(i) / fade
	var pk := _peak()
	if peak > 0.0 and pk > 0.0:
		_scale(peak / pk)
		pk = peak
	var sum := 0.0
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		var v := clampf(buf[i], -1.0, 1.0)
		sum += v * v
		data.encode_s16(i * 2, int(round(v * 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	var err := wav.save_to_wav(OUT_DIR + name + ".wav")
	var rms := sqrt(sum / maxi(1, buf.size()))
	report.append("%-18s %5.2f s  peak %6.1f dB  rms %6.1f dB%s" % [name, float(buf.size()) / RATE, linear_to_db(maxf(pk, 0.00001)), linear_to_db(maxf(rms, 0.00001)), "" if err == OK else "  SAVE ERROR %d" % err])


# ------------------------------------------------------------------ the sounds

func _bake_all() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--only-music"):
		_bake_music()
		return
	_bake_horse()
	_bake_world()
	_bake_feedback()
	_bake_voices()
	_bake_ambience()
	for i in OLD_SCORE_DRAWS:
		rng.randf()
	_bake_water()
	if not args.has("--skip-music"):
		_bake_music()
	_bake_combat()


func _bake_horse() -> void:
	# Hoofbeats: four slightly different ones per surface so a trot does not sound like a machine.
	for v in 4:
		var j := 0.9 + 0.2 * (v + 0.5) / 4.0
		_begin()
		tone({"f0": 92.0 * j, "f1": 52.0, "dur": 0.085, "gain": 0.3})
		noise(0.06, {"type": "lowpass", "freq": 520.0, "gain": 0.14})
		_save("hoof_grass_%d" % v, 0.5)
		_begin()
		tone({"f0": 105.0 * j, "f1": 58.0, "dur": 0.08, "gain": 0.34})
		noise(0.05, {"type": "bandpass", "freq": 1250.0 * j, "q": 1.6, "gain": 0.16})
		_save("hoof_dirt_%d" % v, 0.55)
		_begin()
		tone({"f0": 190.0 * j, "f1": 120.0, "dur": 0.09, "gain": 0.3})
		noise(0.06, {"type": "bandpass", "freq": 850.0 * j, "q": 5.0, "gain": 0.3})
		_save("hoof_wood_%d" % v, 0.6)
		_begin()
		noise(0.045, {"type": "bandpass", "freq": 2300.0 * j, "q": 3.0, "gain": 0.32})
		tone({"f0": 140.0, "f1": 90.0, "dur": 0.05, "gain": 0.16})
		_save("hoof_stone_%d" % v, 0.55)
		_begin()
		noise(0.22, {"type": "highpass", "freq": 1300.0, "gain": 0.2, "decay": 0.2})
		tone({"f0": 300.0 * j, "f1": 90.0, "dur": 0.12, "gain": 0.1})
		_save("hoof_water_%d" % v, 0.5)

	# Whinny: a sawtooth that climbs and falls, with a wobble that gets wilder.
	_begin()
	var n := int(1.25 * RATE)
	_need(n)
	var c := _coefs("bandpass", 1500.0, 1.1)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var phase := 0.0
	var lfo_phase := 0.0
	var f_pts := [[0.0, 520.0], [0.16, 1150.0], [0.45, 980.0], [0.8, 620.0], [1.15, 330.0], [9.0, 330.0]]
	for i in n:
		var t := float(i) / RATE
		var f := 330.0
		for k in f_pts.size() - 1:
			if t < f_pts[k + 1][0]:
				f = lerpf(f_pts[k][1], f_pts[k + 1][1], (t - f_pts[k][0]) / (f_pts[k + 1][0] - f_pts[k][0]))
				break
		var u := minf(t / 1.1, 1.0)
		lfo_phase += lerpf(11.0, 17.0, u) / RATE
		f += lerpf(30.0, 110.0, u) * sin(TAU * lfo_phase)
		var dt := f / RATE
		phase += dt
		phase -= floor(phase)
		var x := _osc("sawtooth", phase, dt)
		var y := c[0] * x + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		var g: float
		if t < 0.06:
			g = 0.3 * t / 0.06
		elif t < 0.7:
			g = 0.3
		elif t < 1.2:
			g = 0.26 * pow(0.0001 / 0.26, (t - 0.7) / 0.5)
		else:
			g = 0.0001
		buf[i] += y * g
	noise(1.1, {"type": "bandpass", "freq": 2600.0, "q": 0.7, "gain": 0.05, "attack": 0.05, "decay": 1.1})
	_save("whinny", 0.75)

	_begin()
	for i in 5:
		noise(0.05, {"type": "lowpass", "freq": 600.0 - i * 50.0, "gain": 0.2 - i * 0.03, "delay": i * 0.033})
	_save("snort", 0.45)

	for v in 2:
		_begin()
		for i in 4:
			noise(0.06, {"type": "bandpass", "freq": 1700.0 + rng.randf() * 900.0, "q": 2.0, "gain": 0.2, "delay": i * 0.17})
			tone({"f0": 150.0, "f1": 90.0, "dur": 0.05, "gain": 0.08, "delay": i * 0.17})
		_save("munch_%d" % v, 0.45)

	_begin()
	for i in 3:
		tone({"f0": 240.0 + i * 40.0, "f1": 520.0 + i * 60.0, "dur": 0.14, "gain": 0.07, "delay": i * 0.22})
	_save("slurp", 0.3)


func _clank(p: float, base: float) -> void:
	for part in [[1.0, 0.1, 0.3], [2.76, 0.07, 0.22], [5.4, 0.05, 0.16], [8.93, 0.03, 0.1]]:
		tone({"type": "square", "f0": base * part[0], "dur": part[2] * (0.6 + p * 0.5), "gain": part[1] * p, "filter": 7000.0})
	noise(0.05, {"type": "highpass", "freq": 3000.0, "gain": 0.12 * p})


func _bake_world() -> void:
	# Armour clanks: four bells of slightly different metal.
	for v in 4:
		_begin()
		_clank(1.0, 900.0 + 500.0 * (v + 0.5) / 4.0)
		_save("clank_%d" % v, 0.6)

	# Soft armour rattle on every trot bounce.
	for v in 4:
		_begin()
		tone({"type": "triangle", "f0": 2400.0 + 900.0 * (v + 0.5) / 4.0, "dur": 0.06, "gain": 0.018})
		noise(0.03, {"type": "highpass", "freq": 5000.0, "gain": 0.02})
		_save("jingle_%d" % v, 0.2)

	_begin()
	tone({"f0": 120.0, "f1": 40.0, "dur": 0.22, "gain": 0.5})
	noise(0.12, {"type": "lowpass", "freq": 300.0, "gain": 0.3})
	_save("thud", 0.8)

	_begin()
	noise(0.3, {"type": "bandpass", "freq": 500.0, "freq_end": 2600.0, "q": 1.2, "gain": 0.16, "attack": 0.1, "decay": 0.3})
	_save("whoosh", 0.45)

	_begin()
	noise(0.09, {"type": "bandpass", "freq": 1500.0, "q": 1.0, "gain": 0.45})
	tone({"type": "square", "f0": 240.0, "f1": 70.0, "dur": 0.14, "gain": 0.2, "filter": 1200.0})
	noise(0.25, {"type": "lowpass", "freq": 700.0, "gain": 0.2, "delay": 0.04})
	_save("crack", 0.85)

	_begin()
	noise(0.35, {"type": "highpass", "freq": 2400.0, "gain": 0.16, "attack": 0.03, "decay": 0.35})
	noise(0.2, {"type": "bandpass", "freq": 900.0, "gain": 0.12, "delay": 0.05})
	_save("rustle", 0.4)

	_begin()
	noise(0.5, {"type": "highpass", "freq": 900.0, "freq_end": 2500.0, "gain": 0.3, "attack": 0.01, "decay": 0.5})
	tone({"f0": 260.0, "f1": 70.0, "dur": 0.25, "gain": 0.2})
	_save("splash", 0.7)

	for v in 4:
		var f := 900.0 + 400.0 * (v + 0.5) / 4.0
		_begin()
		tone({"type": "sawtooth", "f0": f, "f1": f * 0.55, "dur": 0.16, "gain": 0.07, "vibrato": 90.0, "vib_rate": 30.0, "filter": 3500.0})
		tone({"type": "sawtooth", "f0": f * 1.2, "f1": f * 0.7, "dur": 0.12, "gain": 0.06, "vibrato": 80.0, "vib_rate": 34.0, "filter": 3500.0, "delay": 0.14})
		_save("squawk_%d" % v, 0.4)
		_begin()
		tone({"type": "triangle", "f0": 620.0 + 200.0 * (v + 0.5) / 4.0, "f1": 420.0, "dur": 0.06, "gain": 0.03})
		_save("cluck_%d" % v, 0.25)

	_begin()
	tone({"type": "sawtooth", "f0": 110.0, "f1": 150.0, "dur": 0.5, "gain": 0.03, "vibrato": 12.0, "vib_rate": 5.0, "filter": 700.0})
	_save("creak", 0.25)


func _bake_feedback() -> void:
	_begin()
	var notes := [587.3, 740.0, 880.0, 1174.7]
	for i in notes.size():
		pluck(notes[i], 0.14, i * 0.075, 0.9)
	_save("glory_up", 0.5)

	_begin()
	tone({"type": "sawtooth", "f0": 311.0, "f1": 277.0, "dur": 0.3, "gain": 0.07, "filter": 900.0})
	tone({"type": "sawtooth", "f0": 277.0, "f1": 208.0, "dur": 0.55, "gain": 0.07, "filter": 800.0, "delay": 0.28, "vibrato": 6.0, "vib_rate": 5.0})
	_save("glory_down", 0.38)

	_begin()
	_clank(1.3, 1150.0)
	tone({"f0": 120.0, "f1": 40.0, "dur": 0.22, "gain": 0.5 * 0.7})
	noise(0.12, {"type": "lowpass", "freq": 300.0, "gain": 0.3 * 0.7})
	_save("hurt", 0.9)

	_begin()
	var cp := [440.0, 554.4, 659.3]
	for i in cp.size():
		pluck(cp[i], 0.12, i * 0.11, 1.2)
	_save("checkpoint", 0.5)

	_begin()
	for s in [[392.0, 0.0], [392.0, 0.16], [392.0, 0.32], [523.3, 0.5], [659.3, 0.75], [784.0, 1.0]]:
		var dur := 1.1 if s[1] == 1.0 else 0.22
		tone({"type": "sawtooth", "f0": s[0], "dur": dur, "gain": 0.09, "filter": 2200.0, "delay": s[1], "attack": 0.02})
		tone({"type": "square", "f0": s[0] / 2.0, "dur": dur, "gain": 0.04, "filter": 1400.0, "delay": s[1], "attack": 0.02})
	_save("fanfare", 0.7)

	_begin()
	for s in [[392.0, 0.0], [370.0, 0.22], [349.2, 0.44], [293.7, 0.7]]:
		var last: bool = s[1] == 0.7
		tone({"type": "triangle", "f0": s[0], "dur": 0.9 if last else 0.25, "gain": 0.12, "delay": s[1], "vibrato": 8.0 if last else 0.0})
	_save("fail_jingle", 0.5)

	_begin()
	tone({"type": "triangle", "f0": 620.0, "dur": 0.05, "gain": 0.05})
	_save("ui_move", 0.25)

	_begin()
	pluck(587.3, 0.1, 0.0, 0.5)
	pluck(880.0, 0.08, 0.05, 0.5)
	_save("ui_click", 0.35)

	_begin()
	pluck(440.0, 0.09, 0.0, 0.5)
	pluck(330.0, 0.08, 0.05, 0.5)
	_save("ui_back", 0.3)

	_begin()
	tone({"type": "triangle", "f0": 880.0, "dur": 0.03, "gain": 0.04})
	_save("ui_tick", 0.22)


func _bake_voices() -> void:
	# One syllable of gibberish per file; the game strings them together as text appears.
	for v in 8:
		var vary := (v + 0.5) / 8.0
		_begin()
		var f := 118.0 + vary * 62.0
		tone({"type": "sawtooth", "f0": f, "f1": f * 0.94, "dur": 0.075, "gain": 0.085, "filter": 700.0 + vary * 900.0})
		_save("blip_knight_%d" % v, 0.42)
		_begin()
		f = 92.0 + vary * 40.0
		tone({"type": "square", "f0": f, "f1": f * 0.9, "dur": 0.07, "gain": 0.05, "filter": 600.0 + vary * 500.0})
		_save("blip_bandit_%d" % v, 0.32)
		_begin()
		f = 230.0 + vary * 120.0
		tone({"type": "triangle", "f0": f, "f1": f * 1.04, "dur": 0.06, "gain": 0.07})
		_save("blip_npc_%d" % v, 0.32)

	# Soft pop for the horse's own thoughts: no voice, just a tiny bubble.
	_begin()
	tone({"f0": 520.0, "f1": 780.0, "dur": 0.07, "gain": 0.035})
	_save("thought", 0.25)


func _loop(name: String, type: String, freq: float, q: float, seconds: float, peak: float) -> void:
	var n := int(seconds * RATE)
	var fade := int(0.6 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var c := _coefs(type, freq, q)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	# Run the filter in before recording, so the loop does not start with a thump.
	for i in range(-2000, n + fade):
		var x := rng.randf() * 2.0 - 1.0
		var y := c[0] * x + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		if i >= 0:
			raw[i] = y
	# Cross-fade the tail into the head so it loops without a seam.
	buf = PackedFloat32Array()
	buf.resize(n)
	for i in n:
		if i < fade:
			var u := float(i) / fade
			buf[i] = raw[i] * sqrt(u) + raw[n + i] * sqrt(1.0 - u)
		else:
			buf[i] = raw[i]
	_save(name, peak, false)


func _bake_ambience() -> void:
	_loop("wind_loop", "lowpass", 420.0, 1.0, 7.0, 0.9)
	# The river used to be baked here as plain hiss. It is made in _bake_water() now; these
	# are the random numbers the old one used up, so the birds and the score that follow
	# come out exactly as they always have.
	for i in 2000 + int(6.0 * RATE) + int(0.6 * RATE):
		rng.randf()
	# Bird phrases: a few quick chirps.
	for v in 6:
		_begin()
		var base := 2400.0 + rng.randf() * 1800.0
		var count := 2 + (v % 4)
		for i in count:
			tone({"f0": base * (1.0 + (i % 2) * 0.12), "f1": base * (1.18 - (i % 2) * 0.2), "dur": 0.09, "gain": 0.03, "delay": i * 0.13})
		_save("bird_%d" % v, 0.25)


# ------------------------------------------------------------------ water

## Noise through one filter, `n` samples long, that runs from its end back into its
## start without a seam. Scaled so its average loudness (RMS) is 1.
func _bed(n: int, type: String, freq: float, q: float) -> PackedFloat32Array:
	var fade := int(0.6 * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var c := _coefs(type, freq, q)
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in range(-2000, n + fade):
		var x := rng.randf() * 2.0 - 1.0
		var y := c[0] * x + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		if i >= 0:
			raw[i] = y
	var out := PackedFloat32Array()
	out.resize(n)
	var sum := 0.0
	for i in n:
		var v := raw[i]
		if i < fade:
			var u := float(i) / fade
			v = raw[i] * sqrt(u) + raw[n + i] * sqrt(1.0 - u)
		out[i] = v
		sum += v * v
	var k := 1.0 / maxf(sqrt(sum / n), 0.000001)
	for i in n:
		out[i] *= k
	return out


## One bubble: a short sine that chirps upward and dies away, which is most of what a
## brook is made of. `wrap` > 0 folds it round the end of a loop that many samples long.
func _bubble(at: float, freq: float, rise: float, dur: float, gain: float, wrap := 0) -> void:
	var start := int(at * RATE)
	var n := maxi(8, int(dur * RATE))
	if wrap == 0:
		_need(start + n)
	var phase := 0.0
	for i in n:
		var u := float(i) / n
		phase += freq * (1.0 + (rise - 1.0) * u) / RATE
		var k := start + i
		if wrap > 0:
			k %= wrap
		buf[k] += sin(TAU * phase) * gain * minf(u / 0.08, 1.0) * (1.0 - u) * (1.0 - u)


## Running water that loops: layers of filtered noise that each swell and sink at their
## own pace, with bubbles scattered over the top in little gurgling runs.
## layers: [type, freq, q, loudness, swells per loop, swell depth]
func _stream_loop(name: String, seconds: float, peak: float, layers: Array, bubbles: int, f_lo: float, f_hi: float, bubble_gain: float) -> void:
	var n := int(seconds * RATE)
	_begin()
	_need(n)
	for layer in layers:
		var bed := _bed(n, layer[0], layer[1], layer[2])
		var gain: float = layer[3]
		var cycles: float = layer[4]
		var depth: float = layer[5]
		var ph := rng.randf() * TAU
		for i in n:
			var u := float(i) / n
			# Whole numbers of swells per loop, so the swell loops too.
			var m := 1.0 + depth * sin(TAU * cycles * u + ph) + depth * 0.5 * sin(TAU * (cycles * 2.0 + 1.0) * u + ph * 1.7)
			buf[i] += bed[i] * gain * m
	var done := 0
	while done < bubbles:
		var at := rng.randf() * seconds
		var base := f_lo * pow(f_hi / f_lo, rng.randf())
		for j in 1 + rng.randi() % 5:
			_bubble(at, base * (0.8 + 0.5 * rng.randf()), 1.1 + 0.5 * rng.randf(), 0.018 + 0.05 * rng.randf(), bubble_gain * (0.3 + 0.7 * rng.randf()), n)
			at += 0.02 + 0.05 * rng.randf()
			done += 1
	_save(name, peak, false)


## The posture fight: deflect, the perilous warning, deathblow, a broken posture, being
## spotted. Baked last (add new ones at the very end),
## with their own seed, so nothing above changes when these do.
func _bake_combat() -> void:
	rng.seed = 7041
	# Deflect: a bright ring of steel on steel, a hiss of sparks, and the weight behind it.
	for v in 3:
		_begin()
		var base := 1650.0 + 260.0 * v
		for part in [[1.0, 0.11, 0.55], [1.51, 0.08, 0.5], [2.33, 0.06, 0.42], [3.07, 0.045, 0.34], [4.12, 0.03, 0.26]]:
			tone({"type": "sine", "f0": base * part[0], "dur": part[2], "gain": part[1], "vibrato": 3.0, "vib_rate": 9.0})
		tone({"type": "square", "f0": base * 0.5, "dur": 0.08, "gain": 0.05, "filter": 5000.0})
		noise(0.07, {"type": "highpass", "freq": 4200.0, "gain": 0.26})
		noise(0.22, {"type": "bandpass", "freq": 6500.0, "freq_end": 3000.0, "q": 1.5, "gain": 0.07, "delay": 0.02})
		tone({"f0": 150.0, "f1": 70.0, "dur": 0.12, "gain": 0.25})
		_save("deflect_%d" % v, 0.75)
	# The warning: a low gong and a rising rasp, with a hard bright edge on top.
	_begin()
	tone({"type": "sine", "f0": 98.0, "f1": 90.0, "dur": 1.1, "gain": 0.32})
	tone({"type": "sine", "f0": 196.0, "f1": 182.0, "dur": 0.8, "gain": 0.12})
	tone({"type": "triangle", "f0": 1318.5, "dur": 0.55, "gain": 0.06, "vibrato": 12.0, "vib_rate": 11.0})
	tone({"type": "sawtooth", "f0": 220.0, "f1": 440.0, "dur": 0.32, "gain": 0.06, "filter": 1600.0})
	noise(0.35, {"type": "bandpass", "freq": 600.0, "freq_end": 3200.0, "q": 2.0, "gain": 0.12, "attack": 0.18, "decay": 0.35})
	_save("perilous", 0.7)
	# Deathblow: a dark, heavy hit, a metallic undertone, and the air going out of something.
	_begin()
	tone({"f0": 90.0, "f1": 32.0, "dur": 0.5, "gain": 0.6})
	noise(0.2, {"type": "lowpass", "freq": 420.0, "gain": 0.45})
	_clank(0.8, 520.0)
	noise(0.6, {"type": "bandpass", "freq": 900.0, "freq_end": 240.0, "q": 0.9, "gain": 0.1, "attack": 0.05, "decay": 0.6, "delay": 0.08})
	_save("deathblow", 0.9)
	# Posture broken: a crack, a stagger of low notes.
	_begin()
	noise(0.08, {"type": "bandpass", "freq": 1300.0, "q": 1.1, "gain": 0.5})
	_clank(0.6, 700.0)
	tone({"type": "sawtooth", "f0": 180.0, "f1": 95.0, "dur": 0.4, "gain": 0.1, "filter": 900.0, "delay": 0.03})
	tone({"f0": 110.0, "f1": 50.0, "dur": 0.3, "gain": 0.35})
	_save("posture_break", 0.8)
	# Spotted: something has seen the squire. A soft knock, two quick rising plucks and a
	# thin shimmer over them; short and low-key, it should prick the ears, not make them jump.
	_begin()
	tone({"f0": 130.0, "f1": 78.0, "dur": 0.16, "gain": 0.4})
	noise(0.05, {"type": "bandpass", "freq": 1800.0, "q": 1.2, "gain": 0.1})
	pluck(659.3, 0.32, 0.0, 0.7)
	pluck(987.8, 0.38, 0.075, 0.9)
	tone({"type": "triangle", "f0": 1975.5, "dur": 0.3, "gain": 0.025, "delay": 0.075, "vibrato": 8.0, "vib_rate": 10.0})
	_save("spotted", 0.5)


func _bake_water() -> void:
	# The ordinary river: a soft wash with a lot of small bubbling in it.
	_stream_loop("river_loop", 8.0, 0.9, [
		["bandpass", 750.0, 0.45, 0.1, 3.0, 0.22],
		["bandpass", 2600.0, 0.6, 0.045, 5.0, 0.3],
		["lowpass", 260.0, 0.0, 0.05, 2.0, 0.3],
	], 620, 380.0, 2100.0, 0.2)
	# White water: mostly roar, a rumble under it, and bigger, lower bubbles.
	_stream_loop("rapids_loop", 7.0, 0.9, [
		["lowpass", 1500.0, 0.0, 0.16, 5.0, 0.16],
		["bandpass", 3000.0, 0.5, 0.1, 9.0, 0.2],
		["lowpass", 150.0, 0.0, 0.12, 3.0, 0.3],
	], 520, 240.0, 1100.0, 0.13)

	# A horse (and a knight) arriving in deep water all at once.
	for v in 3:
		var j := 0.9 + 0.1 * v
		_begin()
		tone({"f0": 170.0 * j, "f1": 45.0, "dur": 0.3, "gain": 0.34})
		noise(0.16, {"type": "lowpass", "freq": 900.0, "gain": 0.3})
		# The sheet of water going up...
		noise(0.9, {"type": "bandpass", "freq": 1400.0 * j, "freq_end": 3800.0, "q": 0.7, "gain": 0.3, "attack": 0.03, "decay": 0.9})
		# ...and coming down again as rain.
		noise(0.7, {"type": "highpass", "freq": 3500.0, "gain": 0.12, "attack": 0.12, "decay": 0.7, "delay": 0.1})
		for i in 9 + v * 2:
			_bubble(0.22 + rng.randf() * 0.75, 500.0 + rng.randf() * 1500.0, 1.2 + rng.randf() * 0.5, 0.02 + rng.randf() * 0.04, 0.05 + 0.07 * rng.randf())
		_save("plunge_%d" % v, 0.8)

	# One swimming stroke, or a leg pushing through water up to the knee.
	for v in 4:
		var j := 0.88 + 0.08 * v
		_begin()
		noise(0.34, {"type": "bandpass", "freq": 500.0 * j, "freq_end": 1500.0 * j, "q": 0.9, "gain": 0.2, "attack": 0.07, "decay": 0.34})
		noise(0.2, {"type": "highpass", "freq": 2600.0, "gain": 0.06, "attack": 0.05, "decay": 0.2, "delay": 0.08})
		for i in 3:
			_bubble(0.1 + rng.randf() * 0.22, 420.0 + rng.randf() * 700.0, 1.3, 0.03 + rng.randf() * 0.03, 0.05)
		_save("slosh_%d" % v, 0.42)

	# Water running off a wet horse, a drop at a time.
	for v in 4:
		var f := 1000.0 + 260.0 * v
		_begin()
		_bubble(0.0, f, 1.45, 0.035, 0.2)
		_bubble(0.05 + 0.01 * v, f * 1.3, 1.3, 0.022, 0.07)
		_save("drip_%d" % v, 0.16)

	# A fish going back in.
	_begin()
	tone({"f0": 420.0, "f1": 190.0, "dur": 0.07, "gain": 0.2})
	_bubble(0.06, 620.0, 1.6, 0.06, 0.16)
	_bubble(0.13, 900.0, 1.4, 0.035, 0.07)
	noise(0.12, {"type": "highpass", "freq": 2500.0, "gain": 0.05, "decay": 0.12})
	_save("plop", 0.35)


# ------------------------------------------------------------------ music
#
# Ambient, and meant to stay out of the way: no drums, no tune to follow, nothing
# bright. Each mood is two or three stereo loops of different lengths that the game
# plays together (scripts/core/audio.gd), so the layers drift against each other and
# the whole never comes round the same way twice:
#   calm     D major, a chord every 16 s     pad 80 s, soft notes 61 s, high glow 37 s
#   tense    D with a flat second above it   drone 40 s (swelling 48 times a minute), veil 29 s
#   triumph  D major, a chord every 12 s     pad 48 s, rising bells 31 s
# The layers of a mood only use notes that sound well over every one of its chords, so
# it does not matter where they meet. Every note is added "round the corner" (what runs
# off the end of a loop carries on at its start) and the filter and reverb are run in
# over the loop's own tail first, so a loop meets itself without a seam.
# Pitches are in semitones above the D over middle C.

func _hz(semi: float) -> float:
	return 293.665 * pow(2.0, semi / 12.0)


func _m_begin(seconds: float) -> void:
	m_n = int(round(seconds * MUSIC_RATE))
	m_l = PackedFloat32Array()
	m_l.resize(m_n)
	m_l.fill(0.0)
	m_r = PackedFloat32Array()
	m_r.resize(m_n)
	m_r.fill(0.0)


## One cycle of a soft tone built from a few harmonics (`amps`: how strong each is).
## There is no sawtooth edge in it, so it cannot buzz.
func _wavetable(amps: Array) -> PackedFloat32Array:
	var tab := PackedFloat32Array()
	tab.resize(TAB + 1)
	var sum := 0.0
	for i in TAB:
		var v := 0.0
		for h in amps.size():
			v += amps[h] * sin(TAU * (h + 1) * i / TAB + 0.7 * h * h)
		tab[i] = v
		sum += v * v
	var k := 0.7071 / sqrt(sum / TAB)
	for i in TAB:
		tab[i] *= k
	tab[TAB] = tab[0]
	return tab


## One long pad note: the same tone twice, `cents` flat on the left and as much sharp
## on the right, so it beats slowly from side to side. It rises and falls over `fade`
## seconds and swells a little on its own while it holds.
func _pad_note(tab: PackedFloat32Array, freq: float, at: float, dur: float, fade: float, gain: float, pan: float, cents: float) -> void:
	var l := m_l
	var r := m_r
	var loop := m_n
	var n := int(dur * MUSIC_RATE)
	var nf := maxi(64, int(minf(fade, dur * 0.5) * MUSIC_RATE))
	var size := float(TAB)
	var da := freq * pow(2.0, -cents / 1200.0) * size / MUSIC_RATE
	var db := freq * pow(2.0, cents / 1200.0) * size / MUSIC_RATE
	var pa := mrng.randf() * size
	var pb := mrng.randf() * size
	var ua := (clampf(pan - 0.45, -1.0, 1.0) + 1.0) * PI / 4.0
	var ub := (clampf(pan + 0.45, -1.0, 1.0) + 1.0) * PI / 4.0
	var la := cos(ua)
	var ra := sin(ua)
	var lb := cos(ub)
	var rb := sin(ub)
	var swell_rate := 0.06 + 0.1 * mrng.randf()
	var swell_phase := mrng.randf() * TAU
	var e := 0.0
	var de := 0.0
	var k := posmod(int(round(at * MUSIC_RATE)), loop)
	for i in n:
		if (i & 63) == 0:
			# The loudness is worked out 64 samples ahead and glides there.
			var j := i + 64
			var target := gain * (1.0 + 0.16 * sin(TAU * swell_rate * j / MUSIC_RATE + swell_phase))
			if j < nf:
				target *= 0.5 - 0.5 * cos(PI * j / nf)
			elif j > n - nf:
				target *= 0.5 - 0.5 * cos(PI * maxf(0.0, n - j) / nf)
			de = (target - e) / 64.0
		e += de
		pa += da
		if pa >= size:
			pa -= size
		var ia := int(pa)
		var va := tab[ia]
		va += (tab[ia + 1] - va) * (pa - ia)
		pb += db
		if pb >= size:
			pb -= size
		var ib := int(pb)
		var vb := tab[ib]
		vb += (tab[ib + 1] - vb) * (pb - ib)
		l[k] += e * (va * la + vb * lb)
		r[k] += e * (va * ra + vb * rb)
		k += 1
		if k == loop:
			k = 0


## One soft struck note with a long tail, somewhere between a felt piano and a small
## bell: the fundamental twice, a hair apart and leaning to either side, and two
## quieter overtones that die away sooner. The start is rounded off, so it does not
## click or knock. `decay` is the time it takes to fade to nothing.
func _soft_note(freq: float, at: float, gain: float, pan: float, decay: float, bright: float) -> void:
	var l := m_l
	var r := m_r
	var loop := m_n
	var n := int(decay * 1.2 * MUSIC_RATE)
	var na := int((0.014 + 2.2 / freq) * MUSIC_RATE)
	var nt := n / 5
	var w := TAU * freq / MUSIC_RATE
	var wa := w * 0.9991
	var wb := w * 1.0009
	var w2 := w * 2.002
	var w3 := w * 3.007
	var k1 := pow(0.001, 1.0 / (decay * MUSIC_RATE))
	var k2 := pow(0.001, 1.0 / (decay * 0.5 * MUSIC_RATE))
	var k3 := pow(0.001, 1.0 / (decay * 0.3 * MUSIC_RATE))
	var e1 := gain
	var e2 := gain * 0.2 * bright
	var e3 := gain * 0.06 * bright
	var u := (clampf(pan, -1.0, 1.0) + 1.0) * PI / 4.0
	var pl := cos(u) * 1.4142
	var pr := sin(u) * 1.4142
	var k := posmod(int(round(at * MUSIC_RATE)), loop)
	for i in n:
		var shape := 1.0
		if i < na:
			shape = 0.5 - 0.5 * cos(PI * i / na)
		elif i > n - nt:
			shape = 0.5 - 0.5 * cos(PI * (n - i) / nt)
		var a := sin(wa * i) * e1
		var b := sin(wb * i) * e1
		var o := sin(w2 * i) * e2 + sin(w3 * i) * e3
		l[k] += shape * (0.75 * a + 0.25 * b + o) * pl
		r[k] += shape * (0.25 * a + 0.75 * b + o) * pr
		e1 *= k1
		e2 *= k2
		e3 *= k3
		k += 1
		if k == loop:
			k = 0


## Slow chords, `slot` seconds each, melting into one another over about `fade`
## seconds; the voices of a chord come in at slightly different moments. Low notes
## (below the F under middle C) use the `low` tone and sit in the middle.
func _m_chords(chords: Array, slot: float, fade: float, low: PackedFloat32Array, high: PackedFloat32Array, low_gain: float, high_gain: float) -> void:
	for c in chords.size():
		# A chord of many notes is no louder than a chord of few.
		var even := sqrt(5.0 / chords[c].size())
		for semi in chords[c]:
			var f := fade * (0.85 + 0.3 * mrng.randf())
			var at := c * slot - fade * 0.5 + (mrng.randf() - 0.5) * fade * 0.4
			if semi < -9:
				_pad_note(low, _hz(semi), at, slot + fade, f, low_gain * even, (mrng.randf() - 0.5) * 0.3, 3.0)
			else:
				_pad_note(high, _hz(semi), at, slot + fade, f, high_gain * even * (0.7 + 0.3 * mrng.randf()), (mrng.randf() - 0.5) * 1.1, 5.0 + 3.0 * mrng.randf())


## A handful of soft notes. score: [seconds, semitone, loudness]. Each one comes back
## twice, quieter, duller and on the other side, `echo` seconds apart (0 = no echo).
func _m_notes(score: Array, decay: float, bright: float, echo: float) -> void:
	for s in score:
		var pan := (mrng.randf() - 0.5) * 1.2
		_soft_note(_hz(s[1]), s[0], s[2], pan, decay, bright)
		if echo > 0.0:
			_soft_note(_hz(s[1]), s[0] + echo, s[2] * 0.36, -pan, decay * 0.9, bright * 0.6)
			_soft_note(_hz(s[1]), s[0] + echo * 2.0, s[2] * 0.14, pan * 0.5, decay * 0.8, bright * 0.4)


## A gentle lowpass over the whole loop whose cutoff wanders between `lo` and `hi` Hz,
## opening and closing `c1` and `c2` times per loop (whole numbers, so it loops too).
func _m_sweep(lo: float, hi: float, c1: int, c2: int) -> void:
	var l := m_l
	var r := m_r
	var n := m_n
	var ph1 := mrng.randf() * TAU
	var ph2 := mrng.randf() * TAU
	var ratio := hi / lo
	var k := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	for i in range(-8192, n):
		var j := i if i >= 0 else i + n
		if (j & 63) == 0 or k == 0.0:
			var u := float(j) / n
			var s := 0.5 + 0.33 * sin(TAU * c1 * u + ph1) + 0.17 * sin(TAU * c2 * u + ph2)
			k = 1.0 - exp(-TAU * lo * pow(ratio, s) / MUSIC_RATE)
		a1 += (l[j] - a1) * k
		a2 += (a1 - a2) * k
		b1 += (r[j] - b1) * k
		b2 += (b1 - b2) * k
		if i >= 0:
			l[j] = a2
			r[j] = b2


## Make the whole loop swell and sink `per_minute` times a minute (rounded to a whole
## number of swells per loop): a slow pulse with no beat in it.
func _m_throb(per_minute: float, depth: float) -> void:
	var cycles := roundf(per_minute / 60.0 * m_n / MUSIC_RATE)
	for i in m_n:
		var p := 0.5 + 0.5 * cos(TAU * cycles * i / m_n)
		var g := 1.0 - depth + depth * p * p
		m_l[i] *= g
		m_r[i] *= g


## Reverb: eight delay lines feeding back into one another (so the echoes multiply
## until they are a smooth tail), each losing its top a little on every pass, which
## keeps the tail warm. `rt` = seconds for the tail to die away, `wet` = how loud the
## tail is beside the dry sound, `damp` = Hz above which it dies sooner.
func _m_reverb(wet: float, rt: float, damp: float) -> void:
	var l := m_l
	var r := m_r
	var n := m_n
	var n0 := 661
	var n1 := 829
	var n2 := 997
	var n3 := 1163
	var n4 := 1327
	var n5 := 1489
	var n6 := 1657
	var n7 := 1831
	var d0 := PackedFloat32Array()
	var d1 := PackedFloat32Array()
	var d2 := PackedFloat32Array()
	var d3 := PackedFloat32Array()
	var d4 := PackedFloat32Array()
	var d5 := PackedFloat32Array()
	var d6 := PackedFloat32Array()
	var d7 := PackedFloat32Array()
	var lines := [[d0, n0], [d1, n1], [d2, n2], [d3, n3], [d4, n4], [d5, n5], [d6, n6], [d7, n7]]
	for line in lines:
		line[0].resize(line[1])
		line[0].fill(0.0)
	var per := -3.0 / (rt * MUSIC_RATE)
	var g0 := pow(10.0, per * n0)
	var g1 := pow(10.0, per * n1)
	var g2 := pow(10.0, per * n2)
	var g3 := pow(10.0, per * n3)
	var g4 := pow(10.0, per * n4)
	var g5 := pow(10.0, per * n5)
	var g6 := pow(10.0, per * n6)
	var g7 := pow(10.0, per * n7)
	var dk := 1.0 - exp(-TAU * damp / MUSIC_RATE)
	var h := 1.0 / sqrt(8.0)
	# Scaled so that `wet` is the loudness of the tail beside a steady dry sound.
	var gm := pow(10.0, per * 1244.0)
	var wk := wet * sqrt((1.0 - gm * gm) / 4.0)
	var p0 := 0
	var p1 := 0
	var p2 := 0
	var p3 := 0
	var p4 := 0
	var p5 := 0
	var p6 := 0
	var p7 := 0
	var s0 := 0.0
	var s1 := 0.0
	var s2 := 0.0
	var s3 := 0.0
	var s4 := 0.0
	var s5 := 0.0
	var s6 := 0.0
	var s7 := 0.0
	# Run in over the end of the loop first, so the tail of the end is already ringing
	# when the loop starts.
	var lead := mini(n, int(rt * 1.6 * MUSIC_RATE))
	for i in range(-lead, n):
		var j := i if i >= 0 else i + n
		var xl := l[j]
		var xr := r[j]
		var a0 := d0[p0]
		var a1 := d1[p1]
		var a2 := d2[p2]
		var a3 := d3[p3]
		var a4 := d4[p4]
		var a5 := d5[p5]
		var a6 := d6[p6]
		var a7 := d7[p7]
		if i >= 0:
			l[j] = xl + (a0 - a2 + a4 - a6) * wk
			r[j] = xr + (a1 - a3 + a5 - a7) * wk
		s0 += (a0 * g0 - s0) * dk
		s1 += (a1 * g1 - s1) * dk
		s2 += (a2 * g2 - s2) * dk
		s3 += (a3 * g3 - s3) * dk
		s4 += (a4 * g4 - s4) * dk
		s5 += (a5 * g5 - s5) * dk
		s6 += (a6 * g6 - s6) * dk
		s7 += (a7 * g7 - s7) * dk
		var b0 := s0 + s1
		var b1 := s0 - s1
		var b2 := s2 + s3
		var b3 := s2 - s3
		var b4 := s4 + s5
		var b5 := s4 - s5
		var b6 := s6 + s7
		var b7 := s6 - s7
		var c0 := b0 + b2
		var c1 := b1 + b3
		var c2 := b0 - b2
		var c3 := b1 - b3
		var c4 := b4 + b6
		var c5 := b5 + b7
		var c6 := b4 - b6
		var c7 := b5 - b7
		d0[p0] = xl + (c0 + c4) * h
		d1[p1] = xr + (c1 + c5) * h
		d2[p2] = xl + (c2 + c6) * h
		d3[p3] = xr + (c3 + c7) * h
		d4[p4] = xl + (c0 - c4) * h
		d5[p5] = xr + (c1 - c5) * h
		d6[p6] = xl + (c2 - c6) * h
		d7[p7] = xr + (c3 - c7) * h
		p0 += 1
		if p0 == n0:
			p0 = 0
		p1 += 1
		if p1 == n1:
			p1 = 0
		p2 += 1
		if p2 == n2:
			p2 = 0
		p3 += 1
		if p3 == n3:
			p3 = 0
		p4 += 1
		if p4 == n4:
			p4 = 0
		p5 += 1
		if p5 == n5:
			p5 = 0
		p6 += 1
		if p6 == n6:
			p6 = 0
		p7 += 1
		if p7 == n7:
			p7 = 0


## Scale the loop so its loudest sample is `peak` and write res://audio/<name>.wav
## (16-bit stereo): the loop, with the end of it again in front and the start of it
## again behind (see MUSIC_PAD). The game sets how loud each layer plays.
func _m_save(name: String, peak: float) -> void:
	var top := 0.0
	for i in m_n:
		top = maxf(top, maxf(absf(m_l[i]), absf(m_r[i])))
	var k := peak / maxf(top, 0.000001)
	var sum := 0.0
	var data := PackedByteArray()
	data.resize((m_n + 2 * MUSIC_PAD) * 4)
	for i in m_n + 2 * MUSIC_PAD:
		var j := posmod(i - MUSIC_PAD, m_n)
		var a := m_l[j] * k
		var b := m_r[j] * k
		if i >= MUSIC_PAD and i < MUSIC_PAD + m_n:
			sum += a * a + b * b
		data.encode_s16(i * 4, int(round(a * 32767.0)))
		data.encode_s16(i * 4 + 2, int(round(b * 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MUSIC_RATE
	wav.stereo = true
	wav.data = data
	var err := wav.save_to_wav(OUT_DIR + name + ".wav")
	var rms := sqrt(sum / maxi(1, m_n * 2))
	report.append("%-18s %5.1f s  peak %6.1f dB  rms %6.1f dB  stereo %d Hz%s" % [name, float(m_n) / MUSIC_RATE, linear_to_db(peak), linear_to_db(maxf(rms, 0.00001)), MUSIC_RATE, "" if err == OK else "  SAVE ERROR %d" % err])


func _bake_music() -> void:
	mrng.seed = 20261217
	var low := _wavetable([1.0, 0.45, 0.2, 0.08])
	var warm := _wavetable([1.0, 0.5, 0.28, 0.14, 0.08, 0.04])
	var open := _wavetable([1.0, 0.6, 0.4, 0.26, 0.17, 0.11, 0.07, 0.04])
	var glass := _wavetable([1.0, 0.1, 0.03])

	# ---- calm: D add9, B minor 7, G major 7, E minor 9, A sus4. No C sharp anywhere,
	# so D E F# A B fit over all five.
	_m_begin(80.0)
	_m_chords([
		[-24, -17, -12, -5, 2, 4],
		[-15, -8, -5, 0, 4],
		[-19, -12, -7, -3, 4, 7],
		[-22, -15, -7, 0, 4],
		[-17, -10, -5, 0, 2],
	], 16.0, 6.0, low, warm, 0.6, 1.0)
	_m_sweep(700.0, 2200.0, 2, 5)
	_m_reverb(0.55, 4.5, 2600.0)
	_m_save("music_calm_pad", 0.5)

	# A note every four or five seconds, in twos and threes with long gaps between.
	_m_begin(61.0)
	_m_notes([
		[2.0, 7, 0.8], [4.2, 16, 0.6], [6.6, 14, 0.7],
		[13.0, 12, 0.9],
		[19.5, 9, 0.7], [21.4, 7, 0.8],
		[28.0, 14, 0.7], [30.3, 16, 0.6], [32.8, 19, 0.45],
		[40.0, 12, 0.85],
		[46.5, 4, 0.9], [48.4, 7, 0.75], [50.6, 9, 0.7],
		[56.0, 14, 0.65],
	], 6.0, 1.25, 0.9)
	_m_reverb(0.9, 6.0, 3000.0)
	_m_save("music_calm_notes", 0.5)

	# High, glassy notes that come and go: D, E and A only.
	_m_begin(37.0)
	_pad_note(glass, _hz(7), 1.0, 11.0, 5.0, 1.0, -0.3, 4.0)
	_pad_note(glass, _hz(14), 9.0, 12.0, 5.0, 0.8, 0.35, 5.0)
	_pad_note(glass, _hz(12), 19.0, 12.0, 5.0, 0.9, -0.1, 4.0)
	_pad_note(glass, _hz(19), 27.0, 12.0, 5.5, 0.5, 0.25, 5.0)
	_m_reverb(0.8, 6.0, 3000.0)
	_m_save("music_calm_glow", 0.5)

	# ---- tense: a low D and A that will not settle (the D keeps leaning up to E flat,
	# the A up to B flat), swelling slowly like breathing. The upper octave is there so
	# that it can still be heard on small speakers, which have no bass.
	_m_begin(40.0)
	_m_chords([
		[-24, -17, -12, -5],
		[-24, -17, -11, -5],
		[-24, -16, -12, -4],
		[-24, -17, -11, -5],
	], 10.0, 5.0, warm, warm, 0.8, 0.7)
	_m_sweep(420.0, 1100.0, 1, 3)
	_m_throb(48.0, 0.3)
	_m_reverb(0.5, 5.0, 1500.0)
	_m_save("music_tense_drone", 0.5)

	# Above it, notes a semitone or a tritone apart fading in and out, and three low
	# soft notes.
	_m_begin(29.0)
	_pad_note(glass, _hz(-5), 1.0, 11.0, 4.5, 1.0, -0.3, 5.0)
	_pad_note(glass, _hz(-4), 3.5, 9.0, 4.0, 0.7, 0.3, 5.0)
	_pad_note(glass, _hz(0), 13.0, 10.0, 4.5, 0.8, 0.2, 5.0)
	_pad_note(glass, _hz(6), 15.5, 8.0, 3.5, 0.5, -0.4, 6.0)
	_pad_note(glass, _hz(1), 22.0, 9.0, 4.0, 0.7, 0.0, 5.0)
	_m_notes([[7.0, -12, 0.9], [19.5, -11, 0.8], [26.0, -17, 0.9]], 7.0, 0.6, 0.0)
	_m_reverb(0.9, 7.0, 2000.0)
	_m_save("music_tense_veil", 0.5)

	# ---- triumph: the calm chords set higher and wider, with more light in them:
	# D add9, G 6/9, B minor 7, A sus4.
	_m_begin(48.0)
	_m_chords([
		[-24, -12, -5, 0, 4, 7, 14],
		[-19, -12, -3, 0, 2, 7, 12],
		[-15, -8, -3, 0, 4, 7, 16],
		[-17, -10, -5, 0, 2, 7, 14],
	], 12.0, 5.0, low, open, 0.6, 1.0)
	_m_sweep(900.0, 3200.0, 2, 3)
	_m_reverb(0.6, 5.0, 3500.0)
	_m_save("music_triumph_pad", 0.5)

	# Three slow climbs of soft bells.
	_m_begin(31.0)
	_m_notes([
		[1.0, 0, 0.8], [2.4, 4, 0.75], [3.8, 7, 0.75], [5.2, 12, 0.8],
		[11.0, 2, 0.75], [12.4, 7, 0.7], [13.8, 9, 0.7], [15.2, 14, 0.7], [16.6, 16, 0.6],
		[22.0, 4, 0.8], [23.4, 7, 0.7], [24.8, 12, 0.75], [26.2, 19, 0.5],
	], 5.5, 1.5, 0.7)
	_m_reverb(0.8, 6.0, 4000.0)
	_m_save("music_triumph_bells", 0.5)
