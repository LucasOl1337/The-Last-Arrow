extends SceneTree

## REA verification suite for Modes (Headhunters -1 suicide & goals,
## Team Deathmatch + TeamReviver + ShockCircle + NoFriendlyFire,
## Warlord + ChalicePad + ChaliceGhost), 62 MatchStats, 26 KillStats,
## all 72 VersusAwards, and `user://stats.json` persistence.

const Main = preload("res://main.gd")
const Arena = preload("res://sim/arena.gd")
const Awards = preload("res://sim/awards.gd")
const Variants = preload("res://sim/variants.gd")
const R = preload("res://sim/rules.gd")

var checks := 0
var failures := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(msg)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var stats_path := "user://test_stats_rea.json"
	if FileAccess.file_exists(stats_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(stats_path))
	_headhunters_suicide_and_goals()
	_team_deathmatch_and_reviver()
	_warlord_chalice()
	_awards_62_26_72_and_persistence(stats_path)
	await _ui_menus_end_to_end()
	if FileAccess.file_exists(stats_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(stats_path))
	print("Modos & Prêmios REA: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _ui_menus_end_to_end() -> void:
	var app := Main.new()
	root.add_child(app)
	app.set_process_input(false)
	app.set_physics_process(false)
	app.set_process(false)
	await process_frame
	await process_frame
	# Open Setup -> Modificadores -> toggle global, per-player, preset -> back
	app.menu.open("setup")
	await process_frame
	app.menu._activate("variants")
	await process_frame
	_check(app.menu.page == "variants", "Menu Modificadores aberto")
	app.menu._activate("v_0")
	_check(Variants.count_active(app.menu.config.variants) == 1, "Alternar variante global no menu")
	app.menu._activate("vpre_1")
	_check(Variants.is_global(app.menu.config.variants, "SymmetricalTreasure"), "Preset Torneio 1v1 no menu")
	app.menu._key("tab_next")
	await process_frame
	_check(app.menu.variant_cat == 1, "Trocar categoria no menu de Modificadores")
	app.menu._activate("vpre_4")
	_check(Variants.count_active(app.menu.config.variants) == 0, "Preset Limpar Tudo zera variantes")
	# Open Trials -> switch tier -> start trial -> instant retry with R
	app.menu.open("trials")
	await process_frame
	_check(app.menu.page == "trials", "Menu Provas aberto")
	app.menu._activate("tier_2")
	await process_frame
	_check(app.menu.trial_tier == 2, "Trocar Tier nas Provas")
	app.menu._activate("tr_16")
	await process_frame
	_check(app.mode == "playing" and app.state.mode == "trials" and app.state.trial.index == 16,
			"Iniciar Prova pelo menu")
	var retry_ev := InputEventKey.new()
	retry_ev.keycode = KEY_R
	retry_ev.pressed = true
	app._input(retry_ev)
	_check(app.state.tick == 0 and app.state.phase == "countdown", "Tecla R reinicia Prova instantaneamente")
	# Open Archives -> cycle all 4 tabs
	app._home()
	app.menu.open("archives")
	for tab in 4:
		app.menu.archive_tab = tab
		app.menu.queue_redraw()
		await process_frame
	_check(app.menu.page == "archives" and app.menu.archive_tab == 3, "Tela Arquivos renderiza todas as 4 abas")
	app.free()
	await create_timer(.35).timeout


func _headhunters_suicide_and_goals() -> void:
	# Check exact REA goal table across player counts and lengths.
	_check(R.headhunter_goal(2, "standard") == 5, "HH 2p standard = 5")
	_check(R.headhunter_goal(3, "standard") == 8, "HH 3p standard = 8")
	_check(R.headhunter_goal(4, "standard") == 10, "HH 4p standard = 10")
	_check(R.headhunter_goal(4, "instant") == 1, "HH 4p instant = 1")
	_check(R.headhunter_goal(4, "quick") == 5, "HH 4p quick = 5")
	_check(R.headhunter_goal(4, "epic") == 20, "HH 4p epic = 20")

	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "mode": "headhunter", "match_length": "instant", "map": "moss", "seed": 11})
	for _i in R.COUNTDOWN:
		a.step([])
	_check(a.state.goal_mode == "points" and a.state.target == 1, "Headhunter points goal configured")
	# Suicide deducts -1 point!
	a._combat._kill(a.state.fighters[0], 0, "bomb")
	_check(a.state.fighters[0].score == -1, "Headhunter suicide gives -1 pt")
	# Respawn P0, then valid kill awards +1 point and finishes instant match!
	a.state.fighters[0].alive = true
	a._combat._kill(a.state.fighters[0], 1, "arrow")
	a.step([{}, {}])
	_check(a.state.fighters[1].score == 1 and a.state.phase == "matchover" and a.state.winner == 1,
			"Headhunter ends immediately on reaching point goal")


