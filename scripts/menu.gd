extends Control
## Main menu and career screens: main menu, quick race, new career, career hub, season summary,
## contract offers and negotiation. Built with real Controls so mouse, keyboard and gamepad all navigate.

const WEATHER_NAMES: Array[String] = ["Clear", "Overcast", "Rain", "Storm"]

var _content := Control.new()
var _setup_menu: SetupMenu
var _summary_seen := false
var _toast := Label.new()
var _toast_until := 0.0


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(MenuBackdrop.new())
	_content.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_content)
	_toast.add_theme_font_size_override("font_size", 20)
	_toast.add_theme_color_override("font_color", UiStyle.YELLOW)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(400, 14)
	_toast.visible = false
	add_child(_toast)
	_setup_menu = SetupMenu.new()
	add_child(_setup_menu)
	# Test hooks start a race directly (the project's main scene is this menu).
	var args := OS.get_cmdline_user_args()
	if "--tp-test" in args:
		Game.start_tp_race.call_deferred(1, 0, 0, 6)
		return
	if "--manager-test" in args:
		Game.manager = ManagerCareer.new_game("Test Principal", 2, 3)
		if "--toxic" in args:                                   # test hook: a pair of rival egos who will fight
			for d in Game.manager.team()["drivers"]:
				d["ego"] = 95
				d["team"] = 20
				d["skill"] = 0.7
			print("[manager] test chemistry: %.0f" % Game.manager.chemistry(Game.manager.team()))
		var tm := Game.manager
		var tl := Circuits.laps_for(tm.circuit_for_round(), 5, Game.lap_level)
		tm.weekend = {"set": true, "seats": [tm.suggest_goal(0, tl), tm.suggest_goal(1, tl)]}   # test hook: targets on, with an early-running plan
		tm.weekend["seats"][0]["p1_pos"] = 7
		tm.weekend["seats"][0]["p1_to"] = 2
		tm.weekend["seats"][0]["finish"] = 3
		tm.weekend["seats"][1]["rival"] = tm.rival_candidates()[0]
		Game.in_manager_flow = true
		Game.start_manager_race.call_deferred()
		return
	if "--quali-test" in args:
		Game.career = Career.new_game("Test Driver", Career.starting_offers()[0])
		Game.start_quali.call_deferred()
		return
	if "--practice-test" in args:
		Game.career = Career.new_game("Test Driver", Career.starting_offers()[0])
		Game.start_practice.call_deferred()
		return
	if "--career-test" in args:
		Game.career = Career.new_game("Test Driver", Career.starting_offers()[0])
		Game.in_career_flow = true
		Game.start_career_race.call_deferred()
		return
	for a in args:
		if a in ["--selftest", "--bot", "--solo", "--storm", "--bench", "--ai-debug"] or a.begins_with("--shots=") or a.begins_with("--circuit=") or a.begins_with("--storm-at="):
			Game.start_quick_race.call_deferred(-1, 0)
			return
	if Game.in_manager_flow and Game.manager != null:
		_route_manager()
	elif Game.in_career_flow and Game.career != null:
		_route_career()
	elif not Game.tutorial_seen and DisplayServer.get_name() != "headless" and not _has_arg("--menu-shots"):
		_show_howto()                       # first launch: the quick guide
	else:
		_show_main()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--menu-shots="):
			_demo_shots(a.get_slice("=", 1))


func _process(_delta: float) -> void:
	if _toast.visible and Time.get_ticks_msec() / 1000.0 > _toast_until:
		_toast.visible = false


func _say(text: String) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_until = Time.get_ticks_msec() / 1000.0 + 3.0


# ---------------------------------------------------------------- building blocks

func _clear() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()


## A screen: margins + vertical box with a big title (and optional subtitle). Returns the body container.
func _screen(title: String, subtitle := "") -> VBoxContainer:
	_clear()
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 22 if side in ["top", "bottom"] else (48 if side == "left" else 36))
	_content.add_child(m)
	var sc := ScrollContainer.new()                  # tall screens scroll instead of running off a small window
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(sc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	v.add_child(head)
	head.add_child(_Slash.new())
	var t := _label(head, title.to_upper(), 40, UiStyle.TEXT)
	t.add_theme_font_override("font", UiTheme.title_font())
	if _in_mgr and Game.manager != null:
		var sp := Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(sp)
		var bud := Game.manager.money
		_label(head, "BUDGET  $%s" % ManagerCareer.fmt(bud), 24, UiStyle.GREEN if bud > 0 else UiStyle.RED)
	var rule := _Rule.new()
	v.add_child(rule)
	if subtitle != "":
		_label(v, subtitle, 17, UiStyle.DIM)
	# Slide and fade the new screen in.
	_content.modulate.a = 0.0
	_content.position.x = 26.0
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_content, "modulate:a", 1.0, 0.22)
	tw.tween_property(_content, "position:x", 0.0, 0.22)
	return v


func _label(parent: Control, text: String, size := 18, color := UiStyle.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	parent.add_child(l)
	return l


func _btn(parent: Control, text: String, cb: Callable, min_w := 0.0, disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 48)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = disabled
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _card(parent: Control, title: String, min_w := 0.0, accent := UiStyle.ACCENT) -> VBoxContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(min_w, 0)
	var sb: StyleBoxFlat = theme.get_stylebox("panel", "PanelContainer").duplicate()
	sb.border_width_left = 4
	sb.border_color = accent
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	p.add_child(v)
	if title != "":
		_label(v, title, 13, accent)
	return v


func _row(parent: Control, left: String, right: String, rcol := UiStyle.TEXT) -> HBoxContainer:
	var h := HBoxContainer.new()
	parent.add_child(h)
	var l := _label(h, left, 15, UiStyle.DIM)
	l.custom_minimum_size = Vector2(96, 0)
	_label(h, right, 15, rcol)
	return h


func _color_chip(parent: Control, col: String, h := 22.0) -> ColorRect:
	var c := ColorRect.new()
	c.color = Color(col)
	c.custom_minimum_size = Vector2(6, h)
	parent.add_child(c)
	return c


func _standings(parent: Control, rows: Array[Dictionary]) -> void:
	for i in rows.size():
		var r: Dictionary = rows[i]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		parent.add_child(h)
		var pos := _label(h, str(i + 1), 16, UiStyle.DIM)
		pos.custom_minimum_size = Vector2(22, 0)
		_color_chip(h, r["color"])
		var n := _label(h, String(r["name"]), 16, UiStyle.YELLOW if r["is_player"] else UiStyle.TEXT)
		n.custom_minimum_size = Vector2(190, 0)
		var p := _label(h, "%d pts" % int(r["points"]), 16, UiStyle.TEXT)
		p.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _focus(b: Control) -> void:
	b.call_deferred("grab_focus")


# ---------------------------------------------------------------- main menu / quick race

func _show_main() -> void:
	_in_mgr = false
	Game.in_career_flow = false
	Game.in_manager_flow = false
	var v := _screen("APEX ACADEMY", "Rise from the academy to the top step of the podium.")
	v.add_theme_constant_override("separation", 10)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 40)
	v.add_child(sp)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.custom_minimum_size = Vector2(560, 0)
	col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(col)
	var first: Button = null
	if Career.has_save():
		var c := Career.load_saved()
		var label := "Continue career" if c == null else "Continue career  -  %s, season %d, %s round %d/%d" % [
			c.driver_name, c.season, c.series()["short"], mini(c.round_idx + 1, int(c.series()["rounds"])), c.series()["rounds"]]
		first = _btn(col, label, func() -> void:
			var loaded := Career.load_saved()
			if loaded == null:
				_say("That save could not be read.")
				return
			Game.career = loaded
			Game.in_career_flow = true
			_summary_seen = false
			_route_career())
	var nb := _btn(col, "New career", _show_new_career)
	var mgr_first: Button = null
	if ManagerCareer.has_save():
		var mc := ManagerCareer.load_saved()
		var mlabel := "Continue manager career" if mc == null else "Continue manager career  -  %s, season %d, %s round %d/%d" % [
			mc.team()["name"], mc.season, mc.series()["short"], mini(mc.round_idx + 1, mc.rounds_total()), mc.rounds_total()]
		mgr_first = _btn(col, mlabel, func() -> void:
			var loaded := ManagerCareer.load_saved()
			if loaded == null:
				_say("That save could not be read.")
				return
			Game.manager = loaded
			Game.in_manager_flow = true
			Game.last_mgr_result = {}
			_route_manager())
	_btn(col, "New manager career (team principal)", _show_mgr_new)
	_btn(col, "Quick race", _show_quick)
	_btn(col, "Team Principal - single race", _show_tp)
	_btn(col, "Car setup", func() -> void: _setup_menu.show_menu(Game.setup))
	_btn(col, "Settings", _show_settings)
	_btn(col, "How to play", _show_howto)
	_btn(col, "Quit", func() -> void: get_tree().quit())
	_focus(first if first != null else nb)
	var sp2 := Control.new()
	sp2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp2)
	_label(v, "Drive with W/S and A/D (or a gamepad).  Esc pauses, Tab opens the car setup, H shows every control.", 14, UiStyle.DIM)


func _show_quick() -> void:
	var v := _screen("QUICK RACE", "Pick a circuit and race with your own set-up.")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	v.add_child(row)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.custom_minimum_size = Vector2(460, 0)
	row.add_child(col)
	var preview := CircuitPreview.new()
	preview.custom_minimum_size = Vector2(380, 400)
	row.add_child(preview)
	preview.circuit_idx = 0
	_label(col, "Circuit", 15, UiStyle.DIM)
	var circuit := OptionButton.new()
	for i in Circuits.count():
		circuit.add_item(Circuits.get_circuit(i)["name"])
	circuit.custom_minimum_size = Vector2(0, 42)
	col.add_child(circuit)
	var blurb := _label(col, String(Circuits.get_circuit(0)["blurb"]), 14, UiStyle.DIM)
	circuit.item_selected.connect(func(i: int) -> void:
		blurb.text = String(Circuits.get_circuit(i)["blurb"])
		preview.circuit_idx = i)
	_label(col, "Weather", 15, UiStyle.DIM)
	var weather := OptionButton.new()
	for n in ["Random", "Clear", "Overcast", "Rain", "Storm"]:
		weather.add_item(n)
	weather.custom_minimum_size = Vector2(0, 42)
	col.add_child(weather)
	_label(col, "Race length", 15, UiStyle.DIM)
	var laps := OptionButton.new()
	for n in ["Rookie  -  short race", "Racer  -  half the real distance", "Tournament  -  full real distance"]:
		laps.add_item(n)
	laps.select(Game.lap_level)
	laps.custom_minimum_size = Vector2(0, 42)
	col.add_child(laps)
	var go := _btn(col, "Start race", func() -> void:
		var w := weather.selected - 1                       # -1 random -> pick below
		if w < 0:
			w = [0, 0, 1, 2, 3][randi() % 5]
		Game.start_quick_race(w, laps.selected, circuit.selected))
	_btn(col, "Car setup", func() -> void: _setup_menu.show_menu(Game.setup))
	_btn(col, "Back", _show_main)
	_focus(go)


func _show_tp() -> void:
	var v := _screen("TEAM PRINCIPAL", "Run a Formula 1 team from the pit wall: two AI drivers, you make the calls - tyres, stops and pace.")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	v.add_child(row)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.custom_minimum_size = Vector2(460, 0)
	row.add_child(col)
	var preview := CircuitPreview.new()
	preview.custom_minimum_size = Vector2(380, 360)
	row.add_child(preview)
	var reals := Circuits.real_indices()
	_label(col, "Your team", 15, UiStyle.DIM)
	var team := OptionButton.new()
	for t in SeriesData.TEAMS[2]:
		team.add_item(t[0])
	team.custom_minimum_size = Vector2(0, 42)
	col.add_child(team)
	_label(col, "Circuit", 15, UiStyle.DIM)
	var circuit := OptionButton.new()
	for i in reals:
		circuit.add_item(Circuits.get_circuit(i)["name"])
	circuit.custom_minimum_size = Vector2(0, 42)
	col.add_child(circuit)
	preview.circuit_idx = reals[0]
	circuit.item_selected.connect(func(i: int) -> void: preview.circuit_idx = reals[i])
	_label(col, "Weather", 15, UiStyle.DIM)
	var weather := OptionButton.new()
	for n in ["Random", "Clear", "Overcast", "Rain", "Storm"]:
		weather.add_item(n)
	weather.custom_minimum_size = Vector2(0, 42)
	col.add_child(weather)
	_label(col, "Race length", 15, UiStyle.DIM)
	var laps := OptionButton.new()
	for n in ["Rookie  -  short race", "Racer  -  half the real distance", "Tournament  -  full real distance"]:
		laps.add_item(n)
	laps.select(Game.lap_level)
	laps.custom_minimum_size = Vector2(0, 42)
	col.add_child(laps)
	var go := _btn(col, "Go to the pit wall", func() -> void:
		var w := weather.selected - 1
		if w < 0:
			w = [0, 0, 1, 2, 3][randi() % 5]
		Game.start_tp_race(team.selected, w, laps.selected, reals[circuit.selected]))
	_btn(col, "Back", _show_main)
	_label(v, "In the race: [X] switch car   [P] call the stop   [T] choose tyres   [Up] push   [Down] conserve   [C] camera", 14, UiStyle.DIM)
	_focus(go)


