class_name TpMode
extends RefCounted
## Team Principal mode: you run one Formula 1 team (two cars) from the pit wall. The drivers are AI; you call the stops,
## pick the tyres, set each car's pace (push / standard / conserve) and watch the race on the TV camera.
## [X] switches car, [P] calls the stop, [T] picks the next tyres, [Up] push, [Down] conserve.

const PACE_NAMES: Array[String] = ["CONSERVE", "STANDARD", "PUSH"]
const PACE_VALUES: Array[float] = [0.95, 1.0, 1.04]


## F1 grid of 5 teams x 2 cars. `team_idx` is the team the human runs (its first car starts as the "selected" car).
static func grid(team_idx: int, seed_v := 0) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150 + seed_v
	var s := SeriesData.series(2)
	var teams: Array = SeriesData.TEAMS[2]
	var names: Array[String] = SeriesData.DRIVER_NAMES.duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := names[i]
		names[i] = names[j]
		names[j] = tmp
	var specs: Array[Dictionary] = []
	var k := 0
	for i in teams.size():
		var qn := SeriesData.team_qn(2, i)
		for seat in 2:
			var skill := clampf(0.55 + qn * 0.30 + rng.randf_range(-0.08, 0.08) - seat * 0.03, 0.4, 0.97)
			var mine := i == team_idx
			specs.append({"name": names[k], "color": Color(String(teams[i][1])), "is_player": mine and seat == 0, "team": teams[i][0],
				"tp": mine, "ai_controlled": mine, "ai_skill": 0.86 + 0.12 * skill,
				"power": float(s["power"]) * (0.92 + 0.16 * qn), "grip": float(s["grip"]) * (0.97 + 0.06 * qn),
				"downforce": float(s["downforce"]) * (0.95 + 0.10 * qn), "pace": qn * 55.0 + skill * 45.0 + rng.randf_range(-4.0, 4.0)})
			k += 1
	specs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["pace"] > b["pace"])
	return specs


static func team_points(order: Array[RaceEntry]) -> int:
	var t := 0
	for i in order.size():
		if order[i].tp_team and order[i].finished and i < SeriesData.POINTS.size():
			t += SeriesData.POINTS[i]
	return t
