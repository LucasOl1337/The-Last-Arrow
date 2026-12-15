extends RefCounted

## Render-only snapshots. The authoritative match, inputs, RNG and score never
## go through this object on playback.
const Maps := preload("res://sim/maps.gd")
const Rules := preload("res://sim/rules.gd")
const WINDOW := 300
const STEP := 4
const RATE := 0.60
const HOLD := 0.72
var _recent: Array = []
var _highlight: Array = []
var _events: Array = []
var _elapsed := 0.0
var _cursor := -1


func reset() -> void:
	_recent.clear()
	_highlight.clear()
	_events.clear()
	start()


func record(state: Dictionary, events: Array) -> void:
	if not _recent.is_empty() and (state.round != _recent.back().state.round \
			or state.get("wave", 0) != _recent.back().state.get("wave", 0)):
		_recent.clear()
		_events.clear()
	if state.phase == "countdown":
		return
	var killed := false
	for e in events:
		if e.type in ["kill", "mob_down"]:
			killed = true
		if e.type not in ["round", "victory"]:
			_events.append(e.duplicate())
	if state.phase != "playing" and not killed:
		return
	if not killed and not _recent.is_empty() and state.tick - _recent.back().state.tick < STEP:
		return
	_recent.append({"state": state.duplicate(true), "events": _events})
	_events = []
	while _recent.size() > 1 and state.tick - _recent[0].state.tick > WINDOW:
		_recent.pop_front()
	if killed:
		# Frozen snapshots are immutable. A Caçada can continue long after its last kill.
		_highlight = _recent.duplicate()


func available() -> bool:
	return _highlight.size() > 1


func start() -> void:
	_elapsed = 0.0
	_cursor = -1


func duration() -> float:
	if not available():
		return 0.0
	return (_highlight.back().state.tick - _highlight[0].state.tick) * Rules.DT / RATE + HOLD


func advance(delta: float) -> Dictionary:
	if not available():
		return {"finished": true, "events": [], "state": {}, "progress": 1.0}
	_elapsed = clampf(_elapsed + delta, 0, duration())
	var tick: float = _highlight[0].state.tick + _elapsed * RATE * Rules.HZ
	var emitted := []
	while _cursor + 1 < _highlight.size() and _highlight[_cursor + 1].state.tick <= tick + .00001:
		_cursor += 1
		emitted.append_array(_highlight[_cursor].events)
	var state: Dictionary = _highlight[_cursor].state
	if _cursor + 1 < _highlight.size():
		var next: Dictionary = _highlight[_cursor + 1].state
		var fraction: float = (tick - state.tick) / maxf(1, next.tick - state.tick)
		state = blend(state, next, fraction)
	return {"state": state, "events": emitted, "progress": _elapsed / duration(), "finished": _elapsed >= duration()}


## Across an edge the apparent displacement is short. Never sweep a respawn
## through the arena, and never resurrect an arrow that no longer exists.
static func blend(a: Dictionary, b: Dictionary, t: float, latest := false) -> Dictionary:
	if a.is_empty() or a.round != b.round or a.fighters.size() != b.fighters.size() or t >= 1:
		return b
	var base := b if latest else a
	var other := a if latest else b
	var alpha := 1.0 - clampf(t, 0, 1) if latest else clampf(t, 0, 1)
	var view := base.duplicate()
	view.fighters = []
	for src: Dictionary in base.fighters:
		var dst: Dictionary = other.fighters[src.id]
		var f := src.duplicate()
		if src.alive == dst.alive:
			var jump := Maps.delta(src.pos, dst.pos)
			if not (src.get("hero", "") == "nyx" and jump.length_squared() > 110.0 * 110.0):
				f.pos = Maps.wrap_pos(src.pos + jump * alpha)
			if src.action == dst.action:
				f.anim = lerpf(src.anim, dst.anim, alpha)
		view.fighters.append(f)
	var index := {}
	for arrow in other.arrows:
		index[arrow.id] = arrow
	view.arrows = []
	for src: Dictionary in base.arrows:
		var arrow := src.duplicate()
		if index.has(src.id):
			var dst: Dictionary = index[src.id]
			arrow.pos = Maps.wrap_pos(src.pos + Maps.delta(src.pos, dst.pos) * alpha)
			arrow.angle = lerp_angle(src.angle, dst.angle, alpha)
		view.arrows.append(arrow)
	if base.has("monsters"):
		view.monsters = []
		index.clear()
		for mob in other.monsters:
			index[mob.id] = mob
		for src: Dictionary in base.monsters:
			var mob := src.duplicate()
			if index.has(src.id):
				mob.pos = Maps.wrap_pos(src.pos + Maps.delta(src.pos, index[src.id].pos) * alpha)
			view.monsters.append(mob)
	return view
