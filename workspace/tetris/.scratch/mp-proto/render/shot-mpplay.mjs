#!/usr/bin/env node
// shot-mpplay.mjs —— T11 出图：多人对局屏「准备闸」(view_mpplay) 三态（1600×900 / pc-16-9）
// 跑法：
//   QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-mpplay.mjs
//   加子串只跑一部分：node .scratch/mp-proto/render/shot-mpplay.mjs ready
// 产物：docs/shots/t2-mp/mpplay-gate-{unready,ready,focus}.png
//
// 为什么在这里往 MODULES 里补一行：assemble.mjs 是共享件（不改它），本模块名只在
// **本脚本运行时**注册 —— 文件内容一行未动，其它 shot-*.mjs 完全不受影响。
// 探针列同时打两种证据：描述层自检（MP_MPPLAY_AUDIT）与快照层描边件数（rim(snapshot)），
// 只有一边绿就是假绿（参数传了没渲染 / 渲染了但状态没接）。
import { MODULES } from './assemble.mjs'
import { runShots } from './shot-lib.mjs'

MODULES.MPPL = 'lua/tetris/view_mpplay.lua'

const audit = (snap) => {
  const line = (snap.logs || []).map((l) => l.text || '')
    .filter((t) => t.includes('MP_MPPLAY_AUDIT') || t.includes('MP_MPPLAY_ERR')).pop()
  const rim = (snap.scene.nodes || [])
    .filter((n) => String(n.name || '').startsWith('mpPlayFocusRim')).length
  return 'rim(snapshot)=' + rim + ' | '
    + (line ? line.replace(/^.*MP_MPPLAY_(AUDIT|ERR) :: /, '$1 :: ') : '✗ AUDIT-MISSING')
}

await runShots({
  scriptName: 'mp_mpplay',
  deps: ['CFG', 'LAY', 'KIT', 'MPPL', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_mpplay.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [
    ['gate-host', 'pc-16-9', 'flow-gate-host', 6, audit],
    ['gate-mirror-ready', 'pc-16-9', 'flow-gate-mirror-ready', 6, audit],
    ['gate-solo', 'pc-16-9', 'flow-gate-solo', 6, audit],
    ['gate-focus', 'pc-16-9', 'flow-gate-focus', 6, audit],
    ['gate-host', 'mobile-16-9', 'flow-gate-host-mb', 6, audit],
  ],
})
