extends Node3D
## Race session: wires track, race manager (grid + AI), cameras, weather and HUD.
## Run with `-- --selftest` for a headless all-AI race (no player input needed).

var track: Track
var race: RaceManager
var rig: CameraRig
var weather: WeatherSystem
var hud: Hud

var selftest := false
var storm_at := -1.0

# Screenshot hook: `-- --selftest --shots=<dir>` renders a scripted tour and saves PNGs.
var shots_dir := ""
var _shots: Array[Dictionary] = [
	{"name": "1_grid_lights", "when": "lights", "cam": 0},
	{"name": "2_chase_dry", "rt": 7.0, "cam": 0},
	{"name": "3_cockpit", "rt": 9.0, "cam": 1},
	{"name": "4_tcam", "rt": 11.0, "cam": 2},
	{"name": "5_nose", "rt": 13.0, "cam": 3},
	{"name": "6_tv", "rt": 15.0, "cam": 4},
	{"name": "7_chase_storm", "rt": 18.0, "cam": 0, "storm": true},
]
var _shot_i := 0
var _shot_busy := false


func _ready() -> void:
	selftest = "--selftest" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
		if a.begins_with("--storm-at="):
			storm_at = a.get_slice("=", 1).to_float()
	_setup_input()

	track = Track.new()
	add_child(track)

	weather = WeatherSystem.new()
	weather.changed.connect(func(_g: float, wet: float) -> void: track.set_wetness(wet))
	add_child(weather)
	if "--storm" in OS.get_cmdline_user_args():  # test hook
		weather.apply(WeatherSystem.Type.STORM)

	race =RaceManager.new()
	race.track = track
	race.weather = weather
	race.verbose = selftest
	race.player_ai = selftest
	race.solo = "--solo" in OS.get_cmdline_user_args()
	add_child(race)
	weather.follow = race.player.car

	rig = CameraRig.new()
	rig.car = race.player.car
	rig.track = track
	add_child(rig)

	hud = Hud.new()
	add_child(hud)


