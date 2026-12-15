# Stage 0 performance log

M4 Pro, macOS 27.2.1, Swift 6.4 release. 1000 × 720 pt canvas. Work is input CPU time plus render submission in the same callback interval. Values in ms. Work p95 is the worst segment p95. Memory is process peak RSS. Warm-ups excluded. Invalid strokes prevent qualification.

## [0-DELL U4323QE-2026-12-15T21-52-06Z](<bench-results/0-DELL U4323QE-2026-12-15T21-52-06Z.json>)

2× backing, 59.95 Hz. Failed. 2026-12-15T21:52:06Z to 2026-12-15T21:59:46Z.

Workload | Passed | Frames | Late app / below | Max interval | Work p95 | Max work | Max up | Peak MiB
---|---:|---:|---:|---:|---:|---:|---:|---:
fast | 5/5 | 665 | 0 / 0 | 16.88 | 0.76 | 0.92 | 0.622 | 169.9
slowLight | 5/5 | 1638 | 0 / 0 | 16.79 | 0.55 | 1.11 | 0.529 | 169.9
loops | 5/5 | 2260 | 0 / 0 | 16.78 | 0.58 | 0.86 | 0.513 | 169.9
largestFit | 5/5 | 1275 | 0 / 0 | 16.97 | 1.81 | 1.98 | 0.729 | 170.4
largest200 | 5/5 | 1275 | 0 / 0 | 16.96 | 2.19 | 2.47 | 1.312 | 170.4
afterSwitch | 5/5 | 444 | 0 / 0 | 16.90 | 0.80 | 2.11 | 0.468 | 170.4
sustained | 3/5 | 18140 | 0 / 1 | 25.28 | 0.58 | 1.38 | 0.607 | 170.9

Failures by segment or stroke — lost focus, not a timing result (2), late frames (1)

## [0-Wacom DTH246-2026-12-15T21-41-53Z](<bench-results/0-Wacom DTH246-2026-12-15T21-41-53Z.json>)

1× backing, 59.95 Hz. Failed. 2026-12-15T21:41:53Z to 2026-12-15T21:43:07Z.

Interrupted during focus investigation. Exclude all timing data.

## [0-Wacom DTH246-2026-12-15T21-44-25Z](<bench-results/0-Wacom DTH246-2026-12-15T21-44-25Z.json>)

1× backing, 59.95 Hz. Passed. 2026-12-15T21:44:25Z to 2026-12-15T21:52:06Z.

Workload | Passed | Frames | Late app / below | Max interval | Work p95 | Max work | Max up | Peak MiB
---|---:|---:|---:|---:|---:|---:|---:|---:
fast | 5/5 | 664 | 0 / 0 | 17.03 | 0.85 | 1.14 | 0.586 | 139.9
slowLight | 5/5 | 1636 | 0 / 0 | 17.01 | 0.58 | 0.71 | 0.488 | 141.9
loops | 5/5 | 2258 | 0 / 0 | 16.98 | 0.62 | 0.94 | 0.522 | 144.9
largestFit | 5/5 | 1275 | 0 / 0 | 16.94 | 2.07 | 2.52 | 1.028 | 167.8
largest200 | 5/5 | 1275 | 0 / 0 | 17.00 | 2.34 | 3.07 | 1.331 | 167.9
afterSwitch | 5/5 | 443 | 0 / 0 | 16.93 | 0.84 | 0.98 | 0.611 | 167.9
sustained | 5/5 | 18143 | 0 / 0 | 17.42 | 0.62 | 1.04 | 0.599 | 168.5

Failures by segment or stroke — none


## Stage 1 • Pen tester

[Release run](bench-results/stage-1-2026-12-15.txt) · [After guide layout polish](bench-results/stage-1-2026-12-15-guided.txt). M4 Pro, macOS 27.2.1, Swift 6.4, Metal. The second file reports the final build. The tester moved from the Wacom to the Dell, measuring about 16.68 ms per display callback. The 942 × 668 point drawing surface was rendered at native 2× and with a 3× backing texture on the same 2× screen. The latter stresses pixels and does not certify 3× panel fidelity.

Check | Method | Final observation
---|---|---
PF1 surface | 100 instanced stamps per shape through GPU completion | 0.0132 ms round and 0.0077 ms elliptical per stamp
PF2 layers | Warm diagonal across 2048 × 1536, then lift after last submitted batch | 0.0010 ms with no redundant presentation
PF3 display | 64 px mark, median CPU encode and submit, fenced between measurements | 0.0345 ms at 1× and 0.0339 ms at 3×
PF4 preview | 200 rotated hover updates at 3×, no ink operations | 0.0805 ms mean, zero late callbacks
PF5 recorded input | 90 readings and lift per brush, one warm-up then one measured replay per size | Worst p95 app work 0.696 ms, worst p95 arrival to submission 0.351 ms, zero late callbacks

PF5 rows in the raw files give brush, frame work p95 in ms, arrival to ink submission p95 in ms, late callback count and verdict. The screens use live view callbacks. Equal timestamps are sent together at recorded speed. Work includes input handling, offscreen command submission, preview updates, readout invalidation and presentation submission. Deferred AppKit drawing, GPU completion and scanout are outside those CPU timings. PF3 is a submission measurement only. The mask is drawn by region, but the composite and final blit cover the full texture. These tester measurements are separate from the 4000 × 3000 painting baseline and do not resolve the Dell gate.
