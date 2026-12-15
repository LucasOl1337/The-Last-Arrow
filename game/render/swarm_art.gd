extends Node2D

## Pixel-art renderer for floating swarm enemies and hostile hazards.
## Matches the 480x270 arena pixel grid (see pixel_screen.gd): every baked sprite
## texel and dynamic telegraph primitive snaps to whole screen pixels with a 1 px
## dark outline, opaque value ramps and ordered Bayer dithering.
const Maps := preload("res://sim/maps.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")

## Campaign sheets are authored on the 480x270 cell grid (2x2 pixels per texel on 960x540).
const U := PixelScreen.UNIT * 2.0
const OUTLINE := Color("07181b")
const FLASH_FILL := Color("fff8e6")
const FLASH_WARM := Color("ffd783")
const PALE := Color("fff0cd")
const GOLD := Color("ffd783")
const HP_BG := Color("0b181d")
const HP_EMPTY := Color("1c2f36")
const SIDES: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

## Atlas row indices baked into every enemy sprite sheet.
enum { ROW_NORMAL, ROW_FLASH, ROW_GHOST }

## Signature chroma colors per enemy kind (portals, telegraphs, ghost tints, motes).
const KIND_CHROMA := {
	"wisp": Color("ff554a"),
	"ram": Color("ff6b26"),
	"seer": Color("b86bf5"),
	"queen": Color("ffd452"),
}
const KIND_LIGHT := {
	"wisp": Color("ffdf99"),
	"ram": Color("ffd47a"),
	"seer": Color("f0c9ff"),
	"queen": Color("fff4c2"),
}
const QUEEN_PHASE_CHROMA := [Color("ffd452"), Color("ff6f28"), Color("ff408c")]
const QUEEN_PHASE_LIGHT := [Color("fff6c4"), Color("ffe894"), Color("ffd4f0")]

## Each strip contains flight (6), anticipation (4), exhaustion (2) and
## lunge (2). The three rows per skin are intact, struck and phasing.
const SHEETS := {
	"wisp": preload("res://art/fendas/wisp.png"),
	"ram": preload("res://art/fendas/ram.png"),
	"seer": preload("res://art/fendas/seer.png"),
	"queen": preload("res://art/fendas/queen.png"),
}
const BEAT := {"wisp": 15.0, "ram": 10.0, "seer": 8.0, "queen": 11.0}
const CROWN := {"wisp": 10, "ram": 11, "seer": 13, "queen": 23}
var _grid: Maps
var motion := true

const HAZARD_INK := {
	"d": Color("6b0e36"), "r": Color("d91e5b"), "o": Color("ff6933"),
	"g": Color("ffd05c"), "w": Color("fff9e0"),
}

const HAZARD_SMALL := [
	[
		"...o...",
		"..ogo..",
		".ogwgo.",
		"ogwwwgo",
		".ogwgo.",
		"..ogo..",
		"...o...",
	],
	[
		".r...r.",
		"..ogo..",
		".ogwgo.",
		".gwwwg.",
		".ogwgo.",
		"..ogo..",
		".r...r.",
	],
	[
		"...r...",
		"..rog..",
		".rgwgr.",
		"ogwwwgo",
		".rgwgr.",
		"..gor..",
		"...r...",
	],
	[
		".o...o.",
		"..rgr..",
		".ogwgo.",
		".gwwwg.",
		".ogwgo.",
		"..rgr..",
		".o...o.",
	],
]

const HAZARD_MED := [
	[
		".....o.....",
		"....ogo....",
		"...rrgrr...",
		"..rroggor..",
		".rrogwgor..",
		"oogwwwwwgoo",
		".rrogwgor..",
		"..rroggor..",
		"...rrgrr...",
		"....ogo....",
		".....o.....",
	],
	[
		".r.......r.",
		"..o.rrr.o..",
		"..rrooorr..",
		".rrogwgor..",
		".rogwwwgor.",
		".rogwwwgor.",
		".rogwwwgor.",
		".rrogwgor..",
		"..rrooorr..",
		"..o.rrr.o..",
		".r.......r.",
	],
	[
		".....g.....",
		"....rgr....",
		"...rooor...",
		"..rogwgor..",
		".rogwwwgor.",
		"grogggggorg",
		".rogwwwgor.",
		"..rogwgor..",
		"...rooor...",
		"....rgr....",
		".....g.....",
	],
	[
		".o.......o.",
		"..g.ddd.g..",
		"..drooord..",
		".drogwgor..",
		".rogwwwgor.",
		".rogwwwgor.",
		".rogwwwgor.",
		".drogwgor..",
		"..drooord..",
		"..g.ddd.g..",
		".o.......o.",
	],
]

