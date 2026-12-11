// @ts-nocheck
/**
 * struct-graph — 结构体节点图生成 + 注入工具（2026-12-09，feat/struct-dsl-api）
 *
 * 目标：给定一张**已有物化结构体定义**的地图，生成并（可选）注入一张服务端实体图：
 *   实体创建时 → 拼装结构体(<members>=<values>) → 拆分结构体 → 打印字符串(<某成员>)
 *
 * 路线（与 Lead 已打通的编码器路径一致）：
 *   读地图物化定义 → 构造 IR JSON → writeGiaFromIrJsonFile（复用宿主编码器，
 *   struct pin 类型/复合定义 kind/valueId 由编码器统一负责）→ 校验 .gia
 *   →（--write）injectGilFile 注入 Save .gil → resyncMap（Temp+gip）→ 回读校验。
 *
 * 为什么不再自己手搓 protobuf：宿主 IR/编码器在 8e0c0ad7 已补齐 struct 类型层
 * （struct pin={t:'s'}→VarType 25、复合定义 kind=Assembly/Split/Modify+valueId、
 * StructList 修复）；复用编码器可以跟随后续 wire 规则变化，避免工具内嵌第二套 wire 事实。
 *
 * 用法:
 *   node node_modules/tsx/dist/cli.mjs tools/struct-graph.ts --help
 *   # 只列地图里的结构体/物化定义
 *   node node_modules/tsx/dist/cli.mjs tools/struct-graph.ts --map-gil <gil> --list [--json]
 *   # 只构建 .gia（不写地图）
 *   node node_modules/tsx/dist/cli.mjs tools/struct-graph.ts --map-gil <gil> \
 *       --graph-id 1073741831 --struct GF_StructSample_20261209_2125 \
 *       --values '{"hp":111,"label":"AAA"}' --out .scratch/struct-graph/1073741831.gia --json
 *   # 构建 + 注入 + resync + 回读（图不存在时加 --create-graph）
 *   node node_modules/tsx/dist/cli.mjs tools/struct-graph.ts --map-gil <gil> \
 *       --graph-id 1073741831 --struct GF_StructSample_20261209_2125 \
 *       --values '{"hp":111,"label":"AAA"}' --create-graph --write --json
 *   # 直接给物化定义 id（顺序：拼装,拆分[,修改]）
 *   node node_modules/tsx/dist/cli.mjs tools/struct-graph.ts --map-gil <gil> \
 *       --graph-id 1073741831 --def-ids 1,2 --values '{"hp":111,"label":"AAA"}' --json
 *
 * 退出码：0=全部结构层检查通过；1=参数/校验/注入失败。
 * 注意：结构层通过 ≠ 行为通过。图必须挂到场景实体（关卡实体）才会执行，见 README。
 */
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

import { readGilPayloadFields } from '../src/cli/gil_extract_utils.js'
import { writeGiaFromIrJsonFile } from '../src/compiler/ir_to_gia_transform/shared.js'
import { readFieldBytes, readFieldMessages } from '../src/injector/binary.js'
import { injectGilFile } from '../src/injector/index.js'
import { loadGiaProto } from '../src/injector/proto.js'

// ── 枚举（gia.proto，keepCase 数值） ────────────────────────────────────────
const GRAPH_TYPE_SERVER = 20000
const PIN = { InFlow: 1, OutFlow: 2, InParam: 3, OutParam: 4 }
const KIND = { SysCall: 22000, SysGraph: 22001 }
const DEF_KIND = { Assembly: 1003, Split: 1004, Modify: 1005 }
const DEF_ROLE_BY_KIND = { 1003: 'assemble', 1004: 'split', 1005: 'modify' }
const VAR_TYPE = { Entity: 1, Integer: 3, Boolean: 4, Float: 5, String: 6, Struct: 25, StructList: 26 }
const VAR_CLASS = { IdBase: 1, IntBase: 2, FloatBase: 4, StringBase: 5, EnumBase: 6, StructBase: 10001 }
const VAR_TYPE_NAME = { 1: 'Entity', 3: 'Integer', 4: 'Boolean', 5: 'Float', 6: 'String', 25: 'Struct', 26: 'StructList' }
const KIND_NAME = { 22000: 'SysCall', 22001: 'SysGraph' }
const PIN_KIND_NAME = { 1: 'InFlow', 2: 'OutFlow', 3: 'InParam', 4: 'OutParam' }
const IR_TYPE_BY_VAR = {
  3: 'int',
  4: 'bool',
  5: 'float',
  6: 'str',
  25: 'struct',
  26: 'struct_list'
}
const LITERAL_IR_TYPES = new Set(['int', 'bool', 'float', 'str'])

const NODE_ID_WHEN_ENTITY_CREATED = 71
const NODE_ID_PRINT_STRING = 1

// Lead 已占用 1073741830 做测试图；工具默认拒绝写该 id，提示用 1073741831+。
const RESERVED_GRAPH_IDS = new Set([1073741830])
const MIN_SUGGESTED_GRAPH_ID = 1073741831

