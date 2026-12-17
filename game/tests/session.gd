extends SceneTree

## Local flow through the production input path. Use tools/test-session.sh
## for an isolated preferences folder.
const Main := preload("res://main.gd")
const Maps := preload("res://sim/maps.gd")
const Rules := preload("res://sim/rules.gd")
const Preferences := preload("res://ui/preferences.gd")
var app: Main
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _draw_frame() -> void:
	await process_frame
	await process_frame


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	app._input(event)


func _tap(code: Key) -> void:
	_key(code, true)
	_key(code, false)
	await _draw_frame()


func _pad(button: JoyButton) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	app._input(e)
	await _draw_frame()


func _click(x: float, y: float) -> void:
	var e := InputEventMouseButton.new()
	e.position = Vector2(x, y)
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	app._input(e)
	await _draw_frame()


func _item_center(id: String) -> Vector2:
	for item in app.menu.items:
		if item.id == id:
			return item.rect.get_center()
	return Vector2.ZERO


func _step(n: int) -> void:
	for i in n:
		app._physics_process(Rules.DT)
		if i % 2 == 0:
			app._process(2 * Rules.DT)


func _run() -> void:
	var temp := OS.get_environment("TLA_TEST_HOME")
	if temp.is_empty() or OS.get_user_data_dir().get_base_dir() != temp:
		printerr("Execute tools/test-session.sh para isolar as preferências.")
		quit(2)
		return
	app = Main.new()
	root.add_child(app)
	# Only deliver the synthetic input below, even when other gamepads are active.
	app.set_process_input(false)
	app.set_physics_process(false)
	app.set_process(false)
	await _draw_frame()
	await _menus()
	await _solo_training()
	await _match()
	await _camera()
	await _cursor()
	await _results()
	await _campaign()
	await _lan_setup()
	app.free()
	_migration()
	await create_timer(.45).timeout
	print("Sessão local: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _menus() -> void:
	_check(app.mode == "home" and app.menu.focus == "versus", "Tela inicial destaca Versus")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(app.menu.focus == "coop", "Direita destaca Co-op")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(app.menu.focus == "settings", "Descer de Co-op leva a Opções na mesma coluna")
	await _pad(JOY_BUTTON_DPAD_UP)
	_check(app.menu.focus == "coop", "Subir de Opções volta para Co-op")
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	_check(app.menu.page == "settings", "Opções pelo controle")
	_check(app.menu.prefs.layout == "mouse" and app.menu.focus == "pad_layout", "Teclado e mouse por padrão no PC")
	# 2D directional navigation from Voltar goes straight up to the last row (#4).
	app.menu._set_focus("back")
	await _draw_frame()
	await _tap(KEY_UP)
	_check(app.menu.focus == "names", "Subir de Voltar em Opções sobe para a última linha")
	await _tap(KEY_DOWN)
	_check(app.menu.focus == "back" or app.menu.focus == "test_pad", "Descer retorna ao rodapé")
	await _click(961, 205)
	_check(app.menu.prefs.layout == "platform", "Clique na seta esquerda do valor")
	await _click(1251, 205)
	_check(app.menu.prefs.layout == "mouse", "Clique na seta direita do valor")
	await _click(780, 800)
	_check(app.menu.page == "test_pad" and app.menu.pad_check.visible, "Teste de controle no PC")
	await _tap(KEY_ESCAPE)
	_check(app.menu.page == "settings" and app.menu.focus == "test_pad", "Esc retorna ao botão de teste")
	await _tap(KEY_ENTER)
	await _click(1420, 803)
	_check(app.menu.page == "settings" and not app.menu.pad_check.visible, "Voltar do teste com o mouse")
	await _tap(KEY_F10)
	_check(Preferences.read().layout == "mouse" and Preferences.read().muted, "Preferências persistentes")
	await _tap(KEY_F10)
	await _tap(KEY_ESCAPE)
	_check(app.menu.page == "title" and app.menu.focus == "versus", "Volta ao título focando Versus")


func _solo_training() -> void:
	await _tap(KEY_ENTER)
	_check(app.menu.page == "archers" and app.menu.focus == "p0" and app.menu.config.map == "ice",
			"Versus abre seleção lateral com Fortaleza de Gelo padrão")
	_check(app.menu.config.humans == 1 and app.menu.config.bots == 0, "Entrada solo com 1 humano e 0 bots")
	await _tap(KEY_RIGHT)
	_check(app.menu.config.characters[0] == "storm", "Alternar arqueiro lateralmente")
	await _tap(KEY_LEFT)
	_check(app.menu.config.characters[0] == "mizu", "Retornar para Mizu")
	await _tap(KEY_ENTER)
	_check(app.menu.confirmed[0], "Confirmar P1 na coluna")
	await _tap(KEY_ENTER)
	_check(app.menu.page == "rules", "Avançar dos arqueiros para Regras da partida")
	var guide_pos := _item_center("guide")
	await _click(guide_pos.x, guide_pos.y)
	var guide := app.menu.pad_check
	_check(app.menu.page == "guide" and guide.teaching and guide.visible, "Guia jogável a partir de Regras")
	_key(KEY_D, true)
	guide._physics_process(Rules.DT)
	_check(guide._anim == "run", "Corrida no lugar sem controle")
	_key(KEY_D, false)
	_key(KEY_SPACE, true)
	guide._physics_process(Rules.DT)
	_check(guide._anim == "jump" and app.menu.page == "guide", "Espaço demonstra o pulo em vez de sair")
	_key(KEY_SPACE, false)
	await _tap(KEY_TAB)
	_check(app.menu.page == "guide" and not guide.visible, "Tabela dos dois teclados continua disponível")
	await _tap(KEY_TAB)
	await _click(720, 310)
	guide._physics_process(Rules.DT)
	_check(guide._anim == "aim" and guide._aim.y < 0, "Mira do mouse usa o personagem como origem")
	await _tap(KEY_ESCAPE)
	_check(app.menu.page == "rules" and app.menu.focus == "go", "Volta do guia para Regras")
	await _tap(KEY_ENTER)
	_check(app.menu.page == "world" and app.menu.config.map == "ice", "Mapa-múndi foca Fortaleza de Gelo")
	await _tap(KEY_RIGHT)
	_check(app.menu.page == "world" and app.menu.config.map == "eclipse", "Seta alterna Mapa-múndi para Cidade do Eclipse")
	await _tap(KEY_ENTER)
	_step(Rules.COUNTDOWN + 60)
	_check(app.mode == "playing" and app.state.phase == "playing" and app.state.training
			and app.state.fighters.size() == 1 and app.state.map == "eclipse"
			and app.state.level in Maps.ECLIPSE,
			"Treino livre inicia na Cidade do Eclipse oficial com uma das 4 fases")
	app._home()
	await _draw_frame()
	await _tap(KEY_ENTER)
	await _tap(KEY_ENTER)
	await _tap(KEY_ENTER)
	await _tap(KEY_ENTER)
	_check(app.menu.page == "world" and app.menu.config.map == "eclipse", "Retorno preserva Cidade do Eclipse")
	await _tap(KEY_LEFT)
	_check(app.menu.page == "world" and app.menu.config.map == "ice", "Seta retorna para Fortaleza de Gelo")
	await _tap(KEY_ENTER)
	_step(Rules.COUNTDOWN + 60)
	_check(app.mode == "playing" and app.state.phase == "playing" and app.state.training
			and app.state.fighters.size() == 1 and app.state.map == "ice",
			"Treino livre inicia sozinho na Fortaleza de Gelo sem encerrar rodada")
	# Self-elimination in training automatically respawns P1.
	app.state.fighters[0].alive = false
	_step(Rules.RESPAWN + 3)
	_check(app.state.fighters[0].alive and app.state.phase == "playing", "Treino livre renasce automaticamente")
	app._home()
	await _draw_frame()
	# With P2 column open on keyboard, confirming ONLY P1 still enters Treino livre solo.
	await _tap(KEY_ENTER)
	var p2_btn := _item_center("toggle_p2")
	await _click(p2_btn.x, p2_btn.y)
	_check(app.menu.config.humans == 2 and app.menu.config.bots == 0, "P2 opcional aberto no teclado")
	var p0_rect: Rect2 = app.menu.items[app.menu.items.find_custom(func(it): return it.id == "p0")].rect
	await _click(p0_rect.get_center().x, p0_rect.end.y - 10.0)
	_check(app.menu.confirmed[0] and not app.menu.confirmed[1] and app.menu._is_solo_training(),
			"Confirmar apenas P1 com P2 aberto já habilita Treino livre")
	await _tap(KEY_F5)
	_check(app.menu.page == "rules" and app.menu.config.humans == 1 and app.menu.config.bots == 0,
			"F5 avança solo ignorando P2 não confirmado")
	await _tap(KEY_ESCAPE)
	_check(app.menu.page == "archers" and app.menu.config.humans == 2 and app.menu.confirmed[0],
			"Voltar de Regras restaura coluna opcional de P2")
	await _tap(KEY_F5)
	await _tap(KEY_F5)
	await _tap(KEY_F5)
	_step(Rules.COUNTDOWN + 10)
	_check(app.mode == "playing" and app.state.training and app.state.fighters.size() == 1,
			"Inicia Treino livre solo com P2 não confirmado")
	app._home()
	await _draw_frame()


func _match() -> void:
	await _tap(KEY_ENTER)
	_check(app.menu.page == "archers", "Abrir seleção para duelo local")
	var p2_pos := _item_center("toggle_p2")
	await _click(p2_pos.x, p2_pos.y)
	_check(app.menu.config.humans == 2 and app.menu.config.bots == 0, "Dois humanos no mesmo teclado")
	# Confirm both archers via click on badges and advance through rules -> world -> start.
	for id in ["p0", "p1"]:
		var r: Rect2 = app.menu.items[app.menu.items.find_custom(func(it): return it.id == id)].rect
		await _click(r.get_center().x, r.end.y - 10.0)
	_check(app.menu.confirmed[0] and app.menu.confirmed[1], "Ambos confirmados na seleção lateral")
	await _tap(KEY_F5)
	_check(app.menu.page == "rules", "F5 avança para Regras")
	await _tap(KEY_F5)
	_check(app.menu.page == "world", "F5 avança para Mapa-múndi")
	await _tap(KEY_F5)
	_step(Rules.COUNTDOWN + 20)
	_check(app.mode == "playing" and app.state.phase == "playing" and not app.menu.visible and app.state.map == "ice",
			"F5 inicia partida na Fortaleza de Gelo")
	await _tap(KEY_C)
	_step(2)
	_check(app.hud.view == Transform2D.IDENTITY, "Sofá mantém a arena inteira")
	var before: Vector2 = app.state.fighters[0].pos
	var other: Vector2 = app.state.fighters[1].pos
	_key(KEY_D, true)
	_key(KEY_J, true)
	_step(12)
	_key(KEY_D, false)
	_key(KEY_J, false)
	_check(app.state.fighters[0].pos.x > before.x and app.state.fighters[1].pos.x < other.x, "Entradas independentes")
	_key(KEY_Q, true)
	_step(5)
	_check(app.state.fighters[0].charging, "Carregar disparo")
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _draw_frame()
	var paused_tick: int = app.state.tick
	_step(30)
	_check(app.menu.page == "pause" and app.menu.visible and app.state.tick == paused_tick, "Foco perdido pausa o jogo local")
	_key(KEY_Q, false)
	await _pad(JOY_BUTTON_A)
	_check(app.menu.visible, "Controle não retoma o jogo em segundo plano")
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await _tap(KEY_ESCAPE)
	_step(6)
	_check(not app.state.fighters[0].charging and app.state.fighters[0].ammo.size() == 3, "Cancelar ao retomar")
	await _tap(KEY_Q)
	_step(4)
	_check(app.state.fighters[0].ammo.size() == 2 and app.state.fighters[1].ammo.size() == 3, "Gastar uma flecha")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_UP)
	await _tap(KEY_ENTER)
	_check(app.mode == "home" and app.menu.page == "title", "Voltar pela pausa")


