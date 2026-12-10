#!/usr/bin/env node
// shot-shell.mjs —— 桌面壳 L2 出图：真实 main.lua + 假服务端帧（playServerSet）
// 三张：0.7（指针出界）/ 0.9（指针在窗内）/ 最小化（dock + 标题桌面）
// 判据：日志有 lobby open / lobby minimize / dock assembled；PNG 里窗口可见。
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
const outDir = join(root, 'docs/shots/mp-shell')
mkdirSync(outDir, { recursive: true })

const packState = (o) => (o.stage | (o.mode << 3) | ((o.coop || 0) << 4) | ((o.pvp || 0) << 8)
  | ((o.players || 0) << 12) | ((o.readyMask || 0) << 16) | ((o.left || 0) << 20) | ((o.ver || 0) << 26)) >>> 0
const packSeat = (o) => ((o.s0 || 0) | ((o.s1 || 0) << 4) | ((o.s2 || 0) << 8) | ((o.s3 || 0) << 12)
  | (o.stage << 16) | ((o.ver || 0) << 19) | ((o.half || 0) << 24) | ((o.ready || 0) << 25)) >>> 0

const save = JSON.parse(readFileSync(join(root, 'tetris.save.json'), 'utf8'))
const assets = sharedImageAssets()
const s = createStudio(save, { workspacePath: root })
const CANVAS = process.env.PROBE_CANVAS || 'pc-16-9'
s.playStart({ canvasId: CANVAS })
const step = (n) => { for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false }) }
const marks = () => (s.playGet({}).logs || []).map((r) => String(r.text ?? r))
// ⚠ canvasWidth 在 playStart 之后、首帧之前可能还是 undefined（NaN 坐标 ⇒ 指针事件静默失效）
const W = 1600, H = 900
const K = 1.25   // pc-16-9：k = min(1600/1280, 900/720)
const px = (lx, ly) => [W / 2 + lx, H / 2 + ly]                 // 设备像素（窗口外/调试用）
const dpx = (lx, ly) => [W / 2 + lx * K, H / 2 + ly * K]        // 设计单位 → 指针坐标（y 向上）

const samples = {}
async function shot(name) {
  const snap = s.playGet({ view: true })
  const paint = flattenScenePaint(snap.scene)
  const img = renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
  const png = Buffer.from(img.data, 'base64')
  writeFileSync(join(outDir, name + '.png'), png)
  // 像素读数（坐标 = 左上原点）：窗口左内沿空白（只有卡底+桌面）与标题字
  const cvs = createCanvas(img.width, img.height)
  const ctx = cvs.getContext('2d')
  ctx.drawImage(await loadImage(png), 0, 0)
  const d = ctx.getImageData(0, 0, img.width, img.height).data
  const at = (x, y) => { const i = (Math.round(y) * img.width + Math.round(x)) * 4; return [d[i], d[i + 1], d[i + 2], d[i + 3]] }
  samples[name] = { body: at(250, 450), title: at(800, 170), dock: at(800, 850) }
  console.log('SAMPLES ' + name + ' ' + JSON.stringify(samples[name]))
  const nodes = (snap.scene.nodes || [])
  const fitsBad = nodes.filter((x) => x.kind === 'textbox' && x.text && x.textLayout?.fits === false)
  console.log('WROTE ' + name + '.png ' + img.width + 'x' + img.height + ' nodes=' + nodes.length
    + (fitsBad.length ? ' FITS_BAD=' + fitsBad.length + ' [' + fitsBad.slice(0, 3).map((x) => x.text) + ']' : ''))
  return { nodes: nodes.length, fitsBad: fitsBad.length }
}

