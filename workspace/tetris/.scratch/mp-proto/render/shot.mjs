#!/usr/bin/env node
// T1 本地渲染原型出图：用**真实模拟器渲染器**（renderPaintPng）画独立场景，不碰 lua/main.lua。
// 用法：QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot.mjs
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const SIM_ROOT = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const simUrl = (p) => pathToFileURL(`${SIM_ROOT.replace(/\\/g, '/')}/${p}`).href
const { createStudio } = await import(simUrl('studio/index.js'))
const { flattenScenePaint, renderPaintPng } = await import(simUrl('studio/host-png.js'))
const { sharedImageAssets } = await import(simUrl('studio/host/image-assets.js'))

const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..', '..', '..')          // workspace/tetris
const duo = readFileSync(join(root, '.scratch/mp-proto/duo.lua'), 'utf8')
const sceneTpl = readFileSync(join(here, 'mp_scene.lua'), 'utf8')

function buildStudio(scen) {
  const s = createStudio()
  const rev = () => s.get().version
  const patch = (op) => s.patch({ ...op, expectedRevision: rev() })
  // 清掉工程自带的演示 UI（容器节点/网格视窗/预设按钮…），只留 n1 当脚本宿主，免得挡住出图
  for (const kid of (s.get().root.children || [])) {
    if (kid.id === 'n1') continue
    try { patch({ op: 'remove', id: kid.id }) } catch (e) { console.log('keep', kid.id, e.message) }
  }
  patch({ op: 'newAsset', assetType: 'client-control-template' })
  patch({ op: 'addTemplate', kind: 'image', name: 'cell' })
  patch({ op: 'addTemplate', kind: 'textbox', name: 'stext' })
  patch({ op: 'remove', id: 'n1' })                 // 客户端模板里不留默认面板
  patch({ op: 'selectAsset', assetType: 'client-control-template' })
  const kids = (s.get().root && s.get().root.children) || []
  const byName = kids.reduce((a, k) => (a[k.name] = k.guid, a), {})
  const cellGuid = byName.cell, textGuid = byName.stext
  if (!cellGuid || !textGuid) throw new Error('模板缺失：' + JSON.stringify(kids.map((k) => k.name)))
  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  const merged = [
    'MP_DUO = (function()',
    duo.replace(/\r\n/g, '\n'),
    'end)()',
    sceneTpl
      .replaceAll('__SCEN__', scen)
      .replaceAll('__GUID_CELL__', String(cellGuid))
      .replaceAll('__GUID_STEXT__', String(textGuid))
      .replaceAll('__DUO__', 'MP_DUO'),
  ].join('\n')
  const residue = merged.match(/__GUID_[A-Z_]+__|__SCEN__|__DUO__/)
  if (residue) throw new Error('未替换占位符：' + residue[0])
  patch({ op: 'addScript', path: 'mp_scene.lua', name: 'mp_scene', source: merged,
          controlId: 'n1', controlAsset: 'server-control-template' })
  // 与 build.mjs 同路：先导出 save，再 createStudio(save) 重开——直接 playStart 拿不到补丁后的工程
  const saveObj = JSON.parse(Buffer.from(s.exportData('save').data, 'base64').toString('utf8'))
  return createStudio(saveObj, { workspacePath: root })
}

const scenNames = { col: 'col-collide', stand: 'stand-leg', clear: 'clear-rows', skill: 'skill-clear2', 'w-i': 'width-i', 'w-o': 'width-o', 'w-t': 'width-tl' }
const want = process.argv[2] || 'all'
const outDir = join(root, 'docs/shots/t1-mp')
mkdirSync(outDir, { recursive: true })
const assets = sharedImageAssets()
let bad = 0

for (const scen of Object.keys(scenNames)) {
  if (want !== 'all' && want !== scen) continue
  const s = buildStudio(scen)
  s.playStart({ canvasId: 'pc-16-9' })
  for (let i = 0; i < 6; i++) s.playStep(1 / 30, { observe: false })
  const snap = s.playGet({ view: true })
  if (process.env.MP_DEBUG) {
    console.log('studio keys:', Object.keys(s).join(','))
    console.log('snap keys:', Object.keys(snap).join(','))
    console.log('nodes:', (snap.scene.nodes || []).map(n => n.name + ':' + n.kind).join(' '))
    console.log('canvasPresets:', JSON.stringify(snap.canvasPresets))
    console.log('mountError:', JSON.stringify(snap.mountError))
    console.log('running:', snap.running, 'canvasId:', snap.canvasId, 'canvas:', snap.canvasWidth + 'x' + snap.canvasHeight)
    console.log('logs:', JSON.stringify((snap.logs || []).slice(-15)))
    console.log('serverLogs:', JSON.stringify((snap.serverLogs || []).slice(-10)))
  }
  const paint = flattenScenePaint(snap.scene)
  const img = renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
  const name = `${scenNames[scen]}.png`
  writeFileSync(join(outDir, name), Buffer.from(img.data, 'base64'))
  const nodes = (snap.scene.nodes || []).length
  // 文字拟合审计：fits=false ⇒ 引擎整条不画（skill 的硬判据）
  const fitsBad = (snap.scene.nodes || []).filter((n) => n.kind === 'textbox' && n.text &&
    (n.textLayout?.fits === false)).map((n) => n.name + '「' + n.text + '」')
  const clipBad = (snap.scene.nodes || []).filter((n) => n.kind === 'textbox' && n.text &&
    n.textLayout?.textWidth != null && n.sourceWidth != null &&
    n.textLayout.textWidth > n.sourceWidth - 4).map((n) => n.name + '「' + n.text + '」')
  if (fitsBad.length || clipBad.length) bad++
  console.log(`${name}  ${img.width}x${img.height}  nodes=${nodes}  bytes=${(Buffer.from(img.data, 'base64').length / 1024).toFixed(1)}KB` +
    (fitsBad.length ? '\n  ✗ fits=false: ' + fitsBad.join(' | ') : '') +
    (clipBad.length ? '\n  ✗ 文字超框: ' + clipBad.join(' | ') : ''))
  s.playStop?.()
}
console.log(bad ? `\nFAIL ${bad} 张有文字问题` : '\nOK 全部出图，无文字裁剪')