# ---------------------------------------------------------------- new career

func _show_new_career() -> void:
	var v := _screen("NEW CAREER", "Three Formula 3 academy teams want a rookie. Pick the one you'll start with.")
	_label(v, "Driver name", 15, UiStyle.DIM)
	var name_edit := LineEdit.new()
	name_edit.text = "Rookie Driver"
	name_edit.max_length = 22
	name_edit.custom_minimum_size = Vector2(360, 44)
	v.add_child(name_edit)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var first: Button = null
	for o in Career.starting_offers():
		var offer: Dictionary = o
		var card := _card(row, "F3 ACADEMY TEAM", 300, Color(offer["color"]))
		var t := _label(card, String(offer["team"]), 24)
		t.add_theme_color_override("font_color", Color(offer["color"]).lightened(0.35))
		_row(card, "Car", "")
		card.add_child(UiTheme.make_bar(0.35 + float(offer["qn"]) * 0.65, Color(offer["color"]).lightened(0.2), 240))
		_row(card, "Salary", "$%s / season" % Career.fmt_money(offer["salary"]))
		_row(card, "Contract", "%d seasons" % offer["years"])
		_row(card, "Role", String(offer["role"]))
		_row(card, "Objective", String(offer["objective"]))
		var b := _btn(card, "Sign with %s" % offer["team"], func() -> void:
			Game.career = Career.new_game(name_edit.text, offer)
			Game.career.save()
			Game.in_career_flow = true
			_summary_seen = false
			_show_hub(), 0.0)
		if first == null:
			first = b
	_btn(v, "Back", _show_main, 160)
	_focus(first)


# ---------------------------------------------------------------- career routing + hub

func _route_career() -> void:
	var c := Game.career
	if c.phase == "offers":
		if _summary_seen:
			_show_offers()
		else:
			_show_season_summary()
	else:
		_show_hub()


func _show_hub() -> void:
	_in_mgr = false
	var c := Game.career
	var s := c.series()
	var v := _screen("%s  -  SEASON %d" % [String(s["name"]).to_upper(), c.season],
		"%s  |  %s  |  Round %d of %d" % [c.driver_name, c.contract["team"], c.round_idx + 1, s["rounds"]])
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)

	# --- driver card
	var d := _card(cols, "DRIVER", 330)
	_label(d, c.driver_name, 26)
	_label(d, "%s  -  %s" % [c.contract["team"], c.contract["role"]], 15, UiStyle.DIM)
	_row(d, "Rating", "%.1f" % c.rating)
	d.add_child(UiTheme.make_bar((c.rating - 30.0) / 68.0, UiStyle.GREEN, 280))
	_row(d, "Reputation", "%.0f / 100" % c.reputation)
	d.add_child(UiTheme.make_bar(c.reputation / 100.0, UiStyle.PURPLE, 280))
	_row(d, "Money", "$%s" % Career.fmt_money(c.money), UiStyle.YELLOW)
	_row(d, "Team credits", Career.fmt_money(c.credits), UiStyle.GREEN)
	_row(d, "Academy", String(c.academy["name"]) if c.academy_member() else "none", UiStyle.GREEN if c.academy_member() else UiStyle.DIM)
	_row(d, "Principal rapport", "%s  (%d)" % [Career.rapport_label(c.rapport), int(c.rapport)], UiStyle.GREEN if c.rapport >= 55.0 else (UiStyle.YELLOW if c.rapport >= 35.0 else UiStyle.RED))
	_row(d, "Licence", "%d / 12 points" % c.licence, UiStyle.TEXT if c.licence > 4 else UiStyle.RED)
	var tm := c.teammate()
	if not tm.is_empty():
		_row(d, "Team-mate", "%s  (%d pts)" % [tm["driver"], int(c.points.get(tm["driver"], 0))])
	_row(d, "Contract", "$%s / season, %d yr left" % [Career.fmt_money(c.contract["salary"]), c.contract["years_left"]])
	if not c.history.is_empty():
		_label(d, "CAREER SO FAR", 13, UiStyle.ACCENT)
		for h in c.history.slice(maxi(c.history.size() - 3, 0)):
			_label(d, "S%d %s: P%d (%d pts)" % [h["season"], h["series"], h["pos"], h["points"]], 14, UiStyle.DIM)

	# --- this week
	var mid := VBoxContainer.new()
	mid.add_theme_constant_override("separation", 12)
	cols.add_child(mid)
	var r := _card(mid, "WEEK %d OF %d  -  %s" % [c.week_number(), c.weeks_total(), c.step_name().to_upper()], 420)
	_label(r, c.venue(), 28)
	_label(r, "Round %d / %d   |   %s   |   %d laps" % [c.round_idx + 1, s["rounds"], s["name"],
		Circuits.laps_for(c.circuit_for_round(), int(s["laps"]), Game.lap_level)], 15, UiStyle.DIM)
	_row(r, "Forecast", WEATHER_NAMES[c.weather_for_round()])
	_row(r, "Expected", "P%d  (car + driver form)" % c.expected_position())
	_row(r, "Championship", "P%d, %d pts" % [c.player_standing(), c.points.get(c.driver_name, 0)])
	var plan := "Development week: spend team credits on the car, train, hire staff."
	if c.week_step == 1:
		plan = "Practice week: a free session with your engineer improves the car for the race."
	elif c.week_step == 2:
		plan = "Race week: qualify for your grid slot, agree the strategy with the team, then race."
	_label(r, plan, 14, UiStyle.YELLOW)
	if not c.scout_now.is_empty() and c.week_step == 2:
		_label(r, "SCOUT: %s from the %s is watching this race." % [c.scout_now["scout"], Academy.get_academy(int(c.scout_now["idx"]))["name"]], 14, UiStyle.GREEN)
	var first_btn: Button = null
	if c.week_step == 0:
		first_btn = _btn(mid, "Garage: upgrade the car  (%s credits)" % Career.fmt_money(c.credits), _show_garage)
		var tr := _btn(mid, "Simulator training  -  $%s  (+rating)" % Career.fmt_money(c.training_cost()), func() -> void:
			if c.train():
				c.save()
				_say("Training complete: rating %.1f" % c.rating)
				_show_hub()
			else:
				_say("Not available (already trained this round, or not enough money)."), 0.0, not c.can_train())
		tr.tooltip_text = "One session per development week."
		_btn(mid, "Staff office: hire engineer, coach, principal", _show_staff)
		_btn(mid, "Next week  >", func() -> void:
			c.advance_week()
			c.save()
			_show_hub())
	elif c.week_step == 1:
		var done := c.practiced_round == c.round_idx + c.season * 100
		first_btn = _btn(mid, "Free practice  (4 laps, alone on track)" if not done else "Practice done  (bonus +%.1f%% grip)" % (c.practice_bonus * 100.0),
			func() -> void: Game.start_practice(), 0.0, done)
		_btn(mid, "Staff office", _show_staff)
		_btn(mid, "Next week  >", func() -> void:
			c.advance_week()
			c.save()
			_show_hub())
	else:
		var qdone := c.quali_done()
		_btn(mid, "Qualifying  (3 laps)" if not qdone else "Qualified P%d  -  %s" % [c.quali_pos, UiStyle.fmt_time(c.quali_time)], func() -> void: Game.start_quali(), 0.0, qdone)
		_btn(mid, "Strategy meeting  (%s)" % ("agreed" if not c.strategy.is_empty() else "not held"), _show_strategy)
		var go := _btn(mid, "RACE", func() -> void: Game.start_career_race(), 0.0)
		go.custom_minimum_size = Vector2(0, 56)
		first_btn = go
	_btn(mid, "Academy and scouts  (%d offer%s, %d conditional)" % [c.academy_offers.size(), "" if c.academy_offers.size() == 1 else "s", c.conditional.size()], _show_academy)
	_btn(mid, "Car setup  (brakes, wings, gearing...)", func() -> void: _setup_menu.show_menu(Game.setup))
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override("separation", 8)
	mid.add_child(sub)
	_btn(sub, "Race history", _show_history, 160)
	var lvl_btn := _btn(sub, "Length: %s" % Game.LAP_LEVELS[Game.lap_level], func() -> void:
		Game.lap_level = (Game.lap_level + 1) % 3
		Game.save_prefs()
		_show_hub(), 160)
	lvl_btn.tooltip_text = "Rookie: short races. Racer: half the real number of laps. Tournament: the full real-life distance."
	_btn(sub, "Main menu", _show_main, 160)
	_focus(first_btn)

	# --- standings
	var st := _card(cols, "CHAMPIONSHIP", 330)
	_standings(st, c.standings_table())
	if c.per_team() > 1:
		var ct := _card(cols, "CONSTRUCTORS", 280)
		_standings(ct, c.team_table())

	# --- news
	var n := _card(v, "NEWS", 0.0)
	for line in c.news.slice(0, 3):
		_label(n, line, 14, UiStyle.DIM)


func _show_garage() -> void:
	var c := Game.career
	var v := _screen("GARAGE  -  %s" % c.contract["team"], "Team credits come from your results and from following the team principal's calls.")
	_label(v, "Team credits: %s     Expected finish: P%d" % [Career.fmt_money(c.credits), c.expected_position()], 20, UiStyle.YELLOW)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	for kind in Career.UPGRADES:
		var k: String = kind
		var card := _card(row, "UPGRADE", 300)
		_label(card, Career.UPGRADES[k], 20)
		var lvl := int(c.upgrades[k])
		card.add_child(UiTheme.make_bar(float(lvl) / Career.MAX_UPGRADE, UiStyle.GREEN, 260))
		_row(card, "Level", "%d / %d   (+%.1f%%)" % [lvl, Career.MAX_UPGRADE, lvl * 1.2])
		var cost := c.upgrade_cost(k)
		_btn(card, "Fit next level  -  %s credits" % Career.fmt_money(cost), func() -> void:
			if c.buy_upgrade(k):
				c.save()
				_show_garage()
			else:
				_say("Only in a development week, with enough credits."), 0.0, not c.can_upgrade(k))
	_label(v, "Upgrades make the whole team's cars quicker. Your expected finish also depends on your rating (%.0f) and recent form." % c.rating, 14, UiStyle.DIM)
	var back := _btn(v, "Back", _show_hub, 160)
	_focus(back)


func _show_staff() -> void:
	var c := Game.career
	var v := _screen("STAFF OFFICE", "Your money: $%s   |   E = experience, J = judgment. Wages are paid race by race." % Career.fmt_money(c.money))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	for role in Staff.ROLES:
		var rl: String = role
		var card := _card(row, String(Staff.ROLE_TITLES[rl]).to_upper(), 372)
		var cur: Dictionary = c.staff.get(rl, Staff.default_member(rl))
		_label(card, "%s  E %s  J %s  $%s/yr" % [cur["name"], Staff.stars(float(cur["exp"])), Staff.stars(float(cur["judg"])), Career.fmt_money(int(cur["salary"]))], 14, UiStyle.YELLOW)
		var blurb := _label(card, String(Staff.ROLE_BLURB[rl]), 12, UiStyle.DIM)
		blurb.autowrap_mode = TextServer.AUTOWRAP_WORD
		blurb.custom_minimum_size = Vector2(340, 0)
		for m in Staff.pool(rl, c.season, c.series_idx):
			var cand: Dictionary = m
			var same: bool = c.staff.has(rl) and c.staff[rl]["name"] == cand["name"]
			var b := _btn(card, "%s  E %s  J %s  $%s" % [cand["name"], Staff.stars(float(cand["exp"])), Staff.stars(float(cand["judg"])), Career.fmt_money(int(cand["salary"]))],
				func() -> void:
					if c.hire(rl, cand):
						c.save()
						_show_staff(), 0.0, same or int(cand["salary"]) > c.money * 6)
			b.tooltip_text = "Experience %d, judgment %d" % [cand["exp"], cand["judg"]]
		if c.staff.has(rl):
			_btn(card, "Release (back to the free default)", func() -> void:
				c.release(rl)
				c.save()
				_show_staff())
	var back := _btn(v, "Back", _show_hub, 160)
	_focus(back)


func _show_history() -> void:
	var c := Game.career
	var t := c.totals()
	var v := _screen("RACE HISTORY  -  %s" % c.driver_name, "%d races  |  %d wins  |  %d podiums  |  %d points  |  best finish %s  |  licence points %d / 12" % [
		t["races"], t["wins"], t["podiums"], t["points"], ("P%d" % t["best"]) if t["best"] > 0 else "-", c.licence])
	var card := _card(v, "LAST RACES", 900)
	if c.race_log.is_empty():
		_label(card, "No races yet.", 16, UiStyle.DIM)
	for r in c.race_log.slice(maxi(c.race_log.size() - 14, 0)):
		var line := "S%d %s R%d  %s  -  P%d of %d  %s  %d pts" % [r["season"], r["series"], r["round"], r["venue"], r["pos"], r["of"],
			("best " + UiStyle.fmt_time(float(r["best_lap"]))) if float(r["best_lap"]) > 0.0 else "-", r["pts"]]
		if float(r["penalty_s"]) > 0.0:
			line += "   +%ds pen" % int(r["penalty_s"])
		_label(card, line, 15, UiStyle.YELLOW if int(r["pos"]) == 1 else UiStyle.TEXT)
	var back := _btn(v, "Back", _show_hub, 160)
	_focus(back)


