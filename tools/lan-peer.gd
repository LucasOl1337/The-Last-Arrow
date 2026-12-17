extends SceneTree

## Run from test-network.sh, once per network namespace. Only keyboard events
## affect the duel. All positions, shots and points come from the packaged game.
const Main := preload("res://main.gd")
const SERVER := "10.203.47.1"
const CLIENT := "10.203.47.2"
var app: Main
var host := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	host = args.has("host")
	var expected := SERVER if host else CLIENT
	if not IP.get_local_addresses().has(expected) or (not host and not args.has("guest")):
		printerr("Execute por tools/test-network.sh em uma rede isolada.")
		quit(2)
		return
	run.call_deferred()


func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	app._input(event)


func run() -> void:
	app = Main.new()
	root.add_child(app)
	Engine.max_fps = 60
	app.menu.prefs.layout = "classic"
	app._apply_preferences(false)
	app.menu._activate("lan")
	if host:
		app.menu._activate("host")
		while app.menu.page in ["archers", "rules", "world"]:
			app.menu._activate("go")
		if not app.menu.status.contains(SERVER):
			finish(false, "Endereço ausente na tela de espera")
			return
		print("TLA_LAN_IP ", SERVER)
	else:
		app.menu.address = SERVER
		app.menu._activate("join")
	var deadline := Time.get_ticks_msec() + 30000
	var moved := false
	var started := false
	var fired := false
	var scored := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if app.menu.page == "lan":
			finish(host and scored and app.menu.status == "O outro jogador saiu.", app.menu.status)
			return
		if app.mode != "playing":
			continue
		var guest: Dictionary = app.state.fighters[1]
		if app.state.phase == "playing" and guest.invuln <= 0 and not started:
			started = true
			if not host:
				key(KEY_D, true)
				key(KEY_Q, true)
		if guest.charging and guest.pos.x > 1410:
			moved = true
			if not host and not fired:
				key(KEY_Q, false)
				key(KEY_D, false)
				fired = true
		if not scored and guest.score == 1:
			if not moved or guest.kills != 1 or app.state.fighters[0].score != 0 or not app.replay.available():
				finish(false, "Movimento, placar ou reprise divergiram")
				return
			scored = true
			print("TLA_LAN_SCORE 0-1 ", app.state.tick)
			if not host:
				await create_timer(.4).timeout
				app._command("home")
				finish(fired and app.menu.page == "title", "Saída do convidado")
				return
	finish(false, "Tempo esgotado")


func finish(success: bool, message: String) -> void:
	print("TLA_LAN_", "OK " if success else "FAIL ", "host " if host else "guest ", message)
	app.free()
	await create_timer(.45).timeout
	quit(0 if success else 1)
