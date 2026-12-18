extends RefCounted

## Isolated prototype state machine for Modo Dev "Protótipo Impacto".
## Pure observation and presentation timing: NEVER mutates simulation rules,
## physics, hitboxes, inputs, scoring, Engine.time_scale or round duration.
const Maps := preload("res://sim/maps.gd")
const Rules := preload("res://sim/rules.gd")

## Subtle post-elimination zoom peak (within 2-4% reference -> +3.8% for clear TV readability).
const ZOOM_PEAK := 1.038
## Brief perceptible slow-motion visual rate on round-ending fatal blow.
const SLOW_SCALE := 0.20
## Fatal presentation envelope after existing hitstop finishes (seconds, real time).
const FATAL_IN := 0.07
const FATAL_HOLD := 0.30
const FATAL_OUT := 0.22
const FATAL_TOTAL := FATAL_IN + FATAL_HOLD + FATAL_OUT
## Matches the 7-tick existing hitstop (~58 ms) when matchover freezes _physics_process.
const MATCHOVER_HITSTOP_HOLD := 7.0 * Rules.DT

const ARROW_CAUSES := ["arrow", "drill", "bolt"]
const PROJECTILE_CAUSES := ["arrow", "drill", "bolt", "bomb"]
const UNARMED_CAUSES := ["melee", "stomp", "mizu", "echo", "storm", "itachi_opus"]
const COMPETITIVE_ROUND_MODES := ["versus", "last"]

var enabled := false
var fatal_active := false
var fatal_zoom := 1.0
var fatal_slow := 1.0
var fatal_anchor := Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.5)
var unarmed_victory := false
var unarmed_winner := -1
var unarmed_cause := ""

var _fatal_t := 0.0
var _matchover_hold := 0.0
var _round := -1
var _last_phase := ""
var _prev_arrows := {}
var _prev_echoes: Array[Dictionary] = []
var _decisive_kills: Array[Dictionary] = []
var _anim_display := {}
var _anim_initialized := false


func reset() -> void:
	fatal_active = false
	fatal_zoom = 1.0
	fatal_slow = 1.0
	fatal_anchor = Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.5)
	unarmed_victory = false
	unarmed_winner = -1
	unarmed_cause = ""
	_fatal_t = 0.0
	_matchover_hold = 0.0
	_round = -1
	_last_phase = ""
	_prev_arrows.clear()
	_prev_echoes.clear()
	_decisive_kills.clear()
	_anim_display.clear()
	_anim_initialized = false


func _reset_round_tracking(round_num: int) -> void:
	fatal_active = false
	fatal_zoom = 1.0
	fatal_slow = 1.0
	unarmed_victory = false
	unarmed_winner = -1
	unarmed_cause = ""
	_fatal_t = 0.0
	_matchover_hold = 0.0
	_round = round_num
	_decisive_kills.clear()
	_anim_display.clear()
	_anim_initialized = false


