extends RefCounted

## Static map data. A solid tile wraps at both boundaries. Most arenas hold a
## single layout; the ice fortress deals one of its seven layouts per round.
## In a layout `#` is stone, `=` slippery ice and `x` cracked ice, which breaks
## a moment after an archer stands on it and returns in the next round.
## `b` is blastable masonry; `-` is a thin platform that only catches a fall.
const WIDTH := 1600.0
const HEIGHT := 900.0
const TILE := 50
const COLS := 32
const ROWS := 18
const LAYOUTS := {
	"moss": [
		"................................",
		"................................",
		"................................",
		".............######.............",
		"................................",
		"....#####..............#####....",
		"................................",
		"................................",
		"..........####....####..........",
		"................................",
		"###..........................###",
		"................................",
		".....######..........######.....",
		"................................",
		"..............####..............",
		"................................",
		"##########............##########",
		"................................",
	],
	"totem": [
		"................................",
		"................................",
		".....####..............####.....",
		"................................",
		"..............####..............",
		"................................",
		"###.......##........##.......###",
		"..........##........##..........",
		"..........##........##..........",
		".....###................###.....",
		"................................",
		"..............####..............",
		"................................",
		"####.....####......####.....####",
		"................................",
		"................................",
		".......##################.......",
		"................................",
	],
	"canopy": [
		"................................",
		"................................",
		"..........####....####..........",
		"................................",
		"...####..................####...",
		"................................",
		"..............####..............",
		"................................",
		".......####..........####.......",
		"................................",
		"##............................##",
		"................................",
		"....####......####......####....",
		"................................",
		"................................",
		".........####......####.........",
		"................................",
		"................................",
	],
	"falls": [
		"................................",
		"................................",
		"................................",
		"..####....................####..",
		"................................",
		"................................",
		"......####............####......",
		"................................",
		"................................",
		"..........####....####..........",
		"##............................##",
		"................................",
		"......####............####......",
		"................................",
		"..............####..............",
		"..####....................####..",
		"................................",
		"................................",
	],
	"roots": [
		"................................",
		"................................",
		"................................",
		"............########............",
		"................................",
		"................................",
		"..####....................####..",
		"................................",
		"..........###......###..........",
		".....#....................#.....",
		".....#....................#.....",
		"..####....###......###....####..",
		"................................",
		"................................",
		"......####....####....####......",
		"......#..................#......",
		"..####....................####..",
		"................................",
	],
	# Cidade do Eclipse (official arena: Muralhas, Rosácea, Abismo, Eclipse).
	# Muralhas: breach the gates below or cross the exposed parapet between the two watchtowers.
	"eclipse_1": [
		"................................",
		"................................",
		"................................",
		"...######..............######...",
		".....##..................##.....",
		".....##..................##.....",
		"###..##..###--------###..##..###",
		".....##..................##.....",
		"................................",
		"..-----..................-----..",
		"........####........####........",
		".........##..........##.........",
		".........bb..........bb.........",
		"..#####..bb..........bb..#####..",
		".........bb..........bb.........",
		"................................",
		"...##########################...",
		".....######..........######.....",
	],
	# Rosácea: flooded rose sanctuary. Cross the shatterable glass-stone nave
	# bridge beneath the swallow, smash the crypt pillars for a ground lane, or
	# plunge through the mirrored water seams to strike from above.
	"eclipse_3": [
		"................................",
		"................................",
		".....#####............#####.....",
		"......##................##......",
		"##............................##",
		".........----......----.........",
		"...####..................####...",
		"....##....................##....",
		"..........##........##..........",
		"###.......bbxxxxxxxxbb.......###",
		".....----..............----.....",
		"..............####..............",
		"..####....................####..",
		"....##....---......---....##....",
		"....bb....................bb....",
		"................................",
		"#####...######....######...#####",
		"..........##........##..........",
	],
	# Abismo: no floor in the shaft. Drop through the seam to change
	# islands or work up the shorter jumps around the outside.
	"eclipse_4": [
		"................................",
		"................................",
		"..........###......###..........",
		"...........#........#...........",
		"................................",
		".....###................###.....",
		"......#..................#......",
		"##............................##",
		"##.......###........###.......##",
		"..........#..........#..........",
		"...---....................---...",
		"................................",
		"......###..............###......",
		".......#................#.......",
		"###..........................###",
		"..#.......###......###.......#..",
		"...........##......##...........",
		"................................",
	],
	# Eclipse: two broken rings around a suspended altar. Lose the
	# inner lips underfoot or blast open a shortcut through the rim.
	"eclipse_5": [
		"................................",
		"................................",
		"..........###xxxxxx###..........",
		"................................",
		"................................",
		"...######..............######...",
		"...##......................##...",
		"...bb......................bb...",
		"...bb......................bb...",
		".....----xx##########xx----.....",
		"..............####..............",
		"................................",
		"................................",
		"...######..............######...",
		"...##......................##...",
		"................................",
		".........####xxxxxx####.........",
		"................................",
	],
	# Porto das Lanternas (Dev): mastros e cais de pedra, vergas finas,
	# caixotes quebráveis e um píer largo embaixo; wrap livre nas laterais.
	"porto_das_lanternas": [
		"................................",
		".....##....#........#....##.....",
		".....##....#........#....##.....",
		".....##----#..#--#..#----##.....",
		".....#.....#........#.....#.....",
		".....#....................#.....",
		"..#####...---.####.---...#####..",
		"...#........................#...",
		"...#........................#...",
		"---....#####.##--##.#####....---",
		"........#..............#........",
		"........#..............#........",
		".....#----#..##--##..#----#.....",
		"..bb.#.....b........b.....#.bb..",
		"..bb.######.#......#.######.bb..",
		".....#......#......#......#.....",
		"##########...######...##########",
		"....####......####......####....",
	],
	# Biblioteca Invertida (Dev): estantes de pedra inclusive no teto,
	# galerias finas e a pilha de livros quebrável fechando o centro baixo.
	"biblioteca_invertida": [
		"................................",
		"...####....###....###....####...",
		"...####....###....###....####...",
		"................................",
		".------...####....####...------.",
		"...#.......#........#.......#...",
		"................................",
		".....#####..--------..#####.....",
		"......#..................#......",
		"................................",
		".####...------....------...####.",
		".####......................####.",
		"................................",
		"...-----...####..####...-----...",
		"..............bbbb..............",
		"..#####.......bbbb.......#####..",
		"######...###.bbbbbb.###...######",
		"..#####.....########.....#####..",
	],
	# Deserto de Sal (Dev): crosta escorregadia (=) e rachada (x) sobre
	# rocha de sal; os inícios pisam em pedra, não na crosta.
	"deserto_de_sal": [
		"................................",
		"................................",
		"................................",
		"..####--...---....---...--####..",
		"...#........................#...",
		"...#........................#...",
		".======...####....####...======.",
		"...........#........#...........",
		"...........#........#...........",
		"----...======......======...----",
		"#..............................#",
		"#..............................#",
		"...#####...xxxxxxxxxx...#####...",
		"...............##...............",
		"........bb.....##.....bb........",
		"..####.........##.........####..",
		"####========########========####",
		"..#####.....########.....#####..",
	],
	# Torre do Relógio (Dev): ponteiros finos, contrapesos quebráveis,
	# pilares laterais para wall-jump e a engrenagem central embaixo.
	"torre_do_relogio": [
		"................................",
		"................................",
		"......####--.##--##.--####......",
		"................................",
		"...###--..#---....---#..--###...",
		"..#..........................#..",
		"..#...bbb..............bbb...#..",
		"..#..........................#..",
		"..#..........................#..",
		".....####....##--##....####.....",
		"..#..........................#..",
		"..#......bb..........bb......#..",
		".######....#---..---#....######.",
		"..#..........................#..",
		"......##---..######..---##......",
		"..#..........######..........#..",
		"###########..######..###########",
		"....####......####......####....",
	],
	# Minas de Vidro (Dev): vidro escorregadio (=) entre rocha escura,
	# cristais quebráveis e pontes finas; fundo fechado, sem vão vazio.
	"minas_de_vidro": [
		"................................",
		"................................",
		"............b......b............",
		"..####..---.========.---..####..",
		"...#........................#...",
		"...#........................#...",
		"..==###==..####..####..==###==..",
		"....#......................#....",
		"....#......................#....",
		"----...##---..####..---##...----",
		"........#..............#........",
		"........#..............#........",
		"....####..==########==..####....",
		".....bb......bb..bb......bb.....",
		"................................",
		"######....====....====....######",
		"########...==######==...########",
		"..#####......######......#####..",
	],
	# Cemitério de Navios (Dev): cascos e mastros de pedra, cordas finas,
	# barris quebráveis e píeres largos sobre a maré (só fundo).
	"cemiterio_de_navios": [
		"................................",
		"...............##...............",
		".....#..----.######.----..#.....",
		".....#....................#.....",
		".....#.bb..............bb.#.....",
		"..#######..----..----..#######..",
		"..#..........................#..",
		"..#..........................#..",
		"#####...####........####...#####",
		".........#............#.........",
		".....bb..................bb.....",
		"....######...------...######....",
		".....#....................#.....",
		"..#####....----..----....#####..",
		"...#........................#...",
		"####........#......#........####",
		"########...##########...########",
		"..#####.....########.....#####..",
	],
	"ice_hall": [
		"##...######################...##",
		"##.......##############.......##",
		"............########............",
		"...............##...............",
		"...............##...............",
		"...............##...............",
		"####...........##...........####",
		"##.............##.............##",
		"##.........==========.........##",
		"##.........#...##...#.........##",
		"##............................##",
		"####........................####",
		"##.....##..............##.....##",
		"##.....##..............##.....##",
		"##.....##.....####.....##.....##",
		"##.....##....######....##.....##",
		"##...######################...##",
		"##...######################...##",
	],
	"ice_cave": [
		"#############......#############",
		"#####...#####......#####...#####",
		"####.....##..........##.....####",
		"###..........................###",
		"###..........................###",
		"###..........................###",
		"##.........##......##.........##",
		"##........####....####........##",
		"##............................##",
		"##............................##",
		"####........................####",
		"######........====........######",
		"##............................##",
		"##.......##..........##.......##",
		"##......####........####......##",
		"##.....######......######.....##",
		"####...#######xxxx#######...####",
		"##############....##############",
	],
	"ice_chapel": [
		"###..........................###",
		"................................",
		"................................",
		"................................",
		"................................",
		"####.......###....###.......####",
		"##.......###........###.......##",
		"##.....###............###.....##",
		"##............................##",
		"##............................##",
		"#####......................#####",
		"................................",
		"................................",
		"..............####..............",
		"............########............",
		"#####......##########......#####",
		"######...##############...######",
		"######...##############...######",
	],
	"ice_wall": [
		"................................",
		"................................",
		"................................",
		"................................",
		".....####..............####.....",
		"................................",
		"................................",
		"................................",
		"####......##========##......####",
		"##............................##",
		"##............................##",
		"................................",
		".......###............###.......",
		"................................",
		"................................",
		"................................",
		"#####.......########.......#####",
		"................................",
	],
	"ice_mine": [
		"###...####################...###",
		"##..........########..........##",
		"##..........########..........##",
		"##............................##",
		"##............................##",
		"####x......................x####",
		"##............................##",
		"##......================......##",
		"##............................##",
		"##............................##",
		"######....................######",
		"................................",
		"................................",
		"................................",
		"........##............##........",
		"##......##...xx##xx...##......##",
		"##......##...######...##......##",
		"###...####################...###",
	],
	"ice_night": [
		"#####......##########......#####",
		"##............................##",
		"##............................##",
		"##............................##",
		"##............................##",
		"##............................##",
		"##............................##",
		"##.....##################.....##",
		"##.....##....######....##.....##",
		"##............####............##",
		"##............................##",
		"#####......................#####",
		"................................",
		"................................",
		"................................",
		".........###........###.........",
		"######...###========###...######",
		"######...##############...######",
	],
	"ice_storm": [
		"................................",
		"................................",
		"................................",
		"................................",
		"####........########........####",
		"##............................##",
		"##............................##",
		"##............................##",
		"##.....##..............##.....##",
		"####...##..............##...####",
		"##.....##==============##.....##",
		"................................",
		"................................",
		"................................",
		"................................",
		"###.......##........##.......###",
		"####...######......######...####",
		"###########..........###########",
	],
	# Give the catch rail a foothold under each end of the gap. Keep the PvP flanks equal.
	"rift1": [
		"................................",
		"................................",
		"................................",
		".............######.............",
		"................................",
		"...#####..---......---..#####...",
		"................................",
		"................................",
		"##b........###bbbb###........b##",
		"................................",
		"................................",
		".....----....------....----.....",
		"................................",
		"####......###......###......####",
		"................................",
		"................................",
		".....#####....####....#####.....",
		"................................",
	],
	# Climb through the exposed west ramps or take cover under the east balcony.
	"rift2": [
		"................................",
		"................................",
		"................................",
		".......###bb.......bb####.......",
		"................................",
		".............------.............",
		"---..........................---",
		".........---.........###........",
		"..............####..............",
		"..#####..................#####..",
		"................................",
		"........---..b....b...---.......",
		".............b....b.............",
		"###.......####....####.......###",
		"................................",
		"....----........................",
		".............------....#####....",
		"................................",
	],
	# Take the staggered east steps or break through the trunk to reach the canopy.
	"rift3": [
		"................................",
		"................................",
		"...........-----................",
		"................................",
		".....####............####bb.....",
		"................................",
		"--...........###............----",
		"..................---...........",
		".......----.....................",
		"................................",
		"..###......bb###........####....",
		"................................",
		"......----........###...........",
		"................................",
		"...........###.........----.....",
		"................................",
		"##bb###.........----........####",
		"................................",
	],
	# Breach the west wall for a cross-shot or cut the east lip for a vertical drop.
	"rift4": [
		"................................",
		"................................",
		"................................",
		".............######.............",
		"...####..................####...",
		"................................",
		".........##bb......bb##.........",
		"................................",
		"##....---....------....---....##",
		"................................",
		"..........##....................",
		"......###..b........bb####......",
		"---........b.................---",
		".............######.............",
		"................................",
		"....#####..............#####....",
		"##........---......---........##",
		"................................",
	],
	# Short and long ice runs frame an open boss chamber. Cut the two lower links.
	"rift5": [
		"................................",
		"................................",
		"................................",
		"..............####..............",
		"................................",
		".......#===#.......#=====#......",
		"................................",
		"..---......................---..",
		".........---........---.........",
		"##===#....................#===##",
		"............#======#............",
		"................................",
		"......---..............---......",
		"..####....----....----....####..",
		"................................",
		"................................",
		"####....####bb####bb####....####",
		"................................",
	],
}

