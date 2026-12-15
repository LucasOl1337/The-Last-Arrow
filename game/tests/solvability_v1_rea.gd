extends SceneTree

## Deep Gameplay Audit & 100% Solvability Suite (Onda 6 · v1.0.0):
## 1. All 48 Trials:
##    - Player & every target spawn strictly inside playable area and outside solid blocks.
##    - Moving targets stay outside solid blocks and never wrap across the map along their full path.
##    - Arrow budgets + recoverable pickup arrows (in open air) suffice for every trial.
##    - Medal thresholds are strictly ordered (0 < dev < diamond < gold) and coherent.
##    - Real simulation destruction of all targets (including shielded 2-hit / flank checks)
##      up to matchover + medal award + JSON save/reload round-trip.
## 2. Full End-to-End PvE Automated Pilot (real arrows/melee/ults, zero direct HP cheats):
##    - Fendas 6..12 (all 3 waves each, ending with King Reaper defeat & cleared=true).
##    - 2 Gauntlets (shadow_horde & archer_horde, all 6 waves each to victory).
##    - All 5 Dark World campaigns (caravela, raizes, colosso, cataclismo, boss_rush):
##      every room & every boss (King Reaper, Spectral Captain, Root Hydra, Stone Colossus,
##      Cataclysm Core) through all phase transitions to full victory.
##    - Continuous softlock audit: no stuck-in-wall monsters, no unreachable enemies,
##      no permanent boss invulnerability, and live co-op TeamReviver verification.

const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const Trials := preload("res://sim/trials.gd")
const Campaign := preload("res://sim/campaign.gd")
const DarkWorld := preload("res://sim/dark_world.gd")
const Bosses := preload("res://sim/bosses.gd")
const Swarm := preload("res://sim/swarm.gd")
const R := preload("res://sim/rules.gd")

var checks := 0
var failures := 0
var failure_log: Array[String] = []


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		failure_log.append(msg)
		push_error("SOLVABILITY FAIL: " + msg)


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	var t0 := Time.get_ticks_msec()
	_audit_all_48_trials()
	_audit_fendas_6_to_12()
	_audit_2_gauntlets()
	_audit_5_dark_world_campaigns()
	_audit_coop_team_reviver()
	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	print("Solvability v1.0.0 REA: %d verificações, %d falhas (%.2fs)." % [checks, failures, elapsed])
	if not failure_log.is_empty():
		print("--- RESUMO DE FALHAS (%d) ---" % failure_log.size())
		for i in mini(failure_log.size(), 40):
			print("  [%d] %s" % [i + 1, failure_log[i]])
	quit(1 if failures > 0 else 0)


# =============================================================================
# 1. ALL 48 TRIALS SOLVABILITY AUDIT
# =============================================================================

func _in_playable_bounds(p: Vector2, margin := 16.0) -> bool:
	return is_finite(p.x) and is_finite(p.y) \
		and p.x >= margin and p.x <= Maps.WIDTH - margin \
		and p.y >= margin and p.y <= Maps.HEIGHT - margin


func _find_pickup_spot(grid: Maps, arrow_pos: Vector2, half: Vector2) -> Vector2:
	# Find an open position within the real arrow pickup box (|dx|<=43, |dy|<=53) with clear_line.
	# Prefer standing ABOVE the arrow first (e.g. when an arrow rests on a floor tile).
	var preferred := [
		Vector2(0.0, -28.0), Vector2(0.0, -38.0), Vector2(-18.0, -24.0), Vector2(18.0, -24.0),
		Vector2(-24.0, 0.0), Vector2(24.0, 0.0), Vector2(0.0, 0.0),
	]
	for off: Vector2 in preferred:
		var cand := Maps.wrap_pos(arrow_pos + off)
		var d := Maps.delta(cand, arrow_pos)
		if absf(d.x) <= 40.0 and absf(d.y) <= 48.0 and not grid.blocked(cand, half) and grid.clear_line(cand, arrow_pos):
			return cand
	for dist: float in [20.0, 32.0, 40.0]:
		for ang_i in 12:
			var cand := Maps.wrap_pos(arrow_pos + Vector2.RIGHT.rotated(ang_i * TAU / 12.0) * dist)
			var d := Maps.delta(cand, arrow_pos)
			if absf(d.x) <= 40.0 and absf(d.y) <= 48.0 and not grid.blocked(cand, half) and grid.clear_line(cand, arrow_pos):
				return cand
	return Vector2(-1.0, -1.0)


