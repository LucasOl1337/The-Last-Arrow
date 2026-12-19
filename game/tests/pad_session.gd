extends SceneTree

## Exercise the normal input, menus, simulation and renderer with mixed pads.
## Only the OS enumeration is simulated. Do not create virtual devices on the host.
const Main := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const Prefs := preload("res://ui/preferences.gd")
const PS := 11
const XBOX := 6
const THIRD := 9
const REPLACEMENT := 12
const DOWN := JOY_BUTTON_DPAD_DOWN
const UP := JOY_BUTTON_DPAD_UP
const LEFT := JOY_BUTTON_DPAD_LEFT
const RIGHT := JOY_BUTTON_DPAD_RIGHT
const YES := JOY_BUTTON_A
const BACK := JOY_BUTTON_B
const START := JOY_BUTTON_START
var checks := 0
var failures := 0
var capture := false
var folder := ""
var app: Main


class TestMenu extends "res://ui/menu.gd":
	var ids := [XBOX, PS]
	func devices() -> Array:
		return ids.duplicate()
	func family(id: int) -> String:
		if prefs.icons != "auto":
			return prefs.icons
		var model := "DualSense Wireless Controller" if id in [PS, REPLACEMENT] else "Xbox Wireless Controller"
		return PadStyle.identify(model) if id in ids else _fallback


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func _frame(title := "") -> void:
	await process_frame
	await process_frame
	if capture and title:
		await RenderingServer.frame_post_draw
		var path := folder.path_join(title + ".png")
		_check(root.get_texture().get_image().save_png(path) == OK, path)


func _button(code: JoyButton, pressed: bool, device := PS) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = code
	e.device = device
	e.pressed = pressed
	app._input(e)


func _axis(code: JoyAxis, value: float, device := PS) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = code
	e.axis_value = value
	e.device = device
	app._input(e)


func _press(code: JoyButton, device := PS) -> void:
	_button(code, true, device)
	_button(code, false, device)


func _taps(buttons: Array, device := PS) -> void:
	for code: JoyButton in buttons:
		_press(code, device)
		await _frame()


func _step(count: int) -> void:
	for i in count:
		app._physics_process(Rules.DT)
		if i % 2 == 1:
			app._process(Rules.DT * 2)
	if count % 2 == 1:
		app._process(Rules.DT)


func _connect_pad(id: int, connected: bool) -> void:
	var menu: TestMenu = app.menu
	if connected:
		if id not in menu.ids:
			menu.ids.append(id)
	else:
		menu.ids.erase(id)
	app.players._sync_devices(menu.devices())
	menu._pad_changed(id, connected)
	app._pad_changed(id, connected)


