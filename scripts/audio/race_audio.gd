class_name RaceAudio
extends Node
## All race audio: the player's engine (two pitch-shifted layers blended by rpm), tyre squeal, wind, rain,
## kerb/grass rumble, gear shifts, start beeps, pit wheel-gun, contact thumps, engineer radio squelch,
## and positional engines on every other car (with Doppler for the TV camera).

var race: RaceManager
var rig: CameraRig
var weather: WeatherSystem
var engineer: RaceEngineer
var track: Track

var muted := false

var _eng_low: AudioStreamPlayer
var _eng_high: AudioStreamPlayer
var _squeal: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _gravel: AudioStreamPlayer
var _sfx: Array[AudioStreamPlayer] = []
var _sfx_i := 0
var _bank := {}
var _engines3d := {}      # RaceEntry -> AudioStreamPlayer3D
var _prev_lights := 0
var _prev_state := -1
var _prev_gear := 1
var _prev_pit := 0
var _hit_cooldown := 0.0
var _squeal_v := 0.0
var _hush := 1.0
var _fade := 0.0                     # master fade-in so nothing pops at start-up
var _jitter := {}                    # RaceEntry -> small pitch offset so idling engines don't phase-lock
var _gravel_v := 0.0


func setup(r: RaceManager, c: CameraRig, w: WeatherSystem, e: RaceEngineer, t: Track) -> void:
	race = r
	rig = c
	weather = w
	engineer = e
	track = t
	_bank = {
		"engine_low": SoundBank.engine(200.0, [1.0, 0.7, 0.55, 0.4, 0.3, 0.22, 0.16, 0.1], 1.3, 0.15),
		"engine_high": SoundBank.engine(400.0, [1.0, 0.8, 0.62, 0.5, 0.4, 0.3, 0.22, 0.16, 0.1, 0.08], 1.4, 0.10),
		"engine_mid": SoundBank.engine(300.0, [1.0, 0.75, 0.55, 0.42, 0.3, 0.2, 0.12], 1.3, 0.12),
		"squeal": SoundBank.tyre_squeal(),
		"wind": SoundBank.wind(),
		"rain": SoundBank.rain(),
		"gravel": SoundBank.gravel(),
		"beep": SoundBank.beep(660.0, 0.14),
		"go": SoundBank.beep(1320.0, 0.55),
		"shift": SoundBank.shift(),
		"thump": SoundBank.thump(),
		"gun": SoundBank.wheel_gun(),
		"radio": SoundBank.radio(),
	}
	_eng_low = _loop("engine_low")
	_eng_high = _loop("engine_high")
	_squeal = _loop("squeal")
	_wind = _loop("wind")
	_rain = _loop("rain")
	_gravel = _loop("gravel")
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx.append(p)
	# Positional engines on every car (the player's is only used from the TV camera).
	for entry in race.entries:
		var p3 := AudioStreamPlayer3D.new()
		p3.stream = _bank["engine_mid"]
		p3.unit_size = 14.0
		p3.max_distance = 260.0
		p3.max_polyphony = 1
		p3.volume_db = -80.0
		p3.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		entry.car.add_child(p3)
		p3.play(randf() * 0.5)                         # different loop phase per car
		_engines3d[entry] = p3
		_jitter[entry] = randf_range(0.97, 1.03)
	engineer.radio.connect(_on_radio)
	race.player.car.body_entered.connect(_on_hit)
	# Safety net: a limiter on the master bus so many engines can never clip, and start silent.
	if AudioServer.get_bus_effect_count(0) == 0:        # once per run, not once per race scene
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -2.0
		AudioServer.add_bus_effect(0, limiter)
	AudioServer.set_bus_volume_db(0, -60.0)


