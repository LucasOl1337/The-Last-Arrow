extends "res://ui/palette.gd"

## Isolated controller preview. It shares the actual input mapper and character
## renderer with the arena but never writes to a player's seat or game state.
const Players := preload("res://controls/players.gd")
const Cast := preload("res://render/cast.gd")
const BUTTONS := [JOY_BUTTON_A, JOY_BUTTON_X, JOY_BUTTON_B, JOY_BUTTON_Y,
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER,
		JOY_BUTTON_MAX + JOY_AXIS_TRIGGER_LEFT, JOY_BUTTON_MAX + JOY_AXIS_TRIGGER_RIGHT]
const ICONS := ["a", "x", "b", "y", "lb", "rb", "lt", "rt"]
const ACTIONS := {"jump":"Pulo", "shoot":"Tiro", "melee":"Golpe", "ult":"Poder", "dash":"Esquiva"}
const ANIMS := {"idle":"Em repouso", "run":"Corrida", "aim":"Mirando", "jump":"Pulo",
		"shoot":"Disparo", "melee":"Golpe", "ult":"Corte do Eco", "dash":"Esquiva", "crouch":"Agachado"}
const SECTORS := ["Direita", "Baixo e direita", "Baixo", "Baixo e esquerda",
		"Esquerda", "Cima e esquerda", "Cima", "Cima e direita"]
## Diagnostics and the playable guide share the same isolated input probes.
var hero := "mizu"
var teaching := false
var _tip := "idle"
var _tip_end := 0.0
var _fury_end := 0.0
const LESSON_CENTER := Vector2(128, 135)
var _keyboard: Players
var _pointer := Vector2.INF
var _key_shot := false
var _jump_duration := .42
const TINT := Color("84baff")
## Feet of the preview on the interface grid. The archer is drawn at twice the
## arena pixel size, so each sprite pixel covers exactly 2×2 interface pixels.
const BASE_PX := Vector2(150, 160)
const ZOOM := 2

class Probe:
	var pad := Players.Gamepad.new()
	var pressure := Vector2.ZERO
	var tested := {}
	var sectors := {}
	var dpad := {}
	var held_shot := false

	func feed(e: InputEvent) -> void:
		if e is InputEventJoypadMotion:
			if e.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
				pressure[0 if e.axis == JOY_AXIS_TRIGGER_LEFT else 1] = clampf(e.axis_value, 0, 1)
			pad.motion(e.axis, e.axis_value)
		elif e is InputEventJoypadButton:
			pad.button(e.button_index, e.pressed)
		for code: int in pad.sources:
			if code in BUTTONS:
				tested[code] = true
			else:
				dpad[code] = true

var probes := {}
var active := -1
var family := ""
var _families := {}
var _seats := []
var _prefs := {}
var _preview: Cast
var _anim := "idle"
var _elapsed := 0.0
var _clock := 0.0
var _last_frame := -1.0
var _aim := Vector2.RIGHT
var _feedback := ""
var _feedback_time := 0.0
var _vibrating := -1


func _ready() -> void:
	size = VIEW.size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview = Cast.new()
	add_child(_preview)
	_preview.scale = Vector2.ONE * ZOOM
	_preview.position = BASE_PX * PX - Vector2(800, 450) * _preview.scale
	close()


func lesson(id: String, visuals: Dictionary) -> void:
	# The preview uses a synthetic fighter id (3), not the seat being taught.
	var opts := visuals.duplicate() if id in ["knight", "vyra", "isa"] else {}
	opts.erase("picks")
	if not teaching or id != hero or opts != _preview.dev_opts:
		_reset_preview()
	teaching = true
	hero = id
	_preview.dev_opts = opts
	_preview.position = Vector2(128, 169) * PX - Vector2(800, 450) * _preview.scale


## Reuse the P1 bindings and eight-way mouse aim without attaching the match's seats.
func keyboard_lesson(prefs: Dictionary) -> void:
	_prefs = prefs
	if _keyboard == null:
		probes.clear()
		active = -1
		_keyboard = Players.new()
		_keyboard.setup(1, prefs.layout, -1, false, prefs.pad_layout, [])
		_reset_preview()
	_preview.visible = true
	show()
	set_physics_process(true)
	queue_redraw()


