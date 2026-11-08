extends SceneTree
## `godot --headless -s tools/audio_time.gd` : how long does the procedural sound bank take to render?

func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var names := ["engine_low", "engine_high", "engine_mid", "squeal", "wind", "rain", "gravel", "shift", "thump", "gun", "radio"]
	var made := [
		SoundBank.engine(200.0, [1.0, 0.7, 0.55, 0.4, 0.3, 0.22, 0.16, 0.1], 1.7, 0.06),
		SoundBank.engine(400.0, [1.0, 0.8, 0.62, 0.5, 0.4, 0.3, 0.22, 0.16, 0.1, 0.08], 2.2, 0.04),
		SoundBank.engine(300.0, [1.0, 0.75, 0.55, 0.42, 0.3, 0.2, 0.12], 1.9, 0.05),
		SoundBank.tyre_squeal(), SoundBank.wind(), SoundBank.rain(), SoundBank.gravel(),
		SoundBank.shift(), SoundBank.thump(), SoundBank.wheel_gun(), SoundBank.radio(),
	]
	print("sound bank: %d sounds in %d ms" % [made.size(), Time.get_ticks_msec() - t0])
	for i in made.size():
		print("  %s: %d bytes, loop=%s" % [names[i], made[i].data.size(), made[i].loop_mode != 0])
	quit()
