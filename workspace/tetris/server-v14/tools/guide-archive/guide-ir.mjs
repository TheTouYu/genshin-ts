import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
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
// Retain the original editor layout and previous graph nodes verbatim. Only append
// the false edge of branch #19 and the new nodes, laid out below the original graph.
function appendBranch(before, after) {
  const decode = (x) => proto.nodeGraphMessage.decode(readFieldBytes(x.value, 1))
  const oldGraph = decode(before),
    newGraph = decode(after)
  assert.equal(
    oldGraph.nodes.length,
    original.nodes.length,
    'already installed or wrong graph baseline'
  )
  assert.equal(newGraph.nodes.length, ir.nodes.length)
  const idx = (x) => Number(x.nodeIndex)
  const oldById = new Map(oldGraph.nodes.map((n) => [idx(n), n]))
  for (const n of newGraph.nodes.filter((x) => idx(x) <= original.nodes.length)) {
    const prior = oldById.get(idx(n))
    assert.equal(prior?.genericId?.nodeId, n.genericId.nodeId, 'mismatched node ' + idx(n))
  }
  const oldBranch = oldById.get(19)
  const outputs = oldBranch.pins.filter((p) => Number(p.i1.kind) === 2)
  assert.equal(outputs.length, 1)
  assert.equal(Number(outputs[0].connects[0].id), 33)
  assert.equal(Number(oldBranch.pins.find((p) => Number(p.i1.kind) === 3).connects[0].id), 18)
  const prior = parse(readFieldBytes(before.value, 1)),
    newFields = parse(readFieldBytes(after.value, 1))
  const nodeIndex = (x) => parse(x.value).find((a) => a.number === 1).value
  const node19 = (items) => items.find((x) => x.number === 3 && nodeIndex(x) === 19)
  const oldNode = node19(prior),
    oldFields = parse(oldNode.value)
  const pinType = proto.root.lookupType('NodePin')
  const extra = parse(node19(newFields).value)
    .filter((x) => x.number === 4)
    .find((x) => {
      const pin = pinType.decode(x.value)
      return (
        Number(pin.i1.kind) === 2 &&
        Number(pin.i1.index) === 1 &&
        Number(pin.connects[0].id) === entry
      )
    })
  assert(extra)
  oldFields.splice(oldFields.findIndex((x) => x.number === 4) + 1, 0, extra)
  oldNode.value = emit(oldFields)
  const added = newFields.filter((x) => x.number === 3 && nodeIndex(x) > original.nodes.length)
  assert.equal(added.length, ir.nodes.length - original.nodes.length)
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
const updated = appendBranch(findRun(archive), findRun(injected))
const root = parse(body(archive))
const onlyGraph = parts(archive).map((x) => (isRun(x) ? updated : x))
root.find((x) => x.number === 10).value = emit(onlyGraph)
const built = Buffer.from(rebuildGil(archive, emit(root)))
const unchanged = (b) => sha(emit(parts(b).filter((x) => !isRun(x))))
assert.equal(unchanged(archive), unchanged(built))
assert.equal(sha(findRun(built).value), sha(updated.value))
assert.equal(sha(archive), sha(read(input)))
fs.writeFileSync(result, built, { flag: 'wx' })
for (const file of ['graph.json', 'graph.gia', 'tick.json', 'tick.gia'])
  fs.copyFileSync(path.join(base, file), path.join(work, file))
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
  prev: original.nodes.length,
  total: nodes.length,
  sourceSha: sha(archive),
  candidateSha: sha(built),
  giaSha: sha(gia),
  canonicalInjection: sha(built) === sha(injected)
}
fs.writeFileSync(path.join(work, 'report.json'), JSON.stringify(report, null, 2))
console.log(JSON.stringify(report, null, 2))
