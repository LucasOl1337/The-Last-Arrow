extends SceneTree

## godot --headless --path game --script res://tests/cast.gd
## For thumbnails add -- --capture on a graphics bench without --headless.
const Cast = preload("res://render/cast.gd")
const Effects = preload("res://render/effects.gd")
const PixelScreen = preload("res://render/pixel_screen.gd")
const R = preload("res://sim/rules.gd")
const HEROES := R.ROSTER
const ACTIONS := ["idle", "run", "jump", "fall", "aim", "shoot", "dash", "melee", "ult", "crouch", "wall", "death"]
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		push_error(message)
		failures += 1


func _actor(id: int, action: String, feet: Vector2, facing: int) -> Dictionary:
	var h := R.LOW if action == "crouch" else R.HALF
	return {
		"hero": HEROES[id % HEROES.size()], "id": id % 4, "alive": action != "death", "half": h,
		"pos": feet - Vector2(0, h.y), "vel": Vector2(400 * facing, 0), "grounded": true,
		"facing": facing, "aim": Vector2(facing, 0), "invuln": 0.0, "action": action, "anim": 0.0,
	}


func _check_atlas(id: int) -> void:
	var hero: String = HEROES[id]
	var clips: Dictionary = Cast.Art.CLIPS[hero]
	var tex: Texture2D = Cast.TEXTURES[hero]
	var image := tex.get_image()
	var bounds := Rect2i(0, 0, image.get_width(), image.get_height() >> 1)
	_check_palette(hero, image, bounds)
	var total := 0
	for seq: Array in clips.values():
		for frame: Array in seq:
			var rect := Rect2i(frame[0], frame[1], frame[2], frame[3])
			_check(bounds.encloses(rect), hero + " fora do atlas")
			_check(image.get_region(rect).get_used_rect().has_area(), hero + " sem imagem")
			rect.position.y += bounds.size.y
			_check(image.get_region(rect).get_used_rect().has_area(), hero + " sem contorno")
			_check(frame[3] <= 128 * Cast.Art.DENSITY, hero + " maior que a grade da arena")
			total += 1
	_check(total == [182, 226][id], "Total de poses de " + hero)
	_check(clips.has("wall") and clips.wall.size() >= 2, hero + " deve ter animação dedicada de parede")
	if clips.has("idle_left"):
		_check(clips.has("wall_left") and clips.wall_left.size() >= 2, hero + " deve ter wall_left dedicado")
	_check(clips.crouch.size() >= 3, hero + " deve ter animação legítima de agache multi-frame")
	_check(clips.crouch[-1][3] < clips.idle[0][3] and clips.crouch[-1][3] >= int(clips.idle[0][3] * 0.72),
			hero + " agache deve ser mais baixo por postura natural sem achatamento extremo")
	for left: bool in [false, true]:
		for action: String in ACTIONS:
			var actor := _actor(id, action, Vector2.ZERO, -1 if left else 1)
			for t: float in [0.0, 0.47, 0.99]:
				var frame := Cast._pose(actor, action, t, left)
				_check(frame.size() == 6, hero + " na pose " + action)
				if action in ["run","idle","aim","crouch"]:
					_check(frame[5] == frame[3] - 1, hero + " deve apoiar os pés em " + action)
				if action in ["jump", "fall", "wall"]:
					_check(frame[3] > 30 * Cast.Art.DENSITY, hero + " precisa aparecer de corpo inteiro no ar")
			if action in ["aim","shoot"]:
				for j in 5:
					actor.aim = Vector2.from_angle((j - 2) * PI * .25)
					if left:
						actor.aim.x *= -1
					var key: String = action + Cast.ELEVATION[j]
					if left and clips.has("idle_left"):
						key += "_left"
					var pose := Cast._pose(actor, action, .62, left)
					_check(pose in clips[key], hero + " deve apontar em " + key)
					_check(pose[5] == pose[3] - 1, hero + " com pés fixos em " + key)
	var stats: Dictionary = R.HEROES[hero]
	var impact := float(stats.impact) / float(stats.ult)
	var before := Cast._pose({"hero":hero}, "ult", impact - 0.001, false)
	var after := Cast._pose({"hero":hero}, "ult", impact, false)
	_check(before != after, hero + " precisa trocar de pose ao atingir")
	var age := 0.0
	for tick in stats.impact:
		age += R.DT
	var actor := _actor(id, "ult", Vector2.ZERO, 1)
	var timed := Cast._pose(actor, "ult", Cast._elapsed(actor, "ult", age), false)
	_check(timed == after, hero + " precisa trocar de pose no tick de impacto")
	if hero == "storm":
		_check(after == clips.ult[3] and after[2] >= 100 * Cast.Art.DENSITY, "Descarga de Storm incompleta")