const HAZARD_LARGE := [
	[
		".......o.......",
		"......ogo......",
		"....ddrgodd....",
		"...drrooorrd...",
		"..drooggwoord..",
		"..rogwwwwggor..",
		".rogwwwwwwggor.",
		"oggwwwwwwwwwggo",
		".rogwwwwwwggor.",
		"..rogwwwwggor..",
		"..drooggwoord..",
		"...drrooorrd...",
		"....ddrgodd....",
		"......ogo......",
		".......o.......",
	],
	[
		"..o.........o..",
		"...g..ddd..g...",
		"...ddrooordd...",
		"..droogggoord..",
		".droggwwwggord.",
		".rogwwwwwwwgor.",
		".rogwwwwwwwgor.",
		".dogwwwwwwwgod.",
		".rogwwwwwwwgor.",
		".rogwwwwwwwgor.",
		".droggwwwggord.",
		"..droogggoord..",
		"...ddrooordd...",
		"...g..ddd..g...",
		"..o.........o..",
	],
	[
		".......g.......",
		"......rgr......",
		"....ddrgrdd....",
		"...droogoorrd..",
		"..droggwggord..",
		"..rogwwwwwgor..",
		".rogwwwwwwwgor.",
		"grgwwwwwwwwwgrg",
		".rogwwwwwwwgor.",
		"..rogwwwwwgor..",
		"..droggwggord..",
		"...droogoorrd..",
		"....ddrgrdd....",
		"......rgr......",
		".......g.......",
	],
	[
		"..r.........r..",
		"...o..ddd..o...",
		"...ddrooordd...",
		"..drooggwoord..",
		".droggwwwggord.",
		".rogwwwwwwwgor.",
		".rogwwwwwwwgor.",
		".dogwwwwwwwgod.",
		".rogwwwwwwwgor.",
		".rogwwwwwwwgor.",
		".droggwwwggord.",
		"..drooggwoord..",
		"...ddrooordd...",
		"...o..ddd..o...",
		"..r.........r..",
	],
]

# --- Instance state -------------------------------------------------------------

var _view: Dictionary = {}
var _elapsed := 0.0

## Hazard sheets: Array of 3 sprite dicts (small, medium, large)
var _hazards: Array[Dictionary] = []
## Ordered Bayer dither tiles (4x4): [sparse, quarter, half]
var _dither: Array[ImageTexture] = []


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	for level in [2, 4, 8]:
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		for i in 16:
			img.set_pixel(i & 3, i >> 2, Color.WHITE if BAYER[i] < level else Color.TRANSPARENT)
		_dither.append(ImageTexture.create_from_image(img))
	_hazards.append(_bake_hazard_sheet(HAZARD_SMALL))
	_hazards.append(_bake_hazard_sheet(HAZARD_MED))
	_hazards.append(_bake_hazard_sheet(HAZARD_LARGE))


func reset() -> void:
	_view = {}
	_elapsed = 0.0
	queue_redraw()


func present(view: Dictionary, elapsed: float) -> void:
	_view = view
	if not view.get("monsters", []).is_empty():
		var level: String = view.get("level", "rift1")
		var broken: int = view.get("broken", 0)
		if _grid == null or _grid.level != level or _grid.broken != broken:
			_grid = Maps.new(level)
			_grid.cells = Maps._fill(level, broken)
			_grid.broken = broken
	_elapsed = elapsed
	queue_redraw()


# --- Sprite baking --------------------------------------------------------------

