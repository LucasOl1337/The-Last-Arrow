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
const IMPACT_FRAME := {"mizu": 1, "storm": 3, "knight": 2, "sol": 1, "itachi_astra": 0, "itachi_neon": 3, "itachi_opus": 3}
const ELEVATION := ["_up", "_high", "", "_low", "_down"]
## Heroes drawn with one dodge clip per heading (tools/cast_dash.py) pick it from
## where the dodge goes, in steps of 45 degrees from straight up to straight down,
## and are never turned. The four poses start at these shares of a DASH-tick
## dodge (2, 6, 8 and 4 frames at 60 fps); a longer one holds the last pose.
const DASH_HEADINGS := ["dash_up", "dash_diag_up", "dash", "dash_diag_down", "dash_down"]
const DASH_POSES := [0.1, 0.4, 0.8]
const SLOTS := [Color("72dbff"), Color("ff8169"), Color("b5ed7c"), Color("e7a7ff")]
const ACCENTS := {
	"itachi_astra": Color("ff5871"),
	"itachi_neon": Color("e63946"),
	"itachi_opus": Color("e0303c"),
	"mizu": Color("84baff"), "storm": Color("65ecff"), "knight": Color("ff5566"), "sol": Color("f2c94c"),
}
const ECHO := Color("75f5ff")
const MARGIN := 160.0
const SHADE := Color(0.02, 0.04, 0.07)
## A dodge leaves the "rastro leve" behind the body, in the hero's own colour
## (DASH_TINTS, one place for every hero):
## - GHOST_STEPS: flat silhouettes of the archer's frame at those simulation steps,
##   starting at GHOST_ALPHA and losing GHOST_FADE per 60 fps frame, left where they
##   were born.
## - MOTES: strong pixel squares emitted on each of the first 60 fps frames of the
##   dodge (one entry per frame), MOTE_WHITE_SHARE of them near white, the rest the
##   lightened hero colour, all with a 1-texel dark edge. They are born behind the
##   body, drift against the dodge, never fall and blink in their last MOTE_BLINK
##   frames. Sizes, spread and drift are in sprite texels, so they keep the same
##   proportion to the archer as in the approved preview.
## A dodge cut short by a cancel or a dash jump still pops SPARK_POP small motes.
const DASH_TINTS := {
	"itachi_astra": Color("210f27"),
	"itachi_neon": Color("c9182b"),
	"itachi_opus": Color("b3202e"),
	"mizu": Color("40c8c8"), "storm": Color("58b4ff"), "knight": Color("ff5566"), "sol": Color("f2c94c"),
}
## Itachi · Opus 5.5's dodge leaves a shadow clone and a flurry of black crow
## feathers with a crimson rim instead of light motes (Kawarimi dos corvos).
const CROW_GHOST := Color("16080e")
const CROW_GHOST_ALPHA := 0.55
const CROW_FEATHER := Color("120a12")
const CROW_RIM := Color("8c1424")
const CROW_EYE := Color("ff3a46")
const FPS := 60.0
const GHOST_STEPS := [8, 20]
const STORM_GHOST_STEPS := [4, 14, 24]
const GHOST_ALPHA := 0.3
const STORM_GHOST_ALPHA := 0.62
const GHOST_FADE := 0.04
const STORM_GHOST_FADE := 0.032
const GHOST_MIN := 0.05
const MOTES := [7, 7, 7, 7, 7, 5, 5, 5, 5, 5, 3, 3, 3, 3, 3]
const MOTE_SIZES := [3, 4, 4]
const MOTE_WHITE := Color8(240, 252, 255)
const MOTE_WHITE_SHARE := 0.4
const MOTE_LIFE := Vector2i(18, 36)
const MOTE_BLINK := 4
## Birth point: the body centre moved back by this share of the sprite's width
## (and of its height on the vertical axis), spread MOTE_ALONG texels along the
## dodge and MOTE_SIDE of the sprite's height across it.
const MOTE_BACK := 0.3
const MOTE_ALONG := 8.0
const MOTE_SIDE := 0.35
## Drift: this share of the archer's velocity backward, plus up to MOTE_JITTER
## texels per second on each axis.
const MOTE_DRAG := 0.08
const MOTE_JITTER := 15.0
## Arena units per sprite texel.
const TEXEL := PixelScreen.UNIT / Art.DENSITY
const SPARK_POP := 10

var _state: Dictionary = {}
var _clock := 0.0
var _final_since := -1.0
# Canvas transform to device pixels and the local length of one sprite texel.
var _device := Transform2D.IDENTITY
var _texel := PixelScreen.UNIT
# Each dodge silhouette keeps the atlas and tint of its source frame.
var _ghosts: Array = []
# Rastro leve motes: position, velocity, birth, life in frames, size in texels, colours.
var _motes: Array = []
# Small pixel motes of a cut-short dodge: position, velocity, birth, life, size, colour.
var _sparks: Array = []
# Fighter id -> the dodge being drawn: start time, last frame emitted, ghosts left,
# direction and heading.
var _sol_back_map := {}
var _dodges := {}
# Fighter id -> heading of the dodge being drawn, read at its start, and its age.
var _headings := {}
# Texture instance id -> white silhouette of the same atlas, built on first use.
var _flats := {}
var _rng := RandomNumberGenerator.new()
## Modo Dev picks belong to player slots, never to the simulated hero type.
var dev_opts: Dictionary = {}
var _airborne := {}
var _landed := {}


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func reset() -> void:
	_state = {}
	_clock = 0.0
	_final_since = -1.0
	_ghosts = []
	_motes = []
	_sparks = []
	_dodges = {}
	_headings = {}
	_airborne.clear()
	_landed.clear()
	_rng.seed = 7
	queue_redraw()


