class_name TpPanel
extends Control
## Team Principal pit wall, built for the mouse: every call is a button.
##  * one card per car: select it (camera and orders follow), BOX, the next set (S / M / H / W), pace (SAVE / STD / PUSH /
##    PLAN = follow the weekend targets), AUTO strategy (the plan's stops plus automatic weather calls) and APPEAL for a penalty
##  * team orders (hold / swap / protect / free) and the line call into the next corner for the selected car
##  * the radio queue: your drivers' requests and the engineer's "insist?" questions, each with ACCEPT / DECLINE
## Keyboard shortcuts still work (shown in the button tooltips). The panel only emits `command`; main.gd carries it out.

const W := 384.0
const H := 560.0
const PAD := 8.0

signal car_picked(entry: RaceEntry)
signal command(kind: String, entry: RaceEntry, arg: Variant)

var race: RaceManager
var engineer: RaceEngineer
var comms: PitWallComms
var weather: WeatherSystem

var _built := false
var _cars: Array[RaceEntry] = []
var _ui: Array[Dictionary] = []          # per car: widgets
var _vbox := VBoxContainer.new()
var _head: Label
var _wx: Label
var _orders_lbl: Label
var _req_box := VBoxContainer.new()
var _req_sig := ""
var _order_btns := {}
var _line_btns := {}

static var _styles := {}


