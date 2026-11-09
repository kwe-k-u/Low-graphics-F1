class_name OverviewMap
extends Control
## Small whole-circuit map (north-up) with every car, the start line and the player's position.

const W := 168.0
const H := 150.0

var race: RaceManager
var track: Track
var rig: CameraRig
var title := "ACADEMY RING"

var _bounds := Rect2()
var _scale := 1.0
var _outline := PackedVector2Array()
var _ready_flag := false


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _prepare() -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for pt in track.samples:
		lo = lo.min(Vector2(pt.x, pt.z))
		hi = hi.max(Vector2(pt.x, pt.z))
	_bounds = Rect2(lo, hi - lo)
	var avail := Vector2(W - 28.0, H - 38.0)
	_scale = minf(avail.x / maxf(_bounds.size.x, 1.0), avail.y / maxf(_bounds.size.y, 1.0))
	_outline.clear()
	for pt in track.samples:
		_outline.append(_to_map(pt))
	_outline.append(_outline[0])
	_ready_flag = true


func _to_map(w: Vector3) -> Vector2:
	var off := Vector2(14.0, 26.0) + (Vector2(W - 28.0, H - 38.0) - _bounds.size * _scale) * 0.5
	return off + (Vector2(w.x, w.z) - _bounds.position) * _scale


func _draw() -> void:
	if race == null or track == null:
		return
	if not _ready_flag:
		_prepare()
	UiStyle.panel(self, Rect2(0, 0, W, H), UiStyle.BG, 10)
	UiStyle.text(self, "CIRCUIT", Vector2(10, 17), 11, UiStyle.DIM)
	UiStyle.text(self, title, Vector2(W - 10, 17), 11, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 100)
	draw_polyline(_outline, Color(0.62, 0.65, 0.72), 4.0, true)
	draw_polyline(_outline, Color(0.12, 0.13, 0.16), 2.0, true)
	# numbered corners as small ticks
	for c in track.corners:
		var m := _to_map(track.samples[int(c["apex"])])
		draw_circle(m, 2.2, Color(1.0, 0.75, 0.2))
	# start / finish
	var s0 := _to_map(track.samples[0])
	draw_circle(s0, 3.5, Color.WHITE)
	# cars
	for e in race.entries:
		if e == race.player:
			continue
		var cp := _to_map(e.car.global_position)
		draw_circle(cp, 3.2, e.car.body_color)
	var pp := _to_map(race.player.car.global_position)
	draw_circle(pp, 6.0, Color(1, 1, 1, 0.9))
	draw_circle(pp, 4.0, race.player.car.body_color)
	if rig != null:
		UiStyle.text(self, "CAM  " + rig.mode_name().to_upper(), Vector2(10, H - 8), 10, UiStyle.DIM)
