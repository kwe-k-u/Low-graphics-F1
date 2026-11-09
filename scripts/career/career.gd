class_name Career
extends RefCounted
## Career mode state and rules: F3 -> F2 -> F1 across seasons, results and championship points, money,
## reputation and rating, contract offers and negotiation. Pure data + logic (no nodes), so it can be
## simulated headless (tools/career_sim.gd) and saved as JSON.

const SAVE_PATH := "user://career.json"
const WET_TYPES := [0, 1, 2, 3]   # WeatherSystem.Type: CLEAR, OVERCAST, RAIN, STORM

var driver_name := "Rookie"
var rating := 60.0               # driving skill, 0..100
var reputation := 18.0           # 0..100: opens doors
var money := 8000
var season := 1
var series_idx := 0
var round_idx := 0               # index of the NEXT race in this season
var contract := {}               # {team, years_left, salary, role}
var field: Array[Dictionary] = []     # this season's eight teams: {team, color, car, qn, driver, skill, is_player}
var points := {}                 # driver name -> championship points
var results: Array[Dictionary] = []   # the player's results this season
var history: Array[Dictionary] = []
var news: Array[String] = []
var phase := "hub"               # "hub" | "season_end" | "offers"
var offers: Array[Dictionary] = []
var failed_talks := {}           # team -> failed negotiation rounds
var trained_round := -1


# ------------------------------------------------------------------ creation

static func starting_offers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s := SeriesData.series(0)
	for i in [4, 5, 6]:                                   # three mid/low F3 teams want a rookie
		var t: Array = SeriesData.TEAMS[0][i]
		var qn := clampf((1.04 - i * 0.025 - 0.865) / 0.175, 0.0, 1.0)
		out.append({"team": t[0], "color": t[1], "series_idx": 0, "qn": qn, "car": 1.04 - i * 0.025,
			"salary": int(s["salary"] * (0.7 + 0.3 * qn) / 1000.0) * 1000, "years": 2, "role": "Lead rookie",
			"objective": "Finish in the top %d" % (8 - i + 3), "kind": "start"})
	return out


static func new_game(name: String, offer: Dictionary) -> Career:
	var c := Career.new()
	c.driver_name = name if name.strip_edges() != "" else "Rookie"
	c.contract = {"team": offer["team"], "years_left": offer["years"], "salary": offer["salary"], "role": offer["role"]}
	c.build_field()
	c.news.append("%s signs with %s for the F3 Academy season." % [c.driver_name, offer["team"]])
	return c


func series() -> Dictionary:
	return SeriesData.series(series_idx)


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
	for i in teams.size():
		var q := 1.04 - i * 0.025 + rng.randf_range(-0.012, 0.012)
		var qn := clampf((q - 0.865) / 0.175, 0.0, 1.0)
		var skill := clampf(0.38 + qn * 0.42 + series_idx * 0.06 + rng.randf_range(-0.1, 0.1), 0.15, 0.97)
		field.append({"team": teams[i][0], "color": teams[i][1], "car": q, "qn": qn,
			"driver": names[i] if names[i] != driver_name else names[i] + " Jr", "skill": skill, "is_player": false})
	var found := false
	for e in field:
		if e["team"] == contract.get("team", ""):
			e["driver"] = driver_name
			e["skill"] = rating / 100.0
			e["is_player"] = true
			found = true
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


# ------------------------------------------------------------------ race weekend

## Circuit for the next round. Season 1 starts at the Academy Ring; later seasons rotate the calendar.
func circuit_for_round() -> int:
	return (round_idx + (season - 1) * 2) % Circuits.count()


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
		specs.append({"name": e["driver"], "color": Color(String(e["color"])), "is_player": e["is_player"], "team": e["team"],
			"ai_skill": 0.86 + 0.12 * float(e["skill"]),
			"power": float(s["power"]) * (0.92 + 0.16 * qn), "grip": float(s["grip"]) * (0.97 + 0.06 * qn),
			"downforce": float(s["downforce"]) * (0.95 + 0.10 * qn),
			"pace": qn * 55.0 + float(e["skill"]) * 45.0 + r.randf_range(-4.0, 4.0)})
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pace"] > b["pace"])
	return specs


func race_config() -> Dictionary:
	var s := series()
	var circ := circuit_for_round()
	return {"mode": "career", "grid": grid_specs(), "laps": Circuits.laps_for(circ, int(s["laps"])), "weather": weather_for_round(),
		"circuit": circ, "venue": venue(),
		"series": s["name"], "round": round_idx + 1, "rounds": s["rounds"]}


func expected_position() -> int:
	var ranked := field.duplicate()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["qn"]) * 0.55 + float(a["skill"]) * 0.45 > float(b["qn"]) * 0.55 + float(b["skill"]) * 0.45)
	for i in ranked.size():
		if ranked[i]["is_player"]:
			return i + 1
	return field.size()


