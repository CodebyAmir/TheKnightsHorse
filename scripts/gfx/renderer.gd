# Lighting, sky, fog, clouds and the camera.
#   const GfxM = preload("res://scripts/gfx/renderer.gd")
#   var gfx = GfxM.Gfx.new(scene_root)
extends RefCounted

const SKY_TOP := 0x3f86d6
const SKY_HORIZON := 0xd6ebf5
const SUN_DIR := Vector3(-0.4801, 0.7802, -0.4001)  # (-0.48, 0.78, -0.4) normalised


class Gfx:
	const B = preload("res://scripts/gfx/build.gd")
	const M = preload("res://scripts/core/mathx.gd")
	const Self_ = preload("res://scripts/gfx/renderer.gd")

	var scene: Node3D
	var camera := Camera3D.new()
	var sun := DirectionalLight3D.new()
	var env := Environment.new()
	var _clouds: Node3D
	var _cloud_speed: Array[float] = []

	func _init(scene_root: Node3D) -> void:
		scene = scene_root

		# --- sky
		var sky_mat := ShaderMaterial.new()
		sky_mat.shader = load("res://shaders/sky.gdshader")
		sky_mat.set_shader_parameter("top", B.col(Self_.SKY_TOP))
		sky_mat.set_shader_parameter("horizon", B.col(Self_.SKY_HORIZON))
		sky_mat.set_shader_parameter("sun_dir", Self_.SUN_DIR)
		var sky := Sky.new()
		sky.sky_material = sky_mat
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		sky.process_mode = Sky.PROCESS_MODE_QUALITY
		env.background_mode = Environment.BG_SKY
		env.sky = sky

		# --- ambient: sky from above, grass-green bounce from below. Faces pointing sideways
		# get the average as flat ambient; the rest of the sky colour comes straight down.
		var sky_c := B.col(0xcfe6ff).srgb_to_linear()
		var ground_c := B.col(0x7d9150).srgb_to_linear()
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = ((sky_c + ground_c) * 0.5).linear_to_srgb()
		env.ambient_light_energy = 0.4
		# No sky reflections: at grazing angles they wash the ground out (the original had none).
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		var sky_light := DirectionalLight3D.new()
		sky_light.light_color = ((sky_c - ground_c) * 0.5).linear_to_srgb()
		sky_light.light_energy = 0.4
		sky_light.light_specular = 0.0
		sky_light.shadow_enabled = false
		sky_light.rotation = Vector3(-PI / 2.0, 0, 0)  # shining straight down
		scene.add_child(sky_light)

		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 0.95
		env.tonemap_white = 6.0

		# --- fog: fades the distance into the horizon colour
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_color = B.col(Self_.SKY_HORIZON)
		env.fog_light_energy = 1.0
		env.fog_sun_scatter = 0.0
		env.fog_density = 1.0
		env.fog_depth_curve = 1.0
		env.fog_depth_begin = 70.0
		env.fog_depth_end = 420.0
		env.fog_sky_affect = 0.0
		env.fog_aerial_perspective = 0.0

		var we := WorldEnvironment.new()
		we.environment = env
		scene.add_child(we)

		# --- sun
		sun.light_color = B.col(0xfff1d6)
		sun.light_energy = 1.0
		sun.shadow_enabled = true
		sun.shadow_bias = 0.04
		sun.shadow_normal_bias = 1.2
		sun.directional_shadow_fade_start = 0.85
		scene.add_child(sun)
		sun.look_at_from_position(Self_.SUN_DIR * 130.0, Vector3.ZERO)

		# A soft fill from the opposite side so shaded faces keep their colour.
		var fill := DirectionalLight3D.new()
		fill.light_color = B.col(0xbcd4ff)
		fill.light_energy = 0.175
		fill.light_specular = 0.0
		fill.shadow_enabled = false
		scene.add_child(fill)
		fill.look_at_from_position(Vector3(0.6, 0.4, 0.7), Vector3.ZERO)

		# --- camera
		camera.near = 0.3
		camera.far = 1400.0
		camera.fov = 62.0
		scene.add_child(camera)
		camera.make_current()

		_make_clouds()
		apply_settings()
		Settings.on_change(apply_settings)

	func _make_clouds() -> void:
		_clouds = B.pivot(0, 0, 0, scene)
		var rng := M.rng(77)
		var cloud_mat := StandardMaterial3D.new()
		cloud_mat.vertex_color_use_as_albedo = true
		cloud_mat.vertex_color_is_srgb = true
		cloud_mat.roughness = 1.0
		cloud_mat.metallic_specular = 0.0
		cloud_mat.disable_fog = true
		cloud_mat.emission_enabled = true
		cloud_mat.emission = B.col(0x9fb3c8)
		cloud_mat.emission_energy_multiplier = 0.35
		for i in 16:
			var gb := B.GeoBuilder.new(100 + i)
			gb.jitter = 0.02
			var puffs := 4 + int(floor(rng.f() * 4.0))
			for p in puffs:
				var r := rng.rr(9, 20)
				var px := (p - puffs / 2.0) * rng.rr(11, 17)
				var py := rng.rr(-2, 4)
				var pz := rng.rr(-8, 8)
				gb.blob(r, 0xffffff, px, py, pz, 1, 1.3, 0.55, 1.0)
			var cloud := gb.mesh(cloud_mat)
			cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var cx := rng.rr(-600, 600)
			var cy := rng.rr(120, 210)
			var cz := rng.rr(-300, 900)
			cloud.position = Vector3(cx, cy, cz)
			_cloud_speed.append(rng.rr(1.2, 3))
			_clouds.add_child(cloud)

	func apply_settings() -> void:
		var v: Dictionary = Settings.values
		var quality: String = v.quality
		var vp := scene.get_viewport() if scene.is_inside_tree() else null
		if vp:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = clampf(v.res_scale * (0.75 if quality == "low" else 1.0), 0.25, 1.0)
			vp.msaa_3d = Viewport.MSAA_DISABLED if quality == "low" else (Viewport.MSAA_4X if quality == "high" else Viewport.MSAA_2X)
		sun.shadow_enabled = v.shadows and quality != "low"
		RenderingServer.directional_shadow_atlas_set_size(4096 if quality == "high" else 2048, true)
		if quality == "high":
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 95.0
			sun.directional_shadow_blend_splits = true
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 70.0
			sun.directional_shadow_blend_splits = false
		env.fog_depth_end = 300.0 if quality == "low" else 420.0
		camera.fov = v.fov
		B.set_wind(0.35 if v.reduce_motion else 1.0)

	## Per frame: clouds drift. (The sky and the sun's shadows follow the camera by themselves.)
	func update(dt: float, _time: float, _focus: Vector3) -> void:
		var i := 0
		for c in _clouds.get_children():
			c.position.x += _cloud_speed[i] * dt
			if c.position.x > 700.0:
				c.position.x = -700.0
			i += 1
