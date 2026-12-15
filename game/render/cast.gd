extends Node2D

## Side-view character renderer. The simulation owns positions, ages and interactions.
## Atlas coordinates from tools/cast_px.py and anchors stay in the original logical
## 960×540 grid even with 2× textures. A sheet holds the colors above a matching 1 px rim mask.
const Art = preload("res://art/cast_px/atlas.gd")
const R = preload("res://sim/rules.gd")
const Maps = preload("res://sim/maps.gd")
const PixelScreen = preload("res://render/pixel_screen.gd")
const ArsenalArt = preload("res://render/arsenal_art.gd")
const ATLAS_WIDTH := 512.0
const TEXTURES := {
	"mizu": preload("res://art/hd/cast_px/mizu.png"),
	"storm": preload("res://art/hd/cast_px/storm.png"),
	"kazan": preload("res://art/cast_px/kazan.png"),
	"nyx": preload("res://art/cast_px/nyx.png"),
}
const COSTUMES := {
	"mizu": [TEXTURES.mizu, preload("res://art/hd/cast_px/mizu_p2.png"),
		preload("res://art/hd/cast_px/mizu_p3.png"), preload("res://art/hd/cast_px/mizu_p4.png")],
	"storm": [TEXTURES.storm, preload("res://art/hd/cast_px/storm_p2.png"),
		preload("res://art/hd/cast_px/storm_p3.png"), preload("res://art/hd/cast_px/storm_p4.png")],
}
const IMPACT_FRAME := {"mizu": 1, "storm": 3, "kazan": 1, "nyx": 1}
const ELEVATION := ["_up", "_high", "", "_low", "_down"]
const SLOTS := [Color("72dbff"), Color("ff8169"), Color("b5ed7c"), Color("e7a7ff")]
const ACCENTS := {
	"mizu": Color("84baff"), "storm": Color("65ecff"),
	"kazan": Color("ff9248"), "nyx": Color("c98bff"),
}
const ECHO := Color("75f5ff")
const MARGIN := 160.0
const SHADE := Color(0.02, 0.04, 0.07)

var _state: Dictionary = {}
var _clock := 0.0
var _final_since := -1.0
# Canvas transform to device pixels and the local length of one sprite texel.
var _device := Transform2D.IDENTITY
var _texel := PixelScreen.UNIT


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func reset() -> void:
	_state = {}
	_clock = 0.0
	_final_since = -1.0
	queue_redraw()


func present(state: Dictionary, clock: float) -> void:
	_state = state
	_clock = clock
	if state.get("phase") != "matchover":
		_final_since = -1.0
	elif _final_since < 0.0 or clock < _final_since:
		_final_since = clock
	queue_redraw()


func _draw() -> void:
	if _state.is_empty():
		return
	_measure()
	# Shadows, delayed slashes and fallen archers stay behind the live silhouettes.
	for f: Dictionary in _state.fighters:
		_shadow(f)
	for e: Dictionary in _state.echoes:
		_echo(e)
	for alive: bool in [false, true]:
		for f: Dictionary in _state.fighters:
			if f.alive == alive:
				_fighter(f)
	draw_set_transform(Vector2.ZERO)


# Duplicate only near an edge, also at the diagonally opposite corner on a double wrap.
static func _wraps(center: Vector2) -> Array[Vector2]:
	var x := 0.0
	var y := 0.0
	if center.x < MARGIN:
		x = Maps.WIDTH
	elif center.x > Maps.WIDTH - MARGIN:
		x = -Maps.WIDTH
	if center.y < MARGIN:
		y = Maps.HEIGHT
	elif center.y > Maps.HEIGHT - MARGIN:
		y = -Maps.HEIGHT
	var positions: Array[Vector2] = [center]
	if x != 0.0:
		positions.append(center + Vector2(x, 0))
	if y != 0.0:
		positions.append(center + Vector2(0, y))
	if x != 0.0 and y != 0.0:
		positions.append(center + Vector2(x, y))
	return positions


