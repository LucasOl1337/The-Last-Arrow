extends SceneTree

## Feel of movement and arrows, in the spirit of the classic arena archers:
## stopping and turning on stone without drift, a dodge that ends on the same
## point every time, arrows that stick exactly where they hit and keep their
## angle, and the stuck arrow's sway that dies out.
const Arena = preload("res://sim/arena.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const Sway = preload("res://render/arrow_sway.gd")
const Effects = preload("res://render/effects.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_stop_and_turn()
	_ice_still_slides()
	_dodge_repeats()
	_dodge_shape()
	_jump()
	_arrow_flight()
	_sticking()
	_sway()
	print("Sensação: %d verificações, %d falhas" % [checks, failures])
	quit(1 if failures else 0)


func _expect(valid: bool, note: String) -> void:
	checks += 1
	if not valid:
		failures += 1
		push_error(note)


## Two archers on moss, the first standing on the right floor at `x`.
func _arena(hero := "mizu", x := 1350.0, map := "moss") -> Arena:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "characters": [hero, "storm"], "map": map, "seed": 7})
	for i in R.COUNTDOWN:
		a.step([])
	var f: Dictionary = a.state.fighters[0]
	f.pos = Vector2(x, 800.0 - R.HALF.y)
	f.vel = Vector2.ZERO
	f.invuln = 0.0
	a.state.fighters[1].pos = Vector2(800, 150.0 - R.HALF.y)
	a.state.fighters[1].invuln = 99.0
	return a


func _hold(a: Arena, input: Dictionary, ticks: int) -> void:
	for i in ticks:
		a.step([input])


func _stop_and_turn() -> void:
	for hero: String in R.ROSTER:
		var run: float = R.HEROES[hero].run
		var a := _arena(hero)
		var f: Dictionary = a.state.fighters[0]
		_hold(a, {"move": Vector2.RIGHT}, R.RUN_TICKS)
		_expect(is_equal_approx(f.vel.x, run), hero + ": full speed in %d ticks" % R.RUN_TICKS)
		_hold(a, {"move": Vector2.RIGHT}, 20)
		var x: float = f.pos.x
		_hold(a, {}, R.STOP_TICKS)
		_expect(f.vel.x == 0.0, hero + ": stops in %d ticks" % R.STOP_TICKS)
		var slide := Maps.delta(Vector2(x, 0), f.pos).x
		_expect(slide > 0.0 and slide < run * R.DT * R.STOP_TICKS, hero + ": a stop slides under a tick of running (%.2f)" % slide)
		x = f.pos.x
		_hold(a, {}, 60)
		_expect(f.pos.x == x, hero + ": no drift at rest")
		# Turning at full speed never moves the old way, not even one tick.
		_hold(a, {"move": Vector2.RIGHT}, 30)
		x = f.pos.x
		a.step([{"move": Vector2.LEFT}])
		_expect(f.vel.x < 0.0 and Maps.delta(Vector2(x, 0), f.pos).x < 0.0, hero + ": reversal answers on the first tick")
		# Short taps move a little each time and the same amount every time.
		a = _arena(hero)
		f = a.state.fighters[0]
		var steps := []
		for i in 4:
			x = f.pos.x
			_hold(a, {"move": Vector2.LEFT if i % 2 else Vector2.RIGHT}, 3)
			_hold(a, {}, 10)
			steps.append(absf(Maps.delta(Vector2(x, 0), f.pos).x))
		_expect(steps.all(func(d: float) -> bool: return is_equal_approx(d, steps[0])) and steps[0] > 0.5
				and steps[0] < 6.0, hero + ": taps there and back are equal and small %s" % [steps])
		# Crouched, the same grip at the crouch speed.
		a = _arena(hero)
		f = a.state.fighters[0]
		_hold(a, {"move": Vector2.RIGHT, "crouch": true}, 20)
		_hold(a, {"crouch": true}, R.STOP_TICKS)
		_expect(f.vel.x == 0.0, hero + ": crouched walk stops as fast")


