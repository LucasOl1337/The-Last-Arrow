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
	"moss": preload("res://art/bg_px/moss.png"),
	"totem": preload("res://art/bg_px/totem.png"),
	"canopy": preload("res://art/bg_px/canopy.png"),
	"falls": preload("res://art/bg_px/falls.png"),
	"roots": preload("res://art/bg_px/roots.png"),
}
const ICE := {
	"ice_hall": [preload("res://art/ice/ice_hall_bg.png"), preload("res://art/ice/ice_hall_blocks.png"), null],
	"ice_cave": [preload("res://art/ice/ice_cave_bg.png"), preload("res://art/ice/ice_cave_blocks.png"),
			preload("res://art/ice/ice_cave_cracks.png")],
	"ice_chapel": [preload("res://art/ice/ice_chapel_bg.png"), preload("res://art/ice/ice_chapel_blocks.png"), null],
	"ice_wall": [preload("res://art/ice/ice_wall_bg.png"), preload("res://art/ice/ice_wall_blocks.png"), null],
	"ice_mine": [preload("res://art/ice/ice_mine_bg.png"), preload("res://art/ice/ice_mine_blocks.png"),
			preload("res://art/ice/ice_mine_cracks.png")],
	"ice_night": [preload("res://art/ice/ice_night_bg.png"), preload("res://art/ice/ice_night_blocks.png"), null],
	"ice_storm": [preload("res://art/ice/ice_storm_bg.png"), preload("res://art/ice/ice_storm_blocks.png"), null],
}
# Imported as Image: tiles, tufts, hangings and props, laid out as below.
const ATLASES := {
	"moss": preload("res://art/tex/moss.png"),
	"totem": preload("res://art/tex/totem.png"),
	"canopy": preload("res://art/tex/canopy.png"),
	"falls": preload("res://art/tex/falls.png"),
	"roots": preload("res://art/tex/roots.png"),
}
const THEMES := {"rift1": "moss", "rift2": "totem", "rift3": "canopy", "rift4": "falls", "rift5": "ice_wall",
	# Dev playtest arenas borrow a baked theme until they get painted art;
	# collision always comes from sim/maps.gd, never from the backdrop.
	"porto_das_lanternas": "falls", "biblioteca_invertida": "totem",
	"deserto_de_sal": "ice_wall", "torre_do_relogio": "totem",
	"minas_de_vidro": "ice_mine", "cemiterio_de_navios": "falls"}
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
## Isolated Modo Dev visual override: [bg_texture, blocks_texture] + smooth flag.
var _dev_layers: Array = []
const CitySky := preload("res://dev/maps/eclipse/sky.gd")
const DevMode := preload("res://dev/dev_mode.gd")
var _sky: CitySky


static func _eclipse_tex(path: String) -> Texture2D:
	return DevMode.eclipse_asset(path)


func _init() -> void:
	_water.shader = preload("res://render/depth.gdshader")
	_bg.show_behind_parent = true
	_bg.centered = false
	_bg.position = Vector2.ONE * -MARGIN * PixelScreen.UNIT
	_bg.scale = Vector2.ONE * PixelScreen.UNIT
	add_child(_bg)


func _fit_backdrop() -> void:
	if _bg.texture == null:
		return
	var logical := Vector2(GRID.COLS * T + 2 * MARGIN, GRID.ROWS * T + 2 * MARGIN)
	_bg.scale = logical * PixelScreen.UNIT / Vector2(_bg.texture.get_size())


func set_dev_override(layers: Array, smooth := false) -> void:
	_dev_layers = layers
	_filter(_sky != null or (smooth and not layers.is_empty()))
	if ICE.has(arena_id):
		if not _dev_layers.is_empty() and arena_id == "ice_hall":
			_bg.texture = _dev_layers[0]
			_painted = _dev_layers[1]
		else:
			_bg.texture = ICE[arena_id][0]
			_painted = ICE[arena_id][1]
		_fit_backdrop()
		queue_redraw()


func _filter(smooth: bool) -> void:
	texture_filter = TEXTURE_FILTER_LINEAR if smooth else TEXTURE_FILTER_NEAREST
	_bg.texture_filter = texture_filter


