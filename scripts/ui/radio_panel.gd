class_name RadioPanel
extends Control
## Team-radio feed from the race engineer (fading messages) plus the strategy card opened with [G].

const W := 560.0
const H := 150.0
const SHOW_FOR := 11.0

var engineer: RaceEngineer
var _font := ThemeDB.fallback_font


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _urgency_color(u: int) -> Color:
	return [UiStyle.BLUE, UiStyle.YELLOW, UiStyle.RED][clampi(u, 0, 2)]


func _draw() -> void:
	if engineer == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var y := 0.0
	if not engineer.order.is_empty():
		var o: Dictionary = engineer.order
		var left := clampf((float(o["deadline"]) - now) / 10.0, 0.0, 1.0)
		UiStyle.panel(self, Rect2(0, 0, W, 78), Color(0.10, 0.07, 0.02, 0.94), 8, UiStyle.YELLOW, 2)
		UiStyle.text(self, "PRINCIPAL'S INSTRUCTION", Vector2(14, 18), 11, UiStyle.YELLOW)
		draw_multiline_string(_font, Vector2(14, 38), String(o["text"]), HORIZONTAL_ALIGNMENT_LEFT, W - 28.0, 16, 2, Color.WHITE)
		UiStyle.text(self, "[Y] copy      [U] refuse", Vector2(14, 70), 13, UiStyle.TEXT)
		draw_rect(Rect2(W - 160, 62, 146, 6), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(W - 160, 62, 146.0 * left, 6), UiStyle.YELLOW)
		y = 86.0
	# newest at the top; show up to 3 recent
	var shown := 0
	for i in range(engineer.messages.size() - 1, -1, -1):
		var m: Dictionary = engineer.messages[i]
		var age := now - float(m["born"])
		if age > SHOW_FOR or shown >= 3:
			continue
		var alpha := clampf((SHOW_FOR - age) / 2.5, 0.0, 1.0)
		var text: String = m["text"]
		var tsize := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, W - 96.0, 14)
		var h := maxf(tsize.y + 22.0, 40.0)
		var col := _urgency_color(int(m["urgency"]))
		UiStyle.panel(self, Rect2(0, y, W, h), Color(0.04, 0.05, 0.07, 0.86 * alpha), 8)
		draw_rect(Rect2(0, y + 4, 4, h - 8), Color(col.r, col.g, col.b, alpha))
		# radio glyph
		draw_rect(Rect2(14, y + h * 0.5 - 8, 14, 18), Color(0.8, 0.82, 0.88, alpha))
		draw_line(Vector2(21, y + h * 0.5 - 8), Vector2(26, y + h * 0.5 - 17), Color(0.8, 0.82, 0.88, alpha), 2.0)
		UiStyle.text(self, "ENGINEER", Vector2(40, y + 15), 10, Color(col.r, col.g, col.b, alpha))
		draw_multiline_string(_font, Vector2(40, y + 31), text, HORIZONTAL_ALIGNMENT_LEFT, W - 56.0, 14, 3, Color(1, 1, 1, alpha))
		y += h + 6.0
		shown += 1

