# @status: active (2026-12-25, offline fault cases for four legacy instrument gates)
"""Positive -> injected fault -> positive. No window, live service, files or map.

These are local predicate checks. They do not run the Linux desktop, OCR model,
socket activation, or a live storage transaction. Their original gates stay intact.
"""
import argparse
import ast
from contextlib import redirect_stdout
from copy import deepcopy
from io import StringIO
import json
import os
from pathlib import Path
from types import SimpleNamespace
import sys
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2] / 'tools'


def source(path):
    return (TOOLS / path).read_text(encoding='utf-8')


def load(path, mutation=None):
    content = source(path)
    if mutation:
        old, new = mutation
        assert content.count(old) == 1, f'Injection point moved in {path}: {old}'
        content = content.replace(old, new)
    name = str(TOOLS / path)
    env = dict(__file__=name, __name__='fixture')
    # A module may use setdefault(DISPLAY) when loaded. No GUI call is allowed.
    with patch.dict(os.environ), patch('subprocess.Popen', side_effect=AssertionError('unexpected subprocess')):
        exec(compile(content, name, 'exec'), env)
    return env


def text_match(fault):
    find = load('ys-find', ('return t.strip(TRAIL_PUNCT)', 'return t') if fault else None)
    tests = load('ys-editor/tests/find-textmatch.selftest.py')
    out = StringIO()
    with redirect_stdout(out):
        rate = tests['part_a'](SimpleNamespace(**find))
    assert rate['total'] == 6 and rate['old'] == 0 and rate['neg'] == 2
    if fault:
        assert tests['FAIL'] and rate['new'] == 0 and 'FAIL A1 ' in out.getvalue() and 'FAIL A8 ' in out.getvalue()
    else:
        assert not tests['FAIL'] and tests['PASS'] >= 10 and rate['new'] == 6
    return f"part A exact {rate['new']}/6, reject 2/2"


def session(fault):
    faults = {
        'no-auto': ('if getattr(a, "prev_json", None) is None:', 'if True:'),
        'stale-hold': ('cur["holding_until"] = 0.0', 'cur["holding_until"] = cur["holding_until"]'),
    }
    env = load('ys-editor/ys-session', faults.get(fault))
    saved = {}
    def store(obj):
        saved.clear()
        saved.update(deepcopy(obj))
    def call(name, previous=None):
        out = StringIO()
        args = SimpleNamespace(prev_json=previous, reason='gui-slot', hold_seconds=260)
        with redirect_stdout(out):
            assert env[name](args) == 0
        return json.loads(out.getvalue())
    env.update(load=lambda: deepcopy(saved), save=store, time=SimpleNamespace(time=lambda: 100.0),
               os=SimpleNamespace(environ={}))
    assert not call('cmd_claim')['claimed'] and not saved
    r = call('cmd_claim', json.dumps({'class': 'kitty'}))
    if fault == 'no-auto':
        assert not r['claimed'] and not saved and r['reason'] == 'NO_ACTIVE_SESSION'
        return 'T8 no auto session'
    assert r['auto_created'] and saved['state'] == 'active' and saved['prev_active']['class'] == 'kitty'
    assert saved['idle_ms'] == 3000 and saved['expires'] > 400 and saved['holding_until'] == 360
    env['time'] = SimpleNamespace(time=lambda: 113.0)
    assert call('cmd_hold_done')['hold_done'] and saved['last_action_ts'] == 113
    assert saved['holding_until'] == (360 if fault else 0)
    saved.clear()
    assert call('cmd_claim', '{"class":"yuanshen"}')['prev_active'] is None
    return 'old hold still active' if fault else 'auto, held, released, no game target'


