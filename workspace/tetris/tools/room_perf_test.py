#!/usr/bin/env python3
"""Synthetic, name-free regression tests for tools/room_perf.py.

全部在内存里构造 .gia 字节，不读设备日志、不写文件；覆盖：
- f3 回退 + 回退前无时间戳记录归下一局；untimed 帧负载归属
- 缺 f6 不补 0、仅有记录无帧的秒、均值只用 recorded
- varint head 链 / 末 varint 与直接节点区分（不把 #269 前缀全算成循环节点）
- 触发事件分类（timer / signal / entity_created）与 SETTLE 两个监听器
- 4 包（60–63）完整/不完整、64 额外包不污染 version 分组、roster 复用
- 3/5/10s 连续窗 strict vs wallclock（空秒/未记录秒不补 0）
- 同秒多 tick 重复瞬间、f22 首 30 秒、多局/未结算片段、指纹缺失（f22-only）
- manifest 覆盖/SHA 校验
"""
import copy
import hashlib
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import room_perf as rp

CLK, LOB, RUN, SET = 1073741828, 1073741827, 1073741826, 1073741825
BUILD_LINE = 'build v6.90 · 12-15 17:16 a8ad24de fp=353f9c03 modules=71'


# ---------------------------------------------------------------------------
# 合成 .gia 编码（只实现 gia_log.record / frames_of 需要的字段）
# ---------------------------------------------------------------------------

def vint(n):
    out = bytearray()
    while True:
        b = n & 0x7f
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            break
    return bytes(out)


def fld(num, wire, payload=b''):
    tag = bytes(vint((num << 3) | wire))
    if wire == 2:
        return tag + vint(len(payload)) + payload
    if wire == 0:
        return tag + vint(payload)
    raise ValueError(wire)


def ld(num, payload):
    return fld(num, 2, payload)


def vi(num, val):
    return fld(num, 0, val)


def param(index, typ, value):
    """同 gia_log.decode_param 的 wire：type3 int（0 用空 wire2）、type6 str、type1 Entity、type2 GUID。"""
    inner = vi(1, typ)
    want = typ + 10
    if typ == 3:
        if value in (0, '', None):
            inner += ld(want, b'')
        else:
            inner += vi(want, int(value))
    elif typ == 6:
        inner += ld(want, ld(1, str(value).encode('utf-8')))
    elif typ in (1, 2):
        inner += vi(want, int(value) if value not in ('', None) else 0)
    else:
        raise ValueError(f'unsupported test param type {typ}')
    return (vi(1, index) if index else b'') + ld(2, inner)


def frame(chain, load=None, ins=None, outs=None):
    b = ld(1, b''.join(vint(v) for v in chain))
    if load is not None:
        b += vi(6, load)
    for idx, typ, val in (ins or []):
        b += ld(4, param(idx, typ, val))
    for idx, typ, val in (outs or []):
        b += ld(5, param(idx, typ, val))
    return ld(1, b)


def record(sec=None, graph=None, frames=None, f22=None, f23=None):
    b = b''
    if sec is not None:
        b += vi(3, sec)
    if graph is not None:
        b += ld(7, vi(2, graph))
    if frames is not None:
        b += ld(21, b''.join(frames))
    for text in (f22 if isinstance(f22, list) else ([f22] if f22 else [])):
        b += ld(22, ld(2, text.encode('utf-8')))
    for text in (f23 if isinstance(f23, list) else ([f23] if f23 else [])):
        b += ld(23, ld(2, text.encode('utf-8')))
    return b


def gia_bytes(records):
    """body = 重复 (field1 wire2, length, record_raw)；无 4/8 字节总长头。"""
    return b''.join(vint(10) + vint(len(r)) + r for r in records)


def raw_of(records):
    return rp.log_raw_bytes(gia_bytes(records))


def timer_frame(graph, name, load=2):
    root = 1 if graph == LOB else 5
    return frame([root], load=load,
                 outs=[(0, 1, 1), (1, 2, 1094713345), (2, 6, name)])


def signal_frames(graph, kind, from_=1, seq=10, a=0, b=0, c=0, d=0, e=0, f=0, g=0,
                  load=1, body_head=(195,), body_load=20):
    if graph == LOB:
        root = 21
    elif graph == RUN:
        root = 1
    else:
        root = 41 if kind == 'seat' else 59
    if graph == SET:
        if kind == 'seat':
            outs = [(0, 1, 1), (1, 2, 1094713345), (2, 1, 1), (3, 3, a)]
        else:
            outs = [(0, 1, 1), (1, 2, 1094713345), (2, 1, 1), (3, 3, a), (4, 3, b), (5, 3, c)]
    else:
        outs = [(0, 1, 1), (1, 2, 1094713345), (2, 1, 1), (3, 3, from_), (4, 3, seq),
                (5, 3, kind), (6, 3, a), (7, 3, b), (8, 3, c), (9, 3, d), (10, 3, e),
                (11, 3, f), (12, 3, g)]
    frs = [frame([root], load=load, outs=outs)]
    if body_head:
        frs.append(frame(list(body_head), load=body_load))
    return frs


def send_frame(target, payload, load=10, head=(426,)):
    ins = [(0, 1, target)] + [(i + 1, 3, ('' if v == 0 else v)) for i, v in enumerate(payload)]
    return frame(list(head), load=load, ins=ins)


def param_missing_value(index, typ=3):
    """参数存在、type 存在，但值字段缺失：decode_param 返回 '?'（与显式零 '' 不同）。"""
    return (vi(1, index) if index else b'') + ld(2, vi(1, typ))


def raw_frame(chain, load=None, ins_parts=None, outs_parts=None):
    """用已编码的 param bytes 拼 frame，便于构造缺失/非整数异常样本。"""
    b = ld(1, b''.join(vint(v) for v in chain))
    if load is not None:
        b += vi(6, load)
    for p in (ins_parts or []):
        b += ld(4, p)
    for p in (outs_parts or []):
        b += ld(5, p)
    return ld(1, b)


def send_frame_custom(target, payload, overrides=None, head=(426,), load=10):
    """同 send_frame，但可替换某个 payload 参数（缺失值/非整数）。"""
    overrides = overrides or {}
    parts = [param(0, 1, target)]
    for i, v in enumerate(payload):
        idx = i + 1
        parts.append(overrides[idx] if idx in overrides else param(idx, 3, '' if v == 0 else v))
    return raw_frame(list(head), load=load, ins_parts=parts)


def listener_frame_custom(root, payload, overrides=None, indices=None, load=1):
    """A 监听信号 frame0；payload 10 ints（from,seq,kind,a..g），可删/替换输出。"""
    overrides = overrides or {}
    indices = list(range(3, 13)) if indices is None else list(indices)
    parts = [param(0, 1, 1), param(1, 2, 1094713345), param(2, 1, 1)]
    for idx in indices:
        j = idx - 3
        v = payload[j] if 0 <= j < len(payload) else 0
        parts.append(overrides[idx] if idx in overrides else param(idx, 3, '' if v == 0 else v))
    return raw_frame([root], load=load, outs_parts=parts)


def roster_packets(version, size=2, playing=0, ids=(1, 5), meta_b=0):
    counts = (size << 17) | (playing << 8)
    memb = 0
    for i, pid in enumerate(ids):
        memb |= pid << (7 * i)
    return {
        60: [0, 0, 60, version, meta_b, counts, 0, 0, 0, 0],
        61: [0, 0, 61, version, 0, 0, 0, 0, 0, 0],
        62: [0, 0, 62, version, memb, 0, 0, 0, 0, 0],
        63: [0, 0, 63, version, 0, 0, 0, 0, 0, 0],
    }


def tick_frames(version, entities=(2, 4), body_load=100, include=(60, 61, 62, 63),
                extra_sends=None):
    frs = [timer_frame(CLK, 'tetris_room_tick', load=2), frame([270], load=body_load)]
    packets = roster_packets(version)
    for target in entities:
        for k in include:
            frs.append(send_frame(target, packets[k], load=10))
    for target, payload in (extra_sends or []):
        frs.append(send_frame(target, payload, load=5))
    return frs


def pure_rows(loads_by_sec):
    """给 window_stats 用：{sec: load|None}。"""
    rows = []
    for sec, load in sorted(loads_by_sec.items()):
        rows.append({'sec': sec, 'load': load, 'hasRecordedF6': load is not None,
                     'frames': 1 if load is not None else 1, 'recordedFrames': 1 if load is not None else 0,
                     'missingFrames': 0 if load is not None else 2, 'records': 1,
                     'byGraph': {}, 'missingFrames': 0 if load is not None else 2})
    return rows


