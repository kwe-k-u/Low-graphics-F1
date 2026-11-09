class_name SeriesData
extends RefCounted
## Static content for career mode: the three-step ladder, team and driver names, the calendar.
## All names are fictional. Circuits live in circuits.gd.

const POINTS: Array[int] = [25, 18, 15, 12, 10, 8, 6, 4]

# power / grip / downforce are multipliers on the car (F3 cars are slower and grippier-limited than F1).
# `per_team`: drivers per team (F2 and F1 run two cars each).
const SERIES: Array[Dictionary] = [
	{"id": "f3", "name": "Formula 3 Academy", "short": "F3", "laps": 3, "rounds": 4, "per_team": 1,
		"power": 0.66, "grip": 0.88, "downforce": 0.70, "salary": 30000, "prize": 12000,
		"promote_rep": 0.0, "blurb": "Learn the craft. Cheap cars, small crowds, big dreams."},
	{"id": "f2", "name": "Formula 2", "short": "F2", "laps": 4, "rounds": 5, "per_team": 2,
		"power": 0.82, "grip": 0.94, "downforce": 0.85, "salary": 150000, "prize": 60000,
		"promote_rep": 38.0, "blurb": "The last step before the top. Every mistake is noticed."},
	{"id": "f1", "name": "Formula 1", "short": "F1", "laps": 5, "rounds": 6, "per_team": 2,
		"power": 1.0, "grip": 1.0, "downforce": 1.0, "salary": 900000, "prize": 400000,
		"promote_rep": 62.0, "blurb": "The pinnacle. Fastest cars, harshest judges."},
]

# Best car first. F3 has eight single-car teams; F2 and F1 have five teams of two drivers.
const TEAMS: Array[Array] = [
	[["Pioneer Junior", "#2a6cff"], ["Falcon Academy", "#f2701c"], ["Vortex Youth", "#18a572"], ["Silverline Dev", "#aab0bd"],
		["Crimson Karting", "#d11a2a"], ["Orchid Racing", "#9a3bd0"], ["Citrus Motorsport", "#e8d31c"], ["Granite Junior", "#3c4252"]],
	[["Meridian GP", "#2a6cff"], ["Ironclad Racing", "#f2701c"], ["Zenith Dynamics", "#18a572"], ["Scarlet Engineering", "#d11a2a"],
		["Basalt Racing", "#8a8f9c"]],
	[["Apex Scuderia", "#2a6cff"], ["Titan Formula", "#f2701c"], ["Emerald Racing", "#18a572"], ["Rosso Corsa Team", "#d11a2a"],
		["Onyx Grand Prix", "#8a8f9c"]],
]

const DRIVER_NAMES: Array[String] = [
	"Luca Moreau", "Kenji Tanaka", "Chidi Okafor", "Elsa Lindqvist", "Diego Alvarez", "Mila Novak", "Marco Rossi", "Omar Haddad",
	"Ana Costa", "Jonas Weber", "Priya Nair", "Tomas Bauer", "Sofia Petrov", "Ivan Kovac", "Hana Sato", "Leo Fischer",
	"Zara Ahmed", "Felix Brandt", "Nina Volkova", "Carlos Mendes", "Aiko Mori", "Ben Carter", "Yara Haddad", "Ravi Kapoor",
	"Mateo Silva", "Ingrid Larsen", "Kofi Mensah", "Elena Rossi", "Hugo Laurent", "Dara Quinn", "Sven Lund", "Maya Cohen",
]

# Weather odds per round (CLEAR, OVERCAST, RAIN, STORM): later rounds get wetter.
const WEATHER_ODDS: Array[Array] = [[0.55, 0.30, 0.15, 0.0], [0.45, 0.30, 0.2, 0.05]]


static func series(idx: int) -> Dictionary:
	return SERIES[clampi(idx, 0, SERIES.size() - 1)]


## Car quality (about 0.865 .. 1.04) of the i-th best team in a series.
static func team_car(series_idx: int, i: int) -> float:
	var count := TEAMS[series_idx].size()
	return 1.04 - 0.175 * float(i) / maxf(float(count - 1), 1.0)


static func team_qn(series_idx: int, i: int) -> float:
	return clampf((team_car(series_idx, i) - 0.865) / 0.175, 0.0, 1.0)


static func code_for(name: String) -> String:
	var parts := name.split(" ")
	return parts[parts.size() - 1].substr(0, 3).to_upper()