static func _bake_hazard_sheet(frames: Array) -> Dictionary:
	var gw: int = (frames[0][0] as String).length()
	var gh: int = frames[0].size()
	var fw := gw + 2
	var fh := gh + 2
	var count := frames.size()
	var img := Image.create(fw * count, fh, false, Image.FORMAT_RGBA8)
	for f in count:
		var rows: Array = frames[f]
		var ox := f * fw
		var mask := {}
		for y in gh:
			var row: String = rows[y]
			var limit := mini(gw, row.length())
			for x in limit:
				var ch := row[x]
				if ch != "." and HAZARD_INK.has(ch):
					mask[Vector2i(x + 1, y + 1)] = ch
		for q: Vector2i in mask:
			for side in SIDES:
				var nb := q + side
				if not mask.has(nb):
					img.set_pixel(ox + nb.x, nb.y, OUTLINE)
		for q: Vector2i in mask:
			img.set_pixel(ox + q.x, q.y, HAZARD_INK[mask[q]])
	return {
		"tex": ImageTexture.create_from_image(img),
		"w": fw,
		"h": fh,
		"pivot": Vector2i(fw / 2, fh / 2),
		"frames": count,
	}


# --- Main draw pipeline ---------------------------------------------------------

func _draw() -> void:
	if _view.is_empty():
		return
	var raw_monsters: Variant = _view.get("monsters", [])
	var raw_hazards: Variant = _view.get("hazards", [])
	var monsters: Array = raw_monsters if raw_monsters is Array else []
	var hazards: Array = raw_hazards if raw_hazards is Array else []
	if monsters.is_empty() and hazards.is_empty():
		return

	# Split regular enemies and bosses so the Queen always commands the foreground.
	var regular: Array[Dictionary] = []
	var bosses: Array[Dictionary] = []
	for item in monsters:
		if not (item is Dictionary):
			continue
		var m: Dictionary = item
		if String(m.get("kind", "wisp")) == "queen":
			bosses.append(m)
		else:
			regular.append(m)
	var ordered: Array[Dictionary] = []
	ordered.append_array(regular)
	ordered.append_array(bosses)

	# Pass 1: Spawn summoning portals & attack telegraphs behind bodies.
	for m in ordered:
		var spawn: float = maxf(0.0, float(m.get("spawn", 0.0)))
		var warn: float = maxf(0.0, float(m.get("warn", 0.0)))
		if spawn > 0.0:
			_draw_spawn_portal(m, spawn)
		# A queen can telegraph her opener inside the phase shell.
		if warn > 0.0:
			_draw_telegraph(m, warn)

	# Pass 2: Animated enemy silhouettes, live eye/crown details, ambient motes.
	for m in ordered:
		_draw_monster(m)

	# Pass 3: Crisp HP pips / Boss health bars above tough enemies.
	for m in ordered:
		var max_hp: int = maxi(1, int(m.get("max_hp", 1)))
		if max_hp > 1:
			_draw_hp_pips(m, max_hp)

	# Pass 4: Hostile projectiles on top so lethal bullets always read clearly.
	for item in hazards:
		if item is Dictionary:
			_draw_hazard(item)

	draw_set_transform(Vector2.ZERO)


# --- Monsters -------------------------------------------------------------------

