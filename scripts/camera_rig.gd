class_name CameraRig
extends Node3D
## Five switchable cameras: chase, cockpit, T-cam, nose, TV broadcast.

enum Mode { CHASE, COCKPIT, T_CAM, NOSE, TV }
const NAMES: Array[String] = ["Chase", "Cockpit", "T-Cam", "Nose", "TV Broadcast"]

# Cameras look down -Z; the car's nose is +Z, so mounted cameras turn 180 degrees.
const FLIP := Basis(Vector3.UP, PI)

var cam := Camera3D.new()
var car: Car
var track: Track
var mode: int = Mode.CHASE
var tv_pos := Vector3.INF


func _ready() -> void:
	cam.far = 2500.0
	add_child(cam)
	cam.current = true
	mode = clampi(Game.camera_mode, 0, NAMES.size() - 1)       # remembered from the last race
	_apply_mode()


func cycle() -> void:
	mode = (mode + 1) % NAMES.size()
	Game.camera_mode = mode
	Game.save_prefs()
	_apply_mode()


func mode_name() -> String:
	return NAMES[mode]


func _apply_mode() -> void:
	car.helmet.visible = mode == Mode.CHASE or mode == Mode.TV
	cam.near = 0.3 if mode == Mode.CHASE or mode == Mode.TV else 0.05
	if mode == Mode.CHASE:
		cam.global_position = _chase_target()


func _chase_target() -> Vector3:
	var yaw := Basis(Vector3.UP, car.global_basis.get_euler().y)
	return car.global_position + yaw * Vector3(0, 2.6, -7.5)


func _process(delta: float) -> void:
	var xf := car.global_transform
	var kmh := absf(car.forward_speed) * 3.6
	match mode:
		Mode.CHASE:
			cam.global_position = cam.global_position.lerp(_chase_target(), 1.0 - exp(-8.0 * delta))
			cam.look_at(xf.origin + xf.basis * Vector3(0, 0.8, 6), Vector3.UP)
			cam.fov = 70.0 + kmh * 0.08
		Mode.COCKPIT:
			cam.global_transform = xf * Transform3D(FLIP, Vector3(0, 0.72, 0.1))
			cam.fov = 85.0
		Mode.T_CAM:
			cam.global_transform = xf * Transform3D(FLIP, Vector3(0, 1.4, -0.9))
			cam.fov = 80.0
		Mode.NOSE:
			cam.global_transform = xf * Transform3D(FLIP, Vector3(0, 0.2, 2.9))
			cam.fov = 90.0
		Mode.TV:
			if tv_pos == Vector3.INF or tv_pos.distance_to(xf.origin) > 110.0:
				var idx := (track.nearest_index(xf.origin) + 14) % track.samples.size()
				tv_pos = track.samples[idx] + track.right_at(idx) * (Track.WIDTH * 0.5 + 14.0) + Vector3(0, 5, 0)
			cam.global_position = tv_pos
			cam.look_at(xf.origin, Vector3.UP)
			cam.fov = 40.0

