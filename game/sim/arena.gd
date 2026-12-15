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
const Variants = preload("res://sim/variants.gd")
const Awards = preload("res://sim/awards.gd")
const Trials = preload("res://sim/trials.gd")
const Bot = preload("res://sim/bot.gd")
const HEROES = R.HEROES
const DT = R.DT
const DEFAULT_ROSTER := ["mizu", "storm", "kazan", "nyx"]
const VALID_MODES := ["versus", "last", "headhunter", "team_deathmatch", "warlord", "campaign", "dark_world", "trials"]

var state: Dictionary = {}
var events: Array = []
var awards_tracker := Awards.new()

var _rng := RandomNumberGenerator.new()
var _map: Maps
var _movement: Motion
var _combat: Combat
var _gimmicks: Gimmicks
var _campaign: Campaign
var _trials: Trials
var _variants: Dictionary = {}
var _has_variants := false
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
var _shuffled_arrows: Array = []
var _round_symmetrical_loot := ""
var _round_random_arrow := ""
var _portal_ticks := 0
var _team_revive_enabled := false
var _match_length := ""


func setup(config: Dictionary) -> void:
	var humans := clampi(config.get("humans", 1), 0, 4)
	var count := clampi(humans + maxi(0, config.get("bots", 3)), maxi(2, humans), 4)
	var map_id: String = config.get("map", "moss")
	var mode: String = config.get("mode", "versus")
	if mode not in VALID_MODES:
		mode = "versus"
	var difficulty: String = config.get("difficulty", "normal")
	var target: int = config.get("target", 5)
	var seed_value: int = config.get("seed", 1)
	var roster: Array = config.get("characters", DEFAULT_ROSTER)
	_match_length = str(config.get("match_length", ""))
	_campaign = null
	_trials = null
	_variants = Variants.normalize(config.get("variants", {}))
	_has_variants = Variants.count_active(_variants) > 0
	if mode in ["campaign", "dark_world"]:
		humans = maxi(1, humans)
		count = humans
	elif mode == "trials":
		humans = 1
		count = 1
		var t_idx: int = clampi(int(config.get("trial_index", 0)), 0, Trials.CATALOG.size() - 1)
		map_id = Trials.info(t_idx).map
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
	_shuffled_arrows.clear()
	if _has_variants and Variants.is_active(_variants, "ArrowShuffle"):
		var pool := Variants.SPECIAL_ARROWS.duplicate()
		for _i in 2:
			var pick := _rng.randi_range(0, pool.size() - 1)
			_shuffled_arrows.append(pool[pick])
			pool.remove_at(pick)
	var resolved_target := target if target in [1, 3, 4, 5, 7, 8, 10, 16, 20] else 5
	var goal_mode := "rounds"
	if mode == "headhunter":
		if _match_length in R.MATCH_LENGTHS:
			resolved_target = R.headhunter_goal(count, _match_length)
			goal_mode = "points"
		else:
			goal_mode = "timed"
	elif mode in ["versus", "last", "warlord"] and _match_length in R.MATCH_LENGTHS:
		resolved_target = R.versus_goal(count, _match_length)
	elif mode == "team_deathmatch" and _match_length in R.MATCH_LENGTHS:
		resolved_target = maxi(1, roundi(5.0 * float(R.MATCH_LENGTH_MULT.get(_match_length, 1.0))))
	_team_revive_enabled = mode == "team_deathmatch" and (Variants.is_active(_variants, "TeamRevive") or bool(config.get("team_revive", true)))
	state = {
		"map": map_id, "level": _map.level, "broken": 0, "mode": mode,
		"phase": "countdown", "remaining": 0.0, "goal_mode": goal_mode,
		"target": resolved_target, "tick": 0, "round": 0, "winner": -1,
		"platforms": _map.blocks, "fighters": [], "arrows": [], "chests": [], "echoes": [],
		"gimmicks": _gimmicks.data, "procedural_seed": 0,
		"ghosts": [], "revivers": [], "awards": [],
		"variants_count": Variants.count_active(_variants),
		"variants_active": Variants.active_list(_variants),
		"darkness": _has_variants and Variants.is_active(_variants, "AlwaysDark"),
		"lava_y": (Maps.HEIGHT - 44.0) if (_has_variants and Variants.is_active(_variants, "AlwaysLava") and not Variants.is_active(_variants, "NoHazards")) else -1.0,
		"scroll_offset": Vector2.ZERO,
		"world_offset": Vector2(Maps.WIDTH * 0.25, 0.0) if (_has_variants and Variants.is_active(_variants, "OffsetWorld")) else Vector2.ZERO,
		"time_rate": 0.5 if (_has_variants and Variants.is_active(_variants, "SlowTime")) else 1.0,
	}
	Arsenal.reset_world(state)
	if mode == "team_deathmatch":
		state["team_scores"] = [0, 0]
		state["winner_team"] = -1
	if mode in ["campaign", "dark_world"]:
		_campaign = Campaign.new(state, _map, events, config)
	elif mode == "trials":
		var t_idx: int = clampi(int(config.get("trial_index", 0)), 0, Trials.CATALOG.size() - 1)
		var t_save: String = str(config.get("trials_save_path", Trials.TRIALS_FILE))
		_trials = Trials.new(state, _map, events, t_idx, t_save)
	var active_v := _variants if _has_variants else {}
	_movement = Motion.new(_map, events, _gimmicks, active_v)
	_combat = Combat.new(state, events, _runtime, _map, _rng, _gimmicks, active_v)
	var teams := _resolve_teams(config.get("teams", []), count, mode)
	for id in count:
		var hero: String = roster[id] if id < roster.size() and HEROES.has(roster[id]) else DEFAULT_ROSTER[id]
		var fighter := {"id": id, "hero": hero, "human": id < humans, "kills": 0,
				"score": 0, "catches": 0, "stomps": 0, "team": teams[id]}
		state.fighters.append(fighter)
		_runtime.append({})
		_brains.append(null if id < humans else Bot.new(_map, difficulty, seed_value + 1459 * (id + 1)))
	awards_tracker.reset(count)
	_round()


