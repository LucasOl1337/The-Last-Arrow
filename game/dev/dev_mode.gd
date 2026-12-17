extends RefCounted

## Only the laboratory loads these texture sets. The axes are independent:
## comparing a map never swaps the player's artwork (and vice versa).
const DEV_ROSTER := ["mizu", "storm", "knight", "vyra", "isa"]
const Maps := preload("res://sim/maps.gd")
const MAP_MODES := Maps.ECLIPSE + Maps.DEV_MAPS + ["nanobanana", "atual"]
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
	"nanobanana": "Nano Banana 3 · Original",
	"atual": "Mapa oficial",
}
const ORLA := ["orla6", "orla16"]
const KNIGHT_PIPELINES := ["ferro", "breu", "onix", "cinza"] + ORLA + ["grifo"]
const KNIGHT_LABELS := {"ferro": "Ferro Negro", "breu": "Breu", "onix": "Ônix", "cinza": "Cinza Lunar",
	"orla6": "Orla · Ilustrada", "orla16": "Orla · Articulada", "grifo": "Grifo"}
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
# The two finishes of the warden are one cast member, not separate designs.
const ATLAS := preload("res://dev/cast/eclipse_atlas.gd").CLIPS
const BREU := preload("res://dev/cast/breu_atlas.gd").CLIPS
const ONIX := preload("res://dev/cast/onix_atlas.gd").CLIPS
const GRIFO := preload("res://dev/cast/grifo_atlas.gd").CLIPS
const ISA_ATLAS := preload("res://dev/isa/atlas.gd").CLIPS
const VYRA_ATLAS := preload("res://dev/vyra/atlas.gd").CLIPS
const HINT_PAD := "[R3] Mapa  ·  [L3] A/B  ·  [Share/View] Skin/Arqueiro  ·  [Start] Pausa"
const HINT_KEYS := "[1–4] Fases · [N] Nano · [O] Oficial · [Tab] A/B · [5] Orla · [6] Skin · [8] Isa · [7] Faixa · [Esc] Pausa"

static func hints(opts: Dictionary, pad: bool) -> String:
	if knight_key(opts) in ORLA:
		return ("[L3] Trocar corrida · [Share/View] Skin · [R3] Mapa · [Start] Pausa" if pad else
			"[5/Tab] Trocar corrida · [6] Skin · [1–4] Fases · [7] Faixa · [Esc] Pausa")
	return HINT_PAD if pad else HINT_KEYS
static var _images := {}


static func default_options() -> Dictionary:
	return {"map_mode": MAP_MODES[0], "knight_pipeline": KNIGHT_PIPELINES[0],
		"isa_archer": ISA_ARCHERS[0],
		"previous_field": "knight_pipeline", "previous_choice": KNIGHT_PIPELINES[1], "show_banner": true}


static func _image(path: String) -> Texture2D:
	if not _images.has(path):
		_images[path] = load(path)
	return _images[path]


static func unload() -> void:
	_images.clear()


## Only the two ice hall finishes share collision geometry. Landscape draws
## every Eclipse stage directly from its layout ID and broken-cell mask.
static func level_id(mode: String) -> String:
	return mode if mode in Maps.ECLIPSE or mode in Maps.DEV_MAPS else "ice_hall"


static func arena_name(mode: String) -> String:
	if mode in Maps.ECLIPSE:
		return "Cidade do Eclipse"
	return "Mapas em teste" if mode in Maps.DEV_MAPS else "Fortaleza de Gelo"


static func progression(mode: String, training: bool) -> String:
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
	if knight_key(opts) in ORLA and orla_pose(clip):
		return 4.0
	return 2.0


static func knight_clips(opts: Dictionary) -> Dictionary:
	match knight_key(opts):
		"breu": return BREU
		"onix": return ONIX
		"grifo": return GRIFO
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
	next.previous_field = field
	next.previous_choice = opts.get(field, "")
	next[field] = choice
	return next


static func cycle(opts: Dictionary, field: String, step := 1) -> Dictionary:
	var choices: Array = MAP_MODES if field == "map_mode" else (ISA_ARCHERS if field == "isa_archer" else KNIGHT_PIPELINES)
	var current: String = opts.get(field, choices[0])
	var index := posmod(choices.find(current) + step, choices.size())
	return select(opts, field, choices[index])


static func swap(opts: Dictionary) -> Dictionary:
	if knight_key(opts) in ORLA:
		return select(opts, "knight_pipeline", ORLA[1] if knight_key(opts) == ORLA[0] else ORLA[0])
	return select(opts, opts.previous_field, opts.previous_choice)


static func summary(opts: Dictionary) -> String:
	return "%s  ·  Isa: %s  ·  %s" % [KNIGHT_LABELS[knight_key(opts)], isa_label(opts), MAP_LABELS[opts.map_mode]]
