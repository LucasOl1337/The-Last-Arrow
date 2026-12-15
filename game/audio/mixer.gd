extends Node

# Samples authored for the Unity characters. The shorter cues are synthesized
# once at boot, independently from the seeded random stream of the match.
const MUSIC := preload("res://audio/clips/music.mp3")
const CLIPS := {
	"mizu_shoot":preload("res://audio/clips/mizu_shoot.wav"),
	"mizu_dash":preload("res://audio/clips/mizu_dash.ogg"),
	"mizu_melee":preload("res://audio/clips/mizu_melee.wav"),
	"storm_shoot":preload("res://audio/clips/storm_shoot.ogg"),
	"storm_dash":preload("res://audio/clips/storm_dash.ogg"),
	"storm_melee":preload("res://audio/clips/storm_melee.ogg"),
	"storm_ult":preload("res://audio/clips/storm_ult.wav"),
}
# Start at a consistent peak. The original Mizu release peaks near −31 dBFS.
const GAIN := {"mizu_shoot": 19.0, "storm_shoot": -10.0, "mizu_melee": -11.0,
	"storm_melee": -14.0, "mizu_dash": -13.0, "storm_dash": -13.0, "storm_ult": -14.0, "curtain": -7.0}
const NOTES := {
	"navigate": [620, 850, .055, .03], "accept":[540, 1080, .15, .02],
	"jump":[206, 444, .09, .13], "boost":[245, 712, .18, .24],
	"catch":[875, 1760, .23, .13], "clash":[1760, 540, .21, .38],
	"impact":[533, 102, .15, .61], "pickup":[634, 1080, .115, .06],
	"kill":[176, 39, .36, .32], "chest_spawn":[840, 848, .55, .02],
	"chest_open":[460, 1390, .37, .08], "explosion":[123, 30, .58, .65],
	"echo":[1087, 470, .23, .24], "bolt":[2220, 850, .22, .23],
	"drill":[1120, 145, .24, .36], "shield":[660, 1320, .42, .02],
	"shield_break":[1810, 284, .28, .5], "mob_hit":[462, 156, .085, .34],
	"mob_down":[294, 65, .25, .21],
	"victory":[392, 784, .83, .05], "round":[440, 660, .51, .03],
	"count":[333, 352, .16, .06], "start":[530, 1060, .30, .12],
	"kaze":[1180, 304, .52, .38], "akane":[110, 592, .47, .18], "mizu":[220, 1240, .29, .15],
	"tsuki":[392, 1176, .30, .04], "thread":[1568, 784, .42, .11],
	# Cracked ice giving way: a bright snap falling into rubble.
	"crack":[1320, 180, .34, .72],
	# A low, noisy groan as the closing curtain appears.
	"curtain":[88, 36, 1.25, .55],
}
# Miniature scores rendered once, not one AudioStreamPlayer per partial.
# [onset, length, start Hz, end Hz, level, voice]. Rising calls foreshadow
# attacks; a falling answer in the same register marks a monster's death.
const CALLS := {
	"wisp_call": [[0, .080, 695, 950, .52, "glass"], [.083, .122, 1040, 1396, .53, "glass"]],
	"ram_call": [[0, .270, 102, 221, .72, "reed"], [.072, .210, 151, 332, .33, "reed"]],
	"seer_call": [[0, .304, 987, 742, .55, "glass"], [.074, .218, 622, 742, .45, "glass"]],
	"queen_call": [[0, .310, 195, 293, .65, "reed"], [.10, .26, 466, 441, .46, "glass"]],
	"queen_roar": [[0, .59, 110, 62, .75, "reed"], [.05, .48, 165, 89, .36, "reed"],
			[.21, .44, 293, 220, .31, "glass"]],
	"wisp_fall": [[0, .150, 1480, 535, .62, "glass"], [.060, .145, 784, 262, .39, "pluck"]],
	"ram_fall": [[0, .258, 233, 66, .75, "reed"], [.052, .140, 390, 113, .38, "pluck"]],
	"seer_fall": [[0, .195, 1140, 390, .64, "glass"], [.036, .244, 760, 260, .52, "glass"]],
	"queen_fall": [[0, .50, 329, 82, .71, "reed"], [.054, .32, 784, 294, .4, "glass"],
			[.155, .38, 523, 196, .38, "glass"]],
	"ally_fall": [[0, .245, 370, 330, .73, "pluck"], [.105, .435, 247, 196, .70, "reed"]],
	"defeat": [[0, .42, 294, 277, .61, "pluck"], [.16, .42, 220, 207, .60, "pluck"],
			[.32, .62, 147, 110, .70, "reed"]],
	# Leave room for the countdown pulse and resolve before its second beat.
	"wave_clear": [[.042, .167, 587, 587, .64, "pluck"], [.123, .18, 880, 880, .58, "pluck"],
			[.208, .232, 1175, 1175, .52, "glass"]],
	"seal": [[.03, .23, 294, 294, .65, "pluck"], [.115, .28, 440, 440, .61, "pluck"],
			[.20, .25, 587, 587, .67, "pluck"], [.36, .42, 740, 740, .53, "glass"],
			[.36, .47, 1175, 1175, .39, "glass"]],
}
const URGENCY := {"wisp": 1, "seer": 2, "ram": 3, "queen": 4}
# Minimum separation in 120 Hz simulation ticks. Several identical sounds
# in the same mixer block would sum in phase, even on distinct game ticks.
const SPACING := {"clash":8, "crack":10, "impact":5, "pickup":6, "explosion":8,
		"jump":4, "dash":4, "shoot":3, "melee":4, "echo":6, "thread":9, "ult":6, "catch":4,
		"shield_break":8, "mob_hit":5, "fall":6, "kill":10, "call":14}
