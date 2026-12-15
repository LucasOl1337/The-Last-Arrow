extends SceneTree

## Comprehensive REA verification suite for Package B4:
## - All 23 arena gimmicks (deterministic physics, Squish, 2.0s respawn, icicle,
##   mud 40%, hot coals 2x, lantern+fire pool, tornado, lava ice-melt, etc.)
## - All 11 authored arenas and every rotating layout (4+ each, ice preserves 7)
## - 20 deterministic seeds of the procedural Cataclysm generator (`abyss`)
##   verifying all 11 block styles, navigability and LAN/Replay determinism.

const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const Gimmicks := preload("res://sim/gimmicks.gd")
const R := preload("res://sim/rules.gd")
const Protocol := preload("res://net/protocol.gd")
const Landscape := preload("res://render/landscape.gd")
const GimmicksArt := preload("res://render/gimmicks_art.gd")
const Palette := preload("res://ui/palette.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_test_all_11_arenas_and_layouts()
	_test_23_gimmicks()
	_test_synergies_b4_b2_b1()
	_test_procedural_cataclysm_20_seeds()
	_test_bots_on_new_arenas()
	print("Arenas & Gimmicks REA: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + msg)


func _sandbox() -> Arena:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "map": "moss", "seed": 11})
	for _i in R.COUNTDOWN:
		a.step([])
	a._gimmicks.clear()
	a.state.gimmicks = a._gimmicks.data
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
		f.vel = Vector2.ZERO
		f.grounded = true
	a.state.fighters[0].pos = Vector2(200, 768)
	a.state.fighters[1].pos = Vector2(1400, 768)
	return a


func _plain(v: Variant) -> bool:
	if v is Array:
		for e: Variant in v:
			if not _plain(e):
				return false
	if v is Dictionary:
		for k: Variant in v:
			if not k is String or not _plain(v[k]):
				return false
	return not (v is Object or v is StringName)


func _test_all_11_arenas_and_layouts() -> void:
	var expected_arenas := ["moss", "totem", "canopy", "falls", "roots", "ice",
			"forge", "court", "moon", "vessel", "abyss"]
	_expect(Maps.ARENAS.size() == 11, "11 authored arenas defined")
	var scene := Landscape.new()
	var gart := GimmicksArt.new()
	var dark := gart.create_dark_overlay()

	for aid: String in expected_arenas:
		_expect(Maps.ARENAS.has(aid), "arena exists in Maps.ARENAS: " + aid)
		_expect(aid in Protocol.MAPS, "arena exists in Protocol.MAPS: " + aid)
		_expect(Palette.MAPS.has(aid), "arena has PT-BR label in Palette.MAPS: " + aid)
		_expect(Palette.backdrop_for(aid) != null and Palette.card_for(aid) != null,
				"arena has menu backdrop and card: " + aid)
		var lvls: Array = Maps.levels(aid)
		if aid == "ice":
			_expect(lvls.size() == 7, "ice preserves all 7 layouts")
		elif aid != "abyss":
			_expect(lvls.size() >= 4, aid + " has 4+ rotating layouts (got %d)" % lvls.size())
			# Verify round rotation deals all layouts without immediate repeat
			var rot := Arena.new()
			rot.setup({"humans": 2, "bots": 0, "map": aid, "seed": 77})
			var seen := {rot.state.level: true}
			var repeats := 0
			for _r in 24:
				var prev: String = rot.state.level
				rot._round()
				seen[rot.state.level] = true
				repeats += int(rot.state.level == prev)
			_expect(repeats == 0, aid + ": layouts never repeat back-to-back")
			_expect(seen.size() == lvls.size(), aid + ": rotation deals all %d layouts (saw %d)" % [lvls.size(), seen.size()])

		for lvl: String in lvls:
			_expect(lvl in Maps.LEVELS, lvl + " registered in Maps.LEVELS")
			if lvl == "abyss":
				continue
			var rows: Array = Maps.LAYOUTS[lvl]
			_expect(rows.size() == Maps.ROWS and rows.all(func(r: String) -> bool: return r.length() == Maps.COLS),
					lvl + ": valid 32x18 grid")
			var grid := Maps.new(lvl)
			_expect(grid.starts.size() == 4, lvl + ": 4 spawns")
			for foot: Vector2 in grid.starts:
				var p := foot * Maps.TILE - Vector2(0, R.HALF.y)
				_expect(not grid.blocked(p, R.HALF) and grid.kind(foot * Maps.TILE) == Maps.STONE,
						lvl + ": safe unobstructed spawn on STONE")
			var a := Arena.new()
			a.setup({"humans": 2, "bots": 0, "map": lvl, "seed": 31})
			_expect(_plain(a.state), lvl + ": state is 100% plain data")
			scene.arrange(lvl, 0)
			_expect(scene._bg.texture != null, lvl + ": Landscape renders backdrop")
			gart.present(a.state, 1.0)

	dark.free()
	gart.free()
	scene.free()


