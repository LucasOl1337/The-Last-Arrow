extends SceneTree

## Check comparisons within each roster, independently of who joined the match.
const Menu := preload("res://ui/menu.gd")
const Rules := preload("res://sim/rules.gd")
const DevMode := preload("res://dev/dev_mode.gd")


func _init() -> void:
	var failures := 0
	for roster in [Rules.ROSTER, DevMode.DEV_ROSTER]:
		var peak := Vector4.ZERO
		for hero: String in roster:
			var bars := Menu._hero_bars(hero, roster)
			peak = peak.max(bars)
			var a: Dictionary = Rules.HEROES[DevMode.base_hero(hero)]
			for rival: String in roster:
				var b: Dictionary = Rules.HEROES[DevMode.base_hero(rival)]
				var relative := bars / Menu._hero_bars(rival, roster)
				var expected := Vector4(a.run / b.run, a.dash / b.dash, a.reach / b.reach, float(b.shot) / a.shot)
				if not relative.is_equal_approx(expected):
					push_error("Proporções de %s e %s não correspondem à partida" % [hero, rival])
					failures += 1
		if not peak.is_equal_approx(Vector4.ONE):
			push_error("Cada barra deve ter uma referência de 100%% em %s" % [roster])
			failures += 1
	print("Atributos dos arqueiros: %d falhas." % failures)
	quit(1 if failures else 0)
