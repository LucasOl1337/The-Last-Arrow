extends SceneTree

## Run with --write-movie, --fixed-fps 30 and the exported PCK. A full match
## from the menu to the last replay, with the normal rules and game audio.
const Main := preload("res://main.gd")
const MATCH := {
	"humans": 0, "bots": 4, "target": 3, "seed": 21, "mode": "versus", "map": "canopy",
}
var app: Main
var frame := 0


func _initialize() -> void:
	if Engine.get_write_movie_path().is_empty() or DisplayServer.get_name() == "headless":
		printerr("Use um display gráfico, --write-movie partida.avi e --fixed-fps 30.")
		quit(2)
		return
	record.call_deferred()


func frames(total: int) -> void:
	for i in total:
		await process_frame
		frame += 1


func record() -> void:
	app = Main.new()
	root.add_child(app)
	app.set_process_input(false)
	app.menu.prefs = app.Preferences.DEFAULTS.duplicate()
	app._apply_preferences(false)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	await frames(48)
	app.audio.play("accept")
	app.menu.config.merge(MATCH, true)
	app.menu.open("setup")
	await frames(66)
	app.audio.play("accept")
	app._start(app.menu.config.duplicate(true))
	var last_round := 0
	var last_phase := ""
	while app.mode not in ["result", "home"] and frame < 3600:
		await frames(1)
		if app.state.round != last_round or last_phase != app.state.phase:
			last_round = app.state.round
			last_phase = app.state.phase
			print("TLA_MOVIE ", frame, " ", last_round, " ", last_phase)
	if app.mode == "result" and app.menu.can_replay:
		await frames(48)
		app.menu._set_focus("replay")
		await frames(18)
		app.menu._activate("replay")
		if app.mode == "replay" and app.hud.is_visible_in_tree() and app.hud.replay >= 0.0:
			print("TLA_REPLAY ", frame)
			while app.mode == "replay" and frame < 4000:
				await frames(1)
			await frames(54)
			if app.mode == "result":
				print("TLA_MOVIE_END ", frame)
				app._quit()
				return
	push_error("A partida ou a reprise não terminou.")
	app.audio.shutdown()
	await create_timer(.4).timeout
	quit(1)
