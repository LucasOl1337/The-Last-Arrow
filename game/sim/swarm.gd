extends RefCounted

## Deterministic campaign enemies. `warn` counts seconds to release, `aim`
## shows direction and `locked` marks the committed part of the windup.
## `timer` counts down a dart, blink, recovery, stun or charge. New shots
## expose `arm` (seconds until dangerous); dash and melee can dispel them.
##
## wisp  - stops to aim, recoils and rests, then darts to a new firing lane.
##         Hardcore: fan of three, sidesteps arrows outside committed actions.
## ram   - armoured charger. Locks a line, rears back, then rushes along it and
##         is stunned if it hits stone. A dash into it while it rears staggers
##         it (hardcore: tracks during the first part of the windup, charges
##         twice and recovers faster).
## seer  - keeps its distance, needs a clear line, aims a long glowing lance
##         that stops tracking before release. Blinks away from heroes who
##         come close; a hit during the windup breaks its focus (hardcore:
##         lances curve a little at first, flanked by splinters, and it shrugs
##         hits off).
## queen - boss in three phases at 2/3 and 1/3 health. Fans, rings, brood of
##         wisps, a dive at a locked point (then she reels, open to hits) and a
##         spiral in the last phase. Each phase change clears every hostile
##         shot and protects her briefly.
const Maps = preload("res://sim/maps.gd")

const DT := 1.0 / 120.0
const HERO_HALF := Vector2(17, 32)
const KINDS := {
	"wisp": {"radius": 14.0, "speed": 150.0, "accel": 560.0, "protect": 0.8},
	"ram": {"radius": 22.0, "speed": 115.0, "accel": 420.0, "protect": 0.9},
	"seer": {"radius": 16.0, "speed": 135.0, "accel": 520.0, "protect": 0.9},
	"queen": {"radius": 42.0, "speed": 100.0, "accel": 260.0, "protect": 1.6},
}
const MAX_HAZARDS := 120
const MAX_MONSTERS := 32
## Probe angles tried, in order, when the straight path is blocked.
const TURNS := [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9, 2.6, -2.6]
## Forgiveness: a shot must sink this deep into a hero's box to count.
const GRACE := 3.0
const DASH_REACH := 14.0
const MELEE_REACH := 70.0

var state: Dictionary
var grid: Maps
var events: Array
var hardcore: bool

var _next_id := 1
var _initiative := 0
var _active := 0
var _danger := {}


func _init(world: Dictionary, map_data: Maps, log: Array, hard: bool) -> void:
	state = world
	grid = map_data
	events = log
	hardcore = hard
	if not state.has("monsters"):
		state.monsters = []
	if not state.has("hazards"):
		state.hazards = []
	for m: Dictionary in state.monsters:
		_next_id = maxi(_next_id, int(m.get("id", 0)) + 1)


func spawn(kind: String, pos: Vector2, hp: int) -> void:
	if not KINDS.has(kind):
		kind = "wisp"
	var info: Dictionary = KINDS[kind]
	var id := _next_id
	_next_id += 1
	var side := 1.0 if id % 2 == 0 else -1.0
	var m := {
		"id": id, "kind": kind, "pos": Maps.wrap_pos(pos), "hp": maxi(1, hp), "max_hp": maxi(1, hp),
		"radius": info.radius, "flash": 0.0, "spawn": info.protect, "warn": 0.0,
		"aim": Vector2(side, 0.0), "vel": Vector2.ZERO,
		# Optional fields, also useful to the renderer.
		"state": "idle", "timer": 0.0, "cd": 0.9 + 0.23 * (id % 5), "phase": 1, "target": -1,
		"side": side, "age": 0.0, "seen_flash": 0.0, "dodge_cd": 0.0, "blink_cd": 1.5,
		"locked": false, "detour": 0.0, "detour_dir": Vector2.ZERO, "check": Maps.wrap_pos(pos),
		"check_t": 0.5, "chain": 0, "pattern": 0, "pattern_name": "", "spin": 0.0, "spin_t": 0.0,
		"lock": Vector2.ZERO, "lane": Vector2(-1, -1), "lane_cd": 0.0,
		"ghost": false, "minion": false,
	}
	if grid.blocked(m.pos, _half(m)):
		_unstick(m)
	state.monsters.append(m)


