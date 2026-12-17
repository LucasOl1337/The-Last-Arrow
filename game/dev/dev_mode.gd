extends RefCounted

## Visual IDs belong to seats. Only base_hero() crosses into the simulation.
const DEV_ROSTER := ["mizu", "storm", "guts", "grifo", "vyra", "ferro", "breu", "onix", "cinza", "orla6", "orla16",
	"isa_brasa", "isa_musgo", "isa_sol", "isa_ameixa", "isa_coral", "isa_cinza", "isa_ambar", "isa_veneno", "isa_rubi", "isa_ferrugem"]
const Maps := preload("res://sim/maps.gd")
const MAP_MODES := Maps.ECLIPSE + Maps.DEV_MAPS + ["nanobanana", "atual", "ice"]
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
	"nanobanana": "Gelo · Nano Banana",
	"atual": "Salão de Gelo",
	"ice": "Fortaleza de Gelo",
}
const ORLA := ["orla6", "orla16"]
const KNIGHT_PIPELINES := ["ferro", "breu", "onix", "cinza"] + ORLA + ["grifo", "guts"]
const KNIGHT_LABELS := {"ferro": "Ferro Negro", "breu": "Breu", "onix": "Ônix", "cinza": "Cinza Lunar",
	"orla6": "Orla · Ilustrada", "orla16": "Orla · Articulada", "grifo": "Grifo", "guts": "Guts"}
const ISA_ARCHERS := ["brasa", "musgo", "sol", "ameixa", "coral", "cinza", "ambar", "veneno", "rubi", "ferrugem"]
const ISA_LABELS := {
	"brasa": "Brasa", "musgo": "Musgo", "sol": "Sol", "ameixa": "Ameixa", "coral": "Coral",
	"cinza": "Cinza", "ambar": "Âmbar", "veneno": "Veneno", "rubi": "Rubi", "ferrugem": "Ferrugem",
}
const ISA_TINTS := {
	"brasa": Color("ff5a36"), "musgo": Color("6ec856"), "sol": Color("f2c94c"), "ameixa": Color("a864ff"),
	"coral": Color("ff7ea8"), "cinza": Color("cfd6dc"), "ambar": Color("e09145"), "veneno": Color("8ce838"),
	"rubi": Color("e83850"), "ferrugem": Color("d97036"),
}

const ATLAS := preload("res://dev/cast/eclipse_atlas.gd").CLIPS
const BREU := preload("res://dev/cast/breu_atlas.gd").CLIPS
const ONIX := preload("res://dev/cast/onix_atlas.gd").CLIPS
const GRIFO := preload("res://dev/cast/grifo_atlas.gd").CLIPS
const GUTS := preload("res://dev/cast/guts_atlas.gd").CLIPS
const ISA_ATLAS := preload("res://dev/isa/atlas.gd").CLIPS
const VYRA_ATLAS := preload("res://dev/vyra/atlas.gd").CLIPS
static var _images := {}

static func base_hero(id: String) -> String:
	if id in KNIGHT_PIPELINES:
		return "knight"
	if id.begins_with("isa_"):
		return "isa"
	return id

static func label(id: String) -> String:
	if id.begins_with("isa_"):
		return ISA_LABELS[id.trim_prefix("isa_")]
	if id in ORLA:
		return "Orla · 6" if id == ORLA[0] else "Orla · 16"
	return KNIGHT_LABELS.get(id, {"mizu":"Mizu", "storm":"Storm Dragon", "vyra":"Vyra"}.get(id, id))

static func for_pick(id: String) -> Dictionary:
	if id in KNIGHT_PIPELINES:
		return {"knight_pipeline": id}
	if id.begins_with("isa_"):
		return {"isa_archer": id.trim_prefix("isa_")}
	return {}

static func for_slot(opts: Dictionary, slot: int) -> Dictionary:
	var picks: Array = opts.get("picks", [])
	if slot < 0 or slot >= picks.size():
		return opts
	return opts.merged(for_pick(picks[slot]), true)

static func hints(pad: bool) -> String:
	if pad:
		return "[L3] Próximo personagem · [R3] Próximo mapa · [Share/View] Faixa · [Start] Pausa"
	return "[1–4] Eclipse · [N/O] Gelo · [Tab] Próximo personagem · [7] Faixa · [Esc] Pausa"



static func default_options() -> Dictionary:
	return {"map_mode": MAP_MODES[0], "knight_pipeline": KNIGHT_PIPELINES[0],
		"isa_archer": ISA_ARCHERS[0],
		"previous_choice": "ice", "show_banner": false, "picks": []}


