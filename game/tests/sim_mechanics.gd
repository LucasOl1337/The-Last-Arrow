extends SceneTree

const Arena = preload("res://sim/arena.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const Protocol = preload("res://net/protocol.gd")
const RIGHT := {"move": Vector2.RIGHT}
const JUMP := {"jump": true, "jump_held": true}
const DASH := {"dash": true, "move": Vector2.RIGHT}
const SHOT := {"shoot": true, "aim": Vector2.RIGHT}
const ULT := {"ult": true, "aim": Vector2.RIGHT}

var checks := 0
var failures := 0


func _initialize() -> void:
	_maps_and_clock()
	_movement()
	_ground_response()
	_dash_exit()
	_aim_and_ammo()
	_flight_timing()
	_duels()
	_abilities()
	_repeated_heroes()
	_treasure_and_modes()
	_covered_opponent()
	_curtain()
	_seeking()
	_replay()
	_ice_fortress()
	_recording_fixes()
	_comparativo_checks()
	print("Simulation: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _expect(valid: bool, note: String) -> void:
	checks += 1
	if not valid:
		failures += 1
		push_error(note)


func _arena(hero := "mizu", mode := "versus") -> Arena:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "characters": [hero, "storm"], "mode": mode, "seed": 7})
	_run(a, R.COUNTDOWN)
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
		f.pos = Vector2(100 + f.id * 300, 768)
	return a


func _run(a: Arena, ticks: int, inputs: Array = []) -> void:
	for i in ticks:
		a.step(inputs)


func _event(a: Arena, kind: String) -> Dictionary:
	for e: Dictionary in a.events:
		if e.type == kind:
			return e
	return {}


## Counts the chests spawned before the round clock runs out. Each one is
## removed at once, so the limit on screen never holds the next one back.
func _chests_in_round(a: Arena) -> int:
	var spawned := 0
	var round: int = a.state.round
	for i in R.COUNTDOWN + R.ROUND_DURATION:
		a.step([])
		if a.state.round != round:
			break
		if not _event(a, "chest_spawn").is_empty():
			spawned += 1
		a.state.chests.clear()
	return spawned


func _wait_for(a: Arena, kind: String, ticks: int) -> Dictionary:
	for i in ticks:
		a.step([])
		var e := _event(a, kind)
		if not e.is_empty():
			return e
	return {}


func _plain(v: Variant) -> bool:
	if v is Array:
		for element: Variant in v:
			if not _plain(element):
				return false
	if v is Dictionary:
		for key: Variant in v:
			if not key is String or not _plain(v[key]):
				return false
	return not (v is Object or v is StringName)


func _maps_and_clock() -> void:
	for id: String in Maps.LAYOUTS:
		var grid := Maps.new(id)
		var a := Arena.new()
		a.setup({"humans": 4, "map": id})
		_expect(a.state.platforms == Maps.platforms(id), id + ": preview geometry")
		_expect(_plain(a.state), id + ": plain state with string keys")
		for f: Dictionary in a.state.fighters:
			_expect(not grid.blocked(f.pos, f.half) and grid.blocked(f.pos + Vector2.DOWN, f.half),
					id + ": safe spawn on a platform")
		for foot: Vector2 in grid.safe_feet:
			_expect(not grid.blocked(foot - Vector2(0, R.HALF.y), R.HALF), id + ": safe respawn")
	var game := Arena.new()
	game.setup({"humans": 2, "bots": 0, "target": 3})
	var player: Dictionary = game.state.fighters[0]
	var start: Vector2 = player.pos
	_run(game, R.COUNTDOWN - 1, [SHOT, JUMP])
	_expect(game.state.phase == "countdown" and player.pos == start and game.state.arrows.is_empty(),
			"countdown ignores attacks")
	game.step([DASH])
	_expect(game.state.phase == "playing" and game.state.remaining == 90.0, "exact countdown")
	game.step([DASH])
	_expect(player.invuln > 0.8, "dash preserves spawn protection")
	_run(game, 60)
	var mirror: Dictionary = game.state.fighters[1]
	mirror.pos = Vector2(Maps.WIDTH - player.pos.x, player.pos.y)
	# Idle archers on mirrored spawns meet the curtain on the same tick.
	for tick in 90 * R.HZ - 1:
		if game.state.phase != "playing":
			break
		game.step([])
	_expect(game.state.phase == "roundover" and game.state.winner == -1 and player.score == 0,
			"no point on timeout")
	_run(game, R.ROUND_OVER)
	_expect(game.state.round == 2 and player.alive and player.ammo.size() == 3 and player.pos != start,
			"fresh round rotates spawn")


func _ground_response() -> void:
	for hero: String in ["mizu", "storm"]:
		for side: int in [-1, 1]:
			var a := _arena(hero)
			var f: Dictionary = a.state.fighters[0]
			f.pos = Vector2(200, 768)
			f.grounded = true
			var pad := preload("res://controls/players.gd").Gamepad.new()
			pad.motion(JOY_AXIS_LEFT_X, side * 0.34)
			var input := {"move": pad.movement()}
			a.step([input])
			var tap: float = (f.pos.x - 200.0) * side
			_expect(tap > 0.5 and tap < 1.5, "%s small first step: %.3f" % [hero, tap])
			_run(a, 19, [input])
			var mark: float = f.pos.x
			pad.motion(JOY_AXIS_LEFT_X, side * 0.12)
			a.step([{"move": pad.movement()}])
			_expect(f.pos.x == mark and is_zero_approx(f.vel.x), "%s stops on release" % hero)
			_run(a, 16, [input])
			mark = f.pos.x
			pad.motion(JOY_AXIS_LEFT_X, -side * 0.85)
			a.step([{"move": pad.movement()}])
			_expect((f.pos.x - mark) * side < 0 and f.facing == -side, "%s turns without drift" % hero)


