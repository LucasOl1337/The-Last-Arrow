extends RefCounted

## Deterministic campaign & Dark World enemies.
## 13 enemy families (45 instantiable subtypes) + 5 multiphase bosses (via Bosses).
## `warn` counts seconds to release, `aim` shows direction and `locked` marks the
## committed part of the windup. `timer` counts down a dart, blink, recovery, stun
## or charge. New shots expose `arm` (seconds until dangerous); dash, melee and
## arrows (for missiles) can dispel them.
const Maps = preload("res://sim/maps.gd")
const Bosses = preload("res://sim/bosses.gd")

const DT := 1.0 / 120.0
const HERO_HALF := Vector2(17, 32)
const GRAVITY := 880.0
const MAX_FALL := 520.0

## All 13 common enemy families.
const FAMILIES := [
	"wisp", "ram", "seer", "slime", "bat", "archer", "birdman",
	"crystal", "skull", "worm", "artificer", "exploder", "player_ghost",
]

## Movement and hitbox constants per family and boss kind.
const KINDS := {
	"wisp": {"radius": 14.0, "speed": 150.0, "accel": 560.0, "protect": 0.8},
	"ram": {"radius": 22.0, "speed": 115.0, "accel": 420.0, "protect": 0.9},
	"seer": {"radius": 16.0, "speed": 135.0, "accel": 520.0, "protect": 0.9},
	"slime": {"radius": 15.0, "speed": 110.0, "accel": 480.0, "protect": 0.65},
	"bat": {"radius": 14.0, "speed": 175.0, "accel": 540.0, "protect": 0.65},
	"archer": {"radius": 16.0, "speed": 155.0, "accel": 640.0, "protect": 0.75},
	"birdman": {"radius": 18.0, "speed": 185.0, "accel": 560.0, "protect": 0.8},
	"crystal": {"radius": 15.0, "speed": 55.0, "accel": 260.0, "protect": 0.8},
	"skull": {"radius": 17.0, "speed": 180.0, "accel": 420.0, "protect": 0.85},
	"worm": {"radius": 15.0, "speed": 115.0, "accel": 440.0, "protect": 0.75},
	"artificer": {"radius": 17.0, "speed": 120.0, "accel": 480.0, "protect": 0.85},
	"exploder": {"radius": 21.0, "speed": 130.0, "accel": 420.0, "protect": 0.85},
	"player_ghost": {"radius": 15.0, "speed": 215.0, "accel": 680.0, "protect": 0.65},
	"queen": {"radius": 42.0, "speed": 100.0, "accel": 260.0, "protect": 1.6},
	"cataclysm_core": {"radius": 44.0, "speed": 105.0, "accel": 280.0, "protect": 1.4},
	"king_reaper": {"radius": 32.0, "speed": 140.0, "accel": 420.0, "protect": 1.0},
	"amaranth_captain": {"radius": 38.0, "speed": 96.0, "accel": 240.0, "protect": 1.2},
	"root_hydra": {"radius": 40.0, "speed": 0.0, "accel": 0.0, "protect": 1.2},
	"stone_colossus": {"radius": 42.0, "speed": 72.0, "accel": 180.0, "protect": 1.3},
}

## Exact 45 instantiable common enemy subtypes across the 13 families.
const SUBTYPES := {
	# 1. wisp (4)
	"wisp": {"family": "wisp", "hp": 1, "title": "Fogo-Fátuo"},
	"green_wisp": {"family": "wisp", "hp": 1, "title": "Fátuo Verde", "agile": true},
	"fire_elemental": {"family": "wisp", "hp": 1, "title": "Elemental da Forja", "ghost": true, "stomp_immune": true, "ember": true},
	"green_elemental": {"family": "wisp", "hp": 1, "title": "Elemental Esmeralda", "ghost": true, "stomp_immune": true, "ember": true, "agile": true},
	# 2. ram (2)
	"ram": {"family": "ram", "hp": 2, "title": "Aríete"},
	"mole": {"family": "ram", "hp": 5, "title": "Escavador Blindado", "shell_hp": 2, "burrow": true},
	# 3. seer (3)
	"seer": {"family": "seer", "hp": 1, "title": "Vidente da Fenda"},
	"scythe_seer": {"family": "seer", "hp": 1, "title": "Ceifador de Foices", "scythe": true},
	"boss_seer": {"family": "seer", "hp": 2, "title": "Arquividente", "elite": true},
	# 4. slime (3)
	"slime": {"family": "slime", "hp": 1, "title": "Limo Verde", "variant": "green"},
	"red_slime": {"family": "slime", "hp": 1, "title": "Limo Rubro", "variant": "red", "explode": 115.0},
	"blue_slime": {"family": "slime", "hp": 1, "title": "Limo Glacial", "variant": "blue"},
	# 5. bat (4)
	"bat": {"family": "bat", "hp": 1, "title": "Morcego-Olho", "variant": "eye"},
	"bomb_bat": {"family": "bat", "hp": 1, "title": "Morcego-Pólvora", "variant": "bomb", "explode": 145.0},
	"super_bomb_bat": {"family": "bat", "hp": 1, "title": "Super-Morcego", "variant": "super_bomb", "explode": 235.0},
	"crow": {"family": "bat", "hp": 1, "title": "Corvo das Copas", "variant": "crow"},
	# 6. archer (18)
	"archer": {"family": "archer", "hp": 1, "title": "Arqueiro Espectral", "arrow": "arrow"},
	"archer_s": {"family": "archer", "hp": 1, "title": "Sentinela Blindado", "arrow": "arrow", "shield": true},
	"bomb_archer": {"family": "archer", "hp": 1, "title": "Arqueiro Bomba", "arrow": "bomb_drop"},
	"bomb_archer_s": {"family": "archer", "hp": 1, "title": "Arqueiro Bomba Blindado", "arrow": "bomb_drop", "shield": true},
	"laser_archer": {"family": "archer", "hp": 1, "title": "Arqueiro Laser", "arrow": "laser"},
	"laser_archer_s": {"family": "archer", "hp": 1, "title": "Arqueiro Laser Blindado", "arrow": "laser", "shield": true},
	"drill_archer": {"family": "archer", "hp": 1, "title": "Arqueiro Broca", "arrow": "drill"},
	"drill_archer_s": {"family": "archer", "hp": 1, "title": "Arqueiro Broca Blindado", "arrow": "drill", "shield": true},
	"bolt_archer": {"family": "archer", "hp": 1, "title": "Arqueiro Raio", "arrow": "bolt"},
	"bolt_archer_s": {"family": "archer", "hp": 1, "title": "Arqueiro Raio Blindado", "arrow": "bolt", "shield": true},
	"wing_archer": {"family": "archer", "hp": 1, "title": "Arqueiro Alado", "arrow": "arrow", "flying": true},
	"wing_archer_s": {"family": "archer", "hp": 1, "title": "Arqueiro Alado Blindado", "arrow": "arrow", "flying": true, "shield": true},
	"trigger_archer": {"family": "archer", "hp": 1, "title": "Arqueiro Gatilho", "arrow": "trigger"},
	"prism_archer": {"family": "archer", "hp": 1, "title": "Arqueiro Prisma", "arrow": "prism"},
	"mimic": {"family": "archer", "hp": 1, "title": "Baú Mímico", "arrow": "arrow", "mimic": true},
	"jester": {"family": "archer", "hp": 1, "title": "Bufão da Fenda", "arrow": "jester"},
	"boss_archer": {"family": "archer", "hp": 2, "title": "Arqueiro Real", "arrow": "bolt", "elite": true},
	"boss_wing_archer": {"family": "archer", "hp": 2, "title": "Arqueiro Alado Real", "arrow": "laser", "flying": true, "elite": true},
	# 7. birdman (2)
	"birdman": {"family": "birdman", "hp": 2, "title": "Falcoeiro da Fenda", "dark": false},
	"dark_birdman": {"family": "birdman", "hp": 2, "title": "Harpia Sombria", "dark": true},
	# 8. crystal (4)
	"crystal": {"family": "crystal", "hp": 1, "title": "Cristal Rubro", "variant": "red"},
	"blue_crystal": {"family": "crystal", "hp": 1, "title": "Cristal Safira", "variant": "blue"},
	"bolt_crystal": {"family": "crystal", "hp": 1, "title": "Cristal Voltaico", "variant": "bolt"},
	"prism_crystal": {"family": "crystal", "hp": 1, "title": "Cristal Prismático", "variant": "prism"},
	# 9. skull (1)
	"skull": {"family": "skull", "hp": 3, "title": "Crânio Flamejante", "stomp_immune": true},
	# 10. worm (1)
	"worm": {"family": "worm", "hp": 3, "title": "Verme das Fendas"},
	# 11. artificer (1)
	"artificer": {"family": "artificer", "hp": 3, "title": "Tecnomago"},
	# 12. exploder (1)
	"exploder": {"family": "exploder", "hp": 5, "title": "Detonador", "explode": 220.0},
	# 13. player_ghost (1)
	"player_ghost": {"family": "player_ghost", "hp": 1, "title": "Espectro de Arqueiro", "ghost": true},
}

