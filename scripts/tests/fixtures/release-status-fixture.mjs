// @status: active (2026-12-02; independent release-context/proof fixtures, no Git requirement)
import assert from 'node:assert/strict'
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'

export function releaseFixture(ticket, { explicit = true, actual = true } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'football-release-'))
  const evidence = explicit ? `evidence/ticket${ticket}` : 'examples/football/evidence/coop-20261129'
  const context = {
    ticket, ticketPath: explicit ? `issues/ticket${ticket}.md` : '.scratch/football-v2/issues/30-roster-force-pc-rescue.md',
    report: explicit ? `reports/ticket${ticket}.md` : 'examples/football/REPAIR-20261130.md',
    summary: `ticket${ticket} fixture outcome`, next: `ticket${ticket} next action.`,
    openIds: explicit ? [`O-2026-12-01-${ticket}`] : ['O-2026-11-26-1', 'O-2026-11-28-1'],
  }
  const write = (p, value) => {
    mkdirSync(dirname(join(root, p)), { recursive: true })
    writeFileSync(join(root, p), typeof value === 'string' ? value : JSON.stringify(value), 'utf8')
  }
  const read = p => readFileSync(join(root, p), 'utf8').replaceAll('\r\n', '\n')
  const editJson = (name, change) => {
    const p = `${evidence}/${name}.json`, value = JSON.parse(read(p))
    change(value); write(p, value)
  }
  const sourceSha256 = 'a'.repeat(64), sha256 = String(ticket % 10).repeat(64), bytes = ticket * 1000 + 17
  const graphs = { loop: ticket + 1, listen: ticket + 2, render: ticket + 3, force: ticket + 4, panel: ticket + 5 }
  write(`${evidence}/candidate-manifest.json`, { sha256, sourceSha256, bytes })
  write(`${evidence}/candidate-verification.json`, { status: 'PASS', sha256, sourceSha256, bytes, graphs })
  write(`${evidence}/deployment-manifest.json`, { status: 'DEPLOYED-STRUCTURE-VERIFIED', candidateSha256: sha256, sourceSha256, bytes })
  if (actual) write(`${evidence}/actual-verification.json`, {
    status: 'PASS', mode: 'actual', actualReadback: true, deployed: true, gameVerified: false,
    sha256, sourceSha256, bytes, graphs,
  })
  if (explicit) write(`${evidence}/release-context.json`, context)
  const documents = {
    '.scratch/football-v2/BOARD.md': '# Board\n\n## 当前前沿（old）\nold current\n\n## 历史基线\nBOARD TAIL\n\n## 当前前沿\nhistorical current title\n',
    'examples/football/PROGRESS.md': '# Progress\n\n## 当前状态（old）\nold current\n\n## 历史状态\nPROGRESS TAIL\n',
    'docs/longtask/dossiers/football-v3.md': '# Dossier\n\n> 最新票30（old）：old latest\n\n| 活文件 | old numeric detail |\n\n## 2026-11-30：3537 old\nlegacy detail\n\n## Future evidence\nDOSSIER TAIL\n',
    'docs/longtask/LINES.md': '| `football` | Football name | Goal | Criteria | **活跃** | old status | dossier link | old |\n| `sim-2d` | Other name | Goal2 | Criteria2 | **等用户** | OTHER LINE | other link | old |\n\n**football最新断点（old）**：old numeric detail\nLINES TAIL\n',
    'docs/longtask/03-state.md': '| `[football]`最新状态 | old link | old summary |\n| `[football]` | 票30部署 | old summary | old |\n| `[sim-2d]` | untouched | STATE OTHER |\n',
    'docs/longtask/05-open.md': context.openIds.map(id => `| ${id} | \`[football]\` | User requirement | old | old summary |`).join('\n') + '\n| O-2026-12-01-99 | `[sim-2d]` | User other | untouched | OPEN OTHER |\n',
    'docs/longtask/INDEX.md': '# Index\n\n| **并行线（3 条）** | snapshot: `football` **活跃** ｜ `sim-2d` 等用户 ｜ `gui-agi` 暂停 |\n| **本会话在哪条线** | old session |\nINDEX TAIL\n',
    [context.report]: '# Report\n\n> 状态：old\n\nDETAILED REPORT: numbers and evidence stay here.\n',
    [context.ticketPath]: '# Ticket\n\n> 状态：old\n\nTICKET TAIL\n',
  }
  for (const [p, text] of Object.entries(documents)) write(p, text)
  return { root, evidence, context, documents, write, read, editJson, cleanup() {
    assert(resolve(root).startsWith(resolve(tmpdir()) + '\\') || resolve(root).startsWith(resolve(tmpdir()) + '/'))
    rmSync(root, { recursive: true, force: true })
  } }
}
