#!/usr/bin/env node
// qxqy/arena-feedback.mjs —— v6.91 多人对局屏「反馈」模拟器回归（内存构建，不写存档/设备包）
// ---------------------------------------------------------------------------
// 验什么（真实 main + 真 Lua 模块 + 模拟器引擎 / 不执行服务端节点图）：
//   1) 玩家动作反馈：move/rotate/hold/lock/collide/clear/garbage/skill/skill-fail/over 的
//      音效 id（复用 audio.lua 单机表）在 host 与 mirror 两端都真实进入 audio.recent；
//   2) 动画事件：effect 节点在场景里出现并在 dur 后消失（由 view_arena 消费 o.effects 生成）；
//   3) 通信不增：mirror 只发 30/31、host 只发 32/33/36/20；EVENT 子包不出现 lock/spawn 等新增码；
//      反馈只进本地队列，不产生任何额外网络包。
// 做法：用 qxqy/build.mjs 的 buildStudio() 在内存里构建当前 lua/（不写 tetris.save.json、
//      不动 device-package、不依赖旧 save），起两个 studio client（P1 host / P2 mirror，PvP），
//      用 frame() 注入房间帧进入 RUN，再用固定种子的确定性键序驱动 P1（见 AUTOPLAY）。
// 键序来源：.scratch/v691-feedback/autoplay.lua（真实 core_arena 离线贪心，seed 20261214）：
//      13 块 / 56 动作 → 第 13 块消 3 行（rows 17,18,19）、送 board2 2 行垃圾、charge=40 后 skill。
// 用法：node qxqy/arena-feedback.mjs [--out=.scratch/v691-feedback/sim] [--verbose]
// 退出码：全部断言通过 0，否则 1（产物只有 .scratch 目录下的总结/采样）。
import { writeFileSync, mkdirSync } from 'node:fs'
import { resolve, dirname } from 'node:path'
import { pathToFileURL, fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const sim = (process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator').replace(/\\/g, '/')
const fromSim = (p) => import(pathToFileURL(resolve(sim, 'studio', p)).href)
const { createStudio } = await fromSim('index.js')
const { flattenScenePaint, renderPaintPng } = await fromSim('host-png.js')
const { sharedImageAssets } = await fromSim('host/image-assets.js')
const assets = sharedImageAssets()
process.env.QXQY_SIMULATOR = sim
const { buildStudio } = await import('./build.mjs')
const built = buildStudio()
const save = JSON.parse(Buffer.from(built.studio.exportData('save').data, 'base64').toString('utf8'))
const argv = process.argv.slice(2)
const outDirArg = argv.find((a) => a.startsWith('--out='))
const OUT = resolve(root, outDirArg ? outDirArg.slice(6) : '.scratch/v691-feedback/sim')
const verbose = argv.includes('--verbose')
mkdirSync(OUT, { recursive: true })

let pass = 0
const failures = []
function ok(cond, label, detail) {
  if (cond) { pass += 1; console.log('ok   ' + label + (detail ? '  [' + detail + ']' : '')) }
  else { failures.push(label); console.log('FAIL ' + label + (detail ? '  [' + detail + ']' : '')) }
}
function eq(a, b, label) { ok(a === b, label, `got=${JSON.stringify(a)} want=${JSON.stringify(b)}`) }

// 固定键序（与 .scratch/v691-feedback/autoplay.lua 同源；seed=20261214）
const AUTOPLAY = ('left,left,left,left,hard,left,hard,right,right,hard,rot,right,right,right,right,hard,' +
  'right,right,hard,rot,rot,rot,right,right,right,right,right,hard,left,left,left,hard,rot,right,hard,' +
  'right,right,hard,rot,rot,left,left,hard,rot,right,right,right,right,hard,right,right,hard,rot,left,hard,skill')
  .split(',')
const KEY_OF = { left: 38, right: 39, rot: 36, hard: 41, hold: 14, skill: 12 }
const KEYNAME = (code, dir) => 'KeyboardCraftspersonKey' + code + (dir || 'Down')

function makeClient(id, canvasId) {
  const c = createStudio(save, { workspacePath: root })
  c.playStart({ canvasId })
  c.playServerSet('PlayerSelf', 'tetris_lobby_me', id)
  c.playServerSet('PlayerSelf', 'tetris_seat', id)
  let cursor = 0
  const step = (n = 1) => { for (let i = 0; i < n; i++) c.playStep(1 / 30, { observe: false }) }
  const logs = () => (c.playGet().logs || []).map((l) => l.text)
  const scene = () => c.playGet({ view: true }).scene.nodes
  const audio = () => { try { return c.playGet().audio.recent || [] } catch { return [] } }
  const recv = () => {
    const msgs = []
    for (const p of (c.playGet().server.inbound || [])) {
      if (p.id <= cursor) continue
      cursor = p.id
      if (p.name === 'tetris_mp_msg') msgs.push(p.values.map(Number))
    }
    return msgs
  }
  const send = (data) => c.playServerSend('tetris_mp_msg', data)
  return { id, c, step, logs, scene, audio, recv, send }
}

// 房间帧（与 qxqy/v14-entry.mjs 的 frame() 同格式；60–63 四包同 version）
let version = 0
function frame(clients, { players = [], mode = 1, stage = 3, round = 1, watch = [], left = 60, ready = 0, mask = 0, timeout = 0 } = {}) {
  const pack = (arr, bits) => arr.reduce((w, p, i) => w | (p << (i * bits)), 0)
  const members = clients.map(({ id }) => id | ((players.includes(id) ? 2 : watch.includes(id) ? 3 : 0) << 5))
  const meta = (players.length ? 1 : 0) | (round << 5) | (stage << 10) | (mode << 13) |
    ((players[0] || 0) << 14) | (left << 19) | (timeout << 25)
  const counts = (players.length << 8) | (watch.length << 12) | (members.length << 17)
  version += 1
  for (const x of clients) {
    x.send([0, 0, 60, version, meta, counts, ready, 0, 0, 0])
    x.send([0, 0, 61, version, pack(players.slice(0, 6), 5), pack(players.slice(6), 5), 0, 0, 0, 0])
    x.send([0, 0, 62, version, pack(members.slice(0, 4), 7), pack(members.slice(4, 8), 7), 0, 0, 0, 0])
    x.send([0, 0, 63, version, 0, 0, 0, mask, 0, 0])
    x.step(2)
  }
}

const host = makeClient(1, 'pc-16-9')
const mirror = makeClient(2, 'pc-16-9')
const clients = [host, mirror]
// 等桌面壳 boot 完成（与 qxqy/v14-entry.mjs 的 client() 一样先空转 42 步）——否则会话 tick 还没接管
host.step(44); mirror.step(44)
const comm = { host: {}, mirror: {}, other: [], events: [], endPackets: 0, room: 0 }
const note = (who, kind) => { const m = comm[who]; m[kind] = (m[kind] || 0) + 1 }

// 本地中继（测试代码；不代表真实服务端节点图）：host→mirror 32/33/36；mirror→host 30/31
function relay() {
  const delivered = []
  for (const x of clients) {
    for (const v of x.recv()) {
      const [from, seq, k, a, b, c, d, e, f, g] = v
      if (k === 30 || k === 31) {
        note('mirror', k)
        if (from === 2) host.send(v)
      } else if (k === 32 || k === 33 || k === 36) {
        note('host', k)
        if (k === 36) comm.endPackets += 1
        if (from === 1) { if (k === 32) decodeEvent(c); mirror.send(v) }
      } else if (k === 20) {
        note('host', k)
      } else if (k >= 40 && k <= 59) {
        comm.room += 1 // 房间协议既有包（40–59 hello/ack/invite 等），与本次反馈无关
      } else {
        comm.other.push({ from, k, v })
      }
      delivered.push(v)
    }
  }
  for (const x of clients) x.step(1)
  return delivered
}
function decodeEvent(c) {
  if ((c & 15) !== 5) return // STATE 子类型 5 = EVENT
  const code = (c >> 4) & 15
  if (code !== 9) comm.events.push(code) // 9 = result（既有，不在本断言范围）
}
function pump(n = 1) { for (let i = 0; i < n; i++) relay() }
function press(x, code, opts = {}) {
  x.c.playKey(KEYNAME(code, 'Down'), { observe: false })
  pump(1)
  const samples = opts.sample ? [x.scene()] : null
  x.c.playKey(KEYNAME(code, 'Up'), { observe: false })
  pump(1)
  if (opts.sample) samples.push(x.scene())
  return samples
}
function pressAction(x, act, opts) { return press(x, KEY_OF[act], opts) }
function audioIds(x) { return x.audio().map((r) => r.audioId) }
function countId(ids, id) { return ids.filter((v) => v === id).length }
function deltaIds(x, beforeLen) { return x.audio().slice(beforeLen).map((r) => r.audioId) }
function audioLen(x) { return x.audio().length }
function sceneNames(x) { return x.scene().map((n) => n.name || n.key || '') }
const tally = (arr) => arr.reduce((m, id) => (m[id] = (m[id] || 0) + 1, m), {})
const tallyKey = (t) => Object.keys(t).map(Number).sort((a, b) => a - b).map((k) => k + ':' + t[k]).join(',')

// ===== 1) 进入 PvP RUN =====
frame(clients, { players: [1, 2], mode: 1, stage: 3, round: 1 })
pump(14)
for (const x of clients) {
  const logs = x.logs()
  ok(logs.some((l) => l.includes('arena ' + (x.id === 1 ? 'host' : 'mirror') + ' start')), `P${x.id} 进入 RUN（${x.id === 1 ? 'host' : 'mirror'}）`, logs.filter((l) => l.startsWith('arena ')).slice(-2).join(' | '))
  ok(x.scene().some((n) => n.name === 'arenaBg' || n.key === 'arenaBg'), `P${x.id} 对局屏在场`)
  // 两格预览：host 本地 next2Name + 镜像经 GROUP.g 高位同步的 next2Name ⇒ 两端都出第 2 块 4 格
  const pv = sceneNames(x)
  const pv1 = pv.filter((n) => /^pvNext1C\d+$/.test(n)).length
  const pv2 = pv.filter((n) => /^pvNext2C\d+$/.test(n)).length
  ok(pv1 === 4 && pv2 === 4, `P${x.id} 两格预览 next+next2（各 4 格）`,
    `pv1=${pv1} pv2=${pv2} sample=${pv.filter((n) => /^pvNext/.test(n)).slice(0, 8).join(',')}`)
}
// 动画/抖动采样器（初始段就启用，镜像撞墙反馈在初始段验证）
const captured = new Set()
const cue = { clear: /_Band\d+$/, lock: /_Star$/, collide: /_Cell\d+$/, skill: /_Leaf\d+$/ }
const fxSamples = { clear: { host: new Set(), mirror: new Set() }, skill: { host: new Set(), mirror: new Set() },
  collide: { host: new Set(), mirror: new Set() }, lock: { host: new Set(), mirror: new Set() } }
const shakeSeen = { host: false, mirror: false }
function framePos(sceneList, name) {
  const n = sceneList.find((x) => (x.name || x.key) === name)
  if (!n) return null
  if (n.matrix && typeof n.matrix.tx === 'number' && typeof n.matrix.ty === 'number') {
    return n.matrix.tx.toFixed(2) + ',' + n.matrix.ty.toFixed(2)
  }
  if (typeof n.x === 'number' && typeof n.y === 'number') return n.x.toFixed(2) + ',' + n.y.toFixed(2)
  return n.pos ? n.pos[0].toFixed(2) + ',' + n.pos[1].toFixed(2) : null
}
const baseFramePos = {
  host: framePos(host.scene(), 'arenaFrame1L'),
  mirror: framePos(mirror.scene(), 'arenaFrame1L'),
}
if (verbose) console.log('[frame anchors]', host.scene().map((n) => n.name || n.key).filter((n) => /Plate|Frame/i.test(n)).join(','))
ok(baseFramePos.host !== null, 'host 场景存在 arenaFrame1L（棋盘抖动断言锚）', baseFramePos.host)
function noteFx(stage, who, sceneList) {
  // 只在当前模拟帧里确实能找到目标控件时保存画面，不能把事件日志当成可见的效果。
  const key = `${stage}-${who}`
  if (!captured.has(key)) {
    const snap = (who === 'host' ? host : mirror).c.playGet({ view: true })
    if (snap.scene.nodes.some(n => {
      const id = n.name || n.key || ''
      return id.startsWith('fx_') && cue[stage].test(id)
    })) {
      const image = renderPaintPng(flattenScenePaint(snap.scene), snap.canvasWidth, snap.canvasHeight, assets)
      writeFileSync(resolve(OUT, key + '.png'), Buffer.from(image.data, 'base64'))
      captured.add(key)
    }
  }
  for (const n of sceneList) {
    const nm = n.name || n.key || ''
    if (n.role === 'fx' || n.layout === 'fx' || nm.startsWith('fx_')) fxSamples[stage][who].add(nm)
  }
  const fp = framePos(sceneList, 'arenaFrame1L')
  if (baseFramePos && baseFramePos[who] && fp && fp !== baseFramePos[who]) shakeSeen[who] = true
}
// ===== 2) 进入 RUN 后的操作前初始态 =====
const initialAudio = { host: host.audio().map((r) => r.audioId), mirror: mirror.audio().map((r) => r.audioId) }
console.log('[初始 audio.recent] host:', JSON.stringify(initialAudio.host), 'mirror:', JSON.stringify(initialAudio.mirror))

// 2a) host 技能未充能：引擎拒绝 → host 本地 skillFail，不广播给 mirror
let before = audioLen(host)
pressAction(host, 'skill')
pump(2)
let d = deltaIds(host, before)
ok(d.includes(50931), 'host 技能未就绪→skillFail(50931)', d.join(','))
before = audioLen(mirror); pump(2)
ok(!deltaIds(mirror, before).includes(50931), 'host 的失败不广播到 mirror')

// 2b) mirror 技能未充能：镜像本地预检 skillFail（纯表现），仍发 INPUT；host 也裁决失败
before = audioLen(mirror); pressAction(mirror, 'skill'); pump(3)
ok(deltaIds(mirror, before).includes(50931), 'mirror 技能未就绪→本地 skillFail(50931)')
// 2c) mirror 自己的 move / rotate：host 处理 INPUT 后也出声；mirror 收到状态差分也出声
before = audioLen(mirror); pressAction(mirror, 'left'); pump(4)
ok(deltaIds(mirror, before).includes(50884), 'mirror 左移→状态差分 move(50884)', deltaIds(mirror, before).join(','))
ok(audioIds(host).includes(50884), 'host 处理 mirror 左移→move(50884)')

// 2d) mirror 本人撞墙（初始 T 未旋转、最小列=1，贴左墙 x=1 可被线包精确表示）：
//     本地预检在按键当帧给 collide 音+闪白；host 处理被挡 INPUT 也 collide；两端各一次、无额外包。
const beforeMC = { host: audioLen(host), mirror: audioLen(mirror) }
for (let i = 0; i < 7; i++) {
  const s1 = press(mirror, KEY_OF.left, { sample: true })
  noteFx('collide', 'mirror', s1)
  for (let k = 0; k < 2; k++) {
    pump(1)
    const ms = mirror.scene()
    noteFx('collide', 'mirror', ms)
  }
}
const hMC = deltaIds(host, beforeMC.host)
const mMC = deltaIds(mirror, beforeMC.mirror)
console.log('[mirror 撞墙段] host:', JSON.stringify(tally(hMC)), 'mirror:', JSON.stringify(tally(mMC)))
ok(mMC.includes(50883), 'mirror 本人撞墙→本地 collide 音(50883)', mMC.join(','))
ok(hMC.includes(50883), 'host 处理 mirror 被挡 INPUT→collide 音(50883)', hMC.join(','))
ok(mirror.logs().some((l) => /name=collide .*type=collide board=2 .*src=mirror-local/.test(l)),
  'mirror 日志含本地预测碰撞 src=mirror-local board=2')
ok(host.logs().some((l) => /name=collide .*type=collide board=2 .*src=host/.test(l)),
  'host 日志含处理 mirror INPUT 的碰撞 src=host board=2')

before = audioLen(mirror); pressAction(mirror, 'rot'); pump(4)
ok(deltaIds(mirror, before).includes(50883), 'mirror 旋转→状态差分 rotate(50883)', deltaIds(mirror, before).join(','))
ok(audioIds(host).includes(50883), 'host 处理 mirror 旋转→rotate(50883)')

// 记录 host 此刻音效基线；下面只统计 P1 自动键序 + 撞墙 + 顶死
const amtStart = { host: audioLen(host), mirror: audioLen(mirror) }
// ===== 3) 重放确定性键序（13 块→消 3 行→送垃圾→充能 40→技能）=====
let nHard = 0
let nRot = 0
let nMove = 0
for (let i = 0; i < AUTOPLAY.length; i++) {
  const act = AUTOPLAY[i]
  const isLastHard = act === 'hard' && AUTOPLAY[i + 1] === 'skill'
  const isSkill = act === 'skill'
  let samples = null
  if (act === 'hard') {
    nHard += 1
    const bM = audioLen(mirror); const bH = audioLen(host)
    samples = pressAction(host, act, { sample: true })
    if (isLastHard) {
      // 消行发生的这一拍（hardDown 处理 → lock+clear+garbage；随后若干帧效果节点出现）
      noteFx('clear', 'host', samples)
      for (let k = 0; k < 5; k++) {
        pump(1)
        const hs = host.scene(); const ms = mirror.scene()
        noteFx('clear', 'host', hs); noteFx('clear', 'mirror', ms)
      }
      const mD = deltaIds(mirror, bM); const hD = deltaIds(host, bH)
      ok(hD.includes(40022), 'host 消 3 行→40022', hD.join(','))
      ok(hD.includes(40017) && hD.includes(20004), 'host 送/受垃圾→40017+20004', hD.join(','))
      ok(mD.includes(40022), 'mirror 消 3 行→40022（转发事件）', mD.join(','))
      ok(mD.includes(40017) && mD.includes(20004), 'mirror 送/受垃圾→40017+20004', mD.join(','))
    } else if (nHard === 1) {
      // 第一次硬降：锁音 + 碰撞闪白
      noteFx('lock', 'host', samples)
      for (let k = 0; k < 4; k++) {
        pump(1)
        const hs = host.scene(); const ms = mirror.scene()
        noteFx('lock', 'host', hs); noteFx('lock', 'mirror', ms)
      }
    }
  } else if (act === 'rot') {
    nRot += 1
    samples = pressAction(host, act, { sample: true })
  } else if (act === 'left' || act === 'right') {
    nMove += 1
    pressAction(host, act)
  } else if (isSkill) {
    const bH = audioLen(host); const bM = audioLen(mirror)
    samples = pressAction(host, act, { sample: true })
    noteFx('skill', 'host', samples)
    for (let k = 0; k < 8; k++) {
      pump(1)
      const hs = host.scene(); const ms = mirror.scene()
      noteFx('skill', 'host', hs); noteFx('skill', 'mirror', ms)
    }
    const hD = deltaIds(host, bH); const mD = deltaIds(mirror, bM)
    ok(hD.includes(40441), 'host 施放技能→40441', hD.join(','))
    ok(mD.includes(40441), 'mirror 施放技能→40441（转发事件）', mD.join(','))
  }
}
pump(6)
const hAuto = host.audio().slice(amtStart.host).map((r) => r.audioId)
const mAuto = mirror.audio().slice(amtStart.mirror).map((r) => r.audioId)
console.log('\n[键序段音效] host:', JSON.stringify(tally(hAuto)))
console.log('[键序段音效] mirror:', JSON.stringify(tally(mAuto)))
ok(tallyKey(tally(hAuto)) === tallyKey(tally(mAuto)), '键序段 host/mirror 音效计数表完全一致（同一键序同一反馈）',
  `host=${tallyKey(tally(hAuto))} mirror=${tallyKey(tally(mAuto))}`)
eq(countId(hAuto, 50884), nMove, '逐次移动音(50884)')
eq(countId(hAuto, 50883), nRot, '逐次旋转音(50883)')
eq(countId(hAuto, 50872), nHard - 1, '每次未消行的硬降各响一次锁音(50872)')
eq(countId(hAuto, 40022), 1, 'host clear3 音恰一次(不重复)')
eq(countId(mAuto, 40022), 1, 'mirror clear3 音恰一次(不重复)')
eq(countId(hAuto, 40017), 1, 'host garbageSend 恰一次')
eq(countId(mAuto, 40017), 1, 'mirror garbageSend 恰一次')
eq(countId(hAuto, 20004), 1, 'host garbageRecv 恰一次')
eq(countId(mAuto, 20004), 1, 'mirror garbageRecv 恰一次')
eq(countId(hAuto, 40441), 1, 'host skill 音恰一次')
eq(countId(mAuto, 40441), 1, 'mirror skill 音恰一次')
ok(countId(hAuto, 40001) === 0, '未升级时不误播 level 音', String(countId(hAuto, 40001)))

// ===== 4) 碰撞：host 撞墙→collide 音+闪白；mirror 收不到 input 不造 collide =====
const beforeC = { host: audioLen(host), mirror: audioLen(mirror) }
const collSamples = []
for (let i = 0; i < 6; i++) {
  const s1 = press(host, KEY_OF.left, { sample: true })
  collSamples.push(...s1)
  noteFx('collide', 'host', s1)
  for (let k = 0; k < 2; k++) {
    pump(1)
    const hs = host.scene(); const ms = mirror.scene()
    collSamples.push(hs)
    noteFx('collide', 'host', hs); noteFx('collide', 'mirror', ms)
  }
  if (i === 0) continue
}
const hC = deltaIds(host, beforeC.host)
const mC = deltaIds(mirror, beforeC.mirror)
console.log('[碰撞段] host:', JSON.stringify(hC.reduce((m, id) => (m[id] = (m[id] || 0) + 1, m), {})),
  'mirror:', JSON.stringify(mC.reduce((m, id) => (m[id] = (m[id] || 0) + 1, m), {})))
ok(hC.includes(50883), 'host 撞墙→collide 音(50883)', hC.join(','))
ok(!mC.includes(50883), 'mirror 不凭空造 collide 音（无 input 转发）', mC.join(','))

// ===== 4b) 暂存 hold：host 本地 hold 事件→rotate 音；mirror 由转发 hold 事件播同音且不误判锁 =====
const beforeH = { host: audioLen(host), mirror: audioLen(mirror) }
pressAction(host, 'hold'); pump(6)
const hH = deltaIds(host, beforeH.host); const mH = deltaIds(mirror, beforeH.mirror)
console.log('[hold 段] host:', JSON.stringify(hH.reduce((m, id) => (m[id] = (m[id] || 0) + 1, m), {})),
  'mirror:', JSON.stringify(mH.reduce((m, id) => (m[id] = (m[id] || 0) + 1, m), {})))
ok(hH.includes(50883), 'host 暂存→hold 音(50883)', hH.join(','))
ok(mH.includes(50883), 'mirror 暂存→hold 音(50883)', mH.join(','))
ok(!mH.includes(50872), 'mirror 暂存不误播锁音(50872)', mH.join(','))

// ===== 5) 顶死 → over 音两端各恰一次 =====
const beforeTop = { host: audioLen(host), mirror: audioLen(mirror) }
let overRounds = 0
for (let i = 0; i < 32 && overRounds === 0; i++) {
  press(host, KEY_OF.hard)
  pump(2)
  if (countId(audioIds(host), 50929) > 0 && countId(audioIds(mirror), 50929) > 0) overRounds = 1
}
pump(4)
const hTop = deltaIds(host, beforeTop.host); const mTop = deltaIds(mirror, beforeTop.mirror)
const lockH = countId(hTop, 50872); const lockM = countId(mTop, 50872)
console.log('[顶死段] host:', JSON.stringify(tally(hTop)), 'mirror:', JSON.stringify(tally(mTop)))
ok(lockH > 0 && lockH === lockM, '顶死段锁音 host/mirror 次数一致（连续同形静默锁补齐）', `host=${lockH} mirror=${lockM}`)
ok(mirror.logs().some((l) => /name=lock id=50872 .*type=lock board=1 .*src=mirror-metadata/.test(l)),
  '镜像静默锁由 ROW 元数据补出（日志 src=mirror-metadata）')
eq(countId(audioIds(host), 50929), 1, 'host 结束音 over(50929) 恰一次')
eq(countId(audioIds(mirror), 50929), 1, 'mirror 结束音 over(50929) 恰一次')
ok(host.logs().some((l) => l.includes('arena result')), 'host 产生 result（真实结算路径）')

// ===== 6) 动画：effect 节点在场景中出现并过期消失 =====
// 视觉层约定（visual 2026-12-15）：o.effects 的条目 aef<N> → 节点 name/key 前缀 `fx_aef<N>_`，
// role='fx'、layout='fx'；shake 不建节点，只平移盘组（arenaFrame1L 的 pos 变化可断言）。
const anyName = (who, stage, re) => [...fxSamples[stage][who]].some((nm) => re.test(nm))
const fxReport = {}
for (const stage of Object.keys(fxSamples)) {
  fxReport[stage] = {}
  for (const who of ['host', 'mirror']) {
    const arr = [...fxSamples[stage][who]]
    fxReport[stage][who] = { count: arr.length, sample: arr.slice(0, 4) }
  }
}
console.log('\n[fx 节点采样] ' + JSON.stringify(fxReport))
ok(anyName('host', 'clear', /^fx_[^_]+_Band\d+$/) && anyName('host', 'clear', /^fx_[^_]+_RimT\d+$/),
  'host 消行帧出现 fx_*_Band/_Rim（闪白+金边）', JSON.stringify(fxReport.clear.host))
ok(anyName('mirror', 'clear', /^fx_[^_]+_Band\d+$/) && anyName('mirror', 'clear', /^fx_[^_]+_RimT\d+$/),
  'mirror 消行帧出现 fx_*_Band/_Rim', JSON.stringify(fxReport.clear.mirror))
ok(anyName('host', 'lock', /^fx_[^_]+_Cell\d+$/) && anyName('host', 'lock', /^fx_[^_]+_Star$/),
  'host 落地帧出现 fx_*_Cell/_Star（碰撞闪白+冲击星）', JSON.stringify(fxReport.lock.host))
ok(anyName('mirror', 'lock', /^fx_[^_]+_Cell\d+$/) && anyName('mirror', 'lock', /^fx_[^_]+_Star$/),
  'mirror 落地帧出现 fx_*_Cell/_Star（差分落点格）', JSON.stringify(fxReport.lock.mirror))
ok(anyName('host', 'collide', /^fx_[^_]+_Cell\d+$/), 'host 撞墙帧出现 fx_*_Cell（collide）', JSON.stringify(fxReport.collide.host))
ok(anyName('mirror', 'collide', /^fx_[^_]+_Cell\d+$/), 'mirror 本人撞墙帧出现 fx_*_Cell（本地预检 collide）', JSON.stringify(fxReport.collide.mirror))
ok(anyName('host', 'skill', /^fx_[^_]+_Glow$/) && anyName('host', 'skill', /^fx_[^_]+_Ring$/) && anyName('host', 'skill', /^fx_[^_]+_Leaf\d+$/),
  'host 技能帧出现 fx_*_Glow/_Ring/_Leaf（光环）', JSON.stringify(fxReport.skill.host))
ok(anyName('mirror', 'skill', /^fx_[^_]+_Glow$/) && anyName('mirror', 'skill', /^fx_[^_]+_Leaf\d+$/),
  'mirror 技能帧出现 fx_*_Glow/_Leaf', JSON.stringify(fxReport.skill.mirror))
ok(shakeSeen.host && shakeSeen.mirror, 'host/mirror 盘组抖动（arenaFrame1L 位置偏离基准）', JSON.stringify(shakeSeen))
// 过期检查：全部动作结束（顶死结算后）场景里不应残留 fx_ 节点
const endNames = new Set([...sceneNames(host), ...sceneNames(mirror)])
const residualFx = [...endNames].filter((nm) => nm.startsWith('fx_'))
ok(residualFx.length === 0, 'fx 效果节点过期后不残留', residualFx.slice(0, 6).join(','))

// ===== 7) 通信不增：包种类 / EVENT 码 / 数量 =====
const allowedHost = new Set([32, 33, 36, 20])
const allowedMirror = new Set([30, 31])
ok(comm.other.length === 0, '无协议外 kind 包', JSON.stringify(comm.other.slice(0, 2)))
ok(Object.keys(comm.host).every((k) => allowedHost.has(Number(k))), 'host 包种类仅 32/33/36/20', JSON.stringify(comm.host))
ok(Object.keys(comm.mirror).every((k) => allowedMirror.has(Number(k))), 'mirror 包种类仅 30/31', JSON.stringify(comm.mirror))
ok(comm.events.every((c) => [1, 2, 3, 4, 5, 6, 7, 8].includes(c)),
  '线上 EVENT 仅既有转发类型（无 lock/spawn/input 新增码）', JSON.stringify(comm.events))
ok(!comm.events.includes(10) && !comm.events.includes(11) && !comm.events.includes(12), '无 lock(10)/spawn(11)/spawn-wait(12) 事件包')
console.log('[包统计] host:', JSON.stringify(comm.host), 'mirror:', JSON.stringify(comm.mirror), 'events:', JSON.stringify(comm.events))
// mirror 只在有本地按键时发 30；反馈本身不会产生新包：比较同一时间段内 host 32/33/36 增量与既有同步需要
ok(Object.keys(comm.mirror).every((k) => Number(k) === 30 || Number(k) === 31), 'mirror 无额外反馈包')

// ===== 8) 日志锚 & 无 Lua 错误 =====
const errRe = /error|exception|stack traceback|attempt to |module FAIL|session fail|invalid argument/i
for (const x of clients) {
  const bad = x.logs().filter((l) => errRe.test(l))
  ok(bad.length === 0, `P${x.id} 无 Lua 错误日志`, bad.slice(0, 3).join(' | '))
  const fxLogs = x.logs().filter((l) => l.startsWith('arena-fx'))
  ok(fxLogs.length > 0, `P${x.id} 有 arena-fx 反馈日志锚`, `n=${fxLogs.length}`)
  if (verbose) console.log(`\n[P${x.id} arena-fx 日志样本]\n` + fxLogs.slice(0, 12).join('\n'))
}

// ===== 9) 证据落盘 =====
eq(captured.size, 8, '双端实拍落地、撞墙、三消、技能共八帧')
const summary = {
  captures: [...captured].map(k => k + '.png'),
  build: { tag: built.studio.get().meta?.name || '', templates: built.templates, controls: built.controls },
  pass, failures, comm,
  initialAudio, fxReport, shakeSeen,
  audioAll: { host: tally(audioIds(host)), mirror: tally(audioIds(mirror)) },
  audioAutoplay: { host: tally(hAuto), mirror: tally(mAuto) },
  autoplay: { actions: AUTOPLAY.length, hard: nHard, rot: nRot, move: nMove },
  logs: { host: host.logs().slice(-40), mirror: mirror.logs().slice(-40) },
}
writeFileSync(resolve(OUT, 'summary.json'), JSON.stringify(summary, null, 2))
for (const x of clients) x.c.playStop()
console.log(`\narena-feedback: ${pass} passed, ${failures.length} failed -> ${OUT}/summary.json`)
if (failures.length) { console.log('FAILED:\n  ' + failures.join('\n  ')); process.exit(1) }
