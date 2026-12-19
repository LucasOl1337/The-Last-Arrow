extends RefCounted

## Bots submit ordinary button edges. Perception, planning, and bow release
## run on different clocks, so an archer can genuinely dodge a committed shot.
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const LEVELS := {
	"easy": {"reaction": 37, "draw": 38, "reload": 190, "opening": 325, "range": 455.0, "error": 0.145},
	"normal": {"reaction": 23, "draw": 25, "reload": 136, "opening": 255, "range": 545.0, "error": 0.072},
	"hard": {"reaction": 12, "draw": 16, "reload": 96, "opening": 184, "range": 675.0, "error": 0.032},
}

var grid: Maps
var tune: Dictionary
var rng := RandomNumberGenerator.new()
var elapsed := 0
var target := -1
var draw := 0
var aim := Vector2.RIGHT
var move := Vector2.ZERO
var ready := 0
var jump_left := 0
var jump_ready := 0
var watch := -1
var seen := 0
var last_pos := Vector2.ZERO
var trapped := 0
var next_ult := 0
var patrol := Vector2.ZERO
var patrol_end := 0
var melee_at := 0
var preferred := 0.0
## The curtain as the bot plans for it: where it will be this far ahead, and
## the open space kept between it and the archer's body.
const CURTAIN_LOOK := 1.2
const CURTAIN_ROOM := 70.0
## Start clearing the seam this many seconds before the curtain appears.
const CURTAIN_WARN := 3.0
## A dodge must still end clear of the curtain this far ahead.
const CURTAIN_DODGE := 0.4
## Planning reach and dodge reach of the curtain this tick, -1 while not coming.
var reach := -1.0
var near_reach := -1.0


func _init(map_data: Maps, difficulty: String, seed_value: int) -> void:
	grid = map_data
	tune = LEVELS.get(difficulty, LEVELS.normal)
	rng.seed = seed_value


func reset() -> void:
	elapsed = 0
	target = -1
	draw = 0
	move = Vector2.ZERO
	jump_left = 0
	jump_ready = 0
	watch = -1
	seen = 0
	trapped = 0
	last_pos = Vector2.ZERO
	ready = tune.opening + rng.randi_range(0, 90)
	next_ult = ready + rng.randi_range(110, 395)
	melee_at = ready + rng.randi_range(20, 160)
	patrol_end = 0
	preferred = rng.randf_range(-30.0, 30.0)


func think(world: Dictionary, f: Dictionary, m: Dictionary) -> Dictionary:
	reach = _curtain(world)
	near_reach = R.curtain(world.mode, world.phase, world.remaining - CURTAIN_DODGE) if reach >= 0.0 else -1.0
	var input := _think(world, f, m)
	_shun_curtain(f, m, input)
	return input


func _think(world: Dictionary, f: Dictionary, m: Dictionary) -> Dictionary:
	elapsed += 1
	var input := {}
	if elapsed % tune.reaction == 1:
		_choose(world, f, input)
	if jump_left > 0:
		jump_left -= 1
		input.jump_held = true
	input.move = move
	# A super jump out of a dodge along the floor.
	if m.dash > 0 and m.dash_age == 7 and m.dash_x != 0 and f.grounded and tune.reaction <= 23:
		_jump(input)
		input.jump_held = true
	if _dodge(world, f, m, input):
		input.cancel = true
		draw = 0
		return input
	if target < 0 or not world.fighters[target].alive or m.ult >= 0 or m.melee > 0:
		if f.hero == "storm" and m.ult >= 0:
			input.move = f.aim
		draw = 0
		input.cancel = true
		return input
	if draw > 0:
		draw -= 1
		input.aim = aim
		input.shoot_held = draw > 0
		if draw == 0 and not f.ammo.is_empty() and f.ammo[0] == "bomb":
			input.cancel = not _safe_bomb(f, aim)
		return input
	if elapsed < 165 or m.dash > 0:
		return input
	var rival: Dictionary = world.fighters[target]
	# A dodging rival catches arrows: wait for its cooldown instead.
	if rival.invuln > 0.0 or rival.action == "dash":
		return input
	var d := Maps.delta(f.pos, rival.pos)
	var distance := d.length()
	var stats: Dictionary = R.HEROES[f.hero]
	var visible := grid.clear_line(f.pos, rival.pos) and not _across_curtain(world, f.pos, rival.pos)
	var recast := _recast_echo(world, f, m, rival)
	if not recast.is_zero_approx():
		input.aim = recast
		input.ult = true
		next_ult = elapsed + 1200
		return input
	var special := Vector2.ZERO
	if elapsed >= next_ult and f.ult_cd <= 0.0 and m.get("echo_armed", 0) <= 0 and m.get("sol_wings", 0) <= 0 and visible:
		special = _special(f, rival, d, stats)
	if not special.is_zero_approx():
		input.aim = special
		input.ult = true
		if f.hero == "storm":
			input.move = special
		next_ult = elapsed + 1200
	elif elapsed >= melee_at and elapsed % tune.reaction == 1 and f.melee_cd <= 0.0 and distance <= stats.reach + 2 and visible:
		melee_at = elapsed + rng.randi_range(68, 154)
		input.melee = true
		input.aim = d.normalized()
	elif elapsed >= ready and distance <= tune.range and not f.ammo.is_empty() and (visible or f.ammo[0] == "bolt"):
		var dir := _lead(f, rival, d)
		if f.ammo[0] != "bomb" or (distance > R.BOMB_RADIUS + 30.0 and _safe_bomb(f, dir)):
			draw = tune.draw
			patrol_end = 0
			aim = dir
			ready = elapsed + tune.reload + rng.randi_range(0, 55)
			input.aim = aim
			input.shoot = true
			input.shoot_held = true
	return input


