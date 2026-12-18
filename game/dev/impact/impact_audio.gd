extends Node

## Isolated procedural SFX synthesizer for Modo Dev "Protótipo Impacto".
## 100% original PCM cues generated deterministically at runtime. Respects
## prefs (sfx volume, muted) and --smoke without modifying game/audio/mixer.gd.
const MIX_RATE := 22050
const VOICES := 8
const GAIN := {
	"arrow_hit": -9.0,
	"melee_hit": -9.5,
	"fatal_accent": -9.5,
	"catch_sig": -9.8,
	"catch_perfect": -9.0,
	"unarmed_victory": -9.5,
}
const STEREO_BANKS := {
	"arrow_hit": [
		"res://dev/impact/sfx/arrow_hit_1.ogg",
		"res://dev/impact/sfx/arrow_hit_2.ogg",
	],
	"melee_hit": [
		"res://dev/impact/sfx/melee_hit_1.ogg",
		"res://dev/impact/sfx/melee_hit_2.ogg",
	],
	"fatal_accent": ["res://dev/impact/sfx/fatal_accent.ogg"],
	"catch_sig": ["res://dev/impact/sfx/catch_sig.ogg"],
	"catch_perfect": ["res://dev/impact/sfx/catch_perfect.ogg"],
	"unarmed_victory": ["res://dev/impact/sfx/unarmed_victory.ogg"],
}
const JITTER := {
	"arrow_hit": 0.035,
	"melee_hit": 0.03,
}

var _pool: Array[AudioStreamPlayer] = []
var _banks := {}
var _cues := {}
var _last_pick := {}
var _next := 0
var _sfx := 0.0
var _silent := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_silent = "--smoke" in OS.get_cmdline_user_args()
	if _silent:
		return
	_build_cues()
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)


func _exit_tree() -> void:
	shutdown()


func shutdown() -> void:
	if _silent:
		return
	_silent = true
	for p in _pool:
		p.stop()
		p.stream = null


func apply(prefs: Dictionary) -> void:
	_sfx = 0.0 if prefs.get("muted", false) else float(prefs.get("sfx", 8)) * 0.1


func streams_for(id: String) -> Array:
	if _banks.has(id):
		return _banks[id]
	if _cues.has(id):
		return [_cues[id]]
	return []


func is_cue(stream: AudioStream, id: String) -> bool:
	return stream != null and stream in streams_for(id)


func play_packet(items: Array) -> void:
	if _silent or _sfx <= 0.001 or items.is_empty():
		return
	for item: Dictionary in items:
		play(str(item.get("cue", "")), float(item.get("pitch", 1.0)), float(item.get("gain", 0.0)))


func play(id: String, pitch := 1.0, gain := 0.0) -> void:
	if _silent or _sfx <= 0.001 or not _cues.has(id) or _pool.is_empty():
		return
	var slot := _select_voice()
	var player := _pool[slot]
	_next = (slot + 1) % _pool.size()
	var jitter: float = JITTER.get(id, 0.0)
	var final_pitch := pitch * (1.0 + _rng.randf_range(-jitter, jitter)) if jitter > 0.0 else pitch
	player.stream = _pick_stream(id)
	player.pitch_scale = maxf(0.25, final_pitch)
	player.volume_db = float(GAIN.get(id, -12.0)) + gain + linear_to_db(_sfx)
	player.play()


func _select_voice() -> int:
	for offset in _pool.size():
		var idx := (_next + offset) % _pool.size()
		if not _pool[idx].playing:
			return idx
	return _next


func _pick_stream(id: String) -> AudioStream:
	if not _banks.has(id):
		return _cues[id]
	var list: Array = _banks[id]
	if list.size() <= 1:
		return list[0]
	var prev: int = _last_pick.get(id, -1)
	var idx := _rng.randi_range(0, list.size() - 1)
	if idx == prev:
		idx = (idx + 1) % list.size()
	_last_pick[id] = idx
	return list[idx]


