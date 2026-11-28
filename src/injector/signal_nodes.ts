import {
  decodeUtf8,
  parseMessage,
  readFieldBytes,
  readFieldMessages,
  readFieldVarint,
  readVarint
} from './binary.js'
import type { LenField } from './types.js'

export type SignalNodeKind = 'send' | 'monitor' | 'sendServer' | 'clientScript'

type NodeGraphIdInfo = {
  class?: number
  type?: number
  kind?: number
  nodeId?: number
}

export type SignalNodeIds = {
  send?: NodeGraphIdInfo
  monitor?: NodeGraphIdInfo
  sendServer?: NodeGraphIdInfo
  clientScript?: NodeGraphIdInfo
  parameterTypes?: number[]
}

type SignalParseContext = {
  payload: Uint8Array
  fields: LenField[]
}

type TFunc = (key: string, options?: Record<string, unknown>) => string

const SIGNAL_NODE_TYPE_SKILLS = 20002

const SIGNAL_NODE_ID_PLACEHOLDERS = new Map<number, SignalNodeKind>([
  [300000, 'send'],
  [300001, 'monitor'],
  [300002, 'sendServer'],
  // 2026-11-29：服务器图「发送客户端脚本信号」的占位 id（编辑器未配置形态 = API#300005）
  [300005, 'clientScript']
])

// 每份内置复合定义自己在 f200 里带名字，这是区分四份定义最稳的判据
//（按引脚数猜会把「发送客户端脚本信号」误判成「发送信号」）。
const SIGNAL_DEF_NAME_TO_KIND = new Map<string, SignalNodeKind>([
  ['发送信号', 'send'],
  ['监听信号', 'monitor'],
  ['向服务器节点图发送信号', 'sendServer'],
  ['发送客户端脚本信号', 'clientScript']
])

function parseNodeGraphId(buf: Uint8Array): NodeGraphIdInfo {
  const out: NodeGraphIdInfo = {}
  let offset = 0
  while (offset < buf.length) {
    const key = readVarint(buf, offset)
    if (!key) break
    offset = key.next
    const field = key.value >> 3
    const wire = key.value & 7
    if (wire === 0) {
      const v = readVarint(buf, offset)
      if (!v) break
      offset = v.next
      if (field === 1) out.class = v.value
      if (field === 2) out.type = v.value
      if (field === 3) out.kind = v.value
      if (field === 5) out.nodeId = v.value
      continue
    }
    if (wire === 2) {
      const lenVar = readVarint(buf, offset)
      if (!lenVar) break
      offset = lenVar.next + lenVar.value
      continue
    }
    if (wire === 1) {
      offset += 8
      continue
    }
    if (wire === 5) {
      offset += 4
      continue
    }
    break
  }
  return out
}

function parseCompositeDefId(buf: Uint8Array): NodeGraphIdInfo | undefined {
  const genericBytes = readFieldBytes(buf, 1)
  if (genericBytes) return parseNodeGraphId(genericBytes)
  const concreteBytes = readFieldBytes(buf, 2)
  if (concreteBytes) return parseNodeGraphId(concreteBytes)
  return undefined
}

function parseSignalName(buf: Uint8Array): string | undefined {
  const defBytes = readFieldBytes(buf, 101) ?? readFieldBytes(buf, 102)
  if (!defBytes) return undefined
  const nameBytes = readFieldBytes(defBytes, 1)
  if (!nameBytes) return undefined
  return decodeUtf8(nameBytes)
}

function extractSignalNameFromNode(node: {
  pins?: Array<{ i1?: { kind?: number }; value?: unknown }>
}): string | undefined {
  const pins = node.pins ?? []
  for (const pin of pins) {
    if (pin?.i1?.kind !== 5) continue
    const s = extractStringFromVarBase(pin?.value as Record<string, unknown> | undefined)
    if (s) return s
  }
  return undefined
}

function extractStringFromVarBase(val?: Record<string, unknown>): string | undefined {
  if (!val) return undefined
  const bString = val.bString as { val?: unknown } | undefined
  if (typeof bString?.val === 'string') return bString.val
  const bConcrete = val.bConcreteValue as { value?: Record<string, unknown> } | undefined
  if (bConcrete?.value) return extractStringFromVarBase(bConcrete.value)
  return undefined
}

/**
 * 注册表条目 f9 = 第四份内置定义「发送客户端脚本信号」的节点 id。
 * 内置定义容器本身没有可解析的 f4 复合 id（2026-11-29 实测：12 个容器只解析出 9 个身份），
 * 所以第四个 kind 的 id 必须从注册表读。缺 f9 的老地图返回空表。
 */
