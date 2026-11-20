class_name RaceManager
extends Node
## Owns the grid, start lights, lap counting, tyres, pit stops, standings and results.

enum State { GRID, COUNTDOWN, RACING, FINISHED }

const GRID_SIZE := 8
const PLAYER_SLOT := 4      # 0 = pole (P5 start)
const GRID_WAIT := 3.0
const APPROACH_SAMPLES := 100   # window (up to 400 m before the entry) in which a pit call can be taken up
const STOP_TIME := 2.4          # seconds for a four-tyre change
const MANDATORY_PENALTY := 10.0 # dry race: must use two different compounds
const DRIVERS: Array[String] = ["Moreau", "Tanaka", "Okafor", "Lindqvist", "YOU", "Novak", "Rossi", "Haddad"]
const COLORS: Array[Color] = [
	Color(0.1, 0.35, 0.9), Color(0.95, 0.5, 0.05), Color(0.05, 0.6, 0.45), Color(0.6, 0.6, 0.65),
	Color(0.85, 0.05, 0.05), Color(0.6, 0.15, 0.7), Color(0.9, 0.85, 0.1), Color(0.15, 0.15, 0.2),
]

var track: Track
var weather: WeatherSystem
var laps := 5
var grid: Array[Dictionary] = []   # in grid order; empty = the default field
var setup: CarSetup                # the human's set-up (applied to their car)
var verbose := false        # print race events (used by the headless self-test)
var player_ai := false      # let the AI drive the player's car (self-test)
var debug_ai := false       # print the player-AI's telemetry (--ai-debug)
var solo := false           # test hook: only the player's car on the grid
var no_pits := false        # karting: no pit stops and no two-compound rule
var call_after := 45.0      # seconds after the player's flag before the race is called (the rest are classified where they run)

var entries: Array[RaceEntry] = []
var order: Array[RaceEntry] = []
var player: RaceEntry
var state := State.GRID
var race_time := 0.0
var lights := 0

var finish_order: Array[RaceEntry] = []
var _t := 0.0
var _hold := 1.0
var _since_player_finish := 0.0


var strategy := {}          # career: the agreed pre-race plan {start, pit_lap}
var replay_active := false

# ---- track evolution: rubber laid down by the cars (more grip in the dry), washed off by rain; the drying line.
var rubber := 0.0            # 0..1 (a weekend's racing; set from the session for career races)
var dry_line := 0.0          # 0..1 how far the racing line has dried ahead of the rest of the track
var racing_line: RacingLine
var _prev_wet := -1.0

const BRAKE_FADE_AT := 950.0         # deg C: above this the brakes start to fade
const BRAKE_AMBIENT := 200.0


func _update_track_state(delta: float) -> void:
	if not is_racing():
		return
	var running := 0
	for e in entries:
		if not e.hidden and not e.retired and not e.in_pit_sequence() and not e.finished:
			running += 1
	rubber = clampf(rubber + delta * float(running) / 2400.0 - delta * weather.wetness / 40.0, 0.0, 1.0)
	if _prev_wet < 0.0:
		_prev_wet = weather.wetness
	var trend := (weather.wetness - _prev_wet) / maxf(delta, 0.001)
	_prev_wet = weather.wetness
	if weather.wetness < 0.05:
		dry_line = 0.0
	elif trend < -0.0005:                 # drying out: the line clears first
		dry_line = minf(dry_line + delta / 30.0, 1.0)
	elif trend > 0.0005:                  # raining harder: the line is wet again
		dry_line = maxf(dry_line - delta / 10.0, 0.0)


## Brake discs heat with braking at speed and cool in clean air; following closely (in the tow) they cool far less.
func _update_brakes(e: RaceEntry, delta: float) -> void:
	var v := absf(e.car.forward_speed)
	var heat := e.car.brake_in * v * 24.0
	var cool := (e.brake_temp - BRAKE_AMBIENT) * (0.05 + v * 0.0045) * (1.0 - 0.55 * e.tow)
	e.brake_temp = clampf(e.brake_temp + (heat - cool) * delta, BRAKE_AMBIENT, 1250.0)
	e.brake_max = maxf(e.brake_max, e.brake_temp)
	e.car.brake_fade = clampf(1.0 - (e.brake_temp - BRAKE_FADE_AT) / 500.0, 0.6, 1.0)
var wear_scale := 1.0


func _new_tyres(compound: int, temp: float) -> TyreState:
	var t := TyreState.new(compound, temp)
	t.wear_scale = wear_scale
	return t


func _default_grid() -> Array[Dictionary]:
	return default_grid(PLAYER_SLOT)


## The quick-race field with the player starting from `slot` (0 = pole). The other drivers keep their order.
static func default_grid(slot: int) -> Array[Dictionary]:
	var g: Array[Dictionary] = []
	var k := 0
	for s in GRID_SIZE:
		var mine := s == slot
		var di := PLAYER_SLOT if mine else (k if k < PLAYER_SLOT else k + 1)
		if not mine:
			k += 1
		g.append({"name": DRIVERS[di], "color": COLORS[di], "is_player": mine, "team": "",
			"ai_skill": 1.0 if mine else clampf(0.97 - s * 0.012 + randf_range(-0.01, 0.01), 0.8, 1.0),
			"power": 1.0, "grip": 1.0, "downforce": 1.0})
	return g


func _ready() -> void:
	var n := track.samples.size()
	wear_scale = clampf(1.5 * float(Circuits.laps_for(track.circuit_idx, 5, 0)) / float(maxi(laps, 1)), 0.05, 1.0)
	var specs := grid if not grid.is_empty() else _default_grid()
	for s in specs.size():
		var spec: Dictionary = specs[s]
		if solo and not spec["is_player"] and not spec.get("hidden", false):
			continue
		var e := RaceEntry.new()
		e.is_player = spec["is_player"]
		e.manual = e.is_player and not player_ai and not spec.get("ai_controlled", false)
		e.tp_team = spec.get("tp", false)
		e.hidden = spec.get("hidden", false)
		e.pit_mult = float(spec.get("pit_mult", 1.0))
		e.wear_mult = float(spec.get("wear_mult", 1.0))
		e.chem = float(spec.get("chem", 100.0))
		e.team_name = String(spec.get("team", ""))
		e.reliability = float(spec.get("reliability", 0.0))
		e.ego = float(spec.get("ego", 50.0))
		e.teamwork = float(spec.get("teamwork", 50.0))
		e.name = spec["name"]
		e.box = s
		e.skill = clampf((float(spec["ai_skill"]) - 0.86) / 0.12, 0.0, 1.0) if spec.has("ai_skill") else 0.7
		e.morale = float(spec.get("morale", 62.0))
		e.tp_plan = (spec.get("plan", {}) as Dictionary).duplicate(true)
		e.tp_auto = e.tp_team and bool(spec.get("auto_strategy", false)) and not e.tp_plan.is_empty()
		var idx := (n - 2 * (s + 1)) % n                 # 8 m between grid slots
		var lat := -3.0 if s % 2 == 0 else 3.0
		var car := Car.new()
		car.body_color = spec["color"]
		var rival := not e.is_player and not e.tp_team         # the difficulty setting only touches the player's opponents
		car.apply_spec(float(spec["power"]) * (Game.DIFF_POWER[difficulty] if rival else 1.0), spec["grip"], spec["downforce"])
		if e.is_player and setup != null:
			car.apply_setup(setup)
		car.locked = true
		car.ai_car = not e.is_player or e.tp_team
		car.visible = not e.hidden
		car.transform = Transform3D(
			Car.facing(track.tangent_at(idx)),
			track.samples[idx] + track.right_at(idx) * lat + Vector3(0, 0.8, 0))
		car.set_ghost(e.hidden)
		add_child(car)
		e.car = car
		e.last_idx = idx
		e.total = idx - n

		e.tyres = _new_tyres(_pick_start_compound(e), 0.5)
		e.compounds_used = [e.tyres.compound]
		e.next_compound = TyreState.Compound.HARD
		e.pit_path = track.pit_path(s)
		e.ai_pit_wear = randf_range(0.45, 0.75)
		e.ai_wet_threshold = randf_range(0.35, 0.7)
		e.ai_reaction = randf_range(2.0, 25.0)
		if not e.hidden:
			track.add_pit_box(s, spec["color"])

		var ai := AiDriver.new()
		ai.car = car
		ai.track = track
		ai.entry = e
		ai.race = self
		ai.skill = spec["ai_skill"]
		ai.difficulty = Game.DIFF_GRIP[difficulty] if rival else 1.0
		ai.aggression = clampf(float(spec.get("aggression", e.ego / 100.0)), 0.0, 1.0)
		ai.rival_name = String(spec.get("rival", ""))
		ai.lane = randf_range(-2.5, 2.5)
		e.ai = ai
		add_child(ai)

		if e.is_player:
			player = e
		e.tick_phase = entries.size() % 2
		entries.append(e)
	order = entries.duplicate()
	if adaptive:
		lap_done.connect(_adapt_after_lap)
	if overtake_mode == "drs":
		_build_drs_zones()
	elif overtake_mode == "p2p":
		for e in entries:
			e.p2p_left = clampi(laps + 1, 3, 10)


# ---- overtaking aids: DRS zones (F1, F2, quick races) or push-to-pass (F3)

const DRS_GAP := 1.0             # seconds to the car ahead at the detection point
const P2P_SECS := 5.0
const P2P_COOLDOWN := 8.0

