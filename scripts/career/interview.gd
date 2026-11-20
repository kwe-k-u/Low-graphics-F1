class_name Interview
extends RefCounted
## Post-race interview in the driver career: one question chosen from how the race went, three ways to answer.
## Diplomatic answers keep the team happy; blunt ones earn respect from the fans; fiery ones make headlines and enemies.
## Effects: rep (reputation), rapport (principal), chem (crew), fans (share of current fans), mate (team-mate relation).

const TONES: Array[String] = ["Diplomatic", "Blunt", "Fiery"]


## ctx: {pos, expected, finished, teammate, mate_ahead, team, penalty_s, won, wet}
static func make(ctx: Dictionary, seed: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var pos := int(ctx.get("pos", 5))
	var exp := int(ctx.get("expected", 5))
	var mate := String(ctx.get("teammate", ""))
	var team := String(ctx.get("team", "the team"))
	var q := ""
	var a: Array = []
	if not bool(ctx.get("finished", true)):
		q = "A tough day - you didn't see the flag. What happened?"
		a = [["It's racing. The team did a great job and we'll come back stronger.", {"rapport": 2.0, "chem": 2.0, "rep": 0.0, "fans": 0.002}],
			["We made mistakes and I'm part of that. We need to be better.", {"rep": 0.8, "fans": 0.006, "rapport": 0.5}],
			["I'm sick of this car breaking down. Something has to change.", {"rep": 0.5, "fans": 0.015, "rapport": -5.0, "chem": -4.0}]]
	elif bool(ctx.get("won", false)):
		q = "A win! Who do you want to thank?"
		a = [["Everyone at %s - this one is for the whole team." % team, {"rapport": 3.0, "chem": 3.0, "fans": 0.008}],
			["The car was quick, but I made the difference out there today.", {"rep": 1.5, "fans": 0.012, "chem": -1.5}],
			["To everyone who said I couldn't do it: watch this space.", {"rep": 1.0, "fans": 0.025, "rapport": -1.0}]]
	elif float(ctx.get("penalty_s", 0.0)) > 0.0:
		q = "The stewards gave you a penalty. Fair call?"
		a = [["I'll look at the replay. We respect their decision.", {"rep": 0.5, "rapport": 1.0, "fans": 0.002}],
			["Harsh, but that's the rule. I'll learn from it.", {"rep": 0.8, "fans": 0.006}],
			["It's a joke. The stewards are ruining racing.", {"rep": -1.5, "fans": 0.02, "rapport": -2.0}]]
	elif mate != "" and bool(ctx.get("mate_ahead", false)):
		q = "%s finished ahead of you again. Is there tension in the garage?" % mate
		a = [["No, we push each other and that's good for %s." % team, {"rapport": 2.0, "chem": 1.5, "mate": 6.0, "fans": 0.002}],
			["They did a better job today. It won't happen every week.", {"rep": 0.6, "fans": 0.006, "mate": 1.0}],
			["Let's just say the team's strategy calls helped them more than me.", {"fans": 0.02, "rapport": -4.0, "chem": -2.0, "mate": -12.0}]]
	elif pos < exp:
		q = "P%d - better than most expected. Where did that come from?" % pos
		a = [["The team gave me a great car. Credit to them.", {"rapport": 2.5, "chem": 2.0, "fans": 0.004}],
			["Hard work. I've been in the simulator every evening.", {"rep": 1.2, "fans": 0.008}],
			["I've always been this good. People are only just noticing.", {"rep": 0.6, "fans": 0.018, "chem": -1.0}]]
	else:
		q = "P%d today. Disappointed?" % pos
		a = [["We'll analyse it together and come back stronger.", {"rapport": 2.0, "chem": 1.5, "fans": 0.002}],
			["Yes. That's not where we should be, me included.", {"rep": 0.6, "fans": 0.006}],
			["The car just isn't good enough. I can't drive around it.", {"fans": 0.012, "rapport": -4.0, "chem": -3.0, "rep": -0.5}]]
	if bool(ctx.get("wet", false)) and r.randf() < 0.4 and bool(ctx.get("finished", true)):
		q += " And how was it out there in the rain?"
	return {"question": q, "answers": a}


## Applies an answer to a Career: returns the summary line.
static func apply(c: Career, answer: Array) -> String:
	var fx: Dictionary = answer[1]
	var parts: Array[String] = []
	if fx.has("rep"):
		c.reputation = clampf(c.reputation + float(fx["rep"]), 0.0, 100.0)
		if absf(float(fx["rep"])) >= 0.1:
			parts.append("reputation %+.1f" % float(fx["rep"]))
	if fx.has("rapport"):
		c.rapport = clampf(c.rapport + float(fx["rapport"]), 0.0, 100.0)
		parts.append("principal %+.0f" % float(fx["rapport"]))
	if fx.has("chem"):
		c.chemistry = clampf(c.chemistry + float(fx["chem"]), 0.0, 100.0)
		parts.append("crew %+.1f" % float(fx["chem"]))
	if fx.has("fans"):
		var gain := int(float(c.fans) * float(fx["fans"])) + int(800.0 * float(fx["fans"]) / 0.01)
		c.fans += gain
		parts.append("fans %+s" % Career.fmt_money(gain))
	if fx.has("mate"):
		c.mate_relation = clampf(c.mate_relation + float(fx["mate"]), -100.0, 100.0)
		parts.append("team-mate %+.0f" % float(fx["mate"]))
	return ", ".join(parts)
