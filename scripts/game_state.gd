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
var junior: JuniorCareer = null  # the karting years (age 9 to 16), if one is loaded
var in_junior_flow := false


const PREFS_PATH := "user://prefs.cfg"
var camera_mode := 0             # remembered between races (and launches)
var volume := 0.8                # master volume 0..1
var music_volume := 0.7          # 0..1
var effects_volume := 1.0        # race sounds 0..1
var race_music := 1              # 0 off, 1 quiet under the engines, 2 louder
var music: MusicPlayer
var fullscreen := false
var quality_pref := 1            # 0 low, 1 medium, 2 high (remembered)
var tutorial_seen := false
var lap_level := 0               # 0 Rookie, 1 Racer, 2 Tournament
const LAP_LEVELS: Array[String] = ["Rookie", "Racer", "Tournament"]
var difficulty := 2              # AI pace, see DIFFICULTIES
var adaptive_ai := false         # the AI field drifts towards your lap times during a race
var save_slot := 1               # which of the SaveSlots the careers load from and save to
const DIFFICULTIES: Array[String] = ["Easy", "Medium", "Hard", "Pro", "Legend"]
const DIFF_GRIP: Array[float] = [0.86, 0.93, 1.0, 1.02, 1.035]    # share of their usual grip the AI dares to use
const DIFF_POWER: Array[float] = [0.97, 0.985, 1.0, 1.0, 1.015]   # and the power of their cars


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	setup.load_saved()
	var cf := ConfigFile.new()
	if cf.load(PREFS_PATH) == OK:
		camera_mode = int(cf.get_value("race", "camera_mode", 0))
		lap_level = int(cf.get_value("race", "lap_level", 0))
		volume = float(cf.get_value("settings", "volume", 0.8))
		fullscreen = bool(cf.get_value("settings", "fullscreen", false))
		quality_pref = int(cf.get_value("settings", "quality", 1))
		tutorial_seen = bool(cf.get_value("settings", "tutorial_seen", false))
		music_volume = float(cf.get_value("settings", "music_volume", 0.7))
		effects_volume = float(cf.get_value("settings", "effects_volume", 1.0))
		race_music = int(cf.get_value("settings", "race_music", 1))
		difficulty = clampi(int(cf.get_value("race", "difficulty", 2)), 0, DIFFICULTIES.size() - 1)
		adaptive_ai = bool(cf.get_value("race", "adaptive_ai", false))
		save_slot = clampi(int(cf.get_value("settings", "save_slot", 1)), 1, SaveSlots.COUNT)
	SaveSlots.current = save_slot
	_make_buses()
	music = MusicPlayer.new()
	add_child(music)
	apply_settings()


## Master > Music (menu and race music) and Race (engines, tyres, crowd, radio). Built in code so no bus layout file is needed.
func _make_buses() -> void:
	for b in ["Music", "Race"]:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")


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


## Master volume, window mode and the window title (an exported debug build would otherwise say "(DEBUG)").
func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(maxf(music_volume, 0.0001)))
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_title("Apex Academy")


func save_prefs() -> void:
	var cf := ConfigFile.new()
	cf.set_value("race", "camera_mode", camera_mode)
	cf.set_value("race", "lap_level", lap_level)
	cf.set_value("race", "difficulty", difficulty)
	cf.set_value("race", "adaptive_ai", adaptive_ai)
	cf.set_value("settings", "save_slot", save_slot)
	cf.set_value("settings", "volume", volume)
	cf.set_value("settings", "fullscreen", fullscreen)
	cf.set_value("settings", "quality", quality_pref)
	cf.set_value("settings", "tutorial_seen", tutorial_seen)
	cf.set_value("settings", "music_volume", music_volume)
	cf.set_value("settings", "effects_volume", effects_volume)
	cf.set_value("settings", "race_music", race_music)
	cf.save(PREFS_PATH)


func start_junior_race() -> void:
	in_junior_flow = true
	pending = junior.race_config()
	_go(RACE_SCENE)


## Called once when a playable junior race is classified.
func record_junior_race(order: Array, extra := {}) -> void:
	if junior == null or pending.get("mode", "") != "junior":
		return
	junior.record_event(order, true, extra)
	junior.save()


func start_practice() -> void:
	in_career_flow = true
	pending = career.practice_config()
	_go(RACE_SCENE)


func start_quali() -> void:
	in_career_flow = true
	pending = career.quali_config()
	_go(RACE_SCENE)


## `changes` = in-race weather changes (WeatherSystem.make_forecast), empty = the weather holds.
func start_quick_race(weather := -1, level := 0, circuit := 0, changes: Array = []) -> void:
	lap_level = level
	save_prefs()
	pending = {"mode": "quick", "laps": Circuits.laps_for(circuit, 5, level), "weather": weather, "circuit": circuit,
		"venue": Circuits.get_circuit(circuit)["name"], "weather_changes": changes}
	_go(RACE_SCENE)


