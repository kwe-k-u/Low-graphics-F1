class_name AiDriver
extends Node
## Drives a Car by writing its throttle/brake/steer inputs: pure-pursuit steering
## toward a point ahead, and a speed profile from track curvature.
## Also drives ANY car (including the player's) through the pit sequence.

const GRIP_FRACTION := 0.82  # share of the tyres' grip the AI plans to use at skill 1
const A_BRAKE := 14.0    # braking deceleration the AI plans for (m/s^2)
const A_BRAKE_PIT := 8.0 # planned deceleration when slowing for the pit limiter
const WHEELBASE := 3.0
const LOOKAHEAD_SAMPLES := 70

var car: Car
var track: Track
var entry: RaceEntry
var race: RaceManager
var skill := 0.95        # 0..1 scales how hard the AI pushes
var lane := 0.0          # preferred lateral offset in metres (+ right)

var _avoid := 0.0
var _stuck_t := 0.0
var _flip_t := 0.0


func _physics_process(delta: float) -> void:
	if car.locked:
		return
	match entry.pit_state:
		RaceEntry.Pit.NONE:
			if not entry.manual:
				_race_drive(delta, false)
		RaceEntry.Pit.APPROACH:
			_race_drive(delta, true)
		RaceEntry.Pit.IN_LANE, RaceEntry.Pit.EXITING:
			_lane_drive(delta)


func _steer_to(target: Vector3, look: float) -> void:
	car.driver_assists = false     # the AI steers directly; smoothing/countersteer are for humans
	var local := car.global_transform.affine_inverse() * target
	var bearing := atan2(local.x, local.z)               # >0: target is to the left
	var wheel_angle := atan(2.0 * WHEELBASE * sin(bearing) / look)
	car.steer_in = clampf(-wheel_angle / car.max_steer_angle(), -1.0, 1.0)


func _apply_speed(target_speed: float, speed: float) -> void:
	var err := target_speed - speed
	car.throttle_in = clampf(err / 4.0, 0.0, 1.0)
	# Below 1 m/s the car would start reversing, so never brake through zero.
	car.brake_in = clampf(-err / 6.0, 0.0, 1.0) if speed >= 1.0 else 0.0


func _race_drive(delta: float, approaching_pit: bool) -> void:
	var n := track.samples.size()
	var speed := maxf(car.forward_speed, 0.0)
	var idx := entry.last_idx

	# --- Traffic: nudge sideways around slower cars ahead, back off if close.
	var avoid_target := 0.0
	var traffic_speed := INF
	for other in race.entries:
		if other.car == car:
			continue
		var ol := car.to_local(other.car.global_position)  # +z ahead, +x left
		var ov := other.car.forward_speed
		var detect := 24.0 + maxf(speed - ov, 0.0) * 1.5    # look further when closing fast
		if ol.z > 0.0 and ol.z < detect and absf(ol.x) < 2.6:
			var go_right := ol.x > 0.0                     # other car is on our left -> go right
			if (lane + (3.0 if go_right else -3.0)) > 6.0:
				go_right = false
			elif (lane + (3.0 if go_right else -3.0)) < -6.0:
				go_right = true
			avoid_target = 3.0 if go_right else -3.0
			# Be able to match their speed by the time we're 8 m behind.
			traffic_speed = minf(traffic_speed, ov * 0.98 + sqrt(2.0 * A_BRAKE * maxf(ol.z - 8.0, 0.0)))
	_avoid = move_toward(_avoid, avoid_target, delta * 4.0)

	# --- Steering.
	var look := 8.0 + speed * 0.45
	var ti := (idx + int(look / Track.STEP) + 1) % n
	var lateral := 6.0 if approaching_pit else clampf(lane + _avoid, -6.5, 6.5)
	_steer_to(track.samples[ti] + track.right_at(ti) * lateral, look)

	# --- Speed profile: slow enough for every corner we can still brake for.
	# Cornering speed from the car's real grip: v^2 * kappa = mu * g * (1 + downforce / weight).
	var mu := Car.MU0 * car.grip * skill * GRIP_FRACTION
	var aero := mu * Car.DOWNFORCE / Car.MASS
	var target_speed := Car.TOP_SPEED
	for j in LOOKAHEAD_SAMPLES:
		var kappa := maxf(track.curvature[(idx + j) % n], 0.0005)
		var denom := kappa - aero
		var v_corner := INF if denom <= 0.00001 else sqrt(mu * 9.81 / denom)
		var dist := maxf(j * Track.STEP - 4.0, 0.0)
		target_speed = minf(target_speed, sqrt(v_corner * v_corner + 2.0 * A_BRAKE * dist))
	target_speed = minf(target_speed, traffic_speed)
	if approaching_pit:
		# Arrive at the pit entry already at the pit-lane speed limit.
		var back := (track.pit_entry_index() - idx + n) % n
		var dist := 0.0 if back > n / 2 else float(back) * Track.STEP
		var limit := Track.PIT_LIMIT * 0.97
		target_speed = minf(target_speed, sqrt(limit * limit + 2.0 * A_BRAKE_PIT * dist))
	_apply_speed(target_speed, speed)
	if race.verbose and entry.is_player and Engine.get_physics_frames() % 30 == 0:
		print("[ai] t=%.1f idx %d v %.1f tgt %.1f thr %.2f brk %.2f steer %.2f lat %.1f slip %.2f g%d" % [race.race_time, idx, speed, target_speed, car.throttle_in, car.brake_in, car.steer_in, track.lateral_distance(car.global_position, idx), car.slip, car.gear_index])

	_recover(delta, speed, idx)


func _recover(delta: float, speed: float, idx: int) -> void:
	# Stuck or upside down -> put the car back on the track.
	if speed < 2.0:
		_stuck_t += delta
		if race.verbose and _stuck_t > 1.5 and _stuck_t < 1.5 + delta:
			print("[slow] %s t=%.1f idx %d lat %.1f up %.2f tyre %s %.0f%% pit_req %s" % [entry.name, race.race_time, idx,
				track.lateral_distance(car.global_position, idx), car.global_basis.y.y,
				TyreState.compound_letter(entry.tyres.compound), entry.tyres.wear * 100.0, entry.pit_request])
	else:
		_stuck_t = 0.0
	if car.global_basis.y.y < 0.15:
		_flip_t += delta
	else:
		_flip_t = 0.0
	if _stuck_t > 4.0 or _flip_t > 1.0:
		_stuck_t = 0.0
		_flip_t = 0.0
		race.reset_to_track(entry)


func _lane_drive(delta: float) -> void:
	var path := entry.pit_path
	var speed := maxf(car.forward_speed, 0.0)
	var look := 6.0 + speed * 0.4
	var ti := mini(entry.pit_idx + int(look / Track.STEP) + 1, path.size() - 1)
	_steer_to(path[ti], look)

	var target_speed := Track.PIT_LIMIT * 0.97
	if entry.pit_state == RaceEntry.Pit.IN_LANE:
		# Brake to rest exactly on the team's pad.
		var d := race.box_distance(entry)
		if d > 0.0:
			target_speed = minf(target_speed, maxf(sqrt(2.0 * 5.0 * d), 1.2))
		else:
			target_speed = 0.0
	_apply_speed(target_speed, speed)
	_recover(delta, speed, entry.last_idx)
