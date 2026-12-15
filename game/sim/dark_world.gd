extends RefCounted

## Mundo das Fendas (Dark World + Boss Rush):
## - 4 multi-room themed campaigns culminating in unique bosses
## - 5th campaign: Provação dos Chefes (Boss Rush facing all 5 bosses in sequence)
## - 3 difficulties: Normal (0), Hardcore (1), Lendário (2)
## - Co-op TeamReviver over fallen ally corpses with protective ShockCircle
## - Dedicated progress persistence in user://fendas.cfg (separate sections)
const Maps := preload("res://sim/maps.gd")
const R := preload("res://sim/rules.gd")
const Bosses := preload("res://sim/bosses.gd")

const PROGRESS_PATH := "user://fendas.cfg"
const REVIVE_RADIUS := 58.0
const SHOCK_RADIUS := 140.0

enum Difficulty { NORMAL = 0, HARDCORE = 1, LEGENDARY = 2 }

const DIFFICULTY_IDS := ["normal", "hardcore", "legendary"]
const DIFFICULTY_TITLES := {
	"normal": "Normal",
	"hardcore": "Hardcore",
	"legendary": "Lendário",
}

const DIFFICULTY_RULES := {
	0: {
		"id": "normal", "title": "Normal", "extra_lives_base": 2, "extra_lives_per_player": 1,
		"revive_time": 1.0, "cadence_mult": 1.0, "hp_bonus": 0, "modifiers": [],
	},
	1: {
		"id": "hardcore", "title": "Hardcore", "extra_lives_base": 0, "extra_lives_per_player": 0,
		"revive_time": 1.0, "cadence_mult": 0.85, "hp_bonus": 1, "modifiers": ["no_extra_lives"],
	},
	2: {
		"id": "legendary", "title": "Lendário", "extra_lives_base": 0, "extra_lives_per_player": 0,
		"revive_time": 1.35, "cadence_mult": 0.72, "hp_bonus": 1,
		"modifiers": ["no_extra_lives", "armored_escorts", "relentless_bosses", "faster_cadence"],
	},
}

const ORDER := ["caravela", "raizes", "colosso", "cataclismo", "boss_rush"]