# Feet in tile coordinates. The middle pair rotates into the outside pair's
# positions every round so neither player owns the high ground in a duel.
const STARTS := {
	"moss": [Vector2(5, 16), Vector2(27, 16), Vector2(12, 8), Vector2(20, 8)],
	"totem": [Vector2(6.5, 9), Vector2(25.5, 9), Vector2(11, 13), Vector2(21, 13)],
	"canopy": [Vector2(5, 4), Vector2(27, 4), Vector2(11, 15), Vector2(21, 15)],
	"falls": [Vector2(4, 15), Vector2(28, 15), Vector2(12, 9), Vector2(20, 9)],
	"roots": [Vector2(4, 6), Vector2(28, 6), Vector2(11.5, 11), Vector2(20.5, 11)],
	"eclipse_1": [Vector2(5.5, 13), Vector2(26.5, 13), Vector2(10.5, 6), Vector2(21.5, 6)],
	"eclipse_3": [Vector2(3.5, 12), Vector2(28.5, 12), Vector2(4.5, 6), Vector2(27.5, 6)],
	"eclipse_4": [Vector2(6.5, 5), Vector2(25.5, 5), Vector2(7.5, 12), Vector2(24.5, 12)],
	"eclipse_5": [Vector2(5.5, 5), Vector2(26.5, 5), Vector2(6.5, 13), Vector2(25.5, 13)],
	"porto_das_lanternas": [Vector2(8.5, 14), Vector2(23.5, 14), Vector2(14.5, 9), Vector2(17.5, 9)],
	"biblioteca_invertida": [Vector2(2.5, 10), Vector2(29.5, 10), Vector2(12.5, 13), Vector2(19.5, 13)],
	"deserto_de_sal": [Vector2(4.5, 3), Vector2(27.5, 3), Vector2(13.5, 16), Vector2(18.5, 16)],
	"torre_do_relogio": [Vector2(4.5, 16), Vector2(27.5, 16), Vector2(7.5, 2), Vector2(24.5, 2)],
	"minas_de_vidro": [Vector2(3.5, 3), Vector2(28.5, 3), Vector2(14.5, 16), Vector2(17.5, 16)],
	"cemiterio_de_navios": [Vector2(4.5, 5), Vector2(27.5, 5), Vector2(14.5, 16), Vector2(17.5, 16)],
	"ice_hall": [Vector2(2.5, 6), Vector2(29.5, 6), Vector2(14.5, 14), Vector2(17.5, 14)],
	"ice_cave": [Vector2(2.5, 10), Vector2(29.5, 10), Vector2(9.5, 13), Vector2(22.5, 13)],
	"ice_chapel": [Vector2(2.5, 10), Vector2(29.5, 10), Vector2(14.5, 13), Vector2(17.5, 13)],
	"ice_wall": [Vector2(2.5, 8), Vector2(29.5, 8), Vector2(6.5, 4), Vector2(25.5, 4)],
	"ice_mine": [Vector2(3.5, 10), Vector2(28.5, 10), Vector2(8.5, 14), Vector2(23.5, 14)],
	"ice_night": [Vector2(2.5, 16), Vector2(29.5, 16), Vector2(10.5, 15), Vector2(21.5, 15)],
	"ice_storm": [Vector2(3.5, 16), Vector2(28.5, 16), Vector2(7.5, 8), Vector2(24.5, 8)],
	"rift1": [Vector2(5.5, 5), Vector2(26.5, 5), Vector2(7.5, 16), Vector2(24.5, 16)],
	"rift2": [Vector2(4.5, 9), Vector2(27.5, 9), Vector2(11.5, 13), Vector2(20.5, 13)],
	"rift3": [Vector2(7, 4), Vector2(23.5, 4), Vector2(12.5, 14), Vector2(19.5, 12)],
	"rift4": [Vector2(5, 4), Vector2(27, 4), Vector2(7.5, 11), Vector2(24.5, 11)],
	"rift5": [Vector2(4, 13), Vector2(28, 13), Vector2(10, 16), Vector2(22, 16)],
}

