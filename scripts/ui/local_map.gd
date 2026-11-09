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


func _init() -> void:
	custom_minimum_size = Vector2(W, HEAD_H + MAP_H)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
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
	if race == null or track == null:
		return
	var p := race.player
	var n := track.samples.size()
	var idx := p.last_idx
	var fwd := track.tangent_at(idx)
	var right := track.right_at(idx)
	var origin_w := p.car.global_position

	UiStyle.panel(self, Rect2(0, 0, W, HEAD_H + MAP_H), UiStyle.BG, 10)

	# --- road (behind dimmed, ahead bright)
	var behind := PackedVector2Array()
	var ahead := PackedVector2Array()
	for o in range(-SAMPLES_BEHIND, SAMPLES_AHEAD + 1):
		var m := _to_map(track.samples[(idx + o + n) % n], origin_w, fwd, right)
		if o <= 0:
			behind.append(m)
		if o >= 0:
			ahead.append(m)
	draw_polyline(behind, Color(0.35, 0.37, 0.42, 0.7), 9.0, true)
	draw_polyline(ahead, Color(0.62, 0.65, 0.72), 9.0, true)
	draw_polyline(behind, Color(0.12, 0.13, 0.16), 6.0, true)
	draw_polyline(ahead, Color(0.16, 0.17, 0.21), 6.0, true)

	# --- racing line overlay: green = throttle, yellow = hold, red = brake
	if line != null and line.visible:
		var seg := PackedVector2Array()
		var cols := PackedColorArray()
		for o in range(-6, SAMPLES_AHEAD):
			var k := (idx + o + n) % n
			seg.append(_to_map(line.points[k], origin_w, fwd, right))
			seg.append(_to_map(line.points[(k + 1) % n], origin_w, fwd, right))
			cols.append(line.color_for(line.actions[k]))
		draw_multiline_colors(seg, cols, 2.5, true)

	# --- pit lane (thin blue line) while it is in view
	var pit_pts := PackedVector2Array()
	for pt in p.pit_path:
		pit_pts.append(_to_map(pt, origin_w, fwd, right))
	draw_polyline(pit_pts, Color(0.30, 0.55, 1.0, 0.7), 2.0, true)

	# --- start/finish line
	var rel_start := ((0 - idx + n + n / 2) % n) - n / 2
	if rel_start >= -SAMPLES_BEHIND and rel_start <= SAMPLES_AHEAD:
		var sp := _to_map(track.samples[0], origin_w, fwd, right)
		var sd := _to_map(track.samples[0] + track.right_at(0) * 9.0, origin_w, fwd, right) - sp
		draw_line(sp - sd, sp + sd, Color.WHITE, 2.5)

	# --- corners: coloured overlay + numbered badge
	for c in track.corners:
		var apex: int = c["apex"]
		var rel := ((apex - idx + n + n / 2) % n) - n / 2
		if rel < -SAMPLES_BEHIND or rel > SAMPLES_AHEAD:
			continue
		var col := severity_color(c["radius"])
		var seg := PackedVector2Array()
		for i in range(int(c["start"]), int(c["end"]) + 1):
			seg.append(_to_map(track.samples[i % n], origin_w, fwd, right))
		if seg.size() >= 2:
			draw_polyline(seg, col, 4.0, true)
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

