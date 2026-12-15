extends Control

## Pixel kit for the menus and the match overlay. Nodes stay 1600×900 in size and
## receive input in those units, but they draw on the 480×270 interface grid:
## call px_space() at the start of _draw and use whole pixel coordinates.
const VIEW := Rect2(0, 0, 1600, 900)
const GRID := Vector2i(480, 270)
## Scale from 960×540 baked UI textures onto the 480×270 logical UI grid.
const ART_SCALE := 0.5
## Arena units per interface pixel.
const PX := 1600.0 / 480.0
const GOLD := Color("ffd783")
const PALE := Color("fff0cd")
const TEXT := Color("f3f6ef")
const MUTED := Color("b0c5bd")
const DARK := Color("07181b")
const EDGE := Color("53726a")
const HINT := Color("8bdec3")
const FINE := Color("659388")
const RED := Color("ff9883")
const INK := Color("030b0d")
const PANEL := Color("0a2226")
const RAISED := Color("163a37")
const BRONZE := Color("8a6128")
const CLEAR := Color(0, 0, 0, 0)
const SLOT := [Color("72dbff"), Color("ff8169"), Color("b5ed7c"), Color("e7a7ff")]
const TEAMS := [Color("5ec4ff"), Color("ff7466")]
const TEAM_NAMES := ["Azul", "Rubro"]
const MEDAL_COLORS := {
	"bronze": Color("d58b4e"), "gold": Color("ffd783"),
	"diamond": Color("79f0ff"), "master": Color("e996ff"),
}
const PadStyle := preload("res://controls/pad_style.gd")
const HEROES := preload("res://sim/rules.gd").ROSTER
const HERO := {
	"mizu": ["Mizu", "Corte do Eco", "Avança e corta. A sombra repete o golpe.", Color("84baff")],
	"storm": ["Storm Dragon", "Descarga", "Eletrifica a área ao redor do corpo.", Color("65ecff")],
	"kazan": ["Kazan", "Salto da Fênix", "Avança em chamas, explode brasas e quebra âmbar.", Color("ff9248")],
	"nyx": ["Nyx", "Fenda Astral", "Teleporta na mira, estilhaça flechas e fere rivais.", Color("c98bff")],
}
const LOCAL_MODES := ["versus", "last", "headhunter", "team_deathmatch", "warlord"]
const MODES := {
	"versus": "Versus", "last": "Última Flecha", "headhunter": "Caçada",
	"team_deathmatch": "Equipes", "warlord": "Cálice", "campaign": "Campanha",
	"dark_world": "Mundo das Fendas", "trials": "Provas",
}
const MODE_INFO := {
	"versus": "Três flechas por arqueiro. Sobreviva para marcar.",
	"last": "Uma flecha por arqueiro. Sem baús. Recupere cada disparo.",
	"headhunter": "Abates valem +1 e suicídio -1. Vença pela meta ou pelo tempo.",
	"team_deathmatch": "Azul contra Rubro. Fique 1 s sobre o aliado caído para revivê-lo.",
	"warlord": "Domine o altar do Cálice por 2,25 s ou elimine todos os rivais.",
	"trials": "Destrua todos os alvos o mais rápido possível com flechas limitadas.",
}
const Landscape := preload("res://render/landscape.gd")
const MAPS := {
	"moss": "Ruínas do Musgo", "totem": "Templo do Totem", "canopy": "Copas Altas",
	"falls": "Cachoeira Sagrada", "roots": "Raízes Antigas", "ice": "Fortaleza de Gelo",
	"forge": "Forja das Engrenagens", "court": "Corte das Sombras",
	"moon": "Observatório Lunar", "vessel": "Navio dos Ventos",
	"abyss": "Abismo do Cataclismo",
	"rift1": "Ponte da Fenda",
}
## Layouts of an arena with several, named in the scoreboard caption.
const LEVEL_NAMES := {
	"moss": "Ruínas centrais", "moss_grove": "Bosque das molas",
	"moss_shrine": "Altar do pêndulo", "moss_vault": "Abóbada musgosa",
	"totem": "Salão do totem", "totem_altar": "Altar alternável",
	"totem_pillars": "Pilares gêmeos", "totem_sanctum": "Santuário oculto",
	"canopy": "Galhos altos", "canopy_breeze": "Brisa das copas",
	"canopy_nest": "Ninho elevado", "canopy_gale": "Vendaval da copa",
	"falls": "Queda sagrada", "falls_basin": "Bacia de lama",
	"falls_sluice": "Comporta esmagadora", "falls_cascade": "Cascata em circuito",
	"roots": "Nó das raízes", "roots_hollow": "Oco dos sensores",
	"roots_briar": "Espinhos antigos", "roots_depths": "Profundezas úmidas",
	"ice_hall": "Salão congelado", "ice_cave": "Caverna de geleira", "ice_chapel": "Capela sem telhado",
	"ice_wall": "Topo da muralha", "ice_mine": "Mina de cristais", "ice_night": "Vale do aqueduto",
	"ice_storm": "Aqueduto na nevasca",
	"forge_anvil": "Bigorna ardente", "forge_foundry": "Fundição alternada",
	"forge_smelter": "Fornalha de lava", "forge_crucible": "Cadinho das engrenagens",
	"court_nave": "Nave das sombras", "court_bellfry": "Campanário escuro",
	"court_cloister": "Claustro velado", "court_throne": "Salão do trono",
	"moon_orrery": "Planetário lunar", "moon_prism": "Salão dos prismas",
	"moon_zenith": "Zênite orbital", "moon_eclipse": "Câmara do eclipse",
	"vessel_deck": "Convés dos ventos", "vessel_mast": "Mastro da tormenta",
	"vessel_hold": "Porão giratório", "vessel_gale": "Proa do furacão",
	"abyss": "Cataclismo procedural",
}
static var _card_cache: Dictionary = {}


