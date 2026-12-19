extends Node2D

## Effects on the 960×540 pixel grid of the arena (see pixel_screen.gd). Every
## shape is built from whole screen pixels: no antialiasing and no soft alpha.
## Fades step down a short tone ramp, shrink, thin out or blink instead.
const Paint := preload("res://ui/palette.gd")
const Maps := preload("res://sim/maps.gd")
const Rules := preload("res://sim/rules.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
const ArrowSway := preload("res://render/arrow_sway.gd")
## Arena units per screen pixel.
const U := PixelScreen.UNIT
const WARD := Color("7effbd")
const ARROW := {"normal": Color("ffe39a"), "bolt": Color("63efff"), "bomb": Color("ff7750"), "drill": Color("dc9aff")}
const MAX_FLASHES := 56
## No "dash" entry: the dodge's trail (the rastro leve) is drawn by cast.gd.
const LIFE := {
	"jump": .25, "boost": .34, "kill": .58, "catch": .40, "clash": .31,
	"pickup": .25, "shoot": .17, "impact": .23, "chest_open": .54, "chest_spawn": .6,
	"melee": .19, "explosion": .41, "ult": .34, "echo": .28,
	"crack": .62, "mob_hit": .12, "mob_down": .27, "shield_break": .31,
	"tsukuyomi": .62, "crows": .58, "genjutsu_break": .32,
}
## Itachi · Opus 5.5 (Modo Dev): crimson kunai, crow motes and Tsukuyomi Carmesim.
const BLOOD := Color("e0303c")
const BLOOD_DEEP := Color("6e0f1c")
const BLOOD_LIGHT := Color("ff8a8f")
const CROW_INK := Color("0e080c")
const CROW_UP := ["k.......k", "kk.....kk", ".kkkrkkk.", "..kkkkk..", "....k...."]
const CROW_DOWN := [".........", "...kkkr..", ".kkkkkkk.", "kk.kkk.kk", "k...k...k"]
## Shards of cracked ice as it gives way.
const SHARD := Color("bfefff")
## A flash holds its brightest shape for about two frames.
const FLASH := .034
const OUTLINE := Color("07181b")
const SIDES: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
## Where the light on arrows comes from: the upper left of the screen.
const LIGHT := Vector2(-0.6, -0.8)

## Arrow sprites: one version rasterized per direction, tip at the cell center.
const DIRS := 64
## Directions a swaying stuck arrow is drawn in, half a degree apart.
const FINE_DIRS := 720
const COLUMNS := 8
const CELL := 64
const HALF_CELL := 32
const ARROW_LENGTH := 22
enum { SHAFT_DARK, SHAFT, FLETCH_DARK, FLETCH, HEAD_DARK, HEAD, TIP }
## Shaft (dark/light), fletching (dark/light), head (dark/light) and tip per family.
## Every arrow has a shaded wooden shaft and only its fletching takes the shooter's
## hero color (see _arrow_colors). Heads stay steel grey; bolts keep a cyan head
## and bombs a red charge to read apart.
const ARROW_COLORS := {
	"normal": [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("6b747c"), Color("a4adb4"), Color("eef3f6")],
	"bolt":   [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("2294c8"), Color("63efff"), Color("eaffff")],
	"bomb":   [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("861a18"), Color("d83a2e"), Color("ffe28a")],
	"drill":  [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("6d3b9e"), Color("a765da"), Color("f4daff")],
	## Itachi · Opus 5.5's kunai: black cloth grip with crimson binding, gunmetal blade, ring pommel.
	"kunai":  [Color("12080e"), Color("34222c"), Color("6e0f1c"), Color("c8283a"), Color("3c4350"), Color("8e98a8"), Color("f2f6fa")],
}
const STEEL := Color("eef3ea")

## Dither densities out of 16 (ordered 4×4 Bayer pattern).
enum { SPARSE, QUARTER, HALF }
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

## Closed chest, one character per world pixel (26×22 on 960×540 = same arena size
## as 13×11 on 480×270). Every kind looks alike until opened.
const CHEST := [
	"    kkkkkkkkkkkkkkkkkk    ",
	"  kkLLLOOkmmmmmmkOOLLLkk  ",
	" kLLOOODkmmmmmmmmkDOOLLLk ",
	"kLOOODDkmmbbbbbbmmkDDOOOLk",
	"kLOOODkmbmmmmmmmmbmkDOOOLk",
	"kLOOSDkmmmmmmmmmmmmkDSOOLk",
	"kODDDDkbbbbbbbbbbbbkDDDDOk",
	"kkkkkkkkkkkkkkkkkkkkkkkkkk",
	"kLLLLOOODkOOOOOOkDOOOLLLLk",
	"kOOOOOODDkOOLLOOkkDDOOOOOk",
	"kkkkkkkkkkkyyyykkkkkkkkkkk",
	"kmbmmmbkkkyyyyyykkkbmbbmbk",
	"kmmbmmmkkhygkkgyhkkmmbmmbk",
	"kbmbbbmkkhygkkgyhkkbmbbmbk",
	"kmbmmmbkkhyggggyhkkmmbmmbk",
	"kbbbbbbkkhhgggghhkkbbbbbbk",
	"kmbmmmbkkkhhhhhhkkkbmbbmbk",
	"kkkkkkkkkkhggggghkkkkkkkkk",
	"kLOOODDDDkOOOOOOkDDDDDOOLk",
	"kLOOSDDDDkODDDDOkDDDDSOOLk",
	"kODDDDDDDkDDDDDDkDDDDDDDOk",
	"kkkkkkkkkkkkkkkkkkkkkkkkkk",
]
## Revealed treasures, centered on the pickup position. The dark silhouette
## and highlights are shared; the midtones come from the ammunition palette.
const LOOT := {
	"normal": [
		"..k...k..", ".kwk.kwk.", "kwcwkwcwk", "kkckkkckk", ".kck.kck.",
		".kck.kck.", "kcdckcdck", "kdkkkdkkk", "kk..kk...",
	],
	"bolt": [
		"....kkkk.", "...kwcck.", "..kwcck..", ".kwcckkk.", "kwwccccck",
		".kkkccdk.", "..kccdk..", ".kcdkk...", ".kkk.....",
	],
	"bomb": [
		"......kwk", "....kkck.", "...kddk..", "..kkkkk..", ".kwcccck.",
		"kwcccccdk", "kccccdddk", ".kdddddk.", "..kkkkk..",
	],
	"drill": [
		"....k....", "...kwk...", "..kwcck..", "..kcdwk..", ".kdwwcck.",
		"kwccccddk", "kdddwwwck", ".kkcdckk.", "...kkk...",
	],
	"shield": [
		"...kkk...", "kkkwwwkkk", "kwcccccck", "kwccwcdck", "kccwwwddk",
		".kccwddk.", "..kcddk..", "...kdk...", "....k....",
	],
}
## Aim marker while a shot is held: a shaded crisp pixel arrow in the player's
## colour, snapped to the eight directions. "+" highlights the lit upper bevel,
## "#" is base colour, "-" shades the underside. Right and up-right; the rest are
## quarter turns of these.
const AIM_RIGHT := [
	"........+.......",
	"........++......",
	"........+#+.....",
	"........+##+....",
	"+++++++++++++...",
	"+############+..",
	"+##############.",
	"+###############",
	"-##############.",
	"-############-..",
	"-------------...",
	"........-##-....",
	"........-#-.....",
	"........--......",
	"........-.......",
]
const AIM_DIAGONAL := [
	".....++++++++++#",
	"......+++++++++#",
	".......+########",
	"........+#######",
	".........+######",
	"........+#######",
	".......+########",
	"......+####-####",
	".....+####-.-###",
	"....+####-...-##",
	"...+####-.....-#",
	"..+####-.......-",
	".+####-.........",
	".-###-..........",
	"..---...........",
]
## Marker centre in screen pixels from the archer's centre, along each axis, clear of
## the bow: sideways, straight up or down (the body is taller), and diagonal.
const AIM_SIDE := 32.0
const AIM_UPRIGHT := 38.0
const AIM_DIAGONAL_REACH := Vector2(28.0, 28.0)
## One tile per direction and player colour, including the one-pixel rim.
const AIM_RADIUS := 10
const AIM_TILE := 2 * AIM_RADIUS + 1
## Offset from marker tile center to the arrow tip pixel along each cardinal/diagonal dir.
const AIM_TIP := 7
const CHEST_INK := {
	"k": Color("1c0d08"), "S": Color("ffdca8"), "L": Color("f8a652"), "O": Color("dd7128"),
	"D": Color("a44517"), "m": Color("8e3d21"), "b": Color("5c2414"),
	"y": Color("ffe06c"), "g": Color("e3a72d"), "h": Color("9b6a17"),
}

const BLOOM := preload("res://art/bomb_bloom.png")
var _state: Dictionary = {}
var _grid: Maps
var _rings: Array[Dictionary] = []
var _clock := 0.0
## Remaining shake in screen pixels.
var _shake := 0.0
var motion := true
var _dither: Array[ImageTexture] = []
var _sheets := {}
var _markers: ImageTexture
## Pixels of each arrow direction, outline included, to draw a stuck arrow
## one pixel at a time and leave out the part buried in the surface.
var _pixels := {}
var _sway := ArrowSway.new()
## Stuck arrows already seen, archers already touching a stuck arrow, and the
## angle a dropped arrow is drawn at while it settles.
var _seen := {}
var _touching := {}
var _shown := {}
## Last velocity seen of each arrow in flight and how fast its heading was
## turning then (radians per second), to swing it when it sticks.
var _flight := {}
var _turn := {}


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_markers = ImageTexture.create_from_image(aim_atlas())
	for level in [2, 4, 8]:
		var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		for i in 16:
			image.set_pixel(i & 3, i >> 2, Color.WHITE if BAYER[i] < level else Color.TRANSPARENT)
		_dither.append(ImageTexture.create_from_image(image))


func reset(map_id: String) -> void:
	_state = {}
	_grid = Maps.new(map_id)
	_rings.clear()
	_clock = 0.0
	_shake = 0.0
	_sway.clear()
	_seen.clear()
	_touching.clear()
	_shown.clear()
	_flight.clear()
	_turn.clear()
	queue_redraw()


func record(events: Array) -> void:
	for e: Dictionary in events:
		if not LIFE.has(e.type):
			continue
		if _rings.size() >= MAX_FLASHES:
			_rings.pop_front()
		var bloom: bool = e.type == "explosion" and e.get("kind") == "bomb"
		_rings.append({"ev": e, "age": 0.0, "life": .64 if bloom and motion else LIFE[e.type]})
		if motion:
			if e.type == "kill":
				_shake = 4.8
			elif e.type in ["explosion", "clash", "catch", "crows"]:
				_shake = maxf(_shake, 2.8)
			elif e.type == "tsukuyomi":
				_shake = maxf(_shake, 3.6)


func present(state: Dictionary, clock: float, dt: float) -> Vector2:
	_state = state
	if _grid != null:
		# A replay or a new round can change the layout without changing the arena ID.
		if _grid.level != state.get("level", _grid.level):
			_grid.load_level(state.level)
		var broken: int = state.get("broken", 0)
		if _grid.broken != broken:
			_grid.broken = broken
			_grid.cells = Maps._fill(_grid.level, broken)
	_clock = clock
	for i in range(_rings.size() - 1, -1, -1):
		var effect := _rings[i]
		effect.age += dt
		if effect.age >= effect.life:
			_rings.remove_at(i)
	_shake = maxf(0, _shake - dt * 20.0)
	_settle(dt)
	queue_redraw()
	if not motion or _shake < 1.0:
		return Vector2.ZERO
	# A new offset 30 times a second, in whole pixels of the arena canvas.
	var step := float(floori(clock * 30.0))
	return Vector2(roundf(sin(step * 2.39) * _shake), roundf(cos(step * 3.71) * _shake)) * U


func _draw() -> void:
	if _state.is_empty():
		return
	if motion:
		_lights()
	for c in _state.chests:
		if c.get("open", false):
			_loot(c.pos, c.kind)
		else:
			_chest(c.pos)
	for e in _state.get("echoes", []):
		_echo_trail(e)
	for f in _state.fighters:
		if not f.alive:
			continue
		if f.action == "ult":
			if f.hero == "mizu":
				_mizu_lunge(f)
			elif f.hero == "itachi_astra":
				_raven_warning(f)
			elif f.hero == "itachi_opus":
				_opus_tsukuyomi_cast(f)
			else:
				_telegraph(f)
		if f.get("genjutsu", 0.0) > 0.0:
			_opus_genjutsu_mark(f)
		if f.hero == "knight" and f.action == "melee":
			_warden_sweep(f)
		if f.get("shield", false):
			_ward(f.pos)
		if f.get("charging", false) or f.action == "aim":
			_aim_marker(f)
		if motion and _state.phase == "playing":
			if f.grounded and _grid != null and _grid.on_ice(f.pos, f.half) and absf(f.vel.x) > 85.0:
				_ice_skid(f)
			elif f.get("wall", 0) != 0 or (not f.has("wall") and not f.grounded and f.action == "fall" and f.vel.y > 1.0 and f.vel.y <= 156.0):
				_wall_scuff(f)
		if f.invuln > 0.0 and f.action != "dash" and _state.phase == "playing":
			# Spawn shield: rotating dashes that blink out in the last quarter second.
			if f.invuln > .25 or floori(_clock * 16.0) % 2 == 0:
				for shift in _wrap(f.pos, 48.0):
					_ring(f.pos + shift, 41.0, 2, Paint.SLOT[f.id], 0.0, PI, 6, _clock * 3.0)
	for arrow in _state.arrows:
		_arrow(arrow)
	for entry in _rings:
		_effect(entry.ev, entry.age / entry.life, entry.age)


# --- Pixel primitives -----------------------------------------------------------

static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / U), floori(p.y / U))