const STONE := 1
const ICE := 2
const CRACK := 3
const BREAKABLE := 4
const ONEWAY := 5
const KINDS := {"#": STONE, "=": ICE, "x": CRACK, "b": BREAKABLE, "-": ONEWAY}

## Arenas offered in the menus and the layouts each one deals, in order.
const ARENAS := {
	"moss": ["moss"], "totem": ["totem"], "canopy": ["canopy"], "falls": ["falls"], "roots": ["roots"],
	"ice": ["ice_hall", "ice_cave", "ice_chapel", "ice_wall", "ice_mine", "ice_night", "ice_storm"],
	"eclipse": ["eclipse_1", "eclipse_3", "eclipse_4", "eclipse_5"],
}
## Cidade do Eclipse layouts, in order. Dealt by ARENAS.eclipse in Versus/LAN
## and stepped sequentially when selected individually in Modo Dev.
const ECLIPSE := ["eclipse_1", "eclipse_3", "eclipse_4", "eclipse_5"]
## Six further local Dev arenas approved for playtesting, in selector order.
## They never enter ARENAS or the network LEVELS index.
const DEV_MAPS := ["porto_das_lanternas", "biblioteca_invertida", "deserto_de_sal",
		"torre_do_relogio", "minas_de_vidro", "cemiterio_de_navios"]
