extends RefCounted

## Campaign director for The Last Arrow:
## - Classic 5 Fendas ("As Cinco Fendas", stages 1..5 preserved 100% intact)
## - Full 12 Fendas (stages 1..12 covering all 13 enemy families + King Reaper)
## - 2 Survival Gauntlets (Horda das Sombras & Horda dos Arqueiros)
## - Mundo das Fendas (Dark World: 4 boss campaigns + Boss Rush of all 5 bosses)
## - 3 Difficulties (Normal, Hardcore, Lendário) + co-op TeamReviver
const Maps := preload("res://sim/maps.gd")
const R := preload("res://sim/rules.gd")
const Swarm := preload("res://sim/swarm.gd")
const Bosses := preload("res://sim/bosses.gd")
const DarkWorld := preload("res://sim/dark_world.gd")

## Original 5 Fendas (preserved intact for menu & legacy tests).
const NAMES := {"rift1":"Ponte da Fenda", "rift2":"Portões Gêmeos", "rift3":"Escada das Copas",
		"rift4":"Véu das Águas", "rift5":"Coroa de Geada"}
const THEMES := {"rift1":"moss", "rift2":"totem", "rift3":"canopy", "rift4":"falls", "rift5":"ice"}
const ENCOUNTERS := [
	# Bridge: a shooting lane, a pincer below the bridge, a first charge.
	[["ww", "www", "w", Vector2(16, 6), "bomb"],
	 ["www", "www", "w", Vector2(16, 10), "drill"],
	 ["rw", "wwr", "w", Vector2(16, 6), "shield"]],
	# Gates: bait the rams into the jambs, then open a line to the seer.
	[["rr", "wrw", "w", Vector2(16, 12), "drill"],
	 ["sww", "www", "w", Vector2(16, 4), "bolt"],
	 ["rsw", "wwr", "r", Vector2(16, 10), "bomb"]],
	# Canopy: cover the climb, rush down the trunk, snipe from the crown.
	[["sww", "wsw", "s", Vector2(21, 3), "bolt"],
	 ["wrww", "wrw", "w", Vector2(10, 12), "bomb"],
	 ["rsws", "wwr", "w", Vector2(14, 5), "drill"]],
	# Falls: cross the open centre, split the flanks, break the siege.
	[["rwrw", "wrw", "w", Vector2(16, 7), "shield"],
	 ["swrw", "wsw", "s", Vector2(6, 8), "drill"],
	 ["rswrs", "wrw", "w", Vector2(26, 8), "bolt"]],
	# Ice: long crossing shots, joust on the ice, then a clean boss read.
	[["swwsw", "wsw", "r", Vector2(16, 6), "bolt"],
	 ["rwrws", "wrw", "w", Vector2(16, 14), "bomb"],
	 ["q", "www", "w", Vector2(16, 8), "shield"]],
]
const TYPES := {"w":"wisp", "r":"ram", "s":"seer", "q":"queen"}

