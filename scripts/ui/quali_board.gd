class_name QualiBoard
extends Control
## Live qualifying timesheet (driver career): every driver's best lap so far, fastest first, gaps to pole, your row
## highlighted and drivers without a time at the bottom. The times shown are the ones that make the grid.

const W := 304.0
const ROW_H := 24.0
const HEAD_H := 34.0

var rows: Array = []          # {name, color (html), best (s, <= 0 = no time), is_player, fresh (s since a new best)}
var title := "QUALIFYING"


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if UiStyle.due(self, 10.0):
		queue_redraw()


func sorted_rows() -> Array:
	var r := rows.duplicate()
	r.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := float(a["best"])
		var tb := float(b["best"])
		if (ta > 0.0) != (tb > 0.0):
			return ta > 0.0
		return ta < tb if ta > 0.0 else String(a["name"]) < String(b["name"]))
	return r


func _draw() -> void:
	if rows.is_empty():
		return
	var r := sorted_rows()
	var h := HEAD_H + ROW_H * r.size() + 6.0
	UiStyle.panel(self, Rect2(0, 0, W, h), Color(0.04, 0.05, 0.07, 0.88), 8)
	draw_rect(Rect2(0, 0, W, HEAD_H - 4), UiStyle.ACCENT)
	UiStyle.text(self, title, Vector2(12, 22), 14, Color.WHITE)
	var pole := float(r[0]["best"])
	for i in r.size():
		var row: Dictionary = r[i]
		var y := HEAD_H + i * ROW_H
		var me: bool = row.get("is_player", false)
		if me:
			draw_rect(Rect2(2, y, W - 4, ROW_H - 2), Color(1.0, 0.85, 0.2, 0.18))
		var fresh := float(row.get("fresh", 99.0))
		if fresh < 3.0:
			draw_rect(Rect2(2, y, W - 4, ROW_H - 2), Color(0.6, 0.3, 1.0, 0.25 * (1.0 - fresh / 3.0)))
		UiStyle.text(self, "%d" % (i + 1), Vector2(10, y + 17), 13, UiStyle.DIM)
		draw_rect(Rect2(32, y + 4, 4, ROW_H - 10), Color(String(row.get("color", "#ffffff"))))
		UiStyle.text(self, String(row["name"]).to_upper().left(18), Vector2(44, y + 17), 13, UiStyle.YELLOW if me else UiStyle.TEXT)
		var t := float(row["best"])
		var txt := "no time"
		if t > 0.0:
			txt = UiStyle.fmt_time(t) if i == 0 else "+%.3f" % (t - pole)
		UiStyle.text(self, txt, Vector2(W - 92, y + 17), 13, UiStyle.TEXT if t > 0.0 else UiStyle.DIM)