static func _resolve_teams(raw: Variant, count: int, mode: String) -> Array[int]:
	var teams: Array[int] = []
	for i in count:
		if mode != "team_deathmatch":
			teams.append(-1)
		elif raw is Array and i < raw.size():
			teams.append(1 if int(raw[i]) == 1 else 0)
		else:
			teams.append(i % 2)
	if mode == "team_deathmatch" and count >= 2:
		var has0 := 0 in teams
		var has1 := 1 in teams
		if not has0:
			teams[0] = 0
		elif not has1:
			teams[count - 1] = 1
	return teams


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
	if state.has("winner_team"):
		state.winner_team = -1
	state.chests.clear()
	state.echoes.clear()
	state.arrows.clear()
	Arsenal.reset_world(state)
	if _has_variants and Variants.is_active(_variants, "SlowTime"):
		state["time_rate"] = 0.5
		state.orbs["time"] = 999.0
		state.orbs["time_rate"] = Arsenal.TIME_ORB_RATE
	if _has_variants and Variants.is_active(_variants, "AlwaysDark"):
		state.orbs["dark"] = 999.0
	if _has_variants and Variants.is_active(_variants, "AlwaysScrolling"):
		state.orbs["space"] = 999.0
	state.ghosts.clear()
	state.revivers.clear()
	_chest_ticks = R.FIRST_CHEST
	_last_stand = -1
	_portal_ticks = 420
	_round_symmetrical_loot = ""
	_round_random_arrow = ""
	if _has_variants:
		if Variants.is_active(_variants, "StartWithRandomArrows"):
			_round_random_arrow = Variants.SPECIAL_ARROWS[_rng.randi_range(0, Variants.SPECIAL_ARROWS.size() - 1)]
		if Variants.is_active(_variants, "SymmetricalTreasure"):
			var pool := _chest_pool()
			if not pool.is_empty():
				_round_symmetrical_loot = pool[_rng.randi_range(0, pool.size() - 1)]
		if Variants.is_active(_variants, "MaxTreasure"):
			_chest_ticks = 60
	_chests_left = state.fighters.size() + R.CHEST_BONUS if state.mode in ["versus", "team_deathmatch", "warlord"] else -1
	if _has_variants and (Variants.is_active(_variants, "MaxTreasure") or Variants.is_active(_variants, "BottomlessTreasure")):
		_chests_left = -1
	var team_slots := [0, 0]
	for f: Dictionary in state.fighters:
		var slot: int = (f.id + state.round - 1) % _map.starts.size()
		if state.mode == "team_deathmatch":
			var side: int = (f.team + state.round - 1) % 2
			slot = (side + team_slots[f.team] * 2) % _map.starts.size()
			team_slots[f.team] += 1
		_spawn(f, _map.starts[slot] * Maps.TILE)
	if _has_variants and Variants.is_active(_variants, "TreasureDraft") and state.mode not in ["campaign", "dark_world", "trials"]:
		var draft_pool := _chest_pool()
		if not draft_pool.is_empty():
			for f: Dictionary in state.fighters:
				var draft_item: String = draft_pool[_rng.randi_range(0, draft_pool.size() - 1)]
				_combat._give(f, draft_item, true)
	if state.mode == "warlord":
		_setup_chalice()
	if _campaign:
		_wave()
	elif _trials:
		_trials.setup_stage(state.fighters[0])
		_phase("countdown", Trials.TRIAL_COUNTDOWN)
	else:
		_phase("countdown", R.COUNTDOWN)