function usage(exitCode = 0) {
  const text = [
    'struct-graph — 结构体节点图生成 + 注入（IR → GIA → 注入 → 回读）',
    '',
    '用法:',
    '  struct-graph.ts --map-gil <save gil> --graph-id <id> (--struct <name|id> | --def-ids a,s[,m]) --values <json> [options]',
    '  struct-graph.ts --map-gil <save gil> --list [--json]',
    '',
    '必填:',
    '  --map-gil <path>     Save_Level/<mapId>/<mapId>.gil（--write 时写这张）',
    '  --graph-id <id>      目标图 id（>=1073741831；1073741830 已被 lead 测试占用）',
    '  --values <json>      成员值，如 {"hp":111,"label":"AAA"}；也可 --values @file.json',
    '',
    '选一:',
    '  --struct <name|id>   结构体名（= 拼装节点输出名）或 structId 数字；别名 --struct-name',
    '  --def-ids <ids>      直接给物化定义 id，顺序 拼装,拆分[,修改]（如 1,2 或 1,2,3）',
    '',
    '选项:',
    '  --out <path>         .gia 输出路径（默认 .scratch/struct-graph/<graphId>.gia）',
    '  --graph-name <name>  图名（默认沿用地图已有图名 / 新图 _GSTS_struct_probe）',
    '  --write              注入 Save .gil → resync（Temp+gip）→ 回读校验',
    '  --create-graph       图不存在时先用宿主 assets:node-graphs create 建占位（写 Save .gil）',
    '  --list               只列出地图里的结构体与物化定义',
    '  --json               机器可读 JSON 输出（stdout 只有 JSON）',
    '  --allow-low-id       允许 graph-id < 1073741831（默认只警告，1073741830 永远拒绝）',
    '  -h, --help           显示本帮助',
    '',
    '示例:',
    '  node node_modules/tsx/dist/cli.mjs tools/struct-graph.ts --map-gil "$GIL" --list',
    '  node node_modules/tsx/dist/cli.mjs tools/struct-graph.ts --map-gil "$GIL" --graph-id 1073741831 \\',
    '    --struct GF_StructSample_20261209_2125 --values \'{"hp":111,"label":"AAA"}\' --create-graph --write --json'
  ].join('\n')
  console[exitCode === 0 ? 'log' : 'error'](text)
  process.exit(exitCode)
}

function parseArgs(argv) {
  const args = { json: false, write: false, createGraph: false, list: false, help: false, allowLowId: false }
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]
    const value = () => {
      const v = argv[++i]
      if (v === undefined) throw new Error('[error] missing value for ' + arg)
      return v
    }
    if (arg === '--map-gil') args.mapGil = value()
    else if (arg === '--graph-id') args.graphId = Number(value())
    else if (arg === '--struct' || arg === '--struct-name') args.struct = value()
    else if (arg === '--def-ids') args.defIds = value()
    else if (arg === '--values') args.values = value()
    else if (arg === '--out') args.out = value()
    else if (arg === '--graph-name') args.graphName = value()
    else if (arg === '--write') args.write = true
    else if (arg === '--create-graph') args.createGraph = true
    else if (arg === '--list') args.list = true
    else if (arg === '--json') args.json = true
    else if (arg === '--allow-low-id') args.allowLowId = true
    else if (arg === '--help' || arg === '-h') args.help = true
    else throw new Error('[error] unknown argument: ' + arg + '（--help 查看用法）')
  }
  return args
}

// ── 工具 ────────────────────────────────────────────────────────────────────
function asNumber(v) {
  if (v === undefined || v === null) return undefined
  if (typeof v === 'number') return Number.isFinite(v) ? v : undefined
  if (typeof v === 'bigint') return Number(v)
  if (typeof v === 'object') {
    if (typeof v.toNumber === 'function') return v.toNumber()
    if (typeof v.low === 'number') return v.low
  }
  const n = Number(v)
  return Number.isFinite(n) ? n : undefined
}
function sha256(bytes) {
  return createHash('sha256').update(Buffer.from(bytes)).digest('hex')
}
function declaredIndexOf(flow) {
  return asNumber(flow?.index?.index) ?? 0
}
function pinIndexOf(flow) {
  return asNumber(flow?.pinIndex)
}
function flowVarType(flow) {
  return asNumber(flow?.type?.type1) ?? asNumber(flow?.type?.type2)
}
function varTypeName(t) {
  return VAR_TYPE_NAME[t] ?? ('VarType#' + t)
}
function structIdOfFlow(flow) {
  return asNumber(flow?.type?.valueId?.id)
}

// ── 地图读取 ────────────────────────────────────────────────────────────────
function loadMapDocument(gilPath) {
  const bytes = new Uint8Array(fs.readFileSync(gilPath))
  const { payload } = readGilPayloadFields(gilPath)
  const proto = loadGiaProto()
  const compositeDefMessage = proto.root.lookupType('CompositeDef')
  const graphs = new Map()
  const defs = new Map()
  for (const top10 of readFieldMessages(payload, 10)) {
    for (const wrapper of readFieldMessages(top10, 1)) {
      const inner = readFieldBytes(wrapper, 1)
      if (!inner) continue
      const graph = proto.nodeGraphMessage.decode(inner)
      const id = asNumber(graph.id?.id)
      if (id !== undefined) graphs.set(id, graph)
    }
    for (const wrapper of readFieldMessages(top10, 2)) {
      const inner = readFieldBytes(wrapper, 1)
      if (!inner) continue
      const def = compositeDefMessage.decode(inner)
      const defId = asNumber(def.id?.genericId?.id) ?? asNumber(def.id?.concreteId?.id)
      if (defId !== undefined) defs.set(defId, def)
    }
  }
  return { gilPath, bytes, payload, proto, graphs, defs }
}

function structIdOfDef(def) {
  const kind = asNumber(def.type?.kind)
  const role = DEF_ROLE_BY_KIND[kind]
  const ref = def.type?.[role === 'assemble' ? 'assemble' : role === 'split' ? 'split' : 'modify']
  return asNumber(ref?.id)
}