func _run() -> void:
	var home := OS.get_environment("TLA_TEST_HOME")
	if home.is_empty() or OS.get_user_data_dir().get_base_dir() != home or "--combo" not in OS.get_cmdline_user_args():
		printerr("Use tools/test-session.sh com pasta temporária para as preferências.")
		quit(2)
		return
	capture = "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless"
	folder = OS.get_environment("TLA_PROOF")
	if capture:
		DirAccess.make_dir_recursive_absolute(folder)
	var prefs := Prefs.DEFAULTS.duplicate()
	prefs.layout = "mouse"
	Prefs.store(prefs)
	var temp := ProjectSettings.globalize_path(Main.Duel.PEER_FILE)
	var backup := temp + ".before-session"
	if FileAccess.file_exists(temp):
		if FileAccess.file_exists(backup) or DirAccess.rename_absolute(temp, backup) != OK:
			printerr("Não foi possível isolar o endereço de teste.")
			quit(2)
			return
	var local := ConfigFile.new()
	local.set_value("rede", "par", "999.0.0.1")
	_check(local.save(temp) == OK and Main.Duel.preferred_peer().is_empty(), "ignorar par inválido")
	local.set_value("rede", "par", "100.100.100.12")
	_check(local.save(temp) == OK, "preparar par privado local")
	app = Main.new()
	app.menu.free()
	app.menu = TestMenu.new()
	root.add_child(app)
	_check(app.menu.address == "100.100.100.12" and app.role == Main.LOCAL, "sugerir o endereço sem conectar")
	DirAccess.remove_absolute(temp)
	if FileAccess.file_exists(backup):
		_check(DirAccess.rename_absolute(backup, temp) == OK, "restaurar arquivo de teste")
	app.set_process_input(false)
	app.set_physics_process(false)
	app.set_process(false)
	await _frame("title-ps")
	await _mixed_setup()
	await _menus()
	await _campaign_pads()
	await _keypad()
	await _setup()
	await _play()
	await _disconnect()
	await _finish()
	await _solo()
	await _solo_with_two_pads()
	await _four_pads()
	app.free()
	await create_timer(.4).timeout
	print("Combo com controles: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _mixed_setup() -> void:
	var menu := TestMenu.new()
	menu.ids = [PS]
	root.add_child(menu)
	menu.configure(false, "ps")
	menu.config.humans = 3
	menu.config.bots = 0
	menu.open("archers")
	await _frame()
	menu._set_focus("p0")
	var before: Array = menu.config.characters.duplicate()
	var button := InputEventJoypadButton.new()
	button.device = PS
	button.button_index = RIGHT
	button.pressed = true
	menu.handle_event(button)
	var expected: Array = before.duplicate()
	expected[2] = _step_hero(before[2], 1)
	_check(menu._distribution.pads == [-1, -1, PS] and menu.focus == "p2"
			and menu.config.characters == expected, "controle de P3 não altera P1 no teclado")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_LEFT
	menu._set_focus("p1")
	menu.handle_event(key)
	expected[1] = _step_hero(before[1], -1)
	_check(menu.focus == "p1" and menu.config.characters == expected, "teclado escolhe a coluna em foco após usar o controle")
	menu.free()


func _menus() -> void:
	var menu := app.menu
	_check(menu.combo and menu.using_pad and menu.pad_family == "ps" and menu.primary_pad == PS,
			"iniciar com a família do Hub entre dois controles")
	menu.ids = [XBOX]
	menu.configure(true, "ps")
	_check(menu.pad_family == "xbox", "um controle real tem prioridade sobre o argumento do Combo")
	_connect_pad(PS, true)
	_check(not Prefs.read().fullscreen and Prefs.read().layout == "mouse", "manter preferências do PC ao abrir pelo Combo")
	if capture:
		_check(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN, "tela cheia da TV")
	_check(Input.mouse_mode == Input.MOUSE_MODE_HIDDEN or not capture, "cursor invisível na TV")
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	app._input(key)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(90, 270)
	motion.position = Vector2(743, 716)
	app._input(motion)
	_check(menu.page == "title" and menu.focus == "versus" and menu.using_pad, "eventos do PC não roubam foco")
	_axis(JOY_AXIS_LEFT_X, .25)
	_check(menu.focus == "versus", "analógico na zona morta")
	_axis(JOY_AXIS_LEFT_X, 1)
	_axis(JOY_AXIS_LEFT_X, .89)
	_check(menu.focus == "coop", "uma única navegação por inclinação")
	_axis(JOY_AXIS_LEFT_X, 0)
	menu._process(.5)
	_check(menu.focus == "coop" and menu.primary_pad == PS, "repouso para a repetição e PS assume P1")
	await _taps([DOWN, LEFT, YES])
	_check(menu.page == "guide" and menu.pad_family == "ps", "ajuda do PlayStation")
	await _frame("guide-ps")
	_press(BACK)
	menu.pad_check._physics_process(Rules.DT)
	_check(menu.page == "guide" and menu.pad_check._anim == "melee", "Círculo demonstra o golpe na ajuda")
	_axis(JOY_AXIS_LEFT_Y, 1.0)
	for i in 28:
		menu.pad_check._physics_process(Rules.DT)
	_check(menu.pad_check._anim == "crouch", "O analógico para baixo demonstra agachar")
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	await _taps([START, RIGHT, DOWN, YES])
	_check(menu.page == "settings" and menu.focus == "pad_layout", "opções focam o controle")
	_check(menu.items.all(func(i): return i.id not in ["layout", "fullscreen"]), "opções da TV")
	_axis(JOY_AXIS_LEFT_Y, .91)
	_axis(JOY_AXIS_LEFT_X, .84)
	_axis(JOY_AXIS_LEFT_Y, .76)
	_check(menu.focus == "icons" and menu.prefs.icons == "auto", "a diagonal não muda a opção por engano")
	_axis(JOY_AXIS_LEFT_Y, .15)
	_check(menu.prefs.icons == "ps", "virar o analógico para a direita sem voltar ao centro")
	_axis(JOY_AXIS_LEFT_X, -.98)
	_check(menu.prefs.icons == "auto", "inverter o analógico sem ficar repetindo a direção anterior")
	_axis(JOY_AXIS_LEFT_X, 0)
	_axis(JOY_AXIS_LEFT_Y, 0)
	await _taps([UP])
	await _taps([RIGHT, DOWN, RIGHT, RIGHT])
	_check(Prefs.read().icons == "xbox" and menu.pad_family == "xbox", "forçar ícones Xbox no PS")
	await _taps([RIGHT, DOWN, LEFT])
	_check(Prefs.read().icons == "auto" and not Prefs.read().rumble and menu.pad_family == "ps",
			"automático e vibração persistem")
	await _frame("settings-ps")
	await _diagnostic()
	await _taps([BACK])
	await _taps([DOWN, YES], XBOX)
	_check(menu.page == "guide" and menu.pad_family == "xbox" and menu.prefs.pad_layout == "triggers",
			"ajuda Xbox com gatilhos")
	await _frame("guide-xbox")
	_axis(JOY_AXIS_TRIGGER_RIGHT, .85, XBOX)
	menu.pad_check._physics_process(Rules.DT)
	_check(menu.pad_check._anim == "aim", "RT prepara o disparo no esquema de gatilhos")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0, XBOX)
	menu.pad_check._physics_process(Rules.DT)
	_check(menu.pad_check._anim == "shoot", "Soltar RT demonstra o disparo")
	await _taps([START], XBOX)