## Show a layout, given by its own id or by its arena. `broken` hides the
## cracked cells already gone, as in the simulation state.
func arrange(id: String, broken := 0) -> void:
	id = GRID.levels(id)[0] if GRID.ARENAS.has(id) or not GRID.LAYOUTS.has(id) else id
	if arena_id == id:
		if broken != _broken:
			_broken = broken
			blocks = GRID.platforms(id, broken)
			queue_redraw()
		return
	arena_id = id
	_theme = THEMES.get(id, id)
	_grid = GRID.new(id)
	blocks = GRID.platforms(id, broken) if broken else _grid.blocks
	_broken = broken
	_lamps.clear()
	if _sky != null:
		_sky.free()
		_sky = null
	_filter(id in GRID.ECLIPSE or (id == "ice_hall" and not _dev_layers.is_empty()))
	if id in GRID.ZENITE:
		var base := "res://dev/maps/zenite/" + id
		_bg.texture = load(base + "_bg.webp")
		_fit_backdrop()
		_bg.material = null
		_painted = load(base + "_blocks.png")
		_cracks = null if _grid.fragile.is_empty() else load(base + "_break.png")
		_layer = null
		queue_redraw()
		return
	if id in GRID.ECLIPSE:
		var base := "res://dev/maps/eclipse/" + id
		_bg.texture = _eclipse_tex(base + "_bg.webp")
		_fit_backdrop()
		_sky = CitySky.new()
		_sky.show_behind_parent = true
		add_child(_sky)
		_bg.material = _sky.prepare(int(id.get_slice("_", 1)))
		_painted = _eclipse_tex(base + "_blocks.png")
		_cracks = null if _grid.fragile.is_empty() else _eclipse_tex(base + "_break.png")
		_layer = null
		queue_redraw()
		return
	if ICE.has(id):
		if not _dev_layers.is_empty() and id == "ice_hall":
			_bg.texture = _dev_layers[0]
			_painted = _dev_layers[1]
		else:
			_bg.texture = ICE[id][0]
			_painted = ICE[id][1]
		_fit_backdrop()
		_bg.material = null
		_cracks = ICE[id][2]
		_layer = null
		queue_redraw()
		return
	_painted = null
	_cracks = null
	_bg.texture = ICE[_theme][0] if ICE.has(_theme) else BACKDROPS[_theme]
	_fit_backdrop()
	_bg.material = _water if _theme == "falls" else null
	_water.set_shader_parameter("flow_time", 0.0)
	if not _grid.fragile.is_empty():
		_masonry = ImageTexture.create_from_image(_blast_tile())
	var sheet: Image = ATLASES["falls" if ICE.has(_theme) else _theme]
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
	if _sky != null:
		_sky.advance(clock)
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
	draw_texture_rect(_layer, Rect2(Vector2.ONE * -MARGIN * unit, Vector2(_layer.get_size()) * unit), false)
	# Keep the breakable tiles off the baked layer: replay can seek in either
	# direction without changing a single decorative pixel on the other tiles.
	for i in _grid.fragile.size():
		if not (_broken & (1 << i)):
			var cell := Vector2(_grid.fragile[i])
			draw_texture_rect(_masonry, Rect2(cell * T * unit, Vector2.ONE * T * unit), false)
	for i in _lamps.size():
		var slot := 1 + LAMP + posmod(_frame + i * 3, FLAMES)
		draw_texture_rect_region(_sheet, Rect2(Vector2(_lamps[i]) * unit, Vector2(T, PROP_H) * unit),
				Rect2(slot * T, PROP_Y, T, PROP_H))


func _draw_painted(unit: float) -> void:
	var world := Vector2(GRID.COLS, GRID.ROWS) * T
	# Wrapped copies only matter for the few pixels of margin around the world.
	for dy in [-world.y, 0.0, world.y]:
		for dx in [-world.x, 0.0, world.x]:
			draw_texture_rect(_painted, Rect2(Vector2(dx, dy) * unit, world * unit), false)
	if _cracks == null:
		return
	if arena_id in GRID.ZENITE:
		for i in _grid.fragile.size():
			if not (_broken & (1 << i)):
				var origin := Vector2(_grid.fragile[i]) * GRID.TILE
				var cell := Vector2(i % 8, floori(i / 8.0)) * 60
				draw_texture_rect_region(_cracks, Rect2(origin, Vector2.ONE * GRID.TILE), Rect2(cell, Vector2.ONE * 60))
		return
	if _sky != null:
		# The atlas is packed in the same reading order as the bit mask. Never
		# sample adjacent rows: a portcullis can break one brick at a time.
		for i in _grid.fragile.size():
			if not (_broken & (1 << i)):
				var origin := Vector2(_grid.fragile[i]) * GRID.TILE
				var cell := Vector2(i % 8, floori(i / 8.0)) * 120
				draw_texture_rect_region(_cracks, Rect2(origin, Vector2.ONE * GRID.TILE), Rect2(cell, Vector2.ONE * 120))
		return
	var ratio := Vector2(_cracks.get_size()) / world
	for i in _grid.fragile.size():
		if _broken & (1 << i):
			continue
		# The cell with its snow cap above and its icicles below.
		var region := Rect2(Vector2(_grid.fragile[i]) * T - Vector2(0, T), Vector2(T, 3 * T))
		region = region.intersection(Rect2(Vector2.ZERO, world))
		var src := Rect2(region.position * ratio, region.size * ratio)
		draw_texture_rect_region(_cracks, Rect2(region.position * unit, region.size * unit), src)