func observe(events: Array, state: Dictionary, motion_enabled: bool, allow_fatal := true) -> Dictionary:
	var out := {
		"fx": [],
		"audio": [],
		"suppress_base": {},
		"unarmed_victory": false,
		"unarmed_winner": -1,
		"unarmed_cause": "",
		"perfect_catch_actors": [],
		"fatal_triggered": false,
	}
	if not enabled or state.is_empty():
		return out

	var round_num: int = state.get("round", 0)
	var phase: String = state.get("phase", "")
	if round_num != _round or (phase == "countdown" and _last_phase != "countdown"):
		_reset_round_tracking(round_num)
		_prev_arrows.clear()
		_prev_echoes.clear()

	var competitive_round: bool = not state.get("training", false) and state.get("mode", "") in COMPETITIVE_ROUND_MODES
	var alive_count := _alive_count(state)
	var phase_just_ended: bool = phase in ["roundover", "matchover"] and _last_phase not in ["roundover", "matchover"]
	var round_ending_kill_tick: bool = competitive_round and phase_just_ended and alive_count <= 1

	var tick_kills: Array[Dictionary] = []
	for e: Dictionary in events:
		match e.get("type", ""):
			"kill":
				var cause: String = e.get("cause", "")
				var actor: int = e.get("actor", -1)
				var target: int = e.get("target", -1)
				var pos: Vector2 = e.get("pos", Vector2.ZERO)
				var dir := resolve_hit_dir(e, events, state)
				var is_arrow := cause in ARROW_CAUSES
				var is_fatal := allow_fatal and round_ending_kill_tick
				var ammo_empty := _fighter_ammo_empty(state, actor)
				var entry := {
					"actor": actor,
					"target": target,
					"cause": cause,
					"pos": pos,
					"dir": dir,
					"attacker_ammo_empty": ammo_empty,
				}
				tick_kills.append(entry)
				out.fx.append({
					"kind": "fatal_hit" if is_fatal else ("arrow_hit" if is_arrow else "melee_hit"),
					"pos": pos,
					"dir": dir,
					"actor": actor,
					"target": target,
					"cause": cause,
				})
				if is_arrow:
					out.audio.append({"cue": "arrow_hit", "pitch": 1.0, "gain": 0.0})
					out.suppress_base["kill_arrow"] = true
				elif cause in UNARMED_CAUSES:
					out.audio.append({"cue": "melee_hit", "pitch": 1.0, "gain": -1.5})
				if is_fatal:
					out.audio.append({"cue": "fatal_accent", "pitch": 1.0, "gain": 0.0})
			"catch":
				var actor: int = e.get("actor", -1)
				var pos: Vector2 = e.get("pos", Vector2.ZERO)
				var catch_info := _resolve_catch_info(e, state)
				var is_perfect: bool = catch_info.perfect
				out.fx.append({
					"kind": "catch_perfect" if is_perfect else "catch_sig",
					"pos": pos,
					"dir": catch_info.dir,
					"actor": actor,
					"target": e.get("target", -1),
					"arrow_kind": e.get("kind", "normal"),
					"perfect": is_perfect,
				})
				out.audio.append({
					"cue": "catch_perfect" if is_perfect else "catch_sig",
					"pitch": 1.0,
					"gain": 0.0,
				})
				out.suppress_base["catch"] = true
				if is_perfect:
					out.perfect_catch_actors.append(actor)
			"impact":
				var dir: Vector2 = e.get("dir", Vector2.RIGHT)
				if dir.length_squared() < 0.0001:
					dir = Vector2.RIGHT
				else:
					dir = dir.normalized()
				out.fx.append({
					"kind": "surface_impact",
					"pos": e.get("pos", Vector2.ZERO),
					"dir": dir,
					"actor": e.get("actor", -1),
					"arrow_kind": e.get("kind", "normal"),
					"material": _material(state),
				})
			"shield_break":
				var pos: Vector2 = e.get("pos", Vector2.ZERO)
				var dir := _resolve_shield_dir(e, state)
				out.fx.append({
					"kind": "arrow_hit",
					"pos": pos,
					"dir": dir,
					"actor": e.get("actor", -1),
					"target": e.get("actor", -1),
					"cause": "shield_break",
				})
				out.audio.append({"cue": "arrow_hit", "pitch": 1.18, "gain": -2.5})

	# Track decisive kills ONLY when survivor count has reached <= 1.
	# Intermediate kills in 3/4 player matches (alive > 1) are never decisive.
	if competitive_round and not tick_kills.is_empty():
		if alive_count <= 1:
			_decisive_kills = tick_kills.duplicate(true)
		else:
			_decisive_kills.clear()

	# Round ended transition: confirm fatal slow-mo/zoom and empty-quiver victory.
	if competitive_round and phase_just_ended and not _decisive_kills.is_empty():
		var anchor_kill := _pick_anchor_kill(_decisive_kills, state.get("winner", -1))
		if allow_fatal and not anchor_kill.is_empty():
			_start_fatal(anchor_kill.pos, phase == "matchover", motion_enabled)
			out.fatal_triggered = true
			if not round_ending_kill_tick:
				# Round ended after LAST_STAND delay; add fatal accent punctuation now.
				out.audio.append({"cue": "fatal_accent", "pitch": 1.0, "gain": -0.5})
		var unarmed := evaluate_unarmed_victory(state, _decisive_kills)
		if unarmed.ok:
			unarmed_victory = true
			unarmed_winner = unarmed.winner
			unarmed_cause = unarmed.cause
			out.unarmed_victory = true
			out.unarmed_winner = unarmed.winner
			out.unarmed_cause = unarmed.cause
			var wpos: Vector2 = state.fighters[unarmed.winner].pos if unarmed.winner < state.fighters.size() else anchor_kill.pos
			out.fx.append({
				"kind": "unarmed_victory",
				"pos": wpos,
				"dir": Vector2.UP,
				"actor": unarmed.winner,
				"cause": unarmed.cause,
			})
			out.audio.append({"cue": "unarmed_victory", "pitch": 1.0, "gain": 0.0})
			if phase == "roundover":
				out.suppress_base["round"] = true

	_last_phase = phase
	_snapshot(state)
	return out


