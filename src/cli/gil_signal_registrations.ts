import { buildFile, readUint32BE } from '../injector/binary.js'
import type { SignalParamType } from '../runtime/core.js'
import {
  emitWireMessage,
  parseWireMessage,
  printableWireText,
  type WireField
} from './static_assembly/wire.js'

export type SignalRegistrationParam = {
  name: string
  type: SignalParamType
}

export type SignalRegistrationSpec = {
  name: string
  params: readonly SignalRegistrationParam[]
  sendId: number
  monitorId: number
  serverId: number
  /** 第四份内置定义的节点 id（「发送客户端脚本信号」）。编辑器给每个信号都生成它，
   * 并被三份 send/monitor/server 定义的 n107 信号名映射以 n4 引用（2026-10-25 差分实证：
   * 缺这一份 → n107 悬空引用 → 试玩校验报「信号有问题」）。老地图/旧 CLI 产物可能没有。 */
  clientScriptId?: number
}

// Register input: node IDs optional, auto-assigned from the highest occupied ID.
export type SignalRegistrationInput = Omit<
  SignalRegistrationSpec,
  'sendId' | 'monitorId' | 'serverId'
> & {
  sendId?: number
  monitorId?: number
  serverId?: number
}

export type RegisterSignalResult = {
  bytes: Uint8Array
  signal: SignalRegistrationSpec
  templateSignalName: string
}

export type UpdateSignalResult = RegisterSignalResult & {
  previousSignalName: string
}

export type RepairSignalResult = RegisterSignalResult & {
  status: 'repaired' | 'already-repaired'
}

type SignalIdentity = Pick<SignalRegistrationSpec, 'sendId' | 'monitorId' | 'serverId'>

type SignalIndexEntry = {
  field: WireField
  name: string
  params: SignalRegistrationParam[]
  identity: SignalIdentity
  paramEntries: WireField[]
  /** 注册表条目的 signalVersion（f6）。引擎要求与三份 CompositeDef #4 身份字段的 field5 一致
   * （2026-08-15 灯阵实证：repair 复刻模板 field5=2 但条目 signalVersion=3 → 引擎拒绝加载，
   * 用户重存统一为 4 后正常）。 */
  signalVersion: number
  /** 条目 f9：第四份内置定义（「发送客户端脚本信号」）的节点 id。
   * 编辑器写；缺省 = 该信号没有第四份定义（老地图常态）。 */
  clientScriptId?: number
}

type DefinitionKind = 'send' | 'monitor' | 'server' | 'clientScript'

type ParamTemplates = {
  sourceSignal: string
  sourceParam: string
  index: WireField
  send?: WireField
  monitor?: WireField
  server?: WireField
  clientScript?: WireField
}

type SignalPool = {
  byType: Map<SignalParamType, ParamTemplates[]>
}

const TEXT = new TextEncoder()
const SIGNAL_NODE_CLASS = 10001
const SERVER_NODE_TYPE = 20000
const CLIENT_NODE_TYPE = 20002
const SIGNAL_NODE_KIND = 22001
const MONITOR_FIXED_OUTPUTS = new Set(['事件源实体', '事件源GUID', '信号来源实体'])

// 第四份内置定义「发送客户端脚本信号」：编辑器给每个信号生成一份（服务器图 → 客户端
// 脚本的发送节点），并在三份 send/monitor/server 定义的 n107 信号名映射里以 n4 引用它的
// 节点 id（2026-10-25 hl 差分：CLI 只克隆三份 → 该引用悬空 → 试玩校验「信号有问题」）。
// 它的节点 id 走独立 id 段 0x60000001 起（send/monitor/server 从 0x60000005 起，见
// assignSignalIds）；样例 1073741827 两个信号 = 1610612737/1610612738，其余 41-43/44-46。
const CLIENT_SCRIPT_ID_BASE = 1610612737
const CLIENT_SCRIPT_DISPLAY = '发送客户端脚本信号'
// 第四份定义的固定输入参数（不是信号参数；占序号 0，信号参数顺延为 1..n）。
const CLIENT_SCRIPT_FIXED_PARAMS = new Set(['目标玩家'])
// 固定 pin（字节取自编辑器 0 参数信号样本 1073741834）：输入流 1、输出流 2、
// 信号名 4、目标玩家 6；带参数时信号参数顺延 7..（pin 数值引擎不校验，见
// builtinTemplatesFor 注释的 2026-09-02 四轮差分证据）。
const CLIENT_SCRIPT_PINS = { inflow: 1, outflow: 2, name: 4, target: 6 }
const CLIENT_SCRIPT_TARGET_N3 = '08 03'
const CLIENT_SCRIPT_TARGET_N4 = '18 01 20 01'

export const PARAM_TYPE_CODES: Partial<Record<SignalParamType, number>> = {
  entity: 1,
  guid: 2,
  int: 3,
  bool: 4,
  float: 5,
  str: 6,
  guid_list: 7,
  int_list: 8,
  bool_list: 9,
  float_list: 10,
  str_list: 11,
  vec3: 12,
  entity_list: 13,
  vec3_list: 15,
  faction: 17,
  config_id: 20,
  prefab_id: 21,
  config_id_list: 22,
  prefab_id_list: 23,
  faction_list: 24
}

// ─────────────────────────────────────────────────────────────────────────────
// Builtin parameter layouts: byte-verbatim from editor-created signals.
// Evidence: 信号测试全参数 / 信号测试全参数-列表 (map 1073741849), verify_ping
// (map 1073741888) — descriptors verified identical across maps 1849/1850/1888.
// Each row: "n3-hex|n4-hex" per node kind; pins = canonical per-type base
// (send/monitor/server) as allocated by the editor on fresh maps; field2 = the
// per-type constant inside the send node's n3 (monitor n3 field2 = field2 + 3,
// the three fixed outputs). Same-type repeats: send/monitor/server +1k,
// field2 +k（field2 按参数全局序号重写，见 rewriteParamN3Field2；pin 步长证据
// 见 mergePoolFor 注释，2026-09-02 差分）。
// ─────────────────────────────────────────────────────────────────────────────
type BuiltinParamLayout = {
  send: string
  mon: string
  ser: string
  pins: readonly [number, number, number]
  field2: number
}

const BUILTIN_PARAM_LAYOUTS: Partial<Record<SignalParamType, BuiltinParamLayout>> = {
  entity: {
    send: '08 03 10 01|18 01 20 01',
    mon: '08 04 10 04|18 01 20 01',
    ser: '08 03 10 01|18 01 20 01',
    pins: [69, 77, 84],
    field2: 1
  },
  guid: {
    send: '08 03 10 05|08 01 18 02 20 02',
    mon: '08 04 10 08|08 01 18 02 20 02',
    ser: '08 03 10 05|08 01 18 0e 20 0e',
    pins: [94, 113, 126],
    field2: 5
  },
  int: {
    send: '08 03|08 02 18 03 20 03',
    mon: '08 04 10 03|08 02 18 03 20 03',
    ser: '08 03|08 02 18 03 20 03',
    pins: [68, 76, 83],
    field2: 0
  },
  bool: {
    send: '08 03 10 04|08 06 18 04 20 04 aa 06 02 08 01',
    mon: '08 04 10 07|08 06 18 04 20 04 aa 06 02 08 01',
    ser: '08 03 10 04|08 06 18 05 20 05 aa 06 04 08 c1 9a 0c',
    pins: [93, 112, 125],
    field2: 4
  },
  float: {
    send: '08 03 10 01|08 04 18 05 20 05',
    mon: '08 04 10 04|08 04 18 05 20 05',
    ser: '08 03 10 01|08 04 18 07 20 07',
    pins: [90, 109, 122],
    field2: 1
  },
  str: {
    send: '08 03|08 05 18 06 20 06',
    mon: '08 04 10 03|08 05 18 06 20 06',
    ser: '08 03|08 05 18 09 20 09',
    pins: [12, 34, 40],
    field2: 0
  },
  guid_list: {
    send: '08 03 10 03|08 92 4e 18 07 20 07 b2 06 08 0a 06 08 01 18 02 20 02',
    mon: '08 04 10 06|08 92 4e 18 07 20 07 b2 06 08 0a 06 08 01 18 02 20 02',
    ser: '08 03 10 03|08 92 4e 18 0f 20 0f b2 06 08 0a 06 08 01 18 0e 20 0e',
    pins: [136, 150, 163],
    field2: 3
  },
  float_list: {
    send: '08 03 10 08|08 92 4e 18 08 20 08 b2 06 08 0a 06 08 02 18 03 20 03',
    mon: '08 04 10 0b|08 92 4e 18 08 20 08 b2 06 08 0a 06 08 02 18 03 20 03',
    ser: '08 03 10 08|08 92 4e 18 04 20 04 b2 06 08 0a 06 08 02 18 03 20 03',
    pins: [141, 155, 168],
    field2: 8
  },
  bool_list: {
    send: '08 03 10 02|08 92 4e 18 09 20 09 b2 06 0d 0a 0b 08 06 18 04 20 04 aa 06 02 08 01',
    mon: '08 04 10 05|08 92 4e 18 09 20 09 b2 06 0d 0a 0b 08 06 18 04 20 04 aa 06 02 08 01',
    ser: '08 03 10 02|08 92 4e 18 06 20 06 b2 06 0f 0a 0d 08 06 18 05 20 05 aa 06 04 08 c1 9a 0c',
    pins: [70, 78, 85],
    field2: 2
  },
  int_list: {
    send: '08 03 10 07|08 92 4e 18 0a 20 0a b2 06 08 0a 06 08 04 18 05 20 05',
    mon: '08 04 10 0a|08 92 4e 18 0a 20 0a b2 06 08 0a 06 08 04 18 05 20 05',
    ser: '08 03 10 07|08 92 4e 18 08 20 08 b2 06 08 0a 06 08 04 18 07 20 07',
    pins: [140, 154, 167],
    field2: 7
  },
  str_list: {
    send: '08 03 10 06|08 92 4e 18 0b 20 0b b2 06 08 0a 06 08 05 18 06 20 06',
    mon: '08 04 10 09|08 92 4e 18 0b 20 0b b2 06 08 0a 06 08 05 18 06 20 06',
    ser: '08 03 10 06|08 92 4e 18 0a 20 0a b2 06 08 0a 06 08 05 18 09 20 09',
    pins: [139, 153, 166],
    field2: 6
  },
  vec3: {
    send: '08 03 10 02|08 07 18 0c 20 0c',
    mon: '08 04 10 05|08 07 18 0c 20 0c',
    ser: '08 03 10 02|08 07 18 0b 20 0b',
    pins: [91, 110, 123],
    field2: 2
  },
  entity_list: {
    send: '08 03 10 02|08 92 4e 18 0d 20 0d b2 06 06 0a 04 18 01 20 01',
    mon: '08 04 10 05|08 92 4e 18 0d 20 0d b2 06 06 0a 04 18 01 20 01',
    ser: '08 03 10 02|08 92 4e 18 02 20 02 b2 06 06 0a 04 18 01 20 01',
    pins: [135, 149, 162],
    field2: 2
  },
  vec3_list: {
    send: '08 03 10 05|08 92 4e 18 0f 20 0f b2 06 08 0a 06 08 07 18 0c 20 0c',
    mon: '08 04 10 08|08 92 4e 18 0f 20 0f b2 06 08 0a 06 08 07 18 0c 20 0c',
    ser: '08 03 10 05|08 92 4e 18 0c 20 0c b2 06 08 0a 06 08 07 18 0b 20 0b',
    pins: [138, 152, 165],
    field2: 5
  },
  config_id: {
    send: '08 03 10 08|08 01 18 14 20 14',
    mon: '08 04 10 0b|08 01 18 14 20 14',
    ser: '08 03 10 08|08 01 18 12 20 12',
    pins: [97, 116, 129],
    field2: 8
  },
  prefab_id: {
    send: '08 03 10 07|08 01 18 15 20 15',
    mon: '08 04 10 0a|08 01 18 15 20 15',
    ser: '08 03 10 07|08 01 18 13 20 13',
    pins: [96, 115, 128],
    field2: 7
  },
  config_id_list: {
    send: '08 03|08 92 4e 18 16 20 16 b2 06 08 0a 06 08 01 18 14 20 14',
    mon: '08 04 10 03|08 92 4e 18 16 20 16 b2 06 08 0a 06 08 01 18 14 20 14',
    ser: '08 03|08 92 4e 18 14 20 14 b2 06 08 0a 06 08 01 18 12 20 12',
    pins: [133, 147, 160],
    field2: 0
  },
  prefab_id_list: {
    send: '08 03 10 01|08 92 4e 18 17 20 17 b2 06 08 0a 06 08 01 18 15 20 15',
    mon: '08 04 10 04|08 92 4e 18 17 20 17 b2 06 08 0a 06 08 01 18 15 20 15',
    ser: '08 03 10 01|08 92 4e 18 15 20 15 b2 06 08 0a 06 08 01 18 13 20 13',
    pins: [134, 148, 161],
    field2: 1
  }
}

