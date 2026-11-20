class_name Advice
extends RefCounted
## Turns telemetry into the race engineer's set-up advice and the coach's debrief. The staff member's EXPERIENCE sets how
## many findings and how much detail you get; their JUDGMENT sets how often the diagnosis is the right one.

# symptom -> ordered fixes: [key, steps, reason]
const FIXES := {
	"over_exit": [["diff", -2, "Less diff lock calms the rear when you add power"], ["arb_rear", -1, "A softer rear bar plants the rear axle"], ["rear_wing", 1, "More rear wing gives rear grip on exit"]],
	"over_entry": [["brake_bias", 3, "Moving the brake balance forward steadies the rear on turn-in"], ["arb_rear", -1, "A softer rear bar calms the entry"], ["rear_wing", 1, "More rear wing keeps the tail in line"]],
	"over_mid": [["rear_wing", 1, "More rear wing for the fast corners"], ["arb_rear", -1, "A softer rear bar"]],
	"under": [["arb_front", -1, "A softer front bar gives the nose more bite"], ["front_wing", 1, "More front wing helps the car turn in"], ["arb_rear", 1, "A stiffer rear bar helps rotation"]],
	"lock_front": [["brake_bias", -4, "Shift the brake balance rearward, the fronts are locking"], ["brake_power", -5, "Less brake pressure"]],
	"lock_rear": [["brake_bias", 4, "Shift the brake balance forward, the rears are locking"], ["brake_power", -5, "Less brake pressure"]],
	"wheelspin": [["diff", -2, "Less diff lock reduces wheelspin on exit"], ["rear_wing", 1, "More rear downforce for traction"]],
}
const DECOYS := [["front_wing", 1, "A touch more front wing should help the balance"], ["gearing", 1, "Shorter gearing might help the exits"], ["steer_sens", -5, "A calmer steering rate might help"]]
const NAMES := {"over_exit": "snap oversteer on corner exit", "over_entry": "a loose rear on turn-in", "over_mid": "oversteer mid-corner",
	"under": "understeer", "lock_front": "front lock-ups", "lock_rear": "rear lock-ups", "wheelspin": "wheelspin on exit"}


static func _symptoms(t: Telemetry) -> Array[Dictionary]:
	return _symptoms_from(t.s, t.time, 0.012)


## `s`: seconds in each condition (Telemetry.s, or the difference over a window of `secs` seconds).
static func _symptoms_from(s: Dictionary, secs: float, threshold: float) -> Array[Dictionary]:
	var tt := maxf(secs, 1.0)
	var raw := {
		"over_exit": s["over_exit"], "over_entry": s["over_entry"], "over_mid": s["over_mid"],
		"under": float(s["under_entry"]) + float(s["under_mid"]) + float(s["under_exit"]),
		"lock_front": float(s["lock_front"]) * 3.0, "lock_rear": float(s["lock_rear"]) * 3.0, "wheelspin": float(s["wheelspin"]) * 1.5,
	}
	var out: Array[Dictionary] = []
	for k in raw:
		var frac: float = float(raw[k]) / tt
		if frac > threshold:
			out.append({"key": k, "frac": frac})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["frac"] > b["frac"])
	return out


## Changes the driver can make from the cockpit during a race (the rest wait for a pit stop).
const COCKPIT := ["brake_bias", "diff", "brake_power"]


## One set-up call during the race from the last few laps of telemetry (`window`: seconds per condition over `secs`).
## Prefers a change the driver can make from the cockpit. {} when the car is fine. {text, key, steps, cockpit}
static func live_call(window: Dictionary, secs: float, staff: Dictionary, setup: CarSetup, seed: int) -> Dictionary:
	var syms := _symptoms_from(window, secs, 0.015)
	if syms.is_empty():
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var exp := float(staff.get("exp", 30))
	var judg := float(staff.get("judg", 35))
	var sym: String = syms[0]["key"]
	var fixes: Array = FIXES[sym]
	var fix: Array = fixes[0]
	for f in fixes:
		if COCKPIT.has(String(f[0])):
			fix = f
			break
	if rng.randf() < (1.0 - judg / 100.0) * 0.45:              # a poor read of the data
		fix = DECOYS[rng.randi() % DECOYS.size()]
		sym = "an imbalance somewhere"
	var key: String = fix[0]
	var steps: int = fix[1]
	var p := setup.param(key)
	var label: String = String(p.get("label", key))
	var text: String
	if exp < 40.0:
		text = "We're seeing %s. Try a bit %s %s." % [NAMES.get(sym, sym), "more" if steps > 0 else "less", label.to_lower()]
	else:
		var amt := absf(steps * float(p.get("step", 1.0)))
		var unit := "%" if key in ["brake_bias", "brake_power", "diff", "steer_sens"] else ""
		text = "We're seeing %s. %s%s%s %s: %s." % [NAMES.get(sym, sym), "+" if steps > 0 else "-", ("%.1f" % amt).trim_suffix(".0"), unit, label.to_lower(), String(fix[2]).to_lower()]
	return {"text": text, "key": key, "steps": steps, "cockpit": COCKPIT.has(key)}


