extends RefCounted

## Mizu · Claude: a visual version of Mizu for the Modo Dev. Only the frames
## change; the simulated hero stays "mizu" (same physics, hitboxes, Corte do Eco).
## The atlas is drawn by tools/mizu_claude_cast.py, which also writes the timing
## each clip was animated for.
const Atlas := preload("res://dev/mizu_claude/atlas.gd")
const R := preload("res://sim/rules.gd")
const CLIPS := Atlas.CLIPS
const TIMING := Atlas.TIMING
const ELEVATION := ["_up", "_high", "", "_low", "_down"]
const DASH_HEADINGS := ["dash_up", "dash_diag_up", "dash", "dash_diag_down", "dash_down"]
## Seconds the landing squash stays on screen after touching the ground.
const LAND_TIME := 5.0 / 28.0


static func _elevation(f: Dictionary) -> String:
	var aim: Vector2 = f.get("aim", Vector2.RIGHT)
	return ELEVATION[2 + roundi(atan2(aim.y, absf(aim.x)) / (PI * .25))]


## A clip that plays its first frames once and then keeps the rest breathing.
static func _held(key: String, t: float) -> Array:
	var seq: Array = CLIPS[key]
	var timing: Dictionary = TIMING[key]
	var intro: int = timing.intro
	var frame := int(t * timing.fps + 0.0001)
	if frame < intro:
		return seq[maxi(0, frame)]
	var held: float = t - intro / float(timing.fps)
	return seq[intro + int(held * timing.loop_fps) % (seq.size() - intro)]


## A clip spread over an action whose progress t runs from 0 to 1.
static func _span(key: String, t: float) -> Array:
	var seq: Array = CLIPS[key]
	return seq[clampi(int(t * seq.size()), 0, seq.size() - 1)]


static func _loop(key: String, t: float, per_second: float) -> Array:
	var seq: Array = CLIPS[key]
	return seq[posmod(int(t * per_second + 0.0001), seq.size())]


static func dash_key(f: Dictionary, heading := Vector2.ZERO) -> String:
	if heading.is_zero_approx():
		heading = f.get("vel", Vector2.ZERO)
		if heading.length() < 1.0:
			heading = f.get("aim", Vector2.ZERO)
		if heading.is_zero_approx():
			heading = Vector2(f.get("facing", 1), 0)
	return DASH_HEADINGS[2 + roundi(atan2(heading.y, absf(heading.x)) / (PI * .25))]


## The frame for an action. `t` is what render/cast.gd already computes: seconds
## for the open-ended actions, progress from 0 to 1 for dodge, shot, blade, power and fall.
static func pose(f: Dictionary, action: String, t: float, heading := Vector2.ZERO) -> Array:
	var grounded: bool = f.get("grounded", true)
	match action:
		"run":
			var strides: float = TIMING.walk.cycles * R.HEROES.mizu.run / 465.0
			return _loop("walk", t, strides * CLIPS.walk.size())
		"jump", "fall", "aim":
			var key := action + (_elevation(f) if action == "aim" else "")
			return _held(key, t)
		"land":
			return CLIPS.land[clampi(int(t * TIMING.land.fps), 0, CLIPS.land.size() - 1)]
		"crouch":
			if absf(f.get("vel", Vector2.ZERO).x) > 12.0:
				return _loop("crouch_walk", t, TIMING.crouch_walk.cycles * CLIPS.crouch_walk.size())
			return _held("crouch", t)
		"wall":
			return _loop("wall", t, TIMING.wall.fps)
		"shoot":
			return _span("shoot" + _elevation(f), t)
		"dash":
			return _span(dash_key(f, heading), t)
		"melee":
			return _span("melee" if grounded else "air_melee", t)
		"death":
			return _span("death", t)
		"ult":
			# Draw stance until the impact tick, the lunge while the blade cuts, then the hold.
			var stats: Dictionary = R.HEROES.mizu
			var split: float = float(stats.impact) / stats.ult
			var lunge_end: float = float(stats.impact + R.LUNGE) / stats.ult
			var wind: int = TIMING.ult.wind
			var lunge: int = TIMING.ult.lunge
			var seq: Array = CLIPS.ult
			if t < split:
				return seq[mini(wind - 1, int(t / split * wind))]
			if t < lunge_end:
				return seq[wind + mini(lunge - 1, int((t - split) / (lunge_end - split) * lunge))]
			var rest := seq.size() - wind - lunge
			return seq[wind + lunge + mini(rest - 1, int((t - lunge_end) / (1.0 - lunge_end) * rest))]
	return _loop("idle", t, TIMING.idle.fps)


## The Sombra armada: standing while it waits, mid-lunge when it cuts.
static func echo(ready: bool, ratio: float) -> Array:
	if not ready:
		return CLIPS.idle[0]
	return CLIPS.ult[TIMING.ult.wind + (1 if ratio < 0.5 else 3)]