## Each campaign has rooms: {name, map, kit, focus, solo, allies, hard, boss}
const CAMPAIGNS := {
	"caravela": {
		"id": "caravela",
		"title": "A Caravela Fantasma",
		"subtitle": "Convés espectral e a armada do Capitão.",
		"boss": "amaranth_captain",
		"boss_rush": false,
		"rooms": [
			{
				"name": "Convés da Bruma", "map": "falls", "kit": "bolt", "focus": Vector2(16, 7),
				"solo": ["bat", "bomb_bat", "archer"], "allies": ["green_wisp", "archer_s", "crow"],
				"hard": ["bomb_archer"], "boss": "",
			},
			{
				"name": "Mastro dos Sentinelas", "map": "totem", "kit": "drill", "focus": Vector2(16, 9),
				"solo": ["archer_s", "crow", "scythe_seer"], "allies": ["bomb_archer_s", "bat", "green_wisp"],
				"hard": ["laser_archer"], "boss": "",
			},
			{
				"name": "Casco Submerso", "map": "rift4", "kit": "shield", "focus": Vector2(16, 8),
				"solo": ["wing_archer", "artificer", "bolt_archer_s"], "allies": ["exploder", "crow", "archer_s"],
				"hard": ["wing_archer_s"], "boss": "",
			},
			{
				"name": "Ponte do Capitão", "map": "falls", "kit": "drill", "focus": Vector2(16, 6),
				"solo": ["amaranth_captain"], "allies": ["green_wisp", "archer", "bat"],
				"hard": ["archer_s"], "boss": "amaranth_captain",
			},
		],
	},
	"raizes": {
		"id": "raizes",
		"title": "Bosque das Raízes",
		"subtitle": "Selva viva tomada por limos, harpias e a Hidra.",
		"boss": "root_hydra",
		"boss_rush": false,
		"rooms": [
			{
				"name": "Charco dos Limos", "map": "roots", "kit": "bomb", "focus": Vector2(16, 10),
				"solo": ["slime", "red_slime", "blue_slime"], "allies": ["worm", "slime", "bat"],
				"hard": ["red_slime"], "boss": "",
			},
			{
				"name": "Copa das Harpias", "map": "canopy", "kit": "bolt", "focus": Vector2(16, 5),
				"solo": ["birdman", "scythe_seer", "mimic"], "allies": ["crow", "blue_slime", "birdman"],
				"hard": ["dark_birdman"], "boss": "",
			},
			{
				"name": "Coração Espinhoso", "map": "rift3", "kit": "shield", "focus": Vector2(14, 6),
				"solo": ["dark_birdman", "worm", "crystal", "jester"], "allies": ["blue_crystal", "red_slime", "birdman"],
				"hard": ["scythe_seer"], "boss": "",
			},
			{
				"name": "Covil da Hidra", "map": "roots", "kit": "bomb", "focus": Vector2(16, 8),
				"solo": ["root_hydra"], "allies": ["slime", "worm", "bat"],
				"hard": ["red_slime"], "boss": "root_hydra",
			},
		],
	},
	"colosso": {
		"id": "colosso",
		"title": "Fortaleza do Colosso",
		"subtitle": "Minas gélidas de crânios, escavadores e punhos de pedra.",
		"boss": "stone_colossus",
		"boss_rush": false,
		"rooms": [
			{
				"name": "Túneis de Escavação", "map": "ice_mine", "kit": "drill", "focus": Vector2(16, 9),
				"solo": ["ram", "mole", "drill_archer"], "allies": ["skull", "ram", "drill_archer_s"],
				"hard": ["skull"], "boss": "",
			},
			{
				"name": "Forja Congelada", "map": "ice_cave", "kit": "bomb", "focus": Vector2(16, 8),
				"solo": ["skull", "fire_elemental", "laser_archer_s"], "allies": ["super_bomb_bat", "mole", "bolt_crystal"],
				"hard": ["fire_elemental"], "boss": "",
			},
			{
				"name": "Muralha do Titã", "map": "ice_wall", "kit": "shield", "focus": Vector2(16, 7),
				"solo": ["mole", "exploder", "bolt_crystal", "boss_archer"], "allies": ["dark_birdman", "skull", "laser_archer"],
				"hard": ["exploder"], "boss": "",
			},
			{
				"name": "Trono do Colosso", "map": "ice_hall", "kit": "bolt", "focus": Vector2(16, 6),
				"solo": ["stone_colossus"], "allies": ["skull", "ram", "bat"],
				"hard": ["fire_elemental"], "boss": "stone_colossus",
			},
		],
	},
	"cataclismo": {
		"id": "cataclismo",
		"title": "Núcleo do Cataclismo",
		"subtitle": "A fenda suprema onde o tempo e o espaço colapsam.",
		"boss": "cataclysm_core",
		"boss_rush": false,
		"rooms": [
			{
				"name": "Capela Prismática", "map": "ice_chapel", "kit": "bolt", "focus": Vector2(16, 7),
				"solo": ["fire_elemental", "green_elemental", "prism_crystal", "trigger_archer"],
				"allies": ["prism_archer", "green_wisp", "bolt_crystal"],
				"hard": ["prism_crystal"], "boss": "",
			},
			{
				"name": "Noite dos Artífices", "map": "ice_night", "kit": "bomb", "focus": Vector2(16, 9),
				"solo": ["artificer", "prism_archer", "mimic", "player_ghost"],
				"allies": ["super_bomb_bat", "artificer", "jester"],
				"hard": ["player_ghost"], "boss": "",
			},
			{
				"name": "Tempestade Final", "map": "rift5", "kit": "shield", "focus": Vector2(16, 8),
				"solo": ["exploder", "boss_seer", "boss_wing_archer", "skull"],
				"allies": ["mole", "dark_birdman", "artificer"],
				"hard": ["boss_wing_archer"], "boss": "",
			},
			{
				"name": "Câmara do Cataclismo", "map": "ice_storm", "kit": "shield", "focus": Vector2(16, 6),
				"solo": ["cataclysm_core"], "allies": ["fire_elemental", "green_wisp", "crystal"],
				"hard": ["green_elemental"], "boss": "cataclysm_core",
			},
		],
	},
	"boss_rush": {
		"id": "boss_rush",
		"title": "Provação dos Chefes",
		"subtitle": "Boss Rush consecutivo contra todos os 5 chefes das Fendas!",
		"boss": "cataclysm_core",
		"boss_rush": true,
		"rooms": [
			{
				"name": "I · Rei Ceifador", "map": "ice_chapel", "kit": "bolt", "focus": Vector2(16, 6),
				"solo": ["king_reaper"], "allies": ["seer", "archer", "wisp"],
				"hard": ["boss_seer"], "boss": "king_reaper",
			},
			{
				"name": "II · Capitão Espectral", "map": "falls", "kit": "drill", "focus": Vector2(16, 6),
				"solo": ["amaranth_captain"], "allies": ["green_wisp", "archer_s", "bat"],
				"hard": ["crow"], "boss": "amaranth_captain",
			},
			{
				"name": "III · Hidra das Raízes", "map": "roots", "kit": "bomb", "focus": Vector2(16, 7),
				"solo": ["root_hydra"], "allies": ["slime", "worm", "red_slime"],
				"hard": ["blue_slime"], "boss": "root_hydra",
			},
			{
				"name": "IV · Colosso de Pedra", "map": "ice_hall", "kit": "shield", "focus": Vector2(16, 6),
				"solo": ["stone_colossus"], "allies": ["skull", "ram", "mole"],
				"hard": ["fire_elemental"], "boss": "stone_colossus",
			},
			{
				"name": "V · Núcleo do Cataclismo", "map": "ice_storm", "kit": "shield", "focus": Vector2(16, 6),
				"solo": ["cataclysm_core"], "allies": ["fire_elemental", "green_elemental", "prism_crystal"],
				"hard": ["player_ghost"], "boss": "cataclysm_core",
			},
		],
	},
}


