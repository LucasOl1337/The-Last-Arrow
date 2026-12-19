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
	_aim_and_ammo()
	_duels()
	_abilities()
	_sol_wings()
	_repeated_heroes()
	_treasure_and_modes()
	_covered_opponent()
	_curtain()
	_seeking()
	_replay()
	_ice_fortress()
	_recording_fixes()
	_comparativo_checks()
	_dodge_rules()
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


func _movement() -> void:
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	a.step([DASH])
	_run(a, 7, [RIGHT])
	a.step([JUMP])
	_expect(not _event(a, "boost").is_empty() and f.vel.x > 750.0 and f.vel.y < -770.0, "dash jump")
	# A super jump is a jump-cancel: the dodge, its catch and its guard end there.
	_expect(a._runtime[0].dash == 0 and f.invuln == 0.0 and is_equal_approx(f.dash_cd, R.DASH_REST + 2 * R.DT),
			"a super jump ends the dodge and its catch")
	a.step([JUMP])
	_expect(_event(a, "boost").is_empty() and _event(a, "jump").is_empty(), "no second jump")
	a.step([DASH])
	_expect(_event(a, "dash").is_empty() and f.vel.y >= -R.JUMP_CUT, "cooldown and variable jump height")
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
	a.step([{"jump_held": true}])
	_expect(not _event(a, "boost").is_empty() and f.action != "dash" and f.vel.x > R.HEROES.mizu.run,
			"a jump pressed with the dodge is kept and launches a super jump")
	a = _arena()
	f = a.state.fighters[0]
	f.pos = Vector2(233, 625)
	f.grounded = false
	a.step([DASH])
	a.step([JUMP])
	# Against a wall the jump is a wall jump and the dodge keeps catching.
	_expect(f.vel.x == -R.WALL_KICK and f.vel.y < -780.0 and a._runtime[0].dash > 0,
			"a wall jump during a dodge leaves the dodge going")
	a = _arena()
	f = a.state.fighters[0]
	f.pos = Vector2(233, 625)
	f.grounded = false
	f.vel.y = 450.0
	_run(a, 2, [RIGHT])
	_expect(f.vel.y < 450.0 and f.pos.x == 233, "wall collision brakes the fall")
	_run(a, 5, [RIGHT])
	_expect(f.vel.y <= R.WALL_SLIDE and f.pos.x == 233, "wall slide")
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
		# Gravity already pulls the arrow on the tick it leaves the bow.
		var expected: Vector2 = Vector2.RIGHT * R.SPEED + (f.vel * R.HEROES[hero].inherit).limit_length(R.INHERIT_CAP) \
				+ Vector2(0, R.arrow_gravity("normal", R.DT) * R.DT)
		_expect(arrow.vel.is_equal_approx(expected), hero + ": capped vector inheritance")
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
	e = _wait_for(a, "kill", 5)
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
	# The kill lands TWITCH ticks after the hit: the window for a twitch catch.
	_expect(_wait_for(a, "kill", 15 + R.TWITCH).get("cause") == "arrow", "projectile crosses seam")


func _abilities() -> void:
	var a := _arena()
	a.state.fighters[1].pos.x = 258
	a.step([ULT])
	_expect(_event(a, "ult").get("kind") == "mizu" and a.state.echoes.size() == 1, "Mizu telegraphs echo")
	_expect(_wait_for(a, "kill", 30).get("cause") == "mizu", "Mizu lunge")
	a = _arena()
	a.state.fighters[1].pos.x = 500
	a.step([ULT])
	_run(a, 60)
	_expect(is_equal_approx(a.state.fighters[0].pos.x, 388.0) and a.state.fighters[1].alive
			and a.state.fighters[0].ult_cd == 0.0 and a.state.echoes.size() == 1,
			"lunge travels 288 px (+20%), shadow waits without cooldown or premature launch")
	a.step([{"ult": true}])
	_expect(_event(a, "echo").get("actor") == 0 and a.state.fighters[0].ult_cd > 9.5,
			"2nd press launches echo along saved lane when neutral and starts cooldown")
	_expect(_wait_for(a, "kill", R.ECHO_TRAVEL).get("cause") == "echo", "shadow eliminates rival along lane")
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
	# Hold the rival in place, inside the stone, so it cannot fall on Storm.
	for i in R.HEROES.storm.impact - 1:
		a.state.fighters[1].pos = Vector2(300, 630)
		a.state.fighters[1].vel = Vector2.ZERO
		a.step([])
	a.state.fighters[1].pos = Vector2(300, 630)
	a.state.fighters[1].vel = Vector2.ZERO
	a.step([])
	_expect(not _event(a, "explosion").is_empty() and a.state.fighters[1].alive,
			"stone inside the radius shields from the discharge")
	_run(a, 60)
	a.step([ULT])
	_expect(_event(a, "ult").is_empty(), "cooldown holds after the discharge")


