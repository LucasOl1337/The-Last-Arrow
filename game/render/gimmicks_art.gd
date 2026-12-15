extends Node2D

## Pixel-art 960x540 renderer for all 23 arena gimmicks.
## Draws directly in 1600x900 arena coordinates snapped to PixelScreen.UNIT so
## every bevel, spark, chain link, beam and halo aligns cleanly to the 960x540 grid.

const PixelScreen := preload("res://render/pixel_screen.gd")
const Maps := preload("res://sim/maps.gd")
const Gimmicks := preload("res://sim/gimmicks.gd")
const U := PixelScreen.UNIT

var motion := true
var _state: Dictionary = {}
var _clock := 0.0
var _dark_layer: Node2D = null


## Companion overlay placed above fighters (and below curtain) for Darkness
## lighting cutouts and foreground Lava/Tornado glow.
class DarkOverlay extends Node2D:
	const U := PixelScreen.UNIT
	const Maps := preload("res://sim/maps.gd")
	var state: Dictionary = {}
	var clock := 0.0

	func _draw() -> void:
		if state.is_empty():
			return
		var g: Dictionary = state.get("gimmicks", {})
		var orbs: Dictionary = state.get("orbs", {})
		var g_dark: float = g.get("darkness", 0.0) if not g.is_empty() else 0.0
		var orb_dark: float = clampf(float(orbs.get("dark", 0.0)), 0.0, 1.0) * 0.88
		var darkness: float = maxf(g_dark, orb_dark)
		if darkness <= 0.01:
			return
		# Unified pixel-stepped light mask cooperating with both arena Darkness (B4)
		# and Dark Orb (B2), preserving halos for lanterns, prisms, chests, arrows & fighters.
		var lights: Array = []
		for lan: Dictionary in g.get("lanterns", []):
			if lan.state in ["hanging", "falling"]:
				lights.append({"pos": lan.pos, "r": lan.light_radius, "warm": true})
		for pool: Dictionary in g.get("fire_pools", []):
			lights.append({"pos": pool.pos - Vector2(0, 12), "r": pool.light_radius, "warm": true})
		for f: Dictionary in state.get("fighters", []):
			if not f.alive or f.get("stealth", false):
				continue
			if f.get("mirror", false) and float(f.get("cloak_alpha", 1.0)) <= 0.30:
				continue
			lights.append({"pos": f.pos, "r": 165.0 if orb_dark > g_dark else 135.0, "warm": false})
		for a: Dictionary in state.get("arrows", []):
			if not a.stuck or a.kind != "normal" or a.get("armed", false):
				var glowing: bool = a.kind in ["laser", "bolt", "bomb", "super_bomb", "trigger", "prism"] or a.get("armed", false)
				lights.append({"pos": a.pos, "r": 110.0 if glowing else 60.0, "warm": a.kind in ["bomb", "super_bomb", "trigger"]})
		for orb: Dictionary in g.get("exploding_orbs", []):
			if orb.alive:
				lights.append({"pos": orb.pos, "r": 115.0, "warm": true})
		for p: Dictionary in state.get("prisms", []):
			lights.append({"pos": p.pos, "r": 165.0, "warm": false})
		for c: Dictionary in state.get("chests", []):
			lights.append({"pos": c.pos, "r": 95.0, "warm": true})
		var lava: Dictionary = g.get("lava", {})
		var lava_active: bool = lava.get("active", false) or orbs.get("lava_phase", "idle") != "idle"
		var eff_lava_y: float = Maps.HEIGHT + 100.0
		if lava.get("active", false):
			eff_lava_y = minf(eff_lava_y, float(lava.y))
		if orbs.get("lava_phase", "idle") != "idle":
			eff_lava_y = minf(eff_lava_y, float(orbs.get("lava_y", Maps.HEIGHT)))
		var cell := 20.0
		var cols := int(ceilf(Maps.WIDTH / cell))
		var rows := int(ceilf(Maps.HEIGHT / cell))
		var flicker := sin(clock * 11.0) * 6.0
		for row in rows:
			var y := row * cell
			var cy := y + cell * 0.5
			var run_start := -1
			var run_alpha := -1.0
			for col in cols + 1:
				var alpha := -1.0
				if col < cols:
					var cx := col * cell + cell * 0.5
					var lit := 0.0
					if lava_active and cy > eff_lava_y - 160.0:
						lit = maxf(lit, clampf(1.0 - maxf(0.0, eff_lava_y - cy) / 160.0, 0.0, 1.0))
					for l: Dictionary in lights:
						var rad: float = l.r + (flicker if l.warm else 0.0)
						var dist := Maps.delta(Vector2(cx, cy), l.pos).length()
						if dist < rad:
							var k := 1.0 - dist / rad
							lit = maxf(lit, k * k * 1.45)
					# Quantize darkness to 4 pixel-art dither bands
					var raw := darkness * clampf(1.0 - lit, 0.0, 1.0)
					alpha = roundf(raw * 4.0) * 0.25
				if not is_equal_approx(alpha, run_alpha):
					if run_start >= 0 and run_alpha > 0.01:
						draw_rect(Rect2(run_start * cell, y, (col - run_start) * cell, cell),
								Color(0.03, 0.02, 0.07, run_alpha))
					run_start = col
					run_alpha = alpha
		# Warm golden halos on lit lanterns/fire
		for l: Dictionary in lights:
			if l.warm:
				draw_circle(l.pos, l.r * 0.32, Color(1.0, 0.78, 0.34, 0.11))