func _ice_still_slides() -> void:
	var ice := Arena.new()
	ice.setup({"humans": 2, "bots": 0, "map": "ice_hall", "seed": 7})
	for i in R.COUNTDOWN:
		ice.step([])
	var f: Dictionary = ice.state.fighters[0]
	f.pos = Vector2(650, 368)
	f.vel = Vector2(400.0, 0.0)
	f.grounded = true
	ice.state.fighters[1].pos = Vector2(1300, 768)
	var x: float = f.pos.x
	_hold(ice, {}, 20)
	_expect(f.vel.x > 100.0 and f.pos.x - x > 40.0, "ice keeps its slide (%.1f u/s)" % f.vel.x)


func _dodge_repeats() -> void:
	for hero: String in R.ROSTER:
		var ends := {}
		for side: float in [1.0, -1.0]:
			for attempt in 3:
				var a := _arena(hero, 1500.0)
				var f: Dictionary = a.state.fighters[0]
				var x: float = f.pos.x
				a.step([{"dash": true, "move": Vector2(side, 0)}])
				_hold(a, {}, R.DASH)
				_expect(f.action != "dash", hero + ": the dodge lasts %d ticks" % R.DASH)
				_expect(f.vel.x == 0.0, hero + ": a dodge with nothing held ends stopped")
				var end: float = f.pos.x
				_hold(a, {}, 40)
				_expect(f.pos.x == end, hero + ": no slide after the dodge")
				ends["%d/%d" % [side, attempt]] = absf(Maps.delta(Vector2(x, 0), f.pos).x)
		var first: float = ends.values()[0]
		_expect(ends.values().all(func(d: float) -> bool: return absf(d - first) < 0.01),
				hero + ": the dodge ends on the same point both ways %s" % [ends])
		var dash: float = R.HEROES[hero].dash
		_expect(absf(first - R.dash_travel(dash)) < dash * R.DT, hero + ": dodge distance follows its braking curve")
		# Holding the way of the dodge runs on from the speed left, with the
		# normal run acceleration (no jolt); the other way answers at once.
		var run: float = R.HEROES[hero].run
		var a := _arena(hero, 1500.0)
		var f: Dictionary = a.state.fighters[0]
		a.step([{"dash": true, "move": Vector2.RIGHT}])
		_hold(a, {"move": Vector2.RIGHT}, R.DASH)
		_expect(f.vel.x > 0.0 and f.vel.x <= run / R.RUN_TICKS + 5.0,
				hero + ": a held dodge picks up the run from the speed left (%.0f u/s)" % f.vel.x)
		_hold(a, {"move": Vector2.RIGHT}, R.RUN_TICKS)
		_expect(is_equal_approx(f.vel.x, run), hero + ": and reaches the run as from a standstill")
		a = _arena(hero, 1500.0)
		f = a.state.fighters[0]
		a.step([{"dash": true, "move": Vector2.RIGHT}])
		_hold(a, {}, R.DASH - 1)
		var x: float = f.pos.x
		a.step([{"move": Vector2.LEFT}])
		_expect(f.vel.x < 0.0 and Maps.delta(Vector2(x, 0), f.pos).x <= 0.0, hero + ": turning out of a dodge has no drag")


