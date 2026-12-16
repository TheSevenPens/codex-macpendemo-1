# Editing vector strokes on macOS

Launch with `./mac editing` or package the local app with `./mac editing-bundle`. Start with Layer → New vector layer. Choose a dry brush and a foreground color. Switch on View → Show vector paths to see the center lines.

| Tool | How to use it |
| --- | --- |
| Shape (U) | Choose Line, Polyline, Rectangle or Ellipse from the four icons. Drag a line, rectangle or ellipse. Shift constrains the angle or proportions. Option draws from the center. For a polyline, tap each corner and choose Finish polyline or double-click. On a pixel layer these shapes become paint. |
| Object (O) | Tap a center line or enclose whole strokes with a rectangle or lasso. Shift adds strokes. Drag a selected line to move it. Choose whether to scale line widths before using Transform. Apply or cancel in the transform controls. |
| Object options | Change brush, size or opacity. Use foreground recolors the strokes. Simplify fits smooth curves using the chosen tolerance in document pixels and retains sharp turns. Copy and Paste keep the strokes editable in the app. |
| Control point (P) | Hover to see anchors. Drag an anchor or its handle. Tap between anchors to insert one. Switch corner changes the tangent behavior. With Line width, drag an anchor up to thicken or down to thin it. |
| Connect | In Control point, choose Drag to connect. Drag from an orange dot and lift when the other end has a green ring. For close ends, zoom in, choose Tap two ends, tap both ends and choose Connect selected ends. A straight segment joins the two positions. Choose both ends of one stroke to close it. |
| Fill (G) | Mark the ink layer as a reference. Select a pixel layer under it. Set Sample to References and To paths to On. Tap inside the outline. Include path also colors the adjacent boundary pixels. |

Save as OpenRaster with Command-S. PNG flattens the result. Other apps see a picture of each vector layer. See [vector storage and eraser behavior](../stage-5a/README.md).

## Limits

Preview redraw cost grows with the layer. Dragging an anchor or handle resamples the changed segments along their new arc length. Unchanged segments keep their original marks. The app interpolates captured brush values and reuses nearby scatter offsets. It cannot reconstruct an unrecorded sequence of pen events. Curves are flattened for hit testing and fill. Center-line barriers use the document pixel grid and a four-neighbor fill. Expansion and antialiasing are bypassed when these barriers are present. Open center lines can leak even if their painted edges touch.

Run `./mac editing --selftest` for the native shell workflow and `./mac editing --selftest --stress` for the separate timing exercise. These commands need no pen input.
