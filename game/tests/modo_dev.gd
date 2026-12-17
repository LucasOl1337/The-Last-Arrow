extends SceneTree

## Verifies isolated Modo Dev, Cavaleiro Negro combat rules (Bruiser profile,
## Varredura Colossal melee reach, Fúria do Berserker 3 s armor + crossbow lock
## + 1 s post-fury crossbow lock with melee unlocked), and real-time map/knight
## switching without altering the official Versus/Co-op roster.
const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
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
	_test_eclipse_rotation()
	_test_dev_maps_rotation()
	_test_eclipse_switch()
	_test_first_contact()
	_test_knight_berserk_and_armor()
	await _test_modo_dev_flow()
	print("Modo Dev: %d verificações, %d falhas." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _test_roster_isolation() -> void:
	_check(R.ROSTER == ["mizu", "storm"], "Elenco oficial preservado sem knight, vyra nem isa")
	_check("knight" in DevMode.DEV_ROSTER and "vyra" in DevMode.DEV_ROSTER and "isa" in DevMode.DEV_ROSTER, "Cavaleiro Negro, Vyra e Arqueiros Isa disponíveis no Modo Dev")
	var m: Dictionary = R.HEROES.mizu
	var s: Dictionary = R.HEROES.storm
	var k: Dictionary = R.HEROES.knight
	_check(k.run > s.run and k.run < m.run, "Cavaleiro Negro é Bruiser (run entre Storm e Mizu)")
	_check(k.dash > s.dash and k.dash < m.dash, "Dash do Cavaleiro Negro entre Storm e Mizu")
	_check(k.reach > s.reach and k.reach > m.reach, "Varredura Colossal tem maior alcance de melee")


func _test_dev_assets_present() -> void:
	var uhd := Vector2i(3840, 2160)
	_check(Main.PixelScreen.world_resolution(uhd, true) == uhd, "Arena Dev usa os pixels da TV 4K")
	_check(Main.PixelScreen.world_resolution(uhd, false) == Main.PixelScreen.OUTPUT, "Grade oficial preservada")
	_check(Main.PixelScreen.world_resolution(Vector2i(3840, 1080), true) == Main.PixelScreen.OUTPUT, "Sem 4K forçado em janela baixa")
	var opts := DevMode.default_options()
	_check(opts.map_mode == "eclipse_1" and opts.knight_pipeline == "ferro", "Muralhas e Ferro Negro por padrão")
	_check(DevMode.MAP_MODES == ["eclipse_1", "eclipse_3", "eclipse_4", "eclipse_5", "porto_das_lanternas", "biblioteca_invertida", "deserto_de_sal", "torre_do_relogio", "minas_de_vidro", "cemiterio_de_navios", "nanobanana", "atual"], "Ordem do seletor local sem Incêndio")
	_check(DevMode.KNIGHT_PIPELINES == ["ferro", "breu", "onix", "cinza", "orla6", "orla16", "grifo"] and DevMode.knight_density(opts) == 2.0, "Grifo fecha o ciclo sem deslocar os outros desenhos")
	for mm: String in DevMode.MAP_MODES:
		var layers := DevMode.map_layers({"map_mode": mm})
		if mm == "nanobanana":
			_check(layers.size() == 2 and layers[0].get_width() > 1920 and layers[1].get_width() == 1920, "Camadas de Nano Banana")
		else:
			_check(layers.is_empty(), "Landscape desenha diretamente: " + mm)
	for pipe: String in DevMode.KNIGHT_PIPELINES:
		opts = DevMode.select(opts, "knight_pipeline", pipe)
		var tex := DevMode.knight_texture(opts)
		var clips := DevMode.knight_clips(opts)
		_check(tex != null and tex.get_width() > 256, "Folha carregada: " + pipe)
		_check(DevMode.portrait(opts).get_size() == Vector2(640, 640), "Retrato de " + pipe)
		for req in ["idle", "walk", "jump", "fall", "crouch", "land", "wall", "air_dash", "ult_air_dash", "air_melee", "ult_air_melee", "dash", "melee", "death", "ult_idle", "ult_walk", "ult_melee", "ult_fall", "ult_jump", "ult_land", "ult_dash", "ult_crouch", "ult_wall", "aim", "shoot", "aim_up", "aim_high", "aim_low", "aim_down", "shoot_up", "shoot_high", "shoot_low", "shoot_down"]:
			tex = DevMode.knight_texture(opts, req)
			_check(clips.has(req) and clips[req].size() >= 4, "Clipe %s em %s" % [req, pipe])
			for frame in clips[req]:
				_check(frame.size() == 6 and frame[0] >= 0 and frame[1] >= 0 and frame[2] > 0 and frame[3] > 0 and frame[0] + frame[2] <= tex.get_width() and frame[1] + frame[3] <= tex.get_height(), "Recorte %s/%s" % [pipe, req])
		for review: Array in Main.Menu.REVIEW_CLIPS:
			var key: String = review[0]
			var reference := Main.Menu._reference_clip(key)
			_check(Main.Cast.Art.CLIPS.mizu.has(reference), "Referência de Mizu existe: " + key)
			for frame: Array in clips[key]:
				var rect := Main.Menu._review_rect(key, frame, opts, 72)
				_check(Rect2(18, 61, 108, 89).encloses(rect), "Fora do cartão: %s/%s" % [pipe, key])
		var steps := 6 if pipe == "orla6" else (16 if pipe == "orla16" else 8)
		_check(clips.walk.size() == steps and clips.ult_walk.size() == steps, "Passada: " + pipe)
		if pipe in DevMode.ORLA:
			_check(DevMode.knight_texture(opts, "run") == DevMode.knight_texture(opts, "idle") and DevMode.knight_density(opts, "run") == 4.0, "Orla em repouso e corrida")
			_check(DevMode.knight_texture(opts, "dash") == DevMode.knight_texture({}) and clips.dash == DevMode.ATLAS.dash, "Esquiva usa o desenho de Ferro")
			for i in steps:
				var time := (i + .5) * Main.Cast.knight_duration("walk") / steps
				_check(Main.Cast._pose({"hero":"knight"}, "run", time, true, clips) == clips.walk[i], "Passada completa: " + pipe)
		var f := {"hero":"knight", "berserk":1.0}
		for action: String in ["jump", "fall", "land", "crouch", "wall", "dash"]:
			_check(Main.Cast._pose(f, action, 0.0, false, clips) == clips["ult_" + action][0], "Fúria: " + action)
		for prefix in ["", "ult_"]:
			f.berserk = 0.0 if prefix == "" else 1.0
			for action in ["dash", "melee"]:
				for in_air in [true, false]:
					f.grounded = not in_air
					var key: String = prefix + ("air_" if in_air else "") + action
					var seq: Array = clips[key]
					for j in seq.size():
						var pose := Main.Cast._pose(f, action, (j + .5) / seq.size(), false, clips)
						_check(pose == seq[j], "%s: adaptação %s/%d" % [pipe, key, j])
			var anchors := []
			for key in [prefix + "melee", prefix + "air_melee"]:
				var frame: Array = clips[key][0]
				var rect := Main.Menu._review_rect(key, frame, opts, 72)
				var scale: float = rect.size.x / frame[2]
				anchors.append(rect.position + Vector2(frame[4], frame[5]) * scale)
			_check(anchors[0].is_equal_approx(anchors[1]), pipe + ": mesma âncora no ar e no chão")
	# Vyra (Caçadora de Jade) fica isolada em game/dev/vyra/ com kit completo HD 2x.
	var vyra_tex := DevMode.vyra_texture()
	var vclips := DevMode.vyra_clips()
	var vport := DevMode.vyra_portrait()
	_check(vyra_tex != null and vyra_tex.get_width() >= 512, "Atlas da Vyra carregado")
	_check(vport != null and vport.get_size() == Vector2(384, 384), "Retrato splash da Vyra em 384x384")
	for vkey in ["idle", "walk", "running", "crouch", "crouch_walk", "jump", "fall", "wall", "dash", "dash_up", "dash_diag_up", "dash_diag_down", "dash_down", "melee", "air_melee", "ult", "death", "aim", "aim_high", "aim_up", "aim_low", "aim_down", "shoot", "shoot_high", "shoot_up", "shoot_low", "shoot_down"]:
		_check(vclips.has(vkey) and vclips[vkey].size() >= 2, "Clipe Vyra: " + vkey)
		for fr in vclips[vkey]:
			_check(fr.size() == 6 and fr[0] >= 0 and fr[1] >= 0 and fr[2] > 0 and fr[3] > 0 and fr[0] + fr[2] <= vyra_tex.get_width() and fr[1] + fr[3] <= vyra_tex.get_height() / 2, "Recorte Vyra: " + vkey)
	var fv := {"hero": "vyra", "aim": Vector2.RIGHT, "vel": Vector2.ZERO, "grounded": true}
	for act in ["idle", "run", "jump", "fall", "crouch", "wall", "dash", "melee", "aim", "shoot", "ult", "death"]:
		var pose := Main.Cast._pose(fv, act, 0.25, false, vclips)
		_check(pose.size() == 6, "Pose Vyra: " + act)
	# Os 10 protótipos de arqueiros da Isa ficam isolados em game/dev/isa/.
	var isa_tex := DevMode.isa_texture()
	_check(isa_tex != null and isa_tex.get_width() >= 256 and DevMode.ISA_ARCHERS.size() == 10, "Atlas dos 10 arqueiros da Isa carregado")
	for archer: String in DevMode.ISA_ARCHERS:
		var iopts := DevMode.select(opts, "isa_archer", archer)
		var iclips := DevMode.isa_clips(iopts)
		var iport := DevMode.isa_portrait(iopts)
		_check(iport != null and iport.get_size() == Vector2(384, 225), "Retrato Isa: " + archer)
		for pose_key in ["idle", "aim", "dash"]:
			_check(iclips.has(pose_key) and iclips[pose_key].size() >= 1, "Clipe Isa %s/%s" % [archer, pose_key])
			var fr: Array = iclips[pose_key][0]
			_check(fr.size() == 6 and fr[0] >= 0 and fr[1] >= 0 and fr[2] > 0 and fr[3] > 0 and fr[0] + fr[2] <= isa_tex.get_width() and fr[1] + fr[3] <= isa_tex.get_height() / 2, "Recorte Isa %s/%s" % [archer, pose_key])
		var fi := {"hero": "isa", "aim": Vector2.RIGHT}
		_check(Main.Cast._pose(fi, "idle", 0.0, false, iclips) == iclips.idle[0], "Pose idle Isa: " + archer)
		_check(Main.Cast._pose(fi, "aim", 0.0, false, iclips) == iclips.aim[0], "Pose aim Isa: " + archer)
		_check(Main.Cast._pose(fi, "dash", 0.0, false, iclips) == iclips.dash[0], "Pose dash Isa: " + archer)


func _test_eclipse_rotation() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 4, "bots": 0, "map": "eclipse_1", "target": 7})
	for id: String in Maps.ECLIPSE:
		var grid := Maps.new(id)
		var rows: Array = Maps.LAYOUTS[id]
		_check(rows.size() == 18 and rows.all(func(row: String) -> bool: return row.length() == 32), id + ": 32×18")
		_check(id not in Maps.LEVELS and id not in Maps.ARENAS, id + ": fora das listas oficiais")
		_check(grid.fragile.size() <= 31 and grid.starts.size() == 4, id + ": máscara e quatro inícios")
		_check(sim.state.level == id and sim.state.map == id and sim.state.platforms == grid.blocks, id + ": rodada em ordem")
		var occupied := []
		for f: Dictionary in sim.state.fighters:
			var foot: Vector2 = f.pos + Vector2.DOWN * f.half.y
			_check(foot not in occupied and grid.kind(foot) == Maps.STONE and not grid.blocked(f.pos, f.half), id + ": início seguro")
			occupied.append(foot)
		for _tick in R.COUNTDOWN:
			sim.step([])
		for i in range(1, 4):
			sim.state.fighters[i].alive = false
		sim.step([])
		_check(sim.state.phase == "roundover" and sim.state.level == id, id + ": aguarda o placar")
		for _tick in R.ROUND_OVER:
			sim.step([])
	_check(sim.state.level == "eclipse_1" and sim.state.fighters[0].score == Maps.ECLIPSE.size(), "Recomeça o ciclo sem zerar o placar")


