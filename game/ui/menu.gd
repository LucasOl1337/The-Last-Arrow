extends "res://ui/palette.gd"

const Players := preload("res://controls/players.gd")
const PadCheck := preload("res://ui/pad_check.gd")
const Cast := preload("res://render/cast.gd")
const Preferences := preload("res://ui/preferences.gd")
const Campaign := preload("res://sim/campaign.gd")
const Protocol := preload("res://net/protocol.gd")
const PROGRESS := "user://fendas.cfg"
const DIFFICULTY := {"easy":"Fácil", "normal":"Normal", "hard":"Difícil"}
const LAYOUT_LABEL := {"mouse":"Teclado e mouse", "classic":"Clássico", "platform":"Plataforma"}
const DEFAULT_MATCH := {
	"humans": 1, "bots": 0, "characters": ["mizu", "storm", "mizu", "storm"],
	"map": "ice", "mode": "versus", "difficulty": "normal", "target": 5,
}
const PAGE_FOCUS := {
	"title": "versus", "archers": "p0", "rules": "go", "world": "go",
	"settings": "layout", "guide": "back", "pause": "continue", "result": "again",
	"lan": "host", "waiting": "back", "confirm": "back", "credits": "back", "test_pad": "back",
}
## Landmarks on the 434×144 logical world map (tools/world_chart.py).
const WORLD_ORIGIN := Vector2(23, 57)
const ICE_NODE := Vector2(224, 34)
const COOP_ROUTE := [
	Vector2(72, 88), Vector2(174, 96), Vector2(286, 102), Vector2(356, 84), Vector2(224, 34),
]
signal command(action: String)
var page := "title"
var config := DEFAULT_MATCH.duplicate(true)
var prefs := Preferences.DEFAULTS.duplicate()
var match_state: Dictionary = {}
var focus := "versus"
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
var _pad_sticks := {}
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
var _known_pads: Array = []
var _before_campaign := {}
var _campaign_config := {}
var _map_before_net := ""
var _total_before_net := Vector2i(1, 0)
var _preview: Cast
var _preview_time := -1.0
var _pose_start := 0.0
var pad_check: PadCheck
var seats := []
var _settings_focus := ""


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
	if last_pad < 0 or (last_pad == id and not connected):
		last_pad = primary_pad
	if not connected:
		_pad_sticks.erase(id)
	using_pad = combo or not ids.is_empty()
	_stop_repeat()
	if connected and not host_setup and page in ["archers", "rules", "world"] and ids.size() > config.humans and config.humans < 4:
		config.humans = clampi(ids.size(), 1, 4)
		config.bots = 0 if config.mode == "campaign" else mini(config.bots, 4 - config.humans)
	_refresh_pads()


func use_pad(id: int) -> void:
	if last_pad != id or not using_pad or (visible and page == "title" and primary_pad != id):
		using_pad = true
		last_pad = id
		if primary_pad < 0 or (visible and page == "title"):
			primary_pad = id
		_stop_repeat()
		_refresh_pads()


func family(id: int) -> String:
	return PadStyle.for_device(id, prefs.icons, _fallback)


func _refresh_pads() -> void:
	pad_family = family(last_pad)
	var ids := devices()
	_known_pads = ids.duplicate()
	var old: Array = _distribution.get("pads", [])
	_distribution = Players.distribution(config.humans, ids, primary_pad, combo)
	if not host_setup:
		for i in confirmed.size():
			if i >= config.humans:
				confirmed[i] = false
			elif i < old.size() and old[i] != _distribution.pads[i]:
				confirmed[i] = false
	var names := []
	for id: int in _distribution.pads:
		if id < 0:
			names.append("Sem controle" if combo or names.size() >= 2 else "Teclado")
		else:
			var model: String = PadStyle.NAMES[family(id)]
			names.append(model + ("  ·  %d" % (ids.find(id) + 1) if ids.size() > 1 else ""))
	_distribution["devices"] = names
	if _distribution.get("missing", 0) == 0 and ("controle" in status.to_lower() or "jogador" in status.to_lower()):
		status = ""
	if page == "test_pad":
		var families := {}
		for id: int in ids:
			families[id] = family(id)
		pad_check.sync(families, last_pad, seats if previous == "pause" else [], prefs)
	queue_redraw()


func _is_solo_training() -> bool:
	return not host_setup and config.mode != "campaign" and config.humans == 1 and config.bots == 0


func _all_confirmed() -> bool:
	if host_setup or config.humans <= 0:
		return true
	for i in config.humans:
		if not confirmed[i]:
			return false
	return true


func _pending_slot() -> int:
	if host_setup:
		return -1
	for i in config.humans:
		if not confirmed[i]:
			return i
	return -1


func _unlocked(hardcore: bool) -> int:
	var save := ConfigFile.new()
	if save.load(PROGRESS) != OK:
		return 1
	var level: Variant = save.get_value("stages", "hardcore" if hardcore else "normal", 1)
	return clampi(level, 1, Campaign.NAMES.size()) if level is int else 1


func unlock(stage: int, hardcore: bool) -> void:
	if stage <= _unlocked(hardcore):
		return
	var save := ConfigFile.new()
	save.load(PROGRESS)
	save.set_value("stages", "hardcore" if hardcore else "normal", stage)
	if save.save(PROGRESS) != OK:
		push_warning("Não foi possível salvar a fase da campanha.")


func _versus_setup() -> void:
	if not _before_campaign.is_empty():
		config = _before_campaign
		_before_campaign = {}
	if config.mode == "campaign":
		config.mode = "versus"
	if config.map not in ACTIVE_MAPS:
		config.map = ACTIVE_MAPS[0]
	var ids := devices()
	if not ids.is_empty():
		config.humans = clampi(ids.size(), 1, 4)
		config.bots = mini(config.bots, 4 - config.humans)
	else:
		config.humans = clampi(config.humans, 0, 2)
		config.bots = mini(config.bots, 4 - config.humans)
		if config.humans == 0 and config.bots < 2:
			config.humans = 1
	confirmed.fill(false)
	open("archers")


func _campaign_setup() -> void:
	if _before_campaign.is_empty():
		_before_campaign = config
	if _campaign_config.is_empty():
		_campaign_config = config.duplicate(true)
		_campaign_config.merge({"humans": maxi(1, config.humans), "bots": 0, "mode": "campaign",
				"hardcore": false}, true)
	config = _campaign_config
	var ids := devices()
	if not ids.is_empty():
		config.humans = clampi(ids.size(), 1, 4)
	else:
		config.humans = clampi(config.humans, 1, 2)
	config.bots = 0
	config.stage = _unlocked(config.hardcore)
	config.map = "rift%d" % config.stage
	confirmed.fill(false)
	open("archers")


