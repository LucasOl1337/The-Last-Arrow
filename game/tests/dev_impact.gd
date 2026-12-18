extends SceneTree

## Comprehensive automated suite for Modo Dev "Protótipo Impacto":
## - A/B toggle (Pause -> Testes rápidos via gamepad + keyboard shortcut) & official mode isolation
## - Directional particles following real arrow / melee / stomp / surface vectors
## - Perfect catch (twitch) vs dodge catch signatures
## - Round-ending fatal blow slow-motion, 2-4% anchored zoom, hitstop preservation, fixed HUD, robust reset
## - Intermediate death in 3P/4P (zero slow-mo / zero zoom for remaining fighters)
## - Round victory WITHOUT ARROWS ("Sem Flechas") vs hitting the last arrow & anti-false-positives
## - Procedural SFX mix, distinctiveness vs shots/weapons, volume and mute compliance
## - Bit-for-bit simulation invariance (rules, physics, hitboxes, inputs, score, duration untouched)
const Arena := preload("res://sim/arena.gd")
const Maps := preload("res://sim/maps.gd")
const R := preload("res://sim/rules.gd")
const Main := preload("res://main.gd")
const Mixer := preload("res://audio/mixer.gd")
const Prefs := preload("res://ui/preferences.gd")
const ImpactController := preload("res://dev/impact/impact_controller.gd")
const ImpactFx := preload("res://dev/impact/impact_fx.gd")
const ImpactAudio := preload("res://dev/impact/impact_audio.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FALHA [Impacto]: ", msg)


func _run() -> void:
	_test_zoom_math_and_clipping()
	_test_directional_vectors()
	_test_catch_signature()
	_test_intermediate_death_3p_4p()
	_test_unarmed_victory_vs_last_arrow()
	_test_sim_invariance()
	await process_frame
	await _test_impact_audio_mix()
	await _test_ab_gamepad_fatal_and_reset()
	print("Protótipo Impacto: %d verificações, %d falhas." % [checks, failures])
	quit(0 if failures == 0 else 1)


func _make_playing_arena(humans := 2, bots := 0, chars := ["mizu", "storm"], map_id := "eclipse_1", seed_val := 17) -> Arena:
	var a := Arena.new()
	a.setup({"humans": humans, "bots": bots, "characters": chars, "map": map_id, "mode": "versus", "target": 5, "seed": seed_val})
	for _i in R.COUNTDOWN:
		a.step([])
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
		f.vel = Vector2.ZERO
		f.grounded = true
	return a


func _test_zoom_math_and_clipping() -> void:
	_check(ImpactController.ZOOM_PEAK >= 1.02 and ImpactController.ZOOM_PEAK <= 1.04,
		"Zoom de referência dentro de 2-4%% (%.3f)" % ImpactController.ZOOM_PEAK)
	_check(ImpactController.compute_zoom_transform(1.0, Vector2(800, 450)) == Transform2D.IDENTITY,
		"Zoom 1.0 retorna Transform2D.IDENTITY")
	var test_anchors := [
		Vector2(800, 450), Vector2(12, 450), Vector2(1588, 450),
		Vector2(800, 14), Vector2(800, 886), Vector2(10, 10), Vector2(1590, 890),
	]
	for anchor: Vector2 in test_anchors:
		var xf := ImpactController.compute_zoom_transform(ImpactController.ZOOM_PEAK, anchor)
		var mapped_anchor := xf * anchor
		var tl := xf * Vector2.ZERO
		var br := xf * Vector2(Maps.WIDTH, Maps.HEIGHT)
		_check(mapped_anchor.distance_to(anchor) < 0.01, "Zoom ancorado exatamente no impacto %s" % anchor)
		_check(tl.x <= 0.001 and tl.y <= 0.001 and br.x >= Maps.WIDTH - 0.001 and br.y >= Maps.HEIGHT - 0.001,
			"Sem bordas pretas nem recorte no extremo %s" % anchor)


