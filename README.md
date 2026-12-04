# RingLight

A ring of light around your screen that lights your face on video calls, for Windows 10 and 11. It is modelled on the Edge Light effect in macOS. Nothing is installed and no administrator rights are needed.

This is the **exe version**: a single `RingLight.exe` that sits in the notification area, in the manner of small tools such as Caffeine. This branch holds the source and a one-click build script; no built `.exe` is committed. Built copies are published under [Releases](https://github.com/itsblakeanthony/ringlight/releases): the newest is always at [releases/latest/download/RingLight.exe](https://github.com/itsblakeanthony/ringlight/releases/latest/download/RingLight.exe). A script version, which runs on many PCs that block unknown `.exe` files, is on the `cmd` branch.

## Download it

Download `RingLight.exe` from the newest [release](https://github.com/itsblakeanthony/ringlight/releases/latest). It is built by GitHub from this source, and each release lists the file's SHA256. How releases are made, and why they are few, is in `RELEASING.md`.

## Build it

Double-click `build.cmd`. If it came in a ZIP, extract the whole ZIP first.

It uses the C# compiler that is part of Windows (.NET Framework 4.8), so there is nothing to install. It produces `RingLight.exe` next to it. That one file is the whole program: copy it anywhere and double-click it.

The first time, Windows may ask whether to run `build.cmd`, as a file that came from the internet. Choose **Run**, or **More info** and then **Run anyway**. To build again later, quit RingLight first: Windows will not replace a program that is running.

A freshly built `.exe` is unsigned. Windows may warn about a `RingLight.exe` that was downloaded or copied from another PC (**More info**, then **Run anyway**), and managed work PCs often block unsigned programs outright. If that happens, use the `cmd` branch, which is the same program as a script.

## What is in this branch

| File | What it is |
|---|---|
| `RingLight.cs` | The program. It is the same source that the script version compiles at start-up, so the two versions behave identically |
| `Program.cs` | The entry point: reads the command line and starts the program |
| `app.manifest` | Tells Windows the program works in real pixels on every screen and needs no administrator rights |
| `RingLight.ico` | The icon |
| `build.cmd` | Builds `RingLight.exe` |
| `RELEASING.md` | How a release of `RingLight.exe` is built and published |
| `CHANGELOG.md` | What changed in each version. This is version 0.3.0 |
| `ARCHITECTURE.md` | What RingLight is built from and how its parts fit together |
| `DESIGN.md` and `design/` | The design kit: every colour, size and part the app draws, the check that keeps the app inside it, and the check's own tests |

The source is C# 5 on purpose. That is the newest version the compiler built into Windows understands, and it is what lets the same file run as a script on the `cmd` branch.

## Use it

| To do this | Do this |
|---|---|
| Start it | Double-click `RingLight.exe`. A soft white ring appears around your main screen |
| Open the controls | Click the small sun pill on the top of the ring, or the ring icon in the notification area (it may be under the `^` arrow), or run `RingLight.exe` again |
| Turn the light on or off | Press Ctrl+Alt+L, or use the switch at the top of the controls |
| Reach something under the ring | Point at it. The light fades away around the pointer, and clicks pass straight through |
| Move the pill out of the way | Drag it along the top of the ring |
| Use the controls from the keyboard | Tab or the arrow keys move between them, Space or Enter chooses, the left and right arrow keys move a slider, Esc closes them |
| Quit | Open the controls and choose **Quit** |

## The controls

- The **first slider**, with the sun icon, is brightness. It makes the ring wider or narrower: a wider ring puts more light on your face.
- The **second slider** is colour, from warm on the left to cool on the right.
- **Turn Edge Light On**
  - **Automatically**: it comes on while a camera is in use and goes off when the camera stops.
  - **Manually**: you switch it on and off.
- **Schedule** is there when **Automatically** is chosen. It limits when a camera switches the light on. The row shows the present choice; click it to open the list.
  - **Always**: whenever a camera is in use.
  - **In low light**: only when the room is dim. This needs a PC with an ambient light sensor and is not offered otherwise. If the sensor stops answering, sunset times are used until it answers again.
  - **Sunset to sunrise**: only when it is dark outside. It starts a little early and ends a little late, 30 minutes by default.
  - **Set hours**: only between two times you choose.
- **More options**
  - **Dim rest of screen** darkens everything inside the ring so that the ring stands out.
  - **Boost screen brightness** raises the screen to full brightness while the light is on and puts it back afterwards. It works on screens that accept brightness commands from the PC.
  - **Recede from pointer** is the fading around the pointer.
  - **Hide from screen sharing** keeps the ring out of screen shares, recordings and screenshots. It is on by default, so a screenshot will not show the ring unless you turn this off.
  - **Start with Windows**.
  - **Screen**, when more than one screen is connected: click it to move the ring to the next screen.

To change a time or amount shown between two small arrows, click an arrow or roll the mouse wheel over it.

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

`RingLight.exe` takes these switches. In a Command Prompt or PowerShell window opened in its folder, for example: `.\RingLight.exe -Status`

| Switch | What it does |
|---|---|
| `-Status` | Opens a short report of what RingLight is doing and why: mode, schedule, sunset times, camera state |
| `-Quit` | Asks the running copy to shut down cleanly |
| `-Preview <folder>` | Saves sample pictures of the ring and the controls to a folder, without showing anything on screen |
| `-SelfTest <folder>` | Shows the ring on a blank backdrop for a few seconds and records timings |

Errors, if there are any, are written to `%APPDATA%\RingLight\error.log`.

## Requirements

Windows 11, or Windows 10 version 2004 or later, with .NET Framework 4.8, which is part of Windows.

**Automatically** relies on Windows reporting which cameras are in use. On a PC whose Windows does not provide that, RingLight says so and stays in manual mode.

## Status

The exe build compiles cleanly but **has not been run**: it was written on a PC that blocks unsigned programs. The program itself is the same source as the script version on the `cmd` branch, which is tested on Windows 11 with two screens at different scaling. Only `Program.cs`, the manifest and the icon are specific to this branch.

In the shared program, automatic mode's switching, schedules and timings were tested by giving it a pretend "camera in use" signal and a pretend light sensor. These have not been tested:

- Windows 10: only Windows 11 has been tried
- a real light sensor, for the **In low light** schedule: the test PC has none
- a real camera switching the light. The camera watch starts and correctly reports that no camera is in use; it has not been seen reporting one that is
- **Boost screen brightness** changing a screen (reading the screen's brightness works)

## Licence

RingLight is free and open source under the [MIT licence](LICENSE). Help, privacy and terms: [liquidimpulselabs.com/ringlight.html](https://liquidimpulselabs.com/ringlight.html).

Not affiliated with Apple.
