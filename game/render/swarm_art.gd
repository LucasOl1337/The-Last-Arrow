extends Node2D

## Pixel-art renderer for all 13 swarm enemy families (45 subtypes), all 5 unique
## multiphase bosses, hostile hazards and co-op TeamReviver rings.
## Matches the 480x270 arena pixel grid (2x2 pixels per texel on 960x540) with
## 1 px dark outlines, crisp opaque value ramps and ordered Bayer dithering.
const Maps := preload("res://sim/maps.gd")
const PixelScreen := preload("res://render/pixel_screen.gd")
const Bosses := preload("res://sim/bosses.gd")

const U := PixelScreen.UNIT * 2.0
const OUTLINE := Color("07181b")
const FLASH_FILL := Color("fff8e6")
const FLASH_WARM := Color("ffd783")
const PALE := Color("fff0cd")
const GOLD := Color("ffd783")
const HP_BG := Color("0b181d")
const HP_EMPTY := Color("1c2f36")
const SIDES: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
const BAYER := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]

enum { ROW_NORMAL, ROW_FLASH, ROW_GHOST }

const KIND_CHROMA := {
	"wisp": Color("ff554a"),
	"ram": Color("ff6b26"),
	"seer": Color("b86bf5"),
	"slime": Color("58e072"),
	"bat": Color("b25cff"),
	"archer": Color("cddcf0"),
	"birdman": Color("f59e42"),
	"crystal": Color("ff4468"),
	"skull": Color("ff5e2b"),
	"worm": Color("8bd946"),
	"artificer": Color("47d1ff"),
	"exploder": Color("ff3b30"),
	"player_ghost": Color("7af2ff"),
	"queen": Color("ffd452"),
	"cataclysm_core": Color("ff4b82"),
	"king_reaper": Color("e03c7e"),
	"amaranth_captain": Color("4ef2c8"),
	"root_hydra": Color("7ee854"),
	"stone_colossus": Color("d9be8b"),
}
const KIND_LIGHT := {
	"wisp": Color("ffdf99"),
	"ram": Color("ffd47a"),
	"seer": Color("f0c9ff"),
	"slime": Color("c7ffd0"),
	"bat": Color("e8c4ff"),
	"archer": Color("ffffff"),
	"birdman": Color("ffe3ad"),
	"crystal": Color("ffd1dc"),
	"skull": Color("ffe294"),
	"worm": Color("d9ffab"),
	"artificer": Color("c9f6ff"),
	"exploder": Color("ffd1bd"),
	"player_ghost": Color("d6ffff"),
	"queen": Color("fff4c2"),
	"cataclysm_core": Color("ffd6eb"),
	"king_reaper": Color("ffc4dc"),
	"amaranth_captain": Color("ccfff0"),
	"root_hydra": Color("d9ffba"),
	"stone_colossus": Color("fff2d4"),
}
const SUBTYPE_CHROMA := {
	"green_wisp": Color("4ef088"), "fire_elemental": Color("ff6c24"), "green_elemental": Color("3cf2a0"),
	"mole": Color("c29258"), "scythe_seer": Color("ff487c"), "boss_seer": Color("ffd452"),
	"slime": Color("58e072"), "red_slime": Color("ff4c44"), "blue_slime": Color("4cc9ff"),
	"bat": Color("9b52e8"), "bomb_bat": Color("ff6e30"), "super_bomb_bat": Color("ff2e55"), "crow": Color("46536b"),
	"bomb_archer": Color("ff7838"), "bomb_archer_s": Color("ff7838"),
	"laser_archer": Color("ff3d73"), "laser_archer_s": Color("ff3d73"),
	"drill_archer": Color("d6a45c"), "drill_archer_s": Color("d6a45c"),
	"bolt_archer": Color("54d9ff"), "bolt_archer_s": Color("54d9ff"),
	"wing_archer": Color("e8f4ff"), "wing_archer_s": Color("e8f4ff"),
	"trigger_archer": Color("ff5c93"), "prism_archer": Color("c87dff"),
	"mimic": Color("e3a63b"), "jester": Color("ff47c2"),
	"boss_archer": Color("ffd452"), "boss_wing_archer": Color("ffe070"),
	"dark_birdman": Color("7d4db8"),
	"crystal": Color("ff4468"), "blue_crystal": Color("4ac4ff"),
	"bolt_crystal": Color("ffe042"), "prism_crystal": Color("d17aff"),
}
const QUEEN_PHASE_CHROMA := [Color("ffd452"), Color("ff6f28"), Color("ff408c")]
const QUEEN_PHASE_LIGHT := [Color("fff6c4"), Color("ffe894"), Color("ffd4f0")]

const SHEETS := {
	"wisp": preload("res://art/fendas/wisp.png"),
	"ram": preload("res://art/fendas/ram.png"),
	"seer": preload("res://art/fendas/seer.png"),
	"queen": preload("res://art/fendas/queen.png"),
}
const BEAT := {
	"wisp": 15.0, "ram": 10.0, "seer": 8.0, "queen": 11.0,
	"cataclysm_core": 12.0, "king_reaper": 9.0, "amaranth_captain": 9.0,
	"root_hydra": 8.0, "stone_colossus": 7.0,
}
const CROWN := {
	"wisp": 10, "ram": 11, "seer": 13, "slime": 9, "bat": 9, "archer": 12,
	"birdman": 13, "crystal": 11, "skull": 11, "worm": 10, "artificer": 13,
	"exploder": 14, "player_ghost": 12,
	"queen": 23, "cataclysm_core": 25, "king_reaper": 20, "amaranth_captain": 22,
	"root_hydra": 22, "stone_colossus": 24,
}
var _grid: Maps
var motion := true

const HAZARD_INK := {
	"d": Color("6b0e36"), "r": Color("d91e5b"), "o": Color("ff6933"),
	"g": Color("ffd05c"), "w": Color("fff9e0"),
}

const HAZARD_SMALL := [
	["...o...", "..ogo..", ".ogwgo.", "ogwwwgo", ".ogwgo.", "..ogo..", "...o..."],
	[".r...r.", "..ogo..", ".ogwgo.", ".gwwwg.", ".ogwgo.", "..ogo..", ".r...r."],
	["...r...", "..rog..", ".rgwgr.", "ogwwwgo", ".rgwgr.", "..gor..", "...r..."],
	[".o...o.", "..rgr..", ".ogwgo.", ".gwwwg.", ".ogwgo.", "..rgr..", ".o...o."],
]

const HAZARD_MED := [
	[".....o.....", "....ogo....", "...rrgrr...", "..rroggor..", ".rrogwgor..", "oogwwwwwgoo", ".rrogwgor..", "..rroggor..", "...rrgrr...", "....ogo....", ".....o....."],
	[".r.......r.", "..o.rrr.o..", "..rrooorr..", ".rrogwgor..", ".rogwwwgor.", ".rogwwwgor.", ".rogwwwgor.", ".rrogwgor..", "..rrooorr..", "..o.rrr.o..", ".r.......r."],
	[".....g.....", "....rgr....", "...rooor...", "..rogwgor..", ".rogwwwgor.", "grogggggorg", ".rogwwwgor.", "..rogwgor..", "...rooor...", "....rgr....", ".....g....."],
	[".o.......o.", "..g.ddd.g..", "..drooord..", ".drogwgor..", ".rogwwwgor.", ".rogwwwgor.", ".rogwwwgor.", ".drogwgor..", "..drooord..", "..g.ddd.g..", ".o.......o."],
]

