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
var junior_mode := false
var practice_mode := false
var quali_mode := false
var tp_mode := false
var manager_mode := false
var timetrial_mode := false
var challenge_mode := false
var _tt_ref := -1.0
var _fail_done: Array[bool] = [false, false, false, false, false, false]
var ghost: GhostLap
var tracker: TargetTracker
var comms: PitWallComms
var _watch_i := -1            # index of the car being watched after the player's own race is over
var _finish_hint := false
var tele: Telemetry
var replay: Replay
var _quit_wait := 0.0
var _max_wet := 0.0


## Time trial: a completed clean lap goes into the records, with a medal against the circuit's reference lap.
func _on_tt_lap(e: RaceEntry) -> void:
	if e != race.player or e.last_lap <= 0.0:
		return
	if _tt_ref < 0.0:
		_tt_ref = TimeTrials.reference_lap(line.speeds)
	var who := Game.career.driver_name if Game.career != null else ("You" if Game.junior == null else Game.junior.driver_name)
	var rank := TimeTrials.add_lap(track.circuit_idx, e.last_lap, who)
	var medal := TimeTrials.medal(e.last_lap, _tt_ref)
	var gold := _tt_ref * float(TimeTrials.MEDALS[0][1])
	var txt := "%s%s%s   (gold %s)" % [UiStyle.fmt_time(e.last_lap), ("   %s MEDAL" % medal.to_upper()) if medal != "" else "", ("   NEW RECORD!" if rank == 1 else ("   #%d in your records" % rank if rank > 0 else "")), UiStyle.fmt_time(gold)]
	hud.toast(txt, 5.0)
	hud.commentary.say("Lap %d: %s" % [e.lap_count, txt], UiStyle.YELLOW if rank == 1 else UiStyle.TEXT)
	if selftest:
		print("[tt] lap %.3f ref %.3f medal '%s' rank %d" % [e.last_lap, _tt_ref, medal, rank])


func _fastest_name() -> String:
	var best := -1.0
	var who := ""
	for e in race.entries:
		if not e.hidden and e.best_lap > 0.0 and (best < 0.0 or e.best_lap < best):
			best = e.best_lap
			who = e.name
	return who
var _recorded := false
var _debriefed := false
var bot_limit := 400.0

