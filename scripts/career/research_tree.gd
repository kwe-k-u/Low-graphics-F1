class_name ResearchTree
extends RefCounted
## Team research tree (Team Principal career). Three car branches (engine, aero, chassis; each node is worth +2 development
## levels, +2.4% on that system) and a support branch with special perks. Nodes have prerequisites, cost money and take
## races to finish. Every team has its own progress: front-runners and F1 teams start deep in the tree, back-markers and F2 teams
## start with little, and each team leans towards a focus branch.

const BRANCHES: Array[String] = ["engine", "aero", "chassis", "support"]
const BRANCH_TITLES := {"engine": "ENGINE", "aero": "AERODYNAMICS", "chassis": "CHASSIS AND TYRES", "support": "TEAM AND FACTORY"}
const TIER_COST: Array[float] = [0.7, 1.1, 1.6, 2.3]     # x the series' base upgrade cost
const TIER_ROUNDS: Array[int] = [1, 2, 2, 3]
const LEVELS_PER_NODE := 2

const NODES: Array[Dictionary] = [
	{"id": "eng1", "name": "Power unit mapping", "branch": "engine", "tier": 1, "req": [], "blurb": "+2 engine levels"},
	{"id": "eng2", "name": "Hybrid energy recovery", "branch": "engine", "tier": 2, "req": ["eng1"], "blurb": "+2 engine levels"},
	{"id": "eng3", "name": "Combustion rework", "branch": "engine", "tier": 3, "req": ["eng2", "cfd"], "blurb": "+2 engine levels"},
	{"id": "eng4", "name": "Next-generation power unit", "branch": "engine", "tier": 4, "req": ["eng3"], "blurb": "+2 engine levels"},
	{"id": "aero1", "name": "Front wing revision", "branch": "aero", "tier": 1, "req": [], "blurb": "+2 aero levels"},
	{"id": "aero2", "name": "Floor and diffuser", "branch": "aero", "tier": 2, "req": ["aero1"], "blurb": "+2 aero levels"},
	{"id": "aero3", "name": "Sidepod concept", "branch": "aero", "tier": 3, "req": ["aero2", "wind"], "blurb": "+2 aero levels"},
	{"id": "aero4", "name": "Full aero package", "branch": "aero", "tier": 4, "req": ["aero3"], "blurb": "+2 aero levels"},
	{"id": "ch1", "name": "Suspension geometry", "branch": "chassis", "tier": 1, "req": [], "blurb": "+2 chassis levels"},
	{"id": "ch2", "name": "Tyre-friendly platform", "branch": "chassis", "tier": 2, "req": ["ch1"], "blurb": "+2 chassis levels"},
	{"id": "ch3", "name": "Lightweight monocoque", "branch": "chassis", "tier": 3, "req": ["ch2"], "blurb": "+2 chassis levels"},
	{"id": "ch4", "name": "Active ride control", "branch": "chassis", "tier": 4, "req": ["ch3", "sim"], "blurb": "+2 chassis levels"},
	{"id": "cfd", "name": "CFD cluster", "branch": "support", "tier": 1, "req": [], "blurb": "All research costs 10% less"},
	{"id": "wind", "name": "Wind tunnel", "branch": "support", "tier": 2, "req": ["cfd"], "blurb": "A second research slot"},
	{"id": "sim", "name": "Driver simulator", "branch": "support", "tier": 2, "req": [], "blurb": "Drivers grow 35% faster, chemistry +6"},
	{"id": "pit", "name": "Pit crew academy", "branch": "support", "tier": 2, "req": [], "blurb": "Pit stops 12% faster"},
	{"id": "rel", "name": "Reliability programme", "branch": "support", "tier": 3, "req": ["pit"], "blurb": "Mechanical failures 40% rarer"},
	{"id": "tyre", "name": "Tyre management lab", "branch": "support", "tier": 3, "req": ["ch1"], "blurb": "Tyres wear 10% slower"},
]