func _solid(x: int, y: int) -> bool:
	var tile := _grid.cells[posmod(y, GRID.ROWS) * GRID.COLS + posmod(x, GRID.COLS)]
	return tile == GRID.STONE or tile == GRID.ICE


# Stitch the atlas onto the 960x540 grid: shadows, autotiled blocks by their
# four neighbours (wrapping like the simulation), then growth and props.
func _bake(sheet: Image) -> Image:
	var image := Image.create_empty(GRID.COLS * T, GRID.ROWS * T, false, Image.FORMAT_RGBA8)
	# Four flat steps of shadow under every open bottom.
	var shade := Image.create_empty(T, 4, false, Image.FORMAT_RGBA8)
	shade.fill_rect(Rect2i(0, 0, T, 1), Color(SHADE, SHADE.a))
	shade.fill_rect(Rect2i(0, 1, T, 1), Color(SHADE, SHADE.a * .75))
	shade.fill_rect(Rect2i(0, 2, T, 1), Color(SHADE, SHADE.a * .45))
	shade.fill_rect(Rect2i(0, 3, T, 1), Color(SHADE, SHADE.a * .22))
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
	image.fill_rect(Rect2i(at.x, at.y, width, 8), ink)
	image.fill_rect(Rect2i(at.x + 2, at.y, width - 4, 2), edge)
	image.fill_rect(Rect2i(at.x + 2, at.y + 2, width - 4, 4), metal)
	for x in [at.x, at.x + width - 8]:
		image.fill_rect(Rect2i(x, at.y + 2, 8, 10), ink)
		image.fill_rect(Rect2i(x + 2, at.y + 2, 4, 8), metal)
		image.fill_rect(Rect2i(x + 2, at.y + 2, 4, 4), edge)
	var marks := 2 if cells.size.x >= 5 else 1
	for i in marks:
		var mid := at.x + width * (2 * i + 1) / (2 * marks)
		for d in 4:
			for side in [-1, 1]:
				var x: int = mid + d * 2 * side
				image.fill_rect(Rect2i(x, at.y + 4 + d * 2, 2, 8), ink)
				image.fill_rect(Rect2i(x, at.y + 6 + d * 2, 2, 4), Color("70f5cc"))


# Use the falls' blue stonework under snow, with distinct glassy ice lanes.
func _frost(image: Image, cells: Rect2i) -> void:
	var y := cells.position.y
	for x in range(cells.position.x, cells.end.x):
		var tile := _grid.cells[y * GRID.COLS + x]
		var at := Vector2i(x, y) * T
		if tile == GRID.ICE:
			image.fill_rect(Rect2i(at.x, at.y, T, T - 2), Color("27537c"))
			image.fill_rect(Rect2i(at.x, at.y, T, 22), Color("368aba"))
			image.fill_rect(Rect2i(at.x, at.y, T, 14), Color("56c4e8"))
			image.fill_rect(Rect2i(at.x, at.y, T, 4), Color("b9efff"))
			image.fill_rect(Rect2i(at.x, at.y, T, 2), Color("e1ffff"))
			# Paired reflections skip alternate tiles so the skating run reads as one sheet.
			if (x - cells.position.x) % 2 == 1:
				for i in 14:
					image.fill_rect(Rect2i(at.x + 16 - i, at.y + i + 4, 6, 1), Color("95e7ff"))
					image.fill_rect(Rect2i(at.x + 26 - i, at.y + i + 4, 2, 1), Color("95e7ff"))
		elif tile == GRID.STONE:
			image.fill_rect(Rect2i(at.x, at.y, T, 4), Color("99c4dd"))
			image.fill_rect(Rect2i(at.x + (x % 3) * 2, at.y - 2, 20, 4), Color("efffff"))
			image.fill_rect(Rect2i(at.x + 8, at.y + T, 2, 4 + (x % 4) * 2), Color("7ab0d3"))


# Alpha-blend a region, repeating it across the vertical seam.
func _stamp(image: Image, source: Image, region: Rect2i, at: Vector2i) -> void:
	for dy in [-image.get_height(), 0, image.get_height()]:
		image.blend_rect(source, region, at + Vector2i(0, dy))


# Surround the world with MARGIN wrapped pixels, matching the backdrop size.
func _wrap(world: Image) -> Image:
	var size := world.get_size()
	var image := Image.create_empty(size.x + 2 * MARGIN, size.y + 2 * MARGIN, false, Image.FORMAT_RGBA8)
	for dy in [-size.y, 0, size.y]:
		for dx in [-size.x, 0, size.x]:
			image.blit_rect(world, Rect2i(Vector2i.ZERO, size), Vector2i(MARGIN + dx, MARGIN + dy))
	return image
