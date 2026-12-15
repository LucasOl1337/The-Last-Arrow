extends RefCounted

## Bots submit ordinary button edges. Perception, planning, and bow release
## run on different clocks, so an archer can genuinely dodge a committed shot.
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const Arsenal = preload("res://sim/arsenal.gd")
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
	_react_gimmicks(world, f, m, input)
	_shun_curtain(world, f, m, input)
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
	if m.dash == R.DASH - 7 and m.dash_x != 0 and f.grounded and tune.reaction <= 23:
		_jump(input)
		input.jump_held = true
	if m.get("ledge", 0) != 0:
		_jump(input)
		input.jump_held = true
		return input
	# Detonate armed remote Trigger mines when a rival is in blast range and bot is safe.
	if _should_detonate(world, f, m):
		input.shoot = true
		return input
	# Climb away from rising magma tide (Lava Orb).
	var orbs: Dictionary = world.get("orbs", {})
	if orbs.get("lava_phase", "idle") != "idle" and f.pos.y + f.half.y > orbs.get("lava_y", Maps.HEIGHT) - 120.0:
		if f.grounded or f.get("wings", false):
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
		if draw == 0 and not f.ammo.is_empty() and f.ammo[0] in ["bomb", "super_bomb"]:
			input.cancel = not _safe_bomb(f, aim, f.ammo[0])
		return input
	if elapsed < 165 or m.dash > 0:
		return input
	var rival: Dictionary = world.fighters[target]
	if rival.invuln > 0.0:
		return input
	var d := Maps.delta(f.pos, rival.pos)
	var distance := d.length()
	var stats: Dictionary = R.HEROES[f.hero]
	var visible := grid.clear_line(f.pos, rival.pos) and not _across_curtain(world, f.pos, rival.pos)
	var special := Vector2.ZERO
	if elapsed >= next_ult and f.ult_cd <= 0.0 and (visible or f.hero == "nyx"):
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
	elif elapsed >= ready and distance <= tune.range and not f.ammo.is_empty() and (visible or f.ammo[0] in ["bolt", "drill"]):
		var kind: String = f.ammo[0]
		var dir := _lead(f, rival, d)
		var bomb_rad := Arsenal.SUPER_BOMB_RADIUS if kind == "super_bomb" else Arsenal.BOMB_RADIUS
		if kind not in ["bomb", "super_bomb"] or (distance > bomb_rad + 30.0 and _safe_bomb(f, dir, kind)):
			draw = tune.draw
			patrol_end = 0
			aim = dir
			ready = elapsed + tune.reload + rng.randi_range(0, 55)
			input.aim = aim
			input.shoot = true
			input.shoot_held = true
	return input


func _special(f: Dictionary, rival: Dictionary, d: Vector2, stats: Dictionary) -> Vector2:
	# Storm discharges around itself; Mizu lunges along a straight lane;
	# Kazan dives/surges into fiery nova range; Nyx blinks onto rivals (even across thin walls) or escapes close threats.
	var dist := d.length()
	if f.hero == "storm":
		var t: float = stats.impact * R.DT
		var travel: Vector2 = rival.vel * t * 0.72
		if not rival.grounded:
			travel.y += R.HEROES[rival.hero].gravity * t * t * 0.33
		var future := Maps.delta(f.pos, grid.trace(rival.pos, travel))
		if dist < stats.radius + 15.0 and future.length() < stats.radius + 20.0:
			return d.normalized()
	elif f.hero == "kazan":
		if dist > 55.0 and dist < stats.range + stats.radius * 0.40:
			var lead_d: Vector2 = d + rival.vel * 0.06
			return lead_d.normalized() if not lead_d.is_zero_approx() else d.normalized()
	elif f.hero == "nyx":
		if dist < 56.0:
			# Close-range escape blink away from threat while leaving a lunar vortex!
			var away := (-d).normalized() if dist > 1.0 else Vector2(-f.facing, -0.5).normalized()
			return away
		if dist >= stats.range - stats.radius * 0.65 and dist <= stats.range + stats.radius * 0.65:
			var heading := d.normalized()
			var dest := Maps.wrap_pos(f.pos + heading * stats.range)
			if not grid.blocked(dest, f.half) and Maps.delta(dest, rival.pos).length() <= stats.radius * 0.85:
				return heading
	elif dist < stats.range + 36.0:
		return d.normalized()
	return Vector2.ZERO


