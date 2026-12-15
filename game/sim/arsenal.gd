extends RefCounted

## Complete arsenal, equipment, rift orbs, treasure spawner and REA combat helpers
## for The Last Arrow (adapted to 1600×900 sim @ 120 Hz / 960×540 pixel-art).
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")

# --- Catalogs -------------------------------------------------------------------

const ARROW_TYPES := [
	"normal", "bomb", "super_bomb", "laser", "bramble",
	"drill", "bolt", "feather", "trigger", "prism", "toy",
]
## Arrows eligible for standard treasure chests (Toy is modifier-only per REA).
const CHEST_ARROWS := [
	"normal", "bomb", "super_bomb", "laser", "bramble",
	"drill", "bolt", "feather", "trigger", "prism",
]
const EQUIPMENTS := ["shield", "wings", "speed_boots", "mirror"]
const ORBS := ["time_orb", "dark_orb", "lava_orb", "space_orb", "chaos_orb"]
const CHEST_TYPES := ["normal", "auto_open", "large", "special", "bottomless"]
const ALL_PICKUPS := [
	"normal", "bomb", "super_bomb", "laser", "bramble",
	"drill", "bolt", "feather", "trigger", "prism", "toy",
	"shield", "wings", "speed_boots", "mirror",
	"time_orb", "dark_orb", "lava_orb", "space_orb", "chaos_orb",
	"bomb_trap", "gem",
]

## Exact REA weights from TowerFall TreasureSpawner.DefaultTreasureChances.
const WEIGHTS := {
	"normal": 1.0, "bomb": 1.0, "super_bomb": 1.0, "laser": 1.0, "bramble": 1.0,
	"drill": 1.0, "bolt": 1.0, "feather": 1.0, "trigger": 1.0, "prism": 1.0,
	"shield": 0.50, "wings": 0.50, "speed_boots": 0.50, "mirror": 0.25,
	"time_orb": 0.15, "dark_orb": 0.15, "lava_orb": 0.15, "space_orb": 0.15,
	"chaos_orb": 0.001, "bomb_trap": 0.10, "gem": 0.0,
}

## Exact REA chest spawn probability tables by player count.
const CHEST_CHANCES := {
	2: [0.9, 0.9, 0.2, 0.1],
	3: [0.9, 0.9, 0.8, 0.2, 0.1],
	4: [0.9, 0.9, 0.6, 0.8, 0.2, 0.1],
}
const DEFAULT_ARROW_CHANCE := 0.60
const BIG_CHEST_CHANCE := 0.03
const ARROW_PICKUP_AMOUNT := 2

## Per-arena arrow chance & optional themed bias (every arena stays rich and balanced).
const ARENA_ARROW_CHANCE := {
	"moss": 0.55, "totem": 0.55, "canopy": 0.65, "falls": 0.60, "roots": 0.60, "ice": 0.60,
	"forge": 0.60, "court": 0.60, "moon": 0.60, "vessel": 0.55, "abyss": 0.65,
}

# --- Arrow & Combat Constants (120 Hz / 50 px tile) ----------------------------

const BOMB_FUSE := 100              # 0.833 s (50 frames @ 60 Hz)
const BOMB_RADIUS := 175.0          # 35 px TF × 5
const SUPER_BOMB_FUSE := 100        # 0.833 s
const SUPER_BOMB_RADIUS := 275.0    # 55 px TF × 5
const SUPER_BOMB_CROSS_HALF := 75.0 # 150 px wide cross arm (30 px TF × 5)
const SUPER_BOMB_CROSS_REACH := 390.0

const LASER_SPEED := 1500.0         # 5.0 px/f × 300
const LASER_BOUNCES := 8
const LASER_SEEK_TURN := 1.047      # 1°/f @ 60 Hz
const LASER_MAX_AGE := 2.4

const FEATHER_SPEED := 1800.0       # 6.0 px/f × 300
const FEATHER_SEEK_TURN := 3.14     # 3°/f @ 60 Hz (1.5× normal)
const FEATHER_SEEK_RANGE := 320.0
const FEATHER_SEEK_CONE := 0.65

