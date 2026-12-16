extends RefCounted

# Physical positions keep the two halves of the keyboard independent. Negative
# modifier codes track each right-hand key independently of the global flags.
const P1 := {
	KEY_A: "left", KEY_D: "right", KEY_W: "up", KEY_S: "down",
	KEY_SPACE: "jump", KEY_Q: "shoot", KEY_E: "melee", KEY_R: "ult",
	KEY_SHIFT: "dash", KEY_ALT: "dash",
}
const P2 := {
	KEY_J: "left", KEY_L: "right", KEY_I: "up", KEY_K: "down",
	KEY_ENTER: "jump", KEY_KP_ENTER: "jump", -KEY_CTRL: "shoot", -KEY_ALT: "melee",
	KEY_P: "ult", -KEY_SHIFT: "dash", KEY_M: "dash",
}
const PLATFORM := {KEY_W: "jump", KEY_SPACE: "dash"}
const MOUSE := {MOUSE_BUTTON_LEFT: "shoot", MOUSE_BUTTON_RIGHT: "melee"}
const PAD := {
	JOY_BUTTON_DPAD_LEFT: "left", JOY_BUTTON_DPAD_RIGHT: "right",
	JOY_BUTTON_DPAD_UP: "up", JOY_BUTTON_DPAD_DOWN: "down",
	JOY_BUTTON_A: "jump", JOY_BUTTON_X: "shoot", JOY_BUTTON_B: "melee",
	JOY_BUTTON_Y: "ult", JOY_BUTTON_LEFT_SHOULDER: "dash", JOY_BUTTON_RIGHT_SHOULDER: "dash",
}
const DEAD_ZONE := 0.32

# Edges survive a down/up pair between physics ticks. Several physical buttons
# may hold the same action, e.g. Q and the left mouse button.
class Buttons:
	var sources: Dictionary = {}
	var held: Dictionary = {}
	var edges: Dictionary = {}
	var dash_peak := 0

	func update(code: int, action: String, pressed: bool) -> void:
		if sources.has(code) == pressed:
			return
		if pressed:
			sources[code] = action
			held[action] = true
			edges[action] = true
			if action == "dash":
				dash_peak = maxi(dash_peak, sources.values().count("dash"))
		else:
			sources.erase(code)
			if not sources.values().has(action):
				held.erase(action)

	func direction() -> Vector2:
		return Vector2(int(held.has("right")) - int(held.has("left")),
				int(held.has("down")) - int(held.has("up")))