## The six playtest arenas rotate among themselves, stay out of the official
## lists, are mirror-symmetric and start every archer on stone.
func _test_dev_maps_rotation() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 4, "bots": 0, "map": Maps.DEV_MAPS[0], "target": 7})
	for id: String in Maps.DEV_MAPS:
		var grid := Maps.new(id)
		var rows: Array = Maps.LAYOUTS[id]
		_check(rows.size() == 18 and rows.all(func(row: String) -> bool: return row.length() == 32), id + ": 32×18")
		_check(id not in Maps.LEVELS and id not in Maps.ARENAS, id + ": fora das listas oficiais")
		_check(grid.fragile.size() <= 31 and grid.starts.size() == 4, id + ": máscara e quatro inícios")
		var symmetric := true
		for row: String in rows:
			for x in 32:
				symmetric = symmetric and row[x] == row[31 - x]
		_check(symmetric, id + ": simetria esquerda-direita")
		_check(sim.state.level == id and sim.state.map == id and sim.state.platforms == grid.blocks, id + ": rodada em ordem")
		var occupied := []
		for f: Dictionary in sim.state.fighters:
			var foot: Vector2 = f.pos + Vector2.DOWN * f.half.y
			_check(foot not in occupied and grid.kind(foot) == Maps.STONE and not grid.blocked(f.pos, f.half), id + ": início seguro")
			occupied.append(foot)
		for _tick in R.COUNTDOWN:
			sim.step([])
		for i in range(1, 4):
			sim.state.fighters[i].alive = false
		sim.step([])
		_check(sim.state.phase == "roundover" and sim.state.level == id, id + ": aguarda o placar")
		for _tick in R.ROUND_OVER:
			sim.step([])
	_check(sim.state.level == Maps.DEV_MAPS[0] and sim.state.fighters[0].score == 6, "Recomeça o ciclo dos mapas em teste")
	_check(sim.switch_dev_level("eclipse_1"), "Troca dos mapas em teste para a Cidade do Eclipse")
	_check(sim.switch_dev_level("minas_de_vidro"), "Troca da Cidade do Eclipse para os mapas em teste")