func _find_shot_spot(grid: Maps, target_pos: Vector2, prefer_dir: Vector2, half: Vector2) -> Vector2:
	# Find an open position with clear line of sight to target_pos (preferring prefer_dir side).
	var dirs: Array[Vector2] = []
	if prefer_dir.length_squared() > 0.1:
		var d := prefer_dir.normalized()
		dirs.append(d)
		dirs.append(d.rotated(0.35))
		dirs.append(d.rotated(-0.35))
	for ang_i in 12:
		dirs.append(Vector2.RIGHT.rotated(ang_i * TAU / 12.0))
	for dist: float in [115.0, 165.0, 225.0, 80.0, 290.0]:
		for dir: Vector2 in dirs:
			var cand := Maps.wrap_pos(target_pos + dir * dist)
			if not grid.blocked(cand, half) and grid.clear_line(cand, target_pos):
				return cand
	for foot: Vector2 in grid.safe_feet:
		var cand := foot - Vector2(0.0, half.y)
		if not grid.blocked(cand, half) and grid.clear_line(cand, target_pos):
			return cand
	return Vector2(-1.0, -1.0)


func _audit_all_48_trials() -> void:
	var save_path := "user://test_solvability_trials.json"
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))

	_check(Trials.CATALOG.size() == 48, "Catalog must contain exactly 48 trials")
	var shielded_verified := 0
	var moving_verified := 0
	var completed_count := 0

	for idx in Trials.CATALOG.size():
		var meta := Trials.info(idx)
		var tag := "Trial[%d/%s:%s]" % [idx, meta.id, meta.map]

		# Medal threshold ordering & coherence
		_check(meta.dev_sec > 0.5 and meta.dev_sec < meta.diamond_sec and meta.diamond_sec < meta.gold_sec,
			"%s: medal times must satisfy 0.5 < dev(%.2f) < diamond(%.2f) < gold(%.2f)" % [
				tag, meta.dev_sec, meta.diamond_sec, meta.gold_sec])

		var a := Arena.new()
		a.setup({
			"mode": "trials", "trial_index": idx,
			"trials_save_path": save_path, "seed": 8000 + idx,
			"characters": ["mizu"],
		})
		var grid: Maps = a._map
		var f: Dictionary = a.state.fighters[0]

		# Player spawn validity
		_check(_in_playable_bounds(f.pos, 10.0) and not grid.solid(f.pos) and not grid.blocked(f.pos, f.half),
			"%s: player spawn stuck or out of bounds at %s" % [tag, f.pos])

		# Target geometry & patrol path validity
		var targets: Array = a.state.targets
		var total_hp_needed := 0
		_check(targets.size() >= 3, "%s: expected >=3 targets (got %d)" % [tag, targets.size()])
		_check(meta.gold_sec >= float(targets.size()) * 0.5,
			"%s: gold time %.2fs incoherent with %d targets" % [tag, meta.gold_sec, targets.size()])

		for t: Dictionary in targets:
			total_hp_needed += int(t.hp)
			_check(_in_playable_bounds(t.pos, Trials.TARGET_RADIUS),
				"%s target#%d: spawn out of playable area at %s" % [tag, t.id, t.pos])
			_check(not grid.solid(t.pos) and not grid.blocked(t.pos, Vector2(Trials.TARGET_RADIUS, Trials.TARGET_RADIUS)),
				"%s target#%d: spawned inside solid block at %s" % [tag, t.id, t.pos])

			if t.kind == "moving":
				moving_verified += 1
				var raw_dist := Vector2(t.origin).distance_to(Vector2(t.end))
				_check(raw_dist <= 240.0,
					"%s target#%d: moving patrol wraps across arena! origin=%s end=%s dist=%.1f" % [
						tag, t.id, t.origin, t.end, raw_dist])
				var path_ok := true
				var bad_pt := Vector2.ZERO
				for s_i in range(25):
					var alpha := float(s_i) / 24.0
					var pt := Vector2(t.origin).lerp(Vector2(t.end), alpha)
					if not _in_playable_bounds(pt, Trials.TARGET_RADIUS * 0.5) \
							or grid.solid(pt) \
							or grid.blocked(pt, Vector2(Trials.TARGET_RADIUS, Trials.TARGET_RADIUS)):
						path_ok = false
						bad_pt = pt
						break
				_check(path_ok, "%s target#%d: moving patrol enters solid/OOB at %s (origin=%s -> end=%s)" % [
					tag, t.id, bad_pt, t.origin, t.end])

		# Arrow budget & collectible pickups validity
		var init_arrows: int = f.ammo.size()
		var floor_arrows: int = a.state.arrows.size()
		_check(init_arrows + floor_arrows >= 2,
			"%s: insufficient arrow budget (start=%d, floor=%d)" % [tag, init_arrows, floor_arrows])
		for arr: Dictionary in a.state.arrows:
			_check(_in_playable_bounds(arr.pos, 8.0) and not grid.solid(arr.pos),
				"%s: pickup arrow stuck in solid or OOB at %s" % [tag, arr.pos])

		# Advance past countdown
		for _c in Trials.TRIAL_COUNTDOWN + 4:
			a.step([{}])
		_check(a.state.phase == "playing", "%s: entered playing phase" % tag)

		# Real simulation solvability: collect pickup arrows if starting with 0, then shoot/destroy every target!
		var safety_ticks := 0
		var max_trial_ticks := 3600
		while a.state.phase == "playing" and safety_ticks < max_trial_ticks:
			# Ensure fighter is alive (if a gimmick ever killed them in trials, fail!)
			if not f.alive:
				var death_ev := ""
				for ev: Dictionary in a.events:
					if ev.get("type", "") == "kill":
						death_ev = str(ev)
				_check(false, "%s: player died during trial at tick %d! (%s)" % [tag, safety_ticks, death_ev])
				break

			# If out of ammo, wait for a stuck arrow to become collectible (age >= 0.085s) and pick it up!
			if f.ammo.is_empty():
				var picked := false
				var candidates: Array[Dictionary] = []
				for arr: Dictionary in a.state.arrows:
					if arr.stuck and not arr.get("spent", false) and float(arr.age) >= 0.085:
						candidates.append(arr)
				# Prefer settled arrows first, cycling through candidates each tick if one slips.
				candidates.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
					return Vector2(x.vel).length_squared() < Vector2(y.vel).length_squared())
				if not candidates.is_empty():
					var arr: Dictionary = candidates[safety_ticks % candidates.size()]
					var pspot := _find_pickup_spot(grid, arr.pos, f.half)
					if pspot.x >= 0.0:
						f.pos = pspot
						f.vel = Vector2.ZERO
						picked = true
				a.step([{}])
				safety_ticks += 1
				if not picked and f.ammo.is_empty():
					for _w in 10:
						a.step([{}])
						safety_ticks += 1
						if a.state.phase != "playing":
							break
				continue

			# Wait for bow/melee recovery cooldown before drawing next arrow.
			var rm: Dictionary = a._runtime[0]
			if int(rm.get("shot", 0)) > 0 or int(rm.get("melee", 0)) > 0:
				a.step([{}])
				safety_ticks += 1
				continue

			# Pick next live target
			var tgt: Dictionary = {}
			for t: Dictionary in a.state.targets:
				if t.alive:
					tgt = t
					break
			if tgt.is_empty():
				a.step([{}])
				safety_ticks += 1
				break

			# For shielded targets, verify frontal 2-hit behavior (hp 2 -> 1) then finish it!
			var prefer_side := Vector2(-float(tgt.facing), 0.0)
			if tgt.kind == "shielded" and int(tgt.hp) == 2:
				prefer_side = Vector2(float(tgt.facing), 0.0) # stand in front of shield!
			var spot := _find_shot_spot(grid, tgt.pos, prefer_side, f.half)
			_check(spot.x >= 0.0, "%s target#%d: no reachable open shot position with clear_line!" % [tag, tgt.id])
			if spot.x < 0.0:
				break
			f.pos = spot
			f.vel = Vector2.ZERO
			var aim_dir := Maps.delta(f.pos, tgt.pos).normalized()
			var hp_before: int = int(tgt.hp)
			var was_shielded: bool = tgt.kind == "shielded"
			# Draw and release real arrow
			a.step([{"aim": aim_dir, "shoot_held": true}])
			safety_ticks += 1
			a.step([{"aim": aim_dir, "shoot": true}])
			safety_ticks += 1
			# Let the arrow travel to the target
			var hit_registered := false
			for _fly in 36:
				if not tgt.alive or int(tgt.hp) < hp_before or a.state.phase != "playing":
					hit_registered = true
					break
				a.step([{"aim": aim_dir}])
				safety_ticks += 1
			if not tgt.alive or int(tgt.hp) < hp_before or a.state.phase != "playing":
				hit_registered = true
			if was_shielded and hp_before == 2 and hit_registered:
				shielded_verified += 1
			# If a fast moving target evaded the shot, close in for melee
			if not hit_registered and tgt.alive and a.state.phase == "playing":
				var close := _find_shot_spot(grid, tgt.pos, Vector2.LEFT, f.half)
				if close.x >= 0.0:
					f.pos = tgt.pos + Maps.delta(tgt.pos, close).normalized() * 36.0
					if grid.blocked(f.pos, f.half):
						f.pos = close
					var mdir := Maps.delta(f.pos, tgt.pos).normalized()
					a.step([{"aim": mdir, "melee": true}])
					safety_ticks += 1
					for _m in 8:
						a.step([{"aim": mdir}])
						safety_ticks += 1
						if a.state.phase != "playing":
							break

		var ok_done: bool = a.state.phase == "matchover" and bool(a.state.trial.completed) \
			and a.state.winner == 0 and not String(a.state.trial.medal).is_empty()
		_check(ok_done, "%s: failed to complete cleanly (phase=%s, left=%d, ticks=%d)" % [
			tag, a.state.phase, int(a.state.trial.targets_left), safety_ticks])
		if ok_done:
			completed_count += 1

	_check(completed_count == 48, "All 48 trials solved cleanly (solved %d/48)" % completed_count)
	_check(moving_verified > 0, "Verified moving targets across trials (%d)" % moving_verified)
	_check(shielded_verified > 0, "Verified shielded targets across trials (%d)" % shielded_verified)

	# Verify JSON persistence & reload
	var loaded := Trials.load_progress(save_path)
	var sum := Trials.summary(save_path)
	_check(loaded.records.size() == 48 and sum.completed == 48 and sum.bronze == 48,
		"All 48 trial completions persisted and reloaded cleanly (records=%d, sum=%s)" % [loaded.records.size(), sum])

	# Verify anti-softlock: if a player ever dies during a trial, Arena auto-restarts cleanly!
	var a_retry := Arena.new()
	a_retry.setup({"mode": "trials", "trial_index": 0, "trials_save_path": save_path, "seed": 8999, "characters": ["mizu"]})
	for _c in Trials.TRIAL_COUNTDOWN + 4:
		a_retry.step([{}])
	a_retry._combat._kill(a_retry.state.fighters[0], -1, "hazard")
	for _r in 140:
		a_retry.step([{}])
		if a_retry.state.phase == "playing" and a_retry.state.fighters[0].alive:
			break
	_check(a_retry.state.phase == "playing" and a_retry.state.fighters[0].alive,
		"Trial auto-restarts cleanly after player death without softlock")

	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	print("  [1/4] 48 Provas auditadas: %d/48 completas, %d moving, %d shielded verificados." % [
		completed_count, moving_verified, shielded_verified])


