class_name RaceEntry
extends RefCounted
## One competitor's race state (player or AI).

enum Pit { NONE, APPROACH, IN_LANE, SERVICE, EXITING }

var name := ""
var car: Car
var ai: AiDriver            # drives AI cars, and any car while it is in the pit sequence
var is_player := false
var manual := false         # a human steers this car outside the pit sequence
var pit_mult := 1.0         # research: pit crew speed (below 1 = faster stops)
var wear_mult := 1.0        # research: tyre wear multiplier
var chem := 100.0           # teammate chemistry 0..100 (below 50 the pair fight)
var team_name := ""
var fight_cd := 0.0
var fighting := false
var damage := 0.0           # 0..1 wing/floor damage: costs grip until repaired in the pits
var retired := false        # mechanical failure: the car has stopped for good
var failure := ""           # "engine" | "gearbox" | "puncture"
var reliability := 0.0      # failure-rate multiplier (0 = never fails, 1 = a typical car)
var ego := 50.0
var teamwork := 50.0
var hold_order := false     # team order: do not attack the teammate
var let_by: RaceEntry = null  # team order: let this teammate through
var let_by_t := 0.0
var orders_given := 0
var orders_obeyed := 0
var orders_refused := 0
var protect := false        # team order: defend the teammate ahead from the cars behind
var lap_log: Array[Dictionary] = []     # one row per timed lap: {lap, t (race time at the line), lt, wear, pos, comp}
var stop_times: Array[float] = []       # stationary time of each pit stop
var stop_len := 0.0
var gap_hist: Array[float] = []         # seconds to the selected car, sampled every 2 s (+ = this car is ahead)
var plan_goal := {}                     # Team Principal targets for this driver (see TargetTracker)
var parts := {"front_wing": 0.0, "rear_wing": 0.0, "floor": 0.0, "suspension": 0.0, "tyre": 0.0}   # damage per part, 0..1
var susp_side := 1.0
var impact_cd := 0.0
var last_vel := Vector3.ZERO
var spin_t := 0.0
var retired_at := 0.0
var cleared := false
var sc_over := 0.0
var hidden := false          # qualifying reference car: invisible, touches nothing, only sets the benchmark lap
var surface := 0             # Track.Surface under the car
var dirt := 0.0             # 0..1 stones and dust on the tyres after leaving the track
var tp_team := false        # Team Principal mode: this car belongs to the human principal (pit calls are theirs)
var box := 0                # pit box / grid slot

var total := 0              # progress in track samples; negative on the grid
var last_idx := 0           # nearest track sample (windowed search)
var lap_count := -1         # start/finish crossings; -1 = still on the grid
var lap_start := 0.0
var last_lap := -1.0
var best_lap := -1.0
var finished := false
var finish_time := 0.0
var penalty := 0.0          # seconds added to the finish time
var position := 0

# Tyres and pit stops
var tyres: TyreState
var compounds_used: Array[int] = []
var pit_state: int = Pit.NONE
var pit_request := false
var next_compound: int = TyreState.Compound.HARD
var pit_stops := 0
var pit_path: PackedVector3Array
var pit_idx := 0
var pit_timer := 0.0
var pit_clock := 0.0
var ai_pit_wear := 0.6      # AI: pits for mandatory change once wear passes this
var ai_wet_threshold := 0.5 # AI: switches to wets once wetness passes this
var ai_reaction := 5.0      # AI: seconds it takes to call a tyre change after the weather turns
var react_t := 0.0

# Slipstream: 0..1 how much of the car ahead's wake we are sitting in, and who we are following.
var tow := 0.0
var tow_target: RaceEntry
var tow_dist := 999.0

# Stewards
var penalties: Array[Dictionary] = []   # {secs, points, reason}
var licence_points_lost := 0
var limit_strikes := 0
var _offtrack_run := 0.0
var _contact_cd := 0.0

# Handling telemetry (the player's car; read by the engineer and the coach)
var tele := {}

# Diagnostics
var offtrack_time := 0.0
var resets := 0


func in_pit_sequence() -> bool:
	return pit_state != Pit.NONE or retired


## Dry races need two different dry compounds; using wets also satisfies the rule.
func mandatory_done() -> bool:
	var dry := {}
	for c in compounds_used:
		if c == TyreState.Compound.WET:
			return true
		dry[c] = true
	return dry.size() >= 2