## Sol · Asas do Eclipse: 6 s de voo solar, batida no ar, planar, mergulho e dash aéreo curto/longo.
func _sol_wings() -> void:
	var a := _arena("sol")
	var f: Dictionary = a.state.fighters[0]
	f.pos = Vector2(800, 320)
	f.grounded = false
	f.vel = Vector2(0, 300)
	a.step([ULT])
	_expect(float(f.get("sol_wings", 0.0)) > 5.5 and f.ult_cd == 0.0,
			"Sol ULT ativa Asas do Eclipse sem iniciar cooldown antes de acabar")
	_expect(f.vel.y < -500.0, "Ativar asas no ar dá impulso para cima")
	# Espera encerrar o lock de ult (12 ticks) e começar a cair para testar batida de asas no ar.
	_run(a, 45)
	f.pos = Vector2(800, 320)
	f.grounded = false
	f.vel = Vector2(0, 420)
	a.step([JUMP])
	_expect(f.vel.y <= -R.SOL_FLAP_VEL + 50.0, "Sol bate asas no ar com Pulo")
	# Espera a animação de flap passar e testa o modo Planar segurando Pulo caindo.
	_run(a, 24)
	f.pos = Vector2(800, 260)
	f.grounded = false
	f.vel = Vector2(0, 620)
	for i in 20:
		a.step([{"jump_held": true, "move": Vector2.RIGHT}])
	_expect(f.get("sol_glide", false) and f.vel.y <= R.SOL_GLIDE_FALL + 5.0 and f.vel.y > 0.0,
			"Segurar Pulo caindo ativa Planar e freia a queda até SOL_GLIDE_FALL")
	# Segurar Baixo cancela o Planar e entra em mergulho.
	a.step([{"jump_held": true, "move": Vector2.DOWN}])
	_expect(not f.get("sol_glide", false) and f.get("sol_dive", false),
			"Segurar Baixo cancela o Planar e ativa mergulho")
	# Dash aéreo curto (1 botão) durante o voo.
	f.pos = Vector2(600, 320)
	f.grounded = false
	f.dash_cd = 0.0
	a.step([{"dash": true, "move": Vector2(1, -0.5)}])
	_expect(f.action == "dash" and int(f.get("dash_buttons", 0)) == 1 and not f.get("sol_glide", false),
			"Sol executa dash aéreo curto voando")
	var short_start: Vector2 = f.pos
	_run(a, R.DASH)
	var short_dist := short_start.distance_to(f.pos)
	# Dash aéreo longo (4 botões juntos) durante o voo percorre mais distância.
	f.pos = Vector2(600, 320)
	f.grounded = false
	f.vel = Vector2.ZERO
	f.dash_cd = 0.0
	a.step([{"dash": true, "dash_4": true, "dash_held": true, "move": Vector2.RIGHT}])
	_expect(f.action == "dash" and int(f.get("dash_buttons", 0)) == 4,
			"Sol executa dash aéreo longo (4 botões) voando")
	var long_start: Vector2 = f.pos
	_run(a, R.DASH + 3 * R.DASH_EXTRA)
	var long_dist := long_start.distance_to(f.pos)
	_expect(long_dist > short_dist * 1.4, "Dash aéreo longo alcança bem mais longe que o curto")
	# Ao encerrar os 6 s, asas apagam e o cooldown começa.
	_run(a, R.SOL_WINGS_DURATION)
	_expect(float(f.get("sol_wings", 0.0)) == 0.0 and f.ult_cd > 0.0,
			"Ao terminar Asas do Eclipse inicia o cooldown da ULT")


