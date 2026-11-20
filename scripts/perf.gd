class_name Perf
## Section timers for `--bench`. Off by default: every call is one bool test, so the probes can stay in the code.

static var on := false
static var _us := {}       # key -> total microseconds
static var _n := {}        # key -> calls


static func t() -> int:
	return Time.get_ticks_usec() if on else 0


static func add(key: String, t0: int) -> void:
	if not on:
		return
	_us[key] = int(_us.get(key, 0)) + Time.get_ticks_usec() - t0
	_n[key] = int(_n.get(key, 0)) + 1


static func reset() -> void:
	_us.clear()
	_n.clear()


## Prints each section's average milliseconds per frame (frames = rendered frames over the window), biggest first.
static func report(frames: int, ticks: int) -> void:
	var keys := _us.keys()
	keys.sort_custom(func(a, b) -> bool: return int(_us[a]) > int(_us[b]))
	for k in keys:
		print("[perf] %-22s %6.2f ms/frame  %6.3f ms/tick  (%d calls)" % [k, int(_us[k]) / 1000.0 / maxi(frames, 1), int(_us[k]) / 1000.0 / maxi(ticks, 1), int(_n[k])])
