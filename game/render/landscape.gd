extends Node2D

## Each arena is two pixel layers on the 960x540 grid of the world: a converted
## backdrop (art/bg_px) and the platforms stitched once from the arena atlas
## (art/tex) by their neighbours. tools/pixel_arenas.py bakes both. Collision
## comes only from sim/maps.gd; painted detail never changes it.
## The ice fortress is painted ahead per layout (tools/pixel_ice.py, art/ice):
## a backdrop, the stone and smooth ice, and the cracked ice drawn cell by cell
## so a broken cell simply stops being drawn.
const PixelScreen := preload("res://render/pixel_screen.gd")
const GRID := preload("res://sim/maps.gd")
const BACKDROPS := {
	"moss": preload("res://art/hd/bg_px/moss.png"),
	"totem": preload("res://art/hd/bg_px/totem.png"),
	"canopy": preload("res://art/hd/bg_px/canopy.png"),
	"falls": preload("res://art/hd/bg_px/falls.png"),
	"roots": preload("res://art/hd/bg_px/roots.png"),
	"forge": preload("res://art/hd/bg_px/forge.png"),
	"court": preload("res://art/hd/bg_px/court.png"),
	"moon": preload("res://art/hd/bg_px/moon.png"),
	"vessel": preload("res://art/hd/bg_px/vessel.png"),
	"abyss": preload("res://art/hd/bg_px/abyss.png"),
}
const ICE := {
	"ice_hall": [preload("res://art/hd/ice/ice_hall_bg.png"), preload("res://art/hd/ice/ice_hall_blocks.png"), null],
	"ice_cave": [preload("res://art/hd/ice/ice_cave_bg.png"), preload("res://art/hd/ice/ice_cave_blocks.png"),
			preload("res://art/hd/ice/ice_cave_cracks.png")],
	"ice_chapel": [preload("res://art/hd/ice/ice_chapel_bg.png"), preload("res://art/hd/ice/ice_chapel_blocks.png"), null],
	"ice_wall": [preload("res://art/hd/ice/ice_wall_bg.png"), preload("res://art/hd/ice/ice_wall_blocks.png"), null],
	"ice_mine": [preload("res://art/hd/ice/ice_mine_bg.png"), preload("res://art/hd/ice/ice_mine_blocks.png"),
			preload("res://art/hd/ice/ice_mine_cracks.png")],
	"ice_night": [preload("res://art/hd/ice/ice_night_bg.png"), preload("res://art/hd/ice/ice_night_blocks.png"), null],
	"ice_storm": [preload("res://art/hd/ice/ice_storm_bg.png"), preload("res://art/hd/ice/ice_storm_blocks.png"), null],
}
# Imported as Image: tiles, tufts, hangings and props, laid out as below.
const ATLASES := {
	"moss": preload("res://art/hd/tex/moss.png"),
	"totem": preload("res://art/hd/tex/totem.png"),
	"canopy": preload("res://art/hd/tex/canopy.png"),
	"falls": preload("res://art/hd/tex/falls.png"),
	"roots": preload("res://art/hd/tex/roots.png"),
	"forge": preload("res://art/hd/tex/forge.png"),
	"court": preload("res://art/hd/tex/court.png"),
	"moon": preload("res://art/hd/tex/moon.png"),
	"vessel": preload("res://art/hd/tex/vessel.png"),
	"abyss": preload("res://art/hd/tex/abyss.png"),
}
const THEMES := {
	"rift1": "moss", "rift2": "totem", "rift3": "canopy", "rift4": "falls", "rift5": "ice_wall",
	"moss_grove": "moss", "moss_shrine": "moss", "moss_vault": "moss",
	"totem_altar": "totem", "totem_pillars": "totem", "totem_sanctum": "totem",
	"canopy_breeze": "canopy", "canopy_nest": "canopy", "canopy_gale": "canopy",
	"falls_basin": "falls", "falls_sluice": "falls", "falls_cascade": "falls",
	"roots_hollow": "roots", "roots_briar": "roots", "roots_depths": "roots",
	"forge_anvil": "forge", "forge_foundry": "forge", "forge_smelter": "forge", "forge_crucible": "forge",
	"court_nave": "court", "court_bellfry": "court", "court_cloister": "court", "court_throne": "court",
	"moon_orrery": "moon", "moon_prism": "moon", "moon_zenith": "moon", "moon_eclipse": "moon",
	"vessel_deck": "vessel", "vessel_mast": "vessel", "vessel_hold": "vessel", "vessel_gale": "vessel",
	"abyss": "abyss",
}
const PROCEDURAL_THEMES := ["forge", "court", "moon", "vessel", "abyss"]
static var _proc_bg_cache: Dictionary = {}
static var _proc_atlas_cache: Dictionary = {}
const D := PixelScreen.DENSITY
const T := 30
## Wrapped pixels around the world, so camera shake never shows an edge.
const MARGIN := 6
const TUFT_Y := 120
const TUFT_H := 12
const HANG_Y := 132
const HANG_H := 32
const PROP_Y := 164
const PROP_H := 32
const LAMP := 0
const PLANT := 5
const FLAMES := 4
const FLAME_RATE := 7.0
## Lamps hang under wide open bottoms only in these arenas.
const LAMPS := ["totem", "canopy"]
const MAX_LAMPS := 4
const PLANTS := ["moss", "totem", "falls", "roots"]
const SHADE := Color(0, 0, 0, .42)