func _show_strategy() -> void:
	var c := Game.career
	var laps := Circuits.laps_for(c.circuit_for_round(), int(c.series()["laps"]), Game.lap_level)
	var dry := c.weather_for_round() < 2
	var tp: Dictionary = c.staff.get("principal", Staff.default_member("principal"))
	var v := _screen("STRATEGY MEETING", "%s at %s, %d laps, %s. Principal: %s." % [c.series()["short"], c.venue(), laps, "dry" if dry else "WET", tp["name"]])
	var info := _label(v, "", 17, UiStyle.YELLOW)
	var notes := _label(v, "", 13, UiStyle.DIM)
	notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes.custom_minimum_size = Vector2(900, 0)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)
	var left := _card(cols, "PIT STOPS", 470)
	_label(left, "Starting tyre", 14, UiStyle.DIM)
	var tyre := OptionButton.new()
	for i in TyreState.DATA.size():
		tyre.add_item(TyreState.compound_name(i))
	tyre.select(TyreState.Compound.MEDIUM)
	tyre.custom_minimum_size = Vector2(300, 38)
	left.add_child(tyre)
	_label(left, "Number of stops", 14, UiStyle.DIM)
	var nstops := OptionButton.new()
	for i in 4:
		nstops.add_item("%d stop%s" % [i, "" if i == 1 else "s"])
	nstops.select(1)
	nstops.custom_minimum_size = Vector2(300, 38)
	left.add_child(nstops)
	var stop_rows: Array = []
	for i in 3:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		left.add_child(row)
		_label(row, "Stop %d: lap" % (i + 1), 14, UiStyle.DIM)
		var lp := SpinBox.new()
		lp.min_value = 1
		lp.max_value = maxi(laps - 1, 1)
		lp.value = clampi(int(float(laps) * float(i + 1) / 3.0 + 0.5) if i > 0 else laps / 2, 1, maxi(laps - 1, 1))
		lp.custom_minimum_size = Vector2(90, 34)
		row.add_child(lp)
		_label(row, "tyre", 14, UiStyle.DIM)
		var tb := OptionButton.new()
		for k in TyreState.DATA.size():
			tb.add_item(TyreState.compound_name(k))
		tb.select(TyreState.Compound.HARD)
		tb.custom_minimum_size = Vector2(140, 34)
		row.add_child(tb)
		stop_rows.append({"row": row, "lap": lp, "tyre": tb})
	var right := _card(cols, "PACE AND TARGETS", 470)
	var pace_rows: Array = []
	for i in 2:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		right.add_child(row)
		var mb := OptionButton.new()
		for n in ["No pace call", "Push", "Save tyres"]:
			mb.add_item(n)
		mb.custom_minimum_size = Vector2(140, 34)
		row.add_child(mb)
		_label(row, "laps", 14, UiStyle.DIM)
		var a := SpinBox.new()
		a.min_value = 1
		a.max_value = laps
		a.value = 2 if i == 0 else maxi(laps - 3, 1)
		a.custom_minimum_size = Vector2(80, 34)
		row.add_child(a)
		_label(row, "to", 14, UiStyle.DIM)
		var b := SpinBox.new()
		b.min_value = 1
		b.max_value = laps
		b.value = mini(4, laps) if i == 0 else laps - 1
		b.custom_minimum_size = Vector2(80, 34)
		row.add_child(b)
		pace_rows.append({"mode": mb, "from": a, "to": b})
	var exp_pos := c.expected_position()
	var tgt := _spin_row(right, "Finish target: P (0 = none, car says P%d)" % exp_pos, 0, 8, 0)
	var hp := _spin_row(right, "Early running: hold P (0 = none)", 0, 8, 0)
	var hl := _spin_row(right, "... until lap", 0, maxi(laps - 1, 1), mini(4, maxi(laps - 1, 1)))
	var build := func() -> Dictionary:
		var stops: Array = []
		for i in nstops.selected:
			stops.append({"lap": int(stop_rows[i]["lap"].value), "tyre": stop_rows[i]["tyre"].selected})
		stops.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["lap"]) < int(y["lap"]))
		var pace: Array = []
		for pr in pace_rows:
			if pr["mode"].selected > 0 and int(pr["to"].value) >= int(pr["from"].value):
				pace.append({"mode": "push" if pr["mode"].selected == 1 else "save", "from": int(pr["from"].value), "to": int(pr["to"].value)})
		return {"start": tyre.selected, "stops": stops, "pace": pace, "target": int(tgt.value), "p1_pos": int(hp.value), "p1_to": int(hl.value) if int(hp.value) > 0 else 0}
	var recalc := func(_x: Variant = 0) -> void:
		for i in 3:
			stop_rows[i]["row"].visible = i < nstops.selected
		var a: Dictionary = c.plan_assessment(build.call(), dry)
		info.text = "Chance the team runs your plan: %d%%   (base say %d%%, rapport with the principal: %s %d)" % [int(float(a["chance"]) * 100.0), int(c.strategy_influence() * 100.0), Career.rapport_label(c.rapport), int(c.rapport)]
		notes.text = "  ".join(a["notes"]) if not a["notes"].is_empty() else "A sensible plan: the principal has no objections."
	nstops.item_selected.connect(recalc)
	tgt.value_changed.connect(recalc)
	for pr in pace_rows:
		pr["mode"].item_selected.connect(recalc)
	recalc.call()
	var msg := _label(v, "", 18, UiStyle.TEXT)
	if not c.strategy.is_empty():
		msg.text = "Agreed: start on %s%s%s." % [TyreState.compound_name(int(c.strategy["start"])),
			(", %d stop%s" % [c.strategy["stops"].size(), "" if c.strategy["stops"].size() == 1 else "s"]) if c.strategy.has("stops") else "",
			" (partly: the team keeps its own pace calls)" if c.strategy.get("partial", false) else (" (the team's plan)" if not c.strategy.get("accepted", false) else "")]
	var propose := _btn(v, "Propose this plan", func() -> void:
		var res := c.propose_strategy_plan(build.call(), dry)
		msg.text = String(res["message"])
		msg.add_theme_color_override("font_color", UiStyle.GREEN if res["status"] == "accepted" else (UiStyle.YELLOW if res["status"] == "partial" else UiStyle.RED))
		c.save(), 300)
	_btn(v, "Back", _show_hub, 160)
	_focus(propose)


# ---------------------------------------------------------------- season summary, offers, negotiation

func _show_season_summary() -> void:
	var c := Game.career
	var h: Dictionary = c.history[c.history.size() - 1]
	var v := _screen("SEASON %d COMPLETE" % h["season"], "%s  |  %s" % [SeriesData.series(c.series_idx)["name"], h["team"]])
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)
	var res := _card(cols, "YOUR SEASON", 420)
	_label(res, "Finished P%d" % h["pos"], 34, UiStyle.YELLOW if h["pos"] <= 3 else UiStyle.TEXT)
	_label(res, "%d points   |   champion: %s" % [h["points"], h["champion"]], 15, UiStyle.DIM)
	for r in c.results:
		_label(res, "%s  -  P%d  (+%d)" % [r["venue"], r["pos"], r["pts"]], 15)
	_row(res, "Reputation", "%.0f / 100" % c.reputation)
	_row(res, "Money", "$%s" % Career.fmt_money(c.money), UiStyle.YELLOW)
	var st := _card(cols, "FINAL STANDINGS", 340)
	_standings(st, c.standings_table())
	var b := _btn(v, "See contract offers", func() -> void:
		_summary_seen = true
		_show_offers(), 280)
	_focus(b)


func _show_offers() -> void:
	var c := Game.career
	var v := _screen("CONTRACT OFFERS", "Season %d is done. Where do you race next?   Reputation %.0f  |  Money $%s" % [
		c.season, c.reputation, Career.fmt_money(c.money)])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	var first: Button = null
	for o in c.offers:
		var offer: Dictionary = o
		var kind: String = offer["kind"]
		var tag: String = {"stay": "STAY", "renew": "RENEWAL", "move": "TRANSFER", "promotion": "PROMOTION"}.get(kind, "OFFER")
		var card := _card(row, "%s  -  %s" % [tag, SeriesData.series(offer["series_idx"])["short"]], 224, Color(offer["color"]))
		var t := _label(card, String(offer["team"]), 21)
		t.add_theme_color_override("font_color", Color(offer["color"]).lightened(0.35))
		_label(card, "Car competitiveness", 13, UiStyle.DIM)
		card.add_child(UiTheme.make_bar(0.3 + float(offer["qn"]) * 0.7, Color(offer["color"]).lightened(0.2), 190))
		_row(card, "Salary", "$%s/yr" % Career.fmt_money(offer["salary"]))
		_row(card, "Length", "%d season(s)" % offer["years"])
		_row(card, "Role", String(offer["role"]))
		var obj := _label(card, String(offer["objective"]), 14, UiStyle.DIM)
		obj.autowrap_mode = TextServer.AUTOWRAP_WORD
		obj.custom_minimum_size = Vector2(190, 0)
		var moving: bool = offer["team"] != c.contract["team"]
		var buyout := c.buyout_cost() if moving else 0
		if buyout > 0:
			_row(card, "Buy-out", "$%s" % Career.fmt_money(buyout), UiStyle.RED if c.money < buyout else UiStyle.TEXT)
		if kind == "stay":
			var b := _btn(card, "Stay with the team", func() -> void: _sign(offer, int(offer["salary"]), int(offer["years"])))
			if first == null:
				first = b
		else:
			var nb := _btn(card, "Negotiate", func() -> void: _show_negotiation(offer))
			if first == null:
				first = nb
			_btn(card, "Accept as offered", func() -> void: _sign(offer, int(offer["salary"]), int(offer["years"])),
				0.0, moving and c.money < buyout)
	_focus(first)


func _sign(offer: Dictionary, salary: int, years: int) -> void:
	var c := Game.career
	if c.sign(offer, salary, years):
		c.save()
		_summary_seen = false
		_say("Signed with %s." % offer["team"])
		_show_hub()
	else:
		_say("You can't afford the buy-out for that move.")


func _show_negotiation(offer: Dictionary) -> void:
	var c := Game.career
	var v := _screen("NEGOTIATION  -  %s" % String(offer["team"]).to_upper(),
		"Ask for more money or a different length. Push too far and they walk away.")
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)
	var info := _card(cols, "THEIR OFFER", 340, Color(offer["color"]))
	_label(info, String(offer["team"]), 24).add_theme_color_override("font_color", Color(offer["color"]).lightened(0.35))
	_row(info, "Series", String(SeriesData.series(offer["series_idx"])["name"]))
	_row(info, "Salary", "$%s / season" % Career.fmt_money(offer["salary"]))
	_row(info, "Length", "%d season(s)" % offer["years"])
	_row(info, "Role", String(offer["role"]))
	var moving: bool = offer["team"] != c.contract["team"]
	if moving and c.buyout_cost() > 0:
		_row(info, "Buy-out", "$%s" % Career.fmt_money(c.buyout_cost()))

	var ctl := _card(cols, "YOUR COUNTER", 520)
	var base: int = int(offer["salary"])
	_label(ctl, "Salary per season", 15, UiStyle.DIM)
	var ask_label := _label(ctl, "", 24, UiStyle.YELLOW)
	var slider := HSlider.new()
	slider.min_value = base
	slider.max_value = base * 1.6
	slider.step = maxf(1000.0, base * 0.01)
	slider.value = base
	slider.custom_minimum_size = Vector2(440, 28)
	ctl.add_child(slider)
	_label(ctl, "Contract length", 15, UiStyle.DIM)
	var years := OptionButton.new()
	for n in ["1 season", "2 seasons", "3 seasons"]:
		years.add_item(n)
	years.select(clampi(int(offer["years"]) - 1, 0, 2))
	years.custom_minimum_size = Vector2(0, 42)
	ctl.add_child(years)
	var msg := _label(ctl, "", 16, UiStyle.TEXT)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD
	msg.custom_minimum_size = Vector2(440, 48)
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	ctl.add_child(buttons)

	var update_label := func() -> void:
		var chance := c.acceptance_chance(offer, int(slider.value), years.selected + 1)
		ask_label.text = "$%s   (%+d%% vs offer)   -   %d%% chance they accept" % [Career.fmt_money(int(slider.value)), int(round((slider.value / base - 1.0) * 100.0)), int(round(chance * 100.0))]
		ask_label.add_theme_color_override("font_color", UiStyle.GREEN if chance >= 0.8 else (UiStyle.YELLOW if chance >= 0.35 else UiStyle.RED))
	slider.value_changed.connect(func(_v: float) -> void: update_label.call())
	years.item_selected.connect(func(_i: int) -> void: update_label.call())
	update_label.call()

	var show_buttons: Callable
	show_buttons = func(result: Dictionary) -> void:
		for b in buttons.get_children():
			buttons.remove_child(b)
			b.queue_free()
		var status := String(result.get("status", ""))
		if status == "accepted":
			_btn(buttons, "Sign for $%s x %d season(s)" % [Career.fmt_money(int(result["salary"])), int(result["years"])],
				func() -> void: _sign(offer, int(result["salary"]), int(result["years"])))
		elif status == "counter":
			_btn(buttons, "Accept their counter: $%s" % Career.fmt_money(int(result["salary"])),
				func() -> void: _sign(offer, int(result["salary"]), int(result["years"])))
		elif status == "withdrawn":
			c.offers.erase(offer)
			c.save()
			_btn(buttons, "Back to offers", _show_offers)
			return
		var propose := _btn(buttons, "Propose", func() -> void:
			var r := c.negotiate(offer, int(slider.value), years.selected + 1)
			msg.text = String(r["message"])
			msg.add_theme_color_override("font_color", {"accepted": UiStyle.GREEN, "counter": UiStyle.YELLOW}.get(r["status"], UiStyle.RED))
			show_buttons.call(r))
		_btn(buttons, "Back to offers", _show_offers)
		propose.call_deferred("grab_focus")
	show_buttons.call({})


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _setup_menu.open:
		if Game.in_career_flow and Game.career != null and Game.career.phase == "hub":
			_show_main()