var selftest := false
var storm_at := -1.0
var quality := Game.quality_pref
var bench := false
var _bench_frames := 0
var _bench_t0 := 0
var _bench_worst := 0.0
var _bench_ticks0 := 0
var _bench_len := 18.0
var _bench_mon := [0.0, 0.0, 0.0, 0.0, 0.0]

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
		elif a.begins_with("--bench-len="):
			_bench_len = a.get_slice("=", 1).to_float()
		elif a.begins_with("--bot-limit="):
			bot_limit = a.get_slice("=", 1).to_float()
		elif a.begins_with("--quality="):
			quality = clampi(a.get_slice("=", 1).to_int(), 0, 2)
	_setup_input()
	if "--sc-shot" in args:        # test hook: pictures while the safety car is out (use with --sc-test)
		_shots = [{"name": "sc_chase", "rt": 36.0, "cam": 0}, {"name": "sc_tv", "rt": 38.0, "cam": 4}]
	if "--graph" in args:         # test hook: open the principal's graph panel late in the race
		_shots = [{"name": "graph", "rt": 125.0, "cam": 4, "graph": true}]
	if "--trap-shot" in args:     # test hook: park the player's car in the first gravel/sand trap and take one picture
		_shots = [{"name": "trap_chase", "rt": 4.0, "cam": 0}, {"name": "trap_tv", "rt": 4.5, "cam": 4}]
	for a in args:
		if a.begins_with("--quali-shot="):       # test hook: the live qualifying timesheet mid-session
			shots_dir = a.get_slice("=", 1)
			_shots = [{"name": "quali_board", "rt": 70.0, "cam": 0}]
		if a.begins_with("--radio-shot="):       # test hook: the driver's radio with an order to refuse and a penalty to appeal
			shots_dir = a.get_slice("=", 1)
			_shots = [{"name": "radio_panel", "rt": 14.0, "cam": 0, "radio_demo": true}]
		if a.begins_with("--tp-shots="):         # test hook: the pit wall with a request and a penalty to appeal
			shots_dir = a.get_slice("=", 1)
			_shots = [{"name": "tp_wall", "rt": 16.0, "cam": 4, "tp_demo": true}]
	if "--shots-quick" in args:   # two shots only: chase + TV (used to preview circuits)
		var prefix := ""
		for a in args:
			if a.begins_with("--shots-prefix="):
				prefix = a.get_slice("=", 1)
		_shots = [{"name": prefix + "chase", "rt": 9.0, "cam": 0}, {"name": prefix + "tv", "rt": 15.0, "cam": 4}]
	var cfg: Dictionary = Game.pending
	career_mode = cfg.get("mode", "") == "career"
	junior_mode = cfg.get("mode", "") == "junior"
	practice_mode = cfg.get("mode", "") == "practice"
	quali_mode = cfg.get("mode", "") == "qualifying"
	manager_mode = cfg.get("mode", "") == "manager"
	tp_mode = cfg.get("mode", "") == "tp" or manager_mode
	timetrial_mode = cfg.get("mode", "") == "timetrial"
	challenge_mode = cfg.get("mode", "") == "challenge"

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

	if "--force-dry" in args:                               # test hook: a dry race with no weather changes
		cfg["weather"] = 0
		cfg["weather_changes"] = []
	weather = WeatherSystem.new()
	weather.daylight = float(Circuits.get_circuit(track.circuit_idx).get("daylight", 1.0))
	weather.changed.connect(func(_g: float, wet: float) -> void: track.set_wetness(wet))
	add_child(weather)
	if int(cfg.get("weather", -1)) >= 0:
		weather.apply(int(cfg["weather"]))
	if "--storm" in args:
		weather.apply(WeatherSystem.Type.STORM)
	weather.forecast = (cfg.get("weather_changes", []) as Array).duplicate(true)
	for a in args:
		if a.begins_with("--rain-at="):          # test hook: rain arrives when the leader has covered this share of the race
			weather.forecast = [{"at": a.get_slice("=", 1).to_float(), "type": WeatherSystem.Type.RAIN}]
		elif a.begins_with("--dry-at="):         # ... and dries out again
			weather.forecast.append({"at": a.get_slice("=", 1).to_float(), "type": WeatherSystem.Type.OVERCAST})

	race = RaceManager.new()
	race.track = track
	race.weather = weather
	race.verbose = selftest
	race.player_ai = selftest
	race.solo = "--solo" in args or practice_mode or quali_mode or timetrial_mode
	race.strategy = cfg.get("strategy", {})
	race.no_pits = bool(cfg.get("no_pits", false))
	if "--call-early" in args:                              # test hook: call the race 1 s after the player's flag
		race.call_after = 1.0
	race.laps = int(cfg.get("laps", 5))
	race.grid.assign(cfg.get("grid", []))
	race.setup = Game.setup
	race.debug_ai = "--ai-debug" in args
	race.difficulty = int(cfg.get("difficulty", Game.difficulty))
	race.adaptive = Game.adaptive_ai and not tp_mode and not challenge_mode
	for a in args:
		if a.begins_with("--difficulty="):                     # test hook: AI difficulty 0..4
			race.difficulty = clampi(a.get_slice("=", 1).to_int(), 0, Game.DIFFICULTIES.size() - 1)
	if "--adaptive" in args:
		race.adaptive = true
	# Overtaking aids: DRS in F1 / F2 / quick races, push-to-pass in F3, nothing in karts or alone on track.
	var ot := String(cfg.get("overtake", ""))
	if ot == "":
		if junior_mode or practice_mode or quali_mode or timetrial_mode:
			ot = "none"
		elif career_mode and Game.career != null and Game.career.series_idx == 0:
			ot = "p2p"
		else:
			ot = "drs"
	for a in args:
		if a.begins_with("--overtake="):                       # test hook: drs | p2p | none
			ot = a.get_slice("=", 1)
	race.overtake_mode = ot
	if tp_mode:
		Game.plan_tp_grid(race.grid, cfg, weather.current)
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
	race.racing_line = line
	race.rubber = float(cfg.get("rubber", 0.6 if career_mode else 0.25))     # career: practice and qualifying already rubbered it in

	var cue := SlipstreamCue.new()
	cue.race = race
	add_child(cue)
	_build_pit_arch()

	tele = Telemetry.new()
	tele.race = race
	tele.track = track
	tele.line = line
	add_child(tele)

	engineer = RaceEngineer.new()
	engineer.race = race
	engineer.track = track
	engineer.weather = weather
	engineer.tele = tele
	engineer.principal = Game.staff_for("principal")
	engineer.strategy = cfg.get("strategy", {})
	if selftest and "--radio-log" in args:                   # test hook: print the engineer's radio
		engineer.radio.connect(func(t: String, _u: int) -> void: print("[eng %.0fs] %s" % [race.race_time, t]))
	engineer.career_orders = career_mode and Game.career != null
	if engineer.career_orders:
		engineer.rapport = Game.career.rapport
	add_child(engineer)

	hud = Hud.new()
	add_child(hud)
	hud.setup(race, track, weather, rig, engineer, line)
	replay = Replay.new()
	replay.connect_race(race)
	add_child(replay)

	var headless := DisplayServer.get_name() == "headless"
	if not headless:
		audio = RaceAudio.new()
		add_child(audio)
		audio.setup(race, rig, weather, engineer, track)
		if "--mute" in args:
			audio.toggle_mute()
	hud.overview.set_title(String(Circuits.get_circuit(track.circuit_idx)["name"]).to_upper())
	hud.results.career = career_mode or manager_mode or junior_mode
	pause = PauseMenu.new()
	add_child(pause)
	pause.configure(not (career_mode or manager_mode or junior_mode))
	pause.resumed.connect(func() -> void: pass)
	pause.setup_requested.connect(func() -> void: setup_menu.show_menu(Game.setup))
	pause.restart_requested.connect(func() -> void: get_tree().paused = false; get_tree().reload_current_scene())
	pause.quit_requested.connect(Game.to_menu)
	setup_menu = SetupMenu.new()
	add_child(setup_menu)
	setup_menu.changed.connect(func() -> void: race.player.car.apply_setup(Game.setup))
	setup_menu.closed.connect(func() -> void: if pause.open_from_setup: pause.show_menu())
	if tp_mode:
		engineer.auto_call = false
		hud.tp_panel.visible = true
		line.visible = false
		rig.mode = CameraRig.Mode.TV
		rig._apply_mode()
		hud.results.extra_line = ""
		hud.local_map.visible = false
		hud.rear.visible = false
		hud.tower.tp_mode = true
		if manager_mode and not cfg.get("goals", {}).is_empty():
			tracker = TargetTracker.new()
			tracker.race = race
			tracker.goals = cfg["goals"]
			tracker.engineer = engineer
			add_child(tracker)
			tracker.setup()
		hud.tower.mouse_filter = Control.MOUSE_FILTER_STOP
		hud.tower.row_clicked.connect(_on_row_clicked)
		hud.tp_panel.car_picked.connect(_select_car)
		comms = PitWallComms.new()
		comms.race = race
		comms.weather = weather
		comms.engineer = engineer
		comms.eng_staff = Game.staff_for("engineer")
		add_child(comms)
		hud.tp_panel.comms = comms
		hud.tp_panel.command.connect(_tp_command)
		hud.help.on_grid = false
		hud.help.tp_mode = true
		hud.toast("Controlling %s.  Click a car on the pit wall to switch." % race.player.name, 6.0)
	if quali_mode and Game.career != null:
		_setup_quali_board()
	if timetrial_mode:
		race.lap_done.connect(_on_tt_lap)
		hud.toast("TIME TRIAL  -  %s.  Every lap counts for the records.  ENTER: leave" % String(Circuits.get_circuit(track.circuit_idx)["name"]), 6.0)
	if challenge_mode:
		var ch := TimeTrials.get_challenge(String(cfg.get("challenge", "")))
		hud.toast("CHALLENGE: %s  -  %s" % [ch.get("name", ""), ch.get("desc", "")], 8.0)
	if practice_mode or quali_mode or timetrial_mode:
		ghost = GhostLap.new()
		ghost.race = race
		ghost.track = track
		add_child(ghost)
		hud.dash.ghost = ghost
	if "--trap-shot" in args:
		var best_i := 0
		for i in track.samples.size():
			if track.trap_width[i] > track.trap_width[best_i]:
				best_i = i
		for i in [best_i]:
			if track.trap_kind[i] > 0:
				var pos := track.samples[i] + track.right_at(i) * float(track.trap_side[i]) * (Track.WIDTH * 0.5 + 9.0)
				race.player.car.global_transform = Transform3D(Car.facing(track.tangent_at(i)), pos + Vector3(0, 0.8, 0))
				print("[trap] sample %d kind %d surface %s" % [i, track.trap_kind[i], Track.SURF_NAMES[track.surface_at(pos, i)]])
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
		Perf.on = true
		if "--perf-nohud" in args:
			hud.visible = false
		if "--perf-noshadow" in args:
			weather._sun.shadow_enabled = false
		for a in args:
			if a.begins_with("--perf-hide="):          # comma list of Hud panel vars, e.g. tower,overview
				for nm in a.get_slice("=", 1).split(","):
					(hud.get(nm) as CanvasItem).visible = false
					(hud.get(nm) as Node).process_mode = Node.PROCESS_MODE_DISABLED
			if a.begins_with("--perf-phys="):
				Engine.physics_ticks_per_second = a.get_slice("=", 1).to_int()
				Engine.max_physics_steps_per_frame = 16


