extends Node2D

## Each arena is two pixel layers on the 480x270 grid of the world: a converted
## backdrop (art/bg_px) and the platforms stitched once from the arena atlas
## (art/tex) by their neighbours. tools/pixel_arenas.py bakes both. Collision
## comes only from sim/maps.gd; painted detail never changes it.
const PixelScreen := preload("res://render/pixel_screen.gd")
const GRID := preload("res://sim/maps.gd")
const BACKDROPS := {
	"moss": preload("res://art/bg_px/moss.png"),
	"totem": preload("res://art/bg_px/totem.png"),
	"canopy": preload("res://art/bg_px/canopy.png"),
	"falls": preload("res://art/bg_px/falls.png"),
	"roots": preload("res://art/bg_px/roots.png"),
}
# Imported as Image: tiles, tufts, hangings and props, laid out as below.
const ATLASES := {
	"moss": preload("res://art/tex/moss.png"),
	"totem": preload("res://art/tex/totem.png"),
	"canopy": preload("res://art/tex/canopy.png"),
	"falls": preload("res://art/tex/falls.png"),
	"roots": preload("res://art/tex/roots.png"),
}
const T := 15
## Wrapped pixels around the world, so camera shake never shows an edge.
const MARGIN := 3
const TUFT_Y := 60
const HANG_Y := 66
const PROP_Y := 82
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


func _init() -> void:
	_water.shader = preload("res://render/depth.gdshader")
	_bg.show_behind_parent = true
	_bg.centered = false
	_bg.position = Vector2.ONE * -MARGIN * PixelScreen.UNIT
	_bg.scale = Vector2.ONE * PixelScreen.UNIT
	add_child(_bg)


func arrange(id: String) -> void:
	if arena_id == id:
		return
	arena_id = id
	_grid = GRID.new(id)
	blocks = GRID.platforms(id)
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
	if _layer == null:
		return
	var unit := PixelScreen.UNIT
	draw_texture_rect(_layer, Rect2(Vector2.ONE * -MARGIN * unit, Vector2(_layer.get_size()) * unit), false)
	for i in _lamps.size():
		var slot := 1 + LAMP + posmod(_frame + i * 3, FLAMES)
		draw_texture_rect_region(_sheet, Rect2(Vector2(_lamps[i]) * unit, Vector2(T, 16) * unit),
				Rect2(slot * T, PROP_Y, T, 16))


func _solid(x: int, y: int) -> bool:
	return _grid.cells[posmod(y, GRID.ROWS) * GRID.COLS + posmod(x, GRID.COLS)] != 0


# Stitch the atlas onto the 480x270 grid: shadows, autotiled blocks by their
# four neighbours (wrapping like the simulation), then growth and props.
func _bake(sheet: Image) -> Image:
	var image := Image.create_empty(GRID.COLS * T, GRID.ROWS * T, false, Image.FORMAT_RGBA8)
	# Two flat steps of shadow under every open bottom.
	var shade := Image.create_empty(T, 2, false, Image.FORMAT_RGBA8)
	shade.fill(SHADE)
	shade.fill_rect(Rect2i(0, 1, T, 1), Color(SHADE, SHADE.a * .5))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(arena_id)
	_lamps.clear()
	for y in GRID.ROWS:
		for x in GRID.COLS:
			if _solid(x, y) and not _solid(x, y + 1):
				_stamp(image, shade, Rect2i(0, 0, T, 2), Vector2i(x * T, y * T + T))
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
			_stamp(image, sheet, Rect2i(LAMP * T, PROP_Y, T, 16), at)
			_lamps.append(at)
	var plant := -1
	if arena_id in PLANTS and cells.size.x >= 3 and rng.randf() < .7:
		plant = cells.position.x + rng.randi_range(1, cells.size.x - 2)
	for x in range(cells.position.x, cells.end.x):
		if not _solid(x, y - 1):
			_stamp(image, sheet, Rect2i(rng.randi_range(0, 15) * T, TUFT_Y, T, 6), Vector2i(x * T, y * T - 5))
			if x == plant:
				_stamp(image, sheet, Rect2i(PLANT * T, PROP_Y, T, 16), Vector2i(x * T, y * T - 15))
		if x != lamp and not _solid(x, y + 1):
			_stamp(image, sheet, Rect2i(rng.randi_range(0, 15) * T, HANG_Y, T, T), Vector2i(x * T, y * T + T))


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