func open(next: String, hint := "") -> void:
	if next == "setup":
		next = "archers"
	_stop_repeat()
	var leaving_test := page == "test_pad"
	if leaving_test:
		pad_check.close()
	if next == "test_pad":
		_settings_focus = focus
	_keypad = false
	if next in ["guide", "settings", "credits"]:
		if page in ["pause", "title", "archers", "rules", "world"]:
			previous = page
	if next == "title" and not _before_campaign.is_empty():
		config = _before_campaign
		_before_campaign = {}
	if next in ["title", "lan"] and host_setup:
		config.map = _map_before_net
		config.humans = _total_before_net.x
		config.bots = _total_before_net.y
		host_setup = false
	if next == "archers" and page == "lan" and not host_setup:
		_map_before_net = config.map
		config.map = ACTIVE_MAPS[0]
		_total_before_net = Vector2i(config.humans, config.bots)
		config.humans = 2
		config.bots = 0
		host_setup = true
		confirmed.fill(false)
	if next in ["archers", "rules", "world"] and config.mode != "campaign":
		config.map = ACTIVE_MAPS[0]
	page = next
	_preview.visible = page == "archers"
	_pose_start = _clock
	focus = PAGE_FOCUS[next]
	if next == "settings" and (using_pad or combo):
		focus = "pad_layout"
	if next == "settings" and leaving_test:
		focus = _settings_focus
	if next == "archers":
		var active_count: int = config.humans + config.bots
		focus = "p0" if active_count > 0 else "go"
	status = hint
	_entry_time = _clock
	items.clear()
	_refresh_pads()
	visible = true


func _process(dt: float) -> void:
	if visible:
		_clock += dt
		# Defensive hotplug resync so columns and missing-pad warnings update immediately.
		var now_pads := devices()
		if now_pads != _known_pads:
			for id: int in now_pads:
				if id not in _known_pads:
					_pad_changed(id, true)
			for id: int in _known_pads.duplicate():
				if id not in now_pads:
					_pad_changed(id, false)
			_known_pads = now_pads.duplicate()
		if _repeat_action and _clock >= _repeat_after:
			_repeat_after = _clock + .12
			_key(_repeat_action)
		# A modest animation rate keeps the static interfaces economical.
		if page in ["title", "world"] or _clock - _entry_time < .4:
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
		var theme: String = Campaign.THEMES.get(config.map, config.map)
		if not BACKDROPS.has(theme):
			theme = "ice"
		art(BACKDROPS[theme], Vector2.ZERO, Color(.5, .6, .57))
		fill(0, 0, GRID.x, GRID.y, Color("061418b4"))
	match page:
		"archers": _archers()
		"rules": _rules()
		"world": _world()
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
	if using_pad and not _keypad and page in ["pause", "result", "lan", "waiting", "confirm", "credits"]:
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
	var lift := roundf(motion * sin(_clock * 1.35))
	var mark := Vector2(147, 8 + lift)
	art(LOGO, mark + Vector2(0, 3), Color(0, .014, .014, .5))
	art(LOGO, mark)
	# Two prominent TowerFall-inspired hero mode banners: Versus and Co-op.
	_mode_banner("versus", "VERSUS", "1–4 · Duelo ou Treino", Rect2(68, 114, 164, 82), true)
	_mode_banner("coop", "CO-OP", "1–4 · As Cinco Fendas", Rect2(248, 114, 164, 82), false)
	# Secondary actions separated cleanly along a horizontal lower strip.
	var strip := Rect2(44, 207, 392, 30)
	box(strip.grow(1), Color("041216c4"), Color("dac58466"), 2)
	box(strip, Color("071b1ce8"), Color("52837988"), 1)
	var secondary := [
		["lan", "Duelo em rede"], ["guide", "Como jogar"],
		["settings", "Opções"], ["quit", "Sair"],
	]
	for i in secondary.size():
		_button(secondary[i][0], secondary[i][1], Rect2(51 + i * 96, 212, 90, 20), false, false)
	write("THE LAST ARROW    /    " + ProjectSettings.get_setting("application/config/version", ""), 12, 262,
			Color("c0d4c9"), 1, LEFT, INK)
	_bottom_hint(false)


func _mode_banner(id: String, title: String, subtitle: String, r: Rect2, versus: bool) -> void:
	items.append({"id": id, "rect": to_units(r), "cycle": false})
	var hot := focus == id
	var accent := GOLD if versus else HINT
	var inside := Color("1a332ff5") if hot else Color("071b1fe6")
	var edge := Color("ffe7ab") if hot else Color(accent, .72)
	box(r.grow(2), Color("041216b8"), Color(accent, .85 if hot else .35), 2)
	box(r, inside, edge, 2, Color(1, 1, 1, .35) if hot else Color(accent, .18))
	var cx := r.get_center().x
	_draw_mode_crest(Vector2(cx, r.position.y + 26), versus, hot)
	write(title, cx, r.position.y + 62, GOLD if hot else PALE, 2, CENTER, CLEAR, INK)
	write(subtitle, cx, r.position.y + 75, PALE if hot else MUTED, 1, CENTER)
	if hot:
		for side: float in [r.position.x + 12, r.end.x - 12]:
			gem(Vector2(side, r.position.y + 56), 3, GOLD)