## Every layout with a fixed index, so the network can name the current one.
const LEVELS := ["moss", "totem", "canopy", "falls", "roots",
		"ice_hall", "ice_cave", "ice_chapel", "ice_wall", "ice_mine", "ice_night", "ice_storm",
		"rift1", "rift2", "rift3", "rift4", "rift5",
		"eclipse_1", "eclipse_3", "eclipse_4", "eclipse_5"]

var level := ""
var cells := PackedByteArray()
var starts: Array
var blocks: Array
var safe_feet: Array[Vector2] = []
var ledges: Array[Rect2] = []
## Cracks start a fuse on contact; all fragile cells share the 31-bit snapshot
## mask in reading order. Their indices never change during the round.
var cracks: Array[Vector2i] = []
var fragile: Array[Vector2i] = []
var broken := 0


static func next_eclipse(level_id: String) -> String:
	return ECLIPSE[(ECLIPSE.find(level_id) + 1) % ECLIPSE.size()]


static func next_dev_map(level_id: String) -> String:
	return DEV_MAPS[(DEV_MAPS.find(level_id) + 1) % DEV_MAPS.size()]


## The layouts an arena deals. A bare layout id is an arena of its own.
static func levels(map_id: String) -> Array:
	if ARENAS.has(map_id):
		return ARENAS[map_id]
	return [map_id] if LAYOUTS.has(map_id) else ARENAS.moss


