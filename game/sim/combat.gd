extends RefCounted

const R = preload("res://sim/rules.gd")
const Maps = preload("res://sim/maps.gd")
const CHEST_SIZE := Vector2(R.CHEST_HALF, 22.0)
const LOOT_DELAY := 24  # 0.20 s to see the item before it can be collected.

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
	_twitches()
	_pickups()
	for f: Dictionary in state.fighters:
		if f.alive and motion[f.id].fire:
			_fire(f)
	_close_combat()
	_genjutsu()
	_echoes()
	_projectiles()
	if grid.level in Maps.ECLIPSE:
		_melee_boxes()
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


## Monster contacts are resolved by the campaign after the combat tick, not
## queued for the next step (which would discard them along with old hits).
## Like arrow catches, only the base dash (and its end stall) dodges a monster;
## extra distance granted by a multi-trigger chord is plain movement.
func hazard(f: Dictionary) -> void:
	if f.alive and not _dodging(f) and not _protected(f):
		_kill(f, -1, "monster")


## A dodge is the archer's guard: arrows are caught (see _contact) and other
## blows glance off, but a stomp still lands, as in the classic arena.
## Extra ticks added by a multi-trigger chord carry momentum without extending
## invulnerability past the base dodge (the end stall still catches).
func _dodging(f: Dictionary) -> bool:
	var m: Dictionary = motion[f.id]
	return m.dash > m.get("dash_long", 0) or m.get("dash_stall", false)


## Twitch catch. An arrow that struck outside a dodge stays where it met the
## archer for TWITCH ticks: a dodge started in time catches it (and locks the
## archer like any catch), otherwise the hit lands and the arrow drops.
func _twitches() -> void:
	for f: Dictionary in state.fighters:
		var m: Dictionary = motion[f.id]
		if m.get("twitch", 0) <= 0:
			continue
		var caught: bool = f.alive and _dodging(f)
		if not caught:
			m.twitch -= 1
			if f.alive and m.twitch > 0:
				continue
		var struck := false
		for h: Dictionary in m.twitch_hits:
			var arrow := _held_arrow(h.id)
			if arrow.is_empty():
				continue  # The curtain took it meanwhile.
			arrow.erase("held")
			if caught:
				_catch(f, arrow.kind, arrow.owner, arrow.pos, arrow)
				continue
			if f.alive and not struck:
				struck = true
				_hit(f, h.actor, h.cause)
			_drop(arrow, 0.0)
		m.twitch = 0
		m.twitch_hits = []


func _held_arrow(id: int) -> Dictionary:
	for a: Dictionary in state.arrows:
		if a.id == id:
			return a
	return {}


func _protected(f: Dictionary) -> bool:
	if f.invuln >= 0.000001:
		return true
	if not f.get("shield", false):
		return false
	f.shield = false
	# Let the hero get out of the contact that broke the shield.
	f.invuln = 0.5
	events.append({"type": "shield_break", "actor": f.id, "pos": f.pos, "kind": "shield"})
	return true


func _targets() -> Array:
	return state.monsters if state.mode == "campaign" else state.fighters


func _targetable(target: Dictionary, actor: int) -> bool:
	if state.mode == "campaign":
		return target.hp > 0 and target.spawn <= 0.0
	return target.alive and target.id != actor


## Long-lived attacks keep their own list, not a global damage cooldown. Two
## heroes can hit the same monster simultaneously, even if its flash is active.
func _hit(target: Dictionary, actor: int, cause: String, attack: Dictionary = {}) -> void:
	if state.mode != "campaign":
		if target.alive and not hits.has(target.id) and not (cause != "stomp" and _dodging(target)) \
				and not _protected(target):
			hits[target.id] = {"actor": actor, "cause": cause}
		return
	if not attack.is_empty():
		var struck: Array = attack.get_or_add("struck", [])
		if target.id in struck:
			return
		struck.append(target.id)
	target.hp -= 1
	target.flash = 0.14
	if target.hp == 0:
		var f: Dictionary = state.fighters[actor]
		f.kills += 1
		f.score += 1
		if cause == "stomp":
			f.stomps += 1
	events.append({"type": "mob_down" if target.hp == 0 else "mob_hit", "actor": actor,
			"pos": target.pos, "kind": target.kind, "cause": cause})


