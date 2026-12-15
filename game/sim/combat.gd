extends RefCounted

const R = preload("res://sim/rules.gd")
const Maps = preload("res://sim/maps.gd")

var state: Dictionary
var events: Array
var motion: Array
var grid: Maps
var next_arrow := 1
var hits := {}


func _init(world: Dictionary, log: Array, runtime: Array, map_data: Maps) -> void:
	state = world
	events = log
	motion = runtime
	grid = map_data


func step() -> void:
	# Each fighter gets to finish this tick's input. A simultaneous hit trades
	# instead of being decided by player slot or projectile insertion order.
	hits.clear()
	_pickups()
	for f: Dictionary in state.fighters:
		if f.alive and motion[f.id].fire:
			_fire(f)
	_close_combat()
	_echoes()
	_projectiles()
	for id: int in hits:
		_kill(state.fighters[id], hits[id].actor, hits[id].cause)


## The curtain ignores dodges and spawn protection and credits no one. Arrows
## it reaches, dropped ones included, are gone; a chest goes once fully covered.
func curtain(reach: float) -> void:
	if reach <= 0.0:
		return
	for f: Dictionary in state.fighters:
		if f.alive and R.in_curtain(f.pos.x, f.half.x, reach):
			_kill(f, -1, "curtain")
	for i in range(state.arrows.size() - 1, -1, -1):
		if R.in_curtain(state.arrows[i].pos.x, 0.0, reach):
			state.arrows.remove_at(i)
	for i in range(state.chests.size() - 1, -1, -1):
		if R.in_curtain(state.chests[i].pos.x, -R.CHEST_HALF, reach):
			state.chests.remove_at(i)


func _hit(f: Dictionary, actor: int, cause: String) -> void:
	if f.alive and f.invuln < 0.000001 and not hits.has(f.id):
		hits[f.id] = {"actor": actor, "cause": cause}


func _kill(f: Dictionary, actor: int, cause: String) -> void:
	f.alive = false
	f.charging = false
	f.action = "death"
	f.anim = 0.0
	f.vel = Vector2.ZERO
	if state.mode == "headhunter":
		f.respawn = R.RESPAWN * R.DT
		motion[f.id].respawn = R.RESPAWN
	if actor != f.id and actor >= 0:
		var attacker: Dictionary = state.fighters[actor]
		attacker.kills += 1
		if cause == "stomp":
			attacker.stomps += 1
		if state.mode == "headhunter":
			attacker.score += 1
	events.append({"type": "kill", "pos": f.pos, "actor": actor, "target": f.id, "cause": cause})
	var n: int = f.ammo.size()
	for i in n:
		var a := _arrow(f.id, f.ammo[i], f.pos, Vector2.ZERO)
		_drop(a, (i - (n - 1) * 0.5) * 74.0)
	f.ammo.clear()


func _close_combat() -> void:
	for f: Dictionary in state.fighters:
		if not f.alive:
			continue
		var m: Dictionary = motion[f.id]
		var stats: Dictionary = R.HEROES[f.hero]
		if m.ult == 0 and f.hero == "mizu":
			state.echoes.append({"pos": f.pos, "owner": f.id, "aim": f.aim,
					"delay": R.ECHO_DELAY * R.DT, "age": 0.0})
		elif m.ult == stats.impact and f.hero != "mizu":
			_release(f, stats)

		var blade := _blade_reach(f, m, stats)
		for other: Dictionary in state.fighters:
			if not other.alive or f.id == other.id:
				continue
			var d := Maps.delta(f.pos, other.pos)
			if blade > 0.0 and _in_arc(f, other.pos, blade + 12.0, 0.35):
				_hit(other, f.id, "mizu" if m.ult >= 0 else "melee")
				continue
			if f.vel.y <= 65.0 or absf(d.x) > f.half.x + other.half.x - 2.0 or other.invuln > 0:
				continue
			var contact: float = f.half.y + other.half.y
			var before := Maps.delta(m.previous, motion[other.id].previous)
			if before.y >= contact - 5.0 and d.y <= contact + 1.0 and d.y > contact * 0.5 and d.y < before.y:
				_hit(other, f.id, "stomp")
				f.vel.y = -550.0
				m.jump_cut = false
				m.air_dash = true


func _blade_reach(f: Dictionary, m: Dictionary, stats: Dictionary) -> float:
	if m.melee > 0:
		return stats.reach
	if f.hero == "mizu" and m.ult >= stats.impact and m.ult < stats.impact + R.LUNGE:
		return stats.radius
	return 0.0


func _in_arc(f: Dictionary, p: Vector2, reach: float, threshold: float) -> bool:
	var d := Maps.delta(f.pos, p)
	if d.length_squared() > reach * reach:
		return false
	if d.length_squared() > 100.0 and d.normalized().dot(f.aim) < threshold:
		return false
	return grid.clear_line(f.pos, p)


