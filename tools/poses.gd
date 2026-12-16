extends SceneTree

## Inspect the native frames at their in-game cadence, without editing the atlas.
## Run through tools/desenvolver.sh poses. This script stays outside the export.
class Preview extends "res://ui/palette.gd":
	const Cast := preload("res://render/cast.gd")
	const Rules := preload("res://sim/rules.gd")
	const Actions := ["idle", "run", "jump", "fall", "crouch", "wall", "aim", "shoot", "dash", "melee", "ult", "death"]
	const Titles := ["Repouso", "Corrida", "Salto", "Queda", "Agachar", "Parede", "Mira", "Disparo", "Esquiva", "Golpe", "Poder", "Derrota"]
	const Rates := [.25, .5, 1.0]
	const Dirs := ["Direita", "Diagonal inferior direita", "Baixo", "Diagonal inferior esquerda",
			"Esquerda", "Diagonal superior esquerda", "Cima", "Diagonal superior direita"]
	var actor := HEROES.find("storm")
	var action := Actions.find("ult")
	var bearing := 0
	var rate := 1
	var playing := true
	var family := ""
	var at := 0.0
	var current := 0
	var seq: Array
	var starts := PackedFloat32Array()
	var mirror := false
	var extent := Vector2.ZERO
	var below := 0.0
	var impact := -1
	var count := 0
	var stick := Vector2.ZERO

	func _ready() -> void:
		size = VIEW.size
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			family = PadStyle.for_device(pads[0], "auto")
		choose()

	func choose() -> void:
		var who: String = HEROES[actor]
		var clips: Dictionary = Cast.Art.CLIPS[who]
		var stats: Dictionary = Rules.HEROES[who]
		var key: String = Actions[action]
		var aim: Vector2 = Vector2.from_angle(bearing * PI * .25).round()
		var left := aim.x < 0
		mirror = left and not clips.has("idle_left")
		impact = Cast.IMPACT_FRAME[who] if key == "ult" else -1
		if key == "run":
			key = "walk" if who == "mizu" else "running"
		if key in ["aim", "shoot"]:
			key += Cast.ELEVATION[2 + roundi(atan2(aim.y, absf(aim.x)) / (PI * .25))]
		if key == "fall" and not clips.has("fall"):
			key = "jump"
		if left and clips.has(key + "_left"):
			key += "_left"
		seq = clips[key]
		if not clips.has("fall"):
			if Actions[action] == "fall": seq = [seq.back()]
			if Actions[action] == "jump": seq = seq.slice(0, -1)
		count = 0
		for clip: Array in clips.values():
			count += clip.size()
		var length := seq.size() / 16.0
		match Actions[action]:
			"idle": length = seq.size() / 5.0
			"wall": length = seq.size() / 6.0
			"run": length = 172.0 / stats.run
			"jump", "fall": length = seq.size() / (17.0 if clips.has("fall") else 16.0)
			"aim": length = seq.size() / 28.0
			"death": length = .73
			"ult": length = stats.ult * Rules.DT
			"melee": length = stats.melee * Rules.DT
			"dash": length = Rules.DASH * Rules.DT
			"shoot": length = stats.shot * Rules.DT
		extent = Vector2.ZERO
		below = 0.0
		starts.clear()
		for i in seq.size():
			var frame: Array = seq[i]
			extent.x = maxf(extent.x, maxi(frame[4], frame[2]-frame[4]))
			extent.y = maxf(extent.y, frame[5])
			below = maxf(below, frame[3]-frame[5])
			var when := length * i / seq.size()
			if impact >= 0:
				var hit: float = stats.impact * Rules.DT
				when = hit * i / impact if i < impact else hit + (length - hit) * (i - impact) / (seq.size() - impact)
			starts.append(when)
		starts.append(length)
		extent.y += below
		at = 0
		current = 0
		queue_redraw()

	func _process(dt: float) -> void:
		if not playing:
			return
		var duration: float = starts[-1]
		at = fmod(at + dt * Rates[rate], duration)
		var next := 0
		while next + 1 < seq.size() and at >= starts[next + 1]:
			next += 1
		if next != current:
			current = next
			queue_redraw()

	func command(key: Key) -> void:
		match key:
			KEY_ESCAPE: get_tree().quit()
			KEY_SPACE:
				playing = not playing
				queue_redraw()
				return
			KEY_S:
				rate = (rate + 1) % Rates.size()
				queue_redraw()
				return
			KEY_COMMA, KEY_PERIOD:
				playing = false
				current = posmod(current + (1 if key == KEY_PERIOD else -1), seq.size())
				at = starts[current]
				queue_redraw()
				return
			KEY_LEFT, KEY_RIGHT: action = posmod(action + (1 if key == KEY_RIGHT else -1), Actions.size())
			KEY_Q, KEY_E: actor = posmod(actor + (1 if key == KEY_E else -1), HEROES.size())
			KEY_UP, KEY_DOWN: bearing = posmod(bearing + (1 if key == KEY_DOWN else -1), 8)
			_: return
		choose()

	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed:
			family = ""
			command(event.keycode)
		elif event is InputEventJoypadButton and event.pressed:
			family = PadStyle.for_device(event.device, "auto")
			command({JOY_BUTTON_DPAD_UP:KEY_UP, JOY_BUTTON_DPAD_DOWN:KEY_DOWN,
				JOY_BUTTON_DPAD_LEFT:KEY_LEFT, JOY_BUTTON_DPAD_RIGHT:KEY_RIGHT,
				JOY_BUTTON_LEFT_SHOULDER:KEY_Q, JOY_BUTTON_RIGHT_SHOULDER:KEY_E,
				JOY_BUTTON_A:KEY_SPACE, JOY_BUTTON_B:KEY_ESCAPE, JOY_BUTTON_X:KEY_PERIOD,
				JOY_BUTTON_BACK:KEY_COMMA, JOY_BUTTON_Y:KEY_S}.get(event.button_index, KEY_NONE))
		elif event is InputEventJoypadMotion and event.axis in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
			stick[0 if event.axis == JOY_AXIS_RIGHT_X else 1] = event.axis_value
			if stick.length() > .6:
				var angle := posmod(roundi(stick.angle() / (PI * .25)), 8)
				if bearing != angle:
					family = PadStyle.for_device(event.device, "auto")
					bearing = angle
					choose()

	# Whole-number zoom only, with the 1 px rim the match draws in the player color.
	func sprite(frame: Array, feet: Vector2, factor: float, alpha: float) -> void:
		var texture: Texture2D = Cast.TEXTURES[HEROES[actor]]
		var src := Rect2(frame[0], frame[1], frame[2], frame[3])
		var dst := Rect2(-frame[4], -frame[5], frame[2], frame[3])
		var mask := src
		mask.position.y += texture.get_height() * 0.5
		draw_set_transform(feet.round(), 0, Vector2(-factor if mirror else factor, factor))
		draw_texture_rect_region(texture, dst, mask, Color(HERO[HEROES[actor]][3], .73 * alpha))
		draw_texture_rect_region(texture, dst, src, Color(1,1,1,alpha))
		draw_set_transform(Vector2.ZERO)

	func _draw() -> void:
		var who: String = HEROES[actor]
		var ink: Color = HERO[who][3]
		var accent := Color(ink,.35)
		draw_texture_rect(MAP_IMAGES.moss, VIEW, false)
		gradient(VIEW, Color("03191ded"), Color("020d11fe"))
		label("The Last Arrow", 60, 78, 46, PALE, SERIF)
		center_text("ANIMAÇÕES", 800, 74, 22, GOLD, BOLD)
		label("%02d   /   %02d" % [action+1,Actions.size()], 1394, 74, 22, MUTED, BOLD, 146, RIGHT)
		ornament(800, 108, 1480)
		strip(Rect2(60,141,365,474),Color("061719e8"),EDGE)
		portrait(who,Rect2(78,159,329,296))
		label(HERO[who][0], 86, 511, 34, PALE, BOLD)
		label("%d poses" % count, 87, 551, 23, ink, BOLD)
		for i in HEROES.size():
			diamond(Vector2(94+i*26,585),6,GOLD if i==actor else EDGE)
		strip(Rect2(455,141,1085,474),Color("081e20ce"),EDGE)
		for i in 21:
			draw_line(Vector2(498+i*50,156),Vector2(498+i*50,599),Color("8ce6d00a"))
		for i in 9:
			draw_line(Vector2(470,178+i*50),Vector2(1524,178+i*50),Color("8ce6d00a"))
		gradient(Rect2(457,156,1081,415),Color("07181c05"),Color(ink,.075))
		label(HERO[who][1] if impact >= 0 else Titles[action], 487,194,34,PALE,BOLD)
		var directional: bool = Actions[action] in ["aim", "shoot"]
		var facing := "Esquerda" if bearing in [3,4,5] else "Direita"
		label(Dirs[bearing] if directional else facing,488,229,21,MUTED)
		label("%.0f ms" % (starts[-1]*1000),1307,193,25,TEXT,BOLD,200,RIGHT)
		if impact >= 0:
			label("Impacto em %.0f ms" % (starts[impact]*1000),1245,229,21,ink,BOLD,262,RIGHT)
		var zoom := floorf(minf(12.0, minf(390.0 / extent.x, 375.0 / extent.y)))
		var floor_y := roundf(548 - below * zoom)
		draw_line(Vector2(550,floor_y),Vector2(1445,floor_y),accent,2)
		diamond(Vector2(998,floor_y),4,ink)
		sprite(seq[current], Vector2(998,floor_y), zoom,1.0)
		label("QUADRO    %02d  /  %02d" % [current+1,seq.size()],488,589,20,GOLD,BOLD)
		if current == impact:
			center_text("IMPACTO",998,589,20,ink)
		var pace: String = ["0,25×","0,5×","1×"][rate]
		label(("Reproduzindo" if playing else "Pausa") + "    " + pace,1182,589,20,TEXT,BOLD,325,RIGHT)
		var width := 1480.0 / seq.size()
		for i in seq.size():
			var x := 60 + (i+.5)*width
			var focus := i == current
			var cell := Rect2(x-width*.5+2,648,width-4,138)
			strip(cell, Color("133738") if focus else Color("091b1c"),GOLD if focus else EDGE,6,2 if focus else 1)
			var factor := minf(2.0, minf((width - 10.0) * .5 / extent.x, 96.0 / extent.y))
			if factor >= 1.0:
				factor = floorf(factor)
			sprite(seq[i],Vector2(x,751-below*factor),factor,1.0 if focus else .72)
			if i == impact:
				diamond(Vector2(x,648),7,ink)
			center_text("%02d" % (i+1),x,777,17,GOLD if focus else MUTED,BOLD,width-4)
		if family:
			pad_hints([["lb",""],["rb","Arqueiro"],["dpad","Ação e mira"],["a","Pausar" if playing else "Tocar"],
					["x","Avançar"],["select","Recuar"],["y","Ritmo"],["b","Sair"]],800,853,family,CENTER)
		else:
			var keys := [["Q/E","Arqueiro"],["← →","Ação"],["↑ ↓","Mira"],["Espaço","Pausar" if playing else "Tocar"],
					[", .","Quadro"],["S","Ritmo"],["Esc","Sair"]]
			var row := 9 * (keys.size() - 1)
			for pair: Array in keys:
				row += keycap_width(pair[0],pair[1])
			var x := (VIEW.size.x - row * PX) * .5
			for pair: Array in keys:
				x = key_cap(x,853,pair[0],pair[1])

func _initialize() -> void:
	root.title = "The Last Arrow · Animações"
	root.add_child(Preview.new())