# Pixel art: opaque or empty texels only and a short palette per hero.
func _check_palette(hero: String, image: Image, bounds: Rect2i) -> void:
	var colors := {}
	var partial := 0
	for y in bounds.size.y:
		for x in bounds.size.x:
			var c := image.get_pixel(x, y)
			if c.a > 0.0 and c.a < 1.0:
				partial += 1
			elif c.a > 0.0:
				colors[c.to_html(false)] = true
	_check(partial == 0, hero + " com transparência parcial")
	_check(colors.size() <= 28, "%s com %d cores" % [hero, colors.size()])


# One texel must cover whole device pixels in the arena (OUTPUT), the menus and the pad test.
func _check_grid() -> void:
	for setup: Array in [[PixelScreen.OUTPUT, 1.0, 2.0], [PixelScreen.UI, 1.0, 2.0], [PixelScreen.UI, 2.0, 4.0]]:
		var view := PixelScreen.make(root, setup[0], true)
		var probe := Cast.new()
		probe.scale = Vector2.ONE * setup[1]
		view.add_child(probe)
		probe._measure()
		var pixels: float = probe._texel * probe._device.get_scale().x
		_check(is_equal_approx(pixels, setup[2]), "Texel com %.2f pixels em vez de %d" % [pixels, setup[2]])
		var sprite_px: float = (probe._texel / float(Cast.Art.DENSITY)) * probe._device.get_scale().x
		_check(is_equal_approx(sprite_px, setup[2] / float(Cast.Art.DENSITY)),
				"Texel HD com %.2f pixels" % sprite_px)
		var spot := probe._device * probe._snap(Vector2(123.4, 567.8))
		_check(spot.is_equal_approx(spot.round()), "Âncora fora da grade de pixels")
		for node: Node in [view, root.get_node(^"Screen")]:
			root.remove_child(node)
			node.free()


func _check_markers() -> void:
	var atlas := Effects.aim_atlas()
	var colors := Effects.Paint.SLOT + [Effects.Paint.GOLD]
	var tile := Effects.AIM_TILE
	_check(atlas.get_size() == Vector2i(8, colors.size()) * tile, "Dimensões da folha de mira")
	for step in 8:
		var dir := Vector2.from_angle(-step * PI * .25).round()
		# For the diagonal tip, sample across its outer edge before the next turn.
		var side: Vector2i = [Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN][step / 2]
		_check(Effects.aim_step({"aim":dir}) == step, "Direção da mira %d" % step)
		for player in colors.size():
			var at := Vector2i(step, player) * tile + Vector2i.ONE * Effects.AIM_RADIUS
			var tip := at + Vector2i(dir) * Effects.AIM_TIP
			_check(atlas.get_pixelv(tip).to_rgba32() == colors[player].to_rgba32(), "Ponta da mira %d/%d" % [player,step])
			_check(atlas.get_pixelv(tip + side).to_rgba32() == Effects.OUTLINE.to_rgba32(), "Contorno da mira %d/%d" % [player,step])
			_check(atlas.get_pixelv(tip + 2 * side).a == 0, "Transparência da mira %d/%d" % [player,step])


