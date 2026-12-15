extends RefCounted

## Deterministic arena. Its public state consists of plain display values only.
## Inputs are sampled together. Events are valid until the next step.
const R = preload("res://sim/rules.gd")
const Maps = preload("res://sim/maps.gd")
const Motion = preload("res://sim/motion.gd")
const Combat = preload("res://sim/combat.gd")
const Arsenal = preload("res://sim/arsenal.gd")
const Gimmicks = preload("res://sim/gimmicks.gd")
const Campaign = preload("res://sim/campaign.gd")
const Bot = preload("res://sim/bot.gd")
const HEROES = R.HEROES
const DT = R.DT
const DEFAULT_ROSTER := ["mizu", "storm", "kazan", "nyx"]

var state: Dictionary = {}
var events: Array = []

var _rng := RandomNumberGenerator.new()
var _map: Maps
var _movement: Motion
var _combat: Combat
var _gimmicks: Gimmicks
var _campaign: Campaign
var _seed := 1
var _runtime: Array = []
var _brains: Array = []
var _phase_ticks := 0
var _chest_ticks := 0
## Chests still allowed this round. Negative means no limit.
var _chests_left := -1
## Ticks left before the last archer standing takes the round. -1 when idle.
var _last_stand := -1
## Layouts the chosen arena deals, one per round.
var _levels: Array = []
## Cracked cells already stepped on, with the ticks left before they give way.
var _fuses := {}


func setup(config: Dictionary) -> void:
	var humans := clampi(config.get("humans", 1), 0, 4)
	var count := clampi(humans + maxi(0, config.get("bots", 3)), maxi(2, humans), 4)
	var map_id: String = config.get("map", "moss")
	var mode: String = config.get("mode", "versus")
	var difficulty: String = config.get("difficulty", "normal")
	var target: int = config.get("target", 5)
	var seed_value: int = config.get("seed", 1)
	var roster: Array = config.get("characters", DEFAULT_ROSTER)
	_campaign = null
	if mode in ["campaign", "dark_world"]:
		humans = maxi(1, humans)
		count = humans
	_rng.seed = seed_value
	_seed = seed_value
	if not Maps.ARENAS.has(map_id) and not Maps.LAYOUTS.has(map_id):
		map_id = "moss"
	_levels = Maps.levels(map_id)
	_map = Maps.new(_levels[0])
	events.clear()
	_brains.clear()
	_runtime.clear()
	_gimmicks = Gimmicks.new(_map, events)
	state = {
		"map": map_id, "level": _map.level, "broken": 0, "mode": mode if mode in ["versus", "headhunter", "last", "campaign", "dark_world"] else "versus",
		"phase": "countdown", "remaining": 0.0,
		"target": target if target in [3, 5, 7] else 5, "tick": 0, "round": 0, "winner": -1,
		"platforms": _map.blocks, "fighters": [], "arrows": [], "chests": [], "echoes": [],
		"gimmicks": _gimmicks.data, "procedural_seed": 0,
	}
	Arsenal.reset_world(state)
	if mode in ["campaign", "dark_world"]:
		_campaign = Campaign.new(state, _map, events, config)
	_movement = Motion.new(_map, events, _gimmicks)
	_combat = Combat.new(state, events, _runtime, _map, _rng, _gimmicks)
	for id in count:
		var hero: String = roster[id] if id < roster.size() and HEROES.has(roster[id]) else DEFAULT_ROSTER[id]
		state.fighters.append({"id": id, "hero": hero, "human": id < humans, "kills": 0,
				"score": 0, "catches": 0, "stomps": 0})
		_runtime.append({})
		_brains.append(null if id < humans else Bot.new(_map, difficulty, seed_value + 1459 * (id + 1)))
	_round()


func _phase(name: String, ticks: int) -> void:
	state.phase = name
	_phase_ticks = ticks
	state.remaining = ticks * DT