var overtake_mode := "none"      # "drs" | "p2p" | "none" (karts)
var position_changes := 0        # on-track passes this race (diagnostics)
var _prev_pos := {}              # name -> [stable position, position seen, since (race time)]
var _pit_seen := {}              # name -> last race time the car was in the pits (pit-cycle swaps aren't passes)

signal overtake(e: RaceEntry, passed: RaceEntry)


## A pass counts once the new order has held for a second (side-by-side cars swap places every frame) and neither car
## is in the pits.
func _detect_overtakes() -> void:
	for e in entries:
		if e.in_pit_sequence():
			_pit_seen[e.name] = race_time
	for e in order:
		var st: Array = _prev_pos.get(e.name, [e.position, e.position, race_time])
		if e.position != int(st[1]):
			st[1] = e.position
			st[2] = race_time
		elif e.position != int(st[0]) and race_time - float(st[2]) >= 1.0:
			if e.position < int(st[0]) and race_time > 3.0 and not e.in_pit_sequence() and not e.finished:
				var behind: RaceEntry = order[e.position] if e.position < order.size() else null
				var fresh := race_time - float(_pit_seen.get(e.name, -99.0)) > 8.0 and race_time - float(_pit_seen.get(behind.name if behind else "", -99.0)) > 8.0
				if behind != null and fresh and not behind.retired and absi(behind.total - e.total) < track.samples.size() / 2:
					position_changes += 1
					overtake.emit(e, behind)
			st[0] = e.position
		_prev_pos[e.name] = st
var drs_zones: Array = []        # [start, end] sample indices (end may be < start: wraps the line)


## The longest straights get a zone: open 60 m after the straight begins until 40 m before the braking zone.
func _build_drs_zones() -> void:
	drs_zones.clear()
	var n := track.samples.size()
	var straight := PackedByteArray()
	straight.resize(n)
	for i in n:
		straight[i] = 1 if track.curvature[i] < 0.004 else 0
	var start0 := 0
	while start0 < n and straight[start0] == 1:          # begin the scan at a corner so no run is split at the line
		start0 += 1
	if start0 >= n:
		return
	var runs: Array = []
	var k := 0
	while k < n:
		var i := (start0 + k) % n
		if straight[i] == 1:
			var len := 0
			while len < n and straight[(i + len) % n] == 1:
				len += 1
			runs.append([i, len])
			k += len
		else:
			k += 1
	runs.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	var lead := int(30.0 / Track.STEP)
	var tail := int(25.0 / Track.STEP)
	for r in runs.slice(0, 2):
		if float(r[1]) * Track.STEP < 140.0:
			continue
		drs_zones.append([(int(r[0]) + lead) % n, (int(r[0]) + int(r[1]) - tail) % n])
	if verbose:
		print("[drs] longest straights (m): %s -> zones %s" % [runs.slice(0, 4).map(func(r: Array) -> int: return int(float(r[1]) * Track.STEP)), drs_zones])


func _in_drs_zone(z: Array, idx: int) -> bool:
	var a := int(z[0])
	var b := int(z[1])
	return (idx >= a and idx <= b) if a <= b else (idx >= a or idx <= b)


func car_ahead(e: RaceEntry) -> RaceEntry:
	var p := order.find(e)
	return order[p - 1] if p > 0 else null


func overtake_allowed() -> bool:
	return state == State.RACING and sc_state == 0 and weather.wetness < 0.4 and race_time > 20.0


func _update_overtake(delta: float) -> void:
	for e in entries:
		if e.hidden or e.retired or e.finished or e.in_pit_sequence():
			e.car.drs = move_toward(e.car.drs, 0.0, delta * 4.0)
			e.car.boost = 0.0
			e.drs_open = false
			e.p2p_t = 0.0
			continue
		if overtake_mode == "drs":
			var zi := -1
			for i in drs_zones.size():
				if _in_drs_zone(drs_zones[i], e.last_idx):
					zi = i
			if zi < 0:
				e.drs_zone = -1
				e.drs_open = false
			elif e.drs_zone != zi and not e.drs_open:
				# Detection: entering the zone within a second of the car ahead (on the road, not a lapped car).
				var ahead := car_ahead(e)
				var ok := ahead != null and overtake_allowed() and e.lap_count >= 1 and gap_between(ahead, e) < DRS_GAP
				e.drs_zone = zi if ok else -2 - zi
				e.drs_open = ok
			if e.drs_open and e.car.brake_in > 0.15:
				e.drs_open = false                         # the flap closes as soon as the driver brakes
			e.car.drs = move_toward(e.car.drs, 1.0 if e.drs_open else 0.0, delta * 4.0)
		elif overtake_mode == "p2p":
			e.p2p_cd = maxf(e.p2p_cd - delta, 0.0)
			if e.p2p_t > 0.0:
				e.p2p_t = maxf(e.p2p_t - delta, 0.0)
				if e.p2p_t <= 0.0:
					e.p2p_cd = P2P_COOLDOWN
			elif e.ai != null and not e.manual and _ai_wants_p2p(e):
				use_p2p(e)
			e.car.boost = 1.0 if e.p2p_t > 0.0 else 0.0


func p2p_ready(e: RaceEntry) -> bool:
	return overtake_mode == "p2p" and e.p2p_left > 0 and e.p2p_t <= 0.0 and e.p2p_cd <= 0.0 and overtake_allowed() and not e.in_pit_sequence()


func use_p2p(e: RaceEntry) -> bool:
	if not p2p_ready(e):
		return false
	e.p2p_left -= 1
	e.p2p_t = P2P_SECS
	return true


## AI: boost on a straight when close behind someone (attack), or when the car behind is boosting and close (defend).
func _ai_wants_p2p(e: RaceEntry) -> bool:
	if not p2p_ready(e) or e.car.forward_speed < 35.0:
		return false
	var n := track.samples.size()
	for j in range(0, 20, 4):                              # the next ~80 m must be straight
		if track.curvature[(e.last_idx + j) % n] > 0.004:
			return false
	var laps_left := maxi(laps - e.lap_count, 1)
	var keen := 0.35 + 0.5 * float(e.p2p_left) / float(laps_left + 1)
	var ahead := car_ahead(e)
	if ahead != null and not ahead.in_pit_sequence() and gap_between(ahead, e) < 0.8:
		return randf() < keen * 0.05
	var p := order.find(e)
	if p >= 0 and p < order.size() - 1:
		var behind := order[p + 1]
		if behind.p2p_t > 0.0 and gap_between(e, behind) < 0.6:
			return randf() < keen * 0.08
	return false


# ---- difficulty: a fixed level, and optionally an adaptive pull of the field towards the player's lap times

var difficulty := 2          # index into Game.DIFFICULTIES (set by main from the settings)
var adaptive := false
var adapt := 1.0             # adaptive multiplier on the rivals' grip


func _valid_lap(e: RaceEntry) -> bool:
	return e.last_lap > 0.0 and e.best_lap > 0.0 and e.last_lap < e.best_lap * 1.06 and not e.in_pit_sequence()


func _adapt_after_lap(e: RaceEntry) -> void:
	if e != player or player.tp_team or not _valid_lap(player) or state != State.RACING:
		return
	var laps_ai: Array[float] = []
	for o in entries:
		if o != player and not o.tp_team and not o.hidden and not o.retired and _valid_lap(o):
			laps_ai.append(o.last_lap)
	if laps_ai.size() < 2:
		return
	laps_ai.sort()
	var ref := laps_ai[laps_ai.size() / 2]                # the middle of the field
	var ratio := ref / player.last_lap                    # > 1: the field is slower than you
	var step := clampf((ratio - 1.0) * 0.6, -0.015, 0.015)
	adapt = clampf(adapt + step, 0.93, 1.05)
	for o in entries:
		if o != player and not o.tp_team and o.ai != null:
			o.ai.adapt = adapt
	if verbose:
		print("[adapt] you %.2fs field %.2fs -> AI grip x%.3f" % [player.last_lap, ref, adapt])


func _pick_start_compound(e: RaceEntry) -> int:
	if weather.wetness >= 0.5:
		return TyreState.Compound.WET
	if e.tp_team:
		return int(e.tp_plan.get("start", TyreState.Compound.MEDIUM))
	if e.is_player:
		return int(strategy.get("start", TyreState.Compound.MEDIUM))
	var r := randf()
	if r < 0.35:
		return TyreState.Compound.SOFT
	return TyreState.Compound.MEDIUM if r < 0.7 else TyreState.Compound.HARD


const SLOW_EVERY := 3        # physics ticks per bookkeeping pass (120 Hz / 3 = 40 Hz)
var _slow_dt := 0.0
var _tick_n := 0


func _physics_process(delta: float) -> void:
	var __t := Perf.t()
	_physics_tick(delta)
	Perf.add("race_manager", __t)


