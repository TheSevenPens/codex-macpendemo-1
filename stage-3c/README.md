# Stage 3C · Selections for Mac

Build with `./mac selections-bundle` or run with `./mac selections`. This configuration includes [Depth](../stage-3a/README.md) and [Brushes](../stage-3b/README.md).

## Select and paint

Press S and choose Rectangle, Ellipse, Lasso, Polygon or Magic wand. Drag with Control to constrain the rectangle or ellipse, or hold Command to start from its center. Lift to close a lasso. For a polygon, tap the first point again or double-click the last corner.

Choose New, Add, Subtract or Intersect with the pen. Shift adds, Option subtracts and Shift with Option intersects. Adjust by sets the distance for Grow, Shrink and Feather in the Select menu. Command-D clears a selection. Command-Shift-D restores the previous one. Hiding the outline leaves the selection in force.

The six brushes, Clear and Fill respect the selection on paint layers and masks. Cut and Copy take pixels from a paint layer. Paste adds a layer in the same position within this app. Select G for the bucket. To put flats beneath line art, choose the layer below the lines, set Sample to All visible, and tap inside a region. Close gaps defaults to four pixels. Set it to zero for fine channels. Expand grows the fill under line edges.

## Transform

Press V or Command-T on a paint layer. The box follows the selection or the bounds of the layer's paint. Drag to move, pull a corner to scale or drag the circular handle to turn. Shift constrains scaling. Set Proportions to Free for independent width and height. Type offsets, percentages and angle in the dock. Auto uses nearest sampling for whole-pixel moves and quarter turns at unit scale. Bilinear and bicubic are also available.

Enter or Apply commits one history step. Escape or Cancel discards the preview. **Apply discards paint outside the canvas.** Check the count before applying. Undo restores the original layer and selection. The fast drag image floats over the stack, so blends, masks and layers above the target can look different during a drag. Release shows the exact composite using the original pixels.

Export a PNG before closing. Editable layers and history remain in memory only.

## Checks

Run `./mac test --filter SelectionChecks`, `./mac selections --selftest` and `./mac selections --selftest --stress`. The [core tests](Regions.swift) cover the six brushes, shape coverage, region operations, masks, line gaps, clipboard source pixels, flipping, quarter turns, preview, clipping and undo. The native workflow uses scripted events in a mirrored and rotated view at six zoom levels. See the [combined pen session](../PEN-SESSION.md). Trusted input checks remain separate. See [timings](../PERFORMANCE.md#selections-on-wacom-dth246).
