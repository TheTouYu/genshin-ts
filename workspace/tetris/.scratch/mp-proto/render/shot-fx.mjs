#!/usr/bin/env node
// shot-fx.mjs —— task-1 出图：消行闪白 / 碰撞闪白+轻抖 / 技能释放光环
// 跑法：node .scratch/mp-proto/render/shot-fx.mjs [子串]
import { runShots } from './shot-lib.mjs'

await runShots({
  scriptName: 'mp_fx',
  deps: ['CFG', 'LAY', 'KIT', 'FX', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_fx.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [
    ['clear', 'pc-16-9', 'fx-clear'],
    ['collide', 'pc-16-9', 'fx-collide'],
    ['skill', 'pc-16-9', 'fx-skill'],
  ],
})
