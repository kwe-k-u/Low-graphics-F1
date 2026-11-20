class_name TpGraph
extends Control
## Team Principal graph: click a row of the timing tower and this panel compares that car with the one you are controlling,
## lap by lap - time gap, lap times, tyre wear and track position.

const W := 580.0
const H := 340.0
const TABS: Array[String] = ["GAP", "LAP TIME", "TYRE WEAR", "POSITION"]

var race: RaceManager
var subject: RaceEntry = null
var tab := 0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func open_for(e: RaceEntry) -> void:
	subject = e
	visible = true


func _process(_delta: float) -> void:
	if visible:
		if UiStyle.due(self, 10.0):
			queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var pos: Vector2 = event.position
	if Rect2(W - 38, 8, 28, 24).has_point(pos):
		visible = false
		accept_event()
		return
	for i in TABS.size():
		if Rect2(14 + i * 110, 46, 104, 26).has_point(pos):
			tab = i
			accept_event()
			return


## Points (lap, value) for one car on the chosen tab.
func _series(e: RaceEntry, ref: RaceEntry) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for row in e.lap_log:
		var lap := int(row["lap"])
		match tab:
			0:
				for r2 in ref.lap_log:
					if int(r2["lap"]) == lap:
						out.append(Vector2(lap, float(r2["t"]) - float(row["t"])))
			1:
				if float(row["lt"]) > 0.0:
					out.append(Vector2(lap, float(row["lt"])))
			2:
				out.append(Vector2(lap, float(row["wear"]) * 100.0))
			3:
				out.append(Vector2(lap, float(row["pos"])))
	return out


func _draw() -> void:
	if race == null or subject == null:
		return
	var ref := race.player
	UiStyle.panel(self, Rect2(0, 0, W, H), Color(0.03, 0.04, 0.06, 0.95), 10, UiStyle.BLUE, 1)
	UiStyle.text(self, "%s   P%d" % [String(subject.name).to_upper(), subject.position], Vector2(14, 28), 18, subject.car.body_color.lightened(0.35))
	UiStyle.text(self, "x", Vector2(W - 24, 28), 20, UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	var stops := ""
	for t in subject.stop_times:
		stops += "%.1fs " % t
	UiStyle.text(self, "stops %d %s  |  best %s  |  %s %d%% worn  |  penalty +%ds" % [subject.pit_stops, ("(" + stops.strip_edges() + ")") if stops != "" else "", UiStyle.fmt_time(subject.best_lap),
		TyreState.compound_name(subject.tyres.compound), int(subject.tyres.wear * 100.0), int(subject.penalty)], Vector2(120, 28), 12, UiStyle.DIM)
	for i in TABS.size():
		var on := i == tab
		UiStyle.panel(self, Rect2(14 + i * 110, 46, 104, 26), UiStyle.BG_PLAYER if on else UiStyle.BG_ROW, 5)
		UiStyle.text(self, TABS[i], Vector2(14 + i * 110 + 52, 64), 12, UiStyle.TEXT if on else UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER)

	var area := Rect2(58, 92, W - 80, H - 150)
	draw_rect(area, Color(0.07, 0.08, 0.1, 0.9))
	var a := _series(subject, ref)
	var b: Array[Vector2] = []
	if tab != 0 and ref != subject:
		b = _series(ref, ref)
	if a.size() < 1 or (tab == 0 and subject == ref):
		var msg := "Pick another car to compare gaps." if (tab == 0 and subject == ref) else "No timed laps yet - the graph fills in after the first lap."
		UiStyle.text(self, msg, area.get_center() + Vector2(0, 5), 14, UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var lo := INF
	var hi := -INF
	var maxlap := 1.0
	for pt in a + b:
		lo = minf(lo, pt.y)
		hi = maxf(hi, pt.y)
		maxlap = maxf(maxlap, pt.x)
	if tab == 0:
		lo = minf(lo, 0.0)
		hi = maxf(hi, 0.0)
	if tab == 2:
		lo = 0.0
		hi = maxf(hi, 50.0)
	if tab == 3:
		lo = 1.0
		hi = maxf(hi, float(race.entries.size()))
	var pad := maxf((hi - lo) * 0.12, 0.3 if tab != 3 else 0.5)
	lo -= pad if tab != 2 else 0.0
	hi += pad
	for k in 5:
		var gy := area.position.y + area.size.y * float(k) / 4.0
		draw_line(Vector2(area.position.x, gy), Vector2(area.end.x, gy), Color(1, 1, 1, 0.07), 1.0)
		var v := hi - (hi - lo) * float(k) / 4.0
		if tab == 3:
			v = lo + (hi - lo) * float(k) / 4.0
		var lab := "%.1f" % v
		if tab == 1:
			lab = UiStyle.fmt_time(v)
		elif tab == 2 or tab == 3:
			lab = "%d%s" % [int(round(v)), "%" if tab == 2 else ""]
		UiStyle.text(self, lab, Vector2(area.position.x - 6, gy + 4), 11, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	if tab == 0:
		var zy := _y(0.0, lo, hi, area)
		draw_line(Vector2(area.position.x, zy), Vector2(area.end.x, zy), Color(1, 1, 1, 0.35), 1.5)
		UiStyle.text(self, "%s ahead" % UiStyle.code_for(subject.name), Vector2(area.end.x - 6, area.position.y + 14), 11, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_RIGHT)
		UiStyle.text(self, "%s ahead" % UiStyle.code_for(ref.name), Vector2(area.end.x - 6, area.end.y - 6), 11, UiStyle.RED, HORIZONTAL_ALIGNMENT_RIGHT)
	for lap in range(0, int(maxlap) + 1, maxi(int(maxlap) / 8, 1)):
		UiStyle.text(self, str(lap), Vector2(_x(float(lap), maxlap, area), area.end.y + 16), 11, UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	UiStyle.text(self, "lap", Vector2(area.get_center().x, area.end.y + 32), 11, UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_line(a, lo, hi, maxlap, area, subject.car.body_color.lightened(0.3), tab == 3)
	if not b.is_empty():
		_line(b, lo, hi, maxlap, area, Color(1, 1, 1, 0.85), tab == 3)
		UiStyle.text(self, "%s (yours)" % UiStyle.code_for(ref.name), Vector2(area.position.x + 8, area.position.y + 14), 11, Color(1, 1, 1, 0.85))
	if tab == 0 and a.size() >= 1:
		var last := a[a.size() - 1].y
		var prev := a[maxi(a.size() - 3, 0)].y
		var txt := "Now %+.1fs   (%s)" % [last, "gaining" if last - prev > 0.15 else ("dropping" if last - prev < -0.15 else "steady")]
		UiStyle.text(self, txt, Vector2(area.position.x + 8, area.position.y + 14), 12, UiStyle.TEXT)


func _x(lap: float, maxlap: float, area: Rect2) -> float:
	return area.position.x + area.size.x * lap / maxf(maxlap, 1.0)


func _y(v: float, lo: float, hi: float, area: Rect2) -> float:
	return area.end.y - area.size.y * (v - lo) / maxf(hi - lo, 0.001)


func _line(pts: Array[Vector2], lo: float, hi: float, maxlap: float, area: Rect2, col: Color, invert: bool) -> void:
	var poly := PackedVector2Array()
	for pt in pts:
		var y := _y(pt.y, lo, hi, area)
		if invert:
			y = area.position.y + area.size.y - (y - area.position.y)
		poly.append(Vector2(_x(pt.x, maxlap, area), y))
	if poly.size() >= 2:
		draw_polyline(poly, col, 2.5, true)
	for v in poly:
		draw_circle(v, 3.0, col)
