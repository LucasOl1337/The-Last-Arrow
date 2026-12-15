extends SceneTree

## Compare all 4 heroes (Mizu, Storm, Kazan, Nyx) across diverse arenas and
## rotated seats/RNG streams so no hero owns first move or arena bias.
## Runs 24 full 4-bot matches (6 arenas x 4 seat rotations) and prints a
## detailed balance table (wins, points, kills, deaths, shots, ults, special, melee, stomps).
const Arena = preload("res://sim/arena.gd")
const R = preload("res://sim/rules.gd")

const BALANCE_ARENAS := ["moss", "totem", "canopy", "roots", "ice", "forge"]
var scores := {}
var stalled := false
var total_matches := 0


func _initialize() -> void:
	for id: String in R.ROSTER:
		scores[id] = {
			"wins": 0, "points": 0, "kills": 0, "deaths": 0, "self_deaths": 0,
			"shots": 0, "arrows": 0, "ults": 0, "special": 0, "melee": 0, "stomps": 0,
		}
	for a_idx in BALANCE_ARENAS.size():
		var layout: String = BALANCE_ARENAS[a_idx]
		var lineup: Array = []
		for seat in 4:
			lineup.append(R.ROSTER[seat % R.ROSTER.size()])
		for rot in lineup.size():
			_match(layout, lineup.duplicate(), 231 + a_idx * 97 + rot * 19)
			lineup.push_back(lineup.pop_front())
	print("=== Balanco dos 4 Herois (%d partidas, %d arenas x 4 rotacoes) ===" % [total_matches, BALANCE_ARENAS.size()])
	for hero: String in R.ROSTER:
		var s: Dictionary = scores[hero]
		var wr := 100.0 * float(s.wins) / float(maxi(1, total_matches))
		var kd := float(s.kills) / float(maxi(1, s.deaths))
		var ult_conv := 100.0 * float(s.special) / float(maxi(1, s.ults))
		print("%-5s wins=%2d (%4.1f%%) pts=%3d kills=%3d deaths=%3d (self=%2d) kd=%.2f shots=%3d arrows=%3d ults=%3d spec=%2d (%4.1f%%) melee=%2d stomp=%2d" % [
			hero, s.wins, wr, s.points, s.kills, s.deaths, s.self_deaths, kd,
			s.shots, s.arrows, s.ults, s.special, ult_conv, s.melee, s.stomps
		])
	quit(1 if stalled else 0)


func _match(layout: String, lineup: Array, seed_val: int) -> void:
	total_matches += 1
	var a := Arena.new()
	a.setup({"seed": seed_val, "humans": 0, "bots": 4, "target": 3, "difficulty": "normal",
			"map": layout, "characters": lineup})
	while a.state.phase != "matchover" and a.state.tick < 250 * R.HZ:
		a.step([])
		for e: Dictionary in a.events:
			if e.type == "kill":
				var victim_id: int = e.get("target", -1)
				if victim_id >= 0 and victim_id < lineup.size():
					scores[lineup[victim_id]].deaths += 1
					if e.actor < 0 or e.actor == victim_id:
						scores[lineup[victim_id]].self_deaths += 1
			if e.actor < 0 or e.actor >= lineup.size():
				continue
			var stats: Dictionary = scores[lineup[e.actor]]
			match e.type:
				"shoot": stats.shots += 1
				"ult": stats.ults += 1
				"kill":
					if e.actor == e.target:
						continue
					stats.kills += 1
					if e.cause in ["arrow", "bolt", "bomb", "super_bomb", "laser", "bramble", "drill", "feather", "trigger", "prism"]:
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