func _lead(f: Dictionary, rival: Dictionary, d: Vector2) -> Vector2:
	var kind: String = f.ammo[0] if not f.ammo.is_empty() else "normal"
	var spd := Arsenal.arrow_speed(kind)
	var t := d.length() / spd
	var weight: float = R.HEROES[f.hero].inherit
	var gravity := 0.0 if kind in ["laser", "feather"] else (R.BOLT_GRAVITY if kind == "bolt" else R.GRAVITY)
	var lead: Vector2 = d + (rival.vel * 0.69 - f.vel * weight) * (t + tune.draw * R.DT * 0.35)
	lead.y -= gravity * t * t * 0.5
	return lead.normalized().rotated(rng.randf_range(-tune.error, tune.error))


func _safe_bomb(f: Dictionary, dir: Vector2, kind := "bomb") -> bool:
	var velocity: Vector2 = dir * R.SPEED + f.vel * R.HEROES[f.hero].inherit
	var p: Vector2 = f.pos + dir * 12.0
	var rad := Arsenal.SUPER_BOMB_RADIUS if kind == "super_bomb" else Arsenal.BOMB_RADIUS
	for i in 22:
		velocity.y += R.GRAVITY * R.DT
		p = Maps.wrap_pos(p + velocity * R.DT)
		if grid.solid(p):
			return Maps.delta(f.pos, p).length() > rad + 25.0
	return true


func _should_detonate(world: Dictionary, f: Dictionary, m: Dictionary) -> bool:
	if m.get("trigger_cd", 0) > 0:
		return false
	for a: Dictionary in world.arrows:
		if a.kind != "trigger" or not a.get("armed", false) or a.owner != f.id:
			continue
		if Maps.delta(f.pos, a.pos).length() <= Arsenal.TRIGGER_RADIUS + 18.0:
			continue
		for other: Dictionary in world.fighters:
			if other.id != f.id and other.alive and Maps.delta(a.pos, other.pos).length() <= Arsenal.TRIGGER_RADIUS - 8.0:
				return true
	return false


func _dodge(world: Dictionary, f: Dictionary, m: Dictionary, input: Dictionary) -> bool:
	if m.melee > 0 or m.ult >= 0 or not m.air_dash or f.dash_cd > 0.0:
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
		if world.mode == "team_deathmatch" and f.get("team", -1) >= 0 and other.get("team", -2) == f.get("team", -1):
			continue
		var gap := Maps.delta(f.pos, other.pos).length()
		if not grid.clear_line(f.pos, other.pos):
			gap += 165.0
		if other.invuln > 0.0:
			gap += 130.0
		if other.get("mirror", false) and other.get("cloak_alpha", 1.0) <= 0.25:
			gap += 220.0
		if other.get("imprisoned", false):
			gap -= 140.0
		if gap < nearest:
			nearest = gap
			target = other.id
			goal = other.pos
	if world.mode == "warlord" and world.has("chalice"):
		var ch: Dictionary = world.chalice
		if Maps.delta(f.pos, ch.pos).length() < nearest + 120.0:
			goal = ch.pos

	# Storm presses in and Mizu keeps a little more room, changing lanes often.
	if target >= 0 and not f.ammo.is_empty():
		var gap := Maps.delta(f.pos, goal)
		var stance: float = {"storm": 210.0, "mizu": 240.0, "kazan": 248.0, "nyx": 285.0}[f.hero] + preferred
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
	elif f.get("wings", false) and d.y < -60.0 and f.vel.y > 0.0:
		_jump(input)
		input.jump_held = true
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
	if (world.mode not in R.CURTAIN_MODES and world.mode not in R.EXTRA_CURTAIN_MODES) \
			or world.phase != "playing" or "NoTimeLimit" in world.get("variants_active", []) \
			or world.remaining > R.CURTAIN_TIME + CURTAIN_WARN:
		return -1.0
	return R.curtain(world.mode, world.phase, world.remaining - CURTAIN_LOOK)


