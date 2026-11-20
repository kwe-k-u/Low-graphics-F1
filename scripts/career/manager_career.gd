class_name ManagerCareer
extends RefCounted
## Team Principal career (the "manager career" next to the driver career): you own a team in F2 or F1, run both cars on
## race days, and between races manage the budget, car development, drivers and staff. A board sets a target each
## season; hit it and you are trusted (and may be promoted), miss it repeatedly and you are sacked.
## Pure data, saved to user://manager.json. No scene or autoload references, so tools can simulate whole seasons.

const SAVE_PATH := "user://manager.json"
const MAX_DEV := 8
const CAR_W := 0.16            # weight of the car in expected performance (the driver counts for more than in real F1, for gameplay)
const SKILL_W := 0.42
const DEV_STEP := 0.012            # each development level is +1.2% on that car system
const KINDS := {"engine": "Engine (power)", "aero": "Aerodynamics (downforce)", "chassis": "Chassis and tyres (grip)"}
const DRIVER_ROLES: Array[String] = ["engineer", "coach", "scout"]

var manager_name := "Principal"
var season := 1
var series_idx := 1                 # 1 = Formula 2, 2 = Formula 1
var round_idx := 0
var player_team := 0
var money := 0
var reputation := 20.0              # 0..100: grows with success, opens better jobs
var board := 60.0                   # board confidence 0..100; sacked below SACK_AT
var objective := 3                  # constructors' position the board expects this season
var teams: Array[Dictionary] = []   # {name, color, base, dev{engine,aero,chassis}, drivers[]}
var pool: Array[Dictionary] = []    # free-agent drivers
var staff := {}                     # role -> {name, exp, judg, salary}; "principal" is you and grows with experience
var driver_pts := {}                # driver name -> points this season
var team_pts := {}                  # team name -> points this season
var race_log: Array[Dictionary] = []
var history: Array[Dictionary] = []
var news: Array[String] = []
var phase := "hub"                  # "hub" | "season_end" | "offers"
var offers: Array[Dictionary] = []
var sacked := false
var seed_v := 1
var quali_grid: Array = []                  # driver names in grid order once qualifying has been run this round
var quali_result: Array = []                # [{name, team, time, mine, note}]
var sponsors: Array = []                    # signed deals
var sponsor_offers: Array = []              # deals on the table this season
var season_stats := {"podiums": 0, "wins": 0}
var sponsor_log: Array = []                 # settled deals {diff, kind, met} (for balance tools)
var season_targets := {}                    # the principal's own goals for the season (see default_season_targets)
var weekend := {}                           # this round's targets: {set, seats: [{quali, finish, p1_to, p1_pos, floor, rival}, ...]}
var talks := {}                             # driver name -> true once spoken to this round
var last_goals: Array = []                  # per-driver target results of the most recent race
var last_season_goals: Array = []           # results of the season targets, shown at the end of the season
var goal_stats := {"met": 0, "missed": 0}   # balance tools

const SACK_AT := 18.0
const QUALI_PLANS: Array[String] = ["Safe lap", "Balanced", "Push to the limit"]
const QUALI_BONUS: Array[float] = [0.0, 0.015, 0.05]
const QUALI_NOISE: Array[float] = [0.025, 0.05, 0.09]
const QUALI_MISTAKE: Array[float] = [0.0, 0.05, 0.22]


# ---------------------------------------------------------------- economy

static func econ(series_i: int) -> Dictionary:
	if series_i <= 1:
		return {"sponsor": 250000, "prize_pt": 8000, "upgrade": 500000, "start": 2400000}
	return {"sponsor": 1600000, "prize_pt": 60000, "upgrade": 3000000, "start": 15000000}


static func driver_wage(skill: float, series_i: int) -> int:
	var base := float(SeriesData.series(series_i)["salary"])
	return int(base * (0.3 + 4.0 * maxf(skill - 0.42, 0.0)) / 1000.0) * 1000


func rounds_total() -> int:
	return int(SeriesData.series(series_idx)["rounds"])


func series() -> Dictionary:
	return SeriesData.series(series_idx)


func team() -> Dictionary:
	return teams[player_team]


# ---------------------------------------------------------------- creation

static func new_game(name: String, series_i: int, team_i: int, seed_value := -1) -> ManagerCareer:
	var m := ManagerCareer.new()
	m.manager_name = name
	m.series_idx = clampi(series_i, 1, 2)
	m.seed_v = randi() % 100000 if seed_value < 0 else seed_value
	m.player_team = team_i
	m.money = int(econ(m.series_idx)["start"])
	m.staff["principal"] = {"role": "principal", "name": name, "exp": 32, "judg": 36, "salary": 0}
	m._build_league([])
	m._new_season_setup()
	m._fill_prospects(8)
	m.news.append("The board has appointed you team principal of %s." % m.team()["name"])
	return m


func _rng(salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v * 31 + season * 977 + series_idx * 53 + salt
	return r


func _free_names(taken: Array) -> Array[String]:
	var names: Array[String] = []
	for n in SeriesData.DRIVER_NAMES:
		if not taken.has(n):
			names.append(n)
	var r := _rng(3)
	for i in range(names.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var tmp := names[i]
		names[i] = names[j]
		names[j] = tmp
	return names


func _gen_driver(r: RandomNumberGenerator, name: String, level: float) -> Dictionary:
	var age := r.randi_range(19, 34)
	var skill := clampf(0.55 + level * 0.20 + r.randf_range(-0.10, 0.10), 0.40, 0.95)
	var pot := clampf(skill + maxf(0.0, (29 - age) * 0.012) + r.randf_range(0.0, 0.05), skill, 0.98)
	return {"name": name, "skill": skill, "pot": pot, "age": age, "years": r.randi_range(1, 3), "wage": driver_wage(skill, series_idx),
		"ego": r.randi_range(20, 95), "team": r.randi_range(20, 95), "morale": 62.0, "motivation": float(40 + abs(hash(name)) % 41), "streak": 0}


## Builds the whole league for the current series. `keep` = the player's drivers who come along.
func _build_league(keep: Array) -> void:
	var r := _rng(1)
	var taken: Array = []
	for d in keep:
		taken.append(d["name"])
	var names := _free_names(taken)
	teams.clear()
	var defs: Array = SeriesData.TEAMS[series_idx]
	for i in defs.size():
		var qn := SeriesData.team_qn(series_idx, i)
		var t := {"name": defs[i][0], "color": defs[i][1], "base": qn, "dev": {}, "drivers": [], "pair": "", "together": 0,
			"research": ResearchTree.initial(series_idx, qn, r)}
		sync_dev(t)
		for seat in 2:
			if i == player_team and seat < keep.size():
				t["drivers"].append(keep[seat])
			else:
				t["drivers"].append(_gen_driver(r, names.pop_back(), qn))
		teams.append(t)
	pool.clear()
	for k in 6:
		var d := _gen_driver(r, names.pop_back(), r.randf())
		d["years"] = 2
		pool.append(d)


func _new_season_setup() -> void:
	round_idx = 0
	driver_pts.clear()
	team_pts.clear()
	for t in teams:
		team_pts[t["name"]] = 0
		for d in t["drivers"]:
			if not d.is_empty():
				driver_pts[d["name"]] = 0
	var ambition := 1 if (board >= 65.0 or reputation >= 30.0) else 0
	var expect := strength_rank(player_team)
	if not history.is_empty() and history[history.size() - 1]["team"] == team()["name"]:
		# The board remembers: expectations follow the team's standing and last result, not just today's strength.
		expect = int(round((float(base_rank(player_team)) + float(history[history.size() - 1]["rank"])) / 2.0))
	objective = clampi(expect - ambition, 1, teams.size())
	season_stats = {"podiums": 0, "wins": 0, "pit_sum": 0.0, "pit_n": 0}
	season_targets = default_season_targets()
	weekend = {}
	talks = {}
	for d in team()["drivers"]:
		if not d.is_empty():
			d["morale"] = morale_of(d) + (62.0 - morale_of(d)) * 0.3          # a new season is a fresh start, partly
	phase = "hub"
	_update_principal()
	_gen_sponsor_offers()


func _update_principal() -> void:
	var p: Dictionary = staff["principal"]
	p["exp"] = int(clampf(32.0 + (season - 1) * 5.0 + reputation * 0.25, 10.0, 96.0))
	p["judg"] = int(clampf(36.0 + (season - 1) * 4.0 + reputation * 0.2, 10.0, 96.0))


# ---------------------------------------------------------------- strength

func dev_levels(t: Dictionary) -> int:
	var d: Dictionary = t["dev"]
	return int(d["engine"]) + int(d["aero"]) + int(d["chassis"])


## Development levels are derived from the finished research nodes (kept in t["dev"] for quick reads).
## Failure-rate multiplier of a team's cars (1 = typical): better cars and the reliability programme help, so does a good engineer.
func reliability(t: Dictionary) -> float:
	var f := (1.25 - 0.5 * float(t["base"])) * ResearchTree.rel_mult(t["research"])
	if is_mine(t):
		f *= 1.0 - 0.25 * engineer_quality()
	return f


func sync_dev(t: Dictionary) -> void:
	t["dev"] = {"engine": ResearchTree.levels(t["research"], "engine"), "aero": ResearchTree.levels(t["research"], "aero"),
		"chassis": ResearchTree.levels(t["research"], "chassis")}


func is_mine(t: Dictionary) -> bool:
	return t["name"] == team()["name"]


## Driver chemistry of a team, 0..100. Two big egos of similar speed clash; teamwork, a clear number one, years together,
## the driver simulator and a good coach help. Below 50 the drivers fight on the grid.
func chemistry_of(a: Dictionary, b: Dictionary, t: Dictionary) -> float:
	if a.is_empty() or b.is_empty():
		return 60.0
	var rivalry := minf(float(a["ego"]), float(b["ego"])) / 100.0 * clampf(1.0 - absf(float(a["skill"]) - float(b["skill"])) / 0.25, 0.0, 1.0)
	var coop := (float(a["team"]) + float(b["team"])) / 200.0
	var v := 50.0 + 30.0 * coop - 42.0 * rivalry
	if absf(float(a["skill"]) - float(b["skill"])) > 0.12:
		v += 8.0                                   # a clear number one settles who gets priority
	v += minf(float(t.get("together", 0)), 3.0) * 4.0
	v += ResearchTree.chem_bonus(t["research"])
	v -= 3.0 * float(t.get("tension", 0))                 # ignored team orders leave a mark
	if bool(a.get("no1", false)) or bool(b.get("no1", false)):
		v += 6.0                                   # a declared number one settles the pecking order
	if is_mine(t) and staff.has("coach"):
		v += 10.0 * Staff.quality(staff["coach"])
	return clampf(v, 0.0, 100.0)


func chemistry(t: Dictionary) -> float:
	return chemistry_of(t["drivers"][0], t["drivers"][1], t)


static func chem_label(v: float) -> String:
	if v >= 75.0:
		return "Great"
	if v >= 55.0:
		return "Good"
	if v >= 40.0:
		return "Tense"
	return "Toxic"


## Chemistry the team would have if `cand` took `seat`.
func chemistry_if(cand: Dictionary, seat: int) -> float:
	var t := team()
	var other: Dictionary = t["drivers"][1 - seat]
	var tt := t.duplicate()
	tt["together"] = 0
	return chemistry_of(cand, other, tt)


func car_rating(t: Dictionary) -> float:
	return float(t["base"]) * 0.7 + float(dev_levels(t)) / (MAX_DEV * 3.0) * 0.8


func avg_skill(t: Dictionary) -> float:
	var s := 0.0
	var n := 0
	for d in t["drivers"]:
		if not d.is_empty():
			s += float(d["skill"])
			n += 1
	return s / maxf(float(n), 1.0)


## Expected performance: the car and the drivers combined (the same numbers the simulated races use).
func strength(t: Dictionary) -> float:
	var sev := clampf((50.0 - chemistry(t)) / 50.0, 0.0, 1.0)
	return car_rating(t) * CAR_W + avg_skill(t) * SKILL_W - 0.04 * sev


func base_rank(ti: int) -> int:
	var mine := float(teams[ti]["base"])
	var rank := 1
	for i in teams.size():
		if i != ti and float(teams[i]["base"]) > mine:
			rank += 1
	return rank


func strength_rank(ti: int) -> int:
	var mine := strength(teams[ti])
	var rank := 1
	for i in teams.size():
		if i != ti and strength(teams[i]) > mine:
			rank += 1
	return rank


func team_index(name: String) -> int:
	for i in teams.size():
		if teams[i]["name"] == name:
			return i
	return -1


func team_of_driver(name: String) -> int:
	for i in teams.size():
		for d in teams[i]["drivers"]:
			if not d.is_empty() and d["name"] == name:
				return i
	return -1


# ---------------------------------------------------------------- calendar

func circuit_for_round() -> int:
	var reals := Circuits.real_indices()
	return reals[(round_idx + season * 2 + player_team) % reals.size()]


func venue() -> String:
	return String(Circuits.get_circuit(circuit_for_round())["name"])


func weather_for_round() -> int:
	var r := _rng(100 + round_idx)
	var odds: Array = SeriesData.WEATHER_ODDS[mini(round_idx / 3, 1)]
	var x := r.randf()
	var acc := 0.0
	for i in odds.size():
		acc += float(odds[i])
		if x <= acc:
			return i
	return 0


func _lead_seat() -> int:
	return 0 if not team()["drivers"][0].is_empty() else 1


func seats_filled() -> bool:
	for d in team()["drivers"]:
		if d.is_empty():
			return false
	return true


## The grid for a Team Principal race: every team's two cars, the player's team flagged as yours.
func grid_specs() -> Array[Dictionary]:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v + season * 101 + round_idx * 7
	var s := series()
	var specs: Array[Dictionary] = []
	for ti in teams.size():
		var t: Dictionary = teams[ti]
		var qn := 0.5 + (clampf(float(t["base"]), 0.0, 1.0) - 0.5) * 0.55      # compressed: closer racing than the raw car ladder
		var dev: Dictionary = t["dev"]
		var mine := ti == player_team
		for seat in 2:
			var d: Dictionary = t["drivers"][seat]
			if d.is_empty():
				continue
			var skill := float(d["skill"])
			var sg := setup_gain(seat) if mine else 0.0
			specs.append({"name": d["name"], "color": Color(String(t["color"])), "is_player": mine and seat == _lead_seat(), "team": t["name"],
				"tp": mine, "ai_controlled": mine, "ai_skill": (0.86 + 0.12 * skill) * (0.985 + 0.03 * motivation_of(d) / 100.0) if mine else 0.86 + 0.12 * skill,
				"motivation": motivation_of(d), "morale": morale_of(d), "chem": chemistry(t),
				"reliability": reliability(t), "ego": float(d["ego"]), "teamwork": float(d["team"]), "pit_mult": ResearchTree.pit_mult(t["research"]), "wear_mult": ResearchTree.wear_mult(t["research"]),
				"power": float(s["power"]) * (0.92 + 0.16 * qn) * (1.0 + DEV_STEP * int(dev["engine"])),
				"grip": float(s["grip"]) * (0.97 + 0.06 * qn) * (1.0 + DEV_STEP * int(dev["chassis"])) * (1.0 + sg),
				"downforce": float(s["downforce"]) * (0.95 + 0.10 * qn) * (1.0 + DEV_STEP * int(dev["aero"])),
				"pace": strength(t) * 100.0 + (skill - avg_skill(t)) * 40.0 + r.randf_range(-4.0, 4.0)})
			var sp := _strategy_for(seat) if mine else []
			if not sp.is_empty():
				specs[specs.size() - 1]["plan"] = sp[0]
				specs[specs.size() - 1]["auto_strategy"] = sp[1]
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pace"] > b["pace"])
	if not quali_grid.is_empty():
		specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return quali_grid.find(a["name"]) < quali_grid.find(b["name"]))
	return specs


func race_config(level := 0) -> Dictionary:
	var c := circuit_for_round()
	var laps := Circuits.laps_for(c, 5, level)
	return {"mode": "manager", "grid": grid_specs(), "laps": laps, "weather": weather_for_round(), "weather_changes": weather_changes_for_round(),
		"circuit": c, "venue": venue(), "team": team()["name"], "goals": weekend_goals(laps)}


## Quick result without driving the race: the same strengths plus luck. Order = [{name, finished}].
func sim_race() -> Array[Dictionary]:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v + season * 211 + round_idx * 17 + 5
	var scored: Array[Dictionary] = []
	for t in teams:
		for di in (t["drivers"] as Array).size():
			var d: Dictionary = t["drivers"][di]
			if d.is_empty():
				continue
			var sev := clampf((50.0 - chemistry(t)) / 50.0, 0.0, 1.0)
			var perf := car_rating(t) * CAR_W + float(d["skill"]) * SKILL_W + r.randfn(0.0, 0.10) - 0.04 * sev + (motivation_of(d) - 50.0) / 50.0 * 0.01
			if is_mine(t):
				perf += setup_gain(di) * 1.2
			scored.append({"name": d["name"], "finished": r.randf() > 0.045 * reliability(t) + 0.10 * sev, "perf": perf})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["finished"] != b["finished"]:
			return a["finished"]
		return a["perf"] > b["perf"])
	return scored