func _apply_quality(level: int) -> void:
	quality = level
	get_viewport().scaling_3d_scale = [0.67, 0.85, 1.0][level]
	weather.set_quality(level)


func _setup_input() -> void:
	var first := not InputMap.has_action("throttle")
	Keybinds.apply_all()                 # keyboard: defaults plus the player's own bindings (rebuilt every race)
	if not first:
		return  # scene was reloaded; the gamepad bindings already exist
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


## A glowing orange "PIT" gantry over the road at the pit-lane entry so it's easy to spot from a distance.
func _build_pit_arch() -> void:
	var i := track.pit_entry_index()
	var c := track.samples[i]
	var r := track.right_at(i)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.45, 0.05)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.4, 0.05)
	mat.emission_energy_multiplier = 1.6
	var half := Track.WIDTH * 0.5 + 1.0
	var basis := Car.facing(track.tangent_at(i))
	for s in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 7.0, 0.5)
		post.mesh = bm
		post.material_override = mat
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		post.position = c + r * s * half + Vector3(0, 3.5, 0)
		add_child(post)
	var bar := MeshInstance3D.new()
	var bm2 := BoxMesh.new()
	bm2.size = Vector3(half * 2.0, 1.4, 0.4)
	bar.mesh = bm2
	bar.material_override = mat
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar.transform = Transform3D(basis, c + Vector3(0, 7.2, 0))
	add_child(bar)
	var lbl := Label3D.new()
	lbl.text = "PIT"
	lbl.font_size = 220
	lbl.pixel_size = 0.012
	lbl.modulate = Color(0.1, 0.05, 0.0)
	lbl.double_sided = true
	lbl.no_depth_test = false
	lbl.transform = Transform3D(Car.facing(-track.tangent_at(i)), c + Vector3(0, 7.2, 0) - track.tangent_at(i) * 0.25)
	add_child(lbl)


func _switch_car() -> void:
	var mates: Array[RaceEntry] = []
	for e in race.entries:
		if e.tp_team:
			mates.append(e)
	if mates.size() < 2:
		return
	var nxt: RaceEntry = mates[(mates.find(race.player) + 1) % mates.size()]
	if nxt.retired:
		return
	_select_car(nxt)


## Team Principal: take control of one of your two cars (the camera, pit calls and orders follow it).
func _select_car(nxt: RaceEntry) -> void:
	if not tp_mode or not nxt.tp_team or nxt == race.player or nxt.retired:
		return
	race.player.is_player = false
	race.player = nxt
	nxt.is_player = true
	rig.car = nxt.car
	rig._apply_mode()
	weather.follow = nxt.car
	for e in race.entries:
		e.gap_hist.clear()
	hud.toast("Controlling %s" % nxt.name)


var _quali: Array = []          # qualifying rivals: {name, color, rel, runs (session times), done, best, fresh}
var _quali_board: QualiBoard


## Driver-career qualifying: the other drivers go out at different moments of the session and post up to three laps each;
## the live timesheet replaces the timing tower, and the times on it are the ones that make the grid.
func _setup_quali_board() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Game.career.venue()) + Game.career.season * 101 + Game.career.round_idx
	var session := _par_lap() * 1.36 * 4.2                     # about an out-lap and three timed laps
	for rv in Game.career.quali_rivals():
		var runs: Array = []
		for k in 3:
			runs.append(rng.randf_range(0.28, 1.0) * session)
		runs.sort()
		_quali.append({"name": rv["name"], "color": rv["color"], "rel": float(rv["rel"]), "runs": runs, "done": 0, "best": -1.0, "fresh": 99.0,
			"seed": rng.randi()})
	_quali_board = QualiBoard.new()
	hud.tower.visible = false
	hud._place(_quali_board, 0.0, 0.0, 14, 14, QualiBoard.W, 40.0 + QualiBoard.ROW_H * (_quali.size() + 1))


## The reference lap: the hidden car (yours, driven by the AI) once it has set one, else the ideal-line estimate.
func _quali_ref() -> float:
	var ref_time := _par_lap() * 1.36
	for re in race.entries:
		if re.hidden and re.best_lap > 0.0:
			ref_time = re.best_lap
	return ref_time