func _build_cues() -> void:
	for id: String in STEREO_BANKS:
		var loaded: Array = []
		for path: String in STEREO_BANKS[id]:
			if ResourceLoader.exists(path):
				var st: AudioStream = load(path)
				if st != null:
					loaded.append(st)
		if not loaded.is_empty():
			if loaded.size() > 1:
				_banks[id] = loaded
			_cues[id] = loaded[0]
	if not _cues.has("arrow_hit"):
		var hit_a := _synth_arrow_hit(6415, 1.0)
		var hit_b := _synth_arrow_hit(6429, 1.055)
		_banks["arrow_hit"] = [hit_a, hit_b]
		_cues["arrow_hit"] = hit_a
	if not _cues.has("melee_hit"):
		_cues["melee_hit"] = _synth_melee_hit(6443)
	if not _cues.has("fatal_accent"):
		_cues["fatal_accent"] = _synth_fatal_accent()
	if not _cues.has("catch_sig"):
		_cues["catch_sig"] = _synth_catch(false)
	if not _cues.has("catch_perfect"):
		_cues["catch_perfect"] = _synth_catch(true)
	if not _cues.has("unarmed_victory"):
		_cues["unarmed_victory"] = _synth_unarmed_victory()


## Crisp, punchy arrow-on-target impact: short piercing bite + tight kinetic
## body punch + dry woody-steel shaft resonance. Distinct from bow release,
## sword/fist melee and stone/ice wall impact.
static func _synth_arrow_hit(seed_val: int, ratio: float) -> AudioStreamWAV:
	var dur := 0.165
	var n := int(dur * MIX_RATE)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var ph_body := 0.0
	var ph_bite := 0.0
	var ph_wood := 0.0
	var hp_prev := 0.0
	var lp_prev := 0.0
	for i in n:
		var sec := float(i) / MIX_RATE
		var t := sec / dur
		# 1. Crisp piercing bite transient (0..14 ms): high-passed micro-snap + metallic ping.
		var raw_noise := rng.randf_range(-1.0, 1.0)
		var hp := raw_noise - hp_prev * 0.72
		hp_prev = raw_noise
		lp_prev = lerpf(lp_prev, hp, 0.45)
		var bite_env := exp(-sec * 210.0) * minf(1.0, float(i) / 10.0)
		ph_bite += TAU * lerpf(2350.0 * ratio, 1380.0 * ratio, minf(1.0, sec / 0.025)) / MIX_RATE
		var bite := (lp_prev * 0.62 + sin(ph_bite) * 0.48 + sin(ph_bite * 1.51) * 0.22) * bite_env

		# 2. Firm kinetic thud (0..65 ms): rapid pitch-drop punch.
		var body_env := exp(-sec * 46.0) * minf(1.0, float(i) / 18.0)
		var body_hz := lerpf(255.0 * ratio, 68.0, minf(1.0, pow(sec / 0.055, 0.55)))
		ph_body += TAU * body_hz / MIX_RATE
		var body := (sin(ph_body) * 0.85 + sin(ph_body * 2.02) * 0.20) * body_env

		# 3. Woody-steel shaft stop resonance (10..150 ms).
		var wood_env := exp(-sec * 24.0) * minf(1.0, float(i) / 36.0)
		var wood_hz := lerpf(920.0 * ratio, 590.0 * ratio, minf(1.0, sec / 0.11))
		ph_wood += TAU * wood_hz / MIX_RATE
		var wood := (sin(ph_wood) * 0.36 + sin(ph_wood * 2.68) * 0.14) * wood_env

		var tail_fade := 1.0 - smoothstep(0.82, 1.0, t)
		mix[i] = (bite * 0.78 + body * 0.92 + wood * 0.42) * tail_fade
	return _encode_pcm(mix, 27600.0)