static func difficulty_from_config(config: Dictionary) -> int:
	if config.has("difficulty_tier"):
		return clampi(int(config.difficulty_tier), 0, 2)
	var diff_str: String = String(config.get("difficulty", "")).to_lower()
	match diff_str:
		"legendary", "lendario", "lendário":
			return Difficulty.LEGENDARY
		"hardcore", "hard":
			return Difficulty.HARDCORE
		"normal":
			if bool(config.get("hardcore", false)):
				return Difficulty.HARDCORE
			return Difficulty.NORMAL
	return Difficulty.HARDCORE if bool(config.get("hardcore", false)) else Difficulty.NORMAL


static func rules_for(difficulty: int) -> Dictionary:
	return DIFFICULTY_RULES[clampi(difficulty, 0, 2)]


static func starting_lives(difficulty: int, players: int) -> int:
	var r: Dictionary = rules_for(difficulty)
	return int(r.extra_lives_base) + int(r.extra_lives_per_player) * maxi(1, players)


static func get_campaign(id: String) -> Dictionary:
	return CAMPAIGNS[id] if CAMPAIGNS.has(id) else CAMPAIGNS.caravela


## Co-op TeamReviver: standing over a fallen teammate's corpse fills a ring for
## 1.0s (1.35s on Legendary), reviving them in place with a protective ShockCircle!
static func step_reviver(state: Dictionary, grid: Maps, runtime: Array, events: Array, difficulty: int) -> void:
	if not state.has("revivers"):
		state.revivers = []
	var fighters: Array = state.get("fighters", [])
	var duration: float = float(rules_for(difficulty).revive_time)
	# Sync reviver entries with downed fighters who are not on auto-respawn timer.
	var by_id := {}
	for rev: Dictionary in state.revivers:
		by_id[int(rev.target)] = rev
	var updated: Array = []
	for f: Dictionary in fighters:
		if f.alive or float(f.get("respawn", 0.0)) > 0.0:
			continue
		var rev: Dictionary = by_id.get(f.id, {
			"target": f.id, "pos": f.pos, "progress": 0.0, "duration": duration, "helper": -1,
		})
		rev.pos = f.pos
		rev.duration = duration
		var helper_id := -1
		for ally: Dictionary in fighters:
			if not ally.alive or ally.id == f.id:
				continue
			if Maps.delta(ally.pos, f.pos).length_squared() <= REVIVE_RADIUS * REVIVE_RADIUS \
					and grid.clear_line(ally.pos, f.pos):
				helper_id = ally.id
				break
		rev.helper = helper_id
		if helper_id >= 0:
			rev.progress = minf(1.0, float(rev.progress) + R.DT / duration)
		else:
			rev.progress = maxf(0.0, float(rev.progress) - R.DT * 0.45)
		if float(rev.progress) >= 1.0:
			_complete_revive(state, f, helper_id, runtime, events)
		else:
			updated.append(rev)
	state.revivers = updated


