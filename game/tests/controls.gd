extends SceneTree

const Players := preload("res://controls/players.gd")
const Style := preload("res://controls/pad_style.gd")
const Arena := preload("res://sim/arena.gd")
const Rules := preload("res://sim/rules.gd")
const ORIGIN := Vector2(300, 400)
const TARGET := Vector2(330, 360)
const FIGHTERS := [{"id": 0, "pos": ORIGIN}]

var input := Players.new()
var checks := 0
var failures := 0


func _initialize() -> void:
	_distribution()
	_keyboard()
	_mouse()
	_mouse_beside_pad()
	_platform()
	_pads()
	_disconnect()
	_sofa()
	_directions()
	_release_order()
	_families()
	print("Controles locais: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _key(code: Key, pressed: bool = true, location: KeyLocation = KEY_LOCATION_UNSPECIFIED,
		echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.location = location
	event.pressed = pressed
	event.echo = echo
	input.handle_event(event)


func _click(code: MouseButton, pressed: bool = true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = code
	event.pressed = pressed
	input.handle_event(event)


func _button(id: int, code: JoyButton, pressed: bool = true) -> void:
	var event := InputEventJoypadButton.new()
	event.device = id
	event.button_index = code
	event.pressed = pressed
	input.handle_event(event)


func _axis(id: int, code: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = id
	event.axis = code
	event.axis_value = value
	input.handle_event(event)


func _frames() -> Array:
	return input.sample(FIGHTERS, TARGET)


func _distribution() -> void:
	# Real gamepad IDs are not necessarily consecutive.
	for fixture in [
		[0, [2], [], 0], [1, [3], [3], 0],
		[2, [], [-1, -1], 0], [2, [4], [-1, 4], 0], [2, [2, 7], [2, 7], 0],
		[3, [], [-1, -1, -1], 1], [3, [7], [-1, -1, 7], 0],
		[4, [], [-1, -1, -1, -1], 2], [4, [3], [-1, -1, 3, -1], 1],
		[4, [2, 5], [-1, -1, 2, 5], 0], [4, [2, 5, 6], [-1, 2, 5, 6], 0],
		[4, [0, 2, 4, 6, 7], [0, 2, 4, 6], 0],
	]:
		var plan := Players.distribution(fixture[0], fixture[1])
		_check(plan.pads == fixture[2] and plan.missing == fixture[3], "Distribuição %s" % [fixture])
		_check(fixture[0] == 0 or not plan.text.is_empty(), "Instruções para o menu")
	input.setup(0, "mouse")
	_click(MOUSE_BUTTON_LEFT)
	_key(KEY_SPACE)
	_check(input.sample([], TARGET).is_empty(), "Assistir aos bots não recebe comandos")
	# Explicit confirmed pads bind only the chosen physical controllers (skipping unconfirmed ones).
	input.setup(1, "mouse", 6, true, "classic", [6, 11], [11])
	_check(input.current_distribution().pads == [11] and input.pad_slot(11) == 0 and input.pad_slot(6) == -1,
			"Vínculo explícito liga apenas o 2º controle confirmado")
	input.setup(2, "mouse", 6, true, "classic", [6, 11, 9], [6, 9])
	_check(input.current_distribution().pads == [6, 9] and input.pad_slot(6) == 0
			and input.pad_slot(9) == 1 and input.pad_slot(11) == -1,
			"Vínculo explícito liga P1 e P3 pulando controle intermediário não confirmado")


func _keyboard() -> void:
	input.setup(2, "classic")
	_key(KEY_A)
	_key(KEY_W)
	_key(KEY_L)
	_key(KEY_K)
	_key(KEY_SPACE)
	_key(KEY_ENTER)
	_key(KEY_Q)
	_key(KEY_Q, false)
	_key(KEY_SHIFT, true, KEY_LOCATION_LEFT)
	_key(KEY_CTRL, true, KEY_LOCATION_RIGHT)
	_key(KEY_ALT, true, KEY_LOCATION_RIGHT)
	_key(KEY_P)
	_click(MOUSE_BUTTON_RIGHT)
	var frames := _frames()
	_check(frames[0].move == Vector2(-1, -1) and frames[1].move == Vector2(1, 1), "Duas direções independentes")
	_check(frames[1].crouch and not frames[0].crouch, "Agachar por jogador")
	_check(frames[0].aim == Vector2.ZERO and not frames[0].melee, "Clássico ignora mouse")
	_check(frames[0].jump and frames[1].jump and frames[0].jump_held, "Saltos independentes")
	_check(frames[0].shoot and not frames[0].shoot_held, "Toque rápido entre ticks")
	_check(frames[1].shoot and frames[1].shoot_held, "Ctrl direito de P2")
	_check(frames[0].dash and not frames[1].dash, "Shift esquerdo de P1")
	_check(not frames[0].ult and frames[1].ult and frames[1].melee, "Poder e Alt direito de P2")
	_key(KEY_SPACE, true, KEY_LOCATION_UNSPECIFIED, true)
	_key(KEY_CTRL, true, KEY_LOCATION_RIGHT)
	frames = _frames()
	_check(not frames[0].jump and frames[0].jump_held and not frames[1].jump, "Repetições não criam outro salto")
	_check(not frames[0].shoot and not frames[1].shoot and frames[1].shoot_held, "Uma borda por tiro")
	_key(KEY_SHIFT, true, KEY_LOCATION_RIGHT)
	_key(KEY_E)
	_key(KEY_R)
	frames = _frames()
	_check(not frames[0].dash and frames[1].dash and frames[0].melee and frames[0].ult, "Ações sem vazamento")
	_key(KEY_ALT, true, KEY_LOCATION_LEFT)
	_key(KEY_M)
	frames = _frames()
	_check(frames[0].dash and frames[1].dash, "Atalhos alternativos de esquiva")
	input.reset()
	frames = _frames()
	_check(frames[1].cancel and not frames[1].shoot_held and frames[0].move == Vector2.ZERO, "Pausa limpa saque e movimento")
	_check(not _frames()[1].cancel, "Cancelar dura um tick")
	input.reset()
	_key(KEY_Q)
	_check(not _frames()[0].cancel, "Um novo tiro tem prioridade após retornar")


func _mouse() -> void:
	# Ignore physical pads connected to the test machine: P1 needs the mouse.
	input.setup(2, "mouse", -1, false, "classic", [])
	_key(KEY_A)
	_click(MOUSE_BUTTON_RIGHT)
	_click(MOUSE_BUTTON_RIGHT, false)
	_click(MOUSE_BUTTON_LEFT)
	var frames := _frames()
	_check(frames[0].aim.is_equal_approx(Vector2(1, -1).normalized()) and frames[0].move == Vector2.LEFT
			and frames[0].directional, "Mouse escolhe a diagonal mais próxima, contra o movimento")
	for case: Array in [[Vector2(100, -30), Vector2.RIGHT], [Vector2(-40, -100), Vector2.UP],
			[Vector2(-80, 60), Vector2(-1, 1).normalized()], [Vector2(10, 90), Vector2.DOWN]]:
		var lane: Vector2 = input.sample(FIGHTERS, ORIGIN + case[0])[0].aim
		_check(lane.is_equal_approx(case[1]), "Mouse em %s trava em %s" % [case[0], case[1]])
	_check(frames[0].melee and frames[0].shoot and frames[0].shoot_held, "Botões independentes")
	_check(frames[1].aim == Vector2.ZERO and not frames[1].melee and not frames[1].shoot, "Mouse não interfere com P2")
	_key(KEY_Q)
	_click(MOUSE_BUTTON_LEFT, false)
	_check(_frames()[0].shoot_held, "Soltar um vínculo mantém o outro")
	_key(KEY_Q, false)
	_check(not _frames()[0].shoot_held, "Soltar o último vínculo")
	_check(input.sample([], TARGET)[0].aim == Vector2.ZERO, "Sem personagem")
	_check(input.sample(FIGHTERS, ORIGIN)[0].aim == Vector2.ZERO, "Sem tremor no centro")


func _move_mouse(relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = relative
	input.handle_event(event)


# A controller connected on the PC takes P1, but "Teclado e mouse" keeps the
# cursor aim: the mouse leads while it was the last thing moved.
func _mouse_beside_pad() -> void:
	input.setup(1, "mouse", -1, false, "classic", [5])
	_check(input.uses_mouse(), "Mouse mira com controle ligado em P1")
	input.set_mouse_active(false)
	_check(not input.uses_mouse(), "Menu usado no controle começa sem cursor")
	_click(MOUSE_BUTTON_LEFT)
	_click(MOUSE_BUTTON_LEFT, false)
	_check(not _frames()[0].shoot, "Clique sem mover o mouse não toma o controle")
	_move_mouse(Vector2(2, 1))
	_check(not input.uses_mouse(), "Esbarrão no mouse não troca a mira")
	_move_mouse(Vector2(14, -6))
	_check(input.uses_mouse(), "Mover o mouse devolve o cursor")
	for diagonal: Vector2 in [Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var frame: Dictionary = input.sample(FIGHTERS, ORIGIN + diagonal * 90.0)[0]
		_check(frame.aim.is_equal_approx(diagonal.normalized()) and not frame.plant,
				"Cursor na diagonal %s com controle ligado" % diagonal)
	_click(MOUSE_BUTTON_LEFT)
	var shot: Dictionary = input.sample(FIGHTERS, ORIGIN + Vector2(-60, -50))[0]
	_check(shot.shoot and shot.aim.is_equal_approx(Vector2(-1, -1).normalized()), "Clique atira para o cursor")
	_click(MOUSE_BUTTON_LEFT, false)
	_axis(5, JOY_AXIS_LEFT_X, .2)
	_check(input.uses_mouse(), "Analógico em repouso não esconde o cursor")
	_axis(5, JOY_AXIS_LEFT_X, .7)
	_check(not input.uses_mouse() and _frames()[0].aim.y == 0.0, "Analógico do P1 devolve a mira ao controle")
	_axis(5, JOY_AXIS_LEFT_X, 0)
	_move_mouse(Vector2(20, 0))
	_button(5, JOY_BUTTON_A)
	_check(not input.uses_mouse(), "Botão do P1 devolve a mira ao controle")
	_button(5, JOY_BUTTON_A, false)
	input.setup(2, "mouse", -1, false, "classic", [5, 6])
	input.set_mouse_active(false)
	_move_mouse(Vector2(20, 0))
	_button(6, JOY_BUTTON_A)
	_check(input.uses_mouse(), "Controle de P2 não esconde o cursor de P1")
	input.setup(1, "classic", -1, false, "classic", [5])
	_move_mouse(Vector2(20, 0))
	_check(not input.uses_mouse(), "Clássico não usa o mouse")
	input.setup(1, "mouse", -1, true, "classic", [5])
	_move_mouse(Vector2(20, 0))
	_check(not input.uses_mouse(), "Modo Combo não usa o mouse")
	# In the arena the arrow leaves toward the cursor, diagonals included.
	input.setup(2, "mouse", -1, false, "classic", [5])
	var game := Arena.new()
	game.setup({"humans":2, "bots":0, "seed":3})
	for i in Rules.COUNTDOWN:
		game.step([])
	for diagonal: Vector2 in [Vector2(1, -1), Vector2(-1, -1), Vector2(1, 0)]:
		var f: Dictionary = game.state.fighters[0]
		var cursor: Vector2 = f.pos + diagonal * 150.0
		var known: Array = game.state.arrows.map(func(a): return a.id)
		_click(MOUSE_BUTTON_LEFT)
		for i in 10:
			game.step(input.sample(game.state.fighters, cursor))
		_click(MOUSE_BUTTON_LEFT, false)
		game.step(input.sample(game.state.fighters, cursor))
		var fired: Array = game.state.arrows.filter(func(a): return a.id not in known)
		_check(fired.size() == 1 and fired[0].vel.normalized().dot(diagonal.normalized()) > .99,
				"Flecha sai na direção do cursor %s" % diagonal)
		for i in 60:
			game.step(input.sample(game.state.fighters, Vector2.INF))


func _platform() -> void:
	input.setup(1, "platform", -1, false, "classic", [])
	_key(KEY_D)
	_key(KEY_W)
	_key(KEY_SPACE)
	_key(KEY_E)
	_key(KEY_R)
	_click(MOUSE_BUTTON_LEFT)
	_click(MOUSE_BUTTON_LEFT, false)
	var f: Dictionary = _frames()[0]
	_check(f.jump and f.jump_held and f.move == Vector2.RIGHT, "W pula sem mirar para cima")
	_check(f.shoot and not f.shoot_held and f.dash and f.melee and f.ult, "Plataforma conserva ações")
	_key(KEY_S)
	_check(_frames()[0].crouch, "S agacha")


func _pads() -> void:
	input.setup(1, "mouse")
	input._sync_devices([])
	input._sync_devices([7])
	_axis(7, JOY_AXIS_RIGHT_X, 0.1)
	_button(7, JOY_BUTTON_START)
	_check(_frames()[0].aim == Vector2.ZERO, "Start e drift deixam a mira no sentido do personagem")
	_axis(7, JOY_AXIS_LEFT_X, -0.9)
	_axis(7, JOY_AXIS_LEFT_Y, 0.09)
	_axis(7, JOY_AXIS_RIGHT_X, 0.6)
	_axis(7, JOY_AXIS_RIGHT_Y, 0.8)
	_button(7, JOY_BUTTON_X)
	_button(7, JOY_BUTTON_A)
	_button(7, JOY_BUTTON_Y)
	_button(7, JOY_BUTTON_B)
	var f: Dictionary = _frames()[0]
	_check(f.move == Vector2.LEFT and f.aim.is_equal_approx(Vector2(1, 1).normalized()), "Dois analógicos independentes")
	_check(f.shoot and f.shoot_held and f.jump and f.jump_held and f.melee and f.ult, "A/X/B/Y")
	_button(7, JOY_BUTTON_DPAD_UP)
	_check(_frames()[0].move == Vector2.UP, "Direcional tem prioridade sobre analógico esquerdo")
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.75)
	_check(_frames()[0].dash, "Gatilho aciona esquiva")
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.5)
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.65)
	_check(not _frames()[0].dash, "Histerese do gatilho")
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.1)
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_check(_frames()[0].dash, "Toque rápido no gatilho")
	_button(7, JOY_BUTTON_LEFT_SHOULDER)
	_check(_frames()[0].dash, "Ombreira")
	# Quatro gatilhos (L1/R1 + L2/R2 com limiar responsivo em 0.25) formam o acorde completo.
	_button(7, JOY_BUTTON_LEFT_SHOULDER, false)
	_frames()
	_button(7, JOY_BUTTON_LEFT_SHOULDER, true)
	_button(7, JOY_BUTTON_RIGHT_SHOULDER, true)
	_axis(7, JOY_AXIS_TRIGGER_LEFT, 0.30)
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.30)
	var chord: Dictionary = _frames()[0]
	_check(chord.dash and chord.dash_held and chord.dash_2 and chord.dash_3 and chord.dash_4,
			"Quatro gatilhos juntos com L2/R2 em 0.30 ativam dash_4 e dash_held")
	_button(7, JOY_BUTTON_LEFT_SHOULDER, false)
	_button(7, JOY_BUTTON_RIGHT_SHOULDER, false)
	_axis(7, JOY_AXIS_TRIGGER_LEFT, 0.0)
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_frames()
	# Mesmo um toque rápido (pressionar e soltar no mesmo tick) preserva os 4 gatilhos.
	_button(7, JOY_BUTTON_LEFT_SHOULDER, true)
	_button(7, JOY_BUTTON_RIGHT_SHOULDER, true)
	_axis(7, JOY_AXIS_TRIGGER_LEFT, 0.35)
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.35)
	_button(7, JOY_BUTTON_LEFT_SHOULDER, false)
	_button(7, JOY_BUTTON_RIGHT_SHOULDER, false)
	_axis(7, JOY_AXIS_TRIGGER_LEFT, 0.0)
	_axis(7, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	var tap_chord: Dictionary = _frames()[0]
	_check(tap_chord.dash and tap_chord.dash_4 and not tap_chord.dash_held,
			"Toque rápido dos quatro gatilhos preserva dash_4 sem segurar")
	input.reset()
	_button(7, JOY_BUTTON_X)
	_button(7, JOY_BUTTON_X, false)
	f = _frames()[0]
	_check(f.shoot and not f.shoot_held and f.aim == Vector2.ZERO, "Toque no controle não usa ponteiro parado")
	_click(MOUSE_BUTTON_LEFT)
	var after: Dictionary = _frames()[0]
	_check(after.aim == Vector2.ZERO and not after.shoot, "Clique não sequestra a mira do controle")


func _disconnect() -> void:
	input.setup(4, "mouse")
	input._sync_devices([])
	input._sync_devices([3, 9])
	_key(KEY_A)
	_key(KEY_I)
	_axis(3, JOY_AXIS_LEFT_X, 0.9)
	_button(3, JOY_BUTTON_X)
	_button(9, JOY_BUTTON_DPAD_DOWN)
	_button(9, JOY_BUTTON_B)
	_button(8, JOY_BUTTON_Y)
	var frames := _frames()
	_check(frames[0].move == Vector2.LEFT and frames[1].move == Vector2.UP, "P1 e P2 no teclado")
	_check(frames[2].move == Vector2.RIGHT and frames[2].shoot_held and frames[3].melee, "P3 e P4 nos controles")
	_check(frames[0].aim != Vector2.ZERO and not frames[0].ult, "Outros controles não interferem com P1")
	input._sync_devices([9])
	frames = _frames()
	_check(frames[2].cancel and not frames[2].shoot_held and frames[2].move == Vector2.ZERO, "Desconexão cancela o saque")
	_check(frames[3].move == Vector2.DOWN and input.current_distribution().missing == 1, "P4 preservado sem P3")
	input._sync_devices([9, 5, 6, 7])
	_button(5, JOY_BUTTON_X)
	_button(6, JOY_BUTTON_A)
	_button(7, JOY_BUTTON_Y)
	frames = _frames()
	_check(frames[0].ult and frames[1].jump and frames[2].shoot and frames[3].crouch, "Quatro controles independentes")
	_check(input.current_distribution().pads == [7, 6, 5, 9], "Substituição não desloca o P4")
	input._sync_devices([7, 6, 9])
	_check(input.current_distribution().missing == 1, "Ausência é por jogador, não pela contagem total")
	input.set_layout("platform")
	_check(input.pad_slot(7) == 0 and input.pad_slot(9) == 3, "Trocar layout preserva os controles dos jogadores")
	_check(input.pad_slot(5) == -1 and input.pad_slot(-1) == -1, "Controle ausente não rouba o cursor de P1")
	_key(KEY_W)
	frames = _frames()
	_check(frames[0].jump and frames[3].move == Vector2.ZERO, "Trocar layout cancela a posição anterior")


func _sofa() -> void:
	_check(Players.distribution(2, [6, 9], 9, true).pads == [9, 6], "Quem abriu o menu é P1")
	_check(Players.distribution(2, [6], 6, true).missing == 1, "Sem teclado fantasma no Combo")
	_check(Players.distribution(2, [6], 6, false).pads == [6, -1], "P1 no controle e P2 no teclado")
	_check(Players.distribution(4, [6, 4, 5], 4, false).pads == [4, -1, 6, 5], "Combinação de 4 lugares")
	input.setup(2, "mouse", -1, true, "triggers")
	input._sync_devices([])
	input._sync_devices([6, 9])
	_click(MOUSE_BUTTON_LEFT)
	_key(KEY_W)
	_button(9, JOY_BUTTON_Y)
	_axis(6, JOY_AXIS_TRIGGER_LEFT, .98)
	_axis(6, JOY_AXIS_TRIGGER_RIGHT, .71)
	var frames := _frames()
	_check(frames[0].move == Vector2.ZERO and frames[0].aim == Vector2.ZERO, "Sem cursor ou teclado na TV")
	_check(frames[0].jump and frames[0].shoot_held and not frames[0].dash and frames[1].ult, "L2 e R2 com dois jogadores")
	_button(6, JOY_BUTTON_X)
	_axis(6, JOY_AXIS_TRIGGER_RIGHT, .0)
	_button(6, JOY_BUTTON_RIGHT_SHOULDER)
	_button(6, JOY_BUTTON_LEFT_SHOULDER)
	var frame: Dictionary = _frames()[0]
	_check(frame.shoot_held and frame.dash and frame.ult, "Esquiva, poder e dois vínculos de tiro")
	input._sync_devices([9])
	_check(_frames()[0].cancel and input.lost_slot() == 0 and not input.uses_mouse(), "Perder o P1 cancela a carga")
	input._sync_devices([9, 10])
	_check(input.current_distribution().pads == [10, 9], "Substituição mantém o dono de P2")
	input.reset()
	_axis(10, JOY_AXIS_TRIGGER_RIGHT, .75)
	_check(_frames()[0].shoot, "O esquema sobrevive a pausa e reconexão")
	# Hotplug de P2 em partida iniciada com 1 controle: P1 não perde o controle e o sinal dispara.
	var seen_pads := []
	var on_change := func(pads: Array) -> void: seen_pads.append(pads)
	input.devices_changed.connect(on_change)
	input.setup(2, "mouse", 6, true, "classic", [6])
	_check(input.current_distribution().pads == [6, -1] and input.current_distribution().missing == 1,
			"2P no Combo com 1 controle deixa P2 vago")
	_check(input.sync_devices([6, 11]) and input.current_distribution().pads == [6, 11]
			and input.current_distribution().missing == 0 and seen_pads.size() == 1,
			"Hotplug associa o segundo controle a P2 sem mover P1")
	_check(not input.sync_devices([6, 11]) and seen_pads.size() == 1,
			"Sincronização repetida com a mesma lista é idempotente")
	input.devices_changed.disconnect(on_change)


func _directions() -> void:
	for n in 8:
		input.setup(1, "mouse", -1, true)
		input._sync_devices([6])
		var dir := Vector2.from_angle(n * PI / 4.0).round()
		_axis(6, JOY_AXIS_LEFT_X, dir.x * .70)
		_axis(6, JOY_AXIS_LEFT_Y, dir.y * .75)
		_button(6, JOY_BUTTON_X)
		var frame: Dictionary = _frames()[0]
		_check(frame.move == dir and frame.aim.is_equal_approx(dir.normalized()) and frame.plant, "Setor %d" % n)
		_button(6, JOY_BUTTON_X, false)
		_axis(6, JOY_AXIS_LEFT_X, 0)
		_axis(6, JOY_AXIS_LEFT_Y, 0)
		frame = _frames()[0]
		_check(frame.aim.is_equal_approx(dir.normalized()) and not frame.shoot_held, "Soltar direção junto do tiro %d" % n)
		_check(_frames()[0].aim == Vector2.ZERO, "Sem direção presa")
		_axis(6, JOY_AXIS_RIGHT_X, dir.x)
		_axis(6, JOY_AXIS_RIGHT_Y, dir.y)
		_button(6, JOY_BUTTON_RIGHT_SHOULDER)
		_check(_frames()[0].move == dir, "Dash parado usa o analógico direito")
	_check(Players.Gamepad.sector(Vector2(.8, .35), Vector2.RIGHT) == Vector2.RIGHT, "Histerese angular")
	_check(Players.Gamepad.sector(Vector2(.28, .0), Vector2.RIGHT) == Vector2.RIGHT, "Histerese de raio")
	_check(Players.Gamepad.sector(Vector2(.19, .0), Vector2.RIGHT) == Vector2.ZERO, "Centro desarma a mira")
	input.setup(1, "mouse", -1, true)
	input._sync_devices([6])
	_button(6, JOY_BUTTON_DPAD_UP)
	_button(6, JOY_BUTTON_DPAD_LEFT)
	_button(6, JOY_BUTTON_X)
	var game := Arena.new()
	game.setup({"humans":2, "bots":0})
	for i in Rules.COUNTDOWN:
		game.step([])
	var f: Dictionary = game.state.fighters[0]
	var start: Vector2 = f.pos
	for i in 24:
		game.step(_frames())
	_check(f.pos.is_equal_approx(start) and f.charging and f.aim.x < -.70 and f.aim.y < -.70, "Pés firmes ao mirar na diagonal")
	_axis(6, JOY_AXIS_RIGHT_X, .93)
	_key(KEY_SPACE)
	game.step(_frames())
	_check(f.aim == Vector2.RIGHT and f.vel.x < 0, "Andar à esquerda e mirar à direita")
	f.pos = Vector2(656, 643)
	f.grounded = false
	f.vel = Vector2(-370, -610)
	_axis(6, JOY_AXIS_RIGHT_X, 0)
	_button(6, JOY_BUTTON_X, false)
	game.step(_frames())
	# Só a gravidade da flecha age no passo em que ela sai do arco.
	_check(game.state.arrows.size() == 1 and game.state.arrows[0].vel.is_equal_approx(
			Vector2(Rules.SPEED, Rules.arrow_gravity("normal", Rules.DT) * Rules.DT)), "Salto não torce o tiro horizontal")


func _release_order() -> void:
	# SDL can report the axis reset and the button up in either order.
	for layout in ["classic", "triggers"]:
		for n in 8:
			var dir := Vector2.from_angle(n * PI / 4.0).round()
			for order in 3:
				input.setup(1, "mouse", -1, true, layout, [6])
				_axis(6, JOY_AXIS_LEFT_X, -1.0)
				_axis(6, JOY_AXIS_RIGHT_X, dir.x)
				_axis(6, JOY_AXIS_RIGHT_Y, dir.y)
				if layout == "classic":
					_button(6, JOY_BUTTON_X)
				else:
					_axis(6, JOY_AXIS_TRIGGER_RIGHT, .85)
				_frames()
				if order > 0:
					_axis(6, JOY_AXIS_RIGHT_Y, 0)
				if order > 1:
					_axis(6, JOY_AXIS_RIGHT_X, 0)
				_button(6, JOY_BUTTON_X, false)
				_axis(6, JOY_AXIS_TRIGGER_RIGHT, .0)
				_axis(6, JOY_AXIS_RIGHT_Y, 0)
				_axis(6, JOY_AXIS_RIGHT_X, 0)
				var f: Dictionary = _frames()[0]
				_check(not f.shoot_held and f.move == Vector2.LEFT and f.aim.is_equal_approx(
						dir.normalized()), "%s mira %d ao soltar na ordem %d" % [layout, n, order])
				_check(_frames()[0].aim == Vector2.LEFT, "A mira volta ao movimento no próximo passo")
	input.setup(1, "mouse", -1, true, "triggers", [6])
	_axis(6, JOY_AXIS_RIGHT_X, .95)
	_axis(6, JOY_AXIS_TRIGGER_RIGHT, .9)
	_button(6, JOY_BUTTON_X)
	_frames()
	_axis(6, JOY_AXIS_TRIGGER_RIGHT, .05)
	_check(_frames()[0].shoot_held, "Soltar só um dos dois botões mantém o arco armado")
	_axis(6, JOY_AXIS_RIGHT_X, -.95)
	_button(6, JOY_BUTTON_X, false)
	_check(_frames()[0].aim == Vector2.LEFT, "Giro intencional no instante do disparo")
	input.setup(1, "mouse", -1, true, "classic", [6])
	_button(6, JOY_BUTTON_DPAD_UP)
	_button(6, JOY_BUTTON_DPAD_RIGHT)
	_button(6, JOY_BUTTON_X)
	_frames()
	_button(6, JOY_BUTTON_DPAD_UP, false)
	_button(6, JOY_BUTTON_X, false)
	_button(6, JOY_BUTTON_DPAD_RIGHT, false)
	_check(_frames()[0].aim.is_equal_approx(Vector2(1, -1).normalized()), "Soltura diagonal no direcional")


func _families() -> void:
	for n in ["PS5 Controller", "PS4 Controller", "DualSense Edge", "DualShock 4", "Wireless Controller", "Sony PlayStation 3"]:
		_check(Style.identify(n) == "ps", n)
	_check(Style.identify("Generic", "030000004c050000e60c000000010000") == "ps", "GUID USB Sony")
	_check(Style.identify("Generic", "", {"vendor_id":0x054c}) == "ps", "VID Sony")
	_check(Style.identify("Controller", "", {"raw_name":"DualSense Wireless Controller"}) == "ps", "Nome sem remapeamento SDL")
	_check(Style.identify("Wireless Controller", "", {"raw_name":"Wireless Controller"}) == "ps", "SDL repete o nome DualShock")
	for n in ["Xbox 360 Controller", "Xbox Wireless Controller", "X-Box Series", "Xbox One S"]:
		_check(Style.identify(n, "", {}, "ps") == "xbox", n)
	_check(Style.identify("Wireless Controller", "", {"vendor_id":0x045e}, "ps") == "xbox", "VID Microsoft")
	_check(Style.for_device(-1, "ps", "xbox") == "ps", "Preferência para adaptadores")
	_check(Style.label("rt", "ps") == "R2" and Style.label("rt", "xbox") == "RT", "Nomes dos gatilhos")
