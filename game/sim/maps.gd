extends RefCounted

## Static map data from our five arenas. A solid tile wraps at both boundaries.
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
}

# Feet in tile coordinates. The middle pair rotates into the outside pair's
# positions every round so neither player owns the high ground in a duel.
const STARTS := {
	"moss": [Vector2(5, 16), Vector2(27, 16), Vector2(12, 8), Vector2(20, 8)],
	"totem": [Vector2(6.5, 9), Vector2(25.5, 9), Vector2(11, 13), Vector2(21, 13)],
	"canopy": [Vector2(5, 4), Vector2(27, 4), Vector2(11, 15), Vector2(21, 15)],
	"falls": [Vector2(4, 15), Vector2(28, 15), Vector2(12, 9), Vector2(20, 9)],
	"roots": [Vector2(4, 6), Vector2(28, 6), Vector2(11.5, 11), Vector2(20.5, 11)],
}

var cells := PackedByteArray()
var starts: Array
var blocks: Array
var safe_feet: Array[Vector2] = []
var ledges: Array[Rect2] = []


static func platforms(map_id: String) -> Array:
	var layout: Array = LAYOUTS.get(map_id, LAYOUTS.moss)
	var result: Array = []
	for y in ROWS:
		var row: String = layout[y]
		var left := 0
		while left < COLS:
			if row[left] == ".":
				left += 1
				continue
			var end := left + 1
			while end < COLS and row[end] == "#":
				end += 1
			result.append(Rect2(left * TILE, y * TILE, (end - left) * TILE, TILE))
			left = end
	return result


func _init(map_id: String) -> void:
	starts = STARTS.get(map_id, STARTS.moss)
	blocks = platforms(map_id)
	cells.resize(COLS * ROWS)
	for block: Rect2 in blocks:
		var y := int(block.position.y / TILE)
		for x in range(int(block.position.x / TILE), int(block.end.x / TILE)):
			cells[y * COLS + x] = 1
	for block: Rect2 in blocks:
		if solid(block.position + Vector2(1, -1)):
			continue
		ledges.append(block)
		for x in range(int(block.position.x + TILE * 0.5), int(block.end.x), TILE):
			var foot := Vector2(x, block.position.y)
			if not solid(foot - Vector2(0, TILE + 1)):
				safe_feet.append(foot)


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
	return cells[posmod(floori(p.y / TILE), ROWS) * COLS + posmod(floori(p.x / TILE), COLS)] != 0


func blocked(p: Vector2, half: Vector2) -> bool:
	# Ignore exact contact with a tile face. Air gaps still count as open.
	var left := floori((p.x - half.x + 0.001) / TILE)
	var right := floori((p.x + half.x - 0.001) / TILE)
	var top := floori((p.y - half.y + 0.001) / TILE)
	var bottom := floori((p.y + half.y - 0.001) / TILE)
	for y in range(top, bottom + 1):
		var row := posmod(y, ROWS) * COLS
		for x in range(left, right + 1):
			if cells[row + posmod(x, COLS)] != 0:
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
		if cells[posmod(y, ROWS) * COLS + posmod(x, COLS)] != 0:
			return wrap_pos(origin + travel * maxf(0.0, t - 0.005))
	return wrap_pos(origin + travel)


func clear_line(a: Vector2, b: Vector2) -> bool:
	return delta(trace(a, delta(a, b)), b).length_squared() < 0.001