# ---------------------------------------------------------------- screenshot tour (--menu-shots=<dir>)

func _snap(dir: String, name: String) -> void:
	for i in 8:
		await get_tree().process_frame
	DirAccess.make_dir_recursive_absolute(dir)
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])
	print("[shot] ", name)


func _fake_race(c: Career, rng: RandomNumberGenerator) -> void:
	var scored: Array[Dictionary] = []
	for sp in c.grid_specs():
		scored.append({"name": sp["name"], "finished": true, "is_player": sp["is_player"],
			"perf": float(sp["power"]) * 40.0 + float(sp["grip"]) * 40.0 + float(sp["ai_skill"]) * 60.0 + rng.randf_range(-6.0, 6.0) + (8.0 if sp["is_player"] else 0.0)})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["perf"] > b["perf"])
	c.record_race(scored)


func _demo_shots(dir: String) -> void:
	await _snap(dir, "m1_main")
	_show_quick()
	await _snap(dir, "m2_quick")
	_show_new_career()
	await _snap(dir, "m3_new_career")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var c := Career.new_game("Alex Mercer", Career.starting_offers()[0])
	Game.career = c
	Game.in_career_flow = true
	_fake_race(c, rng)
	_fake_race(c, rng)
	_show_hub()
	await _snap(dir, "m4_hub")
	c.credits = 30000
	_show_garage()
	await _snap(dir, "m4b_garage")
	c.money = 90000
	_show_staff()
	await _snap(dir, "m4c_staff")
	c.week_step = 2
	_show_strategy()
	await _snap(dir, "m4d_strategy")
	_show_history()
	await _snap(dir, "m4e_history")
	_show_tp()
	await _snap(dir, "m4f_tp")
	c.week_step = 0
	_show_hub()
	await _snap(dir, "m4g_hub_dev")
	_fake_race(c, rng)
	_fake_race(c, rng)
	c.reputation = 55.0
	c.generate_offers()
	_show_season_summary()
	await _snap(dir, "m5_season_summary")
	_show_offers()
	await _snap(dir, "m6_offers")
	var target: Dictionary = c.offers[c.offers.size() - 1]
	_show_negotiation(target)
	await _snap(dir, "m7_negotiation")
	var mg := ManagerCareer.new_game("Alex Mercer", 1, 3)
	Game.manager = mg
	Game.in_manager_flow = true
	_show_mgr_new()
	await _snap(dir, "g1_new")
	_show_mgr_hub()
	await _snap(dir, "g2_hub")
	mg.money = 3000000
	_show_mgr_garage()
	await _snap(dir, "g3_garage")
	_in_mgr = true
	_show_mgr_drivers()
	await _snap(dir, "g4_drivers")
	mg.fire_driver(1)
	_show_mgr_drivers()
	await _snap(dir, "g4a_fired")
	_show_mgr_negotiation(2, 0)
	await _snap(dir, "g4b_negotiation")
	mg.run_qualifying([2, 1])
	_show_mgr_quali()
	await _snap(dir, "g4c_quali")
	mg.sign_sponsor(0)
	_show_mgr_sponsors()
	await _snap(dir, "g4d_sponsors")
	_show_settings()
	await _snap(dir, "g0_settings")
	_show_howto()
	await _snap(dir, "g0_howto")
	mg.toggle_watch(mg.prospects[0]["name"])
	mg.toggle_watch(mg.prospects[2]["name"])
	for k in 3:
		mg._advance_scouting()
	_show_mgr_academy()
	await _snap(dir, "g4h_academy")
	var cac := Career.new_game("Alex Mercer", Career.starting_offers()[3])
	cac.academy_offers.append({"idx": 2, "years": 2, "expires": cac.weeks_passed + 5, "why": "They loved what they saw."})
	cac.conditional.append({"idx": 0, "objectives": [{"kind": "finish", "n": 2}, {"kind": "beat", "name": "Kofi Mensah"}, {"kind": "pace", "pct": 0.8}], "races_left": 3, "born": 0})
	cac.scout_now = {"idx": 1, "scout": "Rolf Ashworth", "days_total": 2, "days_done": 0, "scores": []}
	cac.scout_log.append("Mina Delgado (Titan Junior Programme): watching")
	Game.career = cac
	_show_academy()
	await _snap(dir, "m4h_academy")
	_show_mgr_weekend()
	await _snap(dir, "g4e_weekend")
	_show_mgr_targets()
	await _snap(dir, "g4f_targets")
	_show_mgr_talk(0, _show_mgr_drivers, "", mg.driver_feedback(0))
	await _snap(dir, "g4g_talk")
	_show_mgr_staff()
	await _snap(dir, "g5_staff")
	for k in 3:
		mg.record_race(mg.sim_race())
	Game.last_mgr_result = mg.race_log[mg.race_log.size() - 1]
	_show_mgr_result()
	await _snap(dir, "g6_result")
	Game.last_mgr_result = {}
	_show_mgr_standings()
	await _snap(dir, "g7_standings")
	mg.record_race(mg.sim_race())
	mg.record_race(mg.sim_race())
	mg.board = 80.0
	mg.reputation = 40.0
	mg.offers.clear()
	mg._make_promotion_offers()
	_show_mgr_season_end()
	await _snap(dir, "g8_season_end")
	_show_mgr_history()
	await _snap(dir, "g9_history")
	mg.sacked = true
	mg._make_offers_after_sack()
	_show_mgr_offers()
	await _snap(dir, "g10_offers")
	Game.manager = null
	Game.in_manager_flow = false
	_setup_menu.show_menu(Game.setup)
	_setup_menu.selected = 0
	await _snap(dir, "m8_setup")
	get_tree().quit()


# ---------------------------------------------------------------- manager career (team principal)

var _mgr_msg: Label = null
var _in_mgr := false                  # true while a Team Principal screen is up: budget shows in the header


func _route_manager() -> void:
	var m := Game.manager
	if not Game.last_mgr_result.is_empty():
		_show_mgr_result()
	elif m.phase == "offers":
		_show_mgr_offers()
	elif m.phase == "season_end":
		_show_mgr_season_end()
	else:
		_show_mgr_hub()


func _mgr_flash(text: String, good := false) -> void:
	if _mgr_msg != null and is_instance_valid(_mgr_msg):
		_mgr_msg.text = text
		_mgr_msg.add_theme_color_override("font_color", UiStyle.GREEN if good else UiStyle.RED)


func _show_mgr_new() -> void:
	var v := _screen("MANAGER CAREER", "Take over a team. Run both cars on race day, then build the team between races: budget, car, drivers, staff.")
	_label(v, "Your name", 15, UiStyle.DIM)
	var name_edit := LineEdit.new()
	name_edit.text = "Alex Mercer"
	name_edit.max_length = 22
	name_edit.custom_minimum_size = Vector2(360, 44)
	v.add_child(name_edit)
	_label(v, "Championship", 15, UiStyle.DIM)
	var ser := OptionButton.new()
	ser.add_item("Formula 2  -  smaller budgets, a chance to be promoted")
	ser.add_item("Formula 1  -  the pinnacle, big money and big pressure")
	ser.custom_minimum_size = Vector2(560, 42)
	v.add_child(ser)
	_label(v, "Team (best car first)", 15, UiStyle.DIM)
	var tm := OptionButton.new()
	tm.custom_minimum_size = Vector2(560, 42)
	v.add_child(tm)
	var info := _label(v, "", 16, UiStyle.YELLOW)
	var info2 := _label(v, "", 15, UiStyle.DIM)
	var seed_pick := randi() % 100000
	var fill := func() -> void:
		tm.clear()
		for t in SeriesData.TEAMS[ser.selected + 1]:
			tm.add_item(t[0])
		tm.select(tm.item_count - 1)
	var describe := func() -> void:
		var si := ser.selected + 1
		var probe := ManagerCareer.new_game("probe", si, tm.selected, seed_pick)
		var pt := probe.team()
		var ch := probe.chemistry(pt)
		info2.text = "Research already done: %d of %d (focus: %s)   |   drivers %s and %s, chemistry %d (%s)%s" % [
			ResearchTree.done_count(pt["research"]), ResearchTree.NODES.size(), pt["research"]["focus"], pt["drivers"][0]["name"], pt["drivers"][1]["name"],
			int(ch), ManagerCareer.chem_label(ch), " - they fight!" if ch < 50.0 else ""]
		var qn := SeriesData.team_qn(si, tm.selected)
		var e := ManagerCareer.econ(si)
		info.text = "Car quality %d%%   |   starting budget $%s   |   %s" % [int(qn * 100.0), ManagerCareer.fmt(int(e["start"])), "a title contender" if tm.selected == 0 else ("a midfield team" if tm.selected < tm.item_count - 1 else "a back-marker: low expectations, little money to waste")]
	fill.call()
	describe.call()
	ser.item_selected.connect(func(_i: int) -> void:
		fill.call()
		describe.call())
	tm.item_selected.connect(func(_i: int) -> void: describe.call())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	var go := _btn(row, "Start career", func() -> void:
		Game.manager = ManagerCareer.new_game(name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Principal", ser.selected + 1, tm.selected, seed_pick)
		Game.in_manager_flow = true
		Game.manager.save()
		_route_manager(), 220)
	_btn(row, "Back", _show_main, 140)
	_focus(go)


func _show_mgr_hub() -> void:
	_in_mgr = true
	var m := Game.manager
	var t := m.team()
	var v := _screen("%s  -  %s" % [String(t["name"]).to_upper(), String(m.series()["name"]).to_upper()],
		"Season %d, round %d of %d   |   principal %s" % [m.season, m.round_idx + 1, m.rounds_total(), m.manager_name])
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)

	var c1 := _card(cols, "YOUR TEAM", 380, Color(t["color"]))
	_row(c1, "Budget", "$" + ManagerCareer.fmt(m.money), UiStyle.GREEN if m.money > 0 else UiStyle.RED)
	_row(c1, "Reputation", "%d" % int(m.reputation))
	var brow := _row(c1, "Board", "%d%%" % int(m.board), UiStyle.GREEN if m.board >= 50.0 else (UiStyle.YELLOW if m.board > 30.0 else UiStyle.RED))
	_row(c1, "Target", "Finish P%d or better" % m.objective, UiStyle.YELLOW)
	_row(c1, "Standing", "P%d (strength says P%d)" % [m.player_rank(), m.strength_rank(m.player_team)])
	var chem := m.chemistry(t)
	_row(c1, "Chemistry", "%d  %s%s" % [int(chem), ManagerCareer.chem_label(chem), "  - they will fight!" if chem < 50.0 else ""],
		UiStyle.GREEN if chem >= 55.0 else (UiStyle.YELLOW if chem >= 40.0 else UiStyle.RED))
	_row(c1, "Research", "%d of %d nodes%s" % [ResearchTree.done_count(t["research"]), ResearchTree.NODES.size(), "  (%d active)" % t["research"]["active"].size() if not t["research"]["active"].is_empty() else ""])
	_label(c1, "CAR", 13, UiStyle.ACCENT)
	for k in ManagerCareer.KINDS:
		var lvl := int(t["dev"][k])
		var h := HBoxContainer.new()
		c1.add_child(h)
		var l := _label(h, String(ManagerCareer.KINDS[k]).split(" ")[0], 15, UiStyle.DIM)
		l.custom_minimum_size = Vector2(96, 0)
		h.add_child(UiTheme.make_bar(float(lvl) / ManagerCareer.MAX_DEV, Color(t["color"]).lightened(0.25), 150))
		_label(h, "  Lv %d" % lvl, 15)
	_label(c1, "DRIVERS", 13, UiStyle.ACCENT)
	for seat in 2:
		var d: Dictionary = t["drivers"][seat]
		if d.is_empty():
			_label(c1, "Seat %d: EMPTY - sign a driver" % (seat + 1), 15, UiStyle.RED)
		else:
			_label(c1, "%s  skill %d  age %d  %dy" % [d["name"], int(float(d["skill"]) * 100.0), int(d["age"]), int(d["years"])], 15)
			_label(c1, "      %s  (morale %d, motivation %d)" % [ManagerCareer.mood_label(ManagerCareer.morale_of(d)), int(ManagerCareer.morale_of(d)), int(ManagerCareer.motivation_of(d))], 12,
				UiStyle.GREEN if ManagerCareer.morale_of(d) >= 55.0 else (UiStyle.YELLOW if ManagerCareer.morale_of(d) >= 35.0 else UiStyle.RED))

	var c2 := _card(cols, "NEXT RACE", 420)
	_label(c2, "Round %d: %s" % [m.round_idx + 1, m.venue()], 20, UiStyle.TEXT)
	var preview := CircuitPreview.new()
	preview.custom_minimum_size = Vector2(380, 210)
	c2.add_child(preview)
	preview.circuit_idx = m.circuit_for_round()
	_label(c2, "Race length", 14, UiStyle.DIM)
	var lap := OptionButton.new()
	for n in ["Rookie  -  short race", "Racer  -  half distance", "Tournament  -  full distance"]:
		lap.add_item(n)
	lap.select(Game.lap_level)
	lap.item_selected.connect(func(i: int) -> void:
		Game.lap_level = i
		Game.save_prefs())
	c2.add_child(lap)
	var ready := m.seats_filled()
	var go := _btn(c2, "Race weekend: plan, qualifying and race", func() -> void: _show_mgr_weekend(), 0, not ready)
	_btn(c2, "Simulate the race", func() -> void:
		var res := m.record_race(m.sim_race())
		m.save()
		Game.last_mgr_result = res
		_route_manager(), 0, not ready)
	if not ready:
		_label(c2, "Fill both driver seats first.", 14, UiStyle.RED)

	var c3 := _card(cols, "CONSTRUCTORS", 300)
	_standings(c3, m.team_table())
	_label(c3, "NEWS", 13, UiStyle.ACCENT)
	for i in range(maxi(m.news.size() - 3, 0), m.news.size()):
		var nl := _label(c3, m.news[i], 13, UiStyle.DIM)
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.custom_minimum_size = Vector2(280, 0)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	v.add_child(bar)
	_btn(bar, "Research", _show_mgr_garage)
	_btn(bar, "Drivers", _show_mgr_drivers)
	_btn(bar, "Staff", _show_mgr_staff)
	_btn(bar, "Sponsors", _show_mgr_sponsors)
	_btn(bar, "Season targets", _show_mgr_targets)
	_btn(bar, "Academy (%d)" % m.academy.size(), func() -> void: _show_mgr_academy())
	_btn(bar, "Standings", _show_mgr_standings)
	_btn(bar, "History", _show_mgr_history)
	_btn(bar, "Main menu", func() -> void:
		m.save()
		_show_main())
	brow.tooltip_text = "Confidence drops when you miss expectations or run out of money. Below %d%% you are sacked." % int(ManagerCareer.SACK_AT)
	_focus(go if ready else bar.get_child(1))