function readRegistryClientScriptIds(payload: Uint8Array): Map<string, NodeGraphIdInfo> {
  const result = new Map<string, NodeGraphIdInfo>()
  const walk = (buf: Uint8Array): Uint8Array[] => {
    const out: Uint8Array[] = []
    let offset = 0
    while (offset < buf.length) {
      const key = readVarint(buf, offset)
      if (!key) break
      offset = key.next
      const field = key.value >> 3
      const wire = key.value & 7
      if (wire === 2) {
        const lenVar = readVarint(buf, offset)
        if (!lenVar) break
        const start = lenVar.next
        const end = start + lenVar.value
        if (end > buf.length) break
        out.push(Object.assign(buf.subarray(start, end), { __field: field }) as Uint8Array)
        offset = end
        continue
      }
      if (wire === 0) {
        const v = readVarint(buf, offset)
        if (!v) break
        offset = v.next
        continue
      }
      if (wire === 1) {
        offset += 8
        continue
      }
      if (wire === 5) {
        offset += 4
        continue
      }
      break
    }
    return out
  }
  const root10 = walk(payload).filter((b) => (b as unknown as { __field: number }).__field === 10)
  for (const topBytes of root10) {
    const registry = walk(topBytes).filter((b) => (b as unknown as { __field: number }).__field === 5)
    for (const regBytes of registry) {
      for (const entryBytes of walk(regBytes)) {
        const nameBytes = readFieldBytes(entryBytes, 3)
        const idBytes = readFieldBytes(entryBytes, 9)
        if (!nameBytes || !idBytes) continue
        const name = decodeUtf8(nameBytes)
        const info = parseNodeGraphId(idBytes)
        if (!name || info?.nodeId === undefined) continue
        result.set(name, info)
      }
    }
  }
  return result
}

export function buildSignalNodeIdMapFromFields(
  payload: Uint8Array,
  fields: LenField[],
  t?: TFunc
): Map<string, SignalNodeIds> {
  const result = new Map<string, SignalNodeIds>()
  const maxContainerBytes = 4096

  for (const f of fields) {
    const len = f.dataEnd - f.dataStart
    if (len <= 0 || len > maxContainerBytes) continue
    const containerBytes = payload.subarray(f.dataStart, f.dataEnd)

    const signalDefBytes = readFieldBytes(containerBytes, 107)
    if (!signalDefBytes) continue
    const signalName = parseSignalName(signalDefBytes)
    if (!signalName) continue

    const idBytes = readFieldBytes(containerBytes, 4)
    const nodeId = idBytes ? parseCompositeDefId(idBytes) : undefined
    if (!nodeId?.nodeId) continue

    const outputs = readFieldMessages(containerBytes, 103).length
    const parameterTypes = readFieldMessages(containerBytes, 102).flatMap((param) => {
      const type = readFieldBytes(param, 4)
      const code = type ? (readFieldVarint(type, 4) ?? readFieldVarint(type, 3)) : undefined
      return typeof code === 'number' ? [code] : []
    })
    const kind: SignalNodeKind | undefined =
      nodeId.type === SIGNAL_NODE_TYPE_SKILLS
        ? 'sendServer'
        : (() => {
            const nameBytes = readFieldBytes(containerBytes, 200)
            const defName = nameBytes ? decodeUtf8(nameBytes) : ''
            const byName = defName ? SIGNAL_DEF_NAME_TO_KIND.get(defName) : undefined
            if (byName) return byName
            return outputs >= 3 ? 'monitor' : 'send'
          })()

    const entry = result.get(signalName) ?? {}
    if (kind === 'send' && parameterTypes.length > 0) entry.parameterTypes = parameterTypes
    const existing = entry[kind]
    if (existing && existing.nodeId !== nodeId.nodeId) {
      const msg = t
        ? t('injector_signalConflict', {
            signal: signalName,
            kind,
            first: existing.nodeId,
            second: nodeId.nodeId
          })
        : `[error] signal "${signalName}" has multiple node ids for "${kind}": ${existing.nodeId} vs ${nodeId.nodeId}`
      throw new Error(msg)
    }
    if (!existing) entry[kind] = nodeId
    result.set(signalName, entry)
  }

  // 第四份内置定义（发送客户端脚本信号）的 id 只存在于注册表条目 f9，按信号名回填
  for (const [name, info] of readRegistryClientScriptIds(payload)) {
    const entry = result.get(name) ?? {}
    if (!entry.clientScript) entry.clientScript = info
    result.set(name, entry)
  }

  return result
}

function buildSignalParseContext(
  gilBytes: Uint8Array,
  parsed?: SignalParseContext
): SignalParseContext {
  if (parsed) return parsed
  const payload = gilBytes.slice(20, -4)
  const fields: LenField[] = []
  parseMessage(payload, 0, payload.length, 0, 0, 0, 0, 0, 0, 0, fields)
  return { payload, fields }
}

function setNodeGraphIdFields(target: NodeGraphIdInfo, info: NodeGraphIdInfo) {
  if (typeof info.class === 'number') target.class = info.class
  if (typeof info.type === 'number') target.type = info.type
  if (typeof info.kind === 'number') target.kind = info.kind
  if (typeof info.nodeId === 'number') target.nodeId = info.nodeId
}

