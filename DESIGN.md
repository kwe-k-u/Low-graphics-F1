# Apex Academy (working title) — Design & Roadmap

3D motorsport game in Godot 4.7. FIFA-style modes: **play as the driver** or **run the team as Team Principal**,
inside one career that climbs the ladder from the academy (F3) to the top.

## Pillars
1. **Driver mode first**: arcade-leaning, readable handling with real racecraft (slipstream, tyre wear, weather).
2. **Career**: academy -> F3 -> F2 -> F1. Results earn reputation, reputation earns contract offers.
3. **Team Principal mode**: the same race, run from the pit wall (tyres, fuel, strategy, radio orders).
   It reuses the race simulation, so drivers and AI must be input-driven (see `Car.throttle_in/brake_in/steer_in`).

## Roadmap
| # | Milestone | Status |
|---|-----------|--------|
| 1 | Drivable car, one track, 5 cameras, 4 weather types, lap timing | **done (scaffold)** |
| 2 | AI opponents following the track spline, race start, grid, positions | **done** (8-car grid, start lights, 3 laps, live standings, results) |
| 3 | Tyres (compounds, wear, temperature) + pit stops | **done** (damage added in v0.7 / v1.0) |
| 3b | Realistic handling, F1-style HUD, audio, race engineer, turn map | **done** |
| 3c | Keyboard-friendly steering, car setup (brake bias etc.), pause menu | **done** |
| 5a | Career mode v1: F3 -> F2 -> F1, seasons, points, money, reputation, contract offers + negotiation, save/load | **done** |
| 4a | Six circuits (data-driven), checker + preview tool, per-circuit race length, quick-race picker, career calendar | **done** |
| 4b | Qualifying / race-weekend flow | **done** (v0.5 race weeks, v0.7 manager qualifying, v1.0 driver qualifying, v1.3.1 live timesheet) |
| 5 | Career: series ladder, points, contract offers and negotiation UI | **done** (v0.6.1 negotiation, v1.1 F1 academies, v1.3 karting years) |
| 6 | Team Principal mode: pit wall UI, strategy, radio orders, car upgrades | **done** (v0.6 manager career, v0.8 targets, v1.2 pit wall and radio) |
| 7 | Polish: real car/track art, audio, replays, menus, save games | partly: menus, surfaces, car models, sound and music, saves done; replays and real art to do |

## Tyres & pit stops (milestone 3)
- Four compounds: Soft (grip, short life), Medium, Hard (durable), Wet. Wear grows with cornering/braking load and
  causes a grip cliff past ~70%; temperature has a cold and an overheating penalty. Wets on a dry track overheat and die fast.
