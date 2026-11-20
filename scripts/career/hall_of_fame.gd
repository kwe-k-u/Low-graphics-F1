class_name HallOfFame
extends RefCounted
## Retired careers, kept across games in user://hall_of_fame.json (newest first).

const PATH := "user://hall_of_fame.json"


static func entries() -> Array:
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return []
	var d: Variant = JSON.parse_string(f.get_as_text())
	return d if d is Array else []


static func add(entry: Dictionary) -> void:
	var list := entries()
	list.insert(0, entry)
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(list))


## A career's summary line for the hall: {name, retired_age, seasons, races, wins, podiums, titles, best, fans, achievements, date}
static func from_career(c: Career) -> Dictionary:
	var t := c.totals()
	var titles := 0
	var best := "F3"
	for h in c.history:
		if int(h["pos"]) == 1:
			titles += 1
		if String(h["series"]) == "F1" or (String(h["series"]) == "F2" and best == "F3"):
			best = String(h["series"])
	return {"name": c.driver_name, "retired_age": c.age(), "seasons": c.history.size(), "races": int(t["races"]), "wins": int(t["wins"]),
		"podiums": int(t["podiums"]), "titles": titles, "best": best, "fans": c.fans, "achievements": c.achievements.size(),
		"date": Time.get_date_string_from_system()}
