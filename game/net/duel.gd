extends RefCounted

## Two peers, one authoritative arena. Call poll() even while a local menu
## covers the match. Only host() opens a listening room.
const Protocol = preload("res://net/protocol.gd")
const Maps = preload("res://sim/maps.gd")
const Gimmicks = preload("res://sim/gimmicks.gd")
const PORT := 27947
const PEER_FILE := "user://duelo.cfg"
const CONNECT_MS := 8000
const STALE_INPUT_MS := 300
const MAX_BURST := 64
const EDGES := ["jump", "shoot", "dash", "melee", "ult"]

signal started(config: Dictionary)
signal received(state: Dictionary, events: Array)
signal ended(reason: String)

var _socket: ENetConnection
var _other: ENetPacketPeer
var _codec := Protocol.new()
var _hosting := false
var _config: Dictionary = {}
## Collision rectangles of each layout and set of broken cracks seen so far.
var _platforms := {}
var _match_id := 0
var _joining_at := 0
var _budget := MAX_BURST
var _finished := false
var _local_vote := false
var _remote_vote := false
var _events: Array = []
var _tick := -1
var _last_sent: Dictionary = {}
var _skip := false
var _input_at := 0
var _held: Dictionary = {}
var _pending: Array[Dictionary] = []


func host(config: Dictionary, bind_ip: String = "*") -> Error:
	if _socket != null:
		return ERR_ALREADY_IN_USE
	var room := Protocol.config(config)
	if room.is_empty() or (bind_ip != "*" and not _ipv4(bind_ip)):
		return ERR_INVALID_PARAMETER
	var socket := ENetConnection.new()
	var error := socket.create_host_bound(bind_ip, PORT, 1, 1)
	if error != OK:
		return error
	_socket = socket
	_hosting = true
	_config = room
	return OK


func join(ip: String) -> Error:
	if _socket != null:
		return ERR_ALREADY_IN_USE
	ip = ip.strip_edges()
	if not _ipv4(ip):
		return ERR_INVALID_PARAMETER
	var socket := ENetConnection.new()
	var address := "127.0.0.1" if ip.begins_with("127.") else "*"
	var error := socket.create_host_bound(address, 0, 1, 1)
	if error != OK:
		return error
	socket.refuse_new_connections(true)
	var peer := socket.connect_to_host(ip, PORT, 1, Protocol.VERSION)
	if peer == null:
		socket.destroy()
		return ERR_CANT_CONNECT
	_other = peer
	_socket = socket
	_joining_at = Time.get_ticks_msec()
	return OK


static func _ipv4(ip: String) -> bool:
	var parts := ip.split(".")
	if parts.size() != 4 or not ip.is_valid_ip_address():
		return false
	for octet in parts:
		if str(octet.to_int()) != octet:
			return false
	return parts[0].to_int() > 0 and parts[0].to_int() < 224


# An optional local pairing is only a suggestion in the IP field. It never
# starts a connection and never travels in the pack, replays or wire format.
static func preferred_peer() -> String:
	var config := ConfigFile.new()
	if config.load(PEER_FILE) != OK:
		return ""
	var ip: String = str(config.get_value("rede", "par", "")).strip_edges()
	return ip if not room_ips([ip]).is_empty() else ""


static func room_ips(addresses: Array, peer := "") -> PackedStringArray:
	var lan := PackedStringArray()
	var shared := PackedStringArray()
	for ip: String in addresses:
		if not _ipv4(ip) or lan.has(ip) or shared.has(ip):
			continue
		var second := ip.get_slice(".", 1).to_int()
		if ip.begins_with("10.") or ip.begins_with("192.168.") or (ip.begins_with("172.") and second in range(16, 32)):
			lan.append(ip)
		elif ip.begins_with("100.") and second in range(64, 128):
			# Virtual networks such as Tailscale can use the shared address space.
			shared.append(ip)
	if peer.begins_with("100."):
		return shared + lan
	return lan + shared


