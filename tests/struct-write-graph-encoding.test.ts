// 结构体写侧图（拼装→拼装列表→设置自定义变量）IR→GIA 编码自检 + 可选注入（2026-12-09）
import assert from 'node:assert/strict'
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { spawnSync } from 'node:child_process'

import { writeGiaFromIrJsonFile } from '../src/compiler/ir_to_gia_transform/shared.js'
import { decode_gia_file } from '../src/thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/decode.js'

const STRUCT_ID = 1077936129
const GRAPH_ID = 1073741833
const MAP_ID = 1073741892
const SAVE = 'C:/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/' + MAP_ID + '/' + MAP_ID + '.gil'
const WT = 'E:/h/genshin-ts-wt/struct-dsl2'

const defs = [
  { name: '拼装结构体', id: 1, type: 'composite', kind: 'assemble', structId: STRUCT_ID, inflows: [], outflows: [],
    inputs: [{ name: 'hp', visible: true, index: 0, type: 'int', pinIndex: 1 }, { name: 'label', visible: true, index: 1, type: 'str', pinIndex: 2 }],
    outputs: [{ name: 'GF_StructSample', visible: true, index: 0, type: 'struct', structId: STRUCT_ID, pinIndex: 3 }],
    implNodes: [], implEdges: {}, compositePins: [] },
  { name: '拆分结构体', id: 2, type: 'composite', kind: 'split', structId: STRUCT_ID, inflows: [], outflows: [],
    inputs: [{ name: 'GF_StructSample', visible: true, index: 0, type: 'struct', structId: STRUCT_ID, pinIndex: 4 }],
    outputs: [{ name: 'hp', visible: true, index: 0, type: 'int', pinIndex: 5 }, { name: 'label', visible: true, index: 1, type: 'str', pinIndex: 6 }],
    implNodes: [], implEdges: {}, compositePins: [] }
]

const ir = [{
  ir_version: 1, ir_type: 'node_graph',
  graph: { type: 'server', mode: 'beyond', sub_type: 'entity', id: GRAPH_ID, name: '_GSTS_struct_write' },
  variables: [],
  nodes: [
    { id: 1, type: 'when_entity_is_created', next: [6] },
    { id: 2, type: 'get_list_of_player_entities_on_the_field' },
    { id: 3, type: 'get_corresponding_value_from_list', args: [{ type: 'conn', value: { node_id: 2, index: 0, type: 'entity_list' } }, { type: 'int', value: 0 }] },
    { id: 4, type: '__composite_call__', args: [{ type: 'int', value: 1 }, { type: 'int', value: 111, compositeInputIndex: 0 }, { type: 'str', value: 'AAA', compositeInputIndex: 1 }] },
    { id: 5, type: 'assembly_list', args: [{ type: 'conn', value: { node_id: 4, index: 0, type: 'struct', structId: STRUCT_ID } }] },
    { id: 6, type: 'set_custom_variable', args: [
      { type: 'conn', value: { node_id: 3, index: 0, type: 'entity' } },
      { type: 'str', value: 's1' },
      { type: 'conn', value: { node_id: 5, index: 0, type: 'struct_list', structId: STRUCT_ID } },
      { type: 'bool', value: false }
    ], next: [7] },
    { id: 7, type: 'print_string', args: [{ type: 'str', value: 'W1' }] }
  ],
  compositeDefs: defs
}]

const dir = mkdtempSync(path.join(os.tmpdir(), 'struct-write-graph-'))
const irPath = path.join(dir, 'game.json')
writeFileSync(irPath, JSON.stringify(ir))
const results = writeGiaFromIrJsonFile(irPath)
assert.equal(results.length, 1)
const decoded = decode_gia_file(results[0].giaPath)
const graph = decoded.graph?.graph?.inner?.graph
assert.ok(graph)
const nodes = graph.nodes || []
const byNodeId = (nid: number) => nodes.find((n: any) => Number(n.genericId?.nodeId) === nid && Number(n.genericId?.kind) === 22000)
const pin = (node: any, kind: number, index: number) => (node.pins || []).find((p: any) => Number(p.i1?.kind) === kind && Number(p.i1?.index ?? 0) === index)

