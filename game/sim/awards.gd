extends RefCounted

## Complete MatchStats (62 metrics), KillStats (26 metrics), VersusAwards (72 awards),
## real-time match observer, and persistent Archives store (`user://stats.json`).

const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")

const STATS_FILE := "user://stats.json"
const MAX_HISTORY := 16

## Exact 62 MatchStats fields tracked per archer during every match.
const MATCH_STAT_FIELDS := [
	"Kills", "Deaths", "SelfKills", "TeamKills", "EnvironmentDeaths",
	"Shots", "Hits", "EmptyShots", "ArrowsCaught", "OwnArrowsCaught",
	"ArrowsStolen", "ArrowsPickedUp", "ArrowsClashed", "ArrowsSevered", "LongestShot",
	"FastestKill", "Stomps", "DodgeStomps", "HyperStomps", "HyperArrowKills",
	"HyperDeaths", "HyperSelfKills", "MeleeKills", "UltKills", "EchoKills",
	"ShieldsBroken", "ShieldsLost", "ChestsOpened", "BombsDefused", "BombKills",
	"LaserKills", "MostBouncesLaserKill", "BrambleKills", "DrillKills", "DrillHits",
	"BoltKills", "MostBoltTurns", "TriggerKills", "TriggerMinesWasted", "PrismKills",
	"EnemyInPrismKills", "AllyPrismKills", "DiedInPrism", "SquishKills", "FallingArrowKills",
	"GhostKills", "GhostsKilled", "PostMortemKills", "Revives", "CrownTime",
	"Regicides", "Usurps", "HatsShotOff", "HatsCollected", "RoundSweeps",
	"DoubleKills", "TripleKills", "TimeCrouched", "FastFalls", "LedgeTime",
	"LedgeKills", "ScreenWraps",
]

## Exact 26 KillStats fields (13 causes + 4 relation buckets + 8 slot counters + total).
const KILL_STAT_FIELDS := [
	"Arrow", "Shock", "Explosion", "Brambles", "JumpedOn",
	"Lava", "SpikeBall", "Orb", "Squish", "CursedBow",
	"Miasma", "Enemy", "Chalice",
	"Kills", "TeamKills", "SelfKills", "Environment",
	"BySlot0", "BySlot1", "BySlot2", "BySlot3",
	"VictimSlot0", "VictimSlot1", "VictimSlot2", "VictimSlot3",
	"Total",
]

