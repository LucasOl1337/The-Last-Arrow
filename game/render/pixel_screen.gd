extends RefCounted

## Every layer keeps drawing in the 1600×900 coordinates of the simulation and menus.
## Each layer is rendered into a small canvas and enlarged without smoothing, so the
## whole game shares one pixel grid, like the classic arena archers.
##
## WORLD: 0.6 of the arena. A 50-unit tile is 30 logical pixels (60 in HD 2x) and an archer ~55 (110 HD).
## OUTPUT (1920x1080) fits 1080p (1x) and 4K (2x) with integer nearest-neighbor scaling.
## Keep the official art on that grid. The painted laboratory can use its 4x sources.
const VIEW := Vector2i(1600, 900)
const WORLD := Vector2i(960, 540)
const DENSITY := 2
const OUTPUT := WORLD * DENSITY
## Four display pixels per logical menu unit, native at 1080p and doubled at 4K.
const UI := Vector2i(1920, 1080)
## Arena units per logical screen pixel. Snap drawn shapes to multiples of this.
const UNIT := float(VIEW.x) / WORLD.x


static func world_resolution(output: Vector2i, dev: bool) -> Vector2i:
	var uhd := WORLD * 4
	return uhd if dev and output.x >= uhd.x and output.y >= uhd.y else OUTPUT


## Adds a canvas of `resolution` pixels under `parent` and the rectangle that shows it.
## Nodes added to the returned SubViewport keep drawing in 1600×900 units.
static func make(parent: Node, resolution: Vector2i, transparent: bool) -> SubViewport:
	var view := SubViewport.new()
	view.size = resolution
	view.size_2d_override = VIEW
	view.size_2d_override_stretch = true
	view.transparent_bg = transparent
	view.disable_3d = true
	view.snap_2d_transforms_to_pixel = true
	view.snap_2d_vertices_to_pixel = true
	view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var screen := TextureRect.new()
	screen.name = "Screen"
	screen.texture = view.get_texture()
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.stretch_mode = TextureRect.STRETCH_SCALE
	screen.size = Vector2(VIEW)
	screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(view)
	parent.add_child(screen)
	return view
