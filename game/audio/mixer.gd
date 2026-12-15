extends Node

# Real sound effects (game/audio/clips/sfx, built by tools/sfx.py) and
# authored clips, plus compact procedural cues for campaign calls and cadences.
const MUSIC := preload("res://audio/clips/music.mp3")
const CLIPS := {
	"storm_ult": preload("res://audio/clips/storm_ult.wav"),
}
const SFX_BANKS := {
	"shoot": [
		preload("res://audio/clips/sfx/shoot_1.ogg"),
		preload("res://audio/clips/sfx/shoot_2.ogg"),
		preload("res://audio/clips/sfx/shoot_3.ogg"),
	],
	"impact_stone": [
		preload("res://audio/clips/sfx/impact_stone_1.ogg"),
		preload("res://audio/clips/sfx/impact_stone_2.ogg"),
	],
	"impact_wood": [
		preload("res://audio/clips/sfx/impact_wood_1.ogg"),
		preload("res://audio/clips/sfx/impact_wood_2.ogg"),
	],
	"impact_ice": [
		preload("res://audio/clips/sfx/impact_ice_1.ogg"),
		preload("res://audio/clips/sfx/impact_ice_2.ogg"),
	],
	"jump": [
		preload("res://audio/clips/sfx/jump_1.ogg"),
		preload("res://audio/clips/sfx/jump_2.ogg"),
		preload("res://audio/clips/sfx/jump_3.ogg"),
	],
	"boost": [
		preload("res://audio/clips/sfx/boost_1.ogg"),
		preload("res://audio/clips/sfx/boost_2.ogg"),
	],
	"land_stone": [
		preload("res://audio/clips/sfx/land_stone_1.ogg"),
		preload("res://audio/clips/sfx/land_stone_2.ogg"),
	],
	"land_wood": [
		preload("res://audio/clips/sfx/land_wood_1.ogg"),
		preload("res://audio/clips/sfx/land_wood_2.ogg"),
	],
	"land_ice": [
		preload("res://audio/clips/sfx/land_ice_1.ogg"),
		preload("res://audio/clips/sfx/land_ice_2.ogg"),
	],
	"dash": [
		preload("res://audio/clips/sfx/dash_1.ogg"),
		preload("res://audio/clips/sfx/dash_2.ogg"),
	],
	"melee": [
		preload("res://audio/clips/sfx/melee_1.ogg"),
		preload("res://audio/clips/sfx/melee_2.ogg"),
	],
	"catch": [
		preload("res://audio/clips/sfx/catch_1.ogg"),
		preload("res://audio/clips/sfx/catch_2.ogg"),
	],
	"clash": [
		preload("res://audio/clips/sfx/clash_1.ogg"),
		preload("res://audio/clips/sfx/clash_2.ogg"),
		preload("res://audio/clips/sfx/clash_3.ogg"),
	],
	"parry": [
		preload("res://audio/clips/sfx/parry_1.ogg"),
		preload("res://audio/clips/sfx/parry_2.ogg"),
	],
	"pickup": [
		preload("res://audio/clips/sfx/pickup_1.ogg"),
		preload("res://audio/clips/sfx/pickup_2.ogg"),
	],
	"chest_spawn": [
		preload("res://audio/clips/sfx/chest_spawn_1.ogg"),
		preload("res://audio/clips/sfx/chest_spawn_2.ogg"),
	],
	"chest_open": [
		preload("res://audio/clips/sfx/chest_open_1.ogg"),
		preload("res://audio/clips/sfx/chest_open_2.ogg"),
	],
	"explosion": [
		preload("res://audio/clips/sfx/explosion_1.ogg"),
		preload("res://audio/clips/sfx/explosion_2.ogg"),
	],
	"bolt": [
		preload("res://audio/clips/sfx/bolt_1.ogg"),
		preload("res://audio/clips/sfx/bolt_2.ogg"),
		preload("res://audio/clips/sfx/bolt_3.ogg"),
	],
	"echo": [
		preload("res://audio/clips/sfx/echo_1.ogg"),
		preload("res://audio/clips/sfx/echo_2.ogg"),
	],
	"mizu_ult": [
		preload("res://audio/clips/sfx/mizu_ult_1.ogg"),
		preload("res://audio/clips/sfx/mizu_ult_2.ogg"),
	],
	"kazan_ult": [
		preload("res://audio/clips/sfx/kazan_ult_1.ogg"),
		preload("res://audio/clips/sfx/kazan_ult_2.ogg"),
	],
	"nyx_ult": [
		preload("res://audio/clips/sfx/nyx_ult_1.ogg"),
		preload("res://audio/clips/sfx/nyx_ult_2.ogg"),
	],
	"kill": [
		preload("res://audio/clips/sfx/kill_1.ogg"),
		preload("res://audio/clips/sfx/kill_2.ogg"),
	],
	"crack": [
		preload("res://audio/clips/sfx/crack_1.ogg"),
		preload("res://audio/clips/sfx/crack_2.ogg"),
	],
	"count": [
		preload("res://audio/clips/sfx/count_1.ogg"),
	],
	"start": [
		preload("res://audio/clips/sfx/start_1.ogg"),
		preload("res://audio/clips/sfx/start_2.ogg"),
	],
	"round": [
		preload("res://audio/clips/sfx/round_1.ogg"),
		preload("res://audio/clips/sfx/round_2.ogg"),
	],
	"victory": [
		preload("res://audio/clips/sfx/victory_1.ogg"),
		preload("res://audio/clips/sfx/victory_2.ogg"),
	],
	"navigate": [
		preload("res://audio/clips/sfx/navigate_1.ogg"),
		preload("res://audio/clips/sfx/navigate_2.ogg"),
	],
	"accept": [
		preload("res://audio/clips/sfx/accept_1.ogg"),
	],
	"curtain": [
		preload("res://audio/clips/sfx/curtain_1.ogg"),
	],
	"laser_shot": [
		preload("res://audio/clips/sfx/laser_shot_1.ogg"),
		preload("res://audio/clips/sfx/laser_shot_2.ogg"),
	],
	"laser_bounce": [
		preload("res://audio/clips/sfx/laser_bounce_1.ogg"),
		preload("res://audio/clips/sfx/laser_bounce_2.ogg"),
	],
	"bramble_grow": [
		preload("res://audio/clips/sfx/bramble_grow_1.ogg"),
		preload("res://audio/clips/sfx/bramble_grow_2.ogg"),
	],
	"prism_lock": [
		preload("res://audio/clips/sfx/prism_lock_1.ogg"),
		preload("res://audio/clips/sfx/prism_lock_2.ogg"),
	],
	"prism_shatter": [
		preload("res://audio/clips/sfx/prism_shatter_1.ogg"),
		preload("res://audio/clips/sfx/prism_shatter_2.ogg"),
	],
	"trigger_beep": [
		preload("res://audio/clips/sfx/trigger_beep_1.ogg"),
		preload("res://audio/clips/sfx/trigger_beep_2.ogg"),
	],
	"trigger_boom": [
		preload("res://audio/clips/sfx/trigger_boom_1.ogg"),
		preload("res://audio/clips/sfx/trigger_boom_2.ogg"),
	],
	"wings_flap": [
		preload("res://audio/clips/sfx/wings_flap_1.ogg"),
		preload("res://audio/clips/sfx/wings_flap_2.ogg"),
	],
	"orb_time": [
		preload("res://audio/clips/sfx/orb_time_1.ogg"),
		preload("res://audio/clips/sfx/orb_time_2.ogg"),
	],
	"orb_dark": [
		preload("res://audio/clips/sfx/orb_dark_1.ogg"),
		preload("res://audio/clips/sfx/orb_dark_2.ogg"),
	],
	"orb_lava": [
		preload("res://audio/clips/sfx/orb_lava_1.ogg"),
		preload("res://audio/clips/sfx/orb_lava_2.ogg"),
	],
	"orb_space": [
		preload("res://audio/clips/sfx/orb_space_1.ogg"),
		preload("res://audio/clips/sfx/orb_space_2.ogg"),
	],
	"orb_chaos": [
		preload("res://audio/clips/sfx/orb_chaos_1.ogg"),
		preload("res://audio/clips/sfx/orb_chaos_2.ogg"),
	],
	"jump_pad": [
		preload("res://audio/clips/sfx/jump_pad_1.ogg"),
		preload("res://audio/clips/sfx/jump_pad_2.ogg"),
	],
	"icicle_fall": [
		preload("res://audio/clips/sfx/icicle_fall_1.ogg"),
		preload("res://audio/clips/sfx/icicle_fall_2.ogg"),
	],
	"switch_toggle": [
		preload("res://audio/clips/sfx/switch_toggle_1.ogg"),
		preload("res://audio/clips/sfx/switch_toggle_2.ogg"),
	],
	"revive_chime": [
		preload("res://audio/clips/sfx/revive_chime_1.ogg"),
		preload("res://audio/clips/sfx/revive_chime_2.ogg"),
	],
	"trial_target": [
		preload("res://audio/clips/sfx/trial_target_1.ogg"),
		preload("res://audio/clips/sfx/trial_target_2.ogg"),
	],
	"medal_win": [
		preload("res://audio/clips/sfx/medal_win_1.ogg"),
		preload("res://audio/clips/sfx/medal_win_2.ogg"),
	],
	"boss_roar": [
		preload("res://audio/clips/sfx/boss_roar_1.ogg"),
		preload("res://audio/clips/sfx/boss_roar_2.ogg"),
	],
}
# Legacy aliases kept for direct callers and hero-specific tuning.
const ALIASES := {
	"mizu_shoot": "shoot", "storm_shoot": "shoot", "kazan_shoot": "shoot", "nyx_shoot": "shoot",
	"mizu_dash": "dash", "storm_dash": "dash", "kazan_dash": "dash", "nyx_dash": "dash",
	"mizu_melee": "melee", "storm_melee": "melee", "kazan_melee": "melee", "nyx_melee": "melee",
	"mizu": "mizu_ult", "kazan": "kazan_ult", "nyx": "nyx_ult", "impact": "impact_stone",
	"laser": "laser_shot", "bramble": "bramble_grow", "prism": "prism_lock",
	"prism_break": "prism_shatter", "flap": "wings_flap", "revive": "revive_chime",
	"orb": "orb_time", "orb_activate": "orb_time",
}
# All sfx/*.ogg peak at -1 dBFS; per-cue trim balances combat clarity against music.
const GAIN := {
	"shoot": -13.5, "mizu_shoot": -13.5, "storm_shoot": -13.0, "kazan_shoot": -13.0, "nyx_shoot": -13.5,
	"dash": -14.5, "mizu_dash": -14.5, "storm_dash": -14.5, "kazan_dash": -14.0, "nyx_dash": -14.5,
	"melee": -13.0, "mizu_melee": -13.0, "storm_melee": -13.5, "kazan_melee": -12.5, "nyx_melee": -13.0,
	"storm_ult": -14.0, "mizu_ult": -12.0, "mizu": -12.0,
	"kazan_ult": -11.5, "kazan": -11.5, "nyx_ult": -11.5, "nyx": -11.5,
	"jump": -17.0, "boost": -14.0, "jump_pad": -13.0,
	"land_stone": -21.0, "land_wood": -20.5, "land_ice": -20.0,
	"impact": -17.0, "impact_stone": -17.0, "impact_wood": -16.5, "impact_ice": -16.0,
	"pickup": -16.5, "catch": -11.0, "clash": -11.5, "parry": -11.5,
	"kill": -10.5, "explosion": -11.5, "bolt": -12.5, "echo": -13.0,
	"crack": -13.5, "chest_spawn": -14.5, "chest_open": -12.5,
	"count": -13.0, "start": -11.5, "round": -11.5, "victory": -11.0,
	"navigate": -18.0, "accept": -15.0, "curtain": -11.0,
	"laser_shot": -12.5, "laser_bounce": -13.5, "bramble_grow": -13.0,
	"prism_lock": -12.5, "prism_shatter": -11.5, "trigger_beep": -14.0, "trigger_boom": -11.0,
	"wings_flap": -16.0, "orb_time": -11.5, "orb_dark": -11.5, "orb_lava": -11.0,
	"orb_space": -11.5, "orb_chaos": -10.5, "icicle_fall": -13.5, "switch_toggle": -13.5,
	"revive_chime": -11.0, "trial_target": -12.5, "medal_win": -10.5, "boss_roar": -10.0,
}
# Subtle pitch jitter only on high-frequency combat actions (never on UI or stings).
const JITTER := {
	"shoot": 0.04, "jump": 0.05, "land_stone": 0.06, "land_wood": 0.06, "land_ice": 0.06,
	"impact_stone": 0.05, "impact_wood": 0.05, "impact_ice": 0.05,
	"dash": 0.04, "melee": 0.04, "pickup": 0.04, "clash": 0.04, "parry": 0.04,
	"laser_shot": 0.03, "laser_bounce": 0.04, "bramble_grow": 0.04, "wings_flap": 0.05,
	"jump_pad": 0.03, "icicle_fall": 0.04, "trial_target": 0.03,
}
# Decisive cues protected from voice stealing when all combat voices are busy.
const PROTECTED := {
	"kill": true, "catch": true, "clash": true, "parry": true,
	"explosion": true, "trigger_boom": true, "prism_shatter": true,
	"storm_ult": true, "mizu_ult": true, "mizu": true,
	"kazan_ult": true, "kazan": true, "nyx_ult": true, "nyx": true,
	"orb_time": true, "orb_dark": true, "orb_lava": true, "orb_space": true, "orb_chaos": true,
	"revive_chime": true, "medal_win": true, "boss_roar": true,
	"round": true, "victory": true, "start": true, "ally_fall": true,
}
# Compact procedural cues kept for campaign-only mechanics without dedicated samples.
const NOTES := {
	"drill": [1120, 145, .24, .36], "shield": [660, 1320, .42, .02],
	"shield_break": [1810, 284, .28, .5], "mob_hit": [462, 156, .085, .34],
	"mob_down": [294, 65, .25, .21],
	"feather": [1420, 1980, .11, .05],
	"shock": [1320, 220, .24, .42],
	"ledge": [280, 380, .07, .20], "toy": [520, 960, .10, .12],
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
const URGENCY := {
	"wisp": 1, "seer": 2, "ram": 3, "queen": 4,
	"cataclysm_core": 4, "king_reaper": 4, "amaranth_captain": 4,
	"root_hydra": 4, "stone_colossus": 4,
}
const BOSS_KINDS := {
	"cataclysm_core": true, "king_reaper": true, "amaranth_captain": true,
	"root_hydra": true, "stone_colossus": true,
}
const ORB_CUES := {
	"time_orb": "orb_time", "dark_orb": "orb_dark", "lava_orb": "orb_lava",
	"space_orb": "orb_space", "chaos_orb": "orb_chaos",
}
# Minimum separation in 120 Hz simulation ticks. Several identical sounds
# in the same mixer block would sum in phase, even on distinct game ticks.
const SPACING := {"clash":8, "parry":8, "crack":10, "impact":5, "pickup":6, "explosion":8,
		"jump":4, "dash":4, "shoot":3, "melee":4, "echo":6, "ult":6, "catch":4,
		"shield_break":8, "mob_hit":5, "fall":6, "kill":10, "call":14, "land":6,
		"laser_bounce":4, "bramble":6, "flap":4, "jump_pad":6, "icicle_fall":6,
		"switch_toggle":6, "trial_target":3}
const VOICES := 20
var _last_tick := -1
var _last_phase := ""
var _attacking := {}
var _allowed := {}
var _was_grounded := {}
var _front := 0
var _campaign := false
var _music := AudioStreamPlayer.new()
var _pool: Array[AudioStreamPlayer] = []
var _voice_id: Array[String] = []
var _voice_age: Array[int] = []
var _serial := 1
var _cues := CLIPS.duplicate()
var _banks := {}
var _last_pick := {}
var _rng := RandomNumberGenerator.new()
var _next := 0
var _sfx := 0.0
var _volume := 0.0
var _quiet := true
var _silent := false
var _time_rate := 1.0
var _limiter: AudioEffectLimiter


func _ready() -> void:
	_rng.randomize()
	add_child(_music)
	_silent = "--smoke" in OS.get_cmdline_user_args()
	if _silent:
		set_process(false)
		return
	_limiter = AudioEffectLimiter.new()
	_limiter.ceiling_db = -1.5
	_limiter.threshold_db = -1.5
	AudioServer.add_bus_effect(0, _limiter)
	for id in SFX_BANKS:
		_banks[id] = SFX_BANKS[id]
		_cues[id] = SFX_BANKS[id][0]
	for alias in ALIASES:
		var target: String = ALIASES[alias]
		_banks[alias] = SFX_BANKS[target]
		_cues[alias] = SFX_BANKS[target][0]
	for id in NOTES:
		_cues[id] = _note(NOTES[id])
	for id in CALLS:
		_cues[id] = _score(CALLS[id])
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_pool.append(player)
		_voice_id.append("")
		_voice_age.append(0)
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
	for i in _pool.size():
		_pool[i].stop()
		_pool[i].stream = null
		_voice_id[i] = ""
		_voice_age[i] = 0


func apply(prefs: Dictionary) -> void:
	_sfx = 0.0 if prefs.muted else prefs.sfx * .1
	_volume = 0.0 if prefs.muted else prefs.music * .1
	if not _silent:
		_music.stream_paused = _volume == 0.0
	AudioServer.set_bus_mute(0, prefs.muted)


func set_quiet(quiet: bool) -> void:
	_quiet = quiet


func set_time_rate(rate: float) -> void:
	_time_rate = clampf(rate, 0.45, 1.0)
	if not _silent and _music != null:
		_music.pitch_scale = lerpf(1.0, _time_rate, 0.55)


func _process(dt: float) -> void:
	var target := linear_to_db(maxf(.0001, _volume * (.11 if _quiet else .24)))
	_music.volume_db = move_toward(_music.volume_db, target, dt * 74.0)


func streams_for(id: String) -> Array:
	if _banks.has(id):
		return _banks[id]
	if _cues.has(id):
		return [_cues[id]]
	return []


func is_cue(stream: AudioStream, id: String) -> bool:
	return stream != null and stream in streams_for(id)


func _pick_stream(id: String) -> AudioStream:
	if not _banks.has(id):
		return _cues[id]
	var list: Array = _banks[id]
	if list.size() <= 1:
		return list[0]
	var prev: int = _last_pick.get(id, -1)
	var index := _rng.randi_range(0, list.size() - 1)
	if index == prev:
		index = (index + 1) % list.size()
	_last_pick[id] = index
	return list[index]


func _select_voice(id: String, slots: int) -> int:
	# Prefer a free voice starting at _next so active sounds are never cut prematurely.
	for offset in slots:
		var idx := (_next + offset) % slots
		if not _pool[idx].playing:
			return idx
	# All voices busy: steal the oldest non-protected voice first.
	var victim := -1
	var oldest := 1 << 60
	for idx in slots:
		if not PROTECTED.has(_voice_id[idx]) and _voice_age[idx] < oldest:
			oldest = _voice_age[idx]
			victim = idx
	if victim >= 0:
		return victim
	# Every active voice is decisive: only another decisive cue may steal the oldest.
	if not PROTECTED.has(id):
		return -1
	oldest = 1 << 60
	for idx in slots:
		if _voice_age[idx] < oldest:
			oldest = _voice_age[idx]
			victim = idx
	return victim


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
	var canonical: String = ALIASES.get(id, id)
	# Keep four slots clear of the rotating combat pool, so debris and
	# power-ups cannot cut off an alert or a cadence before its last note.
	var slot := -1
	if CALLS.has(id):
		slot = VOICES - 4 + _front
		_front = (_front + 1) % 4
	else:
		var slots := VOICES - 4 if _campaign else VOICES
		slot = _select_voice(canonical, slots)
		if slot < 0:
			return
		_next = (slot + 1) % slots
	var player := _pool[slot]
	_voice_id[slot] = canonical
	_voice_age[slot] = _serial
	_serial += 1
	var jitter: float = JITTER.get(canonical, 0.0)
	var final_pitch := pitch * (1.0 + _rng.randf_range(-jitter, jitter)) if jitter > 0.0 else pitch
	if _time_rate < 0.99 and not CALLS.has(id) and id not in ["navigate", "accept", "count", "start", "round", "victory", "medal_win", "orb_time"]:
		final_pitch *= lerpf(1.0, _time_rate, 0.5)
	player.stream = _pick_stream(id)
	player.pitch_scale = maxf(0.25, final_pitch)
	player.volume_db = GAIN.get(id, GAIN.get(canonical, -15.0)) + gain + linear_to_db(_sfx)
	player.play()


func _material(state: Dictionary) -> String:
	var arena: String = str(state.get("level", state.get("map", "")))
	if arena.begins_with("ice") or arena == "rift5":
		return "ice"
	if arena == "canopy" or arena == "rift3":
		return "wood"
	return "stone"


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
			if action == "roar":
				cue = "queen_roar" if mob.kind == "queen" else "boss_roar"
			elif BOSS_KINDS.has(mob.kind):
				cue = "queen_call"
			else:
				cue = mob.kind + "_call"
	if cue and (_allow("call") or priority == URGENCY.queen):
		play(cue, 1.10 if state.get("hardcore", false) else 1.0, 0.0 if priority >= 3 else -2.5)


func _track_campaign(state: Dictionary) -> void:
	if state.tick < _last_tick: # Replay, rematch, or a new run.
		_last_phase = ""
		_allowed.clear()
		_attacking.clear()
		_was_grounded.clear()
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


func _track_landings(state: Dictionary) -> void:
	if state.get("phase", "") != "playing" or _sfx <= .001:
		_was_grounded.clear()
		return
	var mat := _material(state)
	for f in state.get("fighters", []):
		if not f.has("id") or not f.has("grounded") or not f.get("alive", true):
			continue
		var grounded: bool = f.grounded
		var prev: Variant = _was_grounded.get(f.id)
		_was_grounded[f.id] = grounded
		if prev != null and not prev and grounded and _allow("land", str(f.id)):
			play("land_" + mat)


func record(events: Array, state: Dictionary) -> void:
	if _silent:
		return
	_campaign = state.get("mode") in ["campaign", "dark_world"]
	if _campaign:
		_track_campaign(state)
	elif _last_tick >= 0:
		_last_tick = -1
		_last_phase = ""
		_attacking.clear()
		_allowed.clear()
		_was_grounded.clear()
	_track_landings(state)
	if events.is_empty() or _sfx <= .001:
		return
	var mat := _material(state)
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
			"mob_hit":
				if e.get("kind") == "target":
					play("trial_target", 0.92, -1.5)
				else:
					hit = true
			"mob_down":
				if e.get("kind") == "target":
					play("trial_target", 1.08, 0.5)
				elif URGENCY.get(e.get("kind"), 0) > URGENCY.get(fallen, -1):
					fallen = e.get("kind", "mob")
			"chest_open", "pickup":
				if e.get("physical", false):
					play("chest_open", .88, -3.0)
				elif e.get("kind") == "shield":
					play("shield")
					play("shield", 1.5, -6.0)
				elif e.get("kind") == "drill":
					play(e.type, .77, -2.0)
				else:
					play(e.type, 1.0, -3.0 if e.type == "pickup" else 0.0)
			"dash", "shoot", "melee":
				var family := hero if hero in ["mizu", "storm", "kazan", "nyx"] else "mizu"
				var hero_pitch: float = {"mizu": 1.04, "storm": 0.94, "kazan": 0.98, "nyx": 1.09}[family]
				play(family + "_" + e.type, hero_pitch)
				var akind: String = e.get("kind", "")
				if akind == "laser":
					play("laser_shot")
				elif akind == "prism":
					play("prism_lock", 1.08, -2.5)
				elif akind == "trigger":
					play("trigger_beep", 0.96, -3.0)
				elif akind in ["bolt", "drill", "feather", "toy"]:
					play(akind)
			"ult":
				var ult_cue := hero + "_ult" if hero in ["mizu", "storm", "kazan", "nyx"] else "mizu_ult"
				play(ult_cue)
			"explosion":
				if e.kind == "kazan":
					play(e.type, 1.12, -2.5)
				elif e.kind == "trigger":
					play("trigger_boom")
				elif e.kind not in ["storm", "nyx"]:
					play(e.type, 0.85 if e.kind == "super_bomb" else 1.05, -1.0 if e.kind == "super_bomb" else -2.0)
			"orb":
				play(ORB_CUES.get(e.get("kind", ""), "orb_time"))
			"bramble":
				play("bramble_grow")
			"prism":
				play("prism_lock")
			"prism_break":
				play("prism_shatter")
			"flap":
				play("wings_flap")
			"revive":
				play("revive_chime")
			"boost":
				play("jump_pad" if e.get("kind", "") == "jump_pad" else "boost")
			"icicle_fall":
				play("icicle_fall")
			"switch_toggle":
				play("switch_toggle")
			"victory":
				play("medal_win" if state.get("mode") == "trials" else "victory")
			"medal_win":
				play("medal_win")
			"boss_roar":
				play("boss_roar")
			"kill": play("ally_fall" if _campaign else "kill", 1.0, 1.5)
			"catch": play("catch", 1.0, -2.0 if _campaign else 1.0)
			"clash":
				if e.get("kind") == "toy":
					play("toy")
				else:
					var cue := "parry" if e.get("kind") == "melee" else "clash"
					play(cue, 1.0, -2.0 if _campaign else 1.0)
			"impact":
				var ikind: String = e.get("kind", "")
				if ikind == "laser":
					play("laser_bounce")
				elif ikind == "trigger":
					play("trigger_beep")
				else:
					play("impact_" + mat)
			"jump": play("jump")
			_: play(e.type)
	if fallen:
		if fallen == "queen" or BOSS_KINDS.has(fallen) or _allow("fall"):
			var fall_cue := "queen_fall" if BOSS_KINDS.has(fallen) else (fallen + "_fall" if URGENCY.has(fallen) else "mob_down")
			play(fall_cue, 1.0, .5)
	elif hit:
		play("mob_hit", 1.0, -2.0)