var arena_id := ""
var blocks: Array = []
var _grid: GRID
var _theme := ""
var _masonry: ImageTexture
var _bg := Sprite2D.new()
var _water := ShaderMaterial.new()
var _layer: ImageTexture
var _sheet: ImageTexture
var _lamps: Array[Vector2i] = []
var _frame := 0
## Painted layers of an ice layout, drawn wrapped instead of baked.
var _painted: Texture2D
var _cracks: Texture2D
var _broken := 0
var _custom_sig := 0


func _init() -> void:
	_water.shader = preload("res://render/depth.gdshader")
	_bg.show_behind_parent = true
	_bg.centered = false
	_bg.position = Vector2.ONE * -MARGIN * PixelScreen.UNIT
	_bg.scale = Vector2.ONE * PixelScreen.UNIT / PixelScreen.DENSITY
	add_child(_bg)


## Show a layout, given by its own id or by its arena. `broken` hides the
## cracked cells already gone, as in the simulation state.
func arrange(id: String, broken := 0, custom_cells: Array = []) -> void:
	var is_custom := not custom_cells.is_empty()
	if not is_custom:
		id = GRID.levels(id)[0] if GRID.ARENAS.has(id) or (not GRID.LAYOUTS.has(id) and id != "abyss") else id
	var sig := hash(custom_cells) if is_custom else 0
	if arena_id == id and _custom_sig == sig:
		if broken != _broken:
			_broken = broken
			if not is_custom:
				blocks = GRID.platforms(id, broken)
			queue_redraw()
		return
	arena_id = id
	_custom_sig = sig
	_theme = THEMES.get(id, id)
	_grid = GRID.new(id)
	if is_custom and custom_cells.size() == GRID.COLS * GRID.ROWS:
		var packed := PackedByteArray()
		packed.resize(custom_cells.size())
		for i in custom_cells.size():
			packed[i] = int(custom_cells[i])
		_grid.load_custom(id, packed, GRID.STARTS.get(id, GRID.STARTS.abyss))
	blocks = _grid.blocks if is_custom else (GRID.platforms(id, broken) if broken else _grid.blocks)
	_broken = broken
	_lamps.clear()
	if ICE.has(id):
		_bg.texture = ICE[id][0]
		_bg.material = null
		_painted = ICE[id][1]
		_cracks = ICE[id][2]
		_layer = null
		queue_redraw()
		return
	_painted = null
	_cracks = null
	if BACKDROPS.has(_theme):
		_bg.texture = BACKDROPS[_theme]
	elif _theme in PROCEDURAL_THEMES:
		_bg.texture = procedural_backdrop(_theme)
	else:
		_bg.texture = ICE[_theme][0] if ICE.has(_theme) else BACKDROPS.get(_theme, BACKDROPS.moss)
	_bg.material = _water if _theme == "falls" else null
	_water.set_shader_parameter("flow_time", 0.0)
	if not _grid.fragile.is_empty():
		_masonry = ImageTexture.create_from_image(_blast_tile())
	var sheet: Image
	if ATLASES.has(_theme):
		sheet = ATLASES[_theme]
	elif _theme in PROCEDURAL_THEMES:
		sheet = _procedural_atlas(_theme)
	else:
		sheet = ATLASES["falls" if ICE.has(_theme) else "moss"]
	if sheet.get_format() != Image.FORMAT_RGBA8:
		sheet = sheet.duplicate()
		sheet.convert(Image.FORMAT_RGBA8)
	_sheet = ImageTexture.create_from_image(sheet)
	_layer = ImageTexture.create_from_image(_wrap(_bake(sheet)))
	_frame = 0
	queue_redraw()


