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
var chemistry := 55.0            # team chemistry with the engineers and crew, 0..100: following the team strategy builds it
var last_strategy: Array = []    # the last race's strategy report lines
var licence := 12                # licence points; lose them all and you miss a race
var practice_bonus := 0.0        # grip bonus for the next race from a good practice session
var practiced_round := -1
var quali_round := -1                # round id (round_idx + season * 100) that has been qualified
var quali_grid: Array = []           # driver names, fastest first
var quali_pos := 0
var quali_time := -1.0
var quali_rows: Array = []           # the last qualifying timesheet: {name, time, is_player, color}
var strategy := {}               # agreed race strategy {start, pit_lap, accepted}
var academy := {}                # the F1 academy you belong to: {idx, team, name, dev, stipend, since}
var academy_offers: Array = []   # firm offers {idx, years, expires, why}
var conditional: Array = []      # conditional offers {idx, objectives, races_left, born}
var scout_now := {}              # the scout at your next/current race
var scout_log: Array[String] = []
var weeks_passed := 0            # absolute week counter (offers expire after a number of weeks)
var peers: Array = []            # kids you raced in karting: {name, skill (0..100), rel} - they turn up in the single-seater fields
var skills := {}                 # driving skills carried over from the junior career (shown on the hub)
var start_age := 17              # age in the first season (16 for karting graduates)
var potential := -1.0            # hidden ceiling 0..100 (carried from karting; otherwise derived from the name)
var personal_sponsor := {}       # {name, per_race}: your own backer, paid every race
var profile_done := {}           # profile action -> round id (round_idx + season * 100) or season it was last used


# ------------------------------------------------------------------ weekend formats, parts, team-mate, fans, agent, achievements

const SPRINT_POINTS: Array[int] = [10, 8, 6, 5, 4, 3, 2, 1]
const SPRINT_REVERSE := 8                  # the top eight from qualifying start the sprint in reverse order
const PART_ALLOC := 2                      # engines and gearboxes per season before grid penalties
const PART_PENALTY := {"engine": 5, "gearbox": 3}
const PART_LIFE := {"engine": 2.4, "gearbox": 2.8}   # races a part lasts (wear 1.0)

var sprint_round := -1           # round id whose sprint has been run
var sprint_pos := 0
var fans := 2000
var mate_relation := 0.0         # -100 .. 100
var h2h := {"quali_me": 0, "quali_them": 0, "race_me": 0, "race_them": 0}   # this season against your team-mate
var achievements: Array = []
var new_achievements: Array = [] # unlocked by the last race (shown on the results / hub until seen)
var pending_interview := {}      # {question, answers} waiting on the hub after a race
var agent := {}                  # {name, cut, skill}
var parts := {"engine": {"wear": 0.0, "used": 1}, "gearbox": {"wear": 0.0, "used": 1}}
var grid_penalty := 0            # places for the next race
var wins_row := 0


func has_sprint() -> bool:
	return series_idx < 2


func sprint_done() -> bool:
	return sprint_round == _round_id()


## The sprint grid: qualifying order with the top eight reversed.
func sprint_grid(specs: Array[Dictionary]) -> Array[Dictionary]:
	var n := mini(SPRINT_REVERSE, specs.size())
	var top := specs.slice(0, n)
	top.reverse()
	var out: Array[Dictionary] = []
	out.assign(top + specs.slice(n))
	return out


func sprint_laps(level: int) -> int:
	return maxi(2, int(round(float(Circuits.laps_for(circuit_for_round(), int(series()["laps"]), level)) * 0.6)))


## Records the sprint: its own (smaller) points, a little prize money and reputation; the round goes on to the feature race.
func record_sprint(order: Array[Dictionary], extra := {}) -> Dictionary:
	var pos := order.size()
	var finished := false
	for i in order.size():
		var o: Dictionary = order[i]
		var pts := SPRINT_POINTS[i] if (i < SPRINT_POINTS.size() and o["finished"]) else 0
		points[o["name"]] = int(points.get(o["name"], 0)) + pts
		if o["is_player"]:
			pos = i + 1
			finished = o["finished"]
	var gained := SPRINT_POINTS[pos - 1] if (finished and pos <= SPRINT_POINTS.size()) else 0
	grid_penalty = 0
	_update_h2h(order)
	var prize := int(float(series()["prize"]) * 0.25 * (1.0 - float(pos - 1) / float(order.size())) * (1.0 if finished else 0.3))
	money += prize
	reputation = clampf(reputation + (1.0 if pos <= 3 and finished else 0.0) + (0.6 if pos == 1 and finished else 0.0), 0.0, 100.0)
	fans += _fan_gain(pos, finished, 0.4)
	sprint_round = _round_id()
	sprint_pos = pos
	_wear_parts(0.5)
	var fl := String(extra.get("fastest_name", ""))
	news.insert(0, "Sprint at %s: P%d (+%d pts)%s." % [venue(), pos, gained, ", fastest lap" if fl == driver_name else ""])
	var ach := _check_achievements(pos, finished, extra, order.size())
	return {"pos": pos, "points": gained, "prize": prize, "pay": 0, "expected": expected_position(), "sprint": true, "achievements": ach}


## Fastest lap: one point if the driver who set it finished in the points.
func _fastest_lap_point(order: Array[Dictionary], name: String) -> bool:
	if name == "":
		return false
	for i in mini(order.size(), SeriesData.POINTS.size()):
		if order[i]["name"] == name and order[i]["finished"]:
			points[name] = int(points.get(name, 0)) + 1
			return true
	return false