func _dash_exit() -> void:
	for hero: String in ["mizu", "storm"]:
		for side: int in [-1, 1]:
			for steer: int in [-1, 0, 1]:
				var a := _arena(hero)
				var f: Dictionary = a.state.fighters[0]
				var start := 100.0 if side == 1 else 1500.0
				f.pos = Vector2(start, 768)
				f.grounded = true
				a.step([{"move": Vector2(side, 0), "dash": true}])
				_run(a, R.DASH - 1)
				var end: float = f.pos.x
				var expected: float = R.HEROES[hero].dash * R.DASH * R.DT
				_expect(absf((end - start) * side - expected) < 0.01, "%s dash reach" % hero)
				a.step([{"move": Vector2(side * steer, 0)}])
				_expect(signf(f.pos.x - end) == side * steer and absf(f.vel.x) <= R.HEROES[hero].run,
						"%s dash exit side %d input %d" % [hero, side, steer])
				_expect(f.dash_cd > 0.0 and f.action != "dash", "cooldown survives dash exit")
	var air := _arena()
	var flyer: Dictionary = air.state.fighters[0]
	flyer.pos = Vector2(100, 700)
	flyer.grounded = false
	air.step([{"move": Vector2.UP, "dash": true}])
	_run(air, R.DASH)
	_expect(flyer.vel.y > 0.0 and not flyer.grounded, "vertical dodge ends with gravity, not a second jump")


func _movement() -> void:
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	a.step([DASH])
	_run(a, 7, [RIGHT])
	a.step([JUMP])
	_expect(not _event(a, "boost").is_empty() and f.vel.x > 750.0 and f.vel.y < -770.0, "dash jump")
	_expect(f.invuln > 0.0 and f.invuln <= 0.09 and f.dash_cd > 0.5, "remaining catch window")
	a.step([JUMP])
	_expect(_event(a, "boost").is_empty() and _event(a, "jump").is_empty(), "no second jump")
	a.step([DASH])
	_expect(_event(a, "dash").is_empty() and f.vel.y > -315.0, "cooldown and variable jump height")
	a = _arena()
	f = a.state.fighters[0]
	f.pos = Vector2(650, 675)
	f.grounded = false
	a.step([DASH])
	a.step([JUMP])
	_expect(_event(a, "boost").is_empty() and is_zero_approx(f.vel.y), "no free boost in the air")
	a = _arena()
	f = a.state.fighters[0]
	a.step([{"dash": true, "jump": true, "jump_held": true}])
	_run(a, 4, [{"jump_held": true}])
	_expect(f.action == "dash" and f.grounded, "only a fresh jump edge can launch")
	a = _arena()
	f = a.state.fighters[0]
	f.pos = Vector2(233, 625)
	f.grounded = false
	a.step([DASH])
	a.step([JUMP])
	_expect(f.vel.x < -745.0 and f.vel.y < -780.0, "rebound away from a wall")
	a = _arena()
	f = a.state.fighters[0]
	f.pos = Vector2(233, 625)
	f.grounded = false
	f.vel.y = 450.0
	_run(a, 2, [RIGHT])
	_expect(f.vel.y <= 155 and f.pos.x == 233, "wall collision and slide")
	a.step([JUMP])
	_expect(f.vel.x < 0.0 and f.vel.y < -750.0, "wall jump")
	a = _arena()
	f = a.state.fighters[0]
	f.pos.x = 516
	f.vel.x = 450
	_run(a, 3, [RIGHT])
	_expect(not f.grounded, "ran off ledge")
	a.step([JUMP])
	_expect(f.vel.y < -750.0, "coyote jump")
	a = _arena()
	f = a.state.fighters[0]
	f.grounded = false
	f.pos.y = 760
	f.vel.y = 550
	a.step([JUMP])
	_run(a, 2, [{"jump_held": true}])
	_expect(f.vel.y < -750.0, "buffered jump on landing")
	a = _arena()
	f = a.state.fighters[0]
	f.pos.x = 1599
	f.vel.x = 430
	a.step([RIGHT])
	_expect(f.pos.x < 5, "horizontal wrap")
	f.pos = Vector2(620, 899)
	f.vel = Vector2(0, 370)
	f.grounded = false
	a.step([])
	_expect(f.pos.y < 6, "vertical wrap")
	a = _arena()
	f = a.state.fighters[0]
	a.step([{"crouch": true}])
	_expect(f.half == R.LOW and f.pos.y + f.half.y == 800.0, "crouch locks feet")
	a.step([])
	_expect(f.half == R.HALF and f.pos.y == 768.0, "stand with headroom")


func _flight_timing() -> void:
	# Fixed first moss layout: short diagonal, upper gap, lower gap.
	for route: Array in [
		[Vector2(300, 768), Vector2(1, -1).normalized(), 15, Vector2(400, 650)],
		[Vector2(240, 218), Vector2.RIGHT, 100, Vector2(1150, 258)],
		[Vector2(330, 768), Vector2.RIGHT, 95, Vector2(1188, 800)],
	]:
		var a := _arena()
		a.state.fighters[0].pos = route[0]
		a.state.fighters[1].pos = Vector2(1400, 768)
		a.step([{"shoot": true, "aim": route[1]}])
		_expect(a.state.arrows.size() == 1, "visible on first tick")
		if a.state.arrows.is_empty():
			continue
		var sprite: Dictionary = a.state.arrows[0]
		var ticks := 1
		while not sprite.stuck and ticks < R.HZ:
			a.step([])
			ticks += 1
		_expect(sprite.stuck and absi(ticks - route[2]) <= 1, "moss flight time: %d" % ticks)
		_expect(sprite.pos.distance_to(route[3]) < 5.0, "same platform contact")
		var at: Vector2 = sprite.pos
		_run(a, 8)
		_expect(sprite.pos == at and sprite.vel == Vector2.ZERO, "settling is visual only")


