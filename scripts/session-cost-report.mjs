// @status: active (2026-11-30; Codex JSONL timing, interval unions, no conversation bodies)
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

export function unionMs(intervals, from = -Infinity, to = Infinity) {
  const sorted = intervals.map(([a, b]) => [Math.max(a, from), Math.min(b, to)])
    .filter(([a, b]) => Number.isFinite(a) && Number.isFinite(b) && b > a)
    .sort((a, b) => a[0] - b[0])
  let total = 0, end = -Infinity
  for (const [a, b] of sorted) { total += Math.max(0, b - Math.max(a, end)); end = Math.max(end, b) }
  return total
}

export function analyze(events, stages = []) {
  const items = events.filter(e => e.type === 'event_msg' && e.payload?.type === 'item_completed')
    .map(e => ({ ...e.payload, time: e.timestamp }))
  const calls = new Map(), outer = []
  for (const e of events) {
    const p = e.payload ?? {}
    if (e.type !== 'response_item') continue
    if (['function_call', 'custom_tool_call'].includes(p.type))
      calls.set(p.call_id, { start: Date.parse(e.timestamp), name: p.name })
    if (['function_call_output', 'custom_tool_call_output'].includes(p.type) && calls.has(p.call_id)) {
      const output = typeof p.output === 'string' ? p.output : JSON.stringify(p.output ?? '')
      outer.push({ ...calls.get(p.call_id), end: Date.parse(e.timestamp),
        outputChars: output.length, truncated: /truncated output|output truncated/i.test(output) })
      calls.delete(p.call_id)
    }
  }
  const commands = items.filter(x => x.item.type === 'CommandExecution').map(x => ({
    start: x.started_at_ms, end: x.completed_at_ms,
    ms: x.completed_at_ms - x.started_at_ms, exit: x.item.exit_code,
    command: x.item.command?.at(-1) ?? '',
    outputChars: x.item.aggregated_output?.length ?? 0,
    truncated: /truncated output|output truncated/i.test(x.item.aggregated_output ?? ''),
  }))
  const turns = events.filter(e => e.type === 'event_msg' && e.payload?.type === 'task_complete')
    .map(e => ({ id: e.payload.turn_id, end: Date.parse(e.timestamp), ms: e.payload.duration_ms,
      start: Date.parse(e.timestamp) - e.payload.duration_ms }))
  const measure = ({ name, start, end }) => {
    start = typeof start === 'number' ? start : Date.parse(start)
    end = typeof end === 'number' ? end : Date.parse(end)
    const inside = commands.filter(c => c.start >= start && c.start < end)
    const toolMs = unionMs(outer.map(x => [x.start, x.end]), start, end)
    const machine = [...outer.map(x => [x.start, x.end]), ...commands.map(x => [x.start, x.end])]
    const compactionMs = unionMs(items.filter(x => x.item.type === 'ContextCompaction')
      .map(x => [x.started_at_ms, x.completed_at_ms]), start, end)
    return { name, start: new Date(start).toISOString(), end: new Date(end).toISOString(),
      wallMs: end - start, outerToolMs: toolMs, machineMs: unionMs(machine, start, end),
      commandUnionMs: unionMs(commands.map(x => [x.start, x.end]), start, end),
      compactionMs, remainingMs: end - start - unionMs([
        ...machine,
        ...items.filter(x => x.item.type === 'ContextCompaction')
          .map(x => [x.started_at_ms, x.completed_at_ms]),
      ], start, end), commands: inside.length,
      nonzeroCommands: inside.filter(x => x.exit !== undefined && x.exit !== 0).length,
      truncatedCommands: inside.filter(x => x.truncated).length,
      truncatedOuterOutputs: outer.filter(x => x.start >= start && x.start < end && x.truncated).length,
      commandOutputChars: inside.reduce((s, c) => s + c.outputChars, 0) }
  }
  const horizon = turns.at(-1)?.end ?? Infinity
  const seen = new Map()
  for (const c of commands.filter(c => c.start <= horizon)) {
    const key = c.command.replace(/\s+/g, ' ').trim()
    const group = seen.get(key) ?? { count: 0, ms: 0, command: key.slice(0, 300) }
    group.count++; group.ms += c.ms; seen.set(key, group)
  }
  const reads = new Map()
  for (const c of commands.filter(c => c.start <= horizon)) {
    for (const match of c.command.matchAll(/(?:Get-Content(?:\s+-\w+)*\s+)(?:'([^']+)'|"([^"]+)"|([^\s;]+))/gi)) {
      const path = (match[1] ?? match[2] ?? match[3]).replaceAll('\\', '/')
      reads.set(path, (reads.get(path) ?? 0) + 1)
    }
  }
  return { schema: 2, limitation: 'remainingMs is unassigned model/orchestration time, not measured thinking; machineMs unions outer tool calls and async command lifetimes; overlapping intervals count once; compaction can overlap a background command. Nonzero exits may be expected no-match. Historical command output may be truncated.',
    turns: turns.map((t, i) => measure({ ...t, name: `turn-${i + 1}` })),
    stages: stages.map(measure),
    repeats: [...seen.values()].filter(x => x.count > 1).sort((a, b) => b.count - a.count),
    repeatedReads: [...reads].filter(([, n]) => n > 1).sort((a, b) => b[1] - a[1]),
    commands: commands.filter(c => c.start <= horizon).map(c => ({ ...c,
      command: c.command.replace(/\s+/g, ' ').slice(0, 500) })),
    toolCalls: outer.filter(c => c.start <= horizon),
    compactions: items.filter(x => x.item.type === 'ContextCompaction')
      .map(x => ({ start: x.started_at_ms, end: x.completed_at_ms })),
  }
}

