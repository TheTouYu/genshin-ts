"""Audit every detail record, splitting restarts before aggregating f3 seconds.

Usage: node scripts/py.mjs examples/football/scripts/analyze-three-playtests.py <evidence-dir>
Requires gia_log_query prepare and parsed-{loop,listen,render,force,panel}.json.
"""
# @status: active (2026-11-30; immutable multi-playtest log audit)
import json
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / '.agents/skills/debug-log-investigator/scripts'))
import gia_log as g
import gia_log_query as q


def main():
    root = Path(sys.argv[1])
    idx = json.loads((root / 'index/index.json').read_text(encoding='utf8'))
    assert q.digest(Path(idx['source']['path'])) == idx['source']['sha256']
    graphs = {}
    composites = {}
    for name in ('loop', 'listen', 'render', 'force', 'panel'):
        graph = json.loads((root / ('parsed-' + name + '.json')).read_text(encoding='utf-8-sig'))['graph']
        graphs[graph['id']] = {n['index']: n for n in graph['nodes']}
    for name in ('fb_drive_ball', 'fb_mirror_ball', 'fb_write_player_pos'):
        report = json.loads((root / ('parsed-' + name + '.json')).read_text(encoding='utf-8-sig'))
        composites[report['target']['definition_id']] = {n['index']: n for n in report['graph']['nodes']}
    # The listener creation event immediately precedes each Lua onstart.
    starts = [m['rec'] - 1 for m in idx['messages'] if '[fb-in] onstart ' in m['text']]
    assert len(starts) == 3 and starts[0] == 0, starts
    assert all(idx['records'][r]['graph'] == 1073741826 for r in starts)
    starts.append(len(idx['records']))
    records, events, diagnostics, variables = [], [], [], []
    hot = Counter()
    with Path(idx['source']['path']).open('rb') as stream:
        for m in idx['records']:
            session = next(i + 1 for i in range(3) if starts[i] <= m['rec'] < starts[i + 1])
            stream.seek(m['offset'])
            rec = stream.read(m['bytes'])
            payload = next((v for f, w, v, _ in g.walk_fields(rec, 0, len(rec)) if f == 21), None)
            if payload is None:
                continue
            frames = g.frames_of(payload)
            diags = g.frame_diagnostics(payload)
            row = dict(session=session, rec=m['rec'], sec=m['sec'], graph=m['graph'],
                       frames=len(frames), load=sum(x[3] or 0 for x in frames),
                       loadFrames=sum(x[3] is not None for x in frames), skills={}, skillWrites={})
            records.append(row)
            for fi, (head, ins, outs, cost) in enumerate(frames):
                hb = bytes.fromhex(head) if head else b''
                chain = []
                offset = 0
                while offset < len(hb):
                    v, offset = g.read_varint(hb, offset)
                    chain.append(v)
                n = graphs.get(m['graph'], {}).get(chain[0] if chain else None, {})
                depth = 1
                while depth < len(chain) and n.get('concrete_id') in composites:
                    n = composites[n['concrete_id']].get(chain[depth], {})
                    depth += 1
                api = n.get('api', 'UNKNOWN')
                item = dict(session=session, rec=m['rec'], sec=m['sec'], graph=m['graph'],
                            frame=fi, head=head, chain=chain, api=api, inputs=ins, outputs=outs, load=cost)
                hot[(session, m['graph'], head, api)] += cost or 0
                iv = {(k or 0): v for k, _, v in ins}
                ov = {(k or 0): v for k, _, v in outs}
                if fi in diags:
                    diagnostics.append(dict(item, diagnostics=diags[fi]))
                if n:
                    if any(x in api.lower() for x in ('signal', 'timer', 'motion', 'location', 'timestamp')) or '信号' in api:
                        events.append(item)
                    if any(x in api.lower() for x in ('variable',)) or '变量' in api:
                        variables.append(item)
                    if m['graph'] == 1082130436:
                        if iv.get(1) == 'fb_dt': row['dt'] = ov.get(0)
                        if iv.get(1) == 'fb_g': row['gRead'] = ov.get(0)
                        if '技能变量' in api:
                            slot = n['inputs'][0].get('value', {}).get('id')
                            if slot:
                                if '设置' in api: row['skillWrites'][str(slot)] = iv.get(1)
                                else: row['skills'][str(slot)] = ov.get(0)
                                if slot == 1207959572:
                                    if '设置' in api: row['gCacheWrite'] = iv.get(1)
                                    else: row['gCacheRead'] = ov.get(0)
                        if iv.get(0) == 'B':
                            row.update(tick=iv.get(1), pos=iv.get(2), vel=iv.get(3), spin=iv.get(4), mode=iv.get(5))
            if len(records) % 500 == 0:
                print('decoded', len(records), flush=True)
    summaries = []
    for s in range(1, 4):
        rr = [r for r in records if r['session'] == s]
        seconds = [r['sec'] for r in rr if r['sec'] is not None]
        summary = dict(session=s, recRange=[starts[s-1], starts[s]-1], seconds=[min(seconds), max(seconds)],
                       records=len(rr), diagnostics=sum(d['session'] == s for d in diagnostics), graphs={})
        for gid in sorted({r['graph'] for r in rr}):
            rs = [r for r in rr if r['graph'] == gid]
            counts = Counter(r['sec'] for r in rs if r['sec'] is not None)
            interior = list(range(min(counts) + 1, max(counts))) if counts else []
            kernel = [r for r in rs if 'dt' in r]
            summary['graphs'][str(gid)] = dict(records=len(rs), seconds=dict(sorted(counts.items())),
                interiorHz=statistics.mean(counts[x] for x in interior) if interior else None,
                frameMax=max(r['frames'] for r in rs), frameMedian=statistics.median(r['frames'] for r in rs),
                load=sum(r['load'] for r in rs), loadFrames=sum(r['loadFrames'] for r in rs),
                dt=dict(Counter(str(r['dt']) for r in kernel)),
                gravityReads=dict(Counter(str(r['gRead']) for r in rs if 'gRead' in r)),
                gravityCache=dict(Counter(str(r['gCacheRead']) for r in rs if 'gCacheRead' in r)),
                gravityWrites=[r['gCacheWrite'] for r in rs if 'gCacheWrite' in r],
                packets=sum('tick' in r for r in rs))
        # Separate client from server; all sliding windows must stay within a playtest.
        summary['loadWindows'] = {}
        for label, select in [('client', lambda r: r['graph'] >= 1082130436),
                              ('server', lambda r: r['graph'] < 1082130436)]:
            buckets = defaultdict(lambda: [0, 0])
            for r in rr:
                if select(r) and r['sec'] is not None:
                    buckets[r['sec']][0] += r['load']
                    buckets[r['sec']][1] += r['frames']
            measured = sum(r['loadFrames'] for r in rr if select(r))
            summary['loadWindows'][label] = dict(seconds=dict(sorted(buckets.items())),
                                                measuredFrames=measured,
                                                available=measured > 0)
            for width in (1, 3, 5, 10):
                windows = [(sum(buckets[t][0] for t in range(a, a+width)), a,
                            sum(buckets[t][1] for t in range(a, a+width)))
                           for a in range(min(seconds)+1, max(seconds)-width+1)]
                summary['loadWindows'][label][str(width)] = max(windows) if windows and measured else None
        summary['hotspots'] = [dict(graph=k[1], head=k[2], api=k[3], load=v)
            for k, v in hot.most_common() if k[0] == s][:20]
        summaries.append(summary)
    assert q.digest(Path(idx['source']['path'])) == idx['source']['sha256'], 'source changed during analysis'
    for name, data in [('playtest-summary', summaries), ('playtest-records', records),
                       ('playtest-events', events), ('playtest-diagnostics', diagnostics),
                       ('playtest-variables', variables)]:
        (root / (name + '.json')).write_text(json.dumps(data, ensure_ascii=False, indent=2 if name.endswith('summary') else None)+'\n', encoding='utf8')
    print(json.dumps([dict(session=s['session'], records=s['records'], seconds=s['seconds'],
                           diagnostics=s['diagnostics'], graphs={k:dict(records=v['records'], hz=v['interiorHz'], packets=v['packets'], g=v['gravityReads'], cache=v['gravityCache']) for k,v in s['graphs'].items()}) for s in summaries], ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
