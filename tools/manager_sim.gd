extends SceneTree
## `godot --headless --path . -s tools/manager_sim.gd`
## Balance check for the manager career: plays many seasons with simulated races under several management styles and
## prints how each fares (finish position, budget, board, sackings, promotions), plus league parity, starting research
## and chemistry statistics. Also checks save/load.

const SEASONS := 6
const SEEDS := 30


func _manage(m: ManagerCareer, style: String) -> void:
	for seat in 2:
		if m.team()["drivers"][seat].is_empty():
			var best := -1
			for i in m.pool.size():
				var better := best < 0 or (float(m.pool[i]["skill"]) < float(m.pool[best]["skill"]) if style == "reckless" else float(m.pool[i]["skill"]) > float(m.pool[best]["skill"]))
				if m.signing_fee(m.pool[i]) <= m.money * 0.3 and better:
					best = i
			if best < 0:
				best = 0
			if m.sign_driver(best, seat) != "":
				m.team()["drivers"][seat] = m.pool.pop_at(best)
	if style == "idle" or style == "reckless":
		return
	var reserve := 0.15 if style == "balanced" else 0.0
	while m.research_slots_free() > 0:
		var pick := ""
		var pick_cost := 0
		for n in ResearchTree.NODES:
			if ResearchTree.state(m.team()["research"], n["id"]) == "available":
				var c := m.research_cost(n["id"])
				if pick == "" or c < pick_cost:
					pick = n["id"]
					pick_cost = c
		if pick == "" or float(m.money - pick_cost) < reserve * float(m.sponsor_income()) * m.rounds_total():
			break
		if m.start_research(pick) != "":
			break
	if style == "balanced" and m.round_idx == 0:
		if not m.staff.has("engineer") and m.money > 3 * m.running_cost_per_race():
			m.hire("engineer", Staff.pool("engineer", m.season, m.series_idx)[3])
		if not m.staff.has("coach") and m.money > 3 * m.running_cost_per_race():
			m.hire("coach", Staff.pool("coach", m.season, m.series_idx)[3])


func _play(series_i: int, team_i: int, style: String, seed_v: int) -> Dictionary:
	var m := ManagerCareer.new_game("Sim", series_i, team_i)
	m.seed_v = seed_v
	m._build_league([])
	m._new_season_setup()
	var ranks: Array[int] = []
	var sacked := 0
	var promoted := 0
	var guard := 0
	while m.history.size() < SEASONS and guard < 400:
		guard += 1
		if m.phase == "offers":
			sacked += 1
			m.take_offer(m.offers[0])
		elif m.phase == "season_end":
			ranks.append(int(m.history[m.history.size() - 1]["rank"]))
			if not m.offers.is_empty() and m.offers[0]["series"] > m.series_idx:
				promoted += 1
				m.take_offer(m.offers[0])
			else:
				m.start_next_season()
		else:
			_manage(m, style)
			m.record_race(m.sim_race())
	return {"ranks": ranks, "money": m.money, "board": m.board, "sacked": sacked, "promoted": promoted, "series": m.series_idx}


func _avg(a: Array) -> float:
	var s := 0.0
	for x in a:
		s += float(x)
	return s / maxf(float(a.size()), 1.0)


