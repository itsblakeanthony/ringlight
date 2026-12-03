# RingLight design kit

Everything RingLight draws is built from this one kit. Blake approved it on 3 December 2026.

![The RingLight design kit](design/kit.png)

| File | What it is |
|---|---|
| `design/tokens.json` | **The one place** every colour, size, text size and font is written down, with each kit part's job and where it is drawn. Change values here, nowhere else |
| `design/tokens.css` | The same values for web pages: the mock-up template and the Liquid Impulse Labs website. Made from tokens.json, never edited by hand |
| `design/KIT-INDEX.md` | Made by the kit check: every part and value, and each line of code that uses it |
| `design/kit.mjs` | The kit check (below) |
| `design/mockups/` | The one mock-up template. Mock-ups are drawn only from kit parts |
| `design/DECISIONS.md` | One line for each design decision, and why |
| `design/LESSONS.md` | One line for each thing that broke, why, and the rule that stops it coming back |

When RingLight moves to Swift, the Swift version reads the same tokens.json and builds the same parts listed below, so nothing has to be redesigned.

## Rules

1. **One meaning per colour.** Each colour has a single job. If a new job needs a colour, it gets a new colour. An existing colour is never borrowed because it looks right.
2. **The light is not a control colour.** The warm, cool and glow colours belong to the light, the icon and the website. They are never used on buttons, switches or text.
3. **Only kit values.** Spacing, text sizes, row heights and corners come from the lists below. A value that isn't there is a question for Blake, asked with a mock-up, before it is added.
4. **Reuse the part.** Every switch, slider, row and button is the shared part in the table below. A variant is an option on the shared part, never a copy of it.
5. **Things belong inside their place.** The ring belongs to the screen's edge, the sun pill sits inside the ring's top band, and rows sit inside the card. Only real overlays float on top of the screen: the controls card and Windows' own notifications and tray menu.
6. **Every state is drawn.** Each part shows every state listed for it (normal, hover, pressed, disabled, on, off) in dark and light theme. Anything you can click shows a hover state and a pressed state.
7. **Text stands out.** Every text colour stands out from the card by at least 4.5 to 1 in both themes (disabled text is exempt). The kit check measures it.
8. **Can't use it? Say why.** A choice or setting that can't be used on this PC stays in its place, greyed out, with a short note saying why. Nothing disappears.
9. **Choices.** A fixed choice of two is shown open (Turn Edge Light On). Three or more choices, or a list that can grow (Schedule, Screen), sit behind a disclosure row that names the current choice in blue. Only one of Schedule and More options is open at a time, so the card always fits on the screen; Screen opens inside More options.
10. **Limits show.** A stepper arrow that can't go any further is greyed out.

## Colours

Left value dark theme, right value light theme. The strength runs from 0 (clear) to 255 (solid).

**The light** (the ring, the colour slider, the icon, the website):

| Name | Colour | Job |
|---|---|---|
| ringlight-warm | #FFBA5E | Warm end of the colour slider. The website's RingLight page colour |
| ringlight-cool | #C8DCFE | Cool end of the colour slider |
| ringlight-glow | #FFF0D4 | The icon's ring, and the tray icon on a dark taskbar |
| ringlight-amber | #B06800 | The tray icon on a light taskbar only |
| slider-stops | 12 colours from warm to white to cool | The colour of the light. The ring and the colour slider both use it |

**The controls**:

| Name | Dark | Light | Job |
|---|---|---|---|
| color-surface | #202024 at 252 | #F6F6F8 at 252 | The controls card |
| color-pill / -hover / -pressed | #16161A at 168 / 228 / 255 | same | The sun pill: normal, pointer over it, held down or dragged. Dark in both themes, because it sits on the light |
| color-pill-icon | white at 245 | same | The sun on the pill |
| color-on-fill | white | same | An icon on a coloured fill (the sun on the power icon) |
| color-text | white | #1C1C1E | Names of things |
| color-muted | #EBEBF5 at 158 | #3C3C43 at 190 | Notes, and values you can't click |
| color-disabled | #EBEBF5 at 77 | #3C3C43 at 77 | Anything you can't use right now |
| color-line | white at 38 | black at 33 | The card's edge and dividers |
| color-hover | white at 22 | black at 16 | The pointer is over a row or button |
| color-pressed | white at 40 | black at 28 | A row or button is held down |
| color-action | #2997FF | #006AD6 | A value you can change: slider fill, arrows, clickable values |
| color-on | #30D158 | #34C759 | The light, or a switch, is on |
| color-off | #4A4A50 | #D0D0D6 | The light, or a switch, is off; the empty part of a slider |
| color-danger | #FF6961 | #D70015 | Quit only |
| color-knob | white | same | Slider and switch knobs |
| color-knob-pressed | #E5E5EA | same | A slider knob while it is held down or dragged |
| color-knob-edge, color-knob-shadow | black at 40, 60 | same | The edge and shadow of a plain slider knob |
| color-colour-knob-edge, color-colour-knob-shadow | black at 46, 70 | same | The edge and shadow of the colour slider knob |
| color-card-shadow | black at 64, fading out | same | The card's shadow |
| color-clear | clear | same | The see-through background of the ring, pill, card and tray icon |

A switch that can't be used is drawn at strength 110, and its knob at 150.

## Spacing

Six sizes only: **2, 4, 8, 12, 16, 24** px. The card's side margin is 16.

## Text

Segoe UI and Segoe UI Semibold, in three sizes:

| Name | Size | Job |
|---|---|---|
| text-title | 15, semibold | The Edge Light title |
| text-body | 13, regular or semibold | Row names and values; section headings and Quit in semibold |
| text-note | 12 | Notes under or beside a row, the subtitle, the shortcut line |

## Sizes

| Name | Size | Job |
|---|---|---|
| card-width | 312 | The controls card |
| radius-card / radius-small | 14 / 6 | Corners of the card / of hover and pressed fills |
| row-note | 20 | A line of note text |
| row-option | 28 | Option rows and stepper rows |
| row | 36 | Switch, disclosure, slider and heading rows, and the footer |
| row-tall | 48 | A switch row with a note |
| row-header | 56 | The Edge Light row |
| indent-option / icon-column | 28 / 36 | Where option text and sliders start, leaving room for the tick or icon |
| switch | 40 × 22 | Every switch |
| slider | track 5, knob 22 × 15 | Every plain slider (Brightness and Dim) |
| dim-slider-length | 130 | The Dim slider, which shares its row with its label |
| colour slider | track 20, inner colour 15 | The colour slider |
| stepper | arrows 18 wide, value at least 34 | Every stepper |
| pill | 48 × 22 | The sun pill |
| power-icon | 30 | The round icon in the Edge Light row |

Icon sizes and line widths are in tokens.json.

## Parts

