# Stage 2B · Layer and image workflow

Launch with `./mac paint` or build the local `.build/Painting.app` with `./mac painting-bundle`. The Stage 2A configuration remains available with `./mac studio`. Both use the same native [canvas](../stage-2a/Canvas.swift), [document model](../shared/Painter.swift) and [Mac shell](../shell/mac). This checkpoint builds on the Stage 2A test work at effffb5. The speed gate has outstanding failures, so there is no completion tag.

## Try the workflow

1. Use File → Import layer to bring in a PNG or JPEG. The image is centered at its original size or reduced proportionally to fit. Import creates one undo step.
2. Lower the sketch opacity and lock it. Add an ink layer with +. The grip moves a layer. Double-click its name to rename it. The layer menu also offers duplicate, visibility, alpha lock, clear and delete.
3. B selects Round. E toggles Eraser or erases temporarily while held. Use I to pick a color or hold Option during a contact. X swaps foreground and background. Tab hides the surrounding panels. The question mark opens searchable shortcuts.
4. Hide the sketch. Export PNG with transparency to omit paper or PNG on paper to include it. Export preserves the document dimensions. A PNG cannot reopen the layer stack or undo history. Closing the app discards the editable document.

[Artwork.swift](Artwork.swift) bridges the premultiplied tile store and ImageIO. [Automated examples](../test/ArtworkTests.swift) cover alpha round trips, opaque white marks, locked layers, duplicate isolation, reordering, undo, redo and alpha lock.

## Brushes and color

Choose Round, Airbrush, Pencil or Eraser in Brush Options. Airbrush can continue spraying while stationary. Pencil projects tilt through the current view and anchors grain in document coordinates. Settings opens a recorded stroke preview and categories for the current brush. Open Pressure for the curve in Painting, or Size’s DYN button in Brushes and later stages. Use the eye beside a setting to show it in the dock. The preview has its own temporary document.

Use the outer ring for hue and the triangle for saturation and value. The RGB and hex fields edit the same foreground color. Click an empty favorite to store the current color, click a filled one to recall it, drag to reorder or use the context menu to clear it.

## Automated checks

Run `./run-checks.sh` for the shared suite and native checks. The [brush tests](../test/BrushTests.swift) include stationary spray, tilt under view transforms, undo and a pixel comparison between live and committed Pencil output. The [color tests](../test/ColorTests.swift) exercise 5,832 RGB round trips, hue through gray and triangle boundaries. [Native checks](../stage-2a/PaintingChecks.swift) send Option-click events through a rotated, mirrored view and check preview isolation and PNG output across themes.

Run `./mac paint --selftest --stress` for accelerated replay. The [first run](../bench-results/2B-stress-first.txt) passed 33 of 34 cases. At Fit with a 300 px Pencil and 65° tilt, frame work reached 39.53 ms p95 and lift took 174.07 ms. The engine now limits work to the projected ellipse bounds and caches the 256 coverage colors for empty unlocked tiles. The [rerun](../bench-results/2B-stress.txt) passed all 34, including that Pencil at 3.14 ms p95 and 16.83 ms lift.

The workload covers four brushes at Fit and 200%, large tips, imported pixels, a thumbnail toggle, stationary spray and end taper. Each case requires one history edit, less than 150 ms for lift and mean work below one 60 Hz frame for each simulated second. The clock is synthetic and the render target is offscreen. These figures exclude physical display timing and interactive panel drawing.

## Remaining qualification

The [five-trial speed gate](../PERFORMANCE.md#painting-on-wacom-dth246--december-15) passed 34 of 35 trials. The brush-switch miss keeps the gate open. OS-owned menu geometry, larger accessibility text and physical acceptance remain unverified. Save pen input for the end. There is no editable document format. Export finished images before closing.

## Brush preferences and keyboard controls

Each brush now keeps its own settings between launches. Painting starts on Round. A damaged saved brush falls back to defaults independently. Round and Eraser show anti-aliasing in the dock by default, and Airbrush shows stationary spray. The preview header reports its scale for larger brushes. Brush settings are stored locally on this Mac. Self-tests and benchmarks ignore those preferences and leave them untouched.

Use ? to search shortcuts. Escape closes the sheet even when the search field contains text. The layer menu describes what clicking the command will do, such as Hide or Unlock. It acts on the layer under the pointer.

## Additional verification

* [Workflow regressions](../test/BrushTests.swift) check the 32 px Round curve at 5%, 45% and 80% by counting covered pixels, switching to Pencil, using the eraser end and protecting the underlying sketch. The cached and uncached paths must produce identical pixels after every commit, undo and redo for overlapping marks, taper, erasing and alpha lock.
* [Artwork checks](../test/ArtworkTests.swift) compare order, selection and thumbnails after each history operation, verify PNG centering and scaling, test hidden paper export and check malformed input.
* `python3 shell/painting-faults.py` mutates private copies to verify the tests reject unwanted stationary spray, a round tilted Pencil, an ignored eraser end, stale rendered tiles, incorrect selection after reorder and lost export transparency.
* `python3 shell/check-faults.py --painting` runs the shell fault checks in 2B mode. The native checks also exercise Delete from an unselected layer’s context menu and Escape in shortcut search followed by E.
* The [expanded stress run](../bench-results/2B-stress-reuse.txt) passed all 36 cases. It adds the upright 300 px Pencil at both zooms to the previous 65° cases.
* The [six-scale workflow](../test/PaintingScales.swift) paints through a mirrored and rotated view with each brush, checks locked layers and thumbnails and compares the encoded PNG at simulated backing scales 1, 1.25, 1.5, 2, 2.25 and 3. AppKit controls were exercised at the physical display’s actual scale.
* Startup checks shortcut collisions after converting names to AppKit keys. The injected lower-case b clashes with B. Native checks also cover ring and triangle drags, retained settings across brush switches, Backspace clearing a layer in one undo step and rejection on a locked layer.