- Dry races require two different compounds (or a wet set): otherwise +10 s at the flag.
- Pit lane runs beside the start straight with 8 team boxes. Pressing **P** requests a stop: the car takes the
  limiter-and-autopilot route in (so the player doesn't have to brake at the entry), stops on the pad, changes tyres
  (~2.4 s, occasionally a slow stop) and is handed back at the exit. **1-4 / T** choose the next set (or the starting set on the grid).
- AI teams plan a stop for tyre wear / the mandatory rule and switch to wets or slicks after a random reaction delay when the weather turns.

## Handling model (milestone 3b)
`Car` is a `RigidBody3D` with four suspension rays, written after the open-source Godot vehicle projects
[Godot Easy Vehicle Physics](https://github.com/DAShoe1/Godot-Easy-Vehicle-Physics),
[Shift](https://github.com/kakoiihito/Shift) and [Godot-AdvancedVehicle](https://github.com/Dechode/Godot-AdvancedVehicle):
spring + bump/rebound damper + anti-roll bar, tyre force from slip angle/ratio (Pacejka-style curve, friction-circle split,
load sensitivity), wheel spin, engine torque curve, 8-speed auto gearbox, locking diff.
Assists (all on by default): traction control, ABS, speed-sensitive steering with input smoothing, countersteer, stability control.
`tools/handling_test.tscn` measures it headless: 0-100 km/h 3.5 s, 0-300 km/h 13 s, ~340 km/h top, 2.1 g braking,
peak lateral grip 2.0 g @ 20 m/s -> 4.3 g @ 90 m/s (downforce), progressive limit, stable after a flick.
Gotcha worth remembering: `RigidBody3D` damp mode defaults to *combine* with the project default (0.1/s) - set it to *replace*.

## HUD, audio and race engineer (milestone 3b)
- HUD (`scripts/ui/`): timing tower, dash with rev lights/gear/speed/pedals/lap times, tyre widget, start gantry, radio feed,
  strategy card, classification, controls sheet, circuit overview, and a **local track-up map with numbered, colour-coded turns**
  plus a "next turn / distance / advised speed" readout. All plain `_draw` primitives - no textures or shaders.
- Race engineer (`race_engineer.gd`): radio calls for laps, gaps, tyre wear, weather, pit events, track limits; [G] opens the strategy
  card (plan, wear rate, grip-cliff estimate, compound rule, rivals).
- Audio (`scripts/audio/`): everything is synthesised at startup (~150 ms) - rpm-driven engine layers, tyre squeal, wind, rain, gravel,
  shifts, wheel gun, thumps, start beeps, radio squelch, positional engines with Doppler. No asset files; swap in recordings later.
- Low-end hardware: [F2] cycles Low/Medium/High (3D render scale, shadows, rain density). Measured on an Intel UHD 620 at 1280x720
  with 8 cars: ~69 / 57 / 55 fps (`--bench`).
  `--bench` also prints frame / process / physics ms, draw calls and per-section physics timers (`Perf`, scripts/perf.gd).
  A/B switches: `--bench-len=<s>`, `--perf-nohud`, `--perf-noshadow`, `--perf-phys=<Hz>`, `--perf-hide=<hud vars, comma list>`.
- Performance budget (profiled 8-car race, High): the HUD was the largest cost (34 fps with it, 87 without), then the scripted
  physics (~3.9 ms per 120 Hz tick). Rules that came out of it:
  - HUD panels never redraw every frame: `UiStyle.due(self, hz)` throttles them (dash 60, maps 30-40, flags/radar 30,
    commentary 20 while a line is up, tower/tyres/strategy/principal panel 10, help 5).
  - Static geometry is drawn once: the circuit map has a static layer (outline, corners) and a car layer; the local map
    caches the road, racing line, corners and pit lane in world XZ and draws them through one `draw_set_transform_matrix`.
  - Wide polylines are not antialiased (Godot builds AA polylines from many feathered pieces); thin ones may be.
  - Race bookkeeping (passes, slipstream, DRS, track state, stewards, orders, flags) runs at 40 Hz (`SLOW_EVERY`), the
    tyre/brake model and AI driving decisions every other tick (cars alternate via `RaceEntry.tick_phase`), with the
    banked time. Car physics, progress and surface grip stay at 120 Hz. Wheel rays reuse one query object per car.

## Racing line (milestone 3c)
`RacingLine` solves a minimum-curvature line inside the track limits (coarse-to-fine relaxation, ~100 ms at startup), then builds an
advised-speed profile from the car's grip/downforce with braking and acceleration limits. It is drawn as a dashed ribbon on the road
(green = throttle, yellow = hold/lift, red = brake) and as an overlay on the turn map; [L] toggles it. Speeds refresh as the tyres wear
or the weather changes, and the map's "advised km/h" comes from the same profile.

## Gotchas learned
- `Curve3D.get_baked_points()` is **not evenly spaced** (2-4 m here). Everything downstream assumes `Track.STEP` metres between samples,
  so `Track` resamples the curve at exact 4 m intervals. Before this was fixed, curvature, gaps and pit lengths were off by up to 1.5x
  and the AI needed a huge safety margin; after it, AI races are clean.
- Audio: engine loops once had RMS 0.6 (near-square waves) and nine of them on the grid clipped. `tools/audio_metrics.gd` prints rms/peak/hf share;
  the mix now fades in, hushes the grid, and has a master limiter.

## Steering feel and set-up (milestone 3c)
- "Difficult to turn" was real: a keyboard-style test driver (`--bot`: digital taps, 120 ms reaction) could not finish a lap. Cause: one key
  press swung the wheels ~0.2 rad, which at 30-60 m/s is a violent yaw rate, so small corrections fishtailed the car.
- Fix (`Car._update_steering`, assist level "Full"): the key requests a **share of the cornering force** the tyres can give at the current speed
  (yaw-rate command, `a_cap/v`), the car closes the loop on measured yaw rate (this also damps wobbles and catches slides), keys are low-passed
  so taps average into analog steering, and input is slip-limited. The bot now drives 5 clean laps (0 spins, 0.0 s off track), also in a storm and in traffic.
  Assist levels: Off (raw wheel) / Normal (smoothing + slip limit) / Full. A very slow-reacting bot (>0.2 s) still runs wide into T1 - that is a late
  turn-in, not a car problem.
- Car set-up (`CarSetup`, Tab or pause menu, saved to user://setup.cfg): brake bias and pressure, front/rear wing (downforce vs drag), gearing,
  differential, front/rear anti-roll bars, steering sensitivity, TC, ABS, stability. [ and ] change brake bias live. Measured: low wings 359 km/h / 3.0 g
  vs high wings 321 km/h / 3.4 g at 65 m/s.

## Career mode (milestone 5a)
`Game` (autoload) holds the set-up, the career and the pending race config; `menu.tscn` is the main scene.
- `Career` (pure logic, `tools/career_sim.gd` plays whole seasons headless): three series (F3 3 laps/4 rounds, F2 4/5, F1 5/6) with eight teams each and
  slower/grippier-limited cars lower down; grid by pace; F1-style points; prize money + salary per race; reputation and rating move with results vs.
  expectation; simulator training; season end -> contract offers (stay/renew, transfers, promotion to the next series gated by reputation/standing) ->
  negotiation (salary + length, team ceiling depends on reputation/rating/standing, counter-offers, offers withdrawn after repeated lowballing,
  buy-out when leaving a running contract) -> next season. Saves to user://career.json.
- All venues currently use the Academy Ring layout (names differ); more circuits are the next milestone. (Both came later: see Circuits and Manager career below.)

## Circuits (milestone 4a)
`scripts/circuits.gd` lists the layouts as closed loops of control points; `Track` splines them (`track.circuit_idx`). Rules for a valid layout
(enforced by `tools/circuit_check.gd`, which also renders `screenshots/circuits/sheet.png`): point 0 is the start line with a straight-ish approach
(the pit lane is on the right of the start straight), no part of the track within ~32 m of another, nothing within ~14 m of the pit lane or garages,
no corner tighter than R20. Race length scales with lap length (`Circuits.laps_for`, min 3 laps). Career season 1 starts at the Academy Ring
and later seasons rotate the calendar. To add a circuit: append to `LIST`, run the checker, then test with
`godot --headless --path . --fixed-fps 120 -- --selftest --circuit=<n>` and `... -- --bot --solo --circuit=<n>`.

## Dev tools
`godot --path . -- <flags>`: `--selftest` (all-AI race then quit), `--solo`, `--storm`, `--storm-at=<s>`, `--shots=<dir>` (screenshot tour),
`--quality=0..2`, `--bench`, `--mute`, `--ai-debug`, `--bot` (+`--bot-reaction=<s> --bot-gain=<rad> --bot-analog-steer --bot-analog-pedals --bot-debug=<from>,<to> --bot-limit=<s>`), `--career-test` (race one career round), `--circuit=<n>`, `--menu-shots=<dir>`. Headless handling rig: `godot --headless --path . tools/handling_test.tscn`.
Add `--fixed-fps 120` to run headless races faster than real time. `tools/track_dump.gd` lists corners; `tools/audio_time.gd` times the sound bank.

## Architecture notes
- `Car` is driver-agnostic: player, AI and (later) replay playback all feed the same three inputs.
- `Track` builds the road from a `Curve3D`; its baked samples double as the AI racing line and lap progress.
- `WeatherSystem` owns sky/rain and publishes `grip` (what slicks get) and `wetness`; `TyreState.grip_multiplier` combines them.
- `RaceManager` runs the pit state machine (`RaceEntry.Pit`); `AiDriver` drives any car through it, including the player's.
- Career data (drivers, teams, contracts, series) -> custom `Resource` classes, saved with `ResourceSaver`.

## Contract negotiation (milestone 5 sketch)
Offers arrive from teams based on reputation, recent results and market. Negotiate: salary, length, role
(No.1/No.2), performance clauses, release clause. Team morale and the budget cap constrain what AI teams offer.

## Building the exe (no export templates needed)
```
godot --headless --path . --export-pack "Windows Desktop" dist/ApexAcademy/ApexAcademy.pck
copy <godot install>\Godot_v4.7.2-stable_win64.exe dist\ApexAcademy\ApexAcademy.exe
```
Godot runs the `.pck` that sits next to an exe of the same name. For a smaller, release-only exe install the official export
templates (Editor > Manage Export Templates) and use the "Windows Desktop" preset in `export_presets.cfg`.


## Staff, advice and the race weekend (v0.5)
- **Staff** (`career/staff.gd`): Team Principal (strategy, calls the stop and auto-requests the pit on the planned lap), Race Engineer
  (set-up advice from `telemetry.gd` via `advice.gd`; [V] debrief after a race, [N] applies it, a tip on the radio in the pits) and
  Driver Coach (corner-by-corner notes). Each has EXPERIENCE (how many findings / how detailed) and JUDGMENT (how often right; a poor
  principal misjudges the stop window by a lap or two). Hired in the Staff office with money; wages are paid per race.
- **Calendar**: every round is three weeks - Development (garage upgrades with team credits, training, hiring), Practice (a free solo
  session; the engineer's quality sets a small grip bonus for the race), Race (strategy meeting, then the race).
- **Team credits** come from the team's points (both cars) plus a bonus for following the principal's pit calls; spent on engine / aero /
  chassis upgrades (+1.2% each level). Expected finish = car (with upgrades) + driver (rating + recent form).
- **Strategy meeting**: the driver proposes a start tyre and pit lap; acceptance chance grows with reputation, role (lead driver) and rating.
- **Stewards**: three track-limit strikes = +5 s; rear-ending a car = +5 s and 2 licence points. The engineer announces them.
- **Race length levels**: Rookie (short), Racer (half the real laps), Tournament (full real laps); tyre wear scales with race length.
- **Circuits**: five real-world outlines (Monza, Silverstone, Spa, Interlagos, Albert Park) at roughly half scale, simplified from memory, not
  surveyed data. F3 races the fictional tracks; F2 / F1 race the real ones. F2 and F1 run 5 teams x 2 drivers (10 cars).
- **Driving aids**: live-coloured racing line (red brake / yellow lift / green throttle for the car's current speed), pit alert banner and
  glowing PIT gantry, slipstream strip behind the car ahead + drag cut, rear-approach pointer, camera remembered between races.

## Manager career (v0.6)

A second career next to the driver career, chosen from the main menu ("New manager career"). `scripts/career/manager_career.gd` is pure data (saved to `user://manager.json`); `tools/manager_sim.gd` plays several seasons headless.

- You own an F2 or F1 team (two cars). On race day you take the pit wall (`mode: "manager"` reuses Team Principal mode: stops, tyres, pace) or simulate the race from the same strengths.
- Between races: budget (sponsor + prize money per point - wages/overheads), car development (engine/aero/chassis levels, +1.2% each, rivals develop too), driver market (free agents, contracts, growth towards potential, coach helps), staff (engineer = cheaper development, coach = faster driver growth). Your own principal rating grows each season.
- Board: sets a constructors' target each season from the team's strength; confidence moves after every race and at season end. Below 18% you are sacked and offered rebuilding jobs; a top-2 F2 finish earns an F1 offer.
- Real circuits only; calendar is the series' round count; race length uses the Rookie/Racer/Tournament setting.

### Research, chemistry and balance (v0.6.1)

- `scripts/career/research_tree.gd`: 17 nodes (engine/aero/chassis x4 tiers, plus support perks: CFD, wind tunnel = 2nd slot, driver simulator, pit crew, tyre lab). Every team has its own progress when you meet it: stronger cars and F1 teams start deeper, each team favours one branch; rivals research 1-3 nodes per season, trailing teams more.
- Chemistry (0..100) per team from the drivers' ego and teamwork, how close their pace is (a clear number one helps), years together, the simulator and a good coach. Below 50 the pair fight on track (`RaceManager._teammate_fights`): both slow down when within 14 m and now and then touch (both lose speed, the rear car +3 s). In simulated races it costs pace and adds DNFs.
- Negotiation (driver career): `Career.acceptance_chance` is shown live on the screen and `negotiate()` rolls against exactly that number; counters are mid-way (they no longer reveal the team's limit). `tools/negotiation_audit.gd` checks shown vs empirical rates, that the signed contract equals the deal and that pay per race is salary / rounds.
- Balance: `tools/manager_sim.gd` plays 30 seeds x 6 seasons for several management styles. Current picture: good management lifts a back-marker about 1.3 places, reckless management drops a front team about 3 places and gets it sacked now and then; the best F1 car still wins ~78% of titles (second ~20%). Board expectations blend team heritage and last result so bad management cannot lower its own target.

### Weekend depth (v0.7)

- Qualifying (manager career): choose Safe / Balanced / Push per driver; push is quicker on average (+0.05 perf) but 22% of laps have a mistake, and rain amplifies mistakes and noise. The result sets the grid. Rivals pick their own approach. Check: the best car averages grid slot 2.3, the worst 8.8.
- Race-day damage and reliability (`RaceManager`): damage costs up to 18% grip until the car is repaired (a pit stop adds 4 s x damage). Teammate clashes, punctures and failures cause it. Failures (`force_failure`): engine = retired, gearbox = limp (-20% pace), puncture = damage and worn tyres. Rate = FAIL_BASE 8% x team reliability (better cars, the Reliability programme research and the engineer help) x stress (the principal's PUSH calls up to x2.2) x (1 + damage). Retired cars are DNF; AI teams pit for damage on their own, yours wait for the principal.
- Team orders (Team Principal mode): [O] hold position, [K] the car ahead lets its teammate through, [I] free race. Drivers can refuse: chance falls with ego and bad chemistry and rises with teamwork. A refusal adds "tension" (-3 chemistry each, halves every season); obeyed orders nudge the board (+0.5).
- Sponsors: four offers each season (points / podium / constructors' rank / beat a rival) at comfortable, fair or ambitious difficulty; 2 slots (3 above reputation 50). They pay per race plus a signing payment and a season-end bonus when the goal is met; missing it costs a clawback and board confidence. Balance (30 seeds x 6 seasons, an actively managed mid F2 team): comfortable goals are met ~93%, fair ~81%, ambitious ~68%.

### Race craft, targets and the principal relationship (v0.8)

- HUD: the rear radar shows a driver's initials and goes green (keep an eye on him) -> orange (closing) -> red (close enough to attack, 22 m); the gap in seconds is only printed from the TV camera. Time penalties show as "+Ns" beside every driver on the tower (and as a pill above your dash), pit stops as "xN". The next-corner readout (turn, severity, advised speed, distance) moved to the bottom of the dash; the track map header now carries short engineer notes (`RaceEngineer._watch_driving`: too fast / too slow / sliding per corner, slipstream, blue flag).
- Lapped cars: `AiDriver` yields to a car that is about to lap it (moves aside, lifts 3.5%) and the lapping car passes on the side without matching speed. The human gets a blue-flag note.
- After your own race (finished or retired) [X] cycles the camera through the other cars. Finished cars are driven by the AI.
- Practice (driver career): `GhostLap` records each clean lap and replays the fastest one as a translucent car with a live "GHOST +/-x.xx" delta on the dash.
- Team Principal pit wall: click a car (or [X]) to take control; the tower shows the gap to your selected car with a gaining/dropping arrow (`RaceManager.gap_trend`, sampled every 2 s) and stops made; clicking a tower row opens `TpGraph` (gap / lap time / tyre wear / position per lap vs your car). New calls: [J] protect (the rear car holds position and covers the chaser), [Z] / [B] inside / outside line into the next corner (`AiDriver.line_call`, one corner only).
- Targets (manager career): the weekend plan (qualifying position, hold P-x until lap n, finish target, a floor, a rival) is turned into pace by `TargetTracker` (push when behind the plan, save when ahead early on; manual pace calls take over until [Y]). Season targets (driver league positions, constructors' position, minimum points, podiums, average pit stop, rival per driver) are judged at the end of the year and move the board. Drivers have morale and motivation: misses cost morale (more the longer the streak), morale below 35 drags motivation down; motivation scales pace (+/-1.5% grip) and how fast the driver develops (x0.6..x1.4). Talks (`talk_encourage`, `talk_hard`, `driver_feedback`) once per driver per weekend. Check (`tools/manager_sim.gd`): realistic targets leave morale near neutral, +2 places drops it to ~38, impossible targets collapse it.
- Driver career: the principal gives instructions in the race (let the teammate through, save tyres, push). [Y] copy / [U] refuse; swaps and pace calls are verified afterwards. Pit calls ignored count as refusals. `Career.rapport` (0..100) moves with it: it shifts the weight of your strategy proposals, team credits and a little of the contract ceiling. The strategy meeting now plans stops (0-3, laps, tyres), push/save calls, an early-running position and a finish target; `plan_assessment` shows the chance live; the team may take all, only the stops and tyres, or nothing.

### Look and surfaces (v0.9)

- Menus: `MenuBackdrop` (animated gradient, drifting speed bands, red slab) and a rebuilt `UiTheme`: angular glass buttons with a red edge that widens on hover/focus, Bahnschrift body font and a heavy slanted title font (system fonts, with fallbacks), slanted title tab and fading rule, slide/fade-in between screens, scrollable screens for small windows.
- Off-track surfaces (`Track.Surface`): kerb, grass, gravel and sand. Gravel (and sand for R<70 m corners) sits on the outside of every corner tighter than R160 m (`_compute_traps`). Grip share 1.0 / 0.96 / 0.55 / 0.45 / 0.35, drag 0 / 0 / 0.18 / 0.6 / 1.1 per second, tyre load x1 / 1.1 / 1.4 / 1.9 / 2.4, and stones on the tyres (`dirt`, -12% grip, fading over ~6 s). The dash names the surface. (Softened from 0.5 / 0.30 / 0.20 grip, 0.75 / 1.5 drag and -22% dirt: the traps took away too much traction.)
- Simulate to the end: after the player's flag (driver modes), ENTER calls the race at once (`RaceManager.simulate_to_end`); cars still running are classified from their pace (`_classify_running`: 65% last lap, 35% race average). Test hook `--sim-end`.
- Live set-up calls (`RaceEngineer._live_setup_call`, `Advice.live_call`): at each lap line, once 25 s of telemetry have built up since the last look, the engineer names the main symptom and one fix (max 3 calls a race, one per setting). Cockpit settings (brake bias, diff, brake pressure) change at once with [N]; wings/bars are queued and done in the next pit stop. Engineer judgment can still send you the wrong way. Test hook `--accept-setup`.
- Driver profile (career and karting): age (`Career.start_age`, 16 for karting graduates, 17 otherwise), potential as an academy rates it, contract, sponsor, totals. Career actions: media day and fan event (per round), personal sponsor (paid every race), pay rise and lead-driver status (per season). Karting: local paper (per round), family budget (per season).
- Academy offers (`Academy.outlook`): prestige (Elite 90 .. Modest 45), the scouts' potential range (tighter for prestigious academies), verdict, where you'd be placed, the F3 > F2 > F1 pathway, development and funding, juniors you'd compete with. Karting academy members get their academy's F3 team among the graduation offers.
- Principal academy prestige (`ManagerCareer.prestige`): drifts 15% per round towards 18 + 9 x facility level + 28 x academy drivers' junior-series form + 5 per graduate racing (max 4) + 0.12 x reputation. Academy drivers race their own junior series each round (`_academy_round`) and move up a category after a 60-point season. Training facility (5 levels) costs money and upkeep, speeds development (x1 + 0.15/level per round) and adds prestige; prestige adds (p - 50) / 220 to signing chances and warms prospects each round.
- AI pace: `AiDriver.GRIP_FRACTION` 0.98 (was 0.78) and wet margin 1 - 0.15 x wetness (was 0.3). Measured with `--selftest --bot` on the Academy Ring: before, the AI lapped ~29-30 s dry / ~36 s storm against the bot's 25.7 / 28.7 s; after, ~26.5-27.5 s dry / ~31-33 s storm with no AI off-tracks in the dry. A_BRAKE 16 was tried and put AI cars off, so it stays 14. Junior field `ai_skill` 0.89 + 0.12 x skill/100 (was 0.84 + 0.15, capped 0.99).
- Difficulty (Settings): Easy / Medium / Hard / Pro / Legend scale the rivals' grip budget (`Game.DIFF_GRIP` 0.86 .. 1.035, `AiDriver.difficulty`) and Legend adds 1.5% power. Adaptive AI (`RaceManager._adapt_after_lap`) moves the rivals' grip up to -7% / +5% towards the player's clean laps (compared with the middle of the field). Test hooks `--difficulty=N`, `--adaptive`.
- AI racecraft (`AiDriver._racecraft`): one decision per corner. Close behind a car (gap < 14 m + closing speed) an AI may attack: move to the inside and brake 0-7% later (`aggression`, more against a personal `rival`). With a car on its gearbox it covers the inside once (no weaving), and under pressure it can make a mistake (in 8% too fast). Karting peers bring their trait as aggression (hotheads 0.95, friendly 0.35); rivals (relationship <= -25) attack the player hardest.
- Overtaking aids (`RaceManager.overtake_mode`): DRS in F1/F2/quick races - zones on the two longest straights (>= 140 m), detection within 1.0 s of the car ahead, -22% drag and -18% rear downforce until the driver brakes; off for the first 20 s, under the safety car and in the wet. Push-to-pass in F3: laps+1 uses (3..10) of 5 s (+10% power) with an 8 s cool-down, [Space]; the AI uses it on straights to attack or defend. Karts and solo sessions have neither. A pass counts (`overtake` signal) once held for 1 s with neither car pitting in the last 8 s.
- Track evolution: rubber 0..1 builds with cars running (+2.5% grip in the dry at 1.0), rain washes it off; career races start at 0.7 (practice and qualifying laid it down), sprints at 0.5. After rain the racing line dries first (`dry_line`): slicks get up to half the missing grip back on it, wets run hotter there.
- Temperatures: tyres have front and rear axle temperatures (braking/turn-in heat the front, traction the rear), shown in degrees C; F1/F2 fit pre-heated tyres at stops (blankets), F3 and karts fit them cold. Brake discs heat with braking at speed and cool in clean air (55% less in the tow); above 950 C they fade (down to 60% torque). The engineer warns about fading brakes, cold tyres, hot rears and the dry line.
- Text commentary (`Commentary`, HUD left): starts, passes (with DRS / push-to-pass), stops, fastest laps, incidents, penalties, last lap, the finish.
- Weekend formats (driver career): F3 and F2 run a sprint (60% distance, top 8 reversed, no stop, points 10-8-6-5-4-3-2-1) before the feature race; one point for the fastest lap if it finishes in the points.
- Parts: two engines and two gearboxes a season (lives 2.4 / 2.8 races, sprints count half); a part past the allocation costs 5 / 3 grid places. Wear raises the failure chance (`Career.car_reliability` 0.35 .. 1.75). Fresh parts can be fitted early in the garage.
- Team-mate battles: race and qualifying head-to-head per season (kept in the history), team-mate relationship, a season achievement for beating them.
- Post-race interviews (`Interview`): one question from how the race went (win, DNF, penalty, team-mate ahead, better or worse than expected); diplomatic / blunt / fiery answers move rapport, crew chemistry, reputation, fans and the team-mate relationship.
- Fans grow with results (more in F1 and with reputation) and help sponsor chances and value. Agents (5% / 8% / 12% of salary) raise offer reach, salaries, negotiation leverage and sponsor deals. 22 achievements (`Achievements`), karting ones carried into F3.
- Driver world (`Career.world`): every seat in F3, F2 and F1 has a driver who ages, develops (fast to 25, flat to 31, declining after), retires (F1 from 32, juniors who don't progress), is promoted (top 3 of the series below take vacancies or push out the weakest), changes teams (when much better than the car) or is replaced by a rookie. The moves are in `market_log` and the season review. You age too: from 31 the rating drops 0.5 x (age - 30) a season; retire from the profile any time, forced at 40, into the Hall of Fame (`HallOfFame`, user://hall_of_fame.json).
- Principal: rivals bring upgrades during the season (18-33% chance each round, more late on); next year's car can take 0-75% of the effort (slows this year's projects, banked as research at the season start); a budget cap (2.4 x the upgrade budget per season) covers research and the academy facility; wind-tunnel time is 85% for last year's champions to 109% for the last team. Rivals try to poach your best staff (match or let them go) and you can poach theirs (salary premium + compensation).
- Save slots (`SaveSlots`, 3 per career type; slot 1 keeps the original file names), key remapping (`Keybinds`, user://keys.cfg; gamepad unchanged), replays (`Replay`: 10 Hz recording of every car, F3 after the race, F4 next highlight, F6 speed), time trial with medals against the racing-line reference and challenge scenarios (`TimeTrials`, user://records.cfg), a podium ceremony (6 s before the classification) and an end-of-season review (wins, average finish, head-to-head, fans, achievements, the market).
- Graphics: `CarModel` builds each car from lofted monocoque and sidepods, multi-element wings, halo, helmet and visor, suspension arms and lathe-turned tyres with spoked rims (~5k triangles; meshes shared, materials per team). The visual road has ten lateral strips with a crown, tarmac noise and rubbered lanes; kerbs are raised wedges; grass is mown in bands. Collision still uses the simple road mesh.

### Qualifying, damage, flags and polish (v1.0)

- Driver-career qualifying: a race-week session (`mode: qualifying`): three timed laps alone on softs. A hidden reference car (your car spec, driven by the AI, no collisions, not drawn) sets the benchmark lap; the field's times are that lap +/- 0.06% per point of pace plus noise, and the result becomes the race grid (`Career.apply_quali`, `quali_grid`).
- Part damage (`RaceManager.damage_part`): front wing, rear wing, floor, suspension, tyre puncture. Aero is reduced per part (`Car.dmg_*`: wings -55% of their axle's downforce, floor -35%), bent suspension pulls the car to one side, the sum feeds grip and pit time. The human's hits are found from sudden speed loss next to a car (the other car's side decides the part); fast gravel/sand adds floor damage; AI cars have random incidents (wing damage, spin, crash). The engineer names the part, severity and consequence; the tyre panel shows FW/RW/FL/SU; [G] lists damage. A pit stop repairs everything.
- Flags: a stopped car creates a yellow sector (AI cars slow down through it, the banner and the engineer warn the player). Crashes and engine failures often (80%) bring out the safety car (max 2 per race): a yellow car leads the queue at 130 km/h, AI cars close up behind it and may pit cheaply, the player gets +5 s for more than 1.5x the limit for 2.5 s. It comes in after 38-60 s and the leader crossing the line shows green. Marshals move stopped cars off the track after 20 s. Red flags are not implemented.
- Polish: master volume, graphics quality, fullscreen and race length in a Settings screen (saved), a "How to play" guide shown on first launch, window title forced to "Apex Academy" at start-up (no "(DEBUG)").

### F1 academies (v1.1)

- `scripts/career/academy.gd`: five academies (one per F1 team) with development speed 1.55 / 1.42 / 1.30 / 1.20 / 1.12, a stipend per race and a "demand" a scout needs to see; objectives (finish P-n, beat a named driver, pace within x% of the field's fastest lap, lap consistency, no penalty), the scout's impression score (results vs expectation, pace vs field, penalties, consistency) and the prospect generator.
- Driver career: a new start option, "Independent entry" (no team salary, prize money only). From the third race on, a scout may attend your race (chance rises with reputation; the academy tier follows your reputation: top academies only notice reputations around 60-80). He stays 1-2 race days; the average impression decides: well above the academy's demand = a firm offer (stands 6 weeks, you choose when), a little below = a conditional offer with 1-3 objectives to meet all in one race within 3 races (a bigger gap means more objectives), clearly below = nothing. Works while you have a team too (F3/F2 only). Membership multiplies positive rating growth and simulator training by the academy's development factor, adds +0.35 x (factor - 1) rating per race and a stipend, and the academy's feeder team makes you an "Academy graduate" offer at season end.
- Principal career: eight prospects (age 15-19) with true potential hidden behind an estimate that narrows as they are scouted (twice as fast on your watch list, faster with a hired Talent Scout, who joins the staff screen). Watching raises a prospect's interest. Offer a place: chance shown (interest, reputation, board trust, rival academies), signing fee, 2-4 places (reputation 50 and the driver simulator add places). Academy drivers cost a stipend per race and grow each season (faster with a coach); promote one into a race seat on a cheap contract. At season end rivals sign some prospects, 20-year-olds become free agents and new ones appear.
- `tools/academy_check.gd` prints scout/offer statistics for strong, average and weak drivers, checks the objectives, the signing chance, promotion and save/load.

### Pit wall, strategy meetings and changing weather (v1.2)

- **Weather changes during a race** (`WeatherSystem.forecast`, `transition_to`): the config carries `weather_changes` [{at, type}] where `at` is the
  share of the race the leader has covered. Rain arrives over ~45 s (grip and wetness blend, sky, fog and rain density follow), drying takes ~80 s.
  `make_forecast` rolls them: 35% of principal-career rounds, 30% of driver-career rounds, quick races on "Random (may change)" or "Changeable".
  `forecast_text` is shown in the weekend screens; the engineer warns on the radio about a lap before. Test hooks: `--rain-at=<share>`, `--dry-at=<share>`.
- **Strategy meeting** (`StrategyAdvisor.suggest`): the engineer (tyre life from RACE_WEAR, his judgment adds error), the driver coach (how hard this
  driver is on his tyres, the opening pace) and the driver (big egos want softs, cautious ones hards; honoured if it costs < ~1.2% of the race, always
  after a granted "own strategy" request) are combined into one plan: start tyre, stops (lap + tyre), opening pace. Weather forecasts split the race into
  wet/dry phases with a stop at each crossover. Tyre model: wear is scaled per race (`RaceManager.wear_scale`), so a set uses about the same share of its
  life over any race length - measured soft 1.4 / medium 0.9 / hard 0.58 sets per race; lap time ~ grip^-0.14 (fresh softs ~1% quicker than hards).
  Principal career: after qualifying come the car set-up and the strategy meeting (use the plan / start on its tyres but call the stops / no plan).
  Quick Team Principal races: the setup screen leads to the same strategy meeting (`Menu._show_tp_strategy`, plans from `Game.tp_config` /
  `Game.plan_tp_grid`) before the race; the race then starts as normal.
- **Automatic strategy** (`RaceManager._tp_auto_pit`, AUTO on the pit wall): planned stops, a stop for wets once wetness >= 0.45 (slicks below 0.36 when
  drying), damage >= 30%, tyres past 84%, a cheap stop under the safety car. A weather/damage stop drops the rest of the dry plan and the car runs to the
  flag on a set that lasts (`tyre_for_stint`). With AUTO off the next set still follows the conditions (wets in the rain) unless you picked one; a stop
  already called in the dry turns into a stop for wets if the rain comes first - for every car, the human driver's and the AI's included.
- **Pit wall for the mouse** (`TpPanel`): every call is a button - take a car, BOX, next set S/M/H/W, SAVE/STD/PUSH/TARGETS, AUTO STRATEGY, APPEAL, team
  orders, inside/outside line, strategy card, camera, help. Keys still work (tooltips; [Q]/[F] accept/decline the oldest request).
- **Swap order**: the car ahead pulls off the racing line and lifts when its teammate is within 60 m behind; once the teammate is
  ~24 m clear (or after 90 s) both cars go back to a free race on their own. A swap also clears any hold / protect order. Test hook: `--swap-test`.
- **The radio** (`PitWallComms`): drivers ask for wets / slicks / a stop / to stay out / to push / to be let past a slower teammate, from what they feel
  (a weaker driver notices the rain later). Each request waits 15 s for ACCEPT / DECLINE (no answer = no). The engineer suggests small in-race tweaks;
  each driver decides (teamwork, ego, morale, engineer quality; a skilled driver often refuses a change that is actually bad) and reports back - a bad
  change is undone if he notices. A refusal can be overruled (INSIST). In the principal career yes/no answers move morale after the race.
- **Penalty appeals**: every penalty except the compound rule can be appealed; odds by offence (track limits 18% .. forcing a car off 46%) plus the case's own
  strength (+/-15%), shown on the button. The stewards rule ~22 s later (or at the flag); upheld = time and licence points back, board +0.5; rejected = a fine
  (4% of a race's sponsor money). New offences for every car: forcing a rival off in a close fight, unsafe release (4% of stops). Contact penalties now only
  apply to a human driving (AI cars ghost through each other).
- **Car set-up suggestions** (principal career, `ManagerCareer.setup_suggestions`): 2-3 ideas per car per weekend with a hidden true effect (a better engineer
  is right more often). Each driver accepts or refuses with a reason; INSIST costs morale (more for big egos). The result (+/- up to 3% grip) feeds the race,
  qualifying and simulated races; the race report says whose call was right.
- **Drivers' requests between races** (`driver_requests`, on the hub): research the weak area of the car, number-one status (+chemistry, the teammate sulks),
  a contract extension, choosing their own tyres next race, extra simulator days. Accept = the action + morale; decline = morale, more for big egos; ignored
  for two rounds = they feel ignored.
- `tools/strategy_check.gd` prints plans per circuit/length, driver wishes, weather plans, forecast odds, set-up decision rates, requests and save/load.

### Karting years, driver-career orders, contact and sound (v1.3)

- **Junior career** (`JuniorCareer`, scripts/career/junior.gd; menu "Start karting at nine"): ages 9-15 through cadet karts (9-11),
  junior karts (12-13), senior karts (14) and Formula 4 (15), each at club / national / international level (top three moves you
  up a level; a new class drops you one). Eight skills (braking, cornering, racecraft, consistency, wet, tyre care, fitness,
  mental) grow from weekly activities (two per week, two weeks between race weekends): drills, coaching, wet track days,
  fitness, a sports psychologist, simulator evenings, open tests in front of scouts, sponsor hunting, rest. Gains shrink near
  your hidden potential, grow when young, rested, motivated and coached (academy dev multiplier). Money: a family budget each
  year, race-weekend costs (free in an academy), sponsors. Race weekends are played (karts: low power, no wings, no pit stops,
  `no_pits`) or simulated from the skills. The kids finishing next to you become peers with a trait and a relationship (friends
  train with you; hotheads turn into rivals). Academy scouts (from age 10, offers from 11) build interest at races and open
  tests; members get coaching, free racing and camps with the other academy kids. At sixteen: F3 offers by reputation/academy;
  `graduate()` makes the Career (rating from skills, reputation, academy, money) and the best peers appear in the F3/F2/F1 fields
  as they climb (`Career.peers`). Test hooks: `--junior-test` (a whole career through the screens), `--junior-race`.
- **Driver-career orders** are accepted unless refused: [U] or REFUSE within 10 s, [Y] / COPY accepts at once. Penalties can be
  appealed by the driver too ([F] / APPEAL; a won appeal adds reputation, a lost one is a small fine). The engineer warns about
  forecast weather changes about a lap ahead, and the strategy meeting shows the engineer and coach's plan ("Use their plan").
- **Contact for everyone**: AI cars collide with each other (they used to ghost). Ghosts only in the pit lane, after the flag,
  when out, and for 2.5 s after a reset (`RaceEntry.ghost_t`, `Car.set_ghost`). The AI gives room to a car alongside.
- **Swap order** ends on its own: back to a free race once the teammate is clear (see above).
- **Sound**: buses Master > Music / Race (Settings: music volume, race sounds, music during races off/quiet/louder). Engine:
  three detuned layers across the rev range plus an on-throttle rasp, overrun pops on lift-off, downshift blips, the rev
  limiter, a turbo whine; kerb rumble; crowd near the start/finish straight with cheers for overtakes and the flag; the wind
  drifts instead of hissing flat. `MusicPlayer` (under the Game autoload) renders a lobby track and a race track as 8-bar
  sections on worker threads (~7-10 s) and plays them in a changing order. Any sound or track can be replaced by a recording:
  res://audio/<name>.ogg (e.g. engine_mid, crowd, music_lobby, music_race) - `SoundBank.override`.
- **Recorded music** (audio/, all CC0, see audio/CREDITS.md): Vintage Menu (iamoneabe) in the menus, Pure Raceway (MintoDog) in
  races and its "climax" version from the leader's final lap (`music_race_final`; without that file the race track carries on).
  Levels set with a fixed gain from measured loudness (about -18 LUFS). No CC0 racing-engine, crowd or tyre recordings worth using
  were found (OpenGameArt's CC0 engine loops are a road car at idle; the good crowd and tyre sets are CC-BY), so those stay generated.

### Qualifying timesheet, team strategy and chemistry, classification (v1.3.1)

- **Classification**: when the race is called (everyone has had `RaceManager.call_after` = 45 s after the player's flag), cars
  still running are classified where they are on track with an estimated finish time (`_classify_running`), so they score
  points. Before this, winning by a big margin left the whole field without points. Test hook: `--call-early`.
- **Driver-career qualifying**: the other drivers post up to three laps each at random moments of the session (from the hidden
  reference car's pace, only once it has a lap in these conditions); a live timesheet (`QualiBoard`) replaces the tower, and those
  times are the grid (`Career.apply_quali(best, ref, rival_times)`, `quali_rows`; the hub's "see the timesheet" screen).
  `tools/quali_grid_check.gd` checks the grid follows the sheet. Test hook: `--quali-shot=<dir>`.
- **Team strategy on the radio** (`RaceEngineer._strategy_check`, `_judge_stop`): the agreed plan (start tyre, each stop: lap
  within one and the planned tyre, pace calls) or, without one, the team's own stop call. A strategy check every two laps,
  an immediate call when a stop is skipped or off plan, a summary at the flag; rain excuses the stops after it.
- **Team chemistry** (`Career.chemistry`, 0..100, hub + results panel): kept strategy calls build it ((share - 0.6) x 14, +2 for
  a clean sheet), principal calls followed / refused +2 / -3. It speeds or slows your pit crew (`crew_mult`, 0.92..1.08 via the
  spec's `pit_mult`) and adds a little to your say in the strategy meeting. `tools/chem_check.gd`. Test hooks: `--with-plan`,
  `--force-dry`, `--radio-log`.
