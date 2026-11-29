// @status: active (2026-11-30; real Git repos and timing overlap regression)
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { spawnSync } from 'node:child_process'
import { mkdtempSync, writeFileSync, readFileSync, mkdirSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import { commitScoped } from '../commit-scoped.mjs'
import { analyze, unionMs } from '../session-cost-report.mjs'
import { releaseUpdates, replaceOnce } from '../../examples/football/scripts/sync-release-status.mjs'

test('timing unions overlap and async commands; does not call residual thinking', () => {
  assert.equal(unionMs([[0, 10], [5, 20], [40, 60]], 0, 50), 30)
  const e = (timestamp, type, payload) => ({ timestamp: new Date(timestamp).toISOString(), type, payload })
  const r = analyze([
    e(0, 'response_item', { type: 'custom_tool_call', call_id: 'a', name: 'exec' }),
    e(1000, 'response_item', { type: 'custom_tool_call_output', call_id: 'a', output: 'Warning: truncated output' }),
    e(5000, 'event_msg', { type: 'item_completed', started_at_ms: 500, completed_at_ms: 5000,
      item: { type: 'CommandExecution', command: ['pwsh', 'node worker'], exit_code: 0 } }),
    e(10000, 'event_msg', { type: 'task_complete', duration_ms: 10000, turn_id: 't' }),
  ])
  assert.equal(r.turns[0].machineMs, 5000)
  assert.equal(r.turns[0].remainingMs, 5000)
  assert.equal(r.turns[0].truncatedOuterOutputs, 1)
})

function repo() {
  const cwd = mkdtempSync(join(tmpdir(), 'gsts-process-test-'))
  const git = (...args) => {
    const r = spawnSync('git', args, { cwd, encoding: 'utf8' })
    assert.equal(r.status, 0, r.stderr || r.stdout); return r.stdout.trim()
  }
  git('init', '-q'); git('config', 'user.name', 'Test'); git('config', 'user.email', 'test@example.invalid')
  git('config', 'commit.gpgsign', 'false')
  for (const name of ['own', 'other', 'stale']) writeFileSync(join(cwd, name), name + '\n')
  git('add', '.'); git('commit', '-qm', 'base')
  return { cwd, git }
}

test('scoped commit preserves staged other work and new staged file outside scope', () => {
  const { cwd, git } = repo()
  try {
    writeFileSync(join(cwd, 'own'), 'own-new\n')
    writeFileSync(join(cwd, 'other'), 'other-staged\n'); git('add', 'other')
    writeFileSync(join(cwd, 'other'), 'other-unstaged\n')
    writeFileSync(join(cwd, 'new-other'), 'new-staged\n'); git('add', 'new-other')
    const index = git('ls-files', '-s', 'other', 'new-other')
    const r = commitScoped({ cwd, paths: ['own'], message: 'scoped' })
    assert.deepEqual(r.paths, ['own'])
    assert.equal(git('diff-tree', '--no-commit-id', '--name-only', '-r', 'HEAD'), 'own')
    assert.equal(git('ls-files', '-s', 'other', 'new-other'), index)
    assert.equal(readFileSync(join(cwd, 'other'), 'utf8'), 'other-unstaged\n')
    assert.equal(git('diff', '--cached', '--name-only', '--', 'own'), '')
  } finally { rmSync(cwd, { recursive: true, force: true }) }
})

test('new selected file commits, hook rejection leaves HEAD and main index untouched', () => {
  const { cwd, git } = repo()
  try {
    writeFileSync(join(cwd, 'added'), 'added\n')
    let r = commitScoped({ cwd, paths: ['added'], check: true })
    assert.deepEqual(r.paths, ['added'])
    const before = git('rev-parse', 'HEAD'), index = git('ls-files', '-s')
    mkdirSync(join(cwd, '.git/hooks'), { recursive: true })
    writeFileSync(join(cwd, '.git/hooks/pre-commit'), '#!/bin/sh\nexit 19\n', { mode: 0o755 })
    assert.throws(() => commitScoped({ cwd, paths: ['added'], message: 'blocked' }), /failed/)
    assert.equal(git('rev-parse', 'HEAD'), before)
    assert.equal(git('ls-files', '-s'), index)
    writeFileSync(join(cwd, '.git/hooks/pre-commit'), '#!/bin/sh\nexit 0\n', { mode: 0o755 })
    r = commitScoped({ cwd, paths: ['added'], message: 'added' })
    assert.deepEqual(r.paths, ['added'])
    assert.equal(git('show', 'HEAD:added'), 'added')
  } finally { rmSync(cwd, { recursive: true, force: true }) }
})

test('scoped commit handles selected staged addition and deletion; exact scope only', () => {
  const { cwd, git } = repo()
  try {
    writeFileSync(join(cwd, 'added'), 'staged\n'); git('add', 'added')
    rmSync(join(cwd, 'stale'))
    const r = commitScoped({ cwd, paths: ['added', 'stale'], message: 'add and remove' })
    assert.deepEqual(r.paths, ['added', 'stale'])
    assert.equal(git('diff', '--cached', '--name-only'), '')
    assert.throws(() => commitScoped({ cwd, paths: ['../outside'], check: true }), /escapes/)
    assert.throws(() => commitScoped({ cwd, paths: ['*'], check: true }), /exact/)
    assert.deepEqual(commitScoped({ cwd, paths: ['own'], check: true }).paths, [])
  } finally { rmSync(cwd, { recursive: true, force: true }) }
})

test('release docs derive from proof once, preserve other lines; fail closed on stale proof', () => {
  const { cwd } = repo()
  const source = new URL('../../', import.meta.url)
  const paths = ['.scratch/football-v2/BOARD.md', '.scratch/football-v2/issues/30-roster-force-pc-rescue.md',
    'examples/football/PROGRESS.md', 'examples/football/REPAIR-20261130.md',
    'docs/longtask/dossiers/football-v3.md', 'docs/longtask/LINES.md',
    'docs/longtask/03-state.md', 'docs/longtask/05-open.md']
  const evidence = 'examples/football/evidence/coop-20261129'
  try {
    for (const p of [...paths, ...['candidate-manifest.json', 'candidate-verification.json',
      'deployment-manifest.json'].map(p => `${evidence}/${p}`)]) {
      const target = join(cwd, p)
      mkdirSync(join(target, '..'), { recursive: true })
      writeFileSync(target, readFileSync(new URL(p, source)))
    }
    const updates = releaseUpdates(cwd, evidence, '2026-11-30')
    assert.equal(updates.size, 9)
    const old = readFileSync(join(cwd, 'docs/longtask/LINES.md'), 'utf8').replaceAll('\r\n', '\n')
    assert.deepEqual(updates.get('docs/longtask/LINES.md').split('\n').filter(l => !l.startsWith('| `football`')),
      old.split('\n').filter(l => !l.startsWith('| `football`')))
    for (const [p, text] of updates) writeFileSync(join(cwd, p), text)
    assert.deepEqual([...releaseUpdates(cwd, evidence, '2026-11-30')], [...updates])
    const dossier = join(cwd, 'docs/longtask/dossiers/football-v3.md')
    writeFileSync(dossier, readFileSync(dossier, 'utf8') + '\n## Future evidence\nPreserve this later section.\n')
    assert.match(releaseUpdates(cwd, evidence, '2026-11-30').get('docs/longtask/dossiers/football-v3.md'),
      /## Future evidence\nPreserve this later section\.\n$/)
    const manifestPath = join(cwd, evidence, 'deployment-manifest.json')
    const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'))
    manifest.candidateSha256 = 'mismatch'; writeFileSync(manifestPath, JSON.stringify(manifest))
    assert.throws(() => releaseUpdates(cwd, evidence, '2026-11-30'), /Assertion/)
    assert.throws(() => replaceOnce('anchor anchor', /anchor/, 'x', 'fixture'), /found 2/)
    assert.throws(() => replaceOnce('other', /anchor/, 'x', 'fixture'), /found 0/)
  } finally { rmSync(cwd, { recursive: true, force: true }) }
})
