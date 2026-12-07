#!/usr/bin/env node
// shot-settle.mjs —— task-3 出图：多人结算面板（A 四行排行榜 / B 胜方大字 / 8 人 4v4 对抗）
// 跑法：node .scratch/mp-proto/render/shot-settle.mjs [子串]
// 产物：docs/shots/t2-mp/{settle-a-rank,settle-b-winner,settle-c-pvp}.png（1600×900 pc-16-9）
import { runShots } from './shot-lib.mjs'

await runShots({
  scriptName: 'mp_settle',
  deps: ['CFG', 'LAY', 'KIT', 'SETTLE', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_settle.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [
    ['rank', 'pc-16-9', 'settle-a-rank'],
    ['winner', 'pc-16-9', 'settle-b-winner'],
    ['pvp', 'pc-16-9', 'settle-c-pvp'],
  ],
})
