# Everything the river's surface needs that is not geometry: the noise texture the
# water shaders read (made here, in code: no picture files), the water material and
# its three quality levels.
# Use as:  const WaterM = preload("res://scripts/gfx/water.gd")
#
# The noise texture (128 x 128, tiles in both directions, with mipmaps):
#   R  soft cloudy noise                   (foam flecks, breaking-up of edges)
#   G  cell edges: 0 on the lines of a net (caustics on the riverbed, white water)
#   B  slope of R along U, 0.5 = level     (ripples: refraction, glints)
#   A  slope of R along V, 0.5 = level
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")

const NOISE_SIZE := 128

## The sun, as scripts/gfx/renderer.gd has it (SUN_DIR).
const SUN_DIR := Vector3(-0.4801, 0.7802, -0.4001)
const SKY_TOP := 0x3f86d6
const SKY_HORIZON := 0xd6ebf5

static var _noise: ImageTexture
static var _materials: Array = []  # [WeakRef to ShaderMaterial, kind]
static var _listening := false


static func _hash(ix: int, iy: int, seed_: int) -> float:
	var h := (ix * 374761393 + iy * 668265263 + seed_ * 1442695041) & 0xFFFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFFFFFF) / 4294967296.0


## Smooth noise that repeats every `period` cells, as a whole N x N grid at once.
static func _periodic_noise(n: int, period: int, seed_: int) -> PackedFloat32Array:
	var lattice := PackedFloat32Array()
	lattice.resize(period * period)
	for j in period:
		for i in period:
			lattice[j * period + i] = _hash(i, j, seed_)
	var out := PackedFloat32Array()
	out.resize(n * n)
	var k := float(period) / n
	for y in n:
		var fy := y * k
		var iy := int(fy)
		var ty := fy - iy
		ty = ty * ty * ty * (ty * (ty * 6.0 - 15.0) + 10.0)
		var r0 := (iy % period) * period
		var r1 := ((iy + 1) % period) * period
		for x in n:
			var fx := x * k
			var ix := int(fx)
			var tx := fx - ix
			tx = tx * tx * tx * (tx * (tx * 6.0 - 15.0) + 10.0)
			var x0 := ix % period
			var x1 := (ix + 1) % period
			out[y * n + x] = lerpf(lerpf(lattice[r0 + x0], lattice[r0 + x1], tx), lerpf(lattice[r1 + x0], lattice[r1 + x1], tx), ty)
	return out


