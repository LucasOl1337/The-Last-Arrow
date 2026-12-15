extends SceneTree

const Arena := preload("res://sim/arena.gd")
const Replay := preload("res://render/replay.gd")
const R := Arena.R
var checks := 0
var failures := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1


func _team(count: int, hard: bool, stage := 1) -> Arena:
	var a := Arena.new()
	a.setup({"mode":"campaign", "humans":count, "bots":3, "hardcore":hard, "stage":stage, "seed":75})
	return a


func _steps(a: Arena, n: int) -> void:
	for t in n:
		a.step([])


func _run(count: int, hard: bool) -> void:
	var a := _team(count, hard)
	var s := a.state
	_check(s.fighters.size() == count and s.fighters.all(func(f): return f.human), "Equipe sem bots")
	for stage in range(1, 6):
		_check(s.round == stage and s.level == "rift%d" % stage and s.level == s.map, "Ordem das fases")
		_check(s.lives == (0 if hard else count + 2), "Reserva por fase")
		for wave in range(1, 4):
			_check(s.phase == "countdown" and s.wave == wave and s.hazards.is_empty(), "Onda limpa")
			_check(s.chests.size() in [1,2,3], "Baú acessível")
			_steps(a, R.COUNTDOWN)
			_check(s.phase == "playing" and s.monsters.size() >= count + int(hard), "Onda escalonada")
			var ids := {}
			for m in s.monsters:
				_check(not ids.has(m.id) and not a._map.blocked(m.pos, Vector2.ONE * m.radius), "Portal fora da parede")
				ids[m.id] = true
			if stage == 5 and wave == 3:
				_check(s.monsters[0].kind == "queen" and s.monsters[0].hp >= 10, "Rainha na onda final")
			_steps(a, 123)
			# Force lethal damage here to exercise every transition; the combat
			# and live-input tests cover dealing the individual blows.
			for m in s.monsters:
				m.hp = 0
			a.step([])
		if stage < 5:
			_check(s.phase == "roundover" and not s.cleared, "Transição de fase")
			_steps(a, R.ROUND_OVER)
	_check(s.phase == "matchover" and s.cleared and s.winner == -1, "Vitória coletiva")
	var finished := s.duplicate(true)
	a.step([])
	_check(s == finished, "Fim imutável")
	a.setup({"mode":"versus", "humans":2, "bots":0})
	_steps(a, R.COUNTDOWN + 2)
	_check(not a.state.has("monsters") and a.state.phase == "playing", "Retorno ao PvP")


func _deaths() -> void:
	var a := _team(1, false)
	_steps(a, R.COUNTDOWN + 2)
	var f: Dictionary = a.state.fighters[0]
	for remaining in [2,1,0]:
		f.invuln = 0.0
		a._combat.hazard(f)
		a.step([])
		_check(not f.alive and f.respawn > 0 and a.state.lives == remaining, "Consome só uma vida")
		_steps(a, R.RESPAWN)
		var pickups := a.events.filter(func(e): return e.type == "pickup" and e.actor == f.id)
		_check(f.alive and f.invuln > 0 and f.ammo.size() == 3 + pickups.size(), "Retorno protegido")
	f.invuln = 0.0
	a._combat.hazard(f)
	a.step([])
	_check(a.state.phase == "matchover" and not a.state.cleared, "Sem reserva")
	a = _team(2, true)
	_steps(a, R.COUNTDOWN + 2)
	f = a.state.fighters[1]
	f.invuln = 0.0
	a._combat.hazard(f)
	a.step([])
	_check(not f.alive and f.respawn == 0 and a.state.phase == "playing", "Aguarda aliado")
	a.state.monsters.clear()
	a.step([])
	_check(f.alive and a.state.wave == 2, "Resgate na próxima onda")
	_steps(a, R.COUNTDOWN)
	a._phase_ticks = 1
	a.step([])
	_check(a.state.phase == "matchover" and not a.state.cleared, "Tempo esgotado")


func _load() -> void:
	var a := _team(4, true, 5)
	_steps(a, R.COUNTDOWN)
	for wave in 2:
		a.state.monsters.clear()
		a.step([])
		_steps(a, R.COUNTDOWN)
	var replay := Replay.new()
	var peak := 0
	var start := Time.get_ticks_usec()
	for tick in 3600:
		for f in a.state.fighters:
			f.invuln = 1.0
		a.step([])
		replay.record(a.state, a.events)
		peak = maxi(peak, a.state.hazards.size())
	var duration := Time.get_ticks_usec() - start
	print("Rainha Hardcore, 4 alvos protegidos, 3600 ticks + replay: %.1f us/tick; pico de %d projéteis." % [duration / 3600.0, peak])
	_check(peak > 0 and a.state.phase == "playing", "Ataques em tempo real")


## Deterministic playthrough using commands only, not the forced transitions above.
## This pilot is test-only: campaign seats are always reserved for humans.
func _playthrough() -> void:
	var a := Arena.new()
	a.setup({"mode":"campaign", "humans":1, "characters":["storm"], "seed":75})
	var s := a.state
	var f: Dictionary = s.fighters[0]
	var queen_down := false
	while s.phase != "matchover" and s.tick < 60000:
		var input := {}
		if s.phase == "playing" and f.alive:
			var v := Vector2(9999, 9999)
			for mob in s.monsters:
				var delta := Arena.Maps.delta(f.pos, mob.pos)
				if delta.length() < v.length():
					v = delta
			var aim := Vector2.from_angle(snappedf(v.angle(), PI / 4)).round()
			var dist := v.length()
			var jump: bool = v.y < -35 or s.tick % 185 < 16
			var danger := false
			for h in s.hazards:
				if Arena.Maps.delta(f.pos, h.pos).length() < 62:
					danger = true
			input = {"move":Vector2(signf(v.x) if absf(v.x) > 28 else 0.0, 0),
					"aim":aim, "directional":true, "jump":jump and f.grounded, "jump_held":jump,
					"shoot":dist < 370 and dist > 89 and aim.normalized().dot(v.normalized()) > .98 and s.tick % 12 == 0,
					"melee":dist < 96 and s.tick % 4 == 0, "ult":dist < 119 and s.tick % 6 == 0,
					"dash":danger and f.invuln < .01}
		a.step([input])
		for event in a.events:
			if event.type == "mob_down" and event.kind == "queen":
				queen_down = true
	_check(queen_down and s.cleared, "Piloto solo: vencer as quinze ondas apenas por comandos")


func _initialize() -> void:
	_playthrough()
	for count in range(1,5):
		for hard in [false, true]:
			_run(count, hard)
	_deaths()
	_load()
	print("Campanha: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)
