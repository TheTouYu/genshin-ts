import { loadGiaProto } from '../../injector/proto.js'
import type {
  Argument,
  ClientIRDocument,
  CompositeDefIR,
  ConnectionArgument,
  IRDocument,
  ServerGraphMode as ServerGraphRuntimeMode,
  ServerGraphSubType,
  ValueType,
  Variable
} from '../../runtime/IR.js'
import type { DictKeyType, DictValueType } from '../../runtime/value.js'
import { isListValueInfo, type ListValueInfo } from '../../runtime/variables.js'
import type { NodeType } from '../../thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/gia_gen/nodes.js'
import {
  GraphUnit_Id_Class,
  NodeGraph_Id_Class,
  NodeGraph_Id_Kind,
  NodePin_Index_Kind,
  NodeProperty_Type
} from '../../thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/gia.proto.js'
import {
  Graph,
  Node,
  NODE_ID,
  NodeIdFor,
  Pin,
  wrap_gia,
  type Root as GiaRoot
} from '../gia_vendor.js'
import type { SignalRegistry } from '../signal_registry.js'
import {
  finalizeSignalEncoding,
  restoreRegisteredSignalDefinitionBytes
} from './build_signal_definition.js'
import { clientIrToGia } from './client_graph.js'
import { buildCompositeAccessories } from './composite.js'
import { buildExecutionGraph, layoutPositions } from './layout.js'
import {
  isCompositeCallNode,
  readCompositeCallId,
  validateCompositeCallOutflowConnections
} from './lower_composite_call.js'
import { buildConnTypeIndex, resolveGiaNodeId, type ConnTypeInfo } from './node_id.js'
import {
  buildStructConcreteValue,
  buildStructUsingEntry,
  structNodeType,
  structProfileOf,
  structVarType
} from './struct_pin_specialization.js'
import { optimizeTimerDispatchAggregate } from './optimize_timer_dispatch.js'
import {
  applyEditorConnectionWireRules,
  materializeOrdinaryGraphEdges,
  materializeSyntheticSourceDataEdges,
  splitSyntheticSourceDataEdges
} from './ordinary_graph_materializer.js'
import {
  applyOrdinaryLiteralArgs,
  createOrdinaryVendorNode,
  normalizeOrdinaryVendorPins
} from './ordinary_node_factory.js'
import {
  applyPinHoleLiteralArgs,
  isSharedPinHoleAdapterNodeType,
  remapPinHoleInputIndex
} from './pin_hole_adapter.js'
import { ensureTypedPin, setEnumArgValue, setLiteralArgValue } from './pins.js'
import { expandListLiterals } from './preprocess.js'
import {
  applySpecialArgLiteralArgs,
  isSharedSpecialArgAdapterNodeType,
  remapSpecialArgInputIndex
} from './special_arg_adapter.js'
import type { IRNode, NodeId } from './types.js'

type IrToGiaOptimizeOptions = {
  timerDispatchAggregate?: boolean
}

export interface IrToGiaOptions {
  signalRegistry?: SignalRegistry
  graphId?: number
  uid?: number
  name?: string
  protoPath: string
  optimize?: IrToGiaOptimizeOptions
}

function buildVarsByName(ir: IRDocument): Map<string, Variable> {
  return new Map<string, Variable>((ir.variables ?? []).map((v) => [v.name, v]))
}

type ScalarType =
  | 'bool'
  | 'int'
  | 'float'
  | 'str'
  | 'vec3'
  | 'guid'
  | 'entity'
  | 'prefab_id'
  | 'config_id'
  | 'faction'

function baseNodeType(type: ScalarType): NodeType {
  switch (type) {
    case 'bool':
      return { t: 'b', b: 'Bol' }
    case 'int':
      return { t: 'b', b: 'Int' }
    case 'float':
      return { t: 'b', b: 'Flt' }
    case 'str':
      return { t: 'b', b: 'Str' }
    case 'vec3':
      return { t: 'b', b: 'Vec' }
    case 'guid':
      return { t: 'b', b: 'Gid' }
    case 'entity':
      return { t: 'b', b: 'Ety' }
    case 'prefab_id':
      return { t: 'b', b: 'Pfb' }
    case 'config_id':
      return { t: 'b', b: 'Cfg' }
    case 'faction':
      return { t: 'b', b: 'Fct' }
  }
}

function valueTypeToNodeType(type: ValueType | DictKeyType | DictValueType): NodeType {
  if (type.endsWith('_list')) {
    const base = type.slice(0, -5) as ScalarType
    return { t: 'l', i: baseNodeType(base) }
  }
  if (type === 'dict') {
    throw new Error('[error] dict type requires key/value types')
  }
  return baseNodeType(type as ScalarType)
}

function dictNodeType(k: DictKeyType, v: DictValueType): NodeType {
  return { t: 'd', k: valueTypeToNodeType(k), v: valueTypeToNodeType(v) }
}

function connTypeInfoToNodeType(info: ConnTypeInfo): NodeType {
  if (info.type === 'dict') return dictNodeType(info.dict.k, info.dict.v)
  if (info.type === 'enum') {
    throw new Error('[error] enum signal parameters are not supported in GIA conversion')
  }
  return valueTypeToNodeType(info.type)
}

function expandListValueInfo(info: ListValueInfo): unknown[] {
  // 这行目前永远不会触发, 暂留
  if (info.values) return info.values
  // 总是执行这行
  return new Array(info.length)
}

function buildListValue(variable: Variable): unknown[] {
  if (variable.value !== undefined && Array.isArray(variable.value)) {
    return variable.value as unknown[]
  }
  if ('length' in variable && typeof variable.length === 'number') {
    return new Array(variable.length)
  }
  return []
}

function buildDictValue(variable: Variable): unknown[] {
  if (!Array.isArray(variable.value)) return []
  const out: unknown[] = []
  for (const pair of variable.value as unknown[]) {
    if (!pair || typeof pair !== 'object') continue
    const k = (pair as { k?: unknown }).k
    const rawV = (pair as { v?: unknown }).v
    const v = isListValueInfo(rawV) ? expandListValueInfo(rawV) : rawV
    out.push([k, v])
  }
  return out
}

/**
 * 图变量/节点 pin 值按编辑器真实样本归一化（2026-08-29 最小差分，map 1073741915）：
 * - 零值/默认值 VarBase（列表元素、顶层标量、空列表、R<T> pin 字面量）：编辑器形态 =
 *   {class, itemType, 空 payload}，**无 alreadySetVal**（v1 样本 50×0、Str 模板 8-09、
 *   v6 样本 10 变量全默认值、v10 局部变量 Get/Set pin 值）；
 * - 非默认值 VarBase：{class, alreadySetVal=1, itemType, 显式 payload}（v4 末位 1234）；
 * - **空列表**：列表层 also 省略 alreadySetVal（v6 变量_6..10）；
 * - 零 vec3：payload 为 {val:{}}（v6 变量_5），非零分量保留显式；
 * - itemType.type_server.kind=0 一律省略。
 * dict（MapBase）未实样，fail closed 不处理。
 */
function normalizeScalarEditorWire(e: unknown): void {
  if (!e || typeof e !== 'object') return
  const ev = e as {
    alreadySetVal?: boolean
    itemType?: unknown
    bInt?: { val?: number }
    bFloat?: { val?: number }
    bEnum?: { val?: number | boolean }
    bString?: { val?: string }
    bVector?: { val?: { x?: number; y?: number; z?: number } }
  }
  const stripKind = (it: unknown) => {
    if (!it || typeof it !== 'object') return
    const t = it as { type_server?: { kind?: number } }
    if (t.type_server && t.type_server.kind === 0) delete t.type_server.kind
  }
  stripKind(ev.itemType)
  const vec = ev.bVector?.val
  const nonZero = (v: unknown) => v != null && Number(v) !== 0
  const hasNonDefault =
    (ev.bInt && nonZero(ev.bInt.val)) ||
    (ev.bFloat && nonZero(ev.bFloat.val)) ||
    (ev.bEnum && ev.bEnum.val != null && ev.bEnum.val !== false && nonZero(ev.bEnum.val)) ||
    (ev.bString && ev.bString.val != null && ev.bString.val !== '') ||
    (vec !== undefined && (nonZero(vec.x) || nonZero(vec.y) || nonZero(vec.z)))
  if (hasNonDefault) return // 保留 alreadySetVal + 显式 payload（编辑器 v4 形态）
  delete ev.alreadySetVal
  if (ev.bInt) ev.bInt = {}
  else if (ev.bFloat) ev.bFloat = {}
  else if (ev.bEnum) ev.bEnum = {}
  else if (ev.bString) ev.bString = {}
  else if (vec) ev.bVector = { val: {} } // 零 vec3 → {val:{}}（编辑器 v6 变量_5 形态）
}

