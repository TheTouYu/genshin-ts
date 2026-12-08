#!/usr/bin/env node
// shot-lobby3.mjs —— T10c 出图：多人大厅的**交互三态 + 选中态**（1600×900 / pc-16-9）
// 跑法（先跑一次 shot-lobby2.mjs 确认环境可用；两者共用 shot-lib 的同一套 bootstrap）：
//   QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-lobby3.mjs
//   加子串只跑一部分：node .scratch/mp-proto/render/shot-lobby3.mjs seat
// 产物：docs/shots/t2-mp/lobby3-{vote-*,seat-*,ready-focus}.png（10 张）
//
// 每张图多一列**探针**：把场景内的描述层自检（MP_LOBBY3_AUDIT）和快照层的描边件数一起打到控制台。
// 两条证据分开看：描述层自检证明「入参真的进了 view_lobby」，快照层计数证明「描边控件真的建出来了」，
// 只有一条绿就是假绿（参数传了没渲染 / 渲染了但状态没接）。
import { runShots } from './shot-lib.mjs'

const audit = (snap) => {
  const line = (snap.logs || []).map((l) => l.text || '')
    .filter((t) => t.includes('MP_LOBBY3_AUDIT')).pop()
  const rim = (snap.scene.nodes || [])
    .filter((n) => String(n.name || '').startsWith('mpHitRim')).length
  return 'rim(snapshot)=' + rim + ' | '
    + (line ? line.replace(/^.*MP_LOBBY3_AUDIT :: /, '') : '✗ AUDIT-MISSING')
}

await runShots({
  scriptName: 'mp_lobby3',
  deps: ['CFG', 'LAY', 'KIT', 'SEAT', 'LOBBY', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_lobby3.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [
    ['vote-normal', 'pc-16-9', 'lobby3-vote-normal', 6, audit],
    ['vote-hover', 'pc-16-9', 'lobby3-vote-hover', 6, audit],
    ['vote-press', 'pc-16-9', 'lobby3-vote-press', 6, audit],
    ['vote-focus', 'pc-16-9', 'lobby3-vote-focus', 6, audit],
    ['seat-normal', 'pc-16-9', 'lobby3-seat-normal', 6, audit],
    ['seat-hover', 'pc-16-9', 'lobby3-seat-hover', 6, audit],
    ['seat-press', 'pc-16-9', 'lobby3-seat-press', 6, audit],
    ['seat-focus', 'pc-16-9', 'lobby3-seat-focus', 6, audit],
    ['seat-randhover', 'pc-16-9', 'lobby3-seat-randhover', 6, audit],
    ['ready-focus', 'pc-16-9', 'lobby3-ready-focus', 6, audit],
  ],
})
