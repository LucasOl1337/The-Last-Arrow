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
	_check(Mixer.SFX_BANKS.size() == 37 + 4, "37 bancos base e 4 do corvo carregados")
	for id in Mixer.SFX_BANKS:
		_check(not audio.streams_for(id).is_empty(), "Banco carregado: " + id)
	_check(Mixer.CLIPS.size() == 11 + 4, "11 clipes principais de herói e 4 do corvo carregados")
	for id in Mixer.CLIPS:
		_check(audio.is_cue(Mixer.CLIPS[id], id), "Clipe autoral ativo: " + id)
	_check(not Mixer.SFX_BANKS.has("chest_spawn") and audio.streams_for("chest_spawn").is_empty(),
			"Aparecimento de baú não registra banco de áudio")
	# Simultaneous jump + shoot fire on two distinct voices without queuing.
	var versus := {"mode":"versus", "phase":"playing", "map":"ice_hall",
			"fighters":[{"hero":"mizu", "id":0, "grounded":true, "alive":true},
			{"hero":"storm", "id":1, "grounded":true, "alive":true}]}
	audio.record([{"type":"jump", "actor":0}, {"type":"shoot", "actor":1, "kind":"normal"}], versus)
	_check(audio._pool[0].playing and audio._pool[1].playing, "Salto e disparo simultâneos em vozes distintas")
	_check(audio.is_cue(audio._pool[0].stream, "jump") and audio.is_cue(audio._pool[1].stream, "shoot"),
			"Salto e disparo preservam seus timbres")
	_check(audio.is_cue(audio._pool[1].stream, "storm_shoot"),
			"Disparo de Storm Dragon usa banco estéreo próprio")
	# Hero combat banks (shoot, dash, melee) keep distinct stereo hero assets.
	for p in audio._pool:
		p.stop()
	audio._next = 0
	audio.record([{"type":"shoot", "actor":0, "kind":"normal"},
			{"type":"dash", "actor":0}, {"type":"melee", "actor":0},
			{"type":"dash", "actor":1}, {"type":"melee", "actor":1}], versus)
	_check(audio.is_cue(audio._pool[0].stream, "mizu_shoot"), "Disparo de Mizu usa banco estéreo Lâmina & Vento")
	_check(audio.is_cue(audio._pool[1].stream, "mizu_dash"), "Dash de Mizu usa banco estéreo Lâmina & Vento")
	_check(audio.is_cue(audio._pool[2].stream, "mizu_melee"), "Golpe de Mizu usa banco estéreo Lâmina & Vento")
	_check(Mixer.CLIPS.mizu_melee != Mixer.CLIPS.mizu_shoot,
			"Ataque básico da espada de Mizu é distinto do som de flecha")
	_check(audio.is_cue(audio._pool[3].stream, "storm_dash"), "Dash de Storm Dragon usa banco estéreo próprio")
	_check(audio.is_cue(audio._pool[4].stream, "storm_melee"), "Golpe de Storm Dragon usa banco estéreo próprio")
	# Distinct melee & weapon cues for Cavaleiro Negro (greatsword + crossbow + armored dash + fury).
	var dev_view := {"mode":"versus", "phase":"playing", "map":"eclipse_1",
			"fighters":[{"hero":"mizu", "id":0, "grounded":true, "alive":true},
			{"hero":"knight", "id":1, "grounded":true, "alive":true}]}
	for p in audio._pool:
		p.stop()
	audio._next = 0
	audio.record([{"type":"melee", "actor":1}, {"type":"shoot", "actor":1, "kind":"normal"},
			{"type":"dash", "actor":1}, {"type":"ult", "actor":1}], dev_view)
	_check(audio.is_cue(audio._pool[0].stream, "knight_melee"), "Golpe do Cavaleiro usa som próprio de espada colossal")
	_check(audio.is_cue(audio._pool[1].stream, "knight_shoot"), "Disparo do Cavaleiro usa som próprio de besta mecânica")
	_check(audio.is_cue(audio._pool[2].stream, "knight_dash"), "Dash do Cavaleiro usa som próprio de avanço blindado")
	_check(audio.is_cue(audio._pool[3].stream, "knight_ult"), "Fúria do Cavaleiro usa som próprio de ativação")
	_check(Mixer.CLIPS.mizu_melee != Mixer.CLIPS.storm_melee and Mixer.CLIPS.mizu_melee != Mixer.CLIPS.knight_melee,
			"Cada arma corpo a corpo tem seu próprio timbre distinto")
	dev_view.fighters[1].hero = "itachi_astra"
	for p in audio._pool:
		p.stop()
	audio._next = 0
	for action in ["shoot", "dash", "melee", "ult"]:
		var slot := audio._next
		audio.record([{"type":action, "actor":1, "kind":"normal"}], dev_view)
		_check(audio.is_cue(audio._pool[slot].stream, "itachi_astra_" + action), "Som exclusivo: " + action)
	# Distinct stereo cues for Itachi · Neon (kunai throw + crow dash + tanto melee + Tsukuyomi ult).
	dev_view.fighters[1].hero = "itachi_neon"
	for p in audio._pool:
		p.stop()
	audio._next = 0
	for action in ["shoot", "dash", "melee", "ult"]:
		var slot := audio._next
		audio.record([{"type":action, "actor":1, "kind":"normal"}], dev_view)
		_check(audio.is_cue(audio._pool[slot].stream, "itachi_neon_" + action), "Som exclusivo Itachi · Neon: " + action)
	# Distinct stereo cues for Itachi · Opus 5.5 (kunai + crow dash + tanto melee + Tsukuyomi Carmesim).
	dev_view.fighters[1].hero = "itachi_opus"
	for p in audio._pool:
		p.stop()
	audio._next = 0
	for action in ["shoot", "dash", "melee", "ult"]:
		var slot := audio._next
		audio.record([{"type":action, "actor":1, "kind":"normal"}], dev_view)
		_check(audio.is_cue(audio._pool[slot].stream, "itachi_opus_" + action), "Som exclusivo Itachi · Opus 5.5: " + action)
	# Chest spawn emits no sound in versus (visual/sim event only), while chest_open still plays.
	for p in audio._pool:
		p.stop()
	audio._next = 0
	audio.record([{"type":"chest_spawn", "actor":-1}], versus)
	audio.play("chest_spawn")
	_check(not audio._pool.any(func(p): return p.playing) and audio._next == 0,
			"Aparecimento do baú é silencioso no mixer")
	audio.record([{"type":"chest_open", "actor":0, "kind":"bomb"}], versus)
	_check(audio._pool[0].playing and audio.is_cue(audio._pool[0].stream, "chest_open"),
			"Abertura de baú preserva efeito sonoro")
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


