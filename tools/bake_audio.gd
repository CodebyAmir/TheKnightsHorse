# Synthesises every sound in the game and writes it to res://audio/*.wav.
# Nothing is recorded: hooves, armour, whinnies, speech blips, ambience and the little
# lute-and-drum score are all built here from oscillators and filtered noise.
#
# Run after changing a sound (then re-import so Godot picks the files up):
#   godot --headless --path . --script res://tools/bake_audio.gd
#   godot --headless --path . --import
extends SceneTree

const RATE := 44100
const OUT_DIR := "res://audio/"

# D dorian, as semitone offsets from D.
const SCALE := [0, 2, 3, 5, 7, 9, 10]
const N = null
const CALM := [
	{"notes": [0, N, 2, 3, 4, N, 3, 2], "bass": 0},
	{"notes": [4, N, 4, 5, 4, 3, 2, N], "bass": 0},
	{"notes": [0, 2, 3, N, 4, 3, 2, 0], "bass": 0},
	{"notes": [7, N, 6, 4, 5, N, 4, N], "bass": -1},
	{"notes": [4, 5, 6, 7, 6, N, 4, N], "bass": 3},
	{"notes": [2, N, 0, N, -1, N, 0, N], "bass": 0},
	{"notes": [0, N, N, 4, N, N, 2, N], "bass": 0},
	{"notes": [3, 4, 3, 2, 0, N, N, N], "bass": -1},
]
const TENSE := [
	{"notes": [0, 0, 2, 0, 3, 0, 2, 0], "bass": 0},
	{"notes": [4, 4, 3, 4, 6, 4, 3, 2], "bass": 0},
	{"notes": [0, 0, 2, 0, 3, 0, 4, 6], "bass": -1},
	{"notes": [7, 6, 4, 6, 4, 3, 2, 0], "bass": 0},
]
const TRIUMPH := [
	{"notes": [0, 2, 4, N, 7, N, 4, 7], "bass": 0},
	{"notes": [9, N, 7, 4, 7, N, N, N], "bass": 3},
]
## Silence before the downbeat of every baked bar, so the game can start a bar a
## little early and line it up exactly.
const BAR_LEAD := 0.05

var buf := PackedFloat32Array()
var rng := RandomNumberGenerator.new()
var report: Array[String] = []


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


func _degree_freq(deg: int, octave: int = 0) -> float:
	var idx := posmod(deg, SCALE.size())
	var oct := int(floor(float(deg) / SCALE.size())) + octave
	return 293.66 * pow(2.0, (SCALE[idx] + oct * 12) / 12.0)


# ------------------------------------------------------------------ the sounds

func _bake_all() -> void:
	_bake_horse()
	_bake_world()
	_bake_feedback()
	_bake_voices()
	_bake_ambience()
	_bake_music()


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
	_loop("river_loop", "bandpass", 1100.0, 0.5, 6.0, 0.9)
	# Bird phrases: a few quick chirps.
	for v in 6:
		_begin()
		var base := 2400.0 + rng.randf() * 1800.0
		var count := 2 + (v % 4)
		for i in count:
			tone({"f0": base * (1.0 + (i % 2) * 0.12), "f1": base * (1.18 - (i % 2) * 0.2), "dur": 0.09, "gain": 0.03, "delay": i * 0.13})
		_save("bird_%d" % v, 0.25)


func _bar(mood: String, phrase: Dictionary, breath: bool) -> void:
	var bpm := 126.0 if mood == "tense" else (112.0 if mood == "triumph" else 92.0)
	var eighth := 60.0 / bpm / 2.0
	_begin()
	_need(int((BAR_LEAD + eighth * 8.0) * RATE))
	for s in 8:
		var delay := BAR_LEAD + s * eighth
		var swing := eighth * 0.12 if (s % 2 == 1 and mood == "calm") else 0.0
		var note = phrase.notes[s]
		if note != null and not breath:
			var accent := 1.0 if (s == 0 or s == 4) else 0.72
			pluck(_degree_freq(note), 0.16 * accent, delay + swing, 0.6 if mood == "tense" else 1.1)
		if s == 0:
			pluck(_degree_freq(phrase.bass, -2), 0.2, delay, 1.6)
		if s == 4:
			pluck(_degree_freq(phrase.bass + 4, -2), 0.13, delay, 1.4)
		# Frame drum.
		if s == 0 or s == 3 or (mood != "calm" and s == 6):
			tone({"f0": 118.0, "f1": 62.0, "dur": 0.2, "gain": 0.2 if s == 0 else 0.12, "delay": delay})
		# Tambourine when things heat up.
		if mood != "calm" and s % 2 == 1:
			noise(0.05, {"type": "highpass", "freq": 6000.0, "gain": 0.05, "delay": delay})


func _bake_music() -> void:
	# Bake every bar first, then scale them all by the same amount so the score keeps its balance.
	var bars := {}
	for i in CALM.size():
		_bar("calm", CALM[i], false)
		bars["music_calm_%d" % i] = buf
	# Every eighth bar of the calm score is a breath: just bass and drum.
	_bar("calm", CALM[5], true)
	bars["music_calm_breath"] = buf
	for i in TENSE.size():
		_bar("tense", TENSE[i], false)
		bars["music_tense_%d" % i] = buf
	for i in TRIUMPH.size():
		_bar("triumph", TRIUMPH[i], false)
		bars["music_triumph_%d" % i] = buf
	var top := 0.0
	for k in bars:
		buf = bars[k]
		top = maxf(top, _peak())
	# Push the level up and round off the loudest peaks (a gentle tape-like squash),
	# so the music has body without the drum hits clipping.
	var gain := 1.7 / top
	for k in bars:
		buf = bars[k]
		for i in buf.size():
			buf[i] = tanh(buf[i] * gain)
		# Keep the full ringing tail; only the level is fixed here.
		var fade := int(0.01 * RATE)
		for i in fade:
			buf[buf.size() - 1 - i] *= float(i) / fade
		_save(k, 0.0, false)