func _sheet(facing: int) -> Dictionary:
	var state := {"fighters": [], "platforms": [], "echoes": [], "phase":"playing"}
	for id in HEROES.size():
		var baseline := 131 + id * 154
		var stats: Dictionary = R.HEROES[HEROES[id]]
		state.platforms.append(Rect2(0, baseline, 1600, 8))
		var actions := ["idle", "run", "jump", "aim", "shoot", "dash", "melee", "ult", "crouch", "death"]
		for i in actions.size():
			var f := _actor(id, actions[i], Vector2(80 + i * 160, baseline), facing)
			f.anim = 0.28
			match f.action:
				"ult": f.anim = (stats.impact + 3) * R.DT
				"melee": f.anim = stats.melee * R.DT * 0.35
				"dash": f.anim = 0.075
				"shoot": f.anim = 0.03
				"death": f.anim = 0.71
				"jump":
					f.grounded = false
					f.pos.y -= 36
			state.fighters.append(f)
	state.echoes.append({"pos":Vector2(550, 857),"aim":Vector2(facing,0),"age":0.21,"delay":0.29,"owner":0})
	state.echoes.append({"pos":Vector2(760, 857),"aim":Vector2(facing,0),"age":0.65,"delay":0.0,"owner":0})
	state.fighters.append(_actor(3, "idle", Vector2(1598, 886), facing))
	return state


func _background() -> void:
	var backdrop := TextureRect.new()
	backdrop.texture = preload("res://art/bg/ruins.jpg")
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.size = Vector2(1600,900)
	backdrop.modulate = Color(0.49,0.55,0.58)
	root.add_child(backdrop)
	for id in HEROES.size():
		var line := ColorRect.new()
		line.position = Vector2(0, 131 + id * 154)
		line.size = Vector2(1600, 8)
		line.color = Color("589586")
		root.add_child(line)


func _run() -> void:
	for i in HEROES.size():
		_check_atlas(i)
	_check_grid()
	_check_markers()
	_check(Cast._wraps(Vector2(800,400)).size() == 1, "Sem duplicação no centro")
	_check(Cast._wraps(Vector2(0,400)).has(Vector2(1600,400)), "Borda horizontal")
	_check(Cast._wraps(Vector2(1599,899)).has(Vector2(-1,-1)), "Canto oposto")
	# Authoritative f.wall triggers dedicated wall pose when airborne, never when grounded or dashing.
	var wall_left_f := {"alive": true, "grounded": false, "action": "fall", "vel": Vector2(0, 80), "wall": -1}
	var wall_right_f := {"alive": true, "grounded": false, "action": "fall", "vel": Vector2(0, 80), "wall": 1}
	var wall_ground_f := {"alive": true, "grounded": true, "action": "idle", "vel": Vector2.ZERO, "wall": -1}
	_check(Cast.wall_contact(wall_left_f, "fall", []) == -1, "wall_contact deve ler f.wall == -1")
	_check(Cast.wall_contact(wall_right_f, "fall", []) == 1, "wall_contact deve ler f.wall == 1")
	_check(Cast.wall_contact(wall_ground_f, "idle", []) == 0, "wall_contact não ativa no chão")
	_check(Cast.wall_contact(wall_left_f, "dash", []) == 0, "wall_contact não sobrescreve dash")
	var mizu_crouch_start := Cast._pose(_actor(0, "crouch", Vector2.ZERO, 1), "crouch", 0.01, false)
	var mizu_crouch_hold := Cast._pose(_actor(0, "crouch", Vector2.ZERO, 1), "crouch", 0.25, false)
	_check(mizu_crouch_start != mizu_crouch_hold, "crouch deve transicionar da entrada para a pose agachada")
	var capture := "--capture" in OS.get_cmdline_user_args()
	if capture:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://../.local/cast"))
		_background()
	var cast := Cast.new()
	root.add_child(cast)
	for facing: int in [1,-1]:
		var state := _sheet(facing)
		var original := state.duplicate(true)
		cast.present(state, 1.0)
		await process_frame
		await process_frame
		if capture:
			await RenderingServer.frame_post_draw
			var file := ProjectSettings.globalize_path("res://../.local/cast/poses-%d.png" % facing)
			_check(root.get_texture().get_image().save_png(file) == OK, file)
		_check(state == original, "A apresentação não deve alterar a simulação")
		cast.reset()
		await process_frame
	print("Animações: %d verificações, %d falhas." % [checks, failures])
	quit(1 if failures else 0)