## Crisp 1080p emblems for the title screen mode banners (crossed arrows vs rift portal).
func _draw_mode_crest(center: Vector2, versus: bool, hot: bool) -> void:
	var s := float(TV_DENSITY)
	var p := center.round() * s
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * (PX / s))
	if versus:
		var shaft := Color("ffd783") if hot else Color("d8b976")
		var tip := Color("fff5d6") if hot else Color("e0ece6")
		var fletch := Color("ff8169") if hot else Color("c96b59")
		draw_circle(p, 58.0, Color("ffd7831c" if hot else "ffd7830d"), true)
		for dir: float in [-1.0, 1.0]:
			var a := p + Vector2(-42.0 * dir, 36.0)
			var b := p + Vector2(40.0 * dir, -36.0)
			draw_line(a, b, Color("030b0d"), 12.0, true)
			draw_line(a, b, shaft, 6.0, true)
			# Arrowhead
			var fwd := (b - a).normalized()
			var side := fwd.orthogonal()
			var head := PackedVector2Array([b + fwd * 12.0, b - fwd * 10.0 + side * 11.0, b - fwd * 5.0, b - fwd * 10.0 - side * 11.0])
			draw_colored_polygon(head, tip)
			# Fletching
			var tail := PackedVector2Array([a - fwd * 8.0, a + fwd * 12.0 + side * 9.0, a + fwd * 5.0, a + fwd * 12.0 - side * 9.0])
			draw_colored_polygon(tail, fletch)
	else:
		var glow := Color("8bdec3") if hot else Color("5ba898")
		var core := Color("d6fff3") if hot else Color("8bdec3")
		draw_circle(p, 58.0, Color("8bdec324" if hot else "8bdec310"), true)
		draw_arc(p, 46.0, 0.0, TAU, 48, Color("030b0d"), 10.0, true)
		draw_arc(p, 46.0, 0.0, TAU, 48, glow, 5.0, true)
		draw_arc(p, 32.0, 0.0, TAU, 40, Color("ffd783" if hot else "7fb5aa"), 4.0, true)
		draw_circle(p, 20.0, Color("0a2226"), true)
		draw_arc(p, 18.0, 0.0, TAU, 32, core, 4.0, true)
		# Four cardinal rift sparks
		for angle: float in [0.0, PI * .5, PI, PI * 1.5]:
			var v := Vector2.from_angle(angle)
			draw_circle(p + v * 46.0, 5.5, GOLD if hot else glow, true)
	px_space()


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


# Keep the pixel headings and the established text boxes. Render the smaller
# labels on the full TV grid instead of magnifying a ten-pixel glyph.
func write(value: String, x: float, baseline: float, color := TEXT, scale := 1, align := LEFT,
		ink := CLEAR, shadow := CLEAR) -> void:
	if scale != 1:
		super.write(value, x, baseline, color, scale, align, ink, shadow)
		return
	var font_size := 37 if page == "settings" and not combo and baseline < 224 else 40
	var width := TV_FONT.get_string_size(value, LEFT, -1, font_size).x
	var available := (measure(value) + 4) * TV_DENSITY
	var ratio := minf(1.0, available / maxf(width, 1.0))
	var left := x * TV_DENSITY
	if align != LEFT:
		left -= width * ratio * (.5 if align == CENTER else 1.0)
	var at := Vector2(roundf(left), roundf(baseline * TV_DENSITY) - 2)
	draw_set_transform(at * PX / TV_DENSITY, 0, Vector2(ratio, 1) * PX / TV_DENSITY)
	if ink.a > 0 or shadow.a > 0:
		draw_string(TV_FONT, Vector2(0, 3), value, LEFT, -1, font_size, ink if ink.a else shadow)
	draw_string(TV_FONT, Vector2.ZERO, value, LEFT, -1, font_size, color)
	px_space()


func _tv_width(value: String) -> float:
	var raw := TV_FONT.get_string_size(value, LEFT, -1, 40).x / float(TV_DENSITY)
	return minf(raw, float(measure(value) + 4))


func _button(id: String, value: String, rect: Rect2, primary := false, clean := false, pad_key := "") -> void:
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
	var color := DARK if hot else PALE if primary else TEXT
	var drop := CLEAR if hot or primary or not clean else INK
	if pad_key != "" and using_pad:
		var iw := float(glyph_width(pad_key))
		var gap := 5.0
		var pad_margin := 13.0 if hot or primary else 6.0
		var max_text := maxf(20.0, rect.size.x - pad_margin * 2.0 - iw - gap)
		var tw := minf(_tv_width(value), max_text)
		var total := iw + gap + tw
		var start_x := maxf(rect.position.x + pad_margin, rect.get_center().x - total * .5)
		pad_glyph(pad_key, Vector2(start_x + iw * .5, mid), pad_family)
		_write_fit(value, start_x + iw + gap, mid + 4, max_text, color, drop)
	else:
		write(value, rect.get_center().x, mid + 4, color, 1, CENTER, CLEAR, drop)


func _write_fit(value: String, x: float, baseline: float, max_w: float, color: Color, shadow := CLEAR) -> void:
	var font_size := 40
	var width := TV_FONT.get_string_size(value, LEFT, -1, font_size).x
	var available := minf((measure(value) + 4) * TV_DENSITY, max_w * TV_DENSITY)
	var ratio := minf(1.0, available / maxf(width, 1.0))
	var at := Vector2(roundf(x * TV_DENSITY), roundf(baseline * TV_DENSITY) - 2)
	draw_set_transform(at * PX / TV_DENSITY, 0, Vector2(ratio, 1) * PX / TV_DENSITY)
	if shadow.a > 0:
		draw_string(TV_FONT, Vector2(0, 3), value, LEFT, -1, font_size, shadow)
	draw_string(TV_FONT, Vector2.ZERO, value, LEFT, -1, font_size, color)
	px_space()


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


## Column rect for the 4-player side-by-side archer selection screen.
static func _column(i: int) -> Rect2:
	return Rect2(23 + i * 110, 58, 104, 162)


