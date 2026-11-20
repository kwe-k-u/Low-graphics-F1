class_name SoundBank
extends RefCounted
## Procedurally generated sound effects (no asset files). Everything is rendered once at startup into tiny
## 16 kHz mono AudioStreamWAVs; engines and loops are then just pitch/volume-shifted at runtime, which is
## very cheap on the CPU. Swap any of these for recorded samples later by returning a loaded stream instead.

const RATE := 16000


const HI_RATE := 22050            # engines: a little brighter than the effects
const OVERRIDE_DIR := "res://audio/"


## A recorded sample dropped into res://audio/<name>.ogg / .wav / .mp3 replaces the generated one (looping ones loop).
static func override(name: String, loop := false) -> AudioStream:
	for ext in ["ogg", "wav", "mp3"]:
		var path := "%s%s.%s" % [OVERRIDE_DIR, name, ext]
		if ResourceLoader.exists(path):
			var st: AudioStream = load(path)
			if st is AudioStreamOggVorbis:
				(st as AudioStreamOggVorbis).loop = loop
			elif st is AudioStreamMP3:
				(st as AudioStreamMP3).loop = loop
			elif st is AudioStreamWAV and loop:
				(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			return st
	return null


static func _wav(data: PackedFloat32Array, loop := false, rate := RATE) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = data.size()
	return w


static func _normalize(d: PackedFloat32Array, peak := 0.9) -> PackedFloat32Array:
	var m := 0.0001
	for v in d:
		m = maxf(m, absf(v))
	for i in d.size():
		d[i] = d[i] / m * peak
	return d


static func _white(n: int, seed_value := 1) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var d := PackedFloat32Array()
	d.resize(n)
	for i in n:
		d[i] = rng.randf_range(-1.0, 1.0)
	return d


## One-pole low-pass.
static func _lowpass(d: PackedFloat32Array, hz: float, rate := RATE) -> PackedFloat32Array:
	var a := exp(-TAU * hz / rate)
	var y := 0.0
	var out := PackedFloat32Array()
	out.resize(d.size())
	for i in d.size():
		y = (1.0 - a) * d[i] + a * y
		out[i] = y
	return out


static func _highpass(d: PackedFloat32Array, hz: float) -> PackedFloat32Array:
	var lp := _lowpass(d, hz)
	var out := PackedFloat32Array()
	out.resize(d.size())
	for i in d.size():
		out[i] = d[i] - lp[i]
	return out


## Resonant band-pass biquad (RBJ cookbook).
static func _bandpass(d: PackedFloat32Array, fc: float, q: float) -> PackedFloat32Array:
	var w0 := TAU * fc / RATE
	var alpha := sin(w0) / (2.0 * q)
	var a0 := 1.0 + alpha
	var b0 := alpha / a0
	var b2 := -alpha / a0
	var a1 := -2.0 * cos(w0) / a0
	var a2 := (1.0 - alpha) / a0
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var out := PackedFloat32Array()
	out.resize(d.size())
	for i in d.size():
		var x0 := d[i]
		var y0 := b0 * x0 + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x0
		y2 = y1
		y1 = y0
		out[i] = y0
	return out


## Periodic engine tone. `f0` must give whole cycles in the 0.5 s loop (any even number of Hz).
## Kept deliberately soft: normalised harmonics, mild saturation, low-passed, and a low peak level so that
## nine engines on the grid add up to something pleasant instead of clipping.
static func engine(f0: float, harmonics: Array, drive: float, rasp: float) -> AudioStreamWAV:
	var n := RATE / 2
	var d := PackedFloat32Array()
	d.resize(n)
	var noise := _lowpass(_white(n, 11), 2500.0)
	var total := 0.0
	for h in harmonics:
		total += float(h)
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for h in harmonics.size():
			s += float(harmonics[h]) * sin(TAU * f0 * (h + 1) * t + h * 0.9)
		s /= total
		var burble := 1.0 + 0.10 * sin(TAU * (f0 * 0.2) * t)            # uneven firing = life (whole cycles per loop)
		d[i] = tanh(drive * s * burble + rasp * noise[i])
	# Filter two periods and keep the second: the filter has settled, so the loop seam is click-free.
	var twice := PackedFloat32Array()
	twice.append_array(d)
	twice.append_array(d)
	twice = _lowpass(twice, 2800.0)
	return _wav(_normalize(twice.slice(n), 0.45), true)


static func tyre_squeal() -> AudioStreamWAV:
	var n := RATE
	var d := _bandpass(_white(n, 21), 2300.0, 7.0)
	var d2 := _bandpass(_white(n, 22), 3400.0, 9.0)
	for i in n:
		var t := float(i) / RATE
		d[i] = (d[i] + 0.6 * d2[i]) * (0.75 + 0.25 * sin(TAU * 14.0 * t))   # scrubbing flutter, 14 whole cycles
	return _wav(_normalize(d, 0.8), true)


static func wind() -> AudioStreamWAV:
	var n := RATE * 2
	var d := _lowpass(_white(n, 31), 900.0)
	for i in n:
		d[i] *= 1.0 + 0.2 * sin(TAU * 0.5 * float(i) / RATE)
	return _wav(_normalize(d, 0.8), true)


static func rain() -> AudioStreamWAV:
	var n := RATE * 2
	var d := _highpass(_lowpass(_white(n, 41), 6500.0), 1200.0)
	return _wav(_normalize(d, 0.8), true)


static func gravel() -> AudioStreamWAV:
	var n := RATE
	var d := _bandpass(_white(n, 51), 500.0, 1.2)
	for i in n:
		d[i] *= 0.6 + 0.4 * sin(TAU * 23.0 * float(i) / RATE)
	return _wav(_normalize(d, 0.8), true)


static func _env_noise(seconds: float, fc: float, q: float, decay: float, seed_value: int) -> PackedFloat32Array:
	var n := int(RATE * seconds)
	var d := _bandpass(_white(n, seed_value), fc, q)
	for i in n:
		d[i] *= exp(-decay * float(i) / RATE)
	return d


static func beep(freq: float, seconds: float) -> AudioStreamWAV:
	var n := int(RATE * seconds)
	var d := PackedFloat32Array()
	d.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.005, 1.0) * minf((seconds - t) / 0.03, 1.0)
		d[i] = sin(TAU * freq * t) * env
	return _wav(_normalize(d, 0.45))