// A fork contains copied parent history with fresh timestamps. Local ordinals and
// item thread IDs identify what the child actually did; timing copied history
// would otherwise fabricate work at the spawn time.
export function ownEvents(events) {
  const meta = events.find(e => e.type === 'session_meta')?.payload ?? {}
  return events.filter(e => e.type === 'session_meta' ? e.payload?.id === meta.id :
    (meta.subagent_history_start_ordinal == null ||
      Number(e.ordinal) >= meta.subagent_history_start_ordinal) &&
    (e.payload?.thread_id == null || e.payload.thread_id === meta.id))
}

export function analyzeTeam(sessions, start, end) {
  const reports = sessions.map(({ path, events }) => {
    const meta = events.find(e => e.type === 'session_meta')?.payload ?? {}
    const own = ownEvents(events).filter(e => Date.parse(e.timestamp) <= end)
    const first = own.find(e => e.type === 'event_msg' && e.payload?.type === 'task_started')
    const last = own.filter(e => e.type === 'event_msg' && e.payload?.type === 'task_complete').at(-1)
    const activeStart = Math.max(start, first ? Date.parse(first.timestamp) : start)
    const activeEnd = Math.min(end, last ? Date.parse(last.timestamp) : end)
    const report = analyze(own, [{ name: meta.agent_path ?? '/root', start: activeStart, end: activeEnd }])
    return { path, id: meta.id, agent: meta.agent_path ?? '/root', report }
  })
  const commands = reports.flatMap(x => x.report.commands.map(c => ({ ...c, agent: x.agent })))
    .filter(c => c.start >= start && c.start <= end)
  const tools = reports.flatMap(x => x.report.toolCalls).filter(c => c.start <= end)
  const compactions = reports.flatMap(x => x.report.compactions)
  const intervals = [...commands, ...tools].map(c => [c.start, c.end])
  const machineMs = unionMs(intervals, start, end)
  const compactionMs = unionMs(compactions.map(c => [c.start, c.end]), start, end)
  const groups = new Map()
  for (const c of commands) {
    const key = c.command.replace(/\s+/g, ' ').trim()
    const a = groups.get(key) ?? []
    a.push(c); groups.set(key, a)
  }
  return {
    schema: 1, start: new Date(start).toISOString(), end: new Date(end).toISOString(),
    wallMs: end - start, machineMs, commandUnionMs: unionMs(commands.map(c => [c.start, c.end]), start, end),
    compactionMs, remainingMs: end - start - unionMs([
      ...intervals, ...compactions.map(c => [c.start, c.end])
    ], start, end),
    limitation: 'Team intervals overlap and are unioned once. Remaining time is unassigned, not measured thinking or automatically waste. Commands include nested processes only when the host recorded a CommandExecution item. Repeats may be justified by changed input.',
    sessions: reports.map(x => ({ path: x.path, id: x.id, agent: x.agent,
      ...x.report.stages[0], repeatedReads: x.report.repeatedReads })),
    commands: commands.sort((a, b) => a.start - b.start),
    toolCalls: tools.length, commandCount: commands.length,
    nonzeroCommands: commands.filter(c => c.exit != null && c.exit !== 0),
    truncatedCommands: commands.filter(c => c.truncated).length,
    truncatedTools: tools.filter(c => c.truncated).length,
    outputChars: commands.reduce((sum, c) => sum + c.outputChars, 0),
    repeats: [...groups].filter(([, a]) => a.length > 1)
      .map(([command, a]) => ({ command, count: a.length,
        cumulativeMs: a.reduce((sum, c) => sum + c.ms, 0), agents: [...new Set(a.map(c => c.agent))] }))
      .sort((a, b) => b.cumulativeMs - a.cumulativeMs)
  }
}