const HAZARD_LARGE := [
	[".......o.......", "......ogo......", "....ddrgodd....", "...drrooorrd...", "..drooggwoord..", "..rogwwwwggor..", ".rogwwwwwwggor.", "oggwwwwwwwwwggo", ".rogwwwwwwggor.", "..rogwwwwggor..", "..drooggwoord..", "...drrooorrd...", "....ddrgodd....", "......ogo......", ".......o......."],
	["..o.........o..", "...g..ddd..g...", "...ddrooordd...", "..droogggoord..", ".droggwwwggord.", ".rogwwwwwwwgor.", ".rogwwwwwwwgor.", ".dogwwwwwwwgod.", ".rogwwwwwwwgor.", ".rogwwwwwwwgor.", ".droggwwwggord.", "..droogggoord..", "...ddrooordd...", "...g..ddd..g...", "..o.........o.."],
	[".......g.......", "......rgr......", "....ddrgrdd....", "...droogoorrd..", "..droggwggord..", "..rogwwwwwgor..", ".rogwwwwwwwgor.", "grgwwwwwwwwwgrg", ".rogwwwwwwwgor.", "..rogwwwwwgor..", "..droggwggord..", "...droogoorrd..", "....ddrgrdd....", "......rgr......", ".......g......."],
	["..r.........r..", "...o..ddd..o...", "...ddrooordd...", "..drooggwoord..", ".droggwwwggord.", ".rogwwwwwwwgor.", ".rogwwwwwwwgor.", ".dogwwwwwwwgod.", ".rogwwwwwwwgor.", ".rogwwwwwwwgor.", ".droggwwwggord.", "..drooggwoord..", "...ddrooordd...", "...o..ddd..o...", "..r.........r.."],
]

## Procedural pixel-art sprite templates (1 px outline auto-baked around non-'.' pixels).
## Keys: 'd'=dark, 'm'=mid/chroma, 'l'=light, 'w'=white/eye, 'a'=accent/gem.
const PIXEL_ART := {
	"slime": [
		[
			"....mmmm....",
			"..mmllllmm..",
			".mllllllllm.",
			".mlwlmwllmm.",
			"mmlllllllmmm",
			"mddddddddddm",
			".dddddddddd.",
		],
		[
			"............",
			"...mmmmmm...",
			".mmllllllmm.",
			"mmlwlmwlllmm",
			"mmllllllllmm",
			"mddddddddddm",
			"dddddddddddd",
		],
	],
	"bat": [
		[
			"d...........d",
			"dd..mmmmm..dd",
			"dmmmmlwlmmdmd",
			".dmmmawwammd.",
			"..dmmmmmmd...",
			"....d..d.....",
		],
		[
			"....mmmmm....",
			"..mmlwlmm....",
			".dmmmawwammd.",
			"dmmmmmmmmmmmd",
			"dd...dd...dd.",
			"d...........d",
		],
	],
	"archer": [
		[
			"....llll....",
			"...lwwwwl...",
			"...lwddwl...",
			"..ddmmmmdd..",
			".dmmmmmmmmd.",
			".dmmmaammm..",
			"..ddmmmmdd..",
			"...dd..dd...",
			"..dd....dd..",
		],
		[
			"....llll....",
			"...lwwwwl...",
			"...lwddwl...",
			"..ddmmmmdd..",
			".dmmmmmmmmd.",
			"..mmmaammd..",
			"..ddmmmmdd..",
			"..dd....dd..",
			"...dd..dd...",
		],
	],
	"mimic": [
		[
			".aaaaaaaaaa.",
			"ammmmmmmmmma",
			"amddaaaaddma",
			"amddmaamddma",
			"ammmmmmmmmma",
			"dddddddddddd",
		],
		[
			".aaaaaaaaaa.",
			"ammmmmmmmmma",
			"amddaaaaddma",
			"amddmaamddma",
			"ammmmmmmmmma",
			"dddddddddddd",
		],
	],
	"birdman": [
		[
			"d.....aa.....d",
			"dd...llll...dd",
			"dmm.lwwwwl.mmd",
			".dmm.dmmmdmmd.",
			"..dmmmmmmmmd..",
			"...dmmmmmd....",
			"...dd...dd....",
		],
		[
			"......aa......",
			".....llll.....",
			"..d.lwwwwl.d..",
			".dmmmddddmmmd.",
			"dmmmmmmmmmmmmd",
			"dd..dmmmm..dd.",
			"....dd..dd....",
		],
	],
	"crystal": [
		[
			"....l....",
			"...lwl...",
			"..lwwwl..",
			".lmwwwml.",
			"lmmwwwmml",
			".dmwwwmd.",
			"..dmmmd..",
			"...dmd...",
			"....d....",
		],
		[
			"....w....",
			"...lwl...",
			"..lmwml..",
			".lmmwmml.",
			"lmmwwwmml",
			".dmmwmmd.",
			"..dmmmd..",
			"...dmd...",
			"....d....",
		],
	],
	"skull": [
		[
			"..a..aa..a..",
			".aaammmmaaa.",
			".amllllllma.",
			".mllwwwwllm.",
			".mlwddwddlm.",
			".mllwwwwllm.",
			"..mmwmmwmm..",
			"...dmmmm....",
		],
		[
			".a..aaaa..a.",
			"..aammmmaa..",
			".amllllllma.",
			".mllwwwwllm.",
			".mlwddwddlm.",
			".mllwwwwllm.",
			"..mmwmmwmm..",
			"...mmdmm....",
		],
	],
	"worm": [
		[
			"..mmmm..",
			".mllllm.",
			"mlwllwlm",
			"mmllllmm",
			".ddmmdd.",
		],
		[
			"..mmmm..",
			".mllllm.",
			"mlwllwlm",
			"mmllllmm",
			".dmmmm..",
		],
	],
	"artificer": [
		[
			"....aaaa....",
			"...ammmma...",
			"..amwwwwma..",
			".ddmmmmmmdd.",
			".dmmmaammm..",
			"..dmmmmmm...",
			"..ddmmmmdd..",
			"..dd....dd..",
		],
		[
			"....aaaa....",
			"...ammmma...",
			"..amwwwwma..",
			".ddmmmmmmdd.",
			"..mmmaammd..",
			"..dmmmmmm...",
			"..ddmmmmdd..",
			"...dd..dd...",
		],
	],
	"exploder": [
		[
			".....aa.....",
			"....a..a....",
			"..dddddddd..",
			".dmmmmmmmmd.",
			"dmmlwwwwlmmd",
			"dmmwmaamwmmd",
			"dmmlwwwwlmmd",
			".dmmmmmmmmd.",
			"..ddd..ddd..",
		],
		[
			"....a..a....",
			".....ww.....",
			"..dddddddd..",
			".dmmmmmmmmd.",
			"dmmwllllwmmd",
			"dmmlmaamlmmd",
			"dmmwllllwmmd",
			".dmmmmmmmmd.",
			"..ddd..ddd..",
		],
	],
	"player_ghost": [
		[
			"...llll...",
			"..lwwwwl..",
			".llwddwll.",
			".lmmmmmml.",
			".lmmmmmml.",
			"..lm..ml..",
			".l..m...l.",
		],
		[
			"...llll...",
			"..lwwwwl..",
			".llwddwll.",
			".lmmmmmml.",
			".lmmmmmml.",
			".lm....ml.",
			"..l..m.l..",
		],
	],
	"king_reaper": [
		[
			".....a..a..a.....",
			"....aaaaaaaaa....",
			"...dmmmmmmmmmd...",
			"..dmmllwwwllmm...",
			"..dmlwddwddwlm...",
			".ddmmllwwwllmmdd.",
			".dmmmmmmmmmmmmmd.",
			"ddmmmmmaaaammmmdd",
			"dmmmmmmmmmmmmmmmd",
			".ddmmmmmmmmmmmdd.",
			"..dmmm.mmm.mmmd..",
			"...dd...d...dd...",
		],
		[
			"....a...a...a....",
			"....aaaaaaaaa....",
			"...dmmmmmmmmmd...",
			"..dmmllwwwllmm...",
			"..dmlwddwddwlm...",
			".ddmmllwwwllmmdd.",
			".dmmmmmmmmmmmmmd.",
			"dmmmmmmaaaammmmmd",
			".dmmmmmmmmmmmmmd.",
			"..dmmmmmmmmmmmd..",
			"..dmmm..m..mmmd..",
			"...dd.......dd...",
		],
	],
	"amaranth_captain": [
		[
			"....ddddddddd....",
			"..ddaaaaaaaaadd..",
			".ddmmmmmmmmmmmdd.",
			"...dmmlwwwlmmd...",
			"..dmmlwdddwlmmd..",
			".ddmmmmlllmmmmdd.",
			"dmmmmmmaaammmmmmd",
			"dmmmmmmmmmmmmmmmd",
			".ddmmmmmmmmmmmdd.",
			"..ddmm.mmm.mmdd..",
			"....dd..d..dd....",
		],
		[
			"....ddddddddd....",
			"..ddaaaaaaaaadd..",
			".ddmmmmmmmmmmmdd.",
			"...dmmlwwwlmmd...",
			"..dmmlwdddwlmmd..",
			".ddmmmmlllmmmmdd.",
			"dmmmmmmaaammmmmmd",
			"dmmmmmmmmmmmmmmmd",
			".ddmmmmmmmmmmmdd.",
			"...dmm.mmm.mmd...",
			"...dd...d...dd...",
		],
	],
	"root_hydra": [
		[
			"....dddddddd....",
			"..ddmmmmmmmmdd..",
			".dmmllllllllmmd.",
			"dmmlwwwwwwwwlmmd",
			"dmlwwaaddaawwlmd",
			"dmlwwaaddaawwlmd",
			"dmmlwwwwwwwwlmmd",
			".dmmllllllllmmd.",
			"..ddmmmmmmmmdd..",
			"....dddddddd....",
		],
		[
			"....dddddddd....",
			"..ddmmmmmmmmdd..",
			".dmmllllllllmmd.",
			"dmmlwwwwwwwwlmmd",
			"dmlwwaawaawwllmd",
			"dmlwwaawaawwllmd",
			"dmmlwwwwwwwwlmmd",
			".dmmllllllllmmd.",
			"..ddmmmmmmmmdd..",
			"....dddddddd....",
		],
	],
	"stone_colossus": [
		[
			"..dddddddddddddd..",
			".dmmmmmmmmmmmmmmd.",
			"dmmllllllllllllmmd",
			"dmlmddddddddddmlmd",
			"dmlmdllwwwwlldmlmd",
			"dmlmdlwwaawwldmlmd",
			"dmlmdllwwwwlldmlmd",
			"dmlmddddddddddmlmd",
			"dmmllllllllllllmmd",
			".dmmmmmmmmmmmmmmd.",
			"..dddddddddddddd..",
		],
		[
			"..dddddddddddddd..",
			".dmmmmmmmmmmmmmmd.",
			"dmmllllllllllllmmd",
			"dmlmddddddddddmlmd",
			"dmlmdllwwwwlldmlmd",
			"dmlmdlwawaawldmlmd",
			"dmlmdllwwwwlldmlmd",
			"dmlmddddddddddmlmd",
			"dmmllllllllllllmmd",
			".dmmmmmmmmmmmmmmd.",
			"..dddddddddddddd..",
		],
	],
}