func _setup_chalice() -> void:
	var best := Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.5)
	var best_d := INF
	var center := Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.5)
	var lava_y: float = float(state.get("lava_y", -1.0))
	if _gimmicks != null and _gimmicks.data.lava.active:
		lava_y = minf(lava_y, float(_gimmicks.data.lava.min_y)) if lava_y > 0.0 else float(_gimmicks.data.lava.min_y)
	# First pass: prefer safe, open ground clear of dynamic solid blocks and lava.
	for foot: Vector2 in _map.safe_feet:
		var p := Maps.wrap_pos(foot - Vector2(0, 26.0))
		if _map.blocked(p, R.HALF):
			continue
		if _gimmicks != null and _gimmicks.blocked_dynamic(p, R.HALF):
			continue
		if lava_y > 0.0 and p.y + R.HALF.y >= lava_y - 16.0:
			continue
		var d := Maps.delta(p, center).length_squared()
		if d < best_d:
			best_d = d
			best = p
	# Fallback pass: any non-solid safe foot.
	if best_d == INF:
		for foot: Vector2 in _map.safe_feet:
			var p := Maps.wrap_pos(foot - Vector2(0, 26.0))
			if _map.blocked(p, R.HALF):
				continue
			var d := Maps.delta(p, center).length_squared()
			if d < best_d:
				best_d = d
				best = p
	state["chalice"] = {"pos": best, "holder": -1, "progress": 0.0, "ghosts": []}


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
	if _map.cracks.is_empty() or (_has_variants and Variants.is_active(_variants, "NoHazards")):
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
	var ammo: Array = []
	if _has_variants and state.mode not in ["campaign", "dark_world", "trials"]:
		var count := Variants.starting_ammo_count(_variants, state.mode, f.id)
		var kind := Variants.starting_arrow_kind(_variants, f.id, _round_random_arrow)
		for _i in count:
			ammo.append(kind)
	else:
		ammo = ["normal"] if state.mode == "last" else ["normal", "normal", "normal"]
	var shield := _has_variants and Variants.is_active(_variants, "StartWithShields", f.id)
	var wings := _has_variants and Variants.is_active(_variants, "StartWithWings", f.id)
	var speed_boots := _has_variants and Variants.is_active(_variants, "StartWithSpeedBoots", f.id)
	var invisible := _has_variants and Variants.is_active(_variants, "StartInvisible", f.id)
	var stealth := _has_variants and Variants.is_active(_variants, "StealthArchers", f.id)
	var big_head := _has_variants and Variants.is_active(_variants, "BigHeads", f.id)
	var hp := 2 if (_has_variants and Variants.is_active(_variants, "GunnStyle")) else 1
	# Autobalance when variants are active (and not disabled by NoAutobalance).
	if _has_variants and state.round > 1 and state.mode not in ["campaign", "dark_world", "trials"] \
			and not Variants.is_active(_variants, "NoAutobalance"):
		var max_score := 0
		for other: Dictionary in state.fighters:
			max_score = maxi(max_score, other.score)
		var deficit: int = max_score - f.score
		if deficit >= 1 and ammo.size() < Variants.quiver_limit(_variants, f.id):
			ammo.append("normal")
		if deficit >= 2 and not Variants.is_active(_variants, "WeakAutobalance"):
			shield = true
	f.merge({"pos": center, "vel": Vector2.ZERO, "facing": facing, "aim": Vector2(facing, 0),
			"alive": true, "shield": shield, "wings": wings, "speed_boots": speed_boots,
			"mirror": invisible, "invisible": invisible, "stealth": stealth, "big_head": big_head, "hp": hp,
			"cloak_alpha": Arsenal.MIRROR_BASE_ALPHA if invisible else 1.0,
			"hyper": false, "imprisoned": false,
			"half": R.HALF, "grounded": true, "action": "idle", "anim": 0.0,
			"invuln": R.PROTECTION, "dash_cd": 0.0, "melee_cd": 0.0, "ult_cd": 0.0,
			"respawn": 0.0, "charging": false, "directional": false, "ult_point": center,
			"ammo": ammo}, true)
	_runtime[f.id] = Motion.fresh()
	if not f.human and _brains[f.id] != null:
		_brains[f.id].reset()