func _diagnostic() -> void:
	var menu := app.menu
	var panel := menu.pad_check
	await _taps([JOY_BUTTON_Y])
	_check(menu.page == "test_pad" and panel.visible and panel.active == PS, "atalho de teste em Opções")
	for i in 8:
		var dir := Vector2.from_angle(i * PI / 4.0)
		_axis(JOY_AXIS_RIGHT_X, dir.x)
		_axis(JOY_AXIS_RIGHT_Y, dir.y)
		panel._physics_process(Rules.DT)
	_check(panel.probes[PS].sectors.size() == 8, "oito setores do analógico direito")
	for code in [UP, DOWN, LEFT, RIGHT, YES, BACK, JOY_BUTTON_Y, JOY_BUTTON_X,
			JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		_press(code)
	_check(menu.page == "test_pad" and panel.probes[PS].dpad.size() == 4, "testar inclusive círculo e o direcional")
	_axis(JOY_AXIS_TRIGGER_LEFT, .73)
	_axis(JOY_AXIS_TRIGGER_LEFT, .0)
	_axis(JOY_AXIS_LEFT_X, -.80)
	_axis(JOY_AXIS_TRIGGER_RIGHT, .82)
	panel._physics_process(Rules.DT)
	for n in 70:
		panel._physics_process(Rules.DT)
	var ps = panel.probes[PS]
	_check(ps.tested.size() == 8 and ps.pad.movement() == Vector2.LEFT and ps.pad.aim() == Vector2(1, -1)
			and panel._anim == "aim", "prévia segue o esquema de gatilhos")
	await _frame("test-ps")
	_axis(JOY_AXIS_LEFT_X, .10, XBOX)
	_check(panel.active == PS, "ruído do outro controle não seleciona a aba")
	_axis(JOY_AXIS_RIGHT_X, 0)
	_axis(JOY_AXIS_RIGHT_Y, 0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	panel._physics_process(Rules.DT)
	_check(panel._anim == "shoot" and panel._aim.is_equal_approx(Vector2(1, -1).normalized()),
			"prévia mantém a diagonal no disparo")
	_axis(JOY_AXIS_LEFT_X, 0)
	_button(RIGHT, true, XBOX)
	_axis(JOY_AXIS_RIGHT_X, -.88, XBOX)
	_axis(JOY_AXIS_TRIGGER_RIGHT, .95, XBOX)
	panel._physics_process(Rules.DT)
	_check(panel.family == "xbox" and panel.probes[XBOX].tested.size() == 1 and ps.tested.size() == 8,
			"cada controle conserva o próprio progresso")
	await _frame("test-xbox")
	_press(JOY_BUTTON_BACK, XBOX)
	_check(panel._vibrating == -1 and "desligada" in panel._feedback, "teste de vibração respeita Opções")
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(panel.probes[XBOX].pad.held.is_empty(), "perda de foco limpa entradas")
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_connect_pad(XBOX, false)
	_check(panel.active == PS and panel.family == "ps" and ps.tested.size() == 8, "desconectar o controle ativo")
	_connect_pad(PS, false)
	_check(panel.active == -1 and panel.probes.is_empty(), "estado sem controles")
	await _frame("test-empty")
	_connect_pad(XBOX, true)
	_connect_pad(PS, true)
	_check(panel.active == XBOX and panel.probes[PS].tested.is_empty(), "reconectar sem comandos presos")
	await _taps([START])
	_check(menu.page == "settings" and menu.focus == "rumble" and not panel.visible and not panel.is_physics_processing(),
			"Options retorna à linha de origem e encerra a prévia")


func _campaign_pads() -> void:
	var menu := app.menu
	var original: Dictionary = menu.config.duplicate(true)
	await _taps([RIGHT, YES])
	_check(menu.page == "archers" and menu.config.mode == "campaign" and menu.config.humans == 2 and menu.config.bots == 0,
			"co-op com dois humanos conectados")
	var before: Array = menu.config.characters.duplicate()
	await _taps([RIGHT], XBOX)
	_check(menu.focus == "p1" and menu.config.characters[1] == _step_hero(before[1], 1)
			and menu.config.characters[0] == before[0], "P2 escolhe na própria coluna no co-op")
	await _taps([LEFT], PS)
	_check(menu.focus == "p0" and menu.config.characters[0] == _step_hero(before[0], -1)
			and menu.config.characters[1] == _step_hero(before[1], 1),
			"P1 e P2 alternam de forma independente no co-op")
	await _taps([YES, JOY_BUTTON_Y], PS)
	_check(menu.page == "guide" and menu.pad_check.hero == menu.config.characters[0], "Triângulo demonstra o arqueiro confirmado")
	await _taps([START], PS)
	_check(menu.page == "archers" and menu.confirmed[0] and menu.config.bots == 0, "A ajuda preserva a vaga pronta")
	await _taps([BACK, BACK], PS)
	_check(menu.page == "title" and menu.config == original, "voltar do co-op preserva os personagens do versus")


func _step_hero(hero: String, dir: int) -> String:
	return Rules.ROSTER[posmod(Rules.ROSTER.find(hero) + dir, Rules.ROSTER.size())]


func _keypad() -> void:
	var menu := app.menu
	await _taps([DOWN, LEFT, YES, DOWN, YES])
	_check(menu._keypad, "teclado numérico pelo controle")
	await _taps([YES])
	_check(menu.address == "1", "primeiro dígito substitui o IP sugerido")
	await _taps([JOY_BUTTON_X])
	await _taps([START, YES, JOY_BUTTON_X])
	_check(menu._keypad and not menu.address, "rejeitar endereço vazio, apagar")
	# Type 127.0.0.1 without connecting to any external server.
	await _taps([YES, RIGHT, YES, DOWN, DOWN, LEFT, YES, DOWN, YES, RIGHT, YES, LEFT, YES, RIGHT, YES, LEFT, YES, DOWN, YES])
	_check(menu.address == "127.0.0.1", "endereço de loopback no controle")
	await _frame("lan-ps")
	await _taps([START])
	_check(not menu._keypad and menu.focus == "join" and app.role == Main.LOCAL, "pronto não conecta sozinho")
	await _taps([UP, YES, RIGHT, YES])
	_check(menu.address == "2" and app.role == Main.LOCAL, "substituir o IP sem iniciar a conexão")
	await _taps([JOY_BUTTON_X, BACK])
	_check(menu.address == "127.0.0.1" and not menu._keypad, "cancelar alteração")
	await _taps([UP, YES])
	_check(menu.page == "archers" and menu.host_setup and menu.config.map == "ice", "sala LAN abre seleção com gelo")
	await _taps([RIGHT])
	_check(menu.config.characters[0] == "storm", "selecionar Storm em rede")
	await _taps([LEFT])
	menu._set_focus("p1")
	await _taps([LEFT])
	_check(menu.config.characters[1] == "mizu", "anfitrião ainda escolhe o personagem do convidado")
	await _taps([RIGHT, BACK, BACK])


func _setup() -> void:
	var menu := app.menu
	# Enter Versus with PS (P1) and XBOX (P2).
	await _taps([YES], PS)
	_check(menu.page == "archers" and menu.config.humans == 2 and menu.config.bots == 0
			and menu.config.map == "ice", "Versus abre seleção lateral com 2 humanos e Fortaleza de Gelo")
	# P1 picks Storm independently; P2 is already Storm.
	await _taps([RIGHT], PS)
	_check(menu.config.characters[0] == "storm" and menu.config.characters[1] == "storm",
			"P1 troca para Storm sem afetar P2")
	await _frame("setup-ps")
	# Simulate missing controller (3 seats, 2 pads) and verify hotplug clears error automatically (#10/#11).
	menu.config.humans = 3
	menu._refresh_pads()
	await _frame()
	await _taps([START], PS)
	_check(menu.visible and menu._distribution.missing == 1 and not menu.status.is_empty(),
			"impedir avanço com assento sem controle")
	await _frame("setup-missing")
	_connect_pad(THIRD, true)
	await _frame()
	_check(menu._distribution.missing == 0 and menu.status.is_empty(),
			"conectar controle em runtime limpa aviso automaticamente")
	_connect_pad(THIRD, false)
	menu.config.humans = 2
	menu._refresh_pads()
	await _frame()
	# Hotplug defensivo em runtime (#11): com 2 humanos e 1 controle, conectar P2 sem sinal manual sincroniza em _process.
	_connect_pad(XBOX, false)
	_check(menu.config.humans == 2 and menu._distribution.pads == [PS, -1] and menu._distribution.missing == 1
			and menu._distribution.devices[1] == "Sem controle", "2P com 1 controle mostra P2 ausente")
	var test_menu: TestMenu = menu
	test_menu.ids.append(XBOX)
	app._process(Rules.DT)
	_check(menu._distribution.pads == [PS, XBOX] and menu._distribution.missing == 0
			and menu._distribution.devices[0].begins_with("PlayStation")
			and menu._distribution.devices[1].begins_with("Xbox"),
			"hotplug do 2o controle na seleção atualiza P2 imediatamente e preserva P1")
	# Independent confirmation (#19): P1 confirms, P2 still pending; then P2 confirms and advances.
	await _taps([YES], PS)
	_check(menu.confirmed[0] and not menu.confirmed[1] and menu.page == "archers", "P1 pronto aguardando P2")
	await _taps([YES], XBOX)
	_check(menu.confirmed[0] and menu.confirmed[1], "P2 confirma de forma independente")
	await _taps([START], PS)
	_check(menu.page == "rules", "Avança para tela dedicada de Regras")
	await _taps([START], PS)
	_check(menu.page == "world" and menu.config.map == "ice", "Avança para Mapa-múndi na Fortaleza de Gelo")
	await _taps([RIGHT], PS)
	_check(menu.page == "world" and menu.config.map == "eclipse", "Direita no controle seleciona Cidade do Eclipse")
	await _taps([LEFT], PS)
	_check(menu.page == "world" and menu.config.map == "ice", "Esquerda no controle retorna para Fortaleza de Gelo")
	await _taps([START], PS)
	_check(app.mode == "playing" and not menu.visible and not app.players.uses_mouse(), "iniciar somente com controles")
	_check(app.players.current_distribution().pads == [PS, XBOX] and app.hud.families == ["ps", "xbox"], "P1 e P2 mistos")
	_check(app.state.fighters.size() == 2 and app.state.fighters[0].hero == "storm"
			and app.state.fighters[1].hero == "storm" and app.state.map == "ice", "duelo escolhido na Fortaleza de Gelo")
	_step(40)
	await _frame("countdown")
	if capture:
		_check(app.level._bg.texture != null and app.level._layer != null,
				"o cenário em pixels já foi preparado na contagem")
	_step(Rules.COUNTDOWN - 40 + 2)


func _play() -> void:
	var f: Dictionary = app.state.fighters[0]
	var g: Dictionary = app.state.fighters[1]
	_connect_pad(THIRD, true)
	_press(START, THIRD)
	_check(not app.menu.visible, "um terceiro controle não pausa o duelo")
	_connect_pad(THIRD, false)
	_check(not app.menu.visible, "desconectar controle fora da partida não pausa")
	_button(RIGHT, true)
	_button(UP, true)
	_button(JOY_BUTTON_X, true)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1, XBOX)
	_axis(JOY_AXIS_RIGHT_X, -1, XBOX)
	_step(28)
	_check(f.charging and g.charging and f.aim.is_equal_approx(Vector2(1, -1).normalized()) and g.aim == Vector2.LEFT,
			"quadrado e RT miram em direções independentes")
	await _frame("aim")
	_button(JOY_BUTTON_X, false)
	_button(UP, false)
	_button(RIGHT, false)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0, XBOX)
	_axis(JOY_AXIS_RIGHT_X, 0, XBOX)
	_step(1)
	_check(f.ammo.size() == 2 and g.ammo.size() == 2 and f.aim.y < -.6, "disparo sem drift ao soltar")
	_press(YES)
	_axis(JOY_AXIS_TRIGGER_LEFT, 1, XBOX)
	_step(2)
	_check(f.vel.y < 0 and g.vel.y < 0, "cruz e LT pulam")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0, XBOX)
	_button(UP, true)
	_press(JOY_BUTTON_LEFT_SHOULDER)
	_button(UP, false)
	_press(JOY_BUTTON_LEFT_SHOULDER, XBOX)
	_step(2)
	_check(f.action == "dash" and f.vel.y < 0 and g.action == "dash", "L1 para cima e LB lateral")
	_step(Rules.DASH + 5)
	_press(BACK)
	_press(BACK, XBOX)
	_step(1)
	_check(f.action == "melee" and g.action == "melee", "círculo e B no combate corpo a corpo")
	_step(100)
	f.pos = Vector2(325, 768)
	g.pos = Vector2(890, 768)
	f.vel = Vector2.ZERO
	g.vel = Vector2.ZERO
	_axis(JOY_AXIS_RIGHT_X, 1)
	_press(JOY_BUTTON_Y)
	_axis(JOY_AXIS_RIGHT_X, 0)
	_press(JOY_BUTTON_RIGHT_SHOULDER, XBOX)
	_step(22)
	_check(f.action == "ult" and f.aim == Vector2.RIGHT and g.action == "ult", "triângulo e RB usam poderes")
	await _frame("charge")
	_step(14)
	await _frame("release")
	_check(f.ult_cd > 0 and g.ult_cd > 0 and f.alive and g.alive, "poder fora de alcance e recarga")
	_step(75)
	await _taps([START, DOWN, YES], XBOX)
	_check(app.menu.page == "guide" and app.menu.pad_family == "xbox", "abrir ajuda durante pausa pelo P2")
	_check(app.menu.pad_check.hero == g.hero, "P2 demonstra o personagem da própria vaga")
	await _taps([START, BACK], XBOX)
	_check(not app.menu.visible, "retomar pelo controle")


