extends Node2D

## Effects on the 960×540 pixel grid of the arena (see pixel_screen.gd). Every
## shape is built from whole screen pixels: no antialiasing and no soft alpha.
## Fades step down a short tone ramp, shrink, thin out or blink instead.
const Paint := preload("res://ui/palette.gd")
const Maps := preload("res://sim/maps.gd")
const Rules := preload("res://sim/rules.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
const ArsenalArt := preload("res://render/arsenal_art.gd")
## Arena units per screen pixel.
const U := PixelScreen.UNIT
const WARD := Color("7effbd")
const ARROW := ArsenalArt.ARROW_PALETTE
const MAX_FLASHES := 56
const LIFE := {
	"jump": .25, "boost": .34, "dash": .20, "kill": .58, "catch": .40, "clash": .31,
	"pickup": .25, "shoot": .17, "impact": .23, "chest_open": .54, "chest_spawn": .6,
	"melee": .19, "explosion": .41, "echo": .24,
	"crack": .62, "mob_hit": .12, "mob_down": .27, "shield_break": .31,
	"shock": .36, "orb": .65, "prism": .35, "prism_break": .38, "bramble": .30,
	"flap": .18, "ledge": .16,
	"revive": .50, "chalice_capture": .60, "ghost_banish": .32, "hat_pop": .28,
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
const CELL := 64
const HALF_CELL := 32
const ARROW_LENGTH := 22
enum { SHAFT_DARK, SHAFT, FLETCH_DARK, FLETCH, HEAD_DARK, HEAD, TIP }
## Shaft (dark/light), fletching (dark/light), head (dark/light) and tip per family.
## Every arrow has a shaded wooden shaft and only its fletching takes the shooter's
## hero color (see _arrow_colors). Heads stay steel grey; bolts keep a cyan head
## and bombs a red charge to read apart.
const ARROW_COLORS := {
	"normal":     [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("6b747c"), Color("a4adb4"), Color("eef3f6")],
	"bolt":       [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("2294c8"), Color("63efff"), Color("eaffff")],
	"bomb":       [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("861a18"), Color("d83a2e"), Color("ffe28a")],
	"super_bomb": [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("781038"), Color("ff3b6b"), Color("b4ff66")],
	"laser":      [Color("14586a"), Color("28c2d8"), Color("9f998c"), Color("e2dcd0"), Color("14a6b8"), Color("48fff4"), Color("ffffff")],
	"bramble":    [Color("3d2948"), Color("6c4a7d"), Color("9f998c"), Color("e2dcd0"), Color("1e6e36"), Color("58e878"), Color("c6ffa8")],
	"drill":      [Color("5e3a1e"), Color("9e6b3d"), Color("9f998c"), Color("e2dcd0"), Color("6d3b9e"), Color("a765da"), Color("f4daff")],
	"feather":    [Color("8f7332"), Color("e2c468"), Color("9f998c"), Color("e2dcd0"), Color("a89844"), Color("fff199"), Color("ffffff")],
	"trigger":    [Color("4f1e4f"), Color("8f3a8f"), Color("9f998c"), Color("e2dcd0"), Color("7c1a78"), Color("ff66e8"), Color("fff0ff")],
	"prism":      [Color("326486"), Color("6ec6e8"), Color("9f998c"), Color("e2dcd0"), Color("4e9ce2"), Color("b8f0ff"), Color("ffffff")],
	"toy":        [Color("6c4420"), Color("b8804a"), Color("9f998c"), Color("e2dcd0"), Color("942020"), Color("ff5c5c"), Color("ffc2c2")],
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
	"super_bomb": [
		"......kwk", "....kkwk.", "..kkkkkk.", ".kwccccwk", "kwccwwcdk",
		"kccwwwddk", "kcccddddk", ".kdddddk.", "..kkkkk..",
	],
	"laser": [
		"......kkk", ".....kwwk", "....kwcck", "...kwcck.", "..kwcck..",
		".kwcck...", "kwwck....", "kcck.....", "kkk......",
	],
	"bramble": [
		"..k...k..", ".kwk.kwk.", "kwcckccwk", ".kccwcck.", "kwcccccwk",
		".kccdcck.", "..kcdck..", ".kdk.kdk.", "..k...k..",
	],
	"feather": [
		".....kkk.", "....kwwwk", "...kwccwk", "..kwccck.", ".kwccdk..",
		".kccdk...", "kcdkk....", "kdk......", "kk.......",
	],
	"trigger": [
		"..kkkkk..", ".kwcccwk.", "kwcwwwcwk", "kcwkdkwck", "kcwkkkwck",
		"kcwkdkwck", "kdcwwwcdk", ".kdddddk.", "..kkkkk..",
	],
	"prism": [
		"....k....", "...kwk...", "..kwcwk..", ".kwccwwk.", "kwccwccdk",
		".kccwcdk.", "..kcddk..", "...kdk...", "....k....",
	],
	"toy": [
		"...kkk...", "..kwcwk..", ".kwcccwk.", ".kkccckk.", "...kck...",
		"...kck...", "..kcdck..", "..kdddk..", "...kkk...",
	],
	"wings": [
		"kk.....kk", "kwk...kwk", "kwck.kcwk", "kwwckcwwk", ".kccwcck.",
		"..kccck..", ".kcd.dck.", "..k...k..", ".........",
	],
	"speed_boots": [
		"..kkkk...", "..kwwk...", "..kcck...", "..kcckk..", ".kwcccdkk",
		"kwcccccck", "kdddddddk", ".kkkkkkk.", ".........",
	],
	"mirror": [
		"..kkkkk..", ".kwcccwk.", "kwcwwccdk", "kcwwcccdk", "kcwcccdkk",
		"kcccdcdkk", "kdddddddk", ".kkkkkkk.", ".........",
	],
	"time_orb": [
		"..kkkkk..", ".kwcccwk.", "kwccwccdk", "kcckwccdk", "kcckwwcdk",
		"kccccdddk", "kdddddddk", ".kkkkkkk.", ".........",
	],
	"dark_orb": [
		"..kkkkk..", ".kddcddk.", "kddccwddk", "kdccwwddk", "kdcwwwddk",
		"kddccdddk", "kdddddddk", ".kkkkkkk.", ".........",
	],
	"lava_orb": [
		"..kkkkk..", ".kwcccwk.", "kwcwwwcwk", "kccwwwcdk", "kccwccddk",
		"kccdddddk", "kdddddddk", ".kkkkkkk.", ".........",
	],
	"space_orb": [
		"..kkkkk..", ".kwcccwk.", "kwccwccdk", "kccwccwdk", "kcwccwcdk",
		"kccwccddk", "kdddddddk", ".kkkkkkk.", ".........",
	],
	"chaos_orb": [
		"..kkkkk..", ".kwwcwwk.", "kwcwwwcwk", "kcwwkwwck", "kwcwwwcwk",
		"kccwwwcdk", "kddddcddk", ".kkkkkkk.", ".........",
	],
	"bomb_trap": [
		"....kwk..", "...kcck..", "..kkkkk..", ".kwcccwk.", "kwckwkcdk",
		"kccwwwddk", "kcckckddk", ".kdddddk.", "..kkkkk..",
	],
	"gem": [
		"....k....", "...kwk...", "..kwcwk..", ".kwcccwk.", "kccwwwcdk",
		".kccdddk.", "..kcddk..", "...kdk...", "....k....",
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
				_shake = 4.8
			elif e.type in ["explosion", "clash", "catch"]:
				_shake = maxf(_shake, 2.8)


func present(state: Dictionary, clock: float, dt: float) -> Vector2:
	_state = state
	_clock = clock
	for i in range(_rings.size() - 1, -1, -1):
		var effect := _rings[i]
		effect.age += dt
		if effect.age >= effect.life:
			_rings.remove_at(i)
	_shake = maxf(0, _shake - dt * 20.0)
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
		if c.get("cooldown", 0) > 0:
			continue
		if c.get("open", false):
			_loot(c.pos, c.kind)
		else:
			_chest(c.pos)
			ArsenalArt.draw_chest_badge(self, c, _clock)
			if c.get("preview", false):
				_loot(c.pos + Vector2(0, -34.0), c.kind)
	if _state.has("chalice"):
		_draw_chalice(_state.chalice)
	for t: Dictionary in _state.get("targets", []):
		if t.alive:
			_draw_target(t)
	for g: Dictionary in _state.get("ghosts", []):
		_draw_ghost(g)
	var show_cd: bool = "ShowDodgeCooldown" in _state.get("variants_active", [])
	for f in _state.fighters:
		if not f.alive:
			continue
		if f.action == "ult":
			_telegraph(f)
		if f.get("shield", false):
			_ward(f.pos)
		ArsenalArt.draw_fighter_gear(self, f, _clock, motion)
		if show_cd and f.dash_cd > 0.0:
			var frac := clampf(1.0 - f.dash_cd / Rules.DASH_CD, 0.0, 1.0)
			var bar := _cell(f.pos + Vector2(0, -f.half.y - 16.0))
			_px(bar - Vector2i(10, 1), OUTLINE, 20, 3)
			_px(bar - Vector2i(9, 0), Paint.GOLD, roundi(18.0 * frac), 1)
		if f.get("charging", false) or f.action == "aim":
			_aim_marker(f)
		if motion and _state.phase == "playing":
			if f.grounded and _grid != null and _grid.on_ice(f.pos, f.half) and absf(f.vel.x) > 85.0:
				_ice_skid(f)
			elif not f.grounded and f.action == "fall" and f.vel.y > 1.0 and f.vel.y <= 156.0:
				_wall_scuff(f)
		if f.invuln > 0.0 and f.action != "dash" and _state.phase == "playing":
			# Spawn shield: rotating dashes that blink out in the last quarter second.
			if f.invuln > .25 or floori(_clock * 16.0) % 2 == 0:
				for shift in _wrap(f.pos, 48.0):
					_ring(f.pos + shift, 41.0, 2, Paint.SLOT[f.id], 0.0, PI, 6, _clock * 3.0)
	for arrow in _state.arrows:
		_arrow(arrow)
		ArsenalArt.draw_arrow_extras(self, arrow, _clock, motion)
	ArsenalArt.draw_world(self, _state, _clock, motion)
	var orbs: Dictionary = _state.get("orbs", {})
	if float(_state.get("lava_y", -1.0)) > 0.0 and str(orbs.get("lava_phase", "idle")) == "idle":
		_draw_lava(float(_state.lava_y))
	if bool(_state.get("darkness", false)) and float(orbs.get("dark", 0.0)) <= 0.0:
		_draw_darkness()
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
	var c: Color = ArsenalArt.color_for(kind)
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
	if _grid == null:
		return
	var side: int = 1 if f.facing >= 0 else -1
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
	var offset := dir * reach * U
	# Around the bow, where the arrow really leaves, not the middle of the body.
	var origin: Vector2 = Rules.bow_point(f)
	var positions: Array[Vector2i] = []
	for shift in _wrap(origin, 80.0):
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

func _arrow(a: Dictionary) -> void:
	var sheet := _sheet(arrow_key(a))
	var index := posmod(roundi(a.angle / TAU * DIRS), DIRS)
	var source := Rect2(Vector2(index % COLUMNS, index / COLUMNS) * CELL, Vector2(CELL, CELL))
	var at: Vector2 = a.pos
	if a.stuck and a.vel == Vector2.ZERO:
		# The simulation keeps a stuck arrow in open air so it stays
		# recoverable. Draw its head sunk into the wall it hit.
		var heading := Vector2.from_angle(a.angle)
		if _blocked(at + heading * 8.0 * U):
			# Ease into the surface over four display frames, instead of
			# teleporting six pixels on the contact frame.
			var settle := smoothstep(0.0, 8.0 * Rules.DT, float(a.get("age", 1.0))) if motion else 1.0
			at += heading * 6.0 * U * settle
	for shift in _wrap(at, 82.0):
		var p: Vector2 = at + shift
		var tip := _cell(p)
		if a.stuck and a.kind != "normal" and ARROW.has(a.kind):
			# Special arrows on the ground glint now and then.
			var phase := fposmod(_clock * .9 + a.id * .37, 1.0)
			if phase < .12:
				_spark(_center(tip) - Vector2.from_angle(a.angle) * 12.0 * U, ARROW[a.kind], 3)
		elif motion and not a.stuck and a.kind == "drill":
			var axis := Vector2.from_angle(a.angle)
			var turn := floori(_clock * 18.0) % 2
			for side: int in [-1, 1]:
				var helix := axis.orthogonal() * side * 4.0 - axis * (12 + turn * side * 2)
				_px(tip + Vector2i(helix.round()), ARROW.drill, 2, 2)
		draw_texture_rect_region(sheet, Rect2(Vector2(tip - Vector2i(HALF_CELL, HALF_CELL)) * U,
				Vector2(CELL, CELL) * U), source)
		if motion and a.stuck and a.vel == Vector2.ZERO and a.get("age", 9.0) < 0.16:
			# Brief tail vibration right after sticking; the physical tip never moves.
			var axis := Vector2.from_angle(a.angle)
			var sway := 1.0 if floori(_clock * 45.0) % 2 == 0 else -1.0
			var tail := tip + Vector2i((-axis * float(ARROW_LENGTH - 1) + axis.orthogonal() * sway).round())
			_px(tail, Paint.PALE)


## Whether a point lies inside the platforms of the current layout.
func _blocked(p: Vector2) -> bool:
	var q := Vector2(fposmod(p.x, Maps.WIDTH), fposmod(p.y, Maps.HEIGHT))
	for r: Rect2 in _state.get("platforms", []):
		if r.has_point(q):
			return true
	return false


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
	var image := Image.create(CELL * COLUMNS, CELL * DIRS / COLUMNS, false, Image.FORMAT_RGBA8)
	for i in DIRS:
		var origin := Vector2i(i % COLUMNS, i / COLUMNS) * CELL + Vector2i(HALF_CELL, HALF_CELL)
		var shape := _arrow_shape(TAU * i / DIRS, kind)
		for q: Vector2i in shape:
			for side in SIDES:
				if not shape.has(q + side):
					image.set_pixelv(origin + q + side, OUTLINE)
		for q: Vector2i in shape:
			image.set_pixelv(origin + q, colors[shape[q]])
	var texture := ImageTexture.create_from_image(image)
	_sheets[key] = texture
	return texture


## Shaded 2-px shaft, swept feathered fletching, beveled broadhead (or bomb/drill head),
## tip at (0, 0).
static func _arrow_shape(angle: float, kind := "normal") -> Dictionary:
	var bomb := kind in ["bomb", "super_bomb"]
	var drill := kind == "drill"
	var d := Vector2.from_angle(angle)
	var n := d.orthogonal()
	var at := func(along: float, side: float) -> Vector2i:
		return Vector2i((d * along + n * side).round())
	var cells := {}
	# Shaded wooden shaft: dark underside + lit upper grain.
	for q in _line_cells(at.call(-ARROW_LENGTH, 0.6), at.call(-2.0, 0.6)):
		cells[q] = SHAFT_DARK
	for q in _line_cells(at.call(-ARROW_LENGTH, -0.35), Vector2i.ZERO):
		cells[q] = SHAFT
	# Swept twin-vane feathered fletching with shaded inner spine.
	var vane_span := 4.4 if kind == "feather" else 3.6
	for side: float in [-1.0, 1.0]:
		var tone := FLETCH if side < 0.0 else FLETCH_DARK
		for k in range(3):
			var back := -ARROW_LENGTH - 2.0 + k * 2.0
			var front := -ARROW_LENGTH + 3.5 + k * 1.4
			for q in _line_cells(at.call(back, side * (vane_span - k * 0.45)), at.call(front, side * 0.6)):
				cells[q] = tone if k < 2 else FLETCH
		for q in _line_cells(at.call(-ARROW_LENGTH - 1.5, side * (vane_span + 0.2)), at.call(-ARROW_LENGTH + 4.5, side * 1.1)):
			cells[q] = FLETCH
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
		# Round explosive charge (larger for SuperBomb) behind a bright spark tip.
		var core := d * (-4.8 if kind == "super_bomb" else -4.2)
		var rad := 4.2 if kind == "super_bomb" else 3.35
		for y in range(-10, 11):
			for x in range(-10, 11):
				var v := Vector2(x, y) - core
				var dist := v.length()
				if dist <= rad:
					var lit := v.dot(Vector2(-0.7, -0.7))
					if dist <= 1.5 and lit > 0.25:
						cells[Vector2i(x, y)] = TIP
					elif lit < -1.1:
						cells[Vector2i(x, y)] = HEAD_DARK
					else:
						cells[Vector2i(x, y)] = HEAD
		cells[at.call(-0.8, 0.0)] = HEAD
		cells[Vector2i.ZERO] = TIP
	elif kind == "toy":
		# Flat red rubber suction cup tip.
		for q in _line_cells(at.call(-2.0, -3.5), at.call(-2.0, 3.5)):
			cells[q] = HEAD
		for q in _line_cells(at.call(-1.0, -3.0), at.call(-1.0, 3.0)):
			cells[q] = TIP
		cells[Vector2i.ZERO] = TIP
	elif kind == "prism":
		# Diamond crystal quartz arrowhead.
		for along in range(-7, 1):
			var w := 3.6 - absf(float(along + 3.5)) * 0.9
			for q in _line_cells(at.call(along, -w), at.call(along, w)):
				cells[q] = TIP if along >= -2 else (HEAD if Vector2(q).dot(n) <= 0.0 else HEAD_DARK)
		cells[Vector2i.ZERO] = TIP
	elif kind == "trigger":
		# Arcane eye-rune head.
		for q in _line_cells(at.call(-6.0, -2.5), at.call(-1.0, 2.5)):
			cells[q] = HEAD
		for q in _line_cells(at.call(-6.0, 2.5), at.call(-1.0, -2.5)):
			cells[q] = HEAD_DARK
		cells[at.call(-3.5, 0.0)] = TIP
		cells[Vector2i.ZERO] = TIP
	elif kind == "bramble":
		# Thorny barbed vine head.
		for side: float in [-1.0, 1.0]:
			for q in _line_cells(at.call(-7.5, side * 3.8), at.call(-2.0, side * 0.6)):
				cells[q] = HEAD if side < 0 else HEAD_DARK
			cells[at.call(-4.5, side * 3.5)] = TIP
		cells[Vector2i.ZERO] = TIP
		cells[at.call(-1.0, 0.0)] = TIP
	elif kind == "laser":
		# Sleek prismatic emitter lance.
		for q in _line_cells(at.call(-9.0, -1.5), Vector2i.ZERO):
			cells[q] = TIP
		for q in _line_cells(at.call(-9.0, 1.5), Vector2i.ZERO):
			cells[q] = HEAD
		cells[Vector2i.ZERO] = TIP
	else:
		# Swept barbed broadhead with bright lit upper bevel and shaded lower bevel.
		var left: Vector2i = at.call(-6.0, -3.5)
		var right: Vector2i = at.call(-6.0, 3.5)
		var notch: Vector2i = at.call(-4.2, 0.0)
		for y in range(-8, 9):
			for x in range(-8, 9):
				var p := Vector2i(x, y)
				if _in_triangle(p, Vector2i.ZERO, left, notch) or _in_triangle(p, Vector2i.ZERO, notch, right):
					var across := Vector2(p).dot(n)
					if across < -0.5:
						cells[p] = TIP
					elif across > 0.9:
						cells[p] = HEAD_DARK
					else:
						cells[p] = HEAD
		cells[Vector2i.ZERO] = TIP
		cells[at.call(-1.0, 0.0)] = TIP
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
	if f.hero == "mizu":
		return
	var c: Color = Paint.HERO[f.hero][3]
	var light := c.lerp(Paint.PALE, .45)
	if f.hero == "kazan":
		if fraction < 1.0:
			var center: Vector2 = f.pos
			var target: Vector2 = f.get("ult_point", center + f.aim * stats.range)
			for offset in _wrap(center, stats.radius):
				var p: Vector2 = center + offset
				_ring(p, stats.radius * (0.45 + 0.35 * fraction), 2, c)
				_ring(p, stats.radius * 0.78 * (1.0 - fraction * 0.6), 2, light)
				_line(p, p + Maps.delta(center, target), light, 2)
				_spark(p + Maps.delta(center, target), c, 3 + floori(fraction * 3.0))
		elif motion and float(f.anim) * Rules.HZ < stats.impact + Rules.KAZAN_SURGE:
			# Blazing incandescent trail and rising embers during phoenix flight!
			var aim_v: Vector2 = f.aim
			var back := -aim_v
			var side := back.orthogonal()
			for offset in _wrap(f.pos, 68.0):
				var p: Vector2 = f.pos + offset
				for i in 6:
					var spread := (_noise(floori(_clock * 30.0) * 13 + i) - 0.5) * 26.0
					var trail_p := p + back * (10.0 + i * 11.0) + side * spread
					var col := Paint.PALE if i < 2 else (c if i < 4 else Color("c22c22"))
					_px(_cell(trail_p), col, 3 if i < 2 else 2, 3 if i < 2 else 2)
		return
	if f.hero == "nyx":
		if fraction >= 1.0:
			return
		var origin: Vector2 = f.pos
		var dest: Vector2 = f.get("ult_point", origin)
		var delta := Maps.delta(origin, dest)
		for offset in _wrap(origin, stats.radius):
			var p: Vector2 = origin + offset
			var q: Vector2 = p + delta
			_line(p, q, light, 2)
			_astral_diamond(p, 16.0 + fraction * 18.0, c, light)
			_ring(q, stats.radius * (0.35 + 0.65 * fraction), 2, c, 0.0, PI, 8, _clock * 5.0)
			_spark(q, Color("52dede"), 3 + floori(fraction * 4.0), Color.WHITE)
		return
	if fraction >= 1:
		return
	var center: Vector2 = f.pos
	var angle: float = f.aim.angle()
	for offset in _wrap(center, stats.radius):
		var p: Vector2 = center + offset
		_disc(p, stats.radius, c.lerp(OUTLINE, .45), SPARSE)
		# The mark at the center grows and blinks faster toward the impact.
		if fraction < .7 or floori(_clock * 15.0) % 2 == 0:
			var size := 2 + floori(fraction * 8.0)
			var o := _cell(p)
			for s in size + 1:
				for corner: Vector2i in [Vector2i(s, size - s), Vector2i(-s, s - size)]:
					_px(o + corner, light)
					_px(o + Vector2i(corner.x, -corner.y), light)
		if f.hero == "storm":
			for j in 5:
				var seed := floori(_clock * 15.0) * 7 + j
				var at: Vector2 = Vector2.from_angle(_noise(seed) * TAU) * stats.radius
				_bolt(p + at * .80, p + at * 1.07, seed, light, 2.8)
		_ring(p, stats.radius, 2, c, angle)
		_ring(p, stats.radius * (1 - fraction), 2, light, angle)


func _astral_diamond(center: Vector2, radius: float, outer: Color, inner: Color) -> void:
	var top := center + Vector2(0, -radius)
	var bot := center + Vector2(0, radius)
	var left := center + Vector2(-radius * 0.72, 0)
	var right := center + Vector2(radius * 0.72, 0)
	_line(top, right, outer)
	_line(right, bot, outer)
	_line(bot, left, outer)
	_line(left, top, outer)
	_line(center + Vector2(0, -radius * 0.55), center + Vector2(0, radius * 0.55), inner)
	_line(center + Vector2(-radius * 0.4, 0), center + Vector2(radius * 0.4, 0), inner)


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
		elif ArsenalArt.ITEM_COLORS.has(e.kind):
			c = ArsenalArt.ITEM_COLORS[e.kind]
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
				_spark(p, c, 8 if down else 4, Color.WHITE)
			if not down:
				# A short crossed cut, without a label or full-screen shake.
				var cut := Vector2(1, -1) * (2.0 + 4.0 * k) * U
				_line(p - cut, p + cut, _tone(c, fade))
				return
			var boss: bool = e.kind in ["queen", "cataclysm_core", "king_reaper", "amaranth_captain", "root_hydra", "stone_colossus"]
			var enamel: Color = {
				"ram": Color("ff9348"), "wisp": Color("ff5860"), "seer": Color("d483ff"),
				"slime": Color("64e878"), "bat": Color("c454ff"), "archer": Color("d9e4f5"),
				"birdman": Color("f5a647"), "crystal": Color("4de4ff"), "skull": Color("ff622e"),
				"worm": Color("90d94c"), "artificer": Color("61d4ff"), "exploder": Color("ff4438"),
				"player_ghost": Color("82f0ff"), "queen": Paint.GOLD, "cataclysm_core": Paint.GOLD,
				"king_reaper": Color("e84a90"), "amaranth_captain": Color("6ef0d2"),
				"root_hydra": Color("79e858"), "stone_colossus": Color("d8c29d"),
				"target": Color("ff6c5c"),
			}.get(e.kind, Color("ff8c55"))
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
			amount = 9
			if fade > .3:
				_ring(p, 31.0 + k * 18.0, 2, Paint.PALE if flash else WARD, 0, PI, 8, t * .5)
		"explosion", "kill":
			var kind: String = e.get("kind", "")
			var angle: float = e.get("dir", Vector2.RIGHT).angle()
			size = float(e.get("radius", 77.0))
			amount = 24 if kind in ["kazan", "nyx"] else 22
			if kind == "kazan":
				rise = 72.0
			for shift in _wrap(p, size):
				var q := p + shift
				if flash:
					if kind == "nyx":
						_astral_diamond(q, size * 0.55, Color("52dede"), Color.WHITE)
						_spark(q, Color("c98bff"), 10, Color.WHITE)
						if e.has("point"):
							var orig: Vector2 = q + Maps.delta(p, e.point)
							_beam(orig, q, 3, Color("f0eef8"))
							_astral_diamond(orig, size * 0.42, Color("c98bff"), Color.WHITE)
					else:
						_disc(q, size * (.45 if e.type == "explosion" else .2), Paint.PALE)
						_spark(q, Paint.PALE, 12 if e.type == "kill" else 6, Color.WHITE)
					continue
				if kind == "kazan":
					# Expanding layered pixel fire rings + rising solar flame licks!
					_ring(q, maxf(U, size * (.25 + .75 * k)), 3 + roundi(4.0 * fade), _tone(Color("c22c22"), fade))
					_ring(q, maxf(U, size * (.20 + .68 * k)), 2 + roundi(3.0 * fade), _tone(Color("f26024"), fade))
					if fade > .28:
						_ring(q, maxf(U, size * (.15 + .52 * k)), 2, Color("ffe26a"), 0.0, PI, 8, t * 3.0)
					if fade > .35:
						for j in 8:
							var ray := Vector2.from_angle(j * TAU / 8.0 + t * 0.8)
							var base := q + ray * size * (0.28 + 0.52 * k)
							var tip := base + ray * 16.0 * fade + Vector2(0, -24.0 * t)
							_line(base, tip, Color("ffe26a") if j % 2 == 0 else Color("f26024"))
				elif kind == "nyx":
					# Twin lunar vortex distortion rings + geometric crystal rift + starlight tether!
					var teal := Color("52dede")
					var ivory := Color("f0eef8")
					_ring(q, maxf(U, size * (.30 + .70 * k)), 2 + roundi(3.0 * fade), _tone(c, fade), t * 3.2, PI * 0.72)
					_ring(q, maxf(U, size * (.22 + .58 * k)), 2, _tone(teal, fade), t * 3.2 + PI, PI * 0.65)
					if fade > .30:
						_astral_diamond(q, size * (0.35 + 0.42 * k), _tone(ivory, fade), _tone(teal, fade))
					if e.has("point"):
						var orig: Vector2 = q + Maps.delta(p, e.point)
						if fade > .40:
							_line(orig, q, _tone(ivory, fade), 1 if fade > .65 else 2)
						_ring(orig, maxf(U, size * 0.72 * (.85 - .35 * k)), 2, _tone(c, fade), -t * 4.0, PI, 6, t * 2.0)
						if fade > .35:
							_spark(orig, teal, 4, Color.WHITE)
				else:
					_ring(q, maxf(U, size * (.27 + .73 * k)), 2 + roundi(4.0 * fade), _tone(c, fade), angle)
					if fade > .35:
						_ring(q, maxf(U, size * (.22 + .58 * k)), 2, c.lerp(Paint.PALE, .6), angle)
					if kind == "super_bomb":
						var reach := 360.0 * k
						var w := maxi(2, roundi(14.0 * fade))
						_beam(q - Vector2(reach, 0), q + Vector2(reach, 0), w, _tone(c, fade))
						_beam(q - Vector2(0, reach), q + Vector2(0, reach), w, _tone(c, fade))
					if kind == "storm" and fade > .3:
						for j in 7:
							var seed := floori(age * 15.0) * 7 + j
							var ray := Vector2.from_angle(j * TAU / 7.0 + _noise(seed) * .8)
							_bolt(q + ray * size * .14, q + ray * size * k, seed, c.lerp(Paint.PALE, .5), 3.6)
			if flash:
				return
		"melee", "echo":
			var a: float = e.dir.angle()
			var sweep := float(e.get("radius", 78.0))
			var r := sweep * (.73 + k * .27)
			for shift in _wrap(p, sweep):
				_ring(p + shift, r, 2 + roundi(4.0 * fade), _tone(c, fade), a + t * .5, .96 - t * .5)
				if fade > .5:
					_ring(p + shift, r + 2.0 * U, 2, Paint.PALE, a + t * .5, .7 - t * .5)
			return
		"dash", "boost", "jump":
			size = 25.0 if e.type == "jump" else 48.0
			amount = 11
		"catch", "clash":
			size = 42.0
			if flash:
				_spark(p, Paint.PALE, 6, Color.WHITE)
			_ring(p, 3.0 + 31.0 * k, 2, _tone(c, fade))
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
			if flash:
				_spark(p, c.lerp(Paint.PALE, .5), 3)
		"revive":
			c = Paint.HINT
			size = float(e.get("radius", Rules.SHOCK_RADIUS))
			amount = 18
			_ring(p, maxf(U, size * (0.2 + 0.8 * k)), 3 if flash else 2, _tone(c, fade))
			if flash:
				_spark(p, Paint.PALE, 10, Color.WHITE)
		"chalice_capture":
			c = Paint.GOLD
			size = 110.0
			amount = 24
			_ring(p, maxf(U, size * (0.15 + 0.85 * k)), 3, _tone(c, fade))
		"ghost_banish", "hat_pop":
			c = Paint.PALE
			size = 38.0
			amount = 12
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


# --- Modes & Variants visuals (Trials Targets, TeamReviver, Chalice, Ghosts, Lava, Dark) ---

func _draw_target(t: Dictionary) -> void:
	var p: Vector2 = t.pos
	var flash: bool = float(t.get("flash", 0.0)) > 0.0
	var r: float = float(t.get("radius", 24.0))
	var rim_c := Color.WHITE if flash else (Color("63efff") if t.kind == "moving" else Color("ff6c5c"))
	for shift in _wrap(p, r + 14.0):
		var q := p + shift
		_disc(q, r, OUTLINE)
		_disc(q, r - 3.0, rim_c)
		_disc(q, r * 0.62, Paint.PALE)
		_disc(q, r * 0.32, Color("d83a2e") if not flash else Paint.GOLD)
		if t.kind == "shielded" and int(t.get("hp", 1)) > 1:
			var side: int = int(t.get("facing", -1))
			var shield_at := _cell(q + Vector2(side * (r + 4.0), 0.0))
			_px(shield_at - Vector2i(2, 12), OUTLINE, 5, 24)
			_px(shield_at - Vector2i(1, 11), Paint.GOLD, 3, 22)


func _draw_chalice(ch: Dictionary) -> void:
	var p: Vector2 = ch.pos
	var prog: float = clampf(float(ch.get("progress", 0.0)), 0.0, 1.0)
	var holder: int = int(ch.get("holder", -1))
	var ring_c: Color = Paint.SLOT[holder] if holder >= 0 and holder < 4 else Paint.GOLD
	for shift in _wrap(p, Rules.CHALICE_RADIUS + 12.0):
		var q := p + shift
		_ring(q, Rules.CHALICE_RADIUS, 2, Color(Paint.GOLD, 0.4), 0.0, PI, 12, _clock * 1.2)
		if prog > 0.01:
			_ring(q, Rules.CHALICE_RADIUS - 4.0, 3, ring_c, -PI * 0.5, prog * PI)
		var o := _cell(q)
		_px(o + Vector2i(-8, 4), OUTLINE, 16, 6)
		_px(o + Vector2i(-7, 5), Color("8a6128"), 14, 4)
		_px(o + Vector2i(-5, -8), OUTLINE, 10, 12)
		_px(o + Vector2i(-4, -7), Paint.GOLD, 8, 6)
		_px(o + Vector2i(-2, -1), Paint.GOLD, 4, 6)
		_spark(q - Vector2(0, 12.0), Paint.GOLD, 3)
	for g: Dictionary in ch.get("ghosts", []):
		_draw_ghost({"pos": g.pos, "owner": -1, "radius": g.get("radius", 18.0)})


func _draw_ghost(g: Dictionary) -> void:
	var p: Vector2 = g.pos
	var owner: int = int(g.get("owner", -1))
	var c: Color = Paint.SLOT[owner] if owner >= 0 and owner < 4 else Color("c97dff")
	var r: float = float(g.get("radius", 18.0))
	for shift in _wrap(p, r + 10.0):
		var q := p + shift + Vector2(0, sin(_clock * 7.0 + p.x * 0.05) * 4.0)
		_disc(q, r, Color(c, 0.65), HALF)
		_ring(q, r, 2, Paint.PALE, 0.0, PI, 6, _clock * 3.0)
		var o := _cell(q)
		_px(o + Vector2i(-3, -2), Paint.PALE, 2, 2)
		_px(o + Vector2i(2, -2), Paint.PALE, 2, 2)


func _draw_lava(lava_y: float) -> void:
	var top := floori(lava_y / U)
	var bottom := ceili(Maps.HEIGHT / U)
	draw_rect(Rect2(0.0, float(top) * U, Maps.WIDTH, float(bottom - top) * U), Color("c42b1c", 0.85))
	draw_rect(Rect2(0.0, float(top) * U, Maps.WIDTH, 3.0 * U), Color("ffb84d"))


func _draw_darkness() -> void:
	draw_rect(Rect2(0.0, 0.0, Maps.WIDTH, Maps.HEIGHT), Color(0.01, 0.02, 0.03, 0.78))
	for f: Dictionary in _state.fighters:
		if f.alive and not f.get("stealth", false):
			_ring(f.pos, 52.0, 2, Color(Paint.GOLD, 0.35), 0.0, PI, 8, _clock)
