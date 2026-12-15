extends SceneTree

const Arena = preload("res://sim/arena.gd")
const R = preload("res://sim/rules.gd")

var failed := false


func _initialize() -> void:
	# Fixed scenarios cover each layout and all three rule sets. They double
	# as playtests: record cadence, draws and the moves bots actually use.
	var scenarios := [
		["moss", "versus", "normal", 4, 42],
		["totem", "versus", "easy", 4, 123],
		["canopy", "versus", "hard", 4, 117],
		["roots", "last", "normal", 4, 48],
		["falls", "last", "hard", 2, 52],
		["moss", "versus", "normal", 2, 973],
		["roots", "headhunter", "normal", 4, 86],
		["moss", "versus", "normal", 2, 74, ["storm", "storm"]],
		["totem", "versus", "normal", 4, 61, ["mizu", "mizu", "mizu", "mizu"]],
	]
	for s: Array in scenarios:
		_match(s)
	# A stationary player must not leave the remaining bots stuck in a
	# pursuit loop at a covered spawn or behind the wrap seam.
	_match(["moss", "versus", "normal", 3, 7], 1)
	quit(1 if failed else 0)


func _match(s: Array, humans := 0) -> void:
	var arena := Arena.new()
	arena.setup({"map": s[0], "mode": s[1], "difficulty": s[2], "humans": humans, "bots": s[3],
			"seed": s[4], "target": 5, "characters":s[5] if s.size() > 5 else Arena.DEFAULT_ROSTER})
	var w: Dictionary = arena.state
	var counts := {}
	var causes := {}
	var draws := 0
	var active := 0
	var ticks := 0
	var lengths: Array[int] = []
	var arrows := 0
	while w.phase != "matchover" and w.tick < 375 * R.HZ:
		if w.phase == "playing":
			active += 1
			ticks += 1
		arena.step([])
		arrows = maxi(arrows, w.arrows.size())
		for e: Dictionary in arena.events:
			counts[e.type] = counts.get(e.type, 0) + 1
			if e.type == "kill":
				causes[e.cause] = causes.get(e.cause, 0) + 1
			if e.type == "round" or e.type == "victory":
				if e.actor == -1:
					draws += 1
				lengths.append(roundi(ticks * 1000.0 * R.DT))
				ticks = 0
	var scores: Array = []
	for f: Dictionary in w.fighters:
		scores.append(f.score)
	print("%s · %s · %s %d bots + %d idle · score %s · %.1fs active · ms %s · %d draws · %d arrows max" % [
		s[0], s[1], s[2], s[3], humans, scores, active * R.DT, lengths, draws, arrows])
	print("  ", counts, " ", causes)
	if w.phase != "matchover" or counts.get("kill", 0) < 5 or counts.get("shoot", 0) < 3:
		failed = true
		push_error("Not enough combat or no winner in %s" % [s])
	if w.mode == "headhunter":
		if active != R.HUNT_DURATION:
			failed = true
			push_error("Wrong headhunter duration")
	elif scores.max() != 5 or w.winner < 0:
		failed = true
		push_error("Incorrect win threshold in %s" % [s])
	if w.mode != "headhunter" and lengths.max() >= R.ROUND_DURATION * 1000.0 * R.DT:
		failed = true
		push_error("A round hit the time limit in %s" % [s])
	if humans == 1 and (w.winner == 0 or w.fighters[0].kills != 0):
		failed = true
		push_error("Bots failed to engage a stationary player")
	if w.mode == "last" and counts.has("chest_spawn"):
		failed = true
		push_error("Treasure in last arrow")