func _round() -> void:
	state.round += 1
	if _campaign:
		_campaign.stage()
		_levels = [state.map]
	_deal()
	state.winner = -1
	state.chests.clear()
	state.echoes.clear()
	state.arrows.clear()
	Arsenal.reset_world(state)
	_chest_ticks = R.FIRST_CHEST
	_last_stand = -1
	_chests_left = state.fighters.size() + R.CHEST_BONUS if state.mode == "versus" else -1
	for f: Dictionary in state.fighters:
		var slot: int = (f.id + state.round - 1) % _map.starts.size()
		_spawn(f, _map.starts[slot] * Maps.TILE)
	if _campaign:
		_wave()
	else:
		_phase("countdown", R.COUNTDOWN)


func _wave() -> void:
	# Keep equipment and damage to the map, not projectiles in flight.
	state.arrows.clear()
	state.echoes.clear()
	for f: Dictionary in state.fighters:
		if not f.alive:
			# A survivor may be standing on the fallen archer's old start.
			# Cycle through the other starts to keep both silhouettes readable.
			for i in _map.starts.size():
				var feet: Vector2 = _map.starts[(f.id + i) % _map.starts.size()] * Maps.TILE
				var center := feet - Vector2(0, R.HALF.y)
				var free := true
				for other: Dictionary in state.fighters:
					if other.alive and Maps.delta(center, other.pos).length_squared() < 10000.0:
						free = false
				if free:
					_spawn(f, feet)
					break
		while f.ammo.size() < 3:
			f.ammo.append("normal")
	_campaign.wave()
	_chest_ticks = R.FIRST_CHEST
	_campaign.supply(events, true)
	_phase("countdown", R.COUNTDOWN)


## Like a tower in the classic arena archers, an arena with several layouts
## opens on a random one (or its signature layout when listed in FIXED_FIRST)
## and never repeats the layout of the round before. Procedural arenas rebuild
## deterministically from match seed + round.
func _deal() -> void:
	_fuses.clear()
	if state.map in Maps.PROCEDURAL_ARENAS:
		_gimmicks.generate_cataclysm(_seed, state.round)
		state.level = _map.level
		state.broken = 0
		state.platforms = _map.blocks
		state.gimmicks = _gimmicks.data
		state.procedural_seed = _seed
		state["procedural_cells"] = Array(_map.cells)
		return
	var next: String = _levels[0]
	if _levels.size() > 1:
		if state.round == 1 and state.map in Maps.FIXED_FIRST:
			next = _levels[0]
		else:
			var choices := _levels.filter(func(id: String) -> bool: return id != state.level or state.round == 1)
			next = choices[_rng.randi_range(0, choices.size() - 1)]
	_map.load_level(next)
	_gimmicks.load_level(next, _seed, state.round)
	state.level = _map.level
	state.broken = 0
	state.platforms = _map.blocks
	state.gimmicks = _gimmicks.data
	state.erase("procedural_cells")


## Cracked ice gives way shortly after an archer first lands on it. Arrows
## stuck in it drop with the shards.
func _crumble() -> void:
	if _map.cracks.is_empty():
		return
	for f: Dictionary in state.fighters:
		if f.alive and f.grounded:
			for cell: Vector2i in _map.under(f.pos, f.half):
				if _map.cells[cell.y * Maps.COLS + cell.x] == Maps.CRACK and not _fuses.has(cell):
					_fuses[cell] = R.CRACK_FUSE
	for cell: Vector2i in _fuses.keys():
		_fuses[cell] -= 1
		if _fuses[cell] > 0:
			continue
		_fuses.erase(cell)
		if not _map.shatter(cell):
			continue
		_gimmicks.register_crack_respawn(cell)
		var area := Rect2(Vector2(cell) * Maps.TILE, Vector2.ONE * Maps.TILE).grow(8.0)
		for a: Dictionary in state.arrows:
			if a.stuck and area.has_point(a.pos):
				a.vel = Vector2(0.0, 1.0)
		state.broken = _map.broken
		state.platforms = _map.blocks
		events.append({"type": "crack", "actor": -1,
				"pos": (Vector2(cell) + Vector2(0.5, 0.5)) * Maps.TILE})


