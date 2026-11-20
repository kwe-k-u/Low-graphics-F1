class_name RaceEngineer
extends Node
## The voice on the radio: watches the player's race and posts calls (lap summaries, tyre warnings,
## weather, gaps, pit instructions) and builds the strategy report on request ([G]).
## Text only for now; `radio` is emitted so the audio layer can play the radio squelch.

signal radio(text: String, urgency: int)   # urgency: 0 info, 1 important, 2 urgent

const MAX_MESSAGES := 6
const NOTE_FOR := 9.0
const WEAR_CALLS: Array[float] = [0.5, 0.7, 0.85]

var race: RaceManager
var track: Track
var weather: WeatherSystem

var messages: Array[Dictionary] = []    # {text, born, urgency}
var plan := {}                          # {next, pit_lap, note, stops}
var card_until := 0.0                   # strategy card visible until this time (s)

var auto_call := true                   # the principal calls the stop (off in Team Principal mode: that is you)
var tele: Telemetry
var principal := {}                     # staff member calling the strategy
var strategy := {}                      # the driver's pre-race plan if the team accepted it: {pit_lap}
var tp_orders := 0                      # pit calls the principal made
var tp_followed := 0                    # ...that the driver actually followed
var tp_refused := 0                     # ...that the driver turned down or broke (hurts the relationship with the principal)
var career_orders := false              # the principal gives instructions during the race (driver career)
var rapport := 55.0                     # relationship with the principal (shapes his tone)
var order: Dictionary = {}              # instruction waiting for an answer: {kind, text, born, deadline, mate}
var plan_total := 0                     # items of the agreed plan that were judged (pace calls, early running, finish target)
var plan_met := 0
var _accepted: Dictionary = {}          # instruction the driver agreed to, being verified
var _orders_issued := 0
var _last_order := -99.0
var _plan_hold_ok := 0
var _plan_hold_n := 0
var _pace_ok := 0
var _pace_n := 0
var _tp_pending := false
var _radar_said := {}
var strat_n := 0                         # team-strategy items judged this race (start tyre, each planned stop, pace calls...)
var strat_ok := 0                        # ...that the driver kept to
var strat_log: Array[String] = []        # one line per judged item, for the race report
var _stops_judged := {}                  # planned stop index -> true once judged
var _start_judged := false
var _last_check_lap := -9
var appeals_won := 0
var appeals_lost := 0
var _tp_stint_called := false
var _tp_offset := 0
var _tp_rng := RandomNumberGenerator.new()
var _tip_given := false

var _prev_state := -1
var _prev_lap := -1
var _prev_wet := 0.0
var _prev_set: TyreState
var _set_start_time := 0.0
var _wear_called := {}
var _prev_pit_state := 0
var _prev_pit_request := false
var _gap_clock := 0.0
var _cooldown := {}                     # key -> next allowed time (s)
var _service_start := 0.0
var _offtrack := 0.0
var _best_overall := -1.0

# Short driving notes shown on the track map header: {text, born, kind (0 good, 1 tip, 2 warning)}
var notes: Array[Dictionary] = []
var _in_corner := false
var _nc_num := -1
var _nc_min := 999.0
var _nc_off := 0.0
var _nc_slide := 0.0
var _note_clock := 0.0


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## A short pointer for the driver (kept to a few words so it can be read at speed).
func note(text: String, kind := 1) -> void:
	var t := _now()
	if not notes.is_empty() and t - float(notes[notes.size() - 1]["born"]) < 3.0 and kind < 2:
		return
	notes.append({"text": text, "born": t, "kind": kind})
	while notes.size() > 8:
		notes.pop_front()


## The principal gives an instruction mid-race. It counts as accepted unless the driver refuses ([U] or the REFUSE button)
## before the countdown runs out; [Y] / COPY accepts at once. Accepted instructions are checked afterwards.
func _maybe_order(p: RaceEntry) -> void:
	if not career_orders or race.state != RaceManager.State.RACING or p.finished or p.pit_state != RaceEntry.Pit.NONE:
		return
	var t := _now()
	if not order.is_empty():
		if t > float(order["deadline"]):
			reply_order(true, true)
		return
	if not _accepted.is_empty() or t - _last_order < 35.0 or _orders_issued >= 4:
		return
	var lap_now := maxi(p.lap_count, 0) + 1
	if lap_now < 2 or lap_now > race.laps - 1:
		return
	var mate := race.teammate_of(p)
	var kind := ""
	var text := ""
	if mate != null and not mate.retired and not mate.finished and mate.position == p.position + 1 and race.gap_between(p, mate) < 1.8 and randf() < 0.5:
		kind = "swap"
		text = "%s is quicker on strategy. Let them through." % mate.name
	elif p.tyres.wear > 0.5 and race.laps - lap_now >= 3 and randf() < 0.5:
		kind = "save"
		text = "Look after the tyres. Ease off for two laps."
	elif p.position > 1:
		var ahead := _car_at(p.position - 1)
		if ahead != null and race.gap_between(ahead, p) < 3.5 and randf() < 0.4:
			kind = "push"
			text = "We can catch %s. Push for two laps." % ahead.name
	if kind == "":
		return
	_last_order = t
	_orders_issued += 1
	tp_orders += 1
	order = {"kind": kind, "text": text, "born": t, "deadline": t + 10.0, "mate": mate.name if mate != null else ""}
	say("%s: %s  (accepted unless you refuse: [U])" % [principal.get("name", "Principal"), text], 2)