static func node(id: String) -> Dictionary:
	for n in NODES:
		if n["id"] == id:
			return n
	return {}


static func branch_nodes(branch: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n in NODES:
		if n["branch"] == branch:
			out.append(n)
	return out


static func is_done(r: Dictionary, id: String) -> bool:
	return r["done"].has(id)


static func is_active(r: Dictionary, id: String) -> bool:
	for a in r["active"]:
		if a["id"] == id:
			return true
	return false


## "done" | "active" | "available" | "locked"
static func state(r: Dictionary, id: String) -> String:
	if is_done(r, id):
		return "done"
	if is_active(r, id):
		return "active"
	for q in node(id)["req"]:
		if not is_done(r, q):
			return "locked"
	return "available"


static func missing(r: Dictionary, id: String) -> Array[String]:
	var out: Array[String] = []
	for q in node(id)["req"]:
		if not is_done(r, q):
			out.append(String(node(q)["name"]))
	return out


## Development levels (0..8) on a car system, from the finished nodes of that branch.
static func levels(r: Dictionary, branch: String) -> int:
	var n := 0
	for x in branch_nodes(branch):
		if is_done(r, x["id"]):
			n += LEVELS_PER_NODE
	return n


static func done_count(r: Dictionary) -> int:
	return r["done"].size()


static func slots(r: Dictionary) -> int:
	return 1 + (1 if is_done(r, "wind") else 0)


static func cost(id: String, base: int, r: Dictionary, engineer_q: float) -> int:
	var n := node(id)
	var c := float(base) * TIER_COST[int(n["tier"]) - 1] * (0.8 + 0.06 * done_count(r)) * (0.9 if is_done(r, "cfd") else 1.0) * (1.0 - 0.25 * engineer_q)
	return int(c / 1000.0) * 1000


static func rounds(id: String) -> int:
	return TIER_ROUNDS[int(node(id)["tier"]) - 1]


static func rel_mult(r: Dictionary) -> float:
	return 0.6 if is_done(r, "rel") else 1.0


static func pit_mult(r: Dictionary) -> float:
	return 0.88 if is_done(r, "pit") else 1.0


static func wear_mult(r: Dictionary) -> float:
	return 0.9 if is_done(r, "tyre") else 1.0


static func growth_bonus(r: Dictionary) -> float:
	return 0.35 if is_done(r, "sim") else 0.0


static func chem_bonus(r: Dictionary) -> float:
	return 6.0 if is_done(r, "sim") else 0.0


static func focus_branch(r: Dictionary) -> String:
	return String(r.get("focus", "aero"))


## Research a team already has when you meet it. Stronger cars and higher series are further along; each team favours one branch.
static func initial(series_idx: int, qn: float, rng: RandomNumberGenerator) -> Dictionary:
	var r := {"done": [], "active": [], "focus": ["engine", "aero", "chassis"][rng.randi() % 3]}
	var depth := 0.16 + 0.52 * qn + rng.randf_range(-0.05, 0.05)
	var want := int(round(float(NODES.size()) * depth * (0.55 if series_idx <= 1 else 0.95)))
	grow(r, want, rng)
	return r


## Add `count` nodes the team could research next (prerequisites respected, focus branch preferred).
static func grow(r: Dictionary, count: int, rng: RandomNumberGenerator) -> int:
	var added := 0
	for k in count:
		var options: Array[String] = []
		var weights: Array[float] = []
		var total := 0.0
		for n in NODES:
			var id: String = n["id"]
			if state(r, id) == "available":
				var w := 3.0 if n["branch"] == focus_branch(r) else 1.0
				options.append(id)
				weights.append(w)
				total += w
		if options.is_empty():
			break
		var x := rng.randf() * total
		var pick := options[options.size() - 1]
		for i in options.size():
			x -= weights[i]
			if x <= 0.0:
				pick = options[i]
				break
		r["done"].append(pick)
		added += 1
	return added