## All 72 TowerFall VersusAwards in canonical REA order, adapted to PT-BR.
const CATALOG := [
	{"id": "most_lethal", "tf_name": "Most Lethal", "name": "Mais Letal", "icon": "skull", "priority": 82,
		"desc": "Maior número de abates na partida."},
	{"id": "bubble_breaker", "tf_name": "Bubble Breaker Award", "name": "Quebra-Bolhas", "icon": "shield", "priority": 74,
		"desc": "Quebrou mais escudos arcanos."},
	{"id": "quick_draw", "tf_name": "Quick Draw Award", "name": "Saque Relâmpago", "icon": "bolt", "priority": 88,
		"desc": "Conseguiu o abate mais rápido do round."},
	{"id": "most_devious", "tf_name": "Most Devious", "name": "Mais Traiçoeiro", "icon": "bomb", "priority": 72,
		"desc": "Mestre das armadilhas, bombas e ecos."},
	{"id": "most_vindictive", "tf_name": "Most Vindictive", "name": "Mais Vingativo", "icon": "skull", "priority": 76,
		"desc": "Devolveu cada eliminação com juros."},
	{"id": "greediest", "tf_name": "Greediest", "name": "Olho Grande", "icon": "star", "priority": 68,
		"desc": "Abriu mais baús de tesouro na partida."},
	{"id": "late_to_the_party", "tf_name": "Late To The Party Award", "name": "Atrasado na Festa", "icon": "boot", "priority": 48,
		"desc": "Demorou a entrar no ritmo dos abates."},
	{"id": "mostly_harmless", "tf_name": "Mostly Harmless", "name": "Quase Inofensivo", "icon": "star", "priority": 30,
		"desc": "Sobreviveu rounds sem precisar eliminar ninguém."},
	{"id": "most_prepared", "tf_name": "Most Prepared", "name": "Sempre Preparado", "icon": "bow", "priority": 60,
		"desc": "Coletou mais flechas pelo campo."},
	{"id": "least_prepared", "tf_name": "Least Prepared", "name": "Desprevenido", "icon": "bow", "priority": 44,
		"desc": "Quase não recolheu munição durante a luta."},
	{"id": "most_trigger_happy", "tf_name": "Most Trigger-Happy", "name": "Dedo Nervoso", "icon": "bow", "priority": 66,
		"desc": "Disparou a maior chuva de flechas."},
	{"id": "worst_accounting", "tf_name": "Worst Accounting", "name": "Sem Conta na Aljava", "icon": "bow", "priority": 62,
		"desc": "Tentou atirar mais vezes sem nenhuma flecha."},
	{"id": "who_needs_arrows", "tf_name": "Who Needs Arrows?", "name": "Quem Precisa de Flechas?", "icon": "boot", "priority": 85,
		"desc": "Eliminou rivais no pisão e corpo a corpo sem depender do arco."},
	{"id": "marksmanship", "tf_name": "Marksmanship Award", "name": "Pontaria Cirúrgica", "icon": "bow", "priority": 86,
		"desc": "Melhor taxa de acerto com o arco."},
	{"id": "longest_shot", "tf_name": "Longest Shot", "name": "Disparo de Sniper", "icon": "bow", "priority": 84,
		"desc": "Acertou o tiro mais distante da partida."},
	{"id": "pickpocket", "tf_name": "Pickpocket Award", "name": "Mão Leve", "icon": "star", "priority": 75,
		"desc": "Roubou mais flechas dos adversários."},
	{"id": "happy_accident", "tf_name": "Happy Accident Award", "name": "Acidente Feliz", "icon": "star", "priority": 78,
		"desc": "Abateu um rival com uma flecha em queda."},
	{"id": "most_regal", "tf_name": "Most Regal", "name": "Majestade da Arena", "icon": "crown", "priority": 73,
		"desc": "Passou mais tempo liderando com a coroa."},
	{"id": "regicide", "tf_name": "Regicide Award", "name": "Regicida", "icon": "crown", "priority": 81,
		"desc": "Derrubou o líder da partida mais vezes."},
	{"id": "fetal_position", "tf_name": "Fetal Position Award", "name": "Posição Fetal", "icon": "shield", "priority": 55,
		"desc": "Passou mais tempo agachado desviando do caos."},
	{"id": "cannonball", "tf_name": "Cannonball Award", "name": "Bala de Canhão", "icon": "boot", "priority": 63,
		"desc": "Mergulhou em queda rápida mais vezes."},
	{"id": "koala", "tf_name": "Koala Award", "name": "Prêmio Coala", "icon": "boot", "priority": 58,
		"desc": "Passou mais tempo agarrado às paredes."},
	{"id": "koala_hunter", "tf_name": "Koala Hunter Award", "name": "Caçador de Coalas", "icon": "skull", "priority": 70,
		"desc": "Abateu rivais que estavam agarrados na parede."},
	{"id": "most_evasive", "tf_name": "Most Evasive", "name": "Mais Arisco", "icon": "bolt", "priority": 83,
		"desc": "Capturou mais flechas no ar com a esquiva."},
	{"id": "most_zen", "tf_name": "Most Zen", "name": "Mestre Zen", "icon": "star", "priority": 38,
		"desc": "Manteve a calma com menos movimentos frenéticos."},
	{"id": "least_composed", "tf_name": "Least Composed", "name": "Elétrico 220V", "icon": "bolt", "priority": 54,
		"desc": "Mais pulos e esquivas em sequência."},
	{"id": "artless_dodger", "tf_name": "Artless Dodger Award", "name": "Esquiva Sem Arte", "icon": "skull", "priority": 56,
		"desc": "Caiu mais vezes durante a recarga da esquiva."},
	{"id": "most_twitchy", "tf_name": "Most Twitchy", "name": "Mais Agitado", "icon": "bolt", "priority": 52,
		"desc": "Atravessou mais vezes as bordas da arena."},
	{"id": "most_takebacks", "tf_name": "Most Takebacks", "name": "Devolução Imediata", "icon": "bow", "priority": 71,
		"desc": "Capturou as próprias flechas no ar."},
	{"id": "super_booper", "tf_name": "Super Booper", "name": "Super Pisão", "icon": "boot", "priority": 80,
		"desc": "Acertou pisões em plena esquiva."},
	{"id": "speed_of_light", "tf_name": "Speed of Light Award", "name": "Velocidade da Luz", "icon": "bolt", "priority": 89,
		"desc": "Eliminou com flecha em impulso Hyper."},
	{"id": "hyper_booper", "tf_name": "Hyper Booper", "name": "Pisão Supersônico", "icon": "boot", "priority": 87,
		"desc": "Acertou pisão vindo de impulso Hyper."},
	{"id": "hyper_martyr", "tf_name": "Hyper Martyr Award", "name": "Mártir Supersônico", "icon": "skull", "priority": 64,
		"desc": "Caiu enquanto voava em velocidade Hyper."},
	{"id": "too_fast_too_furious", "tf_name": "Too Fast Too Furious", "name": "Velozes e Perigosos", "icon": "bolt", "priority": 69,
		"desc": "Auto-eliminação em alta velocidade."},
	{"id": "turncloak", "tf_name": "Turncloak Award", "name": "Vira-Casaca", "icon": "skull", "priority": 79,
		"desc": "Acertou mais fogo amigo na própria equipe."},
	{"id": "damage_control", "tf_name": "Damage Control Award", "name": "Controle de Danos", "icon": "shield", "priority": 65,
		"desc": "Segurou a pressão quando estava em desvantagem."},
	{"id": "reanimator", "tf_name": "Reanimator Award", "name": "Reanimador", "icon": "shield", "priority": 90,
		"desc": "Ressuscitou mais aliados caídos em Equipes."},
	{"id": "most_reckless", "tf_name": "Most Reckless", "name": "Mais Imprudente", "icon": "bomb", "priority": 77,
		"desc": "Colecionou mais auto-eliminações."},
	{"id": "most_compressed", "tf_name": "Most Compressed", "name": "Mais Achatado", "icon": "skull", "priority": 61,
		"desc": "Esmagou ou foi esmagado na arena."},
	{"id": "gravedigger", "tf_name": "Gravedigger Award", "name": "Coveiro", "icon": "ghost", "priority": 70,
		"desc": "Eliminou mais rivais em sequência sombria."},
	{"id": "special_delivery", "tf_name": "Special Delivery Award", "name": "Entrega Especial", "icon": "bomb", "priority": 74,
		"desc": "Eliminou com flechas especiais explosivas."},
	{"id": "nerves_of_steel", "tf_name": "Nerves Of Steel Award", "name": "Nervos de Aço", "icon": "shield", "priority": 82,
		"desc": "Interceptou e rebateu mais flechas letais."},
	{"id": "most_fashionable", "tf_name": "Most Fashionable", "name": "Mais Estiloso", "icon": "crown", "priority": 59,
		"desc": "Recuperou mais chapéus/coroas pela arena."},
	{"id": "usurper", "tf_name": "Usurper Award", "name": "Usurpador", "icon": "crown", "priority": 78,
		"desc": "Tomou a liderança diretamente do campeão."},
	{"id": "william_tell", "tf_name": "William Tell Award", "name": "Guilherme Tell", "icon": "bow", "priority": 84,
		"desc": "Acertou chapéus com precisão cirúrgica."},
	{"id": "bottle_rocket", "tf_name": "Bottle Rocket Award", "name": "Foguete de Garrafa", "icon": "bomb", "priority": 67,
		"desc": "Disparou golpes verticais e explosivos no ar."},
	{"id": "double_kill", "tf_name": "Double Kill", "name": "Abate Duplo", "icon": "skull", "priority": 91,
		"desc": "Eliminou dois rivais quase no mesmo instante."},
	{"id": "triple_kill", "tf_name": "Triple Kill", "name": "Abate Triplo", "icon": "skull", "priority": 96,
		"desc": "Eliminou três rivais em sequência relâmpago!"},
	{"id": "bomb_squad", "tf_name": "Bomb Squad Award", "name": "Esquadrão Antibombas", "icon": "bomb", "priority": 88,
		"desc": "Desarmou bombas com esquiva e sangue frio."},
	{"id": "cause_and_effect", "tf_name": "Cause And Effect Award", "name": "Causa e Efeito", "icon": "bomb", "priority": 72,
		"desc": "Desencadeou reações em cadeia explosivas."},
	{"id": "bank_shot", "tf_name": "Bank Shot Award", "name": "Tabela de Bilhar", "icon": "bolt", "priority": 89,
		"desc": "Abate com Laser após múltiplos ricochetes."},
	{"id": "green_thumb", "tf_name": "Green Thumb Award", "name": "Dedos Verdes", "icon": "star", "priority": 80,
		"desc": "Eliminou rivais usando Flechas Espinho."},
	{"id": "x_ray_vision", "tf_name": "X-Ray Vision Award", "name": "Visão de Raio-X", "icon": "bow", "priority": 85,
		"desc": "Eliminou através de paredes com Flecha Broca."},
	{"id": "most_conductive", "tf_name": "Most Conductive", "name": "Alta Voltagem", "icon": "bolt", "priority": 81,
		"desc": "Eliminou mais rivais com Flechas Raio ou Descarga."},
	{"id": "right_angle", "tf_name": "Right Angle Award", "name": "Ângulo Reto", "icon": "bolt", "priority": 76,
		"desc": "Fez curvas elétricas letais com Flecha Raio."},
	{"id": "mastermind", "tf_name": "Mastermind Award", "name": "Gênio do Crime", "icon": "bomb", "priority": 86,
		"desc": "Armou e detonou Flechas Gatilho com perfeição."},
	{"id": "web_of_lies", "tf_name": "Web of Lies Award", "name": "Teia de Mentiras", "icon": "bomb", "priority": 57,
		"desc": "Plantou minas Gatilho que nunca pegaram ninguém."},
	{"id": "prism_warden", "tf_name": "Prism Warden Award", "name": "Carcereiro Prismático", "icon": "prism", "priority": 87,
		"desc": "Eliminou rivais presos dentro de Prismas."},
	{"id": "caged_animal", "tf_name": "Caged Animal Award", "name": "Fera Enjaulada", "icon": "prism", "priority": 64,
		"desc": "Caiu aprisionado dentro de um Prisma."},
	{"id": "ally_oop", "tf_name": "Ally Oop Award", "name": "Ponte Aérea", "icon": "prism", "priority": 88,
		"desc": "Finalizou rival aprisionado pelo Prisma de um aliado."},
	{"id": "from_the_grave", "tf_name": "From The Grave Award", "name": "Além do Túmulo", "icon": "ghost", "priority": 92,
		"desc": "Marcou um abate mesmo depois de já estar morto!"},
	{"id": "exorcist", "tf_name": "Exorcist Award", "name": "Exorcista", "icon": "ghost", "priority": 87,
		"desc": "Baniu fantasmas vingativos de volta ao vazio."},
	{"id": "eagle_eye", "tf_name": "Eagle Eye Award", "name": "Olho de Águia", "icon": "bow", "priority": 83,
		"desc": "Manteve alta precisão mesmo disparando muitas vezes."},
	{"id": "vendetta", "tf_name": "Vendetta Award", "name": "Vendeta", "icon": "skull", "priority": 77,
		"desc": "Focou sua fúria repetidamente no mesmo rival."},
	{"id": "most_thorough", "tf_name": "Most Thorough", "name": "Limpeza Completa", "icon": "crown", "priority": 90,
		"desc": "Eliminou todos os oponentes num único round!"},
	{"id": "comeback_king", "tf_name": "Comeback King", "name": "Rei da Virada", "icon": "crown", "priority": 95,
		"desc": "Venceu a partida após ficar muito atrás no placar!"},
	{"id": "comeback_queen", "tf_name": "Comeback Queen", "name": "Rainha da Virada", "icon": "crown", "priority": 94,
		"desc": "Mizu virou a partida contra todas as probabilidades!"},
	{"id": "comeback_kid", "tf_name": "Comeback Kid", "name": "Virada Heroica", "icon": "crown", "priority": 86,
		"desc": "Recuperou terreno impressionante no placar."},
	{"id": "steak_in_mouth", "tf_name": "Steak In Mouth Award", "name": "Vitória por um Fio", "icon": "crown", "priority": 84,
		"desc": "Venceu no limite com pressão da Cortina."},
	{"id": "consolation_prize", "tf_name": "Consolation Prize", "name": "Prêmio de Consolação", "icon": "star", "priority": 10,
		"desc": "Pelo menos compareceu com estilo à arena."},
	{"id": "overachiever", "tf_name": "Overachiever Award", "name": "Fora da Curva", "icon": "crown", "priority": 93,
		"desc": "Dominou a partida com folga sobre todos os rivais."},
	{"id": "ironman", "tf_name": "Ironman Award", "name": "Homem de Ferro", "icon": "shield", "priority": 97,
		"desc": "Venceu a partida inteira sem sofrer uma única morte!"},
]

