class_name Car
extends RigidBody3D
## Open-wheel race car on a custom raycast-suspension + slip-based tyre model.
##
## Replaces Godot's VehicleBody3D, following the approach of open-source Godot vehicle
## projects (DAShoe1/Godot-Easy-Vehicle-Physics, kakoiihito/Shift, Dechode/Godot-AdvancedVehicle):
##  * per-wheel ray, spring + bump/rebound damper + anti-roll bar, force applied at the contact point
##  * tyre force from slip angle and slip ratio (Pacejka-style curve), combined with a friction circle
##  * wheels have their own spin; engine -> gearbox -> locking diff drives the rear axle
##  * assists: traction control, ABS, speed-sensitive steering, steering smoothing, countersteer
## Anything (player, AI, replay) drives it by writing throttle_in / brake_in / steer_in.

# ---- driver inputs
var throttle_in := 0.0   # 0..1
var brake_in := 0.0      # 0..1
var steer_in := 0.0      # -1 left .. +1 right
var driver_assists := true     # human-style steering smoothing (the AI steers directly)
var countersteer := true       # steer into a slide automatically, for every driver
var yaw_control := true        # human steering = requested cornering force, closed on yaw rate (see _update_steering)
var traction_control := true
var stability_assist := 1.0     # 0..1 yaw-stability control (only fights excess rotation = oversteer)
var abs_enabled := true

# Tunables set by CarSetup (player) or the career spec (everyone). Defaults equal the base constants.
var assist_level := 2          # 0 raw wheel, 1 smoothed + slip-limited, 2 full yaw control (humans only; the AI never uses these)
var steer_gain := 1.0
var brake_front_t := BRAKE_FRONT
var brake_rear_t := BRAKE_REAR
var arb_front := ARB_FRONT
var arb_rear := ARB_REAR
var downforce_k := DOWNFORCE
var drag_k := DRAG
var dmg_fw := 0.0              # damage 0..1: front wing, rear wing, floor, suspension (signed = pulls to one side)
var dmg_rw := 0.0
var dmg_floor := 0.0
var dmg_susp := 0.0
var df_front := 0.42           # share of downforce on the front axle
var gear_scale := 1.0
var lsd_scale := 1.0
var power_mult := 1.0          # career: engine power of this team/series
var grip_mult := 1.0           # career: tyre/chassis grip of this team/series (applied by RaceManager into `grip`)
var downforce_mult := 1.0

var tow := 0.0           # 0..1 slipstream strength (set by the race controller): cuts drag
var drs := 0.0           # 0..1 rear-wing flap open (F1/F2 DRS zones): less drag, a little less rear downforce
var boost := 0.0         # 0..1 push-to-pass (F3): extra engine power while it lasts
var brake_fade := 1.0    # < 1 when the brakes overheat (set by the race controller)
var grip := 1.0          # tyre/surface multiplier, set by the race controller
var locked := false      # grid / pit service: brakes held, inputs ignored
var body_color := Color(0.85, 0.05, 0.05)
var ai_car := false     # set before adding to the tree: an AI-driven car (no contact sounds)
var _ghost := false

# ---- read-only state
var forward_speed := 0.0  # m/s along the car's nose (+Z is forward)
var rpm := 4500.0
var gear_index := 1       # 1..8
var steering := 0.0       # front wheel angle, rad (+ = left)
var slip := 0.0           # worst tyre slip, 1.0 = at the limit of grip
var helmet: MeshInstance3D
var dbg := {}             # last-frame internals for the test rig

# ---- chassis
const MASS := 800.0
const WHEEL_RADIUS := 0.35
const WHEEL_INERTIA := 1.8
const TOP_SPEED := 95.0   # m/s; the AI's planning cap (drag decides the real limit)
const MAX_STEER := 0.5
const WHEELBASE := 3.0
const STEER_TAU := 0.09         # keyboard smoothing time constant (s) at standstill
const STEER_SLIP_LIMIT := 1.15  # steering never exceeds this x peak slip angle (driver assist)

# ---- suspension (rest compression ~16 mm per corner, ~4 Hz ride frequency)
const SPRING_FREE := 0.28
const MAX_COMPRESSION := 0.12
const SPRING_K := 120000.0
const BUMPSTOP_K := 600000.0
const DAMP_BUMP := 4000.0
const DAMP_REBOUND := 6000.0
const ARB_FRONT := 30000.0
const ARB_REAR := 20000.0

