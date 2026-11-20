class_name PitAlert
extends Control
## Big, hard-to-miss pit notifications under the radio: "BOX THIS LAP" with a distance bar to the pit entry,
## the limiter warning on approach, the in-lane speed, and the stop countdown.

const W := 460.0
const H := 96.0

var race: RaceManager
var track: Track
var engineer: RaceEngineer

var _t := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_t += delta
	if UiStyle.due(self, 30.0):
		queue_redraw()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.pit_alert", __t)


func _draw_body() -> void:
	if race == null or not race.is_racing():
		return
	var p := race.player
	if p.finished:
		return
	var n := track.samples.size()
	var dist := float((track.pit_entry_index() - p.last_idx + n) % n) * Track.STEP
	var blink := int(_t * 4.0) % 2 == 0
	var title := ""
	var sub := ""
	var col := UiStyle.PURPLE
	var bar := -1.0
	var kmh := p.car.speed_kmh()
	match p.pit_state:
		RaceEntry.Pit.NONE:
			if p.pit_request:
				title = "BOX THIS LAP"
				sub = "%s tyres   |   pit entry in %d m" % [TyreState.compound_name(p.next_compound), int(dist)]
				bar = clampf(1.0 - dist / 900.0, 0.0, 1.0)
			elif engineer != null and int(engineer.plan.get("pit_lap", -1)) == clampi(p.lap_count + 1, 1, race.laps):
				title = "PIT WINDOW OPEN"
				sub = "Press P to box - %s tyres" % TyreState.compound_name(p.next_compound)
				col = UiStyle.YELLOW
		RaceEntry.Pit.APPROACH:
			title = "PIT ENTRY  -  LIMITER"
			sub = "Slowing to 80 km/h   |   now %d km/h" % int(kmh)
			col = UiStyle.RED if kmh > 90.0 else UiStyle.YELLOW
			bar = clampf(1.0 - dist / 300.0, 0.0, 1.0)
		RaceEntry.Pit.IN_LANE, RaceEntry.Pit.EXITING:
			title = "PIT LANE  80 KM/H"
			sub = "%d km/h" % int(kmh)
			col = UiStyle.YELLOW if kmh < 84.0 else UiStyle.RED
			blink = true
		RaceEntry.Pit.SERVICE:
			title = "STOP  %.1f" % maxf(p.pit_timer, 0.0)
			sub = "Fitting %s tyres" % TyreState.compound_name(p.next_compound)
			col = UiStyle.GREEN
			blink = true
	if title == "":
		return
	var a := 0.95 if blink else 0.65
	UiStyle.panel(self, Rect2(0, 0, W, H), Color(col.r * 0.22, col.g * 0.22, col.b * 0.22, a), 10, col, 2)
	UiStyle.text(self, title, Vector2(W * 0.5, 40), 32, col, HORIZONTAL_ALIGNMENT_CENTER, W)
	UiStyle.text(self, sub, Vector2(W * 0.5, 66), 15, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER, W)
	if bar >= 0.0:
		draw_rect(Rect2(20, 78, W - 40, 7), Color(0.1, 0.1, 0.14))
		draw_rect(Rect2(20, 78, (W - 40) * bar, 7), col)