func _camera() -> void:
	var config := app.menu.config.duplicate(true)
	config.merge({"humans":1, "bots":1, "seed":21}, true)
	app._start(config)
	_step(Rules.COUNTDOWN + 2)
	var before := app.state.duplicate(true)
	await _tap(KEY_C)
	app._process(1.0 / 60)
	_check(app.hud.view == Transform2D.IDENTITY and not Preferences.read().has("close_view"), "C mantém a arena inteira")
	_check(app.state == before, "Câmera não altera simulação")
	await _pad(JOY_BUTTON_BACK)
	app._process(1.0 / 60)
	_check(app.hud.view == Transform2D.IDENTITY, "Select mantém a arena inteira")
	app._home()


# "Teclado e mouse" shows the crosshair in the arena, even with a controller on P1.
func _cursor() -> void:
	var config := app.menu.config.duplicate(true)
	config.merge({"humans":1, "bots":1, "seed":22}, true)
	app.menu.using_pad = false
	app._start(config)
	_step(Rules.COUNTDOWN + 2)
	_check(app.cursor_shown and app.cursor_aim, "Cursor em cruz na arena com Teclado e mouse")
	# A controller on P1 whose owner drove the menus with it starts without the cursor.
	app.players.setup(1, "mouse", -1, false, "classic", [5])
	app.players.set_mouse_active(false)
	app._update_mouse()
	_check(not app.cursor_shown, "Cursor escondido quando P1 joga no controle")
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(24, -10)
	app._input(motion)
	_check(app.cursor_shown and app.cursor_aim, "Mover o mouse mostra o cursor ao lado do controle")
	var button := InputEventJoypadButton.new()
	button.device = 5
	button.button_index = JOY_BUTTON_A
	button.pressed = true
	app._input(button)
	_check(not app.cursor_shown, "Botão do controle de P1 esconde o cursor")
	button.pressed = false
	app._input(button)
	app.menu.using_pad = false
	app.menu.prefs.layout = "classic"
	app._apply_preferences(false)
	_check(not app.cursor_shown, "Clássico joga sem cursor")
	app.menu.prefs.layout = "mouse"
	app._apply_preferences(false)
	app._home()
	_check(app.cursor_shown and not app.cursor_aim, "Seta comum no menu")


