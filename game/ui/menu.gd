extends "res://ui/palette.gd"

const Players := preload("res://controls/players.gd")
const PadCheck := preload("res://ui/pad_check.gd")
const Cast := preload("res://render/cast.gd")
const Preferences := preload("res://ui/preferences.gd")
const Campaign := preload("res://sim/campaign.gd")
const DarkWorld := preload("res://sim/dark_world.gd")
const Rules := preload("res://sim/rules.gd")
const Variants := preload("res://sim/variants.gd")
const Protocol := preload("res://net/protocol.gd")
const PROGRESS := "user://fendas.cfg"
const EXPEDITIONS := ["fendas", "gauntlet", "dark_world"]
const EXPEDITION_LABELS := {"fendas": "12 Fendas", "gauntlet": "Gauntlets", "dark_world": "Mundo Fendas"}
const GAUNTLET_ORDER := ["shadow_horde", "archer_horde"]
const DIFFICULTY := {"easy":"Fácil", "normal":"Normal", "hard":"Difícil"}
const LAYOUT_LABEL := {"mouse":"Teclado e mouse", "classic":"Clássico", "platform":"Plataforma"}
const DEFAULT_MATCH := {
	"humans": 1, "bots": 1, "characters": Rules.SEATS,
	"map": "moss", "mode": "versus", "difficulty": "normal", "target": 5,
	"teams": [0, 1, 0, 1], "match_length": "standard", "variants": {"global": {}, "players": {}},
}
const PAGE_FOCUS := {
	"title": "play", "setup": "go", "archers": "p0", "settings": "layout", "guide": "back",
	"pause": "continue", "result": "again", "lan": "host", "waiting": "back",
	"confirm": "back", "credits": "back", "test_pad": "back",
	"variants": "v_0", "arena": "go", "world": "go",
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
var confirmed := [false, false, false, false]
var using_pad := false
var combo := false
var pad_family := "xbox"
var primary_pad := -1
var last_pad := -1
var _fallback := "xbox"
var _stick := Vector2.ZERO
var _stick_step := ""
var _repeat_action := ""
var _repeat_after := 0.0
var _keypad := false
var _digit := 0
var _saved_ip := ""
var _clock := 0.0
var _entry_time := 0.0
var _last_motion := Vector2(-100, -100)
var _select_all_ip := false
var _distribution := {}
var _before_campaign := {}
var _campaign_config := {}
var _map_before_net := ""
var _total_before_net := Vector2i(1, 1)
var _preview: Cast
var _preview_time := -1.0
var _pose_start := 0.0
var pad_check: PadCheck
var seats := []
var _settings_focus := ""
var variant_cat := 0
var variant_scroll := 0
var variant_preset_idx := 0
var variant_player_cursor := 0
var campaign_expedition := "fendas"
var campaign_gauntlet_idx := 0
var campaign_dw_idx := 0


func _ready() -> void:
	size = VIEW.size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview = Cast.new()
	add_child(_preview)
	_preview.hide()
	pad_check = PadCheck.new()
	add_child(pad_check)
	Input.joy_connection_changed.connect(_pad_changed)
	_refresh_pads()


func devices() -> Array:
	return Input.get_connected_joypads()


func configure(sofa: bool, fallback: String) -> void:
	combo = sofa
	_fallback = fallback
	var pads := devices()
	using_pad = combo or not pads.is_empty()
	if not pads.is_empty():
		last_pad = pads[0]
		if combo:
			for id: int in pads:
				if family(id) == fallback:
					last_pad = id
					break
		primary_pad = last_pad
	_refresh_pads()


func _pad_changed(id: int, connected: bool) -> void:
	var ids := devices()
	if (not connected and id == primary_pad) or primary_pad < 0:
		primary_pad = ids[0] if not ids.is_empty() else -1
	if last_pad < 0 or last_pad == id and not connected:
		last_pad = primary_pad
	using_pad = combo or not ids.is_empty()
	_stop_repeat()
	_refresh_pads()


func use_pad(id: int) -> void:
	if last_pad != id or not using_pad or (visible and page == "title" and primary_pad != id):
		using_pad = true
		last_pad = id
		if primary_pad < 0 or visible and page == "title":
			primary_pad = id
		_stop_repeat()
		_refresh_pads()


func family(id: int) -> String:
	return PadStyle.for_device(id, prefs.icons, _fallback)


func _refresh_pads() -> void:
	pad_family = family(last_pad)
	var ids := devices()
	var old: Array = _distribution.get("pads", [])
	_distribution = Players.distribution(config.humans, ids, primary_pad, combo)
	if not host_setup:
		for i in confirmed.size():
			if i >= old.size() or i >= config.humans or old[i] != _distribution.pads[i]:
				confirmed[i] = false
	var names := []
	for id: int in _distribution.pads:
		if id < 0:
			names.append("Sem controle" if combo or names.size() >= 2 else "Teclado")
		else:
			var model: String = PadStyle.NAMES[family(id)]
			names.append(model + ("  ·  %d" % (ids.find(id) + 1) if ids.size() > 1 else ""))
	_distribution["devices"] = names
	if page == "test_pad":
		var families := {}
		for id: int in ids:
			families[id] = family(id)
		pad_check.sync(families, last_pad, seats if previous == "pause" else [], prefs)
	queue_redraw()


func _unlocked(hardcore: bool) -> int:
	var save := ConfigFile.new()
	if save.load(PROGRESS) != OK:
		return 1
	var level: Variant = save.get_value("stages", "hardcore" if hardcore else "normal", 1)
	return clampi(level, 1, Campaign.TOTAL_STAGES) if level is int else 1


func unlock(stage: int, hardcore: bool) -> void:
	stage = clampi(stage, 1, Campaign.TOTAL_STAGES)
	if stage <= _unlocked(hardcore):
		return
	var save := ConfigFile.new()
	save.load(PROGRESS)
	save.set_value("stages", "hardcore" if hardcore else "normal", stage)
	if save.save(PROGRESS) != OK:
		push_warning("Não foi possível salvar a fase da campanha.")


func _is_coop_config() -> bool:
	return str(config.get("mode", "")) in ["campaign", "dark_world"]


func _sync_campaign_config() -> void:
	var tier := clampi(int(config.get("difficulty_tier", 1 if bool(config.get("hardcore", false)) else 0)), 0, 2)
	config["difficulty_tier"] = tier
	config["hardcore"] = tier >= 1
	config.bots = 0
	config.humans = clampi(int(config.get("humans", 1)), 1, 4)
	match campaign_expedition:
		"gauntlet":
			var gid: String = GAUNTLET_ORDER[clampi(campaign_gauntlet_idx, 0, GAUNTLET_ORDER.size() - 1)]
			config.mode = "campaign"
			config.erase("dark_world")
			config.erase("full_campaign")
			config["gauntlet"] = gid
			config.stage = 1
			config.map = String(Campaign.GAUNTLETS[gid].map)
		"dark_world":
			var dw_id: String = DarkWorld.ORDER[clampi(campaign_dw_idx, 0, DarkWorld.ORDER.size() - 1)]
			var camp := DarkWorld.get_campaign(dw_id)
			config.mode = "dark_world"
			config.erase("gauntlet")
			config.erase("full_campaign")
			config["dark_world"] = dw_id
			config.stage = 1
			config.map = String(camp.rooms[0].map)
		_:
			campaign_expedition = "fendas"
			config.mode = "campaign"
			config.erase("gauntlet")
			config.erase("dark_world")
			config["full_campaign"] = true
			config.stage = clampi(int(config.get("stage", _unlocked(config.hardcore))), 1, Campaign.TOTAL_STAGES)
			config.map = Campaign.stage_map_for(config.stage)


func _campaign_setup() -> void:
	_before_campaign = config
	if _campaign_config.is_empty():
		_campaign_config = config.duplicate(true)
		_campaign_config.merge({"humans":maxi(1, config.humans), "bots":0, "mode":"campaign",
				"hardcore":false, "difficulty_tier":0, "full_campaign":true}, true)
	config = _campaign_config
	if campaign_expedition == "fendas":
		config.stage = _unlocked(bool(config.get("hardcore", false)))
	_sync_campaign_config()
	open("setup")


func open(next: String, hint := "") -> void:
	if next not in PAGE_FOCUS:
		return
	_stop_repeat()
	var leaving_test := page == "test_pad"
	if leaving_test:
		pad_check.close()
	if next == "test_pad":
		_settings_focus = focus
	_keypad = false
	if next in ["guide", "settings", "credits"]:
		if page in ["pause", "title", "setup"]:
			previous = page
	if next == "variants":
		variant_scroll = 0
		if not config.has("variants"):
			config["variants"] = Variants.empty()
	if next == "title" and not _before_campaign.is_empty():
		config = _before_campaign
		_before_campaign = {}
	if next in ["title", "lan"] and host_setup:
		config.map = _map_before_net
		config.humans = _total_before_net.x
		config.bots = _total_before_net.y
		host_setup = false
	if next == "setup" and page == "lan" and not host_setup:
		_map_before_net = config.map
		if config.map not in Protocol.MAPS:
			config.map = "moss"
		if config.mode not in Protocol.MODES:
			config.mode = "versus"
		_total_before_net = Vector2i(config.humans, config.bots)
		config.humans = 2
		config.bots = 0
		host_setup = true
	if next == "setup":
		config.characters = Rules.lineup(config.get("characters"))
	if next == "setup" and page in ["title", "lan"]:
		confirmed.fill(false)
	page = next
	_preview.visible = page == "archers"
	_pose_start = _clock
	focus = PAGE_FOCUS.get(next, "back")
	if next == "settings" and (using_pad or combo):
		focus = "pad_layout"
	if next == "settings" and leaving_test:
		focus = _settings_focus
	status = hint
	_entry_time = _clock
	items.clear()
	_refresh_pads()
	visible = true


func _process(dt: float) -> void:
	if visible:
		_clock += dt
		if _repeat_action and _clock >= _repeat_after:
			_repeat_after = _clock + .12
			_key(_repeat_action)
		# A modest animation rate keeps the static interfaces economical.
		if page == "title" or _clock - _entry_time < .4:
			queue_redraw()
		if page == "archers" and prefs.motion and _clock - _preview_time >= 1.0 / 24.0:
			_present_archers()


func _draw() -> void:
	items.clear()
	px_space()
	if page == "title":
		_title()
		return
	if page in ["pause", "result"] or (page in ["guide", "settings", "credits", "test_pad"] and previous == "pause"):
		fill(0, 0, GRID.x, GRID.y, Color(.012, .037, .043, .72))
	else:
		_scenery(Rect2(Vector2.ZERO, GRID), Color(.5, .6, .57))
		fill(0, 0, GRID.x, GRID.y, Color("061418b4"))
	match page:
		"setup": _setup()
		"archers": _archers()
		"arena": _arena_page()
		"world": _world()
		"variants": _variants_page()
		"settings": _settings()
		"test_pad":
			_heading("Testar controles", "Aperte um botão ou incline um analógico para escolher o controle.")
			if using_pad:
				var caption := PadStyle.label("menu", pad_family) + "   ·   Voltar"
				hints([["menu", caption]], 457 if combo else 347, 246, pad_family, RIGHT)
			if not combo:
				_button("back", "Voltar  ·  Esc", Rect2(357, 233, 100, 19))
		"guide": _guide()
		"pause": _pause()
		"result": _result()
		"lan", "waiting": _network()
		"confirm": _confirm()
		"credits": _credits()
	if not _keypad and page == "variants":
		_bottom_hint()
	elif using_pad and not _keypad and page in ["pause", "result", "lan", "waiting", "confirm", "credits"]:
		_bottom_hint()


func _title() -> void:
	var motion := 1.0 if prefs.motion else 0.0
	art(KEY_ART, Vector2.ZERO)
	for i in 48:
		var t := motion * _clock
		var at := Vector2(fposmod(i * 68.84 + t * (1.5 + i % 5 * .3), 480), fposmod(i * 159.46 - t * (2.7 + i % 7 * .3), 270)).floor()
		var alpha := .42 + .34 * sin(t * 1.6 + i)
		if i % 4 == 0:
			fill(at.x - 1, at.y, 3, 1, Color(GOLD, alpha * .3))
			fill(at.x, at.y - 1, 1, 3, Color(GOLD, alpha * .3))
		fill(at.x, at.y, 1, 1, Color(PALE, alpha))
	# The composition leaves both archers clear of the title.
	var lift := roundf(motion * sin(_clock * 1.35))
	var mark := Vector2(147, 10 + lift)
	art(LOGO, mark + Vector2(0, 3), Color(0, .014, .014, .5))
	art(LOGO, mark)
	var frame := Rect2(166, 101, 148, 152)
	box(frame.grow(2), Color("041216cd"), Color("dac58473"), 2)
	box(frame, Color("071b1cec"), Color("5283798c"), 2)
	divider(240, 108, 44)
	var title_ids := ["play", "campaign", "lan", "guide", "settings", "quit"]
	var title_labels := ["Jogar", "Campanha", "Duelo em rede", "Como jogar", "Opções", "Sair"]
	for i in title_ids.size():
		_button(title_ids[i], title_labels[i], Rect2(176, 113 + i * 21, 128, 18), i == 0, true)
	divider(240, 246, 44)
	write("THE LAST ARROW    /    " + ProjectSettings.get_setting("application/config/version", ""), 12, 262,
			Color("c0d4c9"), 1, LEFT, INK)
	_bottom_hint(false)


func _bottom_hint(back := true) -> void:
	if using_pad:
		var pairs := [["dpad", "Escolher"], ["a", "Confirmar"]]
		if back:
			pairs.append(["b", "Voltar"])
		hints(pairs, 466, 262, pad_family, RIGHT, TEXT, INK)
		return
	var keys: Array = []
	if back:
		keys.append(["Esc", "Voltar"])
	keys.append(["Enter", "Confirmar"])
	keys.append(["Setas", "Escolher"])
	var x := 466.0
	for pair in keys:
		x -= keycap_width(pair[0], pair[1])
		keycap(x, 262, pair[0], pair[1], false, INK)
		x -= 9


const TV_FONT := preload("res://art/fonts/LiberationSans-Bold.ttf")
const TV_DENSITY := 4


# Keep the pixel headings and the established text boxes. Render the smaller
# labels on the full TV grid instead of magnifying a ten-pixel glyph.
func write(value: String, x: float, baseline: float, color := TEXT, scale := 1, align := LEFT,
		ink := CLEAR, shadow := CLEAR) -> void:
	if scale != 1 or page not in ["setup", "settings", "arena", "archers", "world", "title"]:
		super.write(value, x, baseline, color, scale, align, ink, shadow)
		return
	var size := 37 if page == "settings" and not combo and baseline < 224 else 40
	var width := TV_FONT.get_string_size(value, LEFT, -1, size).x
	var available := (measure(value) + 4) * TV_DENSITY
	var ratio := minf(1.0, available / maxf(width, 1.0))
	var left := x * TV_DENSITY
	if align != LEFT:
		left -= width * ratio * (.5 if align == CENTER else 1.0)
	var at := Vector2(roundf(left), roundf(baseline * TV_DENSITY) - 2)
	draw_set_transform(at * PX / TV_DENSITY, 0, Vector2(ratio, 1) * PX / TV_DENSITY)
	if ink.a > 0 or shadow.a > 0:
		draw_string(TV_FONT, Vector2(0, 3), value, LEFT, -1, size, ink if ink.a else shadow)
	draw_string(TV_FONT, Vector2.ZERO, value, LEFT, -1, size, color)
	px_space()


func _button(id: String, value: String, rect: Rect2, primary := false, clean := false) -> void:
	items.append({"id": id, "rect": to_units(rect), "cycle": false})
	var hot := focus == id
	var mid := rect.position.y + floorf(rect.size.y * .5)
	if hot or primary:
		box(rect, Color("f1bf63") if hot else Color("6b4b22"), Color("ffe7ab") if hot else GOLD, 1,
				Color(1, 1, 1, .45) if hot else Color(GOLD, .35))
		for side: float in [rect.position.x + 7, rect.end.x - 8]:
			gem(Vector2(side, mid), 2, DARK if hot else GOLD)
	elif not clean:
		box(rect, Color("10272c"), EDGE)
	var inset := 8 if id == "test_pad" and using_pad else 0
	write(value, rect.get_center().x + inset, mid + 4, DARK if hot else PALE if primary else TEXT, 1, CENTER,
			CLEAR, CLEAR if hot or primary or not clean else INK)


func _heading(title: String, line: String) -> void:
	write(title, 22, 27, PALE, 2, LEFT, CLEAR, INK)
	var lines := wrap_text(line, 334)
	for i in lines.size():
		write(lines[i], 23, (40 if lines.size() == 1 else 37) + i * 10, TEXT)
	art(LOGO_SMALL, Vector2(364, 6))
	fill(23, 52, 434, 1, Color(GOLD, .43))
	gem(Vector2(23, 52), 2, GOLD)
	gem(Vector2(457, 52), 2, GOLD)


## Option row with the value between two arrows on the right.
func _row(id: String, title: String, value: String, r: Rect2, value_w := 0.0) -> void:
	var hot := id == focus
	if value_w <= 0:
		value_w = minf(96, roundf(r.size.x * .52))
	var middle := r.end.x - roundf(value_w * .5) - 2
	items.append({"id": id, "rect": to_units(r), "cycle": true, "split": middle * PX})
	box(r, RAISED if hot else Color("0a2024e8"), GOLD if hot else Color("42645e"), 1,
			Color(GOLD, .25) if hot else CLEAR)
	var y := r.position.y + floorf(r.size.y * .5)
	write(title, r.position.x + 7, y + 4, PALE if hot else MUTED)
	var tone := GOLD if hot else TEXT
	chevron(Vector2(r.end.x - value_w + 3, y), false, tone)
	chevron(Vector2(r.end.x - 6, y), true, tone)
	write(value, middle, y + 4, tone, 1, CENTER)


func _setup() -> void:
	var left := 23
	var coop := _is_coop_config()
	if coop:
		var tier := clampi(int(config.get("difficulty_tier", 1 if bool(config.get("hardcore", false)) else 0)), 0, 2)
		var diff_title: String = DarkWorld.DIFFICULTY_TITLES[DarkWorld.DIFFICULTY_IDS[tier]]
		_heading("Campanha", "Escolha a expedição e a dificuldade para o grupo.")
		_row("expedition", "Expedição", EXPEDITION_LABELS[campaign_expedition], Rect2(left, 58, 178, 15), 111)
		_row("mode", "Desafio", diff_title, Rect2(left, 76, 178, 15), 96)
	else:
		_heading("Duelo em rede" if host_setup else "Montar partida", MODE_INFO[config.mode])
		_row("mode", "Regras", MODES[config.mode], Rect2(left, 58, 178, 15), 116)
		write("Arena depois dos arqueiros", left, 87, MUTED)
	_landmark(Rect2(left, 94, 178, 82))
	if coop:
		_row("humans", "Jogadores locais", str(config.humans), Rect2(left, 181, 178, 15), 60)
		var tier2 := clampi(int(config.get("difficulty_tier", 0)), 0, 2)
		var lives := "Lendário: sem vidas · chefes ferozes." if tier2 >= 2 else (
				"Hardcore: sem vidas extras." if tier2 == 1 else "%d vidas extras por fase." % (2 + config.humans))
		var revive_note := " Reviver aliado ativo." if campaign_expedition in ["dark_world", "gauntlet"] else " Aliados voltam na onda."
		paragraph(lives + revive_note, left, 210, 178, PALE, 10)
	elif host_setup:
		if config.mode != "headhunter":
			_row("target", "Vitórias", str(config.target), Rect2(left, 181, 178, 15), 60)
		paragraph("Você joga como P1 e o convidado como P2. A sala abre na rede local ao confirmar.",
				left, 209, 178, PALE, 10)
	else:
		_row("humans", "Jogadores locais", str(config.humans) if config.humans else "Só bots", Rect2(left, 181, 178, 15), 60)
		_row("bots", "Bots", str(config.bots), Rect2(left, 199, 178, 15), 60)
		if config.bots:
			_row("difficulty", "Nível dos bots", DIFFICULTY[config.difficulty], Rect2(left, 217, 178, 15), 60)
		elif config.mode == "headhunter":
			var ml: String = str(config.get("match_length", "standard"))
			_row("match_length", "Duração", Rules.MATCH_LENGTH_NAMES.get(ml, "Padrão"), Rect2(left, 217, 178, 15), 66)
		else:
			_row("target", "Vitórias", str(config.target), Rect2(left, 217, 178, 15), 60)
	var count: int = config.humans + config.bots
	var cx := 208
	write("PARTICIPANTES", cx + 8, 67, GOLD)
	if coop:
		var coop_hdr := "3 ONDAS POR FENDA"
		if campaign_expedition == "gauntlet":
			coop_hdr = "6 ONDAS · REVIVE ATIVO"
		elif campaign_expedition == "dark_world":
			var dw_id2: String = DarkWorld.ORDER[clampi(campaign_dw_idx, 0, DarkWorld.ORDER.size() - 1)]
			coop_hdr = "5 CHEFES · BOSS RUSH" if dw_id2 == "boss_rush" else "4 SALAS · REVIVE ATIVO"
		write(coop_hdr, 457, 67, MUTED, 1, RIGHT)
	elif not host_setup and config.bots and config.mode != "headhunter":
		_row("target", "Vitórias", str(config.target), Rect2(377, 56, 80, 14), 34)
	elif not host_setup and config.bots and config.mode == "headhunter":
		var ml2: String = str(config.get("match_length", "standard"))
		_row("match_length", "Meta", Rules.MATCH_LENGTH_NAMES.get(ml2, "Padrão"), Rect2(365, 56, 92, 14), 48)
	elif config.mode == "headhunter":
		var ml3: String = str(config.get("match_length", "standard"))
		var lbl := "2 MINUTOS" if ml3 == "timed" else "META %d PTS" % Rules.headhunter_goal(count, ml3)
		write(lbl, 457, 67, MUTED, 1, RIGHT)
	for i in 4:
		var y := 81 + i * 34
		var label := "Livre"
		if i < config.humans:
			label = ("Anfitrião" if not i else "Convidado") if host_setup else _distribution.devices[i]
		elif i < count:
			label = "Bot"
		box(Rect2(216, y, 241, 29), Color("0c2127"), SLOT[i] if i < count else EDGE)
		write("P%d" % (i + 1), 225, y + 21, SLOT[i] if i < count else MUTED, 2)
		write(label, 268, y + 18, TEXT if i < count else MUTED)
	if status:
		write(status, 216, 227, RED)
	if not coop and not host_setup:
		var v_count := Variants.count_active(config.get("variants", {}))
		var v_label := "Mods (%d)" % v_count if v_count > 0 else "Modificadores"
		_button("back", "Voltar", Rect2(23, 240, 48, 18))
		_button("variants", v_label, Rect2(75, 240, 82, 18))
		_button("guide", "Guia", Rect2(161, 240, 46, 18))
	else:
		_button("back", "Voltar", Rect2(23, 240, 56, 18))
		_button("guide", "Como jogar", Rect2(84, 240, 70, 18))
	_button("go", "Escolher arqueiros", Rect2(337, 238, 120, 21), true)
	write("RB / F5 · Avançar" if using_pad else "F5 · Avançar", 218, 253, PALE)


static func _card(i: int) -> Rect2:
	return Rect2(23 + i * 110, 62, 104, 159)


func _archers() -> void:
	var count: int = config.humans + config.bots
	var teams: bool = config.mode == "team_deathmatch"
	var tip := "← → Trocar   ·   ↑ ↓ Posição   ·   Confirmar para ficar pronto"
	if teams:
		tip += "   ·   X/T: time"
	_heading("Escolha seu arqueiro", tip)
	for i in 4:
		var r := _card(i)
		var x := r.get_center().x
		var key := "p%d" % i
		var hot := focus == key
		var tint: Color = SLOT[i] if i < count else EDGE
		box(r, Color("132e33") if hot else Color("091c23ed"), GOLD if hot else tint, 2 if hot else 1)
		fill(r.position.x + 3, 65, 98, 16, tint)
		write(("P" if i < config.humans or i >= count else "BOT ") + str(i + 1), x, 77, DARK, 1, CENTER)
		if i >= count:
			gem(Vector2(x, 133), 5, EDGE)
			write("Vaga livre", x, 163, MUTED, 1, CENTER)
			continue
		var hero: String = config.characters[i]
		items.append({"id":key, "rect":to_units(r), "cycle":true, "split":x * PX})
		draw_texture_rect(FACES[hero][0], Rect2(x - 26, 85, 52, 52), false)
		chevron(Vector2(x - 40, 111), false, GOLD if hot else tint)
		chevron(Vector2(x + 40, 111), true, GOLD if hot else tint)
		write(HERO[hero][0], x, 149, PALE, 1, CENTER)
		var device := "Automático"
		if i < config.humans:
			device = ("Anfitrião" if not i else "Convidado") if host_setup else _distribution.devices[i]
		write(device.replace("  ·  ", " · "), x, 162, TEXT, 1, CENTER)
		var done: bool = i >= config.humans or confirmed[i]
		var state := "Bot" if i >= config.humans else "Pronto" if done else "Confirmar"
		if teams:
			state += " · " + ("Azul" if not config.teams[i] else "Rubi")
		box(Rect2(x - 47, 201, 94, 16), Color("123e38") if done else Color("362c22"), tint)
		write(state, x, 213, Color("aff1b5") if done else GOLD, 1, CENTER)
	_present_archers()
	_button("back", "Voltar", Rect2(23, 236, 62, 21))
	write(status if status else ("Start · Avançar" if using_pad else "F5 · Avançar"), 204, 250, RED if status else TEXT, 1, CENTER)
	_button("go", "Mapa do mundo" if _is_coop_config() else "Escolher arena", Rect2(337, 236, 120, 21), true)


func _confirm_slot(requested: int) -> void:
	var slot := _archer_slot(requested)
	if slot < 0 or slot >= config.humans:
		return
	if not host_setup and _distribution.devices[slot] == "Sem controle":
		return
	confirmed[slot] = not confirmed[slot]
	status = ""
	command.emit("accept")
	_set_focus("go" if _pending() == -1 else "p%d" % slot)
	queue_redraw()


func _pending() -> int:
	for i in config.humans:
		if not confirmed[i]:
			return i
	return -1


func _present_archers() -> void:
	# Share the arena's renderer and atlas. Only the small preview redraws
	# between menu actions, and no physics or AI run on this screen.
	_preview_time = _clock
	var actors := []
	var count: int = config.humans + config.bots
	for i in count:
		var hero: String = config.characters[i]
		var action := "idle"
		var t := _clock if prefs.motion else 0.0
		if prefs.motion and focus == "p" + str(i):
			t = fposmod(_clock - _pose_start, 3.8)
			if t < .86:
				action = "run"
			elif t < 1.85:
				action = "aim"
				t -= .86
			elif t < 2.06:
				action = "shoot"
				t -= 1.85
		var r := _card(i)
		# Feet on a whole pixel, left of the arrows.
		var feet := Vector2(r.get_center().x, 199) * PX
		actors.append({"id":i,"hero":hero,"action":action,"anim":t,"pos":feet - Vector2(0, Cast.R.HALF.y),
				"half":Cast.R.HALF,"alive":true,"grounded":true,"facing":1,"invuln":0.0,
				"aim":Vector2.RIGHT,"vel":Vector2(410,0)})
	_preview.present({"phase":"preview","fighters":actors,"echoes":[]}, _clock if prefs.motion else 0.0)


## Only the background painting, never a playable layout or its thumbnail.
static func scenery_for(id: String) -> Texture2D:
	var key: String = Landscape.THEMES.get(id, id)
	if key.begins_with("ice"):
		return Landscape.ICE.get(key, Landscape.ICE.ice_hall)[0]
	return Landscape.BACKDROPS.get(key, Landscape.BACKDROPS.moss)


func _scenery(r: Rect2, tint := Color.WHITE) -> void:
	var tex := scenery_for(config.map)
	var size := Vector2(416, 234) if tex == Landscape.BACKDROPS.totem else Vector2(672, 378)
	size *= Landscape.D
	var origin := Vector2((tex.get_width() - size.x) * .5, 40 * Landscape.D)
	draw_texture_rect_region(tex, r, Rect2(origin, size), tint)


func _landmark(r: Rect2) -> void:
	box(r.grow(1), INK, GOLD)
	_scenery(r)


const CHART := preload("res://art/ui/px/chart.png")
const ROUTE := [Vector2(34, 95), Vector2(63, 65), Vector2(100, 78), Vector2(142, 35),
		Vector2(155, 66), Vector2(198, 101), Vector2(216, 49), Vector2(255, 26),
		Vector2(285, 54), Vector2(319, 89), Vector2(355, 75), Vector2(395, 36)]


func _world() -> void:
	var route := ROUTE
	var index: int = config.stage - 1
	var title := Campaign.stage_name_for(config.stage)
	var reached := _unlocked(config.hardcore)
	var label := "Fenda"
	match campaign_expedition:
		"gauntlet":
			route = [ROUTE[2], ROUTE[9]]
			label = "Horda"
			index = campaign_gauntlet_idx
			title = Campaign.GAUNTLETS[config.gauntlet].name
		"dark_world":
			route = [ROUTE[1], ROUTE[3], ROUTE[5], ROUTE[8], ROUTE[11]]
			label = "Ato"
			index = campaign_dw_idx
			title = DarkWorld.get_campaign(config.dark_world).title
	var progress := "Escolha livre"
	if campaign_expedition == "fendas":
		progress = "Progresso: %d/12   ·   Escolha livre" % reached
	else:
		reached = route.size()
	var difficulty: String = DarkWorld.DIFFICULTY_TITLES[DarkWorld.DIFFICULTY_IDS[config.difficulty_tier]]
	_heading(EXPEDITION_LABELS[campaign_expedition], difficulty + "   /   " + progress)
	var origin := Vector2(24, 60)
	box(Rect2(23, 59, 434, 134), DARK, GOLD)
	draw_texture_rect(CHART, Rect2(origin, CHART.get_size()), false)
	for i in range(1, route.size()):
		var start: Vector2 = route[i-1]
		var steps := ceili(start.distance_to(route[i]) / 5)
		for j in steps:
			var pos := origin + start.lerp(route[i], float(j) / steps).round()
			disc(pos, 2, INK)
			disc(pos, 1, GOLD if i < reached else MUTED)
	for i in route.size():
		var pos: Vector2 = origin + route[i]
		var tone := GOLD if index == i else Color("b5ed7c") if i < reached else MUTED
		if index == i:
			ring(pos, 13, INK)
			ring(pos, 12, GOLD)
			gem(pos + Vector2(0,-17), 3, GOLD)
		disc(pos, 10, INK)
		disc(pos, 9, tone)
		disc(pos, 8, tone if index == i else DARK)
		write(str(i + 1), pos.x, pos.y + 4, DARK if index == i else tone, 1, CENTER)
	_row("stage", "%s %02d / %02d" % [label, index + 1, route.size()], title, Rect2(90, 201, 300, 22), 210)
	_button("back", "Voltar", Rect2(23, 236, 70, 22))
	write("← → Escolher destino", 214, 251, PALE, 1, CENTER)
	_button("go", "Começar", Rect2(337, 236, 120, 22), true)


func _arena_page() -> void:
	var choices: Array = Protocol.MAPS if host_setup else MAPS.keys()
	var index := choices.find(config.map)
	_heading("Escolha a arena", "%s   /   %d participantes" % [MODES[config.mode], config.humans + config.bots])
	_landmark(Rect2(120, 60, 240, 135))
	for i in choices.size():
		gem(Vector2(240 + (i - (choices.size() - 1) * .5) * 12, 186), 3 if i == index else 2, GOLD if i == index else TEXT, i != index)
	_row("map", "%02d / %02d" % [index + 1, choices.size()], MAPS[config.map], Rect2(105, 201, 270, 22), 204)
	_button("back", "Voltar", Rect2(23, 236, 70, 22))
	_button("go", "Criar sala" if host_setup else "Assistir" if not config.humans else "Começar", Rect2(337, 236, 120, 22), true)
	write(status if status else "Esquerda e direita para escolher", 215, 251, RED if status else PALE, 1, CENTER)


func _settings() -> void:
	_heading("Opções", "Mira em oito direções. Veja os botões em Como jogar.")
	var titles := {"layout":"Teclado de P1", "pad_layout":"Esquema do controle", "icons":"Ícones do controle",
		"rumble":"Vibração", "music":"Música", "sfx":"Efeitos sonoros", "muted":"Silenciar tudo",
		"fullscreen":"Tela cheia", "vsync":"Sincronização vertical",
		"motion":"Efeitos de movimento", "names":"Nomes sobre os arqueiros"}
	var keys := titles.keys()
	if combo:
		keys.erase("layout")
		keys.erase("fullscreen")
	var step := 17 if combo else 15
	for i in keys.size():
		var k: String = keys[i]
		var value := ""
		if k == "layout":
			value = LAYOUT_LABEL[prefs[k]]
		elif k == "pad_layout":
			value = PadStyle.SCHEMES[prefs[k]]
		elif k == "icons":
			value = PadStyle.NAMES[prefs[k]]
			if prefs.icons == "auto":
				value += "  ·  " + PadStyle.NAMES[pad_family]
		elif k in ["music", "sfx"]:
			value = "%d%%" % (prefs[k] * 10)
		else:
			value = "Sim" if prefs[k] else "Não"
		_row(k, titles[k], value, Rect2(78, 57 + i * step, 324, step - 1), 156)
	_button("back", "Voltar", Rect2(78, 230, 86, 18))
	_button("test_pad", "Testar controles", Rect2(172, 230, 136, 18))
	if using_pad:
		pad_glyph("y", Vector2(190, 239), pad_family)
	_button("credits", "Créditos", Rect2(316, 230, 86, 18))
	_bottom_hint()


func _guide() -> void:
	if using_pad:
		_controller_guide()
		return
	_heading("Como jogar", "Um acerto elimina. Atravesse qualquer borda para voltar pelo lado oposto.")
	box(Rect2(23, 57, 434, 110), Color("071c20f2"), EDGE)
	var platform: bool = prefs.layout == "platform"
	var classic: bool = prefs.layout == "classic"
	var columns := [
		["AÇÃO", "Andar e mirar", "Pular", "Atirar", "Esquivar", "Corpo a corpo", "Poder", "Pausar"],
		["P1   /   " + str(LAYOUT_LABEL[prefs.layout]).to_upper(), "WASD" if classic else ("A, D e mouse" if platform else "WASD e mouse"), "W" if platform else "Espaço", "Q" if classic else "Clique esquerdo", "Espaço" if platform else "Shift esquerdo", "E" if classic else "E ou clique direito", "R", "Esc"],
		["P2   /   TECLADO", "IJKL", "Enter", "Ctrl direito", "Shift direito ou M", "Alt direito", "P", "Esc"],
		["CONTROLE", "Mira em 8 direções", "a", "x", "lb", "b", "y", "menu"],
	]
	for row in 8:
		var y := 59 + row * 13
		if row % 2 == 1:
			fill(25, y, 430, 13, Color("87cac70e"))
		for col in 4:
			if col == 3 and row >= 2:
				_guide_icons(row, Vector2(363, y + 6))
				continue
			var tone := GOLD if row == 0 else PALE if col == 0 else TEXT
			write(columns[col][row], [32, 124, 248, 357][col], y + 10, tone)
	var tips := [
		["Recupere as flechas", "Segure para mirar e solte para disparar. Pegue as cravadas ou esquive em direção às que estiverem voando."],
		["Domine o impulso", "Pule na esquiva junto ao chão ou à parede. Segure o pulo para subir mais. Use a queda para pisar em um rival."],
		["Escolha a hora certa", "Corte flechas com o golpe corpo a corpo. Seu poder volta em 10 segundos. A joia dourada no placar indica quando usar."],
	]
	for i in 3:
		var x := 24 + i * 148
		gem(Vector2(x + 2, 177), 2, GOLD)
		write(tips[i][0], x + 8, 181, GOLD)
		paragraph(tips[i][1], x, 193, 140, TEXT, 10)
	_button("back", "Voltar", Rect2(23, 240, 70, 18), true)
	_bottom_hint()


func _dialog(title: String, sub: String, top: float, height: float, w := 204.0) -> float:
	var left := 240 - roundf(w * .5)
	box(Rect2(left, top, w, height), Color("071a1dfa"), Color("bfaa73"), 2)
	divider(240, top + 9, roundi(w * .25))
	write(title, 240, top + 32, PALE, 2, CENTER, CLEAR, INK)
	var y := top + 45
	for line in wrap_text(sub, int(w - 16)):
		write(line, 240, y, MUTED, 1, CENTER)
		y += 10
	return y


func _pause() -> void:
	var sub := "O outro jogador continua na arena." if in_duel else "O combate espera por você."
	_dialog("Duelo em rede" if in_duel else "Pausa", status if status else sub, 56, 158)
	for i in 4:
		_button(["continue","guide","settings","home"][i], ["Continuar","Como jogar","Opções","Sair da partida"][i],
				Rect2(170, 111 + 22 * i, 140, 18), i == 0)


func _result() -> void:
	var winner: int = match_state.winner
	var f: Dictionary = match_state.fighters[winner] if winner >= 0 else {}
	var title: String = "Empate" if f.is_empty() else HERO[f.hero][0] + " venceu"
	var coop: bool = match_state.mode in ["campaign", "dark_world"]
	var is_tdm: bool = match_state.mode == "team_deathmatch"
	if is_tdm:
		var wt: int = int(match_state.get("winner_team", -1))
		title = "Equipe %s venceu!" % TEAM_NAMES[wt] if wt >= 0 and wt < 2 else "Empate"
	var caption: String
	if coop:
		var kind: String = str(match_state.get("campaign_kind", "classic"))
		var tier := clampi(int(match_state.get("difficulty_tier", 1 if bool(match_state.get("hardcore", false)) else 0)), 0, 2)
		var diff_name: String = DarkWorld.DIFFICULTY_TITLES[DarkWorld.DIFFICULTY_IDS[tier]]
		if match_state.cleared:
			title = "Mundo das Fendas vencido!" if kind == "dark_world" else ("Gauntlet superado!" if kind == "gauntlet" else "Fendas seladas!")
		else:
			title = "Fim da expedição"
		if kind == "dark_world":
			caption = "%s  /  %s  /  Sala %d" % [match_state.stage_name, diff_name, match_state.round]
		else:
			caption = "%s  /  %s  /  Onda %d" % [match_state.stage_name, diff_name, match_state.wave]
	else:
		caption = MAPS.get(match_state.map, match_state.map) + "    /    " + MODES.get(match_state.mode, match_state.mode)
	var count: int = match_state.fighters.size()
	var awards: Array = match_state.get("awards", [])
	var show_awards := not coop and not awards.is_empty()
	var award_rows := mini(awards.size(), 4) if show_awards else 0
	var height := 117 + 18 * count + (14 + award_rows * 11 if show_awards else 0)
	var top := clampf(130.0 - roundf(height * .5), 8.0, 60.0)
	_dialog(title, caption, top, height, 344)
	for j in 4:
		write(["Pontos", "Abates", "Capturas", "Pisões"][j], 246 + j * 41, top + 62, GOLD, 1, CENTER)
	for i in count:
		var fighter: Dictionary = match_state.fighters[i]
		var hero: String = fighter.hero
		var y := top + 66 + i * 18
		var tint_c: Color = TEAMS[fighter.team] if is_tdm and int(fighter.get("team", -1)) >= 0 else SLOT[i]
		fill(78, y, 324, 17, Color(tint_c, .16 if winner == i else .05))
		face(hero, Vector2(79, y + 1), true)
		write(("P%d" if fighter.human else "BOT %d") % (i + 1), 100, y + 12, tint_c)
		write(HERO[hero][0], 134, y + 12, PALE)
		for j in 4:
			var stat := str(fighter[["score", "kills", "catches", "stomps"][j]])
			write(stat, 246 + j * 41, y + 12, GOLD if j == 0 else TEXT, 1, CENTER)
	var next_y := top + 72 + 18 * count
	if show_awards:
		write("PRÊMIOS DA PARTIDA", 84, next_y + 4, GOLD)
		next_y += 10
		for k in award_rows:
			var aw: Dictionary = awards[k]
			var pid: int = clampi(int(aw.get("player", 0)), 0, 3)
			var ptag := ("P%d" if match_state.fighters[pid].human else "B%d") % (pid + 1)
			tiny(ptag, 84, next_y + 7, SLOT[pid])
			write(str(aw.get("name", "")), 104, next_y + 8, PALE)
			tiny(str(aw.get("value", "")), 396, next_y + 7, HINT, RIGHT)
			next_y += 11
		next_y += 4
	var again := ("Jogar de novo" if match_state.cleared else "Repetir fase") if coop else "Revanche"
	_button("again", again, Rect2(110, next_y, 120, 19), true)
	if can_replay:
		_button("replay", "Rever último lance", Rect2(238, next_y, 132, 19))
	_button("home", "Voltar ao menu", Rect2(175, next_y + 22, 130, 16), false, true)
	if status:
		write(status, 240, next_y - 3, HINT, 1, CENTER)


func _network() -> void:
	if _keypad:
		_number_pad()
		return
	if page == "waiting":
		var y := _dialog("Duelo em rede", status, 78, 116, 288)
		write("UDP  ·  %d" % server_port, 240, maxf(140, y + 4), HINT, 1, CENTER)
		_button("back", "Cancelar", Rect2(174, 162, 132, 18))
		return
	_dialog("Duelo em rede", "Conecte dois computadores pela rede local ou privada.", 45, 183, 300)
	_button("host", "Criar uma sala", Rect2(160, 98, 160, 19), true)
	divider(240, 126, 33)
	write("IP DO ANFITRIÃO", 160, 140, GOLD)
	var field := Rect2(160, 143, 160, 18)
	items.append({"id":"ip","rect":to_units(field),"cycle":false})
	box(field, Color("10292d"), GOLD if focus == "ip" else EDGE)
	var hint := "Abrir teclado numérico" if using_pad else "Digite o endereço IPv4"
	write(address if address else hint, 166, 156, TEXT if address else MUTED)
	if focus == "ip" and not using_pad and fmod(_clock, 1.0) < .55:
		fill(167 + measure(address), 148, 1, 9, GOLD if address else MUTED)
	_button("join", "Entrar na sala", Rect2(160, 166, 160, 18))
	write(status if status else "A sala usa a porta UDP %d." % server_port, 240, 198, RED if status else MUTED, 1, CENTER)
	_button("back", "Voltar", Rect2(175, 204, 130, 17), false, true)


func _confirm() -> void:
	_dialog("Sair do jogo?", "As preferências ficam salvas.", 83, 102)
	_button("back", "Continuar", Rect2(152, 145, 83, 19), true)
	_button("exit", "Sair", Rect2(245, 145, 83, 19))


func _credits() -> void:
	_dialog("The Last Arrow", "Uma criação de Lucas Oliveira", 50, 171, 300)
	var lines := ["Mizu  /  Storm Dragon", "Música    ·    Iron Dragon",
			"Motor    ·    Godot Engine", "Tipografia    ·    Ark Pixel Font, de TakWolf",
			"e Micro 5, de Sarah Cadigan-Fried", "Licenças disponíveis na pasta licenses do jogo."]
	for i in lines.size():
		write(lines[i], 240, 111 + i * 12 + (3 if i == 5 else 0), TEXT, 1, CENTER)
	_button("back", "Voltar", Rect2(191, 189, 98, 19))


func _move(step: int) -> void:
	if items.is_empty():
		return
	var nav: Array = items.filter(func(i): return not i.get("mouse_only", false))
	if nav.is_empty():
		return
	var current := nav.find_custom(func(item): return item.id == focus)
	_set_focus(nav[posmod(current + step, nav.size())].id)


func _set_focus(id: String) -> void:
	if focus != id:
		focus = id
		_pose_start = _clock
		command.emit("navigate")
		queue_redraw()


func _cycle(choices: Array, value: Variant, step: int) -> Variant:
	return choices[posmod(choices.find(value) + step, choices.size())]


# Human cards belong to their local pad, not to whoever moved the shared focus.
# Keyboard/mouse, bots and the network host still use the selected card.
func _archer_slot(requested: int) -> int:
	if host_setup or not using_pad or requested >= config.humans:
		return requested
	var slot := Players.slot_for_pad(_distribution.pads, last_pad)
	if slot < 0:
		status = "Controle sem jogador."
		queue_redraw()
	return slot


func _adjust(id: String, direction: int) -> void:
	command.emit("navigate")
	if page == "settings":
		match id:
			"layout":
				prefs.layout = _cycle(Preferences.LAYOUTS, prefs.layout, direction)
			"pad_layout":
				prefs.pad_layout = _cycle(PadStyle.LAYOUTS, prefs.pad_layout, direction)
			"icons":
				prefs.icons = _cycle(PadStyle.FAMILIES, prefs.icons, direction)
				_refresh_pads()
			"music", "sfx":
				prefs[id] = clampi(prefs[id] + direction, 0, 10)
			_:
				prefs[id] = not prefs[id]
		command.emit("preferences")
	elif page == "world" and id == "stage":
		match campaign_expedition:
			"gauntlet":
				campaign_gauntlet_idx = posmod(campaign_gauntlet_idx + direction, GAUNTLET_ORDER.size())
			"dark_world":
				campaign_dw_idx = posmod(campaign_dw_idx + direction, DarkWorld.ORDER.size())
			_:
				config.stage = 1 + posmod(config.stage - 1 + direction, Campaign.TOTAL_STAGES)
		_sync_campaign_config()
	elif page == "arena" and id == "map":
		config.map = _cycle(Protocol.MAPS if host_setup else MAPS.keys(), config.map, direction)
	elif page == "archers" and id.begins_with("p"):
		var slot := _archer_slot(int(id.substr(1)))
		if slot < 0:
			return
		focus = "p%d" % slot
		confirmed[slot] = false
		config.characters[slot] = _cycle(HEROES, config.characters[slot], direction)
		_pose_start = _clock
		status = ""
	elif page == "setup":
		match id:
			"mode":
				if _is_coop_config():
					var cur_tier := clampi(int(config.get("difficulty_tier", 1 if bool(config.get("hardcore", false)) else 0)), 0, 2)
					var next_tier := posmod(cur_tier + direction, 3)
					config["difficulty_tier"] = next_tier
					config["hardcore"] = next_tier >= 1
					if campaign_expedition == "fendas":
						config.stage = _unlocked(config.hardcore)
					_sync_campaign_config()
				else:
					config.mode = _cycle(Protocol.MODES if host_setup else LOCAL_MODES, config.mode, direction)
			"expedition":
				campaign_expedition = _cycle(EXPEDITIONS, campaign_expedition, direction)
				if campaign_expedition == "fendas":
					config.stage = _unlocked(bool(config.get("hardcore", false)))
				_sync_campaign_config()
			"difficulty": config.difficulty = _cycle(DIFFICULTY.keys(), config.difficulty, direction)
			"target": config.target = _cycle([3, 5, 7], config.target, direction)
			"match_length":
				var lengths := ["instant", "quick", "standard", "epic", "timed"]
				config["match_length"] = _cycle(lengths, str(config.get("match_length", "standard")), direction)
			"humans":
				var total: int = config.bots + config.humans
				if _is_coop_config():
					config.humans = 1 + posmod(config.humans - 1 + direction, 4)
				else:
					config.humans = posmod(config.humans + direction, 5)
					config.bots = maxi(0, total - config.humans)
				_refresh_pads()
			"bots":
				var low := maxi(0, 2 - config.humans)
				config.bots = low + posmod(config.bots - low + direction, 5 - config.humans - low)
		status = ""
	queue_redraw()


func _back() -> void:
	match page:
		"title": open("confirm")
		"pause": command.emit("continue")
		"guide", "settings": open(previous)
		"credits", "test_pad": open("settings")
		"variants", "archers": open("setup")
		"arena", "world": open("archers")
		"waiting": command.emit("cancel_network")
		"setup": open("lan" if host_setup else "title")
		"result": command.emit("home")
		_: open("title")


func _activate(id: String) -> void:
	command.emit("accept")
	if page == "variants":
		_activate_variant_item(id)
		return
	match id:
		"play": open("setup")
		"campaign": _campaign_setup()
		"guide", "settings", "credits", "lan", "test_pad", "variants": open(id)
		"host": open("setup")
		"back": _back()
		"quit": open("confirm")
		"go":
			if not host_setup and _distribution.get("missing", 0) > 0:
				status = "Conecte os controles ou reduza os jogadores."
				queue_redraw()
			elif page == "setup":
				open("archers")
			elif _pending() >= 0:
				var missing := _pending()
				open("archers", "P%d ainda não confirmou" % (missing + 1))
				focus = "p%d" % missing
			elif page == "archers":
				open("world" if _is_coop_config() else "arena")
			else:
				command.emit("host" if host_setup else "start")
		"ip", "join":
			if using_pad and (id == "ip" or not address.is_valid_ip_address()):
				_digit = 0
				_saved_ip = address
				_select_all_ip = not address.is_empty()
				_keypad = true
				status = ""
				_stop_repeat()
				queue_redraw()
				return
			if address.is_valid_ip_address() and not address.contains(":"):
				command.emit("join")
			else:
				_set_focus("ip")
				status = "Digite o IPv4 de quem criou a sala."
				queue_redraw()
		_: command.emit(id)


func _key(action: String) -> void:
	if _keypad:
		_digit_key(action)
		return
	if action == "back":
		command.emit("navigate")
		_back()
		return
	if page == "variants" and _variant_key(action):
		return
	if page in ["arena", "world"] and action in ["left", "right"]:
		_set_focus("go")
		_adjust("stage" if page == "world" else "map", -1 if action == "left" else 1)
		return
	if page == "archers" and focus.begins_with("p"):
		if action == "confirm":
			_confirm_slot(int(focus.substr(1)))
			return
		if action in ["left", "right"]:
			_adjust(focus, -1 if action == "left" else 1)
			return
	if action == "quick" and page in ["setup", "archers", "arena", "world"]:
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
	if page == "test_pad" and (e is InputEventJoypadMotion or e is InputEventJoypadButton):
		if not pad_check.probes.has(e.device):
			return
		if e is InputEventJoypadButton and e.pressed:
			use_pad(e.device)
			if e.button_index == JOY_BUTTON_START:
				_key("back")
				return
			if e.button_index == JOY_BUTTON_BACK:
				pad_check.pulse()
		elif e is InputEventJoypadMotion and absf(e.axis_value) >= .65:
			use_pad(e.device)
		pad_check.feed(e)
		return
	if e is InputEventMouseMotion or e is InputEventMouseButton:
		if combo or _keypad:
			return
		if using_pad and e is InputEventMouseMotion and e.relative.length_squared() < 16:
			return
		if e is InputEventMouseMotion and _last_motion.distance_to(e.position) < 2:
			return
		_last_motion = e.position
		if using_pad:
			using_pad = false
			_stop_repeat()
			queue_redraw()
		if e is InputEventMouseButton and not e.pressed:
			return
		for idx_i in range(items.size() - 1, -1, -1):
			var item: Dictionary = items[idx_i]
			var r: Rect2 = item.rect
			if not r.has_point(e.position):
				continue
			if not item.get("mouse_only", false):
				_set_focus(item.id)
			if e is InputEventMouseButton:
				if page == "archers" and item.cycle and e.button_index == MOUSE_BUTTON_LEFT and e.position.y >= 201 * PX:
					_confirm_slot(int(item.id.substr(1)))
				elif item.cycle:
					var left: bool = e.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP] or (e.button_index == MOUSE_BUTTON_LEFT and e.position.x < item.split)
					_adjust(item.id, -1 if left else 1)
				elif e.button_index == MOUSE_BUTTON_LEFT:
					if item.id == "ip":
						_select_all_ip = true
					else:
						_activate(item.id)
			return
	elif e is InputEventKey and e.pressed:
		if combo or _keypad:
			return
		if using_pad:
			using_pad = false
			_stop_repeat()
			queue_redraw()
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
			KEY_Q:
				if page == "variants":
					_key("tab_prev")
			KEY_E:
				if page == "variants":
					_key("tab_next")
			KEY_T:
				if page == "archers" and config.mode == "team_deathmatch" and focus.begins_with("p"):
					_toggle_team(int(focus.substr(1)))
			KEY_1, KEY_2, KEY_3, KEY_4:
				if page == "variants":
					_toggle_focused_variant_player(e.keycode - KEY_1)
	elif e is InputEventJoypadButton:
		_pad_button(e)
	elif e is InputEventJoypadMotion:
		_pad_motion(e)


