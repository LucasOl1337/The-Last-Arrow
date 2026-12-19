extends "res://ui/palette.gd"

const Rules := preload("res://sim/rules.gd")
const Effects := preload("res://render/effects.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
## Specials go first in the quiver, so the notice says what the next shot does.
const LOOT_NAMES := {"normal":"+2 FLECHAS", "bolt":"PRÓXIMO TIRO: RAIO", "bomb":"PRÓXIMO TIRO: BOMBA",
		"drill":"PRÓXIMO TIRO: BROCA", "shield":"ESCUDO"}
const BROCA := [".#.", "###", ".##", "##.", ".#."]
const SHIELD := [".###.", "#####", "##.##", ".###.", "..#.."]
const HEART := [".##.##.", "#######", "#######", ".#####.", "..###..", "...#..."]
const MASK := ["#.....#", "#######", "#######", "#..#..#", ".#####.", "..#.#.."]
## The seals' wing motif is mirrored around the countdown medallion.
const WING := [
	"######...........", ".#######.........", "..#########......", "....##########...",
	".......#########.", "..#####...#######", "....######...####", "......#######..##",
	"...........####.#", ".......####..###.", "..........####...", ".............##..",
]
const STAGES := 5
const FINISH := {
	"arrow":"Flecha", "bolt":"Raio", "bomb":"Explosão", "drill":"Broca", "stomp":"Pisada", "melee":"Corpo a corpo",
	"echo":"Sombra de Mizu", "mizu":"Corte do Eco", "storm":"Descarga",
	"curtain":"Cortina", "itachi_opus":"Tsukuyomi Carmesim",
}
const ARROW := [".#.", "###", ".#.", ".#.", "#.#"]
const BOMB := ["..#", ".#.", "###", "###"]
const LIGHTNING := ["..##", ".##.", "###.", ".###", ".##.", ".#.."]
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
var dev_banner := ""
var dev_hints := ""
var dev_opts := {}
var impact_unarmed_win := false
var impact_unarmed_cause := ""


func _hero_label(f: Dictionary) -> String:
	return visual_label(f.hero, DevMode.for_slot(dev_opts, f.id))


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
	impact_unarmed_win = false
	impact_unarmed_cause = ""
	queue_redraw()


func notify_player(text: String) -> void:
	message = text
	_message_until = _time + 1.5
	queue_redraw()


func set_perfect_catch(actor: int) -> void:
	_notices[actor] = {"text": "CAPTURA PERFEITA", "until": _time + 0.85}
	queue_redraw()


func record(events: Array) -> void:
	for e in events:
		match e.type:
			"catch", "chest_open", "pickup", "boost":
				var desc := "CAPTUROU"
				if e.type == "chest_open" or e.type == "pickup":
					if e.get("physical", false) or (e.type == "pickup" and not e.get("chest", false)):
						continue
					desc = LOOT_NAMES.get(e.get("kind"), "")
					if desc.is_empty():
						continue
				elif e.type == "boost":
					desc = "IMPULSO"
				var hold := 1.6 if e.type in ["chest_open", "pickup"] and e.get("kind") not in ["normal", "shield"] else .60
				_notices[e.actor] = {"text":desc, "until":_time + hold}
			"kill":
				_last = {"kind": FINISH.get(e.cause, "Abate"), "target": e.target, "actor": e.actor, "until": _time + 1.6}


func present(s: Dictionary, dt: float) -> void:
	if state.get("round", s.round) != s.round or s.phase == "countdown":
		_notices.clear()
		_last.clear()
		impact_unarmed_win = false
		impact_unarmed_cause = ""
	state = s
	_time += dt
	if _time > _message_until:
		message = ""
	queue_redraw()


## Arena point in interface pixels.
func _screen(p: Vector2) -> Vector2:
	return view * p / PX


func _draw() -> void:
	if state.is_empty():
		return
	px_space()
	_taken.clear()
	if replay >= 0:
		_replay_strip()
	else:
		if state.mode == "campaign":
			_campaign_clock()
		else:
			_clock_strip()
		var seats: Array = SEATS[clampi(state.fighters.size(), 2, 4)]
		for f: Dictionary in state.fighters:
			_score(f, Rect2(Vector2(seats[f.id], 1), CARD))
	# Reserve silhouettes before laying out labels, even when two players cross.
	var zoom := view.x.x
	for f: Dictionary in state.fighters:
		if f.alive:
			var h := _silhouette(f) * zoom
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
	if state.mode == "campaign":
		for mob: Dictionary in state.monsters:
			var radius := ceilf(mob.get("radius", 20.0) / PX) + 2.0
			_taken.append(Rect2(_screen(mob.pos), Vector2.ZERO).grow(radius))
	for f: Dictionary in state.fighters:
		if f.alive:
			_tag(f)
	if replay >= 0:
		return
	var eclipse_cycle: bool = state.get("map", "") in DevMode.Maps.ECLIPSE or state.get("level", "") in DevMode.Maps.ECLIPSE
	if state.mode == "campaign":
		_campaign()
	elif state.phase == "countdown":
		var value := ceili(state.remaining * 3.0 / (Rules.COUNTDOWN * Rules.DT))
		var chapter := "CAÇADA" if state.mode == "headhunter" else "RODADA %d" % state.round
		if state.get("training", false):
			chapter = "TREINO LIVRE"
		if eclipse_cycle:
			chapter += " · " + DevMode.MAP_LABELS[state.level].to_upper()
		elif not dev_banner.is_empty():
			chapter = "MODO DEV · " + chapter
		write(chapter, 240, 104, GOLD, 2, CENTER, INK)
		_big(str(value), 240, 146, PALE, 4)
		if state.round == 1 and pad_family and not families.is_empty():
			_countdown_controls()
	elif state.phase == "roundover":
		_round()
		if eclipse_cycle:
			var next := DevMode.Maps.next_eclipse(state.level)
			write("Próxima: " + DevMode.MAP_LABELS[next], 240, 201, GOLD, 1, CENTER, INK)
	elif state.phase == "matchover" and impact_unarmed_win:
		var badge := "VITÓRIA SEM FLECHAS"
		var bw := measure(badge) + 24
		var br := Rect2(240 - ceili(bw * .5), 34, bw, 17)
		box(br, Color("071a1df5"), GOLD, 1, Color(GOLD, .28))
		gem(Vector2(br.position.x + 6, br.get_center().y), 2, GOLD)
		gem(Vector2(br.end.x - 7, br.get_center().y), 2, GOLD)
		write(badge, 240, br.position.y + 12, GOLD, 1, CENTER, CLEAR, INK)
	elif state.phase == "playing":
		if not dev_banner.is_empty():
			_dev_strip()
		else:
			var caption: String = MAPS.get(state.map, MAPS["ice"])
			if eclipse_cycle:
				caption = DevMode.arena_name(state.level) + "   ·   " + DevMode.MAP_LABELS[state.level]
			elif LEVEL_NAMES.has(state.get("level", "")):
				caption += "   ·   " + LEVEL_NAMES[state.level]
			if state.get("training", false):
				caption = "Treino livre   ·   " + caption
			elif Rules.curtain(state.mode, state.phase, state.remaining) > 0:
				caption = "A cortina está fechando"
			if not _last.is_empty() and _last.until > _time:
				var target := _hero_label(state.fighters[_last.target])
				caption = "%s   /   %s" % [_last.kind, target + " caiu"]
			if local_id >= 0:
				caption = "Rede local   ·   P%d     /     " % (local_id + 1) + caption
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
func _campaign_clock() -> void:
	_taken.append(CLOCK)
	var alpha := .32 if _busy(CLOCK) else 1.0
	var accent := RED if state.hardcore else GOLD
	var seconds := maxi(0, ceili(state.remaining))
	var clock := "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	if state.phase != "playing":
		clock = "HC" if state.hardcore else "--"
	box(CLOCK, Color(DARK, .95 * alpha), Color(accent, .75 * alpha))
	tiny("FASE %d   ONDA %d/%d" % [state.round, state.wave, state.waves], 240, 8, Color(accent, alpha), CENTER)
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


func _tactic() -> String:
	if state.wave == 1 and state.round == 1 and state.fighters.size() > 1:
		return "Vença a onda para reviver os aliados"
	return TACTICS[state.round - 1][state.wave - 1]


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
	var accent := RED if state.hardcore else GOLD
	if state.phase == "playing":
		for mob in state.monsters:
			if mob.kind == "queen" and mob.warn > 0 and mob.pattern_name == "dive":
				_dive_marker(mob)
		var caption: String = state.stage_name
		if state.hardcore:
			caption += "   ·   HARDCORE"
		var waiting: bool = state.fighters.any(func(f): return not f.alive and f.respawn <= 0)
		if waiting:
			caption += "   ·   Vença a onda para reviver os aliados"
		elif state.round == 5 and state.wave == state.waves and not state.monsters.is_empty() and state.monsters[0].kind == "queen":
			var boss: Dictionary = state.monsters[0]
			caption = "Rainha da Geada   ·   %d / 3" % boss.phase
			if boss.state == "windup":
				caption += "   ·   " + {"fan":"Leque", "ring":"Anel", "brood":"Enxame",
						"dive":"Mergulho", "spiral":"Espiral"}[boss.pattern_name]
			elif boss.state == "stun":
				caption += "   ·   Atordoada"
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
	var title: String = state.stage_name if intro else "Fase concluída"
	var subtitle := "FASE %d / %d    ·    ONDA %d / %d" % [state.round, STAGES, state.wave, state.waves]
	if final:
		title = "Derrota" if lost else "Vitória"
		accent = RED if lost else GOLD
	if state.hardcore:
		subtitle = "HARDCORE    ·    " + subtitle
	var scale := 2 if measure(title, 2) < 428 else 1
	var half := maxi(105, ceili(maxi(measure(title, scale), measure(subtitle)) * .5) + 16)
	var y := 72 if intro else 99
	var panel := Rect2(240 - half, y, 2 * half, 51 if intro else 72)
	box(panel, Color("061b20f5"), accent, 2, Color(accent, .19))
	write(subtitle, 240, y + 13, accent, 1, CENTER)
	write(title, 240, y + 33, PALE, scale, CENTER, CLEAR, INK)
	# A five-gem travel line. Hollow stones are still ahead; the larger
	# gemstone marks the current stage, even on defeat.
	var line := y + 42
	fill(198, line, 85, 1, EDGE)
	for i in STAGES:
		var at := Vector2(198 + i * 21, line)
		var here: bool = i + 1 == state.round
		var stone := accent if here else HINT if i < state.round else EDGE
		gem(at, 5, DARK)
		gem(at, 4 if here else 3, stone, here or i >= state.round)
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
		var footer := "Próxima fase: %d" % (state.round + 1)
		if final:
			footer = state.stage_name if lost else "Campanha concluída"
		write(footer, 240, y + 62, accent, 1, CENTER)


func _clock_strip() -> void:
	_taken.append(CLOCK)
	var alpha := .32 if _busy(CLOCK) else 1.0
	if state.get("training", false):
		box(CLOCK, Color(DARK, .9 * alpha), Color(HINT, .7 * alpha))
		tiny("TREINO", 240, 8, Color(HINT, alpha), CENTER)
		write("LIVRE", 240, 18, Color(PALE, alpha), 1, CENTER)
		return
	var remaining := ceili(state.remaining) if state.phase == "playing" else (120 if state.mode == "headhunter" else 90)
	var clock := "%d:%02d" % [floori(remaining / 60.0), remaining % 60]
	var title: String = MODES[state.mode].to_upper()
	if state.mode != "headhunter":
		title += " / %d" % state.target
	box(CLOCK, Color(DARK, .9 * alpha), Color(GOLD, .7 * alpha))
	tiny(title, 240, 8, Color(GOLD, alpha), CENTER)
	var shown := clock if state.phase in ["countdown", "playing"] else "FIM"
	write(shown, 240, 18, Color(RED if remaining <= 10 else TEXT, alpha), 1, CENTER)


func _busy(r: Rect2) -> bool:
	for f in state.fighters:
		if f.alive and r.grow(10.0 * view.x.x).has_point(_screen(f.pos)):
			return true
	if state.mode == "campaign":
		for mob in state.monsters:
			var clearance := 32 if mob.kind == "queen" else 17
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
	var c: Color = SLOT[f.id]
	var alpha := .24 if _busy(r) else 1.0 if f.alive else .62
	var x := r.position.x
	var y := r.position.y
	box(r, Color(DARK, .88 * alpha), Color(c, .45 * alpha))
	var tag := ("P" if f.human else "B") + str(f.id + 1)
	tiny(tag, x + 3, y + 7, Color(c, alpha))
	# Leave the power binding visible even in the compact four-player HUD.
	var short_name := "Itachi · Astra" if f.hero == "itachi_astra" else _hero_label(f)
	tiny(short_name, x + 5 + measure_tiny(tag), y + 7, Color(PALE, alpha))
	if state.mode != "campaign" and not state.get("training", false):
		tiny(str(f.score), x + 95, y + 7, Color(TEXT, alpha), RIGHT)
	if not f.alive:
		var note := "Volta após a onda" if state.mode == "campaign" else "Eliminado"
		if state.mode == "campaign" and state.phase == "matchover":
			note = "Fim da campanha"
		elif f.respawn > 0:
			note = "Volta em %.1f s" % maxf(.1, f.respawn)
		tiny(note, x + 3, y + 14, Color(TEXT, alpha))
		return
	if f.get("shield", false):
		inked(SHIELD, Vector2(x + 57, y + 9), Color(Effects.WARD, alpha), Color(INK, alpha))
	if f.ammo.is_empty():
		tiny("SEM FLECHAS", x + 3, y + 14, Color(RED, alpha))
	# Same reading as the arrows in the arena: owner colour with a dark rim.
	var at := x + 4
	var own: Color = c.lerp(PALE, .24)
	for kind: String in f.ammo:
		var color := Color(own if kind == "normal" else Effects.ARROW.get(kind, own), alpha)
		var icon := LIGHTNING if kind == "bolt" else BOMB if kind == "bomb" else BROCA if kind == "drill" else ARROW
		inked(icon, Vector2(at, y + 14 - icon.size()), color, Color(INK, alpha))
		at += 6 if kind == "bolt" else 4
	if not f.ammo.is_empty() and f.ammo[0] == "bolt":
		tiny("RAIO", at + 1, y + 14, Color(Effects.ARROW.bolt, alpha))
	# Dash recharge runs along the bottom edge.
	var dash := clampf(1 - f.dash_cd / Rules.DASH_CD, 0, 1)
	fill(x + 1, y + 16, roundf((CARD.x - 2) * dash), 1, Color(c, .95 * alpha))
	_power(f, Vector2(x + 92, y + 11), alpha, not f.ammo.is_empty())


func power_family(id: int) -> String:
	var seat := id if local_id < 0 else 0 if local_id == id else -1
	return families[seat] if seat >= 0 and seat < families.size() else ""


func _armed_echo(id: int) -> Dictionary:
	for e: Dictionary in state.get("echoes", []):
		if e.get("owner", -1) == id and e.get("delay", 0.0) > 0.0:
			return e
	return {}


## Power gem: cyan draining gem with remaining seconds while Mizu's shadow is
## armed, glowing gold when ready, or filling from the bottom during cooldown.
func _power(f: Dictionary, p: Vector2, alpha: float, room: bool) -> void:
	var armed := _armed_echo(f.id)
	if not armed.is_empty():
		var echo_color := Color("75f5ff")
		var rem := clampf(float(armed.delay) / (Rules.ECHO_DELAY * Rules.DT), 0.0, 1.0)
		var pulse := floori(_time * 8.0) % 2 == 0
		var family := power_family(f.id)
		if family:
			pad_glyph("rb" if triggers else "y", p - Vector2(24 if room else 18, 3), family, alpha)
		gem(p, 3, Color(EDGE, alpha))
		for dy in maxi(1, ceili(rem * 7.0)):
			var row := 3 - dy
			var half := 3 - absi(row)
			fill(p.x - half, p.y + row, 2 * half + 1, 1, Color(echo_color, alpha))
		gem(p, 3, Color(PALE if pulse else echo_color, alpha), true)
		if pulse:
			gem(p, 1, Color(PALE, alpha))
		if room:
			tiny(str(ceili(float(armed.delay))), p.x - 5, p.y + 3, Color(echo_color, alpha), RIGHT)
		return
	var sol_wings := float(f.get("sol_wings", 0.0))
	if f.hero == "sol" and sol_wings > 0.0:
		var wing_color := Color("ffd783")
		var wrem := clampf(sol_wings / (Rules.SOL_WINGS_DURATION * Rules.DT), 0.0, 1.0)
		var wpulse := floori(_time * 8.0) % 2 == 0
		gem(p, 3, Color(EDGE, alpha))
		for dy in maxi(1, ceili(wrem * 7.0)):
			var row := 3 - dy
			var half := 3 - absi(row)
			fill(p.x - half, p.y + row, 2 * half + 1, 1, Color(wing_color, alpha))
		gem(p, 3, Color(PALE if wpulse else wing_color, alpha), true)
		if wpulse:
			gem(p, 1, Color(PALE, alpha))
		if room:
			tiny(str(ceili(sol_wings)), p.x - 5, p.y + 3, Color(wing_color, alpha), RIGHT)
		return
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


func _dev_strip() -> void:
	var w := clampi(maxi(measure_tiny(dev_banner), measure_tiny(dev_hints)) + 18, 220, 464)
	var r := Rect2(240 - ceili(w * .5), 250, w, 18)
	var alpha := .38 if _busy(r) else .94
	box(r, Color("061219", .88 * alpha), Color("ff7888", .65 * alpha))
	tiny(dev_banner, 240, 257, Color(PALE, alpha), CENTER)
	tiny(dev_hints, 240, 265, Color(HINT, alpha), CENTER)


## Heights in UI units, including the halo and the raised bow. Do not move
## the name tag up and down with the individual frames of a stride.
static func _silhouette(f: Dictionary) -> float:
	if f.hero == "knight":
		if f.get("berserk", 0.0) > 0.0 or f.action in ["jump", "fall", "aim", "shoot", "melee"]:
			return 36.0
		return 22.0 if f.action == "crouch" else 31.0
	return 15.0 if f.action == "crouch" else 23.0


## Small tag over an archer: "B1" or "P1" with a pointer, 8 px tall.
func _tag(f: Dictionary) -> void:
	var pos := _screen(f.pos)
	if view != Transform2D.IDENTITY and not Rect2(Vector2.ZERO, Vector2(GRID)).has_point(pos):
		_offscreen(f, pos)
		return
	var notice: Dictionary = _notices.get(f.id, {})
	var event: bool = not notice.is_empty() and notice.until > _time
	var berserk_on: bool = state.phase == "playing" and f.hero == "knight" and f.get("berserk", 0.0) > 0.0
	var berserk_lock: bool = state.phase == "playing" and f.hero == "knight" and f.get("berserk_lock", 0.0) > 0.0
	var sol_wings_on: bool = state.phase == "playing" and f.hero == "sol" and float(f.get("sol_wings", 0.0)) > 0.0
	var empty: bool = state.phase == "playing" and f.ammo.is_empty()
	if not names and not event and not empty and not berserk_on and not berserk_lock and not sol_wings_on:
		return
	var text: String = notice.text if event else (("P%d" if f.human else "B%d") % (f.id + 1) if names else "")
	if not event and berserk_on:
		var arm := " · ARM" if f.get("berserk_armor", 0) > 0 else ""
		text = "FÚRIA %.1f%s" % [f.berserk, arm]
	elif not event and berserk_lock:
		text = "SEM TIRO %.1f" % f.berserk_lock
	elif not event and sol_wings_on:
		text = "ASAS %.1f" % float(f.sol_wings)
	elif not event and empty:
		text = (text + " · 0") if text else "0"
	var c: Color = GOLD if event else (Color("ff5566") if berserk_on else (GOLD if berserk_lock or sol_wings_on else (RED if empty and not names else SLOT[f.id])))
	var w := measure_tiny(text) + 1
	var x := clampf(roundf(pos.x - w * .5), 2, 478 - w)
	var zoom := view.x.x
	var feet := roundf(pos.y + f.half.y * zoom / PX)
	var gap := 5.0 if f.hero == "knight" or f.action != "crouch" else 4.0
	var head := feet - roundf((_silhouette(f) + gap) * zoom)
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
	if not event and empty and names:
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
	var title: String = "Empate" if winner < 0 else _hero_label(state.fighters[winner]) + " vence"
	var count: int = state.fighters.size()
	var sub_line := ""
	var unarmed_badge := impact_unarmed_win and winner >= 0
	if unarmed_badge:
		var cause_name: String = FINISH.get(impact_unarmed_cause, _last.get("kind", "Corpo a corpo"))
		sub_line = "SEM FLECHAS · " + cause_name.to_upper()
	elif _last and winner >= 0 and _last.actor == winner:
		sub_line = str(_last.kind).to_upper()
	var name_w := 76
	for f in state.fighters:
		name_w = maxi(name_w, measure(_hero_label(f)) + 14)
	var w := maxi(maxi(180, measure(title, 2) + 24), 24 + name_w + 11 * state.target)
	if not sub_line.is_empty():
		w = maxi(w, measure(sub_line) + (34 if unarmed_badge else 20))
	var h := 44 + count * 12
	var r := Rect2(240 - ceili(w * .5), 135 - ceili(h * .5), w, h)
	box(r, Color("071a1df5"), GOLD if unarmed_badge else tint, 2, Color(GOLD, .18) if unarmed_badge else CLEAR)
	var y := r.position.y
	write(title, 240, y + 21, tint, 2, CENTER, CLEAR, INK)
	if not sub_line.is_empty():
		if unarmed_badge:
			var half_sub := roundf(measure(sub_line) * .5) + 7.0
			gem(Vector2(240.0 - half_sub, y + 30.0), 2, GOLD)
			gem(Vector2(240.0 + half_sub, y + 30.0), 2, GOLD)
			write(sub_line, 240, y + 33, GOLD, 1, CENTER, CLEAR, INK)
		else:
			write(sub_line, 240, y + 33, PALE, 1, CENTER)
	var left := r.position.x + 12
	for f in state.fighters:
		var baseline: float = y + 47 + 12 * f.id
		write(_hero_label(f), left, baseline, SLOT[f.id])
		for i in state.target:
			var p := Vector2(left + name_w + 11 * i, baseline - 4)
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
