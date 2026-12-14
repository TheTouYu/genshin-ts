#!/usr/bin/env node
// qxqy/home-v14.mjs —— v14 主页棋盘回归：隔离构建 + 真实模拟器链路 + 跨帧十列/残留审计
// ---------------------------------------------------------------------------
// 为什么要有这份回归（2026-12-14，用户图 78f1458：主页演示棋盘右侧约两列出现绿色竖线、
// 网格异色、底部方块断层）：根因是多人同局重开（SETTLE 7 → PLAY 5）时 FN.enterMode 覆盖
// G[2] 而不销毁旧盘 205 个 p2 控件；旧 p2 板留在 +DUAL_CX，回标题后从视窗右侧露出约两列，
// 盖住 G[1] 的第 8、9 列。本脚本把那条真实链路做成可重复跑的回归：
//   1) 把当前 lua/ 复制到 .scratch/v14-home/ws-run 隔离构建（不写真实 tetris.save.json / device-package）
//   2) 用 .scratch/v14-home/sim（共享模拟器的隔离副本 + 真实设备画布 2098.31×900）跑真实 MP 帧注入
//   3) 每帧审计场景：G[1] 恰 200 格/十列等距/二十行、视窗与左右框对称、标题 0 个 p2 控件、
//      双盘恰一套 p2（205，不允许多套累积）、无控件重名；标题帧再做像素审计（十列网格同色、
//      棋盘内部无 p2 绿色竖线）
// 用法：
//   node qxqy/home-v14.mjs                                  # 隔离构建当前 lua 并跑全部场景（tag=after）
//   node qxqy/home-v14.mjs --main .scratch/v14-home/baseline-main.lua --tag before
//                                                           # 用修复前 main 复现泄漏（预期 FAIL，对照用）
//   node qxqy/home-v14.mjs --no-build --tag after           # 复用上次隔离构建（改测试脚本时用）
//   node qxqy/home-v14.mjs --canvas pc-2098x899,mobile-16-9 --tag after
// 产物：.scratch/v14-home/home-v14/<tag>/（每屏 PNG、metrics.json、summary.txt、build.log）
// 退出码：0=全部断言通过；1=有失败（--main baseline 时应失败，用以证明回归有判定力）。
import { readFileSync, writeFileSync, mkdirSync, existsSync, mkdtempSync, cpSync, readdirSync, symlinkSync, realpathSync } from 'node:fs'
import { dirname, join, resolve, delimiter } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { spawnSync } from 'node:child_process'
import { createRequire } from 'node:module'