func create_dark_overlay() -> Node2D:
	if _dark_layer == null:
		_dark_layer = DarkOverlay.new()
	return _dark_layer


func reset() -> void:
	_state = {}
	if _dark_layer != null:
		_dark_layer.state = {}
		_dark_layer.queue_redraw()
	queue_redraw()


func present(state: Dictionary, clock: float) -> void:
	_state = state
	_clock = clock if motion else 0.0
	queue_redraw()
	if _dark_layer != null:
		_dark_layer.state = state
		_dark_layer.clock = _clock
		_dark_layer.queue_redraw()


func _snap(v: float) -> float:
	return roundf(v / U) * U


func _px_rect(r: Rect2, color: Color) -> void:
	draw_rect(Rect2(_snap(r.position.x), _snap(r.position.y),
			maxf(U, _snap(r.size.x)), maxf(U, _snap(r.size.y))), color)


func _bevel_box(r: Rect2, dark: Color, mid: Color, light: Color, rim: Color) -> void:
	var x := _snap(r.position.x)
	var y := _snap(r.position.y)
	var w := maxf(4.0 * U, _snap(r.size.x))
	var h := maxf(4.0 * U, _snap(r.size.y))
	draw_rect(Rect2(x, y, w, h), dark)
	draw_rect(Rect2(x + U, y + U, w - 2.0 * U, h - 2.0 * U), mid)
	draw_rect(Rect2(x + U, y + U, w - 2.0 * U, 2.0 * U), light)
	draw_rect(Rect2(x + U, y + U, 2.0 * U, h - 2.0 * U), light)
	draw_rect(Rect2(x + 2.0 * U, y + U, w - 4.0 * U, U), rim)


func _dashed_box(r: Rect2, color: Color) -> void:
	var x := _snap(r.position.x)
	var y := _snap(r.position.y)
	var w := _snap(r.size.x)
	var h := _snap(r.size.y)
	var step := 6.0 * U
	var seg := 3.0 * U
	var cx := x
	while cx < x + w:
		var sw := minf(seg, x + w - cx)
		draw_rect(Rect2(cx, y, sw, U), color)
		draw_rect(Rect2(cx, y + h - U, sw, U), color)
		cx += step
	var cy := y
	while cy < y + h:
		var sh := minf(seg, y + h - cy)
		draw_rect(Rect2(x, cy, U, sh), color)
		draw_rect(Rect2(x + w - U, cy, U, sh), color)
		cy += step


