# What the Mac track should teach

[Three-pen comparison](probe/results/comparison.md) · [Probe methods and limits](probe/results/README.md) · [Stage 0 timings](PERFORMANCE.md) · [Porting notes](ASSUMPTIONS.md)

## Start with delivery rate

On this M4 Pro with macOS 27.2.1 and a Wacom DTH246, disable AppKit mouse coalescing for drawing. Capture every tablet reading immediately. Present the accumulated work once per display callback.

The pen model matters. With merging on, the Art Pen KP701E, Pro Pen 2 and Pro Pen 3 ACP500 delivered 58.06, 58.69 and 59.00 events/s. Across all four unmerged movement rounds they delivered 116.38, 170.50 and 210.28 events/s. In round 6 the most common batch was two arrivals for the Art Pen, three for the Pro Pen 2 and four for the Pro Pen 3. Avoid a fixed per-frame sample limit. See the [matched exercises and limitations](probe/results/comparison.md).

## Which reports survived?

Draft report | Verdict on this setup | Evidence and limits
---|---|---
Movement limited to one event per refresh | Consistent with default pen delivery | 60 events in the busiest second at 59.96 Hz. Mouse-only motion was outside the scored protocol.
Disabling merging fails to restore higher rates | Refuted for these pen drags | Peaks of 120/s for the Art Pen, 180/s for the Pro Pen 2 and 232/s for the Pro Pen 3 with merging disabled. The tablet’s raw rate remains unknown.
A blocked main thread drops pen readings | Unresolved | The stall controls proved late-frame attribution during replay. They cannot establish real hardware packet loss.
Simulated pressure always arrives as zero | Unresolved | Accessibility preflight failed, so no simulated event was sent.
Presentation can take two refresh periods | Consistent with observed latency | Round 6 medians were 32.34 ms for the Art Pen, 48.95 ms for the Pro Pen 2 and 32.20 ms for the Pro Pen 3. Round 5 reached 49.05 ms on the Art Pen. The probe did not record GPU completion or photons, so it cannot attribute the delay to a completed frame sitting in a queue.

All scored events used tablet-subtype drags. Keep native tablet point handling for other devices and interaction states. Proximity identified both ends of the Art Pen and Pro Pen 2. Pro Pen 3 eraser testing was skipped. Raw rotation varied on the Art Pen and stayed at zero on both Pro Pens, but this session had no controlled roll experiment. Stage 0 leaves live twist missing. A constant zero for tangent likewise cannot establish support. The observed pressure step is a property of this delivered sample set.

## Showing a 4000 × 3000 document

For the isolated transfers, shared texture writes won on serialized completion. With the 300 px figure eight, the means were 0.076 ms direct and 0.382 ms staged. For CPU submission, staged blits won at 0.030 ms versus 0.058 ms. A serialized wait exaggerates costs a pipelined app can overlap. Only the staged path ran the complete gate, so there is no measured end-to-end winner.

Keep the verified arrangement for now. The CPU stamps 64 × 64 dirty tiles. A command buffer uploads only those subregions to a private texture, computes affected 16 × 16 screen blocks into a persistent image, then copies the image into the next drawable. This last copy covers the whole drawable. Use three drawables, sync on, transactions off. Its low median and p95 in round 6 support that choice. Changing one setting at a time with the same replay and a sampling consumer would give stronger evidence.

The Windows guidance splits dirty tracking from 256 × 256 display tiles because a changed Avalonia bitmap can be uploaded whole. It also budgets Skia’s cache. Metal permits subregion blits into a retained document texture. Here the corresponding questions are which resources stay resident, which bytes move and when it is safe to reuse memory. No Windows versus Mac speed ratio follows from these measurements.

## Stage 0 disposition

The functional checks passed, including cancellation, 30 partial versus full backing-image comparisons and five runner fault controls. The physical exercise tested the probe. The Stage canvas was tested with replay and a local NSEvent adapter. Screen Recording was unavailable for a compositor check.

