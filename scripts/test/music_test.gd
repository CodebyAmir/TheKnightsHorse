# Music check, by measurement (nobody is listening when this runs):
#
#  1. The baked loops themselves (audio/music_*.wav): level, clipping, whether the end
#     of each loop runs into its start without a seam, where the energy sits in the
#     spectrum (no hiss, no buzz) and how much the sound moves over time.
#  2. Each mood as the game mixes it (the loops of a mood drifting against each other).
#  3. The game playing it: every loop crossing its loop point, and every change of
#     mood, recorded from the Master bus and searched for gaps and clicks.
#
#   godot --headless --path . --quit-after 60000 res://test/music_test.tscn -- --ephemeral
# Add --files-only to stop after part 2 (parts 1 and 2 need no time to pass). Without
# --headless it runs on the real sound card, at its sample rate; add --quiet then, or
# it plays every loop at full level.
extends Node

const FFT := 2048
## Band edges in Hz for the energy balance.
const BANDS := [200.0, 1000.0, 4000.0]
## Third-octave bands from 40 Hz up, for following how the sound changes.
const FINE_FROM := 40.0
const FINE := 25

var cap: AudioEffectCapture
var fails := 0
var checks := 0
## mood -> the quietest and loudest 100 ms (dB) of that mood mixed for three minutes.
var mix_lo := {}
var mix_hi := {}
var quiet := false

var _cos := PackedFloat64Array()
var _sin := PackedFloat64Array()
var _rev := PackedInt32Array()
var _hann := PackedFloat64Array()
var _re := PackedFloat64Array()
var _im := PackedFloat64Array()


