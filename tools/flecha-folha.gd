extends SceneTree

## Folha com o desenho da flecha em vários ângulos, ampliado, para conferir os pixels.
## TLA_FOLHA=<arquivo.png> godot --headless --path game --script "$PWD/tools/flecha-folha.gd"
const Effects := preload("res://render/effects.gd")
const Paint := preload("res://ui/palette.gd")
const ZOOM := 8
const CELL := 64


func _initialize() -> void:
	var out := OS.get_environment("TLA_FOLHA")
	var kinds := ["normal", "bolt", "bomb", "drill"]
	var angles := []
	for i in 17:
		angles.append(-PI / 2 + PI * i / 16.0)
	var image := Image.create(CELL * angles.size(), CELL * kinds.size(), false, Image.FORMAT_RGBA8)
	image.fill(Color("1b2a2e"))
	for row in kinds.size():
		var kind: String = kinds[row]
		var colors: Array = Effects.ARROW_COLORS[kind].duplicate()
		var fletch: Color = Paint.HERO.mizu[3]
		colors[Effects.FLETCH] = fletch
		colors[Effects.FLETCH_DARK] = fletch.lerp(Effects.OUTLINE, 0.36)
		for col in angles.size():
			var origin := Vector2i(col * CELL + 46, row * CELL + 32)
			var shape: Dictionary = Effects._arrow_shape(angles[col], kind == "bomb", kind == "drill")
			for q: Vector2i in shape:
				for side in Effects.SIDES:
					if not shape.has(q + side):
						image.set_pixelv(origin + q + side, Effects.OUTLINE)
			for q: Vector2i in shape:
				image.set_pixelv(origin + q, colors[shape[q]])
	image.resize(image.get_width() * ZOOM / 2, image.get_height() * ZOOM / 2, Image.INTERPOLATE_NEAREST)
	image.save_png(out)
	quit()
