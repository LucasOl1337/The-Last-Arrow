extends SceneTree

const Maps := preload("res://sim/maps.gd")
const Motion := preload("res://sim/motion.gd")
const R := preload("res://sim/rules.gd")
const Landscape := preload("res://render/landscape.gd")
const RIFTS := ["rift1", "rift2", "rift3", "rift4", "rift5"]

var checks := 0
var failures := 0


func _initialize() -> void:
	var scene := Landscape.new()
	for id: String in RIFTS:
		_layout(id, scene)
	_touchdown()
	_blast()
	scene.free()
	print("Terrain: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _expect(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(note)


func _layout(id: String, scene: Landscape) -> void:
	var rows: Array = Maps.LAYOUTS[id]
	_expect(rows.size() == Maps.ROWS and rows.all(func(row: String) -> bool:
		return row.length() == Maps.COLS), id + ": full grid")
	_expect(Maps.levels(id) == [id] and id in Maps.LEVELS, id + ": standalone level")
	var grid := Maps.new(id)
	_expect(grid.starts.size() == 4, id + ": four starts")
	_expect(grid.cells.has(Maps.BREAKABLE) and grid.cells.has(Maps.ONEWAY), id + ": both mechanics")
	_expect(grid.fragile.size() <= 31, id + ": snapshot mask fits")
	for foot: Vector2 in grid.starts:
		var p := foot * Maps.TILE - Vector2.DOWN * R.HALF.y
		_expect(not grid.blocked(p, R.HALF) and grid.kind(foot * Maps.TILE) == Maps.STONE,
				id + ": unobstructed spawn on permanent stone")
		for side in [-1, 1]:
			_expect(not grid.blocked(p + Vector2(side * Maps.TILE, 0), R.HALF), id + ": open exit")
	for foot: Vector2 in grid.safe_feet:
		_expect(grid.kind(foot) not in [Maps.BREAKABLE, Maps.CRACK], id + ": stable chest support")
	var before := grid.blocks
	var removed := grid.blast(Vector2.ZERO, Maps.WIDTH)
	_expect(removed == grid.fragile and before != grid.blocks, id + ": all fragile cells removed")
	_expect(grid.blocks == Maps.platforms(id, grid.broken), id + ": snapshot geometry")
	for x in Maps.COLS:
		var catches := false
		for y in Maps.ROWS:
			if grid.cells[y * Maps.COLS + x] != 0:
				catches = true
				break
		_expect(catches, id + ": no endless fall after destruction in column %d" % x)
	scene.arrange(id, grid.broken)
	_expect(scene.blocks == grid.blocks and scene.arena_id == id, id + ": replay starts after a blast")
	_expect(scene._bg.texture != null and scene._masonry != null and scene._layer != null,
			id + ": background, dynamic and permanent layers")
	var sheet: Image = Landscape.ATLASES["falls" if id == "rift5" else scene._theme]
	var image := scene._bake(sheet)
	_expect(image.get_size() == Vector2i(1920, 1080), id + ": native HD layer")
	for i in grid.cells.size():
		if grid.cells[i] == Maps.ONEWAY:
			var pixel := Vector2i(i % Maps.COLS, i / Maps.COLS) * Landscape.T
			_expect(image.get_pixelv((pixel + Vector2i(7, 0)) * Landscape.D).is_equal_approx(Color("b9ffdb")),
					id + ": rail aligned with landing surface")
	scene.arrange(id, 0)
	_expect(scene.blocks == before, id + ": rewind restores every block")
	scene.arrange(id, grid.broken)
	_expect(scene.blocks == grid.blocks, id + ": replay blast on same layout")
	grid.load_level(id)
	_expect(grid.broken == 0 and grid.blocks == before, id + ": clean round reset")


func _touchdown() -> void:
	var grid := Maps.new("rift1")
	var motion := Motion.new(grid, [])
	var m := Motion.fresh()
	var top := Vector2(800, 550)
	var at := top - Vector2.DOWN * R.HALF.y
	var f := {"half": R.HALF, "pos": at + Vector2.DOWN * 4, "vel": Vector2.UP * 840}
	motion._integrate(f, m)
	_expect(f.pos.y < at.y and f.vel.y < 0 and not f.grounded, "rise through a walkway")
	f.vel = Vector2.DOWN * 925
	motion._integrate(f, m)
	_expect(f.pos == at and f.grounded and f.vel.y == 0.0, "land on the rail from above")
	f.vel = Vector2.RIGHT * 420
	motion._integrate(f, m)
	_expect(f.grounded and m.wall == 0, "walk along the rail without a wall grab")
	f.pos = at + Vector2.DOWN * 2
	f.vel = Vector2.DOWN * 200
	motion._integrate(f, m)
	_expect(f.pos.y > at.y + 2 and not f.grounded, "no snap back from below")
	_expect(not grid.solid(top) and grid.clear_line(top - Vector2(0, 55), top + Vector2(0, 65)),
			"shots cross one-way surfaces")
	_expect(grid.landing(Vector2(0, 290), Vector2(17, 12), 298) == false, "empty seam stays open")
	grid.load_level("rift2")
	_expect(grid.landing(Vector2(-2, 290), Vector2(17, 12), 298), "chest lands across the seam")
	grid.load_level("rift5")
	_expect(grid.on_ice(Vector2(800, 468), R.HALF), "frozen crossing is slippery")


func _blast() -> void:
	var grid := Maps.new("rift1")
	var cell := Vector2i(15, 8)
	var center := Vector2(775, 425)
	var above := center - Vector2(0, 60)
	var below := center + Vector2(0, 60)
	_expect(not grid.shatter(cell) and not grid.clear_line(above, below), "intact masonry is cover, not cracked ice")
	_expect(grid.blast(center, 1.0) == [cell], "only the drilled tile is removed")
	_expect(grid.clear_line(above, below) and grid.blast(center, 1.0).is_empty(), "new lane and idempotent damage")
	_expect(grid.blocks == Maps.platforms("rift1", grid.broken), "partial destruction round-trip")
	_expect(grid.blast(Vector2(800, 399), 51.0).size() == 3, "blast reaches nearby faces")
	_expect(grid.blast(Vector2(-2, 425), 103.0).size() == 2, "blast wraps across the side seam")
	_expect(grid.solid(Vector2(625, 425)), "stone is blast-proof")
	grid.load_level("ice_cave")
	_expect(grid.shatter(Vector2i(14, 16)) and grid.blast(Vector2(775, 825), 1.0).size() == 1,
			"cracked ice accepts both causes of damage")
	_expect(grid.broken == 3 and grid.blocks == Maps.platforms("ice_cave", 3), "original crack indices preserved")