const VOICES := 20
var _last_tick := -1
var _last_phase := ""
var _attacking := {}
var _allowed := {}
var _front := 0
var _campaign := false
var _music := AudioStreamPlayer.new()
var _pool: Array[AudioStreamPlayer] = []
var _cues := CLIPS.duplicate()
var _next := 0
var _sfx := 0.0
var _volume := 0.0
var _quiet := true
var _silent := false
var _limiter: AudioEffectLimiter


func _ready() -> void:
	add_child(_music)
	_silent = "--smoke" in OS.get_cmdline_user_args()
	if _silent:
		set_process(false)
		return
	_limiter = AudioEffectLimiter.new()
	_limiter.ceiling_db = -1.5
	_limiter.threshold_db = -1.5
	AudioServer.add_bus_effect(0, _limiter)
	for id in NOTES:
		_cues[id] = _note(NOTES[id])
	for id in CALLS:
		_cues[id] = _score(CALLS[id])
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_pool.append(player)
	_music.stream = MUSIC
	_music.volume_db = -80.0
	_music.play()


func _exit_tree() -> void:
	shutdown()
	if _limiter != null:
		for i in AudioServer.get_bus_effect_count(0):
			if AudioServer.get_bus_effect(0, i) == _limiter:
				AudioServer.remove_bus_effect(0, i)
				break


func shutdown() -> void:
	if _silent:
		return
	_silent = true
	set_process(false)
	_music.stop()
	_music.stream = null
	for voice in _pool:
		voice.stop()
		voice.stream = null


func apply(prefs: Dictionary) -> void:
	_sfx = 0.0 if prefs.muted else prefs.sfx * .1
	_volume = 0.0 if prefs.muted else prefs.music * .1
	if not _silent:
		_music.stream_paused = _volume == 0.0
	AudioServer.set_bus_mute(0, prefs.muted)


func set_quiet(quiet: bool) -> void:
	_quiet = quiet