## Lamp flames step at a few frames per second. A clock held at zero freezes
## them and the falls, as when motion effects are off.
func set_flow_time(clock: float) -> void:
	if _theme == "falls":
		_water.set_shader_parameter("flow_time", clock)
	var frame := int(clock * FLAME_RATE)
	if frame != _frame and not _lamps.is_empty():
		_frame = frame
		queue_redraw()


func _draw() -> void:
	var unit := PixelScreen.UNIT
	if _painted != null:
		_draw_painted(unit)
		return
	if _layer == null:
		return
	draw_texture_rect(_layer, Rect2(Vector2.ONE * -MARGIN * unit, Vector2(_layer.get_size()) * unit / PixelScreen.DENSITY), false)
	# Keep the breakable tiles off the baked layer: replay can seek in either
	# direction without changing a single decorative pixel on the other tiles.
	for i in _grid.fragile.size():
		if not (_broken & (1 << i)):
			var cell := Vector2(_grid.fragile[i])
			draw_texture_rect(_masonry, Rect2(cell * T * unit, Vector2.ONE * T * unit), false)
	for i in _lamps.size():
		var slot := 1 + LAMP + posmod(_frame + i * 3, FLAMES)
		draw_texture_rect_region(_sheet, Rect2(Vector2(_lamps[i]) * unit, Vector2(T, PROP_H) * unit),
				Rect2(slot * T * D, PROP_Y * D, T * D, PROP_H * D))


func _draw_painted(unit: float) -> void:
	var world := Vector2(GRID.COLS, GRID.ROWS) * T
	# Wrapped copies only matter for the few pixels of margin around the world.
	for dy in [-world.y, 0.0, world.y]:
		for dx in [-world.x, 0.0, world.x]:
			draw_texture_rect(_painted, Rect2(Vector2(dx, dy) * unit, world * unit), false)
	if _cracks == null:
		return
	for i in _grid.fragile.size():
		if _broken & (1 << i):
			continue
		# The cell with its snow cap above and its icicles below.
		var region := Rect2(Vector2(_grid.fragile[i]) * T - Vector2(0, T), Vector2(T, 3 * T))
		region = region.intersection(Rect2(Vector2.ZERO, world))
		draw_texture_rect_region(_cracks, Rect2(region.position * unit, region.size * unit),
				Rect2(region.position * D, region.size * D))


func _solid(x: int, y: int) -> bool:
	var tile := _grid.cells[posmod(y, GRID.ROWS) * GRID.COLS + posmod(x, GRID.COLS)]
	return tile == GRID.STONE or tile == GRID.ICE


