extends RefCounted

const R = preload("res://sim/rules.gd")
const Maps = preload("res://sim/maps.gd")
const Arsenal = preload("res://sim/arsenal.gd")
const Variants = preload("res://sim/variants.gd")
const CHEST_SIZE := Vector2(R.CHEST_HALF, 22.0)
const LOOT_DELAY := 24  # 0.20 s to see the item before it can be collected.

var state: Dictionary
var events: Array
var motion: Array
var grid: Maps
var rng: RandomNumberGenerator
var gimmicks: Variant = null
var variants: Dictionary = {}
var next_arrow := 1
var hits := {}


func _init(world: Dictionary, log: Array, runtime: Array, map_data: Maps,
		rand: RandomNumberGenerator = null, gimmick_engine: Variant = null,
		active_variants: Dictionary = {}) -> void:
	state = world
	events = log
	motion = runtime
	grid = map_data
	rng = rand if rand != null else RandomNumberGenerator.new()
	gimmicks = gimmick_engine
	variants = active_variants


func _same_team(a_id: int, b_id: int) -> bool:
	if state.mode != "team_deathmatch" or a_id < 0 or b_id < 0:
		return false
	if a_id >= state.fighters.size() or b_id >= state.fighters.size():
		return false
	var ta: int = state.fighters[a_id].get("team", -1)
	var tb: int = state.fighters[b_id].get("team", -2)
	return ta >= 0 and ta == tb


func _friendly_blocked(actor: int, target_id: int) -> bool:
	if variants.is_empty():
		return false
	if not Variants.is_active(variants, "NoFriendlyFire"):
		return false
	return actor == target_id or _same_team(actor, target_id)


func step() -> void:
	# Each fighter gets to finish this tick's input. A simultaneous hit trades
	# instead of being decided by player slot or projectile insertion order.
	hits.clear()
	var has_v := not variants.is_empty()
	if has_v:
		for f: Dictionary in state.fighters:
			var m: Dictionary = motion[f.id]
			if f.alive:
				var drop_kind: String = m.get("clumsy_drop", "")
				if not drop_kind.is_empty():
					m.clumsy_drop = ""
					var da := _arrow(f.id, drop_kind, f.pos, Vector2.ZERO)
					_drop(da, -f.facing * 90.0)
				var cursed: String = m.get("cursed_kill", "")
				if not cursed.is_empty():
					m.cursed_kill = ""
					hits[f.id] = {"actor": f.id, "cause": cursed}
			else:
				var fuse: int = m.get("corpse_fuse", -1)
				if fuse > 0:
					m.corpse_fuse = fuse - 1
					if m.corpse_fuse == 0 and not m.get("corpse_used", false):
						m.corpse_used = true
						_blast(f.pos, f.id, "corpse_bomb", R.BOMB_RADIUS)
	_pickups()
	for f: Dictionary in state.fighters:
		if not f.alive or f.get("imprisoned", false):
			continue
		var m: Dictionary = motion[f.id]
		if m.get("detonate", false) and _detonate_triggers(f.id):
			m.trigger_cd = Arsenal.TRIGGER_COOLDOWN
			m.fire = false
			f.charging = false
			continue
		if m.fire:
			_fire(f)
	_close_combat()
	_echoes()
	_projectiles()
	Arsenal.step_traps(state, self)
	if has_v and Variants.is_active(variants, "InfiniteBrambles"):
		for b: Dictionary in state.get("brambles", []):
			b.life = maxf(float(b.get("life", 1.0)), 2.0)
	Arsenal.step_brambles(state, motion, self)
	Arsenal.step_prisms(state, events, grid, motion, self)
	Arsenal.step_shocks(state)
	var no_limit := has_v and Variants.is_active(variants, "NoTimeLimit")
	Arsenal.step_orbs(state, events, grid, self, R.curtain(state.mode, state.phase, state.remaining, no_limit))
	Arsenal.step_slowmo(state)
	var killed_any := false
	for id: int in hits:
		_kill(state.fighters[id], hits[id].actor, hits[id].cause)
		killed_any = true
	if killed_any and state.mode in ["versus", "last", "team_deathmatch", "warlord"]:
		var alive_count := 0
		for f: Dictionary in state.fighters:
			if f.alive:
				alive_count += 1
		if alive_count <= 1:
			Arsenal.trigger_last_kill_slowmo(state)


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
	for i in range(state.get("brambles", []).size() - 1, -1, -1):
		if R.in_curtain(state.brambles[i].pos.x, 0.0, reach):
			state.brambles.remove_at(i)


## Monster contacts are resolved by the campaign after the combat tick, not
## queued for the next step (which would discard them along with old hits).
## Like arrow catches, only the base dash dodges a monster; the stretch
## granted by extra dodge buttons is plain movement.
func hazard(f: Dictionary) -> void:
	var m: Dictionary = motion[f.id]
	if f.alive and m.dash <= m.get("dash_long", 0) and not _protected(f):
		_kill(f, -1, "monster")


## Environmental hazard kill (icicle, spikeball, lava, fire, squish).
func kill_hazard(f: Dictionary, cause: String, actor: int = -1, bypass_shield: bool = false) -> void:
	if not f.alive or f.invuln >= 0.000001:
		return
	if not bypass_shield and _protected(f, actor):
		return
	_kill(f, actor, cause)


## Public explosion trigger used by arena gimmicks (ExplodingOrb, Lantern, MoonGlass).
func trigger_explosion(center: Vector2, actor: int, kind: String, radius: float) -> void:
	var prev_hits := hits.duplicate()
	hits.clear()
	_blast(center, actor, kind, radius)
	for id: int in hits:
		_kill(state.fighters[id], hits[id].actor, hits[id].cause)
	hits = prev_hits


func _protected(f: Dictionary, breaker := -1) -> bool:
	if f.invuln >= 0.000001:
		return true
	if not f.get("shield", false):
		return false
	f.shield = false
	# Let the hero get out of the contact that broke the shield.
	f.invuln = 0.5
	var ev := {"type": "shield_break", "actor": f.id, "pos": f.pos, "kind": "shield"}
	if breaker >= 0 and breaker != f.id:
		ev["breaker"] = breaker
	events.append(ev)
	return true


func _pve() -> bool:
	return state.mode == "campaign" or state.mode == "dark_world"


func _targets() -> Array:
	return state.monsters if _pve() else state.fighters


func _targetable(target: Dictionary, actor: int) -> bool:
	if _pve():
		return target.hp > 0 and target.spawn <= 0.0 and target.get("vulnerable", true)
	if not target.alive or target.id == actor:
		return false
	if _friendly_blocked(actor, target.id):
		return false
	return true


