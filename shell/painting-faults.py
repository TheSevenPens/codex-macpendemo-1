"""Exercise Stage 2B through Stage 5 regressions in an isolated SwiftPM build."""
from pathlib import Path
from tempfile import TemporaryDirectory
import shutil
import subprocess

root = Path(__file__).resolve().parents[1]
faults = [
    ("shared/vectors/Spacing.swift", "next += brush.dabInterval(mark.size)", "next += 60", "stretchedBezier"),
    ("shared/vectors/Spacing.swift", "tip == .round &&", "false && tip == .round &&", "inkDensityAndSpacing"),
    ("shared/vectors/Eraser.swift", "if mode == 2 { return hits }", "if false { return hits }", "eraseSwipes"),
    ("shared/vectors/Editing.swift", "let k = 4 * (sqrt(2.0) - 1) / 3", "let k = 0.3", "shapeAndSplit"),
    ("shared/vectors/Editing.swift", "if first.y == 0", "if first.y == 1", "eightConnections"),
    ("shared/vectors/PathFill.swift", "include && edge", "false && edge", "pathFill"),
    ("stage-4b/Writer.swift", 'a["pw:engine"] = "studio-1"', 'a["pw:engine"] = "future"', 'fittedBrushes'),
    ("shared/Painter.swift", "position != savedPosition", "!past.isEmpty", "savedPositions"),
    ("stage-4b/Storage.swift", "DiskStamp(url) == expected", "true", "fileConflictAndRecovery"),
    ("stage-4b/Reader.swift", "l.clipped = extra", "l.clipped = false && extra", "editableRoundTrip"),
    ("stage-4b/Writer.swift", "old.version == l.version", "true", "oneChangedLayer"),
    ("stage-4b/Reader.swift", "conflict?.visible = false\n                conflict?.parent", "conflict?.visible = true\n                conflict?.parent", "unknownAndForeignLayers"),
    ("shared/Dynamics.swift", "speed / 2000", "speed / 1000", "dynamicsAndSpeed"),
    ("shared/Wet.swift", "fx.visible ? sample(id)", "false ? sample(id)", "samplingScope"),
    ("shared/Dynamics.swift", "0..<copies", "0..<(copies-1)", "quarterTurnAndTilt"),
    ("shared/mask/Selection.swift", "(gap + 1) / 2", "0", "islandsGapAndReference"),
    ("shared/Transform.swift", "let reflected = center + (p - center) * sign", "let reflected = p", "transformsPreservePixels"),
    ("shared/Wet.swift", "Double(selection?[i] ?? 255)", "Double(255)", "brushBoundaries"),
    ("shared/Transform.swift", "lost += 1", "lost += 0", "floatingApplyAndCancel"),
    ("shared/Blend.swift", "case .multiply: return b * s", "case .multiply: return b + s", "guideModes"),
    ("shared/Blend.swift", "case .invert: return 1 - c", "case .invert: return c", "adjustmentMath"),
    ("shared/Compositor.swift", "s.erase ? 0 :", "s.erase ? 1 :", "masksAreReversible"),
    ("shared/Compositor.swift", "if canCache, let cached", "if false, let cached", "paintPreviewAndCache"),
    ("shared/Compositor.swift", "if !layer.isolated", "if false", "groupedOpacityAndAdjustment"),
    ("shared/Painter.swift", "brush.spray, let last", "true, let last", "airbrushClock"),
    ("shared/Painter.swift", "1 + 2 * cos(orientation", "1 + 0 * cos(orientation", "pencilThroughView"),
    ("shared/Painter.swift", "erasing || s.isEraser", "erasing", "pressureWidthsAndEraserEnd"),
    ("shared/Painter.swift", "rendered[id] = nil", "// stale result", "liveTileReuseAcrossEdits"),
    ("shared/Painter.swift", "selected = to", "selected = from", "historyRestoresEveryLayerAndThumbnail"),
    ("stage-2b/Artwork.swift", "doc.flattened(transparent: transparent)", "doc.flattened(transparent: false)", "sketchToInk"),
]
with TemporaryDirectory() as folder:
    work = Path(folder)
    for directory in ["stage-5a","stage-5b","stage-4a","stage-4b","stage-3c","stage-3b", "stage-3a", "stage-0", "stage-1", "stage-2a", "stage-2b", "test", "shared", "shell"]:
        shutil.copytree(root / directory, work / directory)
    for name in ["mac", "Package.swift"]:
        shutil.copy2(root / name, work / name)
    for path, before, after, test in faults:
        source = work / path
        original = source.read_text()
        assert original.count(before) == 1, before
        source.write_text(original.replace(before, after))
        result = subprocess.run(["./mac", "test", "--filter", test], cwd=work,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if result.returncode == 0 or f"Test {test}() failed" not in result.stdout:
            raise SystemExit(result.stdout[-1500:])
        print("Rejected fault", test, flush=True)
        source.write_text(original)