func reply_order(accept: bool, silent := false) -> void:
	if order.is_empty():
		return
	var o := order
	order = {}
	var who: String = principal.get("name", "Principal")
	if accept:
		o["laps"] = 0
		o["start_lap"] = race.player.lap_count
		o["at"] = _now()
		_accepted = o
		say("%s: %s %s" % [who, "Copy, we go with that." if silent else "Good.", "Let me know when they are through." if o["kind"] == "swap" else "Two laps."], 0)
	else:
		tp_refused += 1
		if rapport >= 60.0:
			say("%s: Understood. Your call - you've earned the benefit of the doubt." % who, 1)
		elif rapport >= 35.0:
			say("%s: Fine. But I expect better next time." % who, 1)
		else:
			say("%s: Again? We'll talk after the race." % who, 2)


## Checks an agreed instruction: a swap needs the teammate ahead within 40 s; pace calls are judged on the lap times.
func _verify_order(p: RaceEntry) -> void:
	if _accepted.is_empty():
		return
	var o := _accepted
	var who: String = principal.get("name", "Principal")
	if o["kind"] == "swap":
		var mate := race.teammate_of(p)
		if mate != null and mate.position < p.position:
			tp_followed += 1
			say("%s: Thanks for that." % who, 1)
			_accepted = {}
		elif _now() - float(o["at"]) > 40.0:
			tp_refused += 1
			say("%s: You said you would let them by!" % who, 2)
			_accepted = {}
		return
	var done := p.lap_count - int(o["start_lap"])
	if done > int(o["laps"]):
		o["laps"] = done
		var best := p.best_lap if p.best_lap > 0.0 else p.last_lap
		var ok := p.last_lap <= best * 1.006 if o["kind"] == "push" else p.last_lap >= best * 1.004
		o["ok"] = int(o.get("ok", 0)) + (1 if ok else 0)
	if int(o["laps"]) >= 2:
		if int(o.get("ok", 0)) >= 1:
			tp_followed += 1
			say("%s: That's what I wanted." % who, 1)
		else:
			tp_refused += 1
			say("%s: That wasn't what I asked for." % who, 1)
		_accepted = {}


# ----------------------------------------------------------------- live set-up calls
# Every couple of laps the engineer looks at the latest telemetry. A change the driver can make from the cockpit (brake
# balance, diff, brake pressure) is offered at once - [N] makes it; anything else (wings, bars) is done at the next stop.

const SETUP_CALL_EVERY := 25.0         # seconds of telemetry between two looks
const SETUP_OFFER_FOR := 20.0
const MAX_SETUP_CALLS := 3

var setup_offer := {}                  # {text, key, steps, cockpit, born}
var pit_setup: Array = []              # accepted changes for the next stop: {key, steps}
var setup_calls := 0
var setup_applied := 0
var _tele_snap := {}
var _tele_snap_t := 0.0
var _setup_keys := {}                  # setting -> calls made about it this race


func _live_setup_call(p: RaceEntry) -> void:
	if tele == null or p.tp_team or p.finished or race.state != RaceManager.State.RACING:
		return                                       # (pit-wall cars are the principal's, not a driver's, to set up)
	if not setup_offer.is_empty() and _now() - float(setup_offer["born"]) > SETUP_OFFER_FOR:
		setup_offer = {}
	var secs := tele.time - _tele_snap_t             # the first window starts at the green flag (empty snapshot = zeros)
	if secs < SETUP_CALL_EVERY or not setup_offer.is_empty() or setup_calls >= MAX_SETUP_CALLS or race.laps - p.lap_count < 1:
		return
	var win := {}
	for k in tele.s:
		win[k] = float(tele.s[k]) - float(_tele_snap.get(k, 0.0))
	_tele_snap = tele.s.duplicate()
	_tele_snap_t = tele.time
	var item := Advice.live_call(win, secs, Game.staff_for("engineer"), Game.setup, int(tele.time * 10.0) + setup_calls)
	if item.is_empty() or int(_setup_keys.get(item["key"], 0)) >= 1:
		return                                       # one call per setting: after that the problem is the driving, not the car
	_setup_keys[item["key"]] = int(_setup_keys.get(item["key"], 0)) + 1
	setup_calls += 1
	item["born"] = _now()
	setup_offer = item
	say("Engineer: %s  [N] %s" % [item["text"], "to change it now." if item["cockpit"] else "and we do it at the next stop."], 1)


## The driver says yes to the engineer's set-up call ([N]).
func accept_setup_offer() -> bool:
	if setup_offer.is_empty():
		return false
	var o := setup_offer
	setup_offer = {}
	if bool(o["cockpit"]):
		Game.setup.adjust(String(o["key"]), int(o["steps"]))
		race.player.car.apply_setup(Game.setup)
		setup_applied += 1
		var p := Game.setup.param(String(o["key"]))
		say("Engineer: changed. %s is now %s." % [p.get("label", o["key"]), Game.setup.format(String(o["key"]))], 0)
	else:
		pit_setup.append({"key": o["key"], "steps": o["steps"]})
		say("Engineer: copy, we'll make that change at your next stop.", 0)
	return true


func _apply_pit_setup() -> void:
	if pit_setup.is_empty():
		return
	var names: Array[String] = []
	for ch in pit_setup:
		Game.setup.adjust(String(ch["key"]), int(ch["steps"]))
		names.append(String(Game.setup.param(String(ch["key"])).get("label", ch["key"])).to_lower())
	race.player.car.apply_setup(Game.setup)
	setup_applied += pit_setup.size()
	pit_setup.clear()
	say("Engineer: set-up change done in the stop (%s)." % ", ".join(names), 0)


func current_note() -> Dictionary:
	if notes.is_empty():
		return {}
	var n: Dictionary = notes[notes.size() - 1]
	return n if _now() - float(n["born"]) < NOTE_FOR else {}


func say(text: String, urgency := 0) -> void:
	messages.append({"text": text, "born": _now(), "urgency": urgency})
	while messages.size() > MAX_MESSAGES:
		messages.pop_front()
	radio.emit(text, urgency)


func _ready() -> void:
	set_physics_process(false)


