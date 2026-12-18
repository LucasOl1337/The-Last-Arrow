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
	_test_cidadela_zenite()
	_test_first_contact()
	_test_knight_berserk_and_armor()
	await _test_modo_dev_flow()
	print("Modo Dev: %d verificações, %d falhas." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _test_roster_isolation() -> void:
	_check(R.ROSTER == ["mizu", "storm"], "Elenco oficial preservado sem knight, vyra nem sol")
	_check(DevMode.DEV_ROSTER == ["mizu", "storm", "kaisa", "guts_3d2d", "guts_rig2d", "guts_vid2spr", "guts_dotomata", "guts_spritegen", "guts", "vyra", "ferro", "breu", "regente", "sol"] and "knight" not in DevMode.DEV_ROSTER, "Elenco Dev com 14 personagens (incluindo as 5 variantes HD 2x do Guts)")
	for id in DevMode.KNIGHT_PIPELINES:
		_check(id in DevMode.DEV_ROSTER and DevMode.base_hero(id) == "knight", id)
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
	_check(DevMode.MAP_MODES == ["eclipse_1", "eclipse_3", "eclipse_4", "eclipse_5", "porto_das_lanternas", "biblioteca_invertida", "deserto_de_sal", "torre_do_relogio", "minas_de_vidro", "cemiterio_de_navios", "zenite_1", "zenite_2", "zenite_3", "zenite_4", "zenite_5", "zenite_6", "zenite_7", "nanobanana", "atual", "ice"], "Ordem do seletor local com Eclipse, Mapas Dev e Cidadela do Zênite")
	_check(DevMode.KNIGHT_PIPELINES == ["ferro", "breu", "guts", "kaisa", "guts_vid2spr", "guts_dotomata", "guts_spritegen", "guts_3d2d", "guts_rig2d"] and DevMode.knight_density({"knight_pipeline": "guts"}) == 4.0 and DevMode.knight_density({"knight_pipeline": "kaisa"}) == 4.0, "Pipelines 4x e HD 2x mantidos no Modo Dev")
	for hd_pipe: String in DevMode.KNIGHT_HD2X:
		_check(DevMode.knight_density({"knight_pipeline": hd_pipe}) == 2.0, "Densidade HD 2.0x igual Mizu: " + hd_pipe)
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
		var review := Main.Menu.Comparison.new()
		review.open(pipe, "mizu")
		for key in review.ACTIONS:
			review.clip = key
			var frames := review.frames(pipe)
			if frames.is_empty():
				continue
			var density := DevMode.knight_density(opts, key)
			var bounds := Main.Menu.Comparison._bounds(frames, density)
			for frame: Array in frames:
				var rect := Rect2(-frame[4] / density, -frame[5] / density, frame[2] / density, frame[3] / density)
				_check(bounds.encloses(rect), "Fora do cartão: %s/%s" % [pipe, key])
		var steps := 12 if pipe in DevMode.KNIGHT_HD2X else 8
		_check(clips.walk.size() >= steps and clips.ult_walk.size() >= steps, "Passada (%d+): %s" % [steps, pipe])
		if pipe in DevMode.KNIGHT_HD2X:
			_check(clips.idle.size() >= 8 and clips.ult_idle.size() >= 8, "Idle 8+: " + pipe)
			_check(clips.melee.size() >= 8 and clips.air_melee.size() >= 8 and clips.ult_melee.size() >= 8, "Melee 8+: " + pipe)
			_check(clips.shoot.size() >= 6 and clips.jump.size() >= 6 and clips.fall.size() >= 6 and clips.crouch.size() >= 6 and clips.dash.size() >= 6 and clips.death.size() >= 6, "Mínimo 6+ quadros: " + pipe)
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

	# Sol (Eclipse Dourado · Castanho-Âmbar Quente) isolado em game/dev/sol/ com 16 clipes (básicos + crouch_walk + dash direcional).
	var sol_tex := DevMode.sol_texture()
	var sol_clips := DevMode.sol_clips()
	var sol_port := DevMode.sol_portrait()
	_check(sol_tex != null and sol_tex.get_width() >= 256 and sol_tex.get_height() >= 256, "Atlas do Sol carregado")
	_check(sol_port != null and sol_port.get_size() == Vector2(384, 225), "Retrato do Sol 384×225")
	_check(Main.Cast.ACCENTS.get("sol") == Color("f2c94c") and Main.Cast.DASH_TINTS.get("sol") == Color("f2c94c"), "Acento e rastro dourados do Sol")
	var sol_expected := {
		"idle": 4, "walk": 6, "jump": 3, "fall": 2, "crouch": 2, "crouch_walk": 4, "wall": 2,
		"aim": 4, "shoot": 4, "dash": 4, "dash_up": 4, "dash_diag_up": 4, "dash_diag_down": 4,
		"dash_down": 4, "melee": 4, "death": 4,
	}
	for clip_name: String in sol_expected:
		_check(sol_clips.has(clip_name) and sol_clips[clip_name].size() == sol_expected[clip_name], "Clipe Sol %s (%d quadros)" % [clip_name, sol_expected[clip_name]])
		for fr: Array in sol_clips[clip_name]:
			_check(fr.size() == 6 and fr[0] >= 0 and fr[1] >= 0 and fr[2] > 0 and fr[3] > 0 and fr[0] + fr[2] <= sol_tex.get_width() and fr[1] + fr[3] <= sol_tex.get_height() / 2, "Recorte Sol/%s dentro da metade superior" % clip_name)
	var fs := {"hero": "sol", "aim": Vector2.RIGHT, "vel": Vector2(455.0, 0.0), "facing": 1, "grounded": true}
	var fs_still := {"hero": "sol", "aim": Vector2.RIGHT, "vel": Vector2.ZERO, "facing": 1, "grounded": true}
	_check(Main.Cast._pose(fs, "idle", 0.0, false, sol_clips) == sol_clips.idle[0], "Sol idle[0]")
	_check(Main.Cast._pose(fs, "idle", 0.4, false, sol_clips) == sol_clips.idle[2], "Sol idle anima")
	_check(Main.Cast._pose(fs, "run", 0.0, false, sol_clips) == sol_clips.walk[0], "Sol run usa walk[0]")
	_check(Main.Cast._pose(fs, "run", 0.15, false, sol_clips) in sol_clips.walk, "Sol run anima walk")
	_check(Main.Cast._pose(fs, "jump", 0.0, false, sol_clips) == sol_clips.jump[0], "Sol jump[0]")
	_check(Main.Cast._pose(fs, "fall", 0.0, false, sol_clips) == sol_clips.fall[0], "Sol fall[0]")
	_check(Main.Cast._pose(fs_still, "crouch", 0.0, false, sol_clips) == sol_clips.crouch[0], "Sol crouch parado usa crouch[0]")
	_check(Main.Cast._pose(fs, "crouch", 0.15, false, sol_clips) in sol_clips.crouch_walk, "Sol andando agachado usa crouch_walk")
	_check(Main.Cast._pose(fs, "wall", 0.0, false, sol_clips) == sol_clips.wall[0], "Sol wall[0]")
	_check(Main.Cast._pose(fs, "aim", 0.0, false, sol_clips) == sol_clips.aim[0], "Sol aim[0]")
	_check(Main.Cast._pose(fs, "aim", 0.5, false, sol_clips) == sol_clips.aim[3], "Sol aim termina no quadro 3")
	_check(Main.Cast._pose(fs, "shoot", 0.5, false, sol_clips) == sol_clips.shoot[2], "Sol shoot anima")
	_check(Main.Cast._pose(fs, "dash", 0.5, false, sol_clips) == sol_clips.dash[2], "Sol dash lateral anima")
	var fs_up := {"hero": "sol", "aim": Vector2.UP, "vel": Vector2(0.0, -455.0), "facing": 1, "grounded": false}
	var fs_down := {"hero": "sol", "aim": Vector2.DOWN, "vel": Vector2(0.0, 455.0), "facing": 1, "grounded": false}
	var fs_dup := {"hero": "sol", "aim": Vector2(1.0, -1.0).normalized(), "vel": Vector2(320.0, -320.0), "facing": 1, "grounded": false}
	var fs_ddown := {"hero": "sol", "aim": Vector2(1.0, 1.0).normalized(), "vel": Vector2(320.0, 320.0), "facing": 1, "grounded": false}
	_check(Main.Cast._pose(fs_up, "dash", 0.5, false, sol_clips) in sol_clips.dash_up, "Sol dash para cima usa dash_up")
	_check(Main.Cast._pose(fs_down, "dash", 0.5, false, sol_clips) in sol_clips.dash_down, "Sol dash para baixo usa dash_down")
	_check(Main.Cast._pose(fs_dup, "dash", 0.5, false, sol_clips) in sol_clips.dash_diag_up, "Sol dash diagonal cima usa dash_diag_up")
	_check(Main.Cast._pose(fs_ddown, "dash", 0.5, false, sol_clips) in sol_clips.dash_diag_down, "Sol dash diagonal baixo usa dash_diag_down")
	_check(Main.Cast.dash_angle(fs_up, false) == 0.0 and Main.Cast.dash_angle(fs_down, false) == 0.0, "Sol com dash direcional não gira o sprite")
	_check(Main.Cast._pose(fs, "melee", 0.5, false, sol_clips) == sol_clips.melee[2], "Sol melee anima")
	_check(Main.Cast._pose(fs, "death", 0.9, false, sol_clips) == sol_clips.death[3], "Sol death termina no chão")
	_check(Main.Cast._pose(fs, "ult", 0.5, false, sol_clips) in sol_clips.aim, "Sol ult faz fallback limpo para aim")


func _test_eclipse_rotation() -> void:
	var sim := Arena.new()
	sim.setup({"humans": 4, "bots": 0, "map": "eclipse_1", "target": 7})
	for id: String in Maps.ECLIPSE:
		var grid := Maps.new(id)
		var rows: Array = Maps.LAYOUTS[id]
		_check(rows.size() == 18 and rows.all(func(row: String) -> bool: return row.length() == 32), id + ": 32×18")
		_check(id in Maps.LEVELS and id in Maps.ARENAS.eclipse, id + ": promovido para a arena oficial Cidade do Eclipse")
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


func _test_cidadela_zenite() -> void:
	_check(Maps.ZENITE.size() == 7, "Cidadela do Zênite possui exatamente 7 fases")
	var sim := Arena.new()
	sim.setup({"humans": 4, "bots": 0, "map": "zenite_1", "target": 7})
	for i in Maps.ZENITE.size():
		var id: String = Maps.ZENITE[i]
		var next_id: String = Maps.ZENITE[(i + 1) % Maps.ZENITE.size()]
		_check(id in Maps.LAYOUTS and id in Maps.STARTS, id + ": registrada em Maps")
		_check(id not in Maps.LEVELS and id not in Maps.ARENAS, id + ": fora das listas oficiais")
		_check(Maps.next_zenite(id) == next_id, id + ": next_zenite aponta para " + next_id)
		_check(DevMode.level_id(id) == id and DevMode.arena_name(id) == "Cidadela do Zênite", id + ": DevMode")
		_check(DevMode.MAP_LABELS[next_id] in DevMode.progression(id, false), id + ": progressão anuncia próxima rodada")
		var rows: Array = Maps.LAYOUTS[id]
		_check(rows.size() == 18 and rows.all(func(row: String) -> bool: return row.length() == 32), id + ": 32×18")
		var grid := Maps.new(id)
		_check(grid.fragile.size() <= 31 and grid.starts.size() == 4, id + ": máscara e 4 spawns")
		var bg_tex: Texture2D = load("res://dev/maps/zenite/%s_bg.webp" % id)
		var blk_tex: Texture2D = load("res://dev/maps/zenite/%s_blocks.png" % id)
		_check(bg_tex != null and bg_tex.get_size() == Vector2(972, 552), id + ": fundo pixel art carregado")
		_check(blk_tex != null and blk_tex.get_size() == Vector2(1920, 1080), id + ": blocos pixel art carregados")
		if not grid.fragile.is_empty():
			var brk_tex: Texture2D = load("res://dev/maps/zenite/%s_break.png" % id)
			_check(brk_tex != null and brk_tex.get_width() == 480, id + ": atlas de blocos frágeis carregado")
		_check(sim.state.level == id and sim.state.map == id and sim.state.platforms == grid.blocks, id + ": rodada em ordem")
		var occupied := []
		for f: Dictionary in sim.state.fighters:
			var foot: Vector2 = f.pos + Vector2.DOWN * f.half.y
			_check(foot not in occupied and grid.kind(foot) == Maps.STONE and not grid.blocked(f.pos, f.half), id + ": início seguro")
			occupied.append(foot)
		for _tick in R.COUNTDOWN:
			sim.step([])
		var winner := i % 2
		for j in 4:
			if j != winner:
				sim.state.fighters[j].alive = false
		sim.step([])
		_check(sim.state.phase == "roundover" and sim.state.level == id, id + ": aguarda placar antes de rotacionar")
		for _tick in R.ROUND_OVER:
			sim.step([])
	_check(sim.state.level == "zenite_1" and sim.state.fighters[0].score == 4 and sim.state.fighters[1].score == 3, "Cidadela do Zênite fecha o ciclo de 7 fases sem zerar placar")
	# Test cracked tile collapse on zenite_6 and live switch
	sim.setup({"humans": 1, "bots": 1, "map": "zenite_6"})
	for _tick in R.COUNTDOWN + 1:
		sim.step([])
	var crack := sim._map.cracks[0]
	sim.state.fighters[0].pos = (Vector2(crack) + Vector2(.5, 0)) * Maps.TILE - Vector2.DOWN * R.HALF.y
	for _tick in R.CRACK_FUSE:
		sim.step([])
	_check(sim.state.broken != 0 and sim.state.platforms == Maps.platforms("zenite_6", sim.state.broken), "Câmara das Cinzas: laje trincada cede ao pisar")
	_check(sim.switch_dev_level("zenite_1") and sim.state.level == "zenite_1", "Troca ao vivo entre fases Zênite")
	_check(sim.switch_dev_level("eclipse_1") and sim.state.level == "eclipse_1", "Retorno ao vivo de Zênite para Eclipse")
	sim.setup({"humans": 1, "bots": 0, "map": "zenite_4"})
	sim._round()
	_check(sim.state.training and sim.state.level == "zenite_4", "Treino livre no Zênite mantém a fase escolhida")
	sim.setup({"humans": 2, "bots": 0, "map": "ice"})
	_check(not sim.switch_dev_level("zenite_1") and sim.state.map == "ice", "Zênite bloqueada no Versus oficial")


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
	var seen := []
	for i in DevMode.DEV_ROSTER.size():
		seen.append(app.menu.config.characters[0])
		app.menu._adjust("p0", 1)
	for id in DevMode.DEV_ROSTER:
		_check(id in seen, "Cartão individual: " + id)
	_check(app.menu.config.characters[0] == "guts", "Volta ao Guts")
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	await process_frame
	_check(app.menu.page == "rules" and app.menu.dev_mode, "Avança para as regras do Dev")
	app.menu._activate("tests")
	app.menu._activate("compare")
	var cmp := app.menu.comparison
	_check(cmp.a == "guts" and cmp.b == "storm", "A/B abre nos participantes")
	app.menu._key("down")
	_check(app.menu.focus == "cmp_b", "Navega entre os lados")
	app.menu._adjust("cmp_b", 1)
	app.menu._adjust("step", -1)
	_check(cmp.speed == 3 and cmp.index(cmp.count()) == cmp.count() - 1, "Passo negativo congela no último quadro")
	app.menu._back()
	app.menu._back()
	_check(app.menu.page == "rules" and app.menu.config.characters[1] == "storm", "Comparação não muda a escalação")
	app.menu._activate("go")
	_check(app.menu.page == "world", "Regras levam ao mapa-múndi")
	for i in DevMode.MAP_MODES.size():
		_check(app.menu.config.map == DevMode.level_id(DevMode.MAP_MODES[i]), "Mapa %d" % i)
		app.menu._key("right")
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
	_check(app.state.level == "eclipse_3" and app.menu.dev_opts.picks[0] == "guts", "R3 com repique avança exatamente 1 mapa")
	# Tecla Z alterna entre as 7 fases da Cidadela do Zênite com filtro NEAREST e retorna para eclipse_3
	var zkey := InputEventKey.new()
	zkey.pressed = true
	app.menu.dev_opts.show_banner = true
	for i in Maps.ZENITE.size():
		zkey.keycode = KEY_Z
		app._input(zkey)
		var zid: String = Maps.ZENITE[i]
		_check(app.state.level == zid and app.level.arena_id == zid and app.level.blocks == app.state.platforms, "Tecla Z avança para " + zid)
		_check(app.level.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST and DevMode.MAP_LABELS[zid] in app.hud.dev_banner, zid + ": filtro NEAREST e banner")
	zkey.keycode = KEY_2
	app._input(zkey)
	app.menu.dev_opts.show_banner = false
	_check(app.state.level == "eclipse_3", "Tecla 2 retorna para Rosácea após ciclo Zênite")
	app._pause()
	app.menu._activate("tests")
	app.menu._adjust("test_pick", 1)
	app.menu._adjust("test_map", 1)
	app.menu._back()
	_check(app.state.level == "eclipse_3" and app.menu.config.characters[0] == "guts", "Cancelar descarta testes")
	app.menu._activate("tests")
	app.menu._adjust("test_pick", 2)
	app.menu._adjust("test_map", 1)
	app.menu._activate("apply_test")
	_check(app.menu.visible and app.state.level == "eclipse_4" and app.cast.dev_opts.picks[0] == "ferro", "Troca rápida na pausa")
	app.menu._activate("tests")
	app.menu._adjust("test_pick", -1)
	app.menu._activate("apply_test")
	_check(not app.menu.visible and app.state.fighters[0].hero == "vyra", "Troca de classe reinicia com Vyra")
	app._home()
	app.menu._activate("dev")
	app.menu.config.bots = 3
	app.menu.config.characters = ["guts", "ferro", "breu", "vyra"]
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	app.menu._activate("go")
	app.menu._key("left")
	app.menu._activate("go")
	_check(app.active_config.characters == ["knight", "knight", "knight", "vyra"], "Simulação usa as classes")
	for i in 4:
		var f: Dictionary = app.state.fighters[i]
		_check(app.hud._hero_label(f) == ["Guts", "Ferro Negro", "Breu", "Vyra"][i], "HUD por assento")
		if i < 3:
			_check(app.cast._look(f).texture == DevMode.knight_texture(DevMode.for_pick(app.menu.config.characters[i])), "Folha própria por jogador")
	for tick in 350:
		app.arena.step([{}])
	app._consume(app.arena.events)
	_check(app.state.map == "ice" and app.menu.dev_opts.map_mode == "ice", "Salão sorteado mantém Fortaleza")
	app._handle_dev_shortcut(r3_down, false, true)
	_check(app.state.map == "eclipse_1", "Da Fortaleza para Eclipse")
	# Live in-match SFX kit cycling via Back/View (gamepad) and KEY_8 (keyboard), plus SFX Lab screen
	_check(app.menu.dev_opts.sfx_kit == "atual" and app.audio.dev_sfx_kit() == "atual", "Modo Dev inicia no kit SFX atual")
	var back_btn := InputEventJoypadButton.new()
	back_btn.device = 0
	back_btn.button_index = JOY_BUTTON_BACK
	back_btn.pressed = true
	app._handle_dev_shortcut(back_btn, false, true)
	_check(app.menu.dev_opts.sfx_kit == "lol_yasuo" and app.audio.dev_sfx_kit() == "lol_yasuo", "View/Share troca para Kit 1 LoL Lâmina & Vento ao vivo")
	_check("Lâmina & Vento" in app.hud.message, "Toast HUD mostra o kit SFX ativo")
	var k8 := InputEventKey.new()
	k8.keycode = KEY_8
	k8.pressed = true
	app._handle_dev_shortcut(k8, true, false)
	_check(app.menu.dev_opts.sfx_kit == "lol_agua" and app.audio.dev_sfx_kit() == "lol_agua", "Tecla 8 avança para Kit 2 LoL Maré & Aço")
	app._pause()
	app.menu._activate("sfx_lab")
	_check(app.menu.page == "sfx_lab", "Pausa Dev abre Laboratório de SFX diretamente")
	app.menu._adjust("sfx_kit", 1)
	_check(app.menu.dev_opts.sfx_kit == "lol_sombra" and app.audio.dev_sfx_kit() == "lol_sombra", "Laboratório de SFX troca para LoL Sombra & Precisão")
	app.menu._activate("cue_mizu_ult")
	_check(app.menu.sfx_lab.last_cue == "mizu_ult" and app.menu.sfx_lab.plays == 1, "Botão de cue dispara preview no Laboratório de SFX")
	app.menu._back()
	_check(app.menu.page == "pause", "Voltar do Laboratório de SFX retorna para Pausa")
	app._home()
	app.menu._activate("dev")
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	app.menu._adjust("bots", 1)
	app.menu.dev_opts.show_banner = true
	app.menu._activate("go")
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
	_check(app.audio.dev_sfx_kit() == "atual", "Voltar ao título restaura o kit oficial de áudio")
	_check(app.menu.config.characters == Main.Menu.DEFAULT_MATCH.characters and app.hud.dev_opts.is_empty(), "Elenco oficial intacto")
	_check("knight" not in app.menu.config.characters and "sol" not in app.menu.config.characters and "vyra" not in app.menu.config.characters, "Elenco oficial do Versus permanece intacto")
	app.audio.shutdown()
	await create_timer(.35).timeout
	app.queue_free()
	await process_frame