const assemble = [...nodes].find((n) => Number(n.genericId?.kind) === 22001 && Number(n.genericId?.nodeId) === 1)
assert.ok(assemble, '拼装复合节点缺失')
const assemblyList = byNodeId(169)
assert.ok(assemblyList, '拼装列表节点缺失')
const setVar = byNodeId(22)
assert.ok(setVar, '设置自定义变量节点缺失')
const getItem = byNodeId(128)
// 本图的 128 是「玩家实体列表取第 1 个」（entity_list），不是 struct 列表项；结构体列表项样本见读侧图

// 拼装列表：pin0=count=1；pin1 struct type25 ioc10；输出 type26 ioc10；usingStruct typeXxx=10
assert.equal(Number(pin(assemblyList, 3, 0)?.value?.bInt?.val), 1, 'assembly_list count pin=1')
const listElem = pin(assemblyList, 3, 1)
assert.equal(Number(listElem?.type), 25, 'assembly_list element type=25')
assert.equal(Number(listElem?.value?.bConcreteValue?.indexOfConcrete), 10, 'assembly_list element ioc=10')
assert.ok((listElem?.connects || []).length >= 1, 'assembly_list element 应连拼装输出')
const listOut = pin(assemblyList, 4, 0)
assert.equal(Number(listOut?.type), 26, 'assembly_list 输出 type=26')
assert.equal(Number(listOut?.value?.bConcreteValue?.indexOfConcrete), 10, 'assembly_list 输出 ioc=10')
assert.equal(Number(assemblyList.usingStruct?.[0]?.typeXxx), 10, 'assembly_list usingStruct typeXxx=10')
assert.equal(Number(assemblyList.usingStruct?.[0]?.structId?.structId), STRUCT_ID, 'assembly_list usingStruct structId')

// 设置自定义变量：value pin2 type26 ioc22；usingStruct typeXxx=175
const setValue = pin(setVar, 3, 2)
assert.equal(Number(setValue?.type), 26, 'set value pin type=26')
assert.equal(Number(setValue?.value?.bConcreteValue?.indexOfConcrete), 22, 'set value ioc=22')
assert.ok((setValue?.connects || []).length >= 1, 'set value 应连拼装列表输出')
assert.equal(Number(setVar.usingStruct?.[0]?.typeXxx), 175, 'set usingStruct typeXxx=175')
assert.equal(Number(setVar.usingStruct?.[0]?.structId?.structId), STRUCT_ID, 'set usingStruct structId')


console.log('[ok] 写侧图编码：assembly_list(count/struct/struct_list) + set_custom_variable(struct_list) + usingStruct 全部对齐')

// 可选：注入到临时图并回读
if (process.env.STRUCT_WRITE_INJECT === '1') {
  function cli(args: string[]) {
    const run = spawnSync(process.execPath, ['E:/h/genshin-ts/bin/gsts.mjs', '--config', path.join(WT, '.scratch/struct-graph/gsts.cfg.mjs'), ...args], { cwd: 'E:/h/genshin-ts', encoding: 'utf8', timeout: 180000 })
    return { status: run.status, out: String(run.stdout || ''), err: String(run.stderr || '') }
  }
  const create = cli(['assets:node-graphs', 'create', '--graph-id', String(GRAPH_ID), '--name', 'StructWrite', '--gil', SAVE, '--write'])
  if (create.status !== 0) throw new Error('graph 占位失败: ' + create.out + create.err)
  const { injectGilFile } = await import('../src/injector/index.js')
  injectGilFile({ gilPath: SAVE, giaPath: results[0].giaPath, targetId: GRAPH_ID })
  const resync = cli(['maps:resync', '--map-id', String(MAP_ID)])
  if (resync.status !== 0) throw new Error('resync 失败: ' + resync.out + resync.err)
  console.log('[ok] 已注入并 resync 图', GRAPH_ID)
}

rmSync(dir, { recursive: true, force: true })
