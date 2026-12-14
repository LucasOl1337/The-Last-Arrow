extends SceneTree

## Capture each effect during ordinary bot matches: the wind-up of every power,
## the release a few frames later, kills, chests and arrows. Saves the full frame
## and an enlarged crop around the event.
## TLA_SCREENSHOTS=<dir> xvfb-run -a -s "-screen 0 1920x1080x24" godot --path game \
##     --resolution 1920x1080 --rendering-driver opengl3 --script "$PWD/tools/fx-shots.gd"
const Game := preload("res://main.gd")
const Rules := preload("res://sim/rules.gd")
const Maps := preload("res://sim/maps.gd")
const DT := 1.0 / 120
const MATCHES := [
	["moss", ["mizu", "storm", "kaze", "akane"], 42],
	["totem", ["tsuki", "akane", "storm", "kaze"], 81],
	["falls", ["kaze", "tsuki", "mizu", "storm"], 57],
	["canopy", ["akane", "mizu", "tsuki", "kaze"], 21],
	["roots", ["storm", "kaze", "akane", "tsuki"], 41],
]
## Event type or wind-up name → ticks after the event for each capture.
const WANT := {
	"ult_storm": [0], "ult_kaze": [0], "ult_akane": [0], "ult_tsuki": [0],
	"explosion_storm": [2, 14], "explosion_kaze": [2, 12], "explosion_akane": [2, 14],
	"explosion_bomb": [2, 12], "thread": [2, 12], "echo": [3, 10], "melee": [4],
	"kill": [2, 16], "chest_open": [6], "catch": [6], "clash": [4], "impact": [3],
}
var output := OS.get_environment("TLA_SCREENSHOTS")
var _taken := {}
var _pending: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if output.is_empty() or DisplayServer.get_name() == "headless":
		printerr("Defina TLA_SCREENSHOTS e use um display gráfico.")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(output)
	var game := Game.new()
	root.add_child(game)
	game.set_process_input(false)
	game.set_physics_process(false)
	game.set_process(false)
	game.menu.prefs = game.Preferences.DEFAULTS.duplicate()
	game.menu.prefs.music = 0
	game.menu.prefs.sfx = 0
	game._apply_preferences(false)
	for entry: Array in MATCHES:
		for round_seed in 3:
			var config := game.menu.DEFAULT_MATCH.duplicate(true)
			config.merge({"map":entry[0], "mode":"versus", "humans":0, "bots":4,
					"seed":entry[2] + round_seed * 1000, "target":5, "characters":entry[1]}, true)
			game._start(config)
			_pending.clear()
			var guard := 0
			while game.mode == "playing" and not game.menu.visible and guard < 24000:
				guard += 1
				game._physics_process(DT)
				game._process(DT)
				_watch(game)
				for i in range(_pending.size() - 1, -1, -1):
					var shot := _pending[i]
					if game.state.tick >= shot.tick:
						_pending.remove_at(i)
						await _save(shot)
				if _taken.size() >= _count_all():
					break
			if _taken.size() >= _count_all():
				break
		if _taken.size() >= _count_all():
			break
	print("TLA_FX ", _taken.size(), "/", _count_all(), " missing: ",
			WANT.keys().filter(func(k: String) -> bool: return not _taken.has(k + "-0")))
	# Every arrow family, all directions, enlarged four times.
	var keys: Array = []
	for kind in ["normal", "bolt", "bomb"]:
		keys.append(kind)
		for hero in preload("res://ui/palette.gd").HEROES:
			keys.append("%s:%s" % [kind, hero])
	for key in keys:
		var sheet: Image = game.effects._sheet(key).get_image()
		sheet.resize(sheet.get_width() * 4, sheet.get_height() * 4, Image.INTERPOLATE_NEAREST)
		sheet.save_png(output.path_join("arrows-%s.png" % key.replace(":", "-")))
	game.free()
	await create_timer(.4).timeout
	quit(0)


func _count_all() -> int:
	var total := 0
	for key: String in WANT:
		total += WANT[key].size()
	return total


func _queue(key: String, pos: Vector2, tick: int) -> void:
	if not WANT.has(key) or _taken.has(key + "-0"):
		return
	for shot in _pending:
		if shot.key == key:
			return
	var delays: Array = WANT[key]
	for i in delays.size():
		_pending.append({"key": key, "name": "%s-%d" % [key, i], "pos": pos, "tick": tick + int(delays[i])})


func _watch(game: Node) -> void:
	for e: Dictionary in game.arena.events:
		var key: String = e.type
		var at: Vector2 = e.pos
		if e.type == "explosion":
			key = "explosion_" + String(e.get("kind", "bomb"))
			if e.get("kind") == "kaze":
				at += e.dir * e.radius * .5
		elif e.type == "thread":
			at += Maps.delta(e.pos, e.point) * .5
		_queue(key, at, game.state.tick)
	for f: Dictionary in game.state.fighters:
		if f.alive and f.action == "ult" and f.hero != "mizu":
			var fraction: float = float(f.anim) * Rules.HZ / Rules.HEROES[f.hero].impact
			if fraction > .55 and fraction < .75:
				var at: Vector2 = f.ult_point if f.hero == "akane" else f.pos
				if f.hero == "tsuki":
					at = f.pos + Maps.delta(f.pos, f.ult_point) * .5
				elif f.hero == "kaze":
					at = f.pos + f.aim * Rules.HEROES.kaze.radius * .5
				_queue("ult_" + f.hero, at, game.state.tick)


func _save(shot: Dictionary) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_taken[shot.name] = true
	frame.save_png(output.path_join(shot.name + ".png"))
	# 480×270 crop around the event, enlarged three times.
	var scale := frame.get_width() / 1600.0
	var center: Vector2 = shot.pos * scale
	var size := Vector2i(480, 270)
	var corner := Vector2i((center - Vector2(size) * .5).round())
	corner = corner.clamp(Vector2i.ZERO, frame.get_size() - size)
	var crop := frame.get_region(Rect2i(corner, size))
	crop.resize(size.x * 3, size.y * 3, Image.INTERPOLATE_NEAREST)
	crop.save_png(output.path_join(shot.name + "-zoom.png"))
	print("TLA_FX ", shot.name)