func _fan_gain(pos: int, finished: bool, scale := 1.0) -> int:
	var base: int = [2500, 15000, 60000][series_idx]
	var g := float(base) * (0.25 + reputation / 100.0) * (1.4 if pos == 1 else (1.0 if pos <= 3 else (0.4 if pos <= 8 else 0.1))) * (1.0 if finished else 0.05)
	return int(g * scale)


## Engines and gearboxes wear every race. Past the season's allocation a new one costs grid places.
func _wear_parts(race_share := 1.0) -> Array[String]:
	var out: Array[String] = []
	for k in parts:
		var p: Dictionary = parts[k]
		p["wear"] = float(p["wear"]) + race_share / float(PART_LIFE[k])
		if float(p["wear"]) >= 1.0:
			p["wear"] = 0.0
			p["used"] = int(p["used"]) + 1
			if int(p["used"]) > PART_ALLOC:
				grid_penalty += int(PART_PENALTY[k])
				out.append("New %s fitted: it's over the allocation, %d-place grid penalty next race." % [k, PART_PENALTY[k]])
			else:
				out.append("New %s fitted (%d of %d this season)." % [k, int(p["used"]), PART_ALLOC])
	for line in out:
		news.insert(0, line)
	return out


## Fit a fresh part before it wears out (more reliable, but it counts against the allocation).
func fit_new_part(k: String) -> String:
	if not parts.has(k):
		return "?"
	var p: Dictionary = parts[k]
	p["wear"] = 0.0
	p["used"] = int(p["used"]) + 1
	if int(p["used"]) > PART_ALLOC:
		grid_penalty += int(PART_PENALTY[k])
		return "Fresh %s fitted: %d-place grid penalty at the next race." % [k, PART_PENALTY[k]]
	return "Fresh %s fitted (%d of %d this season)." % [k, int(p["used"]), PART_ALLOC]


## Failure chance factor for the player's car from the parts' wear (fed into the race as `reliability`).
func car_reliability() -> float:
	var w := 0.0
	for k in parts:
		w = maxf(w, float(parts[k]["wear"]))
	return 0.35 + 1.4 * w * w


## The grid after penalties: the player drops `grid_penalty` places.
func apply_grid_penalty(specs: Array[Dictionary]) -> Array[Dictionary]:
	if grid_penalty <= 0:
		return specs
	var i := -1
	for k in specs.size():
		if specs[k]["is_player"]:
			i = k
	if i < 0:
		return specs
	var me := specs[i]
	specs.remove_at(i)
	specs.insert(mini(i + grid_penalty, specs.size()), me)
	return specs


func _update_h2h(order: Array[Dictionary]) -> void:
	var tm := teammate()
	if tm.is_empty():
		return
	var mine := -1
	var theirs := -1
	for i in order.size():
		if order[i]["is_player"]:
			mine = i
		elif order[i]["name"] == tm["driver"]:
			theirs = i
	if mine < 0 or theirs < 0:
		return
	if mine < theirs:
		h2h["race_me"] = int(h2h["race_me"]) + 1
		mate_relation = clampf(mate_relation - 1.5, -100.0, 100.0)
	else:
		h2h["race_them"] = int(h2h["race_them"]) + 1
		mate_relation = clampf(mate_relation + 0.5, -100.0, 100.0)


func h2h_score() -> float:
	var me := int(h2h["race_me"]) * 2 + int(h2h["quali_me"])
	var them := int(h2h["race_them"]) * 2 + int(h2h["quali_them"])
	return float(me - them) / maxf(float(me + them), 1.0)    # -1 .. 1


func mate_label() -> String:
	if mate_relation >= 35.0:
		return "Friends"
	if mate_relation >= 5.0:
		return "Respectful"
	if mate_relation > -25.0:
		return "Cool"
	if mate_relation > -60.0:
		return "Tense"
	return "At war"


# ---- agent: negotiates better contracts and finds sponsors, for a cut of your salary

const AGENTS: Array[Dictionary] = [
	{"name": "Dana Whitfield", "cut": 0.05, "skill": 0.35, "blurb": "Cheap and honest. Knows the junior paddock."},
	{"name": "Marco Bellandi", "cut": 0.08, "skill": 0.6, "blurb": "Well connected in F2 and F1. Tough negotiator."},
	{"name": "Sloane Ashby", "cut": 0.12, "skill": 0.85, "blurb": "Represents champions. Opens every door - at a price."},
]


func hire_agent(i: int) -> String:
	if i < 0 or i >= AGENTS.size():
		return "?"
	agent = AGENTS[i].duplicate()
	news.insert(0, "%s is now your agent (%d%% of your salary)." % [agent["name"], int(float(agent["cut"]) * 100.0)])
	return "%s will handle your contracts and sponsors." % agent["name"]


func fire_agent() -> void:
	if not agent.is_empty():
		news.insert(0, "You parted ways with %s." % agent["name"])
	agent = {}


func agent_skill() -> float:
	return float(agent.get("skill", 0.0))


# ---- achievements

func _check_achievements(pos: int, finished: bool, extra: Dictionary, field_n: int) -> Array[String]:
	var t := totals()
	var tm := teammate()
	var ctx := {"pos": pos, "finished": finished, "grid": int(extra.get("grid", 0)), "field": field_n, "wet": bool(extra.get("wet", false)),
		"fastest_lap": String(extra.get("fastest_name", "")) == driver_name, "penalty_s": float(extra.get("penalty_s", 0.0)),
		"offtrack_s": float(extra.get("offtrack_s", 99.0)), "wins_row": wins_row, "wins": int(t["wins"]), "points_total": int(t["points"]) + int(points.get(driver_name, 0)),
		"series_idx": series_idx, "fans": fans, "money": money, "academy": academy_member(), "rival_beaten": bool(extra.get("rival_beaten", false))}
	var got := Achievements.check(achievements, ctx)
	for id in got:
		new_achievements.append(id)
		news.insert(0, "Achievement unlocked: %s." % Achievements.title_of(id))
	return got


