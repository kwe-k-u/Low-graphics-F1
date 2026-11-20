class_name LocalMap
extends Control
## "Where are the turns?" - a track-up map of the stretch of circuit around the player: the road behind and
## ahead, numbered corners coloured by severity, rival cars, and a readout of the next corner.

const W := 256.0
const MAP_H := 238.0
const HEAD_H := 36.0
const SCALE := 0.26            # pixels per metre (map covers ~900 m)
const SAMPLES_BEHIND := 55
const SAMPLES_AHEAD := 150

var race: RaceManager
var track: Track
var weather: WeatherSystem
var line: RacingLine
var engineer: RaceEngineer
var _origin := Vector2(W * 0.5, HEAD_H + MAP_H * 0.72)

# world-XZ geometry, built once (the pit lane again when the shown car changes - Team Principal swaps)
var _cache_n := -1
var _road_xz := PackedVector2Array()
var _line_seg := PackedVector2Array()     # 2 points per sample: k, k+1
var _line_col := PackedColorArray()
var _corner_xz: Array[PackedVector2Array] = []
var _pit_xz := PackedVector2Array()
var _pit_for: RaceEntry


func _init() -> void:
	custom_minimum_size = Vector2(W, HEAD_H + MAP_H)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if UiStyle.due(self, 40.0):        # track-up and rotating: 40 Hz stays smooth, half the cost of 90+ fps
		queue_redraw()


static func severity_color(radius: float) -> Color:
	if radius < 70.0:
		return Color(1.0, 0.30, 0.25)
	if radius < 115.0:
		return Color(1.0, 0.62, 0.15)
	return Color(1.0, 0.88, 0.25)


static func severity_name(radius: float) -> String:
	if radius < 70.0:
		return "Slow"
	if radius < 115.0:
		return "Medium"
	return "Fast"


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.local_map", __t)


func _draw_body() -> void:
	if race == null or track == null:
		return
	var p := race.player
	var n := track.samples.size()
	var idx := p.last_idx
	var fwd := track.tangent_at(idx)
	var right := track.right_at(idx)
	var origin_w := p.car.global_position

	UiStyle.panel(self, Rect2(0, 0, W, HEAD_H + MAP_H), UiStyle.BG, 10)
	_ensure_cache(p)

	# Everything on the road is drawn in world XZ (cached once) through one transform: the GPU does the rotation, so a
	# redraw no longer runs ~600 GDScript point transforms. Line widths are divided by SCALE to stay in pixels.
	var r2 := Vector2(right.x, right.z)
	var f2 := Vector2(fwd.x, fwd.z)
	var xf := Transform2D(Vector2(r2.x, -f2.x) * SCALE, Vector2(r2.y, -f2.y) * SCALE, Vector2.ZERO)
	xf.origin = _origin - xf.basis_xform(Vector2(origin_w.x, origin_w.z))
	draw_set_transform_matrix(xf)
	var k := 1.0 / SCALE

	# --- road (behind dimmed, ahead bright). The wide strokes are NOT antialiased: Godot builds AA polylines from
	# many feathered pieces, and at 6-9 px wide the stair-stepping is barely visible.
	var behind := _ring(_road_xz, idx - SAMPLES_BEHIND, SAMPLES_BEHIND + 1)
	var ahead := _ring(_road_xz, idx, SAMPLES_AHEAD + 1)
	draw_polyline(behind, Color(0.35, 0.37, 0.42, 0.7), 9.0 * k, false)
	draw_polyline(ahead, Color(0.62, 0.65, 0.72), 9.0 * k, false)
	draw_polyline(behind, Color(0.12, 0.13, 0.16), 6.0 * k, false)
	draw_polyline(ahead, Color(0.16, 0.17, 0.21), 6.0 * k, false)

	# --- racing line overlay: green = throttle, yellow = hold, red = brake
	if line != null and line.visible and _line_col.size() == n:
		var start := (idx - 6 + n) % n
		var cnt := SAMPLES_AHEAD + 6
		draw_multiline_colors(_ring(_line_seg, start * 2, cnt * 2), _ring_col(_line_col, start, cnt), 2.5 * k, true)

	# --- pit lane (thin blue line); off-map parts are clipped
	if _pit_xz.size() >= 2:
		draw_polyline(_pit_xz, Color(0.30, 0.55, 1.0, 0.7), 2.0 * k, true)

	# --- start/finish line
	var rel_start := ((0 - idx + n + n / 2) % n) - n / 2
	if rel_start >= -SAMPLES_BEHIND and rel_start <= SAMPLES_AHEAD:
		var s0 := track.samples[0]
		var sd := track.right_at(0) * 9.0
		draw_line(Vector2(s0.x - sd.x, s0.z - sd.z), Vector2(s0.x + sd.x, s0.z + sd.z), Color.WHITE, 2.5 * k)

	# --- corners: coloured overlay (world space), then the numbered badges in screen space
	var badges := []
	for ci in track.corners.size():
		var c: Dictionary = track.corners[ci]
		var apex: int = c["apex"]
		var rel := ((apex - idx + n + n / 2) % n) - n / 2
		if rel < -SAMPLES_BEHIND or rel > SAMPLES_AHEAD:
			continue
		var col := severity_color(c["radius"])
		var seg: PackedVector2Array = _corner_xz[ci]
		if seg.size() >= 2:
			draw_polyline(seg, col, 4.0 * k, true)
		badges.append([c, col])
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for bc in badges:
		var c: Dictionary = bc[0]
		var col: Color = bc[1]
		var apex: int = c["apex"]
		var m0 := _to_map(track.samples[(apex - 1 + n) % n], origin_w, fwd, right)
		var m1 := _to_map(track.samples[(apex + 1) % n], origin_w, fwd, right)
		var d := (m1 - m0).normalized()
		var left_n := Vector2(d.y, -d.x)
		var outside := left_n * (16.0 if int(c["dir"]) > 0 else -16.0)   # outside of the bend
		var lp := _to_map(track.samples[apex], origin_w, fwd, right) + outside
		draw_circle(lp, 9.0, Color(0.05, 0.06, 0.08, 0.95))
		draw_arc(lp, 9.0, 0.0, TAU, 20, col, 2.0)
		UiStyle.text(self, str(c["number"]), Vector2(lp.x, lp.y + 4.5), 12, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER)

	# --- other cars, then the player
	for e in race.entries:
		if e == p or e.hidden:
			continue
		var cp := _to_map(e.car.global_position, origin_w, fwd, right)
		if Rect2(0, HEAD_H, W, MAP_H).has_point(cp):
			draw_circle(cp, 5.0, Color(0, 0, 0, 0.8))
			draw_circle(cp, 3.8, e.car.body_color)
	var cf := p.car.global_basis.z
	var v := Vector2(cf.dot(right), -cf.dot(fwd)).normalized()
	var perp := Vector2(-v.y, v.x)
	var tri := PackedVector2Array([_origin + v * 11.0, _origin - v * 7.0 + perp * 6.5, _origin - v * 7.0 - perp * 6.5])
	draw_colored_polygon(tri, Color.WHITE)
	draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0, 0.8), 1.5, true)

	# --- header: the race engineer's short driving notes (the next-corner readout lives on the dash)
	UiStyle.panel(self, Rect2(0, 0, W, HEAD_H), Color(0.02, 0.03, 0.05, 0.94), 10)
	var note := engineer.current_note() if engineer != null else {}
	if note.is_empty():
		UiStyle.text(self, "ENGINEER", Vector2(10, 15), 10, UiStyle.DIM)
		UiStyle.text(self, "Nothing to add.", Vector2(10, 30), 13, UiStyle.DIM)
	else:
		var ncol := [UiStyle.GREEN, UiStyle.YELLOW, UiStyle.RED][clampi(int(note["kind"]), 0, 2)] as Color
		var fade := clampf((engineer.NOTE_FOR - (Time.get_ticks_msec() / 1000.0 - float(note["born"]))) / 1.5, 0.0, 1.0)
		ncol.a = fade
		UiStyle.text(self, "ENGINEER", Vector2(10, 15), 10, Color(ncol.r, ncol.g, ncol.b, 0.8 * fade))
		UiStyle.text(self, String(note["text"]), Vector2(10, 30), 14, Color(1, 1, 1, fade))
	UiStyle.panel(self, Rect2(0, 0, W, HEAD_H + MAP_H), Color(0, 0, 0, 0), 10, Color(0.3, 0.33, 0.4, 0.9), 1)


