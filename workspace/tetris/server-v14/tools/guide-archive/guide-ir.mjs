import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import {addMusic} from './music-ir.mjs'
import { fileURLToPath } from 'node:url'

import { readRegisteredSignalsFromGil } from '../../../../../dist/src/cli/gil_signals.js'
import { readStructDefs, rebuildGil } from '../../../../../dist/src/cli/gil_structs.js'
import {
  emitWireMessage as emit,
  parseWireMessage as parse
} from '../../../../../dist/src/cli/static_assembly/wire.js'
import { writeGiaFromIrJsonFile } from '../../../../../dist/src/compiler/ir_to_gia_transform/shared.js'
import { createSignalRegistry } from '../../../../../dist/src/compiler/signal_registry.js'
import { readFieldBytes, readFieldMessages } from '../../../../../dist/src/injector/binary.js'
import { injectGilBytes } from '../../../../../dist/src/injector/index.js'
import { loadGiaProto } from '../../../../../dist/src/injector/proto.js'
import { decode_gia_file } from '../../../../../dist/src/thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/decode.js'

const here = path.dirname(fileURLToPath(import.meta.url))
const scratch = path.resolve(here, '../../../.scratch')
const sha = (x) => createHash('sha256').update(x).digest('hex')
const read = (x) => fs.readFileSync(x)
const input = path.resolve(process.argv[2]),
  base = path.resolve(process.argv[3] || path.join(scratch, 'v1000-release'))
assert(
  fs.realpathSync
    .native(input)
    .toLowerCase()
    .startsWith(scratch.toLowerCase() + path.sep),
  'scratch only'
)
const work = fs.mkdtempSync(path.join(scratch, 'guide-ir-'))
const irPath = path.join(work, 'run.json'),
  giaPath = path.join(work, 'run.gia'),
  result = path.join(work, '1073741834.gil')
console.log('build', work)
const archive = read(input),
  defs = readStructDefs(archive).filter((x) => x.name === 'guide' && x.archived)
assert.equal(defs.length, 1)
const structId = defs[0].id,
  chip = '1_chip_1',
  keys = ['flags', 'found', 'read', 'order'],
  limits = [32, 2 ** 29, 2 ** 29, 2 ** 25]
assert.deepEqual(
  defs[0].members.map((x) => x.name),
  keys
)
const proto = loadGiaProto(),
  defType = proto.root.lookupType('CompositeDef')
const body = (b) => b.subarray(20, -4),
  section = (b) => readFieldBytes(body(b), 10)
const calls = readFieldMessages(section(archive), 2).map((w) =>
  defType.decode(readFieldBytes(w, 1))
)
const iface = (kind) => {
  const ds = calls.filter(
    (d) => Number(d.id?.genericId?.type) === 20000 && Number(d.type?.[kind]?.id) === structId
  )
  assert.equal(ds.length, 1)
  const d = ds[0]
  const field = (x) => {
    const type = { 3: 'int', 25: 'struct' }[Number(x.type?.type1 ?? x.type?.type2)]
    assert(type)
    if (type === 'struct') assert.equal(Number(x.type.valueId.id), structId)
    return {
      name: x.name,
      visible: x.visible !== false,
      index: Number(x.index?.index ?? 0),
      type,
      pinIndex: Number(x.pinIndex),
      ...(type === 'struct' ? { structId } : {})
    }
  }
  return {
    name: d.name,
    id: Number(d.id.genericId.id),
    kind,
    type: 'composite',
    structId,
    inflows: [],
    outflows: [],
    inputs: d.inputs.map(field),
    outputs: d.outputs.map(field),
    implNodes: [],
    implEdges: {},
    compositePins: []
  }
}
const asm = iface('assemble'),
  split = iface('split')
for (const side of [asm.inputs, split.outputs])
  assert.deepEqual(
    side.map((x) => [x.name, x.type, x.index]),
    keys.map((k, i) => [k, 'int', i])
  )