func step() -> Array[int]:
	_initiative = maxi(0, _initiative - 1)
	_danger.clear()
	var monsters: Array = state.monsters
	var fighters: Array = state.get("fighters", [])
	_active = 0
	for m: Dictionary in monsters:
		if m.get("state", "") in ["windup", "charge", "volley"]:
			_active += 1
	var count := monsters.size()
	for i in count:
		var m: Dictionary = monsters[i]
		var hit := _timers(m)
		var target := _target(m, fighters)
		match m.kind:
			"ram":
				_ram(m, target)
			"seer":
				_seer(m, target, hit)
			"queen":
				_queen(m, target)
			_:
				_wisp(m, target, hit)
	_separate(monsters)
	_hazards(fighters)
	_contacts(monsters, fighters)
	var out: Array[int] = []
	for id: int in _danger:
		out.append(id)
	out.sort()
	return out


# --- shared helpers -------------------------------------------------------

func _timers(m: Dictionary) -> bool:
	var flash: float = m.get("flash", 0.0)
	var hit: bool = flash > m.get("seen_flash", 0.0) + 0.000001
	m.flash = maxf(0.0, flash - DT)
	m.seen_flash = m.flash
	m.spawn = maxf(0.0, float(m.get("spawn", 0.0)) - DT)
	m.age = float(m.get("age", 0.0)) + DT
	m.cd = maxf(0.0, float(m.get("cd", 0.0)) - DT)
	m.dodge_cd = maxf(0.0, float(m.get("dodge_cd", 0.0)) - DT)
	m.blink_cd = maxf(0.0, float(m.get("blink_cd", 0.0)) - DT)
	return hit


func _alive(f: Dictionary) -> bool:
	return f.get("alive", true) and f.has("pos")


## Nearest living hero, sticking with the current one unless another is much
## closer, so monsters do not flicker between two targets.
func _target(m: Dictionary, fighters: Array) -> Dictionary:
	# Don't hand a charged shot to another player mid-warning, even on death.
	if m.state == "windup":
		for f: Dictionary in fighters:
			if f.get("id", -1) == m.target and _alive(f):
				return f
		return {}
	var best: Dictionary = {}
	var best_d := INF
	var current: Dictionary = {}
	var current_d := INF
	for f: Dictionary in fighters:
		if not _alive(f):
			continue
		var d := Maps.delta(m.pos, f.pos).length_squared()
		if f.get("id", -1) == m.target:
			current = f
			current_d = d
		if d < best_d:
			best_d = d
			best = f
	if not current.is_empty() and current_d < best_d * 1.69:
		return current
	m.target = best.get("id", -1)
	return best


func _half(m: Dictionary) -> Vector2:
	return Vector2.ONE * (m.radius * 0.7)


func _hc(normal: float, hard: float) -> float:
	return hard if hardcore else normal


func _look(m: Dictionary, target: Dictionary) -> Vector2:
	if target.is_empty():
		return m.aim
	var d := Maps.delta(m.pos, target.pos)
	return d.normalized() if d.length_squared() > 1.0 else Vector2(m.aim)


func _sees(m: Dictionary, target: Dictionary) -> bool:
	return not target.is_empty() and grid.clear_line(m.pos, target.pos)


func _token(cost := 1) -> bool:
	var limit := 5 if hardcore else 3
	if _initiative > 0 or _active + cost > limit:
		return false
	_active += cost
	_initiative = 16 if hardcore else 22
	return true


func _begin(m: Dictionary, name: String, warn: float) -> void:
	m.state = name
	m.locked = false
	m.warn = warn
	m.timer = 0.0


func _idle(m: Dictionary, cd: float) -> void:
	m.state = "idle"
	m.locked = false
	m.warn = 0.0
	m.timer = 0.0
	m.cd = maxf(m.cd, cd)


## Brake before the lock, then keep both origin and aim fixed. Reaching
## the far seam or losing a target cannot flip a shot in its last frames.
func _focus(m: Dictionary, target: Dictionary, hold: float) -> void:
	m.warn = maxf(0.0, m.warn - DT)
	if m.locked:
		return
	m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 1500.0 * DT)
	_slide(m)
	if not target.is_empty():
		m.aim = _look(m, target)
		m.lock = target.pos
	if m.warn <= hold:
		m.locked = true
		m.vel = Vector2.ZERO


func _recover(m: Dictionary, duration: float, cooldown: float, recoil: float) -> void:
	_idle(m, cooldown)
	m.state = "recover"
	m.timer = duration
	m.vel = -Vector2(m.aim) * recoil


func _resting(m: Dictionary) -> bool:
	m.timer -= DT
	if m.vel != Vector2.ZERO:
		m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 800.0 * DT)
		_slide(m)
	return m.timer > 0.0