def decoded(frames):
    """把构造的 frame 字节转成 gia.frames_of 的 (head, ins, outs, load) 元组。"""
    return rp.gia.frames_of(b''.join(frames))


# ---------------------------------------------------------------------------
# 1) head 链 / 末 varint / 直接节点 / kind
# ---------------------------------------------------------------------------

class HeadAttributionTest(unittest.TestCase):
    def test_last_varint_and_direct_node_are_separated(self):
        frames = [
            timer_frame(CLK, 'tetris_room_tick', load=2),   # head [5] direct, load 2
            frame([269, 4], load=3),                         # loop step 4
            frame([269, 5], load=4),                         # loop step 5
            frame([270], load=5),                            # direct node 270
            frame([4], load=7),                              # direct node 4 (Start Timer)
            frame([87, 4], load=6),                          # loop 87 step 4
            frame([269, 4], load=None),                      # missing f6
        ]
        raw = raw_of([
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=frames, f22='room-tick'),
        ])
        meta = {CLK: {'name': '_GSTS_room_tick', 'node_count': 7, 'nodes': {
            4: {'api': 'Start Timer', 'kind': 'SysCall'},
            5: {'api': 'When Timer Is Triggered', 'kind': 'SysCall'},
            87: {'api': 'Finite Loop', 'kind': 'SysCall'},
            269: {'api': 'Finite Loop', 'kind': 'SysCall'},
            270: {'api': 'Subtraction', 'kind': 'SysCall'},
        }}}
        log = rp.analyze_log('synthetic_head.gia', raw, meta=meta)
        s = log['sessions'][0]
        t = s['totals']
        self.assertEqual((t['frames'], t['recordedFrames'], t['missingFrames'], t['load']), (7, 6, 1, 27))

        chains = {tuple(c['chain']): c for c in s['chains']}
        self.assertEqual(chains[(269, 4)]['root'], 269)
        self.assertEqual(chains[(269, 4)]['leaf'], 4)
        self.assertEqual(chains[(269, 4)]['form'], 'loopStep')
        self.assertEqual(chains[(269, 4)]['kind'], 'LoopStep')
        self.assertEqual(chains[(269, 4)]['api'], 'Finite Loop')
        self.assertEqual((chains[(269, 4)]['frames'], chains[(269, 4)]['recordedFrames'],
                          chains[(269, 4)]['missingFrames'], chains[(269, 4)]['load']), (2, 1, 1, 3))
        self.assertAlmostEqual(chains[(269, 4)]['mean'], 3.0)
        self.assertEqual(chains[(4,)]['form'], 'direct')
        self.assertEqual(chains[(4,)]['kind'], 'SysCall')
        self.assertEqual(chains[(4,)]['api'], 'Start Timer')

        # root 269 = 3+4+0 = 7（不把 270/4 的直接帧算进来）
        roots = {(r['graph'], r['root']): r for r in s['byRoot']}
        self.assertEqual(roots[('CLOCK', 269)]['load'], 7)
        self.assertEqual(roots[('CLOCK', 269)]['frames'], 3)
        self.assertEqual(roots[('CLOCK', 270)]['load'], 5)
        self.assertEqual(roots[('CLOCK', 87)]['load'], 6)
        self.assertEqual(roots[('CLOCK', 4)]['load'], 7)

        # byNode 只有单 varint 直接帧，不含循环节点 269
        nodes = {n['nodeId']: n for n in s['byNode']}
        self.assertEqual(set(nodes), {5, 270, 4})
        self.assertEqual(nodes[4]['load'], 7)
        self.assertEqual(nodes[270]['load'], 5)

        # byLeaf：last varint=4 同时有 loopStep(3+6) 与 direct(7)，forms 分开且合计 16
        leaf4 = [x for x in s['byLeaf'] if x['leaf'] == 4][0]
        self.assertEqual(set(leaf4['forms']), {'direct', 'loopStep'})
        self.assertEqual(leaf4['forms']['loopStep']['load'], 9)
        self.assertEqual(leaf4['forms']['direct']['load'], 7)
        self.assertEqual(leaf4['load'], 16)
        self.assertEqual(leaf4['roots'], [4, 87, 269])
        self.assertIn('mixed', leaf4['kind'])
        # leaf=5 只有 loopStep（[269,5]），没有 direct；leaf=270 是 direct
        leaf5 = [x for x in s['byLeaf'] if x['leaf'] == 5][0]
        self.assertEqual(set(leaf5['forms']), {'direct', 'loopStep'})
        self.assertEqual(leaf5['forms']['direct']['load'], 2)   # 主图 node5 timer
        self.assertEqual(leaf5['forms']['loopStep']['load'], 4)  # [269,5]
        self.assertEqual(leaf5['load'], 6)

        # 各图分 kind：LoopStep 13 (3+4+6+0)；SysCall 14 (2+5+7)
        kinds = s['byGraphKind']['CLOCK']
        self.assertEqual(kinds['LoopStep']['load'], 13)
        self.assertEqual(kinds['LoopStep']['frames'], 4)
        self.assertEqual(kinds['LoopStep']['missingFrames'], 1)
        self.assertEqual(kinds['SysCall']['load'], 14)
        self.assertEqual(kinds['SysCall']['frames'], 3)
        self.assertEqual(kinds['SysCall']['recordedFrames'], 3)

        # meta 映射自检
        mc = s['metaCheck']
        self.assertTrue(mc['metaLoaded'])
        self.assertEqual(mc['unmappedDirectFrames'], 0)
        self.assertEqual(mc['unmappedLoopRoots'], 0)

    def test_without_meta_falls_back_to_shape_kind(self):
        frames = [timer_frame(CLK, 'tetris_room_tick', load=2), frame([269, 4], load=3), frame([270], load=5)]
        raw = raw_of([
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=frames, f22='room-tick'),
        ])
        s = rp.analyze_log('synthetic_nometa.gia', raw, meta=None)['sessions'][0]
        kinds = s['byGraphKind']['CLOCK']
        self.assertEqual(kinds['LoopStep']['load'], 3)
        self.assertEqual(kinds['DirectNode']['load'], 7)
        self.assertFalse(s['metaCheck']['metaLoaded'])


# ---------------------------------------------------------------------------
# 2) 缺 f6 不补 0 / 逐秒 / 均值
# ---------------------------------------------------------------------------

class MissingF6Test(unittest.TestCase):
    def test_missing_f6_never_zero_and_mean_uses_recorded(self):
        records = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            # s2: timer 4 + a missing frame → load 4, recorded 1, missing 1; mean=4.0 (not 2.0)
            record(sec=2, graph=CLK, f22='room-tick', frames=[
                timer_frame(CLK, 'tetris_room_tick', load=4), frame([270], load=None)]),
            # s3: 全缺 f6 → load None，不是 0
            record(sec=3, graph=CLK, f22='room-tick', frames=[
                timer_frame(CLK, 'tetris_room_tick', load=None), frame([270], load=None)]),
            # s4: 只有 f23，无帧 → load None
            record(sec=4, f23='room resync'),
            # s5: 10
            record(sec=5, graph=CLK, f22='room-tick', frames=[
                timer_frame(CLK, 'tetris_room_tick', load=10), frame([270], load=None)]),
        ]
        s = rp.analyze_log('synthetic_missing.gia', raw_of(records))['sessions'][0]
        tot = s['totals']
        self.assertEqual((tot['load'], tot['recordedFrames'], tot['missingFrames'], tot['frames']), (14, 2, 4, 6))
        self.assertEqual(tot['missingShare'], 66.67)
        rows = {r['sec']: r for r in s['bySecond']}
        self.assertEqual((rows[2]['load'], rows[2]['recordedFrames'], rows[2]['missingFrames']), (4, 1, 1))
        self.assertTrue(rows[2]['hasRecordedF6'])
        self.assertIsNone(rows[3]['load'])
        self.assertFalse(rows[3]['hasRecordedF6'])
        self.assertEqual((rows[3]['frames'], rows[3]['missingFrames'], rows[3]['recordedFrames']), (2, 2, 0))
        self.assertIsNone(rows[3]['byGraph']['CLOCK']['load'])
        self.assertIsNone(rows[4]['load'])
        self.assertEqual((rows[4]['frames'], rows[4]['records']), (0, 1))
        self.assertEqual(rows[5]['load'], 10)
        g = s['byGraph']['CLOCK']
        self.assertEqual(g['load'], 14)
        self.assertAlmostEqual(g['mean'], 7.0)   # 14 / 2 recorded
        self.assertEqual(g['missingFrames'], 4)
        # 缺 f6 的秒不进入 strict 窗；墙钟窗只作下界并标 complete=false
        w = s['windows']['3']['strict']
        self.assertEqual(w['count'], 0)
        wc = s['windows']['3']['wallclock']['top'][0]
        self.assertFalse(wc['complete'])
        self.assertGreaterEqual(wc['emptySeconds'] + wc['unrecordedSeconds'], 1)

    def test_window_stats_strict_vs_wallclock(self):
        rows = pure_rows({1: 10, 2: 20, 3: 30, 5: 50, 6: None})
        w = rp.window_stats(rows, [3])['3']
        self.assertEqual(w['strict']['count'], 1)
        self.assertEqual(w['strict']['max'], {'startSec': 1, 'endSec': 3, 'load': 60, 'coveredSeconds': 3})
        top = w['wallclock']['top']
        self.assertEqual((top[0]['startSec'], top[0]['load']), (3, 80))
        self.assertEqual((top[0]['observedSeconds'], top[0]['emptySeconds'], top[0]['unrecordedSeconds']), (2, 1, 0))
        self.assertFalse(top[0]['complete'])
        self.assertEqual(w['wallclock']['count'], 4)   # hi=6,w=3 → start=1..4
        # start=4: s4 无行(empty)、s5=50(observed)、s6 全缺 f6(unrecorded)；不补 0
        w4 = [x for x in w['wallclock']['top'] if x['startSec'] == 4][0]
        self.assertEqual((w4['load'], w4['observedSeconds'], w4['emptySeconds'], w4['unrecordedSeconds']), (50, 1, 1, 1))
        self.assertFalse(w4['complete'])
        # 5s 窗无严格完整窗（秒 4 缺）
        w5 = rp.window_stats(rows, [5])['5']
        self.assertEqual(w5['strict']['count'], 0)
        self.assertIsNone(w5['strict']['max'])