# ------------------------------------------------------------------ the driver's profile and personal actions

func age() -> int:
	return start_age + season - 1


func true_potential() -> float:
	if potential >= 0.0:
		return potential
	return 72.0 + float(abs(hash(driver_name)) % 2300) / 100.0


func _round_id() -> int:
	return round_idx + season * 100


const PROFILE_ACTIONS := {
	"media": {"name": "Media day", "blurb": "Interviews and a press conference. Good results make good stories; a bad week makes awkward ones.", "per": "round"},
	"fans": {"name": "Fan and charity event", "blurb": "Signing session and a hospital visit. Costs you a little money, wins hearts and the crew's respect.", "per": "round"},
	"sponsor": {"name": "Look for a personal sponsor", "blurb": "Your own backer, paid every race. Reputation and results decide who takes your calls.", "per": "round"},
	"raise": {"name": "Ask the team for a pay rise", "blurb": "Once a season. Works if you're beating expectations and the principal rates you; a refusal hurts your rapport.", "per": "season"},
	"lead": {"name": "Ask for lead-driver status", "blurb": "Once a season, in two-car teams. You need to be ahead of your team-mate and on good terms with the principal.", "per": "season"},
}


func fans_cost() -> int:
	return int(float(series()["salary"]) * 0.03 / 100.0) * 100


## "" when the action can be used now, else the reason it can't.
func profile_ok(key: String) -> String:
	if phase != "hub":
		return "Only during the season."
	var per := String(PROFILE_ACTIONS[key]["per"])
	var stamp := _round_id() if per == "round" else season
	if int(profile_done.get(key, -1)) == stamp:
		return "Already done this %s." % ("round" if per == "round" else "season")
	match key:
		"fans":
			if money < fans_cost():
				return "You need $%s." % fmt_money(fans_cost())
		"sponsor":
			if not personal_sponsor.is_empty() and float(personal_sponsor.get("tier", 0)) >= 2:
				return "You already have a top personal sponsor."
		"raise":
			if results.size() < 2:
				return "Race a couple of rounds first."
		"lead":
			if per_team() < 2:
				return "Only in two-car teams."
			if String(contract.get("role", "")).contains("Lead"):
				return "You are already the lead driver."
	return ""


func profile_action(key: String, roll := -1.0) -> Dictionary:
	var why := profile_ok(key)
	if why != "":
		return {"ok": false, "message": why}
	var per := String(PROFILE_ACTIONS[key]["per"])
	profile_done[key] = _round_id() if per == "round" else season
	if roll < 0.0:
		roll = randf()
	var tp_name := String(staff.get("principal", Staff.default_member("principal"))["name"])
	match key:
		"media":
			var good := form > -0.01 or (not results.is_empty() and int(results[results.size() - 1]["pos"]) <= 3)
			if roll < (0.12 if good else 0.30):
				reputation = clampf(reputation - 1.0, 0.0, 100.0)
				return {"ok": false, "message": "A clumsy answer about your team-mate made the headlines. Reputation -1."}
			var g := 1.0 + (1.5 if good else 0.4) + reputation / 100.0
			reputation = clampf(reputation + g, 0.0, 100.0)
			return {"ok": true, "message": "Media day went well: reputation +%.1f." % g}
		"fans":
			money -= fans_cost()
			reputation = clampf(reputation + 1.2, 0.0, 100.0)
			chemistry = clampf(chemistry + 2.5, 0.0, 100.0)
			return {"ok": true, "message": "The fans loved it and the crew noticed: reputation +1.2, team chemistry +2.5 (cost $%s)." % fmt_money(fans_cost())}
		"sponsor":
			var tier := 0
			var chance := clampf(0.15 + reputation / 110.0 + form * 2.0 + float(fans) / 4000000.0 + 0.2 * agent_skill(), 0.08, 0.9)
			if roll > chance:
				return {"ok": false, "message": "No deal this time. Results and reputation (%d) open doors." % int(reputation)}
			tier = 2 if reputation >= 55.0 else (1 if reputation >= 30.0 else 0)
			var brands := [["Local Garage", "Energy Drink", "Watchmaker"], ["Sportswear", "Telecom", "Airline"], ["Bank", "Luxury Cars", "Global Tech"]]
			var per_race := int(float(series()["salary"]) * [0.04, 0.08, 0.14][tier] * (1.0 + 0.3 * agent_skill() + minf(float(fans) / 2000000.0, 0.5)) / 100.0) * 100
			if not personal_sponsor.is_empty() and per_race <= int(personal_sponsor.get("per_race", 0)):
				return {"ok": false, "message": "%s offered less than %s already pays you." % [brands[tier][int(roll * 100.0) % 3], personal_sponsor["name"]]}
			personal_sponsor = {"name": "%s %s" % [SeriesData.DRIVER_NAMES[abs(hash(driver_name + str(season))) % SeriesData.DRIVER_NAMES.size()].get_slice(" ", 1), brands[tier][int(roll * 1000.0) % 3]], "per_race": per_race, "tier": tier}
			news.insert(0, "Personal sponsor: %s, $%s every race." % [personal_sponsor["name"], fmt_money(per_race)])
			return {"ok": true, "message": "%s will back you: $%s every race." % [personal_sponsor["name"], fmt_money(per_race)]}
		"raise":
			var ahead := float(expected_position() - player_standing())
			var chance := clampf(0.25 + ahead * 0.08 + (rapport - 50.0) / 150.0 + (reputation - 30.0) / 200.0, 0.05, 0.85)
			if roll > chance:
				rapport = clampf(rapport - 5.0, 0.0, 100.0)
				return {"ok": false, "message": "%s: \"Earn it on track first.\" Rapport -5. (Chance was %d%%.)" % [tp_name, int(chance * 100.0)]}
			var old := int(contract["salary"])
			contract["salary"] = maxi(int(float(old) * 1.15 / 1000.0) * 1000, old + 5000)
			news.insert(0, "Pay rise: $%s a season." % fmt_money(int(contract["salary"])))
			return {"ok": true, "message": "%s agrees: your salary goes from $%s to $%s a season." % [tp_name, fmt_money(old), fmt_money(int(contract["salary"]))]}
		"lead":
			var tm := teammate()
			var mine := int(points.get(driver_name, 0))
			var theirs := int(points.get(tm.get("driver", ""), 0))
			var chance := clampf(0.15 + float(mine - theirs) / 40.0 + (rapport - 50.0) / 120.0, 0.0, 0.9)
			if mine <= theirs:
				chance = 0.0
			if roll > chance:
				rapport = clampf(rapport - 3.0, 0.0, 100.0)
				return {"ok": false, "message": "%s: \"Not while %s is ahead of you or level.\" Rapport -3." % [tp_name, String(tm.get("driver", "your team-mate"))] if mine <= theirs else
					"%s isn't ready to change the team's order yet. Rapport -3. (Chance was %d%%.)" % [tp_name, int(chance * 100.0)]}
			contract["role"] = "Lead driver"
			news.insert(0, "%s is now the team's lead driver." % driver_name)
			return {"ok": true, "message": "You are now %s's lead driver: the team gives your strategy calls more weight, and the lead car is yours from the next race." % contract["team"]}
	return {"ok": false, "message": "?"}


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
		"salary": 0, "years": 1, "role": "Independent entry", "objective": "Impress the scouts", "kind": "start", "independent": true})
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


