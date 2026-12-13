// Run two real main.lua instances through their registered signal handlers and rendered cells.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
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

for (const { solo, host } of [{ solo: false, host: 0 }, { solo: false, host: 1 }, { solo: true, host: 1 }]) {
  for (const early of [false, true]) {
    const label = `${solo ? 'solo' : `coop host=${host === 0 ? 'PC' : 'mobile'}`} ${early ? 'early' : 'normal'} boot`
    const clients = [createStudio(save, { workspacePath: root }), createStudio(save, { workspacePath: root })]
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
    const key = (i, name) => {
      clients[i].playKey(name + 'Down', { observe:false }); step(1)
      clients[i].playKey(name + 'Up', { observe:false }); step(15)
    }
    try {
      for (const [i, client] of clients.entries()) client.playStart({ canvasId: i ? 'mobile-16-9' : 'pc-16-9' })
      step(early ? 20 : 60)
      setStage(5); step(90)
      check(cells(0).length === 200 && cells(1).length === 200, label + ' renders both boards')
      check(converged(), label + ' initial gate state converges')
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
      const flatten = nodes => nodes.flatMap(node => [node, ...flatten(node.children || [])])
      const touch = (clientIndex, control) => {
        const tree = clients[clientIndex].playGet({ inspect:true }).tree
        const hit = flatten(tree).find(node => node.name === control)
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
      touch(1, 'phpleft')
      touch(1, 'phpright')
      if (!solo) {
        const beforeRotate = signature(host)
        key(1-host, 'KeyboardMoveForwardKey')
        check(signature(host) !== beforeRotate && converged(), label + ' mirror rotation request renders on both')
      }
      if (!solo) {
        const ready = client => {
          const tree = client.playGet({ inspect:true }).tree
          const button = flatten(tree).find(node => node.name === 'win.gate.mpPlayHit')
          check(!!button, label + ' prepare hit target exists')
          const x = button.box.left + button.box.width / 2
          const y = button.box.bottom + button.box.height / 2
          client.playPointer('move', x, y, { observe:false })
          client.playPointer('down', x, y, { observe:false })
          step(1)
          client.playPointer('up', x, y, { observe:false })
          step(8)
          check(client.playGet().logs.some(row => /mp gate ready request sent/.test(row.text)),
            label + ' prepare request sent')
        }
        ready(clients[0]); ready(clients[1])
        // 服务端收到两人的 READY 后才会把 PLAY 闸推进 RUN。这里保持真实两端点击，
        // 再用已有 stage 注入夹具推进服务端帧，避免把服务端图仿真冒充成入口测试。
        setStage(6); step(20)
        check(clients.every(client => client.playGet().logs.some(row => /mp (host|mirror) start/.test(row.text))),
          label + ' both clients enter RUN after prepare')
      }
      if (solo) { setStage(6); step(20) }
      const moveCount = () => clients[host].playGet().logs.filter(row => /^move x=/.test(row.text)).length
      const beforeRunMove = moveCount()
      key(host, 'KeyboardCraftspersonKey38')
      check(moveCount() > beforeRunMove, label + ' formal run key moves local piece')
      if (!solo) {
        const pieceX = () => {
          const packet = clients[host].playGet().server.inbound.findLast(packet =>
            packet.name === 'tetris_mp_msg' && Number(packet.values[2]) === 2
              && Number(packet.values[1]) >= 2000000)
          check(!!packet, label + ' RUN host broadcasts actual piece coordinates')
          return (Number(packet.values[3]) >>> 19) & 15
        }
        for (const [control, direction] of [['phpright', 1], ['phpleft', -1]]) {
          const hit = flatten(clients[1].playGet({ inspect:true }).tree).find(node => node.name === control)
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
          while (!converged() && frames++ < 10) step(1)
          check(converged(), label + ' RUN mobile ' + control + ' peer renders actual movement')
        }
      }
      // State broadcasts run every 0.1 seconds while gravity continues independently.
      let framesToConverge = 0
      while (!converged() && framesToConverge < 10) { step(1); framesToConverge++ }
      check(converged(), label + ' formal run renders peer state within ten frames')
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
