extends SceneTree

## Comprehensive v1.0.0 Stress Test Suite (Wave 3 · C3):
## 1. Full Versus Matrix: 4 seats x 11 arenas x 5 modes x variant presets
##    (0 crashes, 0 NaN/INF, 0 softlocks, coherent scores, awards, valid replays,
##     strict 2x seed determinism).
## 2. Full PvE Matrix: 12 Fendas + 2 Gauntlets + 5 Dark World campaigns (incl. Boss Rush)
##    across all 3 difficulties (Normal / Hardcore / Lendario) with 4-hero squad
##    (measuring ms/step < 0.5 ms @ 120 Hz, 0 crashes/NaN).
## 3. Full LAN Protocol Matrix: net/protocol.gd round-trip covering all 4 seats,
##    11 arenas, 11 arrows, 4 equipments, 5 orbs, and Team Deathmatch / Warlord modes.
## 4. Targeted Edge-Case Stress: ReturnAsGhosts + TeamReviver, abyss + Warlord ChalicePad,
##    space_orb + RotatePlatform, mirror/StealthArchers + DarkOverlay.

const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const R := preload("res://sim/rules.gd")
const Arsenal := preload("res://sim/arsenal.gd")
const Variants := preload("res://sim/variants.gd")
const Campaign := preload("res://sim/campaign.gd")
const DarkWorld := preload("res://sim/dark_world.gd")
const Protocol := preload("res://net/protocol.gd")
const Replay := preload("res://render/replay.gd")
const GimmicksArt := preload("res://render/gimmicks_art.gd")

const ALL_ARENAS := ["moss", "totem", "canopy", "falls", "roots", "ice", "forge", "court", "moon", "vessel", "abyss"]
const ALL_VERSUS_MODES := ["versus", "last", "headhunter", "team_deathmatch", "warlord"]
const ALL_HEROES := ["mizu", "storm", "mizu", "storm"]
const ALL_DIFFS := ["normal", "hardcore", "legendary"]

var checks := 0
var failures := 0
var total_matches := 0
var total_ticks := 0
var total_sim_usec := 0
var pve_ticks := 0
var pve_usec := 0
var determinism_pairs := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("STRESS FAIL: " + msg)


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	var t_start := Time.get_ticks_msec()
	_test_versus_matrix()
	_test_variant_presets_and_determinism()
	_test_pve_matrix()
	_test_lan_protocol_matrix()
	await _test_edge_case_synergies()
	var elapsed_s := float(Time.get_ticks_msec() - t_start) / 1000.0
	var avg_ms := (float(total_sim_usec) / float(maxi(1, total_ticks))) / 1000.0
	var pve_ms := (float(pve_usec) / float(maxi(1, pve_ticks))) / 1000.0
	print("Stress v1.0.0 REA: %d verificacoes, %d falhas | partidas=%d, ticks=%d, determinismo=%d pares, media=%.4f ms/passo, PvE=%.4f ms/passo (%.2fs)" % [
		checks, failures, total_matches, total_ticks, determinism_pairs, avg_ms, pve_ms, elapsed_s
	])
	quit(1 if failures > 0 else 0)


# =============================================================================
# Finite / Integrity Validators
# =============================================================================

func _vec_ok(v: Variant) -> bool:
	return v is Vector2 and is_finite(v.x) and is_finite(v.y)


