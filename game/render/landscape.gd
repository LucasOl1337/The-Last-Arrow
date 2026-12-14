extends Node2D

# One retained draw list per arena. Painted detail never changes the collision grid.
const Art := preload("res://ui/palette.gd")
const Stone := preload("res://art/tex/stone.jpg")
const GRID := preload("res://sim/maps.gd")
# Background tint, shaded edge, stone, moss, rim, suspended lights.
const PAINT := {
	"moss": ["8c9a8f","13211e","c5b791","7b9c3c","fae389","fff598"],
	"roots": ["7a918a","13251b","a19669","49a269","c0ed96","ffd3a1"],
	"totem": ["96a6c3","0b1a29","8095ac","24797d","8bf9de","62f7fd"],
	"falls": ["929ec9","101c3a","9da6dc","458ac1","c0fdff","9fdaff"],
	"canopy": ["b5a09d","2b1b1d","885440","b9542c","ffc272","ff9f45"],
}
var arena_id := ""
var blocks: Array = []
var palette: Array[Color] = []
var _rng := RandomNumberGenerator.new()
var _grid: GRID
var _bg := Sprite2D.new()
var _depth := ShaderMaterial.new()
var _cache: SubViewport
var _paint: Sprite2D
var _mesh_parts: Array[ArrayMesh] = []
var _positions := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


func _init() -> void:
	_depth.shader = preload("res://render/depth.gdshader")
	_bg.show_behind_parent = true
	_bg.position = Vector2(800, 450)
	add_child(_bg)


func arrange(id: String) -> void:
	if arena_id == id:
		return
	arena_id = id
	_grid = GRID.new(id)
	blocks = GRID.platforms(id)
	palette.clear()
	for hex in PAINT[id]:
		palette.append(Color(hex))
	_backdrop(id)
	queue_redraw()


# Render the tint and nine-sample blur once at the artwork's original
# resolution. Preserve live shader animation on the waterfall map.
func _backdrop(id: String) -> void:
	var image: Texture2D = Art.MAP_IMAGES[id]
	var flowing := id == "falls"
	_depth.set_shader_parameter("tint", palette[0].lightened(.053))
	_depth.set_shader_parameter("waterfalls", flowing)
	_bg.flip_h = flowing
	_bg.scale = Vector2(1618, 918) / image.get_size()
	if flowing or DisplayServer.get_name() == "headless":
		_bg.texture = image
		_bg.material = _depth
		return
	if _cache == null:
		_cache = SubViewport.new()
		_cache.disable_3d = true
		_paint = Sprite2D.new()
		_paint.centered = false
		_paint.material = _depth
		_cache.add_child(_paint)
		add_child(_cache)
	_cache.size = Vector2i(image.get_size())
	_paint.texture = image
	_cache.render_target_update_mode = SubViewport.UPDATE_ONCE
	_bg.material = null
	_bg.texture = _cache.get_texture()


func set_flow_time(clock: float) -> void:
	if arena_id == "falls":
		_depth.set_shader_parameter("flow_time", clock)


func _draw() -> void:
	if arena_id.is_empty():
		return
	_rng.seed = arena_id.hash()
	_mesh_parts.clear()
	var dst := Rect2(-9, -9, 1618, 918)
	_fade(dst, Color("04151a4b"), Color("04151a11"))
	_fade(Rect2(-8, 700, 1616, 208), Color("06131e00"), Color("0312189b"))
	for r: Rect2 in blocks:
		var shade := Rect2(r.position + Vector2(0, 5), r.size)
		draw_rect(shade.grow(4), Color("00151b24"))
		draw_rect(shade, Color("06151975"))
	for r: Rect2 in blocks:
		_bridge(r)
		_flush()


func _fade(r: Rect2, top: Color, bottom: Color) -> void:
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
			PackedColorArray([top, top, bottom, bottom]))


