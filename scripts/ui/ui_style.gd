class_name UiStyle
extends RefCounted
## Shared look for the HUD: dark translucent panels, red accent, white text. Everything is drawn with
## cached StyleBoxFlats and plain 2D primitives (no textures or shaders) so it is cheap on weak GPUs.

const BG := Color(0.04, 0.05, 0.07, 0.82)
const BG_ROW := Color(0.09, 0.10, 0.13, 0.86)
const BG_PLAYER := Color(0.30, 0.06, 0.08, 0.92)
const ACCENT := Color(0.92, 0.12, 0.12)
const TEXT := Color(0.96, 0.96, 0.98)
const DIM := Color(0.62, 0.65, 0.72)
const GREEN := Color(0.20, 0.88, 0.42)
const PURPLE := Color(0.78, 0.38, 0.98)
const YELLOW := Color(1.0, 0.86, 0.12)
const BLUE := Color(0.25, 0.55, 1.0)
const RED := Color(1.0, 0.25, 0.22)

static var _boxes := {}


## Redraw throttle for HUD panels: true at most `hz` times a second per item (so a panel's _draw no longer runs
## every rendered frame at 144+ fps). Call from _process: `if UiStyle.due(self, 10): queue_redraw()`.
static func due(ci: Object, hz: float) -> bool:
	var now := Time.get_ticks_usec()
	var last: int = ci.get_meta("_ui_due", 0)
	if now - last < int(1000000.0 / hz):
		return false
	ci.set_meta("_ui_due", now)
	return true


static func box(color: Color, radius := 6, border := Color(0, 0, 0, 0), border_w := 0) -> StyleBoxFlat:
	var key := "%s|%d|%s|%d" % [color.to_html(true), radius, border.to_html(true), border_w]
	if not _boxes.has(key):
		var b := StyleBoxFlat.new()
		b.bg_color = color
		b.set_corner_radius_all(radius)
		b.border_color = border
		b.set_border_width_all(border_w)
		b.anti_aliasing = true
		_boxes[key] = b
	return _boxes[key]


static func panel(ci: CanvasItem, rect: Rect2, color := BG, radius := 6, border := Color(0, 0, 0, 0), border_w := 0) -> void:
	ci.draw_style_box(box(color, radius, border, border_w), rect)


## Text with its baseline at `pos`. For CENTER / RIGHT alignment `pos.x` is the anchor point (centre / right edge);
## `width` is accepted for call-site compatibility but ignored.
static func text(ci: CanvasItem, s: String, pos: Vector2, size: int, color := TEXT,
		align := HORIZONTAL_ALIGNMENT_LEFT, _width := -1.0) -> void:
	var x := pos.x
	if align != HORIZONTAL_ALIGNMENT_LEFT:
		var w := ThemeDB.fallback_font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
		x -= w * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else w
	ci.draw_string(ThemeDB.fallback_font, Vector2(x, pos.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


static func text_size(s: String, size: int) -> Vector2:
	return ThemeDB.fallback_font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size)


## Green (new) -> yellow -> red (worn).
static func wear_color(w: float) -> Color:
	if w < 0.5:
		return GREEN.lerp(YELLOW, w / 0.5)
	return YELLOW.lerp(RED, clampf((w - 0.5) / 0.4, 0.0, 1.0))


static func code_for(name: String) -> String:
	var parts := name.split(" ")
	return parts[parts.size() - 1].substr(0, 3).to_upper()


static func fmt_time(t: float) -> String:
	if t < 0.0:
		return "-:--.---"
	return "%d:%06.3f" % [int(t / 60.0), fmod(t, 60.0)]
