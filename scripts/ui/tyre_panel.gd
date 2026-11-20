class_name TyrePanel
extends Control
## Bottom-left tyre widget: compound, four tyre blocks coloured by wear, temperature, next stop plan.

const W := 246.0
const H := 180.0

var race: RaceManager
var engineer: RaceEngineer


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	if UiStyle.due(self, 10.0):
		queue_redraw()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.tyre_panel", __t)


func _draw_body() -> void:
	if race == null:
		return
	var p := race.player
	var t := p.tyres
	UiStyle.panel(self, Rect2(0, 0, W, H), UiStyle.BG, 10)
	var ccol := TyreState.compound_color(t.compound)

	# four tyres (front pair above rear pair); the bar is the tread left, coloured by wear
	var wc := UiStyle.wear_color(t.wear)
	var left := clampf(1.0 - t.wear, 0.0, 1.0)
	for i in 4:
		var x := 18.0 + (i % 2) * 44.0
		var y := 24.0 + (i / 2) * 58.0
		UiStyle.panel(self, Rect2(x, y, 34, 48), Color(0.10, 0.11, 0.14), 6, ccol, 2)
		var fh := 40.0 * left
		if fh > 1.0:
			UiStyle.panel(self, Rect2(x + 4, y + 4 + (40.0 - fh), 26, fh), wc, 3)
	UiStyle.text(self, "TYRES", Vector2(18, 16), 11, UiStyle.DIM)

	# compound badge + text
	draw_circle(Vector2(130, 36), 17.0, ccol)
	draw_arc(Vector2(130, 36), 17.0, 0.0, TAU, 28, Color(0, 0, 0, 0.5), 2.0)
	UiStyle.text(self, TyreState.compound_letter(t.compound), Vector2(130, 43), 20, Color(0.05, 0.05, 0.08), HORIZONTAL_ALIGNMENT_CENTER, 34)
	UiStyle.text(self, TyreState.compound_name(t.compound).to_upper(), Vector2(158, 33), 15)
	# axle temperatures (front / rear) and the brakes
	UiStyle.text(self, "F %d°" % TyreState.celsius(t.temp_f), Vector2(158, 53), 12, _temp_col(t.temp_f))
	UiStyle.text(self, "R %d°" % TyreState.celsius(t.temp_r), Vector2(200, 53), 12, _temp_col(t.temp_r))
	var bt := p.brake_temp
	var bcol := UiStyle.RED if bt > RaceManager.BRAKE_FADE_AT else (UiStyle.YELLOW if bt > 800.0 else (UiStyle.BLUE if bt < 350.0 else UiStyle.GREEN))
	UiStyle.text(self, "BRAKES %d°%s" % [int(bt), "  FADE" if bt > RaceManager.BRAKE_FADE_AT else ""], Vector2(158, 69), 11, bcol)

	UiStyle.text(self, "%d%%" % int(t.wear * 100.0), Vector2(124, 100), 40, wc)
	UiStyle.text(self, "WEAR", Vector2(126, 114), 11, UiStyle.DIM)

	# damage per part: front wing, rear wing, floor, suspension
	UiStyle.text(self, "DAMAGE", Vector2(12, 150), 10, UiStyle.DIM)
	var keys := ["front_wing", "rear_wing", "floor", "suspension"]
	var tags := ["FW", "RW", "FL", "SU"]
	for k in 4:
		var lv := float(p.parts[keys[k]])
		var col := UiStyle.GREEN if lv < 0.05 else (UiStyle.YELLOW if lv < 0.35 else UiStyle.RED)
		var bx := 64.0 + k * 44.0
		UiStyle.panel(self, Rect2(bx, 140, 40, 14), Color(col.r, col.g, col.b, 0.25 if lv < 0.05 else 0.85), 3)
		UiStyle.text(self, tags[k] if lv < 0.05 else "%s %d" % [tags[k], int(lv * 100.0)], Vector2(bx + 20, 151), 10, UiStyle.TEXT if lv >= 0.05 else UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER)
	# plan line
	var plan_text := ""
	if p.pit_state != RaceEntry.Pit.NONE:
		plan_text = "In the pits"
	elif p.pit_request:
		plan_text = "Box: %s" % TyreState.compound_name(p.next_compound)
	elif engineer != null and engineer.plan.get("pit_lap", -1) > 0:
		plan_text = "Plan: lap %d > %s" % [engineer.plan["pit_lap"], TyreState.compound_letter(engineer.plan["next"])]
	else:
		plan_text = "No stop planned"
	UiStyle.text(self, plan_text, Vector2(12, H - 12), 13, UiStyle.YELLOW if p.pit_request else UiStyle.TEXT)
	UiStyle.text(self, "[P] pit  [1-4] tyre", Vector2(W - 10, H - 12), 11, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 120)


func _temp_col(t: float) -> Color:
	if t < 0.5:
		return UiStyle.BLUE
	if t > 0.85:
		return UiStyle.RED
	return UiStyle.GREEN