func _test_23_gimmicks() -> void:
	_expect(Gimmicks.ALL_GIMMICK_TYPES.size() == 23, "All 23 gimmick types catalogued")

	# 1. JumpPad (launches fighter, resets air_dash, compresses/animates, launches arrow)
	var a := _sandbox()
	var f0: Dictionary = a.state.fighters[0]
	var pad := a._gimmicks.add_jump_pad(Vector2(200, 800), Vector2.UP, 60.0)
	a._runtime[0].air_dash = false
	var dropped := a._combat._arrow(1, "normal", Vector2(200, 792), Vector2.ZERO)
	dropped.stuck = true
	a.step([])
	_expect(f0.vel.y <= -1200.0 and not f0.grounded, "JumpPad launches fighter upward")
	_expect(a._runtime[0].air_dash and pad.anim > 0, "JumpPad resets air_dash and triggers spring animation")
	_expect(dropped.vel.y < -300.0, "JumpPad launches fallen arrows")

	# 2. CrackedPlatform + CRACK tile 2.0s respawn!
	a = _sandbox()
	f0 = a.state.fighters[0]
	var cp := a._gimmicks.add_cracked_platform(Rect2(600, 500, 120, 24))
	f0.pos = Vector2(660, 500 - R.HALF.y)
	f0.grounded = true
	a.step([])
	_expect(cp.state == "shaking", "CrackedPlatform starts shaking on step")
	for _i in Gimmicks.CRACK_SHAKE_TICKS + 2:
		a.step([])
	_expect(cp.state == "dead" and cp.shift > 0.0, "CrackedPlatform shatters after shake duration")
	f0.pos = Vector2(200, 768)
	for _i in Gimmicks.CRACK_RESPAWN_TICKS + 2:
		a.step([])
	_expect(cp.state == "intact" and cp.shift == 0.0, "CrackedPlatform regenerates after 2.0s (240 ticks)")

	# Also verify grid CRACK cell respawn after 2.0s in ice_cave!
	var ice_a := Arena.new()
	ice_a.setup({"humans": 2, "bots": 0, "map": "ice_cave", "seed": 5})
	for _i in R.COUNTDOWN:
		ice_a.step([])
	var crack_cell := Vector2i(14, 16)
	ice_a.state.fighters[0].pos = Vector2(725, 768)
	ice_a.state.fighters[1].pos = Vector2(200, 468)
	for _i in R.CRACK_FUSE + 2:
		ice_a.step([])
	_expect(ice_a._map.cells[crack_cell.y * Maps.COLS + crack_cell.x] == 0, "ice CRACK cell breaks")
	ice_a.state.fighters[0].pos = Vector2(200, 468)
	for _i in Gimmicks.CRACK_RESPAWN_TICKS + 4:
		ice_a.step([])
	_expect(ice_a._map.cells[crack_cell.y * Maps.COLS + crack_cell.x] == Maps.CRACK,
			"ice CRACK cell regenerates after 2.0s")

	# 3. Icicle (proximity trigger, arrow trigger, falls and kills fighter)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var ic := a._gimmicks.add_icicle(Vector2(200, 500))
	f0.pos = Vector2(200, 768)
	a.step([])
	_expect(ic.state == "shaking", "Icicle shakes when fighter passes underneath")
	for _i in 95:
		a.step([])
		if not f0.alive:
			break
	_expect(not f0.alive and ic.state == "broken", "Icicle falls and kills fighter on impact")

	# 4. SwitchBlock (Red/Blue alternation, 0.5s flash warning, arrow trigger, Squish death)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var sb_red := a._gimmicks.add_switch_block(Rect2(500, 500, 100, 50), "red")
	var sb_blue := a._gimmicks.add_switch_block(Rect2(150, 740, 100, 60), "blue")
	a._gimmicks.add_switch_trigger(Vector2(360, 750))
	_expect(sb_red.solid and not sb_blue.solid, "SwitchBlock starts with Red solid and Blue open")
	f0.pos = Vector2(200, 768) # inside Blue block
	a._combat._arrow(1, "normal", Vector2(345, 750), Vector2(1200, 0))
	a.step([])
	_expect(a._gimmicks.data.switch_flash > 0 and a._gimmicks.data.switch_flash <= Gimmicks.SWITCH_FLASH_TICKS,
			"SwitchBlock triggers 0.5s (60 tick) flash warning on arrow hit")
	_expect(f0.alive and not sb_blue.solid, "SwitchBlock waits full 0.5s warning before solidifying")
	for _i in Gimmicks.SWITCH_FLASH_TICKS + 2:
		a.step([])
	_expect(not sb_red.solid and sb_blue.solid, "SwitchBlock toggles Red -> Blue after warning")
	_expect(not f0.alive, "SwitchBlock kills overlapping fighter by Squish")

	# 5. ShiftBlock (6.0s cycle + Squish against wall)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var sh := a._gimmicks.add_shift_block(Rect2(140, 700, 100, 100), Vector2(360, 700), Gimmicks.SHIFT_MOVE_INTERVAL)
	sh.timer = 1
	_expect(sh.interval == Gimmicks.SHIFT_MOVE_INTERVAL, "ShiftBlock uses 6.0s (720 tick) cycle")
	# Place fighter pinned between ShiftBlock and stone ledge at x=450..500? Use ice_hall wall or test push + squish
	var wall_a := Arena.new()
	wall_a.setup({"humans": 2, "bots": 0, "map": "ice_hall", "seed": 2})
	for _i in R.COUNTDOWN:
		wall_a.step([])
	wall_a._gimmicks.clear()
	wall_a.state.gimmicks = wall_a._gimmicks.data
	var wf0: Dictionary = wall_a.state.fighters[0]
	wf0.invuln = 0.0
	wf0.pos = Vector2(1480, 450) # right against wall at x=1500
	var sh2 := wall_a._gimmicks.add_shift_block(Rect2(1320, 400, 100, 100), Vector2(1420, 400))
	sh2.timer = 1
	for _i in Gimmicks.SHIFT_SHAKE_TICKS + 45:
		wall_a.step([])
		if not wf0.alive:
			break
	_expect(not wf0.alive, "ShiftBlock crushes (Squish) fighter pressed against solid wall")

	# 6. MovingPlatform (carries fighter and stuck arrow)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var mp := a._gimmicks.add_moving_platform(Vector2(600, 560), Vector2(850, 560), Vector2(140, 24), true)
	mp.timer = 1
	f0.pos = Vector2(620, 560 - R.HALF.y)
	f0.grounded = true
	f0.ammo = ["normal", "normal", "normal", "normal", "normal", "normal"] # full quiver so arrow stays stuck
	var mp_arrow := a._combat._arrow(0, "normal", Vector2(710, 558), Vector2.ZERO)
	mp_arrow.stuck = true
	var start_x: float = f0.pos.x
	for _i in Gimmicks.MOVING_SHAKE_TICKS + 45:
		a.step([])
	_expect(f0.pos.x > start_x + 25.0 and mp_arrow.pos.x > 735.0,
			"MovingPlatform transports fighter and stuck arrows")

	# 7. LoopPlatform (wraps screen and sinks 10px under weight)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var lp := a._gimmicks.add_loop_platform(Vector2(1585, 450), Vector2.RIGHT, Vector2(120, 22))
	f0.pos = Vector2(1595, 450 - R.HALF.y)
	f0.grounded = true
	for _i in 35:
		a.step([])
	_expect(lp.pos.x < 100.0, "LoopPlatform wraps seamlessly across screen boundary")
	_expect(lp.sink > 3.0 and lp.sink <= Gimmicks.LOOP_MAX_SINK + 0.01, "LoopPlatform sinks under fighter weight")

	# 8. RotatePlatform (orbits around center and carries rider)
	a = _sandbox()
	f0 = a.state.fighters[0]
	a._gimmicks.add_rotate_platforms(Vector2(800, 450), 140.0, 4, 1.0, Vector2(100, 20))
	var rp: Dictionary = a._gimmicks.data.rotate_platforms[0]
	var rp_start: Vector2 = rp.pos
	f0.pos = Vector2(rp.pos.x, rp.pos.y - rp.size.y * 0.5 - R.HALF.y)
	f0.grounded = true
	var f_start: Vector2 = f0.pos
	for _i in 30:
		a.step([])
	_expect(rp.pos.distance_to(rp_start) > 20.0 and f0.pos.distance_to(f_start) > 15.0,
			"RotatePlatform orbits around center and transports rider")

	# 9. GhostPlatform (cycles solid -> blinking -> intangible)
	a = _sandbox()
	var gp := a._gimmicks.add_ghost_platform(Rect2(600, 500, 150, 20), 0)
	_expect(gp.solid and not gp.blinking, "GhostPlatform starts solid")
	for _i in Gimmicks.GHOST_SOLID_TICKS + 5:
		a.step([])
	_expect(gp.solid and gp.blinking, "GhostPlatform blinks before vanishing")
	for _i in Gimmicks.GHOST_BLINK_TICKS + 5:
		a.step([])
	_expect(not gp.solid and gp.alpha < 0.3, "GhostPlatform becomes intangible")

	# 10. MoonGlassBlock (solid to players, bounces arrows, shatters with explosion)
	a = _sandbox()
	var mg := a._gimmicks.add_moon_glass(Rect2(600, 400, 100, 100))
	_expect(a._gimmicks.solid_at(Vector2(650, 450)), "MoonGlassBlock is solid")
	var mg_arrow := a._combat._arrow(0, "normal", Vector2(594, 450), Vector2(1200, 0))
	a.step([])
	a.step([])
	_expect(mg_arrow.vel.x < 0.0 and mg.flash > 0 and mg.intact, "MoonGlassBlock rebounds arrows with flash")
	a._combat._arrow(0, "bomb", Vector2(594, 450), Vector2(1200, 0))
	a.step([])
	a.step([])
	_expect(not mg.intact, "MoonGlassBlock shatters when struck by bomb/explosion")

	# 11. ProximityBlock (disappears < 210px, reappears > 260px)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var pb := a._gimmicks.add_proximity_block(Rect2(700, 500, 100, 50))
	f0.pos = Vector2(200, 768)
	a.step([])
	_expect(pb.solid, "ProximityBlock stays solid when fighters are > 260px away")
	f0.pos = Vector2(750, 620) # ~95px from center (750, 525)
	a.step([])
	_expect(not pb.solid, "ProximityBlock turns intangible inside 210px")
	f0.pos = Vector2(750, 760) # 235px (hysteresis band 210..260px -> stays open!)
	a.step([])
	_expect(not pb.solid, "ProximityBlock respects 210/260px hysteresis band")
	f0.pos = Vector2(200, 768) # far away > 260px
	a.step([])
	_expect(pb.solid, "ProximityBlock reappears beyond 260px")

	# 12. SensorBlock (beam triggers closing slam)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var sen := a._gimmicks.add_sensor_block(Rect2(400, 700, 100, 100), Vector2(650, 700), Vector2.RIGHT, 320.0)
	f0.pos = Vector2(200, 768)
	a.step([])
	_expect(sen.state == "armed", "SensorBlock stays armed when beam is clear")
	f0.pos = Vector2(620, 768) # crosses beam to the right
	a.step([])
	_expect(sen.state == "closing", "SensorBlock triggers immediately when fighter crosses beam")

	# 13. HotCoals (2x speed, prevents standing still, burns wings)
	a = _sandbox()
	f0 = a.state.fighters[0]
	a._gimmicks.add_hot_coals(Rect2(100, 790, 350, 16))
	f0.pos = Vector2(200, 768)
	f0.facing = 1
	for _i in 25:
		a.step([{}]) # zero movement input!
	_expect(f0.vel.x > R.HEROES[f0.hero].run * 1.4, "HotCoals forces frantic 2x running and prevents standing still")
	_expect(f0.get("wings_burn", 0.0) > 0.0, "HotCoals burns wings")

	# 14. Mud (40% run speed and 40% dash speed)
	a = _sandbox()
	f0 = a.state.fighters[0]
	a._gimmicks.add_mud(Rect2(100, 790, 350, 16))
	f0.pos = Vector2(200, 768)
	for _i in 30:
		a.step([{"move": Vector2.RIGHT}])
	var normal_run: float = R.HEROES[f0.hero].run
	_expect(absf(f0.vel.x - normal_run * 0.40) < 12.0,
			"Mud caps run speed to 40%% (got %.1f vs %.1f)" % [f0.vel.x, normal_run * 0.40])
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	var normal_dash: float = R.HEROES[f0.hero].dash
	_expect(absf(f0.vel.x - normal_dash * 0.40) < 15.0,
			"Mud caps dash speed to 40%% (got %.1f vs %.1f)" % [f0.vel.x, normal_dash * 0.40])

	# 15. Spikeball (orbits and kills fighter on contact)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var spb := a._gimmicks.add_spikeball(Vector2(200, 668), 100.0, PI * 0.5, 1.0)
	f0.pos = Vector2(200, 768)
	a.step([])
	_expect(not f0.alive and spb.angle > PI * 0.5, "Spikeball swings on chain and kills on contact")

	# 16. Lantern (cut by arrow -> falls -> explodes into lethal fire pool!)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var lan := a._gimmicks.add_lantern(Vector2(250, 620), 60.0)
	f0.pos = Vector2(250, 768)
	a._combat._arrow(1, "normal", Vector2(236, 680), Vector2(1200, 0))
	a.step([])
	_expect(lan.state == "falling", "Lantern detaches and falls when cut by arrow")
	for _i in 90:
		a.step([])
		if not a._gimmicks.data.fire_pools.is_empty():
			break
	_expect(lan.state == "out" and not a._gimmicks.data.fire_pools.is_empty(),
			"Lantern explodes into temporary fire pool on landing")
	_expect(not f0.alive, "Lantern explosion/fire pool eliminates fighter underneath")

	# 17. ExplodingOrb (detonates on arrow hit and kills nearby fighter)
	a = _sandbox()
	f0 = a.state.fighters[0]
	var orb := a._gimmicks.add_exploding_orb(Vector2(280, 760), "bomb")
	f0.pos = Vector2(210, 768)
	a._combat._arrow(1, "normal", Vector2(265, 760), Vector2(1200, 0))
	a.step([])
	_expect(not orb.alive and not f0.alive, "ExplodingOrb detonates on arrow hit and kills fighter in blast")

	# 18. Lava (rises, kills fighters, melts ICE tiles!)
	var lava_a := Arena.new()
	lava_a.setup({"humans": 2, "bots": 0, "map": "ice_night", "seed": 9})
	for _i in R.COUNTDOWN:
		lava_a.step([])
	var lf0: Dictionary = lava_a.state.fighters[0]
	lf0.invuln = 0.0
	lf0.pos = Vector2(800, 768)
	# ice_night row 16 cols 12..19 (y=800..850) is ICE
	_expect(lava_a._map.cells[16 * Maps.COLS + 14] == Maps.ICE, "ice_night has ICE floor before lava")
	lava_a._gimmicks.configure_lava("always", 790.0, 790.0)
	lava_a.step([])
	_expect(not lf0.alive, "Lava eliminates fighters on contact")
	_expect(lava_a._map.cells[16 * Maps.COLS + 14] == 0, "Lava melts ICE tiles it submerges")

	# 19. Tornado (lifts fighters upward and curves arrows upward)
	a = _sandbox()
	f0 = a.state.fighters[0]
	a._gimmicks.add_tornado(Vector2(700, 820), 120.0, 600.0)
	f0.pos = Vector2(700, 600)
	f0.grounded = false
	f0.vel = Vector2.ZERO
	var t_arrow := a._combat._arrow(0, "normal", Vector2(670, 500), Vector2(600, 0))
	for _i in 15:
		a.step([])
	_expect(f0.vel.y < -40.0 and f0.pos.y < 600.0, "Tornado lifts fighters upward against gravity")
	_expect(t_arrow.vel.y < -30.0, "Tornado curves flying arrows upward")

	# 20. CataclysmBlock (shakes and collapses progressively)
	a = _sandbox()
	var cb := a._gimmicks.add_cataclysm_block(Rect2(600, 400, 100, 50), 2)
	_expect(a._gimmicks.solid_at(Vector2(650, 425)), "CataclysmBlock starts solid")
	for _i in 3:
		a.step([])
	_expect(cb.state == "shaking", "CataclysmBlock shakes before collapse")
	for _i in Gimmicks.CATACLYSM_SHAKE_TICKS + 5:
		a.step([])
	_expect(cb.state == "falling" and not a._gimmicks.solid_at(Vector2(650, 425)),
			"CataclysmBlock collapses and stops blocking")

	# 21. Wind (pushes airborne fighters and deflects arrows)
	a = _sandbox()
	f0 = a.state.fighters[0]
	a._gimmicks.set_wind(Vector2.RIGHT, 500.0, 400, 200)
	f0.pos = Vector2(800, 400)
	f0.grounded = false
	var w_arrow := a._combat._arrow(0, "normal", Vector2(800, 300), Vector2(0, -400))
	for _i in 12:
		a.step([])
	_expect(f0.vel.x > 25.0 and w_arrow.vel.x > 15.0, "Wind pushes airborne fighters and deflects arrows")

	# 22. LowGravity (reduces gravity for fighters and arrows)
	var normal_g := _sandbox()
	var low_g := _sandbox()
	low_g._gimmicks.set_low_gravity(Gimmicks.LOW_GRAVITY_MULT)
	for x_a: Arena in [normal_g, low_g]:
		x_a.state.fighters[0].pos = Vector2(700, 400)
		x_a.state.fighters[0].grounded = false
		x_a.state.fighters[0].vel = Vector2.ZERO
	for _i in 20:
		normal_g.step([])
		low_g.step([])
	_expect(low_g.state.fighters[0].vel.y < normal_g.state.fighters[0].vel.y * 0.70,
			"LowGravity reduces fighter fall speed proportionally")

	# 23. Darkness (sets darkness level + dynamic lighting overlay)
	a = _sandbox()
	a._gimmicks.set_darkness(0.85, 30)
	_expect(is_equal_approx(a._gimmicks.data.darkness, 0.85), "Darkness sets atmospheric darkness")
	for _i in 32:
		a.step([])
	_expect(is_zero_approx(a._gimmicks.data.darkness), "Timed Darkness clears cleanly after duration")