func _show_mgr_garage() -> void:
	var m := Game.manager
	var t := m.team()
	var r: Dictionary = t["research"]
	var v := _screen("RESEARCH  -  %s" % t["name"], "Each car node is +2 levels (+2.4%) on that system. Nodes need their prerequisites, cost money and take races to finish.")
	_label(v, "Budget: $%s     Slots: %d of %d free     Researched: %d of %d     Car rating %d (P%d by strength)" % [
		ManagerCareer.fmt(m.money), m.research_slots_free(), ResearchTree.slots(r), ResearchTree.done_count(r), ResearchTree.NODES.size(),
		int(m.car_rating(t) * 100.0), m.strength_rank(m.player_team)], 17, UiStyle.YELLOW)
	_mgr_msg = _label(v, "", 16, UiStyle.GREEN)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	for br in ResearchTree.BRANCHES:
		var branch: String = br
		var focus := branch == ResearchTree.focus_branch(r)
		var card := _card(row, String(ResearchTree.BRANCH_TITLES[branch]) + ("   (team focus)" if focus else ""), 276, Color(t["color"]))
		card.add_theme_constant_override("separation", 3)
		for nd in ResearchTree.branch_nodes(branch):
			var node: Dictionary = nd
			var id: String = node["id"]
			var st := ResearchTree.state(r, id)
			var col := {"done": UiStyle.GREEN, "active": UiStyle.YELLOW, "available": UiStyle.TEXT, "locked": UiStyle.DIM}[st] as Color
			var mark := {"done": "[x] ", "active": "[>] ", "available": "[ ] ", "locked": "[-] "}[st] as String
			_label(card, mark + String(node["name"]), 15, col)
			var info := String(node["blurb"])
			if st == "locked":
				info = "needs " + ", ".join(ResearchTree.missing(r, id))
			elif st == "active":
				for a2 in r["active"]:
					if a2["id"] == id:
						info = "%d race(s) left" % int(a2["left"])
			var il := _label(card, "      " + info, 12, UiStyle.DIM)
			il.autowrap_mode = TextServer.AUTOWRAP_OFF
			if st == "available":
				var sb := _btn(card, "Research  $%s  (%d race%s)" % [ManagerCareer.fmt(m.research_cost(id)), ResearchTree.rounds(id), "" if ResearchTree.rounds(id) == 1 else "s"], func() -> void:
					var e := m.start_research(id)
					if e == "":
						m.save()
						_show_mgr_garage()
					else:
						_mgr_flash(e))
				sb.custom_minimum_size.y = 28.0
				sb.add_theme_font_size_override("font_size", 13)
	var back := _btn(v, "Back", _show_mgr_hub, 200)
	_focus(back)


func _driver_line(parent: Control, d: Dictionary) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	var n := _label(h, String(d["name"]), 16)
	n.custom_minimum_size = Vector2(170, 0)
	_label(h, "skill %d" % int(float(d["skill"]) * 100.0), 15, UiStyle.TEXT)
	_label(h, "potential %d" % int(float(d["pot"]) * 100.0), 15, UiStyle.DIM)
	_label(h, "age %d" % int(d["age"]), 15, UiStyle.DIM)
	_label(h, "ego %d  teamwork %d" % [int(d.get("ego", 50)), int(d.get("team", 50))], 15, UiStyle.DIM)
	_label(h, "$%s/yr" % ManagerCareer.fmt(int(d["wage"])), 15, UiStyle.DIM)


func _show_mgr_drivers() -> void:
	var m := Game.manager
	var t := m.team()
	var v := _screen("DRIVERS  -  %s" % t["name"], "Two seats. Young drivers grow towards their potential (faster with a good coach); veterans fade. Contracts run out.")
	_label(v, "Free agents want a signing fee of half a year's wage. Firing pays off the rest of the contract (half the wage for each year left).", 14, UiStyle.DIM)
	_mgr_msg = _label(v, "", 16, UiStyle.GREEN)
	_label(v, "YOUR DRIVERS", 13, UiStyle.ACCENT)
	for seat in 2:
		var d: Dictionary = t["drivers"][seat]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		v.add_child(h)
		if d.is_empty():
			_label(h, "Seat %d: VACANT - sign a free agent below" % (seat + 1), 16, UiStyle.RED)
		else:
			_driver_line(h, d)
			_label(h, "%dy left" % int(d["years"]), 15, UiStyle.DIM)
			var tseat := seat
			_btn(h, "Talk (%s)" % ManagerCareer.mood_label(ManagerCareer.morale_of(d)), func() -> void: _show_mgr_talk(tseat, _show_mgr_drivers))
			var fs := seat
			_btn(h, "Fire  -$%s" % ManagerCareer.fmt(m.buyout_cost(d)), func() -> void:
				var fe := m.fire_driver(fs)
				if fe == "":
					m.save()
					_show_mgr_drivers()
				else:
					_mgr_flash(fe))
			var s := seat
			_btn(h, "Extend 2y $%s" % ManagerCareer.fmt(int(d["wage"]) / 4), func() -> void:
				var e := m.extend_driver(s)
				if e == "":
					m.save()
					_show_mgr_drivers()
				else:
					_mgr_flash(e))
	_label(v, "FREE AGENTS", 13, UiStyle.ACCENT)
	for i in m.pool.size():
		var d: Dictionary = m.pool[i]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		v.add_child(h)
		_driver_line(h, d)
		for seat in 2:
			var idx := i
			var s := seat
			var pc := m.chemistry_if(d, seat)
			var sb := _btn(h, "Seat %d  chem %d" % [seat + 1, int(pc)], func() -> void: _show_mgr_negotiation(idx, s))
			sb.custom_minimum_size.y = 32.0
	var back := _btn(v, "Back", _show_mgr_hub, 200)
	_focus(back)


func _show_mgr_staff() -> void:
	var m := Game.manager
	var v := _screen("STAFF  -  %s" % m.team()["name"], "You are the principal. Hire a race engineer (cheaper development) and a driver coach (faster driver growth). E = experience, J = judgment.")
	_label(v, "Budget: $%s     your own principal rating: E%d J%d (grows each season)" % [ManagerCareer.fmt(m.money), int(m.staff["principal"]["exp"]), int(m.staff["principal"]["judg"])], 18, UiStyle.YELLOW)
	_mgr_msg = _label(v, "", 16, UiStyle.GREEN)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	for role in ManagerCareer.DRIVER_ROLES:
		var r: String = role
		var card := _card(row, String(Staff.ROLE_TITLES[r]).to_upper(), 372)
		var cur: Dictionary = m.staff.get(r, {})
		if cur.is_empty():
			_label(card, "None hired (a free, mediocre default)", 14, UiStyle.DIM)
		else:
			_label(card, "%s  E%d J%d  $%s/yr" % [cur["name"], int(cur["exp"]), int(cur["judg"]), ManagerCareer.fmt(int(cur["salary"]))], 15, UiStyle.GREEN)
			_btn(card, "Release", func() -> void:
				m.release_staff(r)
				m.save()
				_show_mgr_staff())
		for cand in Staff.pool(r, m.season, m.series_idx):
			var c: Dictionary = cand
			var scaled := c.duplicate()
			scaled["salary"] = int(int(c["salary"]) * float(ManagerCareer.econ(m.series_idx)["sponsor"]) / 250000.0 * 0.4)
			_btn(card, "%s  E%d J%d  $%s/yr" % [c["name"], int(c["exp"]), int(c["judg"]), ManagerCareer.fmt(int(scaled["salary"]))], func() -> void:
				m.hire(r, scaled)
				m.save()
				_show_mgr_staff())
	var back := _btn(v, "Back", _show_mgr_hub, 200)
	_focus(back)


func _show_mgr_standings() -> void:
	var m := Game.manager
	var v := _screen("STANDINGS  -  SEASON %d" % m.season, "After %d of %d rounds" % [m.round_idx, m.rounds_total()])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	v.add_child(row)
	var a := _card(row, "DRIVERS", 420)
	_standings(a, m.driver_table())
	var b := _card(row, "CONSTRUCTORS", 380)
	_standings(b, m.team_table())
	var back := _btn(v, "Back", _show_mgr_hub, 200)
	_focus(back)


func _show_mgr_history() -> void:
	var m := Game.manager
	var v := _screen("HISTORY  -  %s" % m.manager_name, "Your seasons and recent races.")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	v.add_child(row)
	var a := _card(row, "SEASONS", 520)
	if m.history.is_empty():
		_label(a, "No season completed yet.", 15, UiStyle.DIM)
	for h in m.history:
		var s: Dictionary = h
		_label(a, "S%d  %s  P%d (target P%d)  %d pts  - %s" % [s["season"], SeriesData.series(int(s["series"]))["short"], s["rank"], s["objective"], s["points"], s["verdict"]],
			15, UiStyle.GREEN if int(s["rank"]) <= int(s["objective"]) else UiStyle.TEXT)
		_label(a, "      %s  |  champions: %s" % [s["team"], s["champion"]], 13, UiStyle.DIM)
	var b := _card(row, "RECENT RACES", 460)
	for i in range(maxi(m.race_log.size() - 10, 0), m.race_log.size()):
		var r: Dictionary = m.race_log[i]
		var pos: Array = r["pos"]
		var ps := " / ".join(pos.map(func(p: Variant) -> String: return "P%d" % int(p) if int(p) > 0 else "DNF"))
		_label(b, "S%d R%d  %s  %s  %d pts" % [r["season"], r["round"], String(r["venue"]).left(14), ps, r["points"]], 14)
	var back := _btn(v, "Back", _show_mgr_hub, 200)
	_focus(back)