## Legacy TowerFall QuestSpawnPortal aliases so REA names resolve transparently.
const ALIASES := {
	"Ghost": "wisp", "GreenGhost": "green_wisp", "Elemental": "fire_elemental", "GreenElemental": "green_elemental",
	"Mole": "mole", "Cultist": "seer", "ScytheCultist": "scythe_seer", "BossCultist": "boss_seer",
	"Slime": "slime", "RedSlime": "red_slime", "BlueSlime": "blue_slime",
	"Bat": "bat", "BombBat": "bomb_bat", "SuperBombBat": "super_bomb_bat", "Crow": "crow",
	"Skeleton": "archer", "SkeletonS": "archer_s", "BombSkeleton": "bomb_archer", "BombSkeletonS": "bomb_archer_s",
	"LaserSkeleton": "laser_archer", "LaserSkeletonS": "laser_archer_s", "DrillSkeleton": "drill_archer",
	"DrillSkeletonS": "drill_archer_s", "BoltSkeleton": "bolt_archer", "BoltSkeletonS": "bolt_archer_s",
	"WingSkeleton": "wing_archer", "WingSkeletonS": "wing_archer_s", "TriggerSkeleton": "trigger_archer",
	"PrismSkeleton": "prism_archer", "MimicSkeleton": "mimic", "Jester": "jester",
	"BossSkeleton": "boss_archer", "BossWingSkeleton": "boss_wing_archer",
	"Birdman": "birdman", "DarkBirdman": "dark_birdman",
	"EvilCrystal": "crystal", "BlueCrystal": "blue_crystal", "BoltCrystal": "bolt_crystal", "PrismCrystal": "prism_crystal",
	"FlamingSkull": "skull", "Worm": "worm", "TechnoMage": "artificer", "Exploder": "exploder", "PlayerGhost": "player_ghost",
	"KingReaper": "king_reaper", "AmaranthBoss": "amaranth_captain", "DreadwoodBoss": "root_hydra",
	"CyclopsEye": "stone_colossus", "CataclysmEye": "cataclysm_core",
}

const MAX_HAZARDS := 120
const MAX_MONSTERS := 32
const TURNS := [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9, 2.6, -2.6]
const GRACE := 3.0
const DASH_REACH := 14.0
const MELEE_REACH := 70.0

var state: Dictionary
var grid: Maps
var events: Array
var hardcore: bool
var difficulty := 0  # 0=normal, 1=hardcore, 2=legendary

var _next_id := 1
var _initiative := 0
var _active := 0
var _danger := {}


func _init(world: Dictionary, map_data: Maps, log: Array, hard: bool, dif := -1) -> void:
	state = world
	grid = map_data
	events = log
	hardcore = hard
	difficulty = clampi(dif, 0, 2) if dif >= 0 else (1 if hard else 0)
	if difficulty >= 1:
		hardcore = true
	if not state.has("monsters"):
		state.monsters = []
	if not state.has("hazards"):
		state.hazards = []
	for m: Dictionary in state.monsters:
		_next_id = maxi(_next_id, int(m.get("id", 0)) + 1)


static func resolve_subtype(raw: String) -> String:
	if SUBTYPES.has(raw) or Bosses.is_boss(raw):
		return raw
	if ALIASES.has(raw):
		return ALIASES[raw]
	return "wisp"


func spawn(kind_or_subtype: String, pos: Vector2, hp := 0) -> void:
	var resolved := resolve_subtype(kind_or_subtype)
	var is_boss := Bosses.is_boss(resolved)
	var spec: Dictionary = {} if is_boss else SUBTYPES[resolved]
	var kind: String = resolved if is_boss else String(spec.family)
	var info: Dictionary = KINDS[kind]
	var id := _next_id
	_next_id += 1
	var side := 1.0 if id % 2 == 0 else -1.0
	var default_hp: int = Bosses.get_max_health(resolved, difficulty, maxi(1, state.get("fighters", []).size())) if is_boss else int(spec.hp)
	var final_hp := maxi(1, hp if hp > 0 else default_hp)
	var m := {
		"id": id, "kind": kind, "family": kind, "subtype": resolved,
		"pos": Maps.wrap_pos(pos), "hp": final_hp, "max_hp": final_hp,
		"radius": info.radius, "flash": 0.0, "spawn": info.protect, "warn": 0.0,
		"aim": Vector2(side, 0.0), "vel": Vector2.ZERO,
		"state": "idle", "timer": 0.0, "cd": 0.9 + 0.23 * (id % 5), "phase": 1, "target": -1,
		"side": side, "age": 0.0, "seen_flash": 0.0, "dodge_cd": 0.0, "blink_cd": 1.5,
		"locked": false, "detour": 0.0, "detour_dir": Vector2.ZERO, "check": Maps.wrap_pos(pos),
		"check_t": 0.5, "chain": 0, "pattern": 0, "pattern_name": "", "spin": 0.0, "spin_t": 0.0,
		"lock": Vector2.ZERO, "lane": Vector2(-1, -1), "lane_cd": 0.0,
		"ghost": bool(spec.get("ghost", false)), "minion": false,
		"shield": bool(spec.get("shield", false)),
		"stomp_immune": bool(spec.get("stomp_immune", false)),
		"explode_on_death": float(spec.get("explode", 0.0)),
		"detonated": false,
		"vulnerable": true,
		"grounded": false,
	}
	if spec.has("shell_hp"):
		m.shell_hp = int(spec.shell_hp)
		m.max_shell_hp = int(spec.shell_hp)
	if spec.get("mimic", false):
		m.disguised = true
		m.state = "mimic_idle"
		m.spawn = 0.0
	if kind == "skull":
		m.vel = Vector2(side, -1.0 if (id % 3 == 0) else 1.0).normalized() * float(info.speed)
	elif kind == "worm":
		m.crawl_dir = Vector2(side, 0.0)
		m.crawl_normal = Vector2.UP
		m.segments = [m.pos, m.pos, m.pos, m.pos, m.pos]
	elif kind == "archer":
		m.arrow_kind = String(spec.get("arrow", "arrow"))
		m.flying = bool(spec.get("flying", false))
		m.fake_outs = 0
	if is_boss:
		Bosses.init_boss(m, grid, difficulty)
	if not m.ghost and grid.blocked(m.pos, _half(m)):
		_unstick(m)
	state.monsters.append(m)


func step() -> Array[int]:
	_initiative = maxi(0, _initiative - 1)
	_danger.clear()
	var monsters: Array = state.monsters
	var fighters: Array = state.get("fighters", [])
	_process_death_explosions(monsters, fighters)
	_active = 0
	for m: Dictionary in monsters:
		if m.get("state", "") in ["windup", "charge", "volley", "swoop", "armed", "beam"]:
			_active += 1
	var count := monsters.size()
	for i in count:
		var m: Dictionary = monsters[i]
		if m.hp <= 0:
			continue
		var hit := _timers(m)
		var target := _target(m, fighters)
		match m.kind:
			"ram":
				if m.get("subtype", "ram") == "mole":
					_mole(m, target)
				else:
					_ram(m, target)
			"seer":
				_seer(m, target, hit)
			"queen":
				_queen(m, target)
			"cataclysm_core", "king_reaper", "amaranth_captain", "root_hydra", "stone_colossus":
				Bosses.step(m, target, hit, self)
			"slime":
				_slime(m, target)
			"bat":
				_bat(m, target)
			"archer":
				_archer(m, target, hit)
			"birdman":
				_birdman(m, target)
			"crystal":
				_crystal(m, target)
			"skull":
				_skull(m, target, hit)
			"worm":
				_worm(m, target)
			"artificer":
				_artificer(m, target)
			"exploder":
				_exploder(m, target)
			"player_ghost":
				_player_ghost(m, target)
			_:
				_wisp(m, target, hit)
	_separate(monsters)
	_hazards(fighters)
	_contacts(monsters, fighters)
	var out: Array[int] = []
	for id: int in _danger:
		out.append(id)
	out.sort()
	return out


func _process_death_explosions(monsters: Array, fighters: Array) -> void:
	for m: Dictionary in monsters:
		if m.hp <= 0 and float(m.get("explode_on_death", 0.0)) > 0.0 and not m.get("detonated", false):
			_trigger_explosion(m, float(m.explode_on_death), monsters, fighters)


func _trigger_explosion(m: Dictionary, radius: float, monsters: Array, fighters: Array) -> void:
	m.detonated = true
	events.append({"type": "explosion", "pos": m.pos, "actor": -1, "kind": "bomb", "radius": radius})
	# Chain reaction on nearby enemies!
	for other: Dictionary in monsters:
		if other.id == m.id or other.hp <= 0:
			continue
		if Maps.delta(m.pos, other.pos).length_squared() <= radius * radius and grid.clear_line(m.pos, other.pos):
			other.hp = maxi(0, other.hp - 2)
			other.flash = 0.14
	for f: Dictionary in fighters:
		if _alive(f) and Maps.delta(m.pos, f.pos).length_squared() <= radius * radius and grid.clear_line(m.pos, f.pos):
			_danger[f.id] = true
	# SuperBombBat also releases a lethal cross-wave!
	if m.get("subtype", "") == "super_bomb_bat":
		for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			_shoot(m, d, 320.0, 12.0, "ember", 1.2)


# --- shared helpers -------------------------------------------------------

func _timers(m: Dictionary) -> bool:
	var flash: float = m.get("flash", 0.0)
	var hit: bool = flash > m.get("seen_flash", 0.0) + 0.000001
	m.flash = maxf(0.0, flash - DT)
	m.seen_flash = m.flash
	m.spawn = maxf(0.0, float(m.get("spawn", 0.0)) - DT)
	m.age = float(m.get("age", 0.0)) + DT
	m.cd = maxf(0.0, float(m.get("cd", 0.0)) - DT)
	m.dodge_cd = maxf(0.0, float(m.get("dodge_cd", 0.0)) - DT)
	m.blink_cd = maxf(0.0, float(m.get("blink_cd", 0.0)) - DT)
	return hit


func _alive(f: Dictionary) -> bool:
	return f.get("alive", true) and f.has("pos")


