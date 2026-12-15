extends SceneTree

## Compare the same roster on fixed layouts. Rotate seats through four
## starting positions and bot RNG streams so no hero owns the first move.
const Arena = preload("res://sim/arena.gd")
const R = preload("res://sim/rules.gd")
var scores := {}
var stalled := false


func _initialize() -> void:
	for id: String in R.ROSTER:
		scores[id] = {"points": 0, "kills": 0, "shots": 0, "arrows": 0, "ults": 0,
				"special": 0, "melee": 0, "stomps": 0, "wins": 0}
	# Two heroes fill four seats, so each one plays twice per match.
	for layout: String in ["moss", "totem", "roots"]:
		var lineup: Array = []
		for seat in 4:
			lineup.append(R.ROSTER[seat % R.ROSTER.size()])
		for j in lineup.size():
			_match(layout, lineup.duplicate())
			lineup.push_back(lineup.pop_front())
	for hero: String in scores:
		print(hero, " ", scores[hero])
	quit(1 if stalled else 0)


func _match(layout: String, lineup: Array) -> void:
	var a := Arena.new()
	a.setup({"seed": 231, "humans": 0, "bots": 4, "target": 3, "difficulty": "normal",
			"map": layout, "characters": lineup})
	while a.state.phase != "matchover" and a.state.tick < 250 * R.HZ:
		a.step([])
		for e: Dictionary in a.events:
			if e.actor < 0:
				continue
			var stats: Dictionary = scores[lineup[e.actor]]
			match e.type:
				"shoot": stats.shots += 1
				"ult": stats.ults += 1
				"kill":
					if e.actor == e.target:
						continue
					stats.kills += 1
					if e.cause in ["arrow", "bolt", "bomb"]:
						stats.arrows += 1
					elif e.cause == "stomp":
						stats.stomps += 1
					elif e.cause == "melee":
						stats.melee += 1
					else:
						stats.special += 1
				"victory": stats.wins += 1
	if a.state.phase != "matchover":
		stalled = true
		push_error("%s: match stalled for %s" % [layout, lineup])
	for f: Dictionary in a.state.fighters:
		scores[f.hero].points += f.score
