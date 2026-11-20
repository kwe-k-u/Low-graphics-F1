class_name JuniorCareer
extends RefCounted
## The road to Formula 3: start karting at nine and grow up through cadet, junior and senior karts and Formula 4.
## Eight driving skills that you train between race weekends, a family budget (and later sponsors), the other kids you
## race and train with (friends, rivals - some of them turn up again in F3), scouts from the F1 academies and, from
## eleven, academy places with coaching and funding. At sixteen you graduate into the Formula 3 career.
## Pure data + logic (no nodes): simulated headless by tools/junior_sim.gd and saved as JSON.

const SAVE_PATH := "user://junior.json"
const START_AGE := 9
const GRADUATE_AGE := 16
const WEEKS_BETWEEN := 2           # activity weeks between two race weekends
const ACTIONS_PER_WEEK := 2

const SKILLS := {"braking": "Braking", "cornering": "Cornering", "racecraft": "Racecraft", "consistency": "Consistency",
	"wet": "Wet driving", "tyres": "Tyre care", "fitness": "Fitness", "mental": "Mental strength"}
# How much each skill counts for pace (the rest goes into the race-day dice: racecraft, consistency, mental, wet).
const PACE_W := {"braking": 0.22, "cornering": 0.30, "racecraft": 0.10, "consistency": 0.14, "wet": 0.0, "tyres": 0.08, "fitness": 0.08, "mental": 0.08}

## The ladder. `power/grip/downforce` scale the car for a playable race (karts: light, little power, no wings).
const STAGES: Array[Dictionary] = [
	{"id": "cadet", "name": "Cadet karts", "from": 9, "to": 11, "events": 5, "laps": 3, "field": 10,
		"power": 0.30, "grip": 0.78, "downforce": 0.10, "cost": [3500, 9000, 22000]},
	{"id": "junior", "name": "Junior karts", "from": 12, "to": 13, "events": 5, "laps": 3, "field": 10,
		"power": 0.38, "grip": 0.80, "downforce": 0.12, "cost": [8000, 18000, 40000]},
	{"id": "senior", "name": "Senior karts", "from": 14, "to": 14, "events": 5, "laps": 3, "field": 10,
		"power": 0.46, "grip": 0.82, "downforce": 0.15, "cost": [14000, 30000, 60000]},
	{"id": "f4", "name": "Formula 4", "from": 15, "to": 15, "events": 5, "laps": 3, "field": 10,
		"power": 0.55, "grip": 0.85, "downforce": 0.45, "cost": [40000, 75000, 120000]},
]
const LEVELS: Array[String] = ["Club championship", "National championship", "International series"]
const LEVEL_FIELD: Array[float] = [0.0, 7.0, 14.0]      # how much stronger the field is at each level (skill points)
const LEVEL_SCOUTS: Array[float] = [0.25, 0.5, 0.85]   # chance an academy scout is at an event
const POINTS: Array[int] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1]

## Activities for a week. cost in money, energy 0..100, gains per skill.
const ACTIVITIES := {
	"braking": {"name": "Braking drills", "cost": 300, "energy": 18, "gain": {"braking": 1.0, "consistency": 0.2}, "blurb": "Cones, a stopwatch and the same corner a hundred times."},
	"cornering": {"name": "Racing lines with a coach", "cost": 450, "energy": 18, "gain": {"cornering": 1.0, "tyres": 0.2}, "blurb": "Apex, exit, repeat. The coach watches every line."},
	"racecraft": {"name": "Wheel-to-wheel practice", "cost": 400, "energy": 22, "gain": {"racecraft": 1.0, "mental": 0.2}, "blurb": "Overtaking and defending against other drivers."},
	"long_runs": {"name": "Long runs", "cost": 350, "energy": 24, "gain": {"consistency": 0.8, "tyres": 0.6}, "blurb": "Thirty laps at the same pace. Boring, and it works."},
	"wet": {"name": "Wet track day", "cost": 700, "energy": 20, "gain": {"wet": 1.1, "cornering": 0.2}, "blurb": "A hired track and a water truck."},
	"fitness": {"name": "Fitness training", "cost": 120, "energy": 26, "gain": {"fitness": 1.0}, "blurb": "Neck, core and cardio. Karts hurt."},
	"mental": {"name": "Sports psychologist", "cost": 500, "energy": 8, "gain": {"mental": 1.0, "consistency": 0.2}, "blurb": "Nerves, focus, and what to do after a bad start."},
	"sim": {"name": "Simulator evenings", "cost": 80, "energy": 10, "gain": {"cornering": 0.4, "braking": 0.3, "consistency": 0.3}, "blurb": "Cheap and close to home. Not quite the real thing."},
	"friend": {"name": "Train with a friend", "cost": 150, "energy": 16, "gain": {"racecraft": 0.3}, "blurb": "Two karts, one track, a lot of laughing."},
	"rest": {"name": "Rest and school", "cost": 0, "energy": -40, "gain": {}, "blurb": "Homework, friends, sleep. Energy comes back."},
	"sponsor": {"name": "Look for a sponsor", "cost": 0, "energy": 10, "gain": {}, "blurb": "Knock on doors with a folder of results."},
	"test_day": {"name": "Open test in front of scouts", "cost": 1500, "energy": 20, "gain": {"racecraft": 0.2, "consistency": 0.2}, "blurb": "An academy runs an open test. Go fast when it counts."},
}