func _target(m: Dictionary, fighters: Array) -> Dictionary:
	if m.state == "windup":
		for f: Dictionary in fighters:
			if f.get("id", -1) == m.target and _alive(f):
				return f
		return {}
	var best: Dictionary = {}
	var best_d := INF
	var current: Dictionary = {}
	var current_d := INF
	for f: Dictionary in fighters:
		if not _alive(f):
			continue
		var d := Maps.delta(m.pos, f.pos).length_squared()
		if f.get("id", -1) == m.target:
			current = f
			current_d = d
		if d < best_d:
			best_d = d
			best = f
	if not current.is_empty() and current_d < best_d * 1.69:
		return current
	m.target = best.get("id", -1)
	return best


func _half(m: Dictionary) -> Vector2:
	return Vector2.ONE * (m.radius * 0.7)


func _hc(normal: float, hard: float) -> float:
	if difficulty >= 2:
		return lerpf(hard, hard * 0.85, 1.0) if hard < normal else hard * 1.1
	return hard if hardcore else normal


func _look(m: Dictionary, target: Dictionary) -> Vector2:
	if target.is_empty():
		return m.aim
	var d := Maps.delta(m.pos, target.pos)
	return d.normalized() if d.length_squared() > 1.0 else Vector2(m.aim)


func _sees(m: Dictionary, target: Dictionary) -> bool:
	return not target.is_empty() and grid.clear_line(m.pos, target.pos)


func _token(cost := 1) -> bool:
	var limit := 6 if difficulty >= 2 else (5 if hardcore else 3)
	if _initiative > 0 or _active + cost > limit:
		return false
	_active += cost
	_initiative = 12 if difficulty >= 2 else (16 if hardcore else 22)
	return true


func _begin(m: Dictionary, name: String, warn: float) -> void:
	m.state = name
	m.locked = false
	m.warn = warn
	m.timer = 0.0


func _idle(m: Dictionary, cd: float) -> void:
	m.state = "idle"
	m.locked = false
	m.warn = 0.0
	m.timer = 0.0
	m.cd = maxf(m.cd, cd)


func _focus(m: Dictionary, target: Dictionary, hold: float) -> void:
	m.warn = maxf(0.0, m.warn - DT)
	if m.locked:
		return
	m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 1500.0 * DT)
	_slide(m)
	if not target.is_empty():
		m.aim = _look(m, target)
		m.lock = target.pos
	if m.warn <= hold:
		m.locked = true
		m.vel = Vector2.ZERO


func _recover(m: Dictionary, duration: float, cooldown: float, recoil: float) -> void:
	_idle(m, cooldown)
	m.state = "recover"
	m.timer = duration
	m.vel = -Vector2(m.aim) * recoil


func _resting(m: Dictionary) -> bool:
	m.timer -= DT
	if m.vel != Vector2.ZERO:
		m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 800.0 * DT)
		_slide(m)
	return m.timer > 0.0


func _seek(m: Dictionary, goal: Vector2, speed: float) -> void:
	var to := Maps.delta(m.pos, goal)
	var want := to * 2.2
	if want.length() > speed:
		want = want.normalized() * speed
	_drive(m, want)


func _drive(m: Dictionary, want: Vector2) -> void:
	var info: Dictionary = KINDS[m.kind]
	if m.get("ghost", false):
		m.vel = Vector2(m.vel).move_toward(want, info.accel * DT)
		m.pos = Maps.wrap_pos(m.pos + Vector2(m.vel) * DT)
		return
	if want.length_squared() > 1.0:
		m.check_t -= DT
		if m.check_t <= 0.0:
			if Maps.delta(m.check, m.pos).length() < 14.0 and m.detour <= 0.0:
				m.detour = 0.8
				m.detour_dir = want.normalized().rotated(1.75 * m.side)
				m.side = -m.side
			m.check = m.pos
			m.check_t = 0.5
		if m.detour > 0.0:
			m.detour -= DT
			want = m.detour_dir * want.length()
		var half := _half(m)
		var dir := want.normalized()
		var reach := half.x + 26.0
		for turn: float in TURNS:
			var probe: Vector2 = dir.rotated(turn * m.side)
			if not grid.blocked(Maps.wrap_pos(m.pos + probe * reach), half):
				want = probe * want.length()
				break
	m.vel = Vector2(m.vel).move_toward(want, info.accel * DT)
	_slide(m)


func _slide(m: Dictionary) -> bool:
	if m.get("ghost", false):
		m.pos = Maps.wrap_pos(m.pos + Vector2(m.vel) * DT)
		return false
	var v: Vector2 = m.vel
	var half := _half(m)
	if grid.blocked(m.pos, half):
		_unstick(m)
	var bumped := false
	var p: Vector2 = m.pos
	var x := Maps.wrap_pos(p + Vector2(v.x * DT, 0.0))
	if grid.blocked(x, half):
		v.x = -v.x * 0.15
		bumped = true
	else:
		p = x
	var y := Maps.wrap_pos(p + Vector2(0.0, v.y * DT))
	if grid.blocked(y, half):
		v.y = -v.y * 0.15
		bumped = true
	else:
		p = y
	m.pos = p
	m.vel = v
	return bumped


## Gravity-bound platform motion for ground enemies (Slime, Archer, Artificer, Exploder).
func _ground_step(m: Dictionary) -> bool:
	var half := _half(m)
	if grid.blocked(m.pos, half):
		_unstick(m)
	var v: Vector2 = m.vel
	v.y = minf(v.y + GRAVITY * DT, MAX_FALL)
	var p: Vector2 = m.pos
	var bumped := false
	var nx := Maps.wrap_pos(p + Vector2(v.x * DT, 0.0))
	if grid.blocked(nx, half):
		v.x = 0.0
		bumped = true
	else:
		p = nx
	var feet := p.y + half.y
	var ny := Maps.wrap_pos(p + Vector2(0.0, v.y * DT))
	if v.y < 0.0 and grid.blocked(ny, half):
		v.y = 0.0
		bumped = true
		m.grounded = false
	elif v.y >= 0.0 and (grid.blocked(ny, half) or grid.landing(ny, half, feet)):
		p.y = floorf((ny.y + half.y) / Maps.TILE) * Maps.TILE - half.y
		v.y = 0.0
		m.grounded = true
	else:
		p = ny
		m.grounded = false
	m.pos = Maps.wrap_pos(p)
	m.vel = v
	return bumped


func _unstick(m: Dictionary) -> void:
	var half := _half(m)
	for ring in range(1, 9):
		for k in 8:
			var p := Maps.wrap_pos(m.pos + Vector2.RIGHT.rotated(k * TAU / 8.0) * ring * 25.0)
			if not grid.blocked(p, half):
				m.pos = p
				m.vel = Vector2.ZERO
				return


func _dodge(m: Dictionary, speed: float) -> bool:
	if m.dodge_cd > 0.0:
		return false
	for a: Dictionary in state.get("arrows", []):
		if a.get("stuck", false):
			continue
		var v: Vector2 = a.vel
		var vv := v.length_squared()
		if vv < 100.0:
			continue
		var d := Maps.delta(a.pos, m.pos)
		var t := d.dot(v) / vv
		if t < 0.0 or t > 0.28:
			continue
		var miss := d - v * t
		if miss.length_squared() > (m.radius + 22.0) * (m.radius + 22.0):
			continue
		if not m.get("ghost", false) and not grid.clear_line(a.pos, m.pos):
			continue
		var perp := Vector2(-v.y, v.x).normalized()
		var s := signf(miss.dot(perp))
		var dodge: Vector2 = perp * (s if s != 0.0 else m.side)
		if not m.get("ghost", false) and grid.blocked(m.pos + dodge * 32.0, _half(m)):
			dodge = -dodge
			if grid.blocked(m.pos + dodge * 32.0, _half(m)):
				continue
		m.vel = dodge * speed
		m.dodge_cd = _hc(1.6, 1.0)
		return true
	return false


func _shoot(m: Dictionary, dir: Vector2, speed: float, radius: float, kind: String,
		life: float, turn := 0.0, extra := {}) -> void:
	if state.hazards.size() >= MAX_HAZARDS:
		return
	var p := Maps.wrap_pos(m.pos + dir * (m.radius + radius * 0.5))
	if not m.get("ghost", false) and kind != "drill" and not grid.clear_line(m.pos, p):
		return
	var h := {"pos": p, "vel": dir * speed, "radius": radius, "kind": kind,
			"life": life, "owner": m.id, "arm": 0.12, "turn": turn, "target": m.target, "age": 0.0}
	if not extra.is_empty():
		h.merge(extra, true)
	state.hazards.append(h)


# --- 1. wisp (Fogo-Fátuo, Fátuo Verde, Elementais de Fogo/Esmeralda) -------