func _results() -> void:
	var config := app.menu.config.duplicate(true)
	config.merge({"map":"roots", "mode":"last", "humans":0, "bots":2, "target":3, "seed":51}, true)
	app._start(config)
	for i in 1250:
		_step(60)
		if app.mode == "result":
			break
	await _draw_frame()
	_check(app.mode == "result" and app.menu.can_replay, "Resultado e reprise de uma partida completa")
	if app.mode != "result" or not app.menu.can_replay:
		return
	_check(not app.hud.visible, "Placar da partida oculto no resultado")
	var saved := app.state.duplicate(true)
	await _tap(KEY_RIGHT)
	await _tap(KEY_ENTER)
	_check(app.mode == "replay" and not app.menu.visible, "Ver o lance")
	_check(app.hud.is_visible_in_tree() and app.hud.replay >= 0.0 and not app.hud.state.is_empty(),
			"Barra e controles visíveis desde o primeiro quadro da reprise")
	_step(18)
	await _tap(KEY_SPACE)
	var progress := app.hud.replay
	_step(15)
	_check(app.hud.paused_replay and app.hud.replay == progress, "Congelar a reprise")
	_check(app.hud.is_visible_in_tree() and progress > 0.0, "Progresso visível durante a pausa")
	await _pad(JOY_BUTTON_A)
	_step(750)
	await _draw_frame()
	_check(app.state == saved and app.mode == "result", "Reprise retorna ao mesmo placar")
	_check(not app.hud.visible and app.hud.replay < 0, "Reprise não cobre o resultado")
	await _tap(KEY_ENTER)
	_check(app.mode == "playing" and app.state.round == 1 and app.state.map == "roots"
		and app.state.mode == "last" and not app.replay.available(), "Revanche com as mesmas regras")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_UP)
	await _tap(KEY_ENTER)


