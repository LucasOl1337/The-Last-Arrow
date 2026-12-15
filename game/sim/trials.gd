extends RefCounted

## Complete catalog and deterministic simulation engine for all 48 Trials
## (Provas de Precisão: 16 towers × 3 tiers), with static/moving/shielded
## pixel-art targets, millisecond stopwatch, 4 medals (Bronze, Ouro, Diamante,
## Mestre), and persistence in `user://trials.json`.

const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")

const TRIALS_FILE := "user://trials.json"
const TRIAL_COUNTDOWN := 72  # 0.60s snappy countdown for instant retries.
const TARGET_RADIUS := 24.0

const MEDAL_RANK := {"": 0, "bronze": 1, "gold": 2, "diamond": 3, "master": 4}
const MEDAL_NAMES := {"": "Nenhuma", "bronze": "Bronze", "gold": "Ouro", "diamond": "Diamante", "master": "Mestre"}
const TIER_NAMES := {1: "Tier I · Iniciante", 2: "Tier II · Veterano", 3: "Tier III · Mestre"}

const TOWER_META := [
	{"theme": "SacredGround", "name": "Ruínas Sagradas", "map": "moss"},
	{"theme": "TwilightSpire", "name": "Torre do Crepúsculo", "map": "totem"},
	{"theme": "Backfire", "name": "Fogo Cruzado", "map": "canopy"},
	{"theme": "Flight", "name": "Voo das Quedas", "map": "falls"},
	{"theme": "Mirage", "name": "Miragem das Raízes", "map": "roots"},
	{"theme": "Thornwood", "name": "Bosque de Espinhos", "map": "canopy"},
	{"theme": "FrostfangKeep", "name": "Forte Presa-Gélida", "map": "ice_hall"},
	{"theme": "KingsCourt", "name": "Corte do Rei", "map": "ice_chapel"},
	{"theme": "SunkenCity", "name": "Cidade Submersa", "map": "falls"},
	{"theme": "Moonstone", "name": "Pedra da Lua", "map": "ice_night"},
	{"theme": "TowerForge", "name": "Forja da Torre", "map": "totem"},
	{"theme": "Ascension", "name": "Ascensão", "map": "ice_wall"},
	{"theme": "TheAmaranth", "name": "O Amaranto", "map": "rift1"},
	{"theme": "Dreadwood", "name": "Bosque Sombrio", "map": "rift3"},
	{"theme": "Darkfang", "name": "Presa Sombria", "map": "ice_cave"},
	{"theme": "Cataclysm", "name": "Cataclismo", "map": "ice_mine"},
]

