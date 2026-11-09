extends Node
## Autoload "Game": state that outlives scenes - the player's set-up, the career, and the pending race config -
## plus scene changes between the menu and the race.

const MENU_SCENE := "res://menu.tscn"
const RACE_SCENE := "res://main.tscn"

var setup := CarSetup.new()
var career: Career
var pending := {}                # race config for the next race scene; empty = a default quick race
var in_career_flow := false      # true while the player is inside a career (menu returns to the hub)
var last_result := {}            # summary of the last recorded career race, shown on the results panel


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	setup.load_saved()


func start_quick_race(weather := -1, laps := 5, circuit := 0) -> void:
	pending = {"mode": "quick", "laps": Circuits.laps_for(circuit, laps), "weather": weather, "circuit": circuit,
		"venue": Circuits.get_circuit(circuit)["name"]}
	_go(RACE_SCENE)


func start_career_race() -> void:
	in_career_flow = true
	pending = career.race_config()
	_go(RACE_SCENE)


## Called once when a career race is classified: awards points/money and saves.
func record_career_race(order: Array[Dictionary]) -> void:
	if career == null or pending.get("mode", "") != "career":
		return
	last_result = career.record_race(order)
	career.save()


func to_menu() -> void:
	pending = {}
	_go(MENU_SCENE)


func _go(path: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)
