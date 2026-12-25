"""Offline verification of a maker archive and native browser downloads, no extraction."""
from argparse import ArgumentParser
from base64 import b64decode
from hashlib import sha256
import json
from pathlib import Path
from zipfile import ZipFile


def digest(data):
    return sha256(data).hexdigest()


def unpack(path):
    with ZipFile(path) as archive:
        paths = archive.namelist()
        assert len(paths) == len(set(k.lower() for k in paths))
        assert all(k.isascii() and not any(i in k for i in ('\\', ':')) and
                   all(v not in ('', '.', '..') for v in k.split('/')) for k in paths)
        assert sum(f.file_size for f in archive.infolist()) <= 128_000_000
        return {k: archive.read(k) for k in paths}  # also checks CRC on each member


def verify(directory, bundle):
    status = json.loads((directory/'acceptance.json').read_bytes())
    files = unpack(bundle)
    html = files['index.html']
    assert digest(html) == status['source']
    manifest = files.pop('FILES.sha256').decode().splitlines()
    assert manifest == [digest(files[k])+'  '+k for k in sorted(files)]
    text = html.decode('utf-8')
    kit = json.loads(text.split('<script id="kit" type="application/json">', 1)[1].split('</script>', 1)[0])
    shots = kit['reference']['manifest']
    assert shots.keys() == kit['images'].keys() and len(shots) == 29
    for name, row in shots.items():
        data = b64decode(kit['images'][name].split(',')[1], validate=True)
        assert digest(data) == row['sha256'] and data.startswith(b'\x89PNG\r\n\x1a\n')
        assert int.from_bytes(data[16:20], 'big') == row['width']
        assert int.from_bytes(data[20:24], 'big') == row['height']
    docs = unpack(directory/'review-3.0.zip')
    assert docs == {k: v.encode() for k, v in kit['notes'].items()}
    assert json.loads(docs['frames.json']) == kit['reference']
    cases = json.loads(docs['decisions.json'])['rows']
    assert len(cases) == 8 and [r['key'] for r in cases if r['outcome'] == 'win'] == ['Q', 'D']
    assert [(r['key'], r['drop'], r['source']) for r in cases if r['target'] == 6 and r['seed'] == 6] == [
        ('D', 5, '-'), ('W', 0, 'spawn')]
    assert docs == {k[7:]: v for k, v in files.items() if k.startswith('review/')}
    assert docs['one-line.md'] == (directory/'一句话制作任务.md').read_bytes()
    assert status['task'] == '定制游戏制作任务.md'
    task = (directory/status['task']).read_text(encoding='utf-8')
    assert '    '+status['idea']+'\n' in task and task.count('风筝邮局') == 1
    assert '交换分工再玩' in task and '早按、晚按与松手' in task and '旋转连通' not in task
    guide = docs['one-line.md'].decode()
    assert guide[guide.index('## 给制作代理的任务'):guide.index('## 两个例子')].strip() in task
    demo = unpack(directory/status['zip'])
    assert len(demo) == 29 and demo['index.html'] == (directory/status['html']).read_bytes()
    assert json.loads(demo['brief.json'])['prompt'] == status['custom']
    assert 'MutationObserver' not in demo['index.html'].decode().split('</script>')[-2][-800:]
    for game, sample in zip(('tide', 'grove'), kit['samples']):
        src = {k[len(game)+1:]: v for k, v in files.items() if k.startswith(game+'/')}
        assert src.keys() == demo.keys()
        assert digest(src['index.html']) == sample['webSha256']
        assert json.loads(src['brief.json'])['prompt'] == sample['prompt']
        assert all(src[k] == v.encode() for k, v in kit['stock'][sample['world']]['files'].items())
    assert len(files) == 2 + 2 * len(demo) + len(docs)
    for result, archive in status['observations'].items():
        run = unpack(directory/archive)
        assert run.keys() == demo.keys() | {'tests/observed.lua', 'feedback.json'}
        assert all(run[k] == v for k, v in demo.items() if k not in ('README.md', 'tests/play.lua'))
        assert b"dofile('tests/observed.lua')" in run['tests/play.lua']
        obj = json.loads(run['feedback.json'])
        assert obj['fp'] == status['fp'] and obj['state'] == result
        assert (obj['level'], obj['summary']['actions'], obj['summary']['undos'], obj['summary']['net']) == (
            (1, 8, 1, 7) if result == 'loss' else (3, 1, 0, 1))
        assert obj['summary']['hintShows'] == 1
        assert ('自动验收样本' in obj['feedback']['note']) == (result == 'loss')
        assert b'input-text' not in run['tests/observed.lua'] and run['tests/observed.lua'].isascii()
    assessment = unpack(directory/'next-round.zip')
    entries = json.loads(assessment['observations.json'])['items']
    assert [(e['game'], e['topic'], len(e['frames'])) for e in entries] == [
        ('潮汐引灯', '合作', 1), ('萤火森语', '反馈', 3)]
    assert not entries[0]['note'] and '自动测试' in entries[1]['note']
    assert '优先核实《萤火森语》' in assessment['NEXT.md'].decode()
    for e in entries:
        for a, b in e['frames']:
            assert a in shots.values() and b in shots.values()
            assert a['fp'] == '917fab84' and b['fp'] == e['fp']
    print('PASS', len(files)+1, 'portable files,', len(shots), 'frame hashes,',
          len(docs), 'documents, 2 demos, 1 custom, 1 brief, 2 playtests, 2 judgments,',
          len(status['checks']), 'browser screenshots, rebuilt:', kit['reference']['rebuilt'])


if __name__ == '__main__':
    if not __debug__:
        raise RuntimeError('Assertions required for verification')
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('acceptance_directory', type=Path)
    parser.add_argument('bundle', type=Path)
    options = parser.parse_args()
    verify(options.acceptance_directory, options.bundle)
