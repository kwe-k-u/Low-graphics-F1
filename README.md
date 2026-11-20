# Apex Academy

A 3D single-seater racing game made with Godot 4.7 (GDScript). You can race as the driver, starting in karts at nine and working up
through F4, F3 and F2 to F1. Or you can run a team from the pit wall as Team Principal. Both modes use the same race
simulation: tyres and pit stops, changing weather, damage, safety cars, team orders and a race engineer on the radio.

The design notes, tuning numbers and history of each feature are in [DESIGN.md](DESIGN.md).

## Modes

| Menu entry | What it is |
| --- | --- |
| **New career → Start karting at nine** | Junior career, ages 9-15. You progress through cadet, junior and senior karts, then Formula 4, at club, national and international level. Each week you train eight skills, then race (played or simulated). On the way you meet other kids who become friends or rivals, get scouted into an academy and manage the family budget. At sixteen you graduate into F3. |
| **New career** (F3 / independent entry) | Driver career from F3 to F1. Each race week has a development week, practice with a ghost lap, qualifying against a live timesheet and the race. You earn points, money, reputation, team chemistry and rapport with the principal. You agree a strategy with the team and follow it or refuse their calls, F1 academy scouts may make you offers, and you negotiate contracts each season. |
| **New manager career** | Own an F2 or F1 team. You handle the budget, sponsors, research tree, driver market and academy prospects, and the board's targets. On race day you can run the pit wall or simulate the race. |
| **Quick race** | One race at any circuit with your own set-up. |
| **Team Principal - single race** | One race from the pit wall: a strategy meeting first, then stops, tyres, pace, team orders, radio requests and appeals. |
| **Car setup / Settings / How to play** | Car set-up (brakes, wings, gearing, diff, anti-roll bars, steering, assists); settings for volume, music, graphics, fullscreen and race length; and the in-game guide. |

Circuits: six fictional ones (Academy Ring, Harbour Grand Prix, Mountain Pass, Desert Speedway, Forest Park, Night City Circuit)
and five real outlines (Monza, Silverstone, Spa-Francorchamps, Interlagos, Albert Park). The real outlines are at about half scale and were simplified from memory.

## Controls

Driving (press **H** in a race for the full sheet):

| Key | Action | Key | Action |
| --- | --- | --- | --- |
| W / S | Throttle / brake (reverse at a stop) | P | Request a pit stop |
| A / D | Steer | 1-4 / T | Next tyre set (on the grid: the start set) |
| C | Camera | G | Strategy card from the engineer |
| R | Reset to track | Y / U | Copy now / refuse the principal's call (accepted after 10 s) |
| L | Racing line | F | Appeal a penalty |
| E | Cycle weather | X | After your race: watch other cars |
| [ / ] | Brake bias | Tab / Esc | Car setup / pause |
| H / M / F2 | Help / mute / graphics quality | Enter | Continue after a race |

On a gamepad: RT and LT are throttle and brake, the left stick steers, Y changes camera, B pits and D-pad up changes tyres.

On the pit wall (Team Principal), every call is also a button:

| Key | Call |
| --- | --- |
| Click a car / X | Take that car |
| P | Box / cancel |
| Up / Down | Push / conserve |
| Y | Follow the weekend targets |
| O / K / J / I | Hold / swap / protect / free race |
| Z / B | Inside / outside line |
| Q / F | Accept / decline a driver's request |

## Running from source

1. Install [Godot 4.7.2](https://godotengine.org/) (standard, not .NET).
2. Open `project.godot` in the editor and press F5, or run `godot --path .`.

The main scene is `menu.tscn`; a race runs in `main.tscn`. `Game` (`scripts/game_state.gd`) is the autoload that carries the
settings, the active career and the pending race between scenes. Saves and settings go to Godot's `user://` folder
(`%APPDATA%\Godot\app_userdata\Apex Academy` on Windows): `career.json`, `manager.json`, `junior.json`, `setup.cfg` and the prefs.

Layout:

```
scripts/            car, track, AI, race manager, race engineer, weather, HUD, menus
scripts/career/     driver, manager and junior careers, academies, staff, research tree
scripts/ui/         HUD widgets, pit wall, timesheet, results
scripts/audio/      generated sound bank, race audio, music player
audio/              recorded CC0 music (overrides the generated tracks, see audio/CREDITS.md)
tools/              headless checks and simulations
```

## Building the Windows exe

No export templates are needed:

```
godot --headless --path . --export-pack "Windows Desktop" dist/ApexAcademy/ApexAcademy.pck
copy <godot install>\Godot_v4.7.2-stable_win64.exe dist\ApexAcademy\ApexAcademy.exe
copy audio\CREDITS.md dist\ApexAcademy\AUDIO_CREDITS.md
```

Godot runs the `.pck` that sits next to an exe of the same name. `dist/` is not in git. The player guide that ships with the
build is `dist/ApexAcademy/README.txt`.

## Testing

Pass options to the game after `--`. Add `--headless --fixed-fps 120` to run a race faster than real time with no window:

```
godot --headless --path . --fixed-fps 120 -- --selftest              # an all-AI race, then quit
godot --headless --path . --fixed-fps 120 -- --bot --solo --circuit=3
godot --path . -- --shots=screenshots/tour                           # screenshot tour
```

Other options: `--solo`, `--storm`, `--rain-at=<share>`, `--dry-at=<share>`, `--quality=0..2`, `--bench`, `--mute`,
`--ai-debug`, `--career-test`, `--junior-test`, `--junior-race`, `--swap-test`, `--reset-sweep`, `--call-early`,
`--menu-shots=<dir>`, `--quali-shot=<dir>`, `--music-test`. DESIGN.md explains each one in its feature's section.
Race audio is not created in headless runs, so test sound with a window and `--mute`.

Headless checks and simulations (`godot --headless --path . -s tools/<name>.gd`; autoloads are not loaded in this mode):

| Tool | Checks |
| --- | --- |
| `career_sim.gd` | Whole driver-career seasons |
| `manager_sim.gd` | Principal-career balance over many seeds and seasons |
| `signing_check.gd`, `negotiation_audit.gd` | Contracts, negotiation odds, signing and firing |
| `academy_check.gd` | Scouts, academy offers and objectives, prospects |
| `strategy_check.gd`, `plan_check.gd` | Strategy plans, weather plans, the strategy meeting |
| `quali_grid_check.gd`, `chem_check.gd` | Qualifying grid and team chemistry |
| `circuit_check.gd` | Circuit layouts are valid (and renders a sheet of them) |
| `track_dump.gd`, `line_dump.gd` | Corners and the racing line |
| `audio_metrics.gd`, `audio_time.gd`, `audio_time2.gd` | Sound levels and sound-bank build time |

Handling rig: `godot --headless --path . tools/handling_test.tscn`.

## Credits

- Car physics were written after the open-source projects [Godot Easy Vehicle Physics](https://github.com/DAShoe1/Godot-Easy-Vehicle-Physics),
  [Shift](https://github.com/kakoiihito/Shift) and [Godot-AdvancedVehicle](https://github.com/Dechode/Godot-AdvancedVehicle).
- Music: *Vintage Menu* by iamoneabe and *Pure Raceway* by MintoDog, both CC0, from OpenGameArt. See [audio/CREDITS.md](audio/CREDITS.md).
  Every other sound is generated in code at startup.
- Real circuit names are used only to identify the layouts. The game has no connection to Formula 1 or any circuit.
