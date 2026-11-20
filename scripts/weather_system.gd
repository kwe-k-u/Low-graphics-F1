class_name WeatherSystem
extends Node3D
## Sky, sun, fog and rain per weather type. Exposes `grip` for the car.

signal changed(grip: float, wetness: float)

enum Type { CLEAR, OVERCAST, RAIN, STORM }

const PRESETS := {
	Type.CLEAR:    {"name": "Clear",    "grip": 1.00, "wet": 0.0, "sun": 1.3, "top": Color(0.25, 0.5, 0.9),   "hor": Color(0.7, 0.8, 0.95),  "fog": 0.0002, "rain": 0},
	Type.OVERCAST: {"name": "Overcast", "grip": 0.95, "wet": 0.1, "sun": 0.5, "top": Color(0.45, 0.5, 0.55),  "hor": Color(0.65, 0.68, 0.7),  "fog": 0.0008, "rain": 0},
	Type.RAIN:     {"name": "Rain",     "grip": 0.65, "wet": 0.8, "sun": 0.25, "top": Color(0.28, 0.3, 0.34), "hor": Color(0.42, 0.45, 0.48), "fog": 0.0025, "rain": 2500},
	Type.STORM:    {"name": "Storm",    "grip": 0.55, "wet": 1.0, "sun": 0.1, "top": Color(0.14, 0.15, 0.18), "hor": Color(0.25, 0.27, 0.3),  "fog": 0.005,  "rain": 6000},
}

var current: int = Type.CLEAR
var grip := 1.0      # grip slick tyres get on this surface
var wetness := 0.0   # 0 dry .. 1 flooded
var follow: Node3D
var rain_scale := 1.0
var daylight := 1.0      # 1 = midday, ~0.3 = night race (set by the circuit before the node enters the tree)
var _quality := 1
var forecast: Array = []      # changes still to come: [{at (share of the race the leader has covered, 0..1), type}]
var _from := {}               # transition in progress: start values, target type, seconds and progress
var _trans_t := 0.0
var _trans_len := 0.0
var _trans_to := -1
var _emit_t := 0.0

var _env := Environment.new()
var _sky_mat := ProceduralSkyMaterial.new()
var _sun := DirectionalLight3D.new()
var _rain := GPUParticles3D.new()


func _ready() -> void:
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.fog_enabled = true
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)

	_sun.rotation_degrees = Vector3(-50, -30, 0)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 150.0
	add_child(_sun)

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(35, 1, 35)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 2.0
	pm.initial_velocity_min = 35.0
	pm.initial_velocity_max = 40.0
	pm.gravity = Vector3.ZERO
	_rain.process_material = pm
	var streak := BoxMesh.new()
	streak.size = Vector3(0.02, 0.6, 0.02)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.8, 0.85, 0.95, 0.5)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	streak.material = sm
	_rain.draw_pass_1 = streak
	_rain.lifetime = 1.0
	_rain.visibility_aabb = AABB(Vector3(-40, -20, -40), Vector3(80, 40, 80))
	_rain.amount = 1000
	_rain.emitting = false
	add_child(_rain)

	apply(Type.CLEAR)


## 0 = low (no shadows, light rain), 1 = medium, 2 = high.
func set_quality(level: int) -> void:
	_quality = level
	_sun.shadow_enabled = level >= 1
	_sun.directional_shadow_max_distance = [60.0, 90.0, 150.0][level]
	rain_scale = [0.35, 0.65, 1.0][level]
	apply(current)


func cycle() -> void:
	apply((current + 1) % PRESETS.size())


func weather_name() -> String:
	if _trans_to >= 0:
		var wetter: bool = float(PRESETS[_trans_to]["wet"]) > float(_from["wet"])
		return "%s %s" % ["Rain starting" if wetter else "Drying", "(%d%% wet)" % int(wetness * 100.0)]
	return PRESETS[current]["name"]


func apply(type: int) -> void:
	current = type
	_trans_to = -1
	var p: Dictionary = PRESETS[type]
	_set_look(p, p, 1.0)
	var count: int = p["rain"]
	_rain.emitting = count > 0
	if count > 0:
		_rain.amount = maxi(int(count * rain_scale), 50)
	changed.emit(grip, wetness)


## Gradual change of weather during a race: rain arrives over `seconds` (the track gets wetter as it falls),
## drying takes longer. Grip, wetness, sky, fog and rain density blend between the two presets.
func transition_to(type: int, seconds := 45.0) -> void:
	if type == current and _trans_to < 0:
		return
	_from = {"grip": grip, "wet": wetness, "preset": PRESETS[current]}
	_trans_to = type
	_trans_t = 0.0
	_trans_len = maxf(seconds, 0.1)
	var p: Dictionary = PRESETS[type]
	if int(p["rain"]) > 0:
		_rain.emitting = true
		_rain.amount = maxi(int(int(p["rain"]) * rain_scale), 50)