// 结构体目录：按 structId 聚合服务端实体图（graphType 20000）的物化定义。
function collectStructs(doc) {
  const byStructId = new Map()
  for (const [defId, def] of doc.defs) {
    const kind = asNumber(def.type?.kind)
    const role = DEF_ROLE_BY_KIND[kind]
    if (!role) continue
    if (asNumber(def.id?.genericId?.type) !== GRAPH_TYPE_SERVER) continue // 只取服务端实体图变体
    const structId = structIdOfDef(def)
    if (structId === undefined) continue
    let entry = byStructId.get(structId)
    if (!entry) {
      entry = { structId, name: undefined, defIds: {}, members: [] }
      byStructId.set(structId, entry)
    }
    entry.defIds[role] = defId
    if (role === 'assemble') {
      entry.name = def.outputs?.[0]?.name
      entry.members = (def.inputs ?? []).map((flow) => ({
        name: flow.name,
        varType: flowVarType(flow),
        varTypeName: varTypeName(flowVarType(flow)),
        pinIndex: pinIndexOf(flow)
      }))
    }
    if (!entry.name && role === 'split') entry.name = def.inputs?.[0]?.name
  }
  return [...byStructId.values()]
}

function describeStructs(structs) {
  return structs.map((s) => ({ structId: s.structId, name: s.name, defIds: s.defIds, members: s.members }))
}
function formatStructList(structs) {
  if (!structs.length) return '（地图里没有服务端实体图的结构体物化定义）'
  return '可用结构体:\n' + structs.map((s) => '  ' + s.structId + '  ' + s.name + '  defs=' + JSON.stringify(s.defIds)).join('\n')
}

function resolveStructByName(structs, wanted) {
  if (/^\d+$/.test(wanted)) {
    const byId = structs.find((s) => s.structId === Number(wanted))
    if (!byId) throw new Error('[error] structId not found: ' + wanted + '\n' + formatStructList(structs))
    return byId
  }
  const exact = structs.filter((s) => s.name === wanted)
  if (exact.length === 1) return exact[0]
  const fuzzy = structs.filter((s) => typeof s.name === 'string' && s.name.includes(wanted))
  if (fuzzy.length === 1) return fuzzy[0]
  if (fuzzy.length > 1) {
    throw new Error(
      '[error] --struct 命中多个结构体: ' + fuzzy.map((s) => s.name + '(' + s.structId + ')').join(', ') + '；改用 structId 或完整名字'
    )
  }
  throw new Error('[error] struct not found: ' + wanted + '\n' + formatStructList(structs))
}

function resolveStructByDefIds(doc, text) {
  const ids = text.split(',').map((s) => s.trim()).filter(Boolean).map(Number)
  if (!ids.length || ids.some((n) => !Number.isInteger(n))) throw new Error('[error] --def-ids 需要 拼装,拆分[,修改] 的整数 id 列表')
  const roles = ['assemble', 'split', 'modify']
  const entry = { structId: undefined, name: undefined, defIds: {}, members: [] }
  ids.forEach((defId, i) => {
    const role = roles[i]
    if (!role) throw new Error('[error] --def-ids 最多 3 个（拼装,拆分,修改）')
    const def = doc.defs.get(defId)
    if (!def) throw new Error('[error] --def-ids 里的 def ' + defId + ' 不在该地图 root10 field2')
    const kind = asNumber(def.type?.kind)
    const actualRole = DEF_ROLE_BY_KIND[kind]
    if (actualRole !== role) {
      throw new Error('[error] def ' + defId + ' 的类型是 ' + (actualRole ?? 'kind=' + kind) + '，与位置 ' + role + ' 不符')
    }
    const structId = structIdOfDef(def)
    if (entry.structId !== undefined && structId !== entry.structId) throw new Error('[error] --def-ids 不属于同一个结构体')
    entry.structId = structId
    entry.defIds[role] = defId
    if (role === 'assemble') {
      entry.name = def.outputs?.[0]?.name
      entry.members = (def.inputs ?? []).map((flow) => ({
        name: flow.name,
        varType: flowVarType(flow),
        varTypeName: varTypeName(flowVarType(flow)),
        pinIndex: pinIndexOf(flow)
      }))
    }
  })
  if (!entry.defIds.assemble || !entry.defIds.split) throw new Error('[error] --def-ids 至少需要 拼装,拆分 两个 id')
  return entry
}

// ── IR 构造 ─────────────────────────────────────────────────────────────────
function irTypeOfFlow(flow) {
  const vt = flowVarType(flow)
  const type = IR_TYPE_BY_VAR[vt]
  if (!type) throw new Error('[error] 参数 ' + flow.name + ' 的类型 ' + varTypeName(vt) + ' 暂不支持构造 IR')
  if (type === 'struct' || type === 'struct_list') {
    const structId = structIdOfFlow(flow)
    if (!structId) throw new Error('[error] struct 参数 ' + flow.name + ' 缺少 valueId(structId)')
    return { type, structId }
  }
  return { type }
}

function irParamRecord(flow) {
  const t = irTypeOfFlow(flow)
  return {
    name: flow.name,
    visible: flow.visible !== false,
    index: declaredIndexOf(flow),
    type: t.type,
    ...(t.structId ? { structId: t.structId } : {}),
    pinIndex: pinIndexOf(flow)
  }
}
function irControlFlowRecord(flow) {
  return {
    name: flow.name ?? '',
    visible: flow.visible !== false,
    index: declaredIndexOf(flow),
    description: flow.description ?? '',
    pinIndex: pinIndexOf(flow)
  }
}
function irCompositeDefRecord(def, defId, role, structId) {
  return {
    name: def.name ?? role,
    id: defId,
    type: 'composite',
    kind: role,
    structId,
    inflows: (def.inflows ?? []).map(irControlFlowRecord),
    outflows: (def.outflows ?? []).map(irControlFlowRecord),
    inputs: (def.inputs ?? []).map(irParamRecord),
    outputs: (def.outputs ?? []).map(irParamRecord),
    // 物化结构体只借用已有定义的接口（impl 由地图已有定义提供），IR 侧不带 impl 图。
    implNodes: [],
    implEdges: {},
    compositePins: []
  }
}

