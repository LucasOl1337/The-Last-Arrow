extends RefCounted

## Pixel-art 960×540 rendering helpers for Pacote B2 (11 arrows, equipments,
## chest variants, brambles, prisms, shock circles, bomb traps and 5 rift orbs).
const Maps := preload("res://sim/maps.gd")
const Arsenal := preload("res://sim/arsenal.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
const Paint := preload("res://ui/palette.gd")

const U := PixelScreen.UNIT
const OUTLINE := Color("07181b")

const ARROW_PALETTE := {
	"normal": Color("ffe39a"),
	"bomb": Color("ff7750"),
	"super_bomb": Color("ff3b6b"),
	"laser": Color("48fff4"),
	"bramble": Color("58e878"),
	"drill": Color("dc9aff"),
	"bolt": Color("63efff"),
	"feather": Color("fff199"),
	"trigger": Color("ff66e8"),
	"prism": Color("b8f0ff"),
	"toy": Color("ff5c5c"),
}

const ITEM_COLORS := {
	"shield": Color("7effbd"),
	"wings": Color("d8f3ff"),
	"speed_boots": Color("ffce54"),
	"mirror": Color("c7d8ff"),
	"time_orb": Color("7ea8ff"),
	"dark_orb": Color("9b6bff"),
	"lava_orb": Color("ff6622"),
	"space_orb": Color("5de8ff"),
	"chaos_orb": Color("ff66dd"),
	"bomb_trap": Color("ff4433"),
	"gem": Color("7effd4"),
}


static func color_for(kind: String) -> Color:
	if ARROW_PALETTE.has(kind):
		return ARROW_PALETTE[kind]
	return ITEM_COLORS.get(kind, Paint.GOLD)


static func _px(canvas: CanvasItem, q: Vector2i, c: Color, w := 1, h := 1) -> void:
	canvas.draw_rect(Rect2(Vector2(q) * U, Vector2(w, h) * U), c)


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / U), floori(p.y / U))


static func _wrap(p: Vector2, margin: float) -> Array[Vector2]:
	var offsets: Array[Vector2] = [Vector2.ZERO]
	if p.x < margin or p.x > Maps.WIDTH - margin:
		offsets.append(Vector2(Maps.WIDTH if p.x < margin else -Maps.WIDTH, 0))
	if p.y < margin or p.y > Maps.HEIGHT - margin:
		var dy := Vector2(0, Maps.HEIGHT if p.y < margin else -Maps.HEIGHT)
		for i in offsets.size():
			offsets.append(offsets[i] + dy)
	return offsets


## Pixel-art wings drawn behind an archer's torso (called from cast.gd).
static func draw_wings(canvas: CanvasItem, feet: Vector2, half: Vector2, facing: int,
		grounded: bool, clock: float, alpha: float) -> void:
	if alpha <= 0.05:
		return
	var back_x := -facing
	var flap := 0 if grounded else roundi(sin(clock * 22.0) * 4.0)
	var base := _cell(feet - Vector2(0.0, half.y * 1.15))
	var feather := Color("f0fbff", alpha)
	var shade := Color("88c9e8", alpha)
	var rim := Color(OUTLINE, alpha)
	for side_mul in [1, -1]:
		var dir_x := back_x if side_mul == 1 else back_x
		var y_off := -2 + flap if side_mul == 1 else 2 - flap / 2
		var x_shift := dir_x * (5 if side_mul == 1 else 3)
		for row in 4:
			var span := 8 - row
			var start_x := base.x + x_shift + (0 if dir_x > 0 else -span)
			var y := base.y + y_off + row * 2
			_px(canvas, Vector2i(start_x - 1, y - 1), rim, span + 2, 3)
			_px(canvas, Vector2i(start_x, y), feather if row < 2 else shade, span, 2)


