// @status: active (2026-11-30; manifest-derived repository docs only, no game writes)
import assert from 'node:assert/strict'
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve, relative } from 'node:path'
import { fileURLToPath } from 'node:url'
import { execFileSync } from 'node:child_process'

export function replaceOnce(text, pattern, value, label) {
  const hits = [...text.matchAll(new RegExp(pattern.source, pattern.flags.replace('g', '') + 'g'))]
  assert.equal(hits.length, 1, `Expected one anchor: ${label}, found ${hits.length}`)
  return text.replace(pattern, () => value)
}

export function releaseUpdates(root, evidence, date) {
  const read = p => readFileSync(resolve(root, p), 'utf8').replaceAll('\r\n', '\n')
  const json = p => JSON.parse(read(p))
  const dir = relative(root, resolve(root, evidence)).replaceAll('\\', '/')
  assert(!dir.startsWith('../') && !dir.includes('..'), 'Evidence must be inside repository')
  const candidate = json(`${dir}/candidate-manifest.json`)
  const deployment = json(`${dir}/deployment-manifest.json`)
  const verified = json(`${dir}/candidate-verification.json`)
  assert.equal(deployment.status, 'DEPLOYED-STRUCTURE-VERIFIED')
  assert.equal(candidate.sha256, deployment.candidateSha256)
  assert.equal(verified.sha256, candidate.sha256)
  assert.equal(verified.status, 'PASS')
  assert.equal(verified.bytes, candidate.bytes)
  const short = candidate.sha256.slice(0, 8) + '…' + candidate.sha256.slice(-7)
  const nodes = Object.values(verified.graphs).join('/')
  const status = `票30已部署并实际回读，待重载后PC＋手机合测`
  const entry = 'examples/football/REPAIR-20261130.md'
  const receipt = `${dir}/release-status.md`
  const head = execFileSync('git', ['rev-parse', '--short', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim()
  const note = `写后核验时Save/Temp SHA \`${short}\`（${candidate.bytes.toLocaleString('en-US')}B）；五图${nodes}，结构通过；游戏行为待验。`
  const updates = new Map()
  const update = (p, regex, value) => updates.set(p, replaceOnce(read(p), regex, value, p))
  updates.set(receipt, `# 足球部署状态（自动生成）\n\n> doc-type: S · status: active · updated: ${date}\n> 状态：${status}。\n> 来源：deployment-manifest.json + candidate-verification.json；仅代表部署当时的结构证据。\n> 最近校验：${date}\n\n- 地图：1073741827「真实足球v3」\n- 正式存档/临时副本SHA：\`${candidate.sha256}\`\n- 大小：${candidate.bytes}B；五图节点：${nodes}\n- 外置Lua SHA：\`${deployment.scriptExternalSha256}\`\n- 原件备份：\`${deployment.backup}\`\n- 启动标记：\`onstart v5.20261129.roster-snapshot\`\n- 下一步：重载后双端带球/抽射、上向与侧向施力、PC第二席位8m救援、重进；新日志验行为与负载。\n- 完整证据与合测步骤：[交付报告](../../REPAIR-20261130.md)。\n\n本文件由\`node examples/football/scripts/sync-release-status.mjs ${dir} --write-docs\`生成；它只更新仓库文档，不接触游戏文件。\n`)
  update('.scratch/football-v2/BOARD.md', /## 当前前沿[^\n]*\n[\s\S]*?(?=## 历史基线)/,
    `## 当前前沿（${date}，票 30）\n\n> HEAD：\`${head}\`（本轮记录提交前基线）\n\n${status}。${note}\n部署状态由\`${receipt}\`生成；修复代码\`d610dd95\`。\n入口：[票30](issues/30-roster-force-pc-rescue.md) → [交付报告](../../${entry})。\n\n`)
  update('examples/football/PROGRESS.md', /## 当前状态[^\n]*\n[\s\S]*?(?=## 历史状态)/,
    `## 当前状态（${date}）\n\n- ${status}。${note}\n- **下一步**：重载后按[交付报告](REPAIR-20261130.md)合测；[部署状态](evidence/coop-20261129/release-status.md)由清单生成。\n\n`)
  update('docs/longtask/dossiers/football-v3.md', /## 2026-11-30：3537[^\n]*\n[\s\S]*?(?=\n## |$)/,
    `## ${date}：3537反馈修复已部署，待双端合测（票30）\n- ${status}。${note}\n- 3537第二席位全0；已改实际玩家枚举/定向席位、完整施力快照/回执/去重、PC独立8m救援，用户已验UI/新球/旧瞬移保留。\n- 状态单一来源\`${receipt}\`；合测与证据\`${entry}\`。手感≥足球_2/FPS/远端Lua仍开放；PKC/cmdmon未就绪。\n`)
  for (const [p, regex, value] of [
    ['docs/longtask/LINES.md', /^\| `football` \|.*$/m,
      `| \`football\` | 真实足球 v3（三游戏之①） | 把真实足球做成能玩通的完整3D demo | 手感≥足球_2＋完整玩法＋用户认可 | **活跃** | **${status}**；状态来源\`${receipt}\`，合测\`${entry}\` | [dossiers/football-v3.md](dossiers/football-v3.md) | ${date} |`],
    ['docs/longtask/03-state.md', /^\| `\[football\]` \| (?:3537取证与票30部署|票30部署) \|.*$/m,
      `| \`[football]\` | 票30部署 | ${note} 状态来源\`${receipt}\` | ${date} |`],
  ]) update(p, regex, value)
  let open = read('docs/longtask/05-open.md')
  for (const id of ['O-2026-11-26-1', 'O-2026-11-28-1']) {
    const pattern = new RegExp(`^\\| ${id} \\|.*$`, 'm')
    const original = open.match(pattern)?.[0]
    assert(original, `Missing open item ${id}`)
    const cols = original.split('|'); cols[4] = ` **${status}** `
    cols[5] = ` 状态来源\`${receipt}\`；UI/新球/旧瞬移用户已确认，手感/FPS/双端输入仍待游戏日志 `
    open = replaceOnce(open, pattern, cols.join('|'), id)
  }
  updates.set('docs/longtask/05-open.md', open)
  // The report and ticket retain detailed evidence; only their status line is generated.
  for (const p of [entry, '.scratch/football-v2/issues/30-roster-force-pc-rescue.md'])
    update(p, /^> 状态：.*$/m, `> 状态：${status}；自动状态来源\`${receipt}\`。`)
  return updates
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2)
  const root = resolve(fileURLToPath(new URL('../../../', import.meta.url)))
  const date = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date())
  const start = performance.now()
  const updates = releaseUpdates(root, args[0] ?? 'examples/football/evidence/coop-20261129', date)
  const changed = [...updates].filter(([p, s]) => {
    try { return readFileSync(resolve(root, p), 'utf8').replaceAll('\r\n', '\n') !== s }
    catch { return true }
  })
  if (args.includes('--write-docs')) for (const [p, s] of changed) writeFileSync(resolve(root, p), s)
  console.log(JSON.stringify({ mode: args.includes('--write-docs') ? 'wrote-repository-docs' : 'preview',
    changed: changed.map(([p]) => p), ms: performance.now() - start }, null, 2))
}
