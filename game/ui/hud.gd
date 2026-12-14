extends "res://ui/palette.gd"

const Rules := preload("res://sim/rules.gd")
const SHOT_COLORS := {"normal": Color("ffe5a4"), "bolt": Color("59f9ff"), "bomb": Color("ff7853")}
const FINISH := {
	"arrow":"Flecha", "bolt":"Raio", "bomb":"Explosão", "stomp":"Pisada", "melee":"Corpo a corpo",
	"echo":"Sombra de Mizu", "mizu":"Corte do Eco", "storm":"Descarga", "kaze":"Rajada", "akane":"Selo de Fogo",
	"tsuki":"Fio Lunar",
}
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
			"catch", "chest_open", "boost":
				var desc := "CAPTUROU"
				if e.type == "chest_open":
					desc = {"normal":"+2 FLECHAS", "bolt":"RAIO", "bomb":"BOMBA"}[e.kind]
				elif e.type == "boost":
					desc = "IMPULSO"
				_notices[e.actor] = {"text":desc, "until":_time + .60}
			"kill":
				_last = {"kind": FINISH.get(e.cause, "Abate"), "target": e.target, "actor": e.actor, "until": _time + 1.6}


func present(s: Dictionary, dt: float) -> void:
	if state.get("round", s.round) != s.round or s.phase == "countdown":
		_notices.clear()
		_last.clear()
	state = s
	_time += dt
	if _time > _message_until:
		message = ""
	queue_redraw()


func _draw() -> void:
	if state.is_empty():
		return
	_taken.clear()
	var total: int = state.fighters.size()
	if replay >= 0:
		_replay_strip()
	else:
		_clock_strip()
		for f: Dictionary in state.fighters:
			var x := 0.0
			if total == 2:
				x = 355.0 if f.id == 0 else 934.0
			elif total == 3:
				x = [54.0, 374.0, 965.0][f.id]
			else:
				x = [54.0, 374.0, 916.0, 1236.0][f.id]
			_score(f, Rect2(x, 13, 310, 67))
	# Reserve silhouettes before laying out labels, even when two players cross.
	for f: Dictionary in state.fighters:
		if f.alive:
			var h := 47.0 if f.action == "crouch" else 82.0
			var feet: Vector2 = f.pos + Vector2.DOWN * f.half.y
			_taken.append(view * Rect2(feet - Vector2(26, h), Vector2(52, h)))
	for f: Dictionary in state.fighters:
		if f.alive:
			_tag(f)
	if replay >= 0:
		return
	if state.phase == "countdown":
		var value := ceili(state.remaining * 3.0 / (Rules.COUNTDOWN * Rules.DT))
		var chapter := "CAÇADA" if state.mode == "headhunter" else "RODADA %d" % state.round
		center_text(chapter, 800, 356, 26, GOLD, BOLD, 500, true)
		center_text(str(value), 800, 500, 144, PALE, SERIF, 330, true)
		if state.round == 1 and pad_family and not families.is_empty():
			_countdown_controls()
	elif state.phase == "roundover":
		_round()
	elif state.phase == "playing":
		var caption: String = MAPS[state.map]
		if not _last.is_empty() and _last.until > _time:
			var target: String = HERO[state.fighters[_last.target].hero][0]
			caption = "%s   /   %s" % [_last.kind, target + " caiu"]
		if local_id >= 0:
			caption = "Rede local   ·   P%d     /     " % (local_id + 1) + caption
		if muted:
			caption += "   ·   Som desligado"
		var w := BOLD.get_string_size(caption, LEFT, -1, 17).x + 44
		strip(Rect2(800 - w * .5, 856, w, 34), Color("07191eca"), Color("e6c58659"), 7, 1)
		center_text(caption, 800, 879, 17, PALE, BOLD, w)
	if message:
		center_text(message, 800, 822, 24, PALE, BOLD, 1380, true)


func _countdown_controls() -> void:
	var rows := {}
	for seat in families.size():
		var family: String = families[seat]
		if family:
			if not rows.has(family):
				rows[family] = []
			rows[family].append("P%d" % (seat + 1 if local_id < 0 else local_id + 1))
	var y := 708.0 - (rows.size() - 1) * 27.0
	for family: String in rows:
		var mixed := rows.size() > 1
		var width := 976 if mixed else 858
		strip(Rect2(800 - width * .5, y - 33, width, 51), Color("061a20ed"), EDGE)
		if mixed:
			label(" / ".join(rows[family]), 335, y, 18, GOLD, BOLD)
		pad_hints([["lt" if triggers else "a", "Pulo"], ["rt" if triggers else "x", "Tiro"],
				["lb", "Esquiva"], ["b", "Golpe"], ["rb" if triggers else "y", "Poder"],
				["menu", "Pausa"]], 861 if mixed else 800, y, family, CENTER)
		y += 55


