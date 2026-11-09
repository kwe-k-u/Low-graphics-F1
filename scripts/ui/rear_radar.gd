class_name RearRadar
extends Control
## Pointer for cars approaching from behind (as in the F1 games): a marker whose horizontal position shows which side
## of you the car is on, growing and turning red as it closes. Cars alongside get a bar on that edge of the screen.

const W := 560.0
const H := 54.0
const RANGE := 90.0

var race: RaceManager

var _t := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	if race == null or not race.is_racing() or race.player.finished:
		return
	var p := race.player
	var f := p.car.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var r := f.cross(Vector3.UP)
	for o in race.entries:
		if o == p or o.in_pit_sequence() or o.finished:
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
		var col := UiStyle.YELLOW.lerp(UiStyle.RED, clampf(1.0 - d / 35.0, 0.0, 1.0))
		var cx := W * 0.5 + clampf(lat / 8.0, -1.0, 1.0) * (W * 0.42)
		var size := 8.0 + 14.0 * close
		var pulse := 1.0 if d > 25.0 else (0.65 + 0.35 * sin(_t * 18.0))
		col.a = (0.45 + 0.55 * close) * pulse
		var cy := 8.0 + size
		draw_colored_polygon(PackedVector2Array([Vector2(cx, cy - size), Vector2(cx - size, cy + size * 0.4), Vector2(cx + size, cy + size * 0.4)]), col)
		var gap := d / maxf(p.car.forward_speed, 20.0)
		UiStyle.text(self, "%s  %.1fs" % [String(o.name).left(3).to_upper(), gap], Vector2(cx, H - 2), 12, col, HORIZONTAL_ALIGNMENT_CENTER, 90)
