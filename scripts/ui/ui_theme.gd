class_name UiTheme
extends RefCounted
## One shared look for all menu screens (main menu, career hub, pause menu). Built in code, no asset files.

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 18

	# Buttons: dark card, red outline on focus/hover, bright when pressed.
	t.set_stylebox("normal", "Button", UiStyle.box(Color(0.10, 0.11, 0.15, 0.96), 8, Color(0.28, 0.30, 0.38), 1))
	t.set_stylebox("hover", "Button", UiStyle.box(Color(0.16, 0.12, 0.15, 0.98), 8, UiStyle.ACCENT, 2))
	t.set_stylebox("focus", "Button", UiStyle.box(Color(0.20, 0.08, 0.10, 0.98), 8, UiStyle.ACCENT, 2))
	t.set_stylebox("pressed", "Button", UiStyle.box(UiStyle.ACCENT, 8, Color.WHITE, 2))
	t.set_stylebox("disabled", "Button", UiStyle.box(Color(0.07, 0.08, 0.10, 0.9), 8, Color(0.18, 0.19, 0.24), 1))
	t.set_color("font_color", "Button", UiStyle.TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.42, 0.48))
	for sb in ["normal", "hover", "focus", "pressed", "disabled"]:
		t.get_stylebox(sb, "Button").set_content_margin_all(10)

	t.set_color("font_color", "Label", UiStyle.TEXT)
	t.set_stylebox("panel", "PanelContainer", UiStyle.box(Color(0.05, 0.06, 0.09, 0.94), 12, Color(0.22, 0.24, 0.30), 1))
	t.get_stylebox("panel", "PanelContainer").set_content_margin_all(14)

	t.set_stylebox("normal", "LineEdit", UiStyle.box(Color(0.08, 0.09, 0.12), 6, Color(0.3, 0.32, 0.4), 1))
	t.set_stylebox("focus", "LineEdit", UiStyle.box(Color(0.10, 0.10, 0.14), 6, UiStyle.ACCENT, 2))
	t.get_stylebox("normal", "LineEdit").set_content_margin_all(8)
	t.get_stylebox("focus", "LineEdit").set_content_margin_all(8)

	# Sliders and option buttons.
	for sb_name in ["slider", "grabber_area", "grabber_area_highlight"]:
		var col := Color(0.27, 0.29, 0.37) if sb_name == "slider" else (UiStyle.ACCENT if sb_name == "grabber_area" else Color(1.0, 0.35, 0.3))
		var sb := UiStyle.box(col, 4)
		var own: StyleBoxFlat = sb.duplicate()
		own.content_margin_top = 5
		own.content_margin_bottom = 5
		t.set_stylebox(sb_name, "HSlider", own)
	for sb in ["normal", "hover", "pressed", "focus"]:
		t.set_stylebox(sb, "OptionButton", t.get_stylebox("normal" if sb != "focus" else "focus", "Button"))
	t.set_color("font_color", "OptionButton", UiStyle.TEXT)
	t.set_stylebox("separator", "HSeparator", UiStyle.box(Color(0.22, 0.24, 0.30), 0))
	_theme = t
	return t


## Small coloured bar (rating, reputation...) for use in cards.
static func make_bar(value: float, color: Color, width := 160.0) -> Control:
	var c := _Bar.new()
	c.value = clampf(value, 0.0, 1.0)
	c.color = color
	c.custom_minimum_size = Vector2(width, 12)
	return c


class _Bar extends Control:
	var value := 0.5
	var color := Color.WHITE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.15, 0.16, 0.2))
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * value, size.y)), color)
