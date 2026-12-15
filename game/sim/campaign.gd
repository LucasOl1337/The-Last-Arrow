extends RefCounted

## The five seals. The roster sets the order of initiative, not invulnerability:
## the team can disrupt the next threat while the first one is winding up.
const Maps := preload("res://sim/maps.gd")
const R := preload("res://sim/rules.gd")
const Swarm := preload("res://sim/swarm.gd")
const NAMES := {"rift1":"Ponte da Fenda", "rift2":"Portões Gêmeos", "rift3":"Escada das Copas",
		"rift4":"Véu das Águas", "rift5":"Coroa de Geada"}
const THEMES := {"rift1":"moss", "rift2":"totem", "rift3":"canopy", "rift4":"falls", "rift5":"ice"}
## Each group is [solo, reinforcements for players 2/3/4, Hardcore, focal
## point in tiles, first supply]. The leader challenges a visible lane;
## its escorts take the focal route if it is free, then cover the flanks.
const ENCOUNTERS := [
	# Bridge: a shooting lane, a pincer below the bridge, a first charge.
	[["ww", "www", "w", Vector2(16, 6), "bomb"],
	 ["www", "www", "w", Vector2(16, 10), "drill"],
	 ["rw", "wwr", "w", Vector2(16, 6), "shield"]],
	# Gates: bait the rams into the jambs, then open a line to the seer.
	[["rr", "wrw", "w", Vector2(16, 12), "drill"],
	 ["sww", "www", "w", Vector2(16, 4), "bolt"],
	 ["rsw", "wwr", "r", Vector2(16, 10), "bomb"]],
	# Canopy: cover the climb, rush down the trunk, snipe from the crown.
	[["sww", "wsw", "s", Vector2(21, 3), "bolt"],
	 ["wrww", "wrw", "w", Vector2(10, 12), "bomb"],
	 ["rsws", "wwr", "w", Vector2(14, 5), "drill"]],
	# Falls: cross the open centre, split the flanks, break the siege.
	[["rwrw", "wrw", "w", Vector2(16, 7), "shield"],
	 ["swrw", "wsw", "s", Vector2(6, 8), "drill"],
	 ["rswrs", "wrw", "w", Vector2(26, 8), "bolt"]],
	# Ice: long crossing shots, joust on the ice, then a clean boss read.
	[["swwsw", "wsw", "r", Vector2(16, 6), "bolt"],
	 ["rwrws", "wrw", "w", Vector2(16, 14), "bomb"],
	 ["q", "www", "w", Vector2(16, 8), "shield"]],
]
const TYPES := {"w":"wisp", "r":"ram", "s":"seer", "q":"queen"}
var state: Dictionary
var grid: Maps
var swarm: Swarm


func _init(view: Dictionary, map: Maps, events: Array, config: Dictionary) -> void:
	state = view
	grid = map
	state.merge({"hardcore":config.get("hardcore", false), "wave":0, "waves":3,
			"monsters":[], "hazards":[], "cleared":false, "lives":0, "stage_name":""})
	state.round = clampi(config.get("stage", 1), 1, ENCOUNTERS.size()) - 1
	swarm = Swarm.new(state, grid, events, state.hardcore)


func stage() -> void:
	state.map = "rift%d" % state.round
	state.stage_name = NAMES[state.map]
	state.wave = 0
	state.lives = 0 if state.hardcore else 2 + state.fighters.size()


func wave() -> void:
	state.wave += 1
	state.hazards.clear()
	var plan: Array = ENCOUNTERS[state.round - 1][state.wave - 1]
	var allies: int = state.fighters.size() - 1
	var roster: String = plan[0] + plan[1].left(allies)
	if state.hardcore:
		roster += plan[2]
	var assigned := {}
	var pairs: bool = allies >= 1 and state.round > 1 and roster[0] != "q"
	var beat := 1.725 if state.hardcore else 1.875
	if state.round == 1 and state.wave == 1:
		beat += 0.45
	elif pairs:
		beat = 1.35 if state.hardcore else 1.48
	for code in roster:
		var hp := 2 if code == "r" else 1
		if code == "q":
			hp = 10 + 4 * allies + (4 if state.hardcore else 0)
		elif state.hardcore and code != "w":
			hp += 1
		var index: int = state.monsters.size()
		var rear := pairs and index >= 2
		var focus: Vector2 = plan[3] * Maps.TILE
		if rear:
			# A second approach from across the arena, not a queue of
			# reinforcements behind the same breakable gate.
			focus = Maps.wrap_pos(focus + Vector2(Maps.WIDTH * 0.5, 0))
		var p := _portal(code, focus, assigned)
		swarm.spawn(TYPES[code], p, hp)
		var mob: Dictionary = state.monsters.back()
		mob.cd = beat
		if code != "q":
			# The first volley can hit the vanguard. In co-op the other
			# portals then open in pairs while the front is engaged.
			mob.spawn = 0.24 if not rear else 1.10 + 0.46 * floori(index / 2.0)
			# One immediate target per archer, then a second beat to turn
			# and spend the opening supply before the countdown returns.
			if state.round == 1 and state.wave == 1 and index > allies:
				mob.spawn = 1.8
		if pairs:
			beat += 0.32 if index % 2 == 0 else 0.60
		else:
			beat += 0.47 if state.hardcore else 0.60


