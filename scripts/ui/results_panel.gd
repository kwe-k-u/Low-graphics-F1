class_name ResultsPanel
extends Control
## Chequered-flag banner and the final classification table.

const W := 640.0
const ROW_H := 30.0

var race: RaceManager
var career := false
var extra_line := ""          # e.g. the team result in Team Principal mode
var summary := {}            # career: result of the race just recorded


func _init() -> void:
	custom_minimum_size = Vector2(W, 400)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	visible = race != null and (race.player.finished or race.state == RaceManager.State.FINISHED)
	if visible:
		queue_redraw()


func _draw() -> void:
	var p := race.player
	if race.state != RaceManager.State.FINISHED:
		UiStyle.panel(self, Rect2(W * 0.5 - 170, 0, 340, 64), UiStyle.BG, 12, UiStyle.TEXT, 2)
		UiStyle.text(self, "CHEQUERED FLAG", Vector2(W * 0.5, 28), 22, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 340)
		UiStyle.text(self, "P%d" % p.position, Vector2(W * 0.5, 54), 22, UiStyle.YELLOW, HORIZONTAL_ALIGNMENT_CENTER, 340)
		return
	var h := 92.0 + race.order.size() * ROW_H + (26.0 if (career or extra_line != "") else 0.0)
	UiStyle.panel(self, Rect2(0, 0, W, h), Color(0.04, 0.05, 0.07, 0.94), 14, UiStyle.ACCENT, 2)
	UiStyle.text(self, "CLASSIFICATION", Vector2(24, 36), 24)
	UiStyle.text(self, "POS   DRIVER", Vector2(24, 62), 11, UiStyle.DIM)
	UiStyle.text(self, "TIME", Vector2(300, 62), 11, UiStyle.DIM)
	UiStyle.text(self, "BEST LAP", Vector2(400, 62), 11, UiStyle.DIM)
	UiStyle.text(self, "STOPS", Vector2(500, 62), 11, UiStyle.DIM)
	var leader: RaceEntry = race.order[0]
	for i in race.order.size():
		var e := race.order[i]
		var y := 72.0 + i * ROW_H
		UiStyle.panel(self, Rect2(14, y, W - 28, ROW_H - 3), UiStyle.BG_PLAYER if e == p else UiStyle.BG_ROW, 5)
		UiStyle.text(self, str(e.position), Vector2(30, y + 20), 16, UiStyle.TEXT)
		draw_rect(Rect2(56, y + 5, 4, ROW_H - 13), e.car.body_color)
		UiStyle.text(self, e.name.to_upper(), Vector2(70, y + 20), 16)
		var t := "DNF"
		if e.finished:
			var total := e.finish_time + e.penalty
			t = UiStyle.fmt_time(total) if e == leader else "+%.1fs" % (total - (leader.finish_time + leader.penalty))
			if e.penalty > 0.0:
				t += " (+%ds)" % int(e.penalty)
		UiStyle.text(self, t, Vector2(300, y + 20), 14, UiStyle.TEXT if e.finished else UiStyle.RED)
		UiStyle.text(self, UiStyle.fmt_time(e.best_lap), Vector2(400, y + 20), 14, UiStyle.DIM)
		var used := ""
		for c in e.compounds_used:
			used += TyreState.compound_letter(c)
		UiStyle.text(self, "%d  %s" % [e.pit_stops, used], Vector2(500, y + 20), 14, UiStyle.DIM)
	if career and not summary.is_empty():
		var line := "You: P%d (expected P%d)    +%d championship points    prize + salary $%s" % [
			summary["pos"], summary["expected"], summary["points"], Career.fmt_money(int(summary["prize"]) + int(summary["pay"]))]
		UiStyle.text(self, line, Vector2(W * 0.5, h - 40), 14, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_CENTER, W)
	if extra_line != "":
		UiStyle.text(self, extra_line, Vector2(W * 0.5, h - 40), 14, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_CENTER, W)
	UiStyle.text(self, ("ENTER: continue" if career else "ENTER: race again") + "      V: engineer and coach debrief", Vector2(W * 0.5, h - 14), 14, UiStyle.YELLOW, HORIZONTAL_ALIGNMENT_CENTER, W)
