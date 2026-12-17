extends RefCounted

## Visual IDs belong to seats. Only base_hero() crosses into the simulation.
const DEV_ROSTER := ["mizu", "storm", "kaisa", "guts_3d2d", "guts_rig2d", "guts_vid2spr", "guts_dotomata", "guts_spritegen", "guts", "vyra", "ferro", "breu", "regente", "sol"]
const Maps := preload("res://sim/maps.gd")
const MAP_MODES := Maps.ECLIPSE + Maps.DEV_MAPS + Maps.ZENITE + ["nanobanana", "atual", "ice"]
const MAP_LABELS := {
	"eclipse_1": "Fase 1/4 · Muralhas",
	"eclipse_3": "Fase 2/4 · Rosácea",
	"eclipse_4": "Fase 3/4 · Abismo",
	"eclipse_5": "Fase 4/4 · Eclipse",
	"porto_das_lanternas": "Porto das Lanternas",
	"biblioteca_invertida": "Biblioteca Invertida",
	"deserto_de_sal": "Deserto de Sal",
	"torre_do_relogio": "Torre do Relógio",
	"minas_de_vidro": "Minas de Vidro",
	"cemiterio_de_navios": "Cemitério de Navios",
	"zenite_1": "Zênite 1/7 · Salão do Eclipse",
	"zenite_2": "Zênite 2/7 · Pátio das Colunas",
	"zenite_3": "Zênite 3/7 · Ponte dos Braseiros",
	"zenite_4": "Zênite 4/7 · Galeria dos Estandartes",
	"zenite_5": "Zênite 5/7 · Torre do Zênite",
	"zenite_6": "Zênite 6/7 · Câmara das Cinzas",
	"zenite_7": "Zênite 7/7 · Santuário do Sol Negro",
	"nanobanana": "Gelo · Nano Banana",
	"atual": "Salão de Gelo",
	"ice": "Fortaleza de Gelo",
}
const KNIGHT_PIPELINES := ["ferro", "breu", "guts", "kaisa", "guts_vid2spr", "guts_dotomata", "guts_spritegen", "guts_3d2d", "guts_rig2d"]
const KNIGHT_HD2X := ["guts_vid2spr", "guts_dotomata", "guts_spritegen", "guts_3d2d", "guts_rig2d"]
const KNIGHT_LABELS := {
	"ferro": "Ferro Negro",
	"breu": "Breu",
	"guts": "Guts",
	"kaisa": "Kai'Sa",
	"guts_vid2spr": "Guts · Video2Sprite",
	"guts_dotomata": "Guts · Dotomata",
	"guts_spritegen": "Guts · SpriteGen",
	"guts_3d2d": "Guts · 3D-2D",
	"guts_rig2d": "Guts · Rig2D",
}
const SFX_KITS := ["atual", "lol_yasuo", "lol_agua", "lol_sombra", "lol_arcade"]
const SFX_LABELS := {
	"atual": "Atual (Original)",
	"lol_yasuo": "LoL · Lâmina & Vento",
	"lol_agua": "LoL · Maré & Aço",
	"lol_sombra": "LoL · Sombra & Precisão",
	"lol_arcade": "LoL · Impacto Pesado",
}
const SFX_DESCRIPTIONS := {
	"atual": "Referência original do jogo para comparação direta A/B.",
	"lol_yasuo": "Estilo Yasuo/Yone: katana pesada, vento estéreo e bass-drop na Ultimate.",
	"lol_agua": "Estilo Nami/Nilah: corte hidro-pressurizado e onda colossal na Ultimate.",
	"lol_sombra": "Estilo Zed/Akali: aço sombrio seco, sub-grave tenso e precisão esports.",
	"lol_arcade": "Punch visceral máximo: sub-thump cinético e clareza brutal no PvP 4p.",
}

const ATLAS := preload("res://dev/cast/eclipse_atlas.gd").CLIPS
const BREU := preload("res://dev/cast/breu_atlas.gd").CLIPS
const GUTS := preload("res://dev/cast/guts_atlas.gd").CLIPS
const GUTS_VID2SPR := preload("res://dev/cast/guts_vid2spr_atlas.gd").CLIPS
const GUTS_DOTOMATA := preload("res://dev/cast/guts_dotomata_atlas.gd").CLIPS
const GUTS_SPRITEGEN := preload("res://dev/cast/guts_spritegen_atlas.gd").CLIPS
const GUTS_3D2D := preload("res://dev/cast/guts_3d2d_atlas.gd").CLIPS
const GUTS_RIG2D := preload("res://dev/cast/guts_rig2d_atlas.gd").CLIPS
const KAISA := preload("res://dev/cast/kaisa_atlas.gd").CLIPS
const VYRA_ATLAS := preload("res://dev/vyra/atlas.gd").CLIPS
const RegenteAtlas: GDScript = preload("res://dev/regente/atlas.gd")
const REGENTE_CLIPS := preload("res://dev/regente/atlas.gd").CLIPS
const SOL_CLIPS := preload("res://dev/sol/atlas.gd").CLIPS
static var _images := {}

static func base_hero(id: String) -> String:
	if id in KNIGHT_PIPELINES:
		return "knight"
	return id

static func label(id: String) -> String:
	return KNIGHT_LABELS.get(id, {"mizu":"Mizu", "storm":"Storm Dragon", "vyra":"Vyra", "regente":"Regente", "sol":"Sol"}.get(id, id))

static func sfx_label(kit_id: String) -> String:
	return SFX_LABELS.get(kit_id, SFX_LABELS["atual"])

static func for_pick(id: String) -> Dictionary:
	if id in KNIGHT_PIPELINES:
		return {"knight_pipeline": id}
	return {}

