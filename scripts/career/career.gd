class_name Career
extends RefCounted
## Career mode state and rules: F3 -> F2 -> F1 across seasons, results and championship points, money (yours) and
## team credits (the team's, spent on car upgrades), reputation and rating, staff, contract offers and negotiation.
## Pure data + logic (no nodes), so it can be simulated headless (tools/career_sim.gd) and saved as JSON.
##
## A season is a list of WEEKS: for every round there is a Development week (spend credits on the car, train, hire staff),
## a Practice week (a free practice session with your engineer) and the Race week (strategy meeting, then the race).

const SAVE_PATH := "user://career.json"
const STEPS: Array[String] = ["Development", "Practice", "Race"]
const UPGRADES := {"engine": "Engine (power)", "aero": "Aerodynamics (downforce)", "chassis": "Chassis and tyres (grip)"}
const MAX_UPGRADE := 8

var driver_name := "Rookie"
var rating := 60.0               # driving skill, 0..100
var reputation := 18.0           # 0..100: opens doors, and gives you a say in team decisions
var money := 8000                # your personal money: pays the staff you hire
var credits := 0                 # team credits: earned from results and from following the principal; spent on the car
var season := 1
var series_idx := 0
var round_idx := 0               # index of the NEXT race in this season
var week_step := 0               # 0 Development, 1 Practice, 2 Race
var contract := {}               # {team, years_left, salary, role}
var field: Array[Dictionary] = []     # this season's cars: {team, color, car, qn, driver, skill, is_player, seat}
var points := {}                 # driver name -> championship points
var results: Array[Dictionary] = []   # the player's results this season
var history: Array[Dictionary] = []
var race_log: Array[Dictionary] = []  # every race you've driven
var news: Array[String] = []
var phase := "hub"               # "hub" | "season_end" | "offers"
var offers: Array[Dictionary] = []
var failed_talks := {}           # team -> failed negotiation rounds
var trained_round := -1
var staff := {}                  # role -> {name, exp, judg, salary}
var upgrades := {"engine": 0, "aero": 0, "chassis": 0}
var form := 0.0                  # recent results vs expectation, -0.08 .. +0.08 (feeds expected performance)
var rapport := 55.0              # relationship with the team principal, 0..100: obeying his calls builds it, refusing them costs it
var licence := 12                # licence points; lose them all and you miss a race
var practice_bonus := 0.0        # grip bonus for the next race from a good practice session
var practiced_round := -1
var quali_round := -1                # round id (round_idx + season * 100) that has been qualified
var quali_grid: Array = []           # driver names, fastest first
var quali_pos := 0
var quali_time := -1.0
var strategy := {}               # agreed race strategy {start, pit_lap, accepted}
var academy := {}                # the F1 academy you belong to: {idx, team, name, dev, stipend, since}
var academy_offers: Array = []   # firm offers {idx, years, expires, why}
var conditional: Array = []      # conditional offers {idx, objectives, races_left, born}
var scout_now := {}              # the scout at your next/current race
var scout_log: Array[String] = []
var weeks_passed := 0            # absolute week counter (offers expire after a number of weeks)


# ------------------------------------------------------------------ creation

static func starting_offers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s := SeriesData.series(0)
	for i in [4, 5, 6]:                                   # three mid/low F3 teams want a rookie
		var t: Array = SeriesData.TEAMS[0][i]
		var qn := SeriesData.team_qn(0, i)
		out.append({"team": t[0], "color": t[1], "series_idx": 0, "qn": qn, "car": SeriesData.team_car(0, i),
			"salary": int(s["salary"] * (0.7 + 0.3 * qn) / 1000.0) * 1000, "years": 2, "role": "Lead rookie",
			"objective": "Finish in the top %d" % (8 - i + 3), "kind": "start"})
	out.append({"team": SeriesData.TEAMS[0][7][0], "color": SeriesData.TEAMS[0][7][1], "series_idx": 0, "qn": SeriesData.team_qn(0, 7), "car": SeriesData.team_car(0, 7),
		"salary": 0, "years": 1, "role": "Independent entry", "objective": "Impress the scouts: no salary, only prize money", "kind": "start", "independent": true})
	return out


static func new_game(name: String, offer: Dictionary) -> Career:
	var c := Career.new()
	c.driver_name = name if name.strip_edges() != "" else "Rookie"
	c.contract = {"team": offer["team"], "years_left": offer["years"], "salary": offer["salary"], "role": offer["role"]}
	c.credits = 6000
	c.build_field()
	if offer.get("independent", false):
		c.news.append("%s enters the F3 season as an independent, without a team behind them. Scouts take notice of good results." % c.driver_name)
	else:
		c.news.append("%s signs with %s for the F3 Academy season." % [c.driver_name, offer["team"]])
	return c


func series() -> Dictionary:
	return SeriesData.series(series_idx)


func per_team() -> int:
	return int(series().get("per_team", 1))


func build_field() -> void:
	field.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = series_idx * 7919 + season * 104729
	var names: Array[String] = SeriesData.DRIVER_NAMES.duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := names[i]
		names[i] = names[j]
		names[j] = tmp
	var teams: Array = SeriesData.TEAMS[series_idx]
	var k := 0
	for i in teams.size():
		var q := SeriesData.team_car(series_idx, i) + rng.randf_range(-0.012, 0.012)
		var qn := clampf((q - 0.865) / 0.175, 0.0, 1.0)
		for seat in per_team():
			var skill := clampf(0.38 + qn * 0.42 + series_idx * 0.06 + rng.randf_range(-0.1, 0.1) - seat * 0.04, 0.15, 0.97)
			var nm := names[k % names.size()]
			k += 1
			field.append({"team": teams[i][0], "color": teams[i][1], "car": q, "qn": qn, "seat": seat,
				"driver": nm if nm != driver_name else nm + " Jr", "skill": skill, "is_player": false})
	var found := false
	for e in field:                                      # the player takes the team's first free seat (lead driver: seat 0)
		if e["team"] == contract.get("team", "") and not found:
			var seat_pick: int = 0 if String(contract.get("role", "")).contains("Lead") or per_team() == 1 else mini(1, per_team() - 1)
			for e2 in field:
				if e2["team"] == e["team"] and int(e2["seat"]) == seat_pick:
					e2["driver"] = driver_name
					e2["skill"] = rating / 100.0
					e2["is_player"] = true
					found = true
					break
	if not found:                                         # safety: contract team missing -> take the last seat
		field[field.size() - 1]["driver"] = driver_name
		field[field.size() - 1]["skill"] = rating / 100.0
		field[field.size() - 1]["is_player"] = true
		contract["team"] = field[field.size() - 1]["team"]
	points.clear()
	for e in field:
		points[e["driver"]] = 0
	results.clear()