func present(state: Dictionary, clock: float) -> void:
	if not dev_opts.is_empty():
		for f: Dictionary in state.fighters:
			if f.hero not in ["knight", "itachi_astra", "itachi_neon"]:
				continue
			if f.alive and f.grounded and _airborne.get(f.id, false) and f.action == "idle":
				_landed[f.id] = clock
			elif not f.alive or not f.grounded or f.action != "idle":
				_landed.erase(f.id)
			_airborne[f.id] = f.alive and not f.grounded and f.action in ["fall", "dash"]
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
	var looks: Array = []
	for f: Dictionary in _state.fighters:
		var look := _look(f)
		looks.append(look)
		_track_dodge(f, look)
	# The rastro leve stays behind every archer.
	_draw_ghosts()
	_draw_motes()
	_draw_sparks()
	for alive: bool in [false, true]:
		for i in _state.fighters.size():
			var f: Dictionary = _state.fighters[i]
			if f.alive == alive and not looks[i].is_empty():
				_fighter(f, looks[i])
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


static func _clips_for(id: String, opts: Dictionary) -> Dictionary:
	if id == "knight":
		return DevMode.knight_clips(opts)
	if id == "sol":
		return DevMode.sol_clips()
	if id == "itachi_astra":
		return DevMode.ITACHI_ASTRA.CLIPS
	if id == "itachi_neon":
		return DevMode.itachi_neon_clips()
	if id == "itachi_opus":
		return DevMode.itachi_opus_clips()
	return Art.CLIPS.get(id, {})


static func _texture_for(id: String, action: String, opts: Dictionary) -> Texture2D:
	if id == "knight":
		return DevMode.knight_texture(opts, action)
	if id == "sol":
		return DevMode.sol_texture()
	if id == "itachi_astra":
		return DevMode.itachi_astra_texture()
	if id == "itachi_neon":
		return DevMode.itachi_neon_texture()
	if id == "itachi_opus":
		return DevMode.itachi_opus_texture()
	return TEXTURES[id]


## Seconds per cycle, shared by the arena and the side-by-side viewer.
static func knight_duration(clip: String) -> float:
	var stats: Dictionary = R.HEROES.knight
	match clip:
		"walk": return 180.0 / stats.run
		"ult_walk": return 180.0 / (stats.run * R.BERSERK_SPEED)
		"idle", "wall": return 1.0 / .56
		"ult_idle", "ult_wall": return 1.0 / .85
		"jump", "fall", "ult_jump", "ult_fall": return .26
		"dash", "ult_dash", "air_dash", "ult_air_dash": return R.DASH * R.DT
		"melee", "ult_melee", "air_melee", "ult_air_melee": return stats.melee * R.DT
		"shoot": return stats.shot * R.DT
		_: return .12 # Landing, crouching and raising the bow.


# Array layout: frame rectangle in the atlas followed by its pivot at the soles.
static func _pose(f: Dictionary, action: String, t: float, left: bool, custom_clips: Dictionary = {},
		heading := Vector2.ZERO) -> Array:
	var id: String = f.hero
	var clips: Dictionary = custom_clips if not custom_clips.is_empty() else _clips_for(id, {})
	if id == "itachi_astra":
		var clip := "walk" if action == "run" else action
		if action in ["aim", "shoot"]:
			var aim: Vector2 = f.get("aim", Vector2.RIGHT)
			clip += ELEVATION[2 + roundi(atan2(aim.y, absf(aim.x)) / (PI * .25))]
		elif not f.get("grounded", true) and clips.has("air_" + clip):
			clip = "air_" + clip
		var poses: Array = clips[clip]
		var phase := t
		match action:
			# The support foot travels 15 texels per cel, or 100 arena units per cycle.
			"run": phase = fposmod(t * R.HEROES.itachi_astra.run / 100.0, 1.0)
			"idle", "wall": phase = fposmod(t, 1.0)
			"aim": phase = fposmod(t * 1.65, 1.0)
			"jump", "fall": phase = t / .30
			"land", "crouch": phase = t / .12
		return poses[clampi(int(phase * poses.size()), 0, poses.size()-1)]
	var key := action
	var frame := 0
	var berserk: bool = id == "knight" and f.get("berserk", 0.0) > 0.0
	if id == "knight":
		key = {"run":"walk", "ult":"idle"}.get(action, action)
		if not f.get("grounded", true) and clips.has("air_" + key):
			key = "air_" + key
		if berserk and clips.has("ult_" + key):
			key = "ult_" + key
		elif action in ["aim", "shoot"]:
			var dir: Vector2 = f.get("aim", Vector2.RIGHT)
			key += ELEVATION[2 + roundi(atan2(dir.y, absf(dir.x)) / (PI * .25))]
		var frames: Array = clips[key]
		# Match the stride to the painted contact interval, not the atlas length.
		var phase := t
		match action:
			"run", "idle", "wall": phase = fposmod(t / knight_duration(key), 1.0)
			"jump", "fall", "land", "crouch", "aim": phase = t / knight_duration(key)
		return frames[clampi(int(phase * frames.size()), 0, frames.size() - 1)]
	match action:
		"idle":
			frame = int(t * 5.0) % clips.idle.size()
		"run":
			key = "walk" if id in ["mizu", "sol", "itachi_neon", "itachi_opus"] or (id == "storm" and absf(f.vel.x) < 200.0) else "running"
			# Use the authored speed. Multiplying elapsed time by the instantaneous
			# velocity would skip and reverse frames on every change of direction.
			var stride: float = R.HEROES[id].run / 172.0
			frame = int(t * stride * clips[key].size()) % clips[key].size()
		"land":
			if clips.has("land"):
				frame = mini(clips.land.size() - 1, int(t * 28.0))
			else:
				key = "idle"
				frame = 0
		"jump", "fall":
			if clips.has("fall"):
				frame = mini(clips[key].size() - 1, int(t * 17.0))
			else:
				key = "jump"
				var count: int = clips.jump.size()
				frame = mini(count - 2, int(t * 16.0)) if action == "jump" else count - 1
		"crouch":
			if absf(f.get("vel", Vector2.ZERO).x) > 12.0 and clips.has("crouch_walk"):
				key = "crouch_walk"
				var crouch_stride: float = (R.HEROES[id].run * 0.38) / 86.0
				frame = int(t * crouch_stride * clips[key].size()) % clips[key].size()
			else:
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
			var aim_key := "aim"
			var aim_dir: Vector2 = f.get("aim", Vector2.RIGHT)
			var elev: String = aim_key + ELEVATION[2 + roundi(atan2(aim_dir.y, absf(aim_dir.x)) / (PI * .25))]
			if clips.has(elev):
				aim_key = elev
			var acount: int = clips[aim_key].size()
			if id == "itachi_neon" and acount >= 4 and t >= 0.14:
				# Keep full-draw poise alive between frames 2 and 3 while holding aim.
				frame = 2 + (int((t - 0.14) * 5.0) % 2)
			elif id == "itachi_opus" and int(t * 22.0) >= acount:
				# Held kunai keeps breathing between the last two draw poses.
				frame = acount - 2 + int(t * 4.0) % 2
			else:
				frame = mini(acount - 1, int(t * 22.0))
		"shoot":
			var shoot_key := "shoot"
			var shoot_dir: Vector2 = f.get("aim", Vector2.RIGHT)
			var selev: String = shoot_key + ELEVATION[2 + roundi(atan2(shoot_dir.y, absf(shoot_dir.x)) / (PI * .25))]
			if clips.has(selev):
				shoot_key = selev
			frame = int(t * clips[shoot_key].size())
		"dash":
			if not f.get("grounded", true) and clips.has("air_dash"):
				key = "air_dash"
				frame = int(t * clips[key].size())
			else:
				key = dash_clip(clips, f, heading)
				if clips.has("dash_up"):
					for start: float in DASH_POSES:
						frame += 1 if t >= start else 0
				else:
					frame = int(t * clips[key].size())
		"melee", "death":
			if action == "melee" and not f.get("grounded", true) and clips.has("air_melee"):
				key = "air_melee"
			frame = int(t * clips[key].size())
		"ult":
			if not clips.has("ult"):
				key = "aim" if clips.has("aim") else "idle"
				frame = mini(clips[key].size() - 1, int(t * clips[key].size()))
			else:
				# Match each wind-up to the exact impact tick in the shared combat rules.
				var stats: Dictionary = R.HEROES[id]
				var split: float = float(stats.impact) / stats.ult
				var impact: int = IMPACT_FRAME[id]
				if id == "mizu":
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


