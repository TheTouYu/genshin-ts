// @status: active (2026-12-02; context/proof-derived repository docs only, no game writes)
import assert from 'node:assert/strict'
import { existsSync, readFileSync, realpathSync, statSync, writeFileSync } from 'node:fs'
import { dirname, isAbsolute, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

export function replaceOnce(text, pattern, value, label) {
  const hits = [...text.matchAll(new RegExp(pattern.source, pattern.flags.replace('g', '') + 'g'))]
  assert.equal(hits.length, 1, `Expected one anchor: ${label}, found ${hits.length}`)
  return text.replace(pattern, () => value)
}

const legacyEvidence = 'examples/football/evidence/coop-20261129'
const legacyContext = {
  ticket: 30, ticketPath: '.scratch/football-v2/issues/30-roster-force-pc-rescue.md',
  report: 'examples/football/REPAIR-20261130.md', summary: '双席位、施力快照与PC救援',
  next: '重载后PC＋手机合测，核对带球、施力与重进。',
  openIds: ['O-2026-11-26-1', 'O-2026-11-28-1'],
}

const repositoryRoot = resolve(fileURLToPath(new URL('../../../', import.meta.url)))
function releaseFiles(root) {
  root = realpathSync(root)
  const inside = (p, label) => {
    assert.equal(typeof p, 'string', `${label} must be a path`)
    assert(p && !p.split(/[\\/]/).includes('..'), `${label} traversal is forbidden`)
    const absolute = resolve(root, p)
    const rel = relative(root, absolute)
    assert(rel && !isAbsolute(rel) && !rel.startsWith('..'), `${label} must be inside repository`)
    if (existsSync(absolute)) {
      const physical = relative(root, realpathSync(absolute))
      assert(physical && !isAbsolute(physical) && !physical.startsWith('..'), `${label} escapes repository`)
    }
    return rel.replaceAll('\\', '/')
  }
  const read = p => readFileSync(resolve(root, inside(p, 'Document')), 'utf8').replaceAll('\r\n', '\n')
  return { root, inside, read, json: p => JSON.parse(read(p)) }
}

// Deployment preflight: inspect context and document paths without any graph/build proof.
export function readReleaseContext(evidence, { required = false, root = repositoryRoot } = {}) {
  const files = releaseFiles(root)
  root = files.root
  const { inside, json } = files
  const dir = inside(evidence, 'Evidence')
  const contextPath = `${dir}/release-context.json`
  const explicit = existsSync(resolve(root, contextPath))
  assert(explicit || (!required && dir === legacyEvidence), 'release-context.json required (legacy fallback is bounded to coop-20261129)')
  const context = explicit ? json(contextPath) : { ...legacyContext }
  assert(Number.isSafeInteger(context.ticket) && context.ticket > 0, 'Invalid ticket number')
  for (const field of ['summary', 'next'])
    assert(typeof context[field] === 'string' && context[field].trim() && !/[\r\n|]/.test(context[field]), `Invalid ${field}`)
  for (const field of ['ticketPath', 'report']) {
    assert(!isAbsolute(context[field] ?? '') && !/^[A-Za-z]:|^[\\/]/.test(context[field] ?? ''), `${field} must be relative`)
    context[field] = inside(context[field], field)
    assert(!/[\r\n|\[\]()]/.test(context[field]), `Invalid ${field}`)
    assert(existsSync(resolve(root, context[field])) && statSync(resolve(root, context[field])).isFile(), `${field} file missing`)
  }
  assert(Array.isArray(context.openIds) && context.openIds.length > 0, 'openIds required')
  assert.equal(new Set(context.openIds).size, context.openIds.length, 'Duplicate openIds')
  for (const id of context.openIds) assert.match(id, /^O-\d{4}-\d{2}-\d{2}-\d+$/, 'Invalid open ID')
  return context
}

export function planRelease(root, evidence, date) {
  assert.match(date, /^\d{4}-\d{2}-\d{2}$/, 'Expected ISO date')
  const files = releaseFiles(root)
  root = files.root
  const { inside, read, json } = files
  const dir = inside(evidence, 'Evidence')
  const explicit = existsSync(resolve(root, `${dir}/release-context.json`))
  const context = readReleaseContext(dir, { root })
  const candidate = json(`${dir}/candidate-manifest.json`)
  const deployment = json(`${dir}/deployment-manifest.json`)
  const verified = json(`${dir}/candidate-verification.json`)
  const actualPath = `${dir}/actual-verification.json`
  const actual = existsSync(resolve(root, actualPath)) ? json(actualPath) : null
  const sha = (value, label) => assert.match(value, /^[a-f0-9]{64}$/, `${label}: invalid SHA256`)
  sha(candidate.sha256, 'candidate')
  assert(Number.isSafeInteger(candidate.bytes) && candidate.bytes > 0, 'Invalid candidate bytes')
  assert.equal(deployment.status, 'DEPLOYED-STRUCTURE-VERIFIED', 'Deployment structure not verified')
  assert.equal(deployment.candidateSha256, candidate.sha256, 'Deployment SHA mismatch')
  assert.equal(deployment.bytes, candidate.bytes, 'Deployment bytes mismatch')
  assert.equal(verified.status, 'PASS', 'Candidate proof failed')
  assert.equal(verified.sha256, candidate.sha256, 'Candidate proof SHA mismatch')
  assert.equal(verified.bytes, candidate.bytes, 'Candidate proof bytes mismatch')
  assert(verified.graphs && Object.keys(verified.graphs).length > 0, 'Graph proof required')
  for (const nodes of Object.values(verified.graphs)) assert(Number.isSafeInteger(nodes) && nodes > 0, 'Invalid graph nodes')
  const sameGraphs = (graphs, label) => assert.deepEqual(graphs, verified.graphs, `${label} graph mismatch`)
  // Older manifests use graphs for input file descriptors; node counts live in the proof.
  if (candidate.graphs && !Array.isArray(candidate.graphs)) sameGraphs(candidate.graphs, 'Candidate')
  if (deployment.graphs) sameGraphs(deployment.graphs, 'Deployment')
  const sourceShas = []
  for (const [label, proof] of [['candidate', candidate], ['deployment', deployment], ['candidate proof', verified], ['actual proof', actual]]) {
    if (proof?.sourceSha256) { sha(proof.sourceSha256, label); sourceShas.push(proof.sourceSha256) }
  }
  assert(new Set(sourceShas).size <= 1, 'Proof source SHA mismatch')
  if (actual) {
    assert.equal(actual.status, 'PASS', 'Actual proof failed')
    assert.equal(actual.mode, 'actual', 'Actual proof mode required')
    assert.equal(actual.deployed, true, 'Actual deployed proof required')
    assert.equal(actual.actualReadback, true, 'Actual readback proof required')
    assert.equal(actual.sha256, candidate.sha256, 'Actual proof SHA mismatch')
    assert.equal(actual.bytes, candidate.bytes, 'Actual proof bytes mismatch')
    sameGraphs(actual.graphs, 'Actual')
  }
  const state = actual ? 'deployed' : 'awaiting-readback'
  const status = actual ? `票${context.ticket}已部署并实际回读；${actual.gameVerified === true ? '游戏行为以报告为准' : '游戏行为待验'}`
    : `票${context.ticket}候选结构通过；实际回读待核`
  const lineState = actual ? '等用户' : '活跃'
  const receipt = `${dir}/release-status.md`
  const link = (from, target, title) => `[${title}](${relative(dirname(from), target).replaceAll('\\', '/')})`
  const reportLink = from => link(from, context.report, '交付报告')
  const short = from => `${status}。${context.summary}；见${reportLink(from)}。`
  const updates = new Map()
  const update = (p, regex, value) => updates.set(p, replaceOnce(updates.get(p) ?? read(p), regex, value, p))
  updates.set(receipt, `# 足球交付状态（自动生成）\n\n> doc-type: S · status: active · updated: ${date}\n> 状态：${status}。\n> 最近校验：${date}\n\n${context.summary}；完整证据见${reportLink(receipt)}。\n\n- 结构证明：${link(receipt, `${dir}/candidate-manifest.json`, '候选清单')}、${link(receipt, `${dir}/candidate-verification.json`, '候选验证')}、${link(receipt, `${dir}/deployment-manifest.json`, '部署清单')}${actual ? `、${link(receipt, actualPath, '实际回读')}` : '；实际回读证明缺失'}。\n- 下一步：${context.next}\n\n由 sync-release-status.mjs 生成；仅更新仓库文档，不接触游戏文件。\n`)
  const board = '.scratch/football-v2/BOARD.md'
  update(board, /## 当前前沿[^\n]*\n[\s\S]*?(?=## 历史基线)/,
    `## 当前前沿（${date}，票 ${context.ticket}）\n\n${short(board)}\n下一步：${context.next}\n入口：${link(board, context.ticketPath, `票${context.ticket}`)} → ${reportLink(board)}。\n\n`)
  const progress = 'examples/football/PROGRESS.md'
  update(progress, /## 当前状态[^\n]*\n[\s\S]*?(?=## 历史状态)/,
    `## 当前状态（${date}）\n\n${short(progress)}\n下一步：${context.next}\n\n`)
  const dossier = 'docs/longtask/dossiers/football-v3.md'
  if (explicit) {
    update(dossier, /^> 最新票\d+[^\n]*$/m, `> 最新票${context.ticket}（${date}）：${short(dossier)}下一步：${context.next}`)
    update(dossier, /^\| 活文件 \|.*$/m, `| 活文件 | ${status}；${reportLink(dossier)}为证据入口 |`)
  } else update(dossier, /## 2026-11-30：3537[^\n]*\n[\s\S]*?(?=\n## |$)/,
    `## 2026-11-30：3537反馈修复状态（票30）\n- ${short(dossier)}\n- 下一步：${context.next}\n`)
  const lines = 'docs/longtask/LINES.md'
  const row = read(lines).match(/^\| `football` \|.*$/m)?.[0]
  assert(row, 'Missing football line')
  const cols = row.split('|')
  assert.equal(cols.length, 10, 'Unexpected football line columns')
  cols[5] = ` **${lineState}** `; cols[6] = ` ${short(lines)} `; cols[8] = ` ${date} `
  update(lines, /^\| `football` \|.*$/m, cols.join('|'))
  if (explicit && /^\*\*football最新断点[^\n]*$/m.test(read(lines)))
    update(lines, /^\*\*football最新断点[^\n]*$/m, `**football最新断点（${date}，票${context.ticket}）**：${short(lines)}下一步：${context.next}`)
  const stateDoc = 'docs/longtask/03-state.md'
  if (explicit) update(stateDoc, /^\| `\[football\]`最新状态 \|.*$/m,
    `| \`[football]\`最新状态 | ${reportLink(stateDoc)} | ${status}。${context.summary} |`)
  else update(stateDoc, /^\| `\[football\]` \| (?:3537取证与票30部署|票30部署) \|.*$/m,
    `| \`[football]\` | 票30部署 | ${short(stateDoc)} | ${date} |`)
  const open = 'docs/longtask/05-open.md'
  for (const id of context.openIds) {
    const pattern = new RegExp(`^\\| ${id} \\|.*$`, 'm')
    const original = (updates.get(open) ?? read(open)).match(pattern)?.[0]
    assert(original, `Missing open item ${id}`)
    const cells = original.split('|')
    assert.equal(cells.length, 7, `Unexpected open columns: ${id}`)
    assert.equal(cells[2].trim(), '`[football]`', `Open item belongs to another line: ${id}`)
    cells[4] = ` **${status}** `; cells[5] = ` ${context.next}见${reportLink(open)}。 `
    update(open, pattern, cells.join('|'))
  }
  if (explicit) {
    const index = 'docs/longtask/INDEX.md'
    update(index, /^\| \*\*本会话在哪条线\*\* \|.*$/m, `| **本会话在哪条线** | \`football\`：${short(index)} |`)
    const snapshot = read(index).match(/^\| \*\*并行线（3 条）\*\* \|.*$/m)?.[0]
    assert(snapshot, 'Missing INDEX parallel snapshot')
    update(index, /^\| \*\*并行线（3 条）\*\* \|.*$/m,
      replaceOnce(snapshot, /`football` \*\*[^*\n]+\*\*/, `\`football\` **${lineState}**`, 'INDEX football state'))
  }
  for (const p of [context.report, context.ticketPath])
    update(p, /^> 状态：.*$/m, `> 状态：${status}；${link(p, receipt, '自动交付状态')}。`)
  return { updates, state, contextMode: explicit ? 'explicit' : 'bounded-legacy-ticket30' }
}

// Compatibility for the original ticket30 API; explicit contexts also work here.
export function releaseUpdates(root, evidence, date) { return planRelease(root, evidence, date).updates }

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2)
  assert(args.filter(a => a !== '--write-docs').length <= 1 && args.filter(a => a === '--write-docs').length <= 1 && !args.some(a => a.startsWith('--') && a !== '--write-docs'),
    'Usage: sync-release-status.mjs [evidence-dir] [--write-docs]')
  const root = repositoryRoot
  const date = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date())
  const start = performance.now()
  const plan = planRelease(root, args.find(a => a !== '--write-docs') ?? legacyEvidence, date)
  const changed = [...plan.updates].filter(([p, s]) => !existsSync(resolve(root, p)) || readFileSync(resolve(root, p), 'utf8').replaceAll('\r\n', '\n') !== s)
  if (args.includes('--write-docs')) for (const [p, s] of changed) writeFileSync(resolve(root, p), s, 'utf8')
  console.log(JSON.stringify({ mode: args.includes('--write-docs') ? 'wrote-repository-docs' : 'preview', state: plan.state,
    contextMode: plan.contextMode, changed: changed.map(([p]) => p), ms: performance.now() - start }))
}