static func _center(q: Vector2i) -> Vector2:
	return (Vector2(q) + Vector2(.5, .5)) * U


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


## One-pixel line; `step` 2 makes it dotted.
func _line(a: Vector2, b: Vector2, c: Color, step := 1) -> void:
	var cells := _line_cells(_cell(a), _cell(b))
	for i in range(0, cells.size(), step):
		_px(cells[i], c)


## Wide straight band, odd widths keep it centered on the pixel line.
func _beam(a: Vector2, b: Vector2, width: int, c: Color) -> void:
	if width <= 1:
		_line(a, b, c)
		return
	var from := _center(_cell(a))
	var to := _center(_cell(b))
	var n := (to - from).normalized().orthogonal() * width * U * .5
	draw_colored_polygon(PackedVector2Array([from + n, to + n, to - n, from - n]), c)


## Cells at a distance in (radius - width, radius] from the center pixel.
## `span` limits the ring to an arc around `facing`; `dashes` cuts it into
## segments turned by `turn`.
func _ring(center: Vector2, radius: float, width: int, c: Color, facing := 0.0, span := PI,
		dashes := 0, turn := 0.0) -> void:
	var o := _cell(center)
	var outer := radius / U
	if outer < 1.0:
		_px(o, c)
		return
	var inner := outer - width
	var partial := span < PI or dashes > 0
	var top := floori(outer)
	for dy in range(-top, top + 1):
		var xo := floori(sqrt(outer * outer - dy * dy))
		var xi := -1
		if inner >= absf(dy):
			xi = floori(sqrt(inner * inner - dy * dy))
		var runs := [Vector2i(-xo, xo)] if xi < 0 else [Vector2i(-xo, -xi - 1), Vector2i(xi + 1, xo)]
		for run: Vector2i in runs:
			if run.x > run.y:
				continue
			if not partial:
				_px(o + Vector2i(run.x, dy), c, run.y - run.x + 1)
				continue
			var start := 0
			var open := false
			for x in range(run.x, run.y + 2):
				var keep := x <= run.y and _on_arc(Vector2(x, dy), facing, span, dashes, turn)
				if keep and not open:
					start = x
					open = true
				elif not keep and open:
					_px(o + Vector2i(start, dy), c, x - start)
					open = false


static func _on_arc(v: Vector2, facing: float, span: float, dashes: int, turn: float) -> bool:
	var angle := v.angle()
	if span < PI and absf(angle_difference(facing, angle)) > span:
		return false
	return dashes == 0 or fposmod((angle - turn) * dashes / TAU, 1.0) < .55


## Filled disc, solid or with an ordered dither of the given density.
func _disc(center: Vector2, radius: float, c: Color, density := -1) -> void:
	var o := _cell(center)
	var r := radius / U
	var top := floori(r)
	for dy in range(-top, top + 1):
		var xo := floori(sqrt(r * r - dy * dy))
		var q := o + Vector2i(-xo, dy)
		if density < 0:
			_px(q, c, 2 * xo + 1)
		else:
			# The pattern repeats on the arena grid, so it stays put as shapes move.
			draw_texture_rect_region(_dither[density], Rect2(Vector2(q) * U, Vector2(2 * xo + 1, 1) * U),
					Rect2(Vector2(q), Vector2(2 * xo + 1, 1)), c)


func _dither_polygon(points: PackedVector2Array, c: Color, density: int) -> void:
	var uvs := PackedVector2Array()
	for p in points:
		uvs.append(p / (U * 4.0))
	draw_colored_polygon(points, c, uvs, _dither[density])


## Four-point star; `arm` in pixels. Larger stars gain a bright core and diagonal glints.
func _spark(p: Vector2, c: Color, arm: int, core := Paint.PALE) -> void:
	var o := _cell(p)
	_px(o - Vector2i(arm, 0), c, 2 * arm + 1)
	_px(o - Vector2i(0, arm), c, 1, 2 * arm + 1)
	if arm >= 4:
		var inner := maxi(1, arm / 2)
		_px(o - Vector2i(inner, 0), core, 2 * inner + 1)
		_px(o - Vector2i(0, inner), core, 1, 2 * inner + 1)
		for d: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
			_px(o + d, c)
	_px(o, core)


## Cells with a dark border all around, for marks that must read on any background.
func _outlined(cells: Array[Vector2i], c: Color) -> void:
	for q in cells:
		_px(q - Vector2i(1, 0), OUTLINE, 3)
		_px(q - Vector2i(0, 1), OUTLINE, 1, 3)
	for q in cells:
		_px(q, c)


## Jagged lightning between two points, reshaped 15 times a second.
func _bolt(a: Vector2, b: Vector2, seed: int, c: Color, jitter: float) -> void:
	var segments := maxi(2, ceili(a.distance_to(b) / (10.0 * U)))
	var n := (b - a).normalized().orthogonal()
	var last := a
	for s in range(1, segments + 1):
		var next := b
		if s < segments:
			next = a.lerp(b, float(s) / segments) + n * (_noise(seed * 31 + s) - .5) * 2.0 * jitter * U
		_line(last, next, c)
		last = next


static func _noise(i: int) -> float:
	return fposmod(sin(i * 12.9898) * 43758.5453, 1.0)


## Light, base and dark steps replace an alpha fade.
static func _tone(c: Color, fade: float) -> Color:
	if fade > .66:
		return c.lerp(Paint.PALE, .45)
	if fade > .33:
		return c
	return c.lerp(OUTLINE, .4)


func _sprite(rows: Array, ink: Dictionary, top_left: Vector2i) -> void:
	for y in rows.size():
		var row: String = rows[y]
		var x := 0
		while x < row.length():
			var key := row[x]
			var end := x + 1
			while end < row.length() and row[end] == key:
				end += 1
			if ink.has(key):
				_px(top_left + Vector2i(x, y), ink[key], end - x)
			x = end


# --- Scene pieces ---------------------------------------------------------------

func _lights() -> void:
	var c := Color("83f9ff") if _state.map in ["totem", "falls", "ice"] else Color("ffdc89")
	var bright := c.lerp(Paint.PALE, .5)
	var dim := c.lerp(OUTLINE, .52)
	for i in 64:
		var t := float(i) + _clock * .73
		var p := Vector2(fposmod(i * 61.39 + 18 * sin(t) + 29, 1600),
			fposmod(i * 374.9 + cos(t * .71) * 11 - _clock * (4 + i % 11), 900))
		var strength := .32 + sin(t + i) * .3
		if strength < .12:
			continue
		var q := _cell(p)
		if strength > .52:
			_px(q - Vector2i(2, 0), dim, 5)
			_px(q - Vector2i(0, 2), dim, 1, 5)
			_px(q - Vector2i(1, 0), c, 3)
			_px(q - Vector2i(0, 1), c, 1, 3)
			_px(q, bright)
		elif strength > .32:
			_px(q - Vector2i(1, 0), dim, 3)
			_px(q - Vector2i(0, 1), dim, 1, 3)
			_px(q, c)
		else:
			_px(q, dim)


func _chest(p: Vector2) -> void:
	# Every kind shares one closed chest standing on the floor below the
	# simulation point. Nothing around it reveals the contents.
	var o := _cell(p + Vector2(0, 22.0)) + Vector2i(-CHEST[0].length() / 2, -CHEST.size())
	_sprite(CHEST, CHEST_INK, o)


func _loot(p: Vector2, kind: String) -> void:
	if not LOOT.has(kind):
		return
	var c: Color = WARD if kind == "shield" else ARROW[kind]
	var colors := {"k": OUTLINE, "w": Color.WHITE, "c": c, "d": c.lerp(OUTLINE, .48)}
	var glint := motion and fposmod(_clock * .85 + p.x * .03, 1.0) < .12
	for shift in _wrap(p, 26.0):
		var origin := _cell(p + shift)
		var rows: Array = LOOT[kind]
		var top_left := origin - Vector2i(9, 9)
		for y in rows.size():
			var row: String = rows[y]
			for x in row.length():
				if colors.has(row[x]):
					_px(top_left + Vector2i(x * 2, y * 2), colors[row[x]], 2, 2)
		if glint:
			_spark(_center(origin + Vector2i(10, -10)), c, 2)


## A pair of faceted guards, leaving the fighter and the aim lane clear.
## Unlike the circular spawn protection, this stays until the shield breaks.
func _ward(p: Vector2) -> void:
	var light := motion and fposmod(_clock, 1.4) < .25
	for shift in _wrap(p, 48.0):
		var o := _cell(p + shift)
		for side: int in [-1, 1]:
			var edge := o + Vector2i(side * 20, 0)
			_px(edge - Vector2i(2, 8), OUTLINE, 6, 16)
			_px(edge - Vector2i(0, 8), WARD, 2, 16)
			for i in 3:
				_px(edge + Vector2i(-side * (i + 1) * 2, 8 + i * 2), WARD, 2, 2)
				_px(edge - Vector2i(side * (i + 1) * 2, 10 + i * 2), WARD, 2, 2)
			_spark(_center(edge), WARD, 4 if light else 2, Color.WHITE)


## Short snow/crystal wake kicked behind the soles while sliding on ice.
func _ice_skid(f: Dictionary) -> void:
	var dir := -signf(f.vel.x)
	var soles: Vector2 = f.pos + Vector2(0, f.half.y)
	for shift in _wrap(soles, 44.0):
		var base := _cell(soles + shift)
		for i in 4:
			var phase := fposmod(_clock * 14.0 + i * 0.27 + f.id * 0.19, 1.0)
			var dx := roundi(dir * (4.0 + phase * 18.0))
			var dy := -roundi(1.0 + sin(phase * PI) * 5.0)
			_px(base + Vector2i(dx, dy), Paint.PALE if phase < 0.35 else SHARD, 2 if phase < 0.5 else 1, 1)


## Subtle grit rising along the wall face during a controlled wall slide.
func _wall_scuff(f: Dictionary) -> void:
	var side: int = f.get("wall", 0)
	if side == 0:
		if _grid == null:
			return
		side = 1 if f.facing >= 0 else -1
		if not _grid.blocked(f.pos + Vector2(side * 2.0, 0.0), f.half):
			return
	var tone := SHARD if _state.get("map", "") == "ice" or str(_state.get("level", "")).begins_with("ice") else Color("d9c5a0")
	var edge: Vector2 = f.pos + Vector2(side * f.half.x, 0.0)
	for shift in _wrap(edge, 32.0):
		var o := _cell(edge + shift)
		for i in 3:
			var phase := fposmod(_clock * 11.0 + i * 0.33 + f.id * 0.21, 1.0)
			var dy := roundi(8.0 - phase * 22.0)
			var dx := -side * (1 + int(phase > 0.45))
			_px(o + Vector2i(dx, dy), Paint.PALE if phase < 0.25 else tone, 2 if phase < 0.4 else 1, 1)


static func aim_step(f: Dictionary) -> int:
	var aim: Vector2 = f.get("aim", Vector2.RIGHT)
	if aim.length_squared() < .01:
		aim = Vector2(f.facing, 0)
	return posmod(roundi(atan2(-aim.y, aim.x) / (PI * .25)), 8)


## Share the exact marker position with the HUD, including screen wrap.
static func aim_cells(f: Dictionary, step: int) -> Array[Vector2i]:
	var dir := Vector2(cos(step * PI * .25), -sin(step * PI * .25)).round()
	var reach := AIM_DIAGONAL_REACH
	if dir.y == 0:
		reach = Vector2(AIM_SIDE, 0)
	elif dir.x == 0:
		reach = Vector2(0, AIM_UPRIGHT)
	# The Knight's outstretched gauntlet and crossbow need space beyond the tip.
	if f.get("hero") == "knight":
		reach += Vector2.ONE * (22.0 if dir.y == 0 else 13.0)
	var offset := dir * reach * U
	# Around the bow, where the arrow really leaves, not the middle of the body.
	var origin: Vector2 = Rules.bow_point(f)
	var positions: Array[Vector2i] = []
	for shift in _wrap(origin, offset.length() + AIM_RADIUS * U):
		positions.append(_cell(origin + shift + offset))
	return positions


## Bake once. Corners wrap with the same tile as the centre of the arena.
static func aim_atlas() -> Image:
	var colors := Paint.SLOT + [Paint.GOLD]
	var image := Image.create(8 * AIM_TILE, colors.size() * AIM_TILE, false, Image.FORMAT_RGBA8)
	for step in 8:
		var rows: Array = AIM_RIGHT if step % 2 == 0 else AIM_DIAGONAL
		var cells := {}
		for y in rows.size():
			for x in rows[y].length():
				var ch: String = rows[y][x]
				if ch != "#" and ch != "+" and ch != "-":
					continue
				var q := Vector2i(x - rows[y].length() / 2, y - rows.size() / 2)
				for _turn in step / 2:
					q = Vector2i(q.y, -q.x)
				cells[q] = ch
		for player in colors.size():
			var base: Color = colors[player]
			var hi := base.lerp(Paint.PALE, 0.42)
			var lo := base.lerp(OUTLINE, 0.32)
			var center := Vector2i(step, player) * AIM_TILE + Vector2i.ONE * AIM_RADIUS
			for q: Vector2i in cells:
				for side in SIDES:
					if not cells.has(q + side):
						image.set_pixelv(center + q + side, OUTLINE)
			for q: Vector2i in cells:
				var ch: String = cells[q]
				image.set_pixelv(center + q, hi if ch == "+" else (lo if ch == "-" else base))
	return image