func _archers() -> void:
	var coop: bool = config.mode == "campaign"
	var count: int = config.humans + config.bots
	var sub := "Cada controle controla a própria coluna. Entre sozinho para treinar."
	if coop:
		sub = "As Cinco Fendas · De 1 a 4 arqueiros locais, sem fogo amigo."
	elif host_setup:
		sub = "Duelo em rede · Escolha o arqueiro do anfitrião (P1) e do convidado (P2)."
	_heading("Escolha seu arqueiro", sub)
	for i in 4:
		var r := _column(i)
		var cx := r.get_center().x
		var key := "p%d" % i
		var occupied := i < count
		var human: bool = i < config.humans
		var hot := focus == key
		var ink: Color = SLOT[i] if occupied else EDGE
		var border := Color("8be8a8") if (occupied and human and confirmed[i]) else GOLD if hot else Color(ink, .65 if occupied else .35)
		var fill_col := Color("123236f2") if hot else Color("081d22eb") if occupied else Color("051317c8")
		box(r, fill_col, border, 2 if hot or (occupied and human and confirmed[i]) else 1,
				Color(border, .25) if hot or (occupied and human and confirmed[i]) else CLEAR)
		# Header strip
		var tag := ("P%d" % (i + 1)) if human else ("BOT %d" % (i + 1)) if occupied else ("VAGA %d" % (i + 1))
		fill(r.position.x + 2, r.position.y + 2, r.size.x - 4, 14, ink if occupied else Color("173136"))
		write(tag, r.position.x + 6, r.position.y + 12, DARK if occupied else MUTED)
		var dev := "Livre"
		if human:
			if host_setup:
				dev = "Anfitrião" if i == 0 else "Convidado"
			elif i < _distribution.devices.size():
				dev = str(_distribution.devices[i]).replace("PlayStation", "PS").replace("  ·  ", " · ")
		elif occupied:
			dev = "IA"
		write(dev, r.end.x - 5, r.position.y + 12, DARK if occupied else MUTED, 1, RIGHT)
		if not occupied:
			items.append({"id": key, "rect": to_units(r), "cycle": false})
			gem(Vector2(cx, r.position.y + 62), 6, Color(EDGE, .55), true)
			write("Vaga livre", cx, r.position.y + 84, MUTED, 1, CENTER)
			if not coop and not host_setup:
				if using_pad:
					hints([["y", "+ Bot"]], cx, r.position.y + 105, pad_family, CENTER, TEXT if hot else MUTED)
				else:
					write("Clique · + Bot", cx, r.position.y + 102, TEXT if hot else MUTED, 1, CENTER)
			elif not host_setup:
				write("Conecte controle", cx, r.position.y + 102, MUTED, 1, CENTER)
			continue
		items.append({"id": key, "rect": to_units(r), "cycle": not (human and confirmed[i] and not host_setup), "split": cx * PX})
		var hero: String = config.characters[i]
		# High-res 1080p splash portrait cropped cleanly to 92×66 inside the column.
		var splash_rect := Rect2(r.position.x + 6, r.position.y + 19, 92, 66)
		box(splash_rect.grow(1), INK, Color(ink, .55))
		var tex: Texture2D = SPLASH[hero]
		var src := Rect2(0, 12, 384, 276)
		draw_texture_rect_region(tex, splash_rect, src)
		if not (human and confirmed[i] and not host_setup):
			var cy := splash_rect.get_center().y
			box(Rect2(r.position.x + 7, cy - 6, 9, 13), Color("041216d8"), Color(GOLD, .45) if hot else CLEAR)
			box(Rect2(r.end.x - 16, cy - 6, 9, 13), Color("041216d8"), Color(GOLD, .45) if hot else CLEAR)
			chevron(Vector2(r.position.x + 11, cy), false, GOLD if hot else PALE)
			chevron(Vector2(r.end.x - 11, cy), true, GOLD if hot else PALE)
		write(HERO[hero][0], cx, r.position.y + 98, PALE, 1, CENTER)
		write(HERO[hero][1], cx, r.position.y + 108, HERO[hero][3], 1, CENTER)
		# Status badge at the bottom of the column.
		var badge := Rect2(r.position.x + 6, r.end.y - 20, r.size.x - 12, 15)
		var state_label := "BOT"
		var badge_bg := Color("1a2d33")
		var badge_fg := TEXT
		if host_setup:
			state_label = "Pronto"
			badge_bg = Color("123e38")
			badge_fg = Color("aff1b5")
		elif human:
			if confirmed[i]:
				state_label = "PRONTO"
				badge_bg = Color("123e38")
				badge_fg = Color("aff1b5")
			else:
				state_label = "Confirmar"
				badge_bg = Color("362c22")
				badge_fg = GOLD
		box(badge, badge_bg, Color(badge_fg, .65))
		write(state_label, cx, badge.position.y + 11, badge_fg, 1, CENTER)
	_present_archers()
	# Exclusive status / guidance strip above footer (never overlaps buttons).
	var needs: int = 0 if host_setup else _distribution.get("missing", 0)
	var strip_text := status
	var strip_color := RED if not status.is_empty() else MUTED
	if strip_text.is_empty():
		if needs > 0:
			strip_text = _distribution.get("text", "")
			strip_color = RED
		elif _is_solo_training():
			strip_text = "Treino livre · 1 jogador sem bots · Avance para treinar na Fortaleza de Gelo"
			strip_color = HINT
		elif not _all_confirmed():
			var pending := _pending_slot()
			strip_text = "P%d escolhe o arqueiro na própria coluna e confirma" % (pending + 1)
			strip_color = PALE
		else:
			strip_text = "Todos prontos · Avance para as regras da partida"
			strip_color = Color("aff1b5")
	write(strip_text, 240, 232, strip_color, 1, CENTER)
	# Footer buttons
	_button("back", "Voltar", Rect2(23, 239, 58, 19))
	if using_pad:
		var tip_pairs: Array = []
		if not coop and not host_setup:
			tip_pairs.append(["y", "+ Bot"])
			if config.bots > 0:
				tip_pairs.append(["x", "- Bot"])
		tip_pairs.append(["a", "Pronto" if not _all_confirmed() else "Avançar"])
		hints(tip_pairs, 90, 252, pad_family, LEFT)
	elif not host_setup:
		var bx := 88.0
		if not coop:
			_button("add_bot", "+ Bot", Rect2(bx, 239, 48, 19))
			bx += 53.0
			_button("rem_bot", "- Bot", Rect2(bx, 239, 48, 19))
			bx += 53.0
		if not combo:
			var p2_label := "- P2" if config.humans >= 2 else "+ P2"
			_button("toggle_p2", p2_label, Rect2(bx, 239, 48, 19))
	var go_text := "Falta 1 controle" if needs == 1 else ("Faltam %d controles" % needs if needs > 1 else ("Regras · Treino" if _is_solo_training() else "Regras"))
	_button("go", go_text, Rect2(315, 238, 142, 21), true, false, "menu")


func _present_archers() -> void:
	_preview_time = _clock
	var actors := []
	var count: int = config.humans + config.bots
	for i in count:
		var hero: String = config.characters[i]
		var action := "idle"
		var t := _clock if prefs.motion else 0.0
		if prefs.motion and (focus == "p" + str(i) or (i < config.humans and confirmed[i])):
			t = fposmod(_clock - _pose_start + i * 0.45, 3.8)
			if t < .86:
				action = "run"
			elif t < 1.85:
				action = "aim"
				t -= .86
			elif t < 2.06:
				action = "shoot"
				t -= 1.85
		var r := _column(i)
		var feet := Vector2(r.get_center().x, r.end.y - 25) * PX
		actors.append({"id": i, "hero": hero, "action": action, "anim": t, "pos": feet - Vector2(0, Cast.R.HALF.y),
				"half": Cast.R.HALF, "alive": true, "grounded": true, "facing": 1, "invuln": 0.0,
				"aim": Vector2.RIGHT, "vel": Vector2(410, 0)})
	_preview.present({"phase": "preview", "fighters": actors, "echoes": []}, _clock if prefs.motion else 0.0)