func _guide_icons(row: int, p: Vector2) -> void:
	var keys: Array = [[], [], ["a"], ["x"], ["lb", "rb", "lt", "rt"], ["b"], ["y"], ["menu"]][row]
	if prefs.pad_layout == "triggers":
		keys = {2:["a", "lt"], 3:["x", "rt"], 4:["lb"], 6:["y", "rb"]}.get(row, keys)
	for key: String in keys:
		var w := glyph_width(key)
		pad_glyph(key, p + Vector2((w - 1) * .5, 0), pad_family)
		if key == "menu":
			write(PadStyle.label(key, pad_family), p.x + w + 4, p.y + 4, MUTED)
		p.x += w + 3


func _controller_guide() -> void:
	var scheme: String = PadStyle.SCHEMES[prefs.pad_layout]
	_heading("Como jogar", PadStyle.NAMES[pad_family] + "    /    " + scheme + "    ·    Um acerto elimina. Atravesse uma borda para voltar pela outra.")
	box(Rect2(23, 57, 274, 176), Color("071c20f2"), EDGE)
	box(Rect2(302, 57, 155, 176), Color("071c20f2"), EDGE)
	write("COMANDOS", 33, 70, GOLD)
	write("MIRA DIRECIONAL", 312, 70, GOLD)
	var actions := ["Andar e mirar", "Mirar sem mudar a corrida", "Pular", "Segurar para mirar e soltar para atirar",
			"Esquivar e capturar flechas", "Golpe corpo a corpo", "Poder especial", "Pausar"]
	for i in actions.size():
		var y := 84 + i * 18
		if i % 2 == 0:
			fill(26, y - 8, 268, 17, Color("87cac70e"))
		if i == 0:
			pad_glyph("dpad", Vector2(36, y), pad_family)
			pad_glyph("left", Vector2(52, y), pad_family)
		elif i == 1:
			pad_glyph("right", Vector2(36, y), pad_family)
		else:
			_guide_icons(i, Vector2(30, y))
		write(actions[i], 112, y + 4, PALE)
	var origin := Vector2(379, 108)
	for i in 8:
		var d := Vector2.from_angle(i * PI / 4)
		var c := GOLD if i == 7 else FINE
		for step in range(11, 26):
			fill(roundf(origin.x + d.x * step), roundf(origin.y + d.y * step), 1, 1, c)
		gem((origin + d * 28).round(), 2, c)
	pad_glyph("left", origin, pad_family)
	write("8 direções", 379, 149, PALE, 1, CENTER)
	fill(312, 155, 135, 1, Color(GOLD, .35))
	var tips := ["Segure o tiro, escolha a direção e solte.",
			"Pule após a esquiva para ganhar impulso.",
			"Joia dourada no placar: poder pronto."]
	var y := 167.0
	for tip: String in tips:
		gem(Vector2(313, y - 4), 1, GOLD)
		y = paragraph(tip, 318, y, 134, TEXT, 10) + 2
	_button("back", "Voltar", Rect2(23, 240, 70, 18), true)
	write("Altere os gatilhos e os ícones em Opções.", 102, 253, MUTED)
	hints([["b", "Voltar"]], 457, 253, pad_family)