# Stitch the atlas onto the 960x540 grid: shadows, autotiled blocks by their
# four neighbours (wrapping like the simulation), then growth and props.
func _bake(sheet: Image) -> Image:
	var image := Image.create_empty(GRID.COLS * T * D, GRID.ROWS * T * D, false, Image.FORMAT_RGBA8)
	# Four flat steps of shadow under every open bottom.
	var shade := Image.create_empty(T, 4, false, Image.FORMAT_RGBA8)
	shade.fill_rect(Rect2i(0, 0, T, 1), Color(SHADE, SHADE.a))
	shade.fill_rect(Rect2i(0, 1, T, 1), Color(SHADE, SHADE.a * .75))
	shade.fill_rect(Rect2i(0, 2, T, 1), Color(SHADE, SHADE.a * .45))
	shade.fill_rect(Rect2i(0, 3, T, 1), Color(SHADE, SHADE.a * .22))
	shade.resize(T * D, 4 * D, Image.INTERPOLATE_NEAREST)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(arena_id)
	_lamps.clear()
	for y in GRID.ROWS:
		for x in GRID.COLS:
			if _solid(x, y) and not _solid(x, y + 1):
				_stamp(image, shade, Rect2i(0, 0, T, 4), Vector2i(x * T, y * T + T))
	for y in GRID.ROWS:
		for x in GRID.COLS:
			if not _solid(x, y):
				continue
			var mask := int(_solid(x, y - 1)) | int(_solid(x + 1, y)) << 1 \
					| int(_solid(x, y + 1)) << 2 | int(_solid(x - 1, y)) << 3
			# Two plain faces with shifted joints, then rare cracks and accents.
			var roll := rng.randf()
			var variant := 0 if roll < .44 else 1 if roll < .78 else 2 if roll < .89 else 3
			_stamp(image, sheet, Rect2i(mask * T, variant * T, T, T), Vector2i(x * T, y * T))
	for r: Rect2 in _grid.blocks:
		var cells := Rect2i(Vector2i(r.position) / GRID.TILE, Vector2i(r.size) / GRID.TILE)
		if _grid.kind(r.position) == GRID.ONEWAY:
			_walkway(image, cells)
		elif ICE.has(_theme):
			_frost(image, cells)
		else:
			_decorate(image, sheet, rng, cells)
	return image


func _decorate(image: Image, sheet: Image, rng: RandomNumberGenerator, cells: Rect2i) -> void:
	var y := cells.position.y
	var lamp := -1
	if _theme in LAMPS and _lamps.size() < MAX_LAMPS and cells.size.x >= 3 and rng.randf() < .45:
		lamp = cells.position.x + (1 if rng.randf() < .5 else cells.size.x - 2)
		if not _solid(lamp, y) or _solid(lamp, y + 1) or _solid(lamp, y + 2):
			lamp = -1
		else:
			var at := Vector2i(lamp * T, (y + 1) * T)
			_stamp(image, sheet, Rect2i(LAMP * T, PROP_Y, T, PROP_H), at)
			_lamps.append(at)
	var plant := -1
	if _theme in PLANTS and cells.size.x >= 3 and rng.randf() < .7:
		plant = cells.position.x + rng.randi_range(1, cells.size.x - 2)
	for x in range(cells.position.x, cells.end.x):
		if not _solid(x, y):
			continue
		if not _solid(x, y - 1):
			_stamp(image, sheet, Rect2i(rng.randi_range(0, 15) * T, TUFT_Y, T, TUFT_H), Vector2i(x * T, y * T - (TUFT_H - 2)))
			if x == plant:
				_stamp(image, sheet, Rect2i(PLANT * T, PROP_Y, T, PROP_H), Vector2i(x * T, y * T - (PROP_H - 2)))
		if x != lamp and not _solid(x, y + 1):
			_stamp(image, sheet, Rect2i(rng.randi_range(0, 15) * T, HANG_Y, T, HANG_H), Vector2i(x * T, y * T + T))


