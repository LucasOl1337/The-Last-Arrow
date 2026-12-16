extends RefCounted

const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")

var grid: Maps
var events: Array


func _init(map_data: Maps, log: Array) -> void:
	grid = map_data
	events = log


static func fresh() -> Dictionary:
	return {
		"wall": 0, "wall_coyote": 0, "wall_last": 0, "steer_lock": 0, "buffer": 0, "coyote": 0, "jump_cut": false,
		"dash": 0, "dash_age": 0, "dash_long": 0, "dash_buttons": 1, "boost": false, "dash_x": 0, "air_dash": true, "previous": Vector2.ZERO,
		"shot": 0, "fire": false, "melee": 0, "ult": -1, "respawn": 0,
		"echo_armed": 0, "echo_recast": false, "echo_dir": Vector2.ZERO,
		"berserk": 0, "berserk_lock": 0, "berserk_armor": 0,
	}


func advance(f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	var stats: Dictionary = R.HEROES[f.hero]
	var move := R.direction(input, "move")
	var pointer := R.direction(input, "aim")
	var jump: bool = input.get("jump", false)
	var dash: bool = input.get("dash", false)
	var action: String = f.action
	f.directional = input.get("directional", false)
	var ending: bool = m.dash == 1 and not m.boost
	_tick_timers(f, m, stats)
	if ending:
		_end_dash(f, stats, move)
	var locked: bool = m.melee > 0 or m.ult >= 0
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
	m.coyote = R.COYOTE if f.grounded else maxi(0, m.coyote - 1)
	m.buffer = R.BUFFER if jump and not locked else maxi(0, m.buffer - 1)
	_set_height(f, input.get("crouch", false) and f.grounded and not jump and not dash
			and not locked and m.dash == 0 and not input.get("ult", false))
	m.previous = f.pos
	if f.grounded:
		m.air_dash = true
	var launch := false
	# Mizu's parked shadow can be reactivated on a 2nd ult press without locking
	# her own movement, redirecting along her current aim (or keeping its saved
	# direction when neutral) and starting the cooldown only then.
	var recasting: bool = f.hero == "mizu" and m.get("echo_armed", 0) > 0 and m.ult < 0 and input.get("ult", false)
	if recasting:
		m.echo_recast = true
		m.echo_dir = pointer.normalized() if not pointer.is_zero_approx() \
				else (move.normalized() if not move.is_zero_approx() else Vector2.ZERO)
		m.echo_armed = 0
		f.ult_cd = R.ULT_CD
	if not locked and m.dash == 0:
		if dash and f.dash_cd <= 0.0 and m.air_dash:
			_begin_dash(f, m, stats, move, input)
		elif input.get("ult", false) and not recasting and m.get("echo_armed", 0) <= 0 \
				and f.ult_cd <= 0.0 and f.half == R.HALF:
			_begin_ult(f, m, stats)
		elif input.get("melee", false) and f.melee_cd <= 0.0:
			m.melee = stats.melee
			f.melee_cd = R.BERSERK_MELEE_CD if (f.hero == "knight" and m.get("berserk", 0) > 0) else stats.melee_cd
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
			m.steer_lock = 14 if rebound else 8
			f.vel.x = stats.dash * 0.76 * (-m.dash_x if rebound else m.dash_x)
			_jump(f, m, stats, true)
	elif dash and m.dash > 0 and not m.boost and m.dash_age > R.DASH_CHORD \
			and R.dodge_buttons(input) <= m.get("dash_buttons", 1):
		_cancel_dash(f, m)

	if m.ult >= 0 and f.hero == "mizu" and m.ult < stats.impact + R.LUNGE:
		f.vel = f.aim * (stats.range / (R.LUNGE * R.DT)) if m.ult >= stats.impact else Vector2.ZERO
	elif m.dash <= 0 or m.boost:
		if f.hero == "mizu" and m.ult == stats.impact + R.LUNGE:
			f.vel = Vector2.ZERO
		# With a single stick, draw and turn in place on the ground. With
		# the right stick engaged the left one remains free to strafe.
		var plant: bool = input.get("plant", false) and input.get("shoot_held", false) \
				and not f.ammo.is_empty() and f.grounded and not jump and not locked and not m.boost
		_normal_motion(f, m, stats, Vector2.ZERO if plant else move, input.get("jump_held", false), launch)
	_integrate(f, m)
	# Public wall-cling state for renderer/effects: airborne, pressing into a real
	# vertical wall face (not a corner graze), not dashing/locked/crouched/fast-falling.
	var wall_cling := 0
	if not f.grounded and m.wall != 0 and not locked and m.dash == 0 and f.half == R.HALF \
			and move.y <= 0.42 and signf(move.x) == m.wall and f.vel.y >= -60.0 \
			and grid.blocked(f.pos + Vector2(m.wall, 0), Vector2(f.half.x, maxf(4.0, f.half.y - 6.0))):
		wall_cling = m.wall
	f.wall = wall_cling
	if m.ult >= 0 and f.hero == "storm":
		f.ult_point = grid.trace(f.pos, f.aim * stats.range)
	_bow(f, m, stats, input)
	f.action = _action(f, m)
	f.anim = f.anim + R.DT if f.action == action and not m.fire else 0.0


func _left(time: float) -> float:
	# Snap elapsed timers to zero despite accumulating fractional ticks.
	return 0.0 if time <= R.DT + 0.000001 else time - R.DT


func _tick_timers(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	f.invuln = _left(f.invuln)
	f.dash_cd = _left(f.dash_cd)
	f.melee_cd = _left(f.melee_cd)
	f.ult_cd = _left(f.ult_cd)
	m.steer_lock = maxi(0, m.steer_lock - 1)
	m.wall_coyote = maxi(0, m.get("wall_coyote", 0) - 1)
	m.melee = maxi(0, m.melee - 1)
	m.shot = maxi(0, m.shot - 1)
	m.dash = maxi(0, m.dash - 1)
	if m.ult >= 0:
		m.ult += 1
		if m.ult >= stats.ult:
			m.ult = -1
	if f.hero == "knight":
		if m.get("berserk", 0) > 0:
			m.berserk -= 1
			if m.berserk == 0:
				m.berserk_armor = 0
				m.berserk_lock = R.BERSERK_RECOVERY
		elif m.get("berserk_lock", 0) > 0:
			m.berserk_lock -= 1
		f.berserk = m.get("berserk", 0) * R.DT
		f.berserk_lock = m.get("berserk_lock", 0) * R.DT
		f.berserk_armor = m.get("berserk_armor", 0)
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
	var buttons := R.dodge_buttons(input_held)
	m.dash_buttons = buttons
	m.dash = R.DASH + (buttons - 1) * R.DASH_EXTRA
	m.dash_long = m.dash - R.DASH
	m.dash_age = 0
	m.dash_x = int(signf(dir.x)) if is_zero_approx(dir.y) else 0
	m.air_dash = false
	m.steer_lock = 0
	m.jump_cut = false
	f.vel = dir * stats.dash * R.DASH_BURST * R.dash_boost(buttons)
	if f.vel.y < 0.0:
		f.vel.y *= R.DASH_LIFT
	f.invuln = maxf(f.invuln, R.DASH * R.DT)
	f.dash_cd = R.DASH_CD
	events.append({"type": "dash", "actor": f.id, "pos": f.pos, "dir": dir})


## More dodge buttons pressed with the first one, or a moment after it,
## make the same dodge travel further. Only the first DASH ticks catch arrows.
## The speed fades every tick over the whole dodge, stretch included.
func _stretch_dash(f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	if m.dash <= 0 or m.boost:
		return
	m.dash_age += 1
	f.vel *= R.dash_decay(R.DASH + m.dash_long)
	if m.dash_age > R.DASH_CHORD:
		return
	var buttons := R.dodge_buttons(input)
	var extra: int = (buttons - 1) * R.DASH_EXTRA
	if extra > m.dash_long:
		var prev_boost := R.dash_boost(m.get("dash_buttons", 1))
		var next_boost := R.dash_boost(buttons)
		var prev_rate := pow(R.dash_decay(R.DASH + m.dash_long), m.dash_age)
		var next_rate := pow(R.dash_decay(R.DASH + extra), m.dash_age)
		f.vel *= (next_boost / prev_boost) * (next_rate / maxf(prev_rate, 0.0001))
		m.dash_buttons = buttons
		m.dash += extra - m.dash_long
		m.dash_long = extra


## A dodge ends on its last tick at a fixed speed: running on in the held
## direction, or stopped when nothing (or the other way) is held. The end
## point repeats exactly and the next command answers without a slide. A dodge
## upward keeps a little lift and one downward keeps falling.
func _end_dash(f: Dictionary, stats: Dictionary, move: Vector2) -> void:
	var run: float = stats.run
	if is_zero_approx(move.x) or signf(move.x) != signf(f.vel.x):
		f.vel.x = 0.0
	else:
		f.vel.x = signf(f.vel.x) * run
	f.vel.y = clampf(f.vel.y, -run, run)


## A dodge cancelled by a fresh press keeps its speed, which then eases off
## like any jump or run. It stops catching arrows at once and only the dodge's
## own protection goes; the next dodge waits DASH_REST.
func _cancel_dash(f: Dictionary, m: Dictionary) -> void:
	var protection := maxi(0, R.DASH - m.dash_age) * R.DT
	if f.invuln <= protection + 0.000001:
		f.invuln = 0.0
	m.dash = 0
	m.dash_long = 0
	m.dash_buttons = 1
	f.dash_cd = minf(f.dash_cd, R.DASH_REST)


func _begin_ult(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	m.ult = 0
	m.buffer = 0
	m.jump_cut = false
	f.charging = false
	if f.hero == "mizu":
		# Cooldown starts only when the parked shadow is reactivated or expires after 5 s.
		m.echo_armed = R.ECHO_DELAY
		m.echo_recast = false
		m.echo_dir = Vector2.ZERO
	elif f.hero == "knight":
		# Fúria do Berserker: 3 s with wolf-helm + 1 arrow-absorbing armor charge,
		# crossbow locked during fury and for 1 s recovery after (melee stays open).
		m.berserk = R.BERSERK_DURATION
		m.berserk_lock = 0
		m.berserk_armor = 1
		f.berserk = m.berserk * R.DT
		f.berserk_lock = 0.0
		f.berserk_armor = 1
		f.ult_cd = R.ULT_CD
	else:
		f.ult_cd = R.ULT_CD
	f.ult_point = grid.trace(f.pos, f.aim * stats.range)
	events.append({"type": "ult", "actor": f.id, "pos": f.pos, "dir": f.aim, "kind": f.hero,
			"point": f.ult_point, "radius": stats.radius, "delay": stats.impact * R.DT})


func _normal_motion(f: Dictionary, m: Dictionary, stats: Dictionary, move: Vector2,
		held: bool, launch: bool) -> void:
	if m.steer_lock == 0:
		var speed: float = stats.run
		if f.hero == "knight" and m.get("berserk", 0) > 0:
			speed *= R.BERSERK_SPEED
		if f.half == R.LOW or m.ult >= 0:
			speed *= 0.38
		var goal := signf(move.x) * speed
		var acceleration: float
		if f.grounded and grid.on_ice(f.pos, f.half):
			# Slippery ice: speed builds slowly and lingers when braking or turning.
			var gathering := goal != 0.0 and signf(goal) == signf(f.vel.x) and absf(goal) > absf(f.vel.x)
			acceleration = R.ICE_PUSH if gathering or is_zero_approx(f.vel.x) else R.ICE_GRIP
		elif f.grounded:
			# Stone grips: full speed in a few ticks, a stop in two and a
			# reversal that never spends a tick moving the old way.
			var same := goal != 0.0 and signf(goal) == signf(f.vel.x)
			if goal != 0.0 and not same and f.vel.x != 0.0:
				f.vel.x = 0.0
			if same and absf(f.vel.x) > speed:
				acceleration = R.OVERSPEED_DRAG
			elif goal == 0.0:
				# A hair over the exact rate, so rounding never leaves a crawl.
				acceleration = (maxf(speed, absf(f.vel.x)) + 0.01) / (R.STOP_TICKS * R.DT)
			else:
				acceleration = speed / (R.RUN_TICKS * R.DT)
		else:
			acceleration = R.AIR_DRAG if goal == 0.0 else R.AIR_ACCEL
		f.vel.x = move_toward(f.vel.x, goal, acceleration * R.DT)
	var wall_dir: int = m.wall if m.wall != 0 else (m.get("wall_last", 0) if m.get("wall_coyote", 0) > 0 else 0)
	if m.buffer > 0 and (m.coyote > 0 or wall_dir != 0) and m.ult < 0 and f.half == R.HALF:
		if not f.grounded and (m.wall != 0 or (m.coyote == 0 and m.get("wall_coyote", 0) > 0)):
			f.vel.x = -wall_dir * R.WALL_KICK
			m.steer_lock = 16
			m.air_dash = true
			m.wall_coyote = 0
		_jump(f, m, stats, false)
	if m.jump_cut and not held and not launch:
		f.vel.y = maxf(f.vel.y, -R.JUMP_CUT)
		m.jump_cut = false
	var fast := move.y > 0.42
	var acceleration_y: float = stats.gravity * (R.FAST_GRAVITY if fast else 1.0)
	if held and not fast and absf(f.vel.y) < R.JUMP_HANG:
		# A held jump floats a moment at the top of the arc.
		acceleration_y *= 0.5
	f.vel.y = minf(f.vel.y + acceleration_y * R.DT, R.FAST_FALL if fast else R.MAX_FALL)
	if m.wall != 0 and signf(move.x) == m.wall and not fast and f.vel.y > R.WALL_SLIDE:
		f.vel.y = maxf(R.WALL_SLIDE, f.vel.y - R.WALL_BRAKE * R.DT)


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
	if v.x != 0.0 and grid.blocked(p, h):
		if v.x > 0.0:
			p.x = floorf((p.x + h.x) / Maps.TILE) * Maps.TILE - h.x
		else:
			p.x = ceilf((p.x - h.x) / Maps.TILE) * Maps.TILE + h.x
		v.x = 0.0
	var previous_feet := p.y + h.y
	p.y += v.y * R.DT
	if v.y > 0.0 and grid.landing(p, h, previous_feet):
		p.y = floorf((p.y + h.y) / Maps.TILE) * Maps.TILE - h.y
		v.y = 0.0
	elif v.y < 0.0 and grid.blocked(p, h):
		p.y = ceilf((p.y - h.y) / Maps.TILE) * Maps.TILE + h.y
		v.y = 0.0
	m.wall = 0
	if grid.blocked(p + Vector2(1, 0), h):
		m.wall = 1
	elif grid.blocked(p - Vector2(1, 0), h):
		m.wall = -1
	f.grounded = v.y == 0.0 and grid.landing(p + Vector2(0, 0.1), h, p.y + h.y)
	if f.grounded:
		m.wall_coyote = 0
		m.wall_last = 0
	elif m.wall != 0:
		m.wall_coyote = R.WALL_COYOTE
		m.wall_last = m.wall
	f.pos = Maps.wrap_pos(p)
	f.vel = v


func _bow(f: Dictionary, m: Dictionary, stats: Dictionary, input: Dictionary) -> void:
	m.fire = false
	var crossbow_locked: bool = f.hero == "knight" and (m.get("berserk", 0) > 0 or m.get("berserk_lock", 0) > 0)
	if input.get("cancel", false) or m.melee > 0 or m.ult >= 0 or f.ammo.is_empty() or crossbow_locked:
		f.charging = false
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
	if m.shot > 0:
		return "shoot"
	if f.charging:
		return "aim"
	if f.half == R.LOW:
		return "crouch"
	if not f.grounded:
		return "jump" if f.vel.y < 0.0 else "fall"
	return "run" if absf(f.vel.x) > 20.0 else "idle"