func _process(dt: float) -> void:
	var target := linear_to_db(maxf(.0001, _volume * (.11 if _quiet else .24)))
	_music.volume_db = move_toward(_music.volume_db, target, dt * 74.0)


func _note(spec: Array) -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 22050
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var data := PackedByteArray()
	var samples := int(spec[2] * wave.mix_rate)
	data.resize(2 * samples)
	var oscillator := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 4307
	var low := 0.0
	for i in samples:
		var t := float(i) / samples
		oscillator += TAU * lerpf(spec[0], spec[1], sqrt(t)) / wave.mix_rate
		var env := minf(1.0, float(i) / 48) * pow(1.0 - t, 2.4)
		var tone := sin(oscillator) * .80 + sin(oscillator * 2.002) * .16
		low = lerpf(low, rng.randf_range(-1, 1), .55)
		data.encode_s16(i * 2, int(lerpf(tone, low, spec[3]) * env * 29320))
	wave.data = data
	return wave


func _score(parts: Array) -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 22050
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var mix := PackedFloat32Array()
	for part in parts:
		var offset := roundi(part[0] * wave.mix_rate)
		var length := roundi(part[1] * wave.mix_rate)
		if offset + length > mix.size():
			mix.resize(offset + length)
		var phase := 0.0
		var attack := 185.0 if part[5] == "reed" else 39.0
		for i in length:
			var t := float(i) / length
			phase += TAU * lerpf(part[2], part[3], t) / wave.mix_rate
			var tone := sin(phase)
			var env := minf(1.0, i / attack) * (1.0 - t)
			match part[5]:
				"glass": # Inharmonic partials die off before the fundamental.
					tone += env * (.40 * sin(phase * 2.71) + .17 * sin(phase * 4.13))
				"reed": # Odd harmonics and a slightly detuned beating double.
					tone += .38 * sin(phase * 3) + .19 * sin(phase * 5) + .39 * sin(phase * 1.043)
				"pluck":
					tone += env * (.52 * sin(phase * 2) + .31 * sin(phase * 3))
					env *= 1.0 - t
			mix[offset + i] += tone * env * part[4]
	var peak := .001
	for sample in mix:
		peak = maxf(peak, absf(sample))
	var data := PackedByteArray()
	data.resize(mix.size() * 2)
	for i in mix.size():
		data.encode_s16(i * 2, roundi(mix[i] * 27400.0 / peak))
	wave.data = data
	return wave


func play(id: String, pitch := 1.0, gain := 0.0) -> void:
	if _silent or _sfx <= .001 or not _cues.has(id):
		return
	# Keep four slots clear of the rotating combat pool, so debris and
	# power-ups cannot cut off an alert or a cadence before its last note.
	var player: AudioStreamPlayer
	if CALLS.has(id):
		player = _pool[VOICES - 4 + _front]
		_front = (_front + 1) % 4
	else:
		var slots := VOICES - 4 if _campaign else VOICES
		player = _pool[_next % slots]
		_next = (_next + 1) % slots
	player.stream = _cues[id]
	player.pitch_scale = pitch
	player.volume_db = GAIN.get(id, -15.0) + gain + linear_to_db(_sfx)
	player.play()


func _allow(kind: String, variant := "") -> bool:
	if not _campaign or not SPACING.has(kind):
		return true
	var key := kind + variant
	if _last_tick < _allowed.get(key, -1):
		return false
	_allowed[key] = _last_tick + SPACING[kind]
	return true


# Called on empty ticks too. Remember the onset, not every frame of a tell.
# Only the highest-priority new attacker sounds when several start in unison.
func _threats(state: Dictionary) -> void:
	var cue := ""
	var priority := 0
	for mob in state.monsters:
		var action: String = mob.get("state", "idle")
		if action != "windup" and action != "roar":
			_attacking.erase(mob.id)
			continue
		if _attacking.get(mob.id) == action:
			continue
		_attacking[mob.id] = action
		var rank: int = URGENCY.get(mob.kind, 0)
		if rank > priority:
			priority = rank
			cue = mob.kind + ("_roar" if action == "roar" else "_call")
	if cue and (_allow("call") or priority == URGENCY.queen):
		play(cue, 1.10 if state.get("hardcore", false) else 1.0, 0.0 if priority >= 3 else -2.5)


