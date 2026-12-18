extends Node2D

## Isolated pixel-sharp VFX layer for Modo Dev "Protótipo Impacto".
## Draws crisp directional hit particles, perfect-catch signatures, and
## empty-quiver victory accents without modifying game/render/effects.gd.
const Maps := preload("res://sim/maps.gd")
const Paint := preload("res://ui/palette.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")

const U := PixelScreen.UNIT
const OUTLINE := Color("07181b")
const FLASH := 0.036
const MAX_BURSTS := 32
const LIFE := {
	"arrow_hit": 0.21,
	"melee_hit": 0.20,
	"fatal_hit": 0.28,
	"surface_impact": 0.14,
	"catch_sig": 0.24,
	"catch_perfect": 0.32,
	"unarmed_victory": 0.56,
}
const MATERIAL_COLOR := {
	"ice": Color("bfefff"),
	"wood": Color("e2ba84"),
	"stone": Color("d8e2e6"),
}

var enabled := false
var motion := true
var _bursts: Array[Dictionary] = []


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func reset() -> void:
	_bursts.clear()
	queue_redraw()


func active_bursts() -> Array[Dictionary]:
	return _bursts


func record(items: Array) -> void:
	if not enabled or items.is_empty():
		return
	for item: Dictionary in items:
		var kind: String = item.get("kind", "")
		if not LIFE.has(kind):
			continue
		if _bursts.size() >= MAX_BURSTS:
			_bursts.pop_front()
		var dir: Vector2 = item.get("dir", Vector2.RIGHT)
		if dir.length_squared() < 0.0001:
			dir = Vector2.RIGHT
		else:
			dir = dir.normalized()
		_bursts.append({
			"kind": kind,
			"pos": item.get("pos", Vector2.ZERO),
			"dir": dir,
			"actor": int(item.get("actor", -1)),
			"target": int(item.get("target", -1)),
			"material": str(item.get("material", "stone")),
			"cause": str(item.get("cause", "")),
			"age": 0.0,
			"life": float(LIFE[kind]),
		})
	queue_redraw()


func present(dt: float) -> void:
	if not enabled:
		if not _bursts.is_empty():
			_bursts.clear()
			queue_redraw()
		return
	if _bursts.is_empty():
		return
	for i in range(_bursts.size() - 1, -1, -1):
		var b := _bursts[i]
		b.age += dt
		if b.age >= b.life:
			_bursts.remove_at(i)
	queue_redraw()


func _draw() -> void:
	if not enabled or _bursts.is_empty():
		return
	for b in _bursts:
		var t := clampf(b.age / maxf(0.001, b.life), 0.0, 1.0)
		match b.kind:
			"arrow_hit":
				_draw_hit(b, t, false, true)
			"melee_hit":
				_draw_hit(b, t, false, false)
			"fatal_hit":
				_draw_hit(b, t, true, b.cause in ["arrow", "drill", "bolt"])
			"surface_impact":
				_draw_surface(b, t)
			"catch_sig":
				_draw_catch(b, t, false)
			"catch_perfect":
				_draw_catch(b, t, true)
			"unarmed_victory":
				_draw_unarmed_victory(b, t)


func _draw_hit(b: Dictionary, t: float, fatal: bool, is_arrow: bool) -> void:
	var p: Vector2 = b.pos
	var dir: Vector2 = b.dir
	var side := dir.orthogonal()
	var fade := 1.0 - t
	var k := 1.0 - fade * fade
	var flash: bool = b.age < (FLASH * 1.35 if fatal else FLASH)
	var actor: int = b.actor
	var accent: Color = Paint.SLOT[actor] if actor >= 0 and actor < Paint.SLOT.size() else Paint.GOLD
	if is_arrow:
		accent = accent.lerp(Color("ffe69e"), 0.42)
	var hot := Color.WHITE if flash else accent.lerp(Paint.PALE, 0.55)
	var reach := (126.0 if fatal else 78.0) if motion else 38.0
	var spray_count := (12 if fatal else (9 if is_arrow else 8)) if motion else 4
	var spread_max := 0.46 if is_arrow else 0.62

	for shift in _wrap(p, reach + 28.0):
		var o := p + shift
		# Crisp 2-frame directional contact slash aligned with the real blow vector.
		if flash:
			var lead := 42.0 if fatal else 26.0
			var back := 16.0 if fatal else 10.0
			_line_outlined(o - dir * back, o + dir * lead, Color.WHITE)
			var cross := 15.0 if fatal else 9.0
			_line(o - side * cross, o + side * cross, hot)
			_spark(o, accent, 8 if fatal else 5, Color.WHITE)
			_diamond(o, 18.0 if fatal else 10.0, Color.WHITE)
		elif fatal and fade > 0.28:
			# Clean tapering impact lance + shock diamond ring along the fatal vector (reads crisp in slow-mo).
			var l0 := 8.0 + 28.0 * k
			var l1 := 34.0 + 78.0 * k
			_line_outlined(o + dir * l0, o + dir * l1, _tone(Color.WHITE, fade))
			_diamond(o, 14.0 + 44.0 * k, _tone(accent, fade))

		# Short directional exit spray streaks along the true arrow/hit vector.
		for i in spray_count:
			var frac := (float(i) / maxf(1.0, float(spray_count - 1))) * 2.0 - 1.0
			var jitter := (_noise(i * 29 + int(p.x) + int(p.y)) - 0.5) * 0.16
			var ang := frac * spread_max + jitter
			var v := dir.rotated(ang)
			var speed_scale := 0.58 + 0.42 * _noise(i * 43 + actor * 13)
			var dist := (10.0 + reach * k) * speed_scale
			var seg_len := (16.0 if fatal else 11.0) * fade * speed_scale
			var tip := o + v * dist
			var tail := tip - v * maxf(2.0 * U, seg_len)
			var col := Color.WHITE if (fade > 0.65 and i % 3 == 0) else _tone(accent, fade)
			_line(tail, tip, col)
			if fade > 0.45 and i % 2 == 0:
				_px(_cell(tip), Paint.PALE if fade > 0.68 else col, 2 if fatal else 1, 2 if fatal else 1)

		# 2-3 small kinetic ricochet chips kicking back on entry side.
		var chips := 3 if fatal else 2
		for c_idx in chips:
			var sign_side := -1.0 if c_idx % 2 == 0 else 1.0
			var chip_dir := (-dir).rotated(sign_side * (0.42 + 0.25 * float(c_idx)))
			var chip_pos := o + chip_dir * (8.0 + (34.0 if fatal else 22.0) * k) + Vector2(0, 18.0 * t * t)
			_px(_cell(chip_pos), _tone(Paint.PALE if c_idx == 0 else accent, fade), 2 if fade > 0.5 else 1, 1)