const DIGITS := ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "OK"]


func _number_pad() -> void:
	_dialog("IP do anfitrião", address if address else "Digite o endereço IPv4", 31, 208, 201)
	for i in DIGITS.size():
		var x := 161 + (i % 3) * 55
		var y := 84 + floori(i / 3.0) * 26
		var hot := i == _digit
		box(Rect2(x, y, 49, 22), GOLD if hot else Color("10292d"), PALE if hot else EDGE, 1,
				Color(1, 1, 1, .4) if hot else CLEAR)
		write(DIGITS[i], x + 25, y + 18, DARK if hot else TEXT, 2, CENTER)
	if _select_all_ip and status.is_empty():
		write("Digite para substituir o endereço.", 240, 200, MUTED, 1, CENTER)
	else:
		write(status, 240, 200, RED, 1, CENTER)
	hints([["a", "Escolher"], ["x", "Apagar"], ["b", "Cancelar"], ["menu", "Pronto"]], 240, 222, pad_family, CENTER)


func _digit_key(action: String) -> void:
	status = ""
	match action:
		"left", "right":
			_digit = _digit - _digit % 3 + posmod(_digit % 3 + (1 if action == "right" else -1), 3)
		"up", "down":
			_digit = posmod(_digit + (3 if action == "down" else -3), DIGITS.size())
		"erase":
			_select_all_ip = false
			address = address.left(-1)
		"back":
			address = _saved_ip
			_keypad = false
			_set_focus("ip")
		"confirm", "quick":
			if action == "quick" or DIGITS[_digit] == "OK":
				if address.is_valid_ip_address() and not address.contains(":"):
					_keypad = false
					_set_focus("join")
				else:
					status = "Confira os quatro números do IP."
			elif _select_all_ip or address.length() < 15:
				address = ("" if _select_all_ip else address) + DIGITS[_digit]
				_select_all_ip = false
	command.emit("navigate" if action in ["up", "down", "left", "right"] else "accept")
	queue_redraw()