const here = dirname(fileURLToPath(import.meta.url))
const ROOT = join(here, '..')
const WORK = join(ROOT, '.scratch/v14-home')
const argv = process.argv.slice(2)
const opt = (name, dflt) => { const i = argv.indexOf('--' + name); return i >= 0 ? (argv[i + 1] ?? '') : dflt }
const flag = (name) => argv.includes('--' + name)
const TAG = opt('tag', 'run')
const OUT = join(WORK, 'home-v14', TAG)
const SIM_ROOT = (process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator').replace(/\\/g, '/')
const CANVASES = (opt('canvas', 'pc-2098x899,mobile-16-9')).split(',').map((s) => s.trim()).filter(Boolean)
const MAIN_OVERRIDE = opt('main', '')
const NO_BUILD = flag('no-build')
mkdirSync(OUT, { recursive: true })

const failures = []
function fail(scope, msg) { failures.push(scope + ': ' + msg); console.log('FAIL ' + scope + ' :: ' + msg) }
function ok(scope, msg) { console.log('ok   ' + scope + ' :: ' + msg) }

// ===== 1. 隔离构建（只读工作区 lua/ + qxqy/，写到 .scratch/v14-home/ws-run）=====
function findLuaBin() {
  const cands = [process.env.LUA53_DIR, 'E:/tools/lua53', 'E:\\tools\\lua53', '/e/tools/lua53', '/usr/bin'].filter(Boolean)
  for (const d of cands) { if (existsSync(join(d, 'luac5.3.exe')) || existsSync(join(d, 'luac5.3'))) return d }
  return null
}
function runBuild() {
  const runRoot = mkdtempSync(join(WORK, 'ws-run-'))
  cpSync(join(ROOT, 'lua'), join(runRoot, 'lua'), { recursive: true })
  cpSync(join(ROOT, 'qxqy'), join(runRoot, 'qxqy'), { recursive: true })
  if (MAIN_OVERRIDE) {
    const src = resolve(process.cwd(), MAIN_OVERRIDE)
    if (!existsSync(src)) throw new Error('--main 文件不存在: ' + src)
    cpSync(src, join(runRoot, 'lua/main.lua'))
    console.log('main override : ' + src)
  }
  mkdirSync(join(runRoot, 'device-package'), { recursive: true })
  const luaBin = findLuaBin()
  if (!luaBin) throw new Error('找不到 luac5.3（设 LUA53_DIR，或把 lua53 放在 E:/tools/lua53）')
  const env = { ...process.env, QXQY_SIMULATOR: SIM_ROOT, PATH: luaBin + delimiter + (process.env.PATH || '') }
  const r = spawnSync(process.execPath, ['qxqy/build.mjs'], { cwd: runRoot, env, encoding: 'utf8' })
  writeFileSync(join(OUT, 'build.log'), (r.stdout || '') + (r.stderr || ''))
  if (r.status !== 0) throw new Error('隔离构建失败（见 ' + join(OUT, 'build.log') + '）:\n' + ((r.stderr || r.stdout || '').slice(-1800)))
  const out = r.stdout || ''
  const locals = /main locals\s*:\s*(\d+)\/200/.exec(out)
  const compiled = /lua compile\s*:\s*ok \((\d+) files/.exec(out)
  const files = compiled ? Number(compiled[1]) : null
  const maxLocals = locals ? Number(locals[1]) : null
  if (maxLocals != null && maxLocals > 190) throw new Error('main locals ' + maxLocals + '/200 > 190（真机会拒载）')
  return { runRoot, maxLocals, files, savePath: join(runRoot, 'tetris.save.json') }
}

// ===== 2. 隔离模拟器副本（+ 真实设备画布 2098.31×900；不改共享模拟器）=====
const DEVICE_CANVAS = {
  id: 'pc-2098x899', device: 'pc', platform: 'KEYBOARD',
  width: 2098.3098144531, height: 899.99975585938, ratio: '21:9',
  luaDevice: 'KeyboardAndMouse', label: 'PC 2098.31×900 (device 3737)',
}
function relinkTree(src, dst) {
  if (!existsSync(src)) return
  for (const e of readdirSync(src, { withFileTypes: true })) {
    const s = join(src, e.name), d = join(dst, e.name)
    if (e.isSymbolicLink()) { symlinkSync(realpathSync(s), d, 'junction') }
    else if (e.isDirectory()) { mkdirSync(d, { recursive: true }); relinkTree(s, d) }
  }
}
function ensureSim() {
  const simDir = join(WORK, 'sim')
  const constFile = join(simDir, 'studio', 'constants.js')
  if (existsSync(constFile) && readFileSync(constFile, 'utf8').includes("'pc-2098x899'")) return simDir
  console.log('preparing isolated simulator copy at ' + simDir + ' (shared simulator untouched)')
  if (existsSync(simDir)) throw new Error('保留已有模拟器副本，请检查目录 ' + simDir)
  mkdirSync(simDir, { recursive: true })
  const skipStudioNm = (src) => !/studio[\\/]node_modules([\\/]|$)/.test(src.replace(/\\/g, '/'))
  cpSync(join(SIM_ROOT, 'studio'), join(simDir, 'studio'), { recursive: true, filter: skipStudioNm })
  cpSync(join(SIM_ROOT, 'client'), join(simDir, 'client'), { recursive: true })
  if (existsSync(join(SIM_ROOT, 'package.json'))) cpSync(join(SIM_ROOT, 'package.json'), join(simDir, 'package.json'))
  mkdirSync(join(simDir, 'studio', 'node_modules'), { recursive: true })
  relinkTree(join(SIM_ROOT, 'studio', 'node_modules'), join(simDir, 'studio', 'node_modules'))
  symlinkSync(join(SIM_ROOT, 'node_modules'), join(simDir, 'node_modules'), 'junction')
  const src = readFileSync(constFile, 'utf8')
  const m = /('pc-21-9': \{[\s\S]*?\n  \},\n)/.exec(src)
  if (!m) throw new Error('无法在 constants.js 定位 pc-21-9 预设')
  const body = Object.entries(DEVICE_CANVAS).map(([k, v]) => '    ' + k + ': ' + (typeof v === 'string' ? "'" + v + "'" : String(v)) + ',').join('\n')
  const ins = "  '" + DEVICE_CANVAS.id + "': {\n" + body + '\n  },\n'
  writeFileSync(constFile, src.replace(m[1], m[1] + ins))
  if (!readFileSync(constFile, 'utf8').includes("'pc-2098x899'")) throw new Error('隔离模拟器画布预设写入失败')
  return simDir
}

pathCheck()
function pathCheck() {
  if (!existsSync(join(ROOT, 'lua/main.lua'))) throw new Error('ROOT 不是 tetris 工程: ' + ROOT)
}
const simDir = ensureSim()
const simUrl = (p) => pathToFileURL(join(simDir, p.replace(/\\/g, '/'))).href
const studioMod = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))
const assets = sharedImageAssets()
const req = createRequire(join(simDir, 'noop.js'))
const canvasLib = req(join(simDir, 'studio/node_modules/@napi-rs/canvas'))

