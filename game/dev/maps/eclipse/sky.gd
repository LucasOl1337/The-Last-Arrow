extends Node2D

## Behind the play plane. The material affects only the distant painting, never
## the platform rims, fighters or aim markers. No TIME uniform: pause freezes it.
var _air := ShaderMaterial.new()
var _stage := 0
var _tick := -1


func prepare(stage: int) -> ShaderMaterial:
	_stage = stage
	_air.shader = preload("res://dev/maps/eclipse/air.gdshader")
	_air.set_shader_parameter("stage", stage)
	advance(0.0)
	return _air


func advance(clock: float) -> void:
	_air.set_shader_parameter("clock", clock)
	var tick := floori(clock * 30.0)
	if _tick != tick:
		_tick = tick
		queue_redraw()


func _draw() -> void:
	var t := _tick / 30.0
	if _stage == 1:
		# Two flights of rooks, at different depths.
		for i in 16:
			var z := 0.65 if i < 9 else 1.0
			var x := fposmod(400 + t * 42 * z + i * 34, 1840) - 120
			var y := 275 - 116 * z + 34 * sin(i * 2.35 + t * .45) + (i % 5) * 9
			var lift := z * (3 + 4 * sin(i * 8.7 + 7 * t))
			var p := Vector2(x, y)
			for side in [-1, 1]:
				var end := Vector2(side * 10 * z, -lift)
				draw_colored_polygon(PackedVector2Array([p + Vector2.DOWN * 2, p, p + end * .46 + Vector2.UP * 2, p + end]), Color(.1,.13,.2,.74 * z))
		return
	if _stage == 5:
		# Soot and broken gilt pulled tangentially past the corona.
		var core := Vector2(797, 293)
		for i in 68:
			var radius := 233.0 + fmod(57.72 * i, 225.0)
			var a := i * 4.57 + t * (67.0 / radius)
			var p := core + Vector2.from_angle(a) * radius
			var v := Vector2.from_angle(a + PI * .5) * (2 + i % 7)
			draw_line(p, p + v, Color(1, .86, .56, .58 + .32 * sin(i + t)), 1.4, true)
		return
	for i in (96 if _stage == 2 else 48):
		var z := .5 + (i % 7) * .14
		var x := i * 137.57 + 18 * sin(i * 9.2 + t * z)
		var y := i * 53.42
		match _stage:
			2:
				var p := Vector2(fposmod(x + t * 32 * z, 1600), fposmod(y - 109 * t * z, 900))
				draw_line(p, p + Vector2(-1.7, 5) * z, Color(1,.79,.32,.8), 2 * z, true)
				draw_circle(p, 4 * z, Color(1,.4,.08,.16))
			3:
				var p := Vector2(fposmod(x, 1600), fposmod(y + 17 * t * z, 900))
				draw_circle(p, z * 1.65, Color(1,.94,.67,.5 + .4 * sin(t * z + i)))
			4:
				var p := Vector2(fposmod(x, 1600), fposmod(y + 340 * t * z, 900))
				draw_line(p, p + Vector2(1, 21) * z, Color(.6,1,.95,.28), 1.2, true)