const KID_FIRST: Array[String] = ["Leo", "Mila", "Noah", "Zoe", "Arlo", "Nia", "Hugo", "Iris", "Kai", "Lina", "Omar", "Ruby", "Sami", "Tess", "Vito",
	"Yara", "Ezra", "Ada", "Finn", "Maya", "Jonah", "Elif", "Rafa", "Nora", "Tomas", "Aiko", "Bram", "Cleo", "Dev", "Esme"]
const KID_LAST: Array[String] = ["Okoro", "Lindgren", "Marchetti", "Varela", "Haas", "Duarte", "Kowalski", "Nyberg", "Silva", "Brennan", "Takeda", "Moreau",
	"Petrov", "Achterberg", "Cruz", "Mensah", "Dahl", "Ferreira", "Novak", "Okafor", "Rinaldi", "Sato", "Weber", "Yildiz"]
const TRAITS: Array[String] = ["friendly", "fierce", "quiet", "joker", "perfectionist", "hothead"]

var driver_name := "Kid Racer"
var age := START_AGE
var year := 1                       # seasons driven
var event_idx := 0                  # next race weekend of this season
var week := 0                       # activity week before the next event (0 .. WEEKS_BETWEEN-1)
var actions_left := ACTIONS_PER_WEEK
var level := 0                      # 0 club, 1 national, 2 international
var skills := {}
var potential := 80.0               # hidden ceiling the skills grow towards
var energy := 100.0
var motivation := 70.0
var money := 6000                   # the family's racing budget
var family_budget := 6000           # topped up each season
var sponsor := {}                   # {name, per_event}
var reputation := 5.0
var academy := {}                   # {idx, team, name, dev, since_age}
var academy_offers: Array = []      # {idx, expires (events), why}
var interest := {}                  # academy idx (as String) -> impression 0..100
var peers: Array = []               # {name, age, skill, rel, trait, met, academy, best, races, beat_you, you_beat}
var points := {}                    # this season's championship: name -> points
var field: Array = []               # this season's other drivers: {name, skill, peer}
var results: Array = []             # this season's results for you: {event, pos, of, pts, wet}
var history: Array = []             # past seasons: {year, age, stage, level, pos, of, wins, podiums}
var news: Array = []
var phase := "hub"                  # hub | season_end | graduated
var last_event := {}                # the result card of the last race weekend
var seed_v := 1


# ------------------------------------------------------------------ creation

static func new_game(name: String, seed_value := -1) -> JuniorCareer:
	var j := JuniorCareer.new()
	j.driver_name = name.strip_edges() if name.strip_edges() != "" else "Kid Racer"
	j.seed_v = seed_value if seed_value >= 0 else randi()
	var rng := RandomNumberGenerator.new()
	rng.seed = j.seed_v
	j.potential = rng.randf_range(72.0, 94.0)
	# A natural talent for two things, the rest of it is still to learn.
	var keys := SKILLS.keys()
	for k in keys:
		j.skills[k] = rng.randf_range(14.0, 24.0)
	for i in 2:
		var k: String = keys[rng.randi() % keys.size()]
		j.skills[k] = float(j.skills[k]) + rng.randf_range(8.0, 13.0)
	j._new_season()
	j.news.append("%s is nine and has a kart in the garage. The local club championship starts in a few weeks." % j.driver_name)
	return j


func stage() -> Dictionary:
	for s in STAGES:
		if age >= int(s["from"]) and age <= int(s["to"]):
			return s
	return STAGES[STAGES.size() - 1]


func championship_name() -> String:
	return "%s - %s" % [stage()["name"], LEVELS[level]]


func season_cost() -> int:
	return int(stage()["cost"][level])


func event_cost() -> int:
	return int(season_cost() / int(stage()["events"]) / 100) * 100