func _test_procedural_cataclysm_20_seeds() -> void:
	_expect(Gimmicks.BLOCK_STYLES.size() == 11, "Cataclysm defines all 11 REA block styles")
	var seen_styles := {}
	var scene := Landscape.new()
	for s in range(1, 21):
		var a1 := Arena.new()
		var a2 := Arena.new()
		a1.setup({"humans": 2, "bots": 0, "map": "abyss", "seed": s * 97 + 13})
		a2.setup({"humans": 2, "bots": 0, "map": "abyss", "seed": s * 97 + 13})
		_expect(a1._map.cells == a2._map.cells and a1._map.starts == a2._map.starts,
				"abyss seed %d: 100%% deterministic geometry" % s)
		_expect(a1.state.gimmicks.procedural_style == a2.state.gimmicks.procedural_style,
				"abyss seed %d: deterministic style & gimmicks" % s)
		_expect(Gimmicks.validate_navigability(a1._map),
				"abyss seed %d: passes full navigability validation" % s)
		_expect(_plain(a1.state), "abyss seed %d: plain state for replay/LAN" % s)
		for part: String in str(a1.state.gimmicks.procedural_style).split("+"):
			seen_styles[part] = true
		scene.arrange("abyss", 0, a1.state.get("procedural_cells", []))
		_expect(scene._bg.texture != null and scene._layer != null,
				"abyss seed %d: renders procedural geometry in Landscape" % s)
	_expect(seen_styles.size() >= 8, "20 seeds exercise diverse block styles (saw %d/11)" % seen_styles.size())

	# Explicitly test every single one of the 11 block styles directly
	var g := Gimmicks.new(Maps.new("abyss"), [])
	for style: String in Gimmicks.BLOCK_STYLES:
		var cells := PackedByteArray()
		cells.resize(Maps.COLS * Maps.ROWS)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(style)
		Gimmicks._stamp_style(cells, style, rng)
		var starts := Gimmicks._ensure_navigable_and_spawns(cells, rng)
		var m := Maps.new("abyss")
		m.load_custom("abyss", cells, starts)
		_expect(Gimmicks.validate_navigability(m), "Cataclysm style %s is navigable" % style)
	scene.free()