# --- Instance state -------------------------------------------------------------

var _view: Dictionary = {}
var _elapsed := 0.0
var _hazards: Array[Dictionary] = []
var _dither: Array[ImageTexture] = []
## Procedural baked pixel sprites: key -> {normal: Dictionary, flash: Dictionary}
var _sprites: Dictionary = {}


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	for level in [2, 4, 8]:
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		for i in 16:
			img.set_pixel(i & 3, i >> 2, Color.WHITE if BAYER[i] < level else Color.TRANSPARENT)
		_dither.append(ImageTexture.create_from_image(img))
	_hazards.append(_bake_hazard_sheet(HAZARD_SMALL))
	_hazards.append(_bake_hazard_sheet(HAZARD_MED))
	_hazards.append(_bake_hazard_sheet(HAZARD_LARGE))
	_bake_all_procedural_sprites()


func _bake_all_procedural_sprites() -> void:
	for key: String in PIXEL_ART.keys():
		var base_c: Color = KIND_CHROMA.get(key, Color("e3a63b"))
		var light_c: Color = KIND_LIGHT.get(key, PALE)
		_sprites[key] = _bake_sprite_pair(PIXEL_ART[key], base_c, light_c, GOLD)


static func _bake_sprite_pair(frames: Array, chroma: Color, light: Color, accent: Color) -> Dictionary:
	var normal_ink := {
		"d": chroma.darkened(0.55),
		"m": chroma,
		"l": light,
		"w": Color("fff9e8"),
		"a": accent,
	}
	var flash_ink := {
		"d": FLASH_WARM,
		"m": FLASH_FILL,
		"l": Color.WHITE,
		"w": Color.WHITE,
		"a": Color.WHITE,
	}
	return {
		"normal": _bake_custom_sheet(frames, normal_ink),
		"flash": _bake_custom_sheet(frames, flash_ink),
	}


static func _bake_custom_sheet(frames: Array, ink: Dictionary) -> Dictionary:
	var gw: int = (frames[0][0] as String).length()
	var gh: int = frames[0].size()
	var fw := gw + 2
	var fh := gh + 2
	var count := frames.size()
	var img := Image.create(fw * count, fh, false, Image.FORMAT_RGBA8)
	for f in count:
		var rows: Array = frames[f]
		var ox := f * fw
		var mask := {}
		for y in gh:
			var row: String = rows[y]
			var limit := mini(gw, row.length())
			for x in limit:
				var ch := row[x]
				if ch != "." and ink.has(ch):
					mask[Vector2i(x + 1, y + 1)] = ch
		for q: Vector2i in mask:
			for side in SIDES:
				var nb := q + side
				if not mask.has(nb):
					img.set_pixel(ox + nb.x, nb.y, OUTLINE)
		for q: Vector2i in mask:
			img.set_pixel(ox + q.x, q.y, ink[mask[q]])
	return {
		"tex": ImageTexture.create_from_image(img),
		"w": fw, "h": fh,
		"pivot": Vector2i(fw / 2, fh / 2),
		"frames": count,
	}