# ---------------------------------------------------------------- recording a race

func running_cost_per_race() -> int:
	var wages := 0
	for d in team()["drivers"]:
		if not d.is_empty():
			wages += int(d["wage"])
	for role in DRIVER_ROLES:
		if staff.has(role):
			wages += int(staff[role]["salary"])
	var overhead := float(econ(series_idx)["sponsor"]) * 0.7 * rounds_total()
	return int((wages + overhead) / float(rounds_total())) + academy.size() * academy_stipend() + facility_upkeep()


func sponsor_income() -> int:
	return int(float(econ(series_idx)["sponsor"]) * (0.75 + reputation / 200.0 + (board - 50.0) / 400.0))


## order = [{name, finished}] best first. Awards points, pays the bills, moves the board and advances the calendar.
func record_race(order: Array[Dictionary], extra := {}) -> Dictionary:
	var race_team := {}
	var mine_pos: Array = []
	var mine_pts := 0
	for i in order.size():
		var o: Dictionary = order[i]
		var ti := team_of_driver(String(o["name"]))
		if ti < 0:
			continue
		if o["finished"] and i < SeriesData.POINTS.size():
			var p: int = SeriesData.POINTS[i]
			driver_pts[o["name"]] = int(driver_pts.get(o["name"], 0)) + p
			team_pts[teams[ti]["name"]] = int(team_pts.get(teams[ti]["name"], 0)) + p
			race_team[ti] = int(race_team.get(ti, 0)) + p
		if ti == player_team:
			mine_pos.append(i + 1 if o["finished"] else 0)
			if o["finished"] and i < SeriesData.POINTS.size():
				mine_pts += SeriesData.POINTS[i]
	# Where did we rank among teams in this race, against where our strength says we should?
	var better := 0
	for ti in race_team:
		if ti != player_team and int(race_team[ti]) > mine_pts:
			better += 1
	var race_rank := better + 1
	var expected := strength_rank(player_team)
	var income := sponsor_income() + sponsor_income_per_race() + mine_pts * int(econ(series_idx)["prize_pt"])
	var cost := running_cost_per_race()
	money += income - cost
	var delta := clampf((expected - race_rank) * 2.2, -6.0, 6.0)
	if money < 0:
		delta -= 3.0
	board = clampf(board + delta, 0.0, 100.0)
	var res := {"season": season, "round": round_idx + 1, "circuit": circuit_for_round(), "venue": venue(), "pos": mine_pos,
		"points": mine_pts, "team_rank": race_rank, "expected": expected, "income": income, "cost": cost, "board": delta}
	race_log.append(res)
	var podium := false
	for i in mini(3, order.size()):
		if order[i]["finished"] and team_of_driver(String(order[i]["name"])) == player_team:
			podium = true
			if i == 0:
				season_stats["wins"] = int(season_stats["wins"]) + 1
	if podium:
		season_stats["podiums"] = int(season_stats["podiums"]) + 1
	var refused := int(extra.get("orders_refused", 0))
	if refused > 0:
		team()["tension"] = int(team().get("tension", 0)) + refused
		news.append("%d team order(s) ignored: tension in the garage." % refused)
	var obeyed := int(extra.get("orders_obeyed", 0))
	if obeyed > 0:
		board = clampf(board + 0.5 * obeyed, 0.0, 100.0)
	for x in extra.get("pit_times", []):
		season_stats["pit_sum"] = float(season_stats.get("pit_sum", 0.0)) + float(x)
		season_stats["pit_n"] = int(season_stats.get("pit_n", 0)) + 1
	var goals: Dictionary = extra.get("goals", {})
	if goals.is_empty() and weekend.get("set", false):
		goals = goals_from_order(order)
	res["goals"] = apply_goal_results(goals, order)
	_apply_race_prep(extra, res)
	talks = {}
	weekend = {}
	res["orders"] = int(extra.get("orders_given", 0))
	res["obeyed"] = obeyed
	res["refused"] = refused
	res["failures"] = int(extra.get("failures", 0))
	quali_grid = []
	quali_result = []
	_advance_research()
	_rival_upgrades()
	_poach_check()
	_advance_scouting()
	round_idx += 1
	_gen_driver_requests()
	if round_idx >= rounds_total():
		_end_season()
	return res


# ---------------------------------------------------------------- qualifying

## Run qualifying for the round. `plans` = the run plan (0 safe, 1 balanced, 2 push) for each of your two seats.
## Fills quali_grid and quali_result (fastest first). Rivals choose their own approach.
func run_qualifying(plans: Array) -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v + season * 313 + round_idx * 29 + 3
	var wet := 1.8 if weather_for_round() >= 2 else 1.0
	var rows: Array = []
	for ti in teams.size():
		var t: Dictionary = teams[ti]
		for seat in 2:
			var d: Dictionary = t["drivers"][seat]
			if d.is_empty():
				continue
			var plan := int(plans[seat]) if ti == player_team else (1 if r.randf() < 0.6 else (0 if r.randf() < 0.6 else 2))
			var perf := car_rating(t) * CAR_W + float(d["skill"]) * SKILL_W + QUALI_BONUS[plan] + r.randfn(0.0, QUALI_NOISE[plan] * wet)
			if ti == player_team:
				perf += setup_gain(seat) * 1.5
			var note := ""
			if r.randf() < QUALI_MISTAKE[plan] * wet:
				perf -= 0.12
				note = "mistake"
			rows.append({"name": d["name"], "team": t["name"], "color": t["color"], "time": 88.0 - perf * 6.0, "mine": ti == player_team, "plan": plan, "note": note})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])
	quali_grid = rows.map(func(x: Dictionary) -> String: return x["name"])
	quali_result = rows
	return rows


# ---------------------------------------------------------------- sponsors

const SPONSOR_NAMES: Array[String] = ["Helix Energy", "Northwind Bank", "Kestrel Watches", "Orbit Telecom", "Volta Drinks", "Atlas Logistics", "Zephyr Airlines", "Quanta Systems"]


func sponsor_slots() -> int:
	return 2 + (1 if reputation >= 50.0 else 0)


func _expected_points() -> float:
	return 38.0 * pow(0.6, float(strength_rank(player_team) - 1)) * float(rounds_total())