# Warm cut stone with a single backlit fault. The frame is still legible
# without hue; the cold rim on the final stage picks up the light from the ice.
func _blast_tile() -> Image:
	var tile := Image.create_empty(T, T, false, Image.FORMAT_RGBA8)
	var rim := Color("c9dfef") if ICE.has(_theme) else Color("ffcb75")
	var palette := [Color("211826"), Color("552637"), Color("8f3c32"), Color("ca6236"),
			Color("f59641"), rim, Color("fff5b0")]
	var rows := [
		"000000000000000", "055555555065550", "054444440644430",
		"054333306633320", "043333066333320", "043333304333320",
		"043333306433320", "042333066003320", "043330643360020",
		"043306433334410", "043330643333320", "043330633333220",
		"032206422222210", "011061111111110", "000000000000000",
	]
	for y in T:
		for x in T:
			tile.set_pixel(x, y, palette[int(rows[y >> 1][x >> 1])])
	return tile


# Positions stay in logical texels for both generated and painted tiles.
func _fill(image: Image, rect: Rect2i, color: Color) -> void:
	image.fill_rect(Rect2i(rect.position * D, rect.size * D), color)


# A continuous landing line, short end brackets and one arrow per span
# (two for long spans). Keep the space below clear for shots and pickups.
func _walkway(image: Image, cells: Rect2i) -> void:
	var at := cells.position * T
	var width := cells.size.x * T
	var ink := Color("101d2c")
	var edge := Color("b9ffdb")
	var metal := Color("248c88")
	match _theme:
		"totem", "canopy": metal = Color("388966")
		"falls", "ice_wall": metal = Color("137782")
	_fill(image, Rect2i(at.x, at.y, width, 8), ink)
	_fill(image, Rect2i(at.x + 2, at.y, width - 4, 2), edge)
	_fill(image, Rect2i(at.x + 2, at.y + 2, width - 4, 4), metal)
	for x in [at.x, at.x + width - 8]:
		_fill(image, Rect2i(x, at.y + 2, 8, 10), ink)
		_fill(image, Rect2i(x + 2, at.y + 2, 4, 8), metal)
		_fill(image, Rect2i(x + 2, at.y + 2, 4, 4), edge)
	var marks := 2 if cells.size.x >= 5 else 1
	for i in marks:
		var mid := at.x + width * (2 * i + 1) / (2 * marks)
		for d in 4:
			for side in [-1, 1]:
				var x: int = mid + d * 2 * side
				_fill(image, Rect2i(x, at.y + 4 + d * 2, 2, 8), ink)
				_fill(image, Rect2i(x, at.y + 6 + d * 2, 2, 4), Color("70f5cc"))


# Use the falls' blue stonework under snow, with distinct glassy ice lanes.
func _frost(image: Image, cells: Rect2i) -> void:
	var y := cells.position.y
	for x in range(cells.position.x, cells.end.x):
		var tile := _grid.cells[y * GRID.COLS + x]
		var at := Vector2i(x, y) * T
		if tile == GRID.ICE:
			_fill(image, Rect2i(at.x, at.y, T, T - 2), Color("27537c"))
			_fill(image, Rect2i(at.x, at.y, T, 22), Color("368aba"))
			_fill(image, Rect2i(at.x, at.y, T, 14), Color("56c4e8"))
			_fill(image, Rect2i(at.x, at.y, T, 4), Color("b9efff"))
			_fill(image, Rect2i(at.x, at.y, T, 2), Color("e1ffff"))
			# Paired reflections skip alternate tiles so the skating run reads as one sheet.
			if (x - cells.position.x) % 2 == 1:
				for i in 14:
					_fill(image, Rect2i(at.x + 16 - i, at.y + i + 4, 6, 1), Color("95e7ff"))
					_fill(image, Rect2i(at.x + 26 - i, at.y + i + 4, 2, 1), Color("95e7ff"))
		elif tile == GRID.STONE:
			_fill(image, Rect2i(at.x, at.y, T, 4), Color("99c4dd"))
			_fill(image, Rect2i(at.x + (x % 3) * 2, at.y - 2, 20, 4), Color("efffff"))
			_fill(image, Rect2i(at.x + 8, at.y + T, 2, 4 + (x % 4) * 2), Color("7ab0d3"))


