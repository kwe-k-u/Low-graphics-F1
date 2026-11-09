extends Node3D
## Headless handling rig: `godot --headless --path . tools/handling_test.tscn --fixed-fps 120`
## Drives a lone car on the flat ground and prints acceleration, braking, cornering and stability numbers.

var track: Track
var car: Car
var phase := 0
var t := 0.0
var log_t := 0.0
var marks := {}
var start_pos := Vector3.ZERO
var peak_lat := 0.0
var steer_levels := [0.15, 0.3, 0.5, 0.8, 1.0]
var steer_i := 0
var results: Array[String] = []
var ramp_speeds := [20.0, 35.0, 50.0, 65.0, 80.0, 90.0]
var peak_steer := 0.0
var a_meas := 0.0
var prev_vf := 0.0


func _ready() -> void:
	track = Track.new()
	add_child(track)
	car = Car.new()
	add_child(car)
	_place(Vector3(-700, 0.7, 700), Vector3(0, 0, -1))
	car.driver_assists = false
	car.locked = false
	var setup := CarSetup.new()               # e.g. `-- brake_bias=60 rear_wing=9 gearing=3`
	for a in OS.get_cmdline_user_args():
		if "=" in a:
			setup.set_value(a.get_slice("=", 0), a.get_slice("=", 1).to_float())
	car.apply_setup(setup)


func _place(pos: Vector3, dir: Vector3, speed := 0.0) -> void:
	car.global_transform = Transform3D(Car.facing(dir), pos)
	car.reset_dynamics()
	car.linear_velocity = dir * speed
	for i in 4:
		car._omega[i] = speed / Car.WHEEL_RADIUS
	start_pos = pos
	log_t = 0.0
	t = 0.0
	marks.clear()
	peak_lat = 0.0


func _hold_speed(target: float) -> void:
	var err := target - car.forward_speed
	car.throttle_in = clampf(err / 3.0, 0.0, 1.0)
	car.brake_in = clampf(-err / 3.0, 0.0, 1.0) if car.forward_speed > 1.0 else 0.0


func _physics_process(delta: float) -> void:
	t += delta
	match phase:
		0:  # full-throttle launch
			car.throttle_in = 1.0
			car.brake_in = 0.0
			car.steer_in = 0.0
			var vf := car.linear_velocity.dot(car.global_basis.z)
			a_meas = lerpf(a_meas, (vf - prev_vf) / delta, 0.02)
			prev_vf = vf
			if t - log_t >= 1.0:
				log_t = t
				var fsum := 0.0
				for k in 4:
					fsum += car.dbg.get("fx%d" % k, 0.0)
				var drag := Car.DRAG * car.linear_velocity.length_squared()
				print("  a_meas %.2f m/s2   expected %.2f m/s2 (fx %.0f drag %.0f)" % [a_meas, (fsum - drag) / Car.MASS, fsum, drag])
				print("  t=%.0f %3.0f km/h g%d rpm %5.0f  k_rear %.2f  slip %.2f  comp %.3f/%.3f drive %s fx2 %.0f fx3 %.0f fz2 %.0f fx0 %.0f fx1 %.0f omega0 %.0f omega2 %.0f" % [t, car.speed_kmh(), car.gear_index, car.rpm, (car._kappa[2] + car._kappa[3]) * 0.5, car.slip, car._raw[0], car._raw[2], car.dbg.get("drive"), car.dbg.get("fx2", 0.0), car.dbg.get("fx3", 0.0), car.dbg.get("fz2", 0.0), car.dbg.get("fx0", 0.0), car.dbg.get("fx1", 0.0), car._omega[0], car._omega[2]])
			for kmh in [100, 200, 300]:
				if not marks.has(kmh) and car.speed_kmh() >= kmh:
					marks[kmh] = t
			if t > 20.0:
				results.append("ACCEL  0-100 %.2fs  0-200 %.2fs  0-300 %s  top(20s) %.0f km/h gear %d  slip %.2f" % [
					marks.get(100, -1.0), marks.get(200, -1.0),
					("%.2fs" % marks[300]) if marks.has(300) else "n/a", car.speed_kmh(), car.gear_index, car.slip])
				phase = 1
				_place(Vector3(-700, 0.7, 700), Vector3(0, 0, -1), 70.0)
		1:  # full braking from 70 m/s
			car.throttle_in = 0.0
			car.brake_in = 1.0
			if car.forward_speed < 0.5 or t > 12.0:
				var d := car.global_position.distance_to(start_pos)
				results.append("BRAKE  250->0 km/h in %.2fs over %.0fm (avg %.2f g)  slip %.2f" % [t, d, 70.0 / t / 9.81, car.slip])
				phase = 2
				steer_i = 0
				_place(Vector3(-700, 0.7, 700), Vector3(0, 0, -1), ramp_speeds[0])
		2:  # slow steering ramp at several speeds: peak lateral g vs speed
			var hold: float = ramp_speeds[steer_i]
			car.steer_in = clampf(t / 6.0, 0.0, 1.0)
			car.throttle_in = clampf((hold - car.forward_speed) / 3.0, 0.0, 1.0)
			car.brake_in = 0.0
			var lat_g := absf(car.angular_velocity.y * car.forward_speed) / 9.81
			if lat_g > peak_lat and t > 1.0:
				peak_lat = lat_g
				peak_steer = car.steer_in
			if t > 7.0:
				results.append("PEAKLAT %.0f m/s: %.2f g at steer %.2f (end of ramp %.2f g, speed %.0f m/s)" % [hold, peak_lat, peak_steer, lat_g, car.forward_speed])
				steer_i += 1
				if steer_i >= ramp_speeds.size():
					phase = 3
					_place(Vector3(-700, 0.7, 700), Vector3(0, 0, -1), 60.0)
				else:
					_place(Vector3(-700, 0.7, 700), Vector3(0, 0, -1), ramp_speeds[steer_i])
		3:  # stability: sharp flick then release at 60 m/s
			_hold_speed(60.0)
			car.steer_in = 1.0 if t < 0.6 else 0.0
			car.driver_assists = false
			if t > 8.0:
				results.append("FLICK  after 0.6s full lock at 60 m/s: yaw %.2f rad/s, heading error %.0f deg, speed %.0f km/h" % [
					car.angular_velocity.y, rad_to_deg(acos(clampf(car.linear_velocity.normalized().dot(car.global_basis.z), -1, 1))), car.speed_kmh()])
				phase = 4
				_place(Vector3(-700, 0.7, 700), Vector3(0, 0, -1), 0.0)
		4:  # standing start while turning on the spot: no creeping / jitter
			car.throttle_in = 0.0
			car.brake_in = 0.0
			car.steer_in = 0.0
			if t > 4.0:
				var lv := car.linear_velocity
				results.append("REST   after 4s idle: horiz %.2f m/s vert %.2f m/s, y %.2f, rpm %.0f, omega %.1f %.1f" % [Vector2(lv.x, lv.z).length(), lv.y, car.global_position.y, car.rpm, car._omega[2], car._omega[0]])
				phase = 5
	if phase == 5:
		for r in results:
			print(r)
		get_tree().quit()
