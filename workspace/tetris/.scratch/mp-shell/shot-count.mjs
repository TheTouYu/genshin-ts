#!/usr/bin/env node
// shot-count.mjs —— COUNT（第 3 步倒计时）出图 + 文案清单
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { createRequire } from 'node:module'

const SIM_ROOT = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const simUrl = (p) => pathToFileURL(SIM_ROOT.replace(/[\\]/g, '/') + '/' + p).href
const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))
const requireSim = createRequire(pathToFileURL(SIM_ROOT.replace(/[\\]/g, '/') + '/package.json'))
const { createCanvas, loadImage } = requireSim('@napi-rs/canvas')
const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..', '..')
const outDir = join(root, 'docs/shots/mp-count')
mkdirSync(outDir, { recursive: true })

const packState = (o) => (o.stage | (o.mode << 3) | ((o.coop || 0) << 4) | ((o.pvp || 0) << 8)
  | ((o.players || 0) << 12) | ((o.readyMask || 0) << 16) | ((o.left || 0) << 20) | ((o.ver || 0) << 26)) >>> 0
const packSeat = (o) => ((o.s0 || 0) | ((o.s1 || 0) << 4) | ((o.s2 || 0) << 8) | ((o.s3 || 0) << 12)
  | (o.stage << 16) | ((o.ver || 0) << 19) | ((o.half || 0) << 24) | ((o.ready || 0) << 25)) >>> 0

const save = JSON.parse(readFileSync(join(root, 'tetris.save.json'), 'utf8'))
const assets = sharedImageAssets()
const s = createStudio(save, { workspacePath: root })
s.playStart({ canvasId: 'pc-16-9' })
const step = (n) => { for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false }) }
const marks = () => (s.playGet({}).logs || []).map((r) => String(r.text ?? r))
const W = 1600, H = 900, K = 1.25
const dpx = (lx, ly) => [W / 2 + lx * K, H / 2 - ly * K]

async function shot(name, wantTexts) {
  const snap = s.playGet({ view: true })
  const paint = flattenScenePaint(snap.scene)
  const img = renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
  const png = Buffer.from(img.data, 'base64')
  writeFileSync(join(outDir, name + '.png'), png)
  const nodes = (snap.scene.nodes || [])
  const fitsBad = nodes.filter((x) => x.kind === 'textbox' && x.text && x.textLayout?.fits === false)
  console.log('WROTE ' + name + ' nodes=' + nodes.length
    + (fitsBad.length ? ' FITS_BAD=' + fitsBad.length + ' [' + fitsBad.slice(0, 4).map((x) => x.text) + ']' : ''))
  if (wantTexts) {
    const texts = nodes.filter((x) => x.kind === 'textbox' && x.text).map((x) => x.text)
    console.log('TEXTS ' + name + ' ' + JSON.stringify(texts))
  }
  return { nodes: nodes.length, fitsBad: fitsBad.length }
}

step(20)
s.playServerSet('PlayerSelf', 'tetris_lobby_me', 2)
s.playServerSet('PlayerSelf', 'tetris_seat', 2)
// 先进 VOTE，再进 COUNT，模拟真实阶段迁移（让 auto-restore 走一遍）
s.playServerSet('PlayerSelf', 'tetris_lobby_state', packState({ stage: 1, mode: 0, coop: 1, pvp: 1, players: 4, left: 20, ver: 20 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats', packSeat({ stage: 1, ver: 20 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats_hi', packSeat({ stage: 1, ver: 20 }))
step(30)

async function setCount(o) {
  s.playServerSet('PlayerSelf', 'tetris_lobby_state', packState({ stage: 4, ver: (o.ver || 21), ...o }))
  s.playServerSet('PlayerSelf', 'tetris_lobby_seats', packSeat({ stage: 4, ver: (o.ver || 21), half: 3 }))
  s.playServerSet('PlayerSelf', 'tetris_lobby_seats_hi', packSeat({ stage: 4, ver: (o.ver || 21), half: 3 }))
  step(20)
}

// A) 4 人合作 · 倒计时 3
await setCount({ mode: 0, coop: 3, pvp: 1, players: 4, left: 3, ver: 21 })
await shot('count-coop-3', true)
// B) 4 人合作 · 倒计时 1（看数字与环都缩了没）
await setCount({ mode: 0, coop: 3, pvp: 1, players: 4, left: 1, ver: 22 })
await shot('count-coop-1', false)
// C) 4 人 2v2 · 倒计时 2（蓝/红 对摘要）
await setCount({ mode: 1, coop: 1, pvp: 3, players: 4, left: 2, ver: 23 })
await shot('count-pvp-2', true)
// D) 平票（2:2）· 按合作开局 · 倒计时 2（modeNote 要出现在摘要里）
await setCount({ mode: 0, coop: 2, pvp: 2, players: 4, left: 2, ver: 24 })
await shot('count-tie-2', true)
// E) 1v1（2 人对抗）· 倒计时 3
await setCount({ mode: 1, coop: 0, pvp: 2, players: 2, left: 3, ver: 25 })
await shot('count-1v1-3', true)
console.log('LOGTAIL ' + JSON.stringify(marks().slice(-14)))
s.playStop?.()