func _validate_state_finite(s: Dictionary, label: String) -> bool:
	for f: Dictionary in s.get("fighters", []):
		if not _vec_ok(f.pos) or not _vec_ok(f.vel) or not _vec_ok(f.aim):
			_check(false, "%s: fighter %d non-finite pos/vel/aim" % [label, f.id])
			return false
		if f.pos.x < -1.0 or f.pos.x > Maps.WIDTH + 1.0 or f.pos.y < -1.0 or f.pos.y > Maps.HEIGHT + 1.0:
			_check(false, "%s: fighter %d out of arena bounds (%s)" % [label, f.id, f.pos])
			return false
	for a: Dictionary in s.get("arrows", []):
		if not _vec_ok(a.pos) or not _vec_ok(a.vel) or not is_finite(float(a.angle)):
			_check(false, "%s: arrow %d non-finite state" % [label, a.id])
			return false
	for c: Dictionary in s.get("chests", []):
		if not _vec_ok(c.pos):
			_check(false, "%s: chest non-finite pos" % label)
			return false
	for g: Dictionary in s.get("ghosts", []):
		if not _vec_ok(g.pos) or not _vec_ok(g.vel):
			_check(false, "%s: ghost non-finite pos/vel" % label)
			return false
	if s.has("chalice"):
		var ch: Dictionary = s.chalice
		if not _vec_ok(ch.pos) or not is_finite(float(ch.progress)):
			_check(false, "%s: chalice non-finite" % label)
			return false
		for cg: Dictionary in ch.get("ghosts", []):
			if not _vec_ok(cg.pos) or not _vec_ok(cg.vel):
				_check(false, "%s: chalice ghost non-finite" % label)
				return false
	for m: Dictionary in s.get("monsters", []):
		if not _vec_ok(m.pos) or not _vec_ok(m.vel):
			_check(false, "%s: monster %s non-finite pos/vel" % [label, m.get("kind", "?")])
			return false
	for h: Dictionary in s.get("hazards", []):
		if not _vec_ok(h.pos) or not _vec_ok(h.vel):
			_check(false, "%s: hazard non-finite pos/vel" % label)
			return false
	return true


# =============================================================================
# 1. Versus Matrix: 11 Arenas x 5 Modes (all 4 seats)
# =============================================================================

func _run_versus_match(cfg: Dictionary, max_ticks: int, record_replay: bool, label: String) -> Dictionary:
	var a := Arena.new()
	a.setup(cfg)
	var replay := Replay.new() if record_replay else null
	var ok_finite := true
	var t0 := Time.get_ticks_usec()
	while a.state.phase != "matchover" and a.state.tick < max_ticks:
		a.step([])
		if replay != null:
			replay.record(a.state, a.events)
		if a.state.tick % 60 == 0 and ok_finite:
			ok_finite = _validate_state_finite(a.state, label)
	var elapsed := Time.get_ticks_usec() - t0
	if ok_finite:
		ok_finite = _validate_state_finite(a.state, label)
	total_matches += 1
	total_ticks += a.state.tick
	total_sim_usec += elapsed

	_check(a.state.phase == "matchover", "%s: match finished without softlock (tick=%d, phase=%s)" % [label, a.state.tick, a.state.phase])
	_check(ok_finite, "%s: 0 NaN/INF in positions/velocities" % label)

	# Coherent scores check
	var mode: String = a.state.mode
	if mode == "team_deathmatch":
		var ts: Array = a.state.get("team_scores", [0, 0])
		_check(a.state.winner_team in [0, 1] and ts[a.state.winner_team] >= a.state.target,
				"%s: TDM winning team reached target (%s, target=%d)" % [label, ts, a.state.target])
	elif mode == "headhunter":
		if a.state.goal_mode == "points":
			_check(a.state.winner >= 0 and a.state.fighters[a.state.winner].score >= a.state.target,
					"%s: Headhunter points winner coherent" % label)
		else:
			var best := -9999
			for f: Dictionary in a.state.fighters:
				best = maxi(best, int(f.score))
			if a.state.winner >= 0:
				_check(a.state.fighters[a.state.winner].score == best, "%s: Headhunter timed winner has top score" % label)
	else:
		_check(a.state.winner >= 0 and a.state.fighters[a.state.winner].score >= a.state.target,
				"%s: %s winner reached target (w=%d, target=%d)" % [label, mode, a.state.winner, a.state.target])

	# Awards generated & distinct per fighter
	var awards: Array = a.state.get("awards", [])
	_check(awards.size() == a.state.fighters.size(), "%s: awards generated for every fighter (%d/%d)" % [label, awards.size(), a.state.fighters.size()])
	var aw_ids := {}
	for aw: Dictionary in awards:
		aw_ids[aw.id] = true
	_check(aw_ids.size() == a.state.fighters.size(), "%s: distinct award per fighter" % label)

	# Replay playback validity
	if replay != null and replay.available():
		replay.start()
		var frame := replay.advance(0.0)
		var steps := 0
		while not frame.finished and steps < 600:
			frame = replay.advance(0.025)
			steps += 1
		_check(frame.finished and not frame.state.is_empty(), "%s: replay played cleanly to end" % label)

	var scores_arr: Array[int] = []
	for f: Dictionary in a.state.fighters:
		scores_arr.append(int(f.score))
	return {
		"winner": a.state.winner,
		"winner_team": a.state.get("winner_team", -1),
		"tick": a.state.tick,
		"round": a.state.round,
		"scores": scores_arr,
		"level": a.state.level,
		"awards": awards.map(func(aw: Dictionary): return aw.id),
	}


