extends "res://ui/palette.gd"

const Maps := preload("res://sim/maps.gd")
const Players := preload("res://controls/players.gd")
const Preferences := preload("res://ui/preferences.gd")
const DIFFICULTY := {"easy":"Fácil", "normal":"Normal", "hard":"Difícil"}
const LAYOUT_LABEL := {"mouse":"Teclado e mouse", "classic":"Clássico", "platform":"Plataforma"}
const DEFAULT_MATCH := {
	"humans": 1, "bots": 1, "characters": ["mizu", "storm", "kaze", "akane"],
	"map": "moss", "mode": "versus", "difficulty": "normal", "target": 5,
}
const PAGE_FOCUS := {
	"title": "play", "setup": "go", "settings": "layout", "guide": "back",
	"pause": "continue", "result": "again", "lan": "host", "waiting": "back",
	"confirm": "back", "credits": "back",
}
signal command(action: String)
var page := "title"
var config := DEFAULT_MATCH.duplicate(true)
var prefs := Preferences.DEFAULTS.duplicate()
var match_state: Dictionary = {}
var focus := "play"
var items: Array[Dictionary] = []
var previous := "title"
var status := ""
var address := ""
var server_port := 27947
var in_duel := false
var can_replay := false
var host_setup := false
var using_pad := false
var _clock := 0.0
var _entry_time := 0.0
var _stick_held := false
var _last_motion := Vector2(-100, -100)
var _select_all_ip := false
var _map_cache := {}
var _distribution := {}
var _total_before_net := Vector2i(1, 1)


func _ready() -> void:
	size = VIEW.size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for id in MAPS:
		_map_cache[id] = Maps.platforms(id)
	Input.joy_connection_changed.connect(func(_id, _on): _refresh_pads())
	_refresh_pads()


func _refresh_pads() -> void:
	_distribution = Players.distribution(config.humans)
	queue_redraw()


func open(next: String, hint := "") -> void:
	if next in ["guide", "settings", "credits"]:
		if page in ["pause", "title", "setup"]:
			previous = page
	if next in ["title", "lan"] and host_setup:
		config.humans = _total_before_net.x
		config.bots = _total_before_net.y
		host_setup = false
	if next == "setup" and page == "lan" and not host_setup:
		_total_before_net = Vector2i(config.humans, config.bots)
		config.humans = 2
		config.bots = 0
		host_setup = true
	page = next
	focus = PAGE_FOCUS[next]
	status = hint
	_entry_time = _clock
	items.clear()
	_refresh_pads()
	visible = true


func _process(dt: float) -> void:
	if visible:
		_clock += dt
		# A modest animation rate keeps the static interfaces economical.
		if page == "title" or _clock - _entry_time < .4:
			queue_redraw()


func _draw() -> void:
	items.clear()
	if page == "title":
		_title()
		return
	if page in ["pause", "result"] or (page in ["guide", "settings", "credits"] and previous == "pause"):
		draw_rect(VIEW, Color(.012, .037, .043, .70))
	else:
		draw_texture_rect(MAP_IMAGES[config.map], VIEW, false, Color(.44, .55, .52))
		gradient(VIEW, Color("08181c96"), Color("041012ee"))
	match page:
		"setup": _setup()
		"settings": _settings()
		"guide": _guide()
		"pause": _pause()
		"result": _result()
		"lan", "waiting": _network()
		"confirm": _confirm()
		"credits": _credits()