func _draw_surface(b: Dictionary, t: float) -> void:
	var p: Vector2 = b.pos
	var dir: Vector2 = b.dir
	var bounce := -dir
	var fade := 1.0 - t
	var k := 1.0 - fade * fade
	var col: Color = MATERIAL_COLOR.get(b.material, MATERIAL_COLOR.stone)
	var count := 4 if motion else 2
	for shift in _wrap(p, 40.0):
		var o := p + shift
		if b.age < FLASH:
			_spark(o, Paint.PALE, 3, Color.WHITE)
		for i in count:
			var frac := (float(i) / maxf(1.0, float(count - 1))) * 2.0 - 1.0
			var v := bounce.rotated(frac * 0.62)
			var dist := 6.0 + 26.0 * k * (0.65 + 0.35 * _noise(i * 19 + int(p.x)))
			var tip := o + v * dist + Vector2(0, 14.0 * t * t)
			var tail := tip - v * maxf(1.5 * U, 7.0 * fade)
			_line(tail, tip, _tone(Paint.PALE if i == 0 else col, fade))


func _draw_catch(b: Dictionary, t: float, perfect: bool) -> void:
	var p: Vector2 = b.pos
	var dir: Vector2 = b.dir
	var incoming := -dir
	var face_angle := incoming.angle()
	var fade := 1.0 - t
	var snap := clampf(t / 0.28, 0.0, 1.0)
	var actor: int = b.actor
	var slot_col: Color = Paint.SLOT[actor] if actor >= 0 and actor < Paint.SLOT.size() else Paint.GOLD
	var main_col := Paint.GOLD if perfect else Color("8af7ff").lerp(slot_col, 0.35)

	for shift in _wrap(p, 56.0):
		var o := p + shift
		# Inward-snapping capture bracket facing the caught arrow's origin.
		var r_in := lerpf(36.0 if perfect else 28.0, 11.0, snap * snap)
		var span := 0.85 if perfect else 0.70
		if fade > 0.22:
			_arc(o, r_in, 2 if fade > 0.55 else 1, Color.WHITE if b.age < FLASH else _tone(main_col, fade), face_angle, span)
			_arc(o, r_in + 3.0 * U, 1, _tone(Paint.PALE, fade), face_angle + PI, span * 0.65)
		# Contact star glint.
		if b.age < (FLASH * 1.8 if perfect else FLASH * 1.3):
			_spark(o, main_col, 7 if perfect else 5, Color.WHITE)
		# Crisp momentum-arrest ticks opposite the arrow travel.
		var ticks := 5 if perfect else 4
		for i in ticks:
			var frac := (float(i) / maxf(1.0, float(ticks - 1))) * 2.0 - 1.0
			var v := incoming.rotated(frac * 0.78)
			var r0 := 10.0 + 18.0 * t
			var r1 := r0 + (12.0 if perfect else 8.0) * fade
			_line(o + v * r0, o + v * r1, _tone(Paint.PALE if i % 2 == 0 else main_col, fade))
		# Perfect twitch-catch: crisp expanding gold diamond ring pulse.
		if perfect and fade > 0.15:
			var dr := 14.0 + 34.0 * (1.0 - fade * fade)
			var d_col := Color.WHITE if b.age < FLASH * 1.5 else _tone(Paint.GOLD, fade)
			_diamond(o, dr, d_col)


