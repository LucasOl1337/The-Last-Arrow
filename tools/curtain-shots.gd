extends SceneTree

## Capture the closing curtain in a bot match at 30, 20, 10, 3 and 0 seconds
## left, plus enlarged crops of its left rim. So the first round lasts until
## the curtain closes, archers are protected from each other during each step
## (the curtain ignores protection) and unprotected again before drawing, so no
## shield shows. Movement, the curtain and every drawing layer are the game's.
const Game := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const MARKS := [30.0, 20.0, 10.0, 3.0, 0.0]
const ARENAS := [["moss", "versus", 4, 42], ["falls", "last", 4, 57]]
const DT := 1.0 / 120
## Crop around the left rim in pixels of the 960×540 grid, enlarged 4x in all.
const CROP := Vector2i(160, 270)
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
	# A demo never pauses when the virtual display moves focus.
	game._demo = true
	var failures := 0
	for arena: Array in ARENAS:
		var config := game.menu.DEFAULT_MATCH.duplicate(true)
		config.merge({"map":arena[0], "mode":arena[1], "humans":0, "bots":arena[2],
				"seed":arena[3], "target":3}, true)
		game._start(config)
		for mark: float in MARKS:
			while game.mode == "playing" and not game.menu.visible and game.state.phase != "roundover" \
					and (game.state.phase != "playing" or game.state.remaining > mark + 0.0001):
				_protect(game, 1.0)
				game._physics_process(DT)
				_protect(game, 0.0)
				game._process(DT)
			# Let the closing kills play out on screen for a moment.
			if mark == 0.0:
				for i in 20:
					game._process(DT)
			await process_frame
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			var alive := 0
			for f: Dictionary in game.state.fighters:
				alive += int(f.alive)
			var name := "%s-%02d.png" % [arena[0], int(mark)]
			if frame.get_size() != Vector2i(1920, 1080) or (mark > 0.0 and game.state.phase != "playing"):
				push_error("Captura fora da partida: " + name)
				failures += 1
				continue
			var rim := clampi(roundi(game.curtain.reach / Rules.Maps.WIDTH * 960.0), CROP.x / 2, 480)
			var crop := frame.get_region(Rect2i((rim - CROP.x / 2) * 2, 300, CROP.x * 2, CROP.y * 2))
			crop.resize(crop.get_width() * 2, crop.get_height() * 2, Image.INTERPOLATE_NEAREST)
			if frame.save_png(output.path_join(name)) != OK or crop.save_png(output.path_join("crop-" + name)) != OK:
				failures += 1
			else:
				print("TLA_SHOT ", name, " restam %.2f s, alcance %.0f, vivos %d" % [game.state.remaining
						if game.state.phase == "playing" else 0.0, game.curtain.reach, alive])
	game.free()
	await create_timer(.4).timeout
	quit(1 if failures else 0)


func _protect(game: Node, time: float) -> void:
	if game.state.get("phase") == "playing":
		for f: Dictionary in game.state.fighters:
			f.invuln = time