func _wisp(m: Dictionary, target: Dictionary, hit: bool) -> void:
	var sub: String = m.get("subtype", "wisp")
	var agile: bool = sub in ["green_wisp", "green_elemental"]
	var elemental: bool = sub in ["fire_elemental", "green_elemental"]
	if elemental and m.spawn <= 0.0 and int(m.age * 120.0) % 45 == 0 and m.vel.length_squared() > 1600.0:
		if state.hazards.size() < MAX_HAZARDS:
			state.hazards.append({"pos": m.pos, "vel": Vector2.ZERO, "radius": 9.0, "kind": "ember",
					"life": 1.35, "owner": m.id, "arm": 0.18, "turn": 0.0, "target": -1, "age": 0.0})
	if target.is_empty() or m.spawn > 0.0:
		_idle(m, 0.0)
		_drive(m, Vector2(m.vel) * 0.9)
		return
	if m.state == "windup":
		_focus(m, target, _hc(0.48, 0.36))
		if hit:
			_recover(m, 0.35, 1.0, 60.0)
		elif m.warn <= 0.0:
			var aim: Vector2 = m.aim
			var shot_kind := "ember" if elemental else "orb"
			if hardcore or elemental:
				for k in [-1, 0, 1]:
					_shoot(m, aim.rotated(0.26 * k), 255.0, 10.0, shot_kind, 3.2)
			else:
				_shoot(m, aim, 230.0, 10.0, shot_kind, 3.2)
			_recover(m, _hc(0.57, 0.42), _hc(2.4, 1.7) + 0.1 * (m.id % 4), 95.0)
		return
	var to := Maps.delta(m.pos, target.pos)
	var dist := to.length()
	var dir := _look(m, target)
	if m.state == "recover":
		if _resting(m):
			return
		m.side = -m.side
		m.state = "dart"
		m.timer = _hc(0.29, 0.24)
		var hop := dir.rotated(PI * 0.5 * m.side)
		if not m.ghost and grid.blocked(m.pos + hop * 48.0, _half(m)):
			hop = -hop
		m.vel = (hop + dir * clampf((dist - 210.0) / 140.0, -0.8, 0.8)).normalized() * (_hc(270.0, 320.0) * (1.15 if agile else 1.0))
	if m.state == "dart":
		m.timer -= DT
		if _slide(m) or m.timer <= 0.0:
			m.vel *= 0.25
			_idle(m, 0.0)
		return
	if (hardcore or agile) and _dodge(m, 370.0 if agile else 330.0):
		_slide(m)
		return
	m.aim = dir
	m.lane_cd -= DT
	if m.cd <= 0.0 and dist >= 90.0 and dist < 440.0:
		if m.ghost or _sees(m, target):
			m.lane = Vector2(-1, -1)
			if _token():
				_begin(m, "windup", _hc(0.70, 0.52))
				return
		else:
			if m.lane_cd <= 0.0:
				m.lane = _flank(m, target, to)
				m.lane_cd = 0.35
			if m.lane.x >= 0.0:
				_drive(m, Maps.delta(m.pos, m.lane).normalized() * KINDS.wisp.speed)
				return
	var flank := dir.rotated(PI * 0.5 * m.side)
	var offset := dir * (dist - 195.0) + flank * (90.0 if dist > 310.0 else 48.0)
	_drive(m, (offset * 1.8).limit_length(KINDS.wisp.speed * (1.15 if agile else 1.0)))


func _flank(m: Dictionary, target: Dictionary, to: Vector2) -> Vector2:
	var half := _half(m)
	for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
		var side := -signf(to.dot(axis))
		if side == 0.0:
			side = m.side
		for i in 7:
			for sign_side in [side, -side]:
				var lane := Maps.wrap_pos(target.pos + axis * sign_side * (100 + i * Maps.TILE))
				if grid.blocked(lane, half) or not grid.clear_line(lane, target.pos):
					continue
				var corner := Maps.wrap_pos(m.pos + axis * Maps.delta(m.pos, lane).dot(axis))
				if grid.blocked(corner, half + Vector2.ONE * 15.0):
					continue
				if grid.clear_line(m.pos, corner) and grid.clear_line(corner, lane):
					return lane if Maps.delta(m.pos, corner).length() < 22.0 else corner
	return Vector2(-1, -1)


# --- 2. ram & mole (Aríete & Escavador Blindado) ---------------------------

func _ram(m: Dictionary, target: Dictionary) -> void:
	var info: Dictionary = KINDS.ram
	match m.state:
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = not hardcore or m.warn <= 0.33
			if not m.locked and not target.is_empty():
				m.aim = Vector2(m.aim).slerp(_look(m, target), 0.08).normalized()
			m.vel = -Vector2(m.aim) * (45.0 if m.warn > 0.20 else 0.0)
			_slide(m)
			if m.warn <= 0.0:
				m.state = "charge"
				m.locked = false
				m.warn = 0.0
				m.timer = 0.5
				m.vel = Vector2(m.aim) * _hc(820.0, 940.0)
		"charge":
			m.timer -= DT
			m.vel = Vector2(m.aim) * _hc(820.0, 940.0)
			if _slide(m):
				m.state = "stun"
				m.timer = _hc(1.1, 0.7)
				m.vel = -Vector2(m.aim) * 90.0
				m.chain = 0
			elif m.timer <= 0.0:
				if hardcore and m.chain > 0 and not target.is_empty():
					m.chain -= 1
					m.aim = _look(m, target)
					m.vel = Vector2.ZERO
					_begin(m, "windup", 0.5)
				else:
					m.chain = 0
					m.state = "recover"
					m.timer = 0.5
					m.vel = Vector2(m.aim) * 95.0
		"stun", "recover":
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 600.0 * DT)
			_slide(m)
			if m.timer <= 0.0:
				_idle(m, _hc(1.6, 1.1))
		_:
			if target.is_empty() or m.spawn > 0.0:
				_drive(m, Vector2(m.vel) * 0.9)
				return
			var to := Maps.delta(m.pos, target.pos)
			var dist := to.length()
			m.aim = _look(m, target)
			m.lane_cd -= DT
			if m.cd <= 0.0 and not _sees(m, target):
				if m.lane_cd <= 0.0:
					m.lane = _flank(m, target, to)
					m.lane_cd = 0.30
				if m.lane.x >= 0.0:
					_seek(m, m.lane, info.speed)
					return
			var away := -to.normalized() if dist > 1.0 else Vector2(m.side, 0.0)
			away = (away + Vector2(0.0, -0.25)).normalized()
			_seek(m, target.pos + away * 210.0, info.speed)
			if m.cd <= 0.0 and dist < 430.0 and dist > 80.0 and _sees(m, target) and _token():
				m.chain = 1 if hardcore else 0
				_begin(m, "windup", _hc(0.8, 0.6))
				m.locked = not hardcore


## Escavador Blindado (Mole, 5 HP): perfura pisos verticalmente (drill) e rola (roll) rebatendo!
func _mole(m: Dictionary, target: Dictionary) -> void:
	match m.state:
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = m.warn <= 0.30
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 800.0 * DT)
			_ground_step(m)
			if m.warn <= 0.0:
				m.locked = false
				if m.pattern_name == "drill":
					m.state = "drill"
					m.ghost = true
					m.timer = 0.55
					var dy := 1.0 if (target.is_empty() or Maps.delta(m.pos, target.pos).y >= 0.0) else -1.0
					m.aim = Vector2(0.0, dy)
					m.vel = Vector2(0.0, dy * 380.0)
				else:
					m.state = "charge"
					m.timer = 0.95
					var dx: float = signf(Maps.delta(m.pos, target.pos).x) if not target.is_empty() else float(m.side)
					if dx == 0.0:
						dx = float(m.side)
					m.aim = Vector2(dx, 0.0)
					m.vel = Vector2(dx * _hc(540.0, 640.0), 0.0)
		"drill":
			m.timer -= DT
			m.pos = Maps.wrap_pos(m.pos + Vector2(m.vel) * DT)
			if m.timer <= 0.0 and not grid.blocked(m.pos, _half(m)):
				m.ghost = false
				m.state = "charge"
				m.timer = 0.75
				var dx: float = signf(Maps.delta(m.pos, target.pos).x) if not target.is_empty() else float(m.side)
				if dx == 0.0:
					dx = m.side
				m.aim = Vector2(dx, 0.0)
				m.vel = Vector2(dx * 520.0, 0.0)
			elif m.timer <= -0.6:
				m.ghost = false
				_unstick(m)
				_idle(m, 0.8)
		"charge":
			# High-speed armored roll bouncing off walls!
			m.timer -= DT
			var vx: float = m.vel.x
			if _ground_step(m):
				m.vel.x = -vx
				m.aim = Vector2(signf(m.vel.x), 0.0)
			if m.timer <= 0.0:
				m.state = "recover"
				m.timer = 0.6
				m.vel *= 0.2
		"stun", "recover":
			m.ghost = false
			m.timer -= DT
			m.vel.x = move_toward(m.vel.x, 0.0, 600.0 * DT)
			_ground_step(m)
			if m.timer <= 0.0:
				_idle(m, _hc(1.4, 0.95))
		_:
			m.ghost = false
			if target.is_empty() or m.spawn > 0.0:
				m.vel.x = move_toward(m.vel.x, 0.0, 400.0 * DT)
				_ground_step(m)
				return
			var to := Maps.delta(m.pos, target.pos)
			m.aim = _look(m, target)
			m.vel.x = move_toward(m.vel.x, signf(to.x) * 105.0, 420.0 * DT)
			_ground_step(m)
			if m.cd <= 0.0 and _token():
				m.pattern_name = "drill" if absf(to.y) > 90.0 else "roll"
				_begin(m, "windup", _hc(0.68, 0.52))


# --- 3. seer (Vidente, Ceifador de Foices, Arquividente) -------------------

