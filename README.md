# codex-macpendemo-1
Mac agent build (devnotes #151)

[Cintiq test results](PEN-SESSION.md) · [Launcher and checks](LAUNCHER.md) · [Findings](REVIEW.md) · [Guided physical test](probe/GUIDED-SESSION.md) · [Performance log](PERFORMANCE.md)

From this checkout, run `./mac stage` to open the canvas and `./run-checks.sh` for functional checks. The two-display speed gate is separate. See the review for its outstanding Dell failures.

## Current Mac controls

Open Editing.app or run `./mac editing`. Drag the inner edge of either panel from 240 to 480 points. Double-click the edge to reset it. The app remembers the two widths and reserves at least 320 points for the canvas when the window shrinks.

* Click either overlapping swatch or the paper chip for a color wheel, RGB and hex values, and shared favorites. The arrows swap colors. The small black and white squares reset them.
* The checkerboard locks transparency. The padlock locks the layer. Click the blend abbreviation on a layer to preview or change its mode. Click the percentage to focus the opacity field.
* In Shape, pick one of the four icons. The active shape stays highlighted. Canvas guides and control points clip at the viewport.
* Round ink automatically uses closer spacing. Adjusting Spacing in Brush Settings overrides automatic spacing. Stretched vector curves gain dabs and shortened curves lose dabs. Previously saved pictures keep their original marks until edited.

## Pen tester

Run `./mac tester` for the Stage 1 canvas or `./mac tester --guided` for the optional walkthrough. See [Stage 1 checks and status](STAGE1.md).

## Stage 2A · Native Mac painter

Run `./mac studio` or `./mac bundle` for a local Studio.app. See [controls, limitations and checks](stage-2a/README.md). Paintings remain in memory until the window closes.

## Stage 2B · Painting for Mac

Use `./mac paint` or build Painting.app with `./mac painting-bundle`. See [brushes, color, layers and PNG export](stage-2b/README.md).

## Stage 3A · Depth

Launch with `./mac depth` or package with `./mac depth-bundle`. See [compositing controls and tests](stage-3a/README.md).

## Stage 3B · Brushes

Use `./mac brushes` for [wet brushes, dynamics, stabilizer and symmetry](stage-3b/README.md).

## Stage 3C · Selections

Run `./mac selections` for the combined painter or build `.build/Selections.app` with `./mac selections-bundle`. See [selection, fill and transform controls](stage-3c/README.md). Export flattened PNG before closing.

## Stage 4 · Documents

Build the current native editor with `./mac documents-bundle` or run `./mac documents`. See [tabs and reference images](stage-4a/README.md) and [editable OpenRaster saves, file compatibility and recovery](stage-4b/README.md). Use Command-S to keep layers. Export PNG makes a flat image.

## Stage 5 · Vector layers and editing

Run `./mac editing` or build `.build/Editing.app` with `./mac editing-bundle`. This includes [vector strokes and erasing](stage-5a/README.md) and [shapes, control points, joining, restyling and path fill](stage-5b/README.md).
