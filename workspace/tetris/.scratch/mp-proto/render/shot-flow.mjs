#!/usr/bin/env node
// shot-flow.mjs —— v1.3 大厅流程出图（VOTE / 位置+准备 / 倒计时）
// 跑法：QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-flow.mjs
// 产物：docs/shots/t2-mp/flow-*.png（1600×900 与 1280×720 两档）
// 判据：fits=false = 0（字被裁会直接报）、MP_FLOW_AUDIT 行必须出现（场景真的跑到了）
import { runShots } from './shot-lib.mjs'

const outDir = process.env.FLOW_OUT || 'docs/shots/t2-mp'

await runShots({
  scriptName: 'mp_flow',
  deps: ['CFG', 'LAY', 'KIT', 'SEAT', 'LOBBY', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_flow.lua',
  outDir,
  matrix: [
    ['vote-2p', 'pc-16-9', 'flow-vote-2p', 6],
    ['seat-coop-2p', 'pc-16-9', 'flow-seat-coop-2p', 6],
    ['seat-coop-ready', 'pc-16-9', 'flow-seat-coop-ready', 6],
    ['seat-pvp-1v1', 'pc-16-9', 'flow-seat-pvp-1v1', 6],
    ['seat-teams-4p', 'pc-16-9', 'flow-seat-teams-4p', 6],
    ['count-2p', 'pc-16-9', 'flow-count-2p', 6],
    ['seat-coop-ready', 'mobile-16-9', 'flow-seat-coop-ready-mb', 6],
    ['seat-pvp-1v1', 'mobile-16-9', 'flow-seat-pvp-1v1-mb', 6],
  ],
})
