extends SceneTree

## Grava cenas curtas da física com o desenho real do jogo, quadro a quadro.
## TLA_VIDEO=<pasta> xvfb-run -a -s "-screen 0 1920x1080x24" godot --path game \
##     --resolution 1920x1080 --rendering-driver opengl3 --script "$PWD/tools/fisica-video.gd"
## Cada cena vira <pasta>/<cena>/0000.png… a 60 quadros por segundo (dois passos
## da simulação por quadro), na grade nativa de 960×540 do mundo. As entradas
## são roteiros fixos, então a mesma cena se repete igual em qualquer versão.
const Game := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const DT := 1.0 / 120
var output := OS.get_environment("TLA_VIDEO")
var game: Game
var frame := 0
var scene_dir := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless":
		printerr("Defina TLA_VIDEO e use um display gráfico.")
		quit(2)
		return
	game = Game.new()
	root.add_child(game)
	game.set_process_input(false)
	game.set_physics_process(false)
	game.set_process(false)
	game.menu.prefs = game.Preferences.DEFAULTS.duplicate()
	game.menu.prefs.music = 0
	game.menu.prefs.sfx = 0
	game._apply_preferences(false)
	if OS.get_environment("TLA_CENAS") == "longo":
		await _long_shot()
	else:
		await _walk()
		await _dodge()
		await _short_shot()
		await _gap_shot()
		await _stick()
		await _long_shot()
	game.free()
	await create_timer(.3).timeout
	quit(0)


## Começa uma partida de dois arqueiros sem bots e pula a contagem.
func _begin(name: String, map: String, me: Vector2, other: Vector2) -> Dictionary:
	scene_dir = output.path_join(name)
	DirAccess.make_dir_recursive_absolute(scene_dir)
	frame = 0
	var config := game.menu.DEFAULT_MATCH.duplicate(true)
	config.merge({"map": map, "mode": "versus", "humans": 2, "bots": 0, "seed": 5, "target": 7,
			"characters": ["mizu", "storm"]}, true)
	game._start(config)
	# Sem pausa automática quando o Xvfb tira o foco da janela.
	game._demo = true
	while game.state.phase == "countdown":
		game.arena.step([{}, {}])
	var f: Dictionary = game.state.fighters[0]
	f.pos = me - Vector2(0, Rules.HALF.y)
	f.invuln = 0.0
	f.ammo = ["normal", "normal", "normal", "normal", "normal", "normal"]
	var o: Dictionary = game.state.fighters[1]
	o.pos = other - Vector2(0, Rules.HALF.y)
	o.invuln = 0.0
	game.effects.reset(game.state.map)
	return f


## Avança a simulação com a entrada dada por `ticks` passos, gravando um
## quadro a cada dois passos.
func _play(input: Dictionary, ticks := 2) -> void:
	for i in ticks:
		game.arena.step([input, {}])
		game._consume(game.arena.events)
		if i % 2 == 1 or ticks == 1:
			await _capture()


func _capture() -> void:
	# O Xvfb às vezes tira o foco da janela e o jogo abre a pausa sozinho.
	if game.menu.visible:
		game.menu.hide()
	game._process(1.0 / 60.0)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.resize(960, 540, Image.INTERPOLATE_NEAREST)
	image.save_png(scene_dir.path_join("%04d.png" % frame))
	frame += 1


func _idle(ticks: int) -> void:
	await _play({}, ticks)


## Correr, parar, toques curtos e inverter a direção em velocidade máxima.
func _walk() -> void:
	_begin("correr", "totem", Vector2(560, 800), Vector2(1450, 300))
	await _idle(20)
	await _play({"move": Vector2.RIGHT}, 50)
	await _idle(30)
	for i in 4:
		await _play({"move": Vector2.LEFT}, 4)
		await _idle(16)
	for i in 4:
		await _play({"move": Vector2.RIGHT}, 4)
		await _idle(16)
	await _play({"move": Vector2.LEFT}, 40)
	await _play({"move": Vector2.RIGHT}, 40)
	await _play({"move": Vector2.LEFT}, 40)
	await _idle(40)


## Esquiva para a direita e para a esquerda a partir da mesma marca, duas vezes.
func _dodge() -> void:
	var f := _begin("esquiva", "totem", Vector2(800, 800), Vector2(1450, 300))
	await _idle(20)
	for side: float in [1.0, -1.0, 1.0, -1.0]:
		f.pos.x = 800.0
		f.vel = Vector2.ZERO
		f.dash_cd = 0.0
		await _idle(14)
		await _play({"dash": true, "move": Vector2(side, 0)}, 1)
		await _idle(56)
		await _play({"move": Vector2(-side, 0)}, 12)
		await _idle(20)


## Tiros curtos: no chão perto, no teto logo acima e em diagonal na plataforma.
func _short_shot() -> void:
	_begin("tiro-curto", "moss", Vector2(380, 800), Vector2(1500, 800))
	await _idle(16)
	for aim: Vector2 in [Vector2(1, 0.55), Vector2(-0.35, -1), Vector2(0.4, -1)]:
		await _play({"shoot": true, "aim": aim.normalized()}, 1)
		await _idle(40)
	await _idle(30)


## Tiro reto atravessando o vão do meio de moss até a face do piso do outro lado.
func _gap_shot() -> void:
	_begin("tiro-vao", "moss", Vector2(60, 800), Vector2(1500, 300))
	await _idle(16)
	await _play({"shoot": true, "aim": Vector2.RIGHT}, 1)
	await _idle(110)
	await _play({"shoot": true, "aim": Vector2(1, -0.12).normalized()}, 1)
	await _idle(110)


## Flechas cravando em parede, chão e teto em ângulos diferentes, uma ao lado
## da outra, e o arqueiro passando por elas no fim.
func _stick() -> void:
	var f := _begin("cravadas", "moss", Vector2(380, 800), Vector2(1500, 300))
	await _idle(16)
	for aim: Vector2 in [Vector2(1, 0.32), Vector2(1, 0.45), Vector2(1, 0.03), Vector2(-0.2, -1),
			Vector2(-0.55, -1), Vector2(0.75, -1)]:
		await _play({"shoot": true, "aim": aim.normalized()}, 1)
		await _idle(Rules.HEROES.mizu.shot + 22)
	# Long enough for the last arrow to sway all the way down to rest.
	await _idle(120)
	f.ammo = ["normal", "normal", "normal", "normal", "normal", "normal"]
	await _play({"move": Vector2.RIGHT}, 26)
	await _idle(120)


## Tiro reto e longo num mapa aberto, atravessando a passagem lateral.
func _long_shot() -> void:
	_begin("tiro-longo", "canopy", Vector2(1550, 350 + Rules.HALF.y), Vector2(800, 50 + Rules.HALF.y))
	await _idle(40)
	await _play({"shoot": true, "aim": Vector2.RIGHT}, 1)
	await _idle(Rules.HEROES.mizu.shot + 200)
	# Diagonal para cima, do chão, para ver a subida reta e a queda.
	_begin("tiro-diagonal", "canopy", Vector2(1500, 468 + Rules.HALF.y), Vector2(1300, 100 + Rules.HALF.y))
	game.state.fighters[1].invuln = 99.0
	await _idle(40)
	await _play({"shoot": true, "aim": Vector2(-cos(PI / 6), -sin(PI / 6))}, 1)
	await _idle(Rules.HEROES.mizu.shot + 200)