func _loop(bank_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = _bank[bank_name]
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p


func play(bank_name: String, volume_db := 0.0, pitch := 1.0) -> void:
	var p := _sfx[_sfx_i]
	_sfx_i = (_sfx_i + 1) % _sfx.size()
	p.stream = _bank[bank_name]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(0, muted)
	return muted


func _on_radio(_text: String, urgency: int) -> void:
	play("radio", -17.0 + urgency * 2.0, 0.92 + urgency * 0.05)


func _on_hit(body: Node) -> void:
	if _hit_cooldown > 0.0 or not (body is Car) or not race.is_racing():
		return   # ignore the spawn drop and ground contacts
	_hit_cooldown = 0.25
	var s := race.player.car.linear_velocity.length()
	play("thump", linear_to_db(clampf(s / 80.0, 0.1, 0.6)), randf_range(0.9, 1.1))


func _db(v: float) -> float:
	return linear_to_db(maxf(v, 0.00001))


func _process(delta: float) -> void:
	if race == null:
		return
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	# Fade the whole mix in over ~2.5 s and keep the grid hushed until the lights go out.
	_fade = minf(_fade + delta / 2.5, 1.0)
	if not muted:
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(_fade * _fade, 0.001)))
	var on_grid := race.state == RaceManager.State.GRID or race.state == RaceManager.State.COUNTDOWN
	_hush = lerpf(_hush, 0.5 if on_grid else 1.0, 1.0 - exp(-3.0 * delta))
	var p := race.player
	var car := p.car
	var mode := rig.mode
	var inside := mode == CameraRig.Mode.COCKPIT or mode == CameraRig.Mode.T_CAM or mode == CameraRig.Mode.NOSE
	var tv := mode == CameraRig.Mode.TV

	# --- player engine: firing frequency of a V6 is rpm/60*3.
	var rpm_f := clampf((car.rpm - 4500.0) / 10500.0, 0.0, 1.0)
	var f_fire := car.rpm / 60.0 * 3.0
	var load := lerpf(0.5, 1.0, car.throttle_in)
	var near := (0.0 if tv else (1.6 if inside else 1.2)) * _hush
	_eng_low.pitch_scale = clampf(f_fire / 200.0, 0.2, 3.95)
	_eng_high.pitch_scale = clampf(f_fire / 400.0, 0.2, 3.95)
	_eng_low.volume_db = _db(near * load * lerpf(1.0, 0.35, rpm_f))
	_eng_high.volume_db = _db(near * load * lerpf(0.25, 1.0, rpm_f))

	# --- positional engines (everyone else always; the player only on the TV camera)
	for e in race.entries:
		var p3: AudioStreamPlayer3D = _engines3d[e]
		var vol := 0.85 * _hush
		if e == p:
			vol = vol if tv else 0.0
		p3.pitch_scale = clampf(e.car.rpm / 60.0 * 3.0 / 300.0 * float(_jitter[e]), 0.2, 3.95)
		p3.volume_db = _db(vol * lerpf(0.55, 1.0, e.car.throttle_in))

	# --- tyres, wind, surface
	var spd := car.speed_kmh()
	var squeal_target := clampf((car.slip - 1.0) / 1.0, 0.0, 1.0) * clampf(spd / 30.0, 0.0, 1.0)
	_squeal_v = lerpf(_squeal_v, squeal_target, 1.0 - exp(-12.0 * delta))
	_squeal.volume_db = _db(_squeal_v * 0.4)
	_squeal.pitch_scale = 0.85 + 0.35 * _squeal_v + spd / 900.0
	var wind_v := pow(clampf(spd / 330.0, 0.0, 1.0), 2.0) * (1.0 if inside else 0.55)
	_wind.volume_db = _db(wind_v * 0.7)
	_wind.pitch_scale = 0.8 + wind_v * 0.5
	_rain.volume_db = _db(weather.wetness * (0.5 if inside else 0.32))
	var on_track := p.in_pit_sequence() or track.lateral_distance(car.global_position, p.last_idx) < Track.WIDTH * 0.5 + 0.5
	var gravel_target := 0.0 if on_track else clampf(spd / 120.0, 0.0, 1.0)
	_gravel_v = lerpf(_gravel_v, gravel_target, 1.0 - exp(-8.0 * delta))
	_gravel.volume_db = _db(_gravel_v * 0.6)
	_gravel.pitch_scale = 0.6 + _gravel_v * 0.6

	# --- one-shots
	if race.state == RaceManager.State.COUNTDOWN and race.lights != _prev_lights and race.lights > 0:
		play("beep", -12.0)
	_prev_lights = race.lights
	if race.state != _prev_state:
		if race.state == RaceManager.State.RACING:
			play("go", -8.0)
		_prev_state = race.state
	if car.gear_index != _prev_gear and race.is_racing() and race.race_time > 1.0:
		play("shift", linear_to_db(lerpf(0.10, 0.30, car.throttle_in)), randf_range(0.92, 1.08))
	_prev_gear = car.gear_index
	if p.pit_state != _prev_pit:
		if p.pit_state == RaceEntry.Pit.SERVICE:
			play("gun", -4.0)
		elif _prev_pit == RaceEntry.Pit.SERVICE:
			play("gun", -6.0, 1.15)
		_prev_pit = p.pit_state
