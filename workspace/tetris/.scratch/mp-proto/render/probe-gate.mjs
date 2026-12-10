#!/usr/bin/env node
// probe-gate.mjs —— 用真实 main.lua 在模拟器里跑到 stage=PLAY（准备闸），出真实对局屏截图。
// 判据：截图里能看到两张盘 + 顶部「已就绪 x/2」+「我准备好了」+ 底部角色裁剪操作说明；
// 日志里出现 mp gate role=…（证明走的是 scr_mp/新 view，不是残留卡片）。
import { readFileSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
const SIM_ROOT = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const simUrl = (p) => pathToFileURL(SIM_ROOT.replace(/[\\]/g, '/') + '/' + p).href
const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))
const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..', '..', '..')
const save = JSON.parse(readFileSync(join(root, 'tetris.save.json'), 'utf8'))
const assets = sharedImageAssets()
const CANVAS = process.env.PROBE_CANVAS || 'pc-16-9'
const OUT = process.env.PROBE_OUT || join(root, 'docs/shots/t2-mp')

const packState = (o) => (o.stage | (o.mode << 3) | ((o.coop || 0) << 4) | ((o.pvp || 0) << 8)
  | ((o.players || 0) << 12) | ((o.readyMask || 0) << 16) | ((o.left || 0) << 20) | ((o.ver || 0) << 26)) >>> 0
const packSeat = (o) => ((o.s0 || 0) | ((o.s1 || 0) << 4) | ((o.s2 || 0) << 8) | ((o.s3 || 0) << 12)
  | (o.stage << 16) | ((o.ver || 0) << 19) | ((o.half || 0) << 24) | ((o.ready || 0) << 25)) >>> 0

const PRE_KEYS = process.env.PROBE_KEYS;
const CASES = {
  'coop-host': { me: 2, state: { stage: 5, mode: 0, coop: 2, players: 2, left: 60, ver: 20 },
    lo: { stage: 5, ver: 20, s0: 1, s1: 2 }, hi: { stage: 5, ver: 20, half: 1 },
    out: 'real-gate-coop-host' },
  'coop-run': { me: 2, state: { stage: 6, mode: 0, coop: 2, players: 2, left: 0, ver: 22 },
    lo: { stage: 6, ver: 22, s0: 1, s1: 2 }, hi: { stage: 6, ver: 22, half: 1 },
    out: 'real-run-coop-host' },
  'pvp-solo': { me: 1, state: { stage: 5, mode: 1, pvp: 2, players: 2, left: 60, ver: 21 },
    lo: { stage: 5, ver: 21, s0: 1, s1: 1, s2: 2, s3: 2 }, hi: { stage: 5, ver: 21, half: 1 },
    out: 'real-gate-pvp-solo' },
}
const SPEC = process.argv[2] || 'coop-host'
const cs = CASES[SPEC]
const s = createStudio(save, { workspacePath: root })
s.playStart({ canvasId: CANVAS })
const step = (n) => { for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false }) }
step(20)
s.playServerSet('PlayerSelf', 'tetris_lobby_me', cs.me)
s.playServerSet('PlayerSelf', 'tetris_seat', cs.me)
s.playServerSet('PlayerSelf', 'tetris_lobby_state', packState(cs.state))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats', packSeat(cs.lo))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats_hi', packSeat(cs.hi))
step(90)
// 可选：闸期试控（PROBE_KEYS=left,left,rot 之类），验「棋盘可直接操作」
const keys = (process.env.PROBE_KEYS || '').split(',').filter(Boolean)
for (const k of keys) {
  const keyDown = { left: 'KeyboardCraftspersonKey38Down', right: 'KeyboardCraftspersonKey39Down', rot: 'KeyboardCraftspersonKey36Down', soft: 'KeyboardCraftspersonKey37Down' }[k]
  if (!keyDown) continue
  s.playKey(keyDown, { observe: false })
  step(2)
  s.playKey(keyDown.replace(/Down$/, 'Up'), { observe: false })
  step(2)
}
step(6)
const snap = s.playGet({ view: true })
const logs = (snap.logs || []).map((r) => r.text || '')
for (const l of logs) if (/mp gate|mp prepare|mp hints|mp reset|lobby frame|mp solo|mp host|mp mirror|同步/.test(l)) console.log('LOG:', l)
const paint = flattenScenePaint(snap.scene)
const img = renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
writeFileSync(join(OUT, cs.out + '.png'), Buffer.from(img.data, 'base64'))
console.log('WROTE', join(OUT, cs.out + '.png'), img.width + 'x' + img.height, 'nodes=' + (snap.scene.nodes || []).length)
s.playStop && s.playStop()