func _title() -> void:
	var motion := 1.0 if prefs.motion else 0.0
	var offset := Vector2(sin(_clock * .2) * 5, cos(_clock * .25) * 3) * motion
	draw_texture_rect(KEY_ART, Rect2(Vector2(-8, -6) + offset, Vector2(1616, 912)), false)
	gradient(Rect2(0, 0, 1600, 237), Color("08181caa"), Color("04141600"))
	gradient(Rect2(0, 290, 1600, 610), Color("07181900"), Color("041215f6"))
	for i in 48:
		var t := motion * _clock
		var at := Vector2(fposmod(i * 229.47 + t * (5 + i % 5), 1600), fposmod(i * 531.53 - t * (9 + i % 7), 900))
		var alpha := .42 + .34 * sin(t * 1.6 + i)
		draw_circle(at, 6.2, Color(GOLD, alpha * .16))
		draw_circle(at, 1.6, Color(PALE, alpha))
	# The composition leaves both archers clear of the title.
	var mark := Rect2(493, 37 + motion * 2.5 * sin(_clock * 1.35), 614, 255)
	for i in 4:
		draw_texture_rect(LOGO, Rect2(mark.position + Vector2(0, 9), mark.size).grow(i * 1.6), false, Color(0, .014, .014, .45))
	draw_texture_rect(LOGO, mark, false)
	var box := Rect2(568, 405, 464, 373)
	strip(box.grow(6), Color("041216cd"), Color("dac58473"), 19)
	strip(box, Color("071b1cec"), Color("5283798c"), 15)
	ornament(800, 427, 162)
	for i in 5:
		var id: String = ["play", "lan", "guide", "settings", "quit"][i]
		var value: String = ["Jogar", "Duelo em rede", "Como jogar", "Opções", "Sair"][i]
		_button(id, value, Rect2(601, 450 + i * 59, 398, 55), i == 0, true)
	ornament(800, 756, 162)
	label("THE LAST ARROW    /    " + ProjectSettings.get_setting("application/config/version", ""), 46, 865, 15, Color("c0d4c9"), BOLD)
	_bottom_hint(false)


func _bottom_hint(back := true) -> void:
	var x := 1554.0
	var rows: Array = []
	if back:
		rows.append(["B" if using_pad else "Esc", "Voltar"])
	rows.append(["A" if using_pad else "Enter", "Confirmar"])
	rows.append(["Direcional" if using_pad else "Setas", "Escolher"])
	for pair in rows:
		x -= SANS.get_string_size(pair[1], LEFT, -1, 19).x + maxf(32, BOLD.get_string_size(pair[0], LEFT, -1, 16).x + 20) + 10
		key_cap(x, 865, pair[0], pair[1])
		x -= 28


func _button(id: String, value: String, rect: Rect2, primary := false, clean := false) -> void:
	items.append({"id": id, "rect": rect, "cycle": false})
	var hot := focus == id
	if hot or primary:
		var main := Color("f1bf63") if hot else Color("795625")
		strip(rect, main, Color("ffe7ab") if hot else GOLD, 10, 2)
		gradient(rect.grow(-8), Color(1, .96, .7, .18), Color(.4, .18, 0, .03))
		for side in [-1, 1]:
			var point := rect.get_center() + Vector2(side * (rect.size.x * .5 - 26), 0)
			diamond(point, 5, DARK if hot else GOLD)
			diamond(point, 9, Color(DARK if hot else GOLD, .48), true)
	elif not clean:
		strip(rect, Color("10272c"), EDGE)
	center_text(value, rect.get_center().x, rect.get_center().y + (9 if primary else 8),
		28 if primary else 24, DARK if hot else PALE if primary else TEXT, BOLD, rect.size.x - 44)


func _heading(title: String, line: String) -> void:
	label(title, 72, 96, 53, PALE, SERIF)
	label(line, 76, 135, 24, TEXT)
	draw_texture_rect(LOGO, Rect2(1284, 30, 243, 101), false)
	draw_line(Vector2(76, 163), Vector2(1524, 163), Color(GOLD, .43), 1.5)
	diamond(Vector2(76, 163), 5, GOLD)
	diamond(Vector2(1524, 163), 5, GOLD)


func _row(id: String, title: String, value: String, r: Rect2) -> void:
	var hot := id == focus
	var value_w := minf(320, r.size.x * .52)
	items.append({"id": id, "rect": r, "cycle": true, "split": r.end.x - value_w * .5 - 9})
	strip(r, Color("183937") if hot else Color("0a2024e8"), GOLD if hot else Color("42645e"), 7, 2 if hot else 1)
	var x := r.position.x
	var y := r.get_center().y
	label(title, x + 24, y + 8, 22, PALE if hot else MUTED, BOLD)
	var tone := GOLD if hot else TEXT
	arrow_tip(Vector2(r.end.x - value_w + 6, y), false, tone, 6)
	arrow_tip(Vector2(r.end.x - 24, y), true, tone, 6)
	center_text(value, r.end.x - value_w * .5 - 9, y + 8, 22, tone, BOLD, value_w - 44)


