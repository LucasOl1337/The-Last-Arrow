extends "res://ui/palette.gd"

const Rules := preload("res://sim/rules.gd")
const Arsenal := preload("res://sim/arsenal.gd")
const Bosses := preload("res://sim/bosses.gd")
const Effects := preload("res://render/effects.gd")
const ArsenalArt := preload("res://render/arsenal_art.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
## Specials go first in the quiver, so the notice says what the next shot does.
const LOOT_NAMES := Arsenal.LOOT_NOTICES
const BROCA := [".#.", "###", ".##", "##.", ".#."]
const SHIELD := [".###.", "#####", "##.##", ".###.", "..#.."]
const WINGS_ICON := ["#...#", "##.##", ".###.", "..#.."]
const BOOTS_ICON := ["..#.", "..##", ".###", "####"]
const MIRROR_ICON := [".##.", "#..#", "#..#", ".##."]
const HEART := [".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."]
const MASK := ["#.....#", "#######", "#######", "#..#..#", ".#####.", "..#.#.."]
## The seals' wing motif is mirrored around the countdown medallion.
const WING := [
	"######...........", ".#######.........", "..#########......", "....##########...",
	".......#########.", "..#####...#######", "....######...####", "......#######..##",
	"...........####.#", ".......####..###.", "..........####...", ".............##..",
]
const STAGES := 5
const FINISH := Arsenal.CAUSE_NAMES_PT
const FINISH_EXTRA := {
	"ghost": "Fantasma", "chalice": "Espírito do Cálice", "lava": "Lava",
	"cursed_bow": "Arco Amaldiçoado", "cursed_dodge": "Esquiva Amaldiçoada", "corpse_bomb": "Corpo Explosivo",
}
const ARROW := [".#.", "###", ".#.", ".#.", "#.#"]
const BOMB := ["..#", ".#.", "###", "###"]
const SUPER_BOMB := ["#.#", "###", "###", ".#."]
const LASER_ICON := [".#.", ".#.", ".#.", ".#.", ".#."]
const BRAMBLE_ICON := ["#.#", ".#.", "###", "#.#"]
const BOLT_ICON := ["..#", ".##", "##.", "#.."]
const FEATHER_ICON := ["..#", ".##", ".#.", "#.."]
const TRIGGER_ICON := [".#.", "#.#", "###", ".#."]
const PRISM_ICON := [".#.", "###", "###", ".#."]
const TOY_ICON := ["###", ".#.", ".#.", ".#."]
const ARROW_ICONS := {
	"normal": ARROW, "bomb": BOMB, "super_bomb": SUPER_BOMB, "laser": LASER_ICON,
	"bramble": BRAMBLE_ICON, "drill": BROCA, "bolt": BOLT_ICON, "feather": FEATHER_ICON,
	"trigger": TRIGGER_ICON, "prism": PRISM_ICON, "toy": TOY_ICON,
}
const POINTER := ["###", ".#."]
## A lean top bar: four 17 px cards and the clock, clear of the upper platforms.
const CARD := Vector2(98, 17)
const CLOCK := Rect2(204, 1, 72, 19)
const SEATS := {2: [102, 280], 3: [2, 102, 280], 4: [2, 102, 280, 380]}
const SHADE := Color("061316e0")
var state: Dictionary = {}
var view := Transform2D.IDENTITY
var names := true
var muted := false
var local_id := -1
var replay := -1.0
var paused_replay := false
var message := ""
var _last := {}
var _notices := {}
var _time := 0.0
var _message_until := 0.0
var _taken: Array[Rect2] = []
var pad_family := ""
var families := []
var triggers := false


func _ready() -> void:
	size = VIEW.size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func reset() -> void:
	state = {}
	view = Transform2D.IDENTITY
	_last = {}
	_notices = {}
	message = ""
	replay = -1.0
	paused_replay = false
	queue_redraw()


func notify_player(text: String) -> void:
	message = text
	_message_until = _time + 1.5
	queue_redraw()


func record(events: Array) -> void:
	for e in events:
		match e.type:
			"catch", "chest_open", "pickup", "boost", "orb":
				var desc := "CAPTUROU"
				if e.type == "chest_open" or e.type == "pickup" or e.type == "orb":
					if e.get("physical", false) or (e.type == "pickup" and not e.get("chest", false)):
						continue
					desc = LOOT_NAMES.get(e.get("kind"), "")
					if desc.is_empty():
						continue
				elif e.type == "boost":
					desc = "IMPULSO"
				var hold := 1.6 if e.type in ["chest_open", "pickup", "orb"] and e.get("kind") not in ["normal", "shield"] else .60
				if e.actor >= 0:
					_notices[e.actor] = {"text":desc, "until":_time + hold}
			"kill":
				var kind_name: String = FINISH.get(e.cause, FINISH_EXTRA.get(e.cause, "Abate"))
				_last = {"kind": kind_name, "target": e.target, "actor": e.actor, "until": _time + 1.6}


func present(s: Dictionary, dt: float) -> void:
	if state.get("round", s.round) != s.round or s.phase == "countdown":
		_notices.clear()
		_last.clear()
	state = s
	_time += dt
	if _time > _message_until:
		message = ""
	queue_redraw()


## Arena point in interface pixels.
func _screen(p: Vector2) -> Vector2:
	return view * p / PX


func _is_coop() -> bool:
	return state.get("mode", "") in ["campaign", "dark_world"]


func _draw() -> void:
	if state.is_empty():
		return
	px_space()
	_taken.clear()
	var coop := _is_coop()
	if replay >= 0:
		_replay_strip()
	else:
		if coop:
			_campaign_clock()
		elif state.mode == "trials":
			_trials_clock()
		else:
			_clock_strip()
		if state.mode != "trials":
			var seats: Array = SEATS[clampi(state.fighters.size(), 2, 4)]
			for f: Dictionary in state.fighters:
				_score(f, Rect2(Vector2(seats[f.id], 1), CARD))
		else:
			_score(state.fighters[0], Rect2(Vector2(102, 1), CARD))
	# Reserve silhouettes before laying out labels, even when two players cross.
	var zoom := view.x.x
	for f: Dictionary in state.fighters:
		if f.alive:
			var h := (15.0 if f.action == "crouch" else 23.0) * zoom
			var feet := _screen(f.pos + Vector2.DOWN * f.half.y)
			_taken.append(Rect2(feet - Vector2(8 * zoom, h), Vector2(16 * zoom, h)))
			if f.get("charging", false) or f.action == "aim":
				# Keep the marker and its black outline visible under every tag.
				var ratio := PixelScreen.UNIT / PX
				for cell in Effects.aim_cells(f, Effects.aim_step(f)):
					var origin := Vector2(cell - Vector2i.ONE * Effects.AIM_RADIUS) * ratio
					_taken.append(Rect2(origin, Vector2.ONE * Effects.AIM_TILE * ratio).grow(1))
	for c: Dictionary in state.chests:
		if c.get("open", false):
			_taken.append(Rect2(_screen(c.pos) - Vector2(5, 5), Vector2(11, 11)))
	if coop:
		for mob: Dictionary in state.monsters:
			var radius := ceilf(mob.get("radius", 20.0) / PX) + 2.0
			_taken.append(Rect2(_screen(mob.pos), Vector2.ZERO).grow(radius))
	for f: Dictionary in state.fighters:
		if f.alive:
			_tag(f)
	if replay >= 0:
		return
	if coop:
		_campaign()
	elif state.mode == "trials":
		_trials_overlay()
	elif state.phase == "countdown":
		var value := ceili(state.remaining * 3.0 / (Rules.COUNTDOWN * Rules.DT))
		var chapter := "CAÇADA" if state.mode == "headhunter" else ("EQUIPES · R%d" % state.round if state.mode == "team_deathmatch" else ("CÁLICE · R%d" % state.round if state.mode == "warlord" else "RODADA %d" % state.round))
		write(chapter, 240, 104, GOLD, 2, CENTER, INK)
		_big(str(value), 240, 146, PALE, 4)
		if state.round == 1 and pad_family and not families.is_empty():
			_countdown_controls()
	elif state.phase == "roundover":
		_round()
	elif state.phase == "playing":
		var caption: String = map_title(state.map)
		if LEVEL_NAMES.has(state.get("level", "")):
			caption += "   ·   " + LEVEL_NAMES[state.level]
		var no_limit: bool = "NoTimeLimit" in state.get("variants_active", [])
		if Rules.curtain(state.mode, state.phase, state.remaining, no_limit) > 0:
			caption = "A cortina está fechando"
		var orbs: Dictionary = state.get("orbs", {})
		if orbs.get("chaos", false):
			caption = "ORBE DO CAOS ATIVO"
		elif orbs.get("lava_phase", "idle") != "idle":
			caption = "Maré de Magma subindo"
		elif orbs.get("dark", 0.0) > 0.0:
			caption = "Orbe das Trevas"
		elif orbs.get("time", 0.0) > 0.0:
			caption = "Orbe do Tempo · 0,5×"
		elif orbs.get("space", 0.0) > 0.0:
			caption = "Orbe do Vazio"
		elif state.mode == "warlord" and state.has("chalice") and float(state.chalice.progress) > 0.05:
			var pct := roundi(float(state.chalice.progress) * 100.0)
			caption = "Cálice em captura   ·   %d%%" % pct
		if not _last.is_empty() and _last.until > _time:
			var target: String = HERO[state.fighters[_last.target].hero][0]
			caption = "%s   /   %s" % [_last.kind, target + " caiu"]
		if local_id >= 0:
			caption = "Rede local   ·   P%d     /     " % (local_id + 1) + caption
		if int(state.get("variants_count", 0)) > 0:
			caption += "   ·   %d mod%s" % [int(state.variants_count), "s" if int(state.variants_count) > 1 else ""]
		if muted:
			caption += "   ·   Som desligado"
		var w := measure_tiny(caption) + 10
		box(Rect2(240 - ceili(w * .5), 260, w, 9), SHADE, Color(GOLD, .4))
		tiny(caption, 240, 267, PALE, CENTER)
	if message:
		write(message, 240, 247, PALE, 1, CENTER, INK)


## Large numerals with a solid outline that scales with the glyph.
func _big(value: String, x: float, baseline: float, color: Color, scale: int) -> void:
	var left := roundf(x - measure(value, scale) * .5)
	for offset: Vector2 in AROUND:
		write(value, left + offset.x * 2, baseline + offset.y * 2, INK, scale)
	write(value, left, baseline + 2, Color(INK, .9), scale)
	write(value, left, baseline, color, scale)


func _countdown_controls() -> void:
	var rows := {}
	for seat in families.size():
		var family: String = families[seat]
		if family:
			if not rows.has(family):
				rows[family] = []
			rows[family].append("P%d" % (seat + 1 if local_id < 0 else local_id + 1))
	var y := 190 - (rows.size() - 1) * 10
	for family: String in rows:
		var mixed := rows.size() > 1
		var pairs := [["lt" if triggers else "a", "Pulo"], ["rt" if triggers else "x", "Tiro"],
				["lb", "Esquiva"], ["b", "Golpe"], ["rb" if triggers else "y", "Poder"], ["menu", "Pausa"]]
		var who := " / ".join(rows[family])
		var lead := measure(who) + 8 if mixed else 0
		var width := hints_width(pairs) + lead + 16
		var left := 240 - ceili(width * .5)
		box(Rect2(left, y - 12, width, 17), Color("061a20ed"), EDGE)
		if mixed:
			write(who, left + 8, y, GOLD)
		hints(pairs, left + 8 + lead, y, family, LEFT)
		y += 19


## Campaign has no individual score. Keep the team reserve and enemy count
## on the two sides of the timer, in the same space as the competitive clock.
func _coop_accent() -> Color:
	var tier := int(state.get("difficulty_tier", 1 if state.get("hardcore", false) else 0))
	return MEDAL_COLORS.master if tier >= 2 else (RED if tier == 1 else GOLD)


func _campaign_clock() -> void:
	_taken.append(CLOCK)
	var alpha := .32 if _busy(CLOCK) else 1.0
	var tier := int(state.get("difficulty_tier", 1 if state.get("hardcore", false) else 0))
	var accent := _coop_accent()
	var seconds := maxi(0, ceili(state.remaining))
	var clock := "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	if state.phase != "playing":
		clock = "LEND" if tier >= 2 else ("HC" if tier == 1 else "--")
	box(CLOCK, Color(DARK, .95 * alpha), Color(accent, .75 * alpha))
	var kind: String = str(state.get("campaign_kind", "classic"))
	var top_txt := "FASE %d   ONDA %d/%d" % [state.round, state.wave, state.waves]
	if kind == "dark_world":
		top_txt = "SALA %d/%d" % [state.round, maxi(1, int(state.get("stage_count", 4)))]
	elif kind == "gauntlet":
		top_txt = "ONDA %d/%d" % [state.wave, state.waves]
	tiny(top_txt, 240, 8, Color(accent, alpha), CENTER)
	bitmap(HEART, Vector2(207, 11), Color(RED if state.lives > 0 else EDGE, alpha))
	tiny(str(state.lives), 216, 17, Color(TEXT, alpha))
	bitmap(MASK, Vector2(257, 11), Color(HINT, alpha))
	tiny(str(state.monsters.size()), 273, 17, Color(TEXT, alpha), RIGHT)
	var urgent: bool = state.phase == "playing" and seconds <= 10
	write(clock, 240, 18, Color(RED if urgent else TEXT, alpha), 1, CENTER)


const TACTICS := [
	["Mira contínua? Saia da linha de tiro", "Use a broca para abrir a ponte", "Atraia a investida contra a parede"],
	["Ataque os carneiros atordoados", "O raio atravessa paredes", "Uma esquiva desfaz os disparos"],
	["Ataque o vidente após o disparo", "Abra o tronco com uma bomba", "Quebre a cobertura com a broca"],
	["Pegue o escudo antes da travessia", "Golpes de perto desfazem disparos", "Alinhe os alvos e dispare o raio"],
	["No gelo, freie antes da borda", "Desvie da carga e contra-ataque", "Ataque a rainha após o mergulho"],
]
const EXTENDED_TACTICS := [
	"Cuidado com limos que dividem e morcegos bomba",
	"Sentinelas miram em linha reta: capture as flechas",
	"Quebre cristais antes que lancem feixes cruzados",
	"Esquive das escavações e use bombas contra crânios",
	"Harpias atacam do alto: contra-ataque no mergulho",
	"Elimine artífices e fantasmas antes que cerquem a arena",
	"Leia o feixe do Rei Ceifador e ataque ao reaparecer",
]


func _tactic() -> String:
	var kind: String = str(state.get("campaign_kind", "classic"))
	if kind == "dark_world":
		return "Fique sobre o aliado caído para revivê-lo" if state.fighters.size() > 1 else "Leia o padrão do chefe e ataque na abertura"
	if kind == "gauntlet":
		return "Sobreviva às 6 ondas e reviva aliados caídos" if state.fighters.size() > 1 else "Sobreviva às 6 ondas controlando o centro"
	if state.wave == 1 and state.round == 1 and state.fighters.size() > 1:
		return "Vença a onda para reviver os aliados"
	var r_idx: int = state.round - 1
	var w_idx: int = state.wave - 1
	if r_idx >= 0 and r_idx < TACTICS.size() and w_idx >= 0 and w_idx < TACTICS[r_idx].size():
		return TACTICS[r_idx][w_idx]
	if r_idx >= 5 and r_idx - 5 < EXTENDED_TACTICS.size():
		return EXTENDED_TACTICS[r_idx - 5]
	return "Recupere flechas e esquive dos projéteis hostis"


# The whole dive lane can fit under a melee scrum. Keep the heading
# above weapon effects and wrap each pixel, not the two ends of a line.
func _dive_marker(boss: Dictionary) -> void:
	var heading: Vector2 = boss.aim
	var origin := _screen(boss.pos)
	for distance in [32, 39]:
		if not boss.locked and distance == 39:
			continue
		var tip: Vector2 = origin + heading * distance
		for outline in [true, false]:
			var ink := DARK if outline else (PALE if boss.locked else GOLD)
			var size := 3 if outline else 1
			for side in [-1, 1]:
				for step in 8:
					var point: Vector2 = tip + (heading.orthogonal() * side - heading) * (step * .72)
					var pixel := point.round().posmodv(VIEW.size) - (Vector2.ONE if outline else Vector2.ZERO)
					draw_rect(Rect2(pixel, Vector2.ONE * size), ink)


func _campaign() -> void:
	var tier := int(state.get("difficulty_tier", 1 if state.get("hardcore", false) else 0))
	var accent := _coop_accent()
	if state.phase == "playing":
		var active_boss: Dictionary = {}
		for mob in state.monsters:
			if mob.kind == "queen" and mob.warn > 0 and mob.pattern_name == "dive":
				_dive_marker(mob)
			if active_boss.is_empty() and Bosses.is_boss(str(mob.kind)):
				active_boss = mob
		var caption: String = state.stage_name
		if tier >= 2:
			caption += "   ·   LENDÁRIO"
		elif state.hardcore:
			caption += "   ·   HARDCORE"
		var waiting: bool = state.fighters.any(func(f): return not f.alive and f.respawn <= 0)
		var reviver_mode: bool = str(state.get("campaign_kind", "classic")) in ["dark_world", "gauntlet"]
		if waiting:
			caption += "   ·   " + ("Aproxime-se do aliado para reviver" if reviver_mode else "Vença a onda para reviver os aliados")
		elif not active_boss.is_empty():
			var btitle: String = Bosses.TITLES.get(active_boss.kind, "Chefe")
			caption = "%s   ·   %d / 3   ·   %d/%d HP" % [btitle, int(active_boss.get("phase", 1)), int(active_boss.hp), int(active_boss.get("max_hp", active_boss.hp))]
			if active_boss.get("state", "") == "windup":
				var pname: String = String(active_boss.get("pattern_name", ""))
				var pmap := {"fan":"Leque", "ring":"Anel", "brood":"Enxame",
						"dive":"Mergulho", "spiral":"Espiral", "beam":"Feixe Astral",
						"bombs":"Bombas", "slam":"Esmagamento", "tentacles":"Tentáculos"}
				if pmap.has(pname):
					caption += "   ·   " + pmap[pname]
			elif active_boss.get("state", "") == "stun":
				caption += "   ·   Atordoado"
		elif not state.hardcore and state.remaining > 76.0 and state.remaining <= 80.0:
			caption = _tactic()
		if muted:
			caption += "   ·   Som desligado"
		var width := measure_tiny(caption) + 14
		var r := Rect2(240 - ceili(width * .5), 260, width, 9)
		var alpha := .32 if _busy(r) else 1.0
		box(r, Color(DARK, .88 * alpha), Color(accent, .45 * alpha))
		tiny(caption, 240, 267, Color(PALE, alpha), CENTER)
		return
	_campaign_panel(accent)


func _campaign_panel(accent: Color) -> void:
	var intro: bool = state.phase == "countdown"
	if intro and state.wave > 1:
		# Keep the centre clear: the last impact and the next portals share
		# the same arena. Move the strip away from a crowded lower edge.
		var count := clampi(ceili(state.remaining * 3.0 / (Rules.COUNTDOWN * Rules.DT)), 1, 3)
		var title := "ONDA %d   ·   %s" % [state.wave, _tactic()]
		var width := measure(title) + 44
		var strip := Rect2(240 - ceili(width * .5), 244, width, 21)
		if _busy(strip):
			var upper := Rect2(strip.position.x, 23, width, 21)
			if not _busy(upper):
				strip = upper
		box(strip, Color(DARK, .93), accent)
		write(title, strip.position.x + 8, strip.position.y + 14, PALE)
		write(str(count), strip.end.x - 15, strip.position.y + 17, accent, 2, CENTER)
		return
	var final: bool = state.phase == "matchover"
	var lost: bool = final and not state.cleared
	var kind: String = str(state.get("campaign_kind", "classic"))
	var total_stages := maxi(1, int(state.get("stage_count", STAGES)))
	var tier := int(state.get("difficulty_tier", 1 if state.get("hardcore", false) else 0))
	var title: String = state.stage_name if intro else ("Sala concluída" if kind == "dark_world" else "Fase concluída")
	var subtitle := "FASE %d / %d    ·    ONDA %d / %d" % [state.round, total_stages, state.wave, state.waves]
	if kind == "dark_world":
		subtitle = "MUNDO DAS FENDAS    ·    SALA %d / %d" % [state.round, total_stages]
	elif kind == "gauntlet":
		subtitle = "GAUNTLET    ·    ONDA %d / %d" % [state.wave, state.waves]
	if final:
		title = "Derrota" if lost else "Vitória"
		accent = RED if lost else GOLD
	if tier >= 2:
		subtitle = "LENDÁRIO    ·    " + subtitle
	elif state.hardcore:
		subtitle = "HARDCORE    ·    " + subtitle
	var scale := 2 if measure(title, 2) < 428 else 1
	var half := maxi(105, ceili(maxi(measure(title, scale), measure(subtitle)) * .5) + 16)
	var y := 72 if intro else 99
	var panel := Rect2(240 - half, y, 2 * half, 51 if intro else 72)
	box(panel, Color("061b20f5"), accent, 2, Color(accent, .19))
	write(subtitle, 240, y + 13, accent, 1, CENTER)
	write(title, 240, y + 33, PALE, scale, CENTER, CLEAR, INK)
	# Dynamic travel line scaled cleanly for 1, 4, 5 or 12 stages.
	var line := y + 42
	var gap := 12 if total_stages > 6 else 21
	var span := (total_stages - 1) * gap
	var start_x := 240.0 - span * 0.5
	if span > 0:
		fill(start_x, line, span, 1, EDGE)
	for i in total_stages:
		var at := Vector2(start_x + i * gap, line)
		var here: bool = i + 1 == state.round
		var stone := accent if here else HINT if i < state.round else EDGE
		gem(at, 4 if total_stages > 6 else 5, DARK)
		gem(at, (3 if here else 2) if total_stages > 6 else (4 if here else 3), stone, here or i >= state.round)
		if here:
			gem(at, 1, PALE)
	if intro:
		var count := clampi(ceili(state.remaining * 3.0 / (Rules.COUNTDOWN * Rules.DT)), 1, 3)
		var center := Vector2(240, 147)
		for right: bool in [false, true]:
			var origin := center + Vector2(20 if right else -36, -6)
			bitmap(rim(WING), origin - Vector2.ONE, INK, right)
			bitmap(WING, origin, accent, right)
		disc(center, 21, INK)
		ring(center, 20, accent)
		disc(center, 18, DARK)
		_big(str(count), 240, 161, PALE, 4)
		write(_tactic(), 240, 183, TEXT, 1, CENTER, INK)
	else:
		var footer := ("Próxima sala: %d" if kind == "dark_world" else "Próxima fase: %d") % (state.round + 1)
		if final:
			footer = state.stage_name if lost else ("Mundo das Fendas vencido" if kind == "dark_world" else ("Gauntlet superado" if kind == "gauntlet" else "Campanha concluída"))
		write(footer, 240, y + 62, accent, 1, CENTER)


func _trials_clock() -> void:
	_taken.append(CLOCK)
	var tr: Dictionary = state.get("trial", {})
	var ms: int = int(tr.get("elapsed_ms", 0))
	var shown := "%.3f s" % (float(ms) / 1000.0)
	var alpha := .32 if _busy(CLOCK) else 1.0
	box(CLOCK, Color(DARK, .95 * alpha), Color(GOLD, .75 * alpha))
	tiny("ALVOS %d/%d" % [int(tr.get("targets_left", 0)), int(tr.get("targets_total", 0))], 240, 8, Color(GOLD, alpha), CENTER)
	write(shown, 240, 18, Color(PALE, alpha), 1, CENTER)


func _trials_overlay() -> void:
	var tr: Dictionary = state.get("trial", {})
	if state.phase == "countdown":
		write(str(tr.get("name", "PROVA")), 240, 108, GOLD, 2, CENTER, INK)
		write("Alvos: %d   ·   Flechas: %d" % [int(tr.get("targets_total", 0)), int(tr.get("arrows", 0))],
				240, 128, PALE, 1, CENTER, INK)
	elif state.phase == "playing":
		var caption := "%s   ·   Mestre %.2fs   ·   Diam %.2fs   ·   Ouro %.2fs   ·   R Reiniciar" % [
			str(tr.get("name", "")), float(tr.get("dev_sec", 0.0)),
			float(tr.get("diamond_sec", 0.0)), float(tr.get("gold_sec", 0.0)),
		]
		var w := measure_tiny(caption) + 10
		box(Rect2(240 - ceili(w * .5), 260, w, 9), SHADE, Color(GOLD, .4))
		tiny(caption, 240, 267, PALE, CENTER)


func _clock_strip() -> void:
	_taken.append(CLOCK)
	var no_limit: bool = "NoTimeLimit" in state.get("variants_active", [])
	var remaining := ceili(state.remaining) if state.phase == "playing" else (120 if state.mode == "headhunter" else 90)
	var clock := "∞" if no_limit else ("%d:%02d" % [floori(remaining / 60.0), remaining % 60])
	var title: String = MODES.get(state.mode, state.mode).to_upper()
	if state.mode == "team_deathmatch" and state.has("team_scores"):
		title = "AZ %d · %d RB" % [int(state.team_scores[0]), int(state.team_scores[1])]
	elif state.mode != "headhunter" or state.get("goal_mode", "timed") == "points":
		title += " / %d" % state.target
	var alpha := .32 if _busy(CLOCK) else 1.0
	box(CLOCK, Color(DARK, .9 * alpha), Color(GOLD, .7 * alpha))
	tiny(title, 240, 8, Color(GOLD, alpha), CENTER)
	var shown := clock if state.phase in ["countdown", "playing"] else "FIM"
	write(shown, 240, 18, Color(RED if not no_limit and remaining <= 10 else TEXT, alpha), 1, CENTER)


func _busy(r: Rect2) -> bool:
	for f in state.fighters:
		if f.alive and r.grow(10.0 * view.x.x).has_point(_screen(f.pos)):
			return true
	if _is_coop():
		for mob in state.monsters:
			var clearance := 32 if Bosses.is_boss(str(mob.kind)) else 17
			if r.grow(clearance).has_point(_screen(mob.pos)):
				return true
		for shot in state.get("hazards", []):
			if r.grow(5).has_point(_screen(shot.pos)):
				return true
	for a in state.arrows:
		if not a.stuck and r.grow(5).has_point(_screen(a.pos)):
			return true
	return false


func _score(f: Dictionary, r: Rect2) -> void:
	_taken.append(r)
	var team_id: int = int(f.get("team", -1))
	var c: Color = TEAMS[team_id] if team_id >= 0 and team_id < 2 else SLOT[f.id]
	var alpha := .24 if _busy(r) else 1.0 if f.alive else .62
	var x := r.position.x
	var y := r.position.y
	box(r, Color(DARK, .88 * alpha), Color(c, .45 * alpha))
	var tag := ("P" if f.human else "B") + str(f.id + 1)
	tiny(tag, x + 3, y + 7, Color(c, alpha))
	tiny(HERO[f.hero][0], x + 5 + measure_tiny(tag), y + 7, Color(PALE, alpha))
	if state.mode not in ["campaign", "dark_world", "trials"]:
		tiny(str(f.score), x + 95, y + 7, Color(TEXT, alpha), RIGHT)
	if not f.alive:
		var coop := _is_coop()
		var reviver_mode: bool = coop and str(state.get("campaign_kind", "classic")) in ["dark_world", "gauntlet"] and state.fighters.size() > 1
		var note := ("Aproxime p/ reviver" if reviver_mode else "Volta após a onda") if coop else "Eliminado"
		if coop and state.phase == "matchover":
			note = "Fim da expedição"
		elif f.respawn > 0:
			note = "Volta em %.1f s" % maxf(.1, f.respawn)
		tiny(note, x + 3, y + 14, Color(TEXT, alpha))
		return
	var gear_x := x + 57
	if f.get("shield", false):
		inked(SHIELD, Vector2(gear_x, y + 9), Color(Effects.WARD, alpha), Color(INK, alpha))
		gear_x += 7
	if f.get("wings", false):
		inked(WINGS_ICON, Vector2(gear_x, y + 10), Color(ArsenalArt.ITEM_COLORS.wings, alpha), Color(INK, alpha))
		gear_x += 7
	if f.get("speed_boots", false):
		inked(BOOTS_ICON, Vector2(gear_x, y + 10), Color(ArsenalArt.ITEM_COLORS.speed_boots, alpha), Color(INK, alpha))
		gear_x += 6
	if f.get("mirror", false):
		inked(MIRROR_ICON, Vector2(gear_x, y + 10), Color(ArsenalArt.ITEM_COLORS.mirror, alpha), Color(INK, alpha))
	var secret_arrows: bool = "SecretArrows" in state.get("variants_active", [])
	if secret_arrows:
		tiny("ALJAVA OCULTA", x + 3, y + 14, Color(MUTED, alpha))
	elif f.ammo.is_empty():
		tiny("SEM FLECHAS", x + 3, y + 14, Color(RED, alpha))
	else:
		# Same reading as the arrows in the arena: owner colour with a dark rim.
		var at := x + 4
		var own: Color = c.lerp(PALE, .24)
		for kind: String in f.ammo:
			var color := Color(own if kind == "normal" else Effects.ARROW.get(kind, own), alpha)
			var icon: Array = ARROW_ICONS.get(kind, ARROW)
			inked(icon, Vector2(at, y + 14 - icon.size()), color, Color(INK, alpha))
			at += 4
	# Dash recharge runs along the bottom edge.
	var dash := clampf(1 - f.dash_cd / Rules.DASH_CD, 0, 1)
	fill(x + 1, y + 16, roundf((CARD.x - 2) * dash), 1, Color(c, .95 * alpha))
	_power(f, Vector2(x + 92, y + 11), alpha, not f.ammo.is_empty())


func power_family(id: int) -> String:
	var seat := id if local_id < 0 else 0 if local_id == id else -1
	return families[seat] if seat >= 0 and seat < families.size() else ""


## Power gem: fills from the bottom while charging and glows when ready.
func _power(f: Dictionary, p: Vector2, alpha: float, room: bool) -> void:
	if f.ult_cd <= 0.0:
		var family := power_family(f.id)
		if family:
			pad_glyph("rb" if triggers else "y", p - Vector2(18, 3), family, alpha)
		gem(p, 3, Color(GOLD, alpha))
		gem(p, 1, Color(PALE, alpha))
		return
	var charge: float = 1.0 - f.ult_cd / Rules.ULT_CD
	gem(p, 3, Color(EDGE, alpha))
	for dy in floori(charge * 7):
		var row := 3 - dy
		var half := 3 - absi(row)
		fill(p.x - half, p.y + row, 2 * half + 1, 1, Color(GOLD, alpha))
	gem(p, 3, Color(GOLD, .8 * alpha), true)
	if room:
		tiny(str(ceili(f.ult_cd)), p.x - 5, p.y + 3, Color(PALE, alpha), RIGHT)


func _offscreen(f: Dictionary, pos: Vector2) -> void:
	var at := pos.clamp(Vector2(6, 26), Vector2(474, 254)).round()
	var dir := at.direction_to(pos)
	var c: Color = SLOT[f.id]
	disc(at, 4, Color("041419ee"))
	ring(at, 4, c)
	fill(at.x + roundf(dir.x * 6), at.y + roundf(dir.y * 6), 1, 1, c)
	tiny(str(f.id + 1), at.x + 1, at.y + 3, c, CENTER)


## Small tag over an archer: "B1" or "P1" with a pointer, 8 px tall.
func _tag(f: Dictionary) -> void:
	var pos := _screen(f.pos)
	if view != Transform2D.IDENTITY and not Rect2(Vector2.ZERO, Vector2(GRID)).has_point(pos):
		_offscreen(f, pos)
		return
	var notice: Dictionary = _notices.get(f.id, {})
	var event: bool = not notice.is_empty() and notice.until > _time
	var empty: bool = state.phase == "playing" and f.ammo.is_empty()
	# Repeated picks need an identifier even when optional labels are off.
	var identify: bool = names or state.fighters.any(func(other): return other.id != f.id and other.hero == f.hero)
	if not identify and not event and not empty:
		return
	var text: String = notice.text if event else (("P%d" if f.human else "B%d") % (f.id + 1) if identify else "")
	if not event and empty:
		text = (text + " · 0") if text else "0"
	var c: Color = GOLD if event else (RED if empty and not identify else SLOT[f.id])
	var w := measure_tiny(text) + 1
	var x := clampf(roundf(pos.x - w * .5), 2, 478 - w)
	var zoom := view.x.x
	var feet := roundf(pos.y + f.half.y * zoom / PX)
	var head := feet - roundf((15.0 if f.action == "crouch" else 23.0) * zoom)
	var rect := Rect2(x - 1, head - 9, w + 2, 8)
	var found := false
	for y in [head - 9, head - 18, head - 25, feet + 2]:
		rect.position.y = y
		if y > 0 and y < 258 and not _taken.any(func(other): return other.intersects(rect)):
			found = true
			break
	if not found:
		return
	_taken.append(rect)
	var baseline := rect.position.y + 6
	if not event and empty and identify:
		var lead := ("P%d" if f.human else "B%d") % (f.id + 1)
		tiny(lead, x, baseline, SLOT[f.id], LEFT, INK)
		tiny(" · 0", x + measure_tiny(lead), baseline, RED, LEFT, INK)
	else:
		tiny(text, x, baseline, c, LEFT, INK)
	if rect.position.y < head:
		inked(POINTER, Vector2(roundf(pos.x) - 1, baseline + 1), c)


func _round() -> void:
	var winner: int = state.winner
	var tint: Color = SLOT[winner] if winner >= 0 else GOLD
	var title: String = "Empate" if winner < 0 else HERO[state.fighters[winner].hero][0] + " vence"
	if state.mode == "team_deathmatch":
		var wt: int = int(state.get("winner_team", -1))
		if wt >= 0 and wt < 2:
			tint = TEAMS[wt]
			title = "Equipe " + TEAM_NAMES[wt] + " vence"
		else:
			title = "Empate"
			tint = GOLD
	var count: int = state.fighters.size()
	var w := maxi(maxi(180, measure(title, 2) + 24), 90 + 11 * state.target)
	var h := 44 + count * 12
	var r := Rect2(240 - ceili(w * .5), 135 - ceili(h * .5), w, h)
	box(r, Color("071a1df5"), tint, 2)
	var y := r.position.y
	write(title, 240, y + 21, tint, 2, CENTER, CLEAR, INK)
	if _last and winner >= 0 and _last.actor == winner:
		write(_last.kind.to_upper(), 240, y + 33, PALE, 1, CENTER)
	var left := r.position.x + 12
	for f in state.fighters:
		var baseline: float = y + 47 + 12 * f.id
		write(HERO[f.hero][0], left, baseline, SLOT[f.id])
		for i in state.target:
			var p := Vector2(left + 76 + 11 * i, baseline - 4)
			gem(p, 4, SLOT[f.id] if f.score > i else EDGE, f.score <= i)
			if f.id == winner and i + 1 == f.score:
				gem(p, 1, PALE)


func _replay_strip() -> void:
	var title := "REPRISE PAUSADA" if paused_replay else "ÚLTIMO LANCE    /    0,6×"
	var w := measure_tiny(title) + 12
	var r := Rect2(240 - ceili(w * .5), 2, w, 11)
	_taken.append(r)
	box(r, Color("061c20ed"), Color(GOLD, .7))
	tiny(title, 240, 10, PALE, CENTER)
	fill(150, 263, 180, 3, INK)
	fill(151, 264, roundf(178 * replay), 1, GOLD)
	var action := "Continuar" if paused_replay else "Pausar"
	if pad_family:
		hints([["a", action], ["b", "Voltar"]], 240, 257, pad_family, CENTER, TEXT, INK)
	else:
		var x := 240 - roundf((keycap_width("Espaço", action) + 9 + keycap_width("Esc", "Voltar")) * .5)
		x = keycap(x, 257, "Espaço", action, true, INK)
		keycap(x, 257, "Esc", "Voltar", false, INK)