static func platforms(map_id: String, gone := 0) -> Array:
	return _runs(_fill(levels(map_id)[0] if ARENAS.has(map_id) else map_id, gone))


static func _fill(level_id: String, gone: int) -> PackedByteArray:
	var layout: Array = LAYOUTS.get(level_id, LAYOUTS.moss)
	var grid := PackedByteArray()
	grid.resize(COLS * ROWS)
	var bit := 1
	for y in ROWS:
		var row: String = layout[y]
		for x in COLS:
			var kind: int = KINDS.get(row[x], 0)
			if kind == CRACK or kind == BREAKABLE:
				if gone & bit:
					kind = 0
				bit <<= 1
			grid[y * COLS + x] = kind
	return grid


## Horizontal runs of platforms, including the top of one-way ledges.
static func _runs(grid: PackedByteArray) -> Array:
	var result: Array = []
	for y in ROWS:
		var left := 0
		while left < COLS:
			if grid[y * COLS + left] == 0:
				left += 1
				continue
			var thin := grid[y * COLS + left] == ONEWAY
			var end := left + 1
			while end < COLS and grid[y * COLS + end] != 0 and (grid[y * COLS + end] == ONEWAY) == thin:
				end += 1
			result.append(Rect2(left * TILE, y * TILE, (end - left) * TILE, TILE / 5 if thin else TILE))
			left = end
	return result


