extends RefCounted

## Visual IDs belong to seats. Only base_hero() crosses into the simulation.
const DEV_ROSTER := [
	"mizu", "mizu_claude", "storm", "itachi_astra", "itachi_neon", "itachi_opus",
	"guts_gpt_opus", "guts_gpt_gem",
	"guts_grokimg_opus", "guts_grokimg_gem",
	"guts_grokvid_opus", "guts_grokvid_gem",
	"guts_nb3_gem", "guts_3d_gem",
	"guts_spritegen", "guts_vid2spr", "guts_dotomata", "guts_3d2d",
	"sol",
]
const Maps := preload("res://sim/maps.gd")
const MAP_MODES := Maps.ECLIPSE + ["nanobanana", "atual", "ice"]
const MAP_LABELS := {
	"eclipse_1": "Fase 1/6 · Muralhas",
	"eclipse_3": "Fase 2/6 · Rosácea",
	"eclipse_4": "Fase 3/6 · Abismo",
	"eclipse_5": "Fase 4/6 · Eclipse",
	"zenite_1": "Fase 5/6 · Salão do Eclipse",
	"zenite_2": "Fase 6/6 · Pátio das Colunas",
	"nanobanana": "Gelo · Nano Banana",
	"atual": "Salão de Gelo",
	"ice": "Fortaleza de Gelo",
}
const KNIGHT_PIPELINES := [
	"guts_gpt_opus", "guts_gpt_gem",
	"guts_grokimg_opus", "guts_grokimg_gem",
	"guts_grokvid_opus", "guts_grokvid_gem",
	"guts_nb3_gem", "guts_3d_gem",
	"guts_spritegen", "guts_vid2spr", "guts_dotomata", "guts_3d2d",
]
const KNIGHT_HD2X := [
	"guts_gpt_opus", "guts_gpt_gem",
	"guts_grokimg_opus", "guts_grokimg_gem",
	"guts_grokvid_opus", "guts_grokvid_gem",
	"guts_nb3_gem", "guts_3d_gem",
	"guts_spritegen", "guts_vid2spr", "guts_dotomata", "guts_3d2d",
]
const KNIGHT_LABELS := {
	"guts_gpt_opus": "Guts · GPT [Opus]",
	"guts_gpt_gem": "Guts · GPT [Gemini]",
	"guts_grokimg_opus": "Guts · GrokImg [Opus]",
	"guts_grokimg_gem": "Guts · GrokImg [Gemini]",
	"guts_grokvid_opus": "Guts · GrokVid [Opus]",
	"guts_grokvid_gem": "Guts · GrokVid [Gemini]",
	"guts_nb3_gem": "Guts · NB3 [Gemini]",
	"guts_3d_gem": "Guts · 3D [Gemini]",
	"guts_spritegen": "Guts · SpriteGen",
	"guts_vid2spr": "Guts · Video2Sprite",
	"guts_dotomata": "Guts · Dotomata",
	"guts_3d2d": "Guts · 3D-2D",
}
const SFX_KITS := ["atual", "lol_yasuo", "lol_agua", "lol_sombra", "lol_arcade"]
const SFX_LABELS := {
	"atual": "Oficial · Lâmina & Vento",
	"lol_yasuo": "LoL · Lâmina & Vento",
	"lol_agua": "LoL · Maré & Aço",
	"lol_sombra": "LoL · Sombra & Precisão",
	"lol_arcade": "LoL · Impacto Pesado",
}
const SFX_DESCRIPTIONS := {
	"atual": "Kit oficial estéreo (Lâmina & Vento) aplicado a todos os personagens e à base do jogo.",
	"lol_yasuo": "Estilo Yasuo/Yone: katana pesada, vento estéreo e bass-drop na Ultimate.",
	"lol_agua": "Estilo Nami/Nilah: corte hidro-pressurizado e onda colossal na Ultimate.",
	"lol_sombra": "Estilo Zed/Akali: aço sombrio seco, sub-grave tenso e precisão esports.",
	"lol_arcade": "Punch visceral máximo: sub-thump cinético e clareza brutal no PvP 4p.",
}

const GUTS_GPT_OPUS := preload("res://dev/cast/guts_gpt_opus_atlas.gd").CLIPS
const GUTS_GPT_GEM := preload("res://dev/cast/guts_gpt_gem_atlas.gd").CLIPS
const GUTS_GROKIMG_OPUS := preload("res://dev/cast/guts_grokimg_opus_atlas.gd").CLIPS
const GUTS_GROKIMG_GEM := preload("res://dev/cast/guts_grokimg_gem_atlas.gd").CLIPS
const GUTS_GROKVID_OPUS := preload("res://dev/cast/guts_grokvid_opus_atlas.gd").CLIPS
const GUTS_GROKVID_GEM := preload("res://dev/cast/guts_grokvid_gem_atlas.gd").CLIPS
const GUTS_NB3_GEM := preload("res://dev/cast/guts_nb3_gem_atlas.gd").CLIPS
const GUTS_3D_GEM := preload("res://dev/cast/guts_3d_gem_atlas.gd").CLIPS
const GUTS_SPRITEGEN := preload("res://dev/cast/guts_spritegen_atlas.gd").CLIPS
const GUTS_VID2SPR := preload("res://dev/cast/guts_vid2spr_atlas.gd").CLIPS
const GUTS_DOTOMATA := preload("res://dev/cast/guts_dotomata_atlas.gd").CLIPS
const GUTS_3D2D := preload("res://dev/cast/guts_3d2d_atlas.gd").CLIPS
const ITACHI_ASTRA := preload("res://dev/itachi_astra/atlas.gd")
const ITACHI_NEON_CLIPS := preload("res://dev/itachi_neon/atlas.gd").CLIPS
const ITACHI_OPUS_CLIPS := preload("res://dev/itachi_opus/atlas.gd").CLIPS
## Square crop of the face in itachi_opus/ui/itachi.png for the small HUD/score icons.
const ITACHI_OPUS_FACE := Rect2(196, 22, 104, 104)
const SOL_CLIPS := preload("res://dev/sol/atlas.gd").CLIPS
## Visual versions of Mizu: own frames, the simulated hero stays "mizu".
const MIZU_SKINS := ["mizu_claude"]
const MizuClaude := preload("res://dev/mizu_claude/skin.gd")
const MIZU_CLAUDE_CLIPS := MizuClaude.CLIPS
## Square crop of the face in mizu_claude/ui/mizu.png for the small HUD/score icons.
const MIZU_CLAUDE_FACE := MizuClaude.Atlas.FACE
static var _images := {}