func _release(f: Dictionary, stats: Dictionary) -> void:
	if f.hero == "tsuki":
		_lunar_thread(f, stats)
		return
	if f.hero == "akane":
		_blast(f.ult_point, f.id, "akane", stats.radius)
		return
	if f.hero == "storm":
		_blast(f.pos, f.id, "storm", stats.radius)
		for a: Dictionary in state.arrows:
			if not a.stuck and a.owner != f.id and Maps.delta(f.pos, a.pos).length() <= stats.radius and grid.clear_line(f.pos, a.pos):
				_sever(a, f)
		return
	# Kaze sends incoming arrows back down the chosen lane. No tracking.
	events.append({"type": "explosion", "pos": f.pos, "actor": f.id, "dir": f.aim,
			"kind": "kaze", "radius": stats.radius})
	for other: Dictionary in state.fighters:
		if other.id != f.id and other.alive and _in_arc(f, other.pos, stats.radius, 0.84):
			_hit(other, f.id, "kaze")
	for a: Dictionary in state.arrows:
		if not a.stuck and a.owner != f.id and _in_arc(f, a.pos, stats.radius, 0.84):
			events.append({"type": "clash", "pos": a.pos, "actor": f.id, "target": a.owner,
					"kind": "kaze", "dir": f.aim})
			a.owner = f.id
			a.vel = f.aim * R.SPEED
			a.angle = f.aim.angle()
			a.hits = 0
			a.age = 0.0


# The thread follows the angle committed at wind-up. Project into one
# unwrapped segment so the effect, hits and retrieval agree across a seam.
func _lunar_thread(f: Dictionary, stats: Dictionary) -> void:
	var length := Maps.delta(f.pos, f.ult_point).length()
	events.append({"type":"thread", "actor":f.id, "kind":"tsuki", "pos":f.pos,
			"point":f.ult_point, "radius":stats.radius})
	for other: Dictionary in state.fighters:
		if other.id != f.id and other.alive and _on_thread(f, other.pos, length, stats.radius):
			_hit(other, f.id, "tsuki")
	for i in range(state.arrows.size() - 1, -1, -1):
		var a: Dictionary = state.arrows[i]
		if a.stuck and _on_thread(f, a.pos, length, stats.radius) and _give(f, a.kind):
			state.arrows.remove_at(i)
			events.append({"type":"pickup", "actor":f.id, "kind":a.kind, "pos":a.pos})


func _on_thread(f: Dictionary, point: Vector2, length: float, radius: float) -> bool:
	var d := Maps.delta(f.pos, point)
	var along := d.dot(f.aim)
	return along >= 0 and along <= length and absf(d.cross(f.aim)) <= radius and grid.clear_line(f.pos, point)


func _blast(center: Vector2, actor: int, kind: String, radius: float) -> void:
	events.append({"type": "explosion", "pos": center, "actor": actor, "kind": kind, "radius": radius})
	for f: Dictionary in state.fighters:
		if not f.alive or (actor == f.id and kind != "bomb"):
			continue
		if Maps.delta(center, f.pos).length_squared() <= radius * radius and grid.clear_line(center, f.pos):
			_hit(f, actor, kind)


func _echoes() -> void:
	for i in range(state.echoes.size() - 1, -1, -1):
		var e: Dictionary = state.echoes[i]
		var age := roundi(e.age * R.HZ)
		e.age = (age + 1) * R.DT
		e.delay = maxi(R.ECHO_DELAY - age, 0) * R.DT
		if age < R.ECHO_DELAY:
			continue
		if age == R.ECHO_DELAY:
			events.append({"type": "echo", "pos": e.pos, "actor": e.owner,
					"kind": "mizu", "dir": e.aim})
		var target := Maps.wrap_pos(e.pos + e.aim * (220.0 / R.ECHO_TRAVEL))
		if not grid.clear_line(e.pos, target):
			state.echoes.remove_at(i)
			continue
		e.pos = target
		for f: Dictionary in state.fighters:
			if f.alive and f.id != e.owner and _in_arc(e, f.pos, 62.0, 0.15):
				_hit(f, e.owner, "echo")
		if age + 1 >= R.ECHO_DELAY + R.ECHO_TRAVEL:
			state.echoes.remove_at(i)


func _arrow(owner: int, kind: String, p: Vector2, vel: Vector2) -> Dictionary:
	var arrow := {"id": next_arrow, "owner": owner, "kind": kind,
			"pos": Maps.wrap_pos(p), "vel": vel, "angle": vel.angle(),
			"stuck": false, "age": 0.0, "hits": 0, "last_open": Maps.wrap_pos(p)}
	next_arrow += 1
	state.arrows.append(arrow)
	return arrow