const [ir] = JSON.parse(read(path.join(base, 'run.json')))
assert.equal(
  sha(read(path.join(base, 'run.json'))),
  'a351a0d7e6ca0abe53c0a1ae8a88ad374f85ebbc5a792340794e3835dfe0f532',
  'requires the verified 348-node release. Check byte order and baseline before rebasing.'
)
assert(!ir.compositeDefs?.length)
assert.equal(ir.graph.id, 1073741826)
const original = structuredClone(ir)
ir.compositeDefs = [asm, split]
const lookup = (id) => ir.nodes.find((n) => n.id === id),
  msg = 'tetris_mp_msg'
assert.equal(lookup(1).args[0].value, msg)
assert.equal(lookup(6).type, 'logical_and_operation')
assert.equal(lookup(9).type, 'query_entity_by_guid')
assert.equal(lookup(10).type, 'query_if_entity_is_on_the_field')
assert.equal(lookup(18).type, 'less_than_or_equal_to')
assert.equal(lookup(18).args[1].value, 54)
assert.deepEqual(lookup(19).next, [{ node_id: 33, source_index: 0 }])
let nid = Math.max(...ir.nodes.map((n) => n.id))
const add = (type, args, other = {}) => {
  const n = { id: ++nid, type, args, ...other }
  ir.nodes.push(n)
  return n.id
}
const c = (node_id, index = 0, type = 'int') => ({
  type: 'conn',
  value: { node_id, index, type, ...(type.startsWith('struct') ? { structId } : {}) }
})
const b = (id) => c(id, 0, 'bool'),
  int = (value) => ({ type: 'int', value }),
  str = (value) => ({ type: 'str', value })
const ifElse = (test, yes, no) =>
  add('double_branch', [b(test)], {
    next: [yes, no].flatMap((node_id, source_index) => (node_id ? [{ node_id, source_index }] : []))
  })
const bit = (type, x, y) => c(add(type, [x, y]))
const fold = (xs) =>
  xs.length === 1
    ? xs[0]
    : add('logical_and_operation', [
        b(fold(xs.slice(0, xs.length >> 1))),
        b(fold(xs.slice(xs.length >> 1)))
      ])
const pid = c(1, 3),
  seq = c(1, 4),
  kind = c(1, 5),
  args = keys.map((_, i) => c(1, 6 + i)),
  entity = c(9, 0, 'entity')
function loadFields(count = 4) {
  const list = add('get_custom_variable', [entity, str(chip)], {
    structOutput: { structId, kind: 'struct_list' }
  })
  const item = add('get_corresponding_value_from_list', [c(list, 0, 'struct_list'), int(0)])
  const unpack = add('__composite_call__', [int(split.id), c(item, 0, 'struct')])
  return limits.slice(0, count).map((v, i) => bit('bitwise_and', c(unpack, i), int(v - 1)))
}
const isRead = add('equal', [kind, int(55)]),
  isWrite = add('equal', [kind, int(56)])
