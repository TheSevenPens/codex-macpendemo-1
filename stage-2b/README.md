# Stage 2B · Layer and image workflow

Launch with `./mac paint` or build the local `.build/Painting.app` with `./mac painting-bundle`. The Stage 2A configuration remains available with `./mac studio`. Both use the same native [canvas](../stage-2a/Canvas.swift), [document model](../shared/Painter.swift) and [Mac shell](../shell/mac). This checkpoint builds on the Stage 2A test work at effffb5. The speed gate has outstanding failures, so there is no completion tag.

## Try the workflow

1. Use File → Import layer to bring in a PNG or JPEG. The image is centered at its original size or reduced proportionally to fit. Import creates one undo step.
2. Lower the sketch opacity and lock it. Add an ink layer with +. The grip moves a layer. Double-click its name to rename it. The layer menu also offers duplicate, visibility, alpha lock, clear and delete.
3. B selects Round. E toggles Eraser or erases temporarily while held. Use I to pick a color or hold Option during a contact. X swaps foreground and background. Tab hides the surrounding panels. The question mark opens searchable shortcuts.
4. Hide the sketch. Export PNG with transparency to omit paper or PNG on paper to include it. Export preserves the document dimensions. A PNG cannot reopen the layer stack or undo history. Closing the app discards the editable document.

[Artwork.swift](Artwork.swift) bridges the premultiplied tile store and ImageIO. [Automated examples](../test/ArtworkTests.swift) cover alpha round trips, opaque white marks, locked layers, duplicate isolation, reordering, undo, redo and alpha lock.

## Remaining Stage 2B work

The additional brushes, brush settings flyout, stroke preview, curve editor, promoted settings, full color controls and favorites remain ahead. Stage 2B qualification and physical acceptance are pending. Physical testing belongs at the end of the stage.
