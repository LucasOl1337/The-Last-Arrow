extends Node2D

## Side-view character renderer. The simulation owns positions, ages and interactions.
## Each hero is HD pixel art baked by tools/cast_px.py at Art.DENSITY (2x = 1920x1080):
## one sprite texel is one device pixel of PixelScreen.OUTPUT (2x integer in 4K).
## A sheet holds the colors above a matching 1 px rim mask.
const Art = preload("res://art/cast_px/atlas.gd")
const DevMode = preload("res://dev/dev_mode.gd")
const R = preload("res://sim/rules.gd")
const Maps = preload("res://sim/maps.gd")
const PixelScreen = preload("res://render/pixel_screen.gd")
const TEXTURES := {
	"mizu": preload("res://art/cast_px/mizu.png"),
	"storm": preload("res://art/cast_px/storm.png"),
}
const IMPACT_FRAME := {"mizu": 1, "storm": 3, "knight": 2}
const ELEVATION := ["_up", "_high", "", "_low", "_down"]
## Heroes drawn with one dodge clip per heading (tools/cast_dash.py) pick it from
## where the dodge goes, in steps of 45 degrees from straight up to straight down,
## and are never turned. The four poses start at these shares of a DASH-tick
## dodge (2, 6, 8 and 4 frames at 60 fps); a longer one holds the last pose.
const DASH_HEADINGS := ["dash_up", "dash_diag_up", "dash", "dash_diag_down", "dash_down"]
const DASH_POSES := [0.1, 0.4, 0.8]
const SLOTS := [Color("72dbff"), Color("ff8169"), Color("b5ed7c"), Color("e7a7ff")]
const ACCENTS := {
	"mizu": Color("84baff"), "storm": Color("65ecff"), "knight": Color("ff5566"),
}
const ECHO := Color("75f5ff")
const MARGIN := 160.0
const SHADE := Color(0.02, 0.04, 0.07)
## A dodge leaves a short trail of fading copies of the archer's own frame: one
## every TRAIL_EVERY seconds, each fading out over TRAIL_LIFE from TRAIL_ALPHA.
const TRAIL_EVERY := 0.03
const TRAIL_LIFE := 0.10
const TRAIL_ALPHA := 0.35
## Above all it leaves pixel motes in the player's colour, tinted by the hero, where
## it passed: SPARK_DENSITY motes per arena unit at full dodge speed, fewer as the
## dodge slows, so the trail shows the burst and the fade. They stay in place,
## drift a little and blink out after SPARK_LIFE seconds. A dodge also sprays
## SPARK_PUFF motes backward at its launch and pops SPARK_POP in a ring when it is
## cut short by a cancel or a dash jump. None of it depends on the hero's frames.
const SPARK_DENSITY := 0.34
const SPARK_LIFE := Vector2(0.35, 0.6)
const SPARK_PUFF := 16
const SPARK_POP := 10
const SPARK_HERO_TINT := 0.3

var _state: Dictionary = {}
var _clock := 0.0
var _final_since := -1.0
# Canvas transform to device pixels and the local length of one sprite texel.
var _device := Transform2D.IDENTITY
var _texel := PixelScreen.UNIT
# Fighter id -> recent dodge copies: feet, frame, flip, angle, pivot height, time.
var _trails := {}
# Pixel motes: position, velocity, birth, life, size in texels and colour.
var _sparks: Array = []
# Fighter id -> the dodge being drawn: last body centre, direction, start time.
var _dodges := {}
# Fighter id -> heading of the dodge being drawn, read at its start, and its age.
var _headings := {}
var _rng := RandomNumberGenerator.new()
## Isolated Modo Dev options (used only when rendering the Cavaleiro Negro prototype).
var dev_opts: Dictionary = {}


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func reset() -> void:
	_state = {}
	_clock = 0.0
	_final_since = -1.0
	_trails = {}
	_sparks = []
	_dodges = {}
	_headings = {}
	_rng.seed = 7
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
	for f: Dictionary in _state.fighters:
		_track_dodge(f)
	_draw_sparks()
	_draw_trails()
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
	var half := roundi(12.0 + weight * 6.0)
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


func _clips_for(id: String) -> Dictionary:
	if id == "knight":
		return DevMode.knight_clips(dev_opts)
	return Art.CLIPS[id]


func _texture_for(id: String) -> Texture2D:
	if id == "knight":
		return DevMode.knight_texture(dev_opts)
	return TEXTURES[id]