/** server 侧局部变量 R<T> pin 的 ConcreteBase.indexOfConcrete 表（v10/v11/v13 编辑器样本）：
 *  标量 bool=0（省略）、int=1、str=2、entity=3、guid=4、float=5、vec3=6；int_list=7（v13 实证）。
 *  7..20 与 client 表尾部同序（str_list=8、entity_list=9、guid_list=10、float_list=11、
 *  vec3_list=12、bool_list=13、config_id=14、prefab_id=15、config_id_list=16、prefab_id_list=17、
 *  faction=18、faction_list=19、dict=20——按 client LOCAL_VAR_IOC_BY_IR 推断，待样本）。
 *  键 = VarType 数值（1=Entity 2=GUID 3=Int 4=Bool 5=Flt 6=Str 7=guid_list 8=int_list
 *  9=bool_list 10=float_list 11=str_list 12=Vec 13=entity_list 15=vec3_list 17=faction
 *  20=config_id 21=prefab_id 22=config_id_list 23=prefab_id_list 24=faction_list 27=dict）。 */
const SERVER_LOCAL_VAR_IOC_BY_VARTYPE: Record<number, number> = {
  4: 0, // Bool
  3: 1, // Int
  6: 2, // Str
  1: 3, // Entity
  2: 4, // GUID
  5: 5, // Float
  12: 6, // Vector
  8: 7, // int_list（v13 实证）
  11: 8, // str_list
  13: 9, // entity_list
  7: 10, // guid_list
  10: 11, // float_list
  15: 12, // vec3_list
  9: 13, // bool_list
  20: 14, // config_id
  21: 15, // prefab_id
  22: 16, // config_id_list
  23: 17, // prefab_id_list
  17: 18, // faction
  24: 19, // faction_list
  27: 20 // dict
}

/** 节点 R<T> pin 字面量值（ConcreteBase.bConcreteValue.value）按编辑器形态归一化
 *  （v10/v11 局部变量样本）：默认值零 → 空 payload、itemType.kind 省略；**内层 alreadySetVal
 *  一律省略**（编辑器 true 值也只写 bEnum{1:1}，无 f2）——与图变量元素的规则不同；
 *  局部变量节点（18/19）的 R<T> pin 还要写 ConcreteBase.indexOfConcrete（类型序）。 */
function normalizeNodePinValuesEditorWire(nodes: unknown[] | undefined): void {
  if (!Array.isArray(nodes)) return
  const stripKind = (it: unknown) => {
    if (!it || typeof it !== 'object') return
    const t = it as { type_server?: { kind?: number } }
    if (t.type_server && t.type_server.kind === 0) delete t.type_server.kind
  }
  const normalizePinInner = (
    e: unknown,
    keepNonDefaultAlreadySetVal = false,
    explicitBoolFalse = false
  ) => {
    if (!e || typeof e !== 'object') return
    const ev = e as {
      alreadySetVal?: boolean
      class?: number
      itemType?: unknown
      bInt?: { val?: number }
      bFloat?: { val?: number }
      bEnum?: { val?: number | boolean }
      bString?: { val?: string }
      bId?: { val?: number }
      bVector?: { val?: { x?: number; y?: number; z?: number } }
      bArray?: { entries?: unknown[] }
      bDict?: { mapPairs?: unknown[] }
    }
    stripKind(ev.itemType)
    const vec = ev.bVector?.val
    const nonZero = (v: unknown) => v != null && Number(v) !== 0
    const hasNonDefault =
      (ev.bInt && nonZero(ev.bInt.val)) ||
      (ev.bFloat && nonZero(ev.bFloat.val)) ||
      (ev.bEnum && ev.bEnum.val != null && ev.bEnum.val !== false && nonZero(ev.bEnum.val)) ||
      // 2026-09-01 铁证（rubik-3x3-client 3074 rec58）：set_node_graph_variable/set_custom_variable
      // 的 value pin 显式写 bool false（bEnum.val=0/false）时，0 是"已设置的值"而非"未设置"。
      // 若按默认值零清 alreadySetVal → 引擎视为未设置 → 回退 true → unlock 把 lock 写成 true。
      // 参照物 1899：显式 false 内层 alreadySetVal=true + bEnum{}（无 val）；引擎认这个形态。
      // 仅对 set 族 value pin（keepNonDefaultAlreadySetVal=true）生效，不改变默认值锚/其它族。
      // bEnum.val 可能是 boolean false 或 number 0（两者都表示显式 false）
      (explicitBoolFalse && ev.bEnum && (ev.bEnum.val === false || ev.bEnum.val === 0)) ||
      (ev.bString && ev.bString.val != null && ev.bString.val !== '') ||
      (ev.bId && nonZero(ev.bId.val)) ||
      (vec !== undefined && (nonZero(vec.x) || nonZero(vec.y) || nonZero(vec.z))) ||
      // 2026-08-31 编辑器差分实证（1073741914 多分支 cases）：bArray 容器有 entries 时
      // 是非默认值，必须保留内层 alreadySetVal——编辑器/引擎靠它判断值已设置；
      // 漏判会让 alreadySetVal 被 delete（=false），编辑器加载分支全丢+保存清零
      // （差分实样：编辑器手加 cases 后内层 asv=true；我们产物 asv=false → 分支丢失）。
      // 同族扩展（同日复盘）：bDict 容器同规则——1225 行证明 dict 容器形态存在，
      // dict 局部变量 pin 同样依赖 asv 语义（mapPairs 非空 = 非默认）。
      (ev.bArray && Array.isArray(ev.bArray.entries) && ev.bArray.entries.length > 0) ||
      (ev.bDict != null &&
        (((ev.bDict as { mapPairs?: unknown[] }).mapPairs ?? []).length > 0))
    if (hasNonDefault) {
      // 非默认值：显式 payload 保留；alreadySetVal 恒置 true（2026-08-29 治本实测 +
      // 2026-08-31 vendor 补写修正）：
      // - 编辑器修改路径实测：非默认值内层恒写 alreadySetVal=1（fc44db1，1073741915 差分）；
      // - 2026-08-31 1073741914 多分支 cases 差分：编辑器对有 entries 的 bArray 容器同样
      //   写 asv=1；asv 缺失/false 会被编辑器/引擎视为"未设置" -> 分支全丢+保存清零。
      // - 原实现只"保留"上游写入的 asv：legacy factory 写了 true 被保留，但 vendor 惰性
      //   物化不写 -> 保留 undefined 无效。这里统一主动补写 true，双后端一致。
      ev.alreadySetVal = true
      return
    }
    delete ev.alreadySetVal
    if (ev.bInt) ev.bInt = {}
    else if (ev.bFloat) ev.bFloat = {}
    else if (ev.bEnum) ev.bEnum = {}
    else if (ev.bString) ev.bString = {}
    else if (ev.bId) ev.bId = {}
    else if (vec) ev.bVector = { val: {} }
    // entity（VarType 1）内层 = 无 class 字段（class 0=EntityBase 省略）、无 payload（v11 样本）
    if ((ev.itemType as { type_server?: { type?: number } } | undefined)?.type_server?.type === 1) {
      delete (ev as { class?: number }).class
      delete (ev as { bId?: unknown }).bId
    }
  }
  for (const node of nodes) {
    const gid = (node as { genericId?: { nodeId?: number } }).genericId?.nodeId
    const pins = (node as { pins?: unknown[] }).pins
    if (!Array.isArray(pins)) continue
    if (gid === 18) {
      // Get Local Variable：编辑器不落盘 OutParam[0]（E<1016> 身份输出 pin）——v10–v14 全样本
      // 只有 InParam[0] + OutParam[1] 两个 pin；Set 的 E<1016> 连线仍引用隐式 OutParam[0]
      // （2026-08-29 游戏核验矩阵批次 7 实样确认）
      const idx = pins.findIndex((p) => {
        const pn = p as { i1?: { kind?: number; index?: number } }
        return pn.i1?.kind === 4 && pn.i1?.index === 0
      })
      if (idx >= 0) pins.splice(idx, 1)
    }
    if (gid === 18 || gid === 19 || gid === 169 || gid === 170) {
      // pin 的 i1/i2 index=0 默认字段省略（编辑器 v10–v14 样本：i1/i2 只保留 kind；
      // 客户端 v15 归一化已做，server 局部变量族同规则——2026-08-29 矩阵批次 7 实样确认；
      // 其它节点族（337 等）的 index=0 显式属 O-29-03 窗口，待专项样本）
      for (const pin of pins) {
        const pn = pin as { i1?: { kind?: number; index?: number }; i2?: { kind?: number; index?: number } }
        if (pn.i1 && pn.i1.index === 0) delete pn.i1.index
        if (pn.i2 && pn.i2.index === 0) delete pn.i2.index
      }
    }
    for (const pin of pins) {
      const v = (pin as { value?: unknown }).value
      if (!v || typeof v !== 'object') continue
      const cv = v as { class?: number; bConcreteValue?: { value?: unknown; indexOfConcrete?: number } }
      const pinI1 = (pin as { i1?: { kind?: number; index?: number } }).i1
      if (gid === 169 || gid === 170) {
        // 拼装列表：count pin 是普通 VarBase（非 ConcreteBase 包裹）——kind=0 省略
        // （v14 样本 count pin itemType=2207…，无 10 00；2026-08-29 游戏核验矩阵抓出）
        if (cv.class !== 10000) {
          if (pinI1?.kind === 3 && (pinI1?.index ?? 0) === 0) normalizeScalarEditorWire(cv)
          continue
        }
        if (!cv.bConcreteValue) continue
        // 元素 pin：走图变量元素规则（非默认值保留 alreadySetVal + 显式 payload，
        // v14 样本 int 23/233 有 f2=1；默认值空 payload 无 f2）；元素 ioc vendor 已写（int=0 省略/str=1）
        normalizeScalarEditorWire(cv.bConcreteValue.value)
        continue
      }
      if (cv.class !== 10000 || !cv.bConcreteValue) continue
      const isGetIn0 = gid === 18 && pinI1?.kind === 3 && (pinI1?.index ?? 0) === 0
      // 显式赋值语义的 R<T> value pin：即使写 bool false（bEnum.val=0），0 也是"已设置的值"
      // 而非"未设置"——若按默认值零清 alreadySetVal，引擎按"未设置"回退 bool 默认 true。
      // 证据：2026-09-01 rubik 复盘（set 族）；2026-12-09 足球 kit-listen 真机铁证
      // `held.set(false)` → Set Local Variable InParam[1] 运行时写出 Boolean=1
      // （set_local_variable 家族此前漏在保护名单外，真机日志 2026-12-09_11-49-45 帧 88/89）。
      // - 323/22：set_node_graph_variable / set_custom_variable 的 value pin
      // - 19：set_local_variable InParam[1]（局部变量写值）
      // - 18：get_local_variable InParam[0]（局部变量创建默认值，故 bool 局部变量默认 false 同受影响）
      // 只对 InParam value pin 生效；OutParam（如 gid18 输出锚）不受影响。
      const isSetValuePin =
        ((gid === 323 || gid === 22) &&
          pinI1?.kind === 3 &&
          (pinI1?.index ?? 0) === (gid === 323 ? 1 : 2)) ||
        (gid === 19 && pinI1?.kind === 3 && (pinI1?.index ?? 0) === 1) ||
        (gid === 18 && pinI1?.kind === 3 && (pinI1?.index ?? 0) === 0)
      // isGetIn0 的零值清空语义仍管其它标量；isSetValuePin 单独触发显式 bool false 保留
      normalizePinInner(cv.bConcreteValue.value, isGetIn0, isSetValuePin)
      if (gid === 18 || gid === 19) {
        const vt = (cv.bConcreteValue.value as
          | { itemType?: { type_server?: { type?: number } } }
          | undefined)?.itemType?.type_server?.type
        const ioc = vt !== undefined ? SERVER_LOCAL_VAR_IOC_BY_VARTYPE[vt] : undefined
        // ioc=0（bool）编辑器省略不写（v10 样本无 f1）
        if (ioc !== undefined && ioc !== 0) cv.bConcreteValue.indexOfConcrete = ioc
      }
      if (gid === 18 && pinI1?.kind === 4 && (pinI1?.index ?? 0) === 1) {
        // Get OutParam[1]（读值输出）= 类型默认值锚（零值形态，与初始值无关）——
        // 2026-08-29 矩阵批次 7 实样：Get bool 默认 true 时 OutParam[1] 仍是 false 空 payload；
        // v11/v13 默认值样本 InParam[0]==OutParam[1]（默认锚），规则自洽
        const inner = cv.bConcreteValue.value as {
          bInt?: unknown
          bFloat?: unknown
          bEnum?: unknown
          bString?: unknown
          bId?: unknown
          bVector?: { val?: unknown }
          alreadySetVal?: boolean
        }
        delete inner.alreadySetVal
        if (inner.bInt) inner.bInt = {}
        else if (inner.bFloat) inner.bFloat = {}
        else if (inner.bEnum) inner.bEnum = {}
        else if (inner.bString) inner.bString = {}
        else if (inner.bId) inner.bId = {}
        else if (inner.bVector) inner.bVector = { val: {} }
      }
    }
  }
}

