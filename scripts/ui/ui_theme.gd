class_name UiTheme
extends RefCounted
## One shared look for all menu screens (main menu, career hub, pause menu). Built in code, no asset files.

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 18
	t.default_font = body_font()

	# Buttons: angular dark glass; a thick red edge slides in on hover/focus, solid red when pressed.
	t.set_stylebox("normal", "Button", _edge(Color(0.09, 0.10, 0.14, 0.88), Color(0.30, 0.32, 0.40), 3))
	t.set_stylebox("hover", "Button", _edge(Color(0.17, 0.10, 0.13, 0.96), UiStyle.ACCENT, 8))
	t.set_stylebox("focus", "Button", _edge(Color(0.21, 0.08, 0.11, 0.98), Color(1.0, 0.30, 0.28), 8))
	t.set_stylebox("pressed", "Button", _edge(UiStyle.ACCENT, Color.WHITE, 8))
	t.set_stylebox("disabled", "Button", _edge(Color(0.06, 0.07, 0.09, 0.8), Color(0.16, 0.17, 0.21), 3))
	t.set_color("font_color", "Button", UiStyle.TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.42, 0.48))
	t.set_constant("h_separation", "Button", 10)

	t.set_color("font_color", "Label", UiStyle.TEXT)
	var panel := UiStyle.box(Color(0.04, 0.05, 0.08, 0.80), 3, Color(0.26, 0.28, 0.36, 0.9), 1)
	var own_panel: StyleBoxFlat = panel.duplicate()
	own_panel.border_width_top = 2
	own_panel.border_color = Color(0.26, 0.28, 0.36, 0.9)
	own_panel.set_content_margin_all(16)
	t.set_stylebox("panel", "PanelContainer", own_panel)

	t.set_stylebox("normal", "LineEdit", UiStyle.box(Color(0.06, 0.07, 0.10, 0.9), 2, Color(0.3, 0.32, 0.4), 1))
	t.set_stylebox("focus", "LineEdit", UiStyle.box(Color(0.10, 0.08, 0.11), 2, UiStyle.ACCENT, 2))
	t.get_stylebox("normal", "LineEdit").set_content_margin_all(9)
	t.get_stylebox("focus", "LineEdit").set_content_margin_all(9)

	# Sliders and option buttons.
	for sb_name in ["slider", "grabber_area", "grabber_area_highlight"]:
		var col := Color(0.27, 0.29, 0.37) if sb_name == "slider" else (UiStyle.ACCENT if sb_name == "grabber_area" else Color(1.0, 0.35, 0.3))
		var sb := UiStyle.box(col, 4)
		var own: StyleBoxFlat = sb.duplicate()
		own.content_margin_top = 5
		own.content_margin_bottom = 5
		t.set_stylebox(sb_name, "HSlider", own)
	for sb in ["normal", "hover", "pressed", "focus"]:
		t.set_stylebox(sb, "OptionButton", t.get_stylebox(sb, "Button"))
	t.set_color("font_color", "OptionButton", UiStyle.TEXT)
	t.set_stylebox("separator", "HSeparator", UiStyle.box(Color(0.22, 0.24, 0.30), 0))
	_theme = t
	return t


static func _edge(bg: Color, edge: Color, edge_w: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.set_corner_radius_all(2)
	b.border_color = edge
	b.border_width_left = edge_w
	b.border_width_top = 1
	b.border_width_right = 1
	b.border_width_bottom = 1
	b.content_margin_left = 18 + edge_w
	b.content_margin_right = 14
	b.content_margin_top = 10
	b.content_margin_bottom = 10
	return b


## Body font: Bahnschrift (a DIN-style face that ships with Windows 10), falling back to Segoe UI or the built-in font.
static func body_font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Arial"])
	f.font_weight = 500
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f


## Display font for titles: heavy, slanted and slightly tracked, like current racing-game headers.
static func title_font() -> Font:
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Black", "Segoe UI", "Arial"])
	sys.font_weight = 700
	var v := FontVariation.new()
	v.base_font = sys
	v.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.22, 1), Vector2.ZERO)
	v.spacing_glyph = 2
	return v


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
