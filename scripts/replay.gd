class_name Replay
extends Node
## Records every car's position and orientation ten times a second during the race. After the flag the race can be
## watched back: the cars are frozen and moved along the recording, the camera follows the watched car, and the
## highlights (overtakes, incidents, the finish) can be jumped to.

const HZ := 10.0
const SPEEDS: Array[float] = [1.0, 2.0, 0.5]

var race: RaceManager
var times := PackedFloat32Array()
var frames: Array[PackedFloat32Array] = []     # per frame: 7 floats per entry (position xyz, rotation quaternion xyzw)
var highlights: Array[Dictionary] = []         # {t, text}
var playing := false
var play_t := 0.0
var speed_i := 0
var _acc := 0.0
var _resume := []                              # [transform, freeze] per entry, restored when the replay stops


func _physics_process(delta: float) -> void:
	var __t := Perf.t()
	_physics_tick(delta)
	Perf.add("replay", __t)


func _physics_tick(delta: float) -> void:
	if race == null:
		return
	if playing:
		_play(delta)
		return
	if race.state != RaceManager.State.RACING:
		return
	_acc += delta
	if _acc < 1.0 / HZ:
		return
	_acc = 0.0
	var f := PackedFloat32Array()
	f.resize(race.entries.size() * 7)
	for i in race.entries.size():
		var c := race.entries[i].car
		var q := c.global_basis.get_rotation_quaternion()
		var p := c.global_position
		f[i * 7] = p.x
		f[i * 7 + 1] = p.y
		f[i * 7 + 2] = p.z
		f[i * 7 + 3] = q.x
		f[i * 7 + 4] = q.y
		f[i * 7 + 5] = q.z
		f[i * 7 + 6] = q.w
	times.append(race.race_time)
	frames.append(f)


func connect_race(r: RaceManager) -> void:
	race = r
	r.overtake.connect(func(e: RaceEntry, passed: RaceEntry) -> void: mark("%s passes %s for P%d" % [e.name, passed.name, e.position], 4.0))
	r.incident.connect(func(e: RaceEntry, _t: String) -> void: mark("Incident: %s" % e.name, 3.0))
	r.car_failed.connect(func(e: RaceEntry, _k: String, _t: String) -> void: mark("%s in trouble" % e.name, 3.0))


## A moment worth seeing again; `lead` = seconds of run-up before it.
func mark(text: String, lead := 3.0) -> void:
	var t := maxf(race.race_time - lead, 0.0)
	if not highlights.is_empty() and t - float(highlights[highlights.size() - 1]["t"]) < 4.0:
		return
	highlights.append({"t": t, "text": text})


func available() -> bool:
	return times.size() > 20


func start(from_t := -1.0) -> void:
	if not available():
		return
	if not playing:
		_resume.clear()
		for e in race.entries:
			_resume.append([e.car.global_transform, e.car.freeze])
			e.car.freeze = true
	playing = true
	play_t = from_t if from_t >= 0.0 else maxf(times[times.size() - 1] - 30.0, times[0])


func stop() -> void:
	if not playing:
		return
	playing = false
	for i in race.entries.size():
		if i < _resume.size():
			race.entries[i].car.global_transform = _resume[i][0]
			race.entries[i].car.freeze = _resume[i][1]


func next_highlight() -> String:
	for h in highlights:
		if float(h["t"]) > play_t + 1.0:
			start(float(h["t"]))
			return String(h["text"])
	if not highlights.is_empty():
		start(float(highlights[0]["t"]))
		return String(highlights[0]["text"])
	start()
	return "Last 30 seconds"


func cycle_speed() -> float:
	speed_i = (speed_i + 1) % SPEEDS.size()
	return SPEEDS[speed_i]


func _play(delta: float) -> void:
	play_t += delta * SPEEDS[speed_i]
	if play_t >= times[times.size() - 1]:
		play_t = times[times.size() - 1]
	var i := times.bsearch(play_t) - 1
	i = clampi(i, 0, times.size() - 2)
	var span := maxf(times[i + 1] - times[i], 0.001)
	var w := clampf((play_t - times[i]) / span, 0.0, 1.0)
	var a := frames[i]
	var b := frames[i + 1]
	for k in race.entries.size():
		var o := k * 7
		if o + 6 >= a.size() or o + 6 >= b.size():
			continue
		var pa := Vector3(a[o], a[o + 1], a[o + 2])
		var pb := Vector3(b[o], b[o + 1], b[o + 2])
		var qa := Quaternion(a[o + 3], a[o + 4], a[o + 5], a[o + 6])
		var qb := Quaternion(b[o + 3], b[o + 4], b[o + 5], b[o + 6])
		var car := race.entries[k].car
		car.global_transform = Transform3D(Basis(qa.slerp(qb, w)), pa.lerp(pb, w))
		car.linear_velocity = (pb - pa) / span