## Head for a point, routing around stone and breaking out of dead ends.
func _seek(m: Dictionary, goal: Vector2, speed: float) -> void:
	var to := Maps.delta(m.pos, goal)
	var want := to * 2.2
	if want.length() > speed:
		want = want.normalized() * speed
	_drive(m, want)


func _drive(m: Dictionary, want: Vector2) -> void:
	var info: Dictionary = KINDS[m.kind]
	if want.length_squared() > 1.0:
		m.check_t -= DT
		if m.check_t <= 0.0:
			# Too little progress while trying to move means a dead end.
			if Maps.delta(m.check, m.pos).length() < 14.0 and m.detour <= 0.0:
				m.detour = 0.8
				m.detour_dir = want.normalized().rotated(1.75 * m.side)
				m.side = -m.side
			m.check = m.pos
			m.check_t = 0.5
		if m.detour > 0.0:
			m.detour -= DT
			want = m.detour_dir * want.length()
		var half := _half(m)
		var dir := want.normalized()
		var reach := half.x + 26.0
		for turn: float in TURNS:
			var probe: Vector2 = dir.rotated(turn * m.side)
			if not grid.blocked(Maps.wrap_pos(m.pos + probe * reach), half):
				want = probe * want.length()
				break
	m.vel = Vector2(m.vel).move_toward(want, info.accel * DT)
	_slide(m)


## Axis-separated motion against stone. Returns true when a wall stopped it.
func _slide(m: Dictionary) -> bool:
	var v: Vector2 = m.vel
	var half := _half(m)
	if grid.blocked(m.pos, half):
		_unstick(m)
	var bumped := false
	var p: Vector2 = m.pos
	var x := Maps.wrap_pos(p + Vector2(v.x * DT, 0.0))
	if grid.blocked(x, half):
		v.x = -v.x * 0.15
		bumped = true
	else:
		p = x
	var y := Maps.wrap_pos(p + Vector2(0.0, v.y * DT))
	if grid.blocked(y, half):
		v.y = -v.y * 0.15
		bumped = true
	else:
		p = y
	m.pos = p
	m.vel = v
	return bumped


## Nearest open spot in widening rings, for a monster placed inside stone.
func _unstick(m: Dictionary) -> void:
	var half := _half(m)
	for ring in range(1, 9):
		for k in 8:
			var p := Maps.wrap_pos(m.pos + Vector2.RIGHT.rotated(k * TAU / 8.0) * ring * 25.0)
			if not grid.blocked(p, half):
				m.pos = p
				m.vel = Vector2.ZERO
				return


## Sidestep a hero arrow about to pass through the body.
func _dodge(m: Dictionary, speed: float) -> bool:
	if m.dodge_cd > 0.0:
		return false
	for a: Dictionary in state.get("arrows", []):
		if a.get("stuck", false):
			continue
		var v: Vector2 = a.vel
		var vv := v.length_squared()
		if vv < 100.0:
			continue
		var d := Maps.delta(a.pos, m.pos)
		var t := d.dot(v) / vv
		if t < 0.0 or t > 0.28:
			continue
		var miss := d - v * t
		if miss.length_squared() > (m.radius + 22.0) * (m.radius + 22.0):
			continue
		if not grid.clear_line(a.pos, m.pos):
			continue
		var perp := Vector2(-v.y, v.x).normalized()
		var s := signf(miss.dot(perp))
		var dodge: Vector2 = perp * (s if s != 0.0 else m.side)
		if grid.blocked(m.pos + dodge * 32.0, _half(m)):
			dodge = -dodge
			if grid.blocked(m.pos + dodge * 32.0, _half(m)):
				continue
		m.vel = dodge * speed
		m.dodge_cd = _hc(1.6, 1.0)
		return true
	return false


func _shoot(m: Dictionary, dir: Vector2, speed: float, radius: float, kind: String,
		life: float, turn := 0.0) -> void:
	if state.hazards.size() >= MAX_HAZARDS:
		return
	var p := Maps.wrap_pos(m.pos + dir * (m.radius + radius * 0.5))
	if not grid.clear_line(m.pos, p):
		return
	state.hazards.append({"pos": p, "vel": dir * speed, "radius": radius, "kind": kind,
			"life": life, "owner": m.id, "arm": 0.12, "turn": turn, "target": m.target, "age": 0.0})


# --- wisp -----------------------------------------------------------------

