class_name Commentary
extends Control
## Text commentary down the left side: overtakes, pit stops, fastest laps, incidents, penalties, flags and the finish.
## It listens to the race's signals and watches the order, so it costs nothing when nothing happens.

const W := 300.0
const H := 128.0
const KEEP := 5
const SHOW_FOR := 14.0

var race: RaceManager
var lines: Array[Dictionary] = []        # {text, born, col}
var log_all: Array[String] = []          # everything said this race (season review, tests)

var _best := -1.0
var _clock := 0.0
var _rng := RandomNumberGenerator.new()
var _said_finish := false
var _said_last := false


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func connect_race(r: RaceManager) -> void:
	race = r
	_rng.seed = hash(str(Time.get_ticks_msec()))
	r.penalty_given.connect(func(e: RaceEntry, secs: float, _pts: int, reason: String) -> void:
		say("Penalty: %s gets %d seconds for %s." % [e.name, int(secs), reason.to_lower()], UiStyle.RED))
	r.car_failed.connect(func(e: RaceEntry, _kind: String, text: String) -> void:
		say("Trouble for %s! %s" % [e.name, text], UiStyle.RED))
	r.incident.connect(func(e: RaceEntry, text: String) -> void:
		say(text if text.contains(e.name) else "%s: %s" % [e.name, text], UiStyle.YELLOW))
	r.flag_changed.connect(func(kind: String, text: String) -> void:
		if kind != "green" and text != "":
			say(text, UiStyle.YELLOW))
	r.lap_done.connect(_on_lap)
	r.overtake.connect(_on_pass)


func _on_pass(e: RaceEntry, passed: RaceEntry) -> void:
	var aid := ""
	if e.drs_open or e.car.drs > 0.5:
		aid = " with DRS"
	elif e.p2p_t > 0.0:
		aid = " on push-to-pass"
	var text := _pick(["%s passes %s%s for P%d!", "%s gets by %s%s - P%d.", "Great move from %s on %s%s, up to P%d."]) % [e.name, passed.name, aid, e.position]
	say(text, UiStyle.GREEN if e.is_player else (UiStyle.RED if passed.is_player else UiStyle.TEXT))


func say(text: String, col := UiStyle.TEXT) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	lines.append({"text": text, "born": t, "col": col})
	queue_redraw()
	log_all.append(text)
	while lines.size() > KEEP:
		lines.pop_front()
	if race != null and race.verbose:
		print("[comm %.0fs] %s" % [race.race_time, text])


func _pick(options: Array) -> String:
	return String(options[_rng.randi() % options.size()])


func _on_lap(e: RaceEntry) -> void:
	if e.last_lap <= 0.0 or e.hidden:
		return
	if _best < 0.0 or e.last_lap < _best - 0.001:
		var first := _best < 0.0
		_best = e.last_lap
		if not first and race.race_time > 30.0:
			say("Fastest lap of the race for %s: %s." % [e.name, UiStyle.fmt_time(e.last_lap)], UiStyle.PURPLE)
	if e == race.order[0] and e.lap_count == race.laps - 1 and not _said_last:
		_said_last = true
		say("Last lap! %s leads%s." % [e.name, (" by %.1f seconds" % race.gap_between(e, race.order[1])) if race.order.size() > 1 else ""], UiStyle.YELLOW)


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not lines.is_empty() and now - float(lines[-1]["born"]) < SHOW_FOR + 0.5 and UiStyle.due(self, 20.0):
		queue_redraw()
	if race == null:
		return
	_clock += delta
	if _clock < 0.25:
		return
	_clock = 0.0
	if race.state == RaceManager.State.RACING and race.race_time < 0.6 and lines.is_empty():
		say("And they're away! %s leads into turn one." % race.order[0].name, UiStyle.GREEN)
	if not race.is_racing():
		return
	for e in race.entries:
		if e.pit_state == RaceEntry.Pit.SERVICE and not e.get_meta("comm_pit", false):
			e.set_meta("comm_pit", true)
			say("%s pits from P%d for %s tyres." % [e.name, e.position, TyreState.compound_name(e.next_compound).to_lower()], UiStyle.BLUE)
		elif e.pit_state == RaceEntry.Pit.NONE and e.get_meta("comm_pit", false):
			e.set_meta("comm_pit", false)
	if not _said_finish and not race.finish_order.is_empty():
		_said_finish = true
		var w := race.finish_order[0]
		say("Chequered flag! %s wins%s." % [w.name, " - and that's YOU!" if w.is_player else ""], UiStyle.YELLOW)


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.commentary", __t)


func _draw_body() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var shown: Array[Dictionary] = []
	for l in lines:
		if t - float(l["born"]) < SHOW_FOR:
			shown.append(l)
	if shown.is_empty():
		return
	var h := 22.0 + shown.size() * 20.0
	UiStyle.panel(self, Rect2(0, 0, W, h), Color(0.04, 0.05, 0.07, 0.72), 8)
	UiStyle.text(self, "COMMENTARY", Vector2(10, 15), 10, UiStyle.DIM)
	for i in shown.size():
		var l: Dictionary = shown[i]
		var a := clampf((SHOW_FOR - (t - float(l["born"]))) / 2.0, 0.0, 1.0)
		var c: Color = l["col"]
		c.a = a
		UiStyle.text(self, String(l["text"]), Vector2(10, 34 + i * 20), 12, c, HORIZONTAL_ALIGNMENT_LEFT, W - 16)