func _on_penalty(e: RaceEntry, secs: float, points: int, reason: String) -> void:
	if not (e.is_player or e.tp_team):
		return
	var pts := (" and %d licence point%s" % [points, "" if points == 1 else "s"]) if points > 0 else ""
	say("Stewards: %d second time penalty%s for %s. Keep it clean." % [int(secs), pts, reason], 2)
	var i := race.appealable(e)
	if e.is_player and not e.tp_team and i >= 0:
		say("We can appeal that: about %d%% chance. Press F or click APPEAL." % int(race.appeal_chance(e, i) * 100.0), 1)


func _on_appeal(e: RaceEntry, text: String, kind: int) -> void:
	if e.is_player and not e.tp_team:
		say(text, [0, 1, 2][kind])
		if kind == 1:
			appeals_won += 1
		elif kind == 2:
			appeals_lost += 1


## The driver asks the stewards to look again at the last penalty that can still be appealed.
func request_appeal() -> void:
	var p := race.player
	var i := race.appealable(p)
	if i < 0:
		say("There's nothing we can appeal right now." if not race.pending_appeal(p) else "The stewards are still looking at it.", 0)
		return
	race.appeal(p, i)


func _on_failed(e: RaceEntry, _kind: String, text: String) -> void:
	if e.tp_team or e.is_player:
		say("%s." % text, 2)


func _on_damaged(e: RaceEntry, part: String, level: float, _text: String) -> void:
	if not (e.tp_team or e.is_player):
		return
	if not _can("dmg_%s_%s" % [e.name, part], 6.0):
		return
	var who := "" if e.is_player and not e.tp_team else "%s: " % e.name
	var sev := "minor" if level < 0.25 else ("moderate" if level < 0.55 else "heavy")
	var pct := int(level * 100.0)
	var urgent := 2 if (level >= 0.55 or part == "tyre") else 1
	match part:
		"front_wing":
			say("%sFront wing damage, %s (%d%%). Less front grip, expect understeer. Box for a new nose." % [who, sev, pct], urgent)
		"rear_wing":
			say("%sRear wing damage, %s (%d%%). The rear will feel loose and we lose downforce. Box when you can." % [who, sev, pct], urgent)
		"floor":
			say("%sFloor damage, %s (%d%%). We're losing downforce everywhere." % [who, sev, pct], urgent)
		"suspension":
			say("%sSuspension damage, %s (%d%%). The car will pull to one side, take care in the corners." % [who, sev, pct], urgent)
		"tyre":
			say("%sPuncture! Box now for new tyres." % who, 2)
	if e.is_player:
		note("%s damaged. Box." % String(RaceManager.PART_NAMES.get(part, part)).capitalize(), 2)


func _on_flag(kind: String, text: String) -> void:
	match kind:
		"YELLOW":
			say("%s Be careful through that sector." % text, 1)
		"SC":
			say("Safety car, safety car! %s Hold the delta and no overtaking. The pit lane is open." % text, 2)
		"SC_IN":
			say("Safety car in this lap. Stay close, prepare to go green.", 1)
		"GREEN":
			say("Green flag, green flag! Go go go!", 1)


func _on_incident(e: RaceEntry, text: String) -> void:
	if e.tp_team or race.player_in_front_of(e):
		say(text, 0)


func _on_order(e: RaceEntry, text: String, obeyed: bool) -> void:
	if e.tp_team:
		say(text, 1 if obeyed else 2)


func _on_clash(a: RaceEntry, _b: RaceEntry, text: String) -> void:
	if a.tp_team:
		say("%s! Sort it out - this is costing us." % text, 2)


func _on_warning(e: RaceEntry, text: String) -> void:
	if e.is_player:
		say("%s. Another and it's a five second penalty." % text, 1)


func start() -> void:
	set_physics_process(true)
	_tp_rng.seed = hash(String(principal.get("name", "tp"))) + int(Time.get_ticks_msec() / 1000)
	_roll_tp_offset()
	if not race.penalty_given.is_connected(_on_penalty):
		race.penalty_given.connect(_on_penalty)
		race.steward_warning.connect(_on_warning)
		race.team_clash.connect(_on_clash)
		race.car_failed.connect(_on_failed)
		race.car_damaged.connect(_on_damaged)
		race.order_result.connect(_on_order)
		race.flag_changed.connect(_on_flag)
		race.incident.connect(_on_incident)
		race.appeal_result.connect(_on_appeal)
	_prev_wet = weather.wetness
	_recompute_plan()


## A weaker principal misjudges the stop window by a lap or two (judgment 100 = never off).
func _roll_tp_offset() -> void:
	var judg := float(principal.get("judg", 50))
	_tp_offset = int(round(_tp_rng.randfn(0.0, (1.0 - judg / 100.0) * 2.2)))


## The principal calls the stop when the planned lap arrives; the driver can still cancel it with [P].
func _watch_tp_call(p: RaceEntry) -> void:
	if not auto_call or race.state != RaceManager.State.RACING or p.finished or p.pit_state != RaceEntry.Pit.NONE or p.pit_request or _tp_stint_called:
		return
	var pit_lap: int = int(plan.get("pit_lap", -1))
	var lap_now := maxi(p.lap_count, 0) + 1
	if pit_lap > 0 and lap_now >= pit_lap and lap_now < race.laps + 1:
		_tp_stint_called = true
		_tp_pending = true
		tp_orders += 1
		race.request_pit(p, int(plan.get("next", p.next_compound)))
		say("%s: Box this lap for %s tyres. That's the call." % [principal.get("name", "Principal"), TyreState.compound_name(p.next_compound)], 2)


func _can(key: String, gap: float) -> bool:
	var t := _now()
	if _cooldown.get(key, 0.0) > t:
		return false
	_cooldown[key] = t + gap
	return true


func _physics_process(delta: float) -> void:
	var __t := Perf.t()
	_physics_tick(delta)
	Perf.add("race_engineer", __t)