# ------------------------------------------------------------------ the driver world: everyone in F3, F2 and F1
# Every seat in all three series has a driver who ages, improves or declines, retires, gets promoted and changes teams
# between seasons (`_run_market`). The field of your series is built from it.

const RETIRE_AGE := 40           # the end of the road: retirement is forced at this age

var world := {}                  # "0".."2" -> {"team_i:seat": {name, skill, age, from}}


## Hang up the helmet: the career goes into the Hall of Fame (the save is removed by the caller).
func retire() -> Dictionary:
	var entry := HallOfFame.from_career(self)
	HallOfFame.add(entry)
	return entry


func must_retire() -> bool:
	return age() >= RETIRE_AGE
var market_log: Array = []       # the last off-season's moves (shown at the start of the season)


func _seat_key(team_i: int, seat: int) -> String:
	return "%d:%d" % [team_i, seat]


func _all_world_names() -> Array:
	var out: Array = [driver_name]
	for si in world:
		for k in world[si]:
			out.append(world[si][k]["name"])
	return out


func _fresh_name(rng: RandomNumberGenerator) -> String:
	var taken := _all_world_names()
	for nm in SeriesData.DRIVER_NAMES:
		if not taken.has(nm) and rng.randf() < 0.5:
			return nm
	for tries in 60:
		var nm := "%s %s" % [Academy.FIRST[rng.randi() % Academy.FIRST.size()], Academy.LAST[rng.randi() % Academy.LAST.size()]]
		if not taken.has(nm):
			return nm
	return "Driver %d" % rng.randi_range(100, 999)


func _ensure_world() -> void:
	if not world.is_empty():
		return
	for si in 3:
		var rng := RandomNumberGenerator.new()
		rng.seed = si * 7919 + season * 104729
		var teams: Array = SeriesData.TEAMS[si]
		var per := int(SeriesData.series(si).get("per_team", 1))
		var seats := {}
		world[str(si)] = seats
		for i in teams.size():
			var qn := SeriesData.team_qn(si, i)
			for seat in per:
				var age_lo: int = [17, 19, 21][si]
				var age_hi: int = [21, 25, 35][si]
				seats[_seat_key(i, seat)] = {"name": _fresh_name(rng), "skill": clampf(0.38 + qn * 0.42 + si * 0.06 + rng.randf_range(-0.1, 0.1) - seat * 0.04, 0.15, 0.97),
					"age": rng.randi_range(age_lo, age_hi), "from": ""}
	# The kids from karting take seats in the series their talent has reached.
	var slot := {}
	for pr in peers:
		var tier := clampi(int(float(season - 1) / 2.0 + (float(pr["skill"]) - 55.0) / 20.0), 0, 2)
		var seats: Dictionary = world[str(tier)]
		var keys := seats.keys()
		var k := int(slot.get(tier, keys.size() - 1))
		if k < 0:
			continue
		seats[keys[k]] = {"name": String(pr["name"]), "skill": clampf(float(pr["skill"]) / 100.0 + tier * 0.04, 0.3, 0.95), "age": start_age + season - 1, "from": "karting"}
		slot[tier] = k - 2


func build_field() -> void:
	field.clear()
	_ensure_world()
	var rng := RandomNumberGenerator.new()
	rng.seed = series_idx * 7919 + season * 104729
	var teams: Array = SeriesData.TEAMS[series_idx]
	var seats: Dictionary = world[str(series_idx)]
	for i in teams.size():
		var q := SeriesData.team_car(series_idx, i) + rng.randf_range(-0.012, 0.012)
		var qn := clampf((q - 0.865) / 0.175, 0.0, 1.0)
		for seat in per_team():
			var d: Dictionary = seats.get(_seat_key(i, seat), {"name": "Reserve %d%d" % [i, seat], "skill": 0.4, "age": 20})
			field.append({"team": teams[i][0], "color": teams[i][1], "car": q, "qn": qn, "seat": seat,
				"driver": String(d["name"]) if d["name"] != driver_name else String(d["name"]) + " Jr", "skill": float(d["skill"]), "age": int(d["age"]), "is_player": false})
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