## Equipment accents drawn on top/around fighters (speed boots, hyper trail, mirror glint).
static func draw_fighter_gear(canvas: CanvasItem, f: Dictionary, clock: float, motion: bool) -> void:
	var alpha: float = f.get("cloak_alpha", 1.0) if f.get("mirror", false) else 1.0
	if f.get("speed_boots", false):
		var soles: Vector2 = f.pos + Vector2(0.0, f.half.y - 3.0)
		var gold := Color("ffce54", alpha)
		var bright := Color("fff4c2", alpha)
		for shift in _wrap(soles, 32.0):
			var q := _cell(soles + shift)
			_px(canvas, q + Vector2i(-5, -1), OUTLINE, 11, 4)
			_px(canvas, q + Vector2i(-4, 0), gold, 3, 2)
			_px(canvas, q + Vector2i(2, 0), gold, 3, 2)
			_px(canvas, q + Vector2i(-4, 0), bright, 1, 1)
			_px(canvas, q + Vector2i(2, 0), bright, 1, 1)
			if motion and absf(f.vel.x) > 120.0:
				var dir := -int(signf(f.vel.x))
				for k in 3:
					var phase := fposmod(clock * 16.0 + k * 0.33, 1.0)
					var trail := q + Vector2i(dir * roundi(6.0 + phase * 14.0), -k * 2)
					_px(canvas, trail, Color("84f4ff", alpha), 3 - k, 1)
	if f.get("hyper", false) and motion:
		var back: Vector2 = -f.vel.normalized() if f.vel.length_squared() > 1.0 else Vector2(-f.facing, 0)
		for k in 3:
			var p: Vector2 = f.pos + back * (14.0 + k * 12.0)
			var q := _cell(p)
			_px(canvas, q - Vector2i(2, 1), Color("75f5ff" if k == 0 else "ffe39a", 0.85), 4 - k, 2)
	if f.get("mirror", false) and motion and fposmod(clock * 1.4 + f.id * 0.3, 1.0) < 0.16:
		var q := _cell(f.pos + Vector2(0, -10))
		_px(canvas, q + Vector2i(-2, 0), Color("d9ebff", 0.75), 5, 1)
		_px(canvas, q + Vector2i(0, -2), Color("d9ebff", 0.75), 1, 5)


## Extra visuals per arrow (blinking bomb fuse, trigger eye, laser beam, drill sparks, feather trail).
static func draw_arrow_extras(canvas: CanvasItem, a: Dictionary, clock: float, motion: bool) -> void:
	var kind: String = a.kind
	var pos: Vector2 = a.pos
	if a.get("armed", false) and kind in ["bomb", "super_bomb"]:
		var max_f := float(Arsenal.SUPER_BOMB_FUSE if kind == "super_bomb" else Arsenal.BOMB_FUSE)
		var ratio := clampf(1.0 - float(a.get("fuse", 0)) / max_f, 0.0, 1.0)
		var rate := lerpf(6.0, 28.0, ratio)
		var blink := int(floorf(clock * rate)) % 2 == 0
		var ring_col := Color("ff3b6b") if kind == "super_bomb" else Color("ff7750")
		var pulse_r := (18.0 if kind == "super_bomb" else 12.0) + ratio * 16.0
		for shift in _wrap(pos, pulse_r + 10.0):
			var q := _cell(pos + shift)
			if blink:
				_px(canvas, q - Vector2i(4, 4), OUTLINE, 9, 9)
				_px(canvas, q - Vector2i(3, 3), Paint.PALE, 7, 7)
				_px(canvas, q - Vector2i(2, 2), ring_col, 5, 5)
			else:
				_px(canvas, q - Vector2i(2, 2), ring_col, 5, 5)
			# Crisp corner telegraph ticks.
			var span := roundi(pulse_r / U)
			for d: Vector2i in [Vector2i(span, 0), Vector2i(-span, 0), Vector2i(0, span), Vector2i(0, -span)]:
				_px(canvas, q + d, Paint.PALE if blink else ring_col, 2, 2)
	elif a.get("armed", false) and kind == "trigger":
		var blink := int(floorf(clock * 8.0)) % 2 == 0
		for shift in _wrap(pos, 18.0):
			var q := _cell(pos + shift)
			_px(canvas, q - Vector2i(3, 2), OUTLINE, 7, 5)
			_px(canvas, q - Vector2i(2, 1), Color("ff66e8") if blink else Color("9e2494"), 5, 3)
			_px(canvas, q, Paint.PALE if blink else Color("ff9ef2"), 1, 1)
	elif not a.stuck and motion:
		var dir := Vector2.from_angle(a.angle)
		if kind == "laser":
			var tail := pos - dir * 72.0
			for shift in _wrap(pos, 80.0):
				canvas.draw_line(pos + shift, tail + shift, Color(0.28, 1.0, 0.96, 0.35), U * 4.5)
				canvas.draw_line(pos + shift, tail + shift, Color("48fff4"), U * 2.2)
				canvas.draw_line(pos + shift, tail + shift, Paint.PALE, U)
				var q := _cell(pos + shift)
				_px(canvas, q - Vector2i(1, 1), Paint.PALE, 3, 3)
		elif kind == "feather":
			for k in 4:
				var q := _cell(pos - dir * (10.0 + k * 9.0))
				_px(canvas, q, Color("fff199") if k < 2 else Color("b4ecff"), 2 if k == 0 else 1, 1)
		elif kind == "drill" and a.get("drilling", false):
			var q := _cell(pos)
			for k in 4:
				var ang := clock * 28.0 + k * PI * 0.5
				var off := Vector2i((Vector2.from_angle(ang) * 5.0).round())
				_px(canvas, q + off, Paint.PALE if k % 2 == 0 else Color("dc9aff"), 2, 2)
		elif kind == "bolt":
			var q := _cell(pos - dir * 12.0)
			var perp := Vector2i((dir.orthogonal() * (3.0 if int(floorf(clock * 24.0)) % 2 == 0 else -3.0)).round())
			_px(canvas, q + perp, Color("63efff"), 2, 2)