## Official roster holds Mizu, Storm and Sol.
func _repeated_heroes() -> void:
	_expect(R.ROSTER == ["mizu", "storm", "sol"], "roster holds Mizu, Storm and Sol")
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
	# Just past one dodge tick (15.5 units) from the seam of the curtain.
	f.pos = Vector2(Maps.WIDTH - reach - R.HALF.x - 20.0, 768)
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
	var eclipse := Arena.new()
	eclipse.setup({"humans": 2, "bots": 0, "map": "eclipse", "seed": 21})
	var seen_eclipse := {eclipse.state.level: true}
	var eclipse_repeats := 0
	for i in 30:
		var before_e: String = eclipse.state.level
		eclipse._round()
		seen_eclipse[eclipse.state.level] = true
		eclipse_repeats += int(eclipse.state.level == before_e)
		_expect(eclipse.state.platforms == Maps.platforms(eclipse.state.level), "eclipse: geometry follows the layout")
		for f: Dictionary in eclipse.state.fighters:
			_expect(not eclipse._map.blocked(f.pos, f.half) and eclipse._map.blocked(f.pos + Vector2.DOWN, f.half),
					eclipse.state.level + ": spawn on a platform")
	_expect(eclipse_repeats == 0, "eclipse: a new layout every round")
	_expect(seen_eclipse.size() == Maps.ARENAS.eclipse.size(), "eclipse: every layout is dealt (%d)" % seen_eclipse.size())
	_expect(eclipse.state.map == "eclipse" and Maps.ARENAS.eclipse.has(eclipse.state.level), "eclipse: arena and layout in state")
	var single := Arena.new()
	single.setup({"humans": 2, "bots": 0, "map": "falls", "seed": 21})
	single._round()
	_expect(single.state.level == "falls", "single arenas keep their layout")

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
	_run(cave, 20)
	_expect(Maps.delta(Vector2(750, 768), archer.pos).y > 32.0, "ice: the archer falls through")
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
	# Proportional jump height (#12): clears 3-tile ledges on Ice Fortress without dash.
	var ice_jump := Arena.new()
	ice_jump.setup({"humans": 2, "bots": 0, "characters": ["mizu", "storm"], "map": "ice_hall", "seed": 7})
	_run(ice_jump, R.COUNTDOWN)
	for slot in [0, 1]:
		var jf: Dictionary = ice_jump.state.fighters[slot]
		# Open column x = 300 on ice_hall floor (y = 800, clear above).
		jf.pos = Vector2(300, 800 - R.HALF.y)
		jf.vel = Vector2.ZERO
		jf.grounded = true
		var jump_y: float = jf.pos.y
		var peak := 0.0
		for tick in 80:
			var ins := [{}, {}]
			ins[slot] = {"jump": tick == 0, "jump_held": true}
			ice_jump.step(ins)
			peak = maxf(peak, jump_y - jf.pos.y)
		_expect(peak >= 3.1 * Maps.TILE and peak <= 3.8 * Maps.TILE,
				"%s proportional jump clears 3-tile ledges (%.2f tiles)" % [jf.hero, peak / Maps.TILE])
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
	_expect(wf.vel.y <= 155.1 and wf.vel.y > 0.0 and wf.wall == 1,
			"pressing into wall caps fall speed and exposes wall=1 (got vel=%.1f wall=%d)" % [wf.vel.y, wf.wall])
	for _i in 12:
		w.step([{}])
	_expect(wf.vel.y > 200.0 and wf.wall == 0, "releasing wall resumes free fall and clears wall (got %.1f)" % wf.vel.y)
	wf.pos = Vector2(1500 - R.HALF.x, 450)
	wf.vel = Vector2(0, 120)
	wf.grounded = false
	w.step([{"move": Vector2.RIGHT}])
	# Wall-coyote: pressing away briefly before Jump still executes a clean wall kick.
	for _i in 3:
		w.step([{"move": Vector2.LEFT}])
	w.step([{"jump": true, "jump_held": true, "move": Vector2.LEFT}])
	_expect(wf.vel.x < -300.0 and wf.vel.y < -500.0, "wall jump pushes away from wall even with brief wall-coyote")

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