func _draw_unarmed_victory(b: Dictionary, t: float) -> void:
	var p: Vector2 = b.pos
	var fade := 1.0 - t
	var k := 1.0 - fade * fade
	var actor: int = b.actor
	var slot_col: Color = Paint.SLOT[actor] if actor >= 0 and actor < Paint.SLOT.size() else Paint.GOLD
	for shift in _wrap(p, 96.0):
		var o := p + shift
		if b.age < FLASH * 2.0:
			_spark(o, Paint.GOLD, 10, Color.WHITE)
		# Expanding double diamond crest around the empty-quiver winner.
		if fade > 0.15:
			_diamond(o, 22.0 + 54.0 * k, _tone(Paint.GOLD, fade))
		if fade > 0.35:
			_diamond(o, 14.0 + 34.0 * k, _tone(Paint.PALE, fade))
		# Crisp ascending ember sparks.
		var embers := 8 if motion else 4
		for i in embers:
			var ang := float(i) * TAU / float(embers) + 0.35
			var horiz := cos(ang) * (16.0 + 38.0 * k)
			var vert := sin(ang) * 14.0 - (14.0 + 58.0 * t)
			var ep := o + Vector2(horiz, vert)
			var col := Paint.PALE if i % 3 == 0 else (Paint.GOLD if i % 2 == 0 else slot_col)
			_px(_cell(ep), _tone(col, fade), 2 if fade > 0.5 else 1, 2 if fade > 0.5 else 1)


# --- Crisp pixel-grid primitives ------------------------------------------------

static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / U), floori(p.y / U))


func _px(q: Vector2i, c: Color, w := 1, h := 1) -> void:
	draw_rect(Rect2(Vector2(q) * U, Vector2(w, h) * U), c)


static func _line_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var d := (b - a).abs()
	var s := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var err := d.x - d.y
	var q := a
	while true:
		cells.append(q)
		if q == b:
			break
		var e2 := 2 * err
		if e2 > -d.y:
			err -= d.y
			q.x += s.x
		if e2 < d.x:
			err += d.x
			q.y += s.y
	return cells


func _line(a: Vector2, b: Vector2, c: Color) -> void:
	for q in _line_cells(_cell(a), _cell(b)):
		_px(q, c)


func _line_outlined(a: Vector2, b: Vector2, c: Color) -> void:
	var cells := _line_cells(_cell(a), _cell(b))
	for q in cells:
		_px(q - Vector2i(1, 0), OUTLINE, 3, 1)
		_px(q - Vector2i(0, 1), OUTLINE, 1, 3)
	for q in cells:
		_px(q, c)


func _spark(p: Vector2, c: Color, arm: int, core := Paint.PALE) -> void:
	var o := _cell(p)
	_px(o - Vector2i(arm, 0), c, 2 * arm + 1, 1)
	_px(o - Vector2i(0, arm), c, 1, 2 * arm + 1)
	if arm >= 4:
		var inner := maxi(1, arm / 2)
		_px(o - Vector2i(inner, 0), core, 2 * inner + 1, 1)
		_px(o - Vector2i(0, inner), core, 1, 2 * inner + 1)
	_px(o, core)


func _diamond(center: Vector2, radius: float, c: Color) -> void:
	var pts := [
		center + Vector2(0, -radius),
		center + Vector2(radius, 0),
		center + Vector2(0, radius),
		center + Vector2(-radius, 0),
	]
	for i in 4:
		_line(pts[i], pts[(i + 1) % 4], c)


func _arc(center: Vector2, radius: float, width: int, c: Color, facing: float, span: float) -> void:
	var steps := maxi(8, roundi(radius * span * 0.45))
	var prev := center + Vector2.from_angle(facing - span) * radius
	for i in range(1, steps + 1):
		var a := lerpf(facing - span, facing + span, float(i) / float(steps))
		var cur := center + Vector2.from_angle(a) * radius
		_line(prev, cur, c)
		if width > 1:
			var inward := (cur - center).normalized() * U
			_line(prev - inward, cur - inward, c)
		prev = cur


static func _tone(c: Color, fade: float) -> Color:
	if fade > 0.66:
		return c.lerp(Paint.PALE, 0.40)
	if fade > 0.33:
		return c
	return c.lerp(OUTLINE, 0.42)


static func _noise(i: int) -> float:
	return fposmod(sin(float(i) * 12.9898) * 43758.5453, 1.0)


static func _wrap(p: Vector2, margin: float) -> Array[Vector2]:
	var offsets: Array[Vector2] = [Vector2.ZERO]
	if p.x < margin or p.x > Maps.WIDTH - margin:
		offsets.append(Vector2(Maps.WIDTH if p.x < margin else -Maps.WIDTH, 0))
	if p.y < margin or p.y > Maps.HEIGHT - margin:
		var dy := Vector2(0, Maps.HEIGHT if p.y < margin else -Maps.HEIGHT)
		for i in offsets.size():
			offsets.append(offsets[i] + dy)
	return offsets