static var _by_id: Dictionary = {}

## Per-match live tracking state.
var stats: Array[Dictionary] = []
var kill_stats: Dictionary = {}
var _round_elapsed := 0.0
var _round_kills := []
var _last_kill_tick := []
var _multi_chain := []
var _victim_matrix := []
var _last_killer := []
var _prev_pos := []
var _prev_actions := []
var _prev_leader := -1
var _max_deficit := []
var _round_had_kill := []
var _actions_count := []
var _jump_dodge_count := []
var _dodge_cd_deaths := []
var _miasma_kills := []
var _started_round := 0


static func _ensure_index() -> void:
	if not _by_id.is_empty():
		return
	for item: Dictionary in CATALOG:
		_by_id[item.id] = item


static func find(id: String) -> Dictionary:
	_ensure_index()
	return _by_id.get(id, {})


static func fresh_match_stats() -> Dictionary:
	var d := {}
	for k: String in MATCH_STAT_FIELDS:
		d[k] = 0.0 if k in ["LongestShot", "FastestKill", "CrownTime", "TimeCrouched", "LedgeTime"] else 0
	return d


static func fresh_kill_stats() -> Dictionary:
	var d := {}
	for k: String in KILL_STAT_FIELDS:
		d[k] = 0
	return d


func reset(fighter_count: int) -> void:
	stats.clear()
	_round_kills.clear()
	_last_kill_tick.clear()
	_multi_chain.clear()
	_victim_matrix.clear()
	_last_killer.clear()
	_prev_pos.clear()
	_prev_actions.clear()
	_max_deficit.clear()
	_round_had_kill.clear()
	_actions_count.clear()
	_jump_dodge_count.clear()
	_dodge_cd_deaths.clear()
	_miasma_kills.clear()
	kill_stats = fresh_kill_stats()
	_round_elapsed = 0.0
	_prev_leader = -1
	_started_round = 0
	for i in fighter_count:
		stats.append(fresh_match_stats())
		_round_kills.append(0)
		_last_kill_tick.append(-9999)
		_multi_chain.append(0)
		_victim_matrix.append([0, 0, 0, 0])
		_last_killer.append(-1)
		_prev_pos.append(Vector2.ZERO)
		_prev_actions.append("")
		_max_deficit.append(0)
		_round_had_kill.append(false)
		_actions_count.append(0)
		_jump_dodge_count.append(0)
		_dodge_cd_deaths.append(0)
		_miasma_kills.append(0)