## Distance an archer drifts while turning back from this speed: in the air,
## or on slippery ice when `grip` is the ice braking.
static func _glide(speed: float, grip := 2550.0) -> float:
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
func _shun_curtain(world: Dictionary, f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	if reach < 0.0:
		return
	var x := fposmod(f.pos.x, Maps.WIDTH)
	var inward := 1.0 if x < Maps.WIDTH * 0.5 else -1.0
	var room := R.curtain_gap(x, f.half.x, reach)
	var stats: Dictionary = R.HEROES[f.hero]
	var move: Vector2 = input.get("move", Vector2.ZERO)
	var out := maxf(0.0, -f.vel.x * inward)
	var g: Dictionary = world.get("gimmicks", {})
	var extra_room := 0.0
	var wind: Dictionary = g.get("wind", {})
	if wind.get("active", false) and wind.get("blowing", false) and wind.dir.x * inward < -0.1:
		extra_room += 150.0
	var on_coals := false
	if f.grounded:
		var feet_r := Rect2(f.pos.x - f.half.x, f.pos.y + f.half.y - 6.0, f.half.x * 2.0, 12.0)
		for c: Dictionary in g.get("hot_coals", []):
			if c.rect.intersects(feet_r):
				on_coals = true
				extra_room += 160.0
				break
	if f.grounded and grid.on_ice(f.pos, f.half):
		# Slippery ice: steer by where the slide would stop, so turning back
		# at the seam never carries the archer into the other side.
		var stop: float = x + signf(f.vel.x) * _glide(absf(f.vel.x), R.ICE_GRIP)
		var side := 1.0 if stop < Maps.WIDTH * 0.5 else -1.0
		var stop_gap := R.curtain_gap(stop, f.half.x, reach)
		if stop_gap < CURTAIN_ROOM:
			move.x = side
			if stop_gap < 0.0 and f.vel.x * inward < -100.0 and f.dash_cd <= 0.0 and m.dash == 0:
				input.dash = true
				move = Vector2(inward, 0.0)
		elif f.vel.x * side < 0.0 and R.curtain_gap(stop - side * 40.0, f.half.x, reach) < CURTAIN_ROOM:
			move.x = 0.0
		if grid.solid(Vector2(Maps.WIDTH * 0.5, f.pos.y)) \
				and grid.solid(Vector2(Maps.WIDTH * 0.5, f.pos.y - 100.0)) and room > 85.0:
			# Dead-end ice shelf split by a tall central pillar: drop off before the curtain seals it.
			move.x = -inward
	elif room < CURTAIN_ROOM + extra_room + _glide(out) and (move.x * inward <= 0.0 or on_coals):
		move.x = inward
		var ahead: Vector2 = f.pos + Vector2(inward * 18.0, 0)
		var dyn_block := _dyn_blocked(g, ahead, f.half)
		var wall_ahead: bool = grid.blocked(f.pos + Vector2(inward * 4.0, 0), f.half) or dyn_block
		if wall_ahead and m.dash == 0:
			if f.grounded or m.wall == int(inward):
				_jump(input)
				input.jump_held = true
			elif m.air_dash and f.dash_cd <= 0.0 and room < 120.0:
				input.dash = true
				move = Vector2(inward, -0.6).normalized()
	if not f.grounded and f.vel.y > 100.0 and m.wall == int(inward) and room < CURTAIN_ROOM + 60.0:
		move.y = 1.0
	input.move = move
	if input.get("dash", false):
		# Dodge along a lane that ends clear of the curtain, upwards if none does.
		var dir := move.normalized() if not move.is_zero_approx() else Vector2(f.facing, 0)
		var speed: float = absf(dir.x) * stats.dash
		var travel := speed * R.DASH * R.DT + _glide(speed)
		if not _clear(x + signf(dir.x) * travel, f.half.x):
			if _clear(x - signf(dir.x) * travel, f.half.x):
				input.move = Vector2(-dir.x, dir.y)
			else:
				input.move = Vector2(0.0, 1.0 if dir.y > 0.5 else -1.0)
	if m.get("ledge", 0) != 0:
		input.move = Vector2(inward, 0.0)
		input.jump = true
		input.jump_held = true
		return
	if input.get("jump", false):
		# A dash jump launches along the dash or off a wall. In the air a
		# press only matters at a wall, now or later from the jump buffer.
		var push := 0.0
		if m.dash > 0 and m.dash_x != 0 and not m.boost:
			var rebound: bool = m.wall == m.dash_x or grid.blocked(f.pos + Vector2(f.vel.x * R.DT, 0), f.half)
			push = -m.dash_x if rebound else m.dash_x
		elif not f.grounded and m.wall != 0:
			push = -m.wall
		elif not f.grounded and m.coyote == 0:
			# A buffered press may kick off a wall either way: assume the worst.
			push = -inward
		if push * inward < 0.0 and room < 280.0:
			input.jump = false
	if input.get("ult", false) and f.hero in ["mizu", "kazan", "nyx"]:
		var lunge: float = R.direction(input, "aim").x * stats.range
		if lunge * inward < 0.0 and absf(lunge) > room - 20.0:
			input.erase("ult")


static func _dyn_blocked(g: Dictionary, p: Vector2, half: Vector2) -> bool:
	var body := Rect2(p - half, half * 2.0)
	for b: Dictionary in g.get("switch_blocks", []):
		if b.solid and b.rect.intersects(body):
			return true
	for b: Dictionary in g.get("shift_blocks", []) + g.get("sensor_blocks", []):
		if b.rect.intersects(body):
			return true
	for b: Dictionary in g.get("moon_glass", []):
		if b.intact and b.rect.intersects(body):
			return true
	for b: Dictionary in g.get("proximity_blocks", []):
		if b.solid and b.rect.intersects(body):
			return true
	return false


## Gimmick awareness: steer clear of lava, spikeballs, fire pools, falling
## icicles and closing crushers; opportunistically use jump pads and shoot
## lanterns or exploding orbs near rivals.
func _react_gimmicks(world: Dictionary, f: Dictionary, m: Dictionary, input: Dictionary) -> void:
	var g: Dictionary = world.get("gimmicks", {})
	if g.is_empty():
		return
	# When the curtain is closing tightly, curtain survival takes strict priority.
	if reach >= 0.0 and R.curtain_gap(f.pos.x, f.half.x, reach) < 220.0:
		return
	var steer: Vector2 = input.get("move", Vector2.ZERO)
	# 1. Avoid rising Lava
	var lava: Dictionary = g.get("lava", {})
	if lava.get("active", false) and f.pos.y + f.half.y > lava.y - 115.0:
		if f.grounded or m.wall != 0:
			_jump(input)
			input.jump_held = true
		elif m.air_dash and f.dash_cd <= 0.0 and f.pos.y + f.half.y > lava.y - 60.0:
			input.dash = true
			steer = Vector2(0.0, -1.0)
	# 2. Avoid Spikeballs
	for sb: Dictionary in g.get("spikeballs", []):
		if not sb.get("alive", true):
			continue
		var d := Maps.delta(sb.pos, f.pos)
		if d.length() < 95.0:
			steer.x = signf(d.x) if absf(d.x) > 4.0 else float(-f.facing)
			if d.y < 10.0 and f.grounded:
				_jump(input)
			elif d.length() < 56.0 and m.air_dash and f.dash_cd <= 0.0:
				input.dash = true
				steer = d.normalized()
	# 3. Avoid Fire Pools from shattered Lanterns
	for pool: Dictionary in g.get("fire_pools", []):
		var d := Maps.delta(pool.pos, f.pos)
		if absf(d.x) < pool.width * 0.5 + 32.0 and absf(d.y) < 64.0:
			steer.x = signf(d.x) if absf(d.x) > 4.0 else 1.0
			if f.grounded:
				_jump(input)
	# 4. Dodge Falling Icicles
	for ic: Dictionary in g.get("icicles", []):
		if ic.state in ["shaking", "falling"]:
			var d := Maps.delta(ic.pos, f.pos)
			if absf(d.x) < 55.0 and d.y > 0.0 and d.y < 320.0:
				steer.x = 1.0 if d.x >= 0.0 else -1.0
	# 5. Evade ShiftBlocks / SensorBlocks moving toward us
	for blk: Dictionary in g.get("shift_blocks", []) + g.get("sensor_blocks", []):
		if blk.state in ["moving", "closing", "shaking"]:
			var d := Maps.delta(blk.rect.get_center(), f.pos)
			if d.length() < 120.0:
				steer.x = signf(d.x) if absf(d.x) > 6.0 else float(-f.facing)
				if f.grounded:
					_jump(input)
	# 6. Ride JumpPads when target is genuinely above us (not via top-wrap)
	if target >= 0 and target < world.fighters.size() and world.fighters[target].alive:
		var rival: Dictionary = world.fighters[target]
		if rival.pos.y < f.pos.y - 150.0 and not grid.blocked(f.pos - Vector2(0, 65), f.half):
			for pad: Dictionary in g.get("jump_pads", []):
				var dp := Maps.delta(f.pos, pad.pos)
				if absf(dp.x) < 160.0 and absf(dp.y) < 55.0:
					steer.x = signf(dp.x)
					break
		# 7. Shoot Lanterns or Exploding Orbs when a rival is near them!
		if elapsed >= ready and draw == 0 and not f.ammo.is_empty() and m.dash == 0 and m.ult < 0:
			for orb: Dictionary in g.get("exploding_orbs", []):
				if not orb.alive:
					continue
				if Maps.delta(orb.pos, rival.pos).length() < 145.0 and Maps.delta(f.pos, orb.pos).length() > 165.0 \
						and grid.clear_line(f.pos, orb.pos):
					aim = Maps.delta(f.pos, orb.pos).normalized()
					draw = tune.draw
					ready = elapsed + tune.reload
					input.aim = aim
					input.shoot = true
					input.shoot_held = true
					break
			if draw == 0:
				for lan: Dictionary in g.get("lanterns", []):
					if lan.state != "hanging":
						continue
					var drop_dx := absf(Maps.delta(lan.pos, rival.pos).x)
					if drop_dx < 75.0 and rival.pos.y > lan.pos.y and Maps.delta(f.pos, lan.pos).length() < tune.range \
							and grid.clear_line(f.pos, lan.pos):
						aim = Maps.delta(f.pos, lan.pos).normalized()
						draw = tune.draw
						ready = elapsed + tune.reload
						input.aim = aim
						input.shoot = true
						input.shoot_held = true
						break
	input.move = steer