func _test_directional_vectors() -> void:
	# Arrow shots at multiple angles -> directional FX vector aligns with real arrow velocity.
	var shots := [
		{"from": Vector2(120, 768), "to": Vector2(280, 768), "aim": Vector2.RIGHT, "label": "direita"},
		{"from": Vector2(380, 768), "to": Vector2(220, 768), "aim": Vector2.LEFT, "label": "esquerda"},
		{"from": Vector2(560, 260), "to": Vector2(700, 360), "aim": Vector2(1, 0.72).normalized(), "label": "diag_baixo_dir"},
		{"from": Vector2(920, 360), "to": Vector2(780, 250), "aim": Vector2(-1, -0.8).normalized(), "label": "diag_cima_esq"},
	]
	for s: Dictionary in shots:
		var a := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 9)
		var ic := ImpactController.new()
		ic.enabled = true
		var p0: Dictionary = a.state.fighters[0]
		var p1: Dictionary = a.state.fighters[1]
		p0.pos = s.from
		p1.pos = s.to
		p0.grounded = s.from.y >= 768.0
		p1.grounded = s.to.y >= 768.0
		p0.facing = 1 if s.aim.x >= 0 else -1
		ic.observe([], a.state, true)
		# Shoot arrow toward rival
		a.step([{"shoot": true, "aim": s.aim}, {}])
		ic.observe(a.events, a.state, true)
		var hit_dir := Vector2.ZERO
		var expected_dir := Vector2.ZERO
		var saw_arrow_fx := false
		var saw_arrow_audio := false
		for _t in 60:
			if not p1.grounded:
				p1.pos = s.to
				p1.vel = Vector2.ZERO
			if not a.state.arrows.is_empty() and not a.state.arrows[0].stuck:
				expected_dir = a.state.arrows[0].vel.normalized()
			a.step([{}, {}])
			var fb := ic.observe(a.events, a.state, true)
			for fx: Dictionary in fb.fx:
				if fx.kind in ["arrow_hit", "fatal_hit"]:
					saw_arrow_fx = true
					hit_dir = fx.dir
			for au: Dictionary in fb.audio:
				if au.cue == "arrow_hit":
					saw_arrow_audio = true
			if not p1.alive:
				break
		_check(not p1.alive and saw_arrow_fx and saw_arrow_audio, "Acerto de flecha gera FX e SFX (%s)" % s.label)
		_check(hit_dir.dot(expected_dir) > 0.92,
			"Vetor de partículas segue flecha real (%s: dot=%.3f)" % [s.label, hit_dir.dot(expected_dir)])

	# Melee vector aligns with aim.
	var am := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 11)
	var icm := ImpactController.new()
	icm.enabled = true
	am.state.fighters[0].pos = Vector2(280, 768)
	am.state.fighters[1].pos = Vector2(220, 768)
	icm.observe([], am.state, true)
	am.step([{"melee": true, "aim": Vector2.LEFT}, {}])
	var fbm := icm.observe(am.events, am.state, true)
	var melee_dir := Vector2.ZERO
	for fx: Dictionary in fbm.fx:
		if fx.kind in ["melee_hit", "fatal_hit"]:
			melee_dir = fx.dir
	_check(melee_dir.dot(Vector2.LEFT) > 0.95, "Golpe corpo a corpo respeita vetor esquerdo")

	# Surface impact event carries arrow direction.
	var fb_surf := icm.observe([{"type": "impact", "pos": Vector2(200, 400), "actor": 0, "kind": "normal", "dir": Vector2(-1, 0.25).normalized()}], am.state, true)
	_check(fb_surf.fx.size() == 1 and fb_surf.fx[0].kind == "surface_impact" and fb_surf.fx[0].dir.x < -0.9,
		"Impacto em parede emite direção real da flecha")

	# Stomp vector points downward; ImpactFx records and expires bursts cleanly.
	var stomp_dir := icm.resolve_hit_dir({"type": "kill", "cause": "stomp", "actor": 0, "target": 1, "pos": Vector2(240, 768)}, [], am.state)
	_check(stomp_dir.y > 0.9, "Pisada emite vetor direcional para baixo")
	var fx_node := ImpactFx.new()
	fx_node.enabled = true
	fx_node.record(fb_surf.fx)
	_check(fx_node.active_bursts().size() == 1, "ImpactFx registra rajada direcional")
	fx_node.present(0.30)
	_check(fx_node.active_bursts().is_empty(), "ImpactFx limpa rajada após expiração curta")
	fx_node.free()


func _test_catch_signature() -> void:
	# 1. Standard dodge catch -> catch_sig FX + catch_sig audio + base catch suppressed.
	var a := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 13)
	var ic := ImpactController.new()
	ic.enabled = true
	var p0: Dictionary = a.state.fighters[0]
	var p1: Dictionary = a.state.fighters[1]
	p0.pos = Vector2(140, 768)
	p1.pos = Vector2(300, 768)
	ic.observe([], a.state, true)
	a.step([{"shoot": true, "aim": Vector2.RIGHT}, {}])
	ic.observe(a.events, a.state, true)
	var saw_dodge_catch := false
	var dodge_fx := {}
	var dodge_audio := ""
	var suppressed_base_catch := false
	for tick in 30:
		var inp1 := {"dash": true, "move": Vector2.LEFT} if tick == 5 else {}
		a.step([{}, inp1])
		var fb := ic.observe(a.events, a.state, true)
		for fx: Dictionary in fb.fx:
			if fx.kind in ["catch_sig", "catch_perfect"]:
				saw_dodge_catch = true
				dodge_fx = fx
		for au: Dictionary in fb.audio:
			if au.cue in ["catch_sig", "catch_perfect"]:
				dodge_audio = au.cue
		if fb.suppress_base.get("catch", false):
			suppressed_base_catch = true
		if saw_dodge_catch:
			break
	_check(saw_dodge_catch and dodge_fx.get("kind", "") == "catch_sig" and dodge_audio == "catch_sig" and suppressed_base_catch,
		"Captura em esquiva emite assinatura própria (FX+SFX) sem duplicar base")
	_check(dodge_fx.get("dir", Vector2.ZERO).x > 0.9, "Assinatura de captura usa direção real da flecha recebida")

	# 2. Twitch catch (last-instant dash after arrow hits body -> Captura Perfeita!).
	var a2 := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 14)
	var ic2 := ImpactController.new()
	ic2.enabled = true
	a2.state.fighters[0].pos = Vector2(140, 768)
	a2.state.fighters[1].pos = Vector2(270, 768)
	ic2.observe([], a2.state, true)
	a2.step([{"shoot": true, "aim": Vector2.RIGHT}, {}])
	ic2.observe(a2.events, a2.state, true)
	var saw_perfect := false
	var perfect_audio := ""
	var perfect_actor := -1
	for _t in 30:
		var arrow_held := false
		for ar: Dictionary in a2.state.arrows:
			if ar.get("held", -1) == 1:
				arrow_held = true
		var inp1 := {"dash": true, "move": Vector2.LEFT} if arrow_held else {}
		a2.step([{}, inp1])
		var fb := ic2.observe(a2.events, a2.state, true)
		for fx: Dictionary in fb.fx:
			if fx.kind == "catch_perfect":
				saw_perfect = true
		for au: Dictionary in fb.audio:
			if au.cue == "catch_perfect":
				perfect_audio = au.cue
		if not fb.perfect_catch_actors.is_empty():
			perfect_actor = fb.perfect_catch_actors[0]
		if saw_perfect:
			break
	_check(saw_perfect and perfect_audio == "catch_perfect" and perfect_actor == 1,
		"Captura no limite (twitch) ativa assinatura de Captura Perfeita")


