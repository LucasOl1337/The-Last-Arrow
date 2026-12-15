extends RefCounted

## Fixed-size scalars and bounded lists. No Variant, script, object or arbitrary
## string ever crosses the network. The same field order drives both directions.
const Maps = preload("res://sim/maps.gd")
const Rules = preload("res://sim/rules.gd")
const Arsenal = preload("res://sim/arsenal.gd")
const VERSION := 0x544c4107
const INPUT_BYTES := 25  # Type, match ID, button mask and two Vector2s.
const MAX_BYTES := 8192
const MAX_EVENTS := 64
enum { START, INPUT, SNAPSHOT, REMATCH }

const HEROES := Rules.ROSTER
const MODES := ["versus", "last", "headhunter", "team_deathmatch", "warlord"]
const DIFFICULTIES := ["easy", "normal", "hard"]
const MAPS := ["moss", "totem", "canopy", "falls", "roots", "ice", "forge", "court", "moon", "vessel", "abyss"]
const TARGETS := [3, 5, 7]
const BUTTONS := ["jump", "jump_held", "shoot", "shoot_held", "dash", "melee", "ult", "crouch", "cancel",
		"directional", "plant", "dash_2", "dash_3", "dash_4"]
const PHASES := ["countdown", "playing", "roundover", "matchover"]
const ACTIONS := ["idle", "run", "jump", "fall", "dash", "aim", "shoot", "melee", "ult", "death", "crouch", "ledge"]
const ARROWS := Arsenal.ARROW_TYPES
const PICKUPS := Arsenal.ALL_PICKUPS
const CHEST_TYPES := Arsenal.CHEST_TYPES
const LAVA_PHASES := ["idle", "rise", "hold", "recede"]
const EVENTS := ["jump", "boost", "dash", "shoot", "catch", "clash", "pickup", "impact", "melee",
		"ult", "echo", "explosion", "kill", "chest_spawn", "chest_open", "round", "victory", "crack",
		"shield_break", "shock", "orb", "prism", "prism_break", "bramble", "flap", "ledge",
		"empty_shot", "hat_pop", "revive", "chalice_capture", "ghost_banish",
		"switch_toggle", "icicle_fall"]
const KINDS := PICKUPS + HEROES + ["melee", "shock", "corpse_bomb", "jump_pad"]
const HAZARD_CAUSES := ["curtain", "lava", "bomb_trap", "squish", "icicle", "spikeball", "fire", "orb", "chalice", "ghost"]
const CAUSES := ["arrow", "bolt", "bomb", "super_bomb", "laser", "bramble", "drill", "feather",
		"trigger", "prism", "shock", "stomp", "echo", "melee",
		"corpse_bomb", "cursed_bow", "cursed_dodge"] + HEROES + HAZARD_CAUSES
const OPTIONAL := ["target", "kind", "cause", "dir", "point", "radius", "delay"]

var _io := StreamPeerBuffer.new()
var _reading := false
var _valid := true


# Only gameplay choices belong to the room. Discard local settings and bot slots.
static func config(source: Dictionary) -> Dictionary:
	var heroes: Variant = source.get("characters", HEROES)
	if not heroes is Array or heroes.size() < 2 or heroes[0] not in HEROES or heroes[1] not in HEROES:
		return {}
	var room := {
		# Only two archers play a LAN duel. The spare slots repeat the roster.
		"humans": 2, "bots": 0, "characters": [heroes[0], heroes[1], HEROES[0], HEROES[1]],
		"map": source.get("map", "moss"), "mode": source.get("mode", "versus"),
		"target": source.get("target", 5), "difficulty": source.get("difficulty", "normal"),
		"seed": source.get("seed", 1),
	}
	if room.map not in MAPS or room.mode not in MODES or room.target not in TARGETS \
			or room.difficulty not in DIFFICULTIES or not room.seed is int:
		return {}
	room.seed &= 0xffffffff
	return room


