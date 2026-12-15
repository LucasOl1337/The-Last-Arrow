extends SceneTree

## Comprehensive Pacote B5 verification suite:
## - 13 enemy families (45 instantiable subtypes + REA aliases)
## - All 5 unique multiphase bosses with exact REA HP formulas & phase mechanics
## - Full 12-stage Campaign + 2 Gauntlets (Horda das Sombras & Horda dos Arqueiros)
## - Mundo das Fendas (Dark World: 4 boss campaigns + 5-boss Boss Rush)
## - 3 Difficulties (Normal / Hardcore / Lendário) + TeamReviver + fendas.cfg persistence
## - SwarmArt pixel-art rendering for all 13 families & 5 bosses without errors
## - 120 Hz performance check (< 0.5 ms/step)
const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const Swarm := preload("res://sim/swarm.gd")
const Bosses := preload("res://sim/bosses.gd")
const Campaign := preload("res://sim/campaign.gd")
const DarkWorld := preload("res://sim/dark_world.gd")
const SwarmArt := preload("res://render/swarm_art.gd")
const R := Arena.R

var checks := 0
var failures := 0


func _expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + label)


func _hero(id: int, pos: Vector2) -> Dictionary:
	return {
		"id": id, "pos": pos, "half": Vector2(17, 32), "alive": true, "invuln": 0.0,
		"action": "idle", "vel": Vector2.ZERO, "aim": Vector2.RIGHT, "shield": false,
		"kills": 0, "score": 0, "stomps": 0, "ammo": ["normal", "normal", "normal"],
	}


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	_test_bestiary_catalog_and_45_subtypes()
	_test_signature_enemy_mechanics()
	_test_all_5_bosses_and_hp_formulas()
	_test_12_fendas_and_2_gauntlets()
	_test_dark_world_5_campaigns_and_difficulties()
	_test_team_reviver_and_persistence()
	await _test_swarm_art_rendering()
	_test_performance()
	print("Bestiary & Bosses REA: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _test_bestiary_catalog_and_45_subtypes() -> void:
	_expect(Swarm.FAMILIES.size() == 13, "Exact 13 enemy families (%d)" % Swarm.FAMILIES.size())
	_expect(Swarm.SUBTYPES.size() == 45, "Exact 45 instantiable enemy subtypes (%d)" % Swarm.SUBTYPES.size())
	var covered_families := {}
	var grid := Maps.new("roots")
	for sub: String in Swarm.SUBTYPES.keys():
		var spec: Dictionary = Swarm.SUBTYPES[sub]
		covered_families[spec.family] = true
		var hero := _hero(0, Vector2(950, 500))
		var world := {"monsters": [], "hazards": [], "fighters": [hero], "arrows": []}
		var events: Array = []
		var swarm := Swarm.new(world, grid, events, false)
		swarm.spawn(sub, Vector2(400, 320), 0)
		_expect(world.monsters.size() == 1, "Spawned subtype %s" % sub)
		var m: Dictionary = world.monsters[0]
		_expect(m.subtype == sub and m.kind == spec.family and m.hp == int(spec.hp),
				"Subtype %s has family=%s hp=%d" % [sub, spec.family, int(spec.hp)])
		m.spawn = 0.0
		m.cd = 0.05
		for _t in 140:
			swarm.step()
		_expect(not is_nan(m.pos.x) and not is_nan(m.pos.y) and m.pos.x >= 0.0 and m.pos.x < Maps.WIDTH,
				"Subtype %s stays valid & wrapped after 140 ticks" % sub)
		m.hp = 0
		swarm.step()
	_expect(covered_families.size() == 13, "All 13 families covered by the 45 subtypes")
	for alias: String in Swarm.ALIASES.keys():
		var target_name: String = Swarm.resolve_subtype(alias)
		_expect(Swarm.SUBTYPES.has(target_name) or Bosses.is_boss(target_name), "REA alias %s resolves to %s" % [alias, target_name])


func _test_signature_enemy_mechanics() -> void:
	# 1. Green Wisp dodges incoming arrows even in Normal mode.
	var grid := Maps.new("rift1")
	var hero := _hero(0, Vector2(800, 468))
	var world := {"monsters": [], "hazards": [], "fighters": [hero], "arrows": []}
	var events: Array = []
	var swarm := Swarm.new(world, grid, events, false)
	swarm.spawn("green_wisp", Vector2(800, 300), 1)
	var gw: Dictionary = world.monsters[0]
	gw.spawn = 0.0
	gw.cd = 5.0
	world.arrows.append({"pos": gw.pos + Vector2(-130, 0), "vel": Vector2(1200, 0), "stuck": false})
	swarm.step()
	_expect(absf(Vector2(gw.vel).y) > 200.0, "Green Wisp dodges arrows in Normal mode")

	# 2. Fire Elemental phases through walls & is stomp-immune.
	world.monsters.clear()
	world.arrows.clear()
	swarm.spawn("fire_elemental", Vector2(700, 300), 1)
	var fe: Dictionary = world.monsters[0]
	_expect(fe.ghost and fe.stomp_immune, "Fire Elemental is ghost & stomp-immune")

	# 3. Mole (5 HP + shell_hp=2) drills vertically through platforms!
	world.monsters.clear()
	swarm.spawn("mole", Vector2(800, 300), 0)
	var mole: Dictionary = world.monsters[0]
	_expect(mole.hp == 5 and int(mole.shell_hp) == 2, "Mole spawns with 5 HP and 2 shell HP")
	mole.spawn = 0.0
	mole.cd = 0.0
	hero.pos = Vector2(800, 700)
	var drilled := false
	for _t in 260:
		swarm.step()
		if mole.state == "drill":
			drilled = true
			break
	_expect(drilled, "Mole enters drill state to burrow through platforms")

	# 4. ScytheCultist fires boomerang scythe!
	world.monsters.clear()
	world.hazards.clear()
	swarm.spawn("scythe_seer", Vector2(1100, 300), 1)
	var sc: Dictionary = world.monsters[0]
	sc.spawn = 0.0
	sc.cd = 0.0
	hero.pos = Vector2(800, 300)
	var fired_scythe := false
	for _t in 300:
		swarm.step()
		for h: Dictionary in world.hazards:
			if h.kind == "scythe" and h.get("boomerang", false):
				fired_scythe = true
				break
		if fired_scythe:
			break
	_expect(fired_scythe, "ScytheCultist launches boomerang scythe")

	# 5. BombBat & SuperBombBat explode on death causing chain reactions!
	world.monsters.clear()
	world.hazards.clear()
	events.clear()
	swarm.spawn("bomb_bat", Vector2(600, 300), 1)
	swarm.spawn("slime", Vector2(660, 300), 1)
	world.monsters[0].hp = 0
	swarm.step()
	_expect(world.monsters[1].hp == 0 and events.any(func(e): return e.type == "explosion"),
			"BombBat death explosion chain-kills nearby slime")

	# 6. MimicSkeleton disguises as chest and wakes up on proximity!
	world.monsters.clear()
	swarm.spawn("mimic", Vector2(600, 300), 1)
	var mimic: Dictionary = world.monsters[0]
	_expect(mimic.disguised and mimic.state == "mimic_idle", "Mimic starts disguised as treasure chest")
	hero.pos = mimic.pos + Vector2(80, 0)
	swarm.step()
	_expect(not mimic.disguised and mimic.state == "windup", "Mimic ambushes when hero approaches")

	# 7. FlamingSkull (3 HP) is stomp-immune in real Combat (hurts stomping hero!)
	var arena := Arena.new()
	arena.setup({"mode": "campaign", "humans": 1, "stage": 1, "seed": 42})
	for _t in R.COUNTDOWN + 2:
		arena.step([])
	arena.state.monsters.clear()
	arena._campaign.swarm.spawn("skull", Vector2(600, 400), 0)
	var sk: Dictionary = arena.state.monsters[0]
	sk.spawn = 0.0
	var p0: Dictionary = arena.state.fighters[0]
	p0.invuln = 0.0
	p0.shield = false
	arena._combat._hit(sk, 0, "stomp")
	_expect(sk.hp == 3 and not p0.alive, "FlamingSkull resists stomp and burns the stomper")

	# 8. Shielded SkeletonS absorbs first arrow hit on shield before taking HP damage!
	arena.setup({"mode": "campaign", "humans": 1, "stage": 1, "seed": 43})
	for _t in R.COUNTDOWN + 2:
		arena.step([])
	arena.state.monsters.clear()
	arena._campaign.swarm.spawn("archer_s", Vector2(600, 400), 0)
	var arch: Dictionary = arena.state.monsters[0]
	arch.spawn = 0.0
	_expect(arch.shield and arch.hp == 1, "SkeletonS spawns with shield + 1 HP")
	arena._combat._hit(arch, 0, "arrow")
	_expect(not arch.shield and arch.hp == 1, "First arrow breaks SkeletonS shield without killing")
	arena._combat._hit(arch, 0, "arrow")
	_expect(arch.hp == 0, "Second arrow kills SkeletonS")

	# 9. Artificer fires homing missile destructible by hero arrow!
	world.monsters.clear()
	world.hazards.clear()
	world.arrows.clear()
	events.clear()
	hero.pos = Vector2(950, 468)
	swarm.spawn("artificer", Vector2(600, 468), 0)
	var art: Dictionary = world.monsters[0]
	art.spawn = 0.0
	art.cd = 0.0
	var missile_fired := false
	for _t in 260:
		swarm.step()
		if world.hazards.any(func(h): return h.kind == "missile"):
			missile_fired = true
			break
	_expect(missile_fired, "Artificer fires homing TechnoMissile")
	var mis: Dictionary = world.hazards[0]
	world.arrows.append({"pos": mis.pos, "vel": Vector2(-800, 0), "stuck": false, "owner": 0})
	swarm.step()
	_expect(world.hazards.is_empty(), "Hero arrow destroys homing TechnoMissile")

	# 10. Exploder (5 HP) enters armed state on proximity and detonates!
	world.monsters.clear()
	events.clear()
	swarm.spawn("exploder", Vector2(600, 468), 0)
	var exp_m: Dictionary = world.monsters[0]
	exp_m.spawn = 0.0
	hero.pos = exp_m.pos + Vector2(60, 0)
	for _t in 200:
		swarm.step()
		if exp_m.hp <= 0:
			break
	_expect(exp_m.hp == 0 and exp_m.detonated, "Exploder arms on proximity and detonates")


func _test_all_5_bosses_and_hp_formulas() -> void:
	# Verify exact REA GetMaxHealth formulas across all difficulties (0..2) and players (1..4)!
	for dif in range(3):
		for p in range(1, 5):
			_expect(Bosses.get_max_health("king_reaper", dif, p) == 5, "KingReaper HP == 5")
			_expect(Bosses.get_max_health("amaranth_captain", dif, p) == 12 + 4 * dif + 4 * p,
					"AmaranthBoss HP == 12+4d+4p")
			_expect(Bosses.get_max_health("root_hydra", dif, p) == 20 + 4 * dif + 4 * p,
					"DreadwoodBoss HP == 20+4d+4p")
			var expected_cyclops := (16 + 6 * dif) if p < 3 else (14 + 6 * dif + 2 * p)
			_expect(Bosses.get_max_health("stone_colossus", dif, p) == expected_cyclops,
					"CyclopsEye HP exact formula")
			_expect(Bosses.get_max_health("cataclysm_core", dif, p) == 12 + 3 * dif,
					"CataclysmEye HP == 12+3d")

	# Exercise each of the 5 bosses through phase 1 -> 2 -> 3 and defeat!
	var boss_list := ["cataclysm_core", "king_reaper", "amaranth_captain", "root_hydra", "stone_colossus"]
	for bkind: String in boss_list:
		var arena := Arena.new()
		arena.setup({"mode": "dark_world", "dark_world": "boss_rush", "humans": 2, "difficulty": "hardcore", "seed": 77})
		for _t in R.COUNTDOWN + 2:
			arena.step([])
		arena.state.monsters.clear()
		arena.state.hazards.clear()
		var expected_hp := Bosses.get_max_health(bkind, 1, 2)
		arena._campaign.swarm.spawn(bkind, Vector2(800, 320), expected_hp)
		var b: Dictionary = arena.state.monsters[0]
		_expect(b.hp == expected_hp and b.phase == 1, "%s spawns with exact HP %d in phase 1" % [bkind, expected_hp])
		b.spawn = 0.0
		b.cd = 0.05
		for f: Dictionary in arena.state.fighters:
			f.invuln = 5.0
		var saw_attack := false
		for _t in 360:
			arena.step([])
			if not arena.state.hazards.is_empty() or b.get("beam_active", false) \
					or not b.get("tentacles", []).is_empty() or not b.get("falling_blocks", []).is_empty():
				saw_attack = true
		_expect(saw_attack, "%s executes signature attacks in phase 1" % bkind)

		# Signature boss-specific assertions:
		if bkind == "cataclysm_core":
			var orbs_before: int = b.shield_orbs.size()
			_expect(orbs_before >= 3, "CataclysmCore has orbital shield orbs (%d)" % orbs_before)
			var hp_before: int = b.hp
			arena._combat._hit(b, 0, "arrow")
			_expect(b.shield_orbs.size() == orbs_before - 1 and b.hp == hp_before,
					"CataclysmCore shield orb absorbs arrow before core HP")
			b.shield_orbs.clear()
		elif bkind == "amaranth_captain":
			# Frontal shot blocked by 1.50 rad directional shield; rear shot deals damage!
			b.aim = Vector2.RIGHT
			arena.state.fighters[0].pos = b.pos + Vector2(180, 0)
			var hp_before: int = b.hp
			arena._combat._hit(b, 0, "arrow")
			_expect(b.hp == hp_before, "AmaranthBoss frontal directional shield blocks arrow")
			arena.state.fighters[0].pos = b.pos + Vector2(-180, 0)
			arena._combat._hit(b, 0, "arrow")
			_expect(b.hp == hp_before - 1, "AmaranthBoss takes damage when flanked from behind")
		elif bkind == "king_reaper":
			b.flash = 0.14
			arena.step([])
			_expect(b.state == "vanish", "KingReaper teleports (vanishes) when struck")
			for _t in 140:
				arena.step([])
		elif bkind == "root_hydra":
			_expect(b.eyes.size() == 3, "RootHydra has 3 wall-mounted eyes")
		elif bkind == "stone_colossus":
			_expect(b.fists.size() == 2, "StoneColossus has 2 solid crushing fists")

		# Trigger phase 2 and phase 3 transitions!
		b.hp = maxi(1, int(ceilf(float(b.max_hp) * 0.55)))
		arena.step([])
		_expect(b.phase == 2, "%s transitions to phase 2" % bkind)
		for _t in 120:
			arena.step([])
		b.hp = 1
		arena.step([])
		_expect(b.phase == 3, "%s transitions to phase 3" % bkind)
		for _t in 120:
			arena.step([])
		# Defeat completely!
		b.hp = 0
		arena.step([])
		_expect(not arena.state.monsters.has(b), "%s defeated and removed cleanly" % bkind)


func _test_12_fendas_and_2_gauntlets() -> void:
	# 1. Full 12-stage extended campaign!
	var a := Arena.new()
	a.setup({"mode": "campaign", "full_campaign": true, "humans": 2, "difficulty": "normal", "seed": 99})
	var s := a.state
	var saw_reaper := false
	for stage in range(1, 13):
		_expect(s.round == stage, "Extended campaign reaches Fenda %d/12" % stage)
		for wave in range(1, 4):
			_expect(s.wave == wave and s.monsters.size() >= 1, "Fenda %d.%d spawned monsters" % [stage, wave])
			for _t in R.COUNTDOWN:
				a.step([])
			if stage == 12 and wave == 3:
				saw_reaper = s.monsters.any(func(m): return m.kind == "king_reaper")
			for _t in 60:
				a.step([])
			for m: Dictionary in s.monsters:
				m.hp = 0
			a.step([])
		if stage < 12:
			_expect(s.phase == "roundover" and not s.cleared, "Fenda %d transitions cleanly" % stage)
			for _t in R.ROUND_OVER:
				a.step([])
	_expect(saw_reaper, "Fenda 12 finale features King Reaper")
	_expect(s.phase == "matchover" and s.cleared, "All 12 Fendas cleared cleanly")

	# 2. Both Gauntlets (6 waves each)!
	for gid: String in ["shadow_horde", "archer_horde"]:
		var ga := Arena.new()
		ga.setup({"mode": "campaign", "gauntlet": gid, "humans": 2, "difficulty": "hardcore", "seed": 111})
		var gs := ga.state
		_expect(gs.waves == 6, "Gauntlet %s has 6 waves" % gid)
		for w in range(1, 7):
			_expect(gs.wave == w and gs.monsters.size() >= 3, "Gauntlet %s wave %d spawned" % [gid, w])
			for _t in R.COUNTDOWN + 40:
				ga.step([])
			for m: Dictionary in gs.monsters:
				m.hp = 0
			ga.step([])
		_expect(gs.phase == "matchover" and gs.cleared, "Gauntlet %s cleared completely" % gid)


func _test_dark_world_5_campaigns_and_difficulties() -> void:
	_expect(DarkWorld.ORDER.size() == 5, "5 Dark World campaigns defined (incl. Boss Rush)")
	var diffs := ["normal", "hardcore", "legendary"]
	for i in DarkWorld.ORDER.size():
		var cid: String = DarkWorld.ORDER[i]
		var diff: String = diffs[i % 3]
		var a := Arena.new()
		a.setup({"mode": "dark_world", "dark_world": cid, "humans": 2, "difficulty": diff, "seed": 200 + i})
		var s := a.state
		var camp := DarkWorld.get_campaign(cid)
		var expected_lives := 4 if diff == "normal" else 0
		_expect(s.lives == expected_lives, "Dark World %s (%s) lives=%d" % [cid, diff, expected_lives])
		var bosses_seen: Array[String] = []
		for room_idx in range(1, camp.rooms.size() + 1):
			_expect(s.round == room_idx and s.monsters.size() >= 1,
					"Dark World %s room %d/%d spawned" % [cid, room_idx, camp.rooms.size()])
			for m: Dictionary in s.monsters:
				if Bosses.is_boss(m.kind):
					bosses_seen.append(m.kind)
			for _t in R.COUNTDOWN + 45:
				a.step([])
			for m: Dictionary in s.monsters:
				m.hp = 0
			a.step([])
			if room_idx < camp.rooms.size():
				_expect(s.phase == "roundover", "Dark World %s room %d -> next room" % [cid, room_idx])
				for _t in R.ROUND_OVER:
					a.step([])
		_expect(s.phase == "matchover" and s.cleared, "Dark World %s (%s) cleared!" % [cid, diff])
		if cid == "boss_rush":
			_expect(bosses_seen == ["king_reaper", "amaranth_captain", "root_hydra", "stone_colossus", "cataclysm_core"],
					"Boss Rush faces all 5 unique bosses in sequence (%s)" % [bosses_seen])


func _test_team_reviver_and_persistence() -> void:
	# Test co-op TeamReviver in Legendary Dark World (0 lives, 1.35s revive + ShockCircle)!
	var a := Arena.new()
	a.setup({"mode": "dark_world", "dark_world": "caravela", "humans": 2, "difficulty": "legendary", "seed": 303})
	for _t in R.COUNTDOWN + 2:
		a.step([])
	var p0: Dictionary = a.state.fighters[0]
	var p1: Dictionary = a.state.fighters[1]
	p0.invuln = 10.0
	p1.invuln = 0.0
	a._combat.hazard(p1)
	a.step([])
	_expect(not p1.alive and a.state.lives == 0 and a.state.phase == "playing",
			"Downed ally awaits TeamReviver in Legendary mode")
	# Move P0 right onto P1's corpse & place a nearby hazard to test ShockCircle clearing!
	p0.pos = p1.pos + Vector2(18.0, 0.0)
	a.state.hazards.append({"pos": p1.pos + Vector2(70.0, 0.0), "vel": Vector2.ZERO, "radius": 10.0,
			"kind": "orb", "life": 5.0, "owner": 99, "arm": 0.0, "turn": 0.0, "target": -1, "age": 0.0})
	var revived_event := false
	for _t in 200:
		p0.pos = p1.pos + Vector2(18.0, 0.0)
		p0.vel = Vector2.ZERO
		a.step([])
		for e: Dictionary in a.events:
			if e.type == "revive" and e.target == p1.id:
				revived_event = true
		if p1.alive:
			break
	_expect(p1.alive and revived_event and p1.invuln > 0.5 and a.state.hazards.is_empty(),
			"TeamReviver restores fallen ally with invuln & ShockCircle clearing nearby hazards")

	# Test persistence to isolated test cfg path (exact user://fendas.cfg format without polluting player save!)
	var test_path := "user://test_fendas_b5_rea.cfg"
	var err := DarkWorld.save_progress("dark_world", "boss_rush", DarkWorld.Difficulty.LEGENDARY, true, {"ticks": 4200, "kills": 25}, test_path)
	_expect(err == OK, "Saved Dark World progress cleanly")
	var loaded := DarkWorld.load_progress(test_path)
	_expect(loaded.dark_world.has("boss_rush_legendary") and loaded.dark_world.boss_rush_legendary.cleared,
			"Loaded saved Dark World Boss Rush Legendary record cleanly")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))