const DRILL_START_MULT := 0.30
const DRILL_MAX_SPEED := 900.0      # 3.0 px/f × 300
const DRILL_ACCEL := 900.0          # 0.05 px/f² × 18000
const DRILL_AFTER_LIFE := 0.25      # 15 frames @ 60 Hz
const DRILL_MAX_TIME := 1.6

const BOLT_TURN_START := 12         # 6 frames @ 60 Hz
const BOLT_TURN_CD := 10            # 5 frames @ 60 Hz
const BOLT_SEEK_RANGE := 420.0
const BOLT_SEEK_TURN := 1.047
const SHOCK_RADIUS := 140.0         # 28 px TF × 5
const SHOCK_LIFE := 0.35

const BRAMBLE_RADIUS := 20.0        # HALF_SIZE 4 px TF × 5
const BRAMBLE_LIFE := 10.0          # 600 frames @ 60 Hz
const BRAMBLE_MAX_NODES := 12
const BRAMBLE_STEP_DIST := 28.0

const TRIGGER_COOLDOWN := 8         # 4 frames @ 60 Hz
const TRIGGER_RADIUS := 175.0       # 35 px TF × 5

const PRISM_SIZE := 150.0           # 30 px TF × 5
const PRISM_HALF := 75.0
const PRISM_LIFE := 2.0             # 120 frames @ 60 Hz
const PRISM_VULN := 0.5             # 30 frames @ 60 Hz
const PRISM_MIRACLE := 12           # 6 frames @ 60 Hz
const PRISM_NUDGE := 85.0

const TOY_KNOCKBACK := 480.0

const BOMB_TRAP_FUSE := 80          # 0.667 s (40 frames @ 60 Hz)
const BOMB_TRAP_RADIUS := 175.0

const AUTO_OPEN_TICKS := 150        # 1.25 s
const BOTTOMLESS_COOLDOWN := 360    # 3.0 s
const LARGE_CHEST_ITEMS := 3

# --- Equipment & Physics Parity Constants --------------------------------------

const SHIELD_HALF := Vector2(40.0, 45.0)       # 80×90 px (16×18 TF × 5)
const DODGE_CATCH_HALF := Vector2(30.0, 40.0)  # 60×80 px (12×16 TF × 5)
const DODGE_CATCH_DELAY := 16                  # ~0.133 s between catches
const WINGS_JUMP := -420.0                     # -1.4 px/f × 300
const WINGS_MAX_FALL := 240.0                  # 0.8 px/f × 300
const WINGS_ROOF_BOUNCE := 180.0
const WINGS_FLAP_CD := 14
const SPEED_BOOTS_MULT := 1.4
const MIRROR_BASE_ALPHA := 0.20
const MIRROR_REVEAL_ALPHA := 0.58
const MIRROR_FADE_RATE := 1.25

const LEDGE_HOP := -660.0                      # -2.2 px/f × 300
const LEDGE_RELEASE_GRACE := 16                # ticks pressing away before release
const LEDGE_CD := 24                           # ticks before re-grabbing
const CORNER_STEPS := [10.0, 20.0]             # Squish-wiggle corner correction
const HYPER_THRESHOLD := 569.0                 # sqrt(3.6) * 300 px/s
const RUN_DECCEL := 540.0                      # 0.03 px/f² × 18000 (momentum preserve)

# --- Rift Orbs & Last-Kill Slow-Mo Constants -----------------------------------

const TIME_ORB_RATE := 0.5
const TIME_ORB_MIN := 5.0
const TIME_ORB_MAX := 6.0
const DARK_ORB_MIN := 10.0
const DARK_ORB_MAX := 15.0
const LAVA_SPEED := 105.0                      # 0.35 px/f × 300
const LAVA_PEAK_Y := 640.0                     # rises 260 px from bottom (900)
const LAVA_HOLD := 2.5
const SPACE_SCROLL_SPEED := 210.0              # 0.7 px/f × 300
const SPACE_SCROLL_ACCEL := 180.0
const SPACE_DURATION := 10.0
const LAST_KILL_SLOWMO_RATE := 0.5
const LAST_KILL_SLOWMO_RECOVERY := 0.60        # 0.01/frame @ 60 Hz = 0.6/s

# --- PT-BR Names & Display Metadata --------------------------------------------