/**
 * Placeholder kind carried by a node's ids. Server signal nodes hold the
 * placeholder in both genericId and concreteId; the client send-to-server node
 * holds it only in genericId (concreteId stays 2000, matching vendor samples).
 * 300002 doubles as the server assemble_structure id, so the sendServer kind
 * additionally requires the client skill graph type (20002) on the id.
 */
function placeholderKindOfNode(node: {
  genericId?: NodeGraphIdInfo
  concreteId?: NodeGraphIdInfo
}): { kind: SignalNodeKind; targets: NodeGraphIdInfo[] } | undefined {
  const targets: NodeGraphIdInfo[] = []
  let kind: SignalNodeKind | undefined
  for (const id of [node.genericId, node.concreteId]) {
    const k =
      typeof id?.nodeId === 'number' ? SIGNAL_NODE_ID_PLACEHOLDERS.get(id.nodeId) : undefined
    if (!k) continue
    if (k === 'sendServer' && id?.type !== SIGNAL_NODE_TYPE_SKILLS) continue
    kind = k
    targets.push(id!)
  }
  return kind ? { kind, targets } : undefined
}

export function extractSignalNodeIds(
  payload: Uint8Array,
  fields: LenField[],
  t?: TFunc
): Map<string, SignalNodeIds> {
  return buildSignalNodeIdMapFromFields(payload, fields, t)
}

function validateSignalNode(
  node: {
    genericId?: NodeGraphIdInfo
    concreteId?: NodeGraphIdInfo
    pins?: Array<{ i1?: { kind?: number }; type?: unknown; value?: unknown }>
  },
  entry: SignalNodeIds,
  kind: SignalNodeKind,
  signalName: string
) {
  const expected = entry[kind]
  if (!expected?.nodeId) throw new Error(`[error] signal is not registered: ${signalName}`)
  for (const id of [node.genericId, node.concreteId]) {
    if (id?.nodeId !== expected.nodeId) {
      throw new Error(`[error] signal identity mismatch: ${signalName}`)
    }
  }
  if (kind !== 'send') return
  const params = (node.pins ?? []).filter((pin) => pin.i1?.kind === 3)
  const expectedTypes = entry.parameterTypes ?? []
  if (params.length !== expectedTypes.length) {
    throw new Error(`[error] signal schema mismatch: ${signalName}`)
  }
  for (const [index, pin] of params.entries()) {
    if (pin.type !== expectedTypes[index]) {
      throw new Error(`[error] signal schema mismatch: ${signalName}`)
    }
  }
}

export function patchSignalNodeIds(
  graph: {
    nodes?: Array<{
      genericId?: NodeGraphIdInfo
      concreteId?: NodeGraphIdInfo
      pins?: Array<{ i1?: { kind?: number }; type?: unknown; value?: unknown }>
    }>
  },
  gilBytes: Uint8Array,
  parsed?: SignalParseContext,
  t?: TFunc,
  sourceKindsById: ReadonlyMap<number, SignalNodeKind> = new Map()
) {
  const nodes = graph.nodes ?? []
  const ctx = buildSignalParseContext(gilBytes, parsed)
  const signalMap = buildSignalNodeIdMapFromFields(ctx.payload, ctx.fields, t)

  for (const node of nodes) {
    const placeholder = placeholderKindOfNode(node)
    if (!placeholder) continue
    const signalName = extractSignalNameFromNode(node)
    const missingMsg = t
      ? t('injector_signalMissing', { signal: signalName ?? 'unknown' })
      : '[error] signal is not defined; injection failed'
    if (!signalName) {
      throw new Error(missingMsg)
    }
    const entry = signalMap.get(signalName)
    if (!entry) throw new Error(missingMsg)
    const target = entry[placeholder.kind]
    if (!target?.nodeId) {
      throw new Error(missingMsg)
    }
    for (const idTarget of placeholder.targets) {
      setNodeGraphIdFields(idTarget, target)
    }
    validateSignalNode(node, entry, placeholder.kind, signalName)
  }

  for (const node of nodes) {
    if (placeholderKindOfNode(node)) continue
    const signalName = extractSignalNameFromNode(node)
    if (!signalName) continue
    const entry = signalMap.get(signalName)
    if (!entry) throw new Error(`[error] signal is not registered: ${signalName}`)
    const nodeIds = [node.genericId?.nodeId, node.concreteId?.nodeId]
    const kind =
      (['send', 'monitor', 'sendServer', 'clientScript'] as SignalNodeKind[]).find(
        (candidate) =>
          entry[candidate]?.nodeId !== undefined && nodeIds.includes(entry[candidate]!.nodeId)
      ) ??
      nodeIds.flatMap((id) => (id === undefined ? [] : [sourceKindsById.get(id)])).find(Boolean)
    if (!kind) throw new Error(`[error] signal identity mismatch: ${signalName}`)
    const target = entry[kind]
    if (!target) throw new Error(`[error] signal identity mismatch: ${signalName}`)
    setNodeGraphIdFields(node.genericId!, target)
    setNodeGraphIdFields(node.concreteId!, target)
    validateSignalNode(node, entry, kind, signalName)
  }
}
