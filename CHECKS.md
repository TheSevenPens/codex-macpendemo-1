# Foundation checks

Run ./run-checks.sh. A temporary Swift Testing Issue.record("sentinel") produced status 1, then was removed. The window adapter test initially failed on flipped Y, fixed by scaling the view-local offset. Status 0 after both changes.

* Headless Swift Testing verifies all 90 pressures, timestamp order, two transforms, optional twist and complete rollback after 45 samples including proof of pixel changes.
* Release --selftest constructs a local untrusted NSEvent and passes it through mouseDown. The result matches replay. It compares the Metal backing image with an all-tile rebuild after ten strokes at each of fit, exact and mirrored rotation. Maximum 64-pixel tiles per partial batch were 119, 41 and 131 of 2961. The test reads the image before the final drawable blit. It cannot validate WindowServer or panel output.
* Five negative controls failed as intended. Zero and double commits reported their actual counts. Two 40 ms stalls inside work registered as app, two outside as below the app. Resigning key status mid-stroke invalidated focus and cancelled the stroke.

The first gate checkpoint has 13 invalid Wacom trials. Closing the calibration window left fresh trial windows without focus. Activation now occurs before each trial and the fault harness checks key status. Contact counting excludes unrelated mouse hover. The [complete gate](PERFORMANCE.md) kept all 70 trials. Run `DEVELOPER_DIR=/Library/Developer/CommandLineTools python3 verify.py` for an independent consistency check, or substitute report.py for Markdown. The 2× Dell failed the sustained test. See its raw file for both invalid focus proofs and the single late callback. No post-failure selection or raised limit.

## Native Stage 3

`./run-checks.sh` includes the three Stage 3 configurations and their Swift tests. The 3C workflow exercises a rotated, mirrored lasso, outline animation shutdown, clipboard, bucket, drag, clipping count, cancel, apply and undo. The [selection checks](stage-3c/Regions.swift) include six brush families, nonzero winding, reference layers, selected islands, soft edges, gap closing, odd and even flips, and repeated quarter turns.

`python3 shell/painting-faults.py` copies the package into a temporary directory. The December 15 run rejected all 18 injected faults. These include broken dynamics, visible sampling, radial count, gap closing, forward flip, wet selection coverage and clipping count. The script requires the named test to fail. A build error is insufficient.

## Stage 4 · Documents

The full run includes the native Tabs and Documents workflows. The [document tests](stage-4a/Tests.swift) exercise dirty-state branching, history trimming, tab order, limits and recovering a pasted mark outside a smaller destination. [File checks](stage-4a/Files.swift) exercise byte stability, exact picture and tree preservation, unknown layer attachments and external changes, masks and clipped fallbacks, damaged files, shared session locks and incremental saves.

SaveProbe starts a separate process for each interruption. After the temporary file has been synchronized but before replacement, the child signals the parent. The parent kills only that child and checks a known pixel from the old file or abandoned snapshot. All work takes place under a fresh temporary directory. The Python interoperability fixture builds a deflated archive and grayscale PNG independently, runs the Swift reader and writer, then checks the resulting archive with Python's ZIP implementation.

The Stage 4 fault run caught all 23 mutations including five new ones. Those five break saved-position identity, ignore a changed file, drop clipping, reuse stale encoded pixels and make a conflicting external layer visible.

The recovery check also injects ENOSPC between file synchronization and replacement and verifies the prior bytes. This tests error handling without filling the user's disk. Both the recovery failure and external-change cases must leave the existing destination intact.

## Stage 5 · Vector ink and editing

The [ink tests](stage-5a/InkTests.swift) compare three brushes against pixel painting, repaint cached tiles, exercise the three eraser modes and check transform and history. The [editing tests](stage-5b/EditTests.swift) cover ellipse accuracy, exact insertion, edits outside the affected area, eight join orientations, 20 crowded ends, reopening edited strokes, erasing and reconnecting a rectangle, scattered ink around a path fill, simplification, corrupt stroke data and a replaced fallback PNG.

The editing self-test drives the shell commands and editing input handler. It draws a rectangle, selects it, changes size, copies, checks blocked paste, pastes and deletes, transforms, moves a closed anchor, inserts and drags with one undo, joins two lines and reopens the result. It bypasses the physical event source. The two packaged app modes also accept `--selftest`.

The isolated fault run caught 28 mutations. The five new faults disable touched-part cutting, distort cubic ellipses, reverse the wrong end, omit the path boundary and change the saved brush engine identifier. The full earlier-stage run also checked save interruption and the foreign archive. The final Swift run passed 78 tests after adding a separate pixel-locality check.

## Final Cintiq follow-up

See [the operator record](PEN-SESSION.md) for the distinction between physical and simulated results. The Swift suite now contains 80 tests. The two new curve tests exercise wave tangents, explicit bends, an unchanged rectangle, pressure-varying captured samples, document round-trip and Undo. The native checks dispatch simulated eraser events while Fill, Selection, Eyedropper and Shape are active and verify the temporary tool indication, erased pixels and restoration of the prior tool. The connection checks invoke both panel buttons, reject a missed endpoint and compare the snapped drag with the two-tap result.

## Panel and rendering revisions

The revised suite passed 85 Swift tests. The combined shell check covers foreground, background and paper color isolation, shared favorites, field editor placement, palette reset, canvas clipping configuration, shape toggles, blend selection and opacity focus. Width checks cover expansion, minimum canvas width, the macOS scrollbar gutter, shrinking the window, restoring preferred widths and resetting each divider.

The stroke checks stretch a two-anchor line from 8 to 540 pixels, reshape it with both handles, sample the rendered center at 2001 positions, reopen and shorten it. They also check a collapsed dot, width changes and scaling, preservation of unrelated dabs and deliberate spacing, and exact equivalence of solid round coverage and general coverage at four antialias settings.

The isolated painting fault script rejected 30 mutations, including breaking arc spacing and disabling continuous ink. The shell fault script rejected five changes to controls, geometry, shortcuts and theme. No new physical pen session was performed for these changes.

## Freehand curve reconstruction

The 89-test Swift suite includes a synthetic circle of radius 100 document pixels with 16 sample intervals and stabilization off. Peak radial deviation at dab centers was 0.185 px. The analytical midpoint deviation of the original straight chords was 1.921 px. The pixel and vector layers matched exactly, including after OpenRaster round trips and vector repaint. Additional checks cover coordinate bounds at reversals, zoom subdivision, isolated jumps, short strokes, immediate contact, pause, cancellation, pressure endpoints, lift and undo. This test measures geometry, not physical input latency.