func _quali_tick(finish := false) -> void:
	if _quali.is_empty():
		return
	var ref := _quali_ref()
	var now := race.race_time if race.is_racing() else 0.0
	var has_ref := false                       # nobody posts a time until the reference car has a real lap in these conditions
	for re in race.entries:
		if re.hidden and re.best_lap > 0.0:
			has_ref = true
	for rv in _quali:
		rv["fresh"] = float(rv["fresh"]) + get_process_delta_time()
		var runs: Array = rv["runs"]
		while int(rv["done"]) < runs.size() and (finish or (has_ref and float(runs[int(rv["done"])]) <= now)):
			var r := RandomNumberGenerator.new()
			r.seed = int(rv["seed"]) + int(rv["done"]) * 7
			var lap := ref * float(rv["rel"]) * (1.0 + absf(r.randfn(0.0, 0.0045)))     # not every run is a clean one
			rv["done"] = int(rv["done"]) + 1
			if float(rv["best"]) <= 0.0 or lap < float(rv["best"]):
				rv["best"] = lap
				rv["fresh"] = 0.0
	if _quali_board != null:
		var rows: Array = []
		for rv in _quali:
			rows.append({"name": rv["name"], "color": rv["color"], "best": rv["best"], "fresh": rv["fresh"]})
		rows.append({"name": race.player.name, "color": race.player.car.body_color.to_html(false), "best": race.player.best_lap, "is_player": true})
		_quali_board.rows = rows


## Lap time of the ideal racing line (the field's qualifying times are set around it).
func _par_lap() -> float:
	var t := 0.0
	for v in line.speeds:
		t += Track.STEP / maxf(float(v), 5.0)
	return t


func _lap_times(e: RaceEntry) -> Array:
	var out: Array = []
	for row in e.lap_log:
		if float(row["lt"]) > 0.0:
			out.append(float(row["lt"]))
	return out


func _field_best(me: RaceEntry) -> float:
	var b := -1.0
	for e in race.entries:
		if e != me and not e.hidden and e.best_lap > 0.0 and (b < 0.0 or e.best_lap < b):
			b = e.best_lap
	return b


func _on_row_clicked(e: RaceEntry) -> void:
	if hud.tp_graph.visible and hud.tp_graph.subject == e:
		hud.tp_graph.visible = false
		hud.tower.picked = null
		return
	hud.tp_graph.open_for(e)
	hud.tower.picked = e


## After your own race is over: cycle the camera through the cars still racing (and the finished ones).
func _watch_next() -> void:
	var cars: Array[RaceEntry] = []
	for e in race.order:
		if e != race.player:
			cars.append(e)
	if cars.is_empty():
		return
	_watch_i = (_watch_i + 1) % cars.size()
	var e: RaceEntry = cars[_watch_i]
	rig.car = e.car
	rig._apply_mode()
	weather.follow = e.car
	hud.toast("Watching P%d %s   (X: next car)" % [e.position, e.name], 3.0)


## Principal's call for the next corner: use the inside or the outside line.
func _call_line(side: int) -> void:
	var ai := race.player.ai
	if ai == null or race.player.retired:
		return
	var n := track.samples.size()
	var nc := track.next_corner(race.player.last_idx)
	if nc.is_empty():
		return
	if bool(nc["inside"]):
		nc = track.next_corner((int(nc["corner"]["end"]) + 2) % n)
	var num := int(nc["corner"]["number"])
	if not ai.line_call.is_empty() and int(ai.line_call["corner"]) == num and int(ai.line_call["side"]) == side:
		ai.line_call = {}
		hud.toast("Line call cancelled")
		return
	ai.line_call = {"corner": num, "side": side, "seen": false}
	race.order_result.emit(race.player, "%s: understood, %s line into turn %d." % [race.player.name, "inside" if side > 0 else "outside", num], true)


func _set_pace(e: RaceEntry, pi: int) -> void:
	if e == null or e.ai == null:
		return
	if not e.plan_goal.is_empty():
		e.plan_goal["auto"] = false
	e.ai.pace = TpMode.PACE_VALUES[clampi(pi, 0, 2)]
	hud.toast("%s: %s" % [e.name, TpMode.PACE_NAMES[clampi(pi, 0, 2)]])


var _swap_step := 0
var _swap_log_t := 0.0


func _swap_test() -> void:
	var mate := race.teammate_of(race.player)
	if mate == null:
		return
	if _swap_step == 0:
		race.order_result.connect(func(e: RaceEntry, text: String, ok: bool) -> void: print("[order-msg] %.1fs %s (%s)" % [race.race_time, text, ok]))
		_swap_step = 1
	if _swap_step == 1 and race.race_time > 15.0:
		race.team_order(race.player, "hold")
		_swap_step = 2
	if _swap_step == 2 and race.race_time > 25.0:
		race.team_order(race.player, "swap")
		_swap_step = 3
	if _swap_step >= 2 and race.race_time - _swap_log_t >= 3.0 and race.race_time < 130.0:
		_swap_log_t = race.race_time
		for x in [race.player, mate]:
			print("[swap] %.0fs %s P%d total %d hold=%s let_by=%s protect=%s fight=%.2f" % [race.race_time, x.name, x.position, x.total, x.hold_order,
				x.let_by.name if x.let_by != null else "-", x.protect, x.ai.fight if x.ai != null else 0.0])