func _seer(m: Dictionary, target: Dictionary, hit: bool) -> void:
	var info: Dictionary = KINDS.seer
	var sub: String = m.get("subtype", "seer")
	var is_scythe := sub == "scythe_seer"
	var is_elite := sub == "boss_seer"
	match m.state:
		"windup":
			_focus(m, target, _hc(0.52, 0.42))
			if hit and not hardcore and not is_elite:
				_idle(m, 1.2)
				return
			if m.warn <= 0.0:
				var aim: Vector2 = m.aim
				if is_scythe:
					_shoot(m, aim, _hc(420.0, 480.0), 12.0, "scythe", 2.8, 0.0, {"boomerang": true, "origin": m.pos})
					if hardcore:
						_shoot(m, aim.rotated(0.28), 380.0, 11.0, "scythe", 2.6, 0.0, {"boomerang": true, "origin": m.pos})
				elif is_elite:
					for k in [-1, 0, 1]:
						_shoot(m, aim.rotated(0.25 * k), 460.0, 10.0, "lance", 2.4, 0.8)
				else:
					_shoot(m, aim, _hc(560.0, 620.0), 9.0, "lance", 2.4, _hc(0.0, 1.1))
					if hardcore:
						_shoot(m, aim.rotated(0.35), 360.0, 7.0, "splinter", 2.0)
						_shoot(m, aim.rotated(-0.35), 360.0, 7.0, "splinter", 2.0)
				_recover(m, _hc(0.72, 0.52), _hc(2.6, 1.9), 70.0)
		"recover":
			if not _resting(m):
				_idle(m, 0.0)
		"blink":
			m.timer -= DT
			_drive(m, Vector2.ZERO)
			if m.timer <= 0.0:
				_blink(m, target)
				_idle(m, 0.5)
		_:
			if target.is_empty() or m.spawn > 0.0:
				_drive(m, Vector2(m.vel) * 0.9)
				return
			var from := Maps.delta(target.pos, m.pos)
			var dist := from.length()
			m.aim = _look(m, target)
			if dist < 135.0 and m.blink_cd <= 0.0:
				m.state = "blink"
				m.timer = 0.35
				m.blink_cd = _hc(4.0, 2.5)
				return
			if _dodge(m, 300.0):
				_slide(m)
				return
			var sees := _sees(m, target)
			var n := from.normalized() if dist > 1.0 else Vector2(m.side, 0.0)
			var goal: Vector2 = target.pos + n.rotated(0.0 if sees else 0.55 * m.side) * 300.0
			goal.y += sin(m.age * 1.7 + m.id) * 14.0
			_seek(m, goal, info.speed)
			if m.cd <= 0.0 and sees and dist >= 140.0 and dist < 640.0 and _token():
				_begin(m, "windup", _hc(1.05, 0.85))


func _near_hero(p: Vector2, radius: float) -> bool:
	for f: Dictionary in state.get("fighters", []):
		if _alive(f) and Maps.delta(p, f.pos).length_squared() < radius * radius:
			return true
	return false


func _blink(m: Dictionary, target: Dictionary) -> void:
	if target.is_empty():
		return
	var half := _half(m)
	var away := Maps.delta(target.pos, m.pos)
	away = away.normalized() if away.length_squared() > 1.0 else Vector2(m.side, 0.0)
	var fallback := Vector2.INF
	for dist: float in [320.0, 240.0]:
		for turn: float in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8, PI]:
			var p := Maps.wrap_pos(target.pos + away.rotated(turn * m.side) * dist)
			if grid.blocked(p, half) or _near_hero(p, 145.0):
				continue
			if grid.clear_line(p, target.pos):
				m.pos = p
				m.vel = Vector2.ZERO
				return
			if fallback == Vector2.INF:
				fallback = p
	if fallback != Vector2.INF:
		m.pos = fallback
		m.vel = Vector2.ZERO


# --- 4. slime (Limo Verde, Rubro, Glacial) ---------------------------------

func _slime(m: Dictionary, target: Dictionary) -> void:
	var sub: String = m.get("subtype", "slime")
	var speed := 135.0 if sub == "red_slime" else 98.0
	var jump_v := -540.0 if sub == "blue_slime" else (-485.0 if sub == "red_slime" else -430.0)
	match m.state:
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = m.warn <= 0.22
			m.vel.x = move_toward(m.vel.x, 0.0, 700.0 * DT)
			_ground_step(m)
			if m.warn <= 0.0:
				m.locked = false
				var dx: float = signf(Maps.delta(m.pos, target.pos).x) if not target.is_empty() else float(m.side)
				if dx == 0.0:
					dx = float(m.side)
				m.vel = Vector2(dx * speed * 1.65, jump_v)
				m.grounded = false
				m.state = "jump"
				m.timer = 0.25
				if sub == "blue_slime" and not target.is_empty():
					_shoot(m, _look(m, target), 285.0, 9.0, "frost_glob", 2.8)
				elif sub == "red_slime":
					_shoot(m, Vector2(dx, -0.35).normalized(), 210.0, 8.0, "ember", 1.8)
		"jump":
			m.timer -= DT
			_ground_step(m)
			if m.grounded and m.timer <= 0.0:
				m.state = "recover"
				m.timer = _hc(0.45, 0.30)
				m.vel.x *= 0.25
		"recover":
			m.timer -= DT
			m.vel.x = move_toward(m.vel.x, 0.0, 600.0 * DT)
			_ground_step(m)
			if m.timer <= 0.0:
				_idle(m, _hc(1.15, 0.78))
		_:
			if m.spawn > 0.0:
				_ground_step(m)
				return
			if not target.is_empty():
				var to := Maps.delta(m.pos, target.pos)
				m.aim = _look(m, target)
				if absf(to.x) > 20.0:
					m.side = signf(to.x)
			m.vel.x = move_toward(m.vel.x, m.side * speed, 480.0 * DT)
			if _ground_step(m):
				m.side = -m.side
			if m.grounded and m.cd <= 0.0 and not target.is_empty() and Maps.delta(m.pos, target.pos).length() < 360.0:
				if _token():
					_begin(m, "windup", _hc(0.48, 0.36))


# --- 5. bat (Morcego-Olho, Bomba, Superbomba, Corvo) -----------------------

func _bat(m: Dictionary, target: Dictionary) -> void:
	var sub: String = m.get("subtype", "bat")
	var is_crow := sub == "crow"
	match m.state:
		"windup":
			_focus(m, target, 0.26)
			if m.warn <= 0.0:
				m.locked = false
				m.state = "swoop"
				m.timer = 0.58 if is_crow else 0.72
				m.vel = Vector2(m.aim) * (_hc(620.0, 720.0) if is_crow else _hc(380.0, 450.0))
		"swoop":
			m.timer -= DT
			if not is_crow:
				# Curved dive arc pulling back upward at the tail end of the swoop.
				m.vel.y -= 280.0 * DT
			if _slide(m) or m.timer <= 0.0:
				m.state = "recover"
				m.timer = _hc(0.48, 0.32)
				m.vel *= 0.35
		"recover":
			if not _resting(m):
				_idle(m, _hc(1.15, 0.80))
		_:
			if target.is_empty() or m.spawn > 0.0:
				_drive(m, Vector2(m.vel) * 0.9)
				return
			m.aim = _look(m, target)
			var to := Maps.delta(m.pos, target.pos)
			var perch: Vector2 = Vector2(target.pos) + Vector2(sin(m.age * 1.6 + m.id) * 190.0, -145.0)
			_seek(m, perch, float(KINDS.bat.speed) * (1.2 if is_crow else 1.0))
			if m.cd <= 0.0 and to.length() < 420.0 and _sees(m, target) and _token():
				_begin(m, "windup", _hc(0.52, 0.38))


# --- 6. archer (Arqueiro Espectral / Skeleton — 18 subtipos + Baú Mímico) --

func _archer(m: Dictionary, target: Dictionary, hit: bool) -> void:
	var sub: String = m.get("subtype", "archer")
	var flying: bool = bool(m.get("flying", false))
	var arrow_kind: String = String(m.get("arrow_kind", "arrow"))
	# Mimic chest ambush!
	if m.get("disguised", false):
		_ground_step(m)
		var wake := hit
		if not target.is_empty() and Maps.delta(m.pos, target.pos).length() < 165.0 and _sees(m, target):
			wake = true
		if wake:
			m.disguised = false
			m.vel = Vector2(0.0, -340.0)
			m.aim = _look(m, target)
			_begin(m, "windup", _hc(0.45, 0.32))
		return

	match m.state:
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = m.warn <= 0.28
			if not m.locked and not target.is_empty():
				m.aim = _look(m, target)
			if flying:
				_drive(m, Vector2.ZERO)
			else:
				m.vel.x = move_toward(m.vel.x, 0.0, 900.0 * DT)
				_ground_step(m)
			if m.warn <= 0.0:
				m.locked = false
				# Jester / Fake-out chance before committing!
				if sub == "jester" and int(m.get("fake_outs", 0)) < 1 and m.age > 0.5:
					m.fake_outs = 1
					m.vel = Vector2(-signf(m.aim.x) * 240.0, -380.0)
					_begin(m, "windup", 0.32)
					return
				m.fake_outs = 0
				_fire_archer_shot(m, arrow_kind, sub)
				_recover(m, _hc(0.50, 0.36), _hc(1.65, 1.15), 40.0)
		"recover":
			m.timer -= DT
			if flying:
				_drive(m, Vector2.ZERO)
			else:
				m.vel.x = move_toward(m.vel.x, 0.0, 700.0 * DT)
				_ground_step(m)
			if m.timer <= 0.0:
				_idle(m, 0.0)
		_:
			if target.is_empty() or m.spawn > 0.0:
				if flying:
					_drive(m, Vector2(m.vel) * 0.9)
				else:
					_ground_step(m)
				return
			if _dodge(m, 340.0):
				if flying:
					_slide(m)
				else:
					m.vel.y = -290.0
					_ground_step(m)
				return
			var to := Maps.delta(m.pos, target.pos)
			var dist := to.length()
			m.aim = _look(m, target)
			if flying:
				var goal: Vector2 = Vector2(target.pos) + Vector2(float(m.side) * 220.0, -90.0 + sin(m.age * 2.0) * 35.0)
				_seek(m, goal, float(KINDS.archer.speed) * 1.15)
			else:
				var desired_x := signf(to.x) if dist > 230.0 else (-signf(to.x) if dist < 120.0 else 0.0)
				if sub == "jester":
					desired_x = sin(m.age * 4.2 + m.id)
				m.vel.x = move_toward(m.vel.x, desired_x * float(KINDS.archer.speed), 640.0 * DT)
				if m.grounded and (to.y < -60.0 or (sub == "jester" and int(m.age * 120.0) % 75 == 0)):
					m.vel.y = -470.0
					m.grounded = false
				_ground_step(m)
			if m.cd <= 0.0 and dist >= 75.0 and dist < 560.0 and (_sees(m, target) or arrow_kind == "drill") and _token():
				_begin(m, "windup", _hc(0.64, 0.46))


