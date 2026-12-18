extends RefCounted

## The viewer owns only visual IDs and a shared clock, never the match options.
const DevMode := preload("res://dev/dev_mode.gd")
const Cast := preload("res://render/cast.gd")
const SPEEDS := [1.0, .5, .25, 0.0]
const RATES := ["Normal", "Metade", "Um quarto", "Pausado"]
const ACTIONS := {
	"walk": "Corrida", "idle": "Repouso", "aim": "Mira", "dash": "Esquiva",
	"shoot": "Disparo", "melee": "Golpe", "air_melee": "Golpe aéreo", "ult": "Especial",
	"jump": "Salto", "fall": "Queda", "land": "Pouso", "crouch": "Agachar", "wall": "Parede",
	"air_dash": "Esquiva aérea", "death": "Morte", "running": "Corrida rápida",
	"crouch_walk": "Andar agachado", "slide": "Deslize",
	"dash_up": "Esquiva acima", "dash_diag_up": "Esquiva alta", "dash_diag_down": "Esquiva baixa",
	"dash_down": "Esquiva abaixo", "aim_up": "Mira acima", "aim_high": "Mira alta",
	"aim_low": "Mira baixa", "aim_down": "Mira abaixo", "shoot_up": "Disparo acima",
	"shoot_high": "Disparo alto", "shoot_low": "Disparo baixo", "shoot_down": "Disparo abaixo",
	"ult_idle": "Fúria", "ult_walk": "Fúria · Corrida", "ult_jump": "Fúria · Salto",
	"ult_fall": "Fúria · Queda", "ult_land": "Fúria · Pouso", "ult_crouch": "Fúria · Agachar",
	"ult_wall": "Fúria · Parede", "ult_slide": "Fúria · Deslize", "ult_dash": "Fúria · Esquiva",
	"ult_air_dash": "Fúria · Voo", "ult_melee": "Fúria · Golpe", "ult_air_melee": "Fúria · Golpe aéreo",
}

var a := "mizu"
var b := "storm"
var clip := "walk"
var speed := 0
var phase := 0.0

func open(first: String, second: String) -> void:
	a = first
	b = second
	clip = "walk"
	if frames(a).is_empty() or frames(b).is_empty():
		clip = "idle"
	speed = 0
	phase = 0.0

func frames(id: String) -> Array:
	var clips: Dictionary
	if id in DevMode.MIZU_SKINS:
		return DevMode.mizu_claude_clips().get(clip, [])
	match DevMode.base_hero(id):
		"knight":
			clips = DevMode.knight_clips(DevMode.for_pick(id))
		"itachi_astra": clips = DevMode.ITACHI_ASTRA.CLIPS
		"itachi_neon": clips = DevMode.itachi_neon_clips()
		"itachi_opus": clips = DevMode.itachi_opus_clips()
		"sol": clips = DevMode.sol_clips()
		_: clips = Cast.Art.CLIPS[id]
	return clips.get(clip, [])

func _texture(id: String) -> Texture2D:
	if id in DevMode.MIZU_SKINS:
		return DevMode.mizu_claude_texture()
	match DevMode.base_hero(id):
		"knight": return DevMode.knight_texture(DevMode.for_pick(id), clip)
		"itachi_astra": return DevMode.itachi_astra_texture()
		"itachi_neon": return DevMode.itachi_neon_texture()
		"itachi_opus": return DevMode.itachi_opus_texture()
		"sol": return DevMode.sol_texture()
		_: return Cast.TEXTURES[id]

func _density(id: String) -> float:
	match DevMode.base_hero(id):
		"knight": return DevMode.knight_density(DevMode.for_pick(id), clip)
		"itachi_astra": return DevMode.ITACHI_ASTRA.DENSITY
		_: return Cast.Art.DENSITY

func tick(delta: float) -> bool:
	if SPEEDS[speed] == 0:
		return false
	var duration := Cast.knight_duration(clip)
	match clip:
		"running": duration = Cast.knight_duration("walk")
		"ult", "death": duration = .73
		"crouch_walk", "slide", "ult_slide": duration = .5
		_:
			if clip.begins_with("shoot_"):
				duration = Cast.knight_duration("shoot")
			elif clip.begins_with("dash_"):
				duration = Cast.knight_duration("dash")
	phase = fposmod(phase + delta * SPEEDS[speed] / duration, 1.0)
	return true