func _show_mgr_result() -> void:
	var m := Game.manager
	var r := Game.last_mgr_result
	var v := _screen("RACE REPORT  -  %s" % String(r.get("venue", "")).to_upper(), "Season %d, round %d" % [int(r["season"]), int(r["round"])])
	var card := _card(v, "RESULT", 600)
	var pos: Array = r["pos"]
	_row(card, "Cars", " / ".join(pos.map(func(p: Variant) -> String: return "P%d" % int(p) if int(p) > 0 else "DNF")), UiStyle.TEXT)
	_row(card, "Points", "%d   (team ranked P%d this race; expected P%d)" % [int(r["points"]), int(r["team_rank"]), int(r["expected"])], UiStyle.YELLOW)
	_row(card, "Income", "+$%s" % ManagerCareer.fmt(int(r["income"])), UiStyle.GREEN)
	_row(card, "Costs", "-$%s   (wages and running costs)" % ManagerCareer.fmt(int(r["cost"])), UiStyle.RED)
	var bd := float(r["board"])
	_row(card, "Board", "%+.0f  (now %d%%)" % [bd, int(m.board)], UiStyle.GREEN if bd >= 0.0 else UiStyle.RED)
	var gl: Array = r.get("goals", [])
	if not gl.is_empty():
		_label(v, "DRIVER TARGETS AND MORALE", 13, UiStyle.ACCENT)
		for gd in gl:
			var gdict: Dictionary = gd
			_label(v, "%s  -  morale %d (%+.0f)  %s" % [gdict["name"], int(gdict["morale"]), float(gdict["morale_delta"]), ManagerCareer.mood_label(float(gdict["morale"]))], 15,
				UiStyle.GREEN if float(gdict["morale_delta"]) >= 0.0 else UiStyle.RED)
			for it in gdict["items"]:
				_label(v, "      %s  %s" % ["met   " if it["met"] else "MISSED", it["text"]], 13, UiStyle.GREEN if it["met"] else UiStyle.RED)
	_label(v, "CONSTRUCTORS", 13, UiStyle.ACCENT)
	var tt := m.team_table()
	var shown: Array[Dictionary] = []
	shown.assign(tt.slice(0, 5))
	_standings(v, shown)
	var go := _btn(v, "Continue", func() -> void:
		Game.last_mgr_result = {}
		_route_manager(), 240)
	_focus(go)


func _show_mgr_season_end() -> void:
	var m := Game.manager
	var h: Dictionary = m.history[m.history.size() - 1]
	var v := _screen("SEASON %d COMPLETE" % h["season"], "%s  |  %s" % [SeriesData.series(int(h["series"]))["name"], h["team"]])
	var good := int(h["rank"]) <= int(h["objective"])
	var card := _card(v, "BOARD REVIEW", 680, UiStyle.GREEN if good else UiStyle.RED)
	_label(card, "%s: finished P%d, the board wanted P%d or better." % [h["verdict"], h["rank"], h["objective"]], 20, UiStyle.GREEN if good else UiStyle.YELLOW)
	_row(card, "Points", "%d   (constructors' champions: %s)" % [h["points"], h["champion"]])
	_row(card, "Budget", "$%s   (+$%s season bonus)" % [ManagerCareer.fmt(m.money), ManagerCareer.fmt(int(h["bonus"]))])
	_row(card, "Board", "%d%% confidence" % int(m.board), UiStyle.GREEN if m.board >= 50.0 else UiStyle.YELLOW)
	_row(card, "Reputation", "%d" % int(m.reputation))
	if not m.last_season_goals.is_empty():
		_label(v, "YOUR OWN SEASON TARGETS", 13, UiStyle.ACCENT)
		for it in m.last_season_goals:
			_label(v, "%s  %s" % ["met   " if it["met"] else "MISSED", it["text"]], 14, UiStyle.GREEN if it["met"] else UiStyle.RED)
	var first: Button = null
	if not m.offers.is_empty():
		_label(v, "A bigger job is on offer:", 18, UiStyle.YELLOW)
		for o in m.offers:
			var offer: Dictionary = o
			var b := _btn(v, "Take over %s  (%s)" % [offer["name"], SeriesData.series(int(offer["series"]))["short"]], func() -> void:
				m.take_offer(offer)
				m.save()
				_show_mgr_hub(), 520)
			if first == null:
				first = b
			_label(v, String(offer["reason"]), 13, UiStyle.DIM)
	var cont := _btn(v, "Stay at %s - start season %d" % [h["team"], m.season + 1], func() -> void:
		m.offers.clear()
		m.start_next_season()
		m.save()
		_show_mgr_hub(), 520)
	_focus(first if first != null else cont)


func _show_mgr_offers() -> void:
	var m := Game.manager
	var v := _screen("DISMISSED", "The board lost faith in you. Your reputation takes a hit - but other teams still want a principal.")
	var first: Button = null
	for o in m.offers:
		var offer: Dictionary = o
		var card := _card(v, "JOB OFFER", 620, Color(offer["color"]))
		_label(card, String(offer["name"]), 22)
		_label(card, String(offer["reason"]), 14, UiStyle.DIM)
		var b := _btn(card, "Accept", func() -> void:
			m.take_offer(offer)
			m.save()
			_show_mgr_hub(), 200)
		if first == null:
			first = b
	_btn(v, "Retire to the main menu", func() -> void:
		ManagerCareer.delete_save()
		Game.manager = null
		Game.in_manager_flow = false
		_show_main(), 260)
	_focus(first)



func _show_mgr_negotiation(pool_idx: int, seat: int) -> void:
	var m := Game.manager
	var d: Dictionary = m.pool[pool_idx]
	var cur: Dictionary = m.team()["drivers"][seat]
	var v := _screen("NEGOTIATION  -  %s" % String(d["name"]).to_upper(), "Offer less than their asking wage and you may save money - or lose them. Two failed offers and they walk.")
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)
	var info := _card(cols, "THE DRIVER", 360, Color(m.team()["color"]))
	_label(info, String(d["name"]), 24)
	_row(info, "Skill", "%d  (potential %d)" % [int(float(d["skill"]) * 100.0), int(float(d["pot"]) * 100.0)])
	_row(info, "Age", str(int(d["age"])))
	_row(info, "Ego", str(int(d.get("ego", 50))))
	_row(info, "Teamwork", str(int(d.get("team", 50))))
	_row(info, "Asking", "$%s / year" % ManagerCareer.fmt(int(d["wage"])))
	var pc := m.chemistry_if(d, seat)
	_row(info, "Chemistry", "%d  %s" % [int(pc), ManagerCareer.chem_label(pc)], UiStyle.GREEN if pc >= 55.0 else (UiStyle.YELLOW if pc >= 40.0 else UiStyle.RED))
	if not cur.is_empty():
		_row(info, "Replaces", "%s (buy-out $%s)" % [cur["name"], ManagerCareer.fmt(m.buyout_cost(cur))])
	var ctl := _card(cols, "YOUR OFFER", 520)
	var base := int(d["wage"])
	_label(ctl, "Wage per year", 15, UiStyle.DIM)
	var ask_label := _label(ctl, "", 22, UiStyle.YELLOW)
	var slider := HSlider.new()
	slider.min_value = base * 0.6
	slider.max_value = base
	slider.step = maxf(1000.0, base * 0.01)
	slider.value = base
	slider.custom_minimum_size = Vector2(440, 28)
	ctl.add_child(slider)
	_label(ctl, "Contract length", 15, UiStyle.DIM)
	var years := OptionButton.new()
	for n in ["1 season", "2 seasons", "3 seasons"]:
		years.add_item(n)
	years.select(int(d["years"]) - 1 if int(d["years"]) <= 3 else 1)
	years.custom_minimum_size = Vector2(0, 42)
	ctl.add_child(years)
	var msg := _label(ctl, "", 16, UiStyle.TEXT)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD
	msg.custom_minimum_size = Vector2(440, 48)
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	ctl.add_child(buttons)
	var update_label := func() -> void:
		var chance := m.signing_chance(d, int(slider.value), years.selected + 1)
		ask_label.text = "$%s   (%d%% of asking)   -   %d%% chance they accept" % [ManagerCareer.fmt(int(slider.value)), int(round(slider.value / base * 100.0)), int(round(chance * 100.0))]
		ask_label.add_theme_color_override("font_color", UiStyle.GREEN if chance >= 0.8 else (UiStyle.YELLOW if chance >= 0.35 else UiStyle.RED))
	slider.value_changed.connect(func(_v: float) -> void: update_label.call())
	years.item_selected.connect(func(_i: int) -> void: update_label.call())
	update_label.call()
	var sign_it := func(wage: int, yrs: int) -> void:
		var e := m.sign_driver(pool_idx, seat, wage, yrs)
		if e == "":
			m.save()
			_show_mgr_drivers()
		else:
			msg.text = e
			msg.add_theme_color_override("font_color", UiStyle.RED)
	var show_buttons: Callable
	show_buttons = func(result: Dictionary) -> void:
		for b in buttons.get_children():
			buttons.remove_child(b)
			b.queue_free()
		var status := String(result.get("status", ""))
		if status == "accepted" or status == "counter":
			_btn(buttons, "%s: $%s x %d season(s)  (signing fee $%s)" % ["Sign" if status == "accepted" else "Accept their counter", ManagerCareer.fmt(int(result["wage"])), int(result["years"]), ManagerCareer.fmt(int(result["wage"]) / 2)],
				func() -> void: sign_it.call(int(result["wage"]), int(result["years"])))
		elif status == "withdrawn":
			m.pool.remove_at(pool_idx)
			m.save()
			_btn(buttons, "Back to the drivers", _show_mgr_drivers)
			return
		var propose := _btn(buttons, "Make offer", func() -> void:
			var r := m.negotiate_driver(pool_idx, int(slider.value), years.selected + 1)
			if r["status"] == "accepted":
				sign_it.call(int(r["wage"]), int(r["years"]))
				return
			msg.text = String(r["message"])
			msg.add_theme_color_override("font_color", {"accepted": UiStyle.GREEN, "counter": UiStyle.YELLOW}.get(r["status"], UiStyle.RED))
			show_buttons.call(r))
		_btn(buttons, "Back", _show_mgr_drivers)
		propose.call_deferred("grab_focus")
	show_buttons.call({})



func _show_mgr_quali() -> void:
	var m := Game.manager
	var v := _screen("QUALIFYING  -  %s" % m.venue().to_upper(), "Choose how each of your drivers attacks the lap. A push lap is quicker but a mistake costs far more, and rain makes everything wilder.")
	var wet := m.weather_for_round() >= 2
	_label(v, "Round %d   |   forecast: %s" % [m.round_idx + 1, "RAIN - expect mistakes" if wet else "dry"], 17, UiStyle.YELLOW if wet else UiStyle.DIM)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	v.add_child(row)
	var left := _card(row, "YOUR RUN PLANS", 420, Color(m.team()["color"]))
	var picks: Array[OptionButton] = []
	for seat in 2:
		var d: Dictionary = m.team()["drivers"][seat]
		_label(left, "%s  (skill %d)" % [d["name"], int(float(d["skill"]) * 100.0)], 16)
		var ob := OptionButton.new()
		for n in ManagerCareer.QUALI_PLANS:
			ob.add_item(n)
		ob.select(1)
		ob.custom_minimum_size = Vector2(0, 40)
		left.add_child(ob)
		picks.append(ob)
	var done := not m.quali_grid.is_empty()
	var go: Button = null
	var right := _card(row, "GRID" if done else "RESULT", 520)
	if done:
		for i in m.quali_result.size():
			var q: Dictionary = m.quali_result[i]
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 8)
			right.add_child(h)
			var pos := _label(h, str(i + 1), 15, UiStyle.DIM)
			pos.custom_minimum_size = Vector2(22, 0)
			_color_chip(h, String(q["color"]), 18)
			var nm := _label(h, String(q["name"]), 15, UiStyle.YELLOW if q["mine"] else UiStyle.TEXT)
			nm.custom_minimum_size = Vector2(170, 0)
			var gap := float(q["time"]) - float(m.quali_result[0]["time"])
			_label(h, "%.3f" % float(q["time"]) if i == 0 else "+%.3f" % gap, 15, UiStyle.TEXT)
			if String(q["note"]) != "":
				_label(h, "  " + String(q["note"]), 13, UiStyle.RED)
		go = _btn(v, "Go racing from the grid", func() -> void: Game.start_manager_race(), 360)
	else:
		_label(right, "Qualifying has not been run yet.", 15, UiStyle.DIM)
		go = _btn(v, "Run qualifying", func() -> void:
			m.run_qualifying([picks[0].selected, picks[1].selected])
			m.save()
			_show_mgr_quali(), 360)
		_btn(v, "Skip qualifying (grid by car pace)", func() -> void: Game.start_manager_race(), 360)
	_btn(v, "Back", _show_mgr_hub, 200)
	_focus(go)