func rng_for(tag: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v + year * 7919 + event_idx * 104729 + week * 613 + tag
	return r


## 0..100 overall, as a team boss would rate you.
func overall() -> float:
	var t := 0.0
	for k in SKILLS:
		t += float(skills[k])
	return t / float(SKILLS.size())


func pace_rating() -> float:
	var t := 0.0
	for k in PACE_W:
		t += float(skills[k]) * float(PACE_W[k])
	return t


## The F3 career's 0..100 rating when you graduate.
func career_rating() -> float:
	return clampf(38.0 + overall() * 0.42 + pace_rating() * 0.08, 40.0, 82.0)


# ------------------------------------------------------------------ the season

func _new_season() -> void:
	var s := stage()
	var rng := rng_for(1)
	event_idx = 0
	week = 0
	actions_left = ACTIONS_PER_WEEK
	results = []
	points = {}
	money += family_budget                                 # (an academy pays your race weekends instead)
	# This season's field: a mix of kids you already know (the same age group) and new faces.
	field = []
	var n := int(s["field"]) - 1
	var known := peers.filter(func(p: Dictionary) -> bool: return absi(int(p["age"]) - age) <= 1 and int(p.get("level", 0)) == level)
	known.shuffle()
	for p in known.slice(0, mini(known.size(), n / 2)):
		field.append({"name": p["name"], "skill": float(p["skill"]), "peer": true})
	while field.size() < n:
		var nm := _kid_name(rng)
		var base := 20.0 + (age - START_AGE) * 5.0 + LEVEL_FIELD[level]
		field.append({"name": nm, "skill": clampf(base + rng.randfn(0.0, 7.0), 8.0, 95.0), "peer": false})
	for f in field:
		points[f["name"]] = 0
	points[driver_name] = 0


func _kid_name(rng: RandomNumberGenerator) -> String:
	for _i in 40:
		var nm := "%s %s" % [KID_FIRST[rng.randi() % KID_FIRST.size()], KID_LAST[rng.randi() % KID_LAST.size()]]
		if nm != driver_name and not points.has(nm) and field.filter(func(f: Dictionary) -> bool: return f["name"] == nm).is_empty() \
				and peers.filter(func(p: Dictionary) -> bool: return p["name"] == nm).is_empty():
			return nm
	return "Kid %d" % (rng.randi() % 999)


func peer(name: String) -> Dictionary:
	for p in peers:
		if p["name"] == name:
			return p
	return {}


func events_total() -> int:
	return int(stage()["events"])


func at_event() -> bool:
	return week >= WEEKS_BETWEEN


func next_venue() -> String:
	var tracks := ["Lakeside Kart Club", "Hilltop Raceway", "Old Airfield Circuit", "Riverside Karting", "Pine Valley Ring", "Seaview Kart Park",
		"Northgate Speedway", "Quarry Lane"]
	if stage()["id"] == "f4":
		tracks = ["Academy Ring", "Forest Park", "Harbour Grand Prix", "Night City Circuit", "Mountain Pass"]
	return tracks[(event_idx + year * 3) % tracks.size()]


func event_circuit() -> int:
	var fic := Circuits.fictional_indices()
	return fic[(event_idx + year) % fic.size()]


func event_wet() -> bool:
	return rng_for(3).randf() < 0.22


# ------------------------------------------------------------------ the weeks between races

func activity_ok(key: String) -> String:
	var a: Dictionary = ACTIVITIES[key]
	if at_event():
		return "It's race weekend."
	if actions_left <= 0:
		return "Nothing left this week."
	if int(a["cost"]) > money:
		return "Not enough money ($%s needed)." % fmt(int(a["cost"]))
	if int(a["energy"]) > 0 and energy < float(a["energy"]) * 0.6:
		return "Too tired: rest first."
	return ""


## Who will train with you: rivals won't.
func friend_ok(name: String) -> String:
	var p := peer(name)
	if p.is_empty():
		return "You don't know them yet."
	if float(p["rel"]) < -25.0:
		return "%s won't train with a rival." % String(name).get_slice(" ", 0)
	return activity_ok("friend")


## How quickly a skill grows: young drivers learn fast, the ceiling is your potential, an academy coaches you.
func _gain(k: String, amount: float) -> float:
	var cur := float(skills[k])
	var room := clampf((potential + 4.0 - cur) / maxf(potential, 1.0), 0.0, 1.0)
	var youth := clampf(1.25 - (age - START_AGE) * 0.05, 0.9, 1.25)
	var dev := float(academy.get("dev", 1.0))
	var fresh := clampf(0.55 + energy / 200.0, 0.55, 1.05)
	var mot := clampf(0.75 + motivation / 200.0, 0.75, 1.25)
	var g := 3.6 * amount * room * youth * dev * fresh * mot
	skills[k] = clampf(cur + g, 0.0, 100.0)
	return g


func do_activity(key: String, with_peer := "") -> String:
	var why := activity_ok(key)
	if why != "":
		return why
	var a: Dictionary = ACTIVITIES[key]
	var rng := rng_for(100 + actions_left)
	money -= int(a["cost"])
	energy = clampf(energy - float(a["energy"]), 0.0, 100.0)
	actions_left -= 1
	var out: Array[String] = []
	match key:
		"rest":
			motivation = clampf(motivation + 6.0, 0.0, 100.0)
			out.append("Rested: energy %d." % int(energy))
		"sponsor":
			var chance := clampf(0.08 + reputation / 120.0 + float(results.size()) * 0.01, 0.05, 0.75)
			if sponsor.is_empty() and rng.randf() < chance:
				var shops := ["Bakery", "Garage", "Tyre Centre", "Bike Shop", "Pizzeria", "Hardware", "Dental", "Print Works", "Electrical"]
				var per := int((300 + reputation * 40.0 + level * 400) / 50.0) * 50
				sponsor = {"name": "%s %s" % [KID_LAST[rng.randi() % KID_LAST.size()], shops[rng.randi() % shops.size()]], "per_event": per}
				out.append("%s will put their name on the kart: $%s every race weekend." % [sponsor["name"], fmt(per)])
			elif not sponsor.is_empty() and rng.randf() < chance * 0.6:
				sponsor["per_event"] = int(float(sponsor["per_event"]) * 1.25 / 50.0) * 50
				out.append("%s is pleased with you and raises the deal to $%s a weekend." % [sponsor["name"], fmt(int(sponsor["per_event"]))])
			else:
				out.append("No luck this week. Results open doors.")
		"test_day":
			var ai := Academy.pick_academy(reputation + 10.0, rng)
			var imp := clampf(pace_rating() * 0.7 + float(skills["consistency"]) * 0.3 + rng.randfn(0.0, 8.0) - (age - START_AGE) * 3.0 + 20.0, 0.0, 100.0)
			_impress(ai, imp, "an open test")
			out.append("The %s scout timed you at their open test." % Academy.get_academy(ai)["name"])
		_:
			var gains := []
			for k in a["gain"]:
				var g := _gain(k, float(a["gain"][k]))
				gains.append("%s +%.1f" % [SKILLS[k], g])
			out.append("%s: %s." % [a["name"], ", ".join(gains)])
	if with_peer != "":
		var p := peer(with_peer)
		if not p.is_empty():
			p["rel"] = clampf(float(p["rel"]) + 9.0 + rng.randf_range(0.0, 6.0), -100.0, 100.0)
			var best := String(p.get("best", "cornering"))
			var g2 := _gain(best, 0.45 + float(p["skill"]) / 200.0)
			out.append("Trained with %s, who showed you a thing or two about %s (+%.1f)." % [String(p["name"]).get_slice(" ", 0), String(SKILLS[best]).to_lower(), g2])
	if actions_left <= 0:
		_end_week()
	return " ".join(out)


func skip_week() -> void:
	if not at_event():
		_end_week()


func _end_week() -> void:
	week += 1
	actions_left = ACTIONS_PER_WEEK
	energy = clampf(energy + 22.0, 0.0, 100.0)


# ------------------------------------------------------------------ race weekends

## The grid for a playable race: you in a kart (or F4 car), the field from skills. Fastest on paper starts at the front.
func race_config() -> Dictionary:
	var s := stage()
	var rng := rng_for(5)
	var circ := event_circuit()
	var specs: Array[Dictionary] = []
	var colors := ["#e8d31c", "#2a6cff", "#d11a2a", "#18a572", "#f2701c", "#9a3bd0", "#aab0bd", "#3c4252", "#1cc8e8", "#e81c8a"]
	var kart_q := 0.96 + 0.04 * level + (0.03 if not academy.is_empty() else 0.0)
	specs.append({"name": driver_name, "color": Color(colors[0]), "is_player": true, "team": "",
		"power": float(s["power"]) * kart_q, "grip": float(s["grip"]), "downforce": float(s["downforce"]),
		"pace": pace_rating() + rng.randf_range(-6.0, 6.0), "ai_skill": 0.9})
	for i in field.size():
		var f: Dictionary = field[i]
		var sk := float(f["skill"])
		# The kids you know race you the way they are: fierce ones and hotheads dive at you, a real rival attacks you hardest.
		var pr := peer(String(f["name"]))
		var aggr := rng.randf_range(0.3, 0.7)
		var rival := ""
		if not pr.is_empty():
			aggr = {"fierce": 0.85, "hothead": 0.95, "friendly": 0.35, "quiet": 0.4, "joker": 0.55, "perfectionist": 0.5}.get(String(pr["trait"]), 0.5)
			if float(pr["rel"]) <= -25.0:
				rival = driver_name
		specs.append({"name": f["name"], "color": Color(colors[(i + 1) % colors.size()]), "is_player": false, "team": "",
			"ai_skill": clampf(0.89 + sk / 100.0 * 0.12, 0.89, 1.0), "power": float(s["power"]) * rng.randf_range(0.97, 1.02),
			"grip": float(s["grip"]), "downforce": float(s["downforce"]), "pace": sk + rng.randf_range(-6.0, 6.0),
			"aggression": aggr, "rival": rival})
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pace"] > b["pace"])
	return {"mode": "junior", "grid": specs, "laps": int(s["laps"]), "weather": 3 if event_wet() else 0, "circuit": circ,
		"venue": next_venue(), "series": championship_name(), "round": event_idx + 1, "rounds": events_total(), "no_pits": true}


## Simulated race weekend from the skills. Returns the finishing order (names).
func simulate_order() -> Array:
	var rng := rng_for(7)
	var wet := event_wet()
	var perf := {}
	var me := pace_rating() + (float(skills["wet"]) - 40.0) * 0.35 * (1.0 if wet else 0.0)
	me += rng.randfn(0.0, 9.0 - float(skills["consistency"]) * 0.05 - float(skills["mental"]) * 0.02)
	me += float(skills["racecraft"]) * 0.08 + (motivation - 60.0) * 0.04 - maxf(0.0, 40.0 - energy) * 0.12
	if not academy.is_empty():
		me += 2.0
	me += level * 0.0
	perf[driver_name] = me
	for f in field:
		perf[f["name"]] = float(f["skill"]) + rng.randfn(0.0, 8.0) + (rng.randfn(0.0, 6.0) if wet else 0.0)
	# The odd retirement: crashes and broken chains.
	var names := perf.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return float(perf[a]) > float(perf[b]))
	var crash_me := rng.randf() < clampf(0.10 - float(skills["consistency"]) / 1200.0 - float(skills["racecraft"]) / 1500.0, 0.02, 0.1)
	if crash_me:
		names.erase(driver_name)
		names.append(driver_name + "|DNF")
	return names