func _draw() -> void:
	if _state.is_empty():
		return
	var g: Dictionary = _state.get("gimmicks", {})
	if g.is_empty():
		return
	_draw_wind(g.get("wind", {}))
	_draw_tornados(g.get("tornados", []))
	_draw_mud(g.get("mud_zones", []))
	_draw_hot_coals(g.get("hot_coals", []))
	_draw_ghost_platforms(g.get("ghost_platforms", []))
	_draw_cracked_platforms(g.get("cracked_platforms", []))
	_draw_moving_platforms(g.get("moving_platforms", []))
	_draw_loop_platforms(g.get("loop_platforms", []))
	_draw_rotate_platforms(g.get("rotate_centers", []), g.get("rotate_platforms", []))
	_draw_switch_blocks(g)
	_draw_shift_blocks(g.get("shift_blocks", []))
	_draw_sensor_blocks(g.get("sensor_blocks", []))
	_draw_proximity_blocks(g.get("proximity_blocks", []))
	_draw_moon_glass(g.get("moon_glass", []))
	_draw_cataclysm_blocks(g.get("cataclysm_blocks", []))
	_draw_jump_pads(g.get("jump_pads", []))
	_draw_icicles(g.get("icicles", []))
	_draw_spikeballs(g.get("spikeballs", []))
	_draw_lanterns_and_fire(g.get("lanterns", []), g.get("fire_pools", []))
	_draw_exploding_orbs(g.get("exploding_orbs", []))
	_draw_lava(g.get("lava", {}))


func _draw_wind(wind: Dictionary) -> void:
	if not wind.get("active", false) or not wind.get("blowing", false):
		return
	var dir: Vector2 = wind.dir
	var speed := 340.0 * _clock
	for i in 14:
		var lane_y := fposmod(65.0 * i + 30.0, Maps.HEIGHT)
		var lane_x := fposmod(i * 197.0 + dir.x * speed, Maps.WIDTH)
		var len_px := 48.0 + float(i % 3) * 26.0
		_px_rect(Rect2(lane_x, lane_y, len_px, 2.0 * U), Color(0.84, 0.96, 1.0, 0.28))
		_px_rect(Rect2(lane_x + 8.0, lane_y + 2.0 * U, len_px * 0.6, U), Color(0.70, 0.90, 0.98, 0.16))


func _draw_tornados(tornados: Array) -> void:
	for t: Dictionary in tornados:
		var base: Vector2 = t.pos
		var w: float = t.width
		var h: float = t.height
		var phase: float = t.phase
		var bands := 14
		for i in bands:
			var frac := float(i) / float(bands)
			var y := base.y - frac * h
			var bw := lerpf(w * 0.35, w * 0.95, frac)
			var sway := sin(phase * 2.5 + frac * 7.0) * (8.0 + frac * 14.0)
			var alpha := 0.22 + 0.22 * (1.0 - absf(frac - 0.5) * 1.6)
			_px_rect(Rect2(base.x - bw * 0.5 + sway, y, bw, 3.0 * U), Color(0.72, 0.95, 0.98, alpha))
			if i % 2 == 0:
				_px_rect(Rect2(base.x - bw * 0.25 - sway * 0.6, y - 2.0 * U, bw * 0.5, 2.0 * U),
						Color(0.92, 1.0, 1.0, alpha * 0.8))


func _draw_mud(zones: Array) -> void:
	for m: Dictionary in zones:
		var r: Rect2 = m.rect
		_px_rect(r, Color("2a1d15"))
		_px_rect(Rect2(r.position.x, r.position.y, r.size.x, 4.0 * U), Color("4f3624"))
		_px_rect(Rect2(r.position.x + 2.0 * U, r.position.y + U, r.size.x - 4.0 * U, 2.0 * U), Color("6d4c33"))
		var count := maxi(2, int(r.size.x / 55.0))
		for i in count:
			var bx := r.position.x + (i + 0.5) * (r.size.x / count)
			var bob := absf(sin(_clock * 3.0 + i * 1.7)) * 4.0 * U
			_px_rect(Rect2(bx - 3.0 * U, r.position.y - bob, 6.0 * U, 3.0 * U), Color("7d593c"))