// Server definition identity field 4 n2 (byte-verbatim from editor output):
// {1:10001, 2:20002, 3:22000, 5:2000} — identical in maps 1849 and 1888.
const BUILTIN_SERVER_F4_N2 = new Uint8Array([
  0x08, 0x91, 0x4e, 0x10, 0xa2, 0x9c, 0x01, 0x18, 0xf0, 0xab, 0x01, 0x28, 0xd0, 0x0f
])

// Monitor fixed outputs (byte-verbatim from editor output; canonical fresh-map pins).
const BUILTIN_MONITOR_FIXED: { name: string; n3: string; n4: string; pin: number }[] = [
  { name: '事件源实体', n3: '08 04', n4: '18 01 20 01', pin: 15 },
  { name: '事件源GUID', n3: '08 04 10 01', n4: '08 01 18 02 20 02', pin: 16 },
  { name: '信号来源实体', n3: '08 04 10 02', n4: '18 01 20 01', pin: 17 }
]

// Signal-name pin n4 messages (byte-verbatim from verify_ping; name replaced).
const BUILTIN_NAMEPIN_N4: Record<'send' | 'mon' | 'ser', string> = {
  send: '08 05 12 1b 08 05 10 01 22 05 08 01 a2 06 00 ca 06 0d 0a 0b 76 65 72 69 66 79 5f 70 69 6e 67 30 01 3a 02 08 04',
  mon: '08 05 12 1b 08 05 10 01 22 05 08 01 a2 06 00 ca 06 0d 0a 0b 76 65 72 69 66 79 5f 70 69 6e 67 30 01 3a 02 08 04',
  ser: '08 05 12 1d 08 05 10 01 22 07 08 02 aa 06 02 10 09 ca 06 0d 0a 0b 76 65 72 69 66 79 5f 70 69 6e 67 20 09 30 01 3a 02 08 04'
}
const BUILTIN_NAMEPIN_PINS: Record<'send' | 'mon' | 'ser', number> = { send: 43, mon: 44, ser: 46 }

function hexToBytes(hex: string): Uint8Array {
  const parts = hex.trim().split(/\s+/).filter(Boolean)
  return new Uint8Array(parts.map((part) => parseInt(part, 16)))
}

function splitLayout(row: string): { n3: Uint8Array; n4: Uint8Array } {
  const [n3, n4] = row.split('|')
  return { n3: hexToBytes(n3), n4: hexToBytes(n4) }
}

// Set (or add) the varint field 2 inside an n3 descriptor, keeping other fields.
function n3WithField2(n3: Uint8Array, field2: number): Uint8Array {
  const parsed = fields(n3, 'builtin n3 descriptor')
  const existing = parsed.find((entry) => entry.number === 2 && entry.wire === 0)
  const next = existing
    ? parsed.map((entry) => (entry === existing ? { ...entry, value: field2 } : entry))
    : [...parsed, { number: 2, wire: 0, value: field2 }]
  next.sort((a, b) => a.number - b.number)
  return emitWireMessage(next)
}

// Replace the signal name inside a name-pin n4 message
// (field 2 -> field 105 -> field 1 holds the name string).
function namePinWithSignal(n4: Uint8Array, name: string): Uint8Array {
  const top = fields(n4, 'builtin name pin n4')
  const inner = top.find((entry) => entry.number === 2 && entry.wire === 2)
  if (!inner) return n4
  const innerFields = message(inner, 'builtin name pin n4 field 2')
  const nextInner = innerFields.map((entry) => {
    if (entry.number !== 105 || entry.wire !== 2) return entry
    const sub = fields(entry.value as Uint8Array, 'builtin name pin name field')
    const nameField = sub.find((nested) => nested.number === 1 && nested.wire === 2)
    if (!nameField) return entry
    return { ...entry, value: emitWireMessage([{ ...nameField, value: TEXT.encode(name) }]) }
  })
  return emitWireMessage(
    top.map((entry) => (entry === inner ? { ...entry, value: emitWireMessage(nextInner) } : entry))
  )
}

const BUILTIN_PLACEHOLDER_PREFIX = 'param_'


function fields(data: Uint8Array, label: string): WireField[] {
  const result = parseWireMessage(data)
  if (!result) throw new Error(`[error] invalid ${label}`)
  return result
}

function message(field: WireField, label: string): WireField[] {
  if (field.wire !== 2) throw new Error(`[error] invalid ${label}`)
  return fields(field.value as Uint8Array, label)
}

function one(source: readonly WireField[], number: number, label: string): WireField {
  const matches = source.filter((field) => field.number === number)
  if (matches.length !== 1) {
    throw new Error(`[error] expected one ${label}, found ${matches.length}`)
  }
  return matches[0]
}

function varint(source: readonly WireField[], number: number): number | undefined {
  const field = source.find((entry) => entry.number === number && entry.wire === 0)
  return field?.value as number | undefined
}

function text(source: readonly WireField[], number: number): string | undefined {
  const field = source.find((entry) => entry.number === number && entry.wire === 2)
  return field ? printableWireText(field.value as Uint8Array) : undefined
}

function nodeIdentity(data: Uint8Array): {
  class?: number
  type?: number
  kind?: number
  id?: number
} {
  const value = fields(data, 'signal node identity')
  return {
    class: varint(value, 1),
    type: varint(value, 2),
    kind: varint(value, 3),
    id: varint(value, 5)
  }
}

function encodeNodeIdentity(type: number, id: number): Uint8Array {
  return emitWireMessage([
    { number: 1, wire: 0, value: SIGNAL_NODE_CLASS },
    { number: 2, wire: 0, value: type },
    { number: 3, wire: 0, value: SIGNAL_NODE_KIND },
    { number: 5, wire: 0, value: id }
  ])
}

function parseSignalIndexEntry(field: WireField): SignalIndexEntry | undefined {
  if (field.number !== 3 || field.wire !== 2) return undefined
  const value = message(field, 'signal index entry')
  const send = value.find((entry) => entry.number === 1 && entry.wire === 2)
  const monitor = value.find((entry) => entry.number === 2 && entry.wire === 2)
  const server = value.find((entry) => entry.number === 7 && entry.wire === 2)
  const name = text(value, 3)
  if (!send || !monitor || !server || !name) return undefined
  const sendIdentity = nodeIdentity(send.value as Uint8Array)
  const monitorIdentity = nodeIdentity(monitor.value as Uint8Array)
  const serverIdentity = nodeIdentity(server.value as Uint8Array)
  if (
    sendIdentity.class !== SIGNAL_NODE_CLASS ||
    sendIdentity.type !== SERVER_NODE_TYPE ||
    sendIdentity.kind !== SIGNAL_NODE_KIND ||
    monitorIdentity.class !== SIGNAL_NODE_CLASS ||
    monitorIdentity.type !== SERVER_NODE_TYPE ||
    monitorIdentity.kind !== SIGNAL_NODE_KIND ||
    serverIdentity.class !== SIGNAL_NODE_CLASS ||
    serverIdentity.type !== CLIENT_NODE_TYPE ||
    serverIdentity.kind !== SIGNAL_NODE_KIND ||
    !sendIdentity.id ||
    !monitorIdentity.id ||
    !serverIdentity.id
  ) {
    return undefined
  }
  const params = value
    .filter((entry) => entry.number === 4 && entry.wire === 2)
    .map((entry) => {
      const param = message(entry, 'signal index parameter')
      const code = varint(param, 2)
      const type = Object.entries(PARAM_TYPE_CODES).find(([, value]) => value === code)?.[0] as
        | SignalParamType
        | undefined
      const paramName = text(param, 1)
      if (!paramName || !type)
        throw new Error(`[error] unsupported template signal parameter type: ${code}`)
      return { name: paramName, type }
    })
  const signalVersion = varint(value, 6)
  if (signalVersion === undefined) return undefined
  const clientScript = value.find((entry) => entry.number === 9 && entry.wire === 2)
  return {
    field,
    name,
    params,
    signalVersion,
    identity: {
      sendId: sendIdentity.id,
      monitorId: monitorIdentity.id,
      serverId: serverIdentity.id
    },
    clientScriptId: clientScript
      ? nodeIdentity(clientScript.value as Uint8Array).id
      : undefined,
    paramEntries: value.filter((entry) => entry.number === 4 && entry.wire === 2)
  }
}

function signalIndex(top: readonly WireField[]): { field: WireField; fields: WireField[] } {
  const field = one(top, 5, 'signal registry field 10.5')
  return { field, fields: message(field, 'signal registry') }
}

function signalEntries(indexFields: readonly WireField[]): SignalIndexEntry[] {
  return indexFields
    .map(parseSignalIndexEntry)
    .filter((entry): entry is SignalIndexEntry => !!entry)
}

function transformMessage(
  data: Uint8Array,
  transform: (field: WireField, ancestors: readonly number[]) => WireField,
  ancestors: readonly number[] = []
): Uint8Array {
  return emitWireMessage(
    fields(data, 'signal registration template').map((field) => {
      const nested =
        field.wire === 2 && printableWireText(field.value as Uint8Array) === undefined
          ? {
              ...field,
              value: transformMessage(field.value as Uint8Array, transform, [
                ...ancestors,
                field.number
              ])
            }
          : field
      return transform(nested, ancestors)
    })
  )
}

function subParamName(sub: WireField): string | undefined {
  if (sub.wire !== 2) return undefined
  if (printableWireText(sub.value as Uint8Array) !== undefined) return undefined
  const subFields = message(sub, 'parameter entry')
  const name = subFields.find((entry) => entry.number === 1 && entry.wire === 2)
  return name ? printableWireText(name.value as Uint8Array) : undefined
}

