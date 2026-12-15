extends SceneTree

## Read the real mixer output through the Dummy driver. No sound device needed.
const Mixer := preload("res://audio/mixer.gd")
const Prefs := preload("res://ui/preferences.gd")
var bus := AudioEffectCapture.new()
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(what)


func _peak() -> float:
	var count := bus.get_frames_available()
	var peak := 0.0
	for sample in bus.get_buffer(count):
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	return peak


func _swarm_burst(audio: Mixer) -> void:
	# Capture BEFORE the safety limiter as well: a flat master peak can hide
	# severe clipping or dozens of phase-aligned voices in the source mix.
	for p in audio._pool:
		p.stop()
	await create_timer(.08).timeout
	var raw := AudioEffectCapture.new()
	raw.buffer_length = 1.0
	AudioServer.add_bus_effect(0, raw, 0)
	var view := {"mode":"campaign", "phase":"playing", "round":1, "wave":1,
			"tick":300, "monsters":[], "fighters":[{"hero":"storm"}]}
	var volley := [{"type":"explosion", "kind":"bomb"}]
	for i in 8:
		volley.append({"type":"crack"})
		volley.append({"type":"mob_hit", "kind":"ram"})
	for i in 16:
		volley.append({"type":"clash", "actor":0})
	volley.append({"type":"mob_down", "kind":"seer"})
	bus.clear_buffer()
	audio.record(volley, view)
	var voices := 0
	for p in audio._pool:
		voices += int(p.playing)
	await create_timer(.60).timeout
	var peak := 0.0
	for frame in raw.get_buffer(raw.get_frames_available()):
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	var final := _peak()
	print("PvE, %d eventos: %d vozes, pico bruto %.5f, final %.5f." % [volley.size(), voices, peak, final])
	_check(voices == 4, "Uma explosão, um estilhaço, um aparo e uma baixa")
	_check(peak > .04 and peak < .80, "Margem de pico antes do limitador")
	_check(final > .04 and final <= .845, "Rajada audível, dentro do teto de −1,5 dB")
	AudioServer.remove_bus_effect(0, 0)
	var cursor := audio._next
	var front := audio._front
	view.tick += 1
	audio.record(volley, view)
	_check(audio._next == cursor and audio._front == front, "Sem duplicatas entre ticks vizinhos")
	audio.record([{"type":"shoot", "actor":0, "kind":"normal"},
			{"type":"shoot", "actor":0, "kind":"drill"}], view)
	_check(audio._pool.any(func(p): return p.playing and p.stream == audio._cues.drill),
			"Flecha especial simultânea preservada")


func _last_cue(audio: Mixer, id: String) -> bool:
	var p := audio._pool[Mixer.VOICES - 4 + posmod(audio._front - 1, 4)]
	return p.playing and p.stream == audio._cues[id]