func _draw_hot_coals(coals: Array) -> void:
	for c: Dictionary in coals:
		var r: Rect2 = c.rect
		_px_rect(r, Color("240b0e"))
		_px_rect(Rect2(r.position.x + U, r.position.y + U, r.size.x - 2.0 * U, r.size.y - 2.0 * U), Color("7b1c18"))
		var pulse := 0.5 + 0.5 * sin(_clock * 8.0)
		var glow := Color("e6511c").lerp(Color("ffb938"), pulse)
		_px_rect(Rect2(r.position.x + 2.0 * U, r.position.y + U, r.size.x - 4.0 * U, 3.0 * U), glow)
		var sparks := maxi(3, int(r.size.x / 40.0))
		for i in sparks:
			var sx := r.position.x + fposmod(i * 43.0 + _clock * 14.0, maxf(10.0, r.size.x - 6.0))
			var sy := r.position.y - fposmod(_clock * 45.0 + i * 19.0, 26.0)
			_px_rect(Rect2(sx, sy, 2.0 * U, 2.0 * U), Color("ffe97d"))


func _draw_jump_pads(pads: Array) -> void:
	for pad: Dictionary in pads:
		var p: Vector2 = pad.pos
		var w: float = pad.width
		var stretch: float = float(pad.anim) / float(Gimmicks.JUMP_PAD_ANIM)
		var lift := stretch * 14.0
		# Base plate
		_bevel_box(Rect2(p.x - w * 0.5, p.y - 8.0, w, 8.0),
				Color("151d2a"), Color("3d4e66"), Color("6c84a1"), Color("a8c3df"))
		# Spring coils
		var coil_h := 10.0 + lift
		for i in 3:
			var cy := p.y - 8.0 - (i + 1) * (coil_h / 3.5)
			_px_rect(Rect2(p.x - w * 0.28, cy, w * 0.56, 2.0 * U), Color("d59f43"))
		# Top launch cap
		var cap_y := p.y - 16.0 - lift
		_bevel_box(Rect2(p.x - w * 0.46, cap_y, w * 0.92, 9.0),
				Color("1f1916"), Color("d96b27"), Color("ffb946"), Color("fff0a6"))
		# Upward chevron glow
		_px_rect(Rect2(p.x - 2.0 * U, cap_y - 4.0 * U, 4.0 * U, 2.0 * U), Color("fff6c2"))


func _draw_cracked_platforms(plats: Array) -> void:
	for p: Dictionary in plats:
		var r: Rect2 = p.rect
		if p.state == "dead":
			var prog := 1.0 - float(p.timer) / float(Gimmicks.CRACK_RESPAWN_TICKS)
			_dashed_box(r, Color(0.75, 0.84, 0.92, 0.22 + prog * 0.45))
			continue
		var dr := Rect2(r.position.x + p.shake, p.home_y + p.shift, r.size.x, r.size.y)
		_bevel_box(dr, Color("1b1d28"), Color("5a6275"), Color("8b96ad"), Color("c6d4e6"))
		# Crack lines intensify while shaking
		var crack_col := Color("ffcf70") if p.state == "shaking" else Color("1b1d28")
		var mid_x := dr.get_center().x
		_px_rect(Rect2(mid_x - 2.0 * U, dr.position.y + 2.0 * U, 2.0 * U, dr.size.y * 0.55), crack_col)
		_px_rect(Rect2(mid_x, dr.position.y + dr.size.y * 0.45, 2.0 * U, dr.size.y * 0.45), crack_col)


func _draw_icicles(icicles: Array) -> void:
	for ic: Dictionary in icicles:
		if ic.state == "broken":
			continue
		var p: Vector2 = ic.pos + Vector2(ic.shake, 0.0)
		var h: Vector2 = ic.half
		# Pixel-stepped faceted icicle spike
		for step in 6:
			var frac := float(step) / 6.0
			var sw := lerpf(h.x * 1.9, 3.0 * U, frac)
			var sy := p.y - h.y + frac * (h.y * 2.0)
			var sh := (h.y * 2.0) / 6.0 + 1.0
			_px_rect(Rect2(p.x - sw * 0.5, sy, sw, sh), Color("2b638f"))
			_px_rect(Rect2(p.x - sw * 0.35, sy, sw * 0.55, sh), Color("6cd4f5"))
			_px_rect(Rect2(p.x - sw * 0.25, sy, maxf(U, sw * 0.2), sh), Color("e6ffff"))


