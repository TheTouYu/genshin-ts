// @status: active (2026-12-02; ticket30/33 proof gates, scope preservation and CLI idempotence)
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { spawnSync } from 'node:child_process'
import { readFileSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { planRelease, readReleaseContext, releaseUpdates, replaceOnce } from '../../examples/football/scripts/sync-release-status.mjs'
import { releaseFixture } from './fixtures/release-status-fixture.mjs'

const date = '2026-12-02'
for (const ticket of [30, 33]) test(`independent explicit ticket${ticket}: derives links, preserves other lines/tails, idempotent without Git`, () => {
  const f = releaseFixture(ticket)
  try {
    const plan = planRelease(f.root, f.evidence, date), u = plan.updates
    assert.equal(plan.state, 'deployed'); assert.equal(plan.contextMode, 'explicit'); assert.equal(u.size, 10)
    assert.match(u.get(f.context.report), new RegExp(`票${ticket}已部署并实际回读；游戏行为待验`))
    assert.match(u.get('docs/longtask/INDEX.md'), /`football` \*\*等用户\*\* ｜ `sim-2d` 等用户 ｜ `gui-agi` 暂停/)
    assert.match(u.get('docs/longtask/LINES.md'), /\| `football` \| Football name \| Goal \| Criteria \|/)
    for (const p of ['docs/longtask/LINES.md', 'docs/longtask/03-state.md', 'docs/longtask/05-open.md'])
      assert.deepEqual(u.get(p).split('\n').filter(s => s.includes('OTHER')), f.read(p).split('\n').filter(s => s.includes('OTHER')))
    for (const [p, marker] of [['.scratch/football-v2/BOARD.md', '## 历史基线'], ['examples/football/PROGRESS.md', '## 历史状态'],
      ['docs/longtask/dossiers/football-v3.md', '## 2026-11-30：3537'], [f.context.report, 'DETAILED REPORT:'], [f.context.ticketPath, 'TICKET TAIL']])
      assert.equal(u.get(p).slice(u.get(p).indexOf(marker)), f.read(p).slice(f.read(p).indexOf(marker)))
    for (const [p, before] of Object.entries(f.documents)) assert.equal(f.read(p), before, `preview wrote ${p}`)
    for (const [p, text] of u) {
      if (p !== f.context.report) assert(!text.includes('DETAILED REPORT:'))
      f.write(p, text)
    }
    assert.deepEqual([...releaseUpdates(f.root, f.evidence, date)], [...u])
    assert(![...u.values()].some(s => /d610dd95|roster-snapshot|REPAIR-20261130/.test(s)))
  } finally { f.cleanup() }
})

test('missing actual proof remains awaiting-readback and never claims deployed; legacy fallback only exact ticket30 directory', () => {
  for (const explicit of [false, true]) {
    const f = releaseFixture(explicit ? 33 : 30, { explicit, actual: false })
    try {
      const plan = planRelease(f.root, f.evidence, date)
      assert.equal(plan.state, 'awaiting-readback'); assert.equal(plan.updates.size, explicit ? 10 : 9)
      const receipt = plan.updates.get(`${f.evidence}/release-status.md`)
      assert.match(receipt, /实际回读待核/); assert.doesNotMatch(receipt, /已部署/)
      if (!explicit) assert.equal(plan.contextMode, 'bounded-legacy-ticket30')
      else {
        rmSync(join(f.root, f.evidence, 'release-context.json'))
        assert.throws(() => planRelease(f.root, f.evidence, date), /release-context.json required/)
      }
    } finally { f.cleanup() }
  }
})

test('legacy input graph descriptors are distinct from verified node counts', () => {
  const f = releaseFixture(30, { explicit: false, actual: false })
  try {
    f.editJson('candidate-manifest', v => v.graphs = [{ id: 1082130436, path: 'historical/input.gia', sha256: 'a'.repeat(64) }])
    assert.equal(planRelease(f.root, f.evidence, date).state, 'awaiting-readback')
  } finally { f.cleanup() }
})

test('deployment context preflight needs no manifests and requires existing report/ticket files', () => {
  const f = releaseFixture(33)
  try {
    for (const name of ['candidate-manifest', 'candidate-verification', 'deployment-manifest', 'actual-verification'])
      rmSync(join(f.root, f.evidence, `${name}.json`))
    assert.deepEqual(readReleaseContext(f.evidence, { root: f.root, required: true }), f.context)
    rmSync(join(f.root, f.context.report))
    assert.throws(() => readReleaseContext(f.evidence, { root: f.root, required: true }), /report file missing/)
  } finally { f.cleanup() }
  const legacy = releaseFixture(30, { explicit: false })
  try { assert.throws(() => readReleaseContext(legacy.evidence, { root: legacy.root, required: true }), /release-context.json required/) }
  finally { legacy.cleanup() }
})

const invalidProofs = [
  ['candidate-manifest', v => delete v.sha256, /SHA256|type string/],
  ['candidate-manifest', v => v.bytes = 0, /candidate bytes/],
  ['deployment-manifest', v => v.status = 'PREPARED', /Deployment structure/],
  ['deployment-manifest', v => v.candidateSha256 = 'b'.repeat(64), /Deployment SHA/],
  ['deployment-manifest', v => v.bytes++, /Deployment bytes/],
  ['candidate-verification', v => v.status = 'FAIL', /Candidate proof failed/],
  ['candidate-verification', v => v.sha256 = 'b'.repeat(64), /Candidate proof SHA/],
  ['candidate-verification', v => v.bytes++, /Candidate proof bytes/],
  ['candidate-verification', v => v.graphs.loop = 0, /Invalid graph nodes/],
  ['actual-verification', v => v.status = 'FAIL', /Actual proof failed/],
  ['actual-verification', v => v.mode = 'candidate', /Actual proof mode/],
  ['actual-verification', v => v.deployed = false, /Actual deployed proof/],
  ['actual-verification', v => v.actualReadback = false, /Actual readback proof/],
  ['actual-verification', v => v.sha256 = 'b'.repeat(64), /Actual proof SHA/],
  ['actual-verification', v => v.bytes++, /Actual proof bytes/],
  ['actual-verification', v => v.graphs.loop++, /Actual graph/],
  ['actual-verification', v => v.sourceSha256 = 'b'.repeat(64), /source SHA/],
]
test('all proof mutations reject before producing document updates', () => {
  for (const [name, mutate, error] of invalidProofs) {
    const f = releaseFixture(33)
    try { f.editJson(name, mutate); assert.throws(() => planRelease(f.root, f.evidence, date), error, name) }
    finally { f.cleanup() }
  }
})

test('source identity still cross-checks proofs when candidate omits optional source SHA', () => {
  const f = releaseFixture(33)
  try {
    f.editJson('candidate-manifest', v => delete v.sourceSha256)
    f.editJson('actual-verification', v => v.sourceSha256 = 'b'.repeat(64))
    assert.throws(() => planRelease(f.root, f.evidence, date), /source SHA/)
  } finally { f.cleanup() }
})

test('context traversal, unsafe table content and wrong-line open IDs reject', () => {
  for (const change of [v => v.report = '../outside.md', v => v.ticketPath = 'C:/outside.md',
    v => v.summary = 'bad|cell', v => v.next = 'bad\nrow', v => v.openIds = ['O-2026-12-01-99'],
    v => v.openIds = ['O-2026-12-01-33', 'O-2026-12-01-33']]) {
    const f = releaseFixture(33)
    try { f.editJson('release-context', change); assert.throws(() => planRelease(f.root, f.evidence, date)) }
    finally { f.cleanup() }
  }
  const f = releaseFixture(33)
  try { assert.throws(() => planRelease(f.root, '../outside', date), /traversal/) }
  finally { f.cleanup() }
})

test('missing or duplicate exact anchors fail closed, including INDEX and open items', () => {
  for (const [p, marker] of [['docs/longtask/INDEX.md', '| **本会话在哪条线** |'],
    ['docs/longtask/LINES.md', '| `football` |'], ['docs/longtask/05-open.md', '| O-2026-12-01-33 |'],
    ['issues/ticket33.md', '> 状态：']]) for (const mode of ['missing', 'duplicate']) {
    const f = releaseFixture(33)
    try {
      const original = f.read(p), row = original.split('\n').find(s => s.startsWith(marker))
      f.write(p, mode === 'missing' ? original.replace(row, '') : original + row + '\n')
      assert.throws(() => planRelease(f.root, f.evidence, date), /anchor|Missing football|Missing open/)
    } finally { f.cleanup() }
  }
  assert.throws(() => replaceOnce('a a', /a/, 'b', 'fixture'), /found 2/)
})

test('real CLI preview leaves fixture untouched, writes once, then returns zero changes with single-line JSON', () => {
  const f = releaseFixture(33)
  try {
    const script = 'examples/football/scripts/sync-release-status.mjs'
    f.write(script, readFileSync(new URL('../../' + script, import.meta.url), 'utf8'))
    const run = args => {
      const r = spawnSync(process.execPath, [join(f.root, script), f.evidence, ...args], { cwd: f.root, encoding: 'utf8' })
      assert.equal(r.status, 0, r.stderr); assert.equal(r.stdout.trim().split('\n').length, 1)
      return JSON.parse(r.stdout)
    }
    const preview = run([])
    assert.equal(preview.state, 'deployed'); assert.equal(preview.changed.length, 10); assert.equal(preview.mode, 'preview')
    for (const [p, before] of Object.entries(f.documents)) assert.equal(f.read(p), before)
    const write = run(['--write-docs']), second = run(['--write-docs'])
    assert.equal(write.changed.length, 10); assert.deepEqual(second.changed, [])
  } finally { f.cleanup() }
})
