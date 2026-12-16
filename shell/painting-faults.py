"""Exercise Stage 2B regressions in an isolated SwiftPM build."""
from pathlib import Path
from tempfile import TemporaryDirectory
import shutil
import subprocess

root = Path(__file__).resolve().parents[1]
faults = [
    ("shared/Painter.swift", "brush.spray, let last", "true, let last", "airbrushClock"),
    ("shared/Painter.swift", "1 + 2 * cos(orientation", "1 + 0 * cos(orientation", "pencilThroughView"),
    ("shared/Painter.swift", "erasing || s.isEraser", "erasing", "pressureWidthsAndEraserEnd"),
    ("shared/Painter.swift", "rendered[id] = nil", "// stale result", "liveTileReuseAcrossEdits"),
    ("shared/Painter.swift", "selected = to", "selected = from", "historyRestoresEveryLayerAndThumbnail"),
    ("stage-2b/Artwork.swift", "doc.flattened(transparent: transparent)", "doc.flattened(transparent: false)", "sketchToInk"),
]
with TemporaryDirectory() as folder:
    work = Path(folder)
    for directory in ["stage-0", "stage-1", "stage-2a", "stage-2b", "test", "shared", "shell"]:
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