func _gen_sponsor_offers() -> void:
	sponsor_offers.clear()
	var r := _rng(21)
	var names := SPONSOR_NAMES.duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var tmp: String = names[i]
		names[i] = names[j]
		names[j] = tmp
	var rank := strength_rank(player_team)
	var base := float(sponsor_income())
	var kinds := ["points", "podium", "rank", "beat"]
	for i in 4:
		var kind: String = kinds[i]
		var diff := r.randi_range(0, 2)                  # 0 comfortable, 1 fair, 2 ambitious
		var mult: float = [0.8, 1.0, 1.4][diff]
		var gm: float = [1.05, 1.5, 2.0][diff]            # how far above the expected result the goal sits
		var deal := {"name": names[i], "kind": kind, "diff": diff, "pay": int(base * 0.11 * mult / 1000.0) * 1000,
			"bonus": int(base * rounds_total() * 0.2 * mult / 1000.0) * 1000, "penalty": 3.0 + 2.0 * diff}
		match kind:
			"points":
				deal["goal"] = int(_expected_points() * gm)
				deal["text"] = "Score %d team points" % int(deal["goal"])
			"podium":
				deal["goal"] = maxi(1, int(round(float(rounds_total()) * 0.5 * pow(0.8, float(rank - 1)) * gm)))
				deal["text"] = "Reach the podium in %d races" % int(deal["goal"])
			"rank":
				deal["goal"] = clampi(rank - diff, 1, teams.size())
				deal["text"] = "Finish the constructors' table in P%d or better" % int(deal["goal"])
			_:
				var ri := clampi(strength_rank(player_team) - 1 - (1 if diff == 2 else 0), 1, teams.size()) - 1
				var order: Array[int] = []
				for k in teams.size():
					order.append(k)
				order.sort_custom(func(a: int, b: int) -> bool: return strength(teams[a]) > strength(teams[b]))
				var rival: int = order[clampi(ri, 0, teams.size() - 1)]
				if rival == player_team:
					rival = order[mini(ri + 1, teams.size() - 1)]
				deal["rival"] = teams[rival]["name"]
				deal["goal"] = 1
				deal["text"] = "Finish ahead of %s" % deal["rival"]
		sponsor_offers.append(deal)


func sponsor_value(deal: Dictionary) -> int:
	match String(deal["kind"]):
		"points":
			return int(team_pts.get(team()["name"], 0))
		"podium":
			return int(season_stats["podiums"])
		"rank":
			return player_rank()
	return 1 if int(team_pts.get(team()["name"], 0)) > int(team_pts.get(String(deal.get("rival", "")), 0)) else 0


func sponsor_met(deal: Dictionary) -> bool:
	var v := sponsor_value(deal)
	return v <= int(deal["goal"]) if deal["kind"] == "rank" else v >= int(deal["goal"])


func sign_sponsor(i: int) -> String:
	if i < 0 or i >= sponsor_offers.size():
		return "Invalid deal."
	if sponsors.size() >= sponsor_slots():
		return "All %d sponsor slots are used." % sponsor_slots()
	var deal: Dictionary = sponsor_offers[i]
	sponsor_offers.remove_at(i)
	sponsors.append(deal)
	money += int(deal["pay"]) * 2                         # a signing payment
	news.append("Signed %s: %s." % [deal["name"], deal["text"]])
	return ""


func sponsor_income_per_race() -> int:
	var s := 0
	for d in sponsors:
		s += int(d["pay"])
	return s


func _settle_sponsors() -> void:
	for d in sponsors:
		sponsor_log.append({"diff": int(d["diff"]), "kind": d["kind"], "met": sponsor_met(d)})
		if sponsor_met(d):
			money += int(d["bonus"])
			reputation = clampf(reputation + 1.0, 0.0, 100.0)
			news.append("%s paid a $%s bonus: %s." % [d["name"], fmt(int(d["bonus"])), d["text"]])
		else:
			money -= int(d["bonus"]) / 3
			board = clampf(board - float(d["penalty"]), 0.0, 100.0)
			news.append("%s is unhappy: goal missed (%s). Clawback $%s." % [d["name"], d["text"], fmt(int(d["bonus"]) / 3)])
	sponsors.clear()


# ---------------------------------------------------------------- tables

func driver_table() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for t in teams:
		for d in t["drivers"]:
			if not d.is_empty():
				rows.append({"name": d["name"], "color": t["color"], "points": int(driver_pts.get(d["name"], 0)), "is_player": t["name"] == team()["name"], "team": t["name"]})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["points"] > b["points"])
	return rows


func team_table() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for t in teams:
		rows.append({"name": t["name"], "color": t["color"], "points": int(team_pts.get(t["name"], 0)), "is_player": t["name"] == team()["name"]})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["points"] > b["points"])
	return rows


func player_rank() -> int:
	var tt := team_table()
	for i in tt.size():
		if tt[i]["is_player"]:
			return i + 1
	return tt.size()


# ---------------------------------------------------------------- development

func engineer_quality() -> float:
	return Staff.quality(staff["engineer"]) if staff.has("engineer") else 0.0


func research_cost(id: String) -> int:
	return ResearchTree.cost(id, int(econ(series_idx)["upgrade"]), team()["research"], engineer_quality())


func research_slots_free() -> int:
	var r: Dictionary = team()["research"]
	return ResearchTree.slots(r) - r["active"].size()


## "" when started, otherwise the reason it can't be.
func start_research(id: String) -> String:
	var r: Dictionary = team()["research"]
	var st := ResearchTree.state(r, id)
	if st == "done":
		return "Already researched."
	if st == "active":
		return "Already in progress."
	if st == "locked":
		return "Needs: %s." % ", ".join(ResearchTree.missing(r, id))
	if research_slots_free() <= 0:
		return "Every research slot is busy."
	var c := research_cost(id)
	if money < c:
		return "You can't afford $%s." % fmt(c)
	if c > cap_left():
		return "That would break the budget cap ($%s left of $%s this season)." % [fmt(maxi(cap_left(), 0)), fmt(budget_cap())]
	money -= c
	season_spend += c
	r["active"].append({"id": id, "left": ResearchTree.rounds(id)})
	return ""


# ---- the development race: rivals upgrade during the season; you split effort between this car and next year's,
# within a budget cap; wind-tunnel time is handed out in reverse order of last year's championship.

const NEXT_YEAR_STEPS: Array[float] = [0.0, 0.25, 0.5, 0.75]

var next_year_share := 0.0          # share of the development effort going into next year's car
var next_year_bank := 0.0           # research nodes banked for next season
var season_spend := 0               # development money spent this season (counts against the cap)
var last_rank := 3                  # last season's constructors' position (sets wind-tunnel time)
var poach_offer := {}               # {role, team, salary, expires}: a rival wants one of your staff
var upgrade_log: Array = []         # this season's rival upgrades


func budget_cap() -> int:
	return int(float(econ(series_idx)["upgrade"]) * 2.4)


func cap_left() -> int:
	return budget_cap() - season_spend


## Wind-tunnel and CFD time: last year's champions get the least, the backmarkers the most.
func wind_factor() -> float:
	return 0.85 + 0.06 * float(clampi(last_rank, 1, teams.size()) - 1)


func set_next_year_share(i: int) -> void:
	next_year_share = NEXT_YEAR_STEPS[clampi(i, 0, NEXT_YEAR_STEPS.size() - 1)]


## Rival teams bring upgrades between races (the better-funded ones more often).
func _rival_upgrades() -> void:
	var r := _rng(97 + round_idx * 29)
	for i in teams.size():
		if i == player_team:
			continue
		var t: Dictionary = teams[i]
		var chance := 0.18 + 0.15 * float(t["base"]) + (0.08 if round_idx >= rounds_total() / 2 else 0.0)
		if r.randf() < chance:
			var before := dev_levels(t)
			if ResearchTree.grow(t["research"], 1, r) > 0:
				sync_dev(t)
				if dev_levels(t) > before:
					var line := "%s bring an upgrade for the next race (car rating now %d)." % [t["name"], int(car_rating(t) * 100.0)]
					upgrade_log.append(line)
					news.append(line)
	# Effort you put into next year's car is banked as future research.
	next_year_bank += next_year_share * (0.35 + 0.35 * engineer_quality())


## Staff poaching: rivals try to lure your best people away; you can match their offer or let them go.
func _poach_check() -> void:
	if not poach_offer.is_empty():
		poach_offer["expires"] = int(poach_offer["expires"]) - 1
		if int(poach_offer["expires"]) <= 0:
			var role := String(poach_offer["role"])
			if staff.has(role):
				news.append("%s left for %s: you didn't match their offer." % [staff[role]["name"], poach_offer["team"]])
				staff.erase(role)
			poach_offer = {}
		return
	var r := _rng(131 + round_idx * 17)
	for role in DRIVER_ROLES:
		if not staff.has(role):
			continue
		var q := Staff.quality(staff[role])
		if q > 0.45 and r.randf() < 0.06 + 0.12 * q:
			var rival: Dictionary = teams[(player_team + 1 + r.randi() % (teams.size() - 1)) % teams.size()]
			poach_offer = {"role": role, "team": rival["name"], "salary": int(float(staff[role]["salary"]) * r.randf_range(1.3, 1.6) / 1000.0) * 1000, "expires": 2}
			news.append("%s want your %s, %s, and offer $%s a year." % [rival["name"], Staff.ROLE_TITLES[role].to_lower(), staff[role]["name"], fmt(int(poach_offer["salary"]))])
			return


func answer_poach(match_offer: bool) -> String:
	if poach_offer.is_empty():
		return ""
	var role := String(poach_offer["role"])
	var who: String = staff.get(role, {}).get("name", "They")
	if match_offer:
		staff[role]["salary"] = int(poach_offer["salary"])
		poach_offer = {}
		return "%s stays on $%s a year." % [who, fmt(int(staff[role]["salary"]))]
	staff.erase(role)
	news.append("%s leaves for %s." % [who, poach_offer["team"]])
	poach_offer = {}
	return "%s leaves. You'll need a replacement." % who


## Rival teams' staff you could poach: better than the market, at a premium plus compensation to their team.
func rival_staff(role: String) -> Array:
	var r := _rng(151 + season * 7 + DRIVER_ROLES.find(role) * 3)
	var out: Array = []
	for k in 2:
		var t: Dictionary = teams[(player_team + 1 + k * 2) % teams.size()]
		var exp := r.randi_range(62, 92)
		var judg := r.randi_range(60, 92)
		var base := int(17000.0 * float(exp + judg) / 167.0 * float(econ(series_idx)["sponsor"]) / 250000.0 / 100.0) * 100   # the staff market's scale
		out.append({"name": "%s %s" % [Staff.FIRST[r.randi() % Staff.FIRST.size()], Staff.LAST[r.randi() % Staff.LAST.size()]], "exp": exp, "judg": judg,
			"salary": int(base * 1.4), "fee": int(base * 0.8), "team": t["name"], "role": role})
	return out


func poach_staff(cand: Dictionary) -> String:
	var fee := int(cand["fee"])
	if money < fee:
		return "You need $%s for the compensation." % fmt(fee)
	money -= fee
	staff[String(cand["role"])] = {"role": cand["role"], "name": cand["name"], "exp": cand["exp"], "judg": cand["judg"], "salary": cand["salary"]}
	news.append("You poached %s from %s." % [cand["name"], cand["team"]])
	return ""


## Called after every race: active projects move one race closer to done.
func _advance_research() -> void:
	var r: Dictionary = team()["research"]
	var still: Array = []
	var step := wind_factor() * (1.0 - next_year_share * 0.6)          # effort on next year's car slows this year's projects
	for a in r["active"]:
		a["left"] = float(a["left"]) - step
		if float(a["left"]) <= 0.0:
			r["done"].append(a["id"])
			news.append("Research complete: %s." % ResearchTree.node(a["id"])["name"])
		else:
			still.append(a)
	r["active"] = still
	sync_dev(team())


func hire(role: String, member: Dictionary) -> bool:
	if not role in DRIVER_ROLES:
		return false
	staff[role] = member.duplicate()
	return true


func release_staff(role: String) -> void:
	staff.erase(role)


# ---------------------------------------------------------------- drivers

func signing_fee(d: Dictionary) -> int:
	return int(d["wage"]) / 2


func buyout_cost(d: Dictionary) -> int:
	return int(int(d["wage"]) * 0.5 * int(d["years"]))