# ---- tyres
const MU0 := 2.1
const FZ_NOM := 2000.0
const ALPHA_PEAK := 0.10   # rad of slip angle at peak grip (~6 deg)
const KAPPA_PEAK := 0.12   # slip ratio at peak grip
const TIRE_C := 1.5
const TIRE_B := 1.7320508  # tan(pi / (2 * TIRE_C)): puts the curve's peak at slip = 1
const ROLLING_RESISTANCE := 0.012

# ---- aero
const DOWNFORCE := 1.6     # N per (m/s)^2, split 42/58 front/rear
const DRAG := 0.38

# ---- drivetrain
const ENGINE_TORQUE := 380.0
const ENGINE_BRAKE := 70.0
const IDLE_RPM := 4500.0
const MAX_RPM := 15000.0
const UPSHIFT_RPM := 14000.0
const DOWNSHIFT_RPM := 6500.0
const DRIVE_EFF := 0.92
const REVERSE_RATIO := 10.0
const GEAR_RATIOS: Array[float] = [15.5, 11.6, 9.2, 7.5, 6.3, 5.5, 4.9, 4.4]
const ESC_K := 2500.0       # Nm per rad/s of excess yaw rate
const ESC_MAX := 5000.0
const LSD_K := 25.0
const LSD_MAX := 800.0
const BRAKE_FRONT := 4300.0
const BRAKE_REAR := 1700.0   # forward bias: braking while cornering must not unsettle the rear

# Wheel order: 0/1 front (right/left), 2/3 rear. Nose is +Z, +X is the car's left.
const WHEEL_POS: Array[Vector3] = [
	Vector3(-0.95, 0, 1.6), Vector3(0.95, 0, 1.6),
	Vector3(-0.95, 0, -1.4), Vector3(0.95, 0, -1.4),
]

var _omega: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _kappa: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _raw: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _prev_raw: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _fz: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _grounded: Array[bool] = [false, false, false, false]
var _hit_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _hit_n: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
var _spin: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wheel_vis: Array[Node3D] = []
var _steer_f := 0.0
var _shift_cd := 0.0
var _cut_t := 0.0
var _reverse := false
var _tc := 1.0


func _ready() -> void:
	mass = MASS
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.3, -0.05)
	inertia = Vector3(1100, 1100, 450)   # pitch, yaw, roll
	can_sleep = false
	# Layers: 1 = track/ground, 2 = the human's car, 4 = AI cars, 8 = ghosts. Every racing car collides with every
	# other; cars in the pit lane, finished, retired or just reset are ghosts (see set_ghost).
	_apply_layers()
	# Godot's default 0.1/s damping (combined with the project default) would eat ~6 m/s^2 at 60 m/s.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.05
	if not ai_car:
		contact_monitor = true      # the human's car reports contacts so audio can play a thump
		max_contacts_reported = 4
	var pm := PhysicsMaterial.new()
	pm.friction = 0.3
	pm.bounce = 0.0
	physics_material_override = pm

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 0.45, 4.6)
	col.shape = box
	col.position = Vector3(0, -0.2, 0)
	add_child(col)
	_build_visuals()


## Basis whose +Z (the car's nose) points along `dir`.
static func facing(dir: Vector3) -> Basis:
	return Basis.looking_at(-dir, Vector3.UP)


## Career/team spec: power, grip and downforce multipliers (1.0 = the reference F1 car).
func apply_spec(power: float, grip_m: float, downforce: float) -> void:
	power_mult = power
	grip_mult = grip_m
	downforce_mult = downforce
	downforce_k = DOWNFORCE * downforce_mult