func _physics_tick(delta: float) -> void:
	if replay_active:
		return                   # watching the replay: the cars are puppets, the race is over and must not change
	_t += delta
	match state:
		State.GRID:
			if _t >= GRID_WAIT:
				state = State.COUNTDOWN
				_t = 0.0
				_hold = randf_range(0.5, 1.6)
		State.COUNTDOWN:
			lights = mini(int(_t), 5)
			if _t >= 5.0 + _hold:
				_go()
		State.RACING, State.FINISHED:
			race_time += delta

	var n := track.samples.size()
	var __t := Perf.t()
	for e in entries:
		_update_progress(e, n, delta)
		_update_pit(e, n, delta)
		_check_reset(e, delta)
		e.ghost_t = maxf(e.ghost_t - delta, 0.0)
		e.car.set_ghost(e.hidden or e.retired or e.finished or e.in_pit_sequence() or e.ghost_t > 0.0)
	Perf.add("rm.progress+pit", __t)
	__t = Perf.t()
	order = _standings()
	Perf.add("rm.standings", __t)
	# Race bookkeeping (passes, slipstream, DRS, track state, stewards, orders, flags) runs at 40 Hz, not 120: none of
	# it needs physics-rate updates, and together it was ~0.5 ms of every tick. Timers get the accumulated time.
	_slow_dt += delta
	_tick_n += 1
	if _tick_n % SLOW_EVERY == 0:
		var sdt := _slow_dt
		_slow_dt = 0.0
		if state == State.RACING:
			__t = Perf.t()
			_detect_overtakes()
			Perf.add("rm.overtakes", __t)
		if is_racing():
			__t = Perf.t()
			_update_tow()
			Perf.add("rm.tow", __t)
			__t = Perf.t()
			_update_overtake(sdt)
			_update_track_state(sdt)
			Perf.add("rm.drs+track", __t)
			__t = Perf.t()
			_stewards(sdt)
			_teammate_fights(sdt)
			_apply_orders(sdt)
			_sample_gaps(sdt)
			_update_flags(sdt)
			_investigations(sdt)
			_update_appeals()
			Perf.add("rm.stewards+flags", __t)
	if state == State.RACING and (player.finished or (player.retired and not finish_order.is_empty())):
		_since_player_finish += delta
		if finish_order.size() + _retired_count() >= entries.size() or _since_player_finish > call_after:
			_update_appeals(true)                     # the stewards rule on open appeals before the classification
			_classify_running()
			state = State.FINISHED
			if verbose:
				_print_results()


signal penalty_given(entry: RaceEntry, secs: float, points: int, reason: String)
signal steward_warning(entry: RaceEntry, text: String)
signal team_clash(a: RaceEntry, b: RaceEntry, text: String)
signal car_failed(e: RaceEntry, kind: String, text: String)
signal car_damaged(e: RaceEntry, part: String, level: float, text: String)
signal flag_changed(kind: String, text: String)
signal incident(e: RaceEntry, text: String)
signal order_result(e: RaceEntry, text: String, obeyed: bool)
signal lap_done(e: RaceEntry)
signal auto_call(e: RaceEntry, text: String)                 # a principal's car boxed on automatic strategy
signal appeal_result(e: RaceEntry, text: String, kind: int)   # 0 lodged, 1 won, 2 lost

const TOW_MIN := 5.0       # m behind the car ahead where the wake starts to help
const TOW_MAX := 38.0      # m: the zone's far end (where the cue starts)
const LIMITS_STRIKES := 3


## Slipstream: sit in the wake of a car ahead (within a car-width) and drag falls. The strongest effect is close up.
func _update_tow() -> void:
	for e in entries:
		e.tow = 0.0
		e.tow_target = null
		e.tow_dist = 999.0
		if e.in_pit_sequence() or e.finished:
			continue
		var f := e.car.global_basis.z
		f.y = 0.0
		f = f.normalized()
		var r := f.cross(Vector3.UP)
		for o in entries:
			if o == e or o.in_pit_sequence() or o.hidden:
				continue
			var rel := o.car.global_position - e.car.global_position
			var ahead := rel.dot(f)
			if ahead < 3.0 or ahead > TOW_MAX + 40.0:
				continue
			if o.car.global_basis.z.dot(f) < 0.7:                # must be heading the same way
				continue
			var lat := absf(rel.dot(r))
			if ahead < e.tow_dist:
				e.tow_dist = ahead
				e.tow_target = o
			if ahead <= TOW_MAX and lat < 2.4:
				var s := clampf(1.0 - (ahead - TOW_MIN) / (TOW_MAX - TOW_MIN), 0.15, 1.0) * clampf(1.0 - (lat - 0.8) / 1.6, 0.0, 1.0)
				e.tow = maxf(e.tow, s)
		e.car.tow = move_toward(e.car.tow, e.tow, 0.06)


const FIGHT_CHEM := 50.0     # teammates below this chemistry fight when they run close
const FIGHT_RANGE := 14.0    # m


## Teammates with poor chemistry race each other: both slow down while they are close, and every so often they touch
## (both lose speed and the car behind takes a time penalty). The touch itself is staged (a scripted bump, not physics).
func _teammate_fights(delta: float) -> void:
	for e in entries:
		e.fight_cd = maxf(e.fight_cd - delta, 0.0)
		e.fighting = false
		if e.ai != null:
			e.ai.fight = 1.0
	if state != State.RACING:
		return
	for i in entries.size():
		var a := entries[i]
		if a.team_name == "" or a.chem >= FIGHT_CHEM or a.finished or a.in_pit_sequence():
			continue
		for j in range(i + 1, entries.size()):
			var b := entries[j]
			if b.team_name != a.team_name or b.finished or b.in_pit_sequence():
				continue
			if a.car.global_position.distance_to(b.car.global_position) > FIGHT_RANGE:
				continue
			var sev := clampf((FIGHT_CHEM - a.chem) / FIGHT_CHEM, 0.0, 1.0)
			a.fighting = true
			b.fighting = true
			if a.ai != null and b.ai != null:
				a.ai.fight = 1.0 - 0.035 * (0.4 + sev)
				b.ai.fight = a.ai.fight
			if a.fight_cd <= 0.0 and b.fight_cd <= 0.0 and randf() < (0.08 + 0.3 * sev) * delta:
				a.fight_cd = 30.0
				b.fight_cd = 30.0
				var behind := a if a.total < b.total else b
				var ahead := b if behind == a else a
				for x in [a, b]:
					x.car.linear_velocity *= 0.6
				add_penalty(behind, 3.0, 0, "colliding with teammate %s" % ahead.name)
				damage_part(behind, "front_wing", 0.45)
				damage_part(ahead, "floor", 0.2)
				team_clash.emit(a, b, "%s and %s touched fighting each other" % [a.name, b.name])
				if verbose:
					print("[clash] %s and %s touched (chemistry %.0f)" % [a.name, b.name, a.chem])


const FAIL_BASE := 0.08      # chance a typical car fails during a race


func _retired_count() -> int:
	var n := 0
	for e in entries:
		if e.retired:
			n += 1
	return n


func _unused_damage() -> void:
	pass


## Mechanical failures: rarer for reliable cars, likelier when pushing (principal's pace calls) and with damage.
func _reliability(e: RaceEntry, delta: float) -> void:
	var dur := maxf(float(laps) * 80.0, 120.0)
	var stress := 1.0 + (maxf(e.ai.pace - 1.0, 0.0) / 0.04) * 1.2 if (e.ai != null and not e.manual) else 1.0
	stress *= 1.0 + e.damage
	if randf() < FAIL_BASE * e.reliability * stress / dur * delta:
		force_failure(e, "")


func force_failure(e: RaceEntry, kind: String) -> void:
	if kind == "":
		var x := randf()
		kind = "engine" if x < 0.55 else ("gearbox" if x < 0.8 else "puncture")
	e.failure = kind
	match kind:
		"engine":
			e.retired = true
			e.car.locked = true
			e.pit_request = false
			car_failed.emit(e, kind, "%s: engine failure, the car is out" % e.name)
			_on_stopped(e)
		"crash":
			e.retired = true
			e.car.locked = true
			e.pit_request = false
			car_failed.emit(e, kind, "%s has crashed out" % e.name)
			_on_stopped(e)
		"gearbox":
			if e.ai != null:
				e.ai.limp = 0.8
			car_failed.emit(e, kind, "%s: gearbox trouble, losing pace" % e.name)
		_:
			e.tyres.wear = maxf(e.tyres.wear, 0.85)
			damage_part(e, "tyre", 0.5)
			car_failed.emit(e, kind, "%s: puncture, needs new tyres" % e.name)
	if verbose:
		print("[failure] %s: %s" % [e.name, kind])


var _gap_t := 0.0


## Every 2 s each car's time gap to the selected (player) car is stored, so the pit wall can show who is gaining.
func _sample_gaps(delta: float) -> void:
	_gap_t += delta
	if _gap_t < 2.0 or player == null:
		return
	_gap_t = 0.0
	for e in entries:
		e.gap_hist.append(gap_between(e, player))
		if e.gap_hist.size() > 12:
			e.gap_hist.pop_front()


## Seconds from `ref` to `e` along the track; positive = `e` is ahead of `ref`.
func gap_between(e: RaceEntry, ref: RaceEntry) -> float:
	return float(e.total - ref.total) * Track.STEP / maxf(ref.car.forward_speed, 25.0)


## Change of the gap over the last ~10 s as seen from the selected car: > 0 means e is pulling away, < 0 closing.
func gap_trend(e: RaceEntry) -> float:
	if e.gap_hist.size() < 4:
		return 0.0
	return e.gap_hist[e.gap_hist.size() - 1] - e.gap_hist[maxi(e.gap_hist.size() - 6, 0)]


## Does a car ahead of the player (or near it) deserve a radio mention?
func player_in_front_of(e: RaceEntry) -> bool:
	return player != null and absi(e.position - player.position) <= 2


