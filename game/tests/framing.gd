extends SceneTree

const Framing := preload("res://render/framing.gd")
const Rules := preload("res://sim/rules.gd")
const SCREEN := Framing.SIZE
var failures := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func _initialize() -> void:
	var camera := Framing.new()
	var players := [{"alive":true, "pos":Vector2.ZERO}, {"alive":true, "pos":SCREEN * .5}]
	var state := {"phase":"playing", "fighters":players}
	var identity := Transform2D.IDENTITY
	_check(camera.follow(state, 0, false, true, Rules.DT) == identity, "Arena ampla sem deslocamento")
	var guest := camera.follow(state, 1, true, true, Rules.DT)
	_check(is_equal_approx(guest.x.x, 1.28), "Ampliação da versão web")
	_check((guest * players[1].pos).is_equal_approx(SCREEN * .5), "Câmera segue o convidado")
	for pos in [Vector2(15, 14), Vector2(30, 24), Vector2(1595, 894), Vector2(5, 883),
			Vector2(143, 24), Vector2(780, 407), Vector2(790, 415)]:
		players[0].pos = pos
		var frame := camera.follow(state, 0, true, true, Rules.DT)
		var bounds := frame * Rect2(Vector2.ZERO, SCREEN)
		_check(bounds.grow(.001).encloses(Rect2(Vector2.ZERO, SCREEN)), "Ocultar o exterior da arena")
		_check(Rect2(Vector2.ZERO, SCREEN).has_point(frame * pos), "Não perder o jogador na travessia")
		for at in [Vector2(13, 765), Vector2(735, 520), Vector2(1358, 252)]:
			var aim := camera.to_world(at)
			_check((frame * aim).distance_to(at) < .001, "Reverter o zoom do ponteiro")
	players[0].alive = false
	_check(camera.follow(state, 0, true, true, Rules.DT) == identity, "Morte devolve a visão ampla")
	players[0].alive = true
	state.phase = "roundover"
	_check(camera.follow(state, 0, true, true, Rules.DT) == identity, "Placar devolve a visão ampla")
	state.phase = "playing"
	players[0].pos = Vector2(10, 0)
	_check(camera.follow(state, 0, true, false, Rules.DT).origin == Vector2.ZERO, "Sem atraso no modo reduzido")
	players[0].pos = SCREEN - Vector2.ONE
	var right := camera.follow(state, 0, true, false, Rules.DT)
	_check((right * SCREEN).is_equal_approx(SCREEN), "Limite inferior direito")
	camera.reset()
	_check(camera.to_world(Vector2.ONE) == Vector2.ONE, "Sem desvio após trocar de partida")
	print("Câmera: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)