# Array layout: frame rectangle in the atlas followed by its pivot at the soles.
static func _pose(f: Dictionary, action: String, t: float, left: bool, custom_clips: Dictionary = {},
		heading := Vector2.ZERO) -> Array:
	var id: String = f.hero
	var clips: Dictionary = custom_clips if not custom_clips.is_empty() else Art.CLIPS[id]
	var key := action
	var frame := 0
	var berserk: bool = id == "knight" and f.get("berserk", 0.0) > 0.0
	if berserk and action in ["idle", "run", "melee", "ult", "jump", "fall"]:
		if action == "melee":
			key = "ult_melee"
			frame = int(t * clips[key].size())
		elif action == "run":
			key = "ult_walk"
			var stride_b: float = R.HEROES[id].run * R.BERSERK_SPEED / 172.0
			frame = int(t * stride_b * clips[key].size()) % clips[key].size()
		else:
			key = "ult_idle"
			frame = int(t * 7.0) % clips[key].size()
		var bseq: Array = clips[key]
		return bseq[clampi(frame, 0, bseq.size() - 1)]
	match action:
		"idle":
			frame = int(t * 5.0) % clips.idle.size()
		"run":
			key = "walk" if id in ["mizu", "knight"] or (id == "storm" and absf(f.vel.x) < 200.0) else "running"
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
			var count: int = clips.crouch.size()
			if count >= 3 and t >= 0.08:
				frame = 1 + (int((t - 0.08) * 3.0) % (count - 1))
			else:
				frame = mini(count - 1, int(t * 16.0))
		"wall":
			if clips.has("wall"):
				frame = int(t * 6.0) % clips.wall.size()
			else:
				key = "jump"
				frame = 0
		"aim":
			frame = mini(clips.aim.size() - 1, int(t * 28.0))
			if id == "storm" and t > 0.23:
				frame = 4 + int(t * 18.0) % 3
		"shoot":
			frame = int(t * clips.shoot.size())
		"dash":
			key = dash_clip(clips, f, heading)
			if clips.has("dash_up"):
				for start: float in DASH_POSES:
					frame += 1 if t >= start else 0
			else:
				frame = int(t * clips[key].size())
		"melee", "death":
			frame = int(t * clips[key].size())
		"ult":
			# Match each wind-up to the exact impact tick in the shared combat rules.
			var stats: Dictionary = R.HEROES[id]
			var split: float = float(stats.impact) / stats.ult
			var impact: int = IMPACT_FRAME[id]
			if id == "knight":
				key = "ult_idle"
				frame = int(t * clips[key].size())
			elif id == "mizu":
				# Clean blade-lunge poses; the Corte do Eco trail is drawn by effects.gd.
				key = "melee"
				var lunge_end: float = float(stats.impact + R.LUNGE) / stats.ult
				if t < split:
					frame = 0
				elif t < lunge_end:
					frame = 1 if t < split + (lunge_end - split) * 0.55 else 2
				else:
					frame = clips.melee.size() - 1
			elif t < split:
				frame = int(t / split * impact)
			else:
				frame = impact + int((t - split) / (1.0 - split) * (clips.ult.size() - impact))
		_:
			key = "idle"
	if key in ["aim", "shoot"]:
		var aim: Vector2 = f.get("aim", Vector2.RIGHT)
		var elev_key: String = key + ELEVATION[2 + roundi(atan2(aim.y, absf(aim.x)) / (PI * .25))]
		if clips.has(elev_key):
			key = elev_key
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
	if alpha <= 0.0:
		return
	var t := _elapsed(f, action, age)
	if action in ["melee", "dash", "shoot", "ult"] and t >= 1.0:
		action = "idle"
		t = age
	var id: String = f.hero
	var left: bool = f.facing < 0
	var heading := _dash_heading(f, action)
	if action == "dash" and absf(heading.x) > 0.01:
		left = heading.x < 0
	elif action in ["aim", "shoot", "melee", "ult"] and absf(f.aim.x) > 0.01:
		left = f.aim.x < 0
	var wall := wall_contact(f, action, _state.get("platforms", []))
	if wall != 0:
		action = "wall"
		left = wall > 0
	var clips := _clips_for(id)
	var frame := _pose(f, action, t, left, clips, heading)
	var flip: bool = left and not clips.has("idle_left")
	# Crouch poses are authored at low height with natural proportions — never squash vertically.
	var squash := 1.0
	var slot: Color = SLOTS[f.id]
	var accent: Color = ACCENTS[id]
	var tex: Texture2D = _texture_for(id)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if (id == "knight" and dev_opts.get("style", "pixel") == "25d") else CanvasItem.TEXTURE_FILTER_NEAREST
	var fade := Color(1, 1, 1, alpha)
	# A dodge turns the whole frame toward where it goes, so the motion drawn
	# behind the archer always trails along the path, up, down or diagonal.
	var angle := dash_angle(f, left) if action == "dash" and f.alive else 0.0
	if action == "dash" and f.alive:
		# Pinned under a ceiling or against a wall, keep the last heading.
		var trail: Array = _trails.get(f.id, [])
		if f.vel.length() < 1.0 and not trail.is_empty():
			angle = trail[-1].angle
		_remember(f, frame, flip, angle)
	# Archers wear only the 1 px dark edge baked into their sheets, the same for every
	# player and hero, including new ones. The rim mask stays off: a second edge made
	# the outline 2 px thick. Players are told apart by the HUD and name tags.
	var rim := Color.TRANSPARENT
	for feet: Vector2 in _wraps(f.pos + Vector2(0, f.half.y)):
		var at := _snap(feet)
		# Mizu and Storm dash frames already include their motion trails.
		if action == "ult" and id not in ["mizu", "knight"]:
			_aura(at, f, t, accent)
		_sprite(tex, frame, at, flip, squash, rim, fade, angle, f.half.y)
		if f.alive and id == "knight" and f.get("berserk", 0.0) > 0.0:
			var bpulse := 0.55 + 0.25 * sin(_clock * 18.0)
			var brad := roundi((f.half.y + 18.0) / _texel)
			if f.get("berserk_armor", 0) > 0:
				_ring(_snap(feet - Vector2(0, f.half.y)), brad, Color("ff3a4e", snappedf(bpulse, 0.1)))
				_ring(_snap(feet - Vector2(0, f.half.y)), brad - 1, Color("ffd0b0", snappedf(bpulse * 0.7, 0.1)))
			else:
				_ring(_snap(feet - Vector2(0, f.half.y)), brad - 2, Color("ff3a4e", snappedf(bpulse * 0.4, 0.1)))
		if f.alive and f.invuln > 0.0 and _state.phase == "countdown":
			# The effects layer animates these rings once the match starts.
			var pulse := 0.42 + 0.12 * sin(_clock * 15.0)
			var radius := roundi((f.half.y + 16.0) / _texel)
			_ring(_snap(feet - Vector2(0, f.half.y)), radius, Color(slot, snappedf(pulse, 0.1)))