## Step on the longer sequence so neither side skips a pose. The other side
## samples the same phase, even when their lengths are not multiples.
func count() -> int:
	return maxi(1, maxi(frames(a).size(), frames(b).size()))

func index(n: int) -> int:
	return mini(n - 1, floori(phase * n + .000001))

static func _cycle(options: Array, current: String, direction: int) -> String:
	return options[posmod(options.find(current) + direction, options.size())]

func adjust(id: String, direction: int) -> void:
	match id:
		"cmp_a": a = _cycle(DevMode.DEV_ROSTER, a, direction)
		"cmp_b": b = _cycle(DevMode.DEV_ROSTER, b, direction)
		"clip":
			clip = _cycle(ACTIONS.keys(), clip, direction)
			phase = 0.0
		"speed": speed = posmod(speed + direction, SPEEDS.size())
		"step":
			speed = SPEEDS.size() - 1
			var n := count()
			phase = float(posmod(index(n) + direction, n)) / n

## Keep the same ground and zoom for both sides for the entire action. Pivots
## are relative to the soles in atlas texels, not the trimmed frame centre.
static func _bounds(sequence: Array, density: float) -> Rect2:
	var bounds := Rect2()
	for cell: Array in sequence:
		bounds = bounds.merge(Rect2(-cell[4] / density, -cell[5] / density, cell[2] / density, cell[3] / density))
	return bounds

func toggle_pause() -> void:
	if SPEEDS[speed] == 0.0:
		speed = 0
	else:
		speed = SPEEDS.size() - 1


func _panel(menu, id: String, x: int, sequence: Array, bounds: Rect2) -> void:
	var cx := x + 109
	menu.box(Rect2(x, 56, 218, 88), Color("15323c"), menu.EDGE, 1)
	if sequence.is_empty():
		menu.write("Sem clipe para esta ação", cx, 103, menu.MUTED, 1, menu.CENTER)
		return
	var zoom := minf(1.30, minf(202.0 / bounds.size.x, 68.0 / bounds.size.y))
	var ground := 131 - bounds.end.y * zoom
	var pivot := Vector2(cx - bounds.get_center().x * zoom, ground)
	var i := index(sequence.size())
	var f: Array = sequence[i]
	var scale := zoom / _density(id)
	var dest := Rect2(pivot - Vector2(f[4], f[5]) * scale, Vector2(f[2], f[3]) * scale)
	menu.fill(x + 5, roundi(ground), 208, 1, menu.EDGE)
	menu.draw_texture_rect_region(_texture(id), dest, Rect2(f[0], f[1], f[2], f[3]))
	menu.write("%02d / %02d" % [i + 1, sequence.size()], cx, 141, menu.PALE, 1, menu.CENTER)

func draw(menu) -> void:
	menu._heading("Comparar animações", "Use ↑↓ para escolher a linha e ←→ para trocar valores.")
	var left := frames(a)
	var right := frames(b)
	var bounds := _bounds(left, _density(a)).merge(_bounds(right, _density(b)))
	_panel(menu, a, 20, left, bounds)
	_panel(menu, b, 242, right, bounds)
	menu._row("cmp_a", "Personagem A", DevMode.label(a), Rect2(48, 149, 384, 15), 210)
	menu._row("cmp_b", "Personagem B", DevMode.label(b), Rect2(48, 166, 384, 15), 210)
	menu._row("clip", "Ação", ACTIONS[clip], Rect2(48, 183, 384, 15), 210)
	menu._row("speed", "Ritmo", RATES[speed], Rect2(48, 200, 384, 15), 210)
	var n := count()
	var frame := "Sem clipe" if left.is_empty() and right.is_empty() else "%02d / %02d" % [index(n) + 1, n]
	menu._row("step", "Quadro", frame, Rect2(48, 217, 384, 15), 210)
	menu._button("back", "Voltar", Rect2(174, 235, 132, 16))
	var tip := "[LB/RB] Ação · [Y] Ritmo · [X] Pausar · [B] Voltar" if menu.using_pad else "[↑↓] Linha · [←→] Ajustar · [Q/E] Ação · [Esc] Voltar"
	menu.write(tip, 240, 261, menu.HINT, 1, menu.CENTER)