func _rules() -> void:
	var coop: bool = config.mode == "campaign"
	var solo := _is_solo_training()
	var title := "Regras do Co-op" if coop else ("Regras do duelo em rede" if host_setup else ("Regras · Treino livre" if solo else "Regras da partida"))
	var sub: String = "Escolha a dificuldade da expedição." if coop else ("Treine movimentação, arco e poderes sem oponentes ou cortina." if solo else str(MODE_INFO[config.mode]))
	_heading(title, sub)
	# Compact confirmed roster strip at top
	var roster_box := Rect2(44, 58, 392, 24)
	box(roster_box, Color("071b20e8"), Color(GOLD, .45))
	var count: int = config.humans + config.bots
	var slot_w := 380.0 / maxf(1.0, float(count))
	for i in count:
		var sx := 50.0 + i * slot_w
		var hero: String = config.characters[i]
		face(hero, Vector2(sx, 62), true)
		var who := ("P%d" if i < config.humans else "BOT %d") % (i + 1)
		write(who, sx + 20, 74, SLOT[i])
		write(HERO[hero][0], sx + 20 + measure(who) + 5, 74, PALE)
	# Main rules panel
	var panel := Rect2(44, 88, 392, 132)
	box(panel, Color("081e23ed"), EDGE, 2)
	var rx := 64.0
	var rw := 352.0
	if coop:
		_row("mode", "Desafio", "Hardcore" if config.hardcore else "Normal", Rect2(rx, 104, rw, 21), 156)
		var lives := "Sem vidas extras. Uma queda encerra a onda se todo o grupo cair." if config.hardcore else "%d vidas extras por fase. Aliados caídos retornam na próxima onda." % (2 + config.humans)
		paragraph(lives, rx + 4, 146, int(rw - 8), PALE, 12)
		paragraph("Cinco fendas em sequência, com 3 ondas por fase até a Rainha da Geada.", rx + 4, 178, int(rw - 8), MUTED, 11)
	elif host_setup:
		_row("mode", "Modo", MODES[config.mode], Rect2(rx, 102, rw, 20), 156)
		write(MODE_INFO[config.mode], rx + 6, 134, MUTED)
		if config.mode != "headhunter":
			_row("target", "Meta de vitórias", str(config.target), Rect2(rx, 144, rw, 20), 156)
		else:
			write("Duração fixa de 2 minutos · Vitória por abates.", rx + 6, 158, HINT)
		paragraph("Você joga como P1 e o convidado como P2. A sala abre na rede local após confirmar o mapa.", rx + 6, 184, int(rw - 12), PALE, 11)
	else:
		if solo:
			box(Rect2(rx, 98, rw, 24), Color("0d2f2ce8"), HINT)
			write("Treino livre · 1 jogador, sem cortina e retorno automático.", rx + rw * .5, 114, HINT, 1, CENTER)
			_row("mode", "Munição e baús", MODES[config.mode], Rect2(rx, 130, rw, 20), 156)
			_row("bots", "Adicionar bots", str(config.bots), Rect2(rx, 156, rw, 20), 156)
			write("Deixe em 0 bots para continuar treinando sozinho.", rx + 6, 192, MUTED)
		else:
			_row("mode", "Modo", MODES[config.mode], Rect2(rx, 98, rw, 19), 156)
			write(MODE_INFO[config.mode], rx + 6, 128, MUTED)
			var next_y := 136.0
			if config.mode != "headhunter":
				_row("target", "Meta de vitórias", str(config.target), Rect2(rx, next_y, rw, 19), 156)
				next_y += 24.0
			else:
				write("Duração: 2 minutos · Renascimento contínuo.", rx + 6, next_y + 13, HINT)
				next_y += 24.0
			_row("bots", "Bots", str(config.bots), Rect2(rx, next_y, rw, 19), 156)
			next_y += 24.0
			if config.bots > 0:
				_row("difficulty", "Nível dos bots", DIFFICULTY[config.difficulty], Rect2(rx, next_y, rw, 19), 156)
	# Dedicated status line
	var needs: int = 0 if host_setup else _distribution.get("missing", 0)
	var info: String = status if status else (str(_distribution.get("text", "")) if needs > 0 else "")
	if info:
		write(info, 240, 232, RED, 1, CENTER)
	_button("back", "Voltar", Rect2(23, 239, 64, 19))
	_button("guide", "Como jogar", Rect2(93, 239, 76, 19))
	var go_text := "Falta 1 controle" if needs == 1 else ("Faltam %d controles" % needs if needs > 1 else "Escolher mapa")
	_button("go", go_text, Rect2(315, 238, 142, 21), true, false, "menu")


