# Small maths toolbox shared by everything.
# Use as:  const M = preload("res://scripts/core/mathx.gd")
extends RefCounted

const MASK := 0xFFFFFFFF


static func clamp01(v: float) -> float:
	return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


static func inv_lerp(a: float, b: float, v: float) -> float:
	return clamp01((v - a) / (b - a))


static func sstep(a: float, b: float, x: float) -> float:
	var t := clamp01((x - a) / (b - a))
	return t * t * (3.0 - 2.0 * t)


## Frame-rate independent approach: higher lambda = snappier.
static func damp(cur: float, target: float, lambda: float, dt: float) -> float:
	return cur + (target - cur) * (1.0 - exp(-lambda * dt))


## Shortest signed difference from a to b, in radians (-PI..PI).
static func angle_diff(a: float, b: float) -> float:
	var d := fmod(b - a, TAU)
	if d > PI:
		d -= TAU
	if d < -PI:
		d += TAU
	return d


static func damp_angle(cur: float, target: float, lambda: float, dt: float) -> float:
	return cur + angle_diff(cur, target) * (1.0 - exp(-lambda * dt))


## Damped spring for secondary motion (tails, plumes, capes, camera).
class Spring:
	var x := 0.0
	var v := 0.0
	var stiffness := 120.0
	var damping := 14.0

	func _init(stiffness_ := 120.0, damping_ := 14.0, x_ := 0.0) -> void:
		stiffness = stiffness_
		damping = damping_
		x = x_

	func update(target: float, dt: float) -> float:
		# Semi-implicit Euler, sub-stepped so big frame times stay stable.
		var steps := 2 if dt > 1.0 / 90.0 else 1
		var h := dt / steps
		for i in steps:
			var a := (target - x) * stiffness - v * damping
			v += a * h
			x += v * h
		return x

	func kick(impulse: float) -> void:
		v += impulse


## Deterministic random generator so the world is the same every run.
## Call rng.f() for the next value in 0..1 (same sequence as the original mulberry32).
class Rng:
	var a := 0

	func _init(seed_: int = 1) -> void:
		a = seed_ & 0xFFFFFFFF

	func f() -> float:
		a = (a + 0x6d2b79f5) & 0xFFFFFFFF
		var t := a
		t = ((t ^ (t >> 15)) * (t | 1)) & 0xFFFFFFFF
		t = (t ^ (t + (((t ^ (t >> 7)) * (t | 61)) & 0xFFFFFFFF))) & 0xFFFFFFFF
		return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0

	## Random float in a..b.
	func rr(lo: float, hi: float) -> float:
		return lo + (hi - lo) * f()

	func pick(arr: Array):
		return arr[int(f() * arr.size()) % arr.size()]


static func rng(seed_: int = 1) -> Rng:
	return Rng.new(seed_)


## Random float in a..b from a seeded Rng.
static func rr(r: Rng, lo: float, hi: float) -> float:
	return lo + (hi - lo) * r.f()


## Pick from an array: seeded if an Rng is given, otherwise truly random.
static func pick(arr: Array, r: Rng = null):
	var u := r.f() if r else randf()
	return arr[int(u * arr.size()) % arr.size()]


static func _hash2(ix: int, iy: int) -> float:
	var h := ((ix * 374761393) + (iy * 668265263)) & MASK
	h = ((h ^ (h >> 13)) * 1274126177) & MASK
	return float((h ^ (h >> 16)) & MASK) / 4294967296.0


## Smooth value noise, 0..1.
static func noise2(x: float, y: float) -> float:
	var ix := int(floor(x))
	var iy := int(floor(y))
	var fx := x - ix
	var fy := y - iy
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var a := _hash2(ix, iy)
	var b := _hash2(ix + 1, iy)
	var c := _hash2(ix, iy + 1)
	var d := _hash2(ix + 1, iy + 1)
	return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)


## Fractal noise, roughly -1..1.
static func fbm(x: float, y: float, octaves: int = 4) -> float:
	var amp := 0.5
	var sum := 0.0
	var norm := 0.0
	for i in octaves:
		sum += (noise2(x, y) * 2.0 - 1.0) * amp
		norm += amp
		amp *= 0.5
		x = x * 2.03 + 17.1
		y = y * 2.03 - 9.7
	return sum / norm


static func dist2(ax: float, az: float, bx: float, bz: float) -> float:
	return sqrt((ax - bx) * (ax - bx) + (az - bz) * (az - bz))


static func hypot(a: float, b: float) -> float:
	return sqrt(a * a + b * b)


# Ease helpers for hand-timed animation beats.
static func ease_out(t: float) -> float:
	return 1.0 - (1.0 - t) * (1.0 - t)


static func ease_in(t: float) -> float:
	return t * t


static func ease_in_out(t: float) -> float:
	return 2.0 * t * t if t < 0.5 else 1.0 - pow(-2.0 * t + 2.0, 2.0) / 2.0


## 0 -> 1 -> 0 bump over t in 0..1
static func bump(t: float) -> float:
	return sin(clamp01(t) * PI)


## Window: ramps up between a..b, holds, ramps down between c..d.
static func windowed(t: float, a: float, b: float, c: float, d: float) -> float:
	return sstep(a, b, t) * (1.0 - sstep(c, d, t))