func _setup() -> void:
	_heading("Duelo em rede" if host_setup else "Montar partida", MODE_INFO[config.mode])
	var left := 76
	_row("mode", "Regras", MODES[config.mode], Rect2(left, 190, 595, 58))
	_row("map", "Arena", MAPS[config.map], Rect2(left, 259, 595, 58))
	_map_preview(Rect2(left, 331, 595, 234))
	if host_setup:
		if config.mode != "headhunter":
			_row("target", "Vitórias", str(config.target), Rect2(left, 582, 595, 60))
		label("Você joga como P1 e o convidado como P2.", left, 690, 22, PALE)
		label("A sala abre na rede local ao confirmar.", left, 723, 21, MUTED)
	else:
		_row("humans", "Jogadores locais", str(config.humans) if config.humans else "Só bots", Rect2(left, 580, 595, 54))
		_row("bots", "Bots", str(config.bots), Rect2(left, 644, 595, 54))
		if config.bots:
			_row("difficulty", "Nível dos bots", DIFFICULTY[config.difficulty], Rect2(left, 708, 595, 54))
		elif config.mode != "headhunter":
			_row("target", "Vitórias", str(config.target), Rect2(left, 708, 595, 54))
	var count: int = config.humans + config.bots
	var cx := 712
	label("ARQUEIROS", cx, 215, 21, GOLD, BOLD)
	if not host_setup and config.bots and config.mode != "headhunter":
		_row("target", "Vitórias", str(config.target), Rect2(1260, 185, 264, 48))
	elif config.mode == "headhunter":
		label("2 MINUTOS", cx, 215, 19, MUTED, BOLD, 812, RIGHT)
	var dy := 121 if count == 4 else 149 if count == 3 else 188
	for i in count:
		var hero: String = config.characters[i]
		var key := "p" + str(i)
		var active := focus == key
		var r := Rect2(cx, 249 + i * dy, 812, dy - 12)
		items.append({"id":key, "rect":r, "cycle":true, "split":r.end.x - 62})
		var ink: Color = SLOT[i]
		strip(r, Color("153630") if active else Color("061b20eb"), GOLD if active else Color(ink, .48), 9, 2)
		var portrait_r := Rect2(r.position + Vector2(7, 7), Vector2(r.size.y - 14, r.size.y - 14))
		portrait(hero, portrait_r)
		var x0 := portrait_r.end.x + 24.0
		var y0 := r.get_center().y
		var slot := ("P" if i < config.humans else "BOT ") + str(i + 1)
		strip(Rect2(x0, y0 - 39, 69, 26), ink, Color.TRANSPARENT, 3)
		center_text(slot, x0 + 34.5, y0 - 20, 17, DARK, BOLD, 68)
		label(HERO[hero][0], x0 + 80, y0 - 17, 27, PALE, BOLD)
		label(HERO[hero][1], x0, y0 + 11, 20, HERO[hero][3], BOLD)
		label(HERO[hero][2], x0, y0 + 36, 19, TEXT)
		arrow_tip(Vector2(r.end.x - 92, y0), false, GOLD if active else MUTED)
		arrow_tip(Vector2(r.end.x - 32, y0), true, GOLD if active else MUTED)
		diamond(Vector2(r.end.x - 62, y0), 4, ink)
	var ready_text := "Criar sala" if host_setup else "Assistir" if config.humans == 0 else "Começar"
	var needs: int = 0 if host_setup else _distribution.get("missing", 0)
	if needs > 0:
		ready_text = "Falta 1 controle" if needs == 1 else "Faltam %d controles" % needs
	var info: String = _distribution.get("text", "")
	if not host_setup and config.humans > 0:
		label(info, cx, 763, 20, RED if needs else MUTED)
	_button("back", "Voltar", Rect2(76, 799, 186, 58))
	_button("guide", "Como jogar", Rect2(279, 799, 222, 58))
	_button("go", ready_text, Rect2(1089, 793, 435, 68), true)
	label(status if status else ("Start" if using_pad else "F5") + "  ·  Iniciar partida", 536, 837, 20, RED if status else PALE)