# ---------------------------------------------------------------------------
# 3) 切局：f3 回退 + 无时间戳记录归下一局
# ---------------------------------------------------------------------------

class SessionSplitTest(unittest.TestCase):
    def test_session_cuts_moves_untimed_records_to_next_session(self):
        self.assertEqual(rp.session_cuts([None, 5, 6, None, None, 2, 3, None, 1])[0], [3, 7])
        self.assertEqual(list(rp.session_cuts([4, 5, 6, 7])[0]), [])
        cuts, moves = rp.session_cuts([10, 11, None, None, 1, 2])
        self.assertEqual(cuts, [2])          # reset at rec4 → walk back over rec2,3
        self.assertEqual(moves[0]['resetAt'], 4)
        self.assertEqual(moves[0]['cut'], 2)

    def test_untimed_frames_belong_to_next_session(self):
        # rec0..2 = session0(s5,6); rec3..6 = session1（rec3/4 无时间戳，rec5 s2、rec6 s3 回退后）
        records = [
            record(sec=None, graph=CLK, frames=[timer_frame(CLK, 'tetris_room_tick', load=4)], f22='room-tick'),
            record(sec=5, graph=CLK, frames=[timer_frame(CLK, 'tetris_room_tick', load=5)], f22='room-tick'),
            record(sec=6, graph=CLK, frames=[timer_frame(CLK, 'tetris_room_tick', load=6)], f22='room-tick'),
            record(sec=None, graph=CLK, frames=[timer_frame(CLK, 'tetris_room_tick', load=7), frame([270], load=3)], f22='room-tick'),
            record(sec=None, graph=SET, f22='tetris-boot'),
            record(sec=2, graph=SET, f22='tetris-boot'),
            record(sec=2, graph=CLK, f22='room-boot'),
            record(sec=3, graph=CLK, f22='room-tick',
                   frames=[timer_frame(CLK, 'tetris_room_tick', load=8), frame([270], load=1)]),
        ]
        log = rp.analyze_log('synthetic_split.gia', raw_of(records))
        self.assertEqual(log['sessionsCount'], 2)
        self.assertEqual(log['cuts'], [3])
        s0, s1 = log['sessions']
        self.assertEqual((s0['records']['start'], s0['records']['end']), (0, 2))
        self.assertEqual((s1['records']['start'], s1['records']['end']), (3, 7))
        # rec3 的 untimed 10 load 必须归 S1，不归 S0
        self.assertEqual(s0['totals']['load'], 15)
        self.assertEqual(s1['totals']['load'], 10 + 9)
        self.assertEqual(s1['totals']['frames'], 4)
        # 无时间戳帧不产生 f3 秒行；S1 的 f3 只有 2、3
        self.assertEqual([r['sec'] for r in s0['bySecond']], [5, 6])
        self.assertEqual([r['sec'] for r in s1['bySecond']], [2, 3])
        self.assertEqual([r['sec'] for r in s1['bySecond']][1], 3)
        # 手工 --cut 等价
        log2 = rp.analyze_log('synthetic_split.gia', raw_of(records), manual_cuts=[3])
        self.assertEqual(log2['cuts'], [3])
        self.assertEqual(log2['sessions'][1]['totals']['load'], 19)


# ---------------------------------------------------------------------------
# 4) 触发事件分类
# ---------------------------------------------------------------------------

class TriggerTest(unittest.TestCase):
    def test_trigger_classification(self):
        cases = [
            (CLK, timer_frame(CLK, 'tetris_room_tick', 2), ('timer', 'tetris_room_tick')),
            (CLK, timer_frame(CLK, 'tetris_room_boot', 2), ('timer', 'tetris_room_boot')),
            (LOB, timer_frame(LOB, 'tetris_seat_stamp', 2), ('timer', 'tetris_seat_stamp')),
            (SET, timer_frame(SET, 'tetris_grace', 2), ('timer', 'tetris_grace')),
            (CLK, frame([1], load=1, outs=[(0, 1, 1), (1, 2, 1094713345)]), ('event', 'entity_created')),
            (SET, frame([1], load=1, outs=[(0, 1, 1), (1, 2, 1094713345)]), ('event', 'entity_created')),
        ]
        for graph, fr, expect in cases:
            self.assertEqual(rp.classify_trigger(graph, decoded([fr])), expect)
        # signal frames: classifier only看首帧
        self.assertEqual(rp.classify_trigger(LOB, decoded(signal_frames(LOB, 58, from_=1, seq=9, a=2))),
                         ('signal', '58'))
        self.assertEqual(rp.classify_trigger(RUN, decoded(signal_frames(RUN, 59, from_=5, seq=8))),
                         ('signal', '59'))
        self.assertEqual(rp.classify_trigger(LOB, decoded(signal_frames(LOB, 41, from_=1, seq=2))),
                         ('signal', '41'))
        seat = signal_frames(SET, 'seat', a=5)
        self.assertEqual(rp.classify_trigger(SET, decoded(seat)), ('signal', 'seat:5'))
        ach = signal_frames(SET, 'ach', a=98, b=1, c=5)
        self.assertEqual(rp.classify_trigger(SET, decoded(ach)), ('signal', 'ach:98:1:5'))
        self.assertEqual(rp.trigger_key(('timer', 'tetris_room_tick')), 'timer:tetris_room_tick')
        self.assertEqual(rp.trigger_key(('signal', '58')), 'signal:58')
        self.assertEqual(rp.trigger_key(('event', 'entity_created')), 'event:entity_created')

    def test_extract_sends_includes_targeted_64_with_nonzero_from(self):
        frs = tick_frames(5, extra_sends=[(2, [1, 0, 64, 7, 1, 0, 1, 20, 1, 5])])
        sends = rp.extract_sends(decoded(frs))
        kinds = [s['kind'] for s in sends]
        self.assertEqual(kinds.count(60), 2)
        self.assertEqual(kinds.count(64), 1)
        s64 = [s for s in sends if s['kind'] == 64][0]
        self.assertEqual(s64['pkt'], [1, 0, 64, 7, 1, 0, 1, 20, 1, 5])
        self.assertEqual(s64['entity'], 2)


# ---------------------------------------------------------------------------
# 5) 4 包：完整/不完整 / 64 不污染 version / 场景 & 首30秒 & 重复瞬间
# ---------------------------------------------------------------------------