func _spawn(f: Dictionary, feet: Vector2) -> void:
	var center := feet - Vector2(0, R.HALF.y)
	var facing := 1 if center.x < Maps.WIDTH * 0.5 else -1
	f.merge({"pos": center, "vel": Vector2.ZERO, "facing": facing, "aim": Vector2(facing, 0),
			"alive": true, "shield": false, "wings": false, "speed_boots": false, "mirror": false,
			"cloak_alpha": 1.0, "hyper": false, "imprisoned": false,
			"half": R.HALF, "grounded": true, "action": "idle", "anim": 0.0,
			"invuln": R.PROTECTION, "dash_cd": 0.0, "melee_cd": 0.0, "ult_cd": 0.0,
			"respawn": 0.0, "charging": false, "directional": false, "ult_point": center,
			"ammo": ["normal"] if state.mode == "last" else ["normal", "normal", "normal"]}, true)
	_runtime[f.id] = Motion.fresh()
	if not f.human:
		_brains[f.id].reset()


func step(inputs: Array) -> void:
	events.clear()
	if state.phase == "matchover":
		return
	state.tick += 1
	_phase_ticks -= 1
	state.remaining = _phase_ticks * DT
	if state.phase != "playing":
		Arsenal.step_slowmo(state)
		for f: Dictionary in state.fighters:
			f.anim += DT
		if _phase_ticks == 0:
			if state.phase == "roundover":
				_round()
			elif _campaign:
				_phase("playing", _campaign.duration())
			else:
				_phase("playing", R.HUNT_DURATION if state.mode == "headhunter" else R.ROUND_DURATION)
		return

	_respawn()
	var orders: Array = []
	for f: Dictionary in state.fighters:
		var intent: Dictionary = {}
		if f.alive:
			if not f.human:
				intent = _brains[f.id].think(state, f, _runtime[f.id])
			elif f.id < inputs.size() and inputs[f.id] is Dictionary:
				intent = inputs[f.id]
		orders.append(intent)
	_gimmicks.step_pre_motion(state, _combat)
	for f: Dictionary in state.fighters:
		if f.alive:
			_movement.advance(f, _runtime[f.id], orders[f.id])
	_crumble()
	_combat.step()
	_gimmicks.step_post_motion(state, _runtime, _combat)
	_combat.curtain(R.curtain(state.mode, state.phase, state.remaining))
	if state.mode != "last" and _phase_ticks > 0:
		_chest_ticks -= 1
		if _chest_ticks == 0:
			_chest()
			_chest_ticks = R.CHEST_INTERVAL
	if _campaign:
		_resolve_wave()
	else:
		_score()


func _resolve_wave() -> void:
	_campaign.step_reviver(_runtime)
	for id in _campaign.threats():
		_combat.hazard(state.fighters[id])
	if state.monsters.is_empty():
		if state.wave < state.waves:
			_wave()
		else:
			state.cleared = _campaign.is_final_stage()
			_finish(state.cleared)
	elif _phase_ticks <= 0 or not _campaign.can_continue(_runtime):
		_phase("matchover", 0)


