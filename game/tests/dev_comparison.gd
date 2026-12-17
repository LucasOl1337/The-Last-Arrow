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
	for name: String in DevMode.ISA_ARCHERS:
		var id := "isa_" + name
		_check(id in roster, "Falta no elenco: " + id)
		c.open(id, "cinza")
		_check(c.clip == "idle" and c.frames(id) == DevMode.ISA_ATLAS[name].idle, "Pose própria: " + id)
		_check(c._texture(id) == DevMode.isa_texture() and c._texture(c.b) != c._texture(id), "Atlas: " + id)
	for id: String in DevMode.KNIGHT_PIPELINES + ["mizu", "storm", "vyra"]:
		c.open(id, "storm")
		_check(id in roster and not c.frames(id).is_empty(), "Corrida disponível: " + id)
		if id in DevMode.KNIGHT_PIPELINES:
			_check(c._texture(id) == DevMode.knight_texture({"knight_pipeline": id}), "Arte própria: " + id)
		elif id == "vyra":
			_check(c.frames(id) == DevMode.VYRA_ATLAS.walk, "Corrida de Vyra")
		else:
			_check(c.frames(id) == Cast.Art.CLIPS[id].walk, "Corrida de " + id)
	c.open("isa_cinza", "orla6")
	c.adjust("clip", -1)
	_check(c.clip == "walk" and c.frames(c.a).is_empty() and c.count() == 6, "Isa não empresta corrida")
	c.clip = "melee"
	_check(c.frames(c.a).is_empty() and c.frames(c.b).is_empty(), "Orla não empresta o golpe de Ferro")
	c.adjust("step", -1)
	_check(c.phase == 0.0 and c.a == "isa_cinza" and c.b == "orla6", "Sem clipes, manter a dupla")

func _clock() -> void:
	var c := Comparison.new()
	c.open("orla6", "orla16")
	var duration := Cast.knight_duration("walk")
	c.tick(duration / 2)
	_check(is_equal_approx(c.phase, .5) and c.count() == 16, "Mesma fase para as duas corridas")
	c.adjust("speed", 1)
	c.tick(duration / 2)
	_check(is_equal_approx(c.phase, .75), "Metade do ritmo")
	for i in 16:
		c.adjust("step", -1)
		var frame := posmod(11 - i, 16)
		_check(c.index(16) == frame and c.index(6) == floori(frame * 6.0 / 16), "Passo %d" % i)
		_check(not c.tick(duration / 3) and c.phase == frame / 16.0, "Pausa estável")
	c.adjust("step", 1)
	c.adjust("speed", 1)
	c.tick(duration / 16)
	_check(is_equal_approx(c.phase, 14.0 / 16), "Retoma exatamente do quadro atual")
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
	for pair in [["orla6", "orla16"], ["vyra", "isa_cinza"], ["storm", "grifo"]]:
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