func _aim_and_ammo() -> void:
	for hero: String in R.ROSTER:
		var a := _arena(hero)
		var f: Dictionary = a.state.fighters[0]
		a.step([{"shoot_held": true, "move": Vector2.LEFT, "aim": Vector2(4, -3)}])
		_expect(f.charging and f.ammo.size() == 3 and f.aim.is_equal_approx(Vector2(0.8, -0.6)),
				hero + ": strafe and aim")
		a.step([{"cancel": true}])
		_expect(not f.charging and f.ammo.size() == 3 and a.state.arrows.is_empty(), "cancel draw")
		f.vel = Vector2(190, -280)
		f.grounded = false
		a.step([SHOT])
		var arrow: Dictionary = a.state.arrows[0]
		var expected: Vector2 = Vector2.RIGHT * R.SPEED + f.vel * R.HEROES[hero].inherit
		# A fresh arrow flies straight for R.STRAIGHT before gravity pulls it.
		_expect(arrow.vel.is_equal_approx(expected), hero + ": full vector inheritance")
		_expect(is_equal_approx(_event(a, "shoot").pos.y, R.bow_point(f).y), hero + ": shot leaves at bow height")
		a.step([SHOT])
		_expect(f.ammo.size() == 2, hero + ": shot cooldown")
		for j in 8:
			var lane := Vector2.from_angle(j * PI * .25)
			var scene := _arena(hero)
			var player: Dictionary = scene.state.fighters[0]
			player.vel = Vector2(365, -455)
			player.grounded = false
			scene.step([{"shoot":true, "directional":true, "aim":lane}])
			_expect(_event(scene, "shoot").dir.is_equal_approx(lane), hero + " preserves lane " + str(j))
			scene.step([{"move":Vector2.LEFT}])
			_expect(player.aim.is_equal_approx(lane), "bow holds follow-through during recovery")
			scene.step([{"ult":true, "aim":-lane}])
			_expect(player.aim.is_equal_approx(-lane), "immediate power can retarget")
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	a.step([{"shoot_held": true, "aim": Vector2.DOWN}])
	a.step([])
	_expect(a.state.arrows.size() == 1 and f.ammo.size() == 2, "release fires once")
	_expect(not _wait_for(a, "impact", 6).is_empty(), "solid impact")
	_expect(not _wait_for(a, "pickup", 15).is_empty() and f.ammo.size() == 3, "recover embedded arrow")
	a = _arena()
	f = a.state.fighters[0]
	f.pos = Vector2(300, 768)
	a.state.fighters[1].pos = Vector2(300, 568)
	f.ammo = ["bolt", "normal"]
	a.step([{"shoot": true, "aim": Vector2.UP}])
	var e := _wait_for(a, "kill", 25)
	_expect(e.get("cause") == "bolt" and f.ammo == ["normal"], "FIFO piercing shot")
	a = _arena()
	f = a.state.fighters[0]
	f.ammo = ["bomb"]
	a.step([{"shoot": true, "aim": Vector2.DOWN}])
	e = _wait_for(a, "kill", 115)
	_expect(e.get("cause") == "bomb" and not f.alive and f.kills == 0, "bomb splash and self-hit")


func _duels() -> void:
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	var other: Dictionary = a.state.fighters[1]
	a.step([SHOT])
	var e := _wait_for(a, "kill", 35)
	_expect(e.get("cause") == "arrow" and e.get("target") == 1, "clean shot kills")
	_expect(f.score == 1 and f.kills == 1 and other.ammo.is_empty() and a.state.arrows.size() == 4,
			"corpse drops ammunition")
	a = _arena()
	other = a.state.fighters[1]
	a.step([SHOT])
	_run(a, 17)
	a.step([{}, {"dash": true, "move": Vector2.LEFT}])
	_expect(not _wait_for(a, "catch", 9).is_empty() and other.catches == 1 and other.ammo.size() == 4,
			"timed dodge catches")
	a = _arena()
	a.step([SHOT])
	_run(a, 14)
	a.step([{}, {"melee": true, "aim": Vector2.LEFT}])
	_expect(_wait_for(a, "clash", 10).get("kind") == "melee" and a.state.fighters[1].alive,
			"frontal strike cuts incoming arrow")
	a = _arena()
	a.step([SHOT, {"shoot": true, "aim": Vector2.LEFT}])
	_expect(_wait_for(a, "clash", 20).get("kind") == "normal", "opposing normal arrows clash")
	_expect(a.state.arrows.size() == 2 and a.state.arrows[0].stuck and a.state.arrows[1].stuck,
			"both arrows stay recoverable")
	a = _arena()
	a.state.fighters[1].pos = Vector2(160, 768)
	a.step([{"melee": true, "aim": Vector2.RIGHT}, {"melee": true, "aim": Vector2.LEFT}])
	_expect(a.state.winner == -1 and a.state.phase == "roundover", "simultaneous strike is a draw")
	_expect(a.state.fighters[0].kills == 1 and a.state.fighters[1].kills == 1, "both attacks resolve")
	a = _arena()
	f = a.state.fighters[0]
	f.pos = Vector2(400, 702)
	f.grounded = false
	f.vel.y = 650
	a.step([])
	_expect(f.stomps == 1 and f.vel.y < 0 and _event(a, "kill").get("cause") == "stomp",
			"falling contact stomps and rebounds")
	a = _arena()
	a.state.fighters[0].pos = Vector2(25, 768)
	a.state.fighters[1].pos = Vector2(1490, 768)
	a.step([{"shoot": true, "aim": Vector2.LEFT}])
	_expect(_wait_for(a, "kill", 15).get("cause") == "arrow", "projectile crosses seam")


