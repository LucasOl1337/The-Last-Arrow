extends "res://ui/palette.gd"

const Players := preload("res://controls/players.gd")
const PadCheck := preload("res://ui/pad_check.gd")
const Comparison := preload("res://dev/comparison.gd")
const SfxLab := preload("res://dev/sfx_lab.gd")
const Preferences := preload("res://ui/preferences.gd")
const Rules := preload("res://sim/rules.gd")
const TITLE_LETTERS := preload("res://art/ui/px/lettering.png")
const TITLE_SHADE := preload("res://art/ui/px/dusk.png")
const ATTRIBUTE_LABELS := ["Corrida", "Esquiva", "Alcance", "Cadência"]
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
	"title": "versus", "archers": "p0", "rules": "go", "world": "go", "compare": "cmp_a", "tests": "test_slot",
	"sfx_lab": "cue_mizu_melee",
	"settings": "layout", "guide": "back", "pause": "continue", "result": "again",
	"lan": "host", "waiting": "back", "confirm": "back", "credits": "back", "test_pad": "back",
}
## Landmarks on the full-screen 480×270 logical world map (1920×1080 art/ui/px/world_map.png).
const ICE_NODE := Vector2(284, 72)
const ECLIPSE_NODE := Vector2(82, 132)
const WORLD_NODES := {
	"ice": ICE_NODE,
	"eclipse": ECLIPSE_NODE,
}
const WORLD_INFO := {
	"ice": "7 salões congelados",
	"eclipse": "6 fases · Muralhas, Rosácea, Abismo, Eclipse, Salão e Colunas",
}
const COOP_ROUTE := [
	Vector2(112, 156), Vector2(189, 148), Vector2(276, 174), Vector2(382, 150), Vector2(284, 72),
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
var pad_check: PadCheck
var seats := []
var _settings_focus := ""
var _guide_table := false
var _archers_snapshot: Dictionary = {}
var dev_mode := false
var dev_opts := DevMode.default_options():
	set(value):
		dev_opts = value
		if dev_mode:
			config.map = DevMode.level_id(value.map_mode)
var comparison := Comparison.new()
var sfx_lab := SfxLab.new()
var _test_return := "rules"
var _test_slot := 0
var _test_picks := []
var _test_map := ""
var _test_sfx := "atual"
var _test_banner := false
var _test_impact := false
var _before_dev: Dictionary = {}


func _ready() -> void:
	size = VIEW.size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	if connected and not host_setup and page == "archers" and ids.size() > config.humans and config.humans < 4:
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
	var bound: Array = config.get("pads", [])
	if not host_setup and page in ["rules", "world"] and bound.size() == config.humans:
		var live_pads: Array = []
		for pid in bound:
			live_pads.append(pid if (pid < 0 or pid in ids) else -1)
		_distribution = Players._describe(live_pads, combo)
	else:
		_distribution = Players.distribution(config.humans, ids, primary_pad, combo)
	if not host_setup and page == "archers":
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
	if page == "guide" and using_pad:
		_guide_table = false
	if page == "test_pad" or (page == "guide" and not _guide_table):
		var slots: Array = seats if previous == "pause" else config.get("pads", _distribution.pads)
		if page == "guide":
			var slot := maxi(0, slots.find(last_pad)) if using_pad else 0
			var hero: String = "mizu" if previous == "title" else config.characters[slot]
			pad_check.lesson(DevMode.base_hero(hero), DevMode.for_pick(hero))
		if page == "guide" and not using_pad:
			pad_check.keyboard_lesson(prefs)
		else:
			var families := {}
			for id: int in ids:
				families[id] = family(id)
			pad_check.sync(families, last_pad, slots if page == "guide" or previous == "pause" else [], prefs)
	elif pad_check.visible:
		pad_check.close()
	queue_redraw()


func _confirmed_slots() -> Array[int]:
	var out: Array[int] = []
	if host_setup:
		for i in config.humans:
			out.append(i)
		return out
	for i in config.humans:
		if confirmed[i]:
			out.append(i)
	return out


func _confirmed_count() -> int:
	return _confirmed_slots().size()


func _can_advance_archers() -> bool:
	if host_setup:
		return true
	if _distribution.get("missing", 0) > 0:
		return false
	if config.humans == 0:
		return config.bots >= 2
	return _confirmed_count() > 0


func _is_solo_training() -> bool:
	if host_setup or config.mode == "campaign" or config.bots != 0:
		return false
	if page == "archers":
		var ready := _confirmed_count()
		return ready == 1 or (ready == 0 and config.humans == 1)
	return config.humans == 1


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


func _commit_archers() -> void:
	var raw_pads: Array = _distribution.get("pads", [])
	_archers_snapshot = {
		"humans": config.humans,
		"bots": config.bots,
		"characters": config.characters.duplicate(),
		"confirmed": confirmed.duplicate(),
		"pads": raw_pads.duplicate(),
	}
	var slots := _confirmed_slots()
	var next_chars: Array = []
	var next_pads: Array = []
	for s: int in slots:
		next_chars.append(config.characters[s])
		next_pads.append(raw_pads[s] if s < raw_pads.size() else -1)
	for b in config.bots:
		var idx: int = config.humans + b
		if idx < config.characters.size():
			next_chars.append(config.characters[idx])
	while next_chars.size() < 4:
		next_chars.append(DEFAULT_MATCH.characters[next_chars.size()])
	config.humans = slots.size()
	config.characters = next_chars
	config["pads"] = next_pads
	if config.mode == "headhunter" and config.humans == 1 and config.bots == 0:
		config.mode = "versus"


func _restore_archers() -> void:
	if _archers_snapshot.is_empty():
		config.erase("pads")
		return
	var saved_humans: int = _archers_snapshot.humans
	var ids := devices()
	if not ids.is_empty():
		saved_humans = clampi(maxi(saved_humans, ids.size()), 1, 4)
	config.humans = saved_humans
	config.bots = 0 if config.mode == "campaign" else mini(config.bots, 4 - config.humans)
	var restored_chars: Array = _archers_snapshot.characters.duplicate()
	while restored_chars.size() < 4:
		restored_chars.append(DEFAULT_MATCH.characters[restored_chars.size()])
	config.characters = restored_chars
	confirmed = _archers_snapshot.confirmed.duplicate()
	if _archers_snapshot.has("pads"):
		_distribution["pads"] = _archers_snapshot.pads.duplicate()
	config.erase("pads")
	_archers_snapshot = {}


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


func _dev_setup() -> void:
	if _before_dev.is_empty():
		_before_dev = config.duplicate(true)
	dev_mode = true
	host_setup = false
	config = DEFAULT_MATCH.duplicate(true)
	dev_opts = DevMode.default_options()
	config.mode = "versus"
	config.humans = clampi(devices().size(), 1, 4)
	config.bots = 0
	config.characters = ["guts_gpt_opus", "guts_grokvid_opus", "guts_nb3_gem", "guts_3d_gem"]
	confirmed.fill(false)
	_archers_snapshot = {}
	config.erase("pads")
	open("archers")


func _active_roster() -> Array:
	return DevMode.DEV_ROSTER if dev_mode else HEROES


func _versus_setup() -> void:
	dev_mode = false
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
	_archers_snapshot = {}
	config.erase("pads")
	open("archers")


func _campaign_setup() -> void:
	dev_mode = false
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
	_archers_snapshot = {}
	config.erase("pads")
	open("archers")


func open(next: String, hint := "") -> void:
	if next == "setup":
		next = "archers"
	_stop_repeat()
	var leaving_test := page == "test_pad"
	if leaving_test or page == "guide":
		pad_check.close()
	if next == "test_pad":
		_settings_focus = focus
	if next == "guide":
		_guide_table = false
	_keypad = false
	if next in ["guide", "settings", "credits"]:
		if page in ["pause", "title", "archers", "rules", "world"]:
			previous = page
	if next == "title" and not _before_dev.is_empty():
		DevMode.unload()
		dev_opts = DevMode.default_options()
		config = _before_dev
		_before_dev = {}
		dev_mode = false
		command.emit("dev_sfx")
	elif next == "title":
		dev_mode = false
		command.emit("dev_sfx")
	if next == "title" and not _before_campaign.is_empty():
		config = _before_campaign
		_before_campaign = {}
	if next in ["title", "lan"]:
		_archers_snapshot = {}
		config.erase("pads")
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
	if next in ["archers", "rules", "world"] and config.mode != "campaign" and not dev_mode:
		if config.map not in ACTIVE_MAPS:
			config.map = ACTIVE_MAPS[0]
	page = next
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
		if page == "compare" and comparison.tick(dt):
			queue_redraw()
		if page == "sfx_lab" and sfx_lab.tick(dt):
			queue_redraw()
		# A modest animation rate keeps the static interfaces economical.
		if page in ["title", "world"] or _clock - _entry_time < .4:
			queue_redraw()


func _draw() -> void:
	items.clear()
	px_space()
	if page == "title":
		_title()
		return
	if page == "world":
		_world()
		return
	if page in ["pause", "result"] or (page in ["guide", "settings", "credits", "test_pad"] and previous == "pause"):
		fill(0, 0, GRID.x, GRID.y, Color(.012, .037, .043, .72))
		if dev_mode:
			fill(0, 249, GRID.x, 21, Color("061418"))
	else:
		var theme: String = Campaign.THEMES.get(config.map, config.map)
		if theme == "eclipse" or theme in DevMode.Maps.ECLIPSE:
			draw_texture_rect(DevMode.eclipse_asset("res://dev/maps/eclipse/eclipse_5_bg.webp"),
					Rect2(Vector2.ZERO, Vector2(GRID)), false, Color(.56, .52, .62))
		else:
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
		"compare": comparison.draw(self)
		"sfx_lab": sfx_lab.draw(self)
		"tests": _tests()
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
	art(TITLE_SHADE, Vector2.ZERO)
	_mode_banner("versus", "Duelo ou treino", 0)
	_mode_banner("coop", "As Cinco Fendas", 1)
	# The four inscriptions share the same centres and targets as the text links.
	var secondary := ["lan", "guide", "settings", "quit"]
	for i in secondary.size():
		if i > 0 and focus not in [secondary[i - 1], secondary[i]]:
			_title_ink(Vector2(56 + i * 92, 227), Rect2(306, 49, 8, 12))
		_title_link(secondary[i], Rect2(58 + i * 92, 215, 88, 24), i)
	_title_link("dev", Rect2(396, 10, 70, 18))
	tiny("v" + ProjectSettings.get_setting("application/config/version", ""), 14, 262, MUTED)
	_bottom_hint(false)


func _mode_banner(id: String, subtitle: String, column: int) -> void:
	var hot := focus == id
	var cx := 152 + column * 176
	var r := Rect2(cx - 72, 149, 144, 44)
	items.append({"id": id, "rect": to_units(r.grow_individual(4, 0, 4, 17)), "cycle": false})
	var cell := r.size * TV_DENSITY
	if hot:
		r.position.y -= 2
	draw_texture_rect_region(TITLE_LETTERS, r, Rect2(Vector2(column, int(hot)) * cell, cell))
	if hot:
		var drift := roundf(2.0 * sin(_clock * 3.2)) if prefs.motion else 0.0
		_title_ink(Vector2(cx + drift, 188), Rect2(0, 48, 144, 18))
	write(subtitle, cx, 204, PALE if hot else Color("ccddd4"), 1, CENTER, INK)


func _title_ink(center: Vector2, cell: Rect2) -> void:
	# Only the painted cells use TV density; their positions stay on the UI grid.
	const SHEET := preload("res://art/ui/px/title_ink.png")
	var source := Rect2(cell.position * TV_DENSITY, cell.size * TV_DENSITY)
	draw_texture_rect_region(SHEET, Rect2(center - cell.size * .5, cell.size), source)


func _title_link(id: String, rect: Rect2, column := 0) -> void:
	items.append({"id": id, "rect": to_units(rect), "cycle": false})
	var hot := focus == id
	if id == "dev":
		_title_ink(rect.get_center(), Rect2(144 + 80 * int(hot), 48, 80, 32))
	else:
		_title_ink(rect.get_center(), Rect2(92 * column, 24 * int(hot), 92, 24))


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
	var ready_count := _confirmed_count()
	var active_slot := _pad_slot(last_pad) if using_pad else -1
	var can_preview: bool = active_slot >= 0 and confirmed[active_slot]
	var sub := "Cada controle escolhe sua coluna. Controles extras são opcionais."
	if coop:
		sub = "As Cinco Fendas · De 1 a 4 arqueiros locais, sem fogo amigo."
	elif host_setup:
		sub = "Duelo em rede · Escolha o arqueiro do anfitrião (P1) e do convidado (P2)."
	_heading("Escolha seu arqueiro", sub)
	var hero_hint := ""
	for i in 4:
		var r := _column(i)
		var cx := r.get_center().x
		var key := "p%d" % i
		var occupied := i < count
		var human: bool = i < config.humans
		var hot := focus == key
		var missing_pad: bool = occupied and human and not host_setup and combo and i < _distribution.pads.size() and _distribution.pads[i] < 0
		var optional_seat: bool = occupied and human and not host_setup and not missing_pad and not confirmed[i] and (ready_count > 0 or (config.humans >= 2 and i > 0))
		var ink: Color = SLOT[i] if occupied else EDGE
		var border := Color("8be8a8") if (occupied and human and confirmed[i]) else GOLD if hot else (Color(ink, .38) if optional_seat else Color(ink, .65 if occupied else .35))
		var fill_col := Color("123236f2") if hot else (Color("06161bd6") if optional_seat else (Color("081d22eb") if occupied else Color("051317c8")))
		box(r, fill_col, border, 2 if hot or (occupied and human and confirmed[i]) else 1,
				Color(border, .25) if hot or (occupied and human and confirmed[i]) else CLEAR)
		# Header strip
		var tag := ("P%d" % (i + 1)) if human else ("BOT %d" % (i + 1)) if occupied else ("VAGA %d" % (i + 1))
		var header_col := Color(ink, .72) if optional_seat else (ink if occupied else Color("173136"))
		fill(r.position.x + 2, r.position.y + 2, r.size.x - 4, 14, header_col)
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
					if not can_preview:
						hints([["y", "+ Bot"]], cx, r.position.y + 105, pad_family, CENTER, TEXT if hot else MUTED)
				else:
					write("Clique · + Bot", cx, r.position.y + 102, TEXT if hot else MUTED, 1, CENTER)
			elif not host_setup:
				write("Conecte controle", cx, r.position.y + 102, MUTED, 1, CENTER)
			continue
		items.append({"id": key, "rect": to_units(r), "cycle": not (human and confirmed[i] and not host_setup), "split": cx * PX})
		var pick: String = config.characters[i]
		var hero := DevMode.base_hero(pick)
		var opts := DevMode.for_pick(pick)
		var splash_rect := Rect2(r.position.x + 6, r.position.y + 18, 92, 54)
		box(splash_rect.grow(1), INK, Color(ink, .35 if optional_seat else .55))
		var tex: Texture2D
		var src := Rect2(0, 0, 384, 225)
		match hero:
			"knight":
				tex = DevMode.portrait(opts)
				src = Rect2(0, 42, 640, 376)
			"itachi_astra": tex = DevMode.itachi_astra_portrait()
			"itachi_neon": tex = DevMode.itachi_neon_portrait()
			"itachi_opus": tex = DevMode.itachi_opus_portrait()
			"sol": tex = DevMode.sol_portrait()
			_:
				if DevMode.mizu_skin(opts) != "":
					tex = DevMode.mizu_claude_portrait()
				else:
					tex = SPLASH[hero]
					src.position.y = 12
		var splash_tint := Color(.72, .78, .82, .9) if optional_seat and not hot else Color.WHITE
		draw_texture_rect_region(tex, splash_rect, src, splash_tint)
		if not (human and confirmed[i] and not host_setup):
			var cy := splash_rect.get_center().y
			box(Rect2(r.position.x + 7, cy - 6, 9, 13), Color("041216d8"), Color(GOLD, .45) if hot else CLEAR)
			box(Rect2(r.end.x - 16, cy - 6, 9, 13), Color("041216d8"), Color(GOLD, .45) if hot else CLEAR)
			chevron(Vector2(r.position.x + 11, cy), false, GOLD if hot else (MUTED if optional_seat else PALE))
			chevron(Vector2(r.end.x - 11, cy), true, GOLD if hot else (MUTED if optional_seat else PALE))
		var sub_color: Color = HERO[hero][3]
		var name_color := MUTED if optional_seat and not hot else PALE
		if hero == "itachi_astra":
			_write_fit(DevMode.label(pick), r.position.x + 4, r.position.y + 83, r.size.x - 8, name_color)
			if hot and status.is_empty():
				hero_hint = HERO[hero][2]
		else:
			write(DevMode.label(pick), cx, r.position.y + 83, name_color, 1, CENTER)
			if hero in ["itachi_neon", "itachi_opus"] and hot and status.is_empty():
				hero_hint = HERO[hero][2]
		write(HERO[hero][1], cx, r.position.y + 93, Color(sub_color, .72) if optional_seat and not hot else sub_color, 1, CENTER)
		_draw_hero_stats(hero, Rect2(r.position.x + 6, r.position.y + 96, r.size.x - 12, 44), optional_seat and not hot)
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
			if missing_pad:
				state_label = "Sem controle"
				badge_bg = Color("2b1315")
				badge_fg = RED
			elif confirmed[i]:
				state_label = "PRONTO"
				badge_bg = Color("123e38")
				badge_fg = Color("aff1b5")
			elif optional_seat:
				state_label = "Opcional · entrar"
				badge_bg = Color("13272d")
				badge_fg = PALE if hot else MUTED
			else:
				state_label = "Confirmar"
				badge_bg = Color("362c22")
				badge_fg = GOLD
		box(badge, badge_bg, Color(badge_fg, .55 if optional_seat else .65))
		if optional_seat and using_pad:
			var slot_fam := family(_distribution.pads[i]) if i < _distribution.pads.size() and _distribution.pads[i] >= 0 else pad_family
			var opt_text := "Opcional"
			var iw := float(glyph_width("a"))
			var gap := 4.0
			var tw := _tv_width(opt_text)
			var start_x := badge.get_center().x - (iw + gap + tw) * .5
			var mid := badge.position.y + floorf(badge.size.y * .5)
			pad_glyph("a", Vector2(start_x + iw * .5, mid), slot_fam)
			_write_fit(opt_text, start_x + iw + gap, mid + 4, badge.size.x - iw - gap - 8.0, badge_fg)
		else:
			write(state_label, cx, badge.position.y + 11, badge_fg, 1, CENTER)
	# Exclusive status / guidance strip above footer (never overlaps buttons).
	var needs: int = 0 if host_setup else _distribution.get("missing", 0)
	var strip_text := hero_hint if status.is_empty() else status
	var strip_color := RED if not status.is_empty() else MUTED
	if strip_text.is_empty():
		if needs > 0:
			strip_text = _distribution.get("text", "")
			strip_color = RED
		elif _is_solo_training():
			if config.humans >= 2 and ready_count == 1:
				var who := _confirmed_slots()[0] + 1
				strip_text = "Treino livre · P%d pronto · Outros controles são opcionais — avance já" % who
			else:
				var arena: String = DevMode.arena_name(dev_opts.map_mode) if dev_mode else MAPS.get(config.map, "Fortaleza de Gelo")
				strip_text = "Treino livre · 1 jogador sem bots · Avance para treinar na " + arena
			strip_color = HINT
		elif _can_advance_archers() and not _all_confirmed():
			if coop and ready_count == 1:
				var who := _confirmed_slots()[0] + 1
				strip_text = "Expedição solo · P%d pronto · Outros controles são opcionais — avance já" % who
				strip_color = HINT
			else:
				var plural := "es" if ready_count > 1 else ""
				var s_end := "s" if ready_count > 1 else ""
				strip_text = "%d jogador%s pronto%s · Outros controles são opcionais — avance já" % [ready_count, plural, s_end]
				strip_color = Color("aff1b5")
		elif not _can_advance_archers():
			if config.humans >= 2:
				strip_text = "Confirme seu arqueiro para entrar · Outros controles são opcionais"
			else:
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
		if can_preview:
			tip_pairs.append(["y", "Como jogar"])
		elif not coop and not host_setup:
			tip_pairs.append(["y", "+ Bot"])
		if not coop and not host_setup and config.bots > 0:
			tip_pairs.append(["x", "- Bot"])
		tip_pairs.append(["a", "Avançar" if _can_advance_archers() else "Pronto"])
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


## Base movement, dodge speed, close-range reach, normal shots per second.
## One reference per attribute, independent of which players are on screen.
static func _hero_attributes(hero: String) -> Vector4:
	var s: Dictionary = Rules.HEROES[DevMode.base_hero(hero)]
	return Vector4(s.run, s.dash, s.reach, float(Rules.HZ) / s.shot)


static func _hero_bars(hero: String, roster: Array) -> Vector4:
	var best := Vector4.ZERO
	for id: String in roster:
		best = best.max(_hero_attributes(id))
	return _hero_attributes(hero) / best


func _draw_hero_stats(hero: String, area: Rect2, dimmed: bool) -> void:
	var bars := _hero_bars(hero, _active_roster())
	var ink := MUTED if dimmed else TEXT
	var jade := Color("23af90")
	box(area, Color("041115"), Color(EDGE, .35))
	# Full words at TV resolution; continuous lengths retain small differences.
	var scale_px := PX / float(TV_DENSITY)
	draw_set_transform(area.position * PX, 0, Vector2.ONE * scale_px)
	var start := 184.0
	var width := area.size.x * TV_DENSITY - start - 14.0
	for i in ATTRIBUTE_LABELS.size():
		var y := 27.0 + i * 40.0
		draw_string(TV_FONT, Vector2(13, y + 11), ATTRIBUTE_LABELS[i], LEFT, -1, 34, ink)
		draw_rect(Rect2(start, y - 7, width, 14), Color("233b3b"))
		var extent := roundf(width * bars[i])
		draw_rect(Rect2(start, y - 7, extent, 14), Color(jade, .76) if dimmed else jade)
		draw_rect(Rect2(start, y - 7, extent, 3), Color(HINT, .6) if dimmed else HINT)
	px_space()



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
		var pick: String = config.characters[i]
		face(DevMode.base_hero(pick), Vector2(sx, 62), true, Color.WHITE, DevMode.for_pick(pick))
		var who := ("P%d" if i < config.humans else "BOT %d") % (i + 1)
		if dev_mode and count == 4:
			tiny(who, sx + 20, 68, SLOT[i])
			write(DevMode.label(pick), sx + 20, 78, PALE)
		else:
			write(who, sx + 20, 74, SLOT[i])
			write(DevMode.label(pick), sx + 20 + measure(who) + 5, 74, PALE)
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
	if dev_mode:
		_button("tests", "Testes rápidos", Rect2(175, 239, 130, 19))
	var go_text := "Falta 1 controle" if needs == 1 else ("Faltam %d controles" % needs if needs > 1 else "Escolher mapa")
	_button("go", go_text, Rect2(315, 238, 142, 21), true, false, "menu")


func _world() -> void:
	var coop: bool = config.mode == "campaign"
	var solo := _is_solo_training()
	# Full-screen 16:9 TowerFall-style overworld map (1920×1080 native art).
	draw_texture_rect(WORLD_MAP, Rect2(Vector2.ZERO, Vector2(GRID)), false)
	if prefs.motion:
		for i in 22:
			var t := _clock
			var sx := fposmod(190.0 + i * 29.3 + sin(t * .7 + i) * 7.0, 210.0) + 170.0
			var sy := fposmod(i * 17.7 + t * (4.0 + i % 4 * 1.4), 112.0)
			var a := .25 + .28 * sin(t * 2.1 + i * 1.3)
			fill(sx, sy, 1, 1, Color("e6fbff", a))
	var pulse := sin(_clock * 4.2) * 1.4 if prefs.motion else 0.0
	# Compact floating TowerFall-style header plaque in the calm top-left ocean.
	var arena_title: String = MAPS.get(config.map, MAPS["ice"])
	var mode_sub := "Co-op · As Cinco Fendas" if coop else (("Duelo em rede · " if host_setup else ("Treino livre · " if solo else "Versus · ")) + arena_title)
	if dev_mode:
		mode_sub = DevMode.arena_name(dev_opts.map_mode)
	if coop and config.hardcore:
		mode_sub += " · Hardcore"
	var plaque_w := clampf(maxf(142.0, _tv_width(mode_sub) + 22.0), 142.0, 224.0)
	var plaque := Rect2(14, 11, plaque_w, 30)
	box(plaque.grow(1), Color("030d12a8"), Color(GOLD, .42), 2)
	box(plaque, Color("06171fd8"), Color(GOLD, .78), 1, Color(GOLD, .28))
	gem(Vector2(plaque.position.x + 8, plaque.position.y + 11), 2, GOLD)
	write("MAPA-MÚNDI", plaque.position.x + 15, plaque.position.y + 15, PALE, 1, LEFT, CLEAR, INK)
	write(mode_sub, plaque.position.x + 8, plaque.position.y + 26, HINT if solo or coop else MUTED, 1, LEFT, CLEAR, INK)
	if coop:
		var reached := _unlocked(config.hardcore)
		var idx: int = clampi(config.stage - 1, 0, COOP_ROUTE.size() - 1)
		_draw_world_coop(reached, idx, pulse)
		var stage_name: String = Campaign.NAMES["rift%d" % config.stage]
		# Floating nameplate near the selected rift node.
		var sel_pos: Vector2 = COOP_ROUTE[idx]
		var tag_txt := "%d · %s" % [idx + 1, stage_name]
		var tag_w := clampf(_tv_width(tag_txt) + 22.0, 96.0, 152.0)
		var tag_x := clampf(sel_pos.x - tag_w * .5, 16.0, 464.0 - tag_w)
		var tag_y := sel_pos.y + 16.0 if sel_pos.y < 192.0 else sel_pos.y - 31.0
		var tag_r := Rect2(tag_x, tag_y, tag_w, 15)
		box(tag_r.grow(1), Color("030b0da8"), Color(GOLD, .45))
		box(tag_r, Color("061820eb"), GOLD)
		write(tag_txt, tag_r.get_center().x, tag_r.position.y + 11, PALE, 1, CENTER, CLEAR, INK)
		# Compact floating bottom stage selector.
		_row("stage", "Fase %d / %d" % [config.stage, reached], stage_name, Rect2(84, 238, 224, 20), 134)
	elif dev_mode:
		var index := DevMode.MAP_MODES.find(dev_opts.map_mode)
		var is_ice: bool = dev_opts.map_mode in ["ice", "atual", "nanobanana"]
		var node: Vector2 = ICE_NODE if is_ice else ECLIPSE_NODE
		var other_node: Vector2 = ECLIPSE_NODE if is_ice else ICE_NODE
		_draw_world_inactive_node(other_node, "eclipse" if is_ice else "ice")
		if is_ice:
			_draw_world_ice_beacon(node, pulse)
		else:
			_draw_world_eclipse_beacon(node, pulse)
		var tag := Rect2(clampf(node.x - 84, 10, 302), node.y + 18, 168, 16)
		box(tag, Color("061820eb"), GOLD)
		write(DevMode.MAP_LABELS[dev_opts.map_mode], tag.get_center().x, tag.position.y + 12, PALE, 1, CENTER)
		_row("dev_map", "Mapa %d/%d" % [index + 1, DevMode.MAP_MODES.size()], DevMode.MAP_LABELS[dev_opts.map_mode], Rect2(84, 238, 224, 20), 153)
		if not status and not _distribution.get("missing", 0):
			box(Rect2(84, 217, 312, 16), Color("061820eb"), EDGE)
			write(DevMode.progression(dev_opts.map_mode, solo), 240, 229, HINT, 1, CENTER)
	else:
		# Versus & LAN: Fortaleza de Gelo and Cidade do Eclipse on the world map.
		if config.map not in ACTIVE_MAPS:
			config.map = ACTIVE_MAPS[0]
		# Draw inactive destinations first, then the active animated beacon on top.
		for map_id: String in ACTIVE_MAPS:
			if map_id == config.map:
				continue
			var pos: Vector2 = WORLD_NODES.get(map_id, ICE_NODE)
			_draw_world_inactive_node(pos, map_id)
			var dim_name: String = MAPS[map_id].to_upper()
			var dim_w := clampf(_tv_width(dim_name) + 18.0, 96.0, 140.0)
			var dim_x := clampf(pos.x - dim_w * .5, 10.0, 470.0 - dim_w)
			var dim_r := Rect2(dim_x, pos.y + 15, dim_w, 14)
			box(dim_r, Color("06151cd0"), Color(EDGE, .65))
			write(dim_name, dim_r.get_center().x, dim_r.position.y + 10, MUTED, 1, CENTER, CLEAR, INK)
		var sel_node: Vector2 = WORLD_NODES.get(config.map, ICE_NODE)
		if config.map == "eclipse":
			_draw_world_eclipse_beacon(sel_node, pulse)
		else:
			_draw_world_ice_beacon(sel_node, pulse)
		var sel_name: String = MAPS[config.map].to_upper()
		var tag_w := clampf(_tv_width(sel_name) + 26.0, 124.0, 152.0)
		var tag_x := clampf(sel_node.x - tag_w * .5, 10.0, 470.0 - tag_w)
		var tag_r := Rect2(tag_x, sel_node.y + 19, tag_w, 15)
		box(tag_r.grow(1), Color("030b0da8"), Color(GOLD, .45))
		box(tag_r, Color("061820eb"), GOLD, 1, Color(GOLD, .3))
		gem(Vector2(tag_r.position.x + 6, tag_r.get_center().y), 1, GOLD)
		gem(Vector2(tag_r.end.x - 7, tag_r.get_center().y), 1, GOLD)
		write(sel_name, tag_r.get_center().x, tag_r.position.y + 11, PALE, 1, CENTER, CLEAR, INK)
		if not status and not _distribution.get("missing", 0):
			var desc: String = WORLD_INFO.get(config.map, "")
			if desc:
				var pill_w := clampf(_tv_width(desc) + 24.0, 140.0, 340.0)
				box(Rect2(240.0 - pill_w * .5, 217, pill_w, 16), Color("061820eb"), Color(GOLD, .45))
				write(desc, 240, 229, HINT, 1, CENTER)
		var map_idx := maxi(0, ACTIVE_MAPS.find(config.map))
		_row("map", "Arena %d/%d" % [map_idx + 1, ACTIVE_MAPS.size()], MAPS[config.map], Rect2(84, 238, 224, 20), 146)
	var needs: int = 0 if host_setup else _distribution.get("missing", 0)
	var info: String = status if status else (str(_distribution.get("text", "")) if needs > 0 else "")
	if info:
		var err_w := clampf(_tv_width(info) + 24.0, 140.0, 360.0)
		var err_r := Rect2(240.0 - err_w * .5, 218, err_w, 15)
		box(err_r, Color("200c0ee8"), RED)
		write(info, 240, err_r.position.y + 11, RED, 1, CENTER)
	_button("back", "Voltar", Rect2(14, 238, 62, 20))
	var go_text := "Falta 1 controle" if needs == 1 else ("Faltam %d controles" % needs if needs > 1 else ("Criar sala" if host_setup else ("Treinar" if solo else ("Assistir" if config.humans == 0 else "Começar"))))
	_button("go", go_text, Rect2(316, 237, 150, 22), true, false, "menu")


## Crisp 1080p animated beacon highlighting Fortaleza de Gelo on the full-screen map.
func _draw_world_ice_beacon(center: Vector2, pulse: float) -> void:
	var s := float(TV_DENSITY)
	var p := center * s
	var pr := pulse * s
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * (PX / s))
	draw_circle(p, 74.0 + pr, Color("84f0ff22"), true)
	draw_arc(p, 58.0 + pr, 0.0, TAU, 64, Color("030b0de0"), 11.0, true)
	draw_arc(p, 58.0 + pr, 0.0, TAU, 64, GOLD, 5.5, true)
	draw_arc(p, 42.0, 0.0, TAU, 48, Color("030b0db8"), 6.0, true)
	draw_arc(p, 42.0, 0.0, TAU, 48, Color("84f0ff"), 3.5, true)
	for angle: float in [0.0, PI * .5, PI, PI * 1.5]:
		var dir := Vector2.from_angle(angle)
		draw_line(p + dir * (48.0 + pr), p + dir * (66.0 + pr), Color("030b0de0"), 8.0, true)
		draw_line(p + dir * (49.0 + pr), p + dir * (65.0 + pr), PALE, 3.5, true)
	var tip := p + Vector2(0.0, -76.0 - pr)
	var outer := PackedVector2Array([tip + Vector2(0, -18), tip + Vector2(14, 0), tip + Vector2(0, 18), tip + Vector2(-14, 0)])
	var inner := PackedVector2Array([tip + Vector2(0, -13), tip + Vector2(10, 0), tip + Vector2(0, 13), tip + Vector2(-10, 0)])
	var gleam := PackedVector2Array([tip + Vector2(0, -7), tip + Vector2(5, 0), tip + Vector2(0, 7), tip + Vector2(-5, 0)])
	draw_colored_polygon(outer, Color("030b0de8"))
	draw_colored_polygon(inner, GOLD)
	draw_colored_polygon(gleam, PALE)
	px_space()