## Score a race weekend (played or simulated). order: names, best first; a "name|DNF" entry did not finish.
func record_event(order: Array, played := false, extra := {}) -> Dictionary:
	var rng := rng_for(11)
	var wet := event_wet()
	var pos := 0
	var finished := true
	var of := order.size()
	for i in order.size():
		var nm := String(order[i])
		var dnf := nm.ends_with("|DNF")
		nm = nm.trim_suffix("|DNF")
		if i < POINTS.size() and not dnf:
			points[nm] = int(points.get(nm, 0)) + POINTS[i]
		if nm == driver_name:
			pos = i + 1
			finished = not dnf
	var pts := POINTS[pos - 1] if finished and pos <= POINTS.size() else 0
	var lines: Array[String] = []
	var expected := _expected_pos()
	var delta := float(expected - pos) if finished else -4.0
	reputation = clampf(reputation + (0.9 + level * 0.6) * clampf(delta, -3.0, 4.0) * 0.4 + float(pts) * 0.06 * (1 + level) + (1.5 if pos == 1 else 0.0) * (1 + level), 0.0, 100.0)
	motivation = clampf(motivation + delta * 2.0 + (6.0 if pos == 1 else 0.0), 10.0, 100.0)
	energy = clampf(energy - 15.0, 0.0, 100.0)
	# Racing teaches you more than anything: racecraft and mental strength grow with every weekend.
	_gain("racecraft", 0.55 + (0.25 if played else 0.0))
	_gain("mental", 0.35 + (0.2 if pos <= 3 else 0.0))
	if wet:
		_gain("wet", 0.5)
	money -= event_cost() if academy.is_empty() else 0
	if not sponsor.is_empty():
		money += int(sponsor["per_event"])
	# The kids around you: meet new ones, rivalries with those finishing next to you.
	var met := _meet_kids(order, pos, rng)
	for m in met:
		lines.append(m)
	# Scouts.
	var scouted := ""
	if age >= 10 and rng.randf() < LEVEL_SCOUTS[level] + reputation / 400.0:
		var ai := Academy.pick_academy(reputation + level * 10.0, rng)
		var imp := clampf(50.0 + delta * 7.0 + (12.0 if pos == 1 else 0.0) + (overall() - 30.0 - (age - START_AGE) * 5.0) * 0.6 + rng.randfn(0.0, 6.0) - (25.0 if not finished else 0.0), 0.0, 100.0)
		scouted = _impress(ai, imp, "the race")
		if scouted != "":
			lines.append(scouted)
	results.append({"event": event_idx + 1, "venue": next_venue(), "pos": pos, "of": of, "pts": pts, "wet": wet, "finished": finished, "played": played})
	var wins_now := 0
	for r in results:
		if r["finished"] and int(r["pos"]) == 1:
			wins_now += 1
	for h in history:
		wins_now += int(h["wins"])
	for id in Achievements.check(achievements, {"pos": pos, "finished": finished, "wet": wet, "points_total": int(points.get(driver_name, 0)), "wins": wins_now,
			"academy": not academy.is_empty(), "money": money, "rival_beaten": _beat_rival(order, pos)}):
		lines.append("Achievement unlocked: %s." % Achievements.title_of(id))
	var res := {"pos": pos, "of": of, "pts": pts, "finished": finished, "wet": wet, "expected": expected, "venue": next_venue(), "lines": lines,
		"best_lap": float(extra.get("best_lap", -1.0))}
	last_event = res
	news.insert(0, "%s, round %d: %s." % [next_venue(), event_idx + 1, ("P%d of %d" % [pos, of]) if finished else "DNF"])
	_tick_offers()
	event_idx += 1
	week = 0
	actions_left = ACTIONS_PER_WEEK
	if event_idx >= events_total():
		_end_season()
	return res


