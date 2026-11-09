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
var wear_scale := 1.0


func _new_tyres(compound: int, temp: float) -> TyreState:
	var t := TyreState.new(compound, temp)
	t.wear_scale = wear_scale
	return t


func _default_grid() -> Array[Dictionary]:
	var g: Array[Dictionary] = []
	for s in GRID_SIZE:
		g.append({"name": DRIVERS[s], "color": COLORS[s], "is_player": s == PLAYER_SLOT, "team": "",
			"ai_skill": 1.0 if s == PLAYER_SLOT else clampf(0.97 - s * 0.012 + randf_range(-0.01, 0.01), 0.8, 1.0),
			"power": 1.0, "grip": 1.0, "downforce": 1.0})
	return g


func _ready() -> void:
	var n := track.samples.size()
	wear_scale = clampf(1.5 * float(Circuits.laps_for(track.circuit_idx, 5, 0)) / float(maxi(laps, 1)), 0.05, 1.0)
	var specs := grid if not grid.is_empty() else _default_grid()
	for s in specs.size():
		var spec: Dictionary = specs[s]
		if solo and not spec["is_player"]:
			continue
		var e := RaceEntry.new()
		e.is_player = spec["is_player"]
		e.manual = e.is_player and not player_ai and not spec.get("ai_controlled", false)
		e.tp_team = spec.get("tp", false)
		e.pit_mult = float(spec.get("pit_mult", 1.0))
		e.wear_mult = float(spec.get("wear_mult", 1.0))
		e.chem = float(spec.get("chem", 100.0))
		e.team_name = String(spec.get("team", ""))
		e.reliability = float(spec.get("reliability", 0.0))
		e.ego = float(spec.get("ego", 50.0))
		e.teamwork = float(spec.get("teamwork", 50.0))
		e.name = spec["name"]
		e.box = s
		var idx := (n - 2 * (s + 1)) % n                 # 8 m between grid slots
		var lat := -3.0 if s % 2 == 0 else 3.0
		var car := Car.new()
		car.body_color = spec["color"]
		car.apply_spec(spec["power"], spec["grip"], spec["downforce"])
		if e.is_player and setup != null:
			car.apply_setup(setup)
		car.locked = true
		car.ai_ghosting = not e.is_player or e.tp_team
		car.transform = Transform3D(
			Car.facing(track.tangent_at(idx)),
			track.samples[idx] + track.right_at(idx) * lat + Vector3(0, 0.8, 0))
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
		track.add_pit_box(s, spec["color"])

		var ai := AiDriver.new()
		ai.car = car
		ai.track = track
		ai.entry = e
		ai.race = self
		ai.skill = spec["ai_skill"]
		ai.lane = randf_range(-2.5, 2.5)
		e.ai = ai
		add_child(ai)

		if e.is_player:
			player = e
		entries.append(e)
	order = entries.duplicate()


func _pick_start_compound(e: RaceEntry) -> int:
	if weather.wetness >= 0.5:
		return TyreState.Compound.WET
	if e.is_player:
		return int(strategy.get("start", TyreState.Compound.MEDIUM))
	var r := randf()
	if r < 0.35:
		return TyreState.Compound.SOFT
	return TyreState.Compound.MEDIUM if r < 0.7 else TyreState.Compound.HARD


func _physics_process(delta: float) -> void:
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
	for e in entries:
		_update_progress(e, n, delta)
		_update_pit(e, n, delta)
	order = _standings()
	if is_racing():
		_update_tow()
		_stewards(delta)
		_teammate_fights(delta)
		_apply_orders(delta)
		_sample_gaps(delta)
	if state == State.RACING and (player.finished or (player.retired and not finish_order.is_empty())):
		_since_player_finish += delta
		if finish_order.size() + _retired_count() >= entries.size() or _since_player_finish > 45.0:
			state = State.FINISHED
			if verbose:
				_print_results()


signal penalty_given(entry: RaceEntry, secs: float, points: int, reason: String)
signal steward_warning(entry: RaceEntry, text: String)
signal team_clash(a: RaceEntry, b: RaceEntry, text: String)
signal car_failed(e: RaceEntry, kind: String, text: String)
signal car_damaged(e: RaceEntry, text: String)
signal order_result(e: RaceEntry, text: String, obeyed: bool)
signal lap_done(e: RaceEntry)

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
			if o == e or o.in_pit_sequence():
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
## (both lose speed and the car behind takes a time penalty). The AI cars ghost through each other, so the touch is staged.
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
				_damage(behind, 0.45, "%s has front wing damage" % behind.name)
				_damage(ahead, 0.2, "%s has floor damage" % ahead.name)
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


func _damage(e: RaceEntry, amount: float, text: String) -> void:
	e.damage = minf(e.damage + amount, 1.0)
	car_damaged.emit(e, text)
	if verbose:
		print("[damage] %s +%.2f (now %.2f)" % [e.name, amount, e.damage])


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
		"gearbox":
			if e.ai != null:
				e.ai.limp = 0.8
			car_failed.emit(e, kind, "%s: gearbox trouble, losing pace" % e.name)
		_:
			e.tyres.wear = maxf(e.tyres.wear, 0.85)
			_damage(e, 0.25, "%s has a puncture" % e.name)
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
		e.hold_order = false
		mate.hold_order = false
		e.let_by = null
		mate.let_by = null
		e.protect = false
		mate.protect = false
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
			if e.total > e.let_by.total + 6 or e.let_by_t > 90.0 or e.let_by.retired:
				if e.total > e.let_by.total + 6 or e.let_by.retired:
					order_result.emit(e, "%s let %s through." % [e.name, e.let_by.name], true)
				e.let_by = null
			else:
				e.ai.fight = minf(e.ai.fight, 0.9)