func _draw_monster(m: Dictionary) -> void:
	var kind: String = m.kind
	var boss := kind == "queen"
	var skin := _queen_phase(m.hp, m.max_hp) if boss else int(_view.get("hardcore", false))
	var tex: Texture2D = SHEETS[kind]
	var size := Vector2(tex.get_width() / 14, tex.get_height() / (9 if boss else 6))
	var dest := Rect2(-size * .5, size)
	var state: String = m.state
	var tired := state in ["recover", "stun"]
	var lunging := state in ["charge", "dart"]
	var flip: bool = kind == "ram" and m.aim.x < 0
	var t := _elapsed + float(m.id) * .31
	var frame := posmod(floori(t * (BEAT[kind] + (skin * 2 if boss else 0))), 6)
	var bob := roundi(sin(t * 5.0)) if motion else 0
	if m.warn > 0:
		frame = 6 + posmod(floori(t * 12), 4)
		bob = 0
	elif tired:
		frame = 10 + posmod(floori(t * 6), 2)
		bob = 1
	elif lunging or state == "blink":
		frame = 12 + posmod(floori(t * 16), 2)
		bob = 0
	var row := ROW_NORMAL
	if (m.spawn > 0 and not (boss and m.warn > 0)) or (state == "blink" and m.timer < .16):
		row = ROW_GHOST
	elif m.flash > .08:
		row = ROW_FLASH
	var src := Rect2(Vector2(frame, skin * 3 + row) * size, size)
	for shift in _wrap(m.pos, size.x * .5 * U + 16):
		var at := Vector2(_cell(m.pos + shift) + Vector2i(0, bob)) * U
		if lunging and motion:
			var delta: Vector2 = m.vel.normalized()
			for side in [-1, 1]:
				var tail: Vector2 = at - delta * 7 * U + delta.orthogonal() * 5 * side * U
				_line(tail - delta * 9 * U, tail, KIND_CHROMA[kind])
				_line(tail - delta * 5 * U, tail, PALE)
		draw_set_transform(at, 0, Vector2(-U if flip else U, U))
		draw_texture_rect_region(tex, dest, src)
		draw_set_transform(Vector2.ZERO)
		if state == "stun":
			for i in 3:
				var orbit := Vector2.from_angle((t * 7 if motion else 0.0) + i * TAU / 3) * Vector2(12, 2)
				var star := at + (orbit - Vector2(0, CROWN[kind] + 1)) * U
				_spark(star, OUTLINE, 3)
				_spark(star, GOLD, 2, Color.WHITE)
		elif state == "blink":
			_ring(at, (8 + 26 * m.timer) * U, 1, KIND_LIGHT.seer, 0, PI, 4, t * 7)


func _draw_spawn_portal(m: Dictionary, spawn: float) -> void:
	var radius := 14.0 if m.kind == "wisp" else (28.0 if m.kind == "queen" else 17.0)
	var spin: float = (_elapsed + m.id) * 1.6 if motion else 0.0
	var reach := (radius + 3.0 * minf(1, spawn)) * U
	for shift in _wrap(m.pos, reach + 10):
		var p: Vector2 = m.pos + shift
		_disc(p, reach, OUTLINE, 2)
		_ring(p, reach, 1, KIND_CHROMA[m.kind], 0, PI, 4, spin)
		for i in 4:
			_spark(p + Vector2.from_angle(spin + i * PI / 2) * reach, KIND_LIGHT[m.kind], 1)


## Dotted: still tracking. Solid: committed. Trace the same destructible
## terrain as the simulation so a sight line stops at available cover.
func _sight(p: Vector2, dir: Vector2, reach: float, color: Color, locked: bool, start: float) -> void:
	var end := Maps.delta(p, _grid.trace(p, dir * reach))
	if end.length() < start:
		return
	var origin := p + dir * start
	if locked:
		_line(origin + Vector2.DOWN * U, p + end + Vector2.DOWN * U, OUTLINE)
	_line(origin, p + end, color, 1 if locked else 3)
	if locked:
		_spark(origin, GOLD, 2, Color.WHITE)


func _lane(p: Vector2, dir: Vector2, reach: float, width: float, locked: bool, color: Color) -> void:
	var normal := dir.orthogonal() * width
	var size := reach
	for side in [-1, 0, 1]:
		var edge: Vector2 = p + normal * side
		size = minf(size, Maps.delta(edge, _grid.trace(edge, dir * reach)).length())
	if size < width + 8:
		return
	for side in [-1, 1]:
		_line(p + normal * side, p + normal * side + dir * size, color, 1 if locked else 3)
	var spacing := 42.0 if width < 30 else 64.0
	var distance := width + 8.0 + fposmod(_elapsed * 94.0, spacing)
	while distance < size:
		var tip := p + distance * dir
		for side in [-1, 1]:
			_line(tip - dir * 10 + normal * side * .6, tip, PALE)
		distance += spacing