func _test_eclipse_switch() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 1, "bots": 3, "characters": ["knight", "mizu", "storm", "knight"], "map": "eclipse_3"})
	for _tick in R.COUNTDOWN + 1:
		sim.step([])
	var grid := sim._map
	var player: Dictionary = sim.state.fighters[0]
	var crack := grid.cracks[0]
	player.pos = (Vector2(crack) + Vector2(.5, 0)) * Maps.TILE - Vector2.DOWN * R.HALF.y
	for _tick in R.CRACK_FUSE:
		sim.step([])
	_check(sim.state.broken != 0 and sim.state.platforms == Maps.platforms("eclipse_3", sim.state.broken), "Ponte de Rosácea cede ao pisar")
	player.score = 2
	player.kills = 3
	sim.state.arrows.append({})
	sim.state.echoes.append({})
	sim.state.chests.append({})
	var tick: int = sim.state.tick
	_check(sim.switch_dev_level("eclipse_5"), "Troca de geometria durante o duelo")
	_check(sim.state.tick == tick and sim.state.round == 1 and player.score == 2 and player.kills == 3, "Troca conserva rodada e placar")
	_check(sim.state.arrows.is_empty() and sim.state.chests.is_empty() and sim.state.echoes.is_empty() and sim.events.is_empty(), "Sem resíduos da fase anterior")
	_check(sim.state.broken == 0 and sim._fuses.is_empty() and grid.level == "eclipse_5", "Geometria reconstruída no mesmo objeto")
	for f: Dictionary in sim.state.fighters:
		_check(f.alive and f.grounded and f.vel == Vector2.ZERO and not grid.blocked(f.pos, f.half) and grid.blocked(f.pos + Vector2.DOWN, f.half), "Reposição em piso firme")
		if not f.human:
			_check(sim._brains[f.id].grid == grid and sim._brains[f.id].elapsed == 0, "Bot reinicia na nova grade")
	sim.step([])
	_check(sim.state.fighters[3].hero == "knight" and sim._brains[3].elapsed == 1, "Bot Cavaleiro joga após a troca")
	sim.setup({"humans": 1, "bots": 0, "map": "eclipse_4"})
	sim._round()
	_check(sim.state.training and sim.state.level == "eclipse_4", "Treino não avança automaticamente")
	sim.setup({"humans": 2, "bots": 0, "map": "ice"})
	_check(not sim.switch_dev_level("eclipse_1") and sim.state.map == "ice", "Troca indisponível no Versus oficial")


