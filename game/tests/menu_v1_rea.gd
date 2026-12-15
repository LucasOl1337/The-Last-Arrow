extends SceneTree

## End-to-end v1.0.0 UI, Menu, HUD, Controller & Keyboard UX audit suite.
## Covers: 5 Versus modes, 11 Arenas (960x540 backdrops + 320x156 cards), 2 Heroes,
## 89 Modifiers (categories, presets, global & per-player), 12 Fendas + 2 Gauntlets
## + Dark World (5 campaigns incl. Boss Rush) + 3 Difficulties (Normal/Hardcore/Lendário),
## Title navigation and save preservation,
## and LAN Host setup (2 heroes + 11 arenas).
const History := preload("res://sim/awards.gd")
const Main := preload("res://main.gd")
const Palette := preload("res://ui/palette.gd")
const Rules := preload("res://sim/rules.gd")
const Campaign := preload("res://sim/campaign.gd")
const DarkWorld := preload("res://sim/dark_world.gd")
const Variants := preload("res://sim/variants.gd")
const Protocol := preload("res://net/protocol.gd")

var app: Main
var checks := 0
var failures := 0


class PadMenu extends "res://ui/menu.gd":
	var ids := [0]
	func devices() -> Array:
		return ids.duplicate()
	func family(id: int) -> String:
		if prefs.icons != "auto":
			return prefs.icons
		return "ps" if id == 0 else _fallback


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("menu_v1_rea: " + msg)


func _frame() -> void:
	await process_frame
	await process_frame