let buildInfo
if (NO_BUILD) {
  const runRoot = resolve(opt('workspace',join(WORK, 'ws-run')))
  if (!existsSync(join(runRoot,'tetris.save.json'))) throw new Error('--no-build 需传 --workspace 已构建目录')
  buildInfo = { runRoot, maxLocals: null, files: null, savePath: join(runRoot, 'tetris.save.json') }
} else {
  buildInfo = runBuild()
}
const runRoot = buildInfo.runRoot
const save = JSON.parse(readFileSync(buildInfo.savePath, 'utf8'))
// 当前 main 可能有两套多人接线：旧 lobbyTick（tetris_lobby_state 帧）或新 scr_session（tetris_mp_msg 帧）。
// 旧帧场景只在旧接线下有意义；新接线由 qxqy/v14-entry.mjs 驱动，本脚本自动跳过并记录。
const mainSrc = readFileSync(join(runRoot, 'lua/main.lua'), 'utf8')
const hasSession = /FN\.session\s*=\s*loadModule\('scr_session'\)/.test(mainSrc)
const legacyMp = flag('legacy-mp') || !hasSession
ok('build', 'isolated ' + runRoot + ' locals=' + buildInfo.maxLocals + ' files=' + buildInfo.files + ' main=' + (hasSession ? 'session' : 'legacy') + ' legacyMp=' + legacyMp)

// ===== 3. 场景审计 =====+
const CELL_RE = /^cell\d+$/
const P2_RE = /^p2(cell|frame|plate)/
function nodeBox(n) {
  const m = n.matrix || { a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0 }
  const w = Math.abs(Number(n.sourceWidth || 0) * Math.hypot(m.a || 0, m.b || 0))
  const h = Math.abs(Number(n.sourceHeight || 0) * Math.hypot(m.c || 0, m.d || 0))
  return { x: Number(m.tx) || 0, y: Number(m.ty) || 0, w, h, left: m.tx - w / 2, right: m.tx + w / 2, top: m.ty + h / 2, bottom: m.ty - h / 2 }
}
function uniqSorted(arr, eps = 0.06) {
  const out = []
  for (const v of arr.slice().sort((a, b) => a - b)) if (!out.length || Math.abs(v - out[out.length - 1]) > eps) out.push(v)
  return out
}
function decodePng(buf) {
  return canvasLib.loadImage(buf).then((img) => {
    const cv = canvasLib.createCanvas(img.width, img.height)
    const ctx = cv.getContext('2d')
    ctx.drawImage(img, 0, 0)
    const d = ctx.getImageData(0, 0, img.width, img.height).data
    return { w: img.width, h: img.height, px: (x, y) => { const i = (y * img.width + x) * 4; return [d[i], d[i + 1], d[i + 2]] } }
  })
}

// 标题几何：十列×二十行等距；格子全在视窗内且左右留边对称；左右外框/背板对称
function auditTitleGeometry(scope, nodes, cells, rec) {
  const byName = new Map()
  for (const n of nodes) if (n.name) byName.set(n.name, n)
  const wL = byName.get('menuWallL'), wR = byName.get('menuWallR')
  if (!wL || !wR) { fail(scope, '缺 menuWallL/R'); return }
  const bL = nodeBox(wL), bR = nodeBox(wR)
  const winL = bL.right, winR = bR.left
  if (Math.abs((winL + winR) / 2) > 1.0) fail(scope, '视窗中心偏 ' + ((winL + winR) / 2).toFixed(2))
  const cb = cells.map((n) => ({ n, ...nodeBox(n) }))
  const cols = uniqSorted(cb.map((c) => c.x))
  const rows = uniqSorted(cb.map((c) => c.y)).sort((a, b) => b - a)
  if (cols.length !== 10) fail(scope, '十列不成立 cols=' + cols.length + ' x=[' + cols.map((v) => v.toFixed(1)).join(',') + ']')
  if (rows.length !== 20) fail(scope, '二十行不成立 rows=' + rows.length)
  for (const cx of cols) {
    const cnt = cb.filter((c) => Math.abs(c.x - cx) <= 0.06).length
    if (cnt !== 20) { fail(scope, '列内格数 ' + cnt + ' ≠ 20 @x=' + cx.toFixed(1)); break }
  }
  let pitch = 0
  if (cols.length > 1) {
    const ds = []
    for (let i = 1; i < cols.length; i++) ds.push(cols[i] - cols[i - 1])
    pitch = ds[0]
    const spread = Math.max(...ds) - Math.min(...ds)
    if (spread > 0.06) fail(scope, '十列间距不齐 spread=' + spread.toFixed(3))
  }
  const leftEdge = Math.min(...cb.map((c) => c.left)), rightEdge = Math.max(...cb.map((c) => c.right))
  if (leftEdge < winL - 0.8 || rightEdge > winR + 0.8) {
    fail(scope, '格子越出视窗 cells[' + leftEdge.toFixed(1) + ',' + rightEdge.toFixed(1) + '] win[' + winL.toFixed(1) + ',' + winR.toFixed(1) + ']')
  }
  if (Math.abs((leftEdge - winL) - (winR - rightEdge)) > 1.4) fail(scope, '左右留边不对称 ' + (leftEdge - winL).toFixed(2) + ' vs ' + (winR - rightEdge).toFixed(2))
  const f1 = byName.get('frame1'), f2 = byName.get('frame2')
  if (!f1 || !f2) fail(scope, '缺 frame1/2')
  else {
    const b1 = nodeBox(f1), b2 = nodeBox(f2)
    if (Math.abs(b1.x + b2.x) > 0.6) fail(scope, '左右外框不对称 ' + b1.x.toFixed(1) + ' / ' + b2.x.toFixed(1))
    if (Math.abs(b2.x - winR) > 5.5) fail(scope, '右外框距视窗缘 ' + Math.abs(b2.x - winR).toFixed(2) + ' > 5.5')
  }
  const plate = byName.get('boardPlate')
  if (!plate) fail(scope, '缺 boardPlate')
  else {
    const bp = nodeBox(plate)
    if (Math.abs(bp.x) > 0.6) fail(scope, '背板偏心 ' + bp.x.toFixed(2))
    if (pitch > 0 && Math.abs(bp.w - (10 * pitch + 6)) > 1.2) fail(scope, '背板宽 ' + bp.w.toFixed(1) + ' ≠ 10×pitch+6=' + (10 * pitch + 6).toFixed(1))
    if (bp.left > leftEdge + 0.6 || bp.right < rightEdge - 0.6) fail(scope, '背板未覆盖棋盘右缘')
  }
  rec.geo = { cols: cols.length, rows: rows.length, pitch: +pitch.toFixed(2), cellW: +cb[0].w.toFixed(2), win: [+winL.toFixed(2), +winR.toFixed(2)], cells: [+leftEdge.toFixed(2), +rightEdge.toFixed(2)], leftGap: +(leftEdge - winL).toFixed(2), rightGap: +(winR - rightEdge).toFixed(2) }
}

