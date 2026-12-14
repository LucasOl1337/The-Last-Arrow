extends Node2D

const Paint := preload("res://ui/palette.gd")
const Maps := preload("res://sim/maps.gd")
const Rules := preload("res://sim/rules.gd")
const Screen := preload("res://render/pixel_screen.gd")
const ARROW := {"normal": Color("ffe39a"), "bolt": Color("63efff"), "bomb": Color("ff7750")}
const MAX_FLASHES := 56
## Closed chest, one character per world pixel. Spaces are transparent.
const CHEST := [
	"  kkkkkkkkk  ",
	" kLOkmmmkOLk ",
	"kLOOkbbbkOODk",
	"kkkkkkkkkkkkk",
	"kOLOOOkOOOLDk",
	"kkkkkhyhkkkkk",
	"kbmmbgkgbmmbk",
	"kbmmbgkgbmmbk",
	"kkkkkhghkkkkk",
	"kOLOOODOOOLDk",
	"kkkkkkkkkkkkk",
]
const CHEST_INK := {
	"k": Color("1c0d08"), "L": Color("f8a04a"), "O": Color("dd7128"), "D": Color("a94a19"),
	"m": Color("8b3a1f"), "b": Color("5c2414"), "y": Color("ffd75c"), "g": Color("e3a72d"),
	"h": Color("9b6a17"),
}
const LIFE := {
	"jump": .25, "boost": .34, "dash": .20, "kill": .58, "catch": .40, "clash": .31,
	"pickup": .25, "shoot": .17, "impact": .23, "chest_open": .54, "chest_spawn": .6,
	"melee": .19, "explosion": .41, "echo": .24, "thread": .32,
}
var _state: Dictionary = {}
var _grid: Maps
var _rings: Array[Dictionary] = []
var _clock := 0.0
var _shake := 0.0
var motion := true
var _mote := GradientTexture2D.new()
var _chest_art := _paint(CHEST, CHEST_INK)


func _init() -> void:
	# Shared two-ring texture keeps drifting lights in a single 2D batch.
	var tint := Gradient.new()
	tint.offsets = PackedFloat32Array([0.0, .30, .40, .88, 1.0])
	tint.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1,1,1,.14),
			Color(1,1,1,.14), Color(1,1,1,0)])
	_mote.gradient = tint
	_mote.fill = GradientTexture2D.FILL_RADIAL
	_mote.fill_from = Vector2(.5, .5)
	_mote.fill_to = Vector2(1, .5)
	_mote.width = 32
	_mote.height = 32


