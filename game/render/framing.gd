extends RefCounted

## The web edition used a 28% closer view for a single player. This frame
## always stays inside the map, including the instant a fighter wraps.
const SIZE := Vector2(1600, 900)
const CLOSE := 1.28

var view := Transform2D.IDENTITY
var _last := Vector2.ZERO
var _has_target := false


func reset() -> void:
	view = Transform2D.IDENTITY
	_last = Vector2.ZERO
	_has_target = false


func follow(state: Dictionary, slot: int, close: bool, motion: bool, dt: float) -> Transform2D:
	if not close or slot < 0 or slot >= state.fighters.size() or state.phase not in ["countdown", "playing"]:
		reset()
		return view
	var f: Dictionary = state.fighters[slot]
	if not f.alive:
		reset()
		return view
	var pos: Vector2 = f.pos
	var offset := SIZE * .5 - pos * CLOSE
	var lower := SIZE * (1.0 - CLOSE)
	offset = offset.clamp(lower, Vector2.ZERO)
	var distance := (_last - pos).abs()
	var wrapped := distance.x > SIZE.x * .5 or distance.y > SIZE.y * .5
	if motion and dt > 0 and _has_target and not wrapped:
		offset = view.origin.lerp(offset, 1.0 - exp(-12.0 * dt))
		# A sudden position update may be just short of half the arena width.
		# Keep the fighter visible even when the eased frame would lag behind.
		var margin := Vector2(76, 92)
		offset = offset.clamp(margin - pos * CLOSE, SIZE - margin - pos * CLOSE)
		offset = offset.clamp(lower, Vector2.ZERO)
	view = Transform2D(Vector2(CLOSE, 0), Vector2(0, CLOSE), offset)
	_last = pos
	_has_target = true
	return view


func to_world(screen: Vector2) -> Vector2:
	return view.affine_inverse() * screen