class Gamepad extends Buttons:
	var left := Vector2.ZERO
	var right := Vector2.ZERO
	var _walk := Vector2.ZERO
	var _look := Vector2.ZERO
	var _shot := Vector2.ZERO
	var _draw_aim := Vector2.ZERO
	var _draw_source := 0
	var _dash := Vector2.ZERO
	var _strike := Vector2.ZERO
	var triggers := false

	# One radial dead zone per stick. Latch the sector through a narrow band at
	# its edges so noise at 22.5 degrees cannot keep flipping the reticle.
	static func sector(value: Vector2, last: Vector2) -> Vector2:
		var radius := DEAD_ZONE if last == Vector2.ZERO else 0.22
		if value.length_squared() < radius * radius:
			return Vector2.ZERO
		if last != Vector2.ZERO and absf(last.angle_to(value)) <= PI / 8.0 + 0.055:
			return last
		return Vector2.from_angle(snappedf(value.angle(), PI / 4.0)).round()

	func motion(axis: int, value: float) -> void:
		match axis:
			JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y:
				left[0 if axis == JOY_AXIS_LEFT_X else 1] = value
				_walk = sector(left, _walk)
			JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y:
				right[0 if axis == JOY_AXIS_RIGHT_X else 1] = value
				_look = sector(right, _look)
			JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT:
				var code := JOY_BUTTON_MAX + axis
				_button(code, action_for(code), value >= (0.15 if sources.has(code) else 0.25))

	func action_for(code: int) -> String:
		if code == JOY_BUTTON_MAX + JOY_AXIS_TRIGGER_LEFT:
			return "jump" if triggers else "dash"
		if code == JOY_BUTTON_MAX + JOY_AXIS_TRIGGER_RIGHT:
			return "shoot" if triggers else "dash"
		return "ult" if triggers and code == JOY_BUTTON_RIGHT_SHOULDER else PAD[code]

	func button(code: int, pressed: bool) -> void:
		if PAD.has(code):
			_button(code, action_for(code), pressed)

	func _button(code: int, action: String, pressed: bool) -> void:
		if sources.has(code) == pressed:
			return
		if action == "shoot" and pressed and not held.has(action):
			_remember_draw()
		update(code, action, pressed)
		if action == "shoot" and not held.has(action):
			# The right stick may centre before the button-up arrives. Do
			# not substitute the direction of a strafe for the reticle.
			_shot = _draw_aim if _aim_source() < _draw_source else aim()
		elif pressed and action in ["ult", "melee"]:
			_strike = aim()
		elif pressed and action == "dash":
			_dash = movement()
			if _dash == Vector2.ZERO:
				_dash = _look

	func movement() -> Vector2:
		var dpad := direction()
		return dpad if dpad != Vector2.ZERO else _walk

	func aim() -> Vector2:
		return _look if _look != Vector2.ZERO else movement()

	func _aim_source() -> int:
		if _look != Vector2.ZERO:
			return 3
		if direction() != Vector2.ZERO:
			return 2
		return 1 if _walk != Vector2.ZERO else 0

	func _remember_draw() -> void:
		_draw_aim = aim()
		_draw_source = _aim_source()

	func take_aim() -> Vector2:
		var dir := aim()
		if held.has("shoot"):
			_remember_draw()
		if _strike != Vector2.ZERO:
			dir = _strike
		elif _shot != Vector2.ZERO and not held.has("shoot"):
			dir = _shot
			# A diagonal reset can span two axis events with button-up
			# between them. Only restore a component that just disappeared.
			if _aim_source() < _draw_source and _draw_aim.length_squared() == 2.0 \
					and _shot.length_squared() == 1.0 and _shot.dot(_draw_aim) > 0:
				dir = _draw_aim
		_shot = Vector2.ZERO
		_strike = Vector2.ZERO
		return dir.normalized()

	func take_move() -> Vector2:
		var dir := _dash if _dash != Vector2.ZERO else movement()
		_dash = Vector2.ZERO
		return dir

	func independent_aim() -> bool:
		return _look != Vector2.ZERO


class Seat:
	var keys := Buttons.new()
	var pad := Gamepad.new()
	var cancel := false


signal devices_changed(pads: Array)

var _seats: Array[Seat] = []
var _devices: Array = []
var _layout := "classic"
var _pad_layout := "classic"
var _pads_only := false
var _vacant: Array[int] = []
var _last_lost := -1
# With a controller on P1 the keyboard keeps working, and the mouse takes over
# the aim while it was the last thing moved. A button or stick on that
# controller hands the aim back to it.
var _mouse_active := true


func _init() -> void:
	Input.joy_connection_changed.connect(_on_pad_changed)


# When gamepads are scarce, P1 and P2 can share a keyboard. Otherwise all
# gamepads follow Godot/SDL device order, including Steam Input virtual pads.
static func distribution(count: int, devices: Array = Input.get_connected_joypads(),
		primary := -1, pads_only := false) -> Dictionary:
	count = clampi(count, 0, 4)
	var pads: Array = []
	var order := devices.duplicate()
	if primary >= 0 and order.has(primary):
		order.erase(primary)
		order.push_front(primary)
	var first := 0 if pads_only else clampi(count - order.size(), 0, 2)
	for slot in count:
		var index := slot - first
		pads.append(order[index] if index >= 0 and index < order.size() else -1)
	# When one keyboard seat is needed, keep the person who opened the
	# game with their controller on P1. P2 can use the second keyboard layout.
	if first == 1 and pads.size() > 1 and primary >= 0 and primary in order:
		pads[0] = pads[1]
		pads[1] = -1
	return _describe(pads, pads_only)


