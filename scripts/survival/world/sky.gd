# Day and night for the open world: the sky (shaders/sky_day.gdshader), the sun and the
# moon (one shadow-casting light that is the sun by day and the moon by night), the
# ambient light, the fog, and the mood of the region the camera is in (gloomy green under
# the deep wood, white mist over the marsh).
#
# Use as:  const SkyM = preload("res://scripts/survival/world/sky.gd")
#          var sky = SkyM.DaySky.new();  parent.add_child(sky.root)
#          sky.update(dt, hours, camera, mood)     # every frame
#
# Hours run 0..24: the sun rises at 6, is highest at 13 and sets at 20; the moon is up
# through the (shorter) night.
# The night is dark but readable: a blue moonlight with shadows, a dark-blue ambient, and
# torches and campfires (other modules' OmniLights) are what makes it warm.
extends RefCounted

const WaterM = preload("res://scripts/gfx/water.gd")

## Noon: how high the sun gets (radians above the horizon) and the way it leans.
const TILT := 0.52


class DaySky:
	var root := Node3D.new()
	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	var sky_light := DirectionalLight3D.new()
	var fill := DirectionalLight3D.new()
	var material := ShaderMaterial.new()
	var world_env := WorldEnvironment.new()

	## Read by others (water, foliage): where the light comes from and what colour it is.
	var sun_dir := Vector3(0, 1, 0)
	var moon_dir := Vector3(0, -1, 0)
	## Direction of the light that is shining (sun by day, moon by night), and its colour.
	var light_dir := Vector3(0, 1, 0)
	var light_col := Color(1, 1, 1)
	var zenith := Color(0.2, 0.44, 0.8)
	var horizon := Color(0.7, 0.83, 0.93)
	## 0 = deep night .. 1 = noon.
	var level := 1.0
	## 0 = day .. 1 = deep night.
	var night := 0.0
	var fog_end := 650.0
	var _cloud := Vector2.ZERO
	var _time := 0.0
	var _hours := -1.0
	var _mood := Vector3.ZERO

	func _init() -> void:
		root.name = "Sky"
		material.shader = load("res://shaders/sky_day.gdshader")
		material.set_shader_parameter("noise_tex", WaterM.noise_texture())
		var sk := Sky.new()
		sk.sky_material = material
		sk.radiance_size = Sky.RADIANCE_SIZE_32
		sk.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		env.background_mode = Environment.BG_SKY
		env.sky = sk
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 0.88
		env.tonemap_white = 6.0
		# A last touch of grading: a little more contrast by day, a little less colour by
		# night (the ground and trees do most of the moonlight shift themselves).
		env.adjustment_enabled = true
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_energy = 1.0
		env.fog_sun_scatter = 0.0
		env.fog_density = 1.0
		env.fog_depth_curve = 1.15
		env.fog_sky_affect = 0.0
		env.fog_aerial_perspective = 0.0
		env.glow_enabled = true
		env.glow_intensity = 0.5
		env.glow_strength = 0.9
		env.glow_bloom = 0.04
		env.glow_hdr_threshold = 1.1
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		world_env.environment = env
		root.add_child(world_env)

		sun.name = "SunMoon"
		sun.shadow_enabled = true
		sun.shadow_bias = 0.04
		sun.shadow_normal_bias = 1.2
		sun.directional_shadow_fade_start = 0.8
		sun.rotation_order = EULER_ORDER_XYZ
		root.add_child(sun)
		# Light from the sky above (and the ground's bounce taken off it).
		sky_light.light_specular = 0.0
		sky_light.shadow_enabled = false
		sky_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		root.add_child(sky_light)
		sky_light.rotation = Vector3(-PI / 2.0, 0, 0)
		# A soft fill from the side away from the sun, so shaded faces keep their colour.
		fill.light_specular = 0.0
		fill.shadow_enabled = false
		fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		root.add_child(fill)
		apply_settings()

	func apply_settings() -> void:
		var v: Dictionary = Settings.values
		var q: String = v.quality
		sun.shadow_enabled = v.shadows and q != "low"
		if q == "high":
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_max_distance = 130.0
			sun.directional_shadow_split_1 = 0.06
			sun.directional_shadow_split_2 = 0.18
			sun.directional_shadow_split_3 = 0.45
			sun.directional_shadow_blend_splits = true
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = 85.0
			sun.directional_shadow_split_1 = 0.2
			sun.directional_shadow_blend_splits = false
		fog_end = 700.0 if q == "high" else (520.0 if q == "medium" else 380.0)
		env.glow_enabled = q != "low"

	## How far round the sky the sun is at this hour: 0 rising at 6, PI setting at 20, on
	## round under the world through the shorter night.
	static func sun_angle(hours: float) -> float:
		var h := fposmod(hours, 24.0)
		if h >= 6.0 and h <= 20.0:
			return (h - 6.0) / 14.0 * PI
		return PI + fposmod(h - 20.0, 24.0) / 10.0 * PI

	## The sun's direction at this hour (towards the sun).
	static func sun_at(hours: float) -> Vector3:
		var a := sun_angle(hours)
		# Rises in the east (+X), crosses the south (-Z) high at noon, sets in the west.
		return Vector3(cos(a), sin(a) * cos(TILT), -sin(a) * sin(TILT)).normalized()

	## The moon: roughly opposite the sun, a little off so it is not always exactly so.
	static func moon_at(hours: float) -> Vector3:
		var a := sun_angle(hours) + PI + 0.25
		return Vector3(cos(a), sin(a) * cos(TILT * 0.8), -sin(a) * sin(TILT * 0.8) + 0.15).normalized()

	## mood: how much the camera is in the marsh (x) and the deep wood (y), 0..1.
	func update(dt: float, hours: float, cam: Camera3D, mood: Vector2 = Vector2.ZERO) -> void:
		_time += dt
		_cloud += Vector2(0.0011, 0.0004) * dt
		_mood = Vector3(lerpf(_mood.x, mood.x, 1.0 - exp(-dt * 0.6)), lerpf(_mood.y, mood.y, 1.0 - exp(-dt * 0.6)), 0.0)
		sun_dir = sun_at(hours)
		moon_dir = moon_at(hours)
		var e := sun_dir.y
		var me := moon_dir.y
		night = 1.0 - _ss(-0.2, 0.05, e)
		level = clampf(_ss(-0.18, 0.12, e) * 0.55 + _ss(0.05, 0.75, e) * 0.45, 0.0, 1.0)

		# ------------------------------------------------ sky colours by the sun's height
		# A real blue overhead and a pale blue (not white) horizon by day: the old near-white
		# horizon fed the fog and washed every distance out to milk.
		var keys := [
			[-0.35, Color(0.015, 0.025, 0.07), Color(0.04, 0.065, 0.13)],
			[-0.12, Color(0.05, 0.07, 0.18), Color(0.16, 0.16, 0.28)],
			[-0.02, Color(0.16, 0.22, 0.45), Color(0.78, 0.48, 0.42)],
			[0.06, Color(0.23, 0.37, 0.68), Color(0.96, 0.7, 0.5)],
			[0.25, Color(0.22, 0.45, 0.8), Color(0.76, 0.82, 0.86)],
			[0.6, Color(0.2, 0.44, 0.8), Color(0.7, 0.83, 0.93)],
		]
		zenith = keys[0][1]
		horizon = keys[0][2]
		for i in keys.size() - 1:
			var a: Array = keys[i]
			var b: Array = keys[i + 1]
			if e >= a[0] and e <= b[0]:
				var t := _ss(a[0], b[0], e)
				zenith = (a[1] as Color).lerp(b[1], t)
				horizon = (a[2] as Color).lerp(b[2], t)
			elif e > b[0] and i == keys.size() - 2:
				zenith = b[1]
				horizon = b[2]
		var dusk_amt := exp(-pow((e - 0.02) / 0.13, 2.0))
		# The light that shines: the sun until it is just under the horizon, then the moon.
		var use_sun := e > -0.03
		light_dir = sun_dir if use_sun else moon_dir
		var energy := 0.0
		if use_sun:
			# A warm, golden sun; the shade it leaves is cool (the ambient below): warm light
			# and cool shadow is most of what makes it look painted.
			var warm := 1.0 - _ss(0.04, 0.45, e)
			light_col = Color(1.0, 0.93, 0.8).lerp(Color(1.0, 0.6, 0.34), warm)
			energy = 1.1 * _ss(-0.03, 0.14, e) * lerpf(1.0, 0.85, warm)
		else:
			light_col = Color(0.55, 0.66, 1.0)
			energy = 0.34 * _ss(-0.03, 0.18, me)
		sun.light_color = light_col
		sun.light_energy = energy
		sun.light_specular = 0.6 if use_sun else 0.25
		var up := Vector3.UP if absf(light_dir.y) < 0.99 else Vector3.FORWARD
		sun.look_at_from_position(light_dir * 100.0, Vector3.ZERO, up)

		# ------------------------------------------------ ambient, sky light and fill
		# Less of this flat light than there was (it lit shade and sun alike and left the day
		# looking bleached); what is left leans to the sky's cool blue, not the grass's yellow.
		var day := 1.0 - night
		var sky_c := Color(0.78, 0.88, 1.0).lerp(Color(0.16, 0.22, 0.42), night)
		var ground_c := Color(0.42, 0.48, 0.3).lerp(Color(0.05, 0.06, 0.09), night)
		sky_c = sky_c.lerp(Color(0.95, 0.7, 0.55), dusk_amt * 0.35)
		var amb := sky_c.lerp(ground_c, 0.4)
		# Under the deep wood's canopy the light is green and low; over the marsh, grey.
		amb = amb.lerp(Color(0.32, 0.46, 0.38), _mood.y * 0.45 * day)
		env.ambient_light_color = amb
		env.ambient_light_energy = lerpf(0.32, 0.46, night) * lerpf(1.0, 0.85, _mood.y)
		sky_light.light_color = Color(maxf(sky_c.r - ground_c.r, 0.05), maxf(sky_c.g - ground_c.g, 0.05), maxf(sky_c.b - ground_c.b, 0.05))
		sky_light.light_energy = lerpf(0.3, 0.2, night)
		fill.light_color = Color(0.74, 0.83, 1.0).lerp(Color(0.3, 0.4, 0.7), night)
		fill.light_energy = lerpf(0.13, 0.07, night)
		env.adjustment_saturation = lerpf(1.0, 0.8, night)
		env.adjustment_contrast = lerpf(1.06, 1.0, night)
		var away := Vector3(-light_dir.x, 0.45, -light_dir.z).normalized()
		fill.look_at_from_position(away * 100.0, Vector3.ZERO)

		# ------------------------------------------------ fog: the horizon's colour
		# Far things go blue, not white, and the haze starts further off.
		var fog_c := horizon.lerp(zenith, 0.28)
		fog_c = fog_c.lerp(Color(0.62, 0.68, 0.66), _mood.x * 0.5 * day)
		fog_c = fog_c.lerp(Color(0.30, 0.42, 0.36), _mood.y * 0.55 * day)
		env.fog_light_color = fog_c
		var fe := fog_end * lerpf(1.0, 0.55, _mood.x) * lerpf(1.0, 0.6, _mood.y)
		env.fog_depth_end = fe
		env.fog_depth_begin = fe * lerpf(0.3, 0.05, maxf(_mood.x, _mood.y))
		if cam != null and cam.far < fog_end + 150.0:
			cam.far = fog_end + 150.0

		# ------------------------------------------------ the sky itself
		material.set_shader_parameter("zenith", zenith)
		material.set_shader_parameter("horizon", horizon)
		material.set_shader_parameter("dusk", Color(1.0, 0.55, 0.32))
		material.set_shader_parameter("dusk_amount", dusk_amt * 0.85)
		material.set_shader_parameter("sun_dir", sun_dir)
		material.set_shader_parameter("sun_col", light_col if use_sun else Color(1.0, 0.8, 0.6))
		material.set_shader_parameter("moon_dir", moon_dir)
		material.set_shader_parameter("night", night)
		material.set_shader_parameter("cloud_shift", _cloud)
		material.set_shader_parameter("twinkle", _time)
		var lit := Color(1.0, 0.98, 0.94).lerp(Color(1.0, 0.75, 0.55), dusk_amt * 0.7)
		lit = lit.lerp(Color(0.26, 0.3, 0.42), night)
		var shade := Color(0.62, 0.68, 0.8).lerp(Color(0.55, 0.42, 0.5), dusk_amt * 0.6)
		shade = shade.lerp(Color(0.07, 0.09, 0.15), night)
		material.set_shader_parameter("cloud_lit", lit)
		material.set_shader_parameter("cloud_shade", shade)

	static func _ss(a: float, b: float, x: float) -> float:
		var t := clampf((x - a) / (b - a), 0.0, 1.0)
		return t * t * (3.0 - 2.0 * t)