## Chest variants with distinct pixel-art trim (Large, Special, Bottomless, AutoOpen).
static func draw_chest_badge(canvas: CanvasItem, c: Dictionary, clock: float) -> void:
	var ctype: String = c.get("chest_type", "normal")
	if c.get("open", false) or ctype == "normal":
		return
	var q := _cell(c.pos)
	match ctype:
		"large":
			# Wide golden-crimson trim framing the Large chest (3 items!).
			_px(canvas, q + Vector2i(-15, -13), OUTLINE, 31, 3)
			_px(canvas, q + Vector2i(-14, -12), Color("ffce54"), 29, 1)
			_px(canvas, q + Vector2i(-15, 11), Color("ff3b6b"), 31, 2)
			for gx in [-8, 0, 8]:
				_px(canvas, q + Vector2i(gx - 1, -14), Color("ffe97f"), 3, 3)
		"special":
			_px(canvas, q + Vector2i(-13, -12), Color("c57bff"), 27, 2)
			_px(canvas, q + Vector2i(-2, -15), Color("ffce54"), 5, 3)
		"bottomless":
			var rearming: bool = c.get("rearm", 0) > 0
			var glow := Color("2b7078") if rearming else Color("48fff4")
			_px(canvas, q + Vector2i(-13, -12), glow, 27, 2)
			if not rearming and int(floorf(clock * 6.0)) % 2 == 0:
				_px(canvas, q + Vector2i(-1, -15), Paint.PALE, 3, 2)
		"auto_open":
			var pulse := int(floorf(clock * 10.0)) % 2 == 0
			_px(canvas, q + Vector2i(-12, -13), Color("ffe39a") if pulse else Color("ff9933"), 25, 2)


