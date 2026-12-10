# RingLight design decisions

One line for each design decision, newest last, and why.

- 2026-12-03: One design kit (DESIGN.md, design/tokens.json) for everything RingLight draws. Why: parts were sized and coloured one by one, which gave 8 row heights and two looks for the same job.
- 2026-12-03: Each colour has one job. Why: grey meant both "note" and "can't use", and two greys both meant "off".
- 2026-12-03: The light's colours (warm, cool, glow) are never used on controls. Why: they are the product and the brand; on a switch they would mean nothing.
- 2026-12-03: New color-disabled grey, fainter than notes. Why: a row you can't use looked the same as a hint.
- 2026-12-03: New pressed state for rows, arrows and Quit. Why: nothing showed that a click had landed.
- 2026-12-03: Clickable values are always blue (Schedule now matches Screen). Why: same job, two looks.
- 2026-12-03: All notes 12 px (were 11 and 12). Why: same job, two sizes.
- 2026-12-03: One plain slider size for Brightness and Dim (knob 22 × 15, track 5). Why: same part, two sizes.
- 2026-12-03: Five row heights: 20, 28, 36, 48, 56 (were 20, 28, 30, 34, 36, 38, 40, 48, 58). Why: fewer sizes keep the card even.
- 2026-12-03: One off grey (#4A4A50 dark, #D0D0D6 light) and one line colour for the card edge and dividers. Why: near identical pairs did the same job.
- 2026-12-03: The tray icon on a dark taskbar uses ringlight-glow #FFF0D4 (was #FFE4B0). Why: it now matches the app icon and the website.
- 2026-12-03: Six spacing sizes: 2, 4, 8, 12, 16, 24. Why: today's gaps used 14 different values.
- 2026-12-03: No primary, secondary or cancel buttons in the kit. Why: RingLight has no screen that needs them; Quit is its only button.
- 2026-12-03: Token names ringlight-warm, ringlight-cool and ringlight-glow match the website's. Why: the Liquid Impulse Labs site reads RingLight's colours from them.
- 2026-12-03: Screen is a list of every screen behind a disclosure row inside More options, like Schedule (was: click to jump to the next screen). Why: Blake chose it; you can see every screen and pick one directly.
- 2026-12-03: Every clickable row and button has hover and pressed states, including switch rows, the Edge Light row, the sun pill and slider knobs. Why: Blake's design guide asks for a press state on every control, and switch rows had no hover at all.
- 2026-12-03: Text colours stand out from the card by at least 4.5 to 1. Light theme notes go to strength 190 (4.9:1); the action blue becomes #2997FF dark (5.4:1) and #006AD6 light (4.8:1). Why: the guide's contrast rule; notes were 3.2:1 and the blue 3.7:1 in light theme.
- 2026-12-03: A choice this PC can't use stays in place, greyed out with the reason ("In low light" without a sensor). Why: it used to disappear while Boost stayed greyed out; same situation, two behaviours.
- 2026-12-03: A stepper arrow at its limit is greyed out. Why: the sunset margin stopped at 0 and 120 minutes with no sign.
- 2026-12-03: When Windows wouldn't report the camera, Automatically stays a normal choice with the note "didn't work last time, choose to try again". Why: choosing it really does try again, so greying it out (as first proposed) would remove the only way to retry; the old note "click to retry" was the same idea in less plain words.
- 2026-12-04: Version 0.2.0, the first build made from the kit. The app reads every colour, size and font by name from a Kit class written from tokens.json, and the kit check now fails on any number typed in its place. Why: Blake asked for the kit to be built first and the app changed to match it; named values are what stop the app drifting from the kit again.
- 2026-12-04: The hover and pressed fills sit 8 px in from the card's edge (was 6). Why: with the card's 14 px corners, that leaves the fills' 6 px corners following the card's curve, as Blake's design guide asks.
- 2026-12-04: Version 0.3.0: keyboard, contrast themes, text size and click targets, the four items left open by the kit. Why: Blake approved the mock-ups (9-open-items.png), with click targets option A.
- 2026-12-04: Tab, Shift+Tab and the up and down arrow keys move between the controls; Space or Enter clicks; the left and right arrow keys move sliders (5 a press) and steppers. The focus outline is 2 px outside a 1 px line in the card's colour, shown only after a key press. Why: Microsoft's guidance for focus outlines and keyboard use; Apple's guide asks the same.
- 2026-12-04: In a Windows contrast theme the card uses only the theme's colours (the windows-contrast list in tokens.json), notes take the full text colour, and hover and pressed become outlines. The ring, colour slider and pill keep their colours. Why: Microsoft's rule for contrast themes; greyed text is only for things you can't use, and a fill behind text would change its contrast.
- 2026-12-04: The whole card grows with Windows' Text size setting, and shrinks back to fit the screen. Why: Microsoft and Apple both ask apps to follow the text size setting; growing everything together keeps the card's layout from cramping or cutting off.
- 2026-12-04: Stepper arrows can be clicked across 28 × 28 (were 18 × 28); the arrows look the same, drawn in the middle of their area. Why: Blake chose option A; 28 is Apple's size for a Mac control and keeps the card's height.
- 2026-12-04: ARCHITECTURE.md added. Why: Blake's Build management rules (A2.2) ask for one, and RingLight had none.
- 2026-12-04: RingLight.exe is published as a GitHub release built by a workflow on a version tag, never committed. Each version is built once, deterministically, and a released file is never rebuilt or replaced; the exe's file version now comes from App.Version (it said 1.0.0.0). Why: Blake wants one downloadable file that builds SmartScreen reputation over time, and that reputation belongs to the file's exact bytes.
- 2026-12-04: Version 0.3.1: the controls' title and switch say RingLight, not Edge Light. Why: Edge Light is Apple's name for its macOS feature; using it as RingLight's own label could suggest a link to Apple. Blake approved the rename after the website legal check.
- 2026-12-10: Version 0.3.2: the controls are raised once more after the light is put back behind other programs' windows, and hidden windows no longer count as being in front of the light. Why: Blake saw the glow covering the top of the controls; a Windows test run showed the light in front of them, though it owns them.