func _test_intermediate_death_3p_4p() -> void:
	# 4 players: kills #1 (4->3) and #2 (3->2) must NEVER trigger slow-mo or zoom;
	# only kill #3 (2->1, round ends!) triggers fatal finish.
	var a := _make_playing_arena(4, 0, ["mizu", "storm", "mizu", "storm"], "moss", 21)
	var ic := ImpactController.new()
	ic.enabled = true
	a.state.fighters[0].pos = Vector2(180, 768)
	a.state.fighters[1].pos = Vector2(240, 768)
	a.state.fighters[2].pos = Vector2(1260, 768)
	a.state.fighters[3].pos = Vector2(1420, 768)
	ic.observe([], a.state, true)

	# Kill #1: P0 kills P1 -> 3 alive
	a.step([{"melee": true, "aim": Vector2.RIGHT}, {}, {}, {}])
	var fb1 := ic.observe(a.events, a.state, true)
	var adv1 := ic.advance(0.10, false, a.state, true)
	_check(not a.state.fighters[1].alive and a.state.phase == "playing", "4P: morte intermediária #1 mantém rodada ativa")
	_check(not fb1.fatal_triggered and not ic.fatal_active and adv1.zoom == 1.0 and adv1.slow_scale == 1.0 and adv1.transform == Transform2D.IDENTITY,
		"4P: morte intermediária #1 NÃO ativa slow-mo nem zoom")

	# Wait melee cooldown, then Kill #2: P0 kills P2 -> 2 alive
	for _i in 42:
		a.step([{}, {}, {}, {}])
		ic.observe(a.events, a.state, true)
	a.state.fighters[0].pos = Vector2(1200, 768)
	a.state.fighters[2].pos = Vector2(1260, 768)
	a.step([{"melee": true, "aim": Vector2.RIGHT}, {}, {}, {}])
	var fb2 := ic.observe(a.events, a.state, true)
	var adv2 := ic.advance(0.10, false, a.state, true)
	_check(not a.state.fighters[2].alive and a.state.phase == "playing", "4P: morte intermediária #2 mantém 2 vivos")
	_check(not fb2.fatal_triggered and not ic.fatal_active and adv2.zoom == 1.0 and adv2.slow_scale == 1.0,
		"4P: morte intermediária #2 (3->2) NÃO trava nem aproxima câmera")

	# Wait melee cooldown, then Kill #3: P0 kills P3 -> 1 alive, roundover!
	for _i in 42:
		a.step([{}, {}, {}, {}])
		ic.observe(a.events, a.state, true)
	a.state.fighters[0].pos = Vector2(1360, 768)
	a.state.fighters[3].pos = Vector2(1420, 768)
	a.step([{"melee": true, "aim": Vector2.RIGHT}, {}, {}, {}])
	var fb3 := ic.observe(a.events, a.state, true)
	var adv3 := ic.advance(0.10, false, a.state, true)
	_check(a.state.phase == "roundover" and fb3.fatal_triggered and ic.fatal_active,
		"4P: morte final da rodada (2->1) ativa finalização fatal")
	_check(adv3.slow_scale < 0.5 and adv3.zoom > 1.02 and adv3.zoom <= 1.04,
		"4P: golpe fatal aplica slow-mo perceptível (%.2f) e zoom sutil (%.3f)" % [adv3.slow_scale, adv3.zoom])


