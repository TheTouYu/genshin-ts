#!/usr/bin/env python3
"""room_perf.py — 方块大战试玩日志的只读负载分析（f6 / 节点 / 触发 / 场景 / 时间窗）。

版本不在文件名/工具名/模板里写死：报告中的客户端构建从本次输入的 f23 `build vX.YY … fp=…` 行提取；
无 f23 的会话标“未确认”，不沿用任何历史版本的结论。

从主仓根运行（仓库 Python 包装）：
  node scripts/py.mjs workspace/tetris/tools/room_perf.py workspace/tetris/.scratch/v691-logs \
      --meta workspace/tetris/.scratch/split3054/candidate-20261215-155640 \
      --out workspace/tetris/.scratch/v691-logs \
      --replay workspace/tetris/.scratch/v691-logs/replay.json

输入是冻结的 .gia 副本（不重新采集、不写游戏/地图/桌面）。只读源日志；运行产物只写到 --out。
输出：<out>/report.json（全量结构化数据）+ <out>/REPORT.md（人读摘要）；未指定 --out 时只打印 JSON。
报告内文件名把 UID 数字段替换为 <uid>（校验仍对真实文件 SHA256/bytes）；replay.json 只含数值与短标签。

口径要点（与 docs/game-engine-knowledge/debug-log-format.md、debug-log-investigator 一致）：
- f21 帧：`f6`=节点计算的负载（recorded），缺 f6 的帧记 missing，**不补 0**。
  总和 load/峰值是“已记录帧”的下界；**有记录帧的 mean=load/有f6帧数是条件均值，不是下界**（缺 f6 的帧未计入，可能有样本偏差）。
- f3 是整秒桶。切局：按 f3 回退切分，并把回退前**无时间戳的连续记录**归到下一局（可用 --cut 手工覆盖）。
- head 是 varint 调用栈：首 varint=主节点；多 varint 头是循环控制子步（首=循环/宿主节点，末=子步号，
  不是同号主图节点）。本工具同时给 full-chain / 末 varint(byLeaf) / 直接节点(byNode)，不硬编码节点号。
- 触发事件取自每条记录首帧：timer 名、signal kind、实体创建；不用记录先后猜计时器是谁的。
- 4 包=CLOCK 图发送的 60/61/62/63 四份快照；复刻 room_log 的整包 10-int 解码与 roster 判据。
- 场景是按 f23/f22 标记重建的**可复核启发式**分段（大厅房间邀请/组队、对局、单人、启动、待机），
  原始记录范围/证据在 scenarios.segments 与 timeline 里，不是游戏内画面断言。
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
REPO = HERE.parents[2]
SKILL_SCRIPTS = REPO / '.agents' / 'skills' / 'debug-log-investigator' / 'scripts'
if str(SKILL_SCRIPTS) not in sys.path:
    sys.path.insert(0, str(SKILL_SCRIPTS))
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import gia_log as gia
import room_log

GRAPH_NAMES = {1073741825: 'SETTLE', 1073741826: 'RUN', 1073741827: 'LOBBY', 1073741828: 'CLOCK'}
GRAPH_ORDER = ['CLOCK', 'LOBBY', 'RUN', 'SETTLE']
CLOCK_ID = 1073741828

VERSION_RE = re.compile(r'build (v[0-9][0-9.]*)[^\n]*?fp=([a-f0-9]+)')
ROOM_FRAME_RE = re.compile(
    r'room frame v=(\d+) stage=(\d+) match=(\d+) round=(\d+) mode=(\d+) '
    r'players=([^\s]*) readyMask=(\d+) left=(\d+) members=(\d+)')
ROOM_OPEN_RE = re.compile(r'room open members=(\d+)')
ROOM_ACT_RE = re.compile(r'room act id=(\S+)')
SCREEN_RE = re.compile(r'session screen=(\S+)')
GUIDE_START_RE = re.compile(r'(?:guide start formal kind=|guide formal start kind=|guide start$|guide begin kind=)(\w+)?')
ARENA_HOST_RE = re.compile(r'arena host start id=(\d+) round=(\d+) players=(\d+)')

PHASE_MARKERS = ('tetris-grace-victory', 'settle-victory', 'run-end-ok', 'run-end-ignored',
                 'room->play-again', 'guide-ok-match', 'guide-ok-solo')
VICTORY_MARKERS = ('tetris-grace-victory', 'settle-victory')
F22_EXCLUDE_FIRST30 = ('room-tick',)

SCENARIO_NAMES = ['boot', 'idle_menu', 'solo_play', 'room_lobby', 'match_play', 'settle']


# ---------------------------------------------------------------------------
# 基础工具：varint / 参数 / 统计桶 / 文件
# ---------------------------------------------------------------------------

def head_varints(head_hex):
    """head hex → varint 元组（调用栈；多 varint 时尾项是循环控制子步）。"""
    try:
        b = bytes.fromhex(head_hex)
    except (ValueError, TypeError):
        return ()
    out = []
    value = shift = 0
    for byte in b:
        value |= (byte & 0x7f) << shift
        if not byte & 0x80:
            out.append(value)
            value = shift = 0
        else:
            shift += 7
    if shift:
        out.append(value)
    return tuple(out)


def param_at(params, index):
    """取帧参数列表里 index 号参数的值（0 号参数可能省略 index）。"""
    for idx, typ, val in params:
        if (idx if idx is not None else 0) == index:
            return val
    return None


def param_type_at(params, index):
    """取 (type, value)；缺 index 返回 (None, None)。用于不依赖节点号的入口结构识别。"""
    for idx, typ, val in params:
        if (idx if idx is not None else 0) == index:
            return typ, val
    return None, None


def new_stat():
    return {'calls': 0, 'recorded': 0, 'missing': 0, 'load': 0}


def bump(bucket, load):
    bucket['calls'] += 1
    if load is None:
        bucket['missing'] += 1
    else:
        bucket['recorded'] += 1
        bucket['load'] += load


def finalize(bucket, share_total=None, frames_key='calls'):
    """把内部计数桶转成可读指标；没有 recorded 时 mean=None，绝不补 0。"""
    calls = bucket.get(frames_key, bucket.get('calls', 0))
    rec = bucket.get('recorded', 0)
    load = bucket.get('load', 0)
    out = {
        'load': load if rec else None,
        'recordedFrames': rec,
        'missingFrames': bucket.get('missing', 0),
        'frames': calls,
        'calls': calls,
        'mean': (load / rec) if rec else None,
        'missingShare': (bucket.get('missing', 0) / calls) if calls else None,
    }
    if rec == 0 and calls == 0:
        out['load'] = None
    if share_total:
        out['share'] = (load / share_total) if rec else 0.0
    return out


def pct(x):
    return None if x is None else round(x * 100, 2)


def log_raw_bytes(data):
    """同 gia.load 的剥头逻辑，但从 bytes 解析，供纯内存测试复用。"""
    skip = 4
    if len(data) >= 8 and int.from_bytes(data[4:8], 'big') == len(data) - 8:
        skip = 8
    body = data[skip:] if len(data) >= 4 and int.from_bytes(data[:4], 'big') == len(data) - 4 else data
    return gia.parse_records(body)


def read_raw(path):
    return gia.load(path)


# ---------------------------------------------------------------------------
# 图元数据（解码后的 GIA；仅用于 kind/api 标注，不参与 f6 统计）
# ---------------------------------------------------------------------------

def load_meta(meta_path):
    if not meta_path:
        return None, None
    p = Path(meta_path)
    if not p.exists():
        return None, None
    meta = {}
    files = sorted(p.glob('*.json')) if p.is_dir() else [p]
    for f in files:
        try:
            data = json.loads(f.read_text(encoding='utf-8'))
        except (OSError, ValueError, UnicodeDecodeError):
            continue
        if not isinstance(data, dict) or 'nodes' not in data or 'id' not in data:
            continue
        gid = data.get('id')
        if not isinstance(gid, int):
            continue
        nodes = {}
        for n in data.get('nodes', []):
            if isinstance(n, dict) and 'index' in n:
                nodes[int(n['index'])] = {
                    'api': n.get('api'), 'kind': n.get('kind'),
                    'concrete_id': n.get('concrete_id'),
                }
        meta[gid] = {'name': data.get('name'), 'node_count': data.get('node_count'), 'nodes': nodes}
    if not meta:
        return None, None
    return meta, str(p)


def node_info(meta, graph_id, node_id):
    if not meta:
        return None, None, None
    g = meta.get(graph_id)
    if not g:
        return None, None, None
    n = g['nodes'].get(node_id)
    if not n:
        return None, None, None
    return n.get('api'), n.get('kind'), n.get('concrete_id')


# ---------------------------------------------------------------------------
# 触发事件与 4 包
# ---------------------------------------------------------------------------

def _structural_trigger(graph, outs):
    """不依赖节点号/元数据的入口识别（按事件输出形状）。

    - 计时器事件：OUT2 = timerName(String)，OUT3.. 为参数；
    - 实体现身：只有 OUT0=实体、OUT1=GUID；
    - 监听信号：13 个事件输出（OUT3..12 为 10-int payload），OUT5=kind(Integer)；
    - SETTLE 两个监听器：seat 监听器 4 个输出（OUT3=seat）；ach 监听器 6 个输出（OUT3=id,OUT4=delta,OUT5=seat）。
    """
    g = GRAPH_NAMES.get(graph)

    def typ(i):
        return param_type_at(outs, i)[0]

    def val(i):
        return param_type_at(outs, i)[1]

    def timer():
        name = val(2)
        return ('timer', str(name) if name is not None else '?')

    def signal():
        kind = val(5)
        return ('signal', str(kind) if kind is not None else '?')

    if g == 'CLOCK':
        if typ(2) == 6:
            return timer()
        if len(outs) <= 2:
            return ('event', 'entity_created')
    elif g == 'LOBBY':
        if typ(2) == 6:
            return timer()
        if len(outs) >= 13 and typ(5) == 3:
            return signal()
    elif g == 'RUN':
        if len(outs) >= 13 and typ(5) == 3:
            return signal()
    elif g == 'SETTLE':
        if typ(2) == 6:
            return timer()
        if len(outs) <= 2:
            return ('event', 'entity_created')
        if len(outs) >= 6 and typ(5) == 3:
            sid, delta, seat = val(3), val(4), val(5)
            return ('signal', f'ach:{sid}:{delta}:{seat}')
        if len(outs) >= 4 and typ(3) == 3:
            seat = val(3)
            return ('signal', f'seat:{seat}' if seat is not None else 'seat')
    return None


def classify_trigger(graph, frames, meta=None):
    """根据首帧入口节点与输出判定触发。返回 (type, detail) 或 None。

    入口优先按 `meta`（解码 GIA）API 识别：When Entity Is Created / When Timer Is Triggered /
    复合:监听信号；meta 缺失或该节点未映射时，按输出结构 `_structural_trigger` 回退
    （不依赖任何历史节点号，换版本重编号也能识别）。SETTLE 的 seat/ach 监听器由输出个数区分。
    """
    if not frames:
        return None
    head, ins, outs, load = frames[0]
    chain = head_varints(head)
    if not chain:
        return None
    root = chain[0]
    g = GRAPH_NAMES.get(graph)
    api = None
    if meta and graph is not None:
        api, _kind, _cid = node_info(meta, graph, root)
    a = str(api or '')

    def timer_trigger():
        name = param_at(outs, 2)
        return ('timer', str(name) if name is not None else '?')

    def signal_trigger():
        kind = param_at(outs, 5)
        return ('signal', str(kind) if kind is not None else '?')

    if a:
        if g == 'CLOCK':
            if 'When Entity Is Created' in a:
                return ('event', 'entity_created')
            if 'When Timer Is Triggered' in a:
                return timer_trigger()
        elif g == 'LOBBY':
            if '监听信号' in a:
                return signal_trigger()
            if 'When Timer Is Triggered' in a:
                return timer_trigger()
        elif g == 'RUN':
            if '监听信号' in a:
                return signal_trigger()
        elif g == 'SETTLE':
            if 'When Entity Is Created' in a:
                return ('event', 'entity_created')
            if 'When Timer Is Triggered' in a:
                return timer_trigger()
            if '监听信号' in a:
                if len(outs) >= 6:
                    sid, delta, seat = param_at(outs, 3), param_at(outs, 4), param_at(outs, 5)
                    return ('signal', f'ach:{sid}:{delta}:{seat}')
                seat = param_at(outs, 3)
                return ('signal', f'seat:{seat}' if seat is not None else 'seat')
    # meta 未提供 / 节点未映射：按入口输出结构回退，不依赖历史节点号
    st = _structural_trigger(graph, outs)
    if st is not None:
        return st
    # 最后兜底：未知结构不猜测具体触发，保留 head 根
    return ('other', f'{g or graph}:{root}')


def trigger_key(trig):
    if not trig:
        return None
    typ, detail = trig
    if typ in ('timer', 'signal'):
        return f'{typ}:{detail}'
    if typ == 'event':
        return f'event:{detail}'
    return f'other:{detail}'


def extract_sends(frames):
    """从 CLOCK 帧里取 tetris_mp_msg 发送调用（目标实体 + 10-int payload）。

    注意 64/65 等定向包的 payload.from 可以是邀请人/剩余待回应者（非 0），
    因此不能要求 payload[0:2]==[0,0]；60..63 广播包才是 from=0,seq=0。
    """
    sends = []
    for head, ins, outs, load in frames:
        if len(ins) < 11 or ins[0][1] != 1:
            continue
        pkt = room_log.words(ins, 1)
        if pkt is None:
            continue
        kind = pkt[2]
        if isinstance(kind, int) and 30 <= kind <= 79:
            sends.append({'entity': ins[0][2], 'kind': kind, 'pkt': pkt, 'load': load, 'head': head})
    return sends


# ---------------------------------------------------------------------------
# 场景状态机（启发式，证据可复核）
# ---------------------------------------------------------------------------

class ScenarioTracker:
    """按记录顺序读取 f22/f23 标记，给出每条记录的场景标签并保留证据。"""

    def __init__(self):
        self.boot_rec = None
        self.boot_sec = None
        self.boot_done = False
        self.stage = None
        self.match = None
        self.room_view = False
        self.room_view_seq = -1
        self.solo_active = False
        self.solo_seq = -1
        self.multi_active = False
        self.multi_seq = -1
        self.victory_count = 0
        self.evidence = {}
        self.events = []          # 关键标记时间线（f22 非 tick + 关键 f23）
        self.victory_recs = []    # tetris-grace-victory 记录
        self.transitions = []     # 场景切换点
        self._last_label = None

    def _event(self, rec, sec, source, text):
        self.events.append({'rec': rec, 'sec': sec, 'source': source, 'text': text})

    def _set_room(self, rec):
        self.room_view = True
        self.room_view_seq = rec
        self.evidence['room_open_rec'] = rec if 'room_open_rec' not in self.evidence else self.evidence['room_open_rec']

    def observe(self, rec, sec, msgs):
        for field, text in msgs:
            if field == 22:
                self._observe_f22(rec, sec, text)
            elif field == 23:
                self._observe_f23(rec, sec, text)
        label = self._label(rec, sec)
        if label != self._last_label:
            self.transitions.append({'rec': rec, 'sec': sec, 'scenario': label})
            self._last_label = label
        return label

    def _observe_f22(self, rec, sec, text):
        base = text.split(' ')[0] if text else ''
        if text in ('tetris-boot', 'room-boot'):
            if not self.boot_done or self.boot_rec is None:
                self.boot_done = True
            if text == 'room-boot' or self.boot_rec is None:
                self.boot_rec = rec
                self.boot_sec = sec
            self.evidence['boot_' + text.replace('-', '_')] = {'rec': rec, 'sec': sec}
            self._event(rec, sec, 'f22', text)
        elif text.startswith('tetris-grace-victory') or text.startswith('settle-victory'):
            self.victory_count += 1
            self.victory_recs.append(rec)
            self.solo_active = False
            self.multi_active = False
            self._event(rec, sec, 'f22', text)
        elif text in ('run-end-ok', 'run-end-ignored', 'room->play-again', 'guide-ok-match', 'guide-ok-solo',
                      'seat-stamp', 'push-ack', 'ack-d1', 'ack-d5'):
            self._event(rec, sec, 'f22', text)
        elif text.startswith('room-tick'):
            pass
        elif text.startswith('tetris-') or text.startswith('room-') or text.startswith('guide-') or text.startswith('seat-'):
            self._event(rec, sec, 'f22', text)

    def _observe_f23(self, rec, sec, text):
        m = ROOM_FRAME_RE.search(text)
        if m:
            self.stage = int(m.group(2))
            self.match = int(m.group(3))
            if self.match > 0 and self.stage > 0:
                self.room_view = True
                self.room_view_seq = rec
            if self.stage == 0 and self.match == 0:
                self.room_view = False
            self._event(rec, sec, 'f23', 'room frame stage=%d match=%d players=%s readyMask=%s' % (
                self.stage, self.match, m.group(6), m.group(7)))
            return
        if 'room open members=' in text:
            self._set_room(rec)
            self._event(rec, sec, 'f23', text)
            return
        m = SCREEN_RE.search(text)
        if m:
            screen = m.group(1)
            if screen.startswith('room'):
                self._set_room(rec)
            self._event(rec, sec, 'f23', text)
            return
        m = ROOM_ACT_RE.search(text)
        if m:
            act = m.group(1)
            if act in ('room.member.invite',) or act.startswith('room.member.invite.') or \
               act.startswith('room.pick.') or act.startswith('room.tab.') or \
               act.startswith('room.invite.') or act == 'room.match.join' or act == 'room.start':
                self._set_room(rec)
            if act == 'room.close':
                if not self.stage:
                    self.room_view = False
            if act == 'room.solo.start':
                self.solo_active = True
                self.solo_seq = rec
                self.multi_active = False
                self._set_room(rec)
            if act == 'room.start':
                self.evidence['last_room_start_rec'] = rec
            self._event(rec, sec, 'f23', text)
            return
        if text.startswith('guide formal start') or text.startswith('guide begin '):
            m = GUIDE_START_RE.search(text)
            kind = m.group(1) if m else ''
            if kind == 'multi' or text.startswith('guide begin kind=multi'):
                self.multi_active = True
                self.multi_seq = rec
            else:
                self.solo_active = True
                self.solo_seq = rec
            self._event(rec, sec, 'f23', text)
            return
        if text.startswith('guide start'):
            self.solo_active = True
            self.solo_seq = rec
            self._event(rec, sec, 'f23', text)
            return
        if ARENA_HOST_RE.search(text):
            self.multi_active = True
            self.multi_seq = rec
            self._event(rec, sec, 'f23', text)
            return
        if text.startswith('guide formal end') or text.startswith('guide end') or text.startswith('guide stage=0'):
            self.solo_active = False
            self.multi_active = False
            self._event(rec, sec, 'f23', text)
            return
        if text.startswith('guide stage='):
            self._event(rec, sec, 'f23', text)

    def _label(self, rec, sec):
        if not self.boot_done or sec is None:
            return 'boot'
        if self.boot_sec is not None and sec <= self.boot_sec:
            return 'boot'
        if self.stage is not None and self.stage == 4:
            return 'settle'
        if self.stage is not None and self.stage >= 3:
            return 'match_play'
        if self.stage in (1, 2):
            return 'room_lobby'
        if self.multi_active:
            return 'match_play'
        if self.room_view and (not self.solo_active or self.room_view_seq >= self.solo_seq):
            return 'room_lobby'
        if self.solo_active:
            return 'solo_play'
        return 'idle_menu'


# ---------------------------------------------------------------------------
# 会话切分
# ---------------------------------------------------------------------------

def session_cuts(secs):
    """f3 回退处切局；回退前紧邻的无时间戳连续记录归到下一局。

    返回 (cuts, moves)：cuts 为后续会话首记录下标；moves 记录每次回退与回退后的起点。
    """
    cuts = []
    moves = []
    last_sec = None
    last_idx = None
    for i, sec in enumerate(secs):
        if sec is None:
            continue
        if last_sec is not None and sec < last_sec:
            j = i
            while j > 0 and secs[j - 1] is None:
                j -= 1
            if j <= last_idx:
                j = last_idx + 1
            if j >= len(secs):
                j = i
            cuts.append(j)
            moves.append({'resetAt': i, 'fromSec': last_sec, 'toSec': sec, 'cut': j})
        last_sec = sec
        last_idx = i
    return cuts, moves


# ---------------------------------------------------------------------------
# 时间窗
# ---------------------------------------------------------------------------

def window_stats(by_second, sizes):
    """3/5/10s 连续窗。

    strict：窗口内每个 f3 秒都有至少 1 帧 recorded f6；空秒/全缺帧秒不许当 0。
    wallclock：墙钟滑窗（按 f3 秒），未观测秒明确计入 emptySeconds，只作下界参考。
    """
    out = {}
    rows = {r['sec']: r for r in by_second}
    if not rows:
        return {str(w): {'strict': {'count': 0, 'max': None, 'top': []},
                         'wallclock': {'count': 0, 'max': None, 'top': []}} for w in sizes}
    lo, hi = min(rows), max(rows)

    def total_at(sec):
        r = rows.get(sec)
        if not r or not r.get('hasRecordedF6'):
            return None
        return r['load']

    for w in sizes:
        strict = []
        for start in range(lo, hi - w + 2):
            vals = [total_at(s) for s in range(start, start + w)]
            if any(v is None for v in vals):
                continue
            window = {'startSec': start, 'endSec': start + w - 1, 'load': sum(vals), 'coveredSeconds': w}
            strict.append(window)
        strict.sort(key=lambda x: (-x['load'], x['startSec']))
        wall = []
        for start in range(lo, hi - w + 2):
            secs = list(range(start, start + w))
            present = [s for s in secs if s in rows]
            rec_secs = [s for s in secs if total_at(s) is not None]
            load = sum(total_at(s) for s in rec_secs)
            empty = [s for s in secs if s not in rows]
            unrecorded = [s for s in secs if s in rows and total_at(s) is None]
            window = {
                'startSec': start, 'endSec': start + w - 1, 'load': load,
                'observedSeconds': len(rec_secs), 'emptySeconds': len(empty),
                'unrecordedSeconds': len(unrecorded), 'complete': len(rec_secs) == w,
                'emptySecList': empty[:12], 'unrecordedSecList': unrecorded[:12],
                'missingFrames': sum(rows[s]['missingFrames'] for s in present),
            }
            wall.append(window)
        wall.sort(key=lambda x: (-x['load'], x['startSec']))
        out[str(w)] = {
            'strict': {'count': len(strict), 'max': strict[0] if strict else None, 'top': strict[:5]},
            'wallclock': {'count': len(wall), 'max': wall[0] if wall else None, 'top': wall[:5]},
        }
    return out


# ---------------------------------------------------------------------------
# 单日志 / 单会话分析
# ---------------------------------------------------------------------------

def analyze_session(rows, a, b, meta, log_name, session_index, windows, top_n, cuts_info):
    """聚合一个启动会话 [a,b)。rows 为 room_log.record 输出列表。"""
    rec_a, rec_b = a, b
    total = new_stat()
    by_graph = defaultdict(new_stat)
    by_graph_kind = defaultdict(lambda: defaultdict(new_stat))
    by_trigger = defaultdict(new_stat)
    by_second = {}          # sec -> {stat, byGraph, triggers, ticks}
    chains = defaultdict(new_stat)
    by_leaf = defaultdict(new_stat)
    by_leaf_form = defaultdict(new_stat)
    by_leaf_roots = defaultdict(set)
    by_node = defaultdict(new_stat)
    by_root = defaultdict(new_stat)
    by_api = defaultdict(new_stat)
    scenarios = {name: {'stat': new_stat(), 'byGraph': defaultdict(new_stat),
                        'byTrigger': defaultdict(new_stat), 'byKind': defaultdict(new_stat),
                        'chains': defaultdict(new_stat), 'secs': set(),
                        'tickRecords': 0, 'ackEvents': 0, 'resyncEvents': 0}
                 for name in SCENARIO_NAMES}
    # 场景×秒：每个场景只累计归属本场景的帧（同秒跨场景不重复计入别场景）
    scen_sec_frames = {name: Counter() for name in SCENARIO_NAMES}
    scen_sec_load = {name: Counter() for name in SCENARIO_NAMES}
    scen_sec_recorded = {name: Counter() for name in SCENARIO_NAMES}
    scen_sec_missing = {name: Counter() for name in SCENARIO_NAMES}
    records_by_graph = defaultdict(lambda: {'records': 0, 'withF21': 0, 'withoutF21': 0})
    records_total = with_f21 = without_f21 = 0
    zero_f6 = 0
    f21_records = 0

    tracker = ScenarioTracker()
    f22_events = []
    f22_marker_secs = defaultdict(Counter)
    tick_records = []              # (rec, sec, load, missing) for CLOCK timer tick
    ack_events = []                # (rec, sec) pair counted once per signal kind
    resync_events = []
    triggers_in_sec = defaultdict(Counter)
    shapes_in_sec = defaultdict(Counter)   # (sec, graph) -> Counter((frames, missing)) → [count, load]
    shape_load = defaultdict(lambda: [0, 0])  # (sec, graph, frames, missing) -> [count, load]
    rec_compact = []
    meta_check = {'directFrames': 0, 'unmappedDirectFrames': 0,
                  'loopStepFrames': 0, 'unmappedLoopRoots': 0, 'unmappedDirectChains': Counter()}
    snapshot = {
        'recordsWithSends': 0, 'full4Records': 0, 'incompleteRecords': 0,
        'recordsWithSendsNo60_63': 0,
        'ticksWithFrames': 0, 'ticksWithExtras': 0,
        'extrasByKind': Counter(), 'publicationRosters': Counter(),
        'perKindSends': defaultdict(new_stat), 'sendTotal': new_stat(),
        'full4Secs': set(), 'full4Recs': set(), 'incompleteExamples': [],
    }
    skipped = []

    for ri in range(a, b):
        sec, graph, blocks, msgs = rows[ri]
        gname = GRAPH_NAMES.get(graph, str(graph) if graph is not None else None)
        frames = []
        for blk in blocks:
            frames.extend(gia.frames_of(blk))
        n_frames = len(frames)
        load_sum = sum(ld for _, _, _, ld in frames if ld is not None)
        missing_n = sum(1 for _, _, _, ld in frames if ld is None)
        recorded_n = n_frames - missing_n
        trig = classify_trigger(graph, frames, meta=meta) if frames else None
        tkey = trigger_key(trig)
        label = tracker.observe(ri, sec, msgs)

        records_total += 1
        ginfo = records_by_graph.setdefault(gname, {'records': 0, 'withF21': 0, 'withoutF21': 0})
        ginfo['records'] += 1
        if n_frames:
            with_f21 += 1
            f21_records += 1
            ginfo['withF21'] += 1
        else:
            without_f21 += 1
            ginfo['withoutF21'] += 1

        rec_compact.append({'rec': ri, 'sec': sec, 'graph': gname, 'trigger': tkey,
                            'scenario': label, 'frames': n_frames, 'recorded': recorded_n,
                            'missing': missing_n, 'load': load_sum, 'hasFrames': n_frames > 0})

        # ---- f22 标记收集 ----
        for field, text in msgs:
            if field != 22:
                continue
            f22_events.append({'rec': ri, 'sec': sec, 'graph': gname, 'text': text})
            if sec is not None:
                marker = text.split(' ')[0] if text else ''
                f22_marker_secs[marker][sec] += 1
            if text == 'room-tick':
                continue
        tick_f22 = any(field == 22 and text == 'room-tick' for field, text in msgs)

        # ---- 触发 / 4 包 / 形状 ----
        sends = extract_sends(frames) if gname == 'CLOCK' else []
        if frames and graph is not None:
            scen = scenarios.get(label)
            if tkey and tkey.startswith('timer:tetris_room_tick') and gname == 'CLOCK':
                tick_records.append({'rec': ri, 'sec': sec, 'load': load_sum, 'missing': missing_n,
                                     'frames': n_frames})
            if tkey in ('signal:58', 'signal:59'):
                if gname == 'LOBBY':
                    if tkey == 'signal:58':
                        ack_events.append({'rec': ri, 'sec': sec})
                    else:
                        resync_events.append({'rec': ri, 'sec': sec})
            if sends:
                snapshot['recordsWithSends'] += 1
                if tkey == 'timer:tetris_room_tick':
                    snapshot['ticksWithFrames'] += 1
                by_version = defaultdict(lambda: defaultdict(dict))
                extra_kinds = set()
                for s in sends:
                    pkt = s['pkt']
                    kind, version = pkt[2], pkt[3]
                    bump(snapshot['perKindSends'][str(kind)], s['load'])
                    bump(snapshot['sendTotal'], s['load'])
                    if kind in (64, 65, 66):
                        extra_kinds.add(kind)
                        snapshot['extrasByKind'][str(kind)] += 1
                    elif kind in (60, 61, 62, 63):
                        by_version[version][s['entity']][kind] = pkt
                if extra_kinds:
                    snapshot['ticksWithExtras'] += 1
                full4 = False
                incomplete = 0
                for version, by_rec in by_version.items():
                    groups = set()
                    ok = True
                    for ent, parts in by_rec.items():
                        if set(parts) != {60, 61, 62, 63}:
                            ok = False
                            break
                        roster = room_log.roster(parts)
                        if roster is None:
                            ok = False
                            break
                        groups.add(roster)
                    if ok and len(groups) == 1:
                        full4 = True
                        snapshot['publicationRosters'][groups.pop()] += 1
                    else:
                        incomplete += 1
                        if len(snapshot['incompleteExamples']) < 5:
                            snapshot['incompleteExamples'].append(
                                {'rec': ri, 'sec': sec, 'version': version,
                                 'recipients': {str(e): sorted(p) for e, p in by_rec.items()}})
                if not by_version:
                    snapshot['recordsWithSendsNo60_63'] += 1
                elif full4 and incomplete == 0:
                    snapshot['full4Records'] += 1
                    snapshot['full4Recs'].add(ri)
                    if sec is not None:
                        snapshot['full4Secs'].add(sec)
                else:
                    snapshot['incompleteRecords'] += 1

        # ---- 逐帧聚合 ----
        for head, ins, outs, load in frames:
            chain = head_varints(head)
            root = chain[0] if chain else None
            leaf = chain[-1] if chain else None
            form = 'direct' if len(chain) == 1 else ('loopStep' if len(chain) > 1 else 'unknown')
            api, kind, _cid = node_info(meta, graph, root) if root is not None else (None, None, None)
            if meta and graph is not None:
                if form == 'direct':
                    meta_check['directFrames'] += 1
                    if root is None or kind is None:
                        meta_check['unmappedDirectFrames'] += 1
                        if len(meta_check['unmappedDirectChains']) < 20:
                            meta_check['unmappedDirectChains'][head] += 1
                else:
                    meta_check['loopStepFrames'] += 1
                    if root is None or root not in meta.get(graph, {}).get('nodes', {}):
                        meta_check['unmappedLoopRoots'] += 1
                    kind = 'LoopStep' if kind is None else kind
            if kind is None:
                kind = 'LoopStep' if form == 'loopStep' else ('DirectNode' if form == 'direct' else 'Unknown')
            frame_kind = 'LoopStep' if form == 'loopStep' else kind

            def add_frame_bucket(bucket):
                bump(bucket, load)

            add_frame_bucket(total)
            add_frame_bucket(by_graph[gname])
            add_frame_bucket(by_graph_kind[gname][frame_kind])
            if tkey is not None:
                add_frame_bucket(by_trigger[(gname, tkey)])
            if chain:
                add_frame_bucket(chains[(gname, chain)])
                add_frame_bucket(by_root[(gname, root)])
                add_frame_bucket(by_leaf[(gname, leaf)])
                add_frame_bucket(by_leaf_form[(gname, leaf, form)])
                by_leaf_roots[(gname, leaf)].add(root)
                if form == 'direct':
                    add_frame_bucket(by_node[(gname, root)])
            else:
                add_frame_bucket(chains[(gname, ('?',))])
            if api:
                add_frame_bucket(by_api[(gname, api)])
            sc = scenarios.get(label)
            if sc is not None:
                add_frame_bucket(sc['stat'])
                add_frame_bucket(sc['byGraph'][gname])
                if tkey is not None:
                    add_frame_bucket(sc['byTrigger'][tkey])
                add_frame_bucket(sc['byKind'][frame_kind])
                if chain:
                    add_frame_bucket(sc['chains'][(gname, chain)])
                if sec is not None:
                    scen_sec_frames[label][sec] += 1
                    if load is None:
                        scen_sec_missing[label][sec] += 1
                    else:
                        scen_sec_load[label][sec] += load
                        scen_sec_recorded[label][sec] += 1
            if sec is not None:
                st = by_second.setdefault(sec, {'stat': new_stat(), 'byGraph': defaultdict(new_stat),
                                                'triggers': Counter(), 'tickRecords': 0,
                                                'ackEvents': 0, 'resyncEvents': 0})
                bump(st['stat'], load)
                bump(st['byGraph'][gname], load)
            if load == 0:
                zero_f6 += 1

        # ---- 记录级：秒统计 / 场景秒 / 形状 ----
        if sec is not None and n_frames:
            st = by_second[sec]
            if ticks := (1 if (gname == 'CLOCK' and tkey == 'timer:tetris_room_tick') else 0):
                st['tickRecords'] += ticks
            if gname == 'LOBBY' and tkey == 'signal:58':
                st['ackEvents'] += 1
            if gname == 'LOBBY' and tkey == 'signal:59':
                st['resyncEvents'] += 1
            if tkey:
                st['triggers'][tkey] += 1
            if gname is not None:
                key = (sec, gname, n_frames, missing_n)
                shape_load[key][0] += 1
                shape_load[key][1] += load_sum
        if frames:
            sc = scenarios.get(label)
            if sc is not None and sec is not None:
                sc['secs'].add(sec)
            if sc is not None:
                if gname == 'CLOCK' and tkey == 'timer:tetris_room_tick':
                    sc['tickRecords'] += 1
                if gname == 'LOBBY' and tkey == 'signal:58':
                    sc['ackEvents'] += 1
                if gname == 'LOBBY' and tkey == 'signal:59':
                    sc['resyncEvents'] += 1

    # 每秒行：补齐 secMin..secMax，全部无记录或全缺 f6 时 load=None（绝不补 0）
    timed = [r['sec'] for r in rec_compact if r['sec'] is not None]
    sec_min, sec_max = (min(timed), max(timed)) if timed else (None, None)
    recs_by_sec = Counter(r['sec'] for r in rec_compact if r['sec'] is not None)
    untimed = {'frames': 0, 'recordedFrames': 0, 'missingFrames': 0, 'load': 0}
    for r in rec_compact:
        if r['sec'] is None and r['hasFrames']:
            untimed['frames'] += r['frames']
            untimed['recordedFrames'] += r['recorded']
            untimed['missingFrames'] += r['missing']
            untimed['load'] += r['load']
    if untimed['recordedFrames'] == 0:
        untimed['load'] = None
    by_second_rows = []
    if sec_min is not None:
        for sec in range(sec_min, sec_max + 1):
            st = by_second.get(sec)
            row = {'sec': sec, 'records': recs_by_sec.get(sec, 0)}
            if st is None:
                row.update({'frames': 0, 'recordedFrames': 0, 'missingFrames': 0, 'load': None,
                            'hasRecordedF6': False, 'byGraph': {}})
            else:
                s = st['stat']
                row.update({
                    'frames': s['calls'], 'recordedFrames': s['recorded'], 'missingFrames': s['missing'],
                    'load': s['load'] if s['recorded'] else None,
                    'hasRecordedF6': s['recorded'] > 0,
                    'byGraph': {g: {
                        'frames': b['calls'], 'recordedFrames': b['recorded'],
                        'missingFrames': b['missing'],
                        'load': b['load'] if b['recorded'] else None,
                        'mean': (b['load'] / b['recorded']) if b['recorded'] else None,
                    } for g, b in st['byGraph'].items()},
                    'tickRecords': st['tickRecords'], 'ackEvents': st['ackEvents'],
                    'resyncEvents': st['resyncEvents'],
                })
            by_second_rows.append(row)

    total_rec = total['recorded']
    total_load = total['load']
    # ---- 汇总输出 ----
    by_graph_out = {}
    for g in GRAPH_ORDER:
        if g in by_graph:
            d = finalize(by_graph[g], total_rec)
            d['share'] = pct(by_graph[g]['load'] / total_load) if total_load else 0.0
            by_graph_out[g] = d
    for g in by_graph:
        if g not in by_graph_out:
            d = finalize(by_graph[g], total_rec)
            d['share'] = pct(by_graph[g]['load'] / total_load) if total_load else 0.0
            by_graph_out[g] = d

    by_graph_kind_out = {}
    for g, kinds in by_graph_kind.items():
        gtotal = by_graph[g]['load'] if g in by_graph else 0
        by_graph_kind_out[g] = {}
        for k, b in sorted(kinds.items(), key=lambda kv: -kv[1]['load']):
            d = finalize(b, total_rec)
            d['share'] = pct(b['load'] / total_load) if total_load else 0.0
            d['shareWithinGraph'] = pct(b['load'] / gtotal) if gtotal else None
            by_graph_kind_out[g][k] = d

    def trigger_row(key, b):
        g, t = key
        d = finalize(b, total_rec)
        d['share'] = pct(b['load'] / total_load) if total_load else 0.0
        d['graph'] = g
        d['trigger'] = t
        return d

    by_trigger_out = sorted([trigger_row(kv[0], kv[1]) for kv in by_trigger.items()], key=lambda x: -(x['load'] or 0))

    def chain_row(key, b):
        g, chain = key
        root = chain[0] if chain else None
        leaf = chain[-1] if chain else None
        api, kind, _ = node_info(meta, next((gid for gid, n in GRAPH_NAMES.items() if n == g), None), root) if meta else (None, None, None)
        form = 'direct' if len(chain) == 1 else ('loopStep' if len(chain) > 1 else 'unknown')
        fk = 'LoopStep' if form == 'loopStep' else (kind or ('DirectNode' if form == 'direct' else 'Unknown'))
        d = finalize(b, total_rec)
        d.update({'graph': g, 'chain': list(chain), 'head': head_hex_of(chain), 'root': root, 'leaf': leaf,
                  'form': form, 'kind': fk, 'api': api})
        d['share'] = pct(b['load'] / total_load) if total_load else 0.0
        return d

    chains_out = sorted([chain_row(kv[0], kv[1]) for kv in chains.items()], key=lambda x: -(x['load'] or 0))

    root_rows = []
    for (g, root), b in by_root.items():
        api, kind, _ = node_info(meta, next((gid for gid, n in GRAPH_NAMES.items() if n == g), None), root) if meta else (None, None, None)
        d = finalize(b, total_rec)
        d.update({'graph': g, 'root': root, 'api': api, 'kind': kind or 'DirectNode',
                  'share': pct(b['load'] / total_load) if total_load else 0.0})
        root_rows.append(d)
    root_rows.sort(key=lambda x: -(x['load'] or 0))

    leaf_rows = []
    for (g, leaf), b in by_leaf.items():
        forms = {}
        for f in ('direct', 'loopStep', 'unknown'):
            fb = by_leaf_form.get((g, leaf, f))
            if fb:
                forms[f] = {'calls': fb['calls'], 'recorded': fb['recorded'],
                            'missing': fb['missing'], 'load': fb['load']}
        roots = sorted(by_leaf_roots[(g, leaf)])
        api = kind = None
        if set(forms) == {'direct'}:
            api, kind, _ = node_info(meta, next((gid for gid, n in GRAPH_NAMES.items() if n == g), None), leaf) if meta else (None, None, None)
            kind = kind or 'DirectNode'
        elif set(forms) == {'loopStep'}:
            kind = 'LoopStep'
        else:
            kind = 'mixed(direct+loopStep)'
        d = finalize(b, total_rec)
        d.update({'graph': g, 'leaf': leaf, 'roots': roots, 'forms': forms, 'api': api,
                  'kind': kind, 'share': pct(b['load'] / total_load) if total_load else 0.0})
        leaf_rows.append(d)
    leaf_rows.sort(key=lambda x: -(x['load'] or 0))

    node_rows = []
    for (g, node_id), b in by_node.items():
        api, kind, _ = node_info(meta, next((gid for gid, n in GRAPH_NAMES.items() if n == g), None), node_id) if meta else (None, None, None)
        d = finalize(b, total_rec)
        d.update({'graph': g, 'nodeId': node_id, 'api': api, 'kind': kind or 'DirectNode',
                  'share': pct(b['load'] / total_load) if total_load else 0.0})
        node_rows.append(d)
    node_rows.sort(key=lambda x: -(x['load'] or 0))

    api_rows = []
    for (g, api), b in by_api.items():
        d = finalize(b, total_rec)
        d.update({'graph': g, 'api': api, 'share': pct(b['load'] / total_load) if total_load else 0.0})
        api_rows.append(d)
    api_rows.sort(key=lambda x: -(x['load'] or 0))

    # 场景输出（perSecond 一律按 场景×秒 口径；同秒跨场景只算本场景帧，时刻守恒）
    sec_lookup = {r['sec']: r for r in by_second_rows}
    scenario_out = {}
    for name in SCENARIO_NAMES:
        sc = scenarios[name]
        if sc['stat']['calls'] == 0:
            continue
        d = finalize(sc['stat'], total_rec)
        f_by_sec = scen_sec_frames[name]
        sec_rows = []
        for s in sorted(f_by_sec):
            rec_n = scen_sec_recorded[name].get(s, 0)
            sec_rows.append({
                'sec': s, 'load': scen_sec_load[name].get(s, 0) if rec_n else None,
                'frames': f_by_sec[s], 'recordedFrames': rec_n,
                'missingFrames': scen_sec_missing[name].get(s, 0),
            })
        loads = [x['load'] for x in sec_rows if x['load'] is not None]
        timed_load_sum = sum(loads)
        untimed_load = (sc['stat']['load'] - timed_load_sum) if sc['stat']['recorded'] else None
        timed_frames = sum(x['frames'] for x in sec_rows)
        timed_missing = sum(x['missingFrames'] for x in sec_rows)
        max_row = max(sec_rows, key=lambda x: (x['load'] if x['load'] is not None else -1, -x['sec'])) if loads else None
        d.update({
            'share': pct(sc['stat']['load'] / total_load) if total_load else 0.0,
            'seconds': len(sec_rows),
            'recordedSeconds': len(loads),
            'untimedLoad': untimed_load,
            'untimedFrames': sc['stat']['calls'] - timed_frames,
            'untimedMissingFrames': sc['stat']['missing'] - timed_missing,
            'perSecond': {
                'activeSeconds': len(sec_rows),
                'recordedSeconds': len(loads),
                'unrecordedSeconds': len(sec_rows) - len(loads),
                'loadSum': timed_load_sum,
                'mean': (sum(loads) / len(loads)) if loads else None,
                'median': sorted(loads)[len(loads) // 2] if loads else None,
                'max': max_row['load'] if max_row else None,
                'maxSec': max_row['sec'] if max_row else None,
                'ge4000': sum(1 for x in loads if x >= 4000),
                'ge9000': sum(1 for x in loads if x >= 9000),
                'bySecond': sec_rows,
            },
            'tickRecords': sc['tickRecords'], 'ackEvents': sc['ackEvents'],
            'resyncEvents': sc['resyncEvents'],
            'byGraph': {g: {**finalize(b), 'share': pct(b['load'] / total_load) if total_load else 0.0}
                        for g, b in sc['byGraph'].items()},
            'byKind': {k: finalize(b) for k, b in sc['byKind'].items()},
            'byTrigger': sorted([{**{'trigger': t, **finalize(b)}} for t, b in sc['byTrigger'].items()],
                                key=lambda x: -(x['load'] or 0)),
            'topChains': sorted([chain_row(k, v) for k, v in sc['chains'].items()], key=lambda x: -(x['load'] or 0))[:max(top_n, 8)],
        })
        scenario_out[name] = d

    segments = []
    for t in tracker.transitions:
        if segments and segments[-1]['scenario'] == t['scenario']:
            segments[-1]['recEnd'] = t['rec']
            segments[-1]['secEnd'] = t['sec']
        else:
            if segments:
                segments[-1]['recEnd'] = t['rec'] - 1
            segments.append({'scenario': t['scenario'], 'recStart': t['rec'], 'recEnd': None,
                             'secStart': t['sec'], 'secEnd': None})
    if segments:
        segments[-1]['recEnd'] = rec_b - 1
    for seg in segments:
        seg_load = sum(r['load'] for r in rec_compact
                       if seg['recStart'] <= r['rec'] <= seg['recEnd'] and r['hasFrames'])
        seg_recs = [r for r in rec_compact if seg['recStart'] <= r['rec'] <= seg['recEnd']]
        seg_secs = [r['sec'] for r in seg_recs if r['sec'] is not None]
        seg['secStart'] = min(seg_secs) if seg_secs else None
        seg['secEnd'] = max(seg_secs) if seg_secs else None
        seg_frames = sum(r['frames'] for r in seg_recs)
        seg_missing = sum(r['missing'] for r in seg_recs)
        seg['load'] = seg_load
        seg['frames'] = seg_frames
        seg['missingFrames'] = seg_missing

    # 峰值
    peak_rows = sorted([r for r in by_second_rows if r.get('hasRecordedF6')],
                       key=lambda r: (-r['load'], r['sec']))
    peaks = {'total': None, 'byGraph': {}}
    if peak_rows:
        t = peak_rows[0]
        peaks['total'] = {'sec': t['sec'], 'load': t['load'], 'frames': t['frames'],
                          'recordedFrames': t['recordedFrames'], 'missingFrames': t['missingFrames'],
                          'tickRecords': t.get('tickRecords', 0), 'ackEvents': t.get('ackEvents', 0),
                          'resyncEvents': t.get('resyncEvents', 0)}
        for g in GRAPH_ORDER:
            cand = [(s, r['byGraph'][g]) for s, r in ((r['sec'], r) for r in by_second_rows)
                    if g in r.get('byGraph', {}) and r['byGraph'][g].get('load') is not None]
            if cand:
                sec, b = max(cand, key=lambda kv: (kv[1]['load'], -kv[0]))
                peaks['byGraph'][g] = {'sec': sec, 'load': b['load'], 'frames': b['frames'],
                                       'recordedFrames': b['recordedFrames'],
                                       'missingFrames': b['missingFrames'],
                                       'mean': b['mean']}

    # 3/5/10s 窗
    win_out = window_stats(by_second_rows, windows)

    # 稳态：首 30 秒之后（bootSec+30 .. secMax）的时间窗；明确区分有帧秒与空秒
    steady = None
    boot_sec = tracker.boot_sec
    if boot_sec is not None and sec_max is not None and boot_sec + 30 <= sec_max:
        st_start = boot_sec + 30
        win = [r for r in by_second_rows if r['sec'] is not None and st_start <= r['sec'] <= sec_max]
        observed = [r for r in win if r.get('hasRecordedF6')]
        vals = [r['load'] for r in observed]
        tick_in = [t for t in tick_records if t['sec'] is not None and st_start <= t['sec'] <= sec_max]
        ack_in = [e for e in ack_events if e['sec'] is not None and st_start <= e['sec'] <= sec_max]
        res_in = [e for e in resync_events if e['sec'] is not None and st_start <= e['sec'] <= sec_max]
        tick_load = sum(t['load'] for t in tick_in)
        tick_by_sec = Counter(t['sec'] for t in tick_in)
        burst_secs = sorted(s for s, n in tick_by_sec.items() if n > 1)
        max_row = max(observed, key=lambda r: (r['load'], -r['sec'])) if observed else None
        steady = {
            'startSec': st_start, 'endSec': sec_max,
            'elapsedSeconds': len(win), 'observedSeconds': len(observed),
            'secondsWithoutRecordedF6': len(win) - len(observed),
            'load': sum(vals) if vals else None,
            'meanPerObservedSecond': (sum(vals) / len(vals)) if vals else None,
            'meanPerElapsedSecondLowerBound': (sum(vals) / len(win)) if win and vals else None,
            'medianPerObservedSecond': sorted(vals)[len(vals) // 2] if vals else None,
            'max': ({'sec': max_row['sec'], 'load': max_row['load']} if max_row else None),
            'ge4000': sum(1 for v in vals if v >= 4000),
            'ge9000': sum(1 for v in vals if v >= 9000),
            'tickRecords': len(tick_in),
            'ticksPerMinute': round(len(tick_in) * 60.0 / len(win), 2) if win else None,
            'tickBurstSeconds': len(burst_secs), 'maxTicksInOneSecond': max(tick_by_sec.values()) if tick_by_sec else 0,
            'tickLoad': tick_load,
            'tickMeanRecordedLoad': (tick_load / len(tick_in)) if tick_in else None,
            'ackEvents': len(ack_in), 'resyncEvents': len(res_in),
            'note': '稳态=首30秒之后到本启动最后f3秒；有帧秒才计 load；meanPerElapsed 把无记录/全缺秒作 0 摊薄，仅下界参考，不表示已观测为 0。',
        }

    # 重复瞬间
    tick_by_sec = Counter(r['sec'] for r in tick_records if r['sec'] is not None)
    bursts = []
    for sec, n in sorted(tick_by_sec.items()):
        if n > 1:
            r = sec_lookup.get(sec, {})
            bursts.append({'sec': sec, 'ticks': n, 'load': r.get('load'),
                           'ackEvents': r.get('ackEvents', 0), 'resyncEvents': r.get('resyncEvents', 0),
                           'frames': r.get('frames', 0)})
    bursts.sort(key=lambda x: (-x['ticks'], -(x['load'] or 0), x['sec']))
    burst_sec_set = set(tick_by_sec)
    f22_tick_by_sec = Counter(e['sec'] for e in f22_events if e['text'] == 'room-tick' and e['sec'] is not None)
    f22_bursts = [{'sec': s, 'ticks': n} for s, n in sorted(f22_tick_by_sec.items()) if n > 1]
    f22_repeats = {}
    for marker, counts in f22_marker_secs.items():
        multi = [(s, n) for s, n in sorted(counts.items()) if n > 1]
        if multi:
            f22_repeats[marker] = {'secondsWithMultiple': len(multi),
                                   'maxPerSec': max(n for _, n in multi),
                                   'occurrences': sum(n for _, n in multi),
                                   'seconds': [s for s, _ in multi]}
    shape_groups = []
    for (sec, g, nf, nm), (cnt, ld) in shape_load.items():
        if cnt > 1:
            shape_groups.append({'sec': sec, 'graph': g, 'frames': nf, 'missingFrames': nm,
                                 'repeat': cnt, 'load': ld})
    shape_groups.sort(key=lambda x: (-x['repeat'], -(x['load'] or 0), x['sec'], x['graph']))
    repeated = {
        'tickBurstSeconds': bursts,
        'tickBurstSummary': {
            'secondsWithMultipleTicks': len(bursts),
            'maxTicksInOneSecond': max((x['ticks'] for x in bursts), default=1 if tick_by_sec else 0),
            'ticksInBurstSeconds': sum(x['ticks'] for x in bursts),
            'totalTicks': len(tick_records),
            'f22RoomTicks': sum(f22_tick_by_sec.values()),
            'f22TickMismatchSeconds': sorted(set(tick_by_sec) ^ set(f22_tick_by_sec)),
        },
        'f22SameSecondRepeats': f22_repeats,
        'sameShapeRepeats': shape_groups[:max(20, top_n)],
        'sameShapeRepeatCount': len(shape_groups),
        'full4BurstSeconds': [{'sec': s, 'ticks': tick_by_sec.get(s, 0),
                               'load': sec_lookup.get(s, {}).get('load')}
                              for s in sorted(snapshot['full4Secs']) if tick_by_sec.get(s, 0) > 1],
    }

    # 4 包场景
    full4_secs = sorted(snapshot['full4Secs'])
    full4_sec_load = sum(sec_lookup[s]['load'] for s in full4_secs
                         if s in sec_lookup and sec_lookup[s].get('hasRecordedF6'))
    full4_rec_load = 0
    full4_rec_frames = 0
    full4_rec_missing = 0
    for r in rec_compact:
        if r['rec'] in snapshot['full4Recs']:
            full4_rec_load += r['load']
            full4_rec_frames += r['frames']
            full4_rec_missing += r['missing']
    clock_tick_load = sum(b['load'] for (g, t), b in by_trigger.items()
                          if g == 'CLOCK' and t == 'timer:tetris_room_tick')
    send_total = snapshot['sendTotal']
    send_kind_out = {}
    for k, v in sorted(snapshot['perKindSends'].items()):
        d = finalize(v)
        d['shareWithinSendFrames'] = pct(v['load'] / send_total['load']) if send_total['load'] else None
        d['shareOfTotalLoad'] = pct(v['load'] / total_load) if total_load else None
        send_kind_out[k] = d
    snap_out = {
        'recordsWithSends': snapshot['recordsWithSends'],
        'recordsWithSendsNo60_63': snapshot['recordsWithSendsNo60_63'],
        'ticksWithFrames': snapshot['ticksWithFrames'],
        'full4Records': snapshot['full4Records'],
        'incompleteOrDisagreeRecords': snapshot['incompleteRecords'],
        'ticksWithExtras': snapshot['ticksWithExtras'],
        'extrasByKind': dict(sorted(snapshot['extrasByKind'].items())),
        'publicationRosters': dict(sorted(snapshot['publicationRosters'].items(), key=lambda kv: -kv[1])),
        'publications': sum(snapshot['publicationRosters'].values()),
        'incompleteExamples': snapshot['incompleteExamples'],
        'sendFramesByKind': send_kind_out,
        'sendFramesTotal': {**finalize(send_total),
                            'shareOfTotalLoad': pct(send_total['load'] / total_load) if total_load else None,
                            'shareOfClockTickLoad': pct(send_total['load'] / clock_tick_load) if clock_tick_load else None},
        'full4': {
            'secondsContainingFull4': len(full4_secs),
            'full4SecondLoad': full4_sec_load if full4_secs else None,
            'full4SecondShareOfTotalLoad': pct(full4_sec_load / total_load) if total_load and full4_secs else None,
            'full4TickRecordLoad': full4_rec_load,
            'full4TickRecordFrames': full4_rec_frames,
            'full4TickRecordMissingFrames': full4_rec_missing,
            'full4TickRecordShareOfTotalLoad': pct(full4_rec_load / total_load) if total_load else None,
            'full4TickRecordShareOfClockTickLoad': pct(full4_rec_load / clock_tick_load) if clock_tick_load else None,
        },
    }

    # 缺详情
    missing_chains = sorted(
        [{'graph': g, 'chain': list(chain), 'head': head_hex_of(chain),
          'calls': b['calls'], 'recorded': b['recorded'], 'missing': b['missing'], 'load': b['load']}
         for (g, chain), b in chains.items() if b['missing']],
        key=lambda x: (-x['missing'], x['graph']))
    rec_only_secs = [r['sec'] for r in by_second_rows if r['records'] > 0 and r['frames'] == 0]
    empty_secs = [r['sec'] for r in by_second_rows if r['records'] == 0]
    missing_detail = {
        'f21Records': f21_records,
        'recordsWithFrames': with_f21,
        'recordsWithoutFrames': without_f21,
        'untimedFrames': untimed['frames'],
        'untimedRecordedFrames': untimed['recordedFrames'],
        'untimedMissingFrames': untimed['missingFrames'],
        'untimedLoad': untimed['load'],
        'recordsWithoutFramesByGraph': dict(sorted(records_by_graph.items(), key=lambda kv: str(kv[0]))),
        'frames': total['calls'], 'recordedFrames': total['recorded'],
        'missingFrames': total['missing'], 'zeroF6Frames': zero_f6,
        'missingShare': pct(total['missing'] / total['calls']) if total['calls'] else None,
        'byGraph': {g: {'frames': b['calls'], 'recordedFrames': b['recorded'],
                        'missingFrames': b['missing'],
                        'missingShare': pct(b['missing'] / b['calls']) if b['calls'] else None}
                    for g, b in by_graph.items()},
        'topMissingChains': missing_chains[:max(top_n, 10)],
        'secondsWithRecordsButNoFrames': rec_only_secs,
        'secondsWithoutRecords': empty_secs,
    }

    # 版本指纹
    fingerprints = []
    for ri in range(rec_a, rec_b):
        for field, text in rows[ri][3]:
            if field != 23:
                continue
            m = VERSION_RE.search(text)
            if m:
                fingerprints.append({'rec': ri, 'sec': rows[ri][0], 'build': m.group(1),
                                     'fp': m.group(2), 'line': text})
    fp_builds = sorted({f['build'] for f in fingerprints})
    fp_fps = sorted({f['fp'] for f in fingerprints})
    fingerprint = {
        'present': bool(fingerprints),
        'builds': fp_builds, 'fps': fp_fps,
        'consistent': len(fp_builds) == 1 and len(fp_fps) == 1,
        'primary': ({'build': fp_builds[0], 'fp': fp_fps[0]} if len(fp_builds) == 1 and len(fp_fps) == 1 else None),
        'samples': fingerprints[:8],
    }

    # 首 30 秒（f22 + f21 计时器交叉核对）
    first30 = first30s_analysis(f22_events, tick_records, tracker, rec_a, rec_b, rows)

    # 多局/片段
    games = build_game_segments(tracker.victory_recs, rec_compact, rec_a, rec_b)
    open_ended = bool(games) and not games[-1].get('endedByVictory', False)
    # 末尾是否处于未结束对局（仅证据型提示）
    notes = []
    if not f21_records:
        notes.append('本启动无任何 f21 帧详情：f6 不可测（不是 0）；只能用 f22/f23 时间线。')
    if total['missing']:
        notes.append(f"f6 缺 {total['missing']}/{total['calls']} 帧（{pct(total['missing']/total['calls']):.1f}%）：总和/峰值是已记录帧口径的下界（未补 0）；mean 仅是有 f6 记录帧的条件均值，不是下界，可能受缺失样本偏差影响。")
    if not fingerprint['present']:
        notes.append('无 build/fp 指纹（无 f23 或未打印 build）：版本未确认。')
    if not fingerprint['consistent'] and fingerprints:
        notes.append(f"构建指纹不一致：builds={fp_builds} fps={fp_fps}")
    if tracker.victory_count > 1:
        notes.append(f"本启动含多局：结算标记（tetris-grace-victory/settle-victory）×{tracker.victory_count}（见 games）。")
    if open_ended and f21_records:
        notes.append('末尾一段没有结算标记收尾：可能未结算、被截断或结算未打印。')
    if len(bursts) and bursts[0]['ticks'] > 1:
        heavy_rows = [r for r in by_second_rows if r.get('hasRecordedF6') and r['load'] >= 4000]
        burst_secs = {b['sec'] for b in bursts}
        heavy_burst = sum(1 for r in heavy_rows if r['sec'] in burst_secs)
        notes.append(f"同 f3 秒多 tick：{len(bursts)} 秒（最多 {bursts[0]['ticks']} 条/秒）；"
                     f"重秒（≥4000）{len(heavy_rows)} 个中 {heavy_burst} 个位于同秒多 tick 秒（同秒共现，不代表因果）。")
    if snapshot['incompleteRecords']:
        notes.append(f"4 包不完整/不一致记录 {snapshot['incompleteRecords']} 条（见 snapshot4）。")

    return {
        'index': session_index,
        'log': log_name,
        'records': {'start': rec_a, 'end': rec_b - 1, 'count': rec_b - rec_a},
        'cuts': cuts_info,
        'timedSeconds': {'min': sec_min, 'max': sec_max,
                         'withFrames': sum(1 for r in by_second_rows if r['frames'] > 0)},
        'fingerprint': fingerprint,
        'recordsByGraph': dict(sorted(records_by_graph.items(), key=lambda kv: str(kv[0]))),
        'totals': {
            'load': total_load if total_rec else None,
            'recordedFrames': total_rec, 'missingFrames': total['missing'],
            'frames': total['calls'], 'zeroF6Frames': zero_f6,
            'missingShare': pct(total['missing'] / total['calls']) if total['calls'] else None,
            'hasF6': total_rec > 0,
            'untimed': untimed,
        },
        'byGraph': by_graph_out,
        'byGraphKind': by_graph_kind_out,
        'byTrigger': by_trigger_out,
        'bySecond': by_second_rows,
        'peaks': peaks,
        'windows': win_out,
        'steady': steady,
        'chains': chains_out,
        'byRoot': root_rows,
        'byLeaf': leaf_rows,
        'byNode': node_rows,
        'byApi': api_rows,
        'snapshot4': snap_out,
        'scenarios': {'byScenario': scenario_out, 'segments': segments},
        'repeatedMoments': repeated,
        'first30s': first30,
        'missingDetail': missing_detail,
        'metaCheck': {
            'metaLoaded': bool(meta),
            'directFrames': meta_check['directFrames'],
            'unmappedDirectFrames': meta_check['unmappedDirectFrames'],
            'loopStepFrames': meta_check['loopStepFrames'],
            'unmappedLoopRoots': meta_check['unmappedLoopRoots'],
            'unmappedDirectHeads': dict(meta_check['unmappedDirectChains']),
        },
        'timeline': {
            'f22Events': f22_events,
            'keyEvents': tracker.events,
            'victoryRecords': tracker.victory_recs,
            'transitions': tracker.transitions,
        },
        'games': games,
        'openEnded': open_ended,
        'notes': notes,
    }


def head_hex_of(chain):
    """varint tuple → hex，用于回显日志原始 head。"""
    out = bytearray()
    for v in chain:
        while True:
            b = v & 0x7f
            v >>= 7
            if v:
                out.append(b | 0x80)
            else:
                out.append(b)
                break
    return out.hex()


def first30s_analysis(f22_events, tick_records, tracker, a, b, rows):
    """f22 首 30 秒：boot 前后 tick、同秒簇、阶段迁移标记；f21 计时器交叉核对。"""
    boot_rec = tracker.evidence.get('boot_room_boot', {}).get('rec')
    boot_sec = tracker.evidence.get('boot_room_boot', {}).get('sec')
    tetris_boot = tracker.evidence.get('boot_tetris_boot', {})
    if boot_rec is None:
        boot_rec = tetris_boot.get('rec')
        boot_sec = tetris_boot.get('sec')
    f22_ticks = [e for e in f22_events if e['text'] == 'room-tick']
    pre_f22_ticks = [e for e in f22_ticks if boot_rec is not None and e['rec'] < boot_rec]
    pre_markers = [e for e in f22_events if boot_rec is not None and e['rec'] < boot_rec
                   and e['text'] not in ('room-tick',)]
    pre_phase = [e for e in pre_markers if e['text'].split(' ')[0] in PHASE_MARKERS]
    clock_ticks = [t for t in tick_records]
    pre_clock_ticks = [t for t in clock_ticks if boot_rec is not None and t['rec'] < boot_rec]
    out = {
        'boot': {'roomBootRec': tracker.evidence.get('boot_room_boot', {}).get('rec'),
                 'roomBootSec': tracker.evidence.get('boot_room_boot', {}).get('sec'),
                 'tetrisBootRec': tetris_boot.get('rec'), 'tetrisBootSec': tetris_boot.get('sec'),
                 'bootRecUsed': boot_rec, 'bootSecUsed': boot_sec},
        'preBoot': {
            'f22RoomTicks': len(pre_f22_ticks), 'f21ClockTicks': len(pre_clock_ticks),
            'phaseMarkers': [{'rec': e['rec'], 'sec': e['sec'], 'text': e['text']} for e in pre_phase],
            'markers': [{'rec': e['rec'], 'sec': e['sec'], 'text': e['text']} for e in pre_markers],
            'ok': len(pre_f22_ticks) == 0 and len(pre_clock_ticks) == 0 and not pre_phase,
        },
    }
    if boot_sec is None:
        out['window'] = None
        out['f22VsF21'] = None
        return out
    start, end = boot_sec, boot_sec + 29
    ticks = [e for e in f22_ticks if e['sec'] is not None and start <= e['sec'] <= end]
    by_sec = Counter(e['sec'] for e in ticks)
    bursts = [{'sec': s, 'ticks': n} for s, n in sorted(by_sec.items()) if n > 1]
    missing_secs = [s for s in range(start, end + 1) if s not in by_sec]
    phase = [{'rec': e['rec'], 'sec': e['sec'], 'text': e['text']} for e in f22_events
             if e['rec'] >= (boot_rec or 0) and e['sec'] is not None and start <= e['sec'] <= end
             and e['text'] != 'room-tick']
    clock_in = [t for t in clock_ticks if t['sec'] is not None and start <= t['sec'] <= end]
    first_tick = min(ticks, key=lambda e: e['rec']) if ticks else None
    out['window'] = {
        'startSec': start, 'endSec': end,
        'f22RoomTicks': len(ticks), 'f22TickSeconds': sorted(by_sec),
        'f22TickCountsBySec': {str(s): n for s, n in sorted(by_sec.items())},
        'f22TickRatePerSec': round(len(ticks) / 30.0, 3),
        'secondsWithoutTick': missing_secs,
        'sameSecondTickBursts': bursts,
        'firstTick': ({'rec': first_tick['rec'], 'sec': first_tick['sec'],
                       'deltaRecFromBoot': first_tick['rec'] - boot_rec}
                      if first_tick and boot_rec is not None else None),
        'f22Markers': phase,
        'phaseMarkers': [x for x in phase if x['text'].split(' ')[0] in PHASE_MARKERS],
        'f21ClockTicks': len(clock_in),
        'f21ClockTicksBySec': dict(sorted(Counter(str(t['sec']) for t in clock_in).items())),
        'sameSecondBurstCheck': '同秒簇需另查：f22 与 f21 计时器秒级一致性已列于 f22VsF21',
    }
    f21_secs = sorted({t['sec'] for t in clock_in})
    out['f22VsF21'] = {
        'f22TicksInWindow': len(ticks), 'f21ClockTicksInWindow': len(clock_in),
        'sameCount': len(ticks) == len(clock_in),
        'f22Secs': sorted(by_sec), 'f21Secs': f21_secs,
        'sameSecondSet': sorted(by_sec) == f21_secs,
        'mismatchSeconds': sorted(set(by_sec) ^ set(f21_secs)),
        'note': 'f22 room-tick 打印记录与 f21 CLK tick 明细记录可能跨整数秒桶；以 f21 明细定位逐帧负载，f22 仅作首30秒时间线。',
    }
    return out


def build_game_segments(victory_recs, rec_compact, a, b):
    """以 f22 结算标记（tetris-grace-victory / settle-victory）为边界拆局；末尾无结算的段标 open。"""
    recs = sorted(set(victory_recs))
    by_rec = {r['rec']: r for r in rec_compact}
    games = []
    start = a
    for idx, v in enumerate(recs + [b - 1]):
        end = v if idx < len(recs) else b - 1
        seg = [r for r in rec_compact if start <= r['rec'] <= end]
        secs = [r['sec'] for r in seg if r['sec'] is not None]
        games.append({
            'index': len(games) + 1,
            'recStart': start, 'recEnd': end,
            'secStart': min(secs) if secs else None, 'secEnd': max(secs) if secs else None,
            'endedByVictory': idx < len(recs),
            'load': sum(r['load'] for r in seg if r['hasFrames']),
            'frames': sum(r['frames'] for r in seg),
            'missingFrames': sum(r['missing'] for r in seg),
        })
        start = end + 1
        if start > b - 1:
            break
    return games


def split_sessions(name, rows, manual_cuts=None):
    """报告和事件导出必须使用同一分界，尤其是同秒内的手动切局。"""
    cuts, moves = (list(manual_cuts), []) if manual_cuts else session_cuts([r[0] for r in rows])
    if cuts != sorted(set(cuts)) or any(c <= 0 or c >= len(rows) for c in cuts):
        raise ValueError(f'{name}: invalid session cuts {cuts} for {len(rows)} records')
    return cuts, moves


def analyze_log(name, raw_recs, meta=None, manifest_info=None, windows=(3, 5, 10), top_n=12, manual_cuts=None):
    rows = [room_log.record(raw) for raw in raw_recs]
    secs = [r[0] for r in rows]
    cuts, moves = split_sessions(name, rows, manual_cuts)
    cuts_mode = 'manual' if manual_cuts else 'auto f3 reset (untimed moved to next session)'
    edges = [0] + cuts + [len(rows)]
    sessions = []
    for si, (a, b) in enumerate(zip(edges, edges[1:])):
        sessions.append(analyze_session(rows, a, b, meta, name, si, windows, top_n,
                                        {'mode': cuts_mode, 'values': cuts, 'moves': moves}))
    builds = Counter()
    fps = Counter()
    for s in sessions:
        builds.update(s['fingerprint']['builds'])
        fps.update(s['fingerprint']['fps'])
    details = {
        'hasFrames': any(s['totals']['frames'] for s in sessions),
        'f21Records': sum(s['missingDetail']['f21Records'] for s in sessions),
        'frames': sum(s['totals']['frames'] for s in sessions),
        'recordedFrames': sum(s['totals']['recordedFrames'] for s in sessions),
        'missingFrames': sum(s['totals']['missingFrames'] for s in sessions),
        'f22Messages': sum(1 for r in rows for f, _ in r[3] if f == 22),
        'f23Messages': sum(1 for r in rows for f, _ in r[3] if f == 23),
        'untimedRecords': sum(1 for s in secs if s is None),
    }
    return {
        'name': name,
        'manifest': manifest_info,
        'records': len(rows),
        'sessionsCount': len(sessions),
        'cuts': cuts,
        'details': details,
        'fingerprint': {
            'builds': sorted(builds), 'fps': sorted(fps),
            'consistent': len(builds) == 1 and len(fps) == 1,
            'present': bool(builds),
        },
        'sessions': sessions,
    }


def summarize(report):
    """跨 session 汇总（仅统计有 f6 的会话；无帧日志单列）。"""
    tot = new_stat()
    by_graph = defaultdict(new_stat)
    by_trigger = defaultdict(new_stat)
    by_kind = defaultdict(new_stat)
    by_scenario = defaultdict(new_stat)
    per_session = []
    untimed = {'frames': 0, 'recordedFrames': 0, 'missingFrames': 0, 'load': 0}
    for log in report['logs']:
        for s in log['sessions']:
            t = s['totals']
            if t['frames'] == 0:
                per_session.append({'log': log['name'], 'session': s['index'],
                                    'frames': 0, 'recordedFrames': 0, 'missingFrames': 0,
                                    'load': None, 'hasF6': False,
                                    'peak': None, 'fingerprint': s['fingerprint']['primary']})
                continue
            tot['calls'] += t['frames']
            tot['recorded'] += t['recordedFrames']
            tot['missing'] += t['missingFrames']
            tot['load'] += t['load'] or 0
            u = t.get('untimed') or {}
            untimed['frames'] += u.get('frames', 0)
            untimed['recordedFrames'] += u.get('recordedFrames', 0)
            untimed['missingFrames'] += u.get('missingFrames', 0)
            untimed['load'] += u.get('load') or 0
            for g, v in s['byGraph'].items():
                by_graph[g]['calls'] += v['frames']
                by_graph[g]['recorded'] += v['recordedFrames']
                by_graph[g]['missing'] += v['missingFrames']
                by_graph[g]['load'] += v['load'] or 0
            for tr in s['byTrigger']:
                b = by_trigger[(tr['graph'], tr['trigger'])]
                b['calls'] += tr['frames']
                b['recorded'] += tr['recordedFrames']
                b['missing'] += tr['missingFrames']
                b['load'] += tr['load'] or 0
            for g, kinds in s['byGraphKind'].items():
                for k, v in kinds.items():
                    b = by_kind[(g, k)]
                    b['calls'] += v['frames']
                    b['recorded'] += v['recordedFrames']
                    b['missing'] += v['missingFrames']
                    b['load'] += v['load'] or 0
            for name, v in s['scenarios']['byScenario'].items():
                b = by_scenario[name]
                b['calls'] += v['frames']
                b['recorded'] += v['recordedFrames']
                b['missing'] += v['missingFrames']
                b['load'] += v['load'] or 0
            ps = {'log': log['name'], 'session': s['index'], 'load': t['load'],
                  'frames': t['frames'], 'recordedFrames': t['recordedFrames'],
                  'missingFrames': t['missingFrames'], 'missingShare': t['missingShare'],
                  'peak': s['peaks']['total'], 'fingerprint': s['fingerprint']['primary'],
                  'hasF6': bool(t.get('hasF6'))}
            per_session.append(ps)
    total_load = tot['load']
    graph_out = {}
    for g in GRAPH_ORDER + [x for x in by_graph if x not in GRAPH_ORDER]:
        if g in by_graph:
            d = finalize(by_graph[g])
            d['share'] = pct(by_graph[g]['load'] / total_load) if total_load else 0.0
            graph_out[g] = d
    trigger_out = []
    for (g, t), b in by_trigger.items():
        d = finalize(b)
        d.update({'graph': g, 'trigger': t, 'share': pct(b['load'] / total_load) if total_load else 0.0})
        trigger_out.append(d)
    trigger_out.sort(key=lambda x: -(x['load'] or 0))
    kind_out = {}
    for (g, k), b in by_kind.items():
        kind_out.setdefault(g, {})[k] = {**finalize(b), 'share': pct(b['load'] / total_load) if total_load else 0.0}
    scen_out = {}
    for name, b in by_scenario.items():
        scen_out[name] = {**finalize(b), 'share': pct(b['load'] / total_load) if total_load else 0.0}
    return {
        'sessionsWithF6': sum(1 for x in per_session if x['hasF6']),
        'sessionsWithoutF6': sum(1 for x in per_session if not x['hasF6']),
        'totals': {'load': total_load if tot['recorded'] else None,
                   'recordedFrames': tot['recorded'], 'missingFrames': tot['missing'],
                   'frames': tot['calls'],
                   'missingShare': pct(tot['missing'] / tot['calls']) if tot['calls'] else None,
                   'untimedFrames': untimed['frames'], 'untimedMissingFrames': untimed['missingFrames'],
                   'untimedLoad': untimed['load'] if untimed['recordedFrames'] else None},
        'byGraph': graph_out,
        'byGraphKind': kind_out,
        'byTrigger': trigger_out,
        'byScenario': scen_out,
        'perSession': per_session,
        'peaksBySession': sorted([x for x in per_session if x.get('peak')],
                                 key=lambda x: -x['peak']['load']),
    }


# ---------------------------------------------------------------------------
# Markdown 报告（全量数据看 report.json；这里给人读摘要）
# ---------------------------------------------------------------------------

def _n(x):
    if x is None:
        return '—'
    if isinstance(x, float):
        return f'{x:,.1f}' if abs(x) >= 10 else f'{x:.2f}'
    return f'{x:,}'


def _p(x):
    return '—' if x is None else f'{x:.1f}%'


def _ctxs(report):
    """合并所有有帧会话的节点/触发表（MD 用）。"""
    sessions = [s for l in report['logs'] for s in l['sessions'] if s['totals']['frames']]
    chains = {}
    roots = {}
    nodes = {}
    leaves = {}
    triggers = {}
    kinds = {}
    for s in sessions:
        for c in s['chains']:
            k = (c['graph'], tuple(c['chain']))
            row = chains.setdefault(k, {'graph': c['graph'], 'chain': c['chain'], 'root': c['root'],
                                        'leaf': c['leaf'], 'form': c['form'], 'kind': c['kind'],
                                        'api': c['api'], 'calls': 0, 'recordedFrames': 0,
                                        'missingFrames': 0, 'load': 0})
            for f in ('calls', 'recordedFrames', 'missingFrames'):
                row[f] += c[f]
            row['load'] += c['load'] or 0
        for r in s['byRoot']:
            k = (r['graph'], r['root'])
            row = roots.setdefault(k, {'graph': r['graph'], 'root': r['root'], 'api': r['api'],
                                       'kind': r['kind'], 'calls': 0, 'recordedFrames': 0,
                                       'missingFrames': 0, 'load': 0})
            for f in ('calls', 'recordedFrames', 'missingFrames'):
                row[f] += r[f]
            row['load'] += r['load'] or 0
        for r in s['byNode']:
            k = (r['graph'], r['nodeId'])
            row = nodes.setdefault(k, {'graph': r['graph'], 'nodeId': r['nodeId'], 'api': r['api'],
                                       'kind': r['kind'], 'calls': 0, 'recordedFrames': 0,
                                       'missingFrames': 0, 'load': 0})
            for f in ('calls', 'recordedFrames', 'missingFrames'):
                row[f] += r[f]
            row['load'] += r['load'] or 0
        node_map = {(r['graph'], r['nodeId']): (r['api'], r['kind']) for r in s['byNode']}
        for r in s['byLeaf']:
            for form, fb in r.get('forms', {}).items():
                k = (r['graph'], r['leaf'], form)
                api, nkind = (node_map.get((r['graph'], r['leaf']), (None, None))
                              if form == 'direct' else (None, 'LoopStep'))
                row = leaves.setdefault(k, {'graph': r['graph'], 'leaf': r['leaf'], 'form': form,
                                            'api': api, 'kind': nkind or ('LoopStep' if form == 'loopStep' else 'DirectNode'),
                                            'roots': set(), 'calls': 0, 'recordedFrames': 0,
                                            'missingFrames': 0, 'load': 0})
                row['roots'].update(r.get('roots', []))
                for f in ('calls', 'recorded', 'missing', 'load'):
                    key = {'calls': 'calls', 'recorded': 'recordedFrames', 'missing': 'missingFrames',
                           'load': 'load'}[f]
                    row[key] += fb[f]
        for r in s['byTrigger']:
            k = (r['graph'], r['trigger'])
            row = triggers.setdefault(k, {'graph': r['graph'], 'trigger': r['trigger'], 'calls': 0,
                                          'recordedFrames': 0, 'missingFrames': 0, 'load': 0})
            for f in ('calls', 'recordedFrames', 'missingFrames'):
                row[f] += r[f]
            row['load'] += r['load'] or 0
        for g, kk in s['byGraphKind'].items():
            for kind, r in kk.items():
                row = kinds.setdefault((g, kind), {'calls': 0, 'recordedFrames': 0,
                                                   'missingFrames': 0, 'load': 0})
                for f in ('calls', 'recordedFrames', 'missingFrames'):
                    row[f] += r[f]
                row['load'] += r['load'] or 0
    return sessions, chains, roots, nodes, leaves, triggers, kinds


def _row_metrics(row, total_load, total_frames):
    rec = row['recordedFrames']
    calls = row['calls']
    return {
        'mean': (row['load'] / rec) if rec else None,
        'share': pct(row['load'] / total_load) if total_load else 0.0,
        'missingShare': pct(row['missingFrames'] / calls) if calls else None,
        'load': row['load'] if rec else None,
    }


def _render_tag(log_name):
    return short_log_label(log_name)


def _sum_events(session, key):
    return sum(v.get(key, 0) for v in session['scenarios']['byScenario'].values())


def _evt_text(rec, sec):
    return '无' if rec is None else f'r{rec}/s{sec}'


def _bursts_text(bursts):
    return '、'.join(f"s{b['sec']}×{b['ticks']}" for b in bursts) if bursts else '无'


def render_markdown(report, top_n=12):
    """从 report 动态渲染 Markdown；不写死版本、日志名、会话数、峰值列表或历史归因结论。"""
    L = []
    add = L.append
    files = report['inputs']['files']
    ver = report['inputs']['verification']
    summary = report['summary']
    logs = report['logs']
    f6_sessions = [(log, s) for log in logs for s in log['sessions'] if s['totals']['hasF6']]
    all_sessions = [(log, s) for log in logs for s in log['sessions']]
    no_frame_logs = [log for log in logs if not log['details']['hasFrames']]
    no_fp_sessions = [(log, s) for log, s in all_sessions if not s['fingerprint']['present']]
    builds_all = sorted({b for l in logs for s in l['sessions'] for b in s['fingerprint']['builds']})
    fps_all = sorted({f for l in logs for s in l['sessions'] for f in s['fingerprint']['fps']})
    tot = summary['totals']

    add('# 方块大战试玩日志·只读负载报告（room_perf）')
    add('')
    add('> 工具：`tools/room_perf.py`（只读冻结 `.gia`；报告内文件名 UID 数字段替换为 `<uid>`；不输出玩家名/UID/聊天正文）。全量结构化数据见同目录 `report.json`。')
    if builds_all:
        consistent = len(builds_all) == 1 and len(fps_all) == 1
        btxt = f"**{'、'.join(builds_all)} / fp={'、'.join(fps_all)}**"
        sess_with = [(log, s) for log, s in all_sessions if s['fingerprint']['present']]
        line = f"> 客户端构建（从本次日志 f23 `build` 行动态提取）：{btxt}；带指纹会话 {len(sess_with)} 个、指纹一致={consistent}。"
        if not consistent:
            per = '；'.join(
                f"{_render_tag(log['name'])}/S{s['index']}={('/'.join(s['fingerprint']['builds']) or '缺失')}/{('/'.join(s['fingerprint']['fps']) or '缺失')}"
                for log, s in all_sessions)
            line += f" **多版本/不一致**：{per}。"
        if no_fp_sessions:
            miss = '、'.join(f"{_render_tag(log['name'])}/S{s['index']}" for log, s in no_fp_sessions)
            line += f" 无 f23 build 指纹（版本未确认）：{miss}。"
        add(line)
    else:
        add('> 客户端构建（从本次日志 f23 `build` 行动态提取）：**未确认**（本样本没有任何 f23 build 行）。')
    add('> 口径：f6 为节点计算负载；缺 f6 的帧只计 missing，**不补 0**。`load`/峰值/占比分子是已记录帧之和（下界）；**`mean = load / 有 f6 记录的帧数` 是有记录帧的条件均值，不是下界**，但可能受缺失帧样本偏差影响。')
    add('')

    # ---------------- 结论摘要（全部从本次 report 计算） ----------------
    add('## 0. 结论摘要')
    add('')
    entries = ver.get('entries')
    if entries:
        man_txt = f"manifest SHA256 {ver.get('covered', 0)}/{entries} 校验{'通过' if ver.get('ok') else '未通过'}"
    else:
        man_txt = '未提供 manifest（仅按输入文件统计）'
    add(f"- 覆盖：{len(files)} 份冻结日志（{man_txt}）；有 recorded f6 的启动会话 {summary['sessionsWithF6']} 个，无 recorded f6 的会话（无 f21 或全缺 f6）{summary['sessionsWithoutF6']} 个（全部会话 {len(all_sessions)} 个）。")
    if tot['recordedFrames']:
        add(f"- 有帧会话合计：recorded f6 = **{_n(tot['load'])}**；帧 {_n(tot['frames'])}（有记录 {_n(tot['recordedFrames'])}，缺 f6 {_n(tot['missingFrames'])} = **{_p(tot['missingShare'])}**）。")
    else:
        add('- 本样本没有 recorded f6（无 f21 帧或所有帧缺 f6）：合计负载不可测（不是 0）。')
    if tot.get('untimedFrames'):
        add(f"  - 其中无 f3 时间戳（sec=None）的记录：帧 {_n(tot['untimedFrames'])}，recorded f6 {_n(tot['untimedLoad'])}，缺 f6 {_n(tot['untimedMissingFrames'])}；"
            f"它们计入会话 totals/图/节点，但不进 `bySecond`（f3 秒桶）与 3/5/10s 窗。")
    gshare = [(g, v) for g, v in summary['byGraph'].items() if v.get('recordedFrames')]
    if gshare:
        gs = '、'.join(f"{g} {_p(v['share'])}（{_n(v['load'])}）" for g, v in gshare)
        add(f"- 图份额（全部有帧会话合并）：{gs}。")
    triggers_ok = [r for r in summary['byTrigger'] if r.get('recordedFrames')]
    if triggers_ok:
        top = triggers_ok[:6]
        add('- 触发负载 Top 6（全部有帧会话合并，recorded f6 / 占比）：' + '；'.join(
            f"{r['graph']} `{r['trigger']}` {_n(r['load'])} / {_p(r['share'])}" for r in top) + '。')
    ack_events = sum(_sum_events(s, 'ackEvents') for _, s in f6_sessions)
    resync_events = sum(_sum_events(s, 'resyncEvents') for _, s in f6_sessions)
    ack_load = sum(r['load'] or 0 for r in summary['byTrigger']
                   if r['trigger'] in ('signal:58', 'signal:59'))
    if ack_events or resync_events or ack_load:
        add(f"- ACK(58)/RESYNC(59)（仅按 A(LOBBY) 监听事件计一次）：{ack_events} ACK + {resync_events} RESYNC 事件；全部图合计 recorded f6 {_n(ack_load)}"
            + (f"（占 {_p(ack_load / tot['load'] * 100)}）" if tot['load'] else '') + "。"
            "本工具只报触发归属与负载，**不预设当前版本图里的代码路径、是否空转或是否应删**；执行节点/根因看 §3 的 byTrigger/chains 与真实 GIL/IR。")
    peaks = summary.get('peaksBySession') or []
    if peaks:
        p = peaks[0]['peak']
        add(f"- 单秒峰值（已记录帧口径，总量下界）：最高 **{_n(p['load'])}**（{_render_tag(peaks[0]['log'])}/S{peaks[0]['session']} s{p['sec']}；{p['tickRecords']} 个 tick 明细 + {p['ackEvents']} ACK + {p['resyncEvents']} RESYNC 事件）；"
            f"{len(peaks)} 个有帧会话峰值：" + '、'.join(f"{_render_tag(x['log'])}/S{x['session']} {_n(x['peak']['load'])}" for x in peaks) + '。')
        heavy_total = heavy_burst = 0
        for _log, s in f6_sessions:
            burst_secs = {b['sec'] for b in s['repeatedMoments']['tickBurstSeconds']}
            for row in s['bySecond']:
                if row.get('hasRecordedF6') and row['load'] >= 4000:
                    heavy_total += 1
                    if row['sec'] in burst_secs:
                        heavy_burst += 1
        if heavy_total:
            if heavy_burst:
                add(f"- 重秒（recorded ≥4000）共 {heavy_total} 个：其中同 f3 秒多 tick（f21 CLK tick 明细 ≥2 条）的 {heavy_burst} 个（{heavy_burst / heavy_total * 100:.1f}%）。这是同秒观察共现，不代表所有重秒都由同秒多 tick 造成，也不代表记录是重复数据。")
            else:
                add(f"- 重秒（recorded ≥4000）共 {heavy_total} 个：其中同 f3 秒多 tick 的 0 个（本样本未观察到该共现）。")
        else:
            add('- 本样本没有 recorded ≥4000 的重秒。')
    else:
        add('- 单秒峰值：本样本无 recorded f6，不计算峰值/重秒。')
    snaps = [(log, s) for log, s in all_sessions if s['snapshot4']['recordsWithSends'] or s['snapshot4']['ticksWithFrames']]
    if snaps:
        st = sum(s['snapshot4']['ticksWithFrames'] for _, s in snaps)
        sf = sum(s['snapshot4']['full4Records'] for _, s in snaps)
        si = sum(s['snapshot4']['incompleteOrDisagreeRecords'] for _, s in snaps)
        se = sum(s['snapshot4']['ticksWithExtras'] for _, s in snaps)
        sfr = sum(s['snapshot4']['sendFramesTotal']['frames'] for _, s in snaps)
        sld = sum(s['snapshot4']['sendFramesTotal']['load'] or 0 for _, s in snaps)
        base = sum(s['totals']['load'] or 0 for _, s in snaps)
        add(f"- 4 包：有发送/tick 的会话 {len(snaps)} 个；tick 明细 {st}，四包齐 {sf}，不完整/分歧 {si}，含 64/65/66 的 tick {se}；"
            f"send 帧合计 {sfr} / {_n(sld)}" + (f"（占这些会话 recorded f6 合计 {_p(sld / base * 100)}）" if base else '') + "。"
            "发送帧只是 10-int 发送调用帧本身，不等于整 tick 成本；详情 §4。")
    else:
        add('- 4 包：本样本未观测到 CLOCK 的发送帧 / 60–63 四包记录。')
    add('')

    # ---------------- 1 覆盖与版本指纹 ----------------
    add('## 1. 输入覆盖与版本指纹')
    add('')
    add('| 文件 | bytes | SHA256 前12 | manifest | 记录 | 启动数 | f21 帧 | f6 已记录 | f6 缺失 | 指纹 |')
    add('|---|---:|---|---|---:|---:|---:|---:|---:|---|')
    finfo = {x['name']: x for x in ver.get('files', [])}
    for log in logs:
        fi = finfo.get(log['name'], {})
        d = log['details']
        fps = log['fingerprint']
        if fps['present']:
            fp = f"{'/'.join(fps['builds']) or '?'} / fp={'/'.join(fps['fps']) or '?'}"
            if not fps['consistent']:
                fp += ' ⚠️不一致'
        else:
            fp = '缺失（无 f23/build）'
        add(f"| `{log['name']}` | {_n(fi.get('bytes'))} | `{str(fi.get('sha256', ''))[:12]}` | "
            f"{'✅' if fi.get('manifestOk') else ('—' if fi.get('manifestOk') is None else '❌')} | {_n(log['records'])} | "
            f"{log['sessionsCount']} | {_n(d['f21Records'])} | {_n(d['recordedFrames']) if d['hasFrames'] else '不可测'} | "
            f"{_n(d['missingFrames']) if d['hasFrames'] else '—'} | {fp} |")
    add('')
    if no_frame_logs:
        parts = []
        for l in no_frame_logs:
            d = l['details']
            fp = l['fingerprint']
            fptxt = (f"指纹 {'/'.join(fp['builds'])}/fp {'/'.join(fp['fps'])}" if fp['present'] else '无 build 指纹')
            parts.append(f"`{l['name']}`（{_n(l['records'])} 记录，f21={d['f21Records']}，f22={d['f22Messages']}，f23={d['f23Messages']}，{fptxt}）")
        add('**无 f21 帧详情的日志（f6 不可测，不是 0）**：' + '、'.join(parts) + '。它们只用于 f22/f23 时间线/首 30 秒旁证。')
        add('')

    # ---------------- 2 会话总览 ----------------
    add('## 2. 会话总览（每启动一行）')
    add('')
    add('| 文件 | S | rec 范围 | f3 秒 | 记录 | recorded f6 | 帧 | 缺 f6 | 缺% | 峰值秒/load | tick | ACK 事件 | RESYNC 事件 |')
    add('|---|---:|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|')
    for log, s in all_sessions:
        t = s['totals']
        pk = s['peaks']['total']
        ts = s['timedSeconds']
        tp = s['repeatedMoments']['tickBurstSummary']
        add(f"| {_render_tag(log['name'])} | {s['index']} | {s['records']['start']}–{s['records']['end']} | "
            f"{ts['min']}–{ts['max']} | {_n(s['records']['count'])} | {_n(t['load']) if t['hasF6'] else '不可测'} | "
            f"{_n(t['frames'])} | {_n(t['missingFrames'])} | {_p(t['missingShare'])} | "
            f"{('s' + str(pk['sec']) + ' / ' + _n(pk['load'])) if pk else '—'} | "
            f"{tp.get('totalTicks', 0)} | {_sum_events(s, 'ackEvents')} | {_sum_events(s, 'resyncEvents')} |")
    add('')
    add('说明：tick=CLOCK `timer:tetris_room_tick` 的 f21 明细记录数（按触发首帧 timerName 归类）；ACK(58)/RESYNC(59) 事件数只按 A(LOBBY) 监听记录计一次，其他图（若收到同消息）不重复计事件数，但其帧/负载按图统计。')
    add('')

    # ---------------- 3 合并热点 ----------------
    sessions, chains, roots, nodes, leaves, triggers, kinds = _ctxs(report)
    total_load_all = sum((s['totals']['load'] or 0) for s in sessions)
    total_frames_all = sum(s['totals']['frames'] for s in sessions)
    add('## 3. 逐节点 / 触发热点（全部有帧会话合并）')
    add('')
    add('### 3.1 各图 × kind')
    add('')
    add('| 图 | kind | recorded f6 | 占比 | 帧数 | 有记录均值 | 缺 f6 帧 | 缺% |')
    add('|---|---|---:|---:|---:|---:|---:|---:|')
    kind_rows = []
    for (g, k), row in kinds.items():
        m = _row_metrics(row, total_load_all, total_frames_all)
        kind_rows.append((g, k, row, m))
    for g in GRAPH_ORDER:
        sub = [x for x in kind_rows if x[0] == g]
        if not sub:
            continue
        subtotal = sum(x[2]['load'] for x in sub)
        for _, k, row, m in sorted(sub, key=lambda x: -x[2]['load']):
            add(f"| {g} | {k} | {_n(m['load'])} | {_p(m['share'])} | {_n(row['calls'])} | {_n(m['mean'])} | {_n(row['missingFrames'])} | {_p(m['missingShare'])} |")
        add(f"| **{g} 小计** |  | **{_n(subtotal)}** | **{_p(subtotal / total_load_all * 100 if total_load_all else None)}** |  |  |  |  |")
    if not kind_rows:
        add('| — | 无 f21 帧 | — | — | — | — | — | — |')
    add('')
    add('kind 来自 `--meta` 指向的解码 GIA（SysCall/SysGraph）；未加载 meta 时直接帧回退 `DirectNode/Unmapped`。多 varint head 的循环控制帧单列 `LoopStep`（是否循环以 meta/根节点为准，不硬编码节点号）。')
    add('')
    add('### 3.2 触发事件 Top')
    add('')
    add('| 图 | 触发 | recorded f6 | 占比 | 帧数 | 有记录均值 | 缺 f6 帧 | 缺% |')
    add('|---|---|---:|---:|---:|---:|---:|---:|')
    for (g, t), row in sorted(triggers.items(), key=lambda kv: -kv[1]['load'])[:max(top_n, 12)]:
        m = _row_metrics(row, total_load_all, total_frames_all)
        add(f"| {g} | `{t}` | {_n(m['load'])} | {_p(m['share'])} | {_n(row['calls'])} | {_n(m['mean'])} | {_n(row['missingFrames'])} | {_p(m['missingShare'])} |")
    if not triggers:
        add('| — | 无触发记录 | — | — | — | — | — | — |')
    add('')
    add('触发取自每条 f21 记录首帧入口节点输出：timerName / signal kind / entity_created；入口优先按 `--meta` API 识别，meta 缺失或节点未映射时按入口输出结构（timerName 字符串 / 13 输出信号 / 4 vs 6 输出监听器）回退，不依赖历史节点号。')
    add('')
    add('### 3.3 热点节点链（full chain，root→…→leaf）')
    add('')
    add('| 图 | chain (varint) | root=API | rootKind | leaf | recorded f6 | 占比 | 调用次数 | 有记录均值 | 缺 f6 | 缺% |')
    add('|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|')
    for (g, ch), row in sorted(chains.items(), key=lambda kv: -kv[1]['load'])[:max(top_n, 15)]:
        m = _row_metrics(row, total_load_all, total_frames_all)
        add(f"| {g} | `{list(ch)}` | #{row['root']} {row['api'] or ''} | {row['kind']} | {row['leaf']} | {_n(m['load'])} | {_p(m['share'])} | {_n(row['calls'])} | {_n(m['mean'])} | {_n(row['missingFrames'])} | {_p(m['missingShare'])} |")
    add('')
    add('**按 root 家族汇总**（同一入口节点的直接帧与循环控制子步合并；用于看“哪个构造”最贵）：')
    add('')
    add('| 图 | root | API | kind | recorded f6 | 占比 | 调用次数 | 有记录均值 | 缺 f6 |')
    add('|---|---:|---|---|---:|---:|---:|---:|---:|')
    for (g, root), row in sorted(roots.items(), key=lambda kv: -kv[1]['load'])[:max(top_n, 14)]:
        m = _row_metrics(row, total_load_all, total_frames_all)
        add(f"| {g} | {root} | {row['api'] or ''} | {row['kind']} | {_n(m['load'])} | {_p(m['share'])} | {_n(row['calls'])} | {_n(m['mean'])} | {_n(row['missingFrames'])} |")
    add('')
    add('**按 last-varint 聚合**（`head` 最后一个 varint；与直接节点拆开，避免循环子步号与同号主图节点相撞）：')
    add('')
    add('| 图 | last varint | form | 出现过的 root | API/kind | recorded f6 | 占比 | 调用次数 | 有记录均值 | 缺 f6 |')
    add('|---|---:|---|---|---|---:|---:|---:|---:|---:|')
    for (g, leaf, form), row in sorted(leaves.items(), key=lambda kv: -kv[1]['load'])[:max(top_n, 14)]:
        m = _row_metrics(row, total_load_all, total_frames_all)
        rr = ','.join(str(x) for x in sorted(row['roots'])[:8]) + ('…' if len(row['roots']) > 8 else '')
        add(f"| {g} | {leaf} | {form} | {rr} | {row['api'] or row['kind']} | {_n(m['load'])} | {_p(m['share'])} | {_n(row['calls'])} | {_n(m['mean'])} | {_n(row['missingFrames'])} |")
    add('')
    add('**直接节点帧 Top（单 varint head，主图真实节点号）**：')
    add('')
    add('| 图 | 节点 id | API | kind | recorded f6 | 占比 | 调用次数 | 有记录均值 | 缺 f6 | 缺% |')
    add('|---|---:|---|---|---:|---:|---:|---:|---:|---:|')
    for (g, nid), row in sorted(nodes.items(), key=lambda kv: -kv[1]['load'])[:max(top_n, 14)]:
        m = _row_metrics(row, total_load_all, total_frames_all)
        add(f"| {g} | {nid} | {row['api'] or ''} | {row['kind']} | {_n(m['load'])} | {_p(m['share'])} | {_n(row['calls'])} | {_n(m['mean'])} | {_n(row['missingFrames'])} | {_p(m['missingShare'])} |")
    add('')
    loop_ex = next(((g, ch), row) for (g, ch), row in sorted(chains.items(), key=lambda kv: -kv[1]['load'])
                   if row['form'] == 'loopStep' and len(ch) >= 2) if any(row['form'] == 'loopStep' for row in chains.values()) else None
    direct_ex = next(iter(sorted(nodes.items(), key=lambda kv: -kv[1]['load'])), None)
    if loop_ex:
        (g, ch), row = loop_ex
        ex = f"`{head_hex_of(ch)}` = varint {list(ch)} → root=#{row['root']}（{row['api'] or 'meta 未加载/无 API'}）、末 varint={row['leaf']}"
        txt = f"> 读法（本样本实例）：{ex}。按本工具口径这是循环控制子步的调用栈；它不是主图 node {row['leaf']} 的直接帧。"
        if direct_ex:
            (gd, nid), drow = direct_ex
            txt += f" 直接节点示例：`[{nid}]` = #{nid}（{drow['api'] or drow['kind']}），按 byNode 统计。"
        txt += " `byLeaf` 汇总末 varint 并把 form=direct 与 form=loopStep 分开，避免撞号。"
        add(txt)
    else:
        add('> 读法：head 为 varint 调用栈；本样本未观察到多 varint 循环控制帧。`byLeaf` 汇总末 varint，`byNode` 只含单 varint 直接节点。')
    add('')

    # ---------------- 4 四包 ----------------
    add('## 4. 4 包（60–63）与发送帧占比')
    add('')
    snap_rows = [(log, s) for log, s in all_sessions if s['snapshot4']['recordsWithSends'] or s['snapshot4']['ticksWithFrames']]
    if snap_rows:
        add('| 文件/S | tick 明细 | 四包齐 | 不完整/分歧 | 含 64/65/66 的 tick | publications | roster 发布数 | send 帧 load | 占全会话 | 占 CLOCK tick | 四包秒负载占比 | 四包 tick 记录负载占比 |')
        add('|---|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|---:|')
        for log, s in snap_rows:
            x = s['snapshot4']
            ro = x['publicationRosters']
            ros = '、'.join(f"{k}×{v}" for k, v in ro.items()) if ro else '—'
            full = x['full4']
            add(f"| {_render_tag(log['name'])}/S{s['index']} | {x['ticksWithFrames']} | {x['full4Records']} | {x['incompleteOrDisagreeRecords']} | "
                f"{x['ticksWithExtras']} {x['extrasByKind'] or ''} | {x['publications']} | {ros} | {_n(x['sendFramesTotal']['load'])} | "
                f"{_p(x['sendFramesTotal']['shareOfTotalLoad'])} | {_p(x['sendFramesTotal']['shareOfClockTickLoad'])} | "
                f"{_p(full['full4SecondShareOfTotalLoad'])} | {_p(full['full4TickRecordShareOfTotalLoad'])} |")
        add('')
        add('“四包齐”= 同一 version 的 60/61/62/63 均到齐且 roster 一致（`room_log.words` 解整包、`room_log.roster` 验一致性）；“四包秒负载占比”= 含完整四包的 f3 秒内所有图 recorded f6 / 总 recorded f6（整秒口径，跨场景秒会含其他场景负载）；“四包 tick 记录负载占比”= 完整四包 CLOCK tick 记录负载 / 总 recorded f6。send 帧指 `tetris_mp_msg` 发送调用帧本身（不含准备状态/遍历）。')
        add('')
        send_kinds = sorted({k for _, s in snap_rows for k in s['snapshot4']['sendFramesByKind']}, key=lambda x: int(x))
        if send_kinds:
            add('**发送帧按 kind（各会话明细见 report.json）**：')
            add('')
            add('| 文件/S | ' + ' | '.join(send_kinds) + ' | send 合计 |')
            add('|---|' + '|'.join(['---:'] * len(send_kinds)) + '|---:|')
            for log, s in snap_rows:
                x = s['snapshot4']
                cells = []
                for k in send_kinds:
                    v = x['sendFramesByKind'].get(k)
                    cells.append('—' if not v else f"{v['frames']} / {_n(v['load'])}")
                add(f"| {_render_tag(log['name'])}/S{s['index']} | " + ' | '.join(cells) + f" | {x['sendFramesTotal']['frames']} / {_n(x['sendFramesTotal']['load'])} |")
            add('')
    else:
        add('本样本未观测到任何 CLOCK 发送帧或 60–63 四包记录。')
        add('')

    # ---------------- 5 逐会话 ----------------
    add('## 5. 逐会话明细')
    add('')
    for log in logs:
        tag = _render_tag(log['name'])
        add(f"### 5.{log['name']}（{tag}）")
        add('')
        dlog = log['details']
        if not dlog['hasFrames']:
            fp = log['fingerprint']
            fptxt = (f"指纹 {'/'.join(fp['builds'])}/fp {'/'.join(fp['fps'])}" if fp['present'] else '无 build/fp 指纹，版本未确认')
            add(f"- **无 f21 帧详情**：{_n(log['records'])} 记录，f21={dlog['f21Records']}、f22={dlog['f22Messages']}、f23={dlog['f23Messages']}；f6 不可测（不是 0）；{fptxt}。")
            for s in log['sessions']:
                f30 = s['first30s']
                w = f30.get('window') or {}
                b = f30['boot']
                boot_txt = (f"boot={_evt_text(b['roomBootRec'] if b['roomBootRec'] is not None else b['tetrisBootRec'], b['roomBootSec'] if b['roomBootRec'] is not None else b['tetrisBootSec'])}"
                            if b['bootRecUsed'] is not None else '无 boot 记录')
                add(f"  - S{s['index']}：f3 {s['timedSeconds']['min']}–{s['timedSeconds']['max']}；{boot_txt}；"
                    f"首30秒 f22 room-tick {w.get('f22RoomTicks', 0)} 次（{w.get('f22TickRatePerSec', 0)}/s），同秒多 tick：{_bursts_text(w.get('sameSecondTickBursts'))}；"
                    f"结算标记={len(s['timeline']['victoryRecords'])}，games={len(s['games'])}。")
                evs = [e for e in s['timeline']['f22Events'] if e['text'] not in ('room-tick',)]
                ev_txt = '、'.join(f"r{e['rec']}/s{e['sec']} {e['text']}" for e in evs[:12]) if evs else '无'
                if len(evs) > 12:
                    ev_txt += f' …（共 {len(evs)} 条，全量见 report.json timeline.f22Events）'
                add(f"  - f22 关键事件（前 12）：{ev_txt}")
            add('')
            continue
        for s in log['sessions']:
            t = s['totals']
            fp = s['fingerprint']
            add(f"#### S{s['index']}：rec {s['records']['start']}–{s['records']['end']}（{s['records']['count']} 条），f3 {s['timedSeconds']['min']}–{s['timedSeconds']['max']}")
            add('')
            add(f"- 指纹：{('/'.join(fp['builds']) or '缺失')} / fp={('/'.join(fp['fps']) or '缺失')}（{len(fp['samples'])} 处；present={fp['present']}；一致={fp['consistent']}）。")
            if t['hasF6']:
                scale = f"recorded f6 **{_n(t['load'])}**；帧 {_n(t['frames'])}（有记录 {_n(t['recordedFrames'])}，缺 f6 {_n(t['missingFrames'])} = {_p(t['missingShare'])}，zeroF6={t['zeroF6Frames']}）"
            else:
                scale = f"recorded f6 **不可测（有帧但全缺 f6，不是 0）**；帧 {_n(t['frames'])}（缺 f6 {_n(t['missingFrames'])} = {_p(t['missingShare'])}）"
            add(f"- 规模：{scale}；tick {s['repeatedMoments']['tickBurstSummary']['totalTicks']} 条；"
                f"ACK 事件 {_sum_events(s, 'ackEvents')}、RESYNC 事件 {_sum_events(s, 'resyncEvents')}。")
            ut = t.get('untimed') or {}
            if ut.get('frames'):
                add(f"  - 其中无时间戳帧 {_n(ut['frames'])}（recorded f6 {_n(ut.get('load'))}，缺 f6 {_n(ut.get('missingFrames'))}）计入本会话 totals/节点，但不进 f3 秒桶与连续窗。")
            # f22 首 30 秒
            f30 = s['first30s']
            w = f30.get('window') or {}
            pre = f30['preBoot']
            vf = f30.get('f22VsF21') or {}
            b = f30['boot']
            boot_txt = (f"boot room-boot {_evt_text(b['roomBootRec'], b['roomBootSec'])}、tetris-boot {_evt_text(b['tetrisBootRec'], b['tetrisBootSec'])}"
                        if b['bootRecUsed'] is not None else '无 boot 记录（无法按 boot 对齐首 30s）')
            verdict = ('✅ 合规' if pre['ok'] else '⚠️ 需查') if b['bootRecUsed'] is not None else '⚠️ 无 boot 记录，无法判定'
            add(f"- **f22 首 30 秒**：{boot_txt}；boot 前 f22 room-tick={pre['f22RoomTicks']} / f21 CLK tick={pre['f21ClockTicks']} / 阶段标记={len(pre['phaseMarkers'])} → {verdict}。")
            if w:
                ft = w.get('firstTick')
                ft_txt = f"首 tick r{ft['rec']}/s{ft['sec']}（boot 后 +{ft['deltaRecFromBoot']} 记录）" if ft else '窗口内无 tick'
                ph = w.get('phaseMarkers') or []
                ph_txt = '、'.join(f"r{m['rec']}/s{m['sec']} {m['text']}" for m in ph) if ph else '无'
                add(f"  - 窗口 s{w['startSec']}–{w['endSec']}：f22 room-tick **{w['f22RoomTicks']}** 次（{w['f22TickRatePerSec']}/s）；无 tick 秒 {w['secondsWithoutTick']}；同秒簇 {_bursts_text(w['sameSecondTickBursts'])}；{ft_txt}；阶段标记 {ph_txt}。")
                nf22 = vf.get('f22TicksInWindow', 0)
                nf21 = vf.get('f21ClockTicksInWindow', 0)
                mism = vf.get('mismatchSeconds') or []
                if nf22 == 0 and nf21 == 0:
                    vftxt = '窗口内 f22 与 f21 均无 tick'
                elif nf22 == 0:
                    vftxt = f"f22={nf22} / f21={nf21}；**f22 无 room-tick 打印**，无法做 f22 交叉核对，以 f21 明细为准"
                elif nf22 != nf21:
                    vftxt = f"f22={nf22} / f21={nf21}；数量一致=False（⚠️ 需查打印遗漏/重复、tick 识别或解析差异）；秒集合差异={mism}"
                elif mism:
                    vftxt = f"f22={nf22} / f21={nf21}；数量一致=True；同秒集合一致=False；差异秒={mism}（可能打印记录与明细记录跨整秒桶；需按同 tick 数另查）"
                else:
                    vftxt = f"f22={nf22} / f21={nf21}；数量一致=True；同秒集合一致=True"
                add(f"  - f22 vs f21 明细：{vftxt}（原始字段见 report.json first30s.f22VsF21）。")
            else:
                add('  - 窗口：无 boot 记录或无 f3 秒，首 30s 分析不适用。')
            # 峰值
            pk = s['peaks']
            if pk['total'] is None:
                add('- 每秒：本会话无 recorded f6（不是 0），不计算每秒负载/峰值/重秒。')
            else:
                heavy = [r for r in s['bySecond'] if r.get('hasRecordedF6') and r['load'] >= 4000]
                vals = [r['load'] for r in s['bySecond'] if r.get('hasRecordedF6')]
                add(f"- 每秒（已记录帧口径，总和/峰值为下界）：有记录秒 {len(vals)} 个，秒总和均值 {_n(sum(vals)/len(vals) if vals else None)}、中位 {_n(sorted(vals)[len(vals)//2] if vals else None)}、峰值 **s{pk['total']['sec']}={_n(pk['total']['load'])}**"
                    f"（{pk['total']['tickRecords']} tick / {pk['total']['ackEvents']} ACK / {pk['total']['resyncEvents']} RESYNC；缺 {_n(pk['total']['missingFrames'])} 帧）；≥4000（重秒档）{len(heavy)} 个，≥9000 {sum(1 for r in heavy if r['load'] >= 9000)} 个。")
                if pk['byGraph']:
                    add('  - 各图峰值：' + '；'.join(f"{g} s{v['sec']}={_n(v['load'])}" for g, v in pk['byGraph'].items()) + '。')
                top_secs = sorted([r for r in s['bySecond'] if r.get('hasRecordedF6')], key=lambda r: (-r['load'], r['sec']))[:min(6, top_n)]
                if top_secs:
                    add('  - 重秒 Top：' + '；'.join(
                        f"s{r['sec']}={_n(r['load'])}（{r.get('tickRecords', 0)}t/{r.get('ackEvents', 0)}A/{r.get('resyncEvents', 0)}R，缺{_n(r['missingFrames'])}）" for r in top_secs) + '。')
            # 连续窗
            wtxt = []
            if pk['total'] is None:
                add('- 3/5/10s 连续窗：本会话无 recorded f6，不计算连续窗（不是 0）。')
            else:
                for W in ('3', '5', '10'):
                    ww = s['windows'].get(W)
                    if not ww:
                        continue
                    stw = ww['strict']
                    wc = ww['wallclock']
                    sm = (f"{_n(stw['max']['load'])}（s{stw['max']['startSec']}–s{stw['max']['endSec']}，{stw['count']} 窗）" if stw['max'] else '无完整窗')
                    wm = (f"{_n(wc['max']['load'])}（s{wc['max']['startSec']}–s{wc['max']['endSec']}，完整={wc['max']['complete']}，空秒{wc['max']['emptySeconds']}/未记录{wc['max']['unrecordedSeconds']}）" if wc['max'] else '无')
                    wtxt.append(f"{W}s：严格最大 {sm}；墙钟最大 {wm}")
                add('- 3/5/10s 连续窗：' + ('；'.join(wtxt) if wtxt else '无窗口数据') + '。')
            st = s.get('steady')
            if st:
                add(f"- 稳态（首 30s 之后，s{st['startSec']}–s{st['endSec']}，elapsed {st['elapsedSeconds']}s / 有记录 f6 秒 {st['observedSeconds']}s）："
                    f"recorded f6 {_n(st['load'])}；有记录秒条件均值 {_n(st['meanPerObservedSecond'])}、中位 {_n(st['medianPerObservedSecond'])}；"
                    + (f"峰值 s{st['max']['sec']}={_n(st['max']['load'])}；" if st['max'] else '无 recorded 峰值；')
                    + f"≥4k {st['ge4000']} 秒、≥9k {st['ge9000']} 秒；tick {st['tickRecords']} 条（{st['ticksPerMinute']}/分，tick 记录条件均值 {_n(st['tickMeanRecordedLoad'])}）；"
                      f"同秒多 tick {st['tickBurstSeconds']} 秒（最多 {st['maxTicksInOneSecond']} 条/秒）；ACK {st['ackEvents']}/RESYNC {st['resyncEvents']} 事件；"
                      f"无 recorded f6 的秒 {st['secondsWithoutRecordedF6']}（不做 0 观测）。")
            else:
                add('- 稳态：不适用（无 boot 记录，或首 30s 之后没有 f3 秒）。')
            # 重复瞬间（数据驱动）
            rm = s['repeatedMoments']
            tb = rm['tickBurstSummary']
            f22n = tb.get('f22RoomTicks', 0)
            f21n = tb.get('totalTicks', 0)
            mism = tb.get('f22TickMismatchSeconds') or []
            if f21n == 0 and f22n == 0:
                rep = '无 f21 CLK tick 明细，也无 f22 room-tick 打印'
            else:
                rep = f"同秒多 tick（f21 CLK timer 明细）{tb['secondsWithMultipleTicks']} 秒（最多 {tb['maxTicksInOneSecond']} 条/秒，共 {tb['ticksInBurstSeconds']} tick；总计 {f21n}）"
                if f22n == 0:
                    rep += '；f22 无 room-tick 打印（burst 仅按 f21 明细统计）'
                elif f22n != f21n:
                    rep += f"；f22 room-tick={f22n} 与 f21 tick={f21n} **数量不一致**（需查打印/解析）"
                elif mism:
                    rep += f"；f22/f21 秒集合差异 {mism}（数量一致；可能跨整秒桶，需按同 tick 另查）"
                else:
                    rep += '；f22 与 f21 秒集合一致'
            add(f"- 重复瞬间：{rep}；同秒同形状重复 Top："
                + ('、'.join(f"s{x['sec']} {x['graph']} {x['frames']}帧×{x['repeat']}（{_n(x['load'])}）" for x in rm['sameShapeRepeats'][:4]) or '无') + '。')
            # 场景
            add('- **场景拆分**（启发式，按记录顺序；segments 见 report.json）：')
            add('')
            add('  | 场景 | recorded f6 | 占比 | 有帧秒(场景×秒) | 有记录秒 | 秒均值(场景×秒) | 秒最大(场景×秒) | ≥4k 秒 | tick | ACK | RESYNC |')
            add('  |---|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|')
            for name in SCENARIO_NAMES:
                sc = s['scenarios']['byScenario'].get(name)
                if not sc:
                    continue
                ps = sc['perSecond']
                max_txt = _n(ps['max']) + (f" (s{ps['maxSec']})" if ps['maxSec'] is not None else '')
                add(f"  | {name} | {_n(sc['load'])} | {_p(sc['share'])} | {ps['activeSeconds']} | {ps['recordedSeconds']} | {_n(ps['mean'])} | {max_txt} | {ps['ge4000']} | {sc['tickRecords']} | {sc['ackEvents']} | {sc['resyncEvents']} |")
            add('')
            add('  - 场景分段：' + ('；'.join(f"{x['scenario']} r{x['recStart']}–{x['recEnd']}/s{x['secStart']}–{x['secEnd']}（{_n(x['load'])}）" for x in s['scenarios']['segments']) or '无') + '。')
            add('  - 说明：`room_lobby`=房间界面/邀请/组队/VOTE/PLAY 就绪；`solo_play`=单人/教学局；`match_play`=stage≥3 或多人开局；`idle_menu`=无有效房间/对局状态的菜单首页过渡。以上按本工具 f22/f23 标记规则归类。')
            add('  - **场景×秒口径**：perSecond 按记录归属逐帧累计到本场景×本秒；同一 f3 秒跨场景时各场景只算自己的帧；同一秒各场景 load 之和 == bySecond 秒 load。`秒均值 = 本场景 timed loadSum / 有记录秒数`；`load = loadSum + untimedLoad`，untimedLoad≠0 的场景（通常为 boot/无时间戳帧）其 load/秒与均值会相差一截。守恒由 `room_perf_test.py` 合成回归覆盖，也可按 report.json `scenarios.byScenario.*.perSecond.bySecond` 复算。')
            # kinds / top chains
            add('- 各图分 kind：' + ('；'.join(
                f"{g}: " + ', '.join(f"{k}={_n(v['load'])}/{_p(v['share'])}" for k, v in kk.items())
                for g, kk in s['byGraphKind'].items()) or '无') + '。')
            add('- 本会话节点链 Top：' + ('；'.join(
                f"{c['graph']} `{c['chain']}` {_n(c['load'])}/{_p(c['share'])}（{_n(c['calls'])}次,条件均{_n(c['mean'])}）" for c in s['chains'][:6]) or '无') + '。')
            add('- 本会话 root 家族 Top：' + ('；'.join(
                f"{r['graph']} #{r['root']} {r['api'] or ''} {_n(r['load'])}/{_p(r['share'])}" for r in s['byRoot'][:6]) or '无') + '。')
            # 4 包
            x = s['snapshot4']
            if x['recordsWithSends']:
                full = x['full4']
                add(f"- 4 包：tick 明细 {x['ticksWithFrames']}，四包齐 {x['full4Records']}，不完整/分歧 {x['incompleteOrDisagreeRecords']}；publications {x['publications']}（{', '.join(f'{k}×{v}' for k, v in x['publicationRosters'].items()) or '无'}）；"
                    f"含 64/65/66 的 tick {x['ticksWithExtras']}（{x['extrasByKind'] or '无'}）；send 帧 {x['sendFramesTotal']['frames']} / {_n(x['sendFramesTotal']['load'])}（占全会话 {_p(x['sendFramesTotal']['shareOfTotalLoad'])}，占 CLOCK tick {_p(x['sendFramesTotal']['shareOfClockTickLoad'])}）；"
                    f"四包秒负载占比 {_p(full['full4SecondShareOfTotalLoad'])}；四包 tick 记录负载占比 {_p(full['full4TickRecordShareOfTotalLoad'])}。")
            # 缺详情
            md = s['missingDetail']
            add(f"- 缺详情：f21 记录 {md['f21Records']}，无帧记录 {md['recordsWithoutFrames']}（{md['recordsWithoutFramesByGraph']}）；缺 f6 {md['missingFrames']}/{md['frames']} = {_p(md['missingShare'])}；"
                f"仅有记录无帧的秒 {len(md['secondsWithRecordsButNoFrames'])} 个（不算 0）。缺 f6 最多链："
                + ('、'.join(f"{c['graph']} `{c['chain']}` 缺{c['missing']}/{c['calls']}" for c in md['topMissingChains'][:4]) or '无') + '。')
            # 多局/片段
            games = s['games']
            if games:
                add('- 多局/片段：' + '；'.join(
                    f"局{x['index']} r{x['recStart']}–{x['recEnd']}/s{x['secStart']}–{x['secEnd']} {'终' if x['endedByVictory'] else '未完'}（{_n(x['load'])}）" for x in games)
                    + f"；结算标记={len(s['timeline']['victoryRecords'])}，末尾无结算={s['openEnded']}。")
            for note in s['notes']:
                add(f"- 注：{note}")
            add('')

    # ---------------- 6 口径 ----------------
    add('## 6. 口径、可复跑与限制')
    add('')
    add('- 复跑（主仓根，仓库 Python 包装；把占位符换成本次输入/输出路径）：')
    add('  ```bash')
    add('  node scripts/py.mjs workspace/tetris/tools/room_perf.py <日志目录或 .gia 列表> \\')
    add('      --meta <解码 GIA 目录或 JSON> --out <报告输出目录> --replay <replay.json 路径>')
    add('  node scripts/py.mjs workspace/tetris/tools/room_perf_test.py')
    add('  ```')
    add('- `--replay PATH`（可选）：复用同一输入/manifest 校验，只输出本次**实际存在事件**的会话：C tick 真实发出的完整 60..66 包 + A(LOBBY) 监听信号（含 58/59；其他图同消息不重复计事件）；无名字/UID/正文。`replay.json` 由正式入口重出，不依赖临时脚本。')
    add('- `--replay` 完整性/零编码：10-int payload 逐参数校验，只接受 Integer 原值或**显式零**（值字段存在但为空 wire2，decoder 给 `\'\'`）；缺参、缺值字段（decoder 给 `\'?\'`）、重复 index、参数数不符、非整数（类型≠3 或 string/float）一律抛错并非零退出，不输出不完整事件、不补 0。诊断摘要打印到标准输出（int / explicitZero / fields / signal 数）；其他发送 kind 单独计数、不混入 60..66。')
    cut_bits = []
    for log in logs:
        if log.get('cuts'):
            cut_bits.append(f"{_render_tag(log['name'])}：后续会话起点 rec{', '.join(str(c) for c in log['cuts'])}")
    add('- 切局：按 f3（整秒）回退处切分；回退前紧邻的无时间戳连续记录归下一局；`--cut N` 可手工覆盖。本次分界：' + ('；'.join(cut_bits) if cut_bits else '无 f3 回退，未切分') + '。多份日志按文件独立处理，不跨会话合并秒。')
    add('- 触发：取每条 f21 记录首帧入口节点输出（timerName / signal kind / entity_created）；入口优先按 `--meta` API 识别，无 meta 时按输出结构回退（不依赖固定版本节点号）。信号按 A(LOBBY) 监听记录计事件；其他图若收到同消息，只按各自帧负载统计，不重复计 ACK/RESYNC 事件数。')
    add('- 每秒：f3 桶内所有帧 f6 之和；`bySecond` 为每个 f3 秒一行；帧全缺 f6 时 `load=null`；该秒无记录时 `frames=0, load=null`。**没有把缺 f6 或空秒当 0**。')
    add('- totals/图/节点/触发/场景 含会话内全部 f21 帧（包括 sec=None 的无时间戳启动/边界记录）；`bySecond` 与 3/5/10s 窗只含 f3 秒桶，二者差额 = `totals.untimed`（已单列，未丢也未硬塞进秒 0）。')
    add('- 均值：`mean = load / 有 f6 记录的帧数`，是**有记录帧的条件均值，不是下界**（缺 f6 帧未计入，若缺失与负载相关会有偏差）；总和/峰值才是已记录口径下界。缺失帧单列 `missingFrames/missingShare`。')
    add('- 3/5/10s：`strict` 只接受窗口内每秒都有 ≥1 条 recorded f6 的窗；`wallclock` 按 f3 秒滑窗，空秒/未记录秒单列并标 `complete=false`，只作下界。重秒档固定为 recorded ≥4000、高档 ≥9000（观察阈值，不是引擎限制）。')
    add('- 4 包：CLOCK 图 10-int 发送参数 + `room_log.words/roster`；不完整/roster 分歧单列；64/65/66 作为额外定向包单列，不混入四包 roster。')
    meta_loaded = report.get('graphMeta', {}).get('loaded')
    if meta_loaded:
        mc = [s['metaCheck'] for _, s in all_sessions if s['metaCheck'].get('metaLoaded')]
        um_d = sum(x.get('unmappedDirectFrames', 0) for x in mc)
        um_l = sum(x.get('unmappedLoopRoots', 0) for x in mc)
        meta_txt = f"本样本加载 meta：`{report['graphMeta'].get('source')}`；metaCheck 汇总 unmappedDirectFrames={um_d}、unmappedLoopRoots={um_l}（非 0 表示有节点未映射，需核对解码 GIA 或节点号漂移）。"
    else:
        meta_txt = '本样本未加载 `--meta`：kind 回退 DirectNode/Unmapped、API 为空；循环/复合语义仅按 head 解栈，不硬编码节点号。'
    add('- 节点：head 按 varint 解栈；direct=单 varint（主图节点）；loopStep=多 varint 的循环控制子步（首 varint=宿主节点，尾 varint=子步号，不是同号主图节点）。`byLeaf` 汇总末 varint 并在 forms 里分开 direct/loopStep，`byNode` 只含直接节点，`chains` 给完整链。' + meta_txt)
    add('- 场景：按 f22/f23 标记（boot、room open、room frame stage/match、session screen=room.*、room act、guide begin/formal start、arena host start、victory）逐记录重建的启发式分段，保留 segments/证据；不是游戏画面读数，也不替代真机行为验证。')
    if builds_all:
        fp_txt = f"f23 `build` 提取：{'、'.join(builds_all)} / fp={'、'.join(fps_all)}；"
        if no_fp_sessions:
            fp_txt += '无指纹会话：' + '、'.join(f"{_render_tag(log['name'])}/S{s['index']}" for log, s in no_fp_sessions) + '；'
    else:
        fp_txt = '本样本未提取到任何 f23 build 行：全部会话版本未确认；'
    fp_txt += '版本只认 f23 `build v… fp=…`；其他日志头字段不参与版本判定。'
    add('- 指纹：' + fp_txt)
    lim = []
    if tot['missingFrames']:
        lim.append(f"f6 缺 {_p(tot['missingShare'])} 帧 → 总和/峰值/占比分子为已记录口径下界；mean 只是有记录帧的条件均值（非下界、可能有缺失样本偏差）")
    else:
        lim.append('本样本没有缺 f6 的帧')
    mismatch_sessions = []
    no_f22_tick_sessions = []
    for log, s in f6_sessions:
        vf = s['first30s'].get('f22VsF21')
        if not vf:
            continue
        tag = f"{_render_tag(log['name'])}/S{s['index']}"
        if vf.get('f22TicksInWindow', 0) == 0 and vf.get('f21ClockTicksInWindow', 0) > 0:
            no_f22_tick_sessions.append(tag)
        elif vf.get('mismatchSeconds') or not vf.get('sameCount'):
            mismatch_sessions.append(tag)
    if mismatch_sessions:
        lim.append('首30s 窗口 f22 room-tick 与 f21 CLK tick 存在数量/秒集合差异的会话：' + '、'.join(mismatch_sessions) + '（数量一致但秒集合不同可能跨整秒桶；数量不同需查打印/解析）')
    if no_f22_tick_sessions:
        lim.append('f22 无 room-tick 打印的会话：' + '、'.join(no_f22_tick_sessions) + '（只按 f21 明细统计 tick/burst，未做 f22 交叉核对）')
    if not mismatch_sessions and not no_f22_tick_sessions:
        with_win = [f"{_render_tag(log['name'])}/S{s['index']}" for log, s in f6_sessions if s['first30s'].get('window')]
        if with_win:
            lim.append('首30s 窗口内 f22 room-tick 与 f21 CLK tick 数量/秒集合一致（' + '、'.join(with_win) + '）')
    lim.append('场景分段按日志记录顺序；秒内跨场景切换可能拆开多条 tick；场景归类是启发式，不替代真机行为验证')
    if meta_loaded:
        lim.append('`--meta` 节点标签来自外部解码 GIA，图编辑后节点号/映射可能漂移')
    add('- 限制：' + '；'.join(lim) + '。')
    add('- 脱敏：报告内输入文件名把 UID 数字段替换为 `<uid>`（例如 `..._<build>_<uid>.gia`）；完整性校验仍对真实文件做 SHA256/bytes 比对，未在报告中输出真实 UID、玩家名或聊天正文；replay.json 只含事件数值与文件名派生的短标签（如 HHMM）。')
    add('')
    return '\n'.join(L)


# ---------------------------------------------------------------------------
# 文件收集 / manifest 校验 / 主流程
# ---------------------------------------------------------------------------

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def redact_name(name):
    """报告内文件名脱敏：把 .gia 前 >=6 位的 UID 数字段替换为 <uid>；其余保持不变。"""
    base = Path(name).name
    return re.sub(r'(?<=_)\d{6,}(?=\.gia$)', '<uid>', base)


def collect_inputs(inputs, manifest_path=None, use_manifest=True):
    files = []
    auto_manifest = None
    for inp in inputs:
        p = Path(inp)
        if not p.is_absolute():
            p = (Path.cwd() / p)
        if p.is_dir():
            fs = sorted(p.glob('*.gia'))
            files.extend(fs)
            mf = p / 'manifest.json'
            if mf.exists() and auto_manifest is None and manifest_path is None:
                auto_manifest = mf
        elif p.is_file():
            files.append(p)
        else:
            raise FileNotFoundError(f'input not found: {inp}')
    # 去重保持顺序
    seen = set()
    uniq = []
    for f in files:
        rp = f.resolve()
        if rp not in seen:
            seen.add(rp)
            uniq.append(f)
    manifest = None
    manifest_source = None
    if use_manifest:
        mp = Path(manifest_path) if manifest_path else auto_manifest
        if mp and mp.exists():
            manifest = json.loads(mp.read_text(encoding='utf-8'))
            manifest_source = str(mp)
    return uniq, manifest, manifest_source


def verify_manifest(files, manifest, manifest_source=None):
    """按 manifest 校验覆盖 + bytes + SHA256；不匹配返回错误列表。"""
    errors = []
    entries = {}
    for e in manifest or []:
        if isinstance(e, dict) and 'name' in e:
            entries[e['name']] = e
    actual = {Path(f).name: f for f in files}
    missing = sorted(set(entries) - set(actual))
    extra = sorted(set(actual) - set(entries))
    if missing:
        errors.append('manifest entries not covered by inputs: ' + ', '.join(redact_name(x) for x in missing))
    if extra:
        errors.append('inputs not in manifest: ' + ', '.join(redact_name(x) for x in extra))
    infos = []
    for name in sorted(actual):
        f = actual[name]
        data = f.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        e = entries.get(name)
        info = {'name': redact_name(name), 'bytes': len(data), 'sha256': digest}
        if manifest is None:
            infos.append(info)
            continue
        if not e:
            infos.append({**info, 'manifestOk': False})
            continue
        size_ok = e.get('bytes') == len(data)
        sha_ok = e.get('sha256') == digest
        if not size_ok:
            errors.append(f'{redact_name(name)}: size {len(data)} != manifest {e.get("bytes")}')
        if not sha_ok:
            errors.append(f'{redact_name(name)}: sha256 {digest[:16]}... != manifest {str(e.get("sha256"))[:16]}...')
        infos.append({**info, 'manifestOk': size_ok and sha_ok,
                      'expectedBytes': e.get('bytes'), 'expectedSha256': e.get('sha256')})
    return {'ok': not errors, 'errors': errors, 'files': infos,
            'entries': len(entries), 'covered': len(actual),
            'source': manifest_source}


def run(paths, manifest_path=None, meta_path=None, use_manifest=True, windows=(3, 5, 10), top_n=12,
        manual_cuts=None):
    files, manifest, manifest_source = collect_inputs(paths, manifest_path, use_manifest)
    if not files:
        raise SystemExit('no .gia inputs found')
    if manual_cuts and len(files) != 1:
        raise SystemExit('--cut requires exactly one .gia input')
    verification = verify_manifest(files, manifest, manifest_source) if manifest is not None else {
        'ok': True, 'errors': [], 'files': [{'name': redact_name(Path(f).name), 'bytes': Path(f).stat().st_size,
                                            'sha256': sha256_file(f)} for f in files],
        'entries': None, 'covered': len(files), 'source': None}
    if manifest is not None and not verification['ok']:
        raise SystemExit('manifest verification failed:\n  ' + '\n  '.join(verification['errors']))
    meta, meta_source = load_meta(meta_path)
    by_name = {x['name']: x for x in verification['files']}
    logs = []
    for f in files:
        raw = read_raw(f)
        display = redact_name(Path(f).name)
        info = by_name.get(display, {'name': display})
        minfo = {**info, 'manifestVerified': (manifest is not None)}
        logs.append(analyze_log(display, raw, meta=meta, manifest_info=minfo,
                                windows=windows, top_n=top_n,
                                manual_cuts=manual_cuts if len(files) == 1 else None))
    report = {
        'tool': {'name': 'room_perf.py', 'version': 2,
                 'description': 'read-only Tetris playtest log load analysis (f6/node/trigger/scenario)'},
        'inputs': {'files': [x['name'] for x in verification['files']], 'verification': verification,
                   'manifestRequired': manifest is not None},
        'graphMeta': ({
            'loaded': True, 'source': meta_source,
            'graphs': {str(g): {'name': m['name'], 'nodeCount': m['node_count'],
                                 'kinds': dict(Counter(n['kind'] for n in m['nodes'].values()))}
                       for g, m in sorted(meta.items())},
        } if meta else {'loaded': False, 'source': None}),
        'logs': logs,
    }
    report['summary'] = summarize(report)
    report['summary']['fingerprints'] = {
        'usableAllSame': all(l['fingerprint']['consistent'] and l['fingerprint']['present']
                            for l in logs if l['details']['hasFrames']),
        'all': {l['name']: l['fingerprint'] for l in logs},
    }
    return report


# ---------------------------------------------------------------------------
# 可选：供新旧 IR 对拍的 replay.json（同 CLI 的 --replay PATH 生成）
# ---------------------------------------------------------------------------

def short_log_label(name):
    """文件名中 _HH-MM-SS_ 取 HH+MM 作短标签（同一天内区分时间）；其他名字回退为去扩展名文件名。"""
    m = re.search(r'_(\d{2})-(\d{2})-\d{2}_', Path(name).name)
    if m:
        return m.group(1) + m.group(2)
    return Path(name).stem


class ReplayPayloadError(ValueError):
    """replay 的 10-int payload 缺字段/缺参/非整数：fail closed，不用 0 冒充。"""


def _strict_int_payload(params, start, count, ctx, enc=None):
    """严格解 params[start:start+count] 全为 Integer(3)。

    协议事实（2026-12-15 冻结日志逐条核对）：整数 0 编码为 **存在但长度为 0 的值字段**
    （type+10 wire2 empty），decode_param 产出 ''；若值字段缺失 decode_param 产出 '?'。
    因此这里仅接受：
      - isinstance(val, int)（非 bool）→ 原值
      - val == '' → 显式零（仅当该参数存在、type==3；'' 只能来自存在的空值字段）
    缺参数 / 重复参数 / 参数数不符 / type!=3 / val=='?' / 非整数 → ReplayPayloadError。
    绝不做 int(val) 或 None→0 的静默转换。
    """
    if len(params) != start + count:
        raise ReplayPayloadError(f'{ctx}: expected {start + count} params, got {len(params)}')
    got = {}
    expected = set(range(start, start + count))
    for a, typ, val in params:
        idx = a if a is not None else 0
        if idx in got:
            raise ReplayPayloadError(f'{ctx}: duplicate param index {idx}')
        got[idx] = (typ, val)
    missing = sorted(expected - set(got))
    extra_high = sorted(i for i in got if i >= start + count)
    if missing or extra_high:
        raise ReplayPayloadError(f'{ctx}: param index mismatch missing={missing} extraHigh={extra_high}')
    out = []
    for idx in range(start, start + count):
        typ, val = got[idx]
        if typ != 3:
            raise ReplayPayloadError(f'{ctx}: param[{idx}] type={typ}, want Integer(3)')
        if isinstance(val, int) and not isinstance(val, bool):
            out.append(val)
            if enc is not None:
                enc['int'] = enc.get('int', 0) + 1
        elif val == '':
            out.append(0)  # 显式零（空值字段），非缺失
            if enc is not None:
                enc['explicitZero'] = enc.get('explicitZero', 0) + 1
        elif val == '?':
            raise ReplayPayloadError(f'{ctx}: param[{idx}] value missing (decoder "?"); refusing to fill 0')
        else:
            raise ReplayPayloadError(f'{ctx}: param[{idx}] non-integer value {val!r} ({type(val).__name__}); refusing to fill 0')
    return out


def _is_send_frame(ins, meta, graph, root):
    """识别发送客户端脚本信号帧：优先 meta API；无 meta 用结构（Entity + 11 参数或前3个整数）。"""
    if not ins or ins[0][1] != 1:
        return False
    if meta and graph is not None and root is not None:
        api, _, _ = node_info(meta, graph, root)
        if api and '发送客户端脚本信号' in str(api):
            return True
    if len(ins) >= 6:
        return True
    return len(ins) >= 4 and ins[1][1] == 3 and ins[2][1] == 3 and ins[3][1] == 3


def _is_lobby_listener(root, meta, graph, outs=None):
    if root == 21:
        return True
    if meta and graph is not None and root is not None:
        api, _, _ = node_info(meta, graph, root)
        if api and '监听信号' in str(api):
            return True
    # 结构回退：监听信号事件输出 13 个（OUT2=Entity, OUT5=kind Integer）；计时器 OUT2 是 string
    if outs is not None and len(outs) >= 13:
        return param_type_at(outs, 2)[0] == 1 and param_type_at(outs, 5)[0] == 3
    return False


def replay_events(rows, a, b, meta=None, diagnostics=None):
    """抽 [a,b) 内：C timer tick 真实发出的完整 60..66 包 + A(LOBBY) 收到的 monitor 信号。

    输出事件按 rec 升序：
      {'rec','sec','kind':'tick','packets':[[from,seq,kind,a,b,c,d,e,f,g],...]}
      {'rec','sec','kind':'signal','payload':[from,seq,kind,a,b,c,d,e,f,g]}
    只取 C（packets）；A 的监听记录（含 58/59）每个信号一条，B/RUN 图同消息不计。

    严格性：10-int payload 一律走 _strict_int_payload；缺参/缺值/非整数抛 ReplayPayloadError，
    不输出不完整 tick/signal，也不把缺失/非整数变成 0。显式零（''）计入 diagnostics。
    """
    events = []
    diag = diagnostics if diagnostics is not None else {}
    for k in ('tickRecordsScanned', 'tickEvents', 'tickPayloadFields', 'tickPayloadInts',
              'tickPayloadExplicitZero', 'ticksWithoutReplayPackets',
              'signalEvents', 'signalPayloadFields', 'signalPayloadInts',
              'signalPayloadExplicitZero', 'otherSendKinds'):
        diag.setdefault(k, 0 if k != 'otherSendKinds' else Counter())
    for ri in range(a, b):
        sec, graph, blocks, msgs = rows[ri]
        if not blocks:
            continue
        frames = []
        for blk in blocks:
            frames.extend(gia.frames_of(blk))
        if not frames:
            continue
        chain = head_varints(frames[0][0])
        root = chain[0] if chain else None
        gname = GRAPH_NAMES.get(graph)
        if gname == 'CLOCK' and str(param_at(frames[0][2], 2)) == 'tetris_room_tick':
            diag['tickRecordsScanned'] += 1
            packets = []
            for fi, (head, ins, outs, load) in enumerate(frames):
                if not _is_send_frame(ins, meta, graph, head_varints(head)[0] if head_varints(head) else None):
                    continue
                ctx = f'rec{ri} sec{sec} frame[{fi}] head={head}'
                enc = {}
                pkt = _strict_int_payload(ins, 1, 10, ctx, enc)
                diag['tickPayloadFields'] += 10
                diag['tickPayloadInts'] += enc.get('int', 0)
                diag['tickPayloadExplicitZero'] += enc.get('explicitZero', 0)
                kind = pkt[2]
                if isinstance(kind, int) and 60 <= kind <= 66:
                    packets.append(pkt)
                else:
                    diag['otherSendKinds'][kind] = diag['otherSendKinds'].get(kind, 0) + 1
                    continue
            if packets:
                events.append({'rec': ri, 'sec': sec, 'kind': 'tick', 'packets': packets})
                diag['tickEvents'] += 1
            else:
                diag['ticksWithoutReplayPackets'] += 1
        elif gname == 'LOBBY' and _is_lobby_listener(root, meta, graph, frames[0][2]):
            outs = frames[0][2]
            ctx = f'rec{ri} sec{sec} signal-listener head={frames[0][0]}'
            enc = {}
            payload = _strict_int_payload(outs, 3, 10, ctx, enc)
            diag['signalEvents'] += 1
            diag['signalPayloadFields'] += 10
            diag['signalPayloadInts'] += enc.get('int', 0)
            diag['signalPayloadExplicitZero'] += enc.get('explicitZero', 0)
            events.append({'rec': ri, 'sec': sec, 'kind': 'signal', 'payload': payload})
    events.sort(key=lambda e: e['rec'])
    return events


def build_replay(paths, manifest_path=None, use_manifest=True, meta_path=None, diagnostics=None, manual_cuts=None):
    """从显式日志输入重出 replay.json 内容（不使用临时脚本）；严格校验 payload。"""
    files, manifest, manifest_source = collect_inputs(paths, manifest_path, use_manifest)
    if manual_cuts and len(files) != 1:
        raise SystemExit('--cut requires exactly one .gia input')
    if manifest is not None:
        verification = verify_manifest(files, manifest, manifest_source)
        if not verification['ok']:
            raise SystemExit('manifest verification failed:\n  ' + '\n  '.join(verification['errors']))
    meta, _meta_source = load_meta(meta_path)
    out = []
    for f in files:
        rows = [room_log.record(raw) for raw in read_raw(f)]
        cuts, _moves = split_sessions(f.name, rows, manual_cuts)
        edges = [0] + cuts + [len(rows)]
        for si, (a, b) in enumerate(zip(edges, edges[1:])):
            events = replay_events(rows, a, b, meta=meta, diagnostics=diagnostics)
            if events:
                out.append({'file': short_log_label(f.name), 'session': si, 'events': events})
    return out


def parse_args(argv=None):
    ap = argparse.ArgumentParser(description='Read-only Tetris playtest log load analysis (f6 / nodes / triggers / scenarios). Build version is read from f23, not from this tool name.')
    ap.add_argument('inputs', nargs='+', help='explicit frozen .gia file(s) or directory (no implicit default sample)')
    ap.add_argument('--manifest', help='manifest.json (default: manifest.json next to a directory input)')
    ap.add_argument('--no-manifest', action='store_true', help='skip manifest coverage/SHA enforcement')
    ap.add_argument('--meta', help='explicit decoded GIA directory or JSON for node kind/api labels and API-based entry recognition (optional; no implicit default)')
    ap.add_argument('--out', help='output directory for report.json + REPORT.md (default: print JSON only)')
    ap.add_argument('--replay', help='optional: write replay.json (tick packets 60..66 + A monitor signals) to this path; strict payload validation (missing/non-int fail, no silent 0)')
    ap.add_argument('--windows', default='3,5,10', help='continuous window sizes in seconds (comma separated)')
    ap.add_argument('--cut', action='append', type=int, default=None,
                    help='manual session boundary: record index of next session (repeatable; single-file only)')
    ap.add_argument('--top', type=int, default=12, help='top N rows kept in markdown summaries')
    return ap.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    inputs = args.inputs
    windows = [int(x) for x in args.windows.split(',') if x.strip()]
    report = run(inputs, manifest_path=args.manifest, meta_path=args.meta,
                 use_manifest=not args.no_manifest, windows=windows, top_n=args.top,
                 manual_cuts=args.cut)
    if args.replay:
        diag = {}
        try:
            replay = build_replay(inputs, manifest_path=args.manifest, use_manifest=not args.no_manifest,
                                  meta_path=args.meta, diagnostics=diag, manual_cuts=args.cut)
        except ReplayPayloadError as exc:
            print(f'replay validation failed: {exc}', file=sys.stderr)
            return 2
        rpath = Path(args.replay)
        rpath.parent.mkdir(parents=True, exist_ok=True)
        rpath.write_text(json.dumps(replay, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
        print(f'wrote {rpath} ({sum(len(x["events"]) for x in replay)} events / {len(replay)} sessions)')
        print('replay payload check: '
              f"tick frames={(diag.get('tickPayloadFields', 0) // 10)} "
              f"(int={diag.get('tickPayloadInts', 0)}, explicitZero={diag.get('tickPayloadExplicitZero', 0)}, "
              f"fields={diag.get('tickPayloadFields', 0)}), tickEvents={diag.get('tickEvents', 0)}; "
              f"signals={diag.get('signalEvents', 0)} "
              f"(int={diag.get('signalPayloadInts', 0)}, explicitZero={diag.get('signalPayloadExplicitZero', 0)}, "
              f"fields={diag.get('signalPayloadFields', 0)}); missing/non-int=0 (fail-closed); "
              f"otherSendKinds={dict(sorted(diag.get('otherSendKinds', {}).items()))}; "
              f"ticksWithoutReplayPackets={diag.get('ticksWithoutReplayPackets', 0)}")
    if args.out:
        out = Path(args.out)
        out.mkdir(parents=True, exist_ok=True)
        (out / 'report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
        (out / 'REPORT.md').write_text(render_markdown(report, top_n=args.top), encoding='utf-8')
        print(f'wrote {out / "report.json"} and {out / "REPORT.md"}')
    else:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


if __name__ == '__main__':
    sys.exit(main())