## Long-lived attacks keep their own list, not a global damage cooldown. Two
## heroes can hit the same monster simultaneously, even if its flash is active.
func _hit(target: Dictionary, actor: int, cause: String, attack: Dictionary = {}) -> void:
	if not _pve():
		if _friendly_blocked(actor, target.id):
			return
		if target.alive and not hits.has(target.id) and not _protected(target, actor):
			if not variants.is_empty() and Variants.is_active(variants, "GunnStyle") and target.get("hp", 1) > 1:
				target.hp -= 1
				target.invuln = 0.5
				events.append({"type": "shield_break", "actor": target.id, "pos": target.pos, "kind": "shield"})
				return
			hits[target.id] = {"actor": actor, "cause": cause}
		return
	if not attack.is_empty():
		var struck: Array = attack.get_or_add("struck", [])
		if target.id in struck:
			return
		struck.append(target.id)
	# Mimic wakes up immediately on attack.
	if target.get("disguised", false):
		target.disguised = false
	# Stomp immunity (FlamingSkull, Fire/Green Elemental): repels/burns the stomper!
	if cause == "stomp" and target.get("stomp_immune", false):
		if actor >= 0 and actor < state.fighters.size():
			hazard(state.fighters[actor])
		return
	var armor_pierce := cause in ["bomb", "super_bomb", "trigger", "drill", "storm", "kazan"]
	# Orbital shield orbs on Cataclysm Core absorb hits until shattered!
	var orbs: Array = target.get("shield_orbs", [])
	if not orbs.is_empty() and not armor_pierce:
		orbs.pop_back()
		target.flash = 0.14
		events.append({"type": "shield_break", "actor": actor, "pos": target.pos, "kind": "shield"})
		return
	# Directional frontal shield on Amaranth Captain (1.50 rad arc): flank or use drill/bomb!
	var shield_arc: float = float(target.get("shield_arc", 0.0))
	if shield_arc > 0.0 and not armor_pierce and actor >= 0 and actor < state.fighters.size():
		var from_actor := Maps.delta(target.pos, state.fighters[actor].pos)
		if from_actor.length_squared() > 1.0:
			var ang := absf(Vector2(target.aim).angle_to(from_actor.normalized()))
			if ang <= shield_arc * 0.5:
				events.append({"type": "clash", "pos": target.pos, "actor": actor, "target": -1, "kind": "melee", "dir": Vector2(target.aim)})
				return
	# Personal shield (SkeletonS) absorbs 1 non-piercing blow.
	if target.get("shield", false) and not armor_pierce:
		target.shield = false
		target.flash = 0.14
		events.append({"type": "shield_break", "actor": actor, "pos": target.pos, "kind": "shield"})
		return
	# Armored Mole shell absorbs hits before core HP unless pierced.
	if int(target.get("shell_hp", 0)) > 0 and not armor_pierce:
		target.shell_hp = int(target.shell_hp) - 1
		target.flash = 0.14
		events.append({"type": "mob_hit", "actor": actor, "pos": target.pos, "kind": target.kind, "cause": cause})
		return
	target.hp -= 1
	target.flash = 0.14
	if target.hp == 0 and actor >= 0 and actor < state.fighters.size():
		var f: Dictionary = state.fighters[actor]
		f.kills += 1
		f.score += 1
		if cause == "stomp":
			f.stomps += 1
	events.append({"type": "mob_down" if target.hp == 0 else "mob_hit", "actor": actor,
			"pos": target.pos, "kind": target.kind, "cause": cause})


func _kill(f: Dictionary, actor: int, cause: String) -> void:
	if not f.alive:
		return
	f.alive = false
	f.charging = false
	f.action = "death"
	f.anim = 0.0
	f.vel = Vector2.ZERO
	f["imprisoned"] = false
	f["wings"] = false
	f["speed_boots"] = false
	f["mirror"] = false
	f["cloak_alpha"] = 1.0
	f["hyper"] = false
	# Release any prism holding this fighter and disarm their remote trigger mines.
	for i in range(state.get("prisms", []).size() - 1, -1, -1):
		if not state.prisms[i].get("monster", false) and state.prisms[i].prisoner == f.id:
			state.prisms.remove_at(i)
	for a: Dictionary in state.arrows:
		if a.kind == "trigger" and a.get("armed", false) and a.owner == f.id:
			a.armed = false
	var m: Dictionary = motion[f.id]
	if state.mode == "headhunter":
		f.respawn = R.RESPAWN * R.DT
		m.respawn = R.RESPAWN
	if not variants.is_empty() and Variants.is_active(variants, "ExplodingCorpses", f.id):
		m.corpse_fuse = 90
		m.corpse_used = false
	if actor != f.id and actor >= 0:
		var attacker: Dictionary = state.fighters[actor]
		attacker.kills += 1
		if cause == "stomp":
			attacker.stomps += 1
		if state.mode == "headhunter":
			attacker.score += 1
	elif state.mode == "headhunter":
		# REA Headhunters rule: suicide penalizes -1 point.
		f.score -= 1
	events.append({"type": "kill", "pos": f.pos, "actor": actor, "target": f.id, "cause": cause})
	var n: int = f.ammo.size()
	for i in n:
		var a := _arrow(f.id, f.ammo[i], f.pos, Vector2.ZERO)
		_drop(a, (i - (n - 1) * 0.5) * 74.0)
	f.ammo.clear()


func detonate_corpse(f: Dictionary) -> void:
	var m: Dictionary = motion[f.id]
	if not f.alive and not m.get("corpse_used", false):
		m.corpse_used = true
		m.corpse_fuse = -1
		_blast(f.pos, f.id, "corpse_bomb", R.BOMB_RADIUS)


