// @ts-nocheck thirdparty
// 原生泛型节点的「结构体具体化」编码（2026-12-09 编辑器差分样本）
//
// 背景：编辑器给原生 SysCall 泛型节点选结构体/结构体列表后，编码形态是：
//   - node.concreteId = null
//   - node.usingStruct += [{ source:{class:SystemDefined,type:BasicNode,kind:SysCall,id:<nodeId>},
//                            typeXxx:<typeSelectorIndex>, alwaysOneXxxx:1, structId:{structId} }]
//   - 对应 pin.type = VarType.Struct(25) / StructList(26)
//   - pin.value = ConcreteBase{ alreadySetVal:true,
//       bConcreteValue:{ indexOfConcrete:<ioc>,
//         value:{ class:StructBase(10001)/ArrayBase(10002),
//                 itemType:{classBase:Server(1), type_server:{type:25/26, kind:Struct(1), item:{structId}}},
//                 bStruct:{}/bArray:{} },
//         structs:{ class:1, inner:{ wrapper:{ class:10001/10002, item:{structId} } } } } }
//
// 读数来源（地图 1073741892 / 图 1073741832）：set_custom_variable(22)/set_node_graph_variable(323)/
// get_node_graph_variable(337) 的 struct ioc=21 typeXxx=174、struct_list ioc=22 typeXxx=175；
// assembly_list(169) 元素 struct ioc=10 typeXxx=10、输出 struct_list ioc=10；
// get_corresponding_value_from_list(128) 输入 struct_list ioc=10、输出 struct ioc=10。
// get_custom_variable(50) 未取样本，按与 set 对称假设（21/174、22/175），运行期真机再校验。

import { NodePin_Index_Kind, VarBase_Class, VarType } from '../../thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/gia.proto.js'

export type StructValueKind = 'struct' | 'struct_list'

type StructProfile = { ioc: number; typeXxx: number }

/** nodeId → 每种结构体类型的 ioc/typeXxx（随编辑器样本更新；未列出的节点 fail-closed）。 */
export const NODE_STRUCT_PROFILES: Record<number, Partial<Record<StructValueKind, StructProfile>>> = {
  22: { struct: { ioc: 21, typeXxx: 174 }, struct_list: { ioc: 22, typeXxx: 175 } },
  323: { struct: { ioc: 21, typeXxx: 174 }, struct_list: { ioc: 22, typeXxx: 175 } },
  337: { struct: { ioc: 21, typeXxx: 174 }, struct_list: { ioc: 22, typeXxx: 175 } },
  50: { struct: { ioc: 21, typeXxx: 174 }, struct_list: { ioc: 22, typeXxx: 175 } },
  169: { struct: { ioc: 10, typeXxx: 10 }, struct_list: { ioc: 10, typeXxx: 10 } },
  128: { struct: { ioc: 10, typeXxx: 10 }, struct_list: { ioc: 10, typeXxx: 10 } }
}

export function structProfileOf(nodeId: number, kind: StructValueKind): StructProfile | null {
  const profile = NODE_STRUCT_PROFILES[nodeId]
  return profile && profile[kind] ? profile[kind] : null
}

export function structNodeType(kind: StructValueKind) {
  return kind === 'struct' ? ({ t: 's', f: [] } as any) : ({ t: 'l', i: { t: 's', f: [] } } as any)
}

export function structVarType(kind: StructValueKind): number {
  return kind === 'struct' ? VarType.Struct : VarType.StructList
}

function structVarBase(kind: StructValueKind, structId: number) {
  return {
    class: VarBase_Class.StructBase,
    itemType: {
      classBase: 1,
      type_server: { type: structVarType(kind), kind: 1, item: { structId } }
    },
    ...(kind === 'struct' ? { bStruct: {} } : { bArray: {} })
  }
}

export function buildStructConcreteValue(kind: StructValueKind, structId: number, ioc: number) {
  const varBase = structVarBase(kind, structId)
  return {
    class: VarBase_Class.ConcreteBase,
    alreadySetVal: true,
    bConcreteValue: {
      indexOfConcrete: ioc,
      value:
        kind === 'struct'
          ? { class: VarBase_Class.StructBase, itemType: varBase.itemType, bStruct: {} }
          : { class: VarBase_Class.ArrayBase, itemType: varBase.itemType, bArray: {} },
      structs: {
        class: 1,
        inner: { wrapper: { class: kind === 'struct' ? VarBase_Class.StructBase : VarBase_Class.ArrayBase, item: { structId } } }
      }
    }
  }
}

export function buildStructUsingEntry(nodeId: number, kind: StructValueKind, structId: number) {
  const profile = structProfileOf(nodeId, kind)
  if (!profile) {
    throw new Error(
      '[error] struct concrete profile missing for nodeId=' + nodeId + ' kind=' + kind +
        '（先补编辑器差分样本，禁猜）'
    )
  }
  return {
    source: { class: 10001, type: 20000, kind: 22000, id: nodeId },
    typeXxx: profile.typeXxx,
    alwaysOneXxxx: 1,
    structId: { structId }
  }
}

/** 给一个 pin 写结构体具体化（type 25/26 + ConcreteBase value）。 */
export function applyStructPin(pin: any, nodeId: number, kind: StructValueKind, structId: number) {
  const profile = structProfileOf(nodeId, kind)
  if (!profile) {
    throw new Error('[error] struct concrete profile missing for nodeId=' + nodeId + ' kind=' + kind)
  }
  pin.type = structVarType(kind)
  pin.value = buildStructConcreteValue(kind, structId, profile.ioc)
}

export function pinKind(pin: any): number {
  return pin && pin.i1 ? Number(pin.i1.kind) : Number(pin?.kind)
}
export function pinIndexOf(pin: any): number {
  return pin && pin.i1 ? Number(pin.i1.index ?? 0) : Number(pin?.index ?? 0)
}
export { NodePin_Index_Kind as PIN_KIND }