func _shadow(f: Dictionary) -> void:
	if not f.alive:
		return
	var soles: Vector2 = f.pos + Vector2(0, f.half.y)
	var height := 0.0
	if not f.grounded:
		height = 90.0
		for p: Rect2 in _state.platforms:
			if soles.x >= p.position.x and soles.x < p.end.x:
				height = minf(height, fposmod(p.position.y - soles.y, Maps.HEIGHT))
		if height >= 90.0:
			return
	# Three flat steps instead of a fade, so the shadow stays a pixel shape.
	var weight := ceilf((1.0 - height / 90.0) * 3.0) / 3.0
	var half := roundi(10.0 + weight * 5.0)
	for point: Vector2 in _wraps(soles + Vector2(0, height)):
		var at := _snap(point)
		_cells(at, [
			Vector3i(2 - half, -2, half * 2 - 4),
			Vector3i(-half, -1, half * 2),
			Vector3i(1 - half, 0, half * 2 - 2),
			Vector3i(3 - half, 1, half * 2 - 6),
		], Color(SHADE, weight * 0.28))
		_cells(at, [
			Vector3i(3 - half, -1, half * 2 - 6),
			Vector3i(4 - half, 0, half * 2 - 8),
		], Color(SHADE, weight * 0.36))


static func _elapsed(f: Dictionary, action: String, seconds: float) -> float:
	var stats: Dictionary = R.HEROES[f.hero]
	# Compensate for tiny errors after adding DT repeatedly and serializing floats.
	var ticks := seconds * R.HZ + 0.00001
	match action:
		# A longer dodge from several buttons holds the last dodge frame.
		"dash": return minf(ticks / R.DASH, 0.999) if f.get("action") == "dash" else ticks / R.DASH
		"shoot": return ticks / stats.shot
		"melee": return ticks / stats.melee
		"ult": return ticks / stats.ult
		"death": return seconds / 0.73
	return seconds


# Array layout: frame rectangle in the atlas followed by its pivot at the soles.
static func _pose(f: Dictionary, action: String, t: float, left: bool) -> Array:
	var id: String = f.hero
	var clips: Dictionary = Art.CLIPS[id]
	var key := action
	var frame := 0
	match action:
		"idle":
			frame = int(t * 5.0) % clips.idle.size()
		"run":
			key = "walk" if id != "storm" or absf(f.vel.x) < 200.0 else "running"
			# Use the authored speed. Multiplying elapsed time by the instantaneous
			# velocity would skip and reverse frames on every change of direction.
			var stride: float = R.HEROES[id].run / 172.0
			frame = int(t * stride * clips[key].size()) % clips[key].size()
		"jump", "fall":
			if clips.has("fall"):
				frame = mini(clips[key].size() - 1, int(t * 17.0))
			else:
				key = "jump"
				var count: int = clips.jump.size()
				frame = mini(count - 2, int(t * 16.0)) if action == "jump" else count - 1
		"crouch":
			frame = mini(clips.crouch.size() - 1, int(t * 16.0))
		"ledge":
			key = "jump"
			frame = 0
		"aim":
			frame = mini(clips.aim.size() - 1, int(t * 28.0))
			if id == "storm" and t > 0.23:
				frame = 4 + int(t * 18.0) % 3
		"shoot":
			frame = int(t * clips.shoot.size())
		"melee", "dash", "death":
			frame = int(t * clips[key].size())
		"ult":
			# Match each wind-up to the exact impact tick in the shared combat rules.
			var stats: Dictionary = R.HEROES[id]
			var split: float = float(stats.impact) / stats.ult
			var impact: int = IMPACT_FRAME[id]
			if t < split:
				frame = int(t / split * impact)
			else:
				frame = impact + int((t - split) / (1.0 - split) * (clips.ult.size() - impact))
		_:
			key = "idle"
	if key in ["aim", "shoot"]:
		var aim: Vector2 = f.get("aim", Vector2.RIGHT)
		key += ELEVATION[2 + roundi(atan2(aim.y, absf(aim.x)) / (PI * .25))]
	if left and clips.has(key + "_left"):
		key += "_left"
	var seq: Array = clips[key]
	return seq[clampi(frame, 0, seq.size() - 1)]