func observe(state: Dictionary, events: Array, runtime: Array) -> void:
	var fighters: Array = state.get("fighters", [])
	if fighters.size() != stats.size():
		reset(fighters.size())
	if state.get("round", 0) != _started_round:
		_on_new_round(state)
	if state.get("phase", "") == "playing":
		_round_elapsed += R.DT
		_track_movement_and_leader(state, runtime)
	for e: Dictionary in events:
		_track_event(state, e, runtime)


func _on_new_round(state: Dictionary) -> void:
	if _started_round > 0:
		# Check survivals without kill from the finished round.
		for f: Dictionary in state.fighters:
			if f.alive and not _round_had_kill[f.id]:
				stats[f.id]["_harmless_rounds"] = stats[f.id].get("_harmless_rounds", 0) + 1
	_started_round = state.get("round", 0)
	_round_elapsed = 0.0
	for i in stats.size():
		_round_kills[i] = 0
		_round_had_kill[i] = false
		if i < state.fighters.size():
			_prev_pos[i] = state.fighters[i].pos


func _track_movement_and_leader(state: Dictionary, runtime: Array) -> void:
	var fighters: Array = state.fighters
	var top_score := -9999
	var leader := -1
	var tied := false
	for f: Dictionary in fighters:
		var sc: int = f.get("score", 0)
		if sc > top_score:
			top_score = sc
			leader = f.id
			tied = false
		elif sc == top_score:
			tied = true
	if tied or top_score <= 0:
		leader = -1
	if leader >= 0:
		stats[leader].CrownTime += R.DT
		if _prev_leader >= 0 and _prev_leader != leader:
			stats[leader].Usurps += 1
		_prev_leader = leader
	for f: Dictionary in fighters:
		var id: int = f.id
		if top_score > f.get("score", 0):
			_max_deficit[id] = maxi(_max_deficit[id], top_score - f.get("score", 0))
		if not f.alive:
			continue
		var s: Dictionary = stats[id]
		if f.action == "crouch":
			s.TimeCrouched += R.DT
		if f.vel.y > 1050.0 and _prev_actions[id] != "fastfall":
			s.FastFalls += 1
			_prev_actions[id] = "fastfall"
		elif f.vel.y <= 950.0:
			_prev_actions[id] = f.action
		if id < runtime.size():
			var m: Dictionary = runtime[id]
			if m.get("wall", 0) != 0 and not f.grounded:
				s.LedgeTime += R.DT
		var raw_jump: Vector2 = (f.pos - _prev_pos[id]).abs()
		if raw_jump.x > Maps.WIDTH * 0.5 or raw_jump.y > Maps.HEIGHT * 0.5:
			s.ScreenWraps += 1
		_prev_pos[id] = f.pos


func _track_event(state: Dictionary, e: Dictionary, runtime: Array) -> void:
	var etype: String = e.get("type", "")
	var actor: int = e.get("actor", -1)
	var valid_actor := actor >= 0 and actor < stats.size()
	match etype:
		"jump", "boost":
			if valid_actor:
				_actions_count[actor] += 1
				_jump_dodge_count[actor] += 1
		"dash":
			if valid_actor:
				_actions_count[actor] += 1
				_jump_dodge_count[actor] += 1
		"shoot":
			if valid_actor:
				stats[actor].Shots += 1
				_actions_count[actor] += 1
		"empty_shot":
			if valid_actor:
				stats[actor].EmptyShots += 1
		"pickup":
			if valid_actor:
				stats[actor].ArrowsPickedUp += 1
				var orig: int = e.get("owner", -1)
				if orig >= 0 and orig != actor:
					stats[actor].ArrowsStolen += 1
		"catch":
			if valid_actor:
				stats[actor].ArrowsCaught += 1
				var orig: int = e.get("target", -1)
				if orig == actor:
					stats[actor].OwnArrowsCaught += 1
				elif orig >= 0:
					stats[actor].ArrowsStolen += 1
				if e.get("kind", "") in ["bomb", "super_bomb"]:
					stats[actor].BombsDefused += 1
		"clash":
			if valid_actor:
				if e.get("kind", "") == "melee":
					stats[actor].ArrowsSevered += 1
				else:
					stats[actor].ArrowsClashed += 1
		"chest_open":
			if valid_actor and not e.get("physical", false):
				stats[actor].ChestsOpened += 1
		"shield_break":
			if valid_actor:
				stats[actor].ShieldsLost += 1
				var breaker: int = e.get("breaker", -1)
				if breaker >= 0 and breaker < stats.size() and breaker != actor:
					stats[breaker].ShieldsBroken += 1
		"revive":
			if valid_actor:
				stats[actor].Revives += 1
		"hat_pop":
			if valid_actor:
				stats[actor].HatsShotOff += 1
		"ghost_banish":
			if valid_actor:
				stats[actor].GhostsKilled += 1
		"kill":
			_track_kill(state, e, runtime)


