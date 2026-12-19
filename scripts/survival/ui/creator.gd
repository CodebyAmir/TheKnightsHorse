# The character creator: who the squire is and what they look like. A small studio
# (warm light, a turntable, a few motes of dust) with the squire on the left and the
# choices on the right, in tabs: Start (presets, height), Head, Eyes & brows,
# Nose & mouth, Hair, Skin & paint, Outfit. The camera moves in for the face tabs.
#
# Use as:  const CreatorM = preload("res://scripts/survival/ui/creator.gd")
#          var creator = CreatorM.Creator.new()
#          add_child(creator)
#          creator.open(look, name, editing, func(look, name): ..., func(): ...)
#
# `look` is a Looks dictionary (scripts/survival/hero/looks.gd). `editing` makes the
# buttons say Done / Cancel (changing your look mid-game) instead of Begin / Back.
# Mouse: drag the squire round, wheel to look closer. Keys: PageUp/PageDown (or the
# shoulder buttons) change tab, Esc twice leaves without keeping anything.
extends RefCounted

const TABS := [
	{"id": "start", "label": "Start", "frame": "body"},
	{"id": "head", "label": "Head", "frame": "face"},
	{"id": "eyes", "label": "Eyes & brows", "frame": "eyes"},
	{"id": "mouth", "label": "Nose & mouth", "frame": "face"},
	{"id": "hair", "label": "Hair", "frame": "bust"},
	{"id": "skin", "label": "Skin & paint", "frame": "face"},
	{"id": "outfit", "label": "Outfit", "frame": "body"},
]

## Where the camera looks and from how far, per tab (metres; height is scaled with the squire).
const FRAMES := {
	"body": {"at": Vector3(0.0, 0.98, 0.0), "d": 4.1, "pitch": 0.07},
	"bust": {"at": Vector3(0.0, 1.6, 0.0), "d": 1.75, "pitch": 0.05},
	"face": {"at": Vector3(0.0, 1.65, 0.0), "d": 1.12, "pitch": 0.03},
	"eyes": {"at": Vector3(0.0, 1.665, 0.0), "d": 0.84, "pitch": 0.02},
}

## What each tab holds. t: slider (m: s = -1..1, u = 0..1, iris, height), swatch, cycle.
const ROWS := {
	"start": [
		{"t": "slider", "k": "height", "l": "Height", "m": "height"},
	],
	"head": [
		{"t": "slider", "k": "head_w", "l": "Head width", "m": "s"},
		{"t": "slider", "k": "head_h", "l": "Head height", "m": "s"},
		{"t": "slider", "k": "head_d", "l": "Head depth", "m": "s"},
		{"t": "slider", "k": "face_len", "l": "Face length", "m": "s"},
		{"t": "slider", "k": "forehead", "l": "Forehead", "m": "s"},
		{"t": "slider", "k": "brow_ridge", "l": "Brow ridge", "m": "s"},
		{"t": "slider", "k": "cheekbones", "l": "Cheekbones", "m": "s"},
		{"t": "slider", "k": "cheeks", "l": "Cheeks", "m": "s"},
		{"t": "slider", "k": "jaw_w", "l": "Jaw", "m": "s"},
		{"t": "slider", "k": "chin", "l": "Chin length", "m": "s"},
		{"t": "slider", "k": "chin_w", "l": "Chin width", "m": "s"},
		{"t": "slider", "k": "ears", "l": "Ears", "m": "s"},
		{"t": "slider", "k": "ear_point", "l": "Pointed ears", "m": "s"},
		{"t": "slider", "k": "age", "l": "Years on the face", "m": "u"},
	],
	"eyes": [
		{"t": "swatch", "k": "eye_col", "l": "Eye colour", "pal": "EYES"},
		{"t": "slider", "k": "iris_size", "l": "Iris", "m": "iris"},
		{"t": "slider", "k": "pupil", "l": "Pupil", "m": "u"},
		{"t": "slider", "k": "eye_size", "l": "Eye size", "m": "s"},
		{"t": "slider", "k": "eye_gap", "l": "Eye spacing", "m": "s"},
		{"t": "slider", "k": "eye_height", "l": "Eye height", "m": "s"},
		{"t": "slider", "k": "eye_tilt", "l": "Tilt", "m": "s"},
		{"t": "slider", "k": "eye_depth", "l": "Set deep", "m": "s"},
		{"t": "cycle", "k": "brow_shape", "l": "Brows", "list": "brows"},
		{"t": "slider", "k": "brow_thick", "l": "Brow thickness", "m": "u"},
		{"t": "slider", "k": "brow_lift", "l": "Brow height", "m": "s"},
		{"t": "swatch", "k": "brow_col", "l": "Brow colour", "pal": "HAIR", "none": true},
		{"t": "slider", "k": "liner", "l": "Eyeliner", "m": "u"},
		{"t": "slider", "k": "shadow", "l": "Eye shadow", "m": "u"},
		{"t": "swatch", "k": "shadow_col", "l": "Shadow colour", "pal": "SHADOWS"},
	],
	"mouth": [
		{"t": "slider", "k": "nose_len", "l": "Nose length", "m": "s"},
		{"t": "slider", "k": "nose_w", "l": "Nose width", "m": "s"},
		{"t": "slider", "k": "nose_height", "l": "Nose height", "m": "s"},
		{"t": "slider", "k": "nose_bridge", "l": "Bridge", "m": "s"},
		{"t": "slider", "k": "nose_tip", "l": "Tip", "m": "s"},
		{"t": "slider", "k": "mouth_w", "l": "Mouth width", "m": "s"},
		{"t": "slider", "k": "lips", "l": "Lips", "m": "s"},
		{"t": "slider", "k": "mouth_height", "l": "Mouth height", "m": "s"},
		{"t": "swatch", "k": "lip_col", "l": "Lip colour", "pal": "LIPS"},
		{"t": "slider", "k": "lip_tint", "l": "Lip tint", "m": "u"},
	],
	"hair": [
		{"t": "cycle", "k": "hair", "l": "Hair", "list": "hairs"},
		{"t": "swatch", "k": "hair_col", "l": "Hair colour", "pal": "HAIR"},
		{"t": "cycle", "k": "beard", "l": "Beard", "list": "beards"},
		{"t": "slider", "k": "stubble", "l": "Stubble", "m": "u"},
	],
	"skin": [
		{"t": "swatch", "k": "skin", "l": "Skin", "pal": "SKIN"},
		{"t": "slider", "k": "freckles", "l": "Freckles", "m": "u"},
		{"t": "slider", "k": "blush", "l": "Blush", "m": "u"},
		{"t": "cycle", "k": "paint", "l": "Face paint", "list": "paints"},
		{"t": "swatch", "k": "paint_col", "l": "Paint colour", "pal": "PAINTS"},
		{"t": "cycle", "k": "scar", "l": "Scar", "list": "scars"},
	],
	"outfit": [
		{"t": "cycle", "k": "gear", "l": "Round the neck", "list": "gears"},
		{"t": "swatch", "k": "coat_col", "l": "Jacket", "pal": "CLOTH"},
		{"t": "swatch", "k": "hood_col", "l": "Cowl and hood", "pal": "CLOTH"},
		{"t": "swatch", "k": "pants_col", "l": "Trousers", "pal": "CLOTH"},
		{"t": "swatch", "k": "leather_col", "l": "Leather", "pal": "LEATHERS"},
	],
}