function literalArgForMember(flow, value) {
  const vt = flowVarType(flow)
  const where = 'member ' + JSON.stringify(flow.name)
  if (vt === VAR_TYPE.Integer) {
    if (!Number.isInteger(value)) throw new Error('[error] ' + where + ' 需要整数，收到 ' + JSON.stringify(value))
    return { type: 'int', value }
  }
  if (vt === VAR_TYPE.String) {
    if (typeof value !== 'string') throw new Error('[error] ' + where + ' 需要字符串，收到 ' + JSON.stringify(value))
    return { type: 'str', value }
  }
  if (vt === VAR_TYPE.Boolean) {
    if (typeof value !== 'boolean') throw new Error('[error] ' + where + ' 需要布尔，收到 ' + JSON.stringify(value))
    return { type: 'bool', value }
  }
  if (vt === VAR_TYPE.Float) {
    if (typeof value !== 'number') throw new Error('[error] ' + where + ' 需要数字，收到 ' + JSON.stringify(value))
    return { type: 'float', value }
  }
  throw new Error(
    '[error] ' + where + ' 类型 ' + varTypeName(vt) + ' 暂不支持字面量；当前支持 Integer/Boolean/Float/String'
  )
}

function pickPrintMember(asmDef, splitDef) {
  const stringMembers = (asmDef.inputs ?? []).filter((f) => flowVarType(f) === VAR_TYPE.String)
  if (stringMembers.length) return stringMembers[0].name
  const firstOut = (splitDef.outputs ?? [])[0]
  if (!firstOut) throw new Error('[error] 拆分物化定义没有输出')
  return firstOut.name
}

function buildIrDocument({ graphId, graphName, defs, entry, values }) {
  const asmDef = defs.get(entry.defIds.assemble)
  const splitDef = defs.get(entry.defIds.split)
  if (!asmDef) throw new Error('[error] 结构体缺少拼装物化定义: ' + entry.structId)
  if (!splitDef) throw new Error('[error] 结构体缺少拆分物化定义: ' + entry.structId)

  // 值校验：拼装输入必须全部给出，且不得有未知成员。
  const inputMembers = asmDef.inputs ?? []
  const given = values && typeof values === 'object' ? values : {}
  const givenNames = Object.keys(given)
  const missing = inputMembers.filter((f) => !givenNames.includes(f.name)).map((f) => f.name)
  const unknown = givenNames.filter((n) => !inputMembers.some((f) => f.name === n))
  if (missing.length) throw new Error('[error] --values 缺少成员: ' + missing.join(', '))
  if (unknown.length) {
    throw new Error('[error] --values 含未知成员: ' + unknown.join(', ') + '（可用: ' + inputMembers.map((f) => f.name).join(', ') + '）')
  }

  const printMemberName = pickPrintMember(asmDef, splitDef)
  const printOutFlow = (splitDef.outputs ?? []).find((f) => f.name === printMemberName)
  if (!printOutFlow) throw new Error('[error] 拆分定义没有输出成员: ' + printMemberName)
  if (flowVarType(printOutFlow) !== VAR_TYPE.String) {
    throw new Error('[error] 打印成员 ' + printMemberName + ' 不是 String（' + varTypeName(flowVarType(printOutFlow)) + '），print_string 只能接字符串')
  }
  const printOutIndex = declaredIndexOf(printOutFlow)

  const compositeDefs = [
    irCompositeDefRecord(asmDef, entry.defIds.assemble, 'assemble', entry.structId),
    irCompositeDefRecord(splitDef, entry.defIds.split, 'split', entry.structId)
  ]

  // 节点编号固定：1=事件，2=拼装，3=拆分，4=打印；执行流 event → print（拼装/拆分是纯数据复合）。
  const asmArgs = [{ type: 'int', value: entry.defIds.assemble }]
  inputMembers.forEach((flow, position) => {
    const literal = literalArgForMember(flow, given[flow.name])
    asmArgs.push({ ...literal, compositeInputIndex: position })
  })
  const splitArgs = [
    { type: 'int', value: entry.defIds.split },
    {
      type: 'conn',
      value: { node_id: 2, index: 0, type: 'struct', structId: entry.structId }
    }
  ]
  const printArgs = [{ type: 'conn', value: { node_id: 3, index: printOutIndex, type: 'str' } }]

  const ir = [
    {
      ir_version: 1,
      ir_type: 'node_graph',
      graph: { type: 'server', mode: 'beyond', sub_type: 'entity', id: graphId, name: graphName },
      variables: [],
      nodes: [
        { id: 1, type: 'when_entity_is_created', next: [4] },
        { id: 2, type: '__composite_call__', args: asmArgs },
        { id: 3, type: '__composite_call__', args: splitArgs },
        { id: 4, type: 'print_string', args: printArgs }
      ],
      compositeDefs
    }
  ]
  return { ir, printMemberName, printOutIndex }
}

// ── .gia 校验（解码后逐项，结构层） ─────────────────────────────────────────
function decodeGiaGraph(proto, giaBytes) {
  const header = {
    leftSize: Buffer.from(giaBytes).readUInt32BE(0),
    schema: Buffer.from(giaBytes).readUInt32BE(4),
    headTag: Buffer.from(giaBytes).readUInt32BE(8),
    fileType: Buffer.from(giaBytes).readUInt32BE(12),
    protoSize: Buffer.from(giaBytes).readUInt32BE(16),
    tailTag: Buffer.from(giaBytes).readUInt32BE(giaBytes.length - 4)
  }
  const root = proto.rootMessage.decode(giaBytes.subarray(20, giaBytes.length - 4))
  return {
    header,
    root,
    graph: root?.graph?.graph?.inner?.graph,
    accessories: root?.accessories ?? []
  }
}

