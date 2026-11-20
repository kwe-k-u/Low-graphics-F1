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
## Two layers: `_bg` (panel, outline, corners, start line, title) is drawn ONCE - the outline is a ~1000-point
## antialiased polyline, the costliest thing on the HUD when it was redrawn every frame. `_fg` (cars, camera name)
## redraws 30 times a second.
var _bg := Control.new()
var _fg := Control.new()


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in [_bg, _fg]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.size = Vector2(W, H)
		add_child(c)
	_bg.draw.connect(_draw_static)
	_fg.draw.connect(_draw_cars)


func _process(_delta: float) -> void:
	if race == null or track == null:
		return
	if not _ready_flag:
		_prepare()
		_bg.queue_redraw()
	if UiStyle.due(self, 30.0):
		_fg.queue_redraw()


## The circuit name is set after setup: redraw the static layer.
func set_title(t: String) -> void:
	title = t
	_bg.queue_redraw()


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


func _draw_static() -> void:
	var __t := Perf.t()
	_draw_static_body()
	Perf.add("draw.overview_draw_static", __t)


func _draw_static_body() -> void:
	if not _ready_flag:
		return
	UiStyle.panel(_bg, Rect2(0, 0, W, H), UiStyle.BG, 10)
	UiStyle.text(_bg, "CIRCUIT", Vector2(10, 17), 11, UiStyle.DIM)
	UiStyle.text(_bg, title, Vector2(W - 10, 17), 11, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 100)
	_bg.draw_polyline(_outline, Color(0.62, 0.65, 0.72), 4.0, true)
	_bg.draw_polyline(_outline, Color(0.12, 0.13, 0.16), 2.0, true)
	for c in track.corners:            # numbered corners as small ticks
		_bg.draw_circle(_to_map(track.samples[int(c["apex"])]), 2.2, Color(1.0, 0.75, 0.2))
	_bg.draw_circle(_to_map(track.samples[0]), 3.5, Color.WHITE)    # start / finish


func _draw_cars() -> void:
	var __t := Perf.t()
	_draw_cars_body()
	Perf.add("draw.overview_draw_cars", __t)


func _draw_cars_body() -> void:
	if not _ready_flag:
		return
	for e in race.entries:
		if e == race.player:
			continue
		_fg.draw_circle(_to_map(e.car.global_position), 3.2, e.car.body_color)
	var pp := _to_map(race.player.car.global_position)
	_fg.draw_circle(pp, 6.0, Color(1, 1, 1, 0.9))
	_fg.draw_circle(pp, 4.0, race.player.car.body_color)
	if rig != null:
		UiStyle.text(_fg, "CAM  " + rig.mode_name().to_upper(), Vector2(10, H - 8), 10, UiStyle.DIM)