## Player set-up (see CarSetup): brakes, wings, gearing, differential, anti-roll bars, steering and assists.
func apply_setup(s: CarSetup) -> void:
	var total := (BRAKE_FRONT + BRAKE_REAR) * s.get_value("brake_power") / 100.0
	var bias := s.get_value("brake_bias") / 100.0
	brake_front_t = total * bias
	brake_rear_t = total * (1.0 - bias)
	var fw := s.get_value("front_wing")
	var rw := s.get_value("rear_wing")
	var w := (fw + rw) * 0.5
	downforce_k = DOWNFORCE * (0.75 + 0.05 * w) * downforce_mult
	drag_k = DRAG * (0.70 + 0.06 * w)
	df_front = clampf(0.42 + 0.025 * (fw - rw), 0.25, 0.60)
	gear_scale = 1.0 + 0.04 * s.get_value("gearing")
	lsd_scale = s.get_value("diff") / 50.0
	arb_front = ARB_FRONT * (0.5 + 0.1 * s.get_value("arb_front"))
	arb_rear = ARB_REAR * (0.5 + 0.1 * s.get_value("arb_rear"))
	steer_gain = s.get_value("steer_sens") / 100.0
	assist_level = int(s.get_value("assist_steer"))
	traction_control = s.get_value("tc") > 0.5
	abs_enabled = s.get_value("abs") > 0.5
	stability_assist = s.get_value("stability") / 100.0


## Zero all motion (used when the car is teleported back onto the track).
## Share of the downforce that is left after damage (the AI plans its corner speeds with it).
func aero_scale() -> float:
	return 1.0 - 0.35 * dmg_floor - 0.275 * (dmg_fw * df_front + dmg_rw * (1.0 - df_front))


func reset_dynamics() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for i in 4:
		_omega[i] = 0.0
		_kappa[i] = 0.0
		_prev_raw[i] = _raw[i]
	gear_index = 1
	_steer_f = 0.0
	steering = 0.0
	_reverse = false


## Speed-sensitive steering lock: wide at low speed, a few degrees at 300 km/h.
func max_steer_angle() -> float:
	return clampf(MAX_STEER / (1.0 + linear_velocity.length() * 0.035), 0.1, MAX_STEER)


func gear_text() -> String:
	return "R" if _reverse else str(gear_index)


func speed_kmh() -> float:
	return absf(forward_speed) * 3.6


# ------------------------------------------------------------------ visuals

func _build_visuals() -> void:
	var parts := CarModel.build(self, body_color, WHEEL_POS)
	helmet = parts["helmet"]
	for w in parts["wheels"]:
		_wheel_vis.append(w)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.position = pos
	m.material_override = mat
	add_child(m)


func _mat(c: Color, rough := 0.7) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


# ------------------------------------------------------------------ physics

## Ghost cars touch only the track: used in the pit lane, after the flag, when out of the race and just after a reset.
func set_ghost(on: bool) -> void:
	if on != _ghost:
		_ghost = on
		_apply_layers()


func _apply_layers() -> void:
	if _ghost:
		collision_layer = 8
		collision_mask = 1
	else:
		collision_layer = 4 if ai_car else 2
		collision_mask = 1 | 2 | 4 if ai_car else 1 | 4


var _ray_q: PhysicsRayQueryParameters3D


func _physics_process(delta: float) -> void:
	var __t := Perf.t()
	_physics_tick(delta)
	Perf.add("car", __t)