func _bridge(r: Rect2) -> void:
	var wood := arena_id == "canopy"
	var temple := arena_id == "totem"
	var falls := arena_id == "falls"
	var x := r.position.x
	var y := r.position.y
	var end := r.end.x
	var upper: bool = _grid.solid(Vector2(r.get_center().x, y - 2))
	var lower: bool = _grid.solid(Vector2(r.get_center().x, y + 52))
	draw_rect(r, palette[1])
	if wood:
		_lumber(r)
	else:
		_rock(r)
	_fade(r, Color("03232800"), Color("07161bc9"))
	draw_line(Vector2(x, y + 47), Vector2(end, y + 47), palette[1].lightened(.15), 1.3)
	if not lower:
		for i in int(r.size.x / 50):
			var p := Vector2(x + i * 50 + 8, y + 48)
			if _grid.solid(p + Vector2(10, 6)):
				continue
			if wood:
				_poly([p,p + Vector2(15, 9),p + Vector2(30, 0)], Color("3b251d"))
			elif falls:
				if _rng.randf() < .7:
					_crystals(p + Vector2(9, -3))
			elif _rng.randf() > .35:
				_poly([p,p + Vector2(10, 7),p + Vector2(23, _rng.randf_range(5, 11)),p + Vector2(33, 0)], palette[1])
				_vine(p, _rng.randi_range(8, 24) if not arena_id == "roots" else _rng.randi_range(14, 34))
	_flush()
	if falls:
		for i in int(r.size.x / 50):
			var crest := Vector2(x + 25 + i * 50, y + 25)
			var ink := Color(palette[4], .38)
			for z in 2:
				draw_arc(crest + Vector2(0, z * 5), 14, PI * .17, PI * .83, 7, ink, 1.4, true)
	if temple or wood:
		if r.size.x >= 100:
			_sigils(r.get_center() + Vector2(0, 4), wood)
		if temple and not lower and r.size.x >= 145 and _rng.randf() > .43:
			_lantern(Vector2(x + 21, y + 48))
	if upper and r.size.x <= 100:
		return
	draw_rect(Rect2(x, y + 2, r.size.x, 7), palette[1])
	draw_rect(Rect2(x, y + 1, r.size.x, 5), palette[3])
	draw_line(Vector2(x + 1, y + 1), Vector2(end - 1, y + 1), palette[4], 3.2)
	var px := x + 3
	while px < end - 6:
		var root := Vector2(px, y + 4)
		px += _rng.randf_range(4, 13)
		if wood:
			continue
		var length := _rng.randf_range(3, 12)
		var grass := palette[3].lerp(palette[4], _rng.randf_range(.05, .45))
		_poly([root,root + Vector2(3,length),root + Vector2(10,0)], palette[3].darkened(.24))
		if _rng.randf() < .46:
			_leaf(root, Vector2(_rng.randf_range(-4, 9), -length), grass)
		if _rng.randf() < .18:
			_disc(root + Vector2(0, -1), 3, grass)
			_stroke(root + Vector2(2, -1), root + Vector2(7, -1), palette[4], 1.8)
	if not wood and r.size.x >= 150:
		var sprout := Vector2(x + _rng.randf_range(13, r.size.x - 13), y + 1)
		for i in 6:
			_leaf(sprout, Vector2.UP.rotated(i * .5 - 1.25) * _rng.randf_range(10, 19),
				palette[3].lerp(palette[4], _rng.randf_range(.04, .32)))
		for i in 3:
			var tip := sprout + Vector2(_rng.randf_range(-10, 10), _rng.randf_range(-17, -7))
			_stroke(sprout, tip, palette[3], 2)
			_disc(tip, 3, Color("62f7fa") if temple else Color("f2c4ff") if falls else Color("ffd58d"))
			_disc(tip + Vector2(-1, -1), 1.5, Color.WHITE)


func _rock(r: Rect2) -> void:
	var w := r.size.x
	var x := r.position.x
	while w > 0:
		var n := minf(w, 250)
		var start := Vector2(_rng.randi_range(0, 512 - int(n)), _rng.randi_range(0, 464))
		draw_texture_rect_region(Stone, Rect2(x + 2, r.position.y + 2, n - 4, 45), Rect2(start, Vector2(n, 48)), palette[2])
		w -= n
		x += n
	draw_line(r.position + Vector2(2, 6), Vector2(r.position.x + 2, r.end.y - 5), palette[2], 2)
	draw_line(Vector2(r.end.x - 3, r.position.y + 6), r.end - Vector2(3, 4), palette[1], 3)