## 7 New progressive Fendas (stages 6..12 -> 12 total Fendas!).
const EXTENDED_STAGES := [
	{
		"id": "rift6", "name": "Pântano dos Limos", "map": "roots", "theme": "roots",
		"waves": [
			{"solo": ["slime", "slime", "bat"], "allies": ["red_slime", "bat", "slime"], "hard": ["bomb_bat"], "focus": Vector2(16, 10), "kit": "bomb"},
			{"solo": ["red_slime", "blue_slime", "bomb_bat"], "allies": ["slime", "worm", "bat"], "hard": ["blue_slime"], "focus": Vector2(16, 8), "kit": "bolt"},
			{"solo": ["worm", "red_slime", "blue_slime", "bomb_bat"], "allies": ["worm", "bat", "red_slime"], "hard": ["worm"], "focus": Vector2(16, 9), "kit": "shield"},
		],
	},
	{
		"id": "rift7", "name": "Cripta dos Sentinelas", "map": "totem", "theme": "totem",
		"waves": [
			{"solo": ["archer", "archer", "green_wisp"], "allies": ["crow", "archer", "green_wisp"], "hard": ["archer_s"], "focus": Vector2(16, 9), "kit": "drill"},
			{"solo": ["archer_s", "bomb_archer", "mimic"], "allies": ["archer", "crow", "bomb_archer"], "hard": ["bomb_archer_s"], "focus": Vector2(16, 7), "kit": "bolt"},
			{"solo": ["archer_s", "bomb_archer_s", "crow", "mimic"], "allies": ["green_wisp", "archer_s", "crow"], "hard": ["jester"], "focus": Vector2(16, 11), "kit": "shield"},
		],
	},
	{
		"id": "rift8", "name": "Salão dos Cristais", "map": "ice_hall", "theme": "ice",
		"waves": [
			{"solo": ["crystal", "blue_crystal", "archer"], "allies": ["crystal", "green_wisp", "blue_crystal"], "hard": ["bolt_crystal"], "focus": Vector2(16, 6), "kit": "shield"},
			{"solo": ["bolt_crystal", "laser_archer", "bolt_archer"], "allies": ["crystal", "laser_archer_s", "bolt_crystal"], "hard": ["prism_crystal"], "focus": Vector2(16, 10), "kit": "drill"},
			{"solo": ["prism_crystal", "bolt_crystal", "laser_archer_s", "bolt_archer_s"], "allies": ["blue_crystal", "crystal", "laser_archer"], "hard": ["prism_archer"], "focus": Vector2(16, 8), "kit": "bomb"},
		],
	},
	{
		"id": "rift9", "name": "Forja das Caveiras", "map": "ice_mine", "theme": "ice",
		"waves": [
			{"solo": ["skull", "fire_elemental", "ram"], "allies": ["drill_archer", "skull", "fire_elemental"], "hard": ["super_bomb_bat"], "focus": Vector2(16, 9), "kit": "drill"},
			{"solo": ["mole", "drill_archer", "super_bomb_bat"], "allies": ["fire_elemental", "skull", "drill_archer_s"], "hard": ["mole"], "focus": Vector2(16, 11), "kit": "bomb"},
			{"solo": ["mole", "skull", "fire_elemental", "drill_archer_s"], "allies": ["super_bomb_bat", "skull", "fire_elemental"], "hard": ["green_elemental"], "focus": Vector2(16, 8), "kit": "shield"},
		],
	},
	{
		"id": "rift10", "name": "Ninho das Harpias", "map": "canopy", "theme": "canopy",
		"waves": [
			{"solo": ["birdman", "wing_archer", "crow"], "allies": ["birdman", "scythe_seer", "wing_archer"], "hard": ["wing_archer_s"], "focus": Vector2(16, 5), "kit": "bolt"},
			{"solo": ["dark_birdman", "scythe_seer", "wing_archer_s"], "allies": ["birdman", "jester", "wing_archer"], "hard": ["dark_birdman"], "focus": Vector2(12, 8), "kit": "bomb"},
			{"solo": ["dark_birdman", "birdman", "scythe_seer", "jester"], "allies": ["wing_archer_s", "crow", "scythe_seer"], "hard": ["boss_wing_archer"], "focus": Vector2(18, 6), "kit": "shield"},
		],
	},
	{
		"id": "rift11", "name": "Oficina Arcana", "map": "ice_chapel", "theme": "ice",
		"waves": [
			{"solo": ["artificer", "trigger_archer", "green_elemental"], "allies": ["artificer", "prism_archer", "green_wisp"], "hard": ["exploder"], "focus": Vector2(16, 8), "kit": "bolt"},
			{"solo": ["exploder", "prism_archer", "player_ghost"], "allies": ["artificer", "trigger_archer", "exploder"], "hard": ["player_ghost"], "focus": Vector2(16, 10), "kit": "bomb"},
			{"solo": ["artificer", "exploder", "trigger_archer", "prism_archer", "player_ghost"], "allies": ["green_elemental", "artificer", "exploder"], "hard": ["boss_seer"], "focus": Vector2(16, 7), "kit": "shield"},
		],
	},
	{
		"id": "rift12", "name": "Ascensão do Ceifador", "map": "ice_storm", "theme": "ice",
		"waves": [
			{"solo": ["boss_seer", "boss_archer", "dark_birdman"], "allies": ["exploder", "skull", "mole"], "hard": ["boss_wing_archer"], "focus": Vector2(16, 7), "kit": "bolt"},
			{"solo": ["boss_wing_archer", "exploder", "artificer", "mole"], "allies": ["boss_seer", "boss_archer", "player_ghost"], "hard": ["exploder"], "focus": Vector2(16, 9), "kit": "bomb"},
			{"solo": ["king_reaper"], "allies": ["boss_seer", "boss_archer", "green_wisp"], "hard": ["boss_wing_archer"], "focus": Vector2(16, 6), "kit": "shield"},
		],
	},
]