func close() -> void:
	if _other != null and _other.is_active():
		_other.peer_disconnect_now()
	_other = null
	if _socket != null:
		_socket.destroy()
	_socket = null
	_hosting = false
	_match_id = 0
	_budget = MAX_BURST
	_config.clear()
	_platforms.clear()
	_reset_match()


func _end(reason: String) -> void:
	close()
	ended.emit(reason)


func poll() -> void:
	if _socket == null:
		return
	if not _hosting and _match_id == 0 and Time.get_ticks_msec() - _joining_at > CONNECT_MS:
		_end("A sala não respondeu. Confira o IP e a rede local.")
		return
	# Allow short bursts from several physics ticks, bounded at 240 packets/s
	# sustained at the game's fixed 120 Hz. No packet work after a signal closes us.
	_budget = mini(MAX_BURST, _budget + 2)
	var socket := _socket
	while socket == _socket:
		var event := socket.service(0)
		match event[0]:
			ENetConnection.EVENT_NONE:
				return
			ENetConnection.EVENT_CONNECT:
				var peer: ENetPacketPeer = event[1]
				if _hosting:
					if _other != null or event[2] != Protocol.VERSION:
						peer.peer_disconnect_now()
						continue
					_other = peer
					_socket.refuse_new_connections(true)
				peer.set_timeout(16, 2000, 6500)
				if _hosting:
					_begin()
			ENetConnection.EVENT_DISCONNECT:
				_end("O outro jogador saiu." if _match_id else "Não foi possível entrar na sala.")
			ENetConnection.EVENT_RECEIVE:
				_budget -= 1
				if _budget < 0 or event[1] != _other or not _receive(_other.get_packet()):
					_end("A conexão foi encerrada. Confiram a versão do jogo.")
			_:
				_end("Não foi possível manter a conexão local.")


func _send(kind: int, payload: Dictionary, reliable: bool) -> void:
	var data := _codec.encode(kind, _match_id, payload)
	var flags := ENetPacketPeer.FLAG_RELIABLE if reliable else 0
	if data.is_empty() or _other.send(0, data, flags) != OK:
		_end("Não foi possível enviar os dados do duelo.")
		return
	_socket.flush()


func _reset_match() -> void:
	_tick = -1
	_finished = false
	_local_vote = false
	_remote_vote = false
	_events.clear()
	_last_sent.clear()
	_skip = false
	_held.clear()
	_pending.clear()
	_input_at = 0


func _begin() -> void:
	_reset_match()
	if _match_id > 0:
		_config.seed = (_config.seed + 1) & 0xffffffff
	_match_id += 1
	_send(Protocol.START, _config, true)
	if _socket != null:
		started.emit(_config.duplicate(true))


func _receive(data: PackedByteArray) -> bool:
	if data.is_empty():
		return false
	# A guest can only send button frames or vote. Never parse a guest as a host.
	if _hosting:
		if data.size() > Protocol.INPUT_BYTES or data[0] not in [Protocol.INPUT, Protocol.REMATCH]:
			return false
	elif data[0] not in [Protocol.START, Protocol.SNAPSHOT]:
		return false
	var packet := _codec.decode(data)
	if packet.is_empty():
		return false
	if packet.kind == Protocol.START:
		if packet.match_id != _match_id + 1 or (_match_id > 0 and not (_finished and _local_vote)):
			return false
		_reset_match()
		_match_id = packet.match_id
		_config = packet.config
		_platforms.clear()
		started.emit(_config.duplicate(true))
		return true
	if packet.match_id != _match_id:
		return packet.match_id < _match_id
	match packet.kind:
		Protocol.INPUT:
			if not _finished:
				_accept_input(packet.input)
		Protocol.REMATCH:
			if not _finished:
				return false
			_remote_vote = true
			if _local_vote:
				_begin()
		Protocol.SNAPSHOT:
			var s: Dictionary = packet.state
			if s.tick <= _tick:
				return true
			# The host deals each layout from the arena both sides agreed on.
			if _finished or s.level not in Maps.levels(_config.map):
				return false
			_tick = s.tick
			_finished = s.phase == "matchover"
			# The host selects the arena once and deals the layout of each round.
			# Geometry and identities are local.
			s["map"] = _config.map
			s["mode"] = _config.mode
			s["target"] = _config.target
			s["platforms"] = _geometry(s.level, s.broken, s.round)
			for i in 2:
				s.fighters[i]["hero"] = _config.characters[i]
			received.emit(s, packet.events)
	return true