func _draw_switch_blocks(g: Dictionary) -> void:
	var flash: int = g.get("switch_flash", 0)
	var blink_on := flash > 0 and ((flash / Gimmicks.SWITCH_FLASH_INTERVAL) % 2 == 0)
	for blk: Dictionary in g.get("switch_blocks", []):
		var r: Rect2 = blk.rect
		var is_red: bool = blk.group == "red"
		var dark := Color("3b101b") if is_red else Color("0f2242")
		var mid := Color("c93842") if is_red else Color("2b78d4")
		var light := Color("ff6b6b") if is_red else Color("63b8ff")
		var rim := Color("ffe3a3") if blink_on else (Color("ffb3b3") if is_red else Color("b5e8ff"))
		if blk.solid:
			_bevel_box(r, dark, mid, light, rim)
			var c := r.get_center()
			_px_rect(Rect2(c.x - 5.0 * U, c.y - 5.0 * U, 10.0 * U, 10.0 * U), rim)
		else:
			_px_rect(r, Color(mid, 0.22 if blink_on else 0.08))
			_dashed_box(r, Color(light, 0.9 if blink_on else 0.45))
	for trig: Dictionary in g.get("switch_triggers", []):
		var p: Vector2 = trig.pos
		var col := Color("ff5c66") if g.get("switch_active", "red") == "red" else Color("54b4ff")
		_bevel_box(Rect2(p.x - 16.0, p.y - 16.0, 32.0, 32.0), Color("161822"), col, Color("fff3c4"), Color.WHITE)


func _draw_shift_blocks(blocks: Array) -> void:
	for blk: Dictionary in blocks:
		# Guide rail between home and target
		var a: Vector2 = blk.home + blk.rect.size * 0.5
		var b: Vector2 = blk.target + blk.rect.size * 0.5
		draw_line(a, b, Color(0.45, 0.42, 0.50, 0.45), 3.0 * U)
		var r := Rect2(blk.rect.position + Vector2(blk.shake, 0.0), blk.rect.size)
		var accent := Color("ff9e42") if blk.state in ["shaking", "moving"] else Color("8a7b6e")
		_bevel_box(r, Color("17131a"), Color("4a414a"), Color("746770"), accent)
		var c := r.get_center()
		_px_rect(Rect2(c.x - 10.0 * U, c.y - 10.0 * U, 20.0 * U, 20.0 * U), Color("282029"))
		_px_rect(Rect2(c.x - 5.0 * U, c.y - 5.0 * U, 10.0 * U, 10.0 * U), accent)


func _draw_moving_platforms(plats: Array) -> void:
	for p: Dictionary in plats:
		var a: Vector2 = p.start + p.size * 0.5
		var b: Vector2 = p.end + p.size * 0.5
		draw_line(a, b, Color(0.7, 0.62, 0.45, 0.35), 2.0 * U)
		var r := Rect2(p.pos + Vector2(p.shake, 0.0), p.size)
		_bevel_box(r, Color("1d1713"), Color("7a5436"), Color("b07f4c"), Color("ebd296"))


func _draw_loop_platforms(plats: Array) -> void:
	for p: Dictionary in plats:
		var r := Rect2(p.pos.x, p.pos.y + p.sink, p.size.x, p.size.y)
		_bevel_box(r, Color("10212b"), Color("2a6678"), Color("4ca6b5"), Color("b3f5f0"))


func _draw_rotate_platforms(centers: Array, plats: Array) -> void:
	for c: Dictionary in centers:
		var cp: Vector2 = c.center
		draw_circle(cp, 14.0, Color("1d2438"))
		draw_circle(cp, 9.0, Color("8fb5e6"))
		draw_circle(cp, 4.0, Color("e6f7ff"))
	for p: Dictionary in plats:
		var c: Dictionary = centers[p.center_id]
		draw_line(c.center, p.pos, Color(0.55, 0.72, 0.92, 0.45), 2.0 * U)
		var r := Rect2(p.pos - p.size * 0.5, p.size)
		_bevel_box(r, Color("182038"), Color("49669c"), Color("86aee8"), Color("e0f2ff"))