## The texture all the water shaders share. Built once (about a tenth of a second).
static func noise_texture() -> ImageTexture:
	if _noise != null:
		return _noise
	var n := NOISE_SIZE
	# R: four octaves of smooth noise.
	var cloud := PackedFloat32Array()
	cloud.resize(n * n)
	cloud.fill(0.0)
	var amp := 0.5
	var total := 0.0
	for o in 4:
		var layer := _periodic_noise(n, 4 << o, 11 + o * 7)
		for i in n * n:
			cloud[i] += layer[i] * amp
		total += amp
		amp *= 0.5
	var lo := 1.0
	var hi := 0.0
	for i in n * n:
		cloud[i] /= total
		lo = minf(lo, cloud[i])
		hi = maxf(hi, cloud[i])
	for i in n * n:
		cloud[i] = (cloud[i] - lo) / (hi - lo)
	# G: distance to the nearest cell wall (second-nearest point minus nearest), wrapping round.
	var cells := 7
	var px := PackedFloat32Array()
	var pz := PackedFloat32Array()
	px.resize(cells * cells)
	pz.resize(cells * cells)
	for j in cells:
		for i in cells:
			px[j * cells + i] = i + 0.15 + 0.7 * _hash(i, j, 91)
			pz[j * cells + i] = j + 0.15 + 0.7 * _hash(i, j, 57)
	var net := PackedFloat32Array()
	net.resize(n * n)
	var ck := float(cells) / n
	for y in n:
		var fy := (y + 0.5) * ck
		var cy := int(fy)
		for x in n:
			var fx := (x + 0.5) * ck
			var cx := int(fx)
			var d1 := 9.0
			var d2 := 9.0
			for oy in range(-1, 2):
				var jy := cy + oy
				var wy := 0.0
				if jy < 0:
					jy += cells
					wy = -cells
				elif jy >= cells:
					jy -= cells
					wy = cells
				for ox in range(-1, 2):
					var jx := cx + ox
					var wx := 0.0
					if jx < 0:
						jx += cells
						wx = -cells
					elif jx >= cells:
						jx -= cells
						wx = cells
					var k := jy * cells + jx
					var dx := px[k] + wx - fx
					var dy := pz[k] + wy - fy
					var d := dx * dx + dy * dy
					if d < d1:
						d2 = d1
						d1 = d
					elif d < d2:
						d2 = d
			net[y * n + x] = clampf((sqrt(d2) - sqrt(d1)) * 1.6, 0.0, 1.0)
	var bytes := PackedByteArray()
	bytes.resize(n * n * 4)
	for y in n:
		var yu := ((y + 1) % n) * n
		var yd := ((y + n - 1) % n) * n
		var row := y * n
		for x in n:
			var i := row + x
			var gx := (cloud[row + (x + 1) % n] - cloud[row + (x + n - 1) % n]) * 4.0
			var gy := (cloud[yu + x] - cloud[yd + x]) * 4.0
			var o := i * 4
			bytes[o] = int(clampf(cloud[i], 0.0, 1.0) * 255.0)
			bytes[o + 1] = int(net[i] * 255.0)
			bytes[o + 2] = int(clampf(0.5 + gx, 0.0, 1.0) * 255.0)
			bytes[o + 3] = int(clampf(0.5 + gy, 0.0, 1.0) * 255.0)
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bytes)
	img.generate_mipmaps()
	_noise = ImageTexture.create_from_image(img)
	return _noise


## The river's surface. Follows the Quality setting by itself.
static func surface_material(water_level: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.set_shader_parameter("water_level", water_level)
	m.set_shader_parameter("time", 0.0)
	_common(m)
	_register(m, "surface")
	return m


## Foam, rings and wakes that lie on the water (see scripts/world/river.gd).
static func fx_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/water_fx.gdshader")
	m.set_shader_parameter("noise_tex", noise_texture())
	m.set_shader_parameter("time", 0.0)
	# Always drawn after the river itself.
	m.render_priority = 2
	return m


static func _common(m: ShaderMaterial) -> void:
	m.set_shader_parameter("noise_tex", noise_texture())
	m.set_shader_parameter("sun_dir", SUN_DIR)
	m.set_shader_parameter("sky_top", B.col(SKY_TOP))
	m.set_shader_parameter("sky_horizon", B.col(SKY_HORIZON))


static func _register(m: ShaderMaterial, kind: String) -> void:
	_materials.append([weakref(m), kind])
	_apply_one(m, kind)
	if not _listening:
		_listening = true
		Settings.on_change(_apply_quality)


static func _apply_one(m: ShaderMaterial, kind: String) -> void:
	var v: Dictionary = Settings.values
	var q: String = v.quality
	if kind == "surface":
		# Low: no copy of the screen is made, so nothing is refracted or mirrored.
		var path := "res://shaders/water_low.gdshader" if q == "low" else "res://shaders/water.gdshader"
		if m.shader == null or m.shader.resource_path != path:
			m.shader = load(path)
		m.set_shader_parameter("quality", 2 if q == "high" else (1 if q == "medium" else 0))
		m.set_shader_parameter("motion", 0.4 if v.reduce_motion else 1.0)


static func _apply_quality() -> void:
	var keep: Array = []
	for e: Array in _materials:
		var m = (e[0] as WeakRef).get_ref()
		if m != null:
			_apply_one(m, e[1])
			keep.append(e)
	_materials = keep
