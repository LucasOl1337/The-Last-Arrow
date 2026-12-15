extends RefCounted

## Multiphase boss state machines and exact REA health formulas for all 5 bosses
## of The Last Arrow (plus backward-compatible Queen metadata):
##  1. queen / cataclysm_core  - Frost Queen -> Cataclysm Core (orbital shield orbs, blades, missiles, lava/blocks)
##  2. king_reaper             - King Reaper (telegraphed sweeping beam, teleporting bombs, crystals, vanish)
##  3. amaranth_captain        - Spectral Captain (1.50 rad frontal directional shield, loop platforms, lateral miasma)
##  4. root_hydra              - Root Hydra (3 wall-mounted eyes, sweeping tentacles, spore clouds, rising miasma)
##  5. stone_colossus          - Stone Colossus (central eye + 2 solid crushing fists, bone rain, eye shots)
const Maps := preload("res://sim/maps.gd")

const DT := 1.0 / 120.0
const BOSS_KINDS := [
	"queen",
	"cataclysm_core",
	"king_reaper",
	"amaranth_captain",
	"root_hydra",
	"stone_colossus",
]
const TITLES := {
	"queen": "Rainha de Geada",
	"cataclysm_core": "Núcleo do Cataclismo",
	"king_reaper": "Rei Ceifador das Fendas",
	"amaranth_captain": "Capitão Espectral",
	"root_hydra": "Hidra das Raízes",
	"stone_colossus": "Colosso de Pedra",
}
const STATS := {
	"queen": {"radius": 42.0, "speed": 100.0, "accel": 260.0, "protect": 1.6},
	"cataclysm_core": {"radius": 44.0, "speed": 105.0, "accel": 280.0, "protect": 1.4},
	"king_reaper": {"radius": 32.0, "speed": 140.0, "accel": 420.0, "protect": 1.0},
	"amaranth_captain": {"radius": 38.0, "speed": 96.0, "accel": 240.0, "protect": 1.2},
	"root_hydra": {"radius": 40.0, "speed": 0.0, "accel": 0.0, "protect": 1.2},
	"stone_colossus": {"radius": 42.0, "speed": 72.0, "accel": 180.0, "protect": 1.3},
}
const SHIELD_BLOCK_RANGE := 1.50  # Exact REA AmaranthBoss directional shield arc (radians).


static func is_boss(kind: String) -> bool:
	return kind in BOSS_KINDS


## Exact REA GetMaxHealth(difficulty, players) formulas.
## difficulty: 0=Normal, 1=Hardcore, 2=Legendary; players: 1..4.
static func get_max_health(kind: String, difficulty := 0, players := 1) -> int:
	var dif := clampi(difficulty, 0, 2)
	var p := clampi(players, 1, 4)
	match kind:
		"king_reaper":
			return 5
		"amaranth_captain":
			return 12 + 4 * dif + 4 * p
		"root_hydra":
			return 20 + 4 * dif + 4 * p
		"stone_colossus":
			return (16 + 6 * dif) if p < 3 else (14 + 6 * dif + 2 * p)
		"cataclysm_core":
			return 12 + 3 * dif
		"queen":
			return 10 + 4 * (p - 1) + 4 * dif
		_:
			return 12 + 3 * dif


static func init_boss(m: Dictionary, grid: Maps, difficulty := 0) -> void:
	m.boss = true
	m.vulnerable = true
	m.difficulty = clampi(difficulty, 0, 2)
	match m.kind:
		"cataclysm_core":
			m.shield_orbs = _make_shield_orbs(3 + m.difficulty)
			m.orb_angle = 0.0
			m.orb_radius = 74.0
			m.lava_y = Maps.HEIGHT + 64.0
			m.lava_target = Maps.HEIGHT + 64.0
			m.falling_blocks = []
		"king_reaper":
			m.beam_active = false
			m.beam_angle = 0.0
			m.beam_sweep = 1.0
			m.beam_warn = 0.0
			m.vanish_t = 0.0
			m.teleport_sites = _reaper_sites(grid)
		"amaranth_captain":
			m.shield_arc = SHIELD_BLOCK_RANGE
			m.miasma_x = 0.0
			m.loop_platforms = [
				{"pos": Vector2(Maps.WIDTH * 0.28, Maps.HEIGHT * 0.62), "half": Vector2(72.0, 14.0), "vel": Vector2(85.0, 0.0)},
				{"pos": Vector2(Maps.WIDTH * 0.72, Maps.HEIGHT * 0.36), "half": Vector2(72.0, 14.0), "vel": Vector2(-85.0, 0.0)},
			]
		"root_hydra":
			m.pos = Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.24)
			var raw_eyes := [
				{"id": 0, "pos": Vector2(120.0, Maps.HEIGHT * 0.44), "state": "open", "timer": 4.2, "radius": 26.0},
				{"id": 1, "pos": Vector2(Maps.WIDTH - 120.0, Maps.HEIGHT * 0.44), "state": "closed", "timer": 2.4, "radius": 26.0},
				{"id": 2, "pos": Vector2(Maps.WIDTH * 0.5, 132.0), "state": "opening", "timer": 1.2, "radius": 28.0},
			]
			for eye: Dictionary in raw_eyes:
				eye.pos = _find_open_boss_spot(grid, eye.pos, Vector2(22.0, 22.0))
			m.eyes = raw_eyes
			m.tentacles = []
			m.bottom_miasma_y = Maps.HEIGHT + 40.0
			m.vulnerable = true
		"stone_colossus":
			var home := _colossus_home(grid)
			m.home_pos = home
			m.pos = home
			m.eye_open = true
			var fist_y := clampf(home.y + 115.0, 220.0, Maps.HEIGHT - 160.0)
			if grid.blocked(Vector2(Maps.WIDTH * 0.30, fist_y), Vector2(36.0, 28.0)) \
					or grid.blocked(Vector2(Maps.WIDTH * 0.70, fist_y), Vector2(36.0, 28.0)):
				fist_y = clampf(home.y - 95.0, 175.0, Maps.HEIGHT - 180.0)
			m.fists = [
				{"side": -1, "pos": Vector2(Maps.WIDTH * 0.30, fist_y), "home": Vector2(Maps.WIDTH * 0.30, fist_y),
						"vel": Vector2.ZERO, "half": Vector2(38.0, 30.0), "state": "hover", "timer": 1.2, "warn": 0.0, "lock": Vector2.ZERO},
				{"side": 1, "pos": Vector2(Maps.WIDTH * 0.70, fist_y), "home": Vector2(Maps.WIDTH * 0.70, fist_y),
						"vel": Vector2.ZERO, "half": Vector2(38.0, 30.0), "state": "hover", "timer": 2.1, "warn": 0.0, "lock": Vector2.ZERO},
			]
			m.cyclops_platforms = [
				{"pos": Vector2(Maps.WIDTH * 0.25, Maps.HEIGHT * 0.56), "half": Vector2(68.0, 14.0), "phase": 0.0},
				{"pos": Vector2(Maps.WIDTH * 0.75, Maps.HEIGHT * 0.56), "half": Vector2(68.0, 14.0), "phase": PI},
			]