func _aim_marker(f: Dictionary) -> void:
	var step := aim_step(f)
	var row: int = f.id if f.id >= 0 and f.id < Paint.SLOT.size() else Paint.SLOT.size()
	var size := Vector2.ONE * AIM_TILE
	var source := Rect2(Vector2(step, row) * AIM_TILE, size)
	for center in aim_cells(f, step):
		var at := Vector2(center - Vector2i.ONE * AIM_RADIUS) * U
		draw_texture_rect_region(_markers, Rect2(at, size * U), source)


# --- Arrows ---------------------------------------------------------------------

## A lightning glyph, not a recoloured arrow. Where the tail crosses a
## wall, leave a short transverse spark on the entry or exit edge.
func _lightning(a: Dictionary) -> void:
	var dir := Vector2.from_angle(a.angle)
	var n := dir.orthogonal()
	var length := minf(106.0, 18.0 + a.age * a.vel.length()) if motion else 36.0
	var seed := floori(_clock * 20.0) + int(a.id) * 79 if motion else 0
	for shift in _wrap(a.pos, length + 16.0):
		var tip: Vector2 = a.pos + shift
		var tail := tip - dir * length
		var zig := PackedVector2Array([tail, tip - dir * length * .56 + n * 5,
			tip - dir * length * .64 - n * 6, tip - dir * 16, tip - dir * 19 - n * 6, tip])
		draw_polyline(zig, Color("12213d"), 8.0, true)
		draw_polyline(zig, ARROW.bolt, 5.5, true)
		draw_polyline(zig, Color.WHITE, 2.1, true)
		if motion:
			_bolt(tail + n * 7, tip, seed, Color(ARROW.bolt, .8), 6.0)
			_bolt(tail - n * 6, tip, seed + 12, Color(ARROW.bolt, .68), 5.0)
		if _grid == null:
			continue
		var inside := _grid.solid(tip)
		for j in range(1, ceili(length / 4.0) + 1):
			var at := tip - dir * (4 * j)
			if inside != _grid.solid(at):
				inside = not inside
				at += dir * 2
				_bolt(at - n * 22, at + n * 22, seed, ARROW.bolt, 5)
				_spark(at, ARROW.bolt, 5, Color.WHITE)


## Pivot at the point, including the sway of a kunai embedded in stone.
func _kunai(a: Dictionary) -> void:
	var angle: float = _shown.get(a.id, a.angle) if a.stuck else a.angle
	if a.stuck and embedded(a, _state.get("platforms", [])):
		angle = a.angle + (_sway.angle(a.id) if motion else 0.0)
	var axis := Vector2.from_angle(angle)
	var normal := axis.orthogonal()
	var red := Color("fa214a")
	var ink := Color("140d24")
	for shift in _wrap(a.pos, 112):
		var tip: Vector2 = a.pos + shift
		var ring := tip - axis * 33
		if not a.stuck and motion:
			var tail := ring - axis * minf(72, a.age * 760)
			if ring.distance_to(tail) > 4:
				_beam(tail, ring, 5, Color("170d25aa"))
				_beam(tail, ring, 2, Color("e5204690"))
				_line(tail.lerp(ring, .35) + normal * 5, ring + normal * 4, red, 3)
		var hilt := tip - axis * 20
		var point := tip - axis * 14
		_beam(ring, hilt, 4, ink)
		_line(ring, hilt, red)
		draw_circle(ring, 5, ink)
		draw_circle(ring, 4, red)
		draw_circle(ring, 2, ink)
		draw_colored_polygon(PackedVector2Array([tip, point + normal*7, hilt - axis*3, point - normal*7]), ink)
		draw_colored_polygon(PackedVector2Array([tip, point + normal*5, hilt, point - normal*5]), red)
		draw_colored_polygon(PackedVector2Array([tip, point - normal*5, hilt]), Color("8b103e"))
		_line(tip, point + normal*5, Color("ffe2b8"))
		if a.kind != "normal":
			_spark(hilt, ARROW.get(a.kind, Paint.GOLD), 2)


func _arrow(a: Dictionary) -> void:
	if a.get("kunai", false):
		_kunai(a)
		return
	# The release cel already paints the shot. Don't show a second projectile
	# inside the torso before it clears the gauntlet. Impacts still draw at once.
	if not a.stuck and a.age < .042 and a.get("owner", -1) >= 0 and a.owner < _state.fighters.size():
		var owner: Dictionary = _state.fighters[a.owner]
		if owner.hero == "knight" and owner.action == "shoot" and Maps.delta(owner.pos, a.pos).length() < 60.0:
			return
	if a.kind == "bolt" and not a.stuck:
		_lightning(a)
		return
	if a.stuck and a.vel == Vector2.ZERO and embedded(a, _state.get("platforms", [])):
		_stuck_arrow(a)
		return
	var key := arrow_key(a)
	var sheet := _sheet(key)
	var kunai_flight: bool = not a.stuck and key.begins_with("kunai")
	var angle: float = _shown.get(a.id, a.angle) if a.stuck else a.angle
	var index := posmod(roundi(angle / TAU * DIRS), DIRS)
	var source := Rect2(Vector2(index % COLUMNS, index / COLUMNS) * CELL, Vector2(CELL, CELL))
	var at: Vector2 = a.pos
	var owner_hero := ""
	if a.get("owner", -1) >= 0 and a.owner < _state.get("fighters", []).size():
		owner_hero = _state.fighters[a.owner].hero
	for shift in _wrap(at, 82.0):
		var p: Vector2 = at + shift
		var tip := _cell(p)
		if a.stuck and a.kind != "normal" and ARROW.has(a.kind):
			_glint(a, tip, angle)
		elif kunai_flight:
			_opus_kunai_trail(p, a)
		elif motion and not a.stuck and owner_hero == "itachi_neon":
			# Sleek dark-crimson Uchiha kunai wake & fluttering obsidian/red motes.
			var axis := Vector2.from_angle(a.angle)
			var side := axis.orthogonal()
			var wake_len := minf(48.0, 16.0 + a.age * 240.0)
			var w0 := p - axis * 12.0
			var w1 := w0 - axis * wake_len
			_line(w0, w1, Color("e63946"), 1)
			_line(w0 + side * 2.5, w1 + side * 1.0, Color("1a0e18"), 2)
			_line(w0 - side * 2.5, w1 - side * 1.0, Color("7a1220"), 2)
			for ki in 3:
				var kf := fposmod(_clock * 14.0 + float(ki) * 0.33 + float(a.id) * 0.19, 1.0)
				var km := w0 - axis * (wake_len * kf) + side * (sin(kf * TAU + float(ki)) * 4.5)
				_px(_cell(km), Color("ff5c6a") if ki == 0 else Color("140c16"), 2 if kf < 0.4 else 1, 1)
		elif motion and not a.stuck and a.kind == "drill":
			var axis := Vector2.from_angle(a.angle)
			var turn := floori(_clock * 18.0) % 2
			for side: int in [-1, 1]:
				var helix := axis.orthogonal() * side * 4.0 - axis * (12 + turn * side * 2)
				_px(tip + Vector2i(helix.round()), ARROW.drill, 2, 2)
		draw_texture_rect_region(sheet, Rect2(Vector2(tip - Vector2i(HALF_CELL, HALF_CELL)) * U,
				Vector2(CELL, CELL) * U), source)


## Special arrows on the ground glint now and then.
func _glint(a: Dictionary, tip: Vector2i, angle: float) -> void:
	var phase := fposmod(_clock * .9 + a.id * .37, 1.0)
	if phase < .12:
		_spark(_center(tip) - Vector2.from_angle(angle) * 12.0 * U, ARROW[a.kind], 3)


## An arrow stuck in a wall, floor or ceiling, drawn whole: its tip touches
## the exact point where it met the surface (ARROW_EMBED past it) and nothing
## of the head is hidden. It sways around that point while its spring moves,
## drawn at the exact swing angle so the swing fades a pixel at a time
## instead of snapping still.
func _stuck_arrow(a: Dictionary) -> void:
	var angle: float = a.angle + (_sway.angle(a.id) if motion else 0.0)
	var heading := Vector2.from_angle(angle)
	var at: Vector2 = a.pos + heading * Rules.ARROW_EMBED
	var index := posmod(roundi(angle / TAU * FINE_DIRS), FINE_DIRS)
	var pixels := _arrow_pixels(arrow_key(a), index, FINE_DIRS)
	for shift in _wrap(at, 82.0):
		var tip := _cell(at + shift)
		if a.kind != "normal" and ARROW.has(a.kind):
			_glint(a, tip, angle)
		for i in range(0, pixels.size(), 2):
			var q: Vector2i = tip + pixels[i]
			draw_rect(Rect2(Vector2(q) * U, Vector2(U, U)), pixels[i + 1])


## Whether a stuck, resting arrow is driven into a surface rather than lying
## loose on the floor: just ahead of its tip there is stone.
static func embedded(a: Dictionary, platforms: Array) -> bool:
	return solid_at(a.pos + Vector2.from_angle(a.angle) * 1.0, platforms)


## Whether a point lies inside a solid tile of the current layout. Thin
## one-way ledges never hold an arrow.
static func solid_at(p: Vector2, platforms: Array) -> bool:
	var q := Vector2(fposmod(p.x, Maps.WIDTH), fposmod(p.y, Maps.HEIGHT))
	for r: Rect2 in platforms:
		if r.size.y >= Maps.TILE and r.has_point(q):
			return true
	return false


## Offsets from the tip and colors of every pixel of one arrow direction, as
## a flat [offset, color, offset, color…] list, outline first.
func _arrow_pixels(key: String, index: int, steps := DIRS) -> Array:
	var id := "%s/%d/%d" % [key, steps, index]
	if _pixels.has(id):
		return _pixels[id]
	var colors := _arrow_colors(key)
	var kind := key.get_slice(":", 0)
	var hero := key.get_slice(":", 1) if ":" in key else ""
	var shape := _kunai_shape(TAU * index / steps, kind == "bomb", kind == "drill") if hero == "itachi_neon" \
			else _arrow_shape(TAU * index / steps, kind == "bomb", kind == "drill", kind == "kunai")
	var flat := []
	var outline := {}
	for q: Vector2i in shape:
		for side in SIDES:
			if not shape.has(q + side) and not outline.has(q + side):
				outline[q + side] = true
				flat.append_array([q + side, OUTLINE])
	for q: Vector2i in shape:
		flat.append_array([q, colors[shape[q]]])
	_pixels[id] = flat
	return flat


## Springs of the stuck arrows: a kick when an arrow sticks (and a smaller one
## for its neighbours), when an archer first touches one, and the easing of a
## dropped arrow into its resting angle. Only the drawing moves.
func _settle(dt: float) -> void:
	var platforms: Array = _state.get("platforms", [])
	var stuck := {}
	var fresh: Array[Dictionary] = []
	for a: Dictionary in _state.get("arrows", []):
		if not a.stuck:
			_shown.erase(a.id)
			if a.vel != Vector2.ZERO:
				if _flight.has(a.id) and dt > 0.0:
					var turned := angle_difference(_flight[a.id].angle(), a.vel.angle())
					if absf(turned) > 0.0:
						_turn[a.id] = turned / dt
				_flight[a.id] = a.vel
			continue
		if a.vel != Vector2.ZERO or not embedded(a, platforms):
			# Loose arrows tumble down; once resting they ease to lie flat.
			var shown: float = _shown.get(a.id, a.angle)
			_shown[a.id] = lerp_angle(shown, a.angle, 1.0 - exp(-dt * 22.0)) if motion else a.angle
			continue
		_shown.erase(a.id)
		stuck[a.id] = a
		if not _seen.has(a.id):
			_seen[a.id] = true
			if a.get("age", 9.0) < 0.25:
				fresh.append(a)
	for a: Dictionary in fresh:
		var hit: Vector2 = _flight.get(a.id, Vector2.from_angle(a.angle) * Rules.SPEED)
		var turn: float = _turn.get(a.id, hit.x)
		_sway.kick(a.id, impact_swing(hit, surface_normal(a, platforms), turn))
		var strength := clampf(hit.length() / Rules.SPEED, 0.0, 1.5)
		for id: int in stuck:
			var other: Dictionary = stuck[id]
			var gap := Maps.delta(a.pos, other.pos)
			if id != a.id and gap.length() <= ArrowSway.NEARBY_REACH:
				# The shock travels through the stone: weaker further away,
				# pushing the neighbour's tail away from the new impact.
				var near := 1.0 - gap.length() / ArrowSway.NEARBY_REACH
				var side := signf(_tail_turn(other.angle).dot(gap))
				_sway.kick(id, ArrowSway.NEARBY * strength * (0.4 + 0.6 * near) * (side if side != 0.0 else 1.0))
	_touch(stuck)
	for id: int in _seen.keys():
		if not stuck.has(id):
			_seen.erase(id)
	# Forget the flight of arrows that stuck (their swing is set) or are gone.
	for id: int in _flight.keys():
		if stuck.has(id) or not _state.get("arrows", []).any(func(a: Dictionary) -> bool: return a.id == id):
			_flight.erase(id)
			_turn.erase(id)
	for id: int in _shown.keys():
		if not _state.get("arrows", []).any(func(a: Dictionary) -> bool: return a.id == id):
			_shown.erase(id)
	_sway.keep(stuck)
	_sway.advance(dt)