func _map_preview(r: Rect2) -> void:
	var tex: Texture2D = MAP_IMAGES[config.map]
	draw_texture_rect_region(tex, r, Rect2(0, tex.get_height() * .14, tex.get_width(), tex.get_height() * .72), Color(.70, .79, .75))
	gradient(r, Color("071d204c"), Color("05161bd1"))
	var dims := Vector2(388, 218)
	var origin := r.get_center() - dims * .5
	for segment: Rect2 in _map_cache[config.map]:
		var area := Rect2(origin + segment.position * dims / VIEW.size, segment.size * dims / VIEW.size)
		draw_rect(area.grow(1), DARK)
		draw_rect(area, Color("d2cdb1"))
		draw_rect(Rect2(area.position, Vector2(area.size.x, 2)), GOLD)
	draw_rect(r, Color("72948780"), false, 1.5)


func _settings() -> void:
	_heading("Opções", "As preferências ficam salvas neste computador.")
	var keys := ["layout", "music", "sfx", "muted", "fullscreen", "vsync", "close_view", "motion", "names"]
	var titles := ["Comandos de P1", "Música", "Efeitos sonoros", "Silenciar tudo", "Tela cheia", "Sincronização vertical", "Câmera solo e em rede", "Efeitos de movimento", "Nomes sobre os arqueiros"]
	for i in keys.size():
		var k: String = keys[i]
		var value := ""
		if k == "layout":
			value = LAYOUT_LABEL[prefs[k]]
		elif k == "close_view":
			value = "Próxima" if prefs[k] else "Ampla"
		elif k in ["music", "sfx"]:
			value = "%d%%" % (prefs[k] * 10)
		else:
			value = "Sim" if prefs[k] else "Não"
		_row(k, titles[i], value, Rect2(325, 192 + i * 62, 950, 54))
	_button("back", "Voltar", Rect2(325, 769, 270, 59))
	_button("credits", "Créditos", Rect2(1005, 769, 270, 59))
	_bottom_hint()


func _guide() -> void:
	_heading("Como jogar", "Um acerto elimina. Atravesse qualquer borda para voltar pelo lado oposto.")
	strip(Rect2(76, 192, 1448, 405), Color("071c20f2"), EDGE)
	var platform: bool = prefs.layout == "platform"
	var classic: bool = prefs.layout == "classic"
	var columns := [
		["AÇÃO", "Andar e mirar", "Pular", "Atirar", "Esquivar", "Corpo a corpo", "Poder", "Pausar"],
		["P1   /   " + str(LAYOUT_LABEL[prefs.layout]).to_upper(), "WASD" if classic else ("A, D e mouse" if platform else "WASD e mouse"), "W" if platform else "Espaço", "Q" if classic else "Clique esquerdo", "Espaço" if platform else "Shift esquerdo", "E" if classic else "E ou clique direito", "R", "Esc"],
		["P2   /   TECLADO", "IJKL", "Enter", "Ctrl direito", "Shift direito ou M", "Alt direito", "P", "Esc"],
		["CONTROLE", "Analógicos ou direcional", "A", "X", "LB, RB, LT ou RT", "B", "Y", "Start"],
	]
	for row in 8:
		if row % 2 == 1:
			draw_rect(Rect2(85, 202 + row * 48, 1430, 48), Color("87cac70e"))
		for col in 4:
			label(columns[col][row], [108, 417, 838, 1183][col], 234 + row * 48, 20 if row == 0 else 22, GOLD if row == 0 else PALE if col == 0 else TEXT, BOLD if col == 0 or row == 0 else SANS)
	for i in 3:
		var x := 80 + i * 493
		diamond(Vector2(x + 5, 645), 5, GOLD)
		label(["Recupere as flechas", "Domine o impulso", "Escolha a hora certa"][i], x + 23, 653, 24, GOLD, BOLD)
		label(["Segure para mirar e solte para disparar.", "Pule na esquiva junto ao chão ou à parede.", "Corte flechas com o golpe corpo a corpo."][i], x, 692, 21, TEXT)
		label(["Pegue as cravadas ou esquive em direção", "Segure o pulo para subir mais. Use a queda", "Seu poder volta em 10 segundos. A joia"][i], x, 720, 21, TEXT)
		label(["às que estiverem voando.", "para pisar em um rival.", "dourada no placar indica quando usar."][i], x, 748, 21, TEXT)
	_button("back", "Voltar", Rect2(76, 800, 234, 59), true)
	label("C ou Select    ·    Câmera no solo e na rede", 365, 838, 20, PALE)
	_bottom_hint()


