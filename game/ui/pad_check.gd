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
		"shoot":"Disparo", "melee":"Golpe", "ult":"Fio Lunar", "dash":"Esquiva"}
const SECTORS := ["Direita", "Baixo e direita", "Baixo", "Baixo e esquerda",
		"Esquerda", "Cima e esquerda", "Cima", "Cima e direita"]
const TINT := Color("e5baff")
const BASE := Vector2(500, 535)
const PANEL := Color("071c20f5")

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
	_preview.scale = Vector2.ONE * 1.85
	_preview.position = BASE - Vector2(800, 450) * _preview.scale
	close()


func sync(devices: Dictionary, current: int, seats: Array, prefs: Dictionary) -> void:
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
	_preview.reset()


func blur() -> void:
	_stop_pulse()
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
	if _feedback and _clock >= _feedback_time:
		_feedback = ""
		queue_redraw()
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
			_advance(probe, dt, aim, move, shot)
		pad.edges.clear()


func _advance(probe: Probe, dt: float, aim: Vector2, move: Vector2, shot: bool) -> void:
	var pad := probe.pad
	var next := ""
	_elapsed += dt
	for edge in ["dash", "ult", "melee", "jump"]:
		if pad.edges.has(edge):
			next = edge
			break
	if shot and not next:
		next = "shoot"
	var info := {"hero":"tsuki"}
	if next:
		_elapsed = 0
	elif _anim == "jump" and _elapsed < .42:
		next = "jump"
	elif _anim in ["dash", "melee", "ult", "shoot"] and Cast._elapsed(info, _anim, _elapsed) < 1.0:
		next = _anim
	else:
		next = "aim" if probe.held_shot or pad.independent_aim() else "run" if move.x else "idle"
	if next != _anim:
		_anim = next
		_elapsed = 0
		queue_redraw()
	if _elapsed == 0 or _anim in ["aim", "idle", "run", "jump"]:
		if _anim == "dash" and move != Vector2.ZERO:
			_aim = move.normalized()
		elif aim != Vector2.ZERO:
			_aim = aim
	if _elapsed > 0 and _clock - _last_frame < 1.0 / 30.0:
		return
	_last_frame = _clock
	var t := _elapsed if _prefs.motion else 0.0
	var lift := sin(PI * t / .42) * 36.0 if _anim == "jump" else 0.0
	var pos := Vector2(800, 450 - Cast.R.HALF.y - lift)
	var actor := {"id":3, "hero":"tsuki", "action":_anim, "anim":t,
			"pos":pos, "half":Cast.R.HALF, "alive":true, "grounded":true,
			"facing":-1 if _aim.x < 0 else 1, "invuln":0.0, "aim":_aim, "vel":_aim * 360.0}
	_preview.present({"phase":"preview", "fighters":[actor], "echoes":[]}, _clock if _prefs.motion else 0.0)


static func _sector(dir: Vector2) -> int:
	return posmod(roundi(dir.angle() / (PI * .25)), 8)


func _draw() -> void:
	if not probes.has(active):
		strip(Rect2(300, 310, 1000, 290), PANEL, EDGE)
		ornament(800, 362, 230)
		center_text("Nenhum controle conectado", 800, 437, 36, PALE)
		center_text("Conecte um controle por USB ou Bluetooth.", 800, 493, 25, TEXT, SANS)
		center_text("Se ele não aparecer, reabra o jogo com o controle ligado.", 800, 535, 22, MUTED, SANS)
		return
	_tabs()
	strip(Rect2(76, 265, 848, 479), PANEL, EDGE)
	strip(Rect2(946, 265, 578, 479), PANEL, EDGE)
	var probe: Probe = probes[active]
	var pad := probe.pad
	var aim := pad.aim()
	if _anim == "shoot":
		aim = _aim
	_stick(Vector2(236, 457), "Movimento", "left", pad.left, pad.movement(), HINT, {})
	_stick(Vector2(764, 457), "Mira", "right", pad.right, aim, GOLD, probe.sectors)
	_stage()
	_progress(probe)
	_buttons(probe)
	var key := PadStyle.label("select", family)
	if _prefs.rumble:
		pad_hints([["select", key + "   ·   Testar vibração"]], 78, 815, family, LEFT, 22)
		if _feedback:
			label(_feedback, 555, 815, 22, GOLD, BOLD)
	else:
		pad_icon("select", Vector2(94, 808), family, 16, .65)
		label(key + "   ·   Vibração desligada em Opções", 121, 815, 22, GOLD if _feedback else MUTED)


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
	var width := (1448.0 - 16 * (count - 1)) / count
	for i in count:
		var id: int = ids[i + offset]
		var slot := _seats.find(id)
		var selected := id == active
		var rect := Rect2(76 + i * (width + 16), 188, width, 56)
		var title := "P%d" % (slot + 1) if slot >= 0 else "Controle %d" % (_families.keys().find(id) + 1)
		var text := title + "    /    " + str(PadStyle.NAMES[_families[id]])
		strip(rect, Color("21403c") if selected else PANEL, GOLD if selected else EDGE)
		diamond(rect.position + Vector2(27, 28), 6, GOLD if selected else FINE, not selected)
		center_text(text, rect.get_center().x, 224, 23, PALE if selected else MUTED, BOLD, width - 60)