func _close_combat() -> void:
	for f: Dictionary in state.fighters:
		if not f.alive or f.get("imprisoned", false):
			continue
		var m: Dictionary = motion[f.id]
		var stats: Dictionary = R.HEROES[f.hero]
		if m.ult == 0 and f.hero == "mizu":
			state.echoes.append({"pos": f.pos, "owner": f.id, "aim": f.aim,
					"delay": R.ECHO_DELAY * R.DT, "age": 0.0})
		elif m.ult == stats.impact and f.hero == "storm":
			_release(f, stats)
		elif f.hero == "kazan" and m.ult >= stats.impact:
			_kazan_ult(f, m, stats)
		elif f.hero == "nyx" and m.ult >= stats.impact:
			_nyx_ult(f, m, stats)

		var blade := _blade_reach(f, m, stats)
		var campaign: bool = _pve()
		if campaign and blade == 0.0 and m.ult < 0:
			m.erase("struck")
		if blade == 0.0 and f.vel.y <= 65.0:
			continue
		# Melee or stomp on an active Prism shatters it and eliminates the prisoner!
		for p: Dictionary in state.get("prisms", []).duplicate():
			if not p.get("monster", false) and p.prisoner == f.id:
				continue
			if blade > 0.0 and _in_arc(f, p.pos, blade + p.size * 0.5, 0.25):
				Arsenal.shatter_prism(state, events, p, f.id, self, true)
				continue
			if f.vel.y > 65.0:
				var dp := Maps.delta(f.pos, p.pos)
				var ph: float = p.size * 0.5
				if absf(dp.x) <= f.half.x + ph and dp.y > ph * 0.4 and dp.y <= f.half.y + ph + 4.0:
					Arsenal.shatter_prism(state, events, p, f.id, self, true)
					f.vel.y = -550.0
					m.jump_cut = false
					m.air_dash = true
		for other: Dictionary in _targets():
			if not _targetable(other, f.id):
				continue
			if not campaign and other.get("imprisoned", false):
				continue
			var margin: float = other.radius if campaign else 12.0
			if blade > 0.0 and _in_arc(f, other.pos, blade + margin, 0.35):
				_hit(other, f.id, "mizu" if m.ult >= 0 else "melee", m)
				continue
			if f.vel.y <= 65.0 or (not campaign and other.invuln > 0):
				continue
			var half: Vector2 = Vector2.ONE * other.radius if campaign else other.half
			var big_pad := 12.0 if (not campaign and other.get("big_head", false)) else 0.0
			var d := Maps.delta(f.pos, other.pos)
			var contact: float = f.half.y + half.y
			if absf(d.x) > f.half.x + half.x - 2.0 + big_pad or d.y > contact + 1.0 or d.y <= contact * 0.5:
				continue
			var before := Maps.delta(m.previous, other.pos if campaign else motion[other.id].previous)
			if before.y >= contact - 5.0 and d.y < before.y and grid.clear_line(f.pos, other.pos):
				_hit(other, f.id, "stomp")
				f.vel.y = -550.0
				m.jump_cut = false
				m.air_dash = true
				m.dash_saved = true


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
	# Storm's discharge: a blast around the body that also severs the
	# arrows already in flight inside its radius (not in the campaign).
	_blast(f.pos, f.id, "storm", stats.radius)
	if _pve():
		return
	for a: Dictionary in state.arrows:
		if not a.stuck and a.owner != f.id and Maps.delta(f.pos, a.pos).length() <= stats.radius and grid.clear_line(f.pos, a.pos):
			_sever(a, f)


