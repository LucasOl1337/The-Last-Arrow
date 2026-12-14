extends RefCounted

## Every layer keeps drawing in the 1600×900 coordinates of the simulation and menus.
## Each layer is rendered into a small canvas and enlarged without smoothing, so the
## whole game shares one pixel grid, like the classic arena archers.
##
## WORLD: 0.3 of the arena. A 50-unit tile is 15 pixels and an archer about 22.
## Change it only together with the baked sprites in art/cast_px and art/bg_px.
const VIEW := Vector2i(1600, 900)
const WORLD := Vector2i(480, 270)
## UI: menus and HUD. Text needs twice the density of the arena to stay legible.
const UI := Vector2i(960, 540)
## Arena units per screen pixel. Snap drawn shapes to multiples of this.
const UNIT := float(VIEW.x) / WORLD.x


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
