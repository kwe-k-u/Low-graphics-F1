class_name SoundBank
extends RefCounted
## Procedurally generated sound effects (no asset files). Everything is rendered once at startup into tiny
## 16 kHz mono AudioStreamWAVs; engines and loops are then just pitch/volume-shifted at runtime, which is
## very cheap on the CPU. Swap any of these for recorded samples later by returning a loaded stream instead.

const RATE := 16000


static func _wav(data: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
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
static func _lowpass(d: PackedFloat32Array, hz: float) -> PackedFloat32Array:
	var a := exp(-TAU * hz / RATE)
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