class SnapshotTickTest(unittest.TestCase):
    def _log(self):
        records = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, f22=['room-tick']),
            record(sec=2, graph=CLK, frames=tick_frames(1)),
            record(sec=2, f22=['room-tick']),
            record(sec=2, graph=CLK, frames=tick_frames(2, extra_sends=[
                (2, [1, 0, 64, 7, 1, 0, 1, 20, 1, 5])])),   # 64 from=1，且 version 位=7
            record(sec=2, graph=LOB, frames=signal_frames(LOB, 58, from_=1, seq=23, a=2,
                                                          body_head=(195,), body_load=20)),
            record(sec=2, graph=RUN, frames=signal_frames(RUN, 58, from_=1, seq=23, a=2,
                                                          body_head=(15,), body_load=5)),
            record(sec=2, graph=LOB, frames=signal_frames(LOB, 59, from_=5, seq=24,
                                                          body_head=(195,), body_load=10)),
            record(sec=3, f23='room open members=2'),
            record(sec=3, f23='session screen=room.team'),
            record(sec=3, f23='room frame v=10 stage=1 match=1 round=1 mode=0 players=1,5 readyMask=0 left=30 members=2'),
            record(sec=3, graph=LOB, frames=signal_frames(LOB, 45, from_=1, seq=30, a=1, b=5, c=0, d=0, e=1,
                                                          body_head=(195,), body_load=4)),
            record(sec=3, graph=RUN, frames=signal_frames(RUN, 45, from_=1, seq=30, a=1, b=5, c=0, d=0, e=1,
                                                          body_head=(15,), body_load=2)),
            record(sec=3, graph=CLK, frames=tick_frames(3)),
            record(sec=3, graph=SET, f22='tetris-grace-victory'),
            record(sec=3, f22='room-tick'),
        ]
        return rp.analyze_log('synthetic_tick.gia', raw_of(records))['sessions'][0]

    def test_totals_triggers_burst_first30(self):
        s = self._log()
        tot = s['totals']
        self.assertEqual((tot['load'], tot['frames'], tot['missingFrames']), (597, 41, 0))
        self.assertEqual(tot['missingShare'], 0)
        by_g = s['byGraph']
        self.assertEqual({g: by_g[g]['load'] for g in ('CLOCK', 'LOBBY', 'RUN')},
                         {'CLOCK': 551, 'LOBBY': 37, 'RUN': 9})
        trig = {(t['graph'], t['trigger']): t['load'] for t in s['byTrigger']}
        self.assertEqual(trig[('CLOCK', 'timer:tetris_room_tick')], 551)
        self.assertEqual(trig[('LOBBY', 'signal:58')], 21)
        self.assertEqual(trig[('LOBBY', 'signal:59')], 11)
        self.assertEqual(trig[('LOBBY', 'signal:45')], 5)
        self.assertEqual(trig[('RUN', 'signal:58')], 6)
        self.assertEqual(trig[('RUN', 'signal:45')], 3)
        # 每秒：s2 有 2 tick；s3 有 1 tick
        rows = {r['sec']: r for r in s['bySecond']}
        self.assertEqual(rows[2]['tickRecords'], 2)
        self.assertEqual(rows[3]['tickRecords'], 1)
        self.assertEqual(rows[2]['load'], 182 + 187 + 21 + 6 + 11)
        self.assertEqual(rows[3]['load'], 5 + 3 + 182)
        self.assertEqual(s['peaks']['total']['sec'], 2)
        self.assertEqual(s['peaks']['total']['load'], 407)
        # 重复瞬间：同秒多 tick 只 s2；f22 与 f21 秒集合一致
        rm = s['repeatedMoments']
        self.assertEqual([(b['sec'], b['ticks']) for b in rm['tickBurstSeconds']], [(2, 2)])
        self.assertEqual(rm['tickBurstSummary']['maxTicksInOneSecond'], 2)
        self.assertEqual(rm['tickBurstSummary']['totalTicks'], 3)
        self.assertEqual(rm['tickBurstSummary']['f22RoomTicks'], 3)
        self.assertEqual(rm['tickBurstSummary']['f22TickMismatchSeconds'], [])
        self.assertEqual(rm['f22SameSecondRepeats']['room-tick']['maxPerSec'], 2)
        self.assertGreaterEqual(rm['sameShapeRepeatCount'], 1)
        # f22 首 30 秒
        f30 = s['first30s']
        self.assertEqual(f30['boot']['roomBootRec'], 1)
        self.assertEqual(f30['boot']['roomBootSec'], 1)
        self.assertTrue(f30['preBoot']['ok'])
        self.assertEqual(f30['preBoot']['f22RoomTicks'], 0)
        self.assertEqual(f30['window']['startSec'], 1)
        self.assertEqual(f30['window']['f22RoomTicks'], 3)
        self.assertEqual(f30['window']['sameSecondTickBursts'], [{'sec': 2, 'ticks': 2}])
        self.assertTrue(f30['f22VsF21']['sameCount'])
        self.assertTrue(f30['f22VsF21']['sameSecondSet'])
        self.assertEqual(f30['f22VsF21']['mismatchSeconds'], [])
        self.assertIn('tetris-grace-victory', [m['text'] for m in f30['window']['phaseMarkers']])

    def test_snapshot4_complete_64_not_version(self):
        s = self._log()
        x = s['snapshot4']
        self.assertEqual(x['recordsWithSends'], 3)
        self.assertEqual(x['ticksWithFrames'], 3)
        self.assertEqual(x['full4Records'], 3)
        self.assertEqual(x['incompleteOrDisagreeRecords'], 0)
        self.assertEqual(x['publications'], 3)
        self.assertEqual(x['publicationRosters'], {'1,5 / 0': 3})
        self.assertEqual(dict(x['extrasByKind']), {'64': 1})
        self.assertEqual(x['ticksWithExtras'], 1)
        self.assertEqual({k: v['frames'] for k, v in x['sendFramesByKind'].items()},
                         {'60': 6, '61': 6, '62': 6, '63': 6, '64': 1})
        self.assertEqual(x['sendFramesTotal']['frames'], 25)
        self.assertEqual(x['sendFramesTotal']['load'], 245)
        self.assertAlmostEqual(x['sendFramesTotal']['shareOfTotalLoad'], 41.04, places=2)
        self.assertEqual(x['full4']['full4TickRecordLoad'], 551)
        self.assertAlmostEqual(x['full4']['full4TickRecordShareOfTotalLoad'], 92.3, places=1)
        self.assertEqual(x['full4']['secondsContainingFull4'], 2)
        self.assertEqual(x['full4']['full4SecondLoad'], 597)
        self.assertEqual(x['full4']['full4SecondShareOfTotalLoad'], 100.0)
        # 60–63 的 shareWithinSendFrames / shareOfTotalLoad 已给出
        self.assertEqual(x['sendFramesByKind']['60']['shareWithinSendFrames'], 24.49)
        self.assertEqual(x['sendFramesByKind']['60']['shareOfTotalLoad'], 10.05)

    def test_scenarios_and_games(self):
        s = self._log()
        sc = s['scenarios']['byScenario']
        self.assertEqual(set(sc), {'idle_menu', 'room_lobby'})
        self.assertEqual(sc['idle_menu']['load'], 182 + 187 + 21 + 6 + 11)
        self.assertEqual(sc['room_lobby']['load'], 5 + 3 + 182)
        self.assertEqual(sc['room_lobby']['tickRecords'], 1)
        self.assertEqual(sc['room_lobby']['ackEvents'], 0)
        self.assertEqual(sc['idle_menu']['tickRecords'], 2)
        # 场景分段（记录号）覆盖全部记录且不重叠
        segs = s['scenarios']['segments']
        self.assertEqual(segs[0]['scenario'], 'boot')
        self.assertEqual(segs[-1]['scenario'], 'room_lobby')
        for seg in segs:
            self.assertIsNotNone(seg['secStart'])
            self.assertIsNotNone(seg['secEnd'])
        self.assertEqual(sum(x['load'] for x in segs), 597)
        # 多局/未结算：1 次 victory + 末尾 f22 room-tick → 2 段，最后一段未完
        self.assertEqual(len(s['games']), 2)
        self.assertTrue(s['games'][0]['endedByVictory'])
        self.assertFalse(s['games'][1]['endedByVictory'])
        self.assertTrue(s['openEnded'])

    def test_incomplete_4pack_detected(self):
        frs = [timer_frame(CLK, 'tetris_room_tick', load=2)]
        packets = roster_packets(7)
        for target, kinds in ((2, (60, 61, 62, 63)), (4, (60, 61, 62))):
            for k in kinds:
                frs.append(send_frame(target, packets[k], load=10))
        records = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=frs, f22='room-tick'),
        ]
        s = rp.analyze_log('synthetic_bad4.gia', raw_of(records))['sessions'][0]
        x = s['snapshot4']
        self.assertEqual(x['ticksWithFrames'], 1)
        self.assertEqual(x['full4Records'], 0)
        self.assertEqual(x['incompleteOrDisagreeRecords'], 1)
        self.assertEqual(x['publications'], 0)
        self.assertEqual(x['incompleteExamples'][0]['recipients'], {'2': [60, 61, 62, 63], '4': [60, 61, 62]})
        self.assertIn('4 包不完整/不一致记录 1 条', '；'.join(s['notes']))

    def test_roster_disagreement_detected(self):
        frs = [timer_frame(CLK, 'tetris_room_tick', load=2)]
        p1 = roster_packets(3, playing=0, ids=(1, 5))
        p2 = roster_packets(3, playing=1, ids=(1, 5))   # 计数不同 → roster 不一致
        for k in (60, 61, 62, 63):
            frs.append(send_frame(2, p1[k], load=10))
            frs.append(send_frame(4, p2[k], load=10))
        records = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=frs, f22='room-tick'),
        ]
        s = rp.analyze_log('synthetic_disagree.gia', raw_of(records))['sessions'][0]
        x = s['snapshot4']
        self.assertEqual(x['full4Records'], 0)
        self.assertEqual(x['incompleteOrDisagreeRecords'], 1)
        self.assertEqual(x['incompleteExamples'][0]['version'], 3)