func _ensure_cache(p: RaceEntry) -> void:
	var n := track.samples.size()
	if _cache_n != n:
		_cache_n = n
		_road_xz.resize(n)
		for i in n:
			_road_xz[i] = Vector2(track.samples[i].x, track.samples[i].z)
		_corner_xz.clear()
		for c in track.corners:
			var seg := PackedVector2Array()
			for i in range(int(c["start"]), int(c["end"]) + 1):
				seg.append(_road_xz[i % n])
			_corner_xz.append(seg)
		_line_seg.clear()
		_line_col.clear()
		if line != null and line.points.size() == n:
			for i in n:
				var a := line.points[i]
				var b := line.points[(i + 1) % n]
				_line_seg.append(Vector2(a.x, a.z))
				_line_seg.append(Vector2(b.x, b.z))
				_line_col.append(line.color_for(line.actions[i]))
	if _pit_for != p:
		_pit_for = p
		_pit_xz.clear()
		for pt in p.pit_path:
			_pit_xz.append(Vector2(pt.x, pt.z))


## `count` items of a ring buffer from `start` (wrapping), as one packed array.
static func _ring(a: PackedVector2Array, start: int, count: int) -> PackedVector2Array:
	var n := a.size()
	start = ((start % n) + n) % n
	if start + count <= n:
		return a.slice(start, start + count)
	return a.slice(start) + a.slice(0, start + count - n)


static func _ring_col(a: PackedColorArray, start: int, count: int) -> PackedColorArray:
	var n := a.size()
	start = ((start % n) + n) % n
	if start + count <= n:
		return a.slice(start, start + count)
	return a.slice(start) + a.slice(0, start + count - n)


func _to_map(world: Vector3, origin_w: Vector3, fwd: Vector3, right: Vector3) -> Vector2:
	var rel := world - origin_w
	return _origin + Vector2(rel.dot(right), -rel.dot(fwd)) * SCALE


## Advised speed for a corner: from the racing line's profile when it exists.
func _advised_for(c: Dictionary) -> int:
	if line != null:
		return int(round(line.speeds[int(c["apex"])] * 3.6 / 5.0) * 5.0)
	return _advised_kmh(float(c["radius"]))


## A comfortable (not maximum) speed for a corner of this radius in current grip.
func _advised_kmh(radius: float) -> int:
	var mu := Car.MU0 * 0.78 * race.player.car.grip
	var denom := 1.0 / radius - mu * race.player.car.downforce_k / Car.MASS
	var v := Car.TOP_SPEED if denom <= 0.00001 else sqrt(mu * 9.81 / denom)
	return int(round(minf(v, Car.TOP_SPEED) * 3.6 / 5.0) * 5.0)

