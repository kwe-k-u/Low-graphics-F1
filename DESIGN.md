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
| 3 | Tyres (compounds, wear, temperature) + pit stops | **done** (damage still to do) |
| 3b | Realistic handling, F1-style HUD, audio, race engineer, turn map | **done** |
| 4 | More circuits (track `Resource`s), qualifying / race weekend flow | |
| 5 | Career: series ladder, points, contract offers and negotiation UI | |
| 6 | Team Principal mode: pit wall UI, strategy, radio orders, car upgrades | |
| 7 | Polish: real car/track art, audio, replays, menus, save games | |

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

## Dev tools
`godot --path . -- <flags>`: `--selftest` (all-AI race then quit), `--solo`, `--storm`, `--storm-at=<s>`, `--shots=<dir>` (screenshot tour),
`--quality=0..2`, `--bench`, `--mute`, `--ai-debug`. Headless handling rig: `godot --headless --path . tools/handling_test.tscn`.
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