static func _paint(rows: Array, ink: Dictionary) -> ImageTexture:
	var image := Image.create_empty(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in rows[y].length():
			image.set_pixel(x, y, ink.get(rows[y][x], Color.TRANSPARENT))
	return ImageTexture.create_from_image(image)


func reset(map_id: String) -> void:
	_state = {}
	_grid = Maps.new(map_id)
	_rings.clear()
	_clock = 0.0
	_shake = 0.0
	queue_redraw()


func record(events: Array) -> void:
	for e: Dictionary in events:
		if not LIFE.has(e.type):
			continue
		if _rings.size() >= MAX_FLASHES:
			_rings.pop_front()
		_rings.append({"ev": e, "age": 0.0, "life": LIFE[e.type]})
		if motion:
			if e.type == "kill":
				_shake = 5.4
			elif e.type in ["explosion", "clash", "catch"]:
				_shake = maxf(_shake, 2.7)


func present(state: Dictionary, clock: float, dt: float) -> Vector2:
	_state = state
	_clock = clock
	for i in range(_rings.size() - 1, -1, -1):
		var effect := _rings[i]
		effect.age += dt
		if effect.age >= effect.life:
			_rings.remove_at(i)
	_shake = maxf(0, _shake - dt * 28.0)
	queue_redraw()
	if not motion or _shake == 0.0:
		return Vector2.ZERO
	return Vector2(sin(clock * 94.0), cos(clock * 150.0)) * _shake


func _draw() -> void:
	if _state.is_empty():
		return
	if motion:
		_lights()
	for c in _state.chests:
		_chest(c.pos, c.kind)
	for f in _state.fighters:
		if not f.alive:
			continue
		if f.action == "ult":
			_telegraph(f)
		if f.get("charging", false) or f.action == "aim":
			_guide(f)
		if f.invuln > 0.0 and f.action != "dash" and _state.phase == "playing":
			var cold := Color(Paint.SLOT[f.id], .68 * clampf(f.invuln * 4, 0.0, 1.0))
			draw_arc(f.pos, 41, _clock * 3, _clock * 3 + 4.6, 42, cold, 2.2, true)
			draw_arc(f.pos, 41, _clock * 3 + 4.85, _clock * 3 + 6, 12, cold, 2.2, true)
	for arrow in _state.arrows:
		_arrow(arrow)
	for entry in _rings:
		_effect(entry.ev, entry.age / entry.life)
	draw_set_transform(Vector2.ZERO)


func _lights() -> void:
	var c := Color("83f9ff") if _state.map in ["totem", "falls"] else Color("ffdc89")
	for i in 56:
		var t := float(i) + _clock * .73
		var p := Vector2(fposmod(i * 61.39 + 18 * sin(t) + 29, 1600),
			fposmod(i * 374.9 + cos(t * .71) * 11 - _clock * (4 + i % 11), 900))
		var strength := .32 + sin(t + i) * .3
		draw_texture_rect(_mote, Rect2(p - Vector2(5, 5), Vector2(10, 10)), false, Color(c, strength))


func _glow(p: Vector2, c: Color, radius: float, alpha: float) -> void:
	for i in range(4, 0, -1):
		draw_circle(p, radius * i * .25, Color(c, alpha * .30))


func _chest(p: Vector2, _kind: String) -> void:
	# Every kind shares one closed chest. It stands on the floor below the
	# simulation point, aligned to the world pixel grid.
	var size := Vector2(CHEST[0].length(), CHEST.size()) * Screen.UNIT
	var corner := Vector2(roundf(p.x / Screen.UNIT - CHEST[0].length() * .5),
			roundf((p.y + 22.0) / Screen.UNIT - CHEST.size())) * Screen.UNIT
	draw_texture_rect(_chest_art, Rect2(corner, size), false)


func _guide(f: Dictionary) -> void:
	var kind: String = f.ammo[0] if not f.ammo.is_empty() else "normal"
	var ink: Color = ARROW[kind]
	var velocity := Rules.arrow_velocity(f)
	var p: Vector2 = f.pos + f.aim * 12.0
	# Draw the near path, including speed inherited at release. No target queries.
	for i in range(1, 25):
		velocity.y += (Rules.BOLT_GRAVITY if kind == "bolt" else Rules.GRAVITY) * Rules.DT
		p = Maps.wrap_pos(p + velocity * Rules.DT)
		if kind != "bolt" and _grid.solid(p):
			break
		if i % 3 == 0:
			if i == 6 and f.get("directional", false):
				# A bright chevron near the player remains readable on a TV.
				var d := velocity.normalized()
				var n := d.orthogonal() * 7.0
				for shift: Vector2 in _wrap(p, 16):
					var head := PackedVector2Array([p + shift - d * 6 - n, p + shift + d * 5, p + shift - d * 6 + n])
					draw_polyline(head, Paint.DARK, 7, true)
					draw_polyline(head, ink, 3.6, true)
				continue
			draw_circle(p, 4.2, Color("05151fb8"))
			draw_circle(p, 2.6, Color(ink, 1.0 - i * .022))


func _arrow(a: Dictionary) -> void:
	var c: Color = ARROW[a.kind]
	if not a.stuck and a.kind == "normal":
		c = Paint.SLOT[a.owner].lerp(Paint.PALE, .24)
	for shift in _wrap(a.pos, 82.0):
		var p: Vector2 = a.pos + shift
		draw_set_transform(p, a.angle)
		if not a.stuck:
			var start := Vector2(-clampf(a.vel.length() * .069, 46.0, 105.0), 0)
			draw_colored_polygon(PackedVector2Array([start, Vector2(-3, -4), Vector2(-3, 4)]), Color(c, .30))
			draw_line(start, Vector2(-6, 0), Color(c, .91), 1.8, true)
			_glow(Vector2.ZERO, c, 15, .38)
		elif a.kind != "normal":
			_glow(Vector2(-18, 0), c, 18, .26)
		draw_line(Vector2(-37, 0), Vector2.ZERO, Paint.DARK, 5.4, true)
		draw_line(Vector2(-37, 0), Vector2.ZERO, c, 2.7, true)
		for side in [-1, 1]:
			draw_line(Vector2(-39, 6 * side), Vector2(-28, 0), c, 3.4, true)
		draw_colored_polygon(PackedVector2Array([Vector2(3, 0), Vector2(-10, -6), Vector2(-8, 0), Vector2(-10, 6)]), c)
		if a.kind == "bomb":
			draw_circle(Vector2(-6, 0), 6, Color("ff6339"))
			draw_circle(Vector2(-6, -1), 3, Paint.PALE)
		draw_set_transform(Vector2.ZERO)


func _wrap(p: Vector2, margin: float) -> Array[Vector2]:
	var offsets: Array[Vector2] = [Vector2.ZERO]
	if p.x < margin or p.x > Maps.WIDTH - margin:
		offsets.append(Vector2(Maps.WIDTH if p.x < margin else -Maps.WIDTH, 0))
	if p.y < margin or p.y > Maps.HEIGHT - margin:
		var dy := Vector2(0, Maps.HEIGHT if p.y < margin else -Maps.HEIGHT)
		for i in offsets.size():
			offsets.append(offsets[i] + dy)
	return offsets


func _telegraph(f: Dictionary) -> void:
	var stats: Dictionary = Rules.HEROES[f.hero]
	var fraction: float = float(f.anim) * Rules.HZ / stats.impact
	if fraction >= 1 or f.hero == "mizu":
		return
	var center: Vector2 = f.ult_point if f.hero == "akane" else f.pos
	var c: Color = Paint.HERO[f.hero][3]
	if f.hero == "tsuki":
		_thread(f.pos, f.ult_point, stats.radius, fraction, false)
		return
	var span := acos(.84) if f.hero == "kaze" else PI
	var angle: float = f.aim.angle()
	for offset in _wrap(center, stats.radius):
		var p: Vector2 = center + offset
		if f.hero == "kaze":
			for sign_y in [-1, 1]:
				draw_line(p, p + Vector2.from_angle(angle + sign_y * span) * stats.radius, Color(c, .65), 2)
		else:
			draw_circle(p, stats.radius, Color(c, .13))
			_glow(p, c, 38.0, fraction * .3)
		draw_arc(p, stats.radius, angle - span, angle + span, 56, Color(c, .83), 2.6, true)
		draw_arc(p, stats.radius * (1 - fraction), angle - span, angle + span, 48, Color(c, .6), 3, true)


# Use the exact clipped segment from the simulation, including across the
# seam. Draw at most four copies, only for the short lifetime of the skill.
func _thread(origin: Vector2, end: Vector2, radius: float, t: float, released: bool) -> void:
	var path := Maps.delta(origin, end)
	var length := path.length()
	if length < 1.0:
		return
	var violet: Color = Paint.HERO.tsuki[3]
	var pale := Color("fff8d7")
	var fade := 1.0 - t
	var tip := Vector2(length, 0)
	for shift: Vector2 in _wrap(origin, length + radius):
		draw_set_transform(origin + shift, path.angle())
		if not released:
			draw_rect(Rect2(0, -radius, length, 2 * radius), Color(violet, .09 + t * .05))
			for side in [-1.0, 1.0]:
				var edge := Vector2(0, side * radius)
				draw_line(edge, tip + edge, Color(violet, .72), 1.7, true)
				var lane := edge * (fade if motion else .35)
				draw_line(lane, tip + lane, Color(Paint.GOLD, .45 + t * .54), 1.8, true)
			draw_arc(tip, radius, PI * .55, PI * 1.45, 24, Paint.GOLD, 3, true)
			draw_arc(tip, radius - 5, PI * .63, PI * 1.37, 24, pale, 2, true)
			_glow(tip, violet, 27.0, .6 * t)
		else:
			draw_line(Vector2.ZERO, tip, Color(violet, .42 * fade), 19.0 * fade + 1, true)
			draw_line(Vector2.ZERO, tip, Color(Paint.GOLD, fade), 7.0 * fade + 1, true)
			draw_line(Vector2.ZERO, tip, Color(pale, fade), 2.8, true)
			if motion:
				for side in [-1.0, 1.0]:
					var pts := PackedVector2Array()
					for j in 25:
						var x := j / 24.0
						var y := radius * fade * sin(x * PI) * sin((x + t) * 2.0 * TAU)
						pts.append(Vector2(length * x, side * y))
					draw_polyline(pts, Color(violet, fade), 2.4, true)
				var p := tip * fade * fade
				_glow(p, pale, 19, .78 * fade)
				draw_arc(p, radius * (.5 + .5 * fade), -.39 * PI, .39 * PI, 30, Color(pale, fade), 4, true)
	draw_set_transform(Vector2.ZERO)


func _effect(e: Dictionary, t: float) -> void:
	var c: Color = Paint.SLOT[e.actor] if e.actor >= 0 and e.actor < 4 else Paint.GOLD
	if e.type == "kill":
		c = Paint.SLOT[e.target]
	elif e.type == "chest_spawn":
		pass  # Chests look alike until opened. Their sparks never reveal the contents.
	elif e.has("kind"):
		if Paint.HERO.has(e.kind):
			c = Paint.HERO[e.kind][3]
		elif ARROW.has(e.kind):
			c = ARROW[e.kind]
	var fade := 1.0 - t
	var k := 1 - fade * fade
	var p: Vector2 = e.pos
	var size := 33.0
	var amount := 7
	match e.type:
		"thread":
			_thread(p, e.point, e.radius, t, true)
			return
		"explosion", "kill":
			var span := acos(.84) if e.get("kind") == "kaze" else PI
			var angle: float = e.get("dir", Vector2.RIGHT).angle()
			size = float(e.get("radius", 77.0))
			amount = 22
			for shift in _wrap(p, size):
				_glow(p + shift, c, 46.0 * fade, fade * .72)
				draw_arc(p + shift, maxf(2, size * (.27 + .73 * k)), angle - span, angle + span, 48, Color(c, fade), 7 * fade + 1, true)
				draw_arc(p + shift, maxf(2, size * (.22 + .58 * k)), angle - span, angle + span, 48, Color(Paint.PALE, fade * .8), 2.7, true)
			if span < PI:
				for i in 8:
					var ray := Vector2.from_angle(angle + (i / 3.5 - 1.0) * span)
					draw_line(p + ray * size * k * .42, p + ray * size * k, Color(c, fade * .65), 2, true)
				return
		"melee", "echo":
			var a: float = e.dir.angle()
			var sweep := float(e.get("radius", 78.0))
			draw_arc(p, sweep * (.73 + k * .27), a - .96 + t, a + .96, 20, Color(c, fade), 6 * fade + 1, true)
			return
		"dash", "boost", "jump":
			size = 25.0 if e.type == "jump" else 48.0
			amount = 9
		"catch", "clash":
			size = 42.0
			draw_arc(p, 3.0 + 31.0 * k, 0, TAU, 28, Color(c, fade), 4, true)
			c = Paint.PALE
		"chest_open", "chest_spawn":
			amount = 17
			size = 49.0
		_: size = 26.0
	if not motion:
		amount = 3
	for i in amount:
		var d := Vector2.from_angle(float(i) * 2.39996 + p.x) * size * (.45 + .55 * fposmod(7.1 * i, 1.0))
		if e.type in ["jump", "boost"]:
			d.y *= .29
		var q := p + d * k + Vector2(0, 25 * t * t)
		draw_line(q, q - d * .22 * fade, Color(c if i % 4 else Paint.PALE, fade), 1.0 + 3.0 * fade, true)
