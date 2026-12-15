# Local probe

Run ./mac probe from the repo for P4–7 or ./mac pen for the guided run. TSV times are monotonic seconds. first.tsv precedes extra trust logging in machine.tsv.

* P1–3 and P6 awaiting session. start gives phase, time, merging, queue depth, sync, transaction. Mouse/tablet/native rows give phase, arrival, event timestamp, event type, point x/y, pressure, tilt x/y, rotation, tangent, absolute x/y, source marker. Ignore tablet fields for mouse. prox records entry and end type. hid records report delivery time, sender, report ID and bytes, without payload. Frame rows give start, interval and CPU work. Present rows give start, presented time (zero unavailable), latest arrival represented by dot and batched count.
* P4 not measured. AXIsProcessTrusted false even with active key window. No event posted.
* P5 measured mode and native flag. Wacom DTH246 1600×900 points and backing 1×, scaled to native 2560×1440. Dell U4323QE 1920×1080 looks like at 2×, 3840×2160 backing matches native. Checker fidelity not measured, Screen Recording preflight false. A window capture could test backing fidelity only, never physical panel resampling.
* P7 measured. first.tsv means in ms for CPU encode/submit and through completion (including empty fence for direct). Fast 30 batches direct 0.036/0.051 vs buffer blit 0.013/0.357. Figure eight 241 batches direct 0.058/0.076 vs blit 0.030/0.382. Columns recording, direct, changed 64 tiles, submit seconds, completion seconds, command status. Offline batches of 3/4 contact readings on 4000×3000, diameters 32/300. Isolated uploads only, no overlap or sampling consumer. Direct wins serialized completion. Blit wins CPU submission and orders writes against prior sampling, so test it in the live loop without blocking for completion.

Accessibility and Screen Recording preflights still returned false after the Codex access change. before-access.tsv preserves the preceding run. Input Monitoring is checked in the guided session only. The guided logger now records hardware timestamps converted to seconds alongside HID delivery and omits hover from dot latency. Mouse-move pressure is undefined and logged as nan. Run `DEVELOPER_DIR=/Library/Developer/CommandLineTools python3 probe/analyze.py` after the final end row.

## Guided Cintiq session

The abandoned two-display pen run is excluded. The revised session waits for Start on the Wacom DTH246, measures two seconds of idle callbacks, then waits for tablet contact on each yellow target. Trace the solid path in contact. Hover only to line up. Hold the target through 3, 2, 1. Lifting early resets the countdown. The eight-second measurement begins at GO and continues even if the pen lifts. The zigzag takes four seconds each way. See [the portable session design](../GUIDED-SESSION.md). Repeat discards a round from the analysis. Next and Finish accept it. The final column in each start row identifies its attempt. A completed session has eight accepted attempts and an end row. The Dell remains an automated benchmark target only.

Run the built probe with --guide-check to exercise the state transitions and display link without writing session data.
