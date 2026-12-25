// @status: active (2026-12-25; synthetic Codex log fixtures only)
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { mkdtempSync, writeFileSync, mkdirSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import * as zlib from 'node:zlib'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import { reviewSessions } from '../review-sessions.mjs'

const root = 'aaaaaaaa-0001'
const other = 'bbbbbbbb-0002'
const first = 'cccccccc-0003'
const secret = 'PRIVATE_TEST_CONTENT'
const entry = (time, type, payload = {}, kind = 'event_msg') =>
  ({ timestamp: new Date(time).toISOString(), type: kind, payload: { type, ...payload } })
const message = t => entry(t, 'item_completed', { item: { type: 'UserMessage', content: [secret] } })
const command = (a, b, exit = 0, thread_id) => entry(b, 'item_completed', {
  started_at_ms: a, completed_at_ms: b, thread_id,
  item: { type: 'CommandExecution', command: [secret], aggregated_output: secret, exit_code: exit },
})
const end = (t, duration_ms, type = 'task_complete') => entry(t, type, { duration_ms, turn_id: 't' })

function fixture() {
  const dir = mkdtempSync(join(tmpdir(), 'codex-review-'))
  return {
    dir,
    write(id, data, opts = {}) {
      const folder = join(dir, opts.day || '01')
      mkdirSync(folder, { recursive: true })
      const records = [{ type: 'session_meta', payload: { id, ...opts.meta } }, ...data]
      const json = records.map((r, ordinal) => JSON.stringify({ ordinal, ...r })).join('\r\n') + '\r\n'
      writeFileSync(join(folder, id + '.jsonl' + (opts.zip ? '.zst' : '')),
        opts.zip ? zlib.zstdCompressSync(json) : json)
    },
  }
}

test('all turns, nested agents, active gaps, overlap, aborted, unknown and privacy', async () => {
  const f = fixture()
  f.write(root, [
    message(1), command(50, 450), end(500, 500),
    entry(1500, 'task_started', { turn_id: 't' }), message(1501),
    entry(1510, 'custom_tool_call', { call_id: 'c' }, 'response_item'),
    entry(1710, 'custom_tool_call_output', { call_id: 'c', output: secret }, 'response_item'),
    end(2000, 500, 'turn_aborted'), message(3500),
    entry(3500, 'task_started', { turn_id: 'open' }),
  ])
  f.write(first, [command(0, 2000), message(50), command(300, 700, 1), command(0, 2000, 1, root)],
    { meta: { parent_thread_id: root, subagent_history_start_ordinal: 3 } })
  f.write('dddddddd-0004', [command(1400, 1590)], {
    day: '02', meta: { source: { subagent: { thread_spawn: { parent_thread_id: first } } } },
  })
  f.write(other, [message(1100), command(1600, 1810), end(1900, 900)])
  const result = await reviewSessions(f.dir, [root, other])
  const a = result.results[0]
  assert.equal(a.sources, 3)
  assert.deepEqual([a.users, a.afterFirstComplete, a.complete, a.aborted, a.unclosed], [3, 2, 1, 1, 1])
  assert.deepEqual([a.nonzero, a.commands, a.excludedHistoryEvents], [1, 3, 3])
  assert.deepEqual([a.activeMs, a.commandMs, a.machineMs, a.remainingMs], [1000, 540, 660, 340])
  assert.deepEqual([result.total.activeMs, result.total.machineMs], [1500, 760])
  for (const s of [root, other, first, secret, f.dir]) assert(!JSON.stringify(result).includes(s))
})

test('an ambiguous prefix, repeated selection or missing source cannot pass', async () => {
  const f = fixture()
  f.write(root, [])
  f.write(root + '2', [])
  await assert.rejects(reviewSessions(f.dir, ['aaaaaaaa']), /unambiguous/)
  await assert.rejects(reviewSessions(f.dir, [other]), /got 0/)
  await assert.rejects(reviewSessions(f.dir, ['a']), /Usage/)
  await assert.rejects(reviewSessions(f.dir, [root + '2', root + '2']), /Overlapping/)
})

test('real CLI, zstd, mixed endings, unknown time and overlapping compaction', {
  skip: !zlib.zstdCompressSync,
}, () => {
  const f = fixture()
  f.write(root, [
    message(10), command(10, 70), entry(80, 'item_completed', {
      started_at_ms: 50, completed_at_ms: 80, item: { type: 'ContextCompaction' },
    }), end(100, 100), end(400, undefined),
  ], { zip: true })
  const p = spawnSync(process.execPath, [
    fileURLToPath(new URL('../review-sessions.mjs', import.meta.url)), f.dir, root,
  ], { encoding: 'utf8' })
  assert.equal(p.status, 0, p.stderr)
  const [a] = JSON.parse(p.stdout).results
  assert.equal(a.compressed, 1)
  assert.equal(a.invalidTimes, 1)
  assert.deepEqual([a.activeMs, a.compactionMs, a.remainingMs], [100, 30, 30])
  assert(!p.stdout.includes(secret))
})
