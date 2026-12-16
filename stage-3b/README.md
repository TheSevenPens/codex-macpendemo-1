# Stage 3B · Brushes

Run `./mac brushes` or package `.build/Brushes.app` with `./mac brushes-bundle`. The six brush icons include Smudge and Blender. Open Settings beside Brush Options. The preview and categories stay visible while you scroll. The eye beside each control pins it in the dock.

| Category | Controls |
| --- | --- |
| Basics | Size, opacity and brush-specific controls such as hardness, flow or mixing |
| Stroke | Spacing, scatter, minimum width and taper |
| Tip & texture | Tip shape, orientation, texture and scale |
| Smoothing | Position and pressure smoothing, their amounts, stabilizer and catch-up |
| Dynamics | Sensor → Characteristic and the response curve |
| Symmetry | Mirror modes and radial copies |

In **Dynamics**, the left menu selects the sensor and the right menu selects the brush characteristic. For example, **Pressure → Size** makes pressure control stroke width. Choose a characteristic on the right to see its current sensor. Change the left menu to assign a different sensor. The dock abbreviates Characteristic to Aspect. Drag the two nodes or change Bend for that pairing. Each brush remembers one input per output. Select Fixed to disable a driver. Speed saturates at 2,000 screen points per second. Scatter uses deterministic random offsets. Texture multiplies coverage in document space.

Smudge carries a premultiplied patch along the stroke. Length controls how much it retains and Strength controls how much is deposited. All layers samples the visible stack without paper. Blender adds foreground color. An empty layer with no source produces no edit with ordinary Smudge. Erasing and painting on masks use coverage instead of transporting color.

The stabilizer distance is measured before smoothing in screen points. Catch up brings the brush to the last contact on lift. Symmetry lives in document space. Drag the circular handle at the center of the guides to reposition them. These stroke controls are shared across brushes in the current document.

See [motion tests](MotionTests.swift) and [performance](../PERFORMANCE.md#brushes-on-wacom-dth246). See the [combined pen session](../PEN-SESSION.md). Trusted input checks remain separate. The app still exports flattened PNGs and has no editable file format.