func encode(kind: int, match_id: int, body: Dictionary = {}) -> PackedByteArray:
	_reading = false
	_valid = true
	_io.clear()
	_message(kind, match_id, body)
	return _io.data_array if _valid and _io.get_size() <= MAX_BYTES else PackedByteArray()


func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 5 or bytes.size() > MAX_BYTES:
		return {}
	_reading = true
	_valid = true
	_io.data_array = bytes
	_io.seek(0)
	var message := _message(0, 0, {})
	return message if _valid and _io.get_available_bytes() == 0 else {}


func _message(kind: int, match_id: int, body: Dictionary) -> Dictionary:
	var message := {"kind": _number(kind, REMATCH, START), "match_id": _number(match_id, 0x7fffffff, 1)}
	match message.kind:
		START:
			var heroes: Array = body.get("characters", HEROES)
			message["config"] = config({
				"characters": [_choice(heroes[0], HEROES), _choice(heroes[1], HEROES)],
				"map": _choice(body.get("map"), MAPS), "mode": _choice(body.get("mode"), MODES),
				"target": _choice(body.get("target"), TARGETS),
				"difficulty": _choice(body.get("difficulty"), DIFFICULTIES),
				"seed": _number(body.get("seed", 0), 0xffffffff),
			})
		INPUT:
			message["input"] = _flags(body, BUTTONS)
			message.input["move"] = _vector(body.get("move", Vector2.ZERO), 1.0)
			message.input["aim"] = _vector(body.get("aim", Vector2.ZERO), 1.0)
		SNAPSHOT:
			message["state"] = _snapshot(body.get("state", {}))
			message["events"] = _list(body.get("events", []), MAX_EVENTS, _event)
	return message


func _snapshot(s: Dictionary) -> Dictionary:
	var fighters: Array = s.get("fighters", [])
	if not _reading and fighters.size() != 2:
		_valid = false
		return {}
	var snap := {
		"tick": _number(s.get("tick", 0), 0x7fffffff),
		"round": _number(s.get("round", 0), 0x7fffffff, 1),
		"phase": _choice(s.get("phase"), PHASES),
		"remaining": _float(s.get("remaining", 0.0), 0.0, 120.0),
		"winner": _number(s.get("winner", -1), 1, -1),
		# The layout of this round and the cracked cells already gone.
		"level": _choice(s.get("level"), Maps.LEVELS),
		"broken": _number(s.get("broken", 0), 0x7fffffff),
		"fighters": [_fighter({} if _reading else fighters[0], 0), _fighter({} if _reading else fighters[1], 1)],
		"arrows": _list(s.get("arrows", []), 128, _arrow),
		"chests": _list(s.get("chests", []), 12, _chest),
		"echoes": _list(s.get("echoes", []), 2, _echo),
		"slowmo_rate": _float(s.get("slowmo_rate", 1.0), 0.1, 2.0),
		"orbs": _orbs(s.get("orbs", Arsenal.fresh_orbs())),
	}
	var extra_mask := (1 if s.has("team_scores") else 0) | (2 if s.has("chalice") else 0)
	extra_mask = _number(extra_mask, 3)
	if (extra_mask & 1) != 0:
		var ts: Array = s.get("team_scores", [0, 0])
		snap["team_scores"] = [
			_number(0 if _reading else int(ts[0]), 255),
			_number(0 if _reading else int(ts[1]), 255),
		]
		snap["winner_team"] = _number(s.get("winner_team", -1), 1, -1)
	if (extra_mask & 2) != 0:
		snap["chalice"] = _chalice(s.get("chalice", {}))
	return snap


func _chalice(ch: Dictionary) -> Dictionary:
	return {
		"pos": _position(ch),
		"holder": _number(ch.get("holder", -1), 1, -1),
		"progress": _float(ch.get("progress", 0.0), 0.0, 1.0),
		"ghosts": _list(ch.get("ghosts", []), 4, _chalice_ghost),
	}


func _chalice_ghost(g: Dictionary) -> Dictionary:
	return {
		"pos": _position(g),
		"vel": _vector(g.get("vel", Vector2.ZERO), 4096.0),
		"radius": _float(g.get("radius", 18.0), 1.0, 64.0),
	}