static func _make_shield_orbs(count: int) -> Array:
	var orbs: Array = []
	for i in count:
		orbs.append({"angle": i * TAU / maxf(1.0, float(count)), "hp": 1, "radius": 14.0})
	return orbs


static func _find_open_boss_spot(grid: Maps, desired: Vector2, half: Vector2) -> Vector2:
	if not grid.blocked(desired, half) and not grid.solid(desired):
		return desired
	for ring in range(1, 10):
		for k in 12:
			var cand := desired + Vector2.RIGHT.rotated(k * TAU / 12.0) * (ring * 28.0)
			if cand.x < 80.0 or cand.x > Maps.WIDTH - 80.0 or cand.y < 80.0 or cand.y > Maps.HEIGHT - 80.0:
				continue
			if not grid.blocked(cand, half) and not grid.solid(cand):
				return cand
	return desired


static func _colossus_home(grid: Maps) -> Vector2:
	# Ensure the Stone Colossus eye orbit (x = 800 +/- 110, y +/- 16) stays 100% clear of solid pillars
	# (e.g., ice_hall has a central vertical pillar from y=0..500, while y=540..620 is the wide open chamber).
	var half := Vector2(34.0, 30.0)
	var candidate_ys := [195.0, 545.0, 575.0, 480.0, 320.0, 260.0, 620.0]
	for cy: float in candidate_ys:
		var lane_ok := true
		for ox: float in [-110.0, -55.0, 0.0, 55.0, 110.0]:
			var pt := Vector2(Maps.WIDTH * 0.5 + ox, cy)
			if grid.solid(pt) or grid.blocked(pt, half):
				lane_ok = false
				break
		if lane_ok:
			return Vector2(Maps.WIDTH * 0.5, cy)
	return _find_open_boss_spot(grid, Vector2(Maps.WIDTH * 0.5, 545.0), half)


static func _reaper_sites(grid: Maps) -> Array:
	var candidates := [
		Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.25),
		Vector2(Maps.WIDTH * 0.22, Maps.HEIGHT * 0.32),
		Vector2(Maps.WIDTH * 0.78, Maps.HEIGHT * 0.32),
		Vector2(Maps.WIDTH * 0.25, Maps.HEIGHT * 0.68),
		Vector2(Maps.WIDTH * 0.75, Maps.HEIGHT * 0.68),
		Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.56),
	]
	var sites: Array = []
	for p: Vector2 in candidates:
		if not grid.blocked(p, Vector2.ONE * 24.0):
			sites.append(p)
	if sites.is_empty():
		for foot: Vector2 in grid.safe_feet:
			var sp := foot - Vector2(0.0, 40.0)
			if not grid.blocked(sp, Vector2.ONE * 24.0):
				sites.append(sp)
				if sites.size() >= 4:
					break
	if sites.is_empty():
		sites.append(_find_open_boss_spot(grid, Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT * 0.3), Vector2.ONE * 24.0))
	return sites


static func step(m: Dictionary, target: Dictionary, hit: bool, swarm) -> void:
	match m.kind:
		"cataclysm_core":
			_step_cataclysm(m, target, swarm)
		"king_reaper":
			_step_king_reaper(m, target, hit, swarm)
		"amaranth_captain":
			_step_amaranth(m, target, swarm)
		"root_hydra":
			_step_root_hydra(m, target, hit, swarm)
		"stone_colossus":
			_step_stone_colossus(m, target, swarm)