## How much weight your standing carries with a driver: reputation, the board's trust and how good the team is.
func negotiation_leverage() -> float:
	var rank_bonus := (float(teams.size() - strength_rank(player_team)) / maxf(float(teams.size() - 1), 1.0)) * 0.3
	return clampf(reputation / 100.0 * 0.45 + (board - 50.0) / 100.0 * 0.25 + rank_bonus + 0.1, 0.0, 1.0)


## The least a driver will accept per year for `years` seasons: below their asking wage by your leverage, up with their ego,
## down a little for a longer (more secure) deal.
func driver_floor(d: Dictionary, years: int) -> int:
	var f := float(d["wage"]) * (0.92 - 0.25 * negotiation_leverage()) * (1.0 + (float(d.get("ego", 50)) - 50.0) / 1000.0) * (1.02 - 0.03 * years)
	return mini(int(f / 1000.0) * 1000, int(d["wage"]))


## Probability that the driver accepts `offer` per year. Shown live on the negotiation screen; negotiate_driver rolls against it.
func signing_chance(d: Dictionary, offer: int, years: int) -> float:
	var wage := float(d["wage"])
	if float(offer) >= wage:
		return 1.0
	var floor_w := float(driver_floor(d, years))
	if float(offer) >= floor_w:
		return clampf(1.0 - 0.45 * (wage - float(offer)) / maxf(wage - floor_w, 1.0), 0.55, 1.0)
	return clampf(0.55 - (floor_w - float(offer)) / floor_w * 5.0, 0.0, 0.55)


## Returns {status: accepted|counter|rejected|withdrawn, wage, years, chance, message}. A second failed attempt and the driver walks away.
func negotiate_driver(pool_idx: int, offer: int, years: int, roll := -1.0) -> Dictionary:
	var d: Dictionary = pool[pool_idx]
	var chance := signing_chance(d, offer, years)
	if offer >= int(d["wage"]):
		return {"status": "accepted", "wage": int(d["wage"]), "years": years, "chance": 1.0, "message": "Deal. I'm happy to sign."}
	if roll < 0.0:
		roll = randf()
	if roll <= chance:
		return {"status": "accepted", "wage": offer, "years": years, "chance": chance, "message": "It's less than I wanted, but I believe in this team."}
	if chance > 0.0 and roll <= chance + 0.3:
		var counter := maxi(int((offer + int(d["wage"])) / 2000.0) * 1000, driver_floor(d, years))
		return {"status": "counter", "wage": mini(counter, int(d["wage"])), "years": years, "chance": chance,
			"message": "I can meet you at $%s a year." % fmt(mini(counter, int(d["wage"])))}
	d["_fails"] = int(d.get("_fails", 0)) + 1
	if int(d["_fails"]) >= 2:
		return {"status": "withdrawn", "wage": 0, "years": 0, "chance": chance, "message": "We're too far apart. I'll look elsewhere."}
	return {"status": "rejected", "wage": 0, "years": years, "chance": chance, "message": "That's an insult. One more offer, and I walk."}


## Sign a free agent into a seat (0/1) at the agreed wage and length (default: their asking terms). The driver already there
## leaves (and is paid off if still under contract).
func sign_driver(pool_idx: int, seat: int, wage := -1, years := -1) -> String:
	if pool_idx < 0 or pool_idx >= pool.size() or seat < 0 or seat > 1:
		return "Invalid choice."
	var d: Dictionary = pool[pool_idx]
	var old: Dictionary = team()["drivers"][seat]
	var agreed := int(d["wage"]) if wage < 0 else wage
	var cost := agreed / 2 + (buyout_cost(old) if not old.is_empty() else 0)
	if money < cost:
		return "You can't afford $%s." % fmt(cost)
	money -= cost
	pool.remove_at(pool_idx)
	d["wage"] = agreed
	if years > 0:
		d["years"] = years
	d.erase("_fails")
	team()["drivers"][seat] = d
	driver_pts[d["name"]] = int(driver_pts.get(d["name"], 0))
	if not old.is_empty():
		old["years"] = 1
		pool.append(old)
	news.append("Signed %s for %s per year." % [d["name"], "$" + fmt(agreed)])
	return ""


## Dismiss the driver in `seat`: you pay the buy-out of what is left on the contract and the seat stays vacant until you sign someone.
func fire_driver(seat: int) -> String:
	if seat < 0 or seat > 1:
		return "Invalid seat."
	var d: Dictionary = team()["drivers"][seat]
	if d.is_empty():
		return "That seat is already empty."
	var cost := buyout_cost(d)
	if money < cost:
		return "You can't afford the $%s buy-out." % fmt(cost)
	money -= cost
	d["years"] = 1
	d["morale"] = 40.0
	pool.append(d)
	team()["drivers"][seat] = {}
	var other: Dictionary = team()["drivers"][1 - seat]
	if not other.is_empty():
		other["morale"] = morale_of(other) - 4.0              # the garage notices
	reputation = maxf(reputation - 0.5, 0.0)
	news.append("%s has been dismissed (buy-out $%s). The seat is open." % [d["name"], fmt(cost)])
	return ""


func extend_driver(seat: int) -> String:
	var d: Dictionary = team()["drivers"][seat]
	if d.is_empty():
		return "No driver in that seat."
	var cost := int(d["wage"]) / 4
	if morale_of(d) < 30.0:
		return "%s is unhappy and will not talk about a new contract until things improve." % d["name"]
	if money < cost:
		return "You can't afford $%s." % fmt(cost)
	money -= cost
	d["years"] = int(d["years"]) + 2
	return ""


# ---------------------------------------------------------------- season end

func _end_season() -> void:
	last_season_goals = evaluate_season_targets()
	_settle_sponsors()
	for t in teams:
		t["tension"] = int(int(t.get("tension", 0)) / 2)
	var rank := player_rank()
	var tt := team_table()
	var dt := driver_table()
	var gap := rank - objective
	var verdict := "Target met"
	var dboard := 0.0
	board += (60.0 - board) * 0.25                      # trust fades back towards neutral
	if gap <= 0:
		dboard = 10.0 + 4.0 * float(-gap)
	elif gap == 1:
		verdict = "Just missed the target"
		dboard = -9.0
	else:
		verdict = "Target missed"
		dboard = -16.0 - 8.0 * float(gap - 1)
	board = clampf(board + dboard, 0.0, 100.0)
	var bonus := int(float(econ(series_idx)["sponsor"]) * rounds_total() * maxf(0.7 - 0.18 * (rank - 1), 0.0))
	money += bonus
	reputation = clampf(reputation + (6.0 - 2.0 * (rank - 1)) + (4.0 if rank == 1 else 0.0), 0.0, 100.0)
	history.append({"season": season, "series": int(series_idx), "team": team()["name"], "rank": rank, "points": int(team_pts.get(team()["name"], 0)),
		"objective": objective, "verdict": verdict, "champion": tt[0]["name"], "driver_champion": dt[0]["name"], "bonus": bonus, "board": board})
	news.append("Season %d: %s finished P%d (target P%d). %s." % [season, team()["name"], rank, objective, verdict])
	for t in teams:
		var key := "%s|%s" % [t["drivers"][0].get("name", ""), t["drivers"][1].get("name", "")]
		t["together"] = int(t.get("together", 0)) + 1 if t.get("pair", "") == key else 0
		t["pair"] = key
	_age_drivers()
	_season_academy()
	_develop_rivals()
	# The development race carries over: next year's car gets the banked work; the cap and wind-tunnel time reset.
	last_rank = player_rank()
	season_spend = 0
	upgrade_log.clear()
	var banked := int(floor(next_year_bank))
	if banked > 0:
		var added := ResearchTree.grow(team()["research"], banked, _rng(171))
		sync_dev(team())
		news.append("Next year's car: the work you banked becomes %d research node(s)." % added)
	next_year_bank = 0.0
	phase = "season_end"
	sacked = board <= SACK_AT
	offers.clear()
	if sacked:
		reputation = maxf(reputation - 8.0, 0.0)
		_make_offers_after_sack()
		phase = "offers"
	elif series_idx < 2 and rank <= 2 and board >= 55.0:
		_make_promotion_offers()


func _age_drivers() -> void:
	var coach_q := Staff.quality(staff["coach"]) if staff.has("coach") else 0.0
	var all: Array = []
	for t in teams:
		for d in t["drivers"]:
			if not d.is_empty():
				all.append([d, t["name"] == team()["name"]])
	for d in pool:
		all.append([d, false])
	var r := _rng(9)
	for pair in all:
		var d: Dictionary = pair[0]
		d["age"] = int(d["age"]) + 1
		var grow := 1.0 + ((0.9 * coach_q + ResearchTree.growth_bonus(team()["research"])) if pair[1] else 0.0)
		if pair[1]:
			grow *= 0.6 + 0.8 * motivation_of(d) / 100.0               # a motivated driver develops faster
		if int(d["age"]) < 29:
			d["skill"] = minf(float(d["skill"]) + (float(d["pot"]) - float(d["skill"])) * 0.3 * grow + r.randf_range(-0.01, 0.015), 0.98)
		elif int(d["age"]) >= 33:
			d["skill"] = maxf(float(d["skill"]) - r.randf_range(0.01, 0.03), 0.35)
		d["wage"] = driver_wage(float(d["skill"]), series_idx)
		d["years"] = maxi(int(d["years"]) - 1, 0)


func _develop_rivals() -> void:
	var r := _rng(11)
	for i in teams.size():
		var t: Dictionary = teams[i]
		t["base"] = clampf(float(t["base"]) + (0.5 - float(t["base"])) * 0.3 + r.randf_range(-0.09, 0.09), 0.0, 1.0)
		if i == player_team:
			continue
		var gains := r.randi_range(0, 1) + (1 if float(t["base"]) < 0.4 else 0)       # trailing teams catch up faster (they also upgrade during the season)
		ResearchTree.grow(t["research"], gains, r)
		sync_dev(t)
		# AI teams quietly renew their drivers.
		for d in t["drivers"]:
			if not d.is_empty() and int(d["years"]) <= 0:
				d["years"] = r.randi_range(1, 3)


func _make_promotion_offers() -> void:
	var up := series_idx + 1
	for i in [4, 3]:
		offers.append({"series": up, "team_idx": i, "name": SeriesData.TEAMS[up][i][0], "color": SeriesData.TEAMS[up][i][1],
			"reason": "Promotion: a Formula 1 team wants the principal who just finished P%d in Formula 2." % player_rank()})
	phase = "season_end"


func _make_offers_after_sack() -> void:
	news.append("The board has dismissed you.")
	var order: Array[int] = []
	for i in teams.size():
		if i != player_team:
			order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return strength(teams[a]) < strength(teams[b]))
	for i in order.slice(0, 2):
		offers.append({"series": series_idx, "team_idx": i, "name": teams[i]["name"], "color": teams[i]["color"],
			"reason": "A rebuilding job: %s are near the bottom and need someone with experience." % teams[i]["name"]})


## Move to the next season at the same team. Drivers whose contracts ran out become free agents and the seat is empty.
func start_next_season() -> void:
	season += 1
	_vacate_expired()
	_refresh_pool()
	_new_season_setup()


func _refresh_pool() -> void:
	var r := _rng(15)
	var taken: Array = []
	for t in teams:
		for d in t["drivers"]:
			if not d.is_empty():
				taken.append(d["name"])
	var names := _free_names(taken)
	while pool.size() > 6:
		pool.pop_front()
	while pool.size() < 6 and not names.is_empty():
		var d := _gen_driver(r, names.pop_back(), r.randf())
		d["years"] = 2
		pool.append(d)


func take_offer(o: Dictionary) -> void:
	var keep: Array = []
	for d in team()["drivers"]:
		if not d.is_empty() and int(d["years"]) > 0:
			keep.append(d)
	var new_series := int(o["series"])
	var idx := int(o["team_idx"])
	if new_series == series_idx:
		var mine: Array = team()["drivers"]
		teams[player_team]["drivers"] = teams[idx]["drivers"]
		teams[idx]["drivers"] = mine
		player_team = idx
	else:
		series_idx = new_series
		player_team = idx
		money += int(float(econ(series_idx)["start"]) * 0.4)
		_build_league(keep)
	board = 58.0
	sacked = false
	offers.clear()
	news.append("You are the new team principal of %s." % team()["name"])
	season += 1
	_vacate_expired()
	_refresh_pool()
	_new_season_setup()


