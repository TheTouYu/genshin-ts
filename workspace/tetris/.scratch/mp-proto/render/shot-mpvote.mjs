#!/usr/bin/env node
// shot-mpvote.mjs —— L2 出图：回大厅双方确认面板（view_mpvote v1.0）ask/wait 两态
// 跑法：QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-mpvote.mjs
// 产物：docs/shots/t2-mp/mpvote-{ask,wait,ask-mb}.png
import { MODULES } from './assemble.mjs'
import { runShots } from './shot-lib.mjs'

MODULES.VOTE = 'lua/tetris/view_mpvote.lua'

await runShots({
  scriptName: 'mp_vote',
  deps: ['CFG', 'LAY', 'KIT', 'VOTE', 'COMMON', 'PLT', 'RND'],
  sceneFile: 'mp_vote.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [
    ['vote-ask', 'pc-16-9', 'mpvote-ask', 6],
    ['vote-wait', 'pc-16-9', 'mpvote-wait', 6],
    ['vote-ask', 'mobile-16-9', 'mpvote-ask-mb', 6],
    ['vote-ask-16', 'pc-16-9', 'mpvote-ask-16', 6],
  ],
})