func teammate_of(e: RaceEntry) -> RaceEntry:
	for o in entries:
		if o != e and o.team_name != "" and o.team_name == e.team_name:
			return o
	return null


## Team orders from the pit wall. kind: "hold" (do not attack your teammate), "swap" (the car ahead lets its teammate
## through), "free" (race freely). The driver may refuse: egos and bad chemistry make that likelier.
func team_order(e: RaceEntry, kind: String) -> void:
	var mate := teammate_of(e)
	if mate == null or e.retired or mate.retired:
		return
	if kind == "free":
		_free_race(e, mate)
		order_result.emit(e, "Free race: you can race each other, but keep it clean.", true)
		return
	var ahead := e if e.total >= mate.total else mate
	var behind := mate if ahead == e else e
	if kind == "protect" and absi(e.position - mate.position) != 1:
		order_result.emit(e, "Protect only works when your two cars run in consecutive positions.", false)
		return
	var giver := behind if (kind == "hold" or kind == "protect") else ahead      # who has to give way
	var chance := clampf(0.97 - giver.ego / 180.0 - maxf(0.0, 50.0 - giver.chem) / 150.0 + giver.teamwork / 400.0, 0.05, 0.98)
	giver.orders_given += 1
	if randf() <= chance:
		giver.orders_obeyed += 1
		if kind == "protect":
			e.hold_order = true
			mate.hold_order = true
			giver.protect = true
			order_result.emit(giver, "%s: copy, I'll keep them behind and protect %s." % [giver.name, ahead.name], true)
		elif kind == "hold":
			e.hold_order = true
			mate.hold_order = true
			order_result.emit(giver, "%s: understood, holding position." % giver.name, true)
		else:
			_free_race(e, mate)                         # a swap replaces any hold / protect order
			giver.let_by = behind if giver == ahead else ahead
			giver.let_by_t = 0.0
			order_result.emit(giver, "%s: okay, letting %s through." % [giver.name, giver.let_by.name], true)
	else:
		giver.orders_refused += 1
		order_result.emit(giver, "%s: no, I'm faster, I'm staying ahead!" % giver.name, false)
	if verbose:
		print("[order] %s -> %s: %s (chance %.0f%%)" % [kind, giver.name, "obeyed" if giver.let_by != null or giver.hold_order else "refused", chance * 100.0])


func _apply_orders(delta: float) -> void:
	for e in entries:
		if e.ai == null or e.retired:
			continue
		var mate := teammate_of(e)
		if mate == null or mate.retired:
			e.hold_order = false
			e.let_by = null
			e.protect = false
			e.ai.cover = null
			continue
		e.ai.cover = null
		if e.protect:
			e.ai.fight = minf(e.ai.fight, 0.985)           # the rear guard runs a touch slower and covers the car chasing
			var chaser: RaceEntry = null
			var best := 45.0
			for o in entries:
				if o != e and o != mate and not o.in_pit_sequence() and o.total < e.total:
					var gap_m := float(e.total - o.total) * Track.STEP
					if gap_m < best:
						best = gap_m
						chaser = o
			e.ai.cover = chaser
		if e.hold_order and e.total < mate.total and e.car.global_position.distance_to(mate.car.global_position) < 40.0:
			e.ai.fight = minf(e.ai.fight, 0.93)            # sit behind the teammate
		if e.let_by != null:
			e.let_by_t += delta
			var through := e.let_by.total > e.total + 6           # the teammate is clearly past (higher total = further ahead)
			if through or e.let_by_t > 90.0 or e.let_by.retired:
				if through:
					order_result.emit(e, "%s let %s through. Back to a free race." % [e.name, e.let_by.name], true)
				else:
					order_result.emit(e, "Swap called off. Back to a free race.", false)
				_free_race(e, mate)
			else:
				e.ai.fight = minf(e.ai.fight, 0.9)


## Clear every team order between two teammates.
func _free_race(e: RaceEntry, mate: RaceEntry) -> void:
	for x in [e, mate]:
		x.hold_order = false
		x.let_by = null
		x.protect = false


func add_penalty(e: RaceEntry, secs: float, points: int, reason: String) -> void:
	e.penalty += secs
	e.licence_points_lost += points
	e.penalties.append({"secs": secs, "points": points, "reason": reason, "case": randf_range(-0.15, 0.15), "appeal": ""})
	if verbose:
		print("[steward] %s +%.0fs %d pts: %s" % [e.name, secs, points, reason])
	penalty_given.emit(e, secs, points, reason)


## Track limits (three strikes = +5 s) and avoidable contact from behind (+5 s, 2 licence points).
func _stewards(delta: float) -> void:
	for e in entries:
		e._contact_cd = maxf(e._contact_cd - delta, 0.0)
		if e.finished or e.in_pit_sequence():
			e._offtrack_run = 0.0
			continue
		var on := track.lateral_distance(e.car.global_position, e.last_idx) < Track.WIDTH * 0.5 + 0.8
		if on:
			e._offtrack_run = 0.0
		else:
			var before := e._offtrack_run
			e._offtrack_run += delta
			if before < 1.0 and e._offtrack_run >= 1.0 and e.car.speed_kmh() > 40.0:
				e.limit_strikes += 1
				if e.limit_strikes % LIMITS_STRIKES == 0:
					add_penalty(e, 5.0, 1, "exceeding track limits")
				else:
					steward_warning.emit(e, "Track limits: warning %d of %d" % [e.limit_strikes % LIMITS_STRIKES, LIMITS_STRIKES])
	# Contact: the car behind is to blame (the human only).
	var p := player
	if p == null or not p.manual or p._contact_cd > 0.0:
		return
	var f := p.car.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var r := f.cross(Vector3.UP)
	for o in entries:
		if o == p or o.in_pit_sequence() or o.hidden:
			continue
		var rel := o.car.global_position - p.car.global_position
		var lon := rel.dot(f)
		if absf(rel.dot(r)) < 2.0 and lon > 0.0 and lon < 4.9:
			var closing := p.car.linear_velocity.dot(f) - o.car.linear_velocity.dot(f)
			if closing > 3.0:
				p._contact_cd = 8.0
				add_penalty(p, 5.0, 2, "causing a collision with %s" % o.name)
				return


func _go() -> void:
	state = State.RACING
	lights = 0
	race_time = 0.0
	for e in entries:
		e.car.locked = false
		e.lap_start = 0.0


func _update_progress(e: RaceEntry, n: int, delta: float) -> void:
	var idx := track.nearest_index_near(e.car.global_position, e.last_idx)
	var d := idx - e.last_idx
	if d > n / 2:
		d -= n
	elif d < -n / 2:
		d += n
	e.total += d
	e.last_idx = idx

	var surf: int = Track.Surface.TRACK if e.in_pit_sequence() else track.surface_at(e.car.global_position, idx)
	e.surface = surf
	var on_track := surf <= Track.Surface.KERB
	if not on_track and state == State.RACING:
		e.offtrack_time += delta

	# Tyres: load rises with cornering, braking and throttle.
	var racing := state == State.RACING or state == State.FINISHED
	# The drying line: after rain, the racing line dries first (slicks find grip there, wets overheat on it).
	var on_line := 0.0
	if dry_line > 0.0 and racing_line != null and racing_line.offsets.size() == n and not e.in_pit_sequence():
		var lat_off := (e.car.global_position - track.samples[idx]).dot(track.right_at(idx))
		on_line = clampf(1.0 - (absf(lat_off - racing_line.offsets[idx]) - 1.5) / 1.5, 0.0, 1.0) * dry_line
	var wet_here := weather.wetness * (1.0 - 0.5 * on_line)
	var grip_here := weather.grip + (1.0 - weather.grip) * 0.5 * on_line
	if racing:
		var lat := absf(e.car.forward_speed * e.car.angular_velocity.y)
		var load := clampf(0.35 + lat / 30.0 + e.car.brake_in * 0.2 + e.car.throttle_in * 0.1, 0.2, 1.6)
		if e.ai != null and not e.manual:
			load *= 1.0 + (e.ai.pace - 1.0) * 5.0     # pushing chews tyres, conserving saves them
		load *= Track.SURF_WEAR[surf]
		load *= e.wear_mult
		var front_share := clampf(0.5 + 0.25 * e.car.brake_in + 0.1 * minf(lat / 20.0, 1.0) - 0.2 * e.car.throttle_in, 0.2, 0.8)
		e._wear_dt += delta                       # tyre and brake models every other tick (cars staggered)
		if (_tick_n + e.tick_phase) % 2 == 0:
			e.tyres.update(e._wear_dt, load, wet_here, front_share)
			_update_brakes(e, e._wear_dt)
			e._wear_dt = 0.0
	# Surface: grass, gravel and sand cut grip and drag the car down; stones and dust cling to the tyres for a while afterwards.
	if surf >= Track.Surface.GRASS:
		e.dirt = maxf(e.dirt, 0.5 if surf == Track.Surface.GRASS else 1.0)
		if racing and Track.SURF_DRAG[surf] > 0.0:
			e.car.linear_velocity *= exp(-Track.SURF_DRAG[surf] * delta)
	else:
		e.dirt = move_toward(e.dirt, 0.0, delta / 6.0)
	var rubber_grip := 1.0 + 0.025 * rubber * (1.0 - weather.wetness) if surf <= Track.Surface.KERB else 1.0
	e.car.grip = e.tyres.grip_multiplier(wet_here, grip_here) * Track.SURF_GRIP[surf] * (1.0 - 0.12 * e.dirt) * e.car.grip_mult * (1.0 - 0.18 * e.damage) * rubber_grip
	if state == State.RACING and not e.retired and not e.finished and e.reliability > 0.0:
		_reliability(e, delta)
	if e.ai != null and not e.manual:
		_incident(e, delta)
	if e.manual:
		_impact(e, delta)
		if surf >= Track.Surface.GRAVEL and e.car.speed_kmh() > 120.0 and state == State.RACING and fmod(race_time, 1.5) < delta:
			damage_part(e, "floor", 0.04)

	var crossed := floori(float(e.total) / n)
	if racing and crossed > e.lap_count:
		e.lap_count = crossed
		if crossed == 0:
			e.lap_start = race_time             # crossed the line for the first time
			e.lap_log.append({"lap": 0, "t": race_time, "lt": -1.0, "wear": e.tyres.wear, "pos": e.position, "comp": e.tyres.compound})
		else:
			e.last_lap = race_time - e.lap_start
			e.lap_start = race_time
			if e.best_lap < 0.0 or e.last_lap < e.best_lap:
				e.best_lap = e.last_lap
			e.lap_log.append({"lap": crossed, "t": race_time, "lt": e.last_lap, "wear": e.tyres.wear, "pos": e.position, "comp": e.tyres.compound})
			lap_done.emit(e)
			if verbose:
				print("[lap] %-9s lap %d  %.2fs  %s %.0f%%" % [
					e.name, crossed, e.last_lap, TyreState.compound_letter(e.tyres.compound), e.tyres.wear * 100.0])
			if crossed >= laps and not e.finished:
				e.finished = true
				e.finish_time = race_time
				if e.manual:
					e.manual = false                  # the AI takes the car on its cool-down lap, so the player can watch the rest
				if not e.mandatory_done() and not no_pits:
					add_penalty(e, MANDATORY_PENALTY, 0, "not using two tyre compounds")
				finish_order.append(e)