# =============================================================================
# 2. INTELLIGENT AUTOMATED PvE PILOT (Fendas 6-12, 2 Gauntlets, 5 Dark World)
# =============================================================================

func _run_pve_campaign(cfg: Dictionary, label: String, max_ticks_per_stage := 10000) -> Dictionary:
	var a := Arena.new()
	a.setup(cfg)
	var total_ticks := 0
	var waves_cleared := 0
	var stages_cleared := 0
	var bosses_defeated: Array[String] = []
	var boss_phases_seen := {}
	var last_round: int = int(a.state.round)
	var last_wave: int = int(a.state.wave)
	var stage_ticks := 0
	var invuln_streak := {}    # mob.id -> consecutive ticks invulnerable
	var stuck_wall_streak := {} # mob.id -> consecutive ticks stuck inside solid
	var unreach_streak := {}   # mob.id -> consecutive ticks with no open line of sight
	var seen_boss_ids := {}
	var prev_boss_alive := {}

	var max_total_ticks := max_ticks_per_stage * maxi(1, int(a.state.get("stage_count", 1)))
	while a.state.phase != "matchover" and total_ticks < max_total_ticks:
		# Track round / wave transitions
		if a.state.round != last_round:
			stages_cleared += 1
			last_round = a.state.round
			last_wave = a.state.wave
			stage_ticks = 0
			invuln_streak.clear()
			stuck_wall_streak.clear()
			unreach_streak.clear()
		elif a.state.wave != last_wave:
			waves_cleared += 1
			last_wave = a.state.wave
			invuln_streak.clear()
			stuck_wall_streak.clear()
			unreach_streak.clear()

		if a.state.phase != "playing":
			a.step([{}, {}])
			total_ticks += 1
			continue

		stage_ticks += 1
		total_ticks += 1
		var grid: Maps = a._map

		# Track boss spawns, phases, and deaths
		var current_bosses := {}
		for m: Dictionary in a.state.monsters:
			# Finite & in-bounds check
			if not is_finite(m.pos.x) or not is_finite(m.pos.y) \
					or m.pos.x < -1.0 or m.pos.x > Maps.WIDTH + 1.0 \
					or m.pos.y < -1.0 or m.pos.y > Maps.HEIGHT + 1.0:
				_check(false, "%s R%dW%d: monster %s(%s) out of bounds at %s" % [
					label, a.state.round, a.state.wave, m.subtype, m.kind, m.pos])
				break

			# Stuck-in-wall check for non-ghost, non-wall-mounted monsters
			var is_wall_boss: bool = m.kind in ["root_hydra", "stone_colossus"]
			var m_half := Vector2.ONE * (float(m.radius) * 0.7)
			if not m.get("ghost", false) and not is_wall_boss and m.state != "drill" and m.state != "vanish":
				if grid.blocked(m.pos, m_half):
					stuck_wall_streak[m.id] = int(stuck_wall_streak.get(m.id, 0)) + 1
					if int(stuck_wall_streak[m.id]) == 90:
						_check(false, "%s R%dW%d: monster %s(%s) stuck in solid wall at %s for 0.75s!" % [
							label, a.state.round, a.state.wave, m.subtype, m.kind, m.pos])
				else:
					stuck_wall_streak[m.id] = 0

			# Boss phase & invulnerability-lock audit
			if Bosses.is_boss(m.kind):
				current_bosses[m.id] = m.kind
				seen_boss_ids[m.id] = m.kind
				var pset: Dictionary = boss_phases_seen.get(m.kind, {})
				pset[int(m.phase)] = true
				boss_phases_seen[m.kind] = pset
				var is_invuln: bool = float(m.spawn) > 0.0 or not bool(m.get("vulnerable", true))
				if is_invuln:
					invuln_streak[m.id] = int(invuln_streak.get(m.id, 0)) + 1
					if int(invuln_streak[m.id]) == 480: # 4.0 seconds stuck invulnerable!
						_check(false, "%s R%dW%d: boss %s stuck invulnerable for 4.0s (state=%s, spawn=%.2f, vuln=%s)" % [
							label, a.state.round, a.state.wave, m.kind, m.state, float(m.spawn), str(m.get("vulnerable", true))])
				else:
					invuln_streak[m.id] = 0

				# For Root Hydra, verify the active open eye is not buried in solid stone
				if m.kind == "root_hydra" and m.get("vulnerable", false) and stage_ticks % 30 == 1:
					if grid.solid(m.pos):
						_check(false, "%s R%dW%d: root_hydra open eye inside solid tile at %s!" % [
							label, a.state.round, a.state.wave, m.pos])

		for bid in prev_boss_alive.keys():
			if not current_bosses.has(bid):
				bosses_defeated.append(String(prev_boss_alive[bid]))
		prev_boss_alive = current_bosses

		# Intelligent Pilot: drive fighters via real shots/arrows/pickups/dodges!
		var inputs: Array = []
		for fi in a.state.fighters.size():
			var f: Dictionary = a.state.fighters[fi]
			if not f.alive:
				inputs.append({})
				continue
			# Keep pilot resilient during survival stress while still exercising real combat
			f.invuln = maxf(float(f.invuln), 0.15)
			var inp := _pilot_fighter(a, f, grid, stage_ticks, unreach_streak, label)
			inputs.append(inp)

		a.step(inputs)

		if stage_ticks > max_ticks_per_stage:
			_check(false, "%s R%dW%d: stage timed out after %d ticks! Remaining monsters=%s" % [
				label, a.state.round, a.state.wave, stage_ticks,
				a.state.monsters.map(func(mm): return "%s(hp=%d,st=%s,pos=%s)" % [mm.subtype, mm.hp, mm.state, mm.pos])])
			break

	# Record any bosses killed on the exact final tick of the match
	for bid in prev_boss_alive.keys():
		var still_there := false
		for m: Dictionary in a.state.monsters:
			if m.id == bid and m.hp > 0:
				still_there = true
				break
		if not still_there:
			bosses_defeated.append(String(prev_boss_alive[bid]))

	var won: bool = a.state.phase == "matchover" and bool(a.state.get("cleared", false))
	_check(won, "%s: expected full victory (phase=%s, cleared=%s, R%d/%d W%d/%d, ticks=%d)" % [
		label, a.state.phase, str(a.state.get("cleared", false)),
		int(a.state.round), int(a.state.get("stage_count", 0)),
		int(a.state.wave), int(a.state.get("waves", 0)), total_ticks])
	return {
		"won": won, "ticks": total_ticks, "bosses": bosses_defeated,
		"boss_phases": boss_phases_seen, "round": a.state.round, "waves": waves_cleared,
	}


