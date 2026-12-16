# Final Cintiq session · December 15, 2026

Seven exercised the combined Editing app on the mapped Wacom DTH246. This is an operator report. The earlier [input probe](probe/results/session.md) contains the instrumented measurements. No pen steps were requested on the Dell.

| Test | Result reported in the session |
| --- | --- |
| 1 · Pro Pen 3 | Hover, pressure, fast and slow drawing, and lifting passed. |
| 2 | Intersection erase and Undo passed. |
| 3 | Ellipse creation, picking, moving and restyling passed. |
| 4 | Anchor and handle drags and inserting an anchor passed. |
| 5 | Local width changes passed. |
| 6 | Connect worked after explaining the separate action. Moving an endpoint in Edit was easily mistaken for joining. |
| 7 | Simplify reduced the anchors but introduced visible corners in a smooth wavy stroke. |
| 8 | Filling a closed outline from a reference vector layer passed. |
| 9 | OpenRaster save, document close, reopen and further editing passed. |
| 10 · Pro Pen 2 | Physical erasing worked with Brush. Fill still filled with the eraser end. The palette lacked an override indication. |
| 11 · Art Pen | A Path color dropdown covered Settings. Seven confirmed the layout fix and barrel rotation. |
| 12 | Tilt direction including diagonals passed. |
| 13 | Smudge and Blender passed. |
| 14 | Group membership and dragging were initially unclear. Seven confirmed the revised drag behavior and indentation, then clipping, Multiply and visibility. |
| 15–17 | Mirrored lasso, pen-only selection operations, transform, edge clipping and Undo passed. |
| 18–19 | Cross-document paste, switching tabs and painting while saving passed. |
| 20 | Editing control points and handles at high canvas zoom passed. |

## Changes after the pen was put down

* The physical eraser now bypasses drawing tools such as Fill. Proximity temporarily highlights Eraser and updates the status line. The original tool stays selected internally. Finish or cancel a floating transform before erasing.
* Simplify fits cubic curves with shared tangent directions. Strong direction changes are treated as corners. The choice is geometric, so a tight turn can still be classified as a corner. Existing strokes change only when Simplify is applied again.
* Control point exposes Drag to connect and Tap two ends directly. A green ring indicates a target. The preview snaps to it and a message confirms the join or explains a miss. Edit still moves points without joining them.

These three revisions initially had automated coverage only. The session did not measure end-to-end latency, qualify a high-density display, exercise a full application restart or physically test crash recovery. The separate speed findings remain open.

## Cintiq retest

Seven confirmed that Round draws again on the Cintiq after restoring the round tip and pressure-driven size. The saved preset used Twist for size, which produced zero width at zero rotation. The automated check covers pixel and vector layers with missing, zero and nonzero rotation. The new zero-width warning was not part of the physical check.

Seven confirmed all nine panel and rendering revisions. The stretched vector stroke stayed smooth, and editing overlays stayed inside the canvas. Both panel dividers, row blend modes, lock icons and alpha lock, the paper picker, color swatches and swapping, shape icons and numeric field alignment passed.

The physical eraser temporarily took over from Fill and restored it afterward. Simplify worked after selecting the stroke. Seven found Drag to connect much more obvious and successfully joined two endpoints. Tap two ends still has automated coverage only.

### Open usability follow-up

Make the selection requirement visible next to disabled Simplify. Seven had a vector layer selected and needed guidance to select a stroke with the Object tool. Suggested hint for an empty selection is “Tap a stroke or drag around it to enable Simplify.”