func _draw_ghost_platforms(plats: Array) -> void:
	for p: Dictionary in plats:
		var r: Rect2 = p.rect
		var a: float = p.alpha
		if p.solid:
			_bevel_box(r, Color(0.10, 0.16, 0.28, a), Color(0.32, 0.72, 0.86, a),
					Color(0.64, 0.94, 1.0, a), Color(0.90, 1.0, 1.0, a))
		else:
			_dashed_box(r, Color(0.55, 0.88, 1.0, 0.35))


func _draw_moon_glass(blocks: Array) -> void:
	for blk: Dictionary in blocks:
		if not blk.intact:
			continue
		var r: Rect2 = blk.rect
		var flash: bool = blk.flash > 0
		var mid := Color("e6fcff") if flash else Color("6eb8e8")
		var light := Color.WHITE if flash else Color("b8ebff")
		_bevel_box(r, Color("1d3254"), Color(mid, 0.82), Color(light, 0.92), Color.WHITE)
		# Diagonal crystalline facets
		for i in 4:
			var ox := r.position.x + 8.0 * U + float(i) * 8.0 * U
			if ox < r.end.x - 6.0 * U:
				_px_rect(Rect2(ox, r.position.y + 4.0 * U, 2.0 * U, r.size.y - 8.0 * U),
						Color(1.0, 1.0, 1.0, 0.35))


func _draw_proximity_blocks(blocks: Array) -> void:
	for blk: Dictionary in blocks:
		var r: Rect2 = blk.rect
		if blk.solid:
			_bevel_box(r, Color("1d1433"), Color("5a448c"), Color("8e74c7"), Color("d7c7ff"))
			var c := r.get_center()
			_px_rect(Rect2(c.x - 4.0 * U, c.y - 4.0 * U, 8.0 * U, 8.0 * U), Color("e6dcff"))
		else:
			_px_rect(r, Color(0.45, 0.34, 0.78, 0.12))
			_dashed_box(r, Color(0.74, 0.62, 1.0, 0.62))


func _draw_sensor_blocks(blocks: Array) -> void:
	for blk: Dictionary in blocks:
		var r: Rect2 = blk.rect
		var start: Vector2 = r.get_center()
		var end: Vector2 = start + blk.beam_dir * blk.beam_range
		var beam_col := Color(1.0, 0.25, 0.32, blk.lines_alpha if blk.state == "armed" else 0.95)
		draw_line(start, end, beam_col, 2.0 * U)
		_bevel_box(r, Color("17131c"), Color("3d3345"), Color("665873"),
				Color("ff4757") if blk.state != "armed" else Color("a89ab5"))
		_px_rect(Rect2(start.x - 5.0 * U, start.y - 5.0 * U, 10.0 * U, 10.0 * U),
				Color("ff4757") if blk.state != "armed" else Color("ff9e7d"))


func _draw_cataclysm_blocks(blocks: Array) -> void:
	for blk: Dictionary in blocks:
		if blk.state == "gone":
			continue
		var r := Rect2(blk.rect.position + Vector2(blk.shake, 0.0), blk.rect.size)
		var rim := Color("ff5ce1") if blk.state == "shaking" else Color("b464ff")
		_bevel_box(r, Color("140a1f"), Color("361d4d"), Color("5c327d"), rim)
		var c := r.get_center()
		_px_rect(Rect2(c.x - 6.0 * U, c.y - 2.0 * U, 12.0 * U, 4.0 * U),
				Color("ffe27a") if blk.state == "shaking" else rim)


func _draw_spikeballs(balls: Array) -> void:
	for sb: Dictionary in balls:
		if not sb.alive:
			continue
		var anchor: Vector2 = sb.anchor
		var pos: Vector2 = sb.pos
		var delta := pos - anchor
		var links := maxi(2, int(delta.length() / Gimmicks.SPIKE_LINK_STEP) * 2)
		for i in range(1, links):
			var lp := anchor + delta * (float(i) / float(links))
			_px_rect(Rect2(lp.x - 3.0 * U, lp.y - 3.0 * U, 6.0 * U, 6.0 * U), Color("272936"))
			_px_rect(Rect2(lp.x - 2.0 * U, lp.y - 2.0 * U, 4.0 * U, 4.0 * U), Color("798296"))
		# Anchor bolt
		_px_rect(Rect2(anchor.x - 5.0 * U, anchor.y - 5.0 * U, 10.0 * U, 10.0 * U), Color("586070"))
		# Spiked iron ball
		draw_circle(pos, sb.radius, Color("191b24"))
		draw_circle(pos, sb.radius - 3.0, Color("4b5263"))
		draw_circle(pos - Vector2(4, 4), sb.radius * 0.35, Color("939eb5"))
		for s in 8:
			var ang: float = sb.angle * 2.0 + s * (TAU / 8.0)
			var tip: Vector2 = pos + Vector2(cos(ang), sin(ang)) * (sb.radius + 9.0)
			var base: Vector2 = pos + Vector2(cos(ang), sin(ang)) * (sb.radius - 2.0)
			draw_line(base, tip, Color("d8e1f0"), 3.0 * U)


