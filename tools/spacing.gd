extends SceneTree
func _initialize() -> void:
	var track := Track.new()
	root.add_child(track)
	await process_frame
	var n := track.samples.size()
	var mn := 1e9
	var mx := 0.0
	var tot := 0.0
	for i in n:
		var d := track.samples[i].distance_to(track.samples[(i + 1) % n])
		mn = minf(mn, d); mx = maxf(mx, d); tot += d
	print("samples %d  spacing min %.2f max %.2f avg %.3f  total %.0f m  baked_length %.0f  bake_interval %.2f" % [n, mn, mx, tot / n, tot, track.curve.get_baked_length(), track.curve.bake_interval])
	quit()
