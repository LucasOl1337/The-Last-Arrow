extends SceneTree

## Captures 1920x1080 real in-game proof screenshots of Modo Dev & Cavaleiro Negro
## into /home/lho/relatorios/the-last-arrow-modo-dev-20261216/prints/.
const Main := preload("res://main.gd")
const R := preload("res://sim/rules.gd")
const OUT := "/home/lho/relatorios/the-last-arrow-modo-dev-20261216/prints"


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(OUT.path_join(name))
	print("SHOT ", name, " ", img.get_width(), "x", img.get_height())


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	root.size = Vector2i(1920, 1080)
	var app := Main.new()
	root.add_child(app)
	app.set_process_input(false)
	app.menu.set_process(false)
	await process_frame
	await process_frame

	# 1. Title screen with discreet Modo Dev button
	await _shot("01-titulo-com-modo-dev.png")

	# 2. Modo Dev selection screen with Cavaleiro Negro & Hero Status Bars
	app.menu._activate("dev")
	app.menu.config.humans = 1
	app.menu.config.bots = 2
	app.menu.config.characters = ["knight", "mizu", "storm", "knight"]
	app.menu.queue_redraw()
	await _shot("02-modo-dev-selecao-status.png")

	# 3. Modo Dev visual shootout rules screen
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	await _shot("03-modo-dev-painel-opcoes.png")

	# 4. Launch playable arena -> fast-forward countdown
	app.menu.dev_opts.map_mode = "sunburst"
	app.menu.dev_opts.style = "25d"
	app.menu.dev_opts.knight_pipeline = "ai"
	app.menu._activate("go")
	app.set_physics_process(false)
	for _i in R.COUNTDOWN + 4:
		app.arena.step([{}, {}, {}])
	# Position fighters cleanly on the central ice slab & lower floor for crystal clear inspection
	var k: Dictionary = app.arena.state.fighters[0]
	var m: Dictionary = app.arena.state.fighters[1]
	var s: Dictionary = app.arena.state.fighters[2]
	k.pos = Vector2(720, 368)
	k.vel = Vector2.ZERO
	k.grounded = true
	k.facing = 1
	k.aim = Vector2.RIGHT
	k.invuln = 0.0
	m.pos = Vector2(890, 368)
	m.vel = Vector2.ZERO
	m.grounded = true
	m.facing = -1
	m.aim = Vector2.LEFT
	m.invuln = 0.0
	s.pos = Vector2(800, 668)
	s.vel = Vector2.ZERO
	s.grounded = true
	s.facing = 1
	s.invuln = 0.0

	app.state = app.arena.state
	app._apply_dev_visuals()
	app._draw_world(app.state, 0.016)
	await _shot("04-arena-sunburst-25d-knight-ai.png")

	# 5. Live switch to Pixel HD 2x AAA on Sunburst
	app.menu.dev_opts.style = "pixel"
	app._apply_dev_visuals()
	app._draw_world(app.state, 0.016)
	await _shot("05-arena-sunburst-pixel-knight-ai.png")

	# 6. Trigger Fúria do Berserker + switch to Nano Banana 3 (2.5D 4K)
	app.arena.step([{"ult": true, "aim": Vector2.RIGHT}, {}, {}])
	for _i in 22:
		app.arena.step([{}, {}, {}])
	app.state = app.arena.state
	app.menu.dev_opts.map_mode = "nanobanana"
	app.menu.dev_opts.style = "25d"
	app.menu.dev_opts.knight_pipeline = "ai"
	app._apply_dev_visuals()
	app._draw_world(app.state, 0.016)
	await _shot("06-arena-nanobanana-25d-knight-berserk.png")

	# 7. Switch to Híbrido Three.js+IA (Pixel HD 2x) + Three.js 3D->2D Knight
	app.menu.dev_opts.map_mode = "threejs"
	app.menu.dev_opts.style = "pixel"
	app.menu.dev_opts.knight_pipeline = "threejs"
	app._apply_dev_visuals()
	app._draw_world(app.state, 0.016)
	await _shot("07-arena-threejs-pixel-knight-threejs.png")

	# 8. Modo Dev Pause menu overlay
	app._pause()
	await _shot("08-modo-dev-pausa.png")

	quit(0)