## Everything the pit-wall buttons can do (the keyboard shortcuts land here too).
func _tp_command(kind: String, e: RaceEntry, arg: Variant) -> void:
	match kind:
		"box":
			race.toggle_pit(e)
			hud.toast("%s: %s" % [e.name, ("box this lap for %s" % TyreState.compound_name(e.next_compound).to_lower()) if e.pit_request else "stay out"])
		"tyre":
			race.select_tyre(e, int(arg))
			hud.toast("%s: %s %s" % [e.name, "starts on" if race.state != RaceManager.State.RACING else "next set", TyreState.compound_name(int(arg)).to_lower() + "s"])
		"pace":
			_set_pace(e, int(arg))
		"pace_auto":
			if not e.plan_goal.is_empty():
				e.plan_goal["auto"] = true
				hud.toast("%s: pace follows the race targets" % e.name)
		"auto":
			race.set_auto(e, not e.tp_auto)
			hud.toast("%s: automatic strategy %s" % [e.name, "ON (planned stops, weather calls)" if e.tp_auto else "OFF - you call the stops"])
		"use_plan":
			race.set_auto(e, bool(arg))
			hud.toast("%s: %s" % [e.name, ("plan " + StrategyAdvisor.plan_text(e.tp_plan)) if e.tp_auto else "no plan - you call the stops"])
		"appeal":
			race.appeal(e, race.appealable(e))
		"order":
			race.team_order(e, String(arg))
		"line":
			_call_line(int(arg))
		"answer":
			comms.answer(int(arg[0]), bool(arg[1]))
		"strategy":
			engineer.request_report()
		"camera":
			rig.cycle()
		"help":
			hud.toggle_help()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera"):
		rig.cycle()
	elif event.is_action_pressed("weather"):
		weather.cycle()
	elif event.is_action_pressed("reset"):
		race.reset_to_track(race.player)
	elif tp_mode and comms != null and event.is_action_pressed("req_accept"):
		comms.answer_oldest(true)
	elif tp_mode and comms != null and event.is_action_pressed("req_decline"):
		comms.answer_oldest(false)
	elif event.is_action_pressed("restart"):
		if timetrial_mode:
			Game.to_menu()
		elif not tp_mode and race.can_simulate_to_end():
			race.simulate_to_end()
			hud.toast("Simulating the rest of the race...")
		elif practice_mode or quali_mode:
			if race.state == RaceManager.State.FINISHED:
				Game.to_menu()
		elif career_mode or manager_mode or junior_mode:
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
	elif tp_mode and event.is_action_pressed("switch_car"):
		_switch_car()
	elif not tp_mode and event.is_action_pressed("switch_car") and (race.player.finished or race.player.retired):
		_watch_next()
	elif not tp_mode and event.is_action_pressed("appeal"):
		engineer.request_appeal()
	elif career_mode and event.is_action_pressed("order_accept"):
		engineer.reply_order(true)
	elif career_mode and event.is_action_pressed("order_refuse"):
		engineer.reply_order(false)
	elif tp_mode and event.is_action_pressed("pace_auto"):
		if not race.player.plan_goal.is_empty():
			race.player.plan_goal["auto"] = true
			hud.toast("%s: pace follows the race plan" % race.player.name)
	elif tp_mode and event.is_action_pressed("line_inside"):
		_call_line(1)
	elif tp_mode and event.is_action_pressed("line_outside"):
		_call_line(-1)
	elif tp_mode and (event.is_action_pressed("order_hold") or event.is_action_pressed("order_swap") or event.is_action_pressed("order_free") or event.is_action_pressed("order_protect")):
		var kind := "free"
		if event.is_action_pressed("order_hold"):
			kind = "hold"
		elif event.is_action_pressed("order_swap"):
			kind = "swap"
		elif event.is_action_pressed("order_protect"):
			kind = "protect"
		race.team_order(race.player, kind)
	elif tp_mode and (event.is_action_pressed("pace_up") or event.is_action_pressed("pace_down")):
		var ai := race.player.ai
		var pi := 0 if ai.pace < 0.98 else (2 if ai.pace > 1.02 else 1)
		_set_pace(race.player, pi + (1 if event.is_action_pressed("pace_up") else -1))
	elif event.is_action_pressed("debrief"):
		hud.debrief.toggle()
	elif event.is_action_pressed("replay") and race.state == RaceManager.State.FINISHED and replay.available():
		if replay.playing:
			replay.stop()
			race.replay_active = false
			hud.toast("Replay off")
		else:
			race.replay_active = true
			replay.start()
			hud.toast("REPLAY  -  F4 next highlight, F6 speed, X change car, C camera, F3 to stop", 5.0)
	elif event.is_action_pressed("replay_next") and replay.playing:
		hud.toast("Highlight: " + replay.next_highlight(), 3.0)
	elif event.is_action_pressed("replay_speed") and replay.playing:
		hud.toast("Replay speed x%.1f" % replay.cycle_speed(), 2.0)
	elif not tp_mode and event.is_action_pressed("push_to_pass"):
		if race.use_p2p(race.player):
			hud.toast("PUSH-TO-PASS  -  %d left" % race.player.p2p_left, 2.0)
		elif race.overtake_mode == "p2p" and race.player.p2p_left <= 0:
			hud.toast("No push-to-pass left", 2.0)
	elif event.is_action_pressed("apply_advice"):
		if not hud.debrief.visible and engineer.accept_setup_offer():
			pass
		elif hud.debrief.visible and not hud.debrief.applied:
			for it in hud.debrief.engineer_report.get("items", []):
				Game.setup.adjust(String(it["key"]), int(it["steps"]))
			Game.setup.save()
			race.player.car.apply_setup(Game.setup)
			hud.debrief.applied = true
			hud.toast("Engineer's changes saved to your set-up")
	elif tp_mode and event.is_action_pressed("pit"):
		_tp_command("box", race.player, null)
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
	var __t := Perf.t()
	_physics_tick(_delta)
	Perf.add("main", __t)


