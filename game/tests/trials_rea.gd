extends SceneTree

## REA verification suite for all 48 Trials (Provas de Precisão) across 3 tiers:
## target geometry validation, arrow budgets, real target destruction,
## millisecond stopwatch, 4 medals (Bronze/Ouro/Diamante/Mestre), and
## `user://trials.json` persistence.

const Arena = preload("res://sim/arena.gd")
const Trials = preload("res://sim/trials.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")

var checks := 0
var failures := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(msg)


func _initialize() -> void:
	var save_path := "user://test_trials_rea.json"
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	_catalog_and_tiers()
	_all_48_load_and_play(save_path)
	_medals_and_persistence(save_path)
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	print("Trials REA: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _catalog_and_tiers() -> void:
	_check(Trials.CATALOG.size() == 48, "Must have exactly 48 trials (got %d)" % Trials.CATALOG.size())
	_check(Trials.by_tier(1).size() == 16, "Tier 1 = 16 trials")
	_check(Trials.by_tier(2).size() == 16, "Tier 2 = 16 trials")
	_check(Trials.by_tier(3).size() == 16, "Tier 3 = 16 trials")
	var ids := {}
	for i in Trials.CATALOG.size():
		var info := Trials.info(i)
		_check(not ids.has(info.id), "Unique trial id: " + info.id)
		ids[info.id] = true
		_check(Maps.LAYOUTS.has(info.map), "Valid map layout for trial %s: %s" % [info.id, info.map])
		_check(info.dev_sec < info.diamond_sec and info.diamond_sec < info.gold_sec,
				"Ordered medal thresholds for %s" % info.id)


func _all_48_load_and_play(save_path: String) -> void:
	var completed := 0
	for idx in Trials.CATALOG.size():
		var info := Trials.info(idx)
		var a := Arena.new()
		a.setup({"mode": "trials", "trial_index": idx, "trials_save_path": save_path, "seed": 500 + idx})
		_check(a.state.mode == "trials" and a.state.fighters.size() == 1, "Solo fighter in trial %d" % idx)
		_check(a.state.fighters[0].ammo.size() == info.arrows, "Exact starting arrows in trial %s" % info.id)
		_check(a.state.targets.size() >= 3, "At least 3 targets in trial %s" % info.id)
		if info.arrows <= 1:
			_check(a.state.arrows.size() >= 1, "Collectible arrows placed for low-ammo trial %s" % info.id)
		for t: Dictionary in a.state.targets:
			_check(not a._map.blocked(t.pos, Vector2(Trials.TARGET_RADIUS, Trials.TARGET_RADIUS)),
					"Target spawns in open air in trial %s" % info.id)
		# Finish countdown and step moving targets.
		for _c in Trials.TRIAL_COUNTDOWN + 10:
			a.step([{}])
		_check(a.state.phase == "playing" and a.state.trial.elapsed_ms > 0, "Stopwatch running in trial %s" % info.id)
		# Destroy all targets by stomping / shooting at them to verify completion flow.
		for t: Dictionary in a.state.targets:
			if t.alive:
				a.state.fighters[0].pos = t.pos - Vector2(0, 18.0)
				a.state.fighters[0].vel = Vector2(0, 260.0)
				a.step([{}])
		if a.state.phase == "matchover" and a.state.trial.completed:
			completed += 1
	_check(completed == 48, "All 48 trials completable (completed %d)" % completed)


func _medals_and_persistence(save_path: String) -> void:
	# Verify all 4 medal tiers on Trial 0 (gold=7.5, diamond=3.0, dev=1.7).
	_check(Trials.medal_for_time(0, 1.2) == "master", "Master medal threshold")
	_check(Trials.medal_for_time(0, 2.5) == "diamond", "Diamond medal threshold")
	_check(Trials.medal_for_time(0, 5.0) == "gold", "Gold medal threshold")
	_check(Trials.medal_for_time(0, 12.0) == "bronze", "Bronze medal threshold")

	var sum := Trials.summary(save_path)
	_check(sum.completed == 48 and sum.bronze == 48 and sum.master == 48,
			"All 48 trial records persisted to JSON (got %s)" % [sum])

	# Verify updating with a slower time preserves best_ms, faster time improves it.
	var p2 := "user://test_trials_persist_only.json"
	if FileAccess.file_exists(p2):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p2))
	Trials.record_result("0-0", 6000, "gold", p2)
	var d1 := Trials.load_progress(p2)
	_check(int(d1.records["0-0"].best_ms) == 6000 and d1.records["0-0"].medal == "gold", "Initial record saved")
	Trials.record_result("0-0", 9000, "bronze", p2)
	var d2 := Trials.load_progress(p2)
	_check(int(d2.records["0-0"].best_ms) == 6000 and d2.records["0-0"].medal == "gold", "Slower run keeps best")
	Trials.record_result("0-0", 1500, "master", p2)
	var d3 := Trials.load_progress(p2)
	_check(int(d3.records["0-0"].best_ms) == 1500 and d3.records["0-0"].medal == "master", "Faster run upgrades record and medal")
	if FileAccess.file_exists(p2):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p2))