## Said when the dice are rolled.
const ROLLS := [
	"Fate has spoken. Fate has odd taste.",
	"Rolled by a goat. Approved by Pudding.",
	"The dice regret nothing.",
	"Somebody’s mother loves that face.",
	"Sir Osric will not notice the difference.",
	"A face for adventure. Or radio, if it existed.",
	"Handsome, in a field-at-dusk sort of way.",
]


## Colour chips in rows of eight. With `none`, the first chip means "the same as the
## hair" (value -1) and wears the hair's colour with a little link on it.
class Swatches extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	const D := 24.0
	const STEP := 30.0
	const PER_ROW := 8
	var cols: Array = []
	var none := false
	var none_col := Color.WHITE
	var index := 0
	var on_pick := Callable()

	func _init(cols_: Array, none_ := false) -> void:
		cols = cols_
		none = none_
		mouse_filter = Control.MOUSE_FILTER_PASS
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var rows := ceili(float(_count()) / PER_ROW)
		custom_minimum_size = Vector2(PER_ROW * STEP, rows * STEP)

	func _count() -> int:
		return cols.size() + (1 if none else 0)

	func _centre(slot: int) -> Vector2:
		return Vector2(float(slot % PER_ROW) * STEP + STEP * 0.5, floorf(float(slot) / PER_ROW) * STEP + STEP * 0.5)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			for s in _count():
				if e.position.distance_to(_centre(s)) <= STEP * 0.5:
					accept_event()
					if on_pick.is_valid():
						on_pick.call(s - (1 if none else 0))
					return

	func _draw() -> void:
		var hc := K.contrast()
		for s in _count():
			var c := _centre(s)
			var i := s - (1 if none else 0)
			var col: Color = none_col if i < 0 else cols[i]
			if i == index:
				draw_circle(c, D * 0.5 + 4.5, Color.BLACK if hc else K.GOLD_BRIGHT, true, -1.0, true)
				draw_circle(c, D * 0.5 + 2.0, K.INK, true, -1.0, true)
			else:
				draw_circle(c, D * 0.5 + 1.0, Color(K.INK, 0.5), true, -1.0, true)
			draw_circle(c, D * 0.5 - 0.5, col, true, -1.0, true)
			# A soft highlight, like a glass bead.
			draw_circle(c + Vector2(-D * 0.17, -D * 0.19), D * 0.15, Color(1, 1, 1, 0.25), true, -1.0, true)
			if i < 0:
				var link := Color(K.CREAM, 0.95) if col.get_luminance() < 0.55 else Color(K.INK, 0.85)
				draw_arc(c + Vector2(-3.0, 0.0), 4.6, 0.0, TAU, 18, link, 1.7, true)
				draw_arc(c + Vector2(3.0, 0.0), 4.6, 0.0, TAU, 18, link, 1.7, true)