func player_entry() -> Dictionary:
	for e in field:
		if e["is_player"]:
			return e
	return {}


func teammate() -> Dictionary:
	var me := player_entry()
	for e in field:
		if e["team"] == me.get("team", "") and not e["is_player"]:
			return e
	return {}


# ------------------------------------------------------------------ the car and expected performance

func upgrade_levels() -> float:
	return float(int(upgrades["engine"]) + int(upgrades["aero"]) + int(upgrades["chassis"])) / 3.0


## Multiplier on one aspect of your team's cars from the upgrades bought so far.
func upgrade_mult(kind: String) -> float:
	return 1.0 + 0.012 * float(int(upgrades.get(kind, 0)))


func upgrade_cost(kind: String) -> int:
	var lvl := int(upgrades.get(kind, 0))
	return int(float(series()["prize"]) * 0.45 * (1.0 + lvl * 0.55) / 100.0) * 100


func can_upgrade(kind: String) -> bool:
	return week_step == 0 and phase == "hub" and int(upgrades.get(kind, 0)) < MAX_UPGRADE and credits >= upgrade_cost(kind)


func buy_upgrade(kind: String) -> bool:
	if not can_upgrade(kind):
		return false
	credits -= upgrade_cost(kind)
	upgrades[kind] = int(upgrades[kind]) + 1
	news.insert(0, "Upgrade fitted: %s now level %d." % [UPGRADES[kind], upgrades[kind]])
	return true


## 0..1: how good the driver's results and recent form say they are, combining skill and past performances.
func driver_strength() -> float:
	return clampf(rating / 100.0 + form, 0.15, 1.0)


## 0..1 car quality of a field entry, with your upgrades for your own team.
func car_strength(e: Dictionary) -> float:
	var qn: float = e["qn"]
	if e["team"] == contract.get("team", ""):
		qn += 0.069 * upgrade_levels()
	return qn


## One number for "how fast do we expect this entry to be": the car and the driver together.
func performance(e: Dictionary) -> float:
	var skill: float = driver_strength() if e["is_player"] else float(e["skill"])
	return car_strength(e) * 0.55 + skill * 0.45


func expected_position() -> int:
	var ranked := field.duplicate()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return performance(a) > performance(b))
	for i in ranked.size():
		if ranked[i]["is_player"]:
			return i + 1
	return field.size()


# ------------------------------------------------------------------ calendar: weeks

func week_number() -> int:
	return round_idx * 3 + week_step + 1


func weeks_total() -> int:
	return int(series()["rounds"]) * 3


func step_name() -> String:
	return STEPS[week_step]


func advance_week() -> void:
	if week_step < 2:
		week_step += 1
		weeks_passed += 1
		if week_step == 2:
			prepare_scouts()
		else:
			_expire_academy()


## Circuit for the next round. Season 1 starts at the Academy Ring; later seasons rotate the calendar.
func circuit_for_round() -> int:
	var k := round_idx + (season - 1) * 2
	if series_idx >= 1:                              # F2 and F1 race on the real-world circuits
		var real: Array[int] = Circuits.real_indices()
		return real[k % real.size()]
	var fiction: Array[int] = Circuits.fictional_indices()
	return fiction[k % fiction.size()]


func venue() -> String:
	return Circuits.get_circuit(circuit_for_round())["name"]


func _rng_for_round() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = season * 131 + round_idx * 17 + series_idx * 7
	return r


func weather_for_round() -> int:
	var r := _rng_for_round()
	var wet := float(round_idx) / maxf(series()["rounds"] - 1, 1) * 0.5     # later rounds are wetter
	var odds: Array[float] = [0.55 - wet * 0.4, 0.30, 0.15 + wet * 0.3, wet * 0.1]
	var roll: float = r.randf() * (odds[0] + odds[1] + odds[2] + odds[3])
	var acc := 0.0
	for i in 4:
		acc += odds[i]
		if roll <= acc:
			return i
	return 0


func grid_specs() -> Array[Dictionary]:
	var s := series()
	var r := _rng_for_round()
	var specs: Array[Dictionary] = []
	for e in field:
		var qn: float = e["qn"]
		var mine: bool = e["team"] == contract.get("team", "")
		var pm := upgrade_mult("engine") if mine else 1.0
		var gm := upgrade_mult("chassis") if mine else 1.0
		var dm := upgrade_mult("aero") if mine else 1.0
		if e["is_player"]:
			gm *= 1.0 + practice_bonus
		specs.append({"name": e["driver"], "color": Color(String(e["color"])), "is_player": e["is_player"], "team": e["team"],
			"ai_skill": 0.86 + 0.12 * float(e["skill"]),
			"power": float(s["power"]) * (0.92 + 0.16 * qn) * pm, "grip": float(s["grip"]) * (0.97 + 0.06 * qn) * gm,
			"downforce": float(s["downforce"]) * (0.95 + 0.10 * qn) * dm,
			"pace": performance(e) * 100.0 + r.randf_range(-4.0, 4.0)})
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pace"] > b["pace"])
	if quali_round == round_idx + season * 100 and not quali_grid.is_empty():
		specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return quali_grid.find(a["name"]) < quali_grid.find(b["name"]))
	return specs


func race_config(level := 0) -> Dictionary:
	var s := series()
	var circ := circuit_for_round()
	return {"mode": "career", "grid": grid_specs(), "laps": Circuits.laps_for(circ, int(s["laps"]), level),
		"weather": weather_for_round(), "circuit": circ, "venue": venue(), "strategy": strategy.duplicate(),
		"series": s["name"], "round": round_idx + 1, "rounds": s["rounds"]}


func quali_done() -> bool:
	return quali_round == round_idx + season * 100