# ------------------------------------------------------------------ pit stops

## Distance (m) from the car to the stop point along its heading; <= 0 means we're there/past it.
func box_distance(e: RaceEntry) -> float:
	var bp := e.pit_path[track.pit_box_path_index(e.box)]
	return (bp - e.car.global_position).dot(e.car.global_basis.z)


func _update_pit(e: RaceEntry, n: int, delta: float) -> void:
	if state == State.GRID or state == State.COUNTDOWN:
		return
	var entry_i := track.pit_entry_index()
	var back := (entry_i - e.last_idx + n) % n          # samples until the pit entry
	match e.pit_state:
		RaceEntry.Pit.NONE:
			if e.finished:
				return
			if e.pit_request and not e.tp_team and not e.tyre_chosen:
				e.next_compound = weather_compound(e, e.next_compound)   # a stop called in the dry becomes a stop for wets if the rain comes first
			if not e.manual and not e.tp_team:
				_ai_pit_decision(e, delta)
			elif e.tp_team and e.tp_auto:
				_tp_auto_pit(e, delta)
			elif e.tp_team:
				_sync_next_compound(e)
			if e.pit_request and back >= 1 and back <= APPROACH_SAMPLES:
				# Take over as LATE as possible: only once the distance left is what braking to the limiter needs
				# (plus a margin), so the driver keeps the car right up to the braking point.
				var v := maxf(e.car.forward_speed, 0.0)
				var need := (v * v - Track.PIT_LIMIT * Track.PIT_LIMIT) / (2.0 * AiDriver.A_BRAKE_PIT) + 25.0
				var dist_left := float(back) * Track.STEP
				if dist_left >= need * 0.85 and (dist_left <= need + 60.0 or not e.manual):
					e.pit_state = RaceEntry.Pit.APPROACH
					e.pit_clock = 0.0
		RaceEntry.Pit.APPROACH:
			e.pit_clock += delta
			if e.car.global_position.distance_to(e.pit_path[0]) < 14.0 or back > n / 2:
				e.pit_state = RaceEntry.Pit.IN_LANE
				e.pit_idx = 0
		RaceEntry.Pit.IN_LANE:
			e.pit_clock += delta
			_advance_pit_idx(e)
			var d := box_distance(e)
			var speed := maxf(e.car.forward_speed, 0.0)
			if (d <= 0.8 and speed < 3.0) or d < -2.0:
				e.pit_state = RaceEntry.Pit.SERVICE
				e.pit_timer = (STOP_TIME + randf_range(0.0, 0.5) + (1.5 if randf() < 0.1 else 0.0)) * e.pit_mult + 4.0 * e.damage   # a new nose takes time
				e.stop_len = e.pit_timer
				e.car.locked = true
				if verbose:
					print("[pit] %s stops at %.1fs (lap %d)" % [e.name, race_time, maxi(e.lap_count, 0) + 1])
		RaceEntry.Pit.SERVICE:
			e.pit_timer -= delta
			if e.pit_timer <= 0.0:
				e.tyres = _new_tyres(e.next_compound, 0.6 if overtake_mode == "drs" else 0.4)   # blankets in F1/F2; F3 and karts fit them cold
				repair(e)
				if e.failure == "puncture":
					e.failure = ""
				e.compounds_used.append(e.next_compound)
				e.pit_stops += 1
				e.stop_times.append(e.stop_len)
				e.car.locked = false
				e.pit_state = RaceEntry.Pit.EXITING
				if not e.manual and randf() < 0.04:
					add_penalty(e, 5.0, 0, "unsafe release in the pit lane")
		RaceEntry.Pit.EXITING:
			e.pit_clock += delta
			_advance_pit_idx(e)
			if e.pit_idx >= e.pit_path.size() - 3:
				e.pit_state = RaceEntry.Pit.NONE
				e.pit_request = false
				e.tyre_chosen = false
	# Safety net: a car stuck in the sequence is released.
	if e.pit_state != RaceEntry.Pit.NONE and e.pit_state != RaceEntry.Pit.SERVICE and e.pit_clock > 90.0:
		e.pit_state = RaceEntry.Pit.NONE
		e.pit_request = false


func _advance_pit_idx(e: RaceEntry) -> void:
	var best := e.pit_idx
	var best_d := INF
	for j in range(e.pit_idx, mini(e.pit_idx + 5, e.pit_path.size())):
		var d := e.pit_path[j].distance_squared_to(e.car.global_position)
		if d < best_d:
			best_d = d
			best = j
	e.pit_idx = best


func _ai_pit_decision(e: RaceEntry, delta: float) -> void:
	if e.pit_request or no_pits:
		return
	if sc_state == 1 and e.tyres.wear > 0.3 and laps - maxi(e.lap_count, 0) >= 2 and randf() < 0.6 * delta:      # a cheap stop under the safety car
		request_pit(e, TyreState.Compound.HARD if e.tyres.compound != TyreState.Compound.HARD else TyreState.Compound.MEDIUM)
		return
	if e.damage >= 0.3 and e.pit_state == RaceEntry.Pit.NONE and laps - maxi(e.lap_count, 0) >= 2:
		request_pit(e, TyreState.Compound.HARD if e.tyres.compound != TyreState.Compound.HARD else TyreState.Compound.MEDIUM)
		return
	var wet := weather.wetness
	var cur := e.tyres.compound
	var laps_left := laps - maxi(e.lap_count, 0)
	var want_wets := wet >= e.ai_wet_threshold and cur != TyreState.Compound.WET
	var want_slicks := wet < 0.2 and cur == TyreState.Compound.WET
	if want_wets or want_slicks:
		e.react_t += delta                              # teams don't all react at once
		if e.react_t >= e.ai_reaction:
			if want_wets:
				request_pit(e, TyreState.Compound.WET)
			else:
				request_pit(e, TyreState.Compound.HARD if laps_left <= 2 else TyreState.Compound.MEDIUM)
	else:
		e.react_t = 0.0
		if cur != TyreState.Compound.WET and wet < 0.3 and laps_left >= 1:
			var must := not e.mandatory_done()
			if (must and (e.tyres.wear >= e.ai_pit_wear or laps_left <= 2)) or e.tyres.wear >= 0.9:
				var next := TyreState.Compound.HARD
				if cur == TyreState.Compound.HARD:
					next = TyreState.Compound.SOFT if laps_left <= 2 else TyreState.Compound.MEDIUM
				elif cur == TyreState.Compound.MEDIUM and laps_left <= 2:
					next = TyreState.Compound.SOFT
				request_pit(e, next)


# ------------------------------------------------- Team Principal: automatic strategy

const WETS_AT := 0.45       # wetness where wets become quicker than slicks
const SLICKS_AT := 0.36     # ... and where slicks are quicker again (a little hysteresis)


func laps_left(e: RaceEntry) -> int:
	return laps - maxi(e.lap_count, 0)


