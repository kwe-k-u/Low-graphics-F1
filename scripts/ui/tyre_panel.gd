class_name TyrePanel
extends Control
## Bottom-left tyre widget: compound, four tyre blocks coloured by wear, temperature, next stop plan.

const W := 246.0
const H := 150.0

var race: RaceManager
var engineer: RaceEngineer


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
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
	var temp_col := UiStyle.GREEN
	if t.temp_label() == "cold":
		temp_col = UiStyle.BLUE
	elif t.temp_label() == "hot":
		temp_col = UiStyle.RED
	UiStyle.text(self, t.temp_label().to_upper(), Vector2(158, 51), 12, temp_col)

	UiStyle.text(self, "%d%%" % int(t.wear * 100.0), Vector2(124, 100), 40, wc)
	UiStyle.text(self, "WEAR", Vector2(126, 114), 11, UiStyle.DIM)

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