## Crisp 1080p animated eclipse beacon highlighting Cidade do Eclipse on the world map.
func _draw_world_eclipse_beacon(center: Vector2, pulse: float) -> void:
	var s := float(TV_DENSITY)
	var p := center * s
	var pr := pulse * s
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * (PX / s))
	draw_circle(p, 76.0 + pr, Color("c47cff28"), true)
	draw_circle(p, 58.0 + pr, Color("ff9e5e26"), true)
	draw_arc(p, 58.0 + pr, 0.0, TAU, 64, Color("030b0de0"), 11.0, true)
	draw_arc(p, 58.0 + pr, 0.0, TAU, 64, GOLD, 5.5, true)
	draw_circle(p, 35.0, Color("140a1ae0"), true)
	draw_arc(p, 38.0, 0.0, TAU, 48, Color("ff9e5e"), 4.5, true)
	draw_arc(p, 44.0, 0.0, TAU, 48, Color("ffd78390"), 2.0, true)
	for angle: float in [0.0, PI * .5, PI, PI * 1.5]:
		var dir := Vector2.from_angle(angle)
		draw_line(p + dir * (48.0 + pr), p + dir * (66.0 + pr), Color("030b0de0"), 8.0, true)
		draw_line(p + dir * (49.0 + pr), p + dir * (65.0 + pr), PALE, 3.5, true)
	var tip := p + Vector2(0.0, -76.0 - pr)
	var outer := PackedVector2Array([tip + Vector2(0, -18), tip + Vector2(14, 0), tip + Vector2(0, 18), tip + Vector2(-14, 0)])
	var inner := PackedVector2Array([tip + Vector2(0, -13), tip + Vector2(10, 0), tip + Vector2(0, 13), tip + Vector2(-10, 0)])
	var gleam := PackedVector2Array([tip + Vector2(0, -7), tip + Vector2(5, 0), tip + Vector2(0, 7), tip + Vector2(-5, 0)])
	draw_colored_polygon(outer, Color("030b0de8"))
	draw_colored_polygon(inner, GOLD)
	draw_colored_polygon(gleam, PALE)
	px_space()