## Prefer a visible first shot for each archer, then fill the stage's focal
## route. Distances wrap; the nearest actual player matters, not their slot.
func _portal(code: String, focus: Vector2, assigned: Dictionary) -> Vector2:
	var best := Vector2.ZERO
	var score := -INF
	var target := -1
	var boss := code == "q"
	var radius := 46 if boss else 30
	for row in range(2, Maps.ROWS - 1, 2):
		for col in range(1, Maps.COLS, 2):
			var p := Vector2(col, row) * Maps.TILE
			if grid.blocked(p, Vector2.ONE * radius):
				continue
			var nearest := INF
			var hero: Dictionary
			for f: Dictionary in state.fighters:
				var d := Maps.delta(p, f.pos).length()
				if d < nearest:
					nearest = d
					hero = f
			var gap := INF
			for m: Dictionary in state.monsters:
				gap = minf(gap, Maps.delta(p, m.pos).length())
			var value := -absf(nearest - (410 if code == "s" else 335))
			value -= 12.0 * maxf(0, (330 if boss else 245) - nearest)
			value -= 9.0 * maxf(0, 195 - gap)
			value -= Maps.delta(p, focus).length() * (1.5 if boss else 0.45)
			if not boss:
				value -= 350.0 * assigned.get(hero.id, 0)
				if nearest < 440 and grid.clear_line(p, hero.pos):
					value += 290.0 if state.monsters.is_empty() else 95.0
					# The bridge teaches a level shot before the player has to
					# aim diagonally. A ram also needs room to line up its run.
					if state.round == 1 or code == "r":
						value += maxf(0, 170.0 - absf(Maps.delta(p, hero.pos).y))
			if value > score:
				score = value
				best = p
				target = hero.id
	assigned[target] = assigned.get(target, 0) + 1
	return best


## Rotate the first choice of kit. Place it about one jump away, on a
## clear approach rather than directly under an archer or behind a wall.
## In a large party a second cache covers the opposite side of the group.
func supply(events: Array, opening: bool) -> void:
	var plan: Array = ENCOUNTERS[state.round - 1][state.wave - 1]
	var count: int = state.fighters.size()
	var offset: int = (state.wave - 1) % count
	var kit: String = plan[4]
	if opening:
		# Preserve loose pickups. Leave one slot for this wave's tool even
		# if the players ignored every previous unopened chest.
		if state.chests.size() >= 3:
			for c: Dictionary in state.chests:
				if not c.get("open", false):
					state.chests.erase(c)
					break
		_cache(events, kit, state.fighters[offset])
		if count >= 3:
			_cache(events, "bolt" if kit != "bolt" else "bomb", state.fighters[(offset + 2) % count])
		return
	# Mid-wave deliveries favour the least supplied surviving teammate.
	var recipient := {}
	for f: Dictionary in state.fighters:
		if f.alive and (recipient.is_empty() or f.ammo.size() < recipient.ammo.size()):
			recipient = f
	if recipient.is_empty():
		return
	if kit == "shield" or recipient.shield:
		kit = "bomb" if state.broken == 0 else "bolt"
	elif not state.hardcore and state.lives == 0:
		kit = "shield"
	else:
		kit = "drill" if kit == "bolt" else "bolt"
	_cache(events, kit, recipient)


func _cache(events: Array, kit: String, recipient: Dictionary) -> void:
	if state.chests.size() >= 3:
		return
	var best := Vector2.ZERO
	var score := -INF
	for foot: Vector2 in grid.safe_feet:
		var p := foot - Vector2(0, 22)
		var gap := INF
		for f: Dictionary in state.fighters:
			if f.alive:
				gap = minf(gap, Maps.delta(p, f.pos).length())
		for c: Dictionary in state.chests:
			gap = minf(gap, Maps.delta(p, c.pos).length())
		if gap < 100.0:
			continue
		var value := -absf(Maps.delta(recipient.pos, p).length() - 165.0)
		if grid.clear_line(recipient.pos, p):
			value += 180.0
		for m: Dictionary in state.monsters:
			value -= 2.0 * maxf(0, 150.0 - Maps.delta(p, m.pos).length())
		if value > score:
			score = value
			best = p
	if score > -INF:
		state.chests.append({"pos":best, "kind":kit})
		events.append({"type":"chest_spawn", "actor":-1, "pos":best, "kind":kit})


func duration() -> int:
	var boss: bool = state.round == ENCOUNTERS.size() and state.wave == state.waves
	return R.HZ * ((90 if boss else 60) if state.hardcore else (120 if boss else 80))


func threats() -> Array[int]:
	for i in range(state.monsters.size() - 1, -1, -1):
		if state.monsters[i].hp <= 0:
			state.monsters.remove_at(i)
	if state.monsters.is_empty():
		state.hazards.clear()
		return []
	return swarm.step()


## Spend at most one shared life per fall. A wave clear brings everyone
## back even if there are no lives left; only a full wipe ends the run.
func can_continue(runtime: Array) -> bool:
	var active := false
	for f: Dictionary in state.fighters:
		if f.alive or f.respawn > 0.0:
			active = true
		elif state.lives > 0:
			state.lives -= 1
			runtime[f.id].respawn = R.RESPAWN
			f.respawn = R.RESPAWN * R.DT
			active = true
	return active
