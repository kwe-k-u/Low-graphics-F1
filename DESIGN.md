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

## Architecture notes
- `Car` is driver-agnostic: player, AI and (later) replay playback all feed the same three inputs.
- `Track` builds the road from a `Curve3D`; its baked samples double as the AI racing line and lap progress.
- `WeatherSystem` owns sky/rain and publishes `grip` (what slicks get) and `wetness`; `TyreState.grip_multiplier` combines them.
- `RaceManager` runs the pit state machine (`RaceEntry.Pit`); `AiDriver` drives any car through it, including the player's.
- Career data (drivers, teams, contracts, series) -> custom `Resource` classes, saved with `ResourceSaver`.

## Contract negotiation (milestone 5 sketch)
Offers arrive from teams based on reputation, recent results and market. Negotiate: salary, length, role
(No.1/No.2), performance clauses, release clause. Team morale and the budget cap constrain what AI teams offer.