func _physics_tick(_delta: float) -> void:
	var car := race.player.car
	if bot == null and race.player.manual and race.player.pit_state == RaceEntry.Pit.NONE:
		car.driver_assists = true
		car.throttle_in = Input.get_action_strength("throttle")
		car.brake_in = Input.get_action_strength("brake")
		car.steer_in = Input.get_axis("steer_left", "steer_right")
		if race.player.reset_grace > 0.0:                    # just reset: steering eases back in, so a held key can't swing it off
			car.steer_in *= clampf(1.0 - race.player.reset_grace / 0.8, 0.0, 1.0)

	if ghost != null and selftest and Engine.get_physics_frames() % 600 == 0 and race.is_racing():
		print("[ghost] t=%.0f has_lap=%s delta=%.2f best=%.2f lap_count=%d" % [race.race_time, ghost.has_lap(), ghost.delta(), ghost.best_time(), race.player.lap_count])
	if "--sc-test" in OS.get_cmdline_user_args() and race.is_racing():     # test hook: a stopped car, then damage to the player's car
		if race.race_time > 20.0 and not _fail_done[0]:
			_fail_done[0] = true
			for e in race.order:
				if not e.is_player and e.position >= 3:
					race.force_failure(e, "engine")
					break
		if race.race_time > 50.0 and not _fail_done[1]:
			_fail_done[1] = true
			race.damage_part(race.player, "front_wing", 0.4)
			race.damage_part(race.player, "suspension", 0.3)
		if race.race_time > 60.0 and not _fail_done[2]:
			_fail_done[2] = true
			print("[hook] damage report: ", race.damage_report(race.player), " sc_state ", race.sc_state)
	if selftest and "--accept-setup" in OS.get_cmdline_user_args() and not engineer.setup_offer.is_empty():   # test hook: say yes to the engineer
		engineer.accept_setup_offer()
	if selftest and "--replay-test" in OS.get_cmdline_user_args() and race.state == RaceManager.State.FINISHED and not _fail_done[3]:
		_fail_done[3] = true                                  # test hook: watch the replay's first highlight, then stop
		race.replay_active = true
		print("[hook] replay: %d frames, %d highlights, first: %s" % [replay.times.size(), replay.highlights.size(), replay.next_highlight()])
		var p0 := race.player.car.global_position
		await get_tree().create_timer(2.0).timeout
		print("[hook] replay moved the player's car %.1f m in 2 s (t=%.1f)" % [race.player.car.global_position.distance_to(p0), replay.play_t])
		replay.stop()
		race.replay_active = false
	if selftest and "--sim-end" in OS.get_cmdline_user_args() and race.can_simulate_to_end():               # test hook: press Enter after the flag
		print("[hook] simulate to the end at %.1fs" % race.race_time)
		race.simulate_to_end()
	if tp_mode and race.player.retired:                 # the selected car is out: take the other one
		_switch_car()
	if tp_mode and selftest and "--swap-test" in OS.get_cmdline_user_args():   # test hook: hold, then swap; log until it ends
		_swap_test()
	if not tp_mode and not _finish_hint and (race.player.finished or race.player.retired) and race.is_racing():
		_finish_hint = true
		hud.toast("Your race is over.  ENTER: simulate to the end    X: watch the other cars", 8.0)
	if manager_mode and selftest and "--fail-test" in OS.get_cmdline_user_args():   # test hook: failures, damage and team orders
		if race.race_time > 20.0 and not _fail_done[0]:
			_fail_done[0] = true
			race.team_order(race.player, "hold")
		if race.race_time > 35.0 and not _fail_done[1]:
			_fail_done[1] = true
			for e in race.entries:
				if e.tp_team and e != race.player:
					race.force_failure(e, "puncture")
		if race.race_time > 55.0 and not _fail_done[2]:
			_fail_done[2] = true
			race.team_order(race.player, "swap")
		if race.race_time > 10.0 and not _fail_done[4]:
			_fail_done[4] = true
			_call_line(1)
			print("[hook] line call: ", race.player.ai.line_call)
		if race.race_time > 45.0 and not _fail_done[5]:
			_fail_done[5] = true
			race.team_order(race.player, "protect")
			print("[hook] protect: pos %d / %d protect=%s" % [race.player.position, race.teammate_of(race.player).position, race.player.protect or race.teammate_of(race.player).protect])
		if race.race_time > 75.0 and not _fail_done[3]:
			_fail_done[3] = true
			race.force_failure(race.player, "engine")
	if tp_mode and selftest:                           # test hook: stand-in principal calls one stop per car
		for e in race.entries:
			if e.tp_team and not e.tp_auto and e.lap_count >= 1 and not e.pit_request and e.pit_stops == 0 and e.pit_state == RaceEntry.Pit.NONE:
				race.request_pit(e, TyreState.Compound.HARD)
	if race.is_racing() and not weather.forecast.is_empty() and not race.order.is_empty():
		var prog := float(race.order[0].total) / float(track.samples.size()) / float(race.laps)
		var ch := weather.update_forecast(prog)
		if not ch.is_empty() and selftest:
			print("[weather] change to %s at %.0fs (leader %.0f%% of the race)" % [WeatherSystem.PRESETS[int(ch["type"])]["name"], race.race_time, prog * 100.0])
	if selftest and tp_mode and Engine.get_physics_frames() % 1200 == 0 and race.is_racing():
		for e in race.entries:
			if e.tp_team:
				print("[tp] t=%.0f %s %s %d%% next %s req %s auto %s wet %.2f stops %d" % [race.race_time, e.name, TyreState.compound_letter(e.tyres.compound), int(e.tyres.wear * 100.0),
					TyreState.compound_letter(e.next_compound), e.pit_request, e.tp_auto, weather.wetness, e.pit_stops])
	if storm_at > 0.0 and race.race_time > storm_at:  # test hook: sudden storm
		storm_at = -1.0
		weather.apply(WeatherSystem.Type.STORM)
		print("[weather] storm at %.0fs" % race.race_time)
	_max_wet = maxf(_max_wet, weather.wetness)
	if race.state == RaceManager.State.FINISHED and not _debriefed:
		_debriefed = true
		var seed_v := int(tele.time * 10.0) + race.player.position
		if tp_mode:
			hud.results.extra_line = "Your team: %d championship points" % TpMode.team_points(race.order)
		hud.debrief.engineer_report = Advice.engineer_report(tele, Game.staff_for("engineer"), Game.setup, seed_v)
		hud.debrief.coach_report = Advice.coach_report(tele, Game.staff_for("coach"), seed_v + 7)
	if quali_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var ref_time := _quali_ref()
		_quali_tick(true)                          # everyone who still had a run left sets it now
		var rival_times := {}
		for rv in _quali:
			if float(rv["best"]) > 0.0:
				rival_times[rv["name"]] = float(rv["best"])
		var res := Game.career.apply_quali(race.player.best_lap, ref_time, rival_times)
		Game.career.save()
		hud.toast("Qualified P%d  (%s).  ENTER to leave." % [res["pos"], UiStyle.fmt_time(race.player.best_lap)], 8.0)
		if selftest:
			print("[quali] best %.3f ref %.3f -> P%d of %d: %s" % [race.player.best_lap, ref_time, res["pos"], res["rows"].size(), res["rows"].map(func(r: Dictionary) -> String: return "%s %.2f" % [r["name"], r["time"]])])
	if practice_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var bonus := Game.career.apply_practice(maxi(race.player.lap_count, 0))
		Game.career.save()
		hud.toast("Practice complete: +%.1f%% grip for the race. Press V for the debrief, ENTER to leave." % (bonus * 100.0), 6.0)
	if challenge_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var ch := TimeTrials.get_challenge(String(Game.pending.get("challenge", "")))
		var ok := TimeTrials.goal_met(ch, {"pos": race.player.position, "finished": race.player.finished, "start": race.player.box + 1, "offtrack": race.player.offtrack_time})
		if ok:
			TimeTrials.set_challenge_done(String(ch["id"]))
		hud.results.extra_line = ("CHALLENGE COMPLETE: %s" if ok else "Challenge failed: %s  -  ENTER to try again") % ch.get("name", "")
		if selftest:
			print("[challenge] %s: P%d from P%d -> %s" % [ch.get("id"), race.player.position, race.player.box + 1, ok])
	if manager_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var morder: Array[Dictionary] = []
		for e in race.order:
			morder.append({"name": e.name, "finished": e.finished})
		var ex := {"orders_given": 0, "orders_obeyed": 0, "orders_refused": 0, "failures": 0, "pit_times": [], "comms": comms.summary() if comms != null else {}}
		if tracker != null:
			ex["goals"] = tracker.results()
		for e in race.entries:
			if e.tp_team:
				for st in e.stop_times:
					ex["pit_times"].append(st)
				ex["orders_given"] += e.orders_given
				ex["orders_obeyed"] += e.orders_obeyed
				ex["orders_refused"] += e.orders_refused
				if e.failure == "engine" or e.failure == "gearbox":
					ex["failures"] += 1
		Game.record_manager_race(morder, ex)
		var mr := Game.last_mgr_result
		hud.results.extra_line = "Your team: %d points   |   P%d of %d teams   |   %s" % [int(mr.get("points", 0)), int(mr.get("team_rank", 0)), Game.manager.teams.size(), "ENTER: back to the office"]
		if selftest:
			print("[manager] recorded: %s | money $%s board %.0f round now %d" % [mr, ManagerCareer.fmt(Game.manager.money), Game.manager.board, Game.manager.round_idx])
	if junior_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var jorder: Array = []
		for e in race.order:
			jorder.append(e.name if e.finished else e.name + "|DNF")
		Game.record_junior_race(jorder, {"best_lap": race.player.best_lap})
		var je: Dictionary = Game.junior.last_event if Game.junior != null else {}
		hud.results.extra_line = "%s   |   %d points   |   ENTER: back to the paddock" % [("P%d" % int(je.get("pos", 0))) if je.get("finished", true) else "DNF", int(je.get("pts", 0))]
		if selftest:
			print("[junior] recorded: ", je)
	if career_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var order: Array[Dictionary] = []
		for e in race.order:
			order.append({"name": e.name, "finished": e.finished, "is_player": e.is_player})
		var pl := race.player
		Game.record_career_race(order, {"best_lap": pl.best_lap, "penalty_s": pl.penalty, "licence_lost": pl.licence_points_lost,
			"tp_orders": engineer.tp_orders, "tp_followed": engineer.tp_followed, "tp_refused": engineer.tp_refused,
			"plan_total": engineer.plan_total, "plan_met": engineer.plan_met, "lap_times": _lap_times(pl), "field_best": _field_best(pl), "laps": race.laps,
			"circuit": int(Game.pending.get("circuit", 0)), "stops": pl.pit_stops,
			"appeals_won": engineer.appeals_won, "appeals_lost": engineer.appeals_lost,
			"strat_n": engineer.strat_n, "strat_ok": engineer.strat_ok, "strat_log": engineer.strat_log,
			"fastest_name": _fastest_name(), "grid": pl.box + 1, "wet": _max_wet > 0.4, "offtrack_s": pl.offtrack_time})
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
		if "--replay-test" in OS.get_cmdline_user_args() and _quit_wait < 6.0:
			_quit_wait += get_process_delta_time()             # let the replay hook finish first
			return
		get_tree().quit()