## Tight close-combat hit confirmation distinct from arrow pierce.
static func _synth_melee_hit(seed_val: int) -> AudioStreamWAV:
	var dur := 0.14
	var n := int(dur * MIX_RATE)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var ph_lo := 0.0
	var ph_mid := 0.0
	var lp := 0.0
	for i in n:
		var sec := float(i) / MIX_RATE
		var t := sec / dur
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.32)
		var snap := lp * exp(-sec * 165.0) * minf(1.0, float(i) / 12.0)
		ph_lo += TAU * lerpf(195.0, 54.0, minf(1.0, pow(sec / 0.06, 0.6))) / MIX_RATE
		ph_mid += TAU * lerpf(780.0, 340.0, minf(1.0, sec / 0.08)) / MIX_RATE
		var atk := minf(1.0, float(i) / 16.0)
		var lo := sin(ph_lo) * exp(-sec * 36.0) * atk
		var mid := (sin(ph_mid) * 0.45 + sin(ph_mid * 1.49) * 0.22) * exp(-sec * 52.0) * atk
		var tail_fade := 1.0 - smoothstep(0.80, 1.0, t)
		mix[i] = (lo * 0.95 + mid * 0.45 + snap * 0.58) * tail_fade
	return _encode_pcm(mix, 26800.0)


## Brief controlled low-fifth punctuation for round-ending fatal blow.
static func _synth_fatal_accent() -> AudioStreamWAV:
	var dur := 0.34
	var n := int(dur * MIX_RATE)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var ph_sub := 0.0
	var ph_root := 0.0
	var ph_fifth := 0.0
	for i in n:
		var sec := float(i) / MIX_RATE
		var t := sec / dur
		var atk := minf(1.0, float(i) / 88.0)
		var sub_hz := lerpf(126.0, 48.0, minf(1.0, pow(sec / 0.22, 0.65)))
		ph_sub += TAU * sub_hz / MIX_RATE
		ph_root += TAU * 196.0 / MIX_RATE
		ph_fifth += TAU * 293.66 / MIX_RATE
		var sub := sin(ph_sub) * exp(-sec * 7.8)
		var chord := (sin(ph_root) * 0.42 + sin(ph_fifth) * 0.34 + sin(ph_fifth * 2.0) * 0.12) * exp(-sec * 11.5)
		var tail_fade := 1.0 - smoothstep(0.78, 1.0, t)
		mix[i] = (sub * 0.78 + chord * 0.52) * atk * tail_fade
	return _encode_pcm(mix, 26000.0)


## Distinct arrow-catch signature: tight snatch transient + crystalline rising lock.
## Twitch catches (perfect == true) add an extra radiant high-octave bell shimmer.
static func _synth_catch(perfect: bool) -> AudioStreamWAV:
	var dur := 0.26 if perfect else 0.19
	var n := int(dur * MIX_RATE)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6481 if perfect else 6469
	var ph_a := 0.0
	var ph_b := 0.0
	var ph_c := 0.0
	var hp_prev := 0.0
	for i in n:
		var sec := float(i) / MIX_RATE
		var t := sec / dur
		# Tight snatch grab transient (0..10 ms).
		var raw := rng.randf_range(-1.0, 1.0)
		var hp := raw - hp_prev * 0.65
		hp_prev = raw
		var grab := hp * exp(-sec * 240.0) * minf(1.0, float(i) / 8.0) * 0.55

		# Rising crystalline lock (740 Hz -> 1110 Hz perfect fifth).
		ph_a += TAU * 740.0 / MIX_RATE
		var env_a := exp(-sec * 20.0) * minf(1.0, float(i) / 20.0)
		var tone_a := (sin(ph_a) + 0.32 * sin(ph_a * 2.71) * env_a) * env_a * 0.65

		var sec_b := maxf(0.0, sec - 0.022)
		ph_b += TAU * 1108.73 / MIX_RATE
		var env_b := (exp(-sec_b * 16.0) * minf(1.0, sec_b / 0.004)) if sec >= 0.022 else 0.0
		var tone_b := (sin(ph_b) + 0.28 * sin(ph_b * 2.71) * env_b) * env_b * 0.72

		var tone_c := 0.0
		if perfect and sec >= 0.052:
			var sec_c := sec - 0.052
			ph_c += TAU * 1479.98 / MIX_RATE
			var env_c := exp(-sec_c * 12.5) * minf(1.0, sec_c / 0.005)
			tone_c = (sin(ph_c) + 0.34 * sin(ph_c * 2.0) * env_c + 0.16 * sin(ph_c * 3.01) * env_c) * env_c * 0.70

		var tail_fade := 1.0 - smoothstep(0.80, 1.0, t)
		mix[i] = (grab + tone_a + tone_b + tone_c) * tail_fade
	return _encode_pcm(mix, 27200.0)


