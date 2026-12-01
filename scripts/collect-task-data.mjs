// @status: active (2026-12-01; frozen Codex task data, team timing and bounded output)
import assert from 'node:assert/strict'
import { readFileSync, writeFileSync, readdirSync, mkdirSync, statSync, existsSync } from 'node:fs'
import { join, resolve, basename } from 'node:path'
import { tmpdir } from 'node:os'
import { createHash } from 'node:crypto'
import { analyzeTeam } from './session-cost-report.mjs'

const [sourceDir, rootId, outDir] = process.argv.slice(2)
assert(sourceDir && rootId && outDir,
  'Usage: node scripts/collect-task-data.mjs <session-directory> <root-id> <output-directory>')
const sha = b => createHash('sha256').update(b).digest('hex')
const sources = readdirSync(sourceDir).filter(n => n.endsWith('.jsonl')).map(name => {
  const path = resolve(sourceDir, name), bytes = readFileSync(path)
  const lines = bytes.toString('utf8').trimEnd().split('\n')
  const events = lines.map(JSON.parse), meta = events[0].payload
  return { path, bytes, lines, events, meta }
}).filter(s => s.meta.id === rootId || s.meta.parent_thread_id === rootId)
const root = sources.find(s => s.meta.id === rootId)
assert(root, 'Root session not found')
const complete = root.events.find(e => e.type === 'event_msg' && e.payload?.type === 'task_complete')
assert(complete, 'First task has not completed; choose a completed task')
const end = Date.parse(complete.timestamp), start = end - complete.payload.duration_ms
const frozen = join(tmpdir(), 'genshin-ts-task-audit', rootId, String(end))
mkdirSync(frozen, { recursive: true }); mkdirSync(outDir, { recursive: true })
const inventory = [], bounded = []
for (const source of sources) {
  const selected = source.events.map((e, index) => ({e, line: source.lines[index]}))
    .filter(x => Date.parse(x.e.timestamp) <= end)
  const bytes = Buffer.from(selected.map(x => x.line).join('\n') + '\n')
  const snapshot = join(frozen, basename(source.path))
  writeFileSync(snapshot, bytes)
  inventory.push({ source: source.path, snapshot, id: source.meta.id,
    agent: source.meta.agent_path ?? '/root', bytes: bytes.length, sha256: sha(bytes),
    records: selected.length, inheritedBeforeOrdinal: source.meta.subagent_history_start_ordinal ?? null })
  bounded.push({ path: snapshot, events: selected.map(x => x.e) })
}
const report = analyzeTeam(bounded, start, end)
const users = root.events.filter(e => e.type === 'event_msg' && e.payload?.type === 'item_completed' &&
  e.payload.item?.type === 'UserMessage' && Date.parse(e.timestamp) <= end)
  .map(e => ({ time: e.timestamp, text: e.payload.item.content.map(c => c.text ?? '').join('\n') }))
const messages = root.events.filter(e => e.type === 'event_msg' && e.payload?.type === 'item_completed' &&
  e.payload.item?.type === 'AgentMessage' && Date.parse(e.timestamp) <= end)
  .map(e => ({ time: e.timestamp, phase: e.payload.item.phase,
    text: e.payload.item.content.map(c => c.text ?? '').join('\n') }))
const manifest = { schema: 1, taskId: complete.payload.turn_id, rootId,
  start: report.start, end: report.end, sources: inventory,
  privacy: 'Full immutable JSONL snapshots remain outside repository; report contains actions and aggregate timing, no reasoning text.',
  completeness: { sessions: sources.length, rawRecords: inventory.reduce((n, s) => n + s.records, 0),
    humanMessages: users.length, rootMessages: messages.length } }
// Preserve artifact identities separately from the frozen conversation. The
// original evidence stays in place; a migration does not rewrite its historical paths.
manifest.artifacts = []
for (const directory of ['examples/football/evidence/session-3560-20261201',
  'examples/football/evidence/latency-20261201']) {
  if (!existsSync(directory)) continue
  for (const name of readdirSync(directory)) {
    const path = join(directory, name)
    if (!statSync(path).isFile()) continue
    const bytes = readFileSync(path)
    manifest.artifacts.push({ path: resolve(path), bytes: bytes.length, sha256: sha(bytes) })
  }
}
for (const [name, value] of [['source-manifest', manifest], ['team-cost', report],
  ['user-messages', users], ['root-messages', messages]])
  writeFileSync(join(outDir, name + '.json'), JSON.stringify(value, null, 2) + '\n', 'utf8')
console.log(JSON.stringify({ sessions: sources.length, wallSeconds: report.wallMs / 1000,
  teamMachineSeconds: report.machineMs / 1000, commandUnionSeconds: report.commandUnionMs / 1000,
  compactionSeconds: report.compactionMs / 1000, unassignedSeconds: report.remainingMs / 1000,
  commands: report.commandCount, nonzero: report.nonzeroCommands.length,
  truncatedCommands: report.truncatedCommands, truncatedTools: report.truncatedTools,
  outputChars: report.outputChars, report: resolve(outDir, 'team-cost.json') }, null, 2))
