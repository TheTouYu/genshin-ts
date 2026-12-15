#!/usr/bin/env node
// qxqy/arena-visual-wiring.mjs —— HUD/队标 host↔mirror 真实接线核对（产物 .scratch/v691-art/hud-wiring.json）
// 用法：node qxqy/arena-visual-wiring.mjs
// 真实接线核对：真实 main（内存构建，qxqy/build.mjs）+ 模拟器双端 P1 host / P2 mirror（PvP 1v1）下，
//   对局屏 HUD「得分/消行/等级/已填」与队标「红队/蓝队 · N 分」在主机与镜像两端是否显示正确值。
// 判定：host HUD 得分 == host 红队分数（P1 1v1 独占红队 = 本组）；mirror 红队分数 == host 红队分数；
//       mirror HUD 得分 == mirror 蓝队分数（P2 独占蓝队 = 本组）；两端文本无 nil/NaN；初始全 0。
// 用法：node qxqy/arena-visual-wiring.mjs
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { resolve, dirname } from 'node:path'
import { pathToFileURL, fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const root = resolve(here, '..')
const sim = (process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator').replace(/\\/g, '/')
const { createStudio } = await import(pathToFileURL(resolve(sim, 'studio', 'index.js')).href)
process.env.QXQY_SIMULATOR = sim
const { buildStudio } = await import(pathToFileURL(resolve(here, 'build.mjs')).href)
const built = buildStudio()
const save = JSON.parse(Buffer.from(built.studio.exportData('save').data, 'base64').toString('utf8'))

let pass = 0
const fails = []
function ok(cond, label, detail) {
  if (cond) { pass += 1; console.log('ok   ' + label + (detail ? '  [' + detail + ']' : '')) }
  else { fails.push(label); console.log('FAIL ' + label + (detail ? '  [' + detail + ']' : '')) }
}

const KEY_OF = { left: 38, right: 39, rot: 36, hard: 41, hold: 14, skill: 12 }
const KEYNAME = (code, dir) => 'KeyboardCraftspersonKey' + code + (dir || 'Down')

function makeClient(id, canvasId) {
  const c = createStudio(save, { workspacePath: root })
  c.playStart({ canvasId })
  c.playServerSet('PlayerSelf', 'tetris_lobby_me', id)
  c.playServerSet('PlayerSelf', 'tetris_seat', id)
  let cursor = 0
  const step = (n = 1) => { for (let i = 0; i < n; i++) c.playStep(1 / 30, { observe: false }) }
  const logs = () => (c.playGet().logs || []).map((l) => l.text || '')
  const scene = () => c.playGet({ view: true }).scene.nodes || []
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
  return { id, c, step, logs, scene, recv, send }
}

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
host.step(44); mirror.step(44)
function relay() {
  for (const x of clients) {
    for (const v of x.recv()) {
      const [from, , k] = v
      if ((k === 30 || k === 31) && from === 2) host.send(v)
      else if ((k === 32 || k === 33 || k === 36) && from === 1) mirror.send(v)
    }
  }
  for (const x of clients) x.step(1)
}
const pump = (n = 1) => { for (let i = 0; i < n; i++) relay() }
function press(x, code) {
  x.c.playKey(KEYNAME(code, 'Down'), { observe: false }); pump(1)
  x.c.playKey(KEYNAME(code, 'Up'), { observe: false }); pump(1)
}

function textsOf(x) {
  const out = {}
  for (const n of x.scene()) {
    if (typeof n.text === 'string' && n.text) out[n.name || n.key || ''] = n.text
  }
  return out
}
function nums(txt) {
  const out = {}
  for (const [k, pat] of [['score', '得分 (\\d+)'], ['lines', '消行 (\\d+)'], ['level', '等级 (\\d+)'], ['filled', '已填 (\\d+)']]) {
    const m = String(txt).match(new RegExp(pat))
    out[k] = m ? Number(m[1]) : null
  }
  return out
}
function teamScore(txt) {
  const m = String(txt || '').match(/(\d+) 分/)
  return m ? Number(m[1]) : null
}
function snapTexts() {
  return {
    host: textsOf(host), mirror: textsOf(mirror),
  }
}
function checkConsistent(tag, expectHostPositive) {
  const { host: h, mirror: m } = snapTexts()
  const pairs = { hHud: h.arenaHudT, mHud: m.arenaHudT, hRed: h.arenaTeam1T, hBlue: h.arenaTeam2T, mRed: m.arenaTeam1T, mBlue: m.arenaTeam2T }
  for (const k of Object.keys(pairs)) {
    ok(typeof pairs[k] === 'string' && pairs[k].length > 0 && !/nil|NaN|undefined/.test(pairs[k]), `${tag} ${k} 有值且无 nil/NaN`, pairs[k])
  }
  const hHud = nums(pairs.hHud), mHud = nums(pairs.mHud)
  const hRed = teamScore(pairs.hRed), hBlue = teamScore(pairs.hBlue)
  const mRed = teamScore(pairs.mRed), mBlue = teamScore(pairs.mBlue)
  ok(hHud.score !== null && hHud.lines !== null && hHud.level !== null && hHud.filled !== null, `${tag} host HUD 四字段可解析`, JSON.stringify(hHud))
  ok(mHud.score !== null && mHud.lines !== null && mHud.level !== null && mHud.filled !== null, `${tag} mirror HUD 四字段可解析`, JSON.stringify(mHud))
  ok(hRed !== null && hBlue !== null && mRed !== null && mBlue !== null, `${tag} 队标分数可解析`, `${hRed}/${hBlue} | ${mRed}/${mBlue}`)
  ok(hRed === mRed && hBlue === mBlue, `${tag} 红/蓝队总分 host==mirror（同步一致）`, `${hRed}/${hBlue} vs ${mRed}/${mBlue}`)
  ok(hHud.score === hRed, `${tag} host HUD 得分 == 红队总分（P1 独占红队=本组）`, `${hHud.score} vs ${hRed}`)
  ok(mHud.score === mBlue, `${tag} mirror HUD 得分 == 蓝队总分（P2 独占蓝队=本组）`, `${mHud.score} vs ${mBlue}`)
  ok(pairs.hRed.includes('（你）') && pairs.mBlue.includes('（你）') && !pairs.hBlue.includes('（你）') && !pairs.mRed.includes('（你）'),
    `${tag} 「（你）」标记在各自队伍（host=红队 / mirror=蓝队）`, `${pairs.hRed} | ${pairs.hBlue} | ${pairs.mRed} | ${pairs.mBlue}`)
  if (expectHostPositive) ok(hHud.score > 0, `${tag} P1 已得分（HUD>0）`, hHud.score)
  return { hHud, mHud, hRed, hBlue, mRed, mBlue, pairs }
}

// ===== 初始态 =====
frame(clients, { players: [1, 2], mode: 1, stage: 3, round: 1 })
pump(16)
const initial = checkConsistent('初始', false)
ok(initial.hHud.score === 0 && initial.hRed === 0 && initial.hBlue === 0, '初始：HUD/队分全 0（无残留上一局）', JSON.stringify([initial.hHud.score, initial.hRed, initial.hBlue]))

// ===== 驱动 P1 落块（固定键序子集；非 full autoplay，保证中途不下播完） =====
const ACTIONS = ['left', 'left', 'left', 'left', 'hard', 'left', 'hard', 'right', 'right', 'hard', 'rot',
  'right', 'right', 'right', 'right', 'hard', 'right', 'right', 'hard', 'rot', 'rot', 'rot', 'right', 'right', 'right', 'right', 'right', 'hard']
let mid = null
for (let i = 0; i < ACTIONS.length; i++) {
  press(host, KEY_OF[ACTIONS[i]])
  pump(1)
  if (i === 9 || i === 18) {
    const t = textsOf(host)
    if (i === 18 && nums(t.arenaHudT).score > 0) mid = checkConsistent('中途(' + (i + 1) + '动作)', true)
  }
}
if (!mid) {
  // 再落几块确保有得分
  for (let i = 0; i < 16; i++) { press(host, KEY_OF[ACTIONS[i % ACTIONS.length]]); pump(1) }
  mid = checkConsistent('中途(补动作)', true)
}
const out = { at: new Date().toISOString(), pass, fails, initial, mid }
const outDir = resolve(root, '.scratch', 'v691-art'); mkdirSync(outDir, { recursive: true })
writeFileSync(resolve(outDir, 'hud-wiring.json'), JSON.stringify(out, null, 2))
console.log(`\narena-visual-wiring (HUD/队标 host↔mirror): ${pass} passed, ${fails.length} failed -> .scratch/v691-art/hud-wiring.json`)
process.exit(fails.length ? 1 : 0)