function normalizeGraphVarEditorWire(val: unknown): void {
  if (!val || typeof val !== 'object') return
  const v = val as {
    class?: number
    itemType?: unknown
    bArray?: { entries: unknown[] }
  }
  const stripKind = (it: unknown) => {
    if (!it || typeof it !== 'object') return
    const t = it as { type_server?: { kind?: number } }
    if (t.type_server && t.type_server.kind === 0) delete t.type_server.kind
  }
  stripKind(v.itemType)
  if (v.class === 10002 && v.bArray) {
    if (v.bArray.entries.length === 0) {
      // 空列表：列表层 alreadySetVal 也省略（编辑器 v6 变量_6..10）
      delete (v as { alreadySetVal?: boolean }).alreadySetVal
    }
    for (const e of v.bArray.entries) normalizeScalarEditorWire(e)
    return
  }
  // 顶层标量图变量（int/float/str/bool/vec3…）：与列表元素同一 VarBase 形态
  normalizeScalarEditorWire(val)
}

function applyGraphVariables(graph: GiaGraph, variables: Variable[]) {
  for (const v of variables) {
    let nodeType: NodeType
    let value: unknown
    if (v.type === 'dict') {
      if (!v.dict) {
        throw new Error(`[error] dict variable "${v.name}" missing key/value types`)
      }
      nodeType = dictNodeType(v.dict.k, v.dict.v)
      value = buildDictValue(v)
    } else if (v.type.endsWith('_list')) {
      nodeType = valueTypeToNodeType(v.type)
      value = buildListValue(v)
    } else {
      nodeType = valueTypeToNodeType(v.type)
      value = v.value
    }
    const graphVar = graph.add_graph_var(v.name, nodeType, false, value as never)
    if (graphVar && value === undefined) {
      graphVar.val = undefined as never
    }
  }
}

export type ServerGraphMode = 'server' | 'status' | 'class' | 'item'
export type GiaGraph = Graph<ServerGraphMode>
export type GiaNode = Node<ServerGraphMode>

function extractCompositeIdFromArgs(args: Argument[] | undefined): number | undefined {
  const arg = args?.[0]
  if (!arg || arg.type === 'conn') return undefined
  return Number(arg.value)
}

function readStructConn(arg: Argument | null | undefined): { structId: number; kind: 'struct' | 'struct_list' } | null {
  if (!arg || arg.type !== 'conn') return null
  const value = (arg as ConnectionArgument).value as { type?: string; structId?: number } | undefined
  if (!value || (value.type !== 'struct' && value.type !== 'struct_list')) return null
  if (typeof value.structId !== 'number') {
    throw new Error('[error] struct connection missing structId（IR conn.value.structId 必填）')
  }
  return { structId: value.structId, kind: value.type as 'struct' | 'struct_list' }
}

function findOrCreateParamPin(giaNode: any, kind: number, index: number) {
  const pins = (giaNode.pins = giaNode.pins || [])
  let pin = pins.find((p: any) => {
    const pk = p.i1 ? Number(p.i1.kind) : Number(p.kind)
    const pi = p.i1 ? Number(p.i1.index ?? 0) : Number(p.index ?? 0)
    return pk === kind && pi === index
  })
  if (!pin) {
    pin = new Pin(giaNode.ConcreteId ?? giaNode.GenericId, kind, index)
    pins.push(pin)
  }
  return pin
}

/** 给 Pin 写结构体具体化：type=Struct/StructList + indexOfConcrete(ioc) + ConcreteBase value。 */
function setStructPin(pin: any, nodeId: number, kind: 'struct' | 'struct_list', structId: number) {
  const profile = structProfileOf(nodeId, kind)
  if (!profile) {
    throw new Error('[error] struct concrete profile missing for nodeId=' + nodeId + ' kind=' + kind)
  }
  const concrete = buildStructConcreteValue(kind, structId, profile.ioc)
  if (typeof pin.setType === 'function') {
    pin.setType(structNodeType(kind))
    pin.indexOfConcrete = profile.ioc
    pin.value = concrete
  } else {
    pin.type = structVarType(kind)
    pin.value = concrete
  }
}

/**
 * 原生泛型节点的结构体具体化（usingStruct + ConcreteBase）。
 * 输入侧类型来自 args 里 conn 的 {type:'struct'|'struct_list', structId}；
 * 输出侧来自 irNode.structOutput（get 类节点）或从输入推导（list item）。
 */