static func _phase_for(m: Dictionary) -> int:
	if m.kind == "king_reaper":
		if m.hp >= 4:
			return 1
		if m.hp >= 2:
			return 2
		return 3
	var ratio := float(m.hp) / maxf(1.0, float(m.max_hp))
	return 1 if ratio > 0.66 else (2 if ratio > 0.33 else 3)


static func _dif_scale(m: Dictionary, swarm) -> float:
	var d: int = int(m.get("difficulty", 1 if swarm.hardcore else 0))
	return 1.0 if d == 0 else (0.82 if d == 1 else 0.68)


static func _phase_transition(m: Dictionary, new_phase: int, swarm) -> void:
	m.phase = new_phase
	m.pattern = 0
	m.pattern_name = ""
	swarm.state.hazards.clear()
	m.state = "roar"
	m.locked = false
	m.timer = 0.50
	m.warn = 0.0
	m.spawn = maxf(float(m.spawn), 1.15)
	m.vel = Vector2.ZERO
	if m.kind == "cataclysm_core":
		var orb_count := mini(6, 2 + new_phase + int(m.get("difficulty", 0)))
		m.shield_orbs = _make_shield_orbs(orb_count)
		m.lava_target = Maps.HEIGHT - (42.0 if new_phase == 2 else 82.0)
	elif m.kind == "root_hydra":
		for eye: Dictionary in m.eyes:
			eye.state = "open" if eye.id == (new_phase - 1) % 3 else "closed"
			eye.timer = 3.2
	elif m.kind == "amaranth_captain":
		m.miasma_x = 75.0 if new_phase == 2 else 135.0
	elif m.kind == "stone_colossus":
		m.eye_open = true
		for fist: Dictionary in m.fists:
			fist.state = "hover"
			fist.warn = 0.0
			fist.timer = 0.8


# --- 1. Núcleo do Cataclismo (CataclysmEye / evolved Queen) -------------------

static func _step_cataclysm(m: Dictionary, target: Dictionary, swarm) -> void:
	var scale := _dif_scale(m, swarm)
	var phase := _phase_for(m)
	# Orbit shield orbs & update lava/blocks every tick.
	m.orb_angle = fposmod(float(m.get("orb_angle", 0.0)) + (1.3 + 0.35 * m.phase) * DT, TAU)
	var orbs: Array = m.get("shield_orbs", [])
	for i in orbs.size():
		orbs[i].angle = fposmod(m.orb_angle + i * TAU / maxf(1.0, float(orbs.size())), TAU)
		orbs[i].pos = Maps.wrap_pos(m.pos + Vector2.from_angle(orbs[i].angle) * float(m.get("orb_radius", 74.0)))
	m.lava_y = move_toward(float(m.get("lava_y", Maps.HEIGHT + 64.0)), float(m.get("lava_target", Maps.HEIGHT + 64.0)), 42.0 * DT)
	_update_cataclysm_hazards(m, swarm)

	if phase > m.phase:
		_phase_transition(m, phase, swarm)
		return

	match m.state:
		"roar":
			m.timer -= DT
			if m.timer <= 0.0:
				swarm._idle(m, 0.55 * scale)
		"windup":
			swarm._focus(m, target, 0.35)
			if m.warn <= 0.0:
				m.locked = false
				_unleash_cataclysm(m, target, swarm, scale)
		"volley":
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 300.0 * DT)
			swarm._slide(m)
			m.spin_t -= DT
			if m.spin_t <= 0.0:
				m.spin_t = 0.10 * scale
				var arms: int = 2 + int(m.phase)
				for k in arms:
					swarm._shoot(m, Vector2.RIGHT.rotated(m.spin + k * TAU / arms), 215.0, 10.0, "cataclysm_bullet", 3.8)
				m.spin += 0.28 * m.side
			if m.timer <= 0.0:
				swarm._idle(m, 1.35 * scale)
		"charge":
			m.timer -= DT
			if swarm._slide(m) or m.timer <= 0.0:
				m.state = "stun"
				m.timer = 0.9 * scale
				m.vel *= 0.15
		"stun":
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 420.0 * DT)
			swarm._slide(m)
			if m.timer <= 0.0:
				swarm._idle(m, 0.8 * scale)
		_:
			if target.is_empty():
				swarm._drive(m, Vector2(m.vel) * 0.95)
				return
			m.aim = swarm._look(m, target)
			var goal := Vector2(Maps.WIDTH * 0.5 + sin(m.age * 0.65) * 320.0, 260.0 + cos(m.age * 0.9) * 85.0)
			swarm._seek(m, goal, float(STATS.cataclysm_core.speed) * (1.0 + 0.12 * (m.phase - 1)))
			if m.cd <= 0.0 and m.spawn <= 0.0 and swarm._token():
				var plans: Array = [
					["blades", "bullets", "missiles"],
					["missiles", "cataclysm_fall", "blades", "brood"],
					["spiral", "cataclysm_fall", "missiles", "blades"],
				][m.phase - 1]
				var pick: String = plans[m.pattern % plans.size()]
				m.pattern += 1
				m.pattern_name = pick
				var warn := 0.85 if pick in ["spiral", "cataclysm_fall"] else 0.72
				swarm._begin(m, "windup", warn * scale)
				m.aim = swarm._look(m, target)
				m.lock = target.pos


