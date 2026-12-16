# Stage 3B · Brushes

Run `./mac brushes` or package `.build/Brushes.app` with `./mac brushes-bundle`. The six brush icons include Smudge and Blender. Click the gear beside Brush Options to open Settings. Paint and Erase sit below the pinned controls. The preview and categories stay visible while you scroll. The eye beside each control pins it in the dock.

| Category | Controls |
| --- | --- |
| Basics | Size, opacity and brush-specific controls such as hardness, flow or mixing |
| Stroke | Spacing, scatter and taper |
| Tip & texture | Tip shape, orientation, texture and scale |
| Smoothing | Position and pressure, each with a mode and amount on one row |
| Symmetry | Mirror modes and radial copies |

**DYN** opens the sensor and curve for the value beside it. A highlighted **DYN ✓** means a sensor is assigned. The eye pins the whole row, including DYN, to Brush Options. Click another DYN button to switch directly. Escape closes the popup.

Size and Opacity are in Basics, along with Flow for Airbrush and Strength for Smudge and Blender. Look for Scatter under Stroke and Tip angle under Tip & texture. For pressure-sensitive width, open Size’s DYN and choose Pressure. **Minimum size** at the bottom of Size dynamics sets a pixel floor for nonzero diameters, including taper, even with Dynamics off. Drag the bottom dot horizontally to set the low threshold and the top dot to set where the response reaches full strength. Bend adjusts the curve between them. Reset restores the full range and a straight response. Each brush remembers one input per output. Select **Dynamics off** to disable sensor control for the selected characteristic. Speed saturates at 2,000 screen points per second. Scatter uses deterministic random offsets. Texture multiplies coverage in document space.

Smudge carries a premultiplied patch along the stroke. Length controls how much it retains and Strength controls how much is deposited. All layers samples the visible stack without paper. Blender adds foreground color. An empty layer with no source produces no edit with ordinary Smudge. Erasing and painting on masks use coverage instead of transporting color.

Each smoothing row has one eye that pins both controls. OFF keeps the amount for later. BAS applies Basic smoothing (0–100). Position also offers PULL for Pulled string. It shows the same position amount as a length in screen pixels (0–50 in half-pixel steps). The brush catches up to the pen on lift. The separate document stabilizer has been removed. Freehand curve reconstruction also runs with smoothing off.

Symmetry lives in document space. Drag the circular handle at the center of the guides to reposition them. These stroke controls are shared across brushes in the current document.

See [motion tests](MotionTests.swift) and [performance](../PERFORMANCE.md#brushes-on-wacom-dth246). See the [combined pen session](../PEN-SESSION.md). Trusted input checks remain separate. The app still exports flattened PNGs and has no editable file format.
