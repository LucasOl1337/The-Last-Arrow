extends SceneTree

# Two independent ENet endpoints, both bound exclusively to loopback.
const Duel = preload("res://net/duel.gd")
const Arena = preload("res://sim/arena.gd")
const Protocol = preload("res://net/protocol.gd")
const LOCAL := "127.0.0.1"

var server := Duel.new()
var guest := Duel.new()
var starts: Array = []
var joins: Array = []
var endings: Array = []
var frames: Array = []
var effects: Array = []
var failures := 0
var checks := 0


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func _pump(n: int = 6) -> void:
	for j in n:
		guest.poll()
		server.poll()
		OS.delay_usec(200)


func _initialize() -> void:
	var addresses := ["127.0.0.1", "10.0.5.2", "100.127.12.1", "100.64.11.4", "100.128.10.2", "169.254.0.1",
			"10.0.5.2", "::1", "172.32.0.3", "172.16.0.8", "192.168.100.2", "10.0.0.512"]
	_check(Duel.room_ips(addresses) == PackedStringArray(["10.0.5.2", "172.16.0.8", "192.168.100.2", "100.127.12.1", "100.64.11.4"]),
			"Endereços locais e privados válidos, sem repetição")
	_check(Duel.room_ips(addresses, "100.66.10.1")[0] == "100.127.12.1", "Rede do par aparece primeiro")
	server.started.connect(func(cfg: Dictionary): starts.append(cfg))
	guest.started.connect(func(cfg: Dictionary): joins.append(cfg))
	server.ended.connect(func(why: String): endings.append(["server", why]))
	guest.ended.connect(func(why: String): endings.append(["guest", why]))
	guest.received.connect(func(state: Dictionary, events: Array):
		frames.append(state)
		effects.append_array(events)
	)
	var config := {"characters": ["storm", "mizu"], "map": "roots", "mode": "last",
		"target": 3, "difficulty": "hard", "seed": 88, "humans": 1, "bots": 3, "local_only": "omit"}
	_check(guest.join("localhost") == ERR_INVALID_PARAMETER, "Endereço deve ser IPv4 numérico")
	_check(guest.join("300.0.2.1") == ERR_INVALID_PARAMETER, "IPv4 inválido")
	_check(server.host({"map": "inexistente"}, LOCAL) == ERR_INVALID_PARAMETER, "Mapa inválido")
	_check(server.host(config, LOCAL) == OK, "Abrir sala em loopback")
	_check(server.host(config, LOCAL) == ERR_ALREADY_IN_USE, "Não abrir duas vezes")
	_check(guest.join(LOCAL) == OK, "Entrar em loopback")
	for attempt in 200:
		_pump(1)
		if joins.size() > 0:
			break
	_check(starts.size() == 1 and joins == starts, "Início confirmado nos dois pares")
	if starts.size() == 1 and joins.size() == 1:
		_inputs()
		_match()
		_rematch()
		_disconnect()
	guest.close()
	server.close()
	print("Duelo LAN: %d verificações, %d falhas, %d snapshots." % [checks, failures, frames.size()])
	quit(1 if failures else 0)


func _inputs() -> void:
	var cfg: Dictionary = joins[0]
	_check(cfg.map == "roots" and cfg.mode == "last" and cfg.target == 3 and cfg.seed == 88, "Regras da sala")
	_check(cfg.humans == 2 and cfg.bots == 0 and not cfg.has("local_only"), "Somente regras do duelo")
	_check(cfg.characters[0] == "storm" and cfg.characters[1] == "mizu", "Personagens escolhidos")
	guest.send_input({"move": Vector2.LEFT, "aim": Vector2(0.6, -0.8), "shoot": true,
		"shoot_held": true, "score": 99, "pos": Vector2.ZERO})
	guest.send_input({"dash": true, "shoot_held": true})
	guest.send_input({"jump": true, "jump_held": true})
	_pump()
	var first := server.remote_input()
	var second := server.remote_input()
	var third := server.remote_input()
	var fourth := server.remote_input()
	_check(first.get("shoot", false) and first.get("shoot_held", false) and first.get("move") == Vector2.LEFT, "Saque preservado")
	_check(first.get("aim") == Vector2(0.6, -0.8) and not first.has("score") and not first.has("pos"), "Só controle, sem estado do visitante")
	_check(second.get("dash", false) and not second.get("shoot", true), "Esquiva entre pacotes")
	_check(third.get("jump", false) and not third.get("shoot_held", true), "Soltar tiro e pular")
	_check(not fourth.get("jump", true) and fourth.get("jump_held", false), "Sem repetir a borda")
	var codec := Protocol.new()
	_check(not server._receive(codec.encode(Protocol.START, 1, cfg)), "Visitante não define regras")
	_check(not guest._receive(codec.encode(Protocol.INPUT, 1, {})), "Anfitrião não atribui entradas locais")
	server._input_at = Time.get_ticks_msec() - Duel.STALE_INPUT_MS - 1
	_check(server.remote_input() == {"cancel": true}, "Interrupção neutraliza o último comando")
	guest.send_input({"shoot": true, "shoot_held": true})
	guest.send_input({"cancel": true})
	_pump()
	_check(server.remote_input().get("cancel", false), "Pausa cancela o saque")
	server.vote_rematch()
	guest.vote_rematch()
	_pump()
	_check(starts.size() == 1 and joins.size() == 1, "Sem revanche durante o duelo")


