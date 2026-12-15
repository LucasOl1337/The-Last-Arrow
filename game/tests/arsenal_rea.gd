extends SceneTree

## Comprehensive Pacote B2 REA verification suite:
## All 11 Arrows, 4 Equipments, 5 Rift Orbs, 5 Chest Types + Bomb Trap,
## Ledge-Grab, Corner Correction, Last-Kill Slow-Mo, Hyper-Jump, Head-Duck,
## Expanded Shield/Dodge-Catch Hitboxes, and Pixel-Art Render/HUD coverage.
const Arena = preload("res://sim/arena.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const Arsenal = preload("res://sim/arsenal.gd")
const Effects = preload("res://render/effects.gd")
const ArsenalArt = preload("res://render/arsenal_art.gd")
const Cast = preload("res://render/cast.gd")
const Hud = preload("res://ui/hud.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	_check_catalog_and_weights()
	_check_all_11_arrows()
	_check_equipments()
	_check_all_5_orbs()
	_check_all_chest_types_and_trap()
	_check_physics_parity()
	_check_render_and_hud()
	print("Arsenal REA (Pacote B2): %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)


func _expect(ok: bool, note: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FALHA: " + note)


func _arena(map_id := "moss", mode := "versus", count := 2) -> Arena:
	var a := Arena.new()
	a.setup({"humans": count, "bots": 0, "map": map_id, "mode": mode, "seed": 17,
			"characters": ["mizu", "storm", "mizu", "storm"]})
	_run(a, R.COUNTDOWN)
	for f: Dictionary in a.state.fighters:
		f.invuln = 0.0
		f.pos = Vector2(120 + f.id * 260, 768)
		f.vel = Vector2.ZERO
		f.grounded = true
	return a


func _run(a: Arena, ticks: int, inputs: Array = []) -> void:
	for _i in ticks:
		a.step(inputs)


func _wait_for(a: Arena, ev_type: String, ticks: int) -> Dictionary:
	for _i in ticks:
		a.step([])
		for e: Dictionary in a.events:
			if e.type == ev_type:
				return e
	return {}


func _check_catalog_and_weights() -> void:
	_expect(Arsenal.ARROW_TYPES.size() == 11, "11 tipos de flecha catalogados")
	_expect(Arsenal.EQUIPMENTS.size() == 4, "4 equipamentos catalogados (shield, wings, speed_boots, mirror)")
	_expect(Arsenal.ORBS.size() == 5, "5 orbes da fenda catalogados")
	_expect(Arsenal.CHEST_TYPES.size() == 5, "5 tipos de baú catalogados")
	_expect(is_equal_approx(Arsenal.WEIGHTS.shield, 0.50) and is_equal_approx(Arsenal.WEIGHTS.wings, 0.50)
			and is_equal_approx(Arsenal.WEIGHTS.speed_boots, 0.50) and is_equal_approx(Arsenal.WEIGHTS.mirror, 0.25),
			"Pesos REA exatos para equipamentos")
	_expect(is_equal_approx(Arsenal.WEIGHTS.time_orb, 0.15) and is_equal_approx(Arsenal.WEIGHTS.dark_orb, 0.15)
			and is_equal_approx(Arsenal.WEIGHTS.lava_orb, 0.15) and is_equal_approx(Arsenal.WEIGHTS.space_orb, 0.15)
			and is_equal_approx(Arsenal.WEIGHTS.chaos_orb, 0.001) and is_equal_approx(Arsenal.WEIGHTS.bomb_trap, 0.10),
			"Pesos REA exatos para orbes (ChaosOrb 0.001) e bomb_trap (0.10)")
	_expect(is_equal_approx(Arsenal.BIG_CHEST_CHANCE, 0.03) and is_equal_approx(Arsenal.DEFAULT_ARROW_CHANCE, 0.60)
			and Arsenal.ARROW_PICKUP_AMOUNT == 2, "Constantes REA de baú e 2 flechas por pickup")


func _check_all_11_arrows() -> void:
	# 1. Normal arrow
	var a := _arena()
	a.state.fighters[0].ammo = ["normal"]
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	var ev := _wait_for(a, "kill", 40)
	_expect(ev.get("cause") == "arrow" and not a.state.fighters[1].alive, "1/11 normal: abate letal padrão")

	# 2. Bomb arrow: 100-tick fuse (~0.83s), 175 px radius, breaks fragile tiles, disarmable by dodge-catch!
	a = _arena("ice_cave")
	var f0: Dictionary = a.state.fighters[0]
	var f1: Dictionary = a.state.fighters[1]
	f0.pos = Vector2(560, 768)
	f1.pos = Vector2(730, 768) # 170 px away? Test impact at (725, 798) -> 165 px from f0, 15 px from f1
	f0.ammo = ["bomb"]
	a._combat._arrow(0, "bomb", Vector2(725, 790), Vector2.DOWN * R.SPEED)
	a.step([])
	var bomb: Dictionary = a.state.arrows[0]
	_expect(bomb.armed and bomb.fuse >= 95 and f1.alive, "2/11 bomb: arma pavio ~100 ticks sem explodir na hora")
	_run(a, 50)
	_expect(f1.alive and bomb.fuse > 0, "2/11 bomb: ainda no pavio no meio da contagem")
	var expl := _wait_for(a, "explosion", 60)
	_expect(expl.get("kind") == "bomb" and is_equal_approx(expl.get("radius", 0.0), 175.0)
			and not f1.alive and a.state.broken != 0,
			"2/11 bomb: explode após pavio com raio 175 px e destrói blocos frágeis")
	# Bomb disarm via dodge-catch!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(200, 768)
	f1.pos = Vector2(1200, 768)
	var armed_bomb := a._combat._arrow(1, "bomb", Vector2(220, 768), Vector2.ZERO)
	a._combat._arm_bomb(armed_bomb)
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	_expect(f0.catches == 1 and "bomb" in f0.ammo and a.state.arrows.is_empty(),
			"2/11 bomb: desarmada ao capturar na esquiva")

	# 3. Super Bomb: 275 px radius + cross shockwave!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(100, 768)
	# Place f1 340 px to the right of blast center (outside 275 px circle, inside 390 px cross arm!)
	f1.pos = Vector2(740, 768)
	var sb := a._combat._arrow(0, "super_bomb", Vector2(400, 768), Vector2.ZERO)
	a._combat._arm_bomb(sb)
	sb.fuse = 2
	var sb_ev := _wait_for(a, "explosion", 5)
	_expect(sb_ev.get("kind") == "super_bomb" and is_equal_approx(sb_ev.get("radius", 0.0), 275.0)
			and not f1.alive, "3/11 super_bomb: raio 275 px + onda de choque em cruz elimina alvo a 340 px")

	# 4. Laser: 1500 px/s, 0 gravity, up to 8 bounces, self-kill after bounce!
	a = _arena("ice_hall")
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	# ice_hall has solid walls at cols 0..1 (x=0..100) and 30..31 (x=1500..1600), open corridor at y=525.
	f0.pos = Vector2(160, 525)
	f0.grounded = false
	f1.pos = Vector2(800, 725)
	f0.ammo = ["laser"]
	a.step([{"shoot": true, "directional": true, "aim": Vector2.LEFT}])
	var laser: Dictionary = a.state.arrows[0]
	_expect(is_equal_approx(laser.vel.length(), 1500.0) and laser.bounces == 8,
			"4/11 laser: velocidade 1500 px/s e 8 ricochetes")
	var start_y: float = laser.pos.y
	# Let laser hit left wall at x=100, reflect RIGHT, and kill its own shooter f0!
	var self_kill := _wait_for(a, "kill", 25)
	_expect(self_kill.get("cause") == "laser" and self_kill.get("target") == 0 and not f0.alive,
			"4/11 laser: ricocheteia na parede (0 gravidade) e pode matar o próprio atirador")
	# Test multi-bounce (multiple wall reflections without gravity drop)
	a = _arena("ice_hall")
	a.state.fighters[0].pos = Vector2(800, 725)
	a.state.fighters[1].pos = Vector2(860, 725)
	var bouncer := a._combat._arrow(0, "laser", Vector2(150, 525), Vector2.LEFT * Arsenal.LASER_SPEED)
	_run(a, 160)
	_expect(bouncer.bounced and bouncer.bounces <= 6 and is_equal_approx(bouncer.pos.y, 525.0),
			"4/11 laser: múltiplos ricochetes elásticos mantendo 0 gravidade (restam %d)" % bouncer.bounces)

	# 5. Bramble: germinates crawling vines lasting 10s, lethal on contact, burned by explosion!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(120, 768)
	f1.pos = Vector2(460, 768)
	a._combat._arrow(0, "bramble", Vector2(300, 790), Vector2.DOWN * R.SPEED)
	_run(a, 20)
	_expect(a.state.brambles.size() >= 4 and a.state.brambles[0].life > 9.0,
			"5/11 bramble: germina nós de espinhos rastejantes (~10s, gerou %d nós)" % a.state.brambles.size())
	# Move f1 into brambles -> lethal!
	f1.pos = Vector2(a.state.brambles[0].pos.x, 768.0)
	f1.invuln = 0.0
	var bkill := _wait_for(a, "kill", 5)
	_expect(bkill.get("cause") == "bramble" and not f1.alive, "5/11 bramble: espinhos são letais ao contato")
	# Explosion burns brambles!
	var center: Vector2 = a.state.brambles[0].pos
	a._combat._blast(center, 0, "bomb", Arsenal.BOMB_RADIUS)
	_expect(a.state.brambles.size() == 0, "5/11 bramble: explosão queima e limpa os espinhos")

	# 6. Drill: enters drilling state through solid stone, emerges with 0.25s straight flight, kills rival behind wall!
	a = _arena("totem")
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	# totem rows 6..8 cols 10..11 (x=500..600, y=300..450) is solid stone pillar!
	f0.pos = Vector2(450, 380)
	f0.grounded = false
	f1.pos = Vector2(670, 380)
	f1.grounded = false
	var d_arrow := a._combat._arrow(0, "drill", Vector2(470, 380), Vector2.RIGHT * R.SPEED)
	var saw_drilling := false
	var saw_emerged := false
	var dkill := {}
	for _i in 60:
		a._combat.step()
		if d_arrow.get("drilling", false):
			saw_drilling = true
		if d_arrow.get("drilled", false) and d_arrow.get("drill_after", 0.0) > 0.15:
			saw_emerged = true
		for e: Dictionary in a.events:
			if e.type == "kill":
				dkill = e
		if not dkill.is_empty():
			break
	_expect(saw_drilling and saw_emerged and dkill.get("cause") == "drill" and not f1.alive,
			"6/11 drill: entra em drilling atravessando pedra sólida, emerge reto por 0.25s e elimina rival atrás da parede")

	# 7. Bolt: 90° electric zig-zag homing + ShockCircle (140 px) on dodge-catch!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(200, 768)
	f1.pos = Vector2(360, 560) # sharply ABOVE the rightward trajectory!
	var bolt := a._combat._arrow(0, "bolt", Vector2(360, 768), Vector2.RIGHT * R.SPEED)
	bolt.turn_cd = 1
	_run(a, 3)
	_expect(absf(bolt.vel.normalized().dot(Vector2.UP)) > 0.95,
			"7/11 bolt: curva elétrica de 90° em direção ao alvo perpendicular")
	# ShockCircle on catch!
	a = _arena("moss", "versus", 3)
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	var f2: Dictionary = a.state.fighters[2]
	f0.pos = Vector2(200, 768)
	f1.pos = Vector2(360, 768)
	f2.pos = Vector2(450, 768) # 90 px from f1 -> inside 140 px ShockCircle!
	a._combat._arrow(0, "bolt", Vector2(342, 768), Vector2.RIGHT * R.SPEED)
	a.step([{}, {"dash": true, "move": Vector2.LEFT}, {}])
	var shock_ev := {}
	var shock_kill := {}
	for e: Dictionary in a.events:
		if e.type == "shock":
			shock_ev = e
		if e.type == "kill" and e.cause == "shock":
			shock_kill = e
	_expect(not shock_ev.is_empty() and is_equal_approx(shock_ev.get("radius", 0.0), 140.0)
			and not f2.alive and shock_kill.get("target") == 2,
			"7/11 bolt: captura na esquiva dispara ShockCircle 140 px eletrocutando rival próximo")

	# 8. Feather: 1800 px/s, 0 gravity, 1.5x magnetism!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(120, 768)
	f1.pos = Vector2(400, 768)
	f0.ammo = ["feather"]
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	var feather: Dictionary = a.state.arrows[0]
	_expect(is_equal_approx(feather.vel.length(), 1800.0) and Arsenal.arrow_gravity("feather", 1.0) == 0.0,
			"8/11 feather: 1800 px/s e 0 gravidade")
	# Compare magnetism turn rate: feather vs normal
	var f_test := a._combat._arrow(0, "feather", Vector2(200, 768), Vector2.RIGHT.rotated(-0.3) * 1800.0)
	var f_before: Vector2 = f_test.vel
	a._combat._seek(f_test, 0.0)
	var f_turn := absf(f_before.angle_to(f_test.vel))
	var n_test := a._combat._arrow(0, "normal", Vector2(200, 768), Vector2.RIGHT.rotated(-0.3) * R.SPEED)
	var n_before: Vector2 = n_test.vel
	a._combat._seek(n_test, 0.0)
	var n_turn := absf(n_before.angle_to(n_test.vel))
	_expect(f_turn > n_turn * 1.45, "8/11 feather: magnetismo 1.5x mais forte que flecha comum")

	# 9. Trigger: remote mine sticks armed, owner detonates on shoot (even with empty quiver), rival dodge-catch steals control!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(120, 768)
	f1.pos = Vector2(470, 768)
	f0.ammo = ["trigger"]
	var mine := a._combat._arrow(0, "trigger", Vector2(400, 790), Vector2.DOWN * R.SPEED)
	_run(a, 5)
	_expect(mine.stuck and mine.armed and mine.owner == 0 and f1.alive, "9/11 trigger: crava e arma como mina remota")
	f0.ammo.clear() # Empty quiver must still detonate!
	a._runtime[0].trigger_cd = 0
	a.step([{"shoot": true}])
	var has_mine: bool = a.state.arrows.any(func(x: Dictionary) -> bool: return x.kind == "trigger")
	_expect(not f1.alive and not has_mine,
			"9/11 trigger: dono detona remotamente ao apertar tiro mesmo sem munição")
	# Ownership transfer when rival dodge-catches armed trigger mine!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(140, 768)
	f1.pos = Vector2(360, 768)
	var stolen := a._combat._arrow(0, "trigger", Vector2(375, 768), Vector2.ZERO)
	stolen.stuck = true
	stolen.armed = true
	a.step([{}, {"dash": true, "move": Vector2.RIGHT}])
	_expect(stolen.owner == 1 and stolen.armed, "9/11 trigger: captura na esquiva transfere controle remoto para o rival")
	f0.pos = Vector2(375, 768)
	f1.pos = Vector2(100, 768)
	a._runtime[1].trigger_cd = 0
	a.step([{}, {"shoot": true}])
	_expect(not f0.alive and f1.alive, "9/11 trigger: novo dono detona a mina contra o atirador original")

	# 10. Prism: imprisons in 150x150 crystal block for 2.0s; hitting prism shatters and kills!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(120, 768)
	f1.pos = Vector2(320, 768)
	f0.ammo = ["prism", "normal"]
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	var prism_ev := _wait_for(a, "prism", 30)
	_expect(not prism_ev.is_empty() and a.state.prisms.size() == 1
			and is_equal_approx(a.state.prisms[0].size, 150.0)
			and f1.alive and f1.imprisoned,
			"10/11 prism: aprisiona alvo em bloco cristalino 150x150 px vivo por 2.0s")
	# Fire second arrow into the prism -> shatters and eliminates prisoner!
	a._runtime[0].shot = 0
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	var shatter_kill := _wait_for(a, "kill", 30)
	_expect(shatter_kill.get("cause") == "prism" and not f1.alive and a.state.prisms.is_empty(),
			"10/11 prism: acertar o prisma estilhaça e elimina o prisioneiro")

	# 11. Toy arrow: non-lethal suction knockback, does NOT break shield!
	a = _arena()
	f0 = a.state.fighters[0]
	f1 = a.state.fighters[1]
	f0.pos = Vector2(120, 768)
	f1.pos = Vector2(280, 768)
	f1.shield = true
	f0.ammo = ["toy", "toy"]
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	_run(a, 20)
	_expect(f1.alive and f1.shield, "11/11 toy: quica no escudo sem quebrar e sem matar")
	f1.shield = false
	f1.vel = Vector2.ZERO
	a._runtime[0].shot = 0
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	_run(a, 14)
	_expect(f1.alive and f1.vel.x > 100.0, "11/11 toy: não-letal, aplica empurrão/knockback no alvo")


func _check_equipments() -> void:
	# 1. Shield with expanded 80x90 hitbox
	var a := _arena()
	var f1: Dictionary = a.state.fighters[1]
	f1.pos = Vector2(400, 768)
	f1.shield = true
	# Arrow passes at dx=34 (outside body half 17+3=20, inside expanded shield half 40!)
	a._combat._arrow(0, "normal", Vector2(366, 768), Vector2.DOWN * R.SPEED)
	a.step([])
	_expect(f1.alive and not f1.shield and f1.invuln > 0.4,
			"Equipamento shield: hitbox expandida 80x90 intercepta flecha e quebra escudo")

	# 2. Wings: flap in air + reduced fall speed
	a = _arena()
	var f0: Dictionary = a.state.fighters[0]
	f0.pos = Vector2(650, 500)
	f0.grounded = false
	f0.vel = Vector2(0, 600)
	_expect(Arsenal.give_equipment(f0, "wings") and f0.wings, "Equipamento wings: concedido corretamente")
	a.step([{"jump": true, "jump_held": true}])
	_expect(f0.vel.y < -350.0, "Equipamento wings: bate asas no ar subindo (vel.y=%.1f)" % f0.vel.y)
	f0.vel.y = 600.0
	a.step([{}])
	_expect(f0.vel.y <= Arsenal.WINGS_MAX_FALL + 1.0, "Equipamento wings: limita queda máxima para %.0f" % Arsenal.WINGS_MAX_FALL)

	# 3. Speed Boots: 1.4x horizontal speed
	a = _arena()
	f0 = a.state.fighters[0]
	var f_plain: Dictionary = a.state.fighters[1]
	f0.pos = Vector2(120, 768)
	f_plain.pos = Vector2(120, 768)
	f_plain.hero = "mizu"
	Arsenal.give_equipment(f0, "speed_boots")
	_run(a, 20, [{"move": Vector2.RIGHT}, {"move": Vector2.RIGHT}])
	_expect(f0.vel.x > f_plain.vel.x * 1.35 and is_equal_approx(f0.vel.x, R.HEROES.mizu.run * 1.4),
			"Equipamento speed_boots: 1.4x velocidade horizontal (%.1f vs %.1f)" % [f0.vel.x, f_plain.vel.x])

	# 4. Mirror: 0.20 opacity stealth, reveals when aiming/shooting/dashing
	a = _arena()
	f0 = a.state.fighters[0]
	Arsenal.give_equipment(f0, "mirror")
	_expect(f0.mirror and is_equal_approx(f0.cloak_alpha, 0.20), "Equipamento mirror: opacidade base 0.20")
	a.step([{"shoot_held": true, "aim": Vector2.UP}])
	_expect(f0.cloak_alpha > 0.45, "Equipamento mirror: revela ao mirar/atirar (alpha=%.2f)" % f0.cloak_alpha)
	a.step([{"cancel": true}])
	_run(a, 60)
	_expect(is_equal_approx(f0.cloak_alpha, 0.20), "Equipamento mirror: volta à invisibilidade 0.20")


func _check_all_5_orbs() -> void:
	# 1. Time Orb
	var a := _arena()
	var f0: Dictionary = a.state.fighters[0]
	a.state.chests.append(Arsenal.make_chest(f0.pos, "time_orb"))
	a.step([])
	_expect(a.state.orbs.time >= 4.9 and is_equal_approx(a.state.orbs.time_rate, 0.5)
			and is_equal_approx(Arsenal.effective_time_rate(a.state), 0.5),
			"Orbe 1/5 time_orb: TimeRate=0.5 por 5-6s")

	# 2. Dark Orb
	a = _arena()
	f0 = a.state.fighters[0]
	a.state.chests.append(Arsenal.make_chest(f0.pos, "dark_orb"))
	a.step([])
	_expect(a.state.orbs.dark >= 9.9 and a.state.orbs.dark <= 15.0,
			"Orbe 2/5 dark_orb: escuridão ativa por 10-15s (%.1fs)" % a.state.orbs.dark)

	# 3. Lava Orb
	a = _arena()
	f0 = a.state.fighters[0]
	var f1: Dictionary = a.state.fighters[1]
	f0.pos = Vector2(300, 568) # high platform safe
	f1.pos = Vector2(300, 768) # bottom floor at y=800 -> hit by rising lava!
	a.state.chests.append(Arsenal.make_chest(f0.pos, "lava_orb"))
	a.step([])
	_expect(a.state.orbs.lava_phase == "rise", "Orbe 3/5 lava_orb: maré de magma inicia subida")
	var lava_kill := _wait_for(a, "kill", 220)
	_expect(lava_kill.get("cause") == "lava" and not f1.alive and a.state.orbs.lava_y < 800.0,
			"Orbe 3/5 lava_orb: maré sobe pela arena e elimina quem tocar")

	# 4. Space Orb
	a = _arena()
	f0 = a.state.fighters[0]
	f0.pos = Vector2(650, 450)
	f0.grounded = false
	a.state.chests.append(Arsenal.make_chest(f0.pos, "space_orb"))
	a.step([])
	_run(a, 45)
	_expect(a.state.orbs.space > 9.0 and a.state.orbs.space_speed > 50.0
			and a.state.orbs.space_offset != Vector2.ZERO,
			"Orbe 4/5 space_orb: ativa rolagem contínua da arena")

	# 5. Chaos Orb (activates ALL orbs simultaneously!)
	a = _arena()
	f0 = a.state.fighters[0]
	a.state.chests.append(Arsenal.make_chest(f0.pos, "chaos_orb"))
	a.step([])
	_expect(a.state.orbs.chaos and a.state.orbs.time > 4.0 and a.state.orbs.dark > 9.0
			and a.state.orbs.lava_phase == "rise" and a.state.orbs.space > 9.0,
			"Orbe 5/5 chaos_orb: ativa todos os efeitos de orbe juntos")


func _check_all_chest_types_and_trap() -> void:
	# 1. Normal chest grants +2 arrows!
	var a := _arena()
	var f0: Dictionary = a.state.fighters[0]
	f0.ammo = ["normal"]
	a.state.chests.append(Arsenal.make_chest(f0.pos, "laser", "normal"))
	a.step([])
	_expect(f0.ammo.size() == 3 and f0.ammo[0] == "laser" and f0.ammo[1] == "laser",
			"Baú Normal: entrega exatamente +2 flechas no topo da aljava")

	# 2. AutoOpen chest opens automatically without touch
	a = _arena()
	var auto_c := Arsenal.make_chest(Vector2(800, 678), "feather", "auto_open")
	auto_c.auto_timer = 5
	a.state.chests.append(auto_c)
	_run(a, 6)
	_expect(auto_c.open and auto_c.vy < 0.0, "Baú AutoOpen: abre sozinho após timer sem toque")

	# 3. Large chest spits 3 items in a fan arc!
	a = _arena()
	f0 = a.state.fighters[0]
	a.state.chests.append(Arsenal.make_chest(f0.pos, "bomb", "large", ["laser", "wings", "feather"]))
	a.step([])
	_expect(a.state.chests.size() == 3 and a.state.chests[0].vx < 0.0 and a.state.chests[2].vx > 0.0,
			"Baú Grande (Large): cospe 3 itens simultâneos em arco")

	# 4. Special chest grants guaranteed item
	a = _arena()
	f0 = a.state.fighters[0]
	a.state.chests.append(Arsenal.make_chest(f0.pos, "speed_boots", "special"))
	a.step([])
	_expect(f0.speed_boots and a.state.chests.is_empty(), "Baú Special: entrega item determinístico")

	# 5. Bottomless chest dispenses and re-arms indefinitely!
	a = _arena()
	f0 = a.state.fighters[0]
	f0.ammo = []
	var bchest := Arsenal.make_chest(f0.pos, "prism", "bottomless")
	a.state.chests.append(bchest)
	a.step([])
	_expect(f0.ammo.size() == 2 and a.state.chests.size() == 1 and bchest.rearm > 0,
			"Baú Bottomless: entrega item e entra em recarga")
	bchest.rearm = 1
	f0.pos = Vector2(1200, 768)
	a.step([])
	_expect(not bchest.open and bchest.rearm == 0, "Baú Bottomless: reabre pronto para novo item")

	# 6. Bomb Trap chest ignites 0.67s (80 ticks) fuse and explodes!
	a = _arena()
	f0 = a.state.fighters[0]
	a.state.chests.append(Arsenal.make_chest(f0.pos, "bomb_trap", "normal"))
	a.step([])
	_expect(a.state.traps.size() == 1 and f0.alive and a.state.traps[0].fuse == Arsenal.BOMB_TRAP_FUSE - 1,
			"Baú Armadilha (bomb_trap): acende pavio de 0.67s (80 ticks)")
	var trap_kill := _wait_for(a, "kill", 85)
	_expect(trap_kill.get("cause") == "bomb_trap" and not f0.alive,
			"Baú Armadilha (bomb_trap): explode após 0.67s matando quem ficou perto")


func _check_physics_parity() -> void:
	# 1. Ledge-Grab + Ledge-Hop!
	var a := _arena("moss")
	var f0: Dictionary = a.state.fighters[0]
	# moss row 12 (y=600..650), cols 5..10 (x=250..550): left face at x=250, top at y=600!
	# Place f0 airborne right beside x=250 with head near y=600 (center y=634 -> head=602) and low vy!
	f0.pos = Vector2(232, 634)
	f0.vel = Vector2(0, 40)
	f0.grounded = false
	a.step([{"move": Vector2.RIGHT}])
	_expect(f0.action == "ledge" and f0.vel == Vector2.ZERO and a._runtime[0].ledge == 1,
			"Física REA: Ledge-Grab agarra automaticamente a borda da plataforma")
	a.step([{"jump": true, "jump_held": true, "move": Vector2.RIGHT}])
	_expect(f0.vel.y < -600.0 and a._runtime[0].ledge == 0,
			"Física REA: Ledge-Hop sobe suavemente da borda")
	_run(a, 45, [{"jump_held": true, "move": Vector2.RIGHT}])
	_expect(f0.pos.x > 250.0 and f0.pos.y < 600.0,
			"Física REA: Ledge-Hop escala sobre a borda da plataforma")
	_run(a, 65, [{}])
	_expect(f0.grounded and is_equal_approx(f0.pos.y, 568.0),
			"Física REA: Ledge-Hop aterrissa suavemente no topo da plataforma")

	# 2. Corner Correction (Squish-Wiggle)!
	a = _arena("moss")
	f0 = a.state.fighters[0]
	# moss row 12 platform spans x=250..550, bottom face y=650.
	# Position f0 rising just clipping the left corner at x=250 by 8 px: right edge = 258 -> center = 241, top = 652 -> center = 684!
	f0.pos = Vector2(241, 684)
	f0.vel = Vector2(0, -600)
	f0.grounded = false
	a.step([{"jump_held": true}])
	_expect(f0.pos.x < 236.0 and f0.vel.y < -400.0,
			"Física REA: Corner Correction desvia da quina ao pular sem travar a cabeça (x=%.1f, vy=%.1f)" % [f0.pos.x, f0.vel.y])

	# 3. Last-Kill Slow-Mo!
	a = _arena()
	f0 = a.state.fighters[0]
	a.state.fighters[1].pos = Vector2(260, 768)
	_expect(is_equal_approx(a.state.slowmo_rate, 1.0), "Física REA: slowmo_rate começa em 1.0")
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	_wait_for(a, "kill", 30)
	_expect(is_equal_approx(a.state.slowmo_rate, 0.5) and is_equal_approx(Arsenal.effective_time_rate(a.state), 0.5),
			"Física REA: Last-Kill Slow-Mo cai para TimeRate=0.5 no abate decisivo")
	_run(a, 110)
	_expect(is_equal_approx(a.state.slowmo_rate, 1.0), "Física REA: Last-Kill Slow-Mo recupera suavemente para 1.0")

	# 4. Hyper-Jump momentum preservation!
	a = _arena()
	f0 = a.state.fighters[0]
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	_run(a, 4, [{"move": Vector2.RIGHT}])
	a.step([{"jump": true, "jump_held": true, "move": Vector2.RIGHT}])
	var launch_vx: float = f0.vel.x
	_run(a, 24, [{"jump_held": true, "move": Vector2.RIGHT}])
	_expect(f0.hyper and f0.vel.x > R.HEROES.mizu.run * 1.35 and launch_vx > 750.0,
			"Física REA: Hyper-Jump ativa estado hyper e preserva impulso acima da corrida (vx=%.1f)" % f0.vel.x)

	# 5. Head-Duck reduces hitbox (R.LOW.y == 15) so crouching ducks under head/chest-height arrow!
	a = _arena()
	f0 = a.state.fighters[0]
	var f1: Dictionary = a.state.fighters[1]
	f0.pos = Vector2(120, 768)
	f1.pos = Vector2(280, 768)
	# Standing top = 736, crouching top = 770. Arrow at y=744 hits standing, clears crouching!
	a._combat._arrow(0, "normal", Vector2(140, 744), Vector2.RIGHT * R.SPEED)
	_run(a, 20, [{}, {"crouch": true}])
	_expect(f1.alive and f1.half == R.LOW and R.LOW.y == 15.0,
			"Física REA: Head-Duck reduz hitbox para 34x30 e desvia de flecha horizontal à altura do peito")
	# Same arrow height kills standing archer!
	a = _arena()
	f1 = a.state.fighters[1]
	f1.pos = Vector2(280, 768)
	a._combat._arrow(0, "normal", Vector2(140, 744), Vector2.RIGHT * R.SPEED)
	_run(a, 20)
	_expect(not f1.alive, "Física REA: mesma flecha atinge arqueiro em pé")

	# 6. Expanded dodge_catch hitbox (60x80 px)!
	a = _arena()
	f1 = a.state.fighters[1]
	f1.pos = Vector2(400, 768)
	# Arrow at dx = -27 (outside normal body 17+3=20, inside expanded dodge_catch 30!)
	a._combat._arrow(0, "normal", Vector2(373, 768), Vector2.DOWN * R.SPEED)
	a.step([{}, {"dash": true, "move": Vector2.LEFT}])
	_expect(f1.catches == 1, "Física REA: hitbox expandida de dodge_catch (60x80) captura flecha rente")


func _check_render_and_hud() -> void:
	var fx := Effects.new()
	for kind: String in Arsenal.ARROW_TYPES:
		var sheet := fx._sheet(kind + ":mizu")
		_expect(sheet != null and sheet.get_width() > 0, "Render pixel-art: sprite gerado para flecha " + kind)
		_expect(Effects.LOOT.has(kind), "Render pixel-art: ícone de loot para flecha " + kind)
		_expect(Hud.ARROW_ICONS.has(kind), "HUD: ícone de aljava distinto para flecha " + kind)
		_expect(Arsenal.NAMES_PT.has(kind) and Arsenal.LOOT_NOTICES.has(kind), "PT-BR: nome e aviso para " + kind)
	for item: String in Arsenal.EQUIPMENTS + Arsenal.ORBS + ["bomb_trap", "gem"]:
		_expect(Effects.LOOT.has(item), "Render pixel-art: ícone de loot para " + item)
		_expect(Arsenal.NAMES_PT.has(item) and Arsenal.LOOT_NOTICES.has(item), "PT-BR: nome e aviso para " + item)
	fx.free()
