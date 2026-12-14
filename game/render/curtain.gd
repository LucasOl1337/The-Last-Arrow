extends Node2D

## The closing curtain on the 480×270 pixel grid of the arena (see pixel_screen.gd).
## Its reach comes from Rules.curtain, the call the simulation uses, so a guest
## draws it from the clock it already receives. Whole pixels, a short violet
## ramp and ordered dither; the bright rim sits on the lethal line within a pixel.
## Tentacles writhe inside the wall and thorns poke at most two pixels past it.
const Rules := preload("res://sim/rules.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
## Arena units per screen pixel.
const U := PixelScreen.UNIT
const W := PixelScreen.WORLD.x
const H := PixelScreen.WORLD.y
## Extra pixels past the screen edge, so camera shake never shows a gap.
const MARGIN := 4
## Animation frames per second. The drawing is cached between frames.
const RATE := 10.0
const TENTACLES := 6
const MOTES := 16
## Dark to bright. Opaque tones only.
const DEEP := Color("0b0314")
const BODY := Color("1c0832")
const VEIN := Color("3d1268")
const TENT := Color("5b1c92")
const TENT_HI := Color("8a36c8")
const MID := Color("a23ade")
const RIM := Color("ec74ff")
const SPARK := Color("ffd2ff")
## Dither densities out of 16 (ordered 4×4 Bayer pattern).
enum { SPARSE, QUARTER, HALF }
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

signal closing

var motion := true
## Reach from each side in arena units, as last drawn.
var reach := 0.0
var _frame := 0
var _edge := -1
var _drawn_frame := -1
var _dither: Array[ImageTexture] = []


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	for level in [2, 4, 8]:
		var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		for i in 16:
			image.set_pixel(i & 3, i >> 2, Color.WHITE if BAYER[i] < level else Color.TRANSPARENT)
		_dither.append(ImageTexture.create_from_image(image))


func reset() -> void:
	reach = 0.0
	_edge = -1
	queue_redraw()


func present(state: Dictionary, clock: float) -> void:
	var phase: String = state.get("phase", "")
	if phase == "playing":
		var live := Rules.curtain(state.get("mode", ""), phase, state.get("remaining", 0.0))
		if live > 0.0 and reach <= 0.0:
			closing.emit()
		reach = live
	elif phase == "countdown" or phase == "":
		reach = 0.0
	# Between rounds the curtain holds where the round ended.
	_frame = floori(clock * RATE) if motion else 0
	var edge := roundi(reach / U) if reach > 0.0 else -1
	if edge != _edge or _frame != _drawn_frame:
		_edge = edge
		_drawn_frame = _frame
		queue_redraw()


func _draw() -> void:
	if _edge < 0:
		return
	_side(-1, _frame)
	_side(1, _frame + 37)


## Columns are counted from the near screen edge, so both sides share one shape.
func _cols(side: int, x0: int, x1: int, y: int, c: Color, h := 1) -> void:
	if x1 <= x0:
		return
	var left := x0 if side < 0 else W - x1
	draw_rect(Rect2(Vector2(left, y) * U, Vector2(x1 - x0, h) * U), c)


func _dots(side: int, x0: int, x1: int, y0: int, y1: int, c: Color, density: int) -> void:
	if x1 <= x0 or y1 <= y0:
		return
	var left := x0 if side < 0 else W - x1
	# The pattern repeats on the screen grid, so it stays put as the wall moves.
	draw_texture_rect_region(_dither[density], Rect2(Vector2(left, y0) * U, Vector2(x1 - x0, y1 - y0) * U),
			Rect2(Vector2(left, y0), Vector2(x1 - x0, y1 - y0)), c)


## Rim column for a row: one pixel either side of the lethal line, rolling slowly.
static func _rim(e: int, y: int, t: int) -> int:
	var wave := sin(y * 0.19 + t * 0.55) * 0.9 + sin(y * 0.061 - t * 0.23) * 0.7
	return e - 1 + clampi(roundi(wave), -1, 1)


func _side(side: int, t: int) -> void:
	var e := _edge
	var top := -MARGIN
	var bottom := H + MARGIN
	# Dense interior: deepest at the screen edge, grainier towards the rim.
	_cols(side, -MARGIN, e - 14, top, DEEP, bottom - top)
	_dots(side, -MARGIN, e - 14, top, bottom, BODY, SPARSE)
	_cols(side, maxi(-MARGIN, e - 14), e - 2, top, BODY, bottom - top)
	_dots(side, maxi(-MARGIN, e - 14), e - 10, top, bottom, DEEP, HALF)
	_veins(side, e, t)
	_tentacles(side, e, t)
	for y in range(top, bottom):
		var r := _rim(e, y, t)
		_cols(side, maxi(-MARGIN, e - 2), r - 1, y, BODY)
		if (y + t) % 2 == 0:
			_cols(side, r - 3, r - 2, y, VEIN)
		_cols(side, r - 2, r - 1, y, TENT)
		_cols(side, r - 1, r, y, MID)
		_cols(side, r, r + 1, y, RIM)
	_thorns(side, e, t)
	_motes(side, e, t)


## Faint vertical veins deep inside the wall, drifting down.
func _veins(side: int, e: int, t: int) -> void:
	for i in 3:
		var depth := 6 + i * 7
		if e - depth < -MARGIN:
			continue
		var y := -MARGIN
		while y < H + MARGIN:
			var x := e - depth + roundi(sin(y * 0.09 + i * 2.3 + t * 0.12 * (1 + i)) * 2.0)
			var run := 3 + (y * 7 + i * 13) % 5
			if (y / 9 + i) % 3 != 0:
				_cols(side, x, x + 1, y, VEIN, run)
			y += run


## Each tentacle curls up from inside the wall to the rim and sinks back.
## Fully extended, its tip breaks through the rim by one pixel.
func _tentacles(side: int, e: int, t: int) -> void:
	for i in TENTACLES:
		var seed := i * 7 + (11 if side > 0 else 0)
		var base_y := roundi((i + 0.5) * H / TENTACLES + sin(seed * 1.7) * 12.0)
		var cycle := sin(t * 0.21 + seed * 2.1)
		var length := 10 + roundi(6.0 + 6.0 * cycle)
		var tip := mini(e + (1 if cycle > 0.8 else 0), e - 22 + length + 10)
		var start := tip - length - 10
		var slope := 0.5 if seed % 2 == 0 else -0.5
		for x in range(maxi(start, -MARGIN), tip + 1):
			var along := float(x - start) / maxf(1.0, tip - start)
			var y := base_y + roundi(sin(along * 4.2 + t * 0.4 + seed) * 3.0 + (x - start) * slope * 0.35)
			var thick := maxi(1, roundi(lerpf(4.0, 1.0, along)))
			var lead := y - thick / 2
			_cols(side, x, x + 1, lead, TENT, thick)
			_cols(side, x, x + 1, lead, TENT_HI)
			if x == tip:
				_cols(side, x, x + 1, lead, RIM if x < e else SPARK, thick)


## Short thorns on the rim that push out and pull back in turn.
func _thorns(side: int, e: int, t: int) -> void:
	var y := -MARGIN + (5 if side > 0 else 0)
	var j := 0
	while y < H + MARGIN:
		var out := (t / 2 + j * 3) % 7
		if out < 4:
			var r := _rim(e, y, t)
			var length := mini(1 if out == 0 or out == 3 else 2, e + 1 - r)
			if length > 0:
				_cols(side, r + 1, r + 1 + length, y, RIM)
				_cols(side, r + length, r + 1 + length, y, SPARK)
				_cols(side, r + 1, r + 2, y - 1, MID)
				_cols(side, r + 1, r + 2, y + 1, MID)
		j += 1
		y += 8 + (j * 5) % 7


## Loose motes in front of the wall, drawn up and into it as they age.
func _motes(side: int, e: int, t: int) -> void:
	var span := RATE * 1.8
	for j in MOTES:
		var seed := j * 17 + (5 if side > 0 else 0)
		var age := fposmod(t / span + (seed % 23) / 23.0, 1.0)
		var x := e + 1 + roundi((1.0 - age) * (4 + seed % 11))
		var y := posmod(roundi((seed * 37) % H - age * 26.0), H)
		if age > 0.8 and t % 2 == 0:
			continue
		var c := SPARK if age < 0.3 else (RIM if age < 0.65 else MID)
		_cols(side, x, x + 1, y, c)
