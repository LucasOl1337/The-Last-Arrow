extends SceneTree

const Comparison := preload("res://dev/comparison.gd")
const DevMode := preload("res://dev/dev_mode.gd")
const Cast := preload("res://render/cast.gd")
const Menu := preload("res://ui/menu.gd")
var failures := 0

func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1

func _roster() -> void:
	var c := Comparison.new()
	var roster := DevMode.DEV_ROSTER
	c.open(roster.front(), roster.front())
	for id: String in roster:
		_check(c.a == id and c.b == roster.front(), "Só A deve mudar: " + id)
		c.adjust("cmp_a", 1)
	for i in roster.size():
		c.adjust("cmp_b", -1)
		_check(c.a == roster.front() and c.b == roster[-1 - i], "Só B deve mudar")
	for id: String in DevMode.KNIGHT_PIPELINES + ["mizu", "storm", "sol", "itachi_astra", "itachi_neon", "itachi_opus"]:
		c.open(id, "storm")
		_check(id in roster and not c.frames(id).is_empty(), "Corrida disponível: " + id)
		if id in DevMode.KNIGHT_PIPELINES:
			_check(c._texture(id) == DevMode.knight_texture({"knight_pipeline": id}), "Arte própria: " + id)
		elif id == "itachi_astra":
			_check(c.frames(id) == DevMode.ITACHI_ASTRA.CLIPS.walk and c._texture(id) == DevMode.itachi_astra_texture(), "Corrida do corvo")
		elif id == "itachi_neon":
			_check(c.frames(id) == DevMode.ITACHI_NEON_CLIPS.walk and c._texture(id) == DevMode.itachi_neon_texture(), "Corrida de Itachi · Neon")
		elif id == "itachi_opus":
			_check(c.frames(id) == DevMode.ITACHI_OPUS_CLIPS.walk and c._texture(id) == DevMode.itachi_opus_texture(), "Corrida de Itachi · Opus 5.5")
		elif id == "sol":
			_check(c.frames(id) == DevMode.SOL_CLIPS.walk, "Corrida de Sol")
		else:
			_check(c.frames(id) == Cast.Art.CLIPS[id].walk, "Corrida de " + id)
	c.open("mizu_claude", "mizu")
	_check("mizu_claude" in roster and c.frames("mizu_claude") == DevMode.MIZU_CLAUDE_CLIPS.walk and c.frames("mizu") == Cast.Art.CLIPS.mizu.walk, "Corrida de Mizu · Claude ao lado da oficial")
	_check(c._texture("mizu_claude") == DevMode.mizu_claude_texture() and c._texture("mizu") == Cast.TEXTURES.mizu, "Arte própria: mizu_claude")
	c.open("mizu", "guts_spritegen")
	c.clip = "ult_idle"
	_check(c.frames(c.a).is_empty() and not c.frames(c.b).is_empty(), "Mizu não empresta Fúria do Cavaleiro")
	c.clip = "slide"
	c.adjust("step", -1)
	_check(c.a == "mizu" and c.b == "guts_spritegen", "Manter a dupla ao navegar")

func _clock() -> void:
	var c := Comparison.new()
	c.open("mizu", "guts_spritegen")
	var duration := Cast.knight_duration("walk")
	var n := c.count()
	c.tick(duration / 2)
	_check(is_equal_approx(c.phase, .5) and n >= 6, "Mesma fase para as duas corridas")
	c.adjust("speed", 1)
	c.tick(duration / 2)
	_check(is_equal_approx(c.phase, .75), "Metade do ritmo")
	c.adjust("step", -1)
	var paused := c.index(n)
	_check(not c.tick(duration / 3) and c.phase == float(paused) / n, "Pausa estável")
	c.adjust("step", 1)
	var next_idx := c.index(n)
	c.adjust("speed", 1)
	c.tick(duration / n)
	_check(is_equal_approx(c.phase, fposmod(float(next_idx + 1) / n, 1.0)), "Retoma exatamente do quadro atual")
	c.adjust("clip", 1)
	_check(c.phase == 0.0 and c.clip == "idle", "Trocar a ação reinicia as duas sequências")

func _init() -> void:
	_roster()
	_clock()
	var menu := Menu.new()
	root.add_child(menu)
	await process_frame
	menu.set_process(false)
	menu.dev_mode = true
	menu.open("compare")
	var before := menu.dev_opts.duplicate(true)
	for pair in [["guts_spritegen", "guts_vid2spr"], ["guts_dotomata", "guts_3d2d"], ["storm", "mizu"]]:
		menu.comparison.open(pair[0], pair[1])
		menu.items.clear()
		menu.queue_redraw()
		await process_frame
		await process_frame
		var ids := menu.items.map(func(item): return item.id)
		_check(ids == ["cmp_a", "cmp_b", "clip", "speed", "step", "back"], "Ordem dos controles")
		menu._adjust("cmp_a", 1)
		_check(menu.comparison.a != pair[0] and menu.comparison.b == pair[1], "Ajuste local do comparador")
	_check(menu.dev_opts == before, "Visual da partida intacto")
	menu.free()
	print("Comparador Dev: %d falhas." % failures)
	quit(1 if failures else 0)