## What a fighter shows this frame: frame, flip, turn and fade. Empty once gone.
func _look(f: Dictionary) -> Dictionary:
	var age: float = f.anim
	if _final_since >= 0.0:
		age += _clock - _final_since
	var action: String = f.action if f.alive else "death"
	# Fallen archers fade in four flat steps.
	var alpha := 1.0 if f.alive else ceilf((1.0 - smoothstep(0.72, 1.1, age)) * 4.0) / 4.0
	if alpha <= 0.0:
		return {}
	var t := _elapsed(f, action, age)
	if action in ["melee", "dash", "shoot", "ult"] and t >= 1.0:
		action = "idle"
		t = age
	var id: String = f.hero
	if id == "knight" and not f.grounded and action in ["idle", "crouch"]:
		action = "jump" if f.vel.y < 0 else "fall"
		t = maxf(.07, age) # skip the launch anticipation after stepping off a ledge
	var left: bool = f.facing < 0
	var heading := _dash_heading(f, action)
	if action == "dash" and absf(heading.x) > 0.01:
		left = heading.x < 0
	elif action in ["aim", "shoot", "melee", "ult"] and absf(f.aim.x) > 0.01:
		left = f.aim.x < 0
	var wall := wall_contact(f, action, _state.get("platforms", []))
	if wall != 0:
		action = "wall"
		# Unlike the official sprites the warden's hands face right in the source.
		left = (wall < 0) if id in ["knight", "itachi_astra"] else (wall > 0)
	if id in ["knight", "itachi_astra", "itachi_neon"] and action == "idle" and _landed.has(f.id):
		var age_landed: float = _clock - _landed[f.id]
		var land_dur := knight_duration("land") if id in ["knight", "itachi_astra"] else 0.14
		if age_landed >= 0 and age_landed < land_dur:
			action = "land"
			t = age_landed
	var opts := DevMode.for_slot(dev_opts, f.id)
	var clips := _clips_for(id, opts)
	var roof := 0.0
	if id in ["knight", "itachi_astra"] and f.alive:
		roof = _clearance(f, _state.get("platforms", []))
		if roof > 0 and action == "crouch":
			t = knight_duration("crouch") # never stand back up during the transition
	var frame := _pose(f, action, t, left, clips, heading)
	if roof > 0 and roof <= 51.0 and clips.has("slide") and action in ["crouch", "dash", "fall"]:
		var low: Array = clips.ult_slide if f.get("berserk", 0.0) > 0 and clips.has("ult_slide") else clips.slide
		frame = low[int(age * 17.0) % low.size()]
	var flip: bool = left and not clips.has("idle_left")
	# A dodge turns the whole frame toward where it goes, so the motion drawn
	# behind the archer always trails along the path, up, down or diagonal.
	var angle := dash_angle(f, left, clips) if action == "dash" and f.alive else 0.0
	if action == "dash" and f.alive and f.vel.length() < 1.0:
		# Pinned under a ceiling or against a wall, keep the last heading.
		angle = _dodges.get(f.id, {}).get("angle", angle)
	if roof > 0 and roof <= 51.0:
		angle = 0.0
	var density := DevMode.knight_density(opts, action) if id == "knight" else 0.0
	if id == "itachi_astra":
		density = DevMode.ITACHI_ASTRA.DENSITY
	# Only fit art under a physical lintel. Crouching in the open keeps its own proportions.
	var fit := minf(1.0, (roof - 1) * density / (PixelScreen.UNIT * maxf(1, frame[5]))) if roof > 0 else 1.0
	if id == "itachi_astra" and action in ["aim", "shoot"]:
		fit = 1.0 # Never size a fighter by a raised blade.
	return {"action": action, "t": t, "frame": frame, "flip": flip, "angle": angle, "alpha": alpha,
			"opts": opts, "texture": _texture_for(id, action, opts), "density": density, "fit": fit}