func _kill(f: Dictionary, actor: int, cause: String) -> void:
	f.alive = false
	f.charging = false
	f.wall = 0
	f.action = "death"
	f.anim = 0.0
	f.vel = Vector2.ZERO
	# Parked armed shadow dissipates immediately when Mizu falls (never holds round).
	var om: Dictionary = motion[f.id]
	om.echo_armed = 0
	om.echo_recast = false
	om.berserk = 0
	om.berserk_lock = 0
	om.berserk_armor = 0
	om.genjutsu = 0
	om.genjutsu_by = -1
	om.sol_wings = 0
	om.sol_flap_cd = 0
	om.sol_flap_anim = 0
	om.sol_glide = false
	om.sol_dive = false
	om.sol_glide_time = 0.0
	f.erase("genjutsu")
	if f.hero == "knight":
		f.berserk = 0.0
		f.berserk_lock = 0.0
		f.berserk_armor = 0
	elif f.hero == "sol":
		f.sol_wings = 0.0
		f.sol_flap = 0.0
		f.sol_glide = false
		f.sol_dive = false
		f.sol_glide_time = 0.0
	for ei in range(state.echoes.size() - 1, -1, -1):
		var e: Dictionary = state.echoes[ei]
		if e.owner == f.id and e.delay > 0.0:
			state.echoes.remove_at(ei)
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
		elif f.hero == "itachi_astra" and m.ult >= 0:
			_revoada(f, m, stats)
		elif m.ult == stats.impact and f.hero == "storm":
			_release(f, stats)
		elif m.ult == stats.impact and f.hero == "itachi_neon":
			_tsukuyomi(f, stats)
		elif m.ult == stats.impact and f.hero == "itachi_opus":
			_tsukuyomi_opus(f, stats)

		var blade := _blade_reach(f, m, stats)
		var campaign: bool = state.mode == "campaign"
		if campaign and blade == 0.0:
			m.erase("struck")
		if blade == 0.0 and f.vel.y <= 65.0:
			continue
		for other: Dictionary in _targets():
			if not _targetable(other, f.id):
				continue
			var margin: float = other.radius if campaign else 12.0
			var arc := 0.25 if f.hero == "mizu" and m.ult >= 0 else 0.35
			if blade > 0.0 and _in_arc(f, other.pos, blade + margin, arc):
				_hit(other, f.id, "mizu" if m.ult >= 0 else "melee", m)
				continue
			if f.vel.y <= 65.0 or (not campaign and other.invuln > 0):
				continue
			var half: Vector2 = Vector2.ONE * other.radius if campaign else other.half
			var d := Maps.delta(f.pos, other.pos)
			var contact: float = f.half.y + half.y
			if absf(d.x) > f.half.x + half.x - 2.0 or d.y > contact + 1.0 or d.y <= contact * 0.5:
				continue
			var before := Maps.delta(m.previous, other.pos if campaign else motion[other.id].previous)
			if before.y >= contact - 5.0 and d.y < before.y and grid.clear_line(f.pos, other.pos):
				_hit(other, f.id, "stomp")
				# A short hop off the head, about the height it used to be.
				f.vel.y = -R.HEROES[f.hero].jump * 0.65
				m.jump_cut = false
				# Stomping mid-dodge: the hop takes over and the dodge goes on.
				if m.dash > 0:
					m.dash_kick = true
					m.catch_lock = false
					m.dash_stall = false


