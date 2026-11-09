extends SceneTree
## `godot --headless --path . -s tools/academy_check.gd`
## Driver career: how often scouts come, what they offer and how objectives resolve for strong, average and weak drivers.
## Principal career: prospects, watch list, scouting progress, signing chance, promotion and a save/load round trip.


func _order(c: Career, my_pos: int) -> Array[Dictionary]:
	var ranked := c.field.duplicate()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return c.performance(a) > c.performance(b))
	var rest: Array[Dictionary] = []
	for e in ranked:
		if not e["is_player"]:
			rest.append({"name": e["driver"], "finished": true, "is_player": false})
	var out: Array[Dictionary] = []
	var k := 0
	for i in ranked.size():
		if i == my_pos - 1:
			out.append({"name": c.driver_name, "finished": true, "is_player": true})
		else:
			out.append(rest[k])
			k += 1
	return out


func _drive(style: String, sd: int) -> Dictionary:
	var offers := Career.starting_offers()
	var c := Career.new_game("Test Driver", offers[offers.size() - 1])
	c.season = 1 + sd * 3
	c.build_field()
	var rng := RandomNumberGenerator.new()
	rng.seed = sd * 17 + 3
	var visits := 0
	var firm := 0
	var cond := 0
	var joined := ""
	var guard := 0
	var races := 0
	while races < 10 and guard < 200:
		guard += 1
		if c.phase == "offers" or c.phase == "season_end":
			c.phase = "hub"
			c.round_idx = 0
			c.week_step = 0
			c.contract["years_left"] = 2
			c.season += 1
			c.series_idx = mini(c.series_idx, 0)
			c.build_field()
			continue
		c.advance_week()
		c.advance_week()
		if not c.scout_now.is_empty():
			visits += 1
		var exp := c.expected_position()
		var pos := clampi(exp + (-2 if style == "strong" else (0 if style == "average" else 3)) + rng.randi_range(-1, 1), 1, c.field.size())
		var before_firm := c.academy_offers.size()
		var before_cond := c.conditional.size()
		var best := 60.0 * (1.0 + 0.004 * float(pos - 1))
		c.record_race(_order(c, pos), {"best_lap": best, "field_best": 60.0, "lap_times": [best, best * 1.003, best * 1.006], "penalty_s": 0.0, "laps": 3})
		races += 1
		firm += maxi(c.academy_offers.size() - before_firm, 0)
		cond += maxi(c.conditional.size() - before_cond, 0)
		if joined == "" and not c.academy_offers.is_empty():
			c.accept_academy(0)
			joined = String(c.academy["name"])
	return {"visits": visits, "firm": firm, "cond": cond, "joined": joined, "rating": c.rating, "rep": c.reputation}


func _init() -> void:
	print("== Driver career, 30 careers x 10 races starting as an independent: scouts, offers and academy places")
	for style in ["strong", "average", "weak"]:
		var visits := 0
		var firm := 0
		var cond := 0
		var joined := 0
		var tiers := [0, 0, 0, 0, 0]
		var rating := 0.0
		for sd in 30:
			var r := _drive(style, sd)
			visits += int(r["visits"])
			firm += int(r["firm"])
			cond += int(r["cond"])
			rating += float(r["rating"])
			if r["joined"] != "":
				joined += 1
				for a in Academy.list():
					if String(r["joined"]) == String(a["name"]):
						tiers[int(a["idx"])] += 1
		print("   %-8s scout visits %3d  firm offers %3d  conditional offers %3d  joined an academy %2d/30 (by tier best..worst %s)  final rating %.1f" % [style, visits, firm, cond, joined, tiers, rating / 30.0])
	var ctx := {"pos": 3, "finished": true, "names": ["A", "B", "Me", "C"], "me": "Me", "best_lap": 60.3, "field_best": 60.0, "lap_times": [60.3, 60.5, 60.6, 63.0], "penalty_s": 0.0}
	var tests := [{"kind": "finish", "n": 3}, {"kind": "finish", "n": 2}, {"kind": "beat", "name": "C"}, {"kind": "beat", "name": "B"}, {"kind": "pace", "pct": 0.6}, {"kind": "pace", "pct": 0.3},
		{"kind": "consistent", "pct": 1.0}, {"kind": "consistent", "pct": 0.2}, {"kind": "clean"}]
	print("== objective checks (P3, +0.5% pace, laps 60.3/60.5/60.6 plus a pit lap)")
	for o in tests:
		print("   %-62s %s" % [Academy.describe(o), "met" if Academy.is_met(o, ctx) else "not met"])
	var m := ManagerCareer.new_game("Principal", 2, 2, 91)
	print("== principal career: %d prospects, academy slots %d" % [m.prospects.size(), m.academy_slots()])
	var p: Dictionary = m.prospects[0]
	var name: String = p["name"]
	var before := Academy.estimate(p)
	m.toggle_watch(name)
	for k in 4:
		m.record_race(m.sim_race())
	p = m._prospect(name)
	var after := Academy.estimate(p)
	print("   watched %s: potential estimate %.2f-%.2f (width %.2f) -> %.2f-%.2f (width %.2f) after 4 races, scouted %d%%, interest %d, true potential %.2f" % [name, before.x, before.y, before.y - before.x, after.x, after.y, after.y - after.x, int(p["scout"]), int(p["interest"]), float(p["pot"])])
	var signed := 0
	var tries := 400
	for i in tries:
		if randf() <= m.academy_signing_chance(p):
			signed += 1
	print("   signing chance shown %d%%, empirical %d%% (fee $%s)" % [int(m.academy_signing_chance(p) * 100.0), int(100.0 * signed / tries), ManagerCareer.fmt(m.academy_fee(p))])
	m.money = 50000000
	var res := m.sign_prospect(name, 0.0)
	print("   forced signing: %s | academy %d" % [res["status"], m.academy.size()])
	m.promote_academy(0, 1)
	print("   promoted: seat 2 is now %s, academy %d" % [m.team()["drivers"][1]["name"], m.academy.size()])
	for k in m.rounds_total():
		m.record_race(m.sim_race())
	print("   after a season: %d prospects, %d news lines" % [m.prospects.size(), m.news.size()])
	var b := ManagerCareer.from_dict(JSON.parse_string(JSON.stringify(m.to_dict())))
	print("   save/load ok: ", b != null and b.prospects.size() == m.prospects.size() and b.academy.size() == m.academy.size())
	var c2 := Career.new_game("Save", Career.starting_offers()[0])
	c2.academy_offers.append({"idx": 1, "years": 2, "expires": 9, "why": "x"})
	c2.conditional.append({"idx": 2, "objectives": [{"kind": "finish", "n": 3}], "races_left": 2, "born": 0})
	var d2 := Career.from_dict(JSON.parse_string(JSON.stringify(c2.to_dict())))
	print("   driver save/load ok: ", d2 != null and d2.academy_offers.size() == 1 and d2.conditional.size() == 1)
	quit()