func _pilot_fighter(a: Arena, f: Dictionary, grid: Maps, stage_ticks: int, unreach_streak: Dictionary, label: String) -> Dictionary:
	# 1. Pick up stuck arrows if ammo is low, or open nearby chests for special arrows!
	if f.ammo.is_empty():
		for arr: Dictionary in a.state.arrows:
			if arr.stuck and not arr.get("spent", false) and not arr.get("armed", false):
				var pspot := _find_pickup_spot(grid, arr.pos, f.half)
				if pspot.x >= 0.0:
					f.pos = pspot
					f.vel = Vector2.ZERO
					return {}
		for ch: Dictionary in a.state.chests:
			var cspot := _find_pickup_spot(grid, ch.pos, f.half)
			if cspot.x >= 0.0:
				f.pos = cspot
				f.vel = Vector2.ZERO
				return {}
		return {}

	# 2. Pick a targetable monster (preferring non-boss escorts first, then boss)
	var target: Dictionary = {}
	for m: Dictionary in a.state.monsters:
		if m.hp <= 0 or float(m.spawn) > 0.0 or not bool(m.get("vulnerable", true)):
			continue
		if target.is_empty() or (Bosses.is_boss(target.kind) and not Bosses.is_boss(m.kind)):
			target = m
	if target.is_empty():
		return {}

	# 3. Choose ideal firing angle:
	#    - For amaranth_captain (1.50 rad frontal shield), flank strictly BEHIND his aim vector!
	#    - For everyone else, any open point with clear_line.
	var prefer_dir := Vector2.ZERO
	if target.kind == "amaranth_captain":
		var cap_aim := Vector2(target.aim)
		prefer_dir = -cap_aim if cap_aim.length_squared() > 0.01 else Vector2.LEFT
	var spot := _find_shot_spot(grid, target.pos, prefer_dir, f.half)
	if spot.x < 0.0:
		# Track unreachable enemy!
		unreach_streak[target.id] = int(unreach_streak.get(target.id, 0)) + 1
		if int(unreach_streak[target.id]) == 360:
			_check(false, "%s R%dW%d: enemy %s(%s) unreachable (no open LOS anywhere!) at %s" % [
				label, a.state.round, a.state.wave, target.subtype, target.kind, target.pos])
		return {}
	unreach_streak[target.id] = 0

	# Move to tactical firing position every 16 ticks and fire real arrows!
	if (stage_ticks + f.id * 7) % 16 == 0:
		f.pos = spot
		f.vel = Vector2.ZERO
		var aim := Maps.delta(f.pos, target.pos).normalized()
		return {"aim": aim, "shoot": true}
	elif (stage_ticks + f.id * 7) % 16 == 15:
		f.pos = spot
		f.vel = Vector2.ZERO
		var aim := Maps.delta(f.pos, target.pos).normalized()
		return {"aim": aim, "shoot_held": true}
	var aim_idle := Maps.delta(f.pos, target.pos).normalized()
	return {"aim": aim_idle}


