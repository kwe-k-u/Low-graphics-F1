class_name Academy
extends RefCounted
## F1 academies. Every Formula 1 team runs a junior programme. In the driver career their scouts watch your races and offer
## you a place (sometimes conditional on objectives); a place speeds up your development. In the principal career you scout
## young drivers, keep a watch list and sign them into your own academy.

const FIRST: Array[String] = ["Theo", "Lena", "Mateus", "Ayla", "Oskar", "Noemi", "Rafael", "Kaito", "Isla", "Emeka", "Tilda", "Arjun", "Mirko", "Soraya", "Jules",
	"Dani", "Freya", "Anders", "Leilani", "Bruno", "Yuki", "Camila", "Idris", "Petra", "Santi", "Wren", "Matteo", "Hedda", "Kian", "Zofia"]
const LAST: Array[String] = ["Alder", "Bianchi", "Castell", "Dvorak", "Eriksen", "Fontaine", "Grau", "Hartmann", "Ishida", "Jovanovic", "Keller", "Lombardi", "Moreno",
	"Nakamura", "Ortega", "Pelletier", "Quist", "Rinaldi", "Sorensen", "Tavares", "Ulrich", "Varga", "Winter", "Xavier", "Yilmaz", "Zielinski", "Abara", "Brandao"]

const DEV: Array[float] = [1.55, 1.42, 1.30, 1.20, 1.12]               # development speed of the programme, best first
const STIPEND: Array[int] = [5000, 4000, 3200, 2500, 2000]            # per race, paid to academy drivers
const DEMAND: Array[float] = [74.0, 66.0, 58.0, 50.0, 44.0]           # impression score a scout needs to see
const TIER_REP: Array[float] = [78.0, 60.0, 44.0, 30.0, 16.0]         # reputation at which this academy's scouts are most likely to come


static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in 5:
		var t: Array = SeriesData.TEAMS[2][i]
		out.append({"idx": i, "team": t[0], "color": t[1], "name": "%s Junior Programme" % String(t[0]).split(" ")[0], "dev": DEV[i], "stipend": STIPEND[i],
			"demand": DEMAND[i], "tier_rep": TIER_REP[i]})
	return out


static func get_academy(i: int) -> Dictionary:
	return list()[clampi(i, 0, 4)]


static func scout_name(rng: RandomNumberGenerator) -> String:
	return "%s %s" % [Staff.FIRST[rng.randi() % Staff.FIRST.size()], Staff.LAST[rng.randi() % Staff.LAST.size()]]


## Which academy's scout turns up, given your reputation: better academies come for better reputations.
static func pick_academy(reputation: float, rng: RandomNumberGenerator) -> int:
	var w: Array[float] = []
	var total := 0.0
	for i in 5:
		var x := exp(-pow((reputation - TIER_REP[i]) / 20.0, 2.0))
		w.append(x)
		total += x
	var roll := rng.randf() * total
	for i in 5:
		roll -= w[i]
		if roll <= 0.0:
			return i
	return 4


# ------------------------------------------------------------------ objectives

## {kind, ...}. kinds: finish (n), beat (name), pace (pct), consistent (pct), clean.
static func describe(o: Dictionary) -> String:
	match String(o["kind"]):
		"finish":
			return "Finish P%d or better" % int(o["n"])
		"beat":
			return "Finish ahead of %s" % o["name"]
		"pace":
			return "Set a best lap within %.1f%% of the field's fastest" % float(o["pct"])
		"consistent":
			return "Keep your laps within %.1f%% of each other (consistency)" % float(o["pct"])
		"clean":
			return "Finish without a time penalty"
	return "?"


## ctx: {pos, finished, names (finishing order), me, best_lap, field_best, lap_times, penalty_s}
static func is_met(o: Dictionary, ctx: Dictionary) -> bool:
	var finished: bool = ctx.get("finished", false)
	match String(o["kind"]):
		"finish":
			return finished and int(ctx["pos"]) <= int(o["n"])
		"beat":
			var names: Array = ctx.get("names", [])
			var mine := names.find(ctx.get("me", ""))
			var theirs := names.find(o["name"])
			return finished and mine >= 0 and (theirs < 0 or mine < theirs)
		"pace":
			var best := float(ctx.get("best_lap", -1.0))
			var fb := float(ctx.get("field_best", -1.0))
			return best > 0.0 and fb > 0.0 and best <= fb * (1.0 + float(o["pct"]) / 100.0)
		"consistent":
			var laps: Array = (ctx.get("lap_times", []) as Array).duplicate()
			laps.sort()
			if laps.size() >= 4:
				laps.pop_back()                                       # the pit-stop lap
			if laps.size() < 2:
				return false
			return (float(laps[laps.size() - 1]) - float(laps[0])) / float(laps[0]) * 100.0 <= float(o["pct"])
		"clean":
			return finished and float(ctx.get("penalty_s", 0.0)) <= 0.0
	return false


## How impressive a weekend looked to a scout, 0..100 (50 = as expected).
static func impression(ctx: Dictionary, expected_pos: int) -> float:
	var s := 50.0
	var pos := int(ctx["pos"])
	if not ctx.get("finished", false):
		return 18.0
	s += 9.0 * float(expected_pos - pos)
	var best := float(ctx.get("best_lap", -1.0))
	var fb := float(ctx.get("field_best", -1.0))
	if best > 0.0 and fb > 0.0:
		s += clampf(10.0 - (best / fb - 1.0) * 100.0 * 7.0, -12.0, 12.0)
	if float(ctx.get("penalty_s", 0.0)) > 0.0:
		s -= 8.0
	var laps: Array = (ctx.get("lap_times", []) as Array).duplicate()
	laps.sort()
	if laps.size() >= 4:
		laps.pop_back()
	if laps.size() >= 2 and (float(laps[laps.size() - 1]) - float(laps[0])) / float(laps[0]) < 0.012:
		s += 6.0
	return clampf(s, 0.0, 100.0)


# ------------------------------------------------------------------ prospects (principal career)

static func gen_prospect(rng: RandomNumberGenerator, taken: Array) -> Dictionary:
	var nm := ""
	for tries in 20:
		nm = "%s %s" % [FIRST[rng.randi() % FIRST.size()], LAST[rng.randi() % LAST.size()]]
		if not taken.has(nm):
			break
	var skill := rng.randf_range(0.30, 0.55)
	var age := rng.randi_range(15, 19)
	var pot := clampf(skill + rng.randf_range(0.14, 0.44), 0.45, 0.98)
	return {"name": nm, "age": age, "skill": skill, "pot": pot, "ego": rng.randi_range(20, 90), "team": rng.randi_range(25, 95), "scout": 0.0,
		"interest": float(rng.randi_range(18, 45)), "rivals": rng.randi_range(0, 3), "bias": rng.randf_range(-1.0, 1.0),
		"series": ["Regional", "F4", "F3 Euro"][rng.randi() % 3], "wage": 0, "years": 2, "morale": 62.0, "motivation": float(rng.randi_range(45, 85))}


## What the scouts believe the potential is: a wide guess that narrows as scouting progresses.
static func estimate(p: Dictionary) -> Vector2:
	var spread := (1.0 - float(p["scout"]) / 100.0) * 0.22 + 0.015
	var centre := float(p["pot"]) + float(p["bias"]) * spread * 0.6
	return Vector2(clampf(centre - spread, 0.3, 0.99), clampf(centre + spread, 0.3, 0.99))
