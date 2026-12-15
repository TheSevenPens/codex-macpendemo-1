# Pen tester • Stage 1

A tablet owner can draw and see which values reach this Mac before troubleshooting a painting app. This is a local SwiftPM executable. Launch it with `./mac tester` from the repository root. The ordinary tester has only Brush and Clear. The optional `--guided` flag adds a self-paced acceptance ribbon. There is no timer or input recording in that walkthrough. It saves only the participant’s answers to a unique local `.cache/stage-1-acceptance-*.json` file.

For a three-step tilt and barrel recheck on the Cintiq, run `./mac tester --guided --angles` with the Art Pen. Results go to `.cache/stage-1-angles-*.json` separately from full acceptance.

## Angle conventions

The first physical check found mirrored diagonals and reversed barrel motion. A reflection leaves horizontal and vertical ovals unchanged, so include both diagonals in physical checks. With the pen leaning northwest the long axis should run NW–SE. Rolling the barrel right should turn the preview and ink right.

The live adapter converts tilt to projected degrees with (90x, −90y) and wraps negated barrel degrees into [0, 360). The canvas uses clockwise angles from the right. Raw probe data and replay samples retain their original conventions. The self-test checks eight compass directions for both tilt brushes and seven barrel inputs including wraparound. It compares readouts, hover and contact outlines, and Metal pixels before and after lift.

## Evidence

* `./run-checks.sh` runs seven Swift Testing checks, Stage 0 self-tests, and the release tester self-test. The latter checks the native mouse adapter, actual controls, guide transitions, Metal pixels, display changes and [timings](PERFORMANCE.md). It uses both displays on this Mac.
* `DEVELOPER_DIR=/Library/Developer/CommandLineTools python3 tester-faults.py` changes one expression at a time in a private copy. The checks rejected all seven regressions. The original files stay untouched.
* [Input logic](shared/Tester.swift) · [Core checks](test/TesterTests.swift) · [AppKit adapter and readouts](stage-1/Interface.swift) · [Metal pipeline](stage-1/Ink.swift) · [Screen tests](stage-1/Checks.swift).
* Every brush produces identical pixels for single-batch versus incremental replay at 1, 1.25, 1.5, 2, 2.25 and 3×. Those are offscreen Metal tests. The local mouse event is untrusted. No system-level pen injection or screenshot verification is claimed. The earlier probe found Accessibility and Screen Recording unavailable.
* The tester converts view-local positions to backing pixels when stamping. A nonzero normalized rotation indicates observed movement away from zero, without inferring hardware support. Side button mappings, proximity and cursor alignment still lack separate physical results. A driver that converts a pen or touch to ordinary mouse input can obscure its identity.

## Evaluation checklist

The [guide checklist](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/checklist.md) applies as All and Draw. Pass below means the named code or automated behavior was checked. Physical acceptance is separate.

ID | Result | Evidence
---|---|---
M0 | Pass for probe, angles confirmed in tester | Three physical pens measured in probe/results
M1 | Pass | Canvas.resizeSurface and six backing scales
M2 | Pass | Canvas.live converts each event from window coordinates
M3 | Pass | I1 checks 110 fractional positions before rasterization
M4 | Pass | Panel labels positions as points
M5 | Pass for AppKit | Coalescing disabled and all readings enter Canvas.send
M6 | Pass | contactAndCapture rejects touch and competing IDs
M7 | Pass | Per-sample pressure or tip or eraser, including pressure without a tip bit
M8 | Pass | I9 compares pixels before and after a distant lift
M9 | Pass | I6 rolls back an active image without sampling the cancel position
M10 | Pass | Window focus loss cancels, as does proximity exit
M11 | Pass | clearThroughLift and I10 reject continuation until lift
M12 | Pass | I11 clears the separate outline on leave
M13 | Pass by inspection | Canvas overrides menu and right-button handlers
M14 | N/A | No browser gestures. Touch events cannot stamp
M15 | Pass | Trailing one-second arrival count, sample-indexed pressure history
M16 | N/A | Native rotation rather than Chromium twist
M16b | Pass | I13 verifies red pixels
M16c | Pass | Alternating barrel bit retains one stroke
M17 | Pass | B9 compares self-crossing and second-stroke pixels
M18 | Pass | Distance remainder survives subdivisions and stationary samples
M19 | Pass | Geometry uses positions and axes only
M20 | Pass | Live and replay use Canvas.send, guided mode uses the same canvas
M21 | N/A | No recording export
M22 | Pass | D5 redraws retained stamps and tests new space
M23 | Partial | Real 1× and 2× windows, remaining scales tested on textures
M24 | Pass for seven faults | Barrel contact, clear, tilt substituted for twist, spacing, graph length, additive mask and wrong eraser color
M25 | N/A | No browser canvas or production pixel readback
M26 | Pass for native timings | PF1–5 in performance log with measurement boundaries
M27 | Pass | Standalone lift swaps texture roles without redisplay
M28 | Pass by inspection | Fixed panel width and no layout reads after sample text writes
M29–34 | N/A | No painting document, transform, layer stack or undo
M35 | N/A | No smoothing
M36–48 | N/A | Advanced painting features excluded
M49–50 | N/A | No shell
M51–59 | N/A | No multi-region edits, document storage, vectors, undo or predictions

## Physical acceptance

On December 15, 2026, Seven confirmed that tilt and barrel rotation looked correct on the Cintiq after the fix in `266f3f1`. This is direct participant feedback. No completed walkthrough JSON was found locally. The remaining items have no individual physical verdicts, so the stage is untagged. Continue engine development using recorded samples without requiring a repeat session.

The [walkthrough](stage-1/Acceptance.swift) covers the five brushes, pressure graph, hover, taps, flicks, capture, side buttons, optional eraser and palm rejection. Use the Art Pen to cover both twist and eraser in one session. Mark unavailable hardware as Skip. The eraser leaves red marks. There is no saving, zoom, layer editing, touch painting or undo. Resize rebuilds from retained stamps, which consume memory until Clear. The canvas stays on the mapped display for human tests. Moving between screens is exercised automatically. Browser launch checks E1–E4, DevTools injection and saving a stroke are outside this native tester.
