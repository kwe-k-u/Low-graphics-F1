class_name PauseMenu
extends CanvasLayer
## Esc menu during a race: resume, car setup, restart (quick race only), back to the main menu.

signal resumed
signal setup_requested
signal restart_requested
signal quit_requested

var open := false
var open_from_setup := true       # after the setup screen closes, come back here (false when setup was opened directly)
var _shown_frame := -1
var _restart_btn: Button
var _first_btn: Button


func _ready() -> void:
	layer = 35
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.theme = UiTheme.get_theme()
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var title := Label.new()
	title.text = "PAUSED"
	title.add_theme_font_size_override("font_size", 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_first_btn = _btn(v, "Resume", func() -> void: hide_menu(); resumed.emit())
	_btn(v, "Car setup", func() -> void: hide_menu(false); setup_requested.emit())
	_restart_btn = _btn(v, "Restart race", func() -> void: restart_requested.emit())
	_btn(v, "Quit to main menu", func() -> void: quit_requested.emit())


func _btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 46)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func configure(allow_restart: bool) -> void:
	_restart_btn.disabled = not allow_restart
	_restart_btn.tooltip_text = "" if allow_restart else "Not available in a career race"


func show_menu() -> void:
	open = true
	visible = true
	_shown_frame = Engine.get_process_frames()
	get_tree().paused = true
	_first_btn.grab_focus()


## `unpause`: false when handing over to the setup screen, which keeps the tree paused.
func hide_menu(unpause := true) -> void:
	open = false
	visible = false
	if unpause:
		get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if open and event.is_action_pressed("ui_cancel") and Engine.get_process_frames() != _shown_frame:
		hide_menu()
		resumed.emit()
		get_viewport().set_input_as_handled()
