#!/usr/bin/env node
// v691 第3项视觉 L2 出图与现场对照（自包含入口；不依赖 .scratch 里的隐藏模块）
// ---------------------------------------------------------------------------
// 用法：node qxqy/arena-visual.mjs [名字子串]
//   · 不带参数：16 张多人屏矩阵 + 2 张单人对局参照 + 3 张并排/裁切对照 → .scratch/v691-art/shots/
//   · 名字子串（如 fx-pc / coop2-actor / single / compare）：只重出匹配项
// 输入：lua/tetris/*.lua（真模块，由本脚本内联拼装）+ qxqy/arena-visual-scene.lua（场景）
//       + 模拟器 host-png（QXQY_SIMULATOR，默认 H:/@home/h/miliastra-beyond-simulator）
// 判据：VIS_AUDIT issues=0 / 文本 fitsBad=0（多人与单人参照）；对照图全部产出；任一项坏 → 退出码 1。
// 不写设备包 / 不改 tetris.save.json / 不动 docs/。
import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { createRequire } from 'node:module'

const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..')
const artDir = join(root, '.scratch', 'v691-art')
const shotsDir = join(artDir, 'shots')
const SIM_ROOT = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const simUrl = (p) => pathToFileURL(SIM_ROOT.replace(/[\\]/g, '/') + '/' + p).href
const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))
const assets = sharedImageAssets()

