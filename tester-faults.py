"""Exercise each regression in a private copy, without editing the current build."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import shutil

faults = [
    ("buttons & 33", "buttons & 35", "contactAndCapture"),
    ("ignored = held", "ignored = nil", "clearThroughLift"),
    ("(s.twist ?? 0)", "(s.tilt?.x ?? 0)", "geometry"),
    ("remaining -= length", "remaining = spacing(b)", "spacing"),
    ("pressures.count > 240", "pressures.count > 241", "readings"),
]
metal = [
    ("a.rgbBlendOperation = .max", "a.rgbBlendOperation = .add", "FAILED B9 even crossing"),
    ("0.91, 0.14, 0.21", "0.1, 0.08, 0.22", "FAILED I13 red"),
]
root = Path(__file__).resolve().parent
(root / ".cache").mkdir(exist_ok=True)
with TemporaryDirectory(dir=root / ".cache") as folder:
    work = Path(folder)
    for name in ["stage-5a","stage-5b","stage-4a","stage-4b","stage-3c","stage-3b", "stage-3a", "stage-0", "stage-2b", "stage-1", "stage-2a", "test", "shared", "shell"]:
        shutil.copytree(root / name, work / name)
    for name in ["Package.swift", "mac"]:
        shutil.copy2(root / name, work / name)
    # Limit GPU mutations to the offscreen pixel checks.
    main = work / "stage-1/main.swift"
    harness = main.read_text().split("var controller:", 1)[0]
    main.write_text(harness + "pixelChecks()\n")
    for path, cases, mode in [("shared/Tester.swift",faults,"test"),("stage-1/Ink.swift",metal,"tester")]:
        src=work/path
        original=src.read_text()
        for old,new,signal in cases:
            assert original.count(old)==1,old
            src.write_text(original.replace(old,new))
            proc=subprocess.run(["./mac",mode],cwd=work,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
            expected=signal if mode=="tester" else "Test "+signal+"() failed"
            if proc.returncode==0 or expected not in proc.stdout:
                raise SystemExit(proc.stdout)
            print("Caught",old,"→",new,"in",signal,flush=True)
        src.write_text(original)
