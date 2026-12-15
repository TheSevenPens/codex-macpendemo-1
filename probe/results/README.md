# Local probe

Run ./mac probe from the repo for P4–7 or ./mac pen for the guided run. TSV times are monotonic seconds. first.tsv precedes extra trust logging in machine.tsv.

[Guided v2 data](session.tsv) • [Round-by-round measurements](session.md) • [Protocol](../GUIDED-SESSION.md)

## [Art Pen, Pro Pen 2 and Pro Pen 3 comparison](comparison.md)

[Pro Pen 2 rounds](pro-pen-2.md) · [Raw log](pro-pen-2.tsv). All eight rounds accepted.

[Pro Pen 3 rounds](pro-pen-3.md) · [Resumed raw log](pro-pen-3.tsv). Seven accepted rounds and one explicit eraser skip.

## Original Art Pen findings

The participant identified the pen in session.tsv as the **Wacom Art Pen KP701E**. The physical measurements in this section apply to the Art Pen. Compare different pens with the same guided v2 protocol and keep their logs separate.

**P1 measured on the Cintiq.** At 59.96 Hz refresh, matched tip circles and zigzags delivered 929 events over 16 seconds with merging on (58.06/s) and 1,847 with merging off (115.44/s). Peak full-second bins rose from 60 to 120. The second unmerged pair gave 1,877 in 16 seconds (117.31/s). Across the eight scored windows, 5,190 samples arrived in 5,190 tablet-subtype mouse drags with distinct timestamps within each round. There were zero standalone tablet point events. The raw file also includes 11 events between the eight-second cutoff and the callback that ended the round. The analyzer excludes these. Do not include the stationary hold in movement-rate comparisons. The driver report rate is unknown. The Dell was outside the tablet mapping and excluded from physical testing.

**P2 measured.** During contact, pressure ranged from 0.270588 to 1 across 124 observed values. The smallest step was about 1/255. The hold precedes measurement, so this does not measure the lightest detectable pressure or total device resolution. Both tilt axes changed. Rotation varied from 0.390625 to 360 degrees. No controlled barrel roll isolated twist, so keep that capability unconfirmed. Tangential pressure stayed at zero. Proximity identified tip (1) and eraser (3). Fractional window positions changed in steps as small as 0.02734 points. Absolute coordinates changed by single counts but did not demonstrate finer resolution than the fractional coordinates. Median event timestamp to app arrival was 10.73 ms, p95 12.82 ms.

**P3 not measured.** Input Monitoring preflight failed. The raw HID ceiling and any loss before AppKit remain unknown.

**P6 measured.** All eight settings yielded 480 frame callbacks each, with zero intervals above 25.016 ms. See the table for median and p95 CPU work and latency. Stage 0 uses three drawables, sync on, transactions off and merging disabled (round 6). This tied for lowest median latest-sample arrival to presentation at 32.34 ms, with 32.45 ms p95 and 0.26 ms median work. Of 480 frames, 458 carried two arrivals, 14 carried one and eight had none. Only the newest arrival moves the probe dot. Stage 0 paints all readings. Round 5 measured 49.05 ms median. Motion and merging varied with settings, so these are observations, not an isolated causal comparison. Presentation timestamps do not measure physical scanout. A presented time of zero was excluded from latency calculations. No previous protocol contributed data.

## Raw logs and machine tests

* start gives phase, time, merging, queue depth, sync, transaction. Mouse/tablet/native rows give phase, arrival, event timestamp, event type, point x/y, pressure, tilt x/y, rotation, tangent, absolute x/y, source marker. Ignore tablet fields for mouse. prox records entry and end type. hid records report delivery time, sender, report ID and bytes, without payload. Frame rows give start, interval and CPU work. Present rows give start, presented time (zero unavailable), latest arrival represented by dot and batched count.
* P4 not measured. AXIsProcessTrusted false even with active key window. No event posted.
* P5 measured mode and native flag. Wacom DTH246 1600×900 points and backing 1×, scaled to native 2560×1440. Dell U4323QE 1920×1080 looks like at 2×, 3840×2160 backing matches native. Checker fidelity not measured, Screen Recording preflight false. A window capture could test backing fidelity only, never physical panel resampling.
* P7 measured. first.tsv means in ms for CPU encode/submit and through completion (including empty fence for direct). Fast 30 batches direct 0.036/0.051 vs buffer blit 0.013/0.357. Figure eight 241 batches direct 0.058/0.076 vs blit 0.030/0.382. Columns recording, direct, changed 64 tiles, submit seconds, completion seconds, command status. Offline batches of 3/4 contact readings on 4000×3000, diameters 32/300. Isolated uploads only, no overlap or sampling consumer. Direct wins serialized completion. Blit wins CPU submission and orders writes against prior sampling, so test it in the live loop without blocking for completion.

Accessibility and Screen Recording preflights still returned false after the Codex access change. before-access.tsv preserves the preceding run. Input Monitoring is checked in the guided session only. The guided logger now records hardware timestamps converted to seconds alongside HID delivery and omits hover from dot latency. Mouse-move pressure is undefined and logged as nan. Run `DEVELOPER_DIR=/Library/Developer/CommandLineTools python3 probe/analyze.py` after the final end row.

## Guided Cintiq session

The abandoned two-display pen run is excluded. The revised session waits for Start on the Wacom DTH246, measures two seconds of idle callbacks, then waits for tablet contact on each yellow target. Trace the solid path in contact. Hover only to line up. Hold the target through 3, 2, 1. Lifting early resets the countdown. The eight-second measurement begins at GO and continues even if the pen lifts. The zigzag takes four seconds each way. See [the portable session design](../GUIDED-SESSION.md). Repeat discards a round from the analysis. Next and Finish accept it. The final column in each start row identifies its attempt. A completed session has eight accepted attempts and an end row. The Dell remains an automated benchmark target only.

Run the built probe with --guide-check to exercise the state transitions and display link without writing session data.