## `order`: finishing order, each {name, finished, is_player}. Awards points/money, updates the player, advances the calendar.
func record_race(order: Array[Dictionary]) -> Dictionary:
	var s := series()
	var pos := order.size()
	var finished := false
	for i in order.size():
		var o: Dictionary = order[i]
		var pts := SeriesData.POINTS[i] if (i < SeriesData.POINTS.size() and o["finished"]) else 0
		points[o["name"]] = int(points.get(o["name"], 0)) + pts
		if o["is_player"]:
			pos = i + 1
			finished = o["finished"]
	var exp_pos := expected_position()
	var pts_gained := SeriesData.POINTS[pos - 1] if (pos <= SeriesData.POINTS.size() and finished) else 0
	var prize := int(float(s["prize"]) * (1.0 - float(pos - 1) / float(order.size()) * 0.9) * (1.0 if finished else 0.3))
	var pay := int(float(contract["salary"]) / float(s["rounds"]))
	money += prize + pay
	var delta := float(exp_pos - pos)
	reputation = clampf(reputation + clampf(delta * 1.3, -3.0, 4.5) + (2.0 if pos == 1 and finished else 0.0), 0.0, 100.0)
	rating = clampf(rating + clampf(delta * 0.18, -0.3, 0.6), 30.0, 98.0)
	results.append({"venue": venue(), "pos": pos, "pts": pts_gained, "finished": finished})
	news.insert(0, "Round %d, %s: P%d (+%d pts). Prize and salary $%d. Reputation %s." % [
		round_idx + 1, venue(), pos, pts_gained, prize + pay, "up" if delta > 0.5 else ("down" if delta < -0.5 else "steady")])
	round_idx += 1
	if round_idx >= int(s["rounds"]):
		_end_season()
	return {"pos": pos, "points": pts_gained, "prize": prize, "pay": pay, "expected": exp_pos}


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


func player_standing() -> int:
	var t := standings_table()
	for i in t.size():
		if t[i]["is_player"]:
			return i + 1
	return t.size()


# ------------------------------------------------------------------ development

func training_cost() -> int:
	return int(float(series()["salary"]) * 0.08 / 100.0) * 100


func can_train() -> bool:
	return phase == "hub" and trained_round != round_idx + season * 100 and money >= training_cost()


func train() -> bool:
	if not can_train():
		return false
	money -= training_cost()
	rating = clampf(rating + 1.8 * (1.0 - rating / 110.0), 30.0, 98.0)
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
	var cur := series()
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
		var qn := clampf((1.04 - i * 0.025 - 0.865) / 0.175, 0.0, 1.0)
		if qn <= reach and offers.size() < 4:
			offers.append({"team": teams[i][0], "color": teams[i][1], "series_idx": series_idx, "qn": qn, "car": 1.04 - i * 0.025,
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
				var qn := clampf((1.04 - i * 0.025 - 0.865) / 0.175, 0.0, 1.0)
				if qn <= reach_up + 0.2 and added < 2:
					offers.append({"team": up[i][0], "color": up[i][1], "series_idx": series_idx + 1, "qn": qn, "car": 1.04 - i * 0.025,
						"salary": _offer_salary(series_idx + 1, qn), "years": 2, "role": "Rookie in %s" % nxt["short"],
						"objective": "Learn and score points", "kind": "promotion"})
					added += 1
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
	return int(float(offer["salary"]) * (0.85 + 0.55 * leverage) * (1.04 - 0.03 * years) / 1000.0) * 1000


## ask: salary per season the player requests. Returns {status: accepted|counter|rejected|withdrawn, salary, message}.
func negotiate(offer: Dictionary, ask: int, years: int) -> Dictionary:
	if offer["kind"] == "stay":
		return {"status": "accepted", "salary": offer["salary"], "years": offer["years"], "message": "Business as usual."}
	if ask <= int(offer["salary"]):
		return {"status": "accepted", "salary": offer["salary"], "years": years, "message": "Deal. We're delighted to have you."}
	var ceiling := negotiation_ceiling(offer, years)
	if ask <= ceiling:
		return {"status": "accepted", "salary": ask, "years": years, "message": "That's a stretch, but you've earned it. Welcome."}
	if float(ask) <= float(ceiling) * 1.12:
		return {"status": "counter", "salary": ceiling, "years": years,
			"message": "We can't go that high. Our best is $%s for %d year(s)." % [fmt_money(ceiling), years]}
	failed_talks[offer["team"]] = int(failed_talks.get(offer["team"], 0)) + 1
	if int(failed_talks[offer["team"]]) >= 2:
		return {"status": "withdrawn", "salary": 0, "years": 0, "message": "That's not realistic. We're withdrawing our offer."}
	return {"status": "rejected", "salary": 0, "years": years, "message": "That's far beyond our budget. Try again."}


## Sign the chosen deal and roll into the next season.
func sign(offer: Dictionary, salary: int, years: int) -> bool:
	var moving: bool = offer["team"] != contract["team"]
	if moving and int(contract["years_left"]) > 0:
		var cost := buyout_cost()
		if money < cost:
			return false
		money -= cost
		news.insert(0, "Paid a $%s buy-out to leave %s." % [fmt_money(cost), contract["team"]])
	contract = {"team": offer["team"], "years_left": years, "salary": salary, "role": offer["role"]}
	series_idx = offer["series_idx"]
	season += 1
	round_idx = 0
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
		"history": history, "news": news, "phase": phase, "offers": offers, "trained_round": trained_round}


static func from_dict(d: Dictionary) -> Career:
	var c := Career.new()
	c.driver_name = d.get("driver_name", "Rookie")
	c.rating = float(d.get("rating", 60.0))
	c.reputation = float(d.get("reputation", 18.0))
	c.money = int(d.get("money", 0))
	c.season = int(d.get("season", 1))
	c.series_idx = int(d.get("series_idx", 0))
	c.round_idx = int(d.get("round_idx", 0))
	c.contract = d.get("contract", {})
	c.phase = d.get("phase", "hub")
	c.trained_round = int(d.get("trained_round", -1))
	for h in d.get("history", []):
		c.history.append(h)
	for n in d.get("news", []):
		c.news.append(String(n))
	for r in d.get("results", []):
		c.results.append(r)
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
