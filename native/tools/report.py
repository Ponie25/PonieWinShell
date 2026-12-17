"""Aggregate complete runs. No frame-time filtering. Times in milliseconds."""
import sys
import json
import ctypes as c
from pathlib import Path
from collections import defaultdict
from statistics import mean,median
from bench import frames

frequency=c.c_longlong()
c.windll.kernel32.QueryPerformanceFrequency(c.byref(frequency))
stages=['meta_down','meta_up','wheel_down','selection_close','reopen','move','escape_close']


def records(folder):
    times=defaultdict(lambda:defaultdict(list))
    latency=defaultdict(list)
    samples=[]
    runs=0
    passed=0
    for path in sorted(folder.glob('*/run.log')):
        name='first'
        start={}
        rows=defaultdict(lambda:defaultdict(list))
        log=path.read_text(encoding='utf-8',errors='replace')
        for line in log.splitlines():
            tokens=line.split()
            if not tokens: continue
            kind=tokens[0]
            if kind=='stage':
                name=stages[int(tokens[1])]
                start[name]=int(tokens[-1])*1e-6
            if kind=='present' and name=='first':
                start[name]=int(tokens[-1])*1e-6
            if kind in ('swap','gui'):
                rows[name][kind].append(int(tokens[1])*1e-6)
            if kind=='dxgi':
                _,stamp,last,present,hr,count,refresh,sync,qpc=tokens
                if last=='0':
                    rows[name]['present'].append((int(present),int(stamp)*1e-6))
                if hr=='0' and int(count)>0:
                    rows[name]['stats'].append((int(count),int(refresh),int(sync),int(qpc)))
        for phase,series in rows.items():
            if phase in start and series['swap']:
                latency[phase].append(series['swap'][0]-start[phase])
            for kind in ('swap','gui'):
                times[phase][kind].extend(b-a for a,b in zip(series[kind],series[kind][1:]))
            for (i,a),(j,b) in zip(series['present'],series['present'][1:]):
                if j==i+1:
                    times[phase]['present'].append(b-a)
                else:
                    times[phase]['present_gaps'].append(j-i)
            prev=None
            for count,ref,sync,qpc in series['stats']:
                if prev:
                    n,r,s,t=prev
                    if count==n:continue
                    if count>n and ref>r:
                        times[phase]['refresh_steps'].append(ref-r)
                        times[phase]['count_steps'].append(count-n)
                        if sync==ref and s==r and qpc>t:
                            times[phase]['observed_sync'].append((qpc-t)*1000/frequency.value)
                prev=(count,ref,sync,qpc)
        usage=path.with_name('usage.json')
        if usage.is_file():samples.extend(json.loads(usage.read_text()))
        runs+=1
        passed+=int('reopen PASS' in log)
    result={'runs':runs,'passed':passed,'resources':{},'phases':{}}
    for key in ('cpu','ws','private_ws','handles','threads'):
        vals=[x[key] for x in samples]
        if vals:result['resources'][key]=[mean(vals),max(vals)]
    for phase,series in times.items():
        r={key:frames(vals) for key,vals in series.items() if key in ('swap','gui','present','observed_sync')}
        lat=latency[phase]
        if lat:r['response']={'n':len(lat),'median':median(lat),'worst':max(lat)}
        r['present_gaps']=series['present_gaps']
        if series['count_steps']:
            # There can be multiple intervening refreshes between two samples.
            r['dxgi']={'present_delta':sum(series['count_steps']),'refresh_delta':sum(series['refresh_steps']),
                       'unobserved_ids':sum(x-1 for x in series['count_steps'])}
        result['phases'][phase]=r
    return result


for path in sys.argv[1:]:
    d=Path(path)
    report=records(d)
    (d/'summary.json').write_text(json.dumps(report,indent=2))
    print(d.name,report['runs'],report['passed'])
    for phase,row in report['phases'].items():
        v=row['swap']
        if v:print(phase,' '.join(f'{v[k]:.2f}' for k in ('fps','median','p95','p99','worst','low')),v['over4'],v['over8'],v['over16'],'latency',round(row['response']['median'],2))