func _geometry(level: String, broken: int, round_num: int = 1) -> Array:
	if _config.get("map", "") in Maps.PROCEDURAL_ARENAS:
		var pkey := "proc:%d:%d:%d" % [int(_config.get("seed", 1)), round_num, broken]
		if not _platforms.has(pkey):
			var tmp_map := Maps.new(level)
			var tmp_gim := Gimmicks.new(tmp_map, [])
			tmp_gim.generate_cataclysm(int(_config.get("seed", 1)), round_num)
			for i in tmp_map.fragile.size():
				if broken & (1 << i):
					var c: Vector2i = tmp_map.fragile[i]
					tmp_map.cells[c.y * Maps.COLS + c.x] = 0
			tmp_map.broken = broken
			tmp_map._index()
			_platforms[pkey] = tmp_map.blocks.duplicate()
		return _platforms[pkey].duplicate()
	var key := "%s:%d" % [level, broken]
	if not _platforms.has(key):
		_platforms[key] = Maps.platforms(level, broken)
	return _platforms[key].duplicate()


static func _transition(intent: Dictionary, previous: Dictionary) -> bool:
	for key in EDGES:
		if intent.get(key, false):
			return true
	for key in ["jump_held", "shoot_held", "cancel"]:
		if intent.get(key, false) != previous.get(key, false):
			return true
	return false


# A single ordered ENet channel keeps press/release transitions in sequence.
# Movement and aim refresh at 60 Hz. Discrete actions are sent immediately.
func send_input(intent: Dictionary) -> void:
	if _hosting or _match_id == 0 or _finished:
		return
	var reliable := _last_sent.is_empty() or _transition(intent, _last_sent)
	_skip = not _skip
	if _skip and not reliable:
		return
	_last_sent = {"shoot_held": intent.get("shoot_held", false),
			"jump_held": intent.get("jump_held", false), "cancel": intent.get("cancel", false)}
	_send(Protocol.INPUT, intent, reliable)


func _accept_input(intent: Dictionary) -> void:
	_input_at = Time.get_ticks_msec()
	if intent.cancel:
		_pending.clear()
		_held = {"cancel": true}
		return
	if _transition(intent, _held):
		# Only action transitions queue up. Never replay stale movement or
		# multiply a one-tick command when several host ticks run in one frame.
		if _pending.size() >= 24:
			_pending.clear()
			_held = {"cancel": true}
			return
		_pending.append(intent)
	_held = intent.duplicate()
	for key in EDGES:
		_held[key] = false


func remote_input() -> Dictionary:
	if not _hosting or _match_id == 0 or _finished:
		return {}
	if Time.get_ticks_msec() - _input_at > STALE_INPUT_MS:
		_pending.clear()
		_held = {"cancel": true}
	return _pending.pop_front() if not _pending.is_empty() else _held.duplicate()


func publish(state: Dictionary, events: Array) -> void:
	if not _hosting or _match_id == 0 or _finished or state.tick <= _tick:
		return
	_tick = state.tick
	_events.append_array(events)
	_finished = state.phase == "matchover"
	if not _finished and _tick % 4 != 0:
		return
	_send(Protocol.SNAPSHOT, {"state": state, "events": _events}, _finished or not _events.is_empty())
	_events.clear()


func vote_rematch() -> void:
	if not _finished or _local_vote:
		return
	_local_vote = true
	if not _hosting:
		_send(Protocol.REMATCH, {}, true)
	elif _remote_vote:
		_begin()