func _physics_tick(delta: float) -> void:
	var p := race.player
	_watch_state(p)
	_watch_laps(p)
	_watch_tyres(p)
	_watch_weather(p)
	_watch_radar()
	_watch_pit(p)
	_gap_clock += delta
	if _gap_clock >= 0.5:
		_gap_clock = 0.0
		_watch_gaps(p)
		_watch_temps(p)
		_watch_tp_call(p)
		_maybe_order(p)
		_verify_order(p)
	_watch_track_limits(p, delta)
	_watch_driving(p, delta)


# ----------------------------------------------------------------- watchers

## Corner-by-corner feedback for the driver: where they were too fast, too slow or sliding, plus slipstream and blue-flag calls.
func _watch_driving(p: RaceEntry, delta: float) -> void:
	if race.state != RaceManager.State.RACING or p.finished or p.in_pit_sequence() or not p.manual or track.corners.is_empty():
		return
	var car := p.car
	var speed := absf(car.forward_speed)
	var nc := track.next_corner(p.last_idx)
	var inside: bool = bool(nc["inside"])
	var num := int(nc["corner"]["number"])
	if inside:
		if not _in_corner or _nc_num != num:
			_in_corner = true
			_nc_num = num
			_nc_min = 999.0
			_nc_off = 0.0
			_nc_slide = 0.0
		_nc_min = minf(_nc_min, speed)
		if track.lateral_distance(car.global_position, p.last_idx) > Track.WIDTH * 0.5 + 0.5:
			_nc_off += delta
		if car.slip > 1.6 and speed > 25.0:
			_nc_slide += delta
	elif _in_corner:
		_in_corner = false
		var adv := 0.0
		for ci in track.corners.size():
			if int(track.corners[ci]["number"]) == _nc_num:
				adv = tele.advised_min(ci) if tele != null else 0.0
		if _nc_off > 0.5:
			note("T%d: too fast. Brake earlier." % _nc_num, 2)
		elif _nc_slide > 0.6:
			note("T%d: sliding. Smooth inputs." % _nc_num, 1)
		elif adv > 0.0 and _nc_min < adv * 0.82:
			note("T%d: too slow. Brake later." % _nc_num, 1)
		elif adv > 0.0 and _nc_min >= adv * 0.95 and randf() < 0.35:
			note("T%d: good." % _nc_num, 0)
	_note_clock += delta
	if _note_clock < 0.5:
		return
	_note_clock = 0.0
	var yf := race.yellow_ahead(p.last_idx)
	if not yf.is_empty() and _can("yellow_note", 12.0):
		note("Yellow flag. No overtaking." if yf["inside"] else "Yellow flag ahead. Lift.", 2)
	if race.sc_state == 1 and _can("sc_note", 15.0):
		note("Safety car. Hold %d km/h." % int(RaceManager.SC_SPEED * 3.6), 1)
	if not inside and p.tow_target != null and p.tow < 0.2 and p.tow_dist < 75.0 and speed > 55.0 and _can("tow_note", 25.0):
		note("Tuck in behind %s. Slipstream." % UiStyle.code_for(p.tow_target.name), 1)
	var n := track.samples.size()
	for o in race.entries:
		if o != p and not o.hidden and not o.finished and not o.in_pit_sequence() and o.total - p.total >= n - 150:
			var rel := p.car.to_local(o.car.global_position)
			if rel.z < 0.0 and rel.z > -60.0 and _can("blue_" + o.name, 18.0):
				note("Blue flag. Let %s by." % UiStyle.code_for(o.name), 2)
				break

func _watch_state(p: RaceEntry) -> void:
	if race.state == _prev_state:
		return
	_prev_state = race.state
	match race.state:
		RaceManager.State.GRID:
			_recompute_plan()
			say("Radio check. You're P%d on %s tyres. %s" % [p.position, TyreState.compound_name(p.tyres.compound), _plan_sentence()], 0)
		RaceManager.State.COUNTDOWN:
			say("Lights are coming. Clean start, watch the car ahead.", 0)
		RaceManager.State.RACING:
			say("Lights out and away we go!", 1)
		RaceManager.State.FINISHED:
			finish_plan(p)
			_strategy_summary(p)
			var pen := " Time penalties total +%ds." % int(p.penalty) if p.penalty > 0.0 else ""
			say("Chequered flag! You finish P%d.%s" % [p.position, pen], 1)


func _watch_laps(p: RaceEntry) -> void:
	if p.lap_count == _prev_lap:
		return
	var lap := p.lap_count
	_prev_lap = lap
	if lap < 1 or race.state != RaceManager.State.RACING:
		return
	_recompute_plan()
	var best_all := _best_overall_lap()
	var tag := ""
	if p.last_lap > 0.0 and absf(p.last_lap - best_all) < 0.001:
		tag = " That's the fastest lap of the race!"
	elif p.last_lap > 0.0 and absf(p.last_lap - p.best_lap) < 0.001:
		tag = " Personal best."
	var gaps := _neighbour_gaps(p)
	say("Lap %d done: %s.%s You're P%d. %s" % [lap, Hud.fmt_time(p.last_lap), tag, p.position, gaps], 0)
	_plan_calls(p, lap)
	_strategy_check(p, lap)
	_live_setup_call(p)
	if lap == race.laps - 1:
		say("Final lap. Bring it home.", 1)
	elif lap == int(ceil(race.laps / 2.0)) and not p.mandatory_done() and not p.pit_request and weather.wetness < 0.3:
		say("Reminder: you must use a second compound or take +%ds. %s" % [int(RaceManager.MANDATORY_PENALTY), _plan_sentence()], 1)