static func base_hero(id: String) -> String:
	if id in KNIGHT_PIPELINES:
		return "knight"
	if id in MIZU_SKINS:
		return "mizu"
	return id

static func label(id: String) -> String:
	return KNIGHT_LABELS.get(id, {"mizu":"Mizu", "storm":"Storm Dragon", "sol":"Sol", "itachi_astra":"Itachi · GPT 6.3 Astra", "itachi_neon":"Itachi · Neon", "itachi_opus":"Itachi · Opus 5.5", "mizu_claude":"Mizu · Claude"}.get(id, id))

static func sfx_label(kit_id: String) -> String:
	return SFX_LABELS.get(kit_id, SFX_LABELS["atual"])

static func for_pick(id: String) -> Dictionary:
	if id in KNIGHT_PIPELINES:
		return {"knight_pipeline": id}
	if id in MIZU_SKINS:
		return {"mizu_skin": id}
	return {}


## The visual version of Mizu a seat picked, or "" for the official sheet.
static func mizu_skin(opts: Dictionary) -> String:
	var skin: String = opts.get("mizu_skin", "")
	return skin if skin in MIZU_SKINS else ""

static func for_slot(opts: Dictionary, slot: int) -> Dictionary:
	var picks: Array = opts.get("picks", [])
	if slot < 0 or slot >= picks.size():
		return opts
	return opts.merged(for_pick(picks[slot]), true)

static func hints(pad: bool) -> String:
	if pad:
		return "[L3] Herói · [R3] Mapa · [View/Share] Kit SFX · [Start] Pausa"
	return "[1–5, Z] Eclipse · [Tab] Herói · [8] Kit SFX · [7] Faixa · [Esc] Pausa"



static func default_options() -> Dictionary:
	return {"map_mode": MAP_MODES[0], "knight_pipeline": KNIGHT_PIPELINES[0],
		"previous_choice": "ice", "show_banner": false, "picks": [], "sfx_kit": SFX_KITS[0],
		"impact_proto": false}


static func _image(path: String) -> Texture2D:
	if not _images.has(path):
		_images[path] = load(path)
	return _images[path]


static func unload() -> void:
	_images.clear()


## Only the two ice hall finishes share collision geometry. Landscape draws
## every Eclipse stage directly from its layout ID and broken-cell mask.
static func level_id(mode: String) -> String:
	return mode if mode == "ice" or mode in Maps.ECLIPSE else "ice_hall"


static func arena_name(mode: String) -> String:
	if mode in Maps.ECLIPSE:
		return "Cidade do Eclipse"
	return "Fortaleza de Gelo"


static func progression(mode: String, training: bool) -> String:
	if mode == "ice":
		return "Fortaleza de Gelo · 7 salões congelados"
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
		"guts_gpt_opus": return GUTS_GPT_OPUS
		"guts_gpt_gem": return GUTS_GPT_GEM
		"guts_grokimg_opus": return GUTS_GROKIMG_OPUS
		"guts_grokimg_gem": return GUTS_GROKIMG_GEM
		"guts_grokvid_opus": return GUTS_GROKVID_OPUS
		"guts_grokvid_gem": return GUTS_GROKVID_GEM
		"guts_nb3_gem": return GUTS_NB3_GEM
		"guts_3d_gem": return GUTS_3D_GEM
		"guts_vid2spr": return GUTS_VID2SPR
		"guts_dotomata": return GUTS_DOTOMATA
		"guts_3d2d": return GUTS_3D2D
		_: return GUTS_SPRITEGEN


static func portrait(opts: Dictionary) -> Texture2D:
	return _image("res://dev/ui/%s.png" % knight_key(opts))


static func itachi_astra_texture() -> Texture2D:
	return _image("res://dev/itachi_astra/cast.png")


static func itachi_astra_portrait() -> Texture2D:
	return _image("res://dev/itachi_astra/ui/itachi.png")


static func itachi_neon_texture() -> Texture2D:
	return _image("res://dev/itachi_neon/cast.png")


static func itachi_neon_clips() -> Dictionary:
	return ITACHI_NEON_CLIPS


static func itachi_neon_portrait() -> Texture2D:
	return _image("res://dev/itachi_neon/ui/itachi.png")


static func itachi_opus_texture() -> Texture2D:
	return _image("res://dev/itachi_opus/cast.png")


static func itachi_opus_clips() -> Dictionary:
	return ITACHI_OPUS_CLIPS


static func itachi_opus_portrait() -> Texture2D:
	return _image("res://dev/itachi_opus/ui/itachi.png")


static func mizu_claude_texture() -> Texture2D:
	return _image("res://dev/mizu_claude/cast.png")


static func mizu_claude_clips() -> Dictionary:
	return MIZU_CLAUDE_CLIPS


static func mizu_claude_portrait() -> Texture2D:
	return _image("res://dev/mizu_claude/ui/mizu.png")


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
