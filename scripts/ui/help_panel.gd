class_name HelpPanel
extends Control
## Controls cheat-sheet. Shown on the grid and toggled with [H].

const W := 660.0
const H := 276.0

var race: RaceManager
var forced := false      # toggled by H


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(_delta: float) -> void:
	var show_now := forced or (race != null and (race.state == RaceManager.State.GRID or race.state == RaceManager.State.COUNTDOWN))
	if show_now != visible:
		visible = show_now
	if visible:
		queue_redraw()


func _draw() -> void:
	UiStyle.panel(self, Rect2(0, 0, W, H), Color(0.04, 0.05, 0.07, 0.94), 12, Color(0.3, 0.33, 0.4), 1)
	UiStyle.text(self, "CONTROLS", Vector2(20, 30), 18)
	var left := [["W / S", "Throttle / brake (reverse at a stop)"], ["A / D", "Steer"], ["C", "Change camera"],
		["E", "Cycle weather"], ["R", "Reset to track"], ["L", "Racing line"], ["H / M / F2", "Help / mute / graphics"]]
	var right := [["P", "Request pit stop"], ["1-4 / T", "Choose tyres (grid = start set)"], ["G", "Ask engineer: strategy"],
		["[ / ]", "Brake bias back / forward"], ["Tab", "Car setup"], ["Esc", "Pause menu"],
		["Y / U", "Copy / refuse the principal's call"], ["X", "After your race: watch other cars"]]
	for i in left.size():
		UiStyle.text(self, left[i][0], Vector2(20, 64 + i * 26), 14, UiStyle.YELLOW)
		UiStyle.text(self, left[i][1], Vector2(96, 64 + i * 26), 13, UiStyle.TEXT)
	for i in right.size():
		UiStyle.text(self, right[i][0], Vector2(350, 64 + i * 26), 14, UiStyle.YELLOW)
		UiStyle.text(self, right[i][1], Vector2(430, 64 + i * 26), 13, UiStyle.TEXT)
	UiStyle.text(self, "Gamepad: RT/LT throttle & brake, left stick steer, Y camera, B pit, D-pad up tyre", Vector2(20, H - 16), 11, UiStyle.DIM)