func _test_unarmed_victory_vs_last_arrow() -> void:
	# CASE 1 (Reference 3:20-3:23): Mizu has 1 arrow -> shoots it -> Bot catches last arrow ->
	# Mizu now has empty quiver and finishes Bot with melee -> TRUE unarmed victory!
	var a := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 31)
	var ic := ImpactController.new()
	ic.enabled = true
	var mizu: Dictionary = a.state.fighters[0]
	var bot: Dictionary = a.state.fighters[1]
	mizu.ammo = ["normal"]
	mizu.pos = Vector2(140, 768)
	bot.pos = Vector2(280, 768)
	ic.observe([], a.state, true)
	a.step([{"shoot": true, "aim": Vector2.RIGHT}, {}])
	ic.observe(a.events, a.state, true)
	var caught := false
	for tick in 25:
		var inp1 := {"dash": true, "move": Vector2.LEFT} if tick == 4 else {}
		a.step([{}, inp1])
		ic.observe(a.events, a.state, true)
		if bot.catches > 0:
			caught = true
			break
	_check(caught and mizu.ammo.is_empty(), "Referência 3:20: bot capturou a última flecha e Mizu ficou sem flechas")
	# Wait out bot dodge/catch_lock so melee connects cleanly
	for _i in 50:
		a.step([{}, {}])
		ic.observe(a.events, a.state, true)
	mizu.pos = Vector2(200, 768)
	bot.pos = Vector2(260, 768)
	bot.vel = Vector2.ZERO
	a.step([{"melee": true, "aim": Vector2.RIGHT}, {}])
	var fb_unarmed := ic.observe(a.events, a.state, true)
	_check(a.state.phase == "roundover" and a.state.winner == 0, "Referência 3:20: Mizu venceu a rodada")
	_check(fb_unarmed.unarmed_victory and fb_unarmed.unarmed_winner == 0 and fb_unarmed.unarmed_cause == "melee",
		"Referência 3:20: vitória corpo a corpo com aljava vazia reconhecida como SEM FLECHAS")
	_check(fb_unarmed.audio.any(func(x): return x.cue == "unarmed_victory"), "Vitória sem flechas emite stinger próprio")
	_check(fb_unarmed.fx.any(func(x): return x.kind == "unarmed_victory"), "Vitória sem flechas emite acento visual próprio")

	# CASE 2 (CRITICAL NEGATIVE): Mizu has 1 arrow -> fires LAST arrow -> arrow kills Bot!
	# Mizu's quiver is empty at kill time, yet this is an ARROW kill, NOT an unarmed victory!
	var a_last := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 32)
	var ic_last := ImpactController.new()
	ic_last.enabled = true
	a_last.state.fighters[0].ammo = ["normal"]
	a_last.state.fighters[0].pos = Vector2(140, 768)
	a_last.state.fighters[1].pos = Vector2(270, 768)
	ic_last.observe([], a_last.state, true)
	a_last.step([{"shoot": true, "aim": Vector2.RIGHT}, {}])
	ic_last.observe(a_last.events, a_last.state, true)
	var saw_last_unarmed := false
	for _t in 40:
		a_last.step([{}, {}])
		var fb := ic_last.observe(a_last.events, a_last.state, true)
		if fb.unarmed_victory:
			saw_last_unarmed = true
		if a_last.state.phase == "roundover":
			break
	_check(a_last.state.phase == "roundover" and a_last.state.winner == 0 and a_last.state.fighters[0].ammo.is_empty(),
		"Última flecha acertou e venceu rodada com aljava vazia após disparo")
	_check(not saw_last_unarmed and not ic_last.unarmed_victory,
		"Acertar a última flecha NÃO dispara vitória sem flechas")

	# Also verify drill, bolt and bomb last-arrow kills never trigger unarmed victory.
	for proj_cause: String in ["drill", "bolt", "bomb"]:
		var st_proj := {"mode": "versus", "training": false, "winner": 0,
			"fighters": [{"id": 0, "alive": true, "ammo": []}, {"id": 1, "alive": false, "ammo": []}]}
		var res_proj := ImpactController.evaluate_unarmed_victory(st_proj, [
			{"actor": 0, "target": 1, "cause": proj_cause, "attacker_ammo_empty": true}
		])
		_check(not res_proj.ok, "Projétil '%s' com aljava vazia NÃO é vitória sem flechas" % proj_cause)

	# CASE 3 (CRITICAL NEGATIVE): Victim is empty-quiver, WINNER still has arrows -> FALSE!
	var a_vic := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 33)
	var ic_vic := ImpactController.new()
	ic_vic.enabled = true
	a_vic.state.fighters[0].ammo = ["normal", "normal"]
	a_vic.state.fighters[1].ammo = []
	a_vic.state.fighters[0].pos = Vector2(200, 768)
	a_vic.state.fighters[1].pos = Vector2(260, 768)
	ic_vic.observe([], a_vic.state, true)
	a_vic.step([{"melee": true, "aim": Vector2.RIGHT}, {}])
	var fb_vic := ic_vic.observe(a_vic.events, a_vic.state, true)
	_check(a_vic.state.winner == 0 and not fb_vic.unarmed_victory,
		"Aljava vazia da VÍTIMA não gera falso positivo quando vencedor tem flechas")

	# CASE 4 (CRITICAL NEGATIVE): Environment kill (curtain) while survivor has 0 arrows -> FALSE!
	var st_env := {"mode": "versus", "training": false, "winner": 0,
		"fighters": [{"id": 0, "alive": true, "ammo": []}, {"id": 1, "alive": false, "ammo": []}]}
	_check(not ImpactController.evaluate_unarmed_victory(st_env, [
		{"actor": -1, "target": 1, "cause": "curtain", "attacker_ammo_empty": false}
	]).ok, "Morte pela cortina (ambiente) não gera falso positivo")

	# CASE 5 (CRITICAL NEGATIVE): Suicide while survivor has 0 arrows -> FALSE!
	_check(not ImpactController.evaluate_unarmed_victory(st_env, [
		{"actor": 1, "target": 1, "cause": "bomb", "attacker_ammo_empty": true}
	]).ok, "Suicídio do rival não gera falso positivo")

	# CASE 6 (CRITICAL NEGATIVE): Draw (double-KO) -> FALSE!
	var st_draw := {"mode": "versus", "training": false, "winner": -1,
		"fighters": [{"id": 0, "alive": false, "ammo": []}, {"id": 1, "alive": false, "ammo": []}]}
	_check(not ImpactController.evaluate_unarmed_victory(st_draw, [
		{"actor": 0, "target": 1, "cause": "melee", "attacker_ammo_empty": true},
		{"actor": 1, "target": 0, "cause": "arrow", "attacker_ammo_empty": true},
	]).ok, "Empate (troca dupla) não gera falso positivo")

	# CASE 7 (TRUE): LAST_STAND delay — Mizu (0 arrows) kills rival with melee while rival's
	# arrow is still in flight; arrow misses -> Mizu wins round 15 ticks later -> TRUE!
	var a_ls := _make_playing_arena(2, 0, ["mizu", "storm"], "moss", 34)
	var ic_ls := ImpactController.new()
	ic_ls.enabled = true
	a_ls.state.fighters[0].ammo = []
	a_ls.state.fighters[0].pos = Vector2(200, 768)
	a_ls.state.fighters[1].pos = Vector2(260, 768)
	# Rival fired an arrow straight up (harmlessly in flight so LAST_STAND holds the round briefly).
	a_ls._combat._arrow(1, "normal", Vector2(900, 300), Vector2(0, -R.SPEED))
	ic_ls.observe([], a_ls.state, true)
	a_ls.step([{"melee": true, "aim": Vector2.RIGHT}, {}])
	var fb_ls0 := ic_ls.observe(a_ls.events, a_ls.state, true)
	_check(a_ls.state.phase == "playing" and not fb_ls0.unarmed_victory,
		"Durante LAST_STAND não antecipa vitória antes da confirmação")
	var confirmed_ls := false
	for _t in R.LAST_STAND + 4:
		a_ls.step([{}, {}])
		var fb := ic_ls.observe(a_ls.events, a_ls.state, true)
		if fb.unarmed_victory and fb.unarmed_winner == 0:
			confirmed_ls = true
		if a_ls.state.phase == "roundover":
			break
	_check(a_ls.state.phase == "roundover" and confirmed_ls,
		"Após sobreviver ao LAST_STAND confirma vitória SEM FLECHAS")

	# CASE 8 (CRITICAL NEGATIVE): 3P — P0 (0 arrows) gets an intermediate melee kill,
	# then P2 dies to the closing curtain -> round ended by environment, NOT unarmed victory!
	var a_3c := _make_playing_arena(3, 0, ["mizu", "storm", "mizu"], "moss", 35)
	var ic_3c := ImpactController.new()
	ic_3c.enabled = true
	a_3c.state.fighters[0].ammo = []
	a_3c.state.fighters[0].pos = Vector2(200, 768)
	a_3c.state.fighters[1].pos = Vector2(260, 768)
	a_3c.state.fighters[2].pos = Vector2(1450, 768)
	ic_3c.observe([], a_3c.state, true)
	a_3c.step([{"melee": true, "aim": Vector2.RIGHT}, {}, {}])
	ic_3c.observe(a_3c.events, a_3c.state, true)
	_check(a_3c.state.phase == "playing" and not a_3c.state.fighters[1].alive,
		"3P: abate desarmado intermediário não encerra rodada")
	# Simulate next tick where P2 is killed by curtain at edge
	a_3c.events.clear()
	a_3c._combat._kill(a_3c.state.fighters[2], -1, "curtain")
	a_3c._score()
	var fb_3c := ic_3c.observe(a_3c.events, a_3c.state, true)
	_check(a_3c.state.phase == "roundover" and a_3c.state.winner == 0 and not fb_3c.unarmed_victory,
		"3P: rodada encerrada pela cortina NÃO herda abate desarmado anterior")

	# CASE 9 (TRUE): Stomp with empty quiver -> TRUE unarmed victory!
	var st_stomp := {"mode": "versus", "training": false, "winner": 0,
		"fighters": [{"id": 0, "alive": true, "ammo": []}, {"id": 1, "alive": false, "ammo": []}]}
	var res_stomp := ImpactController.evaluate_unarmed_victory(st_stomp, [
		{"actor": 0, "target": 1, "cause": "stomp", "attacker_ammo_empty": true}
	])
	_check(res_stomp.ok and res_stomp.cause == "stomp", "Vitória com pisada e aljava vazia reconhecida como SEM FLECHAS")


