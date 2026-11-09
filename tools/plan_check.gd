extends SceneTree
## `godot --headless --path . -s tools/plan_check.gd`
## Checks the driver-career strategy meeting and the principal relationship: the shown chance matches the empirical
## acceptance, partial deals only happen just above the chance, and refusing calls moves rapport as designed.


func _init() -> void:
	var c := Career.new_game("Plan", Career.starting_offers()[0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var plans := {
		"one stop": {"start": 1, "stops": [{"lap": 5, "tyre": 2}], "pace": [], "target": 0, "p1_pos": 0, "p1_to": 0},
		"two stops": {"start": 1, "stops": [{"lap": 3, "tyre": 2}, {"lap": 7, "tyre": 1}], "pace": [], "target": 0, "p1_pos": 0, "p1_to": 0},
		"no stop": {"start": 1, "stops": [], "pace": [], "target": 0, "p1_pos": 0, "p1_to": 0},
		"bold": {"start": 1, "stops": [{"lap": 5, "tyre": 2}], "pace": [{"mode": "push", "from": 2, "to": 4}], "target": 1, "p1_pos": 0, "p1_to": 0},
	}
	for rapport in [20.0, 55.0, 90.0]:
		c.rapport = rapport
		print("== rapport %.0f (say %.0f%%)" % [rapport, c.strategy_influence() * 100.0])
		for k in plans:
			var a := c.plan_assessment(plans[k], true)
			var acc := 0
			var part := 0
			var n := 4000
			for i in n:
				var res := c.propose_strategy_plan(plans[k], true, rng.randf())
				if res["status"] == "accepted":
					acc += 1
				elif res["status"] == "partial":
					part += 1
			print("   %-10s shown %3d%%  accepted %3d%%  partial %3d%%  %s" % [k, int(float(a["chance"]) * 100.0), int(100.0 * acc / n), int(100.0 * part / n), a["notes"]])
	# Rapport after a race with refused calls vs followed calls.
	for case in [{"f": 2, "r": 0}, {"f": 0, "r": 0}, {"f": 0, "r": 2}, {"f": 1, "r": 1}]:
		var d := Career.new_game("Plan", Career.starting_offers()[0])
		var order: Array[Dictionary] = []
		for f in d.grid_specs():
			order.append({"name": f["name"], "finished": true, "is_player": f["is_player"]})
		var before := d.rapport
		d.record_race(order, {"tp_orders": int(case["f"]) + int(case["r"]), "tp_followed": case["f"], "tp_refused": case["r"], "laps": 5})
		print("   followed %d refused %d: rapport %.1f -> %.1f" % [case["f"], case["r"], before, d.rapport])
	quit()
