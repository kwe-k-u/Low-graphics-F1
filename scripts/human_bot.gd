class_name HumanBot
extends Node
## Test driver that behaves like a keyboard player: DIGITAL steering (-1 / 0 / +1), digital pedals, and a
## ~120 ms reaction delay. Follows the racing line. Used by `--bot` to measure how forgiving the steering is.

var car: Car
var track: Track
var line: RacingLine
var entry: RaceEntry

var reaction := 0.12
var debug := false
var debug_from := 5.0
var debug_to := 30.0
var tap_gain := 0.12          # bearing error (rad) at which the key is held down fully
var analog_steer := false     # test switches: isolate steering vs pedals
var analog_pedals := false
var _queue: Array[Vector3] = []   # delayed (steer, throttle, brake)
var _t := 0.0

# stats
var offtrack_s := 0.0
var spins := 0
var _spun := false


func _physics_process(delta: float) -> void:
	_t += delta
	if car.locked or entry.pit_state != RaceEntry.Pit.NONE:
		return
	var n := track.samples.size()
	var idx := entry.last_idx
	var speed := maxf(car.forward_speed, 0.0)

	# --- decide (what a keyboard player would hold down right now)
	var look := 10.0 + speed * 0.5
	var ti := (idx + int(look / Track.STEP) + 1) % n
	var local := car.global_transform.affine_inverse() * line.points[ti]
	var bearing := atan2(local.x, local.z)
	# Tap the key like a person: ~8 Hz pulses, held for longer the bigger the correction.
	var duty := clampf(absf(bearing) / tap_gain, 0.0, 1.0)
	var steer := 0.0
	if duty > 0.08 and fposmod(_t, 0.125) < duty * 0.125:
		steer = -signf(bearing)
	var ahead := (idx + int(speed * 0.35 / Track.STEP) + 1) % n
	var adv := line.speeds[ahead]
	var thr := 1.0 if speed < adv - 1.5 else 0.0
	var brk := 1.0 if speed > adv + 3.0 else 0.0
	if analog_steer:
		steer = clampf(-bearing * 4.0, -1.0, 1.0)
	if analog_pedals:
		thr = clampf((adv - speed) / 4.0, 0.0, 1.0)
		brk = clampf((speed - adv - 1.0) / 4.0, 0.0, 1.0)

	# --- reaction delay
	_queue.append(Vector3(steer, thr, brk))
	if _queue.size() > int(reaction / delta):
		var a: Vector3 = _queue.pop_front()
		car.driver_assists = true
		car.steer_in = a.x
		car.throttle_in = a.y
		car.brake_in = a.z

	if debug and _t > debug_from and _t < debug_to and Engine.get_physics_frames() % 12 == 0:
		var dev := (car.global_position - line.points[idx]).dot(track.right_at(idx))
		print("[bot] t=%.1f idx %d v %.0f adv %.0f key %+.0f filt %+.2f wheel %+.3f beta_body %+.0fdeg yaw %+.2f dev_from_line %+.1f thr %.0f brk %.0f slip %.2f" % [
			_t, idx, speed, line.speeds[idx], car.steer_in, car._steer_f, car.steering,
			rad_to_deg(atan2(car.linear_velocity.dot(car.global_basis.x), maxf(speed, 1.0))), car.angular_velocity.y, dev, car.throttle_in, car.brake_in, car.slip])
	# --- stats
	if track.lateral_distance(car.global_position, idx) > Track.WIDTH * 0.5 + 0.5:
		offtrack_s += delta
	var beta := absf(atan2(car.linear_velocity.dot(car.global_basis.x), maxf(absf(car.forward_speed), 1.0)))
	if beta > 0.5 and speed > 10.0:
		if not _spun:
			spins += 1
			_spun = true
			if debug:
				print("[spin] t=%.1f idx %d v %.0f adv %.0f steer_in %.1f wheel %.3f beta %.0fdeg thr %.0f brk %.0f yaw %.2f" % [
					_t, idx, speed, line.speeds[idx], car.steer_in, car.steering, rad_to_deg(beta), car.throttle_in, car.brake_in, car.angular_velocity.y])
	elif beta < 0.2:
		_spun = false