## Time trial: alone on track with your ghost, every lap goes into the records.
func start_time_trial(circuit: int, weather := 0) -> void:
	pending = {"mode": "timetrial", "laps": 99, "weather": weather, "circuit": circuit, "venue": Circuits.get_circuit(circuit)["name"],
		"weather_changes": [], "overtake": "none", "no_pits": true, "rubber": 1.0}
	_go(RACE_SCENE)


## A challenge scenario (TimeTrials.CHALLENGES).
func start_challenge(id: String) -> void:
	var ch := TimeTrials.get_challenge(id)
	if ch.is_empty():
		return
	var changes: Array = []
	if ch.has("rain_at"):
		changes = [{"at": float(ch["rain_at"]), "type": WeatherSystem.Type.RAIN}]
	pending = {"mode": "challenge", "challenge": id, "grid": RaceManager.default_grid(int(ch["grid"]) - 1), "laps": int(ch["laps"]),
		"weather": int(ch["weather"]), "circuit": int(ch["circuit"]), "venue": Circuits.get_circuit(int(ch["circuit"]))["name"], "weather_changes": changes,
		"difficulty": int(ch.get("difficulty", difficulty))}
	_go(RACE_SCENE)


func start_tp_race(team_idx := 0, weather := -1, level := 0, circuit := 6, changes: Array = []) -> void:
	start_tp_config(tp_config(team_idx, weather, level, circuit, changes))


## A quick Team Principal race before its strategy meeting: the grid, circuit and weather (with the forecast), and a
## strategy suggestion for each of your cars (automatic strategy on until you choose otherwise).
func tp_config(team_idx := 0, weather := -1, level := 0, circuit := 6, changes: Array = []) -> Dictionary:
	lap_level = level
	save_prefs()
	var cfg := {"mode": "tp", "grid": TpMode.grid(team_idx, randi() % 1000), "laps": Circuits.laps_for(circuit, 5, level), "weather": weather,
		"circuit": circuit, "venue": Circuits.get_circuit(circuit)["name"], "team": SeriesData.TEAMS[2][team_idx][0], "weather_changes": changes}
	plan_tp_grid(cfg["grid"], cfg)
	return cfg


func start_tp_config(cfg: Dictionary) -> void:
	pending = cfg
	_go(RACE_SCENE)


## The engineer, coach and driver's combined strategy for each of the principal's cars that has none yet (the manager
## career brings its own from the weekend meeting). The plan is pre-selected with automatic strategy on.
func plan_tp_grid(specs: Array, cfg: Dictionary, fallback_weather := 0) -> void:
	var circuit := int(cfg.get("circuit", 0))
	var start_w := int(cfg.get("weather", -1)) if int(cfg.get("weather", -1)) >= 0 else fallback_weather
	var pos := 0
	for spec in specs:
		pos += 1
		if not spec.get("tp", false) or spec.has("plan"):
			continue
		var skill := clampf((float(spec.get("ai_skill", 0.95)) - 0.86) / 0.12, 0.0, 1.0)
		spec["plan"] = StrategyAdvisor.suggest({"laps": int(cfg.get("laps", 5)), "lap_s": StrategyAdvisor.approx_lap_s(circuit), "weather": start_w,
			"forecast": cfg.get("weather_changes", []), "wear_mult": float(spec.get("wear_mult", 1.0)), "seed": hash(String(spec["name"])) + circuit,
			"driver": {"name": spec["name"], "skill": skill, "ego": float(spec.get("ego", 50.0)), "morale": float(spec.get("morale", 62.0))},
			"engineer": staff_for("engineer"), "coach": staff_for("coach"), "grid_pos": pos})
		spec["auto_strategy"] = true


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


func start_career_race(sprint := false) -> void:
	in_career_flow = true
	pending = career.race_config(lap_level, sprint)
	_go(RACE_SCENE)


## Called once when a career race is classified: awards points/money and saves.
func record_career_race(order: Array[Dictionary], extra := {}) -> void:
	if career == null or pending.get("mode", "") != "career":
		return
	extra["sprint"] = bool(pending.get("sprint", false))
	last_result = career.record_race(order, extra)
	career.save()


func to_menu() -> void:
	pending = {}
	_go(MENU_SCENE)


func _go(path: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)


## Menu weather pick -> (start type, in-race changes). 0 Random (may change), 1-4 fixed Clear/Overcast/Rain/Storm,
## 5 Changeable (dry start, rain on the way, maybe drying again).
static func weather_pick(sel: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if sel == 5:
		var start: int = [0, 1][rng.randi() % 2]
		return [start, WeatherSystem.make_forecast(start, rng, 1.0)]
	if sel >= 1:
		return [sel - 1, []]
	var w: int = [0, 0, 1, 2, 3][rng.randi() % 5]
	return [w, WeatherSystem.make_forecast(w, rng, 0.35)]