// 1) 进关：boot 窗（1.2s）内截图能证明「只显示正在进入房间」；本脚本重点在三张正式图
step(20)
// 2) 假服务端帧：2 人 VOTE（waiting=1 ⇒ 屏上「等待队友进入房间…」）
s.playServerSet('PlayerSelf', 'tetris_lobby_me', 2)
s.playServerSet('PlayerSelf', 'tetris_seat', 2)
s.playServerSet('PlayerSelf', 'tetris_lobby_state', packState({ stage: 1, mode: 0, coop: 0, pvp: 1, players: 2, left: 20, ver: 20 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats', packSeat({ stage: 1, ver: 20, s0: 0, s1: 0 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats_hi', packSeat({ stage: 1, ver: 20, half: 0 }))
const bOpen = marks().length
step(120)   // ~4s：过 boot 窗 + 大厅轮询（0.25s）
const bootLogs = marks().filter((l) => /lobby open|shell boot done|v11 dock|menu stage n=|lobby frame v=/.test(l))
console.log('LOGS ' + JSON.stringify(bootLogs.slice(-12)))
// 判据 A：标题页还在（大厅不关标题）+ AI 自演在跑（桌面背景）
const titleAlive = marks().some((l) => /^menu stage n=/.test(l))
const demoRuns = marks().filter((l) => /^demo act|^demo pace/.test(l)).length
console.log('CHECK titleAlive=' + titleAlive + ' demoLogs=' + demoRuns)

// 3) 0.7：指针在窗口外（左下角）
s.playPointer('move', ...px(-760, -380), { observe: false })
step(6)
const r07 = await shot('shell-0.7')
// 4) 0.9：指针在窗口内空白区（标题上方、顶部条下方）
s.playPointer('move', ...dpx(0, 258), { observe: false })
step(6)
const r09 = await shot('shell-0.9')
// 5) 最小化：点右上「—」（设计 452,250）
s.playPointer('down', ...dpx(452, 250), { observe: false }); step(1)
s.playPointer('up', ...dpx(452, 250), { observe: false }); step(8)
const miniLogs = marks().filter((l) => /lobby act minimize|lobby minimize|dock/.test(l))
console.log('MINILOGS ' + JSON.stringify(miniLogs.slice(-8)))
const rMini = await shot('shell-minimized')
// 判据 B：窗口收进 dock（桌面态）时，数字键 1 只弹房间通知、不开局
const bGate = marks().length
s.playKey('KeyboardCraftspersonKey1Down', { observe: false }); step(2)
s.playKey('KeyboardCraftspersonKey1Up', { observe: false }); step(4)
console.log('CHECK gate ' + JSON.stringify(marks().slice(bGate).filter((l) => /solo blocked|为了大家的体验|mode=/.test(l))))
// 判据 C：任意键（未映射键）也走同一条门闩
const bGate2 = marks().length
s.playKey('KeyboardCraftspersonKey6Down', { observe: false }); step(2)
s.playKey('KeyboardCraftspersonKey6Up', { observe: false }); step(4)
console.log('CHECK anykey ' + JSON.stringify(marks().slice(bGate2).filter((l) => /solo blocked/.test(l))))
// 判据 D：点 dock「大厅」还原（最小化 → dock → 窗口回来）
const bRestore = marks().length
s.playPointer('move', 759, 53, { observe: false }); step(2)
s.playPointer('down', 759, 53, { observe: false }); step(1)
s.playPointer('up', 759, 53, { observe: false }); step(6)
console.log('CHECK dock restore ' + JSON.stringify(marks().slice(bRestore).filter((l) => /lobby restore|lobby act|dock/.test(l))))
// 判据 E：服务端推进到 COUNT(4) ⇒ 自动还原
s.playPointer('down', ...dpx(452, 250), { observe: false }); step(1)
s.playPointer('up', ...dpx(452, 250), { observe: false }); step(6)
const bAuto = marks().length
s.playServerSet('PlayerSelf', 'tetris_lobby_state', packState({ stage: 4, mode: 0, coop: 0, pvp: 2, players: 2, left: 3, ver: 21 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats', packSeat({ stage: 4, ver: 21 }))
s.playServerSet('PlayerSelf', 'tetris_lobby_seats_hi', packSeat({ stage: 4, ver: 21 }))
step(40)
console.log('CHECK auto restore ' + JSON.stringify(marks().slice(bAuto).filter((l) => /lobby restore|restore auto|lobby close/.test(l))))
console.log('SUMMARY ' + JSON.stringify({ r07, r09, rMini }))
s.playStop?.()