func _physics_tick(delta: float) -> void:
	var dt := delta
	var bas := global_basis
	forward_speed = bas.z.dot(linear_velocity)
	_update_steering(dt)

	# 1. Suspension rays.
	var space := get_world_3d().direct_space_state
	var down := -bas.y
	var __r := Perf.t()
	for i in 4:
		var mount: Vector3 = global_transform * WHEEL_POS[i]
		if _ray_q == null:                # one reusable query per car (was a new object + exclude array per ray)
			_ray_q = PhysicsRayQueryParameters3D.create(mount, mount, 1, [get_rid()])
		_ray_q.from = mount
		_ray_q.to = mount + down * (SPRING_FREE + WHEEL_RADIUS)
		var hit := space.intersect_ray(_ray_q)
		if hit.is_empty():
			_grounded[i] = false
			_raw[i] = 0.0
		else:
			_grounded[i] = true
			_hit_pos[i] = hit["position"]
			_hit_n[i] = hit["normal"]
			_raw[i] = SPRING_FREE + WHEEL_RADIUS - mount.distance_to(hit["position"])

	Perf.add("car.rays", __r)
	# 2. Spring + damper + anti-roll -> vertical load on each tyre.
	for i in 4:
		if not _grounded[i]:
			_fz[i] = 0.0
			continue
		var c := minf(_raw[i], MAX_COMPRESSION)
		var vc := (_raw[i] - _prev_raw[i]) / dt
		var f := SPRING_K * c
		if _raw[i] > MAX_COMPRESSION:
			f += BUMPSTOP_K * (_raw[i] - MAX_COMPRESSION)
		f += (DAMP_BUMP if vc > 0.0 else DAMP_REBOUND) * vc
		f += (arb_front if i < 2 else arb_rear) * (_raw[i] - _raw[i ^ 1])
		_fz[i] = maxf(f, 0.0)

	# 3. Aero.
	var v := linear_velocity
	var sp := v.length()
	var df := downforce_k * sp * sp * (1.0 - 0.35 * dmg_floor)
	apply_force(-bas.y * df * df_front * (1.0 - 0.55 * dmg_fw), bas * Vector3(0, -0.2, 1.6))
	apply_force(-bas.y * df * (1.0 - df_front) * (1.0 - 0.55 * dmg_rw) * (1.0 - 0.18 * drs), bas * Vector3(0, -0.2, -1.4))
	if dmg_susp != 0.0:
		apply_torque(Vector3.UP * dmg_susp * 450.0 * minf(sp, 60.0) / 60.0)         # bent suspension: the car pulls to one side
	apply_central_force(-v * sp * drag_k * (1.0 - 0.32 * tow) * (1.0 - 0.22 * drs))

	# 4. Drivetrain and per-wheel tyre forces.
	var drive := _drivetrain(dt)
	dbg["drive"] = drive
	var com_w: Vector3 = global_transform * center_of_mass
	var wheel_m := MASS * 0.25
	var worst := 0.0
	var brake_cmd := 1.0 if locked else (0.0 if _reverse else brake_in)
	for i in 4:
		var front := i < 2
		var t_drive := 0.0 if front else drive[i - 2]
		var w_free: float = _omega[i] + dt * t_drive / WHEEL_INERTIA

		var tb := brake_cmd * (brake_front_t if front else brake_rear_t) * (1.0 if locked else brake_fade)
		if abs_enabled and not locked:
			tb *= clampf((_kappa[i] + 0.22) / 0.10, 0.0, 1.0)
		var dw := dt * tb / WHEEL_INERTIA
		w_free = 0.0 if absf(w_free) <= dw else w_free - signf(w_free) * dw

		if not _grounded[i]:
			_omega[i] = w_free
			_kappa[i] = 0.0
			continue

		var n: Vector3 = _hit_n[i]
		var contact: Vector3 = _hit_pos[i]
		var rel := contact - com_w
		var vel := v + angular_velocity.cross(rel)
		var fwd := (bas.z - n * bas.z.dot(n)).normalized()
		if front:
			fwd = fwd.rotated(n, steering)
		var left := n.cross(fwd)
		var vl := vel.dot(fwd)
		var vs := vel.dot(left)

		# Slip (the +1 acts like a relaxation length and keeps low speeds well behaved).
		var kappa := (w_free * WHEEL_RADIUS - vl) / (absf(vl) + 1.0)
		var alpha := atan2(vs, absf(vl) + 1.0)
		var sx := kappa / KAPPA_PEAK
		var sy := alpha / ALPHA_PEAK
		var s := sqrt(sx * sx + sy * sy)
		var fx := 0.0
		var fy := 0.0
		if s > 0.00001:
			var fz := _fz[i]
			var mu := MU0 * grip * clampf(1.0 - 0.08 * (fz / FZ_NOM - 1.0), 0.75, 1.15)
			var fmag := mu * fz * sin(TIRE_C * atan(TIRE_B * s))
			fx = fmag * sx / s       # friction circle: the combined force is split by slip direction
			fy = -fmag * sy / s
		worst = maxf(worst, s)
		dbg["s%d" % i] = s
		dbg["sx%d" % i] = sx
		dbg["sy%d" % i] = sy

		# Stability clamps (an explicit solver can't apply more than "stop this corner this step").
		var fy_max := 0.5 * wheel_m * absf(vs) / dt
		fy = clampf(fy, -fy_max, fy_max)
		var f_stick := WHEEL_INERTIA * (w_free - vl / WHEEL_RADIUS) / (dt * WHEEL_RADIUS)
		if absf(fx) > absf(f_stick):
			fx = f_stick
		if fx * vl < 0.0:
			var fx_max := 0.5 * wheel_m * absf(vl) / dt
			fx = clampf(fx, -fx_max, fx_max)

		_omega[i] = w_free - dt * WHEEL_RADIUS * fx / WHEEL_INERTIA
		dbg["fx%d" % i] = fx
		dbg["fz%d" % i] = _fz[i]
		dbg["fy%d" % i] = fy
		_kappa[i] = kappa

		var f_roll := -ROLLING_RESISTANCE * _fz[i] * tanh(vl)
		var force := n * _fz[i] + fwd * (fx + f_roll) + left * fy
		apply_force(force, contact - global_position)

	slip = worst
	_stability_control()
	for i in 4:
		_prev_raw[i] = _raw[i]
	_update_wheel_visuals(dt)


