class_name CircuitPreview
extends Control
## Little top-down drawing of a circuit's layout (for the menus). Uses the same spline rule as `Track`, so it matches the real shape.

var circuit_idx := 0:
	set(v):
		circuit_idx = v
		_rebuild()
var length_m := 0.0

var _pts := PackedVector2Array()
var _bounds := Rect2()


func _init() -> void:
	custom_minimum_size = Vector2(320, 300)


func _rebuild() -> void:
	var raw := Circuits.points(circuit_idx)
	var curve := Curve2D.new()
	var n := raw.size()
	for i in n + 1:
		var idx := i % n
		var t := (raw[(idx + 1) % n] - raw[(idx - 1 + n) % n]) * 0.2
		curve.add_point(raw[idx], -t, t)
	curve.bake_interval = 6.0
	_pts = curve.get_baked_points()
	length_m = curve.get_baked_length()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in _pts:
		lo = lo.min(p)
		hi = hi.max(p)
	_bounds = Rect2(lo, hi - lo)
	queue_redraw()


func _draw() -> void:
	if _pts.is_empty():
		_rebuild()
	UiStyle.panel(self, Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.09, 0.95), 10, Color(0.22, 0.24, 0.30), 1)
	var pad := 28.0
	var sc := minf((size.x - pad * 2.0) / maxf(_bounds.size.x, 1.0), (size.y - pad * 2.0) / maxf(_bounds.size.y, 1.0))
	var off := Vector2(pad, pad) + (Vector2(size.x - pad * 2.0, size.y - pad * 2.0) - _bounds.size * sc) * 0.5
	var mapped := PackedVector2Array()
	for p in _pts:
		mapped.append(off + (p - _bounds.position) * sc)
	draw_polyline(mapped, Color(0.7, 0.73, 0.82), 6.0, true)
	draw_polyline(mapped, Color(0.12, 0.13, 0.17), 3.0, true)
	draw_circle(mapped[0], 7.0, Color.WHITE)
	draw_circle(mapped[mini(3, mapped.size() - 1)], 4.0, UiStyle.GREEN)           # direction of travel
	UiStyle.text(self, "%.2f km" % (length_m / 1000.0), Vector2(size.x - 14, size.y - 12), 15, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
