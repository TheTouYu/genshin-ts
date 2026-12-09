#!/usr/bin/env node
// shot-lobby4.mjs —— T14 大厅出图：P2/P3/P5/P6/P7/P8 修复后证据（1600×900 / pc-16-9）
// 跑法：
//   QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-lobby4.mjs
//   修复前证据（同一套场景，输出到 .scratch 下的 before/）：
//     LOBBY4_OUT=.scratch/mp-proto/render/before node .scratch/mp-proto/render/shot-lobby4.mjs
//   加子串只跑一部分：node .scratch/mp-proto/render/shot-lobby4.mjs seat
// 产物（默认）：docs/shots/t2-mp/lobby4-{vote-2p,seat-pvp-2p-own,seat-coop-2p-closed,ready-2p,count-2p}.png
//
// 每张图带一列探针：场景自检（MP_LOBBY4_AUDIT：自己高亮件与槽文字的几何关系）+ 快照层文字计数。
// 判据：fits=false 必须为 0；audit 行必须出现（否则"图好看但场景没跑对"）。
import { runShots } from './shot-lib.mjs'

const outDir = process.env.LOBBY4_OUT || 'docs/shots/t2-mp'

const audit = (snap) => {
  const line = (snap.logs || []).map((l) => l.text || '')
    .filter((t) => t.includes('MP_LOBBY4_AUDIT')).pop()
  const nodes = snap.scene.nodes || []
  const texts = nodes.filter((n) => n.kind === 'textbox' && n.text).length
  return 'texts=' + texts + ' | '
    + (line ? line.replace(/^.*MP_LOBBY4_AUDIT :: /, '') : '✗ AUDIT-MISSING')
}

await runShots({
  scriptName: 'mp_lobby4',
  deps: ['CFG', 'LAY', 'KIT', 'SEAT', 'LOBBY', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_lobby4.lua',
  outDir,
  matrix: [
    ['vote-2p', 'pc-16-9', 'lobby4-vote-2p', 6, audit],
    ['seat-pvp-2p-own', 'pc-16-9', 'lobby4-seat-pvp-2p-own', 6, audit],
    ['seat-coop-2p-closed', 'pc-16-9', 'lobby4-seat-coop-2p-closed', 6, audit],
    ['ready-2p', 'pc-16-9', 'lobby4-ready-2p', 6, audit],
    ['count-2p', 'pc-16-9', 'lobby4-count-2p', 6, audit],
  ],
})