## Draws brambles, prisms, shock circles, bomb traps, and active rift orb world effects.
static func draw_world(canvas: CanvasItem, state: Dictionary, clock: float, motion: bool) -> void:
	var orbs: Dictionary = state.get("orbs", {})
	if orbs.get("space", 0.0) > 0.0:
		_draw_space_orb(canvas, orbs, clock)
	_draw_brambles(canvas, state.get("brambles", []), clock)
	_draw_traps(canvas, state.get("traps", []), clock)
	_draw_prisms(canvas, state.get("prisms", []), clock)
	_draw_shocks(canvas, state.get("shocks", []), clock)
	if orbs.get("lava_phase", "idle") != "idle" or orbs.get("lava_y", Maps.HEIGHT) < Maps.HEIGHT - 1.0:
		_draw_lava_orb(canvas, orbs.get("lava_y", Maps.HEIGHT), clock, motion)
	# Cooperate with GimmicksArt.DarkOverlay so Dark Orb + Darkness never double-darken halos.
	if orbs.get("dark", 0.0) > 0.0 and state.get("gimmicks", {}).is_empty():
		_draw_dark_orb(canvas, state, orbs.dark)
	var rate := Arsenal.effective_time_rate(state)
	if rate < 0.99:
		_draw_time_tint(canvas, rate, orbs.get("chaos", false), clock)


static func _draw_brambles(canvas: CanvasItem, brambles: Array, clock: float) -> void:
	for b: Dictionary in brambles:
		if b.get("delay", 0.0) > 0.0:
			continue
		var fade := clampf(b.life / 1.5, 0.0, 1.0)
		var bark := Color("1b4d2b") if fade > 0.5 else Color("2c4728")
		var vine := Color("2e8f4b") if fade > 0.5 else Color("4a6e3e")
		var hi := Color("7bf088")
		var thorn := Color("d65cff")
		var tip := Color("ffd6ff")
		for shift in _wrap(b.pos, b.radius + 10.0):
			var center: Vector2 = b.pos + shift
			var q := _cell(center)
			var r := roundi(b.radius / U * (0.78 if fade < 0.35 else 1.0))
			var sway := 1 if int(floorf(clock * 4.0 + b.pos.x * 0.05)) % 2 == 0 else 0
			# Intertwined thorny briar stems crossing diagonally + horizontally.
			var span := float(r) * U
			canvas.draw_line(center + Vector2(-span, span * 0.65), center + Vector2(span, -span * 0.65), OUTLINE, U * 3.0)
			canvas.draw_line(center + Vector2(-span, -span * 0.65), center + Vector2(span, span * 0.65), OUTLINE, U * 3.0)
			canvas.draw_line(center + Vector2(-span, span * 0.65), center + Vector2(span, -span * 0.65), bark, U * 1.8)
			canvas.draw_line(center + Vector2(-span, -span * 0.65), center + Vector2(span, span * 0.65), vine, U * 1.6)
			# Central knotted foliage cluster (organic stepped cross, not a flat square).
			_px(canvas, q - Vector2i(r - 2, r - 4), OUTLINE, (r - 2) * 2 + 1, (r - 4) * 2 + 1)
			_px(canvas, q - Vector2i(r - 4, r - 2), OUTLINE, (r - 4) * 2 + 1, (r - 2) * 2 + 1)
			_px(canvas, q - Vector2i(r - 3, r - 4), bark, (r - 3) * 2 + 1, (r - 4) * 2 + 1)
			_px(canvas, q - Vector2i(r - 4, r - 3), vine, (r - 4) * 2 + 1, (r - 3) * 2 + 1)
			_px(canvas, q - Vector2i(3, 3), hi, 3, 2)
			_px(canvas, q + Vector2i(1, 0), hi, 2, 2)
			# Sharp protruding thorns on cardinal & diagonal spikes.
			for d: Vector2i in [
				Vector2i(r, -r + sway), Vector2i(-r, r - sway),
				Vector2i(-r, -r), Vector2i(r, r),
				Vector2i(0, -r - 1), Vector2i(0, r),
				Vector2i(-r - 1, 0), Vector2i(r, 0),
			]:
				_px(canvas, q + d - Vector2i(1, 1), OUTLINE, 3, 3)
				_px(canvas, q + d, thorn, 2, 2)
				_px(canvas, q + d, tip, 1, 1)