func filter_base_events(events: Array, suppress: Dictionary) -> Array:
	if suppress.is_empty():
		return events
	var kept: Array = []
	for e: Dictionary in events:
		var t: String = e.get("type", "")
		if t == "catch" and suppress.get("catch", false):
			continue
		if t == "round" and suppress.get("round", false):
			continue
		if t == "kill" and suppress.get("kill_arrow", false) and e.get("cause", "") in ARROW_CAUSES:
			continue
		kept.append(e)
	return kept


func _start_fatal(pos: Vector2, is_matchover: bool, _motion_enabled: bool) -> void:
	fatal_active = true
	_fatal_t = 0.0
	_matchover_hold = MATCHOVER_HITSTOP_HOLD if is_matchover else 0.0
	fatal_anchor = Maps.wrap_pos(pos).clamp(Vector2.ZERO, Vector2(Maps.WIDTH, Maps.HEIGHT))
	fatal_zoom = 1.0
	fatal_slow = 1.0
	_anim_display.clear()
	_anim_initialized = false


func advance(dt: float, hitstop_active: bool, state: Dictionary, motion_enabled: bool) -> Dictionary:
	if not enabled or not fatal_active or state.is_empty():
		fatal_zoom = 1.0
		fatal_slow = 1.0
		return {
			"visual_dt": dt,
			"slow_scale": 1.0,
			"zoom": 1.0,
			"transform": Transform2D.IDENTITY,
			"active": false,
		}

	var phase: String = state.get("phase", "")
	var round_num: int = state.get("round", 0)
	if round_num != _round or phase == "countdown" or phase == "playing":
		fatal_active = false
		fatal_zoom = 1.0
		fatal_slow = 1.0
		_anim_display.clear()
		_anim_initialized = false
		return {
			"visual_dt": dt,
			"slow_scale": 1.0,
			"zoom": 1.0,
			"transform": Transform2D.IDENTITY,
			"active": false,
		}

	# Leverage existing hitstop cleanly without stacking freezes.
	if hitstop_active:
		fatal_zoom = 1.0
		fatal_slow = 1.0
		return {
			"visual_dt": dt,
			"slow_scale": 1.0,
			"zoom": 1.0,
			"transform": Transform2D.IDENTITY,
			"active": true,
		}

	if _matchover_hold > 0.0:
		_matchover_hold = maxf(0.0, _matchover_hold - dt)
		fatal_zoom = 1.0
		fatal_slow = 1.0
		return {
			"visual_dt": dt,
			"slow_scale": 1.0,
			"zoom": 1.0,
			"transform": Transform2D.IDENTITY,
			"active": true,
		}

	_fatal_t += dt
	if _fatal_t >= FATAL_TOTAL:
		fatal_active = false
		fatal_zoom = 1.0
		fatal_slow = 1.0
		_anim_display.clear()
		_anim_initialized = false
		return {
			"visual_dt": dt,
			"slow_scale": 1.0,
			"zoom": 1.0,
			"transform": Transform2D.IDENTITY,
			"active": false,
		}

	var hold_end := FATAL_IN + FATAL_HOLD
	if _fatal_t < FATAL_IN:
		var u := _smooth(_fatal_t / FATAL_IN)
		fatal_slow = SLOW_SCALE
		fatal_zoom = lerpf(1.0, ZOOM_PEAK, u) if motion_enabled else 1.0
	elif _fatal_t < hold_end:
		fatal_slow = SLOW_SCALE
		fatal_zoom = ZOOM_PEAK if motion_enabled else 1.0
	else:
		var u := _smooth((_fatal_t - hold_end) / FATAL_OUT)
		fatal_slow = lerpf(SLOW_SCALE, 1.0, u)
		fatal_zoom = lerpf(ZOOM_PEAK, 1.0, u) if motion_enabled else 1.0

	return {
		"visual_dt": dt * fatal_slow,
		"slow_scale": fatal_slow,
		"zoom": fatal_zoom,
		"transform": camera_transform(),
		"active": true,
	}


