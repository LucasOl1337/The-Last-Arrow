extends SceneTree

## Development-only process. One command per length-prefixed UTF-8 JSON message.
## A slow policy blocks this isolated simulation, never the interactive client.
const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const MAX_BYTES := 16384
const EDGES := ["jump", "dash", "shoot", "melee", "ult"]
var sim := Arena.new()


func _initialize() -> void:
	if DisplayServer.get_name() != "headless" or OS.get_stdin_type() != OS.STD_HANDLE_PIPE:
		printerr("Use tools/lab.py para executar a arena com entrada por pipe.")
		quit(2)
		return
	while true:
		var header := OS.read_buffer_from_stdin(4)
		if header.is_empty():
			break
		if header.size() != 4:
			quit(2)
			return
		var size := header.decode_u32(0)
		if size < 2 or size > MAX_BYTES:
			quit(2)
			return
		var data := OS.read_buffer_from_stdin(size)
		if data.size() != size:
			quit(2)
			return
		var payload: Variant = JSON.parse_string(data.get_string_from_utf8())
		var response := _dispatch(payload)
		response["version"] = 1
		print("TLA1 ", JSON.stringify(response))
	quit()


func _integer(n: Variant, low: int, high: int) -> bool:
	return (n is int or n is float) and n >= low and n <= high and int(n) == n


func _dispatch(req: Variant) -> Dictionary:
	if not req is Dictionary:
		return {"error":"objeto JSON esperado"}
	match req.get("op"):
		"start":
			var cfg: Variant = req.get("config", {})
			if not cfg is Dictionary:
				return {"error":"configuração inválida"}
			var agents: Variant = cfg.get("agents", 1)
			var bots: Variant = cfg.get("bots", 1)
			var seed_value: Variant = cfg.get("seed", 42)
			var roster: Variant = cfg.get("characters", Arena.DEFAULT_ROSTER)
			var rules: Variant = cfg.get("mode", "versus")
			var map_id: Variant = cfg.get("map", "moss")
			var difficulty: Variant = cfg.get("difficulty", "normal")
			var target: Variant = cfg.get("target", 3)
			if not _integer(agents, 0, 4) or not _integer(bots, 0, 4) or agents + bots < 2 or agents + bots > 4:
				return {"error":"use de 2 a 4 participantes"}
			if not _integer(seed_value, 0, 0xffffffff) or not _integer(target, 3, 7) or int(target) not in [3, 5, 7]:
				return {"error":"semente ou meta inválida"}
			if rules not in ["versus", "last", "headhunter"] or not Maps.LAYOUTS.has(map_id) \
					or difficulty not in ["easy", "normal", "hard"]:
				return {"error":"regras inválidas"}
			if not roster is Array or roster.size() > 4 or roster.any(func(id): return not Arena.HEROES.has(id)):
				return {"error":"personagem inválido"}
			sim.setup({"humans":int(agents), "bots":int(bots), "characters":roster, "seed":int(seed_value),
					"mode":rules, "map":map_id, "difficulty":difficulty, "target":int(target)})
			return {"state":_json(sim.state), "events":[]}
		"step":
			if sim.state.is_empty():
				return {"error":"use start primeiro"}
			var count: Variant = req.get("ticks", 1)
			var frames: Variant = req.get("frames", [])
			if not _integer(count, 1, 120) or not frames is Array or frames.size() > 4:
				return {"error":"esperados 1 a 120 passos e no máximo quatro entradas"}
			var inputs := []
			for i in frames.size():
				if not frames[i] is Dictionary or i >= sim.state.fighters.size() or not sim.state.fighters[i].human:
					return {"error":"slot inválido"}
				var input := _legacy(frames[i])
				if input.is_empty():
					return {"error":"comando inválido"}
				inputs.append(input)
			var events := []
			for i in int(count):
				if sim.state.phase == "matchover":
					break
				sim.step(inputs)
				for effect in sim.events:
					var e: Dictionary = _json(effect)
					e["tick"] = sim.state.tick
					events.append(e)
				if i == 0:
					for input in inputs:
						for key in EDGES:
							input.erase(key)
			return {"state":_json(sim.state), "events":events}
	return {"error":"operação inválida"}


# PlayerInputFrame uses +Y for up. Godot's screen coordinates use +Y for down.
static func _legacy(frame: Dictionary) -> Dictionary:
	var aim: Variant = frame.get("aim", {})
	if not aim is Dictionary:
		return {}
	for key in ["left", "right", "up", "down", "shootPressed", "shootHeld", "jumpPressed", "jumpHeld",
			"dashPrimaryPressed", "dashSecondaryPressed", "meleePressed", "ultimatePressed"]:
		if not frame.get(key, false) is bool:
			return {}
	var axis: Variant = frame.get("axis", int(frame.get("right", false)) - int(frame.get("left", false)))
	for value in [axis, aim.get("x", 0), aim.get("y", 0)]:
		if not (value is int or value is float) or not is_finite(value):
			return {}
	var vertical := int(frame.get("down", false)) - int(frame.get("up", false))
	return {
		"move":Vector2(clampf(axis, -1, 1), vertical),
		"aim":Vector2(clampf(aim.get("x", 0), -1, 1), -clampf(aim.get("y", 0), -1, 1)),
		"jump":frame.get("jumpPressed", false), "jump_held":frame.get("jumpHeld", false),
		"shoot":frame.get("shootPressed", false), "shoot_held":frame.get("shootHeld", false),
		"melee":frame.get("meleePressed", false), "ult":frame.get("ultimatePressed", false),
		"dash":frame.get("dashPrimaryPressed", false) or frame.get("dashSecondaryPressed", false),
		"crouch":vertical > 0,
	}


static func _json(value: Variant) -> Variant:
	if value is Vector2:
		return [value.x, value.y]
	if value is Rect2:
		return [value.position.x, value.position.y, value.size.x, value.size.y]
	if value is Array:
		return value.map(_json)
	if value is Dictionary:
		var fields := {}
		for key in value:
			fields[key] = _json(value[key])
		return fields
	return value