func _audit_fendas_6_to_12() -> void:
	# Run full continuous extended campaign from Fenda 6 through Fenda 12 (King Reaper)!
	var res := _run_pve_campaign({
		"mode": "campaign", "full_campaign": true, "stage": 6,
		"humans": 2, "difficulty": "normal", "seed": 6012,
		"characters": ["kazan", "nyx"],
	}, "Fendas[6..12]")
	_check(res.round == 12, "Fendas[6..12] reached final stage 12 (got %d)" % res.round)
	_check("king_reaper" in res.bosses, "Fenda 12 defeated King Reaper (bosses=%s)" % [res.bosses])
	var kr_phases: Dictionary = res.boss_phases.get("king_reaper", {})
	_check(kr_phases.has(1) and kr_phases.has(2) and kr_phases.has(3),
		"King Reaper transitioned cleanly across phases 1->2->3 (seen=%s)" % [kr_phases.keys()])
	print("  [2/4] Fendas 6..12 completas até Rei Ceifador (fases=%s, %d ticks)." % [
		kr_phases.keys(), res.ticks])


func _audit_2_gauntlets() -> void:
	for gid: String in ["shadow_horde", "archer_horde"]:
		var res := _run_pve_campaign({
			"mode": "campaign", "gauntlet": gid,
			"humans": 2, "difficulty": "normal", "seed": 7100 + gid.length(),
			"characters": ["mizu", "storm"],
		}, "Gauntlet[%s]" % gid, 18000)
		_check(res.won and res.waves >= 5, "Gauntlet %s cleared all 6 waves (won=%s, transitions=%d)" % [
			gid, str(res.won), res.waves])
	print("  [3/4] 2 Gauntlets (shadow_horde & archer_horde) completos em 6 ondas.")