func reset() -> void:
	_view = {}
	_elapsed = 0.0
	queue_redraw()


func present(view: Dictionary, elapsed: float) -> void:
	_view = view
	if not view.get("monsters", []).is_empty():
		var level: String = view.get("level", "rift1")
		var broken: int = view.get("broken", 0)
		if _grid == null or _grid.level != level or _grid.broken != broken:
			_grid = Maps.new(level)
			_grid.cells = Maps._fill(level, broken)
			_grid.broken = broken
	_elapsed = elapsed
	queue_redraw()


static func _bake_hazard_sheet(frames: Array) -> Dictionary:
	return _bake_custom_sheet(frames, HAZARD_INK)


# --- Main draw pipeline ---------------------------------------------------------

func _draw() -> void:
	if _view.is_empty():
		return
	var raw_monsters: Variant = _view.get("monsters", [])
	var raw_hazards: Variant = _view.get("hazards", [])
	var raw_revivers: Variant = _view.get("revivers", [])
	var monsters: Array = raw_monsters if raw_monsters is Array else []
	var hazards: Array = raw_hazards if raw_hazards is Array else []
	var revivers: Array = raw_revivers if raw_revivers is Array else []
	if monsters.is_empty() and hazards.is_empty() and revivers.is_empty():
		return

	var regular: Array[Dictionary] = []
	var bosses: Array[Dictionary] = []
	for item in monsters:
		if not (item is Dictionary):
			continue
		var m: Dictionary = item
		if Bosses.is_boss(String(m.get("kind", "wisp"))):
			bosses.append(m)
		else:
			regular.append(m)
	var ordered: Array[Dictionary] = []
	ordered.append_array(regular)
	ordered.append_array(bosses)

	# Pass 0: Environmental boss zones (lava tide, lateral/bottom miasma, loop/cyclops platforms).
	for b in bosses:
		_draw_boss_environment(b)

	# Pass 1: Spawn portals, attack telegraphs & TeamReviver progress rings.
	for m in ordered:
		var spawn: float = maxf(0.0, float(m.get("spawn", 0.0)))
		var warn: float = maxf(0.0, float(m.get("warn", 0.0)))
		if spawn > 0.0:
			_draw_spawn_portal(m, spawn)
		if warn > 0.0:
			_draw_telegraph(m, warn)
	_draw_revivers(revivers)

	# Pass 2: Animated enemy & boss silhouettes + boss appendages (eyes, fists, shield orbs, beams).
	for m in ordered:
		_draw_monster(m)

	# Pass 3: Crisp HP pips / Boss health bars.
	for m in ordered:
		var max_hp: int = maxi(1, int(m.get("max_hp", 1)))
		if max_hp > 1 or Bosses.is_boss(String(m.get("kind", "wisp"))):
			_draw_hp_pips(m, max_hp)

	# Pass 4: Hostile projectiles on top.
	for item in hazards:
		if item is Dictionary:
			_draw_hazard(item)

	draw_set_transform(Vector2.ZERO)


# --- Boss Environments & Appendages ---------------------------------------------

func _draw_boss_environment(m: Dictionary) -> void:
	var kind: String = String(m.get("kind", ""))
	if kind == "cataclysm_core":
		var lava_y: float = float(m.get("lava_y", Maps.HEIGHT + 64.0))
		if lava_y < Maps.HEIGHT:
			var top_cell := floori(lava_y / U)
			var h_cells := ceili((Maps.HEIGHT - lava_y) / U) + 2
			_px(Vector2i(0, top_cell), Color("ff9e38"), ceili(Maps.WIDTH / U), 2)
			_px(Vector2i(0, top_cell + 2), Color("e6342e"), ceili(Maps.WIDTH / U), h_cells)
		for b: Dictionary in m.get("falling_blocks", []):
			var c := _cell(b.pos)
			var hw := roundi(b.half.x / U)
			var hh := roundi(b.half.y / U)
			_px(c - Vector2i(hw + 1, hh + 1), OUTLINE, hw * 2 + 2, hh * 2 + 2)
			_px(c - Vector2i(hw, hh), Color("54394e"), hw * 2, hh * 2)
			_px(c - Vector2i(hw, hh), Color("ff6933"), hw * 2, 2)
	elif kind == "amaranth_captain":
		var mw: float = float(m.get("miasma_x", 0.0))
		if mw > 4.0:
			var w_cells := ceili(mw / U)
			var h_cells := ceili(Maps.HEIGHT / U)
			_px(Vector2i(0, 0), Color(0.18, 0.72, 0.62, 0.35), w_cells, h_cells)
			_px(Vector2i(ceili(Maps.WIDTH / U) - w_cells, 0), Color(0.18, 0.72, 0.62, 0.35), w_cells, h_cells)
		for plat: Dictionary in m.get("loop_platforms", []):
			var c := _cell(plat.pos)
			var hw := roundi(plat.half.x / U)
			var hh := roundi(plat.half.y / U)
			_px(c - Vector2i(hw + 1, hh + 1), OUTLINE, hw * 2 + 2, hh * 2 + 2)
			_px(c - Vector2i(hw, hh), Color("296b6e"), hw * 2, hh * 2)
			_px(c - Vector2i(hw, hh), Color("6ef2d6"), hw * 2, 2)
	elif kind == "root_hydra":
		var my: float = float(m.get("bottom_miasma_y", Maps.HEIGHT + 40.0))
		if my < Maps.HEIGHT:
			var top_cell := floori(my / U)
			_px(Vector2i(0, top_cell), Color("94ff5c"), ceili(Maps.WIDTH / U), 2)
			_px(Vector2i(0, top_cell + 2), Color(0.24, 0.56, 0.18, 0.52), ceili(Maps.WIDTH / U), ceili((Maps.HEIGHT - my) / U) + 2)
		for t: Dictionary in m.get("tentacles", []):
			var origin: Vector2 = t.origin
			var dir: Vector2 = t.dir
			if float(t.warn) > 0.0:
				_line(origin, origin + dir * float(t.max_reach), Color("c4ff87"), 3)
			else:
				var tip := origin + dir * float(t.reach)
				_line(origin + Vector2.DOWN * U, tip + Vector2.DOWN * U, OUTLINE)
				_line(origin, tip, Color("3c8c30"))
				_spark(tip, Color("a6ff5c"), 3)
	elif kind == "stone_colossus":
		for plat: Dictionary in m.get("cyclops_platforms", []):
			var c := _cell(plat.pos)
			var hw := roundi(plat.half.x / U)
			var hh := roundi(plat.half.y / U)
			_px(c - Vector2i(hw + 1, hh + 1), OUTLINE, hw * 2 + 2, hh * 2 + 2)
			_px(c - Vector2i(hw, hh), Color("706354"), hw * 2, hh * 2)
			_px(c - Vector2i(hw, hh), Color("d9be8b"), hw * 2, 2)


func _draw_revivers(revivers: Array) -> void:
	for item in revivers:
		if not (item is Dictionary):
			continue
		var p: Vector2 = Maps.wrap_pos(item.get("pos", Vector2.ZERO))
		var prog: float = clampf(float(item.get("progress", 0.0)), 0.0, 1.0)
		var active: bool = int(item.get("helper", -1)) >= 0
		var ring_col := Color("6effb8") if active else Color("ffd783")
		_ring(p, 36.0, 2, OUTLINE)
		_ring(p, 34.0, 2, ring_col, -PI * 0.5, PI * prog)
		_spark(p + Vector2(0, -16), ring_col, 2 if active else 1)


