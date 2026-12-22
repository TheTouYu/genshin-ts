// The editor rejected 1403 roots (3054/3000). Neither IR nor the CLI extrapolation is a game count.
import assert from 'node:assert/strict'
import { existsSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import ts from 'typescript'

const dir = process.argv[2] || fileURLToPath(new URL('../dist', import.meta.url))
const src = fileURLToPath(new URL('../src', import.meta.url))
const errors = []
for (const name of ['graph', 'run', 'tick', 'shared/room', 'shared/fields']) {
  const path = join(src, name + '.ts')
  if (!existsSync(path)) { errors.push(`missing ${path}`); continue }
  const file = ts.createSourceFile(path, readFileSync(path, 'utf8'), ts.ScriptTarget.Latest)
  for (const d of file.parseDiagnostics) {
    const line = file.getLineAndCharacterOfPosition(d.start).line + 1
    errors.push(`${name}:${line} TS${d.code} ${d.messageText}`)
  }
  if (name.startsWith('shared/')) continue
  const ir = join(dir, name + '.json')
  if (!existsSync(ir)) { errors.push(`missing ${ir}`); continue }
  const [graph] = JSON.parse(readFileSync(ir, 'utf8'))
  const n = graph.nodes.length
  console.log(`${graph.graph.name}: ${n} roots, ${graph.variables.length} graph variables`)
  if (n > 900) errors.push(`${name}: ${n} roots > 900 (v14 structural guard)`)
  if (graph.variables.length > 100) errors.push(`${name}: more than 100 variables`)
  const send = graph.nodes.find(x => x.type === 'send_signal_to_client_script' && x.args[4]?.value === 60)
  if (!send) {
    if (name === 'tick') errors.push('tick: missing snapshot')
    continue
  }
  const loop = graph.nodes.find(x => x.id === send.args[1].value.node_id)
  const done = loop?.next?.find(e => e.source_index === 1)
  if (loop?.type !== 'list_iteration_loop' || !done) {
    errors.push(`${name}: snapshot loop ${loop?.id} has no completion edge`)
    continue
  }
  const byId = new Map(graph.nodes.map(x => [x.id, x]))
  let tail = byId.get(done.node_id)
  for (const field of ['tr14_oRMask', 'tr14_oIMask', 'tr14_oEMask', 'lastOnlineMask', 'room-tick']) {
    const shared = field.startsWith('tr14_')
    const type = shared ? 'set_custom_variable' : field === 'room-tick' ? 'print_string' : 'set_node_graph_variable'
    if (tail?.type !== type || tail.args[Number(shared)]?.value !== field || (shared && tail.args[2]?.value !== 0)) {
      errors.push(`${name}: expected ${field} after broadcast, got #${tail?.id}`)
      break
    }
    const next = tail.next?.[0]
    tail = byId.get(next?.node_id ?? next)
  }
  // All three words must be materialized exactly once outside the player loop.
  const words = []
  while (tail?.type === 'set_local_variable' && words.length < 3) {
    words.push(tail.args[0].value.node_id)
    const next = tail.next?.[0]
    tail = byId.get(next?.node_id ?? next)
  }
  assert.equal(new Set(words).size, 3, 'three distinct words after room-tick')
  assert.equal(tail?.type, 'list_iteration_loop', 'missing player bridge after room-tick')
  const loopId = tail.id
  tail = byId.get(tail.next.find(e => e.source_index === 0)?.node_id)
  for (const [i, field] of ['state', 'seats', 'seats_hi', 'me'].entries()) {
    assert.equal(tail?.type, 'set_custom_variable')
    assert.equal(tail.args[0].value.node_id, loopId)
    assert.equal(tail.args[1].value, 'tetris_lobby_' + field)
    if (i < 3) assert.equal(tail.args[2].value.node_id, words[i])
    const next = tail.next?.[0]
    tail = byId.get(next?.node_id ?? next)
  }
  assert.equal(tail, undefined, 'no second bridge pass')
}
assert.equal(errors.length, 0, errors.join('\n'))
