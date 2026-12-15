extends RefCounted

const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const Arsenal = preload("res://sim/arsenal.gd")
const Variants = preload("res://sim/variants.gd")

var grid: Maps
var events: Array
var gimmicks: Variant = null
var variants: Dictionary = {}


func _init(map_data: Maps, log: Array, gimmick_engine: Variant = null, active_variants: Dictionary = {}) -> void:
	grid = map_data
	events = log
	gimmicks = gimmick_engine
	variants = active_variants


static func fresh() -> Dictionary:
	return {
		"wall": 0, "steer_lock": 0, "buffer": 0, "coyote": 0, "jump_cut": false,
		"dash": 0, "dash_age": 0, "dash_long": 0, "boost": false, "dash_x": 0, "air_dash": true, "previous": Vector2.ZERO,
		"shot": 0, "fire": false, "melee": 0, "ult": -1, "respawn": 0,
		"kazan_burst": false, "kazan_wall": false, "nyx_dest": Vector2.ZERO,
		"ledge": 0, "ledge_cd": 0, "ledge_away": 0, "ledge_hold": 0, "wing_cd": 0, "catch_delay": 0,
		"detonate": false, "trigger_cd": 0, "prism_move": 0.0,
		"air_jump": true, "dash_saved": false, "dash_was_active": false, "frozen": 0,
		"regen_arrow": 0, "regen_shield": 0, "corpse_fuse": -1, "corpse_used": false,
		"ghost_spawned": false,
		"cursed_kill": "", "clumsy_drop": "",
	}


## Collision-safe blink target along `dir` up to `max_range`. Steps back from
## max range so Nyx can phase cleanly across thin walls without ever entering solid.
func blink_target(origin: Vector2, dir: Vector2, max_range: float, half: Vector2) -> Vector2:
	var heading := dir.normalized() if not dir.is_zero_approx() else Vector2.RIGHT
	var steps := maxi(1, ceili(max_range / 6.0))
	for i in range(steps, -1, -1):
		var candidate := Maps.wrap_pos(origin + heading * (max_range * float(i) / float(steps)))
		if not grid.blocked(candidate, half) and (gimmicks == null or not gimmicks.blocked_dynamic(candidate, half)):
			return candidate
	return origin