# ---------------------------------------------------------------------------
# 5.5) 场景×秒守恒：同一秒跨场景不重复计入
# ---------------------------------------------------------------------------

class ScenarioPerSecondConservationTest(unittest.TestCase):
    def test_cross_scenario_same_second_is_not_double_counted(self):
        records = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            # s2 前半段仍是 idle_menu：LOBBY signal58（1+20=21） + 第1个 tick（2+100+8*10=182）
            record(sec=2, graph=LOB, frames=signal_frames(LOB, 58, from_=1, seq=2, a=1,
                                                          body_head=(195,), body_load=20)),
            record(sec=2, graph=CLK, frames=tick_frames(1, body_load=100), f22='room-tick'),
            # s2 同秒内进入房间：随后记录归 room_lobby
            record(sec=2, f23='room open members=2'),
            record(sec=2, f23='session screen=room.team'),
            record(sec=2, f23='room frame v=2 stage=1 match=1 round=1 mode=0 players=1,5 readyMask=0 left=30 members=2'),
            record(sec=2, graph=LOB, frames=signal_frames(LOB, 45, from_=1, seq=3, a=1, b=5, e=1,
                                                          body_head=(195,), body_load=4)),      # 5
            record(sec=2, graph=CLK, frames=tick_frames(2, body_load=50), f22='room-tick'),       # 132
            record(sec=2, graph=LOB, frames=signal_frames(LOB, 59, from_=5, seq=4,
                                                          body_head=(195,), body_load=10)),     # 11
            record(sec=2, graph=SET, f22='tetris-grace-victory'),
        ]
        s = rp.analyze_log('synthetic_scenario_sec.gia', raw_of(records))['sessions'][0]
        rows = {r['sec']: r for r in s['bySecond']}
        self.assertEqual(rows[2]['load'], 351)
        sc = s['scenarios']['byScenario']
        self.assertEqual(set(sc), {'idle_menu', 'room_lobby'})
        idle, room = sc['idle_menu'], sc['room_lobby']
        self.assertEqual((idle['load'], room['load']), (203, 148))
        self.assertEqual(idle['perSecond']['activeSeconds'], 1)
        self.assertEqual(room['perSecond']['activeSeconds'], 1)
        # 旧口径会把整秒 351 同时给两个场景；新口径各自只算自己的帧
        self.assertEqual(idle['perSecond']['bySecond'], [
            {'sec': 2, 'load': 203, 'frames': idle['frames'], 'recordedFrames': idle['recordedFrames'],
             'missingFrames': idle['missingFrames']}])
        self.assertEqual(room['perSecond']['bySecond'], [
            {'sec': 2, 'load': 148, 'frames': room['frames'], 'recordedFrames': room['recordedFrames'],
             'missingFrames': room['missingFrames']}])
        self.assertEqual((idle['perSecond']['mean'], idle['perSecond']['max'], idle['perSecond']['maxSec']), (203, 203, 2))
        self.assertEqual((room['perSecond']['mean'], room['perSecond']['max'], room['perSecond']['maxSec']), (148, 148, 2))
        self.assertEqual(idle['perSecond']['loadSum'] + room['perSecond']['loadSum'], rows[2]['load'])
        # 每秒各场景之和 == 整秒 load（逐秒守恒）
        for sec, row in rows.items():
            total = 0
            for name in rp.SCENARIO_NAMES:
                if name not in sc:
                    continue
                for x in sc[name]['perSecond']['bySecond']:
                    if x['sec'] == sec:
                        total += x['load'] or 0
            self.assertEqual(total, row['load'] or 0, f'sec {sec} scenario sum')
        # 场景总计守恒：sum(loadSum)+untimedLoad == load；每个场景 mean=loadSum/recordedSeconds
        for name in ('idle_menu', 'room_lobby'):
            v = sc[name]
            ps = v['perSecond']
            self.assertEqual(ps['loadSum'] + (v['untimedLoad'] or 0), v['load'])
            self.assertEqual(ps['loadSum'], round(ps['mean'] * ps['recordedSeconds'], 6))
            self.assertEqual(sum(x['load'] or 0 for x in ps['bySecond']), ps['loadSum'])
        self.assertEqual(sum(v['load'] for v in sc.values()), s['totals']['load'])
        self.assertEqual(sum(v['load'] for v in s['scenarios']['segments']), s['totals']['load'])


# ---------------------------------------------------------------------------
# 6) f22-only / 缺指纹 / 多局 / pre-boot 违规
# ---------------------------------------------------------------------------

class FragmentAndFingerprintTest(unittest.TestCase):
    def test_f22_only_log_has_no_f6_and_keeps_timeline(self):
        records = [
            record(sec=4, graph=SET, f22='tetris-boot'),
            record(sec=4, graph=CLK, f22='room-boot'),
        ]
        for sec in range(5, 35):
            records.append(record(sec=sec, graph=CLK, f22='room-tick'))
        records.append(record(sec=35, graph=SET, f22='tetris-grace-victory'))
        records.append(record(sec=36, graph=SET, f22='tetris-grace-victory'))
        records.append(record(sec=37, graph=CLK, f22='room-tick'))
        log = rp.analyze_log('synthetic_f22only.gia', raw_of(records))
        self.assertFalse(log['details']['hasFrames'])
        self.assertFalse(log['fingerprint']['present'])
        s = log['sessions'][0]
        self.assertEqual(s['totals']['frames'], 0)
        self.assertIsNone(s['totals']['load'])
        self.assertFalse(s['totals']['hasF6'])
        self.assertIsNone(s['peaks']['total'])
        self.assertEqual(s['first30s']['window']['f22RoomTicks'], 29)  # s4 是 boot 秒，首 tick 从 s5 起
        self.assertEqual(s['first30s']['window']['f22TickRatePerSec'], round(29 / 30.0, 3))
        self.assertEqual(s['first30s']['window']['sameSecondTickBursts'], [])
        self.assertEqual(len(s['timeline']['victoryRecords']), 2)
        self.assertEqual(len(s['games']), 3)
        self.assertEqual([x['endedByVictory'] for x in s['games']], [True, True, False])
        self.assertIn('f6 不可测', '；'.join(s['notes']))
        report = {'logs': [log]}
        summary = rp.summarize(report)
        self.assertEqual(summary['sessionsWithF6'], 0)
        self.assertEqual(summary['sessionsWithoutF6'], 1)
        self.assertEqual(summary['totals']['frames'], 0)
        self.assertIsNone(summary['totals']['load'])

    def test_build_fingerprint_and_inconsistent_flag(self):
        records = [
            record(sec=1, f23=BUILD_LINE),
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=tick_frames(1), f22='room-tick'),
            record(sec=3, f23=BUILD_LINE.replace('v6.90', 'v6.91')),
        ]
        log = rp.analyze_log('synthetic_fp.gia', raw_of(records))
        s = log['sessions'][0]
        fp = s['fingerprint']
        self.assertTrue(fp['present'])
        self.assertEqual(fp['builds'], ['v6.90', 'v6.91'])
        self.assertFalse(fp['consistent'])
        self.assertEqual(fp['fps'], ['353f9c03'])
        self.assertEqual(len(fp['samples']), 2)

    def test_pre_boot_tick_is_flagged(self):
        records = [
            record(sec=1, graph=CLK, f22='room-tick'),   # 违规：boot 前 tick
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=[timer_frame(CLK, 'tetris_room_tick', 2)], f22='room-tick'),
        ]
        s = rp.analyze_log('synthetic_preboot.gia', raw_of(records))['sessions'][0]
        pre = s['first30s']['preBoot']
        self.assertEqual(pre['f22RoomTicks'], 1)
        self.assertFalse(pre['ok'])
        self.assertEqual(pre['phaseMarkers'], [])