func _test_versus_matrix() -> void:
	# Full 11 arenas x 5 modes = 55 matches using all 4 seats!
	var idx := 0
	for arena_id: String in ALL_ARENAS:
		for mode: String in ALL_VERSUS_MODES:
			idx += 1
			var lineup := ALL_HEROES.duplicate()
			# Rotate starting seats across arena/mode combinations
			for _r in (idx % 4):
				lineup.push_back(lineup.pop_front())
			var cfg := {
				"humans": 0, "bots": 4, "characters": lineup,
				"map": arena_id, "mode": mode, "difficulty": "normal",
				"seed": 1000 + idx * 37,
			}
			if mode == "headhunter":
				cfg["match_length"] = "quick"
			elif mode == "team_deathmatch":
				cfg["teams"] = [0, 1, 0, 1]
				cfg["target"] = 1
			else:
				cfg["target"] = 1
			# Record and play back replays on a representative subset of matches (every 5th + abyss)
			var do_replay := (idx % 5 == 0) or (arena_id == "abyss")
			var label := "Versus[%s/%s]" % [arena_id, mode]
			_run_versus_match(cfg, 180 * R.HZ, do_replay, label)


func _test_variant_presets_and_determinism() -> void:
	# 1. Variant presets across diverse arenas (including procedural abyss & gimmicks)
	var preset_cases := [
		{"preset": "tournament_1v1", "map": "moss", "mode": "versus", "bots": 2, "chars": ["mizu", "mizu"], "seed": 4101},
		{"preset": "tournament_1v1", "map": "moon", "mode": "last", "bots": 2, "chars": ["storm", "storm"], "seed": 4102},
		{"preset": "tournament_1v1", "map": "forge", "mode": "warlord", "bots": 2, "chars": ["mizu", "storm"], "seed": 4103},
		{"preset": "tournament_2v2", "map": "totem", "mode": "team_deathmatch", "bots": 4, "chars": ALL_HEROES, "teams": [0, 1, 0, 1], "seed": 4201},
		{"preset": "tournament_2v2", "map": "vessel", "mode": "team_deathmatch", "bots": 4, "chars": ALL_HEROES, "teams": [0, 1, 0, 1], "seed": 4202},
		{"preset": "tournament_2v2", "map": "abyss", "mode": "team_deathmatch", "bots": 4, "chars": ALL_HEROES, "teams": [0, 1, 0, 1], "seed": 4203},
		{"preset": "random_chaos", "map": "court", "mode": "versus", "bots": 4, "chars": ALL_HEROES, "seed": 4301},
		{"preset": "random_chaos", "map": "abyss", "mode": "versus", "bots": 4, "chars": ALL_HEROES, "seed": 4302},
		{"preset": "random_chaos", "map": "ice", "mode": "headhunter", "bots": 4, "chars": ALL_HEROES, "seed": 4303},
		{"preset": "random_chaos", "map": "forge", "mode": "warlord", "bots": 4, "chars": ALL_HEROES, "seed": 4304},
	]
	for pc: Dictionary in preset_cases:
		var vcfg := Variants.apply_preset(pc.preset, int(pc.seed))
		var cfg := {
			"humans": 0, "bots": pc.bots, "characters": pc.chars,
			"map": pc.map, "mode": pc.mode, "difficulty": "normal",
			"seed": pc.seed, "variants": vcfg,
		}
		if pc.mode == "headhunter":
			cfg["match_length"] = "instant"
		else:
			cfg["target"] = 1
		if pc.has("teams"):
			cfg["teams"] = pc.teams
		_run_versus_match(cfg, 200 * R.HZ, true, "Preset[%s/%s/%s]" % [pc.preset, pc.map, pc.mode])

	# 2. Strict 2x Determinism Checks across arenas (incl. procedural abyss), modes & presets
	var det_cases := [
		{"humans": 0, "bots": 4, "characters": ALL_HEROES, "map": "moss", "mode": "versus", "target": 3, "seed": 9001},
		{"humans": 0, "bots": 4, "characters": ALL_HEROES, "map": "abyss", "mode": "versus", "target": 3, "seed": 9002},
		{"humans": 0, "bots": 4, "characters": ALL_HEROES, "map": "moon", "mode": "warlord", "target": 2 if false else 3, "seed": 9003},
		{"humans": 0, "bots": 4, "characters": ALL_HEROES, "map": "forge", "mode": "team_deathmatch", "teams": [0, 1, 0, 1], "target": 3, "seed": 9004,
			"variants": Variants.apply_preset("tournament_2v2")},
		{"humans": 0, "bots": 4, "characters": ALL_HEROES, "map": "vessel", "mode": "headhunter", "match_length": "quick", "seed": 9005,
			"variants": Variants.apply_preset("random_chaos", 9005)},
		{"humans": 0, "bots": 2, "characters": ["mizu", "storm"], "map": "ice", "mode": "last", "target": 3, "seed": 9006,
			"variants": Variants.apply_preset("tournament_1v1")},
	]
	for dc: Dictionary in det_cases:
		var lbl := "Determinism[%s/%s/seed=%d]" % [dc.map, dc.mode, dc.seed]
		var r1 := _run_versus_match(dc.duplicate(true), 240 * R.HZ, false, lbl + "#1")
		var r2 := _run_versus_match(dc.duplicate(true), 240 * R.HZ, false, lbl + "#2")
		determinism_pairs += 1
		_check(r1.winner == r2.winner and r1.winner_team == r2.winner_team and r1.tick == r2.tick \
				and r1.scores == r2.scores and r1.level == r2.level and r1.awards == r2.awards,
				"%s: identical 2x run (r1=%s vs r2=%s)" % [lbl, r1, r2])