static func _describe(pads: Array, pads_only := false) -> Dictionary:
	var keyboard := PackedStringArray()
	var gamepads := PackedStringArray()
	var missing := 0
	for slot in pads.size():
		if pads[slot] >= 0:
			gamepads.append("P%d" % (slot + 1))
		elif slot < 2 and not pads_only:
			keyboard.append("P%d" % (slot + 1))
		else:
			missing += 1
	var parts := PackedStringArray()
	if not keyboard.is_empty():
		parts.append("/".join(keyboard) + " no teclado")
	if not gamepads.is_empty():
		parts.append("/".join(gamepads) + (" no controle" if gamepads.size() == 1 else " nos controles"))
	if missing:
		parts.append("falta 1 controle" if missing == 1 else "faltam %d controles" % missing)
	return {"pads": pads, "missing": missing, "text": " · ".join(parts)}


func current_distribution() -> Dictionary:
	return _describe(_devices.duplicate(), _pads_only)


static func slot_for_pad(pads: Array, device_id: int) -> int:
	return pads.find(device_id) if device_id >= 0 else -1


func pad_slot(device_id: int) -> int:
	return slot_for_pad(_devices, device_id)


func set_layout(layout: String, pad_layout := "classic") -> void:
	_layout = layout
	_pad_layout = pad_layout
	reset()


func setup(count: int, layout: String, primary := -1, pads_only := false, pad_layout := "classic",
		devices: Array = Input.get_connected_joypads(), explicit_pads: Array = []) -> void:
	_layout = layout
	_pad_layout = pad_layout
	_pads_only = pads_only
	if not explicit_pads.is_empty() and explicit_pads.size() == count:
		var resolved: Array = []
		for id in explicit_pads:
			resolved.append(id if (id >= 0 and id in devices) else -1)
		_devices = resolved
	else:
		_devices = distribution(count, devices, primary, pads_only).pads
	_vacant.clear()
	_last_lost = -1
	_mouse_active = true
	_seats.clear()
	for slot in _devices.size():
		_seats.append(Seat.new())
		_seats[slot].pad.triggers = _pad_layout == "triggers"


func uses_mouse() -> bool:
	return _mouse_layout() and (_devices[0] == -1 or _mouse_active)


func _mouse_layout() -> bool:
	return not _pads_only and _layout != "classic" and not _devices.is_empty()


## Who aims for P1 when a match starts: the mouse, unless the menus were being
## used with a controller.
func set_mouse_active(active: bool) -> void:
	_mouse_active = active


func lost_slot() -> int:
	return _last_lost


func _on_pad_changed(_id: int, _connected: bool) -> void:
	sync_devices(Input.get_connected_joypads())


func sync_devices(devices: Array = Input.get_connected_joypads()) -> bool:
	var before := _devices.duplicate()
	var lost := -1
	# Never move a live controller to a different fighter during a match.
	for slot in _devices.size():
		if _devices[slot] != -1 and not devices.has(_devices[slot]):
			lost = slot
			_vacant.append(slot)
			_seats[slot].pad = Gamepad.new()
			_seats[slot].cancel = true
			_devices[slot] = -1
	for device in devices:
		if _devices.has(device):
			continue
		var order := [0, 1, 2, 3] if _pads_only else [2, 3, 1, 0]
		for slot in _vacant + order:
			if slot < _devices.size() and _devices[slot] == -1:
				_devices[slot] = device
				_vacant.erase(slot)
				var seat := _seats[slot]
				seat.keys = Buttons.new()
				seat.pad = Gamepad.new()
				seat.pad.triggers = _pad_layout == "triggers"
				seat.cancel = true
				break
	if _devices != before:
		_last_lost = lost
		devices_changed.emit(_devices.duplicate())
		return true
	return false


func _sync_devices(devices: Array) -> void:
	sync_devices(devices)


func reset() -> void:
	for seat in _seats:
		seat.keys = Buttons.new()
		seat.pad = Gamepad.new()
		seat.pad.triggers = _pad_layout == "triggers"
		seat.cancel = true