// 像素审计（标题帧）：十列网格间隙同色（防右两列异色）；棋盘内部无 p2 绿框竖线（防旧盘盖住）
async function pixelAudit(scope, s, rec) {
  const img = renderPaintPng(flattenScenePaint(s.scene), s.canvasWidth, s.canvasHeight, assets)
  const dec = await decodePng(Buffer.from(img.data, 'base64'))
  const nodes = s.scene.nodes || []
  const cells = nodes.filter((n) => CELL_RE.test(n.name || '')).map((n) => nodeBox(n))
  const cols = uniqSorted(cells.map((c) => c.x))
  const rows = uniqSorted(cells.map((c) => c.y)).sort((a, b) => b - a)
  if (cols.length !== 10 || rows.length < 2) { fail(scope, '像素审计找不到十列棋盘'); return }
  const cw = s.canvasWidth, ch = s.canvasHeight
  const at = (x, y) => {
    const ix = Math.round(cw / 2 + x), iy = Math.round(ch / 2 - y)
    if (ix < 0 || iy < 0 || ix >= dec.w || iy >= dec.h) return [255, 255, 255]
    return dec.px(ix, iy)
  }
  const luma = (c) => 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
  // 每列取行间隙（第 0..3 个行间中点、列中心）上的最深像素 = 网格线色
  const colGap = []
  for (let c = 0; c < cols.length; c++) {
    let best = null
    for (let r = 0; r < Math.min(4, rows.length - 1); r++) {
      const gy = (rows[r] + rows[r + 1]) / 2
      for (let dx = -1; dx <= 1; dx++) { const p = at(cols[c] + dx, gy); if (!best || luma(p) < luma(best)) best = p }
    }
    colGap.push(best)
  }
  const base = colGap[Math.floor(colGap.length / 2)]
  const badCols = []
  for (let i = 0; i < colGap.length; i++) {
    const d = Math.max(Math.abs(colGap[i][0] - base[0]), Math.abs(colGap[i][1] - base[1]), Math.abs(colGap[i][2] - base[2]))
    if (d > 7) badCols.push(i + 1)
  }
  if (badCols.length) fail(scope, '网格异色列: ' + badCols.join(',') + ' 色=' + JSON.stringify(colGap))
  // 棋盘内部（避开外框 3px）扫描 p2 绿框色 (84,142,69)：正常标题网格色为 (224,241,214)、外框绿为 (95,168,79)
  const x0 = Math.round(cw / 2 + cols[0] + 3), x1 = Math.round(cw / 2 + cols[cols.length - 1] - 3)
  const y0 = Math.round(ch / 2 - rows[0] + 3), y1 = Math.round(ch / 2 - rows[rows.length - 1] - 3)
  let greenLine = 0
  for (let y = Math.max(0, y0); y <= Math.min(dec.h - 1, y1); y += 2) {
    for (let x = Math.max(0, x0); x <= Math.min(dec.w - 1, x1); x++) {
      const p = dec.px(x, y)
      if (Math.abs(p[0] - 84) <= 14 && Math.abs(p[1] - 142) <= 14 && Math.abs(p[2] - 69) <= 14) greenLine++
    }
  }
  if (greenLine > 12) fail(scope, '棋盘内部检出 p2 绿色竖线像素 ' + greenLine + ' 个')
  rec.pixel.push({ frame: scope, colGap, badCols, greenLine })
}