## Fights yaw rate beyond what the steering and the tyres can explain (a spin starting).
func _stability_control() -> void:
	if stability_assist <= 0.0 or forward_speed < 12.0 or locked:
		return
	var yaw := angular_velocity.dot(global_basis.y)
	var v := forward_speed
	var yaw_kin := v * tan(steering) / 3.0                       # what the front wheels ask for
	var a_max := 9.81 * (1.6 + 0.03 * v) * grip                  # measured lateral capability fit
	var yaw_cap := a_max / v
	var yaw_ok := clampf(yaw_kin * 1.5, -yaw_cap, yaw_cap)       # allow some slip-angle overshoot
	var excess := 0.0
	if yaw > yaw_ok + 0.12:
		excess = yaw - (yaw_ok + 0.12)
	elif yaw < yaw_ok - 0.12:
		excess = yaw - (yaw_ok - 0.12)
	if excess != 0.0:
		apply_torque(-global_basis.y * clampf(ESC_K * excess, -ESC_MAX, ESC_MAX) * stability_assist)


func _update_steering(dt: float) -> void:
	var v := linear_velocity.length()
	var target := clampf(steer_in * steer_gain, -1.2, 1.2) if driver_assists else steer_in
	var smooth := driver_assists and assist_level >= 1
	var yawc := smooth and yaw_control and assist_level >= 2
	if smooth:
		# Keyboard-friendly: low-pass the key state so quick taps average into a partial, analog steering
		# value (a held key still reaches full lock in ~0.3 s). Releasing recentres a bit faster.
		var shaped := signf(target) * pow(absf(target), 1.3)
		var tau := STEER_TAU * (1.0 + v * 0.012)
		if absf(shaped) < absf(_steer_f) or signf(shaped) != signf(_steer_f):
			tau *= 0.6
		_steer_f += (shaped - _steer_f) * (1.0 - exp(-dt / tau))
		target = _steer_f
	else:
		_steer_f = steer_in
		target = steer_in
	var angle := -target * max_steer_angle()
	if yawc and forward_speed > 6.0:
		# Steer-by-yaw-rate: the key asks for a share of the cornering force the tyres can give at this speed,
		# so a tap means the same "amount of turn" at 60 m/s as at 20 m/s, and full lock can never exceed grip.
		# A feedback term on measured yaw rate also damps wobbles and catches slides.
		var sp := forward_speed
		var a_cap := 9.81 * (1.35 + 0.03 * sp) * grip * 0.95
		var yaw_want := -target * a_cap / sp                           # + = yaw left
		var yaw := angular_velocity.dot(global_basis.y)
		var ff := atan(WHEELBASE * yaw_want / sp) * (1.0 + 0.0003 * sp * sp * absf(target))
		var fb := (3.0 / sp) * (yaw_want - yaw)
		var w := smoothstep(6.0, 14.0, sp)
		angle = lerpf(angle, ff + fb, w)
		angle = clampf(angle, -max_steer_angle(), max_steer_angle())
	elif smooth and forward_speed > 3.0:
		# Slip-limited steering: never ask the front tyres for more than ~peak slip angle.
		var vfx := linear_velocity.dot(global_basis.x) + angular_velocity.dot(global_basis.y) * 1.6
		var beta_f := atan2(vfx, forward_speed)
		var lim := ALPHA_PEAK * STEER_SLIP_LIMIT
		angle = clampf(angle, beta_f - lim, beta_f + lim)
	if countersteer and forward_speed > 8.0:
		# Countersteer assist: only in a genuine slide (> ~4 deg body sideslip). Normal cornering at the
		# limit already carries 2-3 deg of sideslip and must not be fought.
		var beta := atan2(linear_velocity.dot(global_basis.x), forward_speed)
		var excess := signf(beta) * maxf(absf(beta) - 0.07, 0.0)
		angle += clampf(excess * 1.2, -0.25, 0.25) * (1.0 - absf(steer_in))
	steering = move_toward(steering, clampf(angle, -MAX_STEER, MAX_STEER), 8.0 * dt)