func _stop_repeat() -> void:
	_stick = Vector2.ZERO
	_stick_step = ""
	_repeat_action = ""


func _arrow(action: String, pressed: bool) -> void:
	if not pressed:
		if action == _repeat_action:
			_repeat_action = ""
		return
	_repeat_action = action
	_repeat_after = _clock + .38
	_key(action)


func _pad_motion(e: InputEventJoypadMotion) -> void:
	if e.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] or (e.device != last_pad and absf(e.axis_value) < .65):
		return
	if absf(e.axis_value) >= .65:
		use_pad(e.device)
	_stick[0 if e.axis == JOY_AXIS_LEFT_X else 1] = e.axis_value
	var radius := _stick.length()
	var next := ""
	if radius >= .65:
		# A deliberate turn changes direction without passing through centre.
		# Stay on the previous axis near the diagonal to avoid double steps.
		var vertical := absf(_stick.y) >= absf(_stick.x)
		if _stick_step and absf(absf(_stick.y) - absf(_stick.x)) < .14:
			vertical = _stick_step in ["up", "down"]
		if vertical:
			next = "up" if _stick.y < 0 else "down"
		else:
			next = "left" if _stick.x < 0 else "right"
	elif radius >= .34:
		return
	if next == _stick_step:
		return
	_arrow(_stick_step, false)
	_stick_step = next
	if next:
		_arrow(next, true)


