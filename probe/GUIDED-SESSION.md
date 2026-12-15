# A reusable guided pen session for every platform

Schedule **one physical pen session at the end of development**. Build and test the guided tool before asking the participant to pick up a pen. Run replay, rendering checks and permission preflights first. Group the remaining hardware questions into one short sequence. If a hardware answer blocks development, explain why an earlier session is needed.

The [Swift session](Sources/Session.swift) and [Metal guide](Sources/main.swift) implement this design for the Cintiq. Other platforms can reuse the exercise definitions and timing rules below, with native input and presentation adapters.

## Participant experience

1. Launch the tool on the display the tablet already controls. Leave it idle on a large Start button. State the exercise count and duration. Never move a pen exercise to an unmapped monitor. Use automated display tests there.
2. Put the current action in a high-contrast ribbon inside the window. Say which end to use, whether to hover or touch, and what motion to make. Place a large timer and progress bar immediately below it. Keep decorative motion subtle and away from the target.
3. Show the actual path. Use a solid stroke for contact and a hollow tube for any future hover exercise. Mark the starting point. Let the participant line up and change tools without a deadline.
4. On valid contact at the target, show **3 → 2 → 1 → GO** near the pen and above the path. Hold the target still. Reset on early lift, leaving the target or losing focus. Begin movement and the measurement clock together at GO.
5. Show contact, pressure, sample count and time remaining. After the round, wait for Repeat or Next. A focus interruption requires Repeat. Finish saves locally and gives a clear completion message.
6. Let the participant retry a single exercise. Preserve attempt IDs and score only accepted attempts. Never merge a practice session or an earlier protocol with the scored run.

## Cintiq protocol v2

All rounds have a three-second hold and eight measured seconds. The first four use event merging and the last four disable it. The presentation settings vary by round. Record them per attempt. These are descriptive observations because motion and presentation settings both vary.

Rounds | Tool | Action | Pacing
---|---|---|---
1, 5, 7 | Tip | Trace a circle | One revolution in four seconds
2, 6, 8 | Tip | Follow six zigzag segments out and back | Four seconds each way
3 | Tip | Stay in place and vary pressure and tilt | Press harder as the target grows
4 | Eraser | Trace a circle | One revolution in four seconds

The 24-inch display made the original one-second zigzag crossing hard to follow. Version 2 uses one quarter of that speed. For another display, check physical path length and comfortable hand speed before adopting the same timing. Keep path dimensions, target speed and protocol version with the data.

## Before handing over

Test that the window waits indefinitely, the correct display is selected, the cue is legible beside the target, and preparation samples stay outside scored intervals. Verify the target reaches the far end at four seconds and returns at eight. Exercise early lift, focus loss, repeat, acceptance and completion. Test on the actual display with a simulated clock and a live display link. Keep injected events out of the physical results.

On this Mac, build with `./mac build` and check with `probe/.build/release/Probe --guide-check`. The operator launches `./mac pen` for the participant. Each new run prints a unique TSV path at Start. Pass that path to `python3 probe/analyze.py` to analyze it. Without an argument the analyzer reads the committed v2 baseline. The participant only needs the onscreen controls.

## Optional hardware

Offer **No eraser — Skip** on the eraser preparation screen. Keep the original round numbers and presentation settings. Record the reason, exclude that condition from comparisons and distinguish it from an incomplete session. A skipped capability has no measured rate. For a pen without an eraser, seven accepted rounds plus this explicit skip complete the session.