func _track_kill(state: Dictionary, e: Dictionary, runtime: Array) -> void:
	var actor: int = e.get("actor", -1)
	var target: int = e.get("target", -1)
	var cause: String = e.get("cause", "arrow")
	var tick: int = state.get("tick", 0)
	kill_stats.Total += 1
	_record_kill_cause(cause)
	if target >= 0 and target < stats.size():
		var ts: Dictionary = stats[target]
		ts.Deaths += 1
		kill_stats["VictimSlot%d" % mini(target, 3)] += 1
		if target < state.fighters.size():
			var tf: Dictionary = state.fighters[target]
			if tf.get("dash_cd", 0.0) > 0.0:
				_dodge_cd_deaths[target] += 1
			if target < runtime.size() and runtime[target].get("boost", false):
				ts.HyperDeaths += 1
				if actor == target:
					ts.HyperSelfKills += 1
		if actor < 0:
			ts.EnvironmentDeaths += 1
			kill_stats.Environment += 1
		elif actor == target:
			ts.SelfKills += 1
			kill_stats.SelfKills += 1
		elif actor < state.fighters.size() and target < state.fighters.size() \
				and state.fighters[actor].get("team", -1) >= 0 \
				and state.fighters[actor].get("team", -1) == state.fighters[target].get("team", -2):
			stats[actor].TeamKills += 1
			kill_stats.TeamKills += 1
		else:
			_track_valid_kill(state, actor, target, cause, tick, e, runtime)


func _track_valid_kill(state: Dictionary, actor: int, target: int, cause: String,
		tick: int, e: Dictionary, runtime: Array) -> void:
	var s: Dictionary = stats[actor]
	var af: Dictionary = state.fighters[actor]
	var tf: Dictionary = state.fighters[target]
	s.Kills += 1
	kill_stats.Kills += 1
	kill_stats["BySlot%d" % mini(actor, 3)] += 1
	_round_kills[actor] += 1
	_round_had_kill[actor] = true
	_victim_matrix[actor][mini(target, 3)] += 1
	if _last_killer[actor] == target:
		s["_revenge"] = s.get("_revenge", 0) + 1
	_last_killer[target] = actor
	if s.FastestKill <= 0.0 or _round_elapsed < s.FastestKill:
		s.FastestKill = _round_elapsed
	if tick - _last_kill_tick[actor] <= R.HZ * 2:
		_multi_chain[actor] += 1
		if _multi_chain[actor] == 2:
			s.DoubleKills += 1
		elif _multi_chain[actor] >= 3:
			s.TripleKills += 1
	else:
		_multi_chain[actor] = 1
	_last_kill_tick[actor] = tick
	var enemies := 0
	for other: Dictionary in state.fighters:
		if other.id != actor and (af.get("team", -1) < 0 or other.get("team", -1) != af.get("team", -1)):
			enemies += 1
	if enemies >= 2 and _round_kills[actor] == enemies:
		s.RoundSweeps += 1
	if not af.alive:
		s.PostMortemKills += 1
	if target == _prev_leader and _prev_leader >= 0:
		s.Regicides += 1
	if target < runtime.size() and runtime[target].get("wall", 0) != 0 and not tf.grounded:
		s.LedgeKills += 1
	if R.curtain(state.mode, state.phase, state.remaining) > 0.0:
		_miasma_kills[actor] += 1
	var dist: float = e.get("dist", Maps.delta(af.pos, tf.pos).length())
	if cause in ["arrow", "bolt", "bomb", "super_bomb", "drill", "laser", "feather", "bramble", "trigger", "prism"]:
		s.Hits += 1
		if dist > s.LongestShot:
			s.LongestShot = dist
		if actor < runtime.size() and runtime[actor].get("boost", false):
			s.HyperArrowKills += 1
	match cause:
		"stomp":
			s.Stomps += 1
			if actor < runtime.size():
				if runtime[actor].get("dash", 0) > 0:
					s.DodgeStomps += 1
				if runtime[actor].get("boost", false):
					s.HyperStomps += 1
		"melee": s.MeleeKills += 1
		"mizu", "storm", "kazan", "nyx": s.UltKills += 1
		"echo": s.EchoKills += 1
		"bomb", "super_bomb", "corpse_bomb": s.BombKills += 1
		"laser":
			s.LaserKills += 1
			s.MostBouncesLaserKill = maxi(s.MostBouncesLaserKill, int(e.get("bounces", 1)))
		"bramble": s.BrambleKills += 1
		"drill":
			s.DrillKills += 1
			s.DrillHits += 1
		"bolt":
			s.BoltKills += 1
			s.MostBoltTurns = maxi(s.MostBoltTurns, int(e.get("turns", 1)))
		"trigger": s.TriggerKills += 1
		"prism":
			s.PrismKills += 1
			s.EnemyInPrismKills += 1
		"ghost": s.GhostKills += 1
		"squish": s.SquishKills += 1
		"falling_arrow": s.FallingArrowKills += 1


func _record_kill_cause(cause: String) -> void:
	match cause:
		"arrow", "feather", "drill", "laser", "trigger", "prism", "falling_arrow":
			kill_stats.Arrow += 1
		"bolt", "storm":
			kill_stats.Shock += 1
		"bomb", "super_bomb", "corpse_bomb":
			kill_stats.Explosion += 1
		"bramble":
			kill_stats.Brambles += 1
		"stomp":
			kill_stats.JumpedOn += 1
		"lava":
			kill_stats.Lava += 1
		"spikeball":
			kill_stats.SpikeBall += 1
		"orb":
			kill_stats.Orb += 1
		"squish":
			kill_stats.Squish += 1
		"cursed_bow", "cursed_dodge":
			kill_stats.CursedBow += 1
		"curtain":
			kill_stats.Miasma += 1
		"chalice":
			kill_stats.Chalice += 1
		_:
			kill_stats.Enemy += 1


