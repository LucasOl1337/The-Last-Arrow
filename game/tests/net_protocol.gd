extends SceneTree

const Protocol = preload("res://net/protocol.gd")
const Arena = preload("res://sim/arena.gd")
const Rules = preload("res://sim/rules.gd")

var wire := Protocol.new()
var failures := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func _initialize() -> void:
	_validation()
	_render_frames(["mizu", "storm"], "roots", "headhunter", 86)
	_render_frames(["storm", "storm"], "falls", "last", 52)
	_render_frames(["mizu", "mizu"], "moss", "versus", 42)
	_render_frames(["mizu", "storm"], "eclipse", "versus", 77)
	_render_frames(["sol", "mizu"], "eclipse", "versus", 91)
	print("Protocolo LAN: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _validation() -> void:
	_check(Protocol.config({"characters": ["mizu", "invalid"]}).is_empty(), "Personagem inválido")
	_check(Protocol.config({"target": 6}).is_empty(), "Placar inválido")
	_check(Protocol.config({"seed": "123"}).is_empty(), "Tipo da semente")
	var room := Protocol.config({"seed": 0xffffffff, "map": "canopy"})
	var start := wire.encode(Protocol.START, 1, room)
	_check(wire.decode(start).config == room, "Configuração sem perda de precisão")
	var eclipse_room := Protocol.config({"seed": 17, "map": "eclipse"})
	_check(wire.decode(wire.encode(Protocol.START, 2, eclipse_room)).config == eclipse_room, "Cidade do Eclipse aceita em LAN")
	_check(Protocol.config({"characters": ["tsuki", "storm"]}).is_empty(), "Personagem removido recusado")
	for pair: Array in [["storm", "mizu"], ["storm", "storm"], ["mizu", "mizu"], ["sol", "mizu"], ["sol", "sol"]]:
		var duel := Protocol.config({"characters": pair})
		_check(duel.characters == pair + ["mizu", "storm"], "Vagas extras repetem o elenco")
		_check(wire.decode(wire.encode(Protocol.START, 1, duel)).config == duel, "Dupla selecionável em rede: %s" % [pair])
	var aim := wire.decode(wire.encode(Protocol.INPUT, 1, {"directional":true, "plant":true}))
	_check(aim.input.plant and aim.input.directional, "Mira direcional e base firme em rede")
	var data := wire.encode(Protocol.INPUT, 1, {"move": Vector2.LEFT, "shoot": true, "position": Vector2.ONE})
	_check(data.size() == 25 and not wire.decode(data).input.has("position"), "Entrada de tamanho fixo")
	_check(wire.decode(data.slice(0, -1)).is_empty(), "Pacote truncado")
	_check(wire.decode(data + PackedByteArray([0])).is_empty(), "Bytes extras")
	data.encode_float(9, NAN)
	_check(wire.decode(data).is_empty(), "Número não finito")
	data.encode_float(9, 1.1)
	_check(wire.decode(data).is_empty(), "Eixo fora de intervalo")
	var invalid := PackedByteArray()
	invalid.resize(Protocol.MAX_BYTES + 1)
	_check(wire.decode(invalid).is_empty(), "Pacote grande demais")
	var arena := Arena.new()
	arena.setup({"humans": 2, "bots": 0})
	var state: Dictionary = arena.state
	var body := {"state": state, "events": [{"type": "round", "pos": Vector2.ONE, "actor": 0}]}
	var valid := wire.encode(Protocol.SNAPSHOT, 1, body)
	_check(not valid.is_empty() and not wire.decode(valid).is_empty(), "Snapshot inicial válido")
	valid[valid.size() - 11] = Protocol.EVENTS.find("kill")
	_check(wire.decode(valid).is_empty(), "Um abate deve ter vítima e causa")
	body.events = [{"type": "chest_open", "actor": 1, "kind": "mizu", "pos": Vector2.ONE}]
	_check(wire.encode(Protocol.SNAPSHOT, 1, body).is_empty(), "Tesouro reconhecido pelo HUD")
	body.events = [{"type": "explosion", "actor": 1, "pos": Vector2.ONE}]
	_check(wire.encode(Protocol.SNAPSHOT, 1, body).is_empty(), "Explosão identificada para o áudio")
	body.events = [{"type": "explosion", "actor": 1, "kind": "mizu", "pos": Vector2.ONE, "radius": 64.0}]
	_check(wire.encode(Protocol.SNAPSHOT, 1, body).is_empty(), "Só bomba e Storm explodem")
	body.events[0].kind = "storm"
	var blast := wire.decode(wire.encode(Protocol.SNAPSHOT, 1, body))
	_check(not blast.is_empty() and blast.events[0].kind == "storm", "Descarga de Storm recebida")
	body.events = [{"type": "kill", "actor": -1, "target": 1, "cause": "curtain", "pos": Vector2.ONE}]
	var curtain := wire.decode(wire.encode(Protocol.SNAPSHOT, 1, body))
	_check(not curtain.is_empty() and curtain.events[0].cause == "curtain" and curtain.events[0].actor == -1,
			"Abate da cortina sem autor")
	body.events[0].cause = "arrow"
	_check(wire.encode(Protocol.SNAPSHOT, 1, body).is_empty(), "Só a cortina mata sem autor")
	body.events = []
	state.fighters[0].wall = -1
	state.fighters[1].wall = 1
	state.fighters[0].sol_wings = 4.25
	state.fighters[0].sol_glide = true
	state.fighters[0].dash_buttons = 4
	state.echoes = [
		{"pos": Vector2(400, 500), "owner": 0, "aim": Vector2.RIGHT, "delay": 4.9, "age": 0.1},
		{"pos": Vector2(600, 500), "owner": 1, "aim": Vector2.LEFT, "delay": 0.0, "age": 5.15},
	]
	var echo_snap := wire.decode(wire.encode(Protocol.SNAPSHOT, 1, body))
	_check(not echo_snap.is_empty() and echo_snap.state.fighters[0].wall == -1 and echo_snap.state.fighters[1].wall == 1
			and is_equal_approx(echo_snap.state.fighters[0].sol_wings, 4.25)
			and echo_snap.state.fighters[0].sol_glide and echo_snap.state.fighters[0].dash_buttons == 4
			and echo_snap.state.echoes.size() == 2 and is_equal_approx(echo_snap.state.echoes[0].delay, 4.9)
			and is_equal_approx(echo_snap.state.echoes[1].age, 5.15),
			"Snapshot preserva apoio na parede, asas do Sol e janela de 5 s da sombra")
	state.fighters[0].sol_wings = 0.0
	state.fighters[0].sol_glide = false
	state.fighters[0].dash_buttons = 1
	state.echoes.clear()
	state.fighters[0].wall = 0
	state.fighters[1].wall = 0
	state.fighters[1].ammo.resize(7)
	_check(wire.encode(Protocol.SNAPSHOT, 1, body).is_empty(), "Aljava acima do limite")
	state.fighters[1].ammo.clear()
	state.fighters[1].pos = Vector2(-1, 300)
	_check(wire.encode(Protocol.SNAPSHOT, 1, body).is_empty(), "Posição fora da arena")


func _render_frames(heroes: Array, arena_id: String, mode: String, seed_value: int) -> void:
	# Bots exercise the real simulation's public fields, including special
	# abilities, for a complete match. A LAN client only receives display data.
	var arena := Arena.new()
	arena.setup({"humans": 0, "bots": 2, "characters": heroes, "map": arena_id, "mode": mode,
			"difficulty": "hard", "seed": seed_value, "target": 3})
	var state: Dictionary = arena.state
	var events: Array = []
	var size := 0
	var sent := 0
	var count := 0
	var seen := {}
	while state.phase != "matchover" and state.tick < 30000:
		arena.step([])
		events.append_array(arena.events)
		if state.tick % 4 != 0 and state.phase != "matchover":
			continue
		var packet := wire.encode(Protocol.SNAPSHOT, 1, {"state": state, "events": events})
		var frame := wire.decode(packet)
		_check(not frame.is_empty() and frame.events.size() == events.size(), "Eventos no tick %d" % state.tick)
		if frame.is_empty():
			print("Falha ", state, events)
			return
		for e in frame.events:
			seen[e.type] = true
		_check(frame.state.tick == state.tick and frame.state.phase == state.phase, "Tempo do duelo")
		# The guest derives the curtain from fields it already receives.
		var reach := Rules.curtain(state.mode, state.phase, state.remaining)
		_check(absf(Rules.curtain(mode, frame.state.phase, frame.state.remaining) - reach) < 0.01,
				"Cortina igual no convidado")
		_check(frame.state.fighters[1].pos == state.fighters[1].pos and frame.state.fighters[0].ammo == state.fighters[0].ammo, "Posição e munição")
		_check(frame.state.arrows.size() == state.arrows.size() and frame.state.echoes.size() == state.echoes.size(), "Flechas e ecos")
		if not frame.state.arrows.is_empty():
			_check(not frame.state.arrows[0].has("hits") and not frame.state.arrows[0].has("last_open"), "Estado de colisão só no anfitrião")
		size = maxi(size, packet.size())
		sent += packet.size()
		count += 1
		events.clear()
	_check(state.phase == "matchover" and seen.has("victory"), "Conclusão da partida")
	print("%s: %d pacotes, média %.0f B, pico %d B, eventos %s" % [mode, count, sent / float(count), size, seen.keys()])
