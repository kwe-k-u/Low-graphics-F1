class_name TimeTrials
extends RefCounted
## Time trial records (your five best laps per circuit, with medal targets) and the challenge scenarios.
## Saved to user://records.cfg.

const PATH := "user://records.cfg"

## Medal targets as a share of the circuit's reference lap (an estimate from the racing line, see `reference_lap`).
const MEDALS := [["Gold", 0.94], ["Silver", 0.97], ["Bronze", 1.0]]   # the test bot (a tidy keyboard driver) laps at about 0.925

## Scenarios: start somewhere specific and reach a goal. goal kinds: finish (pos), win, top (pos) in the wet, clean (no
## track-limit time), gain (places).
const CHALLENGES: Array[Dictionary] = [
	{"id": "back_to_front", "name": "Back to Front", "desc": "Start last at Academy Ring and win in 5 laps.", "circuit": 0, "weather": 0, "grid": 8, "laps": 5, "goal": {"kind": "finish", "pos": 1}},
	{"id": "rain_dance", "name": "Rain Dance", "desc": "Storm at Harbour Grand Prix. Finish on the podium from P6.", "circuit": 1, "weather": 3, "grid": 6, "laps": 4, "goal": {"kind": "finish", "pos": 3}},
	{"id": "hold_on", "name": "Hold the Lead", "desc": "Start on pole at Mountain Pass on Legend difficulty and win.", "circuit": 2, "weather": 0, "grid": 1, "laps": 4, "goal": {"kind": "finish", "pos": 1}, "difficulty": 4},
	{"id": "clean_hands", "name": "Clean Hands", "desc": "Finish in the top four at Monza without leaving the track.", "circuit": 6, "weather": 0, "grid": 5, "laps": 4, "goal": {"kind": "clean", "pos": 4}},
	{"id": "changeable", "name": "Changeable", "desc": "Dry start, rain on the way at Spa. Gain three places.", "circuit": 8, "weather": 1, "grid": 7, "laps": 5, "goal": {"kind": "gain", "places": 3}, "rain_at": 0.35},
	{"id": "night_fight", "name": "Night Fight", "desc": "Night City Circuit from P4 on Pro difficulty: win it.", "circuit": 5, "weather": 0, "grid": 4, "laps": 5, "goal": {"kind": "finish", "pos": 1}, "difficulty": 3},
]


static func _cf() -> ConfigFile:
	var cf := ConfigFile.new()
	cf.load(PATH)
	return cf


static func best_laps(circuit: int) -> Array:
	return _cf().get_value("laps", str(circuit), [])


## Adds a lap; returns its rank (1 = new record) or 0 if it didn't make the top five.
static func add_lap(circuit: int, time: float, name: String) -> int:
	var cf := _cf()
	var list: Array = cf.get_value("laps", str(circuit), [])
	list.append({"t": time, "name": name, "date": Time.get_date_string_from_system()})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
	var rank := 0
	for i in list.size():
		if is_equal_approx(float(list[i]["t"]), time) and String(list[i]["name"]) == name:
			rank = i + 1
			break
	list = list.slice(0, 5)
	cf.set_value("laps", str(circuit), list)
	cf.save(PATH)
	return rank if rank <= 5 else 0


## Reference lap (seconds) for the medals: the advised racing-line speeds over the lap, with a small margin.
static func reference_lap(line_speeds: PackedFloat32Array) -> float:
	var t := 0.0
	for v in line_speeds:
		t += Track.STEP / maxf(v, 5.0)
	return t * 1.03


static func medal(time: float, ref: float) -> String:
	for m in MEDALS:
		if time <= ref * float(m[1]):
			return String(m[0])
	return ""


static func challenge_done(id: String) -> bool:
	return bool(_cf().get_value("challenges", id, false))


static func set_challenge_done(id: String) -> void:
	var cf := _cf()
	cf.set_value("challenges", id, true)
	cf.save(PATH)


static func get_challenge(id: String) -> Dictionary:
	for c in CHALLENGES:
		if c["id"] == id:
			return c
	return {}


## Did the player meet the challenge goal? res: {pos, finished, start, offtrack}
static func goal_met(ch: Dictionary, res: Dictionary) -> bool:
	if not bool(res.get("finished", false)):
		return false
	var g: Dictionary = ch["goal"]
	var pos := int(res.get("pos", 99))
	match String(g["kind"]):
		"finish":
			return pos <= int(g["pos"])
		"clean":
			return pos <= int(g["pos"]) and float(res.get("offtrack", 99.0)) < 0.5
		"gain":
			return int(res.get("start", pos)) - pos >= int(g["places"])
	return false
