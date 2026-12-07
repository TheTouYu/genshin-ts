#!/usr/bin/env node
// shot-fxrun.mjs —— task-B 出图：core_fx_run 时间窗调度 + 真模块 view_fx 的逐帧证明
// 跑法：QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-fxrun.mjs [子串]
// 依赖内联顺序即 upvalue 顺序（assemble.mjs 的 A1–A4 守卫会当场报错）：
//   CFG / LAY / KIT / FX / COMMON / PLT / RND / FXRUN
//
// 判据（本脚本自己退出 1，不靠人看输出）：
//   ① 6 张 PNG（5 张验收项：clear 峰值 / clear 衰减中 / clear 结束 / collide / aura；
//                   + 1 张同屏静态基线 fxrun-baseline，给「无泄漏」做对照）
//   ② 每张 fits=false = 0；日志无 *_ERR / FAILED
//   ③ 每个矩阵项最后一帧 FX_RUN 行：t / active / spawned / despawned 与时间轴一致
//   ④ 结束帧 nodes == base（控件泄漏 = 0）；且与基线 PNG 的 nodes 交叉核对
//   ⑤ 同一窗口跨帧 key 集恒定 ⇒ clear 峰值与衰减中的控件数相同（只有颜色/位置在变）
import { runShots } from './shot-lib.mjs'

const FRAME = 1 / 30
const OUT = 'docs/shots/t2-mp'
const failures = []
const parsed = {}

function logTexts(snap) {
  return (snap.logs || []).map((l) => String((l && l.text) || l || ''))
}

function parseKv(line) {
  const kv = {}
  for (const m of line.matchAll(/([A-Za-z_]+)=([-\d.]+)/g)) kv[m[1]] = Number(m[2])
  return kv
}

function probeFor(name, steps, want) {
  return (snap) => {
    const logs = logTexts(snap)
    const errs = logs.filter((l) => /_ERR|FAILED/.test(l))
    if (errs.length) failures.push(name + ': 日志含错误 ' + errs[0])
    const lines = logs.filter((l) => l.startsWith('FX_RUN '))
    if (!lines.length) {
      failures.push(name + ': 没有 FX_RUN 日志')
      return 'NO_FX_RUN'
    }
    const last = parseKv(lines[lines.length - 1])
    parsed[name] = { ...last, lines: lines.length, steps }
    const bad = (what, got, exp) => failures.push(name + ': ' + what + '=' + got + ' 期望 ' + exp)
    const wantT = steps * FRAME
    if (!(Math.abs(last.t - wantT) < 1e-3)) bad('t', last.t.toFixed(3), wantT.toFixed(3))
    if (want.active !== undefined && last.active !== want.active) bad('active', last.active, want.active)
    if (want.spawned !== undefined && last.spawned !== want.spawned) bad('spawned', last.spawned, want.spawned)
    if (want.despawned !== undefined && last.despawned !== want.despawned) bad('despawned', last.despawned, want.despawned)
    if (want.noLeak && last.nodes !== last.base) {
      bad('结束帧 nodes', last.nodes, 'base=' + last.base + '（控件泄漏）')
    }
    return 't=' + last.t.toFixed(3) + ' active=' + last.active + ' nodes=' + last.nodes + ' base=' + last.base
  }
}

const rows = await runShots({
  scriptName: 'mp_fxrun',
  deps: ['CFG', 'LAY', 'KIT', 'FX', 'COMMON', 'PLT', 'RND', 'FXRUN'],
  sceneFile: 'mp_fxrun.lua',
  outDir: OUT,
  matrix: [
    // [spec, canvasId, 输出名, steps, probe]
    ['base', 'pc-16-9', 'fxrun-baseline', 2,
      probeFor('baseline', 2, { active: 0, spawned: 0, despawned: 0, noLeak: true })],
    ['run', 'pc-16-9', 'fxrun-clear-peak', 5,
      probeFor('clear-peak', 5, { active: 1, spawned: 1 })],
    ['run', 'pc-16-9', 'fxrun-clear-fade', 9,
      probeFor('clear-fade', 9, { active: 1, spawned: 1 })],
    ['run', 'pc-16-9', 'fxrun-clear-end', 12,
      probeFor('clear-end', 12, { active: 0, despawned: 1, noLeak: true })],
    ['run', 'pc-16-9', 'fxrun-collide', 15,
      probeFor('collide', 15, { active: 1, spawned: 1 })],
    ['run', 'pc-16-9', 'fxrun-aura', 30,
      probeFor('aura', 30, { active: 1, spawned: 1 })],
  ],
})

for (const row of rows) {
  if (row.fitsBad) failures.push(row.name + ': fits=false × ' + row.fitsBad)
}

const base = parsed['baseline']
const end = parsed['clear-end']
if (base && end && base.nodes !== end.nodes) {
  failures.push('cross: clear-end nodes=' + end.nodes + ' ≠ baseline nodes=' + base.nodes)
} else if (base && end) {
  console.log('基线交叉核对：baseline nodes=' + base.nodes + ' == clear-end nodes=' + end.nodes + '（无泄漏）')
}

// 同一窗口跨帧 key 集恒定 ⇒ 峰值/衰减中控件数相同；有特效的帧必须比基线多出这批节点
const peak = parsed['clear-peak']
const fade = parsed['clear-fade']
if (base && peak && fade) {
  if (!(peak.nodes > base.nodes)) failures.push('clear-peak 控件数没有比基线多（特效未落到渲染层）')
  if (peak.nodes !== fade.nodes) {
    failures.push('clear-peak/clear-fade 控件数不同（' + peak.nodes + ' vs ' + fade.nodes
      + '）——同一窗口跨帧 key 集应恒定')
  } else {
    console.log('窗口节点恒定：clear 峰值与衰减中都是 nodes=' + peak.nodes + '（只改颜色/位置，不重建）')
  }
}

if (!process.argv[2] && rows.length !== 6) failures.push('矩阵应有 6 项、实际 ' + rows.length)
if (process.argv[2] && rows.length === 0) failures.push('过滤词没有匹配到任何矩阵项: ' + process.argv[2])

if (failures.length) {
  console.error('\nFX_RUN FAIL  ' + failures.length + ' 项')
  for (const f of failures) console.error('  ✗ ' + f)
  process.exit(1)
}
console.log('\nFX_RUN PASS ' + rows.length + ' shots · 结束帧 nodes==base · fits=false ×0 · 无 *_ERR')