static func _unleash_cataclysm(m: Dictionary, target: Dictionary, swarm, scale: float) -> void:
	var aim: Vector2 = m.aim
	match m.pattern_name:
		"blades":
			var n: int = 3 + int(m.phase)
			for k in n:
				var d := aim.rotated((k - (n - 1) * 0.5) * 0.34)
				swarm._shoot(m, d, 320.0, 12.0, "blade", 3.4)
			swarm._idle(m, 1.35 * scale)
		"missiles":
			var n := 2 if m.phase == 1 else 3
			for k in n:
				var d := aim.rotated((k - (n - 1) * 0.5) * 0.55)
				swarm._shoot(m, d, 210.0, 11.0, "missile", 4.2, 2.2)
			swarm._idle(m, 1.45 * scale)
		"bullets":
			var n: int = 10 + 2 * int(m.phase)
			for k in n:
				swarm._shoot(m, Vector2.RIGHT.rotated(m.age + k * TAU / n), 230.0, 10.0, "cataclysm_bullet", 3.6)
			swarm._idle(m, 1.25 * scale)
		"cataclysm_fall":
			# Drop falling cataclysm rock blocks from ceiling across arena lanes.
			var blocks: Array = m.get("falling_blocks", [])
			for i in (3 + m.phase):
				var bx := fposmod(180.0 + i * 285.0 + sin(m.age * 3.0 + i) * 65.0, Maps.WIDTH)
				blocks.append({"pos": Vector2(bx, 36.0), "vel": Vector2(0.0, 260.0 + 45.0 * m.phase), "half": Vector2(26.0, 24.0), "life": 3.5})
			swarm._idle(m, 1.45 * scale)
		"brood":
			if swarm._minions() < 3 and swarm.state.monsters.size() < swarm.MAX_MONSTERS:
				var spawn_pos := Maps.wrap_pos(m.pos + Vector2(110.0 * m.side, 20.0))
				swarm.spawn("fire_elemental" if m.phase >= 2 else "wisp", spawn_pos, 1)
				swarm.state.monsters[-1].minion = true
			swarm._idle(m, 1.2 * scale)
		"spiral":
			m.state = "volley"
			m.warn = 0.0
			m.timer = 1.9 * scale
			m.spin_t = 0.0
			m.spin = aim.angle()
		_:
			swarm._idle(m, 1.2 * scale)


static func _update_cataclysm_hazards(m: Dictionary, swarm) -> void:
	var fighters: Array = swarm.state.get("fighters", [])
	# Rising lava tide at bottom.
	var lava_y: float = float(m.get("lava_y", Maps.HEIGHT + 64.0))
	if lava_y < Maps.HEIGHT - 4.0:
		for f: Dictionary in fighters:
			if swarm._alive(f) and f.pos.y + float(f.get("half", swarm.HERO_HALF).y) > lava_y:
				swarm._danger[f.id] = true
	# Falling Cataclysm blocks.
	var blocks: Array = m.get("falling_blocks", [])
	for i in range(blocks.size() - 1, -1, -1):
		var b: Dictionary = blocks[i]
		b.life -= DT
		b.pos.y += b.vel.y * DT
		if b.life <= 0.0 or b.pos.y > Maps.HEIGHT + 40.0:
			blocks.remove_at(i)
			continue
		for f: Dictionary in fighters:
			if swarm._alive(f):
				var d := Maps.delta(f.pos, b.pos)
				if absf(d.x) < b.half.x + 14.0 and absf(d.y) < b.half.y + 24.0:
					swarm._danger[f.id] = true


# --- 2. Rei Ceifador (KingReaper) ---------------------------------------------

static func _step_king_reaper(m: Dictionary, target: Dictionary, hit: bool, swarm) -> void:
	var scale := _dif_scale(m, swarm)
	var phase := _phase_for(m)
	if phase > m.phase:
		m.beam_active = false
		_phase_transition(m, phase, swarm)
		_reaper_teleport(m, target)
		return
	if hit and m.state not in ["vanish", "roar"] and m.hp > 0:
		# King Reaper vanishes immediately on taking a blow, teleporting between portals.
		m.beam_active = false
		m.state = "vanish"
		m.vulnerable = false
		m.warn = 0.0
		m.timer = 0.55 * scale
		m.vel = Vector2.ZERO
		return

	match m.state:
		"roar":
			m.timer -= DT
			m.vulnerable = false
			if m.timer <= 0.0:
				m.vulnerable = true
				swarm._idle(m, 0.5 * scale)
		"vanish":
			m.timer -= DT
			m.vulnerable = false
			if m.timer <= 0.0:
				_reaper_teleport(m, target)
				m.state = "appear"
				m.timer = 0.42
				m.spawn = 0.42
		"appear":
			m.timer -= DT
			if m.timer <= 0.0:
				m.vulnerable = true
				swarm._idle(m, 0.45 * scale)
		"windup":
			swarm._focus(m, target, 0.35)
			if m.warn <= 0.0:
				m.locked = false
				_unleash_reaper(m, target, swarm, scale)
		"beam":
			m.timer -= DT
			m.beam_active = true
			m.beam_angle += m.beam_sweep * (1.25 + 0.25 * m.phase) * DT
			_reaper_beam_check(m, swarm)
			if m.timer <= 0.0:
				m.beam_active = false
				swarm._idle(m, 1.25 * scale)
		_:
			m.beam_active = false
			m.vulnerable = m.spawn <= 0.0
			if target.is_empty():
				return
			m.aim = swarm._look(m, target)
			var goal := Vector2(Maps.WIDTH * 0.5 + cos(m.age * 0.7) * 340.0, 220.0 + sin(m.age * 1.1) * 70.0)
			swarm._seek(m, goal, float(STATS.king_reaper.speed))
			if m.cd <= 0.0 and m.spawn <= 0.0 and swarm._token():
				var plans := ["reaper_beam", "reaper_bomb", "reaper_crystal", "summon"]
				var pick: String = plans[m.pattern % plans.size()]
				m.pattern += 1
				m.pattern_name = pick
				var warn := 0.90 if pick == "reaper_beam" else 0.72
				swarm._begin(m, "windup", warn * scale)
				m.aim = swarm._look(m, target)
				m.beam_angle = m.aim.angle() - 0.55 * m.side
				m.beam_sweep = m.side
				m.side = -m.side


