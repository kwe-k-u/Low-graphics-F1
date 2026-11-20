class_name RaceAudio
extends Node
## All race audio, on the "Race" bus: the player's engine (three layers blended by rpm plus an on-throttle rasp, overrun
## crackle, downshift blips, the rev limiter and a turbo whine), tyre squeal, wind, rain, kerb and gravel rumble, gear
## shifts, the crowd near the grandstands (and cheers for overtakes and the flag), start beeps, the pit wheel-gun, contact
## thumps, engineer radio squelch, and positional engines on every other car (with Doppler for the TV camera).
## Any sound can be replaced by a recording in res://audio/<name>.ogg (see SoundBank.override).
## Long races stay alive: the mix keeps moving (slow drifts in wind and crowd), and optional race music sits underneath.

const BUS := "Race"

var race: RaceManager
var rig: CameraRig
var weather: WeatherSystem
var engineer: RaceEngineer
var track: Track

var muted := false

var _eng_low: AudioStreamPlayer
var _eng_mid: AudioStreamPlayer
var _eng_high: AudioStreamPlayer
var _eng_rasp: AudioStreamPlayer
var _whine: AudioStreamPlayer
var _squeal: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _rain: AudioStreamPlayer
var _gravel: AudioStreamPlayer
var _kerb: AudioStreamPlayer
var _crowd: AudioStreamPlayer
var _sfx: Array[AudioStreamPlayer] = []
var _sfx_i := 0
var _bank := {}
var _engines3d := {}      # RaceEntry -> AudioStreamPlayer3D
var _prev_lights := 0
var _prev_state := -1
var _prev_gear := 1
var _prev_pit := 0
var _prev_pos := 0
var _prev_throttle := 0.0
var _hit_cooldown := 0.0
var _cheer_cd := 0.0
var _squeal_v := 0.0
var _hush := 1.0
var _fade := 0.0                     # fade-in of the race bus so nothing pops at start-up
var _jitter := {}                    # RaceEntry -> small pitch offset so idling engines don't phase-lock
var _gravel_v := 0.0
var _kerb_v := 0.0
var _blip := 0.0                     # downshift throttle blip: brief pitch lift
var _pops: Array[float] = []         # pending overrun pops (seconds from now)
var _clock := 0.0
var _finished_cheer := false
var _final_lap := false


