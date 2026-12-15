extends SceneTree

## Showcase V1 — Captura screenshots reais em alta nitidez (1920x1080) de todos
## os novos sistemas TowerFall-REA do The Last Arrow.
##
## Uso:
##   TLA_SCREENSHOTS=/home/lho/relatorios/the-last-arrow-rea-20261215/provas/showcase-v1 \
##   env -u DISPLAY -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1920x1080x24" \
##   godot --path game --resolution 1920x1080 --rendering-driver opengl3 \
##   --script "$PWD/tools/showcase-v1.gd"
const Game := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const Arsenal := preload("res://sim/arsenal.gd")
const Variants := preload("res://sim/variants.gd")
const Awards := preload("res://sim/awards.gd")
const Maps := preload("res://sim/maps.gd")
const DT := 1.0 / 120.0

var output := OS.get_environment("TLA_SCREENSHOTS")
var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _shot(file_name: String) -> Image:
	for _i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if frame == null or frame.get_size() != Vector2i(1920, 1080):
		push_error("Frame inválido em " + file_name)
		failures += 1
		return frame
	if frame.save_png(output.path_join(file_name)) != OK:
		push_error("Falha ao salvar " + file_name)
		failures += 1
	else:
		print("TLA_SHOWCASE ", file_name, " ", frame.get_size())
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