func _init(map_id: String) -> void:
	load_level(levels(map_id)[0])


## Replace the geometry in place, so every holder of this grid follows it.
func load_level(level_id: String) -> void:
	level = level_id if LAYOUTS.has(level_id) else "moss"
	starts = STARTS[level]
	cells = _fill(level, 0)
	broken = 0
	cracks.clear()
	fragile.clear()
	for i in cells.size():
		if cells[i] == CRACK or cells[i] == BREAKABLE:
			var cell := Vector2i(i % COLS, i / COLS)
			fragile.append(cell)
			if cells[i] == CRACK:
				cracks.append(cell)
	_index()


## Ledges are runs of standing surface: solid cells with open air above,
## wrapping like the world. Safe feet also need a second open cell above.
func _index() -> void:
	blocks = _runs(cells)
	ledges.clear()
	safe_feet.clear()
	for y in ROWS:
		var left := 0
		while left < COLS:
			if not _surface(left, y):
				left += 1
				continue
			var end := left + 1
			while end < COLS and _surface(end, y):
				end += 1
			ledges.append(Rect2(left * TILE, y * TILE, (end - left) * TILE, TILE))
			for x in range(left, end):
				if _open(x, y - 2) and cells[y * COLS + x] not in [CRACK, BREAKABLE]:
					safe_feet.append(Vector2((x + 0.5) * TILE, y * TILE))
			left = end


func _open(x: int, y: int) -> bool:
	return cells[posmod(y, ROWS) * COLS + posmod(x, COLS)] == 0


func _surface(x: int, y: int) -> bool:
	return not _open(x, y) and _open(x, y - 1)


## Remove a cracked cell. Returns false if it is not an intact crack.
func shatter(cell: Vector2i) -> bool:
	if cell not in cracks or cells[cell.y * COLS + cell.x] != CRACK:
		return false
	broken |= 1 << fragile.find(cell)
	cells[cell.y * COLS + cell.x] = 0
	_index()
	return true


## Test the blast circle against each wrapped tile face, not just its centre.
## Rebuild the geometry once so prior snapshots retain the old rectangles.
func blast(center: Vector2, radius: float) -> Array[Vector2i]:
	var removed: Array[Vector2i] = []
	if radius <= 0.0:
		return removed
	center = wrap_pos(center)
	var half := Vector2.ONE * (TILE * .5)
	for i in fragile.size():
		if broken & (1 << i):
			continue
		var cell := fragile[i]
		var offset := delta(center, Vector2(cell) * TILE + half).abs() - half
		if offset.max(Vector2.ZERO).length_squared() <= radius * radius:
			cells[cell.y * COLS + cell.x] = 0
			broken |= 1 << i
			removed.append(cell)
	if not removed.is_empty():
		_index()
	return removed