## How hard and to which side an arrow swings when it sticks, from how it hit.
## The tip is caught and the shock of the hit sets the shaft quivering: a
## faster arrow swings wider and, as every swing dies down at the same rate,
## for longer; a glancing hit swings more than a square one. The swing starts
## the way the arrow was already turning in flight (`turn`, radians per second,
## positive when the heading was turning clockwise on screen): gravity bends
## every shot down, so the tail carries on that turn instead of picking a side
## by chance. Returns the peak swing in radians, its sign the direction.
static func impact_swing(vel: Vector2, normal: Vector2, turn: float) -> float:
	var speed := vel.length()
	if speed <= 0.0:
		return 0.0
	var strength := clampf(speed / Rules.SPEED, 0.35, 1.3)
	var along := vel - normal * vel.dot(normal)
	var glance := clampf(along.length() / speed, 0.0, 1.0)
	var side := signf(turn)
	return ArrowSway.IMPACT * strength * (0.45 + 0.55 * glance) * (side if side != 0.0 else 1.0)


## Which way the tail of an arrow at this angle moves when its swing grows.
static func _tail_turn(angle: float) -> Vector2:
	return Vector2(sin(angle), -cos(angle))


## The face of the stone a stuck arrow went into: a wall, a floor or a ceiling.
static func surface_normal(a: Dictionary, platforms: Array) -> Vector2:
	var heading := Vector2.from_angle(a.angle)
	var inside: Vector2 = a.pos + heading * maxf(Rules.ARROW_EMBED, 1.0)
	var sx := signf(heading.x)
	var sy := signf(heading.y)
	var out_x := sx != 0.0 and not solid_at(inside - Vector2(sx * 8.0, 0.0), platforms)
	var out_y := sy != 0.0 and not solid_at(inside - Vector2(0.0, sy * 8.0), platforms)
	if out_x and not out_y:
		return Vector2(-sx, 0.0)
	if out_y and not out_x:
		return Vector2(0.0, -sy)
	return Vector2(-sx, 0.0) if absf(heading.x) > absf(heading.y) else Vector2(0.0, -sy)


## An archer brushing against or stepping on the shaft of a stuck arrow sets
## it swinging, toward the side the archer moves.
func _touch(stuck: Dictionary) -> void:
	var now := {}
	for f: Dictionary in _state.get("fighters", []):
		if not f.get("alive", false):
			continue
		var body := Rect2(f.pos - f.half - Vector2(2, 2), f.half * 2.0 + Vector2(4, 4))
		for id: int in stuck:
			var a: Dictionary = stuck[id]
			var back := -Vector2.from_angle(a.angle)
			var touching := false
			for along: float in [4.0, 14.0, 26.0]:
				var p: Vector2 = f.pos + Maps.delta(f.pos, a.pos + back * along)
				if body.has_point(p):
					touching = true
					break
			if not touching:
				continue
			var pair := "%d:%d" % [f.id, id]
			now[pair] = true
			if not _touching.has(pair):
				var push: Vector2 = f.vel if f.vel.length_squared() > 1.0 else Maps.delta(f.pos, a.pos)
				var side := signf(back.cross(push))
				_sway.kick(id, ArrowSway.TOUCH * (side if side != 0.0 else 1.0))
	_touching = now


## Sheet key of an arrow: its kind, then the hero of whoever fired it last, as
## "normal:mizu". Firing creates a new arrow owned by the shooter, so a stolen
## arrow takes the new hero's color when thrown again, and keeps it once stuck.
func arrow_key(a: Dictionary) -> String:
	var owner: int = a.get("owner", -1)
	var kind: String = a.kind if ARROW_COLORS.has(a.kind) else "normal"
	if owner < 0 or owner >= _state.get("fighters", []).size():
		return kind
	var hero: String = _state.fighters[owner].hero
	if kind == "normal" and hero == "itachi_opus":
		kind = "kunai"
	return "%s:%s" % [kind, hero]


## Only the fletching wears the hero color. Shaft and head keep the colors of
## the kind, so bolts and bombs still read apart. A hero without a palette
## color, or an arrow with no owner, keeps the kind's own fletching.
func _arrow_colors(key: String) -> Array:
	var parts := key.split(":")
	var colors: Array = ARROW_COLORS.get(parts[0], ARROW_COLORS.normal).duplicate()
	if parts.size() > 1 and parts[1] == "itachi_neon":
		# Itachi · Neon crimson-wrapped obsidian-steel kunai palette.
		colors[SHAFT_DARK] = Color("5e101c")
		colors[SHAFT] = Color("c92034")
		colors[FLETCH_DARK] = Color("7a1222")
		colors[FLETCH] = Color("ff3b4e")
		if parts[0] == "normal":
			colors[HEAD_DARK] = Color("2a2d38")
			colors[HEAD] = Color("747c8e")
			colors[TIP] = Color("edf2f7")
		return colors
	if parts.size() > 1 and Paint.HERO.has(parts[1]):
		var fletch: Color = Paint.HERO[parts[1]][3]
		colors[FLETCH] = fletch
		colors[FLETCH_DARK] = fletch.lerp(OUTLINE, 0.36)
	return colors


## All directions of one arrow family in a single texture, built on first use.
func _sheet(key: String) -> ImageTexture:
	if _sheets.has(key):
		return _sheets[key]
	var colors := _arrow_colors(key)
	var kind := key.get_slice(":", 0)
	var hero := key.get_slice(":", 1) if ":" in key else ""
	var image := Image.create(CELL * COLUMNS, CELL * DIRS / COLUMNS, false, Image.FORMAT_RGBA8)
	for i in DIRS:
		var origin := Vector2i(i % COLUMNS, i / COLUMNS) * CELL + Vector2i(HALF_CELL, HALF_CELL)
		var shape := _kunai_shape(TAU * i / DIRS, kind == "bomb", kind == "drill") if hero == "itachi_neon" \
				else _arrow_shape(TAU * i / DIRS, kind == "bomb", kind == "drill", kind == "kunai")
		for q: Vector2i in shape:
			for side in SIDES:
				if not shape.has(q + side):
					image.set_pixelv(origin + q + side, OUTLINE)
		for q: Vector2i in shape:
			image.set_pixelv(origin + q, colors[shape[q]])
	var texture := ImageTexture.create_from_image(image)
	_sheets[key] = texture
	return texture


## Clean 2-px shaft, a solid forked fletching in the shooter's color and a
## pointed barbed head (or bomb/drill head), tip at (0, 0). Every part is a
## solid mass filled pixel by pixel, so diagonals step evenly instead of
## breaking into thin spikes.
static func _arrow_shape(angle: float, bomb: bool, drill := false, kunai := false) -> Dictionary:
	var d := Vector2.from_angle(angle)
	var n := d.orthogonal()
	var at := func(along: float, side: float) -> Vector2i:
		return Vector2i((d * along + n * side).round())
	var cells := {}
	# Light falls from the upper left at every angle: `facing` is the side of
	# the arrow (+1 or -1 along n) that faces it.
	var facing := -1.0 if n.dot(LIGHT) < 0.0 else 1.0
	var shade := -n * facing
	# Shaft: one even line, thickened toward the shaded side by a single
	# axis step so it keeps two pixels at every angle.
	var under := Vector2i(0, int(signf(shade.y))) if absf(shade.y) >= absf(shade.x) \
			else Vector2i(int(signf(shade.x)), 0)
	if kunai:
		return _opus_kunai_shape(at, d, n, facing, under)
	for q in _line_cells(at.call(-ARROW_LENGTH, 0.0), at.call(-2.0, 0.0)):
		cells[q] = SHAFT
		if not cells.has(q + under):
			cells[q + under] = SHAFT_DARK
	# Forked fletching: two solid swept vanes, lit above and shaded below,
	# with the shaft's nock showing between them.
	for side: float in [-1.0, 1.0]:
		var tone := FLETCH if side == facing else FLETCH_DARK
		var vane := PackedVector2Array([Vector2(-ARROW_LENGTH + 6.0, side * 0.6),
				Vector2(-ARROW_LENGTH + 0.5, side * 0.6), Vector2(-ARROW_LENGTH - 2.5, side * 3.6),
				Vector2(-ARROW_LENGTH + 2.0, side * 3.6)])
		for q in _fill(vane, d, n):
			cells[q] = tone
	if drill:
		# Tapered spiral bit with two bright diagonal flutes on the 960x540 grid.
		for i in range(1, 11):
			var width := 1.5 if i < 4 else (2.5 if i < 7 else 3.5)
			for q in _line_cells(at.call(-i, -width), at.call(-i, width)):
				var across := Vector2(q).dot(n)
				cells[q] = HEAD_DARK if across > 1.0 else HEAD
		for i in [3, 7]:
			for q in _line_cells(at.call(-i, -2.5), at.call(-i - 2.0, 2.5)):
				cells[q] = TIP
		cells[Vector2i.ZERO] = TIP
		cells[at.call(-1.0, 0.0)] = TIP
	elif bomb:
		# Round explosive charge behind a bright spark tip, shaded for depth.
		var core := d * -4.2
		for y in range(-9, 10):
			for x in range(-9, 10):
				var v := Vector2(x, y) - core
				var dist := v.length()
				if dist <= 3.35:
					var lit := v.dot(Vector2(-0.7, -0.7))
					if dist <= 1.4 and lit > 0.25:
						cells[Vector2i(x, y)] = TIP
					elif lit < -1.1:
						cells[Vector2i(x, y)] = HEAD_DARK
					else:
						cells[Vector2i(x, y)] = HEAD
		# Bright lit fuse spark right at the arrow tip.
		cells[at.call(-0.8, 0.0)] = HEAD
		cells[Vector2i.ZERO] = TIP
	else:
		# Pointed barbed broadhead: a sharp tip swept back into two barbs with
		# a notch between them, lit along its upper edge and shaded below.
		var head := PackedVector2Array([Vector2(0.6, 0.0), Vector2(-6.8, -4.1), Vector2(-4.4, 0.0),
				Vector2(-6.8, 4.1)])
		for q in _fill(head, d, n):
			var across := Vector2(q).dot(n) * facing
			if across >= 1.2:
				cells[q] = TIP
			elif across <= -1.2:
				cells[q] = HEAD_DARK
			else:
				cells[q] = HEAD
		cells[Vector2i.ZERO] = TIP

	return cells


## Itachi · Opus 5.5's kunai, tip at (0, 0): a leaf blade lit on one edge, a black
## grip wrapped in crimson every third pixel, a hollow ring pommel and a short crimson ribbon.
static func _opus_kunai_shape(at: Callable, d: Vector2, n: Vector2, facing: float, under: Vector2i) -> Dictionary:
	var cells := {}
	var blade := PackedVector2Array([Vector2(0.6, 0.0), Vector2(-5.0, -3.0), Vector2(-9.6, -1.3),
			Vector2(-9.6, 1.3), Vector2(-5.0, 3.0)])
	for q in _fill(blade, d, n):
		var across := Vector2(q).dot(n) * facing
		cells[q] = TIP if across >= 1.4 else (HEAD_DARK if across <= -1.0 else HEAD)
	for i in range(10, 19):
		var q0: Vector2i = at.call(-float(i), 0.0)
		cells[q0] = FLETCH if i % 3 == 0 else SHAFT
		if not cells.has(q0 + under):
			cells[q0 + under] = SHAFT_DARK
	var ring := d * -21.6
	for y in range(-26, 27):
		for x in range(-26, 27):
			var v := Vector2(x, y) - ring
			var dist := v.length()
			if dist <= 2.9 and dist >= 1.35:
				cells[Vector2i(x, y)] = HEAD if v.dot(LIGHT) > 0.0 else HEAD_DARK
	for i in range(25, 31):
		var sway := 0.0 if i < 27 else (1.0 if i < 29 else 2.0)
		cells[at.call(-float(i), sway * facing)] = FLETCH if i < 28 else FLETCH_DARK
	cells[Vector2i.ZERO] = TIP
	return cells


## Pixel-art ninja Kunai for Itachi · Neon: diamond obsidian-steel double blade,
## crimson cloth-wrapped handle, hollow pommel ring, and fluttering crimson ribbon.
static func _kunai_shape(angle: float, bomb: bool, drill := false) -> Dictionary:
	var d := Vector2.from_angle(angle)
	var n := d.orthogonal()
	var at := func(along: float, side: float) -> Vector2i:
		return Vector2i((d * along + n * side).round())
	var cells := {}
	var facing := -1.0 if n.dot(LIGHT) < 0.0 else 1.0
	# Wide diamond/leaf kunai blade (0 to -11 px)
	var blade := PackedVector2Array([
		Vector2(0.8, 0.0),
		Vector2(-6.5, -3.5),
		Vector2(-10.8, -1.6),
		Vector2(-11.4, 0.0),
		Vector2(-10.8, 1.6),
		Vector2(-6.5, 3.5),
	])
	for q in _fill(blade, d, n):
		var across := Vector2(q).dot(n) * facing
		if across >= 1.1:
			cells[q] = TIP
		elif across <= -0.9:
			cells[q] = HEAD_DARK
		else:
			cells[q] = HEAD
	# Razor central spine & bright tip
	cells[Vector2i.ZERO] = TIP
	cells[at.call(-1.0, 0.0)] = TIP
	if drill:
		for i in [3, 6, 9]:
			for q in _line_cells(at.call(-i, -2.5), at.call(-i - 1.5, 2.5)):
				cells[q] = TIP
	# Compact crimson cloth-wrapped handle (-11 to -16 px)
	for q in _line_cells(at.call(-11.0, 0.0), at.call(-16.0, 0.0)):
		cells[q] = SHAFT
		var under: Vector2i = at.call(Vector2(q).dot(d), -facing * 1.0)
		if not cells.has(under):
			cells[under] = SHAFT_DARK
	if bomb:
		# Paper-bomb explosive talisman wrapped around the kunai grip.
		var tag := PackedVector2Array([
			Vector2(-10.5, -2.6), Vector2(-15.5, -2.6),
			Vector2(-15.5, 2.6), Vector2(-10.5, 2.6),
		])
		for q in _fill(tag, d, n):
			cells[q] = TIP if absf(Vector2(q).dot(n)) < 0.9 else HEAD
	# Hollow circular pommel ring centered at -18.5 px
	var ring_c := d * -18.2
	for y in range(-23, 24):
		for x in range(-23, 24):
			var dist := (Vector2(x, y) - ring_c).length()
			if dist >= 1.45 and dist <= 2.75:
				var q := Vector2i(x, y)
				cells[q] = HEAD if Vector2(x, y).dot(n) * facing >= 0.0 else HEAD_DARK
	# Trailing crimson ribbon tied to the pommel ring (-20 to -24 px)
	var ribbon := PackedVector2Array([
		Vector2(-19.5, -0.6), Vector2(-24.0, -2.4),
		Vector2(-22.8, 0.5), Vector2(-24.2, 2.2), Vector2(-19.5, 0.8),
	])
	for q in _fill(ribbon, d, n):
		cells[q] = FLETCH if Vector2(q).dot(n) * facing >= 0.0 else FLETCH_DARK
	return cells