const TOTAL_STAGES := 12

## 2 Survival Gauntlets (Horda das Sombras & Horda dos Arqueiros).
const GAUNTLETS := {
	"shadow_horde": {
		"id": "shadow_horde",
		"name": "Horda das Sombras",
		"subtitle": "Gauntlet de monstros das Fendas em 6 ondas implacáveis.",
		"map": "roots",
		"waves": [
			{"solo": ["slime", "bat", "wisp"], "allies": ["red_slime", "bat", "green_wisp"], "hard": ["bomb_bat"], "focus": Vector2(16, 9), "kit": "bomb"},
			{"solo": ["red_slime", "blue_slime", "bomb_bat", "ram"], "allies": ["worm", "crow", "wisp"], "hard": ["fire_elemental"], "focus": Vector2(16, 7), "kit": "bolt"},
			{"solo": ["worm", "birdman", "crystal", "scythe_seer"], "allies": ["blue_crystal", "bat", "ram"], "hard": ["skull"], "focus": Vector2(16, 10), "kit": "drill"},
			{"solo": ["skull", "mole", "super_bomb_bat", "bolt_crystal"], "allies": ["dark_birdman", "fire_elemental", "worm"], "hard": ["artificer"], "focus": Vector2(16, 8), "kit": "shield"},
			{"solo": ["artificer", "exploder", "dark_birdman", "prism_crystal"], "allies": ["mole", "skull", "green_elemental"], "hard": ["exploder"], "focus": Vector2(16, 9), "kit": "bomb"},
			{"solo": ["exploder", "mole", "artificer", "skull", "player_ghost"], "allies": ["dark_birdman", "super_bomb_bat", "boss_seer"], "hard": ["player_ghost"], "focus": Vector2(16, 7), "kit": "shield"},
		],
	},
	"archer_horde": {
		"id": "archer_horde",
		"name": "Horda dos Arqueiros",
		"subtitle": "Gauntlet contra todas as ordens de Sentinelas Espectrais.",
		"map": "totem",
		"waves": [
			{"solo": ["archer", "archer", "archer_s"], "allies": ["archer", "wing_archer", "archer_s"], "hard": ["bomb_archer"], "focus": Vector2(16, 9), "kit": "shield"},
			{"solo": ["bomb_archer", "laser_archer", "mimic"], "allies": ["bomb_archer_s", "archer_s", "crow"], "hard": ["laser_archer_s"], "focus": Vector2(16, 8), "kit": "drill"},
			{"solo": ["drill_archer", "bolt_archer", "wing_archer"], "allies": ["drill_archer_s", "bolt_archer_s", "wing_archer_s"], "hard": ["jester"], "focus": Vector2(16, 6), "kit": "bolt"},
			{"solo": ["trigger_archer", "prism_archer", "wing_archer_s", "jester"], "allies": ["laser_archer_s", "bomb_archer_s", "mimic"], "hard": ["boss_archer"], "focus": Vector2(16, 10), "kit": "bomb"},
			{"solo": ["boss_archer", "bolt_archer_s", "drill_archer_s", "mimic"], "allies": ["trigger_archer", "prism_archer", "wing_archer_s"], "hard": ["boss_wing_archer"], "focus": Vector2(16, 7), "kit": "shield"},
			{"solo": ["boss_archer", "boss_wing_archer", "jester", "player_ghost", "laser_archer_s"], "allies": ["bolt_archer_s", "prism_archer", "trigger_archer"], "hard": ["player_ghost"], "focus": Vector2(16, 8), "kit": "bolt"},
		],
	},
}