func _lumber(r: Rect2) -> void:
	for i in 2:
		var row := Rect2(r.position + Vector2(2, 4 + i * 22), Vector2(r.size.x - 4, 20))
		draw_rect(row, Color("965533") if i == 0 else Color("793c28"))
		draw_line(row.position, row.position + Vector2(row.size.x, 0), Color("e29756"), 2)
		for j in int(row.size.x / 9):
			var p := row.position + Vector2(_rng.randf_range(1, row.size.x - 20), _rng.randf_range(2, 19))
			draw_line(p, p + Vector2(19, _rng.randf_range(-1, 1)), Color("401616a6"), _rng.randf_range(.8, 2))
	for at in [r.position.x + 12, r.end.x - 20]:
		for i in 3:
			var p := Vector2(at + i * 4, r.position.y + 3)
			draw_line(p, p + Vector2(-7, 43), Color("352017"), 5)
			draw_line(p, p + Vector2(-7, 43), Color("dea86e"), 2.5)


# Build small groups of static, untextured primitives only when changing
# arenas. Keep the same paint order and full detail at every camera scale.
func _poly(pts: Array, c: Color) -> void:
	var base := _positions.size()
	for i in pts.size():
		_positions.append(pts[i])
		_colors.append(c)
		if i >= 2:
			_indices.append(base)
			_indices.append(base + i - 1)
			_indices.append(base + i)


func _stroke(a: Vector2, b: Vector2, c: Color, width: float) -> void:
	var v := a.direction_to(b).orthogonal() * (width * .5)
	_poly([a + v, b + v, b - v, a - v], c)


func _disc(p: Vector2, radius: float, c: Color) -> void:
	var ring := []
	for i in 64:
		ring.append(p + Vector2.from_angle(TAU * i / 64.0) * radius)
	_poly(ring, c)


func _flush() -> void:
	if _indices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _positions
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_parts.append(mesh)
	draw_mesh(mesh, null)
	_positions.clear()
	_colors.clear()
	_indices.clear()


func _leaf(root: Vector2, delta: Vector2, c: Color) -> void:
	var mid := root + delta * .5
	var flank := delta.orthogonal() * .24
	_poly([root, mid + flank, root + delta, mid - flank], c)
	_poly([root, mid - flank, root + delta], c.darkened(.28))


func _vine(base: Vector2, l: int) -> void:
	var center := base
	for i in int(l / 4.0):
		var tip := center + Vector2(_rng.randf_range(-2, 2), 4)
		_stroke(center, tip, palette[1], 2.5)
		var dir := -1 if i % 2 == 0 else 1
		_leaf(tip, Vector2(dir * _rng.randf_range(3, 7), 6), palette[3].darkened(.41))
		center = tip


func _crystals(base: Vector2) -> void:
	for i in 3:
		var root := base + Vector2(i * 7, 0)
		var tip := root + Vector2(_rng.randf_range(-3, 3), _rng.randf_range(8, 23))
		var edge := root + Vector2(6, 0)
		_poly([root, tip, edge], Color("224269"))
		_poly([root, tip, root + Vector2(2, 0)], Color("68afd2"))
		_stroke(root, edge, Color("2c5373"), 2)


func _sigils(c: Vector2, wood: bool) -> void:
	var shine := palette[4]
	_poly([c + Vector2(0, -18),c + Vector2(18, 0),c + Vector2(0, 18),c + Vector2(-18, 0)], palette[1])
	_flush()
	for side in [-1,1]:
		var a := Vector2(15 * side, 0)
		var b := Vector2(0, 15)
		draw_polyline(PackedVector2Array([c - b, c + a, c + b]), Color(shine, .75), 1.8, true)
		draw_line(c + a * 1.5, c + a * 2.55, Color(shine, .66), 1.5)
	if wood:
		draw_circle(c, 5, Color("ffce78"))
	else:
		draw_arc(c, 7, 0, 5, 14, shine, 2, true)
		draw_line(c, c + Vector2(1, -6), shine, 2)


func _lantern(p: Vector2) -> void:
	var glow := p + Vector2(0, 20)
	draw_line(p, glow, palette[1], 2)
	draw_circle(glow, 15, Color(palette[5], .13))
	draw_circle(glow, 8, palette[1])
	draw_circle(glow, 5, palette[5])
	draw_circle(glow + Vector2(-1, -2), 2, Color.WHITE)