# ---------------------------------------------------------------------------
# 6.5) replay.json 抽取（正式入口 --replay 复用；只取 C tick 包 + A 监听）
# ---------------------------------------------------------------------------

class ReplayTest(unittest.TestCase):
    def test_manual_cut_shared_by_report_and_replay(self):
        raw = raw_of([record(sec=2, graph=CLK, frames=tick_frames(n), f22='room-tick') for n in (1, 2)])
        with tempfile.TemporaryDirectory() as tmp, patch.object(rp, 'read_raw', return_value=raw):
            f = Path(tmp) / 'two.gia'
            f.touch()
            out = Path(tmp) / 'events.json'
            with redirect_stdout(io.StringIO()):
                rp.main([str(f), '--out', tmp, '--cut', '1', '--replay', str(out)])
            report = rp.json.loads((Path(tmp) / 'report.json').read_text(encoding='utf-8'))
            self.assertEqual(report['logs'][0]['cuts'], [1])
            replay = rp.json.loads(out.read_text(encoding='utf-8'))
            self.assertEqual([(s['session'], len(s['events'])) for s in replay], [(0, 1), (1, 1)])
            (Path(tmp) / 'other.gia').touch()
            with self.assertRaisesRegex(SystemExit, 'exactly one'):
                rp.main([tmp, '--cut', '1'])

    def test_short_log_label(self):
        self.assertEqual(rp.short_log_label('2026-12-15_18-02-18_3743_110170759.gia'), '1802')
        self.assertEqual(rp.short_log_label('2026-12-15_18-07-00_3743_110170759.gia'), '1807')
        self.assertEqual(rp.short_log_label('other.gia'), 'other')

    def test_replay_only_c_ticks_and_a_signals(self):
        records = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=tick_frames(1), f22='room-tick'),
            record(sec=2, graph=CLK, f22='room-tick', frames=tick_frames(2, extra_sends=[
                (2, [1, 0, 64, 7, 1, 0, 1, 20, 1, 5])])),
            record(sec=2, graph=LOB, frames=signal_frames(LOB, 58, from_=1, seq=23, a=2, body_head=(195,), body_load=20)),
            record(sec=2, graph=RUN, frames=signal_frames(RUN, 58, from_=1, seq=23, a=2, body_head=(15,), body_load=5)),
            record(sec=2, graph=LOB, frames=signal_frames(LOB, 59, from_=5, seq=24, body_head=(195,), body_load=10)),
            record(sec=3, graph=CLK, frames=tick_frames(3), f22='room-tick'),
            record(sec=3, graph=LOB, frames=signal_frames(LOB, 45, from_=1, seq=30, a=1, b=5, e=1,
                                                          body_head=(195,), body_load=4)),
            record(sec=3, graph=RUN, frames=signal_frames(RUN, 45, from_=1, seq=30, a=1, b=5, e=1,
                                                          body_head=(15,), body_load=2)),
        ]
        raw = raw_of(records)
        rows = [rp.room_log.record(r) for r in raw]
        cuts, _ = rp.session_cuts([r[0] for r in rows])
        self.assertEqual(cuts, [])
        events = rp.replay_events(rows, 0, len(rows))
        self.assertEqual([e['rec'] for e in events], [2, 3, 4, 6, 7, 8])
        self.assertEqual([e['kind'] for e in events], ['tick', 'tick', 'signal', 'signal', 'tick', 'signal'])
        ticks = [e for e in events if e['kind'] == 'tick']
        self.assertEqual([e['rec'] for e in ticks], [2, 3, 7])
        self.assertEqual([len(e['packets']) for e in ticks], [8, 9, 8])
        self.assertTrue(all(len(p) == 10 for e in ticks for p in e['packets']))
        self.assertEqual(ticks[0]['packets'][0], [0, 0, 60, 1, 0, 262144, 0, 0, 0, 0])
        self.assertEqual(ticks[0]['packets'][7], [0, 0, 63, 1, 0, 0, 0, 0, 0, 0])
        # 64 定向包 from=1 也必须出现在 tick 的 packets 里
        self.assertEqual(ticks[1]['packets'][-1], [1, 0, 64, 7, 1, 0, 1, 20, 1, 5])
        sigs = [e for e in events if e['kind'] == 'signal']
        self.assertEqual([e['rec'] for e in sigs], [4, 6, 8])
        # 只取 A(LOBBY)；RUN 同消息(rec5/rec9)不在 events 里
        self.assertEqual(sigs[0]['payload'], [1, 23, 58, 2, 0, 0, 0, 0, 0, 0])
        self.assertEqual(sigs[1]['payload'], [5, 24, 59, 0, 0, 0, 0, 0, 0, 0])
        self.assertEqual(sigs[2]['payload'], [1, 30, 45, 1, 5, 0, 0, 1, 0, 0])
        self.assertTrue(all(len(e['payload']) == 10 for e in sigs))

    def test_replay_empty_for_f22_only(self):
        records = [record(sec=4, graph=SET, f22='tetris-boot'),
                   record(sec=4, graph=CLK, f22='room-boot'),
                   record(sec=5, graph=CLK, f22='room-tick')]
        rows = [rp.room_log.record(r) for r in raw_of(records)]
        self.assertEqual(rp.replay_events(rows, 0, len(rows)), [])


# ---------------------------------------------------------------------------
# 6.6) 换版本 / 节点重编号：触发识别、--replay 与模板动态化
# ---------------------------------------------------------------------------

class MetaRenumberedVersionTest(unittest.TestCase):
    """模拟新版图重编号：同一语义用不同节点号，有 meta 时应正确识别，无 meta 回退。"""

    def _fixture(self):
        meta = {
            CLK: {'name': '_GSTS_room_tick', 'node_count': 3, 'nodes': {
                900: {'api': 'When Timer Is Triggered', 'kind': 'SysCall'},
                902: {'api': '复合:发送客户端脚本信号', 'kind': 'SysGraph'},
                950: {'api': 'Subtraction', 'kind': 'SysCall'},
            }},
            LOB: {'name': '_GSTS_lobby', 'node_count': 2, 'nodes': {
                903: {'api': '复合:监听信号', 'kind': 'SysGraph'},
                951: {'api': 'List Iteration Loop', 'kind': 'SysCall'},
            }},
        }
        pk = roster_packets(5)
        frs = [
            frame([900], load=2, outs=[(0, 1, 1), (1, 2, 1094713345), (2, 6, 'tetris_room_tick')]),
            frame([950], load=100),
        ]
        for target in (2, 4):
            for k in (60, 61, 62, 63):
                frs.append(send_frame_custom(target, pk[k], head=(902,), load=10))
        records = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, frames=frs, f22='room-tick'),
            record(sec=2, graph=LOB, frames=[
                listener_frame_custom(903, [1, 7, 58, 1, 0, 0, 0, 0, 0, 0]),
                frame([951], load=20),
            ]),
        ]
        raw = raw_of(records)
        return meta, raw, [rp.room_log.record(r) for r in raw]

    def test_meta_api_recognizes_renumbered_entries(self):
        meta, raw, rows = self._fixture()
        log = rp.analyze_log('renumber.gia', raw, meta=meta)
        s = log['sessions'][0]
        trig = {(t['graph'], t['trigger']): t['load'] for t in s['byTrigger']}
        self.assertEqual(trig.get(('CLOCK', 'timer:tetris_room_tick')), 182)
        self.assertEqual(trig.get(('LOBBY', 'signal:58')), 21)
        self.assertEqual(sum(trig.values()), 203)
        self.assertEqual(s['metaCheck']['unmappedDirectFrames'], 0)
        self.assertEqual(s['metaCheck']['unmappedLoopRoots'], 0)
        # 无 meta：按入口输出结构回退，同样识别换版重编号入口（不依赖历史节点号）
        log0 = rp.analyze_log('renumber.gia', raw, meta=None)
        trig0 = {(t['graph'], t['trigger']): t['load'] for t in log0['sessions'][0]['byTrigger']}
        self.assertEqual(trig0, trig)
        # --replay：有/无 meta 都能识别重编号的计时器、发送帧与 A 监听（meta 只补 API/kind 与兜底）
        ev = rp.replay_events(rows, 0, len(rows), meta=meta)
        self.assertEqual([e['kind'] for e in ev], ['tick', 'signal'])
        self.assertEqual(len(ev[0]['packets']), 8)
        self.assertEqual(ev[1]['payload'], [1, 7, 58, 1, 0, 0, 0, 0, 0, 0])
        ev0 = rp.replay_events(rows, 0, len(rows), meta=None)
        self.assertEqual([e['kind'] for e in ev0], ['tick', 'signal'])
        self.assertEqual(ev0[1]['payload'], [1, 7, 58, 1, 0, 0, 0, 0, 0, 0])

    def test_meta_settle_listeners_seat_vs_ach(self):
        meta = {SET: {'name': '_GSTS_graph', 'nodes': {
            800: {'api': '复合:监听信号', 'kind': 'SysGraph'},
            801: {'api': '复合:监听信号', 'kind': 'SysGraph'},
        }}}
        seat = raw_frame([800], load=1, outs_parts=[param(0, 1, 1), param(1, 2, 1094713345),
                                                    param(2, 1, 1), param(3, 3, 5)])
        ach = raw_frame([801], load=1, outs_parts=[param(0, 1, 1), param(1, 2, 1094713345),
                                                   param(2, 1, 1), param(3, 3, 98),
                                                   param(4, 3, 1), param(5, 3, 5)])
        self.assertEqual(rp.classify_trigger(SET, decoded([seat]), meta=meta), ('signal', 'seat:5'))
        self.assertEqual(rp.classify_trigger(SET, decoded([ach]), meta=meta), ('signal', 'ach:98:1:5'))
        # 无 meta：seat/ach 监听器靠输出个数 4 vs 6 区分，不依赖节点号
        self.assertEqual(rp.classify_trigger(SET, decoded([seat])), ('signal', 'seat:5'))
        self.assertEqual(rp.classify_trigger(SET, decoded([ach])), ('signal', 'ach:98:1:5'))