## The agreed plan from the strategy meeting: pace calls, the early-running position and the finish target.
func _plan_calls(p: RaceEntry, lap: int) -> void:
	if not strategy.get("accepted", false):
		return
	var nxt := lap + 1
	var who: String = principal.get("name", "Principal")
	for pc in strategy.get("pace", []):
		if nxt == int(pc["from"]):
			say("%s: %s from now until lap %d, as agreed." % [who, "Push" if pc["mode"] == "push" else "Save the tyres", int(pc["to"])], 1)
		elif nxt == int(pc["to"]) + 1:
			say("%s: Back to a normal pace." % who, 0)
		if lap >= int(pc["from"]) and lap <= int(pc["to"]):
			var best := p.best_lap if p.best_lap > 0.0 else p.last_lap
			var ok := p.last_lap <= best * 1.006 if pc["mode"] == "push" else p.last_lap >= best * 1.004
			_pace_n += 1
			_pace_ok += 1 if ok else 0
	var p1_pos := int(strategy.get("p1_pos", 0))
	var p1_to := int(strategy.get("p1_to", 0))
	var target := int(strategy.get("target", 0))
	if p1_pos > 0 and lap <= p1_to:
		_plan_hold_n += 1
		_plan_hold_ok += 1 if p.position <= p1_pos else 0
		if nxt <= p1_to and lap % 2 == 0:
			say("Plan: hold P%d until lap %d. You are P%d." % [p1_pos, p1_to, p.position], 0)
	elif target > 0 and (lap % 3 == 0 or nxt == race.laps):
		say("Plan: finish P%d. You are P%d." % [target, p.position], 0)


## The team strategy the driver is expected to follow: the agreed plan from the strategy meeting (fixed stops), or the
## team's own (the start tyre and the stop the principal reads from the tyre wear, which moves as the race goes).
## Weather changes excuse every stop and tyre call after them.
func agreed_stops() -> Array:
	return strategy["stops"] if strategy.get("accepted", false) and strategy.has("stops") else []


func _judging() -> bool:
	return career_orders or not strategy.is_empty()


func _weather_excuse() -> bool:
	return weather.wetness >= 0.3 or race.player.tyres.compound == TyreState.Compound.WET


func _judge(ok: bool, line: String) -> void:
	strat_n += 1
	strat_ok += 1 if ok else 0
	strat_log.append(("kept: " if ok else "missed: ") + line)


## A stop the driver makes: was it the planned one (lap within one either way, the planned tyre)?
func _judge_stop(p: RaceEntry) -> void:
	if not _judging() or _weather_excuse():
		return
	var k := p.pit_stops                         # stop number k (0-based): pit_stops counts the finished ones
	var lap_now := maxi(p.lap_count, 0) + 1
	var stops := agreed_stops()
	if not strategy.get("accepted", false):      # the team's own plan
		var pl := int(plan.get("pit_lap", -1))
		if pl <= 0:
			_judge(false, "an unplanned stop on lap %d" % lap_now)
			say("The team didn't want that stop. Noted.", 1)
		else:
			var ok := absi(lap_now - pl) <= 1
			_judge(ok, "the team's stop (lap %d, made lap %d)" % [pl, lap_now])
			say("Stop on the team's plan. Good." if ok else "We wanted you in on lap %d. Noted." % pl, 0 if ok else 1)
		return
	if k >= stops.size():
		_judge(false, "an extra stop on lap %d" % lap_now)
		say("That stop wasn't in the plan. We'll make it work.", 1)
		return
	var st: Dictionary = stops[k]
	_stops_judged[k] = true
	var lap_ok := absi(lap_now - int(st["lap"])) <= 1
	var tyre_ok := p.next_compound == int(st["tyre"])
	_judge(lap_ok and tyre_ok, "stop %d (planned lap %d on %s, made lap %d on %s)" % [k + 1, int(st["lap"]), TyreState.compound_name(int(st["tyre"])),
		lap_now, TyreState.compound_name(p.next_compound)])
	if lap_ok and tyre_ok:
		say("Stop %d, right on plan. Good." % (k + 1), 0)
	elif not tyre_ok:
		say("We planned %s for this stint, not %s. Noted." % [TyreState.compound_name(int(st["tyre"])).to_lower() + "s", TyreState.compound_name(p.next_compound).to_lower() + "s"], 1)
	else:
		say("Stop %d is %s the plan (lap %d). Noted." % [k + 1, "ahead of" if lap_now < int(st["lap"]) else "behind", int(st["lap"])], 1)


## Every lap: the start tyre (once), a planned stop that was skipped, and a strategy check on the radio every couple of laps.
func _strategy_check(p: RaceEntry, lap: int) -> void:
	if not _judging():
		return
	if not _start_judged and strategy.has("start"):
		_start_judged = true
		var want := int(strategy["start"])
		var used: int = p.compounds_used[0] if not p.compounds_used.is_empty() else p.tyres.compound
		if used != TyreState.Compound.WET:          # a wet start is the weather's call
			_judge(used == want, "start on %s (started on %s)" % [TyreState.compound_name(want), TyreState.compound_name(used)])
	var stops := agreed_stops()
	var off := ""
	for k in stops.size():
		if _stops_judged.has(k) or k < p.pit_stops:
			continue
		var st: Dictionary = stops[k]
		if lap > int(st["lap"]) + 1 and p.pit_state == RaceEntry.Pit.NONE:
			_stops_judged[k] = true
			if not _weather_excuse():
				_judge(false, "stop %d skipped (planned lap %d)" % [k + 1, int(st["lap"])])
				off = "we planned to stop on lap %d and you stayed out" % int(st["lap"])
		break
	if off != "":
		say("Strategy: off plan - %s. That will be in the report." % off, 2)
		_last_check_lap = lap
		return
	if lap - _last_check_lap < 2 or lap >= race.laps:
		return
	_last_check_lap = lap
	var nxt := ""
	if strategy.get("accepted", false):
		for k in stops.size():
			if k >= p.pit_stops and not _stops_judged.has(k):
				nxt = "next stop lap %d for %s" % [int(stops[k]["lap"]), TyreState.compound_name(int(stops[k]["tyre"])).to_lower() + "s"]
				break
		if nxt == "":
			nxt = "no more stops, run to the flag"
	else:
		var pl := int(plan.get("pit_lap", -1))
		nxt = ("the team will call your stop around lap %d" % pl) if pl > 0 else "no stop planned, run to the flag"
	var pace_note := (" Pace calls %d of %d." % [_pace_ok, _pace_n]) if _pace_n > 0 else ""
	if _weather_excuse():
		say("Strategy check: the rain has put the planned stops on hold. Stay on the wets until there's a dry line.", 0)
		return
	if strat_n == 0 or strat_ok == strat_n:
		say("Strategy check: on plan, %s.%s" % [nxt, pace_note], 0)
	else:
		say("Strategy check: %d of %d calls kept so far, %s.%s" % [strat_ok, strat_n, nxt, pace_note], 1)


