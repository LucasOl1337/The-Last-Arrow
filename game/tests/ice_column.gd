extends SceneTree
## The two power-ups in front of normal ammo must stay distinct at the same wall.
const Arena := preload("res://sim/arena.gd")
const R := preload("res://sim/rules.gd")

func _initialize() -> void:
	var arena := Arena.new()
	arena.setup({"map":"ice_hall", "humans":1, "bots":0, "characters":["knight"], "training":true})
	for i in R.COUNTDOWN + 1:
		arena.step([])
	var f: Dictionary = arena.state.fighters[0]
	f.pos = Vector2(500, 720)
	f.vel = Vector2.ZERO
	f.aim = Vector2.LEFT
	f.ammo = ["normal", "normal"]
	for bonus in ["bolt", "bolt", "bomb", "normal"]:
		arena._combat._give(f, bonus, true)
	var failed := false
	for expected in ["bomb", "bolt", "bolt", "normal"]:
		arena.events.clear()
		arena.state.arrows.clear()
		arena._combat._fire(f)
		var a: Dictionary = arena.state.arrows[0]
		for i in 36:
			arena._combat._projectiles()
			if a.stuck or a.pos.x < 340:
				break
		var crossed: bool = not a.stuck and a.pos.x < 340
		var stopped: bool = a.stuck and absf(a.pos.x - 450) < 1
		var blast := arena.events.any(func(e): return e.type == "explosion" and e.kind == "bomb")
		var ok: bool = expected == a.kind and (crossed if expected == "bolt" else stopped) and blast == (expected == "bomb")
		print(expected, " -> ", a.kind, " x=", a.pos.x, " stuck=", a.stuck, " blast=", blast, " ok=", ok)
		failed = failed or not ok
	quit(1 if failed else 0)
