"""Exercise the picker with a private copy of both writable JSON files."""
import http.server
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import threading

root = Path(__file__).resolve().parent
scratch = root.parent / '.scratch'
scratch.mkdir(exist_ok=True)
work = Path(tempfile.mkdtemp(prefix='sfx-check-', dir=scratch))
for name in ('serve.py', 'e2e.mjs', 'index.html', 'catalog.json', 'profiles.json', 'choice.json'):
    shutil.copyfile(root / name, work / name)
handler = runpy.run_path(str(work / 'serve.py'))['Handler']
with http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = dict(os.environ, SFX_WEB_URL=f'http://127.0.0.1:{server.server_port}/')
    result = subprocess.run(['node', str(work / 'e2e.mjs')], env=env, timeout=100)
    server.shutdown()
raise SystemExit(result.returncode)