func _campaign() -> void:
	app.menu.config.humans = 1
	app.menu.config.bots = 1
	await _tap(KEY_RIGHT)
	await _tap(KEY_ENTER)
	_check(app.menu.page == "archers" and app.menu.config.mode == "campaign" and app.menu.config.bots == 0,
			"Co-op abre seleção sem bots")
	await _tap(KEY_ENTER)
	await _tap(KEY_F5)
	_check(app.menu.page == "rules", "Co-op avança para Regras")
	app.menu._adjust("mode", 1)
	_check(app.menu.config.hardcore, "Alternar para Hardcore")
	await _tap(KEY_F5)
	_check(app.menu.page == "world" and app.menu.config.map == "rift1", "Mapa-múndi do Co-op mostra as Fendas")
	await _tap(KEY_F5)
	_step(Rules.COUNTDOWN + 2)
	_check(app.state.map == "rift1" and app.state.fighters.size() == 1, "Campanha solo")
	for wave in 3:
		app.state.monsters.clear()
		_step(1)
		_step(Rules.COUNTDOWN if wave < 2 else Rules.ROUND_OVER + Rules.COUNTDOWN)
	_check(app.state.round == 2 and app.menu._unlocked(true) == 2 and app.menu._unlocked(false) == 1,
			"Progresso por dificuldade")
	app.arena._phase_ticks = 1
	_step(160)
	await _draw_frame()
	_check(app.mode == "result" and not app.state.cleared, "Derrota em equipe")
	await _tap(KEY_ENTER)
	_check(app.state.round == 2 and app.state.wave == 1, "Repetir a fase atual")
	app._home()
	await _draw_frame()
	_check(app.menu.config.mode != "campaign" and app.menu.config.bots == 1, "Restaurar os duelos")


