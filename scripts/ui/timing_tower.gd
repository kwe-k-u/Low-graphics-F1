class_name TimingTower
extends Control
## Left-hand live standings in the style of a TV timing tower: position, team colour, driver code, time penalties,
## interval, pit stops, tyre compound. The player's row is highlighted. In Team Principal mode the interval column shows the
## time gap to your selected car with a gaining/dropping arrow, and a click on a row opens that car's graphs.

signal row_clicked(entry: RaceEntry)

const W := 304.0
const ROW_H := 27.0
const HEAD_H := 34.0

var race: RaceManager
var weather: WeatherSystem
var tp_mode := false
var picked: RaceEntry = null


func _init() -> void:
	custom_minimum_size = Vector2(W, HEAD_H + ROW_H * 8.0 + 4.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if UiStyle.due(self, 10.0):
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not tp_mode or race == null:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var i := int((event.position.y - HEAD_H - 3.0) / ROW_H)
		if i >= 0 and i < race.order.size():
			row_clicked.emit(race.order[i])
			accept_event()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.timing_tower", __t)


func _draw_body() -> void:
	if race == null:
		return
	var p := race.player
	var lap := clampi(maxi(p.lap_count, 0) + 1, 1, race.laps)
	UiStyle.panel(self, Rect2(0, 0, W, HEAD_H), UiStyle.ACCENT, 6)
	UiStyle.text(self, "LAP %d / %d" % [lap, race.laps], Vector2(12, 23), 17)
	var status := weather.weather_name().to_upper()
	match race.state:
		RaceManager.State.GRID:
			status = "FORMATION"
		RaceManager.State.COUNTDOWN:
			status = "LIGHTS"
		RaceManager.State.FINISHED:
			status = "FINISHED"
	UiStyle.text(self, status, Vector2(W - 12, 22), 13, Color(1, 1, 1, 0.92), HORIZONTAL_ALIGNMENT_RIGHT, 120)

	var leader_total: int = race.order[0].total if not race.order.is_empty() else 0
	for i in race.order.size():
		var e := race.order[i]
		var y := HEAD_H + 3.0 + i * ROW_H
		var is_me := e == p
		UiStyle.panel(self, Rect2(0, y, W, ROW_H - 2.0), UiStyle.BG_PLAYER if is_me else UiStyle.BG_ROW, 4, UiStyle.BLUE if e == picked else Color(0, 0, 0, 0), 1 if e == picked else 0)
		# position box
		UiStyle.panel(self, Rect2(0, y, 26, ROW_H - 2.0), Color(0.93, 0.93, 0.95), 4)
		UiStyle.text(self, str(e.position), Vector2(13, y + 18), 15, Color(0.05, 0.05, 0.08), HORIZONTAL_ALIGNMENT_CENTER, 26)
		# team stripe + code
		draw_rect(Rect2(30, y + 3, 4, ROW_H - 8.0), e.car.body_color)
		var mine := e.tp_team or (e.is_player and not tp_mode)
		UiStyle.text(self, UiStyle.code_for(e.name), Vector2(42, y + 18), 15, UiStyle.TEXT if not e.finished else UiStyle.GREEN)
		# time penalties
		if e.penalty > 0.0:
			UiStyle.text(self, "+%ds" % int(round(e.penalty)), Vector2(82, y + 18), 12, UiStyle.RED)
		# interval / status
		var info := ""
		var info_col := UiStyle.DIM
		var arrow := 0
		if e.in_pit_sequence():
			info = "OUT" if e.retired else "PIT"
			info_col = UiStyle.RED if e.retired else UiStyle.YELLOW
		elif e.finished:
			info = UiStyle.fmt_time(e.finish_time + e.penalty)
			info_col = UiStyle.GREEN
		elif race.is_racing():
			if tp_mode and not is_me:
				var g := race.gap_between(e, p)
				info = "%+.1f" % g
				info_col = UiStyle.BLUE if e.tp_team else UiStyle.TEXT
				var tr := race.gap_trend(e)
				arrow = 1 if tr < -0.25 else (-1 if tr > 0.25 else 0)
			elif i == 0:
				info = "LEADER"
			else:
				var ahead := race.order[i - 1]
				info = "+%.1f" % (float(ahead.total - e.total) * Track.STEP / maxf(e.car.forward_speed, 25.0))
			if not (tp_mode and not is_me):
				info_col = UiStyle.TEXT if is_me else UiStyle.DIM
		UiStyle.text(self, info, Vector2(W - 62, y + 18), 13, info_col, HORIZONTAL_ALIGNMENT_RIGHT, 100)
		if arrow != 0:
			var ax := W - 54.0
			var ay := y + 13.0
			var col := UiStyle.GREEN if arrow > 0 else UiStyle.RED
			var pts := PackedVector2Array([Vector2(ax, ay - 5), Vector2(ax - 4, ay + 3), Vector2(ax + 4, ay + 3)]) if arrow > 0 else PackedVector2Array([Vector2(ax, ay + 5), Vector2(ax - 4, ay - 3), Vector2(ax + 4, ay - 3)])
			draw_colored_polygon(pts, col)
		# stops made
		UiStyle.text(self, "x%d" % e.pit_stops, Vector2(W - 31, y + 18), 11, UiStyle.TEXT if e.pit_stops > 0 else UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
		# tyre badge
		var col2 := TyreState.compound_color(e.tyres.compound)
		draw_circle(Vector2(W - 17, y + (ROW_H - 2.0) * 0.5), 9.0, col2)
		draw_arc(Vector2(W - 17, y + (ROW_H - 2.0) * 0.5), 9.0, 0.0, TAU, 20, Color(0, 0, 0, 0.55), 1.5)
		UiStyle.text(self, TyreState.compound_letter(e.tyres.compound), Vector2(W - 17, y + 18), 12,
			Color(0.05, 0.05, 0.08), HORIZONTAL_ALIGNMENT_CENTER, 18)
		if mine and tp_mode:
			draw_rect(Rect2(W - 2, y + 4, 2, ROW_H - 10.0), UiStyle.BLUE)
	var foot_y := HEAD_H + ROW_H * maxf(float(race.order.size()), 8.0) + 14.0
	if tp_mode:
		UiStyle.text(self, "Gaps are to %s.  Click a row for graphs." % UiStyle.code_for(p.name), Vector2(6, foot_y), 11, UiStyle.DIM)
	elif race.is_racing() and p.position > 1:
		# gap to leader hint for the player
		var gap := float(leader_total - p.total) * Track.STEP / maxf(p.car.forward_speed, 25.0)
		UiStyle.text(self, "Gap to leader  +%.1fs" % gap, Vector2(6, foot_y), 12, UiStyle.DIM)