## The tyre the conditions call for right now: wets in the rain, otherwise the planned set, or a set that lasts the distance.
func auto_compound(e: RaceEntry) -> int:
	var wet := weather.wetness
	if wet >= WETS_AT or (wet >= SLICKS_AT and e.tyres.compound == TyreState.Compound.WET):
		return TyreState.Compound.WET
	if weather.heading() >= WeatherSystem.Type.RAIN and wet >= 0.2:
		return TyreState.Compound.WET                 # rain is falling and the track is getting wetter
	var nxt := _planned_stop(e)
	if not nxt.is_empty():
		return int(nxt["tyre"])
	var c := StrategyAdvisor.tyre_for_stint(laps_left(e), laps, e.wear_mult)
	if not e.mandatory_done() and c == e.tyres.compound:
		c = TyreState.Compound.SOFT if c != TyreState.Compound.SOFT else TyreState.Compound.MEDIUM
	return c


## The next fixed-lap (tyre) stop of the plan that has not been made yet ({} = none).
func _planned_stop(e: RaceEntry) -> Dictionary:
	var done := e.pit_stops - int(e.tp_plan.get("other_stops", 0))
	var k := 0
	for st in e.tp_plan.get("stops", []):
		if String(st.get("why", "tyres")) != "tyres":
			continue
		if k >= done:
			return st
		k += 1
	return {}


## Keep the next set in step with the conditions unless the principal picked one by hand (also for a stop that is
## already called: rain arriving before the car reaches the pit entry turns the planned slicks into wets).
func _sync_next_compound(e: RaceEntry) -> void:
	if not e.tyre_chosen and e.pit_state == RaceEntry.Pit.NONE:
		e.next_compound = auto_compound(e)


## Weather correction for a stop the driver (or his engineer) planned: wets once it rains, slicks once it is dry.
func weather_compound(e: RaceEntry, planned: int) -> int:
	var wet := weather.wetness
	if (wet >= WETS_AT or (weather.heading() >= WeatherSystem.Type.RAIN and wet >= 0.2)) and planned != TyreState.Compound.WET:
		return TyreState.Compound.WET
	if wet < SLICKS_AT and planned == TyreState.Compound.WET and weather.heading() <= WeatherSystem.Type.OVERCAST:
		return StrategyAdvisor.tyre_for_stint(laps_left(e), laps, e.wear_mult)
	return planned


## A principal's car on automatic strategy: box for the weather (quickly: the pit wall watches the radar), for the planned
## stops, for damage and for tyres past the cliff. The principal can still call or cancel any stop by hand.
func _tp_auto_pit(e: RaceEntry, delta: float) -> void:
	_sync_next_compound(e)
	if e.pit_request or e.retired or state != State.RACING:
		return
	var lap_now := maxi(e.lap_count, 0) + 1
	if lap_now == e.auto_skip_lap:
		return
	var left := laps_left(e)
	var wet := weather.wetness
	var on_wets := e.tyres.compound == TyreState.Compound.WET
	# Last pit entry before the crossover? Then box now rather than lose a whole lap on the wrong tyres.
	var n := track.samples.size()
	var near_entry := float((track.pit_entry_index() - e.last_idx + n) % n) * Track.STEP < 700.0
	var rain_coming := weather.heading() >= WeatherSystem.Type.RAIN
	var drying := weather.heading() <= WeatherSystem.Type.OVERCAST
	var want_wets := not on_wets and (wet >= WETS_AT or (rain_coming and wet >= 0.22 and near_entry))
	var want_slicks := on_wets and drying and left >= 2 and (wet < SLICKS_AT or (wet < 0.46 and near_entry))
	if want_wets or want_slicks:
		e.weather_stop_t += delta
		if e.weather_stop_t >= 1.5 and left >= 1:
			_off_plan(e)
			var c := TyreState.Compound.WET if want_wets else StrategyAdvisor.tyre_for_stint(left, laps, e.wear_mult)
			request_pit(e, c)
			auto_call.emit(e, "Rain: boxing for wets." if want_wets else "Track drying: boxing for %ss." % TyreState.compound_name(c).to_lower())
		return
	e.weather_stop_t = 0.0
	if on_wets:
		return
	if e.damage >= 0.3 and left >= 2:
		_off_plan(e)
		request_pit(e, auto_compound(e))
		auto_call.emit(e, "Damage: boxing for repairs.")
		return
	var st := _planned_stop(e)
	if not st.is_empty() and lap_now >= int(st["lap"]) and left >= 1:
		request_pit(e, int(st["tyre"]))
		auto_call.emit(e, "Planned stop: boxing for %ss." % TyreState.compound_name(int(st["tyre"])).to_lower())
		return
	if e.tyres.wear >= 0.84 and left >= 2:
		_off_plan(e)
		request_pit(e, auto_compound(e))
		auto_call.emit(e, "Tyres are finished: boxing.")
		return
	if sc_state == 1 and e.tyres.wear > 0.35 and left >= 3 and randf() < 0.5 * delta:
		_off_plan(e)
		var c := StrategyAdvisor.tyre_for_stint(left, laps, e.wear_mult)
		if not e.mandatory_done() and c == e.tyres.compound:
			c = TyreState.Compound.MEDIUM if c != TyreState.Compound.MEDIUM else TyreState.Compound.HARD
		request_pit(e, c)
		auto_call.emit(e, "Safety car: a cheap stop.")


## A stop outside the plan (weather, damage, safety car): from here on the car runs to the flag on what it fits,
## unless the remaining planned stop is still needed for the tyres to last.
func _off_plan(e: RaceEntry) -> void:
	e.tp_plan["other_stops"] = int(e.tp_plan.get("other_stops", 0)) + 1
	e.tp_plan["stops"] = []


## Use a plan (or turn automatic strategy off). Before the start this also fits the plan's starting tyres.
func set_auto(e: RaceEntry, on: bool, plan := {}) -> void:
	if not plan.is_empty():
		e.tp_plan = plan.duplicate(true)
	e.tp_auto = on and not e.tp_plan.is_empty()
	if e.tp_auto and (state == State.GRID or state == State.COUNTDOWN) and weather.wetness < 0.5:
		select_tyre(e, int(e.tp_plan.get("start", TyreState.Compound.MEDIUM)))
	e.tyre_chosen = false


# ----------------------------------------------------------- penalty appeals

## Odds that the stewards overturn a penalty on appeal, by offence (plus the case's own strength).
const APPEAL_ODDS := {"exceeding track limits": 0.18, "causing a collision": 0.42, "colliding with teammate": 0.3,
	"speeding under the safety car": 0.2, "unsafe release": 0.38, "forcing": 0.46, "not using two tyre compounds": 0.0}
const APPEAL_TIME := 22.0   # seconds the stewards take to look at the video


static func appeal_base(reason: String) -> float:
	for k: String in APPEAL_ODDS:
		if reason.begins_with(k):
			return APPEAL_ODDS[k]
	return 0.3


## Chance the appeal of penalty `i` succeeds (shown on the pit wall). 0 = cannot be appealed.
func appeal_chance(e: RaceEntry, i: int) -> float:
	var p: Dictionary = e.penalties[i]
	var b := appeal_base(String(p["reason"]))
	if b <= 0.0:
		return 0.0
	return clampf(b + float(p.get("case", 0.0)), 0.05, 0.85)


func can_appeal(e: RaceEntry, i: int) -> bool:
	return i >= 0 and i < e.penalties.size() and String(e.penalties[i].get("appeal", "")) == "" and appeal_chance(e, i) > 0.0


## The last penalty of this car that can still be appealed (-1 = none).
func appealable(e: RaceEntry) -> int:
	for i in range(e.penalties.size() - 1, -1, -1):
		if can_appeal(e, i):
			return i
	return -1


func pending_appeal(e: RaceEntry) -> bool:
	for p in e.penalties:
		if String(p.get("appeal", "")) == "pending":
			return true
	return false


func appeal(e: RaceEntry, i: int) -> void:
	if not can_appeal(e, i):
		return
	var p: Dictionary = e.penalties[i]
	p["appeal"] = "pending"
	p["appeal_at"] = race_time + APPEAL_TIME * randf_range(0.7, 1.3)
	appeal_result.emit(e, "Appeal lodged: the stewards are reviewing %s's %d-second penalty." % [e.name, int(p["secs"])], 0)


func _update_appeals(force := false) -> void:
	for e in entries:
		for i in e.penalties.size():
			var p: Dictionary = e.penalties[i]
			if String(p.get("appeal", "")) == "pending" and (force or race_time >= float(p["appeal_at"])):
				var won := randf() < appeal_chance(e, i)
				p["appeal"] = "won" if won else "lost"
				if won:
					e.penalty = maxf(e.penalty - float(p["secs"]), 0.0)
					e.licence_points_lost = maxi(e.licence_points_lost - int(p["points"]), 0)
					e.appeals_won += 1
					appeal_result.emit(e, "Stewards: appeal upheld. %s's %d-second penalty is withdrawn." % [e.name, int(p["secs"])], 1)
				else:
					e.appeals_lost += 1
					appeal_result.emit(e, "Stewards: appeal rejected. %s keeps the %d seconds%s." % [e.name, int(p["secs"]), " and the team is fined" if e.tp_team else ""], 2)


## Incidents the stewards look at for every car (the AI included): forcing a rival off in a close fight.
## (Unsafe releases are judged when a car leaves its box.)
func _investigations(delta: float) -> void:
	for i in range(1, order.size()):
		var a := order[i - 1]
		var b := order[i]
		if a.in_pit_sequence() or b.in_pit_sequence() or a.finished or b.finished or a.hidden or b.hidden or a.manual:
			continue
		if a.total - b.total <= 2 and a.car.forward_speed > 30.0 and randf() < 0.0012 * delta * (0.6 + a.ego / 100.0):
			add_penalty(a, 5.0, 1, "forcing %s off the track" % b.name)