const supported = add('logical_or_operation', [b(isRead), b(isWrite)])
const valid = fold(
  args.flatMap((x, i) => [
    add('greater_than_or_equal_to', [x, int(0)]),
    add('less_than', [x, int(limits[i])])
  ])
)
const old = loadFields(3)
const next = args.map((x, i) => ({
  ...(i === 3 ? x : bit('bitwise_or', old[i], x)),
  compositeInputIndex: i
}))
const assemble = add('__composite_call__', [int(asm.id), ...next])
const list = add('assembly_list', [c(assemble, 0, 'struct')])
const reply = add('send_signal_to_client_script', [
  str(msg),
  entity,
  pid,
  seq,
  int(71),
  ...loadFields(),
  pid,
  kind,
  int(0)
])
const save = add(
  'set_custom_variable',
  [entity, str(chip), c(list, 0, 'struct_list'), { type: 'bool', value: false }],
  { next: [reply] }
)
const choose = ifElse(isWrite, ifElse(valid, save), reply)
const first = add('__composite_call__', [
  int(asm.id),
  ...keys.map((_, i) => ({ ...int(0), compositeInputIndex: i }))
])
const initial = add('assembly_list', [c(first, 0, 'struct')])
const init = add(
  'set_custom_variable',
  [entity, str(chip), c(initial, 0, 'struct_list'), { type: 'bool', value: false }],
  { next: [choose] }
)
const length = add('get_list_length', [c(367, 0, 'struct_list')])
const nonempty = add('greater_than', [c(length), int(0)])
const entry = ifElse(supported, ifElse(6, ifElse(10, ifElse(nonempty, choose, init))))
lookup(19).next.push({ node_id: entry, source_index: 1 })
// Upgrade an installed 397-node relay without rebuilding its other branches.
// Keep #370 at 31. The old tutorial bits are monotone, but the upper bits
// hold replaceable balances. OR-ing the old high bits would refund purchases.
const resume = process.argv.includes('--resume')
const profile = resume || process.argv.includes('--profile')
const existing = structuredClone(ir)
const limitsByNode = new Map([[353, 32], [359, 2 ** 25], [381, 31], [384, 2 ** 25 - 1]])
if (profile) {
  for (const [id, limit] of limitsByNode) {
    const node = lookup(id)
    assert.equal(node.args[1].value, limit)
    node.args[1].value = 2 ** 30 - Number(node.type === 'bitwise_and')
  }
  assert.equal(lookup(370).args[1].value,31)
  if (resume) {
    // A 31-bit wire word has an inclusive upper bound. Replace (never OR)
    // the twelve music bits on every save. Preserve all permanent progress.
    for(const id of [353,355,357,359]){
      assert.equal(lookup(id).type,'less_than')
      lookup(id).type='less_than_or_equal_to'
      lookup(id).args[1]=int(0x7fffffff)
    }
    for(const id of [381,382,383,384]) lookup(id).args[1]=int(0x7fffffff)
    lookup(371).args[1]=int(0x1ffff81f)
    assert.equal(lookup(372).args[1].value,0x1fffffff)
  }
  addMusic(ir)
}
assert(ir.nodes.length < 2000)
for (const n of original.nodes) if (n.id !== 19) assert.deepEqual(lookup(n.id), n)
fs.writeFileSync(irPath, JSON.stringify([ir], null, 2))
const signalRegistry = createSignalRegistry(readRegisteredSignalsFromGil(input))
const tmpIr = path.join(work, 'compiler.json')
const tmp = structuredClone(ir)
tmp.nodes.find((n) => n.id === length).args = [c(12, 0, 'entity_list')]
fs.writeFileSync(tmpIr, JSON.stringify([tmp]))
writeGiaFromIrJsonFile(tmpIr, giaPath, { signalRegistry })
// Editor samples for these native specializations have usingStruct instead of concreteId.
// The generic emitter still attaches an incompatible non-struct concreteId.
const genericGia = read(giaPath)
fs.writeFileSync(path.join(work, 'run.compiler.gia'), genericGia)
let patched = 0
function fix(data, route) {
  const fields = parse(data)
  if (route.length) {
    for (const x of fields) if (x.number === route[0]) x.value = fix(x.value, route.slice(1))
  } else if (fields.find((x) => x.number === 1)?.value === length) {
    const t = proto.root.lookupType('GraphNode')
    const node = t.decode(data)
    const s = proto.rootMessage
      .decode(body(genericGia))
      .graph.graph.inner.graph.nodes.find((n) => n.nodeIndex === 368)
    assert.equal(node.genericId.nodeId, 142)
    node.pins = node.pins.filter((p) => p.i1.kind !== 3)
    node.pins.unshift(s.pins.find((p) => p.i1.kind === 3 && p.i1.index === 0))
    node.usingStruct = s.usingStruct
    node.usingStruct[0].source.id = 142
    node.concreteId = null
    return t.encode(node).finish()
  } else if (fields.some((x) => x.number === 10)) {
    const node = proto.root.lookupType('GraphNode').decode(data)
    assert([22, 50, 128, 169].includes(Number(node.genericId.nodeId)))
    assert.equal(Number(node.usingStruct[0].structId.structId), structId)
    patched++
    return emit(fields.filter((x) => x.number !== 3))
  }
  return emit(fields)
}
const gia = Buffer.from(rebuildGil(genericGia, fix(body(genericGia), [1, 13, 1, 1, 3])))
assert.equal(patched, 8)
fs.writeFileSync(giaPath, gia)
const nodes = decode_gia_file(giaPath).graph.graph.inner.graph.nodes
assert.equal(nodes.length, ir.nodes.length)
const injected = Buffer.from(
  injectGilBytes({
    gilBytes: archive,
    giaBytes: gia,
    targetId: ir.graph.id,
    skipNonEmptyCheck: true
  }).bytes
)
const parts = (b) => parse(section(b))
const isRun = (x) =>
  x.number === 1 &&
  Number(proto.nodeGraphMessage.decode(readFieldBytes(x.value, 1)).id?.id) === ir.graph.id