## At the flag: planned stops the race ended before are dropped; one line on how the strategy went.
func _strategy_summary(p: RaceEntry) -> void:
	if not _judging() or strat_n == 0:
		return
	var share := float(strat_ok) / float(strat_n)
	say("Strategy: you kept %d of %d calls. %s" % [strat_ok, strat_n,
		"The team will like that." if share >= 0.8 else ("Some of it went our way." if share >= 0.5 else "The team won't be happy about that.")], 1 if share >= 0.5 else 2)


## Called when the race ends: judges the agreed plan.
func finish_plan(p: RaceEntry) -> void:
	if not strategy.get("accepted", false) or strategy.get("partial", false):
		return
	var who: String = principal.get("name", "Principal")
	if _pace_n > 0:
		plan_total += 1
		plan_met += 1 if float(_pace_ok) / float(_pace_n) >= 0.5 else 0
		_judge(float(_pace_ok) / float(_pace_n) >= 0.5, "pace calls (%d of %d laps)" % [_pace_ok, _pace_n])
	if int(strategy.get("p1_pos", 0)) > 0 and _plan_hold_n > 0:
		plan_total += 1
		plan_met += 1 if float(_plan_hold_ok) / float(_plan_hold_n) >= 0.7 else 0
	if int(strategy.get("target", 0)) > 0:
		plan_total += 1
		var hit := p.finished and p.position <= int(strategy["target"])
		plan_met += 1 if hit else 0
		say("%s: Target P%d %s - you finished P%d." % [who, int(strategy["target"]), "reached" if hit else "missed", p.position], 1)


func _watch_tyres(p: RaceEntry) -> void:
	if p.tyres != _prev_set:
		_prev_set = p.tyres
		_set_start_time = race.race_time
		_wear_called.clear()
		_recompute_plan()
	if race.state != RaceManager.State.RACING or p.finished:
		return
	for th in WEAR_CALLS:
		if p.tyres.wear >= th and not _wear_called.get(th, false):
			_wear_called[th] = true
			var pct := int(th * 100.0)
			if th < 0.6:
				say("Tyres at %d%%. Looking after them nicely." % pct, 0)
			elif th < 0.8:
				_recompute_plan()
				say("Tyres at %d%%, grip is starting to fall away. %s" % [pct, _plan_sentence()], 1)
			else:
				say("Tyres at %d%%, they're falling off a cliff. Box, box!" % pct, 2)


## Brakes and tyre temperatures: fade in the tow, cold tyres on the out-lap, the drying line.
func _watch_temps(p: RaceEntry) -> void:
	if race.state != RaceManager.State.RACING or p.finished or p.in_pit_sequence() or p.tp_team:
		return
	if p.brake_temp > RaceManager.BRAKE_FADE_AT - 30.0 and _can("brakes", 35.0):
		say("Brakes are at %d degrees and fading. Pull out of the tow for a lap to cool them." % int(p.brake_temp), 1)
	if p.tyres.temp < 0.42 and p.car.forward_speed > 30.0 and _can("cold_tyres", 60.0):
		say("Tyres are cold (%d degrees). Easy on the throttle out of the slow corners until they come in." % TyreState.celsius(p.tyres.temp), 1)
	elif p.tyres.temp_r > 0.9 and _can("hot_rears", 50.0):
		say("Rears are overheating. Smoother on the throttle.", 1)
	if race.dry_line > 0.5 and not p.tyres.is_wet_tyre() and _can("dry_line", 90.0):
		say("There's a dry line now. Stay on it - it's wet off line.", 0)
	elif race.dry_line > 0.5 and p.tyres.is_wet_tyre() and weather.wetness < 0.45 and _can("dry_line_wets", 90.0):
		say("Dry line is forming. Use the wet patches to cool the wets.", 0)


## Forecast changes, about a lap ahead (driver modes; the principal's pit wall has its own radar call).
func _watch_radar() -> void:
	if not auto_call:
		return
	var ch := weather.next_change()
	if ch.is_empty() or race.order.is_empty() or not race.is_racing():
		return
	var prog := float(race.order[0].total) / float(race.track.samples.size()) / float(race.laps)
	var key := "%.2f" % float(ch["at"])
	if not _radar_said.has(key) and prog >= float(ch["at"]) - 1.0 / float(race.laps):
		_radar_said[key] = true
		var wetter: bool = float(WeatherSystem.PRESETS[int(ch["type"])]["wet"]) > weather.wetness
		say("Radar: %s in about a lap. %s" % ["rain" if wetter else "the rain stopping",
			"Be ready to box for wets when it gets slippery." if wetter else "Slicks once there's a dry line."], 1)