func _test_sim_invariance() -> void:
	# Verify ImpactController never mutates simulation state, scoring, or competitive duration.
	var cfg := {"humans": 0, "bots": 2, "characters": ["mizu", "storm"], "map": "eclipse_1", "mode": "versus", "target": 3, "seed": 77}
	var base_sim := Arena.new()
	base_sim.setup(cfg)
	var proto_sim := Arena.new()
	proto_sim.setup(cfg)
	var ic := ImpactController.new()
	ic.enabled = true
	var ticks := 0
	while base_sim.state.phase != "matchover" and ticks < 15000:
		base_sim.step([])
		proto_sim.step([])
		ic.observe(proto_sim.events, proto_sim.state, true)
		var adv := ic.advance(R.DT, false, proto_sim.state, true)
		var _disp := ic.present_state(proto_sim.state, adv.visual_dt)
		ticks += 1
	_check(base_sim.state.phase == "matchover" and proto_sim.state.phase == "matchover",
		"Partida completa com protótipo concluiu")
	_check(base_sim.state.tick == proto_sim.state.tick and base_sim.state.round == proto_sim.state.round
		and base_sim.state.winner == proto_sim.state.winner,
		"Invariância total de ticks, rodadas e vencedor com Impacto ligado")
	_check(base_sim.state.fighters[0].score == proto_sim.state.fighters[0].score
		and base_sim.state.fighters[1].score == proto_sim.state.fighters[1].score
		and base_sim.state.fighters[0].pos == proto_sim.state.fighters[0].pos,
		"Invariância total de pontuação e posições (zero mutação de simulação)")


