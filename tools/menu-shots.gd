extends SceneTree

## Capture every menu page and the match overlay at the current window size.
## TLA_SCREENSHOTS=<pasta> xvfb-run -a -s "-screen 0 1920x1080x24" godot --path game \
##     --resolution 1920x1080 --rendering-driver opengl3 --script "$PWD/tools/menu-shots.gd"
## Controllers are simulated only in the menu's device list. Nothing is saved
## to the preferences file.
const Game := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const DT := 1.0 / 120
const PAD := 6
var output := OS.get_environment("TLA_SCREENSHOTS")
var game: Game
var failures := 0


class ShotMenu extends "res://ui/menu.gd":
	var ids := []
	func devices() -> Array:
		return ids.duplicate()
	func family(id: int) -> String:
		if prefs.icons != "auto":
			return prefs.icons
		return "xbox" if id in ids else _fallback


func _initialize() -> void:
	_run.call_deferred()


func _shot(name: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	var file := "%s-%d.png" % [name, frame.get_height()]
	if frame.save_png(output.path_join(file)) != OK:
		failures += 1
	else:
		print("TLA_SHOT ", file)


func _pads(on: bool, family := "xbox") -> void:
	var menu: ShotMenu = game.menu
	menu.ids = [PAD] if on else []
	menu.prefs.icons = family if on else "auto"
	menu.using_pad = on
	menu.last_pad = PAD if on else -1
	menu.primary_pad = PAD if on else -1
	menu._refresh_pads()


func _page(name: String, hint := "") -> void:
	game.menu.open(name, hint)


func _run() -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless":
		printerr("Defina TLA_SCREENSHOTS e use um display gráfico.")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	game = Game.new()
	game.menu.free()
	game.menu = ShotMenu.new()
	root.add_child(game)
	game.set_process_input(false)
	game.set_physics_process(false)
	game.menu.prefs = game.Preferences.DEFAULTS.duplicate()
	game.menu.prefs.music = 0
	game.menu.prefs.sfx = 0
	game._apply_preferences(false)
	var menu: ShotMenu = game.menu
	_pads(false)
	await _shot("01-titulo")
	_pads(true)
	await _shot("02-titulo-controle")
	_pads(false)
	menu.config.merge({"humans":1, "bots":3, "characters":["mizu", "storm", "akane", "tsuki"]}, true)
	_page("setup")
	menu.focus = "p1"
	await _shot("03-montar-partida")
	menu.focus = "map"
	for map: String in ["totem", "canopy", "falls", "roots"]:
		menu.config.map = map
		menu.queue_redraw()
		await _shot("03-montar-partida-" + map)
	menu.config.merge({"humans":2, "bots":0, "map":"totem", "mode":"last"}, true)
	menu.focus = "map"
	_pads(true)
	await _shot("04-montar-partida-dois")
	_pads(false)
	menu.config.merge({"humans":1, "bots":3, "map":"moss", "mode":"versus"}, true)
	_page("settings")
	await _shot("05-opcoes")
	_page("guide")
	await _shot("06-como-jogar")
	_pads(true, "ps")
	_page("guide")
	await _shot("07-como-jogar-controle")
	_pads(false)
	_page("settings")
	_page("test_pad")
	await _shot("08-testar-sem-controle")
	_pads(true)
	_page("settings")
	_page("test_pad")
	for e: InputEvent in _probe_events():
		menu.pad_check.feed(e)
	await create_timer(.3).timeout
	await _shot("09-testar-controle")
	_pads(false)
	_page("lan")
	menu.address = "192.168.0.12"
	await _shot("10-duelo-em-rede")
	_page("waiting", "Endereços da sala     192.168.0.12   /   100.64.0.7")
	await _shot("11-aguardando")
	_pads(true)
	_page("lan")
	menu._activate("ip")
	await _shot("12-teclado-numerico")
	_pads(false)
	_page("confirm")
	await _shot("13-sair")
	_page("credits")
	await _shot("14-creditos")
	# Match overlay with four bots.
	var config := menu.DEFAULT_MATCH.duplicate(true)
	config.merge({"map":"moss", "humans":0, "bots":4, "seed":42, "target":3}, true)
	game._start(config)
	game.hud.pad_family = "ps"
	game.hud.families = ["ps", "xbox"]
	_advance(60)
	await _shot("15-contagem")
	_advance(486)
	await _shot("16-partida")
	game.hud.notify_player("A câmera ampla mantém todos os arqueiros à vista.")
	game._process(DT)
	await _shot("17-aviso")
	var guard := 0
	while game.state.phase != "roundover" and guard < 20000:
		_advance(1)
		guard += 1
	_advance(30)
	await _shot("18-fim-da-rodada")
	game._pause()
	await _shot("19-pausa")
	menu.hide()
	game.hud.replay = .42
	game.hud.queue_redraw()
	await _shot("20-reprise")
	game.hud.replay = -1.0
	menu.hide()
	game.mode = "result"
	game.hud.hide()
	menu.match_state = {"winner":1, "map":"moss", "mode":"versus", "fighters":[
		{"hero":"mizu", "human":true, "score":2, "kills":4, "catches":1, "stomps":0},
		{"hero":"storm", "human":false, "score":3, "kills":6, "catches":2, "stomps":1},
		{"hero":"kaze", "human":false, "score":1, "kills":2, "catches":0, "stomps":2},
		{"hero":"akane", "human":false, "score":0, "kills":1, "catches":3, "stomps":0}]}
	menu.can_replay = true
	_page("result")
	await _shot("21-resultado")
	game.free()
	await create_timer(.4).timeout
	quit(1 if failures else 0)


func _advance(ticks: int) -> void:
	for i in ticks:
		game._physics_process(DT)
		game._process(DT)


func _probe_events() -> Array:
	var events := []
	for code: JoyButton in [JOY_BUTTON_A, JOY_BUTTON_X, JOY_BUTTON_LEFT_SHOULDER]:
		var e := InputEventJoypadButton.new()
		e.device = PAD
		e.button_index = code
		e.pressed = true
		events.append(e)
		var up := e.duplicate()
		up.pressed = false
		events.append(up)
	var hold := InputEventJoypadButton.new()
	hold.device = PAD
	hold.button_index = JOY_BUTTON_B
	hold.pressed = true
	events.append(hold)
	for axis: JoyAxis in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
		var m := InputEventJoypadMotion.new()
		m.device = PAD
		m.axis = axis
		m.axis_value = .72 if axis == JOY_AXIS_RIGHT_X else -.7
		events.append(m)
	var trigger := InputEventJoypadMotion.new()
	trigger.device = PAD
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = .6
	events.append(trigger)
	return events