func _draw_lanterns_and_fire(lanterns: Array, pools: Array) -> void:
	for lan: Dictionary in lanterns:
		if lan.state == "out":
			continue
		var p: Vector2 = lan.pos
		if lan.state == "hanging":
			draw_line(lan.anchor, p - Vector2(0, 14), Color("6b5a47"), 2.0 * U)
		# Halo glow
		draw_circle(p, 46.0 + sin(_clock * 9.0) * 4.0, Color(1.0, 0.72, 0.25, 0.18))
		# Lantern cage + flame
		_bevel_box(Rect2(p.x - 12.0, p.y - 16.0, 24.0, 30.0),
				Color("241712"), Color("784d2c"), Color("c48a47"), Color("ffe59e"))
		_px_rect(Rect2(p.x - 6.0, p.y - 8.0, 12.0, 16.0), Color("ff9f2e"))
		_px_rect(Rect2(p.x - 3.0, p.y - 4.0, 6.0, 9.0), Color("fff6b0"))
	for pool: Dictionary in pools:
		var p: Vector2 = pool.pos
		var w: float = pool.width
		var h: float = pool.height
		var flicker := sin(_clock * 18.0) * 4.0
		_px_rect(Rect2(p.x - w * 0.5, p.y - h * 0.55, w, h * 0.55), Color("d9381e"))
		_px_rect(Rect2(p.x - w * 0.44, p.y - h * 0.85 - flicker, w * 0.88, h * 0.65), Color("ff8c24"))
		_px_rect(Rect2(p.x - w * 0.30, p.y - h * 0.55, w * 0.60, h * 0.38), Color("fff08a"))


func _draw_exploding_orbs(orbs: Array) -> void:
	for orb: Dictionary in orbs:
		if not orb.alive:
			continue
		var p: Vector2 = orb.pos
		var r: float = orb.radius + sin(orb.pulse) * 2.5
		var core := Color("ff7b3b")
		var rim := Color("fff09e")
		if orb.kind == "lava":
			core = Color("ff3b2e")
		elif orb.kind == "dark":
			core = Color("a259ff")
		draw_circle(p, r + 8.0, Color(core, 0.22))
		draw_circle(p, r, Color("26111c"))
		draw_circle(p, r - 3.0, core)
		draw_circle(p, r * 0.45, rim)


func _draw_lava(lava: Dictionary) -> void:
	if not lava.get("active", false):
		return
	var y: float = lava.y
	if y >= Maps.HEIGHT + 40.0:
		return
	var h := Maps.HEIGHT - y + 40.0
	_px_rect(Rect2(0, y, Maps.WIDTH, h), Color("7a1515"))
	_px_rect(Rect2(0, y, Maps.WIDTH, 22.0), Color("cc3314"))
	_px_rect(Rect2(0, y, Maps.WIDTH, 10.0), Color("ff8826"))
	_px_rect(Rect2(0, y, Maps.WIDTH, 4.0), Color("fff08a"))
	# Bubbling crust crests across the surface
	var count := 20
	for i in count:
		var bx := fposmod(i * 80.0 + _clock * 22.0, Maps.WIDTH)
		var bh := 4.0 + absf(sin(_clock * 4.5 + i * 1.1)) * 8.0
		_px_rect(Rect2(bx, y - bh, 18.0, bh), Color("ff9d2e"))
		_px_rect(Rect2(bx + 3.0, y - bh, 10.0, 3.0 * U), Color("fff7b3"))