func _show_mgr_sponsors() -> void:
	var m := Game.manager
	var v := _screen("SPONSORS  -  %s" % m.team()["name"], "Each deal pays every race and a bonus at season end if the goal is met. Miss it and you pay part back and the board frowns.")
	_label(v, "Budget: $%s     Slots: %d of %d used     Sponsor income per race: $%s" % [ManagerCareer.fmt(m.money), m.sponsors.size(), m.sponsor_slots(), ManagerCareer.fmt(m.sponsor_income_per_race())], 17, UiStyle.YELLOW)
	_mgr_msg = _label(v, "", 16, UiStyle.GREEN)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var a := _card(row, "SIGNED", 560)
	if m.sponsors.is_empty():
		_label(a, "No sponsors yet.", 15, UiStyle.DIM)
	for d in m.sponsors:
		var ok := m.sponsor_met(d)
		_label(a, "%s  -  $%s/race, bonus $%s" % [d["name"], ManagerCareer.fmt(int(d["pay"])), ManagerCareer.fmt(int(d["bonus"]))], 16)
		var prog := "now P%d" % m.sponsor_value(d) if d["kind"] == "rank" else "%d / %d" % [m.sponsor_value(d), int(d["goal"])]
		if d["kind"] == "beat":
			prog = "ahead now" if ok else "behind now"
		_label(a, "      %s   (%s)" % [d["text"], prog], 13, UiStyle.GREEN if ok else UiStyle.YELLOW)
	var b := _card(row, "OFFERS THIS SEASON", 560)
	for i in m.sponsor_offers.size():
		var d: Dictionary = m.sponsor_offers[i]
		var tag := ["comfortable", "fair", "ambitious"][int(d["diff"])] as String
		_label(b, "%s  -  $%s/race, bonus $%s  (%s)" % [d["name"], ManagerCareer.fmt(int(d["pay"])), ManagerCareer.fmt(int(d["bonus"])), tag], 15)
		_label(b, "      " + String(d["text"]), 13, UiStyle.DIM)
		var idx := i
		var sb := _btn(b, "Sign  (+$%s now)" % ManagerCareer.fmt(int(d["pay"]) * 2), func() -> void:
			var e := m.sign_sponsor(idx)
			if e == "":
				m.save()
				_show_mgr_sponsors()
			else:
				_mgr_flash(e), 0, m.sponsors.size() >= m.sponsor_slots())
		sb.custom_minimum_size.y = 30.0
	var back := _btn(v, "Back", _show_mgr_hub, 200)
	_focus(back)


# ---------------------------------------------------------------- targets, weekend plan and driver talks

func _spin_row(parent: Control, text: String, lo: float, hi: float, val: float, step := 1.0) -> SpinBox:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	var l := _label(h, text, 15, UiStyle.DIM)
	l.custom_minimum_size = Vector2(330, 0)
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.value = val
	sb.custom_minimum_size = Vector2(120, 34)
	h.add_child(sb)
	return sb


func _show_mgr_weekend() -> void:
	var m := Game.manager
	var laps := Circuits.laps_for(m.circuit_for_round(), 5, Game.lap_level)
	var v := _screen("WEEKEND PLAN  -  %s" % m.venue().to_upper(), "Targets for each driver. Realistic ones build morale, impossible ones wear it down. In the race your drivers push when they are behind the plan.")
	var wet := m.weather_for_round() >= 2
	_label(v, "Round %d   |   %d laps   |   forecast: %s" % [m.round_idx + 1, laps, "RAIN" if wet else "dry"], 16, UiStyle.YELLOW if wet else UiStyle.DIM)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)
	var ctrl: Array = []
	var nmax := m.teams.size() * 2
	var rivals := m.rival_candidates()
	for seat in 2:
		var d: Dictionary = m.team()["drivers"][seat]
		var g: Dictionary = (m.weekend["seats"][seat] if m.weekend.get("set", false) else m.suggest_goal(seat, laps))
		var card := _card(cols, String(d["name"]).to_upper(), 580, Color(m.team()["color"]))
		var mo := ManagerCareer.morale_of(d)
		_label(card, "Morale %d (%s)   |   motivation %d   |   realistic finish P%d" % [int(mo), ManagerCareer.mood_label(mo), int(ManagerCareer.motivation_of(d)), m.expected_pos(d)], 14,
			UiStyle.GREEN if mo >= 55.0 else (UiStyle.YELLOW if mo >= 35.0 else UiStyle.RED))
		var q := _spin_row(card, "Qualify P or better", 1, nmax, int(g["quali"]))
		var hp := _spin_row(card, "Early laps: hold P (0 = no early plan)", 0, nmax, int(g["p1_pos"]))
		var hl := _spin_row(card, "... until lap", 0, maxi(laps - 1, 1), int(g["p1_to"]))
		var fin := _spin_row(card, "Finish P or better", 1, nmax, int(g["finish"]))
		var flo := _spin_row(card, "Never fall to P (0 = off)", 0, nmax, int(g["floor"]))
		var rl := _label(card, "Beat this rival", 15, UiStyle.DIM)
		var rv := OptionButton.new()
		rv.add_item("No rival target")
		for nm in rivals:
			rv.add_item(nm)
		var ri := rivals.find(String(g.get("rival", "")))
		rv.select(ri + 1 if ri >= 0 else 0)
		rv.custom_minimum_size = Vector2(0, 38)
		card.add_child(rv)
		rl.visible = false
		var verdict := _label(card, "", 15, UiStyle.YELLOW)
		var upd := func(_x: float = 0.0) -> void:
			var e := m.expected_pos(d)
			verdict.text = "Qualifying: %s   |   finish: %s%s" % [ManagerCareer.ambition_label(int(q.value), e), ManagerCareer.ambition_label(int(fin.value), e),
				("   |   early plan: " + ManagerCareer.ambition_label(int(hp.value), e)) if int(hp.value) > 0 else ""]
		q.value_changed.connect(upd)
		fin.value_changed.connect(upd)
		hp.value_changed.connect(upd)
		upd.call()
		var tseat := seat
		_btn(card, "Talk to %s" % String(d["name"]).get_slice(" ", 0), func() -> void: _show_mgr_talk(tseat, _show_mgr_weekend))
		ctrl.append({"q": q, "hp": hp, "hl": hl, "fin": fin, "flo": flo, "rv": rv})
	var collect := func() -> Dictionary:
		var seats: Array = []
		for c in ctrl:
			var hp_v := int(c["hp"].value)
			seats.append({"quali": int(c["q"].value), "finish": int(c["fin"].value), "p1_pos": hp_v, "p1_to": int(c["hl"].value) if hp_v > 0 else 0,
				"floor": int(c["flo"].value), "rival": "" if c["rv"].selected <= 0 else rivals[c["rv"].selected - 1]})
		return {"set": true, "seats": seats}
	var go := _btn(v, "Confirm the plan and go to qualifying", func() -> void:
		m.weekend = collect.call()
		m.save()
		_show_mgr_quali(), 460)
	_btn(v, "No targets this weekend", func() -> void:
		m.weekend = {}
		_show_mgr_quali(), 460)
	_btn(v, "Back", _show_mgr_hub, 200)
	_focus(go)


func _show_mgr_targets() -> void:
	var m := Game.manager
	var t: Dictionary = m.season_targets
	var v := _screen("SEASON TARGETS  -  %s" % m.team()["name"], "Your own goals for the year, on top of the board's. Meet them and the board and drivers are pleased; miss them and morale suffers.")
	_label(v, "Board objective: constructors' P%d or better.   Strength says P%d.   Targets set: %s" % [m.objective, m.strength_rank(m.player_team), "yes" if t.get("set", false) else "not yet"], 16, UiStyle.YELLOW)
	var card := _card(v, "TARGETS", 760)
	var ctrl := {}
	var nmax := m.teams.size() * 2
	var drv: Array = []
	var rivs: Array = []
	var rivals := m.rival_candidates()
	for seat in 2:
		var d: Dictionary = m.team()["drivers"][seat]
		if d.is_empty():
			continue
		drv.append(_spin_row(card, "%s: top N in the drivers' table (realistic P%d)" % [d["name"], m.expected_pos(d)], 1, nmax, int(t["driver"][seat])))
		var rl := _label(card, "      ... and finish ahead of:", 14, UiStyle.DIM)
		var rv := OptionButton.new()
		rv.add_item("No rival target")
		for nm in rivals:
			rv.add_item(nm)
		var ri := rivals.find(String(t["driver_rival"][seat]))
		rv.select(ri + 1 if ri >= 0 else 0)
		rv.custom_minimum_size = Vector2(0, 36)
		card.add_child(rv)
		rl.visible = true
		rivs.append(rv)
	var cons := _spin_row(card, "Constructors' table: P or better", 1, m.teams.size(), int(t["constructors"]))
	var pts := _spin_row(card, "Minimum team points (expected %d)" % int(m._expected_points()), 0, 2000, int(t["points"]), 5.0)
	var pod := _spin_row(card, "Minimum podium finishes", 0, 60, int(t["podiums"]))
	var pit := _spin_row(card, "Average pit stop at most (seconds)", 1.5, 6.0, float(t["pit_avg"]), 0.1)
	_label(card, "NOW:  %d points, %d podiums, %s" % [int(m.team_pts.get(m.team()["name"], 0)), int(m.season_stats["podiums"]),
		("average stop %.2f s" % (float(m.season_stats.get("pit_sum", 0.0)) / float(maxi(int(m.season_stats.get("pit_n", 0)), 1)))) if int(m.season_stats.get("pit_n", 0)) > 0 else "no pit stops yet"], 14, UiStyle.DIM)
	var save := _btn(v, "Save the season targets", func() -> void:
		var dl: Array = []
		var rl2: Array = []
		for i in drv.size():
			dl.append(int(drv[i].value))
			rl2.append("" if rivs[i].selected <= 0 else rivals[rivs[i].selected - 1])
		while dl.size() < 2:
			dl.append(5)
			rl2.append("")
		m.season_targets = {"set": true, "driver": dl, "driver_rival": rl2, "constructors": int(cons.value), "points": int(pts.value), "podiums": int(pod.value), "pit_avg": float(pit.value)}
		m.save()
		_show_mgr_hub(), 360)
	_btn(v, "Clear the targets", func() -> void:
		m.season_targets = m.default_season_targets()
		m.save()
		_show_mgr_hub(), 360)
	_btn(v, "Back", _show_mgr_hub, 200)
	_focus(save)


## Talk to one of your drivers: encourage, give a hard team talk, or ask how he feels. One talk per driver per weekend.
func _show_mgr_talk(seat: int, back: Callable, message := "", feedback: Array = []) -> void:
	var m := Game.manager
	var d: Dictionary = m.team()["drivers"][seat]
	var v := _screen("TALK TO %s" % String(d["name"]).to_upper(), "A word from the principal. Encouragement lifts morale; a hard talk can fire a driver up, or backfire. Asking is free.")
	var card := _card(v, "HOW HE FEELS", 640, Color(m.team()["color"]))
	var mo := ManagerCareer.morale_of(d)
	var h1 := HBoxContainer.new()
	card.add_child(h1)
	_label(h1, "Morale      ", 15, UiStyle.DIM)
	h1.add_child(UiTheme.make_bar(mo / 100.0, UiStyle.GREEN if mo >= 55.0 else (UiStyle.YELLOW if mo >= 35.0 else UiStyle.RED), 240))
	_label(h1, "   %d  %s" % [int(mo), ManagerCareer.mood_label(mo)], 15)
	var h2 := HBoxContainer.new()
	card.add_child(h2)
	_label(h2, "Motivation  ", 15, UiStyle.DIM)
	h2.add_child(UiTheme.make_bar(ManagerCareer.motivation_of(d) / 100.0, UiStyle.BLUE, 240))
	_label(h2, "   %d" % int(ManagerCareer.motivation_of(d)), 15)
	_label(card, "Motivation drives how hard he pushes to meet targets and how fast he develops. Morale below 35 drags it down.", 12, UiStyle.DIM)
	if message != "":
		var ml := _label(v, message, 17, UiStyle.YELLOW)
		ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ml.custom_minimum_size = Vector2(640, 0)
	var used := m.talk_used(seat)
	var again := func(res: Dictionary) -> void:
		m.save()
		_show_mgr_talk(seat, back, String(res["message"]))
	_btn(v, "Encourage him", func() -> void: again.call(m.talk_encourage(seat)), 420, used)
	_btn(v, "Hard team talk  (%d%% to land well)" % int(m.hard_talk_chance(seat) * 100.0), func() -> void: again.call(m.talk_hard(seat)), 420, used)
	_btn(v, "Ask for his feedback", func() -> void: _show_mgr_talk(seat, back, message, m.driver_feedback(seat)), 420)
	if used:
		_label(v, "You have already spoken to him this weekend.", 14, UiStyle.DIM)
	if not feedback.is_empty():
		var fc := _card(v, "FEEDBACK", 640)
		for line in feedback:
			var fl := _label(fc, "- " + String(line), 15)
			fl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			fl.custom_minimum_size = Vector2(620, 0)
	var bk := _btn(v, "Back", back, 200)
	_focus(bk)