func _fire_archer_shot(m: Dictionary, arrow_kind: String, sub: String) -> void:
	var kind := arrow_kind
	if kind == "jester":
		var pool := ["arrow", "bomb_drop", "laser", "bolt", "prism"]
		kind = pool[int(m.age * 10.0 + m.id) % pool.size()]
	var aim: Vector2 = m.aim
	match kind:
		"laser":
			_shoot(m, aim, 760.0, 8.0, "laser", 1.8, 0.0, {"bounces": 3})
		"bomb_drop":
			_shoot(m, aim, 420.0, 11.0, "bomb_drop", 1.25, 0.0, {"explode_radius": 135.0})
		"drill":
			_shoot(m, aim, 540.0, 9.0, "drill", 2.2, 0.0, {"pierce_stone": true})
		"bolt":
			_shoot(m, aim, 470.0, 9.0, "bolt", 2.4, 2.8)
		"trigger":
			_shoot(m, aim, 440.0, 10.0, "trigger", 2.2, 0.0, {"explode_radius": 120.0})
		"prism":
			_shoot(m, aim, 430.0, 11.0, "prism", 2.4, 0.0, {"split_on_wall": true})
		_:
			_shoot(m, aim, 540.0, 8.0, "arrow", 2.6)
			if sub in ["boss_archer", "boss_wing_archer"]:
				_shoot(m, aim.rotated(0.18), 500.0, 8.0, "arrow", 2.4)
				_shoot(m, aim.rotated(-0.18), 500.0, 8.0, "arrow", 2.4)


# --- 7. birdman (Falcoeiro / Harpia Sombria — 2 HP) ------------------------

func _birdman(m: Dictionary, target: Dictionary) -> void:
	var dark: bool = m.get("subtype", "birdman") == "dark_birdman"
	match m.state:
		"windup":
			_focus(m, target, 0.28)
			if m.warn <= 0.0:
				m.locked = false
				m.state = "swoop"
				m.timer = 0.52
				m.vel = Vector2(m.aim) * (_hc(610.0, 710.0) if dark else _hc(520.0, 610.0))
		"swoop":
			m.timer -= DT
			if _slide(m) or m.timer <= 0.0:
				if dark and m.chain > 0 and not target.is_empty():
					m.chain -= 1
					m.aim = _look(m, target)
					_begin(m, "windup", 0.34)
				else:
					m.state = "recover"
					m.timer = _hc(0.55, 0.38)
					m.vel *= 0.25
		"recover":
			if not _resting(m):
				_idle(m, _hc(1.25, 0.85))
		_:
			if target.is_empty() or m.spawn > 0.0:
				_drive(m, Vector2(m.vel) * 0.9)
				return
			if _dodge(m, 390.0 if dark else 340.0):
				_slide(m)
				return
			m.aim = _look(m, target)
			var to := Maps.delta(m.pos, target.pos)
			var flap_y := sin(m.age * 6.5 + m.id) * 28.0
			var goal: Vector2 = Vector2(target.pos) + Vector2(float(m.side) * 185.0, -125.0 + flap_y)
			_seek(m, goal, float(KINDS.birdman.speed) * (1.15 if dark else 1.0))
			if m.cd <= 0.0 and to.length() < 420.0 and _sees(m, target) and _token():
				m.chain = 1 if dark else 0
				_begin(m, "windup", _hc(0.56, 0.42))


# --- 8. crystal (Cristal Vigia — Rubro / Safira / Voltaico / Prismático) ---

func _crystal(m: Dictionary, target: Dictionary) -> void:
	var sub: String = m.get("subtype", "crystal")
	match m.state:
		"windup":
			_focus(m, target, _hc(0.40, 0.30))
			if m.warn <= 0.0:
				m.locked = false
				var aim: Vector2 = m.aim
				match sub:
					"blue_crystal":
						var n := 5 if hardcore else 3
						for k in n:
							_shoot(m, aim.rotated((k - (n - 1) * 0.5) * 0.24), 310.0, 9.0, "crystal_shard", 3.0)
					"bolt_crystal":
						_shoot(m, aim, 420.0, 9.0, "bolt", 2.6, 3.2)
					"prism_crystal":
						_shoot(m, aim, 360.0, 10.0, "prism", 2.8, 0.0, {"split_on_wall": true})
					_:
						_shoot(m, aim, 780.0, 8.0, "laser", 1.7, 0.0, {"bounces": 2})
				_recover(m, _hc(0.55, 0.40), _hc(2.1, 1.5), 25.0)
		"recover":
			if not _resting(m):
				_idle(m, 0.0)
		_:
			if target.is_empty() or m.spawn > 0.0:
				_drive(m, Vector2(0.0, sin(m.age * 2.5) * 20.0))
				return
			m.aim = _look(m, target)
			# Floating turret gently bobs and holds distance.
			_drive(m, Vector2(cos(m.age * 0.9 + m.id) * 32.0, sin(m.age * 2.2 + m.id) * 26.0))
			if m.cd <= 0.0 and _sees(m, target) and _token():
				_begin(m, "windup", _hc(0.82, 0.62))


# --- 9. skull (Crânio Flamejante — 3 HP, ricochete diagonal anti-stomp) ----

func _skull(m: Dictionary, target: Dictionary, hit: bool) -> void:
	var speed: float = float(KINDS.skull.speed) * _hc(1.0, 1.2)
	if hit and m.state != "recoil":
		m.state = "recoil"
		m.timer = 0.28
		m.vel = -Vector2(m.vel).normalized() * 140.0 if Vector2(m.vel).length_squared() > 1.0 else Vector2(-m.side, -1.0).normalized() * 140.0
	if m.state == "recoil":
		m.timer -= DT
		_slide(m)
		if m.timer <= 0.0:
			m.state = "idle"
			m.vel = Vector2(m.side, 1.0 if m.vel.y >= 0.0 else -1.0).normalized() * speed
		return
	if m.spawn > 0.0:
		return
	if Vector2(m.vel).length_squared() < 100.0:
		m.vel = Vector2(m.side, -1.0).normalized() * speed
	var half := _half(m)
	var v: Vector2 = Vector2(m.vel).normalized() * speed
	var p: Vector2 = m.pos
	var nx := Maps.wrap_pos(p + Vector2(v.x * DT, 0.0))
	if grid.blocked(nx, half):
		v.x = -v.x
		m.side = signf(v.x)
	else:
		p = nx
	var ny := Maps.wrap_pos(p + Vector2(0.0, v.y * DT))
	if grid.blocked(ny, half):
		v.y = -v.y
	else:
		p = ny
	m.pos = p
	m.vel = v
	m.aim = v.normalized()
	if not target.is_empty() and int(m.age * 120.0) % 90 == 0:
		_shoot(m, Vector2.DOWN, 120.0, 7.0, "ember", 1.1)


# --- 10. worm (Centopeia / Verme das Fendas — 3 HP, rasteja 360°) ----------

func _worm(m: Dictionary, _target: Dictionary) -> void:
	var speed: float = float(KINDS.worm.speed) * _hc(1.0, 1.2)
	var half := _half(m)
	if m.spawn > 0.0:
		return
	if m.state != "crawl":
		# Fall until touching any solid floor, then latch on and crawl 360°!
		m.vel.y = minf(float(m.vel.y) + GRAVITY * DT, MAX_FALL)
		var ny := Maps.wrap_pos(m.pos + Vector2(0.0, m.vel.y * DT))
		if grid.blocked(ny, half):
			m.state = "crawl"
			m.vel = Vector2.ZERO
			m.crawl_dir = Vector2(m.side, 0.0)
			m.crawl_normal = Vector2.UP
		else:
			m.pos = ny
	else:
		var cdir: Vector2 = m.get("crawl_dir", Vector2.RIGHT)
		var cnorm: Vector2 = m.get("crawl_normal", Vector2.UP)
		var step_pos := Maps.wrap_pos(m.pos + cdir * speed * DT)
		var wall_probe := Maps.wrap_pos(m.pos + cdir * (half.x + 8.0))
		var floor_probe := Maps.wrap_pos(step_pos - cnorm * (half.y + 10.0))
		if grid.blocked(wall_probe, half * 0.65):
			# Climb concave corner: turn toward normal.
			m.crawl_dir = cnorm
			m.crawl_normal = -cdir
		elif not grid.blocked(floor_probe, half * 0.65):
			# Wrap around convex ledge!
			m.pos = step_pos
			m.crawl_dir = -cnorm
			m.crawl_normal = cdir
		else:
			m.pos = step_pos
		m.aim = m.crawl_dir
		m.vel = m.crawl_dir * speed
	# Update segmented body trail.
	var segs: Array = m.get("segments", [])
	if segs.is_empty():
		segs = [m.pos, m.pos, m.pos, m.pos, m.pos]
		m.segments = segs
	segs[0] = m.pos
	for i in range(1, segs.size()):
		var prev: Vector2 = segs[i - 1]
		var cur: Vector2 = segs[i]
		var d := Maps.delta(cur, prev)
		if d.length() > 16.0:
			segs[i] = Maps.wrap_pos(prev - d.normalized() * 16.0)


# --- 11. artificer (Tecnomago — 3 HP, mísseis teleguiados desviáveis) ------