func _track_campaign(state: Dictionary) -> void:
	if state.tick < _last_tick: # Replay, rematch, or a new run.
		_last_phase = ""
		_allowed.clear()
		_attacking.clear()
	_last_tick = state.tick
	var phase: String = state.phase
	if phase != _last_phase:
		_attacking.clear()
		_allowed.clear()
		if phase == "countdown" and state.wave > 1:
			play("wave_clear", 1.0 if state.wave == 2 else 1.122, 1.0)
		elif phase == "roundover":
			play("seal", 1.0, 1.5)
		elif phase == "matchover":
			if state.cleared:
				play("seal", 1.335, 2.0)
			else:
				play("defeat", 1.0, 1.5)
		_last_phase = phase
	if phase == "playing":
		_threats(state)


func record(events: Array, state: Dictionary) -> void:
	if _silent:
		return
	_campaign = state.get("mode") == "campaign"
	if _campaign:
		_track_campaign(state)
	elif _last_tick >= 0:
		_last_tick = -1
		_last_phase = ""
		_attacking.clear()
		_allowed.clear()
	if events.is_empty() or _sfx <= .001:
		return
	# One response per multi-hit, preferring the most dangerous casualty.
	var fallen := ""
	var hit := false
	for e in events:
		if _campaign and state.phase != "playing" and e.type in ["round", "victory", "kill", "chest_spawn"]:
			continue # The cadence replaces the generic jingle and next chest.
		var actor: int = e.get("actor", -1)
		var hero: String = state.fighters[actor].hero if actor >= 0 and actor < state.fighters.size() else ""
		if _campaign:
			var variant := ""
			if e.type in ["pickup", "shoot", "explosion"]:
				variant = e.get("kind", "")
			elif e.type == "ult":
				variant = hero
			if not _allow(e.type, variant):
				continue
		match e.type:
			"mob_hit": hit = true
			"mob_down":
				if URGENCY.get(e.get("kind"), 0) > URGENCY.get(fallen, -1):
					fallen = e.get("kind", "mob")
			"chest_open", "pickup":
				if e.get("physical", false):
					play("chest_open", .86, -3)
				elif e.get("kind") == "shield":
					play("shield")
					play("shield", 1.5, -6)
				elif e.get("kind") == "drill":
					play(e.type, .77, -2)
				else:
					play(e.type, 1.0, -4.5 if e.type == "pickup" else 0.0)
			"dash", "shoot", "melee":
				var family := "storm" if hero in ["storm", "akane"] else "mizu"
				var pitch: float = {"kaze":1.15, "akane":.88, "tsuki":1.28}.get(hero, 1.0)
				play(family + "_" + e.type, pitch)
				if e.get("kind") in ["bolt", "drill"]:
					play(e.kind)
			"ult": play("storm_ult" if hero == "storm" else hero)
			"thread":
				play("thread")
				play("thread", .5, -3)
			"explosion":
				if e.kind != "storm":
					play("kaze" if e.kind == "kaze" else e.type, 1.07, -2)
			"kill": play("ally_fall" if _campaign else "kill", 1.0, 2.0)
			"catch", "clash": play(e.type, 1.0, -2.0 if _campaign else 2.0)
			"jump", "impact": play(e.type, 1.0, -4.5)
			_: play(e.type)
	if fallen:
		if fallen == "queen" or _allow("fall"):
			play(fallen + "_fall" if URGENCY.has(fallen) else "mob_down", 1.0, .5)
	elif hit:
		play("mob_hit", 1.0, -2.0)