## Season over: everyone ages a year and develops, some retire, the best are promoted, a few change teams, rookies fill
## the gaps. The moves go into `market_log` and the news.
func _run_market() -> void:
	_ensure_world()
	var rng := RandomNumberGenerator.new()
	rng.seed = season * 6151 + abs(hash(driver_name))
	var log: Array[String] = []
	var vacant := {"0": [], "1": [], "2": []}
	# 1. Age and development: young drivers improve, the late twenties hold, the thirties decline.
	for si in world:
		for k in world[si]:
			var d: Dictionary = world[si][k]
			d["age"] = int(d["age"]) + 1
			var a := int(d["age"])
			var g := rng.randf_range(0.03, 0.09) * (1.0 - float(d["skill"])) if a <= 25 else (rng.randf_range(-0.01, 0.015) if a <= 31 else -rng.randf_range(0.01, 0.035))
			d["skill"] = clampf(float(d["skill"]) + g, 0.15, 0.97)
	# 2. Retirements: F1 veterans in their mid-thirties, and juniors who never made it.
	for si in world:
		for k in world[si].keys():
			var d: Dictionary = world[si][k]
			var a := int(d["age"])
			var p := 0.0
			if si == "2":
				p = clampf(float(a - 31) * 0.2 + (0.2 if float(d["skill"]) < 0.62 else 0.0), 0.0, 0.95)
			elif a >= (23 if si == "0" else 27):
				p = 0.25 + float(a - (23 if si == "0" else 27)) * 0.15
			if a >= 39:
				p = 1.0
			if rng.randf() < p:
				log.append("%s retires at %d (%s)." % [d["name"], a, SeriesData.series(int(si))["short"]])
				world[si].erase(k)
				vacant[si].append(k)
	# 3. Promotions: the strongest juniors step up into the vacancies, or push out the weakest driver above them.
	for si in [1, 0]:
		var lower: Dictionary = world[str(si)]
		var upper: Dictionary = world[str(si + 1)]
		var score := {}
		for k in lower:
			score[k] = _season_score(si, lower[k], rng)
		var ranked := lower.keys()
		ranked.sort_custom(func(a: String, b: String) -> bool: return float(score[a]) > float(score[b]))
		var up_short := String(SeriesData.series(si + 1)["short"])
		var moved := 0
		for k in ranked:
			if moved >= 3:
				break
			var d: Dictionary = lower[k]
			var seat := ""
			if not vacant[str(si + 1)].is_empty():
				seat = vacant[str(si + 1)].pop_front()
			else:
				var weakest := ""
				for uk in upper:
					if weakest == "" or float(upper[uk]["skill"]) < float(upper[weakest]["skill"]):
						weakest = uk
				if weakest == "" or float(d["skill"]) < float(upper[weakest]["skill"]) + 0.04:
					continue
				seat = weakest
				var out: Dictionary = upper[weakest]
				log.append("%s loses their %s seat at %s." % [out["name"], up_short, SeriesData.TEAMS[si + 1][int(weakest.get_slice(":", 0))][0]])
				if int(out["age"]) < 30:
					lower[k] = out                         # drops a series to rebuild, in the promoted driver's old seat
					log.append("%s drops back to %s." % [out["name"], SeriesData.series(si)["short"]])
				else:
					lower.erase(k)
					vacant[str(si)].append(k)
					log.append("%s retires." % out["name"])
			if lower.has(k) and lower[k] == d:
				lower.erase(k)
				vacant[str(si)].append(k)
			upper[seat] = d
			log.append("%s is promoted to %s with %s." % [d["name"], up_short, SeriesData.TEAMS[si + 1][int(seat.get_slice(":", 0))][0]])
			moved += 1
	# 4. Transfers inside each series: a driver much better than their car moves up the grid, swapping seats.
	for si in world:
		var seats: Dictionary = world[si]
		for k in seats.keys():
			if not seats.has(k):
				continue
			var d: Dictionary = seats[k]
			var ti := int(k.get_slice(":", 0))
			var deserve := int(round((1.0 - float(d["skill"])) * float(SeriesData.TEAMS[int(si)].size() - 1)))
			if ti - deserve >= 2 and rng.randf() < 0.5:
				var target := _seat_key(maxi(deserve, 0), int(k.get_slice(":", 1)))
				if seats.has(target) and target != k and float(seats[target]["skill"]) < float(d["skill"]):
					var other: Dictionary = seats[target]
					seats[target] = d
					seats[k] = other
					log.append("%s moves from %s to %s." % [d["name"], SeriesData.TEAMS[int(si)][ti][0], SeriesData.TEAMS[int(si)][maxi(deserve, 0)][0]])
	# 5. Fill every empty seat: from the series below (best available), rookies in F3.
	for si in [2, 1, 0]:
		var teams: Array = SeriesData.TEAMS[si]
		var per := int(SeriesData.series(si).get("per_team", 1))
		for i in teams.size():
			for seat in per:
				var key := _seat_key(i, seat)
				if world[str(si)].has(key):
					continue
				if si > 0 and not world[str(si - 1)].is_empty():
					var best := ""
					for lk in world[str(si - 1)]:
						if best == "" or float(world[str(si - 1)][lk]["skill"]) > float(world[str(si - 1)][best]["skill"]):
							best = lk
					var d: Dictionary = world[str(si - 1)][best]
					world[str(si - 1)].erase(best)
					world[str(si)][key] = d
					log.append("%s steps up to %s with %s." % [d["name"], SeriesData.series(si)["short"], teams[i][0]])
				else:
					var nm := _fresh_name(rng)
					world[str(si)][key] = {"name": nm, "skill": rng.randf_range(0.38, 0.64), "age": rng.randi_range(16, 18), "from": ""}
					log.append("Rookie %s joins %s in F3." % [nm, teams[i][0]])
	# Seats emptied in the lower series by step-ups are filled on the next pass of the loop (F2 then F3).
	for si in [1, 0]:
		var teams: Array = SeriesData.TEAMS[si]
		var per := int(SeriesData.series(si).get("per_team", 1))
		for i in teams.size():
			for seat in per:
				var key := _seat_key(i, seat)
				if not world[str(si)].has(key):
					var nm := _fresh_name(rng)
					world[str(si)][key] = {"name": nm, "skill": rng.randf_range(0.3, 0.58) + si * 0.08, "age": rng.randi_range(17, 20) + si * 2, "from": ""}
					log.append("Newcomer %s takes a %s seat with %s." % [nm, SeriesData.series(si)["short"], teams[i][0]])
	market_log = log
	for line in log.slice(0, 6):
		news.insert(0, "Market: " + line)