func _lan_setup() -> void:
	app.menu.config.humans = 1
	app.menu.config.bots = 3
	var lan_pos := _item_center("lan")
	await _click(lan_pos.x, lan_pos.y)
	_check(app.menu.page == "lan", "Abrir Duelo em rede")
	await _tap(KEY_ENTER)
	_check(app.menu.page == "archers" and app.menu.host_setup and app.menu.config.humans == 2
			and app.menu.config.bots == 0 and app.menu.config.map == "ice",
			"Sala LAN com dois humanos e Fortaleza de Gelo")
	await _tap(KEY_ESCAPE)
	_check(app.menu.page == "lan" and app.menu.config.humans == 1 and app.menu.config.bots == 3, "Restaurar a seleção local")
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	_check(app.role == Main.LOCAL and not app.menu.status.is_empty(), "Endereço inválido fica no menu")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	_check(app.menu.page == "confirm" and app.menu.focus == "back", "Sair pede confirmação")
	await _tap(KEY_ENTER)
	_check(app.mode == "home" and app.menu.page == "title", "Cancelar saída")


# Files saved before version 2 kept "classic" as the old default. Only that
# choice moves to the mouse, once; a choice saved afterwards is kept.
func _migration() -> void:
	var old := ConfigFile.new()
	old.set_value("jogo", "layout", "classic")
	old.set_value("jogo", "music", 2)
	old.set_value("jogo", "pad_layout", "triggers")
	old.set_value("jogo", "muted", true)
	old.save(Preferences.FILE)
	var prefs := Preferences.read()
	_check(prefs.layout == "mouse" and prefs.music == 2 and prefs.pad_layout == "triggers" and prefs.muted,
			"Migração troca só o teclado de P1")
	prefs.layout = "classic"
	Preferences.store(prefs)
	_check(Preferences.read().layout == "classic", "Escolha feita depois da migração fica salva")