const STRUCT_NODE_ID_BY_IR_TYPE: Record<string, number> = {
  set_custom_variable: 22,
  set_node_graph_variable: 323,
  get_node_graph_variable: 337,
  get_custom_variable: 50,
  assembly_list: 169,
  get_corresponding_value_from_list: 128
}

type StructPinSpec = { irNodeId: number; nodeId: number; pinKind: number; pinIndex: number; kind: 'struct' | 'struct_list'; structId: number }
const STRUCT_PIN_SPECS: StructPinSpec[] = []
const STRUCT_USING_ENTRIES = new Map<number, any[]>()

function recordStructPin(giaNode: any, irNodeId: number, pinKind: number, pinIndex: number, kind: 'struct' | 'struct_list', structId: number, nodeId: number) {
  if (!structProfileOf(nodeId, kind)) {
    throw new Error('[error] struct concrete profile missing for nodeId=' + nodeId + ' kind=' + kind)
  }
  // 给 Pin 一个可比较的占位类型（数字 VarType）：materializeOrdinaryGraphEdges 的 assertDataPins
  // 会比对边两端 type；struct pin 编码在 encode 后单独补（vendor Pin.encode 不认 struct）。
  const pins = (giaNode.pins = giaNode.pins || [])
  let pin = pins.find((p: any) => (p.i1 ? Number(p.i1.kind) : Number(p.kind)) === pinKind && (p.i1 ? Number(p.i1.index ?? 0) : Number(p.index ?? 0)) === pinIndex)
  if (!pin) {
    pin = new Pin(giaNode.ConcreteId ?? giaNode.GenericId, pinKind, pinIndex)
    pins.push(pin)
  }
  pin.type = structNodeType(kind)
  pin.value = null
  STRUCT_PIN_SPECS.push({ irNodeId, nodeId, pinKind, pinIndex, kind, structId })
  const list = STRUCT_USING_ENTRIES.get(irNodeId) ?? []
  list.push(buildStructUsingEntry(nodeId, kind, structId))
  STRUCT_USING_ENTRIES.set(irNodeId, list)
}

/**
 * 记录原生泛型节点的结构体具体化需求。真正的 pin 写入在 graph.encode() 之后做：
 * vendor Pin.encode 不支持 struct/struct_list（all_value_var/list_pin_body 均不认），
 * 所以这里不动 pin，只在 encode 后按编辑器样本形态补 NodePin + usingStruct。
 */
function applyStructNodeSpecialization(giaNode: any, irNode: any, _resolvedNodeId: number) {
  const kindNodeId = STRUCT_NODE_ID_BY_IR_TYPE[String(irNode.type ?? '')]
  if (!kindNodeId) return
  const nodeId = kindNodeId
  const args = (irNode.args ?? []) as Array<Argument | null>
  const recordInput = (pinIndex: number, kind: 'struct' | 'struct_list', structId: number) =>
    recordStructPin(giaNode, irNode.id, 3, pinIndex, kind, structId, nodeId)
  const recordOutput = (pinIndex: number, kind: 'struct' | 'struct_list', structId: number) =>
    recordStructPin(giaNode, irNode.id, 4, pinIndex, kind, structId, nodeId)

  if (nodeId === 50 || nodeId === 337) {
    if (irNode.structOutput && typeof irNode.structOutput.structId === 'number') {
      recordOutput(0, irNode.structOutput.kind, irNode.structOutput.structId)
    }
  }
  if (nodeId === 22 || nodeId === 323) {
    for (let i = 0; i < args.length; i += 1) {
      const conn = readStructConn(args[i])
      if (conn) recordInput(i, conn.kind, conn.structId)
    }
  }
  // assembly_list 只在存在 struct 元素时才做结构体具体化；普通 int_list 等字面量列表走 vendor 原编码
  // （2026-12-10 回归修复：expandListLiterals 把 int_list 字面量展开成 assembly_list，不能强制要求 struct conn）。
  if (nodeId === 169) {
    const structConns: Array<{ argIndex: number; structId: number }> = []
    for (let i = 0; i < args.length; i += 1) {
      const conn = readStructConn(args[i])
      if (!conn) continue
      if (conn.kind !== 'struct') {
        throw new Error('[error] assembly_list struct 元素必须是 struct（收到 ' + conn.kind + '）')
      }
      structConns.push({ argIndex: i, structId: conn.structId })
    }
    if (structConns.length === 0) return
    for (const item of structConns) recordInput(item.argIndex + 1, 'struct', item.structId)
    recordOutput(0, 'struct_list', structConns[0].structId)
  }
  if (nodeId === 128) {
    const listConn = readStructConn(args[0])
    if (listConn && listConn.kind === 'struct_list') {
      recordInput(0, 'struct_list', listConn.structId)
      recordOutput(0, 'struct', listConn.structId)
    }
  }
}

function applyCompositeCallPinType(
  pin: Pin,
  typeName: string | null | undefined
): boolean {
  const type = String(typeName ?? '')
  // 2026-12-09 编辑器物化结构体差分：struct -> {t:'s'}；struct_list -> L<Struct>。
  // 结构体 id 不在 pin 上（由被调 CompositeDef 的 valueId/usingStruct 携带），pin 类型即可。
  if (type === 'struct') {
    pin.setType({ t: 's', f: [] } as any)
    return true
  }
  if (type === 'struct_list') {
    pin.setType({ t: 'l', i: { t: 's', f: [] } } as any)
    return true
  }
  const bt = compositeTypeToBaseTag(type)
  if (!bt) return false
  pin.setType(
    type.endsWith('_list') ? ({ t: 'l', i: { t: 'b', b: bt } } as any) : ({ t: 'b', b: bt } as any)
  )
  return true
}

function compositeTypeToBaseTag(
  type: string
): 'Str' | 'Bol' | 'Int' | 'Flt' | 'Vec' | 'Ety' | 'Gid' | 'Cfg' | 'Fct' | 'Pfb' | null {
  switch (type) {
    case 'bool':
      return 'Bol'
    case 'int':
      return 'Int'
    case 'float':
      return 'Flt'
    case 'str':
      return 'Str'
    case 'vec3':
      return 'Vec'
    case 'guid':
      return 'Gid'
    case 'entity':
      return 'Ety'
    case 'faction':
      return 'Fct'
    case 'config_id':
      return 'Cfg'
    case 'prefab_id':
      return 'Pfb'
    default:
      if (type.endsWith('_list')) {
        const elementType = type.slice(0, -5)
        return compositeTypeToBaseTag(elementType)
      }
      return null
  }
}

function resolveServerGraphMode(graphType: ServerGraphSubType | undefined): ServerGraphMode {
  switch (graphType) {
    case 'status':
      return 'status'
    case 'class':
      return 'class'
    case 'item':
      return 'item'
    case 'entity':
    default:
      return 'server'
  }
}

const SERVER_GRAPH_RUNTIME_MODES = new Set<ServerGraphRuntimeMode>(['beyond', 'classic'])

function resolveServerGraphRuntimeMode(
  mode: ServerGraphRuntimeMode | undefined
): ServerGraphRuntimeMode {
  const resolved = mode ?? 'beyond'
  if (!SERVER_GRAPH_RUNTIME_MODES.has(resolved)) {
    throw new Error(`[error] invalid server graph mode: ${String(mode)}`)
  }
  return resolved
}

function assertServerGraphRuntimeModeCompatible(
  mode: ServerGraphRuntimeMode,
  subType: ServerGraphSubType | undefined
) {
  const resolvedSubType = subType ?? 'entity'
  if (mode === 'classic' && resolvedSubType === 'class') {
    throw new Error('[error] classic mode does not allow class graph type')
  }
}

/** 2026-08-19：校验 set_node_graph_variable 值类型与变量声明类型一致。
 *  裸数字会推断为 float，赋给 int 变量会在游戏拒载/行为异常（curBlock Float1.0 事故实证）。 */
function validateSetNodeGraphVariableTypes(ir: IRDocument): void {
  const varTypeByName = new Map<string, string>()
  for (const v of ir.variables ?? []) varTypeByName.set(v.name, v.type)
  const scan = (nodes: readonly IRNode[] | undefined, scope: string): void => {
    for (const n of nodes ?? []) {
      if (n.type !== 'set_node_graph_variable') continue
      const nameArg = n.args?.[0]
      const name = nameArg?.type === 'str' ? String(nameArg.value) : undefined
      const valueArg = n.args?.[1]
      const valueType = valueArg?.type
      // conn（复合输出/数据引脚）与 capture（复合输入）类型由上游解析，跳过字面量校验
      if (String(valueType) === 'conn' || String(valueType) === 'capture') continue
      const varType = name ? varTypeByName.get(name) : undefined
      if (
        varType &&
        valueType &&
        valueType !== varType &&
        !(varType === 'dict' && valueType === 'dict')
      ) {
        console.warn(
          `[warn] set_node_graph_variable("${name}")${scope} 值类型 "${valueType}" ` +
            `与变量声明类型 "${varType}" 不匹配（node id=${n.id}）；` +
            `裸数字会推断为 float，int 变量请用 new int(n)`
        )
      }
    }
  }
  scan(ir.nodes, '')
  const compositeDefs = (ir as { compositeDefs?: Array<{ name?: string; id?: number; implNodes?: readonly IRNode[] }> })
    .compositeDefs
  for (const def of compositeDefs ?? []) {
    scan(def.implNodes, `（复合 ${def.name ?? def.id ?? '?'}）`)
  }
}

