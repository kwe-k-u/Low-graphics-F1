class_name Keybinds
extends RefCounted
## Keyboard bindings for the race: the defaults, the player's own choices (user://keys.cfg) and the input map built from
## them. Gamepad bindings are added on top and are not remapped.

const PATH := "user://keys.cfg"

## Actions the player can remap, in the order the settings screen lists them: [action, label].
const REMAPPABLE := [
	["throttle", "Throttle"], ["brake", "Brake"], ["steer_left", "Steer left"], ["steer_right", "Steer right"],
	["pit", "Request a pit stop"], ["tyre_next", "Next tyre set"], ["push_to_pass", "Push-to-pass"], ["apply_advice", "Accept the engineer's set-up call"],
	["bias_down", "Brake bias back"], ["bias_up", "Brake bias forward"], ["camera", "Change camera"], ["reset", "Reset to track"],
	["strategy", "Strategy card"], ["line", "Racing line"], ["order_accept", "Copy the principal's call"], ["order_refuse", "Refuse the principal's call"],
	["appeal", "Appeal a penalty"], ["debrief", "Debrief"], ["replay", "Replay (after the race)"], ["replay_next", "Next highlight"],
	["setup", "Car setup"], ["help", "Help"], ["mute", "Mute"],
]

const DEFAULTS := {
	"throttle": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
	"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
	"camera": [KEY_C], "weather": [KEY_E], "reset": [KEY_R], "restart": [KEY_ENTER, KEY_KP_ENTER],
	"pit": [KEY_P], "tyre_next": [KEY_T], "strategy": [KEY_G], "help": [KEY_H], "mute": [KEY_M],
	"quality": [KEY_F2], "line": [KEY_L], "setup": [KEY_TAB], "debrief": [KEY_V], "switch_car": [KEY_X],
	"order_hold": [KEY_O], "order_swap": [KEY_K], "order_free": [KEY_I], "order_protect": [KEY_J],
	"order_accept": [KEY_Y], "order_refuse": [KEY_U], "pace_auto": [KEY_Y], "line_inside": [KEY_Z], "line_outside": [KEY_B],
	"pace_up": [KEY_UP], "pace_down": [KEY_DOWN], "apply_advice": [KEY_N], "push_to_pass": [KEY_SPACE],
	"bias_down": [KEY_BRACKETLEFT], "bias_up": [KEY_BRACKETRIGHT], "replay": [KEY_F3], "replay_next": [KEY_F4], "replay_speed": [KEY_F6],
	"tyre_0": [KEY_1], "tyre_1": [KEY_2], "tyre_2": [KEY_3], "tyre_3": [KEY_4], "req_accept": [KEY_Q], "req_decline": [KEY_F], "appeal": [KEY_F],
}


## The player's binding for an action: its first key (custom if set, else the default).
static func key_for(action: String) -> int:
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK and cf.has_section_key("keys", action):
		return int(cf.get_value("keys", action))
	var d: Array = DEFAULTS.get(action, [])
	return int(d[0]) if not d.is_empty() else 0


static func key_name(action: String) -> String:
	var k := key_for(action)
	return OS.get_keycode_string(k) if k != 0 else "-"


static func set_key(action: String, keycode: int) -> void:
	var cf := ConfigFile.new()
	cf.load(PATH)
	cf.set_value("keys", action, keycode)
	cf.save(PATH)
	apply_all()


static func reset_all() -> void:
	var cf := ConfigFile.new()
	cf.save(PATH)
	apply_all()


## Actions that share the key with this one (a warning on the settings screen; some pairs are fine, e.g. per mode).
static func clashes(action: String) -> Array[String]:
	var out: Array[String] = []
	var k := key_for(action)
	for pair in REMAPPABLE:
		var other: String = pair[0]
		if other != action and key_for(other) == k:
			out.append(String(pair[1]))
	return out


## (Re)builds the keyboard part of the input map. A remapped action keeps only the player's key (plus its second
## default key when that one isn't used elsewhere, e.g. the arrow keys).
static func apply_all() -> void:
	var cf := ConfigFile.new()
	var has := cf.load(PATH) == OK
	for action: String in DEFAULTS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				InputMap.action_erase_event(action, ev)
		var keys: Array = (DEFAULTS[action] as Array).duplicate()
		if has and cf.has_section_key("keys", action):
			keys = [int(cf.get_value("keys", action))]
		for k: int in keys:
			var ev := InputEventKey.new()
			ev.physical_keycode = k as Key
			InputMap.action_add_event(action, ev)
