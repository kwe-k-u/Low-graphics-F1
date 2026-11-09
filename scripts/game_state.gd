extends Node
## Autoload "Game": state that outlives scenes - the player's set-up, the career, and the pending race config -
## plus scene changes between the menu and the race.

const MENU_SCENE := "res://menu.tscn"
const RACE_SCENE := "res://main.tscn"

var setup := CarSetup.new()
var career: Career
var pending := {}                # race config for the next race scene; empty = a default quick race
var manager: ManagerCareer = null  # the Team Principal career, if one is loaded
var in_manager_flow := false
var last_mgr_result := {}
var in_career_flow := false      # true while the player is inside a career (menu returns to the hub)
var last_result := {}            # summary of the last recorded career race, shown on the results panel


const PREFS_PATH := "user://prefs.cfg"
var camera_mode := 0             # remembered between races (and launches)
var lap_level := 0               # 0 Rookie, 1 Racer, 2 Tournament
const LAP_LEVELS: Array[String] = ["Rookie", "Racer", "Tournament"]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	setup.load_saved()
	var cf := ConfigFile.new()
	if cf.load(PREFS_PATH) == OK:
		camera_mode = int(cf.get_value("race", "camera_mode", 0))
		lap_level = int(cf.get_value("race", "lap_level", 0))


## Staff member for a role: the career's hire, or the team's free default (a quick race uses a middling one).
func staff_for(role: String) -> Dictionary:
	if manager != null and in_manager_flow and manager.staff.has(role):
		return manager.staff[role]
	if career != null and career.staff.has(role):
		return career.staff[role]
	var d := Staff.default_member(role)
	if career == null:
		d["exp"] = 50
		d["judg"] = 55
	return d


func save_prefs() -> void:
	var cf := ConfigFile.new()
	cf.set_value("race", "camera_mode", camera_mode)
	cf.set_value("race", "lap_level", lap_level)
	cf.save(PREFS_PATH)


func start_practice() -> void:
	in_career_flow = true
	pending = career.practice_config()
	_go(RACE_SCENE)


func start_quick_race(weather := -1, level := 0, circuit := 0) -> void:
	lap_level = level
	save_prefs()
	pending = {"mode": "quick", "laps": Circuits.laps_for(circuit, 5, level), "weather": weather, "circuit": circuit,
		"venue": Circuits.get_circuit(circuit)["name"]}
	_go(RACE_SCENE)


func start_tp_race(team_idx := 0, weather := -1, level := 0, circuit := 6) -> void:
	lap_level = level
	save_prefs()
	pending = {"mode": "tp", "grid": TpMode.grid(team_idx, randi() % 1000), "laps": Circuits.laps_for(circuit, 5, level), "weather": weather,
		"circuit": circuit, "venue": Circuits.get_circuit(circuit)["name"], "team": SeriesData.TEAMS[2][team_idx][0]}
	_go(RACE_SCENE)


func start_manager_race() -> void:
	in_manager_flow = true
	pending = manager.race_config(lap_level)
	_go(RACE_SCENE)


## Called once when a manager-career race is classified.
func record_manager_race(order: Array[Dictionary], extra := {}) -> void:
	if manager == null or pending.get("mode", "") != "manager":
		return
	last_mgr_result = manager.record_race(order, extra)
	manager.save()


func start_career_race() -> void:
	in_career_flow = true
	pending = career.race_config(lap_level)
	_go(RACE_SCENE)


## Called once when a career race is classified: awards points/money and saves.
func record_career_race(order: Array[Dictionary], extra := {}) -> void:
	if career == null or pending.get("mode", "") != "career":
		return
	last_result = career.record_race(order, extra)
	career.save()


func to_menu() -> void:
	pending = {}
	_go(MENU_SCENE)


func _go(path: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)
