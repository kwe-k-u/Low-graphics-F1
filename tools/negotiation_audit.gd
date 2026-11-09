extends SceneTree
## `godot --headless --path . -s tools/negotiation_audit.gd`
## Audits driver-career negotiation: (1) the chance shown on the screen matches the empirical accept rate of negotiate(),
## (2) an accepted deal really becomes the contract, and (3) the agreed salary is what is paid per race.


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var problems := 0
	for rep_level in [10.0, 40.0, 75.0]:
		var c := Career.new_game("Audit", Career.starting_offers()[0])
		c.reputation = rep_level
		c.rating = 55.0 + rep_level * 0.3
		c.generate_offers()
		var offer: Dictionary = {}
		for o in c.offers:
			if o["kind"] != "stay":
				offer = o
				break
		if offer.is_empty():
			print("rep %.0f: no transfer offer to audit" % rep_level)
			continue
		var base := int(offer["salary"])
		print("== reputation %.0f, offer $%s x%d from %s" % [rep_level, Career.fmt_money(base), offer["years"], offer["team"]])
		for mult in [1.0, 1.05, 1.1, 1.2, 1.3, 1.5]:
			for years in [1, 3]:
				var ask := int(base * mult / 1000.0) * 1000
				var shown := c.acceptance_chance(offer, ask, years)
				var acc := 0
				var ctr := 0
				var n := 3000
				for i in n:
					c.failed_talks.clear()
					var r := c.negotiate(offer, ask, years, rng.randf())
					if r["status"] == "accepted":
						acc += 1
						if int(r["salary"]) != maxi(ask, base) and ask > base:
							problems += 1
							print("   MISMATCH accepted salary %d for ask %d" % [r["salary"], ask])
					elif r["status"] == "counter":
						ctr += 1
						if int(r["salary"]) > c.negotiation_ceiling(offer, years) or int(r["salary"]) < base:
							problems += 1
							print("   BAD COUNTER %d" % r["salary"])
				var emp := float(acc) / n
				var flag := "" if absf(emp - shown) < 0.03 else "   <-- MISMATCH"
				if flag != "":
					problems += 1
				print("   ask x%.2f, %dy: shown %3d%%  empirical %3d%%  counters %3d%%%s" % [mult, years, int(shown * 100), int(emp * 100), int(100.0 * ctr / n), flag])
		# Sign and check the money.
		c.failed_talks.clear()
		var deal := c.negotiate(offer, base, 2, 0.0)
		c.money = 5000000
		var before_money := c.money
		var team_before := String(c.contract["team"])
		var ok := c.sign(offer, int(deal["salary"]), int(deal["years"]))
		if ok and (int(c.contract["salary"]) != int(deal["salary"]) or int(c.contract["years_left"]) != int(deal["years"]) or c.contract["team"] != offer["team"]):
			problems += 1
			print("   SIGN MISMATCH contract %s vs deal %s" % [c.contract, deal])
		var o2 := c.field.filter(func(f: Dictionary) -> bool: return f.get("is_player", false))
		var rounds := int(c.series()["rounds"])
		var m0 := c.money
		var order: Array[Dictionary] = []
		for f in c.grid_specs():
			order.append({"name": f["name"], "finished": true, "is_player": f["is_player"]})
		var res := c.record_race(order)
		print("   signed: contract %s -> pay per race $%s (salary/rounds = $%s), money moved %s -> %s (team before: %s, buy-out paid %s)" % [
			c.contract["salary"], res["pay"], int(float(c.contract["salary"]) / rounds), before_money, m0, team_before, before_money - m0])
		if int(res["pay"]) != int(float(c.contract["salary"]) / rounds):
			problems += 1
			print("   PAY MISMATCH")
	print("negotiation audit problems: %d" % problems)
	quit()
