// Run two real main.lua instances through their registered signal handlers and rendered cells.
// Flow: role practice (action: left,right,soft,hard / rotation: rot,hold,skill1 / solo: all seven)
// must complete in order with a confirmation per step before prepare unlocks.
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const simulator = process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator'
const { createStudio } = await import(pathToFileURL(resolve(simulator, 'studio/index.js')).href)
const save = JSON.parse(readFileSync(resolve(root, 'tetris.save.json'), 'utf8'))
// 存档只提供控件/挂载，回归始终使用当前 Lua，避免旧内联脚本造成假绿。
const refreshScripts = value => {
  if (!value || typeof value !== 'object') return
  if (typeof value.source === 'string' && typeof value.path === 'string' && value.path.startsWith('lua/')) {
    value.source = readFileSync(resolve(root, value.path), 'utf8')
  }
  for (const [key, child] of Object.entries(value)) if (key !== 'source') refreshScripts(child)
}
refreshScripts(save)
// 新增的 lua 模块在未重建存档时也应参与回归（只改内存中的 studio，不写磁盘）。
const luaModules = readdirSync(resolve(root, 'lua/tetris'))
  .filter(name => name.endsWith('.lua'))
  .sort()
  .map(name => `lua/tetris/${name}`)
const ensureScripts = client => {
  const have = new Set((client.get().scripts || []).map(row => row.path))
  for (const rel of luaModules) {
    if (have.has(rel)) continue
    client.patch({ op: 'addScript', path: rel, source: readFileSync(resolve(root, rel), 'utf8'), controlId: '' })
  }
}
const newClient = () => {
  const client = createStudio(save, { workspacePath: root })
  ensureScripts(client)
  return client
}
const breakRelay = process.argv.includes('--break-relay')
if (breakRelay) {
  const visit = value => {
    if (!value || typeof value !== 'object') return
    if (typeof value.source === 'string' && value.source.includes('function OnStart()')) {
      const start = value.source.indexOf('  -- v1.1：订阅联机中继')
      const end = value.source.indexOf('  -- v2.1 回大厅确认面板实例', start)
      assert(start > 0 && end > start)
      const registration = value.source.slice(start, end)
      value.source = value.source.slice(0, start) + value.source.slice(end)
      value.source = value.source.replace('function OnStart()\n', 'function OnStart()\n' + registration)
    }
    for (const [key, child] of Object.entries(value)) if (key !== 'source') visit(child)
  }
  visit(save)
}
let assertions = 0
const failures = []
function check(value, message) { assert(value, message); assertions++ }

const KEY = {
  left: 'KeyboardCraftspersonKey38',
  right: 'KeyboardCraftspersonKey39',
  rot: 'KeyboardCraftspersonKey36',
  soft: 'KeyboardCraftspersonKey37',
  hard: 'KeyboardCraftspersonKey41',
  hold: 'KeyboardCraftspersonKey14',
  skill1: 'KeyboardCraftspersonKey12',
}
const TOUCH = {
  left: 'phpleft', right: 'phpright', rot: 'phprot', soft: 'phpsoft',
  hard: 'phphard', hold: 'phphold', skill1: 'skBtnHit', // 移动端技能热区（phpskill1 在手机被 park 到画布外）
}
const PRACTICE = {
  action: ['left', 'right', 'soft', 'hard'],
  rotation: ['rot', 'hold', 'skill1'],
  solo: ['left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1'],
}