func _draw_telegraph(m: Dictionary, warn: float) -> void:
	var hard: bool = _view.get("hardcore", false)
	var locked: bool = m.locked
	var aim: Vector2 = m.aim
	var ink: Color = KIND_LIGHT[m.kind] if not locked else Color("ff8762")
	if warn < .14:
		ink = PALE
	for shift in _wrap(m.pos, 395):
		var p: Vector2 = m.pos + shift
		match m.kind:
			"ram":
				_lane(p, aim, 240, m.radius, locked, ink)
			"wisp", "seer":
				var seer: bool = m.kind == "seer"
				var reach := 370.0 if seer else 174.0
				if hard:
					for side in [-1, 1]:
						_sight(p, aim.rotated(side * (.35 if seer else .26)), reach * .7, ink, locked, 50)
				_sight(p, aim, reach, PALE if locked else ink, locked, 54)
			"queen":
				match m.pattern_name:
					"dive":
						var diff := Maps.delta(m.pos, m.lock)
						_lane(p, aim, minf(350, diff.length()), m.radius, locked, ink)
					"ring":
						var n := 16 if hard else 12
						for i in n:
							var dir := Vector2.from_angle(m.pattern * .27 + i * TAU / n)
							_sight(p, dir, 123, ink, locked, 78)
					"brood":
						for portal: Vector2 in m.portals:
							var at := p + Maps.delta(m.pos, portal)
							_ring(at, 25, 1, GOLD, 0, PI, 4, _elapsed * 4)
							_spark(at, KIND_CHROMA.wisp, 3)
					"spiral":
						var arms := 3 if hard else 2
						for i in arms:
							var angle := aim.angle() + PI * .5 + i * TAU / arms
							for j in 9:
								var dir := Vector2.from_angle(angle + m.side * j * .15)
								_spark(p + dir * (133 - j * 6), ink, 2 if j == 0 else 1)
					"fan":
						var spread := 3 if hard else 2
						for i in range(-spread, spread + 1):
							_sight(p, aim.rotated(i * .2), 215 - 19 * absi(i), ink, locked, 94)


# --- HP pips & Boss health bar --------------------------------------------------

func _draw_hp_pips(m: Dictionary, max_hp: int) -> void:
	var kind: String = String(m.get("kind", "wisp"))
	var pos: Vector2 = Maps.wrap_pos(m.get("pos", Vector2.ZERO))
	var radius: float = maxf(12.0, float(m.get("radius", 22.0)))
	var hp: int = clampi(int(m.get("hp", max_hp)), 0, max_hp)
	var flash: float = maxf(0.0, float(m.get("flash", 0.0)))
	var top_offset: int = CROWN[kind] + (7 if kind == "queen" else 5)
	var is_boss := kind == "queen" or max_hp > 8
	var bar_margin := maxf(radius, 90.0 if is_boss else 48.0)

	for shift in _wrap(pos, bar_margin):
		var c := _cell(pos + shift) + Vector2i(0, -top_offset)
		if is_boss:
			_draw_boss_bar(c, hp, max_hp, flash > 0.0, kind == "queen")
		else:
			_draw_pip_row(c, hp, max_hp, flash > 0.0)


func _draw_pip_row(center: Vector2i, hp: int, max_hp: int, flashing: bool) -> void:
	var pip_w := 3
	var pip_h := 2
	var gap := 1
	var inner_w := max_hp * pip_w + (max_hp - 1) * gap
	var x0 := center.x - inner_w / 2
	var y0 := center.y - 1
	# 1-px dark frame behind all pips so they stay razor-sharp on bright ice.
	_px(Vector2i(x0 - 1, y0 - 1), OUTLINE, inner_w + 2, pip_h + 2)
	var ratio := float(hp) / float(max_hp)
	var fill_col := Color("5be896") if ratio > 0.6 else (Color("ffbe3b") if ratio > 0.3 else Color("ff4c58"))
	if flashing:
		fill_col = FLASH_FILL
	var hi_col := fill_col.lerp(Color.WHITE, 0.45)
	for i in max_hp:
		var px := x0 + i * (pip_w + gap)
		if i < hp:
			_px(Vector2i(px, y0), fill_col, pip_w, pip_h)
			_px(Vector2i(px, y0), hi_col, pip_w - 1, 1)
		else:
			_px(Vector2i(px, y0), HP_EMPTY, pip_w, pip_h)