function findPin(node, kind, index) {
  return (node.pins ?? []).find(
    (p) => (asNumber(p.i1?.kind) ?? 0) === kind && (asNumber(p.i1?.index) ?? 0) === index
  )
}
function findPinByType(node, kind) {
  return (node.pins ?? []).filter((p) => (asNumber(p.i1?.kind) ?? 0) === kind)
}
function valueOfPin(pin) {
  const v = pin?.value
  if (!v) return undefined
  const cls = asNumber(v.class)
  if (cls === VAR_CLASS.IntBase) return asNumber(v.bInt?.val)
  if (cls === VAR_CLASS.StringBase) return String(v.bString?.val ?? '')
  if (cls === VAR_CLASS.EnumBase) return asNumber(v.bEnum?.val)
  if (cls === VAR_CLASS.FloatBase) return v.bFloat?.val
  return undefined
}

function verifyGraph(decoded, { graphId, defs, entry, phase, expectAccessories }) {
  const checks = []
  const check = (name, ok, detail) => checks.push({ name: phase + ':' + name, ok: !!ok, detail })
  const graph = decoded.graph
  check('graphPresent', !!graph, graph ? 'ok' : 'missing')
  if (!graph) return { ok: false, checks, connectionCount: 0 }

  check('graphId', asNumber(graph.id?.id) === graphId, 'id=' + asNumber(graph.id?.id) + ' expect=' + graphId)
  const nodes = graph.nodes ?? []
  check('nodeCount', nodes.length === 4, 'nodes=' + nodes.length + ' expect=4')
  const byIndex = new Map(nodes.map((n) => [asNumber(n.nodeIndex), n]))
  const nodeOf = (idx, nodeId, kind) => {
    const n = byIndex.get(idx)
    return n && asNumber(n.genericId?.nodeId) === nodeId && asNumber(n.genericId?.kind) === kind
  }
  check('event', nodeOf(1, NODE_ID_WHEN_ENTITY_CREATED, KIND.SysCall), nodeDetail(byIndex.get(1)))
  check('assembleNode', nodeOf(2, entry.defIds.assemble, KIND.SysGraph), nodeDetail(byIndex.get(2)))
  check('splitNode', nodeOf(3, entry.defIds.split, KIND.SysGraph), nodeDetail(byIndex.get(3)))
  check('printNode', nodeOf(4, NODE_ID_PRINT_STRING, KIND.SysCall), nodeDetail(byIndex.get(4)))

  // 拼装节点：每个成员 InParam 的字面量 / type / compositePinIndex 对齐定义。
  const asmDef = defs.get(entry.defIds.assemble)
  const asmNode = byIndex.get(2)
  const asmIssues = []
  let asmChecked = 0
  if (asmDef && asmNode) {
    for (const flow of asmDef.inputs ?? []) {
      const pin = findPin(asmNode, PIN.InParam, declaredIndexOf(flow))
      asmChecked++
      if (!pin) {
        asmIssues.push(flow.name + ' pin missing')
        continue
      }
      const expectType = IR_TYPE_BY_VAR[flowVarType(flow)]
      if (asNumber(pin.type) !== flowVarType(flow)) asmIssues.push(flow.name + ' type=' + asNumber(pin.type) + ' expect=' + flowVarType(flow))
      if (asNumber(pin.compositePinIndex) !== pinIndexOf(flow)) asmIssues.push(flow.name + ' cpi=' + asNumber(pin.compositePinIndex) + ' expect=' + pinIndexOf(flow))
      if (valueOfPin(pin) === undefined) asmIssues.push(flow.name + ' 字面量缺失')
    }
  }
  check('assembleInputs', asmDef && asmNode && asmIssues.length === 0, asmChecked + ' inputs, ' + (asmIssues.join('; ') || 'ok'))

  // 拆分节点：struct 入参 type=25、value 为空（对齐编辑器样本）、cpi=定义 pinIndex、connects→拼装输出。
  const splitDef = defs.get(entry.defIds.split)
  const splitNode = byIndex.get(3)
  const splitIssues = []
  if (splitDef && splitNode) {
    const structIn = (splitDef.inputs ?? [])[0]
    if (!structIn) splitIssues.push('定义无 struct 入参')
    else {
      const pin = findPin(splitNode, PIN.InParam, declaredIndexOf(structIn))
      if (!pin) splitIssues.push('struct InParam 缺失')
      else {
        if (asNumber(pin.type) !== VAR_TYPE.Struct) splitIssues.push('struct pin type=' + asNumber(pin.type) + ' expect=25')
        if (pin.value) splitIssues.push('struct 连线 pin value 应为空')
        if (asNumber(pin.compositePinIndex) !== pinIndexOf(structIn)) splitIssues.push('struct cpi=' + asNumber(pin.compositePinIndex) + ' expect=' + pinIndexOf(structIn))
        const conn = (pin.connects ?? [])[0]
        if (!conn) splitIssues.push('struct pin 没有 connects')
        else {
          if (asNumber(conn.id) !== 2) splitIssues.push('connects.id=' + asNumber(conn.id) + ' expect=2')
          if (asNumber(conn.connect?.kind) !== PIN.OutParam) splitIssues.push('connects.kind 非 OutParam')
          if ((asNumber(conn.connect?.index) ?? 0) !== 0) splitIssues.push('connects.index 非 0')
        }
      }
    }
  }
  check('splitStructIn', splitDef && splitNode && splitIssues.length === 0, splitIssues.join('; ') || 'ok')

  // 打印节点：InParam type=6，connects→拆分节点对应输出序号。
  const printNode = byIndex.get(4)
  const printIssues = []
  let printConn = null
  if (printNode) {
    const pin = findPinByType(printNode, PIN.InParam)[0]
    if (!pin) printIssues.push('InParam 缺失')
    else {
      printConn = (pin.connects ?? [])[0] ?? null
      if (asNumber(pin.type) !== VAR_TYPE.String) printIssues.push('type=' + asNumber(pin.type) + ' expect=6')
      if (!printConn) printIssues.push('没有 connects')
      else {
        if (asNumber(printConn.id) !== 3) printIssues.push('connects.id=' + asNumber(printConn.id) + ' expect=3')
        if (asNumber(printConn.connect?.kind) !== PIN.OutParam) printIssues.push('connects.kind 非 OutParam')
      }
    }
  }
  check('printStringIn', printIssues.length === 0, printIssues.join('; ') || 'ok')

  // 执行流：事件 OutFlow → 打印 InFlow。
  const eventNode = byIndex.get(1)
  const flowIssues = []
  if (eventNode) {
    const outFlow = findPinByType(eventNode, PIN.OutFlow)[0]
    const conn = (outFlow?.connects ?? [])[0]
    if (!outFlow) flowIssues.push('OutFlow 缺失')
    else if (!conn) flowIssues.push('OutFlow 无 connects')
    else {
      if (asNumber(conn.id) !== 4) flowIssues.push('OutFlow→node ' + asNumber(conn.id) + ' expect=4')
      if (asNumber(conn.connect?.kind) !== PIN.InFlow) flowIssues.push('OutFlow→kind 非 InFlow')
    }
  }
  check('execFlow', flowIssues.length === 0, flowIssues.join('; ') || 'ok')

  if (expectAccessories) {
    const accIssues = []
    for (const [role, kind] of [['assemble', DEF_KIND.Assembly], ['split', DEF_KIND.Split]]) {
      const defId = entry.defIds[role]
      const def = (decoded.accessories ?? [])
        .map((u) => u.compositeDef?.inner?.def)
        .filter(Boolean)
        .find((d) => asNumber(d.id?.genericId?.id) === defId)
      if (!def) {
        accIssues.push(role + ' def ' + defId + ' accessory 缺失')
        continue
      }
      if (asNumber(def.type?.kind) !== kind) accIssues.push(role + ' def kind=' + asNumber(def.type?.kind) + ' expect=' + kind)
      const parent = role === 'assemble' ? def.type?.assemble : def.type?.split
      if (asNumber(parent?.id) !== entry.structId) accIssues.push(role + ' def structId=' + asNumber(parent?.id) + ' expect=' + entry.structId)
      for (const key of ['inputs', 'outputs']) {
        for (const flow of def[key] ?? []) {
          if (asNumber(flow.type?.class) === VAR_CLASS.StructBase) {
            if (asNumber(flow.type?.type1) !== VAR_TYPE.Struct) accIssues.push(role + ' ' + key + '.' + flow.name + ' type1=' + asNumber(flow.type?.type1))
            if (asNumber(flow.type?.valueId?.id) !== entry.structId) accIssues.push(role + ' ' + key + '.' + flow.name + ' valueId=' + asNumber(flow.type?.valueId?.id))
          }
        }
      }
    }
    check('compositeDefs', accIssues.length === 0, accIssues.join('; ') || 'ok')
  }

  // 连接边计数（执行流 + 数据流）。
  let connectionCount = 0
  for (const node of nodes) for (const pin of node.pins ?? []) connectionCount += (pin.connects ?? []).length
  return { ok: checks.every((c) => c.ok), checks, connectionCount, printConn }
}

