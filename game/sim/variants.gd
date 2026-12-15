extends RefCounted

## Complete catalog and rule resolver for all 89 TowerFall MatchVariants,
## adapted to PT-BR for The Last Arrow. Supports Global toggles, Per-Player
## (Handicap) toggles, mutual-exclusion groups, and competitive/chaos presets.

const CATEGORIES := [
	{"id": "rules", "name": "Regras"},
	{"id": "treasure", "name": "Baús"},
	{"id": "arrows", "name": "Flechas"},
	{"id": "archers", "name": "Arqueiros"},
	{"id": "curses", "name": "Maldições"},
	{"id": "arena", "name": "Arena"},
	{"id": "items", "name": "Itens e Filtros"},
]

const PRESETS := [
	{"id": "default", "name": "Padrão", "desc": "Regras originais sem modificadores."},
	{"id": "tournament_1v1", "name": "Torneio 1v1", "desc": "Competitivo 1v1: sem equilíbrio, baús simétricos e sem orbes/bombas de baú."},
	{"id": "tournament_2v2", "name": "Torneio 2v2", "desc": "Competitivo 2v2: reviver aliado, baús simétricos e sem orbes/bombas."},
	{"id": "random_chaos", "name": "Caos Aleatório", "desc": "Sorteia 5 modificadores compatíveis para bagunçar a partida."},
	{"id": "clear", "name": "Limpar Tudo", "desc": "Desativa todos os modificadores globais e por jogador."},
]

const SPECIAL_ARROWS := [
	"bomb", "laser", "bramble", "drill", "bolt",
	"super_bomb", "feather", "trigger", "prism",
]

const ALL_LOOT := [
	"normal", "bolt", "bomb", "drill", "shield",
	"wings", "speed_boots", "mirror",
	"laser", "bramble", "super_bomb", "feather", "trigger", "prism",
]

const START_ARROW_MAP := {
	"StartWithBombArrows": "bomb",
	"StartWithLaserArrows": "laser",
	"StartWithBrambleArrows": "bramble",
	"StartWithDrillArrows": "drill",
	"StartWithBoltArrows": "bolt",
	"StartWithSuperBombArrows": "super_bomb",
	"StartWithFeatherArrows": "feather",
	"StartWithTriggerArrows": "trigger",
	"StartWithPrismArrows": "prism",
	"StartWithToyArrows": "toy",
}

const BAN_ITEM_MAP := {
	"shield": "NoShield",
	"wings": "NoWings",
	"speed_boots": "NoSpeedBoots",
	"mirror": "NoLookingGlass",
	"normal": "NoExtraArrows",
	"bomb": "NoBombArrows",
	"laser": "NoLaserArrows",
	"bramble": "NoBrambleArrows",
	"drill": "NoDrillArrows",
	"bolt": "NoBoltArrows",
	"super_bomb": "NoSuperBombArrows",
	"feather": "NoFeatherArrows",
	"trigger": "NoTriggerArrows",
	"prism": "NoPrismArrows",
	"dark_orb": "NoDarkOrb",
	"time_orb": "NoTimeOrb",
	"lava_orb": "NoLavaOrb",
	"space_orb": "NoSpaceOrb",
	"bomb_trap": "NoBomb",
}