func _test_impact_audio_mix() -> void:
	if DisplayServer.get_name() != "headless":
		return
	var bus := AudioEffectCapture.new()
	bus.buffer_length = 2.0
	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -1.5
	limiter.threshold_db = -1.5
	AudioServer.add_bus_effect(0, limiter)
	AudioServer.add_bus_effect(0, bus)
	var ia := ImpactAudio.new()
	root.add_child(ia)
	await process_frame
	var prefs := Prefs.DEFAULTS.duplicate()
	prefs.sfx = 10
	prefs.muted = false
	ia.apply(prefs)

	# 1. Every stereo Impacto cue loads cleanly, has non-empty length, and is distinct
	#    from every other Impacto cue and from Mixer.CLIPS (shots/weapons).
	var seen_paths := {}
	for clip_id in Mixer.CLIPS:
		var clip: AudioStream = Mixer.CLIPS[clip_id]
		if clip.resource_path != "":
			seen_paths[clip.resource_path] = "mixer:" + clip_id
	var cue_ids := ["arrow_hit", "melee_hit", "fatal_accent", "catch_sig", "catch_perfect", "unarmed_victory"]
	for cid: String in cue_ids:
		var streams := ia.streams_for(cid)
		_check(not streams.is_empty(), "Áudio Impacto carregado: " + cid)
		for st: AudioStream in streams:
			_check(st is AudioStreamOggVorbis and st.get_length() > 0.15, "OGG estéreo válido: " + cid)
			_check(st.resource_path != "" and not seen_paths.has(st.resource_path),
				"Timbre único e distinto das outras armas/disparos: " + cid)
			seen_paths[st.resource_path] = "impact:" + cid

	# 2. Audible playback and peak headroom within -1.5 dB ceiling even when layered.
	bus.clear_buffer()
	ia.play("arrow_hit")
	ia.play("fatal_accent")
	ia.play("unarmed_victory")
	await create_timer(0.35).timeout
	var peak := 0.0
	for frame in bus.get_buffer(bus.get_frames_available()):
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	_check(peak > 0.02 and peak <= 0.85, "Mix audível e dentro do teto -1,5 dB (pico=%.4f)" % peak)

	# 3. Respects sfx == 0 (absolute silence).
	for p in ia._pool:
		p.stop()
	await create_timer(0.14).timeout
	prefs.sfx = 0
	ia.apply(prefs)
	var before_zero := ia._next
	bus.clear_buffer()
	ia.play("arrow_hit")
	ia.play("catch_perfect")
	await create_timer(0.14).timeout
	var zero_peak := 0.0
	for frame in bus.get_buffer(bus.get_frames_available()):
		zero_peak = maxf(zero_peak, maxf(absf(frame.x), absf(frame.y)))
	_check(zero_peak == 0.0 and ia._next == before_zero and not ia._pool.any(func(p): return p.playing),
		"Volume SFX em zero produz silêncio absoluto")

	# 4. Respects muted == true (blocks voice playback).
	prefs.sfx = 10
	prefs.muted = true
	ia.apply(prefs)
	var before_next := ia._next
	ia.play("arrow_hit")
	ia.play("unarmed_victory")
	_check(ia._next == before_next and not ia._pool.any(func(p): return p.playing),
		"Mute bloqueia disparo de novas vozes do protótipo")

	ia.shutdown()
	ia.queue_free()
	await process_frame
	for i in range(AudioServer.get_bus_effect_count(0) - 1, -1, -1):
		var ef := AudioServer.get_bus_effect(0, i)
		if ef == bus or ef == limiter:
			AudioServer.remove_bus_effect(0, i)


