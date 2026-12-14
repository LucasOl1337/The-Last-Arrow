extends SceneTree

## Capture ordinary gameplay from the exported package. No poses, overlays or
## locations are changed. Each entry selects a seed and a simulation tick.
const Game := preload("res://main.gd")
const SHOTS := [
	["moss",   "versus",     4, 42, 546],
	["totem",  "headhunter", 4, 81, 794],
	["falls",  "versus",     4, 57, 522],
	["canopy", "last",       3, 21, 694],
	["roots",  "headhunter", 4, 41, 1442],
]
const DT := 1.0 / 120
var output := OS.get_environment("TLA_SCREENSHOTS")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless":
		printerr("Defina TLA_SCREENSHOTS e use um display gráfico.")
		quit(2)
		return
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		quit(2)
		return
	var game := Game.new()
	root.add_child(game)
	game.set_process_input(false)
	game.set_physics_process(false)
	game.set_process(false)
	game.menu.prefs = game.Preferences.DEFAULTS.duplicate()
	game.menu.prefs.music = 0
	game.menu.prefs.sfx = 0
	game._apply_preferences(false)
	var failures := 0
	for i in SHOTS.size():
		var shot: Array = SHOTS[i]
		var config := game.menu.DEFAULT_MATCH.duplicate(true)
		config.merge({"map":shot[0], "mode":shot[1], "humans":0, "bots":shot[2],
				"seed":shot[3], "target":3}, true)
		game._start(config)
		while game.state.tick < shot[4] and game.mode == "playing" and not game.menu.visible:
			game._physics_process(DT)
			game._process(DT)
		await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		if (game.state.phase != "playing" or game.menu.visible or game.state.tick != shot[4]
				or frame.get_size() != Vector2i(1920, 1080)):
			push_error("Capture em 1920x1080 durante a partida")
			failures += 1
			continue
		var name := "%02d-%s.png" % [i + 1, shot[0]]
		if frame.save_png(output.path_join(name)) != OK:
			failures += 1
		else:
			print("TLA_SHOT ", name, " ", game.state.tick)
	game.free()
	await create_timer(.4).timeout
	quit(1 if failures else 0)