const NAMES_PT := {
	"normal": "Flecha Comum",
	"bomb": "Flecha Bomba",
	"super_bomb": "Superbomba",
	"laser": "Raio Prisma",
	"bramble": "Flecha Espinho",
	"drill": "Flecha Broca",
	"bolt": "Flecha Raio",
	"feather": "Flecha Pluma",
	"trigger": "Flecha Gatilho",
	"prism": "Flecha Prisma",
	"toy": "Flecha Ventosa",
	"shield": "Escudo Arcano",
	"wings": "Asas da Fenda",
	"speed_boots": "Botas do Vento",
	"mirror": "Manto Espelhado",
	"time_orb": "Orbe do Tempo",
	"dark_orb": "Orbe das Trevas",
	"lava_orb": "Orbe de Magma",
	"space_orb": "Orbe do Vazio",
	"chaos_orb": "Orbe do Caos",
	"bomb_trap": "Baú Armadilha",
	"gem": "Gema da Fenda",
}

const LOOT_NOTICES := {
	"normal": "+2 FLECHAS",
	"bomb": "+2 BOMBA",
	"super_bomb": "+2 SUPERBOMBA",
	"laser": "+2 RAIO PRISMA",
	"bramble": "+2 ESPINHOS",
	"drill": "+2 BROCA",
	"bolt": "+2 RAIO",
	"feather": "+2 PLUMA",
	"trigger": "+2 GATILHO",
	"prism": "+2 CRISTAL",
	"toy": "+2 VENTOSA",
	"shield": "ESCUDO ARCANO",
	"wings": "ASAS DA FENDA",
	"speed_boots": "BOTAS DO VENTO",
	"mirror": "MANTO ESPELHADO",
	"time_orb": "ORBE DO TEMPO",
	"dark_orb": "ORBE DAS TREVAS",
	"lava_orb": "MARÉ DE MAGMA",
	"space_orb": "ORBE DO VAZIO",
	"chaos_orb": "ORBE DO CAOS!",
	"bomb_trap": "ARMADILHA!",
	"gem": "+1 GEMA",
}

const CAUSE_NAMES_PT := {
	"arrow": "Flecha",
	"bolt": "Raio",
	"bomb": "Bomba",
	"super_bomb": "Superbomba",
	"laser": "Raio Prisma",
	"bramble": "Espinhos",
	"drill": "Broca",
	"feather": "Pluma",
	"trigger": "Mina Gatilho",
	"prism": "Estilhaço Prisma",
	"shock": "Choque Voltaico",
	"bomb_trap": "Baú Armadilha",
	"lava": "Maré de Magma",
	"stomp": "Pisada",
	"melee": "Corpo a corpo",
	"echo": "Sombra de Mizu",
	"mizu": "Corte do Eco",
	"storm": "Descarga",
	"kazan": "Salto da Fênix",
	"nyx": "Fenda Astral",
	"curtain": "Cortina",
}


# --- Queries & Helpers ----------------------------------------------------------

static func is_arrow(kind: String) -> bool:
	return kind in ARROW_TYPES


static func is_equipment(kind: String) -> bool:
	return kind in EQUIPMENTS


static func is_orb(kind: String) -> bool:
	return kind in ORBS


static func arrow_speed(kind: String) -> float:
	match kind:
		"laser": return LASER_SPEED
		"feather": return FEATHER_SPEED
		_: return R.SPEED


static func arrow_gravity(kind: String, age: float, drilling := false, drill_after := 0.0) -> float:
	if drilling or drill_after > 0.0:
		return 0.0
	match kind:
		"laser", "feather":
			return 0.0
		"bolt":
			return R.BOLT_GRAVITY
		_:
			return R.GRAVITY if age > R.STRAIGHT else 0.0


static func fresh_orbs() -> Dictionary:
	return {
		"time": 0.0,
		"time_rate": 1.0,
		"dark": 0.0,
		"lava": 0.0,
		"lava_y": Maps.HEIGHT,
		"lava_phase": "idle",
		"lava_owner": -1,
		"space": 0.0,
		"space_dir": Vector2.ZERO,
		"space_speed": 0.0,
		"space_offset": Vector2.ZERO,
		"chaos": false,
	}