class ReplayStrictTest(unittest.TestCase):
    """--replay：缺失/非整数绝不静默补 0；显式零（''）才接受并计数。"""

    def _rows(self, frames, graph=CLK):
        recs = [
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=graph, frames=frames),
        ]
        return [rp.room_log.record(r) for r in raw_of(recs)]

    def test_tick_missing_value_field_rejected(self):
        frs = [timer_frame(CLK, 'tetris_room_tick', load=2),
               send_frame_custom(2, roster_packets(1)[60], overrides={5: param_missing_value(5, 3)})]
        rows = self._rows(frs)
        with self.assertRaises(rp.ReplayPayloadError) as cm:
            rp.replay_events(rows, 0, len(rows))
        msg = str(cm.exception)
        self.assertIn('missing', msg)
        self.assertIn('refusing to fill 0', msg)
        self.assertIn('param[5]', msg)

    def test_tick_non_integer_payload_rejected(self):
        frs = [timer_frame(CLK, 'tetris_room_tick', load=2),
               send_frame_custom(2, roster_packets(1)[60], overrides={5: param(5, 6, 'oops')})]
        rows = self._rows(frs)
        with self.assertRaises(rp.ReplayPayloadError) as cm:
            rp.replay_events(rows, 0, len(rows))
        msg = str(cm.exception)
        self.assertIn('type=6', msg)
        self.assertIn('want Integer(3)', msg)

    def test_tick_short_or_missing_param_rejected(self):
        payload9 = roster_packets(1)[60][:-1]
        parts = [param(0, 1, 2)] + [param(i + 1, 3, '' if v == 0 else v) for i, v in enumerate(payload9)]
        frs = [timer_frame(CLK, 'tetris_room_tick', load=2), raw_frame([426], load=10, ins_parts=parts)]
        rows = self._rows(frs)
        with self.assertRaises(rp.ReplayPayloadError) as cm:
            rp.replay_events(rows, 0, len(rows))
        self.assertIn('expected 11 params, got 10', str(cm.exception))

    def test_signal_missing_output_and_non_integer_rejected(self):
        good_payload = [1, 7, 58, 1, 0, 0, 0, 0, 0, 0]
        # 缺 output（只给 3..11，共 12 个输出参数）→ 不允许缺项补 0
        frs = [listener_frame_custom(21, good_payload, indices=range(3, 12))]
        rows = self._rows(frs, graph=LOB)
        with self.assertRaises(rp.ReplayPayloadError) as cm:
            rp.replay_events(rows, 0, len(rows))
        self.assertIn('expected 13 params, got 12', str(cm.exception))
        # 缺值字段 '?'
        frs2 = [listener_frame_custom(21, good_payload, overrides={5: param_missing_value(5, 3)})]
        rows2 = self._rows(frs2, graph=LOB)
        with self.assertRaises(rp.ReplayPayloadError) as cm2:
            rp.replay_events(rows2, 0, len(rows2))
        self.assertIn('value missing', str(cm2.exception))
        # 非整数（string 型输出）
        frs3 = [listener_frame_custom(21, good_payload, overrides={6: param(6, 6, 'x')})]
        rows3 = self._rows(frs3, graph=LOB)
        with self.assertRaises(rp.ReplayPayloadError) as cm3:
            rp.replay_events(rows3, 0, len(rows3))
        self.assertIn('type=6', str(cm3.exception))

    def test_explicit_zero_accepted_and_counted(self):
        frs = tick_frames(1)
        rows = self._rows(frs, graph=CLK)
        diag = {}
        events = rp.replay_events(rows, 0, len(rows), diagnostics=diag)
        self.assertEqual(len(events), 1)
        self.assertEqual(events[0]['kind'], 'tick')
        self.assertEqual(len(events[0]['packets']), 8)
        # 显式零 '' 被接受为 0（例如 60 包的 from/seq），并被单独统计
        self.assertEqual(events[0]['packets'][0], [0, 0, 60, 1, 0, 262144, 0, 0, 0, 0])
        self.assertEqual(diag['tickPayloadFields'], 80)
        self.assertEqual(diag['tickPayloadInts'] + diag['tickPayloadExplicitZero'], 80)
        self.assertGreater(diag['tickPayloadExplicitZero'], 0)
        self.assertGreater(diag['tickPayloadInts'], 0)
        self.assertEqual(diag['tickEvents'], 1)
        diag2 = {}
        rows_sig = self._rows([
            listener_frame_custom(21, [1, 7, 58, 1, 0, 0, 0, 0, 0, 0]),
        ], graph=LOB)
        ev2 = rp.replay_events(rows_sig, 0, len(rows_sig), diagnostics=diag2)
        self.assertEqual(ev2[0]['payload'], [1, 7, 58, 1, 0, 0, 0, 0, 0, 0])
        self.assertEqual(diag2['signalPayloadFields'], 10)
        self.assertEqual(diag2['signalPayloadInts'] + diag2['signalPayloadExplicitZero'], 10)
        self.assertGreater(diag2['signalPayloadExplicitZero'], 0)

    def test_cli_replay_failure_nonzero_and_no_partial_file(self):
        """--replay 校验失败：非零退出、stderr 给出原因、不落半成品文件/报告。"""
        target = Path(tempfile.gettempdir()) / f'room_perf_should_not_exist_replay_{os.getpid()}.json'
        err = io.StringIO()
        out = io.StringIO()
        with patch.object(rp, 'run', return_value={'logs': [], 'summary': {}, 'inputs': {}}), \
             patch.object(rp, 'build_replay', side_effect=rp.ReplayPayloadError('rec9: param[5] value missing (decoder "?")')), \
             redirect_stderr(err), redirect_stdout(out):
            rc = rp.main(['--no-manifest', '--replay', str(target), 'x.gia'])
        self.assertEqual(rc, 2)
        self.assertIn('replay validation failed', err.getvalue())
        self.assertFalse(target.exists())