## How a driver's season looked (for promotions): real points in your series, simulated form elsewhere.
func _season_score(si: int, d: Dictionary, rng: RandomNumberGenerator) -> float:
	if si == series_idx and points.has(d["name"]):
		return float(points[d["name"]]) / 100.0 + float(d["skill"]) * 0.3
	return float(d["skill"]) + rng.randf_range(-0.05, 0.05)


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


## In-race weather changes for this round (the same every time it is asked).
func weather_changes_for_round() -> Array:
	var r := _rng_for_round()
	r.seed = r.seed + 4441
	return WeatherSystem.make_forecast(weather_for_round(), r, 0.3)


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
		var crew := crew_mult() if mine else 1.0
		specs.append({"name": e["driver"], "color": Color(String(e["color"])), "is_player": e["is_player"], "team": e["team"],
			"ai_skill": 0.86 + 0.12 * float(e["skill"]),
			"power": float(s["power"]) * (0.92 + 0.16 * qn) * pm, "grip": float(s["grip"]) * (0.97 + 0.06 * qn) * gm,
			"downforce": float(s["downforce"]) * (0.95 + 0.10 * qn) * dm,
			"pace": performance(e) * 100.0 + r.randf_range(-4.0, 4.0), "pit_mult": crew})
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pace"] > b["pace"])
	if quali_round == round_idx + season * 100 and not quali_grid.is_empty():
		specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return quali_grid.find(a["name"]) < quali_grid.find(b["name"]))
	return specs


func race_config(level := 0, sprint := false) -> Dictionary:
	var s := series()
	var circ := circuit_for_round()
	var specs := grid_specs()
	if sprint:
		specs = sprint_grid(specs)
	specs = apply_grid_penalty(specs)
	for sp in specs:
		if sp["is_player"]:
			sp["reliability"] = car_reliability()
	var cfg := {"mode": "career", "grid": specs, "laps": sprint_laps(level) if sprint else Circuits.laps_for(circ, int(s["laps"]), level),
		"weather": weather_for_round(), "weather_changes": weather_changes_for_round(), "circuit": circ, "venue": venue(), "strategy": strategy.duplicate(),
		"series": s["name"] + (" - Sprint" if sprint else (" - Feature race" if has_sprint() else "")), "round": round_idx + 1, "rounds": s["rounds"],
		"sprint": sprint, "rubber": 0.5 if sprint else 0.7}
	if sprint:
		cfg["no_pits"] = true                     # a sprint is flat out on one set: no mandatory stop
		cfg["strategy"] = {"start": TyreState.Compound.MEDIUM}
	return cfg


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


## The other drivers in qualifying: how their lap compares with the reference (your car driven by the AI). Stable for a round.
func quali_rivals() -> Array:
	var r := _rng_for_round()
	r.seed += 77
	var specs := grid_specs()
	var mean := 0.0
	for s in specs:
		mean += float(s["pace"])
	mean /= maxf(float(specs.size()), 1.0)
	var out: Array = []
	for s in specs:
		var rel := 1.0 - (float(s["pace"]) - mean) * QUALI_PACE_W + r.randfn(0.0, 0.0035)
		if not s["is_player"]:
			out.append({"name": s["name"], "color": (s["color"] as Color).to_html(false), "rel": rel * QUALI_PAR})
	return out


## Turn the session into a grid: your best lap against the times the others set (`rival_times`: name -> best lap, as shown
## live in the session). Without them the field's times come from its pace around `par` (the reference lap).
func apply_quali(best_lap: float, par: float, rival_times := {}) -> Dictionary:
	var rows: Array = []
	var colors := {}
	for rv in quali_rivals():
		colors[rv["name"]] = rv["color"]
		var t: float = float(rival_times[rv["name"]]) if rival_times.has(rv["name"]) else par * float(rv["rel"])
		rows.append({"name": rv["name"], "time": t, "is_player": false, "color": rv["color"]})
	rows.append({"name": driver_name, "time": best_lap if best_lap > 0.0 else 9999.0, "is_player": true, "color": String(player_entry().get("color", "#ffffff"))})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["time"] < b["time"])
	quali_grid = rows.map(func(x: Dictionary) -> String: return x["name"])
	quali_rows = rows.duplicate(true)
	quali_round = round_idx + season * 100
	quali_time = best_lap
	quali_pos = 1
	for i in rows.size():
		if rows[i]["is_player"]:
			quali_pos = i + 1
	var tm := teammate()
	if not tm.is_empty():
		var them := quali_grid.find(tm["driver"])
		if them >= 0:
			if quali_pos - 1 < them:
				h2h["quali_me"] = int(h2h["quali_me"]) + 1
			else:
				h2h["quali_them"] = int(h2h["quali_them"]) + 1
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
	return clampf(0.10 + 0.40 * reputation / 100.0 + bonus + 0.12 * (rating - 55.0) / 45.0 + 0.02 * (season - 1) + 0.16 * (rapport - 50.0) / 50.0
		+ 0.06 * (chemistry - 50.0) / 50.0, 0.08, 0.92)