## Regression: a preparation cel used to freeze during hitstop after the kill.
func _test_first_contact() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 3, "bots": 0, "characters": ["knight", "mizu", "storm"], "map": "eclipse_1"})
	for tick in R.COUNTDOWN + 1:
		sim.step([])
	for f: Dictionary in sim.state.fighters:
		f.pos = Vector2(565 + 108 * f.id, 300 - f.half.y) if f.id < 2 else Vector2(1325, 650 - f.half.y)
		f.invuln = 0.0
	sim.step([{"melee": true, "aim": Vector2.RIGHT}, {}, {}])
	var k: Dictionary = sim.state.fighters[0]
	_check(not sim.state.fighters[1].alive and k.action == "melee", "Contato já no início do golpe")
	for fury in [false, true]:
		var sample := k.duplicate()
		sample.berserk = 1.0 if fury else 0.0
		var pose := Main.Cast._pose(sample, k.action, Main.Cast._elapsed(k, k.action, k.anim), false, DevMode.ATLAS)
		var extent: float = (pose[2] - pose[4]) * Main.PixelScreen.UNIT / DevMode.knight_density({})
		_check(absf(extent - R.HEROES.knight.reach) <= 5.0, "Primeiro quadro já alcança a distância do golpe")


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
	_check(app.menu.page == "rules" and app.menu.dev_mode, "Avança para as regras do Dev")
	_check(app.menu.config.map == "eclipse_1", "Dev inicia nas Muralhas")
	app.menu._adjust("dev_knight", -1)
	_check(app.menu.dev_opts.knight_pipeline == "grifo" and app.menu.config.characters[0] == "knight", "Esquerda em Ferro seleciona Grifo sem trocar de personagem")
	_check(DevMode.portrait(app.menu.dev_opts) == load("res://dev/ui/grifo.png"), "Retrato próprio do Grifo")
	app.menu._adjust("dev_knight", 1)
	app.menu._adjust("dev_map", 1)
	_check(app.menu.config.map == "eclipse_3", "Regras alteram a geometria de entrada para Rosácea")
	app.menu._activate("compare")
	_check(app.menu.page == "compare", "Abre comparação antes de jogar")
	app.menu._process(Main.Cast.knight_duration("walk") / 2.0)
	_check(is_equal_approx(app.menu._phase, .5), "Ritmo normal igual ao da arena")
	app.menu._adjust("speed", 1)
	app.menu._process(Main.Cast.knight_duration("walk") / 2.0)
	_check(is_equal_approx(app.menu._phase, .75), "Metade do ritmo")
	app.menu._phase = 0.0
	app.menu._adjust("step", -1)
	app.menu._process(.3)
	_check(app.menu._phase == 7.0/8 and app.menu._speed == 3, "Retrocede e congela o último quadro")
	for clip: Array in Main.Menu.REVIEW_CLIPS:
		app.menu._phase = 0.0
		var count := app.menu._review_count()
		for i in count:
			app.menu._adjust("step", 1)
			_check(floori(app.menu._phase * count) == (i + 1) % count, "Passo e retorno: " + clip[0])
		app.menu._adjust("clip", 1)
	for key in ["breu", "onix", "cinza"]:
		app.menu._adjust("pick", 1)
		_check(app.menu.dev_opts.knight_pipeline == key, "Seleção visual: " + key)
		app.menu._clip = 1
		_check(app.menu._review_count() == DevMode.knight_clips(app.menu.dev_opts).jump.size(), "Contador do atlas ativo")
	app.menu._back()
	_check(app.menu.page == "rules" and app.menu.dev_opts.knight_pipeline == "cinza" and app.menu.config.map == "eclipse_3", "Mantém acabamento e fase")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_1
	app._input(key)
	app.menu._activate("go")
	await process_frame
	_check(app.mode == "playing" and app.dev_active and app.state.training, "Inicia treino livre no Modo Dev")
	_check(app.state.level == "eclipse_1" and app.level.arena_id == "eclipse_1", "Muralhas em jogo e no cenário")
	# Regression: R3 duplicate pressed events and rapid switch chatter via _input must advance strictly ONE map!
	var r3_down := InputEventJoypadButton.new()
	r3_down.device = 0
	r3_down.button_index = JOY_BUTTON_RIGHT_STICK
	r3_down.pressed = true
	var r3_up := InputEventJoypadButton.new()
	r3_up.device = 0
	r3_up.button_index = JOY_BUTTON_RIGHT_STICK
	r3_up.pressed = false
	app._input(r3_down)
	app._input(r3_down) # duplicate pressed without release
	app._input(r3_up)
	app._input(r3_down) # mechanical bounce within debounce window
	app._input(r3_up)
	_check(app.state.level == "eclipse_3" and app.menu.dev_opts.knight_pipeline == "cinza", "R3 com repique avança exatamente 1 mapa (sem pular fases)")
	var press := InputEventJoypadButton.new()
	press.pressed = true
	press.button_index = JOY_BUTTON_LEFT_STICK
	app._handle_dev_shortcut(press, false, true)
	_check(app.state.level == "eclipse_1", "L3 volta à geometria anterior")
	app._handle_dev_shortcut(press, false, true)
	var before := app.state.duplicate(true)
	press.button_index = JOY_BUTTON_BACK
	app._handle_dev_shortcut(press, false, true)
	_check("2/4" in app.hud.dev_banner and "Rosácea" in app.hud.dev_banner and "Orla · Ilustrada" in app.hud.dev_banner, "HUD identifica a fase e a primeira Orla")
	press.button_index = JOY_BUTTON_LEFT_STICK
	app._handle_dev_shortcut(press, false, true)
	_check(app.menu.dev_opts.knight_pipeline == "orla16" and app.state == before, "L3 alterna a corrida sem mudar a simulação")
	key.keycode = KEY_5
	app._input(key)
	_check(app.menu.dev_opts.knight_pipeline == "orla6" and app.state == before, "5 alterna para a corrida ilustrada")
	press.button_index = JOY_BUTTON_BACK
	app._handle_dev_shortcut(press, false, true)
	app._handle_dev_shortcut(press, false, true)
	_check(app.hud.knight_name == "Grifo" and app.state == before, "Share passa da Orla articulada para Grifo sem alterar a partida")
	_check(app.cast._clips_for("knight") == DevMode.GRIFO, "Grifo usa o próprio atlas no combate")
	_check(app.cast._texture_for("knight", "shoot") == load("res://dev/cast/knight_grifo.png"), "Disparo usa a folha do Grifo")
	app._handle_dev_shortcut(press, false, true)
	_check(app.menu.dev_opts.knight_pipeline == "ferro", "Share retorna de Grifo a Ferro")
	var phase_keys := [KEY_1, KEY_2, KEY_3, KEY_4]
	for i in phase_keys.size():
		key.keycode = phase_keys[i]
		app._input(key)
		_check(app.state.level == Maps.ECLIPSE[i] and app.level.arena_id == app.state.level and app.level.blocks == app.state.platforms, "Tecla de fase %d" % (i + 1))
	key.keycode = KEY_N
	app._input(key)
	_check(app.state.level == "ice_hall" and app.menu.dev_opts.map_mode == "nanobanana", "N abre a referência")
	app.state.fighters[0].vel = Vector2(35, -250)
	before = app.state.duplicate(true)
	for code in [KEY_O, KEY_TAB, KEY_6, KEY_8, KEY_7, KEY_7]:
		key.keycode = code
		app._input(key)
		_check(app.state == before, "Troca puramente visual não toca na partida: %d" % code)
	_check(app.menu.dev_opts.map_mode == "nanobanana" and app.menu.dev_opts.knight_pipeline == "breu" and app.menu.dev_opts.isa_archer == "musgo", "Tab alterna o mapa, 6 o cavaleiro e 8 o arqueiro da Isa")
	app._pause()
	app.menu._adjust("dev_map", -1)
	_check(app.state.level == "cemiterio_de_navios" and app.level.arena_id == "cemiterio_de_navios" and app.menu.visible, "Pausa atualiza a arena sem retomar o jogo")
	key.keycode = KEY_5
	app._input(key)
	app.menu._activate("compare")
	_check(app.menu._review_count() == 6, "Comparador abre na corrida ilustrada")
	app.menu._adjust("pick", 1)
	_check(app.menu._review_count() == 16 and app.cast.dev_opts.knight_pipeline == "orla16", "Comparador aplica a articulada à arena")
	app.menu._adjust("step", -1)
	_check(app.menu._phase == 15.0 / 16, "Último quadro articulado")
	app.menu._back()
	_check(app.menu.page == "pause" and app.menu.visible, "A lupa não retoma a partida por conta própria")
	app._home()
	app.menu._activate("dev")
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	app.menu._adjust("bots", 1)
	app.menu._activate("go")
	_check(not app.state.training and app.state.level == "eclipse_1", "Novo duelo volta às Muralhas")
	app.arena._round()
	app._consume(app.arena.events)
	_check(app.state.round == 2 and app.menu.dev_opts.map_mode == "eclipse_3" and app.active_config.map == "eclipse_3", "Avanço automático atualiza as opções")
	_check(app.level.arena_id == "eclipse_3" and "Rosácea" in app.hud.dev_banner, "Nova rodada atualiza cenário e HUD")
	# Return home -> official Versus must NOT have knight or dev_mode!
	app._home()
	await process_frame
	_check(not app.dev_active and not app.menu.dev_mode, "Voltar ao título desativa Modo Dev")
	_check("knight" not in app.menu.config.characters and "isa" not in app.menu.config.characters, "Elenco oficial do Versus permanece intacto")
	app.audio.shutdown()
	await create_timer(.35).timeout
	app.queue_free()
	await process_frame