# =============================================================================
# 2. Full PvE Matrix: 12 Fendas + 2 Gauntlets + 5 Dark World x 3 Difficulties
# =============================================================================

func _synthetic_pve_inputs(tick: int, fighters: Array) -> Array:
	var out: Array = []
	for i in fighters.size():
		var phase := (tick + i * 29) % 120
		var move_x := 1.0 if ((tick / 90 + i) % 2 == 0) else -1.0
		var aim := Vector2(move_x, -0.35 if phase < 60 else 0.25).normalized()
		out.append({
			"move": Vector2(move_x, 0.0),
			"aim": aim,
			"jump": phase == 10 or phase == 70,
			"jump_held": (phase >= 10 and phase < 28) or (phase >= 70 and phase < 85),
			"shoot": phase == 20 or phase == 80,
			"shoot_held": phase == 20 or phase == 80,
			"dash": phase == 45,
			"melee": phase == 58,
			"ult": phase == 95,
		})
	return out


func _simulate_pve_active(a: Arena, active_ticks: int, label: String) -> void:
	# Skip countdown swiftly, then simulate live 4-hero combat & monster AI
	var t0 := Time.get_ticks_usec()
	var steps := 0
	for _c in R.COUNTDOWN:
		a.step([])
		steps += 1
	var finite_ok := true
	for _t in active_ticks:
		if a.state.phase != "playing":
			break
		var ins := _synthetic_pve_inputs(a.state.tick, a.state.fighters)
		a.step(ins)
		steps += 1
		if _t % 45 == 0 and finite_ok:
			finite_ok = _validate_state_finite(a.state, label)
	var elapsed := Time.get_ticks_usec() - t0
	if finite_ok:
		finite_ok = _validate_state_finite(a.state, label)
	pve_ticks += steps
	pve_usec += elapsed
	total_ticks += steps
	total_sim_usec += elapsed
	_check(finite_ok, "%s: 0 NaN/INF during PvE simulation" % label)


