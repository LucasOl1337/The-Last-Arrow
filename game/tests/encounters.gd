extends SceneTree

## Compare all 120 openings on untouched terrain. Pass -- --drive for a
## second sample: play each stage independently with a chest-seeking party.
const Arena := preload("res://sim/arena.gd")
const Maps := Arena.Maps
const R := Arena.R
const WATCH := 5 * R.HZ
var failures := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failures += 1


func _start(stage: int, count: int, hard: bool) -> Arena:
	var a := Arena.new()
	a.setup({"mode":"campaign", "stage":stage, "humans":count, "hardcore":hard,
			"seed":101 * stage + 37 * count, "characters":["mizu", "storm", "mizu", "storm"]})
	return a


func _openings(hard: bool) -> void:
	var idle := 0
	var early := 0
	var pileup := 0
	var kit := 0
	var contact := 0
	var spread := 0
	var count := 0
	var earliest := WATCH
	for stage in range(1, 6):
		for size in range(1, 5):
			var a := _start(stage, size, hard)
			var s := a.state
			for wave in range(1, 4):
				count += 1
				var name := "%d.%d (%d, hard=%s)" % [stage, wave, size, hard]
				var nearby := false
				var lane := false
				var targets := {}
				for m in s.monsters:
					var best := INF
					var nearest := -1
					for f in s.fighters:
						var distance := Maps.delta(m.pos, f.pos).length()
						if distance < best:
							nearest = f.id
							best = distance
						lane = lane or (distance < 440 and a._map.clear_line(m.pos, f.pos))
					targets[nearest] = true
					_check(best >= 190, "Portal colado: " + name)
				for c in s.chests:
					for f in s.fighters:
						var distance := Maps.delta(c.pos, f.pos).length()
						nearby = nearby or (distance <= 250 and a._map.clear_line(c.pos, f.pos))
				_check(s.monsters.size() >= size, "Formação incompleta: " + name)
				_check(nearby, "Faltou uma rota curta de abastecimento: " + name)
				_check(targets.size() == size, "Portais concentrados no mesmo arqueiro: " + name)
				kit += int(nearby)
				spread += int(targets.size() == size)
				contact += int(lane)
				for tick in R.COUNTDOWN:
					a.step([])
				var first := WATCH
				var peak := 0
				for tick in WATCH:
					a.step([])
					var tells := 0
					for m in s.monsters:
						tells += int(m.warn > 0)
					if tells:
						first = mini(first, tick)
					if tick < 2 * R.HZ:
						peak = maxi(peak, tells)
					if s.fighters.any(func(f): return not f.alive):
						earliest = mini(earliest, tick)
						early += int(tick < 2 * R.HZ)
						break
				if first >= 3 * R.HZ and "--detail" in OS.get_cmdline_user_args():
					print(name, " first=", first * R.DT, " positions=", s.monsters.map(func(m): return m.pos))
				idle += int(first >= 3 * R.HZ)
				pileup += int(peak >= 3)
				# Advance a fresh copy to keep identical starting positions.
				if wave < 3:
					a = _start(stage, size, hard)
					s = a.state
					for previous in wave:
						for tick in R.COUNTDOWN:
							a.step([])
						s.monsters.clear()
						a.step([])
	_check(early == 0, "Queda sem tempo de reação na abertura")
	_check(pileup == 0, "Três avisos simultâneos na abertura")
	_check(contact >= count - 2, "Poucas linhas de tiro na abertura")
	print("hard=%s n=%d line<440=%d kit<=250=%d split=%d first_warn>=3s=%d triple_warn<2s=%d death<2s=%d first_death=%.2fs" % [hard, count, contact, kit, spread, idle, pileup, early, earliest * R.DT])


