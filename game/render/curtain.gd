extends Node2D

## The closing curtain on the 960×540 pixel grid of the arena (see pixel_screen.gd).
## Its reach comes from Rules.curtain, the call the simulation uses, so a guest
## draws it from the clock it already receives. Whole pixels, a short violet
## ramp and ordered dither, no soft alpha. The bright rim sits on the lethal line
## within two pixels; tentacles and thorns poke at most four pixels past it.
const Rules := preload("res://sim/rules.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
## Arena units per screen pixel.
const U := PixelScreen.UNIT
const W := PixelScreen.WORLD.x
const H := PixelScreen.WORLD.y
## Extra pixels past the screen edge, so camera shake never shows a gap.
const MARGIN := 8
## Animation frames per second. The drawing is cached between frames.
const RATE := 10.0
const TENTACLES := 11
const MOTES := 36
## Dark to bright. Opaque tones only.
const DEEP := Color("0b0314")
const BODY := Color("1c0832")
const BODY_HI := Color("2c0d4c")
const TENT := Color("5b1c92")
const TENT_HI := Color("8a36c8")
const MID := Color("a23ade")
const RIM := Color("ec74ff")
const SPARK := Color("ffd2ff")
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
## Side of the tileable cloud texture that fills the deep wall, in pixels.
const CLOUD := 128

signal closing

var motion := true
## Reach from each side in arena units, as last presented.
var reach := 0.0
var _frame := 0
var _edge := -1
var _drawn_frame := -1
var _cloud: ImageTexture
var _dither := {}


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_cloud = _make_cloud()
	for level in [1, 8]:
		var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		for i in 16:
			image.set_pixel(i & 3, i >> 2, Color.WHITE if BAYER[i] < level else Color.TRANSPARENT)
		_dither[level] = ImageTexture.create_from_image(image)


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


## Three-tone clouds, ordered-dithered, that wrap on both axes.
static func _make_cloud() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9137
	var octaves: Array[PackedFloat32Array] = []
	for cells in [8, 16]:
		var values := PackedFloat32Array()
		for i in cells * cells:
			values.append(rng.randf())
		octaves.append(values)
	var image := Image.create(CLOUD, CLOUD, false, Image.FORMAT_RGBA8)
	for y in CLOUD:
		for x in CLOUD:
			var v := 0.0
			for k in octaves.size():
				var cells := 8 << k
				var fx := float(x) * cells / CLOUD
				var fy := float(y) * cells / CLOUD
				var x0 := floori(fx)
				var y0 := floori(fy)
				var tx := smoothstep(0.0, 1.0, fx - x0)
				var ty := smoothstep(0.0, 1.0, fy - y0)
				var row0 := (y0 % cells) * cells
				var row1 := ((y0 + 1) % cells) * cells
				var top := lerpf(octaves[k][row0 + x0 % cells], octaves[k][row0 + (x0 + 1) % cells], tx)
				var low := lerpf(octaves[k][row1 + x0 % cells], octaves[k][row1 + (x0 + 1) % cells], tx)
				v += lerpf(top, low, ty) * [0.62, 0.38][k]
			v += (BAYER[(y % 4) * 4 + x % 4] / 16.0 - 0.47) * 0.16
			image.set_pixel(x, y, Color.TRANSPARENT if v < 0.5 else BODY)
	return ImageTexture.create_from_image(image)


func _draw() -> void:
	if _edge < 0:
		return
	_side(-1, _frame)
	_side(1, _frame + 37)


## Columns are counted from the near screen edge, so both sides share one shape.
func _cols(side: int, x0: int, x1: int, y: int, c: Color, h := 1) -> void:
	x0 = maxi(x0, -MARGIN)
	if x1 <= x0:
		return
	var left := x0 if side < 0 else W - x1
	draw_rect(Rect2(Vector2(left, y) * U, Vector2(x1 - x0, h) * U), c)


## Ordered dither of `level` pixels out of 16, fixed to the screen grid.
func _dots(side: int, x0: int, x1: int, y0: int, y1: int, c: Color, level: int) -> void:
	x0 = maxi(x0, -MARGIN)
	if x1 <= x0 or y1 <= y0:
		return
	var left := x0 if side < 0 else W - x1
	draw_texture_rect_region(_dither[level], Rect2(Vector2(left, y0) * U, Vector2(x1 - x0, y1 - y0) * U),
			Rect2(Vector2(left, y0), Vector2(x1 - x0, y1 - y0)), c)


## Rim column of a row: up to two pixels either side of the lethal line, rolling slowly.
static func _rim(e: int, y: int, t: int) -> int:
	var wave := sin(y * 0.095 + t * 0.55) * 1.7 + sin(y * 0.031 - t * 0.23) * 1.3
	return e - 2 + clampi(roundi(wave), -2, 2)


func _side(side: int, t: int) -> void:
	var e := _edge
	var top := -MARGIN
	var bottom := H + MARGIN
	# Deep wall: dark at the screen edge, slow clouds rising nearer the rim.
	var inner := e - 12
	if inner > -MARGIN:
		_cols(side, -MARGIN, inner, top, DEEP, bottom - top)
		var left := -MARGIN if side < 0 else W - inner
		var shift := Vector2(left + (0 if side < 0 else 47), top + floori(t * 1.0))
		draw_texture_rect_region(_cloud, Rect2(Vector2(left, top) * U, Vector2(inner + MARGIN, bottom - top) * U),
				Rect2(shift, Vector2(inner + MARGIN, bottom - top)))
		_dots(side, -MARGIN, e - 92, top, bottom, DEEP, 8)
		_cols(side, -MARGIN, e - 172, top, DEEP, bottom - top)
		_dots(side, -MARGIN, e - 172, top, bottom, BODY, 1)
	_tentacles(side, e, t, 6, 50, 140.0, 80.0, [DEEP, BODY, BODY_HI, TENT], e - 60)
	# Lighter flesh behind the rim, its inner edge rolling on its own.
	var rims := PackedInt32Array()
	for y in range(top, bottom):
		rims.append(_rim(e, y, t))
		var flesh := e - 14 + roundi(sin(y * 0.065 - t * 0.31) * 3.2 + sin(y * 0.024 + t * 0.12) * 2.4)
		_cols(side, flesh - ((y + t) & 1), e - 4, y, BODY_HI)
	var pushes := _tentacles(side, e, t, TENTACLES, 0, 4.0, 68.0, [DEEP, BODY_HI, TENT, TENT_HI], e - 6)
	# The rim: layered lit edge right on the lethal line, never broken by what is behind.
	for y in range(top, bottom):
		var r := rims[y - top]
		_cols(side, mini(r - 5, e - 6), r - 2, y, TENT)
		_cols(side, r - 2, r, y, MID)
		_cols(side, r, r + 2, y, SPARK if posmod(y * 13 + t * 7, 37) == 0 else RIM)
	_thorns(side, e, t)
	# A tentacle at full stretch bulges the rim out by up to four pixels.
	for y: int in pushes:
		for dy in range(-4, 5):
			var r := _rim(e, y + dy, t)
			var out := mini(4 - absi(dy), e + 2 - r)
			if out > 0:
				_cols(side, r + 2, r + 2 + out, y + dy, RIM)
				_cols(side, r + 1 + out, r + 2 + out, y + dy, SPARK)
	_motes(side, e, t)


## Tentacles writhe behind the rim, rising from deep in the wall towards it
## and sinking back. `depth` is how far inside the rim they stop at full
## stretch; `tones` are outline, base, flesh and ridge. Returns the rows where
## one presses against the rim.
func _tentacles(side: int, e: int, t: int, count: int, salt: int, depth: float, length: float,
		tones: Array[Color], clip: int) -> Array[int]:
	var pushes: Array[int] = []
	for i in count:
		var seed := i * 7 + salt + (11 if side > 0 else 0)
		var y0 := (i + 0.5) * H / count + sin(seed * 1.7) * 22.0
		var size_of := length + (seed % 5) * 10.0
		var bend := (1.0 if seed % 2 == 0 else -1.0) * (16.0 + seed % 4 * 10.0)
		var ext := 0.6 + 0.4 * (0.5 + 0.5 * sin(t * 0.17 + seed * 2.3))
		var samples := ceili(size_of * ext)
		var points: Array[Vector2i] = []
		for k in samples + 1:
			var s := ext * k / samples
			var x := e - depth - size_of * (1.0 - s)
			# A sway along the body and a curl that tightens towards the tip.
			var curl := maxf(0.0, s - 0.55)
			var y := y0 + sin(s * 4.4 + t * 0.26 + seed) * 14.0 + s * s * bend + curl * curl * bend * 3.0
			points.append(Vector2i(roundi(x), roundi(y)))
		# Outline, flesh, then a lit ridge along the top and pale suckers below.
		for layer in 4:
			for k in points.size():
				var s := float(k) / points.size() * ext
				var size := maxi(2, roundi(lerpf(14.0, 2.0, s)))
				var p := points[k] - Vector2i(size / 2, size / 2)
				match layer:
					0: _clipped(side, p.x - 1, p.x + size + 1, p.y - 1, clip, tones[0], size + 2)
					1: _clipped(side, p.x, p.x + size, p.y, clip, tones[1] if s < 0.3 else tones[2], size)
					2:
						if s > 0.4:
							_clipped(side, p.x, p.x + size - 1, p.y, clip, tones[3], 2 if size >= 6 else 1)
					3:
						if s > 0.25 and size > 6 and k % 9 == 0:
							_clipped(side, p.x + 2, p.x + 4, p.y + size - 3, clip, tones[3], 2)
		if ext > 0.94:
			pushes.append(points[points.size() - 1].y)
	return pushes


func _clipped(side: int, x0: int, x1: int, y: int, clip: int, c: Color, h := 1) -> void:
	_cols(side, x0, mini(x1, clip), y, c, h)


## Short tapered thorns on the rim that push out and pull back in turn.
func _thorns(side: int, e: int, t: int) -> void:
	var y := -MARGIN + (10 if side > 0 else 0)
	var j := 0
	while y < H + MARGIN:
		var out := (t / 2 + j * 3) % 7
		if out < 4:
			var r := _rim(e, y, t)
			var length := mini(2 if out == 0 or out == 3 else 4, e + 2 - r)
			if length > 0:
				_cols(side, r + 2, r + 2 + length, y, RIM)
				_cols(side, r + 1 + length, r + 2 + length, y, SPARK)
				_cols(side, r + 2, r + 2 + maxi(1, length - 1), y - 1, MID)
				_cols(side, r + 2, r + 2 + maxi(1, length - 1), y + 1, MID)
				if length >= 3:
					_cols(side, r + 2, r + 3, y - 2, TENT)
					_cols(side, r + 2, r + 3, y + 2, TENT)
		j += 1
		y += 14 + (j * 9) % 14


## Loose motes in front of the wall, shed from the rim and rising away.
func _motes(side: int, e: int, t: int) -> void:
	var span := RATE * 1.6
	for j in MOTES:
		var seed := j * 17 + (5 if side > 0 else 0)
		var age := fposmod(t / span + (seed % 23) / 23.0, 1.0)
		if age > 0.8 and t % 2 == 0:
			continue
		var x := e + 2 + roundi(age * (6 + seed % 18))
		var y := posmod(roundi((seed * 73) % H - age * 44.0), H)
		var c := SPARK if age < 0.3 else (RIM if age < 0.65 else MID)
		var w := 2 if age < 0.45 and seed % 2 == 0 else 1
		var h := 3 if seed % 3 == 0 and age < 0.45 else (2 if age < 0.7 else 1)
		_cols(side, x, x + w, y, c, h)
