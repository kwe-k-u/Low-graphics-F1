class_name RacingLine
extends Node3D
## Driving-line assist, as in most modern racing games: a dashed ribbon on the road along the fastest line
## (out-in-out), coloured by what to do there: green = full throttle, yellow = hold/lift, red = brake.
##
## The line is a minimum-curvature solve inside the track limits. The advised speed comes from the car's real grip and
## downforce, with braking and acceleration limits, and is refreshed as tyres wear or the weather changes.

const LINE_Y := 0.09
const HALF_W := 1.0
const MARGIN := 1.9            # metres kept clear of the track edge
const ITERATIONS := 140
const RELAX := 1.4             # over-relaxation (< 2) for faster convergence
const GRIP_USED := 0.78        # share of the car's grip the advice uses (human-friendly)
const A_BRAKE := 16.0          # m/s^2 the advice assumes for braking
const DYN_AHEAD := 110          # samples (440 m) ahead of the car that follow the car's live speed
const COLOR_GREEN := Color(0.20, 1.0, 0.35, 0.85)
const COLOR_YELLOW := Color(1.0, 0.86, 0.10, 0.88)
const COLOR_RED := Color(1.0, 0.20, 0.15, 0.92)

enum Action { THROTTLE, HOLD, BRAKE }

var track: Track
var race: RaceManager
var weather: WeatherSystem

var offsets := PackedFloat32Array()   # lateral offset from the centre line per sample (+ right)
var points := PackedVector3Array()    # world positions along the line
var speeds := PackedFloat32Array()    # advised speed (m/s)
var actions := PackedInt32Array()

var _mesh := MeshInstance3D.new()
var _material := StandardMaterial3D.new()
var _grip := -1.0
var _timer := 0.0
var _dyn_timer := 0.0
var _shown := PackedInt32Array()      # actions currently drawn (ideal advice + live colouring ahead of the car)


func _ready() -> void:
	_solve_line()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.vertex_color_is_srgb = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.disable_receive_shadows = true
	_mesh.material_override = _material
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	refresh(1.0)


func _process(delta: float) -> void:
	if not visible or race == null:
		return
	_timer += delta
	_dyn_timer += delta
	if _timer >= 2.0:
		_timer = 0.0
		var g := race.player.tyres.grip_multiplier(weather.wetness, weather.grip)
		if absf(g - _grip) > 0.02:
			refresh(g)
			return
	if _dyn_timer >= 0.1:
		_dyn_timer = 0.0
		_update_dynamic()


## Colour the stretch ahead of the car by what the car must do AT ITS CURRENT SPEED to match the advised speed there:
## red = brake, yellow = lift off and coast, green = on the throttle. (The rest of the lap shows the ideal-lap advice.)
func _update_dynamic() -> void:
	var p := race.player
	if p.finished or p.in_pit_sequence() or points.is_empty():
		return
	var n := points.size()
	var v := maxf(p.car.forward_speed, 0.0)
	var changed := false
	var shown := actions.duplicate()
	for k in DYN_AHEAD:
		var i := (p.last_idx + k) % n
		var adv := speeds[i]
		var a: int
		if v > adv + 2.5:
			a = Action.BRAKE
		elif v > adv - 1.5:
			a = Action.HOLD
		else:
			a = Action.THROTTLE
		shown[i] = a
	if shown != _shown:
		_shown = shown
		changed = true
	if changed:
		_build_mesh()


## Recompute the advised speeds and recolour the ribbon for a given tyre/surface grip multiplier.
func refresh(grip_scale: float) -> void:
	_grip = grip_scale
	_compute_profile(grip_scale)
	_shown = actions.duplicate()
	_build_mesh()