func _vacate_expired() -> void:
	for seat in 2:
		var d: Dictionary = team()["drivers"][seat]
		if not d.is_empty() and int(d["years"]) <= 0:
			pool.append(d)
			team()["drivers"][seat] = {}
			news.append("%s's contract expired - find a replacement." % d["name"])


func decline_offers() -> void:
	offers.clear()
	start_next_season()


# ---------------------------------------------------------------- misc

static func fmt(v: int) -> String:
	return Career.fmt_money(v)


func to_dict() -> Dictionary:
	return {"v": 1, "manager_name": manager_name, "season": season, "series_idx": series_idx, "round_idx": round_idx,
		"player_team": player_team, "money": money, "reputation": reputation, "board": board, "objective": objective,
		"teams": teams, "pool": pool, "staff": staff, "driver_pts": driver_pts, "team_pts": team_pts, "race_log": race_log,
		"history": history, "news": news, "phase": phase, "offers": offers, "sacked": sacked, "seed_v": seed_v,
		"quali_grid": quali_grid, "quali_result": quali_result, "sponsors": sponsors, "sponsor_offers": sponsor_offers, "season_stats": season_stats,
		"prospects": prospects, "watchlist": watchlist, "academy": academy, "season_targets": season_targets, "weekend": weekend, "talks": talks, "last_goals": last_goals, "last_season_goals": last_season_goals,
		"race_prep": race_prep, "driver_requests": driver_requests, "last_prep_report": last_prep_report,
		"academy_facility": academy_facility, "academy_prestige": academy_prestige, "academy_grads": academy_grads, "academy_log": academy_log,
		"next_year_share": next_year_share, "next_year_bank": next_year_bank, "season_spend": season_spend, "last_rank": last_rank, "poach_offer": poach_offer, "upgrade_log": upgrade_log}


static func from_dict(d: Dictionary) -> ManagerCareer:
	var m := ManagerCareer.new()
	m.manager_name = String(d.get("manager_name", "Principal"))
	m.season = int(d.get("season", 1))
	m.series_idx = int(d.get("series_idx", 1))
	m.round_idx = int(d.get("round_idx", 0))
	m.player_team = int(d.get("player_team", 0))
	m.money = int(d.get("money", 0))
	m.reputation = float(d.get("reputation", 20.0))
	m.board = float(d.get("board", 60.0))
	m.objective = int(d.get("objective", 3))
	m.teams.assign(d.get("teams", []))
	m.pool.assign(d.get("pool", []))
	m.staff = d.get("staff", {})
	m.driver_pts = d.get("driver_pts", {})
	m.team_pts = d.get("team_pts", {})
	m.race_log.assign(d.get("race_log", []))
	m.history.assign(d.get("history", []))
	m.news.assign(d.get("news", []))
	m.phase = String(d.get("phase", "hub"))
	m.offers.assign(d.get("offers", []))
	m.sacked = bool(d.get("sacked", false))
	m.seed_v = int(d.get("seed_v", 1))
	m.quali_grid = d.get("quali_grid", [])
	m.quali_result = d.get("quali_result", [])
	m.sponsors = d.get("sponsors", [])
	m.sponsor_offers = d.get("sponsor_offers", [])
	m.season_stats = d.get("season_stats", {"podiums": 0, "wins": 0})
	m.season_targets = d.get("season_targets", {})
	m.prospects.assign(d.get("prospects", []))
	m.watchlist = d.get("watchlist", [])
	m.academy.assign(d.get("academy", []))
	if m.prospects.is_empty():
		m._fill_prospects(8)
	m.weekend = d.get("weekend", {})
	m.talks = d.get("talks", {})
	m.last_goals = d.get("last_goals", [])
	m.last_season_goals = d.get("last_season_goals", [])
	m.race_prep = d.get("race_prep", {})
	m.driver_requests = d.get("driver_requests", [])
	m.last_prep_report = d.get("last_prep_report", [])
	m.academy_facility = int(d.get("academy_facility", 0))
	m.academy_prestige = float(d.get("academy_prestige", -1.0))
	m.academy_grads = d.get("academy_grads", [])
	m.academy_log = d.get("academy_log", [])
	m.next_year_share = float(d.get("next_year_share", 0.0))
	m.next_year_bank = float(d.get("next_year_bank", 0.0))
	m.season_spend = int(d.get("season_spend", 0))
	m.last_rank = int(d.get("last_rank", 3))
	m.poach_offer = d.get("poach_offer", {})
	m.upgrade_log = d.get("upgrade_log", [])
	if m.teams.is_empty() or m.player_team >= m.teams.size() or not m.staff.has("principal"):
		return null
	var mr := RandomNumberGenerator.new()
	mr.seed = m.seed_v
	for t in m.teams:
		if not t.has("research"):
			t["research"] = ResearchTree.initial(m.series_idx, float(t["base"]), mr)
		for dr in t["drivers"]:
			if not dr.is_empty() and not dr.has("ego"):
				dr["ego"] = mr.randi_range(20, 95)
				dr["team"] = mr.randi_range(20, 95)
		m.sync_dev(t)
	for dr in m.pool:
		if not dr.has("ego"):
			dr["ego"] = mr.randi_range(20, 95)
			dr["team"] = mr.randi_range(20, 95)
	return m


func save() -> void:
	var f := FileAccess.open(SaveSlots.path(SAVE_PATH), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(to_dict()))


static func has_save() -> bool:
	return FileAccess.file_exists(SaveSlots.path(SAVE_PATH))


static func load_saved() -> ManagerCareer:
	if not has_save():
		return null
	var f := FileAccess.open(SaveSlots.path(SAVE_PATH), FileAccess.READ)
	if f == null:
		return null
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return from_dict(parsed)


static func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveSlots.path(SAVE_PATH)))


# ---------------------------------------------------------------- morale, motivation, targets and talks

static func morale_of(d: Dictionary) -> float:
	return float(d.get("morale", 62.0))


static func motivation_of(d: Dictionary) -> float:
	return float(d.get("motivation", 55.0))


static func mood_label(v: float) -> String:
	if v >= 75.0:
		return "Buzzing"
	if v >= 55.0:
		return "Content"
	if v >= 35.0:
		return "Frustrated"
	return "Demoralised"


## Where this driver should realistically finish today: his rank by car and skill among every driver in the league.
func expected_pos(d: Dictionary) -> int:
	var mine := 0.0
	var rank := 1
	for t in teams:
		for o in t["drivers"]:
			if not o.is_empty() and o["name"] == d["name"]:
				mine = car_rating(t) * CAR_W + float(o["skill"]) * SKILL_W
	for t in teams:
		for o in t["drivers"]:
			if not o.is_empty() and o["name"] != d["name"] and car_rating(t) * CAR_W + float(o["skill"]) * SKILL_W > mine:
				rank += 1
	return rank


static func ambition_label(target: int, expected: int) -> String:
	var diff := expected - target
	if diff <= -2:
		return "Easy"
	if diff <= 0:
		return "Realistic"
	if diff <= 2:
		return "Stretch"
	return "Unrealistic"


func rival_candidates() -> Array[String]:
	var out: Array[String] = []
	for i in teams.size():
		if i != player_team:
			for d in teams[i]["drivers"]:
				if not d.is_empty():
					out.append(String(d["name"]))
	return out


func default_season_targets() -> Dictionary:
	var drv: Array = []
	for seat in 2:
		var d: Dictionary = team()["drivers"][seat]
		drv.append(expected_pos(d) if not d.is_empty() else 5)
	var pit := ResearchTree.pit_mult(team()["research"])
	return {"set": false, "driver": drv, "driver_rival": ["", ""], "constructors": objective, "points": int(_expected_points()),
		"podiums": maxi(1, int(round(float(rounds_total()) * 0.5 * pow(0.8, float(strength_rank(player_team) - 1))))),
		"pit_avg": snappedf(2.95 * pit + 0.1, 0.1)}


## Sensible targets for a driver: finish where the car and driver say, with a floor a few places lower.
func suggest_goal(seat: int, laps: int) -> Dictionary:
	var d: Dictionary = team()["drivers"][seat]
	var e := expected_pos(d) if not d.is_empty() else 5
	return {"quali": e, "finish": e, "p1_to": 0, "p1_pos": 0, "floor": mini(e + 3, teams.size() * 2), "rival": "", "expected": e}


func weekend_goals(laps: int) -> Dictionary:
	var out := {}
	if not weekend.get("set", false):
		return out
	for seat in 2:
		var d: Dictionary = team()["drivers"][seat]
		if d.is_empty() or seat >= weekend["seats"].size():
			continue
		var g: Dictionary = (weekend["seats"][seat] as Dictionary).duplicate()
		g["p1_to"] = mini(int(g.get("p1_to", 0)), maxi(laps - 1, 0))
		g["expected"] = expected_pos(d)
		out[d["name"]] = g
	return out


## Result items for the targets that can be judged from a finishing order alone (used when the race is simulated).
func goals_from_order(order: Array[Dictionary]) -> Dictionary:
	var res := {}
	var goals := weekend_goals(0)
	for nm in goals:
		var g: Dictionary = goals[nm]
		var pos := 0
		var rpos := 0
		var rfin := false
		for i in order.size():
			if order[i]["name"] == nm:
				pos = i + 1 if order[i]["finished"] else 0
			if order[i]["name"] == String(g.get("rival", "")):
				rpos = i + 1
				rfin = order[i]["finished"]
		var items: Array = []
		var qpos := quali_grid.find(nm) + 1
		if qpos > 0 and int(g.get("quali", 0)) > 0:
			items.append({"kind": "quali", "met": qpos <= int(g["quali"]), "text": "Qualify P%d or better (P%d)" % [g["quali"], qpos], "w": 1.0})
		items.append({"kind": "finish", "met": pos > 0 and pos <= int(g["finish"]), "text": "Finish P%d or better (%s)" % [g["finish"], ("P%d" % pos) if pos > 0 else "DNF"], "w": 2.0})
		if String(g.get("rival", "")) != "":
			items.append({"kind": "rival", "met": pos > 0 and (rpos == 0 or not rfin or pos < rpos), "text": "Beat %s" % g["rival"], "w": 1.0})
		res[nm] = items
	return res


func _driver_by_name(nm: String) -> Dictionary:
	for d in team()["drivers"]:
		if not d.is_empty() and d["name"] == nm:
			return d
	return {}


## Morale and motivation after a race. `goals` = {driver: [{kind, met, text, w}]} (from the race or goals_from_order).
## Missing targets hurts, and keeps hurting more the longer it goes on; low morale drags motivation down with it.
func apply_goal_results(goals: Dictionary, order: Array[Dictionary]) -> Array:
	var out: Array = []
	for seat in 2:
		var d: Dictionary = team()["drivers"][seat]
		if d.is_empty():
			continue
		var nm: String = d["name"]
		var items: Array = goals.get(nm, [])
		var m0 := morale_of(d)
		var delta := 0.0
		# Baseline: how the result compares with what the car and driver should deliver.
		var pos := 0
		for i in order.size():
			if order[i]["name"] == nm:
				pos = i + 1 if order[i]["finished"] else 0
		delta += clampf(float(expected_pos(d) - pos) * 0.8, -3.0, 3.0) if pos > 0 else -3.0
		if not items.is_empty():
			var score := 0.0
			var wsum := 0.0
			for it in items:
				var w: float = it["w"]
				wsum += w
				score += w if it["met"] else -w
				goal_stats["met" if it["met"] else "missed"] = int(goal_stats["met" if it["met"] else "missed"]) + 1
			var norm := score / maxf(wsum, 0.1)
			var streak := int(d.get("streak", 0))
			if norm < 0.0:
				streak += 1
				delta += 7.0 * norm * (1.0 + 0.25 * float(mini(streak - 1, 4)))
			else:
				streak = maxi(streak - 1, 0) if norm < 0.5 else 0
				delta += 7.0 * norm
			d["streak"] = streak
		delta += (60.0 - m0) * 0.04                                  # moods settle back over time
		d["morale"] = clampf(m0 + delta, 0.0, 100.0)
		var mot0 := motivation_of(d)
		var mot := mot0 + (morale_of(d) - 50.0) * 0.06 - (3.0 if morale_of(d) < 35.0 else 0.0)
		d["motivation"] = clampf(mot, 0.0, 100.0)
		out.append({"name": nm, "items": items, "morale": morale_of(d), "morale_delta": morale_of(d) - m0, "motivation": motivation_of(d)})
		if not items.is_empty() or absf(delta) > 0.5:
			news.append("%s: morale %s%.0f (%s)." % [nm, "+" if delta >= 0.0 else "", morale_of(d) - m0, mood_label(morale_of(d))])
	last_goals = out
	return out


