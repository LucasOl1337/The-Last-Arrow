extends SceneTree

## Capture every menu page and the match overlay at the current window size.
## TLA_SCREENSHOTS=<pasta> xvfb-run -a -s "-screen 0 1920x1080x24" godot --path game \
##     --resolution 1920x1080 --rendering-driver opengl3 --script "$PWD/tools/menu-shots.gd"
## Controllers are simulated only in the menu's device list. Nothing is saved
## to the preferences file.
const Game := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const DT := 1.0 / 120
const PAD_PS := 11
const PAD_XB := 6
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
		return "ps" if id == PAD_PS else ("xbox" if id == PAD_XB else _fallback)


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


func _pads(list: Array, force_family := "auto", is_combo := false) -> void:
	var menu: ShotMenu = game.menu
	menu.combo = is_combo
	menu.ids = list.duplicate()
	menu.prefs.icons = force_family
	menu.using_pad = not list.is_empty() or is_combo
	menu.last_pad = list[0] if not list.is_empty() else -1
	menu.primary_pad = menu.last_pad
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

	# 1. Tela inicial — Versus e Co-op (#3)
	_pads([PAD_PS], "auto", true)
	_page("title")
	await _shot("01-titulo-versus-coop-ps")

	# 2. Opções com ícones PlayStation nítidos em 1080p (#1)
	_pads([PAD_PS], "auto", true)
	_page("settings")
	menu.focus = "muted"
	menu.queue_redraw()
	await _shot("02-opcoes-icones-ps")

	# 3. Seleção lateral independente de arqueiros — 2 controles (P1 pronto, P2 escolhendo) (#19)
	_pads([PAD_PS, PAD_XB], "auto", true)
	menu.config.merge({"humans": 2, "bots": 0, "map": "ice", "mode": "versus",
			"characters": ["mizu", "storm", "mizu", "storm"]}, true)
	_page("archers")
	menu.confirmed = [true, false, false, false]
	menu.focus = "p1"
	menu.queue_redraw()
	await _shot("03-selecao-lateral-dois-controles")

	# 4. Estado "Falta 1 controle" + status exclusivo sem sobreposição com ícone Start (#10)
	_pads([PAD_PS], "auto", true)
	menu.config.merge({"humans": 2, "bots": 0, "map": "ice", "mode": "versus"}, true)
	_page("archers")
	menu.status = "Conecte os controles ou reduza os jogadores."
	menu.focus = "go"
	menu.queue_redraw()
	await _shot("04-falta-controle-sem-sobreposicao")

	# 5. Seleção lateral em Treino Solo (1 jogador, 0 bots, 1 controle) (#9)
	_pads([PAD_PS], "auto", true)
	menu.config.merge({"humans": 1, "bots": 0, "map": "ice", "mode": "versus"}, true)
	_page("archers")
	menu.confirmed = [true, false, false, false]
	menu.focus = "p0"
	menu.queue_redraw()
	await _shot("05-selecao-treino-solo")

	# 6. Tela dedicada de Regras da partida (#20)
	_pads([PAD_PS, PAD_XB], "auto", true)
	menu.config.merge({"humans": 2, "bots": 1, "map": "ice", "mode": "versus", "target": 5, "difficulty": "normal"}, true)
	_page("rules")
	menu.focus = "mode"
	menu.queue_redraw()
	await _shot("06-regras-da-partida")

	# 7. Mapa-múndi — Fortaleza de Gelo como único destino ativo no Versus (#5 / #21)
	_pads([PAD_PS], "auto", true)
	menu.config.merge({"humans": 1, "bots": 0, "map": "ice", "mode": "versus"}, true)
	_page("world")
	menu.focus = "go"
	menu.queue_redraw()
	await _shot("07-mapa-mundi-fortaleza-de-gelo")

	# 8. Mapa-múndi — Co-op As Cinco Fendas (#21)
	_pads([PAD_PS, PAD_XB], "auto", true)
	menu.config.merge({"humans": 2, "bots": 0, "map": "rift1", "mode": "campaign", "stage": 1, "hardcore": false}, true)
	_page("world")
	menu.focus = "go"
	menu.queue_redraw()
	await _shot("08-mapa-mundi-coop-fendas")

	# 9. Treino solo em partida na Fortaleza de Gelo (1 jogador, 0 bots, HUD Treino Livre) (#9)
	var solo_cfg := menu.DEFAULT_MATCH.duplicate(true)
	solo_cfg.merge({"map": "ice", "humans": 1, "bots": 0, "mode": "versus", "seed": 42}, true)
	game._start(solo_cfg)
	game.hud.pad_family = "ps"
	game.hud.families = ["ps"]
	_advance(Rules.COUNTDOWN + 40)
	await _shot("09-treino-solo-fortaleza-de-gelo")

	game.free()
	await create_timer(.4).timeout
	quit(1 if failures else 0)


func _advance(ticks: int) -> void:
	for i in ticks:
		game._physics_process(DT)
		game._process(DT)