func _init() -> void:
	custom_minimum_size = Vector2(W, 120)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func _sb(bg: Color, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var key := "%s|%s|%d" % [bg.to_html(), border.to_html(), bw]
	if not _styles.has(key):
		var b := StyleBoxFlat.new()
		b.bg_color = bg
		b.set_corner_radius_all(4)
		b.border_color = border
		b.set_border_width_all(bw)
		b.content_margin_left = 6
		b.content_margin_right = 6
		b.content_margin_top = 2
		b.content_margin_bottom = 2
		_styles[key] = b
	return _styles[key]


## A compact HUD button. `tip` names the keyboard shortcut.
func _button(parent: Control, text: String, cb: Callable, w := 0.0, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(w, 26)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_stylebox_override("normal", _sb(Color(0.13, 0.14, 0.19, 0.95), Color(0.28, 0.30, 0.38), 1))
	b.add_theme_stylebox_override("hover", _sb(Color(0.22, 0.13, 0.16, 0.98), UiStyle.ACCENT, 1))
	b.add_theme_stylebox_override("pressed", _sb(UiStyle.ACCENT, Color.WHITE, 1))
	b.add_theme_stylebox_override("disabled", _sb(Color(0.08, 0.08, 0.10, 0.85), Color(0.16, 0.17, 0.2), 1))
	b.add_theme_color_override("font_color", UiStyle.TEXT)
	b.add_theme_color_override("font_disabled_color", Color(0.38, 0.40, 0.46))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = tip
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


## Light a button up as the active choice (`col` = its colour) or put it back to normal.
static func _lit(b: Button, on: bool, col := UiStyle.BLUE) -> void:
	if on:
		b.add_theme_stylebox_override("normal", _sb(col.darkened(0.45), col, 2))
		b.add_theme_stylebox_override("hover", _sb(col.darkened(0.3), Color.WHITE, 2))
	else:
		b.add_theme_stylebox_override("normal", _sb(Color(0.13, 0.14, 0.19, 0.95), Color(0.28, 0.30, 0.38), 1))
		b.add_theme_stylebox_override("hover", _sb(Color(0.22, 0.13, 0.16, 0.98), UiStyle.ACCENT, 1))


func _lbl(parent: Control, text: String, size := 12, col := UiStyle.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_text = true
	parent.add_child(l)
	return l


func _hrow(parent: Control, sep := 4) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)
	return h


func _cmd(kind: String, e: RaceEntry = null, arg: Variant = null) -> void:
	command.emit(kind, e, arg)


func _build() -> void:
	_built = true
	_vbox.position = Vector2(PAD, PAD)
	_vbox.custom_minimum_size = Vector2(W - PAD * 2.0, 0)
	_vbox.size = Vector2(W - PAD * 2.0, 0)
	_vbox.clip_contents = false
	_vbox.add_theme_constant_override("separation", 4)
	_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_vbox)
	var top := _hrow(_vbox)
	_head = _lbl(top, "PIT WALL", 15, UiStyle.BLUE)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wx = _lbl(top, "", 11, UiStyle.YELLOW)
	_wx.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wx.custom_minimum_size = Vector2(250, 0)
	for e in race.entries:
		if e.tp_team:
			_cars.append(e)
	for e in _cars:
		_ui.append(_build_car(e))
	# Team orders and line calls (for the selected car).
	_orders_lbl = _lbl(_vbox, "ORDERS: free race", 11, UiStyle.DIM)
	var orow := _hrow(_vbox)
	for k in [["HOLD", "hold", "[O] both cars hold position"], ["SWAP", "swap", "[K] the car ahead lets its teammate through"],
			["PROTECT", "protect", "[J] the rear car covers the chasers"], ["FREE", "free", "[I] free race"]]:
		var kind: String = k[1]
		_order_btns[kind] = _button(orow, k[0], func() -> void: _cmd("order", race.player, kind), 84, k[2])
	_req_box.add_theme_constant_override("separation", 3)
	_req_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vbox.add_child(_req_box)
	var frow := _hrow(_vbox)
	_line_btns[1] = _button(frow, "INSIDE", func() -> void: _cmd("line", race.player, 1), 62, "[Z] inside line into the next corner (selected car)")
	_line_btns[-1] = _button(frow, "OUTSIDE", func() -> void: _cmd("line", race.player, -1), 70, "[B] outside line into the next corner (selected car)")
	_button(frow, "STRATEGY", func() -> void: _cmd("strategy"), 76, "[G] the engineer's strategy card")
	_button(frow, "CAMERA", func() -> void: _cmd("camera"), 66, "[C] change camera")
	_button(frow, "HELP", func() -> void: _cmd("help"), 46, "[H] controls")


func _build_car(e: RaceEntry) -> Dictionary:
	var u := {"e": e}
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", _sb(UiStyle.BG_ROW))
	_vbox.add_child(card)
	u["card"] = card
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	var r1 := _hrow(v)
	var chip := ColorRect.new()
	chip.color = e.car.body_color
	chip.custom_minimum_size = Vector2(5, 24)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r1.add_child(chip)
	u["sel"] = _button(r1, "", func() -> void: car_picked.emit(e), 200, "[X] take this car: the camera, pit calls and orders follow it")
	u["sel"].alignment = HORIZONTAL_ALIGNMENT_LEFT
	u["status"] = _lbl(r1, "", 11, UiStyle.DIM)
	u["status"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	u["status"].horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var r2 := _hrow(v)
	u["tyre"] = _lbl(r2, "", 12)
	u["tyre"].custom_minimum_size = Vector2(112, 0)
	u["tyres"] = []
	for c in TyreState.DATA.size():
		var cc: int = c
		var b := _button(r2, TyreState.compound_letter(c), func() -> void: _cmd("tyre", e, cc), 30, "[%d] next set: %s" % [c + 1, TyreState.compound_name(c)])
		b.add_theme_color_override("font_color", TyreState.compound_color(c))
		u["tyres"].append(b)
	u["box"] = _button(r2, "BOX", func() -> void: _cmd("box", e), 92, "[P] call / cancel the stop (no set picked = the right one for the conditions)")
	var r3 := _hrow(v)
	u["pace"] = []
	for i in 3:
		var pi: int = i
		u["pace"].append(_button(r3, ["SAVE", "STD", "PUSH"][i], func() -> void: _cmd("pace", e, pi), 44, ["[Down] conserve tyres and fuel", "standard pace", "[Up] push"][i]))
	u["plan"] = _button(r3, "TARGETS", func() -> void: _cmd("pace_auto", e), 62, "[Y] pace follows the weekend targets")
	u["auto"] = _button(r3, "AUTO", func() -> void: _cmd("auto", e), 140, "automatic strategy: the plan's stops, and boxing for wets / slicks when the weather turns")
	u["auto"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var r4 := _hrow(v)
	u["info"] = _lbl(r4, "", 11, UiStyle.DIM)
	u["info"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	u["appeal"] = _button(r4, "APPEAL", func() -> void: _cmd("appeal", e), 110, "ask the stewards to review the penalty (a lost appeal means a fine)")
	return u


func _process(_delta: float) -> void:
	if race == null:
		return
	if not _built:
		_build()
	if UiStyle.due(self, 10.0):      # _refresh rewrites every card's text and stylebox: a layout pass each call
		_refresh()
		queue_redraw()


func _refresh() -> void:
	var grid := race.state == RaceManager.State.GRID or race.state == RaceManager.State.COUNTDOWN
	if weather != null:
		var wtxt := "%s  grip %d%%" % [weather.weather_name().to_upper(), int(weather.grip * 100.0)]
		var ch := weather.next_change()
		if not ch.is_empty():
			var lap := clampi(int(ceil(float(ch["at"]) * race.laps)), 1, race.laps)
			var wetter: bool = float(WeatherSystem.PRESETS[int(ch["type"])]["wet"]) > weather.wetness
			wtxt += "   |   %s ~L%d" % ["RAIN" if wetter else "DRYING", lap]
		_wx.text = wtxt
	for u in _ui:
		var e: RaceEntry = u["e"]
		var sel := e == race.player
		(u["card"] as PanelContainer).add_theme_stylebox_override("panel", _sb(UiStyle.BG_PLAYER if sel else UiStyle.BG_ROW, UiStyle.ACCENT if sel else Color(0, 0, 0, 0), 1 if sel else 0))
		(u["sel"] as Button).text = "P%d  %s%s" % [e.position, String(e.name).to_upper(), "  <" if sel else ""]
		var st := "on track"
		var col := UiStyle.DIM
		match e.pit_state:
			RaceEntry.Pit.APPROACH: st = "PITTING"; col = UiStyle.YELLOW
			RaceEntry.Pit.IN_LANE: st = "PIT LANE"; col = UiStyle.YELLOW
			RaceEntry.Pit.SERVICE: st = "STOP %.1f" % maxf(e.pit_timer, 0.0); col = UiStyle.GREEN
			RaceEntry.Pit.EXITING: st = "LEAVING PIT"; col = UiStyle.YELLOW
		if grid:
			st = "ON THE GRID"
		if e.finished:
			st = "FINISHED"; col = UiStyle.GREEN
		if e.retired:
			st = "OUT: %s" % String(e.failure).to_upper(); col = UiStyle.RED
		elif e.damage > 0.01:
			st += "  DMG %d%%" % int(e.damage * 100.0); col = UiStyle.RED
		(u["status"] as Label).text = st
		(u["status"] as Label).add_theme_color_override("font_color", col)
		var t := e.tyres
		(u["tyre"] as Label).text = "%s  %d%% worn  x%d" % [TyreState.compound_name(t.compound).to_upper(), int(t.wear * 100.0), e.pit_stops]
		(u["tyre"] as Label).add_theme_color_override("font_color", UiStyle.wear_color(t.wear))
		var shown := t.compound if grid else e.next_compound
		for c in (u["tyres"] as Array).size():
			_lit(u["tyres"][c], c == shown, TyreState.compound_color(c))
			(u["tyres"][c] as Button).disabled = e.retired or e.finished or e.pit_state == RaceEntry.Pit.SERVICE
		var bx: Button = u["box"]
		bx.disabled = e.retired or e.finished or grid or e.pit_state != RaceEntry.Pit.NONE
		bx.text = "BOX CALLED" if e.pit_request else "BOX"
		_lit(bx, e.pit_request, UiStyle.PURPLE)
		var pace_i := 1
		if e.ai != null:
			pace_i = 0 if e.ai.pace < 0.98 else (2 if e.ai.pace > 1.02 else 1)
		var targets := not e.plan_goal.is_empty() and bool(e.plan_goal.get("auto", false))
		for i in 3:
			_lit(u["pace"][i], i == pace_i and not targets, [UiStyle.BLUE, UiStyle.TEXT, UiStyle.RED][i])
			(u["pace"][i] as Button).disabled = e.retired or e.finished
		(u["plan"] as Button).visible = not e.plan_goal.is_empty()
		_lit(u["plan"], targets, UiStyle.GREEN)
		var au: Button = u["auto"]
		au.disabled = e.tp_plan.is_empty() or e.retired or e.finished
		au.text = ("AUTO STRATEGY ON" if e.tp_auto else "AUTO STRATEGY OFF") if not e.tp_plan.is_empty() else "NO PLAN"
		_lit(au, e.tp_auto, UiStyle.GREEN)
		var info := ""
		if not e.tp_plan.is_empty():
			info = "Plan " + StrategyAdvisor.plan_text(e.tp_plan) if grid else _next_stop_text(e)
		if not e.plan_goal.is_empty() and not grid:
			info = String(e.plan_goal.get("status", "")) + ("   " + info if info != "" else "")
		var ap: Button = u["appeal"]
		var ai := race.appealable(e)
		ap.visible = ai >= 0 or race.pending_appeal(e)
		if race.pending_appeal(e):
			ap.text = "STEWARDS..."
			ap.disabled = true
			info = "Appeal under review"
		elif ai >= 0:
			var pen: Dictionary = e.penalties[ai]
			ap.text = "APPEAL %d%%" % int(race.appeal_chance(e, ai) * 100.0)
			ap.disabled = e.retired
			info = "+%ds: %s" % [int(pen["secs"]), String(pen["reason"])]
			_lit(ap, true, UiStyle.YELLOW)
		(u["info"] as Label).text = info
		(u["info"] as Label).add_theme_color_override("font_color", UiStyle.YELLOW if ai >= 0 else (UiStyle.GREEN if bool(e.plan_goal.get("ok", true)) else UiStyle.YELLOW))
	_refresh_orders()
	_refresh_requests()


func _next_stop_text(e: RaceEntry) -> String:
	if not e.tp_auto:
		return "Manual strategy: you call the stops"
	for st in e.tp_plan.get("stops", []):
		if String(st.get("why", "tyres")) == "tyres" and int(st["lap"]) >= maxi(e.lap_count, 0) + 1 - (1 if e.pit_request else 0):
			return "Next stop: lap %d for %s" % [int(st["lap"]), TyreState.compound_name(int(st["tyre"]))]
	return "No more planned stops (weather calls on)"


func _refresh_orders() -> void:
	var sel := race.player
	var mate := race.teammate_of(sel)
	var txt := "ORDERS: free race"
	var on := "free"
	if sel.hold_order:
		txt = "ORDERS: HOLD POSITION"
		on = "hold"
	for e in _cars:
		if e.let_by != null:
			txt = "ORDERS: %s LETS %s THROUGH" % [String(e.name).get_slice(" ", 0).to_upper(), String(e.let_by.name).get_slice(" ", 0).to_upper()]
			on = "swap"
		if e.protect:
			txt = "ORDERS: %s PROTECTS THE CAR AHEAD" % String(e.name).get_slice(" ", 0).to_upper()
			on = "protect"
	if sel.ai != null and not sel.ai.line_call.is_empty():
		txt += "   |   %s LINE INTO T%d" % ["INSIDE" if int(sel.ai.line_call["side"]) > 0 else "OUTSIDE", int(sel.ai.line_call["corner"])]
	_orders_lbl.text = txt + "   (for %s)" % String(sel.name).get_slice(" ", 0)
	var can := mate != null and not mate.retired and not sel.retired and race.is_racing()
	for k: String in _order_btns:
		var b: Button = _order_btns[k]
		b.disabled = not can
		_lit(b, k == on, UiStyle.YELLOW)
	for s: int in _line_btns:
		var b: Button = _line_btns[s]
		b.disabled = sel.retired or not race.is_racing()
		_lit(b, sel.ai != null and not sel.ai.line_call.is_empty() and int(sel.ai.line_call["side"]) == s, UiStyle.BLUE)


## The request queue (rebuilt only when it changes): who asks, what, and ACCEPT / DECLINE with a countdown.
func _refresh_requests() -> void:
	if comms == null:
		return
	var reqs := comms.pending()
	var sig := ",".join(reqs.map(func(r: Dictionary) -> String: return str(r["id"])))
	if sig != _req_sig:
		_req_sig = sig
		for c in _req_box.get_children():
			c.queue_free()
		for i in mini(reqs.size(), 3):
			var r: Dictionary = reqs[i]
			var id := int(r["id"])
			var pc := PanelContainer.new()
			pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var col := UiStyle.YELLOW if r["from"] == "driver" else UiStyle.BLUE
			pc.add_theme_stylebox_override("panel", _sb(Color(0.12, 0.09, 0.03, 0.95) if r["from"] == "driver" else Color(0.04, 0.08, 0.14, 0.95), col, 1))
			_req_box.add_child(pc)
			var v := VBoxContainer.new()
			v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_theme_constant_override("separation", 2)
			pc.add_child(v)
			var who := String((r["e"] as RaceEntry).name).to_upper() if r["from"] == "driver" else "ENGINEER"
			var l := _lbl(v, "%s%s:  %s" % [who, "  [Q]/[F]" if i == 0 else "", r["text"]], 12, Color.WHITE)
			l.clip_text = false
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(W - PAD * 2.0 - 16.0, 0)
			var h := _hrow(v)
			var a := _button(h, String(r["accept"]), func() -> void: _cmd("answer", null, [id, true]), 92, "[Q] accept the oldest request")
			_lit(a, true, UiStyle.GREEN)
			_button(h, String(r["decline"]), func() -> void: _cmd("answer", null, [id, false]), 92, "[F] decline the oldest request")
			var bar := ProgressBar.new()
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(110, 6)
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.max_value = PitWallComms.TTL
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar.add_theme_stylebox_override("background", _sb(Color(0.2, 0.2, 0.22)))
			bar.add_theme_stylebox_override("fill", _sb(col))
			bar.set_meta("born", float(r["born"]))
			h.add_child(bar)
	for pc in _req_box.get_children():
		var bars := pc.find_children("*", "ProgressBar", true, false)
		for b in bars:
			(b as ProgressBar).value = maxf(PitWallComms.TTL - (race.race_time - float(b.get_meta("born"))), 0.0)


func _draw() -> void:
	if _built:
		var h := _vbox.get_combined_minimum_size().y + PAD * 2.0
		UiStyle.panel(self, Rect2(0, 0, W, h), UiStyle.BG, 10, UiStyle.BLUE, 1)