func _campaign(audio: Mixer) -> void:
	var mob := {"kind":"wisp", "id":1, "state":"idle"}
	var view := {"mode":"campaign", "phase":"playing", "round":2, "wave":1,
			"tick":400, "monsters":[mob], "fighters":[], "cleared":false}
	var signatures := {}
	for id in Mixer.CALLS:
		var pcm: PackedByteArray = audio._cues[id].data
		_check(not signatures.has(hash(pcm)), "Timbre próprio: " + id)
		signatures[hash(pcm)] = true
		_check(pcm.decode_s16(0) == 0 and absi(pcm.decode_s16(pcm.size() - 2)) < 32,
				"Envelope sem degrau: " + id)
	for kind in ["wisp", "ram", "seer", "queen"]:
		mob.kind = kind
		mob.state = "windup"
		view.tick += 60
		bus.clear_buffer()
		audio.record([], view)
		_check(_last_cue(audio, kind + "_call"), "Aviso sem outro evento: " + kind)
		var cursor := audio._front
		for i in 16:
			view.tick += 1
			audio.record([], view)
		_check(audio._front == cursor, "Aviso único por preparação: " + kind)
		await create_timer(.18).timeout
		_check(_peak() > .01, "Aviso chega ao driver: " + kind)
		mob.state = "idle"
		audio.record([{"type":"mob_down", "kind":kind}], view)
		_check(_last_cue(audio, kind + "_fall"), "Queda identificável: " + kind)
	view.tick += 60
	mob.state = "roar"
	view.monsters.append({"kind":"ram", "id":2, "state":"windup"})
	audio.record([], view)
	_check(_last_cue(audio, "queen_roar"), "Mudança de fase da rainha tem prioridade")
	audio.record([{"type":"kill", "cause":"monster"}], view)
	_check(_last_cue(audio, "ally_fall"), "Aliado abatido não soa como monstro")
	view.phase = "countdown"
	view.wave = 2
	var cursor := audio._next
	audio.record([{"type":"chest_spawn"}], view)
	_check(_last_cue(audio, "wave_clear") and audio._next == cursor, "Cadência em vez de baú")
	var front := audio._front
	audio.record([], view)
	_check(audio._front == front, "Não repetir cadência na contagem")
	view.phase = "roundover"
	audio.record([{"type":"round"}], view)
	_check(_last_cue(audio, "seal") and audio._next == cursor, "Fase selada sem jingle de Versus")
	view.phase = "matchover"
	view.cleared = true
	audio.record([{"type":"victory"}], view)
	_check(_last_cue(audio, "seal") and audio._next == cursor, "Vitória final")
	view.tick = 2
	view.cleared = false
	audio.record([], view)
	_check(_last_cue(audio, "defeat"), "Reinício e derrota por tempo, mesmo sem evento")
	view.mode = "versus"
	audio.record([{"type":"kill"}], view)
	_check(audio.is_cue(audio._pool[cursor].stream, "kill"), "Versus preserva seu efeito")


func _voice_policy(audio: Mixer) -> void:
	for p in audio._pool:
		p.stop()
	audio._next = 0
	# All 52 SFX banks load cleanly and expose distinct streams.
	_check(Mixer.SFX_BANKS.size() == 52, "Todos os 52 bancos de SFX carregados")
	for id in Mixer.SFX_BANKS:
		_check(not audio.streams_for(id).is_empty(), "Banco carregado: " + id)
	# Simultaneous jump + shoot fire on two distinct voices without queuing.
	var versus := {"mode":"versus", "phase":"playing", "map":"ice_hall",
			"fighters":[{"hero":"mizu", "id":0, "grounded":true, "alive":true},
			{"hero":"storm", "id":1, "grounded":true, "alive":true}]}
	audio.record([{"type":"jump", "actor":0}, {"type":"shoot", "actor":1, "kind":"normal"}], versus)
	_check(audio._pool[0].playing and audio._pool[1].playing, "Salto e disparo simultâneos em vozes distintas")
	_check(audio.is_cue(audio._pool[0].stream, "jump") and audio.is_cue(audio._pool[1].stream, "shoot"),
			"Salto e disparo preservam seus timbres")
	# Arrow-vs-arrow clash uses clash; melee parry uses parry; impact respects surface.
	for p in audio._pool:
		p.stop()
	audio._next = 0
	audio.record([{"type":"clash", "actor":0, "kind":"normal"},
			{"type":"clash", "actor":1, "kind":"melee"},
			{"type":"impact", "actor":0, "kind":"normal"}], versus)
	_check(audio.is_cue(audio._pool[0].stream, "clash"), "Choque entre flechas usa clash")
	_check(audio.is_cue(audio._pool[1].stream, "parry"), "Aparo com lâmina usa parry")
	_check(audio.is_cue(audio._pool[2].stream, "impact_ice"), "Impacto no gelo usa impact_ice")
	# Free voices are picked before stealing an active voice; protected cues survive saturation.
	for p in audio._pool:
		p.stop()
	audio._next = 0
	audio.play("kill")
	var kill_stream := audio._pool[0].stream
	audio.play("catch")
	var catch_stream := audio._pool[1].stream
	for i in 28:
		audio.play("jump")
	_check(audio._pool[0].playing and audio._pool[0].stream == kill_stream,
			"Eliminação protegida sob saturação de vozes")
	_check(audio._pool[1].playing and audio._pool[1].stream == catch_stream,
			"Captura protegida sob saturação de vozes")
	for p in audio._pool:
		p.stop()
	audio._next = 0


