# Vector ink on macOS

Run `./mac vectors` or build the local Vectors app with `./mac vectors-bundle`. Choose Layer → New vector layer. The diamond marks editable strokes and the star marks a reference. View → Show vector paths draws center lines above the artwork. At 200% or more it adds anchors. The overlay never enters exports.

Use Round, Pencil or Airbrush. Smudge and Blender need pixels. Choose an eraser mode in Brush options, then use E, brush erase mode or the physical eraser end. Whole line removes the line under the eraser. To intersection stops at crossing center lines. Choose whether reference layers or all visible vector layers contribute stops. Touched part cuts a gap the width of the eraser. The eraser uses the paths present when the swipe began. It updates the affected tiles during the swipe and commits the preview on lift. Undo reverses the whole swipe.

V transforms whole strokes. A selection cutting across a mark requires rasterizing first. A compatible Normal vector-on-vector merge joins the stroke lists. A pixel merge or applying a layer mask bakes the result into pixels. Save as OpenRaster to keep the original marks. A changed fallback picture becomes a separate hidden layer. This version uses a native stroke schema with a studio-1 engine identifier.

Freehand strokes on pixel and vector layers share a cubic Hermite curve through the filtered pen positions. The first dab appears immediately. Each segment normally waits for one more sample to estimate its end direction. A pause of 35 ms or a pen lift finishes pending work. The app subdivides more finely on bends and at higher zoom, then places dabs by distance. This works with stabilization set to zero. Existing saved strokes and geometric shapes keep their original geometry.

The editable vector center line uses a pressure-aware piecewise linear fit of that reconstructed path. The renderer keeps the original dab positions and brush dynamics alongside the anchors. This uses more space than regenerating marks from control points. Intersection tests on curved segments use adaptive flattening. The app has no vector masks, SVG support or touch input.