func _dialog(title: String, sub: String, top: float, height: float, w := 680.0) -> void:
	strip(Rect2(800 - w * .5, top, w, height), Color("071a1dfa"), Color("bfaa73"), 19, 1.6)
	ornament(800, top + 28, 140)
	center_text(title, 800, top + 91, 42, PALE, SERIF, w - 32)
	center_text(sub, 800, top + 136, 22, MUTED, SANS, w - 38)


func _pause() -> void:
	_dialog("Duelo em rede" if in_duel else "Pausa", "O outro jogador continua na arena." if in_duel else "O combate espera por você.", 188, 519)
	for i in 4:
		_button(["continue","guide","settings","home"][i], ["Continuar","Como jogar","Opções","Sair da partida"][i], Rect2(566, 370 + 74*i, 468, 60), i == 0)


func _result() -> void:
	var winner: int = match_state.winner
	var f: Dictionary = match_state.fighters[winner] if winner >= 0 else {}
	var title: String = "Empate" if f.is_empty() else HERO[f.hero][0] + " venceu"
	var count: int = match_state.fighters.size()
	var top := 184 - (count - 2) * 32
	_dialog(title, MAPS[match_state.map] + "    /    " + MODES[match_state.mode], top, 553 + (count - 2) * 64, 910)
	for j in 4:
		label(["Pontos", "Abates", "Capturas", "Pisões"][j], 814 + j * 104, top + 194, 18, GOLD, BOLD, 104, CENTER)
	for i in count:
		var hero: String = match_state.fighters[i].hero
		var y := top + 205 + i * 64
		draw_rect(Rect2(390, y, 820, 60), Color(SLOT[i], .16 if winner == i else .045))
		portrait(hero, Rect2(396, y + 4, 52, 52))
		label(("P%d" if match_state.fighters[i].human else "BOT %d") % (i + 1), 461, y + 37, 18, SLOT[i], BOLD)
		label(HERO[hero][0], 530, y + 39, 24, PALE, BOLD)
		for j in 4:
			label(str(match_state.fighters[i][["score", "kills", "catches", "stomps"][j]]), 814 + j * 104, y + 39, 25, GOLD if j == 0 else TEXT, BOLD, 104, CENTER)
	var buttons_y := top + 250 + 64 * count
	_button("again", "Revanche", Rect2(392, buttons_y, 380, 64), true)
	if can_replay:
		_button("replay", "Rever último lance", Rect2(790, buttons_y, 420, 64))
	_button("home", "Voltar ao menu", Rect2(578, buttons_y + 82, 444, 56), false, true)
	if status:
		center_text(status, 800, buttons_y - 13, 19, HINT)