## Qualifying session: you alone on soft tyres, three timed laps, best one counts.
func quali_config() -> Dictionary:
	var circ := circuit_for_round()
	var specs := grid_specs()
	var mine: Dictionary = {}
	for s in specs:
		if s["is_player"]:
			mine = s
	var ref := mine.duplicate()
	ref["name"] = "REF"
	ref["is_player"] = false
	ref["hidden"] = true
	ref["ai_controlled"] = true
	return {"mode": "qualifying", "grid": [mine, ref], "laps": 3, "weather": weather_for_round(), "circuit": circ, "venue": venue(),
		"strategy": {"start": TyreState.Compound.SOFT}, "series": series()["name"], "round": round_idx + 1, "rounds": series()["rounds"]}


const QUALI_PAR := 1.0            # an average field car laps as fast as the hidden reference car (your car, driven by the AI)
const QUALI_PACE_W := 0.0006      # lap-time change per point of pace


## Turn your best lap into a grid. The rest of the field sets times from its pace around `par` (the ideal-line lap time).
func apply_quali(best_lap: float, par: float) -> Dictionary:
	var r := _rng_for_round()
	r.seed += 77
	var specs := grid_specs()
	var mean := 0.0
	for s in specs:
		mean += float(s["pace"])
	mean /= maxf(float(specs.size()), 1.0)
	var rows: Array = []
	for s in specs:
		var t := best_lap if s["is_player"] else par * QUALI_PAR * (1.0 - (float(s["pace"]) - mean) * QUALI_PACE_W + r.randfn(0.0, 0.0035))
		rows.append({"name": s["name"], "time": t, "is_player": s["is_player"]})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])
	quali_grid = rows.map(func(x: Dictionary) -> String: return x["name"])
	quali_round = round_idx + season * 100
	quali_time = best_lap
	quali_pos = 1
	for i in rows.size():
		if rows[i]["is_player"]:
			quali_pos = i + 1
	news.insert(0, "Qualifying at %s: P%d on the grid (%s)." % [venue(), quali_pos, "%d:%06.3f" % [int(best_lap / 60.0), fmod(best_lap, 60.0)]])
	return {"pos": quali_pos, "time": best_lap, "rows": rows}


func practice_config() -> Dictionary:
	var circ := circuit_for_round()
	return {"mode": "practice", "grid": grid_specs(), "laps": 4, "weather": weather_for_round(), "circuit": circ, "venue": venue(),
		"series": series()["name"], "round": round_idx + 1, "rounds": series()["rounds"]}


## Free practice: the engineer's experience and judgment decide how much you learn about the car (a small grip bonus).
func apply_practice(laps_done: int) -> float:
	if practiced_round == round_idx + season * 100:
		return practice_bonus
	practiced_round = round_idx + season * 100
	var eng: Dictionary = staff.get("engineer", Staff.default_member("engineer"))
	var bonus := (0.004 + 0.010 * Staff.quality(eng)) * clampf(float(laps_done) / 3.0, 0.0, 1.0)
	practice_bonus = bonus
	news.insert(0, "Practice at %s: the car is better understood (+%.1f%% grip in the race)." % [venue(), bonus * 100.0])
	return bonus


# ------------------------------------------------------------------ staff

func staff_cost_per_race() -> int:
	var t := 0
	for r in staff:
		t += int(staff[r].get("salary", 0))
	return int(float(t) / float(series()["rounds"]))


func hire(role: String, member: Dictionary) -> bool:
	if member.get("salary", 0) > money * 6 and int(member["salary"]) > 0:
		return false                                       # can't possibly afford a season of it
	staff[role] = member.duplicate()
	news.insert(0, "Hired %s as %s." % [member["name"], Staff.ROLE_TITLES[role]])
	return true


func release(role: String) -> void:
	if staff.has(role):
		news.insert(0, "%s leaves the team." % staff[role]["name"])
		staff.erase(role)


# ------------------------------------------------------------------ academies and scouts

## The scout at your next race: {idx, scout, days_total, days_done, scores}. Rolled when the race week starts.
func prepare_scouts() -> void:
	_expire_academy()
	if series_idx > 1:
		scout_now = {}
		return
	if not scout_now.is_empty() and int(scout_now["days_done"]) < int(scout_now["days_total"]):
		return                                                  # a scout who stays for a second day is still here
	scout_now = {}
	if race_log.size() < 2:
		return                                                  # nobody comes until you have a couple of races behind you
	var r := _rng_for_round()
	r.seed += 4242
	if r.randf() > clampf(0.14 + reputation * 0.0065, 0.14, 0.75):
		return
	var idx := Academy.pick_academy(reputation, r)
	scout_now = {"idx": idx, "scout": Academy.scout_name(r), "days_total": 1 + (1 if r.randf() < 0.4 else 0), "days_done": 0, "scores": []}
	news.insert(0, "A scout from %s will be watching your next race." % Academy.get_academy(idx)["name"])


func academy_member() -> bool:
	return not academy.is_empty()


func _dev_gain(gain: float) -> float:
	return gain * float(academy["dev"]) if (academy_member() and gain > 0.0) else gain


func _race_ctx(order: Array[Dictionary], extra: Dictionary, pos: int, finished: bool) -> Dictionary:
	var names: Array = []
	for o in order:
		names.append(o["name"])
	return {"pos": pos, "finished": finished, "names": names, "me": driver_name, "best_lap": float(extra.get("best_lap", -1.0)),
		"field_best": float(extra.get("field_best", -1.0)), "lap_times": extra.get("lap_times", []), "penalty_s": float(extra.get("penalty_s", 0.0))}


