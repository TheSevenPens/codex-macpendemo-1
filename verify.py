"""Cross-check raw gate files independently of the Swift runner."""
import json
from pathlib import Path

root=Path('shell/spec')
spec=json.loads((root/'benchmark.json').read_text())
complete=set()
for path in Path('bench-results').glob('*.json'):
    data=json.loads(path.read_text())
    assert data['schema']=='pen-bench-result/1'
    assert data['trialsAsked']==5
    if sum(len(w['trials']) for w in data['workloads'])!=35:
        assert not data['passed']
        print('Partial',path)
        continue
    complete.add(data['setup']['display'])
    period=data['setup']['refresh']['periodMs']
    assert len(data['workloads'])==len(spec['workloads'])
    strokes=frames=0
    for row,w in zip(data['workloads'],spec['workloads']):
        assert row['id']==w['id'] and len(row['trials'])==5
        src=json.loads((root/'strokes'/spec['recordings'][w['recording']]['file']).read_text())
        counts=[len(src['strokes'][i]['readings']) for i in w['strokes']]*w.get('repeat',1)
        for t in row['trials']:
            warm,*parts=t['segments']
            assert warm['warmUp'] and warm['strokes'][0]['readingsSent']==90
            assert len(parts)=={'afterSwitch':2,'sustained':6}.get(w['id'],1)
            for s in parts:
                assert not s['warmUp']
                frames+=s['frames']
                strokes+=len(s['strokes'])
                if w['id']=='afterSwitch':assert len(s['firstIntervals'])==15
                if w['id']=='sustained':
                    assert s['seconds']>=9.99
                    assert len(s['hovers'])==1 if s['label'].startswith('hover') else len(s['strokes'])>=2
                else:assert [h['readingsSent'] for h in s['strokes']]==counts
                if s['passed']:
                    assert s['intervals']['max']<=1.5*period and s['late']['count']==0
                    assert max(s['appWork']['secondMeans'])<=period
                    assert all(h['revisionStep']==0 for h in s['hovers'])
                    for h in s['strokes']:
                        assert h['penUpMs']<150 and h['proof']==dict(active=True,endedOnPenUp=True,revisionStep=1,keptFocus=True)
            assert t['passed']==all(s['passed'] for s in parts)
        assert row['passed']==all(t['passed'] for t in row['trials'])
    assert data['passed']==all(w['passed'] for w in data['workloads'])
    print(path,strokes,'strokes',frames,'intervals',data['passed'])
print('Complete displays',len(complete))
