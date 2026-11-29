"""Focused regression: wire envelopes, exact identity, bounded queries, legacy parity."""
import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gia_log as g
import gia_log_query as q


def vi(n):
    out = bytearray()
    while n > 127:
        out.append((n & 127) | 128)
        n >>= 7
    out.append(n)
    return bytes(out)


def num(field, n):
    return vi(field << 3) + vi(n)


def blob(field, value):
    return vi((field << 3) | 2) + vi(len(value)) + value


def fixture(envelope=0, text=b'hello'):
    frame = blob(1, b'\x01\x03') + num(6, 7)
    records = [num(3, 0) + num(8, 2**64 - 1) + blob(7, num(2, 99)) +
               blob(21, blob(1, frame)) + blob(22, blob(2, text) + blob(2, text)),
               blob(23, blob(2, b'Lua\nsecond line')) + num(3, 1)]
    body = b''.join(blob(1, r) for r in records)
    if envelope == 4:
        return (len(body)).to_bytes(4, 'big') + body
    if envelope == 8:
        return (len(body) + 4).to_bytes(4, 'big') + len(body).to_bytes(4, 'big') + body
    return body


class IndexTests(unittest.TestCase):
    def test_node_labels_decode_varint_indices_and_nested_composites(self):
        index = {'graphs': {'99': {'nodes': {'326': 'Query Entity by GUID (75)',
                   '130': '复合:probe (42 cid=2000)'}},
                   '100': {'nodes': {'303': 'Set Custom Variable (22)'}}},
                 'defs': {'42': {'impl': 100}}}
        self.assertEqual(g.node_label((vi(326)+b'\x03').hex(),99,index),
                         'Query Entity by GUID (75)')
        self.assertEqual(g.node_label((vi(130)+vi(303)+b'\x04').hex(),99,index),
                         '复合:probe (42 cid=2000) > Set Custom Variable (22)')

    def test_frame_diagnostics_are_visible_without_changing_legacy_tuples(self):
        frame = blob(1, b'\x07') + num(6, 2) + blob(7, vi(2200001))
        payload = blob(1, frame) + blob(1, blob(1, b'\x08') + num(7, 17))
        self.assertEqual(g.frame_diagnostics(payload), {0: [2200001], 1: [17]})
        self.assertTrue(all(len(x) == 4 for x in g.frames_of(payload)))
        record = blob(7, num(2, 99)) + blob(21, payload)
        stream = io.StringIO()
        with contextlib.redirect_stdout(stream):
            g.cmd_frames([record])
        self.assertIn('diagnostic_f7=[2200001]', stream.getvalue())
        self.assertIn('diagnostic_f7=[17]', stream.getvalue())
        self.assertEqual(g.frame_diagnostics(blob(1, blob(1, b'\x01'))), {})

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.log = self.root / 'log.gia'
        self.out = self.root / 'evidence'
        self.log.write_bytes(fixture())

    def tearDown(self):
        self.tmp.cleanup()

    def cli(self, *args, ok=True):
        r = subprocess.run([sys.executable, str(Path(q.__file__)), str(self.log), *args,
                            '--out', str(self.out)], capture_output=True, text=True, encoding='utf-8')
        self.assertEqual(r.returncode == 0, ok, r.stderr)
        return json.loads(r.stdout) if ok else r

    def test_all_container_variants_metadata_and_duplicate_strings(self):
        for envelope in (0, 4, 8):
            with self.subTest(envelope=envelope):
                self.log.write_bytes(fixture(envelope))
                data, hit, _ = q.prepare(self.log, self.out)
                recs = g.load(self.log)
                self.assertEqual(len(recs), len(data['records']))
                with self.log.open('rb') as f:
                    for row, old in zip(data['records'], recs):
                        f.seek(row['offset'])
                        self.assertEqual(f.read(row['bytes']), old)
                self.assertFalse(hit)
                self.assertEqual(data['records'][0]['f8'], 2**64 - 1)
                self.assertEqual(data['records'][0]['sec'], 0)
                self.assertEqual([m['text'] for m in data['messages']], ['hello', 'hello', 'Lua\nsecond line'])
                self.assertEqual(data['messages'][-1]['sec'], 1)
                self.assertTrue(q.prepare(self.log, self.out)[1])

    def test_cache_invalidates_same_length_even_when_mtime_preserved(self):
        data, _, _ = q.prepare(self.log, self.out)
        st = self.log.stat()
        self.log.write_bytes(fixture(text=b'world'))
        os.utime(self.log, ns=(st.st_atime_ns, st.st_mtime_ns))
        new, hit, _ = q.prepare(self.log, self.out)
        self.assertFalse(hit)
        self.assertNotEqual(new['source']['sha256'], data['source']['sha256'])
        self.assertEqual(new['messages'][0]['text'], 'world')

    def test_source_mutation_during_prepare_is_rejected(self):
        original = q.digest
        def changing(path):
            value = original(path)
            if Path(path) == self.log:
                self.log.write_bytes(fixture(text=b'changed-length'))
            return value
        with mock.patch.object(q, 'digest', changing):
            with self.assertRaisesRegex(RuntimeError, 'changed'):
                q.prepare(self.log, self.out)
        self.assertFalse((self.out / 'index.json').exists())

    def test_gil_name_cache_uses_content_even_when_mtime_preserved(self):
        scripts = self.root / 'scripts'
        scripts.mkdir()
        (scripts / 'dump_gil_index.mjs').write_text('// test', encoding='utf-8')
        built = self.root / 'dist/src/cli/static_assembly'
        built.mkdir(parents=True)
        (built / 'graph_edit.js').write_text('// test', encoding='utf-8')
        gil = self.root / 'map.gil'
        gil.write_bytes(b'first')
        result = SimpleNamespace(returncode=0, stdout='{"graphs":{},"defs":{}}', stderr='')
        with mock.patch.object(g, 'SCRIPT_DIR', str(scripts)), mock.patch.object(g, 'PROJECT', str(self.root)), \
                mock.patch.object(g.subprocess, 'run', return_value=result) as run:
            g.load_gil_index(gil)
            g.load_gil_index(gil)
            self.assertEqual(run.call_count, 1)
            st = gil.stat()
            gil.write_bytes(b'other')
            os.utime(gil, ns=(st.st_atime_ns, st.st_mtime_ns))
            g.load_gil_index(gil)
            self.assertEqual(run.call_count, 2)

    def test_bad_lengths_rejected_without_publishing_index(self):
        self.log.write_bytes(blob(1, b'\x1a\xff'))
        with self.assertRaises((ValueError, IndexError)):
            q.prepare(self.log, self.out)
        self.assertFalse((self.out / 'index.json').exists())

    def test_cli_channel_substring_record_ids_and_original_frames(self):
        result = self.cli('prepare')
        self.assertEqual(result['strings'], {'f22': 2, 'f23': 1})
        result = self.cli('text', '--channel', 'f23', '--contains', 'second', '--sec', '1:1')
        self.assertEqual(result['matches'], 1)
        self.assertEqual(result['sample'][0]['rec'], 1)
        result = self.cli('frames', '--rec', '0')
        expected = io.StringIO()
        with contextlib.redirect_stdout(expected):
            g.cmd_frames(g.load(self.log), rec_filter=0)
        self.assertEqual((self.out / 'frames.txt').read_text(encoding='utf-8'), expected.getvalue())
        self.assertEqual(result['decodedRecords'], [0])
        self.cli('frames', ok=False)

    def test_limit_is_explicit_and_missing_detail_is_not_decoded(self):
        raw = self.log.read_bytes()
        self.log.write_bytes(raw + raw)
        result = self.cli('frames', '--graph', '99', '--max-records', '1')
        self.assertEqual(result['matchedRecords'], 2)
        self.assertTrue(result['truncatedRecords'])
        self.assertEqual(result['decodedRecords'], [0])
        result = self.cli('frames', '--rec', '1')
        self.assertEqual(result['decodedRecords'], [])

    def test_batch_reuses_one_source_check_and_keeps_outputs_separate(self):
        plan = self.root / 'plan.json'
        plan.write_text(json.dumps([{'command': 'text', 'channel': 'f23'},
                                    {'command': 'frames', 'rec': 0}]), encoding='utf-8')
        result = self.cli('batch', '--queries', str(plan))
        self.assertEqual(len(result['queries']), 2)
        self.assertEqual(result['queries'][0]['matches'], 1)
        self.assertEqual(result['queries'][1]['decodedRecords'], [0])
        self.assertTrue((self.out / 'query-01/selected-messages.jsonl').exists())
        self.assertTrue((self.out / 'query-02/frames.txt').exists())
        plan.write_text('[{"command":"frames"}]', encoding='utf-8')
        self.cli('batch', '--queries', str(plan), ok=False)


if __name__ == '__main__':
    unittest.main()
