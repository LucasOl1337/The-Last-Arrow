extends SceneTree

const Players := preload("res://controls/players.gd")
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
	_platform()
	_pads()
	_disconnect()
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
	input.setup(2, "mouse")
	_key(KEY_A)
	_click(MOUSE_BUTTON_RIGHT)
	_click(MOUSE_BUTTON_RIGHT, false)
	_click(MOUSE_BUTTON_LEFT)
	var frames := _frames()
	_check(frames[0].aim.is_equal_approx(Vector2(0.6, -0.8)) and frames[0].move == Vector2.LEFT, "Mira livre contra o movimento")
	_check(frames[0].melee and frames[0].shoot and frames[0].shoot_held, "Botões independentes")
	_check(frames[1].aim == Vector2.ZERO and not frames[1].melee and not frames[1].shoot, "Mouse não interfere com P2")
	_key(KEY_Q)
	_click(MOUSE_BUTTON_LEFT, false)
	_check(_frames()[0].shoot_held, "Soltar um vínculo mantém o outro")
	_key(KEY_Q, false)
	_check(not _frames()[0].shoot_held, "Soltar o último vínculo")
	_check(input.sample([], TARGET)[0].aim == Vector2.ZERO, "Sem personagem")
	_check(input.sample(FIGHTERS, ORIGIN)[0].aim == Vector2.ZERO, "Sem tremor no centro")


func _platform() -> void:
	input.setup(1, "platform")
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
	_check(_frames()[0].aim != Vector2.ZERO, "Start e drift não roubam a mira")
	_axis(7, JOY_AXIS_LEFT_X, -0.9)
	_axis(7, JOY_AXIS_LEFT_Y, 0.09)
	_axis(7, JOY_AXIS_RIGHT_X, 0.6)
	_axis(7, JOY_AXIS_RIGHT_Y, 0.8)
	_button(7, JOY_BUTTON_X)
	_button(7, JOY_BUTTON_A)
	_button(7, JOY_BUTTON_Y)
	_button(7, JOY_BUTTON_B)
	var f: Dictionary = _frames()[0]
	_check(f.move == Vector2.LEFT and f.aim.is_equal_approx(Vector2(0.6, 0.8)), "Dois analógicos independentes")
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
	input.reset()
	_button(7, JOY_BUTTON_X)
	_button(7, JOY_BUTTON_X, false)
	f = _frames()[0]
	_check(f.shoot and not f.shoot_held and f.aim == Vector2.ZERO, "Toque no controle não usa ponteiro parado")
	_click(MOUSE_BUTTON_LEFT)
	_check(_frames()[0].aim.is_equal_approx(Vector2(0.6, -0.8)), "Clique volta a usar o mouse")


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