## Judge the season targets at the end of the year. Returns [{text, met, value, w, kind}] and moves the board and the drivers.
func evaluate_season_targets() -> Array:
	var t := season_targets
	var out: Array = []
	if not t.get("set", false):
		return out
	var dt := driver_table()
	var dboard := 0.0
	for seat in 2:
		var d: Dictionary = team()["drivers"][seat]
		if d.is_empty():
			continue
		var pos := 1
		for i in dt.size():
			if dt[i]["name"] == d["name"]:
				pos = i + 1
		var target := int(t["driver"][seat])
		var amb := expected_pos(d) - target
		var met := pos <= target
		out.append({"kind": "driver", "text": "%s: top %d in the drivers' table (P%d)" % [d["name"], target, pos], "met": met, "amb": amb})
		d["morale"] = clampf(morale_of(d) + (6.0 if met else -8.0 * (1.0 + 0.2 * float(int(d.get("streak", 0))))), 0.0, 100.0)
		var rv := String(t["driver_rival"][seat])
		if rv != "":
			var rm := int(driver_pts.get(d["name"], 0)) > int(driver_pts.get(rv, 0))
			out.append({"kind": "rival", "text": "%s: finish the year ahead of %s" % [d["name"], rv], "met": rm, "amb": 0})
			d["morale"] = clampf(morale_of(d) + (3.0 if rm else -4.0), 0.0, 100.0)
	var rank := player_rank()
	var er := strength_rank(player_team)
	out.append({"kind": "team", "text": "Constructors' table: P%d or better (P%d)" % [t["constructors"], rank], "met": rank <= int(t["constructors"]), "amb": er - int(t["constructors"])})
	var pts := int(team_pts.get(team()["name"], 0))
	out.append({"kind": "points", "text": "Score at least %d points (%d)" % [t["points"], pts], "met": pts >= int(t["points"]), "amb": 0})
	var pods := int(season_stats["podiums"])
	out.append({"kind": "podiums", "text": "At least %d podium finishes (%d)" % [t["podiums"], pods], "met": pods >= int(t["podiums"]), "amb": 0})
	var pn := int(season_stats.get("pit_n", 0))
	var avg := float(season_stats.get("pit_sum", 0.0)) / maxf(float(pn), 1.0)
	out.append({"kind": "pit", "text": "Average pit stop under %.1f s (%s)" % [t["pit_avg"], ("%.2f s" % avg) if pn > 0 else "no stops"], "met": pn > 0 and avg <= float(t["pit_avg"]), "amb": 0})
	for o in out:
		var amb: int = o["amb"]
		dboard += (1.0 + 1.5 * clampf(float(amb), 0.0, 2.0)) if o["met"] else -(2.0 + maxf(0.0, -float(amb)) * 0.0)
	board = clampf(board + clampf(dboard, -10.0, 10.0), 0.0, 100.0)
	for o in out:
		goal_stats["met" if o["met"] else "missed"] = int(goal_stats["met" if o["met"] else "missed"]) + 1
	news.append("Season targets: %d of %d met." % [out.filter(func(x: Dictionary) -> bool: return x["met"]).size(), out.size()])
	return out


func talk_used(seat: int) -> bool:
	var d: Dictionary = team()["drivers"][seat]
	return d.is_empty() or talks.has(d["name"])


func talk_encourage(seat: int) -> Dictionary:
	var d: Dictionary = team()["drivers"][seat]
	if talk_used(seat):
		return {"ok": false, "message": "You have already spoken to %s this weekend." % d.get("name", "the seat")}
	var gain := (8.0 - float(d["ego"]) / 25.0) * clampf(1.15 - morale_of(d) / 100.0, 0.2, 1.0)      # praise counts for less the happier he already is
	d["morale"] = clampf(morale_of(d) + gain, 0.0, 100.0)
	d["motivation"] = clampf(motivation_of(d) + 2.0, 0.0, 100.0)
	talks[d["name"]] = true
	var line := "Thanks, that means a lot. I'll show it on track." if float(d["ego"]) < 60.0 else "Good to hear. I know what I can do."
	return {"ok": true, "message": "%s: %s" % [d["name"], line], "morale": gain}


func hard_talk_chance(seat: int) -> float:
	var d: Dictionary = team()["drivers"][seat]
	if d.is_empty():
		return 0.0
	return clampf(0.82 - float(d["ego"]) / 220.0 - maxf(0.0, 50.0 - morale_of(d)) / 110.0, 0.1, 0.9)


func talk_hard(seat: int, roll := -1.0) -> Dictionary:
	var d: Dictionary = team()["drivers"][seat]
	if talk_used(seat):
		return {"ok": false, "message": "You have already spoken to %s this weekend." % d.get("name", "the seat")}
	var chance := hard_talk_chance(seat)
	if roll < 0.0:
		roll = randf()
	talks[d["name"]] = true
	if roll <= chance:
		d["motivation"] = clampf(motivation_of(d) + 12.0, 0.0, 100.0)
		d["morale"] = clampf(morale_of(d) - 3.0, 0.0, 100.0)
		return {"ok": true, "landed": true, "chance": chance, "message": "%s: Understood. I'll give you everything this weekend." % d["name"]}
	d["motivation"] = clampf(motivation_of(d) - 4.0, 0.0, 100.0)
	d["morale"] = clampf(morale_of(d) - 9.0, 0.0, 100.0)
	return {"ok": true, "landed": false, "chance": chance, "message": "%s: Easy to say from the pit wall. I'm doing all I can." % d["name"]}


## What the driver says when asked: mood, the garage atmosphere, the weak spot of the car and a realistic goal.
func driver_feedback(seat: int) -> Array[String]:
	var d: Dictionary = team()["drivers"][seat]
	var out: Array[String] = []
	if d.is_empty():
		return out
	var m := morale_of(d)
	var mood := "I'm %s about the team right now." % mood_label(m).to_lower()
	if int(d.get("streak", 0)) >= 2:
		mood += " The targets we keep missing are getting to me."
	elif m >= 75.0:
		mood += " The results are going our way."
	out.append(mood)
	out.append("Motivation: %s (%d). %s" % ["high" if motivation_of(d) >= 65.0 else ("average" if motivation_of(d) >= 40.0 else "low"), int(motivation_of(d)),
		"I want to improve every week." if motivation_of(d) >= 65.0 else ("I'll do the job." if motivation_of(d) >= 40.0 else "Honestly, I'm going through the motions.")])
	var chem := chemistry(team())
	out.append("Working with %s is %s." % [team()["drivers"][1 - seat].get("name", "my teammate"), chem_label(chem).to_lower()])
	var best_gap := 0.0
	var weak := ""
	for br in ["engine", "aero", "chassis"]:
		var avg := 0.0
		for t in teams:
			avg += float(t["dev"][br])
		avg /= float(teams.size())
		var gap := avg - float(team()["dev"][br])
		if gap > best_gap:
			best_gap = gap
			weak = br
	if weak == "":
		out.append("The car feels well balanced against the others.")
	else:
		out.append({"engine": "We're slow on the straights: the power unit needs work.", "aero": "We lose time in the corners: the aero package needs work.",
			"chassis": "The car eats its tyres and lacks mechanical grip: the chassis needs work."}[weak])
	var e := expected_pos(d)
	out.append("Realistically I'm a P%d car this season. P%d would be a stretch." % [e, maxi(e - 1, 1)])
	return out


# ---------------------------------------------------------------- academy and scouting

var prospects: Array = []          # young drivers out there; their potential is only an estimate until scouted
var watchlist: Array = []          # names you have expressed interest in
var academy: Array = []            # drivers signed into your academy


func academy_slots() -> int:
	return 2 + (1 if reputation >= 50.0 else 0) + (1 if ResearchTree.is_done(team()["research"], "sim") else 0)


func scout_quality() -> float:
	return Staff.quality(staff["scout"]) if staff.has("scout") else 0.12


func academy_stipend() -> int:
	return int(float(econ(series_idx)["sponsor"]) * 0.025 / 100.0) * 100


func _all_names() -> Array:
	var out: Array = []
	for t in teams:
		for d in t["drivers"]:
			if not d.is_empty():
				out.append(d["name"])
	for d in pool:
		out.append(d["name"])
	for d in academy:
		out.append(d["name"])
	for d in prospects:
		out.append(d["name"])
	return out


func _fill_prospects(count: int) -> void:
	var r := _rng(61 + prospects.size() + season)
	while prospects.size() < count:
		prospects.append(Academy.gen_prospect(r, _all_names()))


func toggle_watch(name: String) -> void:
	if watchlist.has(name):
		watchlist.erase(name)
	else:
		watchlist.append(name)
		for p in prospects:
			if p["name"] == name:
				p["interest"] = minf(float(p["interest"]) + 6.0, 100.0)       # being noticed means something to a teenager


func _prospect(name: String) -> Dictionary:
	for p in prospects:
		if p["name"] == name:
			return p
	return {}


## Chance a prospect picks your academy over the others: how much they like you, your name, the academy's prestige, the board's trust,
## and the rivals after them.
func academy_signing_chance(p: Dictionary) -> float:
	return clampf(0.22 + float(p["interest"]) / 190.0 + reputation / 260.0 + (prestige() - 50.0) / 220.0 + (board - 50.0) / 600.0 - 0.10 * float(p["rivals"]) + (0.05 if watchlist.has(p["name"]) else 0.0), 0.08, 0.95)


# ---- academy prestige and the training facility
# Prestige (0..100) follows the facility, how your academy drivers do in their junior series, and the graduates racing
# in your cars. It makes prospects more likely to sign; the facility also speeds up their development.

const FACILITY_NAMES: Array[String] = ["Rented simulator room", "Simulator centre", "Training campus", "Performance centre", "World-class academy campus"]
const MAX_FACILITY := 4
const JUNIOR_LEVEL := {"Regional": 0.40, "F4": 0.50, "F3 Euro": 0.60}
const JUNIOR_NEXT := {"Regional": "F4", "F4": "F3 Euro", "F3 Euro": "F3 Euro"}

var academy_facility := 0
var academy_prestige := -1.0        # -1: not yet set (older saves), see prestige()
var academy_grads: Array = []       # names of drivers you promoted from the academy
var academy_log: Array = []         # latest junior-series results of your academy drivers


func prestige() -> float:
	if academy_prestige < 0.0:
		academy_prestige = _prestige_target()
	return academy_prestige


func facility_cost() -> int:
	return int(float(econ(series_idx)["upgrade"]) * (0.30 + 0.20 * academy_facility) / 1000.0) * 1000


func facility_upkeep() -> int:
	return int(float(econ(series_idx)["upgrade"]) * 0.006 * academy_facility / 100.0) * 100


func facility_dev() -> float:
	return 1.0 + 0.15 * academy_facility


func upgrade_facility() -> String:
	if academy_facility >= MAX_FACILITY:
		return "The facility is already world-class."
	var cost := facility_cost()
	if money < cost:
		return "You need $%s to build the next level." % fmt(cost)
	if cost > cap_left():
		return "That would break the budget cap ($%s left this season)." % fmt(maxi(cap_left(), 0))
	money -= cost
	season_spend += cost
	academy_facility += 1
	news.append("Academy facility upgraded: %s." % FACILITY_NAMES[academy_facility])
	return ""