var state: Dictionary
var grid: Maps
var swarm: Swarm
var events_ref: Array
var campaign_kind := "classic"  # "classic" (1..5), "extended" (1..12), "gauntlet", "dark_world"
var difficulty_tier := 0
var gauntlet_id := ""
var dark_world_id := ""
var reviver_enabled := false


static func stage_name_for(index: int) -> String:
	if index >= 1 and index <= 5:
		return NAMES["rift%d" % index]
	if index >= 6 and index <= TOTAL_STAGES:
		return String(EXTENDED_STAGES[index - 6].name)
	return NAMES.rift1


static func stage_map_for(index: int) -> String:
	if index >= 1 and index <= 5:
		return "rift%d" % index
	if index >= 6 and index <= TOTAL_STAGES:
		return String(EXTENDED_STAGES[index - 6].map)
	return "rift1"


func _init(view: Dictionary, map: Maps, events: Array, config: Dictionary) -> void:
	state = view
	grid = map
	events_ref = events
	difficulty_tier = DarkWorld.difficulty_from_config(config)
	var hard := difficulty_tier >= 1
	if String(config.get("mode", "")) == "dark_world" or config.has("dark_world"):
		campaign_kind = "dark_world"
		dark_world_id = String(config.get("dark_world", "caravela"))
		if not DarkWorld.CAMPAIGNS.has(dark_world_id):
			dark_world_id = "caravela"
		reviver_enabled = true
	elif config.has("gauntlet") and GAUNTLETS.has(String(config.get("gauntlet", ""))):
		campaign_kind = "gauntlet"
		gauntlet_id = String(config.gauntlet)
		reviver_enabled = bool(config.get("reviver", true))
	elif bool(config.get("full_campaign", false)) or int(config.get("stage", 1)) > 5:
		campaign_kind = "extended"
		reviver_enabled = bool(config.get("reviver", false))
	else:
		campaign_kind = "classic"
		reviver_enabled = bool(config.get("reviver", false))

	state.merge({
		"hardcore": hard,
		"difficulty_tier": difficulty_tier,
		"difficulty_name": DarkWorld.DIFFICULTY_TITLES[DarkWorld.DIFFICULTY_IDS[difficulty_tier]],
		"campaign_kind": campaign_kind,
		"dark_world": dark_world_id,
		"gauntlet": gauntlet_id,
		"stage_count": stage_count(),
		"wave": 0, "waves": stage_waves(),
		"monsters": [], "hazards": [], "revivers": [],
		"cleared": false, "lives": 0, "stage_name": "",
	})
	var max_stage := stage_count()
	var start_stage := clampi(int(config.get("stage", 1)), 1, max_stage)
	state.round = start_stage - 1
	swarm = Swarm.new(state, grid, events, hard, difficulty_tier)


func stage_count() -> int:
	match campaign_kind:
		"dark_world":
			return DarkWorld.get_campaign(dark_world_id).rooms.size()
		"gauntlet":
			return 1
		"extended":
			return TOTAL_STAGES
		_:
			return ENCOUNTERS.size()


func stage_waves() -> int:
	match campaign_kind:
		"dark_world":
			return 1
		"gauntlet":
			return GAUNTLETS[gauntlet_id].waves.size()
		_:
			return 3


func is_final_stage() -> bool:
	return state.round >= stage_count()


