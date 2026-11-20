class_name PitWallComms
extends Node
## Team Principal mode: the radio traffic between your drivers, your engineer and you.
##  * Drivers ask for things (wets, slicks, a stop, to stay out, to push, to be let past the teammate). You answer
##    ACCEPT / DECLINE on the pit wall ([Q] / [F] for the oldest). Saying yes builds morale, saying no costs a little.
##  * The engineer suggests small set-up tweaks over the radio (brake bias, diff, front wing at the stop). Each driver
##    decides himself whether to try them - a big ego or a car he trusts says no - and a good driver often feels
##    when a change is wrong. When a driver refuses, you may INSIST (it happens, but he resents it a little).
##  * Weather radar: the engineer warns before the forecast rain arrives.

const TTL := 15.0                      # seconds a request waits for an answer
const DRIVER_GAP := 38.0               # seconds between two requests from the same driver
const MAX_PER_DRIVER := 7

var race: RaceManager
var weather: WeatherSystem
var engineer: RaceEngineer
var eng_staff := {}                    # the engineer (exp, judg)
var tp_names: Array[String] = []

var requests: Array[Dictionary] = []   # {id, e, kind, text, from, born, accept, decline, data}
var _next_id := 1
var _cd := {}                          # driver name -> race time of the next allowed request
var _count := {}
var _tweak_t := {}                     # driver name -> race time of the next engineer suggestion
var _trial: Array[Dictionary] = []    # tweaks being tried: {e, gain, until, text}
var _radar_said := {}

signal changed


func _ready() -> void:
	for e in race.entries:
		if e.tp_team:
			_cd[e.name] = 30.0 + randf() * 20.0
			_tweak_t[e.name] = 50.0 + randf() * 40.0
			_count[e.name] = 0
	race.auto_call.connect(func(e: RaceEntry, text: String) -> void: engineer.say("%s: %s" % [_first(e), text], 1))
	race.appeal_result.connect(func(_e: RaceEntry, text: String, kind: int) -> void:
		if _e.tp_team:
			engineer.say(text, [0, 1, 2][kind]))


static func _first(e: RaceEntry) -> String:
	return String(e.name).get_slice(" ", 0)


func _now() -> float:
	return race.race_time


func pending() -> Array[Dictionary]:
	return requests


func _add(e: RaceEntry, kind: String, text: String, from := "driver", accept := "ACCEPT", decline := "DECLINE", data := {}) -> void:
	for r in requests:
		if r["e"] == e and r["kind"] == kind:
			return
	requests.append({"id": _next_id, "e": e, "kind": kind, "text": text, "from": from, "born": _now(), "accept": accept, "decline": decline, "data": data})
	_next_id += 1
	if from == "driver":
		_cd[e.name] = _now() + DRIVER_GAP + randf() * 20.0
		_count[e.name] = int(_count.get(e.name, 0)) + 1
	engineer.say("%s: %s" % [_first(e) if from == "driver" else "Engineer", text], 1)
	if race.verbose:
		print("[radio] t=%.0f %s %s: %s" % [_now(), from, e.name, text])
	changed.emit()


func _physics_process(delta: float) -> void:
	var __t := Perf.t()
	_physics_tick(delta)
	Perf.add("pit_wall_comms", __t)


func _physics_tick(delta: float) -> void:
	if race.state != RaceManager.State.RACING:
		return
	var t := _now()
	for i in range(requests.size() - 1, -1, -1):
		var r: Dictionary = requests[i]
		var e: RaceEntry = r["e"]
		if t - float(r["born"]) > TTL or e.retired or e.finished or (r["kind"] in ["box", "wets", "slicks"] and e.pit_state != RaceEntry.Pit.NONE):
			if r["from"] == "driver" and not e.retired and not e.finished and e.pit_state == RaceEntry.Pit.NONE:
				e.req_declined += 1
				engineer.say("%s: No answer? Fine." % _first(e), 0)
			requests.remove_at(i)
			changed.emit()
	for e in race.entries:
		if e.tp_team and not e.retired and not e.finished:
			_driver_asks(e)
			_engineer_tweak(e)
	_check_trials()
	_radar()