## Only the solid lintel directly over the body constrains the silhouette.
## Measure from the soles, not the changing height of the collision box.
static func _clearance(f: Dictionary, platforms: Array) -> float:
	var feet: Vector2 = f.pos + Vector2.DOWN * f.half.y
	var limit := 122.0
	for r: Rect2 in platforms:
		if r.size.y < 40.0:
			continue
		var d := Maps.delta(Vector2(r.get_center().x, r.end.y), feet)
		if absf(d.x) < r.size.x * .5 + f.half.x - .5 and d.y >= f.half.y * 2 - 1 and d.y < limit:
			limit = d.y
	return limit if limit < 122.0 else 0.0


func _fighter(f: Dictionary, look: Dictionary) -> void:
	var action: String = look.action
	var t: float = look.t
	var frame: Array = look.frame
	var flip: bool = look.flip
	var angle: float = look.angle
	var id: String = f.hero
	var slot: Color = SLOTS[f.id]
	var accent: Color = ACCENTS[id]
	# Filtering belongs to the canvas item, not the last fighter drawn on it.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if not dev_opts.is_empty() else CanvasItem.TEXTURE_FILTER_NEAREST
	var fade := Color(1, 1, 1, look.alpha)
	if f.alive and f.get("genjutsu", 0.0) > 0.0:
		# Caught in Tsukuyomi: the body turns to the red-and-black of the illusion.
		fade = Color(1.0, 0.32, 0.36, look.alpha) if floori(_clock * 10.0) % 4 else Color(0.55, 0.1, 0.14, look.alpha)
	# Archers wear only the 1 px dark edge baked into their sheets, the same for every
	# player and hero, including new ones. The rim mask stays off: a second edge made
	# the outline 2 px thick. Players are told apart by the HUD and name tags.
	var rim := Color.TRANSPARENT
	for feet: Vector2 in _wraps(f.pos + Vector2(0, f.half.y)):
		var at := _snap(feet)
		# Storm's dodge carries crackling electric-wind wake streaks behind the silhouette.
		if action == "dash" and id == "storm" and f.alive:
			_storm_dash_wake(at, f, t)
		elif action == "dash" and id == "itachi_neon" and f.alive:
			_itachi_neon_dash_crows(at, f, t)
		elif action == "dash" and id == "itachi_opus" and f.alive:
			_crow_dash_wake(at, f, t)
		if action == "ult" and id not in ["mizu", "knight", "sol", "itachi_astra", "itachi_neon", "itachi_opus"]:
			_aura(at, f, t, accent)
		if id == "sol" and f.alive and float(f.get("sol_wings", 0.0)) > 0.0:
			_sol_winged_fighter(f, look, at, fade, rim)
		else:
			_sprite(look.texture, frame, at, flip, look.fit, rim, fade, angle, f.half.y, look.density)
		if f.alive and id == "knight" and f.get("berserk", 0.0) > 0.0:
			var bpulse := 0.55 + 0.25 * sin(_clock * 18.0)
			# Keep the visor and plated arm clear. The segmented ward falls away
			# when an arrow consumes the charge; the mantle lasts through fury.
			if f.get("berserk_armor", 0) > 0:
				var center := _snap(feet - Vector2(0, f.half.y + 11.0))
				var outer := Color("ff6040", bpulse)
				var inner := Color("ffdb98", bpulse)
				for side in [0.0, PI]:
					draw_arc(center, 57, side - .66, side + .66, 18, outer, 3.0, true)
					draw_arc(center, 54, side - .58, side + .58, 18, inner, 1.5, true)
		if f.alive and f.invuln > 0.0 and _state.phase == "countdown":
			# The effects layer animates these rings once the match starts.
			var pulse := 0.42 + 0.12 * sin(_clock * 15.0)
			var radius := roundi((f.half.y + 16.0) / _texel)
			_ring(_snap(feet - Vector2(0, f.half.y)), radius, Color(slot, snappedf(pulse, 0.1)))


func _sol_back_for(frame: Array) -> Vector2:
	if _sol_back_map.is_empty():
		var clips: Dictionary = DevMode.SOL_CLIPS
		var backs: Dictionary = DevMode.SOL_WINGS.BACK
		for k: String in clips:
			if not backs.has(k):
				continue
			var seq: Array = clips[k]
			var bseq: Array = backs[k]
			for i in mini(seq.size(), bseq.size()):
				var fr: Array = seq[i]
				_sol_back_map["%d,%d,%d,%d" % [fr[0], fr[1], fr[2], fr[3]]] = bseq[i]
	var fkey := "%d,%d,%d,%d" % [frame[0], frame[1], frame[2], frame[3]]
	if _sol_back_map.has(fkey):
		return _sol_back_map[fkey]
	return Vector2(frame[2] * 0.42, frame[3] * 0.34)