static func reset_world(state: Dictionary) -> void:
	state["brambles"] = []
	state["prisms"] = []
	state["shocks"] = []
	state["traps"] = []
	state["orbs"] = fresh_orbs()
	state["slowmo_rate"] = 1.0


static func effective_time_rate(state: Dictionary) -> float:
	var orbs: Dictionary = state.get("orbs", {})
	var orb_rate: float = orbs.get("time_rate", 1.0)
	var slowmo: float = state.get("slowmo_rate", 1.0)
	return minf(orb_rate, slowmo)


static func trigger_last_kill_slowmo(state: Dictionary) -> void:
	state["slowmo_rate"] = minf(state.get("slowmo_rate", 1.0), LAST_KILL_SLOWMO_RATE)


static func step_slowmo(state: Dictionary) -> void:
	var rate: float = state.get("slowmo_rate", 1.0)
	if rate < 1.0:
		state["slowmo_rate"] = minf(1.0, rate + LAST_KILL_SLOWMO_RECOVERY * R.DT)


# --- Treasure Spawner (Weighted REA Roll) --------------------------------------

static func roll_loot(rng: RandomNumberGenerator, map_id := "moss", allow_orbs := true,
		arrow_chance_override := -1.0) -> String:
	var arrow_chance: float = arrow_chance_override if arrow_chance_override >= 0.0 \
			else ARENA_ARROW_CHANCE.get(map_id, DEFAULT_ARROW_CHANCE)
	if rng.randf() < arrow_chance:
		return _weighted_pick(rng, CHEST_ARROWS)
	var non_arrows: Array = EQUIPMENTS.duplicate()
	if allow_orbs:
		non_arrows.append_array(ORBS)
		non_arrows.append("bomb_trap")
	return _weighted_pick(rng, non_arrows)


static func _weighted_pick(rng: RandomNumberGenerator, pool: Array) -> String:
	var total := 0.0
	for k: String in pool:
		total += WEIGHTS.get(k, 0.0)
	if total <= 0.0:
		return pool[0]
	var roll := rng.randf() * total
	var acc := 0.0
	for k: String in pool:
		acc += WEIGHTS.get(k, 0.0)
		if roll <= acc:
			return k
	return pool.back()


static func roll_chest_type(rng: RandomNumberGenerator, forced := "") -> String:
	if forced in CHEST_TYPES:
		return forced
	if rng.randf() < BIG_CHEST_CHANCE:
		return "large"
	return "normal"


static func make_chest(pos: Vector2, kind: String, chest_type := "normal",
		items: Array = []) -> Dictionary:
	var c := {
		"pos": Maps.wrap_pos(pos),
		"kind": kind,
		"chest_type": chest_type,
		"open": false,
		"vy": 0.0,
		"vx": 0.0,
		"delay": 0,
	}
	if chest_type == "auto_open":
		c["auto_timer"] = AUTO_OPEN_TICKS
	elif chest_type == "bottomless":
		c["rearm"] = 0
	if not items.is_empty():
		c["items"] = items.duplicate()
	return c


# --- Equipment Grant ------------------------------------------------------------

static func give_equipment(f: Dictionary, kind: String) -> bool:
	match kind:
		"shield":
			if f.get("shield", false):
				return false
			f["shield"] = true
			return true
		"wings":
			if f.get("wings", false):
				return false
			f["wings"] = true
			return true
		"speed_boots":
			if f.get("speed_boots", false):
				return false
			f["speed_boots"] = true
			return true
		"mirror":
			if f.get("mirror", false):
				return false
			f["mirror"] = true
			f["cloak_alpha"] = MIRROR_BASE_ALPHA
			return true
		"gem":
			f["score"] = f.get("score", 0) + 1
			return true
	return false


# --- Rift Orbs Activation & Stepping -------------------------------------------

