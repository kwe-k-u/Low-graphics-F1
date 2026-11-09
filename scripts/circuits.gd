class_name Circuits
extends RefCounted
## Circuit layouts. Each is a closed loop of control points (x, z in metres; x east, z south) that `Track` turns into a
## smooth spline. Rules every layout must obey (checked by tools/circuit_check.gd):
##  * point 0 is the start/finish line and the car heads toward point 1 along a straight - the last two points and the
##    first two points must be roughly in line, with ~110 m of straight either side for the grid and the pit lane
##    (the pit lane runs along the RIGHT-hand side of the start straight);
##  * no part of the track may come within ~30 m of another part (and nothing within 36 m to the right of the start straight);
##  * no corner tighter than ~28 m radius.
## `lap_factor` scales race length so every circuit gives a race of similar duration.

const LIST: Array[Dictionary] = [
	{"name": "Academy Ring", "blurb": "Compact and tight. The best place to learn.", "lap_factor": 1.0,
		"ground": Color(0.12, 0.35, 0.12), "daylight": 1.0, "props": [{"prop": "pine", "count": 90, "min": 24, "max": 90, "size": Vector2(0.8, 1.3), "colors": [Color(0.10, 0.32, 0.14), Color(0.12, 0.38, 0.16), Color(0.08, 0.26, 0.12)]}],
		"points": [
			Vector2(0, 0), Vector2(0, -120), Vector2(10, -220), Vector2(80, -290), Vector2(170, -300), Vector2(240, -250),
			Vector2(250, -170), Vector2(200, -120), Vector2(130, -100), Vector2(120, -40), Vector2(170, 10), Vector2(160, 80),
			Vector2(90, 110), Vector2(30, 80)]},
	{"name": "Harbour Grand Prix", "blurb": "A long dockside straight, a hairpin and a quick chicane.", "lap_factor": 0.71,
		"ground": Color(0.34, 0.37, 0.41), "daylight": 1.0, "props": [{"prop": "container", "count": 170, "min": 20, "max": 75, "size": Vector2(1.0, 1.15), "colors": [Color(0.75, 0.15, 0.12), Color(0.15, 0.35, 0.7), Color(0.9, 0.55, 0.1), Color(0.1, 0.5, 0.45), Color(0.55, 0.57, 0.6)]}, {"prop": "building", "count": 26, "min": 40, "max": 110, "size": Vector2(14, 24), "h": Vector2(0.4, 1.1), "colors": [Color(0.5, 0.52, 0.56), Color(0.62, 0.6, 0.55)]}],
		"points": [
			Vector2(0, 0), Vector2(0, -150), Vector2(0, -300), Vector2(35, -375), Vector2(115, -395), Vector2(175, -355),
			Vector2(190, -285), Vector2(170, -220), Vector2(195, -155), Vector2(245, -115), Vector2(255, -45), Vector2(210, 10),
			Vector2(190, 80), Vector2(220, 150), Vector2(210, 235), Vector2(135, 275), Vector2(55, 255), Vector2(12, 190)]},
	{"name": "Mountain Pass", "blurb": "Climbing esses and blind bends. Anti-clockwise.", "lap_factor": 0.54,
		"ground": Color(0.27, 0.32, 0.21), "daylight": 0.95, "props": [{"prop": "pine", "count": 260, "min": 18, "max": 95, "size": Vector2(1.0, 1.9), "colors": [Color(0.10, 0.32, 0.14), Color(0.12, 0.38, 0.16), Color(0.08, 0.26, 0.12)]}, {"prop": "rock", "count": 150, "min": 14, "max": 80, "size": Vector2(1.5, 4.5), "colors": [Color(0.45, 0.45, 0.47), Color(0.36, 0.36, 0.38), Color(0.52, 0.5, 0.46)]}],
		"points": [
			Vector2(0, 0), Vector2(0, -140), Vector2(0, -250), Vector2(-40, -320), Vector2(-115, -345), Vector2(-185, -320),
			Vector2(-205, -255), Vector2(-178, -205), Vector2(-212, -150), Vector2(-285, -135), Vector2(-340, -175),
			Vector2(-355, -245), Vector2(-325, -310), Vector2(-345, -375), Vector2(-415, -400), Vector2(-480, -370),
			Vector2(-500, -290), Vector2(-480, -200), Vector2(-430, -110), Vector2(-350, -30), Vector2(-260, 40),
			Vector2(-190, 100), Vector2(-110, 165), Vector2(-45, 180), Vector2(-10, 125)]},
	{"name": "Desert Speedway", "blurb": "Flat out for most of the lap. Brave and fast.", "lap_factor": 0.49,
		"ground": Color(0.78, 0.64, 0.40), "daylight": 1.0, "props": [{"prop": "rock", "count": 230, "min": 18, "max": 120, "size": Vector2(1.5, 5.5), "colors": [Color(0.62, 0.45, 0.28), Color(0.7, 0.52, 0.33), Color(0.5, 0.36, 0.24)]}, {"prop": "grandstand", "count": 5, "min": 26, "max": 40, "size": Vector2(1.0, 1.3), "colors": [Color(0.8, 0.8, 0.82), Color(0.85, 0.3, 0.2)]}],
		"points": [
			Vector2(0, 0), Vector2(0, -260), Vector2(0, -520), Vector2(55, -610), Vector2(150, -640), Vector2(260, -615),
			Vector2(330, -550), Vector2(345, -470), Vector2(300, -400), Vector2(225, -385), Vector2(185, -325),
			Vector2(215, -255), Vector2(300, -215), Vector2(375, -150), Vector2(385, -60), Vector2(335, 15), Vector2(250, 55),
			Vector2(185, 110), Vector2(130, 190), Vector2(65, 245), Vector2(-5, 240), Vector2(-30, 170)]},
	{"name": "Forest Park", "blurb": "Flowing esses between the trees.", "lap_factor": 0.73,
		"ground": Color(0.08, 0.26, 0.10), "daylight": 0.9, "props": [{"prop": "pine", "count": 440, "min": 14, "max": 85, "size": Vector2(0.9, 1.9), "colors": [Color(0.10, 0.32, 0.14), Color(0.12, 0.38, 0.16), Color(0.08, 0.26, 0.12)]}],
		"points": [
			Vector2(0, 0), Vector2(0, -170), Vector2(15, -270), Vector2(75, -325), Vector2(160, -330), Vector2(225, -290),
			Vector2(250, -225), Vector2(300, -195), Vector2(365, -190), Vector2(420, -160), Vector2(430, -90),
			Vector2(385, -40), Vector2(325, -10), Vector2(305, 50), Vector2(325, 110), Vector2(295, 175), Vector2(225, 215),
			Vector2(140, 210), Vector2(85, 170), Vector2(40, 120)]},
	{"name": "Night City Circuit", "blurb": "Tight street corners under the lights.", "lap_factor": 0.71,
		"ground": Color(0.10, 0.10, 0.12), "daylight": 0.28, "props": [{"prop": "building", "count": 230, "min": 20, "max": 80, "size": Vector2(14, 26), "colors": [Color(0.16, 0.18, 0.28), Color(0.2, 0.2, 0.24), Color(0.28, 0.2, 0.3), Color(0.14, 0.24, 0.3)]}],
		"points": [
			Vector2(0, 0), Vector2(0, -160), Vector2(0, -300), Vector2(-40, -370), Vector2(-120, -385), Vector2(-170, -335),
			Vector2(-150, -270), Vector2(-200, -225), Vector2(-275, -240), Vector2(-315, -180), Vector2(-260, -115),
			Vector2(-185, -80), Vector2(-195, 5), Vector2(-255, 45), Vector2(-250, 125), Vector2(-170, 165),
			Vector2(-95, 185), Vector2(-35, 170), Vector2(-8, 115)]},
]


## Race length: `base_laps` is the count for the 1.2 km Academy Ring; longer circuits get proportionally fewer laps
## (never fewer than 3, so pit strategy still matters).
static func laps_for(idx: int, base_laps: int) -> int:
	return maxi(3, int(round(base_laps * float(get_circuit(idx)["lap_factor"]))))


static func count() -> int:
	return LIST.size()


static func get_circuit(idx: int) -> Dictionary:
	return LIST[posmod(idx, LIST.size())]


static func points(idx: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	out.assign(get_circuit(idx)["points"])
	return out