// ===== 自包含 Lua 拼装（不 import .scratch；只读仓库内 lua/tetris/*.lua + qxqy/arena-visual-scene.lua）=====
// 每个模块包成 IIFE：local NAME = (function() ... end)()；场景末尾读取这些 local。
const DEPS = [
  ['CFG', 'lua/tetris/config.lua'],
  ['LAY', 'lua/tetris/view_layers.lua'],
  ['KIT', 'lua/tetris/view_kit.lua'],
  ['PLT', 'lua/tetris/platform.lua'],
  ['RND', 'lua/tetris/render.lua'],
  ['BVIEW', 'lua/tetris/view_board.lua'],
  ['PREVIEW', 'lua/tetris/view_preview.lua'],
  ['SKV', 'lua/tetris/view_skill.lua'],
  ['FX', 'lua/tetris/view_fx.lua'],
  ['HUD', 'lua/tetris/view_hud.lua'],
  ['VARENA', 'lua/tetris/view_arena.lua'],
  ['VSOCIAL', 'lua/tetris/view_social.lua'],
  ['SSOCIAL', 'lua/tetris/scr_social.lua'],
]
function inlineDep(name, rel) {
  const p = join(root, rel)
  if (!existsSync(p)) throw new Error('依赖不存在: ' + rel)
  const src = readFileSync(p, 'utf8')
  if (!src.trim()) throw new Error('依赖为空: ' + rel)
  if (!/return\s+[A-Za-z_][A-Za-z0-9_]*\s*;?\s*$/.test(src)) throw new Error(rel + ' 未以 return <IDENT> 结尾')
  if (/\brequire\s*\(/.test(src)) throw new Error(rel + ' 含 require()（脚本宿主无模块系统）')
  return '-- ==================== inline ' + rel + ' ====================\n'
    + 'local ' + name + ' = (function()\n' + src + '\nend)()\n'
}
function assembleScene(scene) {
  const parts = ['-- 由 qxqy/arena-visual.mjs 从 lua/tetris/*.lua + qxqy/arena-visual-scene.lua 拼装\n']
  for (const [name, rel] of DEPS) parts.push(inlineDep(name, rel))
  parts.push('-- ==================== scene body ====================\n', scene)
  return parts.join('\n')
}
const sceneTpl = readFileSync(join(here, 'arena-visual-scene.lua'), 'utf8')
const source = assembleScene(sceneTpl)

function buildStudio(spec) {
  const s = createStudio()
  const rev = () => s.get().version
  const patch = (op) => s.patch({ ...op, expectedRevision: rev() })
  for (const kid of (s.get().root.children || [])) { if (kid.id === 'n1') continue; try { patch({ op: 'remove', id: kid.id }) } catch {} }
  patch({ op: 'newAsset', assetType: 'client-control-template' })
  patch({ op: 'addTemplate', kind: 'image', name: 'cell' })
  patch({ op: 'addTemplate', kind: 'textbox', name: 'stext' })
  patch({ op: 'remove', id: 'n1' })
  patch({ op: 'selectAsset', assetType: 'client-control-template' })
  const kids = (s.get().root && s.get().root.children) || []
  const byName = kids.reduce((a, k) => (a[k.name] = k.guid, a), {})
  if (!byName.cell || !byName.stext) throw new Error('模板缺失：' + JSON.stringify(kids.map((k) => k.name)))
  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  const src = source.replaceAll('__SCEN__', spec).replaceAll('__GUID_CELL__', String(byName.cell))
    .replaceAll('__GUID_STEXT__', String(byName.stext)).replaceAll(/__GUID_[A-Z_]+__/g, String(byName.cell))
  const residue = src.match(/__GUID_[A-Z_]+__|__SCEN__/)
  if (residue) throw new Error('未替换占位符：' + residue[0])
  patch({ op: 'addScript', path: 'arena_visual_scene.lua', name: 'arena_visual_scene', source: src,
    controlId: 'n1', controlAsset: 'server-control-template' })
  const saveObj = JSON.parse(Buffer.from(s.exportData('save').data, 'base64').toString('utf8'))
  return createStudio(saveObj, { workspacePath: root })
}

mkdirSync(shotsDir, { recursive: true })
const only = process.argv[2] || ''

// [spec, canvasId, outName, forceW?, forceH?]
// 3080×900：模拟器无此画布预设 → 脚本按 W=3080/H=900 计算布局，出图时把 paint 平移 (W-1600)/2 后按 3080×900 落图；
//           L0（tests-lua/arena_visual_test.lua ⑧）另按真实 W=3080 断言 layout/lint/热区坐标。
const MATRIX = [
  ['coop2_actor_pc', 'pc-16-9', 'coop2-actor-pc'],
  ['coop2_rotator_pc', 'pc-16-9', 'coop2-rotator-pc'],
  ['pvp1v1_pc', 'pc-16-9', 'pvp1v1-pc'],
  ['coop2_empty_pc', 'pc-16-9', 'coop2-empty-pc'],
  ['coop8_rotator_pc', 'pc-16-9', 'coop8-rotator-pc'],
  ['coop8_actor_pc', 'pc-16-9', 'coop8-actor-pc'],
  ['coop8_spec_pc', 'pc-16-9', 'coop8-spec-pc'],
  ['pvp4v4_pc', 'pc-16-9', 'pvp4v4-pc'],
  ['pvp3v3_single_mb', 'mobile-16-9', 'pvp3v3-single-mb'],
  ['pvp3v3_spec_mb', 'mobile-16-9', 'pvp3v3-spec-mb'],
  ['real3v3_mb', 'mobile-16-9', 'real3v3-mb'],
  ['coop2_actor_pc', 'mobile-16-9', 'coop2-actor-mb'],
  ['coop8_rotator_pc', 'pc-21-9', 'coop8-rotator-21x9'],
  ['pvp4v4_pc', 'mobile-2400-1080', 'pvp4v4-2400x1080'],
  ['pvp4v4_3080', 'pc-16-9', 'pvp4v4-3080x900', 3080, 900],
  ['fx_pc', 'pc-16-9', 'fx-pc'],
]

function shiftPaint(paint, dx, dy) {
  for (const it of paint) {
    if (it.matrix) { it.matrix.tx += dx; it.matrix.ty += dy }
    if (typeof it.left === 'number') it.left += dx
    if (typeof it.bottom === 'number') it.bottom += dy
    if (typeof it.renderLeft === 'number') it.renderLeft += dx
    if (typeof it.renderBottom === 'number') it.renderBottom += dy
    if (it.renderMatrix) { it.renderMatrix.tx += dx; it.renderMatrix.ty += dy }
    if (Array.isArray(it.clipPolygons)) {
      it.clipPolygons = it.clipPolygons.map((poly) => poly.map((pt) => ({ x: pt.x + dx, y: pt.y + dy })))
    }
  }
}

// ===== 1) 多人屏矩阵 =====
const rows = []
let bad = 0
if (!only || !['single', 'compare'].includes(only)) {
  for (const [spec, canvasId, name, forceW, forceH] of MATRIX) {
    if (only && !name.includes(only)) continue
    const s = buildStudio(spec)
    s.playStart({ canvasId })
    for (let i = 0; i < 6; i++) s.playStep(1 / 30, { observe: false })
    const snap = s.playGet({ view: true })
    const paint = flattenScenePaint(snap.scene)
    let outW = snap.canvasWidth
    let outH = snap.canvasHeight
    if (forceW && forceH) {
      shiftPaint(paint, (forceW - outW) / 2, (forceH - outH) / 2)
      outW = forceW
      outH = forceH
    }
    const img = renderPaintPng(paint, outW, outH, assets)
    writeFileSync(join(shotsDir, name + '.png'), Buffer.from(img.data, 'base64'))
    const logs = (snap.logs || []).map((l) => l.text || '')
    const audit = logs.filter((t) => t.includes('VIS_AUDIT')).pop() || 'VIS_AUDIT-MISSING'
    const fitsBad = (snap.scene.nodes || []).filter((x) => x.kind === 'textbox' && x.text
      && (x.textLayout?.fits === false || (x.textLayout?.textWidth != null && x.sourceWidth != null
        && x.textLayout.textWidth > x.sourceWidth - 4)))
    const issuesMatch = audit.match(/issues=(\d+)/)
    const issues = issuesMatch ? Number(issuesMatch[1]) : -1
    const ok = issues === 0 && fitsBad.length === 0 && !audit.includes('BUILD_ERR') && !audit.includes('MISSING')
    if (!ok) bad++
    const row = { name, spec, canvasId, outW: img.width, outH: img.height, nodes: (snap.scene.nodes || []).length,
      fitsBad: fitsBad.length, issues, audit: audit.replace(/^.*VIS_AUDIT :: /, ''), ok }
    rows.push(row)
    console.log(`${ok ? 'ok ' : 'BAD'} ${name}.png ${img.width}x${img.height} sceneNodes=${row.nodes} fitsBad=${fitsBad.length} | ${row.audit}`)
    if (fitsBad.length) {
      for (const x of fitsBad.slice(0, 6)) console.log(`    fitsBad: ${x.name || x.text} size=${x.fontSize} 框=${x.sourceWidth}x${x.sourceHeight} text="${String(x.text).slice(0, 30)}"`)
    }
    if (!ok && !fitsBad.length) console.log('    audit:', audit)
    s.playStop?.()
  }
}

// ===== 2) 单人对局屏现场参照（当前 main 单人路径；同一模拟器/同一 host-png）=====
const singleRows = []
if (!only || only.includes('single')) {
  process.env.QXQY_SIMULATOR = SIM_ROOT
  const { buildStudio: buildMain } = await import('./build.mjs')
  const data = buildMain().studio.exportData('save').data
  const save = JSON.parse(Buffer.from(data, 'base64').toString('utf8'))
  for (const [canvasId, name] of [['pc-16-9', 'single-game-pc'], ['mobile-16-9', 'single-game-mb']]) {
    const s = createStudio(save, { workspacePath: root })
    s.playStart({ canvasId })
    const step = (n) => { for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false }) }
    const key = (t) => s.playKey(t, { observe: false })
    const press = (base) => { key(base + 'Down'); step(1); key(base + 'Up') }
    const flat = nodes => nodes.flatMap(n => [n, ...flat(n.children || [])])
    const click = name => {
      const b = flat(s.playGet({inspect: true}).tree).find(n => n.name === name)?.box
      if (!b) throw new Error(`${canvasId}: missing ${name}`)
      for (const event of ['move', 'down', 'up']) {
        s.playPointer(event, b.left + b.width / 2, b.bottom + b.height / 2, {observe: false})
        step(1)
      }
      step(2)
    }
    // 新建存档必须完成首次教学。只认正式局的方块和 HUD，不能以练习盘代替。
    step(44); click('menuZone1'); step(18)
    if (canvasId.startsWith('mobile')) {
      for (const a of ['hard','left','right','rot','soft','hard','hold','skill1']) click('guideHitPad' + a)
    } else {
      for (const k of [41,38,39,36,37,41,14,12]) { press('KeyboardCraftspersonKey' + k); step(1) }
    }
    click('guideBtnPrimaryHit'); step(200)
    if (!s.playGet().logs.some(x => x.text === 'guide stage=1')) throw new Error('单人参照未进入正式局')
    press('KeyboardCraftspersonKey41'); step(20)
    press('KeyboardCraftspersonKey39'); step(6)
    press('KeyboardCraftspersonKey41'); step(30)
    const snap = s.playGet({ view: true })
    const logs = (snap.logs || []).map((l) => l.text || '')
    const started = logs.some((l) => l.startsWith('lock ') || l.startsWith('clear n='))
    if (!started) console.log(canvasId, logs.slice(-10))
    const img = renderPaintPng(flattenScenePaint(snap.scene), snap.canvasWidth, snap.canvasHeight, assets)
    writeFileSync(join(shotsDir, name + '.png'), Buffer.from(img.data, 'base64'))
    const fitsBad = (snap.scene.nodes || []).filter((x) => x.kind === 'textbox' && x.text && x.textLayout?.fits === false)
    const ok = started && fitsBad.length === 0
    if (!ok) bad++
    singleRows.push({ name, canvasId, outW: img.width, outH: img.height, nodes: (snap.scene.nodes || []).length, fitsBad: fitsBad.length, started, ok })
    console.log(`${ok ? 'ok ' : 'BAD'} ${name}.png ${img.width}x${img.height} sceneNodes=${(snap.scene.nodes || []).length} fitsBad=${fitsBad.length} started=${started}`)
    s.playStop?.()
  }
}