static func map_title(id: String) -> String:
	if MAPS.has(id):
		return MAPS[id]
	var prefix := id.split("_")[0]
	if MAPS.has(prefix):
		return MAPS[prefix]
	return id


static func _theme_id(id: String) -> String:
	if BACKDROPS.has(id):
		return id
	if id.begins_with("ice"):
		return "ice"
	var mapped: String = Landscape.THEMES.get(id, id)
	if mapped.begins_with("ice"):
		return "ice"
	return mapped


static func backdrop_for(id: String) -> Texture2D:
	var key := _theme_id(id)
	if BACKDROPS.has(key):
		return BACKDROPS[key]
	if key in Landscape.PROCEDURAL_THEMES:
		return Landscape.procedural_backdrop(key)
	return BACKDROPS.moss


static func card_for(id: String) -> Texture2D:
	var key := _theme_id(id)
	if MAP_CARDS.has(key):
		return MAP_CARDS[key]
	if _card_cache.has(key):
		return _card_cache[key]
	var bg := backdrop_for(key).get_image()
	var card := bg.duplicate()
	card.resize(320, 156, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(card)
	_card_cache[key] = tex
	return tex
## Interface art baked by tools/pixel_ui.py at its final pixel size.
## Arena pictures: backdrop and platforms from the game's own art.
const BACKDROPS := {
	"moss": preload("res://art/ui/px/map_moss.png"),
	"totem": preload("res://art/ui/px/map_totem.png"),
	"canopy": preload("res://art/ui/px/map_canopy.png"),
	"falls": preload("res://art/ui/px/map_falls.png"),
	"roots": preload("res://art/ui/px/map_roots.png"),
	"ice": preload("res://art/ui/px/map_ice.png"),
	"forge": preload("res://art/ui/px/map_forge.png"),
	"court": preload("res://art/ui/px/map_court.png"),
	"moon": preload("res://art/ui/px/map_moon.png"),
	"vessel": preload("res://art/ui/px/map_vessel.png"),
	"abyss": preload("res://art/ui/px/map_abyss.png"),
}
## Whole arena at 480×270, kept under its old name for tools/poses.gd.
const MAP_IMAGES := BACKDROPS
## The same arena at a third of the size, cropped to its playable rows.
const MAP_CARDS := {
	"moss": preload("res://art/ui/px/card_moss.png"),
	"totem": preload("res://art/ui/px/card_totem.png"),
	"canopy": preload("res://art/ui/px/card_canopy.png"),
	"falls": preload("res://art/ui/px/card_falls.png"),
	"roots": preload("res://art/ui/px/card_roots.png"),
	"ice": preload("res://art/ui/px/card_ice.png"),
	"forge": preload("res://art/ui/px/card_forge.png"),
	"court": preload("res://art/ui/px/card_court.png"),
	"moon": preload("res://art/ui/px/card_moon.png"),
	"vessel": preload("res://art/ui/px/card_vessel.png"),
	"abyss": preload("res://art/ui/px/card_abyss.png"),
}
const FACES := {
	"mizu": [preload("res://art/hd/ui/px/mizu_card.png"), preload("res://art/hd/ui/px/mizu_row.png")],
	"storm": [preload("res://art/hd/ui/px/storm_card.png"), preload("res://art/hd/ui/px/storm_row.png")],
	"kazan": [preload("res://art/ui/px/kazan_card.png"), preload("res://art/ui/px/kazan_row.png")],
	"nyx": [preload("res://art/ui/px/nyx_card.png"), preload("res://art/ui/px/nyx_row.png")],
}
const LOGO := preload("res://art/ui/px/logo.png")
const LOGO_SMALL := preload("res://art/ui/px/logo_small.png")
const KEY_ART := preload("res://art/ui/px/title.png")
## Ark Pixel 10 px: one design pixel per interface pixel at size 10.
const FONT := preload("res://art/fonts/ArkPixel-10px.ttf")
const SIZE := 10
const LINE := 11
## Micro 5 at 11 px: 5 px capitals for labels inside the arena.
const TINY := preload("res://art/fonts/Micro5-Regular.ttf")
const TINY_SIZE := 11
const SANS := FONT
const BOLD := FONT
const SERIF := FONT
const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const CENTER := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const AROUND := [Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(-1, 0),
		Vector2(1, 0), Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1)]