## A scout's verdict after the days he stayed: a firm offer, a conditional one with objectives, or nothing.
func _scout_report(ctx: Dictionary, exp_pos: int) -> void:
	if scout_now.is_empty():
		return
	var score := Academy.impression(ctx, exp_pos)
	scout_now["scores"].append(score)
	scout_now["days_done"] = int(scout_now["days_done"]) + 1
	var a := Academy.get_academy(int(scout_now["idx"]))
	scout_log.insert(0, "%s (%s): %s" % [scout_now["scout"], a["name"], "impressed" if score >= float(a["demand"]) else ("watching" if score >= float(a["demand"]) - 14.0 else "not convinced")])
	if int(scout_now["days_done"]) < int(scout_now["days_total"]):
		news.insert(0, "The %s scout is staying for another day." % a["name"])
		return
	var total := 0.0
	for x in scout_now["scores"]:
		total += float(x)
	var avg := total / float(scout_now["scores"].size())
	var idx := int(scout_now["idx"])
	scout_now = {}
	if academy.get("idx", -1) == idx:
		news.insert(0, "Your own academy's scout reports back: keep it up.")
		return
	for o in academy_offers:
		if int(o["idx"]) == idx:
			return
	var need: float = a["demand"]
	if avg >= need + 10.0:
		_firm_offer(idx, "They loved what they saw.")
	elif avg >= need - 14.0:
		_conditional_offer(idx, need - avg, ctx, exp_pos)
	else:
		news.insert(0, "%s were not convinced this time. Reputation and results bring them back." % a["name"])


func _firm_offer(idx: int, why: String) -> void:
	academy_offers.append({"idx": idx, "years": 2, "expires": weeks_passed + 6, "why": why})
	news.insert(0, "%s offer you a place in their academy! You have a few weeks to decide." % Academy.get_academy(idx)["name"])


## Conditions to meet, all in one race, before the academy makes an official offer. A bigger gap means more of them.
func _conditional_offer(idx: int, gap: float, ctx: Dictionary, exp_pos: int) -> void:
	for c in conditional:
		if int(c["idx"]) == idx:
			return
	var r := _rng_for_round()
	r.seed += idx * 31 + race_log.size()
	var count := 1 + (1 if gap > 6.0 else 0) + (1 if gap > 11.0 else 0)
	var kinds: Array[String] = ["finish", "beat", "pace", "consistent", "clean"]
	for i in range(kinds.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var tmp := kinds[i]
		kinds[i] = kinds[j]
		kinds[j] = tmp
	var objs: Array = []
	for k in kinds:
		if objs.size() >= count:
			break
		match k:
			"finish":
				objs.append({"kind": "finish", "n": maxi(exp_pos - 1 - (1 if gap > 9.0 else 0), 1)})
			"beat":
				var rival := _rival_above()
				if rival != "":
					objs.append({"kind": "beat", "name": rival})
			"pace":
				objs.append({"kind": "pace", "pct": snappedf(clampf(1.3 - gap * 0.04, 0.5, 1.4), 0.1)})
			"consistent":
				objs.append({"kind": "consistent", "pct": snappedf(clampf(2.0 - gap * 0.05, 1.0, 2.2), 0.1)})
			"clean":
				objs.append({"kind": "clean"})
	if objs.is_empty():
		objs.append({"kind": "finish", "n": maxi(exp_pos - 1, 1)})
	conditional.append({"idx": idx, "objectives": objs, "races_left": 3, "born": race_log.size()})
	news.insert(0, "%s want to see more: meet their objectives (all in one race, within 3 races) and they will make an official offer." % Academy.get_academy(idx)["name"])


## A driver a little better than you this season: someone to beat.
func _rival_above() -> String:
	var ranked := field.duplicate()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return performance(a) > performance(b))
	for i in ranked.size():
		if ranked[i]["is_player"]:
			return String(ranked[maxi(i - 1, 0)]["driver"]) if i > 0 else String(ranked[mini(1, ranked.size() - 1)]["driver"])
	return ""


func _check_conditionals(ctx: Dictionary) -> void:
	for i in range(conditional.size() - 1, -1, -1):
		var c: Dictionary = conditional[i]
		if int(c["born"]) >= race_log.size():
			continue                                            # offered after this very race: it counts from the next one
		var all_met := true
		for o in c["objectives"]:
			if not Academy.is_met(o, ctx):
				all_met = false
		var name: String = Academy.get_academy(int(c["idx"]))["name"]
		if all_met:
			conditional.remove_at(i)
			_firm_offer(int(c["idx"]), "You met every objective.")
		else:
			c["races_left"] = int(c["races_left"]) - 1
			if int(c["races_left"]) <= 0:
				conditional.remove_at(i)
				news.insert(0, "%s's conditions lapsed: they have moved on." % name)


func _expire_academy() -> void:
	for i in range(academy_offers.size() - 1, -1, -1):
		if weeks_passed > int(academy_offers[i]["expires"]):
			news.insert(0, "The offer from %s has expired." % Academy.get_academy(int(academy_offers[i]["idx"]))["name"])
			academy_offers.remove_at(i)


func weeks_left(offer: Dictionary) -> int:
	return maxi(int(offer["expires"]) - weeks_passed, 0)


func accept_academy(i: int) -> String:
	if i < 0 or i >= academy_offers.size():
		return "That offer is gone."
	var idx := int(academy_offers[i]["idx"])
	var a := Academy.get_academy(idx)
	academy = {"idx": idx, "team": a["team"], "name": a["name"], "dev": a["dev"], "stipend": a["stipend"], "since": season}
	reputation = clampf(reputation + 2.0 + float(4 - idx) * 1.5, 0.0, 100.0)
	academy_offers.clear()
	for k in range(conditional.size() - 1, -1, -1):
		if int(conditional[k]["idx"]) == idx:
			conditional.remove_at(k)
	news.insert(0, "You joined the %s: development x%.2f and $%s per race." % [a["name"], float(a["dev"]), fmt_money(int(a["stipend"]))])
	return ""


func decline_academy(i: int) -> void:
	if i >= 0 and i < academy_offers.size():
		news.insert(0, "You turned down %s." % Academy.get_academy(int(academy_offers[i]["idx"]))["name"])
		academy_offers.remove_at(i)


func leave_academy() -> void:
	if academy_member():
		news.insert(0, "You left the %s." % academy["name"])
		academy = {}
		reputation = clampf(reputation - 2.0, 0.0, 100.0)


# ------------------------------------------------------------------ pre-race strategy

