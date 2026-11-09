class_name Staff
extends RefCounted
## Team staff you can hire with career money. Each person has EXPERIENCE (how much they notice and how much detail
## they give) and JUDGMENT (how often their diagnosis is right). Both 0..100.
##   principal - strategy: when to pit, which tyres; calls the stop for you
##   engineer  - set-up feedback from your driving data
##   coach     - post-race: which corners went wrong, why, and how to fix them

const ROLES: Array[String] = ["principal", "engineer", "coach"]
const ROLE_TITLES := {"principal": "Team Principal", "engineer": "Race Engineer", "coach": "Driver Coach", "scout": "Talent Scout"}
const ROLE_BLURB := {
	"principal": "Calls the strategy and the stops. Better judgment = better pit windows and tyre choices.",
	"engineer": "Reads your handling and tells you what to change on the car. Experience = more findings; judgment = right ones.",
	"coach": "Debriefs every race corner by corner. Experience = more corners covered; judgment = the right reasons.",
	"scout": "Watches the junior ranks: prospects reveal their true potential faster and new talents turn up more often.",
}
const FIRST: Array[String] = ["Harold", "Mina", "Teo", "Sunita", "Gabriel", "Ines", "Rolf", "Amara", "Dmitri", "Lucia", "Yusuf", "Greta", "Pavel", "Noor", "Tariq", "Elin"]
const LAST: Array[String] = ["Ashworth", "Delgado", "Kimura", "Brandt", "Okoye", "Ferrari", "Lund", "Marek", "Santos", "Quinn", "Haas", "Vidal", "Reyes", "Novak", "Tran", "Wolfe"]


static func quality(s: Dictionary) -> float:
	return (float(s.get("exp", 30)) + float(s.get("judg", 30))) / 200.0


static func salary_for(exp: float, judg: float, series_idx: int) -> int:
	var q := (exp + judg) / 200.0
	var base := float(SeriesData.series(series_idx)["salary"]) * 0.22
	return int(base * (0.25 + 1.5 * q * q) / 100.0) * 100


## The staff every team starts with: free, and not very good.
static func default_member(role: String) -> Dictionary:
	return {"role": role, "name": "Team %s" % ROLE_TITLES[role].split(" ")[1], "exp": 30, "judg": 35, "salary": 0}


## Five candidates for a role, the same for a given season so the list doesn't change when you reopen the screen.
static func pool(role: String, season: int, series_idx: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(role) + season * 977 + series_idx * 31
	var out: Array[Dictionary] = []
	for i in 5:
		var tier := float(i) / 4.0                                    # candidates run from rookie to veteran
		var exp := clampf(20.0 + tier * 60.0 + rng.randf_range(-12.0, 12.0), 10.0, 98.0)
		var judg := clampf(25.0 + tier * 55.0 + rng.randf_range(-22.0, 22.0), 10.0, 98.0)   # judgment is less tied to experience
		out.append({"role": role, "name": "%s %s" % [FIRST[rng.randi() % FIRST.size()], LAST[rng.randi() % LAST.size()]],
			"exp": int(exp), "judg": int(judg), "salary": salary_for(exp, judg, series_idx)})
	return out


static func stars(v: float) -> String:
	var n := clampi(int(round(v / 20.0)), 0, 5)
	return "*".repeat(n) + "-".repeat(5 - n)