func _artificer(m: Dictionary, target: Dictionary) -> void:
	match m.state:
		"windup":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = m.warn <= 0.30
			if not m.locked and not target.is_empty():
				m.aim = _look(m, target)
			m.vel.x = move_toward(m.vel.x, 0.0, 800.0 * DT)
			_ground_step(m)
			if m.warn <= 0.0:
				m.locked = false
				_shoot(m, m.aim, _hc(215.0, 255.0), 10.0, "missile", 4.5, 2.4, {"destructible": true})
				if hardcore:
					_shoot(m, m.aim.rotated(0.45), 210.0, 10.0, "missile", 4.2, 2.2, {"destructible": true})
				_recover(m, _hc(0.65, 0.45), _hc(2.4, 1.7), 30.0)
		"recover":
			m.timer -= DT
			m.vel.x = move_toward(m.vel.x, 0.0, 600.0 * DT)
			_ground_step(m)
			if m.timer <= 0.0:
				_idle(m, 0.0)
		_:
			if m.spawn > 0.0:
				_ground_step(m)
				return
			m.vel.x = move_toward(m.vel.x, m.side * float(KINDS.artificer.speed), 480.0 * DT)
			if _ground_step(m):
				m.side = -m.side
			if not target.is_empty():
				m.aim = _look(m, target)
				if m.cd <= 0.0 and Maps.delta(m.pos, target.pos).length() < 620.0 and _token():
					_begin(m, "windup", _hc(0.75, 0.56))


# --- 12. exploder (Detonador — 5 HP, persegue e arma detonação em área) ----

func _exploder(m: Dictionary, target: Dictionary) -> void:
	match m.state:
		"armed":
			m.warn = maxf(0.0, m.warn - DT)
			m.locked = true
			if not target.is_empty():
				var dx := signf(Maps.delta(m.pos, target.pos).x)
				m.vel.x = move_toward(m.vel.x, dx * 85.0, 320.0 * DT)
			_ground_step(m)
			if m.warn <= 0.0:
				m.hp = 0
				_trigger_explosion(m, float(m.get("explode_on_death", 220.0)), state.monsters, state.get("fighters", []))
		_:
			if target.is_empty() or m.spawn > 0.0:
				_ground_step(m)
				return
			var to := Maps.delta(m.pos, target.pos)
			var dist := to.length()
			m.aim = _look(m, target)
			var dx: float = signf(to.x) if absf(to.x) > 10.0 else float(m.side)
			m.vel.x = move_toward(m.vel.x, dx * float(KINDS.exploder.speed) * _hc(1.0, 1.2), 420.0 * DT)
			if m.grounded and to.y < -65.0 and int(m.age * 120.0) % 70 == 0:
				m.vel.y = -430.0
				m.grounded = false
			_ground_step(m)
			if dist < 135.0 and m.spawn <= 0.0:
				_begin(m, "armed", _hc(1.05, 0.80))
				m.locked = true


# --- 13. player_ghost (Espectro de Arqueiro — atravessa paredes + esquiva) -

func _player_ghost(m: Dictionary, target: Dictionary) -> void:
	m.ghost = true
	if target.is_empty() or m.spawn > 0.0:
		_drive(m, Vector2(m.vel) * 0.92)
		return
	if _dodge(m, 430.0):
		m.pos = Maps.wrap_pos(m.pos + Vector2(m.vel) * DT)
		return
	var dir := _look(m, target)
	m.aim = dir
	_drive(m, dir * float(KINDS.player_ghost.speed) * _hc(1.0, 1.18))


# --- queen (Classic 3-phase Frost Queen — 100% preserved for existing tests) -

func _queen(m: Dictionary, target: Dictionary) -> void:
	var info: Dictionary = KINDS.queen
	var ratio := float(m.hp) / maxf(1.0, float(m.max_hp))
	var phase := 1 if ratio > 0.66 else (2 if ratio > 0.33 else 3)
	if phase > m.phase:
		m.phase = phase
		m.pattern = 0
		m.pattern_name = ""
		state.hazards.clear()
		_active -= 1 if m.state in ["windup", "charge", "volley"] else 0
		m.state = "roar"
		m.locked = false
		m.timer = 0.42
		m.warn = 0.0
		m.spawn = maxf(m.spawn, 1.4)
		m.vel = Vector2.ZERO
		return
	match m.state:
		"roar":
			m.timer -= DT
			if m.timer <= 0.0:
				if not target.is_empty() and _token():
					_choose(m, target)
					m.spawn = m.warn
				elif m.spawn <= 0.0:
					_idle(m, 0.0)
		"windup":
			_focus(m, target, 0.5 if m.pattern_name == "dive" else 0.4)
			if m.warn <= 0.0:
				m.locked = false
				_unleash(m)
		"charge":
			m.timer -= DT
			if _slide(m) or m.timer <= 0.0:
				m.state = "stun"
				m.timer = _hc(1.2, 0.8)
				m.vel = Vector2(m.vel) * 0.1
		"volley":
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 300.0 * DT)
			_slide(m)
			m.spin_t -= DT
			if m.spin_t <= 0.0:
				m.spin_t = _hc(0.11, 0.085)
				var arms := 3 if hardcore else 2
				for k in arms:
					_shoot(m, Vector2.RIGHT.rotated(m.spin + k * TAU / arms), 185.0, 10.0, "spore", 4.0)
				m.spin += 0.31 * m.side
			if m.timer <= 0.0:
				_idle(m, _rest(m))
		"stun":
			m.timer -= DT
			m.vel = Vector2(m.vel).move_toward(Vector2.ZERO, 400.0 * DT)
			_slide(m)
			if m.timer <= 0.0:
				_idle(m, _rest(m) * 0.5)
		_:
			if target.is_empty():
				_drive(m, Vector2(m.vel) * 0.95)
				return
			m.aim = _look(m, target)
			var tp: Vector2 = target.pos
			var high := tp.y - 230.0 if tp.y > 340.0 else tp.y + 230.0
			var goal := Vector2(tp.x + sin(m.age * 0.45) * 170.0, high + sin(m.age * 1.3) * 20.0)
			var visible := _sees(m, target)
			if visible:
				m.lane_cd = 0.0
				m.timer = 0.0
			else:
				m.timer += DT
				m.lane_cd -= DT
				if m.lane_cd <= 0.0:
					m.lane = _flank(m, target, Maps.delta(m.pos, tp))
					m.lane_cd = .24
				if m.lane.x >= 0.0:
					goal = m.lane
			_seek(m, goal, info.speed if visible else info.speed * 1.55)
			if m.cd <= 0.0 and m.spawn <= 0.0 and (visible or m.timer >= 3.2) and _token():
				_choose(m, target)


func _rest(m: Dictionary) -> float:
	return [1.7, 1.35, 1.05][m.phase - 1] * _hc(1.0, 0.75)


func _choose(m: Dictionary, target: Dictionary) -> void:
	var plans: Array = [["fan", "ring"], ["dive", "brood", "fan", "ring"],
			["spiral", "dive", "fan", "brood"]][m.phase - 1]
	if hardcore and m.phase == 3:
		plans = ["spiral", "dive", "ring", "brood", "fan"]
	var minions := _minions()
	var pick: String = plans[0]
	for k in plans.size():
		pick = plans[(m.pattern + k) % plans.size()]
		if pick != "brood" or (minions < (4 if hardcore else 3) and state.monsters.size() < MAX_MONSTERS):
			m.pattern += k + 1
			break
	m.pattern_name = pick
	if pick == "brood":
		m.vel = Vector2.ZERO
		m.portals = []
		var room := mini((4 if hardcore else 3) - minions, MAX_MONSTERS - state.monsters.size())
		for k in 8:
			var dir := Vector2.from_angle(PI * .25 + (k % 4) * PI * .5 * m.side + floori(k / 4.0) * PI * .25)
			var p := Maps.wrap_pos(m.pos + dir * 112.0)
			if not grid.blocked(p, Vector2.ONE * 12.0) and grid.clear_line(m.pos, p):
				m.portals.append(p)
			if m.portals.size() >= mini(room, 3 if hardcore else 2):
				break
		if m.portals.is_empty():
			pick = "fan"
			m.pattern_name = pick
	var warn: float = {"fan": 0.8, "ring": 1.0, "brood": 0.75, "dive": 1.05, "spiral": 0.9}[pick]
	_begin(m, "windup", warn * _hc(1.0, 0.8))
	m.aim = _look(m, target)
	m.lock = target.pos


func _minions() -> int:
	var count := 0
	for other: Dictionary in state.monsters:
		if other.get("minion", false) and other.get("hp", 0) > 0:
			count += 1
	return count


func _unleash(m: Dictionary) -> void:
	var aim: Vector2 = m.aim
	match m.pattern_name:
		"fan":
			var n := 7 if hardcore else 5
			for k in n:
				_shoot(m, aim.rotated((k - (n - 1) * 0.5) * 0.2), _hc(290.0, 330.0), 10.0, "spore", 3.5)
			_idle(m, _rest(m))
		"ring":
			var n := 16 if hardcore else 12
			var offset: float = m.pattern * 0.27
			for k in n:
				_shoot(m, Vector2.RIGHT.rotated(offset + k * TAU / n), _hc(200.0, 235.0), 11.0, "spore", 4.0)
			_idle(m, _rest(m))
		"brood":
			for p: Vector2 in m.portals:
				if state.monsters.size() >= MAX_MONSTERS or _minions() >= (4 if hardcore else 3):
					break
				spawn("wisp", p, 2 if hardcore else 1)
				state.monsters[-1].minion = true
			_idle(m, _rest(m))
		"dive":
			var to := Maps.delta(m.pos, m.lock)
			var speed := _hc(700.0, 820.0)
			m.state = "charge"
			m.warn = 0.0
			m.vel = aim * speed
			m.timer = clampf(to.length() / speed, 0.15, 1.0)
		"spiral":
			m.state = "volley"
			m.warn = 0.0
			m.timer = _hc(1.8, 2.3)
			m.spin_t = 0.0
			m.spin = aim.angle() + PI * 0.5
		_:
			_idle(m, _rest(m))