func _init() -> void:
	print("== Research at the start (nodes done of %d)" % ResearchTree.NODES.size())
	for si in [1, 2]:
		var m := ManagerCareer.new_game("Probe", si, 0)
		var parts: Array[String] = []
		for t in m.teams:
			parts.append("%s %d (focus %s)" % [String(t["name"]).split(" ")[0], ResearchTree.done_count(t["research"]), t["research"]["focus"]])
		print("  %s: %s" % [SeriesData.series(si)["short"], ", ".join(parts)])
	print("== Chemistry at the start (share of teams below 50 = fighting)")
	var low := 0
	var all := 0
	var chems: Array[float] = []
	for sd in 40:
		var m := ManagerCareer.new_game("Probe", 1 + sd % 2, sd % 5)
		m.seed_v = sd * 7
		m._build_league([])
		for t in m.teams:
			var c := m.chemistry(t)
			chems.append(c)
			all += 1
			if c < 50.0:
				low += 1
	chems.sort()
	print("  %d%% of teams fight; min %.0f, median %.0f, max %.0f" % [int(100.0 * low / all), chems[0], chems[chems.size() / 2], chems[chems.size() - 1]])
	print("== Seasons: %d seeds x %d seasons per row (rank 1 = best of 5)" % [SEEDS, SEASONS])
	for cfg in [[1, 4, "worst F2 team"], [1, 2, "mid F2 team"], [1, 0, "best F2 team"], [2, 4, "worst F1 team"], [2, 0, "best F1 team"]]:
		for style in ["idle", "balanced", "spender", "reckless"]:
			var first: Array[float] = []
			var last: Array[float] = []
			var money: Array[float] = []
			var board: Array[float] = []
			var sacked := 0
			var promoted := 0
			var champs := 0
			for sd in SEEDS:
				var r := _play(cfg[0], cfg[1], style, 1000 + sd * 13)
				first.append(r["ranks"][0])
				last.append(r["ranks"][r["ranks"].size() - 1])
				money.append(float(r["money"]))
				board.append(float(r["board"]))
				sacked += int(r["sacked"])
				promoted += int(r["promoted"])
				champs += r["ranks"].count(1)
			print("  %-14s %-9s rank s1 %.1f -> s%d %.1f | board %3.0f | money $%s | sacked %d, promoted %d, titles %d" % [
				cfg[2], style, _avg(first), SEASONS, _avg(last), _avg(board), ManagerCareer.fmt(int(_avg(money))), sacked, promoted, champs])
	# League parity: how often does each strength slot win the title when the player does nothing?
	var wins := [0, 0, 0, 0, 0]
	var total := 0
	for sd in 40:
		var m := ManagerCareer.new_game("Parity", 2, 2)
		m.seed_v = 5000 + sd
		m._build_league([])
		m._new_season_setup()
		for k in 5 * m.rounds_total():
			if m.phase != "hub":
				m.start_next_season()
			m.record_race(m.sim_race())
			if m.phase == "season_end":
				var champ: String = m.history[m.history.size() - 1]["champion"]
				for i in 5:
					if SeriesData.TEAMS[2][i][0] == champ:
						wins[i] += 1
				total += 1
	print("== F1 constructors' titles by original car slot (best..worst), %d seasons: %s" % [total, wins])
	_negotiation_check()
	m_save_check()
	quit()


func m_save_check() -> void:
	var m := ManagerCareer.new_game("Save", 2, 1)
	for k in 7:
		m.record_race(m.sim_race())
	m.start_research(ResearchTree.NODES[0]["id"])
	m.save()
	var b := ManagerCareer.load_saved()
	print("== save/load ok: ", b != null and b.season == m.season and b.team()["research"]["done"].size() == m.team()["research"]["done"].size() and b.team()["research"]["active"].size() == m.team()["research"]["active"].size())
	ManagerCareer.delete_save()


func _negotiation_check() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var bad := 0
	var m := ManagerCareer.new_game("Neg", 1, 2)
	for k in 6:
		m.record_race(m.sim_race())
	m.money = 50000000
	print("== driver negotiation (leverage %.2f)" % m.negotiation_leverage())
	for frac in [1.0, 0.95, 0.85, 0.75, 0.6]:
		for yrs in [1, 3]:
			var d: Dictionary = m.pool[0]
			var offer := int(float(d["wage"]) * frac / 1000.0) * 1000
			var shown := m.signing_chance(d, offer, yrs)
			var acc := 0
			for i in 3000:
				d.erase("_fails")
				if m.negotiate_driver(0, offer, yrs, rng.randf())["status"] == "accepted":
					acc += 1
			var emp := float(acc) / 3000.0
			if absf(emp - shown) > 0.03:
				bad += 1
			print("   offer %3d%% of asking, %dy: shown %3d%%  empirical %3d%%" % [int(frac * 100), yrs, int(shown * 100), int(emp * 100)])
	var d2: Dictionary = m.pool[0]
	var res := m.negotiate_driver(0, int(d2["wage"]), 2)
	var name: String = d2["name"]
	var before := m.money
	m.sign_driver(0, 0, int(res["wage"]), int(res["years"]))
	var signed: Dictionary = m.team()["drivers"][0]
	var ok: bool = signed["name"] == name and int(signed["wage"]) == int(res["wage"]) and int(signed["years"]) == int(res["years"])
	print("   signed contract equals the agreed deal: %s; fee paid $%s; mismatches: %d" % [ok, ManagerCareer.fmt(before - m.money), bad])
