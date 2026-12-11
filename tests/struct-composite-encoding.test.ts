// 结构体复合节点编码单测（2026-12-09，feat/struct-dsl-api）
// 目标：IR -> GIA 的 struct 参数/复合定义编码与编辑器物化定义一致（只验结构层，不冒充游戏行为）。
import assert from 'node:assert/strict'
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'

import { writeGiaFromIrJsonFile } from '../src/compiler/ir_to_gia_transform/shared.js'
import { decode_gia_file } from '../src/thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/decode.js'

const STRUCT_ID = 1077936129
const ASSEMBLE_DEF_ID = 1
const SPLIT_DEF_ID = 2
const GRAPH_ID = 1073741850

const ir = [
  {
    ir_version: 1,
    ir_type: 'node_graph',
    graph: { type: 'server', mode: 'beyond', sub_type: 'entity', id: GRAPH_ID, name: '_GSTS_struct_encoding_probe' },
    variables: [],
    nodes: [
      { id: 1, type: 'when_entity_is_created', next: [3] },
      {
        id: 2,
        type: '__composite_call__',
        args: [
          { type: 'int', value: ASSEMBLE_DEF_ID },
          { type: 'int', value: 111, compositeInputIndex: 0 },
          { type: 'str', value: 'AAA', compositeInputIndex: 1 }
        ]
      },
      {
        id: 3,
        type: '__composite_call__',
        args: [
          { type: 'int', value: SPLIT_DEF_ID },
          { type: 'conn', value: { node_id: 2, index: 0, type: 'struct', structId: STRUCT_ID } }
        ]
      },
      {
        id: 4,
        type: 'print_string',
        args: [{ type: 'conn', value: { node_id: 3, index: 1, type: 'str' } }]
      }
    ],
    compositeDefs: [
      {
        name: '拼装结构体',
        id: ASSEMBLE_DEF_ID,
        type: 'composite',
        kind: 'assemble',
        structId: STRUCT_ID,
        inflows: [],
        outflows: [],
        inputs: [
          { name: 'hp', visible: true, index: 0, type: 'int', pinIndex: 1 },
          { name: 'label', visible: true, index: 1, type: 'str', pinIndex: 2 }
        ],
        outputs: [
          { name: 'GF_StructSample', visible: true, index: 0, type: 'struct', structId: STRUCT_ID, pinIndex: 3 }
        ],
        implNodes: [],
        implEdges: {},
        compositePins: []
      },
      {
        name: '拆分结构体',
        id: SPLIT_DEF_ID,
        type: 'composite',
        kind: 'split',
        structId: STRUCT_ID,
        inflows: [],
        outflows: [],
        inputs: [
          { name: 'GF_StructSample', visible: true, index: 0, type: 'struct', structId: STRUCT_ID, pinIndex: 4 }
        ],
        outputs: [
          { name: 'hp', visible: true, index: 0, type: 'int', pinIndex: 5 },
          { name: 'label', visible: true, index: 1, type: 'str', pinIndex: 6 }
        ],
        implNodes: [],
        implEdges: {},
        compositePins: []
      }
    ]
  }
]

// Flow: print node 4 must be reachable from the event; wire event next → print and keep data edges.
ir[0].nodes[0].next = [4]

const dir = mkdtempSync(path.join(os.tmpdir(), 'struct-composite-encoding-'))
const irPath = path.join(dir, 'game.json')
writeFileSync(irPath, JSON.stringify(ir))

const results = writeGiaFromIrJsonFile(irPath)
assert.equal(results.length, 1, '应产出 1 个 .gia')
const decoded = decode_gia_file(results[0].giaPath)
const graph = decoded.graph?.graph?.inner?.graph
assert.ok(graph, '解码后应有主图')
assert.equal(Number(graph.id.id), GRAPH_ID)

const nodes = graph.nodes || []
const byId = new Map(nodes.map((n) => [Number(n.nodeIndex), n]))
const assemble = [...byId.values()].find((n) => Number(n.genericId?.nodeId) === ASSEMBLE_DEF_ID && Number(n.genericId?.kind) === 22001)
assert.ok(assemble, '缺少拼装复合调用节点（kind=22001, nodeId=1）')
const split = [...byId.values()].find((n) => Number(n.genericId?.nodeId) === SPLIT_DEF_ID && Number(n.genericId?.kind) === 22001)
assert.ok(split, '缺少拆分复合调用节点（kind=22001, nodeId=2）')

const pinOf = (node: any, kind: number, index: number) => (node.pins || []).find((p: any) => Number(p.i1?.kind) === kind && Number(p.i1?.index) === index)
const hpPin = pinOf(assemble, 3, 0)
assert.ok(hpPin, '拼装 hp InParam 缺失')
assert.equal(Number(hpPin.type), 3, 'hp pin type=Integer(3)')
assert.equal(Number(hpPin.value?.bInt?.val), 111, 'hp 字面量=111')
assert.equal(Number(hpPin.compositePinIndex), 1, 'hp compositePinIndex=定义 pinIndex 1')
const labelPin = pinOf(assemble, 3, 1)
assert.equal(Number(labelPin.type), 6, 'label pin type=String(6)')
assert.equal(String(labelPin.value?.bString?.val), 'AAA', 'label 字面量=AAA')
assert.equal(Number(labelPin.compositePinIndex), 2, 'label compositePinIndex=定义 pinIndex 2')

const structInPin = pinOf(split, 3, 0)
assert.ok(structInPin, '拆分 struct InParam 缺失')
assert.equal(Number(structInPin.type), 25, 'struct pin type=Struct(25)')
assert.equal(structInPin.value, null, 'struct 连线 pin value 必须为 null（对齐编辑器样本）')
assert.ok((structInPin.connects || []).length >= 1, 'struct pin 应连到拼装输出')

// 定义侧：kind + parent struct id + valueId
const defs: any[] = (decoded.accessories || []).map((a: any) => a.compositeDef?.inner?.def).filter(Boolean)
const assembleDef = defs.find((d: any) => Number(d.id?.genericId?.id) === ASSEMBLE_DEF_ID)
assert.ok(assembleDef, '缺少拼装 CompositeDef accessory')
assert.equal(Number(assembleDef.type?.kind), 1003, '定义 type.kind=Assembly(1003)')
assert.equal(Number(assembleDef.type?.assemble?.id), STRUCT_ID, '定义 type.assemble.id=structId')
const structOut = (assembleDef.outputs || [])[0]
assert.ok(structOut, '拼装定义缺输出参数')
assert.equal(Number(structOut.type?.class), 10001, 'struct 参数 class=StructBase(10001)')
assert.equal(Number(structOut.type?.type1), 25, 'struct 参数 type1=Struct(25)')
assert.equal(Number(structOut.type?.valueId?.id), STRUCT_ID, 'struct 参数 valueId.id=structId')

const splitDef = defs.find((d: any) => Number(d.id?.genericId?.id) === SPLIT_DEF_ID)
assert.ok(splitDef, '缺少拆分 CompositeDef accessory')
assert.equal(Number(splitDef.type?.kind), 1004, '拆分定义 type.kind=Split(1004)')
assert.equal(Number(splitDef.type?.split?.id), STRUCT_ID, '拆分定义 type.split.id=structId')

rmSync(dir, { recursive: true, force: true })
console.log('[ok] struct composite encoding: 节点 kind/nodeId、struct pin(25,null,compositePinIndex)、定义 kind/parent/valueId 全部对齐')
