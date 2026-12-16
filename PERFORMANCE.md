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

## Studio on Wacom DTH246 · December 15

Run `python3 shell/gate.py` for the timed replay and `python3 shell/report-gate.py <report.json>` for the summary. Both runs measured the Stage 2A configuration before the additional 2B brush work.

The [first run](bench-results/2A-2026-12-16T00-11-29+00-00.json) missed every largest Fit trial and one switch trial. Committing an untapered stroke now reuses tiles already presented during contact. The [second run](bench-results/2A-2026-12-16T00-22-13+00-00.json) passed 34 of 35 trials. A 33.35 ms interval after switching brushes, with 2.04 ms app work, was classified below the app. That classification does not establish a root cause. The gate remains failed.

Workload | Passed trials | Late intervals | App | Below app | Strokes | Worst lift ms
---|---|---|---|---|---|---
fast | 5/5 | 0 | 0 | 0 | 15 | 6.45
slowLight | 5/5 | 0 | 0 | 0 | 5 | 4.24
loops | 5/5 | 0 | 0 | 0 | 20 | 4.3
largestFit | 5/5 | 0 | 0 | 0 | 10 | 16.44
largest200 | 5/5 | 0 | 0 | 0 | 10 | 7.38
afterSwitch | 4/5 | 1 | 0 | 1 | 10 | 6.2
sustained | 5/5 | 0 | 0 | 0 | 30 | 6.73

The [accelerated replay](bench-results/2A-after-lift.txt) measured PF6 three-layer 256 × 256 work at 4.83 ms median and diagonal commit at 0.75 ms across 124 tiles. PF7 full view and small updates had medians of 0.64 and 0.68 ms. PF8 Round figure eight at Fit had a 7.79 ms p95 and a 13.22 ms lift. With taper the lift took 27.44 ms. The log includes per-second means, Eraser and zoomed cases. These measurements use a synthetic frame clock and wait for GPU completion.

## Painting on Wacom DTH246 · December 15

Use `python3 shell/gate.py --stage 2B --single` for one trial per workload and omit `--single` for five consecutive trials each. First build with `./mac painting-bundle`. The runner launches an isolated release binary in Painting mode on this Mac. It tests Round, Airbrush, Pencil and Eraser at maximum size in the same document. The switch workload selects Airbrush and returns to Round. The analogous 2A workload switches to Eraser and back. The 2A miss described above was a **brush switch**.

The [first stage run](bench-results/2B-2026-12-16T00-37-41+00-00.json) passed six of seven workloads. Unlike isolated accelerated trials, the maximum-size Fit sequence overlays the earlier marks. Round, Airbrush and Pencil missed one frame each during commit, with a worst lift of 67.91 ms. The renderer now keeps the active layer’s resolved pixels with each live mask tile. A subsequent dab invalidates that tile, and lift reuses the remaining results. This costs up to four extra bytes per covered tile pixel during contact. The cache never includes paper or underlying layers.

The [one-trial rerun](bench-results/2B-2026-12-16T00-40-14+00-00.json) passed seven of seven, with zero late intervals and a worst lift of 8.67 ms. For the separate offscreen workload, see the [per-second means, p95 and lift](bench-results/2B-stress-reuse.txt). All timings are in ms. The 300 px Pencil at Fit measured 1.74 ms p95 upright and 3.89 ms at 65°.

The [five-trial release run](bench-results/2B-2026-12-16T00-43-24+00-00.json) passed 34 of 35 trials on the Cintiq. The fifth brush-switch trial recorded one 33.38 ms interval straddling the return to Round from Airbrush. App work was 4.52 ms. The runner classified it below the app. The gate requires all trials to pass. No trial was excluded.

Workload | Passed trials | Late intervals | App | Below app | Strokes | Worst lift ms
---|---|---|---|---|---|---
fast | 5/5 | 0 | 0 | 0 | 15 | 7.16
slowLight | 5/5 | 0 | 0 | 0 | 5 | 5.75
loops | 5/5 | 0 | 0 | 0 | 20 | 5.55
largestFit | 5/5 | 0 | 0 | 0 | 20 | 19.16
largest200 | 5/5 | 0 | 0 | 0 | 20 | 9.42
afterSwitch | 4/5 | 1 | 0 | 1 | 10 | 7.87
sustained | 5/5 | 0 | 0 | 0 | 30 | 6.57

The benchmark used the isolated release build at 523cde0. The final shortcut validation, blocked-layer warning, menu targets and picker focus changes received native functional tests separately.

### Timing of this 2B follow-up

December 15, local Pacific time. The two single-trial runs took 2 min 2 s each. The five-trial gate took 10 min 6 s from 16:43:24 to 16:53:30. Building and checking overlapped. Approximate active time was four minutes adding the brush and shell changes and test cases, one minute investigating the lift and switch intervals and one minute revising the tile path. These estimates exclude the earlier 2B checkpoint and are not additive with automated run time.

## Depth on Wacom DTH246

The [first stress attempt](bench-results/3A-stress-first.txt) exposed a test setup error. The eraser’s path missed the single dab seeded at the canvas center. It correctly created no history. The revised setup paints along the recording before erasing it. All 20 [accelerated workloads](bench-results/3A-stress.txt) passed, including 300 px upright and leaning Pencil, stationary Airbrush and a long taper. Worst lift was 16.33 ms.

The 4000 × 3000 fixture has twelve sparsely marked paint leaves, two groups, a mask and an Invert adjustment. Each timed stroke targets a paint layer immediately under Invert. At a simulated 2.25× scale the median cold probe for one center tile was 0.067 ms and the median warm probe 0.024 ms. The compositor visited 15 nodes cold and two warm. The largest sampled cache payload before lift was 27,836,416 bytes, excluding Swift container overhead, stroke masks, history and Metal resources. Cache entries are built on demand during contact and released at lift or cancellation. The recorded per-second means include these cold misses. A heavily populated stack or painting inside nested folders can cost more.