function makeCtx(app, canvasId, scenName) {
  const rec = { scenario: scenName, canvasId, frames: 0, titleFrames: 0, playFrames: 0, p2Max: 0, p2TitleMax: 0, nodesMax: 0, nodesTitleMin: null, nodesTitleMax: null, geo: null, pixel: [], logs: [] }
  let seq = 0
  const ctx = { app, rec, hasSession }
  ctx.step = (n = 1) => { for (let i = 0; i < n; i++) app.playStep(1 / 30, { observe: false }) }
  ctx.key = (t) => app.playKey(t, { observe: false })
  ctx.press = (base) => { ctx.key(base + 'Down'); ctx.step(1); ctx.key(base + 'Up') }
  ctx.click = (name) => app.playClick(name, { observe: false })
  ctx.setVars = (name, val) => app.playServerSet('PlayerSelf', name, val)
  ctx.frame = (stage, ver, left, slots, ready = 0, mode = 0) => {
    const state = (stage | (mode << 3) | (2 << 12) | (left << 20) | (ver << 26))
    const lo = ((slots[0] || 0) | ((slots[1] || 0) << 4) | ((slots[2] || 0) << 8) | ((slots[3] || 0) << 12) | (stage << 16) | (ver << 19) | (0 << 24) | (ready << 25))
    const hi = ((0) | (stage << 16) | (ver << 19) | (1 << 24))
    ctx.setVars('tetris_lobby_state', state)
    ctx.setVars('tetris_lobby_seats', lo)
    ctx.setVars('tetris_lobby_seats_hi', hi)
  }
  ctx.audit = (tag, opts = {}) => {
    seq++
    const scope = canvasId + '/' + scenName + '#' + seq + (tag ? ' ' + tag : '')
    const s = app.playGet({ view: true })
    rec.frames++
    const nodes = s.scene.nodes || []
    rec.nodesMax = Math.max(rec.nodesMax, nodes.length)
    const cells = nodes.filter((n) => CELL_RE.test(n.name || ''))
    const p2 = nodes.filter((n) => P2_RE.test(n.name || ''))
    const walls = nodes.filter((n) => /^menuWall/.test(n.name || ''))
    const isTitle = walls.length === 4
    rec.p2Max = Math.max(rec.p2Max, p2.length)
    if (opts.expectTitle === true && !isTitle) fail(scope, '期望标题屏但 menuWall=' + walls.length)
    if (opts.expectTitle === false && isTitle) fail(scope, '期望非标题屏但 menuWall=4')
    const seen = new Map()
    for (const n of nodes) if (n.name) seen.set(n.name, (seen.get(n.name) || 0) + 1)
    // 1v1 双席位各有自己的技能区，sk* 节点同名是既有双席位设计（与棋盘/残留无关），不计入重名告警
    const dups = [...seen].filter(([n, c]) => c > 1 && !/^sk/.test(n)).map(([n, c]) => n + '×' + c)
    if (dups.length) fail(scope, '控件重名: ' + dups.slice(0, 8).join(', '))
    // 新 session 的教学/房间/观战界面不画 G[1] 棋盘（cells=0）；旧流程全程 200 格。
    // 只要画面里有 cell* 就必须恰好 200；标题屏必须 200 且十列几何成立。
    if (isTitle && cells.length !== 200) fail(scope, '标题 G[1] 棋盘格数=' + cells.length + '（应 200）')
    else if (!isTitle && cells.length > 0 && cells.length !== 200) fail(scope, 'G[1] 棋盘格数=' + cells.length + '（应 200）')
    if (opts.expectP2 != null && p2.length !== opts.expectP2) fail(scope, 'p2 控件数=' + p2.length + ' ≠ ' + opts.expectP2 + '（单套 205）')
    if (p2.length > 205) fail(scope, 'p2 控件多套泄漏 p2=' + p2.length + '（单套 205，引擎上限约 430）')
    if (isTitle) {
      rec.titleFrames++
      rec.p2TitleMax = Math.max(rec.p2TitleMax, p2.length)
      rec.nodesTitleMin = rec.nodesTitleMin == null ? nodes.length : Math.min(rec.nodesTitleMin, nodes.length)
      rec.nodesTitleMax = rec.nodesTitleMax == null ? nodes.length : Math.max(rec.nodesTitleMax, nodes.length)
      if (p2.length !== 0) fail(scope, '标题屏残留 p2 控件 ' + p2.length + ' 个（应 0）')
      auditTitleGeometry(scope, nodes, cells, rec)
      if (opts.pixel) {
        if (pixelPending) throw new Error('pixelAudit 不允许嵌套')
        pixelPending = pixelAudit(scope, s, rec).finally(() => { pixelPending = null })
        return pixelPending.then(() => s, (e) => { fail(scope, '像素审计异常: ' + (e && e.message || e)); return s })
      }
    } else {
      rec.playFrames++
      if (p2.length === 205) {
        const p2cells = p2.filter((n) => /^p2cell\d+$/.test(n.name || ''))
        if (p2cells.length !== 200) fail(scope, '双盘 p2 格数=' + p2cells.length + '（应 200）')
        const p2frames = p2.filter((n) => /^p2frame\d+$/.test(n.name || ''))
        if (p2frames.length !== 4) fail(scope, '双盘 p2 框数=' + p2frames.length + '（应 4）')
      }
    }
    return s
  }
  let pixelPending = null
  ctx.flush = async () => { if (pixelPending) await pixelPending }
  ctx.shot = async (name) => {
    await ctx.flush()
    const s = app.playGet({ view: true })
    const img = renderPaintPng(flattenScenePaint(s.scene), s.canvasWidth, s.canvasHeight, assets)
    const file = join(OUT, canvasId + '__' + name + '.png')
    writeFileSync(file, Buffer.from(img.data, 'base64'))
    if (s.logs && s.logs.length) rec.logs = s.logs.map((r) => r.text || r).slice(-40)
    return file
  }
  ctx.logs = () => (app.playGet({ view: true }).logs || []).map((r) => r.text || r)
  return ctx
}

