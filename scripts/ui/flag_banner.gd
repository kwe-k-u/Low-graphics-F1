class_name FlagBanner
extends Control
## Race-control banner under the start lights: yellow flag in or ahead of your sector, safety car with the speed to hold
## (red when you are too fast), and a green flag for a few seconds at the restart.

const W := 430.0
const H := 36.0

var race: RaceManager
var _green_until := 0.0
var _t := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func connect_race(r: RaceManager) -> void:
	race = r
	r.flag_changed.connect(func(kind: String, _text: String) -> void:
		if kind == "GREEN":
			_green_until = Time.get_ticks_msec() / 1000.0 + 4.0)


func _process(delta: float) -> void:
	_t += delta
	if UiStyle.due(self, 30.0):
		queue_redraw()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.flag_banner", __t)


func _draw_body() -> void:
	if race == null or not race.is_racing() or race.player.finished:
		return
	var p := race.player
	var text := ""
	var col := UiStyle.YELLOW
	var now := Time.get_ticks_msec() / 1000.0
	if race.sc_state == 1:
		var limit := RaceManager.SC_SPEED * 3.6
		text = "SAFETY CAR   -   hold %d km/h" % int(limit)
		col = Color(1.0, 0.62, 0.1)
		if p.sc_over > 0.2 or p.car.speed_kmh() > limit * RaceManager.SC_LIMIT:
			text = "SAFETY CAR   -   TOO FAST, SLOW DOWN"
			col = UiStyle.RED
	elif race.sc_state == 2:
		text = "SAFETY CAR IN THIS LAP"
		col = Color(1.0, 0.62, 0.1)
	else:
		var yf := race.yellow_ahead(p.last_idx)
		if not yf.is_empty():
			text = "YELLOW FLAG   -   no overtaking" if bool(yf["inside"]) else "YELLOW FLAG AHEAD"
			col = UiStyle.YELLOW
		elif now < _green_until:
			text = "GREEN FLAG"
			col = UiStyle.GREEN
	if text == "":
		return
	var pulse := 0.8 + 0.2 * sin(_t * 8.0) if col != UiStyle.GREEN else 1.0
	UiStyle.panel(self, Rect2(0, 0, W, H), Color(col.r * 0.28, col.g * 0.28, col.b * 0.28, 0.94), 6, Color(col.r, col.g, col.b, pulse), 2)
	draw_rect(Rect2(10, 10, 16, 16), Color(col.r, col.g, col.b, pulse))                 # the flag
	UiStyle.text(self, text, Vector2(W * 0.5 + 10, 24), 16, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
