extends RefCounted

## Only the laboratory loads these texture sets. The axes are independent:
## comparing a map never swaps the player's artwork (and vice versa).
const DEV_ROSTER := ["mizu", "storm", "knight", "isa", "regente", "sol"]
const Maps := preload("res://sim/maps.gd")
const MAP_MODES := Maps.ECLIPSE + ["nanobanana", "atual"] + Maps.ZENITE
const MAP_LABELS := {
	"eclipse_1": "Fase 1/5 · Muralhas",
	"eclipse_2": "Fase 2/5 · Incêndio",
	"eclipse_3": "Fase 3/5 · Rosácea",
	"eclipse_4": "Fase 4/5 · Abismo",
	"eclipse_5": "Fase 5/5 · Eclipse",
	"nanobanana": "Nano Banana 3 · Original",
	"atual": "Mapa oficial",
	"zenite_1": "Zênite 1/7 · Salão do Eclipse",
	"zenite_2": "Zênite 2/7 · Pátio das Colunas",
	"zenite_3": "Zênite 3/7 · Ponte dos Braseiros",
	"zenite_4": "Zênite 4/7 · Galeria dos Estandartes",
	"zenite_5": "Zênite 5/7 · Torre do Zênite",
	"zenite_6": "Zênite 6/7 · Câmara das Cinzas",
	"zenite_7": "Zênite 7/7 · Santuário do Sol Negro",
}
const KNIGHT_PIPELINES := ["ferro", "breu", "onix", "cinza"]
const KNIGHT_LABELS := {"ferro": "Ferro Negro", "breu": "Breu", "onix": "Ônix", "cinza": "Cinza Lunar"}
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
const ISA_ATLAS := preload("res://dev/isa/atlas.gd").CLIPS
const RegenteAtlas: GDScript = preload("res://dev/regente/atlas.gd")
const REGENTE_CLIPS := preload("res://dev/regente/atlas.gd").CLIPS
const SOL_CLIPS := preload("res://dev/sol/atlas.gd").CLIPS
const HINT_PAD := "[R3] Mapa  ·  [L3] A/B  ·  [Share/View] Skin/Arqueiro  ·  [Start] Pausa"
const HINT_KEYS := "[1–5] Fases  ·  [Z] Zênite  ·  [N] Nano  ·  [O] Oficial  ·  [Tab] A/B  ·  [6] Cavaleiro  ·  [8] Isa  ·  [7] Faixa  ·  [Esc] Pausa"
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
	return mode if (mode in Maps.ECLIPSE or mode in Maps.ZENITE) else "ice_hall"


static func arena_name(mode: String) -> String:
	if mode in Maps.ECLIPSE:
		return "Cidade do Eclipse"
	if mode in Maps.ZENITE:
		return "Cidadela do Zênite"
	return "Fortaleza de Gelo"


static func progression(mode: String, training: bool) -> String:
	if mode in Maps.ZENITE:
		if training:
			return "Treino livre · Escolha qualquer fase"
		return "Duelo · Próxima rodada: " + MAP_LABELS[Maps.next_zenite(mode)]
	if mode not in Maps.ECLIPSE:
		return "Treino livre · Salão congelado" if training else "Duelo · Salão congelado fixo"
	if training:
		return "Treino livre · Escolha qualquer fase"
	return "Duelo · Próxima rodada: " + MAP_LABELS[Maps.next_eclipse(mode)]


static func map_layers(opts: Dictionary) -> Array:
	if opts.get("map_mode") != "nanobanana":
		return []
	var base := "res://dev/maps/ice_hall/nanobanana_25d_"
	return [_image(base + "bg.png"), _image(base + "blocks.png")]


static func knight_key(opts: Dictionary) -> String:
	var choice: String = opts.get("knight_pipeline", KNIGHT_PIPELINES[0])
	return choice if choice in KNIGHT_PIPELINES else KNIGHT_PIPELINES[0]


static func knight_texture(opts: Dictionary) -> Texture2D:
	return _image("res://dev/cast/knight_%s.png" % knight_key(opts))


static func knight_density(_opts: Dictionary) -> float:
	return 2.0


static func knight_clips(opts: Dictionary) -> Dictionary:
	match knight_key(opts):
		"breu": return BREU
		"onix": return ONIX
		_: return ATLAS


static func portrait(opts: Dictionary) -> Texture2D:
	var key := knight_key(opts)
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
	return select(opts, opts.previous_field, opts.previous_choice)


static func summary(opts: Dictionary) -> String:
	return "%s  ·  Isa: %s  ·  %s" % [KNIGHT_LABELS[knight_key(opts)], isa_label(opts), MAP_LABELS[opts.map_mode]]