func _fighter(f: Dictionary, slot: int) -> Dictionary:
	var result := _flags(f, ["alive", "grounded", "charging", "directional",
			"shield", "wings", "speed_boots", "mirror", "hyper", "imprisoned"])
	result["id"] = slot
	result["human"] = true
	result["pos"] = _position(f)
	result["vel"] = _vector(f.get("vel", Vector2.ZERO), 4096.0)
	result["facing"] = 1 if _number(int(f.get("facing", 1) > 0), 1) else -1
	result["aim"] = _vector(f.get("aim", Vector2.ZERO), 1.0)
	result["half"] = _choice(f.get("half"), [Rules.HALF, Rules.LOW])
	result["action"] = _choice(f.get("action"), ACTIONS)
	result["ult_point"] = _position(f, "ult_point")
	result["cloak_alpha"] = _float(f.get("cloak_alpha", 1.0), 0.0, 1.0)
	for field in ["anim", "invuln", "dash_cd", "melee_cd", "ult_cd", "respawn"]:
		result[field] = _float(f.get(field, 0.0), 0.0, 180.0)
	result["score"] = _number(f.get("score", 0), 0x7fffffff, -128)
	result["team"] = _number(f.get("team", -1), 1, -1)
	for field in ["kills", "catches", "stomps"]:
		result[field] = _number(f.get(field, 0), 0x7fffffff)
	var ammo: Array = f.get("ammo", [])
	result["ammo"] = []
	for i in _number(ammo.size(), Rules.MAX_AMMO):
		result.ammo.append(_choice(null if _reading else ammo[i], ARROWS))
	return result


func _arrow(a: Dictionary) -> Dictionary:
	var flags := _flags(a, ["stuck", "armed", "drilling"])
	return {
		"id": _number(a.get("id", 0), 0x7fffffff, 1),
		"owner": _number(a.get("owner", 0), 1), "kind": _choice(a.get("kind"), ARROWS),
		"pos": _position(a), "vel": _vector(a.get("vel", Vector2.ZERO), 8192.0),
		"stuck": flags.stuck, "armed": flags.armed, "drilling": flags.drilling,
		"fuse": _number(clampi(a.get("fuse", 0), 0, 200), 200),
		"angle": _float(a.get("angle", 0.0), -4096.0, 4096.0),
		"age": _float(a.get("age", 0.0), 0.0, 180.0),
	}


func _chest(c: Dictionary) -> Dictionary:
	return {
		"pos": _position(c),
		"kind": _choice(c.get("kind"), PICKUPS),
		"chest_type": _choice(c.get("chest_type", "normal"), CHEST_TYPES),
		"open": bool(_number(int(c.get("open", false)), 1)),
	}


func _orbs(o: Dictionary) -> Dictionary:
	return {
		"time": _float(o.get("time", 0.0), 0.0, 1000.0),
		"time_rate": _float(o.get("time_rate", 1.0), 0.1, 2.0),
		"dark": _float(o.get("dark", 0.0), 0.0, 1000.0),
		"lava_y": _float(o.get("lava_y", Maps.HEIGHT), 0.0, Maps.HEIGHT),
		"lava_phase": _choice(o.get("lava_phase", "idle"), LAVA_PHASES),
		"space": _float(o.get("space", 0.0), 0.0, 1000.0),
		"space_offset": _position(o, "space_offset"),
		"chaos": bool(_number(int(o.get("chaos", false)), 1)),
	}


func _echo(e: Dictionary) -> Dictionary:
	return {
		"pos": _position(e), "owner": _number(e.get("owner", 0), 1),
		"aim": _vector(e.get("aim", Vector2.ZERO), 1.0),
		"delay": _float(e.get("delay", 0.0), 0.0, 2.0), "age": _float(e.get("age", 0.0), 0.0, 2.0),
	}