func _recast_echo(world: Dictionary, f: Dictionary, m: Dictionary, rival: Dictionary) -> Vector2:
	if f.hero != "mizu" or m.get("echo_armed", 0) <= 0 or m.ult >= 0:
		return Vector2.ZERO
	for e: Dictionary in world.get("echoes", []):
		if e.owner != f.id or e.delay <= 0.0:
			continue
		var ed := Maps.delta(e.pos, rival.pos)
		var dist := ed.length()
		if dist > 1.0 and dist <= R.ECHO_RANGE + 24.0 and grid.clear_line(e.pos, rival.pos):
			return ed.normalized()
		if e.delay <= 0.35 and dist > 1.0 and dist <= R.ECHO_RANGE + 140.0:
			return ed.normalized()
	return Vector2.ZERO


func _special(f: Dictionary, rival: Dictionary, d: Vector2, stats: Dictionary) -> Vector2:
	# Storm discharges around itself: fire only when the opponent should
	# still be inside the blast at impact. Mizu lunges along a straight lane.
	if f.hero == "storm":
		var t: float = stats.impact * R.DT
		var travel: Vector2 = rival.vel * t * 0.72
		if not rival.grounded:
			travel.y += R.HEROES[rival.hero].gravity * t * t * 0.33
		var future := Maps.delta(f.pos, grid.trace(rival.pos, travel))
		if d.length() < stats.radius + 15.0 and future.length() < stats.radius + 20.0:
			return d.normalized()
	elif f.hero == "itachi_astra":
		var wave := clampi(roundi(d.length() * 3.0 / stats.range), 1, 3)
		var future: Vector2 = d + rival.vel * (stats.impact * wave * R.DT * .65)
		if future.length() <= stats.range + stats.radius * .65:
			return future.normalized()
	elif f.hero == "itachi_neon":
		if d.length() < stats.range + stats.radius * 0.65:
			return d.normalized()
	elif f.hero == "itachi_opus":
		# Tsukuyomi needs the rival inside the gaze cone, in sight and not dodging.
		if d.length() < stats.range - 20.0 and rival.action != "dash" and rival.invuln <= 0.0 \
				and rival.get("genjutsu", 0.0) <= 0.0 and grid.clear_line(f.pos, rival.pos):
			return d.normalized()
	elif f.hero == "sol":
		if d.length() > 140.0 and d.length() < 460.0 and (not f.grounded or d.y < -60.0):
			return d.normalized()
	elif d.length() < stats.range + 12.0:
		return d.normalized()
	return Vector2.ZERO