const DIRECTIONS := {JOY_BUTTON_DPAD_UP:"up", JOY_BUTTON_DPAD_DOWN:"down",
		JOY_BUTTON_DPAD_LEFT:"left", JOY_BUTTON_DPAD_RIGHT:"right"}


func _pad_button(e: InputEventJoypadButton) -> void:
	if e.pressed:
		use_pad(e.device)
	elif e.device != last_pad:
		return
	if DIRECTIONS.has(e.button_index):
		_arrow(DIRECTIONS[e.button_index], e.pressed)
	elif e.pressed:
		match e.button_index:
			JOY_BUTTON_B: _key("back")
			JOY_BUTTON_A: _key("confirm")
			JOY_BUTTON_X:
				if _keypad:
					_key("erase")
				elif page == "archers" and config.mode == "team_deathmatch" and focus.begins_with("p"):
					var t_slot := _archer_slot(int(focus.substr(1)))
					if t_slot >= 0:
						_toggle_team(t_slot)
				elif page == "variants" and focus.begins_with("v_"):
					_toggle_focused_variant_player(variant_player_cursor)
			JOY_BUTTON_Y:
				if page == "settings":
					_activate("test_pad")
			JOY_BUTTON_START: _key("quick")
			JOY_BUTTON_LEFT_SHOULDER:
				if page in ["setup", "archers"]:
					if page == "archers":
						open("setup")
					_set_focus("mode")
				elif page == "variants":
					_key("tab_prev")
			JOY_BUTTON_RIGHT_SHOULDER:
				if page == "setup":
					_activate("go")
				if page == "archers":
					var slot := _archer_slot(0)
					if slot >= 0:
						status = ""
						_set_focus("p%d" % slot)
				elif page == "variants":
					_key("tab_next")