## All 48 Trials with exact REA timings and starting arrow budgets (from modos_variantes.json).
const CATALOG := [
	# --- Tier 1 (16 trials: 0..15) ---
	{"id": "0-0", "tower": 0, "tier": 1, "arrows": 3, "gold": 7.5, "diamond": 3.0, "dev": 1.7, "switch_timer": 0},
	{"id": "1-0", "tower": 1, "tier": 1, "arrows": 3, "gold": 7.5, "diamond": 2.5, "dev": 1.3, "switch_timer": 0},
	{"id": "2-0", "tower": 2, "tier": 1, "arrows": 3, "gold": 7.5, "diamond": 4.0, "dev": 2.4, "switch_timer": 0},
	{"id": "3-0", "tower": 3, "tier": 1, "arrows": 3, "gold": 7.5, "diamond": 4.0, "dev": 2.1, "switch_timer": 0},
	{"id": "4-0", "tower": 4, "tier": 1, "arrows": 3, "gold": 7.5, "diamond": 3.6, "dev": 2.4, "switch_timer": 0},
	{"id": "5-0", "tower": 5, "tier": 1, "arrows": 3, "gold": 7.5, "diamond": 4.2, "dev": 3.0, "switch_timer": 0},
	{"id": "6-0", "tower": 6, "tier": 1, "arrows": 3, "gold": 7.5, "diamond": 3.0, "dev": 2.6, "switch_timer": 0},
	{"id": "7-0", "tower": 7, "tier": 1, "arrows": 3, "gold": 7.0, "diamond": 3.0, "dev": 2.3, "switch_timer": 100},
	{"id": "8-0", "tower": 8, "tier": 1, "arrows": 2, "gold": 8.0, "diamond": 4.0, "dev": 2.7, "switch_timer": 0},
	{"id": "9-0", "tower": 9, "tier": 1, "arrows": 3, "gold": 8.0, "diamond": 4.6, "dev": 2.8, "switch_timer": 0},
	{"id": "10-0", "tower": 10, "tier": 1, "arrows": 5, "gold": 5.0, "diamond": 2.7, "dev": 1.0, "switch_timer": 0},
	{"id": "11-0", "tower": 11, "tier": 1, "arrows": 0, "gold": 9.0, "diamond": 5.6, "dev": 4.1, "switch_timer": 0},
	{"id": "12-0", "tower": 12, "tier": 1, "arrows": 3, "gold": 6.0, "diamond": 4.0, "dev": 1.85, "switch_timer": 0},
	{"id": "13-0", "tower": 13, "tier": 1, "arrows": 3, "gold": 5.5, "diamond": 3.5, "dev": 1.75, "switch_timer": 0},
	{"id": "14-0", "tower": 14, "tier": 1, "arrows": 4, "gold": 6.0, "diamond": 3.8, "dev": 2.0, "switch_timer": 0},
	{"id": "15-0", "tower": 15, "tier": 1, "arrows": 1, "gold": 5.5, "diamond": 3.5, "dev": 1.7, "switch_timer": 0},

	# --- Tier 2 (16 trials: 16..31) ---
	{"id": "0-1", "tower": 0, "tier": 2, "arrows": 3, "gold": 7.5, "diamond": 3.8, "dev": 2.3, "switch_timer": 0},
	{"id": "1-1", "tower": 1, "tier": 2, "arrows": 3, "gold": 7.5, "diamond": 3.2, "dev": 1.2, "switch_timer": 0},
	{"id": "2-1", "tower": 2, "tier": 2, "arrows": 2, "gold": 7.5, "diamond": 2.8, "dev": 1.9, "switch_timer": 0},
	{"id": "3-1", "tower": 3, "tier": 2, "arrows": 3, "gold": 10.0, "diamond": 5.0, "dev": 4.1, "switch_timer": 0},
	{"id": "4-1", "tower": 4, "tier": 2, "arrows": 0, "gold": 7.5, "diamond": 4.2, "dev": 2.5, "switch_timer": 0},
	{"id": "5-1", "tower": 5, "tier": 2, "arrows": 0, "gold": 7.5, "diamond": 5.0, "dev": 3.0, "switch_timer": 0},
	{"id": "6-1", "tower": 6, "tier": 2, "arrows": 2, "gold": 7.5, "diamond": 4.0, "dev": 2.9, "switch_timer": 0},
	{"id": "7-1", "tower": 7, "tier": 2, "arrows": 3, "gold": 7.5, "diamond": 4.1, "dev": 3.5, "switch_timer": 200},
	{"id": "8-1", "tower": 8, "tier": 2, "arrows": 1, "gold": 10.0, "diamond": 5.5, "dev": 4.1, "switch_timer": 0},
	{"id": "9-1", "tower": 9, "tier": 2, "arrows": 3, "gold": 7.5, "diamond": 3.4, "dev": 2.6, "switch_timer": 0},
	{"id": "10-1", "tower": 10, "tier": 2, "arrows": 2, "gold": 7.0, "diamond": 3.5, "dev": 2.3, "switch_timer": 0},
	{"id": "11-1", "tower": 11, "tier": 2, "arrows": 1, "gold": 7.5, "diamond": 5.2, "dev": 3.3, "switch_timer": 0},
	{"id": "12-1", "tower": 12, "tier": 2, "arrows": 3, "gold": 8.0, "diamond": 5.6, "dev": 2.5, "switch_timer": 0},
	{"id": "13-1", "tower": 13, "tier": 2, "arrows": 3, "gold": 5.8, "diamond": 4.4, "dev": 1.95, "switch_timer": 0},
	{"id": "14-1", "tower": 14, "tier": 2, "arrows": 0, "gold": 6.0, "diamond": 4.4, "dev": 2.55, "switch_timer": 0},
	{"id": "15-1", "tower": 15, "tier": 2, "arrows": 3, "gold": 6.5, "diamond": 4.6, "dev": 2.2, "switch_timer": 0},

	# --- Tier 3 (16 trials: 32..47) ---
	{"id": "0-2", "tower": 0, "tier": 3, "arrows": 3, "gold": 7.5, "diamond": 3.8, "dev": 2.4, "switch_timer": 0},
	{"id": "1-2", "tower": 1, "tier": 3, "arrows": 3, "gold": 7.0, "diamond": 3.6, "dev": 2.2, "switch_timer": 0},
	{"id": "2-2", "tower": 2, "tier": 3, "arrows": 3, "gold": 6.5, "diamond": 4.0, "dev": 3.0, "switch_timer": 0},
	{"id": "3-2", "tower": 3, "tier": 3, "arrows": 3, "gold": 7.5, "diamond": 5.5, "dev": 2.6, "switch_timer": 0},
	{"id": "4-2", "tower": 4, "tier": 3, "arrows": 1, "gold": 7.5, "diamond": 5.5, "dev": 3.3, "switch_timer": 0},
	{"id": "5-2", "tower": 5, "tier": 3, "arrows": 2, "gold": 7.5, "diamond": 5.5, "dev": 3.8, "switch_timer": 0},
	{"id": "6-2", "tower": 6, "tier": 3, "arrows": 2, "gold": 7.5, "diamond": 4.1, "dev": 3.0, "switch_timer": 0},
	{"id": "7-2", "tower": 7, "tier": 3, "arrows": 6, "gold": 9.0, "diamond": 5.0, "dev": 2.6, "switch_timer": 180},
	{"id": "8-2", "tower": 8, "tier": 3, "arrows": 3, "gold": 8.0, "diamond": 4.8, "dev": 3.6, "switch_timer": 0},
	{"id": "9-2", "tower": 9, "tier": 3, "arrows": 1, "gold": 8.0, "diamond": 4.4, "dev": 2.3, "switch_timer": 0},
	{"id": "10-2", "tower": 10, "tier": 3, "arrows": 3, "gold": 4.5, "diamond": 2.4, "dev": 1.8, "switch_timer": 0},
	{"id": "11-2", "tower": 11, "tier": 3, "arrows": 2, "gold": 9.0, "diamond": 5.2, "dev": 4.1, "switch_timer": 0},
	{"id": "12-2", "tower": 12, "tier": 3, "arrows": 3, "gold": 5.0, "diamond": 3.4, "dev": 2.25, "switch_timer": 0},
	{"id": "13-2", "tower": 13, "tier": 3, "arrows": 3, "gold": 9.0, "diamond": 6.0, "dev": 3.5, "switch_timer": 0},
	{"id": "14-2", "tower": 14, "tier": 3, "arrows": 2, "gold": 7.0, "diamond": 4.3, "dev": 2.2, "switch_timer": 0},
	{"id": "15-2", "tower": 15, "tier": 3, "arrows": 1, "gold": 7.0, "diamond": 4.5, "dev": 2.35, "switch_timer": 0},
]

