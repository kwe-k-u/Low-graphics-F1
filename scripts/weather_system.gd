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
	return PRESETS[current]["name"]


func apply(type: int) -> void:
	current = type
	var p: Dictionary = PRESETS[type]
	grip = p["grip"]
	wetness = p["wet"]
	var night := Color(0.02, 0.03, 0.08)
	var top: Color = p["top"].lerp(night, 1.0 - daylight)
	var hor: Color = p["hor"].lerp(Color(0.05, 0.06, 0.12), 1.0 - daylight)
	_sky_mat.sky_top_color = top
	_sky_mat.sky_horizon_color = hor
	_sky_mat.ground_horizon_color = hor
	_sky_mat.ground_bottom_color = hor.darkened(0.4)
	_env.fog_density = p["fog"]
	_env.fog_light_color = hor
	_env.ambient_light_energy = lerpf(2.4, 1.0, daylight)
	_sun.light_energy = float(p["sun"]) * lerpf(0.35, 1.0, daylight)
	var count: int = p["rain"]
	_rain.emitting = count > 0
	if count > 0:
		_rain.amount = maxi(int(count * rain_scale), 50)
	changed.emit(grip, p["wet"])


func _process(_delta: float) -> void:
	if follow:
		_rain.global_position = follow.global_position + Vector3(0, 18, 0)