const findRun = (b) => {
  const xs = parts(b).filter(isRun)
  assert.equal(xs.length, 1)
  return xs[0]
}
// Retain the original editor layout. Append at #19 for the guide, #397 for
// music. Only the four field bounds above change on the installed guide.
function appendBranch(before, after) {
  const count = profile ? existing.nodes.length : original.nodes.length
  const fork = profile ? 397 : 19
  const dest = profile ? lookup(397).next[1].node_id : entry
  const decode = (x) => proto.nodeGraphMessage.decode(readFieldBytes(x.value, 1))
  const oldGraph = decode(before),
    newGraph = decode(after)
  assert.equal(
    oldGraph.nodes.length,
    count,
    'already installed or wrong graph baseline'
  )
  assert.equal(newGraph.nodes.length, ir.nodes.length)
  const idx = (x) => Number(x.nodeIndex)
  const oldById = new Map(oldGraph.nodes.map((n) => [idx(n), n]))
  for (const n of newGraph.nodes.filter((x) => idx(x) <= count)) {
    const prior = oldById.get(idx(n))
    assert.equal(prior?.genericId?.nodeId, n.genericId.nodeId, 'mismatched node ' + idx(n))
  }
  const oldBranch = oldById.get(fork)
  const outputs = oldBranch.pins.filter((p) => Number(p.i1.kind) === 2)
  assert.equal(outputs.length, 1)
  assert.equal(Number(outputs[0].connects[0].id), profile ? 396 : 33)
  assert.equal(Number(oldBranch.pins.find((p) => Number(p.i1.kind) === 3).connects[0].id), profile ? 351 : 18)
  const prior = parse(readFieldBytes(before.value, 1)),
    newFields = parse(readFieldBytes(after.value, 1))
  const nodeIndex = (x) => parse(x.value).find((a) => a.number === 1).value
  const record = (items,id) => items.find((x) => x.number === 3 && nodeIndex(x) === id)
  const oldNode = record(prior,fork),
    oldFields = parse(oldNode.value)
  const pinType = proto.root.lookupType('NodePin')
  if(profile) for(const [id,expected] of limitsByNode) {
    const target=record(prior,id), parts=parse(target.value)
    function bound(fields) {
      const matches=fields.filter(p=>{
        if(p.number!==4) return false
        const pin=pinType.decode(p.value)
        return Number(pin.i1.kind)===3 && Number(pin.i1.index)===1
      })
      assert.equal(matches.length,1)
      return matches[0]
    }
    const before=bound(parts), after=bound(parse(record(newFields,id).value))
    function number(field) {
      const val=pinType.decode(field.value).value
      return Number((val.bConcreteValue?.value ?? val).bInt.val)
    }
    assert.equal(number(before),expected)
    assert.equal(number(after),lookup(id).args[1].value)
    before.value=after.value
    target.value=emit(parts)
  }
  const extra = parse(record(newFields,fork).value)
    .filter((x) => x.number === 4)
    .find((x) => {
      const pin = pinType.decode(x.value)
      return (
        Number(pin.i1.kind) === 2 &&
        Number(pin.i1.index) === 1 &&
        Number(pin.connects[0].id) === dest
      )
    })
  assert(extra)
  oldFields.splice(oldFields.findIndex((x) => x.number === 4) + 1, 0, extra)
  oldNode.value = emit(oldFields)
  const added = newFields.filter((x) => x.number === 3 && nodeIndex(x) > count)
  assert.equal(added.length, ir.nodes.length - count)
  const offset = Math.max(...oldGraph.nodes.map((n) => n.y)) + 400
  for (const record of added) {
    const fields = parse(record.value)
    const y = fields.find((x) => x.number === 6)
    if (y) {
      const bytes = Buffer.from(y.value)
      bytes.writeFloatLE(bytes.readFloatLE(0) + offset, 0)
      y.value = bytes
    }
    record.value = emit(fields)
  }
  prior.splice(prior.findLastIndex((x) => x.number === 3) + 1, 0, ...added)
  const wrapper = parse(before.value)
  wrapper.find((x) => x.number === 1).value = emit(prior)
  const out = { ...before, value: emit(wrapper) }
  assert.equal(decode(out).nodes.length, ir.nodes.length)
  return out
}
// Replace only the installed profile/music tail. All previous nodes keep their
// editor layout, variables and other wire fields. #19 already points to #397.
function replaceTail(before,after) {
  assert.equal(sha(before.value),'d27c3f15a8c32179716ca7b50412b736f05b52235b40fcad2187454ffb2bd35b',
    'requires the verified v10.17 B record')
  const wrap=parse(before.value), graph=wrap.find(x=>x.number===1)
  const index=x=>x.number===3 ? parse(x.value).find(f=>f.number===1)?.value : 0
  const fields=parse(graph.value)
  const keep=fields.filter(x=>index(x)<=348)
  assert.equal(fields.length-keep.length,430-348)
  const extra=parse(readFieldBytes(after.value,1)).filter(x=>index(x)>348)
  assert.equal(extra.length,ir.nodes.length-348)
  const floor=Math.max(...proto.nodeGraphMessage.decode(graph.value).nodes.filter(n=>n.nodeIndex<=348).map(n=>n.y))
  for(const x of extra){
    const node=parse(x.value), y=node.find(f=>f.number===6)
    if(y){
      y.value=Buffer.from(y.value)
      y.value.writeFloatLE(y.value.readFloatLE(0)+floor+400)
      x.value=emit(node)
    }
  }
  keep.splice(keep.findLastIndex(x=>x.number===3)+1,0,...extra)
  graph.value=emit(keep)
  return {...before,value:emit(wrap)}
}
const updated = (resume ? replaceTail : appendBranch)(findRun(archive), findRun(injected))
const root = parse(body(archive))
const onlyGraph = parts(archive).map((x) => (isRun(x) ? updated : x))
root.find((x) => x.number === 10).value = emit(onlyGraph)
const built = Buffer.from(rebuildGil(archive, emit(root)))
const unchanged = (b) => sha(emit(parts(b).filter((x) => !isRun(x))))
assert.equal(unchanged(archive), unchanged(built))
assert.equal(sha(findRun(built).value), sha(updated.value))
assert.equal(sha(archive), sha(read(input)))
fs.writeFileSync(result, built, { flag: 'wx' })
// An early-exit candidate ships its own clock. Never verify a new C against
// the historical tick copied from the compiler baseline.
const clock = profile && fs.existsSync(path.join(path.dirname(input), 'tick.json'))
  ? path.dirname(input) : base
for (const file of ['graph.json', 'graph.gia', 'tick.json', 'tick.gia'])
  fs.copyFileSync(path.join(file.startsWith('tick.') ? clock : base, file), path.join(work, file))
const report = {
  base,
  input,
  irPath,
  giaPath,
  result,
  structId,
  chip,
  asm: asm.id,
  split: split.id,
  entry,
  choose,
  save,
  reply,
  prev: resume ? 430 : profile ? existing.nodes.length : original.nodes.length,
  total: nodes.length,
  sourceSha: sha(archive),
  candidateSha: sha(built),
  giaSha: sha(gia),
  canonicalInjection: sha(built) === sha(injected)
}
fs.writeFileSync(path.join(work, 'report.json'), JSON.stringify(report, null, 2))
console.log(JSON.stringify(report, null, 2))