static func shift() -> AudioStreamWAV:
	var d := _env_noise(0.16, 700.0, 0.8, 22.0, 61)
	for i in d.size():
		d[i] += 0.9 * sin(TAU * 80.0 * float(i) / RATE) * exp(-30.0 * float(i) / RATE)
	return _wav(_normalize(d, 0.6))


static func thump() -> AudioStreamWAV:
	var d := _env_noise(0.35, 220.0, 0.7, 11.0, 71)
	for i in d.size():
		d[i] += 1.2 * sin(TAU * 55.0 * float(i) / RATE) * exp(-12.0 * float(i) / RATE)
	return _wav(_normalize(d, 0.95))


static func wheel_gun() -> AudioStreamWAV:
	var n := int(RATE * 0.42)
	var d := _bandpass(_white(n, 81), 1800.0, 1.5)
	for i in n:
		var t := float(i) / RATE
		var pulse := 0.5 + 0.5 * signf(sin(TAU * 38.0 * t))          # rattle
		var env := minf(t / 0.01, 1.0) * minf((0.42 - t) / 0.06, 1.0)
		d[i] = (d[i] * 0.8 + 0.5 * sin(TAU * 310.0 * t)) * pulse * env
	return _wav(_normalize(d, 0.8))


static func radio() -> AudioStreamWAV:
	var d := _env_noise(0.14, 1500.0, 0.9, 22.0, 91)
	for i in d.size():
		var t := float(i) / RATE
		if t < 0.045:
			d[i] += 0.9 * sin(TAU * 1200.0 * t) * (1.0 - t / 0.045)
	return _wav(_normalize(_lowpass(d, 3200.0), 0.4))


## A fuller engine for the player's car: two slightly detuned harmonic sets (a slow beat that keeps the tone alive), an
## uneven-firing burble, and some intake noise. 1 s loop at 22 kHz; `f0` and `f0 + detune` must be whole Hz.
static func engine2(f0: float, harmonics: Array, drive: float, rasp: float, detune := 2.0, cutoff := 4200.0) -> AudioStreamWAV:
	var n := HI_RATE
	var d := PackedFloat32Array()
	d.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f0)
	var noise := PackedFloat32Array()
	noise.resize(n)
	var y := 0.0
	for i in n:
		y = 0.85 * y + 0.15 * rng.randf_range(-1.0, 1.0)
		noise[i] = y
	var total := 0.0
	for h in harmonics:
		total += float(h)
	for i in n:
		var t := float(i) / HI_RATE
		var s := 0.0
		for h in harmonics.size():
			var amp := float(harmonics[h])
			s += amp * (sin(TAU * f0 * (h + 1) * t + h * 0.9) + 0.6 * sin(TAU * (f0 + detune) * (h + 1) * t + h * 1.7))
		s /= total * 1.6
		var burble := 1.0 + 0.14 * sin(TAU * (f0 * 0.25) * t) + 0.06 * sin(TAU * 7.0 * t)
		d[i] = tanh(drive * s * burble + rasp * noise[i] * (0.7 + 0.3 * sin(TAU * f0 * 0.5 * t)))
	var twice := PackedFloat32Array()
	twice.append_array(d)
	twice.append_array(d)
	twice = _lowpass(twice, cutoff, HI_RATE)
	return _wav(_normalize(twice.slice(n), 0.42), true, HI_RATE)


