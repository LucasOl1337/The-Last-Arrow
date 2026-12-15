extends SceneTree

## Headless checks for the campaign enemies:
## godot --headless --path game --script res://tests/swarm.gd
const Maps = preload("res://sim/maps.gd")
const Swarm = preload("res://sim/swarm.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_telegraph_and_hit()
	_dash_and_melee_dispel()
	_ram_charge_stun_and_parry()
	_seer_lance()
	_queen_phases()
	_queen_cover()
	_hardcore_wisp()
	_stone_and_wrap()
	for hard in [false, true]:
		_readable_duel(hard)
		_pack_timing(hard)
	_safe_contacts()
	_commitment()
	_hardcore_windows()
	_find_lane()
	_soak_and_determinism()
	print("Swarm: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _expect(valid: bool, note: String) -> void:
	checks += 1
	if not valid:
		failures += 1
		push_error(note)


func _hero(id: int, pos: Vector2) -> Dictionary:
	return {"id": id, "pos": pos, "half": Vector2(17, 32), "alive": true, "invuln": 0.0,
			"action": "idle", "vel": Vector2.ZERO, "aim": Vector2.RIGHT}


func _world(heroes: Array) -> Dictionary:
	return {"monsters": [], "hazards": [], "fighters": heroes, "arrows": []}


func _make(world: Dictionary, events: Array, hard: bool, level := "moss") -> Swarm:
	return Swarm.new(world, Maps.new(level), events, hard)


func _telegraph_and_hit() -> void:
	var hero := _hero(0, Vector2(800, 468))
	var world := _world([hero])
	var swarm := _make(world, [], false)
	swarm.spawn("wisp", Vector2(800, 300), 1)
	var m: Dictionary = world.monsters[0]
	_expect(m.has_all(["id", "kind", "pos", "hp", "max_hp", "radius", "flash", "spawn", "warn", "aim", "vel"]),
			"monster carries every required field")
	var warned := 0
	var longest := 0
	var fired := false
	for i in 900:
		swarm.step()
		warned = warned + 1 if m.warn > 0.0 else 0
		if world.hazards.size() > 0:
			fired = true
			break
		longest = maxi(longest, warned)
	_expect(fired, "wisp fires at a visible hero")
	_expect(longest >= 60, "wisp telegraphs for at least half a second (%d ticks)" % longest)
	_expect(absf(Vector2(m.aim).length() - 1.0) < 0.01, "aim stays normalized")
	var hit := false
	for i in 600:
		if swarm.step().has(0):
			hit = true
			break
	_expect(hit, "a standing hero is reported in danger by the orb")
	m.flash = 0.14
	swarm.step()
	_expect(m.flash < 0.14 and m.flash > 0.12, "flash is decremented by the swarm")


func _dash_and_melee_dispel() -> void:
	var hero := _hero(3, Vector2(800, 468))
	var events: Array = []
	var world := _world([hero])
	var swarm := _make(world, events, true)
	hero.action = "dash"
	hero.vel = Vector2(900, 0)
	world.hazards.append({"pos": hero.pos + Vector2(24, 0), "vel": Vector2(-200, 0), "radius": 10.0})
	var danger := swarm.step()
	_expect(not danger.has(3) and world.hazards.is_empty(), "a dash dispels a hostile shot")
	_expect(events.size() == 1 and events[0].type == "clash" and events[0].actor == 3
			and events[0].target == -1 and events[0].kind == "melee", "dispel emits the clash event")
	events.clear()
	hero.action = "melee"
	hero.aim = Vector2.LEFT
	world.hazards.append({"pos": hero.pos + Vector2(-60, 0), "vel": Vector2(200, 0), "radius": 10.0})
	swarm.step()
	_expect(world.hazards.is_empty() and events.size() == 1, "a melee swing severs a shot in front")
	hero.action = "idle"
	hero.invuln = 0.5
	world.hazards.append({"pos": hero.pos, "vel": Vector2(10, 0), "radius": 10.0})
	danger = swarm.step()
	_expect(danger.has(3) and world.hazards.size() == 1, "a protected hero lets the shot pass")


func _ram_charge_stun_and_parry() -> void:
	var hero := _hero(0, Vector2(800, 468))
	var events: Array = []
	var world := _world([hero])
	var swarm := _make(world, events, false)
	swarm.spawn("ram", Vector2(500, 468), 3)
	var m: Dictionary = world.monsters[0]
	var windup := 0
	var charged := false
	for i in 1200:
		swarm.step()
		if m.state == "windup":
			windup += 1
		elif m.state == "charge":
			charged = true
			break
	_expect(charged and windup >= 90, "ram rears for %d ticks before charging" % windup)
	# Charging straight into the stone strip of row 3 stuns it.
	m.pos = Vector2(560, 175)
	m.state = "charge"
	m.timer = 0.5
	m.aim = Vector2.RIGHT
	hero.pos = Vector2(200, 768)
	for i in 30:
		swarm.step()
	_expect(m.state == "stun", "ram that hits stone is stunned")
	_expect(not Maps.new("moss").blocked(m.pos, Vector2.ONE * 15.4), "stunned ram is outside the stone")
	# A dash into a rearing ram staggers it.
	m.state = "windup"
	m.warn = 0.5
	m.pos = Vector2(800, 300)
	hero.pos = Vector2(800, 330)
	hero.action = "dash"
	events.clear()
	swarm.step()
	_expect(m.state == "stun" and m.warn == 0.0 and events.size() == 1, "dash parries a rearing ram")


func _seer_lance() -> void:
	var hero := _hero(0, Vector2(800, 468))
	var world := _world([hero])
	var swarm := _make(world, [], false)
	swarm.spawn("seer", Vector2(1100, 300), 2)
	var m: Dictionary = world.monsters[0]
	var lance := false
	var interrupted := false
	for i in 1500:
		swarm.step()
		if m.state == "windup" and m.warn < 0.6 and not interrupted:
			m.flash = 0.14
			interrupted = true
			swarm.step()
			_expect(m.state == "idle", "a hit breaks the seer's focus")
		for h: Dictionary in world.hazards:
			if h.get("kind", "") == "lance":
				lance = true
		if lance:
			break
	_expect(lance, "seer eventually releases its lance")
	hero.pos = Maps.wrap_pos(Vector2(m.pos) + Vector2(60, 0))
	m.blink_cd = 0.0
	m.state = "idle"
	var before: Vector2 = m.pos
	for i in 60:
		swarm.step()
	_expect(Maps.delta(before, m.pos).length() > 150.0, "seer blinks away from a close hero")


func _queen_phases() -> void:
	var hero := _hero(0, Vector2(800, 768))
	var world := _world([hero])
	var swarm := _make(world, [], false)
	swarm.spawn("queen", Vector2(800, 400), 30)
	var q: Dictionary = world.monsters[0]
	var shot := false
	for i in 600:
		swarm.step()
		shot = shot or world.hazards.size() > 0
	_expect(shot and q.phase == 1, "queen attacks in her first phase")
	q.hp = 19
	swarm.step()
	_expect(q.phase == 2 and q.state == "roar" and q.spawn > 1.0 and world.hazards.is_empty(),
			"phase two roars, protects her and clears the shots")
	var dove := false
	var opener := ""
	var protected_tell := 0
	for i in 3000:
		swarm.step()
		if q.warn > 0 and opener.is_empty():
			opener = q.pattern_name
		if not dove and q.warn > 0 and q.spawn > 0:
			protected_tell += 1
		if not dove and q.state == "charge":
			_expect(protected_tell >= 125 and q.spawn == 0.0,
					"first dive telegraphs inside the shell, then becomes vulnerable on release")
		dove = dove or q.state == "charge"
	_expect(opener == "dive", "phase two opens with a dive")
	var ids := {}
	var minions := 0
	for m: Dictionary in world.monsters:
		ids[m.id] = true
		minions += 1 if m.get("minion", false) else 0
	_expect(minions > 0 and minions <= 3, "queen summons a capped brood (%d)" % minions)
	_expect(ids.size() == world.monsters.size(), "monster ids are unique")
	_expect(dove, "queen dives in phase two")
	q.hp = 9
	q.pattern = 3
	opener = ""
	var spiral := false
	for i in 2400:
		swarm.step()
		if q.warn > 0 and opener.is_empty():
			opener = q.pattern_name
		spiral = spiral or q.state == "volley"
	_expect(opener == "spiral", "phase three never inherits a previous pattern")
	_expect(q.phase == 3 and spiral, "phase three spins a spiral")


func _queen_cover() -> void:
	for hard in [false, true]:
		for x in [350, 520, 650, 720, 800, 880, 950, 1080, 1250]:
			var hero := _hero(0, Vector2(x, 750))
			var world := _world([hero])
			var swarm := _make(world, [], hard, "rift5")
			swarm.spawn("queen", Vector2(800, 420), 10)
			var q: Dictionary = world.monsters[0]
			for tick in 480:
				swarm.step()
				if q.locked:
					break
			_expect(q.locked and q.pattern_name == "fan" and swarm.grid.clear_line(q.pos, hero.pos),
					"queen flanks the ice ledge before committing at x=%d" % x)
			q.phase = 2
			q.pattern = 1
			swarm._choose(q, hero)
			var portals: Array = q.portals.duplicate()
			swarm._unleash(q)
			_expect(not portals.is_empty() and world.monsters.size() == portals.size() + 1,
					"one summon per advertised portal")
			for k in portals.size():
				_expect(world.monsters[k + 1].pos == portals[k], "portal must not move on spawn")


func _hardcore_wisp() -> void:
	var hero := _hero(0, Vector2(800, 468))
	var world := _world([hero])
	var swarm := _make(world, [], true)
	swarm.spawn("wisp", Vector2(800, 300), 1)
	var m: Dictionary = world.monsters[0]
	for i in 900:
		swarm.step()
		if world.hazards.size() > 0:
			break
	_expect(world.hazards.size() == 3, "hardcore wisp fires a fan of three")
	world.hazards.clear()
	m.state = "idle"
	m.cd = 5.0
	m.dodge_cd = 0.0
	world.arrows.append({"pos": Vector2(m.pos) + Vector2(-150, 0), "vel": Vector2(1260, 0), "stuck": false})
	swarm.step()
	_expect(absf(Vector2(m.vel).y) > 200.0, "hardcore wisp sidesteps an incoming arrow")


func _stone_and_wrap() -> void:
	var world := _world([_hero(0, Vector2(100, 468))])
	var swarm := _make(world, [], false)
	swarm.spawn("ram", Vector2(700, 175), 3)
	var m: Dictionary = world.monsters[0]
	_expect(not Maps.new("moss").blocked(m.pos, Vector2.ONE * 15.4), "spawn inside stone is pushed out")
	swarm.spawn("wisp", Vector2(1599, 300), 1)
	var w: Dictionary = world.monsters[1]
	w.vel = Vector2(400, 0)
	w.spawn = 1.0
	swarm.step()
	_expect(w.pos.x >= 0.0 and w.pos.x < Maps.WIDTH, "positions wrap across the seam")


## Move across the vertical seam only in the last 300 ms of the tell.
## A real dodge should beat a committed shot, not turn it towards the escape.
func _readable_duel(hard: bool) -> void:
	var hero := _hero(0, Vector2(430, 80))
	var world := _world([hero])
	var swarm := _make(world, [], hard, "rift1")
	swarm.spawn("wisp", Vector2(180, 80), 1)
	var m: Dictionary = world.monsters[0]
	var aim := Vector2.ZERO
	var origin := Vector2.ZERO
	var shift := 0
	var warned := 0
	var recover := 0
	var dart := 0
	var fired := false
	var hit := false
	var turn := 0.0
	var drift := 0.0
	for t in 480:
		if m.warn > 0.0 and m.warn <= 0.30:
			if shift == 0:
				aim = m.aim
				origin = m.pos
			shift += 1
			hero.pos = Maps.wrap_pos(hero.pos + Vector2(0, -3))
		hit = swarm.step().has(0) or hit
		if not fired:
			if m.warn > 0.0:
				warned += 1
			if not world.hazards.is_empty():
				fired = true
				turn = absf(rad_to_deg(aim.angle_to(m.aim)))
				drift = Maps.delta(origin, m.pos).length()
		if m.state == "recover" and Vector2(m.vel).length() < 1.0:
			recover += 1
		if m.state == "dart" and Vector2(m.vel).length() > 185.0:
			dart += 1
	print("Wisp hard=%s: tell %d, late turn %.1f deg, drift %.1f px, hit %s, punish %d, dart %d ticks" % [hard, warned, turn, drift, hit, recover, dart])
	_expect(fired and warned >= 60 and shift >= 35, "both difficulties give half a second of warning")
	_expect(turn < 0.1 and drift < 0.1 and not hit, "a late sidestep beats the committed orb")
	_expect(recover >= 30 and dart >= 10, "wisp pauses vulnerably and makes a distinct lateral dash")


func _pack_timing(hard: bool) -> void:
	var hero := _hero(0, Vector2(400, 100))
	var world := _world([hero])
	var swarm := _make(world, [], hard, "rift1")
	for offset: Vector2 in [Vector2(-210, 0), Vector2(190, 0), Vector2(0, 130)]:
		swarm.spawn("wisp", hero.pos + offset, 1)
		world.monsters[-1].cd = 1.0
	var started := {}
	var last := -1000
	var spacing := 1000
	for tick in 360:
		swarm.step()
		for m: Dictionary in world.monsters:
			if m.warn > 0.0 and not started.has(m.id):
				started[m.id] = tick
				spacing = mini(spacing, tick - last)
				last = tick
	print("Pack hard=%s: first warnings %s; minimum gap %d ticks" % [hard, started.values(), spacing])
	_expect(started.size() == 3 and spacing >= 16, "stagger a simultaneous trio without starving one")


func _safe_contacts() -> void:
	var hero := _hero(0, Vector2(400, 90))
	var world := _world([hero])
	var swarm := _make(world, [], false, "rift1")
	swarm.spawn("queen", hero.pos, 10)
	var q: Dictionary = world.monsters[0]
	q.spawn = 0.0
	q.state = "stun"
	q.timer = 1.0
	var cheap := 0
	for i in 45:
		cheap += swarm.step().size()
	q.pos = Vector2(580, 175)
	q.state = "charge"
	q.aim = Vector2.RIGHT
	q.vel = Vector2(700, 0)
	q.timer = 0.6
	var buried := 0
	for i in 50:
		swarm.step()
		if swarm.grid.solid(q.pos):
			buried += 1
	print("Queen: %d/45 stunned contact reports, %d/50 dive ticks in stone" % [cheap, buried])
	_expect(cheap == 0, "stunned queen can be punished at melee range")
	_expect(buried == 0 and q.state == "stun", "diving into a platform stuns the queen")
	world.monsters.clear()
	# Cross the top left corner of the platform (650,150) between two samples.
	world.hazards.append({"pos": Vector2(649, 152), "vel": Vector2(480, -480), "radius": 9.0})
	swarm.step()
	_expect(world.hazards.is_empty(), "solid corner stops a glancing lance")
	world.hazards.clear()
	var guard := _hero(1, Vector2(1590, 90))
	guard.action = "dash"
	world.fighters.append(guard)
	hero.pos = Vector2(8, 90)
	world.hazards.append({"pos": hero.pos, "vel": Vector2.LEFT, "radius": 10.0})
	_expect(swarm.step().is_empty() and world.hazards.is_empty(), "P2 can dash to save P1 across a seam regardless of slot order")
	guard.pos = Vector2(310, 90)
	hero.pos = Vector2(10, 90)
	swarm.spawn("seer", Vector2(1590, 90), 1)
	var seer: Dictionary = world.monsters[0]
	seer.spawn = 0.0
	seer.blink_cd = 0.0
	guard.pos = Vector2(1290, 90)
	for i in 45:
		swarm.step()
	_expect(Maps.delta(seer.pos, guard.pos).length() >= 120.0, "blink avoids every living ally across the seam")
	world.monsters.clear()
	swarm.spawn("ram", Vector2(800, 80), 2)
	var ram: Dictionary = world.monsters[0]
	ram.spawn = 0.0
	ram.state = "charge"
	ram.aim = Vector2.RIGHT
	ram.timer = Swarm.DT
	swarm.step()
	var stop: Vector2 = ram.pos
	for i in 48:
		swarm.step()
	var coast := Maps.delta(stop, ram.pos).length()
	print("Ram: %.1f px travelled during first 400 ms of recovery" % coast)
	_expect(coast < 25.0 and ram.vel == Vector2.ZERO, "ram brakes at the end of a missed charge")


func _commitment() -> void:
	var hero := _hero(0, Vector2(300, 80))
	var guard := _hero(1, Vector2(650, 80))
	var world := _world([hero, guard])
	var swarm := _make(world, [], false, "rift1")
	swarm.spawn("wisp", Vector2(90, 80), 1)
	var m: Dictionary = world.monsters[0]
	for i in 240:
		swarm.step()
		if m.warn > 0.0:
			break
	guard.pos = Maps.wrap_pos(m.pos - Vector2(48, 0))
	for i in 50:
		swarm.step()
	_expect(m.target == hero.id and m.locked and m.aim.x > 0.8, "closer ally cannot steal a charged shot")
	var point: Vector2 = Maps.wrap_pos(m.pos + m.aim * 48.0)
	guard.pos = point
	var first := -1
	var contact := -1
	for tick in 80:
		var hit := swarm.step().has(guard.id)
		if m.state == "recover" and first < 0:
			first = tick
		if hit:
			contact = tick
			break
	_expect(first >= 0 and contact >= first + 14, "point-blank orb has a visible grace period before contact")
	world.hazards.clear()
	world.monsters.clear()
	swarm.spawn("wisp", Vector2(100, 80), 1)
	m = world.monsters[0]
	m.spawn = 0.0
	m.cd = 0.0
	hero.pos = Vector2(95, 80)
	guard.alive = false
	swarm.step()
	_expect(m.warn == 0.0, "wisp first backs off from an overlapping hero")


func _hardcore_windows() -> void:
	var hero := _hero(0, Vector2(370, 80))
	var world := _world([hero])
	var swarm := _make(world, [], true, "rift1")
	swarm.spawn("ram", Vector2(110, 80), 3)
	var ram: Dictionary = world.monsters[0]
	ram.spawn = 0.0
	ram.state = "charge"
	ram.chain = 1
	ram.aim = Vector2.RIGHT
	ram.timer = Swarm.DT
	swarm.step()
	var brake: Vector2 = ram.pos
	var tell := 0
	var held := 0
	while ram.state == "windup" and tell < 120:
		tell += 1
		held += 1 if ram.locked else 0
		swarm.step()
	_expect(ram.state == "charge" and tell >= 59 and held >= 38, "second ram charge has a separate readable tell")
	_expect(Maps.delta(brake, ram.pos).length() < 16.0, "second windup doesn't inherit rush momentum")
	world.monsters.clear()
	swarm.spawn("seer", Vector2(90, 80), 2)
	var seer: Dictionary = world.monsters[0]
	seer.spawn = 0.0
	seer.cd = 0.0
	for i in 180:
		if i == 30:
			seer.flash = 0.14
		swarm.step()
		if seer.state == "recover":
			break
	_expect(world.hazards.size() == 3 and world.hazards[0].turn > 0, "Hardcore seer keeps curving lance and both splinters after a hit")
	world.arrows.append({"pos": seer.pos - Vector2(145, 0), "vel": Vector2(1200, 0)})
	for i in 30:
		swarm.step()
	_expect(seer.state == "recover" and seer.dodge_cd == 0.0 and seer.vel == Vector2.ZERO,
			"Hardcore seer cannot dodge an arrow during recovery")


func _find_lane() -> void:
	# The same hero is visible above the bridge only after going around it.
	# Start at several positions, both near an edge and under the centre.
	var times := []
	for x in [575, 675, 800, 925, 1025]:
		var hero := _hero(0, Vector2(800, 368))
		var world := _world([hero])
		var swarm := _make(world, [], false, "rift1")
		swarm.spawn("wisp", Vector2(x, 515), 1)
		var first := -1
		for tick in 1200:
			if swarm.step().has(0):
				first = tick
				break
		times.append(first)
	print("Wisp under bridge: first danger ticks %s" % [times])
	_expect(not times.has(-1), "a wisp denied its line of sight can find the side of the bridge")
	# Three-player stall: the ram used to hover above an intact bridge
	# while the nearest archer was directly underneath at charge distance.
	for hard in [false, true]:
		var hero := _hero(0, Vector2(834, 501))
		var world := _world([hero])
		var swarm := _make(world, [], hard, "rift1")
		swarm.spawn("ram", Vector2(819, 301), 2)
		var ram: Dictionary = world.monsters[0]
		_expect(not swarm.grid.clear_line(ram.pos, hero.pos), "the intact bridge blocks the ram")
		for tick in 1200:
			swarm.step()
			if ram.warn > 0.0:
				break
		_expect(ram.warn > 0.0 and swarm.grid.clear_line(ram.pos, hero.pos),
				"ram flanks for a clear charge before ten seconds")


func _soak(hard: bool, level: String) -> Dictionary:
	var heroes := [_hero(0, Vector2(300, 768)), _hero(1, Vector2(1300, 468))]
	var world := _world(heroes)
	var grid := Maps.new(level)
	var swarm := Swarm.new(world, grid, [], hard)
	var kinds := ["wisp", "ram", "seer", "wisp", "ram", "seer", "queen", "wisp", "seer", "ram"]
	for k in kinds.size():
		swarm.spawn(kinds[k], Vector2(160 + 140 * k, 120 + 70 * (k % 4)), 30 if kinds[k] == "queen" else 3)
	var start := {}
	var travel := {}
	for m: Dictionary in world.monsters:
		start[m.id] = m.pos
		travel[m.id] = 0.0
	var sig := 0
	var embedded := 0
	var outside := 0
	var dangers := 0
	var most := 0
	for t in 120 * 60:
		if t % 240 == 0:
			var spot: Vector2 = grid.safe_feet[(t / 240 * 7) % grid.safe_feet.size()]
			heroes[t / 240 % 2].pos = spot - Vector2(0, 32)
		dangers += swarm.step().size()
		most = maxi(most, world.hazards.size())
		for m: Dictionary in world.monsters:
			var p: Vector2 = m.pos
			if not m.ghost and grid.blocked(p, Vector2.ONE * minf(m.radius * 0.7, 18.0)):
				embedded += 1
			if p.x < 0.0 or p.x >= Maps.WIDTH or p.y < 0.0 or p.y >= Maps.HEIGHT:
				outside += 1
			if travel.has(m.id):
				travel[m.id] = maxf(travel[m.id], Maps.delta(start[m.id], p).length())
			sig = (sig * 31 + int(p.x * 8.0) * 7 + int(p.y * 8.0)) % 1000000007
	return {"sig": sig, "embedded": embedded, "outside": outside, "dangers": dangers,
			"travel": travel, "most": most, "count": world.monsters.size()}


func _soak_and_determinism() -> void:
	for level: String in ["moss", "ice_cave", "roots"]:
		var begin := Time.get_ticks_msec()
		var a := _soak(true, level)
		var spent := Time.get_ticks_msec() - begin
		var b := _soak(true, level)
		_expect(a.sig == b.sig, "%s: identical runs stay identical" % level)
		_expect(a.embedded == 0, "%s: no monster inside stone (%d)" % [level, a.embedded])
		_expect(a.outside == 0, "%s: every position wrapped" % level)
		_expect(a.dangers > 0, "%s: monsters threaten the heroes" % level)
		_expect(a.most <= 120, "%s: shots stay capped" % level)
		var idle := 0
		for id: int in a.travel:
			if a.travel[id] < 60.0:
				idle += 1
		_expect(idle == 0, "%s: no monster stays stuck at its spawn (%d)" % [level, idle])
		_expect(spent < 6000, "%s: a minute with ten monsters in %d ms" % [level, spent])
		print("%s: %d ms for 7200 ticks, %d danger reports, %d monsters" % [level, spent, a.dangers, a.count])
	var normal := _soak(false, "moss")
	_expect(normal.embedded == 0 and normal.outside == 0, "normal mode soak stays clean")
