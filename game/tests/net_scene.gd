extends SceneTree

## Headless integration of both real scenes and their own controls, pause,
## snapshots, victory, replay, rematch and departure. No public listener.
const Main := preload("res://main.gd")
const LOCAL := "127.0.0.1"
const DT := 1.0 / 120

var host: Main
var guest: Main
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func _scene() -> Main:
	var scene := Main.new()
	root.add_child(scene)
	scene.set_process_input(false)
	scene.set_physics_process(false)
	scene.set_process(false)
	scene.menu.prefs.layout = "classic"
	scene.menu.prefs.muted = true
	scene._apply_preferences(false)
	return scene


func _run() -> void:
	host = _scene()
	guest = _scene()
	host.role = Main.HOST
	host.menu.open("waiting")
	var config := {"characters": ["mizu", "storm"], "map": "moss", "mode": "versus", "target": 3}
	var opened := host.duel.host(config, LOCAL)
	_check(opened == OK, "Abrir a sala de teste em loopback")
	if opened == OK:
		guest.menu.address = LOCAL
		guest._command("join")
		_steps(300)
		var playing := host.mode == "playing" and guest.mode == "playing"
		_check(playing, "As duas cenas entraram na partida")
		if playing:
			_controls_and_pause()
			_finish()
			_rematch_and_leave()
	guest.free()
	host.free()
	# Let the dummy audio mixer release the two stopped music playbacks.
	await create_timer(0.45).timeout
	print("Cenas LAN: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _steps(count: int) -> void:
	for i in count:
		guest._physics_process(DT)
		host._physics_process(DT)
		if i % 4 == 0:
			guest._process(4 * DT)
			host._process(4 * DT)


func _key(game: Main, code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	game._input(event)


func _tap(game: Main, code: Key) -> void:
	_key(game, code)
	_key(game, code, false)


func _controls_and_pause() -> void:
	_check(host.hud.local_id == 0 and guest.hud.local_id == 1, "HUD identifica o jogador local")
	host.hud.families = ["ps"]
	guest.hud.families = ["xbox"]
	_check(host.hud.power_family(0) == "ps" and host.hud.power_family(1) == "",
			"anfitrião vê o botão de poder apenas em P1")
	_check(guest.hud.power_family(0) == "" and guest.hud.power_family(1) == "xbox",
			"convidado vê o botão de poder apenas em P2")
	host._show_bindings()
	guest._show_bindings()
	_check(guest.state.fighters[1].hero == "storm", "Segundo personagem é o convidado")
	_key(guest, KEY_Q)
	_steps(10)
	_check(guest.state.fighters[1].charging and not host.state.fighters[0].charging, "Teclado local do visitante afeta só P2")
	_tap(guest, KEY_ESCAPE)
	_steps(15)
	_check(guest.menu.visible and not host.menu.visible, "Pausa do convidado é local")
	_check(not host.state.fighters[1].charging and host.state.fighters[1].ammo.size() == 3, "Abrir a pausa não gasta flecha")
	_key(guest, KEY_Q, false)
	_tap(guest, KEY_ESCAPE)
	_tap(host, KEY_ESCAPE)
	var before: Vector2 = host.state.fighters[1].pos
	_key(guest, KEY_A)
	_steps(24)
	_key(guest, KEY_A, false)
	_check(host.menu.visible and not guest.menu.visible, "Pausa do anfitrião é local")
	_check(host.state.fighters[1].pos.x < before.x, "Anfitrião continua simulando o outro jogador")
	_tap(host, KEY_ESCAPE)


func _finish() -> void:
	# Pose fixture for close combat. Every hit, round and score comes from
	# a real key press on the visitor, delivered to the authoritative simulation.
	var struck := 0
	for i in 1800:
		if host.mode == "playing" and host.state.phase == "playing" and host.state.round > struck \
				and host.state.fighters[0].invuln <= 0.0:
			struck += 1
			host.state.fighters[1].pos = host.state.fighters[0].pos + Vector2.RIGHT * 45.0
			_key(guest, KEY_A)
			_tap(guest, KEY_E)
		_steps(4)
		_key(guest, KEY_A, false)
		if host.mode == "result" and guest.mode == "result":
			break
	_check(host.mode == "result" and guest.mode == "result", "Telas de resultado nas duas cenas")
	_check(host.state.winner == 1 and guest.state.fighters[1].score == 3, "Vitória remota com placar compartilhado")
	_check(host.menu.can_replay and guest.menu.can_replay, "Replay disponível em ambos")
	guest._command("replay")
	_steps(24)
	_check(guest.mode == "replay" and host.mode == "result", "Replay local não reabre a partida")
	_check(guest.hud.is_visible_in_tree() and not host.hud.visible, "Só o convidado vê a barra de reprise")
	_tap(guest, KEY_ESCAPE)


func _rematch_and_leave() -> void:
	guest._command("again")
	_steps(12)
	_check(host.mode == "result" and guest.mode == "result", "Primeiro voto aguarda o anfitrião")
	host._command("again")
	_steps(12)
	_check(host.mode == "playing" and guest.mode == "playing", "Revanche em ambas as cenas")
	_check(guest.state.round == 1 and guest.state.fighters[1].score == 0, "Placar zerado na revanche")
	guest._command("home")
	_steps(24)
	_check(guest.menu.page == "title" and host.menu.page == "lan" and host.mode == "home", "Saída e notificação de desconexão")
