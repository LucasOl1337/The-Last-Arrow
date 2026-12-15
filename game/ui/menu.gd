extends "res://ui/palette.gd"

const Players := preload("res://controls/players.gd")
const PadCheck := preload("res://ui/pad_check.gd")
const Cast := preload("res://render/cast.gd")
const Preferences := preload("res://ui/preferences.gd")
const Campaign := preload("res://sim/campaign.gd")
const DarkWorld := preload("res://sim/dark_world.gd")
const Rules := preload("res://sim/rules.gd")
const Variants := preload("res://sim/variants.gd")
const Awards := preload("res://sim/awards.gd")
const Trials := preload("res://sim/trials.gd")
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
	"title": "play", "setup": "go", "settings": "layout", "guide": "back",
	"pause": "continue", "result": "again", "lan": "host", "waiting": "back",
	"confirm": "back", "credits": "back", "test_pad": "back",
	"variants": "v_0", "trials": "tr_0", "archives": "arch_back",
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
var trial_tier := 1
var selected_trial := 0
var archive_tab := 0
var archive_scroll := 0
var _archive_cache := {}
var _trials_cache := {}
var _dw_progress_cache := {}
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
	_distribution = Players.distribution(config.humans, ids, primary_pad, combo)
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
	if next == "archives":
		_archive_cache = Awards.load_archive()
		_trials_cache = Trials.summary()
		_dw_progress_cache = DarkWorld.load_progress()
		archive_scroll = 0
	if next == "trials":
		_trials_cache = Trials.load_progress()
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
	page = next
	_preview.visible = page == "setup"
	_pose_start = _clock
	focus = PAGE_FOCUS.get(next, "back")
	if next == "trials":
		var base := (clampi(trial_tier, 1, 3) - 1) * 16
		var sel := selected_trial if selected_trial >= base and selected_trial < base + 16 else base
		focus = "tr_%d" % sel
	if next == "result" and match_state.get("mode", "") == "trials":
		focus = "next_trial" if int(match_state.get("trial", {}).get("index", 47)) < Trials.CATALOG.size() - 1 else "again"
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
		if page == "setup" and prefs.motion and _clock - _preview_time >= 1.0 / 24.0:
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
		art(backdrop_for(Campaign.THEMES.get(config.map, config.map)), Vector2.ZERO, Color(.5, .6, .57))
		fill(0, 0, GRID.x, GRID.y, Color("061418b4"))
	match page:
		"setup": _setup()
		"variants": _variants_page()
		"trials": _trials_page()
		"archives": _archives_page()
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
	if not _keypad and page in ["variants", "trials", "archives"]:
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
	var title_ids := ["play", "campaign", "lan", "guide", "trials", "archives", "settings", "quit"]
	var title_labels := ["Jogar", "Campanha", "Duelo em rede", "Como jogar", "Provas", "Arquivos", "Opções", "Sair"]
	for i in title_ids.size():
		_button(title_ids[i], title_labels[i], Rect2(176, 113 + i * 16, 128, 14), i == 0, true)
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