var _reset_step := 0
var _reset_t := 0.0


## Test hook (--reset-test): throw the player's car off the track in different ways, press reset, and log where it ends up.
func _reset_test(delta: float) -> void:
	if not race.is_racing() or race.race_time < 6.0:
		return
	_reset_t += delta
	var p := race.player
	var cases := [[20.0, false], [60.0, false], [12.0, true]]   # sideways metres, upside down
	var ci := _reset_step / 3
	if ci >= cases.size():
		get_tree().quit()
		return
	var phase := _reset_step % 3
	var lat := track.lateral_distance(p.car.global_position, p.last_idx)
	if phase == 0:
		var idx := p.last_idx
		var side := track.right_at(idx) * float(cases[ci][0])
		var b := Car.facing(track.tangent_at(idx))
		if cases[ci][1]:
			b = b.rotated(track.tangent_at(idx), PI)
		p.car.global_transform = Transform3D(b, track.samples[idx] + side + Vector3(0, 1.0, 0))
		p.car.linear_velocity = Vector3.ZERO
		_reset_step += 1
		_reset_t = 0.0
	elif phase == 1 and _reset_t > 1.0:
		_reset_snap("case%d_before" % ci)
		print("[reset-test] case %d before: lateral %.1f m, surface %s, up %.2f, idx %d" % [ci, lat, Track.SURF_NAMES[p.surface], p.car.global_basis.y.y, p.last_idx])
		race.reset_to_track(p)
		print("[reset-test] case %d right after: lateral %.1f m, pos %s" % [ci, track.lateral_distance(p.car.global_position, p.last_idx), p.car.global_position])
		_reset_step += 1
		_reset_t = 0.0
	elif phase == 2 and _reset_t > 0.4 and _reset_t - delta <= 0.4:
		_reset_snap("case%d_after" % ci)
	elif phase == 2 and _reset_t > 2.0:
		print("[reset-test] case %d 2 s later: lateral %.1f m, surface %s, up %.2f, speed %.1f, idx %d" % [ci, lat, Track.SURF_NAMES[p.surface], p.car.global_basis.y.y, p.car.forward_speed, p.last_idx])
		_reset_step += 1
		_reset_t = 0.0