## Chance the team accepts the driver's strategy: reputation, role in the team and rating decide how much weight you carry.
func strategy_influence() -> float:
	var role := String(contract.get("role", "Driver"))
	var bonus := 0.0
	if role.contains("Lead driver"):
		bonus = 0.24
	elif role == "Driver":
		bonus = 0.08
	elif role.contains("Lead rookie"):
		bonus = 0.03
	return clampf(0.10 + 0.40 * reputation / 100.0 + bonus + 0.12 * (rating - 55.0) / 45.0 + 0.02 * (season - 1) + 0.16 * (rapport - 50.0) / 50.0, 0.08, 0.92)


static func rapport_label(v: float) -> String:
	if v >= 75.0:
		return "Trusted"
	if v >= 55.0:
		return "Good"
	if v >= 35.0:
		return "Strained"
	return "Broken"


## How willing the team is to run a detailed plan from the driver: the usual say in decisions, less for extra stops, skipping
## the compound rule, bold targets and pace calls. Returns {chance, notes}.
func plan_assessment(plan: Dictionary, dry: bool) -> Dictionary:
	var chance := strategy_influence()
	var notes: Array[String] = []
	var stops: Array = plan.get("stops", [])
	if stops.size() > 1:
		chance -= 0.05 * float(stops.size() - 1)
		notes.append("Extra stops: the team dislikes losing track position (-%d%%)." % int(5 * (stops.size() - 1)))
	if stops.is_empty() and dry:
		chance -= 0.20
		notes.append("No stop means the +10 s compound penalty (-20%).")
	var exp_pos := expected_position()
	var target := int(plan.get("target", 0))
	if target > 0 and exp_pos - target >= 2:
		var pen := minf(0.05 * float(exp_pos - target - 1), 0.2)
		chance -= pen
		notes.append("P%d is well above the car's P%d (-%d%%)." % [target, exp_pos, int(pen * 100.0)])
	var calls: Array = plan.get("pace", [])
	if not calls.is_empty():
		chance -= 0.03 * float(calls.size())
		notes.append("Pace calls: the principal likes to make those (-%d%%)." % (3 * calls.size()))
	return {"chance": clampf(chance, 0.05, 0.92), "notes": notes}


## The full strategy meeting. Accepted outright, or the team keeps your stops and tyres but runs its own pace calls, or it says no.
func propose_strategy_plan(plan: Dictionary, dry: bool, roll := -1.0) -> Dictionary:
	var a := plan_assessment(plan, dry)
	var chance: float = a["chance"]
	var r := roll if roll >= 0.0 else randf()
	var tp: Dictionary = staff.get("principal", Staff.default_member("principal"))
	var stops: Array = plan.get("stops", [])
	var first_lap := int(stops[0]["lap"]) if not stops.is_empty() else -1
	if r <= chance:
		strategy = plan.duplicate(true)
		strategy["accepted"] = true
		strategy["pit_lap"] = first_lap
		return {"status": "accepted", "chance": chance, "message": "%s: Alright, we'll go with your plan." % tp["name"]}
	if r <= chance + 0.15 and (not plan.get("pace", []).is_empty() or int(plan.get("target", 0)) > 0):
		strategy = {"start": plan["start"], "stops": stops.duplicate(true), "accepted": true, "partial": true, "pit_lap": first_lap}
		return {"status": "partial", "chance": chance, "message": "%s: We'll take your stops and tyres, but the pace and targets are ours." % tp["name"]}
	strategy = {"start": TyreState.Compound.MEDIUM, "accepted": false}
	return {"status": "rejected", "chance": chance, "message": "%s: Thanks, but we're running our own strategy. Medium tyres to start." % tp["name"]}


func propose_strategy(start: int, pit_lap: int, roll := -1.0) -> Dictionary:
	var chance := strategy_influence()
	var r := roll if roll >= 0.0 else randf()
	var tp: Dictionary = staff.get("principal", Staff.default_member("principal"))
	if r <= chance:
		strategy = {"start": start, "pit_lap": pit_lap, "accepted": true}
		return {"accepted": true, "chance": chance, "message": "%s: Alright, we'll go with your plan." % tp["name"]}
	strategy = {"start": TyreState.Compound.MEDIUM, "accepted": false}
	return {"accepted": false, "chance": chance, "message": "%s: Thanks, but we're running our own strategy. Medium tyres to start." % tp["name"]}


# ------------------------------------------------------------------ race results

