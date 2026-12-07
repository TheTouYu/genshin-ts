#!/usr/bin/env node
// shot-pair.mjs —— task-2 出图：对单元面板 + 名字牌 + 观战者（1600×900 / pc-16-9）
// 跑法：node .scratch/mp-proto/render/shot-pair.mjs [子串]
import { runShots } from './shot-lib.mjs'

await runShots({
  scriptName: 'mp_pair',
  deps: ['CFG', 'LAY', 'KIT', 'SKV', 'PAIR', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_pair.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [
    ['names', 'pc-16-9', 'pair-names'],
    ['spec', 'pc-16-9', 'spectator'],
  ],
})