## Sol · Asas do Eclipse (#17 Luz Solar Pura, 115%): asas atrás do corpo,
## modo planar G2 (Envergadura em V + corpo calmo) e dash aéreo curto/longo,
## sem linhas ou anéis extras em volta do personagem.
func _sol_winged_fighter(f: Dictionary, look: Dictionary, at: Vector2, fade: Color, rim: Color) -> void:
	var action: String = look.action
	var flip: bool = look.flip
	var body_tex: Texture2D = look.texture
	var body_frame: Array = look.frame
	var back: Vector2 = _sol_back_for(body_frame)
	var wings_left: float = float(f.get("sol_wings", 0.0))
	var flap_left: float = float(f.get("sol_flap", 0.0))
	var gliding: bool = f.get("sol_glide", false) and action in ["jump", "fall"]
	var diving: bool = f.get("sol_dive", false) and action in ["jump", "fall"]
	var glide_t: float = float(f.get("sol_glide_time", 0.0))
	var body_rot: float = look.angle
	var bob_y := 0.0
	var wpose := "glide_a"
	var wrot := 0.0
	var wshift := Vector2.ZERO
	var wscale := Vector2.ONE
	if gliding:
		var gclips: Array = DevMode.SOL_WINGS.GLIDE_CLIPS
		var gbacks: Array = DevMode.SOL_WINGS.GLIDE_BACK
		var gi := int(_clock * 7.0) % gclips.size()
		body_tex = DevMode.sol_glide_texture()
		body_frame = gclips[gi]
		back = gbacks[gi]
		var open_t := clampf(glide_t / 0.14, 0.0, 1.0)
		var phase := glide_t * 3.1
		wpose = "flap" if glide_t < 0.08 else ("glide_b" if sin(phase) < 0.0 else "glide_v")
		wrot = -0.13 + sin(phase) * 0.032 - (1.0 - open_t) * 0.08
		wscale = Vector2(0.95 + open_t * 0.12 + sin(phase) * 0.02, 0.94 + open_t * 0.08 - sin(phase) * 0.015)
		bob_y = sin(phase) * 1.4
		body_rot = (-1.0 if flip else 1.0) * clampf(f.vel.x / 460.0, -1.0, 1.0) * 0.055
	elif action == "dash":
		var is_long := int(f.get("dash_buttons", 1)) >= 2
		wpose = "dash_long" if is_long else "dash_short"
		var ddir: Vector2 = _headings.get(f.id, {}).get("heading", dash_heading(f))
		if ddir.length_squared() > 0.01:
			wrot = clampf(atan2(ddir.y, maxf(0.15, absf(ddir.x))), -1.25, 1.25) * 0.72
		wshift = Vector2(-5.0 if is_long else -3.0, 0.0)
	elif flap_left > 0.11:
		wpose = "flap"
	elif flap_left > 0.0:
		wpose = "up"
	elif f.get("grounded", true) or action == "wall":
		wpose = "folded"
	elif diving:
		wpose = "dive"
	elif f.vel.y < -90.0:
		wpose = "up"
	else:
		wpose = "glide_a"
	var wtex := DevMode.sol_wing_texture(wpose)
	var px := _texel / float(Art.DENSITY)
	var sx := -1.0 if flip else 1.0
	var feet_at := at + Vector2(0.0, bob_y * px)
	var wing_pos := feet_at + Vector2((back.x - float(body_frame[4]) + wshift.x) * sx * px,
			(back.y - float(body_frame[5]) + wshift.y) * px)
	var wing_alpha := 1.0
	if wings_left < 0.9:
		wing_alpha = 0.35 if sin(wings_left * 36.0) > 0.0 else 0.92
	if wtex != null:
		draw_set_transform(wing_pos, sx * wrot + body_rot, Vector2(sx * px * wscale.x, px * wscale.y))
		draw_texture_rect(wtex, Rect2(-DevMode.SOL_WINGS.WING_ANCHOR, DevMode.SOL_WINGS.WING_SIZE),
				false, Color(fade.r, fade.g, fade.b, fade.a * wing_alpha))
		draw_set_transform(Vector2.ZERO)
	_sprite(body_tex, body_frame, feet_at, flip, look.fit, rim, fade, body_rot, f.half.y, look.density)


## How far a dodging frame turns so its front points where the archer moves:
## zero sideways, a quarter turn straight up or down. Frames facing left point
## the other way to begin with. Heroes with a clip per heading are never turned;
## the turn is only the fallback for heroes without them.
static func dash_angle(f: Dictionary, left: bool, custom_clips: Dictionary = {}) -> float:
	var clips: Dictionary = custom_clips if not custom_clips.is_empty() else _clips_for(f.get("hero", ""), {})
	if clips.has("dash_up"):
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


## The hero's own colour for the rastro leve. New heroes add one entry to DASH_TINTS;
## until then they fall back to their accent.
static func dash_tint(hero: String, _opts := {}) -> Color:
	return DASH_TINTS.get(hero, ACCENTS.get(hero, Color.WHITE))


## The lightened hero colour of most motes: each channel halfway to white.
static func dash_light(hero: String, opts := {}) -> Color:
	var c := dash_tint(hero, opts)
	return Color8(mini(255, c.r8 / 2 + 128), mini(255, c.g8 / 2 + 128), mini(255, c.b8 / 2 + 128))


## The dark edge around each mote: the hero colour at a quarter.
static func dash_edge(hero: String, opts := {}) -> Color:
	var c := dash_tint(hero, opts)
	return Color8(c.r8 / 4, c.g8 / 4, c.b8 / 4)