## Engineer: {head, items:[{text, key, steps}]}. `seed` keeps the same race giving the same (possibly wrong) answer.
static func engineer_report(t: Telemetry, staff: Dictionary, setup: CarSetup, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var exp := float(staff.get("exp", 30))
	var judg := float(staff.get("judg", 35))
	var syms := _symptoms(t)
	var items: Array[Dictionary] = []
	if syms.is_empty():
		return {"head": "%s: the car was well balanced, I wouldn't change anything." % staff.get("name", "Engineer"), "items": items}
	var count := clampi(1 + int(exp / 38.0), 1, 3)
	var p_wrong := (1.0 - judg / 100.0) * 0.55
	for i in mini(count, syms.size()):
		var sym: String = syms[i]["key"]
		var fix: Array = FIXES[sym][0]
		var wrong := rng.randf() < p_wrong
		if wrong:                                            # a poor read of the data: sends you the wrong way
			fix = DECOYS[rng.randi() % DECOYS.size()]
			sym = "a general feeling of imbalance"
		elif exp > 60.0 and FIXES[sym].size() > 1 and i == 0:
			pass
		var key: String = fix[0]
		var steps: int = fix[1]
		var p := setup.param(key)
		var label: String = p.get("label", key)
		var text: String
		if exp < 40.0:
			text = "The car felt off (%s). Try a bit %s %s." % [NAMES.get(sym, sym), "more" if steps > 0 else "less", label.to_lower()]
		else:
			var amt := absf(steps * float(p.get("step", 1.0)))
			var unit := "%" if key in ["brake_bias", "brake_power", "diff", "steer_sens"] else ""
			text = "%s: %s%s%s %s. %s." % [NAMES.get(sym, sym).capitalize(), "+" if steps > 0 else "-", ("%.1f" % amt).trim_suffix(".0"), unit, label, fix[2]]
		items.append({"text": text, "key": key, "steps": steps})
	var head := "%s's debrief (%s):" % [staff.get("name", "Engineer"), Staff.stars(exp)]
	return {"head": head, "items": items}


## Coach: {head, lines:[String]} - the worst corners, what went wrong and why.
static func coach_report(t: Telemetry, staff: Dictionary, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var exp := float(staff.get("exp", 30))
	var judg := float(staff.get("judg", 35))
	var scored: Array[Dictionary] = []
	for ci in t.corners.size():
		var c: Dictionary = t.corners[ci]
		if int(c["visits"]) == 0:
			continue
		var adv := t.advised_min(ci)
		var avg := t.avg_min(ci)
		var ratio := avg / maxf(adv, 1.0)
		var issue := ""
		var why := ""
		var fix := ""
		var sev := 0.0
		if float(c["off"]) > 0.5:
			issue = "ran wide / left the track"
			if ratio > 1.04:
				why = "you carried %d km/h more than the grip allows" % int((avg - adv) * 3.6)
				fix = "brake earlier and slow the car before you turn in"
			else:
				why = "the car was unsettled on the way in or out"
				fix = "keep the steering smooth and aim for the apex"
			sev = 3.0 + float(c["off"])
		elif float(c["lock"]) > 0.4:
			issue = "locked the brakes"
			why = "too much pressure at the start of the stop"
			fix = "squeeze the brake on, then release gradually into the corner"
			sev = 2.5 + float(c["lock"])
		elif float(c["over"]) > 0.6:
			issue = "rear stepped out"
			why = "throttle applied before the car was pointing out of the corner"
			fix = "wait for the apex, then roll onto the power progressively"
			sev = 2.0 + float(c["over"])
		elif float(c["under"]) > 0.8:
			issue = "pushed wide (understeer)"
			why = "too much speed and steering at turn-in"
			fix = "slow in, quick out: brake a little more and turn in later"
			sev = 1.8 + float(c["under"])
		elif ratio < 0.9:
			issue = "too slow through the middle"
			why = "you lifted or braked too much, the grip was still there"
			fix = "brake later and release the brake sooner; trust the downforce"
			sev = (0.9 - ratio) * 20.0
		if issue != "":
			scored.append({"num": int(c["number"]), "issue": issue, "why": why, "fix": fix, "sev": sev})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["sev"] > b["sev"])
	var lines: Array[String] = []
	var count := clampi(1 + int(exp / 30.0), 1, 4)
	for i in mini(count, scored.size()):
		var sc: Dictionary = scored[i]
		var right := rng.randf() < 0.45 + 0.55 * judg / 100.0
		if right and exp >= 35.0:
			lines.append("Turn %d - %s: %s. Next time: %s." % [sc["num"], sc["issue"], sc["why"], sc["fix"]])
		elif right:
			lines.append("Turn %d - %s. Next time: %s." % [sc["num"], sc["issue"], sc["fix"]])
		else:                                                  # misjudged: a plausible but generic (and often wrong) reason
			lines.append("Turn %d - you lost time here. Probably %s. Try to be smoother." % [sc["num"], ["braking too early", "too much steering", "a late apex"][rng.randi() % 3]])
	if t.lap_times.size() >= 3 and exp >= 30.0:
		var mean := 0.0
		for x in t.lap_times:
			mean += x
		mean /= t.lap_times.size()
		var dev := 0.0
		for x in t.lap_times:
			dev += (x - mean) * (x - mean)
		dev = sqrt(dev / t.lap_times.size())
		lines.append("Consistency: laps varied by %.1fs. %s" % [dev * 2.0, "Good rhythm." if dev < 0.6 else "Settle into a rhythm; repeat the same braking points."])
	if lines.is_empty():
		lines.append("Clean, tidy driving. Nothing stood out - push the braking points a little harder next time.")
	return {"head": "%s's debrief (%s):" % [staff.get("name", "Coach"), Staff.stars(exp)], "lines": lines}