func _has_arg(prefix: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return true
	return false


func _show_settings() -> void:
	var v := _screen("SETTINGS", "Saved automatically.")
	var card := _card(v, "SOUND AND PICTURE", 640)
	var vh := HBoxContainer.new()
	card.add_child(vh)
	_label(vh, "Master volume   ", 16, UiStyle.DIM)
	var vs := HSlider.new()
	vs.min_value = 0.0
	vs.max_value = 1.0
	vs.step = 0.05
	vs.value = Game.volume
	vs.custom_minimum_size = Vector2(300, 28)
	vs.value_changed.connect(func(x: float) -> void:
		Game.volume = x
		Game.apply_settings()
		Game.save_prefs())
	vh.add_child(vs)
	_label(card, "Graphics quality (lower is faster on weak laptops)", 15, UiStyle.DIM)
	var q := OptionButton.new()
	for n in ["Low  -  fastest", "Medium", "High"]:
		q.add_item(n)
	q.select(Game.quality_pref)
	q.custom_minimum_size = Vector2(0, 42)
	q.item_selected.connect(func(i: int) -> void:
		Game.quality_pref = i
		Game.save_prefs())
	card.add_child(q)
	var fs := CheckButton.new()
	fs.text = "Fullscreen"
	fs.button_pressed = Game.fullscreen
	fs.toggled.connect(func(on: bool) -> void:
		Game.fullscreen = on
		Game.apply_settings()
		Game.save_prefs())
	card.add_child(fs)
	var card2 := _card(v, "RACE DEFAULTS", 640)
	_label(card2, "Race length", 15, UiStyle.DIM)
	var lap := OptionButton.new()
	for n in ["Rookie  -  short race", "Racer  -  half distance", "Tournament  -  full distance"]:
		lap.add_item(n)
	lap.select(Game.lap_level)
	lap.custom_minimum_size = Vector2(0, 42)
	lap.item_selected.connect(func(i: int) -> void:
		Game.lap_level = i
		Game.save_prefs())
	card2.add_child(lap)
	_label(card2, "Starting camera: press C in a race to change it; the last one you used is remembered.", 13, UiStyle.DIM)
	_btn(v, "Show the first-run guide again", func() -> void:
		Game.tutorial_seen = false
		Game.save_prefs()
		_show_howto(), 360)
	var back := _btn(v, "Back", _show_main, 200)
	_focus(back)


func _show_howto() -> void:
	Game.tutorial_seen = true
	Game.save_prefs()
	var v := _screen("HOW TO PLAY", "Everything you need for your first race.")
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	v.add_child(cols)
	var a := _card(cols, "DRIVING", 470)
	for line in ["W / S   throttle and brake (hold S at a stop to reverse)", "A / D   steer.  Gamepad: triggers and left stick",
			"C   camera   L   racing line   R   reset to track", "P   call a pit stop   1-4 / T   choose tyres", "G   ask the engineer about strategy   Tab   car setup",
			"[ and ]   brake bias   Esc   pause   H   all controls"]:
		_label(a, line, 14)
	_label(a, "THE HUD", 13, UiStyle.ACCENT)
	for line in ["Left: timing tower with gaps, tyres, pit stops and time penalties (+5s)", "Bottom: speed, gear, lap times and the next corner",
			"Bottom-right map: the engineer's short notes about your driving", "Triangles above the dash: cars behind you.  Green = far, orange = closing, red = attack range"]:
		var l := _label(a, "- " + line, 13, UiStyle.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(440, 0)
	var b := _card(cols, "RACE CONTROL", 470)
	for line in ["Yellow flag: a car is stopped ahead. Lift and do not overtake.", "Safety car: hold the speed shown on the banner. Go too fast and you get +5 s.",
			"The pit lane is cheap under the safety car: a good time to change tyres.", "Leaving the track: grass and gravel cut your grip, sand almost stops the car.",
			"Damage: hitting cars, kerbs at speed or traps breaks parts. The engineer says which and how bad; a pit stop repairs everything.",
			"Blue flag note: a lapping car is behind you, let it through.", "Y / U: copy or refuse the principal's instruction in career races."]:
		var l := _label(b, "- " + line, 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(440, 0)
	_label(b, "CAREER WEEK", 13, UiStyle.ACCENT)
	for line in ["Development: upgrade the car, train, hire staff.", "Practice: a free session; the best lap becomes your ghost.", "Race week: qualify (3 laps), agree a strategy, race."]:
		_label(b, "- " + line, 14, UiStyle.DIM)
	var go := _btn(v, "Got it", _show_main, 240)
	_focus(go)



# ---------------------------------------------------------------- academies and scouting

func _show_academy() -> void:
	var c := Game.career
	var v := _screen("ACADEMIES AND SCOUTS", "Every Formula 1 team runs a junior programme. Their scouts come to races when your reputation is worth a look; a place speeds up your development.")
	var top := _card(v, "YOUR ACADEMY", 900)
	if c.academy_member():
		_label(top, "%s" % c.academy["name"], 22, UiStyle.YELLOW)
		_label(top, "Development x%.2f   |   $%s per race   |   member since season %d" % [float(c.academy["dev"]), Career.fmt_money(int(c.academy["stipend"])), int(c.academy["since"])], 15)
		_label(top, "Its feeder team will make you an offer when you move up.", 13, UiStyle.DIM)
		_btn(top, "Leave the academy  (-2 reputation)", func() -> void:
			c.leave_academy()
			c.save()
			_show_academy(), 340)
	else:
		_label(top, "You belong to no academy yet. Good results bring scouts to your races.", 15, UiStyle.DIM)
	if not c.scout_now.is_empty():
		var sc := _card(v, "A SCOUT IS COMING", 900, UiStyle.YELLOW)
		var a := Academy.get_academy(int(c.scout_now["idx"]))
		_label(sc, "%s from the %s will watch %d race%s." % [c.scout_now["scout"], a["name"], int(c.scout_now["days_total"]), "" if int(c.scout_now["days_total"]) == 1 else "s"], 16, UiStyle.YELLOW)
		_label(sc, "They judge results against what the car should deliver, your pace against the field, clean driving and consistency.", 13, UiStyle.DIM)
	if not c.academy_offers.is_empty():
		_label(v, "OFFICIAL OFFERS  (take your time: they stand for a few weeks)", 13, UiStyle.ACCENT)
		for i in c.academy_offers.size():
			var o: Dictionary = c.academy_offers[i]
			var a2 := Academy.get_academy(int(o["idx"]))
			var card := _card(v, String(a2["name"]).to_upper(), 900, Color(String(a2["color"])))
			_label(card, "%s  Development x%.2f, $%s per race, %d years.  Offer stands for %d more weeks." % [o["why"], float(a2["dev"]), Career.fmt_money(int(a2["stipend"])), int(o["years"]), c.weeks_left(o)], 15)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			card.add_child(row)
			var idx := i
			_btn(row, "Join this academy", func() -> void:
				c.accept_academy(idx)
				c.save()
				_show_academy(), 280)
			_btn(row, "Decline", func() -> void:
				c.decline_academy(idx)
				c.save()
				_show_academy(), 160)
	if not c.conditional.is_empty():
		_label(v, "CONDITIONAL OFFERS  (meet all of the objectives in a single race)", 13, UiStyle.ACCENT)
		for cd in c.conditional:
			var a3 := Academy.get_academy(int(cd["idx"]))
			var card2 := _card(v, String(a3["name"]).to_upper(), 900, Color(String(a3["color"])))
			_label(card2, "They will make an official offer if you do all of this within %d race%s:" % [int(cd["races_left"]), "" if int(cd["races_left"]) == 1 else "s"], 15, UiStyle.YELLOW)
			for ob in cd["objectives"]:
				_label(card2, "  -  " + Academy.describe(ob), 16)
	if not c.scout_log.is_empty():
		var lg := _card(v, "SCOUT REPORTS", 900)
		for line in c.scout_log.slice(0, 6):
			_label(lg, String(line), 14, UiStyle.DIM)
	var ref := _card(v, "THE ACADEMIES", 900)
	for a4 in Academy.list():
		var here := c.academy_member() and int(c.academy["idx"]) == int(a4["idx"])
		_label(ref, "%s%s   development x%.2f   $%s per race   (scouts notice you around reputation %d)" % [a4["name"], "  <- yours" if here else "", float(a4["dev"]), Career.fmt_money(int(a4["stipend"])), int(a4["tier_rep"])], 14,
			UiStyle.YELLOW if here else UiStyle.TEXT)
	var back := _btn(v, "Back", _show_hub, 200)
	_focus(back)


func _show_mgr_academy(msg := "", good := false) -> void:
	var m := Game.manager
	var v := _screen("ACADEMY AND SCOUTING", "Express interest in young drivers, scout them to learn their true potential, then sign the best into your academy and promote graduates to a race seat.")
	_label(v, "Budget: $%s     Academy places: %d of %d     Scouting: %s     Stipend per academy driver: $%s per race" % [ManagerCareer.fmt(m.money), m.academy.size(), m.academy_slots(),
		("%s (E%d J%d)" % [m.staff["scout"]["name"], int(m.staff["scout"]["exp"]), int(m.staff["scout"]["judg"])]) if m.staff.has("scout") else "regional network only (hire a scout in Staff)", ManagerCareer.fmt(m.academy_stipend())], 15, UiStyle.YELLOW)
	if msg != "":
		_label(v, msg, 17, UiStyle.GREEN if good else UiStyle.RED)
	var ac := _card(v, "YOUR ACADEMY", 1000, Color(m.team()["color"]))
	if m.academy.is_empty():
		_label(ac, "Empty. Sign a prospect below.", 15, UiStyle.DIM)
	for i in m.academy.size():
		var d: Dictionary = m.academy[i]
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		ac.add_child(h)
		var nm := _label(h, "%s  age %d" % [d["name"], int(d["age"])], 16)
		nm.custom_minimum_size = Vector2(230, 0)
		_label(h, "skill %d  potential %d  ego %d  teamwork %d" % [int(float(d["skill"]) * 100.0), int(float(d["pot"]) * 100.0), int(d["ego"]), int(d["team"])], 14, UiStyle.DIM)
		var idx := i
		for seat in 2:
			var s := seat
			var cur: Dictionary = m.team()["drivers"][seat]
			_btn(h, "To seat %d%s" % [seat + 1, (" (-%s)" % String(cur["name"]).get_slice(" ", 0)) if not cur.is_empty() else " (empty)"], func() -> void:
				m.promote_academy(idx, s)
				m.save()
				_show_mgr_academy("Promoted to the race seat.", true))
		_btn(h, "Release", func() -> void:
			m.release_academy(idx)
			m.save()
			_show_mgr_academy())
	var pr := _card(v, "PROSPECTS  (watched ones are scouted twice as fast and warm to you)", 1000)
	var sorted: Array = m.prospects.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var wa := m.watchlist.has(a["name"])
		var wb := m.watchlist.has(b["name"])
		if wa != wb:
			return wa
		return Academy.estimate(a).y > Academy.estimate(b).y)
	for p in sorted:
		var pd: Dictionary = p
		var watched := m.watchlist.has(pd["name"])
		var est := Academy.estimate(pd)
		var h2 := HBoxContainer.new()
		h2.add_theme_constant_override("separation", 10)
		pr.add_child(h2)
		var nm2 := _label(h2, ("* " if watched else "") + "%s  %d  %s" % [pd["name"], int(pd["age"]), pd["series"]], 15, UiStyle.YELLOW if watched else UiStyle.TEXT)
		nm2.custom_minimum_size = Vector2(235, 0)
		var sk := _label(h2, "skill %d" % int(float(pd["skill"]) * 100.0), 14, UiStyle.DIM)
		sk.custom_minimum_size = Vector2(70, 0)
		var pt := _label(h2, "potential %d-%d" % [int(est.x * 100.0), int(est.y * 100.0)], 14, UiStyle.GREEN if float(pd["scout"]) >= 70.0 else UiStyle.TEXT)
		pt.custom_minimum_size = Vector2(120, 0)
		h2.add_child(UiTheme.make_bar(float(pd["scout"]) / 100.0, UiStyle.BLUE, 70))
		var it := _label(h2, "scouted %d%%  interest %d  rivals %d" % [int(pd["scout"]), int(pd["interest"]), int(pd["rivals"])], 13, UiStyle.DIM)
		it.custom_minimum_size = Vector2(200, 0)
		var pname: String = pd["name"]
		_btn(h2, "Unwatch" if watched else "Watch", func() -> void:
			m.toggle_watch(pname)
			m.save()
			_show_mgr_academy())
		_btn(h2, "Offer  %d%%  $%s" % [int(m.academy_signing_chance(pd) * 100.0), ManagerCareer.fmt(m.academy_fee(pd))], func() -> void:
			var res := m.sign_prospect(pname)
			m.save()
			_show_mgr_academy(String(res["message"]), res["status"] == "signed"), 0, m.academy.size() >= m.academy_slots())
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	v.add_child(bar)
	_btn(bar, "Hire scouts (Staff)", _show_mgr_staff, 260)
	var back := _btn(bar, "Back", _show_mgr_hub, 200)
	_focus(back)



## Header ornaments: a slanted red tab in front of the title and a rule that fades out underneath it.
class _Slash extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(30, 46)

	func _draw() -> void:
		draw_colored_polygon(PackedVector2Array([Vector2(10, 4), Vector2(30, 4), Vector2(20, 44), Vector2(0, 44)]), UiStyle.ACCENT)
		draw_colored_polygon(PackedVector2Array([Vector2(1, 4), Vector2(7, 4), Vector2(-3, 44), Vector2(-9, 44)]), Color(1, 1, 1, 0.5))


class _Rule extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(0, 4)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _draw() -> void:
		draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, 2), Vector2(0, 2)]),
			PackedColorArray([UiStyle.ACCENT, Color(0.9, 0.12, 0.12, 0.0), Color(0.9, 0.12, 0.12, 0.0), UiStyle.ACCENT]))