**The speed gate failed.** Wacom passed 35/35 at its installed 1× scale, below the requested 2× minimum. Dell at 2× passed 33/35. Two strokes lost focus in sustained trial 2. Trial 3 recorded a 25.28 ms interval with 0.40 ms of app work. The benchmark classifies this as below the app. The cause remains unidentified. The [reproduction issue](https://github.com/TheSevenPens/codex-macpendemo-1/issues/1) tracks both failures. Preserve the original limits and results. Withhold the stage-0-done tag until qualification passes.

## Recommended Mac pages

1. **Launch and permissions.** Pin the target and guide revision. Smoke-test SwiftPM, runtime shader compilation, focus and a deliberately failing test. Record privacy preflights under the process actually running.
2. **Tablet input.** Show mouse subtypes, standalone points, proximity, missing axes, tilt conventions and monotonic timestamps. Include the paired merging experiment and distinguish observed samples from hardware reports.
3. **Displays and mapping.** Separate points, backing pixels and native panel mode. Show the flipped local offset conversion and the 2.25× worked example. Check tablet mapping before selecting a physical target.
4. **Metal presentation.** Walk through tile invalidation, resource ownership, display links, drawable rotation and the difference between frame work, callback interval, presentation and scanout.
5. **Checks and performance.** Publish an implementation-independent replay schema, proof-of-work rules, positive focus control, fault tests, and evidence requirements for failed and ineligible trials.
6. **Physical qualification.** Link the [reusable guided session](probe/GUIDED-SESSION.md) from every OS track. Run it after automated work. Put the operator in control of Start, Repeat and Finish.

## Is a Mac pen library worthwhile?

Build a small AppKit adapter first. It should centralize coalescing policy, event carrier selection, tool identity and proximity, axis validity, timestamps, coordinate conversion, cancellation and diagnostic recording. Keep the guided participant experience and replay fixtures portable. The measured peaks of 120/s, 180/s and 232/s make a raw HID replacement premature. Revisit it if simultaneous, permissioned hardware and AppKit captures reveal missing samples or useful axes. Avoid requiring Input Monitoring for ordinary painting.

## Stage 3 review on the Mac

Depth added compositing and editable masks, Brushes added wet sampling and dynamics, and Selections combines those systems with clipping, region editing and transforms. Each configuration is still launchable. A shared byte mask lets the fill search cross unselected corridors while restricting its writes to selected islands. Wet deposition and dry brush coverage obey that same boundary.

Three checks changed the implementation. Repeated quarter turns moved odd boxes because a fresh half-pixel tie always rounded up. The transform history now carries the previous corner when it remains a nearest corner. A deliberate broken forward flip initially passed the output tests because resampling uses the inverse mapping. The new test also checks transformed handle positions. The large fill check found and fixed a faint canvas border. See [timings and measurement limitations](PERFORMANCE.md#selections-on-wacom-dth246).

The scripted workflow covers mirrored and rotated views and six zoom settings. Trusted physical input, hardware latency, the full five-trial gates and final artist review are outstanding. No completion tags were created. The [guided pen session](probe/GUIDED-SESSION.md) should stay on the mapped Cintiq. Seven completed these painting workflows in the [final Cintiq session](PEN-SESSION.md). Keep eraser checks skippable for pens without an eraser.

## Stage 4 review on the Mac

The Tabs checkpoint is e79acc6. The Documents build adds editable local files. A unique token follows every committed step through undo, redo and branches. A save captures its token and a copy-on-write document on the main thread. A serial worker encodes the captured layers. On success, the saved token advances even if the artist has moved elsewhere in history. The native test holds the worker until another stroke has landed, reads back the disk copy, then checks that undo clears the dot.

On first testing, a recovery path appeared under both /var and /private/var on macOS. The test now resolves these aliases. A small paste destination also exposed premature cropping. The floating source now has its own dimensions, so off-page marks can be moved back before Apply.

The reader preserves unknown layer data and checks fallback CRCs. A changed fallback for a future layer opens as an additional hidden pixel layer. A future layer may have a negative offset, so the original PNG needs its original coordinates even though the local preview has already been cropped. Plain pixel layers use the edited fallback when it has changed externally.

### Interoperability

Python's ZIP reader and the system unzip tool accepted the native writer's output. The separate fixture tests a deflated archive created without the Swift writer. Two Krita command-line attempts, one with a temporary profile, blocked in macOS security-scoped bookmark resolution during Krita startup. Neither produced a converted image. No conclusion about the appearance in Krita follows from these tests. No existing Krita documents or preferences were changed by the test harness.

Seven checked transfer across documents, painting during save and reopening an editable file. A restart and interrupted-session recovery remain outside that physical session. The earlier five-trial performance and trusted-input qualifications remain separate. No stage completion tags were added.

## Stage 5 · Vector layers and editing

The two native launch modes share a painter, file reader and writer. Vectors captures the actual brush marks with a pressure-aware fitted path. Editing adds shapes, object selection and style, control points, endpoint joins and path-based reference fills. A layer's OpenRaster picture lets a reader display it without interpreting the private stroke data. The fallback conflict test preserves an external edit separately. Cross-engine editable interchange remains unverified.

The most useful guide distinction was the difference between visible paint and a center line. The same distinction drives intersection cuts, joining, and fill barriers. For reproducible tests, specify which boundary pixels a diagonal must occupy, the expected behavior of expansion near mixed pixel and vector boundaries, and how far a dab may stretch after editing. The first version preserved a fixed number of dabs when a path stretched. That exposed gaps. The revised editor recalculates spacing from the edited curve while keeping the captured marks on untouched segments. It repaints the layer during a point drag, even though unaffected marks retain their values.

The [timing results](PERFORMANCE.md) cover the requested 500-stroke restyle and a CPU preview exercise. They leave display latency and the five-trial gate open. The automated checks exercise selected guide cases. They do not establish complete conformance to every VS, VE or ED example.

### Final Cintiq session

The [20 operator checks](PEN-SESSION.md) cover painting through high-zoom vector editing. Brush Settings and group dragging were corrected and retested during the session. Temporary eraser routing, Connect feedback and curve-preserving simplification passed automated checks and a later Cintiq retest using Drag to connect. Seven also verified the nine panel and rendering revisions. The Object tool still needs a clearer indication that Simplify requires a selected stroke.
