# RingLight

A ring of light around your screen that lights your face on video calls, for Windows 10 and 11. It is modelled on the Edge Light effect in macOS. Nothing is installed and no administrator rights are needed.

This is the **script version**: one PowerShell script and a launcher. It runs on many PCs that block unknown `.exe` files, as managed work laptops often do. The same program as a standalone `.exe` is on the `exe` branch.

## Run it

Double-click `RingLight.cmd`. If it came in a ZIP, extract the whole ZIP first.

A soft white ring appears around your main screen. To stop it, open the controls and choose **Quit**.

A console window may flash for a moment as it starts. After that RingLight runs in the background with no window of its own, only its icon in the notification area.

The first time, Windows may ask whether to run a file that came from the internet. Choose **Run**, or **More info** and then **Run anyway**.

## What is in this branch

| File | What it is |
|---|---|
| `RingLight.cmd` | Double-click to start RingLight |
| `RingLight.ps1` | The program. It holds the same code as `RingLight.cs` and compiles it each time it starts |
| `RingLight.cs` and `Program.cs` | The program's source, the same as on the `exe` branch. `node design/kit.mjs --write` copies `RingLight.cs` into `RingLight.ps1`, and the kit check fails if the two ever differ |
| `CHANGELOG.md` | What changed in each version. This is version 0.3.1 |
| `ARCHITECTURE.md` | What RingLight is built from and how its parts fit together |
| `DESIGN.md` and `design/` | The design kit: every colour, size and part the app draws, the check that keeps the app inside it, and the check's own tests |

## Use it

| To do this | Do this |
|---|---|
| Open the controls | Click the small sun pill on the top of the ring, or the ring icon in the notification area (it may be under the `^` arrow), or run `RingLight.cmd` again |
| Turn the light on or off | Press Ctrl+Alt+L, or use the switch at the top of the controls |
| Reach something under the ring | Point at it. The light fades away around the pointer, and clicks pass straight through |
| Move the pill out of the way | Drag it along the top of the ring |
| Use the controls from the keyboard | Tab or the arrow keys move between them, Space or Enter chooses, the left and right arrow keys move a slider, Esc closes them |
| Quit | Open the controls and choose **Quit** |

## The controls

- The **first slider**, with the sun icon, is brightness. It makes the ring wider or narrower: a wider ring puts more light on your face.
- The **second slider** is colour, from warm on the left to cool on the right.
- **Turn RingLight On**
  - **Automatically**: it comes on while a camera is in use and goes off when the camera stops.
  - **Manually**: you switch it on and off.
- **Schedule** is there when **Automatically** is chosen. It limits when a camera switches the light on. The row shows the present choice; click it to open the list.
  - **Always**: whenever a camera is in use.
  - **In low light**: only when the room is dim. This needs a PC with an ambient light sensor; without one it is greyed out, with the reason beside it. If the sensor stops answering, sunset times are used until it answers again.
  - **Sunset to sunrise**: only when it is dark outside. It starts a little early and ends a little late, 30 minutes by default.
  - **Set hours**: only between two times you choose.
- **More options**
  - **Dim rest of screen** darkens everything inside the ring so that the ring stands out.
  - **Boost screen brightness** raises the screen to full brightness while the light is on and puts it back afterwards. It works on screens that accept brightness commands from the PC.
  - **Recede from pointer** is the fading around the pointer.
  - **Hide from screen sharing** keeps the ring out of screen shares, recordings and screenshots. It is on by default, so a screenshot will not show the ring unless you turn this off.
  - **Start with Windows**.
  - **Screen**, when more than one screen is connected: click it to see your screens, then pick the one for the ring.

To change a time or amount shown between two small arrows, click an arrow or roll the mouse wheel over it. An arrow that can't go any further is greyed out.

Switching by hand still works in automatic mode; the controls then say **On for now** or **Off for now**. It lasts until automatic mode next switches the light itself or a camera stops being used, whichever comes first. So a light switched on by hand with no call in progress stays on until your next call ends.

## Good to know

- Your camera is never opened. "Camera in use" comes from Windows' own report of which cameras are streaming.
- Sunset and sunrise are worked out on the PC, with no internet and no location service. The place is taken from your Windows time zone and the country in your region settings, and the controls show which place that is. For exact times, add your position to the settings file (below).
- A screen cannot make one part of itself brighter than its own white. Brightness, Boost and Dim are the three things that make the light more effective, along with turning the screen's own brightness up.

## Settings file

Settings are kept in `%APPDATA%\RingLight\settings.ini` and are written by the controls. Two things can only be set there. Edit the file while RingLight is not running.

| Line | Meaning |
|---|---|
| `Latitude=51.5074` and `Longitude=-0.1278` | Your position in decimal degrees, for exact sunset and sunrise times. West and south are negative |
| `Hotkey=Ctrl+Shift+F9` | The shortcut that turns the light on and off. The default is `Ctrl+Alt+L`. It must include Ctrl, Alt or Win. Use `None` to have no shortcut |

## Troubleshooting

If RingLight starts but then fails, it writes the reason to `%APPDATA%\RingLight\error.log` and opens that file. If nothing happens at all, Windows did not let the script run: the command below shows its message. Some work PCs block scripts as well as programs, and RingLight cannot run on those.

For the switches below, open a Command Prompt or PowerShell window in this folder and run, for example:

```
powershell -NoProfile -ExecutionPolicy Bypass -File .\RingLight.ps1 -Status
```

| Switch | What it does |
|---|---|
| `-Status` | Prints what RingLight is doing and why: mode, schedule, sunset times, camera state |
| `-Quit` | Asks the running copy to shut down cleanly |
| `-Preview <folder>` | Saves sample pictures of the ring and the controls to a folder, without showing anything on screen |
| `-Test <folder>` | Runs the automatic tests of the controls and writes the results to `tests.txt` in the folder |
| `-SelfTest <folder>` | Shows the ring on a blank backdrop for a few seconds and records timings |

## Requirements

Windows 11, or Windows 10 version 2004 or later. It uses Windows PowerShell 5.1 and .NET Framework 4.8, both of which are part of Windows.

**Automatically** relies on Windows reporting which cameras are in use. On a PC whose Windows does not provide that, RingLight says so and stays in manual mode.

## Status

Tested on Windows 11 with two screens at different scaling. Automatic mode's switching, schedules and timings were tested by giving the program a pretend "camera in use" signal and a pretend light sensor. These have not been tested:

- Windows 10: only Windows 11 has been tried
- a real light sensor, for the **In low light** schedule: the test PC has none
- a real camera switching the light. The camera watch starts and correctly reports that no camera is in use; it has not been seen reporting one that is
- **Boost screen brightness** changing a screen (reading the screen's brightness works)

## Licence

RingLight is free and open source under the [MIT licence](LICENSE). Help, privacy and terms: [liquidimpulselabs.com/ringlight.html](https://liquidimpulselabs.com/ringlight.html).

Not affiliated with Apple.
