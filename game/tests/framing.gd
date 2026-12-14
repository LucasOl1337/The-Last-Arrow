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
	# The pixel grid has no zoom: every request keeps the whole arena at scale 1.
	var camera := Framing.new()
	var players := [{"alive":true, "pos":Vector2.ZERO}, {"alive":true, "pos":SCREEN * .5}]
	var state := {"phase":"playing", "fighters":players}
	for close in [false, true]:
		for slot in [0, 1]:
			for pos in [Vector2(15, 14), Vector2(780, 407), Vector2(1595, 894)]:
				players[slot].pos = pos
				_check(camera.follow(state, slot, close, true, Rules.DT) == Transform2D.IDENTITY,
						"Arena inteira em escala 1")
				_check(camera.view == Transform2D.IDENTITY, "HUD recebe a mesma visão")
	for at in [Vector2(13, 765), Vector2(735, 520), Vector2(1358, 252)]:
		_check(camera.to_world(at) == at, "Mira do mouse sem conversão")
	camera.reset()
	_check(camera.to_world(Vector2.ONE) == Vector2.ONE, "Sem desvio após trocar de partida")
	print("Câmera: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)