## What a driver may ask for, from what he feels in the car (the better the driver, the sooner and more accurately).
func _driver_asks(e: RaceEntry) -> void:
	if _now() < float(_cd.get(e.name, 0.0)) or int(_count.get(e.name, 0)) >= MAX_PER_DRIVER:
		return
	var left := race.laps_left(e)
	var wet := weather.wetness
	var on_wets := e.tyres.compound == TyreState.Compound.WET
	var feel := 0.12 * (1.0 - e.skill)                # a weaker driver feels the change later
	if e.pit_state != RaceEntry.Pit.NONE:
		return
	if not on_wets and not e.pit_request and wet >= 0.30 + feel and left >= 1:
		_add(e, "wets", "It's getting really slippery. I want wets!")
	elif on_wets and not e.pit_request and wet < 0.46 - feel and weather.heading() <= WeatherSystem.Type.OVERCAST and left >= 2:
		_add(e, "slicks", "There's a dry line now. Can we go to slicks?")
	elif e.pit_request and e.tyres.wear < 0.45 and not on_wets and wet < 0.3 and left >= 3:
		_add(e, "stay_out", "The tyres still feel good. Let me stay out two more laps.")
	elif not e.pit_request and e.tyres.wear > 0.64 and left >= 2:
		_add(e, "box", "My tyres are going off. I want to box this lap.")
	else:
		var mate := race.teammate_of(e)
		if mate != null and not mate.retired and mate.position == e.position - 1 and mate.let_by == null \
				and race.gap_between(mate, e) < 1.3 and e.last_lap > 0.0 and mate.last_lap > 0.0 and e.last_lap < mate.last_lap - 0.25 and randf() < 0.5:
			_add(e, "let_by", "I'm quicker than %s. Tell the team to let me by." % _first(mate), "driver", "ACCEPT", "DECLINE", {"mate": mate})
		elif e.position > 1 and e.ai != null and e.ai.pace <= 1.0 and e.tyres.wear < 0.5 and left >= 2:
			var ahead: RaceEntry = race.order[e.position - 2]
			if race.gap_between(ahead, e) < 1.0 and randf() < 0.35:
				_add(e, "push", "I'm right with %s. Let me push!" % _first(ahead))


## The engineer suggests a tweak; the driver decides whether to try it.
const TWEAKS: Array[String] = ["brake bias one click forward", "brake bias one click back", "diff entry one step softer",
	"diff exit one step tighter", "a turn of front wing at the next stop", "engine braking one step up", "tyre pressures down a touch next stop"]


func _engineer_tweak(e: RaceEntry) -> void:
	if _now() < float(_tweak_t.get(e.name, 0.0)) or e.pit_state != RaceEntry.Pit.NONE:
		return
	_tweak_t[e.name] = _now() + randf_range(70.0, 120.0)
	var q := Staff.quality(eng_staff)
	var gain := randfn(0.005 * q, 0.005)              # true effect on grip, hidden: a better engineer is right more often
	var text: String = TWEAKS[randi() % TWEAKS.size()]
	var p_try := clampf(0.45 + 0.35 * e.teamwork / 100.0 - 0.3 * e.ego / 100.0 + 0.15 * q + (e.morale - 60.0) / 200.0, 0.1, 0.92)
	if gain < 0.0:
		p_try -= 0.35 * e.skill                          # a good driver can feel it's the wrong way
	if randf() < p_try:
		e.eng_tweaks += 1
		engineer.say("Engineer to %s: try %s.  %s: Copy, trying it." % [_first(e), text, _first(e)], 0)
		_apply_tweak(e, gain, text)
	else:
		e.eng_refused += 1
		_add(e, "insist", "%s won't try %s. Insist?" % [_first(e), text], "engineer", "INSIST", "LEAVE IT", {"gain": gain, "tweak": text})


func _apply_tweak(e: RaceEntry, gain: float, text: String) -> void:
	e.car.grip_mult *= 1.0 + gain
	_trial.append({"e": e, "gain": gain, "until": _now() + randf_range(18.0, 30.0), "text": text})


## After a few corners the driver reports back; a change that made the car worse is undone (if he notices).
func _check_trials() -> void:
	for i in range(_trial.size() - 1, -1, -1):
		var tr: Dictionary = _trial[i]
		if _now() < float(tr["until"]):
			continue
		_trial.remove_at(i)
		var e: RaceEntry = tr["e"]
		var g := float(tr["gain"])
		if e.retired or e.finished:
			continue
		if g >= 0.002:
			engineer.say("%s: The %s works, the car's better." % [_first(e), String(tr["text"]).get_slice(" at ", 0)], 0)
		elif g < -0.002 and randf() < 0.4 + 0.5 * e.skill:
			e.car.grip_mult /= 1.0 + g
			engineer.say("%s: That made it worse. Going back." % _first(e), 0)
		else:
			engineer.say("%s: Can't feel much difference." % _first(e), 0)