func _network() -> void:
	if page == "waiting":
		_dialog("Duelo em rede", status, 260, 388, 960)
		center_text("UDP  ·  %d" % server_port, 800, 465, 22, HINT)
		_button("back", "Cancelar", Rect2(580, 533, 440, 58))
		return
	_dialog("Duelo em rede", "Conecte dois computadores na mesma rede local.", 151, 610, 880)
	_button("host", "Criar uma sala", Rect2(532, 323, 536, 64), true)
	ornament(800, 419, 220)
	label("IP DO ANFITRIÃO", 532, 462, 18, GOLD, BOLD)
	var field := Rect2(532, 477, 536, 62)
	items.append({"id":"ip","rect":field,"cycle":false})
	strip(field, Color("10292d"), GOLD if focus == "ip" else EDGE)
	label(address if address else "Digite o endereço IPv4", 550, 516, 23, TEXT if address else MUTED)
	_button("join", "Entrar na sala", Rect2(532, 557, 536, 58))
	center_text(status if status else "A sala usa a porta UDP %d." % server_port, 800, 658, 21, RED if status else MUTED)
	_button("back", "Voltar", Rect2(582, 674, 436, 56), false, true)


func _confirm() -> void:
	_dialog("Sair do jogo?", "As preferências ficam salvas.", 275, 340)
	_button("back", "Continuar", Rect2(505, 483, 278, 64), true)
	_button("exit", "Sair", Rect2(816, 483, 278, 64))


func _credits() -> void:
	_dialog("The Last Arrow", "Uma criação de Lucas Oliveira", 165, 570, 880)
	for i in 5:
		center_text(["Mizu    /    Storm Dragon    /    Kaze    /    Akane", "Música    ·    Iron Dragon", "Motor    ·    Godot Engine", "Tipografia    ·    Cinzel e Barlow", "Licenças disponíveis na pasta licenses do jogo."][i], 800, 375 + i * 48, 23, TEXT, SANS, 808)
	_button("back", "Voltar", Rect2(638, 629, 324, 62))

func _move(step: int) -> void:
	if items.is_empty():
		return
	var current := items.find_custom(func(item): return item.id == focus)
	_set_focus(items[posmod(current + step, items.size())].id)


func _set_focus(id: String) -> void:
	if focus != id:
		focus = id
		command.emit("navigate")
		queue_redraw()


func _cycle(choices: Array, value: Variant, step: int) -> Variant:
	return choices[posmod(choices.find(value) + step, choices.size())]


func _adjust(id: String, direction: int) -> void:
	command.emit("navigate")
	if page == "settings":
		match id:
			"layout":
				prefs.layout = _cycle(Preferences.LAYOUTS, prefs.layout, direction)
			"music", "sfx":
				prefs[id] = clampi(prefs[id] + direction, 0, 10)
			_:
				prefs[id] = not prefs[id]
		command.emit("preferences")
	elif page == "setup":
		match id:
			"map": config.map = _cycle(MAPS.keys(), config.map, direction)
			"mode": config.mode = _cycle(MODES.keys(), config.mode, direction)
			"difficulty": config.difficulty = _cycle(DIFFICULTY.keys(), config.difficulty, direction)
			"target": config.target = _cycle([3, 5, 7], config.target, direction)
			"humans":
				var total: int = config.bots + config.humans
				config.humans = posmod(config.humans + direction, 5)
				config.bots = maxi(0, total - config.humans)
				_refresh_pads()
			"bots":
				var low := maxi(0, 2 - config.humans)
				config.bots = low + posmod(config.bots - low + direction, 5 - config.humans - low)
			_:
				var slot := int(id.substr(1))
				config.characters[slot] = _cycle(HEROES, config.characters[slot], direction)
		status = ""
	queue_redraw()


func _back() -> void:
	match page:
		"title": open("confirm")
		"pause": command.emit("continue")
		"guide", "settings": open(previous)
		"credits": open("settings")
		"waiting": command.emit("cancel_network")
		"setup": open("lan" if host_setup else "title")
		"result": command.emit("home")
		_: open("title")


func _activate(id: String) -> void:
	command.emit("accept")
	match id:
		"play": open("setup")
		"guide", "settings", "credits", "lan": open(id)
		"host": open("setup")
		"back": _back()
		"quit": open("confirm")
		"go":
			if not host_setup and _distribution.get("missing", 0) > 0:
				status = "Conecte os controles ou reduza os jogadores."
				queue_redraw()
			else:
				command.emit("host" if host_setup else "start")
		"ip", "join":
			if address.is_valid_ip_address() and not address.contains(":"):
				command.emit("join")
			else:
				_set_focus("ip")
				status = "Digite o IPv4 de quem criou a sala."
				queue_redraw()
		_: command.emit(id)