# --- Equipes, Modificadores (89 Variantes) ------

func _toggle_team(slot: int) -> void:
	if slot < 0 or slot >= 4:
		return
	var teams_arr: Array = config.get("teams", [0, 1, 0, 1]).duplicate()
	while teams_arr.size() < 4:
		teams_arr.append(teams_arr.size() % 2)
	confirmed[slot] = false
	teams_arr[slot] = 1 - int(teams_arr[slot])
	config["teams"] = teams_arr
	command.emit("navigate")
	queue_redraw()


func _variants_page() -> void:
	var vcfg: Dictionary = Variants.normalize(config.get("variants", {}))
	config["variants"] = vcfg
	var active_total := Variants.count_active(vcfg)
	var cat: Dictionary = Variants.CATEGORIES[clampi(variant_cat, 0, Variants.CATEGORIES.size() - 1)]
	var list: Array = Variants.by_category(cat.id)
	_heading("Modificadores (%d/89)" % active_total,
			"Q/E ou LB/RB troca categoria · Enter alterna Global · 1-4 ou Setas ajusta handicap por jogador.")
	# Category tabs row
	var tx := 23.0
	for i in Variants.CATEGORIES.size():
		var c: Dictionary = Variants.CATEGORIES[i]
		var w := 58.0 if i < 6 else 74.0
		var r := Rect2(tx, 55, w, 14)
		var cid := "vcat_%d" % i
		items.append({"id": cid, "rect": to_units(r), "cycle": false})
		var selected := i == variant_cat
		var hot := focus == cid
		box(r, Color("f1bf63") if hot else (Color("1a4440") if selected else Color("091e22")),
				PALE if hot else (GOLD if selected else EDGE))
		tiny(c.name.to_upper(), r.get_center().x, r.position.y + 10,
				DARK if hot else (GOLD if selected else MUTED), CENTER)
		tx += w + 2.0
	# Presets bar
	var px := 23.0
	for i in Variants.PRESETS.size():
		var pr: Dictionary = Variants.PRESETS[i]
		var pw := 84.0
		var r := Rect2(px, 72, pw, 13)
		var pid := "vpre_%d" % i
		items.append({"id": pid, "rect": to_units(r), "cycle": false})
		var hot := focus == pid
		box(r, Color("f1bf63") if hot else Color("0d262b"), GOLD if hot else EDGE)
		tiny(pr.name.to_upper(), r.get_center().x, r.position.y + 9, DARK if hot else PALE, CENTER)
		px += pw + 3.0
	# Variant list (7 visible rows)
	var visible_rows := 7
	var max_scroll := maxi(0, list.size() - visible_rows)
	variant_scroll = clampi(variant_scroll, 0, max_scroll)
	var focused_meta: Dictionary = {}
	for row_i in mini(visible_rows, list.size()):
		var idx := variant_scroll + row_i
		var meta: Dictionary = list[idx]
		var vid := "v_%d" % idx
		var r := Rect2(23, 89 + row_i * 17, 434, 15)
		items.append({"id": vid, "rect": to_units(r), "cycle": false})
		var hot := focus == vid
		if hot:
			focused_meta = meta
		var g_on := Variants.is_global(vcfg, meta.id)
		var any_p := Variants.any_player_active(vcfg, meta.id)
		box(r, RAISED if hot else Color("081d22e8"), GOLD if hot else (HINT if any_p else Color("34524d")))
		write("%02d. %s" % [meta.index, meta.name], 30, r.position.y + 11, PALE if hot else (GOLD if any_p else TEXT))
		var status_txt := "GLOBAL ON" if g_on else ("POR JOGADOR" if any_p else "OFF")
		var status_c := HINT if g_on else (GOLD if any_p else MUTED)
		tiny(status_txt, 344, r.position.y + 10, status_c, RIGHT)
		if meta.per_player:
			for p in 4:
				var p_on := Variants.is_active(vcfg, meta.id, p)
				var pr_box := Rect2(352 + p * 25, r.position.y + 2, 22, 11)
				items.append({"id": "vp_%d_%d" % [idx, p], "rect": to_units(pr_box), "cycle": false, "mouse_only": true})
				box(pr_box, Color(SLOT[p], 0.85) if p_on else Color("071518"),
						PALE if hot and p == variant_player_cursor else (SLOT[p] if p_on else EDGE))
				tiny("P%d" % (p + 1), pr_box.get_center().x, pr_box.position.y + 8,
						DARK if p_on else MUTED, CENTER)
		else:
			tiny("GLOBAL", 448, r.position.y + 10, MUTED, RIGHT)
	# Scroll indicator & Description footer
	box(Rect2(23, 211, 434, 24), Color("06181ce8"), EDGE)
	var desc_line := str(focused_meta.get("desc", "Escolha um modificador para ver seu efeito detalhado."))
	if list.size() > visible_rows:
		tiny("%d-%d de %d" % [variant_scroll + 1, mini(variant_scroll + visible_rows, list.size()), list.size()],
				452, 221, MUTED, RIGHT)
	write(desc_line, 30, 226, PALE)
	_button("back", "Voltar", Rect2(23, 240, 74, 18))


