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
var practice_mode := false
var quali_mode := false
var tp_mode := false
var manager_mode := false
var _fail_done: Array[bool] = [false, false, false, false, false, false]
var ghost: GhostLap
var tracker: TargetTracker
var _watch_i := -1            # index of the car being watched after the player's own race is over
var _finish_hint := false
var tele: Telemetry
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
	if "--sc-shot" in args:        # test hook: pictures while the safety car is out (use with --sc-test)
		_shots = [{"name": "sc_chase", "rt": 36.0, "cam": 0}, {"name": "sc_tv", "rt": 38.0, "cam": 4}]
	if "--graph" in args:         # test hook: open the principal's graph panel late in the race
		_shots = [{"name": "graph", "rt": 125.0, "cam": 4, "graph": true}]
	if "--trap-shot" in args:     # test hook: park the player's car in the first gravel/sand trap and take one picture
		_shots = [{"name": "trap_chase", "rt": 4.0, "cam": 0}, {"name": "trap_tv", "rt": 4.5, "cam": 4}]
	if "--shots-quick" in args:   # two shots only: chase + TV (used to preview circuits)
		var prefix := ""
		for a in args:
			if a.begins_with("--shots-prefix="):
				prefix = a.get_slice("=", 1)
		_shots = [{"name": prefix + "chase", "rt": 9.0, "cam": 0}, {"name": prefix + "tv", "rt": 15.0, "cam": 4}]
	var cfg: Dictionary = Game.pending
	career_mode = cfg.get("mode", "") == "career"
	practice_mode = cfg.get("mode", "") == "practice"
	quali_mode = cfg.get("mode", "") == "qualifying"
	manager_mode = cfg.get("mode", "") == "manager"
	tp_mode = cfg.get("mode", "") == "tp" or manager_mode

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
	race.solo = "--solo" in args or practice_mode or quali_mode
	race.strategy = cfg.get("strategy", {})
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
	engineer.career_orders = career_mode and Game.career != null
	if engineer.career_orders:
		engineer.rapport = Game.career.rapport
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
	hud.results.career = career_mode or manager_mode
	pause = PauseMenu.new()
	add_child(pause)
	pause.configure(not (career_mode or manager_mode))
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
		hud.tp_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		hud.tower.row_clicked.connect(_on_row_clicked)
		hud.tp_panel.car_picked.connect(_select_car)
		hud.toast("Controlling %s.  Press X or click a car on the pit wall to switch." % race.player.name, 6.0)
	if practice_mode or quali_mode:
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
		"quality": [KEY_F2], "line": [KEY_L], "setup": [KEY_TAB], "debrief": [KEY_V], "switch_car": [KEY_X], "order_hold": [KEY_O], "order_swap": [KEY_K], "order_free": [KEY_I], "order_protect": [KEY_J], "order_accept": [KEY_Y], "order_refuse": [KEY_U], "pace_auto": [KEY_Y], "line_inside": [KEY_Z], "line_outside": [KEY_B], "pace_up": [KEY_UP], "pace_down": [KEY_DOWN], "apply_advice": [KEY_N], "bias_down": [KEY_BRACKETLEFT], "bias_up": [KEY_BRACKETRIGHT],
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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera"):
		rig.cycle()
	elif event.is_action_pressed("weather"):
		weather.cycle()
	elif event.is_action_pressed("reset"):
		race.reset_to_track(race.player)
	elif event.is_action_pressed("restart"):
		if practice_mode or quali_mode:
			if race.state == RaceManager.State.FINISHED:
				Game.to_menu()
		elif career_mode or manager_mode:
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
		if not race.player.plan_goal.is_empty():
			race.player.plan_goal["auto"] = false
		var pi := 1 if ai.pace < 0.98 or ai.pace > 1.02 else 1
		pi = 0 if ai.pace < 0.98 else (2 if ai.pace > 1.02 else 1)
		pi = clampi(pi + (1 if event.is_action_pressed("pace_up") else -1), 0, 2)
		ai.pace = TpMode.PACE_VALUES[pi]
		hud.toast("%s: %s" % [race.player.name, TpMode.PACE_NAMES[pi]])
	elif event.is_action_pressed("debrief"):
		hud.debrief.toggle()
	elif event.is_action_pressed("apply_advice"):
		if hud.debrief.visible and not hud.debrief.applied:
			for it in hud.debrief.engineer_report.get("items", []):
				Game.setup.adjust(String(it["key"]), int(it["steps"]))
			Game.setup.save()
			race.player.car.apply_setup(Game.setup)
			hud.debrief.applied = true
			hud.toast("Engineer's changes saved to your set-up")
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
	if tp_mode and race.player.retired:                 # the selected car is out: take the other one
		_switch_car()
	if not tp_mode and not _finish_hint and (race.player.finished or race.player.retired) and race.is_racing():
		_finish_hint = true
		hud.toast("Your race is over.  Press X to watch the other cars.", 6.0)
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
			if e.tp_team and e.lap_count >= 1 and not e.pit_request and e.pit_stops == 0 and e.pit_state == RaceEntry.Pit.NONE:
				race.request_pit(e, TyreState.Compound.HARD)
	if storm_at > 0.0 and race.race_time > storm_at:  # test hook: sudden storm
		storm_at = -1.0
		weather.apply(WeatherSystem.Type.STORM)
		print("[weather] storm at %.0fs" % race.race_time)
	if race.state == RaceManager.State.FINISHED and not _debriefed:
		_debriefed = true
		var seed_v := int(tele.time * 10.0) + race.player.position
		if tp_mode:
			hud.results.extra_line = "Your team: %d championship points" % TpMode.team_points(race.order)
		hud.debrief.engineer_report = Advice.engineer_report(tele, Game.staff_for("engineer"), Game.setup, seed_v)
		hud.debrief.coach_report = Advice.coach_report(tele, Game.staff_for("coach"), seed_v + 7)
	if quali_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var ref_time := _par_lap() * 1.36
		for re in race.entries:
			if re.hidden and re.best_lap > 0.0:
				ref_time = re.best_lap
		var res := Game.career.apply_quali(race.player.best_lap, ref_time)
		Game.career.save()
		hud.toast("Qualified P%d  (%s).  ENTER to leave." % [res["pos"], UiStyle.fmt_time(race.player.best_lap)], 8.0)
		if selftest:
			print("[quali] best %.3f ref %.3f -> P%d of %d: %s" % [race.player.best_lap, ref_time, res["pos"], res["rows"].size(), res["rows"].map(func(r: Dictionary) -> String: return "%s %.2f" % [r["name"], r["time"]])])
	if practice_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var bonus := Game.career.apply_practice(maxi(race.player.lap_count, 0))
		Game.career.save()
		hud.toast("Practice complete: +%.1f%% grip for the race. Press V for the debrief, ENTER to leave." % (bonus * 100.0), 6.0)
	if manager_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var morder: Array[Dictionary] = []
		for e in race.order:
			morder.append({"name": e.name, "finished": e.finished})
		var ex := {"orders_given": 0, "orders_obeyed": 0, "orders_refused": 0, "failures": 0, "pit_times": []}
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
	if career_mode and not _recorded and race.state == RaceManager.State.FINISHED:
		_recorded = true
		var order: Array[Dictionary] = []
		for e in race.order:
			order.append({"name": e.name, "finished": e.finished, "is_player": e.is_player})
		var pl := race.player
		Game.record_career_race(order, {"best_lap": pl.best_lap, "penalty_s": pl.penalty, "licence_lost": pl.licence_points_lost,
			"tp_orders": engineer.tp_orders, "tp_followed": engineer.tp_followed, "tp_refused": engineer.tp_refused,
			"plan_total": engineer.plan_total, "plan_met": engineer.plan_met, "lap_times": _lap_times(pl), "field_best": _field_best(pl), "laps": race.laps,
			"circuit": int(Game.pending.get("circuit", 0)), "stops": pl.pit_stops})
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
	if sh.get("graph", false):
		_on_row_clicked(race.order[2])
		hud.tp_graph.tab = 1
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