static func activate_orb(state: Dictionary, events: Array, rng: RandomNumberGenerator,
		kind: String, actor: int, pos: Vector2) -> void:
	if not state.has("orbs"):
		state["orbs"] = fresh_orbs()
	var orbs: Dictionary = state.orbs
	events.append({"type": "orb", "actor": actor, "pos": pos, "kind": kind})
	match kind:
		"time_orb":
			orbs.time = maxf(orbs.time, rng.randf_range(TIME_ORB_MIN, TIME_ORB_MAX))
			orbs.time_rate = TIME_ORB_RATE
		"dark_orb":
			orbs.dark = maxf(orbs.dark, rng.randf_range(DARK_ORB_MIN, DARK_ORB_MAX))
		"lava_orb":
			orbs.lava = LAVA_HOLD
			orbs.lava_phase = "rise"
			orbs.lava_owner = actor
			if orbs.lava_y >= Maps.HEIGHT:
				orbs.lava_y = Maps.HEIGHT
		"space_orb":
			orbs.space = maxf(orbs.space, SPACE_DURATION)
			var dirs := [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]
			orbs.space_dir = dirs[rng.randi_range(0, dirs.size() - 1)]
		"chaos_orb":
			orbs.chaos = true
			activate_orb(state, events, rng, "time_orb", actor, pos)
			activate_orb(state, events, rng, "dark_orb", actor, pos)
			activate_orb(state, events, rng, "lava_orb", actor, pos)
			activate_orb(state, events, rng, "space_orb", actor, pos)


static func step_orbs(state: Dictionary, events: Array, grid: Maps, combat: Object,
		curtain_reach: float) -> void:
	if not state.has("orbs"):
		return
	var orbs: Dictionary = state.orbs
	# 1. Time Orb
	if orbs.time > 0.0:
		orbs.time = maxf(0.0, orbs.time - R.DT)
		orbs.time_rate = TIME_ORB_RATE if orbs.time > 0.0 else 1.0
	else:
		orbs.time_rate = 1.0
	# 2. Dark Orb
	if orbs.dark > 0.0:
		orbs.dark = maxf(0.0, orbs.dark - R.DT)
	# 3. Lava Orb
	if orbs.lava_phase != "idle":
		match orbs.lava_phase:
			"rise":
				orbs.lava_y = maxf(LAVA_PEAK_Y, orbs.lava_y - LAVA_SPEED * R.DT)
				if orbs.lava_y <= LAVA_PEAK_Y:
					orbs.lava_phase = "hold"
					orbs.lava = LAVA_HOLD
			"hold":
				orbs.lava = maxf(0.0, orbs.lava - R.DT)
				if orbs.lava <= 0.0:
					orbs.lava_phase = "recede"
			"recede":
				orbs.lava_y = minf(Maps.HEIGHT, orbs.lava_y + LAVA_SPEED * R.DT)
				if orbs.lava_y >= Maps.HEIGHT:
					orbs.lava_phase = "idle"
					orbs.lava_owner = -1
		if orbs.lava_phase != "idle":
			_apply_lava(state, events, grid, combat, orbs.lava_y, orbs.lava_owner)
	# 4. Space Orb (continuous toroidal wrap scroll)
	if orbs.space > 0.0:
		orbs.space = maxf(0.0, orbs.space - R.DT)
		orbs.space_speed = minf(SPACE_SCROLL_SPEED, orbs.space_speed + SPACE_SCROLL_ACCEL * R.DT)
		var dir: Vector2 = orbs.space_dir
		if dir.is_zero_approx():
			dir = Vector2.RIGHT
		var shift: Vector2 = dir * orbs.space_speed * R.DT
		orbs.space_offset = Maps.wrap_pos(orbs.space_offset + shift)
		_apply_space_scroll(state, grid, shift, curtain_reach, combat.gimmicks if combat != null else null)
	elif orbs.space_speed > 0.0:
		orbs.space_speed = maxf(0.0, orbs.space_speed - SPACE_SCROLL_ACCEL * 2.0 * R.DT)
	if orbs.time <= 0.0 and orbs.dark <= 0.0 and orbs.lava_phase == "idle" and orbs.space <= 0.0:
		orbs.chaos = false