func _toggle_focused_variant_player(slot: int) -> void:
	if not focus.begins_with("v_"):
		return
	var idx := int(focus.substr(2))
	var cat: Dictionary = Variants.CATEGORIES[clampi(variant_cat, 0, Variants.CATEGORIES.size() - 1)]
	var list: Array = Variants.by_category(cat.id)
	if idx < 0 or idx >= list.size():
		return
	var meta: Dictionary = list[idx]
	if meta.per_player:
		config["variants"] = Variants.toggle_player(config.get("variants", {}), meta.id, slot)
		command.emit("accept")
		queue_redraw()


func _activate_variant_item(id: String) -> void:
	if id == "back":
		_back()
		return
	if id.begins_with("vcat_"):
		variant_cat = clampi(int(id.substr(5)), 0, Variants.CATEGORIES.size() - 1)
		variant_scroll = 0
		focus = "v_0"
		queue_redraw()
		return
	if id.begins_with("vpre_"):
		var pidx := clampi(int(id.substr(5)), 0, Variants.PRESETS.size() - 1)
		var preset_id: String = Variants.PRESETS[pidx].id
		config["variants"] = Variants.apply_preset(preset_id)
		queue_redraw()
		return
	if id.begins_with("vp_"):
		var parts := id.split("_")
		if parts.size() == 3:
			var idx := int(parts[1])
			var slot := clampi(int(parts[2]), 0, 3)
			var cat: Dictionary = Variants.CATEGORIES[clampi(variant_cat, 0, Variants.CATEGORIES.size() - 1)]
			var list: Array = Variants.by_category(cat.id)
			if idx >= 0 and idx < list.size() and list[idx].per_player:
				focus = "v_%d" % idx
				variant_player_cursor = slot
				config["variants"] = Variants.toggle_player(config.get("variants", {}), list[idx].id, slot)
				queue_redraw()
		return
	if id.begins_with("v_"):
		var idx := int(id.substr(2))
		var cat: Dictionary = Variants.CATEGORIES[clampi(variant_cat, 0, Variants.CATEGORIES.size() - 1)]
		var list: Array = Variants.by_category(cat.id)
		if idx >= 0 and idx < list.size():
			config["variants"] = Variants.toggle_global(config.get("variants", {}), list[idx].id)
			queue_redraw()