func _kazan_ult(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	# Salto da Fênix: departure ember nova, flaming directional surge that burns
	# close threats/arrows, and an arrival/wall-impact solar nova that breaks amber.
	if m.ult == stats.impact:
		_kazan_nova(f, m, stats.radius * 0.78)
	elif m.ult < stats.impact + R.KAZAN_SURGE and not m.kazan_burst:
		if m.kazan_wall:
			m.kazan_burst = true
			_kazan_nova(f, m, stats.radius)
			return
		var campaign: bool = _pve()
		for target: Dictionary in _targets():
			if not _targetable(target, f.id):
				continue
			var r: float = 54.0 + (target.radius if campaign else 0.0)
			if Maps.delta(f.pos, target.pos).length_squared() <= r * r and grid.clear_line(f.pos, target.pos):
				_hit(target, f.id, "kazan", m)
		if not campaign:
			_incinerate_arrows(f, f.pos, 58.0)
	elif m.ult == stats.impact + R.KAZAN_SURGE and not m.kazan_burst:
		m.kazan_burst = true
		_kazan_nova(f, m, stats.radius)


func _kazan_nova(f: Dictionary, m: Dictionary, radius: float) -> void:
	_blast(f.pos, f.id, "kazan", radius, m)
	if not _pve():
		_incinerate_arrows(f, f.pos, radius)


func _incinerate_arrows(f: Dictionary, center: Vector2, radius: float) -> void:
	for a: Dictionary in state.arrows:
		if not a.stuck and a.owner != f.id and Maps.delta(center, a.pos).length() <= radius and grid.clear_line(center, a.pos):
			_sever(a, f)


func _nyx_ult(f: Dictionary, m: Dictionary, stats: Dictionary) -> void:
	# Fenda Astral: blink arrival eclipse pulse + origin/arrival lunar vortices
	# that slow and shatter hostile arrows.
	var origin: Vector2 = f.ult_point
	var dest: Vector2 = m.nyx_dest
	if m.ult == stats.impact:
		events.append({"type": "explosion", "pos": dest, "point": origin,
				"actor": f.id, "kind": "nyx", "radius": stats.radius})
		for target: Dictionary in _targets():
			if not _targetable(target, f.id):
				continue
			var hit_dest: bool = Maps.delta(dest, target.pos).length_squared() <= stats.radius * stats.radius \
					and grid.clear_line(dest, target.pos)
			var hit_orig: bool = Maps.delta(origin, target.pos).length_squared() <= 52.0 * 52.0 \
					and grid.clear_line(origin, target.pos)
			if hit_dest or hit_orig:
				_hit(target, f.id, "nyx", m)
		if not _pve():
			for a: Dictionary in state.arrows:
				if a.stuck or a.owner == f.id:
					continue
				if Maps.delta(dest, a.pos).length() <= stats.radius or Maps.delta(origin, a.pos).length() <= stats.radius * 0.85:
					_sever(a, f)
	elif m.ult <= stats.impact + R.NYX_VORTEX and not _pve():
		for a: Dictionary in state.arrows:
			if a.stuck or a.owner == f.id:
				continue
			var d_dest := Maps.delta(dest, a.pos).length()
			var d_orig := Maps.delta(origin, a.pos).length()
			var near := minf(d_dest, d_orig)
			if near <= stats.radius * 0.55:
				_sever(a, f)
			elif near <= stats.radius * 0.90:
				a.vel *= 0.84
				a.angle = a.vel.angle()


func _blast(center: Vector2, actor: int, kind: String, radius: float, attack: Dictionary = {}) -> void:
	events.append({"type": "explosion", "pos": center, "actor": actor, "kind": kind, "radius": radius})
	var self_hit := kind in ["bomb", "super_bomb", "trigger", "bomb_trap", "corpse_bomb"]
	var super_cross := kind == "super_bomb"
	for target: Dictionary in _targets():
		var owner := -1 if self_hit else actor
		if not _targetable(target, owner):
			continue
		if _friendly_blocked(actor, target.id):
			continue
		var d := Maps.delta(center, target.pos)
		var inside := d.length_squared() <= radius * radius
		if not inside and super_cross:
			var in_h := absf(d.x) <= Arsenal.SUPER_BOMB_CROSS_REACH and absf(d.y) <= Arsenal.SUPER_BOMB_CROSS_HALF
			var in_v := absf(d.y) <= Arsenal.SUPER_BOMB_CROSS_REACH and absf(d.x) <= Arsenal.SUPER_BOMB_CROSS_HALF
			inside = in_h or in_v
		if inside and grid.clear_line(center, target.pos):
			var had_shield: bool = not _pve() and target.get("shield", false)
			_hit(target, actor, kind, attack)
			if had_shield and not target.get("shield", false):
				# Shield absorbed explosion: knock back strongly per REA PUSH_SPEED.
				var push_dir := d.normalized() if d.length_squared() > 1.0 else Vector2.UP
				target.vel = push_dir * (920.0 if super_cross else 680.0)
				target.grounded = false
	# Explosions burn brambles and shatter prisms inside the blast zone.
	Arsenal.clear_brambles_in(state, center, radius)
	for p: Dictionary in state.get("prisms", []).duplicate():
		var dp := Maps.delta(center, p.pos)
		var hit_prism: bool = dp.length_squared() <= (radius + float(p.size) * 0.5) * (radius + float(p.size) * 0.5)
		if not hit_prism and super_cross:
			hit_prism = (absf(dp.x) <= Arsenal.SUPER_BOMB_CROSS_REACH and absf(dp.y) <= Arsenal.SUPER_BOMB_CROSS_HALF + float(p.size) * 0.5) \
					or (absf(dp.y) <= Arsenal.SUPER_BOMB_CROSS_REACH and absf(dp.x) <= Arsenal.SUPER_BOMB_CROSS_HALF + float(p.size) * 0.5)
		if hit_prism:
			Arsenal.shatter_prism(state, events, p, actor, self, true)
	# Cover absorbs this blast even when the blast destroys it.
	if self_hit or kind == "kazan":
		_break_tiles(center, radius, actor)
		if super_cross:
			for step in [-260.0, -130.0, 130.0, 260.0]:
				_break_tiles(Maps.wrap_pos(center + Vector2(step, 0.0)), Arsenal.SUPER_BOMB_CROSS_HALF, actor)
				_break_tiles(Maps.wrap_pos(center + Vector2(0.0, step)), Arsenal.SUPER_BOMB_CROSS_HALF, actor)
	if gimmicks != null:
		gimmicks.on_explosion(center, radius, actor, self)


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
		var age := roundi(e.age * R.HZ)
		e.age = (age + 1) * R.DT
		e.delay = maxi(R.ECHO_DELAY - age, 0) * R.DT
		if age < R.ECHO_DELAY:
			continue
		if age == R.ECHO_DELAY:
			events.append({"type": "echo", "pos": e.pos, "actor": e.owner,
					"kind": "mizu", "dir": e.aim})
		var next_pos := Maps.wrap_pos(e.pos + e.aim * (220.0 / R.ECHO_TRAVEL))
		if not grid.clear_line(e.pos, next_pos):
			state.echoes.remove_at(i)
			continue
		e.pos = next_pos
		for target: Dictionary in _targets():
			if _targetable(target, e.owner) and _in_arc(e, target.pos, 62.0, 0.15):
				_hit(target, e.owner, "echo", e)
		if age + 1 >= R.ECHO_DELAY + R.ECHO_TRAVEL:
			state.echoes.remove_at(i)


func _arrow(owner: int, kind: String, p: Vector2, vel: Vector2) -> Dictionary:
	var arrow := {
		"id": next_arrow, "owner": owner, "kind": kind,
		"pos": Maps.wrap_pos(p), "vel": vel, "angle": vel.angle(),
		"stuck": false, "age": 0.0, "hits": 0, "last_open": Maps.wrap_pos(p),
		"armed": false, "fuse": 0, "drilling": false, "drilled": false,
		"drill_after": 0.0, "drill_time": 0.0, "drill_dir": Vector2.RIGHT,
		"bounces": Arsenal.LASER_BOUNCES if kind == "laser" else 0,
		"bounced": false,
		"turn_cd": Arsenal.BOLT_TURN_START if kind == "bolt" else 0,
	}
	next_arrow += 1
	state.arrows.append(arrow)
	return arrow


func _fire(f: Dictionary) -> void:
	var kind: String = f.ammo.pop_front()
	# The arrow starts inside the shooter's body so firing flush against
	# a wall cannot place the tip on the opposite side of a tile.
	var origin := R.bow_point(f)
	if not grid.clear_line(f.pos, origin):
		origin = f.pos
	var a := _arrow(f.id, kind, origin + f.aim * 12.0, R.arrow_velocity(f, kind))
	if kind == "trigger":
		motion[f.id].trigger_cd = Arsenal.TRIGGER_COOLDOWN
	events.append({"type": "shoot", "pos": a.pos, "actor": f.id, "kind": kind,
			"dir": a.vel.normalized()})


func _detonate_triggers(owner: int) -> bool:
	var mines: Array[Dictionary] = []
	for a: Dictionary in state.arrows:
		if a.kind == "trigger" and a.get("armed", false) and a.owner == owner:
			mines.append(a)
	if mines.is_empty():
		return false
	for mine: Dictionary in mines:
		state.arrows.erase(mine)
		_blast(mine.pos, owner, "trigger", Arsenal.TRIGGER_RADIUS)
	return true


func _drop(a: Dictionary, horizontal: float) -> void:
	# A severed arrow is safe and recoverable even while falling.
	a.stuck = true
	a.drilling = false
	a.age = 0.0
	a.vel = Vector2(horizontal, -112.0)


func _arm_bomb(a: Dictionary) -> void:
	a.stuck = true
	a.armed = true
	a.fuse = Arsenal.SUPER_BOMB_FUSE if a.kind == "super_bomb" else Arsenal.BOMB_FUSE
	a.vel = Vector2.ZERO
	a.age = 0.0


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
	if a.kind == "laser":
		a.stuck = true
		a.spent = true
		return
	_drop(a, f.aim.x * 115.0)


func _projectiles() -> void:
	var flying: Array[Dictionary] = []
	var steps := 1
	var has_v := not variants.is_empty()
	var no_limit := has_v and Variants.is_active(variants, "NoTimeLimit")
	var reach := R.curtain(state.mode, state.phase, state.remaining, no_limit)
	for i in range(state.arrows.size() - 1, -1, -1):
		var a: Dictionary = state.arrows[i]
		a.age += R.DT
		if a.stuck:
			if a.get("armed", false) and a.kind in ["bomb", "super_bomb"]:
				a.fuse -= 1
				if a.fuse <= 0:
					state.arrows.remove_at(i)
					var rad := Arsenal.SUPER_BOMB_RADIUS if a.kind == "super_bomb" else Arsenal.BOMB_RADIUS
					_blast(a.pos, a.owner, a.kind, rad)
					continue
			_fall(a)
			if gimmicks != null:
				gimmicks.interact_arrow(a, R.DT, state, self)
				if a.get("spent", false):
					state.arrows.remove_at(i)
					continue
			if a.age > 6.0 and state.mode == "headhunter" and not a.get("armed", false):
				state.arrows.remove_at(i)
			continue
		if a.get("drilling", false):
			a.drill_time += R.DT
			var spd := minf(Arsenal.DRILL_MAX_SPEED, a.vel.length() + Arsenal.DRILL_ACCEL * R.DT)
			a.vel = a.drill_dir * spd
			var inf_drill := has_v and Variants.is_active(variants, "InfiniteDrills")
			if not inf_drill and a.drill_time >= Arsenal.DRILL_MAX_TIME:
				a.drilling = false
				a.pos = a.last_open
				_drop(a, 0.0)
				continue
		else:
			if a.get("drill_after", 0.0) > 0.0:
				a.drill_after = maxf(0.0, a.drill_after - R.DT)
			var anti_grav := has_v and Variants.is_active(variants, "AntiGravityArrows", a.owner)
			if not anti_grav:
				var grav_mult: float = gimmicks.data.gravity_mult if gimmicks != null else 1.0
				a.vel.y += Arsenal.arrow_gravity(a.kind, a.age, false, a.get("drill_after", 0.0)) * grav_mult * R.DT
			if a.kind == "bolt":
				if not (has_v and Variants.is_active(variants, "NoSeekingArrows", a.owner)):
					_bolt_steer(a, reach)
			else:
				_seek(a, reach)
		a.angle = a.vel.angle()
		steps = maxi(steps, ceili(a.vel.length() * R.DT / 6.0))
		flying.append(a)

	# Integrate all arrows together. At most six pixels per substep keeps
	# opposing shots from crossing between checks, even through the seam.
	var dt := R.DT / steps
	for _sample in steps:
		for a: Dictionary in flying:
			if a.stuck or a.get("spent", false):
				continue
			if gimmicks != null and gimmicks.interact_arrow(a, dt, state, self):
				continue
			var prev: Vector2 = a.pos
			var p := Maps.wrap_pos(prev + a.vel * dt)
			var solid: bool = grid.solid(p) or (gimmicks != null and gimmicks.solid_at(p))
			if solid and a.kind == "drill":
				var center := (p / Maps.TILE).floor() + Vector2(0.5, 0.5)
				_break_tiles(center * Maps.TILE, 1.0, a.owner)
				solid = grid.solid(p)
				if solid:
					if a.get("drilling", false):
						a.pos = p
						continue
					elif not a.get("drilled", false) or (has_v and Variants.is_active(variants, "InfiniteDrills")):
						a.drilling = true
						a.drill_time = 0.0
						a.drill_dir = a.vel.normalized()
						a.vel = a.drill_dir * maxf(a.vel.length() * Arsenal.DRILL_START_MULT, 260.0)
						a.pos = p
						events.append({"type": "impact", "pos": prev, "actor": a.owner, "kind": "drill",
								"dir": a.drill_dir})
						continue
			elif not solid and a.kind == "drill" and a.get("drilling", false):
				a.drilling = false
				a.drilled = not (has_v and Variants.is_active(variants, "InfiniteDrills"))
				a.drill_after = Arsenal.DRILL_AFTER_LIFE
				a.vel = a.drill_dir * maxf(a.vel.length(), Arsenal.DRILL_MAX_SPEED)
				a.pos = p
				a.last_open = p
				events.append({"type": "impact", "pos": p, "actor": a.owner, "kind": "drill",
						"dir": a.drill_dir})
				continue
			if solid and a.kind == "laser":
				var inf_laser := has_v and Variants.is_active(variants, "InfiniteLasers")
				if inf_laser or a.bounces > 0:
					_laser_bounce(a, prev, p)
					if inf_laser:
						a.bounces = maxi(a.bounces, 1)
				else:
					a.stuck = true
					a.spent = true
					events.append({"type": "impact", "pos": prev, "actor": a.owner, "kind": "laser",
							"dir": a.vel.normalized()})
				continue
			if solid and a.kind != "bolt":
				_impact(a)
			else:
				a.pos = p
				if not solid:
					a.last_open = p
		for i in flying.size():
			if _pve():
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
			if not a.stuck and not a.get("spent", false):
				_contact(a)
	for a: Dictionary in flying:
		if a.get("spent", false):
			state.arrows.erase(a)
		elif not a.stuck and a.age >= _max_flight_age(a.kind):
			if a.kind == "laser" and has_v and Variants.is_active(variants, "InfiniteLasers"):
				continue
			a.pos = a.last_open
			if a.kind in ["bomb", "super_bomb"]:
				_arm_bomb(a)
				a.fuse = 1
			elif a.kind == "laser":
				state.arrows.erase(a)
			elif a.kind == "bramble":
				Arsenal.spawn_brambles(state, events, grid, a.pos, a.owner)
				state.arrows.erase(a)
			else:
				_drop(a, 0.0)


func _max_flight_age(kind: String) -> float:
	match kind:
		"bolt": return 1.15
		"laser": return Arsenal.LASER_MAX_AGE
		_: return 3.0


func _laser_bounce(a: Dictionary, prev: Vector2, next_pos: Vector2) -> void:
	var hit_x := grid.solid(Maps.wrap_pos(Vector2(next_pos.x, prev.y)))
	var hit_y := grid.solid(Maps.wrap_pos(Vector2(prev.x, next_pos.y)))
	if hit_x:
		a.vel.x = -a.vel.x
	if hit_y:
		a.vel.y = -a.vel.y
	if not hit_x and not hit_y:
		a.vel = -a.vel
	a.angle = a.vel.angle()
	a.bounces -= 1
	a.bounced = true
	a.pos = prev
	events.append({"type": "impact", "pos": prev, "actor": a.owner, "kind": "laser",
			"dir": a.vel.normalized()})


## Bolt Arrow electric 90° zig-zag homing toward the nearest living target.
func _bolt_steer(a: Dictionary, reach: float) -> void:
	if a.owner < 0 or a.owner >= state.fighters.size() or not state.fighters[a.owner].alive:
		return
	var speed: float = a.vel.length()
	if speed < 1.0:
		return
	var heading: Vector2 = a.vel / speed
	var nearest := Arsenal.BOLT_SEEK_RANGE * Arsenal.BOLT_SEEK_RANGE
	var best := Vector2.ZERO
	for f: Dictionary in _targets():
		if not _targetable(f, a.owner) or (a.has("struck") and f.id in a.struck) or (a.hits & (1 << f.id)) != 0:
			continue
		var d := Maps.delta(a.pos, f.pos)
		if reach > 0.0 and absf(d.x - (f.pos.x - a.pos.x)) > 0.5:
			continue
		var dist_sq := d.length_squared()
		if dist_sq < nearest and dist_sq > 1.0:
			nearest = dist_sq
			best = d
	if a.turn_cd > 0:
		a.turn_cd -= 1
	if best == Vector2.ZERO:
		return
	var dir_to := best.normalized()
	if a.turn_cd == 0:
		var perp := heading.orthogonal()
		var side := perp.dot(dir_to)
		var ahead := heading.dot(dir_to)
		# Snap 90° electric turn when target lies sharply off to the side.
		if absf(side) > 0.65 and ahead < 0.55:
			var turn_dir := perp * signf(side)
			a.vel = turn_dir * speed
			a.turn_cd = Arsenal.BOLT_TURN_CD
			return
	if absf(heading.angle_to(best)) <= R.SEEK_CONE:
		var limit := Arsenal.BOLT_SEEK_TURN * R.DT
		a.vel = a.vel.rotated(clampf(heading.angle_to(best), -limit, limit))


## Turns a flying arrow toward the nearest living rival within SEEK_RANGE and
## SEEK_CONE of its heading, in clear line, by at most SEEK_TURN per second.
func _seek(a: Dictionary, reach: float) -> void:
	if a.owner < 0 or a.owner >= state.fighters.size() or not state.fighters[a.owner].alive:
		return
	var has_v := not variants.is_empty()
	if has_v and Variants.is_active(variants, "NoSeekingArrows", a.owner):
		return
	var speed: float = a.vel.length()
	if speed < 1.0:
		return
	var mult := 2.0 if (has_v and Variants.is_active(variants, "SuperSeekingArrows", a.owner)) else 1.0
	var heading: Vector2 = a.vel / speed
	var seek_range := (Arsenal.FEATHER_SEEK_RANGE if a.kind == "feather" else R.SEEK_RANGE) * mult
	var seek_cone := Arsenal.FEATHER_SEEK_CONE if a.kind == "feather" else R.SEEK_CONE
	var seek_turn := (Arsenal.FEATHER_SEEK_TURN if a.kind == "feather" \
			else (Arsenal.LASER_SEEK_TURN if a.kind == "laser" else R.SEEK_TURN)) * mult
	var best := Vector2.ZERO
	var nearest := seek_range * seek_range
	for f: Dictionary in _targets():
		if not _targetable(f, a.owner) or (a.has("struck") and f.id in a.struck):
			continue
		if state.mode == "team_deathmatch" and _same_team(a.owner, f.id):
			continue
		var d := Maps.delta(a.pos, f.pos)
		if reach > 0.0 and absf(d.x - (f.pos.x - a.pos.x)) > 0.5:
			continue
		var distance := d.length_squared()
		if distance >= nearest or distance < 1.0 or absf(heading.angle_to(d)) > seek_cone:
			continue
		if not grid.clear_line(a.pos, f.pos):
			continue
		best = d
		nearest = distance
	if best != Vector2.ZERO:
		var limit := seek_turn * R.DT
		a.vel = a.vel.rotated(clampf(heading.angle_to(best), -limit, limit))


func _impact(a: Dictionary) -> void:
	a.age = 0.0
	a.stuck = true
	a.vel = Vector2.ZERO
	events.append({"type": "impact", "pos": a.pos, "actor": a.owner, "kind": a.kind,
			"dir": Vector2.from_angle(a.angle)})
	if a.kind in ["bomb", "super_bomb"]:
		_arm_bomb(a)
	elif a.kind == "bramble":
		Arsenal.spawn_brambles(state, events, grid, a.pos, a.owner)
		a.spent = true
	elif a.kind == "trigger":
		a.armed = true
	elif a.kind == "prism":
		# Surface impact traps a nearby unprotected rival inside a 150×150 prism.
		for target: Dictionary in _targets():
			if not _targetable(target, a.owner):
				continue
			if Maps.delta(a.pos, target.pos).length() <= Arsenal.PRISM_HALF:
				if _pve():
					Arsenal.spawn_prism(state, events, target, a.owner, true)
					a.spent = true
					return
				elif not target.get("shield", false) and target.invuln < 0.000001:
					Arsenal.spawn_prism(state, events, target, a.owner, false)
					a.spent = true
					return


func _contact(a: Dictionary) -> void:
	# Any projectile hitting an active Prism shatters it and eliminates the prisoner!
	var hit_prism: Dictionary = Arsenal.prism_at(state, a.pos, 2.0)
	if not hit_prism.is_empty():
		if a.kind == "toy":
			_drop(a, -signf(a.vel.x) * 140.0)
			return
		Arsenal.shatter_prism(state, events, hit_prism, a.owner, self, true)
		if a.kind == "laser":
			a.stuck = true
			a.spent = true
		else:
			_drop(a, 0.0)
		return
	if _pve():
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
		if not f.alive or f.get("imprisoned", false) or (a.hits & (1 << f.id)) != 0:
			continue
		var can_self: bool = a.kind == "laser" and bool(a.get("bounced", false)) and float(a.age) >= 0.03
		if f.id == a.owner and not can_self and a.age < 0.17:
			continue
		var d := Maps.delta(f.pos, a.pos)
		var m: Dictionary = motion[f.id]
		var blade := _blade_reach(f, m, R.HEROES[f.hero])
		if blade > 0.0 and _in_arc(f, a.pos, blade, 0.35):
			_sever(a, f)
			return
		# Expanded dodge-catch hitbox (60×80 px per REA).
		if m.dash > m.get("dash_long", 0) and m.get("catch_delay", 0) == 0 \
				and absf(d.x) <= Arsenal.DODGE_CATCH_HALF.x and absf(d.y) <= Arsenal.DODGE_CATCH_HALF.y:
			f.catches += 1
			m.catch_delay = Arsenal.DODGE_CATCH_DELAY
			m.dash_saved = true
			events.append({"type": "catch", "pos": a.pos, "actor": f.id, "kind": a.kind,
					"target": a.owner})
			if a.kind == "bolt":
				Arsenal.spawn_shock(state, events, f.pos, f.id, self, Arsenal.SHOCK_RADIUS)
			if a.kind in ["bomb", "super_bomb"]:
				a.armed = false
				a.fuse = 0
			if _give(f, a.kind):
				a.stuck = true
				a.spent = true
			else:
				_drop(a, 0.0)
			return
		# Expanded shield hitbox (80×90 px per REA).
		if f.get("shield", false) and f.invuln < 0.000001 \
				and absf(d.x) <= Arsenal.SHIELD_HALF.x and absf(d.y) <= Arsenal.SHIELD_HALF.y \
				and (a.kind == "bolt" or grid.clear_line(f.pos, a.pos)):
			if a.kind == "toy":
				events.append({"type": "clash", "pos": a.pos, "actor": f.id, "target": a.owner,
						"kind": "toy", "dir": -a.vel.normalized()})
				_drop(a, -signf(a.vel.x) * 140.0)
				return
			if a.kind in ["bomb", "super_bomb"]:
				_arm_bomb(a)
				return
			_protected(f)
			if a.kind == "laser":
				a.stuck = true
				a.spent = true
			else:
				_drop(a, -signf(a.vel.x) * 95.0)
			return
		if absf(d.x) > f.half.x + 3 or absf(d.y) > f.half.y + 2:
			continue
		if a.kind == "bolt":
			_hit(f, a.owner, "bolt")
			a.hits |= 1 << f.id
			continue
		_arrow_hit(a, f)
		return


func _arrow_hit(a: Dictionary, target: Dictionary) -> void:
	match a.kind:
		"bomb", "super_bomb":
			_arm_bomb(a)
		"bramble":
			_hit(target, a.owner, "bramble")
			Arsenal.spawn_brambles(state, events, grid, a.pos, a.owner)
			a.stuck = true
			a.spent = true
		"laser":
			_hit(target, a.owner, "laser")
			a.stuck = true
			a.spent = true
		"prism":
			if _pve():
				Arsenal.spawn_prism(state, events, target, a.owner, true)
				a.stuck = true
				a.spent = true
			elif _protected(target, a.owner):
				_drop(a, 0.0)
			else:
				Arsenal.spawn_prism(state, events, target, a.owner, false)
				a.stuck = true
				a.spent = true
		"toy":
			# Non-lethal suction arrow: pushes target and bounces off!
			if _pve():
				target.flash = 0.14
			else:
				var push: Vector2 = a.vel.normalized() if a.vel.length_squared() > 1.0 else Vector2.RIGHT
				target.vel = Vector2(push.x * Arsenal.TOY_KNOCKBACK, minf(target.vel.y, -160.0))
				target.grounded = false
				events.append({"type": "hat_pop", "actor": a.owner, "target": target.id, "pos": target.pos})
			events.append({"type": "clash", "pos": a.pos, "actor": a.owner,
					"target": target.id, "kind": "toy", "dir": a.vel.normalized()})
			_drop(a, -signf(a.vel.x) * 140.0)
		"trigger":
			_hit(target, a.owner, "trigger")
			a.stuck = true
			a.armed = true
			a.vel = Vector2.ZERO
			a.age = 0.0
		_:
			var cause: String = str(a.kind) if a.kind in ["drill", "feather"] else "arrow"
			_hit(target, a.owner, cause)
			_drop(a, 0.0)


func _physical_loot() -> bool:
	return _pve() or state.level.begins_with("rift")


## Picked-up arrows go to the back of the quiver. A special arrow from a
## chest (`next`) goes to the front, so the very next shot fires it.
func _give(f: Dictionary, kind: String, next := false) -> bool:
	if Arsenal.is_equipment(kind) or kind == "gem":
		return Arsenal.give_equipment(f, kind)
	if Arsenal.is_orb(kind) or kind == "bomb_trap":
		return true
	var max_ammo := R.MAX_AMMO if variants.is_empty() else Variants.quiver_limit(variants, f.id)
	# Keep legacy quivers FIFO. In the rift, a special is ready immediately.
	var priority := kind == "drill" or (kind != "normal" and (next or _physical_loot()))
	if f.ammo.size() >= max_ammo:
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
	var vx: float = c.get("vx", 0.0)
	var vy: float = c.get("vy", 0.0)
	if vx == 0.0 and vy == 0.0:
		return
	var p: Vector2 = c.pos
	if vx != 0.0:
		var next_x := Maps.wrap_pos(p + Vector2(vx * R.DT, 0.0))
		if grid.blocked(next_x, CHEST_SIZE):
			c["vx"] = -vx * 0.4
		else:
			p = next_x
			c["vx"] = move_toward(vx, 0.0, 260.0 * R.DT)
	var feet := p.y + CHEST_SIZE.y
	vy = minf(vy + 1380.0 * R.DT, 820.0)
	p.y += vy * R.DT
	if vy < 0.0 and grid.blocked(p, CHEST_SIZE):
		p.y = ceilf((p.y - CHEST_SIZE.y) / Maps.TILE) * Maps.TILE + CHEST_SIZE.y
		vy = 1.0
	elif vy >= 0.0 and grid.landing(p, CHEST_SIZE, feet):
		p.y = floorf((p.y + CHEST_SIZE.y) / Maps.TILE) * Maps.TILE - CHEST_SIZE.y
		vy = 0.0
		c["vx"] = 0.0
	c.vy = vy
	c.pos = Maps.wrap_pos(p)


func _grant_chest_item(f: Dictionary, kind: String, pos: Vector2) -> bool:
	if kind == "bomb_trap":
		Arsenal.spawn_bomb_trap(state, events, pos, f.id)
		return true
	if Arsenal.is_orb(kind):
		Arsenal.activate_orb(state, events, rng, kind, f.id, pos)
		return true
	if Arsenal.is_equipment(kind) or kind == "gem":
		return Arsenal.give_equipment(f, kind)
	# Every arrow pickup grants 2 arrows per REA ArrowTypePickup.
	if not _give(f, kind, kind != "normal"):
		return false
	for _extra in range(1, Arsenal.ARROW_PICKUP_AMOUNT):
		_give(f, kind, kind != "normal")
	return true


func _open_large_chest(c: Dictionary, actor: int) -> void:
	var items: Array = c.get("items", [])
	while items.size() < Arsenal.LARGE_CHEST_ITEMS:
		items.append(Arsenal.roll_loot(rng, state.map, not _pve()))
	events.append({"type": "chest_open", "pos": c.pos, "actor": actor, "kind": items[0], "physical": true})
	var vxs := [-175.0, 0.0, 175.0]
	for idx in Arsenal.LARGE_CHEST_ITEMS:
		var drop := Arsenal.make_chest(c.pos, items[idx], "normal")
		drop.open = true
		drop.vx = vxs[idx]
		drop.vy = -315.0
		drop.delay = LOOT_DELAY
		state.chests.append(drop)


func _pickups() -> void:
	for i in range(state.arrows.size() - 1, -1, -1):
		var a: Dictionary = state.arrows[i]
		if not a.stuck:
			continue
		if a.get("armed", false):
			# Armed bombs can be disarmed by dodge-catching; armed trigger mines transfer ownership!
			for f: Dictionary in state.fighters:
				if not f.alive or f.get("imprisoned", false):
					continue
				var m: Dictionary = motion[f.id]
				if m.dash <= m.get("dash_long", 0) or m.get("catch_delay", 0) > 0:
					continue
				var d := Maps.delta(f.pos, a.pos)
				if absf(d.x) > Arsenal.DODGE_CATCH_HALF.x or absf(d.y) > Arsenal.DODGE_CATCH_HALF.y:
					continue
				if a.kind in ["bomb", "super_bomb"]:
					a.armed = false
					a.fuse = 0
					f.catches += 1
					m.catch_delay = Arsenal.DODGE_CATCH_DELAY
					events.append({"type": "catch", "pos": a.pos, "actor": f.id, "kind": a.kind,
							"target": a.owner})
					if _give(f, a.kind):
						state.arrows.remove_at(i)
					break
				elif a.kind == "trigger" and a.owner != f.id:
					var old_owner: int = a.owner
					a.owner = f.id
					f.catches += 1
					m.catch_delay = Arsenal.DODGE_CATCH_DELAY
					events.append({"type": "catch", "pos": a.pos, "actor": f.id, "kind": "trigger",
							"target": old_owner})
					break
			continue
		if a.age < 0.075:
			continue
		for f: Dictionary in state.fighters:
			if not f.alive or f.get("imprisoned", false):
				continue
			var d := Maps.delta(f.pos, a.pos)
			if absf(d.x) <= 43.0 and absf(d.y) <= 53.0 and grid.clear_line(f.pos, a.pos) and _give(f, a.kind):
				state.arrows.remove_at(i)
				events.append({"type": "pickup", "pos": a.pos, "actor": f.id, "kind": a.kind})
				break
	var has_v := not variants.is_empty()
	for i in range(state.chests.size() - 1, -1, -1):
		var c: Dictionary = state.chests[i]
		_move_loot(c)
		var ctype: String = c.get("chest_type", "normal")
		if has_v and Variants.is_active(variants, "BottomlessTreasure"):
			ctype = "bottomless"
		elif has_v and Variants.is_active(variants, "AlwaysBigTreasure") and not c.get("open", false):
			ctype = "large"
		# Bottomless chest re-arms periodically after dispensing an item.
		if ctype == "bottomless" and c.get("rearm", 0) > 0:
			c.rearm -= 1
			if c.rearm == 0:
				c.open = false
				c.kind = Arsenal.roll_loot(rng, state.map, not _pve())
				events.append({"type": "chest_spawn", "actor": -1, "pos": c.pos, "kind": c.kind})
			continue
		# AutoOpen chest opens itself automatically after its timer elapses.
		if ctype == "auto_open" and not c.get("open", false):
			var timer: int = c.get("auto_timer", Arsenal.AUTO_OPEN_TICKS) - 1
			c["auto_timer"] = timer
			if timer <= 0:
				if c.kind == "bomb_trap" or (has_v and Variants.is_active(variants, "BombChests")):
					state.chests.remove_at(i)
					Arsenal.spawn_bomb_trap(state, events, c.pos, -1)
					continue
				c.open = true
				c.vy = -285.0
				c.delay = LOOT_DELAY
				events.append({"type": "chest_open", "pos": c.pos, "actor": -1, "kind": c.kind, "physical": true})
				continue
		if c.get("delay", 0) > 0:
			c.delay -= 1
			if c.delay > 0:
				continue
		for f: Dictionary in state.fighters:
			if not f.alive or f.get("imprisoned", false):
				continue
			var d := Maps.delta(f.pos, c.pos)
			if absf(d.x) > R.CHEST_REACH.x or absf(d.y) > R.CHEST_REACH.y or not grid.clear_line(f.pos, c.pos):
				continue
			# Bomb trap (or BombChests variant) ignites immediately on opening!
			if c.kind == "bomb_trap" or (has_v and Variants.is_active(variants, "BombChests")):
				if ctype == "bottomless":
					c.open = true
					c.rearm = Arsenal.BOTTOMLESS_COOLDOWN
					Arsenal.spawn_bomb_trap(state, events, c.pos, f.id)
				else:
					state.chests.remove_at(i)
					Arsenal.spawn_bomb_trap(state, events, c.pos, f.id)
				break
			# Large chest (or AlwaysBigTreasure variant) spits 3 items in a fan arc!
			if ctype == "large" and not c.get("open", false):
				state.chests.remove_at(i)
				_open_large_chest(c, f.id)
				break
			if _physical_loot() and not c.get("open", false):
				c.open = true
				c.vy = -285.0
				c.delay = LOOT_DELAY
				events.append({"type": "chest_open", "pos": c.pos, "actor": f.id, "kind": c.kind, "physical": true})
				break
			if not _grant_chest_item(f, c.kind, c.pos):
				continue
			if ctype == "bottomless":
				c.open = true
				c.rearm = Arsenal.BOTTOMLESS_COOLDOWN
				events.append({"type": "chest_open", "pos": c.pos, "actor": f.id, "kind": c.kind})
				break
			state.chests.remove_at(i)
			if c.get("open", false):
				events.append({"type": "pickup", "pos": c.pos, "actor": f.id, "kind": c.kind, "chest": true})
			else:
				events.append({"type": "chest_open", "pos": c.pos, "actor": f.id, "kind": c.kind})
			break
