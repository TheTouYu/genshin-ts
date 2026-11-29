#!/usr/bin/env python3
"""Read-only indexed log queries. Skip f21 until selected; reuse gia_log's decoder."""
# @status: active (2026-11-30; workspace cache only, no game writes)
import argparse
import contextlib
import hashlib
import json
import os
from pathlib import Path
import tempfile
import time

import gia_log as g

SCHEMA = 1


def digest(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(8 * 1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()


def fields(buf, start, end):
    """Yield offsets rather than byte slices; length-delimited f21 stays unmaterialized."""
    i = start
    while i < end:
        tag, i = g.read_varint(buf, i)
        if i > end or not tag >> 3:
            raise ValueError('Invalid field tag at byte %s' % start)
        field, wire = tag >> 3, tag & 7
        value = None
        if wire == 0:
            begin = i
            value, i = g.read_varint(buf, i)
        elif wire == 2:
            size, i = g.read_varint(buf, i)
            begin = i
            i += size
        elif wire in (1, 5):
            begin = i
            i += 8 if wire == 1 else 4
        else:
            raise ValueError('Unsupported wire %s at byte %s' % (wire, i))
        if i > end:
            raise ValueError('Truncated field %s at byte %s' % (field, begin))
        yield field, wire, begin, i, value


def atomic_json(path, data):
    handle, name = tempfile.mkstemp(prefix=path.name + '.', dir=path.parent)
    try:
        with os.fdopen(handle, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
            f.write('\n')
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def fingerprint(path):
    st = path.stat()
    return st.st_size, st.st_mtime_ns


def prepare(log, out):
    log, out = Path(log).resolve(), Path(out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    before = fingerprint(log)
    started = time.perf_counter()
    source = {'path': str(log), 'bytes': before[0], 'sha256': digest(log)}
    hashed = time.perf_counter()
    parser = digest(Path(__file__)) + ':' + digest(Path(g.__file__))
    cache = out / 'index.json'
    try:
        data = json.loads(cache.read_text(encoding='utf-8'))
        if data['schema'] == SCHEMA and data['source'] == source and data['parser'] == parser:
            if fingerprint(log) != before:
                raise RuntimeError('Log changed while checking cache; use a stable snapshot')
            return data, True, {'sourceHashMs': (hashed - started) * 1000,
                                'cacheReadMs': (time.perf_counter() - hashed) * 1000, 'indexBuildMs': 0}
    except (FileNotFoundError, json.JSONDecodeError, KeyError):
        pass
    if not before[0]:
        raise ValueError('Empty log; expected a stable Beyond_Debug_Log snapshot')
    records, messages = [], []
    building = time.perf_counter()
    # Sequential reading avoids thousands of Windows mapped-file page faults.
    # Keep one buffer; offsets skip f21 without record/body/frame byte copies.
    with log.open('rb') as f:
        buf = f.read()
        # Match gia_log.load's established raw / 4-byte / 8-byte container handling.
        start = 0
        if len(buf) >= 4 and int.from_bytes(buf[:4], 'big') == len(buf) - 4:
            start = 8 if len(buf) >= 8 and int.from_bytes(buf[4:8], 'big') == len(buf) - 8 else 4
        for _, wire, a, b, _ in fields(buf, start, len(buf)):
            if wire != 2:
                raise ValueError('Expected a length-delimited top-level record')
            row = {'rec': len(records), 'offset': a, 'bytes': b - a,
                   'graph': None, 'sec': None, 'f8': None, 'f21Bytes': 0, 'fields': {}}
            for field, wire, p, q, value in fields(buf, a, b):
                if wire == 0:
                    row['fields'][str(field)] = value
                    if field == 3:
                        row['sec'] = value
                    elif field == 8:
                        row['f8'] = value
                elif field == 7 and wire == 2:
                    for f2, w2, p2, q2, v2 in fields(buf, p, q):
                        if f2 == 2:
                            raw = buf[p2:q2]
                            row['graph'] = v2 if w2 == 0 else int.from_bytes(raw, 'big') if len(raw) <= 4 else raw.hex()
                elif field == 21 and wire == 2:
                    row['f21Bytes'] += q - p
                elif field in (22, 23) and wire == 2:
                    for f2, w2, p2, q2, _ in fields(buf, p, q):
                        if f2 == 2 and w2 == 2:
                            messages.append({'rec': row['rec'], 'channel': 'f%s' % field,
                                             'text': buf[p2:q2].decode('utf-8', 'replace')})
            records.append(row)
    del buf
    if fingerprint(log) != before:
        raise RuntimeError('Log changed while indexing; use a stable snapshot')
    # Metadata can occur after text on the wire; attach it after the entire record scan.
    for message in messages:
        row = records[message['rec']]
        message.update(sec=row['sec'], graph=row['graph'])
    data = {'schema': SCHEMA, 'source': source, 'parser': parser,
            'records': records, 'messages': messages}
    atomic_json(cache, data)
    return data, False, {'sourceHashMs': (hashed - started) * 1000,
                         'cacheReadMs': (building - hashed) * 1000,
                         'indexBuildMs': (time.perf_counter() - building) * 1000}


def overview(data):
    graphs, activity = {}, {}
    for row in data['records']:
        gid, sec = row['graph'], row['sec']
        if gid is None:
            continue
        a = graphs.setdefault(str(gid), {'records': 0, 'detailRecords': 0, 'f21Bytes': 0, 'f8Min': None, 'f8Max': None})
        a['records'] += 1
        a['detailRecords'] += int(row['f21Bytes'] > 0)
        a['f21Bytes'] += row['f21Bytes']
        if row['f8'] is not None:
            a['f8Min'] = min(a['f8Min'], row['f8']) if a['f8Min'] is not None else row['f8']
            a['f8Max'] = max(a['f8Max'], row['f8']) if a['f8Max'] is not None else row['f8']
        if row['f21Bytes'] and sec is not None:
            d = activity.setdefault(str(gid), {}).setdefault(str(sec), {'records': 0, 'f21Bytes': 0})
            d['records'] += 1
            d['f21Bytes'] += row['f21Bytes']
    secs = [r['sec'] for r in data['records'] if r['sec'] is not None]
    return {'source': data['source'], 'records': len(data['records']),
            'seconds': [min(secs), max(secs)] if secs else None, 'graphs': graphs,
            'strings': {c: sum(m['channel'] == c for m in data['messages']) for c in ('f22', 'f23')},
            'activity': activity,
            'limits': ['f3 is integer session seconds; no subsecond or screen FPS claim',
                       'Missing detail is not proof of nonexecution',
                       'f22/f23 string counts are not event counts; preserve record and pair semantics',
                       'Local Lua does not establish remote device behavior',
                       'Activity byte counts are not f6 execution load']}


def select(row, args):
    return ((not args.rec or row['rec'] in args.rec) and
            (args.graph is None or str(row['graph']) == args.graph) and
            (args.sec is None or row['sec'] is not None and args.sec[0] <= row['sec'] <= args.sec[1]))


def seconds(value):
    parts = value.split(':')
    low, high = int(parts[0]), int(parts[-1])
    if len(parts) > 2 or high < low:
        raise argparse.ArgumentTypeError('Use N or inclusive START:END')
    return low, high


def query(data, out, args):
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    summary = overview(data)
    result = {'source': data['source'], 'records': summary['records'],
              'strings': summary['strings'], 'seconds': summary['seconds']}
    if args.command == 'prepare':
        atomic_json(out / 'overview.json', summary)
        for channel, name in [('f22', 'server.txt'), ('f23', 'lua.txt')]:
            with (out / name).open('w', encoding='utf-8', newline='\n') as f:
                for m in data['messages']:
                    if m['channel'] == channel:
                        f.write('rec%s: %s\n' % (m['rec'], m['text']))
        result['graphs'] = summary['graphs']
    elif args.command == 'text':
        matches = [m for m in data['messages'] if select(m, args) and
                   (args.channel == 'all' or m['channel'] == args.channel) and
                   (args.contains is None or args.contains in m['text'])]
        with (out / 'selected-messages.jsonl').open('w', encoding='utf-8', newline='\n') as f:
            for m in matches:
                f.write(json.dumps(m, ensure_ascii=False) + '\n')
        result.update(matches=len(matches), sample=[{**m, 'text': m['text'][:200]} for m in matches[:5]])
    else:
        matches = [r for r in data['records'] if select(r, args) and r['f21Bytes']]
        selected = matches[:args.max_records]
        def read_selected(f):
            for row in selected:
                f.seek(row['offset'])
                yield f.read(row['bytes'])
        gil = g.load_gil_index(args.gil) if args.gil else None
        with open(data['source']['path'], 'rb') as f, (out / 'frames.txt').open('w', encoding='utf-8', newline='\n') as dest:
            with contextlib.redirect_stdout(dest):
                g.cmd_frames(read_selected(f), gil=gil, record_ids=[r['rec'] for r in selected])
        result.update(matchedRecords=len(matches), decodedRecords=[r['rec'] for r in selected],
                      truncatedRecords=len(matches) > len(selected), output=str(out / 'frames.txt'))
    return result


def validate(args):
    if args.command == 'frames' and (not (args.rec or args.graph or args.sec) or args.max_records < 1 or args.contains):
        raise ValueError('Frames require --rec/--graph/--sec, positive --max-records; search saved frames for text')


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('log')
    ap.add_argument('command', choices=['prepare', 'text', 'frames', 'batch'])
    ap.add_argument('--out', required=True, help='Workspace evidence/cache directory')
    ap.add_argument('--rec', action='append', type=int)
    ap.add_argument('--graph')
    ap.add_argument('--sec', type=seconds)
    ap.add_argument('--channel', choices=['f22', 'f23', 'all'], default='all')
    ap.add_argument('--contains', help='Literal text substring; text queries only')
    ap.add_argument('--max-records', type=int, default=5)
    ap.add_argument('--gil', help='Map snapshot for optional node names; frames only')
    ap.add_argument('--queries', help='JSON array for batch; command/rec/graph/sec/channel/contains/maxRecords')
    args = ap.parse_args()
    plans = [args]
    if args.command == 'batch':
        if not args.queries:
            ap.error('batch requires --queries plan.json')
        raw = json.loads(Path(args.queries).read_text(encoding='utf-8-sig'))
        if not isinstance(raw, list) or not 1 <= len(raw) <= 20:
            ap.error('Batch plan must contain 1..20 queries')
        plans = []
        for item in raw:
            if not isinstance(item, dict) or item.get('command') not in ('text', 'frames'):
                ap.error('Each query must be a text or frames object')
            if set(item) - {'command', 'rec', 'graph', 'sec', 'channel', 'contains', 'maxRecords'}:
                ap.error('Unknown batch query field')
            plan = argparse.Namespace(**vars(args))
            plan.command = item['command']
            plan.rec = item.get('rec')
            if isinstance(plan.rec, int):
                plan.rec = [plan.rec]
            plan.graph = str(item['graph']) if item.get('graph') is not None else None
            plan.sec = seconds(str(item['sec'])) if item.get('sec') is not None else None
            plan.channel = item.get('channel', 'all')
            plan.contains = item.get('contains')
            plan.max_records = int(item.get('maxRecords', 5))
            if plan.channel not in ('all', 'f22', 'f23') or plan.rec is not None and (
                    not isinstance(plan.rec, list) or not all(isinstance(n, int) for n in plan.rec)):
                ap.error('Invalid channel or rec list')
            plans.append(plan)
    for plan in plans:
        validate(plan)
    started = time.perf_counter()
    before = fingerprint(Path(args.log))
    data, hit, timings = prepare(args.log, args.out)
    prepared = time.perf_counter()
    if args.command == 'batch':
        results = [query(data, Path(args.out) / ('query-%02d' % (i + 1)), plan) for i, plan in enumerate(plans)]
        atomic_json(Path(args.out) / 'batch-results.json', results)
        result = {'source': data['source'], 'queries': results}
    else:
        result = query(data, args.out, args)
    result['cacheHit'] = hit
    if fingerprint(Path(args.log)) != before:
        raise RuntimeError('Log changed during query; discard output and use a stable snapshot')
    timings['queryAndOutputMs'] = (time.perf_counter() - prepared) * 1000
    result['timings'] = {k: round(v, 3) for k, v in timings.items()}
    result['ms'] = round((time.perf_counter() - started) * 1000, 3)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
