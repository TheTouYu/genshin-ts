#!/usr/bin/env node
// T10c L1 指针对探针执行器。
// 与 qxqy/runner.mjs 走**同一条**路径：createStudio(tetris.save.json) -> studio.playRunCase(case, {canvasId})。
// 差别只有一个：用例文件从探针目录读（runner.mjs 把 caseDir 写死成 tests/，而探针文件不许写进 tests/）。
// 用法：QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/t10c/l1/probe-run.mjs <probe-*.json ...>
import { readFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const SIM_ROOT = process.env.QXQY_SIMULATOR || '/home/h/miliastra-beyond-simulator'
const { createStudio } = await import(pathToFileURL(`${SIM_ROOT.replace(/\\/g, '/')}/studio/index.js`).href)

const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..', '..', '..')            // .scratch/t10c/l1 -> 工程根
const save = JSON.parse(readFileSync(join(root, 'tetris.save.json'), 'utf8'))
const filters = process.argv.slice(2).map((p) => resolve(p))
if (!filters.length) { console.error('用法：node .scratch/t10c/l1/probe-run.mjs <probe-*.json ...>'); process.exit(2) }

let failed = 0
for (const file of filters) {
  const tc = JSON.parse(readFileSync(file, 'utf8'))
  const studio = createStudio(save, { workspacePath: root })
  let report
  try {
    report = studio.playRunCase(tc, { canvasId: tc.canvasId || 'mobile-16-9' })
  } catch (error) {
    console.log(`FAIL ${tc.name || file} — 运行异常：${error.message}`)
    failed += 1
    continue
  }
  const logs = (report.snapshot?.logs || []).map((row) => row.text)
  try { studio.playStop() } catch { /* 停不掉不影响判定 */ }
  console.log(`${report.passed ? 'PASS' : 'FAIL'} ${tc.name || file}  (${tc.asserts.length} 断言, frame=${report.frame})`)
  for (const r of report.results) {
    console.log(`  · ${r.ok ? 'ok  ' : 'FAIL'} ${r.kind}@${r.at} 期望=${JSON.stringify(r.expected)} 实得=${JSON.stringify(r.actual)} ${r.message || ''}`)
  }
  const interesting = logs.filter((t) => /entry hover|menu help card tap|guide help|phone tap|menu stage|menu cards/.test(t))
  console.log('  --- 客户端日志（探针相关行）---')
  for (const line of interesting) console.log('    ' + line)
  if (!report.passed) failed += 1
}
process.exit(failed ? 1 : 0)
