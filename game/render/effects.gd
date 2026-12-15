extends Node2D

## Effects on the 480×270 pixel grid of the arena (see pixel_screen.gd). Every
## shape is built from whole screen pixels: no antialiasing and no soft alpha.
## Fades step down a short tone ramp, shrink, thin out or blink instead.
const Paint := preload("res://ui/palette.gd")
const Maps := preload("res://sim/maps.gd")
const Rules := preload("res://sim/rules.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
## Arena units per screen pixel.
const U := PixelScreen.UNIT
const WARD := Color("7effbd")
const ARROW := {"normal": Color("ffe39a"), "bolt": Color("63efff"), "bomb": Color("ff7750"), "drill": Color("dc9aff")}
const MAX_FLASHES := 56
const LIFE := {
	"jump": .25, "boost": .34, "dash": .20, "kill": .58, "catch": .40, "clash": .31,
	"pickup": .25, "shoot": .17, "impact": .23, "chest_open": .54, "chest_spawn": .6,
	"melee": .19, "explosion": .41, "echo": .24, "thread": .32,
	"crack": .62, "mob_hit": .12, "mob_down": .27, "shield_break": .31,
}
## Shards of cracked ice as it gives way.
const SHARD := Color("bfefff")
## A flash holds its brightest shape for about two frames.
const FLASH := .034
const OUTLINE := Color("07181b")
const SIDES: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

## Arrow sprites: one version rasterized per direction, tip at the cell center.
const DIRS := 64
const COLUMNS := 8
const CELL := 32
const HALF_CELL := 16
const ARROW_LENGTH := 11
enum { SHAFT, FLETCH, HEAD, TIP }
## Shaft, fletching, head and tip colors per arrow family.
## Shaft, fletching, head, tip. Every arrow has a brown wooden shaft and only
## its fletching takes the shooter's hero color (see _arrow_colors). Heads stay
## steel grey; bolts keep a cyan head and bombs a red charge to read apart.
const ARROW_COLORS := {
	"normal": [Color("8a5a32"), Color("d8d2c4"), Color("9aa1a6"), Color("d4d9dc")],
	"bolt": [Color("8a5a32"), Color("d8d2c4"), Color("63efff"), Color("eaffff")],
	"bomb": [Color("8a5a32"), Color("d8d2c4"), Color("c8302a"), Color("ffd783")],
	"drill": [Color("8a5a32"), Color("d8d2c4"), Color("a765da"), Color("f4daff")],
}
const STEEL := Color("eef3ea")

## Dither densities out of 16 (ordered 4×4 Bayer pattern).
enum { SPARSE, QUARTER, HALF }
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

## Closed chest, one character per world pixel. Every kind looks alike until
## it is opened. R.CHEST_REACH was scaled to this 13×11 sprite.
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
## Aim marker while a shot is held: one solid arrow in the player's colour, snapped to
## the eight directions. Right and up-right; the rest are quarter turns of these.
const AIM_RIGHT := [
	"....#...",
	"....##..",
	"#######.",
	"########",
	"#######.",
	"....##..",
	"....#...",
]
const AIM_DIAGONAL := [
	"..######",
	"...#####",
	"....####",
	"...#####",
	"..###.##",
	".###...#",
	"###.....",
	"##......",
]
## Marker centre in screen pixels from the archer's centre, along each axis, clear of
## the bow: sideways, straight up or down (the body is taller), and diagonal.
const AIM_SIDE := 16.0
const AIM_UPRIGHT := 19.0
const AIM_DIAGONAL_REACH := Vector2(14.0, 14.0)
## One tile per direction and player colour, including the one-pixel rim.
const AIM_RADIUS := 5
const AIM_TILE := 2 * AIM_RADIUS + 1
const CHEST_INK := {
	"k": Color("1c0d08"), "L": Color("f8a04a"), "O": Color("dd7128"), "D": Color("a94a19"),
	"m": Color("8b3a1f"), "b": Color("5c2414"), "y": Color("ffd75c"), "g": Color("e3a72d"),
	"h": Color("9b6a17"),
}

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
				_shake = 2.4
			elif e.type in ["explosion", "clash", "catch"]:
				_shake = maxf(_shake, 1.4)


func present(state: Dictionary, clock: float, dt: float) -> Vector2:
	_state = state
	_clock = clock
	for i in range(_rings.size() - 1, -1, -1):
		var effect := _rings[i]
		effect.age += dt
		if effect.age >= effect.life:
			_rings.remove_at(i)
	_shake = maxf(0, _shake - dt * 10.0)
	queue_redraw()
	if not motion or _shake < .5:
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
	for f in _state.fighters:
		if not f.alive:
			continue
		if f.action == "ult":
			_telegraph(f)
		if f.get("shield", false):
			_ward(f.pos)
		if f.get("charging", false) or f.action == "aim":
			_aim_marker(f)
		if f.invuln > 0.0 and f.action != "dash" and _state.phase == "playing":
			# Spawn shield: rotating dashes that blink out in the last quarter second.
			if f.invuln > .25 or floori(_clock * 16.0) % 2 == 0:
				for shift in _wrap(f.pos, 48.0):
					_ring(f.pos + shift, 41.0, 1, Paint.SLOT[f.id], 0.0, PI, 6, _clock * 3.0)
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


## Four-point star; `arm` in pixels.
func _spark(p: Vector2, c: Color, arm: int, core := Paint.PALE) -> void:
	var o := _cell(p)
	_px(o - Vector2i(arm, 0), c, 2 * arm + 1)
	_px(o - Vector2i(0, arm), c, 1, 2 * arm + 1)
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
	var segments := maxi(2, ceili(a.distance_to(b) / (6.0 * U)))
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
	var dim := c.lerp(OUTLINE, .55)
	for i in 56:
		var t := float(i) + _clock * .73
		var p := Vector2(fposmod(i * 61.39 + 18 * sin(t) + 29, 1600),
			fposmod(i * 374.9 + cos(t * .71) * 11 - _clock * (4 + i % 11), 900))
		var strength := .32 + sin(t + i) * .3
		if strength < .12:
			continue
		var q := _cell(p)
		if strength > .54:
			_px(q - Vector2i(1, 0), dim, 3)
			_px(q - Vector2i(0, 1), dim, 1, 3)
		_px(q, c if strength > .3 else dim)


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
		_sprite(LOOT[kind], colors, origin - Vector2i(4, 4))
		if glint:
			_spark(_center(origin + Vector2i(5, -5)), c, 1)


## A pair of faceted guards, leaving the fighter and the aim lane clear.
## Unlike the circular spawn protection, this stays until the shield breaks.
func _ward(p: Vector2) -> void:
	var light := motion and fposmod(_clock, 1.4) < .25
	for shift in _wrap(p, 48.0):
		var o := _cell(p + shift)
		for side: int in [-1, 1]:
			var edge := o + Vector2i(side * 10, 0)
			_px(edge - Vector2i(1, 4), OUTLINE, 3, 8)
			_px(edge - Vector2i(0, 4), WARD, 1, 8)
			for i in 3:
				_px(edge + Vector2i(-side * (i + 1), 4 + i), WARD)
				_px(edge - Vector2i(side * (i + 1), 5 + i), WARD)
			_spark(_center(edge), WARD, 2 if light else 1, Color.WHITE)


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
	var offset := dir * reach * U
	var positions: Array[Vector2i] = []
	for shift in _wrap(f.pos, 80.0):
		positions.append(_cell(f.pos + shift + offset))
	return positions


## Bake once. Corners wrap with the same tile as the centre of the arena.
static func aim_atlas() -> Image:
	var colors := Paint.SLOT + [Paint.GOLD]
	var image := Image.create(8 * AIM_TILE, colors.size() * AIM_TILE, false, Image.FORMAT_RGBA8)
	for step in 8:
		var rows: Array = AIM_RIGHT if step % 2 == 0 else AIM_DIAGONAL
		var cells: Array[Vector2i] = []
		for y in rows.size():
			for x in rows[y].length():
				if rows[y][x] != "#":
					continue
				var q := Vector2i(x - rows[y].length() / 2, y - rows.size() / 2)
				for _turn in step / 2:
					q = Vector2i(q.y, -q.x)
				cells.append(q)
		for player in colors.size():
			var center := Vector2i(step, player) * AIM_TILE + Vector2i.ONE * AIM_RADIUS
			for q in cells:
				for side in SIDES:
					image.set_pixelv(center + q + side, OUTLINE)
			for q in cells:
				image.set_pixelv(center + q, colors[player])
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

func _arrow(a: Dictionary) -> void:
	var sheet := _sheet(arrow_key(a))
	var index := posmod(roundi(a.angle / TAU * DIRS), DIRS)
	var source := Rect2(Vector2(index % COLUMNS, index / COLUMNS) * CELL, Vector2(CELL, CELL))
	for shift in _wrap(a.pos, 82.0):
		var p: Vector2 = a.pos + shift
		var tip := _cell(p)
		if a.stuck and a.kind != "normal" and ARROW.has(a.kind):
			# Special arrows on the ground glint now and then.
			var phase := fposmod(_clock * .9 + a.id * .37, 1.0)
			if phase < .12:
				_spark(_center(tip) - Vector2.from_angle(a.angle) * 6.0 * U, ARROW[a.kind], 1)
		elif motion and not a.stuck and a.kind == "drill":
			var axis := Vector2.from_angle(a.angle)
			var turn := floori(_clock * 18.0) % 2
			for side: int in [-1, 1]:
				var helix := axis.orthogonal() * side * 2.0 - axis * (6 + turn * side)
				_px(tip + Vector2i(helix.round()), ARROW.drill)
		draw_texture_rect_region(sheet, Rect2(Vector2(tip - Vector2i(HALF_CELL, HALF_CELL)) * U,
				Vector2(CELL, CELL) * U), source)


## Sheet key of an arrow: its kind, then the hero of whoever fired it last, as
## "normal:mizu". Firing creates a new arrow owned by the shooter, so a stolen
## arrow takes the new hero's color when thrown again, and keeps it once stuck.
func arrow_key(a: Dictionary) -> String:
	var owner: int = a.get("owner", -1)
	var kind: String = a.kind if ARROW_COLORS.has(a.kind) else "normal"
	if owner < 0 or owner >= _state.get("fighters", []).size():
		return kind
	return "%s:%s" % [kind, _state.fighters[owner].hero]


## Only the fletching wears the hero color. Shaft and head keep the colors of
## the kind, so bolts and bombs still read apart. A hero without a palette
## color, or an arrow with no owner, keeps the kind's own fletching.
func _arrow_colors(key: String) -> Array:
	var parts := key.split(":")
	var colors: Array = ARROW_COLORS.get(parts[0], ARROW_COLORS.normal).duplicate()
	if parts.size() > 1 and Paint.HERO.has(parts[1]):
		colors[FLETCH] = Paint.HERO[parts[1]][3]
	return colors


## All directions of one arrow family in a single texture, built on first use.
func _sheet(key: String) -> ImageTexture:
	if _sheets.has(key):
		return _sheets[key]
	var colors := _arrow_colors(key)
	var kind := key.get_slice(":", 0)
	var image := Image.create(CELL * COLUMNS, CELL * DIRS / COLUMNS, false, Image.FORMAT_RGBA8)
	for i in DIRS:
		var origin := Vector2i(i % COLUMNS, i / COLUMNS) * CELL + Vector2i(HALF_CELL, HALF_CELL)
		var shape := _arrow_shape(TAU * i / DIRS, kind == "bomb", kind == "drill")
		for q: Vector2i in shape:
			for side in SIDES:
				if not shape.has(q + side):
					image.set_pixelv(origin + q + side, OUTLINE)
		for q: Vector2i in shape:
			image.set_pixelv(origin + q, colors[shape[q]])
	var texture := ImageTexture.create_from_image(image)
	_sheets[key] = texture
	return texture


## Pixel lines for the shaft and the swept fletching, a filled head, tip at (0, 0).
static func _arrow_shape(angle: float, bomb: bool, drill := false) -> Dictionary:
	var d := Vector2.from_angle(angle)
	var n := d.orthogonal()
	var at := func(along: float, side: float) -> Vector2i:
		return Vector2i((d * along + n * side).round())
	var cells := {}
	for q in _line_cells(at.call(-ARROW_LENGTH, 0.0), Vector2i.ZERO):
		cells[q] = SHAFT
	for side: float in [-1.0, 1.0]:
		for q in _line_cells(at.call(-ARROW_LENGTH - 1.0, side * 2.0), at.call(-ARROW_LENGTH + 2.0, 0.0)):
			cells[q] = FLETCH
	if drill:
		# Two bright diagonal flutes on a long tapered bit.
		for i in range(1, 6):
			var width := 1 if i < 4 else 2
			for q in _line_cells(at.call(-i, -width), at.call(-i, width)):
				cells[q] = HEAD
		for i in [2, 4]:
			for q in _line_cells(at.call(-i, -1), at.call(-i - 1, 1)):
				cells[q] = TIP
	elif bomb:
		# A round charge behind a short spike replaces the head.
		var core: Vector2i = at.call(-2.0, 0.0)
		for y in range(-1, 2):
			for x in range(-1, 2):
				cells[core + Vector2i(x, y)] = HEAD
		cells[core + Vector2i(-1, -1)] = TIP
	else:
		# Triangle head: every pixel center between the tip and two barbs at ±45°.
		var barb := 2.4 / sqrt(2.0)
		var left: Vector2i = at.call(-barb, barb)
		var right: Vector2i = at.call(-barb, -barb)
		for y in range(-3, 4):
			for x in range(-3, 4):
				if _in_triangle(Vector2i(x, y), Vector2i.ZERO, left, right):
					cells[Vector2i(x, y)] = HEAD
	cells[Vector2i.ZERO] = TIP if not bomb else HEAD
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

func _telegraph(f: Dictionary) -> void:
	var stats: Dictionary = Rules.HEROES[f.hero]
	var fraction: float = float(f.anim) * Rules.HZ / stats.impact
	if fraction >= 1 or f.hero == "mizu":
		return
	var center: Vector2 = f.ult_point if f.hero == "akane" else f.pos
	var c: Color = Paint.HERO[f.hero][3]
	var light := c.lerp(Paint.PALE, .45)
	if f.hero == "tsuki":
		_thread(f.pos, f.ult_point, stats.radius, fraction, false)
		return
	var span := acos(.84) if f.hero == "kaze" else PI
	var angle: float = f.aim.angle()
	for offset in _wrap(center, stats.radius):
		var p: Vector2 = center + offset
		if f.hero == "kaze":
			for sign_y: int in [-1, 1]:
				_line(p, p + Vector2.from_angle(angle + sign_y * span) * stats.radius, c, 2)
		else:
			_disc(p, stats.radius, c.lerp(OUTLINE, .45), SPARSE)
			# The mark at the center grows and blinks faster toward the impact.
			if fraction < .7 or floori(_clock * 15.0) % 2 == 0:
				var size := 1 + floori(fraction * 4.0)
				var o := _cell(p)
				for s in size + 1:
					for corner: Vector2i in [Vector2i(s, size - s), Vector2i(-s, s - size)]:
						_px(o + corner, light)
						_px(o + Vector2i(corner.x, -corner.y), light)
			if f.hero == "storm":
				for j in 3:
					var seed := floori(_clock * 15.0) * 7 + j
					var at: Vector2 = Vector2.from_angle(_noise(seed) * TAU) * stats.radius
					_bolt(p + at * .82, p + at * 1.06, seed, light, 1.5)
		_ring(p, stats.radius, 1, c, angle, span)
		_ring(p, stats.radius * (1 - fraction), 1, light, angle, span)


# Use the exact clipped segment from the simulation, including across the
# seam. Draw at most four copies, only for the short lifetime of the skill.
func _thread(origin: Vector2, end: Vector2, radius: float, t: float, released: bool, age := 1.0) -> void:
	var path := Maps.delta(origin, end)
	var length := path.length()
	if length < 1.0:
		return
	var violet: Color = Paint.HERO.tsuki[3]
	var gold := Paint.GOLD
	var pale := Color("fff8d7")
	var fade := 1.0 - t
	var dir := path / length
	var n := dir.orthogonal()
	var facing := path.angle()
	for shift: Vector2 in _wrap(origin, length + radius):
		var a := origin + shift
		var b := a + path
		if not released:
			var band := n * radius
			_dither_polygon(PackedVector2Array([a + band, b + band, b - band, a - band]), violet.lerp(OUTLINE, .3), SPARSE)
			for side: float in [-1.0, 1.0]:
				var edge := band * side
				_line(a + edge, b + edge, violet)
				var lane := edge * (fade if motion else .35)
				_line(a + lane, b + lane, gold if t > .5 else gold.lerp(OUTLINE, .3), 2)
			_ring(b, radius, 1, gold, facing + PI, PI * .45)
			_ring(b, radius - 2.0 * U, 1, pale, facing + PI, PI * .37)
			if t > .6 and floori(_clock * 12.0) % 2 == 0:
				_spark(b, violet, 2, pale)
			continue
		if age < FLASH:
			_beam(a, b, 5, pale)
			continue
		_beam(a, b, 1 + 2 * roundi(2.0 * fade), _tone(violet, fade))
		if fade > .3:
			_beam(a, b, 1 + 2 * roundi(fade), gold)
		if fade > .15:
			_line(a, b, pale)
		if motion:
			for side: float in [-1.0, 1.0]:
				var last := a
				for j in range(1, 25):
					var x := j / 24.0
					var y := radius * fade * sin(x * PI) * sin((x + t) * 2.0 * TAU)
					var next := a + dir * length * x + n * side * y
					_line(last, next, _tone(violet, fade))
					last = next
			var p := a + path * fade * fade
			_ring(p, radius * (.5 + .5 * fade), 1, _tone(pale, fade), facing, .39 * PI)


func _effect(e: Dictionary, t: float, age: float) -> void:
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
		"mob_hit", "mob_down":
			var down: bool = e.type == "mob_down"
			if flash:
				_spark(p, c, 4 if down else 2, Color.WHITE)
			if not down:
				# A short crossed cut, without a label or full-screen shake.
				var cut := Vector2(1, -1) * (1.0 + 2.0 * k) * U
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
						_ring(center, (k + .14) * size, 2 if flash else 1, _tone(enamel, fade),
								0, PI, 6 if boss else 3, t + e.actor)
					for i in (12 if boss else 4):
						var ray := Vector2.from_angle(i * TAU / (12 if boss else 4) + .65)
						var at := center + ray * size * k
						var tip := at + ray.rotated(t * 4) * (8 if boss else 4) * U * fade
						_line(at, tip, _tone(enamel, fade))
						_px(_cell(at), _tone(Paint.PALE, fade))
			c = enamel.lerp(c, .32)
		"shield_break":
			c = WARD
			size = 52.0
			amount = 9
			if fade > .3:
				_ring(p, 31.0 + k * 18.0, 1, Paint.PALE if flash else WARD, 0, PI, 8, t * .5)
		"thread":
			_thread(p, e.point, e.radius, t, true, age)
			return
		"explosion", "kill":
			var kind: String = e.get("kind", "")
			var span := acos(.84) if kind == "kaze" else PI
			var angle: float = e.get("dir", Vector2.RIGHT).angle()
			size = float(e.get("radius", 77.0))
			amount = 22
			for shift in _wrap(p, size):
				var q := p + shift
				if flash:
					if span < PI:
						_ring(q, size * .5, 3, Paint.PALE, angle, span)
					else:
						_disc(q, size * (.45 if e.type == "explosion" else .2), Paint.PALE)
						_spark(q, Paint.PALE, 6 if e.type == "kill" else 3, Color.WHITE)
					continue
				_ring(q, maxf(U, size * (.27 + .73 * k)), 1 + roundi(2.0 * fade), _tone(c, fade), angle, span)
				if fade > .35:
					_ring(q, maxf(U, size * (.22 + .58 * k)), 1, c.lerp(Paint.PALE, .6), angle, span)
				if kind == "storm" and fade > .3:
					for j in 5:
						var seed := floori(age * 15.0) * 5 + j
						var ray := Vector2.from_angle(j * TAU / 5.0 + _noise(seed) * .9)
						_bolt(q + ray * size * .15, q + ray * size * k, seed, c.lerp(Paint.PALE, .5), 2.0)
				elif span < PI:
					for i in 8:
						var ray := Vector2.from_angle(angle + (i / 3.5 - 1.0) * span)
						_line(q + ray * size * k * .42, q + ray * size * k, _tone(c, fade), 2)
			if span < PI or flash:
				return
			if kind == "akane":
				rise = 60.0
		"melee", "echo":
			var a: float = e.dir.angle()
			var sweep := float(e.get("radius", 78.0))
			var r := sweep * (.73 + k * .27)
			for shift in _wrap(p, sweep):
				_ring(p + shift, r, 1 + roundi(2.0 * fade), _tone(c, fade), a + t * .5, .96 - t * .5)
				if fade > .5:
					_ring(p + shift, r + U, 1, Paint.PALE, a + t * .5, .7 - t * .5)
			return
		"dash", "boost", "jump":
			size = 25.0 if e.type == "jump" else 48.0
			amount = 9
		"catch", "clash":
			size = 42.0
			if flash:
				_spark(p, Paint.PALE, 3, Color.WHITE)
			_ring(p, 3.0 + 31.0 * k, 1, _tone(c, fade))
			c = Paint.PALE
		"chest_open", "chest_spawn":
			amount = 5 if e.get("physical", false) else 17
			size = 49.0
			if age < FLASH * 2.0:
				_spark(p, c, 4)
		"crack":
			c = SHARD
			size = 36.0
			amount = 14
			rise = -70.0
			if flash:
				_spark(p, Paint.PALE, 3, Color.WHITE)
		"impact":
			size = 26.0
			if flash:
				_spark(p, c.lerp(Paint.PALE, .5), 1)
		_: size = 26.0
	if not motion:
		amount = 3
	# Square motes: two pixels wide while fresh, one pixel as they cool.
	for i in amount:
		var d := Vector2.from_angle(float(i) * 2.39996 + p.x) * size * (.45 + .55 * fposmod(7.1 * i, 1.0))
		if e.type in ["jump", "boost"]:
			d.y *= .29
		var q := p + d * k + Vector2(0, 25 * t * t - rise * t)
		var ink := _tone(Paint.PALE if i % 4 == 0 else c, fade)
		if fade > .5:
			_px(_cell(q - d * .22 * fade), ink.lerp(OUTLINE, .35))
		if fade > .55 and i % 3 != 2:
			_px(_cell(q), ink, 2, 2)
		else:
			_px(_cell(q), ink)
