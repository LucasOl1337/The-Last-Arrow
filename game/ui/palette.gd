extends Control

# Draw the menus and the match overlay on the same 1600×900 canvas.
const VIEW := Rect2(0, 0, 1600, 900)
const GOLD := Color("ffd783")
const PALE := Color("fff0cd")
const TEXT := Color("f3f6ef")
const MUTED := Color("b0c5bd")
const DARK := Color("07181b")
const EDGE := Color("53726a")
const HINT := Color("8bdec3")
const FINE := Color("659388")
const RED := Color("ff9883")
const SLOT := [Color("72dbff"), Color("ff8169"), Color("b5ed7c"), Color("e7a7ff")]
const HEROES := ["mizu", "storm", "kaze", "akane"]
const HERO := {
	"mizu": ["Mizu", "Corte do Eco", "Avança com a katana. A sombra repete o corte.", Color("84baff")],
	"storm": ["Storm Dragon", "Descarga", "Libera uma onda elétrica ao redor do corpo.", Color("65ecff")],
	"kaze": ["Kaze", "Rajada", "Rebate as flechas à frente com uma rajada de vento.", Color("ace493")],
	"akane": ["Akane", "Selo de Fogo", "Marca o ponto da mira e detona o selo em seguida.", Color("ff8970")],
}
const MODES := {"versus": "Versus", "last": "Última Flecha", "headhunter": "Caçada"}
const MODE_INFO := {
	"versus": "Três flechas por arqueiro. Sobreviva para marcar.",
	"last": "Uma flecha por arqueiro. Sem baús. Recupere cada disparo.",
	"headhunter": "Dois minutos de luta. Renascimentos e vitória por abates.",
}
const MAPS := {
	"moss": "Ruínas do Musgo", "totem": "Templo do Totem", "canopy": "Copas Altas",
	"falls": "Cachoeira Sagrada", "roots": "Raízes Antigas",
}
const MAP_IMAGES := {
	"moss": preload("res://art/bg/ruins.jpg"),
	"totem": preload("res://art/bg/templo.jpg"),
	"canopy": preload("res://art/bg/copas.jpg"),
	"falls": preload("res://art/bg/templo.jpg"),
	"roots": preload("res://art/bg/canopy.jpg"),
}
const PORTRAITS := {
	"mizu": preload("res://art/ui/portrait_mizu.jpg"),
	"storm": preload("res://art/ui/portrait_storm.jpg"),
	"kaze": preload("res://art/ui/portrait_kaze.jpg"),
	"akane": preload("res://art/ui/portrait_akane.jpg"),
}
const LOGO := preload("res://art/ui/logo.png")
const KEY_ART := preload("res://art/bg/key.jpg")
const SANS := preload("res://art/fonts/Barlow-Medium.ttf")
const BOLD := preload("res://art/fonts/Barlow-Bold.ttf")
const SERIF := preload("res://art/fonts/Cinzel.ttf")
const LEFT := HORIZONTAL_ALIGNMENT_LEFT
const CENTER := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT


func label(value: String, x: float, baseline: float, px: int, color := TEXT, font: Font = SANS,
		width := -1.0, align := LEFT, shadow := false) -> void:
	var at := Vector2(roundf(x), roundf(baseline))
	if shadow:
		draw_string_outline(font, at + Vector2(0, 2), value, align, width, px, 5, Color(0.01, 0.035, 0.042, 0.8))
	draw_string(font, at, value, align, width, px, color)


func center_text(value: String, x: float, baseline: float, px: int, color := TEXT, font: Font = BOLD,
		width := 720.0, shadow := false) -> void:
	label(value, x - width * .5, baseline, px, color, font, width, CENTER, shadow)


func diamond(at: Vector2, radius: float, color: Color, outline := false) -> void:
	var points := PackedVector2Array([at + Vector2.UP * radius, at + Vector2.RIGHT * radius,
		at + Vector2.DOWN * radius, at + Vector2.LEFT * radius])
	if outline:
		points.append(points[0])
		draw_polyline(points, color, 1.6, true)
	else:
		draw_colored_polygon(points, color)


func strip(r: Rect2, fill: Color, stroke: Color, cut := 8.0, weight := 1.5) -> void:
	var a := r.position
	var b := r.end
	var shape := PackedVector2Array([a + Vector2(cut, 0), Vector2(b.x - cut, a.y), Vector2(b.x, a.y + cut),
		b - Vector2(0, cut), b - Vector2(cut, 0), Vector2(a.x + cut, b.y), Vector2(a.x, b.y - cut), a + Vector2(0, cut)])
	draw_colored_polygon(shape, fill)
	if stroke.a > 0:
		shape.append(shape[0])
		draw_polyline(shape, stroke, weight, true)


func ornament(x: float, y: float, width: float, color := GOLD) -> void:
	for side in [-1, 1]:
		var o := Vector2(x, y)
		draw_line(o + Vector2(13 * side, 0), o + Vector2(width * .5 * side, 0), Color(color, .52), 1.5, true)
		diamond(o + Vector2(width * .5 * side, 0), 3.5, color)
	diamond(Vector2(x, y), 8, color, true)
	diamond(Vector2(x, y), 3.5, color)


func arrow_tip(at: Vector2, right: bool, color: Color, radius := 8.0) -> void:
	var sign_x := 1.0 if right else -1.0
	draw_polyline(PackedVector2Array([at + Vector2(-sign_x * radius * .45, -radius),
			at + Vector2(sign_x * radius * .5, 0), at + Vector2(-sign_x * radius * .45, radius)]), color, 2.6, true)


func gradient(r: Rect2, top: Color, bottom: Color, horizontal := false) -> void:
	var corners := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	draw_polygon(corners, PackedColorArray([top, bottom if horizontal else top, bottom, top if horizontal else bottom]))


func portrait(hero: String, r: Rect2, tint := Color.WHITE) -> void:
	var source: Texture2D = PORTRAITS[hero]
	var dims := source.get_size()
	var use_size := r.size / maxf(r.size.x / dims.x, r.size.y / dims.y)
	draw_texture_rect_region(source, r, Rect2((dims - use_size) * Vector2(.5, .33), use_size), tint)


func key_cap(x: float, y: float, key: String, caption: String, bright := false) -> float:
	var w := maxf(32, BOLD.get_string_size(key, LEFT, -1, 16).x + 20)
	strip(Rect2(x, y - 22, w, 30), Color("0b2025"), GOLD if bright else EDGE, 5)
	center_text(key, x + w / 2, y - 1, 16, GOLD if bright else PALE, BOLD, w)
	label(caption, x + w + 10, y, 19, PALE if bright else MUTED)
	return x + w + 10 + SANS.get_string_size(caption, LEFT, -1, 19).x + 27