func _start_versus(map_id: String, seed_val: int, chars := ["mizu", "storm", "kazan", "nyx"], bots := 4, humans := 0) -> void:
	var cfg := game.menu.DEFAULT_MATCH.duplicate(true)
	cfg.merge({
		"map": map_id, "mode": "versus", "humans": humans, "bots": bots,
		"seed": seed_val, "target": 5, "characters": chars,
		"variants": Variants.empty(),
	}, true)
	game._start(cfg)
	game._demo = true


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
	# 01: Seleção dos 4 Heróis (Mizu, Storm Dragon, Kazan, Nyx + retratos HD)
	# -------------------------------------------------------------------------
	game.menu.config.merge({
		"humans": 1, "bots": 3, "map": "forge", "mode": "versus",
		"characters": ["mizu", "storm", "kazan", "nyx"],
		"variants": Variants.empty(),
	}, true)
	game.menu.open("setup")
	game.menu.focus = "p2"
	for _i in 24:
		game.menu._process(1.0 / 30.0)
	game.menu.queue_redraw()
	await _shot("01-selecao-4-herois.png")

	# -------------------------------------------------------------------------
	# 02: Kazan (Salto da Fênix) + Nyx (Fenda Astral) em ação na arena!
	# -------------------------------------------------------------------------
	_start_versus("moss", 77, ["kazan", "nyx", "mizu", "storm"], 0, 4)
	_wait_playing()
	_advance(12)
	var fk: Dictionary = game.state.fighters[0] # Kazan
	var fn: Dictionary = game.state.fighters[1] # Nyx
	var fm: Dictionary = game.state.fighters[2] # Mizu
	var fs: Dictionary = game.state.fighters[3] # Storm
	fk.pos = Vector2(540, 440)
	fk.vel = Vector2.ZERO
	fk.facing = 1
	fk.aim = Vector2(0.86, -0.50).normalized()
	fk.charge = 1.0
	fn.pos = Vector2(1060, 440)
	fn.vel = Vector2.ZERO
	fn.facing = -1
	fn.aim = Vector2(-0.92, -0.38).normalized()
	fn.charge = 1.0
	fm.pos = Vector2(300, 670)
	fm.facing = 1
	fm.aim = Vector2(0.85, -0.52).normalized()
	fs.pos = Vector2(1300, 670)
	fs.facing = -1
	fs.aim = Vector2(-0.85, -0.52).normalized()
	# Trigger both signature powers simultaneously through the real Arena simulation!
	var step_inputs := [
		{"ult": true, "aim": Vector2(0.86, -0.50)},
		{"ult": true, "aim": Vector2(-0.92, -0.38)},
		{"move": 0.4, "aim": Vector2(0.85, -0.52)},
		{"move": -0.4, "aim": Vector2(-0.85, -0.52)},
	]
	game.arena.step(step_inputs)
	game.effects.record(game.arena.events)
	_sync_draw(DT)
	# Advance ~24 ticks so Kazan's Phoenix Leap flames & Nyx's Astral Rift blink/portal peak together!
	var empty_inputs := [{}, {}, {}, {}]
	for t_i in 24:
		game.arena.step(empty_inputs)
		game.effects.record(game.arena.events)
		_sync_draw(DT)
	await _shot("02-kazan-nyx-poderes.png")

	# -------------------------------------------------------------------------
	# 03: Arena Forge (Forja das Engrenagens — brasas, blocos móveis e lava)
	# -------------------------------------------------------------------------
	_start_versus("forge_smelter", 103, ["mizu", "storm", "kazan", "nyx"], 4, 0)
	_wait_playing()
	_advance(220, true)
	await _shot("03-arena-forge.png")

	# -------------------------------------------------------------------------
	# 04: Arena Court (Corte das Sombras — lanternas, bola de espinhos, escuridão)
	# -------------------------------------------------------------------------
	_start_versus("court_nave", 204, ["mizu", "storm", "kazan", "nyx"], 4, 0)
	_wait_playing()
	_advance(190, true)
	await _shot("04-arena-court-dark.png")

	# -------------------------------------------------------------------------
	# 05: Arena Moon (Observatório Lunar — vidro lunar, plataformas giratórias/fantasma)
	# -------------------------------------------------------------------------
	_start_versus("moon_orrery", 305, ["mizu", "storm", "kazan", "nyx"], 4, 0)
	_wait_playing()
	_advance(210, true)
	await _shot("05-arena-moon.png")

	# -------------------------------------------------------------------------
	# 06: Arena Vessel (Navio dos Ventos — tornado, molas, vento, plataformas em loop)
	# -------------------------------------------------------------------------
	_start_versus("vessel_deck", 406, ["mizu", "storm", "kazan", "nyx"], 4, 0)
	_wait_playing()
	# Ensure wind gust is visually active for maximum clarity of wind + tornado + jump pads!
	game.state.gimmicks.wind.active = true
	game.state.gimmicks.wind.timer = 180
	_advance(180, true)
	await _shot("06-arena-vessel.png")

	# -------------------------------------------------------------------------
	# 07: Arena Abyss (Abismo do Cataclismo — procedural)
	# -------------------------------------------------------------------------
	_start_versus("abyss", 507, ["mizu", "storm", "kazan", "nyx"], 4, 0)
	_wait_playing()
	_advance(200, true)
	await _shot("07-arena-abyss.png")

	# -------------------------------------------------------------------------
	# 08: Arsenal Completo — Laser, Bramble, Prism, Super Bomb, Asas, Time/Lava Orb!
	# -------------------------------------------------------------------------
	_start_versus("totem", 808, ["kazan", "nyx", "mizu", "storm"], 0, 4)
	_wait_playing()
	_advance(10)
	var af0: Dictionary = game.state.fighters[0] # Kazan with Wings + Laser
	var af1: Dictionary = game.state.fighters[1] # Nyx with Shield + Mirror + Super Bomb
	var af2: Dictionary = game.state.fighters[2] # Mizu trapped in Prism!
	var af3: Dictionary = game.state.fighters[3] # Storm with Speed Boots + Bramble
	af0.pos = Vector2(360, 410)
	af0.facing = 1
	af0.aim = Vector2(0.95, -0.30).normalized()
	af0.wings = true
	af0.ammo = ["laser", "trigger", "bolt"]
	af1.pos = Vector2(1240, 430)
	af1.facing = -1
	af1.aim = Vector2(-0.92, -0.35).normalized()
	af1.shield = true
	af1.mirror = true
	af1.ammo = ["super_bomb", "prism", "drill"]
	af2.pos = Vector2(1010, 620)
	af2.facing = -1
	af2.ammo = ["feather", "normal"]
	af3.pos = Vector2(560, 670)
	af3.facing = 1
	af3.speed_boots = true
	af3.ammo = ["bramble", "bomb"]
	# Spawn brambles along the left-center platform & trap Mizu in a glowing Crystal Prism
	Arsenal.spawn_brambles(game.state, game.arena.events, game.arena._map, Vector2(580, 695), 3)
	Arsenal.spawn_prism(game.state, game.arena.events, af2, 1)
	# Activate Lava Orb (rising magma tide) AND Time Orb (0.5x dilation)
	Arsenal.activate_orb(game.state, game.arena.events, game.arena._rng, "lava_orb", 0, Vector2(800, 480))
	Arsenal.activate_orb(game.state, game.arena.events, game.arena._rng, "time_orb", 1, Vector2(800, 320))
	game.state.orbs.lava_y = Maps.HEIGHT - 88.0
	game.state.orbs.lava_phase = "hold"
	# Add flying laser arrow across upper corridor, armed super_bomb, and trigger mine
	var combat: Object = game.arena._combat
	game.state.arrows.append(combat._arrow(0, "laser", Vector2(460, 260), Vector2(1050, 90)))
	var sb: Dictionary = combat._arrow(1, "super_bomb", Vector2(1140, 415), Vector2(-460, -180))
	sb.armed = true
	sb.fuse = 48
	game.state.arrows.append(sb)
	var trig: Dictionary = combat._arrow(0, "trigger", Vector2(740, 495), Vector2.ZERO)
	trig.stuck = true
	trig.armed = true
	trig.angle = -PI * 0.5
	game.state.arrows.append(trig)
	# Step a few frames so laser beam trails, wings flap, brambles, prism, super bomb, and lava all render live!
	for _t in 10:
		game.arena.step([
			{"jump": true, "aim": Vector2(0.95, -0.30)},
			{"move": -0.3, "aim": Vector2(-0.92, -0.35)},
			{},
			{"move": 0.2, "aim": Vector2(0.9, -0.2)},
		])
		game.effects.record(game.arena.events)
		_sync_draw(DT)
	await _shot("08-arsenal-flechas-orbes.png")

	# -------------------------------------------------------------------------
	# 09: Novos Chefes + Bestiário (Rei Ceifador, Colosso de Pedra, Hidra + famílias)
	# -------------------------------------------------------------------------
	var dw_cfg := {
		"mode": "dark_world", "campaign": "boss_rush", "difficulty": "hardcore",
		"humans": 2, "bots": 0, "stage": 1, "seed": 909,
		"characters": ["kazan", "nyx", "mizu", "storm"],
	}
	game._start(dw_cfg)
	game._demo = true
	_wait_playing()
	_advance(12)
	var swarm: Object = game.arena._campaign.swarm
	game.state.monsters.clear()
	game.state.hazards.clear()
	# Place Kazan & Nyx on bottom platforms fighting an epic boss & bestiary showcase!
	game.state.fighters[0].pos = Vector2(360, 690)
	game.state.fighters[0].facing = 1
	game.state.fighters[0].aim = Vector2(0.75, -0.65).normalized()
	game.state.fighters[0].wings = true
	game.state.fighters[1].pos = Vector2(1240, 690)
	game.state.fighters[1].facing = -1
	game.state.fighters[1].aim = Vector2(-0.75, -0.65).normalized()
	game.state.fighters[1].shield = true
	# Spawn King Reaper (left-upper), Stone Colossus (center throne), Root Hydra (right-upper)
	# spaced cleanly so zero HP bars overlap!
	swarm.spawn("king_reaper", Vector2(450, 260), 10)
	swarm.spawn("stone_colossus", Vector2(800, 175), 10)
	swarm.spawn("root_hydra", Vector2(1240, 290), 10)
	swarm.spawn("fire_elemental", Vector2(560, 420), 2)
	swarm.spawn("birdman", Vector2(1040, 400), 2)
	swarm.spawn("laser_archer", Vector2(580, 690), 2)
	swarm.spawn("crystal", Vector2(800, 520), 2)
	swarm.spawn("red_slime", Vector2(1010, 690), 2)
	swarm.spawn("skull", Vector2(800, 660), 2)
	# Clear spawn invulnerability so all sprites render at 100% vivid opacity
	for m: Dictionary in game.state.monsters:
		m.spawn = 0.0
		if m.kind == "king_reaper":
			m.state = "windup"
			m.pattern_name = "beam"
			m.warn = 0.55
			m.aim = Vector2(0.28, 0.96).normalized()
		elif m.kind == "stone_colossus":
			m.pos = Vector2(800, 195)
			if m.has("fists") and m.fists.size() >= 2:
				m.fists[0].pos = Vector2(600, 355)
				m.fists[0].state = "telegraph"
				m.fists[1].pos = Vector2(1000, 355)
		elif m.kind == "root_hydra":
			m.pos = Vector2(1230, 310)
	for _t in 6:
		for f: Dictionary in game.state.fighters:
			f.invuln = 1.0
		game.arena.step([{"aim": Vector2(0.75, -0.65)}, {"aim": Vector2(-0.75, -0.65)}])
		for f: Dictionary in game.state.fighters:
			f.invuln = 0.0
		game.effects.record(game.arena.events)
		_sync_draw(DT)
	await _shot("09-chefes-bestiario.png")

	# -------------------------------------------------------------------------
	# 10a: Provas / Alvos (Trials mode em ação com cronômetro e alvos)
	# -------------------------------------------------------------------------
	var tr_cfg := {
		"mode": "trials", "humans": 1, "bots": 0, "trial_index": 2,
		"characters": ["nyx", "storm", "kazan", "mizu"], "seed": 7002,
	}
	game._start(tr_cfg)
	game._demo = true
	_wait_playing()
	game.state.fighters[0].pos = Vector2(360, 410)
	game.state.fighters[0].vel = Vector2.ZERO
	game.state.fighters[0].facing = 1
	for _t in 28:
		game.arena.step([{"move": 0.45, "shoot": _t == 12, "aim": Vector2(0.92, -0.22)}])
		game.effects.record(game.arena.events)
		_sync_draw(DT)
	var img_trials := await _shot("10a-trials-alvos.png")

	# -------------------------------------------------------------------------
	# 10b: Menu de Modificadores (89 Variantes, abas, presets, P1-P4)
	# -------------------------------------------------------------------------
	game.field.hide()
	game.hud.hide()
	game.mode = "home"
	var vcfg := Variants.empty()
	vcfg = Variants.toggle_global(vcfg, "MaxArrows")
	vcfg = Variants.toggle_global(vcfg, "SecretArrows")
	vcfg = Variants.toggle_global(vcfg, "InfiniteLasers")
	vcfg = Variants.toggle_global(vcfg, "BigHeads")
	vcfg = Variants.toggle_player(vcfg, "RegeneratingArrows", 0)
	vcfg = Variants.toggle_player(vcfg, "RegeneratingArrows", 2)
	vcfg = Variants.toggle_player(vcfg, "StartWithBombArrows", 1)
	vcfg = Variants.toggle_player(vcfg, "StartWithLaserArrows", 0)
	vcfg = Variants.toggle_player(vcfg, "StartWithLaserArrows", 3)
	game.menu.config["variants"] = vcfg
	game.menu.variant_cat = 2 # Tab FLECHAS: shows GLOBAL ON + POR JOGADOR P1-P4 badges clearly!
	game.menu.variant_scroll = 0
	game.menu.open("variants")
	game.menu.focus = "v_6" # 22. Começar com Laser
	game.menu.queue_redraw()
	var img_variants := await _shot("10b-menu-modificadores-89.png")

	# -------------------------------------------------------------------------
	# 10c: Prêmios Pós-Partida (Awards com 4 heróis)
	# -------------------------------------------------------------------------
	game.mode = "result"
	game.menu.can_replay = true
	game.menu.match_state = {
		"winner": 2, "map": "forge", "mode": "versus",
		"fighters": [
			{"hero": "mizu", "human": true, "score": 3, "kills": 7, "catches": 4, "stomps": 1, "team": -1},
			{"hero": "storm", "human": false, "score": 2, "kills": 5, "catches": 1, "stomps": 3, "team": -1},
			{"hero": "kazan", "human": false, "score": 5, "kills": 11, "catches": 2, "stomps": 2, "team": -1},
			{"hero": "nyx", "human": false, "score": 4, "kills": 8, "catches": 3, "stomps": 1, "team": -1},
		],
		"awards": [
			{"id": "Sniper", "name": "Franco-Atirador", "player": 2, "value": "74% precisão"},
			{"id": "ArrowThief", "name": "Ladrão de Flechas", "player": 0, "value": "4 capturas"},
			{"id": "Crusher", "name": "Esmagador", "player": 1, "value": "3 pisões"},
			{"id": "Phantom", "name": "Fantasma Astral", "player": 3, "value": "0 mortes / 3R"},
		],
	}
	game.menu.open("result")
	game.menu.queue_redraw()
	var img_awards := await _shot("10c-premios-pos-partida.png")

	# -------------------------------------------------------------------------
	# 10: Composto tríptico limpo (1920x1080) reunindo Provas + 89 Variantes + Prêmios
	# -------------------------------------------------------------------------
	if img_trials != null and img_variants != null and img_awards != null:
		var sheet := Image.create(1920, 1080, false, Image.FORMAT_RGBA8)
		sheet.fill(Color("051216"))
		# Top-left: Trials (940x528), Top-right: 89 Modifiers (940x528), Bottom-center: Post-Match Awards (940x528)
		var p1 := img_trials.duplicate()
		p1.resize(940, 528, Image.INTERPOLATE_BILINEAR)
		var p2 := img_variants.duplicate()
		p2.resize(940, 528, Image.INTERPOLATE_BILINEAR)
		var p3 := img_awards.duplicate()
		p3.resize(940, 528, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(p1, Rect2i(Vector2i.ZERO, p1.get_size()), Vector2i(14, 10))
		sheet.blit_rect(p2, Rect2i(Vector2i.ZERO, p2.get_size()), Vector2i(966, 10))
		sheet.blit_rect(p3, Rect2i(Vector2i.ZERO, p3.get_size()), Vector2i(490, 546))
		if sheet.save_png(output.path_join("10-trials-modificadores-premios.png")) != OK:
			failures += 1
		else:
			print("TLA_SHOWCASE 10-trials-modificadores-premios.png ", sheet.get_size())

	game.free()
	await create_timer(0.4).timeout
	quit(1 if failures else 0)