## Pixels whose centers fall inside a convex outline given along the arrow
## (x forward from the tip, y to the side), turned to the arrow's direction.
static func _fill(outline: PackedVector2Array, d: Vector2, n: Vector2) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var reach := 0.0
	for v in outline:
		reach = maxf(reach, v.length())
	var r := ceili(reach) + 1
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			var p := Vector2(x, y)
			if Geometry2D.is_point_in_polygon(Vector2(p.dot(d), p.dot(n)), outline):
				cells.append(Vector2i(x, y))
	return cells


static func _in_triangle(p: Vector2i, a: Vector2i, b: Vector2i, c: Vector2i) -> bool:
	var d1 := (b - a).x * (p - a).y - (b - a).y * (p - a).x
	var d2 := (c - b).x * (p - b).y - (c - b).y * (p - b).x
	var d3 := (a - c).x * (p - c).y - (a - c).y * (p - c).x
	return not ((d1 < 0 or d2 < 0 or d3 < 0) and (d1 > 0 or d2 > 0 or d3 > 0))


static func _wrap(p: Vector2, margin: float) -> Array[Vector2]:
	var offsets: Array[Vector2] = [Vector2.ZERO]
	if p.x < margin or p.x > Maps.WIDTH - margin:
		offsets.append(Vector2(Maps.WIDTH if p.x < margin else -Maps.WIDTH, 0))
	if p.y < margin or p.y > Maps.HEIGHT - margin:
		var dy := Vector2(0, Maps.HEIGHT if p.y < margin else -Maps.HEIGHT)
		for i in offsets.size():
			offsets.append(offsets[i] + dy)
	return offsets


# --- Powers ---------------------------------------------------------------------

## Clean pixel-art blade trail behind Mizu during Corte do Eco (both directions
## and all eight aim lanes), leaving the character silhouette uncovered.
func _mizu_lunge(f: Dictionary) -> void:
	var stats: Dictionary = Rules.HEROES.mizu
	var ticks: float = float(f.anim) * Rules.HZ
	var impact: float = float(stats.impact)
	var lunge_end: float = impact + float(Rules.LUNGE)
	var dir: Vector2 = f.get("aim", Vector2(f.facing, 0))
	if dir.length_squared() < 0.01:
		dir = Vector2(f.facing, 0)
	dir = dir.normalized()
	var side := dir.orthogonal()
	var c_hi := Color("75f5ff")
	var c_mid := Paint.HERO.mizu[3]
	var c_lo := Color("234d8a")
	if ticks < impact:
		var charge := clampf(ticks / maxf(1.0, impact), 0.0, 1.0)
		for shift in _wrap(f.pos, 48.0):
			var p: Vector2 = f.pos + shift
			_spark(p + dir * 18.0, c_hi, 2 + int(charge * 3.0), Paint.PALE)
			var lead := 12.0 + charge * 26.0
			_line(p + dir * 20.0, p + dir * (20.0 + lead), c_mid, 2)
		return
	var fade := 1.0 - clampf((ticks - lunge_end) / maxf(1.0, float(stats.ult) - lunge_end), 0.0, 1.0)
	if fade <= 0.05:
		return
	var progress := clampf((ticks - impact) / float(Rules.LUNGE), 0.0, 1.0)
	var tail := minf(42.0 + progress * 138.0, 170.0) * (0.35 + 0.65 * fade)
	var angle := dir.angle()
	for shift in _wrap(f.pos, tail + 56.0):
		var p: Vector2 = f.pos + shift
		# Trail starts behind Mizu's silhouette so her body and face stay completely clear.
		var back := p - dir * 20.0
		var end_pt := back - dir * tail
		var mid_pt := back - dir * (tail * 0.45)
		_line(back, mid_pt, Paint.PALE if fade > 0.6 else c_hi, 1)
		_line(mid_pt, end_pt, _tone(c_mid, fade), 1 if fade > 0.45 else 2)
		for off: float in [-11.0, 11.0]:
			var s_head := back - dir * 6.0 + side * off
			var s_mid := back - dir * (tail * 0.55) + side * (off * 0.72)
			var s_tail := back - dir * (tail * 0.88) + side * (off * 0.3)
			_line(s_head, s_mid, _tone(c_hi, fade), 1 if fade > 0.5 else 2)
			_line(s_mid, s_tail, _tone(c_lo, fade), 2)
		# Pixel motes trailing along the wake (matches the dotted dash feel).
		var count := 14 if motion else 5
		for i in count:
			var frac := _noise(i * 17 + f.id * 13)
			var drift := (_noise(i * 29 + f.id * 7) - 0.5) * 28.0 * (1.0 - frac * 0.55)
			var mote := back - dir * (tail * frac) + side * drift
			var cell := _cell(mote)
			var ink := Paint.PALE if i % 4 == 0 and fade > 0.5 else (c_hi if i % 2 == 0 else _tone(c_mid, fade))
			var sz := 2 if frac < 0.45 and fade > 0.5 and i % 3 == 0 else 1
			_px(cell, ink, sz, sz)
		# Crisp leading blade arc during the active lunge.
		if progress >= 0.1 and progress <= 0.92 and ticks <= lunge_end + 1.0:
			var arc_center := p + dir * 10.0
			_ring(arc_center, 36.0 + progress * 10.0, 2, c_hi, angle, 0.78)
			_ring(arc_center, 38.0 + progress * 10.0, 1, Paint.PALE, angle, 0.52)


## Armed parked shadow indicator (5 s breathing aura + discrete countdown ring/bar)
## and spectral wake once Mizu reactivates Corte do Eco.
func _echo_trail(e: Dictionary) -> void:
	var dir: Vector2 = e.get("aim", Vector2.RIGHT)
	if dir.length_squared() < 0.01:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var side := dir.orthogonal()
	var c_echo := Color("75f5ff")
	var c_deep := Color("2b8ec4")
	if float(e.delay) > 0.0:
		var total: float = Rules.ECHO_DELAY * Rules.DT
		var rem := clampf(float(e.delay) / total, 0.0, 1.0)
		var urgent: bool = float(e.delay) <= 1.25
		var blink: bool = urgent and motion and floori(_clock * 12.0) % 2 == 0
		var pulse := 0.5 + 0.5 * sin(_clock * (11.0 if urgent else 5.2)) if motion else 0.5
		var ring_r := 32.0 + pulse * 4.5
		var arc_span := PI * rem
		var accent := Paint.PALE if blink else c_echo
		for shift in _wrap(e.pos, 64.0):
			var p: Vector2 = e.pos + shift
			# Grounded spectral anchor ring + depleting countdown arc centered on the shadow.
			_ring(p, ring_r, 1, c_deep, 0.0, PI, 10, _clock * 1.1 if motion else 0.0)
			if rem > 0.02:
				_ring(p, ring_r + 3.0, 2, accent, -PI * 0.5, arc_span)
			# Crisp pixel countdown bar just under the shadow's feet (18 px wide + 1 px outline).
			var bar_w := 18
			var fill_w := maxi(1, roundi(float(bar_w) * rem))
			var foot := _cell(p + Vector2(0, Rules.HALF.y + 7.0)) - Vector2i(bar_w / 2, 0)
			_px(foot - Vector2i(1, 1), OUTLINE, bar_w + 2, 4)
			_px(foot, c_deep.lerp(OUTLINE, 0.55), bar_w, 2)
			_px(foot, accent, fill_w, 2)
			# Subtle rising spectral motes around the parked shadow silhouette.
			var motes := 5 if motion else 2
			for i in motes:
				var phase := fposmod((_clock * 1.35 if motion else 0.35) + float(i) * 0.21 + float(e.owner) * 0.17, 1.0)
				var mx := (_noise(i * 31 + int(e.owner) * 7) - 0.5) * 32.0
				var my := Rules.HALF.y - 6.0 - phase * 48.0
				var q := _cell(p + Vector2(mx, my))
				_px(q, Paint.PALE if phase < 0.28 else c_echo, 2 if phase < 0.35 else 1, 2 if phase < 0.35 else 1)
			# Small directional chevron showing saved orientation.
			_spark(p + dir * 24.0, accent, 2 if pulse > 0.5 else 1, Paint.PALE)
		return
	var travel_t := clampf((e.age - Rules.ECHO_DELAY * Rules.DT) / (Rules.ECHO_TRAVEL * Rules.DT), 0.0, 1.0)
	var tail := minf(32.0 + travel_t * Rules.ECHO_RANGE, 185.0)
	var angle := dir.angle()
	for shift in _wrap(e.pos, tail + 56.0):
		var p: Vector2 = e.pos + shift
		var back := p - dir * 16.0
		var end_pt := back - dir * tail
		_line(back, end_pt, c_echo, 2)
		for off: float in [-9.0, 9.0]:
			_line(back - dir * 6.0 + side * off, back - dir * (tail * 0.78) + side * (off * 0.4), c_deep, 2)
		var count := 12 if motion else 4
		for i in count:
			var frac := _noise(i * 23 + int(e.owner) * 11)
			var drift := (_noise(i * 43 + int(e.owner) * 5) - 0.5) * 22.0 * (1.0 - frac * 0.5)
			var q := _cell(back - dir * (tail * frac) + side * drift)
			_px(q, Paint.PALE if i % 4 == 0 else c_echo, 2 if frac < 0.4 and i % 3 == 0 else 1,
					2 if frac < 0.4 and i % 3 == 0 else 1)
		_ring(p + dir * 8.0, 32.0, 2, c_echo, angle, 0.72)
		_ring(p + dir * 8.0, 34.0, 1, Paint.PALE, angle, 0.48)


## The warden's reach is active from tick zero until the action expires.
## Anchor the edge to the fighter, not the old event position. A small glint
## follows the whole active sector without masking the painted contact pose.
func _warden_sweep(f: Dictionary) -> void:
	var reach: float = Rules.HEROES.knight.reach
	var phase := clampf(f.anim * Rules.HZ / Rules.HEROES.knight.melee, 0.0, 1.0)
	var angle: float = f.aim.angle()
	var span := acos(.35)
	var heat := Color("ff7945") if f.get("berserk", 0.0) > 0.0 else Color("ffd27a")
	var bright := 1.0 - smoothstep(.1, 1.0, phase)
	for shift in _wrap(f.pos, reach + 6.0):
		var p: Vector2 = f.pos + shift
		draw_arc(p, reach, angle - span, angle + span, 40, Color(heat, .16 + bright * .27), 1.5, true)
		var a: float = angle + (phase * 1.48 - .32) * f.facing
		var half_width := minf(.07 + .33 * bright, span - absf(angle - a))
		draw_arc(p, reach, a - half_width, a + half_width, 18, Color(heat, .75), 3.5, true)
		draw_arc(p, reach - 1.0, a - half_width, a + half_width, 18, Color(1, .99, .88, .5 + .5 * bright), 1.6, true)