## Starts, feeds and ends the rastro leve of each fighter's dodge. Everything is
## keyed to the dodge's own age, so the same dodge leaves the same trail at any
## frame rate: a mote batch per 60 fps frame and a silhouette at each GHOST_STEPS.
func _track_dodge(f: Dictionary, look: Dictionary) -> void:
	var dodging: bool = f.alive and f.action == "dash" and _state.get("phase") != "matchover" \
			and not look.is_empty() and look.action == "dash"
	var seen: Dictionary = _dodges.get(f.id, {})
	if not dodging:
		if not seen.is_empty():
			_dodges.erase(f.id)
			# Ended well before its time: a cancel or a dash jump cut it short.
			if f.alive and _clock - seen.start < R.DASH * R.DT - 0.05 and _clock >= seen.start:
				_pop(seen.centre, seen.light)
		return
	var age: float = f.anim
	var start := _clock - age
	var v: Vector2 = f.vel
	# A younger dodge than the one on record is a new one (or a rewound replay).
	if seen.is_empty() or _clock < seen.start or age < seen.age - 0.001:
		seen = {"start": start, "frame": -1, "ghosts": 0, "angle": look.angle,
				"dir": v.normalized() if v.length() > 1.0 else Vector2(f.facing, 0)}
	seen.age = age
	if v.length() > 1.0:
		seen.dir = v.normalized()
	seen.angle = look.angle
	var size := _body(f, look.opts)
	seen.light = dash_light(f.hero, look.opts)
	var edge := dash_edge(f.hero, look.opts)
	var centre: Vector2 = f.pos + Vector2(0, f.half.y - size.y * 0.5).rotated(look.angle)
	seen.centre = centre
	var steps := age * R.HZ + 0.001
	var ghost_marks: Array = STORM_GHOST_STEPS if f.hero in ["storm", "itachi_neon"] else GHOST_STEPS
	while seen.ghosts < ghost_marks.size() and steps >= ghost_marks[seen.ghosts]:
		_ghosts.append({"feet": f.pos + Vector2(0, f.half.y), "frame": look.frame, "flip": look.flip,
				"angle": look.angle, "lift": f.half.y, "hero": f.hero, "fit": look.fit,
				"texture": look.texture, "density": look.density,
				"tint": CROW_GHOST if f.hero == "itachi_opus" else dash_tint(f.hero, look.opts),
				"born": _clock - (age - ghost_marks[seen.ghosts] * R.DT)})
		seen.ghosts += 1
	var now := mini(int(age * FPS + 0.001), MOTES.size() - 1)
	var mote_mult := 1.65 if f.hero == "storm" else (0.40 if f.hero == "itachi_neon" else 1.0)
	for k in range(seen.frame + 1, now + 1):
		# Frames missed by a slow display are emitted where the archer was then.
		var back := (now - k) / FPS
		var born := _clock - maxf(age - k / FPS, 0.0)
		if f.hero == "itachi_astra":
			for j in 2:
				var side: Vector2 = seen.dir.orthogonal() * (1 - j * 2)
				_motes.append({"pos": centre - v * back + side * sin(k * 4.2) * 20,
						"vel": side * (35 + 60 * sin(k * 1.3)) - v * .05,
						"life": 27, "size": 1, "born": born, "plume": k * 2 + j})
		else:
			_emit(centre - v * back, v, seen.dir, size, born, roundi(MOTES[k] * mote_mult), seen.light, edge, f.hero)
	seen.frame = maxi(seen.frame, now)
	_dodges[f.id] = seen


## Size in arena units of the hero's standing frame, the body the trail sits behind.
## The dodge frames are wider only because of the motion drawn into them.
static func _body(f: Dictionary, opts: Dictionary) -> Vector2:
	var stand: Array = _clips_for(f.hero, opts).idle[0]
	return Vector2(stand[2], stand[3]) * TEXEL


## A batch of motes behind the body, against the motion.
func _emit(centre: Vector2, v: Vector2, dir: Vector2, size: Vector2, born: float,
		count: int, light: Color, edge: Color, hero := "") -> void:
	# The larger axis of the motion counts whole, as in the approved preview, so a
	# diagonal moves the birth point back on both axes.
	var lead := maxf(absf(dir.x), absf(dir.y))
	var away := dir / lead if lead > 0.0 else Vector2.ZERO
	var origin := centre - Vector2(away.x * size.x, away.y * size.y) * MOTE_BACK
	var side := dir.orthogonal()
	for i in count:
		var at := origin + dir * _rng.randf_range(-MOTE_ALONG, MOTE_ALONG) * TEXEL \
				+ side * _rng.randf_range(-MOTE_SIDE, MOTE_SIDE) * size.y
		var drift := -v * MOTE_DRAG + Vector2(_rng.randf_range(-MOTE_JITTER, MOTE_JITTER),
				_rng.randf_range(-MOTE_JITTER, MOTE_JITTER)) * TEXEL
		var life := _rng.randi_range(MOTE_LIFE.x, MOTE_LIFE.y)
		if hero == "itachi_neon":
			var crimson := _rng.randf() < 0.25
			_motes.append({"pos": Maps.wrap_pos(at), "vel": drift + Vector2(0.0, _rng.randf_range(-14.0, 22.0)),
					"born": born, "life": maxi(12, life - 4),
					"size": 2 if crimson else _rng.randi_range(2, 3),
					"tone": Color("e63946") if crimson else Color("2b2438"),
					"edge": Color("09060d"), "feather": not crimson,
					"tilt": _rng.randi_range(-1, 1)})
			continue
		if hero == "itachi_opus":
			# Crow feathers drift down slowly and tumble, dark with a crimson rim.
			drift.y = absf(drift.y) * 0.5 + 18.0 * TEXEL
			_motes.append({"pos": Maps.wrap_pos(at), "vel": drift, "born": born, "life": life + 10,
					"size": 3, "tone": CROW_FEATHER, "edge": CROW_RIM, "opus_feather": _rng.randi() % 4})
			continue
		var white := _rng.randf() < MOTE_WHITE_SHARE
		_motes.append({"pos": Maps.wrap_pos(at), "vel": drift, "born": born, "life": life,
				"size": MOTE_SIZES[_rng.randi() % MOTE_SIZES.size()],
				"tone": MOTE_WHITE if white else light, "edge": edge})


## Flat silhouettes in the hero colour, fading in steps of one 60 fps frame.
func _draw_ghosts() -> void:
	_ghosts = _ghosts.filter(func(g: Dictionary) -> bool:
		return _clock >= g.born and _ghost_alpha(g) > GHOST_MIN)
	for g: Dictionary in _ghosts:
		var tone := Color(g.tint, _ghost_alpha(g))
		var tex := _flat(g.texture)
		for feet: Vector2 in _wraps(g.feet):
			_sprite(tex, g.frame, _snap(feet), g.flip, g.fit, Color.TRANSPARENT, tone, g.angle, g.lift, g.density)
	draw_set_transform(Vector2.ZERO)


func _ghost_alpha(g: Dictionary) -> float:
	var start_a := STORM_GHOST_ALPHA if g.hero == "storm" else (0.48 if g.hero == "itachi_neon" else (CROW_GHOST_ALPHA if g.hero == "itachi_opus" else GHOST_ALPHA))
	var fade_a := STORM_GHOST_FADE if g.hero in ["storm", "itachi_neon"] else GHOST_FADE
	return start_a - fade_a * floorf((_clock - g.born) * FPS + 0.001)


