# Stage 2A · Studio for Mac

Run `./mac studio` from the repository root or build a local application with `./mac bundle` and open `.build/Studio.app`. The bundle includes its own resources and uses an ad hoc signature for this Mac. It does not require Xcode's GUI. The build uses the Command Line Tools. No system settings or driver remapping are required.

**Paintings live in memory.** The close dialog lets you keep painting or discard the document. There is no file saving or export at this stage. Theme, folded sections and window geometry persist separately. Studio prefers the Wacom display.

## Using Studio

The document starts at 4000 × 3000 pixels with three transparent layers on white paper and the middle layer selected. Press B for Round. Tap E to toggle the eraser or hold E while drawing to erase temporarily. Use [ and ] for brush size. Round and Eraser remember separate pressure curves, smoothing, taper and opacity. Click the color swatch to adjust RGB or enter a six-digit hex color. Click the paper swatch to use the same wheel, hex field, RGB values and favorites for paper color.

Hold Space and drag to pan. Scroll to zoom about the cursor. Use ⌘0 to fit and ⌘1 for one device pixel per document pixel. The 4 and 6 keys rotate by 15°, 5 resets rotation, and M mirrors horizontally. The status bar includes vertical mirroring and an editable angle. Undo and redo use ⌘Z and ⇧⌘Z.

## Implementation

The [shell spec](https://github.com/TheSevenPens/devnotes/blob/dc55a6572796baa0312613b188d98682723e1634/docs/painting-app-ui/shell-spec/README.md) supplied the [tokens, commands and icon paths](../shell/spec). The native [MacShell target](../shell/mac) uses AppKit. The menu bar belongs to macOS. Quit lives in the app menu. File has no other 2A command. The [client](main.swift) supplies a snapshot, command handling, values, held keys, and an app-owned canvas. The shell owns preferences, keyboard dispatch, the resizable side panels, notices and popovers. The [control gallery](../shell/mac/Gallery.swift) opens with `./mac studio --gallery`.

The [engine](../shared/Painter.swift) keeps a sparse 64 × 64 stroke mask, applies stroke opacity once and stores before and after tiles. End taper replays the smoothed path into a fresh mask on lift. The [canvas](Canvas.swift) queues input, spreads equal-time bursts within a frame and drains on a display link. It also drains before command changes to preserve ordering. The [Metal presenter](Display.swift) uploads changed tiles into a document-sized texture. The same [view](../shared/Navigation.swift) maps input and display. Brush settings follow the user, while view, layer stack and history belong to each document.

## Verification on December 15, 2026

Run `./run-checks.sh` for the core suite, the Stage 0 and 1 native self-tests and both Studio and Painting. Run `./mac studio --selftest` for Studio only. It uses temporary preferences, synthetic events and recorded strokes. It exits automatically. The packaged executable passed from a working directory outside the repository root's normal launch context.

* [Shell checks](../shell/mac/Checks.swift) exercise both themes at 1240 × 800 and 960 × 600. They cover region and control dimensions, command labels and keys, tooltips and accessible names, number widths, fixed canvas geometry, picker containment and dismissal, key routing, stable rows and the status prefix. The Mac canvas is 758 × 742 at the reference size. AppKit manages menu, tooltip and sheet geometry. C15 applies from 2B.
* Run `python3 shell/check-faults.py` after building Studio. The checks rejected changes to dock width, layer height, number field width, the eraser shortcut and the light panel color in isolated copies of the specs.
* [Studio checks](Checks.swift) compare Metal output with document pixels at 100% and 90° rotation at 1, 1.25, 1.5, 2, 2.25 and 3× backing scales. They also exercise recorded replay, exact redo, a local AppKit mouse event through a transformed view, a hidden layer, E tap and hold, opacity drag grouping, and document isolation at 1001 × 777. A separate V9 check captured the app’s own 300 × 200 marker window via ScreenCaptureKit. Specifying sRGB for capture eliminated the initial perimeter mismatch. All pixels matched. This check does not measure physical pen accuracy.
* [Core checks](../test/PainterTests.swift) cover pressure, smoothing, catch-up, taper, view navigation, opacity, layer edits, cancellation, erasing and tile history.
* [Long history](History.swift) replays a fixed sequence of 50 placed strokes four times from 17 source recordings, with three opacity changes. After 203 edits, undoing 50 restored the entire layer array at edit 153. Redo restored the final layer array. The 512 MiB run peaked at 39,715,200 accounted bytes and kept all 203 edits. The 20 MiB run peaked at 20,955,392 bytes and kept 90, dropping 113. Figures count tile payloads and estimates for layer edits, excluding process overhead.

* [Additional engine tests](../test/Qualification.swift) exercise smoothing, catch-up, recording cadence and bursts, crossing tapers, mixed history, transformed pen angles and avoiding redundant uploads at lift. The test runner also rejects platform dependencies in shared code.
* [Performance and both gate reports](../PERFORMANCE.md#studio-on-wacom-dth246--december-15) include the Fit fix and one remaining late interval after a brush switch.

## Qualification still open

The speed gate remains failed. There is no completion tag. The automated checks sample shell behavior and injected faults. OS-managed menus and sheets, larger text and exhaustive fault coverage remain unverified. Real-pen acceptance is deferred until the end of the painting app run, after 2B.
