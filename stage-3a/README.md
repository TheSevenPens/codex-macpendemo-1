# Stage 3A · Depth for Mac

Build the standalone local app with `./mac depth-bundle`. Run `./mac depth` for the editor. Built from 14e6801 with the previous speed issue deferred. The earlier stage tags remain open.

## Shading a drawing

1. Select the layer below Ink and paint the flat colors. Click the folder to wrap it. Select the flats again and add a new layer. It inherits the same parent.
2. Select Clip and click the N below the layer name to choose Multiply. Wider panels show the full mode name. Click the percentage to edit opacity. Hover over a mode to preview it. Dismiss the menu to cancel. Add another clipped layer set to Screen for light. Clipping uses the base’s alpha and mask independently of its opacity.
3. Select the group. Isolated blends the children together first. Pass-through applies the group’s opacity to each child. Use the arrow to fold it. Drag the layer name, thumbnail or grip onto the folder. Release when the whole folder row highlights. The folder expands and the layer becomes its top child. Each of the first three levels indents the thumbnail and text by 16 points. A thin line indicates a reorder instead. Use Move out of group in the row’s context menu to leave a group.
4. Add a mask. The selected thumbnail and status line show the target. Black and the eraser hide, white reveals. Shift-click the mask to disable or enable it. Backspace resets it to white. Applying a mask bakes it into a paint layer. Removing it keeps all original pixels.
5. Select the group and add an adjustment above it. Hue, saturation and lightness or Levels show sliders. Invert has no parameters. The eyedropper can sample a single layer or the visible composite. Merge Down combines two layers on their own and warns if the picture changes.

Blending uses 8-bit sRGB. Only PNG export is available. Export before closing. Adjustment previews, blend previews and the selected paint target do not add history entries.

## Checks

`./mac test --filter DepthChecks` exercises [color, clipping, masks, history and compositing](CompositingTests.swift). `./mac depth --selftest` runs the [native workflow](../stage-2a/DepthChecks.swift), including exact live and committed Metal comparisons for scripted dabs and a decoded transparent export. `python3 shell/painting-faults.py` tests controlled regressions in private source copies. See [timings](../PERFORMANCE.md#depth-on-wacom-dth246) for limitations and results.

Physical input remains deferred. Scripted events and tests at simulated display scales do not establish tablet accuracy or system menu hover behavior with a pen.