func _watch_weather(p: RaceEntry) -> void:
	var w := weather.wetness
	if absf(w - _prev_wet) > 0.001:
		if w >= 0.5 and _prev_wet < 0.5:
			if p.tyres.compound == TyreState.Compound.WET:
				say("Rain's here. You're on the wets, good call.", 1)
			else:
				_recompute_plan()
				say("Rain has started! Slicks lose about %d%% grip. Box for wets." % int((1.0 - weather.grip) * 100.0), 2)
		elif w < 0.5 and _prev_wet >= 0.5:
			say("The track is drying out. Slicks will be quicker soon.", 1)
		elif w > _prev_wet:
			say("Weather update: %s. Grip %d%%." % [weather.weather_name(), int(weather.grip * 100.0)], 0)
		_prev_wet = w
	if race.state == RaceManager.State.RACING and w >= 0.5 and p.tyres.compound != TyreState.Compound.WET \
			and not p.pit_request and p.pit_state == RaceEntry.Pit.NONE and _can("wet_nag", 30.0):
		say("You're on slicks in the wet! Box for wets - press P.", 2)


func _watch_pit(p: RaceEntry) -> void:
	if p.pit_request != _prev_pit_request:
		_prev_pit_request = p.pit_request
		if p.pit_request:
			if not _tp_pending:
				say("Copy, we'll fit %s tyres. Box this lap." % TyreState.compound_name(p.next_compound), 1)
		elif p.pit_state == RaceEntry.Pit.NONE:
			if _tp_pending:
				_tp_pending = false
				tp_refused += 1
				say("You're ignoring the call? Your choice. Stay out.", 1)
			else:
				say("Stay out, stay out. Pit cancelled.", 0)
	if p.pit_state != _prev_pit_state:
		match p.pit_state:
			RaceEntry.Pit.APPROACH:
				say("Box box! Pit limiter, 80 km/h. We have control of the car.", 2)
			RaceEntry.Pit.SERVICE:
				_service_start = _now()
				_judge_stop(p)
				if _tp_pending:
					_tp_pending = false
					tp_followed += 1
				_tp_stint_called = false
				_roll_tp_offset()
				if pit_setup.is_empty():
					_give_setup_tip()
				else:
					_apply_pit_setup()
			RaceEntry.Pit.EXITING:
				say("%s tyres on. Stationary %.1f seconds. Go go go!" % [TyreState.compound_name(p.tyres.compound), _now() - _service_start], 1)
			RaceEntry.Pit.NONE:
				if _prev_pit_state == RaceEntry.Pit.EXITING:
					_recompute_plan()
					say("You're out. Watch the traffic into turn one. %s" % _plan_sentence(), 0)
		_prev_pit_state = p.pit_state


## In the pits the engineer comments on how the car has been behaving so far (once per stop).
func _give_setup_tip() -> void:
	if tele == null or tele.time < 25.0:
		return
	var rep := Advice.engineer_report(tele, Game.staff_for("engineer"), Game.setup, int(tele.time * 10.0))
	var items: Array = rep["items"]
	if items.is_empty():
		say("Engineer: the balance looks good from the data. Keep going.", 0)
	else:
		say("Engineer: " + String(items[0]["text"]) + " (set-up menu: Tab)", 1)


func _watch_gaps(p: RaceEntry) -> void:
	if race.state != RaceManager.State.RACING or p.finished or p.pit_state != RaceEntry.Pit.NONE:
		return
	var ahead := _car_at(p.position - 1)
	var behind := _car_at(p.position + 1)
	var speed := maxf(p.car.forward_speed, 25.0)
	if ahead != null:
		var g := float(ahead.total - p.total) * Track.STEP / speed
		if g < 0.8 and g > 0.0 and _can("close_ahead", 30.0):
			say("Closing on %s, gap %.1f. Use the slipstream." % [ahead.name, g], 0)
	if behind != null:
		var g := float(p.total - behind.total) * Track.STEP / speed
		if g < 0.6 and g > 0.0 and _can("close_behind", 30.0):
			say("%s is right behind, %.1f seconds. Defend." % [behind.name, g], 1)


func _watch_track_limits(p: RaceEntry, delta: float) -> void:
	var on_track := p.in_pit_sequence() or track.lateral_distance(p.car.global_position, p.last_idx) < Track.WIDTH * 0.5 + 0.5
	_offtrack = 0.0 if on_track else _offtrack + delta
	if _offtrack > 1.5 and race.state == RaceManager.State.RACING and _can("limits", 25.0):
		say("Careful, you're off the track. Keep it on the black stuff.", 1)


# ----------------------------------------------------------------- strategy

func _best_overall_lap() -> float:
	var b := -1.0
	for e in race.entries:
		if e.best_lap > 0.0 and (b < 0.0 or e.best_lap < b):
			b = e.best_lap
	return b


func _car_at(position: int) -> RaceEntry:
	if position < 1 or position > race.order.size():
		return null
	return race.order[position - 1]


func _neighbour_gaps(p: RaceEntry) -> String:
	var speed := maxf(p.car.forward_speed, 25.0)
	var parts: Array[String] = []
	var ahead := _car_at(p.position - 1)
	var behind := _car_at(p.position + 1)
	if ahead != null:
		parts.append("%s is %.1fs ahead" % [ahead.name, float(ahead.total - p.total) * Track.STEP / speed])
	if behind != null:
		parts.append("%s %.1fs behind" % [behind.name, float(p.total - behind.total) * Track.STEP / speed])
	return (", ".join(parts) + ".") if not parts.is_empty() else "Clear track."


func _avg_lap_time(p: RaceEntry) -> float:
	if p.last_lap > 0.0:
		return p.last_lap
	return 32.0