func _abilities() -> void:
	var a := _arena()
	a.state.fighters[1].pos.x = 258
	a.step([ULT])
	_expect(_event(a, "ult").get("kind") == "mizu" and a.state.echoes.size() == 1, "Mizu telegraphs echo")
	_expect(_wait_for(a, "kill", 30).get("cause") == "mizu", "Mizu lunge")
	a = _arena()
	a.state.fighters[1].pos.x = 345
	a.step([ULT])
	_run(a, R.ECHO_DELAY - 1)
	_expect(is_equal_approx(a.state.fighters[0].pos.x, 232.0) and a.state.fighters[1].alive,
			"lunge travels 132 px, no premature echo")
	a.step([])
	_expect(_event(a, "echo").get("actor") == 0, "echo departs at 0.5s")
	_expect(_wait_for(a, "kill", 26).get("cause") == "echo", "shadow follows original lane")
	a = _arena("storm")
	a.state.fighters[1].pos.x = 240
	a.step([ULT])
	_run(a, R.HEROES.storm.impact - 1)
	_expect(a.state.fighters[1].alive, "Storm telegraph gives time to dodge")
	a.step([])
	_expect(_event(a, "kill").get("cause") == "storm" and _event(a, "explosion").get("radius") == 155.0,
			"Storm radial discharge")
	a = _arena("storm")
	a.step([ULT])
	_run(a, R.HEROES.storm.impact - 1)
	var incoming: Dictionary = a._combat._arrow(1, "normal", Vector2(190, 750), Vector2.LEFT * R.SPEED)
	a.step([])
	var cut := _event(a, "clash")
	_expect(cut.get("actor") == 0 and cut.get("target") == 1 and a.state.fighters[0].alive,
			"Storm discharge severs an arrow in flight")
	_expect(a.state.fighters[1].alive and incoming.owner == 1, "discharge spares a rival outside its radius")
	a = _arena("storm")
	a.state.fighters[0].pos = Vector2(300, 768)
	a.state.fighters[1].pos = Vector2(300, 630)
	a.step([ULT])
	_run(a, R.HEROES.storm.impact - 1)
	a.state.fighters[1].pos = Vector2(300, 630)
	a.state.fighters[1].vel = Vector2.ZERO
	a.step([])
	_expect(not _event(a, "explosion").is_empty() and a.state.fighters[1].alive,
			"stone inside the radius shields from the discharge")
	_run(a, 60)
	a.step([ULT])
	_expect(_event(a, "ult").is_empty(), "cooldown holds after the discharge")


## Four independent seats, two playable archers.
func _repeated_heroes() -> void:
	_expect(R.ROSTER == ["mizu", "storm"], "two playable archers")
	for count in [2, 3, 4]:
		var a := Arena.new()
		a.setup({"humans": 0, "bots": count, "seed": 11})
		var heroes: Array = a.state.fighters.map(func(f: Dictionary) -> String: return f.hero)
		_expect(heroes == Arena.DEFAULT_ROSTER.slice(0, count), "default roster with %d archers" % count)
		_run(a, 20 * R.HZ)
		_expect(a.state.fighters.size() == count and _plain(a.state), "%d archers play with repeated heroes" % count)
	var same := Arena.new()
	same.setup({"humans": 1, "bots": 3, "seed": 5, "characters": ["storm", "storm", "storm", "storm"]})
	_expect(same.state.fighters.all(func(f: Dictionary) -> bool: return f.hero == "storm"),
			"four Storms share the arena")
	var old := ["storm", "nyx", "kazan", "mizu"]
	for mode in ["campaign", "dark_world", "versus", "team_deathmatch"]:
		var legacy := Arena.new()
		legacy.setup({"humans": 4, "bots": 0, "mode": mode, "characters": old})
		_expect(legacy.state.fighters.map(func(f): return f.hero) == ["storm", "storm", "mizu", "mizu"], mode + " migrates old picks")
	_expect(old == ["storm", "nyx", "kazan", "mizu"], "historical picks untouched")
	var gone := Arena.new()
	gone.setup({"humans": 2, "bots": 0, "seed": 5, "characters": ["kaze", "tsuki"]})
	_expect(gone.state.fighters[0].hero == "mizu" and gone.state.fighters[1].hero == "storm",
			"removed heroes fall back to the default roster")


func _treasure_and_modes() -> void:
	var a := _arena()
	_run(a, R.FIRST_CHEST)
	var f: Dictionary = a.state.fighters[0]
	_expect(a.state.chests.size() == 1 and not _event(a, "chest_spawn").is_empty(), "chest spawns")
	var chest: Dictionary = a.state.chests[0]
	f.pos = chest.pos - Vector2(0, 10)
	a.step([])
	_expect(_event(a, "chest_open").get("kind") == chest.kind
			and (f.ammo.back() == "normal" if chest.kind == "normal" else f.ammo.front() == chest.kind),
			"special treasure is the next shot, plain arrows go to the back")
	for players in [2, 3, 4]:
		var full := Arena.new()
		full.setup({"humans": players, "bots": 0, "mode": "versus", "seed": 7})
		_expect(_chests_in_round(full) == players + R.CHEST_BONUS,
				"a versus round offers players + 2 chests with %d archers" % players)
	a = _arena("mizu", "headhunter")
	_expect(_chests_in_round(a) > 4 + R.CHEST_BONUS, "headhunter keeps chests coming")
	a = _arena("mizu", "last")
	_run(a, 15 * R.HZ)
	_expect(a.state.chests.is_empty() and a.state.fighters[0].ammo.size() == 1, "no chest in last arrow")
	a = _arena("mizu", "headhunter")
	var other: Dictionary = a.state.fighters[1]
	a.step([SHOT])
	_wait_for(a, "kill", 35)
	_expect(a.state.phase == "playing" and a.state.fighters[0].score == 1 and other.respawn == 1.5,
			"headhunter scores without a round break")
	_run(a, R.RESPAWN - 1)
	_expect(not other.alive, "no early respawn")
	a.step([])
	_expect(other.alive and other.invuln > 0.85 and other.ammo.size() == 3, "safe respawn")
	a = _arena("mizu", "headhunter")
	_run(a, R.HUNT_DURATION)
	_expect(a.state.phase == "matchover" and a.state.winner == -1, "tied headhunter")
	var final: Dictionary = a.state.duplicate(true)
	a.step([SHOT])
	_expect(a.state == final and a.events.is_empty(), "terminal step cannot score twice")


func _covered_opponent() -> void:
	# The lower archer is closer through the top seam but the platform
	# under their feet blocks that route. Seek the upper ledge's open exit.
	var a := Arena.new()
	a.setup({"seed": 7, "humans": 1, "bots": 1, "characters": ["mizu", "storm"], "map": "moss"})
	_run(a, R.COUNTDOWN)
	a.state.fighters[0].pos = Vector2(1350, 768)
	var storm: Dictionary = a.state.fighters[1]
	storm.pos = Vector2(1350, 218)
	a._brains[1].ready = -2 * R.HZ
	a.step([])
	_expect(storm.vel.x > 0.0 and storm.grounded, "bot commits to real exit, not blocked seam")
	for tick in 30 * R.HZ:
		a.step([])
		if a.state.phase != "playing":
			break
	_expect(a.state.winner == 1, "bot reaches stationary rival behind cover")


