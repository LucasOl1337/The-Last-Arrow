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


func _init() -> void:
	_water.shader = preload("res://render/depth.gdshader")
	_bg.show_behind_parent = true
	_bg.centered = false
	_bg.position = Vector2.ONE * -MARGIN * PixelScreen.UNIT
	_bg.scale = Vector2.ONE * PixelScreen.UNIT
	add_child(_bg)


## Show a layout, given by its own id or by its arena. `broken` hides the
## cracked cells already gone, as in the simulation state.
func arrange(id: String, broken := 0) -> void:
	id = GRID.levels(id)[0] if GRID.ARENAS.has(id) or not GRID.LAYOUTS.has(id) else id
	if arena_id == id:
		if broken != _broken:
			_broken = broken
			queue_redraw()
		return
	arena_id = id
	_grid = GRID.new(id)
	blocks = GRID.platforms(id)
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
	_bg.texture = BACKDROPS[id]
	_bg.material = _water if id == "falls" else null
	_water.set_shader_parameter("flow_time", 0.0)
	var sheet: Image = ATLASES[id]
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
	if arena_id == "falls":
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
	for i in _grid.cracks.size():
		if _broken & (1 << i):
			continue
		# The cell with its snow cap above and its icicles below.
		var region := Rect2(Vector2(_grid.cracks[i]) * T - Vector2(0, T), Vector2(T, 3 * T))
		region = region.intersection(Rect2(Vector2.ZERO, world))
		draw_texture_rect_region(_cracks, Rect2(region.position * unit, region.size * unit), region)


func _solid(x: int, y: int) -> bool:
	return _grid.cells[posmod(y, GRID.ROWS) * GRID.COLS + posmod(x, GRID.COLS)] != 0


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
	for r: Rect2 in blocks:
		_decorate(image, sheet, rng, Rect2i(Vector2i(r.position) / GRID.TILE, Vector2i(r.size) / GRID.TILE))
	return image


func _decorate(image: Image, sheet: Image, rng: RandomNumberGenerator, cells: Rect2i) -> void:
	var y := cells.position.y
	var lamp := -1
	if arena_id in LAMPS and _lamps.size() < MAX_LAMPS and cells.size.x >= 3 and rng.randf() < .45:
		lamp = cells.position.x + (1 if rng.randf() < .5 else cells.size.x - 2)
		if _solid(lamp, y + 1) or _solid(lamp, y + 2):
			lamp = -1
		else:
			var at := Vector2i(lamp * T, (y + 1) * T)
			_stamp(image, sheet, Rect2i(LAMP * T, PROP_Y, T, PROP_H), at)
			_lamps.append(at)
	var plant := -1
	if arena_id in PLANTS and cells.size.x >= 3 and rng.randf() < .7:
		plant = cells.position.x + rng.randi_range(1, cells.size.x - 2)
	for x in range(cells.position.x, cells.end.x):
		if not _solid(x, y - 1):
			_stamp(image, sheet, Rect2i(rng.randi_range(0, 15) * T, TUFT_Y, T, TUFT_H), Vector2i(x * T, y * T - (TUFT_H - 2)))
			if x == plant:
				_stamp(image, sheet, Rect2i(PLANT * T, PROP_Y, T, PROP_H), Vector2i(x * T, y * T - (PROP_H - 2)))
		if x != lamp and not _solid(x, y + 1):
			_stamp(image, sheet, Rect2i(rng.randi_range(0, 15) * T, HANG_Y, T, HANG_H), Vector2i(x * T, y * T + T))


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