# Alpha-blend a region, repeating it across the vertical seam.
func _stamp(image: Image, source: Image, region: Rect2i, at: Vector2i) -> void:
	for dy in [-image.get_height(), 0, image.get_height()]:
		image.blend_rect(source, Rect2i(region.position * D, region.size * D), at * D + Vector2i(0, dy))


# Surround the world with MARGIN wrapped pixels, matching the backdrop size.
func _wrap(world: Image) -> Image:
	var size := world.get_size()
	var image := Image.create_empty(size.x + 2 * MARGIN * D, size.y + 2 * MARGIN * D, false, Image.FORMAT_RGBA8)
	for dy in [-size.y, 0, size.y]:
		for dx in [-size.x, 0, size.x]:
			image.blit_rect(world, Rect2i(Vector2i.ZERO, size), Vector2i(MARGIN * D + dx, MARGIN * D + dy))
	return image


# =============================================================================
# Procedural 960x540 Pixel-Art Backdrops & 30x30 Beveled Atlases for New Arenas
# =============================================================================

static func _theme_palette(theme: String) -> Dictionary:
	match theme:
		"forge":
			return {
				"sky": [Color("140a10"), Color("2a1116"), Color("4a1a18"), Color("782b1c")],
				"accent": Color("ff8c2e"), "glow": Color("ffe082"),
				"stone": [Color("181016"), Color("332329"), Color("543b3e"), Color("7a5855"), Color("a87e6e")],
				"tuft": Color("e06626"), "hang": Color("473136"),
			}
		"court":
			return {
				"sky": [Color("090814"), Color("141126"), Color("221c3d"), Color("332954")],
				"accent": Color("b8445e"), "glow": Color("f0c478"),
				"stone": [Color("110f1c"), Color("272338"), Color("413b59"), Color("625b80"), Color("8f88ad")],
				"tuft": Color("7d314c"), "hang": Color("2a243d"),
			}
		"moon":
			return {
				"sky": [Color("060a1c"), Color("0c1536"), Color("162757"), Color("243f7a")],
				"accent": Color("6cd4ff"), "glow": Color("e6faff"),
				"stone": [Color("0f172e"), Color("243559"), Color("405882"), Color("6c89b5"), Color("b2cceb")],
				"tuft": Color("7ee0ff"), "hang": Color("324870"),
			}
		"vessel":
			return {
				"sky": [Color("08161f"), Color("102936"), Color("1a404f"), Color("2b5c69")],
				"accent": Color("5de0c4"), "glow": Color("d9fff2"),
				"stone": [Color("1a120e"), Color("3d291c"), Color("66442c"), Color("8f6340"), Color("c29563")],
				"tuft": Color("4aa892"), "hang": Color("4a3220"),
			}
		_: # abyss
			return {
				"sky": [Color("0b0614"), Color("1a0d2e"), Color("2e144a"), Color("4c1f6e")],
				"accent": Color("e056ff"), "glow": Color("ffd875"),
				"stone": [Color("11081c"), Color("29163d"), Color("472763"), Color("6f4194"), Color("ab78d4")],
				"tuft": Color("cc5ce6"), "hang": Color("361d4f"),
			}