var achievements: Array = []


## Did you finish ahead of a kid who has become your rival?
func _beat_rival(order: Array, pos: int) -> bool:
	for i in range(pos, order.size()):
		var p := peer(String(order[i]).trim_suffix("|DNF"))
		if not p.is_empty() and float(p["rel"]) <= -25.0:
			return true
	return false


func _expected_pos() -> int:
	var me := pace_rating() + float(skills["racecraft"]) * 0.08
	var better := 0
	for f in field:
		if float(f["skill"]) > me:
			better += 1
	return better + 1


func _meet_kids(order: Array, pos: int, rng: RandomNumberGenerator) -> Array[String]:
	var out: Array[String] = []
	# The drivers who finished right ahead of / behind you: you get to know them.
	for d in [-1, 1]:
		var i: int = pos - 1 + int(d)
		if i < 0 or i >= order.size():
			continue
		var nm := String(order[i]).trim_suffix("|DNF")
		var p := peer(nm)
		if p.is_empty():
			if rng.randf() < 0.55:
				var f: Array = field.filter(func(x: Dictionary) -> bool: return x["name"] == nm)
				if f.is_empty():
					continue
				var best: String = SKILLS.keys()[rng.randi() % SKILLS.size()]
				p = {"name": nm, "age": age + rng.randi_range(-1, 1), "skill": float(f[0]["skill"]), "rel": rng.randf_range(-10.0, 25.0),
					"trait": TRAITS[rng.randi() % TRAITS.size()], "met": "%s (age %d)" % [next_venue(), age], "academy": -1, "best": best,
					"races": 0, "beat_you": 0, "you_beat": 0, "level": level}
				peers.append(p)
				out.append("You met %s, a %s %s kid who is good at %s." % [nm, p["trait"], ["club", "national", "international"][level], String(SKILLS[best]).to_lower()])
			else:
				continue
		p["races"] = int(p["races"]) + 1
		if d < 0:
			p["beat_you"] = int(p["beat_you"]) + 1
		else:
			p["you_beat"] = int(p["you_beat"]) + 1
		# Close racing: friends stay friends, hotheads and the fierce ones turn into rivals.
		var swing := rng.randf_range(-6.0, 4.0)
		if p["trait"] in ["fierce", "hothead"]:
			swing -= 4.0
		elif p["trait"] in ["friendly", "joker"]:
			swing += 4.0
		p["rel"] = clampf(float(p["rel"]) + swing, -100.0, 100.0)
		if float(p["rel"]) <= -35.0 and not p.get("rival_said", false):
			p["rival_said"] = true
			out.append("%s has become a real rival. Beating them feels good." % String(p["name"]).get_slice(" ", 0))
	return out