## How far a dodging frame turns so its front points where the archer moves:
## zero sideways, a quarter turn straight up or down. Frames facing left point
## the other way to begin with. Heroes with a clip per heading are never turned;
## the turn is only the fallback for heroes without them.
static func dash_angle(f: Dictionary, left: bool) -> float:
	if Art.CLIPS.get(f.get("hero", ""), {}).has("dash_up"):
		return 0.0
	var v: Vector2 = f.get("vel", Vector2.ZERO)
	if v.length() < 1.0 or absf(v.y) < 1.0:
		return 0.0
	var angle := v.angle()
	if left:
		angle = wrapf(angle - PI, -PI, PI)
	return angle


## The dodge clip for a heading (or, without one, for the fighter's velocity).
## Heroes without directional clips use "dash" for every heading.
static func dash_clip(clips: Dictionary, f: Dictionary, heading := Vector2.ZERO) -> String:
	if not clips.has("dash_up"):
		return "dash"
	if heading.is_zero_approx():
		heading = dash_heading(f)
	return DASH_HEADINGS[2 + roundi(atan2(heading.y, absf(heading.x)) / (PI * .25))]


## Where a dodge goes: its velocity, or the held direction when it starts against
## a wall or the floor, or the way the archer faces.
static func dash_heading(f: Dictionary) -> Vector2:
	var v: Vector2 = f.get("vel", Vector2.ZERO)
	if v.length() >= 1.0:
		return v
	var aim: Vector2 = f.get("aim", Vector2.ZERO)
	if not aim.is_zero_approx():
		return aim
	return Vector2(f.get("facing", 1), 0)


## The heading of the dodge being drawn, read when it starts, so one stopped by a
## wall, the floor or a catch keeps its poses to the end. Zero when not dodging.
func _dash_heading(f: Dictionary, action: String) -> Vector2:
	if action != "dash" or not f.alive:
		_headings.erase(f.id)
		return Vector2.ZERO
	var seen: Dictionary = _headings.get(f.id, {})
	# A younger dodge than the one on record is a new one (or a rewound replay).
	if seen.is_empty() or f.anim < seen.age:
		seen = {"heading": dash_heading(f)}
	seen.age = f.anim
	_headings[f.id] = seen
	return seen.heading


