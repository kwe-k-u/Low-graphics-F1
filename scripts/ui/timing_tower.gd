class_name TimingTower
extends Control
## Left-hand live standings in the style of a TV timing tower: position, team colour, driver code,
## interval, tyre compound, pit flag. The player's row is highlighted.

const W := 258.0
const ROW_H := 27.0
const HEAD_H := 34.0

var race: RaceManager
var weather: WeatherSystem


func _init() -> void:
	custom_minimum_size = Vector2(W, HEAD_H + ROW_H * 8.0 + 4.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if race == null:
		return
	var p := race.player
	var lap := clampi(maxi(p.lap_count, 0) + 1, 1, RaceManager.LAPS)
	UiStyle.panel(self, Rect2(0, 0, W, HEAD_H), UiStyle.ACCENT, 6)
	UiStyle.text(self, "LAP %d / %d" % [lap, RaceManager.LAPS], Vector2(12, 23), 17)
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
		UiStyle.panel(self, Rect2(0, y, W, ROW_H - 2.0), UiStyle.BG_PLAYER if is_me else UiStyle.BG_ROW, 4)
		# position box
		UiStyle.panel(self, Rect2(0, y, 26, ROW_H - 2.0), Color(0.93, 0.93, 0.95), 4)
		UiStyle.text(self, str(e.position), Vector2(13, y + 18), 15, Color(0.05, 0.05, 0.08), HORIZONTAL_ALIGNMENT_CENTER, 26)
		# team stripe + code
		draw_rect(Rect2(30, y + 3, 4, ROW_H - 8.0), e.car.body_color)
		UiStyle.text(self, UiStyle.code_for(e.name), Vector2(42, y + 18), 15, UiStyle.TEXT if not e.finished else UiStyle.GREEN)
		# interval / status
		var info := ""
		var info_col := UiStyle.DIM
		if e.in_pit_sequence():
			info = "PIT"
			info_col = UiStyle.YELLOW
		elif e.finished:
			info = UiStyle.fmt_time(e.finish_time + e.penalty)
			info_col = UiStyle.GREEN
		elif race.is_racing():
			if i == 0:
				info = "LEADER"
			else:
				var ahead := race.order[i - 1]
				info = "+%.1f" % (float(ahead.total - e.total) * Track.STEP / maxf(e.car.forward_speed, 25.0))
			info_col = UiStyle.TEXT if is_me else UiStyle.DIM
		UiStyle.text(self, info, Vector2(W - 44, y + 18), 13, info_col, HORIZONTAL_ALIGNMENT_RIGHT, 100)
		# tyre badge
		var col := TyreState.compound_color(e.tyres.compound)
		draw_circle(Vector2(W - 17, y + (ROW_H - 2.0) * 0.5), 9.0, col)
		draw_arc(Vector2(W - 17, y + (ROW_H - 2.0) * 0.5), 9.0, 0.0, TAU, 20, Color(0, 0, 0, 0.55), 1.5)
		UiStyle.text(self, TyreState.compound_letter(e.tyres.compound), Vector2(W - 17, y + 18), 12,
			Color(0.05, 0.05, 0.08), HORIZONTAL_ALIGNMENT_CENTER, 18)
	# gap to leader hint for the player
	if race.is_racing() and p.position > 1:
		var gap := float(leader_total - p.total) * Track.STEP / maxf(p.car.forward_speed, 25.0)
		UiStyle.text(self, "Gap to leader  +%.1fs" % gap, Vector2(6, HEAD_H + ROW_H * 8.0 + 14.0), 12, UiStyle.DIM)
