"""Extract kernel timing and state from real client logs; no server logging required."""
import sys, json, math, statistics
from pathlib import Path
from collections import Counter
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / '.agents/skills/debug-log-investigator/scripts'))
import gia_log as g

def main():
    rows, counts = [], Counter()
    for ri, rec in enumerate(g.load(sys.argv[1])):
        sec, graph, payload = 0, None, None
        for f, w, v, _ in g.walk_fields(rec, 0, len(rec)):
            if f == 3: sec = v
            if f == 7:
                graph = next((x for k, _, x, _ in g.walk_fields(v, 0, len(v)) if k == 2), None)
            if f == 21: payload = v
        if graph != 1082130436 or payload is None: continue
        counts[sec] += 1
        row = {'rec': ri, 'sec': sec}
        frames = g.frames_of(payload)
        row['frames'] = len(frames)
        for head, ins, outs, load in frames:
            iv = {(i or 0): v for i, t, v in ins}
            ov = {(i or 0): v for i, t, v in outs}
            if iv.get(1) == 'fb_dt': row['dt'] = ov.get(0)
            if iv.get(0) == '__gsts_local_float_8' and 1 in iv: row['player_x'] = iv[1]
            if iv.get(0) == '__gsts_local_float_9' and 1 in iv: row['player_z'] = iv[1]
            if iv.get(0) == 'B':
                row.update(tick=iv.get(1), pos=iv.get(2), vel=iv.get(3), spin=iv.get(4), mode=iv.get(5))
            # Node IDs are varints, not one-byte indices (the kernel has > 255 nodes).
            node = g.read_varint(bytes.fromhex(head), 0)[0] if head else 0
            if node == 1233: row['carrier'] = ov.get(0) # source-specific index; diagnostic only
        rows.append(row)
    middle = {s: counts[s] for s in range(min(counts)+1, max(counts))}
    summary = {'graph':1082130436, 'records':len(rows), 'seconds':[min(counts),max(counts)],
        'complete_seconds':len(middle), 'hz_min':min(middle.values()), 'hz_max':max(middle.values()),
        'hz_mean':statistics.mean(middle.values()), 'hz_median':statistics.median(middle.values()),
        'hz_histogram':dict(Counter(middle.values())), 'low_seconds':{s:n for s,n in middle.items() if n<13},
        'dt_values':dict(Counter(r.get('dt') for r in rows)),
        'frames_max':max(r['frames'] for r in rows), 'frames_median':statistics.median(r['frames'] for r in rows),
        'state_packets':sum('pos' in r for r in rows)}
    out = Path(sys.argv[2]); out.mkdir(parents=True,exist_ok=True)
    (out/'client-trajectory.json').write_text(json.dumps(rows,ensure_ascii=False),encoding='utf-8')
    (out/'client-summary.json').write_text(json.dumps(summary,indent=2,ensure_ascii=False),encoding='utf-8')
    print(json.dumps(summary,indent=2,ensure_ascii=False))

if __name__ == '__main__': main()