// 连续帧标题审计（跨帧全列）
async function auditTitleFrames(ctx, tag, n = 8, pixelEvery = 4) {
  for (let i = 0; i < n; i++) {
    ctx.step(1)
    await ctx.audit(tag + '+f' + i, { expectTitle: true, pixel: (i % pixelEvery) === 0 })
  }
}

// ===== 4. 场景 =====+
const SLOTS_COOP = [7, 5], SLOTS_PVP = [5, 5]
const SCENARIOS = [
  {
    name: 'first-entry',
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId })
      ctx.step(50)
      await ctx.audit('entry', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'entry', 8, 4)
      ctx.rec.art = await ctx.shot('01-first-entry')
    },
  },
  {
    name: 'casual-exit',
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId })
      ctx.step(48)
      await ctx.audit('entry', { expectTitle: true })
      if (ctx.hasSession) {
        // v14：单人休闲先走逐步教学（练习盘不画 G[1]，8 个核心操作后进入自由练习，再点主按钮进正式局）
        ctx.press('KeyboardCraftspersonKey1'); ctx.step(25)
        await ctx.audit('guide', { expectTitle: false })
        for (const k of [41, 38, 39, 36, 37, 41, 14, 12]) { ctx.press('KeyboardCraftspersonKey' + k); ctx.step(3) }
        ctx.step(10)
        ctx.click('guideBtnPrimaryHit'); ctx.step(25)
        await ctx.audit('play', { expectTitle: false, expectP2: 0 })
      } else {
        ctx.press('KeyboardCraftspersonKey1'); ctx.step(22); ctx.press('KeyboardJumpKey'); ctx.step(90)
        await ctx.audit('play', { expectTitle: false, expectP2: 0 })
      }
      ctx.press('KeyboardCraftspersonKey22'); ctx.step(6); ctx.press('KeyboardCraftspersonKey22'); ctx.step(10)
      await ctx.audit('exit', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'exit', 8, 4)
      ctx.rec.art = await ctx.shot('02-casual-exit-title')
    },
  },
  {
    name: 'local-pvp-exit',
    needsPc: true,
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId }); ctx.step(48)
      await ctx.audit('entry', { expectTitle: true })
      ctx.press('KeyboardCraftspersonKey3'); ctx.step(28)
      ctx.press('KeyboardJumpKey'); ctx.step(10); ctx.press('KeyboardCraftspersonKey38'); ctx.step(140)
      await ctx.audit('pvp-play', { expectTitle: false, expectP2: 205 }); ctx.rec.artPlay = await ctx.shot('08-local-pvp-play')
      ctx.press('KeyboardCharacterSkill3Key'); ctx.step(28)
      await ctx.audit('title', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'title', 8, 4)
      await ctx.flush()
      ctx.rec.art = await ctx.shot('08-local-pvp-exit-title')
    },
  },
  {
    name: 'local-coop-exit',
    needsPc: true,
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId }); ctx.step(48)
      await ctx.audit('entry', { expectTitle: true })
      ctx.press('KeyboardCraftspersonKey4'); ctx.step(28)
      ctx.press('KeyboardCraftspersonKey36'); ctx.step(8); ctx.press('KeyboardCraftspersonKey39'); ctx.step(140)
      await ctx.audit('coop-play', { expectTitle: false, expectP2: 205 }); ctx.rec.artPlay = await ctx.shot('09-local-coop-play')
      ctx.press('KeyboardCharacterSkill3Key'); ctx.step(28)
      await ctx.audit('title', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'title', 8, 4)
      await ctx.flush()
      ctx.rec.art = await ctx.shot('09-local-coop-exit-title')
    },
  },
  {
    name: 'coop-settle-back',
    needsLegacy: true,
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId }); ctx.step(45)
      ctx.setVars('tetris_seat', 5); ctx.setVars('tetris_lobby_me', 5)
      ctx.frame(1, 1, 20, SLOTS_COOP); ctx.step(30)
      ctx.frame(5, 5, 58, SLOTS_COOP); ctx.step(45); await ctx.audit('gate', { expectTitle: false, expectP2: 205 })
      ctx.frame(6, 6, 0, SLOTS_COOP); ctx.step(50); await ctx.audit('run', { expectTitle: false, expectP2: 205 })
      ctx.frame(7, 7, 0, SLOTS_COOP); ctx.step(25); await ctx.audit('settle', { expectTitle: false, expectP2: 205 })
      ctx.frame(1, 8, 20, SLOTS_COOP); ctx.step(75)
      ctx.frame(0, 9, 0, SLOTS_COOP); ctx.step(30)
      await ctx.audit('title', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'title', 8, 4)
      ctx.rec.art = await ctx.shot('03-coop-settle-title')
    },
  },
  {
    name: 'coop-restart',
    needsLegacy: true,
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId }); ctx.step(45)
      ctx.setVars('tetris_seat', 5); ctx.setVars('tetris_lobby_me', 5)
      ctx.frame(1, 1, 20, SLOTS_COOP); ctx.step(30)
      ctx.frame(5, 5, 58, SLOTS_COOP); ctx.step(45); await ctx.audit('gate', { expectTitle: false, expectP2: 205 })
      ctx.frame(6, 6, 0, SLOTS_COOP); ctx.step(50); await ctx.audit('run', { expectTitle: false, expectP2: 205 })
      ctx.frame(7, 7, 0, SLOTS_COOP); ctx.step(25); await ctx.audit('settle', { expectTitle: false, expectP2: 205 })
      // ★ 缺陷复现点：同局重开（SETTLE 7 → PLAY 5）经 mpPrepare→enterMode，旧 G[2] 必须被销毁
      ctx.frame(5, 8, 58, SLOTS_COOP); ctx.step(45); await ctx.audit('play2', { expectTitle: false, expectP2: 205 }); ctx.rec.artPlay2 = await ctx.shot('04-coop-restart-play2')
      ctx.frame(6, 9, 0, SLOTS_COOP); ctx.step(45); await ctx.audit('run2', { expectTitle: false, expectP2: 205 })
      ctx.frame(7, 10, 0, SLOTS_COOP); ctx.step(25)
      ctx.frame(1, 11, 20, SLOTS_COOP); ctx.step(75)
      ctx.frame(0, 12, 0, SLOTS_COOP); ctx.step(30)
      await ctx.audit('title', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'title', 8, 4)
      await ctx.flush()
      ctx.rec.art = await ctx.shot('04-coop-restart-title')
      const logs = ctx.logs()
      if (!logs.some((l) => l.includes('p2 destroy n=205'))) fail('coop-restart', '日志缺 p2 destroy n=205')
      if (!logs.some((l) => l.includes('mp gate role='))) fail('coop-restart', '日志缺 mp gate（重开未走准备闸）')
    },
  },
  {
    name: 'pvp-restart',
    needsLegacy: true,
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId }); ctx.step(45)
      ctx.setVars('tetris_seat', 5); ctx.setVars('tetris_lobby_me', 5)
      ctx.frame(1, 1, 20, SLOTS_PVP, 0, 1); ctx.step(30)
      ctx.frame(5, 5, 58, SLOTS_PVP, 0, 1); ctx.step(45); await ctx.audit('gate', { expectTitle: false, expectP2: 205 })
      ctx.frame(6, 6, 0, SLOTS_PVP, 0, 1); ctx.step(50); await ctx.audit('run', { expectTitle: false, expectP2: 205 })
      ctx.frame(7, 7, 0, SLOTS_PVP, 0, 1); ctx.step(25); await ctx.audit('settle', { expectTitle: false, expectP2: 205 })
      ctx.frame(5, 8, 58, SLOTS_PVP, 0, 1); ctx.step(45); await ctx.audit('play2', { expectTitle: false, expectP2: 205 }); ctx.rec.artPlay2 = await ctx.shot('05-pvp-restart-play2')
      ctx.frame(6, 9, 0, SLOTS_PVP, 0, 1); ctx.step(45); await ctx.audit('run2', { expectTitle: false, expectP2: 205 })
      ctx.frame(7, 10, 0, SLOTS_PVP, 0, 1); ctx.step(25)
      ctx.frame(1, 11, 20, SLOTS_PVP, 0, 1); ctx.step(75)
      ctx.frame(0, 12, 0, SLOTS_PVP, 0, 1); ctx.step(30)
      await ctx.audit('title', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'title', 8, 4)
      await ctx.flush()
      ctx.rec.art = await ctx.shot('05-pvp-restart-title')
      const logs = ctx.logs()
      if (!logs.some((l) => l.includes('p2 destroy n=205'))) fail('pvp-restart', '日志缺 p2 destroy n=205')
    },
  },
  {
    name: 'play-timeout',
    needsLegacy: true,
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId }); ctx.step(45)
      ctx.setVars('tetris_seat', 5); ctx.setVars('tetris_lobby_me', 5)
      ctx.frame(1, 1, 20, SLOTS_COOP); ctx.step(30)
      ctx.frame(5, 5, 2, SLOTS_COOP); ctx.step(50); await ctx.audit('gate-left2', { expectTitle: false, expectP2: 205 })
      ctx.frame(1, 6, 20, SLOTS_COOP); ctx.step(85)
      ctx.frame(0, 7, 0, SLOTS_COOP); ctx.step(30)
      await ctx.audit('title', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'title', 8, 4)
      await ctx.flush()
      ctx.rec.art = await ctx.shot('06-timeout-title')
      const logs = ctx.logs()
      if (!logs.some((l) => l.includes('mp practice timeout'))) fail('play-timeout', '日志缺 mp practice timeout（超时链路未走通）')
    },
  },
  {
    name: 'minimize-switch',
    needsLegacy: true,
    run: async (ctx) => {
      ctx.app.playStart({ canvasId: ctx.rec.canvasId }); ctx.step(45)
      ctx.setVars('tetris_seat', 5); ctx.setVars('tetris_lobby_me', 5)
      ctx.frame(1, 1, 20, SLOTS_COOP); ctx.step(35)
      await ctx.audit('lobby-open', { expectTitle: true })
      for (let k = 1; k <= 3; k++) {
        ctx.click('dockHit1'); ctx.step(12); await ctx.audit('min' + k, { expectTitle: true })
        ctx.click('dockHit2'); ctx.step(12); await ctx.audit('restore' + k, { expectTitle: true })
        ctx.step(6); await ctx.audit('lobby-stable' + k, { expectTitle: true })
      }
      ctx.frame(0, 3, 0, SLOTS_COOP); ctx.step(30)
      await ctx.audit('title', { expectTitle: true, pixel: true })
      await auditTitleFrames(ctx, 'title', 8, 4)
      await ctx.flush()
      ctx.rec.art = await ctx.shot('07-switch-title')
    },
  },
]