func graduates_racing() -> int:
	var n := 0
	for t in teams:
		for d in t["drivers"]:
			if not d.is_empty() and academy_grads.has(d["name"]):
				n += 1
	return n


func _prestige_target() -> float:
	var form := 0.5
	var n := 0
	var sum := 0.0
	for d in academy:
		if d.has("form"):
			sum += float(d["form"])
			n += 1
	if n > 0:
		form = sum / float(n)
	return clampf(18.0 + academy_facility * 9.0 + form * 28.0 + mini(graduates_racing(), 4) * 5.0 + reputation * 0.12, 5.0, 100.0)


func prestige_breakdown() -> Array[String]:
	var out: Array[String] = ["Facility: %s (+%d)" % [FACILITY_NAMES[academy_facility], academy_facility * 9]]
	var n := 0
	var sum := 0.0
	for d in academy:
		if d.has("form"):
			sum += float(d["form"])
			n += 1
	out.append("Academy drivers' results: %s" % ("%d%% of the best possible" % int(sum / n * 100.0) if n > 0 else "none yet (counted as average)"))
	out.append("Graduates racing in your cars: %d (+%d)" % [graduates_racing(), mini(graduates_racing(), 4) * 5])
	out.append("Team reputation %d (+%d)" % [int(reputation), int(reputation * 0.12)])
	return out


## Each round your academy drivers race in their own junior series. Their results move the academy's prestige.
func _academy_round() -> void:
	var r := _rng(91 + round_idx * 17)
	var lines: Array = []
	for d in academy:
		var series_n := String(d.get("series", "Regional"))
		var lvl := float(JUNIOR_LEVEL.get(series_n, 0.5))
		var z := (float(d["skill"]) - lvl) / 0.07 + r.randfn(0.0, 1.0) + academy_facility * 0.12 + (float(d.get("motivation", 60.0)) - 60.0) / 60.0
		var pos := clampi(int(round(9.0 - z * 3.5)), 1, 20)
		var pts: int = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1][pos - 1] if pos <= 10 else 0
		d["jr_pts"] = int(d.get("jr_pts", 0)) + pts
		d["jr_wins"] = int(d.get("jr_wins", 0)) + (1 if pos == 1 else 0)
		d["last_pos"] = pos
		var score := clampf((21.0 - pos) / 20.0, 0.0, 1.0)
		d["form"] = float(d.get("form", score)) * 0.6 + score * 0.4
		lines.append("%s: P%d in %s%s" % [d["name"], pos, series_n, "  - WIN" if pos == 1 else ""])
	if not lines.is_empty():
		academy_log = lines
	var before := prestige()
	academy_prestige = clampf(before + (_prestige_target() - before) * 0.15, 0.0, 100.0)
	if floori(academy_prestige / 10.0) != floori(before / 10.0):
		news.append("Academy prestige %s: %d (%s)." % ["up" if academy_prestige > before else "down", int(academy_prestige), Academy.prestige_label(academy_prestige)])


func academy_fee(p: Dictionary) -> int:
	return int(float(econ(series_idx)["upgrade"]) * 0.04 * (0.5 + float(p["pot"])) / 1000.0) * 1000


func sign_prospect(name: String, roll := -1.0) -> Dictionary:
	var p := _prospect(name)
	if p.is_empty():
		return {"status": "error", "message": "That driver is no longer available."}
	if academy.size() >= academy_slots():
		return {"status": "error", "message": "Your academy is full (%d places)." % academy_slots()}
	var fee := academy_fee(p)
	if money < fee:
		return {"status": "error", "message": "You can't afford the $%s signing fee." % fmt(fee)}
	var chance := academy_signing_chance(p)
	if roll < 0.0:
		roll = randf()
	if roll > chance:
		p["rivals"] = int(p["rivals"]) + 1
		p["interest"] = maxf(float(p["interest"]) - 6.0, 0.0)
		return {"status": "declined", "chance": chance, "message": "%s turned you down: another academy made a better case." % name}
	money -= fee
	prospects.erase(p)
	watchlist.erase(name)
	p["wage"] = 0
	p["years"] = 3
	p["scout"] = 100.0
	academy.append(p)
	news.append("%s joins your academy (potential %d)." % [name, int(float(p["pot"]) * 100.0)])
	return {"status": "signed", "chance": chance, "message": "%s signs! Welcome to the academy." % name}


func release_academy(i: int) -> void:
	if i >= 0 and i < academy.size():
		news.append("%s leaves the academy." % academy[i]["name"])
		academy.remove_at(i)


## An academy graduate takes a race seat on a cheap first contract; the driver already there becomes a free agent.
func promote_academy(i: int, seat: int) -> String:
	if i < 0 or i >= academy.size() or seat < 0 or seat > 1:
		return "Invalid choice."
	var d: Dictionary = academy[i]
	var old: Dictionary = team()["drivers"][seat]
	d["wage"] = int(float(driver_wage(float(d["skill"]), series_idx)) * 0.5)
	d["years"] = 2
	team()["drivers"][seat] = d
	driver_pts[d["name"]] = int(driver_pts.get(d["name"], 0))
	academy.remove_at(i)
	if not academy_grads.has(d["name"]):
		academy_grads.append(d["name"])
	if not old.is_empty():
		old["years"] = 1
		pool.append(old)
	news.append("%s graduates from the academy into the race seat." % d["name"])
	return ""


## Each race: scouts learn more about the prospects (twice as fast for your watch list) and may find new ones.
func _advance_scouting() -> void:
	var q := scout_quality()
	var r := _rng(71 + round_idx * 13 + season * 7)
	for p in prospects:
		var watched := watchlist.has(p["name"])
		p["scout"] = minf(float(p["scout"]) + (5.0 + 20.0 * q) * (2.2 if watched else 1.0), 100.0)
		if watched:
			p["interest"] = minf(float(p["interest"]) + 3.0 + 4.0 * q, 100.0)
	if prospects.size() < 14 and r.randf() < 0.10 + 0.5 * q:
		_fill_prospects(prospects.size() + 1)
		news.append("Your scouts found a new talent: %s." % prospects[prospects.size() - 1]["name"])
	for d in academy:
		d["skill"] = minf(float(d["skill"]) + (float(d["pot"]) - float(d["skill"])) * 0.025 * facility_dev(), float(d["pot"]))
	_academy_round()
	# A prestigious academy is where teenagers want to be: interest in you drifts up (or down) with it.
	for p in prospects:
		p["interest"] = clampf(float(p["interest"]) + (prestige() - 50.0) / 50.0, 0.0, 100.0)


func _season_academy() -> void:
	var r := _rng(81)
	var coach_q := Staff.quality(staff["coach"]) if staff.has("coach") else 0.0
	for d in academy:
		d["age"] = int(d["age"]) + 1
		d["skill"] = minf(float(d["skill"]) + (float(d["pot"]) - float(d["skill"])) * (0.30 + 0.30 * coach_q) * (1.0 + 0.10 * academy_facility) + r.randf_range(0.0, 0.02), float(d["pot"]))
		# A strong junior season moves the driver up a category; the points reset.
		var series_n := String(d.get("series", "Regional"))
		if int(d.get("jr_pts", 0)) >= 60 and JUNIOR_NEXT.has(series_n) and JUNIOR_NEXT[series_n] != series_n:
			d["series"] = JUNIOR_NEXT[series_n]
			news.append("%s moves up to %s after a strong season." % [d["name"], d["series"]])
		d["jr_pts"] = 0
	for i in range(prospects.size() - 1, -1, -1):
		var p: Dictionary = prospects[i]
		p["age"] = int(p["age"]) + 1
		p["skill"] = minf(float(p["skill"]) + (float(p["pot"]) - float(p["skill"])) * 0.28 + r.randf_range(0.0, 0.03), float(p["pot"]))
		if int(p["rivals"]) > 0 and r.randf() < 0.18 * float(p["rivals"]):
			news.append("%s%s signed with a rival academy." % [p["name"], " (on your watch list)" if watchlist.has(p["name"]) else ""])
			watchlist.erase(p["name"])
			prospects.remove_at(i)
		elif int(p["age"]) >= 20:
			p["wage"] = driver_wage(float(p["skill"]), series_idx)
			p["years"] = 2
			pool.append(p)
			watchlist.erase(p["name"])
			prospects.remove_at(i)
			news.append("%s has outgrown the junior ranks and is now a free agent." % p["name"])
	_fill_prospects(8)


# ---------------------------------------------------------------- race prep: weather, strategy, set-up, driver requests

var race_prep := {}                 # this round: {setup: [seat items], strategy: {plans, use}, driver_pick: {name: true}}
var driver_requests: Array = []     # drivers' suggestions waiting for your answer: {seat, name, kind, text, cost, expires, data}
var last_prep_report: Array = []    # lines about the last race's set-up and radio (shown on the race report)

const SETUP_IDEAS: Array = [
	["front wing", "add a degree of front wing", "sharper turn-in"], ["rear wing", "trim the rear wing", "more top speed"],
	["rear wing", "add rear wing", "a stabler rear in the fast corners"], ["anti-roll bars", "soften the front anti-roll bar", "more front grip over the kerbs"],
	["differential", "open the diff on entry", "easier rotation into the slow corners"], ["differential", "lock the diff on exit", "better traction"],
	["ride height", "drop the rear ride height", "more floor downforce"], ["brakes", "move the brake bias forward", "stabler braking"],
	["tyres", "run lower tyre pressures", "more grip, a little more wear"], ["suspension", "stiffen the rear springs", "a flatter car in the fast stuff"],
]


func weather_changes_for_round() -> Array:
	var r := _rng(4400 + round_idx)
	return WeatherSystem.make_forecast(weather_for_round(), r, 0.35)


func forecast_text(laps: int) -> String:
	return WeatherSystem.forecast_text(weather_for_round(), weather_changes_for_round(), laps)


func _staff_or_default(role: String) -> Dictionary:
	return staff[role] if staff.has(role) else Staff.default_member(role)


## The combined strategy briefing for one of your drivers (engineer + coach + driver).
func strategy_suggestion(seat: int, laps: int) -> Dictionary:
	var t := team()
	var d: Dictionary = t["drivers"][seat]
	if d.is_empty():
		return {}
	var gp := quali_grid.find(d["name"]) + 1 if not quali_grid.is_empty() else 0
	return StrategyAdvisor.suggest({"laps": laps, "lap_s": StrategyAdvisor.approx_lap_s(circuit_for_round()), "weather": weather_for_round(),
		"forecast": weather_changes_for_round(), "wear_mult": ResearchTree.wear_mult(t["research"]),
		"driver": {"name": d["name"], "skill": float(d["skill"]), "ego": float(d["ego"]), "team": float(d["team"]), "morale": morale_of(d)},
		"engineer": _staff_or_default("engineer"), "coach": _staff_or_default("coach"), "grid_pos": gp, "expected": expected_pos(d),
		"seed": seed_v + season * 1009 + round_idx * 31 + seat, "driver_pick": race_prep.get("driver_pick", {}).has(d["name"])})


