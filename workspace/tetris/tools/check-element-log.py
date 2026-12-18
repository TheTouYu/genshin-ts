"""Use the actual Lua emitter and the GIA reader's assembler, with and without a dropped part."""
from pathlib import Path
import re
import runpy
import subprocess

root = Path(__file__).resolve().parents[1]
collect = runpy.run_path(str(root / 'tools' / 'element-log.py'))['collect_stats']
out = subprocess.check_output(['lua53', 'tests-lua/element_garden_test.lua', '--samples'], cwd=root)
rows = [(i, i, dict(re.findall(r'(\w+)=([0-9A-Za-z.,_/-]+)', line)))
        for i, line in enumerate(out.decode('utf8').splitlines()) if line.startswith('element-stat ')]
samples, incomplete = collect(rows)
assert not incomplete and len(samples) == 4
a, b, final, other = samples
assert a['sources']['active'] == {'charged': 3} and a['sources']['air'] == {'melt': 1}
assert len(a['sources']['gift']) == 17 and a['sources']['gift']['pulse'] == 2
assert final['sources']['gift']['pulse'] == 3 and final['phase'] == 'left'
assert final['sources']['directHp'] == {'charged': 42}
assert a['values']['match'] == '1/2/0/3' and other['values']['side'] == 2
partial, skipped = collect(rows[:1] + rows[2:])
assert partial == [b, final, other] and skipped
short, missing = collect(rows[:-1])
assert short == [a, b, final] and not missing
print(f'{len(rows)} parts, {len(samples)} complete board samples, isolated a missing middle part')