## The dodge bursts out and brakes to almost nothing, an upward one rises a
## little higher than a jump, and a fresh press cancels it keeping its speed.
func _dodge_shape() -> void:
	for hero: String in R.ROSTER:
		var dash: float = R.HEROES[hero].dash
		var a := _arena(hero, 1425.0)
		var f: Dictionary = a.state.fighters[0]
		var y: float = f.pos.y
		a.step([{"jump": true, "jump_held": true}])
		var jump := 0.0
		for i in 120:
			a.step([{"jump_held": true}])
			jump = maxf(jump, y - f.pos.y)
		a = _arena(hero, 1425.0)
		f = a.state.fighters[0]
		a.step([{"dash": true, "move": Vector2.UP}])
		_expect(is_equal_approx(-f.vel.y, dash * R.DASH_BURST), hero + ": the dodge bursts out")
		_hold(a, {"move": Vector2.UP}, R.DASH - 1)
		var fade := R.dash_speed(dash * R.DASH_BURST, R.DASH - 1)
		_expect(f.action == "dash" and absf(-f.vel.y - fade) < 1.0 and fade < 5.0,
				hero + ": the dodge brakes to %.1f u/s on its last tick (%.1f)" % [fade, -f.vel.y])
		var rise := 0.0
		for i in 120:
			a.step([{"move": Vector2.UP}])
			rise = maxf(rise, y - f.pos.y)
		_expect(rise > jump and rise < jump * 1.3,
				hero + ": a dodge upward rises a little higher than a jump (%.2f of %.2f tiles)" % [rise / Maps.TILE, jump / Maps.TILE])
		# A fresh press cancels: speed kept, no more catching, next dodge after the rest.
		a = _arena(hero, 1500.0)
		f = a.state.fighters[0]
		a.step([{"dash": true, "move": Vector2.RIGHT}])
		a.step([{"dash": true, "move": Vector2.RIGHT}])
		_expect(f.action == "dash", hero + ": a press in the dodge's first frame is the same press")
		_hold(a, {"move": Vector2.RIGHT}, 8)
		var speed: float = f.vel.x
		a.step([{"dash": true, "move": Vector2.RIGHT}])
		_expect(f.action != "dash" and f.vel.x > R.HEROES[hero].run and f.vel.x <= speed,
				hero + ": a cancel keeps the dodge speed (%.0f u/s)" % f.vel.x)
		_expect(a._runtime[0].dash == 0 and is_equal_approx(f.dash_cd, R.DASH_REST + 2 * R.DT),
				hero + ": a cancel ends the catch and starts the rest")
		_hold(a, {"move": Vector2.RIGHT}, ceili(R.DASH_REST * R.HZ) + 2)
		a.step([{"dash": true, "move": Vector2.LEFT}])
		_expect(f.action == "dash" and f.vel.x < 0.0, hero + ": a new dodge after the rest")


func _jump() -> void:
	for hero: String in R.ROSTER:
		# Column x = 1425 on moss is open up to row 3.
		var a := _arena(hero, 1425.0)
		var f: Dictionary = a.state.fighters[0]
		var y: float = f.pos.y
		var top := 0.0
		var apex := 0
		for i in 120:
			a.step([{"jump": i == 0, "jump_held": true}])
			if y - f.pos.y > top:
				top = y - f.pos.y
				apex = i + 1
		# Proportional jump clears 3-tile ledges cleanly; 4-tile gaps reward wall-jump or upward dodge.
		_expect(top > 3.1 * Maps.TILE and top < 3.8 * Maps.TILE, hero + ": full jump of %.2f tiles" % (top / Maps.TILE))
		_expect(apex < 55, hero + ": the top comes quickly (%d ticks)" % apex)
		a = _arena(hero, 1425.0)
		f = a.state.fighters[0]
		var hop := 0.0
		for i in 60:
			a.step([{"jump": i == 0, "jump_held": i == 0}])
			hop = maxf(hop, y - f.pos.y)
		_expect(hop < top * 0.25, hero + ": a tap is a short hop (%.2f tiles)" % (hop / Maps.TILE))
		a = _arena(hero, 1425.0)
		f = a.state.fighters[0]
		f.pos.y = 100.0
		f.grounded = false
		_hold(a, {}, 40)
		_expect(f.vel.y == R.MAX_FALL, hero + ": falls at most %d u/s" % R.MAX_FALL)
		_hold(a, {"move": Vector2.DOWN}, 10)
		_expect(f.vel.y == R.FAST_FALL, hero + ": holding down falls faster")


