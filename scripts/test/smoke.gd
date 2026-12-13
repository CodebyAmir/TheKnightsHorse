# Foundation smoke test: checks maths parity with the original, builds a few shapes,
# takes a screenshot and measures an audio tone. Run:
#   godot --path . res://test/smoke.tscn -- --shot=D:/path/smoke.png
extends Node3D

const M = preload("res://scripts/core/mathx.gd")
const B = preload("res://scripts/gfx/build.gd")

var frames := 0
var peak := -200.0
var shot_path := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot_path = a.substr(7)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)

	# --- maths parity (expected values printed by the TypeScript original)
	var r := M.rng(1)
	print("rng1 %.9f %.9f %.9f %.9f  (want 0.627073941 0.002735721 0.527447040 0.981050967)" % [r.f(), r.f(), r.f(), r.f()])
	var r2 := M.rng(4242)
	print("rng4242 %.9f %.9f %.9f  (want 0.546706134 0.278608789 0.931236917)" % [r2.f(), r2.f(), r2.f()])
	print("noise2 %.9f %.9f %.9f  (want 0.608350832 0.616346835 0.499856663)" % [M.noise2(0.3, 0.7), M.noise2(12.5, -3.25), M.noise2(-100.1, 55.5)])
	print("fbm %.9f %.9f  (want 0.188776693 0.154441325)" % [M.fbm(0.3, 0.7), M.fbm(12.5, -3.25, 4)])

	# --- Euler order: three.js 'XYZ' gives first matrix row (cy*cz, -cy*sz, sy)
	var e := Vector3(0.3, 0.5, 0.7)
	var p := B.pivot()
	p.rotation = e
	var bs := p.transform.basis
	print("euler row0 %.6f %.6f %.6f  (want %.6f %.6f %.6f)" % [bs.x.x, bs.y.x, bs.z.x, cos(e.y) * cos(e.z), -cos(e.y) * sin(e.z), sin(e.y)])
	# row1 of Rx*Ry*Rz: (cx*sz + sx*sy*cz, cx*cz - sx*sy*sz, -sx*cy)
	print("euler row1 %.6f %.6f %.6f  (want %.6f %.6f %.6f)" % [bs.x.y, bs.y.y, bs.z.y,
		cos(e.x) * sin(e.z) + sin(e.x) * sin(e.y) * cos(e.z), cos(e.x) * cos(e.z) - sin(e.x) * sin(e.y) * sin(e.z), -sin(e.x) * cos(e.y)])
	p.free()

	# --- scene
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = B.col(0x9fc9ea)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = B.col(0xcfe6ff)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_color = B.col(0xfff1d6)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	add_child(sun)
	sun.look_at_from_position(Vector3(-0.48, 0.78, -0.4) * 30.0, Vector3.ZERO)

	var cam := Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.look_at_from_position(Vector3(0, 4.2, -9.5), Vector3(0, 1.0, 0))

	var t0 := Time.get_ticks_msec()
	var g := B.GeoBuilder.new(7)
	g.box(40, 0.2, 40, 0x7fa650, 0, -0.1, 0)
	g.box(1.2, 1.2, 1.2, 0xc8553d, -4.5, 0.6, 0, 0, 0.5)
	g.cyl(0.4, 0.6, 1.6, 0x8a6a4a, -2.6, 0.8, 0)
	g.cone(0.7, 1.6, 0x3f7d3a, -0.9, 0.8, 0)
	g.blob(0.75, 0x9a9a92, 0.9, 0.7, 0, 0)
	g.blob(0.75, 0x4f8f45, 2.7, 0.7, 0, 1)
	g.ball(0.7, 0xd9b84a, 4.5, 0.7, 0)
	g.at(0, 0, 3.5, 0.4, func():
		g.box(3, 1.6, 2.4, 0xe8dcc0, 0, 0.8, 0)
		g.roof(3.4, 1.3, 2.8, 0xa04a3a, 0, 1.6, 0))
	# 2000 extra shapes to time the builder
	var rr := M.rng(3)
	for i in 2000:
		g.cone(0.08, 0.3, 0x5c9a48, rr.rr(-18, 18), 0.15, rr.rr(6, 18), 5)
	add_child(g.mesh())
	print("geobuilder ms: ", Time.get_ticks_msec() - t0)

	# actor-style parts on pivots
	var joint := B.pivot(-3.5, 2.6, -2.5, self)
	joint.rotation = Vector3(0.6, 0, 0.3)
	joint.add_child(B.limb(0.14, 0.09, 1.0, B.mat(0x7a4b2a)))
	var knee := B.pivot(0, -1.0, 0, joint)
	knee.rotation.x = -1.0
	knee.add_child(B.limb(0.09, 0.06, 0.8, B.mat(0x3a2a20)))
	add_child(B.capsule(0.3, 0.8, B.mat(0xb9c0c9, {"metal": 0.7, "rough": 0.35}), 3.4, 2.4, -2.5))
	add_child(B.ball(0.35, B.mat(0xffd35a, {"emissive": 0x664400}), 0, 3.0, -2.5))

	# swaying bush
	var sg := B.GeoBuilder.new(9)
	sg.cone(0.6, 2.2, 0x2f7a3a, 0, 1.1, 0, 7)
	var bush := sg.mesh(B.sway_scenery())
	bush.position = Vector3(6.3, 0, 1)
	add_child(bush)

	# --- audio: half-scale 440 Hz tone for 0.5 s
	var rate := 44100
	var n := rate / 2
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(sin(TAU * 440.0 * i / rate) * 0.5 * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	var pl := AudioStreamPlayer.new()
	pl.stream = wav
	add_child(pl)
	pl.play()
	print("audio driver: ", AudioServer.get_driver_name(), "  device: ", AudioServer.get_output_device(), "  mix rate: ", AudioServer.get_mix_rate())
	print("renderer: ", RenderingServer.get_video_adapter_name(), "  window: ", DisplayServer.window_get_size())


func _process(_dt: float) -> void:
	frames += 1
	peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(0, 0))
	if frames == 40:
		print("audio peak dB: %.1f  (want about -6)" % peak)
		print("fps: ", Engine.get_frames_per_second())
		if shot_path != "":
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			print("shot ", img.get_size(), " save err=", img.save_png(shot_path))
		get_tree().quit()
