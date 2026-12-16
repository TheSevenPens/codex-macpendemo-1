# Documents for macOS

Build with `./mac documents-bundle` and open `.build/Documents.app`, or run `./mac documents`. This includes the painting tools from Stage 3 and [document tabs](../stage-4a/README.md).

## A drawing and a reference

1. Press Command-N and choose A4 for 2480 × 3508 pixels. Choose a name and background. Use Swap for landscape.
2. Press Command-O or drop an image onto the canvas to open a reference. Drop on Layers to import into the current document instead.
3. Press I and pick a color. Select the drawing's tab and press B. The brush and foreground color carry across tabs.
4. In the reference, press S to select a region and Command-C to copy. Switch back and press Command-V. Move it into place, then press Enter. Apply clips pixels beyond the page edges.
5. Command-S saves the drawing as an editable `.ora` file. Command-Shift-S chooses a new destination. Command-W closes the current tab. Each document has its own undo history. A dot means that the current step differs from the one on disk.

A reference opens clean and Save asks for an OpenRaster destination. Open Recent holds up to ten paths. A changed file triggers a warning before replacement. Editing can continue during encoding. If you paint after a save starts, that stroke stays unsaved until the next save.

## File contents

The file contains the layer tree, paint, visibility, opacity, all 17 blend settings, pass-through and isolated groups, masks including disabled masks, clipping, locks, adjustments and paper. It includes a merged PNG and a thumbnail. The app keeps editable originals alongside masks and clipping fallbacks. Other applications may display simpler results, especially for adjustments, group clipping and blend modes. A newer layer type opens locked. The reader preserves its source picture and attached data. A conflicting external edit is also kept as a hidden pixel layer.

Selections, undo history, zoom, pan and pending transforms stay in memory. Finish a transform before saving. PNG export flattens the document. Opening other apps’ files crops paint beyond the canvas and reports discarded pixels. There is no PSD support, touch input, color-profile management or cloud sync. Opening a large file can pause the UI. Archive size and aggregate member bytes are capped at 1 GiB. ZIP64 is unsupported.

## Recovery

A recovery copy is queued after about three seconds without a change, or after a minute of continuing edits, when the document is between strokes and transforms. Recovery does not clear the dot or write to the artist's file. Choose Help → Storage for usage and location. Each running app locks its own recovery directory. On restart, choose the drawings to recover from inactive sessions. Save recovered tabs to a chosen destination. Discard All requires confirmation.

A save writes a temporary sibling, synchronizes it, rechecks the last observed disk state and renames it over the destination. Killing the process before replacement may leave a hidden temporary file. The previous complete drawing remains readable. These are local copies, not a backup strategy.

## Verification

The [round-trip checks](../stage-4a/Files.swift), [process interruption probe](../stage-4a/Crash/main.swift), [independent fixture](../shell/foreign-ora.py), and the native workflow are included in `./run-checks.sh`. Use `./mac documents --selftest --stress` for the ten-layer save benchmark. See the [review](../REVIEW.md) for interoperability and remaining hardware checks.