## Runs a fresh round until `seconds` remain on the clock.
func _until(a: Arena, seconds: float) -> void:
	while a.state.phase == "playing" and a.state.remaining > seconds + 0.000001:
		a.step([])


func _curtain() -> void:
	# Timing and shape come from the clock alone.
	_expect(R.curtain("versus", "playing", 31.0) == 0.0 and R.curtain("versus", "playing", R.CURTAIN_TIME) == 0.0,
			"no curtain before the last 30 seconds")
	_expect(R.curtain("versus", "countdown", 0.0) == 0.0 and R.curtain("versus", "roundover", 1.0) == 0.0,
			"curtain only while playing")
	var previous := 0.0
	var growing := true
	for tick in range(int(R.CURTAIN_TIME * R.HZ), -1, -1):
		var reach := R.curtain("last", "playing", tick * R.DT)
		if reach < previous or (tick < R.CURTAIN_TIME * R.HZ and reach <= previous):
			growing = false
		previous = reach
	_expect(growing, "curtain grows every tick and never recedes")
	_expect(is_equal_approx(R.curtain("versus", "playing", 0.0), Maps.WIDTH * 0.5), "curtain meets in the centre at zero")
	_expect(R.curtain("versus", "playing", 20.0) < R.curtain("versus", "playing", 10.0) - R.curtain("versus", "playing", 20.0),
			"slow start, tighter end")
	_expect(R.curtain("headhunter", "playing", 0.0) == 0.0 and "headhunter" not in R.CURTAIN_MODES,
			"no curtain in Caçada")

	# An archer straddling the seam dies on the first tick the curtain exists.
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	var rival: Dictionary = a.state.fighters[1]
	f.pos.x = 10.0
	rival.pos.x = 800.0
	_until(a, R.CURTAIN_TIME)
	_expect(f.alive and a.state.remaining == R.CURTAIN_TIME, "nothing before the last 30 seconds")
	a.step([])
	var e := _event(a, "kill")
	_expect(not f.alive and e.get("cause") == "curtain" and e.get("actor") == -1 and e.get("target") == 0,
			"curtain closes the seam")
	_expect(rival.kills == 0 and f.kills == 0 and f.score == 0, "curtain credits nobody")
	_run(a, 2)
	_expect(a.state.phase == "roundover" and a.state.winner == 1 and rival.score == 1,
			"last archer standing still wins the round")
	var corpse_arrows := 0
	for arrow: Dictionary in a.state.arrows:
		if R.in_curtain(arrow.pos.x, 0.0, R.curtain("versus", "playing", R.CURTAIN_TIME - 3 * R.DT)):
			corpse_arrows += 1
	_expect(corpse_arrows == 0, "dropped quiver inside the curtain is gone")

	# A dodge and spawn protection do not save an archer at the right edge.
	a = _arena()
	f = a.state.fighters[0]
	rival = a.state.fighters[1]
	f.pos.x = 600.0
	rival.pos.x = 1000.0
	_until(a, 10.0)
	var reach := R.curtain("versus", "playing", 10.0 - R.DT)
	f.pos = Vector2(Maps.WIDTH - reach - R.HALF.x - 14.0, 768)
	f.invuln = R.PROTECTION
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	_expect(f.alive and f.action == "dash", "dodge starts outside the curtain")
	a.step([{"move": Vector2.RIGHT}])
	_expect(not f.alive and _event(a, "kill").get("cause") == "curtain" and f.invuln > 0.0,
			"dodge and protection do not stop the curtain")

	# Arrows vanish the moment they enter, stuck or flying.
	a = _arena()
	f = a.state.fighters[0]
	rival = a.state.fighters[1]
	f.pos.x = 600.0
	rival.pos.x = 1000.0
	_until(a, 15.0)
	reach = R.curtain("versus", "playing", 15.0)
	a.state.arrows.append({"id": 900, "owner": 1, "kind": "normal", "pos": Vector2(reach * 0.5, 300),
			"vel": Vector2.ZERO, "angle": 0.0, "stuck": true, "age": 1.0, "hits": 0,
			"last_open": Vector2(reach * 0.5, 300)})
	f.aim = Vector2.LEFT
	a.step([{"shoot": true, "aim": Vector2.LEFT}])
	a.step([{"aim": Vector2.LEFT}])
	_expect(a.state.arrows.size() == 1 and a.state.arrows[0].id != 900, "stuck arrow in the curtain is gone")
	var gone := false
	for tick in 60:
		a.step([])
		if a.state.arrows.is_empty():
			gone = true
			break
		_expect(not R.in_curtain(a.state.arrows[0].pos.x, 0.0,
				R.curtain("versus", "playing", a.state.remaining)), "no arrow survives inside")
	_expect(gone and f.alive, "flying arrow vanishes in the curtain")

	# Chests never spawn inside, and go once completely covered.
	a = _arena()
	a.state.fighters[0].pos.x = 700.0
	a.state.fighters[1].pos.x = 900.0
	_until(a, R.CURTAIN_TIME)
	var spawned := 0
	var outside := true
	for tick in int(R.CURTAIN_TIME * R.HZ):
		a.state.chests.clear()
		a.step([])
		if a.state.phase != "playing":
			break
		var c := _event(a, "chest_spawn")
		if not c.is_empty():
			spawned += 1
			if R.in_curtain(c.pos.x, R.CHEST_HALF, R.curtain("versus", "playing", a.state.remaining)):
				outside = false
	_expect(spawned > 0 and outside, "chests never spawn inside the curtain")
	a = _arena()
	a.state.fighters[0].pos.x = 700.0
	a.state.fighters[1].pos.x = 900.0
	_until(a, 12.0)
	reach = R.curtain("versus", "playing", 12.0 - R.DT)
	a.state.chests.append({"pos": Vector2(reach - R.CHEST_HALF - 2, 300), "kind": "bolt"})
	a.state.chests.append({"pos": Vector2(reach + 5, 300), "kind": "bomb"})
	a.step([])
	var kinds: Array = a.state.chests.map(func(c: Dictionary) -> String: return c.kind)
	_expect("bolt" not in kinds and "bomb" in kinds, "covered chest is gone")

	# Survivors meet the closed curtain: a draw with no points, in both modes.
	for mode: String in ["versus", "last"]:
		a = _arena("mizu", mode)
		a.state.fighters[0].pos.x = 790.0
		a.state.fighters[1].pos.x = 810.0
		var killed := 0
		while a.state.phase == "playing":
			a.step([])
			for k: Dictionary in a.events:
				if k.type == "kill" and k.cause == "curtain":
					killed += 1
		_expect(a.state.phase == "roundover" and a.state.winner == -1 and killed == 2
				and a.state.fighters[0].score + a.state.fighters[1].score == 0, mode + ": closed curtain draws")

	# Caçada keeps its full clock with the curtain switched off.
	a = _arena("mizu", "headhunter")
	f = a.state.fighters[0]
	f.pos.x = 10.0
	_until(a, 1.0)
	_expect(f.alive and a.state.phase == "playing", "Caçada has no curtain")


