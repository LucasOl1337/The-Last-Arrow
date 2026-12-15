extends SceneTree

## Showcase V1 Extra (Onda 6) — Captura 6 telas complementares em 1920x1080:
##   11-titulo-principal.png
##   12-menu-campanha-expedicoes.png
##   13-menu-provas-48.png
##   14-menu-arquivos.png
##   15-equipes-reviver-e-calice.png
##   16-capitao-e-cataclismo.png
##
## Uso:
##   TLA_SCREENSHOTS=/home/lho/relatorios/the-last-arrow-rea-20261215/provas/showcase-v1 \
##   env -u DISPLAY -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1920x1080x24" \
##   godot --path game --resolution 1920x1080 --rendering-driver opengl3 \
##   --script "$PWD/tools/showcase-v1-extra.gd"

const Game := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const Variants := preload("res://sim/variants.gd")
const Maps := preload("res://sim/maps.gd")
const Trials := preload("res://sim/trials.gd")
const DarkWorld := preload("res://sim/dark_world.gd")
const DT := 1.0 / 120.0

var output := OS.get_environment("TLA_SCREENSHOTS")
var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _shot(file_name: String, save := true) -> Image:
	for _i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if frame == null or frame.get_size() != Vector2i(1920, 1080):
		push_error("Frame inválido em " + file_name)
		failures += 1
		return frame
	if save:
		if frame.save_png(output.path_join(file_name)) != OK:
			push_error("Falha ao salvar " + file_name)
			failures += 1
		else:
			print("TLA_SHOWCASE_EXTRA ", file_name, " ", frame.get_size())
	return frame


func _advance(ticks: int, protect := false) -> void:
	for _i in ticks:
		if protect and game.state.get("phase") == "playing":
			for f: Dictionary in game.state.fighters:
				f.invuln = 1.0
		game._physics_process(DT)
		if protect and game.state.get("phase") == "playing":
			for f: Dictionary in game.state.fighters:
				f.invuln = 0.0
		game._process(DT)


func _wait_playing(max_ticks := 600) -> void:
	var n := 0
	while game.state.get("phase", "") != "playing" and n < max_ticks:
		_advance(1)
		n += 1


func _sync_draw(dt := DT) -> void:
	game._draw_world(game.state, dt)
	game.hud.queue_redraw()


