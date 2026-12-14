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
	var tsuki := {"fighters":[{"hero":"tsuki"}]}
	for event in ["ult","thread"]:
		bus.clear_buffer()
		audio.record([{"type":event,"actor":0}], tsuki)
		await create_timer(.52).timeout
		var peak := _peak()
		_check(peak > .01 and peak <= 1.0, "Fio Lunar audível: " + event)
	var cursor := audio._next
	prefs.muted = true
	audio.apply(prefs)
	audio.play("start")
	_check(AudioServer.is_bus_mute(0) and audio._next == cursor, "Silêncio bloqueia novos efeitos")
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
