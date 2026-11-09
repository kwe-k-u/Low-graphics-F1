class_name CarSetup
extends RefCounted
## The player's adjustable car set-up and driving assists. Every entry is a number with a range; `Car.apply_setup`
## turns them into physical changes. Saved to user://setup.cfg.
##
## Tuning advice shown in the menu is deliberately practical: what you feel, not just what changes.

const SAVE_PATH := "user://setup.cfg"

const PARAMS: Array[Dictionary] = [
	{"key": "brake_bias", "label": "Brake bias (front)", "min": 50.0, "max": 80.0, "step": 0.5, "def": 72.0, "fmt": "%.1f %%", "group": "BRAKES",
		"help": "More front: stable under braking, but the front tyres lock sooner and the car understeers into slow corners. More rear: it turns in better on the brakes, but the rear can snap loose. Live keys: [ and ]."},
	{"key": "brake_power", "label": "Brake pressure", "min": 70.0, "max": 110.0, "step": 1.0, "def": 100.0, "fmt": "%d %%", "group": "BRAKES",
		"help": "Maximum brake force. Lower it in the wet or if you keep locking up; ABS already protects you from the worst of it."},
	{"key": "front_wing", "label": "Front wing", "min": 1.0, "max": 10.0, "step": 1.0, "def": 5.0, "fmt": "%d", "group": "AERODYNAMICS",
		"help": "More front wing: more front grip and turn-in (less understeer), at the cost of some drag. Balance it against the rear wing."},
	{"key": "rear_wing", "label": "Rear wing", "min": 1.0, "max": 10.0, "step": 1.0, "def": 5.0, "fmt": "%d", "group": "AERODYNAMICS",
		"help": "More rear wing: more downforce and rear stability in fast corners, but a lower top speed. Less: faster on the straights, twitchier in the bends."},
	{"key": "gearing", "label": "Gearing", "min": -5.0, "max": 5.0, "step": 1.0, "def": 0.0, "fmt": "%+d", "group": "DRIVETRAIN",
		"help": "Positive = shorter gears: quicker acceleration out of slow corners, lower top speed. Negative = longer gears: higher top speed."},
	{"key": "diff", "label": "Differential lock", "min": 0.0, "max": 100.0, "step": 5.0, "def": 50.0, "fmt": "%d %%", "group": "DRIVETRAIN",
		"help": "More lock puts more power down on corner exit but can push the car wide; less lets the inside wheel spin but helps it rotate."},
	{"key": "arb_front", "label": "Front anti-roll bar", "min": 1.0, "max": 10.0, "step": 1.0, "def": 5.0, "fmt": "%d", "group": "SUSPENSION",
		"help": "Stiffer front bar = more understeer, a sharper, more predictable car. Softer = more front grip in slow corners."},
	{"key": "arb_rear", "label": "Rear anti-roll bar", "min": 1.0, "max": 10.0, "step": 1.0, "def": 5.0, "fmt": "%d", "group": "SUSPENSION",
		"help": "Stiffer rear bar = more oversteer and rotation. Softer = a calmer, planted rear end."},
	{"key": "steer_sens", "label": "Steering sensitivity", "min": 60.0, "max": 140.0, "step": 5.0, "def": 100.0, "fmt": "%d %%", "group": "DRIVER",
		"help": "How much turn each key press or stick movement asks for. Lower it if the car feels twitchy, raise it if it feels lazy."},
	{"key": "assist_steer", "label": "Steering assist", "min": 0.0, "max": 2.0, "step": 1.0, "def": 2.0, "fmt": "", "group": "DRIVER",
		"names": ["Off (raw wheel)", "Normal (smoothing)", "Full (yaw control)"],
		"help": "Full: your input asks for a share of the grip and the car handles the rest - best on keyboard. Normal: smoothed input only. Off: raw wheel angle, for experts and wheels."},
	{"key": "tc", "label": "Traction control", "min": 0.0, "max": 1.0, "step": 1.0, "def": 1.0, "fmt": "", "group": "DRIVER",
		"names": ["Off", "On"], "help": "Cuts power when the rear wheels spin. Off is faster for skilled drivers, and much easier to spin."},
	{"key": "abs", "label": "ABS", "min": 0.0, "max": 1.0, "step": 1.0, "def": 1.0, "fmt": "", "group": "DRIVER",
		"names": ["Off", "On"], "help": "Stops the wheels locking under heavy braking."},
	{"key": "stability", "label": "Stability control", "min": 0.0, "max": 100.0, "step": 10.0, "def": 100.0, "fmt": "%d %%", "group": "DRIVER",
		"help": "Reduces the chance of spinning by fighting excess rotation. Lower = more freedom (and more spins)."},
]

var values := {}


func _init() -> void:
	reset()


func reset() -> void:
	for p in PARAMS:
		values[p["key"]] = p["def"]


func param(key: String) -> Dictionary:
	for p in PARAMS:
		if p["key"] == key:
			return p
	return {}


func get_value(key: String) -> float:
	return float(values.get(key, param(key).get("def", 0.0)))


func set_value(key: String, v: float) -> void:
	var p := param(key)
	if p.is_empty():
		return
	var snapped := snappedf(v, float(p["step"]))
	values[key] = clampf(snapped, float(p["min"]), float(p["max"]))


func adjust(key: String, steps: int) -> void:
	set_value(key, get_value(key) + steps * float(param(key)["step"]))


func format(key: String) -> String:
	var p := param(key)
	var v := get_value(key)
	if p.has("names"):
		return String(p["names"][int(v)])
	var f: String = p["fmt"]
	return f % (int(v) if f.contains("%d") else v)


## 0..1 position inside the parameter's range (for drawing the bar).
func fraction(key: String) -> float:
	var p := param(key)
	return (get_value(key) - float(p["min"])) / (float(p["max"]) - float(p["min"]))


func is_default(key: String) -> bool:
	return is_equal_approx(get_value(key), float(param(key)["def"]))


func save() -> void:
	var cf := ConfigFile.new()
	for k in values:
		cf.set_value("setup", k, values[k])
	cf.save(SAVE_PATH)


func load_saved() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return
	for p in PARAMS:
		if cf.has_section_key("setup", p["key"]):
			set_value(p["key"], float(cf.get_value("setup", p["key"])))