static func chemistry_label(v: float) -> String:
	if v >= 80.0:
		return "One team"
	if v >= 62.0:
		return "Close"
	if v >= 45.0:
		return "Working"
	if v >= 28.0:
		return "Strained"
	return "Broken"


## The pit crew works faster for a driver they trust: 0.92 (fast) .. 1.08 (slow) on stop times.
func crew_mult() -> float:
	return clampf(1.0 - (chemistry - 55.0) / 45.0 * 0.08, 0.92, 1.08)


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
	if bool(extra.get("sprint", false)):
		return record_sprint(order, extra)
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
	var fl_name := String(extra.get("fastest_name", ""))
	if _fastest_lap_point(order, fl_name) and fl_name == driver_name:
		pts_gained += 1
	var prize := int(float(s["prize"]) * (1.0 - float(pos - 1) / float(order.size()) * 0.9) * (1.0 if finished else 0.3))
	var pay := int(float(contract["salary"]) / float(s["rounds"]) * (1.0 - float(agent.get("cut", 0.0))))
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
	if not personal_sponsor.is_empty():
		money += int(personal_sponsor["per_race"])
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
	# Team chemistry: did the driver race the team's strategy? Each kept call builds it, each broken one costs it.
	var sn := int(extra.get("strat_n", 0))
	var so := int(extra.get("strat_ok", 0))
	last_strategy = extra.get("strat_log", [])
	var chem0 := chemistry
	if sn > 0:
		var share := float(so) / float(sn)
		chemistry += (share - 0.6) * 14.0 + (2.0 if share >= 0.999 else 0.0)
	chemistry += 2.0 * float(followed) - 3.0 * float(refused)
	chemistry += (55.0 - chemistry) * 0.03
	chemistry = clampf(chemistry, 0.0, 100.0)
	if absf(chemistry - chem0) >= 0.5:
		news.insert(0, "Team chemistry: %s (%+.0f)%s." % [chemistry_label(chemistry), chemistry - chem0,
			(", %d of %d strategy calls kept" % [so, sn]) if sn > 0 else ""])
	var aw := int(extra.get("appeals_won", 0))
	var al := int(extra.get("appeals_lost", 0))
	if aw > 0:
		reputation = clampf(reputation + 0.4 * aw, 0.0, 100.0)
		news.insert(0, "Stewards upheld %d appeal(s): the penalty came off." % aw)
	if al > 0:
		var fine := int(int(s["prize"]) * 0.05 / 100.0) * 100 * al
		money -= fine
		news.insert(0, "Stewards rejected %d appeal(s): a $%s fine for wasting their time." % [al, fmt_money(fine)])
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
	# Weekend extras: grid penalty used up, parts wear, team-mate head-to-head, fans, the interview, achievements.
	grid_penalty = 0
	var part_lines := _wear_parts(1.0)
	_update_h2h(order)
	wins_row = wins_row + 1 if (finished and pos == 1) else 0
	var fan_gain := _fan_gain(pos, finished)
	fans += fan_gain
	var tm := teammate()
	var mate_ahead := false
	for o in order:
		if o["is_player"]:
			break
		if not tm.is_empty() and o["name"] == tm["driver"]:
			mate_ahead = true
	pending_interview = Interview.make({"pos": pos, "expected": exp_pos, "finished": finished, "teammate": tm.get("driver", ""), "mate_ahead": mate_ahead,
		"team": contract["team"], "penalty_s": float(extra.get("penalty_s", 0.0)), "won": finished and pos == 1, "wet": bool(extra.get("wet", false))}, race_log.size() * 31 + season)
	results.append({"venue": venue(), "pos": pos, "pts": pts_gained, "finished": finished})
	race_log.append({"season": season, "series": s["short"], "round": round_idx + 1, "venue": venue(), "pos": pos, "of": order.size(),
		"pts": pts_gained, "finished": finished, "best_lap": float(extra.get("best_lap", -1.0)), "penalty_s": float(extra.get("penalty_s", 0.0)),
		"laps": int(extra.get("laps", 0)), "stops": int(extra.get("stops", 0)), "team": contract["team"]})
	news.insert(0, "Round %d, %s: P%d (+%d pts). Prize and salary $%s. Team earned %s credits. Reputation %s." % [
		round_idx + 1, venue(), pos, pts_gained, fmt_money(prize + pay), fmt_money(team_credit + obey_bonus), "up" if delta > 0.5 else ("down" if delta < -0.5 else "steady")])
	var ach := _check_achievements(pos, finished, extra, order.size())
	round_idx += 1
	week_step = 0
	practice_bonus = 0.0
	strategy = {}
	if round_idx >= int(s["rounds"]):
		_end_season()
	return {"pos": pos, "points": pts_gained, "prize": prize, "pay": pay, "expected": exp_pos, "credits": team_credit,
		"obey_bonus": obey_bonus, "orders": orders, "followed": followed, "wages": wages, "refused": refused, "rapport": rapport,
		"strat_n": sn, "strat_ok": so, "chemistry": chemistry, "chem_delta": chemistry - chem0, "fans": fan_gain, "fastest_lap": fl_name == driver_name,
		"parts": part_lines, "achievements": ach}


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
		"points": int(points.get(driver_name, 0)), "champion": champion, "h2h": h2h.duplicate(), "mate": teammate().get("driver", ""), "fans": fans})
	if pos == 1 and Achievements.unlock(achievements, "title"):
		new_achievements.append("title")
	if not teammate().is_empty() and int(h2h["race_me"]) > int(h2h["race_them"]) and Achievements.unlock(achievements, "teammate_season"):
		new_achievements.append("teammate_season")
	if not teammate().is_empty():
		news.insert(0, "Season head-to-head with %s: races %d-%d, qualifying %d-%d." % [teammate()["driver"], h2h["race_me"], h2h["race_them"], h2h["quali_me"], h2h["quali_them"]])
	h2h = {"quali_me": 0, "quali_them": 0, "race_me": 0, "race_them": 0}
	parts = {"engine": {"wear": 0.0, "used": 1}, "gearbox": {"wear": 0.0, "used": 1}}
	grid_penalty = 0
	_run_market()
	# You age too: from 31 the edge starts to go, a little more each year.
	if age() >= 31:
		var loss := float(age() - 30) * 0.5
		rating = clampf(rating - loss, 30.0, 98.0)
		news.insert(0, "At %d the reflexes aren't quite what they were: rating -%.1f." % [age(), loss])
	if age() >= RETIRE_AGE - 1:
		news.insert(0, "You turn %d next season. It may be time to think about retirement." % (age() + 1))
	contract["years_left"] = int(contract["years_left"]) - 1
	news.insert(0, "Season %d over: P%d in %s. Champion: %s." % [season, pos, series()["short"], champion])
	generate_offers()