static func procedural_backdrop(theme: String) -> ImageTexture:
	if _proc_bg_cache.has(theme):
		return _proc_bg_cache[theme]
	var w := GRID.COLS * T + 2 * MARGIN
	var h := GRID.ROWS * T + 2 * MARGIN
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var pal := _theme_palette(theme)
	var sky: Array = pal.sky
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("bg_" + theme)

	# 4-band pixel sky with ordered 2x2 Bayer dithering at transitions
	for y in h:
		var t := float(y) / float(h) * float(sky.size() - 1)
		var idx := mini(int(t), sky.size() - 2)
		var frac := t - float(idx)
		var c0: Color = sky[idx]
		var c1: Color = sky[idx + 1]
		if frac < 0.25:
			img.fill_rect(Rect2i(0, y, w, 1), c0)
		elif frac > 0.75:
			img.fill_rect(Rect2i(0, y, w, 1), c1)
		else:
			img.fill_rect(Rect2i(0, y, w, 1), c0)
			for x in range(y % 2, w, 2):
				img.set_pixel(x, y, c1)

	# Architectural silhouettes in deep muted tones
	var arch_dark: Color = pal.stone[0]
	var arch_mid: Color = pal.stone[1]
	var accent: Color = pal.accent
	var glow: Color = pal.glow
	match theme:
		"forge":
			# Distant furnace arches, hanging chains, giant gears and glowing vents
			for gx in [160, 486, 812]:
				img.fill_rect(Rect2i(gx - 42, 160, 84, 392), arch_dark)
				img.fill_rect(Rect2i(gx - 34, 170, 68, 382), arch_mid)
				img.fill_rect(Rect2i(gx - 22, 340, 44, 140), Color(accent, 0.35))
				img.fill_rect(Rect2i(gx - 12, 380, 24, 100), Color(glow, 0.45))
			# Gear silhouettes
			for gpos: Vector2i in [Vector2i(290, 220), Vector2i(680, 240)]:
				for dy in range(-48, 49):
					for dx in range(-48, 49):
						var r2 := dx * dx + dy * dy
						if r2 <= 48 * 48 and r2 >= 26 * 26:
							img.set_pixel(clampi(gpos.x + dx, 0, w - 1), clampi(gpos.y + dy, 0, h - 1), arch_mid)
		"court":
			# Gothic cathedral pillars and stained-glass rose windows
			for px in [120, 320, 652, 852]:
				img.fill_rect(Rect2i(px - 18, 40, 36, 512), arch_dark)
				img.fill_rect(Rect2i(px - 12, 40, 10, 512), arch_mid)
			# Central gothic window with warm candlelight tint
			img.fill_rect(Rect2i(436, 110, 100, 250), arch_dark)
			img.fill_rect(Rect2i(446, 124, 80, 226), Color(accent, 0.28))
			img.fill_rect(Rect2i(482, 124, 8, 226), arch_dark)
			img.fill_rect(Rect2i(446, 226, 80, 8), arch_dark)
		"moon":
			# Starfield, crescent moon and celestial observatory rings
			for i in 140:
				var sx := rng.randi_range(6, w - 7)
				var sy := rng.randi_range(6, h - 80)
				img.set_pixel(sx, sy, glow if i % 5 == 0 else accent)
			var mc := Vector2i(486, 175)
			for dy in range(-64, 65):
				for dx in range(-64, 65):
					var d1 := dx * dx + dy * dy
					var d2 := (dx - 22) * (dx - 22) + (dy + 10) * (dy + 10)
					if d1 <= 62 * 62 and d2 >= 50 * 50:
						img.set_pixel(mc.x + dx, mc.y + dy, glow if d1 < 54 * 54 else accent)
			# Observatory dome ribs
			for rx in [140, 832]:
				img.fill_rect(Rect2i(rx - 14, 120, 28, 432), arch_dark)
		"vessel":
			# Tall wooden masts, tattered sails and storm clouds
			for cy in [90, 150, 210]:
				for cx in range(40, w - 40, 140):
					img.fill_rect(Rect2i(cx, cy, 96, 16), Color(arch_mid, 0.45))
			for mx in [260, 486, 712]:
				img.fill_rect(Rect2i(mx - 8, 20, 16, 520), arch_dark)
				img.fill_rect(Rect2i(mx - 60, 110, 120, 10), arch_mid)
				img.fill_rect(Rect2i(mx - 50, 120, 100, 120), Color(accent, 0.16))
		_: # abyss
			# Dimensional rifts and floating crystal obelisks
			for i in 120:
				var sx := rng.randi_range(6, w - 7)
				var sy := rng.randi_range(6, h - 7)
				img.set_pixel(sx, sy, glow if i % 7 == 0 else accent)
			for rx in [200, 486, 772]:
				for y in range(60, h - 60):
					var sway := int(sin(float(y) * 0.03 + rx) * 14.0)
					img.fill_rect(Rect2i(rx + sway - 3, y, 6, 1), Color(accent, 0.35))
					img.set_pixel(rx + sway, y, glow)

	img.resize(w * D, h * D, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	_proc_bg_cache[theme] = tex
	return tex


static func _procedural_atlas(theme: String) -> Image:
	if _proc_atlas_cache.has(theme):
		return _proc_atlas_cache[theme]
	var pal := _theme_palette(theme)
	var st: Array = pal.stone
	var sheet := Image.create_empty(16 * T, PROP_Y + PROP_H, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("atlas_" + theme)
	# 16 neighbor masks x 4 stone variants, 30x30 beveled pixel blocks
	for mask in 16:
		var up := (mask & 1) != 0
		var right := (mask & 2) != 0
		var down := (mask & 4) != 0
		var left := (mask & 8) != 0
		for variant in 4:
			var ox := mask * T
			var oy := variant * T
			sheet.fill_rect(Rect2i(ox, oy, T, T), st[2])
			# Brick/panel masonry joints
			var mid_y := 14 + (variant % 2) * 2
			sheet.fill_rect(Rect2i(ox, oy + mid_y, T, 2), st[1])
			var j1 := 10 if variant % 2 == 0 else 18
			var j2 := 20 if variant % 2 == 0 else 8
			sheet.fill_rect(Rect2i(ox + j1, oy, 2, mid_y), st[1])
			sheet.fill_rect(Rect2i(ox + j2, oy + mid_y, 2, T - mid_y), st[1])
			# Subtle pixel texture variation
			if variant >= 2:
				sheet.fill_rect(Rect2i(ox + 6, oy + 5, 6, 4), st[3])
				sheet.fill_rect(Rect2i(ox + 16, oy + 20, 8, 4), st[1])
			if variant == 3:
				sheet.fill_rect(Rect2i(ox + 12, oy + 10, 4, 4), pal.accent)
			# Crisp beveled outer edges & dark ink outline where exposed
			if not up:
				sheet.fill_rect(Rect2i(ox, oy, T, 2), st[0])
				sheet.fill_rect(Rect2i(ox + 2, oy + 2, T - 4, 3), st[4])
				sheet.fill_rect(Rect2i(ox + 2, oy + 5, T - 4, 2), st[3])
			if not down:
				sheet.fill_rect(Rect2i(ox, oy + T - 2, T, 2), st[0])
				sheet.fill_rect(Rect2i(ox + 2, oy + T - 5, T - 4, 3), st[1])
			if not left:
				sheet.fill_rect(Rect2i(ox, oy, 2, T), st[0])
				sheet.fill_rect(Rect2i(ox + 2, oy + 2, 2, T - 4), st[3])
			if not right:
				sheet.fill_rect(Rect2i(ox + T - 2, oy, 2, T), st[0])
				sheet.fill_rect(Rect2i(ox + T - 4, oy + 2, 2, T - 4), st[1])
	# Top tufts (TUFT_Y) and underside hangings (HANG_Y)
	for i in 16:
		var tx := i * T
		if i % 3 == 0:
			sheet.fill_rect(Rect2i(tx + 6 + (i % 7), TUFT_Y + TUFT_H - 4, 6, 4), pal.tuft)
			sheet.fill_rect(Rect2i(tx + 8 + (i % 7), TUFT_Y + TUFT_H - 6, 2, 2), pal.glow)
		if i % 4 == 0:
			var hlen := 6 + (i % 3) * 4
			sheet.fill_rect(Rect2i(tx + 10 + (i % 5) * 2, HANG_Y, 3, hlen), pal.hang)
	sheet.resize(sheet.get_width() * D, sheet.get_height() * D, Image.INTERPOLATE_NEAREST)
	_proc_atlas_cache[theme] = sheet
	return sheet