static func _reaper_teleport(m: Dictionary, target: Dictionary) -> void:
	var sites: Array = m.get("teleport_sites", [])
	if sites.is_empty():
		return
	var best: Vector2 = sites[0]
	var best_d := -1.0
	for site: Vector2 in sites:
		var d := Maps.delta(site, target.pos).length() if not target.is_empty() else Maps.delta(site, m.pos).length()
		if Maps.delta(site, m.pos).length() > 120.0 and d > best_d:
			best_d = d
			best = site
	m.pos = best
	m.vel = Vector2.ZERO


static func _unleash_reaper(m: Dictionary, target: Dictionary, swarm, scale: float) -> void:
	match m.pattern_name:
		"reaper_beam":
			m.state = "beam"
			m.timer = 1.15 * scale
			m.beam_active = true
		"reaper_bomb":
			var fighters: Array = swarm.state.get("fighters", [])
			var dropped := 0
			for f: Dictionary in fighters:
				if swarm._alive(f) and dropped < 3:
					var p := Maps.wrap_pos(f.pos + Vector2(0.0, -90.0))
					if not swarm.grid.solid(p):
						swarm.state.hazards.append({"pos": p, "vel": Vector2(0.0, 95.0), "radius": 15.0,
								"kind": "bomb_drop", "life": 1.35, "owner": m.id, "arm": 0.45, "turn": 0.0,
								"target": f.id, "age": 0.0, "explode_radius": 130.0})
						dropped += 1
			if dropped == 0:
				swarm._shoot(m, m.aim, 260.0, 12.0, "orb", 3.0)
			swarm._idle(m, 1.3 * scale)
		"reaper_crystal":
			if swarm._minions() < 3 and swarm.state.monsters.size() < swarm.MAX_MONSTERS:
				var p := Maps.wrap_pos(m.pos + Vector2(115.0 * m.side, 25.0))
				swarm.spawn("crystal" if m.phase < 3 else "bolt_crystal", p, 1)
				swarm.state.monsters[-1].minion = true
			swarm._shoot(m, m.aim, 320.0, 10.0, "scythe", 3.0)
			swarm._idle(m, 1.35 * scale)
		"summon":
			if swarm._minions() < 3 and swarm.state.monsters.size() < swarm.MAX_MONSTERS:
				var p := Maps.wrap_pos(m.pos + Vector2(120.0 * m.side, 40.0))
				swarm.spawn("boss_seer" if m.pattern % 2 == 0 else "boss_archer", p, 1)
				swarm.state.monsters[-1].minion = true
			swarm._idle(m, 1.25 * scale)
		_:
			swarm._idle(m, 1.1 * scale)


static func _reaper_beam_check(m: Dictionary, swarm) -> void:
	var dir := Vector2.from_angle(float(m.beam_angle))
	var end: Vector2 = swarm.grid.trace(m.pos, dir * 720.0)
	var span := Maps.delta(m.pos, end)
	var length := span.length()
	if length < 10.0:
		return
	var u := span / length
	for f: Dictionary in swarm.state.get("fighters", []):
		if not swarm._alive(f):
			continue
		var rel := Maps.delta(m.pos, f.pos)
		var proj := rel.dot(u)
		if proj < 24.0 or proj > length:
			continue
		var perp := (rel - u * proj).length()
		if perp < 22.0 and swarm.grid.clear_line(m.pos, f.pos):
			swarm._danger[f.id] = true


# --- 3. Capitão Espectral (AmaranthBoss) --------------------------------------