# ----------------------------------------------------------- player-facing API

func request_pit(e: RaceEntry, compound: int) -> void:
	if no_pits:
		return
	e.pit_request = true
	e.next_compound = compound


func toggle_pit(e: RaceEntry) -> void:
	if e.pit_state != RaceEntry.Pit.NONE or e.finished or no_pits:
		return  # already committed
	e.pit_request = not e.pit_request
	if e.pit_request and not e.tyre_chosen:
		# No set picked by hand: the right one for the conditions (wets in the rain). The principal's cars use the whole
		# automatic logic; a driver keeps his engineer's planned set unless the weather says otherwise.
		e.next_compound = auto_compound(e) if e.tp_team else weather_compound(e, e.next_compound)
	elif not e.pit_request and e.tp_auto:
		e.auto_skip_lap = maxi(e.lap_count, 0) + 1  # cancelled: the automatic strategy waits a lap before calling again


## Before the start this changes the fitted tyres; during the race it picks the next set.
func select_tyre(e: RaceEntry, compound: int) -> void:
	if state == State.GRID or state == State.COUNTDOWN:
		e.tyres = _new_tyres(compound, 0.5)
		e.compounds_used = [compound]
	else:
		e.next_compound = compound
		e.tyre_chosen = true


func cycle_tyre(e: RaceEntry) -> void:
	var cur := e.tyres.compound if (state == State.GRID or state == State.COUNTDOWN) else e.next_compound
	select_tyre(e, (cur + 1) % TyreState.DATA.size())


# ------------------------------------------------------------ part damage

const PART_W := {"front_wing": 0.45, "rear_wing": 0.25, "floor": 0.30, "suspension": 0.30, "tyre": 0.25}
const PART_NAMES := {"front_wing": "front wing", "rear_wing": "rear wing", "floor": "floor", "suspension": "suspension", "tyre": "tyres"}


## Damage one part (0..1 each). The total in `damage` feeds grip, pit-stop time, AI pit calls and failure stress; the car's aero uses the parts.
func damage_part(e: RaceEntry, part: String, amount: float) -> void:
	e.parts[part] = minf(float(e.parts.get(part, 0.0)) + amount, 1.0)
	if part == "suspension":
		e.susp_side = 1.0 if randf() < 0.5 else -1.0
	_recalc_damage(e)
	car_damaged.emit(e, part, float(e.parts[part]), "%s: %s damage" % [e.name, PART_NAMES.get(part, part)])
	if verbose:
		print("[damage] %s %s +%.2f (now %.2f, total %.2f)" % [e.name, part, amount, e.parts[part], e.damage])


func _recalc_damage(e: RaceEntry) -> void:
	var d := 0.0
	for k in e.parts:
		d += float(e.parts[k]) * float(PART_W.get(k, 0.3))
	e.damage = minf(d, 1.0)
	var c := e.car
	c.dmg_fw = float(e.parts["front_wing"])
	c.dmg_rw = float(e.parts["rear_wing"])
	c.dmg_floor = float(e.parts["floor"])
	c.dmg_susp = float(e.parts["suspension"]) * e.susp_side


func repair(e: RaceEntry) -> void:
	for k in e.parts:
		e.parts[k] = 0.0
	e.damage = 0.0
	_recalc_damage(e)


## One line per damaged part, worst first (for the strategy card and radio).
func damage_report(e: RaceEntry) -> Array[String]:
	var rows: Array = []
	for k in e.parts:
		if float(e.parts[k]) > 0.02:
			rows.append([k, float(e.parts[k])])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	var out: Array[String] = []
	for r in rows:
		out.append("%s %d%%" % [PART_NAMES.get(r[0], r[0]), int(float(r[1]) * 100.0)])
	return out


## The human's car: a sudden loss of speed next to another car is a hit. Where the other car is decides which part breaks.
func _impact(e: RaceEntry, delta: float) -> void:
	var v := e.car.linear_velocity
	e.impact_cd = maxf(e.impact_cd - delta, 0.0)
	var jolt := (e.last_vel - v).length()
	e.last_vel = v
	if state != State.RACING or e.impact_cd > 0.0 or e.in_pit_sequence() or jolt < 6.0:
		return
	var part := ""
	for o in entries:
		if o == e or o.in_pit_sequence():
			continue
		var rel := e.car.to_local(o.car.global_position)
		if rel.length() < 6.5:
			if rel.z > 1.5 and absf(rel.x) < 1.8:
				part = "front_wing"
			elif rel.z < -1.5 and absf(rel.x) < 1.8:
				part = "rear_wing"
			else:
				part = "floor" if randf() < 0.6 else "suspension"
			break
	if part == "":
		return
	e.impact_cd = 1.5
	damage_part(e, part, clampf(jolt / 24.0, 0.12, 0.8))


# ------------------------------------------------------------ incidents, flags and the safety car

const SC_SPEED := 36.0          # m/s behind the safety car
const SC_LIMIT := 1.5           # speed limit as a multiple of that (catching up to the queue is allowed)
const INCIDENT_BASE := 0.07     # chance per race that an AI car has an incident
var sc_state := 0               # 0 none, 1 safety car out, 2 coming in this lap
var sc_total := 0.0             # the safety car's progress in samples (like RaceEntry.total)
var sc_speed := 0.0
var sc_node: Node3D
var sc_count := 0
var sc_since := 0.0
var sc_len := 45.0
var sc_end_lap := 0
var yellow_zones: Array[Dictionary] = []     # {from, to (sample indices), until}
var _sc_spent := 0.0


## Random incidents for the AI cars: front-wing damage, a spin, or a crash that ends their race.
func _incident(e: RaceEntry, delta: float) -> void:
	if e.spin_t > 0.0:
		e.spin_t -= delta
	if e.ai != null and e.failure != "gearbox":
		e.ai.limp = 0.6 if e.spin_t > 0.0 else 1.0
	if state != State.RACING or e.manual or e.retired or e.finished or e.in_pit_sequence() or race_time < 10.0:
		return
	var dur := maxf(float(laps) * 80.0, 120.0)
	if randf() >= INCIDENT_BASE * (1.35 - e.ai.skill) / dur * delta:
		return
	var x := randf()
	if x < 0.5:
		damage_part(e, "front_wing", randf_range(0.25, 0.6))
		incident.emit(e, "%s clipped a rival and has front wing damage." % e.name)
	elif x < 0.8:
		e.spin_t = 4.0
		e.car.linear_velocity *= 0.35
		incident.emit(e, "%s has spun and lost time." % e.name)
	else:
		damage_part(e, "front_wing", 1.0)
		force_failure(e, "crash")


func _on_stopped(e: RaceEntry) -> void:
	e.retired_at = race_time
	yellow_zones.append({"from": e.last_idx - 28, "to": e.last_idx + 6, "until": race_time + 60.0, "who": e})
	flag_changed.emit("YELLOW", "Yellow flag: %s is stopped on the track." % e.name)
	var leader := order[0] if not order.is_empty() else null
	if sc_state == 0 and sc_count < 2 and race_time > 15.0 and leader != null and laps - maxi(leader.lap_count, 0) >= 2 and randf() < 0.8:
		_deploy_sc(leader, "%s is stopped on the circuit." % e.name)


func _deploy_sc(leader: RaceEntry, why: String) -> void:
	sc_state = 1
	sc_count += 1
	sc_since = 0.0
	sc_len = randf_range(38.0, 60.0)
	sc_total = float(leader.total) + 12.0
	sc_speed = maxf(leader.car.forward_speed, SC_SPEED)
	if sc_node == null:
		sc_node = Node3D.new()
		var parts := CarModel.build(sc_node, Color(1.0, 0.82, 0.05), Car.WHEEL_POS)
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.9, 0.12, 0.3)
		bar.mesh = bm
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(1.0, 0.5, 0.0)
		bmat.emission_enabled = true
		bmat.emission = Color(1.0, 0.45, 0.0)
		bar.material_override = bmat
		bar.position = Vector3(0, 0.78, -0.4)
		sc_node.add_child(bar)
		add_child(sc_node)
		parts.clear()
	sc_node.visible = true
	flag_changed.emit("SC", "Safety car deployed: %s" % why)
	if verbose:
		print("[safety car] deployed at %.1fs: %s" % [race_time, why])