func _lead(f: Dictionary, rival: Dictionary, d: Vector2) -> Vector2:
	var kind: String = f.ammo[0]
	# The bow lets go after the draw: by then an airborne shooter has moved
	# and fallen a little, which also changes what the shot carries.
	var lag: float = tune.draw * R.DT
	var own: Vector2 = f.vel
	var moved: Vector2 = f.vel * lag
	if not f.grounded:
		var weight: float = R.HEROES[f.hero].gravity
		moved.y += weight * lag * lag * 0.5
		own.y = minf(own.y + weight * lag, R.MAX_FALL)
	var carried: Vector2 = (own * R.HEROES[f.hero].inherit).limit_length(R.INHERIT_CAP)
	d -= moved * 0.5
	var t := d.length() / R.SPEED
	var lead := d
	# Two refinements of the flight time. An airborne rival is expected to
	# follow its own arc; the shooter's carried movement and the arrow's drop
	# are aimed away.
	for i in 2:
		var ahead: float = t + tune.draw * R.DT * 0.35
		var travel: Vector2 = rival.vel * ahead
		if not rival.grounded:
			var fall: float = R.HEROES[rival.hero].gravity
			travel.y = minf(rival.vel.y * ahead + fall * ahead * ahead * 0.5, R.MAX_FALL * ahead)
		lead = d + travel * 0.69 - carried * t
		lead.y -= R.arrow_drop(kind, t)
		t = lead.length() / R.SPEED
	return lead.normalized().rotated(rng.randf_range(-tune.error, tune.error))


func _safe_bomb(f: Dictionary, dir: Vector2) -> bool:
	var velocity: Vector2 = dir * R.SPEED + R.carried(f)
	var p: Vector2 = f.pos + dir * 12.0
	for i in 22:
		velocity.y += R.arrow_gravity(f.ammo[0], (i + 1) * R.DT) * R.DT
		p = Maps.wrap_pos(p + velocity * R.DT)
		if grid.solid(p):
			return Maps.delta(f.pos, p).length() > R.BOMB_RADIUS + 25.0
	return true


func _dodge(world: Dictionary, f: Dictionary, m: Dictionary, input: Dictionary) -> bool:
	if m.melee > 0 or m.ult >= 0 or m.dash > 0 or f.dash_cd > 0.0:
		watch = -1
		return false
	for a: Dictionary in world.arrows:
		if a.stuck or a.owner == f.id:
			continue
		var d := Maps.delta(f.pos, a.pos)
		var v: Vector2 = a.vel - f.vel
		var t := -d.dot(v) / maxf(v.length_squared(), 1.0)
		if t <= 0.0 or t > 0.52 or (d + v * t).length_squared() > 48.0 * 48.0:
			continue
		if a.kind != "bolt" and not grid.clear_line(f.pos, a.pos):
			continue
		if a.id != watch:
			watch = a.id
			seen = elapsed
		if elapsed - seen >= tune.reaction and t <= 0.15:
			input.dash = true
			input.move = d.normalized()
			watch = -1
			return true
		return false
	watch = -1
	return false


