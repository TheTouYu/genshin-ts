"""Read-only v14 room triage. Reuse the repository's GIA decoder, never print player names."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / '.agents/skills/debug-log-investigator/scripts'))
import gia_log as gia

RELAY, CLOCK = 1073741826, 1073741828
BUILD = re.compile(r'build (v[0-9.]+).*?fp=([a-f0-9]+)')


def record(raw):
    sec = graph = None
    frames, messages = [], []
    for field, wire, value, _ in gia.walk_fields(raw, 0, len(raw)):
        if field == 3 and wire == 0:
            sec = value
        elif field == 21 and wire == 2:
            frames.append(value)
        elif field in (7, 22, 23) and wire == 2:
            for tag, _, data, _ in gia.walk_fields(value, 0, len(value)):
                if tag != 2:
                    continue
                if field == 7:
                    graph = data if isinstance(data, int) else int.from_bytes(data, 'big')
                elif isinstance(data, bytes):
                    messages.append((field, data.decode('utf-8', 'replace')))
    return sec, graph, frames, messages


def boundaries(seconds):
    # A new boot can have hundreds of untimed records BEFORE the first second.
    last = None
    for i, sec in enumerate(seconds):
        if sec is not None:
            if last is not None and sec < seconds[last]:
                yield last + 1
            last = i


def words(params, start):
    """A whole 10-int signal, not just an operator whose third input happens to be 60."""
    if len(params) != start + 10:
        return None
    result = []
    for expected, (index, typ, value) in enumerate(params[start:], start):
        if index != expected or typ != 3 or not (value == '' or isinstance(value, int)):
            return None
        result.append(0 if value == '' else value)
    return result


def roster(parts):
    if set(parts) != {60, 61, 62, 63}:
        return None
    counts = parts[60][5]
    size, playing = (counts >> 17) & 31, (counts >> 8) & 15
    if not 1 <= size <= 16 or playing > min(size, 8):
        return None
    ids = [(parts[62][4 + i // 4] >> (7 * (i % 4))) & 31 for i in range(size)]
    if len(set(ids)) != size or not all(1 <= p <= 16 for p in ids):
        return None
    return ','.join(map(str, ids)) + f' / {playing}'


def summarize(rows, first, end):
    loads, seconds, ticks, line_counts, rosters = (Counter() for _ in range(5))
    builds, opens, solo = [], [], []
    missing = measured = hello = hello_load = incomplete = 0
    relay_seen = hello_measured = False
    for i in range(first, end):
        sec, graph, blocks, messages = rows[i]
        for field, line in messages:
            line_counts[f'f{field}'] += 1
            if field == 22 and line == 'room-tick' and sec is not None:
                ticks[sec] += 1
            if field != 23:
                continue
            match = BUILD.search(line)
            if match:
                builds.append([i, *match.groups()])
            if 'pad note open which=solo' in line:
                solo.append(i)
            if match := re.search(r'room open members=(\d+)', line):
                opens.append([i, int(match[1])])
        packets = defaultdict(lambda: defaultdict(dict))
        empty = False
        total = 0
        has_load = False
        for block in blocks:
            for _, ins, outs, load in gia.frames_of(block):
                if load is None:
                    missing += 1
                else:
                    has_load = True
                    measured += 1
                    total += load
                    loads[str(graph)] += load
                    if sec is not None:
                        seconds[sec] += load
                if graph == RELAY and (pkt := words(outs, 3)) and [p[1] for p in outs[:3]] == [1, 2, 1]:
                    relay_seen = True
                    if pkt[2] == 40 and not any(pkt[3:]):
                        empty = True
                if graph == CLOCK and (pkt := words(ins, 1)):
                    if pkt[:2] == [0, 0] and 60 <= pkt[2] <= 63 and ins[0][1] == 1:
                        packets[pkt[3]][ins[0][2]][pkt[2]] = pkt
        if empty:
            hello += 1
            hello_load += total
            hello_measured |= has_load
        # Count a server publication once, not once per recipient. AUX masks may differ.
        for recipients in packets.values():
            groups = {roster(parts) for parts in recipients.values()}
            if len(groups) == 1 and None not in groups:
                rosters[groups.pop()] += 1
            else:
                incomplete += 1
    return dict(records=[first, end - 1], builds=builds, lines=line_counts,
                f6=sum(loads.values()) if measured else None, f6Present=measured, f6Missing=missing,
                byGraph=loads, peakSecLoad=seconds.most_common(1), tickPeak=ticks.most_common(1),
                emptyHelloRecords=hello if relay_seen else None,
                emptyHelloRecordF6=hello_load if hello_measured else None,
                memberIdsAndPlayerCount=rosters, incompleteOrDisagree=incomplete,
                legacySoloRecords=solo, roomOpenRecordMembers=opens)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path, help='frozen .gia (not a live directory)')
    parser.add_argument('--cut', action='append', type=int, help='first record of another session; overrides auto, repeatable')
    args = parser.parse_args()
    digest = hashlib.sha256(args.log.read_bytes()).hexdigest()
    rows = [record(raw) for raw in gia.load(args.log)]
    if not rows or digest != hashlib.sha256(args.log.read_bytes()).hexdigest():
        parser.error('empty or changing source; use a frozen log')
    cuts = args.cut or list(boundaries([row[0] for row in rows]))
    edges = [0, *cuts, len(rows)]
    if edges != sorted(set(edges)):
        parser.error('cuts must be unique, increasing and inside this log')
    sessions = [summarize(rows, a, b) for a, b in zip(edges, edges[1:])]
    if not any(s['memberIdsAndPlayerCount'] or s['roomOpenRecordMembers'] or
               (s['builds'] and s['tickPeak']) for s in sessions):
        parser.error('no v14 room evidence; do not infer a zero load or a one-person room')
    print(json.dumps(dict(sha256=digest, split='manual' if args.cut else 'f3 reset estimate',
                          sessions=sessions), indent=2))


if __name__ == '__main__':
    main()