# --- Monsters -------------------------------------------------------------------

func _draw_monster(m: Dictionary) -> void:
	var kind: String = String(m.get("kind", "wisp"))
	var sub: String = String(m.get("subtype", kind))
	if SHEETS.has(kind) or kind == "cataclysm_core":
		_draw_sheet_monster(m, "queen" if kind == "cataclysm_core" else kind, sub)
	else:
		_draw_procedural_monster(m, kind, sub)
	_draw_monster_extras(m, kind, sub)


func _draw_sheet_monster(m: Dictionary, sheet_key: String, sub: String) -> void:
	var boss := sheet_key == "queen"
	var skin := _queen_phase(m.hp, m.max_hp) if boss else int(_view.get("hardcore", false))
	var tex: Texture2D = SHEETS[sheet_key]
	var size := Vector2(tex.get_width() / 14, tex.get_height() / (9 if boss else 6))
	var dest := Rect2(-size * .5, size)
	var state: String = m.state
	var tired := state in ["recover", "stun"]
	var lunging := state in ["charge", "dart", "drill"]
	var flip: bool = sheet_key == "ram" and m.aim.x < 0
	var t := _elapsed + float(m.id) * .31
	var frame := posmod(floori(t * (float(BEAT.get(sheet_key, 10.0)) + (skin * 2 if boss else 0))), 6)
	var bob := roundi(sin(t * 5.0)) if motion else 0
	if m.warn > 0:
		frame = 6 + posmod(floori(t * 12), 4)
		bob = 0
	elif tired:
		frame = 10 + posmod(floori(t * 6), 2)
		bob = 1
	elif lunging or state == "blink":
		frame = 12 + posmod(floori(t * 16), 2)
		bob = 0
	var row := ROW_NORMAL
	if (m.spawn > 0 and not (boss and m.warn > 0)) or (state == "blink" and m.timer < .16) or m.get("ghost", false):
		row = ROW_GHOST
	elif m.flash > .08:
		row = ROW_FLASH
	var src := Rect2(Vector2(frame, skin * 3 + row) * size, size)
	var chroma: Color = SUBTYPE_CHROMA.get(sub, KIND_CHROMA.get(m.kind, PALE))
	var tint := Color.WHITE
	if sub in ["green_wisp", "green_elemental"]:
		tint = Color("8affb8")
	elif sub == "mole":
		tint = Color("f0c48a")
	elif sub == "scythe_seer":
		tint = Color("ff99bb")
	elif m.kind == "cataclysm_core":
		tint = Color("ffd0e8")
	for shift in _wrap(m.pos, size.x * .5 * U + 16):
		var at := Vector2(_cell(m.pos + shift) + Vector2i(0, bob)) * U
		if lunging and motion and Vector2(m.vel).length_squared() > 1.0:
			var delta: Vector2 = m.vel.normalized()
			for side in [-1, 1]:
				var tail: Vector2 = at - delta * 7 * U + delta.orthogonal() * 5 * side * U
				_line(tail - delta * 9 * U, tail, chroma)
				_line(tail - delta * 5 * U, tail, PALE)
		draw_set_transform(at, 0, Vector2(-U if flip else U, U))
		draw_texture_rect_region(tex, dest, src, tint)
		draw_set_transform(Vector2.ZERO)
		if state == "stun":
			for i in 3:
				var orbit := Vector2.from_angle((t * 7 if motion else 0.0) + i * TAU / 3) * Vector2(12, 2)
				var star := at + (orbit - Vector2(0, int(CROWN.get(m.kind, 12)) + 1)) * U
				_spark(star, OUTLINE, 3)
				_spark(star, GOLD, 2, Color.WHITE)
		elif state == "blink":
			_ring(at, (8 + 26 * m.timer) * U, 1, KIND_LIGHT.seer, 0, PI, 4, t * 7)


func _draw_procedural_monster(m: Dictionary, kind: String, sub: String) -> void:
	var sprite_key := "mimic" if m.get("disguised", false) else kind
	if not _sprites.has(sprite_key):
		sprite_key = "slime"
	var pair: Dictionary = _sprites[sprite_key]
	var flashing: bool = float(m.get("flash", 0.0)) > 0.08 or (kind == "exploder" and m.state == "armed" and posmod(floori(_elapsed * 16.0), 2) == 0)
	var sheet: Dictionary = pair.flash if flashing else pair.normal
	var t := _elapsed + float(m.id) * 0.31
	var frame := posmod(floori(t * 7.0), int(sheet.frames))
	var bob := roundi(sin(t * 5.0)) if motion and not m.get("disguised", false) else 0
	var flip: bool = Vector2(m.get("aim", Vector2.RIGHT)).x < 0.0
	var scale_mul := 1.45 if Bosses.is_boss(kind) else 1.0
	var src := Rect2(frame * int(sheet.w), 0, int(sheet.w), int(sheet.h))
	var dest := Rect2(-Vector2(sheet.pivot) * scale_mul, Vector2(sheet.w, sheet.h) * scale_mul)
	var tint := Color.WHITE
	if not flashing and SUBTYPE_CHROMA.has(sub):
		var base_c: Color = KIND_CHROMA.get(kind, Color.WHITE)
		var sub_c: Color = SUBTYPE_CHROMA[sub]
		if not sub_c.is_equal_approx(base_c):
			tint = Color.WHITE.lerp(sub_c, 0.55)
	if m.get("ghost", false) or m.get("state", "") == "vanish":
		tint.a = 0.55 if m.get("state", "") != "vanish" else 0.25

	# Draw worm trailing body segments before head!
	if kind == "worm":
		var segs: Array = m.get("segments", [])
		for i in range(segs.size() - 1, 0, -1):
			var sp: Vector2 = segs[i]
			var r := maxf(5.0, 12.0 - float(i) * 1.4)
			_disc(sp, r + 2.0, OUTLINE)
			_disc(sp, r, Color("5ea634") if i % 2 == 0 else Color("8bd946"))

	for shift in _wrap(m.pos, float(sheet.w) * scale_mul * U + 16.0):
		var at := Vector2(_cell(m.pos + shift) + Vector2i(0, bob)) * U
		draw_set_transform(at, 0.0, Vector2(-U if flip else U, U))
		draw_texture_rect_region(sheet.tex, dest, src, tint)
		draw_set_transform(Vector2.ZERO)