func _world() -> void:
	var coop: bool = config.mode == "campaign"
	var solo := _is_solo_training()
	var sub := "As Cinco Fendas · Escolha uma fenda liberada no mapa-múndi." if coop else "Fortaleza de Gelo · Único destino ativo no momento."
	_heading("Mapa-múndi", sub)
	var map_rect := Rect2(WORLD_ORIGIN, Vector2(434, 144))
	box(map_rect.grow(1), DARK, GOLD)
	art(WORLD_MAP, WORLD_ORIGIN)
	var pulse := sin(_clock * 4.5) * 1.5 if prefs.motion else 0.0
	if coop:
		var reached := _unlocked(config.hardcore)
		var idx: int = clampi(config.stage - 1, 0, COOP_ROUTE.size() - 1)
		for i in range(1, COOP_ROUTE.size()):
			var a: Vector2 = WORLD_ORIGIN + COOP_ROUTE[i - 1]
			var b: Vector2 = WORLD_ORIGIN + COOP_ROUTE[i]
			var steps := ceili(a.distance_to(b) / 7.0)
			for j in steps:
				var pt := a.lerp(b, float(j) / steps).round()
				disc(pt, 2, INK)
				disc(pt, 1, GOLD if i < reached else MUTED)
		for i in COOP_ROUTE.size():
			var pos: Vector2 = WORLD_ORIGIN + COOP_ROUTE[i]
			var selected := i == idx
			var unlocked := i < reached
			var tone := GOLD if selected else Color("b5ed7c") if unlocked else EDGE
			if selected:
				ring(pos, roundi(12 + pulse), INK)
				ring(pos, roundi(11 + pulse), GOLD)
				gem(pos + Vector2(0, -16 - roundf(pulse)), 3, GOLD)
			disc(pos, 9, INK)
			disc(pos, 8, tone)
			disc(pos, 7, tone if selected else DARK)
			write(str(i + 1), pos.x, pos.y + 4, DARK if selected else tone, 1, CENTER)
		var stage_name: String = Campaign.NAMES["rift%d" % config.stage]
		_row("stage", "Fase %d / %d" % [config.stage, reached], stage_name, Rect2(84, 206, 312, 21), 204)
	else:
		# Versus & LAN: Fortaleza de Gelo highlighted as the sole active destination.
		var pos := WORLD_ORIGIN + ICE_NODE
		ring(pos, roundi(15 + pulse), INK)
		ring(pos, roundi(14 + pulse), GOLD)
		ring(pos, 10, Color("84f0ff"))
		gem(pos + Vector2(0, -19 - roundf(pulse)), 4, GOLD)
		gem(pos + Vector2(0, -19 - roundf(pulse)), 2, PALE)
		var tag_w := 116.0
		var tag_r := Rect2(pos.x - tag_w * .5, pos.y + 18, tag_w, 15)
		box(tag_r, Color("071c24ee"), GOLD)
		write("FORTALEZA DE GELO", pos.x, tag_r.position.y + 11, PALE, 1, CENTER)
		# Info bar under map
		var bar := Rect2(23, 206, 434, 21)
		box(bar, Color("092026eb"), Color(GOLD, .6))
		write("DESTINO ATIVO", 32, 220, GOLD)
		write("Fortaleza de Gelo", 122, 220, PALE)
		write("7 salões congelados · Gelo e rachaduras", 448, 220, MUTED, 1, RIGHT)
	var needs: int = 0 if host_setup else _distribution.get("missing", 0)
	var info: String = status if status else (str(_distribution.get("text", "")) if needs > 0 else "")
	if info:
		write(info, 240, 234, RED, 1, CENTER)
	_button("back", "Voltar", Rect2(23, 239, 64, 19))
	if not info:
		if using_pad:
			var pairs := [["dpad", "Escolher fenda"]] if coop else [["a", "Entrar na arena"]]
			hints(pairs, 200, 252, pad_family, CENTER)
		else:
			var center_tip := "Setas · Escolher fenda" if coop else "Enter · Entrar na arena"
			write(center_tip, 200, 252, PALE, 1, CENTER)
	var go_text := "Falta 1 controle" if needs == 1 else ("Faltam %d controles" % needs if needs > 1 else ("Criar sala" if host_setup else ("Treinar" if solo else ("Assistir" if config.humans == 0 else "Começar"))))
	_button("go", go_text, Rect2(315, 238, 142, 21), true, false, "menu")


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
	_button("test_pad", "Testar controles", Rect2(172, 230, 136, 18), false, false, "y")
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
	var coop: bool = match_state.mode == "campaign"
	var caption: String
	if coop:
		title = "Fendas seladas!" if match_state.cleared else "Fim da expedição"
		caption = "%s  /  %s  /  Onda %d" % [match_state.stage_name, "Hardcore" if match_state.hardcore else "Normal", match_state.wave]
	else:
		caption = MAPS[match_state.map] + "    /    " + MODES[match_state.mode]
	var count: int = match_state.fighters.size()
	var height := 117 + 19 * count
	var top := 128 - roundf(height * .5)
	_dialog(title, caption, top, height, 316)
	for j in 4:
		write(["Pontos", "Abates", "Capturas", "Pisões"][j], 242 + j * 41, top + 66, GOLD, 1, CENTER)
	for i in count:
		var hero: String = match_state.fighters[i].hero
		var y := top + 70 + i * 19
		fill(90, y, 300, 18, Color(SLOT[i], .16 if winner == i else .05))
		face(hero, Vector2(91, y + 1), true)
		write(("P%d" if match_state.fighters[i].human else "BOT %d") % (i + 1), 112, y + 13, SLOT[i])
		write(HERO[hero][0], 146, y + 13, PALE)
		for j in 4:
			var stat := str(match_state.fighters[i][["score", "kills", "catches", "stomps"][j]])
			write(stat, 242 + j * 41, y + 13, GOLD if j == 0 else TEXT, 1, CENTER)
	var buttons_y := top + 76 + 19 * count
	var again := ("Jogar de novo" if match_state.cleared else "Repetir fase") if coop else "Revanche"
	_button("again", again, Rect2(110, buttons_y, 120, 19), true)
	if can_replay:
		_button("replay", "Rever último lance", Rect2(238, buttons_y, 132, 19))
	_button("home", "Voltar ao menu", Rect2(175, buttons_y + 23, 130, 17), false, true)
	if status:
		write(status, 240, buttons_y - 4, HINT, 1, CENTER)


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


## 2D geometric focus navigation: vertical moves stay in the same visual column;
## horizontal moves stay in the same visual row before falling back to nearby items.
func _navigate(dir: String) -> void:
	if items.is_empty():
		return
	var current_idx := items.find_custom(func(item): return item.id == focus)
	if current_idx < 0:
		_set_focus(items[0].id)
		return
	var cur: Rect2 = items[current_idx].rect
	var c0 := cur.get_center()
	var vertical := dir in ["up", "down"]
	var sign_dir := 1.0 if dir in ["down", "right"] else -1.0
	var band_id := ""
	var band_score := INF
	var any_id := ""
	var any_score := INF
	for item in items:
		if item.id == focus:
			continue
		var r: Rect2 = item.rect
		var c1 := r.get_center()
		var along := (c1.y - c0.y) * sign_dir if vertical else (c1.x - c0.x) * sign_dir
		if along <= 2.0:
			continue
		var cross_gap := 0.0
		if vertical:
			if r.end.x < cur.position.x:
				cross_gap = cur.position.x - r.end.x
			elif r.position.x > cur.end.x:
				cross_gap = r.position.x - cur.end.x
		else:
			if r.end.y < cur.position.y:
				cross_gap = cur.position.y - r.end.y
			elif r.position.y > cur.end.y:
				cross_gap = r.position.y - cur.end.y
		var center_cross := absf(c1.x - c0.x) if vertical else absf(c1.y - c0.y)
		if cross_gap <= 2.0:
			var s := along + center_cross * 0.25
			if s < band_score:
				band_score = s
				band_id = item.id
		var s_any := along + cross_gap * 8.0 + center_cross * 0.25
		if s_any < any_score:
			any_score = s_any
			any_id = item.id
	if band_id != "":
		_set_focus(band_id)
		return
	if any_id != "" and vertical:
		_set_focus(any_id)
		return
	# Wrap cleanly to the opposite edge in the same band (or closest column for vertical).
	var wrap_id := ""
	var wrap_score := INF
	for item in items:
		if item.id == focus:
			continue
		var r: Rect2 = item.rect
		var c1 := r.get_center()
		var cross_gap := 0.0
		if vertical:
			if r.end.x < cur.position.x:
				cross_gap = cur.position.x - r.end.x
			elif r.position.x > cur.end.x:
				cross_gap = r.position.x - cur.end.x
		else:
			if r.end.y < cur.position.y:
				cross_gap = cur.position.y - r.end.y
			elif r.position.y > cur.end.y:
				cross_gap = r.position.y - cur.end.y
		if not vertical and cross_gap > 16.0:
			continue
		var far_edge := (c1.y if sign_dir > 0 else -c1.y) if vertical else (c1.x if sign_dir > 0 else -c1.x)
		var center_cross := absf(c1.x - c0.x) if vertical else absf(c1.y - c0.y)
		var score := far_edge + cross_gap * 8.0 + center_cross * 0.35
		if score < wrap_score:
			wrap_score = score
			wrap_id = item.id
	if wrap_id != "":
		_set_focus(wrap_id)
	elif any_id != "":
		_set_focus(any_id)


