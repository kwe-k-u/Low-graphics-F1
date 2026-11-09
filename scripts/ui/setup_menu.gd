class_name SetupMenu
extends CanvasLayer
## Full-screen car-setup overlay. Works while the game is paused, so it can be opened from the race pause menu,
## the main menu, or the career garage.
##   Up/Down (W/S)  select      Left/Right (A/D)  adjust (hold Shift for big steps)
##   Backspace  reset the selected setting      R  reset everything      Esc / Tab  close and save

signal closed
signal changed

const PANEL := Rect2(120, 50, 1040, 620)
const ROW_H := 31.0
const LEFT_COL_X := 150.0
const RIGHT_COL_X := 650.0
const BAR_X := 235.0
const BAR_W := 120.0

var setup: CarSetup
var selected := 0
var open := false

var _draw_ctrl := _Canvas.new()


class _Canvas extends Control:
	var menu: SetupMenu

	func _init() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		if menu != null:
			menu.render(self)

	func _gui_input(event: InputEvent) -> void:
		if menu != null:
			menu.mouse(event, self)


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_draw_ctrl.menu = self
	add_child(_draw_ctrl)
	visible = false


func show_menu(s: CarSetup) -> void:
	setup = s
	open = true
	visible = true
	get_tree().paused = true
	_draw_ctrl.queue_redraw()


func close_menu() -> void:
	if not open:
		return
	open = false
	visible = false
	setup.save()
	get_tree().paused = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not open or not (event is InputEventKey) or not event.pressed:
		return
	var step := 5 if event.shift_pressed else 1
	match event.keycode:
		KEY_ESCAPE, KEY_TAB:
			close_menu()
		KEY_UP, KEY_W:
			selected = (selected - 1 + CarSetup.PARAMS.size()) % CarSetup.PARAMS.size()
		KEY_DOWN, KEY_S:
			selected = (selected + 1) % CarSetup.PARAMS.size()
		KEY_LEFT, KEY_A:
			_adjust(-step)
		KEY_RIGHT, KEY_D:
			_adjust(step)
		KEY_BACKSPACE:
			setup.set_value(CarSetup.PARAMS[selected]["key"], CarSetup.PARAMS[selected]["def"])
			changed.emit()
		KEY_R:
			setup.reset()
			changed.emit()
	get_viewport().set_input_as_handled()
	_draw_ctrl.queue_redraw()


func _adjust(steps: int) -> void:
	setup.adjust(CarSetup.PARAMS[selected]["key"], steps)
	changed.emit()


func _row_pos(i: int) -> Vector2:
	var key_group: String = CarSetup.PARAMS[i]["group"]
	var left_groups := ["BRAKES", "AERODYNAMICS", "DRIVETRAIN", "SUSPENSION"]
	var col_x := LEFT_COL_X if left_groups.has(key_group) else RIGHT_COL_X
	var y := 156.0
	for j in i:
		var g: String = CarSetup.PARAMS[j]["group"]
		if (left_groups.has(g)) == (left_groups.has(key_group)):
			y += ROW_H
			if j + 1 < CarSetup.PARAMS.size() and CarSetup.PARAMS[j + 1]["group"] != g and left_groups.has(CarSetup.PARAMS[j + 1]["group"]) == left_groups.has(key_group):
				y += 28.0
	return Vector2(col_x, y)


func render(c: Control) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0, 0, 0, 0.62))
	UiStyle.panel(c, PANEL, Color(0.04, 0.05, 0.07, 0.97), 14, UiStyle.ACCENT, 2)
	UiStyle.text(c, "CAR SETUP", Vector2(PANEL.position.x + 30, PANEL.position.y + 44), 28)
	UiStyle.text(c, "Up/Down select    Left/Right adjust (Shift = x5)    Backspace reset one    R reset all    Esc close & save",
		Vector2(PANEL.position.x + 30, PANEL.position.y + 70), 13, UiStyle.DIM)
	var last_group := ""
	for i in CarSetup.PARAMS.size():
		var p: Dictionary = CarSetup.PARAMS[i]
		var pos := _row_pos(i)
		if p["group"] != last_group:
			UiStyle.text(c, String(p["group"]), Vector2(pos.x, pos.y - 12.0), 12, UiStyle.YELLOW)
			last_group = p["group"]
		var key: String = p["key"]
		var sel := i == selected
		if sel:
			UiStyle.panel(c, Rect2(pos.x - 8, pos.y - 6, 470, ROW_H - 2), Color(0.30, 0.06, 0.08, 0.95), 6)
		UiStyle.text(c, String(p["label"]), Vector2(pos.x, pos.y + 14), 15, UiStyle.TEXT if sel else Color(0.85, 0.87, 0.92))
		var bx := pos.x + 215.0
		c.draw_rect(Rect2(bx, pos.y + 6, BAR_W, 8), Color(0.16, 0.17, 0.21))
		var f := setup.fraction(key)
		c.draw_rect(Rect2(bx, pos.y + 6, BAR_W * f, 8), UiStyle.ACCENT if sel else Color(0.55, 0.58, 0.66))
		c.draw_circle(Vector2(bx + BAR_W * f, pos.y + 10), 6.0, Color.WHITE)
		var val_col := UiStyle.TEXT if setup.is_default(key) else UiStyle.YELLOW
		UiStyle.text(c, setup.format(key), Vector2(bx + BAR_W + 16.0, pos.y + 15), 14, val_col)
	# help text for the selection
	var sp: Dictionary = CarSetup.PARAMS[selected]
	var help_rect := Rect2(PANEL.position.x + 30, PANEL.end.y - 118, PANEL.size.x - 60, 92)
	UiStyle.panel(c, help_rect, Color(0.09, 0.10, 0.13, 0.95), 8)
	UiStyle.text(c, String(sp["label"]).to_upper(), Vector2(help_rect.position.x + 16, help_rect.position.y + 26), 14, UiStyle.YELLOW)
	c.draw_multiline_string(ThemeDB.fallback_font, Vector2(help_rect.position.x + 16, help_rect.position.y + 48), String(sp["help"]),
		HORIZONTAL_ALIGNMENT_LEFT, help_rect.size.x - 32, 14, 3, UiStyle.TEXT)


func mouse(event: InputEvent, c: Control) -> void:
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	var m: Vector2 = event.position
	for i in CarSetup.PARAMS.size():
		var pos := _row_pos(i)
		if Rect2(pos.x - 8, pos.y - 6, 470, ROW_H - 2).has_point(m):
			selected = i
			var bx := pos.x + 215.0
			if m.x >= bx - 6 and m.x <= bx + BAR_W + 6:
				var p: Dictionary = CarSetup.PARAMS[i]
				var f := clampf((m.x - bx) / BAR_W, 0.0, 1.0)
				setup.set_value(p["key"], lerpf(float(p["min"]), float(p["max"]), f))
				changed.emit()
			c.queue_redraw()
			return