## Evaluates all 72 awards for every fighter and assigns the best distinct award
## to each fighter at the end of a match.
func evaluate_match(state: Dictionary) -> Array:
	_ensure_index()
	var fighters: Array = state.get("fighters", [])
	if fighters.is_empty():
		return []
	if stats.size() != fighters.size():
		reset(fighters.size())
	var winner: int = state.get("winner", -1)
	var candidates: Array = []
	for item: Dictionary in CATALOG:
		var best := _score_award(item.id, state, winner)
		if best.player >= 0 and best.strength > 0.0:
			candidates.append({
				"id": item.id,
				"tf_name": item.tf_name,
				"name": item.name,
				"desc": item.desc,
				"icon": item.icon,
				"player": best.player,
				"value": best.label,
				"score": item.priority + best.strength,
			})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	var assigned := {}
	var used_awards := {}
	for cand: Dictionary in candidates:
		var pid: int = cand.player
		if assigned.has(pid) or used_awards.has(cand.id):
			continue
		used_awards[cand.id] = true
		assigned[pid] = {
			"player": pid,
			"id": cand.id,
			"tf_name": cand.tf_name,
			"name": cand.name,
			"desc": cand.desc,
			"icon": cand.icon,
			"value": cand.value,
		}
		if assigned.size() >= fighters.size():
			break
	# Guarantee every fighter receives an award (fallback to Consolation / Zen).
	var fallbacks := ["most_zen", "consolation_prize", "mostly_harmless", "late_to_the_party"]
	for f: Dictionary in fighters:
		if assigned.has(f.id):
			continue
		var chosen := "consolation_prize"
		for fb: String in fallbacks:
			if not used_awards.has(fb):
				chosen = fb
				used_awards[fb] = true
				break
		var meta := find(chosen)
		assigned[f.id] = {
			"player": f.id,
			"id": meta.id,
			"tf_name": meta.tf_name,
			"name": meta.name,
			"desc": meta.desc,
			"icon": meta.icon,
			"value": "%d abates" % stats[f.id].Kills,
		}
	var out: Array = []
	for f: Dictionary in fighters:
		out.append(assigned[f.id])
	return out


## Evaluates a single award across all fighters. Returns {"player": int, "strength": float, "label": String}.
func evaluate_single(award_id: String, state: Dictionary) -> Dictionary:
	return _score_award(award_id, state, state.get("winner", -1))


func _max_by(metric_fn: Callable, min_val := 1.0) -> Array:
	var best_id := -1
	var best_val := 0.0
	var tied := false
	for i in stats.size():
		var v: float = metric_fn.call(i)
		if v >= min_val:
			if best_id < 0 or v > best_val:
				best_id = i
				best_val = v
				tied = false
			elif is_equal_approx(v, best_val):
				tied = true
	return [best_id, best_val, tied]