func _set_focus(id: String) -> void:
	if focus != id:
		focus = id
		_pose_start = _clock
		command.emit("navigate")
		queue_redraw()


func _cycle(choices: Array, value: Variant, step: int) -> Variant:
	return choices[posmod(choices.find(value) + step, choices.size())]


func _pad_slot(device_id: int) -> int:
	if host_setup:
		return -1
	return Players.slot_for_pad(_distribution.pads, device_id)


func _add_bot() -> void:
	if host_setup or config.mode == "campaign":
		return
	if config.humans + config.bots < 4:
		config.bots += 1
		status = ""
		command.emit("navigate")
		queue_redraw()


func _remove_bot() -> void:
	if host_setup or config.mode == "campaign":
		return
	if config.bots > 0:
		config.bots -= 1
		if config.humans == 0 and config.bots < 2:
			config.humans = 1
		status = ""
		command.emit("navigate")
		_refresh_pads()


func _toggle_keyboard_p2() -> void:
	if host_setup or combo:
		return
	if config.humans >= 2:
		config.humans = 1
		confirmed[1] = false
	else:
		config.humans = 2
		config.bots = mini(config.bots, 4 - config.humans)
		confirmed[1] = false
	status = ""
	command.emit("navigate")
	_refresh_pads()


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
		if config.mode == "campaign":
			config.stage = 1 + posmod(config.stage - 1 + direction, _unlocked(config.hardcore))
			config.map = "rift%d" % config.stage
	elif page == "rules":
		match id:
			"mode":
				if config.mode == "campaign":
					config.hardcore = not config.hardcore
					config.stage = _unlocked(config.hardcore)
					config.map = "rift%d" % config.stage
				elif _is_solo_training():
					config.mode = _cycle(["versus", "last"], config.mode, direction)
				else:
					config.mode = _cycle(Protocol.MODES, config.mode, direction)
			"target":
				config.target = _cycle([3, 5, 7], config.target, direction)
			"difficulty":
				config.difficulty = _cycle(DIFFICULTY.keys(), config.difficulty, direction)
			"bots":
				var low := 0 if config.humans >= 1 else 2
				var high: int = 4 - config.humans
				if high >= low:
					config.bots = low + posmod(config.bots - low + direction, high - low + 1)
					if _is_solo_training() and config.mode == "headhunter":
						config.mode = "versus"
		status = ""
	elif page == "archers" and id.begins_with("p"):
		var slot := int(id.substr(1))
		var count: int = config.humans + config.bots
		if slot >= 0 and slot < count:
			if not host_setup and slot < config.humans and confirmed[slot]:
				return
			config.characters[slot] = _cycle(HEROES, config.characters[slot], direction)
			_pose_start = _clock
			status = ""
	queue_redraw()


func _confirm_archer(slot: int) -> void:
	var count: int = config.humans + config.bots
	if slot < 0 or slot >= count:
		return
	if host_setup:
		_activate("go")
		return
	if slot < config.humans:
		if not confirmed[slot]:
			confirmed[slot] = true
			status = ""
			command.emit("accept")
			queue_redraw()
		elif _all_confirmed():
			_activate("go")
	else:
		config.characters[slot] = _cycle(HEROES, config.characters[slot], 1)
		_pose_start = _clock
		command.emit("navigate")
		queue_redraw()


func _back() -> void:
	match page:
		"title": open("confirm")
		"pause": command.emit("continue")
		"guide", "settings": open(previous)
		"credits", "test_pad": open("settings")
		"waiting": command.emit("cancel_network")
		"archers": open("lan" if host_setup else "title")
		"rules": open("archers")
		"world": open("rules")
		"result": command.emit("home")
		_: open("title")


func _activate(id: String) -> void:
	command.emit("accept")
	match id:
		"versus", "play": _versus_setup()
		"coop", "campaign": _campaign_setup()
		"guide", "settings", "credits", "lan", "test_pad": open(id)
		"host": open("archers")
		"add_bot": _add_bot()
		"rem_bot": _remove_bot()
		"toggle_p2": _toggle_keyboard_p2()
		"back": _back()
		"quit": open("confirm")
		"go":
			if not host_setup and _distribution.get("missing", 0) > 0:
				status = "Conecte os controles ou reduza os jogadores."
				queue_redraw()
			elif page == "archers":
				if not _all_confirmed():
					var missing := _pending_slot()
					status = "P%d ainda não confirmou o arqueiro." % (missing + 1)
					_set_focus("p%d" % missing)
					queue_redraw()
				else:
					open("rules")
			elif page == "rules":
				open("world")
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
		_:
			if page == "archers" and id.begins_with("p"):
				var slot := int(id.substr(1))
				if slot >= config.humans + config.bots:
					_add_bot()
				else:
					_confirm_archer(slot)
			else:
				command.emit(id)


