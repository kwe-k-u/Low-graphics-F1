extends SceneTree
## `godot --headless --path . -s tools/line_dump.gd` : racing-line timing + profile summary.

func _initialize() -> void:
	var track := Track.new()
	root.add_child(track)
	await process_frame
	var t0 := Time.get_ticks_msec()
	var line := RacingLine.new()
	line.track = track
	root.add_child(line)
	await process_frame
	print("racing line built in %d ms" % (Time.get_ticks_msec() - t0))
	var n := line.points.size()
	var mx := 0.0
	var brk := 0
	var hold := 0
	var vmin := 999.0
	var vmax := 0.0
	var len_line := 0.0
	var len_centre := 0.0
	for i in n:
		mx = maxf(mx, absf(line.offsets[i]))
		brk += int(line.actions[i] == RacingLine.Action.BRAKE)
		hold += int(line.actions[i] == RacingLine.Action.HOLD)
		vmin = minf(vmin, line.speeds[i])
		vmax = maxf(vmax, line.speeds[i])
		len_line += line.points[i].distance_to(line.points[(i + 1) % n])
		len_centre += track.samples[i].distance_to(track.samples[(i + 1) % n])
	print("max offset %.1f m | line %.0f m vs centre %.0f m | speeds %.0f..%.0f km/h | brake %d, hold %d, throttle %d of %d samples" % [
		mx, len_line, len_centre, vmin * 3.6, vmax * 3.6, brk, hold, n - brk - hold, n])
	for c in track.corners:
		var a: int = c["apex"]
		print("  T%d apex offset %+.1f m, advised %.0f km/h" % [c["number"], line.offsets[a], line.speeds[a] * 3.6])
	quit()