## A deliberately limited input sampler; no state edits or perfect dodges.
func _order(a: Arena, f: Dictionary) -> Dictionary:
	var s := a.state
	var aim := Vector2(1000, 0)
	for m in s.monsters:
		var d := Maps.delta(f.pos, m.pos)
		if d.length() < aim.length():
			aim = d
	var move := aim
	for c in s.chests:
		var d := Maps.delta(f.pos, c.pos)
		if aim.length() > 155 and d.length() < minf(260, move.length()) and a._map.clear_line(f.pos, c.pos):
			move = d
	var evade := false
	for h in s.hazards:
		evade = evade or Maps.delta(f.pos, h.pos).length() < 96
	var axis := signf(move.x) if absf(move.x) > 34 else 0.0
	var jump: bool = move.y < -48 or (s.tick + 43 * f.id) % 210 < 26
	var snapped := Vector2.from_angle(snappedf(aim.angle(), PI / 4)).round()
	return {"move":Vector2(axis, 0), "directional":true, "aim":snapped,
			"jump":jump and f.grounded, "jump_held":jump, "dash":evade,
			"shoot":aim.length() > 92 and aim.length() < 460 and snapped.normalized().dot(aim.normalized()) > .97,
			"melee":aim.length() < 104, "ult":aim.length() < 150 and f.ammo.is_empty()}


func _drive(size: int, hard: bool) -> void:
	var waves := 0
	var opened := 0
	var pickups := 0
	var breaks := 0
	var elapsed := 0
	var deaths := 0
	for stage in range(1, 6):
		var a := _start(stage, size, hard)
		var s := a.state
		var controls := []
		while s.phase not in ["matchover", "roundover"] and s.tick < 90 * R.HZ:
			if s.phase == "playing":
				elapsed += 1
				if controls.is_empty() or s.tick % 12 == 0:
					controls = s.fighters.map(func(f): return _order(a, f) if f.alive else {})
			else:
				controls.clear()
			var before: int = s.broken
			a.step(controls)
			breaks += int(s.broken != before)
			for e in a.events:
				opened += int(e.type == "chest_open")
				pickups += int(e.type == "pickup" and e.get("chest", false))
				deaths += int(e.type == "kill")
		waves += s.wave - 1 + int(s.phase == "roundover" or s.cleared)
	print("drive n=%d hard=%s waves=%d/15 play=%.1fs chest=%d pickups=%d breaches=%d deaths=%d" % [size, hard, waves, elapsed * R.DT, opened, pickups, breaks, deaths])


func _sample(tuning: Vector2) -> float:
	var late := 0
	var piled := 0
	var early := 0
	var too_quiet := 0
	var cost := 0.0
	for hard in [false, true]:
		for stage in range(1, 6):
			for wave in range(1, 4):
				if stage == 5 and wave == 3:
					continue
				for count in [1, 4]:
					var a := _start(stage, count, hard)
					var s := a.state
					for previous in wave - 1:
						for tick in R.COUNTDOWN:
							a.step([])
						s.monsters.clear()
						a.step([])
					for m in s.monsters:
						m.cd += tuning.x
						if m.spawn < 0.5:
							m.spawn = tuning.y
					var first := WATCH
					var peak := 0
					var front := 0
					for t in 4 * R.HZ:
						var danger := a._campaign.threats()
						if not danger.is_empty() and t < 2 * R.HZ:
							early += 1
							break
						var cues := 0
						for m in s.monsters:
							cues += int(m.warn > 0)
						if cues:
							first = mini(first, t)
						peak = maxi(peak, cues)
						if t < 3 * R.HZ:
							front = maxi(front, cues)
					late += int(first > 3 * R.HZ)
					too_quiet += int(first == WATCH)
					piled += int(front >= 3)
					cost += absf(first * R.DT - (1.8 if hard else 2.0)) + .2 * maxi(peak - 2, 0)
	cost += early * 50 + 3.0 * late + 6.0 * too_quiet + 4 * piled
	print("tuning=",tuning," cost=",snappedf(cost,.01)," early=",early," late=",late," quiet=",too_quiet," piles=",piled)
	return cost


func _initialize() -> void:
	if "--search" in OS.get_cmdline_user_args():
		var current := Vector2(0,.24)
		var best := _sample(current)
		for step in [.15,.075]:
			var origin := current
			for direction in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
				var candidate: Vector2 = origin + direction * step
				if candidate.y < .08 or candidate.y > .45:
					continue
				var cost := _sample(candidate)
				if cost < best:
					current = candidate
					best = cost
		print("chosen=",current)
		quit()
		return
	for hard in [false, true]:
		_openings(hard)
		if "--drive" in OS.get_cmdline_user_args():
			for size in [1, 2, 4]:
				_drive(size, hard)
	quit(1 if failures else 0)