## Open ground: only the floor row 16 (top at y = 800), nothing else.
func _open(hero := "mizu") -> Arena:
	var a := _arena(hero)
	var cells := PackedByteArray()
	cells.resize(Maps.COLS * Maps.ROWS)
	for c in Maps.COLS:
		cells[16 * Maps.COLS + c] = Maps.STONE
	a._map.cells = cells
	var f: Dictionary = a.state.fighters[0]
	f.pos = Vector2(400, 768)
	f.vel = Vector2.ZERO
	a.state.fighters[1].pos = Vector2(1200, 768)
	a.step([])
	return a


## The dodge rules of the classic arena (TowerFall), at 60 fps = 2 ticks a frame.
func _dodge_rules() -> void:
	# Stall: holding the button at the end keeps the dodge 5 more frames, still.
	var a := _open()
	var f: Dictionary = a.state.fighters[0]
	a.step([{"dash": true, "dash_held": true, "move": Vector2.RIGHT}])
	var ticks := 1
	var still := true
	while f.action == "dash" and ticks < 200:
		a.step([{"dash_held": true}])
		ticks += 1
		if a._runtime[0].dash_stall and (f.vel != Vector2.ZERO or not f.dash_stall):
			still = false
	_expect(ticks == R.DASH + R.DASH_STALL + 1 and still, "a held dodge stalls in place for 5 frames (%d ticks)" % ticks)
	a = _open()
	f = a.state.fighters[0]
	a.step([{"dash": true, "dash_held": true, "move": Vector2.RIGHT}])
	_run(a, R.DASH + 2, [{"dash_held": true}])
	_expect(f.action == "dash" and f.dash_stall, "stalling")
	a.step([{}])
	_expect(f.action != "dash" and not f.dash_stall and is_equal_approx(f.dash_cd, R.DASH_REST),
			"letting go ends the stall and starts the rest")

	# Cooldown: 20 + 25 = 45 frames between full dodges, 2 + 25 = 27 with a cancel at once.
	for cancel in [false, true]:
		a = _open()
		f = a.state.fighters[0]
		a.step([{"dash": true, "move": Vector2.RIGHT}])
		var again := -1
		for t in range(1, 200):
			var press: bool = (cancel and t == R.DASH_CANCEL) or f.action != "dash"
			a.step([{"dash": press, "move": Vector2.LEFT}])
			if not _event(a, "dash").is_empty():
				again = t
				break
		var frames := 27 if cancel else 45
		_expect(again == frames * 2, "next dodge %d frames after the start%s (%d ticks)"
				% [frames, " with a cancel" if cancel else "", again])

	# A cancel from the 2nd frame; a press in the 1st frame is the same press.
	a = _open()
	f = a.state.fighters[0]
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	_expect(f.action == "dash", "two presses in one frame are one dodge")
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	_expect(f.action != "dash" and f.vel.x > 1500.0, "a cancel in the 2nd frame keeps the burst (%.0f u/s)" % f.vel.x)

	# No limit in the air: only the cooldown.
	a = _open()
	f = a.state.fighters[0]
	f.pos = Vector2(400, 150)
	f.grounded = false
	a._runtime[0].coyote = 0
	var dodges := 0
	for t in 300:
		a.step([{"dash": f.action != "dash", "move": Vector2.UP if t % 2 == 0 else Vector2.RIGHT}])
		if not _event(a, "dash").is_empty():
			dodges += 1 if not f.grounded else 0
		if f.grounded:
			break
	_expect(dodges >= 3, "dodges in the air are only limited by the cooldown (%d in one fall)" % dodges)

	# Catch: the archer holds still until the dodge is over.
	a = _open()
	f = a.state.fighters[0]
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	a._combat._arrow(1, "normal", f.pos + Vector2(120, 0), Vector2.LEFT * R.SPEED)
	_run(a, 5)
	var spot: Vector2 = f.pos
	_expect(f.catches == 1 and f.catch_lock and f.vel == Vector2.ZERO and f.ammo.size() == 4, "a catch locks the archer")
	_run(a, R.DASH)
	_expect(f.pos == spot and not f.catch_lock and f.action != "dash", "held in place until the dodge ends")

	# Twitch catch: a dodge within 3 frames of the hit still catches.
	for late in [R.TWITCH, R.TWITCH + 1]:
		a = _open()
		f = a.state.fighters[0]
		f.ammo = ["normal"]
		a._combat._arrow(1, "normal", f.pos + Vector2(-60, 0), Vector2.RIGHT * R.SPEED)
		var hit := -1
		for t in 30:
			a.step([])
			if a._runtime[0].twitch > 0:
				hit = t
				break
		_run(a, late - 1)
		a.step([{"dash": true, "move": Vector2.UP}])
		if late <= R.TWITCH:
			_expect(hit >= 0 and f.alive and f.catches == 1 and f.ammo.size() == 2 and f.catch_lock,
					"twitch catch %d ticks after the hit" % late)
		else:
			_expect(hit >= 0 and not f.alive and f.catches == 0, "too late for a twitch catch")
	a = _open()
	f = a.state.fighters[0]
	a._combat._arrow(1, "normal", f.pos + Vector2(-60, 0), Vector2.RIGHT * R.SPEED)
	var died := -1
	var struck := -1
	for t in 40:
		a.step([])
		if struck < 0 and a._runtime[0].twitch > 0:
			struck = t
		if not f.alive:
			died = t
			break
	_expect(struck >= 0 and died - struck == R.TWITCH, "an unanswered hit lands 3 frames later (%d)" % (died - struck))

	# Guard: a dodge glances off blades, but a stomp still lands.
	a = _open()
	f = a.state.fighters[0]
	a.step([{"dash": true, "move": Vector2.UP}])
	a._combat._hit(f, 1, "melee")
	_expect(not a._combat.hits.has(0), "a dodge glances off a blade")
	a._combat._hit(f, 1, "stomp")
	_expect(a._combat.hits.has(0), "a stomp lands on a dodging archer")
	a = _open()
	var top: Dictionary = a.state.fighters[1]
	f = a.state.fighters[0]
	top.pos = f.pos + Vector2(0, -150)
	top.grounded = false
	a._runtime[1].coyote = 0
	var stomped := false
	for t in 12:
		# The archer below dodges down into the floor: dodging, but in place.
		a.step([{"dash": t == 2, "move": Vector2.DOWN if t == 2 else Vector2.ZERO},
				{"dash": t == 0, "move": Vector2.DOWN}])
		if _event(a, "kill").get("cause", "") == "stomp":
			stomped = true
			break
	_expect(stomped and not f.alive, "a dodge downward stomps, even onto a dodging archer")

	# Shooting, melee and ultimate all work during a dodge.
	a = _open()
	f = a.state.fighters[0]
	a.step([{"shoot": true, "shoot_held": true, "aim": Vector2.RIGHT}])
	_run(a, 3, [{"shoot_held": true, "aim": Vector2.RIGHT}])
	_expect(f.charging, "drawing")
	a.step([{"dash": true, "shoot_held": true, "move": Vector2.UP, "aim": Vector2.RIGHT}])
	_expect(f.action == "dash" and f.charging, "a dodge keeps the bow drawn")
	a.step([{"aim": Vector2.RIGHT}])
	_expect(f.action == "dash" and a.state.arrows.size() == 1 and f.ammo.size() == 2,
			"releasing the bow mid-dodge fires without interrupting the dodge")
	a.step([{"shoot": true, "aim": Vector2.LEFT}])
	_expect(f.action == "dash" and a.state.arrows.size() == 1, "shot recovery still applies mid-dodge")
	_run(a, R.HEROES.mizu.shot, [{}])
	a.step([{"shoot": true, "aim": Vector2.LEFT}])
	_expect(f.action == "dash" and a.state.arrows.size() == 2 and f.ammo.size() == 1,
			"a fresh shot can start and fire mid-dodge")

	# Melee mid-dodge cancels into the attack while keeping dash momentum.
	a = _open()
	f = a.state.fighters[0]
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	_run(a, 2)
	a.step([{"melee": true, "aim": Vector2.RIGHT}])
	_expect(f.action == "melee" and not _event(a, "melee").is_empty() and f.vel.x > R.HEROES.mizu.run,
			"melee fires mid-dodge carrying dash momentum (%.0f u/s)" % f.vel.x)

	# Ultimate mid-dodge fires immediately for every hero.
	for hero: String in ["mizu", "storm"]:
		a = _open(hero)
		f = a.state.fighters[0]
		a.step([{"dash": true, "move": Vector2.RIGHT}])
		_run(a, 2)
		a.step([{"ult": true, "aim": Vector2.RIGHT}])
		_expect(f.action == "ult" and not _event(a, "ult").is_empty(),
				hero + ": ultimate activates mid-dodge")

	# Four-trigger chord: staggered triggers within DASH_CHORD boost distance instead of cancelling.
	a = _open()
	f = a.state.fighters[0]
	var x_single: float = f.pos.x
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	_run(a, R.DASH + 10)
	var single_dist: float = f.pos.x - x_single
	a = _open()
	f = a.state.fighters[0]
	var x_chord: float = f.pos.x
	a.step([{"dash": true, "dash_held": true, "move": Vector2.RIGHT}])
	a.step([{"dash_held": true, "move": Vector2.RIGHT}])
	a.step([{"dash": true, "dash_held": true, "dash_2": true, "move": Vector2.RIGHT}])
	a.step([{"dash_held": true, "dash_2": true, "move": Vector2.RIGHT}])
	a.step([{"dash": true, "dash_held": true, "dash_2": true, "dash_3": true, "move": Vector2.RIGHT}])
	a.step([{"dash": true, "dash_held": true, "dash_2": true, "dash_3": true, "dash_4": true, "move": Vector2.RIGHT}])
	_expect(f.action == "dash" and a._runtime[0].dash_buttons == 4,
			"staggered 4-trigger press builds chord instead of cancelling")
	_run(a, R.DASH + 3 * R.DASH_EXTRA + 10)
	var chord_dist: float = f.pos.x - x_chord
	_expect(chord_dist > single_dist * 2.1 and chord_dist < single_dist * 2.8,
			"4-trigger chord boosts reach cleanly (%.0f vs %.0f)" % [chord_dist, single_dist])

	# Super jump keeps the dodge speed; a hyper jump (cancel, then jump) goes a little further.
	var reach := {}
	for kind in ["run", "super", "hyper"]:
		a = _open()
		f = a.state.fighters[0]
		if kind == "run":
			_run(a, 12, [RIGHT])
		var x0: float = f.pos.x
		a.step([{"dash": kind != "run", "jump": kind == "run", "jump_held": true, "move": Vector2.RIGHT}])
		for t in range(1, 200):
			var inp := {"move": Vector2.RIGHT, "jump_held": true}
			if kind == "super" and t == 4:
				inp.jump = true
			if kind == "hyper" and t == 2:
				inp.dash = true
			if kind == "hyper" and t == 4:
				inp.jump = true
			a.step([inp])
			if t > 6 and f.grounded:
				break
		reach[kind] = f.pos.x - x0
	_expect(reach.super > reach.run * 1.3 and reach.hyper > reach.super and reach.hyper < reach.super * 1.25,
			"super jump %.0f, hyper %.0f, running jump %.0f" % [reach.super, reach.hyper, reach.run])

	# Stored jump: a press in the air during a dodge waits for the floor (12 frames).
	a = _open()
	f = a.state.fighters[0]
	f.pos = Vector2(400, 700)
	f.grounded = false
	a._runtime[0].coyote = 0
	a.step([{"dash": true, "move": Vector2(1, 1)}])
	a.step([{"jump": true, "jump_held": true}])
	var launched := false
	for t in R.DASH_STORE:
		a.step([{"jump_held": true}])
		if not _event(a, "boost").is_empty():
			launched = true
			break
	_expect(launched and f.vel.x > R.HEROES.mizu.run, "a jump stored in the air launches on landing")

	# Down from the top of a full jump: a full dodge lands later than falling,
	# a cancelled one sooner.
	for hero: String in R.ROSTER:
		var land := {}
		for kind in ["fall", "dodge", "cancel"]:
			a = _open(hero)
			f = a.state.fighters[0]
			a.step([JUMP])
			var t := 1
			while f.vel.y < 0.0:
				a.step([{"jump_held": true}])
				t += 1
			for i in 200:
				var inp := {}
				if kind != "fall" and i == 0:
					inp = {"dash": true, "move": Vector2.DOWN}
				if kind == "cancel" and i == 2:
					inp = {"dash": true}
				a.step([inp])
				t += 1
				if f.grounded:
					break
			land[kind] = t
		_expect(land.dodge > land.fall and land.dodge < land.fall * 1.35 and land.cancel < land.fall,
				hero + ": down from a full jump: fall %d, dodge %d, cancelled %d ticks" % [land.fall, land.dodge, land.cancel])
