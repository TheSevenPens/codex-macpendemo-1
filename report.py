"""Offline report from untouched pen-bench-result/1 checkpoints."""
from pathlib import Path
import collections
import json

print("# Stage 0 performance log\n")
print("M4 Pro, macOS 27.2.1, Swift 6.4 release. 1000 × 720 pt canvas. "
      "Work is input CPU time plus render submission in the same callback interval. "
      "Values in ms. Work p95 is the worst segment p95. Memory is process peak RSS. "
      "Warm-ups excluded. Invalid strokes prevent qualification.\n")
for path in sorted(Path('bench-results').glob('*.json')):
    doc=json.loads(path.read_text())
    setup=doc['setup']
    hz=setup['refresh']['hz']
    print(f"## [{path.stem}](<{path.as_posix()}>)\n")
    print(f"{setup['displayScale']}× backing, {hz:.2f} Hz. "
          f"{'Passed' if doc['passed'] else 'Failed'}. {doc['startedAt']} to {doc['endedAt']}.\n")
    trials=[t for w in doc['workloads'] for t in w['trials']]
    if len(trials)!=35:
        print("Interrupted during focus investigation. Exclude all timing data.\n")
        continue
    print("Workload | Passed | Frames | Late app / below | Max interval | Work p95 | Max work | Max up | Peak MiB")
    print("---|---:|---:|---:|---:|---:|---:|---:|---:")
    for w in doc['workloads']:
        ts=w['trials']
        seg=[s for t in ts for s in t['segments'] if not s['warmUp']]
        late=collections.Counter(f['cause'] for s in seg for f in s['late']['frames'])
        up=max(hit['penUpMs'] for s in seg for hit in s['strokes'])
        print(f"{w['id']} | {sum(t['passed'] for t in ts)}/5 | {sum(s['frames'] for s in seg)} | "
              f"{late['app']} / {late['below the app']} | {max(s['intervals']['max'] for s in seg):.2f} | "
              f"{max(s['appWork']['p95'] for s in seg):.2f} | {max(s['appWork']['max'] for s in seg):.2f} | "
              f"{up:.3f} | {max(t['heap']['after'] for t in ts)/1048576:.1f}")
    print()
    failures=collections.Counter(reason for t in trials for reason in t['failures'])
    print("Failures by segment or stroke — "+(', '.join(f'{k} ({n})' for k,n in failures.items()) or 'none')+'\n')
