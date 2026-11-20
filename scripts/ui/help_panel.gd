class_name HelpPanel
extends Control
## Controls cheat-sheet. Shown on the grid and toggled with [H].

const W := 660.0
const H := 364.0

var race: RaceManager
var forced := false      # toggled by H
var on_grid := true      # shown automatically on the grid (off in Team Principal mode: the pit wall is there)
var tp_mode := false


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	var show_now := forced or (on_grid and race != null and (race.state == RaceManager.State.GRID or race.state == RaceManager.State.COUNTDOWN))
	if show_now != visible:
		visible = show_now
	if visible:
		if UiStyle.due(self, 5.0):
			queue_redraw()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.help_panel", __t)


func _draw_body() -> void:
	UiStyle.panel(self, Rect2(0, 0, W, H), Color(0.04, 0.05, 0.07, 0.94), 12, Color(0.3, 0.33, 0.4), 1)
	UiStyle.text(self, "CONTROLS", Vector2(20, 30), 18)
	if tp_mode:
		_draw_tp()
		return
	var left := [["W / S", "Throttle / brake (reverse at a stop)"], ["A / D", "Steer"], ["C", "Change camera"],
		["E", "Cycle weather"], ["R", "Reset to track"], ["L", "Racing line"], ["H / M / F2", "Help / mute / graphics"],
		["N", "Make the engineer's set-up change"], ["Enter", "After your flag: simulate to the end"], ["Space", "Push-to-pass (F3)"], ["F3 / F4", "Replay / next highlight (after)"]]
	var right := [["P", "Request pit stop"], ["1-4 / T", "Choose tyres (grid = start set)"], ["G", "Ask engineer: strategy"],
		["[ / ]", "Brake bias back / forward"], ["Tab", "Car setup"], ["Esc", "Pause menu"],
		["Y / U", "Copy now / refuse the principal's call (it counts as accepted after 10 s)"], ["F", "Appeal a penalty"], ["X", "After your race: watch other cars"]]
	for i in left.size():
		UiStyle.text(self, left[i][0], Vector2(20, 64 + i * 26), 14, UiStyle.YELLOW)
		UiStyle.text(self, left[i][1], Vector2(96, 64 + i * 26), 13, UiStyle.TEXT)
	for i in right.size():
		UiStyle.text(self, right[i][0], Vector2(350, 64 + i * 26), 14, UiStyle.YELLOW)
		UiStyle.text(self, right[i][1], Vector2(430, 64 + i * 26), 13, UiStyle.TEXT)
	UiStyle.text(self, "Gamepad: RT/LT throttle & brake, left stick steer, Y camera, B pit, D-pad up tyre", Vector2(20, H - 16), 11, UiStyle.DIM)


func _draw_tp() -> void:
	UiStyle.text(self, "Team Principal: everything on the pit wall (right) is a button. Keys:", Vector2(130, 30), 12, UiStyle.DIM)
	var left := [["Click a card / X", "Take that car (camera, orders)"], ["P", "Box / cancel (right tyres for the weather)"], ["1-4 / T", "Next set: soft, medium, hard, wet"],
		["Up / Down", "Push / conserve"], ["Y", "Pace follows the weekend targets"], ["G", "Strategy card"], ["C / H / Esc", "Camera / help / pause"]]
	var right := [["O / K / J / I", "Hold / swap / protect / free race"], ["Z / B", "Inside / outside line, next corner"],
		["Q / F", "Accept / decline the oldest request"], ["AUTO", "Plan's stops + automatic weather calls"], ["APPEAL", "Ask the stewards to review a penalty"],
		["Click a tower row", "That car's graphs"]]
	for i in left.size():
		UiStyle.text(self, left[i][0], Vector2(20, 64 + i * 26), 13, UiStyle.YELLOW)
		UiStyle.text(self, left[i][1], Vector2(146, 64 + i * 26), 12, UiStyle.TEXT)
	for i in right.size():
		UiStyle.text(self, right[i][0], Vector2(360, 64 + i * 26), 13, UiStyle.YELLOW)
		UiStyle.text(self, right[i][1], Vector2(470, 64 + i * 26), 12, UiStyle.TEXT)
