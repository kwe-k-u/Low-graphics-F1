class_name DebriefPanel
extends Control
## Post-race debrief ([V]): the race engineer's set-up advice ([N] applies it) and the driver coach's corner-by-corner notes,
## plus the stewards' penalties. What you get depends on the staff you've hired.

const W := 800.0
const H := 520.0

var race: RaceManager
var engineer_report := {}
var coach_report := {}
var applied := false


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func toggle() -> void:
	if race != null and race.state == RaceManager.State.FINISHED:
		visible = not visible
		queue_redraw()


func _draw() -> void:
	UiStyle.panel(self, Rect2(0, 0, W, H), Color(0.04, 0.05, 0.07, 0.97), 14, UiStyle.BLUE, 2)
	UiStyle.text(self, "DEBRIEF", Vector2(24, 38), 26)
	UiStyle.text(self, "[V] close", Vector2(W - 24, 36), 13, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var f := ThemeDB.fallback_font
	var y := 70.0
	y = _block(f, y, "RACE ENGINEER - SET-UP", UiStyle.BLUE, engineer_report.get("head", ""), _eng_lines())
	if not (engineer_report.get("items", []) as Array).is_empty():
		UiStyle.text(self, "Applied to your set-up" if applied else "[N]  apply these changes to your set-up", Vector2(24, y), 14, UiStyle.GREEN if applied else UiStyle.YELLOW)
		y += 26.0
	y += 8.0
	y = _block(f, y, "DRIVER COACH - DRIVING", UiStyle.PURPLE, coach_report.get("head", ""), coach_report.get("lines", []))
	var pen_lines: Array = []
	for pn in race.player.penalties:
		pen_lines.append("+%ds%s - %s" % [int(pn["secs"]), (", %d licence point(s)" % pn["points"]) if pn["points"] > 0 else "", pn["reason"]])
	if not pen_lines.is_empty():
		y += 8.0
		y = _block(f, y, "STEWARDS", UiStyle.RED, "", pen_lines)


func _eng_lines() -> Array:
	var out: Array = []
	for it in engineer_report.get("items", []):
		out.append(it["text"])
	return out


func _block(f: Font, y: float, title: String, col: Color, head: String, lines: Array) -> float:
	UiStyle.text(self, title, Vector2(24, y), 13, col)
	y += 20.0
	if head != "":
		UiStyle.text(self, head, Vector2(24, y), 14, UiStyle.DIM)
		y += 22.0
	for l in lines:
		var s := "-  " + String(l)
		var sz := f.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, W - 60.0, 15)
		draw_multiline_string(f, Vector2(30, y + 4), s, HORIZONTAL_ALIGNMENT_LEFT, W - 60.0, 15, -1, UiStyle.TEXT)
		y += sz.y + 8.0
	return y