function nodeDetail(node) {
  if (!node) return 'missing'
  return 'nodeId=' + asNumber(node.genericId?.nodeId) + ' kind=' + asNumber(node.genericId?.kind)
}

// ── 注入 / resync / 回读 ────────────────────────────────────────────────────
function resolveMapPaths(gilPath) {
  const abs = path.resolve(gilPath)
  const base = path.basename(abs, path.extname(abs))
  const dir = path.dirname(abs)
  if (!/^\d+$/.test(base)) throw new Error('[error] --map-gil 文件名必须是 <mapId>.gil: ' + path.basename(abs))
  const mapId = Number(base)
  const saveLevelDir = path.basename(dir) === base ? path.dirname(dir) : dir
  return { gilPath: abs, mapId, saveLevelDir }
}

async function ensureGraphPlaceholder(gilPath, graphId, graphName) {
  const { runAssetsNodeGraphs } = await import('../src/cli/assets_node_graphs.js')
  const captured = []
  const origLog = console.log
  console.log = (...parts) => captured.push(parts.map((p) => String(p)).join(' '))
  try {
    await runAssetsNodeGraphs(['create', '--gil', gilPath, '--graph-id', String(graphId), '--name', graphName, '--write'])
  } finally {
    console.log = origLog
  }
  return captured
}

function summarizeNodes(graph, defs) {
  return (graph.nodes ?? []).map((node) => {
    const nodeId = asNumber(node.genericId?.nodeId)
    const kind = asNumber(node.genericId?.kind)
    const def = kind === KIND.SysGraph ? defs.get(nodeId) : undefined
    return {
      nodeIndex: asNumber(node.nodeIndex),
      genericId: nodeId,
      kind: KIND_NAME[kind] ?? kind,
      api: def ? '复合:' + def.name : kind === KIND.SysCall ? 'SysCall#' + nodeId : 'Node#' + nodeId,
      pins: (node.pins ?? []).map((pin) => ({
        kind: PIN_KIND_NAME[asNumber(pin.i1?.kind)] ?? asNumber(pin.i1?.kind),
        index: asNumber(pin.i1?.index) ?? 0,
        declaredIndex: asNumber(pin.i2?.index) ?? 0,
        compositePinIndex: asNumber(pin.compositePinIndex),
        type: asNumber(pin.type),
        varType: varTypeName(asNumber(pin.type)),
        value: valueOfPin(pin) ?? null,
        connects: (pin.connects ?? []).map((c) => ({
          id: asNumber(c.id),
          kind: PIN_KIND_NAME[asNumber(c.connect?.kind)] ?? asNumber(c.connect?.kind),
          index: asNumber(c.connect?.index) ?? 0
        }))
      }))
    }
  })
}