func stage() -> void:
	state.wave = 0
	state.waves = stage_waves()
	state.revivers = []
	match campaign_kind:
		"dark_world":
			var camp := DarkWorld.get_campaign(dark_world_id)
			var room: Dictionary = camp.rooms[clampi(state.round - 1, 0, camp.rooms.size() - 1)]
			state.map = String(room.map)
			state.stage_name = "%s · %s" % [camp.title, room.name]
		"gauntlet":
			var g: Dictionary = GAUNTLETS[gauntlet_id]
			state.map = String(g.map)
			state.stage_name = String(g.name)
		_:
			state.map = stage_map_for(state.round)
			state.stage_name = stage_name_for(state.round)
	state.lives = DarkWorld.starting_lives(difficulty_tier, state.fighters.size())


func wave() -> void:
	state.wave += 1
	state.hazards.clear()
	state.revivers = []
	if campaign_kind in ["classic", "extended"] and state.round <= 5:
		_classic_wave()
	else:
		_structured_wave(_current_wave_spec())


func _current_wave_spec() -> Dictionary:
	match campaign_kind:
		"dark_world":
			var camp := DarkWorld.get_campaign(dark_world_id)
			return camp.rooms[clampi(state.round - 1, 0, camp.rooms.size() - 1)]
		"gauntlet":
			var g: Dictionary = GAUNTLETS[gauntlet_id]
			return g.waves[clampi(state.wave - 1, 0, g.waves.size() - 1)]
		_:
			var st: Dictionary = EXTENDED_STAGES[clampi(state.round - 6, 0, EXTENDED_STAGES.size() - 1)]
			return st.waves[clampi(state.wave - 1, 0, st.waves.size() - 1)]


## Preserved 100% verbatim for stages 1..5 so classic tests & encounters stay identical.
func _classic_wave() -> void:
	var plan: Array = ENCOUNTERS[state.round - 1][state.wave - 1]
	var allies: int = state.fighters.size() - 1
	var roster: String = plan[0] + plan[1].left(allies)
	if state.hardcore:
		roster += plan[2]
	var assigned := {}
	var pairs: bool = allies >= 1 and state.round > 1 and roster[0] != "q"
	var beat := 1.725 if state.hardcore else 1.875
	if state.round == 1 and state.wave == 1:
		beat += 0.45
	elif pairs:
		beat = 1.35 if state.hardcore else 1.48
	for code in roster:
		var hp := 2 if code == "r" else 1
		if code == "q":
			hp = 10 + 4 * allies + (4 if state.hardcore else 0) + (4 if difficulty_tier >= 2 else 0)
		elif state.hardcore and code != "w":
			hp += 1
		var index: int = state.monsters.size()
		var rear := pairs and index >= 2
		var focus: Vector2 = plan[3] * Maps.TILE
		if rear:
			focus = Maps.wrap_pos(focus + Vector2(Maps.WIDTH * 0.5, 0))
		var p := _portal(code, focus, assigned)
		swarm.spawn(TYPES[code], p, hp)
		var mob: Dictionary = state.monsters.back()
		mob.cd = beat
		if code != "q":
			mob.spawn = 0.24 if not rear else 1.10 + 0.46 * floori(index / 2.0)
			if state.round == 1 and state.wave == 1 and index > allies:
				mob.spawn = 1.8
		if pairs:
			beat += 0.32 if index % 2 == 0 else 0.60
		else:
			beat += 0.47 if state.hardcore else 0.60