func _dev_sfx_kits(audio: Mixer) -> void:
	var kits := ["lol_yasuo", "lol_agua", "lol_sombra", "lol_arcade"]
	var mizu_view := {"mode":"versus", "phase":"playing", "map":"ice_hall",
			"fighters":[{"hero":"mizu", "id":0, "grounded":true, "alive":true}]}
	for kit in kits:
		audio.set_dev_sfx_kit(kit)
		_check(audio.dev_sfx_kit() == kit, "Kit SFX ativo: " + kit)
		for cue in Mixer.DEV_SFX_COUNTS:
			_check(audio._dev_banks.has(cue) and audio._dev_banks[cue].size() == Mixer.DEV_SFX_COUNTS[cue],
					"Banco Dev completo: %s/%s" % [kit, cue])
		for p in audio._pool:
			p.stop()
		audio._next = 0
		bus.clear_buffer()
		audio.record([{"type":"melee", "actor":0}, {"type":"ult", "actor":0},
				{"type":"shoot", "actor":0, "kind":"normal"}, {"type":"pickup", "actor":0}], mizu_view)
		_check(audio._pool[0].stream != Mixer.CLIPS.mizu_melee, "Kit %s substitui mizu_melee" % kit)
		_check(audio._pool[1].stream not in Mixer.SFX_BANKS.mizu_ult, "Kit %s substitui mizu_ult" % kit)
		_check(audio._pool[2].stream != Mixer.CLIPS.mizu_shoot, "Kit %s substitui mizu_shoot" % kit)
		await create_timer(.35).timeout
		var peak := _peak()
		_check(peak > .01 and peak <= .95, "Kit %s audível sem clipping (pico %.3f)" % [kit, peak])
	audio.set_dev_sfx_kit("atual")
	_check(audio.dev_sfx_kit() == "atual" and audio._dev_banks.is_empty(), "Voltar ao kit atual restaura áudio oficial")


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
	audio.play("mizu_melee")
	audio.play("storm_shoot")
	audio.play("storm_melee")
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
	# Confirm chest_spawn stays completely silent in the audio driver too.
	for p in audio._pool:
		p.stop()
	await create_timer(.18).timeout
	bus.clear_buffer()
	audio.record([{"type":"chest_spawn", "actor":-1}], {"mode":"versus", "phase":"playing", "map":"ice_hall", "fighters":[]})
	await create_timer(.14).timeout
	_check(_peak() == 0.0, "Aparecimento do baú produz silêncio absoluto no driver")
	for hero in ["mizu", "storm"]:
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
	await _dev_sfx_kits(audio)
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