func _disconnect() -> void:
	var f: Dictionary = app.state.fighters[0]
	_button(JOY_BUTTON_X, true)
	_step(6)
	var ammo: int = f.ammo.size()
	_connect_pad(PS, false)
	await _frame("reconnect")
	var tick: int = app.state.tick
	_step(30)
	_check(app.menu.visible and app.menu.page == "pause" and app.state.tick == tick, "desconexão congela partida local")
	await _taps([YES], XBOX)
	_check(app.menu.visible and app.players.current_distribution().pads == [-1, XBOX], "aguarda P1 sem transferir P2")
	_connect_pad(REPLACEMENT, true)
	await _taps([YES], REPLACEMENT)
	_step(4)
	_check(app.players.current_distribution().pads == [REPLACEMENT, XBOX] and app.menu.primary_pad == REPLACEMENT,
			"reconexão por outro índice mantém assentos")
	_check(not f.charging and f.ammo.size() == ammo, "reconectar não dispara")
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _taps([YES], REPLACEMENT)
	_check(app.menu.visible, "aguardar recuperação de foco")
	app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await _taps([START], REPLACEMENT)
	_check(not app.menu.visible, "retomar com Options")


func _finish() -> void:
	# Complete a real final exchange, including the hit stop and end hold.
	var f: Dictionary = app.state.fighters[0]
	var g: Dictionary = app.state.fighters[1]
	f.score = app.state.target - 1
	# Pick an unobstructed horizontal lane valid on any of the seven Ice Fortress layouts.
	var spot := Vector2(450, 768)
	var grid = app.arena._map
	for y_try in [320.0, 468.0, 620.0, 220.0, 768.0]:
		var found := false
		for x_try in range(250, 1200, 50):
			var p1 := Vector2(x_try, y_try)
			var p2 := Vector2(x_try + 115.0, y_try)
			if not grid.blocked(p1, Rules.HALF) and not grid.blocked(p2, Rules.HALF) \
					and grid.clear_line(p1, p2) \
					and grid.clear_line(p1 - Vector2(0, 16), p2 - Vector2(0, 16)):
				spot = p1
				found = true
				break
		if found:
			break
	f.pos = spot
	g.pos = spot + Vector2(115.0, 0.0)
	f.vel = Vector2.ZERO
	g.vel = Vector2.ZERO
	f.grounded = false
	g.grounded = false
	_button(RIGHT, true, REPLACEMENT)
	_press(JOY_BUTTON_X, REPLACEMENT)
	_button(RIGHT, false, REPLACEMENT)
	_step(195)
	await _frame("result")
	_check(app.mode == "result" and app.state.winner == 0 and app.menu.can_replay, "placar de vitória e replay")
	if app.mode != "result":
		return
	await _taps([RIGHT, YES], REPLACEMENT)
	_step(15)
	await _taps([YES], REPLACEMENT)
	var progress := app.hud.replay
	_step(6)
	_check(app.mode == "replay" and app.hud.paused_replay and progress == app.hud.replay, "pausa no replay")
	await _frame("replay")
	await _taps([BACK, YES], REPLACEMENT)
	_check(app.mode == "playing" and app.state.round == 1 and app.players.pad_slot(REPLACEMENT) == 0, "revanche preserva P1")
	await _taps([START, UP, YES], REPLACEMENT)
	_check(app.mode == "home" and app.menu.page == "title", "voltar ao menu")