func _team_deathmatch_and_reviver() -> void:
	# 2v2 with NoFriendlyFire & TeamReviver
	var vcfg := Variants.toggle_global(Variants.toggle_global(Variants.empty(), "NoFriendlyFire"), "TeamRevive")
	var a := Arena.new()
	a.setup({"humans": 4, "bots": 0, "mode": "team_deathmatch", "teams": [0, 1, 0, 1],
			"target": 3, "map": "moss", "seed": 22, "variants": vcfg})
	for _i in R.COUNTDOWN:
		a.step([])
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
	# Place teammates P1 (team 0) and P3 (team 0) next to each other; test NoFriendlyFire!
	a.state.fighters[0].pos = Vector2(200, 768)
	a.state.fighters[2].pos = Vector2(260, 768)
	a.state.fighters[1].pos = Vector2(900, 768)
	a.state.fighters[3].pos = Vector2(1050, 768)
	a._combat._hit(a.state.fighters[2], 0, "arrow")
	_check(a._combat.hits.is_empty() and a.state.fighters[2].alive, "NoFriendlyFire blocks teammate damage")

	# Enemy P2 (team 1) kills P3 (team 0). Wait 1.0s delay + 1.0s revive while P1 stands on corpse!
	a._combat._kill(a.state.fighters[2], 1, "arrow")
	_check(not a.state.fighters[2].alive, "Teammate P3 died")
	# Place enemy P2 within ShockCircle radius (160px) to verify knockback!
	a.state.fighters[1].pos = Vector2(360, 768)
	a.state.fighters[0].pos = a.state.fighters[2].pos
	var revived_ev := false
	for _t in R.REVIVE_DELAY + R.REVIVE_TIME + 15:
		a.state.fighters[0].pos = a.state.fighters[2].pos
		a.step([{}, {}, {}, {}])
		for e: Dictionary in a.events:
			if e.type == "revive" and e.actor == 0 and e.target == 2:
				revived_ev = true
	_check(revived_ev and a.state.fighters[2].alive, "TeamReviver revives teammate after 1.0s delay + 1.0s stand")
	_check(a.state.fighters[0].invuln > 0.5, "Savior receives invulnerability on revive")
	_check(a.state.fighters[1].vel.length() > 100.0 or a.state.fighters[1].pos.x > 370.0,
			"ShockCircle repels nearby enemy on revive")

	# Eliminate both team 1 fighters -> team 0 scores!
	a._combat._kill(a.state.fighters[1], 0, "arrow")
	a._combat._kill(a.state.fighters[3], 0, "arrow")
	a.step([{}, {}, {}, {}])
	_check(a.state.team_scores[0] == 1 and a.state.winner_team == 0, "Team Azul scores round win")

	# 3v1 asymmetric TDM bot match runs cleanly to completion.
	var b := Arena.new()
	b.setup({"humans": 0, "bots": 4, "mode": "team_deathmatch", "teams": [0, 0, 0, 1],
			"target": 3, "map": "totem", "seed": 33})
	for _t in 18000:
		b.step([])
		if b.state.phase == "matchover":
			break
	_check(b.state.phase == "matchover" and b.state.winner_team in [0, 1], "3v1 TDM finishes cleanly")


func _warlord_chalice() -> void:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "mode": "warlord", "target": 3, "map": "moss", "seed": 44})
	for _i in R.COUNTDOWN:
		a.step([])
	_check(a.state.has("chalice"), "Warlord spawns ChalicePad")
	var ch: Dictionary = a.state.chalice
	# Stand P1 on ChalicePad for 2.25s (270 ticks) while keeping P1 invuln from ChaliceGhosts.
	var captured := false
	var ghosts_seen := false
	for _t in 290:
		a.state.fighters[0].pos = ch.pos
		a.state.fighters[0].vel = Vector2.ZERO
		a.state.fighters[0].invuln = 2.0
		a.state.fighters[1].pos = Vector2(100, 768)
		a.step([{}, {}])
		if not ch.ghosts.is_empty():
			ghosts_seen = true
		for e: Dictionary in a.events:
			if e.type == "chalice_capture" and e.actor == 0:
				captured = true
		if captured:
			break
	_check(ghosts_seen, "Warlord spawns ChaliceGhost defenders while capturing")
	_check(captured and a.state.winner == 0 and a.state.fighters[0].score == 1,
			"Warlord captures Chalice after 2.25s and awards round point")


