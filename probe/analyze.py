"""Summarize a complete guided session, retaining event carriers and gaps."""
from pathlib import Path
import statistics
import collections
import math
import sys

baseline=Path('probe/results/session.tsv')
source=Path(sys.argv[1]) if len(sys.argv)>1 else baseline
rows=[s.split('\t') for s in source.read_text().splitlines()]
model=next((r[1] for r in rows if r[0]=='pen'),None)
if source.resolve()==baseline.resolve():
    model='Wacom Art Pen KP701E'
assert rows[-1][0]=='end', 'Session still recording'
accepted={r[1] for r in rows if r[0]=='accept'}
starts=[r for r in rows if r[0]=='start' and r[7] in accepted]
skips=[r for r in rows if r[0]=='skipRound']
assert len(skips)<=1 and all(r[1].endswith(' #3') and r[3]=='No eraser' for r in skips)
screen_name=starts[0][1].split(' #')[0]
assert len(starts)+len(skips)==8 and {r[1] for r in starts+skips}=={f'{screen_name} #{i}' for i in range(8)}, 'Missing or duplicate exercises'
def pair(values):
    a=sorted(values)
    return '—' if not a else f'{statistics.median(a):.2f} / {a[math.ceil(.95*len(a))-1]:.2f}'
def span(a):
    return f'{min(a):g}…{max(a):g}' if a else '—'
print('# Guided session\n')
if model: print(f'Pen identified by the participant — **{model}**.\n')
print('Rates count contact carriers during the full 8 seconds including lifts. Peak counts use complete one-second bins. No hidden samples inferred. Latency and work show median / p95 in ms. Presentation uses the newest sample drawn per nonempty frame with positive presented time.\n')
for screen in sorted(set(r[1].split(' #')[0] for r in starts)):
    print('## '+screen+'\n')
    idle=[float(r[3])*1000 for r in rows if r[:2]==['frame',screen+' idle']][2:92]
    period=statistics.median(idle)
    print(f'Idle period {period:.3f} ms. Late above {1.5*period:.3f} ms.\n')
    print('Round | Merge | Buffers / sync / transaction | Tablet mouse / native / ordinary | Pen Hz / peak per second | Distinct pen times | Late / frames | CPU | Valid dot presentations | Arrival to presentation')
    print('---|---|---|---|---|---|---|---|---|---')
    allpen=[]
    valid=collections.Counter()
    for r in rows:
        if r[0]=='hold':valid[r[3]]=float(r[2])
    assert all(3<=float(r[2])-valid[r[7]] for r in starts)
    assert len({tuple(r[4:7]) for r in starts})==len(starts)
    movement=[[],[]]
    for start in sorted(starts+skips, key=lambda r:r[1]):
        if start[0]=='skipRound':
            print('4 | Skipped | No eraser | — | — | — | — | — | — | —')
            continue
        tag=start[1]
        if not tag.startswith(screen+' #'):continue
        t=float(start[2])
        group=[r for r in rows if r[1]==tag and t<=float(r[2])<t+8]
        events=[r for r in group if r[0] in ('native','tablet','mouse') and r[4]!='5' and t<=float(r[2])<t+8]
        pen=[r for r in events if r[0]!='mouse']
        allpen+=pen
        if int(tag[-1]) in [0,1,4,5]:
            movement[int(start[3]=='false')]+=pen
        carriers=collections.Counter(r[0] for r in events)
        peak=max(collections.Counter(int(float(r[2])-t) for r in pen).values(),default=0)
        frames=[r for r in group if r[0]=='frame']
        late=sum(1000*float(r[3])>1.5*period for r in frames)
        delays=[1000*(float(r[3])-float(r[4])) for r in group if r[0]=='present' and float(r[3])>=float(r[4])>0]
        print(f"{int(tag[-1])+1} | {start[3]} | {' / '.join(start[4:7])} | "
              f"{carriers['tablet']} / {carriers['native']} / {carriers['mouse']} | {len(pen)/8:.1f} / {peak} | "
              f"{len(set(r[3] for r in pen))} | {late} / {len(frames)} | {pair(1000*float(r[4]) for r in frames)} | {len(delays)} | {pair(delays)}")
    print()
    print(f'{len(allpen):,} tablet events in the accepted windows. For the matched circle and zigzag pair (1–2 vs 5–6), merging on and off gave {len(movement[0])}/16 = {len(movement[0])/16:.2f} Hz and {len(movement[1])}/16 = {len(movement[1])/16:.2f} Hz.\n')
    if allpen:
        for i,name in enumerate(['window x','window y','pressure','tilt x','tilt y','rotation','tangent','absolute x','absolute y'],5):
            a=sorted(set(float(r[i]) for r in allpen if math.isfinite(float(r[i]))))
            step=min((b-a for a,b in zip(a,a[1:])),default=None)
            print(f'* {name} {span(a)}, {len(a)} levels, minimum observed difference {format(step,".6g") if step else "—"}')
        print('* Arrival minus timestamp ms',pair(1000*(float(r[2])-float(r[3])) for r in allpen))
        print('* Proximity entry and tool codes',dict(collections.Counter((r[3],r[4]) for r in rows if r[0]=='prox' and r[1].startswith(screen))))
    else:print('Pen not measured on this display.')
    print()
print('## HID\n')
for r in rows:
    if r[0] in ('skip','open'):print(' '.join(r))
for start in starts:
    reports=[r for r in rows if r[0]=='hid' and float(start[2])<=float(r[1])<float(start[2])+8]
    if reports:
        print('*',start[1], 'reports by sender and ID',dict(collections.Counter((r[2],r[3]) for r in reports)), 'delivery lag ms',pair(1000*(float(r[1])-float(r[5])) for r in reports if len(r)>5))
