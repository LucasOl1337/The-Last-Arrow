extends Node

# Official LoL · Lâmina & Vento full-spectrum stereo 44.1 kHz SFX banks
# (game/audio/clips/sfx/, generated via tla-criar-sfx / tools/sfx_official_lol.py),
# plus compact procedural cues for campaign-only monster calls and cadences.
const MUSIC := preload("res://audio/clips/music.mp3")
const SFX_BANKS := {
	"itachi_astra_shoot": [
		preload("res://dev/itachi_astra/sfx/itachi_astra_shoot_1.ogg"),
		preload("res://dev/itachi_astra/sfx/itachi_astra_shoot_2.ogg"),
	],
	"itachi_astra_dash": [
		preload("res://dev/itachi_astra/sfx/itachi_astra_dash_1.ogg"),
		preload("res://dev/itachi_astra/sfx/itachi_astra_dash_2.ogg"),
	],
	"itachi_astra_melee": [
		preload("res://dev/itachi_astra/sfx/itachi_astra_melee_1.ogg"),
		preload("res://dev/itachi_astra/sfx/itachi_astra_melee_2.ogg"),
	],
	"itachi_astra_ult": [
		preload("res://dev/itachi_astra/sfx/itachi_astra_ult_1.ogg"),
		preload("res://dev/itachi_astra/sfx/itachi_astra_ult_2.ogg"),
	],
	"mizu_shoot": [
		preload("res://audio/clips/sfx/mizu_shoot_1.ogg"),
		preload("res://audio/clips/sfx/mizu_shoot_2.ogg"),
	],
	"mizu_dash": [
		preload("res://audio/clips/sfx/mizu_dash_1.ogg"),
		preload("res://audio/clips/sfx/mizu_dash_2.ogg"),
	],
	"mizu_melee": [
		preload("res://audio/clips/sfx/mizu_melee_1.ogg"),
		preload("res://audio/clips/sfx/mizu_melee_2.ogg"),
	],
	"storm_shoot": [
		preload("res://audio/clips/sfx/storm_shoot_1.ogg"),
		preload("res://audio/clips/sfx/storm_shoot_2.ogg"),
	],
	"storm_dash": [
		preload("res://audio/clips/sfx/storm_dash_1.ogg"),
		preload("res://audio/clips/sfx/storm_dash_2.ogg"),
	],
	"storm_melee": [
		preload("res://audio/clips/sfx/storm_melee_1.ogg"),
		preload("res://audio/clips/sfx/storm_melee_2.ogg"),
	],
	"storm_ult": [
		preload("res://audio/clips/sfx/storm_ult_1.ogg"),
		preload("res://audio/clips/sfx/storm_ult_2.ogg"),
	],
	"knight_shoot": [
		preload("res://audio/clips/sfx/knight_shoot_1.ogg"),
		preload("res://audio/clips/sfx/knight_shoot_2.ogg"),
	],
	"knight_dash": [
		preload("res://audio/clips/sfx/knight_dash_1.ogg"),
		preload("res://audio/clips/sfx/knight_dash_2.ogg"),
	],
	"knight_melee": [
		preload("res://audio/clips/sfx/knight_melee_1.ogg"),
		preload("res://audio/clips/sfx/knight_melee_2.ogg"),
	],
	"knight_ult": [
		preload("res://audio/clips/sfx/knight_ult_1.ogg"),
		preload("res://audio/clips/sfx/knight_ult_2.ogg"),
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
		preload("res://audio/clips/sfx/pickup_3.ogg"),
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
		preload("res://audio/clips/sfx/accept_2.ogg"),
	],
	"curtain": [
		preload("res://audio/clips/sfx/curtain_1.ogg"),
	],
}
const CLIPS := {
	"mizu_shoot": SFX_BANKS["mizu_shoot"][0],
	"mizu_dash": SFX_BANKS["mizu_dash"][0],
	"mizu_melee": SFX_BANKS["mizu_melee"][0],
	"storm_shoot": SFX_BANKS["storm_shoot"][0],
	"storm_dash": SFX_BANKS["storm_dash"][0],
	"storm_melee": SFX_BANKS["storm_melee"][0],
	"storm_ult": SFX_BANKS["storm_ult"][0],
	"itachi_astra_shoot": SFX_BANKS.itachi_astra_shoot[0],
	"itachi_astra_dash": SFX_BANKS.itachi_astra_dash[0],
	"itachi_astra_melee": SFX_BANKS.itachi_astra_melee[0],
	"itachi_astra_ult": SFX_BANKS.itachi_astra_ult[0],
	"knight_shoot": SFX_BANKS["knight_shoot"][0],
	"knight_dash": SFX_BANKS["knight_dash"][0],
	"knight_melee": SFX_BANKS["knight_melee"][0],
	"knight_ult": SFX_BANKS["knight_ult"][0],
}
# Isolated Modo Dev hero SFX banks (never touches game/audio/clips/).
const DEV_HERO_BANKS := {
	"itachi_neon_shoot": [
		preload("res://dev/itachi_neon/sfx/itachi_neon_shoot_1.ogg"),
		preload("res://dev/itachi_neon/sfx/itachi_neon_shoot_2.ogg"),
	],
	"itachi_neon_dash": [
		preload("res://dev/itachi_neon/sfx/itachi_neon_dash_1.ogg"),
		preload("res://dev/itachi_neon/sfx/itachi_neon_dash_2.ogg"),
	],
	"itachi_neon_melee": [
		preload("res://dev/itachi_neon/sfx/itachi_neon_melee_1.ogg"),
		preload("res://dev/itachi_neon/sfx/itachi_neon_melee_2.ogg"),
	],
	"itachi_neon_ult": [
		preload("res://dev/itachi_neon/sfx/itachi_neon_ult_1.ogg"),
		preload("res://dev/itachi_neon/sfx/itachi_neon_ult_2.ogg"),
	],
	"itachi_opus_shoot": [
		preload("res://dev/itachi_opus/sfx/itachi_opus_shoot_1.ogg"),
		preload("res://dev/itachi_opus/sfx/itachi_opus_shoot_2.ogg"),
	],
	"itachi_opus_dash": [
		preload("res://dev/itachi_opus/sfx/itachi_opus_dash_1.ogg"),
		preload("res://dev/itachi_opus/sfx/itachi_opus_dash_2.ogg"),
	],
	"itachi_opus_melee": [
		preload("res://dev/itachi_opus/sfx/itachi_opus_melee_1.ogg"),
		preload("res://dev/itachi_opus/sfx/itachi_opus_melee_2.ogg"),
	],
	"itachi_opus_ult": [
		preload("res://dev/itachi_opus/sfx/itachi_opus_ult_1.ogg"),
		preload("res://dev/itachi_opus/sfx/itachi_opus_ult_2.ogg"),
	],
}
# Legacy aliases kept for direct callers.
const ALIASES := {
	"shoot": "mizu_shoot", "dash": "mizu_dash", "melee": "mizu_melee",
	"mizu": "mizu_ult", "impact": "impact_stone",
}
# Family lookups so streams_for("shoot") / is_cue(stream, "shoot") recognize all heroes.
const FAMILIES := {
	"shoot": ["mizu_shoot", "storm_shoot", "knight_shoot", "itachi_astra_shoot", "itachi_neon_shoot", "itachi_opus_shoot"],
	"dash": ["mizu_dash", "storm_dash", "knight_dash", "itachi_astra_dash", "itachi_neon_dash", "itachi_opus_dash"],
	"melee": ["mizu_melee", "storm_melee", "knight_melee", "itachi_astra_melee", "itachi_neon_melee", "itachi_opus_melee"],
}
# All sfx/*.ogg are native stereo 44.1 kHz mastered to -1.0 dBFS peak (LoL · Lâmina & Vento).
const GAIN := {
	"itachi_astra_shoot": -11.0, "itachi_astra_melee": -10.5, "itachi_astra_dash": -12.0, "itachi_astra_ult": -9.5,
	"itachi_neon_shoot": -10.0, "itachi_neon_melee": -9.5, "itachi_neon_dash": -11.0, "itachi_neon_ult": -8.5,
	"itachi_opus_shoot": -11.0, "itachi_opus_melee": -10.0, "itachi_opus_dash": -12.0, "itachi_opus_ult": -8.5,
	"mizu_shoot": -10.5, "storm_shoot": -10.5, "knight_shoot": -10.5,
	"mizu_dash": -12.0, "storm_dash": -11.5, "knight_dash": -11.5,
	"mizu_melee": -9.5, "storm_melee": -10.0, "knight_melee": -9.5,
	"storm_ult": -9.5, "mizu_ult": -8.5, "mizu": -8.5, "knight_ult": -9.5,
	"jump": -14.5, "boost": -13.5,
	"land_stone": -20.5, "land_wood": -20.0, "land_ice": -19.5,
	"impact": -15.5, "impact_stone": -15.5, "impact_wood": -15.0, "impact_ice": -14.5,
	"pickup": -13.5, "catch": -10.0, "clash": -10.5, "parry": -9.5,
	"kill": -9.5, "explosion": -10.5, "bolt": -11.5, "echo": -10.5,
	"crack": -12.5, "chest_open": -10.5,
	"count": -12.5, "start": -11.0, "round": -11.0, "victory": -10.5,
	"navigate": -15.5, "accept": -12.5, "curtain": -11.0,
}
# Subtle pitch jitter only on high-frequency combat actions (never on UI or stings).
const JITTER := {
	"mizu_shoot": 0.03, "storm_shoot": 0.03, "knight_shoot": 0.03, "itachi_neon_shoot": 0.03, "itachi_opus_shoot": 0.03,
	"mizu_dash": 0.03, "storm_dash": 0.03, "knight_dash": 0.03, "itachi_neon_dash": 0.03, "itachi_opus_dash": 0.03,
	"mizu_melee": 0.03, "storm_melee": 0.03, "knight_melee": 0.03, "itachi_neon_melee": 0.03, "itachi_opus_melee": 0.03,
	"jump": 0.05, "land_stone": 0.06, "land_wood": 0.06, "land_ice": 0.06,
	"impact_stone": 0.05, "impact_wood": 0.05, "impact_ice": 0.05,
	"pickup": 0.04, "clash": 0.04, "parry": 0.04,
}
# Modo Dev SFX kits (game/dev/sfx/<kit>/) all peak at -1 dBFS, so calibrated gains
# prevent clipping (especially mizu_shoot whose legacy wav peaked near -28.8 dBFS).
const DEV_SFX_COUNTS := {
	"mizu_melee": 2, "mizu_ult": 2, "echo": 2, "mizu_dash": 2, "mizu_shoot": 2,
	"jump": 3, "pickup": 3, "chest_open": 2, "parry": 2, "navigate": 2, "accept": 2,
}
const DEV_GAIN := {
	"mizu_shoot": -10.5, "mizu_dash": -12.0, "mizu_melee": -9.5,
	"mizu_ult": -8.5, "mizu": -8.5, "echo": -10.5,
	"jump": -14.5, "pickup": -13.5, "chest_open": -10.5, "parry": -9.5,
	"navigate": -15.5, "accept": -12.5,
}
# Decisive cues protected from voice stealing when all combat voices are busy.
const PROTECTED := {
	"kill": true, "catch": true, "clash": true, "parry": true,
	"explosion": true, "storm_ult": true, "mizu_ult": true, "mizu": true,
	"knight_ult": true, "itachi_astra_ult": true, "itachi_neon_ult": true, "itachi_opus_ult": true,
	"round": true, "victory": true, "start": true, "ally_fall": true,
}
# Compact procedural cues kept for campaign-only mechanics without dedicated samples.
const NOTES := {
	"drill": [1120, 145, .24, .36], "shield": [660, 1320, .42, .02],
	"shield_break": [1810, 284, .28, .5], "mob_hit": [462, 156, .085, .34],
	"mob_down": [294, 65, .25, .21],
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
const SPACING := {"clash":8, "parry":8, "crack":10, "impact":5, "pickup":6, "explosion":8,
		"jump":4, "dash":4, "shoot":3, "melee":4, "echo":6, "ult":6, "catch":4,
		"shield_break":8, "mob_hit":5, "fall":6, "kill":10, "call":14, "land":6}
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
var _dev_sfx_kit := "atual"
var _dev_banks := {}
var _dev_kit_cache := {}
var _last_pick := {}
var _rng := RandomNumberGenerator.new()
var _next := 0
var _sfx := 0.0
var _volume := 0.0
var _quiet := true
var _silent := false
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
	for id in DEV_HERO_BANKS:
		_banks[id] = DEV_HERO_BANKS[id]
		_cues[id] = DEV_HERO_BANKS[id][0]
	for alias in ALIASES:
		var target: String = ALIASES[alias]
		if SFX_BANKS.has(target):
			_banks[alias] = SFX_BANKS[target]
			_cues[alias] = SFX_BANKS[target][0]
		elif _cues.has(target):
			_cues[alias] = _cues[target]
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


func set_dev_sfx_kit(kit_id: String) -> void:
	var target := kit_id if kit_id != "" else "atual"
	if target == _dev_sfx_kit:
		return
	_dev_sfx_kit = target
	_dev_banks.clear()
	if target == "atual":
		return
	if not _dev_kit_cache.has(target):
		var loaded := {}
		for cue in DEV_SFX_COUNTS:
			var list: Array = []
			for i in range(1, int(DEV_SFX_COUNTS[cue]) + 1):
				var path := "res://dev/sfx/%s/%s_%d.ogg" % [target, cue, i]
				if ResourceLoader.exists(path):
					var stream := load(path)
					if stream != null:
						list.append(stream)
			if not list.is_empty():
				loaded[cue] = list
		_dev_kit_cache[target] = loaded
	_dev_banks = _dev_kit_cache[target].duplicate()


func dev_sfx_kit() -> String:
	return _dev_sfx_kit


func _process(dt: float) -> void:
	var target := linear_to_db(maxf(.0001, _volume * (.11 if _quiet else .24)))
	_music.volume_db = move_toward(_music.volume_db, target, dt * 74.0)


func streams_for(id: String) -> Array:
	if FAMILIES.has(id):
		var out: Array = []
		for member in FAMILIES[id]:
			out.append_array(streams_for(member))
		return out
	if _banks.has(id):
		return _banks[id]
	if _cues.has(id):
		return [_cues[id]]
	return []


func is_cue(stream: AudioStream, id: String) -> bool:
	return stream != null and stream in streams_for(id)


func _pick_stream(id: String) -> AudioStream:
	var canonical: String = ALIASES.get(id, id)
	var dev_key := id if _dev_banks.has(id) else (canonical if _dev_banks.has(canonical) else "")
	if dev_key != "":
		var dlist: Array = _dev_banks[dev_key]
		if dlist.size() <= 1:
			return dlist[0]
		var dprev: int = _last_pick.get("dev:" + dev_key, -1)
		var dindex := _rng.randi_range(0, dlist.size() - 1)
		if dindex == dprev:
			dindex = (dindex + 1) % dlist.size()
		_last_pick["dev:" + dev_key] = dindex
		return dlist[dindex]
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
	player.stream = _pick_stream(id)
	player.pitch_scale = maxf(0.25, final_pitch)
	var base_gain: float = GAIN.get(id, GAIN.get(canonical, -15.0))
	if _dev_banks.has(id) or _dev_banks.has(canonical):
		base_gain = DEV_GAIN.get(id, DEV_GAIN.get(canonical, base_gain))
	player.volume_db = base_gain + gain + linear_to_db(_sfx)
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
			cue = mob.kind + ("_roar" if action == "roar" else "_call")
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
	_campaign = state.get("mode") == "campaign"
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
			"mob_hit": hit = true
			"mob_down":
				if URGENCY.get(e.get("kind"), 0) > URGENCY.get(fallen, -1):
					fallen = e.get("kind", "mob")
			"chest_spawn":
				pass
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
				var family := hero if hero in ["itachi_astra", "itachi_neon", "itachi_opus", "storm", "knight"] else "mizu"
				play(family + "_" + e.type)
				if e.get("kind") in ["bolt", "drill"]:
					play(e.kind)
			"ult":
				if hero in ["knight", "itachi_astra", "itachi_neon", "itachi_opus"]:
					play(hero + "_ult")
				else:
					play("storm_ult" if hero == "storm" else "mizu_ult")
			"tsukuyomi", "genjutsu_break":
				pass # The Ultimate bank already carries the gaze; the break is visual.
			"crows":
				play("kill", .8, -3.0)
				play("itachi_opus_dash", .72, -1.5)
			"explosion":
				if e.kind not in ["storm", "itachi_astra", "itachi_neon", "itachi_opus"]:
					play(e.type, 1.05, -2.0)
			"kill": play("ally_fall" if _campaign else "kill", 1.0, 1.5)
			"catch": play("catch", 1.0, -2.0 if _campaign else 1.0)
			"clash":
				var cue := "parry" if e.get("kind") == "melee" else "clash"
				play(cue, 1.0, -2.0 if _campaign else 1.0)
			"impact": play("impact_" + mat)
			"jump": play("jump")
			_: play(e.type)
	if fallen:
		if fallen == "queen" or _allow("fall"):
			play(fallen + "_fall" if URGENCY.has(fallen) else "mob_down", 1.0, .5)
	elif hit:
		play("mob_hit", 1.0, -2.0)