var state: Dictionary
var grid: Maps
var events: Array
var trial_index := 0
var elapsed_ticks := 0
var save_path := TRIALS_FILE


func _init(world: Dictionary, map_data: Maps, log: Array, idx := 0, custom_save_path := TRIALS_FILE) -> void:
	state = world
	grid = map_data
	events = log
	trial_index = clampi(idx, 0, CATALOG.size() - 1)
	save_path = custom_save_path


static func info(idx: int) -> Dictionary:
	var c: Dictionary = CATALOG[clampi(idx, 0, CATALOG.size() - 1)]
	var tm: Dictionary = TOWER_META[c.tower]
	return {
		"index": clampi(idx, 0, CATALOG.size() - 1),
		"id": c.id,
		"tower": c.tower,
		"tier": c.tier,
		"theme": tm.theme,
		"name": "%s %s" % [tm.name, ["I", "II", "III"][c.tier - 1]],
		"tower_name": tm.name,
		"map": tm.map,
		"arrows": c.arrows,
		"gold_sec": c.gold,
		"diamond_sec": c.diamond,
		"dev_sec": c.dev,
		"switch_timer": c.switch_timer,
	}


static func by_tier(tier: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in CATALOG.size():
		if CATALOG[i].tier == tier:
			out.append(info(i))
	return out


static func index_by_id(trial_id: String) -> int:
	for i in CATALOG.size():
		if CATALOG[i].id == trial_id:
			return i
	return 0


static func medal_for_time(idx: int, time_sec: float) -> String:
	var c: Dictionary = CATALOG[clampi(idx, 0, CATALOG.size() - 1)]
	if time_sec <= float(c.dev):
		return "master"
	if time_sec <= float(c.diamond):
		return "diamond"
	if time_sec <= float(c.gold):
		return "gold"
	return "bronze"


static func format_ms(ms: int) -> String:
	var secs := float(ms) / 1000.0
	return "%.3f s" % secs


func setup_stage(fighter: Dictionary) -> void:
	elapsed_ticks = 0
	var meta := info(trial_index)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7301 + trial_index * 997 + meta.tower * 37
	# Place targets deterministically in open air derived from the real grid.
	var targets: Array = []
	var target_count: int = 3 + int(meta.tier) + (int(meta.tower) % 2)
	var spots := _open_target_spots(fighter.pos, rng)
	for i in mini(target_count, spots.size()):
		var p: Vector2 = spots[i]
		var kind := "static"
		var end_pos := p
		var speed := 0.0
		var hp := 1
		if meta.tier == 1 and i == target_count - 1 and meta.tower >= 6:
			kind = "moving"
		elif meta.tier == 2:
			if i % 3 == 1:
				kind = "moving"
			elif i == target_count - 1 and meta.tower >= 4:
				kind = "shielded"
		elif meta.tier == 3:
			if i % 2 == 1:
				kind = "moving"
			elif i % 3 == 2:
				kind = "shielded"
		if kind == "moving":
			end_pos = _patrol_end(p, rng)
			if end_pos.distance_squared_to(p) < 1600.0:
				kind = "static"
			else:
				speed = 1.15 + 0.35 * meta.tier
		if kind == "shielded":
			hp = 2
		targets.append({
			"id": i + 1,
			"pos": p,
			"origin": p,
			"end": end_pos,
			"kind": kind,
			"hp": hp,
			"max_hp": hp,
			"radius": TARGET_RADIUS,
			"phase": rng.randf_range(0.0, TAU),
			"speed": speed,
			"alive": true,
			"flash": 0.0,
			"facing": -1 if p.x > fighter.pos.x else 1,
		})
	# Ensure player starting arrows match the exact REA trial budget.
	fighter.ammo.clear()
	for _a in meta.arrows:
		fighter.ammo.append("normal")
	# For 0-arrow or 1-arrow puzzle trials, drop collectible pickup arrows on safe spots.
	if meta.arrows <= 1:
		var need: int = 2 - int(meta.arrows)
		for k in mini(need, grid.safe_feet.size()):
			var idx := (k * 7 + trial_index * 3) % grid.safe_feet.size()
			var ap: Vector2 = grid.safe_feet[idx] - Vector2(0, 12.0)
			if Maps.delta(ap, fighter.pos).length_squared() < 2500.0 or grid.solid(ap):
				for step_off in range(1, grid.safe_feet.size()):
					var cand_ap: Vector2 = grid.safe_feet[(idx + step_off * 3) % grid.safe_feet.size()] - Vector2(0, 12.0)
					if not grid.solid(cand_ap) and Maps.delta(cand_ap, fighter.pos).length_squared() >= 2500.0:
						ap = cand_ap
						break
			state.arrows.append({
				"id": 900 + k, "owner": 0, "kind": "normal",
				"pos": Maps.wrap_pos(ap), "vel": Vector2.ZERO, "angle": 0.0,
				"stuck": true, "age": 1.0, "hits": 0, "last_open": Maps.wrap_pos(ap),
			})
	var saved := load_progress(save_path)
	var prev: Dictionary = saved.get("records", {}).get(meta.id, {})
	state["targets"] = targets
	state["trial"] = {
		"index": meta.index,
		"id": meta.id,
		"name": meta.name,
		"tier": meta.tier,
		"arrows": meta.arrows,
		"elapsed_ms": 0,
		"targets_total": targets.size(),
		"targets_left": targets.size(),
		"gold_sec": meta.gold_sec,
		"diamond_sec": meta.diamond_sec,
		"dev_sec": meta.dev_sec,
		"medal": "",
		"best_ms": int(prev.get("best_ms", 0)),
		"best_medal": str(prev.get("medal", "")),
		"new_record": false,
		"completed": false,
	}


func _open_target_spots(avoid: Vector2, rng: RandomNumberGenerator) -> Array[Vector2]:
	var pool: Array[Vector2] = []
	for y in range(2, Maps.ROWS - 2):
		for x in range(2, Maps.COLS - 2):
			var p := Vector2((x + 0.5) * Maps.TILE, (y + 0.5) * Maps.TILE)
			if grid.blocked(p, Vector2(TARGET_RADIUS, TARGET_RADIUS)):
				continue
			if Maps.delta(p, avoid).length_squared() < 160.0 * 160.0:
				continue
			pool.append(p)
	# Shuffle deterministically and pick well-spaced spots.
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var chosen: Array[Vector2] = []
	for p: Vector2 in pool:
		var ok := true
		for other: Vector2 in chosen:
			if Maps.delta(p, other).length_squared() < 170.0 * 170.0:
				ok = false
				break
		if ok:
			chosen.append(p)
			if chosen.size() >= 10:
				break
	if chosen.is_empty():
		chosen.append(Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.5))
	return chosen


