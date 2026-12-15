extends SceneTree

## Mede a física do arqueiro e da flecha na simulação, sem tela.
## godot --headless --path game --script "$PWD/tools/fisica-medidas.gd" [-- saida.json]
## Unidades: 1 bloco = 50 unidades da arena, 120 passos por segundo.
## Só usa a interface pública da arena, então mede qualquer versão do jogo.
const Arena = preload("res://sim/arena.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
const BLOCK := 50.0
var out := {}


func _initialize() -> void:
	for hero: String in R.ROSTER:
		out[hero] = _hero(hero)
	out.arrow = _arrow_numbers()
	var text := JSON.stringify(out, "  ", false)
	print(text)
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var file := FileAccess.open(args[0], FileAccess.WRITE)
		file.store_string(text)
	quit()


## Arena de dois arqueiros, com o primeiro parado no piso de pedra aberto de
## moss (x = 1150, aberto para a direita até atravessar a borda) e o outro longe.
func _arena(hero: String, x := 1150.0) -> Arena:
	var a := Arena.new()
	a.setup({"humans": 2, "bots": 0, "characters": [hero, "storm"], "mode": "versus", "seed": 7})
	for i in R.COUNTDOWN:
		a.step([])
	var f: Dictionary = a.state.fighters[0]
	f.pos = Vector2(x, 800.0 - R.HALF.y)
	f.vel = Vector2.ZERO
	f.invuln = 0.0
	# O outro fica de pé no alto de moss, protegido, fora de todas as medidas.
	a.state.fighters[1].pos = Vector2(800, 150.0 - R.HALF.y)
	a.state.fighters[1].invuln = 99.0
	return a


func _travel(from: float, to: float) -> float:
	return Maps.delta(Vector2(from, 0), Vector2(to, 0)).x


func _hero(hero: String) -> Dictionary:
	var r := {}
	var run: float = R.HEROES[hero].run
	r.run_blocks_s = run / BLOCK
	# Aceleração: passos até 95 % da corrida.
	var a := _arena(hero)
	var f: Dictionary = a.state.fighters[0]
	var ticks := 0
	while absf(f.vel.x) < run * 0.95 and ticks < 240:
		a.step([{"move": Vector2.RIGHT}])
		ticks += 1
	r.accel_ticks = ticks
	for i in 30:
		a.step([{"move": Vector2.RIGHT}])
	# Parada: passos até zerar e quanto desliza depois de soltar.
	var x0: float = f.pos.x
	ticks = 0
	while absf(f.vel.x) > 0.0 and ticks < 240:
		a.step([{}])
		ticks += 1
	r.stop_ticks = ticks
	r.stop_slide_px = _travel(x0, f.pos.x) * 0.6
	# Inversão em velocidade máxima: deriva para o lado antigo.
	for i in 40:
		a.step([{"move": Vector2.RIGHT}])
	x0 = f.pos.x
	var furthest := 0.0
	ticks = 0
	var turned := -1
	for i in 60:
		a.step([{"move": Vector2.LEFT}])
		furthest = maxf(furthest, _travel(x0, f.pos.x))
		if turned < 0 and f.vel.x < 0.0:
			turned = i + 1
	r.reverse_drift_px = furthest * 0.6
	r.reverse_ticks = turned
	# Toques curtos: deslocamento total de 1, 2, 4 e 8 passos segurando.
	r.tap_px = {}
	for hold in [1, 2, 4, 8]:
		a = _arena(hero)
		f = a.state.fighters[0]
		x0 = f.pos.x
		for i in hold:
			a.step([{"move": Vector2.RIGHT}])
		for i in 40:
			a.step([{}])
		r.tap_px[str(hold)] = snappedf(_travel(x0, f.pos.x) * 0.6, 0.01)
	# Pulo completo e pulo curto, em x = 1425, sem teto até a linha 3.
	for kind in ["full", "tap"]:
		a = _arena(hero, 1425.0)
		f = a.state.fighters[0]
		var y0: float = f.pos.y
		var top := 0.0
		var apex := 0
		var land := 0
		for i in 240:
			var held: bool = kind == "full" or i == 0
			a.step([{"jump": i == 0, "jump_held": held}])
			if y0 - f.pos.y > top:
				top = y0 - f.pos.y
				apex = i + 1
			if i > 2 and f.grounded:
				land = i + 1
				break
		r[kind + "_jump_blocks"] = snappedf(top / BLOCK, 0.01)
		r[kind + "_apex_ticks"] = apex
		r[kind + "_air_ticks"] = land
	# Queda: velocidade máxima normal e segurando para baixo.
	for kind in ["fall", "fast"]:
		a = _arena(hero)
		f = a.state.fighters[0]
		f.pos = Vector2(1425, 100)
		f.grounded = false
		var top := 0.0
		for i in 90:
			a.step([{"move": Vector2.DOWN if kind == "fast" else Vector2.ZERO}])
			top = maxf(top, f.vel.y)
		r[kind + "_max_blocks_s"] = snappedf(top / BLOCK, 0.01)
	# Esquiva: duração, distância durante a esquiva e o quanto desliza depois.
	r.dash = {}
	for side in [1, -1]:
		var ends := []
		for attempt in 3:
			a = _arena(hero, 1500.0)
			f = a.state.fighters[0]
			x0 = f.pos.x
			a.step([{"dash": true, "move": Vector2(side, 0)}])
			var dashing := 1
			while f.action == "dash" and dashing < 120:
				a.step([{}])
				dashing += 1
			var during := absf(_travel(x0, f.pos.x))
			for i in 60:
				a.step([{}])
			var total := absf(_travel(x0, f.pos.x))
			ends.append(snappedf(total, 0.001))
			r.dash["ticks"] = dashing
			r.dash["during_blocks"] = snappedf(during / BLOCK, 0.01)
			r.dash["after_px"] = snappedf((total - during) * 0.6, 0.01)
			r.dash["total_blocks"] = snappedf(total / BLOCK, 0.01)
		r.dash["ends_" + ("right" if side > 0 else "left")] = ends
	# Esquiva seguida de inversão: quanto ainda anda para o lado da esquiva.
	a = _arena(hero, 1500.0)
	f = a.state.fighters[0]
	a.step([{"dash": true, "move": Vector2.RIGHT}])
	while f.action == "dash":
		a.step([{}])
	x0 = f.pos.x
	furthest = 0.0
	for i in 30:
		a.step([{"move": Vector2.LEFT}])
		furthest = maxf(furthest, _travel(x0, f.pos.x))
	r.dash["reverse_drift_px"] = snappedf(furthest * 0.6, 0.01)
	# Parede: deslize segurando contra a parede direita de ice_hall
	# (x = 1500, linhas 7 a 10), chegando a 600 unidades/s, e o pulo na parede.
	var w := Arena.new()
	w.setup({"humans": 2, "bots": 0, "characters": [hero, "storm"], "map": "ice_hall", "seed": 7})
	for i in R.COUNTDOWN:
		w.step([])
	f = w.state.fighters[0]
	f.pos = Vector2(1500 - R.HALF.x, 380)
	f.vel = Vector2(0, 600)
	f.grounded = false
	ticks = 0
	var slow := -1
	for i in 24:
		w.step([{"move": Vector2.RIGHT}])
		if slow < 0 and f.vel.y <= 200.0:
			slow = i + 1
	r.wall_slide_blocks_s = snappedf(f.vel.y / BLOCK, 0.01)
	r.wall_brake_ticks = slow
	w.step([{"move": Vector2.RIGHT, "jump": true, "jump_held": true}])
	r.wall_jump = [snappedf(f.vel.x / BLOCK, 0.01), snappedf(f.vel.y / BLOCK, 0.01)]
	return r


func _arrow_numbers() -> Dictionary:
	var r := {}
	var a := _arena("mizu", 1150.0)
	var f: Dictionary = a.state.fighters[0]
	# Parado na plataforma do alto de moss (x 650..950, topo em y = 150),
	# atirando para a direita pela linha 2, que não tem plataformas: nada
	# cruza o caminho por 20 blocos, atravessando a borda.
	a.state.fighters[1].pos = Vector2(1300, 800 - R.HALF.y)
	f.pos = Vector2(920.0, 150.0 - R.HALF.y)
	a.step([{}])
	a.step([{"shoot": true, "aim": Vector2.RIGHT}])
	var arrow: Dictionary = a.state.arrows[0]
	r.speed_blocks_s = snappedf(arrow.vel.length() / BLOCK, 0.01)
	var start: Vector2 = arrow.pos
	var marks := {"5": 250.0, "10": 500.0, "15": 750.0, "20": 1000.0}
	r.drop_px = {}
	r.time_s = {}
	var dx := 0.0
	var last: Vector2 = start
	for i in 600:
		a.step([])
		if arrow.stuck:
			break
		dx += absf(_travel(last.x, arrow.pos.x))
		last = arrow.pos
		for key: String in marks:
			if not r.drop_px.has(key) and dx >= marks[key]:
				r.drop_px[key] = snappedf((arrow.pos.y - start.y) * 0.6, 0.1)
				r.time_s[key] = snappedf((i + 1) / float(R.HZ), 0.001)
	# Correndo: velocidade da flecha com a herança do movimento.
	a = _arena("mizu", 1150.0)
	f = a.state.fighters[0]
	for i in 30:
		a.step([{"move": Vector2.RIGHT}])
	a.step([{"move": Vector2.RIGHT, "shoot": true, "aim": Vector2.RIGHT}])
	r.running_speed_blocks_s = snappedf(a.state.arrows[0].vel.length() / BLOCK, 0.01)
	# Cravada: atira contra a parede esquerda de moss (x 0..150, y 500..550)
	# e mede a distância da ponta até a face e o ângulo final.
	r.stuck = []
	for aim: Vector2 in [Vector2(-1, 0), Vector2(-1, -0.12), Vector2(-1, 0.3), Vector2(0, 1), Vector2(0.6, 1), Vector2(0, -1)]:
		a = _arena("mizu", 1150.0)
		f = a.state.fighters[0]
		f.pos = Vector2(400, 768) if aim.y >= 0.0 else Vector2(400, 768)
		if aim.x < 0.0:
			f.pos = Vector2(330, 520)
			f.grounded = false
		var dir := aim.normalized()
		a.step([{"shoot": true, "aim": dir}])
		var shot: Dictionary = a.state.arrows[0] if not a.state.arrows.is_empty() else {}
		var flight_angle := dir.angle()
		for i in 240:
			if shot.is_empty() or shot.stuck:
				break
			flight_angle = shot.vel.angle()
			a.step([])
		if shot.is_empty():
			continue
		var p: Vector2 = shot.pos
		var heading := Vector2.from_angle(shot.angle)
		# Distância até a superfície ao longo da direção do voo.
		var gap := 0.0
		while gap < 40.0 and not a._map.solid(p + heading * gap):
			gap += 0.05
		r.stuck.append({"aim": [snappedf(dir.x, 0.01), snappedf(dir.y, 0.01)], "pos": [snappedf(p.x, 0.01), snappedf(p.y, 0.01)],
				"gap_to_surface": snappedf(gap, 0.05), "angle_deg": snappedf(rad_to_deg(shot.angle), 0.1),
				"flight_deg": snappedf(rad_to_deg(flight_angle), 0.1), "vel": [shot.vel.x, shot.vel.y]})
	return r