func _stage() -> void:
	center_text("TSUKI", 500, 317, 23, TINT)
	var p := Vector2(500, 461)
	for i in 8:
		draw_circle(p, 114 - 10 * i, Color(TINT, .024), true, -1, true)
	for i in [0, 1]:
		draw_arc(p, 112, PI * (.12 + i), PI * (.88 + i), 45, Color(TINT, .43), 1.5, true)
		diamond(p + Vector2(112 if i else -112, 0), 5, TINT)
	draw_line(BASE - Vector2(86, 0), BASE + Vector2(86, 0), Color(TINT, .56), 2, true)
	center_text(ANIMS[_anim], 500, 619, 24, TINT)


func _stick(p: Vector2, title: String, key: String, raw: Vector2, dir: Vector2,
		tint: Color, seen: Dictionary) -> void:
	pad_icon(key, Vector2(p.x - 86, 309), family, 17)
	center_text(title, p.x + 14, 317, 24, PALE, BOLD, 160)
	const RADIUS := 88.0
	draw_circle(p, RADIUS, DARK, true, -1, true)
	draw_arc(p, RADIUS, 0, TAU, 72, EDGE, 1.7, true)
	draw_circle(p, RADIUS * Players.DEAD_ZONE, Color(EDGE, .18), true, -1, true)
	draw_arc(p, RADIUS * Players.DEAD_ZONE, 0, TAU, 36, EDGE, 1.4, true)
	for i in 8:
		var v := Vector2.from_angle(i * PI * .25)
		var on := dir != Vector2.ZERO and i == _sector(dir)
		var tip := p + v * 112
		var color := tint if on else Color(tint, .73) if seen.has(i) else EDGE
		draw_line(p + v * 34, tip - v * 23, tint if on else Color(FINE, .32), 3 if on else 1.3, true)
		draw_polyline(PackedVector2Array([tip - v.rotated(.68) * 13, tip, tip - v.rotated(-.68) * 13]),
				color, 5.0 if on else 2.5, true)
	var dot := p + raw.limit_length() * RADIUS
	draw_circle(dot, 12, DARK, true, -1, true)
	draw_circle(dot, 9, tint if dir != Vector2.ZERO else MUTED, true, -1, true)
	var desc: String = "Centro" if dir == Vector2.ZERO else SECTORS[_sector(dir)]
	center_text(desc, p.x, 619, 23, tint if dir != Vector2.ZERO else MUTED, BOLD, 238)


func _progress(probe: Probe) -> void:
	draw_line(Vector2(108, 648), Vector2(892, 648), EDGE)
	label("Direcional", 111, 704, 22, MUTED, BOLD)
	var codes := [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT]
	for i in 4:
		var on := probe.pad.sources.has(codes[i])
		var dir: Vector2 = [Vector2.LEFT, Vector2.UP, Vector2.DOWN, Vector2.RIGHT][i]
		var p := Vector2(263 + i * 46, 696)
		var tint := HINT if on or probe.dpad.has(codes[i]) else EDGE
		strip(Rect2(p - Vector2(18, 18), Vector2(36, 36)), tint if on else DARK, tint, 5)
		var tip := p + dir * 6
		draw_polyline(PackedVector2Array([tip - dir.rotated(.72) * 12, tip, tip - dir.rotated(-.72) * 12]),
				DARK if on else tint, 3, true)
	var count := probe.sectors.size()
	label("Mira", 517, 704, 22, MUTED, BOLD)
	for i in 8:
		diamond(Vector2(601 + i * 26, 696), 7, GOLD if probe.sectors.has(i) else EDGE, not probe.sectors.has(i))
	label("%d / 8" % count, 810, 704, 22, GOLD if count == 8 else TEXT, BOLD, 72, RIGHT)


func _buttons(probe: Probe) -> void:
	label("Esquema " + str(PadStyle.SCHEMES[_prefs.pad_layout]), 978, 317, 24, PALE, BOLD)
	var count := probe.tested.size()
	label("%d / 8 botões" % count, 1285, 317, 21, HINT if count == 8 else MUTED, BOLD, 204, RIGHT)
	for i in BUTTONS.size():
		var code: int = BUTTONS[i]
		var on := probe.pad.sources.has(code)
		var seen := probe.tested.has(code)
		var y := 362 + 47 * i
		if on or i % 2 == 0:
			draw_rect(Rect2(958, y - 22, 554, 44), Color("23564f") if on else Color("87cac710"))
		pad_icon(ICONS[i], Vector2(1007, y), family, 16)
		label(ACTIONS[probe.pad.action_for(code)], 1056, y + 8, 22, PALE if on else TEXT, BOLD)
		if i >= 6:
			var strength: float = probe.pressure[i - 6]
			draw_rect(Rect2(1197, y - 4, 152, 8), EDGE)
			draw_rect(Rect2(1197, y - 4, 152 * strength, 8), HINT if on else GOLD)
			label("%d%%" % roundi(strength * 100), 1360, y + 7, 20, TEXT, BOLD, 73, RIGHT)
		elif on:
			label("Pressionado", 1223, y + 7, 19, HINT, SANS, 210, RIGHT)
		diamond(Vector2(1478, y), 7, HINT if seen else EDGE, not seen)