func step(inputs: Array) -> void:
	events.clear()
	if state.phase == "matchover":
		return
	state.tick += 1
	var no_limit: bool = _has_variants and Variants.is_active(_variants, "NoTimeLimit") and state.mode not in ["campaign", "dark_world", "trials"]
	if not (no_limit and state.phase == "playing"):
		_phase_ticks -= 1
	state.remaining = maxf(0.0, _phase_ticks * DT)
	if state.phase != "playing":
		Arsenal.step_slowmo(state)
		for f: Dictionary in state.fighters:
			f.anim += DT
		if _phase_ticks <= 0:
			if state.phase == "roundover":
				_round()
			elif _campaign:
				_phase("playing", _campaign.duration())
			elif _trials:
				_phase("playing", 600 * R.HZ)
			else:
				var dur := R.HUNT_DURATION if state.mode == "headhunter" else R.ROUND_DURATION
				if _has_variants and Variants.is_active(_variants, "SuddenDeath"):
					dur = int(R.CURTAIN_TIME * R.HZ)
				_phase("playing", dur)
		return

	_respawn()
	var orders: Array = []
	for f: Dictionary in state.fighters:
		var intent: Dictionary = {}
		if f.alive:
			if not f.human and _brains[f.id] != null:
				intent = _brains[f.id].think(state, f, _runtime[f.id])
			elif f.id < inputs.size() and inputs[f.id] is Dictionary:
				intent = inputs[f.id]
		else:
			if f.human and f.id < inputs.size() and inputs[f.id] is Dictionary:
				intent = inputs[f.id]
			if _has_variants and Variants.is_active(_variants, "TriggerCorpses", f.id) \
					and (intent.get("shoot", false) or intent.get("shoot_held", false)):
				_combat.detonate_corpse(f)
		orders.append(intent)
	var no_hazards: bool = (_has_variants and Variants.is_active(_variants, "NoHazards")) or state.mode == "trials"
	if not no_hazards:
		_gimmicks.step_pre_motion(state, _combat)
	for f: Dictionary in state.fighters:
		if f.alive:
			_movement.advance(f, _runtime[f.id], orders[f.id])
	_crumble()
	_combat.step()
	var trials_done := _trials != null and _trials.step(_runtime)
	if not no_hazards:
		_gimmicks.step_post_motion(state, _runtime, _combat)
	if _has_variants:
		_step_arena_variants(orders)
	_combat.curtain(R.curtain(state.mode, state.phase, state.remaining, no_limit))
	if state.mode == "team_deathmatch" and _team_revive_enabled:
		_step_revivers()
	if state.mode == "warlord":
		_step_warlord()
	var allow_chests: bool = state.mode not in ["last", "trials"] and not (_has_variants and Variants.is_active(_variants, "NoTreasure"))
	if allow_chests and (_phase_ticks > 0 or no_limit):
		_chest_ticks -= 1
		if _chest_ticks <= 0:
			_chest()
			_chest_ticks = 240 if (_has_variants and Variants.is_active(_variants, "MaxTreasure")) else R.CHEST_INTERVAL
	if _campaign:
		_resolve_wave()
	elif _trials:
		if trials_done:
			_finish(true)
		elif not state.fighters[0].alive:
			# Never softlock a trial if the archer falls: cleanly restart the attempt.
			state.round = maxi(0, state.round - 1)
			_phase("roundover", 36)
	else:
		awards_tracker.observe(state, events, _runtime)
		_score()