# ------------------------------------------------------------------ academies

func _impress(ai: int, imp: float, where: String) -> String:
	var key := str(ai)
	var a := Academy.get_academy(ai)
	var prev := float(interest.get(key, 0.0))
	interest[key] = prev * 0.6 + imp * 0.4 if prev > 0.0 else imp * 0.7
	var need := float(Academy.DEMAND[ai]) - 12.0 + maxf(0.0, 12.0 - age) * 2.0
	if not academy.is_empty() and int(academy["idx"]) <= ai:
		return "A %s scout was watching %s." % [a["name"], where]
	if age < 11:
		return "A scout from the %s watched %s and took notes. (Academies sign drivers from eleven.)" % [a["name"], where] if imp > 60.0 else ""
	for o in academy_offers:
		if int(o["idx"]) == ai:
			return ""
	if float(interest[key]) >= need:
		academy_offers.append({"idx": ai, "expires": 3, "why": "Their scout saw you at %s." % where})
		return "OFFER: the %s wants you in their academy!" % a["name"]
	return "A %s scout watched %s (interest %d of %d needed)." % [a["name"], where, int(interest[key]), int(need)]


func _tick_offers() -> void:
	for o in academy_offers:
		o["expires"] = int(o["expires"]) - 1
	var gone := academy_offers.filter(func(o: Dictionary) -> bool: return int(o["expires"]) <= 0)
	for o in gone:
		news.insert(0, "The %s offer has lapsed." % Academy.get_academy(int(o["idx"]))["name"])
	academy_offers = academy_offers.filter(func(o: Dictionary) -> bool: return int(o["expires"]) > 0)


func accept_academy(i: int) -> String:
	if i < 0 or i >= academy_offers.size():
		return ""
	var o: Dictionary = academy_offers[i]
	var a := Academy.get_academy(int(o["idx"]))
	academy = {"idx": int(o["idx"]), "team": a["team"], "name": a["name"], "dev": float(a["dev"]), "since_age": age, "stipend": int(a["stipend"])}
	academy_offers.clear()
	motivation = clampf(motivation + 15.0, 0.0, 100.0)
	# You meet the other academy kids.
	var rng := rng_for(31)
	for k in 2:
		var nm := _kid_name(rng)
		var best: String = SKILLS.keys()[rng.randi() % SKILLS.size()]
		peers.append({"name": nm, "age": age + rng.randi_range(-1, 2), "skill": clampf(overall() + rng.randfn(4.0, 6.0), 10.0, 95.0), "rel": rng.randf_range(5.0, 30.0),
			"trait": TRAITS[rng.randi() % TRAITS.size()], "met": "%s camp (age %d)" % [a["name"], age], "academy": int(o["idx"]), "best": best,
			"races": 0, "beat_you": 0, "you_beat": 0, "level": level})
	var msg := "You join the %s! Coaching speeds up your development, and the academy pays for your racing." % a["name"]
	news.insert(0, msg)
	return msg


func decline_academy(i: int) -> void:
	if i >= 0 and i < academy_offers.size():
		news.insert(0, "You turned down the %s." % Academy.get_academy(int(academy_offers[i]["idx"]))["name"])
		academy_offers.remove_at(i)


