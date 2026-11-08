extends SceneTree
## `godot --headless --path . -s tools/track_dump.gd` prints per-sample curvature and the speed a car could hold.

func _initialize() -> void:
	var track := Track.new()
	root.add_child(track)
	await process_frame
	var n := track.samples.size()
	print("samples ", n, " length ~", n * Track.STEP, " m")
	var line := ""
	for i in range(0, n, 4):
		var k := track.curvature[i]
		var r := 1.0 / maxf(k, 0.0001)
		var v := sqrt(1.7 * 9.81 / maxf(k - 1.7 * Car.DOWNFORCE / Car.MASS, 0.00001))
		line += "%d:R%.0f/v%.0f  " % [i, minf(r, 999), minf(v, 99)]
		if (i / 4) % 6 == 5:
			print(line)
			line = ""
	print(line)
	for c in track.corners:
		print("T%d %s apex %d (samples %d-%d) R%.0f" % [c["number"], "R" if c["dir"] > 0 else "L", c["apex"], c["start"], c["end"], c["radius"]])
	quit()
