# RingLight lessons learned

One line each time something breaks: what happened, why nothing caught it, and the rule and check added so it can't come back.

- 2026-12-04: Adding the contrast-theme colours to tokens.css broke the mock-ups: the renderer read everything after the light-theme block as light colours, so the light card was drawn in Windows' contrast colours. Nothing caught it because no check read tokens.css the way the mock-ups do. Rule: the mock-ups read tokens.css through one shared reader (design/mockups/read-tokens.cjs). Check: kit.test.mjs reads every solid kit colour back through that reader and fails if any theme doesn't match tokens.json. Found before anything was committed.
