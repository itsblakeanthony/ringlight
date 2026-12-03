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