func _fighter(f: Dictionary) -> void:
	var age: float = f.anim
	if _final_since >= 0.0:
		age += _clock - _final_since
	var action: String = f.action if f.alive else "death"
	# Fallen archers fade in four flat steps.
	var alpha := 1.0 if f.alive else ceilf((1.0 - smoothstep(0.72, 1.1, age)) * 4.0) / 4.0
	if f.alive and f.get("mirror", false):
		alpha *= clampf(f.get("cloak_alpha", 0.20), 0.15, 1.0)
	elif f.alive and f.get("invisible", false):
		alpha *= 0.20
	if alpha <= 0.0:
		return
	var t := _elapsed(f, action, age)
	if action in ["melee", "dash", "shoot", "ult"] and t >= 1.0:
		action = "idle"
		t = age
	var id: String = f.hero
	var left: bool = f.facing < 0
	if action == "dash" and absf(f.vel.x) > 0.01:
		left = f.vel.x < 0
	elif action in ["aim", "shoot", "melee", "ult"] and absf(f.aim.x) > 0.01:
		left = f.aim.x < 0
	var wall := wall_slide(f, _state.get("platforms", []))
	var frame := _pose(f, action, t, left)
	if wall != 0:
		var clips: Dictionary = Art.CLIPS[id]
		var key := "jump_left" if wall < 0 and clips.has("jump_left") else "jump"
		frame = clips[key][0]
		left = wall < 0
	var flip: bool = left and not Art.CLIPS[id].has("idle_left")
	# Crouch poses are baked at the low height. Other actions under a low ceiling
	# drop whole rows instead of resampling, so the pixels stay square.
	var squash := 1.0
	if action != "crouch" and f.half.y < R.HALF.y and frame[5] > 0:
		squash = maxf(1.0, roundf(frame[5] * f.half.y / R.HALF.y)) / frame[5]
	var slot: Color = SLOTS[f.id]
	var team_id: int = f.get("team", -1)
	if team_id == 0:
		slot = Color("5ec4ff")
	elif team_id == 1:
		slot = Color("ff7466")
	var accent: Color = ACCENTS[id]
	var tex: Texture2D = COSTUMES[id][f.id] if id in COSTUMES else TEXTURES[id]
	var fade := Color(1, 1, 1, alpha)
	# Archers wear only the 1 px dark edge baked into their sheets, the same for every
	# player and hero, including new ones. The rim mask stays off: a second edge made
	# the outline 2 px thick. Costumes and tags distinguish the participants.
	var rim := Color.TRANSPARENT
	var wall_shift := Vector2(wall * 2.0 * _texel, 0.0)
	if action == "ult" and id == "nyx" and f.has("ult_point"):
		var split: float = float(R.HEROES.nyx.impact) / float(R.HEROES.nyx.ult)
		if t >= split and t < 0.72:
			var ghost_alpha: float = ceilf((1.0 - (t - split) / (0.72 - split)) * 3.0) / 3.0 * 0.65
			var ghost_frame: Array = Art.CLIPS.nyx["ult_left" if left else "ult"][0]
			for ghost_feet: Vector2 in _wraps(f.ult_point + Vector2(0, f.half.y)):
				_sprite(tex, ghost_frame, _snap(ghost_feet), flip, squash,
						Color(accent, ghost_alpha), Color(0.75, 0.56, 1.0, ghost_alpha * 0.75))
	for feet: Vector2 in _wraps(f.pos + Vector2(0, f.half.y)):
		var at := _snap(feet) + wall_shift
		# Mizu and Storm dash frames already include their motion trails.
		if action == "ult":
			_aura(at, f, t, accent)
		if f.alive and f.get("wings", false):
			ArsenalArt.draw_wings(self, feet, f.half, f.facing, f.grounded, _clock, alpha)
		_sprite(tex, frame, at, flip, squash, rim, fade)
		if f.alive and f.get("big_head", false):
			var head_at := _snap(feet - Vector2(0, f.half.y * 1.95))
			_ring(head_at, 9, Color(slot, alpha * 0.9))
			_dot(head_at, 6, Color("ffd783", alpha * 0.8))
		if f.alive and team_id >= 0:
			_dot(_snap(feet + Vector2(0, 3.0)), 4, slot)
		if f.alive and f.invuln > 0.0 and _state.phase == "countdown":
			# The effects layer animates these rings once the match starts.
			var pulse := 0.42 + 0.12 * sin(_clock * 15.0)
			var radius := roundi((f.half.y + 9.0) / _texel)
			_ring(_snap(feet - Vector2(0, f.half.y)), radius, Color(slot, snappedf(pulse, 0.1)))


## Non-zero (-1 left, 1 right) when the archer is pressing against a solid wall
## during a controlled descent, distinguishing wall-slide from free fall.
static func wall_slide(f: Dictionary, platforms: Array) -> int:
	if not f.get("alive", false) or f.get("grounded", true) or f.get("action", "") != "fall":
		return 0
	var vy: float = f.get("vel", Vector2.ZERO).y
	if vy <= 1.0 or vy > 156.0:
		return 0
	var side: int = 1 if f.get("facing", 1) >= 0 else -1
	var pos: Vector2 = f.pos
	var half: Vector2 = f.half
	var probe := Rect2(pos + Vector2(side * (half.x + 1.5) - 1.5, -half.y + 8.0), Vector2(3.0, maxf(8.0, half.y * 2.0 - 16.0)))
	for r: Rect2 in platforms:
		# Ignore thin one-way ledges and check actual vertical wall faces.
		if r.size.y >= 40.0 and r.intersects(probe):
			return side
	return 0


