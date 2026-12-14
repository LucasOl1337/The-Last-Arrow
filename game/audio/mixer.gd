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
	"victory":[392, 784, .83, .05], "round":[440, 660, .51, .03],
	"count":[333, 352, .16, .06], "start":[530, 1060, .30, .12],
	"kaze":[1180, 304, .52, .38], "akane":[110, 592, .47, .18], "mizu":[220, 1240, .29, .15],
	"tsuki":[392, 1176, .30, .04], "thread":[1568, 784, .42, .11],
	# Cracked ice giving way: a bright snap falling into rubble.
	"crack":[1320, 180, .34, .72],
	# A low, noisy groan as the closing curtain appears.
	"curtain":[88, 36, 1.25, .55],
}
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
	for i in 20:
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


func play(id: String, pitch := 1.0, gain := 0.0) -> void:
	if _silent or _sfx <= .001 or not _cues.has(id):
		return
	var player := _pool[_next]
	_next = (_next + 1) % _pool.size()
	player.stream = _cues[id]
	player.pitch_scale = pitch
	player.volume_db = GAIN.get(id, -15.0) + gain + linear_to_db(_sfx)
	player.play()


func record(events: Array, state: Dictionary) -> void:
	for e in events:
		var hero: String = state.fighters[e.actor].hero if e.actor >= 0 and e.actor < state.fighters.size() else ""
		match e.type:
			"dash", "shoot", "melee":
				var family := "storm" if hero in ["storm", "akane"] else "mizu"
				var pitch: float = {"kaze":1.15, "akane":.88, "tsuki":1.28}.get(hero, 1.0)
				play(family + "_" + e.type, pitch)
				if e.get("kind") == "bolt":
					play("bolt")
			"ult": play("storm_ult" if hero == "storm" else hero)
			"thread":
				play("thread")
				play("thread", .5, -3)
			"explosion":
				if e.kind != "storm":
					play("kaze" if e.kind == "kaze" else e.type, 1.07, -2)
			"catch", "kill", "clash": play(e.type, 1.0, 2.0)
			"jump", "pickup", "impact": play(e.type, 1.0, -4.5)
			_: play(e.type)
