#!/usr/bin/env node
// frameworks/qxqy-ui/tooling/runner.mjs —— 离线跑用例（不需要 web 服务）
//
// 从参考实现 qxqy/runner.mjs 移植（2026-12-02）：存档 / 用例目录 / 画布 / 模拟器根全部参数化。
// 用法：
//   node frameworks/qxqy-ui/tooling/runner.mjs --project <游戏工程> [--save <save.json>]
//        [--cases tests] [--canvas mobile-16-9] [filters...]
// 退出码：全绿 0，有失败 1（含"没有匹配用例"2）。
// 判据与原版一致：playRunCase 的 asserts 全过 + audioExpect/audioExclude 命中（音效只能在这一层验）。
import { readFileSync, readdirSync, existsSync } from 'node:fs'
import { join } from 'node:path'
import { isMain, resolvePaths, cliArg, cliFlag } from './paths.mjs'

function findSave(projectRoot, explicit) {
  if (explicit) return explicit
  const hits = readdirSync(projectRoot).filter((f) => f.endsWith('.save.json'))
  if (hits.length === 1) return join(projectRoot, hits[0])
  if (!hits.length) throw new Error('[runner] ' + projectRoot + ' 下没有 *.save.json；先跑 build.mjs 生成存档，或 --save 指定')
  throw new Error('[runner] 找到多个存档 ' + JSON.stringify(hits) + '；用 --save 指定')
}

export async function run(opts) {
  const argv = opts.argv || []
  const P = resolvePaths({ project: opts.project, sim: opts.sim, repo: opts.repo })
  const projectRoot = P.projectRoot
  const savePath = findSave(projectRoot, opts.save || cliArg(argv, '--save'))
  const save = JSON.parse(readFileSync(savePath, 'utf8'))
  const caseDir = join(projectRoot, opts.cases || cliArg(argv, '--cases', 'tests'))
  if (!existsSync(caseDir)) throw new Error('[runner] 用例目录不存在: ' + caseDir + '（--cases 指定）')

  const explicitFilters = opts.filters || []
  const files = readdirSync(caseDir)
    .filter((f) => f.endsWith('.json'))
    .filter((f) => !explicitFilters.length || explicitFilters.some((x) => f.includes(x)))
    .sort()
  if (!files.length) {
    console.error('[runner] 没有匹配的用例（filters=' + JSON.stringify(explicitFilters) + '，目录=' + caseDir + '）')
    return 2
  }

  const sim = await import(P.simImport('studio/index.js'))
  const defaultCanvas = opts.canvas || cliArg(argv, '--canvas', 'mobile-16-9')
  let pass = 0
  const failures = []
  const started = Date.now()

  for (const file of files) {
    const testCase = JSON.parse(readFileSync(join(caseDir, file), 'utf8'))
    const studio = sim.createStudio(save, { workspacePath: projectRoot })
    let report
    try {
      report = studio.playRunCase(testCase, { canvasId: testCase.canvasId || defaultCanvas })
    } catch (error) {
      console.log('FAIL ' + file + ' — 运行异常：' + error.message)
      failures.push({ file, results: [], logs: [], error: error.message })
      continue
    }
    const logs = (report.snapshot?.logs || []).map((row) => String(row.text ?? row))

    // 音效断言只能在 runner 层验（assert 的 lua kind 跑在新沙箱里读不到 rt.audioHistory）
    const audioRows = (() => { try { return studio.playGet().audio.recent } catch { return [] } })()
    try { studio.playStop() } catch { /* 停不掉不影响判定 */ }
    const audioIds = audioRows.map((row) => row.audioId)
    const tally = [...audioIds.reduce((m, id) => m.set(id, (m.get(id) || 0) + 1), new Map())]
      .map(([id, n]) => id + '×' + n).join(' ')
    const expectAudio = Array.isArray(testCase.audioExpect) ? testCase.audioExpect : []
    const excludeAudio = Array.isArray(testCase.audioExclude) ? testCase.audioExclude : []
    const missingAudio = expectAudio.filter((id) => !audioIds.includes(id))
    const forbiddenAudio = excludeAudio.filter((id) => audioIds.includes(id))
    const audioOk = missingAudio.length === 0 && forbiddenAudio.length === 0
    const asserts = Array.isArray(testCase.asserts) ? testCase.asserts.length : 0

    if (report.passed && audioOk) {
      pass += 1
      console.log('PASS ' + file + '  (' + asserts + ' 断言' +
        (expectAudio.length ? ' + 音效 ' + expectAudio.join('/') : '') +
        (audioIds.length ? '  audio: ' + tally : '') + ')')
    } else {
      console.log('FAIL ' + file)
      for (const r of report.results || []) {
        if (!r.ok) console.log('  · ' + r.kind + '@' + r.at + ' 期望=' + JSON.stringify(r.expected) +
          ' 实得=' + JSON.stringify(r.actual) + ' ' + (r.message || ''))
      }
      if (missingAudio.length) console.log('  · audio 期望含 ' + missingAudio.join(',') + '，实得历史：' + (tally || '(空)'))
      if (forbiddenAudio.length) console.log('  · audio 不该出现 ' + forbiddenAudio.join(',') + '，实得历史：' + (tally || '(空)'))
      failures.push({ file, results: report.results, logs })
    }
  }

  const elapsed = ((Date.now() - started) / 1000).toFixed(1)
  console.log('\n' + pass + '/' + files.length + ' 用例通过，' + elapsed + 's')
  for (const f of failures) {
    console.log('\n--- ' + f.file + ' 客户端日志尾部 ---')
    console.log((f.logs || []).slice(-15).join('\n') || '(无日志)')
  }
  const result = { ok: pass === files.length, pass, total: files.length, elapsed, failures: failures.map((f) => f.file), savePath, caseDir }
  if (cliFlag(argv, '--json')) console.log(JSON.stringify(result))
  return result.ok ? 0 : 1
}

if (isMain(import.meta.url)) {
  const argv = process.argv.slice(2)
  const positional = []
  let skipNext = false
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (skipNext) { skipNext = false; continue }
    if (['--project', '--sim', '--repo', '--save', '--cases', '--canvas'].includes(a)) { skipNext = true; continue }
    if (a.startsWith('--')) continue
    positional.push(a)
  }
  run({ argv, project: cliArg(argv, '--project'), sim: cliArg(argv, '--sim'), repo: cliArg(argv, '--repo'), filters: positional })
    .then((code) => process.exit(code))
    .catch((err) => { console.error('[runner] 失败: ' + (err && err.stack ? err.stack : err)); process.exit(1) })
}
