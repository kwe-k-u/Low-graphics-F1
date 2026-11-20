class_name Achievements
extends RefCounted
## Milestones for the driver careers (karting and F3 > F1). Each career keeps the ids it has unlocked; `check` looks at a
## race just recorded (and the career totals) and returns the newly unlocked ones.

const LIST := {
	"first_race": {"name": "Lights Out", "desc": "Start your first race."},
	"first_points": {"name": "On the Board", "desc": "Score your first points."},
	"first_podium": {"name": "Champagne", "desc": "Finish on the podium."},
	"first_win": {"name": "Winner", "desc": "Win a race."},
	"first_pole": {"name": "Pole Sitter", "desc": "Qualify on pole position."},
	"from_back": {"name": "Charge Through the Field", "desc": "Win from the back half of the grid."},
	"wet_win": {"name": "Rain Master", "desc": "Win a race in the wet."},
	"hat_trick": {"name": "Hat-Trick", "desc": "Win three races in a row."},
	"ten_wins": {"name": "Serial Winner", "desc": "Win ten races."},
	"fastest_lap": {"name": "Purple Sector", "desc": "Set the fastest lap of a race."},
	"clean_weekend": {"name": "Clean Sheet", "desc": "Win without a penalty and without leaving the track."},
	"beat_rival": {"name": "Settled It on Track", "desc": "Finish ahead of your biggest rival."},
	"teammate_season": {"name": "Number One", "desc": "Beat your team-mate over a whole season."},
	"title": {"name": "Champion", "desc": "Win a championship."},
	"karting_title": {"name": "Karting Champion", "desc": "Win a karting championship."},
	"academy": {"name": "Signed", "desc": "Join a Formula 1 academy."},
	"f2": {"name": "Next Step", "desc": "Reach Formula 2."},
	"f1": {"name": "The Pinnacle", "desc": "Reach Formula 1."},
	"f1_win": {"name": "Grand Prix Winner", "desc": "Win a Formula 1 race."},
	"fans_100k": {"name": "Fan Favourite", "desc": "Reach 100,000 fans."},
	"fans_1m": {"name": "Global Star", "desc": "Reach a million fans."},
	"millionaire": {"name": "Millionaire", "desc": "Have $1,000,000 in the bank."},
}


static func title_of(id: String) -> String:
	return String(LIST.get(id, {}).get("name", id))


## `ctx`: {pos, finished, grid (start slot, 0 if unknown), field, wet, fastest_lap, penalty_s, offtrack_s, rival_beaten,
## wins_row, wins, points_total, series_idx, fans, money, academy}. Returns new ids (and adds them to `have`).
static func check(have: Array, ctx: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var pos := int(ctx.get("pos", 99))
	var fin := bool(ctx.get("finished", false))
	var field := int(ctx.get("field", 10))
	var won := fin and pos == 1
	var tests := {
		"first_race": true,
		"first_points": int(ctx.get("points_total", 0)) > 0,
		"first_podium": fin and pos <= 3,
		"first_win": won,
		"first_pole": int(ctx.get("grid", 0)) == 1,
		"from_back": won and int(ctx.get("grid", 0)) > field / 2,
		"wet_win": won and bool(ctx.get("wet", false)),
		"hat_trick": int(ctx.get("wins_row", 0)) >= 3,
		"ten_wins": int(ctx.get("wins", 0)) >= 10,
		"fastest_lap": bool(ctx.get("fastest_lap", false)),
		"clean_weekend": won and float(ctx.get("penalty_s", 0.0)) <= 0.0 and float(ctx.get("offtrack_s", 99.0)) < 0.5,
		"beat_rival": bool(ctx.get("rival_beaten", false)),
		"f2": int(ctx.get("series_idx", -1)) >= 1,
		"f1": int(ctx.get("series_idx", -1)) >= 2,
		"f1_win": won and int(ctx.get("series_idx", -1)) == 2,
		"fans_100k": int(ctx.get("fans", 0)) >= 100000,
		"fans_1m": int(ctx.get("fans", 0)) >= 1000000,
		"millionaire": int(ctx.get("money", 0)) >= 1000000,
		"academy": bool(ctx.get("academy", false)),
	}
	for id in tests:
		if tests[id] and not have.has(id):
			have.append(id)
			out.append(id)
	return out


static func unlock(have: Array, id: String) -> bool:
	if have.has(id) or not LIST.has(id):
		return false
	have.append(id)
	return true
