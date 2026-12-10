#!/usr/bin/env node
// probe-count.mjs —— COUNT 屏两件事：① 环在「帧刚到」时是不是满的（上次出图晚了 0.6s 是测量伪影）
// ② 本地走表到 0 之后屏上是什么（会不会冻在「1 秒后开局」）
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { createRequire } from 'node:module'
const SIM = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const req = createRequire(pathToFileURL(SIM.replace(/[\\]/g,'/') + '/package.json'))
const { createCanvas, loadImage } = req('@napi-rs/canvas')
const simUrl = (p) => pathToFileURL(SIM.replace(/[\\]/g,'/') + '/' + p).href
const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))
const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..', '..')
const outDir = join(root, 'docs/shots/mp-count')
mkdirSync(outDir, { recursive: true })
const packState = (o) => (o.stage | (o.mode << 3) | ((o.coop||0) << 4) | ((o.pvp||0) << 8)
  | ((o.players||0) << 12) | ((o.readyMask||0) << 16) | ((o.left||0) << 20) | ((o.ver||0) << 26)) >>> 0
const packSeat = (o) => ((o.s0||0) | ((o.s1||0)<<4) | ((o.s2||0)<<8) | ((o.s3||0)<<12)
  | (o.stage<<16) | ((o.ver||0)<<19) | ((o.half||0)<<24) | ((o.ready||0)<<25)) >>> 0
const save = JSON.parse(readFileSync(join(root, 'tetris.save.json'), 'utf8'))
const assets = sharedImageAssets()
const s = createStudio(save, { workspacePath: root })
s.playStart({ canvasId: 'pc-16-9' })
const step = (n) => { for (let i = 0; i < n; i++) s.playStep(1/30, { observe: false }) }
const texts = () => (s.playGet({ view: true }).scene.nodes || []).filter((x) => x.kind === 'textbox' && x.text).map((x) => x.text)
async function ring(name) {
  const snap = s.playGet({ view: true })
  const img = renderPaintPng(flattenScenePaint(snap.scene), snap.canvasWidth, snap.canvasHeight, assets)
  const png = Buffer.from(img.data, 'base64')
  writeFileSync(join(outDir, name + '.png'), png)
  const im = await loadImage(png)
  const cv = createCanvas(im.width, im.height); const ctx = cv.getContext('2d'); ctx.drawImage(im, 0, 0)
  const d = ctx.getImageData(0, 0, im.width, im.height).data
  const cx = im.width / 2, cy = im.height / 2 - 12.5
  let filled = 0
  for (let deg = 0; deg < 360; deg++) {
    const th = (deg - 90) * Math.PI / 180
    let acc = 0, seen = 0
    for (let r = 138; r <= 152; r++) {
      const x = Math.round(cx + r * Math.cos(th)), y = Math.round(cy + r * Math.sin(th))
      const i = (y * im.width + x) * 4
      seen++; if (d[i+2] - d[i] > 55) acc++
    }
    if (acc > seen / 2) filled++
  }
  const t = texts()
  const digit = t.find((x) => /^[0-9]$/.test(x))
  const sub = t.find((x) => /秒后开局/.test(x))
  console.log(name + ' ring=' + (filled / 3.6).toFixed(0) + '% digit=' + digit + ' sub=' + sub)
}
step(20)
s.playServerSet('PlayerSelf', 'tetris_lobby_me', 2)
s.playServerSet('PlayerSelf', 'tetris_seat', 2)
s.playServerSet('PlayerSelf', 'tetris_lobby_state', packState({ stage: 1, coop: 1, pvp: 1, players: 4, left: 20, ver: 20 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats', packSeat({ stage: 1, ver: 20 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats_hi', packSeat({ stage: 1, ver: 20 }))
step(30)
// A) 帧刚落地就拍（1 帧后）
s.playServerSet('PlayerSelf', 'tetris_lobby_state', packState({ stage: 4, coop: 3, pvp: 1, players: 4, left: 3, ver: 21 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats', packSeat({ stage: 4, ver: 21, half: 3 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats_hi', packSeat({ stage: 4, ver: 21, half: 3 }))
step(2)
await ring('probe-ring-t0')
// B) 服务端不再更新：本地走表 6 秒（远超 3 秒）
step(180)
await ring('probe-ring-stuck')
console.log('STUCK TEXTS ' + JSON.stringify(texts().filter((x) => /秒后开局|倒计时|等你|等待|进入对局/.test(x))))
s.playStop?.()