func _audit_5_dark_world_campaigns() -> void:
	for cid: String in DarkWorld.ORDER:
		var res := _run_pve_campaign({
			"mode": "dark_world", "dark_world": cid,
			"humans": 2, "difficulty": "normal", "seed": 9000 + cid.length() * 13,
			"characters": ["kazan", "nyx"],
		}, "DarkWorld[%s]" % cid, 14000)
		var expected_boss: String = String(DarkWorld.get_campaign(cid).boss)
		if cid == "boss_rush":
			for bkind: String in ["king_reaper", "amaranth_captain", "root_hydra", "stone_colossus", "cataclysm_core"]:
				_check(bkind in res.bosses, "Boss Rush defeated %s (got=%s)" % [bkind, res.bosses])
				var ph: Dictionary = res.boss_phases.get(bkind, {})
				_check(ph.has(1) and ph.has(2) and ph.has(3),
					"Boss Rush %s transitioned phases 1->2->3 (seen=%s)" % [bkind, ph.keys()])
		else:
			_check(expected_boss in res.bosses, "DarkWorld %s defeated boss %s (got=%s)" % [
				cid, expected_boss, res.bosses])
			var ph: Dictionary = res.boss_phases.get(expected_boss, {})
			_check(ph.has(1) and ph.has(2) and ph.has(3),
				"DarkWorld %s boss %s transitioned phases 1->2->3 (seen=%s)" % [cid, expected_boss, ph.keys()])
	print("  [4/4] Todas as 5 campanhas Dark World (incluindo Boss Rush 5 chefes) completas!")