func _arrow_flight() -> void:
	var a := _arena("storm", 920.0)
	var f: Dictionary = a.state.fighters[0]
	f.pos = Vector2(920.0, 150.0 - R.HALF.y)
	a.state.fighters[1].pos = Vector2(1300, 800 - R.HALF.y)
	a.step([{}])
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	var arrow: Dictionary = a.state.arrows[0]
	_expect(absf(arrow.vel.length() - R.SPEED) < 2.0, "a standing shot leaves at SPEED")
	var start: Vector2 = arrow.pos
	var travelled := 0.0
	var last: Vector2 = start
	var drop := 0.0
	for i in 200:
		a.step([])
		travelled += absf(Maps.delta(last, arrow.pos).x)
		last = arrow.pos
		_expect(is_equal_approx(arrow.angle, arrow.vel.angle()), "the flying arrow points where it goes")
		if travelled >= 10.0 * Maps.TILE:
			drop = arrow.pos.y - start.y
			break
	_expect(drop > 0.2 * Maps.TILE and drop < 0.85 * Maps.TILE, "a level shot arcs gently over ten tiles (%.1f)" % drop)
	_long_shot()
	# Running and jumping add to a shot, within limits.
	var runner := {"hero": "mizu", "vel": Vector2(465, -1330), "aim": Vector2.RIGHT, "directional": false}
	_expect(R.arrow_velocity(runner).length() <= R.SPEED + R.INHERIT_CAP + 0.01, "movement adds at most INHERIT_CAP")


## A normal arrow arcs smoothly from the bow under continuous smoothstep
## gravity (zero sudden knee): crisp over short range, naturally parabolic at
## long range, preserving dash-shot reach and still settling before looping.
func _long_shot() -> void:
	var vel := Vector2(R.SPEED, 0)
	var pos := Vector2.ZERO
	var age := 0.0
	var at := {}
	var turn := []
	var jerk := []
	var prev_turn := 0.0
	while age < 3.0 and pos.y < 12.0 * Maps.TILE:
		age += R.DT
		var before := vel.angle()
		vel.y = minf(vel.y + R.arrow_gravity("normal", age) * R.DT, maxf(vel.y, R.ARROW_MAX_FALL))
		pos += vel * R.DT
		var dt_ang := vel.angle() - before
		turn.append(dt_ang)
		jerk.append(absf(dt_ang - prev_turn))
		prev_turn = dt_ang
		for tiles: int in [8, 16, 20]:
			if not at.has(tiles) and pos.x >= tiles * Maps.TILE:
				at[tiles] = pos.y / Maps.TILE
	_expect(at[8] > 0.05 and at[8] < 0.5, "eight tiles stays crisp with gentle drop (%.2f)" % at[8])
	_expect(at[16] > 2.0 and at[16] < 4.0, "sixteen tiles: smooth parabolic drop (%.1f)" % at[16])
	_expect(at[20] > 5.0 and at[20] < 8.0, "twenty tiles: natural arc drop (%.1f)" % at[20])
	_expect(pos.x < 0.85 * Maps.WIDTH, "down twelve tiles before crossing the whole arena (%.1f tiles)" % (pos.x / Maps.TILE))
	_expect(turn.max() < deg_to_rad(1.2), "the curve turns smoothly, under 1.2 deg/tick (%.2f)" % rad_to_deg(turn.max()))
	_expect(jerk.max() < deg_to_rad(0.15), "no sudden gravity knee: max angular jerk < 0.15 deg/tick (%.3f)" % rad_to_deg(jerk.max()))
	# Dash shot preserves significantly flatter arc at 16 tiles.
	var dvel := Vector2(R.SPEED + R.INHERIT_CAP, 0)
	var dpos := Vector2.ZERO
	var dage := 0.0
	while dpos.x < 16.0 * Maps.TILE and dage < 2.0:
		dage += R.DT
		dvel.y = minf(dvel.y + R.arrow_gravity("normal", dage) * R.DT, maxf(dvel.y, R.ARROW_MAX_FALL))
		dpos += dvel * R.DT
	_expect(dpos.y / Maps.TILE < at[16] * 0.65, "dash shot keeps extended flat range (%.2f vs %.2f)" % [dpos.y / Maps.TILE, at[16]])
	_expect(R.arrow_drop("normal", 0.34) > 5.0 and R.arrow_drop("normal", 0.34) < 35.0, "bots expect gentle early drop")
	_expect(R.arrow_drop("normal", 0.70) > 100.0 and R.arrow_drop("normal", 0.70) < 220.0, "bots expect smooth long drop")
	_expect(R.arrow_gravity("bolt", 0.0) == R.BOLT_GRAVITY and R.arrow_gravity("bolt", 2.0) == R.BOLT_GRAVITY, "bolts keep their light gravity")


