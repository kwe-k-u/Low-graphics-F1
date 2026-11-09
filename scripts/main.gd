extends Node3D
## Race session: wires the track, race manager (grid + AI), cameras, weather, race engineer, HUD and audio.
## Test hooks (after `--`): --selftest (all-AI race, then quit), --solo, --storm, --storm-at=<s>, --shots=<dir>,
## --quality=<0..2>, --mute.

var track: Track
var race: RaceManager
var rig: CameraRig
var weather: WeatherSystem
var engineer: RaceEngineer
var line: RacingLine
var hud: Hud
var audio: RaceAudio
var bot: HumanBot
var pause: PauseMenu
var setup_menu: SetupMenu
var career_mode := false
var _recorded := false
var bot_limit := 400.0

var selftest := false
var storm_at := -1.0
var quality := 1
var bench := false
var _bench_frames := 0
var _bench_t0 := 0
var _bench_worst := 0.0

# Screenshot hook: `-- --selftest --shots=<dir>` renders a scripted tour and saves PNGs.
var shots_dir := ""
var _shots: Array[Dictionary] = [
	{"name": "1_grid_lights", "when": "lights", "cam": 0},
	{"name": "2_chase_dry", "rt": 8.0, "cam": 0},
	{"name": "3_cockpit", "rt": 10.0, "cam": 1},
	{"name": "4_tcam", "rt": 12.0, "cam": 2},
	{"name": "5_nose", "rt": 14.0, "cam": 3},
	{"name": "6_tv", "rt": 16.0, "cam": 4},
	{"name": "6b_chase_line", "rt": 18.0, "cam": 0},
	{"name": "7_strategy", "rt": 20.0, "cam": 0, "report": true},
	{"name": "8_chase_storm", "rt": 23.0, "cam": 0, "storm": true},
	{"name": "9_pause", "rt": 25.0, "cam": 0, "pause": true},
	{"name": "10_setup", "rt": 25.5, "cam": 0, "setup": true},
]
var _shot_i := 0
var _shot_busy := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	selftest = "--selftest" in args
	for a in args:
		if a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
		elif a.begins_with("--storm-at="):
			storm_at = a.get_slice("=", 1).to_float()
		elif a == "--bench":
			bench = true
		elif a.begins_with("--bot-limit="):
			bot_limit = a.get_slice("=", 1).to_float()
		elif a.begins_with("--quality="):
			quality = clampi(a.get_slice("=", 1).to_int(), 0, 2)
	_setup_input()
	if "--shots-quick" in args:   # two shots only: chase + TV (used to preview circuits)
		var prefix := ""
		for a in args:
			if a.begins_with("--shots-prefix="):
				prefix = a.get_slice("=", 1)
		_shots = [{"name": prefix + "chase", "rt": 9.0, "cam": 0}, {"name": prefix + "tv", "rt": 15.0, "cam": 4}]
	var cfg: Dictionary = Game.pending
	career_mode = cfg.get("mode", "") == "career"

	track = Track.new()
	track.circuit_idx = int(cfg.get("circuit", 0))
	for a in args:
		if a.begins_with("--circuit="):
			track.circuit_idx = a.get_slice("=", 1).to_int()
			cfg["laps"] = Circuits.laps_for(track.circuit_idx, 5)
	add_child(track)

	var scenery := TrackScenery.new()
	scenery.track = track
	scenery.styles = Circuits.get_circuit(track.circuit_idx).get("props", [])
	add_child(scenery)
	scenery.build()

	weather = WeatherSystem.new()
	weather.daylight = float(Circuits.get_circuit(track.circuit_idx).get("daylight", 1.0))
	weather.changed.connect(func(_g: float, wet: float) -> void: track.set_wetness(wet))
	add_child(weather)
	if int(cfg.get("weather", -1)) >= 0:
		weather.apply(int(cfg["weather"]))
	if "--storm" in args:
		weather.apply(WeatherSystem.Type.STORM)

	race = RaceManager.new()
	race.track = track
	race.weather = weather
	race.verbose = selftest
	race.player_ai = selftest
	race.solo = "--solo" in args
	race.laps = int(cfg.get("laps", 5))
	race.grid.assign(cfg.get("grid", []))
	race.setup = Game.setup
	race.debug_ai = "--ai-debug" in args
	add_child(race)
	weather.follow = race.player.car

	rig = CameraRig.new()
	rig.car = race.player.car
	rig.track = track
	add_child(rig)

	line = RacingLine.new()
	line.track = track
	line.race = race
	line.weather = weather
	add_child(line)

	engineer = RaceEngineer.new()
	engineer.race = race
	engineer.track = track
	engineer.weather = weather
	add_child(engineer)

	hud = Hud.new()
	add_child(hud)
	hud.setup(race, track, weather, rig, engineer, line)

	var headless := DisplayServer.get_name() == "headless"
	if not headless:
		audio = RaceAudio.new()
		add_child(audio)
		audio.setup(race, rig, weather, engineer, track)
		if "--mute" in args:
			audio.toggle_mute()
	hud.overview.title = String(Circuits.get_circuit(track.circuit_idx)["name"]).to_upper()
	hud.results.career = career_mode
	pause = PauseMenu.new()
	add_child(pause)
	pause.configure(not career_mode)
	pause.resumed.connect(func() -> void: pass)
	pause.setup_requested.connect(func() -> void: setup_menu.show_menu(Game.setup))
	pause.restart_requested.connect(func() -> void: get_tree().paused = false; get_tree().reload_current_scene())
	pause.quit_requested.connect(Game.to_menu)
	setup_menu = SetupMenu.new()
	add_child(setup_menu)
	setup_menu.changed.connect(func() -> void: race.player.car.apply_setup(Game.setup))
	setup_menu.closed.connect(func() -> void: if pause.open_from_setup: pause.show_menu())
	engineer.start()
	_apply_quality(quality)
	if "--bot" in args:   # keyboard-style test driver (see human_bot.gd)
		bot = HumanBot.new()
		bot.car = race.player.car
		bot.track = track
		bot.line = line
		bot.entry = race.player
		bot.debug = "--ai-debug" in args
		for a in args:
			if a.begins_with("--bot-debug="):
				bot.debug = true
				bot.debug_from = a.get_slice("=", 1).get_slice(",", 0).to_float()
				bot.debug_to = a.get_slice("=", 1).get_slice(",", 1).to_float()
			if a.begins_with("--bot-gain="):
				bot.tap_gain = a.get_slice("=", 1).to_float()
			if a.begins_with("--bot-reaction="):
				bot.reaction = a.get_slice("=", 1).to_float()
		bot.analog_steer = "--bot-analog-steer" in args
		bot.analog_pedals = "--bot-analog-pedals" in args
		add_child(bot)
	if bench:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0