## `order`: finishing order, each {name, finished, is_player}. Awards points/money/credits, updates the player,
## advances the calendar. `extra`: {best_lap, penalty_s, licence_lost, tp_orders, tp_followed, laps, circuit, stops}.
func record_race(order: Array[Dictionary], extra := {}) -> Dictionary:
	var s := series()
	var pos := order.size()
	var finished := false
	var team_pts := 0
	var me := player_entry()
	for i in order.size():
		var o: Dictionary = order[i]
		var pts := SeriesData.POINTS[i] if (i < SeriesData.POINTS.size() and o["finished"]) else 0
		points[o["name"]] = int(points.get(o["name"], 0)) + pts
		for fe in field:
			if fe["driver"] == o["name"] and fe["team"] == me.get("team", ""):
				team_pts += pts
		if o["is_player"]:
			pos = i + 1
			finished = o["finished"]
	var exp_pos := expected_position()
	var pts_gained := SeriesData.POINTS[pos - 1] if (pos <= SeriesData.POINTS.size() and finished) else 0
	var prize := int(float(s["prize"]) * (1.0 - float(pos - 1) / float(order.size()) * 0.9) * (1.0 if finished else 0.3))
	var pay := int(float(contract["salary"]) / float(s["rounds"]))
	var wages := staff_cost_per_race()
	money += prize + pay - wages
	# Team credits: the team's results (both cars) plus following the principal's instructions.
	var base_credit := float(s["prize"]) * 0.5
	var team_credit := int(base_credit * (0.3 + 1.1 * float(team_pts) / 43.0) * (0.85 + 0.30 * rapport / 100.0) / 100.0) * 100
	var orders := int(extra.get("tp_orders", 0))
	var followed := int(extra.get("tp_followed", 0))
	var obey_bonus := 0
	if orders > 0:
		obey_bonus = int(base_credit * 0.25 * float(followed) / float(orders) / 100.0) * 100
	credits += team_credit + obey_bonus
	var delta := float(exp_pos - pos)
	reputation = clampf(reputation + clampf(delta * 1.3, -3.0, 4.5) + (2.0 if pos == 1 and finished else 0.0), 0.0, 100.0)
	rating = clampf(rating + _dev_gain(clampf(delta * 0.18, -0.3, 0.6)), 30.0, 98.0)
	var ctx := _race_ctx(order, extra, pos, finished)
	_check_conditionals(ctx)
	_scout_report(ctx, exp_pos)
	if academy_member():
		money += int(academy["stipend"])
		rating = clampf(rating + 0.35 * (float(academy["dev"]) - 1.0), 30.0, 98.0)
	weeks_passed += 1
	form = clampf(form * 0.7 + delta * 0.012, -0.08, 0.08)
	# Relationship with the principal: following his calls builds trust, refusing costs it (less if you were proved right).
	var refused := int(extra.get("tp_refused", 0))
	var rap := 2.0 * float(followed) - 4.0 * float(refused)
	if refused > 0:
		rap += (1.5 if delta > 0.5 else (-1.0 if delta < -0.5 else 0.0)) * float(refused)
	var plan_total := int(extra.get("plan_total", 0))
	var plan_met := int(extra.get("plan_met", 0))
	rap += 2.0 * float(plan_met) - 1.5 * float(plan_total - plan_met)
	rap += clampf(delta * 0.4, -1.5, 1.5)
	rap += (50.0 - rapport) * 0.04
	var rap0 := rapport
	rapport = clampf(rapport + rap, 0.0, 100.0)
	if absf(rapport - rap0) >= 0.5:
		news.insert(0, "Relationship with the principal: %s (%+.0f)." % [rapport_label(rapport), rapport - rap0])
	if plan_met > 0:
		credits += int(base_credit * 0.08 * float(plan_met) / 100.0) * 100
	var lost := int(extra.get("licence_lost", 0))
	if lost > 0:
		licence -= lost
		reputation = clampf(reputation - 0.5 * lost, 0.0, 100.0)
		news.insert(0, "Stewards: %d licence point(s) deducted (%d left)." % [lost, maxi(licence, 0)])
		if licence <= 0:
			licence = 12
			news.insert(0, "Licence points exhausted: a $%s fine and a damaged reputation." % fmt_money(int(s["prize"]) / 2))
			money -= int(s["prize"]) / 2
			reputation = clampf(reputation - 6.0, 0.0, 100.0)
	results.append({"venue": venue(), "pos": pos, "pts": pts_gained, "finished": finished})
	race_log.append({"season": season, "series": s["short"], "round": round_idx + 1, "venue": venue(), "pos": pos, "of": order.size(),
		"pts": pts_gained, "finished": finished, "best_lap": float(extra.get("best_lap", -1.0)), "penalty_s": float(extra.get("penalty_s", 0.0)),
		"laps": int(extra.get("laps", 0)), "stops": int(extra.get("stops", 0)), "team": contract["team"]})
	news.insert(0, "Round %d, %s: P%d (+%d pts). Prize and salary $%s. Team earned %s credits. Reputation %s." % [
		round_idx + 1, venue(), pos, pts_gained, fmt_money(prize + pay), fmt_money(team_credit + obey_bonus), "up" if delta > 0.5 else ("down" if delta < -0.5 else "steady")])
	round_idx += 1
	week_step = 0
	practice_bonus = 0.0
	strategy = {}
	if round_idx >= int(s["rounds"]):
		_end_season()
	return {"pos": pos, "points": pts_gained, "prize": prize, "pay": pay, "expected": exp_pos, "credits": team_credit,
		"obey_bonus": obey_bonus, "orders": orders, "followed": followed, "wages": wages, "refused": refused, "rapport": rapport}


func standings_table() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for e in field:
		rows.append({"name": e["driver"], "team": e["team"], "color": e["color"], "is_player": e["is_player"],
			"points": int(points.get(e["driver"], 0))})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["points"] != b["points"]:
			return a["points"] > b["points"]
		return String(a["name"]) < String(b["name"]))
	return rows


func team_table() -> Array[Dictionary]:
	var by := {}
	for r in standings_table():
		var t: String = r["team"]
		if not by.has(t):
			by[t] = {"name": t, "team": t, "color": r["color"], "is_player": false, "points": 0}
		by[t]["points"] += int(r["points"])
		if r["is_player"]:
			by[t]["is_player"] = true
	var rows: Array[Dictionary] = []
	for t in by:
		rows.append(by[t])
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["points"] > b["points"])
	return rows


func player_standing() -> int:
	var t := standings_table()
	for i in t.size():
		if t[i]["is_player"]:
			return i + 1
	return t.size()


## Career totals for the history screen.
func totals() -> Dictionary:
	var wins := 0
	var podiums := 0
	var pts := 0
	var best := 99
	for r in race_log:
		if r["finished"] and int(r["pos"]) == 1:
			wins += 1
		if r["finished"] and int(r["pos"]) <= 3:
			podiums += 1
		pts += int(r["pts"])
		if r["finished"]:
			best = mini(best, int(r["pos"]))
	return {"races": race_log.size(), "wins": wins, "podiums": podiums, "points": pts, "best": best if best < 99 else 0}


# ------------------------------------------------------------------ development

func training_cost() -> int:
	return int(float(series()["salary"]) * 0.08 / 100.0) * 100


func can_train() -> bool:
	return phase == "hub" and week_step == 0 and trained_round != round_idx + season * 100 and money >= training_cost()


func train() -> bool:
	if not can_train():
		return false
	money -= training_cost()
	rating = clampf(rating + _dev_gain(1.8 * (1.0 - rating / 110.0)), 30.0, 98.0)
	trained_round = round_idx + season * 100
	news.insert(0, "Simulator week: rating is now %.1f." % rating)
	return true


# ------------------------------------------------------------------ season end, offers, negotiation

func _end_season() -> void:
	phase = "season_end"
	var table := standings_table()
	var pos := player_standing()
	var champion: String = table[0]["name"]
	if pos == 1:
		reputation = clampf(reputation + 8.0, 0.0, 100.0)
	elif pos <= 3:
		reputation = clampf(reputation + 4.0, 0.0, 100.0)
	history.append({"season": season, "series": series()["short"], "team": contract["team"], "pos": pos,
		"points": int(points.get(driver_name, 0)), "champion": champion})
	contract["years_left"] = int(contract["years_left"]) - 1
	news.insert(0, "Season %d over: P%d in %s. Champion: %s." % [season, pos, series()["short"], champion])
	generate_offers()


