class_name StrategyAdvisor
extends RefCounted
## Race strategy for the Team Principal: the engineer (tyre data), the driver coach (how this driver treats his tyres,
## how he should open the race) and the driver himself (what he wants) each give a view, and the advisor combines them
## into one plan per car: start tyre, stops (lap + tyre) and the opening pace. The same plan drives the car's
## automatic pit calls in the race (`RaceManager._tp_auto_pit`).
##
## Tyre model: `RaceManager` scales wear so a set wears by about the same share of its life over a race whatever its
## length (`wear_scale`), so the planner works in shares of the race. RACE_WEAR = how much of a set a full race
## distance would use at a typical pace (measured with `--tp-test --selftest`).

const RACE_WEAR := {
	TyreState.Compound.SOFT: 1.4, TyreState.Compound.MEDIUM: 0.9,
	TyreState.Compound.HARD: 0.58, TyreState.Compound.WET: 0.9,
}
const RUN_TO := 0.72              # wear the engineer plans to run a set to (the grip cliff starts at 70%)
const PIT_LOSS := 17.0            # seconds a stop costs (lane at 80 km/h + the tyre change)
const LAP_SENS := 0.14            # lap time ~ grip^-0.14 (measured: fresh softs ~1% quicker than hards over a lap)
const DRY: Array[int] = [TyreState.Compound.SOFT, TyreState.Compound.MEDIUM, TyreState.Compound.HARD]


static func letter(c: int) -> String:
	return TyreState.compound_letter(c)


## Grip of a set at `wear` (same shape as TyreState.grip_multiplier, without temperature).
static func _grip_at(c: int, wear: float) -> float:
	var g := float(TyreState.DATA[c]["grip"])
	return g * (1.0 - 0.15 * wear - 0.4 * pow(maxf(wear - 0.7, 0.0) / 0.3, 2.0))


## Seconds lost against a perfect fresh-medium car over a stint of `share` of the race (`race_s` long).
static func _stint_cost(c: int, share: float, race_s: float, wear_k: float) -> float:
	var total_wear := float(RACE_WEAR[c]) * wear_k * share
	if total_wear > 1.0:
		return 1e6                                     # the set would not survive
	var steps := 8
	var cost := 0.0
	for i in steps:
		var w := total_wear * (float(i) + 0.5) / steps
		cost += (pow(maxf(_grip_at(c, w), 0.3), -LAP_SENS) - 1.0) * share * race_s / steps
	return cost


## Best stop laps for a fixed tyre sequence over `laps` laps. Returns {cost, stops: [lap, ...]} (cost 1e6 = impossible).
static func _best_for_sequence(seq: Array, laps: int, lap_s: float, wear_k: float) -> Dictionary:
	var race_s := laps * lap_s
	var best := {"cost": 1e6, "stops": []}
	if seq.size() == 1:
		best = {"cost": _stint_cost(seq[0], 1.0, race_s, wear_k), "stops": []}
	elif seq.size() == 2:
		for a in range(1, laps):
			var c := _stint_cost(seq[0], float(a) / laps, race_s, wear_k) + _stint_cost(seq[1], float(laps - a) / laps, race_s, wear_k) + PIT_LOSS
			if c < float(best["cost"]):
				best = {"cost": c, "stops": [a]}
	elif seq.size() == 3:
		for a in range(1, laps - 1):
			var ca := _stint_cost(seq[0], float(a) / laps, race_s, wear_k)
			if ca >= 1e6:
				continue
			for b in range(a + 1, laps):
				var c := ca + _stint_cost(seq[1], float(b - a) / laps, race_s, wear_k) + _stint_cost(seq[2], float(laps - b) / laps, race_s, wear_k) + 2.0 * PIT_LOSS
				if c < float(best["cost"]):
					best = {"cost": c, "stops": [a, b]}
	return best