/**
 * 局部变量 Set/Get 类型一致性校验（O-29-07 修复，2026-08-29）：
 * server 局部变量身份走 E<1016> 连线（Set InParam[0] conn → Get），Set 值类型必须与
 * Get 声明类型一致（variables.md "Get/Set 类型必须一致"实证）。运行时对原始数组的
 * matchTypes 会把三元 number 数组误判为 vec3 字面量 → set_local_variable 值 arg 类型
 * 错位且无任何报错（静默丢值/错值）——这里编译期硬拦截。
 * client 的 Set 以名字识别（args[0] 为 str 非 conn），自动跳过；类型由 Stage 1 检查保证。
 */
export function validateLocalVariableTypeConsistency(ir: IRDocument): void {
  const nodes = ir.nodes ?? []
  const argTypeOf = (arg: Argument | undefined): string | undefined => {
    if (!arg) return undefined
    if (arg.type === 'conn') return arg.value.type
    return arg.type
  }
  const scan = (list: readonly IRNode[] | undefined, scope: string): void => {
    // Node IDs are local to each root/impl graph. A Composite get id can coincide
    // with an unrelated root get of another type; resolve only within this scope.
    const byId = new Map((list ?? []).map((n) => [n.id, n]))
    for (const n of list ?? []) {
      if (n.type !== 'set_local_variable') continue
      const args = n.args ?? []
      const idArg = args[0]
      if (!idArg || idArg.type !== 'conn') continue // client 名字 pin / 异常 IR：跳过
      const getNode = byId.get(idArg.value.node_id)
      if (!getNode || getNode.type !== 'get_local_variable') continue
      const getType = argTypeOf(getNode.args?.[0])
      if (!getType || getType === 'generic') continue
      const setType = argTypeOf(args[1])
      if (!setType || setType === 'generic') continue
      if (setType !== getType) {
        throw new Error(
          `[error] set_local_variable${scope} 值类型 "${setType}" 与局部变量类型 ` +
            `"${getType}" 不一致（node id=${n.id} → get id=${getNode.id}）；` +
            `列表值没有字面量形态，请用 f.assemblyList([...], '${getType.endsWith('_list') ? getType.slice(0, -5) : getType}') 拼装`
        )
      }
    }
  }
  scan(nodes, '')
  const compositeDefs = (ir as { compositeDefs?: Array<{ name?: string; id?: number; implNodes?: readonly IRNode[] }> })
    .compositeDefs
  for (const def of compositeDefs ?? []) {
    scan(def.implNodes, `（复合 ${def.name ?? def.id ?? '?'}）`)
  }
}