class TemplateDynamismTest(unittest.TestCase):
    """换版本/换文件/换会话数/无 f22 tick/全缺 f6：报告文字只写本次数据，不沿用旧版结论。"""

    BUILD_A = 'build v6.91 · 12-20 09:30 deadbeef fp=abcdef12 modules=71'
    BUILD_B = 'build v6.92 · 12-20 11:15 cafebabe fp=0123abcd modules=71'
    FORBIDDEN = ['v6.90', '353f9c03', '17-49', '1802', '1807', '1812', '旧版', '尾链',
                 'isRoomKind', 'writeBridge', '5 个有帧会话', '5 次真实启动', '4 份冻结日志']

    def _report(self, logs):
        names = [l['name'] for l in logs]
        report = {
            'tool': {'name': 'room_perf.py', 'version': 2, 'description': 'test'},
            'inputs': {
                'files': names,
                'verification': {
                    'ok': True, 'errors': [],
                    'files': [{'name': n, 'bytes': 1, 'sha256': '0' * 64, 'manifestOk': True} for n in names],
                    'entries': len(names), 'covered': len(names), 'source': 'manifest.json',
                    'manifestRequired': True,
                },
            },
            'graphMeta': {'loaded': False, 'source': None},
            'logs': logs,
        }
        report['summary'] = rp.summarize(report)
        report['summary']['fingerprints'] = {
            'usableAllSame': all(l['fingerprint']['consistent'] and l['fingerprint']['present']
                                 for l in logs if l['details']['hasFrames']),
            'all': {l['name']: l['fingerprint'] for l in logs},
        }
        return report

    @staticmethod
    def _version_records(build, ticks=(2, 3), f22_ticks=True):
        recs = [
            record(sec=1, f23=build),
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
        ]
        for sec in ticks:
            recs.append(record(sec=sec, graph=CLK, frames=tick_frames(sec),
                               f22=('room-tick' if f22_ticks else None)))
        return recs

    def test_different_versions_and_counts_not_hardcoded(self):
        a_name = rp.redact_name('2026-12-20_09-30-00_9001_987654321.gia')
        b_name = rp.redact_name('2026-12-20_11-15-00_9002_987654321.gia')
        c_name = rp.redact_name('2026-12-21_12-05-00_9003_987654321.gia')
        log_a = rp.analyze_log(a_name, raw_of(self._version_records(self.BUILD_A)))
        log_b = rp.analyze_log(b_name, raw_of(self._version_records(self.BUILD_B)))
        log_c = rp.analyze_log(c_name, raw_of([
            record(sec=4, graph=SET, f22='tetris-boot'),
            record(sec=4, graph=CLK, f22='room-boot'),
            record(sec=5, graph=CLK, f22='room-tick'),
            record(sec=6, graph=CLK, f22='room-tick'),
        ]))
        md = rp.render_markdown(self._report([log_a, log_b, log_c]))
        # 动态构建版本：新版本号出现，旧版/旧样本值绝不出现
        self.assertIn('v6.91', md)
        self.assertIn('v6.92', md)
        self.assertIn('abcdef12', md)
        self.assertIn('0123abcd', md)
        self.assertIn('多版本/不一致', md)
        self.assertIn('无 f23 build 指纹（版本未确认）：1205/S0', md)
        for tok in self.FORBIDDEN:
            self.assertNotIn(tok, md, f'old hardcoded token leaked: {tok}')
        self.assertNotIn('987654321', md)   # UID 脱敏
        # 动态数量：2 个有帧 + 1 个无帧，而不是旧报告的 5/4
        self.assertIn('有 recorded f6 的启动会话 2 个，无 recorded f6 的会话（无 f21 或全缺 f6）1 个（全部会话 3 个）', md)
        self.assertIn('2 个有帧会话峰值', md)
        self.assertIn('0930/S0 182', md)
        self.assertIn('1115/S0 182', md)
        self.assertIn('本样本未加载 `--meta`', md)
        # 没有 ≥4000 重秒 → 不写“共现/重秒与…共现”
        self.assertIn('本样本没有 recorded ≥4000 的重秒', md)
        self.assertNotIn('共现', md)
        # 无 f21 帧详情日志：动态 f22/f23 数（f22=4 条：两份 boot + 两条 room-tick）
        self.assertIn('无 f21 帧详情', md)
        self.assertIn('f22=4', md)
        self.assertIn('f23=0', md)

    def test_missing_f22_ticks_does_not_crash_or_claim_cross_second(self):
        name = rp.redact_name('2026-12-20_09-30-00_9001_987654321.gia')
        log = rp.analyze_log(name, raw_of(self._version_records(self.BUILD_A, ticks=(2, 3), f22_ticks=False)))
        s = log['sessions'][0]
        self.assertEqual(s['first30s']['window']['f22RoomTicks'], 0)
        self.assertEqual(s['first30s']['window']['f21ClockTicks'], 2)
        self.assertIsNone(s['first30s']['window']['firstTick'])
        md = rp.render_markdown(self._report([log]))
        self.assertIn('f22 无 room-tick 打印', md)
        self.assertIn('窗口内无 tick', md)
        self.assertIn('f22 无 room-tick 打印的会话：0930/S0', md)
        self.assertNotIn('跨整秒桶', md)   # 没有 f22 数据时不编造“跨秒桶”解释
        self.assertNotIn('共现', md)
        for tok in self.FORBIDDEN:
            self.assertNotIn(tok, md, f'old hardcoded token leaked: {tok}')

    def test_all_f6_missing_session_not_zero_and_render_safe(self):
        name = rp.redact_name('2026-12-20_09-30-00_9001_987654321.gia')
        recs = [
            record(sec=1, f23=self.BUILD_A),
            record(sec=1, graph=SET, f22='tetris-boot'),
            record(sec=1, graph=CLK, f22='room-boot'),
            record(sec=2, graph=CLK, f22='room-tick', frames=[
                timer_frame(CLK, 'tetris_room_tick', load=None), frame([270], load=None)]),
        ]
        log = rp.analyze_log(name, raw_of(recs))
        s = log['sessions'][0]
        self.assertTrue(log['details']['hasFrames'])
        self.assertFalse(s['totals']['hasF6'])
        self.assertIsNone(s['totals']['load'])
        report = self._report([log])
        self.assertEqual(report['summary']['sessionsWithF6'], 0)
        self.assertEqual(report['summary']['sessionsWithoutF6'], 1)
        self.assertIsNone(report['summary']['totals']['load'])
        self.assertEqual(report['summary']['peaksBySession'], [])
        md = rp.render_markdown(report)
        self.assertIn('有 recorded f6 的启动会话 0 个', md)
        self.assertIn('本样本没有 recorded f6', md)
        self.assertIn('recorded f6 **不可测（有帧但全缺 f6，不是 0）**', md)
        self.assertIn('不计算每秒负载', md)
        self.assertIn('不计算连续窗（不是 0）', md)
        for tok in self.FORBIDDEN:
            self.assertNotIn(tok, md, f'old hardcoded token leaked: {tok}')

    def test_tool_source_has_no_frozen_sample_tokens(self):
        src = Path(rp.__file__).read_text(encoding='utf-8')
        for tok in ['v6.90', '353f9c03', '17-49-47', '1802', '1807', '1812',
                    '尾链', 'isRoomKind', 'writeBridge', '重秒与 tick 簇共现']:
            self.assertNotIn(tok, src, f'hardcoded historical token in room_perf.py: {tok}')


# ---------------------------------------------------------------------------
# 7) manifest 校验
# ---------------------------------------------------------------------------

class ManifestTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.path = Path(__file__).resolve()
        data = cls.path.read_bytes()
        cls.entry = {'name': cls.path.name, 'bytes': len(data),
                     'sha256': hashlib.sha256(data).hexdigest()}

    def test_ok(self):
        r = rp.verify_manifest([self.path], [self.entry], 'm.json')
        self.assertTrue(r['ok'])
        self.assertEqual((r['entries'], r['covered']), (1, 1))
        self.assertTrue(r['files'][0]['manifestOk'])

    def test_bad_sha_and_size(self):
        bad = dict(self.entry, sha256='0' * 64)
        r = rp.verify_manifest([self.path], [bad], 'm.json')
        self.assertFalse(r['ok'])
        self.assertTrue(any('sha256' in e for e in r['errors']))
        bad2 = dict(self.entry, bytes=1)
        r2 = rp.verify_manifest([self.path], [bad2], 'm.json')
        self.assertFalse(r2['ok'])
        self.assertTrue(any('size' in e for e in r2['errors']))

    def test_coverage_missing_and_extra(self):
        missing = dict(self.entry, name='not-present.gia')
        r = rp.verify_manifest([self.path], [self.entry, missing], 'm.json')
        self.assertFalse(r['ok'])
        self.assertTrue(any('not covered' in e for e in r['errors']))

    def test_filename_uid_is_redacted_in_report_views(self):
        raw_name = '2026-12-15_18-02-18_3743_110170759.gia'
        shown = rp.redact_name(raw_name)
        self.assertEqual(shown, '2026-12-15_18-02-18_3743_<uid>.gia')
        self.assertNotIn('110170759', shown)
        # 时间戳保留，短标签仍可提取
        self.assertEqual(rp.short_log_label(shown), '1802')
        # 校验报错也不能带真实 UID
        entry = {'name': raw_name, 'bytes': self.entry['bytes'], 'sha256': '0' * 64}
        r = rp.verify_manifest([self.path], [entry], 'm.json')
        self.assertFalse(r['ok'])
        self.assertTrue(all('110170759' not in e for e in r['errors']))
        r2 = rp.verify_manifest([self.path], [], 'm.json')
        self.assertFalse(r2['ok'])
        self.assertTrue(any('not in manifest' in e for e in r2['errors']))


if __name__ == '__main__':
    unittest.main(verbosity=2)