## Works out what we want to do about tyres and stores it in `plan`.
func _recompute_plan() -> void:
	var p := race.player
	var lap_now := clampi(maxi(p.lap_count, 0) + 1, 1, race.laps)
	var laps_left := race.laps - maxi(p.lap_count, 0)
	var cur := p.tyres.compound
	var wet := weather.wetness
	var next: int = p.next_compound
	var pit_lap := -1
	var note := ""
	var wear_rate := 0.0   # per lap
	var laps_on_set := maxf((race.race_time - _set_start_time) / _avg_lap_time(p), 0.0) if race.is_racing() else 0.0
	if laps_on_set > 0.3:
		wear_rate = p.tyres.wear / laps_on_set
	var to_cliff := 99.0 if wear_rate <= 0.001 else maxf((0.70 - p.tyres.wear) / wear_rate, 0.0)

	if wet >= 0.5 and cur != TyreState.Compound.WET:
		next = TyreState.Compound.WET
		pit_lap = lap_now
		note = "Track is wet: box for wets now."
	elif wet < 0.2 and cur == TyreState.Compound.WET:
		next = TyreState.Compound.HARD if laps_left <= 2 else TyreState.Compound.MEDIUM
		pit_lap = lap_now
		note = "Track is dry: swap the wets for slicks."
	elif cur == TyreState.Compound.WET:
		note = "Stay on the wets."
	elif not p.mandatory_done():
		next = TyreState.Compound.SOFT if laps_left <= 2 else (TyreState.Compound.HARD if cur != TyreState.Compound.HARD else TyreState.Compound.MEDIUM)
		pit_lap = clampi(lap_now + int(floor(minf(to_cliff, 8.0))), lap_now, maxi(race.laps - 1, lap_now))
		note = "Mandatory second compound: pit around lap %d for %s." % [pit_lap, TyreState.compound_name(next)]
	elif p.tyres.wear + wear_rate * laps_left > 0.88 and wear_rate > 0.001:
		next = TyreState.Compound.SOFT if laps_left <= 2 else TyreState.Compound.MEDIUM
		pit_lap = clampi(lap_now + int(floor(minf(to_cliff, 8.0))), lap_now, maxi(race.laps - 1, lap_now))
		note = "Tyres won't make the flag: pit around lap %d." % pit_lap
	else:
		note = "Rules satisfied and the tyres will last: no more stops."
	if strategy.get("accepted", false) and strategy.has("stops") and wet < 0.3 and cur != TyreState.Compound.WET:
		var stops: Array = strategy["stops"]
		if p.pit_stops < stops.size():
			pit_lap = clampi(int(stops[p.pit_stops]["lap"]), 1, maxi(race.laps - 1, 1))
			next = int(stops[p.pit_stops]["tyre"])
			note = "As agreed: stop %d of %d on lap %d for %s." % [p.pit_stops + 1, stops.size(), pit_lap, TyreState.compound_name(next)]
		else:
			pit_lap = -1
			note = "All agreed stops are done. Stay out."
	elif pit_lap > 0 and wet < 0.3 and cur != TyreState.Compound.WET:
		if strategy.has("pit_lap") and p.pit_stops == 0:            # the driver's agreed plan
			pit_lap = clampi(int(strategy["pit_lap"]), 1, maxi(race.laps - 1, 1))
			note = "As agreed before the race: pit around lap %d for %s." % [pit_lap, TyreState.compound_name(next)]
		else:                                                         # the principal's own read, with his/her errors
			pit_lap = clampi(pit_lap + _tp_offset, 1, maxi(race.laps - 1, 1))
			var rx := RegEx.create_from_string("around lap \\d+")
			note = rx.sub(note, "around lap %d" % pit_lap)
	plan = {"next": next, "pit_lap": pit_lap, "note": note, "wear_rate": wear_rate, "to_cliff": to_cliff}
	# Keep the pit-stop selection in step with the plan unless the player already asked for a set.
	if not p.pit_request and pit_lap > 0:
		p.next_compound = next


func _plan_sentence() -> String:
	return plan.get("note", "")


## Lines for the strategy card ([G]).
func strategy_lines() -> Array[String]:
	_recompute_plan()
	var p := race.player
	var lines: Array[String] = []
	var lap_now := clampi(maxi(p.lap_count, 0) + 1, 1, race.laps)
	lines.append("Lap %d of %d   |   P%d   |   %s" % [lap_now, race.laps, p.position, weather.weather_name()])
	lines.append("Tyres: %s, %d%% worn, %s.   Next set: %s" % [
		TyreState.compound_name(p.tyres.compound), int(p.tyres.wear * 100.0), p.tyres.temp_label(),
		TyreState.compound_name(p.next_compound)])
	lines.append("Plan: " + plan.get("note", ""))
	var rate: float = plan.get("wear_rate", 0.0)
	if rate > 0.001:
		lines.append("Wear: about %d%% per lap, grip cliff in ~%.1f laps." % [int(rate * 100.0), plan.get("to_cliff", 0.0)])
	var dmg := race.damage_report(p)
	if not dmg.is_empty():
		lines.append("DAMAGE: " + ", ".join(dmg))
	lines.append("Compound rule: %s" % ("done" if p.mandatory_done() else "NOT yet satisfied (+%ds penalty)" % int(RaceManager.MANDATORY_PENALTY)))
	lines.append("Pit: %s" % ("requested - will box at the next entry" if p.pit_request else "not requested  [P] to call it"))
	var rivals: Array[String] = []
	for i in mini(3, race.order.size()):
		var e := race.order[i]
		rivals.append("P%d %s %s%s" % [i + 1, e.name, TyreState.compound_letter(e.tyres.compound), (" x%d" % e.pit_stops) if e.pit_stops > 0 else ""])
	lines.append("Front runners: " + "   ".join(rivals))
	lines.append(_neighbour_gaps(p))
	return lines


## [G]: radio the plan and open the strategy card for a few seconds.
func request_report() -> void:
	_recompute_plan()
	var p := race.player
	card_until = _now() + 12.0
	say("Strategy: %s Tyres %d%%. %s" % [_plan_sentence(), int(p.tyres.wear * 100.0), _neighbour_gaps(p)], 1)
