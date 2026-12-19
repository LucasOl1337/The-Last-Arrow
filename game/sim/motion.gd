extends RefCounted

const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const DROP_TAP_TICKS := 30  # 250 ms between presses at 120 Hz.

var grid: Maps
var events: Array


func _init(map_data: Maps, log: Array) -> void:
	grid = map_data
	events = log


static func fresh() -> Dictionary:
	return {
		"wall": 0, "wall_coyote": 0, "wall_last": 0, "steer_lock": 0, "buffer": 0, "coyote": 0, "jump_cut": false,
		"down_held": false, "drop_tap": 0,
		"dash": 0, "dash_age": 0, "dash_dir": Vector2.ZERO, "dash_x": 0, "dash_stall": false, "catch_lock": false,
		"dash_long": 0, "dash_buttons": 1, "dash_kick": false, "twitch": 0, "twitch_hits": [], "previous": Vector2.ZERO,
		"shot": 0, "fire": false, "melee": 0, "ult": -1, "respawn": 0,
		"echo_armed": 0, "echo_recast": false, "echo_dir": Vector2.ZERO,
		"berserk": 0, "berserk_lock": 0, "berserk_armor": 0,
		"genjutsu": 0, "genjutsu_by": -1,
		"sol_wings": 0, "sol_flap_cd": 0, "sol_flap_anim": 0,
		"sol_glide": false, "sol_glide_time": 0.0, "sol_dive": false,
	}