## "‹  Tousled  ›": click a side to step that way.
class Cycle extends Control:
	const K = preload("res://scripts/ui/kit.gd")
	var text := ""
	var on_step := Callable()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(240, 36)

	func set_text(t: String) -> void:
		text = t
		queue_redraw()

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			accept_event()
			if on_step.is_valid():
				on_step.call(-1 if e.position.x < size.x * 0.5 else 1)

	func _draw() -> void:
		var cy := size.y * 0.5
		var edge := Color.BLACK if K.contrast() else K.EDGE
		draw_style_box(K.flat(Color(1, 1, 1, 0.42), 9, 2, edge), Rect2(0, cy - 18.0, size.x, 36))
		var arrow := Color.BLACK if K.contrast() else K.BURGUNDY
		K.draw_arrow(self, Vector2(18, cy), Vector2(-1, 0), 11.0, arrow, 2.6)
		K.draw_arrow(self, Vector2(size.x - 18.0, cy), Vector2(1, 0), 11.0, arrow, 2.6)
		var f := K.font("bold")
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		var asc := f.get_ascent(18)
		var desc := f.get_descent(18)
		draw_string(f, Vector2(round((size.x - w) * 0.5), cy - (asc + desc) * 0.5 + asc), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, K.ink())


class Creator extends CanvasLayer:
	const K = preload("res://scripts/ui/kit.gd")
	const SelfM = preload("res://scripts/survival/ui/creator.gd")
	const LooksM = preload("res://scripts/survival/hero/looks.gd")
	const BodyMM = preload("res://scripts/survival/hero/body.gd")
	const HM = preload("res://scripts/actors/hero_model.gd")
	const MenusS = preload("res://scripts/survival/ui/menus.gd")
	const PANEL_W := 600.0

	## Called with (look: Dictionary, name: String) on Begin / Done.
	var on_done := Callable()
	## Called on Back / Cancel.
	var on_cancel := Callable()
	var look := {}
	var squire_name := "Wren"
	var editing := false
	var _start_look := {}
	var _tab := "start"
	var _open := false
	var _rng := RandomNumberGenerator.new()

	# The studio.
	var _view: SubViewportContainer
	var _sv: SubViewport
	var _cam: Camera3D
	var _spin: Node3D
	var _body
	var _drive
	var _yaw := 0.0
	var _yaw_to := 0.0
	var _zoom := 1.0
	var _frame_at := Vector3(0.0, 0.98, 0.0)
	var _frame_d := 4.1
	var _frame_p := 0.07
	var _drag := false

	# The panel.
	var _root: Control
	var _panel: PanelContainer
	var _head: VBoxContainer
	var _quip: Control
	var _hint: Control
	var _tab_btns: Array = []
	var _rows: VBoxContainer
	var _scroll: ScrollContainer
	var _name_edit: LineEdit
	var _refresh: Array[Callable] = []
	var _leave_t := 0.0
	var _name_i := 0
	var _size := Vector2(1600, 900)

	func _init() -> void:
		name = "Creator"
		layer = 21
		process_mode = Node.PROCESS_MODE_ALWAYS
		_rng.randomize()

	func _ready() -> void:
		get_viewport().size_changed.connect(_fit)

	func is_open() -> bool:
		return _open

	## Open on `look_` for `name_`. Must be in the tree.
	func open(look_: Dictionary, name_: String, editing_: bool, done: Callable, cancel: Callable) -> void:
		if _open:
			close()
		look = LooksM.normalized(look_)
		_start_look = look.duplicate()
		squire_name = name_ if name_.strip_edges() != "" else "Wren"
		editing = editing_
		on_done = done
		on_cancel = cancel
		_tab = "start"
		_open = true
		_yaw = 0.0
		_yaw_to = 0.0
		_zoom = 1.0
		_leave_t = 0.0
		_build_studio()
		_build_ui()
		LooksM.apply(_body, look)
		_set_tab("start", false)
		_fit()
		if _tab_btns.size() > 0:
			(_tab_btns[0] as Control).grab_focus()

	func close() -> void:
		_open = false
		_refresh.clear()
		_tab_btns.clear()
		if _view != null:
			_view.queue_free()
			_view = null
		if _root != null:
			_root.queue_free()
			_root = null
		_body = null

	# ------------------------------------------------------------------ the studio

	func _build_studio() -> void:
		_view = SubViewportContainer.new()
		_view.name = "Studio"
		_view.stretch = true
		_view.set_anchors_preset(Control.PRESET_FULL_RECT)
		_view.mouse_filter = Control.MOUSE_FILTER_STOP
		_view.gui_input.connect(_on_view_input)
		add_child(_view)
		_sv = SubViewport.new()
		_sv.own_world_3d = true
		_sv.msaa_3d = Viewport.MSAA_4X
		_sv.positional_shadow_atlas_size = 1024
		_view.add_child(_sv)

		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("110b07")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("968a80")
		env.ambient_light_energy = 0.38
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 0.9
		env.tonemap_white = 6.0
		env.glow_enabled = true
		env.glow_intensity = 0.2
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.6
		var we := WorldEnvironment.new()
		we.environment = env
		_sv.add_child(we)

		# Key light: warm, high on the left. Rim: cool, from behind on the right. Fill: a lamp.
		var key := DirectionalLight3D.new()
		key.light_color = Color("fff0dc")
		key.light_energy = 0.85
		key.shadow_enabled = true
		key.shadow_blur = 1.5
		key.light_angular_distance = 2.0  # a big soft lamp: no hard nose shadow on the cheek
		key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		key.directional_shadow_max_distance = 6.0
		key.transform = _aim(Vector3(-1.5, 3.2, 3.6), Vector3(0.0, 1.1, 0.0))
		_sv.add_child(key)
		var rim := DirectionalLight3D.new()
		rim.light_color = Color("a9c6ff")
		rim.light_energy = 0.7
		rim.transform = _aim(Vector3(2.7, 2.3, -3.2), Vector3(0.0, 1.3, 0.0))
		_sv.add_child(rim)
		var fill := OmniLight3D.new()
		fill.light_color = Color("ffe0c0")
		fill.light_energy = 0.3
		fill.omni_range = 7.0
		fill.position = Vector3(2.1, 1.5, 2.4)
		_sv.add_child(fill)
		var catch := OmniLight3D.new()  # puts a spark in the eyes
		catch.light_color = Color("fff2dc")
		catch.light_energy = 0.2
		catch.omni_range = 3.0
		catch.position = Vector3(-0.5, 1.95, 1.3)
		_sv.add_child(catch)

		# A tent wall glowing behind, a floor that fades into the dark, a little stage.
		var wall := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(18.0, 10.0)
		wall.mesh = q
		wall.position = Vector3(0.0, 2.6, -4.6)
		var wm := ShaderMaterial.new()
		wm.shader = Shader.new()
		wm.shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform vec3 glow : source_color = vec3(0.38, 0.26, 0.16);