export function markdown(report) {
  const seconds = ms => (ms / 1000).toFixed(2)
  const updated = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai',
    year: 'numeric', month: '2-digit', day: '2-digit' })
    .format(new Date(report.turns.at(-1)?.end ?? Date.now()))
  const rows = xs => xs.map(x => `| ${x.name} | ${seconds(x.wallMs)} | ${seconds(x.machineMs)} | ${seconds(x.commandUnionMs)} | ${seconds(x.compactionMs)} | ${seconds(x.remainingMs)} | ${x.commands}/${x.nonzeroCommands}/${x.truncatedCommands}/${x.truncatedOuterOutputs} |`).join('\n')
  return `# 会话耗时账本\n\n> doc-type: R · status: active · updated: ${updated}\n> 状态：已验证的时间记录；阶段边界为人工分类，非因果结论。\n> 来源：Codex JSONL item_completed / tool calls / task_complete。\n\n${report.limitation}\n\n| 阶段 | 墙钟秒 | 工具与后台命令并集秒 | 命令并集秒（包含于前列） | 压缩秒 | 未归属秒 | 命令/非零/命令截断/外层截断 |\n|---|---:|---:|---:|---:|---:|---|\n${rows(report.turns)}\n${rows(report.stages)}\n\n阶段与整轮是两种视图，不相加。命令并集不再加到工具并集；压缩与后台命令可能重叠。命令截断与外层截断是两种载体，可能指向同一次输出，也不相加。\n`
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2)
  if (args.length < 2) throw Error('Usage: node scripts/session-cost-report.mjs <rollout.jsonl> <out-prefix> [stages.json]')
  const events = readFileSync(args[0], 'utf8').trim().split('\n').filter(Boolean).map(JSON.parse)
  const report = analyze(events, args[2] ? JSON.parse(readFileSync(args[2], 'utf8')) : [])
  mkdirSync(dirname(resolve(args[1])), { recursive: true })
  writeFileSync(args[1] + '.json', JSON.stringify(report, null, 2) + '\n')
  writeFileSync(args[1] + '.md', markdown(report))
  console.log(JSON.stringify({ turns: report.turns, stages: report.stages, repeatedReads: report.repeatedReads.slice(0, 12) }, null, 2))
}