func _tap(code: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	app._input(e)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	app._input(up)
	await _frame()


func _pad(button: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	app._input(e)
	var up := InputEventJoypadButton.new()
	up.button_index = button
	up.pressed = false
	app._input(up)
	await _frame()


func _step(n: int) -> void:
	for i in n:
		app._physics_process(Rules.DT)
		if i % 2 == 0:
			app._process(2 * Rules.DT)


func _run() -> void:
	var temp := OS.get_environment("TLA_TEST_HOME")
	if temp.is_empty() or OS.get_user_data_dir().get_base_dir() != temp:
		printerr("Execute tools/test-session.sh para isolar os arquivos de progresso.")
		quit(2)
		return
	app = Main.new()
	app.menu.free()
	app.menu = PadMenu.new()
	root.add_child(app)
	app.menu.using_pad = false
	app.set_process_input(false)
	app.set_physics_process(false)
	app.set_process(false)
	await _frame()

	await _test_cards_and_heroes()
	await _test_versus_setup_and_variants()
	await _test_campaign_12_gauntlets_dark_world()
	await _test_title_navigation()
	await _test_saved_data()
	await _test_lan_2_heroes_11_arenas()

	app.free()
	await create_timer(.35).timeout
	print("Menu & UX v1.0.0 REA: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _test_cards_and_heroes() -> void:
	# 1. All 11 Versus arenas have prebaked 960x540 backdrops & 320x156 cards
	for aid: String in Protocol.MAPS:
		_check(Palette.BACKDROPS.has(aid), "Backdrop prebaked para arena %s" % aid)
		_check(Palette.MAP_CARDS.has(aid), "Card prebaked para arena %s" % aid)
		var bg := Palette.backdrop_for(aid)
		var card := Palette.card_for(aid)
		_check(bg != null and bg.get_size() == Vector2(960, 540), "Backdrop 960x540 em %s" % aid)
		_check(card != null and card.get_size() == Vector2(320, 156), "Card 320x156 em %s" % aid)
	# Sub-layout resolution (e.g. ice_hall, forge_anvil) resolves cleanly without falling back to moss
	_check(Palette.backdrop_for("ice_hall") == Palette.BACKDROPS.ice, "ice_hall resolve para backdrop ice")
	_check(Palette.card_for("ice_storm") == Palette.MAP_CARDS.ice, "ice_storm resolve para card ice")
	_check(Palette.backdrop_for("forge_anvil") == Palette.BACKDROPS.forge, "forge_anvil resolve para backdrop forge")
	# 2. All 4 heroes have portraits and 2-line non-clipping descriptions on 4-player cards
	_check(Palette.HEROES == ["mizu", "storm"], "Somente Mizu e Storm no elenco")
	for h: String in ["mizu", "storm", "kazan", "nyx"]:
		_check(Palette.HERO.has(h) and Palette.FACES.has(h), "Dados e retratos de %s" % h)
		var wrapped := Palette.wrap_text(Palette.HERO[h][2], 150)
		_check(wrapped.size() <= 2, "Descrição de %s cabe em <=2 linhas no cartão de 4P (%d linhas)" % [h, wrapped.size()])


func _test_versus_setup_and_variants() -> void:
	var menu := app.menu
	_check(menu.page == "title" and menu.focus == "play", "Início no título")
	await _tap(KEY_ENTER)
	_check(menu.page == "setup", "Entrar em Montar Partida")

	# Cycle all 5 Versus modes
	var seen_modes := {}
	for _i in Palette.LOCAL_MODES.size():
		seen_modes[menu.config.mode] = true
		menu._adjust("mode", 1)
		await _frame()
	_check(seen_modes.size() == 5, "Todos os 5 modos Versus selecionáveis (%s)" % [seen_modes.keys()])
	for m in ["versus", "last", "headhunter", "team_deathmatch", "warlord"]:
		_check(seen_modes.has(m), "Modo %s acessível no menu" % m)

	# Switch to Equipes (team_deathmatch) and toggle teams via keyboard T and pad X
	menu.config.mode = "team_deathmatch"
	menu.config.humans = 1
	menu.config.bots = 3
	await _tap(KEY_F5)
	_check(menu.page == "archers", "Escolha separada das regras")
	menu._set_focus("p0")
	await _frame()
	var t0_before: int = int(menu.config.teams[0])
	await _tap(KEY_T)
	_check(int(menu.config.teams[0]) == 1 - t0_before, "Tecla T alterna time em Equipes")
	await _pad(JOY_BUTTON_X)
	_check(int(menu.config.teams[0]) == t0_before, "Botão X no controle alterna time em Equipes")

	_check(not menu.items.any(func(i): return i.id == "map"), "Sem seletor de arena nos participantes")
	await _tap(KEY_ENTER)
	await _tap(KEY_F5)
	_check(menu.page == "arena" and menu.focus == "go", "Etapa própria de arena")
	# Cycle all 11 arenas + rift1 and ensure redraw succeeds for every arena
	var seen_maps := {}
	for _i in Palette.MAPS.size():
		seen_maps[menu.config.map] = true
		var illustration := menu.scenery_for(menu.config.map)
		_check(illustration != Palette.backdrop_for(menu.config.map) and illustration != Palette.card_for(menu.config.map),
				"A ilustração não usa a arena montada: " + menu.config.map)
		menu._adjust("map", 1)
		await _frame()
	_check(seen_maps.size() == 12, "Todas as 11 arenas + rift1 ciclam no menu (%d)" % seen_maps.size())
	for req_map in ["forge", "court", "moon", "vessel", "abyss"]:
		_check(seen_maps.has(req_map), "Nova arena %s acessível em Montar Partida" % req_map)

	await _pad(JOY_BUTTON_DPAD_RIGHT)
	var selected := menu.config.duplicate(true)
	await _pad(JOY_BUTTON_B)
	await _tap(KEY_F5)
	_check(menu.page == "arena" and menu.config == selected and selected.map == "totem", "Templo e grupo mantidos ao voltar")
	await _tap(KEY_ESCAPE)
	# Cycle twice on P1
	var seen_heroes := {}
	for _i in 4:
		seen_heroes[menu.config.characters[0]] = true
		menu._adjust("p0", 1)
		await _frame()
	_check(seen_heroes.size() == 2 and seen_heroes.has_all(Palette.HEROES), "Dois heróis em Montar Partida")

	await _tap(KEY_ESCAPE)
	# Open Modificadores (89 Variantes) from Setup
	menu._activate("variants")
	await _frame()
	_check(menu.page == "variants", "Abrir tela de Modificadores")
	var total_listed := 0
	for c in Variants.CATEGORIES:
		total_listed += Variants.by_category(c.id).size()
	_check(total_listed == 89, "89 Variantes expostas nas 7 categorias")

	# Switch categories with E / RB
	var cat0 := menu.variant_cat
	await _tap(KEY_E)
	_check(menu.variant_cat == posmod(cat0 + 1, Variants.CATEGORIES.size()), "E avança categoria de variantes")
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	_check(menu.variant_cat == posmod(cat0 + 2, Variants.CATEGORIES.size()), "RB avança categoria de variantes (Flechas)")

	# Toggle global & per-player on Flechas category (has per_player variants like NoArrows/SingleArrow)
	menu._set_focus("v_0")
	await _frame()
	await _tap(KEY_ENTER)
	_check(Variants.count_active(menu.config.variants) >= 1, "Enter ativa modificador global")
	await _tap(KEY_ENTER)
	await _tap(KEY_1)
	_check(Variants.count_active(menu.config.variants) >= 1, "Tecla 1 ativa modificador por jogador (P1)")

	# Apply presets (Torneio 1v1, Caos Aleatório, Limpar Tudo)
	menu._activate("vpre_1")
	await _frame()
	_check(Variants.count_active(menu.config.variants) >= 3, "Preset Torneio 1v1 aplica modificadores")
	menu._activate("vpre_3")
	await _frame()
	_check(Variants.count_active(menu.config.variants) >= 3, "Preset Caos Aleatório sorteia modificadores")
	menu._activate("vpre_4")
	await _frame()
	_check(Variants.count_active(menu.config.variants) == 0, "Preset Limpar Tudo zera modificadores")

	# Return to Setup and launch a Warlord match on Abyss
	await _tap(KEY_ESCAPE)
	_check(menu.page == "setup", "Voltar dos Modificadores para Montar Partida")
	menu.config.mode = "warlord"
	menu.config.map = "abyss"
	menu.config.humans = 1
	menu.config.bots = 1
	await _tap(KEY_F5)
	await _tap(KEY_ENTER)
	await _tap(KEY_F5)
	await _tap(KEY_ENTER)
	_step(Rules.COUNTDOWN + 5)
	_check(app.mode == "playing" and app.state.mode == "warlord" and app.state.map == "abyss",
			"Partida de Cálice no Abismo do Cataclismo iniciada pelo menu")
	app._home()
	await _frame()


func _enter_world() -> void:
	_check(not app.menu.items.any(func(i): return i.id == "stage"), "Sem mapa junto das regras")
	await _tap(KEY_F5)
	await _tap(KEY_ENTER)
	await _tap(KEY_F5)
	_check(app.menu.page == "world", "Expedição passa pelo mapa depois dos arqueiros")


func _test_campaign_12_gauntlets_dark_world() -> void:
	var menu := app.menu
	menu._activate("campaign")
	await _frame()
	_check(menu.page == "setup" and menu.config.mode == "campaign", "Entrar em Campanha")

	# 1. Verify 3 difficulties: Normal -> Hardcore -> Lendário -> Normal
	_check(int(menu.config.get("difficulty_tier", 0)) == 0 and not menu.config.hardcore, "Campanha inicia em Normal")
	menu._adjust("mode", 1)
	await _frame()
	_check(int(menu.config.difficulty_tier) == 1 and menu.config.hardcore, "Dificuldade 2: Hardcore")
	menu._adjust("mode", 1)
	await _frame()
	_check(int(menu.config.difficulty_tier) == 2 and menu.config.hardcore, "Dificuldade 3: Lendário")
	menu._adjust("mode", 1)
	await _frame()
	_check(int(menu.config.difficulty_tier) == 0 and not menu.config.hardcore, "Ciclo volta para Normal")

	# 2. Verify all 12 Fendas selectable and launch Fenda 12 (King Reaper)
	await _enter_world()
	var group: Array = menu.config.characters.duplicate()
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(menu.config.stage == 2 and Campaign.stage_name_for(2) == "Portões Gêmeos", "Portões Gêmeos pelo controle")
	for i in 6:
		await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(menu.config.stage == 8 and menu.config.map == "ice_hall", "Salão dos Cristais 8/12")
	await _pad(JOY_BUTTON_B)
	_check(menu.page == "archers" and menu.config.characters == group and menu.confirmed[0], "Voltar mantém o grupo")
	await _tap(KEY_F5)
	_check(menu.page == "world" and menu.config.stage == 8, "Mapa mantém o foco")
	var fendas_seen := {}
	for _i in Campaign.TOTAL_STAGES:
		fendas_seen[menu.config.stage] = Campaign.stage_name_for(menu.config.stage)
		menu._adjust("stage", 1)
		await _frame()
	_check(fendas_seen.size() == 12, "Todas as 12 Fendas selecionáveis (%d)" % fendas_seen.size())
	menu.config.stage = 12
	menu._sync_campaign_config()
	await _frame()
	await _tap(KEY_F5)
	_step(Rules.COUNTDOWN + 6)
	_check(app.mode == "playing" and app.state.round == 12 and int(app.state.get("stage_count", 0)) == 12,
			"Fenda 12 iniciada com stage_count=12 e HUD ativo")
	app._home()
	await _frame()

	# 3. Verify 2 Gauntlets (Horda das Sombras & Horda dos Arqueiros)
	menu._activate("campaign")
	await _frame()
	menu._adjust("expedition", 1)
	await _frame()
	_check(menu.campaign_expedition == "gauntlet" and menu.config.get("gauntlet", "") == "shadow_horde",
			"Expedição Gauntlet seleciona Horda das Sombras")
	await _enter_world()
	menu._adjust("stage", 1)
	await _frame()
	_check(menu.config.get("gauntlet", "") == "archer_horde", "Segunda Horda: Horda dos Arqueiros")
	await _tap(KEY_F5)
	_step(Rules.COUNTDOWN + 6)
	_check(app.mode == "playing" and app.state.get("campaign_kind", "") == "gauntlet" and int(app.state.waves) == 6,
			"Gauntlet de 6 ondas iniciado pelo menu")
	app._home()
	await _frame()

	# 4. Verify Mundo das Fendas (5 campaigns incl. Boss Rush) on Lendário!
	menu._activate("campaign")
	await _frame()
	menu._adjust("expedition", 1)
	await _frame()
	_check(menu.campaign_expedition == "dark_world" and menu.config.mode == "dark_world",
			"Expedição alterna para Mundo das Fendas")
	await _enter_world()
	var dw_seen := {}
	for _i in DarkWorld.ORDER.size():
		dw_seen[menu.config.get("dark_world", "")] = true
		menu._adjust("stage", 1)
		await _frame()
	_check(dw_seen.size() == 5 and dw_seen.has("boss_rush"),
			"Todas as 5 campanhas do Mundo das Fendas + Boss Rush acessíveis")
	# Select Boss Rush on Lendário and launch
	menu.campaign_dw_idx = DarkWorld.ORDER.find("boss_rush")
	menu.config.difficulty_tier = 2
	menu._sync_campaign_config()
	await _frame()
	await _tap(KEY_F5)
	_step(Rules.COUNTDOWN + 6)
	_check(app.mode == "playing" and app.state.mode == "dark_world"
			and app.state.get("dark_world", "") == "boss_rush"
			and int(app.state.get("difficulty_tier", 0)) == 2
			and int(app.state.get("stage_count", 0)) == 5,
			"Provação dos Chefes (Boss Rush) no Lendário iniciada pelo menu")
	app._home()
	await _frame()
	# Reset expedition back to fendas
	menu.campaign_expedition = "fendas"


func _test_title_navigation() -> void:
	var menu := app.menu
	var expected := ["play", "campaign", "lan", "guide", "settings", "quit"]
	menu.open("title")
	await _frame()
	_check(menu.items.map(func(i): return i.id) == expected, "Ordem das opções do título")
	for pad in [false, true]:
		for step in [1, -1]:
			for i in expected.size():
				if pad:
					await _pad(JOY_BUTTON_DPAD_DOWN if step > 0 else JOY_BUTTON_DPAD_UP)
				else:
					await _tap(KEY_DOWN if step > 0 else KEY_UP)
				_check(menu.focus == expected[posmod(step * (i + 1), expected.size())], "Foco circular sem lacunas")
	for obsolete in ["trials", "next_trial", "open_trials", "start_trial", "archives"]:
		menu.open(obsolete)
		menu._activate(obsolete)
		await _frame()
		_check(menu.page == "title" and app.mode == "home", "Rota indisponível: " + obsolete)
	menu._activate("guide")
	await _frame()
	_check(menu.page == "guide", "Como jogar continua acessível")
	await _tap(KEY_ESCAPE)


func _test_saved_data() -> void:
	var menu := app.menu
	var history := History.empty_archive()
	history.matches_played = 17
	history.wins_by_hero.nyx = 3
	_check(History.save_archive(history), "Histórico de teste")
	menu.unlock(8, false)
	var preferences := menu.Preferences.read()
	preferences.music = 7
	menu.Preferences.store(preferences)
	var hashes := {}
	for path in [menu.PROGRESS, menu.Preferences.FILE, History.STATS_FILE]:
		hashes[path] = FileAccess.get_sha256(path)
	menu.open("settings")
	await _frame()
	menu.open("title")
	menu.open("archives")
	await _frame()
	_check(menu.page == "title" and menu._unlocked(false) >= 8, "Fases preservadas sem Arquivos")
	_check(menu.Preferences.read().music == 7, "Preferências preservadas")
	for path in hashes:
		_check(hashes[path] != "" and hashes[path] == FileAccess.get_sha256(path), "Dados intactos: " + path)


func _test_lan_2_heroes_11_arenas() -> void:
	var menu := app.menu
	menu._activate("lan")
	await _frame()
	menu._activate("host")
	await _frame()
	_check(menu.page == "setup" and menu.host_setup, "Entrar na configuração de Duelo em Rede")
	await _tap(KEY_F5)
	await _tap(KEY_ENTER)
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	await _tap(KEY_F5)
	var lan_maps := {}
	for _i in Protocol.MAPS.size():
		lan_maps[menu.config.map] = true
		menu._adjust("map", 1)
		await _frame()
	_check(lan_maps.size() == 11, "Todas as 11 arenas disponíveis no Duelo em Rede (%d)" % lan_maps.size())
	await _tap(KEY_ESCAPE)
	var lan_heroes := {}
	for _i in 4:
		lan_heroes[menu.config.characters[0]] = true
		menu._adjust("p0", 1)
		await _frame()
	_check(lan_heroes.size() == 2 and lan_heroes.has_all(Palette.HEROES), "Dois heróis no Duelo em Rede")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	_check(menu.page == "title" and not menu.host_setup, "Retorno limpo do Duelo em Rede")