The [single real-time trial per workload](bench-results/3A-2026-12-16T01-10-25+00-00.json) on the Cintiq passed all seven workloads with zero late intervals. Worst lift was 9.95 ms. Run with `python3 shell/gate.py --stage 3A --single` after building Depth. Five-trial qualification remains separate. On December 15, implementation of 3A took roughly eight minutes, test writing and review about three minutes, investigation and rework about a minute, with a 122-second real-time trial and other verification overlapping that work.

## Brushes on Wacom DTH246

The [first 3B run](bench-results/3B-first.txt) missed the per-second limit at Fit when painting onto an empty layer with Smudge and Blender. Wet dabs now interpolate premultiplied channels using 16-bit intermediate values with 256 steps. Sampling visible layers uses a separate cache with a transparent starting backdrop. The [13-case rerun](bench-results/3B-stress.txt) passed. Each stroke committed once. On an empty layer over two colors, the 300 px Smudge sampled visible layers at 5.21 ms p95 and Blender added pigment at 3.97 ms p95. The symmetry case used a 16 px tip and 12 copies. The full-size textured tip was measured separately.

December 15 estimates for 3B were five minutes implementing and about two minutes writing tests and investigating pickup and timing issues. Rework of edge pickup, caches and interpolation took about one minute. Testing overlapped implementation.

[Real-time 3B stage run](bench-results/3B-2026-12-16T01-18-41+00-00.json) passed seven of seven single trials, including all six brushes at maximum size and the 60-second sustained workload. The five-trial gate remains separate.

## Selections on Wacom DTH246

The [real-time stage pass](bench-results/3C-2026-12-16T01-27-01+00-00.json) passed all seven single trials. It ran during development before the final pivot and edge fixes. This benchmark checks ordinary painting, including the maximum brush sizes. It does not exercise the selection tools.

The [release stress run](bench-results/3C-stress.txt) on a 4000 × 3000 canvas measured a full wand selection at 122 ms and a blank bucket fill at 145 ms. With a single barrier pixel, four-pixel gap closing and anti-aliasing, fill took 430 ms. A corner lost coverage in the first nearly empty test because smoothing divided by the entire kernel even at the canvas edge. Counting the available samples fixed the seam.

Creating the full outline took 48 ms and lifting the selection took 52 ms. Preparing the floating preview took another 9 ms. At Fit the 95th percentile for submitting a drag update to Core Animation was 0.117 ms over 120 updates. This measures CPU submission only. It excludes display presentation and end-to-end pen latency. Exact release after a one-pixel move took 258 ms including the clipping count and UI refresh. Applying a 30-degree bilinear rotation took 492 ms. These operations currently run synchronously and can pause the UI on a large document.

The December 15 work on 3C included about six minutes of implementation, three minutes of checks and two minutes of fixes. Timing runs overlapped development. Five-trial qualification and real pen use remain open.

## Documents on Wacom DTH246

The [ten-layer save exercise](bench-results/4B-save.txt) uses a 4000 × 3000 page and ten sparsely painted layers. During the first save, the harness draws a stroke in 60 scripted updates. It checks that the first saved position remains behind that stroke and the second reaches it. The first interval was 1000 ms and the next was 176 ms. The first includes the draw loop and polling. The writer encoded ten layer originals, then one. The merged image, thumbnail, paper and any needed compatibility fallbacks are separate work. These results do not predict a densely painted ten-layer file.

The 95th percentile of the manually invoked canvas tick during encoding was 8.77 ms. This is CPU work through render submission, excluding scanout and physical input latency. The save test uses temporary files and synchronous file flush before replacement. A separate process-death test interrupts both named saves and recovery snapshots after staging. It checks the previous image after reopening.

The [4B single-trial painting run](bench-results/4B-2026-12-16T02-12-14+00-00.json) passed all seven workloads, including both maximum-size workloads, switching and the sustained trial. This ran before the last changes to future-layer offset preservation and the disk-full fault test. It is separate from the five-trial gate.

## Vectors on Wacom DTH246

The [5A release exercise](bench-results/5A-swipe.txt) fits 4000 samples in 1.21 ms. The 120-sample rub over one 180 px stroke needed one preview redraw. The 2000-line sweep removed 50 lines. The first frame is separate. Repeated synchronous canvas ticks include waiting for Metal drawables at the display cadence. P95 tick durations of 17.25 to 18.72 ms exceed a 16.67 ms interval, so this is not a frame-budget pass. A lift reuses the cached tiles but still commits history and invalidates display caches.

## Editing on Wacom DTH246

In the [5B release run](bench-results/5B-editing.txt), changing size and opacity and repainting 500 selected strokes took 53.39 ms against a one-second target. A 200-anchor stroke took 1.62 ms median and 1.71 ms p95 to move one anchor and rebuild the preview tiles over 120 iterations. This measures CPU work only. It excludes presentation, the overlay and tablet delivery. The 2000-line pan and erase ticks including display waits measured 17.52 and 17.58 ms p95 respectively. Frame-rate qualification is still open.

## Edited paths and closer ink spacing

The [packaged Editing run](bench-results/5B-respacing.txt) on the Cintiq measured 34.32 ms to restyle 500 lines. Moving an anchor on a 200-anchor path took 3.83 ms median and 4.03 ms p95 for CPU preview work. Denser marks cost more here than the earlier fixed-count approach. The display-inclusive 2000-line pan and erase samples took 21.26 and 19.55 ms p95. These remain above a 16.67 ms frame. This single exercise does not qualify hardware latency or the full speed gate.