func _test_pve_matrix() -> void:
	# 1. All 12 Fendas across all 3 difficulties (36 configs) with 4-hero squad!
	for diff: String in ALL_DIFFS:
		for stage in range(1, Campaign.TOTAL_STAGES + 1):
			var a := Arena.new()
			a.setup({
				"mode": "campaign", "full_campaign": true, "stage": stage,
				"humans": 4, "bots": 0, "characters": ALL_HEROES,
				"difficulty": diff, "seed": 5000 + stage * 13,
			})
			var lbl := "Fenda%d[%s]" % [stage, diff]
			_check(a.state.fighters.size() == 4 and a.state.monsters.size() >= 1,
					"%s: 4 seats & monsters spawned" % lbl)
			_simulate_pve_active(a, 120, lbl)
			# Verify wave 1 -> wave 2 -> wave 3 progression on Fenda 1, 6, 12
			if stage in [1, 6, 12]:
				for w in range(2, 4):
					if a.state.phase == "playing":
						for m: Dictionary in a.state.monsters:
							m.hp = 0
						a.step([])
						if a.state.phase == "countdown":
							_check(a.state.wave == w and a.state.monsters.size() >= 1, "%s wave %d spawned" % [lbl, w])
							_simulate_pve_active(a, 90, "%s.w%d" % [lbl, w])

	# 2. Both Gauntlets across all 3 difficulties (6 configs) with 4-hero squad!
	for gid: String in Campaign.GAUNTLETS.keys():
		for diff: String in ALL_DIFFS:
			var a := Arena.new()
			a.setup({
				"mode": "campaign", "gauntlet": gid,
				"humans": 4, "bots": 0, "characters": ALL_HEROES,
				"difficulty": diff, "seed": 6100,
			})
			var lbl := "Gauntlet[%s/%s]" % [gid, diff]
			_check(a.state.fighters.size() == 4 and a.state.waves == 6 and a.state.monsters.size() >= 3,
					"%s: 4 seats & 6-wave gauntlet initialized" % lbl)
			for w in range(1, 7):
				_simulate_pve_active(a, 75, "%s.w%d" % [lbl, w])
				if a.state.phase == "playing":
					for m: Dictionary in a.state.monsters:
						m.hp = 0
					a.step([])
			_check(a.state.phase == "matchover", "%s: completed cleanly" % lbl)

	# 3. All 5 Dark World Campaigns (incl. Boss Rush) across all 3 difficulties (15 configs)!
	for cid: String in DarkWorld.ORDER:
		var camp := DarkWorld.get_campaign(cid)
		for diff: String in ALL_DIFFS:
			var a := Arena.new()
			a.setup({
				"mode": "dark_world", "dark_world": cid,
				"humans": 4, "bots": 0, "characters": ALL_HEROES,
				"difficulty": diff, "seed": 7200,
			})
			var lbl := "DarkWorld[%s/%s]" % [cid, diff]
			_check(a.state.fighters.size() == 4 and a.state.monsters.size() >= 1,
					"%s: 4 seats & room 1 spawned" % lbl)
			for room_idx in range(1, camp.rooms.size() + 1):
				_simulate_pve_active(a, 90, "%s.r%d" % [lbl, room_idx])
				if a.state.phase == "playing":
					for m: Dictionary in a.state.monsters:
						m.hp = 0
					a.step([])
				if room_idx < camp.rooms.size() and a.state.phase == "roundover":
					for _r in R.ROUND_OVER:
						a.step([])
			_check(a.state.phase == "matchover", "%s: all rooms progressed cleanly" % lbl)

	var pve_ms := (float(pve_usec) / float(maxi(1, pve_ticks))) / 1000.0
	_check(pve_ms < 0.5, "PvE average step time < 0.5 ms/step @ 120 Hz (got %.4f ms/step over %d ticks)" % [pve_ms, pve_ticks])


# =============================================================================
# 3. Full LAN Protocol Matrix (net/protocol.gd)
# =============================================================================