func _reset_snap(name: String) -> void:
	var dir := OS.get_environment("RESET_SHOTS")
	if dir == "" or DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(dir)
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])


var _sweep_i := 0
var _sweep_t := 0.0
var _sweep_bad := 0


## Test hook (--reset-sweep): off into the grass at 16 points round the lap, reset, and check the car is on the road after.
func _reset_sweep(delta: float) -> void:
	if not race.is_racing() or race.race_time < 3.0:
		return
	if "--hold-keys" in OS.get_cmdline_user_args():          # a player still holding throttle and full left lock as they press R
		if _sweep_i % 2 == 0 or _sweep_t < 0.35:
			Input.action_press("throttle")
			Input.action_press("steer_left")
		else:
			Input.action_release("throttle")
			Input.action_release("steer_left")
	var p := race.player
	var n := track.samples.size()
	var stops := 16
	if _sweep_i >= stops * 2:
		print("[sweep] circuit %d: %d of %d resets left the car off the road" % [track.circuit_idx, _sweep_bad, stops])
		get_tree().quit()
		return
	_sweep_t += delta
	var k := _sweep_i / 2
	var idx := int(float(k) / stops * n) % n
	if _sweep_i % 2 == 0:
		var side := track.right_at(idx) * (14.0 if k % 2 == 0 else -14.0)
		p.car.global_transform = Transform3D(Car.facing(track.tangent_at(idx)).rotated(Vector3.UP, 0.7), track.samples[idx] + side + Vector3(0, 1.5, 0))
		p.car.linear_velocity = Vector3.ZERO
		p.last_idx = idx
		_sweep_i += 1
		_sweep_t = -0.6
	elif _sweep_t > 0.0 and _sweep_t - delta <= 0.0:
		race.reset_to_track(p)
	elif _sweep_t > 1.5:
		var lat := track.lateral_distance(p.car.global_position, p.last_idx)
		var surf := track.surface_at(p.car.global_position, p.last_idx)
		var ok := surf <= Track.Surface.KERB and p.car.global_basis.y.y > 0.8
		if not ok:
			_sweep_bad += 1
		print("[sweep] idx %4d  y %6.1f  after reset: lateral %.1f m, %s, up %.2f, car y %.1f %s" % [idx, track.samples[idx].y, lat, Track.SURF_NAMES[surf],
			p.car.global_basis.y.y, p.car.global_position.y, "" if ok else "  <-- OFF"])
		_sweep_i += 1


func _process(delta: float) -> void:
	if "--reset-test" in OS.get_cmdline_user_args():
		_reset_test(delta)
	if "--reset-sweep" in OS.get_cmdline_user_args():
		_reset_sweep(delta)
	if quali_mode and race != null and race.state != RaceManager.State.FINISHED:
		_quali_tick()
	if bench and race.is_racing() and race.race_time > 3.0:
		if _bench_frames == 0:
			_bench_t0 = Time.get_ticks_msec()
			_bench_ticks0 = Engine.get_physics_frames()
			Perf.reset()
		_bench_frames += 1
		_bench_worst = maxf(_bench_worst, delta)
		_bench_mon[0] += Performance.get_monitor(Performance.TIME_PROCESS)
		_bench_mon[1] += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		_bench_mon[2] += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		_bench_mon[3] += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		_bench_mon[4] += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		if race.race_time > _bench_len:
			var secs := (Time.get_ticks_msec() - _bench_t0) / 1000.0
			var f := float(_bench_frames)
			print("[bench] quality=%d  %.1f fps avg over %.1fs  (worst frame %.0f ms)  cars=%d  physics %d Hz" % [quality, f / secs, secs, _bench_worst * 1000.0, race.entries.size(), Engine.physics_ticks_per_second])
			print("[bench] frame %.2f ms | process %.2f ms | physics %.2f ms (all ticks in the frame) | draw calls %.0f | primitives %.0fk | objects %.0f" % [secs * 1000.0 / f, _bench_mon[0] * 1000.0 / f, _bench_mon[1] * 1000.0 / f, _bench_mon[2] / f, _bench_mon[3] / f / 1000.0, _bench_mon[4] / f])
			Perf.report(_bench_frames, Engine.get_physics_frames() - _bench_ticks0)
			print("[bench] static memory %.0f MB, nodes %d" % [Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
			get_tree().quit()
	if shots_dir == "" or _shot_busy or _shot_i >= _shots.size():
		return
	var sh: Dictionary = _shots[_shot_i]
	var ready_now := false
	if sh.get("when", "") == "grid":
		ready_now = race.state == RaceManager.State.GRID and Engine.get_process_frames() > 90
	elif sh.get("when", "") == "lights":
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
	if sh.get("graph", false):
		_on_row_clicked(race.order[2])
		hud.tp_graph.tab = 1
	if sh.get("radio_demo", false):
		race.add_penalty(race.player, 5.0, 1, "exceeding track limits")
		var t := Time.get_ticks_msec() / 1000.0
		engineer.order = {"kind": "save", "text": "Look after the tyres. Ease off for two laps.", "born": t, "deadline": t + 10.0, "mate": ""}
	if sh.get("tp_demo", false):
		race.add_penalty(race.player, 5.0, 1, "exceeding track limits")
		comms._add(race.player, "wets", "It's getting really slippery. I want wets!")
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