func _telegraph(f: Dictionary) -> void:
	var stats: Dictionary = Rules.HEROES[f.hero]
	var fraction: float = float(f.anim) * Rules.HZ / stats.impact
	if fraction >= 1 or f.hero in ["mizu", "knight", "sol"]:
		return
	var center: Vector2 = f.pos
	var c: Color = Paint.HERO[f.hero][3]
	var light := c.lerp(Paint.PALE, .55)
	var deep := Color("0b1936")
	var tick_seed := floori(_clock * 18.0) if motion else 3
	for offset in _wrap(center, stats.radius + 24.0):
		var p: Vector2 = center + offset
		if f.hero == "storm":
			# Gathering tempest: inward crackling storm tendrils & vertical thunder precursor (NO flat blue circle).
			var arms := 8 if motion else 6
			var pull := 1.0 - fraction * 0.62
			for j in arms:
				var base_a := j * TAU / float(arms) + fraction * 0.85
				var seed := tick_seed * 17 + j * 11
				var outer_r: float = stats.radius * (0.92 + 0.12 * _noise(seed)) * pull
				var inner_r: float = maxf(16.0, outer_r * (0.48 - 0.18 * fraction))
				var a0 := base_a + (_noise(seed + 3) - 0.5) * 0.25
				var tip := p + Vector2.from_angle(a0) * outer_r
				var mid := p + Vector2.from_angle(a0 + 0.14) * inner_r
				_bolt(tip, mid, seed, c if fraction < 0.65 else light, 3.2)
				if j % 2 == 0 or fraction > 0.55:
					_spark(tip, light if fraction > 0.65 else c, 3 if fraction > 0.6 else 2, Paint.PALE)
			# Sky-thunder precursor shafts flickering above Storm Dragon as impact nears.
			if fraction > 0.30:
				var climb := clampf((fraction - 0.30) / 0.70, 0.0, 1.0)
				for s in [-1, 0, 1]:
					if s != 0 and climb < 0.45:
						continue
					var sx := float(s) * (24.0 - 10.0 * climb)
					var top := p + Vector2(sx, -110.0 - 150.0 * climb)
					var bot := p + Vector2(sx * 0.4, -18.0)
					_bolt(top, bot, tick_seed * 13 + s * 5, Paint.PALE if climb > 0.72 and s == 0 else light, 3.6)
			# Tight electric charge star at Storm Dragon's fists/center (never a giant disc).
			var core_arm := 3 + floori(fraction * 7.0)
			_spark(p + Vector2(0, -8.0), light, core_arm, Color.WHITE)
			for k in 6:
				var ka := k * TAU / 6.0 - fraction * 3.2
				var kr := (36.0 - 20.0 * fraction) + 4.0 * sin(float(tick_seed + k))
				var q := _cell(p + Vector2.from_angle(ka) * kr)
				_px(q - Vector2i(1, 0), deep, 3, 2)
				_px(q, Paint.PALE if k % 2 == 0 else light, 2, 2)
			continue
		if f.hero == "itachi_neon":
			# Tsukuyomi · Corvos telegraph: crimson Mangekyo eclipse ring + converging crows at ult_point.
			var focus: Vector2 = f.get("ult_point", f.pos)
			var c_red := Color("e63946")
			var c_hi := Color("ff7582")
			var c_dark := Color("0d0712")
			for fshift in _wrap(focus, stats.radius + 24.0):
				var fp: Vector2 = focus + fshift
				var moon_r := (18.0 + 34.0 * fraction)
				_ring(fp, moon_r, 2, c_red, 0.0, PI, 12, fraction * 2.4)
				_ring(fp, moon_r * 0.45, 1, c_hi, 0.0, PI)
				# Three Mangekyo pinwheel spokes spinning inward
				for sp in 3:
					var sa := sp * TAU / 3.0 + fraction * 3.8
					_line(fp + Vector2.from_angle(sa) * 6.0, fp + Vector2.from_angle(sa) * moon_r, c_red)
				# Converging black crow silhouettes sweeping toward Tsukuyomi focus
				for ci in 6:
					var ca := ci * TAU / 6.0 - fraction * 2.2
					var cr: float = stats.radius * (1.0 - fraction * 0.72)
					var cp := _cell(fp + Vector2.from_angle(ca) * cr)
					_px(cp - Vector2i(2, 0), c_dark, 5, 2)
					_px(cp - Vector2i(4, 1), c_dark, 3, 1)
					_px(cp + Vector2i(2, -1), c_dark, 3, 1)
					_px(cp, c_red, 1, 1)
			# Sharingan eye-flare glint at Itachi's own position
			_spark(p + Vector2(float(f.facing) * 4.0, -14.0), c_red, 3 + floori(fraction * 5.0), Color.WHITE)
			continue
		# Fallback crisp angular charge cross for any other future hero (no flat circle).
		var size := 4 + floori(fraction * 10.0)
		_spark(p, light, size, Paint.PALE)


## Clip the painted burst to the same open lines as the hit. Trace in world
## coordinates (including seams), then project the cel onto each visible wedge.
func _bomb_bloom(p: Vector2, radius: float, t: float) -> void:
	var cell := mini(19, int(t * 20)) if motion else 4
	var centre := Vector2(cell % 5 + .5, floori(cell / 5.0) + .5)
	var size := Vector2(5, 4)
	var modulate := Color(1, 1, 1, .93 if motion else .78 * (1.0 - t))
	var points := PackedVector2Array([Vector2.ZERO])
	var uv := PackedVector2Array([centre / size])
	var indices := PackedInt32Array()
	const RAYS := 80
	for i in RAYS:
		var v := Vector2.from_angle(TAU * i / RAYS) * radius
		if _grid != null:
			v = Maps.delta(p, _grid.trace(p, v))
		points.append(v)
		uv.append((centre + .5 * v / radius) / size)
		indices.append_array(PackedInt32Array([0, i + 1, (i + 1) % RAYS + 1]))
	for shift in _wrap(p, radius):
		draw_set_transform(p + shift)
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, points,
			PackedColorArray([modulate]), uv, PackedInt32Array(), PackedFloat32Array(), BLOOM.get_rid())
	draw_set_transform(Vector2.ZERO)


func _raven_warning(f: Dictionary) -> void:
	var stats: Dictionary = Rules.HEROES.itachi_astra
	var progress: float = float(f.anim) * Rules.HZ / stats.impact
	var origin: Vector2 = f.get("roost", f.pos)
	var distance := Maps.delta(origin, f.ult_point).length()
	for wave in range(1, 4):
		var reach: float = stats.range * wave / 3.0
		if wave > progress:
			var mark := Maps.wrap_pos(origin + f.aim * minf(distance, reach))
			for shift in _wrap(mark, 50):
				_raven(mark + shift, 1.1 + maxf(0, progress-wave+1), _clock * 19 + wave, .78)
		if reach >= distance:
			break


func _raven(p: Vector2, size: float, phase: float, alpha: float) -> void:
	var wing := -6.0 - 8.0 * sin(phase)
	var dark := Color("100b21", alpha)
	for side in [-1, 1]:
		draw_set_transform(p, 0, Vector2(side, 1) * size)
		draw_colored_polygon(PackedVector2Array([Vector2(-1, 1), Vector2(6, wing*.6-3),
				Vector2(19, wing-3), Vector2(13, wing+1), Vector2(16, wing+1),
				Vector2(8, wing*.6+3), Vector2(3, 4), Vector2(5, 8), Vector2(-1, 6)]), dark)
		draw_line(Vector2(4, wing*.4-2), Vector2(18, wing-3), Color("ff3854", alpha), 1)
	draw_set_transform(Vector2.ZERO)
	draw_circle(p, 3.4*size, dark)
	draw_circle(p + Vector2(1, -1)*size, 1.1*size, Color("ff4157", alpha))


func _flock(p: Vector2, radius: float, t: float) -> void:
	var fade := 1.0 - t*t
	for shift in _wrap(p, radius + 44):
		var core := p + shift
		draw_circle(core, radius * (1.0 - t*.4), Color("ba0d36", .21*fade))
		for i in 10:
			var axis := Vector2.from_angle(i*2.4 + t*1.7)
			var at := core + axis * radius * (t*.70 + .11 + (i%3)*.14)
			var tail := at - axis.rotated(.48) * 36
			draw_colored_polygon(PackedVector2Array([at + axis.orthogonal()*5, at - axis.orthogonal()*5, tail]), Color("db113f", .8*fade))
			_line(at, tail, Color("ff665a", fade))
			_raven(at, .62 + (i%3)*.29, t*12+i, fade)
		_raven(core - Vector2(0,t*60), 2.8 - t, t*9, fade)


# --- Itachi · Opus 5.5 ---------------------------------------------------------------

func _hero_of(actor: int) -> String:
	var fighters: Array = _state.get("fighters", [])
	return fighters[actor].hero if actor >= 0 and actor < fighters.size() else ""


## A kunai in flight drags a dark shadow streak with a crimson core and sheds a
## few red sparks, so it never reads as a wooden arrow.
func _opus_kunai_trail(p: Vector2, a: Dictionary) -> void:
	var v: Vector2 = a.vel
	if v.length_squared() < 1.0:
		return
	var back := -v.normalized()
	var side := back.orthogonal()
	var reach := minf(54.0, 10.0 + a.age * 520.0)
	var start := p + back * 24.0
	_beam(start, start + back * reach, 3, CROW_INK)
	_line(start, start + back * reach * 0.75, BLOOD)
	_line(start + side * U, start + back * reach * 0.4 + side * U, BLOOD_LIGHT, 2)
	if motion:
		for i in 4:
			var frac := fposmod(_noise(a.id * 7 + i) + a.age * 3.0, 1.0)
			var drift := (_noise(a.id * 13 + i * 5) - 0.5) * 10.0
			_px(_cell(start + back * reach * frac + side * drift), BLOOD if i % 2 else BLOOD_DEEP)


## A pixel crow centred at `p`, wings up or down, mirrored when flying left.
func _opus_crow_px(p: Vector2, up: bool, left: bool) -> void:
	var rows: Array = CROW_UP if up else CROW_DOWN
	var o := _cell(p) - Vector2i(4, 2)
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var ch := row[row.length() - 1 - x] if left else row[x]
			if ch == "k":
				_px(o + Vector2i(x, y), CROW_INK)
			elif ch == "r":
				_px(o + Vector2i(x, y), BLOOD_LIGHT)


## Three tomoe turning around `center` (Sharingan), outlined so they read anywhere.
func _opus_tomoe(center: Vector2, radius: float, turn: float, c: Color) -> void:
	for i in 3:
		var a := turn + i * TAU / 3.0
		var q := _cell(center + Vector2.from_angle(a) * radius)
		var tail := _cell(center + Vector2.from_angle(a - 0.5) * (radius + 3.0))
		_px(q - Vector2i(1, 1), OUTLINE, 4, 4)
		_px(q, c, 2, 2)
		_px(tail, c)


## Tsukuyomi Carmesim on the caster: the Mangekyō turns at the eyes while the cone
## gathers, then the crimson gaze sweeps out along the aim and fades.
func _opus_tsukuyomi_cast(f: Dictionary) -> void:
	var stats: Dictionary = Rules.HEROES.itachi_opus
	var ticks: float = float(f.anim) * Rules.HZ
	var impact := float(stats.impact)
	var dir: Vector2 = f.aim if f.aim.length_squared() > 0.01 else Vector2(f.facing, 0)
	dir = dir.normalized()
	var half := acos(Rules.TSUKUYOMI_CONE)
	var reach: float = stats.range
	for shift in _wrap(f.pos, reach + 20.0):
		var body: Vector2 = f.pos + shift
		var eye := body + Vector2(4.0 * signf(dir.x if absf(dir.x) > 0.1 else float(f.facing)), -f.half.y + 14.0)
		if ticks < impact:
			var charge := clampf(ticks / impact, 0.0, 1.0)
			_ring(eye, 14.0 + 12.0 * (1.0 - charge), 2, BLOOD_DEEP, 0.0, PI, 6, _clock * 4.0)
			_opus_tomoe(eye, 9.0 + 6.0 * (1.0 - charge), _clock * 9.0, BLOOD)
			for side: float in [-1.0, 1.0]:
				var edge := dir.rotated(side * half)
				_line(eye + edge * 18.0, eye + edge * (18.0 + reach * charge), BLOOD_DEEP if charge < 0.7 else BLOOD, 2)
			for i in (8 if motion else 3):
				var frac := fposmod(_noise(i * 11 + f.id) - charge * 1.5, 1.0)
				var a := dir.angle() + (_noise(i * 29) - 0.5) * half * 2.0
				_px(_cell(eye + Vector2.from_angle(a) * (20.0 + reach * 0.6 * frac)), BLOOD if i % 3 else BLOOD_LIGHT, 2, 2)
			continue
		var t := clampf((ticks - impact) / maxf(1.0, float(stats.ult) - impact), 0.0, 1.0)
		var fade := 1.0 - t
		var sweep := reach * clampf(t * 3.0, 0.15, 1.0)
		var fan := PackedVector2Array([eye])
		for i in 13:
			fan.append(eye + dir.rotated(-half + half * 2.0 * i / 12.0) * sweep)
		_dither_polygon(fan, BLOOD if fade > 0.5 else BLOOD_DEEP, QUARTER if fade > 0.55 else SPARSE)
		for side: float in [-1.0, 1.0]:
			var edge := dir.rotated(side * half)
			_beam(eye + edge * 10.0, eye + edge * sweep, 2, _tone(BLOOD, fade))
		_ring(eye, sweep, 3 if fade > 0.5 else 2, _tone(BLOOD, fade), dir.angle(), half)
		_ring(eye, sweep - 4.0, 1, OUTLINE, dir.angle(), half)
		_opus_tomoe(eye, 8.0, _clock * 14.0, BLOOD_LIGHT if fade > 0.5 else BLOOD)
		_spark(eye, BLOOD, 3 if fade > 0.4 else 2, Paint.PALE)


## A rival caught in Tsukuyomi: tomoe orbit the frozen body, a draining arc counts
## the genjutsu down, and the crows close in during its last third.
func _opus_genjutsu_mark(f: Dictionary) -> void:
	var left := clampf(f.genjutsu / (Rules.GENJUTSU * Rules.DT), 0.0, 1.0)
	for shift in _wrap(f.pos, 140.0):
		var c: Vector2 = f.pos + shift
		_ring(c, 44.0, 2, BLOOD_DEEP, 0.0, PI, 8, -_clock * 2.5)
		_ring(c, 48.0, 2, BLOOD, -PI * 0.5, PI * left)
		_opus_tomoe(c, 32.0, _clock * 5.0, BLOOD)
		var drip := floori(_clock * 12.0)
		for i in 3:
			var x := (_noise(i * 17 + f.id) - 0.5) * 30.0
			var y := fposmod(float(drip + i * 5) * 3.0, 50.0) - 20.0
			_px(_cell(c + Vector2(x, y)), BLOOD_LIGHT if i == 0 else BLOOD, 1, 2)
		if left < 0.38:
			var close := left / 0.38
			for i in 6:
				var a := i * TAU / 6.0 + 0.3
				var p := c + Vector2.from_angle(a) * (26.0 + 120.0 * close)
				_opus_crow_px(p, floori(_clock * 14.0 + i) % 2 == 0, cos(a) > 0.0)