## Shots into a wall, the floor and a ceiling at several angles. The tip stays
## on the open side, no further than a hair from the face, keeps the angle it
## flew at, and the drawn head lies inside the surface.
func _sticking() -> void:
	var shots := [
		[Vector2(330, 520), Vector2(-1, 0)], [Vector2(330, 540), Vector2(-1, -0.2)],
		[Vector2(330, 500), Vector2(-1, 0.25)], [Vector2(400, 768), Vector2(0, 1)],
		[Vector2(400, 768), Vector2(1, 0.6)], [Vector2(400, 768), Vector2(-0.3, 1)],
		[Vector2(400, 768), Vector2(0, -1)], [Vector2(400, 768), Vector2(0.45, -1)],
		[Vector2(400, 768), Vector2(-0.6, -1)], [Vector2(1480, 768), Vector2(-1, 0.15)],
	]
	var platforms := []
	for shot: Array in shots:
		var a := _arena("storm", 1350.0)
		platforms = a.state.platforms
		var f: Dictionary = a.state.fighters[0]
		f.pos = shot[0]
		f.grounded = shot[0].y >= 768.0
		f.vel = Vector2.ZERO
		var aim: Vector2 = shot[1].normalized()
		a.step([{"shoot": true, "aim": aim}])
		var arrow: Dictionary = a.state.arrows[0]
		var flight: float = arrow.vel.angle()
		var hit: Vector2 = arrow.vel
		var turn := 0.0
		for i in 240:
			if arrow.stuck:
				break
			turn = angle_difference(flight, arrow.vel.angle())
			flight = arrow.vel.angle()
			hit = arrow.vel
			a.step([{}])
		var label := "shot %s from %s" % [aim, shot[0]]
		_expect(arrow.stuck and arrow.vel == Vector2.ZERO, label + " sticks")
		if not arrow.stuck:
			continue
		var heading := Vector2.from_angle(arrow.angle)
		_expect(not a._map.solid(arrow.pos), label + ": tip on the open side")
		_expect(a._map.solid(arrow.pos + heading * 0.5), label + ": tip touches the surface")
		_expect(absf(angle_difference(arrow.angle, flight)) < 0.03, label + ": keeps its angle")
		_expect(a._map.solid(arrow.pos + heading * R.ARROW_EMBED), label + ": drawn head inside the surface")
		_expect(Effects.embedded(arrow, platforms), label + ": drawn as driven in")
		# The swing comes from the hit: it carries on the turn of the flight.
		var normal := Effects.surface_normal(arrow, platforms)
		_expect(normal.dot(heading) < 0.0, label + ": surface faces the arrow (%s)" % normal)
		var swing := Effects.impact_swing(hit, normal, turn)
		_expect(absf(swing) > 0.0, label + ": swings when it sticks")
		if turn != 0.0:
			_expect(signf(swing) == signf(turn), label + ": swings on the way it was turning")
		# Still recoverable by walking up to it.
		var keeper: Dictionary = a.state.fighters[0]
		keeper.ammo = []
		keeper.pos = arrow.pos - heading * 20.0
		keeper.vel = Vector2.ZERO
		var picked := false
		for i in 20:
			a.step([{}])
			for e: Dictionary in a.events:
				if e.type == "pickup":
					picked = true
			keeper.pos = arrow.pos - heading * 20.0 if not picked else keeper.pos
		_expect(picked, label + ": can be picked up")
	# A dropped arrow lying on the floor is not drawn as driven in.
	var b := _arena("storm", 1350.0)
	var dropped: Dictionary = b._combat._arrow(0, "normal", Vector2(250, 700), Vector2.ZERO)
	b._combat._drop(dropped, 105.0)
	for i in 90:
		b.step([])
	_expect(dropped.vel == Vector2.ZERO and not Effects.embedded(dropped, b.state.platforms), "a dropped arrow lies loose")


