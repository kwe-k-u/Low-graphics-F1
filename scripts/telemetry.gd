class_name Telemetry
extends Node
## Records how the player's car behaved (oversteer, understeer, lock-ups, wheelspin, off-track, corner speeds) so the
## race engineer and the driver coach have something real to talk about.

var race: RaceManager
var track: Track
var line: RacingLine

var time := 0.0                       # seconds of racing recorded
var s := {                            # seconds spent in each condition
	"over_entry": 0.0, "over_exit": 0.0, "over_mid": 0.0,
	"under_entry": 0.0, "under_mid": 0.0, "under_exit": 0.0,
	"lock_front": 0.0, "lock_rear": 0.0, "wheelspin": 0.0, "offtrack": 0.0,
}
var corners: Array[Dictionary] = []   # per corner: {number, visits, min_sum, off, over, under, lock, spin}
var lap_times: Array[float] = []

var _corner_of := PackedInt32Array()
var _cur := -1
var _seen_lap := -1.0
var _cur_min := 999.0


func _ready() -> void:
	var n := track.samples.size()
	_corner_of.resize(n)
	_corner_of.fill(-1)
	for ci in track.corners.size():
		var c: Dictionary = track.corners[ci]
		var len := (int(c["end"]) - int(c["start"]) + n) % n
		for k in range(0, len + 1):
			_corner_of[(int(c["start"]) + k) % n] = ci
		corners.append({"number": int(c["number"]), "visits": 0, "min_sum": 0.0, "off": 0.0, "over": 0.0, "under": 0.0, "lock": 0.0, "spin": 0.0})


func _physics_process(delta: float) -> void:
	var __t := Perf.t()
	_physics_tick(delta)
	Perf.add("telemetry", __t)


func _physics_tick(delta: float) -> void:
	var p := race.player
	if p.last_lap > 0.0 and absf(p.last_lap - _seen_lap) > 0.0001:
		_seen_lap = p.last_lap
		lap_times.append(p.last_lap)
	if race.state != RaceManager.State.RACING or p.finished or p.in_pit_sequence():
		return
	var car := p.car
	var v := absf(car.forward_speed)
	time += delta
	var ci := _corner_of[p.last_idx]
	if ci != _cur:
		if _cur >= 0 and _cur_min < 900.0:
			corners[_cur]["visits"] += 1
			corners[_cur]["min_sum"] += _cur_min
		_cur = ci
		_cur_min = 999.0
	if ci >= 0:
		_cur_min = minf(_cur_min, v)
	if v < 12.0:
		return
	var steer := car.steering
	var yaw := car.angular_velocity.y
	var lat_v := car.linear_velocity.dot(car.global_basis.x)
	var beta := atan2(lat_v, maxf(v, 1.0))
	var braking := car.brake_in > 0.25
	var phase := "entry" if braking else ("exit" if car.throttle_in > 0.3 else "mid")
	var on_track := track.lateral_distance(car.global_position, p.last_idx) < Track.WIDTH * 0.5 + 0.5
	if not on_track:
		s["offtrack"] += delta
		if ci >= 0:
			corners[ci]["off"] += delta
	# Oversteer: nose rotating faster than the path, velocity lagging to the outside of the turn.
	var over := absf(beta) > 0.13 and beta * yaw < 0.0 and absf(yaw) > 0.1
	# Understeer: asking for rotation the front tyres aren't giving.
	var expected := v * tan(steer) / Car.WHEELBASE
	var under := absf(steer) > 0.04 and absf(expected) > 0.15 and absf(yaw) < 0.62 * absf(expected) and car.slip > 0.9
	if over:
		s["over_" + phase] += delta
		if ci >= 0:
			corners[ci]["over"] += delta
	elif under:
		s["under_" + phase] += delta
		if ci >= 0:
			corners[ci]["under"] += delta
	var front := maxf(float(car.dbg.get("s0", 0.0)), float(car.dbg.get("s1", 0.0)))
	var rear := maxf(float(car.dbg.get("s2", 0.0)), float(car.dbg.get("s3", 0.0)))
	if car.brake_in > 0.7:
		if front > 1.3:
			s["lock_front"] += delta
			if ci >= 0:
				corners[ci]["lock"] += delta
		if rear > 1.3:
			s["lock_rear"] += delta
			if ci >= 0:
				corners[ci]["lock"] += delta
	if car.throttle_in > 0.7 and rear > 1.3:
		s["wheelspin"] += delta
		if ci >= 0:
			corners[ci]["spin"] += delta


func record_lap(t: float) -> void:
	lap_times.append(t)


## Advised minimum speed (m/s) through a corner, from the racing line.
func advised_min(ci: int) -> float:
	if line == null or line.speeds.is_empty():
		return 0.0
	var n := track.samples.size()
	var c: Dictionary = track.corners[ci]
	var m := 999.0
	var len := (int(c["end"]) - int(c["start"]) + n) % n
	for k in range(0, len + 1):
		m = minf(m, line.speeds[(int(c["start"]) + k) % n])
	return m


func avg_min(ci: int) -> float:
	var c: Dictionary = corners[ci]
	return float(c["min_sum"]) / maxf(float(c["visits"]), 1.0)
