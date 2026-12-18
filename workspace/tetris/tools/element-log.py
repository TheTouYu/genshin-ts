"""Summarize v9/v10 GIA events. Anonymous by design. Use node ../../scripts/py.mjs."""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
import json
from pathlib import Path
import re
import room_log

START = re.compile(r'arena (host|mirror|spectator) start id=(\d+) round=(\d+)(?: players=(\d+))?')
FRAME = re.compile(r'room frame v=\d+ stage=(\d+) match=(\d+) round=(\d+) mode=(\d+) players=([0-9,]*) ')
DT = re.compile(r'play-dt (\w+) n=(\d+) p50=([\d.]+) p95=([\d.]+) max=([\d.]+) over50=(\d+)')
VERSION = re.compile(r'build (v[\d.]+).*?\bfp=([0-9a-f]+) modules=(\d+)')
RESULT = re.compile(r'arena result winner=(\w+) reason=(\w+) at=([\d.]+)')


def collect_stats(rows):
    """One cumulative sample per board. Never add successive cumulative snapshots."""
    pending = None
    samples, incomplete = [], []
    identity = ('at', 'match', 'side', 'goal', 'deep', 'end', 'left')
    for record_id, clock, data in rows:
        key = tuple(data.get(k) for k in identity)
        part = int(data.get('part', 1))
        if part == 1 and 'hp' in data:
            if pending:
                incomplete.append(pending['first'])
            pending = dict(key=key, next=1, first=record_id, clock=clock, values={})
        if not pending or pending['key'] != key or pending['next'] != part:
            incomplete.append(pending['first'] if pending else record_id)
            pending = None
            continue
        values = pending['values']
        for k, v in data.items():
            if k not in ('last', 'part'):
                values[k] = int(v) if k != 'match' and v.isdigit() else v
        pending['next'] += 1
        if data.get('last') != '1':
            continue
        item = dict(records=[pending['first'], record_id], clock=pending['clock'], values=values)
        item['phase'] = 'left' if values.get('left') else 'closed' if values.get('end') else 'playing'
        item['sources'] = {}
        for label, prefix in [('active', 'r_'), ('air', 'a_'), ('gift', 'g_'), ('directHp', 'hp_')]:
            item['sources'][label] = {k[len(prefix):]: v for k, v in values.items() if k.startswith(prefix)}
        samples.append(item)
        pending = None
    if pending:
        incomplete.append(pending['first'])
    return samples, incomplete


def run(file):
    rows = [room_log.record(r) for r in room_log.gia.load(file)]
    cuts = [0, *room_log.boundaries([r[0] for r in rows]), len(rows)]
    sessions = []
    for begin, end in zip(cuts, cuts[1:]):
        s = dict(records=[begin, end-1], boot=[], builds=[], starts=[], accepted=[], ignored=[], faults=[],
                 frameBlocks=0, nobody=0, early=0, stats=[], transitions=[])
        laps = defaultdict(list)
        prev = current = None
        ticks = Counter()
        for n in range(begin, end):
            t, _, blocks, texts = rows[n]
            s['frameBlocks'] += len(blocks)
            for ch, msg in texts:
                if ch == 22:
                    if msg == 'room-boot':
                        s['boot'].append([n, t])
                    elif msg == 'room-tick':
                        if not s['boot']:
                            s['early'] += 1
                        if t is not None and t <= 30:
                            ticks[t] += 1
                    elif msg == 'run-end-ok':
                        s['accepted'].append([n, t])
                        if current and 'end' not in current:
                            current['end'] = [n, t]
                    elif msg == 'run-end-ignored':
                        s['ignored'].append([n, t])
                    elif msg == 'lobby-action-nobody':
                        s['nobody'] += 1
                    continue
                if ch != 23:
                    continue
                if m := VERSION.search(msg):
                    s['builds'].append([n, *m.groups()])
                    prev = current = None
                elif m := FRAME.match(msg):
                    stage, game, rd, mode, people = m.groups()
                    state = (int(stage), int(game), int(rd), int(mode), len(people.split(',')) if people else 0)
                    if state != prev:
                        s['transitions'].append([n, t, *state])
                        prev = state
                elif m := START.match(msg):
                    role, game, rd, players = m.groups()
                    net = prev and prev[1:3] == (int(game), int(rd)) and prev[0] in (2, 3)
                    current = dict(start=[n, t], role=role, game=int(game), rd=int(rd),
                                   mode=prev[3] if net else None, players=prev[4] if net else int(players or 0))
                    s['starts'].append(current)
                elif (m := RESULT.match(msg)) and current:
                    current['result'] = [n, t, *m.groups()]
                elif msg == 'session screen=direct.home' and current:
                    current['home'] = [n, t]
                    current = None
                elif m := DT.match(msg):
                    laps[m[1]].append([int(m[2]), float(m[3]), float(m[4]), float(m[5]), int(m[6])])
                elif msg.startswith('element-stat '):
                    # No player text or account information in the public report.
                    s['stats'].append([n, t, dict(re.findall(r'(\w+)=([0-9A-Za-z.,_/-]+)', msg))])
                elif re.search(r'platform fail|module FAIL|session fail|exception|traceback|attempt to ', msg, re.I):
                    s['faults'].append([n, t, msg.split(' :: ')[0][:65]])
        # f3 can reset on a client reload while the server keeps running.
        # A missing boot in this slice is unknown, not a pre-boot violation.
        if not s['boot']:
            s['early'] = None
        s['tick30'] = dict(sorted(ticks.items()))
        s['dt'] = {}
        for page, windows in laps.items():
            p95 = sorted(w[2] for w in windows)
            s['dt'][page] = dict(windows=len(windows), samples=sum(w[0] for w in windows),
                                 medianWindowP95=p95[(len(windows)-1)//2], maxWindowP95=p95[-1],
                                 max=max(w[3] for w in windows), over50=sum(w[4] for w in windows))
        s['samples'], s['incompleteStats'] = collect_stats(s['stats'])
        sessions.append(s)
    return dict(file=file.name, sha=sha256(file.read_bytes()).hexdigest(), sessions=sessions)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('paths', nargs='+', type=Path)
    cli.add_argument('--out', type=Path, required=True)
    args = cli.parse_args()
    files = sorted({f.resolve() for p in args.paths for f in (p.glob('*.gia') if p.is_dir() else [p])})
    if not files or args.out.suffix != '.json':
        cli.error('expected at least one GIA and a JSON output')
    data = [run(f) for f in files]
    for rec in data:
        for s in rec['sessions']:
            print(rec['file'][:19], s['records'], s['builds'], len(s['starts']), 'starts', len(s['accepted']),
                  'accepted', len(s['samples']), 'board samples', len(s['incompleteStats']), 'partial', len(s['faults']), 'faults')
    args.out.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding='utf8')


if __name__ == '__main__':
    main()