## Drawing commands after this use interface pixels.
func px_space() -> void:
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * PX)


func unit_space() -> void:
	draw_set_transform(Vector2.ZERO)


## A rectangle given in interface pixels, in the 1600×900 units used by input.
static func to_units(r: Rect2) -> Rect2:
	return Rect2(r.position * PX, r.size * PX)


static func measure(value: String, scale := 1) -> int:
	return int(FONT.get_string_size(value, LEFT, -1, SIZE * scale).x)


static func measure_tiny(value: String) -> int:
	return int(TINY.get_string_size(value, LEFT, -1, TINY_SIZE).x)


## Text on whole pixels. `x` is the left edge, the centre or the right edge
## according to `align`. `ink` draws a one pixel outline, `shadow` a drop shadow.
func write(value: String, x: float, baseline: float, color := TEXT, scale := 1, align := LEFT,
		ink := CLEAR, shadow := CLEAR) -> void:
	_text(FONT, SIZE * scale, measure(value, scale), value, x, baseline, color, align, ink, shadow)


## Small label in Micro 5 for the arena overlay.
func tiny(value: String, x: float, baseline: float, color := TEXT, align := LEFT, ink := CLEAR) -> void:
	_text(TINY, TINY_SIZE, measure_tiny(value), value, x, baseline, color, align, ink, CLEAR)


func _text(font: Font, size: int, width: int, value: String, x: float, baseline: float, color: Color,
		align: HorizontalAlignment, ink: Color, shadow: Color) -> void:
	var left := x
	if align != LEFT:
		left -= width * (.5 if align == CENTER else 1.0)
	var at := Vector2(roundf(left), roundf(baseline))
	if ink.a > 0:
		for offset: Vector2 in AROUND:
			draw_string(font, at + offset, value, LEFT, -1, size, ink)
	elif shadow.a > 0:
		draw_string(font, at + Vector2(0, 1), value, LEFT, -1, size, shadow)
		draw_string(font, at + Vector2(1, 1), value, LEFT, -1, size, shadow)
	draw_string(font, at, value, LEFT, -1, size, color)


## Greedy word wrap for the pixel font.
static func wrap_text(value: String, width: int, scale := 1) -> PackedStringArray:
	var lines := PackedStringArray()
	var line := ""
	for word in value.split(" ", false):
		var next := word if line.is_empty() else line + " " + word
		if line and measure(next, scale) > width:
			lines.append(line)
			line = word
		else:
			line = next
	if line:
		lines.append(line)
	return lines


## Writes wrapped text and returns the baseline after the last line.
func paragraph(value: String, x: float, baseline: float, width: int, color := TEXT, step := LINE) -> float:
	for line in wrap_text(value, width):
		write(line, x, baseline, color)
		baseline += step
	return baseline


func fill(x: float, y: float, w: float, h: float, color: Color) -> void:
	draw_rect(Rect2(roundf(x), roundf(y), roundf(w), roundf(h)), color)