func _key(action: String) -> void:
	if action == "back":
		command.emit("navigate")
		_back()
		return
	if action == "quick" and page == "setup":
		_activate("go")
		return
	if action in ["up", "down"]:
		_move(1 if action == "down" else -1)
		return
	for item in items:
		if item.id == focus:
			if item.cycle:
				_adjust(focus, -1 if action == "left" else 1)
			elif action in ["confirm", "quick"]:
				_activate(focus)
			else:
				_move(1 if action == "right" else -1)
			return


func _ip_key(e: InputEventKey) -> bool:
	if e.keycode == KEY_A and e.ctrl_pressed:
		_select_all_ip = true
	elif e.keycode == KEY_V and e.ctrl_pressed:
		var pasted := DisplayServer.clipboard_get().strip_edges()
		if pasted.is_valid_ip_address() and not pasted.contains(":"):
			address = pasted
		_select_all_ip = false
	elif e.keycode in [KEY_BACKSPACE, KEY_DELETE]:
		address = "" if _select_all_ip or e.keycode == KEY_DELETE else address.left(-1)
		_select_all_ip = false
	elif (e.unicode >= 48 and e.unicode <= 57) or e.unicode == 46:
		if _select_all_ip:
			address = ""
		if address.length() < 15:
			address += String.chr(e.unicode)
		_select_all_ip = false
	else:
		return false
	status = ""
	queue_redraw()
	return true


func handle_event(e: InputEvent) -> void:
	if not visible:
		return
	if e is InputEventMouseMotion or e is InputEventMouseButton:
		if e is InputEventMouseMotion and _last_motion.distance_to(e.position) < 2:
			return
		_last_motion = e.position
		using_pad = false
		if e is InputEventMouseButton and not e.pressed:
			return
		for item in items:
			var r: Rect2 = item.rect
			if not r.has_point(e.position):
				continue
			_set_focus(item.id)
			if e is InputEventMouseButton:
				if item.cycle:
					var left: bool = e.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP] or (e.button_index == MOUSE_BUTTON_LEFT and e.position.x < item.split)
					_adjust(item.id, -1 if left else 1)
				elif e.button_index == MOUSE_BUTTON_LEFT:
					if item.id == "ip":
						_select_all_ip = true
					else:
						_activate(item.id)
			return
	elif e is InputEventKey and e.pressed:
		using_pad = false
		if focus == "ip" and _ip_key(e):
			return
		if e.echo and e.keycode not in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			return
		match e.keycode:
			KEY_UP, KEY_W: _key("up")
			KEY_DOWN, KEY_S: _key("down")
			KEY_TAB: _key("up" if e.shift_pressed else "down")
			KEY_LEFT, KEY_A: _key("left")
			KEY_RIGHT, KEY_D: _key("right")
			KEY_ESCAPE, KEY_BACKSPACE: _key("back")
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _key("confirm")
			KEY_F5: _key("quick")
	elif e is InputEventJoypadButton and e.pressed:
		using_pad = true
		match e.button_index:
			JOY_BUTTON_DPAD_UP: _key("up")
			JOY_BUTTON_DPAD_DOWN: _key("down")
			JOY_BUTTON_DPAD_LEFT: _key("left")
			JOY_BUTTON_DPAD_RIGHT: _key("right")
			JOY_BUTTON_B: _key("back")
			JOY_BUTTON_A: _key("confirm")
			JOY_BUTTON_START: _key("quick")
	elif e is InputEventJoypadMotion and e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		if absf(e.axis_value) > .65 and not _stick_held:
			using_pad = true
			_stick_held = true
			if e.axis == JOY_AXIS_LEFT_Y:
				_key("up" if e.axis_value < 0 else "down")
			else:
				_key("left" if e.axis_value < 0 else "right")
		elif absf(e.axis_value) < .3:
			_stick_held = false
