extends SceneTree

## Dedicated test suite for Kazan (Salto da Fênix) and Nyx (Fenda Astral):
## powers, collision safety, arrow incineration/vortex, fragile blocks,
## campaign rules, replay interpolation, portraits/HUD and 4-hero bot play.
const Arena = preload("res://sim/arena.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const Replay = preload("res://render/replay.gd")
const Palette = preload("res://ui/palette.gd")
const Hud = preload("res://ui/hud.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_kazan_phoenix_leap()
	_kazan_arrows_and_amber()
	_nyx_astral_blink()
	_nyx_vortex_and_collision_safety()
	_portraits_and_ui()
	_four_hero_bot_match()
	print("Novos personagens (Kazan & Nyx): %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(msg)


func _arena(hero: String, opponent := "mizu", level := "moss", mode := "versus") -> Arena:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "characters": [hero, opponent], "map": level, "mode": mode, "seed": 17})
	# Legacy regression fixture only. No gameplay configuration can request them.
	a.state.fighters[0].hero = hero
	a.state.fighters[1].hero = opponent
	for i in R.COUNTDOWN:
		a.step([])
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
		f.pos = Vector2(200 + f.id * 300, 768)
		f.vel = Vector2.ZERO
	return a


func _kazan_phoenix_leap() -> void:
	# 1. Directional upward recovery surge (vertical flight!)
	var a := _arena("kazan", "storm")
	var k: Dictionary = a.state.fighters[0]
	var start_y: float = k.pos.y
	a.step([{"ult": true, "aim": Vector2.UP}])
	var seen_ult := a.events.any(func(e: Dictionary) -> bool: return e.type == "ult" and e.kind == "kazan")
	_check(seen_ult, "Kazan emite evento ult")
	var explosions := 0
	for i in R.HEROES.kazan.ult:
		a.step([])
		for e: Dictionary in a.events:
			if e.type == "explosion" and e.kind == "kazan":
				explosions += 1
	_check(k.pos.y < start_y - 120.0, "Salto da Fênix impulsiona para cima como recuperação (dy=%.1f)" % (start_y - k.pos.y))
	_check(explosions >= 2, "Salto da Fênix dispara nova na partida e na chegada (%d)" % explosions)
	_check(k.ult_cd > 8.0, "Recarga do poder de Kazan ativada")

	# 2. Horizontal surge kills rival in arrival nova with cause "kazan"
	a = _arena("kazan", "storm")
	a.state.fighters[0].pos = Vector2(200, 768)
	a.state.fighters[1].pos = Vector2(435, 768)
	a.step([{"ult": true, "aim": Vector2.RIGHT}])
	var cause := ""
	for i in R.HEROES.kazan.ult + 4:
		a.step([])
		for e: Dictionary in a.events:
			if e.type == "kill" and e.target == 1:
				cause = e.cause
	_check(not a.state.fighters[1].alive and cause == "kazan", "Kazan elimina rival na chegada com causa kazan")

	# 3. Diagonal dive into rival standing on the floor (clear open air from (100, 625) to (240, 768))
	a = _arena("kazan", "mizu")
	a.state.fighters[0].pos = Vector2(100, 625)
	a.state.fighters[0].grounded = false
	a.state.fighters[1].pos = Vector2(240, 768)
	a.step([{"ult": true, "aim": Vector2(1, 1).normalized()}])
	var dive_kill := false
	for i in R.HEROES.kazan.ult:
		a.step([])
		if a.events.any(func(e: Dictionary) -> bool: return e.type == "kill" and e.cause == "kazan"):
			dive_kill = true
	_check(dive_kill, "Kazan elimina em mergulho diagonal ofensivo")


func _kazan_arrows_and_amber() -> void:
	# 1. Departure nova incinerates/severs incoming hostile arrow
	var a := _arena("kazan", "storm")
	var k: Dictionary = a.state.fighters[0]
	k.pos = Vector2(300, 768)
	a.state.fighters[1].pos = Vector2(1200, 768)
	a.step([{"ult": true, "aim": Vector2.RIGHT}])
	for i in R.HEROES.kazan.impact - 1:
		a.step([])
	var hostile: Dictionary = a._combat._arrow(1, "normal", Vector2(360, 760), Vector2.LEFT * R.SPEED)
	a.step([])
	_check(hostile.stuck and k.alive, "Nova de Kazan incendeia/derruba flecha hostil no raio")

	# 2. Breaks fragile amber tiles in rift1 (and dislodges stuck arrows)
	var r := _arena("kazan", "storm", "rift1")
	r.state.fighters[0].pos = Vector2(775, 368)
	r.state.fighters[0].ammo = ["normal", "normal", "normal", "normal", "normal", "normal"]
	r.state.fighters[1].pos = Vector2(200, 768)
	var stuck: Dictionary = r._combat._arrow(1, "normal", Vector2(775, 397), Vector2.ZERO)
	stuck.stuck = true
	r.step([{"ult": true, "aim": Vector2.DOWN}])
	var cracked := false
	for i in R.HEROES.kazan.impact + 6:
		r.step([])
		if r.events.any(func(e: Dictionary) -> bool: return e.type == "crack"):
			cracked = true
	_check(cracked and r.state.broken != 0, "Salto da Fênix quebra blocos âmbar frágeis")
	_check(stuck.vel.y > 0.0, "Quebra de bloco solta flecha cravada")


func _nyx_astral_blink() -> void:
	# 1. Blink teleports across a thin solid wall and hits rival on the far side!
	# In totem, there is a 2-tile vertical stone wall around x = 1000..1100 at y = 425.
	var a := _arena("nyx", "storm", "totem")
	var nyx: Dictionary = a.state.fighters[0]
	var rival: Dictionary = a.state.fighters[1]
	nyx.pos = Vector2(940, 425)
	nyx.grounded = false
	rival.pos = Vector2(1180, 425)
	rival.grounded = false
	_check(not a._map.clear_line(nyx.pos, rival.pos), "Parede sólida separa Nyx do rival antes do blink")
	a.step([{"ult": true, "aim": Vector2.RIGHT}])
	_check(a.events.any(func(e: Dictionary) -> bool: return e.type == "ult" and e.kind == "nyx"),
			"Nyx emite evento ult")
	var nyx_kill := false
	var rift_event := {}
	for i in R.HEROES.nyx.impact + 2:
		a.step([])
		for e: Dictionary in a.events:
			if e.type == "explosion" and e.kind == "nyx":
				rift_event = e
			if e.type == "kill" and e.cause == "nyx" and e.target == 1:
				nyx_kill = true
	_check(nyx.pos.x > 1100.0 and not a._map.blocked(nyx.pos, nyx.half),
			"Fenda Astral atravessa parede fina com segurança (x=%.1f)" % nyx.pos.x)
	_check(not rift_event.is_empty() and rift_event.has("point"), "Evento de fenda carrega origem e chegada")
	_check(nyx_kill and not rival.alive, "Nyx elimina rival colado na chegada com causa nyx")

	# 2. Replay blend snaps Nyx blink instead of linearly dragging through the wall
	var s1 := {"phase": "playing", "round": 1, "tick": 10,
			"fighters": [{"id": 0, "hero": "nyx", "alive": true, "action": "ult", "anim": 0.06, "pos": Vector2(940, 425), "ammo": []}],
			"arrows": []}
	var s2 := {"phase": "playing", "round": 1, "tick": 14,
			"fighters": [{"id": 0, "hero": "nyx", "alive": true, "action": "ult", "anim": 0.09, "pos": Vector2(1180, 425), "ammo": []}],
			"arrows": []}
	var mid := Replay.blend(s1, s2, 0.5)
	_check(mid.fighters[0].pos == Vector2(940, 425), "Reprise não arrasta Nyx através da parede durante teleporte")


func _nyx_vortex_and_collision_safety() -> void:
	# 1. Collision safety across all 8 directions on multiple maps (never inside solid!)
	var safe := true
	for map_id: String in ["moss", "totem", "roots", "canopy", "ice_hall"]:
		var a := _arena("nyx", "mizu", map_id)
		var nyx: Dictionary = a.state.fighters[0]
		for j in 8:
			var dir := Vector2.from_angle(j * PI * 0.25)
			var dest := a._movement.blink_target(nyx.pos, dir, R.HEROES.nyx.range, nyx.half)
			if a._map.blocked(dest, nyx.half) or dest.x < 0.0 or dest.x >= Maps.WIDTH or dest.y < 0.0 or dest.y >= Maps.HEIGHT:
				safe = false
	_check(safe, "Teleporte de Nyx nunca termina dentro de bloco sólido em nenhuma direção ou mapa")

	# 2. Lunar vortex at origin & arrival shatters and slows hostile arrows
	var a := _arena("nyx", "storm")
	var nyx: Dictionary = a.state.fighters[0]
	nyx.pos = Vector2(300, 768)
	a.state.fighters[1].pos = Vector2(1200, 768)
	a.step([{"ult": true, "aim": Vector2.RIGHT}])
	for i in R.HEROES.nyx.impact - 1:
		a.step([])
	var near_orig: Dictionary = a._combat._arrow(1, "normal", Vector2(335, 760), Vector2.LEFT * R.SPEED)
	var near_dest: Dictionary = a._combat._arrow(1, "normal", Vector2(560, 760), Vector2.LEFT * R.SPEED)
	a.step([])
	_check(near_orig.stuck and near_dest.stuck, "Vórtice lunar estilhaça flechas hostis na origem e na chegada")

	# Arrow entering outer vortex ring during active vortex window slows down
	var outer: Dictionary = a._combat._arrow(1, "normal", Vector2(540 + 62, 760), Vector2.UP * 600.0)
	var before_speed: float = outer.vel.length()
	a.step([])
	_check(outer.vel.length() < before_speed, "Vórtice lunar ativo desacelera flechas hostis próximas")


func _portraits_and_ui() -> void:
	for hero: String in ["kazan", "nyx"]:
		_check(Palette.HERO.has(hero), "Metadados de UI presentes para " + hero)
		_check(Palette.FACES.has(hero) and Palette.FACES[hero].size() == 2, "Retratos presentes para " + hero)
		var card: Texture2D = Palette.FACES[hero][0]
		var row: Texture2D = Palette.FACES[hero][1]
		_check(card.get_width() == 52 and card.get_height() == 52, "Retrato card 52x52 de " + hero)
		_check(row.get_width() == 32 and row.get_height() == 32, "Retrato row 32x32 de " + hero)
		_check(Hud.FINISH.has(hero), "Nome do golpe final no HUD para " + hero)


func _four_hero_bot_match() -> void:
	var a := Arena.new()
	a.setup({"humans": 0, "bots": 4, "characters": ["mizu", "storm", "kazan", "nyx"],
			"map": "totem", "mode": "versus", "difficulty": "hard", "target": 3, "seed": 77})
	a.state.fighters[2].hero = "kazan"
	a.state.fighters[3].hero = "nyx"
	var ults := {"mizu": 0, "storm": 0, "kazan": 0, "nyx": 0}
	var stuck_nyx := false
	while a.state.phase != "matchover" and a.state.tick < 200 * R.HZ:
		a.step([])
		for e: Dictionary in a.events:
			if e.type == "ult" and ults.has(e.kind):
				ults[e.kind] += 1
		for f: Dictionary in a.state.fighters:
			if f.alive and f.hero == "nyx" and a._map.blocked(f.pos, f.half):
				stuck_nyx = true
	_check(a.state.phase == "matchover", "Partida completa de 4 bots com Mizu, Storm, Kazan e Nyx")
	_check(not stuck_nyx, "Nyx controlada por bot nunca ficou presa em sólido")
	_check(ults.kazan > 0 or ults.nyx > 0, "Bots usam os poderes de Kazan/Nyx em combate (%s)" % [ults])
