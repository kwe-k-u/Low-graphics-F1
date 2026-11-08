class_name Hud
extends CanvasLayer

var info := Label.new()
var speed := Label.new()
var help := Label.new()
var board := Label.new()
var banner := Label.new()
var tyre := Label.new()
var _lights: Array[ColorRect] = []
var _light_box := HBoxContainer.new()


func _ready() -> void:
	info.position = Vector2(20, 16)
	info.add_theme_font_size_override("font_size", 22)
	add_child(info)

	board.anchor_left = 1.0
	board.anchor_right = 1.0
	board.offset_left = -260
	board.offset_right = -20
	board.offset_top = 16
	board.add_theme_font_size_override("font_size", 18)
	add_child(board)

	speed.anchor_left = 1.0
	speed.anchor_right = 1.0
	speed.anchor_top = 1.0
	speed.anchor_bottom = 1.0
	speed.offset_left = -300
	speed.offset_right = -20
	speed.offset_top = -120
	speed.offset_bottom = -20
	speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	speed.add_theme_font_size_override("font_size", 44)
	add_child(speed)

	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.offset_left = 20
	help.offset_top = -40
	help.offset_bottom = -10
	help.add_theme_font_size_override("font_size", 16)
	help.text = "W/S A/D drive   C camera   E weather   P pit   1-4 / T tyre   R reset   Enter restart   Esc quit"
	add_child(help)

	tyre.anchor_top = 1.0
	tyre.anchor_bottom = 1.0
	tyre.offset_left = 20
	tyre.offset_top = -130
	tyre.offset_bottom = -50
	tyre.add_theme_font_size_override("font_size", 20)
	add_child(tyre)

	banner.anchor_left = 0.5
	banner.anchor_right = 0.5
	banner.anchor_top = 0.5
	banner.anchor_bottom = 0.5
	banner.offset_left = -300
	banner.offset_right = 300
	banner.offset_top = -180
	banner.offset_bottom = 180
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 26)
	add_child(banner)

	_light_box.anchor_left = 0.5
	_light_box.anchor_right = 0.5
	_light_box.offset_left = -136
	_light_box.offset_right = 136
	_light_box.offset_top = 24
	_light_box.add_theme_constant_override("separation", 8)
	add_child(_light_box)
	for i in 5:
		var r := ColorRect.new()
		r.custom_minimum_size = Vector2(48, 48)
		r.color = Color(0.15, 0.15, 0.15)
		_light_box.add_child(r)
		_lights.append(r)
	_light_box.visible = false


## Show `lit` red start lights; pass -1 to hide the gantry entirely.
func set_lights(lit: int) -> void:
	_light_box.visible = lit >= 0
	for i in _lights.size():
		_lights[i].color = Color(0.95, 0.05, 0.05) if i < lit else Color(0.15, 0.15, 0.15)


func fmt_time(t: float) -> String:
	if t < 0.0:
		return "--:--.---"
	return "%d:%06.3f" % [int(t / 60.0), fmod(t, 60.0)]
