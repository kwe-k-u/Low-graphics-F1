class_name TpPanel
extends Control
## Team Principal pit wall: both of your cars at a glance - position, tyres and wear, pace instruction, pit status -
## with the selected car highlighted and the controls listed underneath.

const W := 330.0
const H := 262.0

var race: RaceManager
var engineer: RaceEngineer


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if race == null:
		return
	UiStyle.panel(self, Rect2(0, 0, W, H), UiStyle.BG, 10, UiStyle.BLUE, 1)
	UiStyle.text(self, "PIT WALL", Vector2(14, 24), 15, UiStyle.BLUE)
	var y := 38.0
	for e in race.entries:
		if not e.tp_team:
			continue
		var sel := e == race.player
		UiStyle.panel(self, Rect2(8, y, W - 16, 78), UiStyle.BG_PLAYER if sel else UiStyle.BG_ROW, 6)
		draw_rect(Rect2(8, y + 4, 4, 70), e.car.body_color)
		UiStyle.text(self, "P%d  %s" % [e.position, String(e.name).to_upper()], Vector2(20, y + 22), 16)
		var pace_i := 1
		if e.ai != null:
			pace_i = 0 if e.ai.pace < 0.98 else (2 if e.ai.pace > 1.02 else 1)
		UiStyle.text(self, TpMode.PACE_NAMES[pace_i], Vector2(W - 18, y + 22), 13, [UiStyle.BLUE, UiStyle.TEXT, UiStyle.RED][pace_i], HORIZONTAL_ALIGNMENT_RIGHT)
		var t := e.tyres
		draw_circle(Vector2(30, y + 50), 11, TyreState.compound_color(t.compound))
		UiStyle.text(self, TyreState.compound_letter(t.compound), Vector2(30, y + 55), 13, Color.BLACK, HORIZONTAL_ALIGNMENT_CENTER)
		draw_rect(Rect2(52, y + 44, 110, 10), Color(0.12, 0.13, 0.17))
		draw_rect(Rect2(52, y + 44, 110.0 * (1.0 - t.wear), 10), UiStyle.wear_color(t.wear))
		UiStyle.text(self, "%d%% worn" % int(t.wear * 100.0), Vector2(170, y + 54), 12, UiStyle.DIM)
		var status := "on track"
		var col := UiStyle.DIM
		match e.pit_state:
			RaceEntry.Pit.APPROACH: status = "PITTING"; col = UiStyle.YELLOW
			RaceEntry.Pit.IN_LANE: status = "IN PIT LANE"; col = UiStyle.YELLOW
			RaceEntry.Pit.SERVICE: status = "STOP %.1f" % maxf(e.pit_timer, 0.0); col = UiStyle.GREEN
			RaceEntry.Pit.EXITING: status = "LEAVING PIT"; col = UiStyle.YELLOW
			_:
				if e.pit_request:
					status = "BOX CALLED - %s" % TyreState.compound_letter(e.next_compound); col = UiStyle.PURPLE
		if e.retired:
			status = "OUT: %s" % String(e.failure).to_upper()
			col = UiStyle.RED
		UiStyle.text(self, status, Vector2(W - 18, y + 54), 12, col, HORIZONTAL_ALIGNMENT_RIGHT)
		var health := ""
		if e.damage > 0.01:
			health = "DAMAGE %d%%" % int(e.damage * 100.0)
		if e.failure == "gearbox" and not e.retired:
			health = ("GEARBOX  " + health).strip_edges()
		if health != "":
			UiStyle.text(self, health, Vector2(W - 18, y + 72), 11, UiStyle.RED, HORIZONTAL_ALIGNMENT_RIGHT)
		UiStyle.text(self, "stops %d   best %s" % [e.pit_stops, UiStyle.fmt_time(e.best_lap)], Vector2(20, y + 72), 11, UiStyle.DIM)
		y += 84.0
	var sel := race.player
	var orders := "ORDERS: free race"
	var ocol := UiStyle.DIM
	if sel.hold_order:
		orders = "ORDERS: HOLD POSITION"
		ocol = UiStyle.YELLOW
	for e in race.entries:
		if e.tp_team and e.let_by != null:
			orders = "ORDERS: %s LETS %s THROUGH" % [String(e.name).get_slice(" ", 0).to_upper(), String(e.let_by.name).get_slice(" ", 0).to_upper()]
			ocol = UiStyle.YELLOW
	UiStyle.text(self, orders, Vector2(14, H - 26), 12, ocol)
	UiStyle.text(self, "[X] car  [P] box  [T] tyres  [Up] push  [Down] save", Vector2(14, H - 12), 10, UiStyle.DIM)
	UiStyle.text(self, "[O] hold  [K] swap  [I] free", Vector2(W - 14, H - 26), 10, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT)