func setup(r: RaceManager, c: CameraRig, w: WeatherSystem, e: RaceEngineer, t: Track) -> void:
	race = r
	rig = c
	weather = w
	engineer = e
	track = t
	_bank = {
		"engine_low": _s("engine_low", true, func() -> AudioStream: return SoundBank.engine2(200.0, [1.0, 0.75, 0.6, 0.45, 0.33, 0.24, 0.17, 0.11], 1.4, 0.16, 2.0, 3600.0)),
		"engine_mid": _s("engine_mid", true, func() -> AudioStream: return SoundBank.engine2(300.0, [1.0, 0.8, 0.58, 0.45, 0.32, 0.22, 0.14], 1.4, 0.13, 3.0, 4200.0)),
		"engine_high": _s("engine_high", true, func() -> AudioStream: return SoundBank.engine2(400.0, [1.0, 0.82, 0.64, 0.52, 0.42, 0.32, 0.24, 0.17, 0.11, 0.08], 1.5, 0.10, 3.0, 5200.0)),
		"engine_rasp": _s("engine_rasp", true, func() -> AudioStream: return SoundBank.engine2(300.0, [1.0, 0.2, 0.75, 0.15, 0.6, 0.1, 0.45, 0.1, 0.3], 2.4, 0.35, 4.0, 5500.0)),
		"engine_other": _s("engine_other", true, func() -> AudioStream: return SoundBank.engine(300.0, [1.0, 0.75, 0.55, 0.42, 0.3, 0.2, 0.12], 1.3, 0.12)),
		"whine": _s("whine", true, func() -> AudioStream: return SoundBank.whine()),
		"squeal": _s("squeal", true, func() -> AudioStream: return SoundBank.tyre_squeal()),
		"wind": _s("wind", true, func() -> AudioStream: return SoundBank.wind()),
		"rain": _s("rain", true, func() -> AudioStream: return SoundBank.rain()),
		"gravel": _s("gravel", true, func() -> AudioStream: return SoundBank.gravel()),
		"kerb": _s("kerb", true, func() -> AudioStream: return SoundBank.kerb()),
		"crowd": _s("crowd", true, func() -> AudioStream: return SoundBank.crowd()),
		"cheer": _s("cheer", false, func() -> AudioStream: return SoundBank.cheer()),
		"pop": _s("pop", false, func() -> AudioStream: return SoundBank.pop()),
		"beep": _s("beep", false, func() -> AudioStream: return SoundBank.beep(660.0, 0.14)),
		"go": _s("go", false, func() -> AudioStream: return SoundBank.beep(1320.0, 0.55)),
		"shift": _s("shift", false, func() -> AudioStream: return SoundBank.shift()),
		"thump": _s("thump", false, func() -> AudioStream: return SoundBank.thump()),
		"gun": _s("gun", false, func() -> AudioStream: return SoundBank.wheel_gun()),
		"radio": _s("radio", false, func() -> AudioStream: return SoundBank.radio()),
	}
	_eng_low = _loop("engine_low")
	_eng_mid = _loop("engine_mid")
	_eng_high = _loop("engine_high")
	_eng_rasp = _loop("engine_rasp")
	_whine = _loop("whine")
	_squeal = _loop("squeal")
	_wind = _loop("wind")
	_rain = _loop("rain")
	_gravel = _loop("gravel")
	_kerb = _loop("kerb")
	_crowd = _loop("crowd")
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		add_child(p)
		_sfx.append(p)
	# Positional engines on every car (the player's is only used from the TV camera).
	for entry in race.entries:
		var p3 := AudioStreamPlayer3D.new()
		p3.stream = _bank["engine_other"]
		p3.bus = BUS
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
	# Safety net: a limiter on the master bus so many engines can never clip, and the race bus starts silent.
	if AudioServer.get_bus_effect_count(0) == 0:        # once per run, not once per race scene
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -2.0
		AudioServer.add_bus_effect(0, limiter)
	_set_bus_db(-60.0)
	# Race music (Settings): quiet under the engines, or off.
	if Game.music != null:
		if Game.race_music > 0:
			Game.music.play_track("race", 0.35 if Game.race_music == 1 else 0.7)
		else:
			Game.music.stop()


## A recorded override if one exists, else the generated sound.
func _s(name: String, loop: bool, gen: Callable) -> AudioStream:
	var rec := SoundBank.override(name, loop)
	return rec if rec != null else gen.call()


func _bus() -> int:
	var i := AudioServer.get_bus_index(BUS)
	return i if i >= 0 else 0


func _set_bus_db(db: float) -> void:
	var i := _bus()
	if i == 0:
		return                    # no race bus (should not happen): leave the master alone
	AudioServer.set_bus_volume_db(i, db)


func _loop(bank_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = _bank[bank_name]
	p.bus = BUS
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
	AudioServer.set_bus_mute(_bus(), muted)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), muted)
	return muted