## Academy camp: a week of coaching with the other academy kids (members only).
func academy_camp() -> String:
	if academy.is_empty():
		return "Only academy drivers go to the camps."
	if at_event() or actions_left < ACTIONS_PER_WEEK:
		return "Camps take a whole week: go at the start of one."
	var gains := []
	var weak := SKILLS.keys()
	weak.sort_custom(func(a: String, b: String) -> bool: return float(skills[a]) < float(skills[b]))
	for k in weak.slice(0, 3):
		gains.append("%s +%.1f" % [SKILLS[k], _gain(k, 0.9)])
	energy = clampf(energy - 25.0, 0.0, 100.0)
	for p in peers:
		if int(p.get("academy", -1)) == int(academy["idx"]):
			p["rel"] = clampf(float(p["rel"]) + 6.0, -100.0, 100.0)
	actions_left = 0
	_end_week()
	return "Academy camp: the coaches worked on your weakest areas (%s)." % ", ".join(gains)


# ------------------------------------------------------------------ profile: the scouts' view of you, family and press

var profile_done := {}              # "press" -> event stamp, "family" -> year


## The best-informed view of your potential: the academy that knows you best (members: their own coaches).
## Empty when no scout has rated you yet.
func scouts_view() -> Dictionary:
	var best := -1
	var best_i := -1.0
	if not academy.is_empty():
		best = int(academy["idx"])
	else:
		for key in interest:
			if float(interest[key]) > best_i:
				best_i = float(interest[key])
				best = int(key)
	if best < 0:
		return {}
	var o := Academy.outlook(best, potential, -1, seed_v + age * 31)
	o["by"] = Academy.get_academy(best)["name"]
	return o


func profile_ok(key: String) -> String:
	if phase != "hub":
		return "Not now."
	match key:
		"press":
			if int(profile_done.get("press", -1)) == year * 100 + event_idx:
				return "The paper already ran your story before this round."
			if results.is_empty() and history.is_empty():
				return "Race first: there's nothing to write about yet."
		"family":
			if int(profile_done.get("family", -1)) == year:
				return "You already asked this season."
	return ""


func profile_action(key: String) -> String:
	var why := profile_ok(key)
	if why != "":
		return why
	var rng := rng_for(57)
	match key:
		"press":
			profile_done["press"] = year * 100 + event_idx
			var last: Dictionary = results[results.size() - 1] if not results.is_empty() else {"pos": 5, "finished": true}
			var g := 0.6 + (1.2 if bool(last["finished"]) and int(last["pos"]) <= 3 else 0.3) + level * 0.4
			reputation = clampf(reputation + g, 0.0, 100.0)
			motivation = clampf(motivation + 3.0, 0.0, 100.0)
			return "The local paper ran a piece on you: reputation +%.1f, motivation +3." % g
		"family":
			profile_done["family"] = year
			var extra := int(float(family_budget) * rng.randf_range(0.15, 0.35) / 100.0) * 100
			money += extra
			motivation = clampf(motivation - 4.0, 0.0, 100.0)
			return "Your parents dig deep: +$%s for this season. You feel the pressure (motivation -4)." % fmt(extra)
	return ""


# ------------------------------------------------------------------ end of season / graduation

func standings() -> Array:
	var rows := []
	for nm in points:
		rows.append({"name": nm, "pts": int(points[nm]), "you": nm == driver_name})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pts"] > b["pts"])
	return rows


func standing() -> int:
	var rows := standings()
	for i in rows.size():
		if rows[i]["you"]:
			return i + 1
	return rows.size()


func _end_season() -> void:
	var pos := standing()
	var wins := results.filter(func(r: Dictionary) -> bool: return r["pos"] == 1 and r["finished"]).size()
	var pods := results.filter(func(r: Dictionary) -> bool: return r["pos"] <= 3 and r["finished"]).size()
	history.append({"year": year, "age": age, "stage": stage()["name"], "level": LEVELS[level], "pos": pos, "of": points.size(), "wins": wins, "podiums": pods})
	if pos == 1 and Achievements.unlock(achievements, "karting_title"):
		news.insert(0, "Achievement unlocked: %s." % Achievements.title_of("karting_title"))
	reputation = clampf(reputation + maxf(0.0, 6.0 - pos) * (1.0 + level), 0.0, 100.0)
	news.insert(0, "Season over: P%d in the %s (%d wins, %d podiums)." % [pos, championship_name(), wins, pods])
	phase = "season_end"


## Next year: one year older, maybe a step up a level, maybe a new class of kart.
func next_season() -> String:
	var pos := standing()
	var lines: Array[String] = []
	var old_stage := String(stage()["id"])
	age += 1
	year += 1
	if age >= GRADUATE_AGE:
		phase = "graduated"
		return "You're sixteen. Time for cars: Formula 3 teams are calling."
	if pos <= 3 and level < 2:
		level += 1
		lines.append("Moving up to the %s." % LEVELS[level])
	elif pos >= 8 and level > 0 and money < season_cost():
		level -= 1
		lines.append("Money is tight: back to the %s." % LEVELS[level])
	if String(stage()["id"]) != old_stage:
		lines.append("Step up to %s!" % stage()["name"])
		level = maxi(level - 1, 0)                   # new class, new learning curve
	# The kids grow too.
	var rng := rng_for(41)
	for p in peers:
		p["age"] = int(p["age"]) + 1
		p["skill"] = clampf(float(p["skill"]) + rng.randf_range(3.0, 9.0), 0.0, 96.0)
		if rng.randf() < 0.25 and int(p.get("level", 0)) < 2:
			p["level"] = int(p.get("level", 0)) + 1
	# Fitness and mental strength fade a little if you never train them.
	for k in ["fitness"]:
		skills[k] = maxf(float(skills[k]) - 1.5, 0.0)
	phase = "hub"
	_new_season()
	if money < 0:
		lines.append("The family budget is overdrawn ($%s). Find a sponsor or race cheaper." % fmt(money))
	var msg := "Age %d: %s." % [age, " ".join(lines) if not lines.is_empty() else "another year in the %s" % championship_name()]
	news.insert(0, msg)
	return msg


