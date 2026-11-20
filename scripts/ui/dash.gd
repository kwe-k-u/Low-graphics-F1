class_name Dash
extends Control
## Bottom-centre driver display: rev lights, gear, speed, pedals, lap times and warnings.

const W := 560.0
const H := 206.0

var race: RaceManager
var track: Track
var line: RacingLine
var ghost: GhostLap

var _blink := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_blink += delta
	if UiStyle.due(self, 60.0):
		queue_redraw()


func _draw() -> void:
	var __t := Perf.t()
	_draw_body()
	Perf.add("draw.dash", __t)


func _draw_body() -> void:
	if race == null:
		return
	var p := race.player
	var car := p.car
	UiStyle.panel(self, Rect2(0, 26, W, H - 26), UiStyle.BG, 12)

	# --- rev lights: 5 green, 5 red, 5 blue, flashing blue at the limiter.
	var frac := clampf((car.rpm - 8500.0) / (14400.0 - 8500.0), 0.0, 1.0)
	var lit := int(round(frac * 15.0))
	var flash := car.rpm > 14600.0 and int(_blink * 12.0) % 2 == 0
	for i in 15:
		var base := UiStyle.GREEN if i < 5 else (UiStyle.RED if i < 10 else UiStyle.BLUE)
		var on := (i < lit) and not (car.rpm > 14600.0 and not flash)
		var c := base if on else Color(0.14, 0.15, 0.18)
		draw_circle(Vector2(85.0 + i * 26.0, 40.0), 8.0, c)

	# --- warnings strip above the panel
	var warn := ""
	var warn_col := UiStyle.YELLOW
	match p.pit_state:
		RaceEntry.Pit.APPROACH:
			warn = "PIT ENTRY  -  LIMITER"
		RaceEntry.Pit.IN_LANE, RaceEntry.Pit.EXITING:
			warn = "PIT LANE  80 KM/H"
		RaceEntry.Pit.SERVICE:
			warn = "PIT STOP  %.1f" % maxf(p.pit_timer, 0.0)
		_:
			if p.surface >= Track.Surface.GRASS and race.is_racing():
				warn = ["", "", "OFF TRACK  -  GRASS", "GRAVEL TRAP  -  LOW GRIP", "SAND TRAP  -  STUCK"][p.surface]
				warn_col = UiStyle.RED
			elif not (track.lateral_distance(car.global_position, p.last_idx) < Track.WIDTH * 0.5 + 0.5) and race.is_racing():
				warn = "TRACK LIMITS"
				warn_col = UiStyle.YELLOW
			elif p.pit_request:
				warn = "BOX BOX  -  %s" % TyreState.compound_name(p.next_compound).to_upper()
				warn_col = UiStyle.PURPLE
			elif car.slip > 1.6 and car.speed_kmh() > 40.0:
				warn = "SLIDING"
				warn_col = UiStyle.RED
			elif p.tow > 0.05:
				warn = "SLIPSTREAM  -%d%% DRAG" % int(p.tow * 32.0)
				warn_col = Color(0.5, 0.9, 1.0)
	if warn != "":
		var w := UiStyle.text_size(warn, 15).x + 28.0
		UiStyle.panel(self, Rect2((W - w) * 0.5, 0, w, 22), Color(warn_col.r * 0.3, warn_col.g * 0.3, warn_col.b * 0.3, 0.92), 5, warn_col, 1)
		UiStyle.text(self, warn, Vector2(W * 0.5, 17), 15, warn_col, HORIZONTAL_ALIGNMENT_CENTER, w)

	# --- time penalties and the ghost lap (pills above the panel, left and right)
	if p.penalty > 0.0:
		var ptxt := "PENALTY +%ds" % int(round(p.penalty))
		var pw := UiStyle.text_size(ptxt, 14).x + 22.0
		UiStyle.panel(self, Rect2(W - pw - 10.0, 0, pw, 22), Color(0.4, 0.05, 0.05, 0.92), 5, UiStyle.RED, 1)
		UiStyle.text(self, ptxt, Vector2(W - 10.0 - pw * 0.5, 17), 14, UiStyle.RED, HORIZONTAL_ALIGNMENT_CENTER)
	if ghost != null and ghost.has_lap():
		var d := ghost.delta()
		var gtxt := "GHOST %+.2f" % d
		var gcol := UiStyle.GREEN if d <= 0.0 else UiStyle.RED
		var gw := UiStyle.text_size(gtxt, 14).x + 22.0
		UiStyle.panel(self, Rect2(10.0, 0, gw, 22), Color(0.04, 0.12, 0.16, 0.92), 5, gcol, 1)
		UiStyle.text(self, gtxt, Vector2(10.0 + gw * 0.5, 17), 14, gcol, HORIZONTAL_ALIGNMENT_CENTER)

	# --- overtaking aid (top right of the panel): DRS state, or push-to-pass uses
	var aid := ""
	var aid_col := UiStyle.DIM
	if race.overtake_mode == "drs":
		aid = "DRS OPEN" if p.drs_open else ("DRS ARMED" if p.drs_zone >= 0 else "DRS")
		aid_col = UiStyle.GREEN if p.drs_open else (UiStyle.YELLOW if p.drs_zone >= 0 else UiStyle.DIM)
		if not race.overtake_allowed():
			aid = "DRS OFF"
	elif race.overtake_mode == "p2p":
		aid = ("BOOST %.1f" % p.p2p_t) if p.p2p_t > 0.0 else "P2P x%d  [SPACE]" % p.p2p_left
		aid_col = UiStyle.PURPLE if p.p2p_t > 0.0 else (UiStyle.TEXT if race.p2p_ready(p) else UiStyle.DIM)
	if aid != "":
		UiStyle.panel(self, Rect2(W - 132, 50, 118, 18), Color(aid_col.r * 0.25, aid_col.g * 0.25, aid_col.b * 0.25, 0.9), 4, aid_col, 1)
		UiStyle.text(self, aid, Vector2(W - 73, 64), 12, aid_col, HORIZONTAL_ALIGNMENT_CENTER, 118)

	# --- next corner strip (bottom of the panel)
	var nc := track.next_corner(p.last_idx)
	if not nc.is_empty():
		var c: Dictionary = nc["corner"]
		var rad: float = c["radius"]
		var scol := LocalMap.severity_color(rad)
		var side := "RIGHT" if int(c["dir"]) > 0 else "LEFT"
		var head := "IN TURN %d  %s" % [c["number"], side] if bool(nc["inside"]) else "NEXT  TURN %d  %s" % [c["number"], side]
		var adv := int(round(line.speeds[int(c["apex"])] * 3.6 / 5.0) * 5.0) if line != null else 0
		draw_line(Vector2(14, H - 32), Vector2(W - 14, H - 32), Color(1, 1, 1, 0.08), 1.0)
		UiStyle.text(self, head, Vector2(18, H - 11), 15, scol)
		UiStyle.text(self, "%s  R%d m  ~%d km/h" % [LocalMap.severity_name(rad), int(rad), adv], Vector2(W * 0.5 + 40, H - 11), 12, UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER)
		if not bool(nc["inside"]):
			UiStyle.text(self, "%d m" % int(round(float(nc["distance"]) / 10.0) * 10.0), Vector2(W - 18, H - 11), 16, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_RIGHT)

	# --- lap timing (left)
	var cur := race.race_time - p.lap_start if p.lap_count >= 0 else race.race_time
	UiStyle.text(self, "LAP TIME", Vector2(18, 74), 11, UiStyle.DIM)
	UiStyle.text(self, UiStyle.fmt_time(cur), Vector2(18, 98), 25)
	var best_all := _best_overall()
	var last_col := UiStyle.TEXT
	if p.last_lap > 0.0 and absf(p.last_lap - best_all) < 0.001:
		last_col = UiStyle.PURPLE
	elif p.last_lap > 0.0 and absf(p.last_lap - p.best_lap) < 0.001:
		last_col = UiStyle.GREEN
	UiStyle.text(self, "LAST", Vector2(18, 124), 11, UiStyle.DIM)
	UiStyle.text(self, UiStyle.fmt_time(p.last_lap), Vector2(60, 124), 16, last_col)
	UiStyle.text(self, "BEST", Vector2(18, 148), 11, UiStyle.DIM)
	UiStyle.text(self, UiStyle.fmt_time(p.best_lap), Vector2(60, 148), 16,
		UiStyle.PURPLE if (p.best_lap > 0.0 and absf(p.best_lap - best_all) < 0.001) else UiStyle.TEXT)

	# --- pedals
	_pedal(Rect2(184, 64, 10, 84), car.brake_in, UiStyle.RED)
	_pedal(Rect2(200, 64, 10, 84), car.throttle_in, UiStyle.GREEN)

	# --- gear (centre)
	UiStyle.text(self, car.gear_text(), Vector2(W * 0.5 + 6, 134), 84, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 80)
	UiStyle.text(self, "GEAR", Vector2(W * 0.5 + 6, 150), 11, UiStyle.DIM, HORIZONTAL_ALIGNMENT_CENTER, 80)

	# --- speed (right)
	UiStyle.text(self, "%d" % int(car.speed_kmh()), Vector2(W - 30, 112), 58, UiStyle.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 150)
	UiStyle.text(self, "KM/H", Vector2(W - 30, 134), 13, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 150)
	UiStyle.text(self, "%d rpm" % (int(car.rpm / 100.0) * 100), Vector2(W - 30, 152), 12, UiStyle.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 150)


func _pedal(r: Rect2, v: float, c: Color) -> void:
	draw_rect(r, Color(0.14, 0.15, 0.18))
	var h := r.size.y * clampf(v, 0.0, 1.0)
	draw_rect(Rect2(r.position.x, r.end.y - h, r.size.x, h), c)


func _best_overall() -> float:
	var b := -1.0
	for e in race.entries:
		if e.best_lap > 0.0 and (b < 0.0 or e.best_lap < b):
			b = e.best_lap
	return b