func _solo() -> void:
	# Disconnect XBOX so only REPLACEMENT is connected -> solo training with 1 pad and 0 bots (#9).
	_connect_pad(XBOX, false)
	await _taps([RIGHT, DOWN, YES, LEFT, BACK], REPLACEMENT)
	# Switch pad_layout back to classic, then enter Versus solo training.
	await _taps([YES, YES, START, START, START], REPLACEMENT)
	_check(app.mode == "playing" and app.active_config.humans == 1 and app.active_config.bots == 0
			and app.state.training and app.state.fighters.size() == 1 and app.players.pad_slot(REPLACEMENT) == 0,
			"treino solo pelo controle com 0 bots")
	_step(Rules.COUNTDOWN + 40)
	_check(app.state.phase == "playing", "treino solo permanece jogável sem encerrar")
	_press(JOY_BUTTON_BACK, REPLACEMENT)
	_step(4)
	_check(app.hud.view == Transform2D.IDENTITY, "Select mantém a arena inteira")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1, REPLACEMENT)
	_step(4)
	_check(app.state.fighters[0].action == "dash", "R2 no esquema clássico")
	await _frame("solo")
	await _taps([START, UP, YES, BACK], REPLACEMENT)
	_check(app.menu.page == "confirm" and app.menu.focus == "back", "sair pelo controle com confirmação")
	_connect_pad(XBOX, true)