func _event(e: Dictionary) -> Dictionary:
	var event := {
		"type": _choice(e.get("type"), EVENTS), "pos": _position(e),
		"actor": _number(e.get("actor", -1), 1, -1),
	}
	var mask := 0
	for i in OPTIONAL.size():
		if e.has(OPTIONAL[i]):
			mask |= 1 << i
	mask = _number(mask, (1 << OPTIONAL.size()) - 1)
	for i in OPTIONAL.size():
		if (mask & (1 << i)) == 0:
			continue
		match OPTIONAL[i]:
			"target": event["target"] = _number(e.get("target", 0), 1)
			"kind": event["kind"] = _choice(e.get("kind"), KINDS)
			"cause": event["cause"] = _choice(e.get("cause"), CAUSES)
			"dir": event["dir"] = _vector(e.get("dir", Vector2.ZERO), 1.0)
			"point": event["point"] = _position(e, "point")
			"radius": event["radius"] = _float(e.get("radius", 0.0), 0.0, 800.0)
			"delay": event["delay"] = _float(e.get("delay", 0.0), 0.0, 2.0)
	# The HUD, renderer and mixer use these payloads directly.
	if event.type in ["chest_open", "chest_spawn", "pickup"] \
			and event.get("kind") not in PICKUPS:
		_valid = false
	if event.type in ["shoot", "impact", "catch"] \
			and event.get("kind") not in ARROWS:
		_valid = false
	if event.type == "explosion" and event.get("kind") not in ["bomb", "super_bomb", "trigger", "bomb_trap", "corpse_bomb", "storm", "kazan", "nyx", "shock"]:
		_valid = false
	# Environmental kills (curtain, lava, bomb_trap, arena hazards) have no player attacker.
	if event.actor == -1 and event.type not in ["chest_spawn", "chest_open", "round", "victory", "crack", "orb", "explosion", "switch_toggle", "icicle_fall"] \
			and not (event.type == "kill" and event.get("cause") in HAZARD_CAUSES):
		_valid = false
	if event.type == "kill" and not event.has_all(["target", "cause"]):
		_valid = false
	if event.type in ["melee", "echo"] and not event.has("dir"):
		_valid = false
	return event


func _list(items: Array, limit: int, field: Callable) -> Array:
	var result: Array = []
	for i in _number(items.size(), limit):
		if not _valid:
			break
		result.append(field.call({} if _reading else items[i]))
	return result


func _flags(d: Dictionary, fields: Array) -> Dictionary:
	var mask := 0
	for i in fields.size():
		if d.get(fields[i], false):
			mask |= 1 << i
	mask = _number(mask, (1 << fields.size()) - 1)
	var result := {}
	for i in fields.size():
		result[fields[i]] = bool(mask & (1 << i))
	return result


func _position(row: Dictionary, key: String = "pos") -> Vector2:
	var p: Vector2 = row.get(key, Vector2.ZERO)
	return Vector2(_float(p.x, 0.0, Maps.WIDTH), _float(p.y, 0.0, Maps.HEIGHT))


func _vector(v: Vector2, limit: float) -> Vector2:
	return Vector2(_float(v.x, -limit, limit), _float(v.y, -limit, limit))


func _choice(value: Variant, choices: Array) -> Variant:
	return choices[_number(0 if _reading else choices.find(value), choices.size() - 1)]


func _number(value: int, maximum: int, minimum: int = 0) -> int:
	var wide := maximum - minimum > 255
	if _reading:
		if _io.get_available_bytes() < (4 if wide else 1):
			_valid = false
			return minimum
		value = (_io.get_u32() if wide else _io.get_u8()) + minimum
	if value < minimum or value > maximum:
		_valid = false
		return minimum
	if not _reading:
		if wide:
			_io.put_u32(value - minimum)
		else:
			_io.put_u8(value - minimum)
	return value


func _float(value: float, minimum: float, maximum: float) -> float:
	if _reading:
		if _io.get_available_bytes() < 4:
			_valid = false
			return minimum
		value = _io.get_float()
	if not is_finite(value) or value < minimum or value > maximum:
		_valid = false
		return minimum
	if not _reading:
		_io.put_float(value)
	return value