func _score_award(id: String, state: Dictionary, winner: int) -> Dictionary:
	var fighters: Array = state.get("fighters", [])
	var r := {"player": -1, "strength": 0.0, "label": ""}
	var pick: Array
	match id:
		"ironman":
			if winner >= 0 and winner < stats.size() and stats[winner].Deaths == 0 and stats[winner].Kills >= 1:
				return {"player": winner, "strength": 15.0, "label": "0 mortes"}
		"overachiever":
			if winner >= 0 and fighters.size() >= 2:
				var second := -999
				for f: Dictionary in fighters:
					if f.id != winner:
						second = maxi(second, f.score)
				var gap: int = fighters[winner].score - second
				if gap >= 3:
					return {"player": winner, "strength": float(gap) * 3.0, "label": "+%d pts" % gap}
		"comeback_king":
			if winner >= 0 and fighters[winner].hero != "mizu" and _max_deficit[winner] >= 2:
				return {"player": winner, "strength": float(_max_deficit[winner]) * 4.0, "label": "Virou -%d" % _max_deficit[winner]}
		"comeback_queen":
			if winner >= 0 and fighters[winner].hero == "mizu" and _max_deficit[winner] >= 2:
				return {"player": winner, "strength": float(_max_deficit[winner]) * 4.0, "label": "Virou -%d" % _max_deficit[winner]}
		"comeback_kid":
			pick = _max_by(func(i): return float(_max_deficit[i]), 2.0)
			if pick[0] >= 0 and pick[0] != winner:
				return {"player": pick[0], "strength": pick[1] * 2.0, "label": "-%d pts" % int(pick[1])}
		"triple_kill":
			pick = _max_by(func(i): return float(stats[i].TripleKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 10.0, "label": "%dx" % int(pick[1])}
		"double_kill":
			pick = _max_by(func(i): return float(stats[i].DoubleKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%dx" % int(pick[1])}
		"most_thorough":
			pick = _max_by(func(i): return float(stats[i].RoundSweeps), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 8.0, "label": "%d round(s)" % int(pick[1])}
		"from_the_grave":
			pick = _max_by(func(i): return float(stats[i].PostMortemKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 9.0, "label": "%d abate(s)" % int(pick[1])}
		"reanimator":
			pick = _max_by(func(i): return float(stats[i].Revives), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 9.0, "label": "%d revive(s)" % int(pick[1])}
		"quick_draw":
			var best_p := -1
			var best_t := 999.0
			for i in stats.size():
				if stats[i].FastestKill > 0.0 and stats[i].FastestKill < best_t:
					best_t = stats[i].FastestKill
					best_p = i
			if best_p >= 0 and best_t <= 5.0:
				return {"player": best_p, "strength": 10.0 - best_t, "label": "%.2f s" % best_t}
		"marksmanship":
			pick = _max_by(func(i): return float(stats[i].Hits) / float(stats[i].Shots) if stats[i].Shots >= 3 else 0.0, 0.45)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 12.0, "label": "%d%%" % roundi(pick[1] * 100.0)}
		"eagle_eye":
			pick = _max_by(func(i): return float(stats[i].Hits) / float(stats[i].Shots) if stats[i].Shots >= 6 else 0.0, 0.5)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 10.0, "label": "%d/%d" % [stats[pick[0]].Hits, stats[pick[0]].Shots]}
		"longest_shot":
			pick = _max_by(func(i): return float(stats[i].LongestShot), 350.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] / 120.0, "label": "%d px" % roundi(pick[1])}
		"most_lethal":
			pick = _max_by(func(i): return float(stats[i].Kills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 2.0, "label": "%d abates" % int(pick[1])}
		"who_needs_arrows":
			pick = _max_by(func(i): return float(stats[i].Stomps + stats[i].MeleeKills), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d s/ arco" % int(pick[1])}
		"most_evasive":
			pick = _max_by(func(i): return float(stats[i].ArrowsCaught), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d capturas" % int(pick[1])}
		"bubble_breaker":
			pick = _max_by(func(i): return float(stats[i].ShieldsBroken), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d escudo(s)" % int(pick[1])}
		"most_devious":
			pick = _max_by(func(i): return float(stats[i].BombKills + stats[i].EchoKills + stats[i].TriggerKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d armadilha(s)" % int(pick[1])}
		"most_vindictive":
			pick = _max_by(func(i): return float(stats[i].get("_revenge", 0)), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d vinganças" % int(pick[1])}
		"vendetta":
			pick = _max_by(func(i): return float(_victim_matrix[i].max()), 3.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 3.0, "label": "%dx no mesmo" % int(pick[1])}
		"greediest":
			pick = _max_by(func(i): return float(stats[i].ChestsOpened), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 3.0, "label": "%d baús" % int(pick[1])}
		"most_prepared":
			pick = _max_by(func(i): return float(stats[i].ArrowsPickedUp), 4.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 1.2, "label": "%d flechas" % int(pick[1])}
		"least_prepared":
			var lp := -1
			var lo := 99999
			for i in stats.size():
				if stats[i].ArrowsPickedUp < lo:
					lo = stats[i].ArrowsPickedUp
					lp = i
			if lp >= 0: return {"player": lp, "strength": 2.0, "label": "%d coletadas" % lo}
		"most_trigger_happy":
			pick = _max_by(func(i): return float(stats[i].Shots), 5.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 0.8, "label": "%d tiros" % int(pick[1])}
		"worst_accounting":
			pick = _max_by(func(i): return float(stats[i].EmptyShots), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 3.0, "label": "%d vazios" % int(pick[1])}
		"pickpocket":
			pick = _max_by(func(i): return float(stats[i].ArrowsStolen), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 3.5, "label": "%d roubadas" % int(pick[1])}
		"happy_accident":
			pick = _max_by(func(i): return float(stats[i].FallingArrowKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 7.0, "label": "%d" % int(pick[1])}
		"most_regal":
			pick = _max_by(func(i): return float(stats[i].CrownTime), 5.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 0.5, "label": "%.1f s" % pick[1]}
		"regicide":
			pick = _max_by(func(i): return float(stats[i].Regicides), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d" % int(pick[1])}
		"usurper":
			pick = _max_by(func(i): return float(stats[i].Usurps), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%dx" % int(pick[1])}
		"fetal_position":
			pick = _max_by(func(i): return float(stats[i].TimeCrouched), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 1.5, "label": "%.1f s" % pick[1]}
		"cannonball":
			pick = _max_by(func(i): return float(stats[i].FastFalls), 3.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 1.5, "label": "%dx" % int(pick[1])}
		"koala":
			pick = _max_by(func(i): return float(stats[i].LedgeTime), 2.5)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 1.5, "label": "%.1f s" % pick[1]}
		"koala_hunter":
			pick = _max_by(func(i): return float(stats[i].LedgeKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d" % int(pick[1])}
		"most_zen":
			var zp := -1
			var zlo := 999999
			for i in stats.size():
				if _actions_count[i] < zlo:
					zlo = _actions_count[i]
					zp = i
			if zp >= 0: return {"player": zp, "strength": 1.5, "label": "%d ações" % zlo}
		"least_composed":
			pick = _max_by(func(i): return float(_jump_dodge_count[i]), 8.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 0.4, "label": "%d pulos/esquivas" % int(pick[1])}
		"artless_dodger":
			pick = _max_by(func(i): return float(_dodge_cd_deaths[i]), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 3.0, "label": "%dx" % int(pick[1])}
		"most_twitchy":
			pick = _max_by(func(i): return float(stats[i].ScreenWraps), 4.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 1.0, "label": "%d travessias" % int(pick[1])}
		"most_takebacks":
			pick = _max_by(func(i): return float(stats[i].OwnArrowsCaught), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d" % int(pick[1])}
		"super_booper":
			pick = _max_by(func(i): return float(stats[i].DodgeStomps), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"speed_of_light":
			pick = _max_by(func(i): return float(stats[i].HyperArrowKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 8.0, "label": "%d" % int(pick[1])}
		"hyper_booper":
			pick = _max_by(func(i): return float(stats[i].HyperStomps), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 8.0, "label": "%d" % int(pick[1])}
		"hyper_martyr":
			pick = _max_by(func(i): return float(stats[i].HyperDeaths), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d" % int(pick[1])}
		"too_fast_too_furious":
			pick = _max_by(func(i): return float(stats[i].HyperSelfKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"turncloak":
			pick = _max_by(func(i): return float(stats[i].TeamKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 7.0, "label": "%d aliado(s)" % int(pick[1])}
		"damage_control":
			pick = _max_by(func(i): return float(stats[i].Kills) if _max_deficit[i] >= 1 else 0.0, 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 2.0, "label": "%d abates" % int(pick[1])}
		"most_reckless":
			pick = _max_by(func(i): return float(stats[i].SelfKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d suicídio(s)" % int(pick[1])}
		"most_compressed":
			pick = _max_by(func(i): return float(stats[i].SquishKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d" % int(pick[1])}
		"gravedigger":
			pick = _max_by(func(i): return float(stats[i].GhostKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"special_delivery":
			pick = _max_by(func(i): return float(stats[i].BombKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d bomba(s)" % int(pick[1])}
		"nerves_of_steel":
			pick = _max_by(func(i): return float(stats[i].ArrowsClashed + stats[i].ArrowsSevered), 2.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.5, "label": "%d aparas" % int(pick[1])}
		"most_fashionable":
			pick = _max_by(func(i): return float(stats[i].HatsCollected), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d" % int(pick[1])}
		"william_tell":
			pick = _max_by(func(i): return float(stats[i].HatsShotOff), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"bottle_rocket":
			pick = _max_by(func(i): return float(stats[i].UltKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d poder(es)" % int(pick[1])}
		"bomb_squad":
			pick = _max_by(func(i): return float(stats[i].BombsDefused), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 7.0, "label": "%d" % int(pick[1])}
		"cause_and_effect":
			pick = _max_by(func(i): return float(stats[i].BombKills) if stats[i].ChestsOpened >= 1 else 0.0, 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d" % int(pick[1])}
		"bank_shot":
			pick = _max_by(func(i): return float(stats[i].MostBouncesLaserKill), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 7.0, "label": "%d ricochete(s)" % int(pick[1])}
		"green_thumb":
			pick = _max_by(func(i): return float(stats[i].BrambleKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"x_ray_vision":
			pick = _max_by(func(i): return float(stats[i].DrillKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"most_conductive":
			pick = _max_by(func(i): return float(stats[i].BoltKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"right_angle":
			pick = _max_by(func(i): return float(stats[i].MostBoltTurns), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 5.0, "label": "%d curva(s)" % int(pick[1])}
		"mastermind":
			pick = _max_by(func(i): return float(stats[i].TriggerKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d" % int(pick[1])}
		"web_of_lies":
			pick = _max_by(func(i): return float(stats[i].TriggerMinesWasted), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 3.0, "label": "%d" % int(pick[1])}
		"prism_warden":
			pick = _max_by(func(i): return float(stats[i].EnemyInPrismKills + stats[i].PrismKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 7.0, "label": "%d" % int(pick[1])}
		"caged_animal":
			pick = _max_by(func(i): return float(stats[i].DiedInPrism), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 4.0, "label": "%d" % int(pick[1])}
		"ally_oop":
			pick = _max_by(func(i): return float(stats[i].AllyPrismKills), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 7.0, "label": "%d" % int(pick[1])}
		"exorcist":
			pick = _max_by(func(i): return float(stats[i].GhostsKilled), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 7.0, "label": "%d" % int(pick[1])}
		"steak_in_mouth":
			pick = _max_by(func(i): return float(_miasma_kills[i]), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 6.0, "label": "%d na Cortina" % int(pick[1])}
		"mostly_harmless":
			pick = _max_by(func(i): return float(stats[i].get("_harmless_rounds", 0)), 1.0)
			if pick[0] >= 0: return {"player": pick[0], "strength": pick[1] * 2.0, "label": "%d round(s)" % int(pick[1])}
		"late_to_the_party":
			var slow_p := -1
			var slow_t := 0.0
			for i in stats.size():
				if stats[i].FastestKill > slow_t:
					slow_t = stats[i].FastestKill
					slow_p = i
			if slow_p >= 0 and slow_t >= 6.0:
				return {"player": slow_p, "strength": 2.0, "label": "%.1f s" % slow_t}
		"consolation_prize":
			if not fighters.is_empty():
				var low_p := 0
				var low_s: int = fighters[0].score
				for f: Dictionary in fighters:
					if f.score < low_s:
						low_s = f.score
						low_p = f.id
				return {"player": low_p, "strength": 1.0, "label": "%d pts" % low_s}
	return r


# --- Persistent Archives (`user://stats.json`) ----------------------------------

static func empty_archive() -> Dictionary:
	return {
		"version": 1,
		"matches_played": 0,
		"rounds_played": 0,
		"time_played_sec": 0.0,
		"wins_by_hero": {"mizu": 0, "storm": 0, "kazan": 0, "nyx": 0},
		"wins_by_mode": {"versus": 0, "last": 0, "headhunter": 0, "team_deathmatch": 0, "warlord": 0, "campaign": 0, "dark_world": 0},
		"plays_by_map": {},
		"totals": fresh_match_stats(),
		"kill_stats": fresh_kill_stats(),
		"awards_unlocked": {},
		"recent_matches": [],
	}


static func load_archive(path := STATS_FILE) -> Dictionary:
	var base := empty_archive()
	if not FileAccess.file_exists(path):
		return base
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return base
	for k: String in base:
		if not parsed.has(k):
			continue
		if base[k] is Dictionary and parsed[k] is Dictionary:
			base[k].merge(parsed[k], true)
		elif base[k] is int and (parsed[k] is int or parsed[k] is float):
			base[k] = int(parsed[k])
		elif base[k] is float and (parsed[k] is int or parsed[k] is float):
			base[k] = float(parsed[k])
		elif typeof(parsed[k]) == typeof(base[k]):
			base[k] = parsed[k]
	return base


static func save_archive(data: Dictionary, path := STATS_FILE) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Não foi possível salvar estatísticas em %s." % path)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true


static func record_match(state: Dictionary, match_awards: Array, tracker: Variant = null, path := STATS_FILE) -> Dictionary:
	var data := load_archive(path)
	data.matches_played = int(data.matches_played) + 1
	data.rounds_played = int(data.rounds_played) + maxi(1, int(state.get("round", 1)))
	data.time_played_sec = float(data.time_played_sec) + float(state.get("tick", 0)) * R.DT
	var map_id: String = str(state.get("map", "moss"))
	data.plays_by_map[map_id] = int(data.plays_by_map.get(map_id, 0)) + 1
	var mode_id: String = str(state.get("mode", "versus"))
	data.wins_by_mode[mode_id] = int(data.wins_by_mode.get(mode_id, 0)) + 1
	var winner: int = int(state.get("winner", -1))
	var fighters: Array = state.get("fighters", [])
	if winner >= 0 and winner < fighters.size():
		var hero: String = str(fighters[winner].get("hero", "mizu"))
		data.wins_by_hero[hero] = int(data.wins_by_hero.get(hero, 0)) + 1
	if tracker != null:
		for s: Dictionary in tracker.stats:
			for k: String in MATCH_STAT_FIELDS:
				if k == "FastestKill":
					var cur := float(data.totals.get(k, 0.0))
					var nxt := float(s.get(k, 0.0))
					if nxt > 0.0 and (cur <= 0.0 or nxt < cur):
						data.totals[k] = nxt
				elif k in ["LongestShot", "MostBouncesLaserKill", "MostBoltTurns"]:
					data.totals[k] = max(data.totals.get(k, 0), s.get(k, 0))
				else:
					data.totals[k] = data.totals.get(k, 0) + s.get(k, 0)
		for k: String in KILL_STAT_FIELDS:
			data.kill_stats[k] = int(data.kill_stats.get(k, 0)) + int(tracker.kill_stats.get(k, 0))
	for aw: Dictionary in match_awards:
		var aid: String = str(aw.get("id", ""))
		if not aid.is_empty():
			data.awards_unlocked[aid] = int(data.awards_unlocked.get(aid, 0)) + 1
	var scores: Array = []
	for f: Dictionary in fighters:
		scores.append({"id": f.id, "hero": f.hero, "score": f.score, "kills": f.kills})
	var entry := {
		"mode": mode_id,
		"map": map_id,
		"winner": winner,
		"rounds": int(state.get("round", 1)),
		"duration_sec": snappedf(float(state.get("tick", 0)) * R.DT, 0.1),
		"scores": scores,
		"top_award": match_awards[0].name if not match_awards.is_empty() else "",
	}
	var history: Array = data.recent_matches
	history.push_front(entry)
	while history.size() > MAX_HISTORY:
		history.pop_back()
	data.recent_matches = history
	save_archive(data, path)
	return data
