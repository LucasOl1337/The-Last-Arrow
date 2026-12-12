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

	func update(code: int, action: String, pressed: bool) -> void:
		if sources.has(code) == pressed:
			return
		if pressed:
			sources[code] = action
			held[action] = true
			edges[action] = true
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

	func motion(axis: int, value: float) -> void:
		match axis:
			JOY_AXIS_LEFT_X: left.x = value
			JOY_AXIS_LEFT_Y: left.y = value
			JOY_AXIS_RIGHT_X: right.x = value
			JOY_AXIS_RIGHT_Y: right.y = value
			JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT:
				# Hysteresis prevents a noisy trigger from producing extra dashes.
				var code := JOY_BUTTON_MAX + axis
				update(code, "dash", value >= (0.35 if sources.has(code) else 0.6))

	func movement() -> Vector2:
		var dpad := direction()
		if dpad != Vector2.ZERO or left.length_squared() < DEAD_ZONE * DEAD_ZONE:
			return dpad
		return Vector2.from_angle(snappedf(left.angle(), PI / 4.0)).round()

	func aim() -> Vector2:
		return right.normalized() if right.length_squared() >= DEAD_ZONE * DEAD_ZONE else Vector2.ZERO


class Seat:
	var keys := Buttons.new()
	var pad := Gamepad.new()
	var cancel := false


var _seats: Array[Seat] = []
var _devices: Array = []
var _layout := "mouse"
var _mouse_active := true


func _init() -> void:
	Input.joy_connection_changed.connect(_on_pad_changed)


# When gamepads are scarce, P1 and P2 can share a keyboard. Otherwise all
# gamepads follow Godot/SDL device order, including Steam Input virtual pads.
static func distribution(count: int, devices: Array = Input.get_connected_joypads()) -> Dictionary:
	count = clampi(count, 0, 4)
	var pads: Array = []
	var first := clampi(count - devices.size(), 0, 2)
	for slot in count:
		var index := slot - first
		pads.append(devices[index] if index >= 0 and index < devices.size() else -1)
	return _describe(pads)


static func _describe(pads: Array) -> Dictionary:
	var keyboard := PackedStringArray()
	var gamepads := PackedStringArray()
	var missing := 0
	for slot in pads.size():
		if pads[slot] >= 0:
			gamepads.append("P%d" % (slot + 1))
		elif slot < 2:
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
	return _describe(_devices.duplicate())


func pad_slot(device_id: int) -> int:
	return _devices.find(device_id) if device_id >= 0 else -1


func set_layout(layout: String) -> void:
	_layout = layout
	reset()


func setup(count: int, layout: String) -> void:
	_layout = layout
	_devices = distribution(count).pads
	_seats.clear()
	for slot in _devices.size():
		_seats.append(Seat.new())
	_mouse_active = true


func _on_pad_changed(_id: int, _connected: bool) -> void:
	_sync_devices(Input.get_connected_joypads())


func _sync_devices(devices: Array) -> void:
	# Never move a live controller to a different fighter during a match.
	for slot in _devices.size():
		if _devices[slot] != -1 and not devices.has(_devices[slot]):
			if slot == 0:
				_mouse_active = true
			_seats[slot].pad = Gamepad.new()
			_seats[slot].cancel = true
			_devices[slot] = -1
	for device in devices:
		if _devices.has(device):
			continue
		for slot in [2, 3, 1, 0]:
			if slot < _devices.size() and _devices[slot] == -1:
				_devices[slot] = device
				break


func reset() -> void:
	for seat in _seats:
		seat.keys = Buttons.new()
		seat.pad = Gamepad.new()
		seat.cancel = true


func handle_event(event: InputEvent) -> void:
	if _seats.is_empty():
		return
	if event is InputEventKey:
		if event.echo:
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
	elif event is InputEventMouseMotion and _layout != "classic":
		if event.relative.length_squared() > 0.0:
			_mouse_active = true
	elif event is InputEventMouseButton and _layout != "classic":
		if MOUSE.has(event.button_index):
			if event.pressed:
				_mouse_active = true
			_seats[0].keys.update(-event.button_index, MOUSE[event.button_index], event.pressed)
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		var slot := pad_slot(event.device)
		if slot < 0:
			return
		var pad := _seats[slot].pad
		if event is InputEventJoypadButton and PAD.has(event.button_index):
			pad.update(event.button_index, PAD[event.button_index], event.pressed)
		elif event is InputEventJoypadMotion:
			pad.motion(event.axis, event.axis_value)


func sample(fighters: Array, mouse: Vector2) -> Array:
	var inputs: Array = []
	for slot in _seats.size():
		var seat := _seats[slot]
		var keys := seat.keys
		var pad := seat.pad
		var move := pad.movement()
		var aim := pad.aim()
		if slot == 0 and _layout != "classic":
			if move != Vector2.ZERO or aim != Vector2.ZERO or not pad.edges.is_empty() or not pad.held.is_empty():
				_mouse_active = false
			if _mouse_active and not fighters.is_empty() and mouse.is_finite():
				var origin: Vector2 = fighters[0].get("pos", mouse)
				if origin.distance_squared_to(mouse) > 16.0:
					aim = origin.direction_to(mouse)
		if move == Vector2.ZERO:
			move = keys.direction()
		var frame := {"move": move, "aim": aim, "crouch": move.y > 0}
		for action in ["jump", "shoot", "melee", "ult", "dash"]:
			frame[action] = keys.edges.has(action) or pad.edges.has(action)
		frame["jump_held"] = keys.held.has("jump") or pad.held.has("jump")
		frame["shoot_held"] = keys.held.has("shoot") or pad.held.has("shoot")
		frame["cancel"] = seat.cancel and not frame.shoot and not frame.shoot_held
		inputs.append(frame)
		keys.edges.clear()
		pad.edges.clear()
		seat.cancel = false
	return inputs