func _wisp(m: Dictionary, target: Dictionary, hit: bool) -> void:
	if target.is_empty() or m.spawn > 0.0:
		_idle(m, 0.0)
		_drive(m, Vector2(m.vel) * 0.9)
		return
	if m.state == "windup":
		_focus(m, target, _hc(0.48, 0.36))
		if hit:
			_recover(m, 0.35, 1.0, 60.0)
		elif m.warn <= 0.0:
			var aim: Vector2 = m.aim
			if hardcore:
				for k in [-1, 0, 1]:
					_shoot(m, aim.rotated(0.26 * k), 255.0, 10.0, "orb", 3.2)
			else:
				_shoot(m, aim, 230.0, 10.0, "orb", 3.2)
			_recover(m, _hc(0.57, 0.42), _hc(2.4, 1.7) + 0.1 * (m.id % 4), 95.0)
		return
	var to := Maps.delta(m.pos, target.pos)
	var dist := to.length()
	var dir := _look(m, target)
	if m.state == "recover":
		if _resting(m):
			return
		# One short, committed lateral hop. Reverse on the next beat, not
		# on every tick the player changes direction.
		m.side = -m.side
		m.state = "dart"
		m.timer = _hc(0.29, 0.24)
		var hop := dir.rotated(PI * 0.5 * m.side)
		if grid.blocked(m.pos + hop * 48.0, _half(m)):
			hop = -hop
		m.vel = (hop + dir * clampf((dist - 210.0) / 140.0, -0.8, 0.8)).normalized() * _hc(270.0, 320.0)
	if m.state == "dart":
		m.timer -= DT
		if _slide(m) or m.timer <= 0.0:
			m.vel *= 0.25
			_idle(m, 0.0)
		return
	if hardcore and _dodge(m, 330.0):
		_slide(m)
		return
	m.aim = dir
	m.lane_cd -= DT
	if m.cd <= 0.0 and dist >= 90.0 and dist < 440.0:
		if _sees(m, target):
			m.lane = Vector2(-1, -1)
			if _token():
				_begin(m, "windup", _hc(0.70, 0.52))
				return
		else:
			# Sample on a slow beat; a hidden target isn't a reason to
			# orbit at the same distance on the wrong side of a bridge.
			if m.lane_cd <= 0.0:
				m.lane = _flank(m, target, to)
				m.lane_cd = 0.35
			if m.lane.x >= 0.0:
				_drive(m, Maps.delta(m.pos, m.lane).normalized() * KINDS.wisp.speed)
				return
	# Approach on a diagonal; at close range peel away rather than flying
	# through the player. Different sides create a pincer instead of a queue.
	var flank := dir.rotated(PI * 0.5 * m.side)
	var offset := dir * (dist - 195.0) + flank * (90.0 if dist > 310.0 else 48.0)
	_drive(m, (offset * 1.8).limit_length(KINDS.wisp.speed))


## Try a short L around a ledge or column, not a full path search. Start
## on the nearer side. Both legs and the final line of fire must be open.
func _flank(m: Dictionary, target: Dictionary, to: Vector2) -> Vector2:
	var half := _half(m)
	for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
		var side := -signf(to.dot(axis))
		if side == 0.0:
			side = m.side
		for i in 7:
			for sign_side in [side, -side]:
				var lane := Maps.wrap_pos(target.pos + axis * sign_side * (100 + i * Maps.TILE))
				if grid.blocked(lane, half) or not grid.clear_line(lane, target.pos):
					continue
				var corner := Maps.wrap_pos(m.pos + axis * Maps.delta(m.pos, lane).dot(axis))
				if grid.blocked(corner, half + Vector2.ONE * 15.0):
					continue
				if grid.clear_line(m.pos, corner) and grid.clear_line(corner, lane):
					return lane if Maps.delta(m.pos, corner).length() < 22.0 else corner
	return Vector2(-1, -1)


# --- ram ------------------------------------------------------------------