func _offer_salary(series_i: int, qn: float) -> int:
	var base := float(SeriesData.series(series_i)["salary"])
	return int(base * (0.55 + 0.35 * qn + 0.4 * reputation / 100.0) / 1000.0) * 1000


func buyout_cost() -> int:
	return int(0.3 * float(contract["salary"]) * maxi(int(contract["years_left"]), 0) / 1000.0) * 1000


func generate_offers() -> void:
	offers.clear()
	failed_talks.clear()
	var pos := player_standing()
	# 1. Our own team: stay (if under contract) or renewal talks.
	var me := player_entry()
	var qn_me: float = me.get("qn", 0.3)
	if int(contract["years_left"]) > 0:
		offers.append({"team": contract["team"], "color": me.get("color", "#ffffff"), "series_idx": series_idx, "qn": qn_me,
			"car": me.get("car", 0.9), "salary": int(contract["salary"]), "years": int(contract["years_left"]), "role": contract["role"],
			"objective": "Honour the contract", "kind": "stay"})
	else:
		offers.append({"team": contract["team"], "color": me.get("color", "#ffffff"), "series_idx": series_idx, "qn": qn_me,
			"car": me.get("car", 0.9), "salary": _offer_salary(series_idx, qn_me), "years": 2, "role": "Lead driver" if pos <= 3 else "Driver",
			"objective": "Finish in the top %d" % maxi(pos - 1, 2), "kind": "renew"})
	# 2. Other teams in this series that rate us.
	var reach := 0.30 + reputation / 100.0 * 0.85 + (0.2 if pos <= 3 else 0.0)
	var teams: Array = SeriesData.TEAMS[series_idx]
	for i in teams.size():
		if teams[i][0] == contract["team"]:
			continue
		var qn := SeriesData.team_qn(series_idx, i)
		if qn <= reach and offers.size() < 4:
			offers.append({"team": teams[i][0], "color": teams[i][1], "series_idx": series_idx, "qn": qn, "car": SeriesData.team_car(series_idx, i),
				"salary": _offer_salary(series_idx, qn), "years": 1 + (i % 3), "role": "Lead driver" if qn < reach - 0.3 else "Driver",
				"objective": "Finish in the top %d" % clampi(8 - i + 2, 2, 6), "kind": "move"})
	# 3. Promotion: a team in the next series.
	if series_idx < SeriesData.SERIES.size() - 1:
		var nxt := SeriesData.series(series_idx + 1)
		if pos <= 3 or reputation >= float(nxt["promote_rep"]):
			var reach_up := 0.15 + (reputation - float(nxt["promote_rep"])) / 100.0 * 0.9 + (0.2 if pos == 1 else (0.1 if pos <= 3 else 0.0))
			var up: Array = SeriesData.TEAMS[series_idx + 1]
			var added := 0
			for i in range(up.size() - 1, -1, -1):             # worst teams first
				var qn := SeriesData.team_qn(series_idx + 1, i)
				if qn <= reach_up + 0.2 and added < 2:
					offers.append({"team": up[i][0], "color": up[i][1], "series_idx": series_idx + 1, "qn": qn, "car": SeriesData.team_car(series_idx + 1, i),
						"salary": _offer_salary(series_idx + 1, qn), "years": 2, "role": "Rookie in %s" % nxt["short"],
						"objective": "Learn and score points", "kind": "promotion"})
					added += 1
	if academy_member() and series_idx < SeriesData.SERIES.size() - 1:       # the academy's feeder team wants you
		var nxt_i := series_idx + 1
		var ai := int(academy["idx"])
		var tm: Array = SeriesData.TEAMS[nxt_i][ai]
		var have := false
		for o in offers:
			if o["team"] == tm[0]:
				have = true
		if not have and (pos <= 5 or reputation >= 25.0):
			var qn2 := SeriesData.team_qn(nxt_i, ai)
			offers.append({"team": tm[0], "color": tm[1], "series_idx": nxt_i, "qn": qn2, "car": SeriesData.team_car(nxt_i, ai), "salary": int(float(_offer_salary(nxt_i, qn2)) * 1.1 / 1000.0) * 1000,
				"years": 2, "role": "Academy graduate", "objective": "Repay the academy's faith", "kind": "promotion"})
	while offers.size() > 5:                       # keep the screen readable: drop the least relevant transfers first
		var drop := -1
		for i in offers.size():
			if offers[i]["kind"] == "move":
				drop = i
		if drop < 0:
			break
		offers.remove_at(drop)
	phase = "offers"


func negotiation_ceiling(offer: Dictionary, years: int) -> int:
	var pos := player_standing()
	var leverage := clampf(reputation / 100.0 * 0.6 + rating / 100.0 * 0.3 + (0.15 if pos <= 3 else 0.0), 0.0, 1.0)
	var c := float(offer["salary"]) * (0.85 + 0.55 * leverage) * (1.04 - 0.03 * years) * (1.0 + 0.05 * (rapport - 50.0) / 50.0)
	return int(maxf(c, float(offer["salary"]) * 1.03) / 1000.0) * 1000      # there is always a little room


## Probability (0..1) that this ask is accepted. The negotiation screen shows it live, and negotiate() rolls against it,
## so what you see is what you get: 100% at the offered salary, ~55% at the team's limit, falling to 0 just beyond it.
func acceptance_chance(offer: Dictionary, ask: int, years: int) -> float:
	if offer["kind"] == "stay" or ask <= int(offer["salary"]):
		return 1.0
	var base := float(offer["salary"])
	var ceiling := float(negotiation_ceiling(offer, years))
	if float(ask) <= ceiling:
		return clampf(1.0 - 0.45 * (float(ask) - base) / maxf(ceiling - base, 1.0), 0.55, 1.0)
	return clampf(0.55 - (float(ask) - ceiling) / ceiling * 5.0, 0.0, 0.55)