## Special round-victory stinger for winning with an EMPTY QUIVER ("Sem Flechas"):
## crisp percussive double-tap + bold ascending heroic D-major pluck/bell cadence.
static func _synth_unarmed_victory() -> AudioStreamWAV:
	var dur := 0.48
	var n := int(dur * MIX_RATE)
	var mix := PackedFloat32Array()
	mix.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6499
	# [onset_sec, duration_sec, freq_hz, level, voice_kind]
	var notes := [
		[0.000, 0.16, 293.66, 0.58, "pluck"],  # D4
		[0.055, 0.20, 440.00, 0.64, "pluck"],  # A4
		[0.115, 0.28, 587.33, 0.72, "bell"],   # D5
		[0.175, 0.30, 739.99, 0.68, "bell"],   # F#5
	]
	# Crisp dry empty-quiver double-snap percussion at 0 ms & 55 ms.
	for tap_sec: float in [0.0, 0.055]:
		var start := roundi(tap_sec * MIX_RATE)
		var len_s := mini(n - start, roundi(0.032 * MIX_RATE))
		var ph := 0.0
		var hp := 0.0
		for i in len_s:
			var sec := float(i) / MIX_RATE
			var raw := rng.randf_range(-1.0, 1.0)
			var crisp := raw - hp * 0.70
			hp = raw
			ph += TAU * lerpf(620.0, 290.0, sec / 0.032) / MIX_RATE
			var env := exp(-sec * 135.0) * minf(1.0, float(i) / 10.0)
			mix[start + i] += (sin(ph) * 0.55 + crisp * 0.45) * env * 0.65
	for part: Array in notes:
		var offset := roundi(float(part[0]) * MIX_RATE)
		var length := mini(n - offset, roundi(float(part[1]) * MIX_RATE))
		var hz: float = part[2]
		var lvl: float = part[3]
		var voice: String = part[4]
		var ph := 0.0
		for i in length:
			var t := float(i) / float(maxi(1, length))
			ph += TAU * hz / MIX_RATE
			var atk := minf(1.0, float(i) / 28.0)
			var decay := (1.0 - t) * (1.0 - t) if voice == "pluck" else pow(1.0 - t, 1.65)
			var tone := sin(ph)
			if voice == "pluck":
				tone += decay * (0.48 * sin(ph * 2.0) + 0.26 * sin(ph * 3.0))
			else:
				tone += decay * (0.36 * sin(ph * 2.0) + 0.22 * sin(ph * 2.75))
			mix[offset + i] += tone * atk * decay * lvl
	for i in n:
		var t := float(i) / float(n)
		mix[i] *= 1.0 - smoothstep(0.84, 1.0, t)
	return _encode_pcm(mix, 27200.0)


static func _encode_pcm(mix: PackedFloat32Array, scale: float) -> AudioStreamWAV:
	var peak := 0.001
	for sample in mix:
		peak = maxf(peak, absf(sample))
	var wave := AudioStreamWAV.new()
	wave.mix_rate = MIX_RATE
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var data := PackedByteArray()
	data.resize(mix.size() * 2)
	for i in mix.size():
		data.encode_s16(i * 2, clampi(roundi(mix[i] * scale / peak), -32767, 32767))
	wave.data = data
	return wave