func _draw_monster_extras(m: Dictionary, kind: String, sub: String) -> void:
	var p: Vector2 = m.pos
	# Shield halo (SkeletonS / Shielded archers).
	if m.get("shield", false):
		_ring(p, float(m.radius) + 6.0, 2, Color("7af2ff"), 0.0, PI, 6, _elapsed * 2.5)
	# Mole armored shell ring.
	if int(m.get("shell_hp", 0)) > 0:
		_ring(p, float(m.radius) + 4.0, 2, Color("d9a35c"), 0.0, PI)
	# Winged archers get flapping pixel wings.
	if m.get("flying", false) and kind == "archer":
		var wing_y := sin(_elapsed * 16.0 + m.id) * 6.0
		for side in [-1.0, 1.0]:
			_line(p + Vector2(side * 10.0, -4.0), p + Vector2(side * 24.0, -12.0 + wing_y), PALE)
	# Scythe Cultist spinning blade glint.
	if sub == "scythe_seer":
		var orb := p + Vector2.from_angle(_elapsed * 6.0 + m.id) * 20.0
		_spark(orb, Color("ff5c8a"), 2)
	# Cataclysm Core orbital shield orbs!
	if kind == "cataclysm_core":
		for orb: Dictionary in m.get("shield_orbs", []):
			var op: Vector2 = orb.get("pos", p)
			_disc(op, 13.0, OUTLINE)
			_disc(op, 10.0, Color("61f2ff"))
			_spark(op, Color.WHITE, 2)
	# King Reaper active lethal beam!
	elif kind == "king_reaper" and m.get("beam_active", false):
		var dir := Vector2.from_angle(float(m.beam_angle))
		var end := _grid.trace(p, dir * 720.0) if _grid != null else p + dir * 720.0
		_line(p, p + Maps.delta(p, end), Color("ff3070"))
		_line(p + dir.orthogonal() * U, p + Maps.delta(p, end) + dir.orthogonal() * U, PALE)
	# Amaranth Captain directional frontal shield (1.50 rad arc)!
	elif kind == "amaranth_captain":
		var aim_ang := Vector2(m.aim).angle()
		_ring(p, float(m.radius) + 12.0, 3, Color("5effd8"), aim_ang, float(m.get("shield_arc", 1.50)) * 0.5)
	# Root Hydra 3 wall-mounted eyes!
	elif kind == "root_hydra":
		for eye: Dictionary in m.get("eyes", []):
			var ep: Vector2 = eye.pos
			var st: String = String(eye.state)
			_disc(ep, 22.0, OUTLINE)
			if st == "open":
				_disc(ep, 18.0, Color("fff0cd"))
				_disc(ep, 9.0, Color("ff3b5c"))
				_spark(ep, Color.WHITE, 2)
			elif st == "opening":
				_disc(ep, 16.0, Color("5a8c38"))
				_line(ep + Vector2(-12, 0), ep + Vector2(12, 0), GOLD)
			else:
				_disc(ep, 16.0, Color("385926"))
	# Stone Colossus 2 solid crushing fists!
	elif kind == "stone_colossus":
		for fist: Dictionary in m.get("fists", []):
			var fp: Vector2 = fist.pos
			var half: Vector2 = fist.half
			var c := _cell(fp)
			var hw := roundi(half.x / U)
			var hh := roundi(half.y / U)
			var hot: bool = fist.state in ["telegraph", "slam", "sweep"]
			_px(c - Vector2i(hw + 1, hh + 1), OUTLINE, hw * 2 + 2, hh * 2 + 2)
			var stone_dark := Color("5e4b3d") if not hot else Color("9e2e1e")
			var stone_mid := Color("8c7a63") if not hot else Color("ff6e42")
			var stone_hi := Color("e6d4b3") if not hot else Color("ffe09e")
			_px(c - Vector2i(hw, hh), stone_dark, hw * 2, hh * 2)
			_px(c - Vector2i(hw, hh), stone_mid, hw * 2 - 2, hh * 2 - 2)
			_px(c - Vector2i(hw, hh), stone_hi, hw * 2 - 2, 2)
			# Carved stone knuckle grooves & glowing ancient rune core.
			for k: int in [-1, 0, 1]:
				var kx: int = c.x + k * maxi(3, hw / 2)
				_px(Vector2i(kx, c.y + hh - 5), OUTLINE, 1, 5)
			var rune_c := Color("ff4824") if hot else Color("ffd452")
			_px(c - Vector2i(3, 3), OUTLINE, 7, 7)
			_px(c - Vector2i(2, 2), rune_c, 5, 5)
			_px(c - Vector2i(1, 1), Color("fff9e0"), 3, 3)
			if fist.state == "telegraph":
				_line(fp, Vector2(fp.x, Maps.HEIGHT - 60.0), Color("ff9e5e"), 3)


func _draw_spawn_portal(m: Dictionary, spawn: float) -> void:
	var kind: String = String(m.get("kind", "wisp"))
	var radius := 28.0 if Bosses.is_boss(kind) else (14.0 if kind == "wisp" else 17.0)
	var spin: float = (_elapsed + m.id) * 1.6 if motion else 0.0
	var reach := (radius + 3.0 * minf(1, spawn)) * U
	var chroma: Color = SUBTYPE_CHROMA.get(String(m.get("subtype", kind)), KIND_CHROMA.get(kind, GOLD))
	var light: Color = KIND_LIGHT.get(kind, PALE)
	for shift in _wrap(m.pos, reach + 10):
		var p: Vector2 = m.pos + shift
		_disc(p, reach, OUTLINE, 2)
		_ring(p, reach, 1, chroma, 0, PI, 4, spin)
		for i in 4:
			_spark(p + Vector2.from_angle(spin + i * PI / 2) * reach, light, 1)


func _sight(p: Vector2, dir: Vector2, reach: float, color: Color, locked: bool, start: float) -> void:
	if _grid == null:
		_line(p + dir * start, p + dir * reach, color, 1 if locked else 3)
		return
	var end := Maps.delta(p, _grid.trace(p, dir * reach))
	if end.length() < start:
		return
	var origin := p + dir * start
	if locked:
		_line(origin + Vector2.DOWN * U, p + end + Vector2.DOWN * U, OUTLINE)
	_line(origin, p + end, color, 1 if locked else 3)
	if locked:
		_spark(origin, GOLD, 2, Color.WHITE)


func _lane(p: Vector2, dir: Vector2, reach: float, width: float, locked: bool, color: Color) -> void:
	var normal := dir.orthogonal() * width
	var size := reach
	if _grid != null:
		for side in [-1, 0, 1]:
			var edge: Vector2 = p + normal * side
			size = minf(size, Maps.delta(edge, _grid.trace(edge, dir * reach)).length())
	if size < width + 8:
		return
	for side in [-1, 1]:
		_line(p + normal * side, p + normal * side + dir * size, color, 1 if locked else 3)
	var spacing := 42.0 if width < 30 else 64.0
	var distance := width + 8.0 + fposmod(_elapsed * 94.0, spacing)
	while distance < size:
		var tip := p + distance * dir
		for side in [-1, 1]:
			_line(tip - dir * 10 + normal * side * .6, tip, PALE)
		distance += spacing


