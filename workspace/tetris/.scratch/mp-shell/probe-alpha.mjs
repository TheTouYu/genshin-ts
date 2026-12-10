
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
const assets = sharedImageAssets()

const SCENE = String.raw`-- probe-alpha 场景：测 text/cell 的 ARGB alpha + 重叠 hit 命中
local G_IMAGE, G_TEXT, G_HIT = __GUID_CELL__, __GUID_STEXT__, __GUID_HIT__
local W, H = 1600, 900
local R
local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local function mk(guid)
  local ctl = game.InstantiateClientUIControl(guid, R)
  return ctl
end
local function place(ctl, x, y, w, h, color)
  if not ctl then return nil end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(x, y) end)
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  return ctl
end
local function text(x, y, w, h, s, font, color)
  local ctl = mk(G_TEXT)
  if not ctl then return nil end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(x, y) end)
  pcall(function() ctl.text = s end)
  pcall(function() ctl.fontSize = font end)
  pcall(function() ctl.fontColor = color end)
  pcall(function() ctl.bgColor = C(0, 0, 0, 0) end)
  pcall(function() ctl.enableOutline = false end)
  pcall(function() ctl.horizontalAlignment = 'Middle' end)
  pcall(function() ctl.verticalAlignment = 'Middle' end)
  return ctl
end
local function listen(ctl, name, label)
  local EV = (type(Enum) == 'table' and Enum.CursorEventType) or nil
  local fn = function() print('HITEV ' .. label .. ' ' .. name) end
  local ok = false
  if EV and EV[name] ~= nil then ok = pcall(function() ctl:AddCursorEventListener(EV[name], fn) end) end
  if not ok then ok = pcall(function() ctl:AddCursorEventListener(name, fn) end) end
  if not ok then print('HITLISTEN FAIL ' .. label .. ' ' .. name) end
end
local function hit(x, y, w, h, label)
  local ctl = mk(G_HIT)
  if not ctl then print('HITMAKE FAIL ' .. label) return end
  pcall(function() ctl.name = label end)
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(x, y) end)
  for _, ev in ipairs({ 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }) do
    listen(ctl, ev, label)
  end
end

function OnStart()
  R = script and script.object or nil
  if not R then error('probe-alpha: script.object is nil') end
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('PROBE_ERR :: ' .. tostring(errB)) end
end
function OnUpdate(dt) end
function OnDestroy() end

function build()
  -- 白底（不透明）
  place(mk(G_IMAGE), 0, 0, W, H, C(255, 255, 255, 255))
  -- P1：50% 蓝 → 期望 (127,127,255)
  place(mk(G_IMAGE), -500, 250, 400, 220, C(128, 0, 0, 255))
  -- P2：alpha=0 的红 → 期望完全不可见（白）；alpha 被忽略则整块红
  place(mk(G_IMAGE), -500, -50, 400, 220, C(0, 255, 0, 0))
  -- P3：50% 绿的圆 → 期望 (127,255,127)
  local circ = mk(G_IMAGE)
  place(circ, -500, -330, 240, 240, C(128, 0, 255, 0))
  if circ then pcall(function() circ.imageSource = 'circle' end) end
  -- 文字：50% 红，大字号实心块字符
  text(450, 200, 1000, 300, '████', 160, C(128, 255, 0, 0))
  -- 重叠 hit：A 先建（下），B 后建（上）；重叠区 local x∈[-700,-400]（避开模板自带的演示控件）
  hit(-600, 300, 400, 300, 'A')
  hit(-500, 300, 400, 300, 'B')
  print('PROBE built W=' .. W .. ' H=' .. H)
end
`

function buildStudio(source) {
  const s = createStudio()
  const rev = () => s.get().version
  const patch = (op) => s.patch({ ...op, expectedRevision: rev() })
  for (const kid of (s.get().root.children || [])) {
    if (kid.id === 'n1') continue
    try { patch({ op: 'remove', id: kid.id }) } catch {}
  }
  patch({ op: 'newAsset', assetType: 'client-control-template' })
  patch({ op: 'addTemplate', kind: 'image', name: 'cell' })
  patch({ op: 'addTemplate', kind: 'textbox', name: 'stext' })
  patch({ op: 'addTemplate', kind: 'cursor', name: 'hit' })
  patch({ op: 'remove', id: 'n1' })
  patch({ op: 'selectAsset', assetType: 'client-control-template' })
  const kids = (s.get().root && s.get().root.children) || []
  const byName = kids.reduce((a, k) => (a[k.name] = k.guid, a), {})
  if (!byName.cell || !byName.stext || !byName.hit) throw new Error('模板缺失：' + JSON.stringify(kids.map((k) => k.name)))
  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  const src = source
    .replaceAll('__GUID_CELL__', String(byName.cell))
    .replaceAll('__GUID_STEXT__', String(byName.stext))
    .replaceAll('__GUID_HIT__', String(byName.hit))
  patch({ op: 'addScript', path: 'probe-alpha.lua', name: 'probe-alpha', source: src,
    controlId: 'n1', controlAsset: 'server-control-template' })
  const saveObj = JSON.parse(Buffer.from(s.exportData('save').data, 'base64').toString('utf8'))
  return createStudio(saveObj, { workspacePath: root })
}

