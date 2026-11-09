extends SceneTree
## `godot --headless --path . -s tools/manager_sim.gd`
## Plays several manager-career seasons with simulated races: upgrades, signings, board verdicts, promotion/sacking, save/load.


func _init() -> void:
	for start in [[1, 4], [1, 0], [2, 4]]:
		var m := ManagerCareer.new_game("Test Principal", start[0], start[1])
		print("== start series %d team %s (strength rank %d, objective P%d, money $%s)" % [start[0], m.team()["name"], m.strength_rank(m.player_team), m.objective, ManagerCareer.fmt(m.money)])
		for guard in 40:
			if m.phase == "offers":
				print("   OFFERS (sacked=%s): %s" % [m.sacked, ", ".join(m.offers.map(func(o: Dictionary) -> String: return "%s (series %d)" % [o["name"], o["series"]]))])
				m.take_offer(m.offers[0])
				continue
			if m.phase == "season_end":
				var h: Dictionary = m.history[m.history.size() - 1]
				print("   season %d: %s P%d (target P%d) %s | board %.0f money $%s rep %.0f" % [h["season"], h["team"], h["rank"], h["objective"], h["verdict"], m.board, ManagerCareer.fmt(m.money), m.reputation])
				if not m.offers.is_empty():
					print("   promotion offers: ", m.offers.size())
					m.take_offer(m.offers[0])
				else:
					m.start_next_season()
				continue
			# Management between races: buy what we can afford, fill empty seats.
			for seat in 2:
				if m.team()["drivers"][seat].is_empty():
					var best := 0
					for i in m.pool.size():
						if float(m.pool[i]["skill"]) > float(m.pool[best]["skill"]):
							best = i
					var err := m.sign_driver(best, seat)
					if err != "":
						print("   cannot sign: ", err)
						m.team()["drivers"][seat] = m.pool.pop_back()
			for k in ManagerCareer.KINDS:
				m.buy_upgrade(k)
			if m.round_idx == 0 and not m.staff.has("coach"):
				m.hire("coach", Staff.pool("coach", m.season, m.series_idx)[3])
			m.record_race(m.sim_race())
			if m.season > 6:
				break
		print("   history: ", m.history.size(), " seasons, race log ", m.race_log.size())
		m.save()
		var back := ManagerCareer.load_saved()
		print("   save/load ok: ", back != null and back.season == m.season and back.teams.size() == m.teams.size() and back.team()["name"] == m.team()["name"])
		var specs := m.grid_specs()
		print("   grid cars %d, mine %d" % [specs.size(), specs.filter(func(s: Dictionary) -> bool: return s["tp"]).size()])
	ManagerCareer.delete_save()
	quit()
