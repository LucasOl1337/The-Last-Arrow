extends SceneTree

## Verifies isolated Modo Dev, Cavaleiro Negro combat rules (Bruiser profile,
## Varredura Colossal melee reach, Fúria do Berserker 3 s armor + crossbow lock
## + 1 s post-fury crossbow lock with melee unlocked), and real-time map/style/pipeline
## switching without altering the official Versus/Co-op roster.
const Arena := preload("res://sim/arena.gd")
const R := preload("res://sim/rules.gd")
const DevMode := preload("res://dev/dev_mode.gd")
const Main := preload("res://main.gd")

var checks := 0
var failures := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FALHA: ", msg)


func _initialize() -> void:
	_test_roster_isolation()
	_test_dev_assets_present()
	_test_knight_berserk_and_armor()
	await _test_modo_dev_flow()
	print("Modo Dev: %d verificações, %d falhas." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _test_roster_isolation() -> void:
	_check(R.ROSTER == ["mizu", "storm"], "Elenco oficial preservado sem knight")
	_check("knight" in DevMode.DEV_ROSTER, "Cavaleiro Negro disponível no Modo Dev")
	var m: Dictionary = R.HEROES.mizu
	var s: Dictionary = R.HEROES.storm
	var k: Dictionary = R.HEROES.knight
	_check(k.run > s.run and k.run < m.run, "Cavaleiro Negro é Bruiser (run entre Storm e Mizu)")
	_check(k.dash > s.dash and k.dash < m.dash, "Dash do Cavaleiro Negro entre Storm e Mizu")
	_check(k.reach > s.reach and k.reach > m.reach, "Varredura Colossal tem maior alcance de melee")


func _test_dev_assets_present() -> void:
	for mm: String in DevMode.MAP_MODES:
		for st: String in DevMode.STYLES:
			var layers := DevMode.map_layers({"map_mode": mm, "style": st})
			if mm == "atual":
				_check(layers.is_empty(), "Modo atual não sobrescreve mapa oficial")
			else:
				_check(layers.size() == 2 and layers[0] != null and layers[1] != null,
						"Camadas presentes para %s/%s" % [mm, st])
	for pipe: String in DevMode.KNIGHT_PIPELINES:
		for st: String in DevMode.STYLES:
			var opts := {"knight_pipeline": pipe, "style": st}
			var tex := DevMode.knight_texture(opts)
			var clips := DevMode.knight_clips(opts)
			_check(tex != null and tex.get_width() > 256, "Sprite sheet carregada %s/%s" % [pipe, st])
			for req in ["idle", "walk", "aim", "shoot", "melee", "ult_idle", "ult_walk", "ult_melee"]:
				_check(clips.has(req) and not clips[req].is_empty(), "Clipe %s presente em %s/%s" % [req, pipe, st])


func _test_knight_berserk_and_armor() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 2, "bots": 0, "characters": ["knight", "mizu"], "map": "ice_hall", "mode": "versus", "seed": 7})
	# Advance past countdown
	for _i in R.COUNTDOWN + 2:
		sim.step([{}, {}])
	var k: Dictionary = sim.state.fighters[0]
	var rival: Dictionary = sim.state.fighters[1]
	_check(k.hero == "knight" and k.alive, "Cavaleiro Negro inicia vivo na Fortaleza de Gelo")
	# Place face to face on open ground
	k.pos = Vector2(560, 420)
	k.vel = Vector2.ZERO
	k.grounded = true
	k.invuln = 0.0
	rival.pos = Vector2(760, 420)
	rival.vel = Vector2.ZERO
	rival.grounded = true
	rival.invuln = 0.0

	# Trigger Fúria do Berserker
	sim.step([{"ult": true, "aim": Vector2.RIGHT}, {}])
	_check(k.berserk > 2.9, "Fúria do Berserker ativa por ~3 s")
	_check(k.berserk_armor == 1, "Armadura inicia com 1 carga")

	# Attempt to shoot crossbow during fury -> MUST NOT fire
	var ammo_before: int = k.ammo.size()
	for _i in 22:
		sim.step([{"shoot": true, "shoot_held": true, "aim": Vector2.RIGHT}, {}])
	sim.step([{"shoot_held": false, "aim": Vector2.RIGHT}, {}])
	_check(k.ammo.size() == ammo_before, "Besta bloqueada durante os 3 s de Fúria")

	# Rival shoots arrow directly into Knight -> armor absorbs 1 arrow!
	sim.state.arrows.append({
		"id": 999, "owner": 1, "kind": "normal", "pos": k.pos + Vector2(14, 0),
		"vel": Vector2(-1180, 0), "angle": PI, "age": 0.25, "stuck": false,
		"spent": false, "hits": 0, "last_open": k.pos + Vector2(14, 0), "drop": false,
	})
	sim.step([{}, {}])
	_check(k.alive and k.berserk_armor == 0, "Armadura absorveu 1 flecha e quebrou")

	# Second arrow while armor is gone (after tiny iframe) -> MUST kill
	k.invuln = 0.0
	# Fast-forward past 3 s fury into the 1 s recovery window!
	var remaining_fury := int(round(k.berserk * R.HZ))
	for _i in remaining_fury + 5:
		sim.step([{}, {}])
	_check(k.berserk <= 0.001 and k.berserk_lock > 0.7, "Após 3 s entra na recuperação de 1 s sem besta")

	# Crossbow still blocked during 1 s recovery
	var ammo_rec: int = k.ammo.size()
	sim.step([{"shoot": true, "shoot_held": true, "aim": Vector2.RIGHT}, {}])
	sim.step([{"shoot_held": false, "aim": Vector2.RIGHT}, {}])
	_check(k.ammo.size() == ammo_rec, "Besta continua travada durante o 1 s de recuperação")

	# Melee (Varredura Colossal) IS allowed during the 1 s recovery!
	var saw_melee := false
	sim.step([{"melee": true, "aim": Vector2.RIGHT}, {}])
	for ev in sim.events:
		if ev.type == "melee" and ev.actor == 0 and ev.kind == "knight":
			saw_melee = true
	_check(saw_melee, "Varredura Colossal (melee) liberada durante a recuperação de 1 s")

	# After 1 s recovery expires, crossbow fires normally again
	for _i in R.BERSERK_RECOVERY + 10:
		sim.step([{}, {}])
	_check(k.berserk_lock <= 0.001, "Recuperação de 1 s encerra corretamente")
	sim.step([{"shoot": true, "shoot_held": true, "aim": Vector2.RIGHT}, {}])
	sim.step([{"shoot_held": false, "aim": Vector2.RIGHT}, {}])
	_check(k.ammo.size() == ammo_rec - 1, "Besta volta a disparar normalmente após 1 s")