static func _complete_revive(state: Dictionary, f: Dictionary, helper_id: int, runtime: Array, events: Array) -> void:
	f.alive = true
	f.action = "idle"
	f.vel = Vector2.ZERO
	f.invuln = 1.5
	f.respawn = 0.0
	f.anim = 0.0
	f.charging = false
	if f.ammo.size() < 3:
		while f.ammo.size() < 3:
			f.ammo.append("normal")
	if f.id < runtime.size() and runtime[f.id] is Dictionary:
		runtime[f.id].respawn = 0
		runtime[f.id].dash = 0
	events.append({"type": "revive", "actor": helper_id, "target": f.id, "pos": f.pos, "radius": SHOCK_RADIUS})
	# Protective ShockCircle clears hostile projectiles & pushes nearby monsters back!
	var hazards: Array = state.get("hazards", [])
	for i in range(hazards.size() - 1, -1, -1):
		if Maps.delta(f.pos, hazards[i].pos).length_squared() <= SHOCK_RADIUS * SHOCK_RADIUS:
			hazards.remove_at(i)
	for m: Dictionary in state.get("monsters", []):
		if Bosses.is_boss(m.kind):
			continue
		var d := Maps.delta(f.pos, m.pos)
		if d.length_squared() <= SHOCK_RADIUS * SHOCK_RADIUS:
			var push_dir := d.normalized() if d.length_squared() > 1.0 else Vector2.UP
			m.vel = push_dir * 240.0
			if m.state in ["windup", "charge", "swoop"]:
				m.state = "stun"
				m.warn = 0.0
				m.timer = 0.65


## Dedicated persistence in user://fendas.cfg under separate sections
## ([dark_world], [gauntlets], [fendas_estendidas]) without disturbing [stages].
static func save_progress(section: String, entry_id: String, difficulty: int, cleared: bool,
		meta := {}, path := PROGRESS_PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.load(path)
	var dif_key: String = DIFFICULTY_IDS[clampi(difficulty, 0, 2)]
	var key := "%s_%s" % [entry_id, dif_key]
	var prev: Dictionary = cfg.get_value(section, key, {}) if cfg.has_section_key(section, key) else {}
	var record := {
		"cleared": bool(prev.get("cleared", false)) or cleared,
		"best_ticks": mini(int(prev.get("best_ticks", 999999999)), int(meta.get("ticks", 999999999))) if cleared else int(prev.get("best_ticks", 0)),
		"best_kills": maxi(int(prev.get("best_kills", 0)), int(meta.get("kills", 0))),
		"runs": int(prev.get("runs", 0)) + 1,
		"difficulty": dif_key,
	}
	cfg.set_value(section, key, record)
	return cfg.save(path)


static func load_progress(path := PROGRESS_PATH) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return {"dark_world": {}, "gauntlets": {}, "fendas_estendidas": {}}
	var out := {"dark_world": {}, "gauntlets": {}, "fendas_estendidas": {}}
	for section: String in out.keys():
		if cfg.has_section(section):
			for k: String in cfg.get_section_keys(section):
				out[section][k] = cfg.get_value(section, k)
	return out