func _step_arena_variants(orders: Array) -> void:
	if state.has("orbs"):
		if Variants.is_active(_variants, "SlowTime"):
			state.orbs.time = maxf(float(state.orbs.time), 1.0)
			state.orbs.time_rate = Arsenal.TIME_ORB_RATE
		if Variants.is_active(_variants, "AlwaysDark"):
			state.orbs.dark = maxf(float(state.orbs.dark), 1.0)
		if Variants.is_active(_variants, "AlwaysScrolling"):
			state.orbs.space = maxf(float(state.orbs.space), 1.0)
	if state.lava_y > 0.0:
		for f: Dictionary in state.fighters:
			if f.alive and f.pos.y + f.half.y >= state.lava_y:
				_combat._kill(f, -1, "lava")
	if Variants.is_active(_variants, "AlwaysScrolling"):
		state.scroll_offset = Vector2(fposmod(state.scroll_offset.x + 65.0 * DT, Maps.WIDTH), 0.0)
	# ReturnAsGhosts: dead fighters return once per death as controllable PlayerGhosts.
	for f: Dictionary in state.fighters:
		if not f.alive and Variants.is_active(_variants, "ReturnAsGhosts", f.id):
			var rm: Dictionary = _runtime[f.id]
			if rm.get("ghost_spawned", false):
				continue
			if f.anim >= 0.65:
				rm["ghost_spawned"] = true
				state.ghosts.append({"owner": f.id, "pos": f.pos, "vel": Vector2.ZERO, "radius": 18.0, "kind": "player_ghost"})
	# DarkPortals: spawn hostile ghost spirit periodically.
	if Variants.is_active(_variants, "DarkPortals"):
		_portal_ticks -= 1
		if _portal_ticks <= 0 and state.ghosts.size() < 3:
			_portal_ticks = 480
			var p := Vector2(Maps.WIDTH * 0.5, 160.0)
			state.ghosts.append({"owner": -1, "pos": p, "vel": Vector2.ZERO, "radius": 18.0, "kind": "portal_wisp"})
	_step_ghosts(orders)


func _step_ghosts(orders: Array) -> void:
	for i in range(state.ghosts.size() - 1, -1, -1):
		var g: Dictionary = state.ghosts[i]
		var dir := Vector2.ZERO
		if g.owner >= 0 and g.owner < state.fighters.size():
			var owner_f: Dictionary = state.fighters[g.owner]
			if owner_f.alive:
				state.ghosts.remove_at(i)
				continue
			if owner_f.human and g.owner < orders.size():
				dir = R.direction(orders[g.owner], "move")
			else:
				dir = _nearest_living_dir(g.pos, g.owner)
		else:
			dir = _nearest_living_dir(g.pos, -1)
		g.vel = g.vel.move_toward(dir * 260.0, 900.0 * DT)
		g.pos = Maps.wrap_pos(g.pos + g.vel * DT)
		# Arrows banish ghosts.
		var banished := false
		for a: Dictionary in state.arrows:
			if not a.stuck and Maps.delta(a.pos, g.pos).length_squared() <= (g.radius + 10.0) * (g.radius + 10.0):
				events.append({"type": "ghost_banish", "actor": a.owner, "pos": g.pos})
				state.ghosts.remove_at(i)
				banished = true
				break
		if banished:
			continue
		# Touching a living rival kills them.
		for f: Dictionary in state.fighters:
			if not f.alive or f.id == g.owner:
				continue
			if g.owner >= 0 and _combat._friendly_blocked(g.owner, f.id):
				continue
			if Maps.delta(g.pos, f.pos).length_squared() <= (g.radius + f.half.x) * (g.radius + f.half.x):
				var m: Dictionary = _runtime[f.id]
				if m.dash <= m.get("dash_long", 0) and not _combat._protected(f, g.owner):
					_combat._kill(f, g.owner, "ghost")
					state.ghosts.remove_at(i)
					break