func in_transition() -> bool:
	return _trans_to >= 0


## Type the weather is heading for (the current one when settled).
func heading() -> int:
	return _trans_to if _trans_to >= 0 else current


## Next forecast change: {at, type} or {}.
func next_change() -> Dictionary:
	return forecast[0] if not forecast.is_empty() else {}


## Pops the forecast entries the race has reached (`progress` = leader's share of the race distance) and starts them.
func update_forecast(progress: float) -> Dictionary:
	if forecast.is_empty() or progress < float(forecast[0]["at"]):
		return {}
	var ch: Dictionary = forecast.pop_front()
	var to_wet: bool = float(PRESETS[int(ch["type"])]["wet"]) > wetness
	transition_to(int(ch["type"]), float(ch.get("secs", 45.0 if to_wet else 80.0)))
	return ch


func _set_look(a: Dictionary, b: Dictionary, k: float) -> void:
	var night := Color(0.02, 0.03, 0.08)
	var top: Color = (a["top"] as Color).lerp(b["top"], k).lerp(night, 1.0 - daylight)
	var hor: Color = (a["hor"] as Color).lerp(b["hor"], k).lerp(Color(0.05, 0.06, 0.12), 1.0 - daylight)
	_sky_mat.sky_top_color = top
	_sky_mat.sky_horizon_color = hor
	_sky_mat.ground_horizon_color = hor
	_sky_mat.ground_bottom_color = hor.darkened(0.4)
	_env.fog_density = lerpf(float(a["fog"]), float(b["fog"]), k)
	_env.fog_light_color = hor
	_env.ambient_light_energy = lerpf(2.4, 1.0, daylight)
	_sun.light_energy = lerpf(float(a["sun"]), float(b["sun"]), k) * lerpf(0.35, 1.0, daylight)
	if k >= 1.0:
		grip = b["grip"]
		wetness = b["wet"]


## Random in-race changes for a race that starts in `start` weather. `chance` = odds that the weather changes at all.
## Returns forecast entries [{at, type}] in race order (`at` = share of the race distance covered by the leader).
static func make_forecast(start: int, rng: RandomNumberGenerator, chance := 0.35) -> Array:
	var out: Array = []
	if rng.randf() >= chance:
		return out
	var at := rng.randf_range(0.2, 0.6)
	if start <= Type.OVERCAST:
		out.append({"at": snappedf(at, 0.01), "type": Type.RAIN if rng.randf() < 0.7 else Type.STORM})
		if rng.randf() < 0.5:
			out.append({"at": snappedf(minf(at + rng.randf_range(0.18, 0.3), 0.92), 0.01), "type": Type.OVERCAST})
	else:
		if start == Type.STORM and rng.randf() < 0.4:
			out.append({"at": snappedf(at, 0.01), "type": Type.RAIN})
		else:
			out.append({"at": snappedf(at, 0.01), "type": Type.OVERCAST})
	return out


## Plain-language forecast, e.g. "dry start, rain around lap 7, drying out around lap 11".
static func forecast_text(start: int, changes: Array, laps: int) -> String:
	var s: String = "%s start" % ("wet" if float(PRESETS[start]["wet"]) >= 0.5 else "dry")
	var wet: bool = float(PRESETS[start]["wet"]) >= 0.5
	for ch in changes:
		var lap := clampi(int(ceil(float(ch["at"]) * laps)), 1, laps)
		var w: bool = float(PRESETS[int(ch["type"])]["wet"]) >= 0.5
		if w and not wet:
			s += ", %s around lap %d" % ["a storm" if int(ch["type"]) == Type.STORM else "rain", lap]
		elif wet and not w:
			s += ", drying out around lap %d" % lap
		wet = w
	if changes.is_empty():
		s += ", no change expected"
	return s


func _process(delta: float) -> void:
	if _trans_to >= 0:
		_trans_t += delta
		var k := clampf(_trans_t / _trans_len, 0.0, 1.0)
		var to: Dictionary = PRESETS[_trans_to]
		_set_look(_from["preset"], to, k)
		grip = lerpf(float(_from["grip"]), float(to["grip"]), k)
		wetness = lerpf(float(_from["wet"]), float(to["wet"]), k)
		if int(to["rain"]) == 0 and k > 0.35:
			_rain.emitting = false
		_emit_t -= delta
		if k >= 1.0:
			current = _trans_to
			_trans_to = -1
			changed.emit(grip, wetness)
		elif _emit_t <= 0.0:
			_emit_t = 0.25
			changed.emit(grip, wetness)
	if follow:
		_rain.global_position = follow.global_position + Vector3(0, 18, 0)