func advance(f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	var stats: Dictionary = R.HEROES[f.hero]
	var has_v := not variants.is_empty()
	if m.get("frozen", 0) > 0:
		m.frozen -= 1
		_tick_timers(f, m, stats)
		f.vel.x = 0.0
		_integrate(f, m)
		f.action = "idle"
		f.anim += R.DT
		return
	var move := R.direction(input, "move")
	var pointer := R.direction(input, "aim")
	var jump: bool = input.get("jump", false)
	var dash: bool = input.get("dash", false) and not (has_v and Variants.is_active(variants, "NoDodging", f.id))
	var action: String = f.action
	f.directional = input.get("directional", false) and not (has_v and Variants.is_active(variants, "FreeAiming", f.id))
	var was_dash: bool = m.dash > 0
	var ending_dash: bool = m.dash == 1 and not m.boost
	_tick_timers(f, m, stats)
	if ending_dash:
		# End the burst on its last tick. Keep the requested running direction,
		# not a second, uncontrolled slide. A dash jump owns its own velocity.
		if is_zero_approx(move.x) or signf(move.x) != signf(f.vel.x):
			f.vel.x = 0.0
		else:
			f.vel.x = clampf(f.vel.x, -stats.run, stats.run)
		f.vel.y = 0.0
	m.detonate = false
	m.prism_move = move.x
	if was_dash and m.dash == 0 and has_v and Variants.is_active(variants, "CursedDodges", f.id) and not m.get("dash_saved", false):
		m.cursed_kill = "cursed_dodge"
	if has_v:
		_tick_regen(f, m)
	if f.get("imprisoned", false):
		f.charging = false
		m.fire = false
		m.ledge = 0
		f.vel = Vector2.ZERO
		f.action = "idle"
		f.anim += R.DT
		return
	var locked: bool = m.melee > 0 or m.ult >= 0
	if not locked and input.get("shoot", false) and m.trigger_cd == 0:
		m.detonate = true
	# Keep the bow in its release pose even if the sticks return to centre
	# during recovery. A new attack still reads its own direction immediately.
	if not locked and (m.shot == 0 or input.get("melee", false) or input.get("ult", false)):
		if not pointer.is_zero_approx():
			f.aim = pointer.normalized()
		elif not move.is_zero_approx():
			f.aim = move.normalized()
		elif not f.charging:
			f.aim = Vector2(f.facing, 0)
	if not locked and absf(move.x) > 0.1:
		f.facing = int(signf(move.x))
	if not locked and absf(f.aim.x) > 0.1 and (f.charging or input.get("shoot", false)
			or input.get("shoot_held", false) or input.get("melee", false) or input.get("ult", false)):
		f.facing = int(signf(f.aim.x))

	_stretch_dash(f, m, input)
	m.coyote = 12 if f.grounded else maxi(0, m.coyote - 1)
	m.buffer = 12 if jump and not locked else maxi(0, m.buffer - 1)
	_set_height(f, input.get("crouch", false) and f.grounded and not jump and not dash
			and not locked and m.dash == 0 and not input.get("ult", false))
	m.previous = f.pos
	if f.grounded:
		m.air_dash = true
		m.air_jump = true
	if m.ledge != 0:
		if _step_ledge(f, m, stats, move, jump, dash, input):
			_bow(f, m, stats, input)
			_update_cloak(f, m, jump)
			f.action = _action(f, m)
			f.anim = f.anim + R.DT if f.action == action and not m.fire else 0.0
			return
	var launch := false
	if not locked and m.dash == 0:
		if dash and f.dash_cd <= 0.0 and m.air_dash:
			_begin_dash(f, m, stats, move, input)
		elif input.get("ult", false) and f.ult_cd <= 0.0 and f.half == R.HALF:
			_begin_ult(f, m, stats)
		elif input.get("melee", false) and f.melee_cd <= 0.0:
			m.melee = stats.melee
			f.melee_cd = stats.melee_cd
			f.charging = false
			events.append({"type": "melee", "actor": f.id, "pos": f.pos, "dir": f.aim,
					"kind": f.hero, "radius": stats.reach})
	elif jump and m.dash > 0 and m.dash_x != 0 and not m.boost and f.half == R.HALF:
		# Only a fresh press after a horizontal dodge triggers the launch.
		# Preserve the remaining catch window but resume gravity immediately.
		var rebound: bool = m.wall == m.dash_x or grid.blocked(
				f.pos + Vector2(f.vel.x * R.DT, 0), f.half)
		if rebound or f.grounded or m.coyote > 0:
			launch = true
			m.boost = true
			f["hyper"] = true
			m.steer_lock = 14 if rebound else 8
			f.vel.x = stats.dash * 0.76 * (-m.dash_x if rebound else m.dash_x)
			_jump(f, m, stats, true)

	if m.ult >= 0 and f.hero == "mizu" and m.ult < stats.impact + R.LUNGE:
		if m.ult == stats.impact:
			f.invuln = maxf(f.invuln, 0.10)
		f.vel = f.aim * (stats.range / (R.LUNGE * R.DT)) if m.ult >= stats.impact else Vector2.ZERO
	elif m.ult >= 0 and f.hero == "kazan" and m.ult < stats.impact + R.KAZAN_SURGE and not m.kazan_wall:
		if m.ult < stats.impact:
			f.vel *= 0.72
		else:
			if m.ult == stats.impact:
				f.invuln = maxf(f.invuln, 0.10)
			f.vel = f.aim * (stats.range / (R.KAZAN_SURGE * R.DT))
			f.grounded = false
	elif m.ult >= 0 and f.hero == "nyx" and m.ult <= stats.impact:
		if m.ult < stats.impact:
			f.vel *= 0.70
			f.ult_point = blink_target(f.pos, f.aim, stats.range, f.half)
		else:
			var origin: Vector2 = f.pos
			var dest := blink_target(origin, f.aim, stats.range, f.half)
			f.pos = dest
			f.ult_point = origin
			m.nyx_dest = dest
			f.vel = f.aim * 180.0
			f.grounded = false
			m.air_dash = true
			f.invuln = maxf(f.invuln, 0.06)
	elif m.dash <= 0 or m.boost:
		if f.hero == "mizu" and m.ult == stats.impact + R.LUNGE:
			f.vel = Vector2.ZERO
			m.air_dash = true
		elif f.hero == "kazan" and m.ult == stats.impact + R.KAZAN_SURGE:
			f.vel *= 0.32
			m.air_dash = true
		# With a single stick, draw and turn in place on the ground. With
		# the right stick engaged the left one remains free to strafe.
		var plant: bool = input.get("plant", false) and input.get("shoot_held", false) \
				and not f.ammo.is_empty() and f.grounded and not jump and not locked and not m.boost
		_normal_motion(f, m, stats, Vector2.ZERO if plant else move, jump, input.get("jump_held", false), launch)
	if not (m.ult == stats.impact and f.hero == "nyx"):
		_integrate(f, m)
		if m.ult >= stats.impact and m.ult < stats.impact + R.KAZAN_SURGE and f.hero == "kazan" and not m.kazan_wall:
			if (absf(f.aim.x) > 0.2 and is_zero_approx(f.vel.x)) or (absf(f.aim.y) > 0.2 and is_zero_approx(f.vel.y)):
				m.kazan_wall = true
				f.vel *= 0.32
				m.air_dash = true
	_try_ledge_grab(f, m, move)
	if f.grounded and not m.boost:
		f["hyper"] = false
	elif f.get("hyper", false) and f.vel.length() < Arsenal.HYPER_THRESHOLD * 0.75:
		f["hyper"] = false
	if m.ult >= 0 and f.hero == "storm":
		if m.ult == stats.impact:
			f.invuln = maxf(f.invuln, 0.06)
		f.ult_point = grid.trace(f.pos, f.aim * stats.range)
	_bow(f, m, stats, input)
	_update_cloak(f, m, jump)
	f.action = _action(f, m)
	f.anim = f.anim + R.DT if f.action == action and not m.fire else 0.0


func _tick_regen(f: Dictionary, m: Dictionary) -> void:
	if Variants.is_active(variants, "RegeneratingArrows", f.id) and f.ammo.is_empty():
		m.regen_arrow = m.get("regen_arrow", 0) + 1
		if m.regen_arrow >= 180:
			m.regen_arrow = 0
			f.ammo.append("normal")
			events.append({"type": "pickup", "actor": f.id, "pos": f.pos, "kind": "normal"})
	else:
		m.regen_arrow = 0
	if Variants.is_active(variants, "RegeneratingShields", f.id) and not f.get("shield", false):
		m.regen_shield = m.get("regen_shield", 0) + 1
		if m.regen_shield >= 480:
			m.regen_shield = 0
			f.shield = true
	else:
		m.regen_shield = 0


func _left(time: float) -> float:
	# Snap elapsed timers to zero despite accumulating fractional ticks.
	return 0.0 if time <= R.DT + 0.000001 else time - R.DT


func _tick_timers(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	f.invuln = _left(f.invuln)
	f.dash_cd = _left(f.dash_cd)
	f.melee_cd = _left(f.melee_cd)
	f.ult_cd = _left(f.ult_cd)
	m.steer_lock = maxi(0, m.steer_lock - 1)
	m.melee = maxi(0, m.melee - 1)
	m.shot = maxi(0, m.shot - 1)
	m.dash = maxi(0, m.dash - 1)
	m.ledge_cd = maxi(0, m.get("ledge_cd", 0) - 1)
	m.wing_cd = maxi(0, m.get("wing_cd", 0) - 1)
	m.catch_delay = maxi(0, m.get("catch_delay", 0) - 1)
	m.trigger_cd = maxi(0, m.get("trigger_cd", 0) - 1)
	if m.ult >= 0:
		m.ult += 1
		if m.ult >= stats.ult:
			m.ult = -1
	if m.dash == 0:
		m.boost = false


func _set_height(f: Dictionary, crouch: bool) -> void:
	var half: Vector2 = R.LOW if crouch else R.HALF
	if f.half == half:
		return
	var center: Vector2 = f.pos + Vector2(0, f.half.y - half.y)
	if crouch or not grid.blocked(center, half):
		f.pos = Maps.wrap_pos(center)
		f.half = half


func _begin_dash(f: Dictionary, m: Dictionary, stats: Dictionary, move: Vector2, input_held: Dictionary) -> void:
	var dir := move.normalized() if not move.is_zero_approx() else Vector2(f.facing, 0)
	var dash_mult := 1.0
	if gimmicks != null:
		dash_mult = gimmicks.surface_modifiers(f).dash_mult
	var super_dodge := not variants.is_empty() and Variants.is_active(variants, "SuperDodging", f.id)
	m.dash = R.DASH + (R.dodge_buttons(input_held) - 1) * R.DASH_EXTRA + (8 if super_dodge else 0)
	m.dash_long = m.dash - R.DASH - (8 if super_dodge else 0)
	m.dash_age = 0
	m.dash_saved = false
	m.dash_x = int(signf(dir.x)) if is_zero_approx(dir.y) else 0
	m.air_dash = false
	m.steer_lock = 0
	m.jump_cut = false
	f.vel = dir * stats.dash * dash_mult * (1.8 if super_dodge else 1.0)
	f.invuln = maxf(f.invuln, R.DASH * R.DT)
	f.dash_cd = R.DASH_CD
	if not variants.is_empty() and Variants.is_active(variants, "ClumsyArchers", f.id) and not f.ammo.is_empty():
		m.clumsy_drop = f.ammo.pop_back()
	events.append({"type": "dash", "actor": f.id, "pos": f.pos, "dir": dir})


## More dodge buttons pressed with the first one, or a moment after it,
## make the same dodge travel further. Only the first DASH ticks catch arrows.
func _stretch_dash(f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	if m.dash <= 0 or m.boost:
		return
	m.dash_age += 1
	if m.dash_age > R.DASH_CHORD:
		return
	var extra: int = (R.dodge_buttons(input) - 1) * R.DASH_EXTRA
	if extra > m.dash_long:
		m.dash += extra - m.dash_long
		m.dash_long = extra


func _begin_ult(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	m.ult = 0
	m.buffer = 0
	m.jump_cut = false
	m.kazan_burst = false
	m.kazan_wall = false
	m.nyx_dest = f.pos
	m.erase("struck")
	f.charging = false
	f.ult_cd = R.ULT_CD
	f.ult_point = blink_target(f.pos, f.aim, stats.range, f.half) if f.hero == "nyx" else grid.trace(f.pos, f.aim * stats.range)
	events.append({"type": "ult", "actor": f.id, "pos": f.pos, "dir": f.aim, "kind": f.hero,
			"point": f.ult_point, "radius": stats.radius, "delay": stats.impact * R.DT})


func _normal_motion(f: Dictionary, m: Dictionary, stats: Dictionary, move: Vector2,
		jump: bool, held: bool, launch: bool) -> void:
	var has_v := not variants.is_empty()
	var mods: Dictionary = gimmicks.surface_modifiers(f) if gimmicks != null else {
		"speed_mult": 1.0, "accel_override": -1.0, "gravity_mult": 1.0,
		"on_coals": false, "wind_force": Vector2.ZERO, "tornado_lift": 0.0,
	}
	if m.steer_lock == 0:
		var speed: float = stats.run * mods.speed_mult
		if f.get("speed_boots", false):
			speed *= Arsenal.SPEED_BOOTS_MULT
		if has_v and Variants.is_active(variants, "Encumbrance", f.id):
			speed = maxf(140.0, speed - 55.0 * f.ammo.size())
		if f.half == R.LOW or m.ult >= 0:
			speed *= 0.38
		var move_x := signf(move.x)
		# Hot coals prevent standing still: force frantic running in facing direction!
		if mods.on_coals and is_zero_approx(move_x):
			move_x = float(f.facing)
		var goal := move_x * speed
		if not mods.wind_force.is_zero_approx():
			goal += mods.wind_force.x * (0.35 if f.grounded else 0.85)
		var acceleration := 4750.0 if f.grounded else 2550.0
		var slippery: bool = f.grounded and (grid.on_ice(f.pos, f.half) or (has_v and Variants.is_active(variants, "SlipperyFloors"))) \
				and not (has_v and Variants.is_active(variants, "NoSlipping", f.id))
		if mods.accel_override > 0.0:
			acceleration = mods.accel_override
		elif slippery:
			# Slippery ice: speed builds slowly and lingers when braking or turning.
			var gathering := goal != 0.0 and signf(goal) == signf(f.vel.x) and absf(goal) > absf(f.vel.x)
			acceleration = R.ICE_PUSH if gathering or is_zero_approx(f.vel.x) else R.ICE_GRIP
		elif f.grounded and mods.wind_force.is_zero_approx() and absf(f.vel.x) <= stats.run * Arsenal.SPEED_BOOTS_MULT:
			# A tap advances one small step. Never spend the first opposite
			# input moving in the old direction, even when crouching or aiming.
			if goal == 0.0 or signf(goal) != signf(f.vel.x):
				f.vel.x = 0.0
			acceleration = speed / (4.0 * R.DT)
		elif absf(f.vel.x) > speed and (goal == 0.0 or signf(goal) == signf(f.vel.x)) \
				and (signf(goal) == signf(f.vel.x) or (not f.grounded and (m.boost or f.get("hyper", false)))):
			# Preserve hyper-jump / excess horizontal momentum unless actively reversing.
			acceleration = Arsenal.RUN_DECCEL
		f.vel.x = move_toward(f.vel.x, goal, acceleration * R.DT)
	var jumped := false
	if not mods.wind_force.is_zero_approx():
		f.vel.y += mods.wind_force.y * R.DT
	if m.buffer > 0 and (m.coyote > 0 or m.wall != 0) and m.ult < 0 and f.half == R.HALF:
		if not f.grounded and m.wall != 0:
			f.vel.x = -m.wall * 510.0
			m.steer_lock = 16
			m.air_dash = true
			m.air_jump = true
		_jump(f, m, stats, false)
		jumped = true
	elif m.buffer > 0 and m.get("air_jump", false) and m.ult < 0 and f.half == R.HALF \
			and has_v and Variants.is_active(variants, "DoubleJumping", f.id):
		m.air_jump = false
		if absf(move.x) > 0.1:
			f.vel.x = signf(move.x) * maxf(absf(f.vel.x), stats.run)
		_jump(f, m, stats, false)
		jumped = true
	var wings_ok: bool = bool(f.get("wings", false)) and float(f.get("wings_burn", 0.0)) <= 0.0
	if not jumped and not f.grounded and wings_ok and m.ult < 0 and m.melee == 0 and not launch:
		if (jump or (held and m.wing_cd == 0)) and m.coyote == 0 and m.wall == 0:
			f.vel.y = minf(f.vel.y, Arsenal.WINGS_JUMP)
			m.wing_cd = Arsenal.WINGS_FLAP_CD
			m.jump_cut = false
			m.buffer = 0
			events.append({"type": "flap", "actor": f.id, "pos": f.pos, "dir": Vector2.UP})
	if m.jump_cut and not held and not launch:
		f.vel.y = maxf(f.vel.y, -315.0)
		m.jump_cut = false
	var fast := move.y > 0.42
	var acceleration_y: float = stats.gravity * mods.gravity_mult * (2.1 if fast else 1.0)
	var max_fall := 1280.0 if fast else (Arsenal.WINGS_MAX_FALL if wings_ok else 925.0)
	f.vel.y = minf(f.vel.y + acceleration_y * R.DT, max_fall)
	if mods.tornado_lift > 0.0:
		f.vel.y = maxf(f.vel.y - mods.tornado_lift * R.DT, -640.0)
		f.grounded = false
	if m.wall != 0 and signf(move.x) == m.wall and not fast:
		f.vel.y = minf(f.vel.y, 155.0)


func _jump(f: Dictionary, m: Dictionary, stats: Dictionary, boosted: bool) -> void:
	f.vel.y = -stats.jump
	f.grounded = false
	m.buffer = 0
	m.coyote = 0
	m.jump_cut = true
	events.append({"type": "boost" if boosted else "jump", "actor": f.id,
			"pos": Maps.wrap_pos(f.pos + Vector2(0, f.half.y)), "dir": f.vel.normalized()})


func _integrate(f: Dictionary, m: Dictionary) -> void:
	# A step travels less than a tile, even in a lunge. Resolve one axis at
	# a time, clamp to the blocking face, then normalize across the seam.
	var p: Vector2 = f.pos
	var h: Vector2 = f.half
	var v: Vector2 = f.vel
	p.x += v.x * R.DT
	if v.x != 0.0:
		if grid.blocked(p, h):
			if v.x > 0.0:
				p.x = floorf((p.x + h.x) / Maps.TILE) * Maps.TILE - h.x
			else:
				p.x = ceilf((p.x - h.x) / Maps.TILE) * Maps.TILE + h.x
			v.x = 0.0
		elif gimmicks != null:
			var dyn_x: float = gimmicks.resolve_x_dynamic(p, h, v.x)
			if not is_nan(dyn_x):
				p.x = dyn_x
				v.x = 0.0
	var previous_feet := p.y + h.y
	p.y += v.y * R.DT
	if v.y > 0.0:
		var landed := false
		if grid.landing(p, h, previous_feet):
			p.y = floorf((p.y + h.y) / Maps.TILE) * Maps.TILE - h.y
			v.y = 0.0
			landed = true
		if not landed and gimmicks != null:
			var dyn_y: float = gimmicks.resolve_down_dynamic(p, h, previous_feet)
			if not is_nan(dyn_y):
				p.y = dyn_y
				v.y = 0.0
	elif v.y < 0.0:
		if grid.blocked(p, h):
			# Corner correction (Squish-Wiggle): nudge around narrow ceiling corners.
			var nudged := false
			for step: float in Arsenal.CORNER_STEPS:
				var left_clear := not grid.blocked(p + Vector2(-step, 0.0), h) and not grid.blocked(Vector2(p.x - step, f.pos.y), h)
				var right_clear := not grid.blocked(p + Vector2(step, 0.0), h) and not grid.blocked(Vector2(p.x + step, f.pos.y), h)
				if left_clear and not right_clear:
					p.x -= step
					nudged = true
					break
				elif right_clear and not left_clear:
					p.x += step
					nudged = true
					break
			if not nudged:
				p.y = ceilf((p.y - h.y) / Maps.TILE) * Maps.TILE + h.y
				v.y = Arsenal.WINGS_ROOF_BOUNCE if (f.get("wings", false) and float(f.get("wings_burn", 0.0)) <= 0.0) else 0.0
		elif gimmicks != null:
			var dyn_up: float = gimmicks.resolve_up_dynamic(p, h)
			if not is_nan(dyn_up):
				p.y = dyn_up
				v.y = Arsenal.WINGS_ROOF_BOUNCE if (f.get("wings", false) and float(f.get("wings_burn", 0.0)) <= 0.0) else 0.0
	m.wall = 0
	if grid.blocked(p + Vector2(1, 0), h) or (gimmicks != null and gimmicks.blocked_dynamic(p + Vector2(1, 0), h)):
		m.wall = 1
	elif grid.blocked(p - Vector2(1, 0), h) or (gimmicks != null and gimmicks.blocked_dynamic(p - Vector2(1, 0), h)):
		m.wall = -1
	f.grounded = v.y == 0.0 and (grid.landing(p + Vector2(0, 0.1), h, p.y + h.y)
			or (gimmicks != null and gimmicks.standing_on_dynamic(p, h)))
	f.pos = Maps.wrap_pos(p)
	f.vel = v


func _step_ledge(f: Dictionary, m: Dictionary, stats: Dictionary, move: Vector2,
		jump: bool, dash: bool, input: Dictionary) -> bool:
	var side: int = m.ledge
	var x_probe: float = f.pos.x + side * (f.half.x + 8.0)
	var ledge_y := floorf((f.pos.y - f.half.y + 10.0) / Maps.TILE) * Maps.TILE
	if not grid.solid(Vector2(x_probe, ledge_y + 4.0)):
		m.ledge = 0
		return false
	if dash and f.dash_cd <= 0.0 and m.air_dash:
		m.ledge = 0
		m.ledge_cd = Arsenal.LEDGE_CD
		_begin_dash(f, m, stats, move, input)
		return false
	m.ledge_hold = m.get("ledge_hold", 0) + 1
	var climb_hold: bool = bool(input.get("jump_held", false)) and m.ledge_hold >= 10
	if jump or climb_hold or move.y < -0.42:
		m.ledge = 0
		m.ledge_cd = Arsenal.LEDGE_CD
		m.ledge_hold = 0
		m.buffer = 0
		m.coyote = 0
		if absf(move.x) > 0.1 and int(signf(move.x)) == -side:
			f.vel = Vector2(-side * 510.0, -stats.jump)
			m.steer_lock = 14
		else:
			f.vel = Vector2(0.0, Arsenal.LEDGE_HOP)
		m.jump_cut = true
		events.append({"type": "jump", "actor": f.id,
				"pos": Maps.wrap_pos(f.pos + Vector2(0, f.half.y)), "dir": f.vel.normalized()})
		return false
	if move.y > 0.42:
		m.ledge = 0
		m.ledge_cd = Arsenal.LEDGE_CD
		m.ledge_hold = 0
		return false
	if move.x * side <= 0.1:
		m.ledge_away += 1
		if m.ledge_away >= Arsenal.LEDGE_RELEASE_GRACE:
			m.ledge = 0
			m.ledge_cd = Arsenal.LEDGE_CD
			m.ledge_hold = 0
			return false
	else:
		m.ledge_away = 0
	f.vel = Vector2.ZERO
	f.grounded = false
	m.air_dash = true
	f.facing = side
	return true


func _try_ledge_grab(f: Dictionary, m: Dictionary, move: Vector2) -> void:
	if m.ledge != 0 or m.ledge_cd > 0 or f.grounded or m.dash > 0 or m.melee > 0 or m.ult >= 0:
		return
	if f.half != R.HALF or move.y > 0.42 or absf(move.x) <= 0.1:
		return
	# Trigger near jump apex or gentle descent; do not hijack fast wall-slides (155+).
	if f.vel.y < -180.0 or f.vel.y >= 154.0:
		return
	var side := int(signf(move.x))
	var x_probe: float = f.pos.x + side * (f.half.x + 8.0)
	var head_y: float = f.pos.y - f.half.y
	var row := floori((head_y + 12.0) / Maps.TILE)
	var ledge_y := row * Maps.TILE
	if head_y < ledge_y - 12.0 or head_y > ledge_y + 18.0:
		return
	if not grid.solid(Vector2(x_probe, ledge_y + 4.0)) or grid.solid(Vector2(x_probe, ledge_y - 6.0)):
		return
	var tile_x := floorf(x_probe / Maps.TILE) * Maps.TILE
	var hang_x: float = (tile_x - float(f.half.x)) if side > 0 else (tile_x + Maps.TILE + float(f.half.x))
	var hang_pos := Maps.wrap_pos(Vector2(hang_x, ledge_y + f.half.y - 6.0))
	if grid.blocked(hang_pos, f.half):
		return
	f.pos = hang_pos
	f.vel = Vector2.ZERO
	f.grounded = false
	f.facing = side
	m.ledge = side
	m.ledge_away = 0
	m.ledge_hold = 0
	m.air_dash = true
	m.jump_cut = false
	events.append({"type": "ledge", "actor": f.id, "pos": f.pos, "dir": Vector2(side, 0)})


func _update_cloak(f: Dictionary, m: Dictionary, jump: bool) -> void:
	if not f.get("mirror", false):
		f["cloak_alpha"] = 1.0
		return
	var revealing: bool = bool(f.charging) or m.shot > 0 or m.dash > 0 or m.melee > 0 or m.ult >= 0 or jump or bool(m.fire)
	var alpha: float = f.get("cloak_alpha", Arsenal.MIRROR_BASE_ALPHA)
	if revealing:
		alpha = maxf(alpha, Arsenal.MIRROR_REVEAL_ALPHA)
	else:
		alpha = maxf(Arsenal.MIRROR_BASE_ALPHA, alpha - Arsenal.MIRROR_FADE_RATE * R.DT)
	f["cloak_alpha"] = alpha


func _bow(f: Dictionary, m: Dictionary, stats: Dictionary, input: Dictionary) -> void:
	m.fire = false
	if input.get("cancel", false) or m.melee > 0 or m.ult >= 0:
		f.charging = false
		return
	if f.ammo.is_empty():
		f.charging = false
		if input.get("shoot", false):
			if not variants.is_empty() and Variants.is_active(variants, "CursedBows", f.id):
				m.cursed_kill = "cursed_bow"
			elif not variants.is_empty() or f.human:
				events.append({"type": "empty_shot", "actor": f.id, "pos": f.pos})
		return
	var held: bool = input.get("shoot_held", false)
	if (input.get("shoot", false) or held) and m.shot == 0:
		f.charging = true
	if f.charging and not held:
		f.charging = false
		m.shot = stats.shot
		m.fire = true


func _action(f: Dictionary, m: Dictionary) -> String:
	if m.ult >= 0:
		return "ult"
	if m.melee > 0:
		return "melee"
	if m.dash > 0 and not m.boost:
		return "dash"
	if m.get("ledge", 0) != 0:
		return "ledge"
	if m.shot > 0:
		return "shoot"
	if f.charging:
		return "aim"
	if f.half == R.LOW:
		return "crouch"
	if not f.grounded:
		return "jump" if f.vel.y < 0.0 else "fall"
	return "run" if absf(f.vel.x) > 20.0 else "idle"