// ── main ────────────────────────────────────────────────────────────────────
async function main() {
  const args = parseArgs(process.argv.slice(2))
  if (args.help) usage(0)
  if (!args.mapGil) usage(1)

  if (args.struct && args.defIds) throw new Error('[error] --struct 与 --def-ids 只能二选一')
  if (!fs.existsSync(args.mapGil)) throw new Error('[error] --map-gil not found: ' + args.mapGil)
  const mapInfo = resolveMapPaths(args.mapGil)
  let doc = loadMapDocument(mapInfo.gilPath)
  const structs = collectStructs(doc)

  if (args.list) {
    const payload = {
      ok: true,
      route: 'IR→writeGiaFromIrJsonFile',
      mapGil: mapInfo.gilPath,
      mapId: mapInfo.mapId,
      graphIds: [...doc.graphs.keys()],
      structs: describeStructs(structs)
    }
    if (args.json) console.log(JSON.stringify(payload, null, 2))
    else {
      console.log('地图: ' + mapInfo.gilPath + '（mapId=' + mapInfo.mapId + '）')
      console.log('已有图: ' + ([...doc.graphs.keys()].join(', ') || '（无）'))
      console.log('结构体:')
      if (!structs.length) console.log('  （无）')
      for (const s of structs) {
        console.log('  ' + s.structId + '  ' + (s.name ?? '（未命名）') + '  defs=' + JSON.stringify(s.defIds))
        for (const m of s.members) console.log('      成员 ' + m.name + ' : ' + m.varTypeName)
      }
    }
    return payload
  }

  if (!Number.isInteger(args.graphId) || args.graphId <= 0) throw new Error('[error] --graph-id is required')
  if (RESERVED_GRAPH_IDS.has(args.graphId)) {
    throw new Error('[error] graph-id ' + args.graphId + ' 已被 lead 测试图占用；请用 1073741831 以上')
  }
  if (args.graphId < MIN_SUGGESTED_GRAPH_ID && !args.allowLowId) {
    console.error('[warn] graph-id ' + args.graphId + ' < ' + MIN_SUGGESTED_GRAPH_ID + '（lead 建议新图用 ' + MIN_SUGGESTED_GRAPH_ID + '+；已继续，--allow-low-id 可消除此警告）')
  }

  if (!args.struct && !args.defIds) throw new Error('[error] 需要 --struct <name|structId> 或 --def-ids <拼装,拆分[,修改]>')
  const entry = args.defIds ? resolveStructByDefIds(doc, args.defIds) : resolveStructByName(structs, args.struct)

  if (args.values === undefined) throw new Error('[error] --values is required（如 \'{"hp":111,"label":"AAA"}\'）')
  let valuesText = args.values
  if (valuesText.startsWith('@')) valuesText = fs.readFileSync(valuesText.slice(1), 'utf-8')
  let values
  try {
    values = JSON.parse(valuesText)
  } catch (error) {
    throw new Error('[error] --values 不是合法 JSON: ' + (error instanceof Error ? error.message : String(error)))
  }
  if (!values || typeof values !== 'object' || Array.isArray(values)) throw new Error('[error] --values 必须是 JSON 对象')

  // 目标图：优先沿用地图里已有图（名字）。--write 时占位图必须存在（或 --create-graph 现建）；
  // 只构建 .gia 时不要求占位图存在（不写地图）。
  let existingGraph = doc.graphs.get(args.graphId)
  const placeholderCreated = []
  if (!existingGraph && args.write) {
    if (!args.createGraph) {
      throw new Error(
        '[error] 地图里没有 graphId=' + args.graphId + ' 的占位图；先跑\n' +
          '  node bin/gsts.mjs assets:node-graphs create --gil "' + mapInfo.gilPath + '" --graph-id ' + args.graphId + ' --name _GSTS_struct_probe --write\n' +
          '或加 --create-graph。'
      )
    }
    const placeholderName = args.graphName ?? '_GSTS_struct_probe'
    placeholderCreated.push(...(await ensureGraphPlaceholder(mapInfo.gilPath, args.graphId, placeholderName)))
    doc = loadMapDocument(mapInfo.gilPath)
    existingGraph = doc.graphs.get(args.graphId)
    if (!existingGraph) throw new Error('[error] create 后仍找不到占位图 ' + args.graphId)
  }
  const graphName =
    args.graphName ?? (typeof existingGraph?.name === 'string' && existingGraph.name ? existingGraph.name : '_GSTS_struct_probe')

  // 1) IR → GIA（复用宿主编码器）
  const built = buildIrDocument({ graphId: args.graphId, graphName, defs: doc.defs, entry, values })
  const outPath = path.resolve(args.out ?? path.join('.scratch', 'struct-graph', String(args.graphId) + '.gia'))
  const irDir = path.resolve('.scratch', 'struct-graph', 'ir')
  const irPath = path.join(irDir, String(args.graphId) + '.json')
  fs.mkdirSync(irDir, { recursive: true })
  fs.mkdirSync(path.dirname(outPath), { recursive: true })
  fs.writeFileSync(irPath, JSON.stringify(built.ir, null, 2))
  if (fs.existsSync(outPath)) fs.rmSync(outPath)
  const written = writeGiaFromIrJsonFile(irPath, outPath)
  if (written.length !== 1) throw new Error('[error] 期望产出 1 个 .gia，实际 ' + written.length)
  const giaBytes = new Uint8Array(fs.readFileSync(written[0].giaPath))
  const giaSha = sha256(giaBytes)

  // 2) .gia 自检（解码回来逐项校验）
  const decoded = decodeGiaGraph(doc.proto, giaBytes)
  const buildVerify = verifyGraph(decoded, { graphId: args.graphId, defs: doc.defs, entry, phase: 'build', expectAccessories: true })

  const result = {
    ok: buildVerify.ok,
    tool: 'struct-graph',
    route: 'IR→writeGiaFromIrJsonFile→injectGilFile→resyncMap',
    mapGil: mapInfo.gilPath,
    mapId: mapInfo.mapId,
    graphId: args.graphId,
    graphName,
    struct: { structId: entry.structId, name: entry.name, defIds: entry.defIds, members: entry.members },
    values,
    printMember: built.printMemberName,
    nodes: summarizeNodes(decoded.graph, doc.defs),
    checks: buildVerify.checks,
    irPath,
    irSha256: sha256(fs.readFileSync(irPath)),
    out: written[0].giaPath,
    giaSha256: giaSha,
    giaBytes: giaBytes.length,
    giaHeader: decoded.header,
    placeholderCreated,
    injections: [],
    readback: null,
    sha: { before: sha256(doc.bytes), after: sha256(fs.readFileSync(mapInfo.gilPath)), temp: null, sameSource: null }
  }

  // 3) 可选注入 + resync + 回读
  if (args.write) {
    if (!buildVerify.ok) throw new Error('[error] build 校验未通过，拒绝注入（--json 看 checks）')
    const saveBeforeSha = sha256(fs.readFileSync(mapInfo.gilPath))
    const injectResult = injectGilFile({ gilPath: mapInfo.gilPath, giaPath: written[0].giaPath, targetId: args.graphId })
    const saveAfterSha = sha256(fs.readFileSync(mapInfo.gilPath))
    const { resyncMap } = await import('../src/cli/maps.js')
    const resync = resyncMap(mapInfo.saveLevelDir, mapInfo.mapId)
    const tempSha = resync.tempPath && fs.existsSync(resync.tempPath) ? sha256(fs.readFileSync(resync.tempPath)) : null

    const readDoc = loadMapDocument(mapInfo.gilPath)
    const readGraph = readDoc.graphs.get(args.graphId)
    const readVerify = readGraph
      ? verifyGraph({ graph: readGraph, accessories: [] }, { graphId: args.graphId, defs: readDoc.defs, entry, phase: 'readback', expectAccessories: false })
      : { ok: false, checks: [{ name: 'readback:graphPresent', ok: false, detail: 'missing' }], connectionCount: 0 }
    result.injections.push({
      gilPath: injectResult.outPath,
      targetId: args.graphId,
      bytes: injectResult.bytes.length,
      mode: injectResult.mode,
      shaBefore: saveBeforeSha,
      shaAfter: saveAfterSha
    })
    result.readback = {
      nodeCount: (readGraph?.nodes ?? []).length,
      draws: readVerify.connectionCount,
      graphName: readGraph?.name,
      compositeNodeIds: (readGraph?.nodes ?? [])
        .filter((n) => asNumber(n.genericId?.kind) === KIND.SysGraph)
        .map((n) => asNumber(n.genericId?.nodeId)),
      checks: readVerify.checks,
      ok: readVerify.ok
    }
    result.sha = { before: saveBeforeSha, after: saveAfterSha, temp: tempSha, sameSource: tempSha !== null && tempSha === saveAfterSha }
    result.resync = { mapId: resync.mapId, name: resync.name, gilPath: resync.gilPath, tempPath: resync.tempPath, size: resync.size }
    result.ok = buildVerify.ok && readVerify.ok && result.sha.sameSource
  }

  if (args.json) {
    console.log(JSON.stringify(result, null, 2))
  } else {
    console.log('[struct-graph] ' + (result.ok ? 'OK' : 'FAIL'))
    console.log('  route=' + result.route)
    console.log('  map=' + result.mapGil + ' mapId=' + result.mapId + ' graphId=' + result.graphId + ' name=' + graphName)
    console.log('  struct=' + entry.structId + ' ' + (entry.name ?? '') + ' defs=' + JSON.stringify(entry.defIds))
    console.log('  values=' + JSON.stringify(values) + ' printMember=' + built.printMemberName)
    console.log('  ir=' + irPath)
    console.log('  nodes=' + decoded.graph.nodes.length + ' out=' + result.out + ' giaSha=' + result.giaSha256.slice(0, 12) + ' bytes=' + result.giaBytes)
    for (const c of buildVerify.checks) console.log('  ' + (c.ok ? '[pass]' : '[FAIL]') + ' ' + c.name + ' — ' + c.detail)
    if (result.readback) {
      console.log('  readback nodeCount=' + result.readback.nodeCount + ' draws=' + result.readback.draws + ' graphName=' + result.readback.graphName)
      for (const c of result.readback.checks) console.log('  ' + (c.ok ? '[pass]' : '[FAIL]') + ' ' + c.name + ' — ' + c.detail)
      console.log('  sha save ' + result.sha.before.slice(0, 12) + '→' + result.sha.after.slice(0, 12) + ' temp=' + (result.sha.temp ?? 'null').slice(0, 12) + ' sameSource=' + result.sha.sameSource)
    }
  }
  if (!result.ok) process.exitCode = 1
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : String(error))
  process.exitCode = 1
})
