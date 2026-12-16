# [Stage 0](stage-0) • Foundations

[Brief](https://github.com/TheSevenPens/devnotes/issues/151) • macOS 27.2 arm64 • guide dc55a6572796baa0312613b188d98682723e1634
Run commands from this directory. Automated checks passed. [Speed gate](PERFORMANCE.md) failed on the Dell. [Cintiq probe completed](probe/results/session.md). Stage 0 remains untagged pending speed qualification. [Final review](REVIEW.md). Diagnostic canvas only, no editor or undo.

## Reading log

Reviewed selected sections in this order (previewed stage 0 for dependencies, revisited format and worked example during setup).
1. [vision.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/vision.md)
1. [build-a-pen-mac-app/README.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-mac-app/README.md)
1. [build-a-pen-web-app/using-with-an-ai-agent.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/using-with-an-ai-agent.md)
1. [build-a-pen-web-app/specs/README.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/specs/README.md)
1. [build-a-pen-web-app/specs/implementation-order.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/specs/implementation-order.md)
1. [build-a-pen-web-app/specs/stage-0-foundations.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/specs/stage-0-foundations.md)
1. [build-a-pen-web-app/0-is-pen-data-arriving.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/0-is-pen-data-arriving.md)
1. [build-a-pen-web-app/4-recordings.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/4-recordings.md)
1. [build-a-pen-web-app/3-display.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/3-display.md)
1. [build-a-pen-web-app/painter/1-view.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/painter/1-view.md)
1. [build-a-pen-web-app/performance.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/performance.md)
1. [build-a-pen-web-app/tile-sizes.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/tile-sizes.md)
1. [build-a-pen-web-app/testing-with-real-input.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/testing-with-real-input.md)
1. [painting-app-ui/shell-spec/benchmark.md](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/painting-app-ui/shell-spec/benchmark.md)
Also consulted [Corpus v8](https://github.com/TheSevenPens/StrokeCorpus/blob/main/FORMAT.md). Skipped Windows-only prerequisites, later stages, example implementations and other builds.

## Commands

* `./mac stage` opens the test bench. Use the recording menu or draw. Escape cancels.
* [./run-checks.sh](run-checks.sh) runs Swift Testing and [--selftest](stage-0/main.swift). [Check report](CHECKS.md).
* `./mac stage --gate` uses both screens in sequence. Keep the benchmark in front.
* [Probe](probe/results/README.md) and [porting notes](ASSUMPTIONS.md).

For the final comparison, also consulted the [Windows frame guidance](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-windows-app/3-frames-and-speed.md) on uploads and cache costs.

[Reusable guided pen session](probe/GUIDED-SESSION.md) covers the participant experience, timing, retry rules and preparation for other platforms.

## [Stage 1 • Pen tester](stage-1)

Run `./mac tester` for free drawing or `./mac tester --guided` for the optional physical check. The tester opens on the Wacom if connected. Brush changes select Width, Opacity, Tilt direction, Tilt amount or Rotation. Clear removes all marks. This diagnostic has no save, undo, layers, zoom, color controls or touch drawing. The eraser end marks red.

Automated checks passed. Seven confirmed tilt and rotation on the Cintiq. Other physical checks have no recorded verdicts. No Stage 1 completion tag yet. Started from f6a477f after the user explicitly moved on from the outstanding Dell baseline failure. This stage shares Core.Sample, fixtures, replay decoding and the view display-link approach with Stage 0. It uses its own GPU stroke mask and canvas rather than the fixed-size document brush.

[Checks and limitations](STAGE1.md) · [Automated runner](run-checks.sh) · [Performance](PERFORMANCE.md) · [Spec](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/build-a-pen-web-app/specs/stage-1-pen-tester.md)

Additional reading in the pinned guide, under docs/build-a-pen-web-app. Reviewed stage-1-pen-tester, checklist, 6-live-input, performance, the applicable check tables for Layers 0–5, and implementation-order. No other implementation used.

## [Stage 2A · Studio](stage-2a/README.md)

Use `./mac studio` for the native AppKit window, `./mac studio --gallery` for the control gallery and `./mac studio --selftest` for unattended checks. Build a standalone copy with `./mac bundle`. The 2A engine checkpoint at 995da7b continues from the Stage 1 working tree. The Mac shell was built locally at Seven’s request because the pinned guide supplied only web and Windows implementations. It reads the pinned shell JSON files unchanged. Shell and canvas regression checks passed. Full qualification remains open. Physical testing waits until after 2B.

## [Stage 2B · Painting](stage-2b/README.md)

Run `./mac paint` for the editor, `./mac paint --selftest` for functional checks and `./mac paint --selftest --stress` for accelerated workload measurements. Use `./mac painting-bundle` to package the local app. Studio remains available separately.

Painting exports a flat PNG. Closing loses the layer stack and history. Touch input, blend modes, layer groups, masks, selections, transforms and fill are unavailable. [Performance results](PERFORMANCE.md) are separate from the [combined pen session](PEN-SESSION.md).

## [Stage 3A · Depth](stage-3a/README.md)

Run `./mac depth`, `./mac depth --selftest` or `./mac depth --selftest --stress`. The signed local app is `.build/Depth.app`. The previous Painting configuration remains available. See the [combined pen session](PEN-SESSION.md).

## [Stage 3B · Brushes](stage-3b/README.md)

Use `./mac brushes`, `./mac brushes --selftest` or `./mac brushes --selftest --stress`. See the [combined pen session](PEN-SESSION.md).

## [Stage 3C · Selections](stage-3c/README.md)

Use `./mac selections` for the current editor, `./mac selections --selftest` for the native workflow or `./mac selections --selftest --stress` for 4000 × 3000 timings. Build the standalone local app with `./mac selections-bundle`. The other configurations remain available separately.

Stage 3 paints on one target at a time and has no touch gestures. Applying a transform clips pixels beyond the canvas, even if they were visible while dragging. PNG export flattens the artwork. Closing discards the editable layer stack, masks and undo history.

## [Stage 4A · Tabs](stage-4a/README.md)

Use `./mac tabs`, `./mac tabs-bundle` or `./mac tabs --selftest`. Command-N creates documents and Command-W closes a tab. Export PNG before closing this configuration.

## [Stage 4B · Documents](stage-4b/README.md)

Launch the current editor with `./mac documents`, package it with `./mac documents-bundle`, or run `./mac documents --selftest`. Command-O opens OpenRaster, PNG, JPEG and WebP files. Command-S writes editable OpenRaster. Use Help → Storage for local recovery information. Opening external files can clip pixels outside the page. Other apps may show simplified layers. Selections and history are session-only.

## [Stage 5A · Vectors](stage-5a/README.md)

Use `./mac vectors`, `./mac vectors-bundle`, or `./mac vectors --selftest`. The vector eraser follows center lines. See the [combined pen session](PEN-SESSION.md).

## [Stage 5B · Editing](stage-5b/README.md)

Use `./mac editing` for the latest painter, `./mac editing-bundle` for Editing.app or `./mac editing --selftest` for the automated workflow. Choose a vector layer before using Object or Control point.
