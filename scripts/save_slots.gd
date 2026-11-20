class_name SaveSlots
extends RefCounted
## Three save slots for each career type. Slot 1 uses the original file names, so older saves stay where they are.

const COUNT := 3
static var current := 1


## "user://career.json" -> "user://career_2.json" in slot 2.
static func path(base: String) -> String:
	if current <= 1:
		return base
	return base.get_basename() + "_%d." % current + base.get_extension()


static func path_in(base: String, slot: int) -> String:
	if slot <= 1:
		return base
	return base.get_basename() + "_%d." % slot + base.get_extension()