## Panel with a one pixel border and cut corners. `step` 2 adds a second stair.
func box(r: Rect2, inside: Color, edge: Color, step := 1, glow := CLEAR) -> void:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	fill(x + 1, y + 1, w - 2, h - 2, inside)
	if step > 1:
		for corner: Vector2 in [Vector2(x + 1, y + 1), Vector2(x + w - 2, y + 1),
				Vector2(x + 1, y + h - 2), Vector2(x + w - 2, y + h - 2)]:
			draw_rect(Rect2(corner, Vector2.ONE), edge)
	if edge.a > 0:
		fill(x + step, y, w - 2 * step, 1, edge)
		fill(x + step, y + h - 1, w - 2 * step, 1, edge)
		fill(x, y + step, 1, h - 2 * step, edge)
		fill(x + w - 1, y + step, 1, h - 2 * step, edge)
	if glow.a > 0:
		fill(x + 2, y + 1, w - 4, 1, glow)


## Pixel diamond, the gem used for markers and the power indicator.
func gem(c: Vector2, radius: int, color: Color, hollow := false) -> void:
	var x := roundf(c.x)
	var y := roundf(c.y)
	for dy in range(-radius, radius + 1):
		var half := radius - absi(dy)
		if hollow and half > 0:
			fill(x - half, y + dy, 1, 1, color)
			fill(x + half, y + dy, 1, 1, color)
		else:
			fill(x - half, y + dy, 2 * half + 1, 1, color)


static func _span(radius: int, dy: int) -> int:
	return floori(sqrt(maxf(0.0, (radius + .5) * (radius + .5) - dy * dy)))


func disc(c: Vector2, radius: int, color: Color) -> void:
	for dy in range(-radius, radius + 1):
		var half := _span(radius, dy)
		fill(roundf(c.x) - half, roundf(c.y) + dy, 2 * half + 1, 1, color)


func ring(c: Vector2, radius: int, color: Color) -> void:
	for dy in range(-radius, radius + 1):
		var outer := _span(radius, dy)
		var inner := _span(radius - 1, dy) if absi(dy) < radius else -1
		var left := roundf(c.x) - outer
		var y := roundf(c.y) + dy
		if inner < 0:
			fill(left, y, 2 * outer + 1, 1, color)
		else:
			fill(left, y, outer - inner, 1, color)
			fill(roundf(c.x) + inner + 1, y, outer - inner, 1, color)


## Small hand drawn icon. Rows use "#" for ink and any other character for gaps.
func bitmap(rows: Array, at: Vector2, color: Color, flip := false) -> void:
	var x0 := roundf(at.x)
	var y0 := roundf(at.y)
	for y in rows.size():
		var row: String = rows[y]
		var start := -1
		for x in row.length() + 1:
			var on := x < row.length() and row[x] == "#"
			if on and start < 0:
				start = x
			elif not on and start >= 0:
				var from := row.length() - x if flip else start
				fill(x0 + from, y0 + y, x - start, 1, color)
				start = -1


static var _rims := {}


## The one pixel ring around a bitmap, as bitmap rows offset by (-1, -1).
static func rim(rows: Array) -> Array:
	var key := "|".join(rows)
	if not _rims.has(key):
		var h := rows.size()
		var w: int = rows[0].length()
		var out := []
		for y in h + 2:
			var line := ""
			for x in w + 2:
				var hit := false
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var sy: int = y - 1 + dy
						var sx: int = x - 1 + dx
						if sy >= 0 and sy < h and sx >= 0 and sx < w and rows[sy][sx] == "#":
							hit = true
				line += "#" if hit else "."
			out.append(line)
		_rims[key] = out
	return _rims[key]


## Bitmap with a dark outline, like the arena sprites.
func inked(rows: Array, at: Vector2, color: Color, ink := INK) -> void:
	bitmap(rim(rows), at - Vector2.ONE, ink)
	bitmap(rows, at, color)


const CHEVRON := ["#..", "##.", "###", "##.", "#.."]


## Filled triangle pointing left or right, centred on `at`.
func chevron(at: Vector2, right: bool, color: Color) -> void:
	bitmap(CHEVRON, at - Vector2(1, 2), color, not right)