## Crow Shunshin dash VFX for Itachi · Neon: 3 crisp pixel-art black crow silhouettes
## flapping out behind his cloak with restrained obsidian/crimson feather drift.
func _itachi_neon_dash_crows(at: Vector2, f: Dictionary, t: float) -> void:
	var dir: Vector2 = _headings.get(f.id, {}).get("heading", dash_heading(f))
	if dir.length_squared() < 0.01:
		dir = Vector2(f.get("facing", 1), 0)
	dir = dir.normalized()
	var side := dir.orthogonal()
	var center := at - Vector2(0, f.half.y)
	var fade := clampf(1.0 - t * 0.72, 0.25, 1.0)
	var ink := Color("0a070f", 0.96 * fade)
	var plume := Color("2b243a", 0.94 * fade)
	var red := Color("e63946", 0.92 * fade)
	var flap := floori(_clock * 22.0) % 2
	for i in 3:
		var lag := 18.0 + float(i) * 26.0 + t * 24.0
		var spread := (float(i - 1) * 20.0) + sin(_clock * 14.0 + float(i) * 2.1) * 6.0
		var cp := _snap(center - dir * lag + side * spread)
		var w_up := -3 if ((flap + i) % 2 == 0) else 2
		var w_tip := w_up + (-2 if w_up < 0 else 2)
		# Crisp pixel-art crow silhouette: swept head/body + arched flapping wings + crimson eye glint.
		_cells(cp, [
			Vector3i(-2, -1, 5), Vector3i(-3, 0, 7), Vector3i(-1, 1, 4),
			Vector3i(-7, w_up, 5), Vector3i(-9, w_tip, 3),
			Vector3i(3, w_up, 5), Vector3i(6, w_tip, 3),
		], ink)
		_cells(cp, [Vector3i(-1, 0, 3), Vector3i(-6, w_up, 3), Vector3i(4, w_up, 3)], plume)
		_cells(cp, [Vector3i(2 if dir.x >= 0.0 else -2, -1, 1)], red)
	# Light trailing feathers without cluttering the 3 crow silhouettes.
	for j in 3:
		var back := 14.0 + float(j) * 24.0 + t * 18.0
		var off := sin(float(j) * 2.7 + _clock * 9.0) * 20.0
		var fp := _snap(center - dir * back + side * off)
		_cells(fp, [Vector3i(-1, 0, 3), Vector3i(1, 1, 2)], ink)
		_cells(fp, [Vector3i(0, 0, 2)], red if j == 1 else plume)


## Vivid electric-wind streak & lightning filaments trailing behind Storm Dragon's dodge.
func _storm_dash_wake(at: Vector2, f: Dictionary, t: float) -> void:
	var dir: Vector2 = _headings.get(f.id, {}).get("heading", dash_heading(f))
	if dir.length_squared() < 0.01:
		dir = Vector2(f.get("facing", 1), 0)
	dir = dir.normalized()
	var side := dir.orthogonal()
	var center := at - Vector2(0, f.half.y)
	var fade := clampf(1.0 - t * 0.85, 0.15, 1.0)
	var tail := (34.0 + (1.0 - t) * 54.0)
	var edge := Color("0b1836", 0.85 * fade)
	var cyan := Color("4ae4ff", 0.95 * fade)
	var core := Color("ebfcff", 0.95 * fade)
	var phase := floori(_clock * 30.0) + int(f.id) * 19
	for lane in [-1, 0, 1]:
		var off: float = float(lane) * 15.0
		var p0 := center - dir * 10.0 + side * off
		var len_k := tail * (1.0 if lane == 0 else 0.78)
		var pts := PackedVector2Array([p0])
		for s in range(1, 5):
			var frac := float(s) / 4.0
			var jitter := sin(float(phase + s * 7 + lane * 13) * 2.13) * (7.5 if lane == 0 else 5.5) * (1.0 - frac * 0.3)
			pts.append(p0 - dir * (len_k * frac) + side * jitter)
		draw_polyline(pts, edge, 6.0 if lane == 0 else 4.0, false)
		draw_polyline(pts, cyan, 3.2 if lane == 0 else 2.2, false)
		if lane == 0:
			draw_polyline(pts, core, 1.4, false)


## Motes drift in a straight line and blink, one frame on and one off, at the end.
func _draw_motes() -> void:
	_motes = _motes.filter(func(m: Dictionary) -> bool:
		return _clock >= m.born and m.life - _mote_frame(m) - 1 > 0)
	var texel := _texel / Art.DENSITY
	for m: Dictionary in _motes:
		var left: int = m.life - _mote_frame(m) - 1
		if left <= MOTE_BLINK and left % 2 == 1:
			continue
		var at: Vector2 = m.pos + m.vel * (_clock - m.born + 1.0 / FPS)
		var side: float = m.size * texel
		for p: Vector2 in _wraps(at):
			if m.has("plume"):
				var fade := minf(1.0, left / 12.0)
				draw_set_transform(_snap(p), m.plume * 2.4 + left * .13)
				draw_colored_polygon(PackedVector2Array([Vector2(-12, 1), Vector2(-3, -4), Vector2(7,-3),
						Vector2(10,0), Vector2(2,4), Vector2(-1,2), Vector2(-1,4)]), Color("100e20", fade))
				draw_line(Vector2(-10,1), Vector2(6,-1), Color("eb3251", fade), 1.4)
				draw_set_transform(Vector2.ZERO)
				continue
			var corner := _snap(p)
			if m.has("opus_feather"):
				_opus_feather(corner, texel, (m.opus_feather + _mote_frame(m) / 6) % 4, m.tone, m.edge)
				continue
			if m.get("feather", false):
				var tilt: int = int(m.get("tilt", 0))
				var step := maxf(texel, side * 0.55)
				draw_rect(Rect2(corner, Vector2(step * 2.0, texel)), m.edge)
				draw_rect(Rect2(corner + Vector2(step, float(tilt) * texel), Vector2(step * 2.0, texel)), m.tone)
				draw_rect(Rect2(corner + Vector2(step * 2.2, float(tilt * 2) * texel), Vector2(step, texel)), m.edge)
			else:
				draw_rect(Rect2(corner - Vector2.ONE * texel, Vector2.ONE * (side + 2.0 * texel)), m.edge)
				draw_rect(Rect2(corner, Vector2.ONE * side), m.tone)