func _patrol_end(origin: Vector2, rng: RandomNumberGenerator) -> Vector2:
	var dirs := [Vector2(180, 0), Vector2(-180, 0), Vector2(0, -150), Vector2(0, 150)]
	var start_idx := rng.randi_range(0, dirs.size() - 1)
	var margin := TARGET_RADIUS + 26.0
	var half := Vector2(TARGET_RADIUS, TARGET_RADIUS)
	for k in dirs.size():
		var d: Vector2 = dirs[(start_idx + k) % dirs.size()]
		var candidate := origin + d
		# Never wrap across arena edges: moving targets lerp linearly in world space.
		if candidate.x < margin or candidate.x > Maps.WIDTH - margin \
				or candidate.y < margin or candidate.y > Maps.HEIGHT - margin:
			continue
		if grid.blocked(candidate, half) or not grid.clear_line(origin, candidate):
			continue
		# Validate full target footprint along the entire patrol segment.
		var clear_path := true
		for s in range(1, 16):
			var pt := origin.lerp(candidate, float(s) / 16.0)
			if grid.solid(pt) or grid.blocked(pt, half):
				clear_path = false
				break
		if clear_path:
			return candidate
	return origin


func step(runtime: Array) -> bool:
	elapsed_ticks += 1
	var trial: Dictionary = state.trial
	trial.elapsed_ms = roundi(elapsed_ticks * 1000.0 * R.DT)
	var alive_count := 0
	for t: Dictionary in state.targets:
		if not t.alive:
			continue
		alive_count += 1
		if t.flash > 0.0:
			t.flash = maxf(0.0, t.flash - R.DT)
		if t.kind == "moving" and t.speed > 0.0:
			t.phase += t.speed * R.DT
			var alpha := 0.5 + 0.5 * sin(t.phase)
			t.pos = t.origin.lerp(t.end, alpha)
	# Check projectile, stomp, melee, and echo hits against live targets.
	var f: Dictionary = state.fighters[0]
	var m: Dictionary = runtime[0] if not runtime.is_empty() else {}
	var stats: Dictionary = R.HEROES[f.hero]
	var blade := 0.0
	if m.get("melee", 0) > 0:
		blade = stats.reach
	elif f.hero == "mizu" and m.get("ult", -1) >= stats.impact and m.get("ult", -1) < stats.impact + R.LUNGE:
		blade = stats.radius
	for t: Dictionary in state.targets:
		if not t.alive:
			continue
		# Flying arrows
		for a: Dictionary in state.arrows:
			if a.stuck or a.get("spent", false):
				continue
			if Maps.delta(a.pos, t.pos).length_squared() <= (t.radius + 10.0) * (t.radius + 10.0):
				var pierce: bool = a.kind in ["drill", "bolt", "bomb", "super_bomb", "laser"]
				var from_behind: bool = t.kind == "shielded" and signf(a.vel.x) == t.facing
				_hit_target(t, pierce or from_behind, a.kind)
				if a.kind == "normal":
					a.stuck = true
					a.vel = Vector2(0.0, -90.0)
					a.age = 0.0
				break
		if not t.alive:
			continue
		# Melee / Ult / Stomp
		if f.alive:
			var dist_sq := Maps.delta(f.pos, t.pos).length_squared()
			if blade > 0.0 and dist_sq <= (blade + t.radius) * (blade + t.radius):
				_hit_target(t, true, "melee")
			elif f.vel.y > 40.0 and dist_sq <= (t.radius + f.half.y) * (t.radius + f.half.y) and f.pos.y < t.pos.y:
				_hit_target(t, true, "stomp")
				f.vel.y = -550.0
				if not m.is_empty():
					m.air_dash = true
		if not t.alive:
			continue
		for e: Dictionary in state.echoes:
			if e.delay <= 0.0 and Maps.delta(e.pos, t.pos).length_squared() <= (62.0 + t.radius) * (62.0 + t.radius):
				_hit_target(t, true, "echo")
				break
	alive_count = 0
	for t: Dictionary in state.targets:
		if t.alive:
			alive_count += 1
	trial.targets_left = alive_count
	if alive_count == 0:
		var time_sec := float(trial.elapsed_ms) / 1000.0
		var medal := medal_for_time(trial_index, time_sec)
		trial.medal = medal
		trial.completed = true
		var prev_best: int = trial.best_ms
		trial.new_record = prev_best == 0 or trial.elapsed_ms < prev_best
		if trial.new_record:
			trial.best_ms = trial.elapsed_ms
		if MEDAL_RANK.get(medal, 0) > MEDAL_RANK.get(trial.best_medal, 0):
			trial.best_medal = medal
		record_result(trial.id, trial.elapsed_ms, medal, save_path)
		state.winner = 0
		f.score = trial.targets_total
		return true
	return false