func advance(f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	var stats: Dictionary = R.HEROES[f.hero]
	if m.get("genjutsu", 0) > 0:
		_held_in_genjutsu(f, m)
		return
	var move := R.direction(input, "move")
	var pointer := R.direction(input, "aim")
	var jump: bool = input.get("jump", false)
	var dash: bool = input.get("dash", false)
	var action: String = f.action
	f.directional = input.get("directional", false)
	var dodging: bool = m.dash > 0
	_tick_timers(f, m, stats)
	if dodging:
		_dodge_clock(f, m, input.get("dash_held", dash))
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

	_steer_dash(f, m, input)
	# A jump pressed during a dodge is kept longer, and so is the ledge grace
	# after a dodge leaves a surface (the stored jump).
	var store: bool = m.dash > 0
	m.coyote = (R.DASH_STORE if store else R.COYOTE) if f.grounded else maxi(0, m.coyote - 1)
	m.buffer = (R.DASH_STORE if store else R.BUFFER) if jump and not locked else maxi(0, m.buffer - 1)
	var can_crouch: bool = f.grounded and not jump and not dash and not locked and m.dash == 0 and not input.get("ult", false)
	var down: bool = input.get("crouch", false) or move.y > 0.42
	# A map change or reconnect clears the old gesture. The first fresh
	# press can coincide with the one-tick bow cancellation from Players.reset().
	if input.get("cancel", false):
		m.drop_tap = 0
	var drop := _drop_pressed(f, m, down, can_crouch and not input.get("melee", false))
	_set_height(f, can_crouch and input.get("crouch", false) and not drop)
	m.previous = f.pos
	if drop:
		# Cross the top before steering, so an adjacent solid lip stops X, not Y.
		# landing() then keeps these feet below this face even on immediate release.
		f.pos.y += 1.0
		f.grounded = false
		m.coyote = 0
		m.buffer = 0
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
		if dash and f.dash_cd <= 0.0:
			_begin_dash(f, m, stats, move, input)
		elif input.get("ult", false) and not recasting and m.get("echo_armed", 0) <= 0 \
				and m.get("sol_wings", 0) <= 0 and f.ult_cd <= 0.0 and f.half == R.HALF:
			_begin_ult(f, m, stats)
		elif input.get("melee", false) and f.melee_cd <= 0.0:
			_begin_melee(f, m, stats)
	elif not locked and m.dash > 0:
		var buttons := R.dodge_buttons(input)
		var joining_chord: bool = m.dash_age <= R.DASH_CHORD and (buttons > m.dash_buttons or buttons >= 2)
		if input.get("ult", false) and not recasting and m.get("echo_armed", 0) <= 0 \
				and m.get("sol_wings", 0) <= 0 and f.ult_cd <= 0.0 and f.half == R.HALF:
			_cancel_dash(f, m, stats)
			_begin_ult(f, m, stats)
		elif input.get("melee", false) and f.melee_cd <= 0.0:
			_cancel_dash(f, m, stats)
			_begin_melee(f, m, stats)
		elif dash and m.dash_age >= R.DASH_CANCEL and not joining_chord:
			# A fresh press from the 2nd frame on cancels. Extra triggers held
			# together within DASH_CHORD join the chord instead of cancelling.
			_cancel_dash(f, m, stats)
		elif m.buffer > 0 and f.half == R.HALF and not m.dash_kick:
			# A jump during a dodge, pressed now or stored. Against a wall it is a
			# wall jump that keeps the dodge (and its catch) going. From the floor,
			# or within the stored ledge grace, a dodge to the side or downward
			# becomes a super jump: it ends the dodge and keeps its horizontal
			# speed. Anywhere else the press waits in the buffer.
			var wall_dir: int = m.wall if m.wall != 0 else (m.wall_last if m.wall_coyote > 0 else 0)
			if wall_dir != 0:
				launch = true
				m.dash_kick = true
				m.catch_lock = false
				m.dash_stall = false
				m.steer_lock = 16
				m.wall_coyote = 0
				f.vel.x = -wall_dir * R.WALL_KICK
				_jump(f, m, stats, false)
			elif (f.grounded or m.coyote > 0) and m.dash_dir.y >= 0.0:
				launch = true
				_cancel_dash(f, m, stats)
				_jump(f, m, stats, true)

	if m.ult >= 0 and f.hero == "mizu" and m.ult < stats.impact + R.LUNGE:
		f.vel = f.aim * (stats.range / (R.LUNGE * R.DT)) if m.ult >= stats.impact else Vector2.ZERO
	elif m.dash <= 0 or (m.dash_kick and not m.catch_lock):
		if f.hero == "mizu" and m.ult == stats.impact + R.LUNGE:
			f.vel = Vector2.ZERO
		# With a single stick, draw and turn in place on the ground. With
		# the right stick engaged the left one remains free to strafe.
		var plant: bool = input.get("plant", false) and input.get("shoot_held", false) \
				and not f.ammo.is_empty() and f.grounded and not jump and not locked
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
	if m.ult >= 0 and f.hero in ["storm", "itachi_neon"]:
		f.ult_point = grid.trace(f.pos, f.aim * stats.range)
	_bow(f, m, stats, input)
	f.dash_stall = m.dash_stall
	f.catch_lock = m.catch_lock
	f["dash_buttons"] = m.dash_buttons if m.dash > 0 else 1
	if f.hero == "sol":
		if m.dash > 0 or f.grounded:
			m.sol_glide = false
			m.sol_dive = false
			m.sol_glide_time = 0.0
		f["sol_wings"] = m.get("sol_wings", 0) * R.DT
		f["sol_flap"] = m.get("sol_flap_anim", 0) * R.DT
		f["sol_glide"] = m.get("sol_glide", false)
		f["sol_dive"] = m.get("sol_dive", false)
		f["sol_glide_time"] = m.get("sol_glide_time", 0.0)
	f.action = _action(f, m)
	f.anim = f.anim + R.DT if f.action == action and not m.fire else 0.0


## Tsukuyomi Carmesim: a caught rival hangs where the gaze met them, its pose and
## timers frozen, every input ignored, until combat.gd lets the crows in.
func _held_in_genjutsu(f: Dictionary, m: Dictionary) -> void:
	f.vel = Vector2.ZERO
	f.charging = false
	m.fire = false
	m.previous = f.pos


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
	elif f.hero == "sol":
		m.sol_flap_cd = maxi(0, m.get("sol_flap_cd", 0) - 1)
		m.sol_flap_anim = maxi(0, m.get("sol_flap_anim", 0) - 1)
		if m.get("sol_wings", 0) > 0:
			m.sol_wings -= 1
			if m.sol_wings == 0:
				m.sol_glide = false
				m.sol_dive = false
				m.sol_glide_time = 0.0
				f.ult_cd = R.ULT_CD
		f["sol_wings"] = m.get("sol_wings", 0) * R.DT
		f["sol_flap"] = m.get("sol_flap_anim", 0) * R.DT


## Track the direction even in flight: holding down through a landing isn't a tap.
func _drop_pressed(f: Dictionary, m: Dictionary, down: bool, allowed: bool) -> bool:
	var pressed: bool = down and not m.down_held
	m.down_held = down
	if not allowed or ((pressed or m.drop_tap > 0) and not grid.only_on(f.pos, f.half, Maps.ONEWAY)):
		m.drop_tap = 0
	elif pressed:
		if m.drop_tap > 0:
			m.drop_tap = 0
			return true
		m.drop_tap = DROP_TAP_TICKS
	elif m.drop_tap > 0:
		m.drop_tap -= 1
	return false


func _set_height(f: Dictionary, crouch: bool) -> void:
	var half: Vector2 = R.LOW if crouch else R.HALF
	if f.half == half:
		return
	var center: Vector2 = f.pos + Vector2(0, f.half.y - half.y)
	if crouch or not grid.blocked(center, half):
		f.pos = Maps.wrap_pos(center)
		f.half = half


func _begin_dash(f: Dictionary, m: Dictionary, stats: Dictionary, move: Vector2, input: Dictionary) -> void:
	var dir := move.normalized() if not move.is_zero_approx() else Vector2(f.facing, 0)
	var buttons := R.dodge_buttons(input)
	var extra: int = (buttons - 1) * R.DASH_EXTRA
	m.dash = R.DASH + extra
	m.dash_long = extra
	m.dash_buttons = buttons
	m.dash_age = 0
	m.dash_dir = dir
	m.dash_x = int(signf(dir.x)) if dir.y >= 0.0 else 0
	m.dash_stall = false
	m.catch_lock = false
	m.dash_kick = false
	m.steer_lock = 0
	m.jump_cut = false
	var top: float = stats.dash * R.DASH_BURST * R.dash_boost(buttons)
	if dir.y > 0.0 and not f.grounded:
		top *= R.DASH_DROP
	if f.hero == "sol" and m.get("sol_wings", 0) > 0:
		if m.get("sol_flap_anim", 0) > 10 and dir.y < -0.2:
			top *= 1.15
		m.sol_glide = false
		m.sol_dive = false
		m.sol_glide_time = 0.0
	f.vel = dir * top
	f.dash_cd = m.dash * R.DT + R.DASH_REST
	events.append({"type": "dash", "actor": f.id, "pos": f.pos, "dir": dir})


## Brakes the dodge along its curve and lets extra triggers held within
## DASH_CHORD stretch the dodge smoothly. A component a wall or the floor
## stopped stays stopped. Stalling or holding a caught arrow keeps the archer
## still; after a wall jump the normal movement drives the body instead.
func _steer_dash(f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	if m.dash <= 0:
		return
	m.dash_age += 1
	if m.dash_stall or m.catch_lock:
		f.vel = Vector2.ZERO
	elif not m.dash_kick:
		var prev_total: int = R.DASH + m.dash_long
		var prev_rate := R.dash_speed(R.dash_boost(m.dash_buttons), m.dash_age - 1, prev_total)
		if m.dash_age <= R.DASH_CHORD:
			var buttons := R.dodge_buttons(input)
			var extra: int = (buttons - 1) * R.DASH_EXTRA
			if extra > m.dash_long:
				m.dash += extra - m.dash_long
				m.dash_long = extra
				m.dash_buttons = buttons
				f.dash_cd = (R.DASH + m.dash_long - m.dash_age) * R.DT + R.DASH_REST
		var total: int = R.DASH + m.dash_long
		if m.dash_age < total and prev_rate > 0.0001:
			f.vel *= R.dash_speed(R.dash_boost(m.dash_buttons), m.dash_age, total) / prev_rate


## Runs on every dodge tick once the timers have advanced. When its time is
## up, a held dodge button stalls it in place for DASH_STALL more ticks (let
## go and the stall ends); otherwise it ends and the next one waits DASH_REST.
func _dodge_clock(f: Dictionary, m: Dictionary, held: bool) -> void:
	if m.dash > 0:
		if not m.dash_stall or held:
			return
		m.dash = 0
	elif held and not m.dash_stall and not m.dash_kick:
		m.dash = R.DASH_STALL
		m.dash_stall = true
		f.vel = Vector2.ZERO
		return
	_clear_dash(m)
	f.dash_cd = R.DASH_REST


## A dodge cancelled by a fresh press or a super jump keeps its speed, but
## never rises faster than a jump. It stops catching at once and the next
## dodge waits DASH_REST counted after the frame of the cancel.
func _cancel_dash(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	m.dash = 0
	_clear_dash(m)
	f.vel.y = maxf(f.vel.y, -stats.jump)
	f.dash_cd = R.DASH_REST + 2 * R.DT


func _clear_dash(m: Dictionary) -> void:
	m.dash_stall = false
	m.catch_lock = false
	m.dash_kick = false
	m.dash_long = 0
	m.dash_buttons = 1


func _begin_melee(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	m.melee = stats.melee
	f.melee_cd = R.BERSERK_MELEE_CD if (f.hero == "knight" and m.get("berserk", 0) > 0) else stats.melee_cd
	f.charging = false
	events.append({"type": "melee", "actor": f.id, "pos": f.pos, "dir": f.aim,
			"kind": f.hero, "radius": stats.reach})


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
	elif f.hero == "sol":
		# Asas do Eclipse: 6 s de voo solar; cooldown começa só quando as asas apagam.
		m.sol_wings = R.SOL_WINGS_DURATION
		m.sol_flap_cd = 0
		m.sol_flap_anim = R.SOL_FLAP_ANIM
		m.sol_glide = false
		m.sol_dive = false
		m.sol_glide_time = 0.0
		if not f.grounded:
			f.vel.y = minf(f.vel.y, -R.SOL_FLAP_VEL * 0.75)
		f["sol_wings"] = m.sol_wings * R.DT
		f["sol_flap"] = m.sol_flap_anim * R.DT
		f["sol_glide"] = false
		f["sol_dive"] = false
		f["sol_glide_time"] = 0.0
	else:
		f.ult_cd = R.ULT_CD
	f.ult_point = grid.trace(f.pos, f.aim * stats.range)
	events.append({"type": "ult", "actor": f.id, "pos": f.pos, "dir": f.aim, "kind": f.hero,
			"point": f.ult_point, "radius": stats.radius, "delay": stats.impact * R.DT})


func _normal_motion(f: Dictionary, m: Dictionary, stats: Dictionary, move: Vector2,
		held: bool, launch: bool) -> void:
	var wings_on: bool = f.hero == "sol" and m.get("sol_wings", 0) > 0
	var fast := move.y > 0.42
	var wall_sliding: bool = m.wall != 0 and signf(move.x) == m.wall and not fast and f.vel.y > 0.0
	var gliding: bool = wings_on and not f.grounded and not wall_sliding and held and not fast \
			and f.vel.y > 0.0 and m.get("sol_flap_anim", 0) <= 10
	if m.steer_lock == 0:
		var speed: float = stats.run
		if f.hero == "knight" and m.get("berserk", 0) > 0:
			speed *= R.BERSERK_SPEED
		if gliding:
			speed *= R.SOL_GLIDE_RUN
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
			m.wall_coyote = 0
		_jump(f, m, stats, false)
		gliding = false
	elif wings_on and m.buffer > 0 and m.get("sol_flap_cd", 0) == 0 and m.ult < 0 and f.half == R.HALF:
		f.vel.y = -R.SOL_FLAP_VEL
		f.grounded = false
		m.buffer = 0
		m.coyote = 0
		m.jump_cut = true
		m.sol_flap_cd = R.SOL_FLAP_CD
		m.sol_flap_anim = R.SOL_FLAP_ANIM
		gliding = false
		events.append({"type": "jump", "actor": f.id,
				"pos": Maps.wrap_pos(f.pos + Vector2(0, f.half.y)), "dir": Vector2.UP})
	if m.jump_cut and not held and not launch:
		f.vel.y = maxf(f.vel.y, -R.JUMP_CUT)
		m.jump_cut = false
	if f.hero == "sol":
		var diving: bool = wings_on and not f.grounded and not wall_sliding and fast and f.vel.y > 0.0
		m.sol_glide = gliding
		m.sol_dive = diving
		m.sol_glide_time = (m.get("sol_glide_time", 0.0) + R.DT) if gliding else 0.0
	if gliding:
		if f.vel.y > R.SOL_GLIDE_FALL:
			f.vel.y = maxf(R.SOL_GLIDE_FALL, f.vel.y - R.SOL_GLIDE_BRAKE * R.DT)
		else:
			f.vel.y = minf(R.SOL_GLIDE_FALL, f.vel.y + stats.gravity * R.SOL_GLIDE_GRAV * R.DT)
	else:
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
	if m.dash > 0 and not m.dash_kick:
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