func _ram(m: Dictionary, target: Dictionary) -> void:
	var info: Dictionary = KINDS.ram
	match m.state:
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = not hardcore or m.warn <= 0.33
			if not m.locked and not target.is_empty():
				m.aim = Vector2(m.aim).slerp(_look(m, target), 0.08).normalized()
			# Rear back along the line: the telegraph players read.
			m.vel = -Vector2(m.aim) * (45.0 if m.warn > 0.20 else 0.0)
			_slide(m)
			if m.warn <= 0.0:
				m.state = "charge"
				m.locked = false
				m.warn = 0.0
				m.timer = 0.5
				m.vel = Vector2(m.aim) * _hc(820.0, 940.0)
		"charge":
			m.timer -= DT
			m.vel = Vector2(m.aim) * _hc(820.0, 940.0)
			if _slide(m):
				m.state = "stun"
				m.timer = _hc(1.1, 0.7)
				m.vel = -Vector2(m.aim) * 90.0
				m.chain = 0
			elif m.timer <= 0.0:
				if hardcore and m.chain > 0 and not target.is_empty():
					m.chain -= 1
					m.aim = _look(m, target)
					m.vel = Vector2.ZERO
					_begin(m, "windup", 0.5)
				else:
					m.chain = 0
					# Don't carry the 820 px/s rush through the rest window.
					m.state = "recover"
					m.timer = 0.5
					m.vel = Vector2(m.aim) * 95.0
		"stun", "recover":
			# The heavy ram settles more slowly than the ranged monsters.
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 600.0 * DT)
			_slide(m)
			if m.timer <= 0.0:
				_idle(m, _hc(1.6, 1.1))
		_:
			if target.is_empty() or m.spawn > 0.0:
				_drive(m, Vector2(m.vel) * 0.9)
				return
			var to := Maps.delta(m.pos, target.pos)
			var dist := to.length()
			m.aim = _look(m, target)
			# Holding charge distance on opposite sides of a bridge can
			# pin both sides forever. Move round its lip before lining up.
			m.lane_cd -= DT
			if m.cd <= 0.0 and not _sees(m, target):
				if m.lane_cd <= 0.0:
					m.lane = _flank(m, target, to)
					m.lane_cd = 0.30
				if m.lane.x >= 0.0:
					_seek(m, m.lane, info.speed)
					return
			# Hold at charging distance, slightly favouring the hero's height.
			var away := -to.normalized() if dist > 1.0 else Vector2(m.side, 0.0)
			away = (away + Vector2(0.0, -0.25)).normalized()
			_seek(m, target.pos + away * 210.0, info.speed)
			if m.cd <= 0.0 and dist < 430.0 and dist > 80.0 and _sees(m, target) and _token():
				m.chain = 1 if hardcore else 0
				_begin(m, "windup", _hc(0.8, 0.6))
				m.locked = not hardcore


# --- seer -----------------------------------------------------------------

func _seer(m: Dictionary, target: Dictionary, hit: bool) -> void:
	var info: Dictionary = KINDS.seer
	match m.state:
		"windup":
			_focus(m, target, _hc(0.52, 0.42))
			if hit and not hardcore:
				_idle(m, 1.2)
				return
			if m.warn <= 0.0:
				var aim: Vector2 = m.aim
				_shoot(m, aim, _hc(560.0, 620.0), 9.0, "lance", 2.4, _hc(0.0, 1.1))
				if hardcore:
					_shoot(m, aim.rotated(0.35), 360.0, 7.0, "splinter", 2.0)
					_shoot(m, aim.rotated(-0.35), 360.0, 7.0, "splinter", 2.0)
				_recover(m, _hc(0.72, 0.52), _hc(2.6, 1.9), 70.0)
		"recover":
			if not _resting(m):
				_idle(m, 0.0)
		"blink":
			m.timer -= DT
			_drive(m, Vector2.ZERO)
			if m.timer <= 0.0:
				_blink(m, target)
				_idle(m, 0.5)
		_:
			if target.is_empty() or m.spawn > 0.0:
				_drive(m, Vector2(m.vel) * 0.9)
				return
			var from := Maps.delta(target.pos, m.pos)
			var dist := from.length()
			m.aim = _look(m, target)
			if dist < 135.0 and m.blink_cd <= 0.0:
				m.state = "blink"
				m.timer = 0.35
				m.blink_cd = _hc(4.0, 2.5)
				return
			if _dodge(m, 300.0):
				_slide(m)
				return
			var sees := _sees(m, target)
			var n := from.normalized() if dist > 1.0 else Vector2(m.side, 0.0)
			# Circle around the hero until the line of sight opens.
			var goal: Vector2 = target.pos + n.rotated(0.0 if sees else 0.55 * m.side) * 300.0
			goal.y += sin(m.age * 1.7 + m.id) * 14.0
			_seek(m, goal, info.speed)
			if m.cd <= 0.0 and sees and dist >= 140.0 and dist < 640.0 and _token():
				_begin(m, "windup", _hc(1.05, 0.85))


func _near_hero(p: Vector2, radius: float) -> bool:
	for f: Dictionary in state.get("fighters", []):
		if _alive(f) and Maps.delta(p, f.pos).length_squared() < radius * radius:
			return true
	return false


