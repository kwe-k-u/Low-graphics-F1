extends SceneTree
## `godot --headless -s tools/audio_time2.gd` : render time and loop seams of the v1.3 race sounds.

func _initialize() -> void:
	var made := {}
	var t0 := Time.get_ticks_msec()
	made["engine_low"] = SoundBank.engine2(200.0, [1.0, 0.75, 0.6, 0.45, 0.33, 0.24, 0.17, 0.11], 1.4, 0.16, 2.0, 3600.0)
	made["engine_mid"] = SoundBank.engine2(300.0, [1.0, 0.8, 0.58, 0.45, 0.32, 0.22, 0.14], 1.4, 0.13, 3.0, 4200.0)
	made["engine_high"] = SoundBank.engine2(400.0, [1.0, 0.82, 0.64, 0.52, 0.42, 0.32, 0.24, 0.17, 0.11, 0.08], 1.5, 0.10, 3.0, 5200.0)
	made["engine_rasp"] = SoundBank.engine2(300.0, [1.0, 0.2, 0.75, 0.15, 0.6, 0.1, 0.45, 0.1, 0.3], 2.4, 0.35, 4.0, 5500.0)
	var t1 := Time.get_ticks_msec()
	made["crowd"] = SoundBank.crowd()
	made["cheer"] = SoundBank.cheer()
	made["pop"] = SoundBank.pop()
	made["kerb"] = SoundBank.kerb()
	made["whine"] = SoundBank.whine()
	var t2 := Time.get_ticks_msec()
	print("engines %d ms, others %d ms" % [t1 - t0, t2 - t1])
	for k in made:
		var w: AudioStreamWAV = made[k]
		var d := w.data
		var n := d.size() / 2
		var a := float(d.decode_s16(0)) / 30000.0
		var b := float(d.decode_s16((n - 1) * 2)) / 30000.0
		var mx := 0.0
		for i in range(1, n):
			mx = maxf(mx, absf(float(d.decode_s16(i * 2)) - float(d.decode_s16((i - 1) * 2))) / 30000.0)
		print("%-12s seam jump %.3f (largest step inside %.3f)" % [k, absf(a - b), mx])
	quit()