## Presentation-only anim pacing during roundover slow-motion so death &
## follow-through poses genuinely slow down without mutating arena.state.
func present_state(state: Dictionary, visual_dt: float) -> Dictionary:
	if not enabled or not fatal_active or state.is_empty() or state.get("phase", "") != "roundover":
		return state
	if not _anim_initialized:
		_anim_initialized = true
		_anim_display.clear()
		for f: Dictionary in state.get("fighters", []):
			_anim_display[f.id] = float(f.get("anim", 0.0))
	var hold_end := FATAL_IN + FATAL_HOLD
	var blend_out := clampf((_fatal_t - hold_end) / FATAL_OUT, 0.0, 1.0) if _fatal_t > hold_end else 0.0
	var view := state.duplicate()
	var fighters: Array = []
	for f: Dictionary in state.fighters:
		var copy := f.duplicate()
		var cur: float = _anim_display.get(f.id, float(f.anim)) + visual_dt
		if blend_out > 0.0:
			cur = lerpf(cur, float(f.anim), _smooth(blend_out))
		_anim_display[f.id] = cur
		copy.anim = cur
		fighters.append(copy)
	view.fighters = fighters
	return view


## Subtle zoom anchored at fatal_anchor: T(anchor) == anchor, never exposes
## viewport borders, never clips the target, and restores to IDENTITY cleanly.
func camera_transform() -> Transform2D:
	return compute_zoom_transform(fatal_zoom, fatal_anchor)


static func compute_zoom_transform(zoom: float, anchor: Vector2) -> Transform2D:
	if zoom <= 1.0001:
		return Transform2D.IDENTITY
	var a := anchor.clamp(Vector2.ZERO, Vector2(Maps.WIDTH, Maps.HEIGHT))
	var origin := Vector2(
		clampf(a.x * (1.0 - zoom), Maps.WIDTH * (1.0 - zoom), 0.0),
		clampf(a.y * (1.0 - zoom), Maps.HEIGHT * (1.0 - zoom), 0.0)
	)
	return Transform2D(Vector2(zoom, 0.0), Vector2(0.0, zoom), origin)


## Strictly identifies a round victory won with an EMPTY QUIVER via non-arrow
## combat (e.g. melee/stomp/ability). Rules out hitting the last arrow, victim
## confusion, environment (curtain/monster), suicide and draws.
static func evaluate_unarmed_victory(state: Dictionary, decisive_kills: Array[Dictionary]) -> Dictionary:
	var none := {"ok": false, "winner": -1, "cause": ""}
	if state.get("training", false) or state.get("mode", "") not in COMPETITIVE_ROUND_MODES:
		return none
	var winner: int = state.get("winner", -1)
	if winner < 0 or winner >= state.get("fighters", []).size():
		return none
	var winner_fighter: Dictionary = state.fighters[winner]
	if not winner_fighter.get("alive", false):
		return none
	var matched_cause := ""
	for k: Dictionary in decisive_kills:
		var actor: int = k.get("actor", -1)
		var target: int = k.get("target", -1)
		var cause: String = k.get("cause", "")
		if actor != winner or target == winner or actor < 0:
			continue
		if cause in PROJECTILE_CAUSES:
			# Winner scored a decisive projectile/arrow kill (e.g. firing last arrow) -> NOT unarmed!
			return none
		if cause in UNARMED_CAUSES and k.get("attacker_ammo_empty", false):
			matched_cause = cause
	if matched_cause.is_empty():
		return none
	return {"ok": true, "winner": winner, "cause": matched_cause}