static func _step_amaranth(m: Dictionary, target: Dictionary, swarm) -> void:
	var scale := _dif_scale(m, swarm)
	var phase := _phase_for(m)
	# Loop platforms glide continuously across the phantom ship.
	for plat: Dictionary in m.get("loop_platforms", []):
		plat.pos = Maps.wrap_pos(plat.pos + plat.vel * DT)
	# Lateral miasma check in phase 2 and 3.
	var miasma_w: float = float(m.get("miasma_x", 0.0))
	if miasma_w > 4.0:
		var pulse := miasma_w + sin(m.age * 2.4) * 14.0
		for f: Dictionary in swarm.state.get("fighters", []):
			if swarm._alive(f) and (f.pos.x < pulse or f.pos.x > Maps.WIDTH - pulse):
				swarm._danger[f.id] = true

	if phase > m.phase:
		_phase_transition(m, phase, swarm)
		return

	match m.state:
		"roar":
			m.timer -= DT
			if m.timer <= 0.0:
				swarm._idle(m, 0.55 * scale)
		"windup":
			# Slow aim rotation while winding up so agile archers can flank behind the directional shield!
			m.warn = maxf(0.0, m.warn - DT)
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 900.0 * DT)
			swarm._slide(m)
			if m.warn > 0.35 and not target.is_empty():
				var desired: Vector2 = swarm._look(m, target)
				var diff := wrapf(desired.angle() - Vector2(m.aim).angle(), -PI, PI)
				m.aim = Vector2(m.aim).rotated(clampf(diff, -1.1 * DT, 1.1 * DT)).normalized()
			else:
				m.locked = true
			if m.warn <= 0.0:
				m.locked = false
				_unleash_amaranth(m, swarm, scale)
		_:
			if target.is_empty():
				return
			var desired: Vector2 = swarm._look(m, target)
			var diff := wrapf(desired.angle() - Vector2(m.aim).angle(), -PI, PI)
			m.aim = Vector2(m.aim).rotated(clampf(diff, -2.1 * DT, 2.1 * DT)).normalized()
			var goal := Vector2(Maps.WIDTH * 0.5 + sin(m.age * 0.55) * 360.0, Maps.HEIGHT * 0.42 + cos(m.age * 0.85) * 145.0)
			swarm._seek(m, goal, float(STATS.amaranth_captain.speed))
			if m.cd <= 0.0 and m.spawn <= 0.0 and swarm._token():
				var plans := ["cannon_fan", "spectral_ring", "crew_summon"]
				var pick: String = plans[m.pattern % plans.size()]
				m.pattern += 1
				m.pattern_name = pick
				swarm._begin(m, "windup", 0.78 * scale)


static func _unleash_amaranth(m: Dictionary, swarm, scale: float) -> void:
	var aim: Vector2 = m.aim
	match m.pattern_name:
		"cannon_fan":
			var n: int = 3 + int(m.phase)
			for k in n:
				swarm._shoot(m, aim.rotated((k - (n - 1) * 0.5) * 0.24), 310.0, 11.0, "amaranth_shot", 3.4)
			swarm._idle(m, 1.35 * scale)
		"spectral_ring":
			var n: int = 8 + 2 * int(m.phase)
			for k in n:
				swarm._shoot(m, Vector2.RIGHT.rotated(m.age + k * TAU / n), 215.0, 10.0, "amaranth_shot", 3.6)
			swarm._idle(m, 1.45 * scale)
		"crew_summon":
			if swarm._minions() < 3 and swarm.state.monsters.size() < swarm.MAX_MONSTERS:
				var p := Maps.wrap_pos(m.pos + Vector2(115.0 * m.side, 25.0))
				swarm.spawn("archer_s" if m.phase >= 2 else "green_wisp", p, 1)
				swarm.state.monsters[-1].minion = true
			swarm._shoot(m, aim, 340.0, 10.0, "amaranth_shot", 3.0)
			swarm._idle(m, 1.3 * scale)
		_:
			swarm._idle(m, 1.2 * scale)


# --- 4. Hidra das Raízes (DreadwoodBossControl + DreadEye) --------------------

static func _step_root_hydra(m: Dictionary, target: Dictionary, hit: bool, swarm) -> void:
	var scale := _dif_scale(m, swarm)
	var phase := _phase_for(m)
	# Update bottom rising miasma in P2-P3.
	var target_miasma := Maps.HEIGHT + 40.0 if m.phase == 1 else (Maps.HEIGHT - 55.0 if m.phase == 2 else Maps.HEIGHT - 102.0)
	m.bottom_miasma_y = move_toward(float(m.get("bottom_miasma_y", Maps.HEIGHT + 40.0)), target_miasma, 28.0 * DT)
	if m.bottom_miasma_y < Maps.HEIGHT - 4.0:
		for f: Dictionary in swarm.state.get("fighters", []):
			if swarm._alive(f) and f.pos.y + float(f.get("half", swarm.HERO_HALF).y) > m.bottom_miasma_y:
				swarm._danger[f.id] = true

	# Cycle 3 wall-mounted eyes (ensure at least one eye is open or opening so boss is always beatable).
	var open_count := 0
	var eyes: Array = m.get("eyes", [])
	for eye: Dictionary in eyes:
		eye.timer = float(eye.timer) - DT
		if eye.timer <= 0.0:
			match eye.state:
				"closed":
					eye.state = "opening"
					eye.timer = 0.65
				"opening":
					eye.state = "open"
					eye.timer = 3.2 * scale + 0.8
				"open":
					eye.state = "closed"
					eye.timer = 2.1 * scale
		if eye.state == "open":
			open_count += 1
	if open_count == 0 and not eyes.is_empty():
		var forced: Dictionary = eyes[int(m.age * 0.5) % eyes.size()]
		forced.state = "open"
		forced.timer = 2.6
		open_count = 1
	m.vulnerable = open_count > 0
	# Keep main anchor on the first currently open eye so arrows/melee naturally connect!
	for eye: Dictionary in eyes:
		if eye.state == "open":
			m.pos = eye.pos
			break

	# Step active sweeping tentacles.
	var tentacles: Array = m.get("tentacles", [])
	for i in range(tentacles.size() - 1, -1, -1):
		var t: Dictionary = tentacles[i]
		if t.warn > 0.0:
			t.warn -= DT
			continue
		t.life -= DT
		t.active = true
		t.reach = minf(t.max_reach, t.reach + 680.0 * DT)
		if t.life <= 0.0:
			tentacles.remove_at(i)
			continue
		var u: Vector2 = t.dir
		for f: Dictionary in swarm.state.get("fighters", []):
			if not swarm._alive(f):
				continue
			var rel := Maps.delta(t.origin, f.pos)
			var proj := rel.dot(u)
			if proj >= 0.0 and proj <= t.reach and (rel - u * proj).length() < 24.0:
				swarm._danger[f.id] = true

	if phase > m.phase:
		m.tentacles.clear()
		_phase_transition(m, phase, swarm)
		return
	if hit and m.state == "idle":
		# Quick counter-spore burst when an open eye is hit.
		if not target.is_empty():
			swarm._shoot(m, swarm._look(m, target), 220.0, 10.0, "spore_cloud", 3.0)

	match m.state:
		"roar":
			m.timer -= DT
			if m.timer <= 0.0:
				swarm._idle(m, 0.55 * scale)
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = m.warn <= 0.35
			if not m.locked and not target.is_empty():
				m.aim = swarm._look(m, target)
			if m.warn <= 0.0:
				m.locked = false
				_unleash_hydra(m, target, swarm, scale)
		_:
			if target.is_empty():
				return
			m.aim = swarm._look(m, target)
			if m.cd <= 0.0 and m.spawn <= 0.0 and swarm._token():
				var plans := ["tentacles", "spore_burst", "root_brood"]
				var pick: String = plans[m.pattern % plans.size()]
				m.pattern += 1
				m.pattern_name = pick
				swarm._begin(m, "windup", 0.80 * scale)


