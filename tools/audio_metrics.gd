extends SceneTree
## `godot --headless -s tools/audio_metrics.gd` : harshness numbers for the generated sounds
## (rms, peak, share of energy above 3 kHz = "buzz/hiss").

func _energy(d: PackedFloat32Array) -> float:
	var e := 0.0
	for v in d:
		e += v * v
	return e / maxf(d.size(), 1)


func _report(label: String, w: AudioStreamWAV) -> void:
	var d := PackedFloat32Array()
	var n := w.data.size() / 2
	d.resize(n)
	for i in n:
		d[i] = w.data.decode_s16(i * 2) / 32768.0
	var hf := SoundBank._highpass(d, 3000.0)
	var peak := 0.0
	for v in d:
		peak = maxf(peak, absf(v))
	print("%-12s rms %.3f  peak %.2f  >3kHz share %4.1f%%  seam jump %.3f" % [
		label, sqrt(_energy(d)), peak, 100.0 * _energy(hf) / maxf(_energy(d), 0.000001), absf(d[0] - d[n - 1])])


func _initialize() -> void:
	_report("engine_low", SoundBank.engine(200.0, [1.0, 0.7, 0.55, 0.4, 0.3, 0.22, 0.16, 0.1], 1.3, 0.15))
	_report("engine_high", SoundBank.engine(400.0, [1.0, 0.8, 0.62, 0.5, 0.4, 0.3, 0.22, 0.16, 0.1, 0.08], 1.4, 0.10))
	_report("engine_mid", SoundBank.engine(300.0, [1.0, 0.75, 0.55, 0.42, 0.3, 0.2, 0.12], 1.3, 0.12))
	_report("beep", SoundBank.beep(880.0, 0.16))
	_report("radio", SoundBank.radio())
	_report("thump", SoundBank.thump())
	quit()
