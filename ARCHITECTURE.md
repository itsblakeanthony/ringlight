# RingLight architecture

What RingLight is built from, how its parts fit together, and the decisions behind them. Update this file when one of those decisions changes. Design decisions are in `design/DECISIONS.md`.

## Stack

| Part | What | Why |
|---|---|---|
| Language | C# 5 | The newest version the compiler built into Windows understands, so nothing needs installing |
| Framework | .NET Framework 4.8 (Windows Forms and GDI+) | Part of every Windows 10 and 11 PC |
| Build | `build.cmd` runs Windows' own `csc.exe` | One double-click, no tools to install |
| Releases | A `v*` tag runs `.github/workflows/release.yml`: Visual Studio's C# compiler on GitHub's Windows, held to C# 5, builds a deterministic `RingLight.exe` once and attaches it to a GitHub release (see `RELEASING.md`) | SmartScreen trusts a file by its exact bytes, so each version is built once and never replaced |
| Two versions | `exe` branch: `RingLight.exe` built from `RingLight.cs` and `Program.cs`. `cmd` branch: `RingLight.ps1` holds the same `RingLight.cs` code and compiles it at start-up | Many work PCs block unknown `.exe` files but allow scripts |
| Database | None. Settings are one text file, `%APPDATA%\RingLight\settings.ini`, written safely (a new file, then swapped in) | A handful of settings; nothing to install or migrate |
| Network | None. RingLight makes no network calls | Privacy, and nothing to break |
| Accounts and sign-in | None | Nothing is stored about anyone |
| Windows features used | Layered windows (the ring, pill and card), the notification area icon, a global hotkey, Media Foundation's camera activity report (it never opens the camera), the light sensor, DDC/CI and WMI for screen brightness, the Run key for Start with Windows | Each is built into Windows |
| Design kit | `design/tokens.json`, turned into a `Kit` class inside `RingLight.cs` by `node design/kit.mjs --write` | One place for every colour and size, ready for a Swift version later |
| Tests | `node design/kit.mjs` (the kit check), `node design/kit.test.mjs` (tests of the check), `RingLight.exe -Test <folder>` (tests of the controls card). All run on every push to GitHub; the app tests run under Mono there, standing in for Windows | Builds are checked automatically, not from memory |

## How the program is put together

All of it is in `RingLight.cs`, apart from the entry point in `Program.cs`.

| Piece | Classes | Job |
|---|---|---|
| Start-up | `Program` | Reads the command line (`-Quit`, `-Status`, `-Preview`, `-Test`, `-SelfTest`, ...) and starts `App`. Only one copy runs: starting it again opens the controls of the one already running |
| The app | `App` | Owns the settings and every window. A timer (`Tick`) checks the camera, schedule, screens and pointer, and keeps the windows up to date |
| The light | `RingWindow`, `RingRenderer`, `Tint` | Draws the band of light round the screen edge, its colour and the fade round the pointer |
| The sun pill | `HandleWindow` | Opens the controls; can be dragged along the top band |
| The controls card | `PanelWindow` | Lays out and draws the controls in one pass (`Compose`), records where each can be clicked (`hits`) and where the keyboard can stop (`stops`), and reports clicks and slider moves back to `App` |
| Shared drawing | `LayeredWindow`, `Gfx`, `Kit` | Per-pixel see-through windows, icons, and the design kit's values |
| When to turn on | `CameraWatch`, `LightWatch`, `Sun`, `Place` | Camera in use, room light level, sunset and sunrise for the PC's location |
| Screen brightness boost | `Booster`, `Ddc`, `Wmi`, `DisplayInfo` | Raises screen brightness while the light is on, and always puts it back |
| Settings and log | `Settings`, `Log` | `settings.ini` and `error.log` in `%APPDATA%\RingLight` |
| Hotkey | `HotkeyWindow` | Ctrl+Alt+L, or the one in the settings |
| Pictures and tests | `Preview`, `Tests`, `SelfTest` | Sample pictures of every state, the automatic tests, and a timed run on a real screen |

## Settings (the data model)

One `settings.ini`, `name=value` per line. It holds:

- whether the light is on
- automatic or manual mode, and the schedule (always, in low light, sunset to sunrise, set hours) with its lux level, margin or hours
- brightness, colour and dim
- Recede, Hide from screen sharing, Boost, Start with Windows
- the screen in use and where the pill sits
- the hotkey
- an optional exact location
- what Boost changed, so it can be put back after a crash

A file that can't be read is left alone for that session rather than overwritten.

## Key decisions

- One source file for both versions, in C# 5, so the `exe` and `cmd` branches behave identically.
- No network, no camera access (only Windows' report of whether a camera is in use), no administrator rights.
- The controls card follows Windows' dark or light setting, its contrast themes and its Text size setting. These were decided on 4 December 2026, version 0.3.0.
- Every colour, size and font the app draws comes from the design kit, enforced by the kit check.
