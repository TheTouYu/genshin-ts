// @status: active (2026-12-01; team timing and inherited history regression)
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { ownEvents, analyzeTeam } from '../session-cost-report.mjs'

const event = (ms, type, payload, ordinal) => ({ timestamp: new Date(ms).toISOString(),
  type, payload, ordinal })
const command = (thread, start, end, ordinal = 20) => event(end, 'event_msg', {
  type: 'item_completed', thread_id: thread, started_at_ms: start, completed_at_ms: end,
  item: { type: 'CommandExecution', command: ['node', 'worker'], exit_code: 0 }
}, ordinal)

test('forked parent history is excluded by ordinal and thread ownership', () => {
  const meta = event(100, 'session_meta', { id: 'child', subagent_history_start_ordinal: 10 }, 0)
  const inherited = command('parent', 0, 100000, 2)
  const spoofed = command('parent', 0, 200000, 12)
  const actual = command('child', 100, 200, 14)
  assert.deepEqual(ownEvents([meta, inherited, spoofed, actual]), [meta, actual])
})

test('team work is unioned across agents and never summed as serial work', () => {
  const root = [event(0, 'session_meta', { id: 'root' }, 0), command('root', 0, 600)]
  const child = [event(100, 'session_meta', { id: 'child', agent_path: '/root/child',
    subagent_history_start_ordinal: 10 }, 0), command('root', 0, 9000, 2),
  event(100, 'event_msg', { type: 'task_started' }, 10), command('child', 400, 800),
  event(900, 'event_msg', { type: 'task_complete', duration_ms: 800 }, 22)]
  const report = analyzeTeam([{ path: 'root', events: root }, { path: 'child', events: child }], 0, 1000)
  assert.equal(report.commandCount, 2)
  assert.equal(report.commandUnionMs, 800)
  assert.equal(report.machineMs, 800)
  assert.equal(report.remainingMs, 200)
  assert.equal(report.sessions[1].wallMs, 800)
})

test('outer calls and background commands overlap once; no body or reasoning in output', () => {
  const events = [event(0, 'session_meta', { id: 'root' }, 0),
    event(100, 'response_item', { type: 'function_call', call_id: 'c', name: 'exec' }, 1),
    event(300, 'response_item', { type: 'function_call_output', call_id: 'c', output: 'private raw body' }, 2),
    event(400, 'response_item', { type: 'reasoning', text: 'private reasoning body' }, 3),
    command('root', 200, 900)]
  const report = analyzeTeam([{ path: 'root', events }], 0, 1000)
  assert.equal(report.machineMs, 800)
  assert.equal(report.remainingMs, 200)
  assert(!JSON.stringify(report).includes('private'))
})