func _exit_tree() -> void:
	AudioServer.set_bus_mute(_bus(), false)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), false)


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
	_clock += delta
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	_cheer_cd = maxf(_cheer_cd - delta, 0.0)
	# Fade the race bus in over ~2.5 s (to the effects volume) and keep the grid hushed until the lights go out.
	_fade = minf(_fade + delta / 2.5, 1.0)
	if not muted:
		_set_bus_db(linear_to_db(maxf(_fade * _fade * Game.effects_volume, 0.001)))
	var on_grid := race.state == RaceManager.State.GRID or race.state == RaceManager.State.COUNTDOWN
	_hush = lerpf(_hush, 0.5 if on_grid else 1.0, 1.0 - exp(-3.0 * delta))
	var p := race.player
	var car := p.car
	var mode := rig.mode
	var inside := mode == CameraRig.Mode.COCKPIT or mode == CameraRig.Mode.T_CAM or mode == CameraRig.Mode.NOSE
	var tv := mode == CameraRig.Mode.TV

	# --- player engine: firing frequency of a V6 is rpm/60*3. Three layers across the rev range.
	_blip = maxf(_blip - delta * 6.0, 0.0)
	var rpm := car.rpm * (1.0 + 0.10 * _blip)
	var rpm_f := clampf((rpm - 4500.0) / 10500.0, 0.0, 1.0)
	var f_fire := rpm / 60.0 * 3.0
	var thr := car.throttle_in
	var load := lerpf(0.45, 1.0, thr)
	var near := (0.0 if tv else (1.6 if inside else 1.2)) * _hush
	var limiter := 1.0
	if car.rpm > 14700.0 and thr > 0.9:
		limiter = 0.55 + 0.45 * (1.0 if fmod(_clock * 28.0, 1.0) < 0.5 else 0.0)   # bouncing off the limiter
	_eng_low.pitch_scale = clampf(f_fire / 200.0, 0.2, 3.95)
	_eng_mid.pitch_scale = clampf(f_fire / 300.0, 0.2, 3.95)
	_eng_high.pitch_scale = clampf(f_fire / 400.0, 0.2, 3.95)
	_eng_rasp.pitch_scale = clampf(f_fire / 300.0, 0.2, 3.95)
	var w_low := clampf(1.0 - rpm_f * 2.0, 0.0, 1.0)
	var w_high := clampf(rpm_f * 2.0 - 1.0, 0.0, 1.0)
	var w_mid := 1.0 - maxf(w_low, w_high) * 0.85
	_eng_low.volume_db = _db(near * load * limiter * w_low * 0.9)
	_eng_mid.volume_db = _db(near * load * limiter * w_mid * 0.8)
	_eng_high.volume_db = _db(near * load * limiter * w_high * 0.9)
	_eng_rasp.volume_db = _db(near * limiter * thr * thr * (0.15 + 0.55 * rpm_f) * 0.45)
	var spd := car.speed_kmh()
	_whine.pitch_scale = clampf(0.6 + rpm_f * 0.9 + spd / 900.0, 0.3, 3.0)
	_whine.volume_db = _db(near * (0.02 + 0.06 * thr * rpm_f) * (0.5 if not inside else 1.0))
	# Overrun crackle: lift off sharply at high revs and the exhaust pops a few times.
	if race.is_racing() and _prev_throttle > 0.6 and thr < 0.15 and car.rpm > 9000.0 and _pops.is_empty() and randf() < 0.75:
		for k in randi_range(2, 5):
			_pops.append(randf_range(0.03, 0.7))
	_prev_throttle = thr
	for i in range(_pops.size() - 1, -1, -1):
		_pops[i] -= delta
		if _pops[i] <= 0.0:
			_pops.remove_at(i)
			if not tv:
				play("pop", _db(near * randf_range(0.18, 0.4)), randf_range(0.8, 1.25))

	# --- positional engines (everyone else always; the player only on the TV camera)
	for e in race.entries:
		var p3: AudioStreamPlayer3D = _engines3d[e]
		var vol := 0.85 * _hush
		if e == p:
			vol = vol if tv else 0.0
		p3.pitch_scale = clampf(e.car.rpm / 60.0 * 3.0 / 300.0 * float(_jitter[e]), 0.2, 3.95)
		p3.volume_db = _db(vol * lerpf(0.55, 1.0, e.car.throttle_in))

	# --- tyres, wind, surface. The wind is quieter than before and drifts slowly, so it never becomes a flat hiss.
	var squeal_target := clampf((car.slip - 1.0) / 1.0, 0.0, 1.0) * clampf(spd / 30.0, 0.0, 1.0)
	_squeal_v = lerpf(_squeal_v, squeal_target, 1.0 - exp(-12.0 * delta))
	_squeal.volume_db = _db(_squeal_v * 0.4)
	_squeal.pitch_scale = 0.85 + 0.35 * _squeal_v + spd / 900.0
	var drift := 0.8 + 0.2 * sin(_clock * 0.37) * sin(_clock * 0.13 + 1.0)
	var wind_v := pow(clampf(spd / 330.0, 0.0, 1.0), 2.0) * (1.0 if inside else 0.55) * drift
	_wind.volume_db = _db(wind_v * 0.45)
	_wind.pitch_scale = 0.8 + wind_v * 0.5
	_rain.volume_db = _db(weather.wetness * (0.5 if inside else 0.32))
	var surf := p.surface
	var on_track := p.in_pit_sequence() or surf == Track.Surface.TRACK or surf == Track.Surface.KERB
	var gravel_target := 0.0 if on_track else clampf(spd / 120.0, 0.0, 1.0)
	_gravel_v = lerpf(_gravel_v, gravel_target, 1.0 - exp(-8.0 * delta))
	_gravel.volume_db = _db(_gravel_v * 0.6)
	_gravel.pitch_scale = 0.6 + _gravel_v * 0.6
	var kerb_target := clampf(spd / 140.0, 0.0, 1.0) if surf == Track.Surface.KERB and not p.in_pit_sequence() else 0.0
	_kerb_v = lerpf(_kerb_v, kerb_target, 1.0 - exp(-20.0 * delta))
	_kerb.volume_db = _db(_kerb_v * 0.55)
	_kerb.pitch_scale = 0.7 + _kerb_v * 0.6

	# --- the crowd: loudest along the start/finish straight (the grandstands), a murmur elsewhere.
	var n := track.samples.size()
	var from_line := float(mini(p.last_idx, n - p.last_idx)) * Track.STEP
	var crowd_v := (0.06 + 0.4 * clampf(1.0 - from_line / 380.0, 0.0, 1.0)) * (0.7 + 0.3 * sin(_clock * 0.21)) * _hush
	if tv:
		crowd_v *= 1.4
	_crowd.volume_db = _db(crowd_v * 0.5)
	if race.is_racing():
		if _prev_pos > 0 and p.position < _prev_pos and _cheer_cd <= 0.0 and not p.in_pit_sequence():
			_cheer_cd = 7.0
			play("cheer", _db(0.12 + 0.25 * clampf(1.0 - from_line / 500.0, 0.0, 1.0)), randf_range(0.95, 1.05))
		_prev_pos = p.position
	# Final lap: the race music steps up (if there is a final-lap recording).
	if not _final_lap and race.is_racing() and Game.music != null and Game.race_music > 0 and not race.order.is_empty() 			and race.order[0].lap_count + 1 >= race.laps and race.laps > 1:
		_final_lap = true
		if race.verbose:
			print("[audio] final lap: race music -> ", "race_final")
		Game.music.play_track("race_final", 0.35 if Game.race_music == 1 else 0.7)
	if p.finished and not _finished_cheer:
		_finished_cheer = true
		play("cheer", _db(0.55 if p.position <= 3 else 0.3))

	# --- one-shots
	if race.state == RaceManager.State.COUNTDOWN and race.lights != _prev_lights and race.lights > 0:
		play("beep", -12.0)
	_prev_lights = race.lights
	if race.state != _prev_state:
		if race.state == RaceManager.State.RACING:
			play("go", -8.0)
		_prev_state = race.state
	if car.gear_index != _prev_gear and race.is_racing() and race.race_time > 1.0:
		play("shift", linear_to_db(lerpf(0.10, 0.30, thr)), randf_range(0.92, 1.08))
		if car.gear_index < _prev_gear:
			_blip = 1.0                                  # heel-and-toe blip on the way down
	_prev_gear = car.gear_index
	if p.pit_state != _prev_pit:
		if p.pit_state == RaceEntry.Pit.SERVICE:
			play("gun", -4.0)
		elif _prev_pit == RaceEntry.Pit.SERVICE:
			play("gun", -6.0, 1.15)
		_prev_pit = p.pit_state