func resolve_hit_dir(e: Dictionary, events: Array, state: Dictionary) -> Vector2:
	var cause: String = e.get("cause", "")
	var actor: int = e.get("actor", -1)
	var target: int = e.get("target", -1)
	var pos: Vector2 = e.get("pos", Vector2.ZERO)

	if cause in ARROW_CAUSES:
		# 1. Held twitch arrow belonging to this target.
		for aid in _prev_arrows:
			var pa: Dictionary = _prev_arrows[aid]
			if pa.held == target and (actor < 0 or pa.owner == actor):
				return _dir_from_arrow(pa)
		# 2. Closest flying arrow owned by actor from previous tick.
		var best_prev := _closest_prev_arrow(pos, actor, "")
		if not best_prev.is_empty():
			return _dir_from_arrow(best_prev)
		# 3. Live or just-dropped arrow in current state.
		var best_cur := _closest_state_arrow(state, pos, actor)
		if not best_cur.is_empty():
			var v: Vector2 = best_cur.get("vel", Vector2.ZERO)
			if not best_cur.get("stuck", false) and v.length_squared() > 1.0:
				return v.normalized()
			return Vector2.from_angle(float(best_cur.get("angle", 0.0)))
		# 4. Point-blank shot fired on the exact same tick.
		for ev: Dictionary in events:
			if ev.get("type", "") == "shoot" and ev.get("actor", -1) == actor:
				var sd: Vector2 = ev.get("dir", Vector2.ZERO)
				if sd.length_squared() > 0.0001:
					return sd.normalized()

	elif cause in ["melee", "mizu"]:
		var attacker := _fighter(state, actor)
		if not attacker.is_empty():
			var aim: Vector2 = attacker.get("aim", Vector2.ZERO)
			if aim.length_squared() > 0.0001:
				return aim.normalized()
			var delta := Maps.delta(attacker.pos, pos)
			if delta.length_squared() > 0.0001:
				return delta.normalized()

	elif cause == "echo":
		var echo_dir := _closest_echo_dir(state, pos, actor)
		if echo_dir.length_squared() > 0.0001:
			return echo_dir.normalized()

	elif cause == "stomp":
		var attacker := _fighter(state, actor)
		var sx := clampf(float(attacker.get("vel", Vector2.ZERO).x) / 900.0, -0.35, 0.35) if not attacker.is_empty() else 0.0
		return Vector2(sx, 1.0).normalized()

	elif cause in ["bomb", "storm", "vyra"]:
		for ev: Dictionary in events:
			if ev.get("type", "") == "explosion" and ev.get("kind", "") == cause:
				var blast := Maps.delta(ev.get("pos", pos), pos)
				if blast.length_squared() > 0.0001:
					return blast.normalized()
		var attacker := _fighter(state, actor)
		if not attacker.is_empty():
			var d := Maps.delta(attacker.pos, pos)
			if d.length_squared() > 0.0001:
				return d.normalized()

	elif cause == "curtain":
		return Vector2.RIGHT if pos.x < Maps.WIDTH * 0.5 else Vector2.LEFT

	# General fallback: attacker -> victim delta, else facing.
	var fallback_attacker := _fighter(state, actor)
	if not fallback_attacker.is_empty():
		var d := Maps.delta(fallback_attacker.pos, pos)
		if d.length_squared() > 0.0001:
			return d.normalized()
		return Vector2(float(fallback_attacker.get("facing", 1)), 0.0)
	return Vector2.RIGHT


func _resolve_catch_info(e: Dictionary, state: Dictionary) -> Dictionary:
	var actor: int = e.get("actor", -1)
	var owner: int = e.get("target", -1)
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	var kind: String = e.get("kind", "normal")
	# Twitch catch: arrow was held on this fighter in the previous tick.
	for aid in _prev_arrows:
		var pa: Dictionary = _prev_arrows[aid]
		if pa.held == actor and (owner < 0 or pa.owner == owner):
			return {"dir": _dir_from_arrow(pa), "perfect": true}
	var closest := _closest_prev_arrow(pos, owner, kind)
	if not closest.is_empty():
		return {"dir": _dir_from_arrow(closest), "perfect": false}
	var shooter := _fighter(state, owner)
	if not shooter.is_empty():
		var d := Maps.delta(shooter.pos, pos)
		if d.length_squared() > 0.0001:
			return {"dir": d.normalized(), "perfect": false}
	var catcher := _fighter(state, actor)
	if not catcher.is_empty():
		return {"dir": Vector2(-float(catcher.get("facing", 1)), 0.0), "perfect": false}
	return {"dir": Vector2.RIGHT, "perfect": false}


func _resolve_shield_dir(e: Dictionary, state: Dictionary) -> Vector2:
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	var best := _closest_prev_arrow(pos, -1, "")
	if not best.is_empty():
		return _dir_from_arrow(best)
	var f := _fighter(state, e.get("actor", -1))
	if not f.is_empty():
		return Vector2(-float(f.get("facing", 1)), 0.0)
	return Vector2.RIGHT