func _choose(world: Dictionary, f: Dictionary, input: Dictionary) -> void:
	var nearest := INF
	var goal: Vector2 = f.pos
	target = -1
	for other: Dictionary in world.fighters:
		if other.id == f.id or not other.alive:
			continue
		var gap := Maps.delta(f.pos, other.pos).length()
		if not grid.clear_line(f.pos, other.pos):
			gap += 165.0
		if other.invuln > 0.0 or other.action == "dash":
			gap += 130.0
		if gap < nearest:
			nearest = gap
			target = other.id
			goal = other.pos

	# Storm presses in and Mizu keeps a little more room, changing lanes often.
	if target >= 0 and not f.ammo.is_empty():
		var gap := Maps.delta(f.pos, goal)
		var stance: float = {"storm": 226.0, "mizu": 290.0, "sol": 275.0, "itachi_astra": 238.0, "itachi_neon": 265.0, "itachi_opus": 285.0}.get(f.hero, 260.0) + preferred
		if nearest < stance and absf(gap.y) < 105.0:
			var away := -signf(gap.x) if absf(gap.x) > 3.0 else float(-f.facing)
			goal = Maps.wrap_pos(f.pos + Vector2(away * (stance - nearest + 38.0), 0.0))
		elif elapsed + 61 < ready and draw == 0:
			if elapsed >= patrol_end:
				patrol = _perch(f)
				patrol_end = elapsed + rng.randi_range(85, 165)
			goal = patrol
		elif nearest < tune.range - 15.0 and grid.clear_line(f.pos, goal):
			goal = f.pos
	var supply := 160.0
	if f.ammo.is_empty():
		supply = minf(nearest * 1.3, 625.0)
	if f.ammo.size() < R.MAX_AMMO:
		for c: Dictionary in world.chests:
			var distance := Maps.delta(f.pos, c.pos).length()
			if distance < supply:
				goal = c.pos
				supply = distance
		if f.ammo.is_empty():
			for a: Dictionary in world.arrows:
				if not a.stuck:
					continue
				var distance := Maps.delta(f.pos, a.pos).length()
				if distance < supply:
					supply = distance
					goal = a.pos

	var d := Maps.delta(f.pos, goal)
	if reach >= 0.0:
		# Both sides are closed: never route through the seam and keep the
		# goal in the open middle with room to spare.
		var edge := minf(reach + R.HALF.x + CURTAIN_ROOM, Maps.WIDTH * 0.5)
		d.x = clampf(goal.x, edge, Maps.WIDTH - edge) - fposmod(f.pos.x, Maps.WIDTH)
	# Toroidal distance can suggest jumping through the underside of the
	# opponent's ledge forever. Once the bow has been ready for two seconds
	# without a clear shot, take the opposite route by dropping off a ledge.
	if elapsed > ready + 2 * R.HZ and d.y < -180.0 and not grid.clear_line(f.pos, goal):
		d.y += Maps.HEIGHT
	move = Vector2(signf(d.x) if absf(d.x) > 18.0 else 0.0, 0.0)
	if d.length_squared() > 30.0 * 30.0 and Maps.delta(last_pos, f.pos).length_squared() < 16.0 * 16.0:
		trapped += tune.reaction
	else:
		trapped = 0
	last_pos = f.pos
	if trapped > 68:
		move.x = -f.facing
		trapped = 0
		_jump(input)
		if f.dash_cd <= 0.0:
			input.dash = true
		return
	if f.grounded:
		if d.y > 50.0:
			move.x = _exit(f.pos, d.x)
		elif elapsed > jump_ready and draw == 0 and (d.y < -40.0 or (absf(d.x) < 115.0 and d.length_squared() > 400.0) or rng.randf() < 0.10):
			if grid.blocked(f.pos - Vector2(0, 65), f.half):
				move.x = _exit(f.pos - Vector2(0, 145), d.x)
			else:
				_jump(input)
	elif absf(d.x) < 45.0 and d.y > 55.0:
		move.y = 1.0
	elif elapsed > jump_ready and grid.blocked(f.pos + Vector2(move.x * 4.0, 0.0), f.half):
		_jump(input)


func _jump(input: Dictionary) -> void:
	input.jump = true
	jump_left = rng.randi_range(49, 69)
	jump_ready = elapsed + 46


func _exit(center: Vector2, preferred: float) -> float:
	# Search for an actual gap, including platforms joined across the seam.
	var feet := center + Vector2(0, R.HALF.y + 3)
	var first := signf(preferred) if absf(preferred) > 0.01 else 1.0
	for i in 17:
		var offset := Vector2(first * (i + 0.5) * Maps.TILE, 0)
		if not grid.solid(feet + offset) and _open(feet + offset):
			return first
		if not grid.solid(feet - offset) and _open(feet - offset):
			return -first
	return first


func _perch(f: Dictionary) -> Vector2:
	var best: Vector2 = f.pos
	var weight := -INF
	for p: Rect2 in grid.ledges:
		var center := Vector2(p.get_center().x, p.position.y - R.HALF.y)
		var d := Maps.delta(f.pos, center)
		if d.y < -225.0 or absf(d.x) > 465.0 or d.length() < 60:
			continue
		var score := rng.randf_range(0.0, 330.0) - absf(d.y) * 0.25
		if score > weight:
			weight = score
			best = center
	return best


## How far the curtain will reach shortly, or -1 while it is not coming yet.
func _curtain(world: Dictionary) -> float:
	if world.mode not in R.CURTAIN_MODES or world.phase != "playing" \
			or world.remaining > R.CURTAIN_TIME + CURTAIN_WARN:
		return -1.0
	return R.curtain(world.mode, world.phase, world.remaining - CURTAIN_LOOK)


## Distance an archer drifts while turning back from this speed: in the air,
## or on slippery ice when `grip` is the ice braking.
static func _glide(speed: float, grip := R.AIR_ACCEL) -> float:
	return speed * speed / (2.0 * grip)


## Whether a dodge ending here is clear of the curtain, without crossing the seam.
func _clear(x: float, half: float) -> bool:
	return R.curtain_gap(x, half, maxf(near_reach, 0.0)) > 12.0 and absf(x - Maps.WIDTH * 0.5) < Maps.WIDTH * 0.5


