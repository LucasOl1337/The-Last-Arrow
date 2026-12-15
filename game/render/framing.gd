extends RefCounted

## The arena is drawn on a 960×540 pixel grid (see pixel_screen.gd). The 1.28
## zoom of the web edition would stretch some pixels more than others, so the
## frame keeps scale 1 and stays still, exactly like the wide view. The API is
## kept so callers and mouse aiming work unchanged.
const SIZE := Vector2(1600, 900)
const CLOSE := 1.0

var view := Transform2D.IDENTITY


func reset() -> void:
	view = Transform2D.IDENTITY


func follow(_state: Dictionary, _slot: int, _close: bool, _motion: bool, _dt: float) -> Transform2D:
	reset()
	return view


func to_world(screen: Vector2) -> Vector2:
	return view.affine_inverse() * screen