func _apply_quality(level: int) -> void:
	quality = level
	get_viewport().scaling_3d_scale = [0.67, 0.85, 1.0][level]
	weather.set_quality(level)


func _setup_input() -> void:
	if InputMap.has_action("throttle"):
		return  # scene was reloaded; bindings already exist
	var keys := {
		"throttle": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
		"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"camera": [KEY_C], "weather": [KEY_E], "reset": [KEY_R], "restart": [KEY_ENTER, KEY_KP_ENTER],
		"pit": [KEY_P], "tyre_next": [KEY_T], "strategy": [KEY_G], "help": [KEY_H], "mute": [KEY_M],
		"quality": [KEY_F2], "line": [KEY_L], "setup": [KEY_TAB], "bias_down": [KEY_BRACKETLEFT], "bias_up": [KEY_BRACKETRIGHT],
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
	_button("strategy", JOY_BUTTON_DPAD_DOWN)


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
		if career_mode:
			if _recorded:
				Game.to_menu()
		else:
			get_tree().reload_current_scene()
	elif event.is_action_pressed("setup"):
		pause.open_from_setup = false
		setup_menu.show_menu(Game.setup)
	elif event.is_action_pressed("bias_down") or event.is_action_pressed("bias_up"):
		Game.setup.adjust("brake_bias", -1 if event.is_action_pressed("bias_down") else 1)
		race.player.car.apply_setup(Game.setup)
		hud.toast("Brake bias %.1f%% front" % Game.setup.get_value("brake_bias"))
	elif event.is_action_pressed("pit"):
		race.toggle_pit(race.player)
	elif event.is_action_pressed("tyre_next"):
		race.cycle_tyre(race.player)
	elif event.is_action_pressed("strategy"):
		engineer.request_report()
	elif event.is_action_pressed("help"):
		hud.toggle_help()
	elif event.is_action_pressed("mute"):
		if audio != null:
			hud.toast("Sound OFF" if audio.toggle_mute() else "Sound ON")
	elif event.is_action_pressed("line"):
		line.visible = not line.visible
		hud.toast("Racing line: %s" % ("ON" if line.visible else "OFF"))
	elif event.is_action_pressed("quality"):
		_apply_quality((quality + 1) % 3)
		hud.toast("Graphics: %s" % ["LOW", "MEDIUM", "HIGH"][quality])
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		pause.open_from_setup = true
		pause.show_menu()
	else:
		for c in TyreState.DATA.size():
			if event.is_action_pressed("tyre_%d" % c):
				race.select_tyre(race.player, c)
				return


func _physics_process(_delta: float) -> void:
	var car := race.player.car
	if bot == null and race.player.manual and race.player.pit_state == RaceEntry.Pit.NONE:
		car.driver_assists = true
		car.throttle_in = Input.get_action_strength("throttle")
		car.brake_in = Input.get_action_strength("brake")
		car.steer_in = Input.get_axis("steer_left", "steer_right")

	if storm_at > 0.0 and race.race_time > storm_at:  # test hook: sudden storm
		storm_at = -1.0
		weather.apply(WeatherSystem.Type.STORM)
		print("[weather] storm at %.0fs" % race.race_time)
	if career_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var order: Array[Dictionary] = []
		for e in race.order:
			order.append({"name": e.name, "finished": e.finished, "is_player": e.is_player})
		Game.record_career_race(order)
		hud.results.summary = Game.last_result
		if selftest:
			var c := Game.career
			print("[career] recorded: %s | money $%s rep %.1f rating %.2f | round now %d | standings P%d" % [Game.last_result, Career.fmt_money(c.money), c.reputation, c.rating, c.round_idx, c.player_standing()])
	if bot != null and (race.player.finished or race.race_time > bot_limit):
		print("[bot] position P%d  laps %d  best %.2fs  offtrack %.1fs  spins %d  resets %d  finished %s" % [
			race.player.position, maxi(race.player.lap_count, 0), race.player.best_lap, bot.offtrack_s, bot.spins,
			race.player.resets, race.player.finished])
		get_tree().quit()
	if selftest and shots_dir == "" and (race.state == RaceManager.State.FINISHED or race.race_time > 400.0):
		get_tree().quit()


func _process(delta: float) -> void:
	if bench and race.is_racing() and race.race_time > 3.0:
		if _bench_frames == 0:
			_bench_t0 = Time.get_ticks_msec()
		_bench_frames += 1
		_bench_worst = maxf(_bench_worst, delta)
		if race.race_time > 18.0:
			var secs := (Time.get_ticks_msec() - _bench_t0) / 1000.0
			print("[bench] quality=%d  %.1f fps avg over %.1fs  (worst frame %.0f ms)" % [quality, _bench_frames / secs, secs, _bench_worst * 1000.0])
			get_tree().quit()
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
	if sh.get("report", false):
		engineer.request_report()
	if sh.get("pause", false):
		pause.show_menu()
	if sh.get("setup", false):
		setup_menu.show_menu(Game.setup)
	for i in 10:  # let the camera settle / rain fall / panels redraw
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_png("%s/%s.png" % [shots_dir, sh["name"]])
	print("[shot] ", sh["name"])
	if sh.get("pause", false):
		pause.hide_menu()
	if sh.get("setup", false):
		setup_menu.close_menu()
	_shot_i += 1
	_shot_busy = false
	if _shot_i >= _shots.size():
		get_tree().quit()