func _solo_with_two_pads() -> void:
	# Exit confirm dialog back to title; now REPLACEMENT (P1) and XBOX (P2) are both connected.
	var menu := app.menu
	await _taps([BACK], REPLACEMENT)
	_check(menu.page == "title" and menu.devices().size() == 2, "Volta ao título com 2 controles conectados")
	# Case 1: Enter Versus with 2 pads; ONLY P1 confirms and presses Start -> solo training immediately!
	await _taps([YES], REPLACEMENT)
	_check(menu.page == "archers" and menu.config.humans == 2 and menu.config.bots == 0,
			"Seleção abre com 2 controles conectados")
	await _taps([YES], REPLACEMENT)
	_check(menu.confirmed[0] and not menu.confirmed[1] and menu.page == "archers" and menu._is_solo_training(),
			"P1 pronto com P2 opcional já habilita Treino livre")
	await _frame("setup-two-pads-p1-only")
	await _taps([START], REPLACEMENT)
	_check(menu.page == "rules" and menu.config.humans == 1 and menu.config.bots == 0 and menu._is_solo_training(),
			"Start com só P1 confirmado avança para Regras de Treino livre sem travar por P2")
	# Backing out from rules to archers restores BOTH connected columns so P2 can still join.
	await _taps([BACK], REPLACEMENT)
	_check(menu.page == "archers" and menu.config.humans == 2 and menu.confirmed[0] and not menu.confirmed[1],
			"Voltar de Regras restaura as duas colunas conectadas")
	# Second press of A/X on already-confirmed P1 also advances solo training.
	await _taps([YES], REPLACEMENT)
	_check(menu.page == "rules" and menu.config.humans == 1, "2º aperto de A/X em P1 pronto também avança solo")
	await _taps([START, START], REPLACEMENT)
	_check(app.mode == "playing" and app.state.training and app.state.fighters.size() == 1
			and app.players.pad_slot(REPLACEMENT) == 0 and app.players.pad_slot(XBOX) == -1,
			"Treino solo inicia só com P1 mesmo com 2º controle conectado")
	# Unconfirmed XBOX does not pause or interfere during solo training.
	_press(START, XBOX)
	_check(not menu.visible, "Controle não confirmado não pausa treino solo")
	_connect_pad(XBOX, false)
	_check(not menu.visible, "Desconectar controle não confirmado não pausa treino solo")
	_connect_pad(XBOX, true)
	await _taps([START, UP, YES], REPLACEMENT)
	_check(app.mode == "home" and menu.page == "title", "Retorna ao título após treino solo com 2 controles")
	# Case 2: Only P2 (XBOX) picks Storm & confirms (P1 unconfirmed) -> solo training bound to XBOX!
	await _taps([YES], REPLACEMENT)
	var before_p2: String = menu.config.characters[1]
	await _taps([RIGHT, YES, START, START, START], XBOX)
	_check(app.mode == "playing" and app.state.training and app.state.fighters.size() == 1
			and app.state.fighters[0].hero == _step_hero(before_p2, 1)
			and app.players.pad_slot(XBOX) == 0 and app.players.pad_slot(REPLACEMENT) == -1,
			"Confirmar apenas P2 inicia treino solo vinculado exatamente ao controle e herói de P2")
	await _taps([START, UP, YES], XBOX)
	# Case 3: 3 controllers connected (REPLACEMENT, XBOX, THIRD); P1 and P3 confirm skipping P2!
	_connect_pad(THIRD, true)
	await _taps([YES], REPLACEMENT)
	_check(menu.page == "archers" and menu.config.humans == 3, "Três controles conectados na seleção")
	await _taps([YES], REPLACEMENT)
	await _taps([YES], THIRD)
	await _taps([START, START, START], REPLACEMENT)
	_check(app.mode == "playing" and not app.state.training and app.state.fighters.size() == 2
			and app.players.current_distribution().pads == [REPLACEMENT, THIRD]
			and app.players.pad_slot(XBOX) == -1,
			"P1 e P3 confirmados pulam P2 e vinculam os controles exatos")
	await _taps([START, UP, YES, BACK], REPLACEMENT)
	_connect_pad(THIRD, false)
	_check(menu.page == "confirm", "Restaura estado de confirmação antes de _four_pads")