func answer(id: int, yes: bool) -> void:
	for i in requests.size():
		var r: Dictionary = requests[i]
		if int(r["id"]) != id:
			continue
		requests.remove_at(i)
		var e: RaceEntry = r["e"]
		_apply_answer(e, String(r["kind"]), yes, r["data"])
		if r["from"] == "driver":
			if yes:
				e.req_accepted += 1
			else:
				e.req_declined += 1
		changed.emit()
		return


## [Q] / [F]: answer the oldest request.
func answer_oldest(yes: bool) -> void:
	if not requests.is_empty():
		answer(int(requests[0]["id"]), yes)


func _apply_answer(e: RaceEntry, kind: String, yes: bool, data: Dictionary) -> void:
	var f := _first(e)
	if not yes:
		var no := {"insist": "Engineer: Okay, we'll leave it.", "stay_out": "Pit wall: Negative, box as planned.",
			"let_by": "Pit wall: Negative, hold position.", "push": "Pit wall: Hold your pace for now."}
		engineer.say(String(no.get(kind, "Pit wall: Negative, stay out.")), 0)
		return
	match kind:
		"wets":
			race.select_tyre(e, TyreState.Compound.WET)
			race.request_pit(e, TyreState.Compound.WET)
			engineer.say("Pit wall: Box, box. Wets are ready, %s." % f, 1)
		"slicks":
			var c := StrategyAdvisor.tyre_for_stint(race.laps_left(e), race.laps, e.wear_mult)
			race.select_tyre(e, c)
			race.request_pit(e, c)
			engineer.say("Pit wall: Box for %ss, %s." % [TyreState.compound_name(c).to_lower(), f], 1)
		"box":
			if not e.pit_request:
				race.toggle_pit(e)
			engineer.say("Pit wall: Box this lap for %ss." % TyreState.compound_name(e.next_compound).to_lower(), 1)
		"stay_out":
			if e.pit_request:
				race.toggle_pit(e)
			for st in e.tp_plan.get("stops", []):
				if int(st["lap"]) <= maxi(e.lap_count, 0) + 1:
					st["lap"] = int(st["lap"]) + 2
					break
			e.auto_skip_lap = maxi(e.lap_count, 0) + 1
			engineer.say("Pit wall: Copy, stay out, %s. We'll box in two laps." % f, 0)
		"let_by":
			var mate: RaceEntry = data.get("mate")
			if mate != null:
				race.team_order(mate, "swap")
		"push":
			if e.ai != null:
				e.ai.pace = TpMode.PACE_VALUES[2]
				if not e.plan_goal.is_empty():
					e.plan_goal["auto"] = false
			engineer.say("Pit wall: Go for it, %s. Push now." % f, 0)
		"insist":
			e.req_declined += 1                       # overruling him costs a little goodwill
			e.eng_tweaks += 1
			engineer.say("Pit wall: We insist, %s. Try the %s.  %s: ...Copy." % [f, String(data.get("tweak", "change")), f], 0)
			_apply_tweak(e, float(data.get("gain", 0.0)), String(data.get("tweak", "")))


## Weather radar: say when the forecast change is about a lap away.
func _radar() -> void:
	var ch := weather.next_change()
	if ch.is_empty() or race.order.is_empty():
		return
	var lead := race.order[0]
	var prog := float(lead.total) / float(race.track.samples.size()) / float(race.laps)
	var key := "%.2f" % float(ch["at"])
	if not _radar_said.has(key) and prog >= float(ch["at"]) - 1.0 / float(race.laps):
		_radar_said[key] = true
		var wetter: bool = float(WeatherSystem.PRESETS[int(ch["type"])]["wet"]) > weather.wetness
		engineer.say("Radar: %s in about a lap. %s" % ["rain" if wetter else "the rain stopping",
			"Cars on automatic strategy will box for wets as soon as they're quicker." if wetter else "We'll switch to slicks once the line is dry."], 1)


## Per-driver summary for the manager career.
func summary() -> Dictionary:
	var out := {}
	for e in race.entries:
		if e.tp_team:
			out[e.name] = {"accepted": e.req_accepted, "declined": e.req_declined, "tweaks": e.eng_tweaks, "refused": e.eng_refused,
				"appeals_won": e.appeals_won, "appeals_lost": e.appeals_lost}
	return out
