// @status: active (2026-12-25; multi-turn Codex review, local sources, aggregates only)
import { createReadStream, readdirSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { resolve } from 'node:path'
import { createInterface } from 'node:readline'
import { fileURLToPath } from 'node:url'
import * as zlib from 'node:zlib'
import { unionMs } from './session-cost-report.mjs'

// Headers establish the tree, including children started on a different date.
// Read one rollout at a time. No raw prompts, commands, outputs or paths in the report.
export async function *rows(path) {
  const source = createReadStream(path)
  let stream = source
  if (path.endsWith('.zst')) {
    if (!zlib.createZstdDecompress) {
      source.destroy()
      throw Error('Compressed history requires Node.js with zstd support')
    }
    stream = zlib.createZstdDecompress()
    source.on('error', e => stream.destroy(e))
    source.pipe(stream)
  }
  const lines = createInterface({ input: stream, crlfDelay: Infinity })
  try {
    for await (const line of lines) if (line) yield line
  } finally {
    lines.close()
    stream.destroy()
    source.destroy()
  }
}

async function inventory(dir) {
  const files = readdirSync(dir, { recursive: true }).filter(p => /\.jsonl(?:\.zst)?$/.test(p))
  const sources = []
  for (const file of files.sort()) {
    const path = resolve(dir, file)
    for await (const line of rows(path)) {
      // The directory can also contain unrelated JSONL manifests.
      if (!line.includes('session_meta')) break
      const { type, payload: m } = JSON.parse(line)
      if (type === 'session_meta' && m?.id) sources.push({
        path, id: m.id, parent: m.parent_thread_id ?? m.source?.subagent?.thread_spawn?.parent_thread_id,
        first: m.subagent_history_start_ordinal, compressed: file.endsWith('.zst'),
      })
      break
    }
  }
  return sources
}

function team(sources, prefix) {
  const roots = sources.filter(s => s.id.startsWith(prefix))
  if (roots.length !== 1) throw Error('Expected one unambiguous root per prefix, got ' + roots.length)
  const group = new Set([roots[0]])
  const ids = new Set([roots[0].id])
  for (const s of group) {
    for (const child of sources) {
      if (child.parent !== s.id) continue
      if (ids.has(child.id)) throw Error('Duplicate or cyclic child history')
      ids.add(child.id)
      group.add(child)
    }
  }
  return [...group]
}

const fresh = () => ({
  windows: [], tools: [], commands: [], compactions: [], users: 0, lateUsers: 0, complete: 0,
  aborted: 0, unclosed: 0, invalidTimes: 0, nonzero: 0, truncated: 0, inherited: 0,
})

async function collect(source, isRoot) {
  const stats = fresh(), active = new Set(), pairs = new Map()
  const hash = createHash('sha256')
  let firstEnd = false
  for await (const line of rows(source.path)) {
    hash.update(line).update('\n')
    if (!line.includes('"event_msg"') && !line.includes('"response_item"')) continue
    const { type, ordinal, timestamp, payload: p } = JSON.parse(line)
    if ((source.first != null && !(ordinal >= source.first)) ||
        (p.thread_id != null && p.thread_id !== source.id)) {
      stats.inherited++
      continue
    }
    const time = Date.parse(timestamp)
    if (type === 'response_item') {
      if (!p.call_id) continue
      if (p.type === 'function_call' || p.type === 'custom_tool_call') pairs.set(p.call_id, time)
      if ((p.type === 'function_call_output' || p.type === 'custom_tool_call_output') &&
          pairs.has(p.call_id)) {
        stats.tools.push([pairs.get(p.call_id), time])
        pairs.delete(p.call_id)
      }
      continue
    }
    if (type !== 'event_msg') continue
    if (p.type === 'task_started') active.add(p.turn_id)
    if (p.type === 'task_complete' || p.type === 'turn_aborted') {
      active.delete(p.turn_id)
      if (p.type === 'task_complete') {
        stats.complete++
        firstEnd = true
      } else stats.aborted++
      if (Number.isFinite(time) && Number.isFinite(p.duration_ms) && p.duration_ms >= 0) {
        stats.windows.push([time - p.duration_ms, time])
      } else stats.invalidTimes++
    }
    if (p.type !== 'item_completed') continue
    const item = p.item
    if (isRoot && item.type === 'UserMessage') {
      stats.users++
      if (firstEnd) stats.lateUsers++
    }
    if (item.type === 'CommandExecution') {
      stats.commands.push([p.started_at_ms, p.completed_at_ms])
      if (item.exit_code != null && item.exit_code !== 0) stats.nonzero++
      if (/truncated output|output truncated/i.test(item.aggregated_output ?? '')) stats.truncated++
    }
    if (item.type === 'ContextCompaction') stats.compactions.push([p.started_at_ms, p.completed_at_ms])
  }
  stats.unclosed = active.size
  stats.digest = hash.digest('hex')
  return stats
}

// Cut each team's machine intervals to its own root turns BEFORE the global union.
// A gap while waiting for the next user input must not be charged to another project.
function clip(intervals, windows) {
  const kept = []
  for (const [a, b] of intervals) {
    if (!Number.isFinite(a) || !Number.isFinite(b)) continue
    for (const [x, y] of windows) if (a < y && b > x) kept.push([Math.max(a, x), Math.min(b, y)])
  }
  return kept
}

function combine(sessions) {
  const root = sessions[0], result = fresh()
  for (const s of sessions) {
    for (const k of ['commands', 'tools', 'compactions']) result[k].push(...clip(s[k], root.windows))
    for (const k of ['nonzero', 'truncated', 'inherited']) result[k] += s[k]
  }
  for (const k of ['users', 'lateUsers', 'complete', 'aborted', 'unclosed', 'invalidTimes', 'windows'])
    result[k] = root[k]
  result.sources = sessions.length
  result.commandCount = sessions.reduce((n, s) => n + s.commands.length, 0)
  result.compactionCount = sessions.reduce((n, s) => n + s.compactions.length, 0)
  return result
}

function summarize(teams) {
  const sum = key => teams.reduce((n, s) => n + s[key], 0)
  const intervals = key => teams.flatMap(t => t[key])
  const activeMs = unionMs(intervals('windows'))
  const commands = intervals('commands'), machine = commands.concat(intervals('tools'))
  const compactions = intervals('compactions')
  return {
    sources: sum('sources'), users: sum('users'), afterFirstComplete: sum('lateUsers'),
    complete: sum('complete'), aborted: sum('aborted'), unclosed: sum('unclosed'),
    invalidTimes: sum('invalidTimes'), activeMs, machineMs: unionMs(machine),
    commandMs: unionMs(commands), compactionMs: unionMs(compactions),
    remainingMs: activeMs - unionMs(machine.concat(compactions)),
    commands: sum('commandCount'), nonzero: sum('nonzero'), truncated: sum('truncated'),
    compactions: sum('compactionCount'), excludedHistoryEvents: sum('inherited'),
  }
}

export async function reviewSessions(dir, prefixes) {
  if (!prefixes.length || prefixes.some(x => !/^[a-f0-9-]{8,36}$/i.test(x)))
    throw Error('Usage: node scripts/review-sessions.mjs <session-directory> <root-id-prefix ...> (8+ characters)')
  const sources = await inventory(dir)
  const groups = prefixes.map(id => team(sources, id))
  if (new Set(groups.flat().map(s => s.id)).size !== groups.flat().length)
    throw Error('Overlapping or duplicate session selection')
  const results = [], teams = []
  for (const group of groups) {
    const sessions = []
    for (const s of group) sessions.push(await collect(s, s === group[0]))
    const stats = combine(sessions)
    teams.push(stats)
    results.push({
      index: results.length + 1, ...summarize([stats]),
      compressed: group.filter(s => s.compressed).length,
      sha256: createHash('sha256').update(sessions.map(s => s.digest).sort().join('\n')).digest('hex'),
    })
  }
  return {
    schema: 1,
    basis: 'Root UserMessage items and closed root turns (completed + aborted). Counts include all own command events, even outside timed windows. Durations union matching intervals within each team, then across teams. Remaining time is unassigned. Nonzero exits can be expected. SHA-256 covers sorted per-source digests of nonempty LF-normalized JSON lines.',
    total: summarize(teams), results,
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [, , dir, ...prefixes] = process.argv
  try {
    console.log(JSON.stringify(await reviewSessions(dir, prefixes), null, 2))
  } catch (e) {
    console.error(e.name === 'SyntaxError' ? 'Malformed session JSON, check local sources' : e.message)
    process.exitCode = 1
  }
}
