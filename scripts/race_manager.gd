class_name RaceManager
extends Node
## Owns the grid, start lights, lap counting, tyres, pit stops, standings and results.

enum State { GRID, COUNTDOWN, RACING, FINISHED }

const GRID_SIZE := 8
const PLAYER_SLOT := 4      # 0 = pole (P5 start)
const GRID_WAIT := 3.0
const APPROACH_SAMPLES := 100   # pit-in sequence starts up to 400 m before the entry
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


func _default_grid() -> Array[Dictionary]:
	var g: Array[Dictionary] = []
	for s in GRID_SIZE:
		g.append({"name": DRIVERS[s], "color": COLORS[s], "is_player": s == PLAYER_SLOT, "team": "",
			"ai_skill": 1.0 if s == PLAYER_SLOT else clampf(0.97 - s * 0.012 + randf_range(-0.01, 0.01), 0.8, 1.0),
			"power": 1.0, "grip": 1.0, "downforce": 1.0})
	return g


func _ready() -> void:
	var n := track.samples.size()
	var specs := grid if not grid.is_empty() else _default_grid()
	for s in specs.size():
		var spec: Dictionary = specs[s]
		if solo and not spec["is_player"]:
			continue
		var e := RaceEntry.new()
		e.is_player = spec["is_player"]
		e.manual = e.is_player and not player_ai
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
		car.ai_ghosting = not e.is_player
		car.transform = Transform3D(
			Car.facing(track.tangent_at(idx)),
			track.samples[idx] + track.right_at(idx) * lat + Vector3(0, 0.8, 0))
		add_child(car)
		e.car = car
		e.last_idx = idx
		e.total = idx - n

		e.tyres = TyreState.new(_pick_start_compound(e), 0.5)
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
		return TyreState.Compound.MEDIUM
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

	if state == State.RACING and player.finished:
		_since_player_finish += delta
		if finish_order.size() == entries.size() or _since_player_finish > 45.0:
			state = State.FINISHED
			if verbose:
				_print_results()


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

	var on_track := e.in_pit_sequence() \
		or track.lateral_distance(e.car.global_position, idx) < Track.WIDTH * 0.5 + 0.5
	if not on_track and state == State.RACING:
		e.offtrack_time += delta

	# Tyres: load rises with cornering, braking and throttle.
	var racing := state == State.RACING or state == State.FINISHED
	if racing:
		var lat := absf(e.car.forward_speed * e.car.angular_velocity.y)
		var load := clampf(0.35 + lat / 30.0 + e.car.brake_in * 0.2 + e.car.throttle_in * 0.1, 0.2, 1.6)
		if not on_track:
			load *= 1.5
		e.tyres.update(delta, load, weather.wetness)
	e.car.grip = e.tyres.grip_multiplier(weather.wetness, weather.grip) * (1.0 if on_track else 0.45) * e.car.grip_mult

	var crossed := floori(float(e.total) / n)
	if racing and crossed > e.lap_count:
		e.lap_count = crossed
		if crossed == 0:
			e.lap_start = race_time             # crossed the line for the first time
		else:
			e.last_lap = race_time - e.lap_start
			e.lap_start = race_time
			if e.best_lap < 0.0 or e.last_lap < e.best_lap:
				e.best_lap = e.last_lap
			if verbose:
				print("[lap] %-9s lap %d  %.2fs  %s %.0f%%" % [
					e.name, crossed, e.last_lap, TyreState.compound_letter(e.tyres.compound), e.tyres.wear * 100.0])
			if crossed >= laps and not e.finished:
				e.finished = true
				e.finish_time = race_time
				e.penalty = 0.0 if e.mandatory_done() else MANDATORY_PENALTY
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
			if not e.manual:
				_ai_pit_decision(e, delta)
			if e.pit_request and back >= 1 and back <= APPROACH_SAMPLES:
				# Only commit if we can still slow to the limiter before the entry.
				var v := maxf(e.car.forward_speed, 0.0)
				var need := (v * v - Track.PIT_LIMIT * Track.PIT_LIMIT) / (2.0 * AiDriver.A_BRAKE_PIT) + 25.0
				if float(back) * Track.STEP >= need:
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
				e.pit_timer = STOP_TIME + randf_range(0.0, 0.5) + (1.5 if randf() < 0.1 else 0.0)
				e.car.locked = true
				if verbose:
					print("[pit] %s stops at %.1fs (lap %d)" % [e.name, race_time, maxi(e.lap_count, 0) + 1])
		RaceEntry.Pit.SERVICE:
			e.pit_timer -= delta
			if e.pit_timer <= 0.0:
				e.tyres = TyreState.new(e.next_compound, 0.4)
				e.compounds_used.append(e.next_compound)
				e.pit_stops += 1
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
		e.tyres = TyreState.new(compound, 0.5)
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
		pos = track.samples[e.last_idx]
		dir = track.tangent_at(e.last_idx)
		e.pit_state = RaceEntry.Pit.NONE            # an aborted pit entry is retried next lap
	e.car.global_transform = Transform3D(Car.facing(dir), pos + Vector3(0, 0.8, 0))
	e.car.reset_dynamics()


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