func _solve_line() -> void:
	# Minimum-curvature line: relax every point toward the 4th-difference target
	# (4*(prev+next) - (prev2+next2)) / 6, which minimises the sum of squared second differences,
	# while keeping it inside the track limits. Smooth modes relax very slowly at full resolution, so
	# solve coarse-to-fine (every 8th point, then 4th, 2nd, all) and interpolate in between.
	var n := track.samples.size()
	var limit := Track.WIDTH * 0.5 - MARGIN
	var rights := PackedVector3Array()
	rights.resize(n)
	for i in n:
		rights[i] = track.right_at(i)
	offsets.resize(n)
	offsets.fill(0.0)
	var strides: Array[int] = [8, 4, 2, 1]
	for stride: int in strides:
		for _it in ITERATIONS:
			for i in range(0, n, stride):
				var p1 := (i - stride + n) % n
				var n1 := (i + stride) % n
				var p2 := (i - 2 * stride + n) % n
				var n2 := (i + 2 * stride) % n
				var target := (4.0 * (track.samples[p1] + rights[p1] * offsets[p1] + track.samples[n1] + rights[n1] * offsets[n1])
					- (track.samples[p2] + rights[p2] * offsets[p2] + track.samples[n2] + rights[n2] * offsets[n2])) / 6.0
				var t := (target - track.samples[i]).dot(rights[i])
				offsets[i] = clampf(offsets[i] + (t - offsets[i]) * RELAX, -limit, limit)
		if stride > 1:                                              # fill the gaps for the next, finer level
			for i in range(0, n, stride):
				var nxt := (i + stride) % n
				for k in range(1, stride):
					var idx := (i + k) % n
					offsets[idx] = lerpf(offsets[i], offsets[nxt], float(k) / stride)
	points.resize(n)
	for i in n:
		points[i] = track.samples[i] + rights[i] * offsets[i]


func _compute_profile(grip_scale: float) -> void:
	var n := points.size()
	var ds := PackedFloat32Array()
	ds.resize(n)
	var kappa := PackedFloat32Array()
	kappa.resize(n)
	for i in n:
		var a := points[(i - 1 + n) % n]
		var b := points[i]
		var c := points[(i + 1) % n]
		ds[i] = b.distance_to(c)
		var ab := a.distance_to(b)
		var bc := b.distance_to(c)
		var ca := c.distance_to(a)
		var area2 := ((b - a).cross(c - a)).length()               # twice the triangle area
		kappa[i] = 2.0 * area2 / maxf(ab * bc * ca, 0.001)          # Menger curvature
	var smooth := PackedFloat32Array()
	smooth.resize(n)
	for i in n:
		smooth[i] = (kappa[(i - 1 + n) % n] + kappa[i] * 2.0 + kappa[(i + 1) % n]) * 0.25

	var mu := Car.MU0 * GRIP_USED * grip_scale
	var aero := mu * (race.player.car.downforce_k if race != null else Car.DOWNFORCE) / Car.MASS
	speeds.resize(n)
	var limit := PackedFloat32Array()
	limit.resize(n)
	for i in n:
		var denom := smooth[i] - aero
		limit[i] = Car.TOP_SPEED if denom <= 0.00001 else minf(sqrt(mu * 9.81 / denom), Car.TOP_SPEED)
		speeds[i] = limit[i]
	for _pass in 2:                                                  # brake before corners (wraps round the lap)
		for k in range(n - 1, -1, -1):
			var j := (k + 1) % n
			speeds[k] = minf(speeds[k], sqrt(speeds[j] * speeds[j] + 2.0 * A_BRAKE * ds[k]))
	for _pass in 2:                                                  # accelerate out of corners
		for i in n:
			var j := (i + 1) % n
			var acc := maxf(1.5, 9.5 * (1.0 - speeds[i] / 100.0))
			speeds[j] = minf(speeds[j], sqrt(speeds[i] * speeds[i] + 2.0 * acc * ds[i]))

	actions.resize(n)
	for i in n:
		var j := (i + 1) % n
		var decel := (speeds[i] * speeds[i] - speeds[j] * speeds[j]) / (2.0 * maxf(ds[i], 0.1))
		if decel > 3.0:
			actions[i] = Action.BRAKE
		elif decel > 0.8 or (speeds[i] >= limit[i] * 0.97 and limit[i] < 68.0):
			actions[i] = Action.HOLD
		else:
			actions[i] = Action.THROTTLE


func color_for(action: int) -> Color:
	match action:
		Action.BRAKE:
			return COLOR_RED
		Action.HOLD:
			return COLOR_YELLOW
		_:
			return COLOR_GREEN


func _build_mesh() -> void:
	var n := points.size()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var a := points[i] + Vector3(0, LINE_Y, 0)
		var b := points[(i + 1) % n] + Vector3(0, LINE_Y, 0)
		var end := a + (b - a) * 0.78                                # dashes with small gaps
		var side := (b - a).cross(Vector3.UP).normalized() * HALF_W
		var col := color_for(_shown[i] if _shown.size() == n else actions[i])
		for v in [a - side, end - side, end + side, a - side, end + side, a + side]:
			st.set_color(col)
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	_mesh.mesh = st.commit()