func add_penalty(e: RaceEntry, secs: float, points: int, reason: String) -> void:
	e.penalty += secs
	e.licence_points_lost += points
	e.penalties.append({"secs": secs, "points": points, "reason": reason})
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
	# Contact: the car behind is to blame (the human only; the AI ghost through each other anyway).
	var p := player
	if p == null or p._contact_cd > 0.0:
		return
	var f := p.car.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var r := f.cross(Vector3.UP)
	for o in entries:
		if o == p or o.in_pit_sequence():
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
	if racing:
		var lat := absf(e.car.forward_speed * e.car.angular_velocity.y)
		var load := clampf(0.35 + lat / 30.0 + e.car.brake_in * 0.2 + e.car.throttle_in * 0.1, 0.2, 1.6)
		if e.ai != null and not e.manual:
			load *= 1.0 + (e.ai.pace - 1.0) * 5.0     # pushing chews tyres, conserving saves them
		load *= Track.SURF_WEAR[surf]
		load *= e.wear_mult
		e.tyres.update(delta, load, weather.wetness)
	# Surface: grass, gravel and sand cut grip and drag the car down; stones and dust cling to the tyres for a while afterwards.
	if surf >= Track.Surface.GRASS:
		e.dirt = maxf(e.dirt, 0.5 if surf == Track.Surface.GRASS else 1.0)
		if racing and Track.SURF_DRAG[surf] > 0.0:
			e.car.linear_velocity *= exp(-Track.SURF_DRAG[surf] * delta)
	else:
		e.dirt = move_toward(e.dirt, 0.0, delta / 6.0)
	e.car.grip = e.tyres.grip_multiplier(weather.wetness, weather.grip) * Track.SURF_GRIP[surf] * (1.0 - 0.22 * e.dirt) * e.car.grip_mult * (1.0 - 0.18 * e.damage)
	if state == State.RACING and not e.retired and not e.finished and e.reliability > 0.0:
		_reliability(e, delta)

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
				if not e.mandatory_done():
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
			if not e.manual and not e.tp_team:
				_ai_pit_decision(e, delta)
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
				e.tyres = _new_tyres(e.next_compound, 0.4)
				e.damage = 0.0
				if e.failure == "puncture":
					e.failure = ""
				e.compounds_used.append(e.next_compound)
				e.pit_stops += 1
				e.stop_times.append(e.stop_len)
				e.car.locked = false
				e.pit_state = RaceEntry.Pit.EXITING
		RaceEntry.Pit.EXITING:
			e.pit_clock += delta
			_advance_pit_idx(e)
			if e.pit_idx >= e.pit_path.size() - 3:
				e.pit_state = RaceEntry.Pit.NONE
				e.pit_request = false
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
	if e.pit_request:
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


# ----------------------------------------------------------- player-facing API

func request_pit(e: RaceEntry, compound: int) -> void:
	e.pit_request = true
	e.next_compound = compound


func toggle_pit(e: RaceEntry) -> void:
	if e.pit_state != RaceEntry.Pit.NONE or e.finished:
		return  # already committed
	e.pit_request = not e.pit_request


## Before the start this changes the fitted tyres; during the race it picks the next set.
func select_tyre(e: RaceEntry, compound: int) -> void:
	if state == State.GRID or state == State.COUNTDOWN:
		e.tyres = _new_tyres(compound, 0.5)
		e.compounds_used = [compound]
	else:
		e.next_compound = compound


func cycle_tyre(e: RaceEntry) -> void:
	var cur := e.tyres.compound if (state == State.GRID or state == State.COUNTDOWN) else e.next_compound
	select_tyre(e, (cur + 1) % TyreState.DATA.size())


# ------------------------------------------------------------------- standings

func _standings() -> Array[RaceEntry]:
	var arr: Array[RaceEntry] = entries.duplicate()
	arr.sort_custom(func(a: RaceEntry, b: RaceEntry) -> bool:
		if a.finished != b.finished:
			return a.finished
		if a.finished:
			return a.finish_time + a.penalty < b.finish_time + b.penalty
		return a.total > b.total)
	for i in arr.size():
		arr[i].position = i + 1
	return arr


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
		# Put the car on the centre line a little BEHIND where it stopped, facing the right way, with some speed.
		var n := track.samples.size()
		var back_i := (e.last_idx - 6 + n) % n
		pos = track.samples[back_i]
		dir = track.tangent_at(back_i)
		e.pit_state = RaceEntry.Pit.NONE            # an aborted pit entry is retried next lap
	e.car.global_transform = Transform3D(Car.facing(dir), pos + Vector3(0, 0.8, 0))
	e.car.reset_dynamics()
	e.car.linear_velocity = dir * 12.0
	e.last_idx = track.nearest_index_near(pos, e.last_idx)


func is_racing() -> bool:
	return state == State.RACING or state == State.FINISHED


func _print_results() -> void:
	print("=== RESULTS (%d laps) ===" % laps)
	for e in order:
		var used := ""
		for c in e.compounds_used:
			used += TyreState.compound_letter(c)
		print("P%d %-10s %s%s  best %.2fs  stops %d (%s)  offtrack %.1fs  resets %d" % [
			e.position, e.name, ("%.2fs" % e.finish_time) if e.finished else "DNF",
			(" +%.0fs pen" % e.penalty) if e.penalty > 0.0 else "",
			e.best_lap, e.pit_stops, used, e.offtrack_time, e.resets])