func _mote_frame(m: Dictionary) -> int:
	return int((_clock - m.born) * FPS + 0.001)


## A pixel crow feather (2x6 texels with a 1-texel rim), in one of four tumbling turns.
func _opus_feather(at: Vector2, texel: float, turn: int, tone: Color, rim: Color) -> void:
	var cells: Array = [[[0, 0], [0, 1], [1, 1], [0, 2], [1, 2], [1, 3], [1, 4], [2, 5]],
			[[0, 0], [1, 0], [1, 1], [2, 1], [3, 1], [3, 2], [4, 2], [5, 3]],
			[[2, 0], [2, 1], [1, 1], [1, 2], [0, 2], [0, 3], [0, 4], [0, 5]],
			[[5, 0], [4, 0], [4, 1], [3, 1], [2, 1], [2, 2], [1, 2], [0, 3]]][turn]
	for c: Array in cells:
		draw_rect(Rect2(at + Vector2(c[0] - 1, c[1] - 1) * texel, Vector2.ONE * 3.0 * texel), rim)
	for c: Array in cells:
		draw_rect(Rect2(at + Vector2(c[0], c[1]) * texel, Vector2.ONE * texel), tone)


## Itachi · Opus 5.5's dodge: a dark shadow streak with a crimson edge and crows
## bursting off the body, drawn behind the silhouette in whole sprite texels.
func _crow_dash_wake(at: Vector2, f: Dictionary, t: float) -> void:
	var dir: Vector2 = _headings.get(f.id, {}).get("heading", dash_heading(f))
	if dir.length_squared() < 0.01:
		dir = Vector2(f.get("facing", 1), 0)
	dir = dir.normalized()
	var side := dir.orthogonal()
	var center := at - Vector2(0, f.half.y)
	var fade := clampf(1.0 - t, 0.0, 1.0)
	var tail := 30.0 + (1.0 - t) * 70.0
	var tx := _texel
	for lane in [-1, 0, 1]:
		var off := float(lane) * 14.0
		var a := center - dir * 12.0 + side * off
		var b := a - dir * tail * (1.0 if lane == 0 else 0.7)
		var steps := int(a.distance_to(b) / (tx * 3.0))
		for s in steps:
			var p := _snap(a.lerp(b, float(s) / maxf(1.0, steps)))
			var w := (3.0 if lane == 0 else 2.0) * tx
			draw_rect(Rect2(p - Vector2.ONE * w * 0.5, Vector2.ONE * w),
					Color(CROW_RIM, 0.75 * fade) if s % 3 == 0 else Color(CROW_GHOST, 0.85 * fade))
	# Three crows peel off the body and fly back, flapping every 4 frames.
	for i in 3:
		var phase := clampf(t * 1.4 - i * 0.12, 0.0, 1.0)
		if phase <= 0.0 or phase >= 1.0:
			continue
		var lift := Vector2(0, -26.0 - 22.0 * i) * phase
		var p := _snap(center - dir * (20.0 + 90.0 * phase) + side * (i - 1) * 18.0 + lift)
		_opus_crow(p, tx * 2.0, (floori(_clock * 15.0) + i) % 2 == 0, dir.x < 0)


## A 9x5 pixel crow (two wing frames) with a red eye, `s` device units per cell.
func _opus_crow(at: Vector2, s: float, up: bool, left: bool) -> void:
	var rows: Array = ["k.......k", "kk.....kk", ".kkk.kkk.", "..kkkkk..", "....k...."] if up \
			else [".........", "...kkkk..", ".kkkkkkk.", "kk.kkk.kk", "k...k...k"]
	var w: int = rows[0].length()
	for y in rows.size():
		for x in w:
			if rows[y][x] == "k":
				var cx := (w - 1 - x) if left else x
				draw_rect(Rect2(at + Vector2(cx - w * 0.5, y - 2) * s, Vector2.ONE * s), CROW_FEATHER)
	var eye := 5 if not left else w - 6
	draw_rect(Rect2(at + Vector2(eye - w * 0.5, (2 if up else 1) - 2) * s, Vector2.ONE * s), CROW_EYE)


## A white copy of an atlas with the same shapes, so a modulate paints a flat
## silhouette. Falls back to the atlas itself where its pixels cannot be read.
func _flat(tex: Texture2D) -> Texture2D:
	var key := tex.get_instance_id()
	if not _flats.has(key):
		var image := tex.get_image()
		if image == null or image.is_empty():
			_flats[key] = tex
			return tex
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGBA8)
		var white := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
		white.fill(Color.WHITE)
		var out := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
		out.blit_rect_mask(white, image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
		_flats[key] = ImageTexture.create_from_image(out)
	return _flats[key]


func _spark(at: Vector2, velocity: Vector2, tone: Color, size: int, life: float) -> void:
	_sparks.append({"pos": Maps.wrap_pos(at), "vel": velocity, "born": _clock, "life": life,
			"size": size, "tone": tone})


## A small ring of motes where a dodge was cut short.
func _pop(at: Vector2, tone: Color) -> void:
	for i in SPARK_POP:
		var out := Vector2.RIGHT.rotated(TAU * i / SPARK_POP + _rng.randf_range(-0.2, 0.2))
		_spark(at, out * _rng.randf_range(90.0, 140.0), tone, 1, _rng.randf_range(0.18, 0.28))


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
		rim: Color, tint: Color, angle := 0.0, lift := 0.0, density := 0.0) -> void:
	var src := Rect2(frame[0], frame[1], frame[2], frame[3])
	var dest := Rect2(-frame[4], -frame[5], frame[2], frame[3])
	var px := PixelScreen.UNIT / density if density > 0 else _texel / float(Art.DENSITY)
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