func _test_swarm_art_rendering() -> void:
	var art := SwarmArt.new()
	for key: String in SwarmArt.PIXEL_ART.keys():
		_expect(art._sprites.has(key) and art._sprites[key].normal.tex != null,
				"SwarmArt baked pixel-art sprite for %s" % key)
	var grid := Maps.new("ice_storm")
	var world := {"level": "ice_storm", "broken": 0, "hardcore": true, "monsters": [], "hazards": [],
			"fighters": [_hero(0, Vector2(800, 500))], "arrows": [],
			"revivers": [{"target": 1, "pos": Vector2(400, 500), "progress": 0.65, "duration": 1.0, "helper": 0}]}
	var swarm := Swarm.new(world, grid, [], true, 2)
	var idx := 0
	for sub: String in Swarm.SUBTYPES.keys():
		swarm.spawn(sub, Vector2(120 + (idx % 12) * 110, 120 + (idx / 12) * 110), 0)
		idx += 1
	for bkind: String in Bosses.BOSS_KINDS:
		swarm.spawn(bkind, Vector2(800, 320), 0)
	swarm.step()
	art.present(world, 1.25)
	# Spawn every hazard kind & active boss states to exercise every _draw branch!
	for m: Dictionary in world.monsters:
		m.warn = 0.5
		if m.kind == "king_reaper":
			m.beam_active = true
			m.pattern_name = "reaper_beam"
		elif m.kind == "cataclysm_core":
			m.lava_y = Maps.HEIGHT - 45.0
			m.falling_blocks.append({"pos": Vector2(400, 200), "vel": Vector2(0, 250), "half": Vector2(26, 24), "life": 2.0})
		elif m.kind == "amaranth_captain":
			m.miasma_x = 90.0
		elif m.kind == "root_hydra":
			m.bottom_miasma_y = Maps.HEIGHT - 60.0
			m.tentacles.append({"origin": Vector2(20, 400), "dir": Vector2.RIGHT, "reach": 260.0, "max_reach": 500.0, "warn": 0.0, "life": 1.0, "active": true})
	for hkind: String in ["orb", "lance", "scythe", "laser", "bolt", "missile", "bomb_drop", "bone", "blade", "frost_glob", "ember", "spore_cloud", "amaranth_shot", "prism", "arrow", "drill"]:
		world.hazards.append({"pos": Vector2(300, 300), "vel": Vector2(200, 0), "radius": 10.0, "kind": hkind, "life": 2.0, "owner": 1, "arm": 0.0})
	var vp := SubViewport.new()
	vp.size = Vector2i(960, 540)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.add_child(art)
	root.add_child(vp)
	art.present(world, 1.50)
	await process_frame
	await process_frame
	_expect(art._view.monsters.size() == 45 + Bosses.BOSS_KINDS.size(),
			"SwarmArt drew all 45 subtypes + all 6 boss forms + hazards + revivers (%d)" % art._view.monsters.size())
	vp.queue_free()


func _test_performance() -> void:
	var grid := Maps.new("roots")
	var heroes := [_hero(0, Vector2(400, 500)), _hero(1, Vector2(1200, 500))]
	var world := {"monsters": [], "hazards": [], "fighters": heroes, "arrows": []}
	var swarm := Swarm.new(world, grid, [], true, 2)
	var roster := ["slime", "bomb_bat", "green_wisp", "archer_s", "birdman", "crystal",
			"skull", "worm", "mole", "artificer", "exploder", "player_ghost", "cataclysm_core"]
	for i in roster.size():
		swarm.spawn(roster[i], Vector2(140 + i * 105, 200 + (i % 3) * 140), 0)
	var ticks := 1200
	var t0 := Time.get_ticks_usec()
	for _t in ticks:
		swarm.step()
	var us_per_tick := float(Time.get_ticks_usec() - t0) / float(ticks)
	print("Mixed 13-family + Cataclysm Core benchmark (1200 ticks): %.1f us/tick (%.3f ms/step)" % [us_per_tick, us_per_tick / 1000.0])
	_expect(us_per_tick < 500.0, "Performance < 0.5 ms/step (got %.1f us/tick)" % us_per_tick)