static func _unleash_hydra(m: Dictionary, target: Dictionary, swarm, scale: float) -> void:
	match m.pattern_name:
		"tentacles":
			var y: float = target.pos.y if not target.is_empty() else Maps.HEIGHT * 0.55
			var from_left: bool = int(m.pattern) % 2 == 0
			m.tentacles.append({
				"origin": Vector2(20.0 if from_left else Maps.WIDTH - 20.0, clampf(y, 120.0, Maps.HEIGHT - 120.0)),
				"dir": Vector2.RIGHT if from_left else Vector2.LEFT,
				"reach": 30.0, "max_reach": 560.0 + 120.0 * m.phase,
				"warn": 0.65 * scale, "life": 1.1, "active": false,
			})
			swarm._idle(m, 1.45 * scale)
		"spore_burst":
			var n: int = 4 + 2 * int(m.phase)
			for k in n:
				var d := Vector2(m.aim).rotated((k - (n - 1) * 0.5) * 0.28)
				swarm._shoot(m, d, 210.0, 11.0, "spore_cloud", 3.6)
			swarm._idle(m, 1.35 * scale)
		"root_brood":
			if swarm._minions() < 3 and swarm.state.monsters.size() < swarm.MAX_MONSTERS:
				var p := Maps.wrap_pos(Vector2(Maps.WIDTH * (0.28 if m.side > 0 else 0.72), Maps.HEIGHT * 0.5))
				swarm.spawn("worm" if m.phase >= 2 else "slime", p, 0)
				swarm.state.monsters[-1].minion = true
				m.side = -m.side
			swarm._idle(m, 1.3 * scale)
		_:
			swarm._idle(m, 1.2 * scale)


# --- 5. Colosso de Pedra (CyclopsEye + 2 CyclopsFists) ------------------------

static func _step_stone_colossus(m: Dictionary, target: Dictionary, swarm) -> void:
	var scale := _dif_scale(m, swarm)
	var phase := _phase_for(m)
	# Floating Cyclops platforms oscillate vertically.
	for plat: Dictionary in m.get("cyclops_platforms", []):
		plat.pos.y = Maps.HEIGHT * 0.56 + sin(m.age * 1.4 + float(plat.phase)) * 78.0

	if phase > m.phase:
		_phase_transition(m, phase, swarm)
		return

	# Always step both solid fists!
	_step_colossus_fists(m, target, swarm, scale)

	match m.state:
		"roar":
			m.timer -= DT
			if m.timer <= 0.0:
				swarm._idle(m, 0.55 * scale)
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = m.warn <= 0.35
			if not m.locked and not target.is_empty():
				m.aim = swarm._look(m, target)
			if m.warn <= 0.0:
				m.locked = false
				_unleash_colossus(m, target, swarm, scale)
		_:
			if target.is_empty():
				return
			m.aim = swarm._look(m, target)
			# Subtle hovering of the giant head/eye inside its open chamber.
			var home: Vector2 = m.get("home_pos", Vector2(Maps.WIDTH * 0.5, 195.0))
			var desired_pos := Vector2(home.x + sin(m.age * 0.55) * 110.0, home.y + cos(m.age * 1.1) * 16.0)
			if not swarm.grid.solid(desired_pos) and not swarm.grid.blocked(desired_pos, Vector2(28.0, 24.0)):
				m.pos = desired_pos
			m.eye_open = true
			m.vulnerable = m.spawn <= 0.0
			if m.cd <= 0.0 and m.spawn <= 0.0 and swarm._token():
				var plans := ["fist_slam", "bone_rain", "eye_shots", "fist_sweep"]
				var pick: String = plans[m.pattern % plans.size()]
				m.pattern += 1
				m.pattern_name = pick
				swarm._begin(m, "windup", 0.78 * scale)


