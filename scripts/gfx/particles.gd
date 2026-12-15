# A small pooled particle system: dust, straw, feathers, splashes, spray, sparkles.
# Use as:  const ParticlesM = preload("res://scripts/gfx/particles.gd")
#          var particles = ParticlesM.Particles.new();  scene.add_child(particles.mesh)
extends RefCounted

const B = preload("res://scripts/gfx/build.gd")

const MAX := 900

# One instance in the MultiMesh buffer: 12 floats of transform (3 rows of 4), then 4 of colour.
const _STRIDE := 16
# Godot dislikes a scale of exactly 0, so dead particles shrink to (almost) nothing instead.
const _HIDE := 0.0001


# EmitOpts (the `o` Dictionary of Particles.emit):
#   count: int                 (required)
#   colors: Array of 0xRRGGBB  (required)
#   speed: [lo, hi]            Speed range in metres/second.          default [1, 3]
#   spread: float              0 = straight along `dir`, 1 = any direction.  default 1
#   dir: [x, y, z]                                                    default [0, 1, 0]
#   size: [lo, hi]                                                    default [0.06, 0.14]
#   life: [lo, hi]                                                    default [0.5, 1]
#   gravity: float                                                    default 6
#   drag: float                                                       default 1.5
#   radius: float              Random offset of the starting point.   default 0
#   flat: bool                 Flatten into flakes (feathers, leaves, straw).
#   glow: bool
class Particles:
	var mesh: MultiMeshInstance3D
	var _mm: MultiMesh
	var _buf := PackedFloat32Array()
	var _pos := PackedFloat32Array()
	var _vel := PackedFloat32Array()
	var _life := PackedFloat32Array()
	var _max_life := PackedFloat32Array()
	var _size := PackedFloat32Array()
	var _grav := PackedFloat32Array()
	var _drag := PackedFloat32Array()
	var _spin := PackedFloat32Array()
	var _flat := PackedByteArray()
	var _cursor := 0
	var _alive := 0

	func _init() -> void:
		_pos.resize(MAX * 3)
		_vel.resize(MAX * 3)
		_life.resize(MAX)
		_max_life.resize(MAX)
		_size.resize(MAX)
		_grav.resize(MAX)
		_drag.resize(MAX)
		_spin.resize(MAX)
		_flat.resize(MAX)

		# Lit, flat-shaded, white: the colour of each flake comes from its instance colour
		# (given in linear light, so 0xRRGGBB values look the same as on any other material).
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 1.0
		material.metallic_specular = 0.4
		# As in the original (receiveShadow = false): flakes in a shadow stay bright.
		material.disable_receive_shadows = true

		_mm = MultiMesh.new()
		_mm.transform_format = MultiMesh.TRANSFORM_3D
		_mm.use_colors = true
		_mm.mesh = B.tris_to_mesh(B.ico_tris(1.0, 0))
		_mm.instance_count = MAX
		_mm.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))

		_buf.resize(MAX * _STRIDE)
		_buf.fill(0.0)
		for i in MAX:
			var o := i * _STRIDE
			_buf[o] = _HIDE
			_buf[o + 5] = _HIDE
			_buf[o + 10] = _HIDE
			_buf[o + 12] = 1.0
			_buf[o + 13] = 1.0
			_buf[o + 14] = 1.0
			_buf[o + 15] = 1.0
		_mm.buffer = _buf

		mesh = MultiMeshInstance3D.new()
		mesh.multimesh = _mm
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Never culled: the flakes are anywhere in the world.
		mesh.custom_aabb = AABB(Vector3(-5000, -5000, -5000), Vector3(10000, 10000, 10000))

	func emit(x: float, y: float, z: float, o: Dictionary) -> void:
		var speed: Array = o.get("speed", [1, 3])
		var size: Array = o.get("size", [0.06, 0.14])
		var life: Array = o.get("life", [0.5, 1])
		var dir: Array = o.get("dir", [0, 1, 0])
		_emit(x, y, z, o["count"], o["colors"], speed[0], speed[1], o.get("spread", 1.0), dir[0], dir[1], dir[2],
			size[0], size[1], life[0], life[1], o.get("gravity", 6.0), o.get("drag", 1.5), o.get("radius", 0.0),
			o.get("flat", false), o.get("glow", false))

	# The work of emit(), with every option spelled out (so the ready-made effects
	# below do not have to build a Dictionary each time).
	func _emit(x: float, y: float, z: float, count: int, colors: Array, speed0: float, speed1: float, spread: float,
			dir_x: float, dir_y: float, dir_z: float, size0: float, size1: float, life0: float, life1: float,
			gravity: float, drag: float, radius: float, flat: bool, glow: bool) -> void:
		for n in count:
			var i := _cursor
			_cursor = (_cursor + 1) % MAX
			# Random direction, blended toward the requested one.
			var rx := randf() * 2.0 - 1.0
			var ry := randf() * 2.0 - 1.0
			var rz := randf() * 2.0 - 1.0
			var rl := sqrt(rx * rx + ry * ry + rz * rz)
			if rl == 0.0:
				rl = 1.0
			rx = lerpf(dir_x, rx / rl, spread)
			ry = lerpf(dir_y, ry / rl, spread)
			rz = lerpf(dir_z, rz / rl, spread)
			var dl := sqrt(rx * rx + ry * ry + rz * rz)
			if dl == 0.0:
				dl = 1.0
			var sp := lerpf(speed0, speed1, randf())
			var i3 := i * 3
			_vel[i3] = (rx / dl) * sp
			_vel[i3 + 1] = (ry / dl) * sp
			_vel[i3 + 2] = (rz / dl) * sp
			_pos[i3] = x + (randf() * 2.0 - 1.0) * radius
			_pos[i3 + 1] = y + (randf() * 2.0 - 1.0) * radius * 0.5
			_pos[i3 + 2] = z + (randf() * 2.0 - 1.0) * radius
			_max_life[i] = lerpf(life0, life1, randf())
			_life[i] = _max_life[i]
			_size[i] = lerpf(size0, size1, randf())
			_grav[i] = gravity
			_drag[i] = drag
			_spin[i] = (randf() * 2.0 - 1.0) * 6.0
			_flat[i] = 1 if flat else 0
			var hex: int = colors[int(floor(randf() * colors.size())) % colors.size()]
			var c := B.col(hex).srgb_to_linear()
			var bright := 2.2 if glow else 1.0
			var o := i * _STRIDE
			_buf[o + 12] = c.r * bright
			_buf[o + 13] = c.g * bright
			_buf[o + 14] = c.b * bright
		_alive = MAX

	func update(dt: float) -> void:
		if _alive <= 0:
			return
		var any := 0
		for i in MAX:
			var l := _life[i]
			if l <= 0.0:
				continue
			l -= dt
			_life[i] = l
			var o := i * _STRIDE
			if l <= 0.0:
				_buf[o] = _HIDE
				_buf[o + 1] = 0.0
				_buf[o + 2] = 0.0
				_buf[o + 4] = 0.0
				_buf[o + 5] = _HIDE
				_buf[o + 6] = 0.0
				_buf[o + 8] = 0.0
				_buf[o + 9] = 0.0
				_buf[o + 10] = _HIDE
				continue
			any += 1
			var i3 := i * 3
			var k := exp(-_drag[i] * dt)
			var vx := _vel[i3] * k
			var vy := _vel[i3 + 1] * k - _grav[i] * dt
			var vz := _vel[i3 + 2] * k
			_vel[i3] = vx
			_vel[i3 + 1] = vy
			_vel[i3 + 2] = vz
			var px := _pos[i3] + vx * dt
			var py := _pos[i3 + 1] + vy * dt
			var pz := _pos[i3 + 2] + vz * dt
			_pos[i3] = px
			_pos[i3 + 1] = py
			_pos[i3 + 2] = pz
			var ml := _max_life[i]
			var t := 1.0 - l / ml
			# Pop in fast, then shrink away.
			var s := maxf(_size[i] * clampf(t * 8.0, 0.0, 1.0) * (1.0 - t * t), _HIDE)
			var a := _spin[i] * (ml - l)
			# Tumble: the rotation matrix of Euler(a, a * 0.7, a * 0.3) in XYZ order.
			var ca := cos(a)
			var sa := sin(a)
			var cb := cos(a * 0.7)
			var sb := sin(a * 0.7)
			var cc := cos(a * 0.3)
			var sc := sin(a * 0.3)
			var sx := s
			var sy := s
			if _flat[i] != 0:
				sx = s * 1.6
				sy = s * 0.18
			_buf[o] = cb * cc * sx
			_buf[o + 1] = -cb * sc * sy
			_buf[o + 2] = sb * s
			_buf[o + 3] = px
			_buf[o + 4] = (ca * sc + sa * cc * sb) * sx
			_buf[o + 5] = (ca * cc - sa * sc * sb) * sy
			_buf[o + 6] = -sa * cb * s
			_buf[o + 7] = py
			_buf[o + 8] = (sa * sc - ca * cc * sb) * sx
			_buf[o + 9] = (sa * cc + ca * sc * sb) * sy
			_buf[o + 10] = ca * cb * s
			_buf[o + 11] = pz
		_mm.buffer = _buf
		_alive = any

	# ------------------------------------------------------------ ready-made effects

	func dust(x: float, y: float, z: float, amount: int = 3, color: int = 0xcdb38a) -> void:
		_emit(x, y + 0.05, z, amount, [color, 0xe0cfae], 0.4, 1.5, 0.8, 0, 1, 0,
			0.045, 0.12, 0.45, 0.95, -0.5, 2.5, 0.2, false, false)

	func grass_bits(x: float, y: float, z: float, amount: int = 2) -> void:
		_emit(x, y + 0.05, z, amount, [0x7fb04f, 0x9cc45f, 0x6a9c40], 1, 2.6, 0.6, 0, 1, 0,
			0.05, 0.1, 0.35, 0.7, 9, 1, 0, true, false)

	func splash(x: float, y: float, z: float, amount: int = 10) -> void:
		_emit(x, y, z, amount, [0xcfeefc, 0x9fd6ef, 0xffffff], 2, 5.5, 0.45, 0, 1, 0,
			0.06, 0.15, 0.4, 0.8, 13, 0.6, 0.3, false, false)

	## Fine white spray flung up and along (dir_x, dir_z): bow waves, white water, hooves at speed.
	func spray(x: float, y: float, z: float, amount: int = 6, dir_x: float = 0.0, dir_z: float = 0.0, power: float = 1.0) -> void:
		_emit(x, y, z, amount, [0xffffff, 0xe4f5fc, 0xc4e8f6], 1.4 * power, 4.2 * power, 0.5, dir_x * 0.7, 1.0, dir_z * 0.7,
			0.03, 0.085, 0.3, 0.7, 12, 0.9, 0.22, false, false)

	## Something heavy going into the water: a crown of drops flung outwards and a jet straight up.
	## `strength` is about 0.3 (a hoof) to 1.5 (a knight in full plate).
	func plunge(x: float, y: float, z: float, strength: float = 1.0) -> void:
		var s := clampf(strength, 0.2, 2.0)
		var cols := [0xffffff, 0xd9f1fb, 0xa9dcf1]
		var spokes := 6 + int(s * 6.0)
		for i in spokes:
			var a := TAU * (i + randf() * 0.6) / spokes
			_emit(x + cos(a) * 0.25 * s, y, z + sin(a) * 0.25 * s, 1 + int(s * 1.6), cols, 2.2 * s + 1.0, 4.2 * s + 2.0, 0.16, cos(a) * 0.55, 1.0, sin(a) * 0.55,
				0.05, 0.13, 0.45, 0.95, 13, 0.5, 0.1, false, false)
		_emit(x, y, z, int(8.0 * s), cols, 4.0 * s + 2.0, 7.0 * s + 2.5, 0.12, 0, 1, 0,
			0.06, 0.15, 0.5, 1.0, 14, 0.5, 0.2 * s, false, false)
		_emit(x, y + 0.1, z, int(10.0 * s), [0xffffff, 0xeef9fd], 0.8, 2.6, 0.85, 0, 1, 0,
			0.03, 0.07, 0.5, 1.1, 5, 1.6, 0.5 * s, false, false)

	## Water running off something wet: small drops that simply fall.
	func drips(x: float, y: float, z: float, amount: int = 1, radius: float = 0.5) -> void:
		_emit(x, y, z, amount, [0xd9f1fb, 0xa9dcf1, 0xffffff], 0.1, 0.9, 0.35, 0, -1, 0,
			0.025, 0.05, 0.45, 0.8, 11, 0.3, radius, false, false)

	func straw(x: float, y: float, z: float) -> void:
		_emit(x, y, z, 70, [0xe6c65c, 0xd4ae45, 0xf0d77a], 2, 8, 0.9, 0, 1, 0,
			0.1, 0.22, 0.8, 1.8, 7, 1.4, 0.4, true, false)

	func feathers(x: float, y: float, z: float, amount: int = 10) -> void:
		_emit(x, y, z, amount, [0xffffff, 0xf3ece0, 0xe8dcc8], 1, 3.5, 0.9, 0, 1, 0,
			0.07, 0.13, 0.9, 1.9, 1.6, 2.6, 0, true, false)

	func leaves(x: float, y: float, z: float, amount: int = 12) -> void:
		_emit(x, y, z, amount, [0x5f9a3c, 0x7fb04f, 0x4d8433], 0.5, 2.5, 1, 0, -0.3, 0,
			0.08, 0.15, 1, 2.2, 2.2, 2, 0.8, true, false)

	func sparkle(x: float, y: float, z: float, amount: int = 18, colors: Array = [0xffd866, 0xfff0a8, 0xffb347]) -> void:
		_emit(x, y, z, amount, colors, 1.5, 4, 1, 0, 1, 0,
			0.05, 0.11, 0.5, 1.1, -1.2, 2.4, 0.3, false, true)

	func impact(x: float, y: float, z: float, colors: Array = [0xfff3c4, 0xffffff, 0xffd866]) -> void:
		_emit(x, y, z, 16, colors, 3, 8, 1, 0, 1, 0,
			0.05, 0.12, 0.2, 0.45, 4, 3, 0, false, true)

	func splinters(x: float, y: float, z: float, amount: int = 24) -> void:
		_emit(x, y, z, amount, [0x8a6238, 0xa97c4a, 0x6e4c2a], 2, 7, 0.8, 0, 1, 0,
			0.08, 0.2, 0.7, 1.4, 12, 0.8, 0.5, true, false)

	func crumbs(x: float, y: float, z: float, color: int = 0xd6453c) -> void:
		_emit(x, y, z, 6, [color, 0xf2e6c0], 0.6, 1.8, 0.8, 0, 1, 0,
			0.03, 0.06, 0.3, 0.6, 9, 1, 0, false, false)
