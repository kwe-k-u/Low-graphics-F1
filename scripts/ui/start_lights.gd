class_name StartLights
extends Control
## The five-column start gantry, then a short "GO" flash.

const W := 330.0
const H := 96.0

var race: RaceManager


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	var counting := race != null and race.state == RaceManager.State.COUNTDOWN
	var go_flash := race != null and race.state == RaceManager.State.RACING and race.race_time < 1.2
	visible = counting or go_flash
	if visible:
		if UiStyle.due(self, 30.0):
			queue_redraw()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.start_lights", __t)


func _draw_body() -> void:
	if race.state != RaceManager.State.COUNTDOWN:
		UiStyle.panel(self, Rect2(W * 0.5 - 70, 20, 140, 54), Color(0.05, 0.2, 0.08, 0.9), 10, UiStyle.GREEN, 2)
		UiStyle.text(self, "GO!", Vector2(W * 0.5, 62), 40, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_CENTER, 140.0)
		return
	UiStyle.panel(self, Rect2(0, 0, W, H), Color(0.03, 0.03, 0.04, 0.92), 12)
	for i in 5:
		var x := 16.0 + i * 61.0
		UiStyle.panel(self, Rect2(x, 8, 50, H - 16), Color(0.08, 0.08, 0.10), 8)
		for j in 2:
			var c := Vector2(x + 25.0, 30.0 + j * 38.0)
			var lit := i < race.lights
			draw_circle(c, 16.0, Color(0.95, 0.06, 0.05) if lit else Color(0.16, 0.05, 0.05))
			if lit:
				draw_circle(c, 9.0, Color(1.0, 0.45, 0.35, 0.55))
