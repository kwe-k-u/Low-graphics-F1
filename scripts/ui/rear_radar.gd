class_name RearRadar
extends Control
## Pointer for cars approaching from behind (as in the F1 games): a marker whose horizontal position shows which side
## of you the car is on. It stays green while the car is far enough to only keep an eye on, turns orange as it closes and
## red when it is close enough to attack. The driver's initials sit under it; the gap in seconds is only printed from
## cameras that are not chasing the car (TV), where you cannot judge the distance by eye.

const W := 560.0
const H := 54.0
const RANGE := 90.0
const ORANGE := Color(1.0, 0.58, 0.12)
const FAR := 55.0       # m: beyond this the marker is green
const NEAR := 22.0      # m: inside this it is red

var race: RaceManager
var rig: CameraRig

var _t := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	if UiStyle.due(self, 30.0):
		queue_redraw()


static func colour_for(d: float) -> Color:
	if d <= NEAR:
		return UiStyle.RED
	if d <= FAR:
		return ORANGE
	return UiStyle.GREEN


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.rear_radar", __t)


func _draw_body() -> void:
	if race == null or not race.is_racing() or race.player.finished:
		return
	var p := race.player
	var f := p.car.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var r := f.cross(Vector3.UP)
	var show_gap := rig != null and rig.mode == CameraRig.Mode.TV
	for o in race.entries:
		if o == p or o.hidden or o.in_pit_sequence() or o.finished:
			continue
		var rel := o.car.global_position - p.car.global_position
		var lon := rel.dot(f)
		var lat := rel.dot(r)
		if lon > 4.0 or lon < -RANGE or absf(lat) > 14.0:
			continue
		# Alongside: a bar on that edge of the screen so you don't turn into it.
		if absf(lon) < 3.5 and absf(lat) < 5.0:
			var vp := get_viewport_rect().size
			var gp := get_global_rect().position
			var edge := vp.x - gp.x - 24.0 if lat > 0.0 else -gp.x + 6.0
			draw_rect(Rect2(edge, vp.y * 0.4 - gp.y, 18.0, 160.0), Color(1.0, 0.25, 0.15, 0.8))
		var d := -lon
		if d <= 0.5:
			continue
		var close := clampf(1.0 - d / RANGE, 0.0, 1.0)
		var col := colour_for(d)
		var cx := W * 0.5 + clampf(lat / 8.0, -1.0, 1.0) * (W * 0.42)
		var size := 8.0 + 14.0 * close
		var pulse := 1.0 if d > NEAR else (0.65 + 0.35 * sin(_t * 18.0))
		col.a = (0.55 + 0.45 * close) * pulse
		var cy := 8.0 + size
		draw_colored_polygon(PackedVector2Array([Vector2(cx, cy - size), Vector2(cx - size, cy + size * 0.4), Vector2(cx + size, cy + size * 0.4)]), col)
		var label := UiStyle.code_for(o.name)
		if show_gap:
			label += "  %.1fs" % (d / maxf(p.car.forward_speed, 20.0))
		UiStyle.text(self, label, Vector2(cx, H - 2), 12, col, HORIZONTAL_ALIGNMENT_CENTER, 90)
