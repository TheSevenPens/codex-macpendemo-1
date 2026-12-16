"""Summarize an archived pen-bench-result/1 report without changing the verdict."""
import json
import sys
from pathlib import Path

report = json.loads(Path(sys.argv[1]).read_text())
print("Display",report["setup"]["display"],"period ms",report["setup"]["refresh"]["periodMs"])
print("Workload | Passed trials | Late intervals | App | Below app | Strokes | Worst lift ms")
print("---|---|---|---|---|---|---")
for row in report["workloads"]:
    trials = row["trials"]
    parts = [p for t in trials for p in t["segments"] if not p["warmUp"]]
    late = [f for p in parts for f in p["late"]["frames"]]
    strokes = [s for p in parts for s in p["strokes"]]
    causes = sum(f["cause"]=="app" for f in late)
    print(row["id"],f'{sum(t["passed"] for t in trials)}/{len(trials)}',len(late),causes,len(late)-causes,
          len(strokes),round(max(s["penUpMs"] for s in strokes),2),sep=" | ")
    for s in strokes:
        if s["problems"]:print("Stroke problems",s["problems"])