func _nearest_living_dir(from: Vector2, exclude_id: int) -> Vector2:
	var best := Vector2.ZERO
	var best_sq := INF
	for f: Dictionary in state.fighters:
		if not f.alive or f.id == exclude_id:
			continue
		if exclude_id >= 0 and _combat._same_team(exclude_id, f.id):
			continue
		var d := Maps.delta(from, f.pos)
		var sq := d.length_squared()
		if sq < best_sq and sq > 1.0:
			best_sq = sq
			best = d.normalized()
	return best


func _step_revivers() -> void:
	# Create reviver markers for dead teammates while a living teammate exists.
	for f: Dictionary in state.fighters:
		if f.alive:
			continue
		var has_living_ally := false
		for other: Dictionary in state.fighters:
			if other.alive and other.team == f.team:
				has_living_ally = true
				break
		if not has_living_ally:
			continue
		var found := false
		for rev: Dictionary in state.revivers:
			if rev.id == f.id:
				found = true
				break
		if not found:
			state.revivers.append({
				"id": f.id, "team": f.team, "pos": f.pos, "helper": -1,
				"delay": R.REVIVE_DELAY * DT, "progress": 0.0, "active": false,
			})
	for i in range(state.revivers.size() - 1, -1, -1):
		var rev: Dictionary = state.revivers[i]
		var fallen: Dictionary = state.fighters[rev.id]
		if fallen.alive:
			state.revivers.remove_at(i)
			continue
		if rev.delay > 0.0:
			rev.delay = maxf(0.0, rev.delay - DT)
			rev.active = rev.delay <= 0.0
			rev["helper"] = -1
			continue
		rev.active = true
		var savior_id := -1
		for other: Dictionary in state.fighters:
			if other.alive and other.team == rev.team and other.id != rev.id:
				if Maps.delta(other.pos, rev.pos).length_squared() <= R.REVIVE_RADIUS * R.REVIVE_RADIUS:
					savior_id = other.id
					break
		rev["helper"] = savior_id
		if savior_id >= 0:
			rev.progress = minf(1.0, rev.progress + DT / (R.REVIVE_TIME * DT))
			if rev.progress >= 1.0:
				_complete_revive(fallen, state.fighters[savior_id])
				state.revivers.remove_at(i)
		else:
			rev.progress = maxf(0.0, rev.progress - DT * 0.5)


func _complete_revive(fallen: Dictionary, savior: Dictionary) -> void:
	var feet: Vector2 = fallen.pos + Vector2(0, fallen.get("half", R.HALF).y)
	var center := Maps.wrap_pos(feet - Vector2(0, R.HALF.y))
	if _map.blocked(center, R.HALF) or (_gimmicks != null and _gimmicks.blocked_dynamic(center, R.HALF)):
		feet = savior.pos + Vector2(0, savior.get("half", R.HALF).y)
	_spawn(fallen, feet)
	# Banish any PlayerGhost belonging to the newly revived fighter immediately.
	for gi in range(state.ghosts.size() - 1, -1, -1):
		if state.ghosts[gi].get("owner", -1) == fallen.id:
			state.ghosts.remove_at(gi)
	fallen.invuln = 0.5
	fallen.ammo = ["normal", "normal"]
	_runtime[fallen.id].frozen = R.REVIVE_FROZEN
	savior.invuln = maxf(savior.invuln, 1.0)
	# ShockCircle: repel enemies and sever enemy arrows within 160 px.
	for other: Dictionary in state.fighters:
		if other.alive and other.team != fallen.team:
			var d := Maps.delta(fallen.pos, other.pos)
			if d.length_squared() <= R.SHOCK_RADIUS * R.SHOCK_RADIUS:
				var push := d.normalized() if d.length_squared() > 1.0 else Vector2.UP
				other.vel = push * 680.0
	for a: Dictionary in state.arrows:
		if not a.stuck and a.owner >= 0 and a.owner < state.fighters.size() and state.fighters[a.owner].team != fallen.team:
			if Maps.delta(fallen.pos, a.pos).length_squared() <= R.SHOCK_RADIUS * R.SHOCK_RADIUS:
				_combat._drop(a, signf(a.vel.x) * -120.0)
	events.append({"type": "revive", "actor": savior.id, "target": fallen.id,
			"pos": fallen.pos, "radius": R.SHOCK_RADIUS})