func _blink(m: Dictionary, target: Dictionary) -> void:
	if target.is_empty():
		return
	var half := _half(m)
	var away := Maps.delta(target.pos, m.pos)
	away = away.normalized() if away.length_squared() > 1.0 else Vector2(m.side, 0.0)
	var fallback := Vector2.INF
	for dist: float in [320.0, 240.0]:
		for turn: float in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8, PI]:
			var p := Maps.wrap_pos(target.pos + away.rotated(turn * m.side) * dist)
			if grid.blocked(p, half) or _near_hero(p, 145.0):
				continue
			if grid.clear_line(p, target.pos):
				m.pos = p
				m.vel = Vector2.ZERO
				return
			if fallback == Vector2.INF:
				fallback = p
	if fallback != Vector2.INF:
		m.pos = fallback
		m.vel = Vector2.ZERO


# --- queen ----------------------------------------------------------------

func _queen(m: Dictionary, target: Dictionary) -> void:
	var info: Dictionary = KINDS.queen
	var ratio := float(m.hp) / maxf(1.0, float(m.max_hp))
	var phase := 1 if ratio > 0.66 else (2 if ratio > 0.33 else 3)
	if phase > m.phase:
		m.phase = phase
		# A new colour signals a new opening, regardless of damage speed.
		m.pattern = 0
		m.pattern_name = ""
		state.hazards.clear()
		_active -= 1 if m.state in ["windup", "charge", "volley"] else 0
		m.state = "roar"
		m.locked = false
		m.timer = 0.42
		m.warn = 0.0
		m.spawn = maxf(m.spawn, 1.4)
		m.vel = Vector2.ZERO
		return
	match m.state:
		"roar":
			# Spend the transformation on the tell instead of idling, then
			# drop the shell on release. Keep the full dodge window.
			m.timer -= DT
			if m.timer <= 0.0:
				if not target.is_empty() and _token():
					_choose(m, target)
					m.spawn = m.warn
				elif m.spawn <= 0.0:
					_idle(m, 0.0)
		"windup":
			_focus(m, target, 0.5 if m.pattern_name == "dive" else 0.4)
			if m.warn <= 0.0:
				m.locked = false
				_unleash(m)
		"charge":
			m.timer -= DT
			if _slide(m) or m.timer <= 0.0:
				m.state = "stun"
				m.timer = _hc(1.2, 0.8)
				m.vel = Vector2(m.vel) * 0.1
		"volley":
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 300.0 * DT)
			_slide(m)
			m.spin_t -= DT
			if m.spin_t <= 0.0:
				m.spin_t = _hc(0.11, 0.085)
				var arms := 3 if hardcore else 2
				for k in arms:
					_shoot(m, Vector2.RIGHT.rotated(m.spin + k * TAU / arms), 185.0, 10.0, "spore", 4.0)
				m.spin += 0.31 * m.side
			if m.timer <= 0.0:
				_idle(m, _rest(m))
		"stun":
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 400.0 * DT)
			_slide(m)
			if m.timer <= 0.0:
				_idle(m, _rest(m) * 0.5)
		_:
			if target.is_empty():
				_drive(m, Vector2(m.vel) * 0.95)
				return
			m.aim = _look(m, target)
			var tp: Vector2 = target.pos
			var high := tp.y - 230.0 if tp.y > 340.0 else tp.y + 230.0
			var goal := Vector2(tp.x + sin(m.age * 0.45) * 170.0, high + sin(m.age * 1.3) * 20.0)
			# Circle the lip of a platform before committing to a shot. The
			# player can still duck behind cover once the warning has begun.
			var visible := _sees(m, target)
			if visible:
				m.lane_cd = 0.0
				m.timer = 0.0
			else:
				m.timer += DT
				m.lane_cd -= DT
				if m.lane_cd <= 0.0:
					m.lane = _flank(m, target, Maps.delta(m.pos, tp))
					m.lane_cd = .24
				if m.lane.x >= 0.0:
					goal = m.lane
			_seek(m, goal, info.speed if visible else info.speed * 1.55)
			if m.cd <= 0.0 and m.spawn <= 0.0 and (visible or m.timer >= 3.2) and _token():
				_choose(m, target)


func _rest(m: Dictionary) -> float:
	return [1.7, 1.35, 1.05][m.phase - 1] * _hc(1.0, 0.75)