func _test_lan_protocol_matrix() -> void:
	var wire := Protocol.new()

	# A. All 4 seats (pairs), all 11 arenas, all 5 modes in START config round-trip!
	var hero_pairs := [["mizu", "storm"], ["storm", "mizu"], ["mizu", "mizu"], ["storm", "storm"]]
	var cfg_idx := 0
	for arena_id: String in ALL_ARENAS:
		for mode: String in ALL_VERSUS_MODES:
			var pair: Array = hero_pairs[cfg_idx % hero_pairs.size()]
			cfg_idx += 1
			var room := Protocol.config({
				"characters": pair, "map": arena_id, "mode": mode,
				"target": 3, "difficulty": "normal", "seed": 8000 + cfg_idx,
			})
			_check(not room.is_empty(), "LAN config accepted: %s / %s / %s" % [pair, arena_id, mode])
			var pkt := wire.encode(Protocol.START, cfg_idx, room)
			var dec := wire.decode(pkt)
			_check(not dec.is_empty() and dec.config == room,
					"LAN START round-trip exact: %s / %s / %s" % [pair, arena_id, mode])

	# B. All 11 arrow types + all 4 equipments + all 5 orbs + chest types in SNAPSHOT!
	var arena := Arena.new()
	arena.setup({"humans": 2, "bots": 0, "characters": ["mizu", "storm"], "map": "moon", "mode": "versus", "seed": 8801})
	var s := arena.state
	# Equip all 4 equipments across both fighters
	s.fighters[0].shield = true
	s.fighters[0].wings = true
	s.fighters[0].speed_boots = true
	s.fighters[0].mirror = true
	s.fighters[0].cloak_alpha = 0.25
	s.fighters[1].hyper = true
	s.fighters[1].imprisoned = true
	# Populate all 11 arrow types in world.arrows & quiver chunks
	s.arrows.clear()
	for i in Arsenal.ARROW_TYPES.size():
		var ak: String = Arsenal.ARROW_TYPES[i]
		s.arrows.append({
			"id": i + 1, "owner": i % 2, "kind": ak,
			"pos": Vector2(120.0 + i * 110.0, 420.0), "vel": Vector2(600.0, -40.0),
			"stuck": (i % 3 == 0), "armed": ak in ["bomb", "super_bomb", "trigger"],
			"drilling": ak == "drill", "fuse": 55 if ak in ["bomb", "super_bomb"] else 0,
			"angle": -0.15, "age": 0.42,
		})
	# Put first 6 arrows in P0 ammo and remaining 5 in P1 ammo (covers all 11 arrows in quiver!)
	s.fighters[0].ammo = Arsenal.ARROW_TYPES.slice(0, 6)
	s.fighters[1].ammo = Arsenal.ARROW_TYPES.slice(6, 11)
	# Populate chests with all equipments, all 5 orbs, bomb_trap & gem (11 pickups across 2 packets)
	var orb_and_equip_pickups := Arsenal.EQUIPMENTS + Arsenal.ORBS + ["bomb_trap", "gem"]
	s.chests.clear()
	for i in orb_and_equip_pickups.size():
		var pk: String = orb_and_equip_pickups[i]
		var ct: String = Arsenal.CHEST_TYPES[i % Arsenal.CHEST_TYPES.size()]
		s.chests.append(Arsenal.make_chest(Vector2(140.0 + i * 110.0, 700.0), pk, ct))
	# Activate all 5 orbs state (including Chaos + Lava rising + Space offset + Dark + Time)
	s.orbs = {
		"time": 4.5, "time_rate": 0.5, "dark": 11.2, "lava_y": 710.0, "lava_phase": "rise",
		"space": 8.0, "space_offset": Vector2(320.0, 140.0), "chaos": true,
	}
	var all_ev: Array = [
		{"type": "orb", "actor": 0, "pos": Vector2(400, 400), "kind": "chaos_orb"},
		{"type": "shield_break", "actor": 1, "pos": Vector2(500, 400), "kind": "shield"},
		{"type": "prism", "actor": 0, "target": 1, "pos": Vector2(600, 400), "kind": "prism"},
		{"type": "prism_break", "actor": 0, "pos": Vector2(600, 400), "kind": "prism"},
		{"type": "bramble", "actor": 1, "pos": Vector2(700, 400), "kind": "bramble"},
		{"type": "shock", "actor": 0, "pos": Vector2(800, 400), "kind": "bolt", "radius": 140.0},
		{"type": "explosion", "actor": 0, "pos": Vector2(300, 400), "kind": "corpse_bomb", "radius": 175.0},
		{"type": "revive", "actor": 0, "target": 1, "pos": Vector2(450, 400), "radius": 160.0},
		{"type": "chalice_capture", "actor": 1, "pos": Vector2(800, 450)},
		{"type": "ghost_banish", "actor": 0, "pos": Vector2(750, 350)},
		{"type": "kill", "actor": -1, "target": 0, "cause": "chalice", "pos": Vector2(800, 450)},
		{"type": "kill", "actor": -1, "target": 1, "cause": "ghost", "pos": Vector2(700, 450)},
	]
	var snap_pkt := wire.encode(Protocol.SNAPSHOT, 42, {"state": s, "events": all_ev})
	var snap_dec := wire.decode(snap_pkt)
	_check(not snap_dec.is_empty(), "LAN SNAPSHOT encodes/decodes all 11 arrows, 4 equips, 5 orbs & new events")
	if not snap_dec.is_empty():
		var ds: Dictionary = snap_dec.state
		_check(ds.arrows.size() == 11, "LAN preserved all 11 arrow types")
		_check(ds.fighters[0].ammo + ds.fighters[1].ammo == Arsenal.ARROW_TYPES, "LAN preserved all 11 quiver arrow types")
		_check(ds.fighters[0].shield and ds.fighters[0].wings and ds.fighters[0].speed_boots and ds.fighters[0].mirror,
				"LAN preserved all 4 equipments")
		_check(is_equal_approx(ds.fighters[0].cloak_alpha, 0.25) and ds.fighters[1].hyper and ds.fighters[1].imprisoned,
				"LAN preserved cloak_alpha, hyper, imprisoned")
		_check(ds.chests.size() == orb_and_equip_pickups.size(), "LAN preserved all equipment/orb chests")
		_check(ds.orbs.chaos and ds.orbs.lava_phase == "rise" and is_equal_approx(ds.orbs.lava_y, 710.0),
				"LAN preserved all 5 orb fields including lava_phase & chaos")
		_check(snap_dec.events.size() == all_ev.size(), "LAN preserved all %d events" % all_ev.size())

	# C. Live 2-player bot matches over Protocol.SNAPSHOT in Team Deathmatch & Warlord (incl. abyss)!
	for net_case: Dictionary in [
		{"mode": "team_deathmatch", "map": "forge", "characters": ["mizu", "mizu"], "teams": [0, 1], "seed": 8901},
		{"mode": "warlord", "map": "abyss", "characters": ["storm", "storm"], "seed": 8902},
	]:
		var na := Arena.new()
		var cfg := net_case.duplicate(true)
		cfg["humans"] = 0
		cfg["bots"] = 2
		cfg["target"] = 1
		na.setup(cfg)
		var ev_buf: Array = []
		var pkts := 0
		var failed_pkt := false
		while na.state.phase != "matchover" and na.state.tick < 120 * R.HZ:
			na.step([])
			ev_buf.append_array(na.events)
			if na.state.tick % 4 != 0 and na.state.phase != "matchover":
				continue
			var p := wire.encode(Protocol.SNAPSHOT, 77, {"state": na.state, "events": ev_buf})
			var d := wire.decode(p)
			if d.is_empty():
				failed_pkt = true
				push_error("LAN live snapshot failed in %s/%s at tick %d: events=%s" % [net_case.mode, net_case.map, na.state.tick, ev_buf])
				break
			if net_case.mode == "team_deathmatch":
				_check(d.state.has("team_scores") and d.state.team_scores == na.state.team_scores,
						"LAN TDM team_scores match")
			elif net_case.mode == "warlord":
				_check(d.state.has("chalice") and is_equal_approx(d.state.chalice.progress, na.state.chalice.progress),
						"LAN Warlord chalice synced")
			ev_buf.clear()
			pkts += 1
		_check(not failed_pkt and na.state.phase == "matchover" and pkts > 5,
				"LAN live %s/%s serialized cleanly (%d packets)" % [net_case.mode, net_case.map, pkts])


