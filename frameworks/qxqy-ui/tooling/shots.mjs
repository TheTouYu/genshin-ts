#!/usr/bin/env node
// frameworks/qxqy-ui/tooling/shots.mjs —— 模拟器出图 + 帧快照（frame.json）+ 文本 fits 审计
//
// 从参考实现 qxqy/shots.mjs（重建版）与 qxqy/shots-v5.mjs / frame-strip.mjs（原版）移植（2026-12-02）：
//   · 存档 / 输出目录 / 画布 / 屏幕计划 / 模拟器根全部参数化；
//   · 每屏落 <out>/<canvas>/<screen>.png + <screen>.frame.json + manifest.json（原版 v5 的审计口径）；
//   · 文本 fits 审计用引擎真值 textLayout.fits + 框高判据 h >= fontSize*1.45+4，有红即退出非零；
//   · 出图走真实 z 序（不无条件把 textbox 置顶：那样会把"胶囊压住标签"这种 bug 画成正确的）。
//
// 用法：
//   node frameworks/qxqy-ui/tooling/shots.mjs --project <游戏工程> [--out docs/shots/latest]
//        [--canvas pc-16-9] [--screen title] [--plan shots.plan.json]
// 屏幕计划默认 1 屏 title（step 40 帧）；真实项目用 --plan 声明（格式见 README）。
import { readFileSync, writeFileSync, mkdirSync, existsSync, readdirSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { isMain, resolvePaths, cliArg, cliFlag } from './paths.mjs'

const DEFAULT_PLAN = {
  screens: [{ name: 'title', canvas: null, steps: [{ op: 'step', n: 40 }] }],
}

function luaErrorRows(logs) {
  return logs.filter((t) => /attempt to|stack traceback|bad argument|\.lua:\d+:/.test(t))
}

/** 帧快照裁剪：只留审计/差分要用的字段（与原版 shots-v5 同口径）。 */
const nodeField = (n) => ({
  id: n.id, parent: n.parent, z: n.z, kind: n.kind, name: n.name,
  text: n.text ?? null, fontSize: n.fontSize ?? null,
  textLayout: n.textLayout ? {
    fits: n.textLayout.fits, textWidth: n.textLayout.textWidth,
    requiredHeight: n.textLayout.requiredHeight, lines: n.textLayout.lines,
  } : null,
  fontColor: n.fontColor ?? null, bgColor: n.bgColor ?? null,
  imageColor: n.imageColor ?? null, primitive: n.primitive ?? null,
  sourceWidth: n.sourceWidth ?? null, sourceHeight: n.sourceHeight ?? null,
  matrix: n.matrix ? { a: n.matrix.a, b: n.matrix.b, c: n.matrix.c, d: n.matrix.d, tx: n.matrix.tx, ty: n.matrix.ty } : null,
  pressed: n.pressed === true,
})

// 可点区真值：与 studio/play/session.js 的 acceptsPlayPointer 同规则
function collectZones(tree) {
  const zones = []
  const walk = (node) => {
    const kind = node.kind
    const accepts = kind === 'button' || kind === 'cursor' || kind === 'grid' || kind === 'textwindow' ||
      (node.raycastTarget === true && kind !== 'container')
    if (accepts && node.active !== false && node.visible !== false && node.box) {
      zones.push({ name: node.name, kind, box: node.box, interactable: node.interactable !== false, raycastTarget: node.raycastTarget === true })
    }
    for (const child of node.children || []) walk(child)
  }
  for (const root of tree || []) walk(root)
  return zones
}

function flattenTree(tree) {
  const out = []
  const walk = (node) => {
    out.push({
      name: node.name, kind: node.kind, box: node.box || null,
      text: node.text ?? null, fontSize: node.fontSize ?? null,
      fontColor: node.fontColor ?? null, bgColor: node.bgColor ?? null, imageColor: node.imageColor ?? null,
      raycastTarget: node.raycastTarget === true, interactable: node.interactable !== false,
      active: node.active !== false, visible: node.visible !== false, pressed: node.pressed === true,
      sizeDeltaX: node.sizeDeltaX ?? null, sizeDeltaY: node.sizeDeltaY ?? null,
    })
    for (const child of node.children || []) walk(child)
  }
  for (const root of tree || []) walk(root)
  return out
}

/** 文本 fits 审计：引擎判据（textLayout.fits=false）+ 保守框高判据（fontSize*1.45+4）。 */
export function auditTextFits(nodes) {
  const bad = []
  for (const n of nodes) {
    if (n.kind !== 'textbox' || !n.text) continue
    const tl = n.textLayout || {}
    const need = (n.fontSize || 0) * 1.45 + 4
    const fitsBad = tl.fits === false || (n.sourceHeight != null && n.sourceHeight < need)
    const clipBad = tl.textWidth != null && n.sourceWidth != null && tl.textWidth > n.sourceWidth - 4
    if (fitsBad || clipBad) {
      bad.push({
        name: n.name, text: n.text, fontSize: n.fontSize,
        size: [n.sourceWidth, n.sourceHeight], needHeight: Number(need.toFixed(1)),
        fits: tl.fits, textWidth: tl.textWidth, lines: tl.lines,
        why: fitsBad ? 'fits=false/框高不足' : 'textWidth 超框',
      })
    }
  }
  return bad
}

export async function runShot(opts) {
  const argv = opts.argv || []
  const P = resolvePaths({ project: opts.project, sim: opts.sim, repo: opts.repo })
  const projectRoot = P.projectRoot
  let savePath = opts.save || cliArg(argv, '--save')
  if (!savePath) {
    const hits = readdirSync(projectRoot).filter((f) => f.endsWith('.save.json'))
    if (hits.length === 1) savePath = join(projectRoot, hits[0])
    else throw new Error('[shots] 无法唯一确定存档（找到 ' + JSON.stringify(hits) + '）；用 --save 指定')
  }
  const save = JSON.parse(readFileSync(savePath, 'utf8'))
  // 显式 --out 按 cwd 解析（命令行直觉），缺省产物落工程 docs/shots/latest
  const outArg = opts.out || cliArg(argv, '--out')
  const outRoot = outArg ? resolve(process.cwd(), outArg) : resolve(projectRoot, 'docs', 'shots', 'latest')

  const planPath = opts.plan || cliArg(argv, '--plan')
  let plan = DEFAULT_PLAN
  if (planPath) {
    const abs = [resolve(process.cwd(), planPath), resolve(projectRoot, planPath)].find((p) => existsSync(p))
    if (!abs) throw new Error('[shots] 找不到计划文件 ' + planPath)
    plan = JSON.parse(readFileSync(abs, 'utf8'))
    if (!Array.isArray(plan.screens) || !plan.screens.length) throw new Error('[shots] 计划文件需要 { screens: [ ... ] }')
  }
  const onlyScreen = opts.screen || cliArg(argv, '--screen')
  const onlyCanvas = opts.canvas || cliArg(argv, '--canvas')
  const screens = plan.screens.filter((s) => !onlyScreen || s.name === onlyScreen)
  if (!screens.length) throw new Error('[shots] 计划里没有屏 ' + onlyScreen + '（可用: ' + plan.screens.map((s) => s.name).join(',') + '）')

  const sim = await import(P.simImport('studio/index.js'))
  const hostPng = await import(P.simImport('studio/host-png.js'))
  const imageAssets = await import(P.simImport('studio/host/image-assets.js'))
  const constants = await import(P.simImport('studio/constants.js'))
  const presets = constants.CANVAS_PRESETS || {}
  const canvasIds = Object.keys(presets)
  const assets = imageAssets.sharedImageAssets()

  const open = (canvasId) => {
    const s = sim.createStudio(save, { workspacePath: projectRoot })
    s.playStart({ canvasId })
    const step = (n = 1) => { for (let i = 0; i < n; i++) s.playStep(1 / 30, { observe: false }) }
    const key = (typeName) => s.playKey(typeName, { observe: false })
    const press = (base, hold = 1) => { key(base + 'Down'); if (hold > 0) step(hold); key(base + 'Up') }
    const get = (o = { view: true }) => s.playGet(o)
    const logs = () => ((s.playGet({ view: true }).logs) || []).map((row) => String(row.text ?? row))
    const stop = () => s.playStop()
    return { s, step, key, press, get, logs, stop }
  }

  const runSteps = (ctx, steps = []) => {
    for (const st of steps) {
      if (st.op === 'step') ctx.step(st.n || 1)
      else if (st.op === 'press') ctx.press(st.key, st.hold ?? 1)
      else if (st.op === 'key') ctx.key(st.key)
      else if (st.op === 'wait') ctx.step(st.n || 1)
      else throw new Error('[shots] 未知 step op ' + st.op)
    }
  }

  const run = await import('./buildtag.mjs').then((m) => m.buildTag(projectRoot)).catch(() => null)
  const manifest = { format: 'qxqy-shots', version: 1, generatedAt: new Date().toISOString(), out: outRoot, savePath, buildTag: run, screens: {}, failures: [] }
  let fitsBadTotal = 0
  let errorTotal = 0

  for (const screen of screens) {
    const canvasId = screen.canvas || onlyCanvas || (presets['pc-16-9'] ? 'pc-16-9' : canvasIds[0])
    if (!presets[canvasId]) throw new Error('[shots] 未知画布 ' + canvasId + '（可用: ' + canvasIds.join(',') + '）')
    const ctx = open(canvasId)
    try {
      runSteps(ctx, screen.steps || [])
      const snap = ctx.get({ view: true, inspect: true })
      const logs = ctx.logs()
      const paint = hostPng.flattenScenePaint(snap.scene)
      const img = hostPng.renderPaintPng(paint, snap.canvasWidth, snap.canvasHeight, assets)
      const buf = Buffer.from(img.data, 'base64')
      const dir = join(outRoot, canvasId)
      mkdirSync(dir, { recursive: true })
      const png = join(dir, screen.name + '.png')
      writeFileSync(png, buf)
      const nodes = (snap.scene?.nodes || []).map(nodeField)
      const frame = {
        screen: screen.name,
        note: screen.note || '',
        canvas: { id: canvasId, width: snap.canvasWidth, height: snap.canvasHeight, mobile: presets[canvasId]?.device === 'mobile' },
        time: snap.time, frame: snap.frame,
        nodes,
        zones: collectZones(snap.tree || []),
        controls: flattenTree(snap.tree || []),
        texts: nodes.filter((n) => n.text).map((n) => ({ name: n.name, text: n.text, fits: n.textLayout?.fits ?? null })),
        luaErrors: luaErrorRows(logs),
        logsTail: logs.slice(-40),
      }
      writeFileSync(join(dir, screen.name + '.frame.json'), JSON.stringify(frame, null, 1))
      const fitsBad = auditTextFits(nodes)
      fitsBadTotal += fitsBad.length
      errorTotal += frame.luaErrors.length
      const entry = {
        canvasId, screen: screen.name, png, pngBytes: buf.length,
        size: { width: img.width, height: img.height },
        nodes: nodes.length, zones: frame.zones.length, textboxes: nodes.filter((n) => n.kind === 'textbox').length,
        textFitsBad: fitsBad.length, luaErrors: frame.luaErrors.length, note: screen.note || '',
      }
      manifest.screens[screen.name] = entry
      if (fitsBad.length) manifest.failures.push({ canvasId, screen: screen.name, what: 'textFits', rows: fitsBad })
      if (frame.luaErrors.length) manifest.failures.push({ canvasId, screen: screen.name, what: 'luaErrors', rows: frame.luaErrors.slice(0, 5) })
      console.log('▶ ' + canvasId + '/' + screen.name + '  ' + img.width + 'x' + img.height + '  ' +
        (buf.length / 1024).toFixed(1) + 'KB  nodes=' + nodes.length + '  zones=' + frame.zones.length +
        '  fitsBad=' + fitsBad.length + '  luaErrors=' + frame.luaErrors.length + (screen.note ? '  ' + screen.note : ''))
      for (const b of fitsBad) console.log('  ✗ ' + b.name + ' size=' + b.fontSize + ' 框=' + JSON.stringify(b.size) +
        ' 需高=' + b.needHeight + ' fits=' + b.fits + ' 「' + b.text + '」')
    } finally {
      ctx.stop()
    }
  }

  writeFileSync(join(outRoot, 'manifest.json'), JSON.stringify(manifest, null, 1))
  console.log('\n== 出图 ' + screens.length + ' 屏 -> ' + outRoot + ' ==')
  console.log('   textFitsBad=' + fitsBadTotal + '  luaErrors=' + errorTotal +
    '  manifest=' + join(outRoot, 'manifest.json'))
  if (cliFlag(argv, '--json')) console.log(JSON.stringify(manifest))
  const allowBad = cliFlag(argv, '--allow-fits-bad')
  return (fitsBadTotal > 0 && !allowBad) || errorTotal > 0 ? 1 : 0
}

if (isMain(import.meta.url)) {
  const argv = process.argv.slice(2)
  runShot({ argv, project: cliArg(argv, '--project'), sim: cliArg(argv, '--sim'), repo: cliArg(argv, '--repo') })
    .then((code) => process.exit(code))
    .catch((err) => { console.error('[shots] 失败: ' + (err && err.stack ? err.stack : err)); process.exit(1) })
}