func _setup_input() -> void:
	if InputMap.has_action("throttle"):
		return  # scene was reloaded; bindings already exist
	var keys := {
		"throttle": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
		"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"camera": [KEY_C], "weather": [KEY_E], "reset": [KEY_R], "restart": [KEY_ENTER, KEY_KP_ENTER],
		"pit": [KEY_P], "tyre_next": [KEY_T],
		"tyre_0": [KEY_1], "tyre_1": [KEY_2], "tyre_2": [KEY_3], "tyre_3": [KEY_4],
	}
	for action: String in keys:
		InputMap.add_action(action)
		for k: int in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k as Key
			InputMap.action_add_event(action, ev)
	_axis("throttle", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_axis("steer_left", JOY_AXIS_LEFT_X, -1.0)
	_axis("steer_right", JOY_AXIS_LEFT_X, 1.0)
	_button("camera", JOY_BUTTON_Y)
	_button("weather", JOY_BUTTON_X)
	_button("reset", JOY_BUTTON_BACK)
	_button("restart", JOY_BUTTON_START)
	_button("pit", JOY_BUTTON_B)
	_button("tyre_next", JOY_BUTTON_DPAD_UP)


func _axis(action: String, axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)


func _button(action: String, button: JoyButton) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera"):
		rig.cycle()
	elif event.is_action_pressed("weather"):
		weather.cycle()
	elif event.is_action_pressed("reset"):
		race.reset_to_track(race.player)
	elif event.is_action_pressed("restart"):
		get_tree().reload_current_scene()
	elif event.is_action_pressed("pit"):
		race.toggle_pit(race.player)
	elif event.is_action_pressed("tyre_next"):
		race.cycle_tyre(race.player)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_tree().quit()
	else:
		for c in TyreState.DATA.size():
			if event.is_action_pressed("tyre_%d" % c):
				race.select_tyre(race.player, c)
				return


func _physics_process(_delta: float) -> void:
	var car := race.player.car
	if race.player.manual and race.player.pit_state == RaceEntry.Pit.NONE:
		car.driver_assists = true
		car.throttle_in = Input.get_action_strength("throttle")
		car.brake_in = Input.get_action_strength("brake")
		car.steer_in = Input.get_axis("steer_left", "steer_right")
	_update_hud()

	if storm_at > 0.0 and race.race_time > storm_at:  # test hook: sudden storm
		storm_at = -1.0
		weather.apply(WeatherSystem.Type.STORM)
		print("[weather] storm at %.0fs" % race.race_time)
	if selftest and (race.state == RaceManager.State.FINISHED or race.race_time > 400.0):
		get_tree().quit()


func _process(_delta: float) -> void:
	if shots_dir == "" or _shot_busy or _shot_i >= _shots.size():
		return
	var sh: Dictionary = _shots[_shot_i]
	var ready_now := false
	if sh.get("when", "") == "lights":
		ready_now = race.state == RaceManager.State.COUNTDOWN and race.lights >= 3
	else:
		ready_now = race.is_racing() and race.race_time >= float(sh["rt"])
	if ready_now:
		_take_shot(sh)


func _take_shot(sh: Dictionary) -> void:
	_shot_busy = true
	rig.mode = sh["cam"]
	rig._apply_mode()
	if sh.get("storm", false):
		weather.apply(WeatherSystem.Type.STORM)
	for i in 8:  # let the camera settle / rain fall
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_png("%s/%s.png" % [shots_dir, sh["name"]])
	print("[shot] ", sh["name"])
	_shot_i += 1
	_shot_busy = false
	if _shot_i >= _shots.size():
		get_tree().quit()


func _update_hud() -> void:
	var p := race.player
	hud.set_lights(race.lights if race.state == RaceManager.State.COUNTDOWN else -1)

	var lap := clampi(p.lap_count + 1, 1, RaceManager.LAPS)
	var lap_time := race.race_time - p.lap_start
	var status := ""
	match race.state:
		RaceManager.State.GRID:
			status = "   Get ready..."
		RaceManager.State.COUNTDOWN:
			status = "   Lights!"
	hud.info.text = "P%d/%d   LAP %d/%d   %s%s\nLast %s   Best %s\nCam: %s   Weather: %s" % [
		p.position, race.entries.size(), lap, RaceManager.LAPS, hud.fmt_time(lap_time), status,
		hud.fmt_time(p.last_lap), hud.fmt_time(p.best_lap), rig.mode_name(), weather.weather_name()]
	hud.speed.text = "%d km/h\nGear %s" % [int(absf(p.car.forward_speed) * 3.6), p.car.gear_text()]

	var lines: Array[String] = []
	for e in race.order:
		var gap := ""
		if e.finished:
			gap = hud.fmt_time(e.finish_time)
		elif e.position > 1 and race.is_racing():
			gap = "+%.1fs" % race.gap_to_leader(e)
		if e.in_pit_sequence():
			gap = "PIT"
		lines.append("%s%d  %-9s [%s] %s" % [
			">" if e.is_player else " ", e.position, e.name, TyreState.compound_letter(e.tyres.compound), gap])
	hud.board.text = "\n".join(lines)

	# Tyre panel + pit status.
	var t := p.tyres
	var pit_note := ""
	match p.pit_state:
		RaceEntry.Pit.NONE:
			if p.pit_request:
				pit_note = "BOX BOX - pitting at next entry for %s  [P cancel]" % TyreState.compound_name(p.next_compound)
			else:
				pit_note = "Next set: %s   [P] request pit stop" % TyreState.compound_name(p.next_compound)
		RaceEntry.Pit.APPROACH:
			pit_note = "PIT ENTRY - limiter on, autopilot"
		RaceEntry.Pit.IN_LANE, RaceEntry.Pit.EXITING:
			pit_note = "PIT LANE - 80 km/h"
		RaceEntry.Pit.SERVICE:
			pit_note = "PIT STOP - changing tyres  %.1fs" % maxf(p.pit_timer, 0.0)
	if not p.mandatory_done() and race.is_racing():
		pit_note += "\nMandatory: use 2 compounds (+%ds penalty)" % int(RaceManager.MANDATORY_PENALTY)
	hud.tyre.text = "TYRES  %s (%s)   wear %d%%   %s\n%s" % [
		TyreState.compound_name(t.compound), TyreState.compound_letter(t.compound),
		int(t.wear * 100.0), t.temp_label(), pit_note]
	hud.tyre.add_theme_color_override("font_color", TyreState.compound_color(t.compound))

	if race.state == RaceManager.State.FINISHED:
		var res: Array[String] = ["CLASSIFICATION", ""]
		for e in race.order:
			var tm := hud.fmt_time(e.finish_time + e.penalty) if e.finished else "DNF"
			res.append("%d  %-9s %s%s" % [e.position, e.name, tm, "  (+10s)" if e.penalty > 0.0 else ""])
		res.append("")
		res.append("Press Enter to race again")
		hud.banner.text = "\n".join(res)
	elif p.finished:
		hud.banner.text = "CHEQUERED FLAG\nP%d" % p.position
	else:
		hud.banner.text = ""