func _awards_62_26_72_and_persistence(stats_path: String) -> void:
	_check(Awards.MATCH_STAT_FIELDS.size() == 62, "Exactly 62 MatchStats fields (got %d)" % Awards.MATCH_STAT_FIELDS.size())
	_check(Awards.KILL_STAT_FIELDS.size() == 26, "Exactly 26 KillStats fields (got %d)" % Awards.KILL_STAT_FIELDS.size())
	_check(Awards.CATALOG.size() == 72, "Exactly 72 VersusAwards (got %d)" % Awards.CATALOG.size())
	var seen := {}
	for aw: Dictionary in Awards.CATALOG:
		_check(not seen.has(aw.id), "Unique award id: " + aw.id)
		seen[aw.id] = true
		_check(not str(aw.name).is_empty() and not str(aw.desc).is_empty(), "PT-BR award text: " + aw.id)

	# Verify every single one of the 72 awards evaluates cleanly without errors.
	var tracker := Awards.new()
	tracker.reset(4)
	var fake_state := {
		"mode": "versus", "map": "moss", "round": 3, "tick": 3600, "winner": 0,
		"fighters": [
			{"id": 0, "hero": "mizu", "human": true, "score": 5, "kills": 8, "catches": 4, "stomps": 3},
			{"id": 1, "hero": "storm", "human": true, "score": 2, "kills": 4, "catches": 1, "stomps": 1},
			{"id": 2, "hero": "mizu", "human": false, "score": 1, "kills": 2, "catches": 0, "stomps": 0},
			{"id": 3, "hero": "storm", "human": false, "score": 0, "kills": 0, "catches": 0, "stomps": 0},
		],
	}
	for k: String in Awards.MATCH_STAT_FIELDS:
		tracker.stats[0][k] = 5.0 if tracker.stats[0][k] is float else 5
	tracker.stats[0].Deaths = 0
	tracker.stats[0].FastestKill = 1.2
	tracker.stats[0].LongestShot = 720.0
	tracker.stats[0].Shots = 10
	tracker.stats[0].Hits = 9
	tracker._max_deficit[0] = 3
	tracker._max_deficit[1] = 2
	tracker._victim_matrix[0] = [0, 4, 2, 2]
	tracker._miasma_kills[0] = 2
	tracker._dodge_cd_deaths[1] = 3
	tracker._jump_dodge_count[0] = 20
	tracker.stats[0]["_revenge"] = 3
	tracker.stats[2]["_harmless_rounds"] = 2
	tracker.stats[3].FastestKill = 8.5
	var triggered := 0
	for aw: Dictionary in Awards.CATALOG:
		var res := tracker.evaluate_single(aw.id, fake_state)
		_check(res.has("player") and res.has("strength"), "Award evaluator returns valid dict: " + aw.id)
		if res.player >= 0:
			triggered += 1
	_check(triggered >= 70, "Nearly all 72 awards trigger cleanly on rich stats (triggered %d/72)" % triggered)

	# Full bot match awards + persistence in user://stats.json
	var a := Arena.new()
	a.setup({"humans": 0, "bots": 4, "mode": "versus", "target": 3, "map": "moss", "seed": 99})
	for _t in 20000:
		a.step([])
		if a.state.phase == "matchover":
			break
	_check(a.state.phase == "matchover", "Full match finishes for awards test")
	_check(a.state.awards.size() == 4, "Every fighter receives a post-match award")
	var unique_ids := {}
	for aw: Dictionary in a.state.awards:
		unique_ids[aw.id] = true
	_check(unique_ids.size() == 4, "All 4 fighters receive distinct awards")

	Awards.record_match(a.state, a.state.awards, a.awards_tracker, stats_path)
	var saved := Awards.load_archive(stats_path)
	_check(int(saved.matches_played) == 1 and int(saved.totals.Kills) >= 3, "Stats persisted to JSON archive")
	_check(saved.awards_unlocked.size() == 4 and saved.recent_matches.size() == 1, "Unlocked awards and match history persisted")