func _step_warlord() -> void:
	if not state.has("chalice"):
		return
	var ch: Dictionary = state.chalice
	var inside: Array[int] = []
	for f: Dictionary in state.fighters:
		if f.alive and Maps.delta(f.pos, ch.pos).length_squared() <= R.CHALICE_RADIUS * R.CHALICE_RADIUS:
			inside.append(f.id)
	if inside.size() == 1:
		var holder := inside[0]
		if ch.holder != holder and ch.holder != -1:
			ch.progress = maxf(0.0, ch.progress - DT * 0.6)
		ch.holder = holder
		ch.progress = minf(1.0, ch.progress + R.CHALICE_FILL_RATE * DT)
		if ch.progress >= 0.2 and ch.ghosts.size() < 2:
			var angle: float = ch.ghosts.size() * PI + 0.5
			var gp := Maps.wrap_pos(ch.pos + Vector2.from_angle(angle) * 180.0)
			ch.ghosts.append({"pos": gp, "vel": Vector2.ZERO, "radius": 18.0})
		if ch.progress >= 1.0:
			state.winner = holder
			state.fighters[holder].score += 1
			events.append({"type": "chalice_capture", "actor": holder, "pos": ch.pos})
			_finish(state.fighters[holder].score >= state.target)
			return
	else:
		ch.progress = maxf(0.0, ch.progress - DT * 0.25)
		if ch.progress <= 0.0:
			ch.holder = -1
	# Update ChaliceGhosts defending the altar.
	for i in range(ch.ghosts.size() - 1, -1, -1):
		var g: Dictionary = ch.ghosts[i]
		var target_pos: Vector2 = state.fighters[ch.holder].pos if (ch.holder >= 0 and state.fighters[ch.holder].alive) else ch.pos
		var d := Maps.delta(g.pos, target_pos)
		var dir := d.normalized() if d.length_squared() > 1.0 else Vector2.ZERO
		g.vel = g.vel.move_toward(dir * 210.0, 720.0 * DT)
		g.pos = Maps.wrap_pos(g.pos + g.vel * DT)
		var hit_arrow := false
		for a: Dictionary in state.arrows:
			if not a.stuck and Maps.delta(a.pos, g.pos).length_squared() <= (g.radius + 10.0) * (g.radius + 10.0):
				events.append({"type": "ghost_banish", "actor": a.owner, "pos": g.pos})
				ch.ghosts.remove_at(i)
				hit_arrow = true
				break
		if hit_arrow:
			continue
		if ch.holder >= 0:
			var hf: Dictionary = state.fighters[ch.holder]
			if hf.alive and Maps.delta(g.pos, hf.pos).length_squared() <= (g.radius + hf.half.x) * (g.radius + hf.half.x):
				var hm: Dictionary = _runtime[hf.id]
				if hm.dash <= hm.get("dash_long", 0) and not _combat._protected(hf):
					_combat._kill(hf, -1, "chalice")
					ch.ghosts.remove_at(i)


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


func _chest_pool() -> Array:
	var base := ["normal", "bolt", "bomb"]
	if state.level in Campaign.NAMES:
		base = ["bolt", "bomb", "drill", "shield"]
	if not _has_variants:
		return base
	return Variants.allowed_loot(_variants, base, _shuffled_arrows)