for (const { solo, host } of [{ solo: false, host: 0 }, { solo: false, host: 1 }, { solo: true, host: 1 }]) {
  for (const early of [false, true]) {
    const label = `${solo ? 'solo' : `coop host=${host === 0 ? 'PC' : 'mobile'}`} ${early ? 'early' : 'normal'} boot`
    const clients = [newClient(), newClient()]
    const cursors = [0, 0]
    const bridge = () => {
      for (const [i, client] of clients.entries()) {
        for (const packet of client.playGet().server.inbound) {
          if (packet.id <= cursors[i]) continue
          cursors[i] = packet.id
          if (packet.name === 'tetris_mp_msg') clients[1-i].playServerSend(packet.name, packet.values)
        }
      }
    }
    const step = frames => {
      for (let frame = 0; frame < frames; frame++) {
        for (const client of clients) client.playStep(1/30, { observe: false })
        bridge()
      }
    }
    const setStage = stage => {
      const version = stage + 15
      for (const [i, client] of clients.entries()) {
        const state = (stage | (Number(solo)<<3) | (2<<12) | (60<<20) | (version<<26)) >>> 0
        const seats = solo ? (1 | (1<<4) | (2<<8) | (2<<12)) : host === 1 ? (1 | (2<<4)) : (2 | (1<<4))
        for (const [name, value] of Object.entries({ tetris_lobby_me: i+1, tetris_seat: i+1,
          tetris_lobby_state: state, tetris_lobby_seats: (seats | (stage<<16) | (version<<19)) >>> 0,
          tetris_lobby_seats_hi: ((stage<<16) | (version<<19) | (1<<24)) >>> 0 })) {
          client.playServerSet('PlayerSelf', name, value)
        }
      }
    }
    const cells = (clientIndex, opponent = false) => {
      const prefix = opponent ? 'p2cell' : 'cell'
      return clients[clientIndex].playGet({ view:true }).scene.nodes
        .filter(node => new RegExp(`^${prefix}\\d+$`).test(node.name))
        .map(node => [node.name.replace(prefix, ''), node.imageColor])
        .sort((a, b) => Number(a[0]) - Number(b[0]))
    }
    const signature = (i, opponent = false) => JSON.stringify(cells(i, opponent))
    const converged = () => solo
      ? signature(0) === signature(1, true) && signature(1) === signature(0, true)
      : signature(0) === signature(1)
    const logsOf = i => clients[i].playGet().logs.map(row => row.text)
    const countLog = (i, needle) => logsOf(i).filter(text => text.includes(needle)).length
    const waitUntil = (predicate, maxFrames = 240) => {
      for (let frame = 0; frame <= maxFrames; frame++) {
        if (predicate()) return true
        if (frame < maxFrames) step(1)
      }
      return predicate()
    }
    const waitConverged = (maxFrames = 40) => waitUntil(converged, maxFrames)
    const waitLog = (i, needle, maxFrames = 240) => waitUntil(
      () => logsOf(i).some(text => text.includes(needle)), maxFrames)
    const key = (i, name) => {
      clients[i].playKey(name + 'Down', { observe:false }); step(1)
      clients[i].playKey(name + 'Up', { observe:false }); step(15)
    }
    const tapKey = (i, keyName) => {
      clients[i].playKey(keyName + 'Down', { observe:false }); step(1)
      clients[i].playKey(keyName + 'Up', { observe:false }); step(1)
    }
    const flatten = nodes => nodes.flatMap(node => [node, ...flatten(node.children || [])])
    const findHit = (clientIndex, control) => flatten(
      clients[clientIndex].playGet({ inspect:true }).tree
    ).find(node => node.name === control)
    const clickTouch = (clientIndex, control) => {
      const hit = findHit(clientIndex, control)
      check(!!hit, label + ' mobile ' + control + ' exists for client ' + clientIndex)
      const x = hit.box.left + hit.box.width / 2
      const y = hit.box.bottom + hit.box.height / 2
      clients[clientIndex].playPointer('move', x, y, { observe:false })
      clients[clientIndex].playPointer('down', x, y, { observe:false })
      step(2)
      clients[clientIndex].playPointer('up', x, y, { observe:false })
      step(1)
    }
    const practice = (clientIndex, action, completed, via) => {
      const boardClient = solo ? clientIndex : host
      const before = signature(boardClient)
      if (via === 'touch') clickTouch(clientIndex, TOUCH[action])
      else tapKey(clientIndex, KEY[action])
      const needle = `mp practice action=${action} completed=${completed}`
      check(waitLog(clientIndex, needle, 240),
        label + ` ${action} practice confirmed on client ${clientIndex} (${needle})`)
      if (action !== 'skill1' && action !== 'rot') {
        check(signature(boardClient) !== before,
          label + ` ${action} practice actually changes the ${solo ? 'local' : 'host'} board`)
      }
      check(waitConverged(40), label + ` ${action} practice renders on both peers`)
    }
    const assertPrepareBlocked = clientIndex => {
      const before = countLog(clientIndex, 'mp gate ready request sent')
      tapKey(clientIndex, 'KeyboardCraftspersonKey1')
      step(4)
      check(countLog(clientIndex, 'mp gate ready request sent') === before,
        label + ` client ${clientIndex} cannot prepare before finishing practice`)
    }
    const ready = clientIndex => {
      const before = countLog(clientIndex, 'mp gate ready request sent')
      const hit = findHit(clientIndex, 'win.gate.mpPlayHit')
      check(!!hit, label + ' prepare hit target exists for client ' + clientIndex)
      const x = hit.box.left + hit.box.width / 2
      const y = hit.box.bottom + hit.box.height / 2
      clients[clientIndex].playPointer('move', x, y, { observe:false })
      clients[clientIndex].playPointer('down', x, y, { observe:false })
      step(1)
      clients[clientIndex].playPointer('up', x, y, { observe:false })
      check(waitUntil(() => countLog(clientIndex, 'mp gate ready request sent') > before, 60),
        label + ' prepare request sent by client ' + clientIndex)
    }
    const touchMove = (clientIndex, control) => {
      const hit = findHit(clientIndex, control)
      check(!!hit, label + ' mobile ' + control + ' exists for client ' + clientIndex)
      const x = hit.box.left + hit.box.width / 2
      const y = hit.box.bottom + hit.box.height / 2
      const beforeTouch = signature(clientIndex)
      clients[clientIndex].playPointer('move', x, y, { observe:false })
      clients[clientIndex].playPointer('down', x, y, { observe:false })
      step(2)
      clients[clientIndex].playPointer('up', x, y, { observe:false })
      step(15)
      check(signature(clientIndex) !== beforeTouch,
        label + ' mobile ' + control + ' changes client ' + clientIndex + ' piece')
      const releasedTouch = signature(clientIndex)
      step(25)
      check(signature(clientIndex) === releasedTouch && converged(),
        label + ' mobile ' + control + ' release stops and peers converge')
    }
    try {
      for (const [i, client] of clients.entries()) client.playStart({ canvasId: i ? 'mobile-16-9' : 'pc-16-9' })
      step(early ? 20 : 60)
      setStage(5); step(90)
      check(cells(0).length === 200 && cells(1).length === 200, label + ' renders both boards')
      check(converged(), label + ' initial gate state converges')
      // 准备入口在练习完成前必须保持锁定（按键 1 = mode1 也会走 toggleReady）。
      assertPrepareBlocked(0); assertPrepareBlocked(1)
      if (!solo) {
        const actionClient = host
        const rotationClient = 1 - host
        for (const [index, action] of PRACTICE.action.entries()) {
          practice(actionClient, action, index + 1, host === 0 ? 'key' : 'touch')
        }
        if (host === 0) {
          // 技能全控期之外，旋转手不能移动共操方块（此检查必须在 skill1 练习之前）。
          const before = signature(host)
          clickTouch(1, TOUCH.left)
          step(10)
          check(signature(host) === before && converged(),
            label + ' rotation hand cannot move the shared piece')
        }
        for (const [index, action] of PRACTICE.rotation.entries()) {
          practice(rotationClient, action, index + 1, host === 0 ? 'touch' : 'key')
        }
      } else {
        for (const [index, action] of PRACTICE.solo.entries()) practice(0, action, index + 1, 'key')
        for (const [index, action] of PRACTICE.solo.entries()) practice(1, action, index + 1, 'touch')
      }
      // 保留原覆盖：键盘 DAS 启动/抬键停止（行动手或 solo 本地盘）。
      for (const i of solo ? [0,1] : [host]) {
        key(i, 'KeyboardMoveBackwardKey')
        const before = signature(i)
        key(i, 'KeyboardCraftspersonKey38')
        check(signature(i) !== before, label + ' keyboard left moves local board')
        check(converged(), label + ' peer renders keyboard movement')
        const released = signature(i)
        step(25)
        check(signature(i) === released, label + ' keyboard up stops DAS')
      }
      // 保留原覆盖：移动端左右触屏移动只在 client1 确为行动手（host=1 或 solo）时有效。
      if (solo || host === 1) {
        touchMove(1, 'phpleft')
        touchMove(1, 'phpright')
      }
      // 练习完成后才可准备：两端都通过真实按钮点击发出 ready 请求。
      ready(0); ready(1)
      setStage(6); step(20)
      check(clients.every(client => client.playGet().logs.some(row => /mp (host|mirror|solo) start/.test(row.text))),
        label + ' both clients enter RUN after prepare')
      const moveCount = () => clients[host].playGet().logs.filter(row => /^move x=/.test(row.text)).length
      const beforeRunMove = moveCount()
      key(host, 'KeyboardCraftspersonKey38')
      check(moveCount() > beforeRunMove, label + ' formal run key moves local piece')
      const pieceX = () => {
        const packet = clients[host].playGet().server.inbound.findLast(packet =>
          packet.name === 'tetris_mp_msg' && Number(packet.values[1]) >= 2000000
            && Number(packet.values[2]) === 2)
        check(!!packet, label + ' RUN host broadcasts actual piece coordinates')
        return (Number(packet.values[3]) >>> 19) & 15
      }
      if (!solo && host === 1) {
        for (const [control, direction] of [['phpright', 1], ['phpleft', -1]]) {
          const hit = findHit(1, control)
          check(!!hit, label + ' RUN mobile ' + control + ' exists')
          const x = hit.box.left + hit.box.width / 2
          const y = hit.box.bottom + hit.box.height / 2
          const beforeX = pieceX()
          clients[1].playPointer('move', x, y, { observe:false })
          clients[1].playPointer('down', x, y, { observe:false }); step(2)
          clients[1].playPointer('up', x, y, { observe:false }); step(4)
          const releasedX = pieceX()
          check(releasedX === beforeX + direction,
            label + ' RUN mobile ' + control + ' moves exactly one column (' + beforeX + '→' + releasedX + ')')
          step(25)
          const afterReleaseX = pieceX()
          check(afterReleaseX === releasedX,
            label + ' RUN mobile ' + control + ' release stops horizontal movement (' + releasedX + '→' + afterReleaseX + ')')
          let frames = 0
          while (!converged() && frames++ < 30) step(1)
          check(converged(), label + ' RUN mobile ' + control + ' peer renders actual movement')
        }
      }
      if (!solo && host === 0) {
        // 旋转手在 RUN 常态只能旋转/存取/技能，不能左右移动共操方块。
        const beforeX = pieceX()
        clickTouch(1, 'phpright')
        step(10)
        check(pieceX() === beforeX, label + ' RUN rotation hand cannot move shared piece')
      }
      // State broadcasts run every 0.1 seconds while gravity continues independently.
      let framesToConverge = 0
      while (!converged() && framesToConverge < 30) { step(1); framesToConverge++ }
      check(converged(), label + ' formal run renders peer state within thirty frames')
      check(clients.every(client => !client.playGet().mountError), label + ' no startup error')
      check(clients.every(client => !client.playGet().logs.some(row => /ui fail|lua-error/.test(row.text))),
        label + ' no UI or Lua errors')
      console.log('PASS', label)
    } catch (error) {
      failures.push(label + ': ' + error.message)
      console.error('FAIL', failures.at(-1))
    } finally { for (const client of clients) client.playStop() }
  }
}
console.log(`mp-entry-sync: ${assertions} assertions passed, ${failures.length} scenarios failed`)
assert.equal(failures.length, 0, failures.join('\n'))