## Crimson cross slash where a kunai bites, with two dark shards flying off.
func _opus_kunai_hit(p: Vector2, t: float, flash: bool) -> void:
	var fade := 1.0 - t
	var k := 1.0 - fade * fade
	if flash:
		_spark(p, BLOOD, 6, Color.WHITE)
	var arm := (6.0 + 10.0 * k) * U * 0.5
	for diag: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
		_beam(p - diag * arm, p + diag * arm, 2, _tone(BLOOD, fade))
	for i in 4:
		var d := Vector2.from_angle(i * TAU / 4.0 + 0.6)
		_px(_cell(p + d * (6.0 + 22.0 * k)), CROW_INK if i % 2 else BLOOD_DEEP, 2, 2)


## Tanto slash: a thin crimson crescent led by a white edge, quicker than a sword arc.
func _opus_tanto_slash(e: Dictionary, t: float, flash: bool) -> void:
	var dir: Vector2 = e.dir.normalized() if not e.dir.is_zero_approx() else Vector2.RIGHT
	var reach := float(e.get("radius", 78.0))
	var fade := 1.0 - t
	var k := 1.0 - fade * fade
	for shift in _wrap(e.pos, reach + 12.0):
		var o: Vector2 = e.pos + shift
		var r := reach * (0.7 + 0.3 * k)
		_ring(o, r, 3 if fade > 0.5 else 2, _tone(BLOOD, fade), dir.angle() - 0.25 + t * 0.6, 0.75 - t * 0.35)
		if fade > 0.45:
			_ring(o, r + U, 1, Paint.PALE, dir.angle() - 0.15 + t * 0.6, 0.5 - t * 0.3)
		if flash:
			_spark(o + dir * r, BLOOD_LIGHT, 5, Color.WHITE)