static func _draw_prisms(canvas: CanvasItem, prisms: Array, clock: float) -> void:
	for p: Dictionary in prisms:
		var half: float = float(p.size) * 0.5
		var pulse := 0.5 + 0.5 * sin(clock * 14.0)
		var rim := Color("75f5ff").lerp(Color("f5a8ff"), pulse)
		var fill := Color(0.55, 0.90, 1.0, 0.24)
		for shift in _wrap(p.pos, half + 10.0):
			var center: Vector2 = p.pos + shift
			var rect := Rect2(center - Vector2(half, half), Vector2(p.size, p.size))
			canvas.draw_rect(rect, fill)
			canvas.draw_rect(rect, OUTLINE, false, U * 3.0)
			canvas.draw_rect(rect.grow(-U), rim, false, U * 2.0)
			# Faceted crystal diagonals.
			var tl := rect.position + Vector2(U * 3.0, U * 3.0)
			var br := rect.end - Vector2(U * 3.0, U * 3.0)
			canvas.draw_line(tl, Vector2(br.x, tl.y), Paint.PALE, U)
			canvas.draw_line(tl, Vector2(tl.x, br.y), Paint.PALE, U)
			# Crack lines once vulnerable.
			if p.get("vuln", 0.0) <= 0.0:
				var c := center
				canvas.draw_line(c - Vector2(22, 18), c + Vector2(6, -4), Paint.PALE, U)
				canvas.draw_line(c + Vector2(6, -4), c + Vector2(24, 16), Paint.PALE, U)


static func _draw_shocks(canvas: CanvasItem, shocks: Array, clock: float) -> void:
	for s: Dictionary in shocks:
		var t := 1.0 - clampf(s.life / maxf(0.01, s.max_life), 0.0, 1.0)
		var r: float = s.radius * (0.35 + 0.65 * t)
		for shift in _wrap(s.pos, s.radius + 10.0):
			var c: Vector2 = s.pos + shift
			var segs := 16
			for i in segs:
				var a0 := float(i) * TAU / segs + clock * 4.0
				var a1 := float(i + 1) * TAU / segs + clock * 4.0
				var j0 := 1.0 + 0.08 * sin(clock * 40.0 + i * 2.3)
				var j1 := 1.0 + 0.08 * sin(clock * 40.0 + (i + 1) * 2.3)
				var p0 := c + Vector2.from_angle(a0) * r * j0
				var p1 := c + Vector2.from_angle(a1) * r * j1
				canvas.draw_line(p0, p1, Color("63efff"), U * 2.0)
				if i % 2 == 0:
					canvas.draw_line(p0, p1, Paint.PALE, U)


static func _draw_traps(canvas: CanvasItem, traps: Array, clock: float) -> void:
	for t: Dictionary in traps:
		var ratio := 1.0 - float(t.fuse) / float(maxf(1, t.max_fuse))
		var blink := int(floorf(clock * lerpf(10.0, 32.0, ratio))) % 2 == 0
		var col := Paint.PALE if blink else Color("ff3b30")
		for shift in _wrap(t.pos, 32.0):
			var q := _cell(t.pos + shift)
			_px(canvas, q - Vector2i(6, 6), OUTLINE, 13, 13)
			_px(canvas, q - Vector2i(5, 5), Color("361414") if not blink else col, 11, 11)
			_px(canvas, q - Vector2i(2, 2), col, 5, 5)
			_px(canvas, q + Vector2i(0, -8), Color("ffce54"), 2, 3)


