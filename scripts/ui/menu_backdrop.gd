class_name MenuBackdrop
extends Control
## Animated menu background in the style of current racing games: a deep gradient, a few drifting diagonal speed bands,
## a red light slab behind the title, a faint carbon-weave grid and a vignette. Pure 2D primitives, so it is cheap.

var _t := 0.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	if UiStyle.due(self, 30.0):
		queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 50.0 or h < 50.0:
		return
	# Base gradient: cold navy at the top to near-black at the bottom.
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([Color(0.055, 0.065, 0.10), Color(0.075, 0.07, 0.11), Color(0.02, 0.022, 0.032), Color(0.02, 0.022, 0.03)]))
	# Red light bloom, bottom-left and top-right.
	_bloom(Vector2(w * 0.02, h * 1.02), h * 0.9, Color(0.75, 0.06, 0.08, 0.26))
	_bloom(Vector2(w * 0.98, -h * 0.05), h * 0.6, Color(0.15, 0.30, 0.85, 0.14))
	# Carbon weave: sparse diagonal hairlines.
	var step := 26.0
	var k := -h
	while k < w:
		draw_line(Vector2(k, h), Vector2(k + h, 0), Color(1, 1, 1, 0.022), 1.0)
		k += step
	# Speed bands: slanted parallelograms drifting slowly to the right.
	var slant := h * 0.42
	for i in 7:
		var x := fposmod(float(i) * w / 6.0 + _t * (14.0 + 6.0 * float(i % 3)), w + 400.0) - 200.0
		var bw := 38.0 + 46.0 * float((i * 5) % 4)
		var a := 0.028 + 0.012 * float(i % 3)
		var col := Color(1, 1, 1, a) if i % 3 != 0 else Color(0.9, 0.12, 0.14, a * 1.6)
		draw_colored_polygon(PackedVector2Array([Vector2(x, h), Vector2(x + bw, h), Vector2(x + bw + slant, 0), Vector2(x + slant, 0)]), col)
	# Red slab on the left edge with a bright leading edge.
	draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(26, 0), Vector2(0, h)]), Color(0.75, 0.07, 0.09, 0.95))
	draw_line(Vector2(26, 0), Vector2(0, h), Color(1.0, 0.42, 0.38, 0.8), 2.0)
	# Vignette.
	for e in 6:
		var f := float(e) / 6.0
		var a2 := 0.34 * (1.0 - f) * (1.0 - f)
		draw_rect(Rect2(0, h - 90.0 * (f + 0.1), w, 90.0 * 0.17), Color(0, 0, 0, a2 * 0.4))
	draw_rect(Rect2(0, 0, w, 3), Color(0.9, 0.12, 0.14, 0.9))


func _bloom(c: Vector2, r: float, col: Color) -> void:
	for i in 9:
		var f := float(i) / 9.0
		draw_circle(c, r * (1.0 - f), Color(col.r, col.g, col.b, col.a / 9.0))