func _hit_target(t: Dictionary, heavy: bool, cause: String) -> void:
	t.hp -= 2 if heavy else 1
	t.flash = 0.14
	if t.hp <= 0:
		t.alive = false
		events.append({"type": "mob_down", "actor": 0, "pos": t.pos, "kind": "target", "cause": cause})
	else:
		events.append({"type": "mob_hit", "actor": 0, "pos": t.pos, "kind": "target", "cause": cause})


# --- Persistence (`user://trials.json`) -----------------------------------------

static func empty_progress() -> Dictionary:
	return {"version": 1, "records": {}}


static func load_progress(path := TRIALS_FILE) -> Dictionary:
	var base := empty_progress()
	if not FileAccess.file_exists(path):
		return base
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary and parsed.get("records") is Dictionary:
		base.records = parsed.records
	return base


static func save_progress(data: Dictionary, path := TRIALS_FILE) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Não foi possível salvar progresso das Provas em %s." % path)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true


static func record_result(trial_id: String, time_ms: int, medal: String, path := TRIALS_FILE) -> Dictionary:
	var data := load_progress(path)
	var cur: Dictionary = data.records.get(trial_id, {})
	var best_ms := int(cur.get("best_ms", 0))
	if best_ms <= 0 or time_ms < best_ms:
		best_ms = time_ms
	var best_medal := str(cur.get("medal", ""))
	if MEDAL_RANK.get(medal, 0) > MEDAL_RANK.get(best_medal, 0):
		best_medal = medal
	data.records[trial_id] = {
		"best_ms": best_ms,
		"medal": best_medal,
		"attempts": int(cur.get("attempts", 0)) + 1,
	}
	save_progress(data, path)
	return data


static func summary_from(data: Dictionary) -> Dictionary:
	var counts := {"completed": 0, "total": CATALOG.size(), "bronze": 0, "gold": 0, "diamond": 0, "master": 0}
	var records: Dictionary = data.get("records", {})
	for c: Dictionary in CATALOG:
		var rec: Dictionary = records.get(c.id, {})
		var medal := str(rec.get("medal", ""))
		if not medal.is_empty():
			counts.completed += 1
			if MEDAL_RANK.get(medal, 0) >= MEDAL_RANK.bronze: counts.bronze += 1
			if MEDAL_RANK.get(medal, 0) >= MEDAL_RANK.gold: counts.gold += 1
			if MEDAL_RANK.get(medal, 0) >= MEDAL_RANK.diamond: counts.diamond += 1
			if MEDAL_RANK.get(medal, 0) >= MEDAL_RANK.master: counts.master += 1
	return counts


static func summary(path := TRIALS_FILE) -> Dictionary:
	return summary_from(load_progress(path))