func _remember(f: Dictionary, frame: Array, flip: bool, angle: float) -> void:
	var trail: Array = _trails.get(f.id, [])
	if not trail.is_empty() and _clock - trail[-1].time < TRAIL_EVERY:
		return
	trail.append({"feet": f.pos + Vector2(0, f.half.y), "frame": frame, "flip": flip,
			"angle": angle, "lift": f.half.y, "time": _clock, "hero": f.hero})
	_trails[f.id] = trail


## Fading copies behind dodging archers, oldest first, so the newest sits on top.
func _draw_trails() -> void:
	for id: int in _trails.keys():
		var trail: Array = _trails[id].filter(func(c: Dictionary) -> bool:
			return _clock >= c.time and _clock - c.time < TRAIL_LIFE)
		if trail.is_empty():
			_trails.erase(id)
			continue
		_trails[id] = trail
		# The copy taken this very frame sits under the archer; skip it.
		for c: Dictionary in trail:
			var age: float = _clock - c.time
			if age <= 0.0:
				continue
			var tone: Color = ACCENTS[c.hero].lerp(Color.WHITE, 0.35)
			tone.a = snappedf(TRAIL_ALPHA * (1.0 - age / TRAIL_LIFE), 0.05)
			for feet: Vector2 in _wraps(c.feet):
				_sprite(_texture_for(c.hero), c.frame, _snap(feet), c.flip, 1.0, Color.TRANSPARENT,
						tone, c.angle, c.lift)
	draw_set_transform(Vector2.ZERO)


## Colour of the motes a fighter leaves: the player's slot colour, tinted by the
## hero's own accent so two heroes of the same player still differ a little.
static func spark_color(f: Dictionary) -> Color:
	return SLOTS[f.id].lerp(ACCENTS.get(f.hero, Color.WHITE), SPARK_HERO_TINT).lightened(0.15)


## Starts, feeds and ends the motes of each fighter's dodge.
func _track_dodge(f: Dictionary) -> void:
	var dodging: bool = f.alive and f.action == "dash" and _state.get("phase") != "matchover"
	var centre: Vector2 = f.pos
	var tone := spark_color(f)
	var seen: Dictionary = _dodges.get(f.id, {})
	if not dodging:
		if not seen.is_empty():
			_dodges.erase(f.id)
			# Ended well before its time: a cancel or a dash jump cut it short.
			if f.alive and _clock - seen.start < R.DASH * R.DT - 0.05 and _clock >= seen.start:
				_pop(seen.last, tone)
		return
	var v: Vector2 = f.vel
	if seen.is_empty() or _clock < seen.start:
		var dir := v.normalized() if v.length() > 1.0 else Vector2(f.facing, 0)
		seen = {"last": centre, "dir": dir, "start": _clock}
		_puff(centre + Vector2(0, f.half.y * 0.6), dir, tone)
	var step := Maps.delta(seen.last, centre)
	if step.length() > 120.0:
		step = Vector2.ZERO
	var top: float = R.HEROES.get(f.hero, {}).get("dash", 1000.0) * R.DASH_BURST
	var pace := clampf(v.length() / top, 0.0, 1.0)
	var wanted := step.length() * SPARK_DENSITY * (0.35 + 0.65 * pace)
	var count := int(wanted) + (1 if _rng.randf() < wanted - floorf(wanted) else 0)
	var side := Vector2(-seen.dir.y, seen.dir.x)
	for i in count:
		var at: Vector2 = seen.last + step * _rng.randf() + side * _rng.randf_range(-12.0, 12.0) \
				+ Vector2(0, _rng.randf_range(-f.half.y * 0.6, f.half.y * 0.5))
		var drift: Vector2 = -seen.dir * _rng.randf_range(10.0, 45.0) + side * _rng.randf_range(-14.0, 14.0)
		_spark(at, drift, tone.lerp(Color.WHITE, 0.6) if _rng.randf() < 0.3 else tone,
				2 if _rng.randf() < 0.45 else 1)
	seen.last = centre
	if v.length() > 1.0:
		seen.dir = v.normalized()
	_dodges[f.id] = seen


func _spark(at: Vector2, velocity: Vector2, tone: Color, size: int, life := -1.0) -> void:
	if life < 0.0:
		life = _rng.randf_range(SPARK_LIFE.x, SPARK_LIFE.y)
	_sparks.append({"pos": Maps.wrap_pos(at), "vel": velocity, "born": _clock, "life": life,
			"size": size, "tone": tone})


