class_name Hud
extends CanvasLayer
## Race HUD container. Layout follows current motorsport-game conventions:
##   top-left   timing tower        top-centre  start lights + engineer radio
##   top-right  circuit overview    bottom-left tyre widget
##   bottom-mid dash (rev lights, gear, speed, laps)    bottom-right  local track map with numbered turns
## Every panel is a small `_draw` Control, so the whole HUD is a handful of 2D primitives per frame.

var root := Control.new()
var tower := TimingTower.new()
var overview := OverviewMap.new()
var local_map := LocalMap.new()
var dash := Dash.new()
var tyres := TyrePanel.new()
var radio := RadioPanel.new()
var card := StrategyCard.new()
var lights := StartLights.new()
var debrief := DebriefPanel.new()
var tp_panel := TpPanel.new()
var tp_graph := TpGraph.new()
var flags := FlagBanner.new()
var pit_alert := PitAlert.new()
var rear := RearRadar.new()
var results := ResultsPanel.new()
var help := HelpPanel.new()
var commentary := Commentary.new()
var toast_label := Label.new()

var _toast_until := 0.0


func setup(race: RaceManager, track: Track, weather: WeatherSystem, rig: CameraRig, engineer: RaceEngineer, line: RacingLine = null) -> void:
	layer = 10
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	tower.race = race
	tower.weather = weather
	overview.race = race
	overview.track = track
	overview.rig = rig
	local_map.race = race
	local_map.track = track
	local_map.weather = weather
	local_map.line = line
	dash.race = race
	dash.track = track
	dash.line = line
	local_map.engineer = engineer
	tyres.race = race
	tyres.engineer = engineer
	radio.engineer = engineer
	card.engineer = engineer
	lights.race = race
	results.race = race
	help.race = race

	pit_alert.race = race
	pit_alert.track = track
	pit_alert.engineer = engineer
	rear.race = race
	rear.rig = rig
	_place(pit_alert, 0.5, 0.0, -PitAlert.W * 0.5, 190, PitAlert.W, PitAlert.H)
	_place(rear, 0.5, 1.0, -RearRadar.W * 0.5, -(Dash.H + 10 + RearRadar.H + 6), RearRadar.W, RearRadar.H)
	_place(tower, 0.0, 0.0, 14, 14, TimingTower.W, 360)
	_place(overview, 1.0, 0.0, -(OverviewMap.W + 14), 14, OverviewMap.W, OverviewMap.H)
	_place(local_map, 1.0, 1.0, -(LocalMap.W + 14), -(LocalMap.HEAD_H + LocalMap.MAP_H + 14), LocalMap.W, LocalMap.HEAD_H + LocalMap.MAP_H)
	_place(dash, 0.5, 1.0, -Dash.W * 0.5, -(Dash.H + 10), Dash.W, Dash.H)
	_place(tyres, 0.0, 1.0, 14, -(TyrePanel.H + 14), TyrePanel.W, TyrePanel.H)
	_place(radio, 0.5, 0.0, -RadioPanel.W * 0.5, 118, RadioPanel.W, RadioPanel.H)
	_place(card, 0.0, 0.0, 14, 300, StrategyCard.CARD_W, 240)
	_place(lights, 0.5, 0.0, -StartLights.W * 0.5, 14, StartLights.W, StartLights.H)
	flags.connect_race(race)
	_place(flags, 0.5, 0.0, -FlagBanner.W * 0.5, 54, FlagBanner.W, FlagBanner.H)
	_place(results, 0.5, 0.5, -ResultsPanel.W * 0.5, -230, ResultsPanel.W, 420)
	_place(help, 0.5, 0.5, -HelpPanel.W * 0.5, -HelpPanel.H * 0.5, HelpPanel.W, HelpPanel.H)
	commentary.connect_race(race)
	_place(commentary, 0.0, 0.0, 14, 384, Commentary.W, Commentary.H)
	debrief.race = race
	tp_panel.race = race
	tp_panel.engineer = engineer
	tp_panel.weather = weather
	tp_panel.visible = false
	_place(tp_panel, 1.0, 0.0, -(TpPanel.W + 14), 14 + OverviewMap.H + 6, TpPanel.W, TpPanel.H)
	tp_graph.race = race
	_place(tp_graph, 0.0, 0.0, 330, 60, TpGraph.W, TpGraph.H)
	tp_graph.mouse_filter = Control.MOUSE_FILTER_STOP
	_place(debrief, 0.5, 0.5, -DebriefPanel.W * 0.5, -DebriefPanel.H * 0.5, DebriefPanel.W, DebriefPanel.H)

	toast_label.add_theme_font_size_override("font_size", 18)
	toast_label.add_theme_color_override("font_color", UiStyle.YELLOW)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(toast_label, 0.5, 0.0, -250, 84, 500, 28)
	toast_label.visible = false


func _place(c: Control, ax: float, ay: float, ox: float, oy: float, w: float, h: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = ox
	c.offset_top = oy
	c.offset_right = ox + w
	c.offset_bottom = oy + h
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)


func toast(text: String, seconds := 2.5) -> void:
	toast_label.text = text
	toast_label.visible = true
	_toast_until = Time.get_ticks_msec() / 1000.0 + seconds


func _process(_delta: float) -> void:
	if toast_label.visible and Time.get_ticks_msec() / 1000.0 > _toast_until:
		toast_label.visible = false


func toggle_help() -> void:
	help.forced = not help.forced


static func fmt_time(t: float) -> String:
	return UiStyle.fmt_time(t)