## F3 offers on graduation: better reputation and an academy open better seats.
func graduation_offers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s := SeriesData.series(0)
	var top := 4
	if reputation >= 55.0 or (not academy.is_empty() and int(academy["idx"]) <= 1):
		top = 0
	elif reputation >= 32.0 or not academy.is_empty():
		top = 2
	var picks: Array = [top, top + 1, top + 2]
	if not academy.is_empty() and not picks.has(int(academy["idx"])):
		picks[2] = int(academy["idx"])                  # the academy places you in its own F3 team
	for i in picks:
		var t: Array = SeriesData.TEAMS[0][i]
		var qn := SeriesData.team_qn(0, i)
		var feeder: bool = not academy.is_empty() and int(academy["idx"]) == int(i)
		out.append({"team": t[0], "color": t[1], "series_idx": 0, "qn": qn, "car": SeriesData.team_car(0, i),
			"salary": int(s["salary"] * (0.7 + 0.3 * qn) / 1000.0) * 1000, "years": 2, "role": "Academy driver" if feeder else "Graduate from karting",
			"objective": "Finish in the top %d" % (8 - i + 3 if i >= 3 else 4), "kind": "start"})
	return out


## Start the F3 career from here: your skills set the rating, your reputation, academy and the kids you raced come along.
func graduate(offer: Dictionary) -> Career:
	var c := Career.new_game(driver_name, offer)
	c.rating = career_rating()
	c.reputation = clampf(12.0 + reputation * 0.35, 10.0, 45.0)
	c.money += maxi(money, 0)
	if not academy.is_empty():
		var a := Academy.get_academy(int(academy["idx"]))
		c.academy = {"idx": int(academy["idx"]), "team": a["team"], "name": a["name"], "dev": float(a["dev"]), "stipend": int(a["stipend"]), "since": c.weeks_passed}
	var kids: Array = []
	for p in peers:
		if float(p["skill"]) >= 45.0:
			kids.append({"name": p["name"], "skill": float(p["skill"]), "rel": float(p["rel"])})
	kids.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["skill"] > b["skill"])
	c.peers = kids.slice(0, 5)
	c.skills = skills.duplicate()
	c.start_age = age
	c.potential = potential
	c.achievements = achievements.duplicate()
	c.fans = 500 + int(reputation * 60.0)
	c.news.insert(0, "From a kart at nine to Formula 3 at sixteen: %d seasons, %d wins." % [history.size(), history.reduce(func(acc: int, h: Dictionary) -> int: return acc + int(h["wins"]), 0)])
	c.build_field()
	return c


static func fmt(v: int) -> String:
	return Career.fmt_money(v)


# ------------------------------------------------------------------ save / load

func to_dict() -> Dictionary:
	return {"driver_name": driver_name, "age": age, "year": year, "event_idx": event_idx, "week": week, "actions_left": actions_left,
		"level": level, "skills": skills, "potential": potential, "energy": energy, "motivation": motivation, "money": money,
		"family_budget": family_budget, "sponsor": sponsor, "reputation": reputation, "academy": academy, "academy_offers": academy_offers,
		"interest": interest, "peers": peers, "points": points, "field": field, "results": results, "history": history, "news": news,
		"phase": phase, "last_event": last_event, "seed_v": seed_v, "profile_done": profile_done, "achievements": achievements}


static func from_dict(d: Dictionary) -> JuniorCareer:
	var j := JuniorCareer.new()
	for k in d:
		if k in j:
			var v: Variant = d[k]
			if typeof(j.get(k)) == TYPE_INT and typeof(v) == TYPE_FLOAT:
				v = int(v)
			j.set(k, v)
	return j


func save() -> void:
	var f := FileAccess.open(SaveSlots.path(SAVE_PATH), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(to_dict()))


static func has_save() -> bool:
	return FileAccess.file_exists(SaveSlots.path(SAVE_PATH))


static func load_saved() -> JuniorCareer:
	var f := FileAccess.open(SaveSlots.path(SAVE_PATH), FileAccess.READ)
	if f == null:
		return null
	var d: Variant = JSON.parse_string(f.get_as_text())
	return JuniorCareer.from_dict(d) if d is Dictionary else null


static func delete_save() -> void:
	if FileAccess.file_exists(SaveSlots.path(SAVE_PATH)):
		DirAccess.remove_absolute(SaveSlots.path(SAVE_PATH))