static func _apply_lava(state: Dictionary, events: Array, grid: Maps, combat: Object,
		lava_y: float, owner: int) -> void:
	# Melt ice/cracks submerged under lava.
	var melted := false
	for i in grid.fragile.size():
		if grid.broken & (1 << i):
			continue
		var cell: Vector2i = grid.fragile[i]
		if (cell.y + 0.5) * Maps.TILE >= lava_y and grid.cells[cell.y * Maps.COLS + cell.x] == Maps.CRACK:
			if grid.shatter(cell):
				melted = true
				events.append({"type": "crack", "actor": -1,
						"pos": (Vector2(cell) + Vector2(0.5, 0.5)) * Maps.TILE})
	if melted:
		state.broken = grid.broken
		state.platforms = grid.blocks
	# Burn submerged brambles.
	var brambles: Array = state.get("brambles", [])
	for i in range(brambles.size() - 1, -1, -1):
		if brambles[i].pos.y + brambles[i].radius >= lava_y:
			brambles.remove_at(i)
	# Burn fighters touching lava (respects invuln and breaks shield with bounce).
	for f: Dictionary in state.fighters:
		if not f.alive:
			continue
		if f.pos.y + f.half.y > lava_y + 4.0:
			if f.invuln >= 0.000001:
				continue
			if f.get("shield", false):
				f.shield = false
				f.invuln = 0.5
				f.vel.y = -620.0
				f.grounded = false
				events.append({"type": "shield_break", "actor": f.id, "pos": f.pos, "kind": "shield"})
			else:
				var killer: int = owner if owner != int(f.id) else -1
				combat._hit(f, killer, "lava")


static func _apply_space_scroll(state: Dictionary, grid: Maps, shift: Vector2,
		curtain_reach: float, gimmicks: Variant = null) -> void:
	# Gently drift airborne fighters and free projectiles with the cosmic tide,
	# never pushing into static/dynamic solid walls or across an active closing curtain.
	var fighter_shift := shift * 0.45
	if curtain_reach > 0.0:
		fighter_shift.x = 0.0
	for f: Dictionary in state.fighters:
		if not f.alive or f.grounded or f.get("imprisoned", false):
			continue
		var next_pos := Maps.wrap_pos(f.pos + fighter_shift)
		if not grid.blocked(next_pos, f.half) and (gimmicks == null or not gimmicks.blocked_dynamic(next_pos, f.half)):
			f.pos = next_pos
	for a: Dictionary in state.arrows:
		if not a.stuck and a.vel != Vector2.ZERO:
			var next_a := Maps.wrap_pos(a.pos + shift * 0.25)
			if not grid.solid(next_a) and (gimmicks == null or not gimmicks.solid_at(next_a)):
				a.pos = next_a


# --- Brambles (Crawling Thorny Vines) ------------------------------------------

static func spawn_brambles(state: Dictionary, events: Array, grid: Maps,
		origin: Vector2, owner: int) -> void:
	if not state.has("brambles"):
		state["brambles"] = []
	var brambles: Array = state.brambles
	var start := Maps.wrap_pos(origin)
	events.append({"type": "bramble", "actor": owner, "pos": start, "kind": "bramble"})
	# BFS along open positions adjacent to solid tiles so vines hug surfaces.
	var queue: Array[Vector2] = [start]
	var placed: Array[Vector2] = [start]
	var dirs := [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN,
			Vector2(1, 1).normalized(), Vector2(-1, 1).normalized(),
			Vector2(1, -1).normalized(), Vector2(-1, -1).normalized()]
	var created := 0
	var idx := 0
	while idx < queue.size() and created < BRAMBLE_MAX_NODES:
		var curr: Vector2 = queue[idx]
		idx += 1
		brambles.append({
			"pos": curr,
			"radius": BRAMBLE_RADIUS,
			"life": BRAMBLE_LIFE,
			"max_life": BRAMBLE_LIFE,
			"owner": owner,
			"delay": float(created) * 0.025,
		})
		created += 1
		for d: Vector2 in dirs:
			if created + (queue.size() - idx) >= BRAMBLE_MAX_NODES:
				break
			var cand := Maps.wrap_pos(curr + d * BRAMBLE_STEP_DIST)
			if grid.solid(cand):
				continue
			if not _near_solid(grid, cand):
				continue
			var too_close := false
			for existing: Vector2 in placed:
				if Maps.delta(existing, cand).length_squared() < (BRAMBLE_STEP_DIST * 0.72) * (BRAMBLE_STEP_DIST * 0.72):
					too_close = true
					break
			if not too_close:
				placed.append(cand)
				queue.append(cand)