function definitionParams(wrapper: WireField, kind: DefinitionKind): WireField[] {
  const wrapperFields = message(wrapper, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return []
  const root = message(inner, 'signal definition')
  return root.filter((sub) => {
    if (sub.wire !== 2) return false
    const name = subParamName(sub)
    if (!name) return false
    if (kind === 'monitor') return sub.number === 103 && !MONITOR_FIXED_OUTPUTS.has(name)
    if (kind === 'clientScript')
      return sub.number === 102 && !CLIENT_SCRIPT_FIXED_PARAMS.has(name)
    return sub.number === 102
  })
}

function buildParamPool(top: readonly WireField[], entries: SignalIndexEntry[]): SignalPool {
  const definitions = new Map<number, { kind: DefinitionKind; wrapper: WireField }>()
  for (const field of top) {
    if (field.number !== 2 || field.wire !== 2) continue
    const id = definitionNodeId(field)
    if (id) definitions.set(id, { kind: 'send', wrapper: field })
  }
  const clientScriptDefs = top.filter(
    (field) => definitionDisplayName(field) === CLIENT_SCRIPT_DISPLAY
  )
  const byType = new Map<SignalParamType, ParamTemplates[]>()
  for (const entry of entries) {
    const kindOfId = new Map<number, DefinitionKind>([
      [entry.identity.sendId, 'send'],
      [entry.identity.monitorId, 'monitor'],
      [entry.identity.serverId, 'server']
    ])
    const clientScriptId =
      entry.clientScriptId ?? matchClientScriptDefinition(clientScriptDefs, entry.identity)
    if (clientScriptId) kindOfId.set(clientScriptId, 'clientScript')
    const defs = new Map<DefinitionKind, WireField>()
    for (const [id, kind] of kindOfId) {
      const def = definitions.get(id)
      if (def) {
        def.kind = kind
        defs.set(kind, def.wrapper)
      }
    }
    for (let i = 0; i < entry.paramEntries.length; i++) {
      const param = entry.params[i]
      if (!param) continue
      const templates: ParamTemplates = {
        sourceSignal: entry.name,
        sourceParam: param.name,
        index: entry.paramEntries[i]
      }
      for (const kind of ['send', 'monitor', 'server', 'clientScript'] as const) {
        const def = defs.get(kind)
        if (!def) continue
        const match = definitionParams(def, kind).find((sub) => subParamName(sub) === param.name)
        if (match) templates[kind] = match
      }
      if (templates.send && templates.monitor && templates.server) {
        const existing = byType.get(param.type) ?? []
        existing.push(templates)
        byType.set(param.type, existing)
      }
    }
  }
  return { byType }
}

// Count occurrences of each parameter type in a spec.
function paramTypeCounts(params: readonly SignalRegistrationParam[]): Map<SignalParamType, number> {
  const counts = new Map<SignalParamType, number>()
  for (const param of params) counts.set(param.type, (counts.get(param.type) ?? 0) + 1)
  return counts
}

function poolCovers(pool: SignalPool, params: readonly SignalRegistrationParam[]): boolean {
  for (const [type, count] of paramTypeCounts(params)) {
    if ((pool.byType.get(type)?.length ?? 0) < count) return false
  }
  return true
}

// Generate builtin ParamTemplates for one type, k = startK .. startK+count-1.
// Same-type repeat pins: send/monitor/server each +1k; n3 field2 = layout.field2 + k
// (send/server), layout.field2 + 3 + k (monitor).
// 2026-09-02 四轮编辑器差分（模型比对 1849，ts_d_2f/ts_d_2i）：编辑器对同型重复
// 参数的 pin 分配是其内部全局计数器副产物（无固定步长：float 重复 send +43/+14、
// mon +1/+52 混杂出现；连续会话内新建信号常呈三空间各自连续块）。引擎不校验 pin
// 数值——跨信号共享 pin（工具_系列共享 90/109/122）、编辑器新号（ts_d 系列）、跨地图
// 抄号（cube_turn 1849→1848）均游戏正常。故 +1 连续即可，旧 str send +4 是 cube_turn
// 复制巧合而非规则，已作废。
function builtinTemplatesFor(
  type: SignalParamType,
  count: number,
  startK: number
): ParamTemplates[] {
  const layout = BUILTIN_PARAM_LAYOUTS[type]
  if (!layout) return []
  const placeholder = BUILTIN_PLACEHOLDER_PREFIX + type
  const typeCode = PARAM_TYPE_CODES[type]
  if (typeCode === undefined) return []
  const out: ParamTemplates[] = []
  for (let offset = 0; offset < count; offset++) {
    const k = startK + offset
    const s = layout.pins[0] + k
    const m = layout.pins[1] + k
    const r = layout.pins[2] + k
    const send = splitLayout(layout.send)
    const mon = splitLayout(layout.mon)
    const ser = splitLayout(layout.ser)
    out.push({
      sourceSignal: 'builtin-layouts',
      sourceParam: placeholder,
      index: {
        number: 4,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 2, value: TEXT.encode(placeholder) },
          { number: 2, wire: 0, value: typeCode },
          { number: 3, wire: 0, value: 1 },
          { number: 4, wire: 0, value: s },
          { number: 5, wire: 0, value: m },
          { number: 6, wire: 0, value: r }
        ])
      },
      send: {
        number: 102,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 2, value: TEXT.encode(placeholder) },
          { number: 2, wire: 0, value: 1 },
          { number: 3, wire: 2, value: n3WithField2(send.n3, layout.field2 + k) },
          { number: 4, wire: 2, value: send.n4 },
          { number: 8, wire: 0, value: s }
        ])
      },
      monitor: {
        number: 103,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 2, value: TEXT.encode(placeholder) },
          { number: 2, wire: 0, value: 1 },
          { number: 3, wire: 2, value: n3WithField2(mon.n3, layout.field2 + 3 + k) },
          { number: 4, wire: 2, value: mon.n4 },
          { number: 8, wire: 0, value: m }
        ])
      },
      server: {
        number: 102,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 2, value: TEXT.encode(placeholder) },
          { number: 2, wire: 0, value: 1 },
          { number: 3, wire: 2, value: n3WithField2(ser.n3, layout.field2 + k) },
          { number: 4, wire: 2, value: ser.n4 },
          { number: 8, wire: 0, value: r }
        ])
      },
      // 第四份「发送客户端脚本信号」定义的参数条目：描述符与 send 同型（2026-10-25
      // 样本 1073741827 zaowu_probe：clientScript 与 send 的 n4 逐字节相同，只差序号
      // field2 与 pin），序号从 1 起（0 = 固定「目标玩家」），pin = 目标玩家 + 1 + k。
      clientScript: {
        number: 102,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 2, value: TEXT.encode(placeholder) },
          { number: 2, wire: 0, value: 1 },
          { number: 3, wire: 2, value: n3WithField2(send.n3, 1 + k) },
          { number: 4, wire: 2, value: send.n4 },
          { number: 8, wire: 0, value: CLIENT_SCRIPT_PINS.target + 1 + k }
        ])
      }
    })
  }
  return out
}

// Merge map-derived templates with builtin ones for the spec's types.
// Same-type repeats beyond the map's templates are generated by the builtin
// generator (+1k pins, field2 = global index) for every type — 2026-09-02
// 四轮编辑器差分实证（evidence ~/genshin-ts-evidence/node-graph-logic/signals/
// 2026-09-02-repeat-param-pins/）：n3 field2 = 参数全局序号（send/ser 0-based、
// mon +3，跨类型连续），n4 = 类型模板字节与序号无关，pin 具体值引擎不校验
// （编辑器自身分配即无固定步长）。旧「非 str 重复 fail-closed 要求 donor」作废。
// Map-derived slots with identical pin triplets are the editor's cross-signal
// shared-slot form (工具_系列 share 90/109/122). Reusing one slot for two params
// of the SAME signal has no editor precedent (R1–R4: every param gets its own
// pin) and no engine-verification evidence, so fallback dedupes by pins before
// letting the builtin generator fill repeats.
function dedupeByPins(templates: readonly ParamTemplates[]): ParamTemplates[] {
  const seen = new Set<string>()
  return templates.filter((t) => {
    const f = message(t.index, 'param index entry')
    const key = [4, 5, 6].map((n) => varint(f, n) ?? -1).join('/')
    if (seen.has(key)) return false
    seen.add(key)
    return true
  })
}

function mergePoolFor(params: readonly SignalRegistrationParam[], mapPool: SignalPool): SignalPool {
  const byType = new Map(mapPool.byType)
  for (const [type, count] of paramTypeCounts(params)) {
    const deduped = dedupeByPins(mapPool.byType.get(type) ?? [])
    const missing = count - deduped.length
    // Always write back the deduped pool: a map with many cross-signal shared
    // slots (e.g. three signals all referencing float 90/109/122) otherwise
    // hands identical pins to same-signal repeat params.
    byType.set(
      type,
      missing > 0
        ? [...deduped, ...builtinTemplatesFor(type, missing, deduped.length)]
        : deduped
    )
  }
  return { byType }
}

// Build a synthetic donor template (entry + three definitions) for the builtin
// path. Definitions reuse the same builder the donor path uses, so param
// cloning, pin assignment and index assembly stay on one code path.
function builtinFixedEntry(fixed: { name: string; n3: string; n4: string; pin: number }): WireField {
  return {
    number: 103,
    wire: 2,
    value: emitWireMessage([
      { number: 1, wire: 2, value: TEXT.encode(fixed.name) },
      { number: 2, wire: 0, value: 1 },
      { number: 3, wire: 2, value: hexToBytes(fixed.n3) },
      { number: 4, wire: 2, value: hexToBytes(fixed.n4) },
      { number: 8, wire: 0, value: fixed.pin }
    ])
  }
}

// Fixed input/output pin entries (byte-verbatim from verify_ping, fresh-map
// canonical pins). n100/n101 pins: send 3/5, monitor 13, server 19/20; the
// extra server pin (field 106, no name) uses pin 45.
function builtinPins100(kind: 'send' | 'ser'): WireField {
  const pin = kind === 'send' ? 3 : 19
  return {
    number: 100,
    wire: 2,
    value: emitWireMessage([
      { number: 2, wire: 0, value: 1 },
      { number: 3, wire: 2, value: hexToBytes('08 01') },
      { number: 4, wire: 2, value: emitWireMessage([]) },
      { number: 8, wire: 0, value: pin }
    ])
  }
}
function builtinPins101(kind: 'send' | 'mon' | 'ser'): WireField {
  const pin = kind === 'send' ? 5 : kind === 'mon' ? 13 : 20
  return {
    number: 101,
    wire: 2,
    value: emitWireMessage([
      { number: 2, wire: 0, value: 1 },
      { number: 3, wire: 2, value: hexToBytes('08 02') },
      { number: 4, wire: 2, value: emitWireMessage([]) },
      { number: 8, wire: 0, value: pin }
    ])
  }
}
function builtinServerExtraPin(): WireField {
  return {
    number: 106,
    wire: 2,
    value: emitWireMessage([
      { number: 2, wire: 0, value: 1 },
      { number: 3, wire: 2, value: hexToBytes('08 05') },
      { number: 4, wire: 2, value: hexToBytes('08 02 20 03') },
      { number: 5, wire: 2, value: hexToBytes('08 05 10 01 a2 06 04 08 bc 9b 0c') },
      { number: 8, wire: 0, value: 45 }
    ])
  }
}
function builtinSignalDef(kind: 'send' | 'mon' | 'ser', signal: SignalRegistrationSpec): WireField {
  const sendIdentity = encodeNodeIdentity(SERVER_NODE_TYPE, signal.sendId)
  const monIdentity = encodeNodeIdentity(SERVER_NODE_TYPE, signal.monitorId)
  const serverIdentity = encodeNodeIdentity(CLIENT_NODE_TYPE, signal.serverId)
  const clientScriptIdentity =
    signal.clientScriptId !== undefined
      ? encodeNodeIdentity(SERVER_NODE_TYPE, signal.clientScriptId)
      : undefined
  // Verified against the editor's own bytes: send n107 field 3 references the
  // SERVER identity (type 20002); server n107 field 3 references the SEND identity.
  // n4 = 第四份「发送客户端脚本信号」定义（2026-10-25 差分：编辑器三份定义都带它，
  // 缺这份 → 悬空引用 → 试玩校验报「信号有问题」）。
  const inner =
    kind === 'mon'
      ? { 1: 1002, name: signal.name, a: sendIdentity, b: serverIdentity }
      : kind === 'ser'
        ? { 1: 1001, name: signal.name, a: monIdentity, b: sendIdentity }
        : { 1: 1001, name: signal.name, a: monIdentity, b: serverIdentity }
  const mapping: WireField[] = [
    { number: 1, wire: 2, value: TEXT.encode(inner.name) },
    { number: 2, wire: 2, value: inner.a },
    { number: 3, wire: 2, value: inner.b }
  ]
  if (clientScriptIdentity) mapping.push({ number: 4, wire: 2, value: clientScriptIdentity })
  const fields: WireField[] = [
    { number: 1, wire: 0, value: inner[1] },
    {
      // monitor def carries the name under field 102, send/server under 101
      number: kind === 'mon' ? 102 : 101,
      wire: 2,
      value: emitWireMessage(mapping)
    }
  ]
  return { number: 107, wire: 2, value: emitWireMessage(fields) }
}

/** 第四份内置定义「发送客户端脚本信号」的 n107 信号名映射：列出其余三份（send/
 * server/monitor）的节点 id（2026-10-25 样本 1073741834/1073741827 逐字节一致）。 */
