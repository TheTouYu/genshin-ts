#!/usr/bin/env node
// shot-lib.mjs —— 出图流水线（studio 装配 → playStart → 步进 → 快照 → PNG）
// 从 shot-final.mjs 抽出来的同一套流程，四个 shot-*.mjs 共用，避免四份 bootstrap 漂。
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { assemble, ROOT } from './assemble.mjs'

const here = dirname(fileURLToPath(import.meta.url))
const SIM_ROOT = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const simUrl = (p) => pathToFileURL(SIM_ROOT.replace(/[\\]/g, '/') + '/' + p).href

const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))
const assets = sharedImageAssets()

function buildStudio(scriptName, source) {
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
  const src = source
    .replaceAll('__GUID_CELL__', String(byName.cell))
    .replaceAll('__GUID_STEXT__', String(byName.stext))
    .replaceAll(/__GUID_[A-Z_]+__/g, String(byName.cell))
  const residue = src.match(/__GUID_[A-Z_]+__|__SCEN__/)
  if (residue) throw new Error('未替换占位符：' + residue[0])
  patch({ op: 'addScript', path: scriptName + '.lua', name: scriptName, source: src,
    controlId: 'n1', controlAsset: 'server-control-template' })
  const saveObj = JSON.parse(Buffer.from(s.exportData('save').data, 'base64').toString('utf8'))
  return createStudio(saveObj, { workspacePath: ROOT })
}

// matrix 项：[spec, canvasId, outName, steps?, extraCheck?]
export async function runShots({ scriptName, deps, sceneFile, matrix, outDir }) {
  const scene = readFileSync(join(here, sceneFile), 'utf8')
  const source = assemble({ deps, scene })
  const dir = join(ROOT, outDir)
  mkdirSync(dir, { recursive: true })
  const only = process.argv[2]
  const rows = []
  for (const [spec, canvasId, name, steps, probe] of matrix) {
    if (only && !name.includes(only) && !spec.startsWith(only)) continue
    const s = buildStudio(scriptName, source.replaceAll('__SCEN__', spec))
    s.playStart({ canvasId })
    const n = steps ?? 6
    for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false })
    const snap = s.playGet({ view: true })
    const paint = flattenScenePaint(snap.scene)
    const img = renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
    writeFileSync(join(dir, name + '.png'), Buffer.from(img.data, 'base64'))
    const nodes = (snap.scene.nodes || []).length
    const fitsBad = (snap.scene.nodes || []).filter((x) => x.kind === 'textbox' && x.text && x.textLayout?.fits === false)
    const errs = (snap.logs || []).filter((l) => /_ERR|FAILED/.test(l.text || ''))
    const extra = probe ? probe(snap) : ''
    rows.push({ name, nodes, fitsBad: fitsBad.length, bytes: Buffer.from(img.data, 'base64').length, extra })
    console.log(name + '.png ' + img.width + 'x' + img.height + ' nodes=' + nodes
      + ' ' + (Buffer.from(img.data, 'base64').length / 1024).toFixed(0) + 'KB'
      + (fitsBad.length ? '  ✗ fits=false ×' + fitsBad.length + ' [' + fitsBad.slice(0, 3).map((x) => x.name || x.text) + ']' : '')
      + (errs.length ? '  ✗ ' + errs[0].text : '')
      + (extra ? '  ' + extra : ''))
    s.playStop?.()
  }
  return rows
}