static func _image(path: String) -> Texture2D:
	if not _images.has(path):
		_images[path] = load(path)
	return _images[path]


static func unload() -> void:
	_images.clear()


## Only the two ice hall finishes share collision geometry. Landscape draws
## every Eclipse stage directly from its layout ID and broken-cell mask.
static func level_id(mode: String) -> String:
	return mode if mode == "ice" or mode in Maps.ECLIPSE or mode in Maps.DEV_MAPS else "ice_hall"


static func arena_name(mode: String) -> String:
	if mode in Maps.ECLIPSE:
		return "Cidade do Eclipse"
	return "Mapas em teste" if mode in Maps.DEV_MAPS else "Fortaleza de Gelo"


static func progression(mode: String, training: bool) -> String:
	if mode == "ice":
		return "Fortaleza de Gelo · 7 salões congelados"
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


# Orla is a locomotion study. Keep every other action on the original Ferro atlas.
static var _orla_clips := {}

static func _orla_sequence(start: int, count: int) -> Array:
	var frames := []
	for i in range(start, start + count):
		frames.append([i % 6 * 328, floori(i / 6.0) * 328, 328, 328, 164, 292])
	return frames

static func _orla_set(key: String) -> Dictionary:
	if not _orla_clips.has(key):
		var clips := ATLAS.duplicate()
		clips.walk = _orla_sequence(0, 6) if key == ORLA[0] else _orla_sequence(6, 16)
		clips.idle = _orla_sequence(22, 8)
		clips.ult_walk = clips.walk
		clips.ult_idle = clips.idle
		_orla_clips[key] = clips
	return _orla_clips[key]

static func orla_pose(clip: String) -> bool:
	return clip in ["walk", "run", "idle", "ult", "ult_idle", "ult_walk"]

static func knight_texture(opts: Dictionary, clip := "walk") -> Texture2D:
	var key := knight_key(opts)
	if key in ORLA:
		if orla_pose(clip):
			return _image("res://dev/cast/orla.png")
		key = "ferro"
	return _image("res://dev/cast/knight_%s.png" % key)


static func knight_density(opts: Dictionary, clip := "walk") -> float:
	var key := knight_key(opts)
	if key == "guts" or (key in ORLA and orla_pose(clip)):
		return 4.0
	return 2.0


static func knight_clips(opts: Dictionary) -> Dictionary:
	match knight_key(opts):
		"breu": return BREU
		"onix": return ONIX
		"grifo": return GRIFO
		"guts": return GUTS
		"orla6", "orla16": return _orla_set(knight_key(opts))
		_: return ATLAS


static func portrait(opts: Dictionary) -> Texture2D:
	var key := knight_key(opts)
	if key in ORLA:
		return _image("res://dev/ui/orla.png")
	return _image("res://dev/ui/%s.png" % ("eclipse" if key == "ferro" else key))


static func isa_key(opts: Dictionary) -> String:
	var choice: String = opts.get("isa_archer", ISA_ARCHERS[0])
	return choice if choice in ISA_ARCHERS else ISA_ARCHERS[0]


static func isa_label(opts: Dictionary) -> String:
	return ISA_LABELS[isa_key(opts)]


static func isa_tint(opts: Dictionary) -> Color:
	return ISA_TINTS[isa_key(opts)]


static func isa_texture() -> Texture2D:
	return _image("res://dev/isa/cast.png")


static func isa_clips(opts: Dictionary) -> Dictionary:
	return ISA_ATLAS[isa_key(opts)]


static func isa_portrait(opts: Dictionary) -> Texture2D:
	return _image("res://dev/isa/ui/%s.png" % isa_key(opts))


static func vyra_texture() -> Texture2D:
	return _image("res://dev/vyra/cast.png")


static func vyra_clips() -> Dictionary:
	return VYRA_ATLAS


static func vyra_portrait() -> Texture2D:
	return _image("res://dev/vyra/splash.png")


static func select(opts: Dictionary, field: String, choice: String) -> Dictionary:
	if opts.get(field) == choice:
		return opts
	var next := opts.duplicate()
	if field == "map_mode":
		next.previous_choice = opts.map_mode
	next[field] = choice
	return next


static func cycle(opts: Dictionary, field: String, step := 1) -> Dictionary:
	var choices: Array = MAP_MODES if field == "map_mode" else (ISA_ARCHERS if field == "isa_archer" else KNIGHT_PIPELINES)
	var current: String = opts.get(field, choices[0])
	var index := posmod(choices.find(current) + step, choices.size())
	return select(opts, field, choices[index])


static func swap(opts: Dictionary) -> Dictionary:
	return select(opts, "map_mode", opts.previous_choice)