func _test_bots_on_new_arenas() -> void:
	for aid: String in ["forge", "court", "moon", "vessel", "abyss"]:
		var a := Arena.new()
		a.setup({"humans": 0, "bots": 4, "map": aid, "mode": "versus", "seed": 42, "target": 3})
		for _t in 10 * R.HZ:
			a.step([])
			if a.state.phase == "matchover":
				break
		_expect(a.state.tick > R.COUNTDOWN, aid + ": 4 bots simulate cleanly for 10s without errors")


func _test_synergies_b4_b2_b1() -> void:
	# 1. HotCoals burns real B2 Wings (suppresses mid-air wing flap while burning)
	var a := _sandbox()
	var f0: Dictionary = a.state.fighters[0]
	f0["wings"] = true
	a._gimmicks.add_hot_coals(Rect2(100, 790, 350, 16))
	f0.pos = Vector2(200, 768)
	a.step([{}])
	_expect(f0.get("wings_burn", 0.0) > 0.0, "Synergy B4xB2: HotCoals burns real B2 Wings")
	f0.grounded = false
	f0.pos = Vector2(200, 700)
	f0.vel = Vector2(0.0, 200.0)
	a._runtime[0].coyote = 0
	a.step([{"jump": true, "jump_held": true}])
	_expect(f0.vel.y > 0.0, "Synergy B4xB2: Burned Wings cannot flap mid-air until cooldown expires")

	# 2. Lava burns B2 Bramble nodes (both arena Lava and Lava Orb)
	a = _sandbox()
	a.state.brambles.append({"pos": Vector2(400, 820), "radius": 20.0, "life": 8.0, "owner": 0, "delay": 0.0})
	a._gimmicks.configure_lava("always", 790.0, 790.0)
	a.step([])
	_expect(a.state.brambles.is_empty(), "Synergy B4xB2: Arena Lava burns submerged Bramble nodes")

	# 3. Nyx blink_target respects dynamic solid blocks (MoonGlassBlock / CataclysmBlock)
	var nyx_a := Arena.new()
	nyx_a.setup({"humans": 2, "bots": 0, "characters": ["nyx", "kazan"], "map": "moss", "seed": 17})
	# Explicit historical fixture, not a selectable lineup.
	nyx_a.state.fighters[0].hero = "nyx"
	nyx_a.state.fighters[1].hero = "kazan"
	for _i in R.COUNTDOWN:
		nyx_a.step([])
	nyx_a._gimmicks.clear()
	nyx_a.state.gimmicks = nyx_a._gimmicks.data
	nyx_a._gimmicks.add_moon_glass(Rect2(500, 700, 120, 100))
	var dest := nyx_a._movement.blink_target(Vector2(420, 750), Vector2.RIGHT, 140.0, R.HALF)
	_expect(not nyx_a._gimmicks.blocked_dynamic(dest, R.HALF),
			"Synergy B4xB1: Nyx blink_target never lands inside MoonGlassBlock")

	# 4. Kazan Salto da Fenix respects CataclysmBlock dynamic solid
	var kaz: Dictionary = nyx_a.state.fighters[1]
	kaz.invuln = 0.0
	kaz.pos = Vector2(440, 750)
	kaz.grounded = false
	nyx_a._gimmicks.clear()
	nyx_a._gimmicks.add_cataclysm_block(Rect2(500, 700, 100, 100), 600)
	nyx_a.step([{}, {"ult": true, "aim": Vector2.RIGHT}])
	for _i in 24:
		nyx_a.step([{}, {}])
	_expect(not nyx_a._gimmicks.blocked_dynamic(kaz.pos, kaz.half),
			"Synergy B4xB1: Kazan Fenix surge respects CataclysmBlock solid collision")

	# 5. DarkOverlay cooperates with B2 dark_orb without errors
	a = _sandbox()
	a.state.orbs.dark = 8.0
	a._gimmicks.set_darkness(0.84)
	var gart := GimmicksArt.new()
	var dark := gart.create_dark_overlay()
	gart.present(a.state, 1.0)
	_expect(dark.state.orbs.dark == 8.0 and dark.state.gimmicks.darkness == 0.84,
			"Synergy B4xB2: DarkOverlay unifies arena Darkness and Dark Orb")
	dark.free()
	gart.free()