func _snapshot(state: Dictionary) -> void:
	var next_arrows := {}
	for a: Dictionary in state.get("arrows", []):
		var id: int = a.get("id", -1)
		if id < 0:
			continue
		var vel: Vector2 = a.get("vel", Vector2.ZERO)
		var prev: Dictionary = _prev_arrows.get(id, {})
		var flight_vel: Vector2 = vel if (not a.get("stuck", false) and vel.length_squared() > 1.0) \
			else prev.get("flight_vel", Vector2.from_angle(float(a.get("angle", 0.0))) * Rules.SPEED)
		next_arrows[id] = {
			"pos": a.get("pos", Vector2.ZERO),
			"vel": vel,
			"flight_vel": flight_vel,
			"angle": float(a.get("angle", 0.0)),
			"owner": int(a.get("owner", -1)),
			"kind": str(a.get("kind", "normal")),
			"stuck": bool(a.get("stuck", false)),
			"held": int(a.get("held", -1)),
		}
	_prev_arrows = next_arrows
	_prev_echoes.clear()
	for ec: Dictionary in state.get("echoes", []):
		_prev_echoes.append({
			"pos": ec.get("pos", Vector2.ZERO),
			"owner": int(ec.get("owner", -1)),
			"aim": ec.get("aim", Vector2.RIGHT),
		})


static func _dir_from_arrow(pa: Dictionary) -> Vector2:
	var fv: Vector2 = pa.get("flight_vel", Vector2.ZERO)
	if fv.length_squared() > 1.0:
		return fv.normalized()
	return Vector2.from_angle(float(pa.get("angle", 0.0)))


func _closest_prev_arrow(pos: Vector2, owner: int, kind: String) -> Dictionary:
	var best := {}
	var best_d2 := 200.0 * 200.0
	for aid in _prev_arrows:
		var pa: Dictionary = _prev_arrows[aid]
		if owner >= 0 and pa.owner != owner:
			continue
		if not kind.is_empty() and pa.kind != kind:
			continue
		if pa.stuck and pa.held < 0:
			continue
		var d2 := Maps.delta(pa.pos, pos).length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best = pa
	return best


static func _closest_state_arrow(state: Dictionary, pos: Vector2, owner: int) -> Dictionary:
	var best := {}
	var best_d2 := 200.0 * 200.0
	for a: Dictionary in state.get("arrows", []):
		if owner >= 0 and a.get("owner", -1) != owner:
			continue
		var d2 := Maps.delta(a.get("pos", Vector2.ZERO), pos).length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best = a
	return best


func _closest_echo_dir(state: Dictionary, pos: Vector2, owner: int) -> Vector2:
	var best := Vector2.ZERO
	var best_d2 := INF
	for list: Array in [_prev_echoes, state.get("echoes", [])]:
		for ec: Dictionary in list:
			if owner >= 0 and ec.get("owner", -1) != owner:
				continue
			var d2 := Maps.delta(ec.get("pos", Vector2.ZERO), pos).length_squared()
			if d2 < best_d2:
				best_d2 = d2
				best = ec.get("aim", Vector2.ZERO)
	return best


static func _pick_anchor_kill(kills: Array[Dictionary], winner: int) -> Dictionary:
	for k: Dictionary in kills:
		if winner >= 0 and k.get("actor", -1) == winner:
			return k
	return kills.back() if not kills.is_empty() else {}


static func _fighter(state: Dictionary, id: int) -> Dictionary:
	var fighters: Array = state.get("fighters", [])
	if id >= 0 and id < fighters.size():
		return fighters[id]
	return {}


static func _fighter_ammo_empty(state: Dictionary, id: int) -> bool:
	var f := _fighter(state, id)
	if f.is_empty():
		return false
	return f.get("ammo", []).is_empty()


static func _alive_count(state: Dictionary) -> int:
	var n := 0
	for f: Dictionary in state.get("fighters", []):
		if f.get("alive", false):
			n += 1
	return n


static func _material(state: Dictionary) -> String:
	var arena: String = str(state.get("level", state.get("map", "")))
	if arena.begins_with("ice") or arena == "rift5":
		return "ice"
	if arena == "canopy" or arena == "rift3":
		return "wood"
	return "stone"


static func _smooth(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)