func _draw_boss_bar(center: Vector2i, hp: int, max_hp: int, flashing: bool, regal: bool) -> void:
	var phase := _queen_phase(hp, max_hp)
	var fill_col: Color = FLASH_FILL if flashing else QUEEN_PHASE_CHROMA[phase]
	var hi_col: Color = Color.WHITE if flashing else QUEEN_PHASE_LIGHT[phase]
	var trim := GOLD if regal else Color("a8bdc4")

	# For moderate boss HP (<= 12), show crisp individual pips inside a royal golden frame.
	if max_hp <= 12:
		var pip_w := 3
		var gap := 1
		var inner_w := max_hp * pip_w + (max_hp - 1) * gap
		var x0 := center.x - inner_w / 2
		var y0 := center.y - 2
		_px(Vector2i(x0 - 2, y0 - 2), OUTLINE, inner_w + 4, 7)
		_px(Vector2i(x0 - 1, y0 - 1), trim, inner_w + 2, 5)
		_px(Vector2i(x0, y0), HP_BG, inner_w, 3)
		for i in max_hp:
			var px := x0 + i * (pip_w + gap)
			if i < hp:
				_px(Vector2i(px, y0), fill_col, pip_w, 3)
				_px(Vector2i(px, y0), hi_col, pip_w, 1)
			else:
				_px(Vector2i(px, y0), HP_EMPTY, pip_w, 3)
		if regal:
			_draw_crown_pip(Vector2i(x0 - 4, y0 + 1), trim, hi_col)
		return

	# For high boss HP (> 12), draw a 40-px royal segmented bar with 1/3 and 2/3 phase notches.
	var inner_w := 40
	var x0 := center.x - inner_w / 2
	var y0 := center.y - 2
	_px(Vector2i(x0 - 2, y0 - 2), OUTLINE, inner_w + 4, 7)
	_px(Vector2i(x0 - 1, y0 - 1), trim, inner_w + 2, 5)
	_px(Vector2i(x0, y0), HP_BG, inner_w, 3)
	var filled := clampi(ceili(float(hp) / float(max_hp) * float(inner_w)), 0, inner_w) if hp > 0 else 0
	if filled > 0:
		_px(Vector2i(x0, y0), fill_col, filled, 3)
		_px(Vector2i(x0, y0), hi_col, filled, 1)
	# Phase threshold dividers at 33% and 66%.
	for frac: float in [1.0 / 3.0, 2.0 / 3.0]:
		var nx := x0 + roundi(float(inner_w) * frac)
		_px(Vector2i(nx, y0 - 1), OUTLINE, 1, 5)
	if regal:
		_draw_crown_pip(Vector2i(x0 - 4, y0 + 1), trim, hi_col)


func _draw_crown_pip(at: Vector2i, gold: Color, gem: Color) -> void:
	_px(at + Vector2i(-2, -2), OUTLINE, 5, 5)
	_px(at + Vector2i(-1, 0), gold, 3, 2)
	_px(at + Vector2i(-1, -1), gold, 1, 1)
	_px(at + Vector2i(0, -1), gem, 1, 1)
	_px(at + Vector2i(1, -1), gold, 1, 1)


# --- Hostile Projectiles (hazards) ----------------------------------------------

