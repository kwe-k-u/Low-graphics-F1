extends SceneTree
## `godot --headless --path . -s tools/career_sim.gd [-- seasons=6 skill=1.0]`
## Plays career seasons without physics (finishing order = pace + noise) to test progression, offers, negotiation,
## money, reputation and saving. `skill` scales how well the simulated player performs vs. the car.

func _initialize() -> void:
	var seasons := 6
	var skill_bias := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seasons="):
			seasons = a.get_slice("=", 1).to_int()
		elif a.begins_with("skill="):
			skill_bias = a.get_slice("=", 1).to_float()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42

	var start := Career.starting_offers()
	var c := Career.new_game("Test Driver", start[0])
	print("Start: %s with %s, %s/season" % [c.driver_name, c.contract["team"], Career.fmt_money(c.contract["salary"])])

	var guard := 0
	while c.season <= seasons and guard < 400:
		guard += 1
		if c.phase == "hub":
			if c.can_train() and c.money > 3 * c.training_cost():
				c.train()
			var specs := c.grid_specs()
			var scored: Array[Dictionary] = []
			for s in specs:
				var perf: float = float(s["power"]) * 40.0 + float(s["grip"]) * 40.0 + float(s["ai_skill"]) * 60.0 + rng.randf_range(-6.0, 6.0)
				if s["is_player"]:
					perf += (c.rating - 60.0) * 0.25 * skill_bias + (skill_bias - 1.0) * 10.0
				scored.append({"name": s["name"], "finished": rng.randf() > 0.04, "is_player": s["is_player"], "perf": perf})
			scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["perf"] > b["perf"])
			var res := c.record_race(scored)
			print("  S%d %s R%d  %-18s P%d (exp P%d)  pts %2d  money $%s  rep %.0f  rating %.1f" % [
				c.season, c.series()["short"], c.round_idx, c.venue() if c.phase == "hub" else "season end", res["pos"], res["expected"],
				res["points"], Career.fmt_money(c.money), c.reputation, c.rating])
		elif c.phase == "offers":
			print("  --- season %d finished P%d. Offers:" % [c.season, c.history[c.history.size() - 1]["pos"]])
			var best: Dictionary = {}
			for o in c.offers:
				print("      %-22s %-9s %s  $%s x%d  (%s)" % [o["team"], SeriesData.series(o["series_idx"])["short"], o["kind"],
					Career.fmt_money(o["salary"]), o["years"], o["role"]])
				if best.is_empty() or float(o["series_idx"]) * 2.0 + float(o["qn"]) > float(best["series_idx"]) * 2.0 + float(best["qn"]):
					best = o
			# negotiate: ask 25% more, back off if countered
			var ask := int(float(best["salary"]) * 1.25)
			var r := c.negotiate(best, ask, 2)
			print("      negotiating %s: asked $%s -> %s (%s)" % [best["team"], Career.fmt_money(ask), r["status"], r["message"]])
			var salary: int = int(best["salary"])
			var years: int = 2
			if r["status"] == "accepted" or r["status"] == "counter":
				salary = r["salary"]
				years = r["years"]
			if not c.sign(best, salary, years):
				print("      could not afford the buy-out; staying put")
				c.sign(c.offers[0], int(c.offers[0]["salary"]), 1)
	print("Final: season %d, %s, rating %.1f, rep %.0f, money $%s" % [c.season, c.series()["short"], c.rating, c.reputation, Career.fmt_money(c.money)])
	for h in c.history:
		print("  history: S%d %s %-18s P%d (%d pts) champion %s" % [h["season"], h["series"], h["team"], h["pos"], h["points"], h["champion"]])

	# save / load round trip
	c.save()
	var l := Career.load_saved()
	var ok: bool = l != null and l.season == c.season and l.series_idx == c.series_idx and l.money == c.money and is_equal_approx(l.rating, c.rating) \
		and l.points == c.points and l.contract["team"] == c.contract["team"]
	print("save/load round trip: %s" % ("OK" if ok else "MISMATCH"))
	Career.delete_save()
	quit()