# Reads how this canvas maps to device pixels, so every texel covers whole pixels:
# one in the arena, two in the menus and the nearest whole number when scaled.
func _measure() -> void:
	_device = get_viewport().get_final_transform() * get_global_transform_with_canvas()
	var zoom := _device.get_scale().x
	_texel = maxf(1.0, roundf(PixelScreen.UNIT * zoom)) / zoom


# Rounds a point to the device pixel grid of this canvas.
func _snap(point: Vector2) -> Vector2:
	return _device.affine_inverse() * (_device * point).round()


func _sprite(tex: Texture2D, frame: Array, at: Vector2, flip: bool, squash: float,
		rim: Color, tint: Color) -> void:
	var density := tex.get_width() / ATLAS_WIDTH
	var src := Rect2(frame[0] * density, frame[1] * density, frame[2] * density, frame[3] * density)
	var dest := Rect2(-frame[4], -frame[5], frame[2], frame[3])
	draw_set_transform(at, 0.0, Vector2(-_texel if flip else _texel, _texel * squash))
	if rim.a > 0.0:
		var mask := src
		mask.position.y += tex.get_height() * 0.5
		draw_texture_rect_region(tex, dest, mask, rim)
	if tint.a > 0.0:
		draw_texture_rect_region(tex, dest, src, tint)
	draw_set_transform(Vector2.ZERO)


# Rows of texels around `at`: x = first column, y = row, z = length.
func _cells(at: Vector2, rows: Array, color: Color) -> void:
	for row: Vector3i in rows:
		draw_rect(Rect2(at + Vector2(row.x, row.y) * _texel, Vector2(row.z, 1) * _texel), color)


func _dot(at: Vector2, size: int, color: Color) -> void:
	draw_rect(Rect2(at - Vector2.ONE * floorf(size * 0.5) * _texel, Vector2.ONE * size * _texel), color)


# A crisp 2-texel circle without antialiasing (matches effects.gd spawn rings).
func _ring(center: Vector2, radius: int, color: Color) -> void:
	var points := {}
	for x in range(-radius, radius + 1):
		var y := roundi(sqrt(float(radius * radius - x * x)))
		for p: Vector2i in [Vector2i(x, y), Vector2i(x, -y), Vector2i(y, x), Vector2i(-y, x)]:
			points[p] = true
	for p: Vector2i in points:
		_dot(center + Vector2(p) * _texel, 2, color)


func _aura(at: Vector2, f: Dictionary, t: float, accent: Color) -> void:
	var center := at - Vector2(0, f.half.y)
	var intensity := sin(PI * t)
	# Five sparks orbit the archer, each with trailing pixels instead of an arc.
	for n in 5:
		var a := t * TAU + n * TAU / 5.0
		var reach := 30.0 + intensity * 8.0
		for k in 4:
			var point := center + Vector2.from_angle(a - k * 0.16) * reach
			var size := 3 if k == 0 and intensity > 0.5 else (2 if k <= 1 else 1)
			var alpha := 0.85 if k == 0 else intensity * (0.6 - k * 0.14)
			_dot(_snap(point), size, Color(accent, snappedf(alpha, 0.2)))


func _echo(e: Dictionary) -> void:
	var left: bool = e.aim.x < 0
	var age: float = e.age
	var ready: bool = e.delay <= 0.0
	var ratio := clampf((age - R.ECHO_DELAY * R.DT) / (R.ECHO_TRAVEL * R.DT), 0.0, 1.0)
	var clips: Dictionary = Art.CLIPS.mizu
	var frames: Array = clips["ult_left" if left else "ult"] if ready else clips["idle_left" if left else "idle"]
	var frame: Array = frames[1 if ratio < 0.5 else 2] if ready else frames[0]
	# The echo brightens in steps while it waits, then holds.
	var wait: float = 1.0 - e.delay / (R.ECHO_DELAY * R.DT)
	var opacity: float = 0.80 if ready else 0.36 + 0.28 * floorf(wait * 3.0) / 3.0
	for feet: Vector2 in _wraps(e.pos + Vector2(0, R.HALF.y)):
		_sprite(TEXTURES.mizu, frame, _snap(feet), false, 1.0, Color(ECHO, opacity),
				Color(0.14, 0.85, 1.0, 0.58))