static func _draw_lava_orb(canvas: CanvasItem, lava_y: float, clock: float, motion: bool) -> void:
	var y := clampf(lava_y, 0.0, Maps.HEIGHT)
	var h := Maps.HEIGHT - y
	if h <= 1.0:
		return
	canvas.draw_rect(Rect2(0.0, y, Maps.WIDTH, h), Color("b82208", 0.88))
	canvas.draw_rect(Rect2(0.0, y, Maps.WIDTH, minf(h, 16.0)), Color("ff5c1a", 0.94))
	canvas.draw_rect(Rect2(0.0, y, Maps.WIDTH, minf(h, 5.0)), Color("ffe27a", 0.96))
	if motion:
		for i in 24:
			var bx := fposmod(i * 68.0 + sin(clock * 2.1 + i) * 14.0, Maps.WIDTH)
			var by := y + 8.0 + fposmod(i * 37.0 + clock * 18.0, maxf(10.0, h - 12.0))
			_px(canvas, _cell(Vector2(bx, by)), Color("ffaa33") if i % 2 == 0 else Color("ffe27a"), 3, 2)


static func _draw_space_orb(canvas: CanvasItem, orbs: Dictionary, clock: float) -> void:
	var offset: Vector2 = orbs.get("space_offset", Vector2.ZERO)
	var dir: Vector2 = orbs.get("space_dir", Vector2.RIGHT)
	for i in 48:
		var sx := fposmod(i * 73.1 + offset.x, Maps.WIDTH)
		var sy := fposmod(i * 41.7 + offset.y, Maps.HEIGHT)
		var q := _cell(Vector2(sx, sy))
		var col := Color("5de8ff", 0.55) if i % 3 == 0 else Color("d8b4ff", 0.45)
		var streak := Vector2i((dir * 4.0).round())
		_px(canvas, q, col, 2, 2)
		_px(canvas, q - streak, Color(col, 0.25), 2, 1)
	if int(floorf(clock * 8.0)) % 2 == 0:
		canvas.draw_rect(Rect2(0, 0, Maps.WIDTH, Maps.HEIGHT), Color("36d8ff", 0.05))


## Pixel-art darkness veil with light halos carved around fighters, glowing arrows, chests & prisms.
static func _draw_dark_orb(canvas: CanvasItem, state: Dictionary, dark_left: float) -> void:
	var lights: Array[Dictionary] = []
	for f: Dictionary in state.get("fighters", []):
		if not f.alive or f.get("stealth", false):
			continue
		if f.get("mirror", false) and float(f.get("cloak_alpha", 1.0)) <= 0.30:
			continue
		lights.append({"pos": f.pos, "r": 175.0})
	for a: Dictionary in state.get("arrows", []):
		if a.kind in ["laser", "bolt", "bomb", "super_bomb", "trigger", "prism"] or a.get("armed", false):
			lights.append({"pos": a.pos, "r": 115.0})
	for p: Dictionary in state.get("prisms", []):
		lights.append({"pos": p.pos, "r": 165.0})
	for c: Dictionary in state.get("chests", []):
		lights.append({"pos": c.pos, "r": 95.0})
	var fade := clampf(dark_left / 1.0, 0.0, 1.0)
	var step := 40.0
	var cols := int(Maps.WIDTH / step)
	var rows := int(Maps.HEIGHT / step)
	for ry in rows:
		var cy := (ry + 0.5) * step
		for rx in cols:
			var cx := (rx + 0.5) * step
			var p := Vector2(cx, cy)
			var lit := 0.0
			for light in lights:
				var dist := Maps.delta(p, light.pos).length()
				if dist < light.r:
					lit = maxf(lit, 1.0 - dist / light.r)
			if lit < 0.72:
				var darkness := (0.90 if lit < 0.22 else 0.52) * fade
				canvas.draw_rect(Rect2(rx * step, ry * step, step, step), Color(0.01, 0.02, 0.05, darkness))


static func _draw_time_tint(canvas: CanvasItem, rate: float, chaos: bool, clock: float) -> void:
	var strength := clampf((1.0 - rate) * 0.28, 0.0, 0.20)
	var tint := Color("c850ff", strength) if chaos else Color("5c8aff", strength)
	canvas.draw_rect(Rect2(0, 0, Maps.WIDTH, Maps.HEIGHT), tint)
	var pulse_r := fposmod(clock * 260.0, 520.0)
	canvas.draw_arc(Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.5), pulse_r, 0.0, TAU, 32,
			Color(tint, strength * 1.4), U * 2.0)
