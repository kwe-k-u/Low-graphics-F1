extends SceneTree
## `godot --headless --path . -s tools/signing_check.gd`
## Principal career: negotiate and sign into an occupied seat, fire a driver, fill the vacant seat, race with a vacancy.


func _init() -> void:
	var m := ManagerCareer.new_game("Principal", 2, 2, 91)
	m.money = 50000000
	var before: String = m.team()["drivers"][1]["name"]
	var cand: Dictionary = m.pool[0]
	var cname: String = cand["name"]
	var r := m.negotiate_driver(0, int(cand["wage"]), 2)
	print("negotiation: ", r["status"])
	var e := m.sign_driver(0, 1, int(r["wage"]), int(r["years"]))
	print("sign error: '%s' | seat 2 was %s now %s | old in pool: %s | new still in pool: %s" % [e, before, m.team()["drivers"][1]["name"], m.pool.any(func(d): return d["name"] == before), m.pool.any(func(d): return d["name"] == cname)])
	var cost_before := m.money
	var seat0: String = m.team()["drivers"][0]["name"]
	print("fire: '%s' cost $%d | seat 1 now empty: %s | %s in pool: %s" % [m.fire_driver(0), cost_before - m.money, m.team()["drivers"][0].is_empty(), seat0, m.pool.any(func(d): return d["name"] == seat0)])
	print("chemistry with a vacancy: %.0f" % m.chemistry(m.team()))
	var specs := m.grid_specs()
	var mine := 0
	var players := 0
	for s in specs:
		if s["tp"]:
			mine += 1
		if s["is_player"]:
			players += 1
	print("grid cars for my team: %d (expect 1), player-flagged: %d" % [mine, players])
	m.record_race(m.sim_race())
	var n := m.pool.size() - 1
	print("signing into the vacancy: '%s'" % m.sign_driver(n, 0))
	print("seats filled: ", m.seats_filled())
	var b := ManagerCareer.from_dict(JSON.parse_string(JSON.stringify(m.to_dict())))
	print("save/load ok: ", b != null and b.team()["drivers"][0]["name"] == m.team()["drivers"][0]["name"])
	quit()