function builtinClientScriptSignalDef(signal: SignalRegistrationSpec): WireField {
  return {
    number: 107,
    wire: 2,
    value: emitWireMessage([
      { number: 1, wire: 0, value: 1006 },
      {
        number: 108,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 2, value: TEXT.encode(signal.name) },
          { number: 2, wire: 2, value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.sendId) },
          { number: 3, wire: 2, value: encodeNodeIdentity(CLIENT_NODE_TYPE, signal.serverId) },
          { number: 4, wire: 2, value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.monitorId) }
        ])
      }
    ])
  }
}
const BUILTIN_DISPLAY: Record<'send' | 'mon' | 'ser', { text: string; kind: number }> = {
  send: { text: '发送信号', kind: 1 },
  mon: { text: '监听信号', kind: 2 },
  ser: { text: '向服务器节点图发送信号', kind: 1 }
}

/**
 * 引擎接受的信号版本下限（2026-08-15 最小图三轮差分实证）：
 * 校验范围 = 被玩法图引用的信号；被引用信号数 N 的版本阈值拟合
 * f(N) = max(3, ceil(3N/4))（等价：注册表 identity 记录数 3N / 4 向上取整）。
 * 铁证：N=3 → v2 失败 v3 成功；N=5 → v3 失败 v4 成功；未引用信号（v1）不参与校验；
 * v5 在 N=5 可启动（无上限证据）。CLI 曾固定版本 3，N=5 时低于阈值 4 → 引擎拒绝加载。
 */
function versionFloor(signalCount: number): number {
  return Math.max(3, Math.ceil((signalCount * 3) / 4))
}

function buildBuiltinTemplate(
  signal: SignalRegistrationSpec,
  pool: SignalPool,
  version: number
): { template: SignalIndexEntry; templateDefinitions: WireField[] } {
  if (signal.clientScriptId === undefined) {
    throw new Error('[error] signal needs a client-script definition id')
  }
  const first = signal.params[0]
  const firstTemplates = first ? pool.byType.get(first.type)?.[0] : undefined
  if (first && !firstTemplates) throw new Error(`[error] no layout for parameter type: ${first.type}`)
  const kinds: { kind: 'send' | 'mon' | 'ser' | 'clientScript'; entry?: WireField }[] = [
    { kind: 'send', entry: firstTemplates?.send },
    { kind: 'mon', entry: firstTemplates?.monitor },
    { kind: 'ser', entry: firstTemplates?.server },
    { kind: 'clientScript', entry: firstTemplates?.clientScript }
  ]
  const templateDefinitions = kinds.map(({ kind, entry }) => {
    if (kind === 'clientScript') {
      return builtinClientScriptDefinition(signal, version, entry)
    }
    const id =
      kind === 'send' ? signal.sendId : kind === 'mon' ? signal.monitorId : signal.serverId
    const identity = encodeNodeIdentity(
      kind === 'ser' ? CLIENT_NODE_TYPE : SERVER_NODE_TYPE,
      id
    )
    const root: WireField[] = [
      {
        number: 4,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 2, value: identity },
          { number: 2, wire: 2, value: kind === 'ser' ? BUILTIN_SERVER_F4_N2 : identity },
          { number: 4, wire: 2, value: emitWireMessage([]) },
          { number: 5, wire: 0, value: version }
        ])
      }
    ]
    if (kind !== 'mon') root.push(builtinPins100(kind))
    root.push(builtinPins101(kind))
    if (kind === 'mon') {
      for (const fixed of BUILTIN_MONITOR_FIXED) root.push(builtinFixedEntry(fixed))
    }
    if (entry) root.push(entry)
    if (kind === 'ser') root.push(builtinServerExtraPin())
    root.push({
      number: 106,
      wire: 2,
      value: emitWireMessage([
        { number: 1, wire: 2, value: TEXT.encode('信号名') },
        ...(kind === 'ser'
          ? [
              { number: 2, wire: 0, value: 1 },
              { number: 3, wire: 2, value: hexToBytes('08 05 10 01') }
            ]
          : []),
        { number: 4, wire: 2, value: namePinWithSignal(hexToBytes(BUILTIN_NAMEPIN_N4[kind]), signal.name) },
        { number: 5, wire: 2, value: hexToBytes('08 06 10 01') },
        { number: 8, wire: 0, value: BUILTIN_NAMEPIN_PINS[kind] }
      ])
    })
    root.push(builtinSignalDef(kind, signal))
    root.push({ number: 200, wire: 2, value: TEXT.encode(BUILTIN_DISPLAY[kind].text) })
    root.push({ number: 203, wire: 0, value: BUILTIN_DISPLAY[kind].kind })
    root.push({ number: 204, wire: 0, value: 8 })
    return { number: 2, wire: 2, value: emitWireMessage([{ number: 1, wire: 2, value: emitWireMessage(root) }]) }
  })
  const entryFields: WireField[] = [
    { number: 1, wire: 2, value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.sendId) },
    { number: 2, wire: 2, value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.monitorId) },
    { number: 3, wire: 2, value: TEXT.encode(signal.name) }
  ]
  if (firstTemplates) {
    entryFields.push({ number: 4, wire: 2, value: firstTemplates.index.value })
  }
  entryFields.push(
    { number: 6, wire: 0, value: version },
    { number: 7, wire: 2, value: encodeNodeIdentity(CLIENT_NODE_TYPE, signal.serverId) },
    { number: 9, wire: 2, value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.clientScriptId) }
  )
  const template: SignalIndexEntry = {
    field: { number: 3, wire: 2, value: emitWireMessage(entryFields) },
    name: signal.name,
    params: [...signal.params],
    identity: { sendId: signal.sendId, monitorId: signal.monitorId, serverId: signal.serverId },
    clientScriptId: signal.clientScriptId,
    paramEntries: firstTemplates ? [firstTemplates.index] : [],
    // builtin 布局的版本 = versionFloor(注册后信号数)（2026-08-15 最小图三轮差分：
    // 版本阈值随被引用信号数增长，f(N)=max(3,ceil(3N/4))），与 f6 及定义 #4 field5 一致。
    signalVersion: version
  }
  return { template, templateDefinitions }
}

/** 把第四份定义的 pin 序号归一为规范值（f100 输入流 1 / f101 输出流 2 / 信号名 4 /
 * 目标玩家 6 / 信号参数 7+k）。donor 克隆来的定义带着 donor 地图的 pin 号（2026-10-25
 * 实测样本：zaowu_probe 的 4th def 目标玩家 pin=9，而规范值 6），不归一就与编辑器产物
 * 差一个 varint。pin 数值引擎不校验（见 builtinTemplatesFor 注释），归一纯粹为字节对拍。 */
