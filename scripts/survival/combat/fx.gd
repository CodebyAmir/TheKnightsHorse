# How a fight looks and reads: hit flashes and tells on the creatures, dust and sparks
# (never blood), enemy health bars, damage numbers and a red edge when the squire is hurt.
# Use as:  const FxM = preload("res://scripts/survival/combat/fx.gd")
#          var fx := FxM.Fx.new(combat.root)      # combat.gd makes one
#          fx.flash(creature, Color.WHITE, 0.15)  fx.impact(pos, "blunt")  fx.number(pos, 12)
#          fx.update(dt, creatures, locked, hero) # every frame
#
# Health bars (screen space, on their own CanvasLayer above the world, under the HUD):
# a creature's bar shows while it has been hurt in the last 6 s, while it is hunting the
# squire within 25 m, or while it is locked on. The locked one gets a bigger bar with its
# name. Lost health shows first as a pale "ghost" chunk that drains after a beat.
extends RefCounted

const M = preload("res://scripts/core/mathx.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const ParticlesM = preload("res://scripts/gfx/particles.gd")

const FLASH_SHADER := """
shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled;
uniform vec4 col : source_color = vec4(1.0);
uniform float amount = 0.0;
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.6);
	ALBEDO = col.rgb * amount * (0.3 + 0.9 * rim);
}
"""

const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
void fragment() {
	vec2 d = (UV - 0.5) * vec2(1.0, 0.8);
	float v = smoothstep(0.32, 0.78, length(d));
	COLOR = vec4(0.5, 0.04, 0.03, v * amount);
}
"""

## The tell colours: a pale gold glint means "this can be blocked or parried", red-orange
## means "get out of the way".
const TELL := Color(1.0, 0.86, 0.45)
const TELL_BAD := Color(1.0, 0.32, 0.12)
const HIT := Color(1.0, 0.95, 0.85)


class Fx:
	var root: Node3D
	var parts
	var layer: CanvasLayer
	var bars: Bars
	var vignette: ColorRect
	var hurt := 0.0
	var numbers: Array = []  # {p: Vector3, text, t, col, big}
	var show_numbers := true
	var _shader: Shader
	var _flashing: Array = []

	func _init(root_: Node3D) -> void:
		root = root_
		parts = ParticlesM.Particles.new()
		root.add_child(parts.mesh)
		_shader = Shader.new()
		_shader.code = FLASH_SHADER
		layer = CanvasLayer.new()
		layer.layer = 4
		layer.name = "CombatBars"
		root.add_child(layer)
		vignette = ColorRect.new()
		vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
		vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vm := ShaderMaterial.new()
		var vs := Shader.new()
		vs.code = VIGNETTE_SHADER
		vm.shader = vs
		vignette.material = vm
		vignette.visible = false
		layer.add_child(vignette)
		bars = Bars.new()
		bars.fx = self
		bars.set_anchors_preset(Control.PRESET_FULL_RECT)
		bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(bars)
		show_numbers = bool(Settings.values.get("damage_numbers", true))

	# ------------------------------------------------------------------ on the creatures

	## Light a creature up for a moment (a hit), or hold a tell glow (time = how long).
	## ramp: grow brighter toward the end instead of fading (a tell building up).
	func flash(c, col: Color, time: float, strength := 1.0, ramp := false) -> void:
		c.flash = time
		c.flash_col = col
		c.flash_k = strength
		c.flash_len = maxf(time, 0.01)
		c.flash_ramp = ramp
		if not (c in _flashing):
			_flashing.append(c)

	func _update_flash(dt: float) -> void:
		for i in range(_flashing.size() - 1, -1, -1):
			var c = _flashing[i]
			var mi: MeshInstance3D = c.body.skin() if c.body != null else null
			c.flash -= dt
			if mi == null or not is_instance_valid(mi):
				_flashing.remove_at(i)
				continue
			if c.flash <= 0.0:
				mi.material_overlay = null
				_flashing.remove_at(i)
				continue
			if c.overlay == null:
				c.overlay = ShaderMaterial.new()
				c.overlay.shader = _shader
			mi.material_overlay = c.overlay
			var u: float = clampf(c.flash / c.flash_len, 0.0, 1.0)
			c.overlay.set_shader_parameter("col", c.flash_col)
			var a: float = (1.0 - u) * (0.4 + 0.6 * absf(sin(c.flash * 14.0))) if c.flash_ramp else u * u
			c.overlay.set_shader_parameter("amount", c.flash_k * a)

	# ------------------------------------------------------------------ bits in the air

	## Where a blow lands: what flies off depends on what hit what.
	func impact(p: Vector3, kind: String, power := 1.0, dir := Vector3.ZERO) -> void:
		var n := int(6 + power * 6)
		match kind:
			"block", "parry":
				parts.emit(p.x, p.y, p.z, {"count": n + (8 if kind == "parry" else 0), "colors": [0xfff6c8, 0xffd866, 0xffffff],
					"speed": [3.0, 7.0], "size": [0.025, 0.05], "life": [0.15, 0.4], "gravity": 9.0, "drag": 2.0, "glow": true})
			"wood":
				parts.splinters(p.x, p.y, p.z, n + 6)
			"stone":
				parts.emit(p.x, p.y, p.z, {"count": n, "colors": [0x9a968c, 0x77736b, 0xc4c0b6], "speed": [1.5, 4.0],
					"size": [0.03, 0.07], "life": [0.4, 0.8], "gravity": 9.0})
				parts.emit(p.x, p.y, p.z, {"count": 4, "colors": [0xfff3c4, 0xffd866], "speed": [3.0, 6.0], "size": [0.02, 0.035],
					"life": [0.1, 0.25], "gravity": 6.0, "glow": true})
			_:
				# Fur, cloth and dust, and a little star of light: a hit, not a wound.
				parts.emit(p.x, p.y, p.z, {"count": n, "colors": [0xd8c6a4, 0xb59c78, 0xefe4cc], "speed": [1.0, 3.2],
					"size": [0.03, 0.08], "life": [0.4, 0.9], "gravity": 1.5, "drag": 2.5,
					"dir": [dir.x, 0.6, dir.z], "spread": 0.8})
				parts.impact(p.x, p.y, p.z)

	func dust(p: Vector3, amount := 4) -> void:
		parts.dust(p.x, p.y + 0.05, p.z, amount)

	## A number that floats up from a hit.
	func number(p: Vector3, amount: float, col := Kit.CREAM, big := false) -> void:
		if not show_numbers or amount < 0.5:
			return
		numbers.append({"p": p, "text": str(int(round(amount))), "t": 0.0, "col": col, "big": big,
			"dx": randf_range(-14.0, 14.0)})

	func word(p: Vector3, text: String, col := Kit.GOLD_BRIGHT) -> void:
		numbers.append({"p": p, "text": text, "t": 0.0, "col": col, "big": true, "dx": 0.0})

	# ------------------------------------------------------------------ every frame

	func update(dt: float, creatures: Array, locked, hero) -> void:
		parts.update(dt)
		_update_flash(dt)
		hurt = maxf(0.0, hurt - dt * 0.9)
		var low := 0.0
		if hero != null:
			var v: Dictionary = hero.vitals
			low = clampf(1.0 - float(v.health) / maxf(float(v.health_max), 1.0) * 3.0, 0.0, 1.0) * 0.35
		var a := maxf(hurt, low)
		vignette.visible = a > 0.01
		if vignette.visible:
			(vignette.material as ShaderMaterial).set_shader_parameter("amount", a)
		for i in range(numbers.size() - 1, -1, -1):
			numbers[i].t += dt
			if numbers[i].t > 0.9:
				numbers.remove_at(i)
		for c in creatures:
			# The ghost chunk waits a beat, then drains.
			if c.since_hurt > 0.45:
				c.ghost_hp = M.damp(c.ghost_hp, c.vitals.health, 6.0, dt)
			c.ghost_hp = maxf(c.ghost_hp, c.vitals.health)
		bars.creatures = creatures
		bars.locked = locked
		bars.hero = hero
		bars.queue_redraw()

	func clear() -> void:
		numbers.clear()
		for c in _flashing:
			var mi: MeshInstance3D = c.body.skin()
			if mi != null and is_instance_valid(mi):
				mi.material_overlay = null
		_flashing.clear()


## The bars, numbers and lock-on mark, drawn over the world.
class Bars extends Control:
	const KitB = preload("res://scripts/ui/kit.gd")
	var fx
	var creatures: Array = []
	var locked = null
	var hero = null
	var _font: Font

	func _draw() -> void:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		if _font == null:
			_font = KitB.font("bold")
		var hp := Vector3.ZERO if hero == null else Vector3(hero.x, hero.y, hero.z)
		var ui := clampf(get_viewport_rect().size.y / 900.0, 0.7, 2.0)
		for c in creatures:
			if not c.alive() or c.root == null or not c.root.visible:
				continue
			var is_locked: bool = c == locked
			var d := Vector2(c.x - hp.x, c.z - hp.z).length()
			var hostile: bool = c.aggro or c.state in ["chase", "fight", "attack", "siege"]
			if not (is_locked or c.since_hurt < 6.0 or (hostile and d < 25.0)):
				continue
			var top := Vector3(c.x, c.y + c.height + 0.35, c.z)
			if cam.is_position_behind(top):
				continue
			var sp := cam.unproject_position(top)
			var w := (150.0 if is_locked else 62.0) * ui
			var h := (9.0 if is_locked else 5.0) * ui
			var r := Rect2(sp.x - w * 0.5, sp.y - h, w, h)
			var hmax: float = c.vitals.health_max
			var f := clampf(c.vitals.health / hmax, 0.0, 1.0)
			var g := clampf(c.ghost_hp / hmax, 0.0, 1.0)
			draw_rect(r.grow(1.5 * ui), Color(KitB.NIGHT, 0.75))
			draw_rect(r, Color(0.16, 0.11, 0.07, 0.85))
			draw_rect(Rect2(r.position, Vector2(r.size.x * g, r.size.y)), Color(1.0, 0.92, 0.75, 0.85))
			var col: Color = KitB.DANGER if hostile or c.faction == "brigand" else KitB.GOLD
			draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), col)
			draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y * 0.35)), Color(1, 1, 1, 0.18))
			# Poise: a thin line under the locked bar (when it runs out, a stagger is near).
			if is_locked:
				var pf := clampf(c.poise / maxf(c.stats.poise, 1.0), 0.0, 1.0)
				draw_rect(Rect2(r.position.x, r.end.y + 2.0 * ui, r.size.x * pf, 2.0 * ui), Color(KitB.CREAM, 0.6))
				var fs := 17.0 * ui
				var name: String = c.name()
				var tw := KitB.measure(name, _font, fs)
				KitB.draw_text(self, Vector2(sp.x - tw * 0.5, r.position.y - 6.0 * ui), name, _font, fs, KitB.CREAM, 3)
				# The lock mark on the chest.
				var mid := Vector3(c.x, c.y + c.height * 0.6, c.z)
				if not cam.is_position_behind(mid):
					var mp := cam.unproject_position(mid)
					var s := 7.0 * ui
					var pts := PackedVector2Array([mp + Vector2(0, -s), mp + Vector2(s, 0), mp + Vector2(0, s), mp + Vector2(-s, 0)])
					draw_colored_polygon(pts, Color(KitB.GOLD_BRIGHT, 0.85))
					draw_polyline(pts + PackedVector2Array([pts[0]]), Color(KitB.NIGHT, 0.8), 1.5 * ui)
		# Damage numbers.
		for n: Dictionary in fx.numbers:
			if cam.is_position_behind(n.p):
				continue
			var p := cam.unproject_position(n.p)
			var u: float = n.t / 0.9
			p += Vector2(n.dx * u, -50.0 * ui * M2.ease_out(u))
			var fs2 := (26.0 if n.big else 19.0) * ui * (1.0 + 0.25 * maxf(0.0, 1.0 - u * 6.0))
			var col2: Color = n.col
			col2.a = 1.0 - M2.sstep(0.6, 1.0, u)
			var tw2 := KitB.measure(n.text, _font, fs2)
			KitB.draw_text(self, Vector2(p.x - tw2 * 0.5, p.y), n.text, _font, fs2, col2, 3)

	const M2 = preload("res://scripts/core/mathx.gd")
