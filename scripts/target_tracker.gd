class_name TargetTracker
extends Node
## Team Principal race targets. Each of your drivers can carry a plan from the weekend briefing: where to qualify,
## which position to hold early on, where to finish, a floor they must not fall below and a rival to beat.
## The tracker drives the cars' pace towards the plan (a motivated driver pushes harder when he is behind it),
## keeps score lap by lap for the pit wall, and hands the results back when the race is over.

const CHECK_EVERY := 0.5

var race: RaceManager
var goals := {}                 # driver name -> plan dictionary from the weekend briefing
var engineer: RaceEngineer

var _t := 0.0
var _phase_said := {}


func setup() -> void:
	for e in race.entries:
		if e.tp_team and goals.has(e.name):
			var g: Dictionary = (goals[e.name] as Dictionary).duplicate()
			var mot: float = float(g.get("motivation", 55.0))
			g["push"] = 0.02 + 0.03 * mot / 100.0
			g["laps_ok"] = [0, 0]
			g["floor_hit"] = false
			g["auto"] = true
			g["status"] = ""
			g["ok"] = true
			e.plan_goal = g
	race.lap_done.connect(_on_lap)


func target_for(g: Dictionary, lap: int) -> int:
	if int(g.get("p1_to", 0)) > 0 and int(g.get("p1_pos", 0)) > 0 and lap <= int(g["p1_to"]):
		return int(g["p1_pos"])
	return int(g.get("finish", 0))


func in_phase_one(g: Dictionary, lap: int) -> bool:
	return int(g.get("p1_to", 0)) > 0 and int(g.get("p1_pos", 0)) > 0 and lap <= int(g["p1_to"])


func _rival_of(e: RaceEntry) -> RaceEntry:
	var nm := String(e.plan_goal.get("rival", ""))
	if nm == "":
		return null
	for o in race.entries:
		if o.name == nm:
			return o
	return null


func _physics_process(delta: float) -> void:
	var __t := Perf.t()
	_physics_tick(delta)
	Perf.add("target_tracker", __t)


func _physics_tick(delta: float) -> void:
	if race.state != RaceManager.State.RACING:
		return
	_t += delta
	if _t < CHECK_EVERY:
		return
	_t = 0.0
	for e in race.entries:
		if e.plan_goal.is_empty() or e.retired or e.finished or e.ai == null:
			continue
		var g: Dictionary = e.plan_goal
		var lap := maxi(e.lap_count, 0) + 1
		var want := target_for(g, lap)
		var pos := e.position
		var push: float = g["push"]
		var pace := 1.0
		var why := ""
		if pos > want:
			pace = 1.0 + push
			why = "push"
		elif pos < want and in_phase_one(g, lap):
			pace = 0.985                                  # ahead of the plan: save the tyres
			why = "save"
		var rv := _rival_of(e)
		if rv != null and not rv.retired and rv.total > e.total and race.gap_between(rv, e) < 8.0 and pace < 1.0 + push:
			pace = 1.0 + push * 0.8
			why = "rival"
		var fl := int(g.get("floor", 0))
		if fl > 0 and pos >= fl:
			pace = 1.0 + push
			why = "floor"
		if e.tyres.wear > 0.85:
			pace = minf(pace, 1.0)
		if e.damage > 0.4:
			pace = minf(pace, 0.985)
		g["status"] = _status_text(e, g, lap, want, why)
		g["ok"] = pos <= want and (fl <= 0 or pos < fl)
		if bool(g.get("auto", true)):
			e.ai.pace = move_toward(e.ai.pace, pace, 0.01)


func _status_text(e: RaceEntry, g: Dictionary, lap: int, want: int, why: String) -> String:
	var s := ""
	if in_phase_one(g, lap):
		s = "Hold P%d to lap %d, then P%d" % [want, int(g["p1_to"]), int(g.get("finish", 0))]
	else:
		s = "Target P%d" % want
	s += "  (now P%d)" % e.position
	if not bool(g.get("auto", true)):
		s += "  MANUAL"
	elif why == "push":
		s += "  pushing"
	elif why == "save":
		s += "  saving"
	elif why == "rival":
		s += "  chasing %s" % UiStyle.code_for(String(g.get("rival", "")))
	return s


func _on_lap(e: RaceEntry) -> void:
	if e.plan_goal.is_empty():
		return
	var g: Dictionary = e.plan_goal
	var lap: int = e.lap_count                         # the lap just completed
	var want := target_for(g, lap)
	var bucket := 0 if in_phase_one(g, lap) else 1
	g["laps_ok"][bucket] = int(g["laps_ok"][bucket]) + (1 if e.position <= want else 0)
	g["laps_n"] = g.get("laps_n", [0, 0])
	g["laps_n"][bucket] = int(g["laps_n"][bucket]) + 1
	var fl := int(g.get("floor", 0))
	if fl > 0 and e.position >= fl:
		g["floor_hit"] = true
	# The plan moves on: tell the principal (and re-arm auto pace if he took over).
	if int(g.get("p1_to", 0)) > 0 and lap == int(g["p1_to"]) and not _phase_said.has(e.name):
		_phase_said[e.name] = true
		g["auto"] = true
		if engineer != null:
			engineer.say("%s: lap %d done, the plan moves on - now target P%d." % [e.name, lap, int(g.get("finish", 0))], 1)


## Results for the briefing: {driver: [{kind, met, text, w}]}.
func results() -> Dictionary:
	var out := {}
	for e in race.entries:
		if e.plan_goal.is_empty():
			continue
		var g: Dictionary = e.plan_goal
		var items: Array = []
		var start := e.box + 1
		if int(g.get("quali", 0)) > 0:
			items.append({"kind": "quali", "met": start <= int(g["quali"]), "text": "Qualify P%d or better (started P%d)" % [g["quali"], start], "w": 1.0})
		if int(g.get("p1_to", 0)) > 0 and int(g.get("p1_pos", 0)) > 0:
			var n: int = int((g.get("laps_n", [0, 0]) as Array)[0])
			var ok: int = int((g["laps_ok"] as Array)[0])
			items.append({"kind": "phase", "met": n > 0 and float(ok) / float(n) >= 0.7, "text": "Hold P%d for the first %d laps (%d of %d laps on target)" % [g["p1_pos"], g["p1_to"], ok, n], "w": 1.0})
		var pos := e.position if e.finished else 0
		items.append({"kind": "finish", "met": pos > 0 and pos <= int(g["finish"]), "text": "Finish P%d or better (%s)" % [g["finish"], ("P%d" % pos) if pos > 0 else "DNF"], "w": 2.0})
		if int(g.get("floor", 0)) > 0:
			items.append({"kind": "floor", "met": not bool(g.get("floor_hit", false)) and (pos == 0 or pos < int(g["floor"])), "text": "Never drop to P%d or lower" % g["floor"], "w": 1.0})
		var rv := _rival_of(e)
		if rv != null:
			var rpos := rv.position if rv.finished else 0
			items.append({"kind": "rival", "met": pos > 0 and (rpos == 0 or pos < rpos), "text": "Finish ahead of %s (%s)" % [rv.name, ("P%d" % rpos) if rpos > 0 else "DNF"], "w": 1.0})
		out[e.name] = items
	return out