func _match() -> void:
	var arena := Arena.new()
	arena.setup(starts[0])
	# Move the fighters together once per round to isolate a clean melee hit.
	# Only the host runs simulation, scoring, transitions and victory.
	var struck := 0
	var expected := 0
	for tick in 2400:
		var fighters: Array = arena.state.fighters
		var command := {}
		if arena.state.phase == "playing" and arena.state.round > struck and fighters[0].invuln <= 0.0:
			struck += 1
			fighters[1].pos = fighters[0].pos + Vector2.RIGHT * 45.0
			command = {"melee": true, "aim": Vector2.LEFT}
		guest.send_input(command)
		server.poll()
		arena.step([{}, server.remote_input()])
		server.publish(arena.state, arena.events)
		guest.poll()
		if arena.state.tick % 4 == 0 or arena.state.phase == "matchover":
			expected += 1
		if arena.state.phase == "matchover" or not endings.is_empty():
			break
	_pump()
	_check(endings.is_empty(), "Transporte ativo durante a partida")
	_check(arena.state.phase == "matchover" and arena.state.winner == 1, "P2 vence por golpes remotos")
	_check(frames.size() == expected, "30 Hz para 120 ticks/s e quadro final imediato")
	if frames.is_empty():
		return
	var last: Dictionary = frames.back()
	_check(last.tick == arena.state.tick and last.phase == "matchover" and last.winner == 1, "Resultado final sincronizado")
	_check(last.fighters[1].score == 3 and last.fighters[1].kills == 3 and last.fighters[1].hero == "mizu", "Placar do visitante")
	_check(last.platforms == arena.state.platforms and last.map == arena.state.map, "Geometria da arena")
	var kinds := effects.map(func(e: Dictionary): return e.type)
	_check(kinds.count("kill") == 3 and kinds.count("melee") == 3 and kinds.count("victory") == 1, "Efeitos intermediários e finais únicos")
	server.publish(arena.state, arena.events)
	_pump()
	_check(frames.size() == expected, "Fim idempotente")


func _rematch() -> void:
	guest.vote_rematch()
	guest.vote_rematch()
	_pump()
	_check(joins.size() == 1, "Revanche exige ambos, mesmo com voto repetido")
	server.vote_rematch()
	_pump()
	_check(joins.size() == 2 and starts == joins, "Ambos na revanche")
	if joins.size() > 1:
		_check(joins[1].seed != joins[0].seed and joins[1].map == joins[0].map, "Mesma arena, nova semente")
		_check(not server.remote_input().get("melee", false), "Sem comando antigo")
		var arena := Arena.new()
		arena.setup(joins[1])
		for tick in 4:
			arena.step([{}, {}])
			server.publish(arena.state, arena.events)
		_pump()
		_check(not frames.is_empty() and frames.back().tick == 4 and frames.back().fighters[1].score == 0, "Recomeça do zero")
		var stale := Protocol.new().encode(Protocol.INPUT, 1, {"dash": true})
		_check(server._receive(stale) and not server.remote_input().get("dash", false), "Ignorar pacotes da partida anterior")
		# Final off the regular cadence must arrive before voting, whichever peer votes first.
		arena.state.tick = 5
		arena.state.phase = "matchover"
		arena.state.winner = 0
		arena.state.fighters[0].score = 3
		server.publish(arena.state, [{"type": "victory", "pos": Vector2(800, 450), "actor": 0}])
		server.vote_rematch()
		_pump()
		_check(frames.back().tick == 5 and joins.size() == 2, "Anfitrião espera o outro voto")
		guest.vote_rematch()
		_pump()
		_check(joins.size() == 3 and starts == joins, "Convidado confirma a revanche")


func _disconnect() -> void:
	guest.close()
	_pump()
	_check(endings.size() == 1 and endings[0][0] == "server", "Saída do visitante notifica o anfitrião")
	_check(server.host({}, LOCAL) == OK and guest.join(LOCAL) == OK, "Reabrir a mesma porta")
	_pump(20)
	server.close()
	_pump()
	_check(endings.size() == 2 and endings[1][0] == "guest", "Saída do anfitrião notifica o visitante")
	_check(guest.join(LOCAL) == OK, "Abrir tentativa de conexão")
	guest.close()
	guest.poll()
	_check(endings.size() == 2, "Cancelar antes da resposta é silencioso")
