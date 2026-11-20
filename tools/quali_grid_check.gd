extends SceneTree
## `godot --headless -s tools/quali_grid_check.gd` : the qualifying timesheet decides the race grid.

func _initialize() -> void:
	var c := Career.new_game("Test Driver", Career.starting_offers()[0])
	var times := {}
	var rv := c.quali_rivals()
	for i in rv.size():
		times[rv[i]["name"]] = 60.0 + float(rv.size() - i) * 0.5      # reverse the field's pace order on purpose
	var res := c.apply_quali(61.25, 60.0, times)
	var grid := c.grid_specs().map(func(s: Dictionary) -> String: return s["name"])
	var sheet := c.quali_rows.map(func(r: Dictionary) -> String: return r["name"])
	print("timesheet: ", c.quali_rows.map(func(r: Dictionary) -> String: return "%s %.2f" % [r["name"], r["time"]]))
	print("race grid: ", grid)
	print("grid follows the timesheet: %s   (you P%d)" % [grid == sheet, res["pos"]])
	var cfg := c.race_config(0)
	print("race config grid follows too: %s" % [cfg["grid"].map(func(s: Dictionary) -> String: return s["name"]) == sheet])
	quit()
