class_name GhostLap
extends Node3D
## Practice ghost: records the player's laps and replays the fastest clean one as a translucent car, with a live time delta
## (negative = you are ahead of your best lap at this point of the track).

const RATE := 0.05                 # seconds between recorded samples

var race: RaceManager
var track: Track

var _rec_t := PackedFloat32Array()
var _rec_x := PackedVector3Array()
var _rec_yaw := PackedFloat32Array()
var _rec_idx := PackedInt32Array()
var _best_t := PackedFloat32Array()
var _best_x := PackedVector3Array()
var _best_yaw := PackedFloat32Array()
var _best_time := -1.0
var _time_at_idx := PackedFloat32Array()      # best lap: seconds at which each track sample was reached
var _seen_lap := -1.0
var _clock := 0.0
var _dirty := false                            # the lap in progress included a pit stop or a reset
var _last_resets := 0
var _mesh: Node3D
var _delta := 0.0


func _ready() -> void:
	_mesh = Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.9, 1.0, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(0.2, 0.8, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var parts := [[Vector3(1.0, 0.45, 4.3), Vector3(0, 0.45, 0)], [Vector3(0.45, 0.4, 1.4), Vector3(0, 0.8, -0.3)], [Vector3(2.0, 0.12, 0.5), Vector3(0, 0.3, 2.1)], [Vector3(1.9, 0.5, 0.35), Vector3(0, 0.55, -2.0)]]
	for p in parts:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = p[0]
		m.mesh = b
		m.material_override = mat
		m.position = p[1]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mesh.add_child(m)
	_mesh.visible = false
	add_child(_mesh)
	_time_at_idx.resize(track.samples.size())


func has_lap() -> bool:
	return _best_time > 0.0 and _mesh != null and _mesh.visible


func delta() -> float:
	return _delta


func best_time() -> float:
	return _best_time


func _physics_process(dt: float) -> void:
	var __t := Perf.t()
	_physics_tick(dt)
	Perf.add("ghost_lap", __t)


func _physics_tick(dt: float) -> void:
	if race == null or not race.is_racing():
		return
	var p := race.player
	if p.resets != _last_resets:
		_last_resets = p.resets
		_dirty = true
	if p.in_pit_sequence():
		_dirty = true
	# A lap just ended.
	if p.last_lap > 0.0 and absf(p.last_lap - _seen_lap) > 0.0001:
		_seen_lap = p.last_lap
		if not _dirty and _rec_t.size() > 20 and (_best_time < 0.0 or p.last_lap < _best_time - 0.0005):
			_store(p.last_lap)
		_rec_t.clear()
		_rec_x.clear()
		_rec_yaw.clear()
		_rec_idx.clear()
		_dirty = false
		_clock = 0.0
	if p.lap_count < 0:
		return
	var lap_t := race.race_time - p.lap_start
	_clock += dt
	if _clock >= RATE:
		_clock = 0.0
		_rec_t.append(lap_t)
		_rec_x.append(p.car.global_position)
		_rec_yaw.append(p.car.global_basis.get_euler().y)
		_rec_idx.append(p.last_idx)
	if _best_time > 0.0:
		_play(lap_t, p)
	else:
		_mesh.visible = false


func _store(time: float) -> void:
	_best_time = time
	_best_t = _rec_t.duplicate()
	_best_x = _rec_x.duplicate()
	_best_yaw = _rec_yaw.duplicate()
	var n := track.samples.size()
	var last := 0.0
	var k := 0
	for i in n:
		while k < _rec_idx.size() - 1 and _rec_idx[k] < i:
			k += 1
		last = _rec_t[k] if k < _rec_t.size() else last
		_time_at_idx[i] = last


func _play(lap_t: float, p: RaceEntry) -> void:
	var i := 0
	while i < _best_t.size() - 1 and _best_t[i + 1] < lap_t:
		i += 1
	if lap_t > _best_time + 1.0 or _best_t.size() < 2:
		_mesh.visible = false
	else:
		var j := mini(i + 1, _best_t.size() - 1)
		var span := maxf(_best_t[j] - _best_t[i], 0.001)
		var f := clampf((lap_t - _best_t[i]) / span, 0.0, 1.0)
		_mesh.visible = true
		_mesh.global_position = _best_x[i].lerp(_best_x[j], f)
		_mesh.rotation = Vector3(0, lerp_angle(_best_yaw[i], _best_yaw[j], f), 0)
	_delta = lap_t - _time_at_idx[clampi(p.last_idx, 0, _time_at_idx.size() - 1)]