func _draw_hazard(h: Dictionary) -> void:
	var pos: Vector2 = Maps.wrap_pos(h.get("pos", Vector2.ZERO))
	var vel: Vector2 = h.get("vel", Vector2.ZERO)
	var radius: float = maxf(4.0, float(h.get("radius", 10.0)))
	var tier := 0 if radius <= 11.5 else (1 if radius <= 18.0 else 2)
	var sheet: Dictionary = _hazards[tier]
	var fw: int = sheet.w
	var fh: int = sheet.h
	var pivot: Vector2i = sheet.pivot
	var phase_off := roundi(pos.x * 0.03 + pos.y * 0.05)
	var frame := posmod(floori(_elapsed * 16.0) + phase_off, sheet.frames)
	var src := Rect2(frame * fw, 0, fw, fh)
	var moving := vel.length_squared() > 4.0
	var back := -vel.normalized() if moving else Vector2.ZERO
	var margin := radius + 36.0

	for shift in _wrap(pos, margin):
		var p := pos + shift
		var c := _cell(p)
		if h.get("arm", 0.0) > 0.0:
			_ring(p, radius + U, 1, Color("ff4865"))
			_spark(p, GOLD, 1)
			continue
		if h.get("kind") == "lance":
			_line(p, p + back * 41, Color("f62d74"))
			_line(p, p + back * 23, PALE)
		# Crisp stepped comet tail behind moving projectiles.
		if moving:
			var steps := 3 if tier >= 1 else 2
			for i in range(steps, 0, -1):
				var dist := float(i) * (2.6 + float(tier) * 0.8)
				var q := c + Vector2i((back * dist).round())
				var tail_col := Color("d91e5b") if i == steps else (Color("ff6933") if i == 2 else Color("ffd05c"))
				var sz := 2 if (i == 1 and tier >= 1) else 1
				if sz == 2:
					_px(q - Vector2i(1, 1), OUTLINE, 4, 4)
					_px(q, tail_col, 2, 2)
				else:
					_px(q - Vector2i(1, 0), OUTLINE, 3, 1)
					_px(q - Vector2i(0, 1), OUTLINE, 1, 3)
					_px(q, tail_col)
		var top_left := Vector2(c - pivot) * U
		draw_texture_rect_region(sheet.tex, Rect2(top_left, Vector2(fw, fh) * U), src)


# --- Helpers & pixel primitives -------------------------------------------------

static func _queen_phase(hp: int, max_hp: int) -> int:
	if max_hp <= 0:
		return 0
	var ratio := float(hp) / float(max_hp)
	if ratio <= 0.33:
		return 2
	if ratio <= 0.66:
		return 1
	return 0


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


func _line(a: Vector2, b: Vector2, c: Color, step := 1) -> void:
	var cells := _line_cells(_cell(a), _cell(b))
	for i in range(0, cells.size(), step):
		_px(cells[i], c)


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
		var xo := floori(sqrt(maxf(0.0, outer * outer - dy * dy)))
		var xi := -1
		if inner >= absf(dy):
			xi = floori(sqrt(maxf(0.0, inner * inner - dy * dy)))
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
	return dashes == 0 or fposmod((angle - turn) * dashes / TAU, 1.0) < 0.55


func _disc(center: Vector2, radius: float, c: Color, density := -1) -> void:
	var o := _cell(center)
	var r := radius / U
	var top := floori(r)
	for dy in range(-top, top + 1):
		var xo := floori(sqrt(maxf(0.0, r * r - dy * dy)))
		var q := o + Vector2i(-xo, dy)
		if density < 0:
			_px(q, c, 2 * xo + 1)
		else:
			draw_texture_rect_region(_dither[density], Rect2(Vector2(q) * U, Vector2(2 * xo + 1, 1) * U),
					Rect2(Vector2(q), Vector2(2 * xo + 1, 1)), c)


func _spark(p: Vector2, c: Color, arm: int, core := PALE) -> void:
	var o := _cell(p)
	_px(o - Vector2i(arm, 0), c, 2 * arm + 1)
	_px(o - Vector2i(0, arm), c, 1, 2 * arm + 1)
	_px(o, core)

static func _wrap(p: Vector2, margin: float) -> Array[Vector2]:
	var offsets: Array[Vector2] = [Vector2.ZERO]
	if p.x < margin or p.x > Maps.WIDTH - margin:
		offsets.append(Vector2(Maps.WIDTH if p.x < margin else -Maps.WIDTH, 0.0))
	if p.y < margin or p.y > Maps.HEIGHT - margin:
		var dy := Vector2(0.0, Maps.HEIGHT if p.y < margin else -Maps.HEIGHT)
		for i in offsets.size():
			offsets.append(offsets[i] + dy)
	return offsets