func _variant_key(action: String) -> bool:
	var cat: Dictionary = Variants.CATEGORIES[clampi(variant_cat, 0, Variants.CATEGORIES.size() - 1)]
	var list: Array = Variants.by_category(cat.id)
	match action:
		"tab_prev", "tab_next":
			variant_cat = posmod(variant_cat + (1 if action == "tab_next" else -1), Variants.CATEGORIES.size())
			variant_scroll = 0
			focus = "v_0"
			command.emit("navigate")
			queue_redraw()
			return true
		"up", "down":
			if focus.begins_with("v_"):
				var idx := int(focus.substr(2))
				var step := 1 if action == "down" else -1
				var nxt := idx + step
				if nxt >= 0 and nxt < list.size():
					focus = "v_%d" % nxt
					if nxt < variant_scroll:
						variant_scroll = nxt
					elif nxt >= variant_scroll + 7:
						variant_scroll = nxt - 6
					command.emit("navigate")
					queue_redraw()
					return true
				elif nxt >= list.size():
					focus = "back"
					command.emit("navigate")
					queue_redraw()
					return true
				else:
					focus = "vpre_0"
					command.emit("navigate")
					queue_redraw()
					return true
			elif focus == "back" and action == "up" and not list.is_empty():
				var last_i := list.size() - 1
				variant_scroll = maxi(0, last_i - 6)
				focus = "v_%d" % last_i
				command.emit("navigate")
				queue_redraw()
				return true
		"left", "right":
			if focus.begins_with("v_"):
				var idx := int(focus.substr(2))
				if idx >= 0 and idx < list.size() and list[idx].per_player:
					variant_player_cursor = posmod(variant_player_cursor + (1 if action == "right" else -1), 4)
					config["variants"] = Variants.toggle_player(config.get("variants", {}), list[idx].id, variant_player_cursor)
					command.emit("accept")
					queue_redraw()
					return true
				variant_cat = posmod(variant_cat + (1 if action == "right" else -1), Variants.CATEGORIES.size())
				variant_scroll = 0
				focus = "v_0"
				command.emit("navigate")
				queue_redraw()
				return true
	return false
