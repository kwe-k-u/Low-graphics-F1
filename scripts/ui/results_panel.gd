class_name ResultsPanel
extends Control
## Chequered-flag banner and the final classification table.

const W := 640.0
const ROW_H := 30.0

var race: RaceManager
var career := false
var extra_line := ""          # e.g. the team result in Team Principal mode
var summary := {}            # career: result of the race just recorded
const PODIUM_FOR := 6.0
var _podium_t := -1.0


func _init() -> void:
	custom_minimum_size = Vector2(W, 400)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	visible = race != null and (race.player.finished or race.state == RaceManager.State.FINISHED)
	if visible:
		if UiStyle.due(self, 30.0):
			queue_redraw()


## The podium: P2 / P1 / P3 on their steps, names and team colours, confetti when you're up there.
func _draw_podium(t: float) -> void:
	var p := race.player
	var steps := [[1, W * 0.5 - 90, 150.0], [0, W * 0.5 + 0, 210.0], [2, W * 0.5 + 90, 110.0]]   # [place index, centre x, height]
	UiStyle.panel(self, Rect2(0, 0, W, 400), Color(0.04, 0.05, 0.07, 0.9), 14, UiStyle.YELLOW, 2)
	UiStyle.text(self, "PODIUM", Vector2(W * 0.5, 40), 28, UiStyle.YELLOW, HORIZONTAL_ALIGNMENT_CENTER, W)
	var rise := clampf(t / 0.8, 0.0, 1.0)
	for s in steps:
		var e: RaceEntry = race.order[int(s[0])]
		var cx: float = s[1]
		var h: float = float(s[2]) * rise
		var base := 370.0
		var col := e.car.body_color
		UiStyle.panel(self, Rect2(cx - 42, base - h, 84, h), Color(0.16, 0.17, 0.2), 4, col, 2)
		UiStyle.text(self, str(int(s[0]) + 1), Vector2(cx, base - h + 34), 30, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 84)
		var nm := e.name.to_upper()
		UiStyle.text(self, nm, Vector2(cx, base - h - 14), 14, UiStyle.YELLOW if e == p else UiStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 120)
		draw_rect(Rect2(cx - 20, base - h - 34, 40, 6), col)
	if p.position <= 3 and p.finished:
		var cols := [UiStyle.YELLOW, UiStyle.RED, UiStyle.GREEN, UiStyle.BLUE, UiStyle.PURPLE, Color.WHITE]
		for i in 70:
			var x := fmod(float(i) * 97.3 + sin(t * 2.0 + i) * 18.0, W)
			var y := fmod(float(i) * 41.7 + t * (60.0 + float(i % 7) * 12.0), 380.0)
			draw_rect(Rect2(x, y, 5, 8), cols[i % cols.size()])
		UiStyle.text(self, "YOU FINISHED P%d!" % p.position, Vector2(W * 0.5, 74), 18, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_CENTER, W)


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.results_panel", __t)


func _draw_body() -> void:
	var p := race.player
	if race.state != RaceManager.State.FINISHED:
		var sim := race.can_simulate_to_end() and not race.player.tp_team
		UiStyle.panel(self, Rect2(W * 0.5 - 170, 0, 340, 84 if sim else 64), UiStyle.BG, 12, UiStyle.TEXT, 2)
		UiStyle.text(self, "CHEQUERED FLAG", Vector2(W * 0.5, 28), 22, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 340)
		UiStyle.text(self, "P%d" % p.position, Vector2(W * 0.5, 54), 22, UiStyle.YELLOW, HORIZONTAL_ALIGNMENT_CENTER, 340)
		if sim:
			UiStyle.text(self, "ENTER: simulate to the end", Vector2(W * 0.5, 76), 13, UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER, 340)
		return
	if _podium_t < 0.0:
		_podium_t = Time.get_ticks_msec() / 1000.0
	var since := Time.get_ticks_msec() / 1000.0 - _podium_t
	if since < PODIUM_FOR and race.order.size() >= 3 and race.order[0].finished:
		_draw_podium(since)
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
		UiStyle.text(self, line, Vector2(W * 0.5, h - 58), 14, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_CENTER, W)
		var sn := int(summary.get("strat_n", 0))
		var dc := float(summary.get("chem_delta", 0.0))
		var chem := float(summary.get("chemistry", 55.0))
		var line2 := "Team chemistry %s %d (%+.0f)" % [Career.chemistry_label(chem), int(chem), dc]
		if sn > 0:
			line2 = "Team strategy: %d of %d calls kept    |    " % [int(summary.get("strat_ok", 0)), sn] + line2
		UiStyle.text(self, line2, Vector2(W * 0.5, h - 38), 14, UiStyle.GREEN if dc >= 0.0 else UiStyle.YELLOW, HORIZONTAL_ALIGNMENT_CENTER, W)
	if extra_line != "":
		UiStyle.text(self, extra_line, Vector2(W * 0.5, h - 40), 14, UiStyle.GREEN, HORIZONTAL_ALIGNMENT_CENTER, W)
	UiStyle.text(self, ("ENTER: continue" if career else "ENTER: race again") + "      V: debrief      F3: replay", Vector2(W * 0.5, h - 14), 14, UiStyle.YELLOW, HORIZONTAL_ALIGNMENT_CENTER, W)