func _sway() -> void:
	# The swing follows the hit, never chance: the same hit, the same swing;
	# faster swings wider and longer; glancing swings more than square.
	var wall := Vector2.LEFT
	var square := Effects.impact_swing(Vector2(1000, 0), wall, 0.2)
	_expect(square == Effects.impact_swing(Vector2(1000, 0), wall, 0.2), "the same hit swings the same")
	var glancing := Effects.impact_swing(Vector2.from_angle(0.4) * 1000.0, wall, 0.2)
	_expect(absf(glancing) > absf(square), "a glancing hit swings more (%.3f > %.3f)" % [absf(glancing), absf(square)])
	var hard := Effects.impact_swing(Vector2.from_angle(0.4) * 1200.0, wall, 0.2)
	var soft := Effects.impact_swing(Vector2.from_angle(0.4) * 500.0, wall, 0.2)
	_expect(absf(hard) > absf(soft), "a faster hit swings wider")
	_expect(Effects.impact_swing(Vector2.from_angle(-0.4) * 1000.0, wall, -0.2) == -glancing,
			"a mirrored hit swings to the mirrored side")
	var lasted := []
	for peak: float in [soft, hard]:
		var body := Sway.new()
		body.kick(1, peak)
		var time := 0.0
		while body.swinging(1) and time < 4.0:
			body.advance(1.0 / 60.0)
			time += 1.0 / 60.0
		lasted.append(time)
	_expect(lasted[1] > lasted[0] + 0.2, "a faster hit swings longer (%.2f s > %.2f s)" % [lasted[1], lasted[0]])
	var sway := Sway.new()
	sway.kick(1, Sway.IMPACT)
	var peak := 0.0
	var crossings := 0
	var last := 0.0
	var quarter := 0.0
	var t := 0.0
	while sway.swinging(1) and t < 3.0:
		sway.advance(1.0 / 60.0)
		t += 1.0 / 60.0
		var angle := sway.angle(1)
		peak = maxf(peak, absf(angle))
		if signf(angle) != signf(last) and last != 0.0:
			crossings += 1
		last = angle
		if t > 0.6 and t < 0.8:
			quarter = maxf(quarter, absf(angle))
	_expect(peak > Sway.IMPACT * 0.7 and peak <= Sway.IMPACT, "the sway starts near its peak (%.3f)" % peak)
	_expect(crossings >= 10 and crossings <= 40, "it keeps quivering for a while (%d crossings)" % crossings)
	_expect(quarter > 0.03 and quarter < peak * 0.5, "still visibly swinging, but less, at 0.7 s (%.3f)" % quarter)
	_expect(t > 1.0 and t < 2.0, "the sway dies down slowly and stops within two seconds (%.2f s)" % t)
	_expect(not sway.swinging(1) and sway.angle(1) == 0.0, "at rest the arrow is straight again")
	# A second kick adds to the motion; a gone arrow is forgotten.
	sway.kick(2, Sway.NEARBY)
	sway.kick(3, Sway.TOUCH)
	sway.keep({3: true})
	_expect(not sway.swinging(2) and sway.swinging(3), "only stuck arrows keep swinging")
	# Frame rate does not change where the sway ends up.
	var slow := Sway.new()
	var fast := Sway.new()
	slow.kick(1, Sway.IMPACT)
	fast.kick(1, Sway.IMPACT)
	for i in 6:
		slow.advance(1.0 / 30.0)
	for i in 12:
		fast.advance(1.0 / 60.0)
	_expect(absf(slow.angle(1) - fast.angle(1)) < 0.01, "the same sway at 30 and 60 fps")
