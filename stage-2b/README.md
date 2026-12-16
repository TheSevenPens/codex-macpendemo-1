# Stage 2B · Layer and image workflow

Launch with `./mac paint` or build the local `.build/Painting.app` with `./mac painting-bundle`. The Stage 2A configuration remains available with `./mac studio`. Both use the same native [canvas](../stage-2a/Canvas.swift), [document model](../shared/Painter.swift) and [Mac shell](../shell/mac). This checkpoint builds on the Stage 2A test work at effffb5. The speed gate has outstanding failures, so there is no completion tag.

## Try the workflow

1. Use File → Import layer to bring in a PNG or JPEG. The image is centered at its original size or reduced proportionally to fit. Import creates one undo step.
2. Lower the sketch opacity and lock it. Add an ink layer with +. The grip moves a layer. Double-click its name to rename it. The layer menu also offers duplicate, visibility, alpha lock, clear and delete.
3. B selects Round. E toggles Eraser or erases temporarily while held. Use I to pick a color or hold Option during a contact. X swaps foreground and background. Tab hides the surrounding panels. The question mark opens searchable shortcuts.
4. Hide the sketch. Export PNG with transparency to omit paper or PNG on paper to include it. Export preserves the document dimensions. A PNG cannot reopen the layer stack or undo history. Closing the app discards the editable document.

[Artwork.swift](Artwork.swift) bridges the premultiplied tile store and ImageIO. [Automated examples](../test/ArtworkTests.swift) cover alpha round trips, opaque white marks, locked layers, duplicate isolation, reordering, undo, redo and alpha lock.

## Brushes and color

Choose Round, Airbrush, Pencil or Eraser in Brush Options. Airbrush can continue spraying while stationary. Pencil projects tilt through the current view and anchors grain in document coordinates. Settings opens a recorded stroke preview and a pressure curve. Use the eye beside a setting to show it in the dock. The preview has its own temporary document.

Use the outer ring for hue and the triangle for saturation and value. The RGB and hex fields edit the same foreground color. Click an empty favorite to store the current color, click a filled one to recall it, drag to reorder or use the context menu to clear it.

## Automated checks

Run `./run-checks.sh` for the shared suite and native checks. The [brush tests](../test/BrushTests.swift) include stationary spray, tilt under view transforms, undo and a pixel comparison between live and committed Pencil output. The [color tests](../test/ColorTests.swift) exercise 5,832 RGB round trips, hue through gray and triangle boundaries. [Native checks](../stage-2a/PaintingChecks.swift) send Option-click events through a rotated, mirrored view and check preview isolation and PNG output across themes.

Run `./mac paint --selftest --stress` for accelerated replay. The [first run](../bench-results/2B-stress-first.txt) passed 33 of 34 cases. At Fit with a 300 px Pencil and 65° tilt, frame work reached 39.53 ms p95 and lift took 174.07 ms. The engine now limits work to the projected ellipse bounds and caches the 256 coverage colors for empty unlocked tiles. The [rerun](../bench-results/2B-stress.txt) passed all 34, including that Pencil at 3.14 ms p95 and 16.83 ms lift.

The workload covers four brushes at Fit and 200%, large tips, imported pixels, a thumbnail toggle, stationary spray and end taper. Each case requires one history edit, less than 150 ms for lift and mean work below one 60 Hz frame for each simulated second. The clock is synthetic and the render target is offscreen. These figures exclude physical display timing and interactive panel drawing.

## Remaining qualification

The real-time 2B gate, broader shell conformance and physical acceptance remain open. Save pen input for the end. There is no editable document format. Export finished images before closing.
