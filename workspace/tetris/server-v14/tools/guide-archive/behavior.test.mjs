// A deterministic interpreter of the guide branch of the *generated* relay IR.
// This does not emulate the official server, its storage lifecycle or the network.

import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'

const [ir] = JSON.parse(fs.readFileSync(path.resolve(process.argv[2], 'run.json'), 'utf8'))
const nodes = new Map(ir.nodes.map((n) => [n.id, n]))
const defs = new Map(ir.compositeDefs.map((n) => [n.id, n]))
const online = new Set([1, 2, 16]),
  saved = new Map()
let checks = 0
function call(from, kind, fields = [0, 0, 0, 0]) {
  const seq = 17
  const signal = [null, null, null, from, seq, kind, ...fields, 0, 0, 0]
  const output = []
  const arg = (a) => (a.type === 'conn' ? value(a.value.node_id, a.value.index) : a.value)
  function value(id, pin) {
    if (id === 1) return signal[pin]
    const n = nodes.get(id)
    const args = n.args.map(arg)
    const [x, y] = args
    switch (n.type) {
      case 'less_than':
        return x < y
      case 'less_than_or_equal_to':
        return x <= y
      case 'greater_than':
        return x > y
      case 'greater_than_or_equal_to':
        return x >= y
      case 'logical_and_operation':
        return x && y
      case 'logical_or_operation':
        return x || y
      case 'equal':
        return x === y
      case 'bitwise_or':
        return x | y
      case 'bitwise_and':
        return x & y
      case 'get_player_guid_by_player_id':
        assert(x >= 1 && x <= 16, 'queried a player outside room range')
        return x + 1000
      case 'query_entity_by_guid':
        return x - 1000
      case 'query_if_entity_is_on_the_field':
        return online.has(x)
      case 'get_custom_variable':
        assert.equal(x, from)
        assert(online.has(x))
        assert.equal(y, '1_chip_1')
        return saved.get(x) ?? []
      case 'get_list_length':
        return x.length
      case 'get_corresponding_value_from_list':
        return x[y]
      case '__composite_call__':
        if (defs.get(x).kind === 'split') return y[pin]
        assert.equal(defs.get(x).kind, 'assemble')
        return args.slice(1)
      case 'assembly_list':
        return args
      default:
        throw new Error('unsupported read ' + n.type)
    }
  }
  let id = 19,
    steps = 0,
    writes = 0
  while (id && id !== 33) {
    assert(++steps < 16, 'unexpected cycle')
    const n = nodes.get(id)
    const args = n.args.map(arg)
    let port = 0
    switch (n.type) {
      case 'double_branch':
        port = args[0] ? 0 : 1
        break
      case 'set_custom_variable':
        assert.equal(args[0], from)
        assert(online.has(from))
        assert.equal(args[1], '1_chip_1')
        assert.equal(args[2].length, 1)
        assert.equal(args[2][0].length, 4)
        assert.equal(args[3], false)
        saved.set(from, args[2])
        if (n.id === 386) writes++
        break
      case 'send_signal_to_client_script':
        assert.deepEqual(args.slice(0, 5), ['tetris_mp_msg', from, from, seq, 71])
        assert.deepEqual(args.slice(9), [from, kind, 0])
        output.push(args.slice(5, 9))
        break
      default:
        throw new Error('unsupported exec ' + n.type)
    }
    const next = n.next?.find((e) => (e.source_index ?? 0) === port)
    id = next?.node_id ?? next
  }
  checks++
  assert.equal(id === 33, kind <= 54, 'relay path changed')
  assert.equal(writes, kind === 56 && output.length === 1 ? 1 : 0)
  assert(output.length <= 1)
  return output[0]
}
const profiles=ir.nodes.length>397, resume=nodes.get(353).type==='less_than_or_equal_to'
const zero = [0, 0, 0, 0],
  max = resume ? Array(4).fill(0x7fffffff) : [profiles?2**30-1:31, 2 ** 29 - 1, 2 ** 29 - 1, 2 ** (profiles?30:25) - 1]
for (let k = 0; k <= 80; k++) if (![55, 56].includes(k)&&!(profiles&&k===57)) assert.equal(call(1, k), undefined)
for (const invalid of [-1, 0, 3, 15, 17, 255])
  for (const k of [55, 56]) assert.equal(call(invalid, k), undefined)
for (const p of online) assert.deepEqual(call(p, 55), zero)
assert.equal(saved.size, 3)
assert.deepEqual(call(1, 56, [1, 5, 4, 123]), [1, 5, 4, 123])
assert.deepEqual(call(1, 56, [2, 2, 1, 72]), [3, 7, 5, 72])
assert.deepEqual(call(1, 55), [3, 7, 5, 72])
assert.deepEqual(call(2, 55), zero)
assert.deepEqual(call(16, 56, max), max)
for (const i of max.keys())
  for (const n of [-1, max[i] + 1]) {
    const v = zero.slice()
    v[i] = n
    assert.equal(call(1, 56, v), undefined)
    assert.deepEqual(call(1, 55), [3, 7, 5, 72])
  }
saved.set(2, [[-1, -1, -1, -1]])
assert.deepEqual(call(2, 55), max)
assert.deepEqual(call(2, 56, zero), [31,resume?0x1ffff81f:max[1],0x1fffffff,0])
if(resume){
  const song=[0x40000001,0x60000030,0x60000004,0x40000000]
  assert.deepEqual(call(1,56,song),[song[0]+2,song[1]+7,song[2]+1,song[3]])
  assert.deepEqual(call(1,55),[song[0]+2,song[1]+7,song[2]+1,song[3]])
  assert.deepEqual(call(1,56,[0,2<<5,0,0]),[3,87,5,0])
  assert.deepEqual(call(16,55),max)
}
if(profiles){
  saved.set(1,[[1,1<<11,0,12]])
  const full=[3200,16,1,12]
  assert.deepEqual(call(1,56,full),[3201,2064,1,12])
  const spent=[0,17,0,(1<<27)+(1<<20)+1]
  assert.deepEqual(call(1,56,spent),[1,2065,1,spent[3]])
  assert.deepEqual(call(1,55),[1,2065,1,spent[3]])
}
console.log(
  'Guide IR branch passed',
  checks,
  'calls across reads, writes, masks, rejected inputs, player isolation and old message routes'
)