## Check just outside the near face so the box doesn't block its own line of sight.
## Collect all hits before opening holes; two simultaneous swings see the same cover.
func _melee_boxes() -> void:
	var struck := {}
	var half := Vector2.ONE * (Maps.TILE * 0.5 + 0.01)
	for f: Dictionary in state.fighters:
		if not f.alive or motion[f.id].melee <= 0:
			continue
		for cell: Vector2i in grid.fragile:
			var center := (Vector2(cell) + Vector2(0.5, 0.5)) * Maps.TILE
			if grid.kind(center) != Maps.BREAKABLE:
				continue
			var face := center - Maps.delta(f.pos, center).clamp(-half, half)
			if _in_arc(f, Maps.wrap_pos(face), R.HEROES[f.hero].reach, 0.35):
				struck[center] = f.id
	for center: Vector2 in struck:
		_break_tiles(center, 1.0, struck[center])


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


## Three successive flocks on a fixed line. Cover stops the whole wave,
## rather than stacking multiple attacks on the same wall.
func _revoada(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	if m.ult == 0:
		f.roost = f.pos
		m.flock_dir = f.aim
		m.flock_blocked = false
	elif m.ult % stats.impact == 0 and not m.flock_blocked:
		var travel: Vector2 = m.flock_dir * stats.range * (float(m.ult) / (3.0 * stats.impact))
		var center := grid.trace(f.roost, travel)
		m.flock_blocked = Maps.delta(f.roost, center).length() + .01 < travel.length()
		_blast(center, f.id, "itachi_astra", stats.radius)


func _release(f: Dictionary, stats: Dictionary) -> void:
	# Storm discharge: a blast around the body that also severs the
	# arrows already in flight inside its radius (not in the campaign).
	_blast(f.pos, f.id, "storm", stats.radius)
	if state.mode == "campaign":
		return
	for a: Dictionary in state.arrows:
		if not a.stuck and a.owner != f.id and Maps.delta(f.pos, a.pos).length() <= stats.radius and grid.clear_line(f.pos, a.pos):
			_sever(a, f)


func _tsukuyomi(f: Dictionary, stats: Dictionary) -> void:
	# Itachi · Neon — Tsukuyomi · Corvos:
	# Projects a blood-crimson Tsukuyomi moon & crow swarm at f.ult_point (plus a
	# 105 u close-range genjutsu burst around Itachi), eliminating rivals in sight,
	# shredding enemy projectiles into black feathers, and restoring +1 kunai (up to 3).
	var focus: Vector2 = f.get("ult_point", f.pos)
	var self_radius := 105.0
	var swarm_radius: float = stats.radius
	events.append({
		"type": "explosion", "pos": focus, "origin": f.pos, "dir": f.aim,
		"actor": f.id, "kind": "itachi_neon", "radius": swarm_radius,
	})
	for target: Dictionary in _targets():
		if not _targetable(target, f.id):
			continue
		var in_swarm := Maps.delta(focus, target.pos).length_squared() <= swarm_radius * swarm_radius and grid.clear_line(focus, target.pos)
		var in_self := Maps.delta(f.pos, target.pos).length_squared() <= self_radius * self_radius and grid.clear_line(f.pos, target.pos)
		if in_swarm or in_self:
			_hit(target, f.id, "itachi_neon")
	if f.ammo.size() < 3:
		_give(f, "normal")
	if state.mode == "campaign":
		return
	for a: Dictionary in state.arrows:
		if a.stuck or a.owner == f.id:
			continue
		var near_swarm := Maps.delta(focus, a.pos).length() <= swarm_radius and grid.clear_line(focus, a.pos)
		var near_self := Maps.delta(f.pos, a.pos).length() <= self_radius and grid.clear_line(f.pos, a.pos)
		if near_swarm or near_self:
			_sever(a, f)


## Itachi · Opus 5.5 · Tsukuyomi Carmesim (Modo Dev). The crimson gaze sweeps a cone
## along the aim: every rival inside it, in clear sight, not dodging and without a
## spawn shield, is caught in the genjutsu and frozen for R.GENJUTSU ticks. Arrows in
## flight inside the cone fall still. In the campaign the gaze strikes monsters
## at once (they have no input to freeze).
func _tsukuyomi_opus(f: Dictionary, stats: Dictionary) -> void:
	var caught: Array = []
	for target: Dictionary in _targets():
		if not _targetable(target, f.id) or not _in_gaze(f, target.pos, stats.range):
			continue
		if state.mode == "campaign":
			_hit(target, f.id, "itachi_opus", {})
			caught.append(target.id)
			continue
		var tm: Dictionary = motion[target.id]
		if _dodging(target) or target.invuln > 0.000001 or tm.get("genjutsu", 0) > 0:
			continue
		tm.genjutsu = R.GENJUTSU
		tm.genjutsu_by = f.id
		target.genjutsu = R.GENJUTSU * R.DT
		target.vel = Vector2.ZERO
		target.charging = false
		caught.append(target.id)
	if state.mode != "campaign":
		for a: Dictionary in state.arrows:
			if not a.stuck and a.owner != f.id and _in_gaze(f, a.pos, stats.range):
				_drop(a, 0.0)
	events.append({"type": "tsukuyomi", "actor": f.id, "pos": f.pos, "dir": f.aim,
			"kind": "itachi_opus", "radius": stats.range, "targets": caught})


func _in_gaze(f: Dictionary, p: Vector2, reach: float) -> bool:
	var d := Maps.delta(f.pos, p)
	if d.length_squared() > reach * reach:
		return false
	if d.length_squared() > 400.0 and d.normalized().dot(f.aim) < R.TSUKUYOMI_CONE:
		return false
	return grid.clear_line(f.pos, p)


## Counts every genjutsu down. When it ends the crows strike the caught rival;
## if the caster fell first, the illusion simply breaks and the rival is free.
func _genjutsu() -> void:
	for target: Dictionary in state.fighters:
		var tm: Dictionary = motion[target.id]
		if tm.get("genjutsu", 0) <= 0:
			continue
		var by: int = tm.get("genjutsu_by", -1)
		var caster_alive: bool = by >= 0 and by < state.fighters.size() and state.fighters[by].alive
		tm.genjutsu -= 1
		target.genjutsu = tm.genjutsu * R.DT
		if not target.alive:
			tm.genjutsu = 0
		elif not caster_alive:
			tm.genjutsu = 0
			events.append({"type": "genjutsu_break", "actor": by, "target": target.id, "pos": target.pos,
					"kind": "itachi_opus"})
		elif tm.genjutsu == 0:
			events.append({"type": "crows", "actor": by, "target": target.id, "pos": target.pos,
					"kind": "itachi_opus"})
			_hit(target, by, "itachi_opus")
		if tm.genjutsu <= 0:
			tm.genjutsu_by = -1
			target.erase("genjutsu")


func _blast(center: Vector2, actor: int, kind: String, radius: float) -> void:
	events.append({"type": "explosion", "pos": center, "actor": actor, "kind": kind, "radius": radius})
	for target: Dictionary in _targets():
		# Only arena bombs can damage the shooter.
		var owner := -1 if kind == "bomb" else actor
		if not _targetable(target, owner):
			continue
		if Maps.delta(center, target.pos).length_squared() <= radius * radius and grid.clear_line(center, target.pos):
			_hit(target, actor, kind)
	# Cover absorbs this blast even when the blast destroys it.
	if kind == "bomb":
		_break_tiles(center, radius, actor)


func _break_tiles(center: Vector2, radius: float, actor: int) -> void:
	var cells: Array[Vector2i] = grid.blast(center, radius)
	if cells.is_empty():
		return
	state.broken = grid.broken
	state.platforms = grid.blocks
	for cell: Vector2i in cells:
		var p := (Vector2(cell) + Vector2(0.5, 0.5)) * Maps.TILE
		events.append({"type": "crack", "actor": actor, "pos": p})
		# An impact stops just outside the face; include the last substep.
		for a: Dictionary in state.arrows:
			if not a.stuck or a.vel != Vector2.ZERO:
				continue
			var gap := Maps.delta(p, a.pos).abs()
			if maxf(gap.x, gap.y) <= Maps.TILE * 0.5 + 8.0:
				a.vel = Vector2.DOWN
	for c: Dictionary in state.chests:
		if c.get("vy", 0.0) == 0.0 and grid.under(c.pos, CHEST_SIZE).is_empty():
			c.vy = 1.0


func _echoes() -> void:
	for i in range(state.echoes.size() - 1, -1, -1):
		var e: Dictionary = state.echoes[i]
		if e.delay > 0.0:
			var owner: Dictionary = state.fighters[e.owner]
			var om: Dictionary = motion[e.owner]
			if not owner.alive:
				om.echo_armed = 0
				om.echo_recast = false
				state.echoes.remove_at(i)
				continue
			if om.get("echo_recast", false):
				om.echo_recast = false
				om.echo_armed = 0
				var dir: Vector2 = om.get("echo_dir", Vector2.ZERO)
				if not dir.is_zero_approx():
					e.aim = dir
				e.delay = 0.0
				e.age = R.ECHO_DELAY * R.DT
				events.append({"type": "echo", "pos": e.pos, "actor": e.owner,
						"kind": "mizu", "dir": e.aim})
			else:
				var wait_ticks := roundi(e.age * R.HZ) + 1
				e.age = wait_ticks * R.DT
				var left := R.ECHO_DELAY - wait_ticks
				if left <= 0:
					om.echo_armed = 0
					owner.ult_cd = R.ULT_CD
					state.echoes.remove_at(i)
					continue
				e.delay = left * R.DT
				om.echo_armed = left
				continue
		var travel := roundi((e.age - R.ECHO_DELAY * R.DT) * R.HZ)
		e.age = (R.ECHO_DELAY + travel + 1) * R.DT
		var next_pos := Maps.wrap_pos(e.pos + e.aim * (R.ECHO_RANGE / R.ECHO_TRAVEL))
		if not grid.clear_line(e.pos, next_pos):
			state.echoes.remove_at(i)
			continue
		e.pos = next_pos
		if state.mode != "campaign":
			for a: Dictionary in state.arrows:
				if not a.stuck and a.owner != e.owner and _in_arc(e, a.pos, R.ECHO_RADIUS, -0.25):
					events.append({"type": "clash", "pos": a.pos, "actor": e.owner, "target": a.owner,
							"kind": "melee", "dir": e.aim})
					_drop(a, e.aim.x * 115.0)
		for target: Dictionary in _targets():
			if _targetable(target, e.owner) and _in_arc(e, target.pos, R.ECHO_RADIUS, 0.15):
				_hit(target, e.owner, "echo", e)
		if travel + 1 >= R.ECHO_TRAVEL:
			state.echoes.remove_at(i)


func _arrow(owner: int, kind: String, p: Vector2, vel: Vector2) -> Dictionary:
	var arrow := {"id": next_arrow, "owner": owner, "kind": kind,
			"pos": Maps.wrap_pos(p), "vel": vel, "angle": vel.angle(),
			"stuck": false, "age": 0.0, "hits": 0, "last_open": Maps.wrap_pos(p)}
	if owner >= 0 and state.fighters[owner].hero == "itachi_astra":
		arrow.kunai = true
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
	var landing: bool = a.vel.y > 0.0 and grid.kind(y) == Maps.ONEWAY and grid.kind(p) != Maps.ONEWAY
	if grid.solid(y) or landing:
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
		a.vel.y = minf(a.vel.y + R.arrow_gravity(a.kind, a.age) * R.DT, maxf(a.vel.y, R.ARROW_MAX_FALL))
		# The aim help only bends the straight part of a shot; once gravity
		# takes the arrow, it just falls.
		if a.kind == "bolt" or a.age < R.STRAIGHT:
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
			# The exact point where this substep first meets a solid face,
			# corners included, or the end of the substep when it is clear.
			var contact := grid.trace(a.pos, a.vel * dt)
			var solid := grid.solid(p) or Maps.delta(contact, p).length_squared() > 0.0001
			if solid and a.kind == "drill":
				var center := (p / Maps.TILE).floor() + Vector2(0.5, 0.5)
				_break_tiles(center * Maps.TILE, 1.0, a.owner)
				contact = grid.trace(a.pos, a.vel * dt)
				solid = grid.solid(p) or Maps.delta(contact, p).length_squared() > 0.0001
			if solid and a.kind != "bolt":
				# An arrow that starts the substep inside a tile stays where it is.
				_impact(a, a.pos if grid.solid(contact) else contact)
			else:
				a.pos = p
				if not solid:
					a.last_open = p
		for i in flying.size():
			if state.mode == "campaign":
				break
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
	for f: Dictionary in _targets():
		if not _targetable(f, a.owner) or (a.has("struck") and f.id in a.struck):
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


## The arrow stops with its tip exactly where it met the surface (still on the
## open side, so it stays recoverable) and keeps the angle it arrived with.
func _impact(a: Dictionary, contact: Vector2) -> void:
	a.pos = contact
	a.last_open = contact
	a.age = 0.0
	a.stuck = true
	a.vel = Vector2.ZERO
	events.append({"type": "impact", "pos": a.pos, "actor": a.owner, "kind": a.kind,
			"dir": Vector2.from_angle(a.angle)})
	if a.get("kunai", false):
		events.back().kunai = true
	if a.kind == "bomb":
		_blast(a.pos, a.owner, a.kind, R.BOMB_RADIUS)
		a.spent = true


func _contact(a: Dictionary) -> void:
	if state.mode == "campaign":
		for mob: Dictionary in state.monsters:
			if not _targetable(mob, a.owner):
				continue
			var reach: float = mob.radius + 3.0
			if Maps.delta(a.pos, mob.pos).length_squared() > reach * reach:
				continue
			if a.kind == "bolt":
				_hit(mob, a.owner, "bolt", a)
				continue
			if not grid.clear_line(a.pos, mob.pos):
				continue
			_arrow_hit(a, mob)
			return
		return
	for f: Dictionary in state.fighters:
		if not f.alive or (f.id == a.owner and a.age < 0.17) or (a.hits & (1 << f.id)) != 0:
			continue
		var d := Maps.delta(f.pos, a.pos)
		var m: Dictionary = motion[f.id]
		var blade := _blade_reach(f, m, R.HEROES[f.hero])
		var mizu_lunge: bool = f.hero == "mizu" and m.ult >= R.HEROES.mizu.impact and m.ult < R.HEROES.mizu.impact + R.LUNGE
		if blade > 0.0 and _in_arc(f, a.pos, blade, -1.0 if mizu_lunge else 0.35):
			_sever(a, f)
			return
		if absf(d.x) > f.half.x + 3 or absf(d.y) > f.half.y + 2:
			continue
		if m.dash > 0:
			_catch(f, a.kind, a.owner, a.pos, a)
			return
		if f.hero == "knight" and m.get("berserk", 0) > 0 and m.get("berserk_armor", 0) > 0:
			# Fúria do Berserker: armor absorbs 1 incoming arrow cleanly.
			m.berserk_armor -= 1
			f.berserk_armor = m.berserk_armor
			f.invuln = maxf(f.invuln, 0.20)
			events.append({"type": "shield_break", "actor": f.id, "pos": f.pos, "kind": "berserk_armor"})
			_drop(a, 0.0)
			return
		if a.kind == "bolt":
			_hit(f, a.owner, "bolt")
			a.hits |= 1 << f.id
			continue
		if a.kind != "bomb" and not f.get("shield", false) and f.invuln < 0.000001:
			# Not dead yet: a dodge within TWITCH ticks still catches it.
			if m.twitch <= 0:
				m.twitch = R.TWITCH
			m.twitch_hits.append({"id": a.id, "actor": a.owner,
					"cause": "drill" if a.kind == "drill" else "arrow"})
			a.stuck = true
			a.vel = Vector2.ZERO
			a.held = f.id
			return
		_arrow_hit(a, f)
		return


## A caught arrow goes to the quiver (or drops when it is full) and the
## archer holds still until the dodge is over.
func _catch(f: Dictionary, kind: String, owner: int, at: Vector2, arrow: Dictionary = {}) -> void:
	var m: Dictionary = motion[f.id]
	f.catches += 1
	events.append({"type": "catch", "pos": at, "actor": f.id, "kind": kind, "target": owner})
	if _give(f, kind):
		if not arrow.is_empty():
			arrow.stuck = true
			arrow.spent = true
			state.arrows.erase(arrow)
	else:
		_drop(_arrow(owner, kind, at, Vector2.ZERO) if arrow.is_empty() else arrow, 0.0)
	if not m.dash_kick:
		m.catch_lock = true
		f.catch_lock = true
		f.vel = Vector2.ZERO


func _arrow_hit(a: Dictionary, target: Dictionary) -> void:
	if a.kind == "bomb":
		_blast(a.pos, a.owner, a.kind, R.BOMB_RADIUS)
		a.stuck = true
		a.spent = true
	else:
		_hit(target, a.owner, "drill" if a.kind == "drill" else "arrow")
		_drop(a, 0.0)


func _physical_loot() -> bool:
	return state.mode == "campaign" or state.level.begins_with("rift")


## Picked-up arrows go to the back of the quiver. A special arrow from a
## chest (`next`) goes to the front, so the very next shot fires it.
func _give(f: Dictionary, kind: String, next := false) -> bool:
	if kind == "shield":
		if f.get("shield", false):
			return false
		f.shield = true
		return true
	# Keep legacy quivers FIFO. In the rift, a special is ready immediately.
	var priority := kind == "drill" or (kind != "normal" and (next or _physical_loot()))
	if f.ammo.size() >= R.MAX_AMMO:
		var index: int = f.ammo.rfind("normal")
		if kind == "normal" or index < 0:
			return false
		if not priority:
			f.ammo[index] = kind
			return true
		f.ammo.remove_at(index)
	if priority:
		f.ammo.push_front(kind)
	else:
		f.ammo.append(kind)
	return true


func _move_loot(c: Dictionary) -> void:
	if c.get("vy", 0.0) == 0.0:
		return
	var p: Vector2 = c.pos
	var feet := p.y + CHEST_SIZE.y
	c.vy = minf(c.vy + 1380.0 * R.DT, 820.0)
	p.y += c.vy * R.DT
	if c.vy < 0.0 and grid.blocked(p, CHEST_SIZE):
		p.y = ceilf((p.y - CHEST_SIZE.y) / Maps.TILE) * Maps.TILE + CHEST_SIZE.y
		c.vy = 1.0
	elif c.vy >= 0.0 and grid.landing(p, CHEST_SIZE, feet):
		p.y = floorf((p.y + CHEST_SIZE.y) / Maps.TILE) * Maps.TILE - CHEST_SIZE.y
		c.vy = 0.0
	c.pos = Maps.wrap_pos(p)


func _pickups() -> void:
	for i in range(state.arrows.size() - 1, -1, -1):
		var a: Dictionary = state.arrows[i]
		if not a.stuck or a.age < 0.075 or a.has("held"):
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
		_move_loot(c)
		if c.get("delay", 0) > 0:
			c.delay -= 1
			if c.delay > 0:
				continue
		for f: Dictionary in state.fighters:
			if not f.alive:
				continue
			var d := Maps.delta(f.pos, c.pos)
			if absf(d.x) > R.CHEST_REACH.x or absf(d.y) > R.CHEST_REACH.y or not grid.clear_line(f.pos, c.pos):
				continue
			if _physical_loot() and not c.get("open", false):
				c.open = true
				c.vy = -285.0
				c.delay = LOOT_DELAY
				events.append({"type": "chest_open", "pos": c.pos, "actor": f.id, "kind": c.kind, "physical": true})
				break
			if not _give(f, c.kind, c.kind != "normal"):
				continue
			if c.kind == "normal":
				_give(f, c.kind)
			state.chests.remove_at(i)
			if c.get("open", false):
				events.append({"type": "pickup", "pos": c.pos, "actor": f.id, "kind": c.kind, "chest": true})
			else:
				events.append({"type": "chest_open", "pos": c.pos, "actor": f.id, "kind": c.kind})
			break