func _offer_salary(series_i: int, qn: float) -> int:
	var base := float(SeriesData.series(series_i)["salary"])
	return int(base * (0.55 + 0.35 * qn + 0.4 * reputation / 100.0) * (1.0 + 0.15 * agent_skill()) / 1000.0) * 1000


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
	var reach := 0.30 + reputation / 100.0 * 0.85 + (0.2 if pos <= 3 else 0.0) + 0.15 * agent_skill()     # a good agent gets you into better cars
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
			var reach_up := 0.15 + (reputation - float(nxt["promote_rep"])) / 100.0 * 0.9 + (0.2 if pos == 1 else (0.1 if pos <= 3 else 0.0)) + 0.12 * agent_skill()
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
	var leverage := clampf(reputation / 100.0 * 0.6 + rating / 100.0 * 0.3 + (0.15 if pos <= 3 else 0.0) + 0.25 * agent_skill(), 0.0, 1.2)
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
		"practice_bonus": practice_bonus, "practiced_round": practiced_round, "race_log": race_log, "strategy": strategy, "rapport": rapport, "academy": academy, "academy_offers": academy_offers, "conditional": conditional, "scout_now": scout_now, "scout_log": scout_log, "weeks_passed": weeks_passed, "quali_round": quali_round, "quali_grid": quali_grid, "quali_pos": quali_pos, "quali_time": quali_time, "quali_rows": quali_rows, "chemistry": chemistry, "last_strategy": last_strategy, "peers": peers, "skills": skills,
		"start_age": start_age, "potential": potential, "personal_sponsor": personal_sponsor, "profile_done": profile_done,
		"sprint_round": sprint_round, "sprint_pos": sprint_pos, "fans": fans, "mate_relation": mate_relation, "h2h": h2h, "achievements": achievements,
		"new_achievements": new_achievements, "pending_interview": pending_interview, "agent": agent, "parts": parts, "grid_penalty": grid_penalty, "wins_row": wins_row,
		"world": world, "market_log": market_log}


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
	c.quali_rows = d.get("quali_rows", [])
	c.chemistry = float(d.get("chemistry", 55.0))
	c.last_strategy = d.get("last_strategy", [])
	c.peers = d.get("peers", [])
	c.skills = d.get("skills", {})
	c.start_age = int(d.get("start_age", 17))
	c.potential = float(d.get("potential", -1.0))
	c.personal_sponsor = d.get("personal_sponsor", {})
	c.profile_done = d.get("profile_done", {})
	c.sprint_round = int(d.get("sprint_round", -1))
	c.sprint_pos = int(d.get("sprint_pos", 0))
	c.fans = int(d.get("fans", 2000))
	c.mate_relation = float(d.get("mate_relation", 0.0))
	var hh: Dictionary = d.get("h2h", {})
	for k in c.h2h:
		c.h2h[k] = int(hh.get(k, 0))
	c.achievements = d.get("achievements", [])
	c.new_achievements = d.get("new_achievements", [])
	c.pending_interview = d.get("pending_interview", {})
	c.agent = d.get("agent", {})
	var pp: Dictionary = d.get("parts", {})
	for k in c.parts:
		if pp.has(k):
			c.parts[k] = {"wear": float(pp[k].get("wear", 0.0)), "used": int(pp[k].get("used", 1))}
	c.grid_penalty = int(d.get("grid_penalty", 0))
	c.wins_row = int(d.get("wins_row", 0))
	var w: Dictionary = d.get("world", {})
	for si in w:
		c.world[si] = {}
		for k in w[si]:
			var x: Dictionary = w[si][k]
			c.world[si][k] = {"name": String(x["name"]), "skill": float(x["skill"]), "age": int(x["age"]), "from": String(x.get("from", ""))}
	c.market_log = d.get("market_log", [])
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
	var f := FileAccess.open(SaveSlots.path(SAVE_PATH), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(to_dict()))


static func has_save() -> bool:
	return FileAccess.file_exists(SaveSlots.path(SAVE_PATH))


static func load_saved() -> Career:
	if not has_save():
		return null
	var f := FileAccess.open(SaveSlots.path(SAVE_PATH), FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	return from_dict(parsed)


static func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveSlots.path(SAVE_PATH)))