## Whether a drop at this point stays clear of the coming curtain.
func _open(p: Vector2) -> bool:
	return reach < 0.0 or R.curtain_gap(p.x, R.HALF.x, reach) >= CURTAIN_ROOM


func _across_curtain(world: Dictionary, a: Vector2, b: Vector2) -> bool:
	return R.curtain(world.mode, world.phase, world.remaining) > 0.0 \
			and absf(fposmod(a.x, Maps.WIDTH) - fposmod(b.x, Maps.WIDTH)) > Maps.WIDTH * 0.5


## Runs every tick after the plan: steering, dodges, wall kicks, dash jumps
## and lunges never carry the archer into the curtain.
func _shun_curtain(f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	if reach < 0.0:
		return
	var x := fposmod(f.pos.x, Maps.WIDTH)
	var inward := 1.0 if x < Maps.WIDTH * 0.5 else -1.0
	var room := R.curtain_gap(x, f.half.x, reach)
	var stats: Dictionary = R.HEROES[f.hero]
	var move: Vector2 = input.get("move", Vector2.ZERO)
	var out := maxf(0.0, -f.vel.x * inward)
	if f.grounded and grid.on_ice(f.pos, f.half):
		# Slippery ice: steer by where the slide would stop, so turning back
		# at the seam never carries the archer into the other side.
		var stop: float = x + signf(f.vel.x) * _glide(absf(f.vel.x), R.ICE_GRIP)
		var side := 1.0 if stop < Maps.WIDTH * 0.5 else -1.0
		if R.curtain_gap(stop, f.half.x, reach) < CURTAIN_ROOM:
			move.x = side
		elif f.vel.x * side < 0.0 and R.curtain_gap(stop - side * 40.0, f.half.x, reach) < CURTAIN_ROOM:
			move.x = 0.0
	elif room < CURTAIN_ROOM + _glide(out) and move.x * inward <= 0.0:
		move.x = inward
		if f.grounded and grid.blocked(f.pos + Vector2(inward * 4.0, 0), f.half) and m.dash == 0:
			_jump(input)
			input.jump_held = true
	input.move = move
	if input.get("dash", false):
		# Dodge along a lane that ends clear of the curtain, upwards if none does.
		var dir := move.normalized() if not move.is_zero_approx() else Vector2(f.facing, 0)
		var speed: float = absf(dir.x) * stats.dash
		# A dodge brakes to a stop by itself, so its reach is its whole travel.
		var travel := R.dash_travel(speed)
		if not _clear(x + signf(dir.x) * travel, f.half.x):
			if _clear(x - signf(dir.x) * travel, f.half.x):
				input.move = Vector2(-dir.x, dir.y)
			else:
				input.move = Vector2(0.0, 1.0 if dir.y > 0.5 else -1.0)
	if input.get("jump", false):
		# A super jump launches along the dodge, a wall jump away from the
		# wall. In the air a press only matters at a wall, now or later from
		# the jump buffer.
		var push := 0.0
		# A super jump keeps the dodge's speed, so it carries much further.
		var carry := 280.0
		if m.dash > 0 and not m.dash_kick and m.wall != 0:
			push = -m.wall
		elif m.dash > 0 and not m.dash_kick and m.dash_x != 0:
			push = m.dash_x
			carry = maxf(carry, _glide(absf(f.vel.x), R.AIR_DRAG) + CURTAIN_ROOM)
		elif m.dash == 0 and input.get("dash", false) and input.move.y <= 0.5:
			# Jump and dodge pressed together: a super jump on the next tick.
			# Against a wall it turns into a wall jump the other way.
			push = signf(input.move.x) if input.move.x != 0.0 else float(f.facing)
			if m.wall == push or grid.blocked(f.pos + Vector2(push * 4.0, 0), f.half):
				push = -push
			carry = maxf(carry, _glide(stats.dash * R.DASH_BURST, R.AIR_DRAG) + CURTAIN_ROOM)
		elif not f.grounded and m.wall != 0:
			push = -m.wall
		elif not f.grounded and m.coyote == 0:
			# A buffered press may kick off a wall either way: assume the worst.
			push = -inward
		if push * inward < 0.0 and room < carry:
			input.jump = false
	if input.get("ult", false) and f.hero == "mizu" and m.get("echo_armed", 0) <= 0:
		var lunge: float = R.direction(input, "aim").x * stats.range
		if lunge * inward < 0.0 and absf(lunge) > room - 20.0:
			input.erase("ult")
