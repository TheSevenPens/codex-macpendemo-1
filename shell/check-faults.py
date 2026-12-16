"""Run the release shell against mutated specs in a private working directory."""
from pathlib import Path
from tempfile import TemporaryDirectory
import argparse
import json
import shutil
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("--painting", action="store_true")
flags = ["--painting"] if parser.parse_args().painting else []
root = Path(__file__).resolve().parents[1]
binary = root / ".build/release/Studio"
with TemporaryDirectory() as directory:
    work = Path(directory)
    (work / ".cache").mkdir()
    specs = work / "shell/spec"
    shutil.copytree(root / "shell/spec", specs)
    for file, path, value, expected in [
        ("tokens", ("regions", "leftDock", "width"), 250, "C1"),
        ("tokens", ("controls", "layerRow"), 42, "C4"),
        ("tokens", ("controls", "numberField", "width"), 43, "C5"),
        ("commands", ("commands", 0, "keys"), ["B"], "C9"),
        ("tokens", ("colors", "light", "panel"), "#22262e", "C10"),
    ]:
        target = specs / (file + ".json")
        original = target.read_text()
        node = data = json.loads(original)
        if file == "commands":
            node = next(c for c in data["commands"] if c["id"] == "tool.eraser")
        else:
            for part in path[:-1]:
                node = node[part]
        node[path[-1]] = value
        target.write_text(json.dumps(data))
        result = subprocess.run([binary, *flags, "--selftest"], cwd=work, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if result.returncode != 1 or "FAILED " + expected not in result.stdout:
            raise SystemExit(result.stdout)
        print("Rejected fault", expected, flush=True)
        target.write_text(original)