export function irToGia(ir: IRDocument, opts: IrToGiaOptions): Uint8Array {
  if (ir.graph.type === 'client') {
    // TS cannot narrow the IRDocument union through the nested graph.type discriminant.
    return clientIrToGia(ir as ClientIRDocument, opts)
  }

  const graphId = opts.graphId ?? ir.graph?.id ?? 1073741825
  const name = opts.name ?? ir.graph?.name ?? '_GSTS_Generated_Graph'
  const signalSource = [...(opts.signalRegistry?.values() ?? [])]
    .map((signal) => signal.encoding?.source)
    .find((source) => source !== undefined)
  const uid = opts.uid ?? signalSource?.uid ?? 100000001

  if (!ir.nodes || ir.nodes.length === 0) {
    throw new Error('IR document must have at least one node')
  }

  validateSetNodeGraphVariableTypes(ir)

  const expanded = expandListLiterals(ir)
  ir = expanded.ir
  validateLocalVariableTypeConsistency(ir)
  const timerDispatchAggregate =
    opts.optimize?.timerDispatchAggregate ?? process.env.GSTS_OPT_TIMER_DISPATCH === '1'
  ir = optimizeTimerDispatchAggregate(ir, timerDispatchAggregate)

  const graphInfo = buildExecutionGraph(ir.nodes!)
  const serverSubType = ir.graph.type === 'server' ? ir.graph.sub_type : undefined
  const serverMode = resolveServerGraphMode(serverSubType)
  const graphRuntimeMode = ir.graph.type === 'server' ? ir.graph.mode : undefined
  const resolvedRuntimeMode = resolveServerGraphRuntimeMode(graphRuntimeMode)
  assertServerGraphRuntimeModeCompatible(resolvedRuntimeMode, serverSubType)
  const graph: GiaGraph = new Graph<ServerGraphMode>(serverMode, uid, name, graphId)
  if (resolvedRuntimeMode === 'classic') {
    graph.rootModeFlag = 1
  }
  const nodesById = new Map<NodeId, GiaNode>()
  const irDoc = ir as { compositeDefs?: CompositeDefIR[]; variables?: Variable[] }
  const positions = layoutPositions(ir.nodes!, graphInfo, irDoc.compositeDefs ?? [])
  const connIndex = buildConnTypeIndex(ir)
  const varsByName = buildVarsByName(ir)
  // 合并复合节点声明的图变量到主图（compositeDefs 仅 ServerIRDocument 有）
  const mainVarNames = new Set(irDoc.variables?.map((v) => v.name) ?? [])
  const allVars = [...(irDoc.variables ?? [])]
  for (const cd of irDoc.compositeDefs ?? []) {
    if (cd.implVariables) {
      for (const v of cd.implVariables) {
        if (!mainVarNames.has(v.name)) {
          mainVarNames.add(v.name)
          allVars.push(v)
        }
      }
    }
  }
  applyGraphVariables(graph, allVars)

  // 以下为引脚设置逻辑
  type ValueArgument = Exclude<Argument, ConnectionArgument | null>
  const isValueArg = (a: Argument | undefined): a is ValueArgument => !!a && a.type !== 'conn'

  const setArgValue = (
    giaNode: GiaNode,
    pinIndex: number,
    argIndex: number,
    nodeType: string,
    arg: ValueArgument
  ) => {
    try {
      if (arg.type === 'enum' || arg.type === 'enumeration') {
        setEnumArgValue(giaNode, pinIndex, argIndex, nodeType, arg.value)
      } else {
        setLiteralArgValue(giaNode, pinIndex, argIndex, nodeType, arg.type, arg.value)
      }
    } catch (e) {
      console.error(
        `[error] failed to set value for pin ${pinIndex} of node ${nodeType} (id=${giaNode.NodeIndex})\n`
      )
      throw e
    }
  }

  const ensureIRConnectionPins = (giaNode: GiaNode, irNode: IRNode) => {
    for (const [index, arg] of (irNode.args ?? []).entries()) {
      // Pin-hole and special-arg adapters already created pins in physical index space.
      // Re-applying logical indexes would overwrite hidden holes or recreate signal pins.
      if (
        isSharedPinHoleAdapterNodeType(irNode.type) ||
        isSharedSpecialArgAdapterNodeType(irNode.type)
      )
        continue
      if (arg && arg.type !== 'conn') ensureTypedPin(giaNode, 3, index, arg.type)
      else if (arg?.type === 'conn') ensureTypedPin(giaNode, 3, index, arg.value.type, true)
    }
    if (!isSharedSpecialArgAdapterNodeType(irNode.type)) {
      const outputs = connIndex.get(irNode.id)
      outputs?.forEach((info, index) => ensureTypedPin(giaNode, 4, index, info.type, true))
    }
  }

  const filterUnkPins = (giaNode: GiaNode) => {
    normalizeOrdinaryVendorPins(giaNode as any)
  }

  const applyGetNodeGraphVariableNamePin = (nodeType: string, giaNode: GiaNode, irNode: IRNode) => {
    if (nodeType !== 'get_node_graph_variable') return
    const nameArg = irNode.args?.[0]
    if (!nameArg || nameArg.type !== 'str') return
    if (giaNode.pins.some((pin) => pin.kind === 3 && pin.index === 0)) return
    const p = new Pin(giaNode.ConcreteId!, 3, 0)
    p.setType({ t: 'b', b: 'Str' })
    p.setVal(nameArg.value)
    giaNode.pins.unshift(p)
  }

  const applySpecialArgs = (nodeType: string, giaNode: GiaNode, irNode: IRNode): boolean => {
    // Shared pin-hole family (P5-W9): null-hole literal apply for all 9 named adapters.
    if (isSharedPinHoleAdapterNodeType(nodeType)) {
      if (applyPinHoleLiteralArgs(nodeType, giaNode, irNode.args)) return true
    }

    // Shared special-arg family (P5-W10): signal / assembly / multiple_branches.
    if (isSharedSpecialArgAdapterNodeType(nodeType)) {
      return applySpecialArgLiteralArgs(nodeType, giaNode, irNode.args)
    }

    return false
  }

  const applyGenericArgs = (nodeType: string, giaNode: GiaNode, irNode: IRNode) => {
    applyOrdinaryLiteralArgs(giaNode as any, {
      nodeId: irNode.id,
      nodeType,
      args: irNode.args,
      nodeIndex: irNode.id,
      mode: serverMode
    })
  }

  const remapInputIndexForHiddenPin = (nodeType: string, idx: number): number => {
    // Shared pin-hole family (P5-W9).
    if (isSharedPinHoleAdapterNodeType(nodeType)) {
      return remapPinHoleInputIndex(nodeType, idx)
    }
    // Shared special-arg (P5-W10): root layout already patches assembly +1 into
    // dataConnections; only the signal name→data shift (send_signal and the
    // 发送客户端脚本信号 family, whose IR arg0 is also the ClientExec name) remains
    // for mapInputIndex.
    // Composite vendor edges call remapSpecialArgInputIndex directly for full family.
    if (nodeType === 'send_signal' || nodeType === 'send_signal_to_client_script') {
      return remapSpecialArgInputIndex(nodeType, idx)
    }
    return idx
  }

  const remapOutputIndexForHiddenPin = (nodeType: string, idx: number): number => {
    switch (nodeType) {
      case 'when_path_reaches_waypoint':
        return idx >= 3 ? idx + 1 : idx // hole at 3
      default:
        return idx
    }
  }

  const irNodeTypeById = new Map<NodeId, string>()
  const assemblyDictMeta = new Map<NodeId, { keyConn: boolean[] }>()
  const calledCompositeIds: number[] = []
  const compositeCallNodeIndices = new Map<number, number>() // nodeIndex → compositeId

  // 构建 compositeId → CompositeDefIR 查找表（用于添加 pins 和 compositePinIndex）
  const compositeDefById = new Map<number, CompositeDefIR>()
  for (const cd of (irDoc.compositeDefs ?? []) as CompositeDefIR[]) {
    compositeDefById.set(cd.id, cd)
  }

  for (const irNode of ir.nodes!) {
    if (!isCompositeCallNode(irNode)) continue
    const compositeId = readCompositeCallId(irNode)
    const calledDef = compositeId === undefined ? undefined : compositeDefById.get(compositeId)
    if (calledDef) {
      validateCompositeCallOutflowConnections(irNode, calledDef, graphInfo.flowConnections)
    }
  }

  ir.nodes!.forEach((irNode) => {
    const nodeType = irNode.type

    // 复合调用标记节点
    if (nodeType === '__composite_call__') {
      const compositeId = extractCompositeIdFromArgs(irNode.args)
      if (compositeId !== undefined) {
        calledCompositeIds.push(compositeId)
        compositeCallNodeIndices.set(irNode.id, compositeId)
      }
      const giaNode: GiaNode = new Node<ServerGraphMode>(
        irNode.id,
        serverMode,
        0 as NodeIdFor<ServerGraphMode>
      )
      const layoutPos = positions.get(irNode.id)!
      giaNode.setPos(layoutPos[0] / 300, layoutPos[1] / 200)

      // 添加 InParam/OutParam pins（带 compositePinIndex）
      const cdef = compositeId !== undefined ? compositeDefById.get(compositeId) : undefined
      if (cdef) {
        const callArgs = irNode.args ?? []
        for (let i = 0; i < cdef.inputs.length; i++) {
          const input = cdef.inputs[i]
          const ai = i + 1
          const arg: Argument | null = ai < callArgs.length ? (callArgs[ai] ?? null) : null
          const p = new Pin(giaNode.ConcreteId!, 3, input.index) // InParam
          ;(p as any).compositePinIndex = input.pinIndex
          applyCompositeCallPinType(p, input.type as string)
          giaNode.pins.push(p)
        }
        // 从 IR args[1..] 填充 InParam 字面量值（args[0] 是 compositeId）。
        // 命名/稀疏输入优先使用 compositeInputIndex，避免只传第二个参数时被压缩成 pin 0。
        for (let ai = 1; ai < callArgs.length; ai++) {
          const arg = callArgs[ai]
          const pinIdx = (arg as any)?.compositeInputIndex ?? ai - 1
          if (!arg || arg.type === 'conn') continue
          if (pinIdx < cdef.inputs.length) {
            setLiteralArgValue(giaNode, pinIdx, ai, nodeType, arg.type, arg.value)
          }
        }
        // 纯数据复合不添加 OutParam pin——输出由 CompositeDef 隐式定义
        if (cdef.inflows.length > 0) {
          for (const output of cdef.outputs) {
            const p = new Pin(giaNode.ConcreteId!, 4, output.index) // OutParam
            applyCompositeCallPinType(p, output.type as string)
            giaNode.pins.push(p)
          }
        }
        // 复合调用带执行流（如 修改结构体）：InFlow pin 必须显式物化，否则上游 flow 边指向不存在的 pin。
        for (const inflow of cdef.inflows) {
          const p = new Pin(giaNode.ConcreteId!, 1, inflow.index) // InFlow
          ;(p as any).compositePinIndex = inflow.pinIndex
          ;(p as any).type = 0
          giaNode.pins.push(p)
        }
        // 不在此处添加 OutFlow pin。graph.flow() 在循环中为有下游连接的 outflow 创建 pin，
        // 无下游连接的 outflow 在终端节点生成阶段通过连接 Print_String 节点创建 pin。
      }

      irNodeTypeById.set(irNode.id, nodeType)
      nodesById.set(irNode.id, giaNode)
      graph.add_node(giaNode)
      return
    }

    const nodeId = resolveGiaNodeId(irNode, connIndex, varsByName, resolvedRuntimeMode)

    irNodeTypeById.set(irNode.id, nodeType)
    if (nodeType === 'assembly_dictionary') {
      const args = irNode.args ?? []
      const keyConn: boolean[] = []
      for (let i = 0; i < args.length; i += 2) {
        const key = args[i]
        const keyIsConn = !!key && key.type === 'conn'
        keyConn.push(keyIsConn)
      }
      assemblyDictMeta.set(irNode.id, { keyConn })
    }
    const giaNode: GiaNode = createOrdinaryVendorNode({
      nodeId: irNode.id,
      nodeType,
      args: irNode.args,
      nodeIndex: irNode.id,
      mode: serverMode,
      concreteNodeId: nodeId,
      applyLiterals: false
    })
    const layoutPos = positions.get(irNode.id)!
    giaNode.setPos(layoutPos[0] / 300, layoutPos[1] / 200)

    applyGetNodeGraphVariableNamePin(nodeType, giaNode, irNode)

    if (!applySpecialArgs(nodeType, giaNode, irNode)) {
      applyGenericArgs(nodeType, giaNode, irNode)
    }
    ensureIRConnectionPins(giaNode, irNode)
    applyStructNodeSpecialization(giaNode, irNode, nodeId)

    filterUnkPins(giaNode)

    nodesById.set(irNode.id, giaNode)
    graph.add_node(giaNode)
  })

  materializeOrdinaryGraphEdges({
    graph,
    nodesById,
    flowEdges: graphInfo.flowConnections,
    onMissingFlowEndpoint: ({ fromId, toId, fromIndex, toIndex }) => {
      throw new Error(
        `[error] bad flow connection ${fromId}->${toId}, index=${fromIndex}->${toIndex}`
      )
    }
  })

  // === 为未连接下游的复合 outflow 生成终端 Print_String 节点 ===
  // 参考文件（顺序执行.gia 等）中，每个无下游的 outflow 出口都有一个 Print_String 终端节点
  let nextTerminalId = Math.max(...ir.nodes!.map((n) => n.id)) + 1

  // 构建执行子图邻接表，用于下游节点递归搜索
  const execChildren = new Map<number, number[]>()
  for (const fc of graphInfo.flowConnections) {
    const children = execChildren.get(fc.fromId) ?? []
    children.push(fc.toId)
    execChildren.set(fc.fromId, children)
  }

  for (const [compositeNodeId, compositeId] of compositeCallNodeIndices) {
    const cdef = compositeDefById.get(compositeId)
    if (!cdef || cdef.outflows.length === 0 || cdef.inflows.length === 0) continue

    // 收集已连接的 outflow 索引
    const connectedOutflows = new Set<number>()
    const downstreamTargets: number[] = []
    for (const fc of graphInfo.flowConnections) {
      if (fc.fromId === compositeNodeId) {
        connectedOutflows.add(fc.fromIndex)
        downstreamTargets.push(fc.toId)
      }
    }

    const compositeNode = nodesById.get(compositeNodeId)
    const compositePos = positions.get(compositeNodeId)
    if (!compositeNode || !compositePos) continue

    // 计算所有已连接 outflow 的下游节点（递归）的最大 Y 坐标
    // 确保未连接的 outflow 终端放在所有下游节点之下，避免边交叉
    let maxDownstreamY = -Infinity
    const visited = new Set<number>()
    const queue = [...downstreamTargets]
    while (queue.length > 0) {
      const nid = queue.shift()!
      if (visited.has(nid)) continue
      visited.add(nid)
      const pos = positions.get(nid)
      if (pos && pos[1] > maxDownstreamY) maxDownstreamY = pos[1]
      const children = execChildren.get(nid)
      if (children) {
        for (const child of children) {
          if (!visited.has(child)) queue.push(child)
        }
      }
    }

    // 不为未连接的 outflow 创建终端 PrintString 节点（匹配游戏编辑器行为）
    // 游戏编辑器中 composite call 节点可以没有 OutFlow pin
  }

  const syntheticCallNodeIds = new Set(compositeCallNodeIndices.keys())
  const rootDataEdges = splitSyntheticSourceDataEdges(
    graphInfo.dataConnections,
    syntheticCallNodeIds
  )
  const mapRootOutputIndex = (nodeId: number, pinIndex: number) =>
    remapOutputIndexForHiddenPin(irNodeTypeById.get(nodeId) ?? '', pinIndex)
  const mapRootInputIndex = (nodeId: number, pinIndex: number) =>
    remapInputIndexForHiddenPin(irNodeTypeById.get(nodeId) ?? '', pinIndex)

  materializeOrdinaryGraphEdges({
    graph,
    nodesById,
    dataEdges: rootDataEdges.ordinary,
    mapOutputIndex: mapRootOutputIndex,
    mapInputIndex: mapRootInputIndex,
    onMissingDataEndpoint: ({ fromId, toId, fromIndex, toIndex }) => {
      throw new Error(
        `[error] bad data connection ${fromId}->${toId}, index=${fromIndex}->${toIndex}`
      )
    }
  })

  // Composite-call outputs are OutParam overlays, not ordinary vendor endpoints.
  materializeSyntheticSourceDataEdges({
    dataEdges: rootDataEdges.syntheticSource,
    syntheticSourceIds: syntheticCallNodeIds,
    mapOutputIndex: mapRootOutputIndex,
    mapInputIndex: mapRootInputIndex,
    connect: (edge, fromIndex, toIndex) => {
      const from = nodesById.get(edge.fromId)
      const to = nodesById.get(edge.toId)
      if (!from || !to) {
        throw new Error(`[error] bad composite output connection ${edge.fromId}->${edge.toId}`)
      }
      graph.connect(from, to, fromIndex, toIndex)
    }
  })

  // 应用复合节点之间的数据连线
  const compositeDataEdges = (ir as any).compositeDataEdges as
    | Array<{
        fromNodeId: number
        fromPinIndex: number
        toMarkerId: number
        toPinIndex: number
      }>
    | undefined
  // 构建已存在连接的集合，避免 compositeDataEdges 重复连接
  const existingConnections = new Set(
    graphInfo.dataConnections.map(
      (c: { fromId: number; toId: number; fromIndex: number; toIndex: number }) =>
        `${c.fromId}-${c.fromIndex}-${c.toId}-${c.toIndex}`
    )
  )
  if (compositeDataEdges) {
    for (const edge of compositeDataEdges) {
      const key = `${edge.fromNodeId}-${edge.fromPinIndex}-${edge.toMarkerId}-${edge.toPinIndex}`
      if (existingConnections.has(key)) continue
      const from = nodesById.get(edge.fromNodeId)
      const to = nodesById.get(edge.toMarkerId)
      if (from && to) {
        graph.connect(from, to, edge.fromPinIndex, edge.toPinIndex)
      }
    }
  }

  // struct 具化 pin 在 vendor Pin.encode 不可编码（all_value_var/list_pin_body 不认 struct）：
  // 先从 Pin 列表摘掉，encode 后按编辑器样本补等价 NodePin（type 25/26 + ConcreteBase + usingStruct）。
  const structRemovedPins: Array<{ spec: StructPinSpec; pin: any }> = []
  for (const spec of STRUCT_PIN_SPECS) {
    const node = nodesById.get(spec.irNodeId)
    if (!node) continue
    const idx = (node.pins || []).findIndex((p: any) => p.kind === spec.pinKind && p.index === spec.pinIndex)
    if (idx >= 0) {
      structRemovedPins.push({ spec, pin: node.pins[idx] })
      node.pins.splice(idx, 1)
    }
  }

  let root: GiaRoot
  try {
    root = graph.encode()
    // 图变量列表值按编辑器真实样本归一化（2026-08-29 最小差分，map 1073741915 图 1「int50」=50×0）：
    // 必须在 encode 后的 protobuf 消息上做（add_graph_var 的 val 是原始数组，vendor 在 encode 时才展开）。
    const mainGraphVars = (root.graph as any)?.graph?.inner?.graph?.graphValues as unknown[]
    if (Array.isArray(mainGraphVars)) {
      for (const gv of mainGraphVars) {
        const gvm = gv as { exposed?: boolean; structId?: number; values?: unknown }
        // 编辑器省略默认值字段（exposed=false / structId=0 不写；keyType/valueType=6 保留）
        if (gvm.exposed === false) gvm.exposed = undefined
        if (gvm.structId === 0) gvm.structId = undefined
        normalizeGraphVarEditorWire(gvm.values)
      }
    }
    const mainNodes = (root.graph as any)?.graph?.inner?.graph?.nodes as any[] | undefined
    normalizeNodePinValuesEditorWire(mainNodes)
    // 结构体具化 pin 回填（在 encode 之后，按编辑器样本：type 25/26 + ConcreteBase{ioc,StructBase/ArrayBase} + usingStruct）
    if (mainNodes && STRUCT_PIN_SPECS.length > 0) {
      const encodedByIndex = new Map<number, any>(mainNodes.map((n: any) => [Number(n.nodeIndex), n]))
      const encodedConnectsFor = (targetNode: any, pinIndex: number) => {
        const connects: any[] = []
        for (const c of graph.get_connects() as any[]) {
          if (c.to !== targetNode || c.to_index !== pinIndex) continue
          connects.push({ id: c.from.NodeIndex, connect: { kind: 4, index: c.from_index }, connect2: { kind: 4, index: c.from_index } })
        }
        return connects
      }
      for (const spec of STRUCT_PIN_SPECS) {
        const node = encodedByIndex.get(spec.irNodeId)
        if (!node) throw new Error('[error] encoded struct node missing: ' + spec.irNodeId)
        const rawUsing = STRUCT_USING_ENTRIES.get(spec.irNodeId) ?? []
        const dedup = new Map<string, any>()
        for (const entry of rawUsing) dedup.set(String(entry.typeXxx) + ':' + Number(entry.structId?.structId), entry)
        node.usingStruct = [...dedup.values()]
        const profile = structProfileOf(spec.nodeId, spec.kind)
        if (!profile) throw new Error('[error] struct profile missing at encode for node ' + spec.nodeId)
        node.pins = node.pins ?? []
        const concrete = buildStructConcreteValue(spec.kind, spec.structId, profile.ioc)
        const connects = spec.pinKind === 3 ? encodedConnectsFor(nodesById.get(spec.irNodeId), spec.pinIndex) : []
        const encodedPin: any = {
          i1: { kind: spec.pinKind, index: spec.pinIndex },
          i2: { kind: spec.pinKind, index: spec.pinIndex },
          type: spec.kind === 'struct' ? 25 : 26,
          value: concrete
        }
        if (connects.length) encodedPin.connects = connects
        // 先移除同类同序号的旧 pin（vendor schema 可能已物化 int/dict 占位），再放编辑器形态 pin
        node.pins = node.pins.filter((p: any) => !(Number(p.i1?.kind) === spec.pinKind && Number(p.i1?.index ?? 0) === spec.pinIndex))
        node.pins.push(encodedPin)
        // 拼装列表：编辑器把 1..100 号元素 pin 全部物化成同一 struct 具体化（样本如此）
        if (spec.nodeId === 169 && spec.pinKind === 3) {
          for (const p of node.pins) {
            if (Number(p.i1?.kind) === 3 && Number(p.i1?.index ?? 0) >= 1) {
              p.type = 25
              p.value = concrete
            }
          }
        }
      }
    }
    if (signalSource) {
      const parts = root.filePath.split('-')
      if (parts.length >= 4) {
        root.filePath = `${signalSource.uid}-${parts[1]}-${signalSource.mapId}-${parts.slice(3).join('-')}`
      }
      root.gameVersion = signalSource.gameVersion
    }

    // 修正 composite call 节点的 kind 为 SysGraph(22001) 并设置正确的 nodeId + compositePinIndex
    if (compositeCallNodeIndices.size > 0) {
      if (mainNodes) {
        for (const node of mainNodes) {
          const cid = compositeCallNodeIndices.get(node.nodeIndex)
          if (cid !== undefined) {
            if (node.genericId) {
              node.genericId.kind = NodeGraph_Id_Kind.SysGraph
              node.genericId.nodeId = cid
            }
            if (node.concreteId) {
              node.concreteId.kind = NodeGraph_Id_Kind.SysGraph
              node.concreteId.nodeId = cid
            }
            // 为 InParam pins 设置 compositePinIndex，修正 exec flow 路由
            const cdef = compositeDefById.get(cid)
            if (cdef && node.pins) {
              const isPureData = cdef.inflows.length === 0
              if (isPureData) {
                // 纯数据复合：移除所有 flow pins
                node.pins = node.pins.filter((pin: any) => pin.i1?.kind !== 2)
              }
              for (const pin of node.pins) {
                if (pin.i1?.kind === 1) {
                  // InFlow
                  const inflowIdx = pin.i1.index ?? 0
                  if (inflowIdx < cdef.inflows.length) {
                    pin.compositePinIndex = cdef.inflows[inflowIdx].pinIndex
                  }
                }
                if (pin.i1?.kind === 3) {
                  // InParam
                  const inputIdx = pin.i1.index ?? 0
                  if (inputIdx < cdef.inputs.length) {
                    pin.compositePinIndex = cdef.inputs[inputIdx].pinIndex
                    // 数据连线输入的 InParam：值来自上游，自身应 null
                    if (pin.connects?.length > 0) {
                      pin.value = null
                    }
                  }
                }
                if (pin.i1?.kind === 2) {
                  // OutFlow
                  const outflowIdx = pin.i1.index ?? 0
                  if (outflowIdx < cdef.outflows.length) {
                    pin.compositePinIndex = cdef.outflows[outflowIdx].pinIndex
                  }
                }
              }
            }
          }
        }

        // 终端节点已在上游显式生成（Print_String），无需再检测终端/非终端复合。
        // 过滤 event 节点多余的 OutParam pins（参考文件中 event 仅有 OutFlow pin）
        if (mainNodes) {
          for (const n of mainNodes) {
            if (n.genericId?.kind === 22000 && n.genericId?.nodeId === 71) {
              n.pins = n.pins.filter((pin: any) => pin.i1?.kind !== 4)
            }
          }
        }
      }
    }

    // Local Variable 句柄 pin 只有类型和连接，真实 GIA 不序列化空 VarBase 值。
    if (mainNodes) {
      for (const node of mainNodes) {
        for (const pin of node.pins ?? []) {
          if (pin.type === 16) pin.value = null
        }
      }
    }

    // 信号节点（post-encode 阶段仍是占位 300000/300001，kind=22001 的 SysGraph
    // 修正发生在 encode 之后，此处按占位 ID 识别）已连接 InParam：值来自上游连线，
    // 不序列化默认值。vendor Pin.encode 对 value=null 的 Vector 类型会补空 VectorBase，
    // 引擎信号参数校验拒绝该默认值（2026-08-16 灯阵实证：vec3 参数空默认值 → 参数错误拒载）。
    if (mainNodes) {
      for (const node of mainNodes) {
        const nid = node.genericId?.nodeId
        if (nid !== 300000 && nid !== 300001) continue
        for (const pin of node.pins ?? []) {
          if (pin.i1?.kind === 3 && (pin.connects ?? []).length > 0) pin.value = null
        }
      }
    }

    // 重排序 pins：OutFlow (kind=2) 在前，InParam (kind=3) 在后（匹配游戏编辑器输出）
    if (mainNodes) {
      for (const n of mainNodes) {
        if (n.pins && n.pins.length > 1) {
          n.pins.sort((a: any, b: any) => {
            const kindA = a.i1?.kind ?? 0
            const kindB = b.i1?.kind ?? 0
            // OutFlow (2) 排在 InParam (3) 和 OutParam (4) 之前
            if (kindA === 2 && kindB !== 2) return -1
            if (kindA !== 2 && kindB === 2) return 1
            return 0
          })
        }
      }
    }
  } catch (e) {
    throw e
  }

  // 每个 Composite 的两个 accessories 先完整构建，成功后才追加；任一定义失败都必须终止。
  const compositeDefs: CompositeDefIR[] = irDoc.compositeDefs ?? []
  for (const def of compositeDefs) {
    try {
      const accs = buildCompositeAccessories(def, compositeDefById, irDoc.variables)
      root.accessories.push(...accs)
    } catch (error) {
      const detail = error instanceof Error ? error.message : String(error)
      throw new Error(
        `[error] GSTS-COMPOSITE-ACCESSORY-BUILD-FAILED: failed to encode Composite ` +
          `"${def.name}" (id=${def.id}): ${detail}`,
        { cause: error }
      )
    }
  }

  // SignalDef (which=14) + 监听信号 CompositeDef + SysGraph id/cpi patch.
  // Placeholder 300000/300001 become builtin 1610612738/1610612739 so the editor
  // can show send/monitor parameters without inject (P5-W10).
  try {
    const mainNodes = (root.graph as any)?.graph?.inner?.graph?.nodes as any[] | undefined
    const accessoryGraphs = (root.accessories ?? [])
      .map((acc: any) => acc.graph?.inner?.graph)
      .filter(Boolean)
    const signalResult = finalizeSignalEncoding({
      ir,
      rootNodes: mainNodes,
      accessoryGraphs,
      connIndex,
      signalRegistry: opts.signalRegistry
    })
    if (signalResult.accessories.length > 0) {
      root.accessories.push(...signalResult.accessories)
      // Real samples list send/monitor ids in graph.relatedIds together with
      // called composite ids (001.gia [send, monitor]; 修复后样本 [monitor, send]).
      for (const id of signalResult.signalRelatedIds) {
        if (!calledCompositeIds.includes(id)) calledCompositeIds.push(id)
      }
    }
  } catch (e) {
    console.error('[signal] failed to finalize signal encoding:', e)
    throw e
  }

  // 为主图添加 relatedIds：被调用的复合定义 + 信号发送/监听节点 ID
  if (calledCompositeIds.length > 0) {
    ;(root.graph as any).relatedIds = calledCompositeIds.map((id) => ({
      class: GraphUnit_Id_Class.AffiliatedNode,
      type: 0,
      id
    }))
  }

  if (assemblyDictMeta.size > 0) {
    const setNestedAlreadySetValFalse = (pin: { value?: unknown }) => {
      const value = (pin.value as { bConcreteValue?: { value?: { alreadySetVal?: boolean } } })
        ?.bConcreteValue?.value
      if (value && typeof value === 'object' && 'alreadySetVal' in value) {
        ;(value as { alreadySetVal: boolean }).alreadySetVal = false
      }
    }

    const nodes = root.graph?.graph?.inner?.graph?.nodes ?? []
    for (const node of nodes) {
      const meta = assemblyDictMeta.get(node.nodeIndex)
      if (!meta) continue
      const { keyConn } = meta
      const isValueList = (pin: { value?: unknown }): boolean => {
        const value = (pin.value as { bConcreteValue?: { value?: Record<string, unknown> } })
          ?.bConcreteValue?.value
        if (!value || typeof value !== 'object') return false
        return 'bArray' in value || 'bDict' in value
      }
      for (const pin of node.pins ?? []) {
        if (!pin || pin.i1?.kind !== 3) continue
        const isConnected = !!pin.connects && pin.connects.length > 0
        const pinIndex = pin.i1.index ?? 0
        if (pinIndex === 0) continue
        const pairIndex = Math.floor((pinIndex - 1) / 2)
        const isKeyPin = (pinIndex - 1) % 2 === 0
        if (isKeyPin) {
          if (isConnected && keyConn[pairIndex]) setNestedAlreadySetValFalse(pin)
          continue
        }
        if (isValueList(pin)) {
          setNestedAlreadySetValFalse(pin)
          continue
        }
        if (!isConnected) continue
        setNestedAlreadySetValFalse(pin)
      }
    }
  }

  const protoPath = opts.protoPath
  const { rootMessage } = loadGiaProto(protoPath)
  // Real-editor wire rules: InFlow indexes and default OutFlow[0] indexes omit; non-default
  // OutFlow indexes remain explicit. Data connect2 has the str/entity exception.
  // Runs after all index-based post-processing, before serialization (root graph only; the
  // accessories of composite defs are patched by their own builder).
  applyEditorConnectionWireRules(root.graph?.graph?.inner?.graph?.nodes ?? [])
  const buffer = wrap_gia(rootMessage, root)
  const bytes = new Uint8Array(buffer)

  return restoreRegisteredSignalDefinitionBytes(bytes, opts.signalRegistry)
}