// ===== 5. 执行 + 汇总 =====+
const skipped = []
const metrics = { tag: TAG, mainOverride: MAIN_OVERRIDE || null, mainKind: hasSession ? 'session' : 'legacy', legacyMp, skipped, workspaces: { isolated: runRoot, sim: simDir }, build: { maxLocals: buildInfo.maxLocals, files: buildInfo.files }, canvases: CANVASES, scenarios: [], failures: [] }
const t0 = Date.now()
for (const canvasId of CANVASES) {
  for (const def of SCENARIOS) {
    if (def.needsLegacy && !legacyMp) {
      skipped.push(canvasId + '/' + def.name + '（旧 tetris_lobby_state 接线；当前 main 由 scr_session 接管房间）')
      continue
    }
    if (def.needsPc && /^mobile/.test(canvasId)) {
      skipped.push(canvasId + '/' + def.name + '（移动端按设计不提供本地同屏双人：菜单第 3/4 卡只弹引导浮层）')
      continue
    }
    const app = studioMod.createStudio(save, { workspacePath: runRoot })
    const ctx = makeCtx(app, canvasId, def.name)
    try { await def.run(ctx) } catch (e) { fail(canvasId + '/' + def.name, '异常: ' + (e && (e.stack || e.message) || e)) }
    await ctx.flush()
    try { app.playStop() } catch { /* ignore */ }
    metrics.scenarios.push(ctx.rec)
    const p2Tag = 'titleP2=' + ctx.rec.p2TitleMax + ' p2Max=' + ctx.rec.p2Max + ' frames=' + ctx.rec.frames + ' titleFrames=' + ctx.rec.titleFrames
    ok(canvasId + '/' + def.name, p2Tag + (ctx.rec.geo ? ' geo=' + JSON.stringify(ctx.rec.geo) : ''))
  }
}
metrics.elapsedMs = Date.now() - t0
metrics.failures = failures
metrics.summary = {
  scenarios: metrics.scenarios.length,
  framesAudited: metrics.scenarios.reduce((a, r) => a + r.frames, 0),
  titleFramesAudited: metrics.scenarios.reduce((a, r) => a + r.titleFrames, 0),
  pixelAudits: metrics.scenarios.reduce((a, r) => a + r.pixel.length, 0),
  titleP2Max: Math.max(0, ...metrics.scenarios.map((r) => r.p2TitleMax)),
  p2Max: Math.max(0, ...metrics.scenarios.map((r) => r.p2Max)),
  skipped: skipped.length,
  failures: failures.length,
}
writeFileSync(join(OUT, 'metrics.json'), JSON.stringify(metrics, null, 2))
const lines = []
lines.push('home-v14 tag=' + TAG + ' main=' + (MAIN_OVERRIDE || 'workspace') + ' elapsed=' + (metrics.elapsedMs / 1000).toFixed(1) + 's')
lines.push('frames=' + metrics.summary.framesAudited + ' titleFrames=' + metrics.summary.titleFramesAudited + ' pixelAudits=' + metrics.summary.pixelAudits)
lines.push('titleP2Max=' + metrics.summary.titleP2Max + ' p2Max=' + metrics.summary.p2Max + ' failures=' + metrics.summary.failures + ' skipped=' + skipped.length)
for (const s of skipped) lines.push('  skip ' + s)
for (const r of metrics.scenarios) {
  lines.push('  ' + r.canvasId + '/' + r.scenario + ' frames=' + r.frames + ' title=' + r.titleFrames + ' titleP2Max=' + r.p2TitleMax + ' p2Max=' + r.p2Max + ' nodes=' + r.nodesTitleMin + '..' + r.nodesTitleMax + ' geo=' + JSON.stringify(r.geo) + ' art=' + (r.art || ''))
}
if (failures.length) { lines.push('FAILURES:'); for (const f of failures) lines.push('  - ' + f) }
lines.push(failures.length ? 'RESULT FAIL' : 'RESULT PASS')
writeFileSync(join(OUT, 'summary.txt'), lines.join('\n') + '\n')
console.log('\n' + lines.join('\n'))
process.exit(failures.length ? 1 : 0)