func _draw_telegraph(m: Dictionary, warn: float) -> void:
	var hard: bool = _view.get("hardcore", false)
	var locked: bool = bool(m.get("locked", false))
	var aim: Vector2 = m.get("aim", Vector2.RIGHT)
	var kind: String = String(m.get("kind", "wisp"))
	var ink: Color = KIND_LIGHT.get(kind, PALE) if not locked else Color("ff8762")
	if warn < .14:
		ink = PALE
	for shift in _wrap(m.pos, 395):
		var p: Vector2 = m.pos + shift
		match kind:
			"ram":
				_lane(p, aim, 240, m.radius, locked, ink)
			"wisp", "seer":
				var seer: bool = kind == "seer"
				var reach := 370.0 if seer else 174.0
				if hard:
					for side in [-1, 1]:
						_sight(p, aim.rotated(side * (.35 if seer else .26)), reach * .7, ink, locked, 50)
				_sight(p, aim, reach, PALE if locked else ink, locked, 54)
			"bat", "birdman":
				_lane(p, aim, 210, m.radius * 0.8, locked, ink)
			"archer", "crystal", "artificer":
				_sight(p, aim, 320.0, PALE if locked else ink, locked, 36.0)
			"exploder":
				var blast_r: float = float(m.get("explode_on_death", 220.0))
				_ring(p, blast_r * (1.0 - clampf(warn, 0.0, 1.0) * 0.4), 2, Color("ff4c44"), 0.0, PI, 8, _elapsed * 5.0)
			"king_reaper":
				if m.pattern_name == "reaper_beam":
					_sight(p, Vector2.from_angle(float(m.get("beam_angle", 0.0))), 680.0, Color("ff5c8a"), locked, 42.0)
				else:
					_ring(p, 54.0, 2, ink, 0.0, PI, 6, _elapsed * 4.0)
			"queen", "cataclysm_core":
				match String(m.get("pattern_name", "")):
					"dive":
						var diff := Maps.delta(m.pos, m.lock)
						_lane(p, aim, minf(350, diff.length()), m.radius, locked, ink)
					"ring", "bullets":
						var n := 16 if hard else 12
						for i in n:
							var dir := Vector2.from_angle(float(m.pattern) * .27 + i * TAU / n)
							_sight(p, dir, 123, ink, locked, 78)
					"brood":
						for portal: Vector2 in m.get("portals", []):
							var at := p + Maps.delta(m.pos, portal)
							_ring(at, 25, 1, GOLD, 0, PI, 4, _elapsed * 4)
							_spark(at, KIND_CHROMA.wisp, 3)
					"spiral":
						var arms := 3 if hard else 2
						for i in arms:
							var angle := aim.angle() + PI * .5 + i * TAU / arms
							for j in 9:
								var dir := Vector2.from_angle(angle + float(m.side) * j * .15)
								_spark(p + dir * (133 - j * 6), ink, 2 if j == 0 else 1)
					_:
						var spread := 3 if hard else 2
						for i in range(-spread, spread + 1):
							_sight(p, aim.rotated(i * .2), 215 - 19 * absi(i), ink, locked, 94)
			_:
				_sight(p, aim, 220.0, ink, locked, 42.0)


# --- HP pips & Boss health bar --------------------------------------------------

func _draw_hp_pips(m: Dictionary, max_hp: int) -> void:
	var kind: String = String(m.get("kind", "wisp"))
	var pos: Vector2 = Maps.wrap_pos(m.get("pos", Vector2.ZERO))
	var radius: float = maxf(12.0, float(m.get("radius", 22.0)))
	var hp: int = clampi(int(m.get("hp", max_hp)), 0, max_hp)
	var flash: float = maxf(0.0, float(m.get("flash", 0.0)))
	var is_boss := Bosses.is_boss(kind) or max_hp > 8
	var top_offset: int = int(CROWN.get(kind, 13)) + (7 if is_boss else 5)
	var bar_margin := maxf(radius, 90.0 if is_boss else 48.0)

	for shift in _wrap(pos, bar_margin):
		var c := _cell(pos + shift) + Vector2i(0, -top_offset)
		if is_boss:
			_draw_boss_bar(c, hp, max_hp, flash > 0.0, Bosses.is_boss(kind))
		else:
			_draw_pip_row(c, hp, max_hp, flash > 0.0)


func _draw_pip_row(center: Vector2i, hp: int, max_hp: int, flashing: bool) -> void:
	var pip_w := 3
	var pip_h := 2
	var gap := 1
	var inner_w := max_hp * pip_w + (max_hp - 1) * gap
	var x0 := center.x - inner_w / 2
	var y0 := center.y - 1
	_px(Vector2i(x0 - 1, y0 - 1), OUTLINE, inner_w + 2, pip_h + 2)
	var ratio := float(hp) / float(max_hp)
	var fill_col := Color("5be896") if ratio > 0.6 else (Color("ffbe3b") if ratio > 0.3 else Color("ff4c58"))
	if flashing:
		fill_col = FLASH_FILL
	var hi_col := fill_col.lerp(Color.WHITE, 0.45)
	for i in max_hp:
		var px := x0 + i * (pip_w + gap)
		if i < hp:
			_px(Vector2i(px, y0), fill_col, pip_w, pip_h)
			_px(Vector2i(px, y0), hi_col, pip_w - 1, 1)
		else:
			_px(Vector2i(px, y0), HP_EMPTY, pip_w, pip_h)


func _draw_boss_bar(center: Vector2i, hp: int, max_hp: int, flashing: bool, regal: bool) -> void:
	var phase := _queen_phase(hp, max_hp)
	var fill_col: Color = FLASH_FILL if flashing else QUEEN_PHASE_CHROMA[phase]
	var hi_col: Color = Color.WHITE if flashing else QUEEN_PHASE_LIGHT[phase]
	var trim := GOLD if regal else Color("a8bdc4")

	if max_hp <= 12:
		var pip_w := 3
		var gap := 1
		var inner_w := max_hp * pip_w + (max_hp - 1) * gap
		var x0 := center.x - inner_w / 2
		var y0 := center.y - 2
		_px(Vector2i(x0 - 2, y0 - 2), OUTLINE, inner_w + 4, 7)
		_px(Vector2i(x0 - 1, y0 - 1), trim, inner_w + 2, 5)
		_px(Vector2i(x0, y0), HP_BG, inner_w, 3)
		for i in max_hp:
			var px := x0 + i * (pip_w + gap)
			if i < hp:
				_px(Vector2i(px, y0), fill_col, pip_w, 3)
				_px(Vector2i(px, y0), hi_col, pip_w, 1)
			else:
				_px(Vector2i(px, y0), HP_EMPTY, pip_w, 3)
		if regal:
			_draw_crown_pip(Vector2i(x0 - 4, y0 + 1), trim, hi_col)
		return

	var inner_w := 40
	var x0 := center.x - inner_w / 2
	var y0 := center.y - 2
	_px(Vector2i(x0 - 2, y0 - 2), OUTLINE, inner_w + 4, 7)
	_px(Vector2i(x0 - 1, y0 - 1), trim, inner_w + 2, 5)
	_px(Vector2i(x0, y0), HP_BG, inner_w, 3)
	var filled := clampi(ceili(float(hp) / float(max_hp) * float(inner_w)), 0, inner_w) if hp > 0 else 0
	if filled > 0:
		_px(Vector2i(x0, y0), fill_col, filled, 3)
		_px(Vector2i(x0, y0), hi_col, filled, 1)
	for frac: float in [1.0 / 3.0, 2.0 / 3.0]:
		var nx := x0 + roundi(float(inner_w) * frac)
		_px(Vector2i(nx, y0 - 1), OUTLINE, 1, 5)
	if regal:
		_draw_crown_pip(Vector2i(x0 - 4, y0 + 1), trim, hi_col)


func _draw_crown_pip(at: Vector2i, gold: Color, gem: Color) -> void:
	_px(at + Vector2i(-2, -2), OUTLINE, 5, 5)
	_px(at + Vector2i(-1, 0), gold, 3, 2)
	_px(at + Vector2i(-1, -1), gold, 1, 1)
	_px(at + Vector2i(0, -1), gem, 1, 1)
	_px(at + Vector2i(1, -1), gold, 1, 1)