func _clock_strip() -> void:
	var bounds := Rect2(706, 12, 188, 72)
	_taken.append(bounds)
	var remaining := ceili(state.remaining) if state.phase == "playing" else (120 if state.mode == "headhunter" else 90)
	var clock := "%d:%02d" % [floori(remaining / 60.0), remaining % 60]
	var title: String = MODES[state.mode].to_upper()
	if state.mode != "headhunter":
		title += "   /   %d" % state.target
	var alpha := .32 if _busy(bounds) else 1.0
	strip(bounds, Color(DARK, .94 * alpha), Color(GOLD, .80 * alpha), 12)
	center_text(title, 800, 37, 16, Color(GOLD, alpha), BOLD, 176)
	center_text(clock if state.phase in ["countdown", "playing"] else "FIM", 800, 71, 33, Color(RED if remaining <= 10 else TEXT, alpha), BOLD, 150)


func _busy(r: Rect2) -> bool:
	for f in state.fighters:
		if f.alive and r.grow(34.0 * view.x.x).has_point(view * f.pos):
			return true
	for a in state.arrows:
		if not a.stuck and r.grow(18).has_point(view * a.pos):
			return true
	return false


func _score(f: Dictionary, r: Rect2) -> void:
	_taken.append(r)
	var c: Color = SLOT[f.id]
	var alpha := .24 if _busy(r) else 1.0 if f.alive else .62
	var x := r.position.x
	var y := r.position.y
	strip(r, Color(DARK, .92 * alpha), Color(c, .85 * alpha))
	portrait(f.hero, Rect2(x + 6, y + 6, 55, 55), Color(1, 1, 1, alpha))
	var tag := ("P" if f.human else "B") + str(f.id + 1)
	label(tag, x + 73, y + 27, 18, Color(c, alpha), BOLD)
	label(HERO[f.hero][0], x + 106, y + 27, 20, Color(PALE, alpha), BOLD)
	center_text(str(f.score), x + 281, y + 45, 32, Color(TEXT, alpha), BOLD, 56)
	if f.alive:
		var p := Vector2(x + 226, y + 44)
		var loaded: bool = f.ult_cd <= 0.0
		var seat: int = f.id if local_id < 0 else 0 if local_id == f.id else -1
		if loaded and seat >= 0 and seat < families.size() and families[seat]:
			if triggers:
				strip(Rect2(p - Vector2(20, 14), Vector2(40, 28)), Color.TRANSPARENT, Color(GOLD, alpha), 6, 2)
				pad_icon("rb", p, families[seat], 12, alpha)
			else:
				draw_arc(p, 15, 0, TAU, 32, Color(GOLD, alpha), 2, true)
				pad_icon("y", p, families[seat], 12, alpha)
		elif loaded:
			diamond(p, 12, Color(GOLD, alpha * .75), true)
			diamond(p, 7, Color(GOLD, alpha))
			diamond(p, 3, Color(PALE, alpha))
		else:
			draw_arc(p, 12, -PI * .5, TAU * (1.0 - f.ult_cd / Rules.ULT_CD) - PI * .5, 20, Color(GOLD, alpha), 2, true)
			center_text(str(ceili(f.ult_cd)), p.x, p.y + 5, 14, Color(PALE, alpha), BOLD, 26)
		if f.ammo.is_empty():
			label("SEM FLECHAS", x + 73, y + 49, 14, Color(RED, alpha), BOLD)
		for i in f.ammo.size():
			var at := Vector2(x + 76 + 19 * i, y + 50)
			var color := Color(SHOT_COLORS[f.ammo[i]], alpha)
			if f.ammo[i] == "bomb":
				draw_circle(at + Vector2(8, -8), 6, color)
			else:
				draw_line(at, at + Vector2(13, -14), color, 2.5, true)
				draw_polyline(PackedVector2Array([at + Vector2(5,-13), at + Vector2(13,-14), at + Vector2(12,-6)]), color, 2.4, true)
		draw_line(Vector2(x + 73, y + 58), Vector2(x + 73 + 121 * clampf(1 - f.dash_cd / Rules.DASH_CD, 0, 1), y + 58), Color(c, alpha), 2.2, true)
	else:
		label(("Volta em %.1f s" % f.respawn) if f.respawn > 0 else "Eliminado", x + 73, y + 50, 17, Color(TEXT, alpha), BOLD)