func _structured_wave(spec: Dictionary) -> void:
	var players: int = maxi(1, state.fighters.size())
	var allies: int = players - 1
	var roster: Array[String] = []
	for item in spec.get("solo", []):
		roster.append(String(item))
	var ally_pool: Array = spec.get("allies", [])
	for i in mini(allies, ally_pool.size()):
		roster.append(String(ally_pool[i]))
	if state.hardcore:
		for item in spec.get("hard", []):
			roster.append(String(item))
	if difficulty_tier >= 2 and not roster.is_empty():
		# Legendary modifier: additional armored/aggressive escort!
		var lead := roster[0]
		roster.append("archer_s" if not Bosses.is_boss(lead) else "green_wisp")
	var assigned := {}
	var cadence: float = float(DarkWorld.rules_for(difficulty_tier).cadence_mult)
	var beat := 1.65 * cadence
	var focus_base: Vector2 = Vector2(spec.get("focus", Vector2(16, 8))) * Maps.TILE
	for subtype: String in roster:
		var resolved := Swarm.resolve_subtype(subtype)
		var is_boss := Bosses.is_boss(resolved)
		var hp := 0
		if is_boss:
			hp = Bosses.get_max_health(resolved, difficulty_tier, players)
		else:
			var base_hp: int = int(Swarm.SUBTYPES[resolved].hp)
			hp = base_hp + (1 if state.hardcore and base_hp >= 2 else 0)
		var index: int = state.monsters.size()
		var focus := focus_base if index < 2 else Maps.wrap_pos(focus_base + Vector2(Maps.WIDTH * 0.5, 0.0))
		var code := "q" if is_boss else ("s" if resolved in ["seer", "scythe_seer", "boss_seer", "crystal", "blue_crystal", "bolt_crystal", "prism_crystal"] else "w")
		var p := _portal(code, focus, assigned)
		swarm.spawn(resolved, p, hp)
		var mob: Dictionary = state.monsters.back()
		mob.cd = beat
		if not is_boss and not mob.get("disguised", false):
			mob.spawn = 0.28 if index < 2 else 0.95 + 0.35 * float(index - 2)
		if difficulty_tier >= 2 and not is_boss and mob.kind == "archer" and not mob.shield:
			mob.shield = (index % 2 == 1)
		beat += 0.42 * cadence


func _portal(code: String, focus: Vector2, assigned: Dictionary) -> Vector2:
	var best := Vector2.ZERO
	var score := -INF
	var target := -1
	var boss := code == "q"
	var radius := 46 if boss else 30
	for row in range(2, Maps.ROWS - 1, 2):
		for col in range(1, Maps.COLS, 2):
			var p := Vector2(col, row) * Maps.TILE
			if grid.blocked(p, Vector2.ONE * radius):
				continue
			var nearest := INF
			var hero: Dictionary
			for f: Dictionary in state.fighters:
				var d := Maps.delta(p, f.pos).length()
				if d < nearest:
					nearest = d
					hero = f
			var gap := INF
			for m: Dictionary in state.monsters:
				gap = minf(gap, Maps.delta(p, m.pos).length())
			var value := -absf(nearest - (410 if code == "s" else 335))
			value -= 12.0 * maxf(0, (330 if boss else 245) - nearest)
			value -= 9.0 * maxf(0, 195 - gap)
			value -= Maps.delta(p, focus).length() * (1.5 if boss else 0.45)
			if not boss:
				value -= 350.0 * assigned.get(hero.id, 0)
				if nearest < 440 and grid.clear_line(p, hero.pos):
					value += 290.0 if state.monsters.is_empty() else 95.0
					if state.round == 1 or code == "r":
						value += maxf(0, 170.0 - absf(Maps.delta(p, hero.pos).y))
			if value > score:
				score = value
				best = p
				target = hero.id
	assigned[target] = assigned.get(target, 0) + 1
	return best


func _wave_kit() -> String:
	if campaign_kind in ["classic", "extended"] and state.round <= 5:
		return String(ENCOUNTERS[state.round - 1][state.wave - 1][4])
	return String(_current_wave_spec().get("kit", "bolt"))


