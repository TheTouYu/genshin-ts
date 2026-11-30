"""Derive chain alignment and bounded timing claims from the complete decoded audit."""
# @status: active (2026-11-30; per-playtest chain evidence)
import json
import math
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path


def params(event, key='inputs'):
    return {(i or 0): v for i, _, v in event[key]}


def stats(values):
    if not values:
        return None
    a = sorted(values)
    return dict(n=len(a), min=a[0], median=statistics.median(a),
                p90=a[math.ceil(.9*len(a))-1], p95=a[math.ceil(.95*len(a))-1], max=a[-1], mean=statistics.mean(a))


def number(v):
    # This conversion is restricted to known numeric fields whose proto default is zero.
    return 0 if v == '' else v


def main():
    root = Path(sys.argv[1])
    read = lambda n: json.loads((root / (n + '.json')).read_text(encoding='utf8'))
    records, events, variables, diagnostics = [read('playtest-' + n) for n in ('records', 'events', 'variables', 'diagnostics')]
    index = json.loads((root / 'index/index.json').read_text())
    er = defaultdict(list)
    vr = defaultdict(list)
    for e in events: er[e['rec']].append(e)
    for e in variables: vr[e['rec']].append(e)
    findings, chains = [], []
    for session in range(1, 4):
        rr = [r for r in records if r['session'] == session]
        ee = [e for e in events if e['session'] == session]
        sends = [e for e in ee if e['graph'] == 1082130436 and params(e).get(0) == 'B']
        receives = [e for e in ee if e['graph'] == 1073741826 and e['api'] == '复合:监听信号' and params(e, 'outputs').get(3) == 'B']
        renders = [e for e in ee if e['graph'] == 1073741828 and e['api'] == 'When Global Timer Is Triggered']
        timers, arrivals = [], []
        for e in receives + renders:
            clock = [x for x in er[e['rec']] if x['api'] == 'Get Current Global Timer Time' and params(x).get(1) == 'fb_clk']
            values = [number(params(x, 'outputs').get(0)) for x in clock]
            item = dict(session=session, rec=e['rec'], sec=e['sec'], time=values[0] if values else None)
            if e in receives:
                ov = params(e, 'outputs')
                item.update(tick=ov[4], pos=ov[5], vel=ov[6], spin=ov[7], state=ov[8])
                arrivals.append(item)
            else:
                item['reads'] = {params(x).get(1): params(x, 'outputs').get(0) for x in vr[e['rec']] if x['api'] == 'Get Custom Variable'}
                item['locations'] = [dict(entity=params(x).get(0), pos=params(x, 'outputs').get(0), rot=params(x, 'outputs').get(1)) for x in er[e['rec']] if x['api'] == 'Get Entity Location and Rotation']
                item['motion'] = [dict(api=x['api'], inputs=x['inputs'], frame=x['frame']) for x in er[e['rec']] if 'Motion Device' in x['api']]
                item['clockReads'] = len(values)
                item['restartsTimer'] = any(x['api'] == 'Start Global Timer' and params(x).get(1) == 'fb_rtick' for x in er[e['rec']])
                timers.append(item)
        send_map = {params(e)[1]: e for e in sends}
        recv_map = {e['tick']: e for e in arrivals}
        match = []
        for tick, send in send_map.items():
            recv = recv_map.get(tick)
            if recv:
                iv = params(send)
                assert [iv[k] for k in (2,3,4,5)] == [recv[k] for k in ('pos','vel','spin','state')], (session,tick)
                match.append(dict(tick=tick, sendRec=send['rec'], recvRec=recv['rec'], sendSec=send['sec'], recvSec=recv['sec']))
        def timing(rows):
            return stats([b['time']-a['time'] for a,b in zip(rows,rows[1:]) if a['time'] is not None and b['time'] is not None])
        moving = [r for r in rr if r['graph'] == 1082130436 and any(abs(x) > .001 for x in (r.get('vel') or []))]
        common_sec = range(max(min(e['sec'] for e in sends), min(e['sec'] for e in renders))+1,
                           min(max(e['sec'] for e in sends), max(e['sec'] for e in renders)))
        def hz(es):
            c = Counter(e['sec'] for e in es)
            return dict(window=list(common_sec), mean=statistics.mean(c[x] for x in common_sec) if common_sec else None, histogram=dict(Counter(c[x] for x in common_sec)))
        ds = [d for d in diagnostics if d['session'] == session]
        diag = Counter((d['graph'], d['api'], json.dumps(d['diagnostics']), json.dumps(d['inputs'])) for d in ds)
        render_gaps = [dict(after=a['rec'], before=b['rec'], gap=b['time']-a['time']) for a,b in zip(timers,timers[1:]) if b['time']-a['time']>.22+1e-5]
        active_intervals = [b['time']-a['time'] for a,b in zip(timers,timers[1:]) if a['restartsTimer']]
        empty = [r for r in rr if r['graph'] == 1073741828 and r['frames'] == 3]
        f = dict(session=session, kernelRecords=sum(r['graph']==1082130436 for r in rr), sends=len(sends), receives=len(receives),
                 matched=len(match), missingTicks=sorted(set(send_map)-set(recv_map)), extraTicks=sorted(set(recv_map)-set(send_map)),
                 sendTickGaps=dict(Counter(params(b)[1]-params(a)[1] for a,b in zip(sends,sends[1:]))),
                 sendHz=hz(sends), timerHz=hz(renders), receiveIntervals=timing(arrivals), renderIntervals=timing(timers),
                 renderLongGaps=render_gaps, renderClockReadCounts=dict(Counter(t['clockReads'] for t in timers)),
                 activeRenderIntervals=stats(active_intervals), sleepingLongGaps=sum(not a['restartsTimer'] and b['time']-a['time']>.22+1e-5 for a,b in zip(timers,timers[1:])),
                 timerLocationReads=dict(Counter(len(t['locations']) for t in timers)),
                 motionDurations=dict(Counter(str(number(dict((i or 0,v) for i,_,v in m['inputs']).get(2))) for t in timers for m in t['motion'] if m['api']=='Add Uniform Basic Linear Motion Device')),
                 renderNoopRecords=len(empty), sendReceiveSecDelta=dict(Counter(m['recvSec']-m['sendSec'] for m in match)),
                 gravityCache=dict(Counter(str(r.get('gCacheRead')) for r in rr if 'gCacheRead' in r)),
                 gravityWrite=[dict(rec=r['rec'],sec=r['sec'],value=r['gCacheWrite']) for r in rr if 'gCacheWrite' in r],
                 diagnostics=[dict(graph=k[0],api=k[1],codes=json.loads(k[2]),inputs=json.loads(k[3]),count=v) for k,v in diag.items()],
                 forceEvents=[dict(rec=e['rec'], api=e['api'], inputs=e['inputs'], outputs=e['outputs']) for e in ee if e['graph']==1073741835 and e['api']=='复合:监听信号'],
                 lua=[m for m in index['messages'] if m['channel']=='f23' and rr[0]['rec']<=m['rec']<=rr[-1]['rec'] and any(k in m['text'] for k in ('key ', 'force', 'apply', 'snapshot', 'error', 'fail', 'preset'))])
        findings.append(f)
        chains.append(dict(session=session, matches=match, arrivals=arrivals, renders=timers))
    for name, data in [('findings',findings),('aligned-chain',chains)]:
        (root/(name+'.json')).write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    print(json.dumps([{k:v for k,v in f.items() if k not in ('forceEvents','lua','diagnostics','renderLongGaps')} for f in findings],ensure_ascii=False,indent=2))


if __name__ == '__main__':
    main()