## ask: salary per season the player requests. `roll` (0..1) is the dice; -1 draws one.
## Returns {status: accepted|counter|rejected|withdrawn, salary, years, chance, message}.
func negotiate(offer: Dictionary, ask: int, years: int, roll := -1.0) -> Dictionary:
	var chance := acceptance_chance(offer, ask, years)
	if offer["kind"] == "stay":
		return {"status": "accepted", "salary": offer["salary"], "years": offer["years"], "chance": 1.0, "message": "Business as usual."}
	if ask <= int(offer["salary"]):
		return {"status": "accepted", "salary": offer["salary"], "years": years, "chance": 1.0, "message": "Deal. We're delighted to have you."}
	if roll < 0.0:
		roll = randf()
	if roll <= chance:
		return {"status": "accepted", "salary": ask, "years": years, "chance": chance, "message": "That's a stretch, but you've earned it. Welcome."}
	if chance > 0.0 and roll <= chance + 0.3:
		var ceiling := negotiation_ceiling(offer, years)
		var mid := int((int(offer["salary"]) + ask) / 2000.0) * 1000
		var counter := mini(mid, ceiling)
		return {"status": "counter", "salary": counter, "years": years, "chance": chance,
			"message": "We can't go that high. Our offer is $%s for %d year(s)." % [fmt_money(counter), years]}
	failed_talks[offer["team"]] = int(failed_talks.get(offer["team"], 0)) + 1
	if int(failed_talks[offer["team"]]) >= 2:
		return {"status": "withdrawn", "salary": 0, "years": 0, "chance": chance, "message": "That's not realistic. We're withdrawing our offer."}
	return {"status": "rejected", "salary": 0, "years": years, "chance": chance, "message": "No. That's beyond what we can justify. One more try, and we walk."}


## Sign the chosen deal and roll into the next season.
func sign(offer: Dictionary, salary: int, years: int) -> bool:
	var moving: bool = offer["team"] != contract["team"]
	if moving and int(contract["years_left"]) > 0:
		var cost := buyout_cost()
		if money < cost:
			return false
		money -= cost
		news.insert(0, "Paid a $%s buy-out to leave %s." % [fmt_money(cost), contract["team"]])
	if moving:
		upgrades = {"engine": 0, "aero": 0, "chassis": 0}        # the upgrades belong to the team you leave
		credits = 4000 + int(float(SeriesData.series(offer["series_idx"])["prize"]) * 0.2)
	contract = {"team": offer["team"], "years_left": years, "salary": salary, "role": offer["role"]}
	series_idx = offer["series_idx"]
	season += 1
	round_idx = 0
	week_step = 0
	phase = "hub"
	offers.clear()
	build_field()
	news.insert(0, "Season %d: %s with %s (%s), $%s/season for %d year(s)." % [
		season, driver_name, contract["team"], series()["short"], fmt_money(salary), years])
	return true


static func fmt_money(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0:
			out += ","
		out += s[i]
	return ("-" if v < 0 else "") + out


# ------------------------------------------------------------------ saving

func to_dict() -> Dictionary:
	return {"driver_name": driver_name, "rating": rating, "reputation": reputation, "money": money, "season": season,
		"series_idx": series_idx, "round_idx": round_idx, "contract": contract, "points": points, "results": results,
		"history": history, "news": news, "phase": phase, "offers": offers, "trained_round": trained_round,
		"credits": credits, "week_step": week_step, "staff": staff, "upgrades": upgrades, "form": form, "licence": licence,
		"practice_bonus": practice_bonus, "practiced_round": practiced_round, "race_log": race_log, "strategy": strategy, "rapport": rapport, "academy": academy, "academy_offers": academy_offers, "conditional": conditional, "scout_now": scout_now, "scout_log": scout_log, "weeks_passed": weeks_passed, "quali_round": quali_round, "quali_grid": quali_grid, "quali_pos": quali_pos, "quali_time": quali_time}


static func from_dict(d: Dictionary) -> Career:
	var c := Career.new()
	c.driver_name = d.get("driver_name", "Rookie")
	c.rating = float(d.get("rating", 60.0))
	c.reputation = float(d.get("reputation", 18.0))
	c.money = int(d.get("money", 0))
	c.credits = int(d.get("credits", 0))
	c.season = int(d.get("season", 1))
	c.series_idx = int(d.get("series_idx", 0))
	c.round_idx = int(d.get("round_idx", 0))
	c.week_step = int(d.get("week_step", 0))
	c.contract = d.get("contract", {})
	c.phase = d.get("phase", "hub")
	c.trained_round = int(d.get("trained_round", -1))
	c.form = float(d.get("form", 0.0))
	c.rapport = float(d.get("rapport", 55.0))
	c.quali_round = int(d.get("quali_round", -1))
	c.academy = d.get("academy", {})
	c.academy_offers = d.get("academy_offers", [])
	c.conditional = d.get("conditional", [])
	c.scout_now = d.get("scout_now", {})
	for sl in d.get("scout_log", []):
		c.scout_log.append(String(sl))
	c.weeks_passed = int(d.get("weeks_passed", 0))
	c.quali_grid = d.get("quali_grid", [])
	c.quali_pos = int(d.get("quali_pos", 0))
	c.quali_time = float(d.get("quali_time", -1.0))
	c.licence = int(d.get("licence", 12))
	c.practice_bonus = float(d.get("practice_bonus", 0.0))
	c.practiced_round = int(d.get("practiced_round", -1))
	var st: Dictionary = d.get("staff", {})
	for r in st:
		c.staff[r] = st[r]
	var up: Dictionary = d.get("upgrades", {})
	for k in ["engine", "aero", "chassis"]:
		c.upgrades[k] = int(up.get(k, 0))
	c.strategy = d.get("strategy", {})
	for h in d.get("history", []):
		c.history.append(h)
	for n in d.get("news", []):
		c.news.append(String(n))
	for r in d.get("results", []):
		c.results.append(r)
	for r in d.get("race_log", []):
		c.race_log.append(r)
	for o in d.get("offers", []):
		c.offers.append(o)
	c.build_field()                       # deterministic from series/season/contract
	c.points = d.get("points", {})
	for k in c.points:
		c.points[k] = int(c.points[k])
	return c


func save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(to_dict()))


static func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


static func load_saved() -> Career:
	if not has_save():
		return null
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return from_dict(parsed)


static func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