func _key(action: String) -> void:
	if _keypad:
		_digit_key(action)
		return
	if action == "back":
		if page == "archers" and not host_setup and focus.begins_with("p"):
			var slot := int(focus.substr(1))
			if slot < config.humans and confirmed[slot]:
				confirmed[slot] = false
				status = ""
				command.emit("navigate")
				queue_redraw()
				return
		command.emit("navigate")
		_back()
		return
	if action == "quick" and page in ["archers", "rules", "world"]:
		_activate("go")
		return
	if page == "world" and config.mode == "campaign" and action in ["left", "right"]:
		_adjust("stage", -1 if action == "left" else 1)
		return
	if action in ["up", "down"]:
		_navigate(action)
		return
	for item in items:
		if item.id == focus:
			if item.cycle and action in ["left", "right"]:
				_adjust(focus, -1 if action == "left" else 1)
			elif action in ["confirm", "quick"]:
				if page == "archers" and focus.begins_with("p"):
					var slot := int(focus.substr(1))
					if slot >= config.humans + config.bots:
						_add_bot()
					else:
						_confirm_archer(slot)
				elif item.cycle:
					_adjust(focus, 1)
				else:
					_activate(focus)
			elif action in ["left", "right"]:
				_navigate(action)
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
		for item in items:
			var r: Rect2 = item.rect
			if not r.has_point(e.position):
				continue
			_set_focus(item.id)
			if e is InputEventMouseButton:
				if page == "archers" and item.id.begins_with("p"):
					var slot := int(item.id.substr(1))
					if slot >= config.humans + config.bots:
						if e.button_index == MOUSE_BUTTON_LEFT:
							_add_bot()
					elif e.button_index == MOUSE_BUTTON_RIGHT:
						if slot < config.humans and confirmed[slot]:
							confirmed[slot] = false
							command.emit("navigate")
							queue_redraw()
						else:
							_adjust(item.id, -1)
					elif e.button_index == MOUSE_BUTTON_LEFT:
						# Clicking the bottom badge confirms; clicking left/right of portrait cycles.
						if e.position.y >= r.end.y - 26.0 * PX:
							_confirm_archer(slot)
						else:
							_adjust(item.id, -1 if e.position.x < item.split else 1)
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
			KEY_TAB: _navigate("down" if not e.shift_pressed else "up")
			KEY_LEFT, KEY_A: _key("left")
			KEY_RIGHT, KEY_D: _key("right")
			KEY_ESCAPE, KEY_BACKSPACE: _key("back")
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _key("confirm")
			KEY_F5: _key("quick")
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


func _archer_pad_action(device_id: int, action: String) -> bool:
	if page != "archers" or host_setup:
		return false
	var slot := _pad_slot(device_id)
	if slot < 0:
		# A connected controller without a seat joins immediately if a seat is free.
		if config.humans < 4 and device_id in devices():
			config.humans += 1
			config.bots = 0 if config.mode == "campaign" else mini(config.bots, 4 - config.humans)
			_refresh_pads()
			slot = _pad_slot(device_id)
		if slot < 0:
			status = "Controle sem jogador."
			queue_redraw()
			return true
	match action:
		"left", "right":
			if not confirmed[slot]:
				_set_focus("p%d" % slot)
				_adjust("p%d" % slot, -1 if action == "left" else 1)
			elif focus.begins_with("p"):
				var bot_slot := int(focus.substr(1))
				if bot_slot >= config.humans and bot_slot < config.humans + config.bots:
					_adjust(focus, -1 if action == "left" else 1)
			return true
		"confirm":
			_set_focus("p%d" % slot)
			_confirm_archer(slot)
			return true
		"back":
			if confirmed[slot]:
				confirmed[slot] = false
				status = ""
				_set_focus("p%d" % slot)
				command.emit("navigate")
				queue_redraw()
			else:
				command.emit("navigate")
				_back()
			return true
		"add_bot":
			_add_bot()
			return true
		"rem_bot":
			_remove_bot()
			return true
		"quick":
			if _distribution.get("missing", 0) > 0:
				_activate("go")
				return true
			if not confirmed[slot]:
				confirmed[slot] = true
			if _all_confirmed():
				_activate("go")
			else:
				var missing := _pending_slot()
				status = "Aguardando P%d confirmar." % (missing + 1)
				queue_redraw()
			return true
	return false


func _pad_motion(e: InputEventJoypadMotion) -> void:
	if e.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		return
	# On the archer selection screen, each controller has an independent left stick.
	if page == "archers" and not host_setup:
		var st: Dictionary = _pad_sticks.get(e.device, {"vec": Vector2.ZERO, "step": ""})
		var v: Vector2 = st.vec
		v[0 if e.axis == JOY_AXIS_LEFT_X else 1] = e.axis_value
		st.vec = v
		var next_step := ""
		if v.length() >= .65:
			use_pad(e.device)
			if absf(v.x) >= absf(v.y):
				next_step = "left" if v.x < 0 else "right"
		elif v.length() >= .34:
			_pad_sticks[e.device] = st
			return
		if next_step != st.step:
			st.step = next_step
			_pad_sticks[e.device] = st
			if next_step != "":
				_archer_pad_action(e.device, next_step)
		else:
			_pad_sticks[e.device] = st
		return
	if e.device != last_pad and absf(e.axis_value) < .65:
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
	elif e.device != last_pad and page != "archers":
		return
	if page == "archers" and not host_setup and e.pressed:
		match e.button_index:
			JOY_BUTTON_DPAD_LEFT:
				_archer_pad_action(e.device, "left")
				return
			JOY_BUTTON_DPAD_RIGHT:
				_archer_pad_action(e.device, "right")
				return
			JOY_BUTTON_A:
				_archer_pad_action(e.device, "confirm")
				return
			JOY_BUTTON_B:
				_archer_pad_action(e.device, "back")
				return
			JOY_BUTTON_Y:
				_archer_pad_action(e.device, "add_bot")
				return
			JOY_BUTTON_X:
				_archer_pad_action(e.device, "rem_bot")
				return
			JOY_BUTTON_START:
				_archer_pad_action(e.device, "quick")
				return
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN:
				# Optional: allow toggling bot archer when bots exist.
				if config.bots > 0:
					var bot_slot: int = config.humans
					if focus.begins_with("p"):
						var cur := int(focus.substr(1))
						if cur >= config.humans and cur < config.humans + config.bots:
							bot_slot = cur
					_set_focus("p%d" % bot_slot)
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
			JOY_BUTTON_Y:
				if page == "settings":
					_activate("test_pad")
			JOY_BUTTON_START: _key("quick")
