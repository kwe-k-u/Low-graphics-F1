extends SceneTree
## `godot --headless --path . -s tools/strategy_check.gd`
## Team Principal strategy briefings: plans for each circuit and race length, wet and changing weather, driver wishes,
## the weather forecast generator, and the principal-career hooks (car set-up suggestions, driver requests, appeals).


func _init() -> void:
	for c in Circuits.real_indices():
		var lap_s := StrategyAdvisor.approx_lap_s(c)
		var line := "%-26s lap ~%.0fs " % [Circuits.get_circuit(c)["name"], lap_s]
		for lvl in 3:
			var laps := Circuits.laps_for(c, 5, lvl)
			var p := StrategyAdvisor.suggest({"laps": laps, "lap_s": lap_s, "weather": 0, "forecast": [], "seed": 7,
				"driver": {"name": "Test Driver", "skill": 0.75, "ego": 50.0}})
			line += "| %d laps: %s " % [laps, p["summary"]]
		print(line)
	var base := {"laps": 20, "lap_s": 60.0, "weather": 0, "seed": 3, "engineer": {"name": "E", "exp": 80, "judg": 85}, "coach": {"name": "C", "exp": 70, "judg": 80}}
	for ego in [20.0, 50.0, 90.0]:
		var ctx := base.duplicate()
		ctx["driver"] = {"name": "Ego %d" % int(ego), "skill": 0.8, "ego": ego}
		var p := StrategyAdvisor.suggest(ctx)
		print("ego %3d: %s  pref %s honoured %s | %s" % [int(ego), p["summary"], TyreState.compound_letter(p["driver_pref"]), p["honoured"], p["verdict"]])
	var wet := base.duplicate()
	wet["driver"] = {"name": "Wet Man", "skill": 0.8, "ego": 50.0}
	wet["forecast"] = [{"at": 0.4, "type": WeatherSystem.Type.RAIN}, {"at": 0.7, "type": WeatherSystem.Type.OVERCAST}]
	var pw := StrategyAdvisor.suggest(wet)
	print("rain at 40%%, dry at 70%%: %s" % pw["summary"])
	for v in pw["voices"]:
		print("   %s (%s): %s" % [v["who"], v["role"], v["text"]])
	wet["weather"] = WeatherSystem.Type.RAIN
	wet["forecast"] = [{"at": 0.5, "type": WeatherSystem.Type.OVERCAST}]
	print("wet start, drying at 50%%: %s" % StrategyAdvisor.suggest(wet)["summary"])
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var n := 0
	for i in 200:
		if not WeatherSystem.make_forecast(0, rng, 0.35).is_empty():
			n += 1
	print("forecast: %d of 200 dry races change" % n)
	print(WeatherSystem.forecast_text(0, [{"at": 0.4, "type": WeatherSystem.Type.RAIN}, {"at": 0.7, "type": WeatherSystem.Type.OVERCAST}], 20))
	_career_hooks()
	quit()


func _career_hooks() -> void:
	var m := ManagerCareer.new_game("Principal", 2, 2, 91)
	m.money = 50000000
	var laps := Circuits.laps_for(m.circuit_for_round(), 5, 1)
	print("--- principal career, round 1 at %s, %d laps, forecast: %s" % [m.venue(), laps, m.forecast_text(laps)])
	# Set-up suggestions: how often drivers accept, and whether refusals are right.
	var acc := 0
	var tot := 0
	var right := 0
	var refused := 0
	for rnd in 40:
		m.round_idx = rnd % m.rounds_total()
		m.race_prep = {}
		for seat in 2:
			for it in m.setup_suggestions(seat):
				tot += 1
				if it["yes"]:
					acc += 1
				else:
					refused += 1
					if float(it["gain"]) < 0.0:
						right += 1
	print("set-up ideas: %d, drivers accepted %d%%, refusals that were right %d%%" % [tot, acc * 100 / maxi(tot, 1), right * 100 / maxi(refused, 1)])
	m.round_idx = 0
	m.race_prep = {}
	var items := m.setup_suggestions(0)
	for i in items.size():
		print("   %s: %s -> %s %s (true %+.2f%%)" % [items[i]["area"], items[i]["text"], "yes" if items[i]["yes"] else "NO", items[i]["quote"], float(items[i]["gain"]) * 100.0])
		if not items[i]["yes"]:
			print("   insist: ", m.insist_setup(0, i))
	print("setup gain seat 0: %+.2f%%" % (m.setup_gain(0) * 100.0))
	var plan := m.strategy_suggestion(0, laps)
	print("strategy seat 0: %s | %s" % [plan["summary"], plan["verdict"]])
	m.set_strategy([plan, m.strategy_suggestion(1, laps)], [true, false])
	var specs := m.grid_specs()
	for sp in specs:
		if sp["tp"]:
			print("   grid spec %s: plan %s auto %s grip %.4f" % [sp["name"], StrategyAdvisor.plan_text(sp.get("plan", {})) if sp.has("plan") else "-", sp.get("auto_strategy", false), float(sp["grip"])])
	var cfg := m.race_config(1)
	print("race config weather %d changes %s" % [int(cfg["weather"]), cfg["weather_changes"]])
	# A race with radio traffic and a lost appeal.
	var me0: String = m.team()["drivers"][0]["name"]
	var mor0 := ManagerCareer.morale_of(m.team()["drivers"][0])
	var money0 := m.money
	var res := m.record_race(m.sim_race(), {"comms": {me0: {"accepted": 2, "declined": 1, "tweaks": 1, "refused": 1, "appeals_won": 0, "appeals_lost": 1}}})
	print("after race: fines $%d, morale %.1f -> %.1f, money change %d" % [int(res.get("fines", 0)), mor0, ManagerCareer.morale_of(m.team()["drivers"][0]), m.money - money0])
	for ln in res.get("prep", []):
		print("   ", ln)
	# Driver requests over a few races.
	var kinds := {}
	for k in 12:
		for q in m.driver_requests:
			kinds[q["kind"]] = int(kinds.get(q["kind"], 0)) + 1
		if not m.driver_requests.is_empty():
			var q0: Dictionary = m.driver_requests[0]
			var r := m.answer_request(0, k % 3 != 0)
			print("   request %s (%s): %s -> %s" % [q0["kind"], q0["name"], "yes" if k % 3 != 0 else "no", r["message"]])
		m.record_race(m.sim_race())
		if m.phase != "hub":
			break
	print("request kinds seen: ", kinds)
	var d := m.to_dict()
	var m2 := ManagerCareer.from_dict(JSON.parse_string(JSON.stringify(d)))
	print("save/load: requests %d -> %d, prep keys %s" % [m.driver_requests.size(), m2.driver_requests.size(), m2.race_prep.keys()])