## Overrun crackle: a sharp bang from the exhaust when lifting at high revs.
static func pop() -> AudioStreamWAV:
	var n := int(RATE * 0.12)
	var d := _bandpass(_white(n, 131), 900.0, 0.8)
	for i in n:
		var t := float(i) / RATE
		d[i] = d[i] * exp(-55.0 * t) * 1.4 + 0.8 * sin(TAU * 95.0 * t) * exp(-40.0 * t)
	return _wav(_normalize(d, 0.75))


## Turbo / energy-recovery whine: a thin high tone that rises and falls with the throttle.
static func whine() -> AudioStreamWAV:
	var n := RATE
	var d := PackedFloat32Array()
	d.resize(n)
	for i in n:
		var t := float(i) / RATE
		d[i] = sin(TAU * 1100.0 * t) + 0.35 * sin(TAU * 2200.0 * t) + 0.15 * sin(TAU * 3301.0 * t)
	return _wav(_normalize(d, 0.5), true)


## Crowd in the grandstands: band-passed noise with slow, uneven swells. 4 s loop.
static func crowd() -> AudioStreamWAV:
	var n := RATE * 4
	var a := _bandpass(_white(n, 141), 700.0, 0.9)
	var b := _bandpass(_white(n, 142), 1400.0, 1.1)
	var c := _bandpass(_white(n, 143), 2600.0, 1.4)
	var d := PackedFloat32Array()
	d.resize(n)
	for i in n:
		var t := float(i) / RATE
		var sw1 := 0.7 + 0.3 * sin(TAU * 0.25 * t)
		var sw2 := 0.6 + 0.4 * sin(TAU * 0.5 * t + 1.3)
		var sw3 := 0.5 + 0.5 * sin(TAU * 0.75 * t + 2.1)
		d[i] = a[i] * sw1 + 0.7 * b[i] * sw2 + 0.35 * c[i] * sw3
	return _wav(_normalize(d, 0.7), true)


## A cheer: the crowd rises, a few whistles, then settles.
static func cheer() -> AudioStreamWAV:
	var secs := 2.6
	var n := int(RATE * secs)
	var a := _bandpass(_white(n, 151), 900.0, 0.8)
	var b := _bandpass(_white(n, 152), 1900.0, 1.0)
	var d := PackedFloat32Array()
	d.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 153
	var whistles := []
	for k in 3:
		whistles.append([rng.randf_range(0.2, 1.4), rng.randf_range(1800.0, 2600.0), rng.randf_range(0.25, 0.5)])
	for i in n:
		var t := float(i) / RATE
		var env := minf(t / 0.35, 1.0) * clampf((secs - t) / 1.4, 0.0, 1.0)
		var s := (a[i] + 0.8 * b[i]) * env
		for w in whistles:
			var wt := t - float(w[0])
			if wt > 0.0 and wt < float(w[2]):
				var f := float(w[1]) * (1.0 + 0.25 * wt / float(w[2]))
				s += 0.25 * sin(TAU * f * wt) * sin(PI * wt / float(w[2]))
		d[i] = s
	return _wav(_normalize(d, 0.8))


## Kerb rumble: the tyres drumming over the ridges.
static func kerb() -> AudioStreamWAV:
	var n := RATE / 2
	var d := _lowpass(_white(n, 161), 420.0)
	for i in n:
		var t := float(i) / RATE
		var pulse := maxf(sin(TAU * 36.0 * t), 0.0)
		d[i] = d[i] * (0.35 + 0.65 * pulse) + 0.4 * sin(TAU * 72.0 * t) * pulse
	return _wav(_normalize(d, 0.8), true)