func handle_event(event: InputEvent) -> void:
	if _seats.is_empty():
		return
	if event is InputEventKey:
		if _pads_only or event.echo:
			return
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		if event.location == KEY_LOCATION_RIGHT and key in [KEY_SHIFT, KEY_ALT, KEY_CTRL]:
			key = -key
		elif key == KEY_CTRL and event.location == KEY_LOCATION_UNSPECIFIED:
			# Some keyboard backends omit location. Only P2 binds Ctrl.
			key = -KEY_CTRL
		if P1.has(key):
			var action: String = PLATFORM.get(key, P1[key]) if _layout == "platform" else P1[key]
			_seats[0].keys.update(key, action, event.pressed)
		elif _seats.size() > 1 and P2.has(key):
			_seats[1].keys.update(key, P2[key], event.pressed)
	elif event is InputEventMouseMotion:
		# A deliberate move, not a bumped desk, brings the cursor back.
		if _mouse_layout() and event.relative.length_squared() >= 16.0:
			_mouse_active = true
	elif event is InputEventMouseButton and uses_mouse():
		if MOUSE.has(event.button_index):
			_seats[0].keys.update(-event.button_index, MOUSE[event.button_index], event.pressed)
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		var slot := pad_slot(event.device)
		if slot < 0:
			return
		if slot == 0 and (event.pressed if event is InputEventJoypadButton else absf(event.axis_value) >= .35):
			_mouse_active = false
		var pad := _seats[slot].pad
		if event is InputEventJoypadButton:
			pad.button(event.button_index, event.pressed)
		elif event is InputEventJoypadMotion:
			pad.motion(event.axis, event.axis_value)


func sample(fighters: Array, mouse: Vector2) -> Array:
	var inputs: Array = []
	for slot in _seats.size():
		var seat := _seats[slot]
		var keys := seat.keys
		var pad := seat.pad
		var move := pad.take_move()
		var aim := pad.take_aim()
		var mouse_aim := slot == 0 and uses_mouse()
		if mouse_aim and not fighters.is_empty() and mouse.is_finite():
			var origin: Vector2 = fighters[0].get("pos", mouse)
			# The cursor picks the nearest of the same eight lanes as a stick. Arrows
			# then bend slightly toward rivals in flight, so no finer angles exist.
			if origin.distance_squared_to(mouse) > 16.0:
				var lane := snappedf(origin.direction_to(mouse).angle(), PI / 4.0)
				aim = Vector2.from_angle(lane).round().normalized()
		if move == Vector2.ZERO:
			move = keys.direction()
		var frame := {"move": move, "aim": aim, "crouch": move.y > 0, "directional": true,
				"plant": _devices[slot] >= 0 and not mouse_aim and not pad.independent_aim()}
		for action in ["jump", "shoot", "melee", "ult", "dash"]:
			frame[action] = keys.edges.has(action) or pad.edges.has(action)
		# Dodge buttons held together stretch the dodge (Rules.DASH_EXTRA);
		# holding any of them at the end stalls it (Rules.DASH_STALL).
		var dodges: int = maxi(keys.sources.values().count("dash"), keys.dash_peak) \
				+ maxi(pad.sources.values().count("dash"), pad.dash_peak)
		for n in [2, 3, 4]:
			frame["dash_%d" % n] = dodges >= n
		frame["dash_held"] = keys.held.has("dash") or pad.held.has("dash")
		frame["jump_held"] = keys.held.has("jump") or pad.held.has("jump")
		frame["shoot_held"] = keys.held.has("shoot") or pad.held.has("shoot")
		frame["cancel"] = seat.cancel and not frame.shoot and not frame.shoot_held
		inputs.append(frame)
		keys.edges.clear()
		pad.edges.clear()
		keys.dash_peak = 0
		pad.dash_peak = 0
		seat.cancel = false
	return inputs


const RUMBLE := {
	"shoot": [.16, .05, .046], "dash": [.31, .08, .073], "boost": [.38, .18, .082],
	"catch": [.68, .28, .096], "ult": [.25, .46, .125], "kill": [.4, .64, .14],
	"melee": [.28, .16, .065],
}


func feedback(events: Array, local_id: int) -> void:
	for e: Dictionary in events:
		if not RUMBLE.has(e.type):
			continue
		var actor: int = e.target if e.type == "kill" else e.actor
		if actor < 0 or (local_id >= 0 and local_id != actor):
			continue
		var seat := 0 if local_id >= 0 else actor
		if seat < _devices.size() and _devices[seat] >= 0 and _devices[seat] in Input.get_connected_joypads():
			var spec: Array = RUMBLE[e.type]
			Input.start_joy_vibration(_devices[seat], spec[0], spec[1], spec[2])


func stop_rumble() -> void:
	for id: int in _devices:
		if id >= 0 and Input.get_connected_joypads().has(id):
			Input.stop_joy_vibration(id)