# --- crowd, shots and contact ---------------------------------------------

func _separate(monsters: Array) -> void:
	var n := monsters.size()
	for i in n:
		var a: Dictionary = monsters[i]
		if a.get("ghost", false) or a.kind in ["root_hydra", "stone_colossus", "worm"]:
			continue
		for j in range(i + 1, n):
			var b: Dictionary = monsters[j]
			if b.get("ghost", false) or b.kind in ["root_hydra", "stone_colossus", "worm"]:
				continue
			var d := Maps.delta(a.pos, b.pos)
			var gap: float = (a.radius + b.radius) * 0.9
			var dd := d.length_squared()
			if dd >= gap * gap:
				continue
			var push := (d / sqrt(dd) if dd > 0.01 else Vector2.RIGHT.rotated(i + j)) * minf(gap - sqrt(dd), 3.0) * 0.5
			var wa := 0.2 if Bosses.is_boss(a.kind) else 1.0
			var wb := 0.2 if Bosses.is_boss(b.kind) else 1.0
			_nudge(a, -push * wa)
			_nudge(b, push * wb)


func _nudge(m: Dictionary, by: Vector2) -> void:
	if m.state in ["charge", "windup", "recover", "stun", "swoop", "drill", "mimic_idle"]:
		return
	var p := Maps.wrap_pos(m.pos + by)
	if not grid.blocked(p, _half(m)):
		m.pos = p


func _hazards(fighters: Array) -> void:
	var list: Array = state.hazards
	var arrows: Array = state.get("arrows", [])
	for i in range(list.size() - 1, -1, -1):
		var h: Dictionary = list[i]
		h.life = float(h.get("life", 3.0)) - DT
		h.age = float(h.get("age", 0.0)) + DT
		if h.life <= 0.0:
			if float(h.get("explode_radius", 0.0)) > 0.0:
				_hazard_blast(h, fighters)
			list.remove_at(i)
			continue
		# Destructible missiles can be shot down by hero arrows!
		if h.get("destructible", false) and _arrow_deflects_hazard(h, arrows):
			list.remove_at(i)
			continue
		# Boomerang scythe curves back after 0.65s.
		if h.get("boomerang", false) and h.age > 0.65:
			var back := Maps.delta(h.pos, h.get("origin", h.pos))
			if back.length_squared() > 16.0:
				h.vel = Vector2(h.vel).move_toward(back.normalized() * 380.0, 580.0 * DT)
		var turn: float = h.get("turn", 0.0)
		var max_home := 3.5 if h.get("kind", "") == "missile" else 0.7
		if turn > 0.0 and h.age < max_home:
			_home(h, fighters, turn)
		if h.get("arm", 0.0) > 0.0:
			h.arm = maxf(0.0, h.arm - DT)
		var prev: Vector2 = h.pos
		h.pos = Maps.wrap_pos(prev + Vector2(h.vel) * DT)
		var hit_wall: bool = (not bool(h.get("pierce_stone", false))) and (not grid.clear_line(prev, h.pos))
		if hit_wall:
			if int(h.get("bounces", 0)) > 0:
				h.bounces -= 1
				var vx_test := Maps.wrap_pos(prev + Vector2(h.vel.x * DT, 0.0))
				if grid.solid(vx_test):
					h.vel.x = -h.vel.x
				else:
					h.vel.y = -h.vel.y
				h.pos = prev
				continue
			if h.get("split_on_wall", false) and list.size() + 2 <= MAX_HAZARDS:
				var ref_dir := -Vector2(h.vel).normalized()
				for ang in [-0.55, 0.55]:
					list.append({"pos": prev, "vel": ref_dir.rotated(ang) * 280.0, "radius": 8.0,
							"kind": "crystal_shard", "life": 1.6, "owner": h.owner, "arm": 0.08,
							"turn": 0.0, "target": -1, "age": 0.0})
			if float(h.get("explode_radius", 0.0)) > 0.0:
				_hazard_blast(h, fighters)
			list.remove_at(i)
			continue
		if _strike(h, fighters):
			if float(h.get("explode_radius", 0.0)) > 0.0:
				_hazard_blast(h, fighters)
			list.remove_at(i)


func _arrow_deflects_hazard(h: Dictionary, arrows: Array) -> bool:
	for a: Dictionary in arrows:
		if a.get("stuck", false):
			continue
		if Maps.delta(a.pos, h.pos).length_squared() <= (float(h.radius) + 14.0) * (float(h.radius) + 14.0):
			events.append({"type": "clash", "pos": h.pos, "actor": a.get("owner", -1), "kind": "arrow", "target": -1,
					"dir": Vector2(a.vel).normalized()})
			return true
	return false


func _hazard_blast(h: Dictionary, fighters: Array) -> void:
	var r: float = float(h.get("explode_radius", 120.0))
	events.append({"type": "explosion", "pos": h.pos, "actor": -1, "kind": "bomb", "radius": r})
	for f: Dictionary in fighters:
		if _alive(f) and Maps.delta(h.pos, f.pos).length_squared() <= r * r and grid.clear_line(h.pos, f.pos):
			_danger[f.id] = true


func _home(h: Dictionary, fighters: Array, turn: float) -> void:
	for f: Dictionary in fighters:
		if f.get("id", -1) == h.get("target", -2) and _alive(f):
			var v: Vector2 = h.vel
			var to := Maps.delta(h.pos, f.pos)
			if h.get("kind", "") != "missile" and (to.dot(v) <= 0.0 or to.length_squared() < 150.0 * 150.0):
				h.turn = 0.0
				return
			var diff := wrapf(to.angle() - v.angle(), -PI, PI)
			h.vel = v.rotated(clampf(diff, -turn * DT, turn * DT))
			return


func _strike(h: Dictionary, fighters: Array) -> bool:
	var victim := -1
	for f: Dictionary in fighters:
		if not _alive(f):
			continue
		var d := Maps.delta(f.pos, h.pos)
		if d.length_squared() > MELEE_REACH * MELEE_REACH:
			continue
		var half: Vector2 = f.get("half", HERO_HALF)
		var action: String = f.get("action", "")
		if action == "dash" and _overlap(d, half, h.radius + DASH_REACH) and grid.clear_line(f.pos, h.pos):
			var v: Vector2 = f.get("vel", Vector2.ZERO)
			_clash(f, h.pos, v.normalized() if v.length_squared() > 1.0 else -Vector2(h.vel).normalized())
			return true
		if action == "melee":
			var aim: Vector2 = f.get("aim", Vector2.RIGHT)
			if d.dot(aim) > -8.0 and grid.clear_line(f.pos, h.pos):
				_clash(f, h.pos, aim)
				return true
		if victim >= 0 or h.get("arm", 0.0) > 0.0:
			continue
		if _overlap(d, half - Vector2.ONE * GRACE, h.radius) and grid.clear_line(f.pos, h.pos):
			if float(f.get("invuln", 0.0)) > 0.0:
				_danger[f.id] = true
			else:
				victim = f.id
	if victim < 0:
		return false
	_danger[victim] = true
	return true


func _overlap(d: Vector2, half: Vector2, radius: float) -> bool:
	var c := Vector2(clampf(d.x, -half.x, half.x), clampf(d.y, -half.y, half.y))
	return (d - c).length_squared() < radius * radius


func _clash(f: Dictionary, pos: Vector2, dir: Vector2) -> void:
	events.append({"type": "clash", "pos": pos, "actor": f.id, "kind": "melee", "target": -1, "dir": dir})


## Only an announced charge, swoop, active body-hazard (skull/worm/player_ghost/jump-slime)
## can kill by contact. A dash during the ram's windup staggers it. A stunned boss is safe.
func _contacts(monsters: Array, fighters: Array) -> void:
	for m: Dictionary in monsters:
		if m.spawn > 0.0 or m.hp <= 0 or m.get("disguised", false):
			continue
		var deadly: bool = (m.state == "charge" and m.kind in ["ram", "queen", "cataclysm_core"]) \
				or (m.state == "swoop" and m.kind in ["bat", "birdman"]) \
				or (m.state == "jump" and m.kind == "slime") \
				or (m.kind in ["skull", "worm", "player_ghost"] and m.state != "recoil")
		var parry: bool = m.kind == "ram" and m.get("subtype", "ram") == "ram" and m.state == "windup"
		if not deadly and not parry:
			continue
		for f: Dictionary in fighters:
			if not _alive(f):
				continue
			var half: Vector2 = f.get("half", HERO_HALF)
			var d := Maps.delta(f.pos, m.pos)
			var reach: float = m.radius * (0.8 if Bosses.is_boss(m.kind) else 0.9)
			if parry:
				if f.get("action", "") == "dash" and _overlap(d, half, reach + DASH_REACH) and _sees(m, f):
					m.state = "stun"
					m.locked = false
					m.timer = _hc(1.0, 0.65)
					m.warn = 0.0
					m.chain = 0
					m.vel = d.normalized() * 160.0 if d.length_squared() > 1.0 else Vector2.ZERO
					_clash(f, m.pos, -d.normalized() if d.length_squared() > 1.0 else Vector2(m.aim))
					break
				continue
			if _overlap(d, half - Vector2.ONE * GRACE, reach) and (m.get("ghost", false) or _sees(m, f)):
				_danger[f.id] = true