static func _unleash_colossus(m: Dictionary, target: Dictionary, swarm, scale: float) -> void:
	var fists: Array = m.get("fists", [])
	match m.pattern_name:
		"fist_slam":
			var idx: int = m.pattern % maxi(1, fists.size())
			if idx < fists.size() and fists[idx].state == "hover":
				fists[idx].state = "telegraph"
				fists[idx].warn = 0.65 * scale
				fists[idx].lock = target.pos if not target.is_empty() else Vector2(Maps.WIDTH * 0.5, Maps.HEIGHT - 90.0)
			swarm._idle(m, 1.35 * scale)
		"fist_sweep":
			var idx: int = (m.pattern + 1) % maxi(1, fists.size())
			if idx < fists.size() and fists[idx].state == "hover":
				fists[idx].state = "sweep"
				fists[idx].timer = 1.15 * scale
				fists[idx].vel = Vector2(-float(fists[idx].side) * 440.0, 0.0)
			swarm._idle(m, 1.45 * scale)
		"bone_rain":
			var count: int = 4 + 2 * int(m.phase)
			for i in count:
				var bx := fposmod(160.0 + i * (Maps.WIDTH / float(count)) + sin(m.age * 2.0 + i) * 40.0, Maps.WIDTH)
				swarm.state.hazards.append({"pos": Vector2(bx, 38.0), "vel": Vector2(0.0, 290.0 + 35.0 * m.phase),
						"radius": 11.0, "kind": "bone", "life": 3.5, "owner": m.id, "arm": 0.20, "turn": 0.0,
						"target": -1, "age": 0.0})
			swarm._idle(m, 1.4 * scale)
		"eye_shots":
			var n: int = 3 + int(m.phase)
			for k in n:
				swarm._shoot(m, Vector2(m.aim).rotated((k - (n - 1) * 0.5) * 0.25), 310.0, 12.0, "cyclops_shot", 3.4)
			swarm._idle(m, 1.3 * scale)
		_:
			swarm._idle(m, 1.2 * scale)


static func _step_colossus_fists(m: Dictionary, target: Dictionary, swarm, scale: float) -> void:
	var fighters: Array = swarm.state.get("fighters", [])
	for fist: Dictionary in m.get("fists", []):
		match fist.state:
			"hover":
				var goal: Vector2 = fist.home + Vector2(sin(m.age * 1.3 + fist.side) * 28.0, cos(m.age * 1.8) * 18.0)
				fist.pos = Vector2(fist.pos).move_toward(goal, 180.0 * DT)
			"telegraph":
				fist.warn -= DT
				var track_x: float = target.pos.x if not target.is_empty() else fist.lock.x
				if fist.warn > 0.25:
					fist.lock.x = move_toward(fist.lock.x, track_x, 260.0 * DT)
				fist.pos = Vector2(fist.pos).move_toward(Vector2(fist.lock.x, 230.0), 340.0 * DT)
				if fist.warn <= 0.0:
					fist.state = "slam"
					fist.vel = Vector2(0.0, 820.0)
					fist.timer = 0.85
			"slam":
				fist.timer -= DT
				fist.pos.y += fist.vel.y * DT
				var hit_floor: bool = fist.pos.y >= Maps.HEIGHT - 90.0 or swarm.grid.blocked(fist.pos, fist.half * 0.6)
				if hit_floor or fist.timer <= 0.0:
					fist.pos.y = minf(fist.pos.y, Maps.HEIGHT - 90.0)
					fist.vel = Vector2.ZERO
					fist.state = "rest"
					fist.timer = 1.15 * scale
					# Shockwave stones on impact!
					for dir_x in [-1.0, 1.0]:
						if swarm.state.hazards.size() < swarm.MAX_HAZARDS:
							swarm.state.hazards.append({"pos": Maps.wrap_pos(fist.pos + Vector2(dir_x * 42.0, 10.0)),
									"vel": Vector2(dir_x * 260.0, -40.0), "radius": 10.0, "kind": "bone",
									"life": 1.6, "owner": m.id, "arm": 0.14, "turn": 0.0, "target": -1, "age": 0.0})
			"sweep":
				fist.timer -= DT
				fist.pos = Maps.wrap_pos(fist.pos + fist.vel * DT)
				if fist.timer <= 0.0:
					fist.state = "rest"
					fist.vel = Vector2.ZERO
					fist.timer = 0.75 * scale
			"rest":
				fist.timer -= DT
				if fist.timer <= 0.0:
					fist.state = "hover"
		# Active slamming/sweeping fists crush heroes; resting/hovering fists are climbable/safe!
		if fist.state in ["slam", "sweep"]:
			for f: Dictionary in fighters:
				if not swarm._alive(f):
					continue
				var d := Maps.delta(f.pos, fist.pos)
				if absf(d.x) < fist.half.x + 12.0 and absf(d.y) < fist.half.y + 24.0:
					swarm._danger[f.id] = true