func _run() -> void:
	if output.is_empty():
		output = "/home/lho/relatorios/the-last-arrow-rea-20261215/provas/showcase-v1"
	if DisplayServer.get_name() == "headless":
		printerr("Use um display gráfico (xvfb-run --rendering-driver opengl3).")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)

	game = Game.new()
	root.add_child(game)
	game.set_process_input(false)
	game.set_physics_process(false)
	game.set_process(false)
	game.menu.prefs = game.Preferences.DEFAULTS.duplicate()
	game.menu.prefs.music = 0
	game.menu.prefs.sfx = 0
	game.menu.prefs.names = true
	game._apply_preferences(false)

	# -------------------------------------------------------------------------
	# 11: Menu Principal completo (Duelo, Campanha, Provas, Rede, Arquivos, Opções)
	# -------------------------------------------------------------------------
	game.field.hide()
	game.hud.hide()
	game.mode = "home"
	game.menu.open("title")
	game.menu.focus = "play"
	for _i in 18:
		game.menu._process(1.0 / 30.0)
	game.menu.queue_redraw()
	await _shot("11-titulo-principal.png")

	# -------------------------------------------------------------------------
	# 12: Menu Campanha com Expedição (12 Fendas / Gauntlets / Mundo Fendas) + 3 Dificuldades
	# -------------------------------------------------------------------------
	game.menu._campaign_setup()
	game.menu.config.humans = 2
	game.menu.config.characters = ["kazan", "nyx", "mizu", "storm"]
	game.menu.campaign_expedition = "dark_world"
	game.menu.campaign_dw_idx = DarkWorld.ORDER.find("boss_rush")
	game.menu.config.difficulty_tier = 2 # Lendário
	game.menu._sync_campaign_config()
	game.menu.open("setup")
	game.menu.focus = "expedition"
	for _i in 20:
		game.menu._process(1.0 / 30.0)
	game.menu.queue_redraw()
	await _shot("12-menu-campanha-expedicoes.png")

	# -------------------------------------------------------------------------
	# 13: Menu de 48 Provas em 2 colunas com metas Ouro/Diamante/Mestre
	# -------------------------------------------------------------------------
	game.menu.open("trials")
	# Populate realistic preview medals in memory cache only (does not touch user save)
	game.menu._trials_cache = {
		"version": 1,
		"records": {
			"0-0": {"best_ms": 1480, "medal": "master", "attempts": 5},
			"1-0": {"best_ms": 2120, "medal": "diamond", "attempts": 3},
			"2-0": {"best_ms": 3890, "medal": "diamond", "attempts": 4},
			"3-0": {"best_ms": 5240, "medal": "gold", "attempts": 2},
			"4-0": {"best_ms": 2310, "medal": "master", "attempts": 6},
			"5-0": {"best_ms": 6810, "medal": "gold", "attempts": 2},
			"6-0": {"best_ms": 2480, "medal": "master", "attempts": 4},
			"8-0": {"best_ms": 3620, "medal": "diamond", "attempts": 3},
			"10-0": {"best_ms": 960, "medal": "master", "attempts": 9},
		},
	}
	game.menu.trial_tier = 1
	game.menu.focus = "tr_7" # Corte do Rei I (shows Ouro/Diam/Mestre footer)
	game.menu.queue_redraw()
	await _shot("13-menu-provas-48.png")

	# -------------------------------------------------------------------------
	# 14: Tela de Arquivos com os 4 heróis, prêmios e medalhas
	# -------------------------------------------------------------------------
	game.menu.open("archives")
	game.menu._archive_cache = {
		"matches_played": 42,
		"rounds_played": 186,
		"time_played_sec": 7420.0,
		"wins_by_hero": {"mizu": 12, "storm": 9, "kazan": 11, "nyx": 10},
		"totals": {
			"Kills": 318, "Shots": 1420, "ArrowsCaught": 74,
			"Stomps": 52, "ShieldsBroken": 63, "Revives": 19,
		},
		"kill_stats": {
			"Arrow": 204, "Shock": 28, "Explosion": 41,
			"JumpedOn": 52, "Miasma": 11, "SelfKills": 9, "TeamKills": 4,
		},
		"awards_unlocked": {
			"Sniper": 7, "ArrowThief": 5, "Crusher": 6, "Phantom": 4, "Marksman": 9,
			"Demolisher": 3, "Clutch": 5, "Survivor": 8, "Reaper": 4, "Blademaster": 6,
			"Guardian": 3, "Acrobat": 5, "Quickdraw": 4, "Vengeance": 2, "Unstoppable": 3,
			"LaserMaster": 2, "BrambleKing": 2, "PrismBreaker": 3, "ReviverHero": 4,
			"WarlordChamp": 3, "HeadhunterPro": 5, "Trickshot": 2, "Untouchable": 2, "Veteran": 6,
		},
		"recent_matches": [],
	}
	game.menu._trials_cache = {"completed": 34, "total": 48, "bronze": 34, "gold": 29, "diamond": 18, "master": 9}
	game.menu.archive_tab = 0
	game.menu.focus = "atab_0"
	game.menu.queue_redraw()
	await _shot("14-menu-arquivos.png")

	# -------------------------------------------------------------------------
	# 15a: Combate em Equipes 2v2 com anel de TeamReviver ativo
	# -------------------------------------------------------------------------
	var tdm_cfg := game.menu.DEFAULT_MATCH.duplicate(true)
	tdm_cfg.merge({
		"map": "totem", "mode": "team_deathmatch", "humans": 4, "bots": 0,
		"seed": 1501, "target": 5, "characters": ["mizu", "kazan", "nyx", "storm"],
		"teams": [0, 1, 0, 1], "team_revive": true, "variants": Variants.empty(),
	}, true)
	game._start(tdm_cfg)
	game._demo = true
	_wait_playing()
	_advance(12)
	var tf0: Dictionary = game.state.fighters[0] # Mizu (Team 0 Azul — savior!)
	var tf1: Dictionary = game.state.fighters[1] # Kazan (Team 1 Rubro)
	var tf2: Dictionary = game.state.fighters[2] # Nyx (Team 0 Azul — fallen ally!)
	var tf3: Dictionary = game.state.fighters[3] # Storm (Team 1 Rubro)
	tf0.pos = Vector2(560, 768)
	tf0.vel = Vector2.ZERO
	tf0.facing = 1
	tf0.aim = Vector2(0.95, -0.25).normalized()
	tf2.pos = Vector2(582, 768)
	tf2.vel = Vector2.ZERO
	tf2.invuln = 0.0
	tf2.shield = false
	tf1.pos = Vector2(1060, 560)
	tf1.facing = -1
	tf1.aim = Vector2(-0.92, 0.35).normalized()
	tf3.pos = Vector2(1180, 768)
	tf3.facing = -1
	tf3.aim = Vector2(-0.96, -0.20).normalized()
	# Kill Nyx cleanly so TeamReviver ring activates around her while Mizu channels the revive!
	game.arena._combat._kill(tf2, 1, "arrow")
	# Advance past REVIVE_DELAY and ~65% through REVIVE_TIME so the glowing revive ring & progress arc shine!
	var revive_steps: int = Rules.REVIVE_DELAY + int(Rules.REVIVE_TIME * 0.65)
	for _rt in revive_steps:
		tf0.pos = Vector2(572, 768)
		tf0.vel = Vector2.ZERO
		tf0.invuln = 1.0
		tf1.invuln = 1.0
		tf3.invuln = 1.0
		game.arena.step([
			{"aim": Vector2(0.95, -0.25)},
			{"aim": Vector2(-0.92, 0.35)},
			{},
			{"aim": Vector2(-0.96, -0.20)},
		])
		game.effects.record(game.arena.events)
		_sync_draw(DT)
	var img_tdm := await _shot("15a-equipes-reviver.png", false)

	# -------------------------------------------------------------------------
	# 15b: Modo Cálice (warlord) com ChalicePad & Fantasmas do Cálice ativos
	# -------------------------------------------------------------------------
	var war_cfg := game.menu.DEFAULT_MATCH.duplicate(true)
	war_cfg.merge({
		"map": "moss", "mode": "warlord", "humans": 4, "bots": 0,
		"seed": 1502, "target": 5, "characters": ["kazan", "nyx", "mizu", "storm"],
		"variants": Variants.empty(),
	}, true)
	game._start(war_cfg)
	game._demo = true
	_wait_playing()
	_advance(12)
	var ch_pos: Vector2 = game.state.chalice.pos
	var wf0: Dictionary = game.state.fighters[0] # Kazan holding the chalice!
	var wf1: Dictionary = game.state.fighters[1] # Nyx approaching right
	var wf2: Dictionary = game.state.fighters[2] # Mizu approaching left
	var wf3: Dictionary = game.state.fighters[3] # Storm above
	wf0.pos = ch_pos
	wf0.vel = Vector2.ZERO
	wf0.facing = 1
	wf0.aim = Vector2(0.9, -0.3).normalized()
	wf0.shield = true
	wf1.pos = Maps.wrap_pos(ch_pos + Vector2(270, -40))
	wf1.facing = -1
	wf1.aim = Vector2(-0.95, 0.15).normalized()
	wf2.pos = Maps.wrap_pos(ch_pos + Vector2(-270, -40))
	wf2.facing = 1
	wf2.aim = Vector2(0.95, 0.15).normalized()
	wf3.pos = Maps.wrap_pos(ch_pos + Vector2(180, -210))
	wf3.facing = -1
	wf3.aim = Vector2(-0.7, 0.7).normalized()
	# Hold inside ChalicePad so progress fills to ~62% and ChaliceGhosts spawn visibly!
	for _wt in 145:
		wf0.pos = ch_pos
		wf0.vel = Vector2.ZERO
		for ff: Dictionary in game.state.fighters:
			ff.invuln = 1.0
		game.arena.step([
			{"aim": Vector2(0.9, -0.3)},
			{"aim": Vector2(-0.95, 0.15)},
			{"aim": Vector2(0.95, 0.15)},
			{"aim": Vector2(-0.7, 0.7)},
		])
		game.effects.record(game.arena.events)
		_sync_draw(DT)
	var img_warlord := await _shot("15b-modo-calice.png", false)

	# Compose 15-equipes-reviver-e-calice.png (crisp side-by-side 1920x1080 diptych!)
	if img_tdm != null and img_warlord != null:
		var diptych := Image.create(1920, 1080, false, Image.FORMAT_RGBA8)
		diptych.fill(Color("051216"))
		# Crop center-weighted 952x1060 regions or fit 944x531? Better: fit two crisp full-frame 946x532 panels
		# stacked vertically OR center-cropped 946x1060? Full-frame 946x532 preserves the entire HUD & action without cropping!
		# Let's place left full-frame (948x533) at y=274 and right full-frame (948x533) at y=274? That leaves bars.
		# Even better: crop each 1920x1080 to a crisp 1280x1080 (showing HUD + central action) scaled to 948x800,
		# OR save full 16:9 side-by-side? Wait: 950x534 side-by-side leaves empty space; let's crop the 16:9 frames
		# to 1440x1080 centered on the action (keeping HUD scores + fighters + revive ring / chalice pad crisp)
		# and scale to 950x712 centered vertically, OR better: 1920x1080 with top strip + 2 full 952x536 frames + zoomed inset!
		# Actually, cleanest & highest readability: crop 1200x1080 around action? No, HUD top bar has scores at edges!
		# So keep full 16:9 width in each half (952x536), placed top-left & bottom-right? No, side-by-side 952x536 centered
		# OR 2 full-width crops: top half (1920x536) and bottom half (1920x536)?
		# Wait: full 1920x1080 scaled to 952x536 side-by-side + zoomed detail below each! That fills 1920x1080 with ZERO wasted space AND shows both full HUD AND crisp close-up of the Revive ring & ChalicePad!
		var left_full := img_tdm.duplicate()
		left_full.resize(948, 533, Image.INTERPOLATE_BILINEAR)
		var right_full := img_warlord.duplicate()
		right_full.resize(948, 533, Image.INTERPOLATE_BILINEAR)
		diptych.blit_rect(left_full, Rect2i(Vector2i.ZERO, left_full.get_size()), Vector2i(8, 8))
		diptych.blit_rect(right_full, Rect2i(Vector2i.ZERO, right_full.get_size()), Vector2i(964, 8))
		# Bottom close-ups: Revive ring close-up (left) & ChalicePad close-up (right) at crisp 2x!
		var rev_crop := img_tdm.get_region(Rect2i(420, 620, 640, 360))
		rev_crop.resize(948, 523, Image.INTERPOLATE_NEAREST)
		var ch_crop := img_warlord.get_region(Rect2i(640, 420, 640, 360))
		ch_crop.resize(948, 523, Image.INTERPOLATE_NEAREST)
		diptych.blit_rect(rev_crop, Rect2i(Vector2i.ZERO, rev_crop.get_size()), Vector2i(8, 549))
		diptych.blit_rect(ch_crop, Rect2i(Vector2i.ZERO, ch_crop.get_size()), Vector2i(964, 549))
		if diptych.save_png(output.path_join("15-equipes-reviver-e-calice.png")) != OK:
			failures += 1
		else:
			print("TLA_SHOWCASE_EXTRA 15-equipes-reviver-e-calice.png ", diptych.get_size())

	# -------------------------------------------------------------------------
	# 16: Capitão Espectral (escudo rúnico) + Núcleo do Cataclismo (orbes orbitais AAA)
	# -------------------------------------------------------------------------
	var dw_cfg := {
		"mode": "dark_world", "dark_world": "boss_rush", "difficulty": "hardcore",
		"humans": 2, "bots": 0, "stage": 5, "seed": 1616,
		"characters": ["kazan", "nyx", "mizu", "storm"],
	}
	game._start(dw_cfg)
	game._demo = true
	_wait_playing()
	_advance(12)
	var swarm: Object = game.arena._campaign.swarm
	game.state.monsters.clear()
	game.state.hazards.clear()
	# Position Kazan (left) and Nyx (right) facing the two showcase bosses!
	var f0: Dictionary = game.state.fighters[0]
	var f1: Dictionary = game.state.fighters[1]
	f0.pos = Vector2(260, 718)
	f0.vel = Vector2.ZERO
	f0.facing = 1
	f0.aim = Vector2(0.85, -0.52).normalized()
	f0.wings = true
	f1.pos = Vector2(1340, 718)
	f1.vel = Vector2.ZERO
	f1.facing = -1
	f1.aim = Vector2(-0.85, -0.52).normalized()
	f1.shield = true
	# Spawn Spectral Captain (left-center) and Cataclysm Core (right-center) using real swarm_px AAA sheets!
	swarm.spawn("amaranth_captain", Vector2(540, 390), 20)
	swarm.spawn("cataclysm_core", Vector2(1070, 350), 18)
	var cap: Dictionary = game.state.monsters[0]
	var core: Dictionary = game.state.monsters[1]
	cap.spawn = 0.0
	cap.pos = Vector2(540, 390)
	cap.aim = Vector2(-0.75, 0.65).normalized() # Runic directional shield facing Kazan!
	cap.miasma_x = 85.0
	core.spawn = 0.0
	core.pos = Vector2(1070, 350)
	core.phase = 2
	core.shield_orbs = [
		{"angle": 0.0, "hp": 1, "radius": 14.0, "pos": Vector2.ZERO},
		{"angle": 1.25, "hp": 1, "radius": 14.0, "pos": Vector2.ZERO},
		{"angle": 2.51, "hp": 1, "radius": 14.0, "pos": Vector2.ZERO},
		{"angle": 3.77, "hp": 1, "radius": 14.0, "pos": Vector2.ZERO},
		{"angle": 5.02, "hp": 1, "radius": 14.0, "pos": Vector2.ZERO},
	]
	core.lava_y = Maps.HEIGHT - 56.0
	core.lava_target = Maps.HEIGHT - 56.0
	# Advance 14 ticks so orbital shield orbs compute live positions and boss animations/effects shine!
	for _bt in 14:
		for ff: Dictionary in game.state.fighters:
			ff.invuln = 1.0
		game.arena.step([{"aim": Vector2(0.85, -0.52)}, {"aim": Vector2(-0.85, -0.52)}])
		for ff: Dictionary in game.state.fighters:
			ff.invuln = 0.0
		# Keep clean framing separation between the two bosses
		cap.pos = Vector2(540, 390)
		cap.aim = Vector2(-0.75, 0.65).normalized()
		core.pos = Vector2(1070, 350)
		game.effects.record(game.arena.events)
		_sync_draw(DT)
	await _shot("16-capitao-e-cataclismo.png")

	game.free()
	await create_timer(0.35).timeout
	quit(1 if failures else 0)