func _offscreen(f: Dictionary, pos: Vector2) -> void:
	var at := pos.clamp(Vector2(26, 115), Vector2(1574, 854))
	var dir := at.direction_to(pos)
	var normal := dir.orthogonal()
	var c: Color = SLOT[f.id]
	draw_circle(at, 16, Color("041419ee"))
	draw_arc(at, 16, 0, TAU, 24, c, 2.2, true)
	draw_colored_polygon(PackedVector2Array([at + dir * 25, at + dir * 13 + normal * 8, at + dir * 13 - normal * 8]), c)
	center_text(str(f.id + 1), at.x, at.y + 6, 17, c, BOLD, 30)


func _tag(f: Dictionary) -> void:
	var pos: Vector2 = view * f.pos
	if view != Transform2D.IDENTITY and not VIEW.has_point(pos):
		_offscreen(f, pos)
		return
	var notice: Dictionary = _notices.get(f.id, {})
	var event: bool = not notice.is_empty() and notice.until > _time
	if not names and not event:
		return
	var text: String = notice.text if event else ("P%d" if f.human else "BOT %d") % (f.id + 1)
	var c: Color = GOLD if event else SLOT[f.id]
	var w := maxf(46, BOLD.get_string_size(text, LEFT, -1, 15).x + 19)
	var x := clampf(pos.x - w / 2, 4, 1596 - w)
	var feet: float = pos.y + f.half.y * view.x.x
	var top := feet - (53.0 if f.action == "crouch" else 87.0) * view.x.x - 25.0
	var rect := Rect2(x, top, w, 23)
	var found := false
	for y in [top, top - 27, feet + 5, feet + 32, top - 54]:
		rect.position.y = y
		if y > 0 and y < 873 and not _taken.any(func(other): return other.intersects(rect)):
			found = true
			break
	if not found:
		return
	_taken.append(rect)
	strip(rect, Color("061316db"), Color(c, .7), 4, 1.0)
	center_text(text, x + w * .5, rect.position.y + 17, 15, c, BOLD, w)


func _round() -> void:
	var winner: int = state.winner
	var tint: Color = SLOT[winner] if winner >= 0 else GOLD
	var title: String = "Empate" if winner < 0 else HERO[state.fighters[winner].hero][0] + " vence"
	var h: int = 109 + state.fighters.size() * 34
	var y := 450.0 - h / 2.0
	strip(Rect2(527, y, 546, h), Color("071a1df5"), tint, 12)
	center_text(title, 800, y + 54, 33, tint, SERIF, 520)
	if _last and winner >= 0 and _last.actor == winner:
		center_text(_last.kind.to_upper(), 800, y + 81, 16, PALE, BOLD, 480)
	for f in state.fighters:
		var baseline: float = y + 111 + 34 * f.id
		label(HERO[f.hero][0], 582, baseline, 20, SLOT[f.id], BOLD)
		for i in state.target:
			var p := Vector2(765 + 39 * i, baseline - 7)
			diamond(p, 9, SLOT[f.id] if f.score > i else EDGE, f.score <= i)
			if f.id == winner and i + 1 == f.score:
				diamond(p, 4, PALE)


func _replay_strip() -> void:
	var r := Rect2(535, 14, 530, 53)
	_taken.append(r)
	strip(r, Color("061c20ed"), Color(GOLD, .8))
	center_text("REPRISE PAUSADA" if paused_replay else "ÚLTIMO LANCE    /    0,6×", 800, 48, 21, PALE, BOLD, 520)
	draw_line(Vector2(505, 862), Vector2(1095, 862), DARK, 6)
	draw_line(Vector2(505, 862), Vector2(505 + 590 * replay, 862), GOLD, 5)
	var action := "Continuar" if paused_replay else "Pausar"
	if pad_family:
		pad_hints([["a", action], ["b", "Voltar"]], 800, 839, pad_family, CENTER)
	else:
		center_text("Espaço    " + action + "         Esc    Voltar", 800, 842, 18, TEXT, BOLD, 710, true)
