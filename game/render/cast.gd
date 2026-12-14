extends Node2D

## Side-view character renderer. The simulation owns positions, ages and interactions.
## A single atlas per hero holds the authored colors above a matching outline mask.
const Art = preload("res://render/cast_atlas.gd")
const R = preload("res://sim/rules.gd")
const Maps = preload("res://sim/maps.gd")
const TEXTURES := {
	"mizu": preload("res://art/cast/mizu.png"),
	"storm": preload("res://art/cast/storm.png"),
	"kaze": preload("res://art/cast/kaze.png"),
	"akane": preload("res://art/cast/akane.png"),
	"tsuki": preload("res://art/cast/tsuki.png"),
}
const HEIGHTS := {"mizu": 79.0, "storm": 71.0, "kaze": 84.0, "akane": 83.0, "tsuki": 79.0}
const IMPACT_FRAME := {"mizu": 1, "storm": 3, "kaze": 3, "akane": 7, "tsuki": 8}
const ELEVATION := ["_up", "_high", "", "_low", "_down"]
const SLOTS := [Color("72dbff"), Color("ff8169"), Color("b5ed7c"), Color("e7a7ff")]
const ACCENTS := {
	"mizu": Color("84baff"), "storm": Color("65ecff"),
	"kaze": Color("ace493"), "akane": Color("ff8970"),
	"tsuki": Color("e5a6ff"),
}
const ECHO := Color("75f5ff")
const MARGIN := 160.0
const SPRITE_HEIGHT := 72.0

var _state: Dictionary = {}
var _clock := 0.0
var _final_since := -1.0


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
	var weight := 1.0 - height / 90.0
	for point: Vector2 in _wraps(soles + Vector2(0, height)):
		draw_set_transform(point, 0, Vector2(0.65 + weight * 0.35, 0.21))
		draw_circle(Vector2.ZERO, 25, Color(0.02, 0.04, 0.07, weight * 0.25), true, -1, true)
		draw_circle(Vector2.ZERO, 17, Color(0.01, 0.02, 0.05, weight * 0.57), true, -1, true)


static func _elapsed(f: Dictionary, action: String, seconds: float) -> float:
	var stats: Dictionary = R.HEROES[f.hero]
	# Compensate for tiny errors after adding DT repeatedly and serializing floats.
	var ticks := seconds * R.HZ + 0.00001
	match action:
		"dash": return ticks / R.DASH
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
			key = "walk" if id == "mizu" or (id == "storm" and absf(f.vel.x) < 200.0) else "running"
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
	if key in ["aim", "shoot"] or (key == "ult" and id == "tsuki"):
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
	var alpha := 1.0 if f.alive else 1.0 - smoothstep(0.72, 1.1, age)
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
	var frame := _pose(f, action, t, left)
	var scale_xy: Vector2 = Vector2.ONE * (SPRITE_HEIGHT / HEIGHTS[id])
	if left and not Art.CLIPS[id].has("idle_left"):
		scale_xy.x *= -1.0
	if action == "crouch":
		# The kneeling web poses already sit at half height. The original
		# anticipation frames need a shorter stance to fit the low collider.
		if id in ["mizu", "storm"]:
			scale_xy.y = f.half.y * 2.36 / (frame[3] - 4.0)
	elif f.half.y < R.HALF.y:
		scale_xy.y *= f.half.y / R.HALF.y
	elif action == "idle" and id in ["mizu", "storm"]:
		scale_xy.y *= 1.0 + sin(_clock * 3.6 + f.id * 1.7) * 0.011
	var slot: Color = SLOTS[f.id]
	var accent: Color = ACCENTS[id]
	var tex: Texture2D = TEXTURES[id]
	var fade := Color(1, 1, 1, alpha)
	var rim := Color(slot, 0.73 * alpha)
	var surge := action == "ult" or action == "dash"
	if surge:
		rim = Color(slot.lerp(accent, 0.46), 0.93)
	for feet: Vector2 in _wraps(f.pos + Vector2(0, f.half.y)):
		if surge:
			_aura(feet, action, f, t, tex, frame, scale_xy, accent)
		draw_set_transform(feet.round(), 0.0, scale_xy)
		_sprite(tex, frame, rim, fade)
		if f.alive and f.invuln > 0.0 and _state.phase == "countdown":
			# The effects layer animates these rings once the match starts.
			var pulse := 0.42 + 0.12 * sin(_clock * 15.0)
			draw_set_transform(feet - Vector2(0, f.half.y))
			draw_arc(Vector2.ZERO, f.half.y + 9.0, 0, TAU, 36, Color(slot, pulse), 1.6, true)


func _sprite(tex: Texture2D, frame: Array, rim: Color, tint: Color) -> void:
	var src := Rect2(frame[0], frame[1], frame[2], frame[3])
	var dest := Rect2(-frame[4], -frame[5], frame[2], frame[3])
	var mask := src
	mask.position.y += tex.get_height() * 0.5
	draw_texture_rect_region(tex, dest, mask, rim)
	if tint.a > 0.0:
		draw_texture_rect_region(tex, dest, src, tint)


func _aura(feet: Vector2, action: String, f: Dictionary, t: float, tex: Texture2D,
		frame: Array, scale_xy: Vector2, accent: Color) -> void:
	if action == "dash":
		# Original Mizu/Storm frames already include motion trails.
		if f.hero in ["kaze", "akane", "tsuki"]:
			for n in [2, 1]:
				var delta: Vector2 = f.vel * minf(0.023 * n, t * R.DASH * R.DT)
				draw_set_transform(feet - delta, 0.0, scale_xy)
				_sprite(tex, frame, Color(accent, (3.0 - n) * 0.11), Color.TRANSPARENT)
		return
	draw_set_transform(feet - Vector2(0, f.half.y))
	var intensity := sin(PI * t)
	for n in 5:
		var a := t * TAU + n * TAU / 5.0
		var center := Vector2.from_angle(a) * (30.0 + intensity * 8.0)
		draw_circle(center, 2.5 * intensity, Color(accent, 0.8), true, -1, true)
		draw_arc(Vector2.ZERO, center.length(), a - 0.5, a, 8, Color(accent, intensity * 0.65), 1.5, true)


func _echo(e: Dictionary) -> void:
	var left: bool = e.aim.x < 0
	var age: float = e.age
	var ready: bool = e.delay <= 0.0
	var ratio := clampf((age - R.ECHO_DELAY * R.DT) / (R.ECHO_TRAVEL * R.DT), 0.0, 1.0)
	var clips: Dictionary = Art.CLIPS.mizu
	var frames: Array = clips["ult_left" if left else "ult"] if ready else clips["idle_left" if left else "idle"]
	var frame: Array = frames[1 if ratio < 0.5 else 2] if ready else frames[0]
	var opacity: float = 0.80 if ready else 0.36 + 0.28 * (1.0 - e.delay / (R.ECHO_DELAY * R.DT))
	var scale_xy: Vector2 = Vector2.ONE * (SPRITE_HEIGHT / HEIGHTS.mizu)
	for feet: Vector2 in _wraps(e.pos + Vector2(0, R.HALF.y)):
		draw_set_transform(feet, 0.0, scale_xy)
		_sprite(TEXTURES.mizu, frame, Color(ECHO, opacity), Color(0.14, 0.85, 1.0, 0.58))