static func for_slot(opts: Dictionary, slot: int) -> Dictionary:
	var picks: Array = opts.get("picks", [])
	if slot < 0 or slot >= picks.size():
		return opts
	return opts.merged(for_pick(picks[slot]), true)

static func hints(pad: bool) -> String:
	if pad:
		return "[L3] Herói · [R3] Mapa · [View/Share] Kit SFX · [Start] Pausa"
	return "[1–4] Eclipse · [Z] Zênite · [Tab] Herói · [8] Kit SFX · [7] Faixa · [Esc] Pausa"



static func default_options() -> Dictionary:
	return {"map_mode": MAP_MODES[0], "knight_pipeline": KNIGHT_PIPELINES[0],
		"previous_choice": "ice", "show_banner": false, "picks": [], "sfx_kit": SFX_KITS[0]}


static func _image(path: String) -> Texture2D:
	if not _images.has(path):
		_images[path] = load(path)
	return _images[path]


static func unload() -> void:
	_images.clear()


## Only the two ice hall finishes share collision geometry. Landscape draws
## every Eclipse stage directly from its layout ID and broken-cell mask.
static func level_id(mode: String) -> String:
	return mode if mode == "ice" or mode in Maps.ECLIPSE or mode in Maps.DEV_MAPS or mode in Maps.ZENITE else "ice_hall"


static func arena_name(mode: String) -> String:
	if mode in Maps.ECLIPSE:
		return "Cidade do Eclipse"
	if mode in Maps.ZENITE:
		return "Cidadela do Zênite"
	return "Mapas em teste" if mode in Maps.DEV_MAPS else "Fortaleza de Gelo"


static func progression(mode: String, training: bool) -> String:
	if mode == "ice":
		return "Fortaleza de Gelo · 7 salões congelados"
	if mode in Maps.ZENITE:
		if training:
			return "Treino livre · Escolha qualquer fase"
		return "Duelo · Próxima rodada: " + MAP_LABELS[Maps.next_zenite(mode)]
	if mode not in Maps.ECLIPSE and mode not in Maps.DEV_MAPS:
		return "Treino livre · Salão congelado" if training else "Duelo · Salão congelado fixo"
	if training:
		return "Treino livre · Escolha qualquer fase"
	var next := Maps.next_eclipse(mode) if mode in Maps.ECLIPSE else Maps.next_dev_map(mode)
	return "Duelo · Próxima rodada: " + MAP_LABELS[next]


static func map_layers(opts: Dictionary) -> Array:
	if opts.get("map_mode") != "nanobanana":
		return []
	var base := "res://dev/maps/ice_hall/nanobanana_25d_"
	return [_image(base + "bg.png"), _image(base + "blocks.png")]


static func eclipse_asset(path: String) -> Texture2D:
	return _image(path)


static func knight_key(opts: Dictionary) -> String:
	var choice: String = opts.get("knight_pipeline", KNIGHT_PIPELINES[0])
	return choice if choice in KNIGHT_PIPELINES else KNIGHT_PIPELINES[0]


static func knight_texture(opts: Dictionary, _clip := "walk") -> Texture2D:
	return _image("res://dev/cast/knight_%s.png" % knight_key(opts))


static func knight_density(opts: Dictionary, _clip := "walk") -> float:
	if knight_key(opts) in KNIGHT_HD2X:
		return 2.0
	return 4.0


static func knight_clips(opts: Dictionary) -> Dictionary:
	match knight_key(opts):
		"breu": return BREU
		"guts": return GUTS
		"guts_vid2spr": return GUTS_VID2SPR
		"guts_dotomata": return GUTS_DOTOMATA
		"guts_spritegen": return GUTS_SPRITEGEN
		"guts_3d2d": return GUTS_3D2D
		"guts_rig2d": return GUTS_RIG2D
		"kaisa": return KAISA
		_: return ATLAS


static func portrait(opts: Dictionary) -> Texture2D:
	var key := knight_key(opts)
	return _image("res://dev/ui/%s.png" % ("eclipse" if key == "ferro" else key))


static func vyra_texture() -> Texture2D:
	return _image("res://dev/vyra/cast.png")


static func vyra_clips() -> Dictionary:
	return VYRA_ATLAS


static func vyra_portrait() -> Texture2D:
	return _image("res://dev/vyra/splash.png")


static func regente_texture() -> Texture2D:
	return RegenteAtlas.texture()


static func regente_clips() -> Dictionary:
	return REGENTE_CLIPS


static func regente_portrait() -> Texture2D:
	return RegenteAtlas.portrait_texture()


static func sol_texture() -> Texture2D:
	return _image("res://dev/sol/cast.png")


static func sol_clips() -> Dictionary:
	return SOL_CLIPS


static func sol_portrait() -> Texture2D:
	return _image("res://dev/sol/ui/sol.png")


static func select(opts: Dictionary, field: String, choice: String) -> Dictionary:
	if opts.get(field) == choice:
		return opts
	var next := opts.duplicate()
	if field == "map_mode":
		next.previous_choice = opts.map_mode
	next[field] = choice
	return next


static func cycle(opts: Dictionary, field: String, step := 1) -> Dictionary:
	var choices: Array = MAP_MODES if field == "map_mode" else (SFX_KITS if field == "sfx_kit" else KNIGHT_PIPELINES)
	var current: String = opts.get(field, choices[0])
	var index := posmod(choices.find(current) + step, choices.size())
	return select(opts, field, choices[index])


static func swap(opts: Dictionary) -> Dictionary:
	return select(opts, "map_mode", opts.previous_choice)
