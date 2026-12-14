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
const PadStyle := preload("res://controls/pad_style.gd")
const HEROES := preload("res://sim/rules.gd").ROSTER
const HERO := {
	"mizu": ["Mizu", "Corte do Eco", "Avança e corta. A sombra repete o golpe.", Color("84baff")],
	"storm": ["Storm Dragon", "Descarga", "Eletrifica a área ao redor do corpo.", Color("65ecff")],
	"kaze": ["Kaze", "Rajada", "Uma rajada devolve as flechas à frente.", Color("ace493")],
	"akane": ["Akane", "Selo de Fogo", "Marca o alvo e detona o selo em seguida.", Color("ff8970")],
	"tsuki": ["Tsuki", "Fio Lunar", "Corta em linha reta e recupera flechas.", Color("e2b3ff")],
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
	"tsuki": preload("res://art/ui/portrait_tsuki.jpg"),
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


# Geometric glyphs keep the PlayStation shapes legible even on systems
# without a symbol font. All positions are normalized SDL button names.
const PS_COLORS := {"a": Color("80bbff"), "b": Color("ff8076"), "x": Color("ffa3db"), "y": Color("62efd4")}
const XB_COLORS := {"a": Color("92e97d"), "b": Color("ff786b"), "x": Color("67bdff"), "y": Color("ffdb5c")}


func icon_width(key: String, radius := 16.0) -> float:
	return radius * (2.85 if key in ["lb", "rb", "lt", "rt"] else 2.0)


func pad_icon(key: String, p: Vector2, family: String, r := 16.0, alpha := 1.0) -> void:
	var ps := family == "ps"
	var bg := Color("09151f", alpha)
	var fg := Color(TEXT, alpha)
	var edge := Color("8aa6aa", alpha)
	var weight := maxf(1.65, r * .15)
	if key in ["lb", "rb", "lt", "rt"]:
		var size := Vector2(icon_width(key, r), r * 1.78)
		strip(Rect2(p - size * .5, size), bg, edge, .32 * r, weight * .7)
		if key in ["lt", "rt"]:
			draw_line(p + Vector2(-.85, -.65) * r, p + Vector2(.85, -.65) * r, edge, 1, true)
		center_text(PadStyle.label(key, family), p.x, p.y + r * .38, roundi(r * 1.12), fg, BOLD, size.x)
		return
	draw_circle(p, r + 1, bg, true, -1, true)
	draw_arc(p, r, 0, TAU, 32, edge, maxf(1.2, r * .09), true)
	if key in PS_COLORS:
		var tint := Color(PS_COLORS[key] if ps else XB_COLORS[key], alpha)
		if not ps:
			center_text(key.to_upper(), p.x, p.y + .46 * r, roundi(1.34 * r), tint, BOLD, 2 * r)
			return
		var d := r * .47
		match key:
			"a":
				for sign_x in [-1, 1]:
					var v := Vector2(sign_x * d, d)
					draw_line(p - v, p + v, tint, weight, true)
			"b": draw_arc(p, .57 * r, 0, TAU, 28, tint, weight, true)
			"x": draw_rect(Rect2(p - Vector2(d, d), Vector2(d * 2, d * 2)), tint, false, weight, true)
			"y":
				draw_polyline(PackedVector2Array([p - Vector2(0, r * .62), p + Vector2(.58, .43) * r,
					p + Vector2(-.58, .43) * r, p - Vector2(0, r * .62)]), tint, weight, true)
	elif key == "dpad":
		for v: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var w := v.orthogonal() * r * .21
			draw_colored_polygon(PackedVector2Array([p + v * r * .14, p + v * r * .32 + w,
				p + v * r * .74 + w, p + v * r * .74 - w, p + v * r * .32 - w]), fg)
	elif key == "menu" or (key == "select" and ps):
		for n in [-1, 0, 1]:
			if key == "select":
				var axis := Vector2.UP.rotated(n * .78)
				draw_line(p + axis * r * .13, p + axis * r * .69, fg, weight, true)
			else:
				var offset := Vector2(0, n * r * .36)
				draw_line(p + offset - Vector2(.51 * r, 0), p + offset + Vector2(.51 * r, 0), fg, weight, true)
	elif key == "select":
		for offset: Vector2 in [Vector2(-.55, -.42), Vector2(-.17, -.13)]:
			var rect := Rect2(p + offset * r, Vector2(.78, .61) * r)
			draw_rect(rect, bg)
			draw_rect(rect, fg, false, weight * .75, true)
	else:
		center_text(PadStyle.label(key, family), p.x, p.y + r * .35, roundi(r * 1.02), fg, BOLD, 2 * r)


func pad_hints(hints: Array, x: float, y: float, family: String, align := RIGHT, px := 20) -> void:
	var gap := 31.0
	var width := -gap
	for pair: Array in hints:
		width += icon_width(pair[0]) + 11.0 + SANS.get_string_size(pair[1], LEFT, -1, px).x + gap
	if align == RIGHT:
		x -= width
	elif align == CENTER:
		x -= width * .5
	for pair: Array in hints:
		var w := icon_width(pair[0])
		pad_icon(pair[0], Vector2(x + w * .5, y - 7), family)
		label(pair[1], x + w + 11, y, px, TEXT, SANS, -1, LEFT, true)
		x += w + 11.0 + SANS.get_string_size(pair[1], LEFT, -1, px).x + gap