func _replay() -> void:
	var a := Arena.new()
	var b := Arena.new()
	var settings := {"humans": 0, "bots": 4, "seed": 811, "map": "roots", "mode": "last"}
	a.setup(settings)
	b.setup(settings)
	var saved: Dictionary = a.state.duplicate(true)
	var matched := true
	var economy := true
	var plain := true
	for tick in 15 * R.HZ:
		a.step([])
		b.step([])
		if a.events != b.events or a.state != b.state:
			matched = false
		var total: int = a.state.arrows.size()
		for f: Dictionary in a.state.fighters:
			total += f.ammo.size()
		if total != 4:
			economy = false
		if not a.events.is_empty() and (not _plain(a.state) or not _plain(a.events)):
			plain = false
	_expect(matched, "identical seeds produce identical states and events")
	_expect(economy, "last-arrow economy is conserved across a full combat sequence")
	_expect(plain, "dynamic state and events retain string keys")
	_expect(saved.tick == 0 and saved.phase == "countdown", "deep snapshot stays isolated")
	_expect(bytes_to_var(var_to_bytes(a.state)) == a.state, "display state serializes losslessly")


# Returns how far one tick turned a fresh arrow beyond gravity, in radians.
func _bend(a: Arena, from: Vector2, heading: Vector2, owner := 0) -> float:
	a.state.arrows.clear()
	var arrow := a._combat._arrow(owner, "normal", from, heading.normalized() * R.SPEED)
	var straight: Vector2 = arrow.vel + Vector2(0, R.arrow_gravity("normal", R.DT) * R.DT)
	a._combat._projectiles()
	return straight.angle_to(arrow.vel)


func _seeking() -> void:
	var a := _arena()
	var rival: Dictionary = a.state.fighters[1]
	rival.pos = Vector2(400, 768)
	var turn := R.SEEK_TURN * R.DT
	var lift := Vector2.RIGHT.rotated(-0.3)
	_expect(is_equal_approx(_bend(a, Vector2(200, 768), lift), turn), "arrow bends toward a rival ahead")
	_expect(is_zero_approx(_bend(a, Vector2(200, 768), Vector2(1, -1))), "no bend outside the cone")
	_expect(is_zero_approx(_bend(a, Vector2(100, 768), lift)), "no bend beyond range")
	_expect(is_zero_approx(_bend(a, Vector2(600, 768), lift)), "no bend toward a rival behind")
	a.state.fighters[0].alive = false
	_expect(is_zero_approx(_bend(a, Vector2(200, 768), lift)), "the arrow of a dead archer flies straight")
	a.state.fighters[0].alive = true
	rival.alive = false
	_expect(is_zero_approx(_bend(a, Vector2(200, 768), lift)), "no bend toward the fallen")
	rival.alive = true
	var stuck := a._combat._arrow(0, "normal", Vector2(300, 768), Vector2.ZERO)
	stuck.stuck = true
	a._combat._projectiles()
	_expect(stuck.vel == Vector2.ZERO, "stuck arrows stay put")
	# Across the seam the rival is near, but the closing curtain lies between.
	rival.pos = Vector2(40, 768)
	var arrow := a._combat._arrow(0, "normal", Vector2(1500, 768), lift * R.SPEED)
	var before: Vector2 = arrow.vel
	a._combat._seek(arrow, 0.0)
	_expect(not arrow.vel.is_equal_approx(before), "bends across the seam without curtain")
	arrow.vel = before
	a._combat._seek(arrow, 30.0)
	_expect(arrow.vel == before, "never bends across the curtain seam")
	var wall := Arena.new()
	wall.setup({"humans": 2, "bots": 0, "map": "totem", "seed": 7})
	_run(wall, R.COUNTDOWN)
	var hidden := Vector2(1150, 425)
	wall.state.fighters[1].pos = hidden
	wall.state.fighters[0].pos = Vector2(100, 100)
	var path: Vector2 = hidden - Vector2(950, 425)
	_expect(not wall._map.solid(hidden) and not wall._map.clear_line(Vector2(950, 425), hidden)
			and is_zero_approx(_bend(wall, Vector2(950, 425), path.rotated(-0.3))), "no bend through walls")
	wall.state.fighters[1].pos = Vector2(1150, 275)
	_expect(wall._map.clear_line(Vector2(950, 275), Vector2(1150, 275))
			and is_equal_approx(_bend(wall, Vector2(950, 275), Vector2.RIGHT.rotated(0.3)), -turn), "bends in clear air over a wall")


