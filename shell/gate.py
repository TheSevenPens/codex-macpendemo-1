"""Run each 2A benchmark trial in a fresh Studio process and preserve every result."""
import datetime
import json
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]
spec = json.loads((root/"shell/spec/benchmark.json").read_text())
def stamp():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
count = spec["trials"]["gate"]
report = dict(schema="pen-bench-result/1",tool=dict(name="Studio",version="1"),
    benchmarkVersion=spec["version"],recordingsVersion=spec["recordingsVersion"],
    app=dict(project="codex-macpendemo-1",stage="2A"),startedAt=stamp(),
    trialsAsked=count,workloads=[],passed=False)
path=root/"bench-results"/("2A-"+stamp().replace(":","-")+".json")
period=0
with TemporaryDirectory() as folder:
    out=Path(folder)/"trial.json"
    import shutil
    binary=Path(folder)/"Studio"
    shutil.copy2(root/".build/release/Studio",binary)
    for item in spec["workloads"]:
        row={k:item[k] for k in ("id","label","recording")}
        row.update(trials=[],passed=False)
        report["workloads"].append(row)
        for i in range(1,count+1):
            subprocess.run([binary,"--measure",item["id"],str(i),str(period),out],cwd=root,timeout=130,check=True)
            result=json.loads(out.read_text())
            report.setdefault("setup",result["setup"])
            period=report["setup"]["refresh"]["periodMs"]
            trial=result["trial"]
            print(stamp(),item["id"],i,trial["failures"],flush=True)
            row["trials"].append(trial)
            row["passed"]=i==count and all(x["passed"] for x in row["trials"])
            report["endedAt"]=stamp()
            report["passed"]=len(report["workloads"])==len(spec["workloads"]) and all(x["passed"] for x in report["workloads"])
            temp=path.with_suffix(".tmp")
            temp.write_text(json.dumps(report,indent=2)+"\n")
            temp.replace(path)
