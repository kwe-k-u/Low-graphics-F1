# Recorded audio

Files in this folder replace the game's generated sounds and music (see `SoundBank.override`). Everything here is
public domain (CC0); credit is not required but given anyway.

| File | Original | Author | Licence | Source | Changes |
| --- | --- | --- | --- | --- | --- |
| `music_lobby.ogg` | Vintage Menu (`vintage_menu.mp3`) | iamoneabe | CC0 | https://opengameart.org/content/vintage-menu | -4 dB, re-encoded to Ogg Vorbis q4 |
| `music_race.ogg` | Pure Raceway (`pure_raceway_bpm160.ogg`) | MintoDog | CC0 | https://opengameart.org/content/pure-raceway | -6 dB, re-encoded to Ogg Vorbis q4 |
| `music_race_final.ogg` | Pure Raceway - Climax (`pure_raceway_climax_bpm175.ogg`) | MintoDog | CC0 | https://opengameart.org/content/pure-raceway | -6 dB, re-encoded to Ogg Vorbis q4; plays on the final lap |

Downloaded 2026-11-10. Licences checked on each OpenGameArt page that day.

To add more: drop `<name>.ogg` (or .wav / .mp3) here, where `<name>` is one of the race sounds in `RaceAudio.setup`
(e.g. `engine_mid`, `crowd`, `cheer`, `squeal`, `kerb`) or `music_lobby` / `music_race` / `music_race_final`, and add a row above.