## The ice fortress deals a different layout each round, its ice slides and
## its cracked ice gives way under an archer, dropping the arrows stuck in it.
func _ice_fortress() -> void:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "map": "ice", "seed": 21})
	var seen := {a.state.level: true}
	var repeats := 0
	for i in 40:
		var before: String = a.state.level
		a._round()
		seen[a.state.level] = true
		repeats += int(a.state.level == before)
		_expect(a.state.platforms == Maps.platforms(a.state.level), "ice: geometry follows the layout")
		for f: Dictionary in a.state.fighters:
			_expect(not a._map.blocked(f.pos, f.half) and a._map.blocked(f.pos + Vector2.DOWN, f.half),
					a.state.level + ": spawn on a platform")
	_expect(repeats == 0, "ice: a new layout every round")
	_expect(seen.size() == Maps.ARENAS.ice.size(), "ice: every layout is dealt (%d)" % seen.size())
	_expect(a.state.map == "ice" and Maps.ARENAS.ice.has(a.state.level), "ice: arena and layout in state")
	var single := Arena.new()
	single.setup({"humans": 2, "bots": 0, "map": "ice_hall", "seed": 21})
	single._round()
	_expect(single.state.level == "ice_hall", "single layouts keep their layout")

	# Smooth ice keeps most of the speed that stone stops at once.
	var slide := Arena.new()
	slide.setup({"humans": 2, "bots": 0, "map": "ice_storm", "seed": 3})
	_run(slide, R.COUNTDOWN)
	var skater: Dictionary = slide.state.fighters[0]
	var walker: Dictionary = slide.state.fighters[1]
	skater.pos = Vector2(800, 468)
	walker.pos = Vector2(425, 818)
	for f: Dictionary in [skater, walker]:
		f.vel = Vector2(300, 0)
	_run(slide, 12)
	_expect(slide._map.on_ice(skater.pos, skater.half) and not slide._map.on_ice(walker.pos, walker.half),
			"ice: feet tell ice from stone")
	_expect(skater.grounded and absf(skater.vel.x) > 150.0 and absf(walker.vel.x) < 1.0,
			"ice: slides %.0f, stone %.0f" % [skater.vel.x, walker.vel.x])

	# Cracked ice of the cave floor: a moment after an archer lands it breaks.
	var cave := Arena.new()
	cave.setup({"humans": 2, "bots": 0, "map": "ice_cave", "seed": 3})
	_run(cave, R.COUNTDOWN)
	var whole: Array = cave.state.platforms.duplicate()
	var crack := Vector2i(14, 16)
	_expect(cave._map.cells[crack.y * Maps.COLS + crack.x] == Maps.CRACK, "ice: the cave floor is cracked")
	_expect(not cave._map.safe_feet.has(Vector2(14.5, 16) * Maps.TILE), "ice: chests never sit on cracks")
	var arrow: Dictionary = cave._combat._arrow(1, "normal", Vector2(726, 797), Vector2.ZERO)
	arrow.stuck = true
	cave.state.arrows.append(arrow)
	var archer: Dictionary = cave.state.fighters[0]
	archer.pos = Vector2(750, 768)
	archer.vel = Vector2.ZERO
	# A full quiver leaves the stuck arrow where it is.
	archer.ammo = []
	for i in R.MAX_AMMO:
		archer.ammo.append("normal")
	cave.state.fighters[1].pos = Vector2(200, 468)
	var cracked := {}
	for i in R.CRACK_FUSE + 4:
		cave.step([])
		var e := _event(cave, "crack")
		if not e.is_empty():
			cracked = e
			_expect(arrow.vel.y > 0.0, "ice: the stuck arrow drops with the shards")
	_expect(not cracked.is_empty() and cracked.actor == -1, "ice: crack event")
	_expect(cave.state.broken != 0 and cave._map.cells[crack.y * Maps.COLS + crack.x] == 0, "ice: the cell is gone")
	_expect(cave.state.platforms != whole and cave.state.platforms == Maps.platforms("ice_cave", cave.state.broken),
			"ice: guests rebuild the broken geometry")
	_run(cave, 30)
	_expect(archer.pos.y > 800.0, "ice: the archer falls through")
	cave._round()
	_expect(cave.state.broken == 0 and cave._map.cells[crack.y * Maps.COLS + crack.x] == Maps.CRACK,
			"ice: cracks return next round")

	# The layout and the broken cells travel in every snapshot.
	var host := Protocol.new()
	var guest := Protocol.new()
	cave.state.broken = 5
	var bytes := host.encode(Protocol.SNAPSHOT, 9, {"state": cave.state, "events": [cracked]})
	var back := guest.decode(bytes)
	_expect(not back.is_empty() and back.state.level == "ice_cave" and back.state.broken == 5
			and back.events.size() == 1 and back.events[0].type == "crack", "ice: snapshot carries layout and cracks")



