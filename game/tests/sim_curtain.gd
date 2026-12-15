extends SceneTree

## Bot-only rounds that start 32 seconds from the end. Combat cannot kill
## (every archer stays protected), so the curtain is the only threat and every
## death it causes is measured. The bots must hold out until the open middle is
## narrower than about three bodies.
const Arena = preload("res://sim/arena.gd")
const Maps = preload("res://sim/maps.gd")
const R = preload("res://sim/rules.gd")
## Two heroes for four bots: they repeat, alternating which one starts.
const ROSTER := ["mizu", "storm", "mizu", "storm", "mizu"]
## Deaths later than this are unavoidable: the middle is under 140 units wide.
const LAST_STAND := 1.0

var checks := 0
var failures := 0


func _initialize() -> void:
	var rounds := 0
	var deaths := 0
	var early: Array = []
	for map_id: String in Maps.LAYOUTS:
		for mode: String in R.CURTAIN_MODES:
			for seed_value in 3:
				var a := Arena.new()
				a.setup({"humans": 0, "bots": 4, "map": map_id, "mode": mode, "seed": 300 + seed_value,
						"difficulty": ["easy", "normal", "hard"][seed_value],
						"characters": ROSTER.slice(seed_value % 2, seed_value % 2 + 4)})
				while a.state.phase != "playing":
					a.step([])
				a._phase_ticks = 32 * R.HZ
				a.state.remaining = a._phase_ticks * R.DT
				rounds += 1
				while a.state.phase == "playing":
					for f: Dictionary in a.state.fighters:
						f.invuln = 5.0
					var left: float = a.state.remaining - R.DT
					a.step([])
					for e: Dictionary in a.events:
						if e.type != "kill":
							continue
						_expect(e.cause == "curtain", "only the curtain can kill here")
						deaths += 1
						if left > LAST_STAND:
							early.append("%s %s %s %.1f s" % [map_id, mode, a.state.fighters[e.target].hero, left])
				# The last archer squeezed out may still win the round.
				_expect(a.state.phase == "roundover", map_id + ": the curtain ends the round")
	_expect(early.is_empty(), "bots stay out of the curtain: %s" % [early])
	print("Cortina com bots: %d rodadas, %d mortes na cortina, %d antes de %.0f s. %d verificações, %d falhas." % [
			rounds, deaths, early.size(), LAST_STAND, checks, failures])
	quit(1 if failures else 0)


func _expect(valid: bool, note: String) -> void:
	checks += 1
	if not valid:
		failures += 1
		push_error(note)