func _ready() -> void:
	cap = AudioEffectCapture.new()
	cap.buffer_length = 2.0
	AudioServer.add_bus_effect(0, cap)
	# With a real sound card (not --headless) this plays out loud; --quiet mutes the
	# Master bus, which the recorder does not mind: it sits in front of the mute.
	quiet = OS.get_cmdline_user_args().has("--quiet")
	AudioServer.set_bus_mute(0, quiet)
	_fft_setup()
	var t0 := Time.get_ticks_msec()
	var loops := {}
	print("== 1. the baked loops ==")
	for mood in Audio.MUSIC:
		for name in Audio.MUSIC[mood]:
			var s := _load_wav("res://audio/%s.wav" % name, Audio.MUSIC_PAD)
			loops[name] = s
			_report_loop(name, s)
	print("\n== 2. each mood as the game mixes it (3 minutes, loops drifting) ==")
	for mood in Audio.MUSIC:
		_report_mix(mood, loops)
	print("(parts 1 and 2 took %.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if OS.get_cmdline_user_args().has("--files-only"):
		_finish()
		return
	await _play_test()
	_finish()


func _finish() -> void:
	print("\nMUSIC TEST: %d checks, %d failed" % [checks, fails])
	get_tree().quit(1 if fails > 0 else 0)


func _check(what: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("  %s %s%s" % ["ok  " if ok else "FAIL", what, "" if detail == "" else "  (" + detail + ")"])


func _db(x: float) -> float:
	return linear_to_db(maxf(x, 0.0000001))


# ------------------------------------------------------------------ reading and measuring

## A WAV file as floats: {l, r, n, rate, clipped, pad_ok}. `pad` samples are left off
## each end; pad_ok says whether they were copies of the loop's end and of its start,
## as they should be.
func _load_wav(path: String, pad := 0) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	var channels := bytes.decode_u16(22)
	var rate := bytes.decode_u32(24)
	var at := 12
	while bytes.slice(at, at + 4).get_string_from_ascii() != "data":
		at += 8 + bytes.decode_u32(at + 4)
	var n := int(bytes.decode_u32(at + 4)) / (2 * channels) - 2 * pad
	at += 8
	var size := 2 * channels
	var pad_ok := bytes.slice(at, at + pad * size) == bytes.slice(at + n * size, at + (n + pad) * size) \
		and bytes.slice(at + (n + pad) * size, at + (n + 2 * pad) * size) == bytes.slice(at + pad * size, at + 2 * pad * size)
	at += pad * size
	var l := PackedFloat32Array()
	var r := PackedFloat32Array()
	l.resize(n)
	r.resize(n)
	var clipped := 0
	for i in n:
		var a := bytes.decode_s16(at + i * 2 * channels)
		var b := a if channels == 1 else bytes.decode_s16(at + i * 2 * channels + 2)
		if absi(a) >= 32767 or absi(b) >= 32767:
			clipped += 1
		l[i] = a / 32768.0
		r[i] = b / 32768.0
	return {"l": l, "r": r, "n": n, "rate": rate, "clipped": clipped, "pad_ok": pad_ok}


func _fft_setup() -> void:
	_cos.resize(FFT / 2)
	_sin.resize(FFT / 2)
	_rev.resize(FFT)
	_hann.resize(FFT)
	_re.resize(FFT)
	_im.resize(FFT)
	var bits := int(round(log(FFT) / log(2.0)))
	for i in FFT / 2:
		_cos[i] = cos(TAU * i / FFT)
		_sin[i] = sin(TAU * i / FFT)
	for i in FFT:
		var x := i
		var y := 0
		for b in bits:
			y = (y << 1) | (x & 1)
			x >>= 1
		_rev[i] = y
		_hann[i] = 0.5 - 0.5 * cos(TAU * i / FFT)


## Power in each frequency bin (0 .. FFT/2) of FFT samples of both channels starting
## at `start` (wrapping round the end, so a window can sit across the loop point),
## scaled so that the bins add up to the mean square of the samples (full scale = 1).
func _spectrum(s: Dictionary, start: int) -> PackedFloat64Array:
	var l: PackedFloat32Array = s.l
	var r: PackedFloat32Array = s.r
	var n: int = s.n
	var re := _re
	var im := _im
	# Left goes in as the real part and right as the imaginary part: one transform
	# then gives the energy of both.
	for i in FFT:
		var k := posmod(start + i, n)
		var j := _rev[i]
		re[j] = l[k] * _hann[i]
		im[j] = r[k] * _hann[i]
	var size := 2
	while size <= FFT:
		var half := size >> 1
		var step := FFT / size
		for first in range(0, FFT, size):
			var w := 0
			for a in range(first, first + half):
				var b := a + half
				var wr := _cos[w]
				var wi := -_sin[w]
				var tr := re[b] * wr - im[b] * wi
				var ti := re[b] * wi + im[b] * wr
				re[b] = re[a] - tr
				im[b] = im[a] - ti
				re[a] += tr
				im[a] += ti
				w += step
		size <<= 1
	var out := PackedFloat64Array()
	out.resize(FFT / 2)
	out[0] = 0.0
	var norm := 1.0 / (2.0 * FFT * 0.375 * FFT)
	for k in range(1, FFT / 2):
		var m := FFT - k
		out[k] = (re[k] * re[k] + im[k] * im[k] + re[m] * re[m] + im[m] * im[m]) * norm
	return out


## Fold a spectrum into [4 broad bands..., FINE third-octave bands..., A-weighted total].
func _fold(spec: PackedFloat64Array, rate: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(4 + FINE + 1)
	out.fill(0.0)
	var hz := rate / FFT
	for k in range(1, spec.size()):
		var f := k * hz
		var e := spec[k]
		var band := 3
		if f < BANDS[0]:
			band = 0
		elif f < BANDS[1]:
			band = 1
		elif f < BANDS[2]:
			band = 2
		out[band] += e
		var fine := clampi(int(floor(3.0 * log(f / FINE_FROM) / log(2.0))), 0, FINE - 1)
		out[4 + fine] += e
		# A-weighting: roughly how loud each frequency is to the ear at low volume.
		var f2 := f * f
		var ra := (148693636.0 * f2 * f2) / ((f2 + 424.36) * sqrt((f2 + 11599.29) * (f2 + 544496.41)) * (f2 + 148693636.0))
		out[4 + FINE] += e * ra * ra * 1.5849
	return out


## Everything measured about one stretch of sound.
func _measure(s: Dictionary) -> Dictionary:
	var l: PackedFloat32Array = s.l
	var r: PackedFloat32Array = s.r
	var n: int = s.n
	var rate := float(s.rate)
	var peak := 0.0
	var sum := 0.0
	var step_max := 0.0
	var bend_max := 0.0
	var sec := int(rate)
	var level := PackedFloat64Array()  # dB, one per second
	var acc := 0.0
	for i in n:
		var a := l[i]
		var b := r[i]
		peak = maxf(peak, maxf(absf(a), absf(b)))
		var e := a * a + b * b
		sum += e
		acc += e
		if i > 1:
			step_max = maxf(step_max, maxf(absf(a - l[i - 1]), absf(b - r[i - 1])))
			bend_max = maxf(bend_max, maxf(absf(a - 2.0 * l[i - 1] + l[i - 2]), absf(b - 2.0 * r[i - 1] + r[i - 2])))
		if i % sec == sec - 1:
			level.append(_db(sqrt(acc / (2.0 * sec))))
			acc = 0.0
	# Spectra: five windows a second, summed per second.
	var hop := sec / 5
	var total := PackedFloat64Array()
	total.resize(4 + FINE + 1)
	total.fill(0.0)
	var per_sec: Array[PackedFloat64Array] = []
	var cur := PackedFloat64Array()
	var w := 0
	while (w + 1) * hop <= n:
		var f := _fold(_spectrum(s, w * hop), rate)
		if w % 5 == 0:
			cur = PackedFloat64Array()
			cur.resize(f.size())
			cur.fill(0.0)
		for k in f.size():
			cur[k] += f[k]
			total[k] += f[k]
		if w % 5 == 4:
			per_sec.append(cur)
		w += 1
	var all := total[0] + total[1] + total[2] + total[3]
	# How the sound moves: the pitch centre of each second, and how long it ever stays put.
	var centre := PackedFloat64Array()
	var shape: Array[PackedFloat64Array] = []
	for f in per_sec:
		var top := 0.0
		var num := 0.0
		var den := 0.0
		for k in FINE:
			top = maxf(top, f[4 + k])
			num += f[4 + k] * (k + 0.5)
			den += f[4 + k]
		centre.append(FINE_FROM * pow(2.0, num / maxf(den, 1e-20) / 3.0))
		var d := PackedFloat64Array()
		for k in FINE:
			d.append(maxf(_db(sqrt(f[4 + k] / maxf(top, 1e-20))), -40.0))
		shape.append(d)
	var secs := mini(level.size(), shape.size())
	var still := 0
	var change := PackedFloat64Array()
	for a in secs:
		var b := a + 1
		while b < secs and absf(level[b] - level[a]) < 1.0 and _shape_diff(shape[a], shape[b]) < 1.0:
			b += 1
		still = maxi(still, b - a)
		if a + 1 < secs:
			change.append(_shape_diff(shape[a], shape[a + 1]))
	change.sort()
	var lv := level.duplicate()
	lv.sort()
	var ce := centre.duplicate()
	ce.sort()
	return {
		"peak": _db(peak), "rms": _db(sqrt(sum / (2.0 * n))),
		"dba": _db(sqrt(total[4 + FINE] / maxf(all, 1e-20))) + _db(sqrt(sum / (2.0 * n))),
		"share": [total[0] / all, total[1] / all, total[2] / all, total[3] / all],
		"step_max": step_max, "bend_max": bend_max,
		"level_lo": lv[0], "level_hi": lv[lv.size() - 1],
		"centre_lo": ce[0], "centre_hi": ce[ce.size() - 1],
		"still": still, "change": change[change.size() / 2] if change.size() > 0 else 0.0,
	}


## How different two seconds sound: the average change, in dB, over the third-octave
## bands that matter in either of them.
func _shape_diff(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	var sum := 0.0
	var count := 0
	for k in a.size():
		if a[k] > -30.0 or b[k] > -30.0:
			sum += absf(a[k] - b[k])
			count += 1
	return sum / maxi(count, 1)


func _shares(m: Dictionary) -> String:
	return "below 200 Hz %4.1f%%  200-1000 Hz %4.1f%%  1-4 kHz %5.2f%%  above 4 kHz %7.4f%% (%.0f dB)" % [m.share[0] * 100.0, m.share[1] * 100.0, m.share[2] * 100.0, m.share[3] * 100.0, 10.0 * log(maxf(m.share[3], 1e-12)) / log(10.0)]


func _rms_of(s: Dictionary, from: int, count: int) -> float:
	var l: PackedFloat32Array = s.l
	var r: PackedFloat32Array = s.r
	var sum := 0.0
	for i in count:
		var k := posmod(from + i, s.n)
		sum += l[k] * l[k] + r[k] * r[k]
	return sqrt(sum / (2.0 * count))


## dB shape of a spectrum in third-octave bands, for comparing two windows.
func _window_shape(s: Dictionary, start: int) -> PackedFloat64Array:
	var f := _fold(_spectrum(s, start), float(s.rate))
	var top := 0.0
	for k in FINE:
		top = maxf(top, f[4 + k])
	var d := PackedFloat64Array()
	for k in FINE:
		d.append(maxf(_db(sqrt(f[4 + k] / maxf(top, 1e-20))), -40.0))
	return d


func _report_loop(name: String, s: Dictionary) -> void:
	var m := _measure(s)
	var l: PackedFloat32Array = s.l
	var r: PackedFloat32Array = s.r
	var n: int = s.n
	print("\n%s  %.1f s, %d Hz, %.2f MB" % [name, float(n) / s.rate, s.rate, n * 4 / 1048576.0])
	print("  level     peak %.1f dB  rms %.1f dB  (%.1f dBA)  samples at full scale: %d" % [m.peak, m.rms, m.dba, s.clipped])
	print("  spectrum  %s" % _shares(m))
	print("  movement  loudness per second from %.1f to %.1f dB, pitch centre from %.0f to %.0f Hz, typical change from one second to the next %.1f dB, longest stretch that stays the same %d s" % [m.level_lo, m.level_hi, m.centre_lo, m.centre_hi, m.change, m.still])
	_check("no clipping", s.clipped == 0 and m.peak < -0.1)
	_check("almost nothing above 4 kHz (under 0.1% of the energy)", m.share[3] < 0.001)
	_check("it keeps moving (never the same for 10 s)", m.still < 10, "%d s" % m.still)

	# The seam: the last sample runs into the first. Compare that step, and the bend
	# across it, with the biggest ones found anywhere else in the loop.
	var step := maxf(absf(l[0] - l[n - 1]), absf(r[0] - r[n - 1]))
	var bend := 0.0
	for c in [l, r]:
		bend = maxf(bend, absf(c[0] - 2.0 * c[n - 1] + c[n - 2]))
		bend = maxf(bend, absf(c[1] - 2.0 * c[0] + c[n - 1]))
	# Loudness of the 50 ms either side, against every other pair of neighbours.
	var win := int(s.rate * 0.05)
	var seam_rms := absf(_db(_rms_of(s, n - win, win)) - _db(_rms_of(s, 0, win)))
	var rms_typ := PackedFloat64Array()
	var prev := _rms_of(s, 0, win)
	var at := win
	while at + win <= n:
		var cur := _rms_of(s, at, win)
		rms_typ.append(absf(_db(cur) - _db(prev)))
		prev = cur
		at += win
	rms_typ.sort()
	# Spectrum of the 93 ms either side, against other neighbours, and the energy above
	# 4 kHz in a window sitting right across the seam (a click would show up there).
	var seam_spec := _shape_diff(_window_shape(s, n - FFT), _window_shape(s, 0))
	var spec_typ := PackedFloat64Array()
	var hiss_typ := PackedFloat64Array()
	var k := 0
	while (k + 2) * FFT <= n:
		spec_typ.append(_shape_diff(_window_shape(s, k * FFT), _window_shape(s, (k + 1) * FFT)))
		var f := _fold(_spectrum(s, k * FFT + FFT / 2), float(s.rate))
		hiss_typ.append(_db(sqrt(f[3])))
		k += 37
	spec_typ.sort()
	hiss_typ.sort()
	var across := _fold(_spectrum(s, n - FFT / 2), float(s.rate))
	var seam_hiss := _db(sqrt(across[3]))
	print("  seam      step %.5f (largest elsewhere %.5f)  bend %.5f (largest elsewhere %.5f)" % [step, m.step_max, bend, m.bend_max])
	print("            loudness 50 ms before/after differs %.2f dB (elsewhere: median %.2f, largest %.2f)" % [seam_rms, rms_typ[rms_typ.size() / 2], rms_typ[rms_typ.size() - 1]])
	print("            spectrum 93 ms before/after differs %.2f dB (elsewhere: median %.2f, largest %.2f)" % [seam_spec, spec_typ[spec_typ.size() / 2], spec_typ[spec_typ.size() - 1]])
	print("            level above 4 kHz in the window across it %.1f dB (elsewhere: median %.1f, largest %.1f)" % [seam_hiss, hiss_typ[hiss_typ.size() / 2], hiss_typ[hiss_typ.size() - 1]])
	_check("the loop has a copy of its end in front of it and of its start behind it", s.pad_ok)
	_check("seam: step and bend no larger than elsewhere", step <= m.step_max and bend <= m.bend_max)
	_check("seam: loudness and spectrum change no more than elsewhere", seam_rms <= rms_typ[rms_typ.size() - 1] and seam_spec <= spec_typ[spec_typ.size() - 1])
	_check("seam: no burst above 4 kHz", seam_hiss <= hiss_typ[hiss_typ.size() - 1] + 1.0)


func _report_mix(mood: String, loops: Dictionary) -> void:
	var rate: int = loops[Audio.MUSIC[mood].keys()[0]].rate
	var n := rate * 180
	var l := PackedFloat32Array()
	var r := PackedFloat32Array()
	l.resize(n)
	r.resize(n)
	l.fill(0.0)
	r.fill(0.0)
	for name in Audio.MUSIC[mood]:
		var s: Dictionary = loops[name]
		var g := db_to_linear(Audio.MUSIC[mood][name])
		var sl: PackedFloat32Array = s.l
		var sr: PackedFloat32Array = s.r
		var k := 0
		for i in n:
			l[i] += sl[k] * g
			r[i] += sr[k] * g
			k += 1
			if k == s.n:
				k = 0
	var mix := {"l": l, "r": r, "n": n, "rate": rate}
	var m := _measure(mix)
	var st := _stats(mix)
	mix_lo[mood] = st.lo
	mix_hi[mood] = st.hi
	print("\n%s  (%s)" % [mood, ", ".join(Audio.MUSIC[mood].keys().map(func(k): return "%s %+.0f dB" % [k, Audio.MUSIC[mood][k]]))])
	print("  level     peak %.1f dB  rms %.1f dB  (%.1f dBA), 100 ms windows from %.1f to %.1f dB, before the Music and Master volume" % [m.peak, m.rms, m.dba, st.lo, st.hi])
	print("  spectrum  %s" % _shares(m))
	print("  movement  loudness per second from %.1f to %.1f dB, pitch centre from %.0f to %.0f Hz, typical change from one second to the next %.1f dB, longest stretch that stays the same %d s" % [m.level_lo, m.level_hi, m.centre_lo, m.centre_hi, m.change, m.still])
	_check("%s: the loops together cannot clip, even with Music and Master at full" % mood, m.peak + linear_to_db(1.3) < 0.0, "peak %.1f dB at full volume" % (m.peak + linear_to_db(1.3)))
	_check("%s: almost nothing above 4 kHz" % mood, m.share[3] < 0.001)
	_check("%s: it keeps moving (never the same for 10 s)" % mood, m.still < 10, "%d s" % m.still)


# ------------------------------------------------------------------ the game playing it

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


## Record the final mix for a while. {l, r, n, rate}
func _record(seconds: float) -> Dictionary:
	var l := PackedFloat32Array()
	var r := PackedFloat32Array()
	cap.clear_buffer()
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		for f in cap.get_buffer(cap.get_frames_available()):
			l.append(f.x)
			r.append(f.y)
	return {"l": l, "r": r, "n": l.size(), "rate": int(AudioServer.get_mix_rate())}


## Of a recording: overall level, the quietest and loudest 100 ms, the largest step
## and bend between samples, and the loudest 6 ms of energy above 4 kHz.
func _stats(s: Dictionary, from := 0.0, to := 1e9) -> Dictionary:
	var l: PackedFloat32Array = s.l
	var r: PackedFloat32Array = s.r
	var a := clampi(int(from * s.rate), 2, s.n)
	var b := clampi(int(to * s.rate), a, s.n)
	var win := int(s.rate * 0.1)
	var sum := 0.0
	var acc := 0.0
	var lo := 1e9
	var hi := 0.0
	var step := 0.0
	var bend := 0.0
	# Crude highpass (the second difference) to catch clicks: smooth music has almost
	# nothing in it, a click has a lot.
	var edge := 0.0
	var edge_acc := 0.0
	var edge_win := int(s.rate * 0.006)
	for i in range(a, b):
		var x := l[i]
		var y := r[i]
		var e := x * x + y * y
		sum += e
		acc += e
		step = maxf(step, maxf(absf(x - l[i - 1]), absf(y - r[i - 1])))
		var bx := x - 2.0 * l[i - 1] + l[i - 2]
		var by := y - 2.0 * r[i - 1] + r[i - 2]
		bend = maxf(bend, maxf(absf(bx), absf(by)))
		edge_acc += bx * bx + by * by
		if (i - a) % edge_win == edge_win - 1:
			edge = maxf(edge, sqrt(edge_acc / (2.0 * edge_win)))
			edge_acc = 0.0
		if (i - a) % win == win - 1:
			var v := sqrt(acc / (2.0 * win))
			lo = minf(lo, v)
			hi = maxf(hi, v)
			acc = 0.0
	return {"rms": _db(sqrt(sum / maxf(2.0 * (b - a), 1.0))), "lo": _db(lo), "hi": _db(hi), "step": step, "bend": bend, "edge": _db(edge), "n": b - a}


func _line(label: String, st: Dictionary) -> void:
	print("  %-26s rms %6.1f dB   100 ms windows %6.1f .. %6.1f dB   largest step %.5f  bend %.5f  sharpest 6 ms %6.1f dB   (%d samples)" % [label, st.rms, st.lo, st.hi, st.step, st.bend, st.edge, st.n])


func _play_test() -> void:
	print("\n== 3. the game playing it (recorded from the Master bus at %d Hz, driver: %s) ==" % [int(AudioServer.get_mix_rate()), AudioServer.get_driver_name()])
	print("Music bus %.1f dB, Master %.1f dB" % [AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")), AudioServer.get_bus_volume_db(0)])

	# --- every loop across its loop point, on its own.
	Audio.set_mood("silent")
	await _wait(Audio.MUSIC_FADE_OUT + 0.5)
	print("\neach loop crossing its loop point (played alone at full level; the point falls 1.5 s into a 3 s recording)")
	var solo := AudioStreamPlayer.new()
	add_child(solo)
	for mood in Audio.MUSIC:
		for p: AudioStreamPlayer in Audio._music[mood]:
			var name: String = Audio.MUSIC[mood].keys()[Audio._music[mood].find(p)]
			var stream: AudioStreamWAV = p.stream
			var length := stream.get_length()
			solo.stream = stream
			solo.play(float(stream.loop_end) / stream.mix_rate - 1.5)
			var rec: Dictionary = await _record(3.0)
			var pos := solo.get_playback_position()
			solo.stop()
			# Skip the first 0.3 s (starting a sound in mid-wave is a click of its own).
			var around := _stats(rec, 1.2, 1.8)
			var before := _stats(rec, 0.3, 1.2)
			var after := _stats(rec, 1.8, 2.9)
			print("  %-20s at the loop point: step %.5f bend %.5f sharpest %6.1f dB | before: %.5f %.5f %6.1f dB | after: %.5f %.5f %6.1f dB | now at %.2f s of %.1f" % [name, around.step, around.bend, around.edge, before.step, before.bend, before.edge, after.step, after.bend, after.edge, pos, length])
			_check("%s loops (played on past its end)" % name, pos < 2.5 and stream.loop_begin == Audio.MUSIC_PAD and stream.loop_end == roundi(length * stream.mix_rate) - Audio.MUSIC_PAD, "position %.2f s, loop %d..%d" % [pos, stream.loop_begin, stream.loop_end])
			_check("%s: no click at the loop point" % name,
				around.step <= 2.0 * maxf(before.step, after.step) and around.bend <= 2.0 * maxf(before.bend, after.bend) and around.edge <= maxf(before.edge, after.edge) + 6.0)
			await _wait(0.2)
	solo.queue_free()

	# --- changing mood.
	# A cross-fade is judged against the two moods on their own: it must never be
	# quieter than the quietest 100 ms either has anywhere in three minutes (a gap),
	# nor more than 3 dB louder than the loudest (a jolt; two moods that share notes
	# can add up to 3 dB where they cross), and it must have no sample-to-sample
	# step, bend or burst of sharpness more than twice what the moods have when
	# playing steadily (a click).
	var to_mix := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")) + AudioServer.get_bus_volume_db(0)
	print("\nchanges of mood (cross-fade %.1f s, to silence %.1f s)" % [Audio.MUSIC_FADE, Audio.MUSIC_FADE_OUT])
	var steady := {}
	var prev := "silent"
	var plan := ["calm", "tense", "calm", "triumph", "tense", "triumph", "calm"]
	for mood in plan:
		Audio.set_mood(mood)
		var cross: Dictionary = await _record(Audio.MUSIC_FADE + 0.4)
		var hold: Dictionary = await _record(6.0)
		var st_cross := _stats(cross)
		var st_hold := _stats(hold)
		_line("%s -> %s" % [prev, mood], st_cross)
		_line("%s, steady" % mood, st_hold)
		if not steady.has(mood):
			steady[mood] = st_hold
			var m := _measure(hold)
			print("  %-26s as played: %s, level above 4 kHz %.1f dB" % ["", _shares(m), m.rms + 10.0 * log(maxf(m.share[3], 1e-12)) / log(10.0)])
			_check("%s as played: almost nothing above 4 kHz (compression and resampling add no hiss)" % mood, m.share[3] < 0.001)
		else:
			for k in ["step", "bend", "edge"]:
				steady[mood][k] = maxf(steady[mood][k], st_hold[k])
		_check("%s is playing alone afterwards" % mood, Audio._music_level[mood] == 1.0 and _others_silent(mood))
		if prev != "silent":
			var a: Dictionary = steady[prev]
			var b: Dictionary = steady[mood]
			var lo: float = minf(mix_lo[prev], mix_lo[mood]) + to_mix
			var hi: float = maxf(mix_hi[prev], mix_hi[mood]) + to_mix
			_check("%s -> %s: no gap" % [prev, mood], st_cross.lo >= lo - 1.0, "quietest 100 ms %.1f dB; quietest of either mood alone %.1f dB" % [st_cross.lo, lo])
			_check("%s -> %s: no jolt" % [prev, mood], st_cross.hi <= hi + 3.0, "loudest 100 ms %.1f dB; loudest of either mood alone %.1f dB" % [st_cross.hi, hi])
			_check("%s -> %s: no click" % [prev, mood],
				st_cross.step <= 2.0 * maxf(a.step, b.step) and st_cross.bend <= 2.0 * maxf(a.bend, b.bend) and st_cross.edge <= maxf(a.edge, b.edge) + 6.0)
		prev = mood

	# --- to silence and back.
	Audio.set_mood("silent")
	var out: Dictionary = await _record(Audio.MUSIC_FADE_OUT + 0.3)
	var hush: Dictionary = await _record(1.0)
	_line("calm -> silent", _stats(out))
	_line("silent", _stats(hush))
	var st_out := _stats(out)
	_check("calm -> silent: fades without a click", st_out.step <= 2.0 * steady.calm.step and st_out.edge <= steady.calm.edge + 6.0)
	_check("silent is silent", _stats(hush).rms < -90.0 and _others_silent("silent"), "%.1f dB" % _stats(hush).rms)
	var resume_at: float = Audio._music.calm[0].get_playback_position()
	Audio.set_mood("calm")
	var back: Dictionary = await _record(Audio.MUSIC_FADE + 0.4)
	var st_back := _stats(back)
	_line("silent -> calm", st_back)
	_check("silent -> calm: comes back without a click, from where it stopped", st_back.step <= 2.0 * steady.calm.step and st_back.edge <= steady.calm.edge + 6.0 and absf(Audio._music.calm[0].get_playback_position() - resume_at - (Audio.MUSIC_FADE + 0.4)) < 1.0,
		"pad was at %.1f s, now %.1f s" % [resume_at, Audio._music.calm[0].get_playback_position()])

	# --- changing its mind quickly, the way a fight that ends at once would.
	Audio.set_mood("tense")
	await _wait(0.4)
	Audio.set_mood("calm")
	await _wait(0.25)
	Audio.set_mood("triumph")
	await _wait(0.1)
	Audio.set_mood("silent")
	await _wait(0.05)
	Audio.set_mood("calm")
	var flurry: Dictionary = await _record(Audio.MUSIC_FADE + 0.6)
	var st_flurry := _stats(flurry)
	_line("five changes in 1 s", st_flurry)
	_check("quick changes: no click and calm is left playing alone", st_flurry.step <= 2.0 * maxf(steady.calm.step, steady.triumph.step) and st_flurry.edge <= maxf(steady.calm.edge, steady.triumph.edge) + 6.0 and Audio._music_level.calm == 1.0 and _others_silent("calm"))

	# --- the music slider and pausing.
	var music_bus := AudioServer.get_bus_index("Music")
	var keep: float = Settings.values.music
	Settings.set_value("music", 0.0)
	await _wait(0.3)
	var muted: Dictionary = await _record(0.6)
	_check("Music volume at 0 mutes the music", AudioServer.is_bus_mute(music_bus) and _stats(muted).rms < -90.0)
	Settings.set_value("music", keep)
	await _wait(0.3)
	var again: Dictionary = await _record(1.0)
	_check("and it comes back at the old level", not AudioServer.is_bus_mute(music_bus) and _stats(again).rms > steady.calm.lo - 6.0, "%.1f dB" % _stats(again).rms)
	get_tree().paused = true
	var paused: Dictionary = await _record(1.0)
	get_tree().paused = false
	_check("the music plays on while the game is paused", _stats(paused).rms > steady.calm.lo - 6.0, "%.1f dB" % _stats(paused).rms)
	# (The recorder sits on the Master bus, in front of its mute, so it cannot hear this one.)
	Audio.set_paused(true)
	var hidden := AudioServer.is_bus_mute(0)
	Audio.set_paused(false)
	_check("Audio.set_paused(true) mutes the Master bus, and (false) opens it again", hidden and not AudioServer.is_bus_mute(0))
	AudioServer.set_bus_mute(0, quiet)


func _others_silent(mood: String) -> bool:
	for m in Audio._music:
		for p: AudioStreamPlayer in Audio._music[m]:
			if m == mood:
				if p.stream_paused or not p.playing:
					return false
			elif not p.stream_paused and Audio._music_level[m] > 0.0:
				return false
	return true
