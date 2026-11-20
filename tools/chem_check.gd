extends SceneTree
## `godot --headless -s tools/chem_check.gd` : team chemistry after races where the driver kept / broke the strategy,
## and points for every classified car.

func _initialize() -> void:
	for case in [[4, 4], [2, 4], [0, 3]]:
		var c := Career.new_game("Test Driver", Career.starting_offers()[0])
		var order: Array[Dictionary] = []
		order.append({"name": c.driver_name, "finished": true, "is_player": true})
		for e in c.field:
			if not e["is_player"]:
				order.append({"name": e["driver"], "finished": true, "is_player": false})
		var r := c.record_race(order, {"strat_n": case[1], "strat_ok": case[0], "strat_log": ["kept: start on Medium"]})
		var scored := c.points.values().filter(func(v: int) -> bool: return v > 0).size()
		print("kept %d of %d -> chemistry %.1f (%s), crew x%.3f | drivers with points: %d of %d | news: %s" % [case[0], case[1], c.chemistry,
			Career.chemistry_label(c.chemistry), c.crew_mult(), scored, c.points.size(), c.news[0] if not c.news.is_empty() else ""])
	quit()
