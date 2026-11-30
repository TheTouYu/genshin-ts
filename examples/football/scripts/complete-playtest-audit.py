"""Close the three-playtest audit with input/physics/mirror/motion evidence.

Run after analyze-three-playtests.py and summarize-three-playtests.py.
Preserves exact Python integers for signal keys; all output is read-only evidence.
"""
# @status: active (2026-11-30; full-record input and render-chain assertions)
import json
import hashlib
import math
import sys
from collections import Counter, defaultdict
from pathlib import Path


def params(event, key='inputs'):
    return {(i or 0): v for i, _, v in event[key]}


def zero(value):
    # Only used for known numeric/vector proto defaults, never arbitrary text.
    return 0 if value == '' else value


def main():
    root = Path(sys.argv[1])
    read = lambda name: json.loads((root / (name + '.json')).read_text(encoding='utf8'))
    records, events, variables, chains, summaries = [read(n) for n in (
        'playtest-records', 'playtest-events', 'playtest-variables',
        'aligned-chain', 'playtest-summary')]
    by_record = defaultdict(list)
    for v in variables:
        by_record[v['rec']].append(v)
    result = []
    for chain, summary in zip(chains, summaries):
        session = chain['session']
        rr = [r for r in records if r['session'] == session]
        kernel = [r for r in rr if r['graph'] == 1082130436]
        ee = [e for e in events if e['session'] == session]
        # Startup identity is independently supported by tick and parameter reset.
        ticks = [zero(r['skillWrites']['1207959557']) for r in kernel]
        assert ticks == list(range(1, len(kernel) + 1)), (session, ticks)
        assert all(r['dt'] == kernel[0]['dt'] for r in kernel)
        inputs = [dict(rec=e['rec'], sec=e['sec'], **{
            'key': params(e, 'outputs').get(3), 'seat': params(e, 'outputs').get(4)})
            for e in ee if e['graph'] == 1073741835 and e['api'] == '复合:监听信号']
        force_sets, kernel_force_reads = [], []
        action_consumed = []
        for r in rr:
            for v in by_record[r['rec']]:
                iv, ov = params(v), params(v, 'outputs')
                if v['graph'] == 1073741835 and v['api'] == 'Set Custom Variable' and iv.get(1) in (
                        'fb_fx', 'fb_fy', 'fb_fz', 'fb_f_seq', 'fb_force_req'):
                    force_sets.append(dict(rec=r['rec'], name=iv[1], value=iv.get(2)))
                if v['graph'] == 1082130436 and iv.get(1) in ('fb_fx', 'fb_fy', 'fb_fz'):
                    kernel_force_reads.append(dict(rec=r['rec'], name=iv[1], value=ov.get(0)))
            if r['graph'] == 1082130436:
                for slot in ('1207959564', '1207959585'):
                    before = zero(r['skills'].get(slot, 0))
                    after = zero(r['skillWrites'].get(slot, before))
                    if after != before:
                        action_consumed.append(dict(rec=r['rec'], sec=r['sec'],
                                                    tick=zero(r['skillWrites']['1207959557']),
                                                    slot=slot, before=before, after=after))
        # Every receive is committed to the mirror before the next timer consumes it.
        mirror_checks = 0
        for arrival in chain['arrivals']:
            written = {params(v).get(1): zero(params(v).get(2))
                       for v in by_record[arrival['rec']] if v['api'] == 'Set Custom Variable'}
            expected = {'fb_rtick': arrival['tick'], 'fb_rtrecv': arrival['time']}
            for field, prefix in [('pos', 'p'), ('vel', 'v'), ('spin', 's')]:
                expected.update({'fb_r' + prefix + axis: zero(value)
                                 for axis, value in zip('xyz', arrival[field])})
            for key, value in expected.items():
                assert abs(written[key] - value) < 5.1e-5, (session, arrival['rec'], key, written.get(key), value)
            mirror_checks += 1
        motion_checks, max_velocity_error = 0, 0
        unstable_locations, unstable_clocks = [], []
        nonrenewed, active_gaps, age = [], [], []
        for i, t in enumerate(chain['renders']):
            a = next(a for a in reversed(chain['arrivals']) if a['rec'] < t['rec'])
            values = dict(t['reads'])
            for field, prefix in [('pos', 'p'), ('vel', 'v'), ('spin', 's')]:
                for axis, value in zip('xyz', a[field]):
                    name = 'fb_r' + prefix + axis
                    # When compiled live wires skip components (e.g. stopped spin),
                    # reconstruct only from the last committed same-session mirror.
                    if name in values:
                        assert abs(zero(values[name]) - zero(value)) < 5.1e-5, (session, t['rec'], name)
                    else:
                        values[name] = value
            clocks = [params(e, 'outputs')[0] for e in ee if e['rec'] == t['rec'] and
                      e['api'] == 'Get Current Global Timer Time']
            if max(clocks) != min(clocks):
                unstable_clocks.append(dict(rec=t['rec'], clocks=clocks))
            recv_age = clocks[-1] - zero(values['fb_rtrecv'])
            age.append(recv_age)
            lookahead = min(.45, max(0, recv_age + .066666667))
            target = [zero(values['fb_rp'+axis]) + zero(values['fb_rv'+axis])*lookahead for axis in 'xyz']
            target[1] = max(.25, target[1])
            locations = t['locations']
            drift = max(math.dist(locations[0]['pos'], loc['pos']) for loc in locations)
            if drift > .0002:
                unstable_locations.append(dict(rec=t['rec'], drift=drift,
                    positions=[loc['pos'] for loc in locations]))
            for m in t['motion']:
                if m['api'] != 'Add Uniform Basic Linear Motion Device':
                    continue
                iv = {(n or 0): v for n, _, v in m['inputs']}
                assert iv[0] == 10 and iv[1] == 'fb_movex', (session, t['rec'], iv)
                assert abs(iv[2] - .22) < 1e-6
                # The decoder rounds vec3 components to four decimals. Allow their
                # propagated error after differencing and dividing by .22.
                # The old graph reevaluates location when constructing velocity.
                # Use the last logged root location read before the linear API,
                # rather than falsely treating the first read as immutable.
                loc_reads = [e for e in ee if e['rec'] == t['rec'] and
                             e['api'] == 'Get Entity Location and Rotation' and
                             len(e['chain']) == 1 and e['frame'] < m['frame']]
                loc = params(loc_reads[-1], 'outputs')[0]
                velocity = [(p - c) / iv[2] for p, c in zip(target, loc)]
                speed = math.hypot(*velocity)
                if speed > 45:
                    velocity = [v * 45 / speed for v in velocity]
                error = max(abs(x-y) for x, y in zip(velocity, iv[3]))
                assert error < .003, (session, t['rec'], error, velocity, iv[3])
                max_velocity_error = max(max_velocity_error, error)
                motion_checks += 1
            if i + 1 < len(chain['renders']):
                following = chain['renders'][i+1]
                gap = following['time']-t['time']
                if t['restartsTimer'] and gap > .22 + 1e-5:
                    active_gaps.append(dict(after=t['rec'], before=following['rec'], gap=gap,
                        uncovered=max(0, gap-.22),
                        arrivals=[a['tick'] for a in chain['arrivals'] if t['rec']<a['rec']<following['rec']]))
                if not t['restartsTimer']:
                    nonrenewed.append(dict(rec=t['rec'], nextRec=following['rec'], gap=gap))
        result.append(dict(session=session, recRange=summary['recRange'],
            detailRecords=len(rr), kernelTicks=[ticks[0], ticks[-1]],
            dt=kernel[0]['dt'], actualGravity=kernel[0]['gCacheWrite'],
            inputs=inputs, consumedActions=action_consumed,
            forceWrites=force_sets, kernelForceReads=kernel_force_reads,
            pulseWindows={slot:dict(Counter(str(zero(r['skillWrites'].get(slot, 0))) for r in kernel))
                          for slot in ('1207959571', '1207959590')},
            mirrorCommitsChecked=mirror_checks, motionCommandsChecked=motion_checks,
            maxMotionVelocityError=max_velocity_error,
            unstableLocations=unstable_locations,
            unstableClocks=unstable_clocks,
            mirrorAge=dict(min=min(age), max=max(age)),
            activeMotionGaps=active_gaps, nonrenewed=nonrenewed,
            clientF6MeasuredFrames=sum(r['loadFrames'] for r in kernel),
            maxKernelRecordFrames=max(r['frames'] for r in kernel)))
    (root/'analysis-details.json').write_text(json.dumps(result, ensure_ascii=False, indent=2)+'\n', encoding='utf8')
    idx = read('index/index')
    repo = Path(__file__).resolve().parents[3]
    script_paths = ['examples/football/scripts/'+n for n in (
        'analyze-three-playtests.py', 'summarize-three-playtests.py', 'complete-playtest-audit.py')]
    script_paths += ['.agents/skills/debug-log-investigator/scripts/'+n for n in (
        'gia_log.py', 'gia_log_query.py')]
    provenance = dict(source=idx['source'], map=read('parsed-loop')['input'],
        records=len(idx['records']), details=len(records),
        boundaries=[r['recRange'] for r in result],
        scripts={p:hashlib.sha256((repo/p).read_bytes()).hexdigest() for p in script_paths},
        scope='all detail frames, diagnostic f7, f6 if present; vec3 rounded by existing decoder',
        limits=['client f6 absent, not zero load', 'no free-force submission in these runs',
                'integer f3 does not measure network latency or display FPS',
                'frozen-input replay establishes formulas, not identical live engine execution'])
    (root/'analysis-provenance.json').write_text(json.dumps(provenance, ensure_ascii=False, indent=2)+'\n', encoding='utf8')
    print(json.dumps([dict(session=r['session'], ticks=r['kernelTicks'],
        mirrorCommits=r['mirrorCommitsChecked'], motions=r['motionCommandsChecked'],
        forceWrites=len(r['forceWrites']), consumedActions=len(r['consumedActions']),
        changingPositions=len(r['unstableLocations']), changingClocks=len(r['unstableClocks']),
        activeGaps=r['activeMotionGaps']) for r in result], ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
