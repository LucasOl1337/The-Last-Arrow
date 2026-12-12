extends SceneTree

const Replay := preload("res://render/replay.gd")
const Rules := preload("res://sim/rules.gd")
var checks := 0
var failures := 0


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)


func _state() -> Dictionary:
	return {"phase":"playing", "round":1, "tick":0,
		"fighters":[{"id":0, "alive":true, "action":"fall", "anim":0.0,
			"pos":Vector2(1597, 897), "ammo":["bolt"]}],
		"arrows":[{"id":5, "pos":Vector2(1599, 0), "angle":PI - .01}]}


func _initialize() -> void:
	_edges()
	_highlight()
	print("Reprise: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _edges() -> void:
	var a := _state()
	var b := a.duplicate(true)
	b.fighters[0].pos = Vector2(5, 3)
	b.fighters[0].anim = .1
	b.arrows[0].pos = Vector2(3, 0)
	b.arrows[0].angle = -PI + .01
	var mid := Replay.blend(a, b, .5)
	_check(mid.fighters[0].pos.is_equal_approx(Vector2(1, 0)), "Travessia de duas bordas")
	_check(is_equal_approx(mid.fighters[0].anim, .05), "Interpolação da pose")
	_check(mid.arrows[0].pos.is_equal_approx(Vector2(1, 0)), "Flecha pela menor distância")
	_check(is_equal_approx(absf(mid.arrows[0].angle), PI), "Giro pela menor distância")
	_check(a == _state(), "Interpolação não muda a origem")
	b.fighters[0].alive = false
	b.arrows.clear()
	var remote := Replay.blend(a, b, .2, true)
	_check(remote.arrows.is_empty(), "A rede não ressuscita flechas")
	_check(not remote.fighters[0].alive and remote.fighters[0].pos == Vector2(5, 3),
		"Não transportar arqueiro até o novo ponto ao renascer ou morrer")
	_check(Replay.blend(a, b, .8).fighters[0].alive, "Preservar o instante exato do impacto")
	b.round = 2
	_check(Replay.blend(a, b, .1) == b, "Não misturar rodadas")


func _highlight() -> void:
	var replay := Replay.new()
	var world := _state()
	_check(not replay.available() and replay.advance(0).finished, "Sem lance antes de um abate")
	var effect := {"type":"shoot", "actor":0}
	for tick in 901:
		world.tick = tick
		var events := []
		if tick == 503:
			events = [effect]
		if tick == 511:
			events = [{"type":"kill"}, {"type":"victory"}]
		if tick == 512:
			world.fighters[0].ammo.clear()
			effect.actor = 2
		replay.record(world, events)
	_check(replay.available(), "Manter o abate quando o relógio continua")
	_check(replay.duration() <= Replay.WINDOW * Rules.DT / Replay.RATE + Replay.HOLD,
		"Janela limitada a dois segundos e meio de origem")
	var first := replay.advance(0)
	_check(first.state.tick >= 211 and first.state.tick < 215, "Primeiro quadro dentro da janela")
	var collected := []
	var frame := first
	while not frame.finished:
		frame = replay.advance(.013)
		collected.append_array(frame.events)
	_check(frame.state.tick == 511, "Último quadro tem o impacto ocorrido entre amostras")
	_check(frame.state.fighters[0].ammo == ["bolt"], "Munição congelada no instante do lance")
	_check(collected == [{"type":"shoot", "actor":0}, {"type":"kill"}], "Eventos uma vez, sem som de vitória")
	_check(replay.advance(1).events.is_empty(), "Fim não repete efeito")
	replay.start()
	_check(replay.advance(replay.duration()).events == collected, "Rever o mesmo lance")
	world.round = 2
	world.tick += 1
	world.phase = "countdown"
	replay.record(world, [])
	world.phase = "playing"
	world.tick += 1
	replay.record(world, [])
	world.tick += 1
	replay.record(world, [{"type":"kill"}])
	replay.start()
	_check(replay.advance(0).state.tick == world.tick - 1, "Reprise da rodada nova não inclui a anterior")
	replay.reset()
	_check(not replay.available() and replay.duration() == 0, "Revanche limpa o histórico")
