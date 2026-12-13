# Draws the game's icon (a golden horseshoe on a burgundy badge) to res://icon.png.
#   godot --headless --path . --script res://tools/make_icon.gd
extends SceneTree

const SIZE := 256


func _init() -> void:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var burgundy := Color8(0x7a, 0x1f, 0x2b)
	var burgundy_dark := Color8(0x4f, 0x12, 0x1b)
	var gold := Color8(0xe9, 0xb9, 0x4a)
	var gold_dark := Color8(0xa8, 0x7a, 0x22)
	var cream := Color8(0xf6, 0xe9, 0xc8)
	for y in SIZE:
		for x in SIZE:
			# Coordinates from -1..1, y up.
			var p := Vector2((x + 0.5) / SIZE * 2.0 - 1.0, 1.0 - (y + 0.5) / SIZE * 2.0)
			var aa := 2.0 / SIZE
			# Badge: a rounded square.
			var q := p.abs() - Vector2(0.62, 0.62)
			var d_badge := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - 0.3
			var col := Color(0, 0, 0, 0)
			var a_badge := 1.0 - smoothstep(-aa, aa, d_badge)
			if a_badge > 0.0:
				var shade := clampf(0.5 + p.y * 0.5, 0.0, 1.0)
				col = burgundy_dark.lerp(burgundy, shade)
				# Gold rim.
				var rim := 1.0 - smoothstep(0.0, aa * 2.0, absf(d_badge + 0.075) - 0.035)
				col = col.lerp(gold_dark.lerp(gold, shade), rim)
				# Horseshoe: an arch (upper half ring) with two legs, open at the bottom.
				var c := Vector2(0.0, 0.08)
				var r_mid := 0.36
				var half_w := 0.105
				var d_shoe: float
				var rel := p - c
				if rel.y >= 0.0:
					d_shoe = absf(rel.length() - r_mid) - half_w
				else:
					var leg := Vector2(absf(rel.x) - r_mid, rel.y)
					# Legs run down to y = -0.46 and flare out slightly at the heel.
					var dy := maxf(-leg.y - 0.46, 0.0)
					d_shoe = Vector2(maxf(absf(leg.x + leg.y * 0.12) - half_w, 0.0), dy).length() + minf(absf(leg.x + leg.y * 0.12) - half_w, 0.0)
				var a_shoe := 1.0 - smoothstep(-aa, aa, d_shoe)
				var shoe_col := gold_dark.lerp(gold, clampf(0.55 + p.y * 0.6 - p.x * 0.25, 0.0, 1.0))
				# A lighter bevel along the inner edge.
				shoe_col = shoe_col.lerp(cream, 0.55 * (1.0 - smoothstep(0.0, 0.05, absf(d_shoe + 0.085))))
				col = col.lerp(shoe_col, a_shoe)
				# Nail holes.
				for ang in [0.5, 1.05, 1.57, 2.09, 2.64]:
					var n := c + Vector2(cos(ang), sin(ang)) * r_mid
					col = col.lerp(burgundy_dark, 1.0 - smoothstep(0.022, 0.022 + aa * 1.5, (p - n).length()))
				for side in [-1.0, 1.0]:
					var n2 := Vector2(side * (r_mid + 0.02), -0.14)
					col = col.lerp(burgundy_dark, 1.0 - smoothstep(0.022, 0.022 + aa * 1.5, (p - n2).length()))
				col.a = a_badge
			img.set_pixel(x, y, col)
	var err := img.save_png("res://icon.png")
	print("icon saved err=", err)
	quit()