func _effect(e: Dictionary, t: float, age: float) -> void:
	if e.get("kind") == "itachi_astra":
		if e.type == "explosion":
			_flock(e.pos, e.radius, t)
		elif e.type == "melee":
			for shift in _wrap(e.pos, 105):
				var p: Vector2 = e.pos + shift
				var side := -1.0 if e.dir.x < 0 else 1.0
				var slash: Vector2 = e.dir.rotated(side * (t*1.4 - .3))
				var hand := p + Vector2(side*(38-25*t), -24+12*t)
				var tip := hand + slash*44
				var back := hand + slash.rotated(-side*.36)*38
				draw_colored_polygon(PackedVector2Array([hand, tip, back]), Color("ed124b", .57*(1-t)))
				_line(back, tip, Color("ffb495", 1-t))
				_spark(tip, Color("ff4558", 1-t), 3)
		return
	if e.get("kunai", false):
		for shift in _wrap(e.pos, 50):
			for i in 7:
				var axis: Vector2 = -e.dir.rotated((i-3)*.49)
				var tip: Vector2 = e.pos + shift + axis*(5+32*t)
				_beam(tip-axis*10, tip, 2, Color("ff2a52", 1-t))
			_spark(e.pos + shift, Color("ff4760", 1-t), 3)
		return
	if e.type == "explosion" and e.get("kind") == "bomb":
		_bomb_bloom(e.pos, e.radius, t)
		return
	var c: Color = Paint.SLOT[e.actor] if e.actor >= 0 and e.actor < 4 else Paint.GOLD
	if e.type == "kill":
		c = Paint.SLOT[e.target]
	elif e.type in ["mob_hit", "mob_down"]:
		# Monster kinds are not ammunition. Identify the player by the sparks.
		c = c.lerp(Paint.PALE, .25)
	elif e.type == "chest_spawn" or e.get("physical", false):
		c = Paint.GOLD
	elif e.get("kind") == "shield":
		c = WARD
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
	var rise := 0.0
	var flash := age < FLASH
	match e.type:
		"tsukuyomi":
			var dir: Vector2 = e.dir.normalized() if not e.dir.is_zero_approx() else Vector2.RIGHT
			for shift in _wrap(p, 90.0):
				var o := p + shift
				if flash:
					_spark(o, BLOOD, 14, Color.WHITE)
				for ring in 3:
					var rr := (18.0 + 70.0 * k) * (1.0 + ring * 0.45)
					_ring(o, rr, 2 if fade > 0.5 else 1, _tone(BLOOD if ring % 2 == 0 else BLOOD_DEEP, fade))
				for i in (9 if motion else 4):
					var a := dir.angle() + (_noise(i * 37) - 0.5) * 1.6
					var crow := o + Vector2.from_angle(a) * (20.0 + 150.0 * k) + Vector2(0, -40.0 * k * _noise(i * 3))
					_opus_crow_px(crow, floori(age * 16.0 + i) % 2 == 0, cos(a) < 0.0)
			for id in e.get("targets", []):
				var fighters: Array = _state.get("fighters", [])
				if id is int and id < fighters.size() and fade > 0.4:
					_spark(fighters[id].pos, BLOOD, 8 if flash else 4, Color.WHITE)
			return
		"crows":
			for shift in _wrap(p, 120.0):
				var o := p + shift
				if flash:
					_spark(o, BLOOD_LIGHT, 12, Color.WHITE)
				var arm := (14.0 + 26.0 * k) * U * 0.5
				for diag: Vector2 in [Vector2(1, 1), Vector2(1, -1)]:
					_beam(o - diag * arm, o + diag * arm, 3 if fade > 0.5 else 2, _tone(BLOOD, fade))
				for i in (12 if motion else 5):
					var a := i * TAU / 12.0 + _noise(i * 7) * 0.4
					var crow := o + Vector2.from_angle(a) * (12.0 + 120.0 * k) + Vector2(0, -30.0 * k)
					_opus_crow_px(crow, floori(age * 18.0 + i) % 2 == 0, cos(a) < 0.0)
			return
		"genjutsu_break":
			for i in 8:
				var shard := p + Vector2.from_angle(i * TAU / 8.0) * (16.0 + 40.0 * k)
				var q := _cell(shard)
				_px(q - Vector2i(1, 1), OUTLINE, 4, 4)
				_px(q, BLOOD_LIGHT if i % 2 else BLOOD, 2, 2)
			return
		"mob_hit", "mob_down":
			var down: bool = e.type == "mob_down"
			if flash:
				_spark(p, c, 8 if down else 4, Color.WHITE)
			if not down:
				# A short crossed cut, without a label or full-screen shake.
				var cut := Vector2(1, -1) * (2.0 + 4.0 * k) * U
				_line(p - cut, p + cut, _tone(c, fade))
				return
			var boss: bool = e.kind == "queen"
			var enamel: Color = {"ram":Color("ff9348"), "wisp":Color("ff5860"),
					"seer":Color("d483ff"), "queen":Paint.GOLD}[e.kind]
			size = 132.0 if boss else (64.0 if e.kind == "ram" else 50.0)
			amount = 23 if boss else 9
			rise = -32.0 if e.kind == "ram" else 37.0
			if motion:
				for shift in _wrap(p, size):
					var center := p + shift
					if fade > .38:
						_ring(center, (k + .14) * size, 4 if flash else 2, _tone(enamel, fade),
								0, PI, 6 if boss else 3, t + e.actor)
					for i in (12 if boss else 4):
						var ray := Vector2.from_angle(i * TAU / (12 if boss else 4) + .65)
						var at := center + ray * size * k
						var tip := at + ray.rotated(t * 4) * (16 if boss else 8) * U * fade
						_line(at, tip, _tone(enamel, fade))
						_px(_cell(at), _tone(Paint.PALE, fade), 2, 2)
			c = enamel.lerp(c, .32)
		"shield_break":
			c = WARD
			size = 52.0
			amount = 10
			if fade > .25:
				for i in 8:
					var sa := i * TAU / 8.0 + t * 0.35
					var shard_p := p + Vector2.from_angle(sa) * (18.0 + k * 34.0)
					var o := _cell(shard_p)
					_px(o - Vector2i(1, 1), OUTLINE, 4, 4)
					_px(o, Paint.PALE if flash or i % 2 == 0 else WARD, 2, 2)
		"explosion", "kill":
			var kind: String = e.get("kind", "")
			size = float(e.get("radius", 77.0))
			amount = 26 if kind == "storm" else 20
			var bolt_seed := floori(age * 22.0) if motion else 1
			for shift in _wrap(p, size + 24.0):
				var q := p + shift
				if kind == "storm":
					# Thunder Tempest detonation: vertical sky bolts + branching radial lightning + storm chevrons (ZERO circles!).
					var c_edge := Color("0a1530")
					var c_mid := Color("3cd8ff")
					var c_hi := Color("c6fbff")
					if flash:
						_spark(q, c_mid, 18, Color.WHITE)
						for diag in [Vector2(1, 1), Vector2(1, -1)]:
							_beam(q - diag * size * 0.55, q + diag * size * 0.55, 3, Color.WHITE)
					# 3 dramatic jagged sky-to-ground thunderbolts slamming into the impact zone.
					if fade > 0.18:
						var cols := [-52.0, 0.0, 52.0] if motion else [0.0]
						for ci in cols.size():
							var ox: float = cols[ci] * (0.65 + 0.45 * k)
							var top := q + Vector2(ox + (_noise(bolt_seed + ci * 11) - 0.5) * 34.0, -340.0)
							var bot := q + Vector2(ox * 0.35, 22.0)
							var main_col: bool = ci == 1 or cols.size() == 1
							var segs := 10
							var bn := (bot - top).normalized().orthogonal()
							var pts := PackedVector2Array([top])
							for s in range(1, segs):
								var sf := float(s) / float(segs)
								var jag := (_noise(bolt_seed * 23 + ci * 17 + s * 7) - 0.5) * (34.0 if main_col else 22.0)
								pts.append(top.lerp(bot, sf) + bn * jag)
							pts.append(bot)
							var w_main := (7.0 if main_col else 4.5) if fade > 0.52 else (4.5 if main_col else 3.0)
							draw_polyline(pts, c_edge, w_main + 4.0, false)
							draw_polyline(pts, _tone(c_mid, fade), w_main, false)
							if fade > 0.32:
								draw_polyline(pts, Color.WHITE if main_col else c_hi, maxf(1.8, w_main * 0.45), false)
					# 10 branching radial lightning forks illuminating the full blast reach organically.
					var forks := 10 if motion else 6
					for j in forks:
						var seed := bolt_seed * 13 + j * 23
						var a := j * TAU / float(forks) + (_noise(j * 31) - 0.5) * 0.34
						var dir := Vector2.from_angle(a)
						var reach := size * (0.45 + 0.58 * k) * (0.85 + 0.20 * _noise(seed + 5))
						var start := q + dir * (12.0 + 18.0 * t)
						var tip := q + dir * reach
						_bolt(start, tip, seed, _tone(c_mid, fade), 5.5)
						if fade > 0.38:
							_bolt(start, tip, seed + 3, Color.WHITE if j % 2 == 0 else c_hi, 3.2)
							# Secondary lightning fork branching off mid-bolt.
							var branch_from := start.lerp(tip, 0.58)
							var branch_dir := dir.rotated(0.42 if j % 2 == 0 else -0.42)
							_bolt(branch_from, branch_from + branch_dir * (reach * 0.38), seed + 9, _tone(c_hi, fade), 3.6)
						if fade > 0.28:
							_spark(tip, c_hi if j % 2 == 0 else c_mid, 4 if fade > 0.6 else 2, Color.WHITE)
					# Sharp gust wind chevrons bursting diagonally outward (zero circles).
					if fade > 0.22:
						for g in 6:
							var ga := g * TAU / 6.0 + 0.3
							var gd := Vector2.from_angle(ga)
							var gn := gd.orthogonal()
							var gp := q + gd * (size * (0.30 + 0.65 * k))
							var span := (14.0 + 12.0 * fade) * U * 0.5
							_line(gp + gd * 4.0, gp - gd * 8.0 + gn * span, _tone(c_hi, fade))
							_line(gp + gd * 4.0, gp - gd * 8.0 - gn * span, _tone(c_hi, fade))
					continue
				if kind == "itachi_neon":
					# Tsukuyomi · Corvos detonation: Blood-Crimson Eclipse Moon + Mangekyo Sharingan
					# pinwheel + swirling tempest of pixel-art black crows + organic Amaterasu flames!
					var c_void := Color("0a060e")
					var c_deep := Color("6e0d1d")
					var c_red := Color("e63946")
					var c_bright := Color("ff808c")
					var moon_r := size * (0.28 + 0.52 * k)
					if flash:
						_disc(q, size * 0.42, c_red, HALF)
						_spark(q, c_bright, 16, Color.WHITE)
					# Blood-crimson Tsukuyomi moon halo + rotating 3-blade Mangekyo geometry
					if fade > 0.16:
						_disc(q, moon_r * 0.62, c_deep, QUARTER if fade > 0.45 else SPARSE)
						_ring(q, moon_r, 3 if fade > 0.55 else 2, _tone(c_red, fade))
						_ring(q, moon_r + 3.0 * U, 1, c_void)
						_ring(q, moon_r * 0.42, 2, c_void)
						_ring(q, moon_r * 0.44, 1, _tone(c_bright, fade))
						for sp in 3:
							var sa := sp * TAU / 3.0 + t * 4.2
							var sd := Vector2.from_angle(sa)
							var sn := sd.orthogonal()
							_beam(q + sd * (moon_r * 0.18), q + sd * (moon_r * 0.94) + sn * (moon_r * 0.22), 2, c_void)
							_line(q + sd * (moon_r * 0.18), q + sd * (moon_r * 0.94) + sn * (moon_r * 0.22), _tone(c_red, fade))
					# Swirling flock of 10 crisp pixel-art black crows bursting across the blast radius!
					var flap := floori(_clock * 20.0) % 2
					var crow_n := 10 if motion else 6
					for ci in crow_n:
						var ca := ci * TAU / float(crow_n) + t * 2.9 + _noise(ci * 17) * 0.4
						var cr := size * (0.24 + 0.78 * k) * (0.72 + 0.34 * _noise(ci * 29))
						var cp := _cell(q + Vector2.from_angle(ca) * cr)
						var wy := -2 if ((flap + ci) % 2 == 0) else 2
						_px(cp - Vector2i(2, 0), c_void, 5, 2)
						_px(cp - Vector2i(5, wy), c_void, 4, 2)
						_px(cp + Vector2i(2, wy), c_void, 4, 2)
						_px(cp - Vector2i(1, 0), Color("2c2238"), 2, 1)
						if fade > 0.35:
							_px(cp + Vector2i(1, -1), c_bright if ci % 2 == 0 else c_red, 1, 1)
					# Organic stepped Amaterasu flame tongues licking around the Mangekyo moon + rising embers
					var flame_n := 8 if motion else 5
					for fi in flame_n:
						var fa := lerpf(-0.18, PI + 0.18, float(fi) / float(maxi(1, flame_n - 1)))
						var arc_r := moon_r * (0.84 + 0.22 * _noise(fi * 19 + 3))
						var rise_y := k * (14.0 + 22.0 * _noise(fi * 13 + bolt_seed))
						var sway_x := sin(_clock * 15.0 + float(fi) * 1.9 + t * 6.0) * 4.5
						var fbase := _cell(q + Vector2(cos(fa) * arc_r + sway_x, sin(fa) * arc_r * 0.72 - rise_y))
						var tiers := maxi(3, roundi((4.5 + 2.5 * _noise(fi * 11)) * fade))
						var lean := -1 if ((fi + bolt_seed) % 2 == 0) else 1
						for ti in tiers:
							var frac := float(ti) / float(tiers)
							var w_out := maxi(1, roundi(lerpf(6.0, 1.0, frac)))
							var drift_x := roundi(sin(frac * PI + float(fi) * 1.3 + _clock * 12.0) * 1.6) + (lean if ti >= tiers - 2 else 0)
							var row_y := fbase.y - ti * 2
							var left_x := fbase.x - (w_out / 2) + drift_x
							_px(Vector2i(left_x, row_y), c_void, w_out, 2)
							if w_out >= 3:
								var w_in := w_out - 2
								_px(Vector2i(left_x + 1, row_y), _tone(c_red, fade) if ti > 0 else c_deep, w_in, 2)
							if fade > 0.42 and ti >= 1 and ti <= tiers - 2 and w_out >= 4:
								_px(Vector2i(left_x + 2, row_y), c_bright, maxi(1, w_out - 4), 1)
						# Detached glowing ember curling above each flame tip
						if fade > 0.25:
							var ember := fbase + Vector2i(lean * 2 + roundi(sway_x * 0.4), -tiers * 2 - 2 - (fi % 3))
							_px(ember, c_bright if fi % 2 == 0 else _tone(c_red, fade), 1 if fade < 0.6 else 2, 1)
					continue
				# Non-storm explosions & kills: sharp starburst + kinetic rays (NO flat rings!).
				if flash:
					_spark(q, Paint.PALE, 14 if e.type == "kill" else 10, Color.WHITE)
					for d_ray in [Vector2(1, 1), Vector2(1, -1)]:
						_line(q - d_ray * size * 0.42, q + d_ray * size * 0.42, Color.WHITE)
					continue
				var rays := 8 if e.type == "kill" else 10
				for j in rays:
					var ra := j * TAU / float(rays) + (0.28 if e.type == "kill" else 0.15)
					var rd := Vector2.from_angle(ra)
					var r0 := size * (0.18 + 0.42 * k)
					var r1 := size * (0.36 + 0.64 * k) * (0.85 + 0.25 * _noise(j * 17))
					_line(q + rd * r0, q + rd * r1, _tone(c, fade), 1 if fade > 0.45 else 2)
					if fade > 0.48 and j % 2 == 0:
						_spark(q + rd * r1, Paint.PALE, 2)
			if flash:
				return
		"ult":
			if e.get("kind") == "knight":
				var c_red := Color("ff384c")
				var c_gold := Color("ffcf78")
				for shift in _wrap(p, 96.0):
					var origin := p + shift
					if flash:
						_spark(origin, Color("ffd2c8"), 12, Color.WHITE)
					for j in 8:
						var ja := j * TAU / 8.0 + 0.2
						var jd := Vector2.from_angle(ja)
						var r0 := 14.0 + 26.0 * k
						var r1 := 32.0 + 64.0 * k
						_beam(origin + jd * r0, origin + jd * r1, 2 if fade > 0.5 else 1, _tone(c_red if j % 2 == 0 else c_gold, fade))
				return
			if e.get("kind") != "mizu":
				return
			var dir: Vector2 = e.get("dir", Vector2.RIGHT).normalized()
			if dir.is_zero_approx():
				dir = Vector2.RIGHT
			var side := dir.orthogonal()
			var c_hi := Color("75f5ff")
			var c_mid := Paint.HERO.mizu[3]
			for shift in _wrap(p, 72.0):
				var origin := p + shift
				if flash:
					_spark(origin + dir * 8.0, c_hi, 6, Color.WHITE)
				for i in (10 if motion else 4):
					var back := (8.0 + 48.0 * k) * (0.35 + 0.65 * _noise(i * 19 + int(p.x)))
					var lat := (_noise(i * 37 + int(p.y)) - 0.5) * 26.0
					var at := origin - dir * back + side * lat
					var cell := _cell(at)
					if fade > 0.55 and i % 3 == 0:
						_px(cell, Paint.PALE if i % 6 == 0 else c_hi, 2, 2)
					elif fade > 0.2:
						_px(cell, _tone(c_mid, fade))
			return
		"melee":
			if e.get("kind") == "knight":
				return # _warden_sweep follows the live attack, even in hitstop.
			var sweep := float(e.get("radius", 78.0))
			if e.get("kind") == "storm":
				# Martial-arts punch/kick/voadora storm impact: kinetic shock chevrons + electric bolts (NOT a blade arc!).
				var sdir: Vector2 = e.dir.normalized() if not e.dir.is_zero_approx() else Vector2.RIGHT
				var sside := sdir.orthogonal()
				var c_bolt := Color("63efff")
				var c_deep := Color("14366e")
				var mseed := floori(age * 24.0) + int(p.x)
				for shift in _wrap(p, sweep + 24.0):
					var origin := p + shift
					var thrust := origin + sdir * (sweep * (0.48 + 0.52 * k))
					if flash:
						_spark(thrust, c_bolt, 8, Color.WHITE)
					# Layered forward shock-cone chevrons (reads fist/kick punch impact!).
					for ci in 2:
						var front := origin + sdir * (sweep * (0.58 + 0.42 * k) - float(ci) * 18.0)
						var spread := (24.0 - float(ci) * 6.0) * (0.65 + 0.45 * fade)
						var wing_l := front - sdir * 22.0 + sside * spread
						var wing_r := front - sdir * 22.0 - sside * spread
						var col := Color.WHITE if ci == 0 and fade > 0.55 else _tone(c_bolt, fade)
						_beam(wing_l, front, 3 if ci == 0 and fade > 0.45 else 2, c_deep)
						_beam(wing_r, front, 3 if ci == 0 and fade > 0.45 else 2, c_deep)
						_line(wing_l, front, col)
						_line(wing_r, front, col)
					# 3 jagged lightning darts punching straight out from the strike!
					for b in [-1, 0, 1]:
						var b0 := origin + sdir * 16.0 + sside * (float(b) * 10.0)
						var b1 := thrust + sside * (float(b) * 16.0 * (0.5 + 0.5 * k))
						_bolt(b0, b1, mseed + b * 11, Color.WHITE if b == 0 and fade > 0.5 else _tone(c_bolt, fade), 4.0)
					# Flying spark motes along the punch/kick wake.
					for m in (8 if motion else 3):
						var mf := _noise(m * 19 + mseed)
						var ml := (_noise(m * 37 + int(p.y)) - 0.5) * 32.0
						var mp := origin + sdir * (sweep * (0.25 + 0.80 * mf * k)) + sside * ml
						_px(_cell(mp), Paint.PALE if m % 3 == 0 else _tone(c_bolt, fade), 2 if fade > 0.5 else 1, 2 if fade > 0.5 else 1)
				return
			if e.get("kind") == "itachi_opus":
				_opus_tanto_slash(e, t, flash)
				return
			if e.get("kind") == "itachi_neon":
				# Crimson shinobi tanto crescent slash + fluttering black crow feathers.
				var idir: Vector2 = e.dir.normalized() if not e.dir.is_zero_approx() else Vector2.RIGHT
				var ia: float = idir.angle()
				var ir := sweep * (0.72 + k * 0.28)
				var c_void := Color("0d0712")
				var c_red := Color("e63946")
				var c_edge := Color("ffd6da")
				for shift in _wrap(p, sweep + 18.0):
					var origin := p + shift
					_ring(origin, ir + 2.0 * U, 3 + roundi(3.0 * fade), c_void, ia + t * 0.45, 0.96 - t * 0.45)
					_ring(origin, ir, 2 + roundi(3.0 * fade), _tone(c_red, fade), ia + t * 0.45, 0.90 - t * 0.45)
					if fade > 0.45:
						_ring(origin, ir - 1.5 * U, 2, c_edge, ia + t * 0.45, 0.64 - t * 0.35)
					for fi in 4:
						var fa := ia + (float(fi) - 1.5) * 0.48 + t * 0.6
						var fp := _cell(origin + Vector2.from_angle(fa) * (ir + 6.0 + k * 14.0))
						_px(fp - Vector2i(1, 0), c_void, 4, 2)
						_px(fp, c_red if fi % 2 == 0 else Color("2f263c"), 2, 1)
				return
			var a: float = e.dir.angle()
			var mc := c
			var r := sweep * (.73 + k * .27)
			for shift in _wrap(p, sweep):
				_ring(p + shift, r, 2 + roundi(4.0 * fade), _tone(mc, fade), a + t * .5, .96 - t * .5)
				if fade > .5:
					_ring(p + shift, r + 2.0 * U, 2, Paint.PALE, a + t * .5, .7 - t * .5)
			return
		"echo":
			var dir: Vector2 = e.dir.normalized() if not e.dir.is_zero_approx() else Vector2.RIGHT
			var a: float = dir.angle()
			var c_echo := Color("75f5ff")
			var sweep := 64.0
			var r := sweep * (0.65 + k * 0.35)
			for shift in _wrap(p, sweep + 40.0):
				var o := p + shift
				if flash:
					_spark(o, c_echo, 6, Color.WHITE)
				_ring(o, r, 2 if fade > 0.45 else 1, _tone(c_echo, fade), a, 0.82 - t * 0.4)
				if fade > 0.45:
					_ring(o, r + 2.0 * U, 1, Paint.PALE, a, 0.55 - t * 0.3)
				var side := dir.orthogonal()
				for i in (8 if motion else 3):
					var spread := (_noise(i * 23 + int(p.x)) - 0.5) * 28.0
					var back := (12.0 + 46.0 * k) * (0.4 + 0.6 * _noise(i * 41))
					var q := _cell(o - dir * back + side * spread)
					_px(q, Paint.PALE if fade > 0.6 and i % 3 == 0 else _tone(c_echo, fade),
							2 if fade > 0.55 and i % 2 == 0 else 1, 2 if fade > 0.55 and i % 2 == 0 else 1)
			return
		"boost", "jump":
			size = 25.0 if e.type == "jump" else 48.0
			amount = 11
		"catch", "clash":
			size = 42.0
			if flash:
				_spark(p, Paint.PALE, 7, Color.WHITE)
			for j in 6:
				var ca := j * TAU / 6.0 + 0.4
				var cd := Vector2.from_angle(ca)
				_line(p + cd * (4.0 + 10.0 * k), p + cd * (14.0 + 24.0 * k), _tone(c, fade))
			c = Paint.PALE
		"chest_open", "chest_spawn":
			amount = 5 if e.get("physical", false) else 20
			size = 49.0
			if age < FLASH * 2.0:
				_spark(p, c, 8)
		"crack":
			c = SHARD
			size = 36.0
			amount = 18
			rise = -70.0
			if flash:
				_spark(p, Paint.PALE, 6, Color.WHITE)
		"impact":
			size = 26.0
			if e.get("kind") == "normal" and _hero_of(e.actor) == "itachi_opus":
				for shift in _wrap(p, 40.0):
					_opus_kunai_hit(p + shift, t, flash)
				return
			if e.actor >= 0 and e.actor < _state.get("fighters", []).size() and _state.fighters[e.actor].hero == "itachi_neon":
				c = Color("e63946")
			if flash:
				_spark(p, c.lerp(Paint.PALE, .5), 3)
		_: size = 26.0
	if not motion:
		amount = 4
	# Crisp pixel motes: 3×3 with lit core while fresh, 2×2 mid-life, 1×1 as they cool.
	for i in amount:
		var d := Vector2.from_angle(float(i) * 2.39996 + p.x) * size * (.45 + .55 * fposmod(7.1 * i, 1.0))
		if e.type in ["jump", "boost"]:
			d.y *= .29
		var q := p + d * k + Vector2(0, 25 * t * t - rise * t)
		var ink := _tone(Paint.PALE if i % 4 == 0 else c, fade)
		if fade > .45:
			var trail := _cell(q - d * .20 * fade)
			_px(trail, ink.lerp(OUTLINE, .4), 2 if fade > .65 else 1, 2 if fade > .65 else 1)
		var cell := _cell(q)
		if fade > .62 and i % 3 != 2:
			_px(cell - Vector2i(1, 1), ink, 3, 3)
			_px(cell, Paint.PALE)
		elif fade > .32 and i % 3 != 2:
			_px(cell, ink, 2, 2)
		else:
			_px(cell, ink)
