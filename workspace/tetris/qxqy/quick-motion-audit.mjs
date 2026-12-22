// 单人触屏回放。只数脚本请求和相对位移，不能测出手机帧率、渲染批次或内存。
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
import {fileURLToPath, pathToFileURL} from 'node:url'
import {moduleFingerprint} from './buildtag.mjs'

const root = fileURLToPath(new URL('../', import.meta.url))
const sim = process.env.QXQY_SIMULATOR ||= 'H:/@home/h/miliastra-beyond-simulator'
const load = file => import(pathToFileURL(resolve(sim, file)).href)
const {LuaRuntime} = await load('client/lua-runtime/src/runtime.js')
const {Control} = await load('client/lua-runtime/src/scene.js')
const {createStudio} = await load('studio/index.js')
const {buildStudio} = await import('./build.mjs')
const save = JSON.parse(Buffer.from(buildStudio().studio.exportData('save').data, 'base64').toString())
const studio = createStudio(save, {workspacePath:root})
const {fp} = moduleFingerprint(root)
const restore = []
let runtime, recording
function watch(proto, method, record) {
  const original = proto[method]
  assert.equal(typeof original, 'function', method)
  proto[method] = function (...args) {
    const result = original.apply(this, args)
    record(this, result, args)
    return result
  }
  restore.push(() => { proto[method] = original })
}
const step = (n=1) => { for (let i=0; i<n; ++i) studio.playStep(1/30, {observe:false}) }
const flat = list => list.flatMap(n => [n, ...flat(n.children || [])])
function button(name) {
  const target = flat(studio.playGet({inspect:true}).tree).find(n => n.name === 'quick.' + name)
  assert(target?.box, name)
  const {left,bottom,width,height} = target.box
  return kind => studio.playPointer(kind, left + width/2, bottom + height/2, {observe:false})
}
const groups = ['piece', 'ghost']
function classify(ctl) {
  if (/^g\d+_(piece|rim|shiftPiece)/.test(ctl.name)) return 'piece'
  if (/^g\d+_(ghost|shiftGhost)/.test(ctl.name)) return 'ghost'
}
function audit() {
  studio.playStart({canvasId:'mobile-16-9'})
  for (const key of ['tetris_lobby_me','tetris_seat']) studio.playServerSet('PlayerSelf', key, 1)
  step(48)
  for (const name of ['start','rot','right','hard']) {
    const click = button(name)
    for (const kind of ['move','down','up']) { click(kind); step() }
    step(3)
  }
  step(37)
  button('hold') // 教程已结束
  const controls = [...runtime.controlsById.values()]
  const sheets = controls.filter(o => /^sheet\.|@(?:avatar|detail|emblem)/.test(o.name) && o.children.length)
  const count = items => items.reduce((sum, o) => sum + count(o.children || []) + 1, 0)
  const outside = sheets.filter(o => o.anchoredPositionY < -2000)
  const inactive = count(outside.filter(o => !o.active && !o.visible))
  console.log({fp, live:controls.length, sheets:sheets.length, fitted:count(sheets), parked:count(outside), inactive})
  assert.equal(sheets.length,21)
  assert.equal(count(sheets),3000)
  const home=sheets.find(o=>o.name==='sheet.home')
  assert(home?.active && home.visible && !outside.includes(home))
  assert.equal(count([home]),1202) // Includes parked lettering and spare strokes.
  assert(controls.some(o=>o.name==='companion.bodyL1') && controls.some(o=>o.name==='companion.bodyR1'))
  assert.equal(count(sheets)-inactive-count([home]),524) // scene, veil, emblem, player portrait and anchors
  assert(inactive === count(outside))
  assert(sheets.filter(o => !outside.includes(o)).every(o => o.active && o.visible))
  const parents = new Map()
  for (const o of controls.filter(o => /^g\d+_shift/.test(o.name))) {
    for (const child of o.children) parents.set(child, o)
  }
  const parts = controls.filter(o => classify(o) && !o.name.includes('_shift'))
  assert(parts.length && parts.every(o => parents.has(o)))
  const pos = o => [o.anchoredPositionX + (parents.get(o)?.anchoredPositionX ?? 0),
    o.anchoredPositionY + (parents.get(o)?.anchoredPositionY ?? 0)]
  const previous = new Map(parts.map(o => [o, pos(o)]))
  const buttons = {left:button('left'), right:button('right')}
  const moves = []
  let frame = 0
  function sample(label, action) {
    ++frame
    recording = {created:[], destroyed:[], writes:0, piece:0, ghost:0}
    action?.()
    step()
    const row = recording
    recording = null
    const offsets = {piece:new Set(), ghost:new Set()}
    for (const o of parts) {
      const before = previous.get(o), after = pos(o)
      const delta = after.map((v,i) => +(v-before[i]).toFixed(5))
      offsets[classify(o)].add(delta.join(','))
      previous.set(o, after)
    }
    if (![...offsets.piece].some(d => Number(d.split(',')[0]) !== 0)) return
    const deltas = {}
    for (const key of groups) {
      assert.equal(offsets[key].size, 1, key + ' no longer moves as a group at frame ' + frame)
      deltas[key] = [...offsets[key]][0]
    }
    const created = row.created.map(o => o.name)
    moves.push({frame, label, ...row, created, deltas})
  }
  const wait = (n, label='idle') => { for (let i=0; i<n; ++i) sample(label) }
  wait(40)
  for (let j=0; j<6; ++j) {
    const click = j%2 ? buttons.left : buttons.right
    sample('tap', () => click('down'))
    sample('up', () => click('up'))
    wait(4)
  }
  wait(9)
  for (const click of [buttons.left, buttons.right]) {
    sample('hold', () => click('down'))
    wait(15, 'repeat')
    sample('up', () => click('up'))
    wait(7)
  }
  const logs = studio.playGet().logs.map(e => e.text)
  assert(logs.some(s => s.includes('fp=' + fp)))
  const samples = logs.filter(s => s.includes('play-dt soloPlay'))
  console.log('interval samples (simulated)', samples)
  assert(samples.some(s => /skip=[1-9]/.test(s)), 'idle frame reuse was not exercised')
  assert.deepEqual(logs.filter(s => /\berror\b|invalid object|stack traceback|session fail/i.test(s)), [])
  for (const label of ['tap','hold','repeat']) {
    const rows = moves.filter(m => m.label === label)
    assert(rows.length, label + ' missing')
    assert(rows.every(m => m.piece === 1 && m.ghost === 1))
    if (label === 'repeat') assert(rows.every(m => !m.created.length && !m.destroyed.length))
    console.log(label, rows.length, 'moves', [...new Set(rows.map(r =>
      'created=' + r.created.length + ' destroyed=' + r.destroyed.length + ' writes=' + r.writes +
      ' piece=' + r.piece + ' ghost=' + r.ghost))])
  }
  console.log('different group deltas', moves.filter(r => r.deltas.piece !== r.deltas.ghost).map(r => r.frame))
  if (process.argv.includes('--detail')) console.log(JSON.stringify(moves))
}
try {
  watch(LuaRuntime.prototype, 'instantiate', (rt, node) => {
    runtime = rt
    if (node && recording) recording.created.push(node)
  })
  watch(LuaRuntime.prototype, '_destroyControlTree', (_, result, [node]) => {
    if (recording) recording.destroyed.push(node.name)
  })
  watch(Control.prototype, 'SetAnchoredPosition', node => {
    if (!recording) return
    ++recording.writes
    const group = classify(node)
    if (group) ++recording[group]
  })
  audit()
} finally {
  for (const reset of restore) reset()
  studio.playStop()
}