| Part | Job | Behaviour | States |
|---|---|---|---|
| Ring | Lights your face: a band of light round the screen edge | Clicks pass through. Fades round the pointer when Recede is on. Width follows Brightness, colour follows the colour slider | on, off, faded near the pointer |
| Sun pill | Opens the controls. The one HUD piece | Click opens the card; drag moves it along the ring's top band | normal, hover, pressed |
| Card | The controls, as a pop up | Opens from the pill or tray icon, closes when you click elsewhere, follows Windows' dark or light setting, shrinks on a small screen | dark, light |
| Header row | Shows whether the light is on, and switches it | Click anywhere on the row | on (green icon), off (grey icon), hover, pressed |
| Switch | Turns one setting on or off | Click the row to flip it | off, on, disabled off, disabled on |
| Slider | Sets an amount (Brightness, Dim) | Drag or click along it | normal, pressed (held or dragged) |
| Colour slider | Sets the colour of the light | Drag or click; the knob shows the chosen colour | normal, pressed (held or dragged) |
| Option row | Picks one of a few choices | Click to choose; a tick marks the choice. A choice this PC can't use is greyed out with the reason beside it | chosen, not chosen, hover, pressed, disabled |
| Switch row | A named switch, with an optional note | Click anywhere on the row to flip the switch | plain, with note, hover, pressed, disabled |
| Disclosure row | Opens a section (More options), or a list of choices with the current one named in blue (Schedule, Screen) | Click to open or close; the arrow points down when open | closed, open, hover, pressed |
| Stepper | Changes a number or time a step at a time | Click an arrow or roll the mouse wheel over it. Times wrap round midnight; amounts stop at their limits | normal, arrow hover, arrow pressed, arrow at its limit (greyed out) |
| Note row | One line of information | Not clickable | one note, or one each side |
| Section heading | Names a group of options | Not clickable | one |
| Divider | Separates sections | Not clickable | one |
| Hover and pressed fill | Shows what the pointer is over or holding down | Follows the pointer | hover, pressed |
| Quit button | Closes RingLight. The only button | Click to quit | normal, hover, pressed |
| Icons | Sun, colour, tick and arrow | Drawn in the colour of the part that uses them | one |
| Tray icon | Shows RingLight is running; opens the controls | Click opens the card; right click opens Windows' menu | dark taskbar, light taskbar |

There are no primary, secondary or cancel buttons: RingLight has no screen that needs them. If one is ever needed, it is designed with a mock-up and added here first.

Windows draws the tray's right click menu and the notification pop ups itself, so they follow Windows' look, not this kit.

## Not decided yet

These came out of checking the kit against Blake's Apple and Google design guide. Each needs Microsoft's own guidance checked and a mock-up before it joins the kit:

- **Keyboard.** Only Esc works today. Tab, the arrow keys and Enter need a keyboard focus outline, which is a new part.
- **High contrast.** RingLight doesn't follow Windows' contrast themes.
- **Text size.** RingLight doesn't follow Windows' "Text size" setting.
- **Click targets.** The stepper arrows are 18 px wide, the smallest click target in the app.

## The kit check

Run `node design/kit.mjs`. It runs by itself on every push to GitHub. It:

- reads **every** class in RingLight.cs and Program.cs. Each class must be listed in tokens.json as measured or as not drawing the app (with the reason), so a new class can never be skipped.
- fails on any colour, text size, font or size in the drawing code that isn't a kit value, and on any colour taken from outside the kit (such as a named Windows colour).
- fails if the light's colour table doesn't match slider-stops exactly.
- fails if a part in the kit can't be found in the code (it was never measured), or if any code that draws belongs to no part.
- fails if tokens.css or KIT-INDEX.md are out of date. `node design/kit.mjs --write` remakes them.

**It fails today, on purpose.** The app was drawn before the kit, and the check lists exactly what still has to change. On this branch, before the app is refitted, it lists 22 problems: the old line, off and blue colours, 11 px notes, the 38 and 58 px rows, the tray icon's old cream, and gaps of 3, 5.5, 7, 10, 25 and 31 px. The app refit (branch `app-matches-kit`) fixes them.

**Its limit today:** it compares numbers, so a number that happens to equal a kit value passes even when it is used for another job (a 30 px row passes because the power icon is 30). The next build replaces the bare numbers in the drawing code with named kit values. After that, the check is tightened to fail on any bare number at all.

## Mock-ups

`design/mockups/card.js` draws every part from the kit's tokens. `kit.html` is the kit sheet, and new mock-ups are made the same way. Render one to a PNG at real size (twice the pixels) with:

```
node design/mockups/render.cjs design/mockups/kit.html design/kit.png
```

Screens of one idea go side by side in one image, numbered, with one short point per number. Show 2 or 3 options at most and recommend one.