## Every legal dry sequence (two different compounds at least), one to three stints.
static func _sequences(start := -1) -> Array:
	var out: Array = []
	for a in DRY:
		if start >= 0 and a != start:
			continue
		for b in DRY:
			if b != a:
				out.append([a, b])
			for c in DRY:
				if not (a == b and b == c):
					out.append([a, b, c])
	return out


## Fastest dry plan for the whole race. `start` forces the opening tyre (-1 = free choice).
static func best_dry(laps: int, lap_s: float, wear_k: float, start := -1) -> Dictionary:
	var best := {"cost": 1e6, "seq": [TyreState.Compound.MEDIUM, TyreState.Compound.HARD], "stops": [maxi(laps / 2, 1)]}
	for seq in _sequences(start):
		if seq.size() > laps:
			continue
		var r := _best_for_sequence(seq, laps, lap_s, wear_k)
		if float(r["cost"]) < float(best["cost"]):
			best = {"cost": r["cost"], "seq": seq, "stops": r["stops"]}
	return best


## The softest dry tyre that lasts `n` of `laps` laps (falls back to hards).
static func tyre_for_stint(n: int, laps: int, wear_k: float) -> int:
	for c in DRY:
		if float(RACE_WEAR[c]) * wear_k * float(n) / maxf(float(laps), 1.0) <= RUN_TO + 0.08:
			return c
	return TyreState.Compound.HARD


## Laps a set lasts before the cliff, for the engineer's briefing.
static func life_laps(c: int, laps: int, wear_k: float) -> int:
	return int(floor(RUN_TO / (float(RACE_WEAR[c]) * wear_k) * laps))


## Rough lap time of a circuit (s), from the outline length (the race scene uses the real lap).
static func approx_lap_s(circuit: int) -> float:
	var pts := Circuits.points(circuit)
	var l := 0.0
	for i in pts.size():
		l += pts[i].distance_to(pts[(i + 1) % pts.size()])
	return clampf(l * 1.04 / 52.0, 25.0, 140.0)


## How hard this driver is on his tyres: < 1 gentle, > 1 hard. Smooth skilled drivers save rubber, big egos attack it.
static func tyre_manner(driver: Dictionary) -> float:
	var skill := float(driver.get("skill", 0.7))
	var ego := float(driver.get("ego", 50.0))
	return clampf(1.0 + (0.72 - skill) * 0.5 + (ego - 50.0) / 50.0 * 0.07, 0.86, 1.16)