func kind(p: Vector2) -> int:
	return cells[posmod(floori(p.y / TILE), ROWS) * COLS + posmod(floori(p.x / TILE), COLS)]


## Solid cells right under a body's feet, wrapped into the grid.
func under(p: Vector2, half: Vector2) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	var y := posmod(floori((p.y + half.y + 1.0) / TILE), ROWS)
	for x in range(floori((p.x - half.x + 0.001) / TILE), floori((p.x + half.x - 0.001) / TILE) + 1):
		var cell := Vector2i(posmod(x, COLS), y)
		if cells[y * COLS + cell.x] != 0:
			found.append(cell)
	return found


## Air beyond a ledge is fine, but even a sliver of another material counts.
func only_on(p: Vector2, half: Vector2, material: int) -> bool:
	var feet := under(p, half)
	for cell in feet:
		if cells[cell.y * COLS + cell.x] != material:
			return false
	return not feet.is_empty()


func on_ice(p: Vector2, half: Vector2) -> bool:
	return only_on(p, half, ICE)


static func wrap_pos(p: Vector2) -> Vector2:
	return Vector2(fposmod(p.x, WIDTH), fposmod(p.y, HEIGHT))


static func delta(a: Vector2, b: Vector2) -> Vector2:
	var d := b - a
	if absf(d.x) > WIDTH * 0.5:
		d.x -= signf(d.x) * WIDTH
	if absf(d.y) > HEIGHT * 0.5:
		d.y -= signf(d.y) * HEIGHT
	return d


func solid(p: Vector2) -> bool:
	var tile := kind(p)
	return tile != 0 and tile != ONEWAY


## Descending steps are shorter than a tile. Only a top face crossed from
## above can catch the feet. Use unwrapped coordinates across the seam.
func landing(p: Vector2, half: Vector2, previous_feet_y: float) -> bool:
	var feet := p.y + half.y
	var y := floori(feet / TILE)
	if previous_feet_y > y * TILE + 0.001 or previous_feet_y > feet:
		return false
	var row := posmod(y, ROWS) * COLS
	for x in range(floori((p.x - half.x + 0.001) / TILE), floori((p.x + half.x - 0.001) / TILE) + 1):
		if cells[row + posmod(x, COLS)] != 0:
			return true
	return false


func blocked(p: Vector2, half: Vector2) -> bool:
	# Ignore exact contact with a tile face. Air gaps still count as open.
	var left := floori((p.x - half.x + 0.001) / TILE)
	var right := floori((p.x + half.x - 0.001) / TILE)
	var top := floori((p.y - half.y + 0.001) / TILE)
	var bottom := floori((p.y + half.y - 0.001) / TILE)
	for y in range(top, bottom + 1):
		var row := posmod(y, ROWS) * COLS
		for x in range(left, right + 1):
			var tile := cells[row + posmod(x, COLS)]
			if tile != 0 and tile != ONEWAY:
				return true
	return false


## Traverse grid crossings, including the seam, so a narrow corner cannot
## leak melee damage or a point-targeted effect through a platform.
func trace(origin: Vector2, travel: Vector2) -> Vector2:
	if travel.is_zero_approx():
		return origin
	var x := floori(origin.x / TILE)
	var y := floori(origin.y / TILE)
	var sx := int(signf(travel.x))
	var sy := int(signf(travel.y))
	var dx := TILE / absf(travel.x) if sx != 0 else INF
	var dy := TILE / absf(travel.y) if sy != 0 else INF
	var tx := (((x + maxi(sx, 0)) * TILE - origin.x) / travel.x) if sx != 0 else INF
	var ty := (((y + maxi(sy, 0)) * TILE - origin.y) / travel.y) if sy != 0 else INF
	while minf(tx, ty) <= 1.0:
		var t := minf(tx, ty)
		if tx <= t:
			x += sx
			tx += dx
		if ty <= t:
			y += sy
			ty += dy
		var tile := cells[posmod(y, ROWS) * COLS + posmod(x, COLS)]
		if tile != 0 and tile != ONEWAY:
			return wrap_pos(origin + travel * maxf(0.0, t - 0.005))
	return wrap_pos(origin + travel)


func clear_line(a: Vector2, b: Vector2) -> bool:
	return delta(trace(a, delta(a, b)), b).length_squared() < 0.001