## Returns the torque for the left/right rear wheel.
func _drivetrain(dt: float) -> Vector2:
	_shift_cd = maxf(_shift_cd - dt, 0.0)
	_cut_t = maxf(_cut_t - dt, 0.0)

	if not locked:
		if _reverse:
			if throttle_in > 0.1:
				_reverse = false
		elif brake_in > 0.1 and forward_speed < 0.8 and throttle_in < 0.05:
			_reverse = true

	var w_rear := (_omega[2] + _omega[3]) * 0.5
	var ratio: float = (REVERSE_RATIO if _reverse else GEAR_RATIOS[gear_index - 1]) * gear_scale
	var rpm_wheel := absf(w_rear) * ratio * 9.5493
	rpm = clampf(maxf(rpm_wheel, IDLE_RPM), IDLE_RPM, MAX_RPM)

	if not _reverse and not locked and _shift_cd <= 0.0:
		if rpm_wheel > UPSHIFT_RPM and gear_index < GEAR_RATIOS.size():
			gear_index += 1
			_shift_cd = 0.25
			_cut_t = 0.10
		elif rpm_wheel < DOWNSHIFT_RPM and gear_index > 1:
			gear_index -= 1
			_shift_cd = 0.25
			_cut_t = 0.05
		ratio = GEAR_RATIOS[gear_index - 1] * gear_scale

	var pedal := 0.0
	if not locked:
		pedal = brake_in if _reverse else throttle_in
	var tc := 1.0
	if traction_control:
		var k := (_kappa[2] + _kappa[3]) * 0.5
		var want := clampf(1.0 - (k - 0.14) / 0.14, 0.2, 1.0)
		_tc = want if want < _tc else move_toward(_tc, want, dt * 5.0)
		tc = _tc

	var x := (rpm - IDLE_RPM) / (MAX_RPM - IDLE_RPM)
	var curve := lerpf(0.72, 1.0, smoothstep(0.0, 0.5, x)) if x < 0.5 else lerpf(1.0, 0.82, (x - 0.5) / 0.5)
	var t_eng := 0.0
	if _cut_t <= 0.0 and rpm < MAX_RPM - 50.0:
		t_eng = ENGINE_TORQUE * power_mult * (1.0 + 0.10 * boost) * curve * pedal * tc
	var eng_brake := 0.0
	if not _reverse:
		eng_brake = (1.0 - pedal) * ENGINE_BRAKE * (rpm / MAX_RPM) * clampf(w_rear / 8.0, -1.0, 1.0)
	var t_wheels := (t_eng - eng_brake) * ratio * DRIVE_EFF * (-0.5 if _reverse else 1.0)

	var bias := clampf(LSD_K * lsd_scale * (_omega[2] - _omega[3]), -LSD_MAX * lsd_scale, LSD_MAX * lsd_scale)
	return Vector2(t_wheels * 0.5 - bias, t_wheels * 0.5 + bias)


func _update_wheel_visuals(dt: float) -> void:
	for i in 4:
		_spin[i] = fmod(_spin[i] + _omega[i] * dt, TAU)
		var c := minf(_raw[i], MAX_COMPRESSION)
		var pos := WHEEL_POS[i] + Vector3(0, -(SPRING_FREE - c), 0)
		var b := Basis(Vector3.UP, steering if i < 2 else 0.0) * Basis(Vector3.RIGHT, _spin[i])
		_wheel_vis[i].transform = Transform3D(b, pos)