func _update_flags(delta: float) -> void:
	for i in range(yellow_zones.size() - 1, -1, -1):
		if race_time > float(yellow_zones[i]["until"]):
			yellow_zones.remove_at(i)
	# Marshals clear stopped cars after a while.
	for e in entries:
		if e.retired and not e.cleared and race_time - e.retired_at > 20.0 and e.retired_at > 0.0:
			e.cleared = true
			var side := 1.0 if randf() < 0.5 else -1.0
			e.car.global_position = track.samples[e.last_idx] + track.right_at(e.last_idx) * side * (Track.WIDTH * 0.5 + 14.0) + Vector3(0, 0.5, 0)
			e.car.reset_dynamics()
	for e in entries:                                # slow down through a yellow-flag sector
		if e.ai != null:
			e.ai.yellow = 1.0
			for z in yellow_zones:
				if z["who"] != e and _in_zone(e.last_idx, z):
					e.ai.yellow = 0.8
	if sc_state == 0:
		return
	var n := track.samples.size()
	sc_since += delta
	var step_m := Track.STEP
	sc_speed = move_toward(sc_speed, SC_SPEED, 7.0 * delta)
	if sc_state == 2:
		sc_speed = SC_SPEED * 1.15
	sc_total += sc_speed * delta / step_m
	var idx := int(floor(sc_total)) % n
	var f: float = sc_total - floor(sc_total)
	var p0 := track.samples[(idx + n) % n]
	var p1 := track.samples[(idx + 1) % n]
	sc_node.global_position = p0.lerp(p1, f) + Vector3(0, 0.38, 0)
	sc_node.global_basis = Car.facing((p1 - p0).normalized())
	var leader := order[0]
	if sc_state == 1 and sc_since > sc_len and not leader.in_pit_sequence():
		sc_state = 2
		sc_end_lap = leader.lap_count
		flag_changed.emit("SC_IN", "Safety car in this lap.")
	if sc_state == 2:
		if (idx + n) % n >= track.pit_entry_index() or leader.lap_count > sc_end_lap:
			sc_node.visible = false
		if leader.lap_count > sc_end_lap:
			sc_state = 0
			flag_changed.emit("GREEN", "Green flag: racing resumes.")
			if verbose:
				print("[safety car] ends at %.1fs" % race_time)
	_sc_rules(delta)


func _in_zone(idx: int, z: Dictionary) -> bool:
	var n := track.samples.size()
	var rel := ((idx - int(z["from"])) % n + n) % n
	return rel <= int(z["to"]) - int(z["from"])


## Under the safety car: the speed to hold for this car (it opens or closes the gap to the car ahead, never passes it).
func sc_cap_for(e: RaceEntry) -> float:
	if sc_state == 0:
		return INF
	var ahead_total := sc_total
	if e.position > 1:
		ahead_total = float(order[e.position - 2].total)
	var dist := (ahead_total - float(e.total)) * Track.STEP
	return SC_SPEED * clampf(0.75 + (dist - 18.0) / 60.0, 0.6, 1.45)


## Distance in samples to the next yellow-flag sector ahead of `idx` (-1 if none within 200 samples), and whether we are inside one.
func yellow_ahead(idx: int) -> Dictionary:
	var n := track.samples.size()
	for z in yellow_zones:
		var rel := ((int(z["from"]) - idx) % n + n) % n
		if _in_zone(idx, z):
			return {"inside": true, "dist": 0}
		if rel < 200:
			return {"inside": false, "dist": rel}
	return {}


## The human must keep to the safety-car pace: five seconds over the limit costs a time penalty.
func _sc_rules(delta: float) -> void:
	var p := player
	if p == null or sc_state != 1 or p.in_pit_sequence() or p.finished:
		return
	p.sc_over = maxf(p.sc_over + delta * (1.0 if p.car.speed_kmh() / 3.6 > SC_SPEED * SC_LIMIT else -2.0), 0.0)
	if p.sc_over > 2.5:
		p.sc_over = 0.0
		add_penalty(p, 5.0, 0, "speeding under the safety car")


# ------------------------------------------------------------------- standings

func _standings() -> Array[RaceEntry]:
	var arr: Array[RaceEntry] = entries.filter(func(x: RaceEntry) -> bool: return not x.hidden)
	arr.sort_custom(func(a: RaceEntry, b: RaceEntry) -> bool:
		if a.finished != b.finished:
			return a.finished
		if a.finished:
			return a.finish_time + a.penalty < b.finish_time + b.penalty
		return a.total > b.total)
	for i in arr.size():
		arr[i].position = i + 1
	return arr


## The race is called (everyone has had time to finish after the winner): cars still running are classified where they
## are on track, with the time they would have taken to the line, so they score points like everyone else.
## After the player's flag: don't wait for the rest of the field, classify every car still running from its pace now.
func can_simulate_to_end() -> bool:
	return state == State.RACING and not solo and (player.finished or (player.retired and not finish_order.is_empty()))


func simulate_to_end() -> void:
	if can_simulate_to_end():
		_since_player_finish = call_after + 1.0       # the next tick calls the race (appeals ruled on, the rest classified)


func _classify_running() -> void:
	var n := track.samples.size()
	var goal := laps * n
	for e in _standings():
		if e.finished or e.retired or e.hidden:
			continue
		var left_m := float(maxi(goal - e.total, 0)) * Track.STEP
		var avg := clampf(float(maxi(e.total, 1)) * Track.STEP / maxf(race_time, 1.0), 20.0, 90.0)
		if e.last_lap > 0.0:      # the current pace counts for more than the race average (which includes the start and the stops)
			avg = clampf(0.35 * avg + 0.65 * float(n) * Track.STEP / e.last_lap, 20.0, 90.0)
		e.finished = true
		e.classified_running = true
		e.finish_time = race_time + left_m / avg
		finish_order.append(e)
		if verbose:
			print("[classify] %s still running: classified at %.1fs" % [e.name, e.finish_time])
	order = _standings()


## Estimated gap to the leader in seconds.
func gap_to_leader(e: RaceEntry) -> float:
	var leader := order[0]
	return float(leader.total - e.total) * Track.STEP / maxf(e.car.forward_speed, 25.0)


func reset_to_track(e: RaceEntry) -> void:
	e.resets += 1
	if verbose:
		print("[reset] %s at %.1fs lap %d idx %d pit %d spd %.1f up %.2f" % [
			e.name, race_time, maxi(e.lap_count, 0) + 1, e.last_idx, e.pit_state, e.car.forward_speed, e.car.global_basis.y.y])
	var pos: Vector3
	var dir: Vector3
	if e.pit_state == RaceEntry.Pit.IN_LANE or e.pit_state == RaceEntry.Pit.EXITING:
		# Back onto the pit-lane line.
		var i := clampi(e.pit_idx, 0, e.pit_path.size() - 2)
		pos = e.pit_path[i]
		dir = (e.pit_path[i + 1] - e.pit_path[i]).normalized()
	else:
		# Put the car on the centre line a little BEHIND where it is, facing the right way, with some speed. The road point
		# is searched for around the car itself (a long trip across the grass can leave the progress marker behind).
		var n := track.samples.size()
		var near_i := track.nearest_index_near(e.car.global_position, e.last_idx, 40)
		var back_i := (near_i - 5 + n) % n
		pos = track.samples[back_i]
		dir = track.tangent_at(back_i)
		e.pit_state = RaceEntry.Pit.NONE            # an aborted pit entry is retried next lap
	_place(e, pos, dir)
	e.reset_grace = 0.8
	e.reset_check = 0.5


## Teleport a car: through the physics server too, so nothing from the last physics step can put the old position back.
func _place(e: RaceEntry, pos: Vector3, dir: Vector3) -> void:
	var xf := Transform3D(Car.facing(dir), pos + Vector3(0, 0.8, 0))
	e.car.reset_dynamics()
	e.car.global_transform = xf
	PhysicsServer3D.body_set_state(e.car.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
	PhysicsServer3D.body_set_state(e.car.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(e.car.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, dir * 12.0)
	e.car.linear_velocity = dir * 12.0
	e.ghost_t = 2.5                                   # don't land on top of someone
	e.last_idx = track.nearest_index_near(pos, e.last_idx, 40)


## Half a second after a reset: if the car is still off the road (and not in the pit lane), put it back on the centre line.
func _check_reset(e: RaceEntry, delta: float) -> void:
	e.reset_grace = maxf(e.reset_grace - delta, 0.0)
	if e.reset_check <= 0.0:
		return
	e.reset_check -= delta
	if e.reset_check > 0.0 or e.in_pit_sequence():
		return
	if track.surface_at(e.car.global_position, e.last_idx) > Track.Surface.KERB:
		var n := track.samples.size()
		var i := (e.last_idx - 2 + n) % n
		if verbose:
			print("[reset] %s still off the road after a reset: placing again" % e.name)
		_place(e, track.samples[i], track.tangent_at(i))
		e.reset_grace = 0.8


func is_racing() -> bool:
	return state == State.RACING or state == State.FINISHED


func _print_results() -> void:
	print("=== RESULTS (%d laps) ===" % laps)
	for e in order:
		var used := ""
		for c in e.compounds_used:
			used += TyreState.compound_letter(c)
		print("P%d %-10s %s%s  best %.2fs  stops %d (%s)  offtrack %.1fs  resets %d  craft %d/%d/%d  p2p %d" % [
			e.position, e.name, ("%.2fs" % e.finish_time) if e.finished else "DNF",
			(" +%.0fs pen" % e.penalty) if e.penalty > 0.0 else "",
			e.best_lap, e.pit_stops, used, e.offtrack_time, e.resets,
			e.ai.dives if e.ai else 0, e.ai.defends if e.ai else 0, e.ai.mistakes if e.ai else 0, e.p2p_left])
	print("overtake mode %s, DRS zones %s, position changes %d, rubber %.2f, dry line %.2f" % [overtake_mode, drs_zones, position_changes, rubber, dry_line])
	print("brakes max: %s" % ", ".join(order.map(func(e: RaceEntry) -> String: return "%s %d" % [e.name, int(e.brake_max)])))
	print("tyres now: %s" % ", ".join(order.map(func(e: RaceEntry) -> String: return "%s F%d R%d" % [e.name, TyreState.celsius(e.tyres.temp_f), TyreState.celsius(e.tyres.temp_r)])))