# --- Hostile Projectiles (hazards) ----------------------------------------------

func _draw_hazard(h: Dictionary) -> void:
	var pos: Vector2 = Maps.wrap_pos(h.get("pos", Vector2.ZERO))
	var vel: Vector2 = h.get("vel", Vector2.ZERO)
	var radius: float = maxf(4.0, float(h.get("radius", 10.0)))
	var hkind: String = String(h.get("kind", "orb"))
	var tier := 0 if radius <= 11.5 else (1 if radius <= 18.0 else 2)
	var sheet: Dictionary = _hazards[tier]
	var fw: int = sheet.w
	var fh: int = sheet.h
	var pivot: Vector2i = sheet.pivot
	var phase_off := roundi(pos.x * 0.03 + pos.y * 0.05)
	var frame := posmod(floori(_elapsed * 16.0) + phase_off, sheet.frames)
	var src := Rect2(frame * fw, 0, fw, fh)
	var moving := vel.length_squared() > 4.0
	var back := -vel.normalized() if moving else Vector2.ZERO
	var margin := radius + 36.0
	var tint := Color.WHITE
	match hkind:
		"frost_glob", "bolt", "crystal_shard": tint = Color("99ebff")
		"spore_cloud": tint = Color("a6ff7a")
		"amaranth_shot": tint = Color("80ffe6")
		"prism": tint = Color("e0adff")
		"bone": tint = Color("f0e4cc")
		"missile": tint = Color("75e6ff")

	for shift in _wrap(pos, margin):
		var p := pos + shift
		var c := _cell(p)
		if h.get("arm", 0.0) > 0.0:
			_ring(p, radius + U, 1, Color("ff4865"))
			_spark(p, GOLD, 1)
			continue
		if hkind in ["lance", "laser", "arrow", "drill"]:
			_line(p, p + back * (48 if hkind == "laser" else 41), Color("ff3d73") if hkind != "arrow" else PALE)
			_line(p, p + back * 23, PALE)
		elif hkind in ["scythe", "blade"]:
			_ring(p, radius + 3.0, 2, Color("ff5c93"), _elapsed * 14.0, PI * 0.6)
		elif hkind == "bomb_drop":
			_ring(p, radius + 2.0, 1, Color("ff7838"))
		if moving:
			var steps := 3 if tier >= 1 else 2
			for i in range(steps, 0, -1):
				var dist := float(i) * (2.6 + float(tier) * 0.8)
				var q := c + Vector2i((back * dist).round())
				var tail_col := Color("d91e5b") if i == steps else (Color("ff6933") if i == 2 else Color("ffd05c"))
				var sz := 2 if (i == 1 and tier >= 1) else 1
				if sz == 2:
					_px(q - Vector2i(1, 1), OUTLINE, 4, 4)
					_px(q, tail_col, 2, 2)
				else:
					_px(q - Vector2i(1, 0), OUTLINE, 3, 1)
					_px(q - Vector2i(0, 1), OUTLINE, 1, 3)
					_px(q, tail_col)
		var top_left := Vector2(c - pivot) * U
		draw_texture_rect_region(sheet.tex, Rect2(top_left, Vector2(fw, fh) * U), src, tint)


# --- Helpers & pixel primitives -------------------------------------------------

static func _queen_phase(hp: int, max_hp: int) -> int:
	if max_hp <= 0:
		return 0
	var ratio := float(hp) / float(max_hp)
	if ratio <= 0.33:
		return 2
	if ratio <= 0.66:
		return 1
	return 0


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / U), floori(p.y / U))


func _px(q: Vector2i, c: Color, w := 1, h := 1) -> void:
	draw_rect(Rect2(Vector2(q) * U, Vector2(w, h) * U), c)


static func _line_cells(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var d := (b - a).abs()
	var s := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var err := d.x - d.y
	var q := a
	while true:
		cells.append(q)
		if q == b:
			break
		var e2 := 2 * err
		if e2 > -d.y:
			err -= d.y
			q.x += s.x
		if e2 < d.x:
			err += d.x
			q.y += s.y
	return cells


func _line(a: Vector2, b: Vector2, c: Color, step := 1) -> void:
	var cells := _line_cells(_cell(a), _cell(b))
	for i in range(0, cells.size(), step):
		_px(cells[i], c)


func _ring(center: Vector2, radius: float, width: int, c: Color, facing := 0.0, span := PI,
		dashes := 0, turn := 0.0) -> void:
	var o := _cell(center)
	var outer := radius / U
	if outer < 1.0:
		_px(o, c)
		return
	var inner := outer - width
	var partial := span < PI or dashes > 0
	var top := floori(outer)
	for dy in range(-top, top + 1):
		var xo := floori(sqrt(maxf(0.0, outer * outer - dy * dy)))
		var xi := -1
		if inner >= absf(dy):
			xi = floori(sqrt(maxf(0.0, inner * inner - dy * dy)))
		var runs := [Vector2i(-xo, xo)] if xi < 0 else [Vector2i(-xo, -xi - 1), Vector2i(xi + 1, xo)]
		for run: Vector2i in runs:
			if run.x > run.y:
				continue
			if not partial:
				_px(o + Vector2i(run.x, dy), c, run.y - run.x + 1)
				continue
			var start := 0
			var open := false
			for x in range(run.x, run.y + 2):
				var keep := x <= run.y and _on_arc(Vector2(x, dy), facing, span, dashes, turn)
				if keep and not open:
					start = x
					open = true
				elif not keep and open:
					_px(o + Vector2i(start, dy), c, x - start)
					open = false


static func _on_arc(v: Vector2, facing: float, span: float, dashes: int, turn: float) -> bool:
	var angle := v.angle()
	if span < PI and absf(angle_difference(facing, angle)) > span:
		return false
	return dashes == 0 or fposmod((angle - turn) * dashes / TAU, 1.0) < 0.55


func _disc(center: Vector2, radius: float, c: Color, density := -1) -> void:
	var o := _cell(center)
	var r := radius / U
	var top := floori(r)
	for dy in range(-top, top + 1):
		var xo := floori(sqrt(maxf(0.0, r * r - dy * dy)))
		var q := o + Vector2i(-xo, dy)
		if density < 0:
			_px(q, c, 2 * xo + 1)
		else:
			draw_texture_rect_region(_dither[density], Rect2(Vector2(q) * U, Vector2(2 * xo + 1, 1) * U),
					Rect2(Vector2(q), Vector2(2 * xo + 1, 1)), c)


func _spark(p: Vector2, c: Color, arm: int, core := PALE) -> void:
	var o := _cell(p)
	_px(o - Vector2i(arm, 0), c, 2 * arm + 1)
	_px(o - Vector2i(0, arm), c, 1, 2 * arm + 1)
	_px(o, core)


static func _wrap(p: Vector2, margin: float) -> Array[Vector2]:
	var offsets: Array[Vector2] = [Vector2.ZERO]
	if p.x < margin or p.x > Maps.WIDTH - margin:
		offsets.append(Vector2(Maps.WIDTH if p.x < margin else -Maps.WIDTH, 0.0))
	if p.y < margin or p.y > Maps.HEIGHT - margin:
		var dy := Vector2(0.0, Maps.HEIGHT if p.y < margin else -Maps.HEIGHT)
		for i in offsets.size():
			offsets.append(offsets[i] + dy)
	return offsets