func _fire(f: Dictionary) -> void:
	var kind: String = f.ammo.pop_front()
	# The arrow starts inside the shooter's body so firing flush against
	# a wall cannot place the tip on the opposite side of a tile.
	# From the bow, unless a ceiling sits right above the body: then the body
	# centre keeps the arrow on the shooter's side of the tile.
	var origin := R.bow_point(f)
	if not grid.clear_line(f.pos, origin):
		origin = f.pos
	var a := _arrow(f.id, kind, origin + f.aim * 12.0, R.arrow_velocity(f))
	events.append({"type": "shoot", "pos": a.pos, "actor": f.id, "kind": kind,
			"dir": a.vel.normalized()})


func _drop(a: Dictionary, horizontal: float) -> void:
	# A severed arrow is safe and recoverable even while falling.
	a.stuck = true
	a.age = 0.0
	a.vel = Vector2(horizontal, -112.0)


func _fall(a: Dictionary) -> void:
	if a.vel == Vector2.ZERO:
		return
	a.vel.y = minf(a.vel.y + 1380.0 * R.DT, 820.0)
	var p: Vector2 = a.pos
	var x := Maps.wrap_pos(p + Vector2(a.vel.x * R.DT, 0))
	if not grid.solid(x):
		p = x
	else:
		a.vel.x = -a.vel.x * 0.3
	var y := Maps.wrap_pos(p + Vector2(0, a.vel.y * R.DT))
	if grid.solid(y):
		if a.vel.y > 0.0:
			a.vel = Vector2.ZERO
		else:
			a.vel.y = 0.0
	else:
		p = y
	a.pos = p
	if a.vel == Vector2.ZERO:
		# Settled: lie flat on the floor, head on the side it pointed to.
		a.angle = 0.0 if cos(a.angle) >= 0.0 else PI
	else:
		# Falling: the head leads the drop, like a real arrow tumbling down.
		a.angle = lerp_angle(a.angle, a.vel.angle(), 0.12)


func _sever(a: Dictionary, f: Dictionary) -> void:
	events.append({"type": "clash", "pos": a.pos, "actor": f.id, "target": a.owner,
			"kind": "melee", "dir": f.aim})
	_drop(a, f.aim.x * 115.0)


func _projectiles() -> void:
	var flying: Array[Dictionary] = []
	var steps := 1
	var reach := R.curtain(state.mode, state.phase, state.remaining)
	for i in range(state.arrows.size() - 1, -1, -1):
		var a: Dictionary = state.arrows[i]
		a.age += R.DT
		if a.stuck:
			_fall(a)
			if a.age > 6.0 and state.mode == "headhunter":
				state.arrows.remove_at(i)
			continue
		a.vel.y += R.arrow_gravity(a.kind, a.age) * R.DT
		_seek(a, reach)
		a.angle = a.vel.angle()
		steps = maxi(steps, ceili(a.vel.length() * R.DT / 6.0))
		flying.append(a)

	# Integrate all arrows together. At most six pixels per substep keeps
	# opposing shots from crossing between checks, even through the seam.
	var dt := R.DT / steps
	for _sample in steps:
		for a: Dictionary in flying:
			if a.stuck:
				continue
			var p := Maps.wrap_pos(a.pos + a.vel * dt)
			if grid.solid(p) and a.kind != "bolt":
				_impact(a)
			else:
				a.pos = p
				if not grid.solid(p):
					a.last_open = p
		for i in flying.size():
			var a: Dictionary = flying[i]
			if a.stuck or a.kind != "normal":
				continue
			for j in range(i + 1, flying.size()):
				var b: Dictionary = flying[j]
				if b.stuck or b.kind != "normal" or a.owner == b.owner or a.vel.dot(b.vel) >= 0.0:
					continue
				if Maps.delta(a.pos, b.pos).length_squared() <= 144.0:
					events.append({"type": "clash", "pos": a.pos, "actor": a.owner,
							"target": b.owner, "kind": "normal", "dir": a.vel.normalized()})
					_drop(a, -signf(a.vel.x) * 105.0)
					_drop(b, -signf(b.vel.x) * 105.0)
					break
		for a: Dictionary in flying:
			if not a.stuck:
				_contact(a)
	for a: Dictionary in flying:
		if a.get("spent", false):
			state.arrows.erase(a)
		elif not a.stuck and a.age >= (1.15 if a.kind == "bolt" else 3.0):
			a.pos = a.last_open
			if a.kind == "bomb":
				_blast(a.pos, a.owner, a.kind, R.BOMB_RADIUS)
				state.arrows.erase(a)
			else:
				_drop(a, 0.0)


