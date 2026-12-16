extends SceneTree

## In-engine proofs. Run on an isolated display, with a temporary XDG_DATA_HOME.
const Main := preload("res://main.gd")
const Dev := preload("res://dev/dev_mode.gd")
var out := OS.get_environment("TLA_PROOFS")
var canvas: SubViewport


func _shot(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := canvas.get_texture().get_image()
	var err := img.save_png(out.path_join(label + ".png"))
	if err != OK:
		printerr("Cannot save ", label, ": ", error_string(err))
		quit(1)
		return
	print("SHOT ", label, " ", img.get_size())


func _initialize() -> void:
	if out.is_empty():
		printerr("Set TLA_PROOFS to the destination for screenshots.")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out.path_join("motion"))
	# The isolated display can be smaller than the output. Render the real
	# world and interface on one canvas rather than upscaling its window.
	canvas = Main.PixelScreen.make(root, Main.PixelScreen.UI, false)
	var app := Main.new()
	canvas.add_child(app)
	await process_frame
	app.set_process_input(false)
	app.menu.set_process(false)
	app.set_physics_process(false)
	app.menu.using_pad = true
	app.menu.queue_redraw()
	await _shot("01-menu")
	app.menu._activate("dev")
	app.menu.config.humans = 1
	app.menu.config.bots = 2
	app.menu.queue_redraw()
	await _shot("02-atributos")
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	await _shot("03-duelo")
	app.menu._activate("compare")
	app.menu._speed = app.menu.REVIEW_SPEED.size() - 1
	app.menu._phase = .375
	app.menu.queue_redraw()
	await _shot("04-corrida")
	var timing := {}
	for i in app.menu.REVIEW_CLIPS.size():
		app.menu._clip = i
		var key: String = app.menu.REVIEW_CLIPS[i][0]
		var n := app.menu._review_count()
		timing[key] = [n, Main.Cast.knight_duration(key), app.menu.REVIEW_CLIPS[i][1]]
		for j in n:
			app.menu._phase = float(j) / n
			app.menu.queue_redraw()
			await _shot("motion/%s-%02d" % [key,j])
			assert(floori(app.menu._phase * n) == j)
	var manifest := FileAccess.open(out.path_join("timing.json"), FileAccess.WRITE)
	manifest.store_string(JSON.stringify(timing))
	manifest.close()
	app.menu._back()
	app.menu.config.bots = 0
	app.menu._activate("go")
	for i in Main.Rules.COUNTDOWN + 5:
		app.arena.step([{}])
	app.state = app.arena.state
	app.set_process(false)
	for i in Dev.MAP_MODES.size():
		app.menu.dev_opts = Dev.select(app.menu.dev_opts, "map_mode", Dev.MAP_MODES[i])
		# Keep the same render finish while comparing stages.
		app._apply_dev_visuals()
		app._draw_world(app.state,.016)
		await _shot("%02d-%s" % [i+5,Dev.MAP_MODES[i]])
		if Dev.MAP_MODES[i] == "eclipse_5":
			canvas.size = Vector2i(3840, 2160)
			await process_frame
			assert(app._world.size == canvas.size)
			await _shot("12-eclipse-4k")
			canvas.size = Main.PixelScreen.UI
			await process_frame
			assert(app._world.size == Main.PixelScreen.OUTPUT)
	app._pause()
	await _shot("13-pausa")
	app._home()
	app.audio.shutdown()
	await create_timer(.35).timeout
	app.queue_free()
	await process_frame
	quit()
