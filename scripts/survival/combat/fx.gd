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
## Deathblows, broken posture, the perilous warning.
const DEATHBLOW := Color(0.93, 0.2, 0.13)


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
			"deflect":
				# Steel on steel: a hot white flare and a spray of orange sparks that fall.
				parts.emit(p.x, p.y, p.z, {"count": 6, "colors": [0xffffff, 0xfff4d0], "speed": [0.2, 0.8], "size": [0.09, 0.16],
					"life": [0.06, 0.12], "gravity": 0.0, "glow": true})
				parts.emit(p.x, p.y, p.z, {"count": n + 14, "colors": [0xffe9a8, 0xffb347, 0xff8a2a, 0xffffff],
					"speed": [4.0, 10.0], "size": [0.018, 0.04], "life": [0.2, 0.55], "gravity": 11.0, "drag": 1.2, "glow": true})
			"deathblow":
				# A burst of light where the blade goes in, embers, and the dust of a fall.
				parts.emit(p.x, p.y, p.z, {"count": 8, "colors": [0xffffff, 0xffe3c0], "speed": [0.3, 1.2], "size": [0.12, 0.22],
					"life": [0.08, 0.18], "gravity": 0.0, "glow": true})
				parts.emit(p.x, p.y, p.z, {"count": n + 18, "colors": [0xff5a3c, 0xd8281e, 0xffb070, 0xfff0d0],
					"speed": [2.0, 6.5], "size": [0.025, 0.06], "life": [0.35, 0.8], "gravity": 4.0, "drag": 1.6, "glow": true,
					"dir": [dir.x, 0.35, dir.z], "spread": 0.9})
				parts.impact(p.x, p.y, p.z)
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
	## The creature a press of attack would finish (gets the red deathblow mark), or null.
	var deathblow = null
	## Felled with a second wind to spend: how far through the offer to get up (0..1), else -1;
	## and the key that does it.
	var downed := -1.0
	var rise_key := ""
	var _card: StyleBoxFlat
	var _font: Font
	var _t := 0.0

	func _draw() -> void:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		if _font == null:
			_font = KitB.font("bold")
		_t = Time.get_ticks_msec() / 1000.0
		var hp := Vector3.ZERO if hero == null else Vector3(hero.x, hero.y, hero.z)
		var ui := clampf(get_viewport_rect().size.y / 900.0, 0.7, 2.0)
		_hero_posture(ui)
		if downed >= 0.0:
			_downed_offer(downed, ui)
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
			# Posture: a bar over the health that grows from the middle out; full, it breaks.
			var pf := clampf(c.posture / maxf(c.posture_max, 1.0), 0.0, 1.0)
			if pf > 0.01 or c.broken:
				var ph := (6.0 if is_locked else 4.0) * ui
				_posture_bar(Rect2(r.position.x, r.position.y - ph - 4.0 * ui, r.size.x, ph), 1.0 if c.broken else pf, ui)
			# Lives left beyond this one (the bear's second wind): red beads before the bar.
			if c.lives > 1 and (is_locked or hostile):
				for li in c.lives - 1:
					draw_circle(Vector2(r.position.x - (8.0 + li * 11.0) * ui, r.position.y + r.size.y * 0.5), 4.0 * ui, Color(KitB.NIGHT, 0.85))
					draw_circle(Vector2(r.position.x - (8.0 + li * 11.0) * ui, r.position.y + r.size.y * 0.5), 3.0 * ui, DEATHBLOW_C)
			if is_locked:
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
		# Awareness: over anything that has not seen the squire yet, a "?" with a ring that fills
		# as it catches on; the moment it has, a red "!" that swells and fades.
		for c in creatures:
			if not c.alive() or c.root == null or not c.root.visible:
				continue
			var calm: bool = c.state in ["idle", "wander", "camp", "return"]
			if not ((calm and c.aware > 0.04) or c.alarm_t > 0.0):
				continue
			if Vector2(c.x - hp.x, c.z - hp.z).length() > 40.0:
				continue
			var above := Vector3(c.x, c.y + c.height + 0.75, c.z)
			if cam.is_position_behind(above):
				continue
			_awareness(cam.unproject_position(above), ui, c.aware, c.alarm_t)
		# The perilous warning, over the head, through the wind-up of a move no guard stops.
		for c in creatures:
			if not c.alive() or c.perilous_t <= 0.0 or c.root == null or not c.root.visible:
				continue
			var at := Vector3(c.x, c.y + c.height + 0.95, c.z)
			if cam.is_position_behind(at) or Vector2(c.x - hp.x, c.z - hp.z).length() > 30.0:
				continue
			_perilous(cam.unproject_position(at), ui, c.perilous_t)
		# The deathblow mark: a red ring and a bead, on whatever a press of attack would finish.
		if deathblow != null and deathblow.alive():
			var mid := Vector3(deathblow.x, deathblow.y + deathblow.height * 0.6, deathblow.z)
			if not cam.is_position_behind(mid):
				var mp := cam.unproject_position(mid)
				var pulse := 0.5 + 0.5 * sin(_t * 9.0)
				var rr := (13.0 + 2.5 * pulse) * ui
				draw_arc(mp, rr + 2.0 * ui, 0.0, TAU, 40, Color(KitB.NIGHT, 0.7), 4.5 * ui, true)
				draw_arc(mp, rr, 0.0, TAU, 40, Color(DEATHBLOW_C, 0.95), 2.6 * ui, true)
				draw_circle(mp, 4.5 * ui, Color(KitB.NIGHT, 0.75))
				draw_circle(mp, 3.4 * ui, DEATHBLOW_C.lightened(0.2 * pulse))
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
	const DEATHBLOW_C := Color(0.93, 0.2, 0.13)

	## A posture bar: dark slot, a fill from the middle outward that warms from gold to red,
	## and pulses when it is nearly (or wholly) full.
	func _posture_bar(r: Rect2, f: float, ui: float) -> void:
		draw_rect(r.grow(1.5 * ui), Color(KitB.NIGHT, 0.7))
		draw_rect(r, Color(0.12, 0.08, 0.05, 0.8))
		var col := Color(1.0, 0.82, 0.38).lerp(Color(1.0, 0.42, 0.12), M2.sstep(0.35, 0.8, f)).lerp(DEATHBLOW_C, M2.sstep(0.8, 1.0, f))
		if f > 0.85:
			col = col.lightened(0.25 * (0.5 + 0.5 * sin(_t * 14.0)))
		var half := r.size.x * 0.5 * f
		var mid := r.position.x + r.size.x * 0.5
		draw_rect(Rect2(mid - half, r.position.y, half * 2.0, r.size.y), col)
		draw_rect(Rect2(mid - half, r.position.y, half * 2.0, r.size.y * 0.4), Color(1, 1, 1, 0.2))
		# The middle notch.
		draw_rect(Rect2(mid - 1.0 * ui, r.position.y - 2.0 * ui, 2.0 * ui, r.size.y + 4.0 * ui), Color(KitB.CREAM, 0.7))

	## The squire's own posture, low in the middle of the screen, while there is any.
	func _hero_posture(ui: float) -> void:
		if hero == null or not (hero.vitals is Dictionary) or not hero.vitals.has("posture"):
			return
		var f := clampf(float(hero.vitals.posture) / maxf(float(hero.vitals.get("posture_max", 100.0)), 1.0), 0.0, 1.0)
		if f < 0.01:
			return
		var sz := get_viewport_rect().size
		var w := 300.0 * ui
		var h := 8.0 * ui
		_posture_bar(Rect2(sz.x * 0.5 - w * 0.5, sz.y * 0.7, w, h), f, ui)

	## Felled, with the second wind left: the offer to get back up, and a red ring running
	## down the time it stays open (u: 0 just offered .. 1 gone).
	func _downed_offer(u: float, ui: float) -> void:
		var sz := get_viewport_rect().size
		var c := Vector2(sz.x * 0.5, sz.y * 0.4)
		var a := M2.sstep(0.0, 0.06, u)
		var title := "Down, but not out"
		var fs := 42.0 * ui
		var tw := KitB.measure(title, _font, fs)
		var line := "Press %s to get back up" % rise_key
		var fs2 := 22.0 * ui
		var tw2 := KitB.measure(line, _font, fs2)
		var note := "Once a day. They think you are done for."
		var fs3 := 16.0 * ui
		var tw3 := KitB.measure(note, _font, fs3)
		var rc := c + Vector2(0, 100.0 * ui)
		var rr := 15.0 * ui
		# A dark card behind it all, so it reads over a bright meadow as well as at night.
		if _card == null:
			_card = StyleBoxFlat.new()
		var pw := maxf(tw, maxf(tw2, tw3)) + 70.0 * ui
		_card.bg_color = Color(KitB.NIGHT, 0.82 * a)
		_card.set_corner_radius_all(int(16.0 * ui))
		_card.shadow_color = Color(0, 0, 0, 0.3 * a)
		_card.shadow_size = int(14.0 * ui)
		_card.border_color = Color(DEATHBLOW_C, 0.55 * a)
		_card.set_border_width_all(maxi(1, int(1.5 * ui)))
		draw_style_box(_card, Rect2(c.x - pw * 0.5, c.y - fs - 14.0 * ui, pw, rc.y + rr + 18.0 * ui - (c.y - fs - 14.0 * ui)))
		KitB.draw_text(self, Vector2(c.x - tw * 0.5, c.y), title, _font, fs, Color(KitB.CREAM, a), 4)
		KitB.draw_text(self, Vector2(c.x - tw2 * 0.5, c.y + 38.0 * ui), line, _font, fs2, Color(KitB.GOLD_BRIGHT, a), 3)
		KitB.draw_text(self, Vector2(c.x - tw3 * 0.5, c.y + 64.0 * ui), note, _font, fs3, Color(KitB.CREAM, 0.75 * a), 3)
		draw_arc(rc, rr, 0.0, TAU, 40, Color(KitB.NIGHT, 0.65 * a), 6.0 * ui, true)
		draw_arc(rc, rr, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - u), 40, Color(DEATHBLOW_C, a), 3.4 * ui, true)

	## Catching on: a dark disc with a "?" and an amber ring filling round it (warmer and
	## throbbing as it nears full). alarm > 0: it has seen them; a red disc with a "!" that
	## swells in and fades out over ALARM seconds.
	const ALARM := 1.4
	func _awareness(p: Vector2, ui: float, f: float, alarm: float) -> void:
		var r := 10.0 * ui
		if alarm > 0.0:
			var u := clampf(alarm / ALARM, 0.0, 1.0)
			var a := M2.sstep(0.0, 0.3, u)
			r *= 1.0 + 0.5 * M2.sstep(0.8, 1.0, u)
			draw_circle(p, r + 2.5 * ui, Color(KitB.NIGHT, 0.75 * a))
			draw_circle(p, r, Color(DEATHBLOW_C, 0.95 * a))
			draw_circle(p + Vector2(0, -r * 0.3), r * 0.55, Color(1, 1, 1, 0.12 * a))
			_glyph(p, "!", 17.0 * ui * r / (10.0 * ui), Color(1.0, 0.95, 0.85, a))
			return
		var warm := Color(1.0, 0.84, 0.42).lerp(Color(1.0, 0.5, 0.15), M2.sstep(0.5, 1.0, f))
		if f > 0.7:
			warm = warm.lightened(0.3 * (0.5 + 0.5 * sin(_t * 12.0)))
		draw_circle(p, r + 2.0 * ui, Color(KitB.NIGHT, 0.6))
		draw_circle(p, r, Color(0.12, 0.08, 0.05, 0.72))
		draw_arc(p, r - 1.2 * ui, -PI * 0.5, -PI * 0.5 + TAU * f, 32, warm, 3.0 * ui, true)
		_glyph(p, "?", 14.0 * ui, Color(warm, 0.55 + 0.45 * f))

	## One character, centred on p.
	func _glyph(p: Vector2, text: String, fs: float, col: Color) -> void:
		var tw := KitB.measure(text, _font, fs)
		KitB.draw_text(self, Vector2(p.x - tw * 0.5, p.y + fs * 0.36), text, _font, fs, col, 2)

	## The red sigil: an eight-pointed star with a mark in the middle, swelling in as it appears.
	func _perilous(p: Vector2, ui: float, left: float) -> void:
		var s := 17.0 * ui * (1.0 + 0.08 * sin(_t * 18.0))
		var pts := PackedVector2Array()
		for i in 16:
			var a := i * TAU / 16.0 - PI * 0.5
			var rad := s if i % 2 == 0 else s * 0.46
			if i % 4 == 0:
				rad *= 1.25
			pts.append(p + Vector2(cos(a), sin(a)) * rad)
		var glow := PackedVector2Array()
		for q in pts:
			glow.append(p + (q - p) * 1.22)
		draw_colored_polygon(glow, Color(DEATHBLOW_C, 0.28 + 0.12 * sin(_t * 18.0)))
		draw_colored_polygon(pts, Color(0.62, 0.05, 0.03, 0.95))
		var inner := PackedVector2Array()
		for q in pts:
			inner.append(p + (q - p) * 0.78)
		draw_colored_polygon(inner, DEATHBLOW_C)
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color(KitB.NIGHT, 0.85), 1.6 * ui, true)
		# The mark: a bar and a dot.
		draw_rect(Rect2(p.x - 1.8 * ui, p.y - s * 0.5, 3.6 * ui, s * 0.62), Color(1.0, 0.93, 0.8))
		draw_circle(Vector2(p.x, p.y + s * 0.36), 2.2 * ui, Color(1.0, 0.93, 0.8))
		if left < 0.2:
			draw_arc(p, s * 1.45, 0.0, TAU, 32, Color(DEATHBLOW_C, left / 0.2), 2.0 * ui, true)
