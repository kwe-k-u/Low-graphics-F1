extends SceneTree
## `godot --headless --path . -s tools/circuit_check.gd [-- only=<index>]`
## Validates every circuit (length, corners, tightest radius, self-clearance, start-straight and pit-lane clearance)
## and renders a top-down contact sheet to screenshots/circuits/sheet.png (white = start, yellow = corners, blue = pit lane).

const CELL := 420
const COLS := 4


func _draw_line(img: Image, a: Vector2, b: Vector2, col: Color, w := 2) -> void:
	var steps := int(maxf(absf(b.x - a.x), absf(b.y - a.y))) + 1
	for i in steps + 1:
		var p := a.lerp(b, float(i) / steps)
		for dx in range(-(w / 2), w / 2 + 1):
			for dy in range(-(w / 2), w / 2 + 1):
				var x := int(p.x) + dx
				var y := int(p.y) + dy
				if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
					img.set_pixel(x, y, col)


func _dot(img: Image, p: Vector2, col: Color, r := 4) -> void:
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				var x := int(p.x) + dx
				var y := int(p.y) + dy
				if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
					img.set_pixel(x, y, col)


func _initialize() -> void:
	var only := -1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.get_slice("=", 1).to_int()
	var count := Circuits.count()
	var rows := int(ceil(float(count) / COLS))
	var sheet := Image.create(CELL * COLS, CELL * rows, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.06, 0.07, 0.1))
	var bad := 0
	for ci in count:
		if only >= 0 and ci != only:
			continue
		var track := Track.new()
		track.circuit_idx = ci
		root.add_child(track)
		await process_frame
		var n := track.samples.size()
		var length := n * Track.STEP
		# tightest radius and corner stats
		var kmax := 0.0
		for k in track.curvature:
			kmax = maxf(kmax, k)
		var rmin := 1.0 / maxf(kmax, 0.0001)
		var tight_at := ""
		for i in n:
			if track.curvature[i] > 1.0 / 22.0:                     # list every spot tighter than 22 m radius
				tight_at += " (%d,%d)R%.0f" % [int(track.samples[i].x), int(track.samples[i].z), 1.0 / track.curvature[i]]
		var rmin_corner := 9999.0
		for c in track.corners:
			rmin_corner = minf(rmin_corner, float(c["radius"]))
		# self clearance (samples more than 160 m of track apart)
		var clear := 1e9
		var at := Vector2i.ZERO
		for i in n:
			for j in range(i + 41, n):
				if mini(j - i, n - (j - i)) < 41:
					continue
				var d := track.samples[i].distance_to(track.samples[j])
				if d < clear:
					clear = d
					at = Vector2i(i, j)
		# start straight: heading change from 26 samples before the line to 26 after
		var t_a := track.tangent_at((n - 26) % n)
		var t_b := track.tangent_at(26)
		var bend := rad_to_deg(t_a.angle_to(t_b))
		# pit lane + garages clearance against the rest of the track
		var pit_clear := 1e9
		for box in [0, 7]:
			for pt in track.pit_path(box):
				for j in n:
					var rel := (j + n / 2) % n - n / 2               # signed index distance from the start line
					if absi(rel) < 45 or absi(rel + 26) < 6:
						continue
					pit_clear = minf(pit_clear, Vector2(pt.x - track.samples[j].x, pt.z - track.samples[j].z).length())
		var garage_clear := 1e9
		for i in range(-26, 27):
			var k := (i + n) % n
			var gp := track.samples[k] + track.right_at(k) * 30.0
			for j in n:
				var rel := (j + n / 2) % n - n / 2
				if absi(rel) < 45:
					continue
				garage_clear = minf(garage_clear, Vector2(gp.x - track.samples[j].x, gp.z - track.samples[j].z).length())
		var verdict: Array[String] = []
		if rmin < 20.0:
			verdict.append("TOO TIGHT (R%.0f)" % rmin)
		if clear < 32.0:
			verdict.append("SELF-CLEARANCE %.0f m at %d/%d" % [clear, at.x, at.y])
		if bend > 60.0:
			verdict.append("START STRAIGHT BENDS %.0f deg" % bend)
		if pit_clear < 14.0:
			verdict.append("PIT LANE TOO CLOSE TO TRACK (%.0f m)" % pit_clear)
		if garage_clear < 10.0:
			verdict.append("GARAGES CLOSE TO TRACK (%.0f m)" % garage_clear)
		if track.corners.size() < 4:
			verdict.append("FEW CORNERS")
		if not verdict.is_empty():
			bad += 1
		print("%d %-18s %4.0f m  %2d corners  tightest R%3.0f  clearance %3.0f  start-straight bend %4.1f deg  pit %3.0f garages %3.0f  %s" % [
			ci, Circuits.get_circuit(ci)["name"], length, track.corners.size(), rmin, clear, bend, pit_clear, garage_clear,
			"OK" if verdict.is_empty() else "<-- " + ", ".join(verdict)])
		if tight_at != "":
			print("    tight spots:" + tight_at.substr(0, 400))

		# --- draw into the sheet
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for pt in track.samples:
			lo = lo.min(Vector2(pt.x, pt.z))
			hi = hi.max(Vector2(pt.x, pt.z))
		var sc := minf((CELL - 70.0) / maxf(hi.x - lo.x, 1.0), (CELL - 90.0) / maxf(hi.y - lo.y, 1.0))
		var org := Vector2((ci % COLS) * CELL + 35.0, (ci / COLS) * CELL + 50.0)
		var tp := func(w: Vector3) -> Vector2: return org + (Vector2(w.x, w.z) - lo) * sc
		for i in n:
			_draw_line(sheet, tp.call(track.samples[i]), tp.call(track.samples[(i + 1) % n]), Color(0.75, 0.78, 0.85), 3)
		var pp: PackedVector3Array = track.pit_path(0)
		for i in pp.size() - 1:
			_draw_line(sheet, tp.call(pp[i]), tp.call(pp[i + 1]), Color(0.3, 0.55, 1.0), 2)
		for c in track.corners:
			_dot(sheet, tp.call(track.samples[int(c["apex"])]), Color(1.0, 0.8, 0.2), 4)
		_dot(sheet, tp.call(track.samples[0]), Color.WHITE, 6)
		_dot(sheet, tp.call(track.samples[1]), Color(0.2, 1.0, 0.4), 3)       # direction of travel
		track.queue_free()
	DirAccess.make_dir_recursive_absolute("res://screenshots/circuits")
	sheet.save_png("res://screenshots/circuits/sheet.png")
	print("%d circuit(s) with problems" % bad)
	quit(1 if bad > 0 else 0)