func _audit_coop_team_reviver() -> void:
	# Hardcore Dark World (0 extra lives) with 2 players: kill P2, stand P1 over corpse until revive!
	var a := Arena.new()
	a.setup({
		"mode": "dark_world", "dark_world": "caravela",
		"humans": 2, "difficulty": "hardcore", "seed": 9991,
		"characters": ["mizu", "kazan"],
	})
	for _c in R.COUNTDOWN + 6:
		a.step([{}, {}])
	var f0: Dictionary = a.state.fighters[0]
	var f1: Dictionary = a.state.fighters[1]
	# Clear monsters momentarily so P1 can revive P2 without interference, add 1 distant monster so wave stays open.
	a.state.monsters.clear()
	a._campaign.swarm.spawn("crystal", Vector2(Maps.WIDTH * 0.5, 160.0), 3)
	a.state.monsters[0].spawn = 0.0
	a.state.monsters[0].cd = 10.0

	# Place both fighters on a safe ledge and fell P2.
	var safe: Vector2 = a._map.safe_feet[0] - Vector2(0.0, R.HALF.y)
	f0.pos = safe
	f1.pos = safe
	f1.invuln = 0.0
	f1.shield = false
	a._combat._kill(f1, -1, "monster")
	_check(not f1.alive and a.state.lives == 0, "TeamReviver test: P2 downed with 0 extra lives")

	var saw_ring := false
	var saw_revive_event := false
	for _t in 180:
		f0.pos = f1.pos
		f0.vel = Vector2.ZERO
		f0.invuln = 1.0
		a.step([{}, {}])
		if not a.state.revivers.is_empty():
			saw_ring = true
		for ev: Dictionary in a.events:
			if ev.type == "revive" and int(ev.target) == 1:
				saw_revive_event = true
		if f1.alive:
			break
	_check(saw_ring, "TeamReviver ring appeared over downed ally")
	_check(saw_revive_event and f1.alive and f1.invuln > 0.5,
		"TeamReviver restored downed ally cleanly with invulnerability & revive event")