const s = buildStudio(SCENE)
s.playStart({ canvasId: process.env.PROBE_CANVAS || 'pc-16-9' })
const step = (n = 1) => { for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false }) }
step(6)
const snap = s.playGet({ view: true })
const paint = flattenScenePaint(snap.scene)
const img = renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
const png = Buffer.from(img.data, 'base64')
const outDir = join(root, '.scratch/mp-shell')
mkdirSync(outDir, { recursive: true })
writeFileSync(join(outDir, 'probe-alpha.png'), png)
const canvas = createCanvas(img.width, img.height)
const ctx = canvas.getContext('2d')
const im = await loadImage(png)
ctx.drawImage(im, 0, 0)
const data = ctx.getImageData(0, 0, img.width, img.height).data
const px = (x, y) => { const i = ((Math.round(y) * img.width) + Math.round(x)) * 4; return [data[i], data[i + 1], data[i + 2], data[i + 3]] }
const CW = snap.canvasWidth, CH = snap.canvasHeight
const toScreen = (lx, ly) => [CW / 2 + lx, CH / 2 - ly]   // PNG 像素（y 向下）
const toPointer = (lx, ly) => [CW / 2 + lx, CH / 2 + ly]  // playPointer（左下原点、y 向上）
const toPixel = (x, y) => [x * img.width / CW, y * img.height / CH]
const sample = (label, lx, ly) => { const [x, y] = toScreen(lx, ly); const [qx, qy] = toPixel(x, y); const p = px(qx, qy); console.log('PIX ' + label + ' local=' + lx + ',' + ly + ' rgba=' + p.join(',')); return p }
console.log('CANVAS ' + img.width + 'x' + img.height)
const p1 = sample('P1-half-blue', -500, 250)
const p2 = sample('P2-zero-alpha-red', -500, -50)
const p3 = sample('P3-half-green-circle', -500, -330)
// 文字：扫描文字框内部找最饱和的红像素（绿通道最小）
let minG = 999, best = null
{
  const [x0, y0] = toScreen(450 - 500, 200 + 150)
  const [x1, y1] = toScreen(450 + 500, 200 - 150)
  const [qx0, qy0] = toPixel(x0, y0), [qx1, qy1] = toPixel(x1, y1)
  for (let y = Math.round(qy0); y <= Math.round(qy1); y++) {
    for (let x = Math.round(qx0); x <= Math.round(qx1); x++) {
      const p = px(x, y)
      if (p[0] > 200 && p[1] < minG) { minG = p[1]; best = [x, y, p] }
    }
  }
}
console.log('PIX text-most-saturated ' + (best ? 'xy=' + best[0] + ',' + best[1] + ' rgba=' + best[2].join(',') : 'none'))
{
  const [x0, y0] = toScreen(450 - 500, 200 + 150)
  const [x1, y1] = toScreen(450 + 500, 200 - 150)
  const [qx0, qy0] = toPixel(x0, y0), [qx1, qy1] = toPixel(x1, y1)
  const hist = new Map()
  for (let y = Math.round(qy0); y <= Math.round(qy1); y++) {
    for (let x = Math.round(qx0); x <= Math.round(qx1); x++) {
      const k = px(x, y).slice(0, 3).join(',')
      hist.set(k, (hist.get(k) || 0) + 1)
    }
  }
  const top = [...hist.entries()].sort((a, b) => b[1] - a[1]).slice(0, 8)
  console.log('TEXTHIST ' + JSON.stringify(top))
}
// 场景节点色值（看 alpha 是否被保留）
const colors = (snap.scene.nodes || []).filter((n) => n.kind === 'image' || n.kind === 'textbox').map((n) => ({
  name: n.name || n.kind, kind: n.kind, color: n.color, fontColor: n.fontColor,
}))
console.log('SCENE ' + JSON.stringify(colors))
const tree = (s.playGet({ inspect: true }).tree || [])
const flat = (ns, out = []) => { for (const n of ns || []) { out.push(n); flat(n.children, out) } return out }
const all = flat(tree)
console.log('TREE ' + JSON.stringify(all.map((n) => ({ name: n.name, kind: n.kind, box: n.box, ray: n.raycastTarget, vis: n.visible, act: n.active }))))
step(2)
const mark = () => (s.playGet({}).logs || []).map((r) => String(r.text ?? r))
console.log('--- hit probe: move into A-only ---')
const pt = (lx, ly) => { const [x, y] = toPointer(lx, ly); s.playPointer('move', x, y, { observe: false }); step(2) }
pt(-760, 300)   // 只在 A 内（严格）
pt(-550, 300)   // 重叠区（A/B 都在）
s.playPointer('down', ...toPointer(-550, 300), { observe: false }); step(1)
s.playPointer('up', ...toPointer(-550, 300), { observe: false }); step(3)
pt(-760, 300)   // 回 A 内，验 B 退出
pt(800, 450)    // 移出
const logs = mark().filter((l) => /^HITEV|^HITLISTEN|^HITMAKE|^PROBE/.test(l))
console.log('ALL LOGS ' + JSON.stringify(mark()))
console.log('HIT LOGS ' + JSON.stringify(logs))
console.log('HIT LOG COUNT ' + logs.length)
s.playStop?.()
