#!/usr/bin/env node
// 2–8 人 × 合作/对抗 的版面矩阵出图（复用 shot.mjs 的 studio 装配套路）
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const SIM_ROOT = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const simUrl = (p) => pathToFileURL(`${SIM_ROOT.replace(/\\/g, '/')}/${p}`).href
const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))

const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..', '..', '..')
const sceneTpl = readFileSync(join(here, 'mp_layout.lua'), 'utf8')
const assets = sharedImageAssets()
const outDir = join(root, 'docs/shots/t1-mp')
mkdirSync(outDir, { recursive: true })

const MATRIX = [
  ['coop-2', 'pc-16-9', 'c2-coop-2p'],
  ['coop-3', 'pc-16-9', 'c3-coop-3p'],
  ['coop-4', 'pc-16-9', 'c4-coop-4p'],
  ['coop-6', 'pc-16-9', 'c6-coop-6p'],
  ['coop-8', 'pc-16-9', 'c8-coop-8p'],
  ['pvp-2', 'pc-16-9', 'p2-pvp-1v1'],
  ['pvp-4', 'pc-16-9', 'p4-pvp-2v2'],
  ['pvp-8', 'pc-16-9', 'p8-pvp-4v4'],
  ['coop-4-mobile', 'mobile-16-9', 'm4-coop-4p'],
  ['coop-8-mobile', 'mobile-2400-1080', 'm8-coop-8p'],
]

function buildStudio(spec) {
  const s = createStudio()
  const rev = () => s.get().version
  const patch = (op) => s.patch({ ...op, expectedRevision: rev() })
  for (const kid of (s.get().root.children || [])) {
    if (kid.id === 'n1') continue
    try { patch({ op: 'remove', id: kid.id }) } catch { /* 默认演示节点删不掉就留着，被全屏底盖住 */ }
  }
  patch({ op: 'newAsset', assetType: 'client-control-template' })
  patch({ op: 'addTemplate', kind: 'image', name: 'cell' })
  patch({ op: 'addTemplate', kind: 'textbox', name: 'stext' })
  patch({ op: 'remove', id: 'n1' })
  patch({ op: 'selectAsset', assetType: 'client-control-template' })
  const kids = (s.get().root && s.get().root.children) || []
  const byName = kids.reduce((a, k) => (a[k.name] = k.guid, a), {})
  if (!byName.cell || !byName.stext) throw new Error('模板缺失：' + JSON.stringify(kids.map((k) => k.name)))
  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  const src = sceneTpl
    .replaceAll('__SCEN__', spec)
    .replaceAll('__GUID_CELL__', String(byName.cell))
    .replaceAll('__GUID_STEXT__', String(byName.stext))
  const residue = src.match(/__GUID_[A-Z_]+__|__SCEN__/)
  if (residue) throw new Error('未替换占位符：' + residue[0])
  patch({ op: 'addScript', path: 'mp_layout.lua', name: 'mp_layout', source: src,
          controlId: 'n1', controlAsset: 'server-control-template' })
  const saveObj = JSON.parse(Buffer.from(s.exportData('save').data, 'base64').toString('utf8'))
  return createStudio(saveObj, { workspacePath: root })
}

const only = process.argv[2]
for (const [spec, canvasId, name] of MATRIX) {
  if (only && !spec.startsWith(only)) continue
  const s = buildStudio(spec)
  s.playStart({ canvasId })
  for (let i = 0; i < 6; i++) s.playStep(1 / 30, { observe: false })
  const snap = s.playGet({ view: true })
  const paint = flattenScenePaint(snap.scene)
  const img = renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
  writeFileSync(join(outDir, name + '.png'), Buffer.from(img.data, 'base64'))
  const nodes = (snap.scene.nodes || []).length
  const fitsBad = (snap.scene.nodes || []).filter((n) => n.kind === 'textbox' && n.text && n.textLayout?.fits === false)
  const logs = (snap.logs || []).filter((l) => /MP_LAYOUT_ERR/.test(l.text || ''))
  console.log(`${name}.png ${img.width}x${img.height} nodes=${nodes} bytes=${(Buffer.from(img.data,'base64').length/1024).toFixed(0)}KB`
    + (fitsBad.length ? `\n  ✗ fits=false ×${fitsBad.length}` : '')
    + (logs.length ? `\n  ✗ ${logs[0].text}` : ''))
  s.playStop?.()
}