func _chest() -> void:
	var max_on_field := 4 if (_has_variants and Variants.is_active(_variants, "MaxTreasure")) else 3
	if state.chests.size() >= max_on_field or _chests_left == 0:
		return
	if _campaign:
		_campaign.supply(events, false)
		return
	var loot := _chest_pool()
	if loot.is_empty():
		return
	var first := _rng.randi_range(0, _map.safe_feet.size() - 1)
	var no_limit := _has_variants and Variants.is_active(_variants, "NoTimeLimit")
	var reach := R.curtain(state.mode, state.phase, state.remaining - R.CURTAIN_CHEST_LEAD, no_limit)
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
			var kind := ""
			var ctype := ""
			if not _has_variants:
				kind = Arsenal.roll_loot(_rng, state.map, true)
				ctype = Arsenal.roll_chest_type(_rng)
			else:
				kind = _round_symmetrical_loot if not _round_symmetrical_loot.is_empty() else loot[_rng.randi_range(0, loot.size() - 1)]
				if Variants.is_active(_variants, "BombChests"):
					kind = "bomb_trap"
				if Variants.is_active(_variants, "BottomlessTreasure"):
					ctype = "bottomless"
				elif Variants.is_active(_variants, "AlwaysBigTreasure"):
					ctype = "large"
				else:
					ctype = Arsenal.roll_chest_type(_rng)
			var entry: Dictionary = Arsenal.make_chest(p, kind, ctype)
			if _has_variants and Variants.is_active(_variants, "ShowTreasureSpawns"):
				entry["preview"] = true
			state.chests.append(entry)
			_chests_left -= 1 if _chests_left > 0 else 0
			events.append({"type": "chest_spawn", "actor": -1, "pos": p, "kind": kind})
			return


func _score() -> void:
	if state.mode == "headhunter":
		if state.goal_mode == "points":
			for f: Dictionary in state.fighters:
				if f.score >= state.target:
					state.winner = f.id
					_finish(true)
					return
		if _phase_ticks > 0:
			return
		var best := -9999
		for f: Dictionary in state.fighters:
			if f.score > best:
				best = f.score
				state.winner = f.id
			elif f.score == best:
				state.winner = -1
		_finish(true)
		return
	if state.mode == "team_deathmatch":
		var alive_teams := {}
		var last_fighter := -1
		for f: Dictionary in state.fighters:
			if f.alive:
				alive_teams[f.team] = true
				last_fighter = f.id
		if alive_teams.size() > 1 and _phase_ticks > 0:
			return
		if alive_teams.size() == 1 and _phase_ticks > 0:
			if _last_stand < 0:
				_last_stand = R.LAST_STAND
			_last_stand -= 1
			if _last_stand > 0 and _threatened_team(alive_teams.keys()[0]):
				return
		if alive_teams.size() == 1:
			var win_team: int = alive_teams.keys()[0]
			state.winner_team = win_team
			state.winner = last_fighter
			state.team_scores[win_team] += 1
			for f: Dictionary in state.fighters:
				if f.team == win_team:
					f.score = state.team_scores[win_team]
			_finish(state.team_scores[win_team] >= state.target)
		else:
			state.winner_team = -1
			state.winner = -1
			_finish(false)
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
	if _has_variants:
		for f: Dictionary in state.fighters:
			if not f.alive and _runtime[f.id].get("corpse_fuse", -1) > 0:
				return true
	return false


func _threatened_team(team: int) -> bool:
	for a: Dictionary in state.arrows:
		if (not a.stuck or a.get("armed", false)) and a.owner >= 0 and a.owner < state.fighters.size() and state.fighters[a.owner].team != team:
			return true
	for e: Dictionary in state.echoes:
		if e.owner >= 0 and e.owner < state.fighters.size() and state.fighters[e.owner].team != team:
			return true
	if not state.get("traps", []).is_empty():
		return true
	if _has_variants:
		for f: Dictionary in state.fighters:
			if not f.alive and _runtime[f.id].get("corpse_fuse", -1) > 0:
				return true
	return false


func _finish(final: bool) -> void:
	if final and state.mode not in ["campaign", "dark_world", "trials"]:
		state.awards = awards_tracker.evaluate_match(state)
	_phase("matchover" if final else "roundover", 0 if final else R.ROUND_OVER)
	events.append({"type": "victory" if final else "round", "actor": state.winner,
			"pos": Vector2(Maps.WIDTH, Maps.HEIGHT) * 0.5})