func _four_pads() -> void:
	var menu := app.menu
	_connect_pad(PS, true)
	_connect_pad(THIRD, true)
	# Exit confirm, toggle pad_layout back to triggers in Options, then enter Versus with 4 pads.
	await _taps([BACK, RIGHT, DOWN, YES, RIGHT, BACK, YES], REPLACEMENT)
	var ids := [REPLACEMENT, XBOX, PS, THIRD]
	_check(menu.page == "archers" and menu._distribution.pads == ids and menu.config.bots == 0,
			"seleção lateral de quatro jogadores")
	var original: Array = menu.config.characters.duplicate()
	var p2_only: Array = original.duplicate()
	p2_only[1] = _step_hero(original[1], 1)
	var p1_only: Array = original.duplicate()
	p1_only[0] = _step_hero(original[0], 1)
	_press(RIGHT, XBOX)
	_check(menu.focus == "p1" and menu.config.characters == p2_only, "P2 troca somente a própria coluna")
	_press(LEFT, XBOX)
	_axis(JOY_AXIS_LEFT_X, 1, REPLACEMENT)
	_check(menu.focus == "p0" and menu.config.characters == p1_only, "analógico de P1 não altera P2")
	_axis(JOY_AXIS_LEFT_X, 0, REPLACEMENT)
	_axis(JOY_AXIS_LEFT_X, -1, REPLACEMENT)
	_axis(JOY_AXIS_LEFT_X, 0, REPLACEMENT)
	_check(menu.config.characters == original, "restaurar escolhas de quatro jogadores")
	# All four players confirm independently.
	for id: int in ids:
		_press(YES, id)
	await _frame("setup-four")
	_check(menu.confirmed == [true, true, true, true], "quatro arqueiros confirmados independentemente")
	await _taps([START, START, START], REPLACEMENT)
	_check(app.state.fighters.size() == 4 and app.hud.families == ["ps", "xbox", "ps", "xbox"] and app.hud.triggers,
			"quatro controles mistos identificados")
	_check(app.hud.power_family(0) == "ps" and app.hud.power_family(1) == "xbox"
			and app.hud.power_family(2) == "ps" and app.hud.power_family(3) == "xbox",
			"família do poder por assento")
	if app.state.fighters.size() != 4:
		return
	_step(54)
	await _frame("countdown-four")
	_step(Rules.COUNTDOWN - 54 + 2)
	var directions := [Vector2.UP, Vector2(-1, -1), Vector2(1, -1), Vector2.DOWN]
	for i in 4:
		_axis(JOY_AXIS_RIGHT_X, directions[i].x, ids[i])
		_axis(JOY_AXIS_RIGHT_Y, directions[i].y, ids[i])
		_axis(JOY_AXIS_TRIGGER_RIGHT, .92, ids[i])
	_step(24)
	for i in 4:
		var f: Dictionary = app.state.fighters[i]
		_check(f.charging and f.aim.is_equal_approx(directions[i].normalized()), "mira independente de P%d" % (i + 1))
	await _frame("aim-four")
	for id: int in ids:
		_axis(JOY_AXIS_RIGHT_X, .0, id)
		_axis(JOY_AXIS_TRIGGER_RIGHT, .0, id)
		_axis(JOY_AXIS_RIGHT_Y, .0, id)
	_step(1)
	for i in 4:
		var f: Dictionary = app.state.fighters[i]
		_check(f.ammo.size() == 2 and f.aim.is_equal_approx(directions[i].normalized()), "soltura de P%d" % (i + 1))
	for id: int in ids:
		_press(JOY_BUTTON_LEFT_SHOULDER, id)
	_step(1)
	_check(app.state.fighters.all(func(f): return f.action == "dash"), "quatro esquivas simultâneas")
	_step(Rules.DASH + 4)
	for id: int in ids:
		_press(JOY_BUTTON_RIGHT_SHOULDER, id)
	_step(3)
	_check(app.state.fighters.all(func(f): return f.action == "ult"), "quatro poderes em R1 e RB")
	await _frame("skills-four")
	var tick: int = app.state.tick
	await _taps([START, DOWN, DOWN, YES, JOY_BUTTON_Y])
	var panel := menu.pad_check
	_check(menu.page == "test_pad" and panel.ordered_ids() == ids and panel.active == PS, "prévia de P3 em ordem de jogador")
	_press(JOY_BUTTON_X, XBOX)
	_press(BACK, REPLACEMENT)
	_axis(JOY_AXIS_TRIGGER_RIGHT, .8, THIRD)
	await _frame("test-four")
	_connect_pad(PS, false)
	_check(panel._seats == [REPLACEMENT, XBOX, -1, THIRD], "os outros três mantêm os assentos")
	_connect_pad(8, true)
	_check(panel.ordered_ids() == [REPLACEMENT, XBOX, 8, THIRD], "o novo controle ocupa somente a vaga de P3")
	_step(10)
	_check(app.state.tick == tick, "testar o controle mantém a partida local congelada")
	await _taps([START, BACK, START], 8)
	_step(3)
	_check(not menu.visible and app.state.tick > tick and app.players.pad_slot(8) == 2
			and app.players._seats.all(func(s): return s.pad.held.is_empty()), "retomar sem comandos residuais")