## Horizontal rule with gems, for dialogs and headings.
func divider(cx: float, y: float, half: int, color := GOLD) -> void:
	fill(cx - half, y, half - 5, 1, Color(color, .55))
	fill(cx + 6, y, half - 5, 1, Color(color, .55))
	gem(Vector2(cx - half - 2, y), 1, color)
	gem(Vector2(cx + half + 2, y), 1, color)
	gem(Vector2(cx, y), 3, color, true)
	gem(Vector2(cx, y), 1, color)


## Draws a baked 960×540 UI pixel-art texture onto the 480×270 logical UI grid.
func art(tex: Texture2D, at: Vector2, tint := Color.WHITE) -> void:
	draw_texture_rect(tex, Rect2(at.round(), tex.get_size() * ART_SCALE), false, tint)


## Portraits have a fixed footprint regardless of atlas density.
func face(hero: String, at: Vector2, small := false, tint := Color.WHITE) -> void:
	var size := Vector2.ONE * (16 if small else 26)
	draw_texture_rect(FACES[hero][1 if small else 0], Rect2(at.round(), size), false, tint)


# Controller glyphs. PlayStation shapes are drawn by hand so they stay legible
# without a symbol font. All positions are normalized SDL button names.
const PS_COLORS := {"a": Color("80bbff"), "b": Color("ff8076"), "x": Color("ffa3db"), "y": Color("62efd4")}
const XB_COLORS := {"a": Color("92e97d"), "b": Color("ff786b"), "x": Color("67bdff"), "y": Color("ffdb5c")}
const PS_SHAPES := {
	"a": ["##.....##", ".##...##.", "..##.##..", "...###...", "....#....", "...###...", "..##.##..", ".##...##.", "##.....##"],
	"b": ["...###...", ".##...##.", ".#.....#.", "#.......#", "#.......#", "#.......#", ".#.....#.", ".##...##.", "...###..."],
	"x": ["#########", "#.......#", "#.......#", "#.......#", "#.......#", "#.......#", "#.......#", "#.......#", "#########"],
	"y": ["....#....", "...###...", "...#.#...", "..##.##..", "..#...#..", ".##...##.", ".#.....#.", "##.....##", "#########"],
}
const DPAD := ["...###...", "...###...", "...###...", "#########", "#########", "#########", "...###...", "...###...", "...###..."]
const MENU := ["#####", ".....", "#####", ".....", "#####"]
const SHARE := ["#.#.#", "#.#.#", ".###.", "..#.."]
const VIEW_ICON := ["###..", "#.###", "###.#", "..#.#", "..###"]
const SHOULDERS := ["lb", "rb", "lt", "rt"]
const GLYPH_BG := Color("09151f")
const GLYPH_EDGE := Color("8aa6aa")


static func glyph_width(key: String) -> int:
	return 17 if key in SHOULDERS else 13


## A controller button centred on `c`, 13 px round or 17×11 for shoulders.
func pad_glyph(key: String, c: Vector2, family: String, alpha := 1.0) -> void:
	var ps := family == "ps"
	var bg := Color(GLYPH_BG, alpha)
	var fg := Color(TEXT, alpha)
	var edge := Color(GLYPH_EDGE, alpha)
	c = c.round()
	if key in SHOULDERS:
		box(Rect2(c - Vector2(8, 5), Vector2(17, 11)), bg, edge)
		if key in ["lt", "rt"]:
			fill(c.x - 5, c.y - 3, 11, 1, Color(edge, alpha * .7))
		write(PadStyle.label(key, family), c.x + 1, c.y + 4, fg, 1, CENTER)
		return
	disc(c, 6, bg)
	ring(c, 6, edge)
	if key in PS_COLORS:
		var tint := Color(PS_COLORS[key] if ps else XB_COLORS[key], alpha)
		if ps:
			bitmap(PS_SHAPES[key], c - Vector2(4, 4), tint)
		else:
			write(key.to_upper(), c.x + 1, c.y + 4, tint, 1, CENTER)
	elif key == "dpad":
		bitmap(DPAD, c - Vector2(4, 4), fg)
	elif key == "menu":
		bitmap(MENU, c - Vector2(2, 2), fg)
	elif key == "select":
		bitmap(SHARE if ps else VIEW_ICON, c - Vector2(2, 2), fg)
	else:
		write(PadStyle.label(key, family), c.x + 1, c.y + 4, fg, 1, CENTER)


static func hints_width(pairs: Array) -> int:
	var width := -8
	for pair: Array in pairs:
		width += glyph_width(pair[0]) + (3 + measure(pair[1]) if pair[1] else 0) + 8
	return width


