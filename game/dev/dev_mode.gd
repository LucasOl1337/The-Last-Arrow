extends RefCounted

## Isolated Modo Dev registry: holds visual shootout maps, Cavaleiro Negro
## animation pipelines, hero attribute bars and live-switch state.
## Official Versus, Co-op and LAN never depend on these experimental assets.
const KnightAtlas := preload("res://dev/cast/knight_atlas.gd")

const DEV_ROSTER := ["mizu", "storm", "knight"]

const MAP_MODES := ["atual", "sunburst", "nanobanana", "threejs"]
const MAP_LABELS := {
	"atual": "Atual (HD 2×)",
	"sunburst": "Sunburst",
	"nanobanana": "Nano Banana 3",
	"threejs": "Three.js + IA",
}

const STYLES := ["pixel", "25d"]
const STYLE_LABELS := {
	"pixel": "Pixel HD 2× AAA",
	"25d": "2.5D Pintado 4K",
}

const KNIGHT_PIPELINES := ["ai", "threejs"]
const KNIGHT_LABELS := {
	"ai": "Sunburst + NB3",
	"threejs": "Three.js 3D-2D",
}

const DEV_HERO := {
	"knight": [
		"Cavaleiro Negro",
		"Fúria do Berserker",
		"Elmo lupino por 3 s (absorve 1 flecha, sem besta) + 1 s só melee.",
		Color("ff5566"),
	],
}

## Normalized 1..5 attribute bars displayed on the archer selection screen.
## [Velocidade, Dash, Melee, Estabilidade]
const HERO_STATS := {
	"mizu": {"vel": 5, "dash": 5, "melee": 2, "est": 2, "tag": "Ágil · Curto alcance"},
	"storm": {"vel": 2, "dash": 3, "melee": 4, "est": 5, "tag": "Pesado · Área"},
	"knight": {"vel": 4, "dash": 4, "melee": 5, "est": 4, "tag": "Bruiser · Espadão"},
}

const MAP_TEXTURES := {
	"sunburst_pixel": [
		preload("res://dev/maps/ice_hall/sunburst_pixel_bg.png"),
		preload("res://dev/maps/ice_hall/sunburst_pixel_blocks.png"),
	],
	"sunburst_25d": [
		preload("res://dev/maps/ice_hall/sunburst_25d_bg.png"),
		preload("res://dev/maps/ice_hall/sunburst_25d_blocks.png"),
	],
	"nanobanana_pixel": [
		preload("res://dev/maps/ice_hall/nanobanana_pixel_bg.png"),
		preload("res://dev/maps/ice_hall/nanobanana_pixel_blocks.png"),
	],
	"nanobanana_25d": [
		preload("res://dev/maps/ice_hall/nanobanana_25d_bg.png"),
		preload("res://dev/maps/ice_hall/nanobanana_25d_blocks.png"),
	],
	"threejs_pixel": [
		preload("res://dev/maps/ice_hall/threejs_pixel_bg.png"),
		preload("res://dev/maps/ice_hall/threejs_pixel_blocks.png"),
	],
	"threejs_25d": [
		preload("res://dev/maps/ice_hall/threejs_25d_bg.png"),
		preload("res://dev/maps/ice_hall/threejs_25d_blocks.png"),
	],
}

const KNIGHT_TEXTURES := {
	"ai_pixel": preload("res://dev/cast/knight_ai_pixel.png"),
	"ai_25d": preload("res://dev/cast/knight_ai_25d.png"),
	"threejs_pixel": preload("res://dev/cast/knight_threejs_pixel.png"),
	"threejs_25d": preload("res://dev/cast/knight_threejs_25d.png"),
}

const KNIGHT_SPLASH := {
	"pixel": preload("res://dev/ui/splash_knight_pixel.png"),
	"25d": preload("res://dev/ui/splash_knight_25d.png"),
}


static func default_options() -> Dictionary:
	return {
		"map_mode": "sunburst",
		"style": "25d",
		"knight_pipeline": "ai",
		"show_banner": true,
	}


static func map_layers(opts: Dictionary) -> Array:
	var mode: String = opts.get("map_mode", "atual")
	if mode == "atual":
		return []
	var style: String = opts.get("style", "pixel")
	var key := "%s_%s" % [mode, style]
	return MAP_TEXTURES.get(key, [])


static func knight_key(opts: Dictionary) -> String:
	var pipe: String = opts.get("knight_pipeline", "ai")
	var style: String = opts.get("style", "25d")
	var key := "%s_%s" % [pipe, style]
	return key if KNIGHT_TEXTURES.has(key) else "ai_25d"


static func knight_texture(opts: Dictionary) -> Texture2D:
	return KNIGHT_TEXTURES[knight_key(opts)]


static func knight_clips(opts: Dictionary) -> Dictionary:
	return KnightAtlas.SHEETS[knight_key(opts)]


static func knight_splash(opts: Dictionary) -> Texture2D:
	return KNIGHT_SPLASH.get(opts.get("style", "25d"), KNIGHT_SPLASH["25d"])


static func cycle(opts: Dictionary, field: String, step := 1) -> Dictionary:
	var next := opts.duplicate()
	var list: Array = MAP_MODES if field == "map_mode" else (STYLES if field == "style" else KNIGHT_PIPELINES)
	var cur: String = next.get(field, list[0])
	var idx := list.find(cur)
	idx = posmod((0 if idx < 0 else idx) + step, list.size())
	next[field] = list[idx]
	return next


static func summary(opts: Dictionary) -> String:
	var m: String = MAP_LABELS.get(opts.get("map_mode", "atual"), "Atual")
	var s: String = STYLE_LABELS.get(opts.get("style", "pixel"), "Pixel HD 2×")
	var k: String = KNIGHT_LABELS.get(opts.get("knight_pipeline", "ai"), "Sunburst + NB3")
	return "MAPA: %s  ·  ESTILO: %s  ·  CAVALEIRO: %s" % [m, s, k]
