class_name StrategyCard
extends Control
## Strategy card opened with [G]: the engineer's current plan, tyre outlook and what the front-runners are doing.

const CARD_W := 470.0

var engineer: RaceEngineer
var _font := ThemeDB.fallback_font


func _init() -> void:
	custom_minimum_size = Vector2(CARD_W, 240)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	visible = engineer != null and Time.get_ticks_msec() / 1000.0 < engineer.card_until
	if visible:
		if UiStyle.due(self, 10.0):
			queue_redraw()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.strategy_card", __t)


func _draw_body() -> void:
	if engineer == null:
		return
	var lines := engineer.strategy_lines()
	var total := 40.0
	var heights: Array[float] = []
	for l in lines:
		var h := _font.get_multiline_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, CARD_W - 28.0, 13).y + 5.0
		heights.append(h)
		total += h
	UiStyle.panel(self, Rect2(0, 0, CARD_W, total + 8.0), Color(0.04, 0.05, 0.07, 0.92), 10, UiStyle.PURPLE, 1)
	UiStyle.panel(self, Rect2(0, 0, CARD_W, 28), Color(0.30, 0.12, 0.42, 0.95), 10)
	UiStyle.text(self, "RACE ENGINEER  -  STRATEGY", Vector2(14, 19), 14)
	var y := 48.0
	for i in lines.size():
		draw_multiline_string(_font, Vector2(14, y), lines[i], HORIZONTAL_ALIGNMENT_LEFT, CARD_W - 28.0, 13, -1,
			UiStyle.TEXT if i != 2 else UiStyle.YELLOW)
		y += heights[i]