func _test_ab_gamepad_fatal_and_reset() -> void:
	var app := Main.new()
	root.add_child(app)
	await process_frame
	app.menu.set_process(false)
	await process_frame

	# 1. Official Versus mode: Impacto MUST stay completely disabled.
	app.menu._activate("versus")
	app.menu.config.bots = 1
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	app.menu._activate("go")
	app.menu._activate("go")
	await process_frame
	_check(not app.dev_active and not app._impact_enabled() and not app.impact.enabled and not app.impact_fx.enabled,
		"Modo oficial Versus mantém Protótipo Impacto totalmente desligado")
	for _i in R.COUNTDOWN:
		app.arena.step([{}])
	app.state.fighters[0].pos = Vector2(560, 420)
	app.state.fighters[1].pos = Vector2(620, 420)
	app.state.fighters[0].invuln = 0.0
	app.state.fighters[1].invuln = 0.0
	app.arena.step([{"melee": true, "aim": Vector2.RIGHT}])
	app._consume(app.arena.events)
	app._draw_world(app.state, 0.12)
	_check(not app.impact.fatal_active and app.impact_fx.active_bursts().is_empty()
		and app.field.transform.x == Vector2.RIGHT and app.field.transform.y == Vector2.DOWN and Engine.time_scale == 1.0,
		"Modo oficial sem FX/zoom/slow-mo do protótipo")

	# 2. Enter Modo Dev (2 fighters: P1 + 1 Bot) -> defaults to Impacto OFF.
	app._home()
	await process_frame
	app.menu._activate("dev")
	app.menu.config.bots = 1
	app.menu.config.characters = ["mizu", "storm", "guts_spritegen", "sol"]
	app.menu._confirm_archer(0)
	app.menu._activate("go")
	app.menu._activate("go")
	app.menu._activate("go")
	await process_frame
	_check(app.dev_active and not app._impact_enabled() and not app.impact.enabled,
		"Modo Dev inicia com Protótipo Impacto desligado por padrão")

	# 3. Toggle ON via Pause -> Testes rápidos using Gamepad events!
	app._pause()
	await process_frame
	app.menu.queue_redraw()
	await process_frame
	# Focus in pause starts at "continue"; down -> "sfx_lab" -> "tests"; confirm -> opens Testes rápidos.
	var pad_down := InputEventJoypadButton.new()
	pad_down.device = 0
	pad_down.button_index = JOY_BUTTON_DPAD_DOWN
	pad_down.pressed = true
	var pad_up := InputEventJoypadButton.new()
	pad_up.device = 0
	pad_up.button_index = JOY_BUTTON_DPAD_DOWN
	pad_up.pressed = false
	var pad_a := InputEventJoypadButton.new()
	pad_a.device = 0
	pad_a.button_index = JOY_BUTTON_A
	pad_a.pressed = true
	var pad_right := InputEventJoypadButton.new()
	pad_right.device = 0
	pad_right.button_index = JOY_BUTTON_DPAD_RIGHT
	pad_right.pressed = true

	for _p in 2:
		app.menu.handle_event(pad_down)
		app.menu.handle_event(pad_up)
	_check(app.menu.focus == "tests", "Controle navega até Testes rápidos na pausa")
	app.menu.handle_event(pad_a)
	await process_frame
	_check(app.menu.page == "tests", "Controle abre Testes rápidos na pausa")
	# Navigate down 5 times: test_slot -> test_pick -> test_map -> test_sfx -> test_banner -> test_impact
	for _k in 5:
		app.menu.handle_event(pad_down)
		app.menu.handle_event(pad_up)
	_check(app.menu.focus == "test_impact", "Controle foca Protótipo Impacto em Testes rápidos")
	app.menu.handle_event(pad_right)
	_check(app.menu._test_impact == true, "Controle liga Protótipo Impacto")
	# Navigate to apply_test (down 3 times: compare -> sfx_lab -> apply_test) and confirm
	for _a in 3:
		app.menu.handle_event(pad_down)
		app.menu.handle_event(pad_up)
	_check(app.menu.focus == "apply_test", "Controle foca Aplicar")
	var round_before: int = app.state.round
	app.menu.handle_event(pad_a)
	await process_frame
	_check(app._impact_enabled() and app.impact.enabled and app.impact_fx.enabled and app.state.round == round_before,
		"Aplicar pelo controle ativa Impacto na mesma partida sem reiniciar")

	# Resume match and trigger a round-ending fatal blow!
	app.menu._activate("continue")
	await process_frame
	for _i in R.COUNTDOWN:
		app.arena.step([{}])
		app._consume(app.arena.events)
	app.state.fighters[0].pos = Vector2(540, 420)
	app.state.fighters[1].pos = Vector2(620, 420)
	app.state.fighters[0].vel = Vector2.ZERO
	app.state.fighters[1].vel = Vector2.ZERO
	app.state.fighters[0].invuln = 0.0
	app.state.fighters[1].invuln = 0.0
	app.state.fighters[1].shield = false
	app.state.fighters[0].ammo = ["normal"]
	var bot_human: bool = app.state.fighters[1].human
	app.state.fighters[1].human = true
	app.arena.step([{"shoot": true, "aim": Vector2.RIGHT}, {}])
	app._consume(app.arena.events)
	for _t in 30:
		app.arena.step([{}, {}])
		app._consume(app.arena.events)
		if app.state.phase == "roundover":
			break
	app.state.fighters[1].human = bot_human
	_check(app.state.phase == "roundover" and app._hitstop == 7,
		"Golpe fatal preserva hitstop existente (7 ticks) sem empilhar travas")
	_check(app.impact.fatal_active and Engine.time_scale == 1.0,
		"Golpe fatal ativa envelope de finalização sem Engine.time_scale global")
	# While hitstop > 0, zoom stays 1.0.
	app._draw_world(app.state, 0.05)
	_check(app.impact.fatal_zoom == 1.0 and app.field.transform.x == Vector2.RIGHT and app.field.transform.y == Vector2.DOWN,
		"Durante o hitstop existente o zoom aguarda antes de aproximar")
	# Release hitstop -> slow-mo and subtle 2-4% zoom kick in, HUD stays fixed!
	app._hitstop = 0
	app._draw_world(app.state, 0.12)
	_check(app.impact.fatal_slow < 0.5 and app.impact.fatal_zoom >= 1.02 and app.impact.fatal_zoom <= 1.04,
		"Após hitstop: câmera lenta perceptível (%.2f) e zoom sutil (%.3f)" % [app.impact.fatal_slow, app.impact.fatal_zoom])
	_check(app.field.transform.x.x >= 1.02 and app.hud.view == Transform2D.IDENTITY,
		"Zoom aplicado no campo mantendo HUD fixo (Transform2D.IDENTITY)")
	_check(Engine.time_scale == 1.0, "Engine.time_scale permanece 1.0 durante câmera lenta")

	# Test immediate clean restoration when toggling OFF mid-zoom via keyboard shortcut KEY_6!
	var k6 := InputEventKey.new()
	k6.keycode = KEY_6
	k6.pressed = true
	app._handle_dev_shortcut(k6, true, false)
	_check(not app._impact_enabled() and not app.impact.fatal_active
		and app.field.transform.x == Vector2.RIGHT and app.field.transform.y == Vector2.DOWN,
		"Desligar A/B no meio da finalização restaura escala da câmera imediatamente para 1.0")

	# Turn ON again via KEY_6, run a full fatal cycle to completion -> auto-restores cleanly!
	app._handle_dev_shortcut(k6, true, false)
	_check(app._impact_enabled(), "Atalho [6] religa Protótipo Impacto")
	app.impact._round = app.state.round
	app.impact._start_fatal(Vector2(620, 420), false, true)
	app._draw_world(app.state, 0.15)
	_check(app.field.transform.x.x > 1.02, "Zoom ativo durante janela fatal")
	app._draw_world(app.state, 0.60)
	_check(not app.impact.fatal_active and app.field.transform.x == Vector2.RIGHT and app.field.transform.y == Vector2.DOWN and app.impact.fatal_slow == 1.0,
		"Restauração robusta automática ao fim da janela fatal")

	# Map switch mid-zoom restores camera cleanly and clears HUD unarmed flag.
	app.hud.impact_unarmed_win = true
	app.hud.impact_unarmed_cause = "melee"
	app.impact._round = app.state.round
	app.impact._start_fatal(Vector2(620, 420), false, true)
	app._draw_world(app.state, 0.12)
	_check(app.field.transform.x.x > 1.02, "Zoom ativo antes da troca de mapa")
	var r3 := InputEventJoypadButton.new()
	r3.device = 0
	r3.button_index = JOY_BUTTON_RIGHT_STICK
	r3.pressed = true
	app._handle_dev_shortcut(r3, false, true)
	_check(not app.impact.fatal_active and app.field.transform.x == Vector2.RIGHT and not app.hud.impact_unarmed_win,
		"Troca de mapa no meio do zoom restaura câmera e limpa selo do HUD")

	# Motion OFF preference disables zoom cleanly while keeping audio/rules intact.
	app.menu.prefs.motion = false
	app._apply_preferences(false)
	app.impact._start_fatal(Vector2(620, 420), false, false)
	app._draw_world(app.state, 0.12)
	_check(app.field.transform == Transform2D.IDENTITY and app.impact.fatal_zoom == 1.0,
		"Preferência 'Efeitos de movimento: Não' desativa zoom da câmera")
	app.menu.prefs.motion = true
	app._apply_preferences(false)

	# Matchover fatal finish (mode == "ending") must NOT get stuck on _hitstop!
	app.mode = "ending"
	app._hitstop = 7
	app.state.phase = "matchover"
	app.impact._round = app.state.round
	app.impact._start_fatal(Vector2(620, 420), true, true)
	app._draw_world(app.state, 0.08)
	app._draw_world(app.state, 0.10)
	_check(app.impact.fatal_zoom > 1.02 and app.impact.fatal_slow < 0.5,
		"Finalização de matchover (mode=ending) executa slow-mo e zoom sem travar no hitstop")
	app._show_result()
	_check(not app.impact.fatal_active and app.field.transform == Transform2D.IDENTITY,
		"_show_result restaura câmera e limpa estado do protótipo")

	app._home()
	await process_frame
	_check(not app.dev_active and not app._impact_enabled() and app.field.transform == Transform2D.IDENTITY,
		"_home desativa protótipo e restaura estado inicial")
	app.audio.shutdown()
	app.impact_audio.shutdown()
	await create_timer(0.35).timeout
	app.queue_free()
	await process_frame