func supply(events: Array, opening: bool) -> void:
	var count: int = state.fighters.size()
	var offset: int = (state.wave - 1) % count
	var kit := _wave_kit()
	if opening:
		if state.chests.size() >= 3:
			for c: Dictionary in state.chests:
				if not c.get("open", false):
					state.chests.erase(c)
					break
		_cache(events, kit, state.fighters[offset])
		if count >= 3:
			_cache(events, "bolt" if kit != "bolt" else "bomb", state.fighters[(offset + 2) % count])
		return
	var recipient := {}
	for f: Dictionary in state.fighters:
		if f.alive and (recipient.is_empty() or f.ammo.size() < recipient.ammo.size()):
			recipient = f
	if recipient.is_empty():
		return
	if kit == "shield" or recipient.shield:
		kit = "bomb" if state.broken == 0 else "bolt"
	elif not state.hardcore and state.lives == 0:
		kit = "shield"
	else:
		kit = "drill" if kit == "bolt" else "bolt"
	_cache(events, kit, recipient)


func _cache(events: Array, kit: String, recipient: Dictionary) -> void:
	if state.chests.size() >= 3:
		return
	var best := Vector2.ZERO
	var score := -INF
	for foot: Vector2 in grid.safe_feet:
		var p := foot - Vector2(0, 22)
		var gap := INF
		for f: Dictionary in state.fighters:
			if f.alive:
				gap = minf(gap, Maps.delta(p, f.pos).length())
		for c: Dictionary in state.chests:
			gap = minf(gap, Maps.delta(p, c.pos).length())
		if gap < 100.0:
			continue
		var value := -absf(Maps.delta(recipient.pos, p).length() - 165.0)
		if grid.clear_line(recipient.pos, p):
			value += 180.0
		for m: Dictionary in state.monsters:
			value -= 2.0 * maxf(0, 150.0 - Maps.delta(p, m.pos).length())
		if value > score:
			score = value
			best = p
	if score > -INF:
		state.chests.append({"pos":best, "kind":kit})
		events.append({"type":"chest_spawn", "actor":-1, "pos":best, "kind":kit})


func duration() -> int:
	var has_boss := false
	for m: Dictionary in state.monsters:
		if Bosses.is_boss(m.kind):
			has_boss = true
			break
	var boss: bool = has_boss or (campaign_kind == "classic" and state.round == ENCOUNTERS.size() and state.wave == state.waves)
	return R.HZ * ((90 if boss else 60) if state.hardcore else (120 if boss else 80))


func threats() -> Array[int]:
	swarm._danger.clear()
	swarm._process_death_explosions(state.monsters, state.get("fighters", []))
	var blast_danger: Array[int] = []
	for id: int in swarm._danger:
		blast_danger.append(id)
	for i in range(state.monsters.size() - 1, -1, -1):
		if state.monsters[i].hp <= 0:
			state.monsters.remove_at(i)
	if state.monsters.is_empty():
		state.hazards.clear()
		blast_danger.sort()
		return blast_danger
	var step_danger := swarm.step()
	if not blast_danger.is_empty():
		for id in blast_danger:
			if not (id in step_danger):
				step_danger.append(id)
		step_danger.sort()
	return step_danger


func step_reviver(runtime: Array) -> void:
	if reviver_enabled:
		DarkWorld.step_reviver(state, grid, runtime, events_ref, difficulty_tier)


func can_continue(runtime: Array) -> bool:
	var active := false
	for f: Dictionary in state.fighters:
		if f.alive or f.respawn > 0.0:
			active = true
		elif state.lives > 0:
			state.lives -= 1
			runtime[f.id].respawn = R.RESPAWN
			f.respawn = R.RESPAWN * R.DT
			active = true
	return active


func record_result(cleared: bool, path := DarkWorld.PROGRESS_PATH) -> Error:
	var kills := 0
	for f: Dictionary in state.fighters:
		kills += int(f.get("kills", 0))
	var meta := {"ticks": int(state.get("tick", 0)), "kills": kills}
	match campaign_kind:
		"dark_world":
			return DarkWorld.save_progress("dark_world", dark_world_id, difficulty_tier, cleared, meta, path)
		"gauntlet":
			return DarkWorld.save_progress("gauntlets", gauntlet_id, difficulty_tier, cleared, meta, path)
		"extended":
			return DarkWorld.save_progress("fendas_estendidas", "rift%d" % state.round, difficulty_tier, cleared, meta, path)
		_:
			return OK