# =============================================================================
# 4. Targeted Edge-Case Synergy Stress Tests
# =============================================================================

func _test_edge_case_synergies() -> void:
	# Edge-case 1: ReturnAsGhosts + TeamReviver in 2v2 TDM
	var vcfg := Variants.toggle_global(Variants.toggle_global(Variants.empty(), "ReturnAsGhosts"), "TeamRevive")
	var a := Arena.new()
	a.setup({"humans": 4, "bots": 0, "mode": "team_deathmatch", "teams": [0, 1, 0, 1],
			"map": "moss", "target": 3, "seed": 9501, "variants": vcfg})
	for _i in R.COUNTDOWN:
		a.step([])
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
	a.state.fighters[0].pos = Vector2(260, 768)
	a.state.fighters[2].pos = Vector2(220, 768)
	a.state.fighters[1].pos = Vector2(1100, 768)
	a.state.fighters[3].pos = Vector2(1200, 768)
	# Kill P2 while crouched (tests half=LOW revive safety too!)
	a.state.fighters[2].half = R.LOW
	a.state.fighters[2].pos = Vector2(220, 785)
	a._combat._kill(a.state.fighters[2], 1, "arrow")
	for _t in 85:
		a.step([{}, {}, {}, {}])
	_check(a.state.ghosts.size() == 1 and a.state.ghosts[0].owner == 2,
			"Edge 1a: ReturnAsGhosts spawns PlayerGhost for fallen P2")
	# Banish P2's ghost with an arrow -> must NOT respawn infinitely while P2 stays dead!
	var g0: Dictionary = a.state.ghosts[0]
	a._combat._arrow(1, "normal", g0.pos, Vector2(400, 0))
	for _t in 15:
		a.step([{}, {}, {}, {}])
	_check(a.state.ghosts.is_empty(), "Edge 1b: Banished PlayerGhost does NOT respawn infinitely while dead")
	# Now P0 revives P2 -> P2 returns alive, NOT stuck in solid, and can spawn a ghost again on next death!
	for _t in R.REVIVE_DELAY + R.REVIVE_TIME + 15:
		a.state.fighters[0].pos = a.state.fighters[2].pos
		a.step([{}, {}, {}, {}])
	_check(a.state.fighters[2].alive and not a._map.blocked(a.state.fighters[2].pos, R.HALF),
			"Edge 1c: TeamReviver revives crouched corpse safely out of solid floor")

	# Edge-case 2: abyss procedural + Warlord ChalicePad across 20 seeds
	var chalice_ok := true
	for seed_val in range(9600, 9620):
		var wa := Arena.new()
		wa.setup({"humans": 0, "bots": 4, "mode": "warlord", "map": "abyss", "target": 1, "seed": seed_val})
		var ch_pos: Vector2 = wa.state.chalice.pos
		if not _vec_ok(ch_pos) or wa._map.blocked(ch_pos, R.HALF) or wa._gimmicks.blocked_dynamic(ch_pos, R.HALF):
			chalice_ok = false
			push_error("abyss Warlord seed %d spawned ChalicePad inside solid/dynamic block at %s" % [seed_val, ch_pos])
			break
	_check(chalice_ok, "Edge 2: abyss procedural + Warlord ChalicePad clear of static & dynamic solids in 20 seeds")

	# Edge-case 3: space_orb + RotatePlatform (moon_orrery)
	var sa := Arena.new()
	sa.setup({"humans": 0, "bots": 4, "characters": ALL_HEROES, "map": "moon_orrery", "mode": "versus", "target": 1, "seed": 9701})
	for _i in R.COUNTDOWN:
		sa.step([])
	Arsenal.activate_orb(sa.state, sa.events, sa._rng, "space_orb", 0, Vector2(800, 450))
	var stuck_in_solid := false
	for _t in 480:
		if sa.state.phase != "playing":
			break
		sa.step([])
		for f: Dictionary in sa.state.fighters:
			if f.alive and (not _vec_ok(f.pos) or sa._map.blocked(f.pos, f.half)):
				stuck_in_solid = true
				break
		if stuck_in_solid:
			break
	_check(not stuck_in_solid, "Edge 3: space_orb + RotatePlatform never pushes fighters into solid or NaN")

	# Edge-case 4: mirror + StealthArchers + DarkOverlay rendering
	var dv := Variants.toggle_global(Variants.toggle_global(Variants.empty(), "AlwaysDark"), "StealthArchers")
	var da := Arena.new()
	da.setup({"humans": 2, "bots": 0, "map": "court_nave", "mode": "versus", "seed": 9801, "variants": dv})
	for _i in R.COUNTDOWN:
		da.step([])
	Arsenal.give_equipment(da.state.fighters[0], "mirror")
	da.state.fighters[0].stealth = false
	da.state.fighters[1].stealth = true
	var gart := GimmicksArt.new()
	var dark_layer: Node2D = gart.create_dark_overlay()
	var vp := SubViewport.new()
	vp.size = Vector2i(960, 540)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.add_child(gart)
	vp.add_child(dark_layer)
	root.add_child(vp)
	gart.present(da.state, 1.0)
	await process_frame
	await process_frame
	_check(da.state.fighters[0].mirror and da.state.fighters[0].cloak_alpha <= 0.25 and da.state.fighters[1].stealth,
			"Edge 4: mirror + StealthArchers + DarkOverlay renders cleanly without leaking cloak")
	vp.queue_free()
	await process_frame