func _respawn() -> void:
	for f: Dictionary in state.fighters:
		if f.alive:
			continue
		f.anim += DT
		if state.mode != "headhunter" and (not _campaign or f.respawn <= 0.0):
			continue
		var m: Dictionary = _runtime[f.id]
		m.respawn = maxi(0, m.respawn - 1)
		f.respawn = m.respawn * DT
		if m.respawn > 0:
			continue
		var best := Vector2.ZERO
		var best_distance := 0.0
		for foot: Vector2 in _map.safe_feet:
			var p := foot - Vector2(0, R.HALF.y)
			var closest := INF
			for other: Dictionary in state.fighters:
				if other.alive:
					closest = minf(closest, Maps.delta(p, other.pos).length_squared())
			if _campaign:
				for mob: Dictionary in state.monsters:
					closest = minf(closest, Maps.delta(p, mob.pos).length_squared())
				# A clear spot now can be in the path of a shot when the
				# protection wears off. Ignore shots expiring before then.
				for shot: Dictionary in state.hazards:
					if shot.life > R.PROTECTION:
						var next := Maps.wrap_pos(shot.pos + shot.vel * R.PROTECTION)
						closest = minf(closest, Maps.delta(p, next).length_squared())
			if closest > best_distance:
				best_distance = closest
				best = foot
		if _campaign or best_distance > 85.0 * 85.0:
			_spawn(f, best)


func _chest() -> void:
	if state.chests.size() >= 3 or _chests_left == 0:
		return
	if _campaign:
		_campaign.supply(events, false)
		return
	var first := _rng.randi_range(0, _map.safe_feet.size() - 1)
	var reach := R.curtain(state.mode, state.phase, state.remaining - R.CURTAIN_CHEST_LEAD)
	for i in _map.safe_feet.size():
		var p := _map.safe_feet[(first + i) % _map.safe_feet.size()] - Vector2(0, 22)
		var open := not R.in_curtain(p.x, R.CHEST_HALF, reach)
		for f: Dictionary in state.fighters:
			if f.alive and Maps.delta(p, f.pos).length_squared() < 10000.0:
				open = false
		for c: Dictionary in state.chests:
			if Maps.delta(p, c.pos).length_squared() < 10000.0:
				open = false
		if open:
			var kind: String = Arsenal.roll_loot(_rng, state.map, true)
			var ctype: String = Arsenal.roll_chest_type(_rng)
			state.chests.append(Arsenal.make_chest(p, kind, ctype))
			_chests_left -= 1 if _chests_left > 0 else 0
			events.append({"type": "chest_spawn", "actor": -1, "pos": p, "kind": kind})
			return


func _score() -> void:
	if state.mode == "headhunter":
		if _phase_ticks > 0:
			return
		var best := -1
		for f: Dictionary in state.fighters:
			if f.score > best:
				best = f.score
				state.winner = f.id
			elif f.score == best:
				state.winner = -1
		_finish(true)
		return
	var alive := 0
	var survivor := -1
	for f: Dictionary in state.fighters:
		if f.alive:
			alive += 1
			survivor = f.id
	if alive > 1 and _phase_ticks > 0:
		return
	# A lone survivor waits a moment: an arrow already flying at them may still
	# land, and then both fall and the round is a draw.
	if alive == 1 and _phase_ticks > 0:
		if _last_stand < 0:
			_last_stand = R.LAST_STAND
		_last_stand -= 1
		if _last_stand > 0 and _threatened(survivor):
			return
	state.winner = survivor if alive == 1 else -1
	if state.winner != -1:
		state.fighters[survivor].score += 1
	_finish(state.winner != -1 and state.fighters[survivor].score >= state.target)


## Whether something lethal from a fallen rival is still in play: a flying
## arrow or a delayed echo. Only then the round holds for the last stand.
func _threatened(survivor: int) -> bool:
	for a: Dictionary in state.arrows:
		if (not a.stuck or a.get("armed", false)) and a.owner != survivor:
			return true
	for e: Dictionary in state.echoes:
		if e.owner != survivor:
			return true
	if not state.get("traps", []).is_empty():
		return true
	return false


func _finish(final: bool) -> void:
	_phase("matchover" if final else "roundover", 0 if final else R.ROUND_OVER)
	events.append({"type": "victory" if final else "round", "actor": state.winner,
			"pos": Vector2(Maps.WIDTH, Maps.HEIGHT) * 0.5})