## The briefing for one car.
## ctx: {laps, lap_s, weather (start type), forecast [{at, type}], wear_mult, driver {name, skill, ego, team, morale},
##       engineer {name, exp, judg}, coach {name, exp, judg}, grid_pos, expected, seed, driver_pick (bool)}
## Returns {start, stops: [{lap, tyre, why}], pace_open (0 save / 1 standard / 2 push), opening_laps, voices: [{who, role, text}],
##          summary, driver_pref, honoured}
static func suggest(ctx: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(ctx.get("seed", 1))
	var laps := maxi(int(ctx.get("laps", 5)), 1)
	var lap_s := float(ctx.get("lap_s", 60.0))
	var d: Dictionary = ctx.get("driver", {})
	var dname := String(d.get("name", "Driver"))
	var first := dname.get_slice(" ", 0)
	var eng: Dictionary = ctx.get("engineer", Staff.default_member("engineer"))
	var coach: Dictionary = ctx.get("coach", Staff.default_member("coach"))
	var wear_mult := float(ctx.get("wear_mult", 1.0))
	var start_w := int(ctx.get("weather", 0))
	var fc: Array = ctx.get("forecast", [])
	var voices: Array = []

	# The engineer's view of tyre wear is only as good as his judgment; the coach's read of the driver likewise.
	var eng_err := clampf(rng.randfn(0.0, (1.0 - float(eng.get("judg", 35)) / 100.0) * 0.22), -0.3, 0.3)
	var manner := tyre_manner(d)
	var coach_err := clampf(rng.randfn(0.0, (1.0 - float(coach.get("judg", 35)) / 100.0) * 0.12), -0.15, 0.15)
	var read_manner := clampf(manner + coach_err, 0.8, 1.25)
	var wear_k := wear_mult * read_manner * (1.0 + eng_err)

	# Weather segments: where the forecast turns the track wet or dry.
	var wet_now := float(WeatherSystem.PRESETS[start_w]["wet"]) >= 0.5
	var switches: Array = []          # [{lap, wet}]
	var w := wet_now
	for ch in fc:
		var cw := float(WeatherSystem.PRESETS[int(ch["type"])]["wet"]) >= 0.5
		if cw != w:
			switches.append({"lap": clampi(int(floor(float(ch["at"]) * laps)) + 1, 1, laps), "wet": cw})
			w = cw
	var start := TyreState.Compound.MEDIUM
	var stops: Array = []
	var cost := 0.0
	if wet_now:
		start = TyreState.Compound.WET
	if switches.is_empty() and not wet_now:
		var best := best_dry(laps, lap_s, wear_k)
		cost = float(best["cost"])
		var seq: Array = best["seq"]
		start = int(seq[0])
		for i in (best["stops"] as Array).size():
			stops.append({"lap": int(best["stops"][i]), "tyre": int(seq[i + 1]), "why": "tyres"})
	else:
		# Plan around the weather: one stint per weather phase, the right tyre for each.
		var seg_start := 1
		var cur_wet := wet_now
		var phases: Array = []
		for sw in switches:                      # box on the lap the conditions cross over
			phases.append({"from": seg_start, "to": int(sw["lap"]), "wet": cur_wet})
			seg_start = int(sw["lap"]) + 1
			cur_wet = bool(sw["wet"])
		phases.append({"from": seg_start, "to": laps, "wet": cur_wet})
		for i in phases.size():
			var ph: Dictionary = phases[i]
			var n := maxi(int(ph["to"]) - int(ph["from"]) + 1, 1)
			var tyre := TyreState.Compound.WET if bool(ph["wet"]) else tyre_for_stint(n, laps, wear_k)
			if i == 0:
				start = tyre
			elif int(ph["from"]) <= laps:
				stops.append({"lap": int(ph["from"]) - 1, "tyre": tyre, "why": "rain" if bool(ph["wet"]) else "drying"})

	var eng_summary := _seq_text(start, stops)
	# The driver's wish: aggressive drivers want the soft start, cautious ones the hard. Morale makes him louder.
	var ego := float(d.get("ego", 50.0))
	var pref := start
	if not wet_now:
		if ego >= 68.0:
			pref = TyreState.Compound.SOFT
		elif ego <= 32.0 or float(d.get("skill", 0.7)) < 0.6:
			pref = TyreState.Compound.HARD
		else:
			pref = TyreState.Compound.MEDIUM
	var honoured := pref == start
	var pref_cost := 0.0
	if not honoured and switches.is_empty() and not wet_now:
		var alt := best_dry(laps, lap_s, wear_k, pref)
		pref_cost = float(alt["cost"]) - cost
		var allow := 0.012 * laps * lap_s * (1.5 if bool(ctx.get("driver_pick", false)) else 1.0)   # seconds we give up to keep him happy
		if bool(ctx.get("driver_pick", false)) or pref_cost <= allow:
			honoured = true
			start = pref
			stops.clear()
			var seq2: Array = alt["seq"]
			for i in (alt["stops"] as Array).size():
				stops.append({"lap": int(alt["stops"][i]), "tyre": int(seq2[i + 1]), "why": "tyres"})

	# Opening pace: the coach's call. Starting behind where the car belongs on fresh softs = attack; low morale = keep it tidy.
	var grid_pos := int(ctx.get("grid_pos", 0))
	var expected := int(ctx.get("expected", 0))
	var morale := float(d.get("morale", 62.0))
	var pace_open := 1
	var open_laps := clampi(laps / 5, 1, 4)
	if grid_pos > 0 and expected > 0 and grid_pos > expected + 1 and start != TyreState.Compound.HARD:
		pace_open = 2
	elif morale < 35.0 or (start == TyreState.Compound.SOFT and not stops.is_empty() and int(stops[0]["lap"]) > laps * 0.45):
		pace_open = 0

	# --- the three voices
	var en := String(eng.get("name", "Engineer"))
	var cn := String(coach.get("name", "Coach"))
	if wet_now:
		voices.append({"who": en, "role": "Engineer", "text": "Wet start: wets on the grid, they last about %d laps in these conditions." % life_laps(TyreState.Compound.WET, laps, wear_k)})
	else:
		voices.append({"who": en, "role": "Engineer", "text": "From the long runs: softs last ~%d laps, mediums ~%d, hards ~%d. Quickest on paper: %s." % [
			life_laps(TyreState.Compound.SOFT, laps, wear_k), life_laps(TyreState.Compound.MEDIUM, laps, wear_k),
			life_laps(TyreState.Compound.HARD, laps, wear_k), eng_summary]})
	for sw in switches:
		voices.append({"who": en, "role": "Engineer", "text": "Radar: %s around lap %d. We'll have %s ready." % [
			"rain" if bool(sw["wet"]) else "the track drying", int(sw["lap"]), "wets" if bool(sw["wet"]) else "slicks"]})
	var manner_txt := "average on the tyres"
	if read_manner < 0.95:
		manner_txt = "gentle on the tyres - can stretch a stint"
	elif read_manner > 1.05:
		manner_txt = "hard on the tyres - keep the stints short"
	voices.append({"who": cn, "role": "Coach", "text": "%s is %s. %s" % [first, manner_txt,
		["Look after the tyres early and let the race come.", "Run a clean race of our own from the start.", "Starting out of position: attack for the first %d laps." % open_laps][pace_open]]})
	var want := "I'm happy with whatever the data says."
	if pref != start or (pref == start and not wet_now and pref != TyreState.Compound.MEDIUM):
		want = "I want to start on the %s%s." % [TyreState.compound_name(pref).to_lower() + "s", " and attack" if pref == TyreState.Compound.SOFT else ""]
	if wet_now:
		want = "Wets, obviously. Just tell me the moment it starts drying."
	voices.append({"who": dname, "role": "Driver", "text": want})
	var verdict := ""
	if not wet_now and switches.is_empty():
		if pref != start and not honoured:
			verdict = "%s's %s start costs ~%.1f s on paper: the engineer's plan stands." % [first, TyreState.compound_name(pref).to_lower(), pref_cost]
		elif pref_cost > 0.05:
			verdict = "We go with %s's %s start (~%.1f s slower on paper, but the driver is more confident on them)." % [first, TyreState.compound_name(pref).to_lower(), pref_cost]
		else:
			verdict = "Engineer, coach and driver agree."
	else:
		verdict = "The plan follows the weather. The car boxes for the right tyres automatically when the conditions change."
	return {"start": start, "stops": stops, "pace_open": pace_open, "opening_laps": open_laps, "voices": voices,
		"summary": _seq_text(start, stops), "verdict": verdict, "driver_pref": pref, "honoured": honoured or pref == start}


## "M -> H (lap 6)" or "S -> M (L4) -> S (L9)".
static func _seq_text(start: int, stops: Array) -> String:
	var s := letter(start)
	for st in stops:
		s += " -> %s (L%d)" % [letter(int(st["tyre"])), int(st["lap"])]
	if stops.is_empty():
		s += ", no stop"
	return s


static func plan_text(plan: Dictionary) -> String:
	return _seq_text(int(plan.get("start", 1)), plan.get("stops", []))