## Turns a flying arrow toward the nearest living rival within SEEK_RANGE and
## SEEK_CONE of its heading, in clear line, by at most SEEK_TURN per second.
## Stuck and dropped arrows never get here. An arrow whose owner died flies on
## straight, and while the curtain closes no arrow bends across its seam.
func _seek(a: Dictionary, reach: float) -> void:
	if a.owner < 0 or a.owner >= state.fighters.size() or not state.fighters[a.owner].alive:
		return
	var speed: float = a.vel.length()
	if speed < 1.0:
		return
	var heading: Vector2 = a.vel / speed
	var best := Vector2.ZERO
	var nearest := R.SEEK_RANGE * R.SEEK_RANGE
	for f: Dictionary in state.fighters:
		if not f.alive or f.id == a.owner:
			continue
		var d := Maps.delta(a.pos, f.pos)
		if reach > 0.0 and absf(d.x - (f.pos.x - a.pos.x)) > 0.5:
			continue
		var distance := d.length_squared()
		if distance >= nearest or distance < 1.0 or absf(heading.angle_to(d)) > R.SEEK_CONE:
			continue
		if not grid.clear_line(a.pos, f.pos):
			continue
		best = d
		nearest = distance
	if best != Vector2.ZERO:
		var limit := R.SEEK_TURN * R.DT
		a.vel = a.vel.rotated(clampf(heading.angle_to(best), -limit, limit))


func _impact(a: Dictionary) -> void:
	a.age = 0.0
	a.stuck = true
	a.vel = Vector2.ZERO
	events.append({"type": "impact", "pos": a.pos, "actor": a.owner, "kind": a.kind,
			"dir": Vector2.from_angle(a.angle)})
	if a.kind == "bomb":
		_blast(a.pos, a.owner, a.kind, R.BOMB_RADIUS)
		a.spent = true


func _contact(a: Dictionary) -> void:
	for f: Dictionary in state.fighters:
		if not f.alive or (f.id == a.owner and a.age < 0.17) or (a.hits & (1 << f.id)) != 0:
			continue
		var d := Maps.delta(f.pos, a.pos)
		var m: Dictionary = motion[f.id]
		var blade := _blade_reach(f, m, R.HEROES[f.hero])
		if blade > 0.0 and _in_arc(f, a.pos, blade, 0.35):
			_sever(a, f)
			return
		if absf(d.x) > f.half.x + 3 or absf(d.y) > f.half.y + 2:
			continue
		if m.dash > m.get("dash_long", 0):
			f.catches += 1
			events.append({"type": "catch", "pos": a.pos, "actor": f.id, "kind": a.kind,
					"target": a.owner})
			if _give(f, a.kind):
				a.stuck = true
				a.spent = true
			else:
				_drop(a, 0.0)
			return
		if a.kind == "bolt":
			_hit(f, a.owner, "bolt")
			a.hits |= 1 << f.id
			continue
		if a.kind == "bomb":
			_blast(a.pos, a.owner, a.kind, R.BOMB_RADIUS)
			a.stuck = true
			a.spent = true
		else:
			_hit(f, a.owner, "arrow")
			_drop(a, 0.0)
		return


## Picked-up arrows go to the back of the quiver. A special arrow from a
## chest goes to the front, so the very next shot fires it.
func _give(f: Dictionary, kind: String, next := false) -> bool:
	if f.ammo.size() < R.MAX_AMMO:
		if next:
			f.ammo.push_front(kind)
		else:
			f.ammo.append(kind)
		return true
	if kind != "normal":
		var index: int = f.ammo.rfind("normal")
		if index >= 0:
			f.ammo.remove_at(index)
			f.ammo.push_front(kind)
			return true
	return false


func _pickups() -> void:
	for i in range(state.arrows.size() - 1, -1, -1):
		var a: Dictionary = state.arrows[i]
		if not a.stuck or a.age < 0.075:
			continue
		for f: Dictionary in state.fighters:
			if not f.alive:
				continue
			var d := Maps.delta(f.pos, a.pos)
			if absf(d.x) <= 43.0 and absf(d.y) <= 53.0 and grid.clear_line(f.pos, a.pos) and _give(f, a.kind):
				state.arrows.remove_at(i)
				events.append({"type": "pickup", "pos": a.pos, "actor": f.id, "kind": a.kind})
				break
	for i in range(state.chests.size() - 1, -1, -1):
		var c: Dictionary = state.chests[i]
		for f: Dictionary in state.fighters:
			if not f.alive:
				continue
			var d := Maps.delta(f.pos, c.pos)
			if absf(d.x) <= R.CHEST_REACH.x and absf(d.y) <= R.CHEST_REACH.y and grid.clear_line(f.pos, c.pos) and _give(f, c.kind, c.kind != "normal"):
				if c.kind == "normal":
					_give(f, c.kind)
				state.chests.remove_at(i)
				events.append({"type": "chest_open", "pos": c.pos, "actor": f.id, "kind": c.kind})
				break