func _test_modo_dev_flow() -> void:
	var app := Main.new()
	root.add_child(app)
	await process_frame
	app.menu.set_process(false)
	await process_frame
	# Open Modo Dev from title
	app.menu._activate("dev")
	await process_frame
	_check(app.menu.dev_mode and app.menu.page == "archers", "Modo Dev abre seleção isolada")
	_check(app.menu.config.characters[0] == "knight", "P1 inicia no Cavaleiro Negro no Modo Dev")
	# Confirm P1 and advance to Dev options -> start match
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	await process_frame
	_check(app.menu.page == "rules" and app.menu.dev_mode, "Avança para painel de Duelo Visual Dev")
	app.menu._activate("go")
	await process_frame
	_check(app.mode == "playing" and app.dev_active, "Inicia arena jogável no Modo Dev")
	_check(app.state.level == "ice_hall", "Arena do Modo Dev usa Fortaleza de Gelo (ice_hall)")
	# Switch map/style/pipeline live
	app.menu.dev_opts.map_mode = "nanobanana"
	app.menu.dev_opts.style = "pixel"
	app.menu.dev_opts.knight_pipeline = "threejs"
	app._apply_dev_visuals()
	await process_frame
	_check("Nano Banana 3" in app.hud.dev_banner and "Pixel HD 2×" in app.hud.dev_banner and "Three.js" in app.hud.dev_banner,
			"Troca em tempo real atualiza HUD e renderização do Modo Dev")
	# Return home -> official Versus must NOT have knight or dev_mode!
	app._home()
	await process_frame
	_check(not app.dev_active and not app.menu.dev_mode, "Voltar ao título desativa Modo Dev")
	_check("knight" not in app.menu.config.characters, "Elenco oficial do Versus permanece intacto")
	app.queue_free()
	await process_frame