uniform vec3 deep : source_color = vec3(0.065, 0.042, 0.028);
void fragment() {
	vec2 p = (UV - vec2(0.5, 0.6)) * vec2(1.8, 1.0);
	float r = length(p);
	vec3 c = mix(glow, deep, smoothstep(0.0, 0.62, r));
	float fold = sin(UV.x * 64.0 + sin(UV.y * 3.0) * 1.5) * 0.5 + 0.5;
	c *= 0.92 + 0.08 * fold;
	ALBEDO = c;
}"""
		wall.material_override = wm
		_sv.add_child(wall)
		var floor_ := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(26.0, 26.0)
		floor_.mesh = pm
		floor_.position = Vector3(0.0, -0.09, 0.0)
		var fm := ShaderMaterial.new()
		fm.shader = Shader.new()
		fm.shader.code = """shader_type spatial;
uniform vec3 near_col : source_color = vec3(0.24, 0.165, 0.11);
uniform vec3 far_col : source_color = vec3(0.05, 0.034, 0.024);
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float r = length(wp.xz);
	float boards = 0.94 + 0.06 * sin(wp.x * 9.0);
	ALBEDO = mix(near_col * boards, far_col, smoothstep(0.9, 5.0, r));
	ROUGHNESS = 0.85;
}"""
		floor_.material_override = fm
		_sv.add_child(floor_)
		var stage := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.78
		cm.bottom_radius = 0.83
		cm.height = 0.09
		cm.radial_segments = 64
		stage.mesh = cm
		stage.position = Vector3(0.0, -0.04, 0.0)
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color("5c3e29")
		sm.roughness = 0.75
		stage.material_override = sm
		_sv.add_child(stage)
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.775
		tm.outer_radius = 0.815
		tm.rings = 96
		ring.mesh = tm
		ring.position = Vector3(0.0, 0.004, 0.0)
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color("c9a24a")
		rm.metallic = 0.85
		rm.roughness = 0.32
		ring.material_override = rm
		_sv.add_child(ring)

		# Dust in the lamplight.
		var motes := CPUParticles3D.new()
		motes.amount = 40
		motes.lifetime = 9.0
		motes.preprocess = 9.0
		motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		motes.emission_box_extents = Vector3(2.6, 1.4, 0.9)
		motes.position = Vector3(0.0, 1.4, -1.7)
		motes.direction = Vector3(0.0, 1.0, 0.0)
		motes.spread = 180.0
		motes.initial_velocity_min = 0.01
		motes.initial_velocity_max = 0.05
		motes.gravity = Vector3(0.0, 0.012, 0.0)
		var dot := SphereMesh.new()
		dot.radius = 0.0055
		dot.height = 0.011
		dot.radial_segments = 8
		dot.rings = 4
		var dm := StandardMaterial3D.new()
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		dm.albedo_color = Color(1.0, 0.84, 0.58, 0.45)
		dot.material = dm
		motes.mesh = dot
		_sv.add_child(motes)

		_spin = Node3D.new()
		_spin.name = "Turntable"
		_sv.add_child(_spin)
		_body = BodyMM.Body.new("custom")
		_spin.add_child(_body.root)
		if _body.material != null:
			# The tent, not the open sky: warm edges and a warm bounce off the boards.
			_body.material.set_shader_parameter("sky_col", Color(0.78, 0.66, 0.54))
			_body.material.set_shader_parameter("ground_col", Color(0.3, 0.21, 0.15))
			_body.material.set_shader_parameter("rim", 0.35)
			_body.material.set_shader_parameter("in_world", 0.0)
		_drive = BodyMM.Drive.new()

		_cam = Camera3D.new()
		_cam.fov = 30.0
		_cam.near = 0.04
		_cam.far = 60.0
		_sv.add_child(_cam)
		_cam.current = true
		var f: Dictionary = SelfM.FRAMES.body
		_frame_at = f.at
		_frame_d = f.d
		_frame_p = f.pitch

	static func _aim(from: Vector3, to: Vector3) -> Transform3D:
		return Transform3D(Basis.looking_at(to - from, Vector3.UP), from)

	func _on_view_input(e: InputEvent) -> void:
		if e is InputEventMouseButton:
			if e.button_index == MOUSE_BUTTON_LEFT or e.button_index == MOUSE_BUTTON_RIGHT:
				_drag = e.pressed
			elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom = clampf(_zoom * 0.9, 0.55, 1.6)
			elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom = clampf(_zoom * 1.1, 0.55, 1.6)
		elif e is InputEventMouseMotion and _drag:
			_yaw_to += e.relative.x * 0.012

	func _process(dt: float) -> void:
		if not _open or _body == null:
			return
		dt = minf(dt, 0.1)
		if _leave_t > 0.0:
			_leave_t -= dt
			if _leave_t <= 0.0:
				_say("")
		var sx := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
		if absf(sx) > 0.2:
			_yaw_to += sx * dt * 2.6
		var sy := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
		if absf(sy) > 0.3:
			_zoom = clampf(_zoom * (1.0 + sy * dt * 1.2), 0.55, 1.6)
		_yaw = lerpf(_yaw, _yaw_to, 1.0 - exp(-dt * 10.0))
		_spin.rotation.y = _yaw
		var fr: Dictionary = SelfM.FRAMES[_frame_of(_tab)]
		var h := 1.0 + float(look.get("height", 0.0)) * 0.05
		var at: Vector3 = fr.at
		at.y *= h
		var k := 1.0 - exp(-dt * 6.0)
		_frame_at = _frame_at.lerp(at, k)
		_frame_d = lerpf(_frame_d, float(fr.d) * _zoom, k)
		_frame_p = lerpf(_frame_p, float(fr.pitch), k)
		var pos := _frame_at + Vector3(0.0, sin(_frame_p), cos(_frame_p)) * _frame_d
		_cam.transform = _aim(pos, _frame_at)
		# Keep the squire in the middle of the space left of the panel.
		var vw := _view.size.x
		if vw > 1.0 and _panel != null:
			var left := _panel.get_global_rect().position.x
			var shift := (vw * 0.5 - left * 0.5) / (vw * 0.5)
			var aspect := vw / maxf(_view.size.y, 1.0)
			_cam.h_offset = shift * _frame_d * tan(deg_to_rad(_cam.fov) * 0.5) * aspect
		_body.update(dt, _drive)

	static func _frame_of(tab: String) -> String:
		for t in SelfM.TABS:
			if t.id == tab:
				return t.frame
		return "body"

	# ------------------------------------------------------------------ the panel

	func _build_ui() -> void:
		_root = Control.new()
		_root.name = "CreatorUI"
		_root.theme = K.theme()
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_root)
		_size = K.fit_root(_root, get_viewport())

		# Over the studio, top left: the question.
		_head = VBoxContainer.new()
		_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_head.add_theme_constant_override("separation", 4)
		_root.add_child(_head)
		var glow := {"font": "display_bold", "lh": 1.0, "shadow": Color("2a190c"), "shadow_off": Vector2(0, 3), "glows": K.soft_shadow(1.0, 2.0, Vector2(0, 8))}
		_head.add_child(K.text("Your look" if editing else "Who are you?", 58, K.PARCH, glow))
		var sub := "A fresh face for the road. Sir Osric may not notice." if editing else "Sir Osric calls you “squire”. Your mother called you something else."
		_head.add_child(K.text(sub, 19, Color(K.PARCH, 0.85), {"font": "italic", "lh": 1.3, "shadow": Color(0, 0, 0, 0.6)}))
		_quip = K.text("", 18, K.GOLD_BRIGHT, {"font": "italic", "lh": 1.3, "shadow": Color(0, 0, 0, 0.6)})
		_head.add_child(_quip)
		var hint := "[kbd]Drag[/kbd] turn them round   [kbd]Wheel[/kbd] look closer   [kbd]PgUp[/kbd][kbd]PgDn[/kbd] tabs"
		if Controls.device == "pad":
			hint = "[kbd]R-stick[/kbd] turn and look closer   [kbd]LB[/kbd][kbd]RB[/kbd] tabs"
		_hint = K.text(hint, 15, Color(K.PARCH, 0.75), {"lh": 1.3})
		_root.add_child(_hint)

		_panel = PanelContainer.new()
		_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		_panel.add_theme_stylebox_override("panel", K.panel_box().pad(20, 20, 20, 16))
		_root.add_child(_panel)
		var col := _vbox(0)
		_panel.add_child(col)

		var tabs := HFlowContainer.new()
		tabs.add_theme_constant_override("h_separation", 6)
		tabs.add_theme_constant_override("v_separation", 6)
		tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(tabs)
		_tab_btns = []
		for t in SelfM.TABS:
			var b := K.Btn.new(t.label, {"kind": "tab", "active": t.id == _tab})
			b.id = "tab-" + t.id
			b.data = {"tab": t.id}
			b.pressed.connect(_set_tab.bind(t.id, true))
			tabs.add_child(b)
			_tab_btns.append(b)
		col.add_child(_gap(10))
		var rule := ColorRect.new()
		rule.color = Color(K.GOLD, 0.8)
		rule.custom_minimum_size = Vector2(0, 2)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(rule)

		_scroll = ScrollContainer.new()
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_scroll.follow_focus = true
		_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
		col.add_child(_scroll)
		var inner := _margin(8, 10, 14, 10)
		inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scroll.add_child(inner)
		_rows = _vbox(4)
		inner.add_child(_rows)

		# The name, then the buttons.
		var rule2 := ColorRect.new()
		rule2.color = Color(K.GOLD, 0.8)
		rule2.custom_minimum_size = Vector2(0, 2)
		rule2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(rule2)
		col.add_child(_gap(12))
		var nrow := _hbox(10)
		col.add_child(nrow)
		var nl := K.text("Name", 19, K.ink(), {"font": "medium", "lh": 1.2})
		nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		nrow.add_child(nl)
		_name_edit = LineEdit.new()
		_name_edit.text = squire_name
		_name_edit.max_length = 16
		_name_edit.placeholder_text = "Wren"
		_name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name_edit.custom_minimum_size = Vector2(0, 50)
		_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_name_edit.add_theme_font_override("font", K.font("display_bold"))
		_name_edit.add_theme_font_size_override("font_size", 26)
		_name_edit.add_theme_color_override("font_color", K.INK)
		_name_edit.add_theme_color_override("font_placeholder_color", Color(K.INK_SOFT, 0.5))
		_name_edit.add_theme_color_override("caret_color", K.BURGUNDY)
		_name_edit.add_theme_color_override("selection_color", Color(K.GOLD, 0.45))
		var box := K.flat(Color(1, 1, 1, 0.5), 10, 2, K.EDGE)
		box.content_margin_left = 12
		box.content_margin_right = 12
		_name_edit.add_theme_stylebox_override("normal", box)
		var ring := K.flat(Color(1, 1, 1, 0.62), 10, 3, Color.BLACK if K.contrast() else K.GOLD)
		ring.content_margin_left = 12
		ring.content_margin_right = 12
		_name_edit.add_theme_stylebox_override("focus", ring)
		_name_edit.text_changed.connect(func(t: String): squire_name = t.strip_edges())
		_name_edit.text_submitted.connect(func(_t: String): _finish())
		nrow.add_child(_name_edit)
		var dice := K.Btn.new("Another", {"kind": "tab"})
		dice.id = "another"
		dice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dice.pressed.connect(_another_name)
		nrow.add_child(dice)
		col.add_child(K.text("They / them. Sir Osric will get it wrong anyway.", 15, Color.BLACK if K.contrast() else K.INK_SOFT, {"font": "italic", "lh": 1.4}))
		col.add_child(_gap(10))
		var brow := _hbox(8)
		col.add_child(brow)
		var roll := K.Btn.new("Surprise me")
		roll.id = "roll"
		roll.pressed.connect(_surprise)
		brow.add_child(roll)
		var reset := K.Btn.new("Reset")
		reset.id = "reset"
		reset.pressed.connect(_reset)
		brow.add_child(reset)
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		brow.add_child(spacer)
		var back := K.Btn.new("Cancel" if editing else "Back")
		back.id = "back"
		back.pressed.connect(_leave)
		brow.add_child(back)
		var go := K.Btn.new("Done" if editing else "Begin", {"primary": true})
		go.id = "begin"
		go.pressed.connect(_finish)
		brow.add_child(go)

	func _fit() -> void:
		if not _open or _root == null:
			return
		_size = K.fit_root(_root, get_viewport())
		var h := _size.y - 44.0
		_panel.position = Vector2(_size.x - PANEL_W - 28.0, 22.0)
		_panel.custom_minimum_size = Vector2(PANEL_W, h)
		_panel.size = _panel.custom_minimum_size
		var left := clampf(_size.x * 0.035, 20.0, 60.0)
		_head.position = Vector2(left, 30.0)
		_head.custom_minimum_size.x = maxf(200.0, _panel.position.x - left - 30.0)
		_hint.position = Vector2(left, _size.y - 26.0 - _hint.get_combined_minimum_size().y)

	func _set_tab(id: String, sound := true) -> void:
		_tab = id
		for b in _tab_btns:
			b.active = b.data.get("tab", "") == id
			b.restyle()
		if sound:
			Audio.ui_click()
		# Face the camera again (by the shorter way round).
		_yaw_to = roundf(_yaw_to / TAU) * TAU
		_zoom = 1.0
		_render_tab()

	func _step_tab(dir: int) -> void:
		var i := 0
		for j in SelfM.TABS.size():
			if SelfM.TABS[j].id == _tab:
				i = j
		i = posmod(i + dir, SelfM.TABS.size())
		_set_tab(SelfM.TABS[i].id)
		(_tab_btns[i] as Control).grab_focus()

	func _render_tab() -> void:
		for c in _rows.get_children():
			c.queue_free()
		_refresh.clear()
		_scroll.scroll_vertical = 0
		if _tab == "start":
			_rows.add_child(_para("Start from someone, then make them yours. Every face is built from the same clay; nobody here is a stranger to a slider.", 16.5))
			_rows.add_child(_gap(6))
			var grid := GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 10)
			grid.add_theme_constant_override("v_separation", 10)
			grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_rows.add_child(grid)
			for i in LooksM.PRESETS.size():
				var p: Dictionary = LooksM.PRESETS[i]
				var b := K.Btn.new(str(p.name), {"sub": str(p.get("blurb", ""))})
				b.id = "preset-%d" % i
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.pressed.connect(_pick_preset.bind(i))
				grid.add_child(b)
			_rows.add_child(_gap(12))
		elif _tab == "hair" and str(look.get("gear", "")) == "hood":
			_rows.add_child(_para("The hood is up, so the hair is hiding. Sensible, in this weather. (Outfit tab.)", 16.5))
			_rows.add_child(_gap(6))
		elif _tab == "outfit":
			_rows.add_child(_para("Dyed by Sir Osric’s cousin, who charges in turnips. The cut stays the same; the colours are yours.", 16.5))
			_rows.add_child(_gap(6))
		var spec: Array = SelfM.ROWS.get(_tab, [])
		for r: Dictionary in spec:
			match str(r.t):
				"slider":
					_slider_row(r.k, r.l, r.m)
				"swatch":
					_swatch_row(r.k, r.l, _palette(str(r.pal)), bool(r.get("none", false)))
				"cycle":
					_cycle_row(r.k, r.l, str(r.list))

	static func _palette(id: String) -> Array:
		match id:
			"SKIN": return LooksM.SKIN
			"HAIR": return LooksM.HAIR
			"EYES": return LooksM.EYES
			"LIPS": return LooksM.LIPS
			"PAINTS": return LooksM.PAINTS
			"SHADOWS": return LooksM.SHADOWS
			"CLOTH": return LooksM.CLOTH
			"LEATHERS": return LooksM.LEATHERS
		return []

	# ------------------------------------------------------------------ rows

	func _slider_row(key: String, label: String, mode: String) -> void:
		var bar := K.SliderBar.new()
		var row := K.Row.new(label, bar)
		var lo := -1.0
		var hi := 1.0
		var base := 0.0
		if mode == "u":
			lo = 0.0
			base = float(LooksM.BASE.get(key, 0.0))
		elif mode == "iris":
			lo = 0.8
			hi = 1.2
			base = 1.0
		var show := func() -> void:
			var v := float(look.get(key, base))
			bar.set_t(inverse_lerp(lo, hi, v), _fmt(v, mode))
		row.pick = func(t: float) -> void:
			_put(key, snappedf(lerpf(lo, hi, t), 0.01))
			show.call()
		row.adjust = func(dir: int) -> void:
			if dir == 0:
				_put(key, base)
			else:
				_put(key, clampf(snappedf(float(look.get(key, base)) + float(dir) * (hi - lo) * 0.05, 0.01), lo, hi))
			Audio.ui_tick()
			show.call()
		show.call()
		_refresh.append(show)
		_rows.add_child(row)

	static func _fmt(v: float, mode: String) -> String:
		match mode:
			"u", "iris":
				return "%d%%" % roundi(v * 100.0)
			"height":
				var cm := roundi(v * 9.0)
				return "Middling" if cm == 0 else ("%+d cm" % cm)
		return "0" if absf(v) < 0.005 else "%+d" % roundi(v * 100.0)

	func _swatch_row(key: String, label: String, pal: Array, none: bool) -> void:
		var cols: Array = []
		for i in pal.size():
			cols.append(LooksM.col(pal, i))
		var sw := SelfM.Swatches.new(cols, none)
		var row := K.Row.new(label, sw)
		var show := func() -> void:
			sw.index = int(look.get(key, 0))
			if none:
				sw.none_col = LooksM.col(LooksM.HAIR, int(look.get("hair_col", 0)))
			sw.queue_redraw()
		sw.on_pick = func(i: int) -> void:
			_put(key, i)
			Audio.ui_tick()
			show.call()
		row.adjust = func(dir: int) -> void:
			var lo := -1 if none else 0
			var i := int(look.get(key, 0)) + (1 if dir == 0 else dir)
			if i > pal.size() - 1:
				i = lo
			elif i < lo:
				i = pal.size() - 1
			_put(key, i)
			Audio.ui_tick()
			show.call()
		show.call()
		_refresh.append(show)
		_rows.add_child(row)

	func _cycle_row(key: String, label: String, list: String) -> void:
		var ids: Array = []
		var names: Array = []
		match list:
			"hairs":
				for id in HM.HAIRS:
					ids.append(id)
					names.append(LooksM.HAIR_NAMES.get(id, str(id).capitalize()))
			"beards":
				for id in HM.BEARDS:
					ids.append(id)
					names.append(LooksM.BEARD_NAMES.get(id, str(id).capitalize()))
			"brows":
				ids = range(LooksM.BROW_NAMES.size())
				names = LooksM.BROW_NAMES.duplicate()
			"paints":
				ids = range(LooksM.PAINT_NAMES.size())
				names = LooksM.PAINT_NAMES.duplicate()
			"scars":
				ids = range(LooksM.SCAR_NAMES.size())
				names = LooksM.SCAR_NAMES.duplicate()
			"gears":
				for id in HM.GEARS:
					ids.append(id)
					names.append(LooksM.GEAR_NAMES.get(id, str(id).capitalize()))
		var cy := SelfM.Cycle.new()
		var row := K.Row.new(label, cy)
		var show := func() -> void:
			var i := ids.find(look.get(key))
			cy.set_text(str(names[maxi(i, 0)]))
		var step := func(dir: int) -> void:
			var i := posmod(maxi(ids.find(look.get(key)), 0) + dir, ids.size())
			_put(key, ids[i])
			Audio.ui_tick()
			show.call()
		cy.on_step = step
		row.adjust = func(dir: int) -> void:
			step.call(1 if dir == 0 else dir)
		show.call()
		_refresh.append(show)
		_rows.add_child(row)

	# ------------------------------------------------------------------ changing the look

	func _put(key: String, v) -> void:
		look[key] = v
		_apply()

	func _apply() -> void:
		if _body != null:
			LooksM.apply(_body, look)

	func _refresh_rows() -> void:
		for f in _refresh:
			f.call()

	func _pick_preset(i: int) -> void:
		var h := float(look.get("height", 0.0))
		look = LooksM.preset(i)
		if str(LooksM.PRESETS[i].look.get("height", "")) == "":
			look.height = h
		var pn := str(LooksM.PRESETS[i].name)
		# A name still from the list follows the face; one the player typed stays.
		if squire_name == "" or squire_name in MenusS.NAMES:
			squire_name = pn
			if _name_edit != null:
				_name_edit.text = pn
		Audio.ui_click()
		_apply()
		_refresh_rows()
		_say(str(LooksM.PRESETS[i].get("blurb", "")))

	func _surprise() -> void:
		look = LooksM.random(_rng)
		Audio.ui_click()
		_apply()
		_refresh_rows()
		_say(SelfM.ROLLS[_rng.randi() % SelfM.ROLLS.size()])
		if _body != null:
			_body.play("whistle")

	func _reset() -> void:
		look = _start_look.duplicate()
		Audio.ui_back()
		_apply()
		_refresh_rows()
		_say("As you were.")

	func _another_name() -> void:
		var names: Array = MenusS.NAMES
		_name_i = (maxi(names.find(squire_name), _name_i) + 1) % names.size()
		squire_name = names[_name_i]
		Audio.ui_tick()
		if _name_edit != null:
			_name_edit.text = squire_name

	func _say(s: String) -> void:
		if _quip == null:
			return
		var r := _quip as K.Rich
		r.set_text(K.escape_bb(s))

	# ------------------------------------------------------------------ leaving

	func _finish() -> void:
		if not _open:
			return
		var n := squire_name.strip_edges().replace("[", "").replace("]", "")
		if n == "":
			n = "Wren"
		n = n.substr(0, 16)
		var l := LooksM.normalized(look)
		var cb := on_done
		Audio.ui_click()
		close()
		if cb.is_valid():
			cb.call(l, n)

	func _leave() -> void:
		if not _open:
			return
		var cb := on_cancel
		Audio.ui_back()
		close()
		if cb.is_valid():
			cb.call()

	## Esc: straight out if nothing changed, else ask for a second press.
	func _esc() -> void:
		if look == _start_look or _leave_t > 0.0:
			_leave()
			return
		_leave_t = 2.5
		Audio.ui_tick()
		_say("Press Esc again to leave. This face goes back in the clay.")

	func _unhandled_input(event: InputEvent) -> void:
		if not _open:
			return
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_esc()
			return
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_PAGEUP:
				get_viewport().set_input_as_handled()
				_step_tab(-1)
				return
			if event.keycode == KEY_PAGEDOWN:
				get_viewport().set_input_as_handled()
				_step_tab(1)
				return
		if event is InputEventJoypadButton and event.pressed:
			if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
				get_viewport().set_input_as_handled()
				_step_tab(-1)
				return
			if event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				get_viewport().set_input_as_handled()
				_step_tab(1)
				return
		# Focus lost (a click on the studio): any direction picks the panel up again.
		for a in ["ui_up", "ui_down", "ui_left", "ui_right"]:
			if event.is_action_pressed(a):
				var f := get_viewport().gui_get_focus_owner()
				if f == null and _tab_btns.size() > 0:
					get_viewport().set_input_as_handled()
					(_tab_btns[0] as Control).grab_focus()
				return

	# ------------------------------------------------------------------ little helpers

	static func _gap(h: float) -> Control:
		var c := Control.new()
		c.custom_minimum_size = Vector2(0, h)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return c

	static func _vbox(sep: int) -> VBoxContainer:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", sep)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return v

	static func _hbox(sep: int) -> HBoxContainer:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", sep)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return h

	static func _margin(l: int, t: int, r: int, b: int) -> MarginContainer:
		var m := MarginContainer.new()
		m.add_theme_constant_override("margin_left", l)
		m.add_theme_constant_override("margin_top", t)
		m.add_theme_constant_override("margin_right", r)
		m.add_theme_constant_override("margin_bottom", b)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return m

	static func _para(s: String, px: float) -> Control:
		return K.text(s, px, Color.BLACK if K.contrast() else K.INK_SOFT, {"font": "italic", "lh": 1.35, "wrap": 0.0})