## Button in interface pixels. Its click area is kept in 1600×900 units.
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
	write(value, rect.get_center().x, mid + 4, DARK if hot else PALE if primary else TEXT, 1, CENTER,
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
		if campaign_expedition == "dark_world":
			var dw_id: String = DarkWorld.ORDER[clampi(campaign_dw_idx, 0, DarkWorld.ORDER.size() - 1)]
			var camp := DarkWorld.get_campaign(dw_id)
			_heading("Mundo das Fendas", str(camp.subtitle))
			_row("mode", "Desafio", diff_title, Rect2(left, 58, 178, 15), 96)
			_row("stage", "Ato %d/5" % (campaign_dw_idx + 1), str(camp.title), Rect2(left, 76, 178, 15), 130)
		elif campaign_expedition == "gauntlet":
			var gid: String = GAUNTLET_ORDER[clampi(campaign_gauntlet_idx, 0, GAUNTLET_ORDER.size() - 1)]
			var g: Dictionary = Campaign.GAUNTLETS[gid]
			_heading("Campanha  /  Gauntlets", str(g.subtitle))
			_row("mode", "Desafio", diff_title, Rect2(left, 58, 178, 15), 96)
			_row("stage", "Horda %d/2" % (campaign_gauntlet_idx + 1), str(g.name), Rect2(left, 76, 178, 15), 116)
		else:
			_heading("Campanha  /  As 12 Fendas", "Fechem as 12 fendas, da Ponte ao Rei Ceifador. De 1 a 4 jogadores locais, sem fogo amigo.")
			_row("mode", "Desafio", diff_title, Rect2(left, 58, 178, 15), 96)
			_row("stage", "Fenda %d/12" % config.stage, Campaign.stage_name_for(config.stage), Rect2(left, 76, 178, 15), 116)
	else:
		_heading("Duelo em rede" if host_setup else "Montar partida", MODE_INFO[config.mode])
		_row("mode", "Regras", MODES[config.mode], Rect2(left, 58, 178, 15), 116)
		_row("map", "Arena", MAPS[config.map], Rect2(left, 76, 178, 15), 134)
	_map_preview(Rect2(left, 94, 178, 82))
	if coop:
		_row("humans", "Jogadores locais", str(config.humans), Rect2(left, 181, 178, 15), 60)
		_row("expedition", "Expedição", EXPEDITION_LABELS[campaign_expedition], Rect2(left, 199, 178, 15), 102)
		var tier2 := clampi(int(config.get("difficulty_tier", 0)), 0, 2)
		var lives := "Lendário: sem vidas · chefes ferozes." if tier2 >= 2 else (
				"Hardcore: sem vidas extras." if tier2 == 1 else "%d vidas extras por fase." % (2 + config.humans))
		var revive_note := " Reviver aliado ativo." if campaign_expedition in ["dark_world", "gauntlet"] else " Aliados voltam na onda."
		paragraph(lives + revive_note, left, 224, 178, PALE, 10)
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
	write("ARQUEIROS", cx, 67, GOLD)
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
	var dy := _card_spacing(count)
	for i in count:
		var hero: String = config.characters[i]
		var key := "p" + str(i)
		var active := focus == key
		var r := _card(i, count)
		items.append({"id":key, "rect":to_units(r), "cycle":true, "split":(r.end.x - 20) * PX})
		var is_tdm: bool = config.mode == "team_deathmatch"
		var teams_arr: Array = config.get("teams", [0, 1, 0, 1])
		var team_id: int = int(teams_arr[i]) if i < teams_arr.size() else (i % 2)
		var ink: Color = TEAMS[team_id] if is_tdm else SLOT[i]
		box(r, Color("153630") if active else Color("061b20eb"), GOLD if active else Color(ink, .55), 1,
				Color(GOLD, .25) if active else CLEAR)
		var top := r.position.y + floorf((r.size.y - 34) * .5)
		face(hero, Vector2(r.position.x + 4, r.position.y + floorf((r.size.y - 26) * .5)))
		var x0 := r.position.x + 35
		var slot := ("P" if i < config.humans else "BOT ") + str(i + 1)
		if is_tdm:
			slot += " · " + ("AZ" if team_id == 0 else "RB")
		var plate := measure(slot) + 5
		box(Rect2(x0, top + 1, plate, 11), ink, CLEAR)
		write(slot, x0 + 3, top + 10, DARK)
		write(HERO[hero][0], x0 + plate + 4, top + 10, PALE)
		write(HERO[hero][1], x0 + plate + 10 + measure(HERO[hero][0]), top + 10, HERO[hero][3])
		var lines := wrap_text(HERO[hero][2], int(r.end.x - 64 - x0))
		for j in mini(lines.size(), 2):
			write(lines[j], x0, top + 21 + 10 * j, TEXT)
		if i < config.humans:
			var device: String = ("Anfitrião" if i == 0 else "Convidado") if host_setup else _distribution.devices[i]
			# Four rows leave only the space above the selectors free of
			# animation. Keep the controller number readable during every pose.
			if count == 4:
				var short := device.replace("PlayStation", "PS").replace("  ·  ", " · ")
				tiny(short, r.end.x - 4, top + 7, MUTED, RIGHT)
			elif x0 + plate + 15 + measure(HERO[hero][0]) + measure(HERO[hero][1]) + measure(device) > r.end.x - 6:
				tiny(device, r.end.x - 6, top + 9, MUTED, RIGHT)
			else:
				write(device, r.end.x - 6, top + 10, MUTED, 1, RIGHT)
		var y0 := r.position.y + floorf(r.size.y * .5) + (3 if i < config.humans else 0)
		chevron(Vector2(r.end.x - 27, y0), false, GOLD if active else MUTED)
		chevron(Vector2(r.end.x - 11, y0), true, GOLD if active else MUTED)
		gem(Vector2(r.end.x - 19, y0), 1, ink)
	if dy:
		_present_archers()
	var ready_text := "Criar sala" if host_setup else "Assistir" if config.humans == 0 else "Começar"
	var needs: int = 0 if host_setup else _distribution.get("missing", 0)
	if needs > 0:
		ready_text = "Falta 1 controle" if needs == 1 else "Faltam %d controles" % needs
	var info: String = _distribution.get("text", "")
	if not host_setup and config.humans > 0:
		write(info, cx, 235, RED if needs else MUTED)
	if not coop and not host_setup:
		var v_count := Variants.count_active(config.get("variants", {}))
		var v_label := "Mods (%d)" % v_count if v_count > 0 else "Modificadores"
		_button("back", "Voltar", Rect2(23, 240, 48, 18))
		_button("variants", v_label, Rect2(75, 240, 82, 18))
		_button("guide", "Guia", Rect2(161, 240, 46, 18))
	else:
		_button("back", "Voltar", Rect2(23, 240, 56, 18))
		_button("guide", "Como jogar", Rect2(84, 240, 70, 18))
	_button("go", ready_text, Rect2(337, 238, 120, 21), true)
	if using_pad and not status:
		# Start begins the match from anywhere on this page.
		pad_glyph("menu", Vector2(357, 248), pad_family)
		var pad_tip := [["lb", "Regras"], ["rb", "Arqueiros"]]
		if config.mode == "team_deathmatch":
			pad_tip.append(["x", "Time"])
		hints(pad_tip, 212 if not coop and not host_setup else 162, 253, pad_family, LEFT)
	else:
		var tip_str := status if status else ("T: Time  ·  F5: Iniciar" if config.mode == "team_deathmatch" else "F5 · Iniciar")
		write(tip_str, 212 if not coop and not host_setup else 162, 253, RED if status else PALE)


static func _card_spacing(count: int) -> int:
	return 39 if count == 4 else 46 if count == 3 else 56


## Archer card of the setup page, in interface pixels.
static func _card(i: int, count: int) -> Rect2:
	var dy := _card_spacing(count)
	return Rect2(208, 71 + i * dy, 249, dy - 3)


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
		var r := _card(i, count)
		# Feet on a whole pixel, left of the arrows.
		var feet := Vector2(r.end.x - 48, r.end.y - 3) * PX
		actors.append({"id":i,"hero":hero,"action":action,"anim":t,"pos":feet - Vector2(0, Cast.R.HALF.y),
				"half":Cast.R.HALF,"alive":true,"grounded":true,"facing":1,"invuln":0.0,
				"aim":Vector2.RIGHT,"vel":Vector2(410,0)})
	_preview.present({"phase":"preview","fighters":actors,"echoes":[]}, _clock if prefs.motion else 0.0)


## Thumbnail of the chosen arena, baked from the game's backdrop and platforms.
func _map_preview(r: Rect2) -> void:
	if config.map in Campaign.NAMES:
		var origin := r.get_center() - Vector2(80, 36)
		box(r, DARK, EDGE)
		draw_texture_rect(BACKDROPS[Campaign.THEMES[config.map]], Rect2(origin, Vector2(160, 72)), false, Color(.63, .75, .8))
		var rows: Array = Campaign.Maps.LAYOUTS[config.map]
		for y in rows.size():
			for x in rows[y].length():
				var tile: String = rows[y][x]
				if tile in Campaign.Maps.KINDS:
					var ink := HINT if tile == "#" else GOLD if tile == "x" else PALE
					fill(origin.x + x * 5, origin.y + y * 4, 5, 3, ink)
		return
	var image: Texture2D = card_for(config.map)
	var size := image.get_size() * ART_SCALE
	var at := (r.get_center() - size * .5).floor()
	box(r, DARK, Color("72948780"))
	box(Rect2(at - Vector2.ONE, size + Vector2(2, 2)), INK, Color(GOLD, .35))
	art(image, at)


func _settings() -> void:
	_heading("Opções", "O controle usa mira em oito direções. Veja os botões em Como jogar.")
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
		_row(k, titles[k], value, Rect2(97, 57 + i * step, 286, step - 2), 140)
	_button("back", "Voltar", Rect2(97, 230, 81, 18))
	_button("test_pad", "Testar controles", Rect2(186, 230, 108, 18))
	if using_pad:
		pad_glyph("y", Vector2(200, 238), pad_family)
	_button("credits", "Créditos", Rect2(302, 230, 81, 18))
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
	if match_state.get("mode", "") == "trials":
		_trial_result()
		return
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


func _trial_result() -> void:
	var tr: Dictionary = match_state.get("trial", {})
	var medal: String = str(tr.get("medal", "bronze"))
	var medal_name: String = Trials.MEDAL_NAMES.get(medal, "Bronze")
	var medal_c: Color = MEDAL_COLORS.get(medal, GOLD)
	var time_str: String = Trials.format_ms(int(tr.get("elapsed_ms", 0)))
	var title := "Prova Concluída!"
	var sub := "%s   ·   %s" % [str(tr.get("name", "")), Trials.TIER_NAMES.get(int(tr.get("tier", 1)), "")]
	_dialog(title, sub, 38, 186, 300)
	write(time_str, 240, 112, PALE, 2, CENTER, CLEAR, INK)
	gem(Vector2(180, 128), 5, medal_c)
	write("Medalha: " + medal_name, 192, 132, medal_c)
	if bool(tr.get("new_record", false)):
		write("NOVO RECORDE!", 240, 146, HINT, 1, CENTER)
	else:
		write("Recorde: " + Trials.format_ms(int(tr.get("best_ms", 0))), 240, 146, MUTED, 1, CENTER)
	tiny("Ouro %.2fs  ·  Diamante %.2fs  ·  Mestre %.2fs" % [
		float(tr.get("gold_sec", 0.0)), float(tr.get("diamond_sec", 0.0)), float(tr.get("dev_sec", 0.0))
	], 240, 160, TEXT, CENTER)
	var has_next: bool = int(tr.get("index", 47)) < Trials.CATALOG.size() - 1
	if has_next:
		_button("next_trial", "Próxima Prova", Rect2(114, 170, 120, 19), true)
		_button("again", "Repetir Prova", Rect2(246, 170, 120, 19))
	else:
		_button("again", "Repetir Prova", Rect2(180, 170, 120, 19), true)
	_button("trials", "Lista de Provas", Rect2(114, 194, 120, 17))
	_button("home", "Menu Principal", Rect2(246, 194, 120, 17), false, true)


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
	elif page == "setup":
		match id:
			"map": config.map = _cycle(Protocol.MAPS if host_setup else MAPS.keys(), config.map, direction)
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
			"stage":
				match campaign_expedition:
					"gauntlet":
						campaign_gauntlet_idx = posmod(campaign_gauntlet_idx + direction, GAUNTLET_ORDER.size())
					"dark_world":
						campaign_dw_idx = posmod(campaign_dw_idx + direction, DarkWorld.ORDER.size())
					_:
						config.stage = 1 + posmod(config.stage - 1 + direction, Campaign.TOTAL_STAGES)
				_sync_campaign_config()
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
			_:
				var slot := _archer_slot(int(id.substr(1)))
				if slot < 0:
					return
				focus = "p%d" % slot
				config.characters[slot] = _cycle(HEROES, config.characters[slot], direction)
				_pose_start = _clock
		status = ""
	queue_redraw()


func _back() -> void:
	match page:
		"title": open("confirm")
		"pause": command.emit("continue")
		"guide", "settings": open(previous)
		"credits", "test_pad": open("settings")
		"variants": open("setup")
		"trials", "archives": open("title")
		"waiting": command.emit("cancel_network")
		"setup": open("lan" if host_setup else "title")
		"result": command.emit("home")
		_: open("title")


func _activate(id: String) -> void:
	command.emit("accept")
	if page == "variants":
		_activate_variant_item(id)
		return
	if page == "trials":
		_activate_trial_item(id)
		return
	if page == "archives":
		_activate_archive_item(id)
		return
	match id:
		"play": open("setup")
		"campaign": _campaign_setup()
		"trials":
			if page == "result":
				command.emit("open_trials")
			else:
				open("trials")
		"guide", "settings", "credits", "lan", "test_pad", "variants", "archives": open(id)
		"host": open("setup")
		"back", "arch_back": _back()
		"quit": open("confirm")
		"next_trial":
			selected_trial = clampi(int(match_state.get("trial", {}).get("index", 0)) + 1, 0, Trials.CATALOG.size() - 1)
			command.emit("start_trial")
		"go":
			if not host_setup and _distribution.get("missing", 0) > 0:
				status = "Conecte os controles ou reduza os jogadores."
				queue_redraw()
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
	if page == "trials" and _trial_key(action):
		return
	if page == "archives" and _archive_key(action):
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
				if page in ["variants", "trials", "archives"]:
					_key("tab_prev")
			KEY_E:
				if page in ["variants", "trials", "archives"]:
					_key("tab_next")
			KEY_T:
				if page == "setup" and config.mode == "team_deathmatch" and focus.begins_with("p"):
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
				elif page == "setup" and config.mode == "team_deathmatch" and focus.begins_with("p"):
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
				if page == "setup":
					_set_focus("mode")
				elif page in ["variants", "trials", "archives"]:
					_key("tab_prev")
			JOY_BUTTON_RIGHT_SHOULDER:
				if page == "setup":
					var slot := _archer_slot(0)
					if slot >= 0:
						status = ""
						_set_focus("p%d" % slot)
				elif page in ["variants", "trials", "archives"]:
					_key("tab_next")


# --- Equipes, Modificadores (89 Variantes), Provas (48 Trials) & Arquivos ------

func _toggle_team(slot: int) -> void:
	if slot < 0 or slot >= 4:
		return
	var teams_arr: Array = config.get("teams", [0, 1, 0, 1]).duplicate()
	while teams_arr.size() < 4:
		teams_arr.append(teams_arr.size() % 2)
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


func _trials_page() -> void:
	var prog: Dictionary = _trials_cache if not _trials_cache.is_empty() else Trials.load_progress()
	var records: Dictionary = prog.get("records", {})
	var sum := Trials.summary_from(prog)
	_heading("Provas de Precisão (%d/48)" % int(sum.completed),
			"Destrua os alvos rápido. Medalhas: B:%d · O:%d · D:%d · M:%d" % [
				int(sum.bronze), int(sum.gold), int(sum.diamond), int(sum.master)])
	for t: int in [1, 2, 3]:
		var r := Rect2(23 + (t - 1) * 146, 56, 140, 14)
		var tid := "tier_%d" % t
		items.append({"id": tid, "rect": to_units(r), "cycle": false})
		var hot := focus == tid
		var active: bool = trial_tier == t
		box(r, Color("f1bf63") if hot else (Color("1a4440") if active else Color("091e22")),
				PALE if hot else (GOLD if active else EDGE))
		write(Trials.TIER_NAMES[t], r.get_center().x, r.position.y + 10,
				DARK if hot else (GOLD if active else TEXT), 1, CENTER)
	var list := Trials.by_tier(trial_tier)
	var focused_trial: Dictionary = {}
	for i in list.size():
		var info: Dictionary = list[i]
		var col := i / 8
		var row := i % 8
		var r := Rect2(23 + col * 220, 75 + row * 19, 214, 17)
		var btn_id := "tr_%d" % info.index
		items.append({"id": btn_id, "rect": to_units(r), "cycle": false})
		var hot := focus == btn_id
		if hot:
			focused_trial = info
		var rec: Dictionary = records.get(info.id, {})
		var medal: String = str(rec.get("medal", ""))
		var best_ms: int = int(rec.get("best_ms", 0))
		box(r, RAISED if hot else Color("081d22e8"), GOLD if hot else (MEDAL_COLORS.get(medal, EDGE) if not medal.is_empty() else Color("34524d")))
		if not medal.is_empty():
			gem(Vector2(r.position.x + 8, r.position.y + 8), 3, MEDAL_COLORS.get(medal, GOLD))
		else:
			gem(Vector2(r.position.x + 8, r.position.y + 8), 2, EDGE, true)
		write(info.tower_name, r.position.x + 16, r.position.y + 12, PALE if hot else TEXT)
		var right_txt := Trials.format_ms(best_ms) if best_ms > 0 else "%d fl" % int(info.arrows)
		tiny(right_txt, r.end.x - 5, r.position.y + 11, MEDAL_COLORS.get(medal, MUTED) if best_ms > 0 else MUTED, RIGHT)
	if not focused_trial.is_empty():
		var ft_txt := "%s  ·  %d flechas  ·  Ouro %.1fs  ·  Diam %.1fs  ·  Mestre %.2fs" % [
			str(focused_trial.name), int(focused_trial.arrows),
			float(focused_trial.gold_sec), float(focused_trial.diamond_sec), float(focused_trial.dev_sec),
		]
		tiny(ft_txt, 240, 236, PALE, CENTER)
	_button("back", "Voltar", Rect2(23, 240, 74, 18))


func _activate_trial_item(id: String) -> void:
	if id == "back":
		_back()
		return
	if id.begins_with("tier_"):
		trial_tier = clampi(int(id.substr(5)), 1, 3)
		var first_idx := (trial_tier - 1) * 16
		focus = "tr_%d" % first_idx
		queue_redraw()
		return
	if id.begins_with("tr_"):
		selected_trial = clampi(int(id.substr(3)), 0, Trials.CATALOG.size() - 1)
		command.emit("start_trial")


func _trial_key(action: String) -> bool:
	if action in ["tab_prev", "tab_next"]:
		trial_tier = 1 + posmod(trial_tier - 1 + (1 if action == "tab_next" else -1), 3)
		focus = "tr_%d" % ((trial_tier - 1) * 16)
		command.emit("navigate")
		queue_redraw()
		return true
	if action in ["left", "right"] and focus.begins_with("tr_"):
		var idx := int(focus.substr(3))
		var base := (trial_tier - 1) * 16
		var local := idx - base
		if local >= 0 and local < 16:
			var other := local + 8 if local < 8 else local - 8
			focus = "tr_%d" % (base + other)
			command.emit("navigate")
			queue_redraw()
			return true
	return false


func _archives_page() -> void:
	var data: Dictionary = _archive_cache if not _archive_cache.is_empty() else Awards.load_archive()
	var tsum: Dictionary = _trials_cache if not _trials_cache.is_empty() else Trials.summary()
	var unlocked_cnt: int = data.get("awards_unlocked", {}).size()
	_heading("Arquivos", "Estatísticas gerais, 72 prêmios, 48 Provas e histórico.")
	var tab_names := ["Resumo", "Prêmios (%d/72)" % unlocked_cnt, "Provas (%d/48)" % int(tsum.completed), "Histórico"]
	for i in tab_names.size():
		var r := Rect2(23 + i * 109, 56, 105, 14)
		var tid := "atab_%d" % i
		items.append({"id": tid, "rect": to_units(r), "cycle": false})
		var hot := focus == tid
		var active := archive_tab == i
		box(r, Color("f1bf63") if hot else (Color("1a4440") if active else Color("091e22")),
				PALE if hot else (GOLD if active else EDGE))
		tiny(tab_names[i].to_upper(), r.get_center().x, r.position.y + 10,
				DARK if hot else (GOLD if active else TEXT), CENTER)
	box(Rect2(23, 74, 434, 160), Color("071b20ee"), EDGE)
	var totals: Dictionary = data.get("totals", {})
	var kstats: Dictionary = data.get("kill_stats", {})
	match archive_tab:
		0:
			var mins := int(float(data.get("time_played_sec", 0.0)) / 60.0)
			var left_lines := [
				"Partidas concluídas: %d" % int(data.get("matches_played", 0)),
				"Rodadas jogadas: %d" % int(data.get("rounds_played", 0)),
				"Tempo em combate: %d min" % mins,
				"Vitórias: Mizu %d · Storm %d · Kazan %d · Nyx %d" % [
					int(data.get("wins_by_hero", {}).get("mizu", 0)),
					int(data.get("wins_by_hero", {}).get("storm", 0)),
					int(data.get("wins_by_hero", {}).get("kazan", 0)),
					int(data.get("wins_by_hero", {}).get("nyx", 0)),
				],
				"Abates totais: %d   ·   Disparos: %d" % [int(totals.get("Kills", 0)), int(totals.get("Shots", 0))],
				"Capturas aéreas: %d   ·   Pisões: %d" % [int(totals.get("ArrowsCaught", 0)), int(totals.get("Stomps", 0))],
				"Escudos quebrados: %d   ·   Revives: %d" % [int(totals.get("ShieldsBroken", 0)), int(totals.get("Revives", 0))],
				"Prêmios desbloqueados: %d / 72" % unlocked_cnt,
				"Provas concluídas: %d / 48" % int(tsum.completed),
			]
			for i in left_lines.size():
				write(left_lines[i], 34, 90 + i * 15, PALE if i < 3 else TEXT)
			var right_lines := [
				"CAUSAS DE ABATE",
				"Flechas: %d" % int(kstats.get("Arrow", 0)),
				"Raio/Choque: %d" % int(kstats.get("Shock", 0)),
				"Explosões: %d" % int(kstats.get("Explosion", 0)),
				"Pisões: %d" % int(kstats.get("JumpedOn", 0)),
				"Cortina/Miasma: %d" % int(kstats.get("Miasma", 0)),
				"Auto-abates: %d" % int(kstats.get("SelfKills", 0)),
				"Fogo Amigo: %d" % int(kstats.get("TeamKills", 0)),
			]
			for i in right_lines.size():
				write(right_lines[i], 286, 90 + i * 16, GOLD if i == 0 else TEXT)
		1:
			var unlocked: Dictionary = data.get("awards_unlocked", {})
			var per_page := 9
			var max_s := maxi(0, Awards.CATALOG.size() - per_page)
			archive_scroll = clampi(archive_scroll, 0, max_s)
			for i in per_page:
				var idx := archive_scroll + i
				if idx >= Awards.CATALOG.size():
					break
				var aw: Dictionary = Awards.CATALOG[idx]
				var cnt: int = int(unlocked.get(aw.id, 0))
				var y := 88 + i * 16
				gem(Vector2(34, y - 4), 2, GOLD if cnt > 0 else EDGE, cnt == 0)
				write("%02d. %s" % [idx + 1, aw.name], 42, y, GOLD if cnt > 0 else MUTED)
				tiny(aw.desc if cnt > 0 else "???", 210, y - 1, TEXT if cnt > 0 else EDGE)
				tiny("×%d" % cnt if cnt > 0 else "-", 448, y - 1, HINT if cnt > 0 else EDGE, RIGHT)
			tiny("Setas Cima/Baixo rolam (%d-%d de 72)" % [archive_scroll + 1, mini(archive_scroll + per_page, 72)], 240, 231, MUTED, CENTER)
		2:
			var rows := [
				"Provas concluídas: %d / 48" % int(tsum.completed),
				"Medalhas de Bronze: %d / 48" % int(tsum.bronze),
				"Medalhas de Ouro: %d / 48" % int(tsum.gold),
				"Medalhas de Diamante: %d / 48" % int(tsum.diamond),
				"Medalhas de Mestre: %d / 48" % int(tsum.master),
			]
			var cols: Array[Color] = [PALE, MEDAL_COLORS.bronze, MEDAL_COLORS.gold, MEDAL_COLORS.diamond, MEDAL_COLORS.master]
			for i in rows.size():
				write(rows[i], 36, 98 + i * 22, cols[i])
			var dwp: Dictionary = _dw_progress_cache if not _dw_progress_cache.is_empty() else DarkWorld.load_progress()
			var dw_cleared := 0
			for v: Variant in dwp.get("dark_world", {}).values():
				if v is Dictionary and bool(v.get("cleared", false)):
					dw_cleared += 1
			var g_cleared := 0
			for v: Variant in dwp.get("gauntlets", {}).values():
				if v is Dictionary and bool(v.get("cleared", false)):
					g_cleared += 1
			var coop_lines := [
				"CAMPANHA & FENDAS",
				"Fendas (Normal): %d / 12" % _unlocked(false),
				"Fendas (Hardcore): %d / 12" % _unlocked(true),
				"Gauntlets vencidos: %d" % g_cleared,
				"Mundo das Fendas: %d" % dw_cleared,
			]
			for i in coop_lines.size():
				write(coop_lines[i], 256, 98 + i * 22, GOLD if i == 0 else TEXT)
		3:
			var hist: Array = data.get("recent_matches", [])
			if hist.is_empty():
				write("Nenhuma partida registrada ainda.", 240, 152, MUTED, 1, CENTER)
			else:
				for i in mini(8, hist.size()):
					var m: Dictionary = hist[i]
					var y := 90 + i * 17
					var line := "%s · %s · %d rodadas · %.0fs" % [
						MODES.get(str(m.get("mode", "versus")), str(m.get("mode", ""))),
						MAPS.get(str(m.get("map", "moss")), str(m.get("map", ""))),
						int(m.get("rounds", 1)), float(m.get("duration_sec", 0.0)),
					]
					write(line, 34, y, PALE)
					tiny(str(m.get("top_award", "")), 448, y - 1, GOLD, RIGHT)
	_button("arch_back", "Voltar", Rect2(23, 240, 74, 18), true)


func _activate_archive_item(id: String) -> void:
	if id == "arch_back" or id == "back":
		_back()
		return
	if id.begins_with("atab_"):
		archive_tab = clampi(int(id.substr(5)), 0, 3)
		archive_scroll = 0
		queue_redraw()


func _archive_key(action: String) -> bool:
	match action:
		"tab_prev", "left":
			archive_tab = posmod(archive_tab - 1, 4)
			archive_scroll = 0
			command.emit("navigate")
			queue_redraw()
			return true
		"tab_next", "right":
			archive_tab = posmod(archive_tab + 1, 4)
			archive_scroll = 0
			command.emit("navigate")
			queue_redraw()
			return true
		"up", "down":
			if archive_tab == 1:
				archive_scroll = clampi(archive_scroll + (3 if action == "down" else -3), 0, Awards.CATALOG.size() - 9)
				command.emit("navigate")
				queue_redraw()
				return true
	return false