def structure(fault):
    # Exercise the actual selftest and wire decoder. Path points at a private dict.
    faults = {
        'roots': ('if len(idx_set) == len(records) and len(records) >= 3:', 'if False:'),
        'children': ('if dangling:', 'if False:'),
    }
    checker = load('gil-guard.py', faults.get(fault))
    files = {}

    class Memory:
        def __init__(self, name):
            self.name = name
        def mkdir(self, **_):
            assert self.name == '/tmp/gil-guard-selftest'
        def __truediv__(self, child):
            return Memory(child)
        def write_bytes(self, b):
            files[self.name] = b
        def read_bytes(self):
            return files[self.name]
        def exists(self):
            return self.name in files

    checker.update(Path=Memory)
    out = StringIO()
    with redirect_stdout(out):
        result = checker['selftest']()
    assert len(files) == 3 and checker['check'](Memory('good.gil')) == []
    assert checker['check'](Memory('good.gil'), Memory('good.gil')) == []
    assert any('Temp' in p for p in checker['check'](Memory('good.gil'), Memory('bad-index.gil')))
    failed = [line for line in out.getvalue().splitlines() if 'SELFTEST FAIL:' in line]
    if fault:
        assert result == 1 and len(failed) == 1
        assert ('501' if fault == 'roots' else 'children') in failed[0]
    else:
        assert result == 0 and not failed
    return failed[0] if failed else 'root set, dangling child and Temp mismatch'


def idle(fault):
    # Compile the real accept timeout suite and _idle_exit from ys_lookd.
    # Only the clock and resources are doubles. Run one tick, never open a socket.
    script = 'ys-editor/ys_lookd.py'
    body = ast.parse(source(script)).body
    functions = {n.name: n for n in body if isinstance(n, ast.FunctionDef)}
    sites = [n for n in ast.walk(functions['serve']) if isinstance(n, ast.ExceptHandler)
             and isinstance(n.type, ast.Attribute) and n.type.attr == 'timeout'
             and any(isinstance(k, ast.Name) and k.id == '_idle_exit' for k in ast.walk(n))]
    assert len(sites) == 1
    timeout = sites[0].body
    assert isinstance(timeout[-1], ast.Continue)
    exit_func = functions['_idle_exit']
    if fault:
        # Keep the cache release and all normal clean-up, remove only the exit.
        assert isinstance(exit_func.body[-1], ast.Raise) and ast.unparse(exit_func.body[-1]) == 'raise SystemExit(0)'
        exit_func.body.pop()
    unit = ast.Module(body=[exit_func, *timeout[:-1]], type_ignores=[])
    compiled = compile(unit, script, 'exec')

    def tick(seconds, limit):
        calls, out = [], StringIO()
        env = dict(_last_activity=0, time=SimpleNamespace(time=lambda: seconds),
                   _IDLE_EXIT=limit, _IDLE_TIMEOUT=600, _released_at=None,
                   _release_idle=lambda: calls.append('cache') or '',
                   _rss_mib=lambda **_: 12, _gpu_mib=lambda: (0, 0),
                   _OCR_ENGINE=object(), _DET=object(), _OCR_RES_CACHE={}, _STRIP_CACHE={},
                   _LAST_FRAME={}, _FULL={}, sock_owned=False, os=SimpleNamespace(getpid=lambda: 1),
                   srv=SimpleNamespace(close=lambda: calls.append('closed')))
        with patch.dict(sys.modules, {'torch': None}), redirect_stdout(out):
            try:
                exec(compiled, env)
            except SystemExit as e:
                assert e.code == 0 and env['_OCR_ENGINE'] is None and env['_DET'] is None
                calls.append('exit')
        return calls, out.getvalue()

    assert tick(599, 1800)[0] == []
    assert tick(1799, 1800)[0] == ['cache']
    assert tick(1801, 0)[0] == ['cache']
    calls, trace = tick(1800, 1800)
    assert '退出进程' in trace and '峰值=' in trace
    # The mutant even prints that it exited; a log alone would be a false positive.
    assert calls == (['cache', 'closed', 'cache'] if fault else ['cache', 'closed', 'exit']), calls
    return '/'.join(calls)


CASES = {'find-textmatch': (text_match, ['punctuation']),
         'session-claim': (session, ['no-auto', 'stale-hold']),
         'gil-guard-selftest': (structure, ['roots', 'children']),
         'lookd-idle-exit': (idle, ['no-exit'])}


def run(keys):
    if not __debug__:
        raise RuntimeError('Assertions required')
    for key in keys:
        test, faults = CASES[key]
        baseline = test(None)
        detected = [test(f) for f in faults]
        assert all(s != baseline for s in detected) and test(None) == baseline
        print(f'PASS {key} | {baseline} | detected: ' + ', '.join(detected))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('gate', choices=sorted(CASES), nargs='?')
    args = parser.parse_args()
    run([args.gate] if args.gate else CASES)
