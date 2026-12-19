extends SceneTree

## Exercise the combat tick in isolation. No monster AI, spawning or round
## transitions may move or remove a target between two assertions.
const Arena = preload("res://sim/arena.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	_friendly_fire()
	_projectiles()
	_blades_and_stomps()
	_powers()
	_mizu_echo_advantage()
	_treasure()
	_shield()
	_terrain()
	print("Combat: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func _arena(hero := "mizu", level := "moss") -> Arena:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "characters": [hero, "storm"], "map": level})
	a.state.mode = "campaign"
	a.state.monsters = []
	a.state.phase = "playing"
	a.state.remaining = 85.0
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
		f.pos = Vector2(100 + 300 * f.id, 768)
	return a


func _mob(a: Arena, pos: Vector2, hp := 2) -> Dictionary:
	var mob := {"id": 64 * a.state.monsters.size(), "pos": pos, "radius": 18.0, "hp": hp,
			"max_hp": hp, "kind": "ram", "flash": 0.0, "warn": 0.0, "aim": Vector2.RIGHT, "spawn": 0.0}
	a.state.monsters.append(mob)
	return mob


func _count(a: Arena, type: String) -> int:
	var n := 0
	for e: Dictionary in a.events:
		if e.type == type:
			n += 1
	return n


func _friendly_fire() -> void:
	var a := _arena()
	var ally: Dictionary = a.state.fighters[1]
	ally.pos = Vector2(155, 780)
	var shot := a._combat._arrow(0, "normal", Vector2(100, 768), Vector2.RIGHT * R.SPEED)
	a._combat._seek(shot, 0.0)
	_check(shot.vel.y == 0.0, "aim ignores allies")
	var mob := _mob(a, Vector2(220, 744))
	a._combat._seek(shot, 0.0)
	_check(shot.vel.y < 0.0, "aim seeks monster, even with same id as owner")
	mob.spawn = 1.0
	shot.vel = Vector2.RIGHT * R.SPEED
	var back := a._combat._arrow(1, "normal", Vector2(160, 768), Vector2.LEFT * R.SPEED)
	a._runtime[0].melee = 10
	a._runtime[1].dash = 5
	for i in 7:
		a._combat.step()
	_check(not shot.stuck and not back.stuck and ally.catches == 0, "friendly shots pass through clash, dash and blade")
	a._combat._blast(ally.pos, 0, "bomb", R.BOMB_RADIUS)
	_check(ally.alive and a._combat.hits.is_empty() and mob.hp == 2, "no friendly splash or damage through spawn protection")


func _projectiles() -> void:
	for kind in ["normal", "drill", "bomb", "bolt"]:
		var a := _arena()
		var f: Dictionary = a.state.fighters[0]
		f.ammo = [kind]
		var first := _mob(a, Vector2(160, 768))
		var second := _mob(a, Vector2(220, 768))
		a._runtime[0].fire = true
		a._combat.step()
		a._runtime[0].fire = false
		for i in 13:
			a._combat.step()
		_check(first.hp == 1 and first.flash > 0.0 and f.alive, kind + ": one damage, no self-hit")
		_check(second.hp == (1 if kind in ["bomb", "bolt"] else 2), kind + ": splash or pierce")
	var a := _arena()
	var mob := _mob(a, Vector2(180, 768))
	for id in [0, 1, 0]:
		a._combat._arrow(id, "bolt", mob.pos, Vector2.RIGHT * R.SPEED)
	a._combat.step()
	_check(mob.hp == 0 and _count(a, "mob_hit") == 1 and _count(a, "mob_down") == 1, "independent hits; no overkill")
	var last: Dictionary = a.events.back()
	var winner: Dictionary = a.state.fighters[1]
	_check(last.actor == 1 and last.kind == "ram" and last.pos == mob.pos and winner.kills == 1 and winner.score == 1,
			"award one kill and one point to the finishing player")


func _blades_and_stomps() -> void:
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	var mob := _mob(a, Vector2(155, 768))
	for i in 50:
		a._movement.advance(f, a._runtime[0], {"melee": i == 0 or i == 40})
		a._combat.step()
		if i == 25:
			_check(mob.hp == 1, "single hit over entire melee swing")
	_check(mob.hp == 0, "next melee swing can damage same target")
	a = _arena()
	f = a.state.fighters[0]
	mob = _mob(a, Vector2(100, 768), 1)
	f.pos.y = 719
	f.vel.y = 450
	a._runtime[0].previous = Vector2(100, 715)
	a._combat.step()
	_check(mob.hp == 0 and f.stomps == 1 and f.vel.y < 0.0, "stomp rebounds and scores")


func _powers() -> void:
	for hero: String in R.ROSTER:
		var a := _arena(hero)
		var f: Dictionary = a.state.fighters[0]
		var point := Vector2(150, 768)
		a.state.fighters[1].pos = point
		var mob := _mob(a, point, 5)
		for i in 90:
			var recast := hero == "mizu" and i == 40
			a._movement.advance(f, a._runtime[0], {"ult": i == 0 or recast, "aim": Vector2.RIGHT})
			a._combat.step()
		var expected_hp := 3 if hero == "mizu" else (5 if hero == "sol" else 4)
		_check(mob.hp == expected_hp, hero + ": one hit per power or echo")
		_check(a.state.fighters[1].alive, hero + ": no friendly damage")
		if hero == "storm":
			var shot := a._combat._arrow(1, "normal", point, Vector2.LEFT * R.SPEED)
			a._combat._release(f, R.HEROES[hero])
			_check(not shot.stuck and shot.owner == 1 and shot.vel.x < 0, hero + ": never neutralize allied shots")


func _mizu_echo_advantage() -> void:
	# 1) Mizu engages an armed rival firing head-on: Corte do Eco (+20% range = 288 u)
	#    severs the incoming arrow during the lunge, keeps Mizu alive and eliminates the rival.
	var a := _arena("mizu")
	a.state.mode = "versus"
	var mizu: Dictionary = a.state.fighters[0]
	var rival: Dictionary = a.state.fighters[1]
	mizu.pos = Vector2(120, 768)
	rival.pos = Vector2(390, 768)
	a._combat._arrow(1, "normal", Vector2(280, 768), Vector2.LEFT * R.SPEED)
	for i in 24:
		a._movement.advance(mizu, a._runtime[0], {"ult": i == 0, "aim": Vector2.RIGHT})
		a._movement.advance(rival, a._runtime[1], {})
		a._combat.step()
	_check(mizu.alive and not rival.alive and _count(a, "clash") >= 1,
			"mizu ult (+20% range) severs incoming arrow safely and kills armed rival")
	# 2) Zed-W shadow stays parked with ult_cd == 0 until reactivated on 2nd press,
	#    redirects along current aim, severs an enemy arrow and kills rival at ~360 u.
	a = _arena("mizu")
	a.state.mode = "versus"
	mizu = a.state.fighters[0]
	rival = a.state.fighters[1]
	mizu.pos = Vector2(500, 768)
	rival.pos = Vector2(160, 768)
	# 1st press lunges RIGHT (away from rival); shadow stays parked at x=500.
	for i in 120:
		a._movement.advance(mizu, a._runtime[0], {"ult": i == 0, "aim": Vector2.RIGHT})
		a._movement.advance(rival, a._runtime[1], {})
		a._combat.step()
	_check(a.state.echoes.size() == 1 and a.state.echoes[0].delay > 3.5 and mizu.ult_cd == 0.0 and rival.alive,
			"parked shadow waits without auto-firing and holds cooldown until recast")
	# 2nd press aims LEFT: shadow redirects LEFT toward rival, cuts incoming arrow and kills rival.
	a._combat._arrow(1, "normal", Vector2(360, 768), Vector2.RIGHT * R.SPEED)
	for i in R.ECHO_TRAVEL + 2:
		a._movement.advance(mizu, a._runtime[0], {"ult": i == 0, "aim": Vector2.LEFT})
		a._movement.advance(rival, a._runtime[1], {})
		a._combat.step()
	_check(mizu.alive and not rival.alive and mizu.ult_cd > 9.0 and _count(a, "clash") >= 1,
			"2nd press redirects shadow, severs enemy arrow, kills rival and starts cooldown")
	# 3) Waiting 5.0 s without reactivating dissipates the shadow and starts cooldown only then.
	a = _arena("mizu")
	a.state.mode = "versus"
	mizu = a.state.fighters[0]
	rival = a.state.fighters[1]
	mizu.pos = Vector2(100, 768)
	rival.pos = Vector2(1200, 768)
	for i in R.ECHO_DELAY - 1:
		a._movement.advance(mizu, a._runtime[0], {"ult": i == 0, "aim": Vector2.RIGHT})
		a._movement.advance(rival, a._runtime[1], {})
		a._combat.step()
	_check(a.state.echoes.size() == 1 and mizu.ult_cd == 0.0, "shadow still armed just before 5.0 s")
	a._movement.advance(mizu, a._runtime[0], {})
	a._movement.advance(rival, a._runtime[1], {})
	a._combat.step()
	_check(a.state.echoes.is_empty() and is_equal_approx(mizu.ult_cd, R.ULT_CD),
			"shadow expires at 5.0 s and starts cooldown only then")
	# 4) If Mizu dies while her shadow is still parked/armed, the shadow dissipates immediately.
	a = _arena("mizu")
	a.state.mode = "versus"
	mizu = a.state.fighters[0]
	rival = a.state.fighters[1]
	mizu.pos = Vector2(100, 768)
	rival.pos = Vector2(1200, 768)
	for i in 35:
		a._movement.advance(mizu, a._runtime[0], {"ult": i == 0, "aim": Vector2.RIGHT})
		a._movement.advance(rival, a._runtime[1], {})
		a._combat.step()
	_check(a.state.echoes.size() == 1 and a.state.echoes[0].delay > 0.0, "shadow armed before Mizu dies")
	a._combat._kill(mizu, 1, "arrow")
	_check(a.state.echoes.is_empty(), "parked shadow dissipates immediately when Mizu dies")


func _treasure() -> void:
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	var c := {"pos": Vector2(100, 778), "kind": "drill"}
	a.state.chests.append(c)
	a._combat.step()
	_check(c.open and f.ammo.size() == 3 and a.events.back().physical, "opening does not grant loot immediately")
	for i in 23:
		a._combat.step()
	_check(c.pos.y < 778 and f.ammo.size() == 3, "item lifts off and stays visible")
	f.pos.x = 250
	for i in 50:
		a._combat.step()
	_check(c.pos.y == 778 and a.state.chests.size() == 1, "loot lands and waits for contact")
	f.pos.x = 100
	a._combat.step()
	_check(f.ammo.front() == "drill" and a.state.chests.is_empty() and a.events.back().chest, "pickup grants priority ammo")
	f.ammo = ["normal", "normal", "normal", "normal", "normal", "normal"]
	_check(a._combat._give(f, "bomb") and f.ammo.front() == "bomb" and f.ammo.size() == R.MAX_AMMO,
			"priority reward replaces a normal arrow without overflowing")


func _shield() -> void:
	var a := _arena()
	var f: Dictionary = a.state.fighters[0]
	_check(a._combat._give(f, "shield") and not a._combat._give(f, "shield") and f.ammo.size() == 3, "shield does not stack or take ammo")
	a._runtime[0].dash = 2
	a._combat.hazard(f)
	a._runtime[0].dash = 0
	f.invuln = 0.3
	a._combat.hazard(f)
	_check(f.alive and f.shield, "dash and spawn protection take precedence over shield")
	f.invuln = 0.0
	# A cancelled dodge (no dodge ticks left) is plain movement again.
	a._runtime[0].dash = 0
	a._combat.hazard(f)
	_check(f.alive and not f.shield and _count(a, "shield_break") == 1, "a cancelled dodge no longer dodges monsters")
	f.shield = true
	f.invuln = 0.0
	a._combat.hazard(f)
	a._combat.hazard(f)
	_check(f.alive and not f.shield and _count(a, "shield_break") == 2, "shield breaks once, grace against persistent contact")
	f.invuln = 0.0
	a._combat.hazard(f)
	_check(not f.alive and a.events.back().cause == "monster", "hazard is immediate outside combat step")
	a = _arena()
	a.state.mode = "versus"
	f = a.state.fighters[0]
	f.shield = true
	a._combat._arrow(1, "normal", f.pos, Vector2.RIGHT * R.SPEED)
	a._combat.step()
	_check(f.alive and not f.shield, "shield absorbs a PvP hit")
	f.shield = true
	a._combat.curtain(120.0)
	_check(not f.alive and a.events.back().cause == "curtain", "curtain ignores shield and invulnerability")


func _terrain() -> void:
	var calm := _arena("storm", "ice_cave")
	calm.state.mode = "versus"
	calm._combat._blast(Vector2(725, 796), 0, "storm", 92.0)
	_check(calm.state.broken == 0 and _count(calm, "crack") == 0, "only bombs and drills break fragile tiles")
	for kind in ["bomb"]:
		var a := _arena("mizu", "ice_cave")
		a.state.mode = "versus"
		var shot := a._combat._arrow(1, "normal", Vector2(725, 797), Vector2.ZERO)
		shot.stuck = true
		var chest := {"pos": Vector2(725, 778), "kind": "normal"}
		a.state.chests.append(chest)
		a._combat._blast(Vector2(725, 796), 0, kind, 92.0)
		_check(a.state.broken != 0 and a.state.broken == a._map.broken and a.state.platforms == a._map.blocks,
				kind + ": publishes changed terrain outside campaign")
		_check(_count(a, "crack") > 0 and shot.vel.y > 0.0 and chest.get("vy", 0.0) > 0.0, kind + ": dislodges arrow and chest")
	var a := _arena("mizu", "rift1")
	var drill := a._combat._arrow(0, "drill", Vector2(160, 425), Vector2.LEFT * R.SPEED)
	for i in 8:
		a._combat.step()
	_check(not a._map.solid(Vector2(125, 425)) and _count(a, "crack") == 1, "drill breaks only the touched fragile tile")
	_check(drill.stuck and drill.pos.x >= 100 and drill.pos.x < 106 and a._map.solid(Vector2(95, 425)), "drill stops at stone")
	var loose := a._combat._arrow(0, "normal", Vector2(775, 397), Vector2.ZERO)
	loose.stuck = true
	var loot := {"pos": Vector2(775, 378), "kind": "shield"}
	a.state.chests.append(loot)
	a.state.mode = "versus"
	a._combat._blast(Vector2(775, 395), 0, "bomb", R.BOMB_RADIUS)
	for i in 75:
		a._combat.step()
	_check(loot.pos.y == 528 and loose.pos.y > 542 and loose.pos.y <= 550 and loose.vel == Vector2.ZERO,
			"released loot and arrows land on the one-way below the bridge")
	var hero: Dictionary = a.state.fighters[0]
	hero.pos = Vector2(775, 518)
	a._combat.step()
	_check(loot.open and not hero.shield, "rift chest releases physical shield in versus")
	for i in 24:
		a._combat.step()
	_check(hero.shield and a.state.chests.is_empty(), "shield can be collected after the delay")