// ===== 3) 并排/裁切对照（@napi-rs/canvas 取自模拟器依赖，无需额外安装）=====
const compareRows = []
if (!only || only.includes('compare')) {
  const need = ['single-game-pc.png', 'coop8-rotator-pc.png', 'pvp4v4-pc.png']
  if (need.every((f) => existsSync(join(shotsDir, f)))) {
    const simRequire = createRequire(join(SIM_ROOT, 'studio', 'host-png.js'))
    const { createCanvas, loadImage } = simRequire('@napi-rs/canvas')
    const load = (n) => loadImage(readFileSync(join(shotsDir, n)))
    const single = await load('single-game-pc.png')
    const coop = await load('coop8-rotator-pc.png')
    const pvp = await load('pvp4v4-pc.png')
    const out = (cv, name) => { writeFileSync(join(shotsDir, name), cv.toBuffer('image/png')); compareRows.push({ name, w: cv.width, h: cv.height, ok: true }) }
    // (a) 整屏并排（0.5×）
    {
      const cv = createCanvas(1600, 480); const ctx = cv.getContext('2d')
      ctx.fillStyle = '#ffffff'; ctx.fillRect(0, 0, 1600, 480)
      ctx.drawImage(single, 0, 30, 800, 450); ctx.drawImage(coop, 800, 30, 800, 450)
      ctx.fillStyle = '#282828'; ctx.font = '14px "Microsoft YaHei", "Noto Sans CJK SC", sans-serif'
      ctx.fillText('单人休闲  /  正式局实操  ·  PC 1600 × 900  /  50%', 16, 19)
      ctx.fillText('八人合作  /  旋转手视角  ·  模拟场景  ·  PC 1600 × 900  /  50%', 816, 19)
      out(cv, 'compare-single-vs-coop8.png')
    }
    // (b) 棋盘 1x 裁切：单人 10x20 vs 多人 16x20
    {
      const sbW = 384, sbH = 764, mbW = 496, mbH = 616
      const cv = createCanvas(sbW + mbW + 60, Math.max(sbH, mbH) + 60); const ctx = cv.getContext('2d')
      ctx.fillStyle = '#fafafa'; ctx.fillRect(0, 0, cv.width, cv.height)
      ctx.drawImage(single, 608, 68, sbW, sbH, 20, 40, sbW, sbH)
      ctx.drawImage(coop, 376, 126, mbW, mbH, sbW + 40, 40, mbW, mbH)
      ctx.fillStyle = '#282828'; ctx.font = '14px "Microsoft YaHei", "Noto Sans CJK SC", sans-serif'
      ctx.fillText('单人休闲  ·  10 × 20  /  原尺寸', 20, 20)
      ctx.fillText('八人合作  ·  16 × 20  /  原尺寸', sbW + 40, 20)
      out(cv, 'compare-board-1x.png')
    }
    // (c) pvp 多人棋盘 1x（队色外框 + 逐格方块 + ghost）
    {
      const pbW = 372, pbH = 616
      const cv = createCanvas(pbW + 40, pbH + 60); const ctx = cv.getContext('2d')
      ctx.fillStyle = '#fafafa'; ctx.fillRect(0, 0, cv.width, cv.height)
      ctx.drawImage(pvp, 408, 126, pbW, pbH, 20, 40, pbW, pbH)
      ctx.fillStyle = '#282828'; ctx.font = '14px "Microsoft YaHei", "Noto Sans CJK SC", sans-serif'
      ctx.fillText('四对四  ·  12 × 20  /  原尺寸', 20, 20)
      out(cv, 'compare-pvp-board-1x.png')
    }
    for (const r of compareRows) console.log(`ok  ${r.name} ${r.w}x${r.h} (compare)`)
  } else {
    throw new Error('对照图缺输入：' + need.filter((f) => !existsSync(join(shotsDir, f))).join(', '))
  }
}

writeFileSync(join(shotsDir, 'audit.json'), JSON.stringify({
  at: new Date().toISOString(), bad, rows, single: singleRows, compare: compareRows,
}, null, 2))
console.log(`\narena-visual: arena ${rows.filter((r) => r.ok).length}/${rows.length} ok, single ${singleRows.filter((r) => r.ok).length}/${singleRows.length}, compare ${compareRows.length}, bad=${bad} → ${shotsDir}`)
process.exit(bad > 0 ? 1 : 0)