## The engineer's set-up suggestions for this weekend and what each driver decided (made once per round, then kept).
## Each item: {area, text, effect, claim (the engineer's estimate, %), gain (true effect on grip, hidden), yes, insisted, quote}
func setup_suggestions(seat: int) -> Array:
	if not race_prep.has("setup"):
		race_prep["setup"] = [[], []]
	var all: Array = race_prep["setup"]
	if not (all[seat] as Array).is_empty():
		return all[seat]
	var d: Dictionary = team()["drivers"][seat]
	if d.is_empty():
		return []
	var r := _rng(5100 + round_idx * 7 + seat * 3)
	var eng := _staff_or_default("engineer")
	var q := Staff.quality(eng)
	var n := 2 + (1 if float(eng.get("exp", 30)) >= 60.0 else 0)
	var used := {}
	var items: Array = []
	for i in n:
		var k := r.randi() % SETUP_IDEAS.size()
		while used.has(k):
			k = (k + 1) % SETUP_IDEAS.size()
		used[k] = true
		var idea: Array = SETUP_IDEAS[k]
		var gain := r.randfn(0.007 * q - 0.0005, 0.005)          # a better engineer is right more often
		var claim := maxf(absf(gain) * 100.0 + r.randf_range(0.1, 0.5), 0.2)
		var p_yes := 0.5 + 0.3 * float(d["team"]) / 100.0 - 0.35 * float(d["ego"]) / 100.0 + (morale_of(d) - 60.0) / 200.0 + 0.15 * q
		if gain < 0.0:
			p_yes -= 0.45 * float(d["skill"])                       # a good driver feels when the idea is wrong for him
		var yes := r.randf() < p_yes
		var first := String(d["name"]).get_slice(" ", 0)
		var quote := ""
		if yes:
			quote = ["Happy to try it.", "Makes sense, let's do it.", "Fine, put it on the car."][r.randi() % 3]
		elif gain < 0.0 and float(d["skill"]) > 0.7:
			quote = "No. I felt that on the sim already - it'll hurt me in %s." % ["the slow corners", "the fast corners", "traction zones"][r.randi() % 3]
		elif float(d["ego"]) > 65.0:
			quote = "I know this car better than the data does. Leave it."
		else:
			quote = "I'd rather keep what I have. The balance feels right."
		items.append({"area": idea[0], "text": idea[1], "effect": idea[2], "claim": claim, "gain": gain, "yes": yes, "insisted": false,
			"quote": "%s: \"%s\"" % [first, quote]})
	all[seat] = items
	return items


## Overrule a driver who refused a change. It goes on the car, and he resents it a little.
func insist_setup(seat: int, i: int) -> String:
	var items := setup_suggestions(seat)
	if i < 0 or i >= items.size() or items[i]["yes"] or items[i]["insisted"]:
		return "Nothing to insist on."
	var d: Dictionary = team()["drivers"][seat]
	items[i]["insisted"] = true
	var hit := 1.5 + float(d["ego"]) / 30.0
	d["morale"] = clampf(morale_of(d) - hit, 0.0, 100.0)
	return "%s: \"If you say so.\"  (morale -%.0f)" % [String(d["name"]).get_slice(" ", 0), hit]


## Grip change from this weekend's set-up work for a seat (what actually went on the car).
func setup_gain(seat: int) -> float:
	var g := 0.0
	if not race_prep.has("setup") or seat >= (race_prep["setup"] as Array).size():
		return 0.0
	for it in race_prep["setup"][seat]:
		if it["yes"] or it["insisted"]:
			g += float(it["gain"])
	return clampf(g, -0.03, 0.03)


func set_strategy(plans: Array, use: Array) -> void:
	race_prep["strategy"] = {"plans": plans, "use": use}


func _strategy_for(seat: int) -> Array:
	var st: Dictionary = race_prep.get("strategy", {})
	if st.is_empty() or seat >= (st["plans"] as Array).size() or (st["plans"][seat] as Dictionary).is_empty():
		return []
	return [st["plans"][seat], bool(st["use"][seat])]


# ---- drivers' suggestions to the principal (between races)

const REQ_KINDS: Array[String] = ["research", "number_one", "extend", "own_strategy", "simulator"]


func _weak_branch() -> String:
	var best_gap := 0.0
	var weak := ""
	for br in ["engine", "aero", "chassis"]:
		var avg := 0.0
		for t in teams:
			avg += float(t["dev"][br])
		avg /= float(teams.size())
		var gap := avg - float(team()["dev"][br])
		if gap > best_gap:
			best_gap = gap
			weak = br
	return weak if weak != "" else ["engine", "aero", "chassis"][round_idx % 3]


func _cheapest_available(branch: String) -> String:
	var r: Dictionary = team()["research"]
	var best := ""
	for nd in ResearchTree.branch_nodes(branch):
		var id: String = nd["id"]
		if ResearchTree.state(r, id) == "available" and (best == "" or research_cost(id) < research_cost(best)):
			best = id
	return best


## After a race each driver may come to you with an idea or a wish (at most three wait at a time).
func _gen_driver_requests() -> void:
	for i in range(driver_requests.size() - 1, -1, -1):
		var q: Dictionary = driver_requests[i]
		if round_idx >= int(q["expires"]):
			var dd := _driver_by_name(String(q["name"]))
			if not dd.is_empty():
				dd["morale"] = clampf(morale_of(dd) - 2.0, 0.0, 100.0)
			news.append("%s feels ignored: you never answered." % q["name"])
			driver_requests.remove_at(i)
	var r := _rng(6100 + round_idx * 13)
	for seat in 2:
		var d: Dictionary = team()["drivers"][seat]
		if d.is_empty() or driver_requests.size() >= 3 or r.randf() > 0.5:
			continue
		var busy := false
		for q in driver_requests:
			busy = busy or q["name"] == d["name"]
		if busy:
			continue
		var mate: Dictionary = team()["drivers"][1 - seat]
		var opts: Array = []
		var br := _weak_branch()
		var node_id := _cheapest_available(br)
		if node_id != "":
			opts.append({"kind": "research", "cost": research_cost(node_id), "data": {"id": node_id},
				"text": {"engine": "We're slow on the straights. Please put the money into the power unit: %s.", "aero": "We lose time in the corners. Start the aero programme: %s.",
					"chassis": "The car eats its tyres. Let's do the chassis work: %s."}[br] % ResearchTree.node(node_id)["name"]})
		if float(d["ego"]) >= 65.0 and not mate.is_empty() and float(d["skill"]) > float(mate["skill"]) + 0.02 and not bool(d.get("no1", false)):
			opts.append({"kind": "number_one", "cost": 0, "data": {}, "text": "I'm the quicker driver. I want to be the team's number one: first call on strategy and team orders."})
		if int(d["years"]) <= 1:
			opts.append({"kind": "extend", "cost": int(d["wage"]) / 4, "data": {}, "text": "My contract runs out soon. I'd like two more years here."})
		if float(d["ego"]) >= 50.0:
			opts.append({"kind": "own_strategy", "cost": 0, "data": {}, "text": "Next race, let me choose my own tyres. I know what I need from the car."})
		opts.append({"kind": "simulator", "cost": int(float(econ(series_idx)["sponsor"]) * 0.03), "data": {}, "text": "Can you book me extra simulator days before the next race?"})
		var pick: Dictionary = opts[r.randi() % opts.size()]
		pick["seat"] = seat
		pick["name"] = d["name"]
		pick["expires"] = round_idx + 2
		driver_requests.append(pick)
		news.append("%s has a request for you (Drivers screen)." % d["name"])


## Your answer to a driver's request. Returns {ok, message}.
func answer_request(i: int, yes: bool) -> Dictionary:
	if i < 0 or i >= driver_requests.size():
		return {"ok": false, "message": "That request is gone."}
	var q: Dictionary = driver_requests[i]
	var d := _driver_by_name(String(q["name"]))
	if d.is_empty():
		driver_requests.remove_at(i)
		return {"ok": false, "message": "That driver is no longer with the team."}
	var first := String(d["name"]).get_slice(" ", 0)
	var ego := float(d["ego"])
	if not yes:
		var hit := 2.0 + ego / 25.0
		d["morale"] = clampf(morale_of(d) - hit, 0.0, 100.0)
		driver_requests.remove_at(i)
		return {"ok": true, "message": "%s: \"Okay... I hoped you'd back me.\"  (morale -%.0f)" % [first, hit]}
	var msg := ""
	match String(q["kind"]):
		"research":
			var e := start_research(String(q["data"]["id"]))
			if e != "":
				return {"ok": false, "message": e}
			msg = "Research started: %s." % ResearchTree.node(String(q["data"]["id"]))["name"]
			d["morale"] = clampf(morale_of(d) + 4.0, 0.0, 100.0)
		"number_one":
			d["no1"] = true
			for o in team()["drivers"]:
				if not o.is_empty() and o["name"] != d["name"]:
					o["no1"] = false
					o["morale"] = clampf(morale_of(o) - 6.0, 0.0, 100.0)
			d["morale"] = clampf(morale_of(d) + 8.0, 0.0, 100.0)
			msg = "%s is your number one. The teammate is not pleased (morale -6), but the pecking order is clear." % first
		"extend":
			var e2 := extend_driver(int(q["seat"]))
			if e2 != "":
				return {"ok": false, "message": e2}
			d["morale"] = clampf(morale_of(d) + 6.0, 0.0, 100.0)
			msg = "%s signs for two more years." % first
		"own_strategy":
			if not race_prep.has("driver_pick"):
				race_prep["driver_pick"] = {}
			race_prep["driver_pick"][d["name"]] = true
			d["morale"] = clampf(morale_of(d) + 3.0, 0.0, 100.0)
			msg = "%s will choose the tyres in the next strategy meeting." % first
		"simulator":
			var c := int(q["cost"])
			if money < c:
				return {"ok": false, "message": "You can't afford $%s." % fmt(c)}
			money -= c
			d["skill"] = minf(float(d["skill"]) + 0.004, float(d.get("pot", 0.95)))
			d["morale"] = clampf(morale_of(d) + 2.0, 0.0, 100.0)
			msg = "Simulator booked: %s is a little sharper (+0.4 skill)." % first
	driver_requests.remove_at(i)
	return {"ok": true, "message": msg}


## Morale from the race radio (requests you accepted / declined), fines for lost appeals, and the set-up verdicts.
func _apply_race_prep(extra: Dictionary, res: Dictionary) -> void:
	var lines: Array = []
	var comms: Dictionary = extra.get("comms", {})
	var fines := 0
	for nm: String in comms:
		var c: Dictionary = comms[nm]
		var d := _driver_by_name(nm)
		if d.is_empty():
			continue
		var dm := 1.2 * int(c["accepted"]) - (0.8 + float(d["ego"]) / 60.0) * int(c["declined"])
		if absf(dm) > 0.01:
			d["morale"] = clampf(morale_of(d) + dm, 0.0, 100.0)
		if int(c["accepted"]) + int(c["declined"]) > 0:
			lines.append("%s: you said yes to %d request(s), no to %d  (morale %+.1f)" % [nm, int(c["accepted"]), int(c["declined"]), dm])
		if int(c["tweaks"]) + int(c["refused"]) > 0:
			lines.append("%s tried %d of the engineer's in-race tweaks, turned down %d" % [nm, int(c["tweaks"]), int(c["refused"])])
		if int(c["appeals_won"]) > 0:
			lines.append("%s: %d penalty appeal(s) won" % [nm, int(c["appeals_won"])])
			board = clampf(board + 0.5 * int(c["appeals_won"]), 0.0, 100.0)
		if int(c["appeals_lost"]) > 0:
			var f := int(float(econ(series_idx)["sponsor"]) * 0.04) * int(c["appeals_lost"])
			fines += f
			lines.append("%s: %d appeal(s) rejected - fined $%s" % [nm, int(c["appeals_lost"]), fmt(f)])
	money -= fines
	res["fines"] = fines
	for seat in 2:
		var d: Dictionary = team()["drivers"][seat]
		if d.is_empty() or not race_prep.has("setup"):
			continue
		var items: Array = race_prep["setup"][seat] if seat < (race_prep["setup"] as Array).size() else []
		if items.is_empty():
			continue
		var right := 0
		var wrong := 0
		for it in items:
			if not it["yes"] and not it["insisted"]:
				if float(it["gain"]) < 0.0:
					right += 1
				else:
					wrong += 1
		var verdict := ""
		if right > 0:
			verdict += "  Right to refuse %d change(s)." % right
		if wrong > 0:
			verdict += "  Refusing %d change(s) cost time." % wrong
		lines.append("Set-up: %s %+.1f%% grip from the weekend's changes.%s" % [d["name"], setup_gain(seat) * 100.0, verdict])
	last_prep_report = lines
	res["prep"] = lines
	race_prep = {}