func _choose(m: Dictionary, target: Dictionary) -> void:
	var plans: Array = [["fan", "ring"], ["dive", "brood", "fan", "ring"],
			["spiral", "dive", "fan", "brood"]][m.phase - 1]
	if hardcore and m.phase == 3:
		plans = ["spiral", "dive", "ring", "brood", "fan"]
	var minions := _minions()
	var pick: String = plans[0]
	for k in plans.size():
		pick = plans[(m.pattern + k) % plans.size()]
		if pick != "brood" or (minions < (4 if hardcore else 3) and state.monsters.size() < MAX_MONSTERS):
			m.pattern += k + 1
			break
	m.pattern_name = pick
	if pick == "brood":
		# Commit the exact portals at the start of the warning. Losing a
		# minion later must not cause an extra, unannounced reinforcement.
		m.vel = Vector2.ZERO
		m.portals = []
		var room := mini((4 if hardcore else 3) - minions, MAX_MONSTERS - state.monsters.size())
		for k in 8:
			var dir := Vector2.from_angle(PI * .25 + (k % 4) * PI * .5 * m.side + floori(k / 4.0) * PI * .25)
			var p := Maps.wrap_pos(m.pos + dir * 112.0)
			if not grid.blocked(p, Vector2.ONE * 12.0) and grid.clear_line(m.pos, p):
				m.portals.append(p)
			if m.portals.size() >= mini(room, 3 if hardcore else 2):
				break
		if m.portals.is_empty():
			pick = "fan"
			m.pattern_name = pick
	var warn: float = {"fan": 0.8, "ring": 1.0, "brood": 0.75, "dive": 1.05, "spiral": 0.9}[pick]
	_begin(m, "windup", warn * _hc(1.0, 0.8))
	m.aim = _look(m, target)
	m.lock = target.pos


func _minions() -> int:
	var count := 0
	for other: Dictionary in state.monsters:
		if other.get("minion", false) and other.get("hp", 0) > 0:
			count += 1
	return count


func _unleash(m: Dictionary) -> void:
	var aim: Vector2 = m.aim
	match m.pattern_name:
		"fan":
			var n := 7 if hardcore else 5
			for k in n:
				_shoot(m, aim.rotated((k - (n - 1) * 0.5) * 0.2), _hc(290.0, 330.0), 10.0, "spore", 3.5)
			_idle(m, _rest(m))
		"ring":
			var n := 16 if hardcore else 12
			var offset: float = m.pattern * 0.27
			for k in n:
				_shoot(m, Vector2.RIGHT.rotated(offset + k * TAU / n), _hc(200.0, 235.0), 11.0, "spore", 4.0)
			_idle(m, _rest(m))
		"brood":
			for p: Vector2 in m.portals:
				if state.monsters.size() >= MAX_MONSTERS or _minions() >= (4 if hardcore else 3):
					break
				spawn("wisp", p, 2 if hardcore else 1)
				state.monsters[-1].minion = true
			_idle(m, _rest(m))
		"dive":
			var to := Maps.delta(m.pos, m.lock)
			var speed := _hc(700.0, 820.0)
			m.state = "charge"
			m.warn = 0.0
			m.vel = aim * speed
			m.timer = clampf(to.length() / speed, 0.15, 1.0)
		"spiral":
			m.state = "volley"
			m.warn = 0.0
			m.timer = _hc(1.8, 2.3)
			m.spin_t = 0.0
			m.spin = aim.angle() + PI * 0.5
		_:
			_idle(m, _rest(m))


# --- crowd, shots and contact ---------------------------------------------

func _separate(monsters: Array) -> void:
	var n := monsters.size()
	for i in n:
		var a: Dictionary = monsters[i]
		for j in range(i + 1, n):
			var b: Dictionary = monsters[j]
			var d := Maps.delta(a.pos, b.pos)
			var gap: float = (a.radius + b.radius) * 0.9
			var dd := d.length_squared()
			if dd >= gap * gap:
				continue
			var push := (d / sqrt(dd) if dd > 0.01 else Vector2.RIGHT.rotated(i + j)) * minf(gap - sqrt(dd), 3.0) * 0.5
			var wa := 0.2 if a.kind == "queen" else 1.0
			var wb := 0.2 if b.kind == "queen" else 1.0
			_nudge(a, -push * wa)
			_nudge(b, push * wb)


func _nudge(m: Dictionary, by: Vector2) -> void:
	if m.state in ["charge", "windup", "recover", "stun"]:
		return
	var p := Maps.wrap_pos(m.pos + by)
	if not grid.blocked(p, _half(m)):
		m.pos = p