static func _near_solid(grid: Maps, p: Vector2) -> bool:
	for offset: Vector2 in [
		Vector2(26, 0), Vector2(-26, 0), Vector2(0, 26), Vector2(0, -26),
		Vector2(22, 22), Vector2(-22, 22), Vector2(22, -22), Vector2(-22, -22),
	]:
		if grid.solid(Maps.wrap_pos(p + offset)):
			return true
	return false


static func clear_brambles_in(state: Dictionary, center: Vector2, radius: float) -> int:
	var brambles: Array = state.get("brambles", [])
	var removed := 0
	var limit := (radius + BRAMBLE_RADIUS) * (radius + BRAMBLE_RADIUS)
	for i in range(brambles.size() - 1, -1, -1):
		if Maps.delta(center, brambles[i].pos).length_squared() <= limit:
			brambles.remove_at(i)
			removed += 1
	return removed


static func step_brambles(state: Dictionary, motion: Array, combat: Object) -> void:
	var brambles: Array = state.get("brambles", [])
	if brambles.is_empty():
		return
	for i in range(brambles.size() - 1, -1, -1):
		var b: Dictionary = brambles[i]
		if b.get("delay", 0.0) > 0.0:
			b.delay = maxf(0.0, b.delay - R.DT)
			continue
		b.life -= R.DT
		if b.life <= 0.0:
			brambles.remove_at(i)
			continue
		var r: float = b.radius
		if state.mode in ["campaign", "dark_world"]:
			for mob: Dictionary in state.monsters:
				if not combat._targetable(mob, b.owner):
					continue
				if Maps.delta(b.pos, mob.pos).length_squared() <= (r + mob.radius) * (r + mob.radius):
					combat._hit(mob, b.owner, "bramble", b)
		else:
			for f: Dictionary in state.fighters:
				if not f.alive:
					continue
				var m: Dictionary = motion[f.id]
				if m.dash > m.get("dash_long", 0):
					continue
				var d := Maps.delta(b.pos, f.pos)
				if absf(d.x) <= f.half.x + r * 0.75 and absf(d.y) <= f.half.y + r * 0.75:
					combat._hit(f, b.owner, "bramble")


# --- Prisms (150×150 px Crystal Prison) ----------------------------------------

static func spawn_prism(state: Dictionary, events: Array, target: Dictionary,
		owner: int, is_monster := false) -> Dictionary:
	if not state.has("prisms"):
		state["prisms"] = []
	# Avoid double-imprisoning the same fighter.
	for existing: Dictionary in state.prisms:
		if existing.prisoner == target.id and existing.get("monster", false) == is_monster:
			existing.life = PRISM_LIFE
			return existing
	var prism := {
		"pos": Maps.wrap_pos(target.pos),
		"size": PRISM_SIZE,
		"life": PRISM_LIFE,
		"max_life": PRISM_LIFE,
		"vuln": PRISM_VULN,
		"prisoner": target.id,
		"owner": owner,
		"monster": is_monster,
		"vel": Vector2.ZERO,
	}
	state.prisms.append(prism)
	if not is_monster:
		target["imprisoned"] = true
		target.vel = Vector2.ZERO
		target.charging = false
	events.append({"type": "prism", "actor": owner, "target": target.id, "pos": prism.pos, "kind": "prism"})
	return prism


static func shatter_prism(state: Dictionary, events: Array, prism: Dictionary,
		breaker: int, combat: Object, kill_prisoner := true) -> void:
	state.prisms.erase(prism)
	var killer: int = breaker if breaker >= 0 else int(prism.owner)
	events.append({"type": "prism_break", "actor": killer, "pos": prism.pos, "kind": "prism"})
	if prism.get("monster", false):
		for mob: Dictionary in state.get("monsters", []):
			if mob.id == prism.prisoner and mob.hp > 0:
				if kill_prisoner:
					combat._hit(mob, killer, "prism")
				break
		return
	var pid: int = prism.prisoner
	if pid >= 0 and pid < state.fighters.size():
		var f: Dictionary = state.fighters[pid]
		f["imprisoned"] = false
		if kill_prisoner and f.alive:
			combat._hit(f, killer, "prism")