function normalizeClientScriptPins(
  wrapper: WireField,
  params: readonly SignalRegistrationParam[]
): WireField {
  const wrapperFields = message(wrapper, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return wrapper
  const root = message(inner, 'signal definition')
  const withPin = (field: WireField, pin: number, label: string): WireField => {
    const sub = message(field, label)
    const next = sub.some((entry) => entry.number === 8 && entry.wire === 0)
      ? sub.map((entry) => (entry.number === 8 && entry.wire === 0 ? { ...entry, value: pin } : entry))
      : [...sub, { number: 8, wire: 0, value: pin }]
    return { ...field, value: emitWireMessage(next) }
  }
  const paramPins = new Map<string, number>()
  params.forEach((param, index) => {
    paramPins.set(param.name, CLIENT_SCRIPT_PINS.target + 1 + index)
  })
  const nextRoot = root.map((field) => {
    if (field.wire !== 2) return field
    if (field.number === 100) return withPin(field, CLIENT_SCRIPT_PINS.inflow, 'client-script inflow')
    if (field.number === 101) return withPin(field, CLIENT_SCRIPT_PINS.outflow, 'client-script outflow')
    if (field.number === 106 && subParamName(field) === undefined) {
      const name = text(message(field, 'client-script name pin'), 1)
      if (name === '信号名') return withPin(field, CLIENT_SCRIPT_PINS.name, 'client-script name pin')
      return field
    }
    if (field.number === 102) {
      const name = subParamName(field)
      if (name === undefined) return field
      if (CLIENT_SCRIPT_FIXED_PARAMS.has(name)) {
        return withPin(field, CLIENT_SCRIPT_PINS.target, 'client-script target pin')
      }
      const pin = paramPins.get(name)
      return pin === undefined ? field : withPin(field, pin, 'client-script param pin')
    }
    return field
  })
  return {
    ...wrapper,
    value: emitWireMessage(
      wrapperFields.map((field) =>
        field === inner ? { ...field, value: emitWireMessage(nextRoot) } : field
      )
    )
  }
}

/** 第四份内置定义「发送客户端脚本信号」的 builtin 形态（无 donor 时）。
 * 字节骨架取自编辑器 0 参数信号样本（地图 1073741834）：f4 身份 / f100 输入流 pin1 /
 * f101 输出流 pin2 / f102「目标玩家」pin6 / [信号参数 pin 7..] / f106 信号名 pin4 /
 * f107 映射 / f200 名 / f203=1 / f204=8。带参数时参数条目由 buildDefinition 用
 * pool 的 clientScript 模板重建（pin 7+k，序号 1+k；样本 1073741827 同构）。 */
function builtinClientScriptDefinition(
  signal: SignalRegistrationSpec,
  version: number,
  entry: WireField | undefined
): WireField {
  const identity = encodeNodeIdentity(SERVER_NODE_TYPE, signal.clientScriptId!)
  const pin = (number: number, tag: string, index: number): WireField => ({
    number,
    wire: 2,
    value: emitWireMessage([
      { number: 2, wire: 0, value: 1 },
      { number: 3, wire: 2, value: hexToBytes(tag) },
      { number: 4, wire: 2, value: emitWireMessage([]) },
      { number: 8, wire: 0, value: index }
    ])
  })
  const root: WireField[] = [
    {
      number: 4,
      wire: 2,
      value: emitWireMessage([
        { number: 1, wire: 2, value: identity },
        { number: 2, wire: 2, value: identity },
        { number: 4, wire: 2, value: emitWireMessage([]) },
        { number: 5, wire: 0, value: version }
      ])
    },
    pin(100, '08 01', CLIENT_SCRIPT_PINS.inflow),
    pin(101, '08 02', CLIENT_SCRIPT_PINS.outflow),
    {
      number: 102,
      wire: 2,
      value: emitWireMessage([
        { number: 1, wire: 2, value: TEXT.encode('目标玩家') },
        { number: 2, wire: 0, value: 1 },
        { number: 3, wire: 2, value: hexToBytes(CLIENT_SCRIPT_TARGET_N3) },
        { number: 4, wire: 2, value: hexToBytes(CLIENT_SCRIPT_TARGET_N4) },
        { number: 8, wire: 0, value: CLIENT_SCRIPT_PINS.target }
      ])
    }
  ]
  if (entry) root.push(entry)
  root.push({
    number: 106,
    wire: 2,
    value: emitWireMessage([
      { number: 1, wire: 2, value: TEXT.encode('信号名') },
      {
        number: 4,
        wire: 2,
        value: namePinWithSignal(hexToBytes(BUILTIN_NAMEPIN_N4.send), signal.name)
      },
      { number: 5, wire: 2, value: hexToBytes('08 06 10 01') },
      { number: 8, wire: 0, value: CLIENT_SCRIPT_PINS.name }
    ])
  })
  root.push(builtinClientScriptSignalDef(signal))
  root.push({ number: 200, wire: 2, value: TEXT.encode(CLIENT_SCRIPT_DISPLAY) })
  root.push({ number: 203, wire: 0, value: 1 })
  root.push({ number: 204, wire: 0, value: 8 })
  return {
    number: 2,
    wire: 2,
    value: emitWireMessage([{ number: 1, wire: 2, value: emitWireMessage(root) }])
  }
}

function cloneParamEntry(template: WireField, oldName: string, newName: string): WireField {
  return {
    ...template,
    value: transformMessage(template.value as Uint8Array, (field) => {
      if (field.wire === 2) {
        const current = printableWireText(field.value as Uint8Array)
        if (current === oldName) return { ...field, value: TEXT.encode(newName) }
      }
      return field
    })
  }
}

// 参数条目的 n3 描述符 field2 = 参数在信号内的全局序号（2026-08-16 灯阵差分实证：
// send/server 参数 = 序号（0 省略字段）；monitor 参数 = 3 + 序号，前 3 个固定字段
// （事件源实体/事件源GUID/信号来源实体）占 0/1/2；第四份「发送客户端脚本信号」定义
// 的首个输入固定是「目标玩家」占 0，信号参数从 1 起（2026-10-25 样本 1073741827）。
function rewriteParamN3Field2(entry: WireField, kind: DefinitionKind, paramIndex: number): WireField {
  if (entry.wire !== 2 || entry.number !== 102 && entry.number !== 103) return entry
  const sub = message(entry, 'parameter entry')
  const n3 = sub.find((field) => field.number === 3 && field.wire === 2)
  if (!n3) return entry
  const field2 =
    kind === 'monitor' ? 3 + paramIndex : kind === 'clientScript' ? 1 + paramIndex : paramIndex
  const n3Fields = message(n3, 'parameter n3 descriptor')
  const next = field2 === 0
    ? n3Fields.filter((field) => !(field.number === 2 && field.wire === 0))
    : n3Fields.some((field) => field.number === 2 && field.wire === 0)
      ? n3Fields.map((field) => (field.number === 2 && field.wire === 0 ? { ...field, value: field2 } : field))
      : [...n3Fields, { number: 2, wire: 0, value: field2 }].sort((a, b) => a.number - b.number)
  const nextN3 = { ...n3, value: emitWireMessage(next) }
  return {
    ...entry,
    value: emitWireMessage(sub.map((field) => (field === n3 ? nextN3 : field)))
  }
}

/** 改写条目/引脚消息里的 pinIndex（字段 8 varint）。 */
function withPinIndex(entry: WireField, pin: number): WireField {
  if (entry.wire !== 2) return entry
  const sub = message(entry, 'signal definition pin entry')
  const next = sub.some((field) => field.number === 8 && field.wire === 0)
    ? sub.map((field) => (field.number === 8 && field.wire === 0 ? { ...field, value: pin } : field))
    : [...sub, { number: 8, wire: 0, value: pin }]
  return { ...entry, value: emitWireMessage(next) }
}

function replaceInFixed(
  data: Uint8Array,
  template: SignalIndexEntry,
  spec: SignalRegistrationSpec
): Uint8Array {
  const idMap = new Map<number, number>([
    [template.identity.sendId, spec.sendId],
    [template.identity.monitorId, spec.monitorId],
    [template.identity.serverId, spec.serverId]
  ])
  // 第四份定义自己的 id 也出现在它的身份字段 #4 与其余三份的 n107 映射里，必须一起重写。
  if (template.clientScriptId !== undefined && spec.clientScriptId !== undefined) {
    idMap.set(template.clientScriptId, spec.clientScriptId)
  }
  return transformMessage(data, (field) => {
    if (field.wire === 0 && field.number === 5 && idMap.has(field.value as number)) {
      return { ...field, value: idMap.get(field.value as number)! }
    }
    if (field.wire === 2) {
      const current = printableWireText(field.value as Uint8Array)
      if (current === template.name) return { ...field, value: TEXT.encode(spec.name) }
    }
    return field
  })
}

// Signal node IDs live in the 0x60000000 segment; the editor assigns them
// consecutively per registered signal (send, monitor, server). The builtin
// send/monitor/sendServer definitions occupy 1610612738..1610612740, so
// auto-assignment starts after the highest occupied ID and is therefore
// guaranteed collision-free (IDs carry no semantics, only uniqueness).
// 第四份「发送客户端脚本信号」走自己的段（0x60000001 起，见 CLIENT_SCRIPT_ID_BASE），
// 在调用前用 assignClientScriptId 分配好后随输入传入。
function assignSignalIds(
  spec: SignalRegistrationInput,
  occupiedIds: ReadonlySet<number>
): SignalRegistrationSpec {
  const provided = [spec.sendId, spec.monitorId, spec.serverId].filter((id) => id !== undefined)
  if (provided.length > 0 && provided.length < 3) {
    throw new Error(
      '[error] provide all three of sendId/monitorId/serverId or none (auto-assigned)'
    )
  }
  if (provided.length === 3) {
    return { ...spec, sendId: spec.sendId!, monitorId: spec.monitorId!, serverId: spec.serverId! }
  }
  const base = occupiedIds.size > 0 ? Math.max(...occupiedIds) : 1610612740
  const sendId = base + 1
  return { ...spec, sendId, monitorId: sendId + 1, serverId: sendId + 2 }
}

// 四个 id（含第四份定义）必须互不相同且都不被占用。
function validateIds(spec: SignalRegistrationSpec, occupiedIds: ReadonlySet<number>): void {
  const ids = [spec.sendId, spec.monitorId, spec.serverId, spec.clientScriptId].filter(
    (id): id is number => id !== undefined
  )
  if (ids.some((id) => !Number.isSafeInteger(id) || id <= 0) || new Set(ids).size !== ids.length) {
    throw new Error(
      '[error] sendId, monitorId, serverId and clientScriptId must be distinct positive safe integers'
    )
  }
  for (const id of ids) {
    if (occupiedIds.has(id)) throw new Error(`[error] signal node ID already occupied: ${id}`)
  }
}

function validateSpec(spec: SignalRegistrationSpec, pool: SignalPool): void {
  if (!spec.name.trim()) throw new Error('[error] signal name is required')
  const ids = [spec.sendId, spec.monitorId, spec.serverId]
  if (ids.some((id) => !Number.isSafeInteger(id) || id <= 0) || new Set(ids).size !== ids.length) {
    throw new Error(
      '[error] sendId, monitorId and serverId must be distinct positive safe integers'
    )
  }  const names = new Set<string>()
  const typeCounts = new Map<SignalParamType, number>()
  for (const param of spec.params) {
    if (!param.name.trim() || names.has(param.name)) {
      throw new Error(`[error] duplicate or empty signal parameter name: ${param.name}`)
    }
    names.add(param.name)
    if (param.type === 'faction' || param.type === 'faction_list') {
      throw new Error(`[error] unsupported editor signal parameter type: ${param.type}`)
    }
    const templates = pool.byType.get(param.type)
    if (!templates?.length) {
      throw new Error(
        `[error] no template entry for parameter type "${param.type}" in this map; register it first via the editor`
      )
    }
    const count = (typeCounts.get(param.type) ?? 0) + 1
    typeCounts.set(param.type, count)
    if (count > templates.length) {
      throw new Error(
        `[error] parameter type "${param.type}" needs ${count} distinct layouts, ` +
          `but the template GIL provides ${templates.length}`
      )
    }
  }
}

function buildIndexEntry(
  template: SignalIndexEntry,
  spec: SignalRegistrationSpec,
  pool: SignalPool
): WireField {
  const value = message(template.field, 'signal index entry')
  let paramSlot = 0
  const typeOffsets = new Map<SignalParamType, number>()
  const templateFor = (param: SignalRegistrationParam) => {
    const offset = typeOffsets.get(param.type) ?? 0
    typeOffsets.set(param.type, offset + 1)
    return pool.byType.get(param.type)![offset]
  }
  const rebuilt = value.flatMap((field) => {
    if (field.number === 1) {
      return [{ ...field, value: encodeNodeIdentity(SERVER_NODE_TYPE, spec.sendId) }]
    }
    if (field.number === 2) {
      return [{ ...field, value: encodeNodeIdentity(SERVER_NODE_TYPE, spec.monitorId) }]
    }
    if (field.number === 3) return [{ ...field, value: TEXT.encode(spec.name) }]
    if (field.number === 7) {
      return [{ ...field, value: encodeNodeIdentity(CLIENT_NODE_TYPE, spec.serverId) }]
    }
    // 模板条目已带 f9（builtin 模板 / 编辑器样本）时原地改写，不重复追加。
    if (field.number === 9 && field.wire === 2) {
      return spec.clientScriptId === undefined
        ? []
        : [{ ...field, value: encodeNodeIdentity(SERVER_NODE_TYPE, spec.clientScriptId) }]
    }
    if (field.number !== 4 || field.wire !== 2) return [field]
    if (paramSlot > 0) return []
    paramSlot++
    return spec.params.map((param) => {
      const templates = templateFor(param)
      return cloneParamEntry(templates.index, templates.sourceParam, param.name)
    })
  })
  // 模板信号**一个参数都没有**时（条目里没有 f4 槽位），上面的 flatMap 永远走不到参数插入点，
  // 新参数会被静默丢弃（2026-11-29 实证：给零参信号 tetris_settle 加 who:entity，读回仍是 0 参数）。
  // 补一条：按编辑器顺序（f3 信号名之后、f6 版本之前）追加参数条目。
  if (!value.some((field) => field.number === 4 && field.wire === 2) && spec.params.length > 0) {
    const inserts = spec.params.map((param) => {
      const templates = templateFor(param)
      return cloneParamEntry(templates.index, templates.sourceParam, param.name)
    })
    const at = rebuilt.findIndex((field) => field.number >= 6)
    rebuilt.splice(at === -1 ? rebuilt.length : at, 0, ...inserts)
  }
  // 条目 f9 = 第四份内置定义（「发送客户端脚本信号」）的节点 identity（编辑器顺序：
  // 1 send / 2 monitor / 3 name / 4..4+n params / 6 version / 7 server / 9 clientScript）。
  // 模板没有 f9 字段时（donor 侧老地图）追加在末尾，与编辑器顺序一致。
  if (
    spec.clientScriptId !== undefined &&
    !rebuilt.some((field) => field.number === 9 && field.wire === 2)
  ) {
    rebuilt.push({
      number: 9,
      wire: 2,
      value: encodeNodeIdentity(SERVER_NODE_TYPE, spec.clientScriptId)
    })
  }
  return { ...template.field, value: emitWireMessage(rebuilt) }
}

function buildDefinition(
  main: WireField,
  kind: DefinitionKind,
  template: SignalIndexEntry,
  spec: SignalRegistrationSpec,
  pool: SignalPool
): WireField {
  const wrapperFields = message(main, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) throw new Error(`[error] incomplete template signal definition: ${template.name}`)
  const root = message(inner, 'signal definition')
  let paramSlot = 0
  const typeOffsets = new Map<SignalParamType, number>()
  const emitParams = () =>
    spec.params.map((param, paramIndex) => {
      const offset = typeOffsets.get(param.type) ?? 0
      typeOffsets.set(param.type, offset + 1)
      const templates = pool.byType.get(param.type)?.[offset]
      // 第四份定义的参数条目与 send 同型（只差 pin 与序号）；pool 里没有 clientScript
      // 模板时（donor 缺第四份定义 / 地图模板未带），退回 send 形状并给规范 pin。
      const useSendShape = kind === 'clientScript' && !templates?.clientScript
      const entry = templates?.[kind] ?? (useSendShape ? templates?.send : undefined)
      if (!templates || !entry) {
        throw new Error(`[error] no ${kind} template entry for parameter type: ${param.type}`)
      }
      const cloned = cloneParamEntry(entry, templates.sourceParam, param.name)
      const ordinal = rewriteParamN3Field2(cloned, kind, paramIndex)
      return useSendShape ? withPinIndex(ordinal, CLIENT_SCRIPT_PINS.target + 1 + paramIndex) : ordinal
    })
  const rebuilt = root.flatMap((sub) => {
    const name = sub.wire === 2 ? subParamName(sub) : undefined
    const isParam =
      !!name &&
      (kind === 'monitor'
        ? sub.number === 103 && !MONITOR_FIXED_OUTPUTS.has(name)
        : kind === 'clientScript'
          ? sub.number === 102 && !CLIENT_SCRIPT_FIXED_PARAMS.has(name)
          : sub.number === 102)
    if (!isParam) {
      return [
        {
          ...sub,
          value:
            sub.wire === 2 && printableWireText(sub.value as Uint8Array) === undefined
              ? replaceInFixed(sub.value as Uint8Array, template, spec)
              : sub.value
        }
      ]
    }
    if (paramSlot > 0) return []
    paramSlot++
    return emitParams()
  })
  // 零参模板：定义里没有参数条目可替换 ⇒ 上面的 flatMap 走不到插入点。
  // 按编辑器顺序把新参数插在 f106（信号名 pin）之前（2026-11-29 tetris_settle 实证）。
  if (paramSlot === 0 && spec.params.length > 0) {
    const at = rebuilt.findIndex((field) => field.number === 106)
    rebuilt.splice(at === -1 ? rebuilt.length : at, 0, ...emitParams())
  }
  return {
    ...main,
    value: emitWireMessage(
      wrapperFields.map((field) =>
        field === inner ? { ...field, value: emitWireMessage(rebuilt) } : field
      )
    )
  }
}

/**
 * 把 CompositeDef 身份字段 #4 的最后一个 field5 varint 改写为指定版本。
 * 引擎要求三份定义的 #4 field5 与注册表条目 signalVersion 一致（2026-08-15 灯阵实证：
 * repair 复刻模板 field5=2 但条目 signalVersion=3 → 引擎拒绝加载 → 启动失败）。
 * #4 内 field5 可能多次出现（如 42B 身份块内 28 85 80 80 80 06 后另有版本字段 28 xx），
 * 只改写最后一个 occurrence（版本字段），其余保持。
 */
function rewriteDefinitionVersion(main: WireField, version: number): WireField {
  const wrapperFields = message(main, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return main
  const root = message(inner, 'signal definition')
  const nextRoot = root.map((sub) => {
    if (sub.number !== 4 || sub.wire !== 2) return sub
    const idFields = message(sub, 'signal definition identity')
    const lastIndex = idFields.map((f) => f.number).lastIndexOf(5)
    if (lastIndex < 0 || idFields[lastIndex].wire !== 0) return sub
    const next = [...idFields]
    next[lastIndex] = { ...next[lastIndex], value: version }
    return { ...sub, value: emitWireMessage(next) }
  })
  return {
    ...main,
    value: emitWireMessage(
      wrapperFields.map((field) =>
        field === inner ? { ...field, value: emitWireMessage(nextRoot) } : field
      )
    )
  }
}

/** 读 CompositeDef 身份字段 #4 的最后一个 field5（版本字段）。 */
function definitionVersion(main: WireField): number | undefined {
  const wrapperFields = message(main, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return undefined
  const root = message(inner, 'signal definition')
  const idMsg = root.find((sub) => sub.number === 4 && sub.wire === 2)
  if (!idMsg) return undefined
  const f5s = message(idMsg, 'signal definition identity').filter(
    (f) => f.number === 5 && f.wire === 0
  )
  const last = f5s.at(-1)
  return last ? (last.value as number) : undefined
}

/**
 * 改写注册表条目的 signalVersion（f6）。引擎要求条目 f6 与三份定义 #4 field5 一致，
 * 且 vec3 信号版本 >=3（2026-08-15 最小图实证：版本 2 被拒绝、3/4 均可加载）。
 */
function withSignalVersion(entryField: WireField, version: number): WireField {
  const fields = message(entryField, 'signal index entry')
  const next = fields.map((field) =>
    field.number === 6 && field.wire === 0 ? { ...field, value: version } : field
  )
  return { ...entryField, value: emitWireMessage(next) }
}

function containsText(data: Uint8Array, expected: string, depth = 0): boolean {
  if (depth > 8) return false
  for (const field of parseWireMessage(data) ?? []) {
    if (field.wire !== 2) continue
    const value = field.value as Uint8Array
    const candidate = printableWireText(value)
    if (
      candidate === expected ||
      (candidate === undefined && containsText(value, expected, depth + 1))
    ) {
      return true
    }
  }
  return false
}

function definitionNamePinIndex(wrapper: WireField, signalName: string): number | undefined {
  const wrapperFields = message(wrapper, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return undefined
  const root = message(inner, 'signal definition')
  for (const field of root.filter((entry) => entry.number === 106 && entry.wire === 2)) {
    if (!containsText(field.value as Uint8Array, signalName)) continue
    const pinIndex = varint(message(field, 'signal name pin layout'), 8)
    if (pinIndex !== undefined) return pinIndex
  }
  return undefined
}

function definitionTexts(wrapper: WireField): string[] {
  if (wrapper.number !== 2 || wrapper.wire !== 2) return []
  const wrapperFields = message(wrapper, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return []
  const found: string[] = []
  const visit = (data: Uint8Array) => {
    for (const field of fields(data, 'signal definition')) {
      if (field.wire !== 2) continue
      const value = field.value as Uint8Array
      const candidate = printableWireText(value)
      if (candidate) found.push(candidate)
      else visit(value)
    }
  }
  visit(inner.value as Uint8Array)
  return found
}

function definitionNodeId(wrapper: WireField): number | undefined {
  if (wrapper.number !== 2 || wrapper.wire !== 2) return undefined
  const wrapperFields = message(wrapper, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return undefined
  const root = message(inner, 'signal definition')
  const id = root.find((field) => field.number === 4 && field.wire === 2)
  if (!id) return undefined
  const generic = message(id, 'signal definition id').find(
    (field) => field.number === 1 && field.wire === 2
  )
  return generic ? nodeIdentity(generic.value as Uint8Array).id : undefined
}

/** 复合定义显示名（定义根字段 200 的字符串）；非定义字段返回 undefined。 */
function definitionDisplayName(wrapper: WireField): string | undefined {
  if (wrapper.number !== 2 || wrapper.wire !== 2) return undefined
  const wrapperFields = message(wrapper, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return undefined
  return text(message(inner, 'signal definition'), 200)
}

/** 地图里所有已占用的定义节点 id（含孤儿定义），用于第四份定义的 id 分配。 */
function occupiedDefinitionIds(top: readonly WireField[]): Set<number> {
  const ids = new Set<number>()
  for (const field of top) {
    const id = definitionNodeId(field)
    if (id !== undefined) ids.add(id)
  }
  return ids
}

/** 第四份定义「发送客户端脚本信号」的 id：0x60000001 起取第一个未占用（编辑器分配
 * 段与 send/monitor/server 的 0x60000005 起分开，见 CLIENT_SCRIPT_ID_BASE 注释）。 */
function assignClientScriptId(occupied: ReadonlySet<number>): number {
  let id = CLIENT_SCRIPT_ID_BASE
  while (occupied.has(id)) id += 1
  return id
}

/** 目标地图/模板地图里的第四份内置定义（按显示名定位；多信号地图会有多份，按 id 或
 * n107 引用配对，见 findClientScriptDefinitionFor）。 */
function findClientScriptDefinition(top: readonly WireField[]): WireField | undefined {
  return top.find((field) => definitionDisplayName(field) === CLIENT_SCRIPT_DISPLAY)
}

/** 精确配对某信号的第四份定义：优先 f9 给出的 id，其次 n107 引用关系（编辑器老地图
 * 的条目可能没有 f9），只有一个候选时退回它（单信号地图的常态）。 */
function findClientScriptDefinitionFor(
  top: readonly WireField[],
  identity: SignalIdentity,
  clientScriptId?: number
): WireField | undefined {
  const candidates = top.filter(
    (field) => definitionDisplayName(field) === CLIENT_SCRIPT_DISPLAY
  )
  if (candidates.length === 0) return undefined
  if (clientScriptId !== undefined) {
    const byId = candidates.find((field) => definitionNodeId(field) === clientScriptId)
    if (byId) return byId
  }
  const own = [identity.sendId, identity.monitorId, identity.serverId]
  const byReference = candidates.find((field) => {
    const refs = new Set(definitionReferenceIds(field))
    return own.some((id) => refs.has(id))
  })
  if (byReference) return byReference
  return candidates.length === 1 ? candidates[0] : undefined
}

/** 定义 n107（信号名映射）里引用的全部节点 id（含第四份定义）。 */
function definitionReferenceIds(wrapper: WireField): number[] {
  if (wrapper.number !== 2 || wrapper.wire !== 2) return []
  const wrapperFields = message(wrapper, 'signal definition wrapper')
  const inner = wrapperFields.find((field) => field.number === 1 && field.wire === 2)
  if (!inner) return []
  const mapping = message(inner, 'signal definition').find(
    (field) => field.number === 107 && field.wire === 2
  )
  if (!mapping) return []
  const found = new Set<number>()
  const visit = (data: Uint8Array, depth = 0): void => {
    if (depth > 4) return
    for (const field of fields(data, 'signal definition mapping')) {
      if (field.wire === 0 && field.number === 5 && typeof field.value === 'number') {
        found.add(field.value)
      } else if (field.wire === 2 && printableWireText(field.value as Uint8Array) === undefined) {
        visit(field.value as Uint8Array, depth + 1)
      }
    }
  }
  visit(mapping.value as Uint8Array)
  return [...found]
}

/** 从三份定义（或本图已有定义）的 n107 信号名映射里认出被引用的第四份定义 id ——
 * 它不是该信号的 send/monitor/server，且落在 0x6000000x 第四份 id 段。
 * 旧地图/旧 CLI 产物只有引用、没有定义实体，这个函数正是用来发现那种悬空引用。 */
function referencedClientScriptId(
  wrappers: readonly WireField[],
  identity: SignalIdentity
): number | undefined {
  const own = new Set([identity.sendId, identity.monitorId, identity.serverId])
  const found = new Set<number>()
  for (const wrapper of wrappers) {
    for (const id of definitionReferenceIds(wrapper)) {
      if (id >= CLIENT_SCRIPT_ID_BASE && !own.has(id)) found.add(id)
    }
  }
  return found.size === 1 ? [...found][0] : undefined
}

/** 第四份定义按 n107 引用与信号配对：编辑器老地图的注册表条目可能没有 f9
 * （2026-10-25 样本 1073741827 就是这样），只能靠定义之间的引用关系认领。 */
function matchClientScriptDefinition(
  clientScriptDefs: readonly WireField[],
  identity: SignalIdentity
): number | undefined {
  const own = [identity.sendId, identity.monitorId, identity.serverId]
  for (const wrapper of clientScriptDefs) {
    const refs = new Set(definitionReferenceIds(wrapper))
    if (own.some((id) => refs.has(id))) return definitionNodeId(wrapper)
  }
  return undefined
}

function header(bytes: Uint8Array) {
  if (bytes.length < 24) throw new Error('[error] invalid GIL size')
  return {
    schema: readUint32BE(bytes, 4),
    headTag: readUint32BE(bytes, 8),
    fileType: readUint32BE(bytes, 12),
    tailTag: readUint32BE(bytes, bytes.length - 4)
  }
}

function readSignalSource(bytes: Uint8Array): {
  sourceHeader: ReturnType<typeof header>
  sourceRoot: WireField[]
  topField: WireField
  top: WireField[]
  index: ReturnType<typeof signalIndex>
  entries: SignalIndexEntry[]
} {
  const sourceHeader = header(bytes)
  if (sourceHeader.headTag !== 0x0326 || sourceHeader.tailTag !== 0x0679) {
    throw new Error('[error] invalid GIL header tags')
  }
  const sourcePayload = bytes.slice(20, -4)
  const sourceRoot = fields(sourcePayload, 'GIL payload')
  if (!Buffer.from(emitWireMessage(sourceRoot)).equals(Buffer.from(sourcePayload))) {
    throw new Error('[error] GIL payload is not safely round-trippable')
  }
  const topField = one(sourceRoot, 10, 'top-level field 10')
  const top = message(topField, 'top-level field 10')
  const index = signalIndex(top)
  return { sourceHeader, sourceRoot, topField, top, index, entries: signalEntries(index.fields) }
}

export function repairSignalInGil(input: {
  bytes: Uint8Array
  targetSignalName: string
  templateBytes: Uint8Array
  templateSignalName: string
  expectedParams?: SignalRegistrationParam[]
  /** 显式版本下限（引擎只要求 >= 阈值且条目 f6 == 各定义 #4 field5；编辑器自己的版本
   * 是它内部的单调计数器，做字节对拍时用它对齐）。 */
  version?: number
}): RepairSignalResult {
  const targetSource = readSignalSource(input.bytes)
  const targets = targetSource.entries.filter((entry) => entry.name === input.targetSignalName)
  if (targets.length !== 1) {
    throw new Error(`[error] target signal registry entry is not unique: ${input.targetSignalName}`)
  }
  const target = targets[0]
  if (input.templateSignalName !== target.name) {
    throw new Error('[error] template signal name must match target signal')
  }
  if (
    input.expectedParams &&
    input.expectedParams.map(({ name, type }) => `${name}:${type}`).join('|') !==
      target.params.map(({ name, type }) => `${name}:${type}`).join('|')
  ) {
    throw new Error(`[error] target signal schema mismatch: ${target.name}`)
  }

  const templateSource = readSignalSource(input.templateBytes)
  const templates = templateSource.entries.filter(
    (entry) => entry.name === input.templateSignalName
  )
  if (templates.length !== 1) {
    throw new Error(
      `[error] template signal registry entry is not unique: ${input.templateSignalName}`
    )
  }
  const template = templates[0]
  if (
    template.params.map(({ name, type }) => `${name}:${type}`).join('|') !==
    target.params.map(({ name, type }) => `${name}:${type}`).join('|')
  ) {
    throw new Error(`[error] template signal schema mismatch: ${target.name}`)
  }

  const targetIds = [target.identity.sendId, target.identity.monitorId, target.identity.serverId]
  if (new Set(targetIds).size !== 3) {
    throw new Error(`[error] target signal identity conflict: ${target.name}`)
  }
  const targetDefinitions = new Map<number, WireField>()
  for (const id of targetIds) {
    const matches = targetSource.top.filter(
      (field) => field.number === 2 && definitionNodeId(field) === id
    )
    if (matches.length !== 1) {
      throw new Error(`[error] target signal definition cannot be uniquely located: ${id}`)
    }
    targetDefinitions.set(id, matches[0])
  }

  const templateIds = [
    template.identity.sendId,
    template.identity.monitorId,
    template.identity.serverId
  ]
  if (new Set(templateIds).size !== 3) {
    throw new Error(`[error] template signal identity conflict: ${template.name}`)
  }
  const templateDefinitions = new Map<number, WireField>()
  for (const id of templateIds) {
    const matches = templateSource.top.filter(
      (field) =>
        field.number === 2 &&
        definitionNodeId(field) === id &&
        definitionTexts(field).includes(template.name)
    )
    if (matches.length !== 1) {
      throw new Error(`[error] incomplete template signal definition: ${id}`)
    }
    if (definitionNamePinIndex(matches[0], template.name) === undefined) {
      throw new Error(`[error] template signal name pin layout is missing: ${id}`)
    }
    templateDefinitions.set(id, matches[0])
  }

  const pool = mergePoolFor(target.params, buildParamPool(templateSource.top, [template]))
  const signal: SignalRegistrationSpec = { ...target, ...target.identity }
  validateSpec(signal, pool)
  // 版本一致性 + 版本下限（2026-08-15 最小图实证：vec3 信号版本 2 被引擎拒绝，
  // >=3 且条目 f6 与定义 #4 field5 一致即可加载）。定义 field5 与条目 f6 统一为目标
  // 版本与 3 的较大值。
  const effectiveVersion = Math.max(
    target.signalVersion,
    versionFloor(targetSource.entries.length),
    input.version ?? 0
  )

  // 第四份「发送客户端脚本信号」（2026-10-25 hl 实证）：模板侧可能只有 n107 引用而没有
  // 定义实体（旧 CLI 产物就是这样把悬空 id 带过来的），目标侧也可能缺。两种情况都在
  // repair 里补齐 —— 缺这份 = 试玩校验报「信号有问题」。
  const templateThrees = templateSource.top.filter(
    (field) =>
      field.number === 2 &&
      definitionTexts(field).includes(template.name) &&
      definitionDisplayName(field) !== CLIENT_SCRIPT_DISPLAY
  )
  const templateClientScriptDef = findClientScriptDefinitionFor(
    templateSource.top,
    template.identity,
    template.clientScriptId
  )
  const templateClientScriptId =
    (templateClientScriptDef ? definitionNodeId(templateClientScriptDef) : undefined) ??
    template.clientScriptId ??
    referencedClientScriptId(templateThrees, template.identity)
  const targetClientScriptDef =
    target.clientScriptId !== undefined
      ? targetSource.top.find(
          (field) => field.number === 2 && definitionNodeId(field) === target.clientScriptId
        )
      : undefined
  const clientScriptId =
    target.clientScriptId ??
    assignClientScriptId(new Set([...occupiedDefinitionIds(targetSource.top), ...targetIds]))
  const buildSignal: SignalRegistrationSpec = { ...signal, clientScriptId }
  const buildTemplate: SignalIndexEntry = { ...template, clientScriptId: templateClientScriptId }

  const replacements = new Map<WireField, WireField>()
  const kinds: DefinitionKind[] = ['send', 'monitor', 'server']
  for (let index = 0; index < kinds.length; index++) {
    replacements.set(
      targetDefinitions.get(targetIds[index])!,
      // 版本一致性：buildDefinition 复刻模板 #4 field5，需改写为目标条目 signalVersion，
      // 否则引擎拒绝加载（2026-08-15 灯阵实证：field5=2 vs 条目 signalVersion=3 → 启动失败）。
      rewriteDefinitionVersion(
        buildDefinition(
          templateDefinitions.get(templateIds[index])!,
          kinds[index],
          buildTemplate,
          buildSignal,
          pool
        ),
        effectiveVersion
      )
    )
  }
  let nextTop = targetSource.top.map((field) => replacements.get(field) ?? field)
  // 目标已有第四份定义 → 与其余三份一起重建；只有引用/完全没有 → 追加一份新的。
  const clientScriptBuilt = (): WireField =>
    rewriteDefinitionVersion(
      templateClientScriptDef
        ? normalizeClientScriptPins(
            buildDefinition(
              templateClientScriptDef,
              'clientScript',
              buildTemplate,
              buildSignal,
              pool
            ),
            buildSignal.params
          )
        : builtinClientScriptDefinition(buildSignal, effectiveVersion, undefined),
      effectiveVersion
    )
  if (targetClientScriptDef) {
    const position = nextTop.indexOf(targetClientScriptDef)
    nextTop[position] = clientScriptBuilt()
  } else {
    const created = clientScriptBuilt()
    const signalDefinitionIndexes = nextTop
      .map((field, index) => ({ field, index }))
      .filter(({ field }) => field.number === 2 && definitionTexts(field).length > 0)
      .map(({ index }) => index)
    const insertAt = signalDefinitionIndexes.length
      ? Math.max(...signalDefinitionIndexes) + 1
      : nextTop.findIndex((field) => field.number > 2)
    nextTop = [...nextTop]
    nextTop.splice(insertAt < 0 ? nextTop.length : insertAt, 0, created)
  }
  // 重建注册表索引条目：pool 来自模板（规范布局），条目 pinIndex 同步为模板值。
  // 修复前 repair 只重建三份定义、条目残留旧 pinIndex（2026-08-15 灯阵信号差分实证：
  // 用户编辑器"追加参数"路径写入序号式布局，repair 需整体恢复为类型值布局）。
  const indexPosition = nextTop.indexOf(targetSource.index.field)
  if (indexPosition < 0) {
    throw new Error('[error] signal registry index not found in target')
  }
  const nextIndex = targetSource.index.fields.map((field) =>
    field === target.field
      ? withSignalVersion(buildIndexEntry(target, buildSignal, pool), effectiveVersion)
      : field
  )
  // 目标原来没有第四份 identity 时补一条（编辑器顺序：三条之后追加）。
  if (target.clientScriptId === undefined) {
    const firstEntry = nextIndex.findIndex((field) => field.number === 3)
    nextIndex.splice(firstEntry < 0 ? nextIndex.length : firstEntry, 0, {
      number: 2,
      wire: 2,
      value: encodeNodeIdentity(SERVER_NODE_TYPE, clientScriptId)
    })
  }
  nextTop[indexPosition] = { ...targetSource.index.field, value: emitWireMessage(nextIndex) }
  const unchanged = Buffer.compare(
    Buffer.from(emitWireMessage(nextTop)),
    Buffer.from(emitWireMessage(targetSource.top))
  ) === 0
  if (unchanged) {
    return {
      bytes: input.bytes,
      signal: buildSignal,
      templateSignalName: template.name,
      status: 'already-repaired'
    }
  }
  const nextRoot = targetSource.sourceRoot.map((field) =>
    field === targetSource.topField ? { ...field, value: emitWireMessage(nextTop) } : field
  )
  return {
    bytes: buildFile(emitWireMessage(nextRoot), targetSource.sourceHeader),
    signal: buildSignal,
    templateSignalName: template.name,
    status: 'repaired'
  }
}

export function updateSignalInGil(input: {
  bytes: Uint8Array
  targetSignalName: string
  signal: Omit<SignalRegistrationSpec, 'sendId' | 'monitorId' | 'serverId'>
  /** 显式版本下限（同 repairSignalInGil.version）。 */
  version?: number
}): UpdateSignalResult {
  const { sourceHeader, sourceRoot, topField, top, index, entries } = readSignalSource(input.bytes)
  const target = entries.find((entry) => entry.name === input.targetSignalName)
  if (!target) throw new Error(`[error] signal not found: ${input.targetSignalName}`)
  if (
    input.signal.name !== target.name &&
    entries.some((entry) => entry.name === input.signal.name)
  ) {
    throw new Error(`[error] signal already registered: ${input.signal.name}`)
  }

  const signal: SignalRegistrationSpec = {
    ...input.signal,
    ...target.identity,
    ...(target.clientScriptId !== undefined ? { clientScriptId: target.clientScriptId } : {})
  }
  // 2026-11-29 修：改参数（update）和注册（register）必须用**同一张池**。
  // 之前这里只用地图里已有的类型模板，于是「给已有信号加一个地图里还没有的类型」（如 entity）
  // 会被 validateSpec 判成 "no template entry for parameter type"，而 register 路却能靠
  // mergePoolFor 的 builtin 骨架通过——同一个能力两条命令两种结论。
  const pool = mergePoolFor(signal.params, buildParamPool(top, entries))
  validateSpec(signal, pool)
  const kinds = new Map<number, DefinitionKind>([
    [target.identity.sendId, 'send'],
    [target.identity.monitorId, 'monitor'],
    [target.identity.serverId, 'server']
  ])
  // 第四份「发送客户端脚本信号」定义（改名/改参数时它的 n106 名 pin 与 n107 映射、
  // 参数条目同样要跟着改，否则改名后信号名不一致）。
  if (target.clientScriptId !== undefined) kinds.set(target.clientScriptId, 'clientScript')
  const found = new Set<number>()
  // 版本下限（2026-08-15 最小图实证：vec3 信号版本 2 被引擎拒绝，>=3 且 f6==field5 可加载）
  const effectiveVersion = Math.max(
    target.signalVersion,
    versionFloor(signalEntries(index.fields).length),
    input.version ?? 0
  )
  const nextTop = top.map((field) => {
    const id = definitionNodeId(field)
    const kind = id === undefined ? undefined : kinds.get(id)
    if (!kind) return field
    found.add(id!)
    return rewriteDefinitionVersion(buildDefinition(field, kind, target, signal, pool), effectiveVersion)
  })
  if (found.size < 3) throw new Error(`[error] incomplete signal definitions: ${target.name}`)

  const targetIndexPosition = index.fields.indexOf(target.field)
  const nextIndex = [...index.fields]
  nextIndex[targetIndexPosition] = withSignalVersion(
    buildIndexEntry(target, signal, pool),
    effectiveVersion
  )
  const indexPosition = nextTop.indexOf(index.field)
  nextTop[indexPosition] = { ...index.field, value: emitWireMessage(nextIndex) }
  const nextRoot = sourceRoot.map((field) =>
    field === topField ? { ...field, value: emitWireMessage(nextTop) } : field
  )
  return {
    bytes: buildFile(emitWireMessage(nextRoot), sourceHeader),
    signal,
    templateSignalName: target.name,
    previousSignalName: target.name
  }
}

export function registerSignalInGil(input: {
  bytes: Uint8Array
  templateSignalName?: string
  signal: SignalRegistrationInput
  templateBytes?: Uint8Array
  /** 显式版本下限（同上；默认 versionFloor(注册后信号数)）。 */
  version?: number
}): RegisterSignalResult {
  const sourceHeader = header(input.bytes)
  if (sourceHeader.headTag !== 0x0326 || sourceHeader.tailTag !== 0x0679) {
    throw new Error('[error] invalid GIL header tags')
  }
  const sourcePayload = input.bytes.slice(20, -4)
  const sourceRoot = fields(sourcePayload, 'GIL payload')
  if (!Buffer.from(emitWireMessage(sourceRoot)).equals(Buffer.from(sourcePayload))) {
    throw new Error('[error] GIL payload is not safely round-trippable')
  }
  const topField = one(sourceRoot, 10, 'top-level field 10')
  let top = message(topField, 'top-level field 10')
  let index: { field: WireField; fields: WireField[] }
  let existingEntries: SignalIndexEntry[]
  if (top.some((field) => field.number === 5 && field.wire === 2)) {
    index = signalIndex(top)
    existingEntries = signalEntries(index.fields)
  } else {
    // 全新地图尚无信号注册表：自动初始化空注册表
    // （编辑器结构：field 5 = 空 message，有序插入，wire 无损；与 /tmp/init-signal-registry.mjs 同构）
    const emptyRegistry: WireField = { number: 5, wire: 2, value: emitWireMessage([]) }
    const insertAt = top.findIndex((field) => field.number > 5)
    top = [...top]
    top.splice(insertAt < 0 ? top.length : insertAt, 0, emptyRegistry)
    index = { field: emptyRegistry, fields: [] }
    existingEntries = []
  }
  if (existingEntries.some((entry) => entry.name === input.signal.name)) {
    throw new Error(`[error] signal already registered: ${input.signal.name}`)
  }
  const occupiedIds = new Set(
    existingEntries.flatMap((entry) => [
      entry.identity.sendId,
      entry.identity.monitorId,
      entry.identity.serverId,
      ...(entry.clientScriptId !== undefined ? [entry.clientScriptId] : [])
    ])
  )
  for (const id of occupiedDefinitionIds(top)) occupiedIds.add(id)
  // 第四份定义的 id 段与 send/monitor/server 分开（0x60000001 起）；显式给出时用它，
  // 否则取该段第一个空闲（与编辑器逐信号递增的分配结果一致）。
  const clientScriptId =
    input.signal.clientScriptId ?? assignClientScriptId(occupiedIds)
  const signal = assignSignalIds({ ...input.signal, clientScriptId }, occupiedIds)
  validateIds(signal, occupiedIds)
  // 新信号的版本 = versionFloor(注册后信号数)，可用 input.version 抬高（只升不降）。
  const targetVersion = Math.max(versionFloor(existingEntries.length + 1), input.version ?? 0)

  // Resolve the parameter-layout source: an explicit donor signal, or builtin
  // layouts (byte-verbatim from editor-created signals) when no donor covers
  // every requested parameter type.
  let source:
    | {
        template: SignalIndexEntry
        pool: SignalPool
        templateDefinitions: WireField[]
        templateName: string
      }
    | undefined
  if (input.templateSignalName !== undefined) {
    const templateBytes = input.templateBytes ?? input.bytes
    const templatePayload = templateBytes.slice(20, -4)
    const templateRoot = fields(templatePayload, 'template GIL payload')
    const templateTop = message(
      one(templateRoot, 10, 'template top-level field 10'),
      'template field 10'
    )
    if (!templateTop.some((field) => field.number === 5 && field.wire === 2)) {
      throw new Error(
        `[error] template GIL has no signal registry; use a donor GIL with registered signals`
      )
    }
    const templateEntries = signalEntries(signalIndex(templateTop).fields)
    const donor = templateEntries.find((entry) => entry.name === input.templateSignalName)
    if (!donor) throw new Error(`[error] template signal not found: ${input.templateSignalName}`)
    // Aggregate the pool over ALL template-map signals, not just the named
    // donor: one signal rarely carries enough same-type repeats (e.g. 4 float
    // params), but a same-type param slot's wire shape is uniform across
    // signals of the same map, so extra repeats may clone slots from sibling
    // signals. 2026-09-03 football-v2 R2.1: fb_ball_state's 9 float params
    // assembled from 11 float slots across 1073741912's signal family.
    const donorPool = buildParamPool(templateTop, templateEntries)
    if (poolCovers(donorPool, signal.params)) {
      validateSpec(signal, donorPool)
      const donorThrees = templateTop.filter(
        (field) =>
          field.number === 2 &&
          definitionTexts(field).includes(donor.name) &&
          definitionDisplayName(field) !== CLIENT_SCRIPT_DISPLAY
      )
      const donorClientScript = findClientScriptDefinitionFor(
        templateTop,
        donor.identity,
        donor.clientScriptId
      )
      // 第四份定义随 donor 一起克隆（id/名字/参数在 buildDefinition 里重写）。donor 没有
      // 第四份（旧地图/旧 CLI 产物）时：仍从 n107 里认出被引用的那个 id（用于 id 重写），
      // 然后用 builtin 骨架补出新定义，保证新图里不出现悬空引用。
      const clientScriptTemplateId = donorClientScript
        ? definitionNodeId(donorClientScript)
        : referencedClientScriptId(donorThrees, donor.identity)
      source = {
        template: { ...donor, clientScriptId: clientScriptTemplateId },
        pool: donorPool,
        templateDefinitions: [
          ...donorThrees,
          ...(donorClientScript ? [donorClientScript] : [])
        ],
        templateName: donor.name
      }
    }
  }
  if (source === undefined) {
    // Builtin fallback: map-derived pin bases are reused when the map already
    // has same-type signals; otherwise canonical fresh-map bases are used.
    const mapPool = buildParamPool(top, existingEntries)
    const pool = mergePoolFor(signal.params, mapPool)
    validateSpec(signal, pool)
    const built = buildBuiltinTemplate(signal, pool, targetVersion)
    source = {
      template: built.template,
      pool,
      templateDefinitions: built.templateDefinitions,
      templateName: 'builtin-layouts'
    }
  }
  const { template, pool, templateDefinitions, templateName } = source
  const byId = new Map(templateDefinitions.map((field) => [definitionNodeId(field), field]))
  // 编辑器写入顺序：向服务器节点图发送信号 → 监听信号 → 发送信号 → 发送客户端脚本信号
  // （2026-10-25 样本 1073741834：43/42/41/37）。
  const clientScriptTemplateId = template.clientScriptId ?? signal.clientScriptId
  if (clientScriptTemplateId === undefined) {
    throw new Error('[error] signal needs a client-script definition id')
  }
  const orderedTemplateIds = [
    template.identity.serverId,
    template.identity.monitorId,
    template.identity.sendId,
    clientScriptTemplateId
  ]
  const kinds: Record<number, DefinitionKind> = {
    [template.identity.serverId]: 'server',
    [template.identity.monitorId]: 'monitor',
    [template.identity.sendId]: 'send',
    [clientScriptTemplateId]: 'clientScript'
  }
  const clones = orderedTemplateIds.map((id) => {
    const kind = kinds[id]
    if (kind === 'clientScript' && !byId.has(id)) {
      // donor 里有引用但没有第四份定义（或走 builtin 路）：按 builtin 骨架补。
      return builtinClientScriptDefinition(signal, targetVersion, undefined)
    }
    const field = byId.get(id)
    if (!field || field.wire !== 2)
      throw new Error(`[error] incomplete template signal definition: ${id}`)
    // 版本统一：克隆的模板定义带着 donor 的 #4 field5，必须改写为新条目版本，否则
    // 条目 f6 与定义 field5 不一致 → 引擎拒绝加载（2026-08-15 灯阵实证）。
    const built = buildDefinition(field, kind, template, signal, pool)
    return rewriteDefinitionVersion(
      kind === 'clientScript' ? normalizeClientScriptPins(built, signal.params) : built,
      targetVersion
    )
  })

  const signalDefinitionIndexes = top
    .map((field, index) => ({ field, index }))
    .filter(({ field }) => field.number === 2 && definitionTexts(field).length > 0)
    .map(({ index }) => index)
  const insertAt = signalDefinitionIndexes.length
    ? Math.max(...signalDefinitionIndexes) + 1
    : top.findIndex((field) => field.number > 2)
  const nextTop = [...top]
  nextTop.splice(insertAt < 0 ? nextTop.length : insertAt, 0, ...clones)

  const indexPosition = nextTop.findIndex((field) => field === index.field)
  const idFields: WireField[] = [
    { number: 2, wire: 2, value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.sendId) },
    { number: 2, wire: 2, value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.monitorId) },
    { number: 2, wire: 2, value: encodeNodeIdentity(CLIENT_NODE_TYPE, signal.serverId) }
  ]
  // 第四份 identity（编辑器顺序：三条之后追加，2026-10-25 样本 1073741834）。
  if (signal.clientScriptId !== undefined) {
    idFields.push({
      number: 2,
      wire: 2,
      value: encodeNodeIdentity(SERVER_NODE_TYPE, signal.clientScriptId)
    })
  }
  const firstEntry = index.fields.findIndex((field) => field.number === 3)
  let nextIndex = [...index.fields]
  nextIndex.splice(firstEntry < 0 ? nextIndex.length : firstEntry, 0, ...idFields)
  nextIndex.push(buildIndexEntry(template, signal, pool))
  const indexCount = nextIndex.find((field) => field.number === 6 && field.wire === 0)
  if (indexCount) indexCount.value = (indexCount.value as number) + 1

  // 版本回填（2026-08-15 最小图实证）：引擎校验所有被引用信号版本 >= versionFloor(信号数)。
  // 逐个 register 时旧信号版本按当时数量生成（偏低），新信号加入后必须把全表条目 f6 与
  // 三份定义 #4 field5 回填到新阈值（只提升不降级），否则旧信号低于新阈值 → 引擎拒绝加载。

  const bumpIndex = nextIndex.map((field) => {
    if (field.wire !== 2) return field
    const inner = parseWireMessage(field.value as Uint8Array)
    if (!inner?.some((x) => x.number === 3 && x.wire === 2)) return field
    const f6 = inner.find((x) => x.number === 6 && x.wire === 0)
    if (f6 && (f6.value as number) < targetVersion) return withSignalVersion(field, targetVersion)
    return field
  })
  nextIndex = bumpIndex
  nextTop[indexPosition] = { ...index.field, value: emitWireMessage(bumpIndex) }
  // 定义回填：旧信号四份定义 #4 field5 < 新阈值 → 提升（含第四份「发送客户端脚本信号」，
  // 引擎要求条目 f6 与它引用的每份定义 field5 一致）。
  const oldSigIds = new Set(
    existingEntries.flatMap((entry) => [
      entry.identity.sendId,
      entry.identity.monitorId,
      entry.identity.serverId,
      ...(entry.clientScriptId !== undefined ? [entry.clientScriptId] : [])
    ])
  )
  for (let i = 0; i < nextTop.length; i++) {
    const field = nextTop[i]
    if (field.number !== 2 || field.wire !== 2) continue
    const id = definitionNodeId(field)
    if (id === undefined || !oldSigIds.has(id)) continue
    const current = definitionVersion(field)
    if (current !== undefined && current < targetVersion) {
      nextTop[i] = rewriteDefinitionVersion(field, targetVersion)
    }
  }

  const nextRoot = sourceRoot.map((field) =>
    field === topField ? { ...field, value: emitWireMessage(nextTop) } : field
  )
  const result = buildFile(emitWireMessage(nextRoot), sourceHeader)
  return {
    bytes: result,
    signal,
    templateSignalName: templateName!
  }
}
