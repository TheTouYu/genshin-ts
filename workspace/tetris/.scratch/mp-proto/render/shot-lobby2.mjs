#!/usr/bin/env node
// shot-lobby2.mjs —— task-A 出图：多人开局大厅四屏（投票 / 分配位置 / 准备 / 倒计时）
// 跑法：QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-lobby2.mjs
// 产物：docs/shots/t2-mp/lobby-{1-vote,2-seat,3-ready,4-count}.png（1600×900 / pc-16-9）
// 依赖顺序 = 内联顺序 = upvalue 顺序：CFG/LAY/KIT 先于 COMMON（COMMON 用到它们）。
import { runShots } from './shot-lib.mjs'

await runShots({
  scriptName: 'mp_lobby2',
  deps: ['CFG', 'LAY', 'KIT', 'SEAT', 'LOBBY', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_lobby2.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [
    ['vote', 'pc-16-9', 'lobby-1-vote'],
    ['seat', 'pc-16-9', 'lobby-2-seat'],
    ['ready', 'pc-16-9', 'lobby-3-ready'],
    ['count', 'pc-16-9', 'lobby-4-count'],
  ],
})