static func step_prisms(state: Dictionary, events: Array, grid: Maps,
		motion: Array, combat: Object) -> void:
	var prisms: Array = state.get("prisms", [])
	if prisms.is_empty():
		return
	for i in range(prisms.size() - 1, -1, -1):
		var p: Dictionary = prisms[i]
		p.life -= R.DT
		p.vuln = maxf(0.0, p.vuln - R.DT)
		if not p.get("monster", false):
			var pid: int = p.prisoner
			if pid < 0 or pid >= state.fighters.size() or not state.fighters[pid].alive:
				prisms.remove_at(i)
				continue
			var f: Dictionary = state.fighters[pid]
			f["imprisoned"] = true
			# Allow subtle prism nudge by the prisoner.
			var nudge_x: float = motion[pid].get("prism_move", 0.0)
			if absf(nudge_x) > 0.1:
				var next := Maps.wrap_pos(p.pos + Vector2(signf(nudge_x) * PRISM_NUDGE * R.DT, 0.0))
				if not grid.blocked(next, f.half):
					p.pos = next
			f.pos = p.pos
			f.vel = Vector2.ZERO
			f.charging = false
			if p.life <= 0.0:
				# Natural expiration frees the prisoner alive.
				f["imprisoned"] = false
				f.invuln = maxf(f.invuln, 0.20)
				prisms.remove_at(i)
				events.append({"type": "prism_break", "actor": pid, "pos": p.pos, "kind": "prism"})
		else:
			if p.life <= 0.0:
				prisms.remove_at(i)
				events.append({"type": "prism_break", "actor": p.owner, "pos": p.pos, "kind": "prism"})


static func prism_at(state: Dictionary, point: Vector2, pad := 4.0) -> Dictionary:
	for p: Dictionary in state.get("prisms", []):
		var d := Maps.delta(p.pos, point)
		var half: float = p.size * 0.5 + pad
		if absf(d.x) <= half and absf(d.y) <= half:
			return p
	return {}


# --- ShockCircle (Bolt Catch Electric Ring) ------------------------------------

static func spawn_shock(state: Dictionary, events: Array, center: Vector2,
		owner: int, combat: Object, radius := SHOCK_RADIUS) -> void:
	if not state.has("shocks"):
		state["shocks"] = []
	state.shocks.append({
		"pos": Maps.wrap_pos(center),
		"radius": radius,
		"life": SHOCK_LIFE,
		"max_life": SHOCK_LIFE,
		"owner": owner,
	})
	events.append({"type": "shock", "actor": owner, "pos": center, "kind": "bolt", "radius": radius})
	for target: Dictionary in combat._targets():
		if not combat._targetable(target, owner):
			continue
		if Maps.delta(center, target.pos).length_squared() <= radius * radius:
			combat._hit(target, owner, "shock")
	# Shatter any prism caught inside the ShockCircle.
	for p: Dictionary in state.get("prisms", []).duplicate():
		if Maps.delta(center, p.pos).length_squared() <= (radius + PRISM_HALF) * (radius + PRISM_HALF):
			shatter_prism(state, events, p, owner, combat, true)


static func step_shocks(state: Dictionary) -> void:
	var shocks: Array = state.get("shocks", [])
	for i in range(shocks.size() - 1, -1, -1):
		shocks[i].life -= R.DT
		if shocks[i].life <= 0.0:
			shocks.remove_at(i)


# --- Bomb Trap (Chest Trap 0.67s Fuse) -----------------------------------------

static func spawn_bomb_trap(state: Dictionary, events: Array, pos: Vector2,
		opener: int) -> Dictionary:
	if not state.has("traps"):
		state["traps"] = []
	var trap := {
		"pos": Maps.wrap_pos(pos),
		"fuse": BOMB_TRAP_FUSE,
		"max_fuse": BOMB_TRAP_FUSE,
		"owner": -1,
		"opener": opener,
		"radius": BOMB_TRAP_RADIUS,
		"kind": "bomb_trap",
	}
	state.traps.append(trap)
	events.append({"type": "chest_open", "actor": opener, "pos": pos, "kind": "bomb_trap"})
	return trap


static func step_traps(state: Dictionary, combat: Object) -> void:
	var traps: Array = state.get("traps", [])
	for i in range(traps.size() - 1, -1, -1):
		var t: Dictionary = traps[i]
		t.fuse -= 1
		if t.fuse <= 0:
			traps.remove_at(i)
			combat._blast(t.pos, -1, "bomb_trap", t.radius)