func _hazards(fighters: Array) -> void:
	var list: Array = state.hazards
	for i in range(list.size() - 1, -1, -1):
		var h: Dictionary = list[i]
		h.life = float(h.get("life", 3.0)) - DT
		h.age = float(h.get("age", 0.0)) + DT
		if h.life <= 0.0:
			list.remove_at(i)
			continue
		var turn: float = h.get("turn", 0.0)
		if turn > 0.0 and h.age < 0.7:
			_home(h, fighters, turn)
		if h.get("arm", 0.0) > 0.0:
			h.arm = maxf(0.0, h.arm - DT)
		var prev: Vector2 = h.pos
		h.pos = Maps.wrap_pos(prev + Vector2(h.vel) * DT)
		# Endpoint-only samples can leak diagonally through a tile corner.
		if not grid.clear_line(prev, h.pos) or _strike(h, fighters):
			list.remove_at(i)


func _home(h: Dictionary, fighters: Array, turn: float) -> void:
	for f: Dictionary in fighters:
		if f.get("id", -1) == h.get("target", -2) and _alive(f):
			var v: Vector2 = h.vel
			var to := Maps.delta(h.pos, f.pos)
			# Once dodged or near the hero, finish on the visible tangent.
			if to.dot(v) <= 0.0 or to.length_squared() < 150.0 * 150.0:
				h.turn = 0.0
				return
			var diff := wrapf(to.angle() - v.angle(), -PI, PI)
			h.vel = v.rotated(clampf(diff, -turn * DT, turn * DT))
			return


## Dispel or hit. Returns true when the shot is spent.
func _strike(h: Dictionary, fighters: Array) -> bool:
	# Defer the hit until every ally has had a chance to deflect this shot.
	var victim := -1
	for f: Dictionary in fighters:
		if not _alive(f):
			continue
		var d := Maps.delta(f.pos, h.pos)
		if d.length_squared() > MELEE_REACH * MELEE_REACH:
			continue
		var half: Vector2 = f.get("half", HERO_HALF)
		var action: String = f.get("action", "")
		if action == "dash" and _overlap(d, half, h.radius + DASH_REACH) and grid.clear_line(f.pos, h.pos):
			var v: Vector2 = f.get("vel", Vector2.ZERO)
			_clash(f, h.pos, v.normalized() if v.length_squared() > 1.0 else -Vector2(h.vel).normalized())
			return true
		if action == "melee":
			var aim: Vector2 = f.get("aim", Vector2.RIGHT)
			if d.dot(aim) > -8.0 and grid.clear_line(f.pos, h.pos):
				_clash(f, h.pos, aim)
				return true
		if victim >= 0 or h.get("arm", 0.0) > 0.0:
			continue
		if _overlap(d, half - Vector2.ONE * GRACE, h.radius) and grid.clear_line(f.pos, h.pos):
			if float(f.get("invuln", 0.0)) > 0.0:
				_danger[f.id] = true
			else:
				victim = f.id
	if victim < 0:
		return false
	_danger[victim] = true
	return true


func _overlap(d: Vector2, half: Vector2, radius: float) -> bool:
	var c := Vector2(clampf(d.x, -half.x, half.x), clampf(d.y, -half.y, half.y))
	return (d - c).length_squared() < radius * radius


func _clash(f: Dictionary, pos: Vector2, dir: Vector2) -> void:
	events.append({"type": "clash", "pos": pos, "actor": f.id, "kind": "melee", "target": -1, "dir": dir})


## Only an announced charge can kill by contact. A dash during the ram's
## windup staggers it. A stunned queen is safe to approach and punish.
func _contacts(monsters: Array, fighters: Array) -> void:
	for m: Dictionary in monsters:
		if m.spawn > 0.0:
			continue
		var deadly: bool = m.state == "charge" and m.kind in ["ram", "queen"]
		var parry: bool = m.kind == "ram" and m.state == "windup"
		if not deadly and not parry:
			continue
		for f: Dictionary in fighters:
			if not _alive(f):
				continue
			var half: Vector2 = f.get("half", HERO_HALF)
			var d := Maps.delta(f.pos, m.pos)
			var reach: float = m.radius * (0.8 if m.kind == "queen" else 0.9)
			if parry:
				if f.get("action", "") == "dash" and _overlap(d, half, reach + DASH_REACH) and _sees(m, f):
					m.state = "stun"
					m.locked = false
					m.timer = _hc(1.0, 0.65)
					m.warn = 0.0
					m.chain = 0
					m.vel = d.normalized() * 160.0 if d.length_squared() > 1.0 else Vector2.ZERO
					_clash(f, m.pos, -d.normalized() if d.length_squared() > 1.0 else Vector2(m.aim))
					break
				continue
			if _overlap(d, half - Vector2.ONE * GRACE, reach) and _sees(m, f):
				_danger[f.id] = true
