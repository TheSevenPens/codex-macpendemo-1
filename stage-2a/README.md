# Stage 2A • First engine checkpoint

Run `./mac test` from the repository root. This checkpoint runs without a window or tablet. It follows the [engine order](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/specs/implementation-order.md) from the Stage 1 working tree at 82bc1b1. Seven confirmed the two angle fixes. The full Stage 1 physical checklist remains untagged.

[Painter.swift](../shared/Painter.swift) uses the existing Sample, ViewMap and recording decoder. Each document owns its view, layer stack, active stroke and history. Brush settings and color follow the user across documents. A stroke accumulates maximum coverage in sparse 64 × 64 masks. Preview and commit use the same premultiplied RGBA calculation. Cancel discards the masks. History holds before and after tile data for changed tiles only, and retains deleted layers. The budget tracks pixel payloads plus estimates for layer operations, not total process memory.

[PainterTests.swift](../test/PainterTests.swift) covers the following cases.

* Replay the fast fixture at 4000 × 3000 and compare a painted pixel across preview, commit, undo and redo.
* Measure 0, 16 and 32 painted pixels at 5%, 45% and 80% pressure with a 10–80% curve. Check that a separate eraser curve leaves those widths intact.
* Cross a 20% stroke and verify 20% coverage, then overlay another stroke for approximately 36%.
* Erase through a rotated, mirrored and zoomed view. Check the red layer below, cancel, commit, undo, redo and resume painting.
* Change focus to a 1001 × 777 document. Exercise layer operations, an edge tile and history eviction without changing the first document.
* Paint 60 separate marks, then undo and redo 50. This is a focused history test. The full long-session workload remains outstanding.

## Remaining work

Smoothing, taper, complete view controls, saved-state tracking, live canvas integration, native shell, conformance, performance and physical qualification remain open. The guide provides web and Avalonia shells. No Mac shell was present in the pinned guide or in the upstream tree at f7e262a. A native window decision is needed before UI integration.
