"""Run real CLI queries, compare every metadata record/string to the legacy parser.

Usage: node scripts/py.mjs <this file> <log.gia> <new evidence directory>
The caller explicitly supplies the complete sample set; run once per listed sample.
"""
import contextlib
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gia_log as g


def sha(text):
    return hashlib.sha256(text.encode('utf-8')).hexdigest()


def legacy(log):
    start = time.perf_counter()
    recs = g.load(log)
    outputs = {}
    for name, fn in [('records', lambda: g.cmd_records(recs, summary=True)),
                     ('server', lambda: g.cmd_text(recs)), ('lua', lambda: g.cmd_lua(recs))]:
        stream = io.StringIO()
        with contextlib.redirect_stdout(stream):
            fn()
        outputs[name] = stream.getvalue()
    elapsed = (time.perf_counter() - start) * 1000
    meta, messages, representatives, last = [], [], {}, {}
    for ri, raw in enumerate(recs):
        row = {'rec': ri, 'bytes': len(raw), 'graph': None, 'sec': None, 'f8': None, 'f21Bytes': 0, 'fields': {}}
        for f, w, x, _ in g.walk_fields(raw, 0, len(raw)):
            if w == 0:
                row['fields'][str(f)] = x
                if f == 3:
                    row['sec'] = x
                elif f == 8:
                    row['f8'] = x
            elif f == 7:
                for f2, _, v, _ in g.walk_fields(x, 0, len(x)):
                    if f2 == 2:
                        row['graph'] = v if isinstance(v, int) else int.from_bytes(v, 'big') if len(v) <= 4 else v.hex()
            elif f == 21:
                row['f21Bytes'] += len(x)
            elif f in (22, 23):
                for f2, w2, v, _ in g.walk_fields(x, 0, len(x)):
                    if f2 == 2 and w2 == 2:
                        messages.append({'rec': ri, 'channel': 'f%s' % f, 'text': v.decode('utf-8', 'replace')})
        meta.append(row)
        if row['f21Bytes']:
            representatives.setdefault(str(row['graph']), ri)
            last[str(row['graph'])] = ri
    for m in messages:
        m.update(sec=meta[m['rec']]['sec'], graph=meta[m['rec']]['graph'])
    frames = {}
    for ri in sorted(set(representatives.values()) | set(last.values())):
        stream = io.StringIO()
        with contextlib.redirect_stdout(stream):
            g.cmd_frames(recs, rec_filter=ri)
        frames[str(ri)] = sha(stream.getvalue())
    return {'legacyOverviewMs': elapsed, 'metadata': meta, 'messages': messages,
            'serverSha': sha(outputs['server']), 'luaSha': sha(outputs['lua']), 'framesSha': frames}


def main():
    if sys.argv[1] == '--legacy-child':
        Path(sys.argv[3]).write_text(json.dumps(legacy(sys.argv[2]), ensure_ascii=False), encoding='utf-8')
        return
    log, out = map(Path, sys.argv[1:3])
    out.mkdir(parents=True, exist_ok=True)
    if (out / 'index.json').exists():
        raise RuntimeError('Use a new evidence directory for a genuine cold build')
    baseline = out / 'legacy-proof.json'
    subprocess.run([sys.executable, __file__, '--legacy-child', str(log), str(baseline)], check=True)
    expected = json.loads(baseline.read_text(encoding='utf-8'))
    script = str(Path(__file__).resolve().parents[1] / 'gia_log_query.py')
    def run(command, *args):
        started = time.perf_counter()
        r = subprocess.run([sys.executable, script, str(log), command, '--out', str(out), *args],
                           check=True, capture_output=True, encoding='utf-8')
        return {**json.loads(r.stdout), 'processMs': (time.perf_counter() - started) * 1000}
    cold = run('prepare')
    warm = [run('prepare') for _ in range(3)]
    index = json.loads((out / 'index.json').read_text(encoding='utf-8'))
    assert [{k: v for k, v in row.items() if k != 'offset'} for row in index['records']] == expected['metadata']
    assert index['messages'] == expected['messages']
    for name in ('server', 'lua'):
        assert sha((out / (name + '.txt')).read_text(encoding='utf-8')) == expected[name + 'Sha']
    query_frames = []
    for rec, wanted in expected['framesSha'].items():
        result = run('frames', '--rec', rec)
        assert result['decodedRecords'] == [int(rec)]
        assert sha((out / 'frames.txt').read_text(encoding='utf-8')) == wanted
        query_frames.append({'rec': int(rec), 'ms': result['ms'], 'processMs': result['processMs']})
    plan = out / 'queries.json'
    plan.write_text(json.dumps([{'command': 'frames', 'rec': int(n)} for n in expected['framesSha']]), encoding='utf-8')
    batch = run('batch', '--queries', str(plan))
    for i, (rec, wanted) in enumerate(expected['framesSha'].items(), 1):
        assert sha((out / ('query-%02d' % i) / 'frames.txt').read_text(encoding='utf-8')) == wanted
    legacy_cli_ms = []
    for rec, wanted in expected['framesSha'].items():
        started = time.perf_counter()
        r = subprocess.run([sys.executable, str(Path(g.__file__)), str(log), 'frames', '--rec', rec],
                           check=True, capture_output=True, encoding='utf-8')
        legacy_cli_ms.append((time.perf_counter() - started) * 1000)
        assert sha(r.stdout) == wanted
    report = {'sampleManifest': [cold['source']], 'recordsCompared': len(index['records']),
              'stringsCompared': len(index['messages']), 'frameRecordsCompared': list(expected['framesSha']),
              'limits': ['n=1 real sample; warm prepare n=3',
                         'Frame decoding compared for first/last detail record per graph, not every frame in the log',
                         'Overview/text preparation is not full node analysis or the prior 119-second football audit',
                         'Legacy timing loads once then runs records summary/text/lua; excludes later parity proof generation',
                         'New CLI timing includes SHA validation, index/overview/text output; activity metadata is additional'],
              'legacyOverviewMs': expected['legacyOverviewMs'], 'cold': cold, 'warm': warm,
              'frameQueries': query_frames, 'batch': batch,
              'legacyFrameCliProcessMs': legacy_cli_ms, 'parity': 'PASS'}
    (out / 'benchmark.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({k: report[k] for k in ['recordsCompared', 'stringsCompared', 'frameRecordsCompared',
                                           'legacyOverviewMs', 'frameQueries', 'parity']}, indent=2))
    print('coldMs=%s warmMs=%s' % (cold['ms'], [r['ms'] for r in warm]))
    print('batchProcessMs=%s legacyFrameCliTotalProcessMs=%s' % (batch['processMs'], sum(legacy_cli_ms)))


if __name__ == '__main__':
    main()
