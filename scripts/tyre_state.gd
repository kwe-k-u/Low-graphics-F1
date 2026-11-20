class_name TyreState
extends RefCounted
## One set of tyres: compound, wear (0 = new, 1 = destroyed) and temperature (0..1).

enum Compound { SOFT, MEDIUM, HARD, WET }

# grip: multiplier when fresh and in the window. life: seconds of full-load driving to reach 100% wear.
const DATA := {
	Compound.SOFT:   {"name": "Soft",   "letter": "S", "color": Color(0.95, 0.15, 0.15), "grip": 1.06, "life": 105.0,  "heat": 0.05},
	Compound.MEDIUM: {"name": "Medium", "letter": "M", "color": Color(0.98, 0.85, 0.1),  "grip": 1.00, "life": 165.0, "heat": 0.0},
	Compound.HARD:   {"name": "Hard",   "letter": "H", "color": Color(0.92, 0.92, 0.92), "grip": 0.95, "life": 255.0, "heat": -0.05},
	Compound.WET:    {"name": "Wet",    "letter": "W", "color": Color(0.2, 0.5, 1.0),    "grip": 0.82, "life": 165.0, "heat": 0.0},
}

var compound: int
var wear := 0.0
var wear_scale := 1.0           # long races wear tyres more slowly per lap so strategies stay sensible
var temp := 0.5                 # 0..1, the average of the two axles (what the grip uses)
var temp_f := 0.5               # front axle: heats under braking and turn-in
var temp_r := 0.5               # rear axle: heats under traction


func _init(c: int = Compound.MEDIUM, start_temp := 0.5) -> void:
	compound = c
	temp = start_temp
	temp_f = start_temp
	temp_r = start_temp


## 0..1 temperature to degrees C on the display (the working window 0.5..0.85 is about 85..112 C).
static func celsius(t: float) -> int:
	return int(round(46.0 + t * 77.0))


func is_wet_tyre() -> bool:
	return compound == Compound.WET


static func compound_name(c: int) -> String:
	return DATA[c]["name"]


static func compound_letter(c: int) -> String:
	return DATA[c]["letter"]


static func compound_color(c: int) -> Color:
	return DATA[c]["color"]


## `load` ~0.2 (coasting) .. 1.6 (flat out through a corner).
## `front_share` 0..1: how much of the work the front axle does (braking and steering push it up, traction down).
func update(delta: float, load: float, wetness: float, front_share := 0.5) -> void:
	var d: Dictionary = DATA[compound]
	var wrong := is_wet_tyre() and wetness < 0.3        # wet tyres on a dry track
	var target := clampf(0.2 + 0.45 * load + float(d["heat"]) + (0.3 if wrong else 0.0), 0.0, 1.0)
	var k := minf(delta / 8.0, 1.0)
	temp_f += (clampf(target + (front_share - 0.5) * 0.35, 0.0, 1.0) - temp_f) * k
	temp_r += (clampf(target - (front_share - 0.5) * 0.35, 0.0, 1.0) - temp_r) * k
	temp = (temp_f + temp_r) * 0.5

	var rate := load / float(d["life"]) * wear_scale
	if wrong:
		rate *= 3.0
	if temp > 0.85:
		rate *= 1.0 + (temp - 0.85) * 4.0               # overheating chews the rubber
	wear = minf(wear + rate * delta, 1.0)


## Total grip multiplier for the current conditions. `weather_grip` is what slicks get on this surface.
func grip_multiplier(wetness: float, weather_grip: float) -> float:
	var d: Dictionary = DATA[compound]
	var wear_f := 1.0 - 0.15 * wear - 0.4 * pow(maxf(wear - 0.7, 0.0) / 0.3, 2.0)
	var cold := clampf((0.5 - temp) / 0.5, 0.0, 1.0) * 0.2
	var hot := clampf((temp - 0.85) / 0.15, 0.0, 1.0) * 0.15
	var surface := weather_grip
	if is_wet_tyre():
		surface = lerpf(1.0, 0.98, wetness)
	return float(d["grip"]) * wear_f * (1.0 - cold - hot) * surface


func temp_label() -> String:
	if temp < 0.5:
		return "cold"
	if temp > 0.85:
		return "hot"
	return "ok"
