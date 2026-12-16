extends SceneTree

## Use real maps and the same held direction + crouch that Players sends over LAN.
const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const Players := preload("res://controls/players.gd")
const R := preload("res://sim/rules.gd")
const DOWN := {"move": Vector2.DOWN, "crouch": true}
var checks := 0
var failures := 0

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FALHA: ", message)

func _initialize() -> void:
	_timing()
	_inputs()
	_edges()
	_up_and_under()
	_boxes()
	print("Plataformas e caixas: %d verificações, %d falhas." % [checks, failures])
	quit(0 if failures == 0 else 1)

func _at(feet: Vector2, level := "eclipse_1", hero := "knight") -> Arena:
	var sim := Arena.new()
	sim.setup({"map": level, "humans": 1, "bots": 0, "characters": [hero]})
	for tick in R.COUNTDOWN:
		sim.step([])
	sim._spawn(sim.state.fighters[0], feet)
	return sim

func _feet(f: Dictionary) -> float:
	return f.pos.y + f.half.y

func _double(sim: Arena, second := DOWN) -> void:
	sim.step([DOWN])
	sim.step([{}])
	sim.step([second])

func _timing() -> void:
	var sim := _at(Vector2(800, 300))
	var f: Dictionary = sim.state.fighters[0]
	for i in R.HZ / 2:
		sim.step([DOWN])
	_check(f.grounded and f.half == R.LOW and f.action == "crouch" and _feet(f) == 300, "Segurar só agacha")
	sim.step([])
	_check(f.half == R.HALF and _feet(f) == 300, "Soltar levanta sem deslocar os pés")
	sim.step([DOWN])
	_check(f.grounded and f.half == R.LOW, "Toques distantes não descem")
	for i in 10:
		sim.step([])
	sim.step([DOWN])
	_check(not f.grounded and _feet(f) > 300 and f.action == "fall", "Segundo toque desce imediatamente")
	sim.step([{"jump": true}])
	_check(f.vel.y > 0, "Descida voluntária não guarda salto de borda")
	for i in 90:
		sim.step([])
	_check(f.grounded and _feet(f) == 800, "Soltar cedo não recaptura os pés; pousa no próximo chão")
	# A second thin ledge catches a held descent and requires two fresh presses.
	sim = _at(Vector2(800, 100), "eclipse_3", "mizu")
	f = sim.state.fighters[0]
	_double(sim)
	for i in 55:
		sim.step([DOWN])
	_check(f.grounded and _feet(f) == 400, "Não atravessa duas passarelas de uma vez")
	sim.step([])
	sim.step([DOWN])
	_check(f.grounded, "Manter para baixo no pouso não vale como primeiro toque")

func _inputs() -> void:
	for pad in [false, true]:
		var sim := _at(Vector2(800, 300))
		var players := Players.new()
		players.setup(1, "classic", -1, false, "classic", [13] if pad else [])
		players.reset() # Same first sample as after a Dev level switch.
		for pressed in [true, false, true]:
			if pad:
				var stick := InputEventJoypadMotion.new()
				stick.device = 13
				stick.axis = JOY_AXIS_LEFT_Y
				stick.axis_value = 1.0 if pressed else 0.0
				players.handle_event(stick)
			else:
				var key := InputEventKey.new()
				key.physical_keycode = KEY_S
				key.pressed = pressed
				players.handle_event(key)
			for i in 8:
				sim.step(players.sample(sim.state.fighters, Vector2.INF))
		_check(not sim.state.fighters[0].grounded, "Dois toques após troca de fase: " + ("analógico" if pad else "teclado"))

func _edges() -> void:
	# The bridge runs from 600 to 1000. A sliver of stone underfoot must still support us.
	for x in [525, 616, 984]:
		var sim := _at(Vector2(x, 300))
		_double(sim)
		var f: Dictionary = sim.state.fighters[0]
		_check(f.grounded and _feet(f) == 300 and f.half == R.LOW, "Pedra sob os pés em x=%d" % x)
	for x in [617, 983]:
		var sim := _at(Vector2(x, 300))
		var f: Dictionary = sim.state.fighters[0]
		var diagonal := {"move": Vector2(-1 if x < 800 else 1, 1), "crouch": true}
		_double(sim, diagonal)
		var free := true
		for i in 25:
			free = free and not sim._map.blocked(f.pos, f.half) and not f.grounded
			sim.step([diagonal])
		_check(free and _feet(f) > 400, "Desce rente à quina sem prender em x=%d" % x)
	for x in [87, 363]:
		var sim := _at(Vector2(x, 450))
		_double(sim)
		_check(not sim.state.fighters[0].grounded, "Apoio só na ponta livre em x=%d" % x)

func _up_and_under() -> void:
	var sim := _at(Vector2(800, 450))
	var f: Dictionary = sim.state.fighters[0]
	f.grounded = false
	f.vel.y = -R.HEROES.knight.jump
	var rose := false
	for i in 90:
		sim.step([{"jump_held": true}])
		rose = rose or _feet(f) < 300
	_check(rose and f.grounded and _feet(f) == 300, "Sobe por baixo e pousa por cima")
	sim._spawn(f, Vector2(720, 350))
	f.grounded = false
	for i in R.DASH:
		sim.step([{"move": Vector2.RIGHT, "dash": i == 0}])
	_check(f.pos.x > 900 and _feet(f) == 350 and not f.grounded, "Esquiva horizontal cruza por baixo")

func _boxes() -> void:
	for hero in ["knight", "mizu", "storm"]:
		var sim := _at(Vector2(390, 650), "eclipse_1", hero)
		sim.state.fighters[0].grounded = false # Jumping across the gap beside the gate.
		var front := Vector2(475, 625)
		var back := Vector2(525, 625)
		sim.step([{"melee": true, "aim": Vector2.RIGHT}])
		_check(sim._map.kind(front) == 0 and sim._map.kind(back) == Maps.BREAKABLE, hero + ": quebra a face, não a caixa encoberta no mesmo tick")
		_check(sim.state.broken != 0 and sim.state.platforms == Maps.platforms("eclipse_1", sim.state.broken), hero + ": colisões e máscara atualizadas")
		_check(sim.events.any(func(e): return e.type == "crack" and e.actor == 0 and e.pos == front), hero + ": evento de estilhaços")
	var sim := _at(Vector2(350, 650))
	sim.step([{"melee": true, "aim": Vector2.LEFT}])
	_check(sim.state.broken == 0, "Golpe de costas não quebra caixa")
	sim = _at(Vector2(350, 650))
	sim.step([{"melee": true, "aim": Vector2.RIGHT}])
	_check(sim.state.fighters[0].grounded and sim._map.kind(Vector2(475, 625)) == 0, "Varredura alcança o portão a partir da beirada")
	sim = _at(Vector2(310, 650))
	sim.step([{"melee": true, "aim": Vector2.RIGHT}])
	_check(sim.state.broken == 0, "Fora do alcance")
	sim = _at(Vector2(310, 450), "eclipse_5")
	sim.step([{"melee": true, "aim": Vector2.LEFT}])
	_check(sim._map.kind(Vector2(225, 425)) == 0 and sim._map.kind(Vector2(475, 475)) == Maps.CRACK, "Caixa do Eclipse final quebra, rachadura continua")
	sim = _at(Vector2(200, 450), "rift1", "mizu")
	sim.step([{"melee": true, "aim": Vector2.LEFT}])
	_check(sim._map.kind(Vector2(125, 425)) == Maps.BREAKABLE, "Fora do Eclipse a caixa mantém a regra original")