func feed_keyboard(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer = event.position
	_keyboard.handle_event(event)
	queue_redraw()


func sync(devices: Dictionary, current: int, seats: Array, prefs: Dictionary) -> void:
	_keyboard = null
	_families = devices
	_seats = seats
	_prefs = prefs
	for id: int in probes.keys():
		if not devices.has(id):
			probes.erase(id)
	for id: int in devices:
		if not probes.has(id):
			probes[id] = Probe.new()
		probes[id].pad.triggers = prefs.pad_layout == "triggers"
	if current != active:
		_stop_pulse()
		active = current
		_reset_preview()
	family = devices.get(active, "")
	_preview.visible = active in probes
	show()
	set_physics_process(_preview.visible)
	queue_redraw()


func _reset_preview() -> void:
	_anim = "idle"
	_elapsed = 0.0
	_aim = Vector2.RIGHT
	_last_frame = -1.0
	_feedback = ""
	_tip = "idle"
	_tip_end = 0.0
	_fury_end = 0.0
	_key_shot = false
	_pointer = Vector2.INF
	_preview.reset()


func blur() -> void:
	_stop_pulse()
	if _keyboard != null:
		_keyboard.reset()
	for probe: Probe in probes.values():
		probe.pad = Players.Gamepad.new()
		probe.pad.triggers = _prefs.pad_layout == "triggers"
		probe.held_shot = false
		probe.pressure = Vector2.ZERO
	_reset_preview()
	queue_redraw()


func close() -> void:
	_stop_pulse()
	probes.clear()
	_keyboard = null
	teaching = false
	hero = "mizu"
	_preview.dev_opts = {}
	_preview.position = BASE_PX * PX - Vector2(800, 450) * _preview.scale
	active = -1
	family = ""
	_reset_preview()
	set_physics_process(false)
	hide()


func _stop_pulse() -> void:
	if _vibrating >= 0 and _vibrating in Input.get_connected_joypads():
		Input.stop_joy_vibration(_vibrating)
	_vibrating = -1


func _exit_tree() -> void:
	_stop_pulse()


func pulse() -> void:
	if not _prefs.rumble:
		_feedback = "Vibração desligada em Opções"
	elif active in Input.get_connected_joypads():
		_vibrating = active
		Input.start_joy_vibration(active, .42, .24, .22)
		_feedback = "Pulso enviado"
	else:
		_feedback = "Controle indisponível"
	_feedback_time = _clock + 1.5
	queue_redraw()


func feed(e: InputEvent) -> void:
	if not probes.has(e.device):
		return
	var probe: Probe = probes[e.device]
	probe.feed(e)
	if e.device == active:
		queue_redraw()


func _physics_process(dt: float) -> void:
	_clock += dt
	if _fury_end > 0 and _clock >= _fury_end:
		if _clock >= _fury_end + Cast.R.BERSERK_RECOVERY * Cast.R.DT:
			_fury_end = 0.0
			queue_redraw()
		elif _clock - dt < _fury_end:
			queue_redraw()
	if teaching and _tip_end > 0.0 and _clock >= _tip_end:
		_tip_end = 0.0
		queue_redraw()
	if _feedback and _clock >= _feedback_time:
		_feedback = ""
		queue_redraw()
	if _keyboard != null:
		var frame: Dictionary = _keyboard.sample([{"pos":LESSON_CENTER * PX}], _pointer)[0]
		var shot: bool = not frame.shoot_held and (_key_shot or frame.shoot)
		_key_shot = frame.shoot_held
		var aim: Vector2 = frame.aim if frame.aim != Vector2.ZERO else frame.move.normalized()
		_advance(dt, aim, frame.move, shot, frame, _key_shot, frame.jump_held)
		return
	for id: int in probes:
		var probe: Probe = probes[id]
		var pad := probe.pad
		var move := pad.take_move()
		var aim := pad.take_aim()
		var shot := not pad.held.has("shoot") and (probe.held_shot or pad.edges.has("shoot"))
		probe.held_shot = pad.held.has("shoot")
		if id == active:
			if aim != Vector2.ZERO:
				var sector := _sector(aim)
				if not probe.sectors.has(sector):
					probe.sectors[sector] = true
					queue_redraw()
			_advance(dt, aim, move, shot, pad.edges, probe.held_shot or pad.independent_aim(), pad.held.has("jump"))
		pad.edges.clear()


func _advance(dt: float, aim: Vector2, move: Vector2, shot: bool, edges: Dictionary,
		drawing: bool, jump_held: bool) -> void:
	var next := ""
	_elapsed += dt
	for edge in ["dash", "ult", "melee", "jump"]:
		if edges.get(edge, false):
			next = edge
			break
	var locked := _fury_end > 0.0 and _clock < _fury_end + Cast.R.BERSERK_RECOVERY * Cast.R.DT
	if shot and not next and not locked:
		next = "shoot"
	var info := {"hero":hero}
	if next:
		_elapsed = 0
		_tip = next
		_tip_end = _clock + 1.25
		if hero == "knight" and next == "ult":
			_fury_end = _clock + Cast.R.BERSERK_DURATION * Cast.R.DT
		queue_redraw()
		if next == "jump":
			_jump_duration = .42
	elif _anim == "jump" and _elapsed < _jump_duration:
		if teaching and not jump_held and _elapsed < .17:
			_jump_duration = minf(_jump_duration, .25 + _elapsed)
		next = "jump"
	elif _anim in ["dash", "melee", "ult", "shoot"] and Cast._elapsed(info, _anim, _elapsed) < 1.0:
		next = _anim
	else:
		if drawing and not locked:
			next = "aim"
		elif teaching and move.y > 0:
			next = "crouch"
		else:
			next = "run" if move.x else "idle"
	if next != _anim:
		_anim = next
		_elapsed = 0
		queue_redraw()
	if _elapsed == 0 or _anim in ["aim", "idle", "run", "jump"]:
		if _anim in ["dash", "run"] and move != Vector2.ZERO:
			_aim = move.normalized()
		elif aim != Vector2.ZERO:
			_aim = aim
	if _elapsed > 0 and _clock - _last_frame < 1.0 / (60.0 if teaching else 30.0):
		return
	_last_frame = _clock
	var t := _elapsed if teaching or _prefs.motion else 0.0
	var lift := sin(PI * t / _jump_duration) * 36.0 * (_jump_duration / .42) if _anim == "jump" else 0.0
	# Whole sprite pixels keep the enlarged preview sharp.
	lift = roundf(lift / PX) * PX
	var pos := Vector2(800, 450 - Cast.R.HALF.y - lift)
	var actor := {"id":3, "hero":hero, "action":_anim, "anim":t,
			"berserk":maxf(0.0, _fury_end - _clock), "berserk_armor":1,
			"pos":pos, "half":Cast.R.HALF, "alive":true, "grounded":true,
			"facing":-1 if _aim.x < 0 else 1, "invuln":0.0, "aim":_aim, "vel":_aim * 360.0}
	_preview.present({"phase":"preview", "fighters":[actor], "echoes":[]}, _clock if _prefs.motion else 0.0)


static func _sector(dir: Vector2) -> int:
	return posmod(roundi(dir.angle() / (PI * .25)), 8)


func _draw() -> void:
	px_space()
	if _keyboard != null:
		_draw_lesson(null)
		return
	if not probes.has(active):
		box(Rect2(90, 93, 300, 87), PANEL, EDGE, 2)
		divider(240, 106, 68)
		write("Nenhum controle conectado", 240, 133, PALE, 2, CENTER)
		write("Conecte um controle por USB ou Bluetooth.", 240, 150, TEXT, 1, CENTER)
		write("Se ele não aparecer, reabra o jogo com o controle ligado.", 240, 163, MUTED, 1, CENTER)
		return
	if teaching:
		_draw_lesson(probes[active])
		return
	_tabs()
	box(Rect2(23, 79, 254, 146), PANEL, EDGE)
	box(Rect2(283, 79, 174, 146), PANEL, EDGE)
	var probe: Probe = probes[active]
	var pad := probe.pad
	var aim := pad.aim()
	if _anim == "shoot":
		aim = _aim
	_stick(Vector2(71, 136), "Movimento", "left", pad.left, pad.movement(), HINT, {})
	_stick(Vector2(229, 136), "Mira", "right", pad.right, aim, GOLD, probe.sectors)
	_stage()
	_progress(probe)
	_buttons(probe)
	var key := PadStyle.label("select", family)
	if _prefs.rumble:
		var width := hints([["select", key + "   ·   Testar vibração"]], 23, 246, family, LEFT)
		if _feedback:
			write(_feedback, 31 + width, 246, GOLD)
	else:
		pad_glyph("select", Vector2(29, 242), family, .65)
		write(key + "   ·   Vibração desligada em Opções", 39, 246, GOLD if _feedback else MUTED)


func _draw_lesson(probe: Probe) -> void:
	var opts := _preview.dev_opts
	var color: Color = DevMode.isa_tint(opts) if hero == "isa" else HERO[hero][3]
	var step := _tip if _clock < _tip_end and _anim == "idle" else _anim
	var captions := {
		"idle": "Mexa o analógico ou aperte um botão.",
		"run": "Use o analógico direito para mirar sem mudar a corrida.",
		"jump": "Segure para subir mais. Solte para encurtar o pulo.",
		"aim": "Escolha uma das oito direções. Solte para disparar.",
		"crouch": "Dois toques para baixo: desça pela plataforma fina.",
		"shoot": "Recupere as flechas que ficaram no cenário.",
		"dash": "Escolha uma direção. Na arena, a esquiva também captura flechas.",
		"melee": "Use o golpe de perto ou para cortar uma flecha no ar.",
		"ult": HERO[hero][2],
	}
	if _keyboard != null:
		captions.idle = "Use as teclas do jogador 1 para experimentar cada ação."
		captions.run = "Use WASD para escolher a direção." if _prefs.layout == "classic" else "Aponte com o mouse a partir do seu arqueiro."
	if _fury_end > 0 and _clock < _fury_end + Cast.R.BERSERK_RECOVERY * Cast.R.DT:
		captions[step] = HERO.knight[2] if _clock < _fury_end else "Recuperação da Fúria. O disparo volta em um segundo."
	var label: String = HERO[hero][1] if step == "ult" else ANIMS[step]
	# Keep both captions outside the compass, clear of the shield and the eight markers.
	const RADIUS := 58
	var center := LESSON_CENTER
	disc(center, RADIUS + 2, Color(DARK, .58))
	ring(center, RADIUS, Color(color, .4))
	ring(center, RADIUS - 3, Color(color, .15))
	for i in 8:
		var dir := Vector2.from_angle(i * PI / 4)
		var on := _aim.dot(dir) > .98 and step in ["aim", "shoot", "dash"]
		gem((center + dir * RADIUS).round(), 4 if on else 2, GOLD if on else color)
	fill(94, 169, 69, 1, Color(color, .75))
	write(visual_label(hero, opts), center.x, 67, color, 1, CENTER, INK)
	write(label, center.x, 210, PALE, 1, CENTER, INK)
	fill(23, 216, 434, 1, EDGE)
	write(captions[step], 240, 233, HINT, 1, CENTER)
	if _keyboard != null:
		_draw_keys()
		return
	var pad := probe.pad
	var dpad := pad.direction() != Vector2.ZERO
	var rows := {
		"move": [["left", not dpad and pad.movement() != Vector2.ZERO], ["dpad", dpad]],
		"aim": [["right", pad.independent_aim()]],
		"jump": [], "shoot": [], "melee": [], "ult": [], "dash": [],
	}
	var labels := {"move":"Andar e mirar", "aim":"Mira independente", "jump":"Pular",
		"shoot":"Mirar e soltar para atirar", "melee":"Golpe", "ult":HERO[hero][1], "dash":"Esquiva"}
	# Group by binding, not position: the trigger layout also duplicates jump, shot and power.
	for i in BUTTONS.size():
		var code: int = BUTTONS[i]
		rows[pad.action_for(code)].append([ICONS[i], pad.sources.has(code)])
	var row := 0
	for action: String in rows:
		var keys: Array = rows[action]
		var on := keys.any(func(key): return key[1])
		var y := _lesson_row(labels[action], row, 21, on)
		for i in keys.size():
			var at := Vector2(442 - 30 * (keys.size() - i - 1), y)
			if i > 0:
				write("/", at.x - 15, y + 4, MUTED, 1, CENTER)
			var icon: String = keys[i][0]
			if keys[i][1]:
				# A distinct gold rim for every pressed source, even simultaneous dodges.
				if icon in SHOULDERS:
					fill(at.x - 10, y - 7, 20, 14, GOLD)
				else:
					draw_circle(at, 8, GOLD)
			pad_glyph(icon, at, family)
		row += 1


func _lesson_row(action: String, row: int, spacing: int, on: bool) -> int:
	var y := 72 + row * spacing
	if row > 0:
		fill(216, y - floori(spacing * .5), 241, 1, Color(EDGE, .28))
	if on:
		gem(Vector2(221, y), 3, GOLD)
	write(action, 231, y + 4, GOLD if on else TEXT, 1, LEFT, CLEAR, INK)
	return y


func _draw_keys() -> void:
	var platform: bool = _prefs.layout == "platform"
	var classic: bool = _prefs.layout == "classic"
	var rows := [
		["run", "A / D" if platform else "WASD", "Mover"],
		["crouch", "S", "Agachar"],
		["jump", "W" if platform else "Espaço", "Pular"],
		["aim", "WASD" if classic else "Mouse", "Mirar"],
		["shoot", "Q" if classic else "Q / clique esquerdo", "Solte para atirar"],
		["dash", ("Espaço / " if platform else "") + "Shift esq. / Alt esq.", "Esquivar"],
		["melee", "E" if classic else "E / clique direito", "Golpe"],
		["ult", "R", HERO[hero][1]],
	]
	for i in rows.size():
		var on: bool = rows[i][0] == _anim
		var y := _lesson_row(rows[i][2], i, 18, on)
		write(rows[i][1], 451, y + 4, GOLD if on else HINT, 1, RIGHT, CLEAR, INK)


func ordered_ids() -> Array:
	var ids := []
	for id: int in _seats:
		if _families.has(id):
			ids.append(id)
	for id: int in _families:
		if id not in ids:
			ids.append(id)
	return ids


func _tabs() -> void:
	var ids := ordered_ids()
	var count := mini(ids.size(), 4)
	var offset := clampi(ids.find(active) - 3, 0, ids.size() - count)
	var width := floorf((434.0 - 5 * (count - 1)) / count)
	for i in count:
		var id: int = ids[i + offset]
		var slot := _seats.find(id)
		var selected := id == active
		var rect := Rect2(23 + i * (width + 5), 57, width, 17)
		var title := "P%d" % (slot + 1) if slot >= 0 else "Controle %d" % (_families.keys().find(id) + 1)
		var text := title + "    /    " + str(PadStyle.NAMES[_families[id]])
		box(rect, RAISED if selected else PANEL, GOLD if selected else EDGE, 1, Color(GOLD, .25) if selected else CLEAR)
		gem(rect.position + Vector2(9, 8), 2, GOLD if selected else FINE, not selected)
		write(text, rect.get_center().x + 4, 69, PALE if selected else MUTED, 1, CENTER)


func _stage() -> void:
	write("MIZU", 150, 95, TINT, 1, CENTER)
	var p := Vector2(150, 138)
	disc(p, 33, Color(TINT, .05))
	disc(p, 24, Color(TINT, .05))
	ring(p, 33, Color(TINT, .35))
	gem(p + Vector2(-33, 0), 2, TINT)
	gem(p + Vector2(33, 0), 2, TINT)
	fill(BASE_PX.x - 26, BASE_PX.y, 53, 1, Color(TINT, .56))
	write(ANIMS[_anim], 150, 186, TINT, 1, CENTER)


func _stick(p: Vector2, title: String, key: String, raw: Vector2, dir: Vector2,
		tint: Color, seen: Dictionary) -> void:
	# Glyph and title centred together over the stick.
	var left := p.x - roundf((16 + measure(title)) * .5)
	pad_glyph(key, Vector2(left + 6, 91), family)
	write(title, left + 16, 95, PALE)
	const RADIUS := 25
	disc(p, RADIUS, DARK)
	ring(p, RADIUS, EDGE)
	var dead := roundi(RADIUS * Players.DEAD_ZONE)
	disc(p, dead, Color(EDGE, .18))
	ring(p, dead, EDGE)
	for i in 8:
		var v := Vector2.from_angle(i * PI * .25)
		var on := dir != Vector2.ZERO and i == _sector(dir)
		var color := tint if on else Color(tint, .73) if seen.has(i) else EDGE
		for step in range(dead + 3, RADIUS - 4):
			fill(roundf(p.x + v.x * step), roundf(p.y + v.y * step), 1, 1, tint if on else Color(FINE, .4))
		gem((p + v * (RADIUS + 5)).round(), 2 if on else 1, color)
	var dot := (p + raw.limit_length() * RADIUS).round()
	disc(dot, 4, DARK)
	disc(dot, 3, tint if dir != Vector2.ZERO else MUTED)
	var desc: String = "Centro" if dir == Vector2.ZERO else SECTORS[_sector(dir)]
	write(desc, p.x, 186, tint if dir != Vector2.ZERO else MUTED, 1, CENTER)


func _progress(probe: Probe) -> void:
	fill(33, 195, 235, 1, EDGE)
	write("Direcional", 33, 212, MUTED)
	var codes := [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT]
	const POINTS := [["..#", ".##", "###", ".##", "..#"], ["..#..", ".###.", "#####"],
			["#####", ".###.", "..#.."], ["#..", "##.", "###", "##.", "#.."]]
	for i in 4:
		var on := probe.pad.sources.has(codes[i])
		var p := Vector2(94 + i * 14, 208)
		var tint := HINT if on or probe.dpad.has(codes[i]) else EDGE
		box(Rect2(p - Vector2(6, 6), Vector2(13, 13)), tint if on else DARK, tint)
		var shape: Array = POINTS[i]
		bitmap(shape, p - Vector2(floorf(shape[0].length() * .5), floorf(shape.size() * .5)), DARK if on else tint)
	var count := probe.sectors.size()
	write("Mira", 152, 212, MUTED)
	for i in 8:
		gem(Vector2(181 + i * 7, 208), 2, GOLD if probe.sectors.has(i) else EDGE, not probe.sectors.has(i))
	write("%d / 8" % count, 267, 212, GOLD if count == 8 else TEXT, 1, RIGHT)


func _buttons(probe: Probe) -> void:
	write("Esquema " + str(PadStyle.SCHEMES[_prefs.pad_layout]), 292, 95, PALE)
	var count := probe.tested.size()
	write("%d / 8 botões" % count, 449, 95, HINT if count == 8 else MUTED, 1, RIGHT)
	for i in BUTTONS.size():
		var code: int = BUTTONS[i]
		var on := probe.pad.sources.has(code)
		var seen := probe.tested.has(code)
		var y := 108 + 14 * i
		if on or i % 2 == 0:
			fill(286, y - 6, 168, 13, Color("23564f") if on else Color("87cac710"))
		pad_glyph(ICONS[i], Vector2(299, y), family)
		write(ACTIONS[probe.pad.action_for(code)], 314, y + 4, PALE if on else TEXT)
		if i >= 6:
			var strength: float = probe.pressure[i - 6]
			fill(355, y - 1, 46, 3, EDGE)
			fill(355, y - 1, roundf(46 * strength), 3, HINT if on else GOLD)
			write("%d%%" % roundi(strength * 100), 432, y + 4, TEXT, 1, RIGHT)
		elif on:
			write("Pressionado", 432, y + 4, HINT, 1, RIGHT)
		gem(Vector2(443, y), 3, HINT if seen else EDGE, not seen)