## All 89 variants in canonical REA order (1..89), grouped in 7 categories.
const CATALOG := [
	# --- 1. Regras (7) ---
	{"index": 1, "id": "NoAutobalance", "cat": "rules", "per_player": false, "group": "autobalance",
		"name": "Sem Equilíbrio Automático", "desc": "Desativa vantagens de flechas e escudo para quem está atrás no placar."},
	{"index": 2, "id": "WeakAutobalance", "cat": "rules", "per_player": false, "group": "autobalance",
		"name": "Equilíbrio Leve", "desc": "Mantém flechas extras de compensação, mas remove escudos de vantagem."},
	{"index": 3, "id": "NoFriendlyFire", "cat": "rules", "per_player": false, "group": "",
		"name": "Sem Fogo Amigo", "desc": "Impede ferir a si mesmo ou companheiros de equipe."},
	{"index": 4, "id": "NoTimeLimit", "cat": "rules", "per_player": false, "group": "timelimit",
		"name": "Sem Limite de Tempo", "desc": "Desativa o cronômetro e o fechamento da Cortina."},
	{"index": 5, "id": "SuddenDeath", "cat": "rules", "per_player": false, "group": "timelimit",
		"name": "Morte Súbita", "desc": "Inicia o round já com a Cortina fechando desde o primeiro segundo."},
	{"index": 6, "id": "TeamRevive", "cat": "rules", "per_player": false, "group": "",
		"name": "Reviver Aliado", "desc": "Em Equipes, ficar 1,0 s sobre o aliado caído o traz de volta à luta."},
	{"index": 7, "id": "GunnStyle", "cat": "rules", "per_player": false, "group": "",
		"name": "Estilo Gunn", "desc": "Arqueiros suportam um golpe extra antes de cair (2 pontos de vida)."},

	# --- 2. Baús e Saque (8) ---
	{"index": 8, "id": "NoTreasure", "cat": "treasure", "per_player": false, "group": "treasure_rate",
		"name": "Sem Baús", "desc": "Nenhum baú de tesouro surge durante a partida."},
	{"index": 9, "id": "MaxTreasure", "cat": "treasure", "per_player": false, "group": "treasure_rate",
		"name": "Baús Máximos", "desc": "Todos os pontos de baú surgem rapidamente em todo round."},
	{"index": 10, "id": "AlwaysBigTreasure", "cat": "treasure", "per_player": false, "group": "",
		"name": "Sempre Baú Grande", "desc": "Todo baú entrega um pacote triplo de recompensas."},
	{"index": 11, "id": "BottomlessTreasure", "cat": "treasure", "per_player": false, "group": "treasure_rate",
		"name": "Baús Sem Fundo", "desc": "Baús fecham e reabrem infinitamente com novos itens."},
	{"index": 12, "id": "BombChests", "cat": "treasure", "per_player": false, "group": "",
		"name": "Baús Explosivos", "desc": "Todos os baús da arena são armadilhas explosivas."},
	{"index": 13, "id": "SymmetricalTreasure", "cat": "treasure", "per_player": false, "group": "",
		"name": "Baús Simétricos", "desc": "Todos os baús de um round oferecem exatamente o mesmo item."},
	{"index": 14, "id": "ShowTreasureSpawns", "cat": "treasure", "per_player": false, "group": "",
		"name": "Revelar Baús", "desc": "Revela o conteúdo de cada baú antes mesmo de abri-lo."},
	{"index": 15, "id": "TreasureDraft", "cat": "treasure", "per_player": false, "group": "",
		"name": "Escolha de Tesouro", "desc": "No início de cada round, cada arqueiro recebe um item sorteado."},

	# --- 3. Flechas (22) ---
	{"index": 16, "id": "NoArrows", "cat": "arrows", "per_player": true, "group": "ammo_count",
		"name": "Sem Flechas", "desc": "Começa com 0 flechas — vença no pisão, golpe ou saque."},
	{"index": 17, "id": "SingleArrow", "cat": "arrows", "per_player": true, "group": "ammo_count",
		"name": "A Última Flecha", "desc": "Começa com apenas 1 flecha na aljava."},
	{"index": 18, "id": "MaxArrows", "cat": "arrows", "per_player": true, "group": "ammo_count",
		"name": "Aljava Cheia", "desc": "Começa com a aljava no limite máximo (6 flechas)."},
	{"index": 19, "id": "RegeneratingArrows", "cat": "arrows", "per_player": true, "group": "",
		"name": "Flechas Regenerativas", "desc": "Com a aljava vazia, gera 1 flecha automaticamente após 1,5 s."},
	{"index": 20, "id": "SecretArrows", "cat": "arrows", "per_player": false, "group": "",
		"name": "Aljava Oculta", "desc": "Esconde os indicadores visuais de flechas dos arqueiros."},
	{"index": 21, "id": "StartWithBombArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Bomba", "desc": "Substitui as flechas iniciais por Flechas Bomba."},
	{"index": 22, "id": "StartWithLaserArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Laser", "desc": "Substitui as flechas iniciais por Flechas Laser ricocheteantes."},
	{"index": 23, "id": "StartWithBrambleArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Espinho", "desc": "Substitui as flechas iniciais por Flechas Espinho."},
	{"index": 24, "id": "StartWithDrillArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Broca", "desc": "Substitui as flechas iniciais por Flechas Broca perfurantes."},
	{"index": 25, "id": "StartWithBoltArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Raio", "desc": "Substitui as flechas iniciais por Flechas Raio elétricas."},
	{"index": 26, "id": "StartWithSuperBombArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Superbomba", "desc": "Substitui as flechas iniciais por Flechas Superbomba."},
	{"index": 27, "id": "StartWithFeatherArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Pena", "desc": "Substitui as flechas iniciais por Flechas Pena ultravelozes."},
	{"index": 28, "id": "StartWithTriggerArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Gatilho", "desc": "Substitui as flechas iniciais por Flechas Gatilho detonáveis."},
	{"index": 29, "id": "StartWithPrismArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Prisma", "desc": "Substitui as flechas iniciais por Flechas Prisma cristalinas."},
	{"index": 30, "id": "StartWithRandomArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Flechas Iniciais Aleatórias", "desc": "Cada round sorteia um tipo especial de flecha inicial."},
	{"index": 31, "id": "StartWithToyArrows", "cat": "arrows", "per_player": true, "group": "start_arrow",
		"name": "Começar com Ventosa", "desc": "Começa com Flechas Ventosa não letais que empurram rivais."},
	{"index": 32, "id": "InfiniteLasers", "cat": "arrows", "per_player": false, "group": "",
		"name": "Lasers Infinitos", "desc": "Flechas Laser ricocheteiam sem limite de batidas."},
	{"index": 33, "id": "InfiniteDrills", "cat": "arrows", "per_player": false, "group": "",
		"name": "Brocas Infinitas", "desc": "Flechas Broca atravessam paredes infinitamente."},
	{"index": 34, "id": "InfiniteBrambles", "cat": "arrows", "per_player": false, "group": "",
		"name": "Espinhos Eternos", "desc": "Espinhos criados por Flechas Espinho duram o round inteiro."},
	{"index": 35, "id": "NoSeekingArrows", "cat": "arrows", "per_player": true, "group": "seeking",
		"name": "Sem Magnetismo", "desc": "Desativa completamente a curva teleguiada das flechas."},
	{"index": 36, "id": "SuperSeekingArrows", "cat": "arrows", "per_player": true, "group": "seeking",
		"name": "Super Magnetismo", "desc": "Dobra o alcance e a força de teleguiamento das flechas."},
	{"index": 37, "id": "AntiGravityArrows", "cat": "arrows", "per_player": true, "group": "",
		"name": "Flechas Antigravidade", "desc": "Flechas voam em linha reta para sempre, sem gravidade."},

	# --- 4. Arqueiros (21) ---
	{"index": 38, "id": "StartWithShields", "cat": "archers", "per_player": true, "group": "",
		"name": "Começar com Escudo", "desc": "Inicia cada round protegido por um Escudo Arcano."},
	{"index": 39, "id": "RegeneratingShields", "cat": "archers", "per_player": true, "group": "",
		"name": "Escudo Regenerativo", "desc": "O escudo se reconstrói 4,0 s após ser quebrado."},
	{"index": 40, "id": "StartWithWings", "cat": "archers", "per_player": true, "group": "",
		"name": "Começar com Asas", "desc": "Inicia com Asas da Fenda para voar batendo asas no ar."},
	{"index": 41, "id": "StartWithSpeedBoots", "cat": "archers", "per_player": true, "group": "",
		"name": "Começar com Botas Velozes", "desc": "Inicia com +40% de velocidade de corrida."},
	{"index": 42, "id": "StartInvisible", "cat": "archers", "per_player": true, "group": "",
		"name": "Arqueiros Invisíveis", "desc": "Inicia sob efeito furtivo de invisibilidade parcial."},
	{"index": 43, "id": "StealthArchers", "cat": "archers", "per_player": true, "group": "",
		"name": "Arqueiros Furtivos", "desc": "Não emite halo de luz em arenas tomadas pela escuridão."},
	{"index": 44, "id": "DoubleJumping", "cat": "archers", "per_player": true, "group": "",
		"name": "Pulo Duplo", "desc": "Concede um segundo pulo no meio do ar."},
	{"index": 45, "id": "ExplodingCorpses", "cat": "archers", "per_player": true, "group": "",
		"name": "Corpos Explosivos", "desc": "Cadáveres explodem automaticamente logo após a queda."},
	{"index": 46, "id": "TriggerCorpses", "cat": "archers", "per_player": true, "group": "",
		"name": "Corpos Detonáveis", "desc": "Segure o botão de disparo após morrer para detonar seu corpo."},
	{"index": 47, "id": "ReturnAsGhosts", "cat": "archers", "per_player": true, "group": "",
		"name": "Retornar como Fantasma", "desc": "Mortos voltam como fantasmas atravessando paredes para se vingar."},
	{"index": 48, "id": "CorpsesDropArrows", "cat": "archers", "per_player": false, "group": "",
		"name": "Corpos Soltam Flechas", "desc": "Arqueiros caídos espalham suas flechas pela arena."},
	{"index": 49, "id": "Encumbrance", "cat": "archers", "per_player": true, "group": "",
		"name": "Peso da Aljava", "desc": "Cada flecha carregada reduz a velocidade de corrida."},
	{"index": 50, "id": "SmallQuivers", "cat": "archers", "per_player": true, "group": "quiver",
		"name": "Aljava Pequena", "desc": "Reduz o limite da aljava de 6 para 3 flechas."},
	{"index": 51, "id": "NoQuivers", "cat": "archers", "per_player": true, "group": "quiver",
		"name": "Sem Aljava", "desc": "Reduz o limite da aljava para apenas 1 flecha."},
	{"index": 52, "id": "NoDodging", "cat": "archers", "per_player": true, "group": "dodge",
		"name": "Sem Esquiva", "desc": "Desativa completamente a esquiva e a captura aérea."},
	{"index": 53, "id": "SuperDodging", "cat": "archers", "per_player": true, "group": "dodge",
		"name": "Super Esquiva", "desc": "Esquiva 1,8× mais rápida e longa."},
	{"index": 54, "id": "ClumsyArchers", "cat": "archers", "per_player": true, "group": "",
		"name": "Arqueiros Desastrados", "desc": "Derruba 1 flecha da aljava toda vez que esquiva."},
	{"index": 55, "id": "ShowDodgeCooldown", "cat": "archers", "per_player": false, "group": "",
		"name": "Exibir Recarga da Esquiva", "desc": "Mostra barra de recarga da esquiva sobre o arqueiro."},
	{"index": 56, "id": "FreeAiming", "cat": "archers", "per_player": true, "group": "",
		"name": "Mira Livre 360°", "desc": "Troca o travamento em 8 direções por mira livre em 360°."},
	{"index": 57, "id": "NoSlipping", "cat": "archers", "per_player": true, "group": "traction",
		"name": "Sem Escorregar", "desc": "Anula o baixo atrito do gelo, dando firmeza total."},
	{"index": 58, "id": "SlipperyFloors", "cat": "archers", "per_player": false, "group": "traction",
		"name": "Chão de Gelo", "desc": "Transforma todos os pisos da arena em gelo escorregadio."},

	# --- 5. Maldições (3) ---
	{"index": 59, "id": "CursedBows", "cat": "curses", "per_player": true, "group": "",
		"name": "Arcos Amaldiçoados", "desc": "Tentar disparar com a aljava vazia elimina o próprio arqueiro!"},
	{"index": 60, "id": "CursedDodges", "cat": "curses", "per_player": true, "group": "",
		"name": "Esquiva Amaldiçoada", "desc": "Esquivar sem capturar flecha nem fazer pisão elimina o arqueiro!"},
	{"index": 61, "id": "BigHeads", "cat": "curses", "per_player": true, "group": "",
		"name": "Cabeções", "desc": "Cabeça gigante: efeito cômico e pisões muito mais fáceis."},

	# --- 6. Arena (7) ---
	{"index": 62, "id": "NoHazards", "cat": "arena", "per_player": false, "group": "",
		"name": "Sem Armadilhas", "desc": "Desativa gelo quebradiço, lava e perigos ambientais."},
	{"index": 63, "id": "AlwaysDark", "cat": "arena", "per_player": false, "group": "",
		"name": "Escuridão Permanente", "desc": "A arena mergulha no escuro durante todo o round."},
	{"index": 64, "id": "SlowTime", "cat": "arena", "per_player": false, "group": "",
		"name": "Tempo Lento", "desc": "Toda a partida acontece em câmera lenta (0,5×)."},
	{"index": 65, "id": "AlwaysLava", "cat": "arena", "per_player": false, "group": "",
		"name": "Lava Permanente", "desc": "Uma maré de lava letal permanece ativa na base da arena."},
	{"index": 66, "id": "AlwaysScrolling", "cat": "arena", "per_player": false, "group": "",
		"name": "Mundo em Movimento", "desc": "A arena desliza continuamente pelo portal das bordas."},
	{"index": 67, "id": "OffsetWorld", "cat": "arena", "per_player": false, "group": "",
		"name": "Mundo Deslocado", "desc": "Desloca o enquadramento sobre a costura da arena."},
	{"index": 68, "id": "DarkPortals", "cat": "arena", "per_player": false, "group": "",
		"name": "Portais Sombrios", "desc": "Portais invocam espíritos hostis no meio do duelo."},

	# --- 7. Itens e Filtros (21) ---
	{"index": 69, "id": "IgnoreTowerItemSet", "cat": "items", "per_player": false, "group": "",
		"name": "Liberar Todos os Itens", "desc": "Ignora o filtro da arena e libera todos os itens nos baús."},
	{"index": 70, "id": "ArrowShuffle", "cat": "items", "per_player": false, "group": "",
		"name": "Sorteio de Flechas", "desc": "Sorteia 2 tipos de flechas especiais por partida para os baús."},
	{"index": 71, "id": "NoShield", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Escudo", "desc": "Remove Escudo Arcano dos baús."},
	{"index": 72, "id": "NoWings", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Asas", "desc": "Remove Asas da Fenda dos baús."},
	{"index": 73, "id": "NoSpeedBoots", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Botas Velozes", "desc": "Remove Botas Velozes dos baús."},
	{"index": 74, "id": "NoLookingGlass", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Espelho Sombrio", "desc": "Remove Espelho Sombrio dos baús."},
	{"index": 75, "id": "NoExtraArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Aljava Extra", "desc": "Remove +2 Flechas normais dos baús."},
	{"index": 76, "id": "NoBombArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Bomba", "desc": "Remove Flechas Bomba dos baús."},
	{"index": 77, "id": "NoLaserArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Laser", "desc": "Remove Flechas Laser dos baús."},
	{"index": 78, "id": "NoBrambleArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Espinho", "desc": "Remove Flechas Espinho dos baús."},
	{"index": 79, "id": "NoDrillArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Broca", "desc": "Remove Flechas Broca dos baús."},
	{"index": 80, "id": "NoBoltArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Raio", "desc": "Remove Flechas Raio dos baús."},
	{"index": 81, "id": "NoSuperBombArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Superbomba", "desc": "Remove Flechas Superbomba dos baús."},
	{"index": 82, "id": "NoFeatherArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Pena", "desc": "Remove Flechas Pena dos baús."},
	{"index": 83, "id": "NoTriggerArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Gatilho", "desc": "Remove Flechas Gatilho dos baús."},
	{"index": 84, "id": "NoPrismArrows", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Flecha Prisma", "desc": "Remove Flechas Prisma dos baús."},
	{"index": 85, "id": "NoDarkOrb", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Orbe das Trevas", "desc": "Remove Orbe das Trevas dos baús."},
	{"index": 86, "id": "NoTimeOrb", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Orbe do Tempo", "desc": "Remove Orbe do Tempo dos baús."},
	{"index": 87, "id": "NoLavaOrb", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Orbe de Magma", "desc": "Remove Orbe de Magma dos baús."},
	{"index": 88, "id": "NoSpaceOrb", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Orbe do Vazio", "desc": "Remove Orbe do Vazio dos baús."},
	{"index": 89, "id": "NoBomb", "cat": "items", "per_player": false, "group": "",
		"name": "Banir Baú Bomba", "desc": "Remove Baús Armadilha dos baús."},
]

static var _by_id: Dictionary = {}
static var _by_cat: Dictionary = {}


static func _ensure_index() -> void:
	if not _by_id.is_empty():
		return
	for cat: Dictionary in CATEGORIES:
		_by_cat[cat.id] = []
	for item: Dictionary in CATALOG:
		_by_id[item.id] = item
		_by_cat[item.cat].append(item)


static func find(id: String) -> Dictionary:
	_ensure_index()
	return _by_id.get(id, {})


static func has_variant(id: String) -> bool:
	_ensure_index()
	return _by_id.has(id)


static func by_category(cat_id: String) -> Array:
	_ensure_index()
	return _by_cat.get(cat_id, [])


static func empty() -> Dictionary:
	return {"global": {}, "players": {}}


static func normalize(raw: Variant) -> Dictionary:
	_ensure_index()
	var out := empty()
	if not raw is Dictionary:
		return out
	var g: Variant = raw.get("global", {})
	if g is Dictionary:
		for k: Variant in g:
			if k is String and _by_id.has(k) and bool(g[k]):
				out.global[k] = true
	var p: Variant = raw.get("players", {})
	if p is Dictionary:
		for k: Variant in p:
			if not (k is String and _by_id.has(k) and _by_id[k].per_player):
				continue
			var arr: Variant = p[k]
			if arr is Array:
				var mask := [false, false, false, false]
				var any_on := false
				for i in mini(4, arr.size()):
					mask[i] = bool(arr[i])
					any_on = any_on or mask[i]
				if any_on:
					out.players[k] = mask
	# Also accept flat dict format {"BigHeads": true, ...} for ergonomic tests.
	for k: Variant in raw:
		if k is String and k not in ["global", "players"] and _by_id.has(k) and bool(raw[k]):
			out.global[k] = true
	return out


static func is_global(cfg: Dictionary, id: String) -> bool:
	if cfg.is_empty():
		return false
	var g: Variant = cfg.get("global")
	return g is Dictionary and bool(g.get(id, false))


static func is_player(cfg: Dictionary, id: String, player_id: int) -> bool:
	if cfg.is_empty() or player_id < 0 or player_id >= 4:
		return false
	var p: Variant = cfg.get("players")
	if not p is Dictionary or not p.has(id):
		return false
	var arr: Array = p[id]
	return player_id < arr.size() and bool(arr[player_id])


static func is_active(cfg: Dictionary, id: String, player_id := -1) -> bool:
	if cfg.is_empty():
		return false
	if is_global(cfg, id):
		return true
	if player_id >= 0:
		return is_player(cfg, id, player_id)
	return false


static func any_player_active(cfg: Dictionary, id: String) -> bool:
	if is_global(cfg, id):
		return true
	var p: Variant = cfg.get("players")
	if p is Dictionary and p.has(id):
		for flag: Variant in p[id]:
			if bool(flag):
				return true
	return false


static func count_active(cfg: Dictionary) -> int:
	if cfg.is_empty():
		return 0
	var seen := {}
	var g: Variant = cfg.get("global")
	if g is Dictionary:
		for k: String in g:
			if bool(g[k]):
				seen[k] = true
	var p: Variant = cfg.get("players")
	if p is Dictionary:
		for k: String in p:
			var arr: Array = p[k]
			for flag: Variant in arr:
				if bool(flag):
					seen[k] = true
					break
	return seen.size()


static func active_list(cfg: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for item: Dictionary in CATALOG:
		if any_player_active(cfg, item.id):
			out.append(item.id)
	return out


static func _clear_group_global(cfg: Dictionary, id: String) -> void:
	var meta := find(id)
	var grp: String = meta.get("group", "")
	if grp.is_empty():
		return
	for item: Dictionary in CATALOG:
		if item.id != id and item.group == grp:
			cfg.global.erase(item.id)


static func _clear_group_player(cfg: Dictionary, id: String, player_id: int) -> void:
	var meta := find(id)
	var grp: String = meta.get("group", "")
	if grp.is_empty():
		return
	for item: Dictionary in CATALOG:
		if item.id != id and item.group == grp and cfg.players.has(item.id):
			var arr: Array = cfg.players[item.id]
			arr[player_id] = false
			if not arr.any(func(v): return bool(v)):
				cfg.players.erase(item.id)


static func toggle_global(cfg: Dictionary, id: String) -> Dictionary:
	var out := normalize(cfg)
	if not has_variant(id):
		return out
	if out.global.get(id, false):
		out.global.erase(id)
	else:
		_clear_group_global(out, id)
		out.global[id] = true
		# Global supersedes per-player entries for the same variant.
		out.players.erase(id)
	return out


static func toggle_player(cfg: Dictionary, id: String, player_id: int) -> Dictionary:
	var out := normalize(cfg)
	var meta := find(id)
	if meta.is_empty() or not meta.per_player or player_id < 0 or player_id >= 4:
		return out
	if out.global.get(id, false):
		# Convert global ON into per-player mask excluding this player.
		out.global.erase(id)
		var mask := [true, true, true, true]
		mask[player_id] = false
		out.players[id] = mask
		return out
	var arr: Array = out.players.get(id, [false, false, false, false]).duplicate()
	arr[player_id] = not arr[player_id]
	if arr[player_id]:
		_clear_group_player(out, id, player_id)
		out.players[id] = arr
	else:
		if arr.any(func(v): return bool(v)):
			out.players[id] = arr
		else:
			out.players.erase(id)
	return out


static func apply_preset(preset_id: String, seed_value := 0) -> Dictionary:
	var out := empty()
	match preset_id:
		"default", "clear":
			return out
		"tournament_1v1":
			for id: String in ["NoAutobalance", "SymmetricalTreasure", "ShowTreasureSpawns",
					"NoBomb", "NoDarkOrb", "NoTimeOrb", "NoLavaOrb", "NoSpaceOrb"]:
				out.global[id] = true
			return out
		"tournament_2v2":
			for id: String in ["NoAutobalance", "SymmetricalTreasure", "TeamRevive",
					"NoBomb", "NoDarkOrb", "NoTimeOrb", "NoLavaOrb", "NoSpaceOrb"]:
				out.global[id] = true
			return out
		"random_chaos":
			var rng := RandomNumberGenerator.new()
			if seed_value != 0:
				rng.seed = seed_value
			else:
				rng.randomize()
			var pool: Array = []
			for item: Dictionary in CATALOG:
				if item.cat != "items" and item.id != "NoArrows" and item.id != "NoTimeLimit":
					pool.append(item.id)
			var picked := 0
			var tries := 0
			while picked < 5 and tries < 60 and not pool.is_empty():
				tries += 1
				var idx := rng.randi_range(0, pool.size() - 1)
				var chosen: String = pool[idx]
				pool.remove_at(idx)
				out = toggle_global(out, chosen)
				picked = count_active(out)
			return out
	return out


static func quiver_limit(cfg: Dictionary, player_id: int) -> int:
	if is_active(cfg, "NoQuivers", player_id):
		return 1
	if is_active(cfg, "SmallQuivers", player_id):
		return 3
	return 6


static func starting_ammo_count(cfg: Dictionary, mode: String, player_id: int) -> int:
	var limit := quiver_limit(cfg, player_id)
	if is_active(cfg, "NoArrows", player_id):
		return 0
	if is_active(cfg, "SingleArrow", player_id) or mode == "last":
		return mini(1, limit)
	if is_active(cfg, "MaxArrows", player_id):
		return limit
	return mini(3, limit)


static func starting_arrow_kind(cfg: Dictionary, player_id: int, round_random_kind: String) -> String:
	if is_active(cfg, "StartWithRandomArrows", player_id):
		return round_random_kind if not round_random_kind.is_empty() else "bomb"
	for v_id: String in START_ARROW_MAP:
		if is_active(cfg, v_id, player_id):
			return START_ARROW_MAP[v_id]
	return "normal"


static func is_item_banned(cfg: Dictionary, kind: String) -> bool:
	var ban_id: String = BAN_ITEM_MAP.get(kind, "")
	return not ban_id.is_empty() and is_global(cfg, ban_id)


static func allowed_loot(cfg: Dictionary, base_pool: Array, shuffled_arrows: Array = []) -> Array:
	var pool: Array = ALL_LOOT.duplicate() if is_global(cfg, "IgnoreTowerItemSet") else base_pool.duplicate()
	if is_global(cfg, "ArrowShuffle") and not shuffled_arrows.is_empty():
		var filtered_shuffle: Array = []
		for item: String in pool:
			if item not in SPECIAL_ARROWS:
				filtered_shuffle.append(item)
		for kind: String in shuffled_arrows:
			if kind not in filtered_shuffle:
				filtered_shuffle.append(kind)
		pool = filtered_shuffle
	var out: Array = []
	for item: String in pool:
		if not is_item_banned(cfg, item):
			out.append(item)
	return out