## Motes sprayed backward at the launch, wider and quicker than the trail.
func _puff(at: Vector2, dir: Vector2, tone: Color) -> void:
	for i in SPARK_PUFF:
		var spray := (-dir).rotated(_rng.randf_range(-0.9, 0.9)) * _rng.randf_range(60.0, 170.0)
		_spark(at, spray, tone.lerp(Color.WHITE, 0.3) if i % 3 == 0 else tone, 2 if i % 4 == 0 else 1,
				_rng.randf_range(0.2, 0.35))


## A small ring of motes where a dodge was cut short.
func _pop(at: Vector2, tone: Color) -> void:
	for i in SPARK_POP:
		var out := Vector2.RIGHT.rotated(TAU * i / SPARK_POP + _rng.randf_range(-0.2, 0.2))
		_spark(at, out * _rng.randf_range(90.0, 140.0), tone.lerp(Color.WHITE, 0.55), 1,
				_rng.randf_range(0.18, 0.28))


## Motes slow down quickly, then blink out in their last third.
func _draw_sparks() -> void:
	_sparks = _sparks.filter(func(s: Dictionary) -> bool:
		return _clock >= s.born and _clock - s.born < s.life)
	for s: Dictionary in _sparks:
		var age: float = _clock - s.born
		if age > s.life * 0.66 and int(age * 24.0) % 2 == 1:
			continue
		var at: Vector2 = s.pos + s.vel * (1.0 - exp(-age * 7.0)) / 7.0
		for p: Vector2 in _wraps(at):
			_dot(_snap(p), s.size, s.tone)


## Authoritative wall-cling side (-1 left wall, 1 right wall, 0 none) when airborne
## and not locked into an attack or dodge. Reads `f.wall` from the simulation snapshot
## when available, falling back to a geometry probe for legacy snapshots.
static func wall_contact(f: Dictionary, action: String, platforms: Array) -> int:
	if not f.get("alive", false) or f.get("grounded", true):
		return 0
	if action not in ["jump", "fall"]:
		return 0
	var vy: float = f.get("vel", Vector2.ZERO).y
	if f.has("wall"):
		var w: int = int(f.get("wall", 0))
		return w if w != 0 and vy >= -40.0 else 0
	return wall_slide(f, platforms)


## Non-zero (-1 left, 1 right) when the archer is pressing against a solid wall
## during a controlled descent, distinguishing wall-slide from free fall.
static func wall_slide(f: Dictionary, platforms: Array) -> int:
	if not f.get("alive", false) or f.get("grounded", true) or f.get("action", "") not in ["jump", "fall"]:
		return 0
	var vy: float = f.get("vel", Vector2.ZERO).y
	if vy < -40.0 or vy > 220.0:
		return 0
	var first: int = 1 if f.get("facing", 1) >= 0 else -1
	var pos: Vector2 = f.pos
	var half: Vector2 = f.half
	for side: int in [first, -first]:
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


## Draws a frame with its soles at `at`. A non-zero `angle` turns it around the
## middle of the body, `lift` above the soles.
func _sprite(tex: Texture2D, frame: Array, at: Vector2, flip: bool, squash: float,
		rim: Color, tint: Color, angle := 0.0, lift := 0.0) -> void:
	var src := Rect2(frame[0], frame[1], frame[2], frame[3])
	var dest := Rect2(-frame[4], -frame[5], frame[2], frame[3])
	var px := _texel / float(Art.DENSITY)
	var scale := Vector2(-px if flip else px, px * squash)
	if is_zero_approx(angle):
		draw_set_transform(at, 0.0, scale)
	else:
		var pivot := at - Vector2(0, lift)
		draw_set_transform_matrix(Transform2D(angle, pivot) * Transform2D(0.0, at - pivot)
				* Transform2D(0.0, Vector2.ZERO).scaled(scale))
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
	var frames: Array = clips["melee_left" if left else "melee"] if ready else clips["idle_left" if left else "idle"]
	var frame: Array = frames[1 if ratio < 0.5 else 2] if ready else frames[0]
	# The echo brightens in steps while it waits, then holds.
	var wait: float = 1.0 - e.delay / (R.ECHO_DELAY * R.DT)
	var opacity: float = 0.80 if ready else 0.36 + 0.28 * floorf(wait * 3.0) / 3.0
	for feet: Vector2 in _wraps(e.pos + Vector2(0, R.HALF.y)):
		_sprite(TEXTURES.mizu, frame, _snap(feet), false, 1.0, Color(ECHO, opacity),
				Color(0.14, 0.85, 1.0, 0.58))