func _rea_banks(audio: Mixer) -> void:
	var versus := {"mode":"versus", "phase":"playing", "map":"forge",
			"fighters":[{"hero":"kazan", "id":0, "grounded":true, "alive":true},
			{"hero":"nyx", "id":1, "grounded":true, "alive":true}]}
	var routes := [
		[{"type":"shoot", "actor":0, "kind":"laser"}, "laser_shot", 1],
		[{"type":"impact", "actor":0, "kind":"laser"}, "laser_bounce", 0],
		[{"type":"bramble", "actor":0, "kind":"bramble"}, "bramble_grow", 0],
		[{"type":"prism", "actor":0, "kind":"prism"}, "prism_lock", 0],
		[{"type":"prism_break", "actor":0, "kind":"prism"}, "prism_shatter", 0],
		[{"type":"impact", "actor":0, "kind":"trigger"}, "trigger_beep", 0],
		[{"type":"explosion", "actor":0, "kind":"trigger"}, "trigger_boom", 0],
		[{"type":"flap", "actor":0}, "wings_flap", 0],
		[{"type":"orb", "actor":0, "kind":"time_orb"}, "orb_time", 0],
		[{"type":"orb", "actor":0, "kind":"dark_orb"}, "orb_dark", 0],
		[{"type":"orb", "actor":0, "kind":"lava_orb"}, "orb_lava", 0],
		[{"type":"orb", "actor":0, "kind":"space_orb"}, "orb_space", 0],
		[{"type":"orb", "actor":0, "kind":"chaos_orb"}, "orb_chaos", 0],
		[{"type":"boost", "actor":0, "kind":"jump_pad"}, "jump_pad", 0],
		[{"type":"icicle_fall", "actor":-1}, "icicle_fall", 0],
		[{"type":"switch_toggle", "actor":-1}, "switch_toggle", 0],
		[{"type":"revive", "actor":0, "target":1}, "revive_chime", 0],
		[{"type":"mob_down", "actor":0, "kind":"target"}, "trial_target", 0],
	]
	for entry: Array in routes:
		for p in audio._pool:
			p.stop()
		audio._next = 0
		audio.record([entry[0]], versus)
		var slot: int = entry[2]
		_check(audio._pool[slot].playing and audio.is_cue(audio._pool[slot].stream, entry[1]),
				"Rota REA usa banco dedicado: " + String(entry[1]))
	# Trials victory plays medal_win; new Dark World bosses roar with boss_roar.
	for p in audio._pool:
		p.stop()
	audio._next = 0
	var trial_view := {"mode":"trials", "phase":"matchover", "map":"moss", "fighters":[{"hero":"mizu", "id":0, "grounded":true, "alive":true}]}
	audio.record([{"type":"victory", "actor":0}], trial_view)
	_check(audio._pool[0].playing and audio.is_cue(audio._pool[0].stream, "medal_win"),
			"Vitória nas Provas toca medal_win")
	for p in audio._pool:
		p.stop()
	audio._next = 0
	var boss_view := {"mode":"dark_world", "phase":"playing", "round":1, "wave":1, "tick":900,
			"monsters":[{"kind":"king_reaper", "id":77, "state":"roar"}], "fighters":[]}
	audio.record([], boss_view)
	_check(audio._pool[0].playing and audio.is_cue(audio._pool[0].stream, "boss_roar"),
			"Novo chefe em fase roar toca boss_roar")
	# Decisive REA cues survive combat voice saturation.
	for p in audio._pool:
		p.stop()
	audio._next = 0
	audio.play("boss_roar")
	var roar_stream := audio._pool[0].stream
	audio.play("revive_chime")
	var rev_stream := audio._pool[1].stream
	audio.play("orb_chaos")
	var chaos_stream := audio._pool[2].stream
	for i in 28:
		audio.play("wings_flap")
	_check(audio._pool[0].playing and audio._pool[0].stream == roar_stream,
			"boss_roar protegido sob saturação de vozes")
	_check(audio._pool[1].playing and audio._pool[1].stream == rev_stream,
			"revive_chime protegido sob saturação de vozes")
	_check(audio._pool[2].playing and audio._pool[2].stream == chaos_stream,
			"orb_chaos protegido sob saturação de vozes")
	# Every new Ogg bank produces audible non-clipping signal through the real mixer.
	var new_banks := [
		"laser_shot", "laser_bounce", "bramble_grow", "prism_lock", "prism_shatter",
		"trigger_beep", "trigger_boom", "wings_flap", "orb_time", "orb_dark",
		"orb_lava", "orb_space", "orb_chaos", "jump_pad", "icicle_fall",
		"switch_toggle", "revive_chime", "trial_target", "medal_win", "boss_roar",
	]
	for p in audio._pool:
		p.stop()
	audio._next = 0
	for id: String in new_banks:
		bus.clear_buffer()
		audio.play(id)
		await create_timer(.12).timeout
		var pk := _peak()
		_check(pk > .008 and pk <= 1.0, "Novo banco Ogg audível e limpo: " + id)
		for p in audio._pool:
			p.stop()
	audio._next = 0


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		printerr("Use --headless para o teste de áudio")
		quit(2)
		return
	var before := AudioServer.get_bus_effect_count(0)
	var audio := Mixer.new()
	root.add_child(audio)
	var prefs := Prefs.DEFAULTS.duplicate()
	audio.apply(prefs)
	bus.buffer_length = 2.0
	AudioServer.add_bus_effect(0, bus)
	await create_timer(.85).timeout
	_check(audio._music.playing and audio._music.stream.loop, "Faixa em repetição")
	var title_peak := _peak()
	_check(title_peak > .0001, "Música no título")
	var low := audio._music.volume_db
	audio.set_quiet(false)
	await create_timer(.32).timeout
	_check(audio._music.volume_db > low, "Elevar a música na partida")
	var music_peak := _peak()
	prefs.music = 0
	audio.apply(prefs)
	await create_timer(1.1).timeout
	bus.clear_buffer()
	await create_timer(.12).timeout
	var silence := _peak()
	_check(audio._music.stream_paused and silence == 0.0, "Volume da música em zero")
	audio.play("navigate")
	audio.play("mizu_shoot")
	audio.play("storm_dash")
	audio.play("jump")
	audio.play("kill")
	audio.play("storm_ult")
	audio.play("clash")
	audio.play("impact")
	await create_timer(.64).timeout
	var burst := _peak()
	_check(burst > .01, "Efeitos audíveis sem música")
	_check(burst <= 1.0, "Pico do conjunto de efeitos")
	for hero in ["mizu", "storm", "kazan", "nyx"]:
		bus.clear_buffer()
		audio.record([{"type":"ult","actor":0}], {"fighters":[{"hero":hero}]})
		await create_timer(.52).timeout
		var peak := _peak()
		_check(peak > .01 and peak <= 1.0, "Poder audível: " + hero)
	prefs.sfx = 10
	audio.apply(prefs)
	await _swarm_burst(audio)
	await _campaign(audio)
	_voice_policy(audio)
	await _rea_banks(audio)
	var cursor := audio._next
	var front := audio._front
	prefs.muted = true
	audio.apply(prefs)
	audio.play("start")
	audio.play("queen_call")
	_check(AudioServer.is_bus_mute(0) and audio._next == cursor and audio._front == front,
			"Silêncio bloqueia novos efeitos")
	prefs.muted = false
	prefs.music = 4
	audio.apply(prefs)
	_check(not audio._music.stream_paused and not AudioServer.is_bus_mute(0), "Retomar áudio")
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	audio.free()
	await create_timer(.45).timeout
	_check(AudioServer.get_bus_effect_count(0) == before, "Remover o limitador no encerramento")
	print("Áudio: %d verificações, %d falhas. Picos lineares título %.5f, jogo %.5f, silêncio %.5f, efeitos %.5f." %
		[checks, failures, title_peak, music_peak, silence, burst])
	quit(1 if failures else 0)