## Fixes asked for after the 14/12 playtest on the TV.
func _recording_fixes() -> void:
	# Two archers fire at each other a few ticks apart: both fall, no point.
	# The second shot is a bolt, which never clashes with the first arrow.
	var a := _arena()
	a.state.fighters[1].pos = Vector2(1400, 768)
	a.state.fighters[1].ammo = ["bolt"]
	a.step([{"shoot": true, "aim": Vector2.LEFT}])
	_run(a, 6)
	a.step([{}, {"shoot": true, "aim": Vector2.RIGHT}])
	var kills := 0
	for tick in 120:
		a.step([])
		for e: Dictionary in a.events:
			if e.type == "kill":
				kills += 1
		if a.state.phase != "playing":
			break
	_expect(kills == 2 and a.state.winner == -1 and a.state.phase == "roundover"
			and a.state.fighters[0].score + a.state.fighters[1].score == 0, "crossed shots kill both archers")
	# A clean kill with nothing coming back still scores at once.
	a = _arena()
	a.step([SHOT])
	_wait_for(a, "kill", 35)
	a.step([])
	_expect(a.state.phase == "roundover" and a.state.winner == 0, "a lone survivor with nothing incoming wins at once")
	# The arrow crosses the arena level instead of diving into the floor.
	a = _arena()
	a.state.fighters[1].pos = Vector2(1300, 768)
	a.step([SHOT])
	var start_y: float = a.state.arrows[0].pos.y
	_run(a, 20)
	_expect(a.state.arrows.size() == 1 and absf(a.state.arrows[0].pos.y - start_y) < 3.0
			and not a.state.arrows[0].stuck, "level shot stays level for its first stretch")
	# Holding more dodge buttons makes the dodge longer.
	var reach := []
	for buttons in [1, 2, 4]:
		a = _arena()
		var f: Dictionary = a.state.fighters[0]
		# Open floor to the right of x = 1150 and across the seam.
		f.pos = Vector2(1150, 768)
		a.state.fighters[1].pos = Vector2(800, 168)
		var input := {"dash": true, "move": Vector2.RIGHT}
		for n in range(2, buttons + 1):
			input["dash_%d" % n] = true
		a.step([input])
		var from: float = f.pos.x
		for tick in 60:
			a.step([])
		reach.append(fposmod(f.pos.x - from, Maps.WIDTH))
	_expect(reach[1] > reach[0] + 40.0 and reach[2] > reach[1] + 80.0, "more dodge buttons, longer dodge %s" % [reach])
	# Only the first R.DASH ticks of a long dodge catch arrows.
	a = _arena()
	var runner: Dictionary = a.state.fighters[0]
	a.step([{"dash": true, "move": Vector2.RIGHT, "dash_4": true, "dash_3": true, "dash_2": true}])
	_expect(a._runtime[0].dash_long == 3 * R.DASH_EXTRA and runner.invuln <= R.DASH * R.DT + 0.0001,
			"long dodge keeps the normal catch window")
	# A dropped arrow settles flat, never head down.
	a = _arena()
	var dropped := a._combat._arrow(0, "normal", Vector2(250, 700), Vector2.ZERO)
	dropped.angle = PI * 0.5
	a._combat._drop(dropped, 105.0)
	_run(a, 90)
	_expect(dropped.vel == Vector2.ZERO and (is_zero_approx(dropped.angle) or is_equal_approx(dropped.angle, PI)),
			"dropped arrow lies flat once it settles")


## Objective acceptance checks from the 14/12 comparative review (PROBLEMAS.md).
func _comparativo_checks() -> void:
	# #11: Entering at 300 u/s and releasing direction for 12 ticks: stone < 1, ice > 150.
	var stone := _arena()
	var sf: Dictionary = stone.state.fighters[0]
	sf.pos = Vector2(200, 768)
	sf.vel = Vector2(300.0, 0.0)
	sf.grounded = true
	_run(stone, 12)
	_expect(absf(sf.vel.x) < 1.0, "stone stops within 12 ticks from 300 u/s (got %.2f)" % sf.vel.x)
	var ice := Arena.new()
	ice.setup({"humans": 2, "bots": 0, "map": "ice_hall", "seed": 7})
	_run(ice, R.COUNTDOWN)
	var ifig: Dictionary = ice.state.fighters[0]
	# ice_hall row 8 cols 11..20 (x=550..1050, y=400) is slippery ice; feet at y=400 => center y=368.
	ifig.pos = Vector2(650, 368)
	ifig.vel = Vector2(300.0, 0.0)
	ifig.grounded = true
	ice.state.fighters[1].pos = Vector2(1300, 768)
	_run(ice, 12)
	_expect(absf(ifig.vel.x) > 150.0, "ice preserves glide above 150 u/s after 12 ticks (got %.2f)" % ifig.vel.x)
	ice.step([{"jump": true, "jump_held": true, "move": Vector2.LEFT}])
	_expect(not ifig.grounded and ifig.vel.y < -500.0, "jumping still responds while skidding on ice")

	# #3: Pressing into a wall caps fall speed at 155; releasing resumes free fall; jump kicks away.
	var w := Arena.new()
	w.setup({"humans": 2, "bots": 0, "map": "ice_hall", "seed": 7})
	_run(w, R.COUNTDOWN)
	var wf: Dictionary = w.state.fighters[0]
	# Right wall at x=1500 (cols 30..31 solid across rows 7..10, y=350..550).
	wf.pos = Vector2(1500 - R.HALF.x, 450)
	wf.vel = Vector2(0, 300)
	wf.grounded = false
	for _i in 10:
		w.step([{"move": Vector2.RIGHT}])
	_expect(wf.vel.y <= 155.1 and wf.vel.y > 0.0, "pressing into wall caps fall speed (got %.1f)" % wf.vel.y)
	for _i in 12:
		w.step([{}])
	_expect(wf.vel.y > 200.0, "releasing wall resumes free fall (got %.1f)" % wf.vel.y)
	wf.pos = Vector2(1500 - R.HALF.x, 450)
	wf.vel = Vector2(0, 120)
	wf.grounded = false
	w.step([{"move": Vector2.RIGHT}])
	w.step([{"jump": true, "jump_held": true, "move": Vector2.RIGHT}])
	_expect(wf.vel.x < -300.0 and wf.vel.y < -500.0, "wall jump pushes away from wall")

	# #4: Feet stay fixed when crouching and shots leave at bow height.
	var c := _arena()
	var cf: Dictionary = c.state.fighters[0]
	var feet_stand: float = cf.pos.y + cf.half.y
	var bow_stand: Vector2 = R.bow_point(cf)
	c.step([{"crouch": true}])
	var feet_crouch: float = cf.pos.y + cf.half.y
	_expect(is_equal_approx(feet_stand, feet_crouch) and cf.half == R.LOW, "feet height unchanged on crouch")
	var bow_crouch: Vector2 = R.bow_point(cf)
	_expect(bow_crouch.y > bow_stand.y + 10.0, "crouched bow lowers proportionally")
	c.step([{"crouch": true, "shoot": true, "aim": Vector2.RIGHT}])
	_expect(not c.state.arrows.is_empty() and absf(c.state.arrows[0].pos.y - bow_crouch.y) < 3.0,
			"arrow spawns at crouched bow height")

	# #12: With 0 arrows in versus, waiting passively never auto-generates ammo.
	var q := _arena()
	q.state.fighters[0].ammo.clear()
	q.state.fighters[1].pos = Vector2(1300, 768)
	_run(q, 2 * R.HZ)
	_expect(q.state.fighters[0].ammo.is_empty(), "versus never auto-refills empty quiver")