## Subtle dormant medallion for an unselected official Versus/LAN arena on the world map.
func _draw_world_inactive_node(center: Vector2, map_id: String) -> void:
	var s := float(TV_DENSITY)
	var p := center * s
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * (PX / s))
	var ring := Color("ffae6e") if map_id == "eclipse" else Color("84f0ff")
	draw_circle(p, 40.0, Color("030b0dc8"), true)
	draw_arc(p, 35.0, 0.0, TAU, 48, Color(ring, .72), 4.0, true)
	draw_circle(p, 24.0, Color("140a1ad8") if map_id == "eclipse" else Color("0a232cd8"), true)
	draw_arc(p, 24.0, 0.0, TAU, 36, Color(PALE, .55), 2.0, true)
	px_space()


## Crisp 1080p Co-op route and five numbered rift medallions on the full-screen map.
func _draw_world_coop(reached: int, idx: int, pulse: float) -> void:
	var s := float(TV_DENSITY)
	var pr := pulse * s
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * (PX / s))
	# Dotted route connecting the five geographical landmarks.
	for i in range(1, COOP_ROUTE.size()):
		var a: Vector2 = COOP_ROUTE[i - 1] * s
		var b: Vector2 = COOP_ROUTE[i] * s
		var dist := a.distance_to(b)
		var steps := maxi(2, ceili(dist / 36.0))
		var col := GOLD if i < reached else Color("9db4b2")
		for j in range(1, steps):
			var pt := a.lerp(b, float(j) / steps)
			if pt.distance_to(a) < 48.0 or pt.distance_to(b) < 48.0:
				continue
			draw_circle(pt, 8.0, Color("030b0de0"), true)
			draw_circle(pt, 4.5, col, true)
	# Five stage medallions.
	for i in COOP_ROUTE.size():
		var p: Vector2 = COOP_ROUTE[i] * s
		var selected := i == idx
		var unlocked := i < reached
		var tone := GOLD if selected else Color("b5ed7c") if unlocked else Color("7c9b94")
		if selected:
			draw_circle(p, 64.0 + pr, Color("ffd78328"), true)
			draw_arc(p, 49.0 + pr, 0.0, TAU, 56, Color("030b0de0"), 9.5, true)
			draw_arc(p, 49.0 + pr, 0.0, TAU, 56, GOLD, 4.5, true)
			var tip := p + Vector2(0.0, -64.0 - pr)
			var outer := PackedVector2Array([tip + Vector2(0, -14), tip + Vector2(11, 0), tip + Vector2(0, 14), tip + Vector2(-11, 0)])
			var inner := PackedVector2Array([tip + Vector2(0, -10), tip + Vector2(7.5, 0), tip + Vector2(0, 10), tip + Vector2(-7.5, 0)])
			draw_colored_polygon(outer, Color("030b0de8"))
			draw_colored_polygon(inner, GOLD)
		draw_circle(p, 38.0, Color("030b0de8"), true)
		draw_circle(p, 33.0, tone, true)
		draw_circle(p, 27.5, tone if selected else Color("081b21"), true)
		_glyph_text(str(i + 1), p, 34, DARK if selected else tone)
	px_space()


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
	if not _guide_table:
		_heading("Como jogar", "Experimente os comandos sem sair do lugar.")
		if using_pad:
			hints([["menu", PadStyle.label("menu", pad_family) + "  ·  Voltar"]], 457, 253, pad_family, RIGHT)
		else:
			_button("back", "Esc · Voltar", Rect2(23, 240, 90, 18), true)
			_button("guide_table", "Tab · Tabela de comandos", Rect2(285, 240, 172, 18))
		return
	_heading("Como jogar", "Um acerto elimina. Atravesse qualquer borda para voltar pelo lado oposto.")
	box(Rect2(23, 57, 434, 110), Color("071c20f2"), EDGE)
	var platform: bool = prefs.layout == "platform"
	var classic: bool = prefs.layout == "classic"
	var columns := [
		["AÇÃO", "Andar e mirar", "Pular", "Atirar", "Esquivar", "Corpo a corpo", "Poder", "Pausar"],
		["P1 · " + ("MOUSE" if prefs.layout == "mouse" else str(LAYOUT_LABEL[prefs.layout]).to_upper()), "WASD" if classic else ("A, D e mouse" if platform else "WASD e mouse"), "W" if platform else "Espaço", "Q" if classic else "Clique esquerdo", "Espaço" if platform else "Shift esquerdo", "E" if classic else "E ou clique direito", "R", "Esc"],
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
	_button("back", "Esc · Voltar", Rect2(23, 240, 90, 18), true)
	_button("guide_table", "Tab · Testar comandos", Rect2(285, 240, 172, 18))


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


func _tests() -> void:
	_heading("Testes rápidos", "Troque personagem, mapa, kit de SFX ou o protótipo Impacto em tempo real.")
	var who := ("P%d" if _test_slot < config.humans else "BOT %d") % (_test_slot + 1)
	_row("test_slot", "Participante", who, Rect2(80, 54, 320, 17), 174)
	_row("test_pick", "Personagem", DevMode.label(_test_picks[_test_slot]), Rect2(80, 73, 320, 17), 174)
	_row("test_map", "Mapa", DevMode.MAP_LABELS[_test_map], Rect2(80, 92, 320, 17), 174)
	_row("test_sfx", "Kit de SFX", DevMode.sfx_label(_test_sfx), Rect2(80, 111, 320, 17), 174)
	_row("test_banner", "Faixa de atalhos", "Sim" if _test_banner else "Não", Rect2(80, 130, 320, 17), 174)
	_row("test_impact", "Protótipo Impacto", "Ligado" if _test_impact else "Desligado", Rect2(80, 149, 320, 17), 174)
	_button("compare", "Comparar animações", Rect2(80, 172, 156, 19))
	_button("sfx_lab", "Laboratório de SFX", Rect2(244, 172, 156, 19))
	write(DevMode.hints(using_pad) + ("" if using_pad else " · [6] Impacto"), 240, 206, HINT, 1, CENTER)
	if _restart_test():
		write("Mudar de classe reinicia a partida e zera os pontos.", 240, 221, GOLD, 1, CENTER)
	_button("back", "Voltar", Rect2(80, 233, 95, 20))
	_button("apply_test", "Reiniciar partida" if _restart_test() else "Aplicar", Rect2(204, 233, 196, 20), true)

func _restart_test() -> bool:
	for i in config.humans + config.bots:
		if _test_return == "pause" and DevMode.base_hero(_test_picks[i]) != DevMode.base_hero(config.characters[i]):
			return true
	return false

func _pause() -> void:
	if dev_mode:
		var dev_sub := status if status else "%s · %s" % [DevMode.MAP_LABELS[dev_opts.map_mode], DevMode.sfx_label(dev_opts.get("sfx_kit", "atual"))]
		_dialog("Pausa", dev_sub, 24, 218, 256)
		var ids := ["continue", "sfx_lab", "tests", "guide", "settings", "home"]
		var labels := ["Continuar", "Laboratório de SFX", "Testes rápidos", "Como jogar", "Opções", "Sair da partida"]
		for i in ids.size():
			_button(ids[i], labels[i], Rect2(156, 86 + 24 * i, 168, 19), i == 0)
		return
	var sub := "O outro jogador continua na arena." if in_duel else "O combate espera por você."
	_dialog("Duelo em rede" if in_duel else "Pausa", status if status else sub, 56, 158)
	for i in 4:
		_button(["continue","guide","settings","home"][i], ["Continuar","Como jogar","Opções","Sair da partida"][i],
				Rect2(170, 111 + 22 * i, 140, 18), i == 0)


func _result() -> void:
	var winner: int = match_state.winner
	var f: Dictionary = match_state.fighters[winner] if winner >= 0 else {}
	var title: String = "Empate" if f.is_empty() else visual_label(f.hero, DevMode.for_slot(dev_opts, winner) if dev_mode else {}) + " venceu"
	var coop: bool = match_state.mode == "campaign"
	var caption: String
	if coop:
		title = "Fendas seladas!" if match_state.cleared else "Fim da expedição"
		caption = "%s  /  %s  /  Onda %d" % [match_state.stage_name, "Hardcore" if match_state.hardcore else "Normal", match_state.wave]
	elif dev_mode:
		caption = DevMode.arena_name(dev_opts.map_mode) + "    /    " + DevMode.MAP_LABELS[dev_opts.map_mode]
	else:
		caption = MAPS.get(match_state.map, MAPS["ice"]) + "    /    " + MODES[match_state.mode]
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
		face(hero, Vector2(91, y + 1), true, Color.WHITE, DevMode.for_slot(dev_opts, i))
		write(("P%d" if match_state.fighters[i].human else "BOT %d") % (i + 1), 112, y + 13, SLOT[i])
		write(visual_label(hero, DevMode.for_slot(dev_opts, i) if dev_mode else {}), 146, y + 13, PALE)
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
	elif page == "world" and id == "map":
		config.map = _cycle(ACTIVE_MAPS, config.map, direction)
		status = ""
	elif page == "compare":
		comparison.adjust(id, direction)
	elif page == "sfx_lab" and id == "sfx_kit":
		dev_opts = DevMode.cycle(dev_opts, "sfx_kit", direction)
		_test_sfx = dev_opts.get("sfx_kit", "atual")
		command.emit("dev_sfx")
	elif dev_mode and page == "world" and id == "dev_map":
		dev_opts = DevMode.cycle(dev_opts, "map_mode", direction)
	elif page == "tests":
		match id:
			"test_slot": _test_slot = posmod(_test_slot + direction, config.humans + config.bots)
			"test_pick": _test_picks[_test_slot] = _cycle(DevMode.DEV_ROSTER, _test_picks[_test_slot], direction)
			"test_map": _test_map = _cycle(DevMode.MAP_MODES, _test_map, direction)
			"test_sfx":
				_test_sfx = _cycle(DevMode.SFX_KITS, _test_sfx, direction)
				dev_opts = DevMode.select(dev_opts, "sfx_kit", _test_sfx)
				command.emit("dev_sfx")
			"test_banner": _test_banner = not _test_banner
			"test_impact": _test_impact = not _test_impact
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
			config.characters[slot] = _cycle(_active_roster(), config.characters[slot], direction)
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
		elif _can_advance_archers():
			_activate("go")
	else:
		config.characters[slot] = _cycle(_active_roster(), config.characters[slot], 1)
		command.emit("navigate")
		queue_redraw()


func _back() -> void:
	match page:
		"title": open("confirm")
		"pause": command.emit("continue")
		"compare":
			open("tests")
			focus = "compare"
		"sfx_lab":
			var target := sfx_lab.return_page
			open(target)
			focus = "sfx_lab"
		"tests":
			open(_test_return)
			focus = "tests"
		"guide", "settings": open(previous)
		"credits", "test_pad": open("settings")
		"waiting": command.emit("cancel_network")
		"archers": open("lan" if host_setup else "title")
		"rules":
			if not host_setup:
				_restore_archers()
			open("archers")
		"world": open("rules")
		"result": command.emit("home")
		_: open("title")


func _activate(id: String) -> void:
	if page == "sfx_lab" and id.begins_with("cue_"):
		var cue := sfx_lab.cue_for_id(id)
		if cue != "":
			sfx_lab.mark_played(cue)
			command.emit("sfx_preview:" + cue)
			queue_redraw()
		return
	command.emit("accept")
	match id:
		"versus", "play": _versus_setup()
		"coop", "campaign": _campaign_setup()
		"dev": _dev_setup()
		"tests":
			_test_return = page
			_test_slot = 0
			_test_picks = config.characters.duplicate()
			_test_map = dev_opts.map_mode
			_test_sfx = dev_opts.get("sfx_kit", "atual")
			_test_banner = dev_opts.show_banner
			_test_impact = bool(dev_opts.get("impact_proto", false))
			open("tests")
		"apply_test":
			var restart := _restart_test()
			config.characters = _test_picks.duplicate()
			dev_opts = DevMode.select(dev_opts, "map_mode", _test_map)
			dev_opts = DevMode.select(dev_opts, "sfx_kit", _test_sfx)
			dev_opts.show_banner = _test_banner
			dev_opts.impact_proto = _test_impact
			dev_opts.picks = config.characters.duplicate()
			command.emit("dev_sfx")
			_back()
			if _test_return == "pause":
				command.emit("start" if restart else "dev_visuals")
		"compare":
			var other := 1 if _test_slot == 0 else 0
			comparison.open(_test_picks[_test_slot], _test_picks[other])
			open("compare")
		"sfx_lab":
			sfx_lab.open(page)
			open("sfx_lab")
			command.emit("dev_sfx")
		"guide", "settings", "credits", "lan", "test_pad": open(id)
		"guide_table":
			_guide_table = not _guide_table
			items.clear()
			_refresh_pads()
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
				if not _can_advance_archers():
					var missing := _pending_slot()
					status = "Confirme pelo menos 1 arqueiro para avançar."
					if missing >= 0:
						_set_focus("p%d" % missing)
					queue_redraw()
				else:
					if not host_setup:
						_commit_archers()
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
	if page == "sfx_lab":
		if focus == "sfx_kit" and action in ["left", "right"]:
			_adjust("sfx_kit", -1 if action == "left" else 1)
			return
		if action in ["up", "down", "left", "right"]:
			_set_focus(sfx_lab.next_focus(focus, action))
			return
		if action in ["confirm", "quick"]:
			if focus == "sfx_kit":
				_adjust("sfx_kit", 1)
			else:
				_activate(focus)
			return
	if page in ["compare", "tests"] and action in ["up", "down"]:
		var order := ["cmp_a", "cmp_b", "clip", "speed", "step", "back"] if page == "compare" else ["test_slot", "test_pick", "test_map", "test_sfx", "test_banner", "test_impact", "compare", "sfx_lab", "apply_test", "back"]
		_set_focus(_cycle(order, focus, 1 if action == "down" else -1))
		return
	if page == "world" and dev_mode and action in ["left", "right"]:
		_adjust("dev_map", -1 if action == "left" else 1)
		return
	if page == "world" and config.mode == "campaign" and action in ["left", "right"]:
		_adjust("stage", -1 if action == "left" else 1)
		return
	if page == "world" and not dev_mode and config.mode != "campaign" and action in ["left", "right"]:
		_adjust("map", -1 if action == "left" else 1)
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
	if page in ["test_pad", "guide"] and (e is InputEventJoypadMotion or e is InputEventJoypadButton):
		if page == "guide" and not using_pad:
			if e.device not in devices():
				return
			if (e is InputEventJoypadButton and e.pressed) or (e is InputEventJoypadMotion and absf(e.axis_value) >= .65):
				use_pad(e.device)
		if not pad_check.probes.has(e.device):
			return
		if e is InputEventJoypadButton and e.pressed:
			use_pad(e.device)
			if e.button_index == JOY_BUTTON_START:
				_key("back")
				return
			if e.button_index == JOY_BUTTON_BACK and page == "test_pad":
				pad_check.pulse()
		elif e is InputEventJoypadMotion and absf(e.axis_value) >= .65:
			use_pad(e.device)
		pad_check.feed(e)
		return
	if page == "guide" and (e is InputEventKey or e is InputEventMouse):
		if not combo:
			_guide_event(e)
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
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and page == "world" and not dev_mode and config.mode != "campaign":
			var ui_pos: Vector2 = e.position / PX
			for map_id: String in ACTIVE_MAPS:
				var node: Vector2 = WORLD_NODES.get(map_id, ICE_NODE)
				var hit_tag := Rect2(clampf(node.x - 76.0, 10.0, 318.0), node.y + 12.0, 152.0, 26.0)
				if ui_pos.distance_to(node) <= 24.0 or hit_tag.has_point(ui_pos):
					if config.map != map_id:
						config.map = map_id
						status = ""
						command.emit("navigate")
						queue_redraw()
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
			KEY_Q:
				if page == "compare":
					_adjust("clip", -1)
			KEY_E:
				if page == "compare":
					_adjust("clip", 1)
			KEY_8:
				if page == "sfx_lab":
					_adjust("sfx_kit", 1)
			KEY_9:
				if page == "sfx_lab":
					_adjust("sfx_kit", -1)
	elif e is InputEventJoypadButton:
		_pad_button(e)
	elif e is InputEventJoypadMotion:
		_pad_motion(e)


func _guide_event(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode in [KEY_ESCAPE, KEY_BACKSPACE]:
			_key("back")
			return
	if using_pad:
		if (e is InputEventMouseMotion and e.relative.length_squared() < 16) or (not e is InputEventMouseMotion and not e.is_pressed()):
			return
		using_pad = false
		_stop_repeat()
		items.clear()
		_refresh_pads()
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_TAB:
		_activate("guide_table")
		return
	if e is InputEventMouse:
		for item in items:
			if item.rect.has_point(e.position):
				_set_focus(item.id)
				if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
					_activate(item.id)
					return
	if not _guide_table:
		pad_check.feed_keyboard(e)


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
			_activate("go")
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
				var slot := _pad_slot(e.device)
				if slot >= 0 and confirmed[slot]:
					_activate("guide")
				else:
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
				elif page == "compare":
					comparison.toggle_pause()
					command.emit("navigate")
					queue_redraw()
			JOY_BUTTON_Y:
				if page == "settings":
					_activate("test_pad")
				elif page == "compare":
					_adjust("speed", 1)
			JOY_BUTTON_LEFT_SHOULDER:
				if page == "sfx_lab":
					_adjust("sfx_kit", -1)
				elif page == "compare":
					_adjust("clip", -1)
			JOY_BUTTON_RIGHT_SHOULDER:
				if page == "sfx_lab":
					_adjust("sfx_kit", 1)
				elif page == "compare":
					_adjust("clip", 1)
			JOY_BUTTON_START: _key("quick")