## Row of controller glyphs and captions on `baseline`. Returns the width.
func hints(pairs: Array, x: float, baseline: float, family: String, align := RIGHT, color := TEXT,
		ink := CLEAR) -> int:
	var width := hints_width(pairs)
	if align == RIGHT:
		x -= width
	elif align == CENTER:
		x -= roundf(width * .5)
	for pair: Array in pairs:
		var w := glyph_width(pair[0])
		pad_glyph(pair[0], Vector2(x + (w - 1) * .5, baseline - 4), family)
		x += w
		if pair[1]:
			write(pair[1], x + 3, baseline, color, 1, LEFT, ink)
			x += 3 + measure(pair[1])
		x += 8
	return width


static func keycap_width(key: String, caption: String) -> int:
	return maxi(13, measure(key) + 6) + 3 + measure(caption)


## Keyboard key with its caption. Returns the x after the pair.
func keycap(x: float, baseline: float, key: String, caption: String, bright := false, ink := CLEAR) -> float:
	var w := maxi(13, measure(key) + 6)
	box(Rect2(x, baseline - 9, w, 12), Color("0b2025"), GOLD if bright else EDGE)
	write(key, x + w * .5, baseline, GOLD if bright else PALE, 1, CENTER)
	write(caption, x + w + 3, baseline, PALE if bright or ink.a > 0 else MUTED, 1, LEFT, ink)
	return x + w + 3 + measure(caption) + 9


# Unit-space helpers kept for tools that draw directly on the 1600×900 canvas.
# They convert to the pixel grid and leave the transform as they found it.
static func _scale(px: float) -> int:
	return 1 if px < 40 else 2 if px < 90 else 4


func label(value: String, x: float, baseline: float, px: int, color := TEXT, _font: Font = SANS,
		width := -1.0, align := LEFT, shadow := false) -> void:
	px_space()
	var at := x / PX
	if align != LEFT and width > 0:
		at += width / PX * (.5 if align == CENTER else 1.0)
	write(value, at, baseline / PX, color, _scale(px), align, CLEAR, INK if shadow else CLEAR)
	unit_space()


func center_text(value: String, x: float, baseline: float, px: int, color := TEXT, _font: Font = BOLD,
		_width := 720.0, shadow := false) -> void:
	px_space()
	write(value, x / PX, baseline / PX, color, _scale(px), CENTER, CLEAR, INK if shadow else CLEAR)
	unit_space()


func diamond(at: Vector2, radius: float, color: Color, outline := false) -> void:
	px_space()
	gem(at / PX, maxi(1, roundi(radius / PX)), color, outline)
	unit_space()


func strip(r: Rect2, inside: Color, stroke: Color, _cut := 8.0, _weight := 1.5) -> void:
	px_space()
	box(Rect2(r.position / PX, r.size / PX), inside, stroke)
	unit_space()


func ornament(x: float, y: float, width: float, color := GOLD) -> void:
	px_space()
	divider(x / PX, y / PX, roundi(width * .5 / PX), color)
	unit_space()


func arrow_tip(at: Vector2, right: bool, color: Color, _radius := 8.0) -> void:
	px_space()
	chevron(at / PX, right, color)
	unit_space()


## Flat fill in the average colour. The pixel style avoids gradients.
func gradient(r: Rect2, top: Color, bottom: Color, _horizontal := false) -> void:
	draw_rect(r, top.lerp(bottom, .5))


func portrait(hero: String, r: Rect2, tint := Color.WHITE) -> void:
	draw_texture_rect(FACES[hero][0], r, false, tint)


func key_cap(x: float, y: float, key: String, caption: String, bright := false) -> float:
	px_space()
	var next := keycap(x / PX, y / PX, key, caption, bright)
	unit_space()
	return next * PX


func icon_width(key: String, _radius := 16.0) -> float:
	return glyph_width(key) * PX


func pad_icon(key: String, p: Vector2, family: String, _r := 16.0, alpha := 1.0) -> void:
	px_space()
	pad_glyph(key, p / PX, family, alpha)
	unit_space()


func pad_hints(pairs: Array, x: float, y: float, family: String, align := RIGHT, _px := 20) -> void:
	px_space()
	hints(pairs, x / PX, y / PX, family, align, TEXT, INK)
	unit_space()
